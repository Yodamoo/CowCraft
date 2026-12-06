-- CowCraft buying, without Auctionator: a queue of the mats this character is missing, bought
-- one item at a time at the auction house. Blizzard needs your click for every purchase, so each
-- item takes two clicks: "Buy" (asks the AH for the exact price) and "Confirm" (pays it).
-- Never buys above the price cap (/cc cap, % of the usual price) unless you click "Buy anyway",
-- and never your own auctions.

local ADDON, ns = ...

local GOOD, BAD, DIM, HEAD = "|cff40ff40", "|cffff5050", "|cffa0a0a0", "|cffffd100"
local SORTS = { { sortOrder = 0, reverseSort = false } }

local q          -- { list = {{id, qty, cap, price}}, i, state, avail, availCost, unit, total, bought, spent, all }
local ui

local function AH() return C_AuctionHouse end
local function Cur() return q and q.list[q.i] end

-- missing mats for every crafting profession of this character: this step, or the route to 300.
-- The same item for two professions counts once, at the larger amount (never buys too much).
function ns.AHBuyList(all, only)
	if only == nil then only = ns.BuyProf() end
	if only == false then only = nil end
	local c = ns.db.chars[ns.charKey]
	local by, order = {}, {}
	for prof in pairs(c and c.profs or {}) do
		local p = ns.CanonicalProf and ns.CanonicalProf(prof) or prof
		if ns.CRAFT_GUIDES[p] and (not only or only == p) then
			local pr = c.profs[prof]
			local capped = pr.max and pr.max < 300 and pr.skill >= pr.max
			if not capped then
				for _, it in ipairs(ns.BuyList(ns.charKey, p, all)) do
					local e = by[it.id]
					if not e then
						e = { id = it.id, qty = 0, cap = it.cap, price = it.price, prof = p }
						by[it.id] = e
						table.insert(order, e)
					end
					e.qty = math.max(e.qty, it.qty)
				end
			end
		end
	end
	return order
end

local Update

local function Search()
	local it = Cur()
	if not it then return end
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
	pcall(A.SendSearchQuery, A.MakeItemKey(it.id), SORTS, true)
	C_Timer.After(6, function()
		if q and q.token == t and q.state == "search" then q.state = "none" Update() end
	end)
	Update()
end

local function Advance()
	if not q then return end
	q.i = q.i + 1
	q.unit, q.total, q.avail, q.availCost = nil, nil, nil, nil
	if q.i > #q.list then
		ns.say(("shopping done: bought %d item%s for %s."):format(q.bought, q.bought == 1 and "" or "s", ns.Money(q.spent)))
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
	q.unit, q.total = unit, total
	q.state = (it.cap and unit > it.cap and not q.force) and "toohigh" or "confirm"
	Update()
end

-- click 2: pay
local function Confirm()
	local it = Cur()
	if not it or q.state ~= "confirm" then return end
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
	ns.say(("bought %d %s for %s."):format(q.buyQty, ns.ItemLink(it.id), ns.Money(q.total or 0)))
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

function ns.StartBuying(all)
	if ns.ScanRunning and ns.ScanRunning() then return ns.say("wait for the price scan to finish (or cancel it) first.") end
	local list = ns.AHBuyList(all)
	if #list == 0 then
		return ns.say("nothing to buy: you have the mats for " .. (all and "the rest of your routes" or "your current steps") .. " (vials, thread and other vendor items aren't included).")
	end
	local lines, total, unknown = {}, 0, 0
	for i, it in ipairs(list) do
		if it.price then total = total + it.price * it.qty else unknown = unknown + 1 end
		if i <= 14 then
			table.insert(lines, ("%s x%d  %s"):format(ns.ItemName(it.id), it.qty, it.cap and ("max " .. ns.Money(it.cap) .. " each") or "|cffff5050no price: you check it before paying|r"))
		end
	end
	if #list > 14 then table.insert(lines, "and " .. (#list - 14) .. " more") end
	ns.Confirm(("CowCraft: shop for %s (" .. ns.BuyProfLabel() .. ")?\n\n%s\n\nAbout %s total%s. Nothing is bought until you click Confirm on each item, and never above the max price unless you click Buy anyway."):format(
		all and "the route to 300" or "your current steps", table.concat(lines, "\n"), ns.Money(total), unknown > 0 and (" + " .. unknown .. " without a price") or ""),
		function()
			q = { list = list, i = 0, bought = 0, spent = 0, all = all }
			Advance()
		end)
end

