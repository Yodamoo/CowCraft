-- CowCraft posting and sales tracking, without TSM.
--  * Post: a queue of what this character should sell (spare mats from the Sell tab, and products of
--    its own recipes that nothing needs), one item at a time. Each item is looked up first, then you
--    click "Post": 1c under the cheapest other seller, never under your floor price (a share of the
--    usual price, and never under vendor price) unless you click "Post at floor". One click per post
--    is Blizzard's rule.
--  * Sales: reads your mailbox for "auction sold" and "auction expired" mail, and remembers what you
--    posted, so CowCraft learns what actually sells for you (used by the Sell advice).

local ADDON, ns = ...

local GOOD, BAD, DIM = "|cff40ff40", "|cffff5050", "|cffa0a0a0"
local DUR_HOURS = { 2, 8, 24 } -- Forever auction durations

local p          -- posting queue: { list = {{id, qty}}, i, state, price, low, floor, posted, value }
local ui
function ns.PostRunning() return p~=nil end

local function AH() return C_AuctionHouse end
local function Cur() return p and p.list[p.i] end
local function S() return ns.db.settings end

-- ---------------------------------------------------------------------------
-- Sales memory, per realm: db.sales[realm][id] = { posted, sold, expired, value, ev = {{t, kind, qty, unit}} }
-- The neutral house has its own: db.sales[realm.."|neutral"].
-- ---------------------------------------------------------------------------

local function House() return ns.AHHouse and ns.AHHouse() or "faction" end

local function Sales(h)
	ns.db.sales = ns.db.sales or {}
	local k = ((GetRealmName and GetRealmName()) or "?"):gsub("%s", "")
	if h == "neutral" then k = k .. "|neutral" end
	ns.db.sales[k] = ns.db.sales[k] or {}
	return ns.db.sales[k]
end
ns.SalesStore = Sales

local function Note(id, kind, qty, unit, h)
	if not id then return end
	local s = Sales(h)
	local e = s[id] or { posted = 0, sold = 0, expired = 0, value = 0, ev = {} }
	s[id] = e
	e[kind] = (e[kind] or 0) + (qty or 1)
	if kind == "sold" then e.value = (e.value or 0) + (unit or 0) * (qty or 1) end
	table.insert(e.ev, { time(), kind, qty or 1, unit })
	while #e.ev > 60 do table.remove(e.ev, 1) end
end

-- ---------------------------------------------------------------------------
-- What to post
-- ---------------------------------------------------------------------------

local SELL = { ah = true, vendor_or_ah = true, noprice = true }

local function BagStacks()
	local stacks = {}
	for _, bag in ipairs(ns.BagList()) do
		for slot = 1, ns.NumSlots(bag) do
			local id, count = ns.SlotItem(bag, slot)
			local de = id and ns.DisenchantVerdict(id, bag, slot)
			if id and not de then
				stacks[id] = stacks[id] or { n = 0, slots = {} }
				stacks[id].n = stacks[id].n + (count or 1)
				table.insert(stacks[id].slots, { bag, slot })
			end
		end
	end
	return stacks
end

local function Bound(id)
	local bind = select(14, ns.GetItemInfo(id))
	return bind == 1
end

