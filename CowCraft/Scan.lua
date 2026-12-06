-- CowCraft's own auction house scanner. It only looks up the items this character's professions
-- care about (every reagent and product of its recipes, the guide's mats, and what's on the
-- Mats / Sell tabs), one search per item, so it never scans the whole auction house.
-- "Scan all my professions" does the same for every profession on every character (a long scan
-- to start before going AFK). Prices are saved per realm for the whole account, so every
-- character on the realm uses them.

local ADDON, ns = ...

local GOOD, BAD, DIM, HEAD = "|cff40ff40", "|cffff5050", "|cffa0a0a0", "|cffffd100"
local FRESH = 48 * 3600        -- own prices newer than this beat TSM / Auctionator
local HISTORY = 30             -- scans of history kept per item (for "is it selling?" later)

-- Tradeskill item subclasses each gathering profession produces (item class 7)
local GATHER_SUB = { Herbalism = { [9] = true }, Mining = { [7] = true }, Skinning = { [6] = true }, Fishing = { [8] = true } }

-- ---------------------------------------------------------------------------
-- Saved prices
-- ---------------------------------------------------------------------------

local function RealmKey() return ((GetRealmName and GetRealmName()) or "?"):gsub("%s", "") end

local function Store()
	ns.db.ah = ns.db.ah or {}
	local k = RealmKey()
	ns.db.ah[k] = ns.db.ah[k] or {}
	return ns.db.ah[k]
end
ns.AHStore = Store

-- market price from our own scans: copper, age in seconds
function ns.OwnPrice(id)
	if not ns.db or not ns.db.ah then return nil end
	local p = Store()[id]
	if not p or not p.m then return nil end
	return p.m, time() - (p.t or 0), p
end

-- Auctionator's price age in days (0 = today), only when it is the price source in use (no TSM)
local function AuctionatorAge(id)
	if TSM_API and TSM_API.GetCustomPriceValue then return nil end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and api.GetAuctionAgeByItemID) then return nil end
	local ok, days = pcall(api.GetAuctionAgeByItemID, ADDON, id)
	if ok and type(days) == "number" then return days end
end
ns.AuctionatorAge = AuctionatorAge

-- true when our own scan priced this item in the last 2 days, or (without TSM) Auctionator did
function ns.PriceFresh(id)
	local _, age = ns.OwnPrice(id)
	if age ~= nil and age < 48 * 3600 then return true end
	local days = AuctionatorAge(id)
	return days ~= nil and days <= 1
end

-- ---------------------------------------------------------------------------
-- Which items to scan
-- ---------------------------------------------------------------------------

local function ItemClass(id)
	if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
	local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(id)
	return classID, subID
end

local function Canon(p) return ns.CanonicalProf and ns.CanonicalProf(p) or p end

-- items from the crafts one character can do now or soon: recipes it knows, recipes it could learn
-- within 50 skill points, and guide steps starting within 50 points. Adds to set; mats also to mats.
local SOON = 50
local function CharItems(key, prof, set, mats)
	local c = ns.db.chars[key]
	local pr = c and c.profs and c.profs[prof]
	if not pr then return end
	local skill = pr.skill or 0
	local outBySpell = {}
	local r = c.recipes and c.recipes[prof]
	for rid, rec in pairs(r and r.list or {}) do
		local src = ns.RSRC and ns.RSRC[rid]
		local ok = not rec.unlearned or (src and src[1] and src[1] <= skill + SOON)
		if rec.out then outBySpell[rid] = rec.out end
		if ok then
			if rec.out then set[rec.out] = true end
			for _, m in ipairs(rec.mats or {}) do set[m[1]] = true mats[m[1]] = true end
		end
	end
	local g = ns.CRAFT_GUIDES[prof]
	local i = g and skill < 300 and ns.StepIndex(g.steps, skill)
	if i then
		for n = i, #g.steps do
			local st = g.steps[n]
			if st.from > skill + SOON then break end
			for _, m in ipairs(st.mats) do set[m[1]] = true mats[m[1]] = true end
			if st.spell and outBySpell[st.spell] then set[outBySpell[st.spell]] = true end
		end
	end
end

