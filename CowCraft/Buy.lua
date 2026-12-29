-- CowCraft buying, without Auctionator: a queue of the mats this character is missing, bought
-- one item at a time at the auction house. Blizzard needs your click for every purchase, so each
-- item takes two clicks: "Buy" (asks the AH for the exact price) and "Confirm" (pays it).
-- Never buys above the price cap (/cc cap, % of the usual price) unless you click "Buy anyway",
-- and never your own auctions.

local ADDON, ns = ...

local GOOD, BAD, DIM, HEAD = "|cff40ff40", "|cffff5050", "|cffa0a0a0", "|cffffd100"

local q          -- { list = {{id, qty, cap, price}}, i, state, avail, availCost, unit, total, bought, spent, all }
local ui
function ns.BuyRunning() return q~=nil end

local function AH() return C_AuctionHouse end
local function Cur() return q and q.list[q.i] end

-- Cheapest route: for a missing material this character can make (smelting, bolts, cured hides,
-- or any recipe it has learned), compare buying it with buying its mats and making it, a few
-- levels deep (ore -> bar -> bronze). Mats you already own count as free, once.
local function Producers(key)
	return ns.AutoProducers(key or ns.charKey)
end

local function UnitCost(id)
	if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] then return ns.VendorBuyPrice(id), true end
	return ns.Price(id), false
end

-- returns cost (nil = unknown), buys {id = qty}, vendor {id = qty}, made {id = qty}, and the other
-- way's cost and buys (making it when it's bought, or nil). force "make" / "buy" picks the way for
-- this item (your pick in the shopping list); otherwise the cheaper one.
local function Route(id, qty, prod, free, depth, force)
	local unit, isVendor = UnitCost(id)
	local buyCost = unit and unit * qty
	local p = prod[id]
	if isVendor or not p or depth >= 4 then
		if isVendor then return buyCost or 0, {}, { [id] = qty }, {} end
		return buyCost, { [id] = qty }, {}, {}
	end
	-- try making it, on a copy of the free stock so a rejected route uses nothing
	local trial = setmetatable({}, { __index = free })
	local crafts = math.ceil(qty / (p.made or 1))
	local cost, known, buys, vend, made = 0, true, {}, {}, { [id] = crafts * (p.made or 1) }
	for _, m in ipairs(p.mats) do
		local want = m[2] * crafts
		local have = math.min(trial[m[1]] or 0, want)
		trial[m[1]] = (trial[m[1]] or 0) - have
		want = want - have
		if want > 0 then
			local c2, b2, v2, m2 = Route(m[1], want, prod, trial, depth + 1)
			if c2 then cost = cost + c2 else known = false end
			for k, v in pairs(b2) do buys[k] = (buys[k] or 0) + v end
			for k, v in pairs(v2) do vend[k] = (vend[k] or 0) + v end
			for k, v in pairs(m2) do made[k] = (made[k] or 0) + v end
		end
	end
	if not known then cost = nil end
	-- make it when that's cheaper, or when your own mats cover it all (no price needed)
	local make
	if force == "make" then make = true
	elseif force == "buy" then make = false
	else make = cost and (not buyCost or cost < buyCost) end
	if make then
		for k, v in pairs(trial) do if rawget(trial, k) ~= nil then free[k] = v end end
		return cost, buys, vend, made, buyCost, { [id] = qty }
	end
	return buyCost, { [id] = qty }, {}, {}, cost, buys
end

-- your pick per item this session: "make" (buy its mats, e.g. ore, and make it) or "buy"
ns.makePick = ns.makePick or {}

-- what a route buys, e.g. "20 Copper Ore"
local function BuysText(buys)
	local t = {}
	for bid, n in pairs(buys or {}) do table.insert(t, math.ceil(n) .. " " .. ns.ItemName(bid)) end
	table.sort(t)
	return table.concat(t, ", ")
end
local function MakeVerb(prof) return prof == "Mining" and "smelt" or "make" end