-- extra: bank stacks to count as if they were in your bags (Clear out asks "would Post sell this?")
function ns.PostList(extra, raw, mailState)
	local a = ns.Analyze()
	local bags = BagStacks()
	for _, st in ipairs(extra or {}) do
		local de = ns.DisenchantVerdict(st.id, st.bag, st.slot)
		if not de then
			bags[st.id] = bags[st.id] or { n = 0, slots = {} }
			bags[st.id].n = bags[st.id].n + st.count
			table.insert(bags[st.id].slots, { st.bag, st.slot })
		end
	end
	local hold = S().hold or {}
	local list, seen = {}, {}
	local function add(id, want, why)
		if seen[id] or not bags[id] or Bound(id) or ns.KeepDrink(id) or ns.GoldMat(id) then return end
		local de = ns.DisenchantVerdict(id)
		if de then return end
		if hold[id] then
			if hold[id] == 0 then return end
			want = math.min(want, bags[id].n - hold[id])
		end
		-- profession tools: never the last one (bank copies count)
		local tk = ns.ToolKeep(id, ns.charKey)
		if tk and tk > 0 then
			local c = ns.db.chars[ns.charKey]
			local own = bags[id].n + (c and c.bank and c.bank[id] or 0)
			want = math.min(want, own - tk)
		end
		local qty = math.min(want, bags[id].n)
		if qty > 0 then
			seen[id] = true
			table.insert(list, { id = id, qty = qty, why = why })
		end
	end
	for _, s in ipairs(a.surplus) do
		if SELL[s.kind] and a.relevant(s.id) and ns.SellWhere(s.id) == "ah" then
			-- rule 5: friends get first dibs on what they need for leveling (Mail mats sends it)
			local n = s.count - (ns.FriendNeed and ns.FriendNeed(s.id) or 0)
			if n > 0 then add(s.id, n, "spare") end
		end
	end
	-- the sell plan (Mail.lua ns.SellPlan): mats nobody of yours or your friends gets, and lockboxes,
	-- recipes, Waylaid Crates and mage scrolls nobody you know can use; the AH when it pays more
	if ns.SellPlan then
		for id, e in pairs(ns.SellPlan(extra, true, mailState)) do
			if ns.SellWhere(id) == "ah" then add(id, e.n, e.why or "nobody needs it") end
		end
	end
	-- products of this character's recipes sitting in its bags that nothing needs
	local need = ns.NeedNow and ns.NeedNow() or {}
	local skill = ns.SkillNeed and ns.SkillNeed() or {}
	local craft = ns.CraftNeed and ns.CraftNeed(a) or {}
	for _, r in pairs(ns.SellingRecipes("ah")) do
		for _, rec in pairs(r.list or {}) do
			local id = rec.out
			if id and bags[id] and not a.need[id] and not need[id] and not skill[id] and not craft[id] and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id])
				and not (ns.Strikes and ns.Strikes(id) >= (ns.STRIKES or 2)) then   -- non-gear products retain their expiration rule
				add(id, bags[id].n, "made")
			end
		end
	end
	local budget=ns.DispositionBudget(extra,mailState)
	if budget then
		for i=#list,1,-1 do
			local e=list[i] e.qty=math.min(e.qty,budget[e.id] or 0)
			if e.qty<=0 then table.remove(list,i) end
		end
	end
	if not raw then
		local reserved = ns.SellingReserve(extra)
		for i = #list, 1, -1 do
			local e = list[i]
			e.qty = e.qty - (reserved[e.id] and reserved[e.id].n or 0)
			if e.qty <= 0 then table.remove(list, i) end
		end
	end
	return list, bags
end

-- ---------------------------------------------------------------------------
-- Posting flow
-- ---------------------------------------------------------------------------

local Update

-- floor: a share of the usual price, and never so low that after the AH cut and the deposit you'd
-- get less than a vendor pays
-- On the neutral house the usual price is still your faction's when there is one (don't sell there
-- for less than at home), with that house's own cut and deposit.
local function Floor(id)
	local h = House()
	local usual = ns.Price(id) or ns.HousePrice(id, h)
	local vendor = ns.VendorPrice and ns.VendorPrice(id) or 0
	local dep = ns.DepositPer and ns.DepositPer(id, h) or 0
	local chance = ns.SellChance and ns.SellChance(id, h) or 0.5
	local vendorFloor = math.ceil(((vendor or 0) + dep * (1 - chance)) / (1 - ns.AHCut(h)))
	local f = math.max(vendorFloor, usual and math.floor(usual * (S().floorPct or 70) / 100) or 0)
	return f > 0 and f or nil, usual
end

