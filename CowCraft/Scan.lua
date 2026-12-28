-- CowCraft's own auction house scanner. It only looks up the items this character's professions
-- care about (every reagent and product of its recipes, the guide's mats, and what's on the
-- Mats / Sell tabs), one search per item. BulkScan.lua adds native bulk snapshots.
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

local function RealmKey()
	local toc=GetBuildInfo and select(4,GetBuildInfo()) or "unknown"
	return ((GetRealmName and GetRealmName()) or "?"):gsub("%s", "").."~"..tostring(toc)
end

-- ---------------------------------------------------------------------------
-- The two auction houses. "faction" = your faction's own house (the cities), "neutral" = the goblin
-- house both factions use (Booty Bay, Gadgetzan, Everlook). They have separate listings, and the
-- neutral one keeps 15% of a sale instead of 5% and asks five times the deposit. Everything that
-- takes no house means "faction": that's the market all of CowCraft's advice is about.
-- Neutral prices are kept per realm, not per faction: both factions see the same listings.
-- ---------------------------------------------------------------------------

local NEUTRAL = "neutral"
-- auctioneers and their house (QuestieDB Forever: name, position and which faction they serve)
local AH_NPC = {
	[8661] = NEUTRAL,                                             -- Gadgetzan: Beardo
	[9857] = NEUTRAL,                                             -- Everlook: Grizzlin
	[9858] = NEUTRAL, [15677] = NEUTRAL, [15681] = NEUTRAL,       -- Booty Bay: Kresky, Graves, O'reely
}
for _, id in ipairs({ 8669, 8670, 8671, 8672, 8673, 8674, 8719, 8720, 8721, 8722, 8723, 8724, 9856, 9859, 15659, 15675,
	15676, 15678, 15679, 15680, 15682, 15683, 15684, 15686 }) do AH_NPC[id] = "faction" end
-- Auctioneer Quickcoin (trading camps) serves both factions; which house he opens isn't confirmed.
-- One player got neutral-house sale mail after using him, so that's the guess when nothing better is known.
local AH_GUESS = { [258878] = NEUTRAL }
local NEUTRAL_MAPS = { [1446] = true, [1434] = true, [1452] = true }   -- Tanaris, Stranglethorn Vale, Winterspring
ns.AH_NPC = AH_NPC

local house, houseNpc, houseSure = "faction", nil, true

local function NpcID()
	local ok, id = pcall(function()
		local guid = UnitGUID and (UnitGUID("npc") or UnitGUID("target"))
		local kind, n = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
		return kind == "Creature" and tonumber(n) or nil
	end)
	return ok and id or nil
end

-- The deposit gives the house away: 24h costs 60% of the vendor price at a faction house and 300%
-- at the neutral one. Returns that ratio for something in your bags, or nil.
local function DepositRatio()
	local A = C_AuctionHouse
	if not (A and A.CalculateCommodityDeposit) then return nil end
	for _, bag in ipairs(ns.BagList()) do
		for slot = 1, ns.NumSlots(bag) do
			local id = ns.SlotItem(bag, slot)
			local vendor = id and ns.IsCommodity(id) and ns.VendorPrice(id)
			if vendor and vendor >= 5 then
				local ok, v = pcall(A.CalculateCommodityDeposit, id, 3, 100)
				if ok and type(v) == "number" and v > 0 then return v / 100 / vendor end
			end
		end
	end
end
ns.NEUTRAL_DEPOSIT = 1.2   -- a 24h deposit above this many vendor prices means the neutral house

-- which house did you just open? Your own pick for this auctioneer, the known auctioneers, the
-- deposit, then the town. Second value: false when it's a guess.
local function DetectHouse()
	local npc = NpcID()
	houseNpc = npc
	local pick = npc and ns.db.ahNpc and ns.db.ahNpc[npc]
	if pick then return pick, true end
	local known = npc and AH_NPC[npc]
	local ratio = DepositRatio()
	if known then
		-- does this client's deposit follow the house? Then a low one is proof for unknown auctioneers too
		if known == NEUTRAL and ratio then ns.db.ahDepositTells = ratio > ns.NEUTRAL_DEPOSIT end
		return known, true
	end
	if ratio and ratio > ns.NEUTRAL_DEPOSIT then return NEUTRAL, true end
	if ratio and ns.db.ahDepositTells then return "faction", true end
	if npc and AH_GUESS[npc] then return AH_GUESS[npc], false end
	local ok, map = pcall(function() return C_Map.GetBestMapForUnit("player") end)
	if ok and map and NEUTRAL_MAPS[map] then return NEUTRAL, false end
	return "faction", npc == nil
end

-- the house you have open ("faction" when none is), and whether that's certain
function ns.AHHouse() return house, houseSure end
function ns.HouseName(h)
	if h == NEUTRAL then return "Cross-faction AH" end
	local f = UnitFactionGroup and UnitFactionGroup("player")
	return (f == "Alliance" or f == "Horde") and (f .. " AH") or "Faction AH"
end

-- market: "neutral" or nil / "faction"
function ns.PriceScope(h)
	if h == NEUTRAL then return RealmKey() .. "|Neutral" end
	return RealmKey().."|"..((UnitFactionGroup and UnitFactionGroup("player")) or "unknown")
end

local function Store(h)
	ns.db.ah = ns.db.ah or {}
	local k = ns.PriceScope(h)
	ns.db.ah[k] = ns.db.ah[k] or {}
	return ns.db.ah[k]
end
ns.AHStore = Store

