-- Native bulk price snapshots. Independent implementation using client API tuple
-- count=3, buyout=10, itemID=17. No external addon code or event bus is required.
local _,ns=...
local active,serial=nil,0
local COOLDOWN,BATCH,TIMEOUT=900,250,120
local targetRunning,targetCancel=ns.ScanRunning,ns.CancelScan
local function update() if ns.UpdateAHPanel then ns.UpdateAHPanel() end end
local function external() return ns.AuctionatorScanning and ns.AuctionatorScanning() end
local function cooldowns()
	ns.db.bulkRequests=ns.db.bulkRequests or {}
	return ns.db.bulkRequests
end
function ns.BulkScanStatus()
	if not active then return false,0,"" end
	if active.state=="committing" then return true,0.8+0.2*active.committed/math.max(1,#active.keys),"Validating prices "..active.committed.." / "..#active.keys end
	return true,active.total and active.index/math.max(1,active.total) or 0,
		active.state=="waiting" and "Waiting for native auction snapshot..." or (active.index.." / "..active.total.." rows; "..active.skipped.." unavailable")
end
function ns.BulkScanCooldown()
	return math.max(0,(cooldowns()[ns.PriceScope()] or 0)+COOLDOWN-time())
end
local function stop(message)
	if active and active.originals then
		local store=active.store;for id,p in pairs(active.originals) do store[id]=p or nil end
		ns.ClearPrices()
	end
	active=nil;serial=serial+1
	if message then ns.say(message) end
	update()
end
function ns.CancelBulkScan() if active then stop("native snapshot canceled; previous prices retained. Server cooldown still applies.") end end
function ns.ScanRunning() return active~=nil or targetRunning() end
function ns.CancelScan() ns.CancelBulkScan();targetCancel() end
local function valid(s)
	return active==s and ns.AHOpen() and ns.PriceScope(ns.AHHouse())==s.scope and not external()
end
local function commit(s)
	if not valid(s) then if active==s then stop("native snapshot interrupted; previous prices restored.") end;return end
	local ok=pcall(function()
		local store=s.store
		for i=s.committed+1,math.min(s.committed+64,#s.keys) do
			local id=s.keys[i];s.originals[id]=store[id] or false
			local rows={};for unit,q in pairs(s.prices[id]) do rows[#rows+1]={unit,q} end
			ns.RecordSnapshotPrice(id,rows,s.observedAt);s.committed=i
		end
	end)
	if not ok then return stop("native snapshot processing failed; previous prices restored. Retry after cooldown or use targeted scans.") end
	update()
	if s.committed<#s.keys then return C_Timer.After(0.01,function() commit(s) end) end
	s.originals=nil
	ns.db.bulkCompleted=ns.db.bulkCompleted or {};ns.db.bulkCompleted[s.scope]={at=time(),items=#s.keys,skipped=s.skipped,rows=s.total}
	stop("native snapshot complete: "..#s.keys.." item prices; "..s.skipped.." unavailable/bid-only rows skipped. Asking estimates; live buys/posts recheck.")
	ns.ClearPrices();ns.Changed();if ns._OfferAll then ns._OfferAll() end
end
local function process(s)
	if not valid(s) then if active==s then stop("native snapshot stopped: AH, scope or another scan changed. No staged prices committed.") end;return end
	local A=C_AuctionHouse
	local ok,total=pcall(A.GetNumReplicateItems)
	if not ok or total~=s.total then return stop("native snapshot changed while reading; discarded. Use targeted scans or try again after cooldown.") end
	for i=s.index,math.min(s.index+BATCH-1,s.total-1) do
		local r={pcall(A.GetReplicateItemInfo,i)}
		local id,q,buyout=r[18],r[4],r[11] -- pcall adds one tuple position
		if r[1] and type(id)=="number" and id>0 and id==math.floor(id) and type(q)=="number" and q>0 and q==math.floor(q)
			and q<math.huge and type(buyout)=="number" and buyout>0 and buyout<math.huge and buyout==math.floor(buyout) and buyout/q>=1 then
			local unit=math.floor(buyout/q+0.5)
			s.prices[id]=s.prices[id] or {};s.prices[id][unit]=(s.prices[id][unit] or 0)+q
			if not r[19] and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID,id) end
		else s.skipped=s.skipped+1 end
	end
	s.index=math.min(s.index+BATCH,s.total);update()
	if s.index<s.total then return C_Timer.After(0.01,function() process(s) end) end
	-- No zero-listing inference: missing/invalid rows must never refresh old prices.
	s.keys={};for id in pairs(s.prices) do s.keys[#s.keys+1]=id end;table.sort(s.keys)
	s.store=ns.AHStore(ns.AHHouse())
	s.originals,s.committed,s.state={},0,"committing";commit(s)
end
function ns.StartBulkScan()
	local A=C_AuctionHouse
	if not (A and A.ReplicateItems and A.GetNumReplicateItems and A.GetReplicateItemInfo) then return false,"Native bulk API unavailable; using targeted prices." end
	if ns.ScanRunning() or external() or (ns.BuyRunning and ns.BuyRunning()) or (ns.PostRunning and ns.PostRunning()) then return false,"Another scan, buy or post is active; wait or cancel it." end
	if not ns.AHOpen() then return false,"Open the auction house first." end
	local left=ns.BulkScanCooldown();if left>0 then return false,"Native snapshot cooldown: "..math.ceil(left/60).." minutes. Targeted prices remain available." end
	if A.IsThrottledMessageSystemReady and not A.IsThrottledMessageSystemReady() then return false,"Auction API busy; targeted scan will wait for the server." end
	serial=serial+1
	local s={scope=ns.PriceScope(ns.AHHouse()),state="waiting",index=0,prices={},skipped=0,token=serial};active=s
	-- Record attempts conservatively: neither cancel nor an absent reply bypasses
	-- the server's fifteen-minute replication interval.
	-- One cooldown for both houses: the interval is per account, not per house.
	cooldowns()[ns.PriceScope()]=time()
	local ok,answer=pcall(A.ReplicateItems)
	if not ok or answer==false then stop("native snapshot request rejected; wait for cooldown or use targeted prices.");return false,"Native snapshot unavailable; targeted fallback." end
	C_Timer.After(TIMEOUT,function() if active==s then stop("native snapshot timed out; previous prices retained. Use targeted prices or retry after cooldown.") end end)
	update();return true
end
function ns.StartPriceScan(scope)
	local ok,why=ns.StartBulkScan()
	if ok then return end
	ns.say(why)
	if not ns.ScanRunning() and not external() and ns.AHOpen() and not (ns.BuyRunning and ns.BuyRunning()) and not (ns.PostRunning and ns.PostRunning()) then ns.StartScan(scope or "mine") end
end
local ev=CreateFrame("Frame")
for _,e in ipairs({"REPLICATE_ITEM_LIST_UPDATE","AUCTION_HOUSE_CLOSED"}) do pcall(ev.RegisterEvent,ev,e) end
local function event(_,e)
	if e=="AUCTION_HOUSE_CLOSED" then return ns.CancelBulkScan() end
	local s=active;if not s or s.state~="waiting" then return end
	local ok,n=pcall(C_AuctionHouse.GetNumReplicateItems)
	if not ok or type(n)~="number" or n<0 or n>5000000 or n~=math.floor(n) then return stop("invalid native snapshot size; previous prices retained.") end
	s.total,s.state,s.observedAt=n,"reading",time();process(s)
end
ev:SetScript("OnEvent",event)
ns._BulkEvent=function(e) event(ev,e) end