local function Search()
	local it = Cur()
	if not it then return end
	if (ns.ScanRunning and ns.ScanRunning()) then
		p.state = "wait"
		C_Timer.After(1, function() if p and p.state == "wait" then Search() end end)
		return Update()
	end
	local A = AH()
	if A.IsThrottledMessageSystemReady and not A.IsThrottledMessageSystemReady() then
		C_Timer.After(0.25, Search)
		return
	end
	p.state = "search"
	p.token = (p.token or 0) + 1
	local t = p.token
	pcall(A.SendSearchQuery, A.MakeItemKey(it.id), ns.AHSorts(it.id), true)
	C_Timer.After(6, function()
		-- no answer: price it from what we know
		if p and p.token == t and p.state == "search" then p.low = nil p.state = "priced" p.Price() Update() end
	end)
	Update()
end

local function Advance()
	if not p then return end
	p.i = p.i + 1
	if p.i > #p.list then
		ns.say(("posting done: %d auction%s, worth about %s."):format(p.posted, p.posted == 1 and "" or "s", ns.Money(p.value)))
		p = nil
		ns.ClearPrices() ns.cache = nil
		if ns.Changed then ns.Changed() end
		return Update()
	end
	p.low, p.price, p.force = nil, nil, nil
	Search()
end

-- pick the price: 1c under the cheapest other seller, not under the floor
local function Price()
	local it = Cur()
	local floor, usual = Floor(it.id)
	p.floor, p.usual = floor, usual
	if p.low then
		p.price = math.max(1, p.low - 1)
	elseif usual then
		if House() == "neutral" then usual = math.max(usual, ns.HousePrice(it.id, "neutral") or 0) end
		p.price = math.floor(usual * 1.25)    -- nobody else selling: a bit over the usual price
	else
		p.price = nil
	end
	if p.price and floor and p.price < floor then
		p.state = "low"
	elseif p.price then
		p.state = "ready"
	else
		p.state = "noprice"
	end
end

local function OnResults(id, rows)
	if not p or p.state ~= "search" then return end
	local it = Cur()
	if not it or it.id ~= id then return end
	local low
	for _, r in ipairs(rows) do
		if r[2] > 0 and (not low or r[1] < low) then low = r[1] end
	end
	p.low = low
	Price()
	Update()
end

local function OnCommodity(id)
	if not p or p.state ~= "search" then return end
	local A = AH()
	local rows = {}
	for i = 1, (A.GetNumCommoditySearchResults(id) or 0) do
		local r = A.GetCommoditySearchResultInfo(id, i)
		if r and r.unitPrice then table.insert(rows, { r.unitPrice, (r.quantity or 0) - (r.numOwnerItems or 0) }) end
	end
	OnResults(id, rows)
end

local function OnItem(itemKey)
	if not p or p.state ~= "search" or not itemKey then return end
	local A = AH()
	-- the first update can arrive before any listings are loaded: wait for the next one
	if A.HasFullItemSearchResults and not A.HasFullItemSearchResults(itemKey) and (A.GetNumItemSearchResults(itemKey) or 0) == 0 then return end
	local rows = {}
	for i = 1, (A.GetNumItemSearchResults(itemKey) or 0) do
		local r = A.GetItemSearchResultInfo(itemKey, i)
		if r and r.buyoutAmount and not r.containsOwnerItem then table.insert(rows, { math.floor(r.buyoutAmount / math.max(r.quantity or 1, 1)), 1 }) end
	end
	OnResults(itemKey.itemID, rows)
end

local function Duration() return S().postDuration or 3 end