-- market price from our own scans: copper, age in seconds
function ns.OwnPrice(id, h)
	if not ns.db or not ns.db.ah then return nil end
	local p = Store(h)[id]
	if not p or not p.m then return nil end
	local observed=p.observedAt
	if not observed then
		if p.q~=0 then observed=p.t
		else
			-- Migrate legacy empty scans without treating their search timestamp
			-- as evidence that an old asking price was observed again.
			for i=#(p.h or {}),1,-1 do local h=p.h[i];if (h[2] or 0)>0 and (h[3] or 0)>0 then observed=h[1] break end end
		end
	end
	if not observed then return nil end
	return p.m, math.max(0,time()-observed), p
end

-- ---------------------------------------------------------------------------
-- Auctionator's scans. CowCraft listens to Auctionator's own full / incremental scans: it shows
-- their progress, notes when one finishes, and then uses (and shares) those prices.
-- ---------------------------------------------------------------------------

local atr = { running = false, pct = 0 }
local function AtrAPI()
	local A = Auctionator and Auctionator.API and Auctionator.API.v1
	if A and A.GetAuctionPriceByItemID then return A end
end
ns.AuctionatorAPI = AtrAPI
local function AtrDay0() return (Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0) or time({ year = 2020, month = 1, day = 1, hour = 0 }) end
local function AtrDay(t) return math.floor((t - AtrDay0()) / 86400) end

-- when Auctionator last scanned the whole auction house on this realm: when CowCraft saw a scan
-- finish, or Auctionator's own start time of its last scan (when it finished while CowCraft wasn't
-- listening). nil = never.
local function AtrScanTime()
	if not AtrAPI() then return nil end
	local done = ns.db and ns.db.atrScan and ns.db.atrScan[RealmKey()]
	local sv = (Auctionator and Auctionator.SavedState) or AUCTIONATOR_SAVEDVARS
	local started = sv and math.max(sv.TimeOfLastBrowseScan or 0, sv.TimeOfLastReplicateScan or 0) or 0
	-- its last scan was of the neutral house: that says nothing about your faction's
	local neutral = ns.db and ns.db.atrNeutral and ns.db.atrNeutral[RealmKey()]
	if neutral and started <= neutral and (not done or done < started) then return done end
	-- a scan that's running now (or was stopped) only counts once it finishes
	if atr.running or (done and done >= started - 60) then return done end
	if started > 0 then return math.max(done or 0, started) end
	return done
end
ns.AuctionatorScanTime = AtrScanTime
function ns.AuctionatorScanning() return atr.running, atr.pct end

-- Auctionator's price: copper and its age in seconds. Auctionator only keeps the day it last saw
-- an item, so a price from today is as old as its last scan.
function ns.AuctionatorPrice(id)
	local A = AtrAPI()
	if not A then return nil end
	local ok, p = pcall(A.GetAuctionPriceByItemID, ADDON, id)
	if not ok or type(p) ~= "number" or p <= 0 then return nil end
	local okA, days = pcall(A.GetAuctionAgeByItemID or function() end, ADDON, id)
	days = (okA and type(days) == "number" and days >= 0) and days or 30
	local now = time()
	local today = AtrDay(now)
	local st = AtrScanTime()
	-- Auctionator keeps one price list for both houses. After it scanned the neutral one, prices it saw
	-- that day may be neutral prices: not used until it scans your faction's house again.
	local neutral = ns.db and ns.db.atrNeutral and ns.db.atrNeutral[RealmKey()]
	if neutral and today - days == AtrDay(neutral) and not (st and st > neutral) then return nil end
	if days == 0 and st and AtrDay(st) == today then return p, now - st end
	-- otherwise: since the start of the day it was seen
	return p, now - ((today - days) * 86400 + AtrDay0())
end

-- Auctionator's price age in days (0 = today), only when it is the price source in use (no TSM)
local function AuctionatorAge(id)
	if TSM_API and TSM_API.GetCustomPriceValue then return nil end
	local A = AtrAPI()
	if not (A and A.GetAuctionAgeByItemID) then return nil end
	local ok, days = pcall(A.GetAuctionAgeByItemID, ADDON, id)
	if ok and type(days) == "number" then return days end
end
ns.AuctionatorAge = AuctionatorAge

-- true when the price in use is under 2 days old (your scan, a guildmate's or Auctionator's)
function ns.PriceFresh(id)
	local from, age = ns.PriceFrom(id)
	return (from == "own" or from == "shared" or from == "auctionator") and age ~= nil and age < 48 * 3600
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
	local g = ns.GuideFor(prof, key)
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
			-- maxed: the recipes the end-game guide suggests, so it can say what the recipe itself costs
			if (c.profs[p].skill or 0) >= ns.ENDGAME_SKILL then ns.EndgameScanItems(key, p, set) end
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
			for _, use in ipairs(u.need and u.need.uses or {}) do if use.now or use.soon then now = true end end
			if now and (scope == "all" or a.relevant(u.id)) then set[u.id] = true end
		end
	end
	local list = {}
	for id in pairs(set) do
		if not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) then table.insert(list, id) end
	end
	-- oldest prices first, so a cancelled scan still refreshed the stalest ones
	local P = Store(house)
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
local HookAuctionator   -- forward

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
	if s.got > 0 and ns._OfferAll then ns._OfferAll() end   -- share the new prices
	ns.say(("%s %d prices updated, %d not listed right now%s."):format(msg or "scan done:", s.got, s.none,
		s.skipped > 0 and (", " .. s.skipped .. " got no answer") or ""))
	if UpdatePanel then UpdatePanel() end
end