-- rewrites the buy list: each item either stays, or is replaced by the mats to make it
-- (e.note says what to make and what it saves)
function ns.CheapestRoutes(order, reserved, key)
	key=key or ns.charKey
	local prod = Producers(key)
	local free = {}
	setmetatable(free, { __index = function(t, k) local n = math.max((ns.Owned(k) or 0)+(ns.InMailbox and ns.InMailbox(k,key) or 0) - (reserved and reserved[k] or 0), 0) rawset(t, k, n) return n end })
	-- what the list itself still needs is not free to use for something else
	for _, e in ipairs(order) do free[e.id] = 0 end
	local out, by = {}, {}
	local function add(e2)
		local cur = by[e2.id]
		if cur then cur.qty = cur.qty + e2.qty if e2.note and not cur.note then cur.note = e2.note end
		else by[e2.id] = e2 table.insert(out, e2) end
	end
	for _, e in ipairs(order) do
		if prod[e.id] then
			local unit = UnitCost(e.id)
			local buyCost = unit and unit * e.qty
			local pick = key==ns.charKey and ns.makePick[e.id] or nil
			local cost, buys, vend, made, altCost, altBuys = Route(e.id, e.qty, prod, free, 0, pick)
			local verb = MakeVerb(prod[e.id].prof)
			if made[e.id] then
				local names = {}
				for mid, n in pairs(made) do if mid ~= e.id then table.insert(names, math.ceil(n) .. " " .. ns.ItemName(mid)) end end
				table.sort(names)
				local save = buyCost and cost and buyCost - cost
				local note = verb .. " " .. math.ceil(made[e.id]) .. " " .. ns.ItemName(e.id) .. " yourself"
					.. (#names > 0 and (" (first " .. table.concat(names, ", ") .. ")") or "")
					.. (save and save > 0 and (" (saves " .. ns.Coins(save, 10) .. " vs buying " .. ns.ItemName(e.id) .. ")")
						or save and save < 0 and (" (costs " .. ns.Coins(-save, 10) .. " more than buying " .. ns.ItemName(e.id) .. ", your pick)")
						or (not buyCost and " (no price for it)" or (not cost and " (no price for the mats)" or "")))
				local vnames = {}
				for vid, n in pairs(vend) do table.insert(vnames, n .. " " .. ns.ItemName(vid)) end
				if #vnames > 0 then note = note .. "; vendor: " .. table.concat(vnames, ", ") end
				e.route = note
				local any = false
				for bid, n in pairs(buys) do
					any = true
					local price = ns.Price(bid)
					local cap = price and math.ceil(price * (ns.db.settings.capPct or 150) / 100) or nil
					add({ id = bid, qty = n, price = price, cap = cap, prof = e.prof, lead = e.lead, note = note, forId = e.id,
						mail = ns.InMailbox and ns.InMailbox(bid,key) or 0,
						swap = { id = e.id, to = "buy", qty = e.qty, cost = buyCost, mine = cost, verb = verb } })
				end
				if not any then
					ns._routeCovered = ns._routeCovered or {}
					table.insert(ns._routeCovered, { id = e.id, qty = e.qty, note = note })
				end
			else
				-- buying it: still offer making it, with what that takes (e.g. 20 Copper Ore)
				if altBuys and next(altBuys) then
					e.swap = { id = e.id, to = "make", cost = altCost, mine = UnitCost(e.id) and UnitCost(e.id) * e.qty, buys = altBuys, verb = verb }
				end
				add(e)
			end
		else
			e.note = ns.ConversionHint(e.id, key) or e.note
			add(e)
		end
	end
	return out
end

-- what a buy covers, in words: true = the route, a number = that many steps, else the current step
function ns.RouteText()
	return (ns.db.settings.tierKeep == false) and "the route to 300" or "your leveling stock (this tier + next)"
end
-- the professions the AH arrows change: the "For:" pick, else all of this character's crafting ones
local function StepProfs()
	local f = ns.BuyFocus and ns.BuyFocus()
	local list = {}
	for _, p in ipairs(ns.MyCraftProfs()) do if not f or f[p] then table.insert(list, p) end end
	return list
end
-- how many steps "Buy" covers for those professions (the arrows; the bank's arrows set the same
-- per-profession numbers). mixed = they differ.
local function BuySteps()
	local hi, lo
	for _, p in ipairs(StepProfs()) do
		local n = ns.StepsAhead(ns.charKey, p)
		hi, lo = math.max(hi or n, n), math.min(lo or n, n)
	end
	return hi or 1, (hi or 1) ~= (lo or 1)
end

function ns.StepsText(all)
	if all == true then return ns.RouteText() end
	if type(all) == "number" then return "your " .. ns.StepsLabel(all) end
	local n, mixed = BuySteps()
	if not mixed then return "your " .. ns.StepsLabel(n) end
	local parts = {}
	for _, p in ipairs(StepProfs()) do table.insert(parts, p .. " " .. ns.StepsAhead(ns.charKey, p)) end
	return "your picked steps (" .. table.concat(parts, ", ") .. ")"
end
local MAX_STEPS = ns.MAX_STEPS or 10

-- missing mats for every crafting profession of this character: this step, the next few, or the route to 300.
-- Distinct professions need distinct quantities; account stock/mail is deducted once.
-- only: a profession, a set of them, false for all, nil for ns.BuyFocus(). Mats for what you're
-- leveling (bank profession selection) come first.
function ns.ShoppingPlan(key, all, only)
	key=key or ns.charKey
	if only == nil and key==ns.charKey then only = ns.BuyFocus() end
	if only == false then only = nil end
	if type(only) == "string" then only = { [only] = true } end
	local lead = key==ns.charKey and ns.BankFocus and ns.BankFocus() or {}
	local c = ns.db.chars[key]
	local by, order = {}, {}
	for prof in pairs(c and c.profs or {}) do
		local p = ns.CanonicalProf(prof) or prof
		if ns.CRAFT_GUIDES[p] and (not only or only[p]) then
			local pr = c.profs[prof]
			local capped = pr.max and pr.max < 300 and pr.skill >= pr.max
			if not capped then
				local missing, covered = ns.BuyList(key, p, all)
				local function add(it, amount)
					local e = by[it.id]
					if not e then
						e = { id=it.id, need=0, prof=p, cap=it.cap, price=it.price }
						by[it.id] = e order[#order + 1] = e
					end
					e.need = e.need + amount
					if lead[p] then e.lead = true end
				end
				for _, it in ipairs(missing) do add(it, it.need) end
				for _, it in ipairs(covered or {}) do add(it, it.qty) end
			end
		end
	end
	local reserved, covered, missing = {}, {}, {}
	-- Other selected current work owns its material allocation even if the AH
	-- panel is focused on a different profession. Future reserve does not inflate buys.
	for id, n in pairs(ns.BuildDemand()) do
		for _, u in ipairs(n.uses) do
			if u.soon and not u.via then reserved[id] = (reserved[id] or 0) + u.amount end
		end
	end
	for _, e in ipairs(order) do
		reserved[e.id] = math.max(reserved[e.id] or 0, e.need)
		e.have, e.mail = ns.Owned(e.id), ns.InMailbox and ns.InMailbox(e.id,key) or 0
		e.price = e.price or ns.Price(e.id)
		e.cap = e.cap or (e.price and math.ceil(e.price * (ns.db.settings.capPct or 150) / 100))
		e.qty = math.max(e.need - e.have - e.mail, 0)
		if e.qty > 0 then missing[#missing + 1] = e
		else covered[#covered + 1] = { id=e.id, qty=e.need, have=e.have, mail=e.mail } end
	end
	order = missing

	-- leveling professions first, keeping each profession's own order
	for i, e in ipairs(order) do e.n = i end
	table.sort(order, function(x, y)
		if (x.lead or false) ~= (y.lead or false) then return x.lead == true end
		return x.n < y.n
	end)

	ns._routeCovered = nil
	order = ns.CheapestRoutes(order, reserved,key)
	-- made entirely from mats you already own: shown with what you have
	for _, it in ipairs(ns._routeCovered or {}) do table.insert(covered, { id = it.id, qty = it.qty, note = it.note }) end
	ns._routeCovered = nil
	return order, covered
end
function ns.AHBuyList(all, only)
	return ns.ShoppingPlan(ns.charKey,all,only)
end

local Update

-- this character's bags and bank right now: the game's own count (it remembers the bank between
-- visits), or CowCraft's count from the last bank visit, whichever is higher
local function HereCount(id)
	local f = (C_Item and C_Item.GetItemCount) or GetItemCount
	local bags = f and f(id) or 0
	local both = f and f(id, true) or 0
	local c = ns.db.chars[ns.charKey]
	local bank = math.max(both - bags, 0, c and c.bank and c.bank[id] or 0)
	return bags, bank
end
ns.HereCount = HereCount
-- everything you own of it (alts and warband bank too), with this character's part counted live
local function LiveOwned(id)
	local total = ns.Owned(id)
	local c = ns.db.chars[ns.charKey]
	local saved = c and ((c.bags[id] or 0) + (c.bank[id] or 0)) or 0
	local bags, bank = HereCount(id)
	return total - saved + bags + bank, bags, bank
end

-- before buying an item: look in bags and bank again. Got some since the list was made (withdrawn,
-- looted, mailed in)? Buy that many fewer; none left to buy -> warn and wait for your click.
local function Recheck(it)
	local now, bags, bank = LiveOwned(it.id)
	it.bags, it.bank = bags, bank
	if it.haveAt and now > it.haveAt then
		it.qty = it.qty - (now - it.haveAt)
		it.haveAt = now
	end
	return it.qty > 0
end

local function Search()
	local it = Cur()
	if not it then return end
	if not q.anyway and not Recheck(it) then
		q.state = "have"
		return Update()
	end
	if it.qty <= 0 then it.qty = it.orig or 1 end
	if ns.ScanRunning and ns.ScanRunning() then
		q.state = "wait"
		C_Timer.After(1, function() if q and q.state == "wait" then Search() end end)
		return Update()
	end
	local A = AH()
	if A.IsThrottledMessageSystemReady and not A.IsThrottledMessageSystemReady() then
		C_Timer.After(0.25, Search)
		return
	end
	q.state = "search"
	q.token = (q.token or 0) + 1
	local t = q.token
	pcall(A.SendSearchQuery, A.MakeItemKey(it.id), ns.AHSorts(it.id), true)
	C_Timer.After(6, function()
		if q and q.token == t and q.state == "search" then q.state = "none" Update() end
	end)
	Update()
end

local function Advance()
	if not q then return end
	q.i = q.i + 1
	q.unit, q.total, q.avail, q.availCost, q.anyway = nil, nil, nil, nil, nil
	if q.i > #q.list then
		ns.say(("shopping done: bought %d item%s for %s."):format(q.bought, q.bought == 1 and "" or "s", ns.Coins(q.spent)))
		q = nil
		ns.ClearPrices() ns.cache = nil
		if ns.Changed then ns.Changed() end
		return Update()
	end
	Search()
end

-- search results: how many can we get at or under the cap (others' auctions only)
local function OnResults(id)
	if not q or q.state ~= "search" then return end
	local it = Cur()
	if not it or it.id ~= id then return end
	local A = AH()
	local n = A.GetNumCommoditySearchResults(id) or 0
	local got, cost, cheapest = 0, 0, nil
	for i = 1, n do
		local r = A.GetCommoditySearchResultInfo(id, i)
		if r and r.unitPrice then
			local mine = r.numOwnerItems or 0
			local qty = (r.quantity or 0) - mine
			if qty > 0 then
				cheapest = cheapest or r.unitPrice
				if it.cap and r.unitPrice > it.cap then break end
				local take = math.min(qty, it.qty - got)
				got, cost = got + take, cost + take * r.unitPrice
				if got >= it.qty then break end
			end
		end
	end
	q.avail, q.availCost, q.cheapest = got, cost, cheapest
	q.state = (got > 0) and "ready" or (cheapest and "pricey" or "none")
	Update()
end

-- click 1: ask for the exact price of `n`
local function StartBuy(n)
	local it = Cur()
	if not it or not n or n <= 0 then return end
	if not q.anyway then
		ns.ScanBags(true)
		local ok,list=ns.TryPlan("Buy final check",ns.AHBuyList,q.all,q.only)
		if not ok then return end
		local allowed=0;for _,e in ipairs(list) do if e.id==it.id then allowed=e.qty break end end
		Recheck(it);n=math.min(n,it.qty,allowed)
		if n<=0 then q.state="have" return Update() end
	end
	q.buyQty = n
	q.state = "quote"
	local ok = pcall(AH().StartCommoditiesPurchase, it.id, n)
	if not ok then q.state = "fail" end
	Update()
end

-- AH answers with the price
local function OnPrice(unit, total)
	if not q or q.state ~= "quote" then return end
	local it = Cur()
	if type(unit)~="number" or type(total)~="number" or unit<=0 or total<=0 then q.state="fail" return Update() end
	q.unit, q.total = unit, total
	q.state = (it.cap and unit > it.cap and not q.force) and "toohigh" or "confirm"
	Update()
end

-- click 2: pay
local function Confirm()
	local it = Cur()
	if not it or q.state ~= "confirm" then return end
	if not q.anyway then
		ns.ScanBags(true)
		local ok,list=ns.TryPlan("Buy final check",ns.AHBuyList,q.all,q.only)
		if not ok then return end
		local allowed=0;for _,e in ipairs(list) do if e.id==it.id then allowed=e.qty break end end
		if not Recheck(it) or math.min(it.qty,allowed)<q.buyQty then
			pcall(AH().CancelCommoditiesPurchase);q.state="have"
			ns.say("shopping needs changed: quote canceled. Review the shopping list again.")
			return Update()
		end
	end
	if it.cap and not q.force and (q.unit>it.cap or q.total>it.cap*q.buyQty) then q.state="toohigh" return Update() end
	q.state = "buying"
	local ok = pcall(AH().ConfirmCommoditiesPurchase, it.id, q.buyQty)
	if not ok then q.state = "fail" end
	Update()
end

local function OnSuccess()
	if not q or q.state ~= "buying" then return end
	local it = Cur()
	q.bought = q.bought + q.buyQty
	q.spent = q.spent + (q.total or 0)
	ns.say(("bought %d %s for %s."):format(q.buyQty, ns.ItemLink(it.id), ns.Coins(q.total or 0)))
	q.force = nil
	-- still short (the max price stopped us)? say so, then go on
	it.qty = it.qty - q.buyQty
	if it.qty > 0 then
		ns.say(("still %d %s short: nothing more under your price cap right now."):format(it.qty, ns.ItemName(it.id)))
	end
	Advance()
end

local function OnFail()
	if not q or (q.state ~= "buying" and q.state ~= "quote") then return end
	q.state = "fail"
	Update()
end

local Quality, Icon = ns.QualityColor, ns.ItemIcon
local function ShowDialog(t) return ns.Dialog(t) end

-- ---------------------------------------------------------------------------
-- Purchases still in the mailbox: every AH purchase (CowCraft's, Auctionator's or Blizzard's) is
-- remembered until it reaches your bags or bank. Until then the buy lists count it as yours
-- (ns.InMailbox), so nothing is bought twice. Each mailbox visit checks the real inbox: whatever
-- isn't there any more is forgotten (taken out, then used for crafting, is fine too).
-- ---------------------------------------------------------------------------

local function Pending(key)
	local c = ns.db and ns.db.chars and ns.db.chars[key or ns.charKey]
	if not c then return {} end
	c.ahPending = c.ahPending or {}
	return c.ahPending
end

local lastQuote
if C_AuctionHouse and hooksecurefunc then
	pcall(hooksecurefunc, C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, qty) lastQuote = { id = id, qty = qty } end)
	pcall(hooksecurefunc, C_AuctionHouse, "PlaceBid", function() lastQuote = { item = true } end)
end

local function Have(id)
	return (GetItemCount and GetItemCount(id, true)) or 0   -- bags + bank
end

-- a commodity purchase fires both COMMODITY_PURCHASE_SUCCEEDED and AUCTION_HOUSE_PURCHASE_COMPLETED:
-- count it once (the second one finds no pending quote and is ignored)
local function RememberPurchase()
	local qd = lastQuote
	lastQuote = nil
	if not qd then return end
	local p = Pending()
	if qd.id then
		for _, e in ipairs(p) do
			if e.id == qd.id then e.qty, e.t = (e.qty or 0) + (qd.qty or 0), time() return end
		end
	end
	-- remember how many you had, so the entry clears once they're in your bags or bank
	table.insert(p, { id = qd.id, qty = qd.qty, t = time(), item = qd.item, had = qd.id and Have(qd.id) or nil })
end

-- drop purchases that have arrived in your bags or bank (and blanks left by older versions).
-- Runs on every bag change too, so taking them out and crafting with them right away still clears.
local function Prune()
	local p = Pending()
	for i = #p, 1, -1 do
		local e = p[i]
		if not e.id and not e.item then table.remove(p, i)
		elseif e.id and e.had and e.qty and Have(e.id) >= e.had + e.qty then table.remove(p, i) end
	end
end

-- how many of an item this character bought on the AH that are still in its mailbox
function ns.InMailbox(id, key)
	if key and key ~= ns.charKey then return 0 end
	Prune()
	local n = 0
	for _, e in ipairs(Pending()) do if e.id == id then n = n + (e.qty or 0) end end
	return n
end

-- forget one item's mailbox entry ("not in my mail any more")
function ns.ForgetMailbox(id)
	local p = Pending()
	for i = #p, 1, -1 do if p[i].id == id then table.remove(p, i) end end
	if Update then Update() end
end

local function Ago(t)
	local s = time() - (t or time())
	if s < 90 then return "just now" end
	if s < 3600 then return math.floor(s / 60) .. " min ago" end
	if s < 86400 then return math.floor(s / 3600) .. " h ago" end
	return math.floor(s / 86400) .. " days ago"
end
ns.AgoText = Ago

function ns.MailboxBoughtAt(id)
	for _, e in ipairs(Pending()) do if e.id == id then return e.t end end
end

-- the mailbox is open and its inbox loaded: purchases are only as many as the inbox really holds
local RECENT = 30   -- a purchase this fresh may not have arrived yet: leave it alone
local function Reconcile()
	if #Pending() == 0 then return end
	local n, total = 0, 0
	if GetInboxNumItems then n, total = GetInboxNumItems() end
	n, total = n or 0, total or n or 0
	local inMail, won = {}, 0
	for i = 1, n do
		if GetInboxInvoiceInfo and GetInboxInvoiceInfo(i) == "buyer" then won = won + 1 end
		if GetInboxItem then
			for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
				local _, iid, _, cnt = GetInboxItem(i, j)
				if iid then inMail[iid] = (inMail[iid] or 0) + (cnt or 1) end
			end
		end
	end
	-- more mail than the inbox shows (over 50): what we can't see may still be there
	if total > n then return end
	local p = Pending()
	for i = #p, 1, -1 do
		local e = p[i]
		if time() - (e.t or 0) >= RECENT then
			if e.id then
				local left = inMail[e.id] or 0
				if left <= 0 then table.remove(p, i)
				elseif e.qty and left < e.qty then e.qty = left end
			elseif won == 0 then
				table.remove(p, i)
			end
		end
	end
end

local mailEv = CreateFrame("Frame")
for _, e in ipairs({ "MAIL_INBOX_UPDATE", "BAG_UPDATE_DELAYED", "COMMODITY_PURCHASE_SUCCEEDED", "AUCTION_HOUSE_PURCHASE_COMPLETED" }) do
	pcall(mailEv.RegisterEvent, mailEv, e)
end
mailEv:SetScript("OnEvent", function(_, event)
	if event == "COMMODITY_PURCHASE_SUCCEEDED" or event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		RememberPurchase()
		if Update then Update() end
	elseif event == "MAIL_INBOX_UPDATE" then
		Reconcile()   -- the auction house panel redraws when it opens
	elseif event == "BAG_UPDATE_DELAYED" then
		if #Pending() > 0 then Prune() end
	end
end)
ns._BuyReconcile = Reconcile

-- "Cheaper to make it yourself" lines for the shopping window
local function RouteNote(list, covered)
	local seen, lines = {}, {}
	for _, src in ipairs({ list or {}, covered or {} }) do
		for _, it in ipairs(src) do
			if it.note and not seen[it.note] then seen[it.note] = true table.insert(lines, "- " .. it.note) end
		end
	end
	if #lines == 0 then return "" end
	return "|cffffd100Making it yourself:|r\n" .. table.concat(lines, "\n") .. "\n\n"
end

-- "need 2, have 0" for a shopping row: why this many get bought
local function WhyText(it)
	if it.forId then return DIM .. "to " .. (it.swap and it.swap.verb or "make") .. " " .. ns.ItemName(it.forId) .. "|r" end
	if it.swap and it.swap.to == "make" then
		local s = it.swap
		local d = s.cost and s.mine and s.mine - s.cost
		return DIM .. "or " .. s.verb .. ": " .. BuysText(s.buys) .. (s.cost and (" ~" .. ns.Coins(s.cost, 10)) or "")
			.. (d and d > 0 and (GOOD .. " -" .. ns.Coins(d, 10)) or "") .. "|r"
	end
	if not it.need then return "" end
	local t = DIM .. "need " .. it.need .. ", have " .. (it.have or 0) .. ((it.have or 0) > 0 and (" (" .. ns.WhereText(it.id) .. ")") or "")
	if (it.mail or 0) > 0 then t = t .. " +" .. it.mail .. " in mail" end
	return t .. "|r"
end

function ns.StartBuying(all, only)
	if ns.ScanRunning and ns.ScanRunning() then return ns.say("wait for the price scan to finish (or cancel it) first.") end
	Prune()
	local ok, list, covered = ns.TryPlan("Buy list", ns.AHBuyList, all, only)
	if not ok then return end
	-- purchases still in the mailbox that this shopping trip counts as yours (x = they're not there)
	local mailRows, mailSeen = {}, {}
	local function MailRow(id, mail)
		if not mail or mail <= 0 or mailSeen[id] then return end
		mailSeen[id] = true
		table.insert(mailRows, { id = id, mailId = id, cells = {
			Quality(id) .. ns.ItemName(id) .. "|r",
			"x" .. mail,
			DIM .. "bought " .. Ago(ns.MailboxBoughtAt(id)) .. "|r",
			"", "",
		} })
	end
	for _, it in ipairs(list) do MailRow(it.id, it.mail) end
	for _, it in ipairs(covered or {}) do MailRow(it.id, it.mail) end
	-- what you already have: confirms CowCraft sees it (e.g. just taken out of the mailbox)
	local function HaveRows(rows)
		for _, it in ipairs(covered or {}) do
			table.insert(rows, { id = it.id, noAction = true, cells = {
				Quality(it.id) .. ns.ItemName(it.id) .. "|r",
				"0",
				WhyText({ need = it.qty, have = it.have or ns.Owned(it.id), mail = it.mail }),
				GOOD .. "have it|r",
				DIM .. ns.WhereText(it.id) .. "|r",
			} })
		end
	end
	local function AddMail(rows)
		if #mailRows == 0 then return end
		table.insert(rows, { noAction = true, cells = { HEAD .. "Still in your mailbox (counted as yours):|r", "", "", "", "" } })
		for _, r in ipairs(mailRows) do table.insert(rows, r) end
	end
	local mailAction = #mailRows > 0 and {
		text = "x",
		tip = "Not in your mailbox any more (already taken out and used)? Click to stop counting it, and the list is worked out again. Visiting a mailbox also checks this by itself.",
		fn = function(r) if r.mailId then ns.ForgetMailbox(r.mailId) ns.StartBuying(all,only) end end,
	} or nil
	local mailNote = #mailRows > 0 and "Purchases still in your mailbox are counted as yours, so they aren't bought again. Click x on one if it's not there any more.\n\n" or ""
	local cols = { { "Item", 170 }, { "Buy", 45, "RIGHT" }, { "Why", 150 }, { "Max each", 80, "RIGHT" }, { "About", 90, "RIGHT" } }
	if #list == 0 then
		if (not covered or #covered == 0) and #mailRows == 0 then
			return ns.say("nothing to buy for " .. ns.StepsText(all) .. " (vials, thread and other vendor items aren't included).")
		end
		local rows = {}
		HaveRows(rows)
		AddMail(rows)
		return ShowDialog({
			icon = "Interface\\Icons\\Achievement_Quests_Completed_08",
			title = "Nothing to buy",
			sub = "You already have the mats for " .. ns.StepsText(all) .. ":",
			cols = cols,
			rows = rows,
			rowAction = mailAction,
			note = mailNote .. "Vials, thread and other vendor items aren't included.",
			accept = "OK",
			info = true,
		})
	end
	local rows, total, unknown, count = {}, 0, 0, 0
	for _, it in ipairs(list) do
		local est = it.price and it.price * it.qty
		if est then total = total + est else unknown = unknown + 1 end
		count = count + it.qty
		local sw = it.swap
		table.insert(rows, { id = it.id, noAction = true, swap = sw, action = sw and {
			text = "<>",
			tip = sw.to == "make"
				and ("Buy " .. BuysText(sw.buys) .. " and " .. sw.verb .. " " .. ns.ItemName(sw.id) .. " yourself instead"
					.. (sw.cost and (": about " .. ns.Coins(sw.cost, 10)) or " (no price for the mats)")
					.. (sw.mine and (" vs " .. ns.Coins(sw.mine, 10) .. " for buying it") or "") .. ".")
				or ("Buy " .. sw.qty .. " " .. ns.ItemName(sw.id) .. " instead of " .. sw.verb .. "ing it"
					.. (sw.cost and (": about " .. ns.Coins(sw.cost, 10)) or " (no price for it)")
					.. (sw.mine and (" vs " .. ns.Coins(sw.mine, 10) .. " for the mats") or "") .. "."),
			fn = function(r) ns.makePick[r.swap.id] = r.swap.to ns.StartBuying(all,only) end,
		} or {text="Sources",tip="Character-aware farms and other acquisition options; buying remains manual",fn=function() ns.ShowFarm(it.id,ns.charKey) end}, cells = {
			Quality(it.id) .. ns.ItemName(it.id) .. "|r",
			BAD .. it.qty .. "|r",
			WhyText(it),
			it.cap and ns.Coins(it.cap) or (DIM .. "-|r"),
			est and ns.Coins(est) or (DIM .. "?|r"),
		} })
	end
	AddMail(rows)
	if covered and #covered > 0 then
		table.insert(rows, { noAction = true, cells = { DIM .. "Already have:|r", "", "", "", "" } })
		HaveRows(rows)
	end
	ShowDialog({
		icon = "Interface\\Icons\\INV_Misc_Coin_02",
		title = "Shop for " .. ns.StepsText(all),
		sub = "For " .. ns.BuyProfLabel() .. ": buys " .. count .. " of " .. #list .. " item" .. (#list == 1 and "" or "s") .. " (the Buy column), only what's still missing.",
		cols = cols,
		rows = rows,
		rowAction = mailAction,
		foot = "About " .. ns.Coins(total, 14) .. " in total" .. (unknown > 0 and ("|cffff5050 + " .. unknown .. " without a price|r") or "") .. ".",
		note = mailNote .. RouteNote(list, covered) .. "Nothing is bought until you click Confirm on each item, and never above the max price unless you click Buy anyway. Hover an item for its tooltip.",
		accept = "Start shopping",
		onAccept = function()
			for _, it in ipairs(list) do it.haveAt, it.orig = LiveOwned(it.id), it.qty end
			q = { list = list, i = 0, bought = 0, spent = 0, all = all, only=only }
			Advance()
		end,
	})
end

function ns.StopBuying()
	if q then
		ns.say(("shopping stopped: bought %d item%s for %s."):format(q.bought, q.bought == 1 and "" or "s", ns.Coins(q.spent)))
		if q.state == "quote" or q.state == "confirm" or q.state == "toohigh" then pcall(AH().CancelCommoditiesPurchase) end
	end
	q = nil
	Update()
end

-- ---------------------------------------------------------------------------
-- The "Buy missing mats" part of the CowCraft auction house panel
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
	ns._BuyUI = ui
	panel:SetHeight(222 + 150)
	local top = -222
	local line = panel:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(0.5, 0.45, 0.3, 0.6)
	line:SetSize(280, 1)
	line:SetPoint("TOPLEFT", 10, top)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, top - 8)
	title:SetText("Buy missing mats")
	ui.prof = Btn(panel, "For: all", 150,
		"Which profession to buy for. Starts with what you're leveling (the professions selected at the bank). Click to switch between your professions and all of them; with all, what you're leveling comes first.",
		function() ns.CycleBuyProf() Update() if ns.UpdateBankPanel then ns.UpdateBankPanel() end end)
	ui.prof:SetHeight(20)
	ui.prof:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, top - 4)
	ui.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ui.info:SetPoint("TOPLEFT", 10, top - 26)
	ui.info:SetWidth(280)
	ui.info:SetJustifyH("LEFT")
	-- [<] Next 2 steps [>]: the arrows pick how many steps the button buys for
	ui.step = Btn(panel, "Current steps", 101,
		"The mats this character is missing for the guide steps you picked in each crafting profession (the arrows pick how many, starting with the one it's on; the bank panel's arrows set the same numbers, per profession). You see the list and prices first.",
		function() ns.StartBuying(false) end)
	ui.step:SetPoint("TOPLEFT", 28, top - 62)
	local function Arrow(dir)
		local a = CreateFrame("Button", nil, panel)
		a:SetSize(20, 20)
		local tex = dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage"
		a:SetNormalTexture(tex .. "-Up") a:SetPushedTexture(tex .. "-Down") a:SetDisabledTexture(tex .. "-Disabled")
		a:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		a:SetScript("OnClick", function()
			-- every profession it covers goes to the same number (so "For: all" lines them up)
			local n = math.max(1, math.min(MAX_STEPS, BuySteps() + dir))
			for _, p in ipairs(StepProfs()) do ns.SetStepsAhead(ns.charKey, p, n) end
			Update()
		end)
		a:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(dir < 0 and "Fewer steps" or "More steps")
			local which = table.concat(StepProfs(), ", ")
			GameTooltip:AddLine("How many guide steps of " .. (which ~= "" and which or "your professions") .. " to work on, from the one you're on (1-" .. MAX_STEPS .. "). The same number is used by the bank's Withdraw and Deposit and the vendor reagent button, and shows under the bank's profession buttons.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		a:SetScript("OnLeave", GameTooltip_Hide)
		return a
	end
	ui.less = Arrow(-1)
	ui.less:SetPoint("RIGHT", ui.step, "LEFT", -1, 0)
	ui.more = Arrow(1)
	ui.more:SetPoint("LEFT", ui.step, "RIGHT", 1, 0)
	ui.route = Btn(panel, "Next tiers", 137,
		"Everything still missing for your leveling stock: this tier and the next (/cc tiers off = all the way to 300). You see the list and prices first.", function() ns.StartBuying(true) end)
	ui.route:SetPoint("LEFT", ui.more, "RIGHT", 4, 0)
	ui.route:SetWidth(127)
	ui.go = Btn(panel, "Buy", 200, "", function()
		if not q then return end
		local it = Cur()
		if q.state == "ready" then StartBuy(q.avail)
		elseif q.state == "confirm" then Confirm()
		elseif q.state == "toohigh" then q.force = true q.state = "confirm" Update()
		elseif q.state == "pricey" and q.cheapest then it.cap = nil q.state = "search" Search()
		elseif q.state == "have" then q.anyway = true it.qty = it.orig or 1 Search()
		elseif q.state == "fail" or q.state == "none" then Search() end
	end)
	ui.go:SetPoint("TOPLEFT", 10, top - 62)
	ui.skip = Btn(panel, "Skip", 74, "Skip this item and go to the next one.", function()
		if q and (q.state == "quote" or q.state == "confirm" or q.state == "toohigh") then pcall(AH().CancelCommoditiesPurchase) end
		q.force = nil
		Advance()
	end)
	ui.skip:SetPoint("LEFT", ui.go, "RIGHT", 6, 0)
	ui.stop = Btn(panel, "Stop shopping", 137, "Stops here. Nothing else is bought.", ns.StopBuying)
	ui.stop:SetPoint("TOPLEFT", 10, top - 92)
	ui.cap = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ui.cap:SetPoint("TOPLEFT", 10, top - 124)
	ui.cap:SetWidth(280)
	ui.cap:SetJustifyH("LEFT")
end

Update = function()
	-- closed: two whole buy lists for nobody to see (opening the auction house redraws it)
	if not ui or (ns.AHPanel and not ns.AHPanel:IsShown()) then return end
	ui.cap:SetText(DIM .. "Max price: " .. (ns.db.settings.capPct or 150) .. "% of the usual price (/cc cap 150).|r")
	local focus = ns.BuyFocus()
	ui.prof:SetText("For: " .. ((focus and not next(focus)) and "none" or ns.BuyProfLabel()))
	ui.prof:SetShown(#ns.MyCraftProfs() > 1 and not q)
	if not q then
		ui.go:Hide() ui.skip:Hide() ui.stop:Hide()
		ui.step:Show() ui.route:Show() ui.less:Show() ui.more:Show()
		local steps, mixed = BuySteps()
		ui.step:SetText(mixed and "Picked steps" or (steps == 1 and "Current step" or ("Next " .. steps .. " steps")))
		ui.less:SetEnabled(steps > 1) ui.more:SetEnabled(steps < MAX_STEPS)
		local ok, now = ns.TryPlan("Buy list", ns.AHBuyList, false)
		local ok2, all = ns.TryPlan("Full route buy list", ns.AHBuyList, true)
		if not ok or not ok2 then ui.info:SetText(ns.PlannerErrorText(not ok and "Buy list" or "Full route buy list")) return end
		Prune()
		local waiting = #Pending()
		if waiting > 0 then
			ui.cap:SetText("|cffffd100" .. waiting .. " purchase" .. (waiting == 1 and " is" or "s are") .. " still in your mailbox: counted as yours, never bought again.|r")
		end
		local f = ns.BuyFocus()
		if f and not next(f) then
			ui.less:SetEnabled(false) ui.more:SetEnabled(false)
			ui.info:SetText(DIM .. "No professions selected. Select one at the bank, or use For: to choose AH work.|r")
			return
		end
		local which = ns.StepsText(false):gsub("^your ", "")
		ui.info:SetText((ok and #now > 0) and (BAD .. #now .. " missing for your " .. (ns.BuyFocus() and (ns.BuyProfLabel() .. " ") or "") .. which .. "|r" .. (ok2 and (", " .. #all .. " for " .. ns.RouteText()) or "") .. ".")
			or (GOOD .. "You have the mats for your " .. which .. ".|r" .. ((ok2 and #all > 0) and (" " .. #all .. " missing for " .. ns.RouteText() .. ".") or "")))
		return
	end
	ui.step:Hide() ui.route:Hide() ui.less:Hide() ui.more:Hide()
	ui.go:Show() ui.skip:Show() ui.stop:Show()
	local it = Cur()
	if not it then return end
	local head = ("%d/%d  %s x%d"):format(q.i, #q.list, ns.ItemLink(it.id), math.max(it.qty, 0))
		.. (it.forId and (DIM .. "  to make " .. ns.ItemName(it.forId) .. "|r") or "")
	local s, label, enabled = q.state, "Buy", true
	local txt
	-- some already in your bags or bank: say so before anything is bought
	local hereTxt
	if (it.bags or 0) + (it.bank or 0) > 0 then
		local parts = {}
		if (it.bags or 0) > 0 then table.insert(parts, it.bags .. " in your bags") end
		if (it.bank or 0) > 0 then table.insert(parts, it.bank .. " in your bank") end
		hereTxt = "|cffffd100You already have " .. table.concat(parts, " and ") .. "|r"
	end
	if s == "have" then
		txt = (hereTxt or "|cffffd100You already have enough|r") .. BAD .. ": nothing left to buy.|r Skip it, or buy " .. (it.orig or 1) .. " anyway."
		label = "Buy anyway"
		hereTxt = nil
	elseif s == "search" or s == "wait" then
		txt = DIM .. (s == "wait" and "waiting for the price scan..." or "looking it up...") .. "|r"
		label, enabled = "Looking...", false
	elseif s == "ready" then
		txt = ("%d available for ~%s%s"):format(q.avail, ns.Coins(q.availCost), q.avail < it.qty and (BAD .. " (only these are under your max price)|r") or "")
		label = ("Buy %d (~%s)"):format(q.avail, ns.Coins(q.availCost, 10))
	elseif s == "quote" then
		txt, label, enabled = DIM .. "getting the exact price...|r", "Please wait...", false
	elseif s == "confirm" then
		txt = ("Exact price: %s for %d (%s each)."):format(ns.Coins(q.total or 0), q.buyQty, ns.Coins(q.unit or 0))
		label = "Confirm " .. ns.Coins(q.total or 0, 10)
	elseif s == "toohigh" then
		txt = BAD .. ("The price went up to %s each (your max is %s)."):format(ns.Coins(q.unit or 0), ns.Coins(it.cap or 0)) .. "|r"
		label = "Buy anyway"
	elseif s == "buying" then
		txt, label, enabled = DIM .. "buying...|r", "Buying...", false
	elseif s == "pricey" then
		txt = BAD .. ("None under your max (%s). Cheapest is %s each."):format(ns.Coins(it.cap or 0), ns.Coins(q.cheapest or 0)) .. "|r Skip it, or ignore the max."
		label = "Ignore max price"
	elseif s == "none" then
		txt, label = BAD .. "None for sale right now.|r", "Look again"
	elseif s == "fail" then
		txt, label = BAD .. "That didn't go through (someone may have bought them first).|r", "Try again"
	end
	if hereTxt then
		txt = hereTxt .. DIM .. " (counted: this buys the rest)|r\n" .. (txt or "")
	end
	ui.info:SetText(head .. "\n" .. (txt or ""))
	ui.go:SetText(label)
	if enabled then ui.go:Enable() else ui.go:Disable() end
end
ns.UpdateBuy = Update

ns.OnAHPanelBuilt = ns.OnAHPanelBuilt or {}
table.insert(ns.OnAHPanelBuilt, function(panel) Build(panel) Update() end)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
	"COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_CLOSED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local function OnEvent(_, event, a1, a2)
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then OnResults(a1)
	elseif event == "COMMODITY_PRICE_UPDATED" then OnPrice(a1, a2)
	elseif event == "COMMODITY_PRICE_UNAVAILABLE" or event == "COMMODITY_PURCHASE_FAILED" then OnFail()
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then OnSuccess()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if q then ns.say(("auction house closed: shopping stopped after %d item%s (%s)."):format(q.bought, q.bought == 1 and "" or "s", ns.Coins(q.spent))) end
		q = nil
	end
end
ev:SetScript("OnEvent", OnEvent)
ns._BuyEvent = function(event, a1, a2) OnEvent(ev, event, a1, a2) end

-- the step count changed (AH or bank arrows): both panels show the new number
ns.StepsChanged = function()
	if Update then pcall(Update) end
	if ns.UpdateBankPanel then pcall(ns.UpdateBankPanel) end
end