-- the click: post it
local function DoPost()
	local it = Cur()
	if not it or not p.price then return end
	ns.cache=nil
	local ok, current = ns.TryPlan("Post list", ns.PostList)
	if not ok then return end
	local allowed=0 for _,e in ipairs(current) do if e.id==it.id then allowed=e.qty break end end
	if allowed<=0 then ns.say("sale plan changed: review the sell list again.") return Advance() end
	local bags = BagStacks()
	local st = bags[it.id]
	if not st or st.n <= 0 then
		ns.say(ns.ItemName(it.id) .. " isn't in your bags any more: skipping.")
		return Advance()
	end
	local loc = ItemLocation and ItemLocation.CreateFromBagAndSlot and ItemLocation:CreateFromBagAndSlot(st.slots[1][1], st.slots[1][2])
	if not loc then return end
	local A = AH()
	local status = A.GetItemCommodityStatus and A.GetItemCommodityStatus(loc)
	local isItem = Enum and Enum.ItemCommodityStatus and status == Enum.ItemCommodityStatus.Item
	local qty = math.min(it.qty, st.n, allowed)
	if isItem then qty = 1 end
	p.postQty = qty
	p.state = "posting"
	local ok
	if isItem then
		ok = pcall(A.PostItem, loc, Duration(), 1, nil, p.price)
	else
		ok = pcall(A.PostCommodity, loc, Duration(), qty, p.price)
	end
	if not ok then p.state = "fail" end
	-- no answer within 5s: check the bags
	local t = (p.token or 0) + 1
	p.token = t
	C_Timer.After(5, function()
		if p and p.token == t and p.state == "posting" then p.state = "fail" Update() end
	end)
	Update()
end

local function OnCreated()
	if not p or p.state ~= "posting" then return end
	local it = Cur()
	Note(it.id, "posted", p.postQty, p.price, House())
	p.posted = p.posted + 1
	p.value = p.value + p.price * p.postQty
	it.qty = it.qty - p.postQty
	if it.qty > 0 then
		-- gear and other non-stacking items: one per post, stay on this item
		p.state = "ready"
		C_Timer.After(0.3, function() ns.ScanBags() Update() end)
		return Update()
	end
	C_Timer.After(0.3, ns.ScanBags)
	Advance()
end

-- take an item off the sell list for good (the hold list: keep all of it)
function ns.VetoPost(id)
	S().hold = S().hold or {}
	S().hold[id] = 0
	ns.say(ns.ItemLink(id) .. " won't be posted or suggested for selling. Undo: right-click it under 'Your hold list' on the Sell tab, or /cc unhold.")
	ns.cache = nil
	if ns.Changed then ns.Changed() end
end

-- the items you took off the sell list, with a button to put each one back
function ns.ShowVetoed()
	local hold = S().hold or {}
	local rows = {}
	for id, n in pairs(hold) do
		table.insert(rows, { id = id, cells = { ns.ItemCell and ns.ItemCell(id) or ns.ItemName(id), n == 0 and "all" or ("keep " .. n) } })
	end
	table.sort(rows, function(a, b) return ns.ItemName(a.id) < ns.ItemName(b.id) end)
	if #rows == 0 then return ns.say("nothing is off your sell list.") end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Note_02",
		title = "Off your sell list",
		sub = "Items you removed from the sell list (your hold list). Click + to sell one again.",
		cols = { { "Item", 220 }, { "Keeping", 70, "RIGHT" } },
		rows = rows,
		rowAction = { text = "+", tip = "Put it back on the sell list.", fn = function(r)
			S().hold[r.id] = nil
			ns.say(ns.ItemLink(r.id) .. " can show up to sell again.")
			ns.cache = nil
			if ns.Changed then ns.Changed() end
			if next(S().hold) then ns.ShowVetoed() elseif ns.HideDialog then ns.HideDialog() end
			Update()
		end },
		accept = "Done",
	})
end