-- list of item ids to scan. scope "mine" = this character's professions, "all" = every character's.
-- Only crafts the character can do now (or very soon): no point pricing what you can't use yet.
function ns.ScanList(scope)
	local chars = (scope == "all") and ns.Chars() or { ns.charKey }
	local set, profs, gather = {}, {}, {}
	for _, key in ipairs(chars) do
		local c = ns.db.chars[key]
		for p in pairs(c and c.profs or {}) do
			local cp = Canon(p)
			profs[cp] = true
			if GATHER_SUB[cp] then gather[cp] = true end
			CharItems(key, p, set, {})
		end
	end
	-- gatherers: the herbs / ore / leather / fish that any of your characters' usable crafts take
	if next(gather) then
		local usable = {}
		for _, key in ipairs(ns.Chars()) do
			local c = ns.db.chars[key]
			for p in pairs(c and c.profs or {}) do CharItems(key, p, {}, usable) end
		end
		for p in pairs(gather) do
			local sub = GATHER_SUB[p]
			for id in pairs(usable) do
				local cl, sc = ItemClass(id)
				if cl == 7 and sub[sc] then set[id] = true end
			end
		end
	end
	-- whatever the Mats / Sell tabs show for these professions
	local ok, a = pcall(ns.Analyze)
	if ok and a then
		for _, s in ipairs(a.surplus or {}) do if scope == "all" or a.relevant(s.id) then set[s.id] = true end end
		for _, u in ipairs(a.useful or {}) do
			local now = false
			for _, use in ipairs(u.need and u.need.uses or {}) do if use.now then now = true end end
			if now and (scope == "all" or a.relevant(u.id)) then set[u.id] = true end
		end
	end
	local list = {}
	for id in pairs(set) do
		if not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) then table.insert(list, id) end
	end
	-- oldest prices first, so a cancelled scan still refreshed the stalest ones
	local P = Store()
	table.sort(list, function(x, y)
		local tx, ty = P[x] and P[x].t or 0, P[y] and P[y].t or 0
		if tx ~= ty then return tx < ty end
		return x < y
	end)
	local names = {}
	for p in pairs(profs) do table.insert(names, p) end
	table.sort(names)
	return list, names
end

-- ---------------------------------------------------------------------------
-- Scanner
-- ---------------------------------------------------------------------------

local scan          -- running scan: { list, i, scope, started, got, none, skipped, cur, token }
local panel
local ahOpen = false
local UpdatePanel   -- forward

local function AH() return C_AuctionHouse end

local function Finish(msg)
	if not scan then return end
	local s = scan
	scan = nil
	ns.ClearPrices()
	ns.cache = nil
	if ns.Changed then ns.Changed() end
	ns.db.settings.lastScan = ns.db.settings.lastScan or {}
	if s.i >= #s.list then ns.db.settings.lastScan[ns.charKey .. ":" .. s.scope] = time() end
	ns.say(("%s %d prices updated, %d not listed right now%s."):format(msg or "scan done:", s.got, s.none,
		s.skipped > 0 and (", " .. s.skipped .. " got no answer") or ""))
	if UpdatePanel then UpdatePanel() end
end