-- total: all listed (commodities); count: all listed when rows are only the loaded page (gear),
-- kept for demand tracking but not used to pick the market price
local function Record(id, rows, total, count)
	local P = Store(house)
	local p = {}
	for k,v in pairs(P[id] or {}) do p[k]=v end
	local history={};for i,h in ipairs(p.h or {}) do history[i]=h end;p.h=history
	local now=time()
	if not p.observedAt then local _,age=ns.OwnPrice(id,house);if age then p.observedAt=now-age end end
	p.searchAt=now
	if #rows == 0 then
		p.q, p.min, p.n = 0, nil, 0
		if scan then scan.none = scan.none + 1 end
	else
		p.t,p.observedAt=now,now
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
		if scan then scan.got = scan.got + 1 end
	end
	p.h = p.h or {}
	table.insert(p.h, { now, p.q or 0, p.min or 0 })
	while #p.h > HISTORY do table.remove(p.h, 1) end
	P[id]=p
end
function ns.RecordSnapshotPrice(id,rows,observedAt)
	if type(id)~="number" or id<=0 or #rows==0 then return end
	Record(id,rows)
	Store(house)[id].scope=ns.PriceScope(house)
	if observedAt then local p=Store(house)[id];p.t,p.observedAt=observedAt,observedAt;p.h[#p.h][1]=observedAt end
end

local Next

local function Send()
	if not scan then return end
	local A = AH()
	if not ahOpen or not A then return Finish("auction house closed:") end
	-- Auctionator is scanning: wait for it (its searches and ours would get in each other's way)
	if atr.running then
		scan.paused = true
		C_Timer.After(1, Send)
		return
	end
	scan.paused = nil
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

-- where the price of an item on the house you have open came from, and its age
local function PriceFrom(id)
	if house ~= NEUTRAL then return ns.PriceFrom(id) end
	local _, from, age, who = ns.HousePrice(id, house)
	return from, age, who
end

-- Split a scan list into items due for a rescan and items with a fresh price: priced (by you, a
-- guildmate or Auctionator) within the rescan age, or scanned by you with nothing listed. After
-- Auctionator finished a scan of the whole AH within the rescan age, nothing is due: what it
-- didn't see isn't listed.
local function Due(list)
	local due, fresh = {}, 0
	local now, P, max = time(), Store(house), MaxAge()
	local done = ns.db.atrScan and ns.db.atrScan[RealmKey()]
	local whole = house ~= NEUTRAL and AtrAPI() and not atr.running and done and now - done < max
	for _, id in ipairs(list) do
		local from, age = PriceFrom(id)
		local p = P[id]
		local ok = whole or ((from == "own" or from == "shared" or from == "auctionator") and age and age < max)
			or (p and (p.searchAt or p.t) and now - (p.searchAt or p.t) < max)
		if ok then fresh = fresh + 1 else table.insert(due, id) end
	end
	return due, fresh
end
ns.ScanDue = Due

function ns.StartScan(scope, force)
	if not (C_AuctionHouse and C_AuctionHouse.SendSearchQuery and C_AuctionHouse.MakeItemKey) then return ns.say("this client has no supported targeted AH search API.") end
	if ns.BulkScanStatus and ns.BulkScanStatus() then return ns.say("wait for the native snapshot or cancel it first.") end
	if scan then return ns.say("a scan is already running.") end
	if not ahOpen then return ns.say("open the auction house first.") end
	local list, profs = ns.ScanList(scope)
	if #list == 0 then return ns.say("nothing to scan yet: open your profession windows once so I know your recipes.") end
	force = force or ns.db.settings.scanForce
	if not force then
		local due, fresh = Due(list)
		if #due == 0 then
			return ns.say(("all %d prices are fresh (under %d min old). Tick 'Force targeted scan' to do them anyway."):format(#list, (ns.db.settings.scanAge or 60)))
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

-- how fresh the prices are, by source: { own = {n, oldest}, shared = {n, oldest, names}, auctionator = {n, oldest} }, total
local function Freshness(list)
	local by, have = {}, 0
	for _, id in ipairs(list) do
		local from, age, who = PriceFrom(id)
		if from then
			have = have + 1
			local b = by[from] or { n = 0, oldest = 0, names = {} }
			by[from] = b
			b.n, b.oldest = b.n + 1, math.max(b.oldest, age or 0)
			if who then b.names[who] = true end
		end
	end
	return have, by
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
	panel:SetSize(300, 222)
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
	-- the house these prices are for; click when it's wrong
	panel.house = CreateFrame("Button", nil, panel)
	panel.house:SetPoint("LEFT", title, "RIGHT", 8, 0)
	panel.house:SetSize(160, 16)
	panel.house.text = panel.house:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.house.text:SetPoint("LEFT")
	panel.house:SetScript("OnClick", function() ns.SetHouse(house == NEUTRAL and "faction" or NEUTRAL) end)
	panel.house:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(ns.HouseName(house))
		GameTooltip:AddLine("Scans here are saved as this auction house's prices. " .. (houseSure and "" or "I'm not sure which house this auctioneer opens. ")
			.. "Click if it's the other one: I'll remember it for this auctioneer.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	panel.house:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.context=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
	panel.context:SetPoint("TOPLEFT",10,-26);panel.context:SetWidth(280);panel.context:SetJustifyH("LEFT")

	panel.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.info:SetPoint("TOPLEFT", 10, -90)
	panel.info:SetWidth(280)
	panel.info:SetJustifyH("LEFT")

	panel.mine = Button(panel, "Fast native snapshot", 280,
		"Native bulk asking-price snapshot with server cooldown, small processing batches and cancel/retry. If unavailable or cooling down, uses bounded targeted profession searches. Integrations optional; no completion-time guarantee.",
		function() if ns.StartPriceScan then ns.StartPriceScan("mine") else ns.StartScan("mine", IsShiftKeyDown and IsShiftKeyDown()) end end)
	panel.mine:SetPoint("TOPLEFT", 10, -138)
	panel.all = Button(panel, "Scan all my professions", 280,
		"Targeted per-item searches for every recorded profession. Uses live search APIs, fresh-price skipping and bounded item timeouts. Keep the AH open.",
		function() ns.StartScan("all", IsShiftKeyDown and IsShiftKeyDown()) end)
	panel.all:SetPoint("TOPLEFT", panel.mine, "BOTTOMLEFT", 0, -4)

	local bar = CreateFrame("StatusBar", nil, panel)
	bar:SetSize(200, 16)
	bar:SetPoint("TOPLEFT", 10, -138)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.2, 0.7, 0.2)
	bar:SetMinMaxValues(0, 1)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.15, 0.15, 0.15, 0.9)
	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("CENTER")
	panel.bar = bar
	panel.cancel = Button(panel, "Cancel", 74, "Stops the scan. Unfinished native snapshots are restored to previous prices; completed targeted item observations are kept.", ns.CancelScan)
	panel.cancel:SetPoint("LEFT", bar, "RIGHT", 6, 0)
	panel.now = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.now:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
	panel.now:SetWidth(280)
	panel.now:SetJustifyH("LEFT")

	local auto = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	auto:SetSize(20, 20)
	auto:SetPoint("TOPLEFT", 8, -194)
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
	force:SetPoint("TOPLEFT", 150, -194)
	force:SetChecked(ns.db.settings.scanForce and true or false)
	force:SetScript("OnClick", function(self) ns.db.settings.scanForce = self:GetChecked() and true or nil UpdatePanel() end)
	force:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Force targeted scan")
		GameTooltip:AddLine("Scan every item again, even ones with a fresh price. Shift-click a scan button does the same once.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	force:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local ft = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	ft:SetPoint("LEFT", force, "RIGHT", 2, 0)
	ft:SetText("Force targeted scan")
	-- a position dragged before docking existed stays where it was
	ns.MakeDockable(panel, "ah", "ahPanel", ns.db.settings.ahPanel and "free" or "TR"):SetPoint("TOPRIGHT", -40, -5)
	ns.AHPanel = panel
	if ns.OnAHPanelBuilt then for _, f in ipairs(ns.OnAHPanelBuilt) do f(panel) end end
end
function ns.EnsureAHPanel() if not panel then BuildPanel() end return panel end

UpdatePanel = function()
	if not panel or not panel:IsShown() then return end
	if panel.house then
		panel.house.text:SetText((house == NEUTRAL and HEAD or GOOD) .. ns.HouseName(house) .. "|r" .. (houseSure and "" or (BAD .. " ?|r")))
	end
	if panel.context and ns.CompactActionContext then panel.context:SetText(ns.CompactActionContext()) end
	local bulk,pct,bulkText
	if ns.BulkScanStatus then bulk,pct,bulkText=ns.BulkScanStatus() end
	if scan or atr.running or bulk then
		panel.mine:Hide() panel.all:Hide()
		panel.bar:Show() panel.now:Show()
		if scan or bulk then panel.cancel:Show() else panel.cancel:Hide() end
	end
	if bulk then
		panel.bar:SetValue(pct or 0);panel.bar.text:SetText("Native snapshot")
		panel.now:SetText(bulkText or "Waiting for the server")
		panel.info:SetText("CowCraft fast prices. Keep the auction house open; duration depends on the server.")
	elseif atr.running then
		-- Auctionator's own scan: its progress; CowCraft's scan (if any) waits for it
		local pct = math.min(math.max(atr.pct or 0, 0), 1)
		panel.bar:SetStatusBarColor(0.25, 0.5, 0.9)
		panel.bar:SetValue(pct)
		panel.bar.text:SetText(("Auctionator %d%%"):format(math.floor(pct * 100)))
		panel.now:SetText(scan and (DIM .. ("CowCraft's scan waits for it (%d / %d done).|r"):format(math.max(scan.i - 1, 0), #scan.list))
			or (DIM .. "CowCraft uses its prices when it's done.|r"))
		panel.info:SetText(GOOD .. "Auctionator is scanning the auction house.|r Keep it open.")
	elseif scan then
		panel.bar:SetStatusBarColor(0.2, 0.7, 0.2)
		local n = #scan.list
		panel.bar:SetValue(n > 0 and scan.i / n or 0)
		panel.bar.text:SetText(("%d%%  (%d / %d)"):format(n > 0 and math.floor(scan.i / n * 100) or 0, scan.i, n))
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
		panel.mine:SetText("Fast native snapshot")
		panel.all:SetText(label("Targeted all", all))
		local function Age(sec) return ((sec or 0) < 12 * 3600 and GOOD or BAD) .. AgoText(sec or 0) .. "|r" end
		-- is Auctionator there, and when did it last scan the whole AH?
		local st = AtrScanTime()
		local atrTxt = not AtrAPI() and "Native prices; integrations optional"
			or st and ("Auctionator scan " .. Age(time() - st))
			or (BAD .. "no Auctionator scan yet|r")
		if house == NEUTRAL then atrTxt = "keeps 15%, 5x deposit" end
		local have, by = Freshness(mine)
		local txt
		if #mine == 0 then
			txt = DIM .. "Open your profession windows once so I know what to scan.|r"
		elseif have == 0 then
			txt = "No prices yet. " .. atrTxt .. "."
		else
			-- oldest price from each source, colored by freshness, and who shared them
			local parts = {}
			if by.auctionator then table.insert(parts, by.auctionator.n .. " Auctionator " .. Age(by.auctionator.oldest)) end
			if by.own then table.insert(parts, by.own.n .. " your scan " .. Age(by.own.oldest)) end
			if by.shared then
				local names = {}
				for k in pairs(by.shared.names) do table.insert(names, k) end
				table.sort(names)
				table.insert(parts, by.shared.n .. " from " .. table.concat(names, "/") .. " " .. Age(by.shared.oldest))
			end
			if by.tsm then table.insert(parts, by.tsm.n .. " TSM") end
			txt = ("%d of %d priced · %s\n%s"):format(have, #mine, atrTxt, table.concat(parts, DIM .. " · |r"))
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

-- /cc house [faction|neutral]: say which house the auctioneer in front of you opens
function ns.SetHouse(h)
	if not ahOpen then return ns.say("open the auction house first.") end
	if h ~= NEUTRAL and h ~= "faction" then return ns.say("this is the " .. ns.HouseName(house) .. (houseSure and "." or " (a guess).") .. " Wrong? /cc house faction or /cc house neutral.") end
	if ns.ScanRunning() then return ns.say("wait for the scan to finish (or cancel it) first.") end
	house, houseSure = h, true
	if houseNpc then
		ns.db.ahNpc = ns.db.ahNpc or {}
		ns.db.ahNpc[houseNpc] = h
	end
	ns.say("prices here are saved as " .. ns.HouseName(h) .. " prices.")
	UpdatePanel()
	if ns.UpdatePost then ns.UpdatePost() end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local function OnEvent(_, event, arg)
	if event == "AUCTION_HOUSE_SHOW" then
		ahOpen = true
		house, houseSure = DetectHouse()
		HookAuctionator()
		if not panel then BuildPanel() end
		ns.AttachTo(panel, AuctionHouseFrame)
		ns.DockPanel(panel, AuctionHouseFrame)
		panel:Show()
		if ns.UpdateBuy then ns.UpdateBuy() end
		UpdatePanel()
		if ns.db.settings.autoScan and NeedsAutoScan() then C_Timer.After(1.5, function() if ahOpen and not ns.ScanRunning() then if ns.StartPriceScan then ns.StartPriceScan("mine") else ns.StartScan("mine") end end end) end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		ahOpen = false
		if scan then Finish("auction house closed:") end
		if panel then panel:Hide() end
		house, houseSure, houseNpc = "faction", true, nil
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		OnCommodity(arg)
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		OnItem(arg)
	end
end
ev:SetScript("OnEvent", OnEvent)

-- for the test harness
ns._ScanEvent = function(event, arg) OnEvent(ev, event, arg) end

-- Auctionator's scan events: progress for the panel; when one finishes, its prices are used
-- (and shared) right away
local atrListener = {}
local atrEvents = {}
function atrListener:ReceiveEvent(event, data)
	local kind = atrEvents[event]
	if kind == "start" then
		atr.running, atr.pct = true, 0
	elseif kind == "progress" then
		atr.running, atr.pct = true, tonumber(data) or atr.pct
	elseif kind == "done" then
		local was = atr.running
		atr.running, atr.pct = false, 1
		if house == NEUTRAL then
			ns.db.atrNeutral = ns.db.atrNeutral or {}
			ns.db.atrNeutral[RealmKey()] = time()
			ns.ClearPrices()
			ns.cache = nil
			if ns.Changed then ns.Changed() end
			if was then ns.say("Auctionator scanned the cross-faction AH, but it mixes both houses in one price list. Use CowCraft's scan button here to keep them apart.") end
			if UpdatePanel then UpdatePanel() end
			return
		end
		ns.db.atrScan = ns.db.atrScan or {}
		ns.db.atrScan[RealmKey()] = time()
		ns.ClearPrices()
		ns.cache = nil
		if ns.Changed then ns.Changed() end
		if was then ns.say("Auctionator's scan is done: CowCraft is using its prices.") end
		if ns._OfferAll then ns._OfferAll() end
	elseif kind == "failed" then
		atr.running = false
	end
	if UpdatePanel then UpdatePanel() end
end
HookAuctionator = function()
	if atrListener.hooked then return end
	local bus = Auctionator and Auctionator.EventBus
	if not (bus and bus.Register) then return end
	for _, E in pairs({ Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events or {}, Auctionator.FullScan and Auctionator.FullScan.Events or {} }) do
		if E.ScanStart then atrEvents[E.ScanStart] = "start" end
		if E.ScanProgress then atrEvents[E.ScanProgress] = "progress" end
		if E.ScanFailed then atrEvents[E.ScanFailed] = "failed" end
	end
	-- incremental: prices are in once PricesProcessed fires; full scan: ScanComplete comes after
	local inc, full = Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events, Auctionator.FullScan and Auctionator.FullScan.Events
	if inc then atrEvents[inc.PricesProcessed or inc.ScanComplete or ""] = "done" end
	if full and full.ScanComplete then atrEvents[full.ScanComplete] = "done" end
	atrEvents[""] = nil
	local names = {}
	for e in pairs(atrEvents) do table.insert(names, e) end
	if #names == 0 then return end
	if pcall(bus.Register, bus, atrListener, names) then atrListener.hooked = true end
end
ns._HookAuctionator = HookAuctionator
ns._AtrEvent = function(event, data) atrListener:ReceiveEvent(event, data) end

-- ---------------------------------------------------------------------------
-- Shared prices: CowCraft users in your guild (and group, or a friend you name) share their latest
-- scans. Kept apart from your own scans (ns.db.shared) and used only when they're recent and newer
-- than yours. Light on traffic: an offer when your scan finishes, one request per 10 minutes,
-- at most 400 prices per transfer, one small message a second. /cc share on|off|<name>.
-- ---------------------------------------------------------------------------

local SPREFIX = "CowCraftAH"
local SHARE_FRESH = 48 * 3600     -- shared prices older than this are ignored
local MAX_SEND, MAX_KEEP = 400, 3000
-- Neutral prices travel as a market of their own: the faction field says "Neutral" and the data
-- messages have their own letters, so older versions (which know one market) ignore them. They're
-- kept for a week, because few people pass by a goblin town every day.
local NEUTRAL_FRESH, NEUTRAL_SEND = 7 * 86400, 1200
local KINDS = { faction = { "S", "D", "E" }, neutral = { "T", "N", "F" } }
local function ShareFresh(h) return h == NEUTRAL and NEUTRAL_FRESH or SHARE_FRESH end
local function MaxSend(h) return h == NEUTRAL and NEUTRAL_SEND or MAX_SEND end
-- each split per house
local sh = { offered = { faction = {}, neutral = {} }, served = { faction = {}, neutral = {} }, incoming = { faction = {}, neutral = {} }, asked = {} }

local function ShareOn() return not (ns.db and ns.db.settings and ns.db.settings.sharePrices == false) end
local function Faction() return (UnitFactionGroup and UnitFactionGroup("player")) or "?" end
local function Market(h) return h == NEUTRAL and "Neutral" or Faction() end
local function SharedStore(h)
	ns.db.shared = ns.db.shared or {}
	local k = RealmKey() .. "-" .. Market(h)
	ns.db.shared[k] = ns.db.shared[k] or {}
	return ns.db.shared[k]
end
ns.SharedStore=SharedStore
-- who we swapped prices with, kept between sessions so /cc share can show it's working
local function ShareLog(who, h)
	ns.db.shareLog = ns.db.shareLog or {}
	ns.db.shareLog[who] = ns.db.shareLog[who] or {}
	local lg = ns.db.shareLog[who]
	if h == NEUTRAL then lg.neutral = lg.neutral or {} return lg.neutral end
	return lg
end
local function B36(n) n = math.floor(n) local s, d = "", "0123456789abcdefghijklmnopqrstuvwxyz" repeat local r = n % 36 s = d:sub(r + 1, r + 1) .. s n = (n - r) / 36 until n == 0 return s end
local function N36(s) return s and tonumber(s, 36) end

-- newest own scan, in minutes ago (nil = none)
local function NewestAge(h)
	local newest
	for id in pairs(Store(h)) do local m,age=ns.OwnPrice(id,h);local t=m and time()-age;if t and (not newest or t>newest) then newest=t end end
	local st = h ~= NEUTRAL and AtrScanTime()
	if st and (not newest or st > newest) then newest = st end
	return newest and math.floor((time() - newest) / 60)
end

-- your own newest price for an item: your scan or your Auctionator's, whichever is newer. Never a
-- price someone shared with you (those aren't passed on). price, seconds ago, qty
local function MinePrice(id, h)
	local m, age, p = ns.OwnPrice(id, h)
	if m and m <= 0 then m = nil end
	local ap, aage
	if h ~= NEUTRAL then ap, aage = ns.AuctionatorPrice(id) end
	if ap and (not m or aage < age) then return ap, aage, 0 end
	if m then return m, age, p and p.q or 0 end
end

-- All CowCraft prefixes share the rate limit and failed-recipient cancellation.
local function Queue(msg, channel, target)
	return ns.CommQueue(SPREFIX, msg, channel, target)
end
ns.CommOnReset(function(key)
	for h, ask in pairs(sh.asked) do if ns.CommName(ask.peer) == key then sh.asked[h] = nil end end
	for _, served in pairs(sh.served) do
		for name in pairs(served) do if ns.CommName(name) == key then served[name] = nil end end
	end
	for _, offered in pairs(sh.offered) do
		for name in pairs(offered) do
			if name:sub(1,7) == "WHISPER" and ns.CommName(name:sub(8)) == key then offered[name] = nil end
		end
	end
end)

-- tell others how fresh your prices are: "O:<realm>:<faction>:<minutes ago>:<count>"
local function OfferHouse(h, channel, target)
	local age = NewestAge(h)
	if not age or age * 60 > ShareFresh(h) then return end
	local key, offered = channel .. (target or ""), sh.offered[h]
	if offered[key] and GetTime() - offered[key] < 600 then return end
	offered[key] = GetTime()
	local n = 0
	for _ in pairs(Store(h)) do n = n + 1 end
	Queue(("O:%s:%s:%d:%d"):format(RealmKey(), Market(h), age, n), channel, target)
end
local function Offer(channel, target)
	if not ShareOn() then return end
	OfferHouse("faction", channel, target)
	OfferHouse(NEUTRAL, channel, target)
end
ns.OfferPrices = Offer

local function OfferAll()
	if IsInGuild and IsInGuild() then Offer("GUILD") end
	if IsInRaid and IsInRaid() then Offer("RAID") elseif IsInGroup and IsInGroup() then Offer("PARTY") end
end

-- send prices newer than <since> minutes ago (the asker's newest), newest first:
-- "S:<count>", then "D:" + "id,price,qty,minutes ago;" entries, then "E"
local function Serve(sender, sinceMin, h)
	local served, kinds = sh.served[h], KINDS[h]
	if served[sender] and GetTime() - served[sender] < 600 then return end
	served[sender] = GetTime()
	local list, ids = {}, {}
	for id in pairs(Store(h)) do ids[id] = true end
	-- what your characters' professions use goes first when there's more than fits (and Auctionator's
	-- prices for it are included)
	local used = {}
	local ok, all = pcall(ns.ScanList, "all")
	for _, id in ipairs(ok and all or {}) do
		used[id] = true
		if h ~= NEUTRAL and AtrAPI() then ids[id] = true end
	end
	for id in pairs(ids) do
		local m, age, q = MinePrice(id, h)
		if m and age < ShareFresh(h) and (not sinceMin or age < sinceMin * 60) then
			table.insert(list, { id = id, m = m, q = q or 0, age = math.floor(age / 60) })
		end
	end
	table.sort(list, function(x, y)
		if x.age ~= y.age then return x.age < y.age end
		if used[x.id] ~= used[y.id] then return used[x.id] or false end
		return x.id < y.id
	end)
	while #list > MaxSend(h) do table.remove(list) end
	if #list == 0 then return end
	local lg = ShareLog(Ambiguate and Ambiguate(sender, "none") or sender, h)
	lg.sentT, lg.sentN = time(), #list
	Queue(kinds[1] .. ":" .. #list, "WHISPER", sender)
	local head = kinds[2] .. ":"
	local buf = head
	for _, e in ipairs(list) do
		local part = B36(e.id) .. "," .. B36(e.m) .. "," .. B36(math.min(e.q, 99999)) .. "," .. B36(e.age) .. ";"
		if #buf + #part > 245 then Queue(buf, "WHISPER", sender) buf = head end
		buf = buf .. part
	end
	if #buf > 2 then Queue(buf, "WHISPER", sender) end
	Queue(kinds[3], "WHISPER", sender)
end

-- a received price is kept only if it's believable: positive, not from the future, and within
-- 5x of your own price for it (when you have one)
local function Accept(from, id, m, q, ageMin, h)
	if not (id and m and ageMin) or m <= 0 or m >= math.huge or m ~= m or ageMin < 0 or ageMin * 60 > ShareFresh(h) then return false end
	local own = Store(h)[id]
	if own and own.m and own.m > 0 and (m > own.m * 5 or m < own.m / 5) then return false end
	local S = SharedStore(h)
	local t = time() - ageMin * 60
	local cur = S[id]
	if cur and cur.t and cur.t >= t then return false end
	local _,ownAge=ns.OwnPrice(id,h)
	if ownAge and time()-ownAge>=t then return false end
	if not cur then
		local n = 0
		for _ in pairs(S) do n = n + 1 end
		if n >= MAX_KEEP then return false end
	end
	S[id] = { m = m, q = q, t = t, from = from }
	return true
end

local function OnShare(text, channel, sender)
	if not ShareOn() or not text or not sender then return end
	local who = Ambiguate and Ambiguate(sender, "none") or sender
	if who == UnitName("player") then return end
	local kind, rest = text:match("^(%u):?(.*)$")
	if kind == "O" then
		local realm, market, age = rest:match("^([^:]+):([^:]+):(%d+)")
		age = tonumber(age)
		if realm ~= RealmKey() or not age then return end
		local h = market == "Neutral" and NEUTRAL or market == Faction() and "faction"
		if not h then return end
		ns.CommPeerSeen(sender)
		local lg = ShareLog(who, h)
		lg.offerT, lg.offerAge, lg.offerN = time(), age, tonumber(rest:match("^[^:]+:[^:]+:%d+:(%d+)"))
		local mine = NewestAge(h)
		-- ask only when theirs is at least 30 minutes newer than yours, once per 10 minutes per house
		if mine and mine - age < 30 then return end
		local ask = sh.asked[h]
		if ask and GetTime() - ask.at < 600 then return end
		sh.asked[h] = { at = GetTime(), peer = sender }
		sh.incoming[h][who] = { got = 0, kept = 0, scope=ns.PriceScope(h) }
		Queue("R:" .. RealmKey()..":"..market..":"..(mine or 0), "WHISPER", sender)
	elseif kind == "R" then
		local realm,market,sinceText=rest:match("^([^:]+):([^:]+):(%d+)$")
		local h = market == "Neutral" and NEUTRAL or market == Faction() and "faction"
		if realm~=RealmKey() or not h then return end
		ns.CommPeerSeen(sender)
		local since = tonumber(sinceText)
		Serve(sender, since and since > 0 and since or nil, h)
	else
		for h, kinds in pairs(KINDS) do
			local incoming = sh.incoming[h]
			local inc = incoming[who]
			if inc and inc.scope ~= ns.PriceScope(h) then incoming[who] = nil inc = nil end   -- only the scope we requested
			if inc and kind == kinds[1] then
				inc.expect = math.min(tonumber(rest) or 0, MaxSend(h))
			elseif inc and kind == kinds[2] then
				for a, b, c, d in rest:gmatch("(%w+),(%w+),(%w+),(%w+);") do
					inc.got = inc.got + 1
					if inc.got > MaxSend(h) then break end
					if Accept(who, N36(a), N36(b), N36(c), N36(d), h) then inc.kept = inc.kept + 1 end
				end
			elseif inc and kind == kinds[3] then
				incoming[who] = nil
				local lg = ShareLog(who, h)
				lg.gotT, lg.got, lg.kept = time(), inc.got, inc.kept
				if inc.kept > 0 then
					ns.ClearPrices() ns.cache = nil
					if ns.Changed then ns.Changed() end
					ns.say(("got %d newer price%s from %s's scan%s."):format(inc.kept, inc.kept == 1 and "" or "s", who, h == NEUTRAL and " of the cross-faction AH" or ""))
				end
			end
		end
	end
end

-- a shared price for an item, when it's recent and newer than your own: price, from, seconds ago
function ns.SharedPrice(id, h)
	if not ShareOn() or not ns.db or not ns.db.shared then return nil end
	local p = SharedStore(h)[id]
	if not p or not p.m then return nil end
	local age = time() - (p.t or 0)
	if age >= ShareFresh(h) then return nil end
	local _,ownAge=ns.OwnPrice(id,h)
	if ownAge and time()-ownAge>=p.t then return nil end
	return p.m, p.from, age
end

-- the price of an item on one of the two houses: copper, source ("own", "shared", ...), seconds ago,
-- who shared it. The neutral house has no fallback: only your own scans and shared ones, at any age,
-- because Auctionator and TSM don't keep the two apart.
function ns.HousePrice(id, h)
	if h ~= NEUTRAL then
		local v = ns.Price(id)
		if v then return v, ns.PriceFrom(id) end
		return nil
	end
	local sp, who, sage = ns.SharedPrice(id, h)
	if sp then return sp, "shared", sage, who end   -- only returned when newer than your own
	local own, age = ns.OwnPrice(id, h)
	if own and own > 0 then return own, "own", age end
end

function ns.AgeText(sec)
	if sec < 3600 then return math.max(1, math.floor(sec / 60)) .. " min ago" end
	if sec < 86400 then return math.floor(sec / 3600) .. "h ago" end
	return math.floor(sec / 86400) .. "d ago"
end

-- /cc share [on|off|<player>]
function ns.ShareCommand(arg)
	arg = arg and arg:match("^%s*(.-)%s*$") or ""
	if arg == "on" or arg == "off" then
		ns.db.settings.sharePrices = (arg == "on")
		ns.say("price sharing " .. arg .. (arg == "on" and ": guild and group CowCraft users swap their latest AH scans." or "."))
		if arg == "on" then OfferAll() end
	elseif arg ~= "" then
		if not ShareOn() then return ns.say("price sharing is off (/cc share on).") end
		local age = NewestAge()
		if not age and not NewestAge(NEUTRAL) then return ns.say("scan the auction house first, then share.") end
		sh.offered.faction["WHISPER" .. arg], sh.offered.neutral["WHISPER" .. arg] = nil, nil
		Offer("WHISPER", arg)
		ns.say("offered your prices to " .. arg .. " (they need CowCraft and the same realm; faction AH prices only go to your own faction).")
	else
		local n, newest = 0, nil
		local per = {}   -- from -> { n, used, newest }
		for id, p in pairs(ns.db.shared and SharedStore() or {}) do
			n = n + 1
			if not newest or p.t > newest.t then newest = p end
			local f = p.from or "?"
			per[f] = per[f] or { n = 0, used = 0, t = 0 }
			per[f].n = per[f].n + 1
			if p.t > per[f].t then per[f].t = p.t end
			if ns.SharedPrice(id) then per[f].used = per[f].used + 1 end
		end
		ns.say("price sharing is " .. (ShareOn() and "on" or "off") .. ". " .. n .. " shared prices kept"
			.. (newest and (", newest from " .. newest.from .. " " .. ns.AgeText(time() - newest.t)) or "")
			.. ". Your own newest scan: " .. (NewestAge() and (NewestAge() .. " min ago") or "none") .. ".")
		local nn = 0
		for id in pairs(ns.db.shared and SharedStore(NEUTRAL) or {}) do
			if ns.SharedPrice(id, NEUTRAL) then nn = nn + 1 end
		end
		local nold = NewestAge(NEUTRAL)
		ns.say("cross-faction AH: " .. nn .. " shared prices in use. Your own newest scan there: " .. (nold and ns.AgeText(nold * 60) or "none") .. ".")
		-- per person: what we hold from them, and the last swap each way
		local names = {}
		for who in pairs(per) do names[who] = true end
		for who in pairs(ns.db.shareLog or {}) do names[who] = true end
		local sorted = {}
		for who in pairs(names) do table.insert(sorted, who) end
		table.sort(sorted)
		local now = time()
		for _, who in ipairs(sorted) do
			local p, lg = per[who], (ns.db.shareLog or {})[who] or {}
			local bits = {}
			if p then table.insert(bits, p.n .. " of their prices kept, " .. p.used .. " newer than yours and in use") end
			if lg.offerT then table.insert(bits, "last offer " .. ns.AgeText(now - lg.offerT) .. (lg.offerN and (" (" .. lg.offerN .. " prices, scanned " .. (lg.offerAge or "?") .. " min before)") or "")) end
			if lg.gotT then table.insert(bits, "last received " .. ns.AgeText(now - lg.gotT) .. ": " .. (lg.got or 0) .. " sent, " .. (lg.kept or 0) .. " newer kept") end
			if lg.sentT then table.insert(bits, "you sent them " .. (lg.sentN or 0) .. " " .. ns.AgeText(now - lg.sentT)) end
			local ng = lg.neutral
			if ng and ng.gotT then table.insert(bits, "cross-faction prices received " .. ns.AgeText(now - ng.gotT) .. ": " .. (ng.kept or 0) .. " newer kept") end
			if ng and ng.sentT then table.insert(bits, "you sent them " .. (ng.sentN or 0) .. " cross-faction prices " .. ns.AgeText(now - ng.sentT)) end
			if #bits == 0 then table.insert(bits, "cross-faction scan offered") end
			ns.say("  " .. who .. ": " .. table.concat(bits, "; ") .. ".")
		end
		if #sorted == 0 then ns.say("  no price swaps yet. They happen when a guild or group member with CowCraft has a scan at least 30 minutes newer than yours.") end
		if ns.FriendsReport then ns.FriendsReport() end
		ns.say("/cc share off, /cc share on, /cc share <name> (send yours to a friend).")
	end
end

local sev = CreateFrame("Frame")
sev:RegisterEvent("PLAYER_LOGIN")
sev:RegisterEvent("GROUP_JOINED")
sev:RegisterEvent("CHAT_MSG_ADDON")
local function OnShareEvent(_, event, a1, a2, a3, a4)
	if event == "PLAYER_LOGIN" then
		HookAuctionator()
		if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(SPREFIX) end
		C_Timer.After(20, OfferAll)
	elseif event == "GROUP_JOINED" then
		C_Timer.After(5, OfferAll)
	elseif event == "CHAT_MSG_ADDON" and a1 == SPREFIX then
		OnShare(a2, a3, a4)
	end
end
sev:SetScript("OnEvent", OnShareEvent)
ns._ShareEvent = function(...) OnShareEvent(sev, ...) end
ns._OfferAll = OfferAll