function ns.StartPosting()
	if ns.ScanRunning and ns.ScanRunning() then return ns.say("wait for the price scan to finish (or cancel it) first.") end
	local ok, list = ns.TryPlan("Post list", ns.PostList)
	if not ok then return end
	if #list == 0 then
		return ns.say("nothing to post from your bags. Spare mats in the bank? Use Withdraw at the bank first.")
	end
	local rows, total = {}, 0
	for _, it in ipairs(list) do
		local pr = ns.Price(it.id)
		if pr then total = total + pr * it.qty end
		table.insert(rows, { id = it.id, cells = { ns.ItemCell(it.id), "x" .. it.qty, pr and ns.Money(pr) or "|cffa0a0a0?|r", pr and ns.Money(pr * it.qty) or "|cffa0a0a0?|r" } })
	end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Note_02",
		title = "Post your sell list",
		sub = #list .. " item" .. (#list == 1 and "" or "s") .. " from your bags, " .. (DUR_HOURS[Duration()] or 24) .. "h auctions.",
		cols = { { "Item", 200 }, { "Amount", 60, "RIGHT" }, { "Usual each", 95, "RIGHT" }, { "About", 95, "RIGHT" } },
		rows = rows,
		foot = "About " .. ns.Money(total) .. " in all.",
		note = ("Each one is looked up first and posted only when you click Post: 1c under the cheapest other seller, never under %d%% of the usual price or the vendor price."):format(S().floorPct or 70),
		accept = "Start posting",
		rowAction = { text = "x", tip = "Never post this: takes it off your sell list for good (it goes on your hold list; right-click it under 'Your hold list' on the Sell tab to undo).",
			fn = function(r) ns.VetoPost(r.id) ns.StartPosting() end },
		onAccept = function()
			p = { list = list, i = 0, posted = 0, value = 0 }
			p.Price = Price
			Advance()
		end,
	})
end

function ns.StopPosting()
	if p then ns.say(("posting stopped: %d auction%s, worth about %s."):format(p.posted, p.posted == 1 and "" or "s", ns.Money(p.value))) end
	p = nil
	Update()
end

-- ---------------------------------------------------------------------------
-- Mail: auction sold / expired
-- ---------------------------------------------------------------------------

-- Name -> item id, for auction mails (they carry only a name). The price list alone has thousands of
-- items, so all names are looked up in one walk and remembered. Walking the list again for every mail
-- it couldn't match, on every inbox update, is what made collecting mail stutter (1.0.90).
ns.NAME_REWALK = 15   -- seconds before an unknown name is worth another walk
local nameToId, nameless, missed = {}, {}, {}
local walkedAt
local function WalkNames()
	walkedAt = GetTime()
	local function add(id)
		local name = ns.GetItemInfo(id)
		if not name then nameless[id] = true name = ns.ITEM_NAMES[id] end   -- the game loads it now
		if name and not nameToId[name] then nameToId[name] = id end
	end
	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		for id in pairs(c.bags or {}) do add(id) end
		for id in pairs(c.bank or {}) do add(id) end
	end
	for _, h in ipairs({ "faction", "neutral" }) do
		for id in pairs(Sales(h)) do add(id) end
		for id in pairs(ns.AHStore and ns.AHStore(h) or {}) do add(id) end
	end
end
local function IdForName(name)
	if not name then return nil end
	if nameToId[name] then return nameToId[name] end
	if not walkedAt or GetTime() - walkedAt >= ns.NAME_REWALK then
		WalkNames()
		if nameToId[name] then return nameToId[name] end
	end
	local _, l = ns.GetItemInfo(name)
	local id = l and tonumber(l:match("item:(%d+)"))
	if id then nameToId[name] = id else missed[name] = true end
	return id
end

-- Which house an auction mail is from. A sale's invoice shows the cut: 15% at the neutral house, 5%
-- at the others. An expired auction has no invoice, so it goes by who sent it: "Blackwater" in
-- English clients, or a sender already seen on a neutral sale. Otherwise your faction's house.
local function MailHouse(sender, sold, cut)
	ns.db.ahSender = ns.db.ahSender or {}
	if sold and sold >= 100 and type(cut) == "number" and cut > 0 then
		local h = cut / sold > 0.10 and "neutral" or "faction"
		if sender then ns.db.ahSender[sender] = h end
		return h
	end
	if sender and ns.db.ahSender[sender] then return ns.db.ahSender[sender] end
	return sender and sender:find("Blackwater", 1, true) and "neutral" or "faction"