-- total: all listed (commodities); count: all listed when rows are only the loaded page (gear),
-- kept for demand tracking but not used to pick the market price
local function Record(id, rows, total, count)
	local P = Store()
	local p = P[id] or {}
	P[id] = p
	p.t = time()
	if #rows == 0 then
		p.q, p.min, p.n = 0, nil, 0
		scan.none = scan.none + 1
	else
		table.sort(rows, function(x, y) return x[1] < y[1] end)
		total = total or 0
		if total == 0 then for _, r in ipairs(rows) do total = total + r[2] end end
		-- market = average of the cheapest 15% of what's listed (at least one auction),
		-- ignoring auctions over 1.5x the one before (lone silly prices)
		local want = math.max(1, math.floor(total * 0.15))
		local q, sum, prev = 0, 0, nil
		for _, r in ipairs(rows) do
			if q >= want then break end
			if prev and r[1] > prev * 1.5 and q > 0 then break end
			local take = math.min(r[2], want - q)
			q, sum, prev = q + take, sum + take * r[1], r[1]
		end
		p.m = math.floor(sum / math.max(q, 1) + 0.5)
		p.min = rows[1][1]
		p.q = (count and count > total) and count or total
		p.n = (count and count > #rows) and count or #rows
		scan.got = scan.got + 1
	end
	p.h = p.h or {}
	table.insert(p.h, { p.t, p.q or 0, p.min or 0 })
	while #p.h > HISTORY do table.remove(p.h, 1) end
end

local Next

local function Send()
	if not scan then return end
	local A = AH()
	if not ahOpen or not A then return Finish("auction house closed:") end
	if A.IsThrottledMessageSystemReady and not A.IsThrottledMessageSystemReady() then
		C_Timer.After(0.25, Send)
		return
	end
	local id = scan.cur
	scan.token = scan.token + 1
	local t = scan.token
	scan.sentAt = GetTime()
	local ok = pcall(A.SendSearchQuery, A.MakeItemKey(id), ns.AHSorts(id), true)
	if not ok then scan.skipped = scan.skipped + 1 return Next() end
	C_Timer.After(6, function()
		if scan and scan.token == t and scan.waiting then
			scan.skipped = scan.skipped + 1
			scan.waiting = false
			Next()
		end
	end)
end

Next = function()
	if not scan then return end
	scan.i = scan.i + 1
	if UpdatePanel then UpdatePanel() end
	if scan.i > #scan.list then
		scan.i = #scan.list
		return Finish()
	end
	scan.cur = scan.list[scan.i]
	scan.waiting = true
	Send()
end

local function OnCommodity(id)
	if not scan or not scan.waiting or id ~= scan.cur then return end
	local A = AH()
	local rows = {}
	local n = A.GetNumCommoditySearchResults(id) or 0
	for i = 1, n do
		local r = A.GetCommoditySearchResultInfo(id, i)
		if r and r.unitPrice and r.quantity then table.insert(rows, { r.unitPrice, r.quantity }) end
	end
	local total = A.GetCommoditySearchResultsQuantity and A.GetCommoditySearchResultsQuantity(id) or nil
	scan.waiting = false
	Record(id, rows, total)
	Next()
end

local function OnItem(itemKey)
	if not scan or not scan.waiting or not itemKey or itemKey.itemID ~= scan.cur then return end
	local A = AH()
	-- the first update can arrive before any listings are loaded: wait for the next one
	if A.HasFullItemSearchResults and not A.HasFullItemSearchResults(itemKey) and (A.GetNumItemSearchResults(itemKey) or 0) == 0 then return end
	local rows = {}
	local n = A.GetNumItemSearchResults(itemKey) or 0
	for i = 1, n do
		local r = A.GetItemSearchResultInfo(itemKey, i)
		if r and r.buyoutAmount and r.buyoutAmount > 0 then
			local q = math.max(r.quantity or 1, 1)
			table.insert(rows, { math.floor(r.buyoutAmount / q), q })
		end
	end
	-- all the listings, not just the loaded page (gear comes back a page at a time)
	local total = A.GetItemSearchResultsQuantity and A.GetItemSearchResultsQuantity(itemKey) or nil
	scan.waiting = false
	Record(scan.cur, rows, nil, total)
	Next()
end

-- minutes after which a stored price is due for a rescan (/cc scanage)
local function MaxAge() return (ns.db.settings.scanAge or 60) * 60 end

-- split a scan list into items due for a rescan and items with a fresh price
local function Due(list)
	local P, due, fresh = Store(), {}, 0
	local now = time()
	for _, id in ipairs(list) do
		local p = P[id]
		if p and p.t and now - p.t < MaxAge() then fresh = fresh + 1 else table.insert(due, id) end
	end
	return due, fresh
end
ns.ScanDue = Due

function ns.StartScan(scope, force)
	if scan then return ns.say("a scan is already running.") end
	if not ahOpen then return ns.say("open the auction house first.") end
	local list, profs = ns.ScanList(scope)
	if #list == 0 then return ns.say("nothing to scan yet: open your profession windows once so I know your recipes.") end
	force = force or ns.db.settings.scanForce
	if not force then
		local due, fresh = Due(list)
		if #due == 0 then
			return ns.say(("all %d prices are fresh (under %d min old). Tick 'Force full rescan' to do them anyway."):format(#list, (ns.db.settings.scanAge or 60)))
		end
		if fresh > 0 then ns.say(("skipping %d items scanned in the last %d min."):format(fresh, ns.db.settings.scanAge or 60)) end
		list = due
	end
	scan = { list = list, i = 0, scope = scope, started = GetTime(), got = 0, none = 0, skipped = 0, token = 0, profs = profs }
	ns.say(("scanning %d items for %s. Keep the auction house open."):format(#list, table.concat(profs, ", ")))
	Next()
end

function ns.CancelScan() if scan then Finish("scan cancelled:") end end
function ns.ScanRunning() return scan ~= nil end
function ns.AHOpen() return ahOpen end

-- seconds per item, measured from past scans (default ~0.6s)
local function PerItem()
	return ns.db.settings.scanPerItem or 0.6
end

local function Eta(n)
	local s = math.floor(n * PerItem() + 0.5)
	if s < 60 then return s .. "s" end
	return math.floor(s / 60) .. "m " .. (s % 60) .. "s"
end

-- how fresh this character's prices are: count, oldest age
local function Freshness(list)
	local P, have, oldest = Store(), 0, 0
	for _, id in ipairs(list) do
		local p = P[id]
		if p and p.t then
			have = have + 1
			oldest = math.max(oldest, time() - p.t)
		end
	end
	return have, oldest
end

local function AgoText(s)
	if s < 3600 then return math.floor(s / 60) .. "m" end
	if s < 172800 then return math.floor(s / 3600) .. "h" end
	return math.floor(s / 86400) .. "d"
end

-- ---------------------------------------------------------------------------
-- Panel next to the auction house
-- ---------------------------------------------------------------------------

local function Button(parent, text, w, tip, fn)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 24)
	b:SetText(text)
	b:SetScript("OnClick", fn)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self.tipTitle or text)
		GameTooltip:AddLine(self.tip or tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function BuildPanel()
	panel = CreateFrame("Frame", "CowCraftAHPanel", UIParent, "BackdropTemplate")
	panel:SetSize(300, 146)
	local pos = ns.db.settings.ahPanel
	if pos then
		panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	elseif AuctionHouseFrame then
		panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
	else
		panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -120)
	end
	panel:SetFrameStrata("HIGH")
	panel:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	panel:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function()
		panel:StopMovingOrSizing()
		local p, _, r, x, y = panel:GetPoint()
		ns.db.settings.ahPanel = { p, r, x, y }
	end)
	ns.MakeScalable(panel, "ah", function(f)
		local p, _, r, x, y = f:GetPoint()
		ns.db.settings.ahPanel = { p, r, x, y }
	end)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -8)
	title:SetText("CowCraft prices")
	panel.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.info:SetPoint("TOPLEFT", 10, -26)
	panel.info:SetWidth(280)
	panel.info:SetJustifyH("LEFT")

	panel.mine = Button(panel, "Scan my professions", 280,
		"Looks up the reagents and products of crafts this character can do now or within 50 skill points (known recipes, ones to learn soon, upcoming guide steps), plus its spare items on the Sell tab. Items scanned in the last hour are skipped (/cc scanage). Nothing else on the auction house.",
		function() ns.StartScan("mine", IsShiftKeyDown and IsShiftKeyDown()) end)
	panel.mine:SetPoint("TOPLEFT", 10, -62)
	panel.all = Button(panel, "Scan all my professions", 280,
		"Same, for every profession on all your characters (each at its own skill level). Takes longer: good for when you go AFK. Keep the auction house open.",
		function() ns.StartScan("all", IsShiftKeyDown and IsShiftKeyDown()) end)
	panel.all:SetPoint("TOPLEFT", panel.mine, "BOTTOMLEFT", 0, -4)

	local bar = CreateFrame("StatusBar", nil, panel)
	bar:SetSize(200, 16)
	bar:SetPoint("TOPLEFT", 10, -62)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.2, 0.7, 0.2)
	bar:SetMinMaxValues(0, 1)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.15, 0.15, 0.15, 0.9)
	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("CENTER")
	panel.bar = bar
	panel.cancel = Button(panel, "Cancel", 74, "Stops the scan. Prices found so far are kept.", ns.CancelScan)
	panel.cancel:SetPoint("LEFT", bar, "RIGHT", 6, 0)
	panel.now = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.now:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
	panel.now:SetWidth(280)
	panel.now:SetJustifyH("LEFT")

	local auto = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	auto:SetSize(20, 20)
	auto:SetPoint("TOPLEFT", 8, -118)
	auto:SetChecked(ns.db.settings.autoScan and true or false)
	auto:SetScript("OnClick", function(self) ns.db.settings.autoScan = self:GetChecked() and true or nil end)
	local at = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	at:SetPoint("LEFT", auto, "RIGHT", 2, 0)
	at:SetText("Auto-scan on open")
	panel.auto = auto
	auto:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Auto-scan on open")
		GameTooltip:AddLine("When you open the auction house, scans this character's items that are due (older than the scan age).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	auto:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local force = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	force:SetSize(20, 20)
	force:SetPoint("TOPLEFT", 150, -118)
	force:SetChecked(ns.db.settings.scanForce and true or false)
	force:SetScript("OnClick", function(self) ns.db.settings.scanForce = self:GetChecked() and true or nil UpdatePanel() end)
	force:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Force full rescan")
		GameTooltip:AddLine("Scan every item again, even ones with a fresh price. Shift-click a scan button does the same once.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	force:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local ft = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ft:SetPoint("LEFT", force, "RIGHT", 2, 0)
	ft:SetText("Force full rescan")
	-- a position dragged before docking existed stays where it was
	ns.MakeDockable(panel, "ah", "ahPanel", ns.db.settings.ahPanel and "free" or "TR"):SetPoint("TOPRIGHT", -40, -5)
	ns.AHPanel = panel
	if ns.OnAHPanelBuilt then for _, f in ipairs(ns.OnAHPanelBuilt) do f(panel) end end
end
function ns.EnsureAHPanel() if not panel then BuildPanel() end return panel end

UpdatePanel = function()
	if not panel or not panel:IsShown() then return end
	if scan then
		panel.mine:Hide() panel.all:Hide()
		panel.bar:Show() panel.cancel:Show() panel.now:Show()
		local n = #scan.list
		panel.bar:SetValue(n > 0 and scan.i / n or 0)
		panel.bar.text:SetText(scan.i .. " / " .. n)
		local spent = GetTime() - scan.started
		local per = scan.i > 1 and spent / (scan.i - 1) or PerItem()
		if scan.i > 10 then ns.db.settings.scanPerItem = per end
		local left = math.floor((n - scan.i) * per + 0.5)
		panel.now:SetText(("%s  %s|r\n%sabout %s left|r"):format(ns.ItemName(scan.cur or 0) or "", DIM .. "(" .. table.concat(scan.profs, ", ") .. ")",
			DIM, left < 60 and (left .. "s") or (math.floor(left / 60) .. "m " .. (left % 60) .. "s")))
		panel.info:SetText(GOOD .. "Scanning.|r Keep the auction house open.")
	else
		panel.bar:Hide() panel.cancel:Hide() panel.now:Hide()
		panel.mine:Show() panel.all:Show()
		local mine, profs = ns.ScanList("mine")
		local all = ns.ScanList("all")
		local force = ns.db.settings.scanForce
		local function label(name, list)
			if force then return ("%s (%d, ~%s)"):format(name, #list, Eta(#list)) end
			local due, fresh = Due(list)
			if #due == 0 then return ("%s: all %d fresh"):format(name, #list) end
			return ("%s (%d due, %d fresh, ~%s)"):format(name, #due, fresh, Eta(#due))
		end
		panel.mine:SetText(label("Scan mine", mine))
		panel.all:SetText(label("Scan all", all))
		local have, oldest = Freshness(mine)
		local txt
		if #mine == 0 then
			txt = DIM .. "Open your profession windows once so I know what to scan.|r"
		elseif have == 0 then
			txt = "No prices yet for " .. table.concat(profs, ", ") .. "."
		else
			local fresh = oldest < 12 * 3600
			txt = ("%s: prices for %d of %d items, oldest %s%s|r old."):format(table.concat(profs, ", "), have, #mine, fresh and GOOD or BAD, AgoText(oldest))
		end
		panel.info:SetText(txt)
	end
end
ns.UpdateAHPanel = UpdatePanel

local function NeedsAutoScan()
	local list = ns.ScanList("mine")
	if #list == 0 then return false end
	local due = Due(list)
	return #due > 0
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local function OnEvent(_, event, arg)
	if event == "AUCTION_HOUSE_SHOW" then
		ahOpen = true
		if not panel then BuildPanel() end
		ns.AttachTo(panel, AuctionHouseFrame)
		ns.DockPanel(panel, AuctionHouseFrame)
		panel:Show()
		if ns.UpdateBuy then ns.UpdateBuy() end
		UpdatePanel()
		if ns.db.settings.autoScan and NeedsAutoScan() then C_Timer.After(1.5, function() if ahOpen and not scan then ns.StartScan("mine") end end) end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		ahOpen = false
		if scan then Finish("auction house closed:") end
		if panel then panel:Hide() end
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		OnCommodity(arg)
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		OnItem(arg)
	end
end
ev:SetScript("OnEvent", OnEvent)

-- for the test harness
ns._ScanEvent = function(event, arg) OnEvent(ev, event, arg) end