function ns.StopBuying()
	if q then
		ns.say(("shopping stopped: bought %d item%s for %s."):format(q.bought, q.bought == 1 and "" or "s", ns.Money(q.spent)))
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
	panel:SetHeight(146 + 150)
	local top = -146
	local line = panel:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(0.5, 0.45, 0.3, 0.6)
	line:SetSize(280, 1)
	line:SetPoint("TOPLEFT", 10, top)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, top - 8)
	title:SetText("Buy missing mats")
	ui.prof = Btn(panel, "For: all", 150,
		"Which profession to buy for. Click to switch between your professions and all of them. Bank Withdraw and the vendor reagent button use the same choice.",
		function() ns.CycleBuyProf() Update() if ns.UpdateBankPanel then ns.UpdateBankPanel() end end)
	ui.prof:SetHeight(20)
	ui.prof:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, top - 4)
	ui.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ui.info:SetPoint("TOPLEFT", 10, top - 26)
	ui.info:SetWidth(280)
	ui.info:SetJustifyH("LEFT")
	ui.step = Btn(panel, "Current steps", 137,
		"The mats this character is missing for the step it's on in each crafting profession. You see the list and prices first.", function() ns.StartBuying(false) end)
	ui.step:SetPoint("TOPLEFT", 10, top - 62)
	ui.route = Btn(panel, "Route to 300", 137,
		"Everything still missing from here to 300. You see the list and prices first.", function() ns.StartBuying(true) end)
	ui.route:SetPoint("LEFT", ui.step, "RIGHT", 6, 0)
	ui.go = Btn(panel, "Buy", 200, "", function()
		if not q then return end
		local it = Cur()
		if q.state == "ready" then StartBuy(q.avail)
		elseif q.state == "confirm" then Confirm()
		elseif q.state == "toohigh" then q.force = true q.state = "confirm" Update()
		elseif q.state == "pricey" and q.cheapest then it.cap = nil q.state = "search" Search()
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
	if not ui then return end
	ui.cap:SetText(DIM .. "Max price: " .. (ns.db.settings.capPct or 150) .. "% of the usual price (/cc cap 150).|r")
	ui.prof:SetText("For: " .. ns.BuyProfLabel())
	ui.prof:SetShown(#ns.MyCraftProfs() > 1 and not q)
	if not q then
		ui.go:Hide() ui.skip:Hide() ui.stop:Hide()
		ui.step:Show() ui.route:Show()
		local ok, now = pcall(ns.AHBuyList, false)
		local ok2, all = pcall(ns.AHBuyList, true)
		ui.info:SetText((ok and #now > 0) and (BAD .. #now .. " missing for your " .. (ns.BuyProf() and (ns.BuyProf() .. " ") or "") .. "current steps|r" .. (ok2 and (", " .. #all .. " for the route to 300") or "") .. ".")
			or (GOOD .. "You have the mats for your current steps.|r" .. ((ok2 and #all > 0) and (" " .. #all .. " missing for the route to 300.") or "")))
		return
	end
	ui.step:Hide() ui.route:Hide()
	ui.go:Show() ui.skip:Show() ui.stop:Show()
	local it = Cur()
	if not it then return end
	local head = ("%d/%d  %s x%d"):format(q.i, #q.list, ns.ItemLink(it.id), it.qty)
	local s, label, enabled = q.state, "Buy", true
	local txt
	if s == "search" or s == "wait" then
		txt = DIM .. (s == "wait" and "waiting for the price scan..." or "looking it up...") .. "|r"
		label, enabled = "Looking...", false
	elseif s == "ready" then
		txt = ("%d available for ~%s%s"):format(q.avail, ns.Money(q.availCost), q.avail < it.qty and (BAD .. " (only these are under your max price)|r") or "")
		label = ("Buy %d (~%s)"):format(q.avail, ns.Money(q.availCost))
	elseif s == "quote" then
		txt, label, enabled = DIM .. "getting the exact price...|r", "Please wait...", false
	elseif s == "confirm" then
		txt = ("Exact price: %s for %d (%s each)."):format(ns.Money(q.total or 0), q.buyQty, ns.Money(q.unit or 0))
		label = "Confirm " .. ns.Money(q.total or 0)
	elseif s == "toohigh" then
		txt = BAD .. ("The price went up to %s each (your max is %s)."):format(ns.Money(q.unit or 0), ns.Money(it.cap or 0)) .. "|r"
		label = "Buy anyway"
	elseif s == "buying" then
		txt, label, enabled = DIM .. "buying...|r", "Buying...", false
	elseif s == "pricey" then
		txt = BAD .. ("None under your max (%s). Cheapest is %s each."):format(ns.Money(it.cap or 0), ns.Money(q.cheapest or 0)) .. "|r Skip it, or ignore the max."
		label = "Ignore max price"
	elseif s == "none" then
		txt, label = BAD .. "None for sale right now.|r", "Look again"
	elseif s == "fail" then
		txt, label = BAD .. "That didn't go through (someone may have bought them first).|r", "Try again"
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
		if q then ns.say(("auction house closed: shopping stopped after %d item%s (%s)."):format(q.bought, q.bought == 1 and "" or "s", ns.Money(q.spent))) end
		q = nil
	end
end
ev:SetScript("OnEvent", OnEvent)
ns._BuyEvent = function(event, a1, a2) OnEvent(ev, event, a1, a2) end