end

local function ReadMail()
	if not GetInboxNumItems then return end
	-- No stable inbox message ID is exposed here. Reconcile multiplicities of
	-- matching invoices and absolute expiration cohorts, retaining high-water
	-- counts after removal so rereads/reordering cannot manufacture sales.
	ns.db.invoiceReceipts=ns.db.invoiceReceipts or {}
	local seen=ns.db.invoiceReceipts
	local now = time()
	for k,rows in pairs(seen) do for i=#rows,1,-1 do if rows[i].expires<now-86400 then table.remove(rows,i) end end;if #rows==0 then seen[k]=nil end end
	local groups={}
	local expiredPrefix = AUCTION_EXPIRED_MAIL_SUBJECT and AUCTION_EXPIRED_MAIL_SUBJECT:gsub("%%s", ""):gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0")
	for i = 1, (GetInboxNumItems() or 0) do
		local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
		if subject and daysLeft then
			local exp = now + math.floor(daysLeft * 86400)
				local invoiceType, itemName, _, bid, buyout, _, cut, _, _, _, count = GetInboxInvoiceInfo(i)
				local id,n,kind,unit,house
				if invoiceType == "seller" then
					id = IdForName(itemName)
					n = count or 1
					local total = (buyout and buyout > 0) and buyout or (bid or 0)
					kind,unit="sold",math.floor(total/math.max(n,1))
					house=MailHouse(sender,(bid and bid>0) and bid or total,cut)
				elseif expiredPrefix and subject:find("^" .. expiredPrefix) then
					if GetInboxItem then
						local _, iid, _, cnt = GetInboxItem(i, 1)
						id, n = iid, cnt
					end
					id = id or IdForName(subject:gsub("^" .. expiredPrefix, ""))
					kind,n="expired",n or 1
					house=MailHouse(sender)
				end
				if id and kind then
					local key=table.concat({ns.charKey,kind,id,n,unit or 0,subject,money or 0},"|")
					if house=="neutral" then key=key.."|neutral" end
					groups[key]=groups[key] or {}
					local group
					for _,g in ipairs(groups[key]) do if math.abs(g.expires-exp)<=180 then group=g break end end
					if not group then group={expires=exp,count=0,id=id,n=n,kind=kind,unit=unit,subject=subject,money=money or 0,house=house};groups[key][#groups[key]+1]=group end
					group.count=group.count+1
				end
		end
	end
	local noted=false
	for key,groupsForKey in pairs(groups) do
		seen[key]=seen[key] or {}
		for _,g in ipairs(groupsForKey) do
			local old
			for _,r in ipairs(seen[key]) do if math.abs(r.expires-g.expires)<=180 then old=r break end end
			if not old then
				local legacy=0
				for hour=math.floor(g.expires/3600)-1,math.floor(g.expires/3600)+1 do
					if (ns.db.mailSeen or {})[ns.charKey.."|"..g.subject.."|"..g.money.."|"..hour] then legacy=1 end
				end
				-- counted by a version that kept one house: don't count that mail again
				if g.house=="neutral" then for _,r in ipairs(seen[key:gsub("|neutral$","")] or {}) do
					if not r.split and math.abs(r.expires-g.expires)<=180 then legacy=math.max(legacy,r.count) end
				end end
				old={expires=g.expires,count=legacy,split=true};seen[key][#seen[key]+1]=old
			end
			for i=old.count+1,g.count do Note(g.id,g.kind,g.n,g.unit,g.house) noted=true end
			old.count=math.max(old.count,g.count)
		end
	end
	-- only a new sale changes what prices are based on; forgetting them all on every read made every plan slow
	if noted and ns.ClearPrices then ns.ClearPrices() end
end
ns.ReadAuctionMail = ReadMail

-- one read half a second after an inbox update, however many updates come in that half second
local readQueued
local function QueueRead()
	if readQueued then return end
	readQueued = true
	C_Timer.After(0.5, function() readQueued = false ns.Timed("auction mail", ReadMail) end)
end

-- the game finished loading an item name: read the inbox again if a mail was waiting for it
local function OnItemName(id)
	if not id or not nameless[id] then return end
	local name = ns.GetItemInfo(id)
	if not name then return end
	nameless[id] = nil
	if not nameToId[name] then nameToId[name] = id end
	if missed[name] then missed[name] = nil QueueRead() end
end

-- ---------------------------------------------------------------------------
-- The "Post" part of the auction house panel
-- ---------------------------------------------------------------------------

local function Btn(parent, text, w, tip, fn)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 24)
	b:SetText(text)
	b:SetScript("OnClick", fn)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self:GetText() or text)
		GameTooltip:AddLine(self.tip or tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function Build(panel)
	if ui then return end
	ui = {}
	ns._PostUI = ui
	panel:SetHeight(222 + 150 + 128)
	local top = -372
	local line = panel:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(0.5, 0.45, 0.3, 0.6)
	line:SetSize(280, 1)
	line:SetPoint("TOPLEFT", 10, top)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, top - 8)
	title:SetText("Post what to sell")
	ui.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ui.info:SetPoint("TOPLEFT", 10, top - 26)
	ui.info:SetWidth(280)
	ui.info:SetJustifyH("LEFT")
	ui.start = Btn(panel, "Post my sell list", 280,
		"Spare mats from the Sell tab and things you made that nothing needs, from your bags. You see the list first, then click Post for each one.",
		ns.StartPosting)
	ui.start:SetPoint("TOPLEFT", 10, top - 62)
	ui.go = Btn(panel, "Post", 200, "", function()
		if not p then return end
		if p.state == "ready" then DoPost()
		elseif p.state == "low" then p.price = p.floor p.state = "ready" DoPost()
		elseif p.state == "fail" then Search() end
	end)
	ui.go:SetPoint("TOPLEFT", 10, top - 62)
	ui.skip = Btn(panel, "Skip", 74, "Don't post this one now; go to the next.", function() Advance() end)
	ui.skip:SetPoint("LEFT", ui.go, "RIGHT", 6, 0)
	ui.never = Btn(panel, "Never post", 137, "Take this item off your sell list for good and go to the next. Undo: right-click it under 'Your hold list' on the Sell tab.", function()
		local it = p and p.list[p.i]
		if it then ns.VetoPost(it.id) end
		Advance()
	end)
	ui.stop = Btn(panel, "Stop posting", 137, "Stops here.", ns.StopPosting)
	ui.stop:SetPoint("TOPLEFT", 10, top - 92)
	ui.never:SetPoint("LEFT", ui.stop, "RIGHT", 6, 0)
	ui.vetoed = Btn(panel, "Removed (0)", 137, "Items you took off your sell list. Click to see them and put any back.", function() ns.ShowVetoed() end)
	ui.vetoed:SetPoint("TOPLEFT", 10, top - 92)
end

Update = function()
	if not ui then return end
	if not p then
		ui.go:Hide() ui.skip:Hide() ui.stop:Hide() ui.never:Hide()
		ui.start:Show()
		local nv = 0
		for _ in pairs(S().hold or {}) do nv = nv + 1 end
		ui.vetoed:SetText("Removed (" .. nv .. ")")
		ui.vetoed:SetShown(nv > 0)
		local ok, list = ns.TryPlan("Post list", ns.PostList)
		ui.start:SetEnabled(ok)
		if not ok then ui.info:SetText(ns.PlannerErrorText("Post list")) return end
		local vok, vendor = ns.TryPlan("Vendor list", ns.VendorSellList)
		if not vok then ui.start:Disable() ui.info:SetText(ns.PlannerErrorText("Vendor list")) return end
		ui.info:SetText((ok and #list > 0) and (#list .. " thing" .. (#list == 1 and "" or "s") .. " in your bags to sell. " .. DIM .. "Floor: " .. (S().floorPct or 70) .. "% of the usual price (/cc floor).|r")
			or (DIM .. "Nothing to post from your bags." .. (#vendor > 0 and " Some spare mats pay more at a vendor: use 'CowCraft: sell spare' there." or " Spare mats in the bank? Withdraw them first.") .. "|r"))
		return
	end
	ui.start:Hide()
	ui.go:Show() ui.skip:Show() ui.stop:Show() ui.never:Show() ui.vetoed:Hide()
	local it = Cur()
	if not it then return end
	local head = ("%d/%d  %s x%d"):format(p.i, #p.list, ns.ItemLink(it.id), it.qty)
	local s, label, enabled, txt = p.state, "Post", true, ""
	local each = p.price and ns.Money(p.price) or "?"
	if s == "search" or s == "wait" then
		txt, label, enabled = DIM .. "checking the competition...|r", "Looking...", false
	elseif s == "ready" then
		txt = p.low and ("Cheapest other seller: " .. ns.Money(p.low) .. ". You undercut by 1c.") or (DIM .. "Nobody else is selling it: a bit over the usual price.|r")
		local dep = ns.DepositPer and ns.DepositPer(it.id, House())
		if dep and p.price then
			txt = txt .. "\n" .. DIM .. ("Deposit ~%s, you'd get ~%s after the %d%% cut."):format(ns.Money(math.floor(dep * it.qty + 0.5)), ns.Money(math.floor(p.price * it.qty * (1 - ns.AHCut(House())))), ns.AHCut(House()) * 100) .. "|r"
		end
		label = ("Post %d at %s"):format(it.qty, each)
	elseif s == "low" then
		txt = BAD .. ("Cheapest is %s, under your floor %s."):format(ns.Money(p.low or 0), ns.Money(p.floor or 0)) .. "|r Skip and wait, or post at the floor."
		label = "Post at floor " .. ns.Money(p.floor or 0)
	elseif s == "noprice" then
		txt, enabled = BAD .. "No price anywhere yet: scan first, or post it by hand.|r", false
	elseif s == "posting" then
		txt, label, enabled = DIM .. "posting...|r", "Posting...", false
	elseif s == "fail" then
		txt, label = BAD .. "That didn't post (not enough money for the deposit, or the AH said no).|r", "Try again"
	end
	ui.info:SetText(head .. "\n" .. txt)
	ui.go:SetText(label)
	if enabled then ui.go:Enable() else ui.go:Disable() end
end
ns.UpdatePost = Update

ns.OnAHPanelBuilt = ns.OnAHPanelBuilt or {}
table.insert(ns.OnAHPanelBuilt, function(panel) Build(panel) Update() end)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_AUCTION_CREATED",
	"AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_SHOW", "MAIL_INBOX_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local function OnEvent(_, event, a1, a2)
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then OnCommodity(a1)
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then OnItem(a1)
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then OnCreated()
	elseif event == "AUCTION_MULTISELL_UPDATE" then if a1 and a2 and a1 == a2 then OnCreated() end
	elseif event == "AUCTION_MULTISELL_FAILURE" then if p and p.state == "posting" then p.state = "fail" Update() end
	elseif event == "AUCTION_HOUSE_SHOW" then Update()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if p then ns.say(("auction house closed: posting stopped after %d auction%s."):format(p.posted, p.posted == 1 and "" or "s")) end
		p = nil
	elseif event == "MAIL_INBOX_UPDATE" then
		QueueRead()
	elseif event == "GET_ITEM_INFO_RECEIVED" then OnItemName(a1)
	end
end
ev:SetScript("OnEvent", OnEvent)
ns._PostEvent = function(event, a1, a2) OnEvent(ev, event, a1, a2) end
