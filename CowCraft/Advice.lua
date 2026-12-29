-- CowCraft advice: where each character is in each guide, which materials are still useful for
-- leveling, and what to do with the rest (craft something that sells better, sell, or vendor).

local ADDON, ns = ...

-- ---------------------------------------------------------------------------
-- Prices: TSM first, then Auctionator. Copper values or nil.
-- ---------------------------------------------------------------------------

function ns.PriceSourceName()
	if ns.db then
		local P=ns.AHStore and ns.AHStore();if P and next(P) then return "CowCraft" end
		if ns.SharedStore and next(ns.SharedStore()) then return "CowCraft shared" end
	end
	if TSM_API and TSM_API.GetCustomPriceValue then return "TSM" end
	if Auctionator and Auctionator.API and Auctionator.API.v1 then return "Auctionator" end
	if ns.db and ns.db.ah then
		local P = ns.AHStore and ns.AHStore()
		if P and next(P) then return "CowCraft" end
	end
	return nil
end

local priceCache, demandCache = {}, {}
-- items whose own-scan price was replaced by Auctionator's (the scan looked wrong): their scan data
-- (listing counts, history) isn't trusted either
ns.scanOverruled = {}
local function TrustedOwn(id)
	if not ns.OwnPrice then return end
	ns.Price(id)
	if ns.scanOverruled[id] then return end
	return ns.OwnPrice(id)
end
ns.TrustedOwn = TrustedOwn

-- How to sort an auction house search so the cheapest listings come first: stacking goods
-- (commodities) by unit price, gear and other single items by buyout (as Auctionator does). Sorting
-- gear by "price" returned listings out of order, so scans saw e.g. 9s 96c for wands selling at 3s 65c.
local COMMODITY_SORTS = { { sortOrder = 0, reverseSort = false } }   -- Enum.AuctionHouseSortOrder.Price
local ITEM_SORTS = { { sortOrder = 4, reverseSort = false } }        -- Enum.AuctionHouseSortOrder.Buyout
function ns.IsCommodity(id)
	local A = C_AuctionHouse
	if A and A.GetItemCommodityStatus then
		local ok, st = pcall(A.GetItemCommodityStatus, id)
		if ok and st and st ~= 0 then return st == 2 end   -- Enum.ItemCommodityStatus: 1 item, 2 commodity
	end
	local stack = select(8, ns.GetItemInfo(id))
	if stack then return stack > 1 end
	local classID = select(6, ns.GetItemInfoInstant(id))
	return not (classID == 2 or classID == 4)   -- weapons and armour are single items
end
function ns.AHSorts(id) return ns.IsCommodity(id) and COMMODITY_SORTS or ITEM_SORTS end
-- The newest of: your own scan, a guildmate's shared scan, and Auctionator's scan (its own full or
-- incremental scan, timed by ns.AuctionatorPrice), when under 2 days old. Then TSM, then any
-- Auctionator price, then an older own scan. ns.PriceFrom(id) says which one was used.
local priceSrc = {}
local FRESH = 48 * 3600
function ns.Price(id)
	if not id then return nil end
	local c = priceCache[id]
	if c ~= nil then return c or nil end
	local v, from, t, who
	local now = time()
	local own, age = nil, nil
	if ns.OwnPrice then own, age = ns.OwnPrice(id) end
	if own and own > 0 and age < FRESH then v, from, t = own, "own", now - age end
	-- a guildmate's newer scan (Scan.lua: shared prices) beats your own older one
	if ns.SharedPrice then
		local sp, sfrom, sage = ns.SharedPrice(id)
		if sp and (not t or now - sage > t) then v, from, t, who = sp, "shared", now - sage, sfrom end
	end
	-- Auctionator's scan, when it's the newest
	local ap, aage
	if ns.AuctionatorPrice then ap, aage = ns.AuctionatorPrice(id) end
	if ap and aage < FRESH and (not t or now - aage > t) then v, from, t, who = ap, "auctionator", now - aage, nil end
	-- sanity check: a fresh Auctionator price far below our own scan means our scan misread the
	-- listings (older versions sorted gear searches wrong); trust Auctionator then
	if v and from ~= "auctionator" and ap and aage <= 86400 and v > ap * 2 then
		v, from, t, who = ap, "auctionator", now - aage, nil
		ns.scanOverruled[id] = true
	end
	if not v and TSM_API and TSM_API.GetCustomPriceValue then
		local ok, val = pcall(TSM_API.GetCustomPriceValue, ns.db.settings.priceSource, "i:" .. id)
		if ok and type(val) == "number" and val > 0 then v, from = val, "tsm" end
	end
	if not v and ap then v, from, t = ap, "auctionator", now - aage end
	if not v and own and own > 0 then v, from, t = own, "own", now - age end
	priceCache[id] = v or false
	priceSrc[id] = v and { from, t and (now - t), who } or false
	return v
end

-- where ns.Price got its price: "own", "shared", "auctionator", "tsm" or nil; age in seconds
-- (nil for TSM); who shared it
function ns.PriceFrom(id)
	if priceSrc[id] == nil then ns.Price(id) end
	local s = priceSrc[id]
	if not s then return nil end
	return s[1], s[2], s[3]
end

function ns.ClearPrices() wipe(priceCache) wipe(priceSrc) wipe(demandCache) wipe(ns.scanOverruled) end

-- How well an item actually sells, from TSM (nil when TSM has nothing):
--   rate    = region sale rate (share of auctions that sell, 0-1)
--   perDay  = region sold per day (whole Forever region, not just your realm)
--   mine    = your own sale rate from TSM Accounting (0-1), expires = your expires since last sale
--   listed  = auctions up on your realm at the last scan
--   have    = how many you already have (all chars, mail, and on the AH)
local SLOW_RATE = 0.05      -- under 5% of auctions sell: too slow to craft for
local OK_RATE = 0.15        -- under 15%: sells, but slowly
local DAYS = 3              -- don't craft more than about 3 days of sales
local function TSMNum(str, id)
	if not (TSM_API and TSM_API.GetCustomPriceValue) then return nil end
	local ok, v = pcall(TSM_API.GetCustomPriceValue, str, "i:" .. id)
	if ok and type(v) == "number" then return v end
end
-- listings that vanished between our scans, per day (rough: sold, expired or cancelled); nil under 6h
function ns.ListingChurn(h)
	if not h or #h < 2 then return nil end
	local gone, span = 0, h[#h][1] - h[1][1]
	for i = 2, #h do
		local drop = (h[i - 1][2] or 0) - (h[i][2] or 0)
		if drop > 0 then gone = gone + drop end
	end
	if span >= 6 * 3600 then return gone / (span / 86400) end
end
function ns.Demand(id)
	if not id then return nil end
	local c = demandCache[id]
	if c ~= nil then return c or nil end
	local d = {}
	local r = TSMNum("DBRegionSaleRate*1000", id)
	if r then d.rate = r / 1000 end
	local p = TSMNum("DBRegionSoldPerDay*1000", id)
	if p then d.perDay = p / 1000 end
	local m = TSMNum("SaleRate*100", id)
	if m then d.mine = m / 100 end
	d.expires = TSMNum("NumExpires", id)
	d.listed = TSMNum("DBNumAuctions", id)
	if TSM_API and TSM_API.GetPlayerTotals then
		local ok, a, b, cc, dd = pcall(TSM_API.GetPlayerTotals, "i:" .. id)
		if ok then d.have = (a or 0) + (b or 0) + (cc or 0) + (dd or 0) end
	end
	-- without TSM: CowCraft's own memory. Your sold / expired auctions (from mail) give your own
	-- sale rate; listings that vanish between our scans give a rough "sold per day" on this realm.
	if not d.mine and ns.SalesStore then
		local e = ns.SalesStore()[id]
		local done = e and ((e.sold or 0) + (e.expired or 0)) or 0
		if done >= 3 then
			d.mine = (e.sold or 0) / done
			d.expires = d.expires or e.expired
		end
	end
	if not d.perDay and ns.OwnPrice then
		local _, _, own = TrustedOwn(id)
		d.perDay = own and ns.ListingChurn(own.h)
		if d.perDay then d.local_ = true end
		if own and own.q and not d.listed then d.listed = own.n or own.q end
	end
	if not d.have then d.have = ns.Owned(id) end
	if not (d.rate or d.perDay or d.mine) then demandCache[id] = false return nil end
	-- slow: hardly anything sells region-wide, or your own posts keep expiring
	d.slow = (d.rate and d.rate < SLOW_RATE) or (d.mine and d.mine < SLOW_RATE and (d.expires or 0) >= 5) or false
	d.meh = not d.slow and ((d.rate and d.rate < OK_RATE) or (not d.rate and d.mine and d.mine < OK_RATE)) or false
	-- how many more are worth making: a few days of sales, minus what you already have
	if d.perDay then
		d.cap = math.max(math.floor(d.perDay * DAYS + 0.5), 3) - (d.have or 0)
	end
	demandCache[id] = d
	return d
end

-- "sells 32% of the time, ~4/day in the region"
function ns.DemandText(d)
	if not d then return "no sale data yet" end
	local parts = {}
	if d.rate then table.insert(parts, ("sells %d%% of the time"):format(math.floor(d.rate * 100 + 0.5))) end
	if d.perDay then table.insert(parts, ("~%s/day " .. (d.local_ and "gone from your realm's AH" or "in the region")):format(d.perDay >= 10 and math.floor(d.perDay + 0.5) or (math.floor(d.perDay * 10 + 0.5) / 10))) end
	if d.mine then table.insert(parts, ("your own sales %d%%"):format(math.floor(d.mine * 100 + 0.5))) end
	if d.listed then table.insert(parts, d.listed .. " listed now") end
	return table.concat(parts, ", ")
end

function ns.VendorPrice(id)
	local sell = select(11, ns.GetItemInfo(id))
	return sell and sell > 0 and sell or nil
end

-- What a sale actually puts in your pocket: the AH keeps a 5% cut, and the deposit is lost when an
-- auction expires (you get it back when it sells), so it costs deposit x (chance it doesn't sell).
-- profession tools: keep one per profession you have (only extra copies may be sold or banked)
ns.TOOLS = {
	[5956] = "Blacksmithing",                          -- Blacksmith Hammer
	[6219] = "Engineering", [10498] = "Engineering",   -- Arclight Spanner, Gyromatic Micro-Adjustor
	[2901] = "Mining",                                 -- Mining Pick
	[7005] = "Skinning", [12709] = "Skinning",         -- Skinning Knife, Finkle's Skinner
	[6218] = "Enchanting", [6339] = "Enchanting", [11130] = "Enchanting", [11145] = "Enchanting", [16207] = "Enchanting", -- Runed rods
	[9149] = "Alchemy",                                -- Philosopher's Stone
	[4471] = "Cooking",                                -- Flint and Tinder
	[20815] = "Jewelcrafting",                         -- Jeweler's Kit
	[6256] = "Fishing", [6365] = "Fishing", [6366] = "Fishing", [6367] = "Fishing", [12225] = "Fishing",
	[19022] = "Fishing", [19970] = "Fishing",          -- fishing poles
	[40772] = "*",                                     -- Gnomish Army Knife (counts as several tools)
}

local function HasProf(c, prof)
	for p in pairs(c and c.profs or {}) do
		local cp = ns.CanonicalProf and ns.CanonicalProf(p) or p
		if prof == "*" or cp == prof or p == prof then return true end
	end
	return false
end

-- how many of this item to keep because it's a profession tool: nil when it isn't a tool.
-- One copy per character, on characters that have the profession (key: whose stock this is;
-- nil = all your characters together).
function ns.ToolKeep(id, key)
	local prof = ns.TOOLS[id]
	if not prof then
		local name = ns.db and ns.db.toolNames and ns.GetItemInfo(id)
		prof = name and ns.db.toolNames[name]
		if not prof then return nil end
	end
	local n = 0
	for k, c in pairs(ns.db and ns.db.chars or {}) do
		if (key == nil or k == key) and HasProf(c, prof) then n = n + 1 end
	end
	if key ~= nil and n == 0 then
		-- this character doesn't use it: keep it anyway if an alt with that profession could
		for _, c in pairs(ns.db.chars or {}) do if HasProf(c, prof) then return 1 end end
	end
	return n
end

-- which profession "buy" and "withdraw" are for: nil = all of this character's crafting professions.
-- An explicit AH For: pick wins, then bank selection (including empty), then the last opened profession.
function ns.MyCraftProfs()
	local c = ns.db.chars[ns.charKey]
	local out = {}
	for prof in pairs(c and c.profs or {}) do
		local p = ns.CanonicalProf and ns.CanonicalProf(prof) or prof
		if ns.CRAFT_GUIDES[p] then table.insert(out, p) end
	end
	table.sort(out)
	return out
end

function ns.BuyProf()
	local st = ns.db.settings
	local pick = st.buyProf and st.buyProf[ns.charKey]
	if pick == "all" then return nil end
	local mine = {}
	for _, p in ipairs(ns.MyCraftProfs()) do mine[p] = true end
	if pick and mine[pick] then return pick end
	-- what you're leveling (bank profession selection), when it's one profession
	local focus = ns.BankFocus and ns.BankFocus()
	if focus then
		local only
		for p in pairs(focus) do if only then only = nil break end only = p end
		if only then return only end
		return nil
	end
	local last = st.lastProf and st.lastProf[ns.charKey]
	if last and mine[last] then return last end
	return nil
end

function ns.CycleBuyProf()
	local list = ns.MyCraftProfs()
	local cur = ns.BuyProf()
	local nxt = "all"
	if not cur then nxt = list[1] or "all"
	else
		for i, p in ipairs(list) do if p == cur then nxt = list[i + 1] or "all" end end
	end
	ns.db.settings.buyProf = ns.db.settings.buyProf or {}
	ns.db.settings.buyProf[ns.charKey] = nxt
	return ns.BuyProf()
end

-- the professions to buy for: the "For:" button's pick, else what you're leveling (bank), else the
-- last profession window you opened. A set of names, or nil for all of them.
function ns.BuyFocus()
	local st = ns.db.settings
	local pick = st.buyProf and st.buyProf[ns.charKey]
	if pick == "all" then return nil end
	local p = ns.BuyProf()
	if p then return { [p] = true } end
	local f = ns.BankFocus and ns.BankFocus()
	return f
end

function ns.BuyProfLabel()
	local f = ns.BuyFocus()
	if f then
		if not next(f) then return "no professions selected" end
		local names = {}
		for p in pairs(f) do table.insert(names, p) end
		table.sort(names)
		return table.concat(names, " + ")
	end
	local p = ns.BuyProf()
	if p then return p end
	return #ns.MyCraftProfs() > 1 and "all professions" or (ns.MyCraftProfs()[1] or "all professions")
end

-- Drinks a mana user still drinks: never suggested for selling until the character can use the next
-- tier up (level it needs). Warriors and rogues don't need drinks.
ns.DRINK_TIERS = {
	{ 159, 1 },    -- Refreshing Spring Water
	{ 1179, 5 },   -- Ice Cold Milk
	{ 1205, 15 },  -- Melon Juice
	{ 1708, 25 },  -- Sweet Nectar
	{ 1645, 35 },  -- Moonberry Juice
	{ 8766, 45 },  -- Morning Glory Dew
}
local NO_MANA = { WARRIOR = true, ROGUE = true }
-- fishing lures and bait: a fisher keeps them in bags (never deposited, sold or mailed)
ns.FISHING_LURES = {
	[6529] = true, [6530] = true, [6532] = true, [6533] = true,   -- Shiny Bauble, Nightcrawlers, Bright Baubles, Aquadynamic Fish Attractor
	[6811] = true, [7307] = true,                                 -- Aquadynamic Fish Lens, Flesh Eating Worm
}
function ns.KeepLure(id, key)
	if not ns.FISHING_LURES[id] then return false end
	local c = ns.db and ns.db.chars[key or ns.charKey]
	for p in pairs(c and c.profs or {}) do
		if (ns.CanonicalProf and ns.CanonicalProf(p) or p) == "Fishing" then return true end
	end
	return false
end
-- your drinks and, for a fisher, lures: they stay in your bags
function ns.KeepDrink(id, key)
	if ns.KeepLure(id, key) then return true end
	local c = ns.db and ns.db.chars[key or ns.charKey]
	if not c or NO_MANA[c.class or ""] then return false end
	local lvl = c.level or 0
	for i, t in ipairs(ns.DRINK_TIERS) do
		if t[1] == id then
			local nxt = ns.DRINK_TIERS[i + 1]
			return lvl >= t[2] - 5 and (not nxt or lvl < nxt[2])
		end
	end
	return false
end

ns.AH_CUT = 0.05
-- h: "neutral" for the goblin house (15% cut, five times the deposit), otherwise your faction's
function ns.AHCut(h) return h == "neutral" and 0.15 or ns.AH_CUT end
-- deposit / vendor price for 2h, 8h, 24h until we learn the item's real one (24h: matches the
-- deposits recorded in game; 2h and 8h: player-reported)
local DEP_EST = { 0.05, 0.20, 0.60 }
function ns.DepositPer(id, h)
	local dur = (ns.db and ns.db.settings.postDuration) or 3
	if h == "neutral" then return ns.DepositPer(id) * 5 end
	local known = ns.db and ns.db.deposit and ns.db.deposit[id]
	if known and known[dur] then return known[dur] end
	local A = C_AuctionHouse
	-- only learned at your faction's house: the neutral one may quote its own rate
	if A and A.CalculateCommodityDeposit and ns.AHOpen and ns.AHOpen() and not (ns.AHHouse and ns.AHHouse() == "neutral") then
		local ok, v = pcall(A.CalculateCommodityDeposit, id, dur, 100)
		if ok and type(v) == "number" and v > 0 then
			ns.db.deposit = ns.db.deposit or {}
			ns.db.deposit[id] = ns.db.deposit[id] or {}
			ns.db.deposit[id][dur] = v / 100
			return v / 100
		end
	end
	return (ns.VendorPrice(id) or 0) * (DEP_EST[dur] or 0.3)
end

-- chance a posted auction sells: your own rate, else the region's, else a coin flip
function ns.SellChance(id, h)
	local d
	if h == "neutral" then d = ns.HouseSales(id, h) else d = ns.Demand(id) end
	local c = d and (d.mine or d.rate)
	if not c then return 0.5 end
	return math.min(math.max(c, 0.05), 1)
end

-- net copper per item from selling at `price` on the AH
function ns.NetSale(id, price, h)
	if not price then return nil end
	return price * (1 - ns.AHCut(h)) - ns.DepositPer(id, h) * (1 - ns.SellChance(id, h))
end

-- How an item sells on one house, from your own mail and that house's scans only:
-- { sold, expired, mine = share of your auctions that sold (3 or more ended), perDay, listed }
function ns.HouseSales(id, h)
	local d = {}
	local e = ns.SalesStore and ns.SalesStore(h)[id]
	d.sold, d.expired = e and e.sold or 0, e and e.expired or 0
	if d.sold + d.expired >= 3 then d.mine = d.sold / (d.sold + d.expired) end
	local _, _, own = ns.OwnPrice(id, h)
	d.perDay = own and ns.ListingChurn(own.h)
	d.listed = own and own.q
	return d
end

-- Compare the two houses for one item: what you'd keep per item after each one's cut and deposit
-- risk. nil unless both have a price. better = "neutral" / "faction" when the gap is worth it.
function ns.CompareHouses(id)
	local fp, _, fage = ns.HousePrice(id)
	local np, _, nage = ns.HousePrice(id, "neutral")
	if not fp or not np then return nil end
	local c = { faction = ns.NetSale(id, fp), neutral = ns.NetSale(id, np, "neutral"), fp = fp, np = np, fage = fage, nage = nage }
	local lo, hi = math.min(c.faction, c.neutral), math.max(c.faction, c.neutral)
	if hi > 0 and hi - lo >= 10 and hi >= lo * 1.1 then c.better = c.neutral > c.faction and "neutral" or "faction" end
	return c
end

-- items you own or can make that would bring more on the neutral house, best first. Prices older
-- than a week on either side don't count.
function ns.NeutralFinds()
	local ids, list, WEEK = {}, {}, 7 * 86400
	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		for id in pairs(c.bags or {}) do ids[id] = true end
		for id in pairs(c.bank or {}) do ids[id] = true end
		for _, r in pairs(c.recipes or {}) do
			for _, rec in pairs(r.list or {}) do if rec.out and not rec.unlearned then ids[rec.out] = true end end
		end
	end
	for id in pairs(ids) do
		if type(id) == "number" and ns.HousePrice(id, "neutral") and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) then
			local c = ns.CompareHouses(id)
			if c and c.better == "neutral" and (c.fage or 0) < WEEK and (c.nage or 0) < WEEK then
				c.id, c.sales = id, ns.HouseSales(id, "neutral")
				table.insert(list, c)
			end
		end
	end
	table.sort(list, function(x, y)
		local dx, dy = x.neutral - x.faction, y.neutral - y.faction
		if dx ~= dy then return dx > dy end
		return x.id < y.id
	end)
	return list
end

-- Disposal opportunity is different from the price of buying replacements.
-- A known vendor alternative always remains available even when AH asks dip.
function ns.OpportunityValue(id)
	return math.max(ns.NetSale(id,ns.Price(id)) or 0,ns.VendorPrice(id) or 0)
end

-- what a vendor charges: the real price once you've visited a vendor that sells it, otherwise the
-- usual 4x the item's sell price
function ns.VendorBuyPrice(id)
	local known = ns.db and ns.db.vendorBuy and ns.db.vendorBuy[id]
	if known then return known end
	local sell = ns.VendorPrice(id)
	return sell and sell * 4 or nil
end

local function IsBoP(id)
	local bind = select(14, ns.GetItemInfo(id))
	return bind == 1
end

-- Craft profit, the same rule everywhere (crafting panel "Make gold", bank Withdraw / Deposit):
-- mats cost their AH price (vendor reagents: what the vendor charges), and a craft only counts
-- when it earns at least 10% over its mats and at least 10 copper.
function ns.RecipeMatCost(mats)
	local cost = 0
	for _, m in ipairs(mats or {}) do
		local p
		if ns.VENDOR_REAGENTS[m[1]] then p = ns.VendorBuyPrice(m[1]) or ns.Price(m[1])
		else p = ns.Price(m[1]) or ns.VendorBuyPrice(m[1]);if p then p=math.max(p,ns.OpportunityValue(m[1])) end end
		if not p then return nil end
		cost = cost + p * m[2]
	end
	return cost
end

-- Is this item's price likely an asking price nobody pays? Without TSM's sale data, CowCraft
-- looks for the usual signs: gear listed far above its vendor value (crafted gear rarely sells
-- that high), only a listing or two (one seller's price), a sudden jump over recent scans, nothing
-- selling between scans, or a profit far above the mats' cost. Returns a list of reasons, or nil.
local RISK_VENDOR_X, RISK_JUMP_X, RISK_PROFIT_X = 8, 2, 5
function ns.PriceRisk(id, cost)
	local price = id and ns.Price(id)
	if not price then return nil end
	local why = {}
	local classID = select(6, ns.GetItemInfoInstant(id))
	local vendor = ns.VendorPrice(id)
	if (classID == 2 or classID == 4) and vendor and price >= vendor * RISK_VENDOR_X then
		table.insert(why, ("listed at %dx its vendor price: crafted gear rarely sells that high"):format(math.floor(price / vendor + 0.5)))
	end
	local _, age, own = TrustedOwn(id)
	if own and age and age < 48 * 3600 then
		if own.n and own.n > 0 and own.n <= 2 then
			table.insert(why, own.n == 1 and "only 1 auction up: the price is one seller's asking price" or "only 2 auctions up: the price is what a couple of sellers ask")
		end
		local h = own.h
		if h and #h >= 4 and own.min then
			local past = {}
			for i = 1, #h - 1 do if (h[i][3] or 0) > 0 then table.insert(past, h[i][3]) end end
			table.sort(past)
			local med = past[math.ceil(#past / 2)]
			if med and own.min >= med * RISK_JUMP_X then
				table.insert(why, ("jumped to %dx its usual price in your recent scans (usually %s)"):format(math.floor(own.min / med + 0.5), ns.Money(med)))
			end
		end
	end
	local d = ns.Demand(id)
	if d and d.local_ and d.perDay == 0 and (d.listed or 0) > 0 then
		table.insert(why, "none of the listings sold between your scans")
	end
	-- cheap mats prove nothing when the region really buys it (Mooncloth from Felcloth)
	local proven = d and not d.local_ and (d.rate or 0) >= 0.5 and (d.perDay or 0) >= 5
	if not proven and cost and cost > 0 and price >= cost * RISK_PROFIT_X then
		table.insert(why, ("sells for %dx the mats' cost: that's usually an asking price, not a selling price"):format(math.floor(price / cost + 0.5)))
	end
	return #why > 0 and why or nil
end

function ns.GoodProfit(profit, cost)
	return profit and cost and profit >= 10 and profit >= cost * 0.10 or false
end

-- this character's learned recipes that make gold, from the recipes it has recorded:
-- { rid, rec, profit, made, cap = crafts worth making (about 3 days of sales) or nil }
function ns.GoldCrafts(key)
	local c = ns.db.chars[key or ns.charKey]
	local out = {}
	for prof, r in pairs(c and c.recipes or {}) do
		for rid, rec in pairs(r.list or {}) do
			if ns.RecipeReady(key or ns.charKey, prof, rid, rec, r) and rec.out and rec.mats and #rec.mats > 0 and not IsBoP(rec.out) then
				local value = ns.NetSale(rec.out, ns.Price(rec.out))
				local cost = ns.RecipeMatCost(rec.mats)
				if value and cost then
					local made = rec.made or 1
					local profit = value * made - cost
					local d = ns.Demand(rec.out)
					local dead = d and (d.slow or (d.cap and d.cap <= 0))
					if ns.GoodProfit(profit, cost) and not dead then
						local risk = ns.PriceRisk(rec.out, cost / made)
						local cap = d and d.cap and math.max(math.floor(d.cap / made), 1) or nil
						-- risky price: only a couple, to test the market
						if risk then cap = math.min(cap or 2, 2) end
						table.insert(out, { rid = rid, rec = rec, prof = prof, profit = profit, made = made, cap = cap, risk = risk })
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if (a.risk ~= nil) ~= (b.risk ~= nil) then return b.risk ~= nil end
		return a.profit > b.profit
	end)
	return out
end


-- money everywhere in CowCraft: coin icons and coin-coloured numbers (see ns.Coins below)
function ns.Money(c) return ns.Coins(c) end

-- money with coin icons and coin-coloured numbers (works without GetCoinTextureString)
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:1:0|t"   -- size 0 = the text's height
function ns.Coins(c, size)
	if not c then return "|cffa0a0a0?|r" end
	c = math.floor(c + 0.5)
	size = size or 0
	local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local out = {}
	if g > 0 then table.insert(out, "|cffffd700" .. (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g) .. "|r" .. COIN:format("Gold", size, size)) end
	if s > 0 then table.insert(out, "|cffd8d8e0" .. s .. "|r" .. COIN:format("Silver", size, size)) end
	if cp > 0 or #out == 0 then table.insert(out, "|cffeda55f" .. cp .. "|r" .. COIN:format("Copper", size, size)) end
	return table.concat(out, " ")
end

-- ---------------------------------------------------------------------------
-- Item names and links (works before the client has cached the item)
-- ---------------------------------------------------------------------------

function ns.ItemName(id)
	local name = ns.GetItemInfo(id)
	return name or ns.ITEM_NAMES[id] or ("item " .. id)
end

local QUALITY_COLOR = { [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000" }
local function RawLink(id)
	local name, link, quality = ns.GetItemInfo(id)
	if link then return link end
	if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
	return ("|c%s|Hitem:%d|h[%s]|h|r"):format(QUALITY_COLOR[quality or 1] or "ffffffff", id, name or ns.ITEM_NAMES[id] or ("item " .. id))
end
ns.RawLink = RawLink

-- link with the item's icon in front
function ns.ItemLink(id)
	local icon = select(5, ns.GetItemInfoInstant(id))
	return (icon and ("|T" .. icon .. ":14:14|t ") or "") .. RawLink(id)
end

-- ---------------------------------------------------------------------------
-- Guides
-- ---------------------------------------------------------------------------

-- Saved per character AND canonical profession. Unset choices use Easiest.
-- Retire the old character-wide choice rather than seeding implicit Tested defaults.
-- Reads may migrate storage, but must never notify/refresh while a panel is rendering.
function ns.RouteOf(who, prof)
	local c = type(who) == "table" and who or (ns.db and ns.db.chars[who or ns.charKey])
	prof = ns.CanonicalProf(prof) or prof
	if c then c.route = nil end
	return c and c.routes and c.routes[prof] == "tested" and "tested" or "easiest"
end
function ns.GuideFor(prof, who, route)
	local c = type(who) == "table" and who or (ns.db and ns.db.chars[who or ns.charKey])
	prof = ns.CanonicalProf(prof) or prof
	if (route or ns.RouteOf(c or who, prof)) == "easiest" then
		local e = ns.EASIEST_GUIDES and ns.EASIEST_GUIDES[prof]
		local g = e and (e[c and c.faction == "Horde" and "Horde" or "Alliance"] or e.Alliance)
		if g then return g end
	end
	return ns.CRAFT_GUIDES[prof]
end
function ns.RouteName(route) return route == "easiest" and "Easiest (Wowhead's calculated planner)" or "Tried & Tested" end
function ns.SetRoute(key, prof, route)
	local c = ns.db.chars[key or ns.charKey]
	prof = ns.CanonicalProf(prof)
	if not c or not prof or (route ~= "tested" and route ~= "easiest") then return end
	c.route = nil
	c.routes = c.routes or {}
	if c.routes[prof] == route then return end
	c.routes[prof] = route
	ns.cache = nil
	ns.Changed()
	if ns.StepsChanged then ns.StepsChanged() end
	if ns.UpdateMailPanel then ns.UpdateMailPanel() end
	if ns.RefreshCraftPanel then ns.RefreshCraftPanel() end
	if ns.RouteNeedsChanged then ns.RouteNeedsChanged() end
	print("|cff66ccffCowCraft:|r " .. (c.name or "this character") .. " now follows the " .. ns.RouteName(ns.RouteOf(c, prof)) .. " route for " .. prof .. ". Guide, shopping and planning use this choice. Shared donations cover both available routes.")
end

-- step that covers this skill, or the next one if skill is in a gap
function ns.StepIndex(steps, skill)
	for i, s in ipairs(steps) do
		if skill >= s.from and skill < s.to then return i end
	end
	for i, s in ipairs(steps) do
		if s.from > skill then return i end
	end
	return nil
end

-- crafts still needed in a step, scaled to where you are inside it
function ns.CraftsLeft(step, skill)
	if skill >= step.to then return 0 end
	local from = math.max(step.from, skill)
	local frac = (step.to - from) / math.max(1, step.to - step.from)
	return math.max(1, math.ceil(step.crafts * frac))
end

-- Forever rank level requirements (icy-veins WoW Forever professions overview):
-- crafting and Fishing: Journeyman 10, Expert 20, Artisan 35; gathering: Journeyman none, Expert 10, Artisan 25
ns.GATHER_RANK_LEVEL = { Journeyman = 0, Expert = 10, Artisan = 25 }
local GATHERING = { Herbalism = true, Mining = true, Skinning = true }

-- character level needed to learn the rank that lifts `cap`, and that rank's name
function ns.RankLevel(prof, cap)
	for _, r in ipairs(ns.RANKS) do
		if r.cap == cap and r.name then
			local lvl = GATHERING[prof] and ns.GATHER_RANK_LEVEL[r.name] or r.level
			return lvl, r.name
		end
	end
end

-- Ranks no trainer teaches. NPC, place and item/quest checked against Wowhead Forever and QuestieDB (2026-12-28).
ns.RANK_SOURCES = {
	Cooking = {
		Expert = { book = "Expert Cookbook", { "Shandrina", "Ashenvale (Silverwind Refuge)", 49.48, 67.09, 1440, "A" }, { "Wulan", "Desolace (Shadowprey Village)", 26.17, 69.65, 1443, "H" } },
		Artisan = { quest = "Clamlette Surprise", { "Dirge Quikcleave", "Tanaris (Gadgetzan)", 52.63, 28.11, 1446, "both" } },
	},
	["First Aid"] = {
		Expert = { book = "Expert First Aid - Under Wraps", { "Deneb Walker", "Arathi Highlands (Stromgarde Keep)", 26.97, 58.83, 1417, "A" }, { "Balai Lok'Wein", "Dustwallow Marsh (Brackenwall Village)", 36.49, 30.36, 1445, "H" } },
		Artisan = { quest = "Triage", { "Doctor Gustaf VanHowzen", "Dustwallow Marsh (Theramore)", 67.76, 48.97, 1445, "A" }, { "Doctor Gregory Victor", "Arathi Highlands (Hammerfall)", 73.41, 36.89, 1417, "H" } },
	},
	Fishing = {
		Expert = { book = "Expert Fishing - The Bass and You", { "Old Man Heming", "Stranglethorn Vale (Booty Bay)", 27.42, 77.16, 1434, "both" } },
		Artisan = { quest = "Nat Pagle, Angler Extreme", { "Nat Pagle", "Dustwallow Marsh", 58.61, 60.06, 1445, "both" } },
	},
}
if ns.VENDORS and ns.VENDORS["Deneb Walker"] then ns.VENDORS["Deneb Walker"].zone = "Arathi Highlands (Stromgarde Keep)" end

function ns.RankSourceText(prof, rank, faction)
	local r = ns.RANK_SOURCES[prof] and ns.RANK_SOURCES[prof][rank]
	if not r then return nil end
	local fac = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	local who = {}
	for _, n in ipairs(r) do
		if not fac or n[6] == "both" or n[6] == fac then
			table.insert(who, n[1] .. ", " .. n[2] .. " " .. ns.PinLink(n[1], n[2], n[3], n[4], n[5]))
		end
	end
	who = table.concat(who, " or ")
	if r.book then return "from the book " .. r.book .. ", sold by " .. who .. " or on the AH" end
	return "from the quest " .. r.quest .. " at skill 225: " .. who
end

function ns.RankHint(prof, skill, max, c)
	if not skill or not max then return nil end
	if skill >= 300 then return "Maxed. Nice!" end
	if max >= 300 then return nil end
	local need, rank = ns.RankLevel(prof, max)
	if not rank then return nil end
	local lvl = c and c.level
	-- level-gated: say so, and what to do meanwhile
	if lvl and need and lvl < need then
		if skill >= max - 5 then
			return ("You're at your cap (%d). %s needs character level %d and you're %d, so park this profession for now: level up %d more, keep the mats for the next steps (Deposit keeps them in the bank), and come back."):format(max, rank, need, lvl, need - lvl)
		end
		return ("Heads up: you can only go to %d for now. %s (to go past it) needs character level %d and you're %d. Keep leveling the profession to %d meanwhile."):format(max, rank, need, lvl, max)
	end
	if skill >= max - 5 then
		local fac = c and c.faction or ns.charFaction
		-- Expert and Artisan Cooking, First Aid and Fishing are a book and a quest, not a trainer
		local how = ns.RankSourceText(prof, rank, fac)
		if not how then how = ns.TRAINERS and ns.TRAINERS[prof] and ("from " .. ns.TrainerText(prof, max, fac, max + 75)) or "from your trainer" end
		return ("You're %s your cap (%d). Learn %s %s%s."):format(skill >= max and "at" or "near", max, rank, how, need and need > 0 and (" (needs character level " .. need .. ")") or "")
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Demand: what every character still needs to finish their guides
-- ---------------------------------------------------------------------------

-- Build: need[id] = { total = n, uses = { {key, name, prof, skill, step, amount, now} } }
-- Leveling stock (Bob 2026-12-08, rule 1): keep what the next stretch of leveling takes, not the
-- whole route to 300. Leather, cloth and metal (ore, bars, stones) go by tier: the tier you're on now
-- plus the next one. Everything else, and every mat of the "messy" professions (Alchemy, Enchanting,
-- Cooking, First Aid, Fishing), goes by recipe: kept while a guide step starting within the next
-- ns.KEEP_WINDOW skill points uses it. Settings().tierKeep = false keeps the whole route again.
ns.KEEP_WINDOW = 75
local TIERS = {
	leather = { { 2934, 2318, 783, 4231 }, { 2319, 4232, 4233 }, { 4234, 4235, 4236 }, { 4304, 8169, 8172 }, { 8170, 8171, 15407 } },
	cloth = { { 2589, 2996 }, { 2592, 2997 }, { 4306, 4305 }, { 4338, 4339 }, { 14047, 14048 } },
	metal = { { 2770, 2840, 2835 }, { 2771, 3576, 2841, 2775, 2842, 2836 }, { 2772, 3575, 3859, 2776, 3577, 2838 },
		{ 3858, 3860, 7911, 6037, 7912 }, { 10620, 12359, 12365 } },
}
ns.MAT_TIER = {}   -- id -> { family, tier }
for fam, list in pairs(TIERS) do
	for t, ids in ipairs(list) do for _, id in ipairs(ids) do ns.MAT_TIER[id] = { fam, t } end end
end
local WINDOW_PROFS = { Alchemy = true, Enchanting = true, Cooking = true, ["First Aid"] = true, Fishing = true }

-- for one character's profession at `skill`: keep(step, id) says whether that step's mat counts
function ns.KeepFilter(prof, steps, first, skill)
	if ns.db and ns.db.settings and ns.db.settings.tierKeep == false then return function() return true end end
	local cp = ns.CanonicalProf and ns.CanonicalProf(prof) or prof
	local byTier = not WINDOW_PROFS[cp]
	-- the tier you're on per family: the highest one the current step uses. A family the current step
	-- doesn't use (leather for a tailor at 120) goes by the skill window instead.
	local cur = {}
	if byTier then
		for _, m in ipairs(steps[first].mats or {}) do
			local t = ns.MAT_TIER[m[1]]
			if t then cur[t[1]] = math.max(cur[t[1]] or 0, t[2]) end
		end
	end
	local reach = skill + ns.KEEP_WINDOW
	return function(step, id)
		if step == steps[first] then return true end
		local t = byTier and ns.MAT_TIER[id]
		if t and cur[t[1]] then return t[2] <= cur[t[1]] + 1 end
		return step.from < reach
	end
end

-- How many guide steps ahead each character works on, per profession (Bob 2026-12-09): the arrows in
-- the AH "Buy missing mats" panel and under each bank profession button set the same number. Withdraw,
-- Deposit, the vendor reagent button and Buy all cover that many steps, starting with the current one.
-- Mats of guide steps inside that range come out even when the recipe isn't learned yet (you're
-- planning to train it). Stored per character: c.stepsAhead[prof] = 1..ns.MAX_STEPS.
ns.MAX_STEPS = 10
function ns.StepsAhead(key, prof)
	local c = ns.db and ns.db.chars and ns.db.chars[key or ns.charKey]
	local cp = ns.CanonicalProf and ns.CanonicalProf(prof) or prof
	local n = c and c.stepsAhead and c.stepsAhead[cp]
	-- before 1.0.62 one number for the whole account (AH arrows only): it's the starting point
	if not n then n = ns.db and ns.db.settings and ns.db.settings.buySteps or 1 end
	return math.max(1, math.min(ns.MAX_STEPS, math.floor(tonumber(n) or 1)))
end
function ns.SetStepsAhead(key, prof, n)
	local c = ns.db.chars[key or ns.charKey]
	if not c then return end
	local cp = ns.CanonicalProf and ns.CanonicalProf(prof) or prof
	c.stepsAhead = c.stepsAhead or {}
	c.stepsAhead[cp] = math.max(1, math.min(ns.MAX_STEPS, math.floor(n)))
	ns.cache = nil
	if ns.StepsChanged then ns.StepsChanged() end
end
-- "current step" / "next 5 steps"
function ns.StepsLabel(n)
	return (n or 1) <= 1 and "current step" or ("next " .. n .. " steps")
end

local function BuildDemand(route, skipChains)
	local need = {}
	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		for prof, p in pairs(c.profs or {}) do
			local g = ns.GuideFor(prof, c, route)
			if g and p.skill and p.skill < 300 then
				local first = ns.StepIndex(g.steps, p.skill)
				if first then
					local keeps = ns.KeepFilter(prof, g.steps, first, p.skill)
					local ahead = ns.StepsAhead(key, prof)
					-- capped at the rank limit: nothing is "for now" until the next rank is trained, and with
					-- more steps picked only when the character is old enough to train it
					local capped = p.max and p.max < 300 and p.skill >= p.max
					local gated = false
					if capped then
						local lvl = ns.RankLevel and ns.RankLevel(ns.CanonicalProf and ns.CanonicalProf(prof) or prof, p.max)
						gated = lvl and c.level and c.level < lvl or false
					end
					for i = first, #g.steps do
						local s = g.steps[i]
						local left = ns.CraftsLeft(s, p.skill)
						for _, m in ipairs(s.mats) do if keeps(s, m[1]) then
							local amt = math.ceil(m[2] * left)
							local e = need[m[1]] or { total = 0, uses = {} }
							e.total = e.total + amt
							-- soon: inside the steps you picked (the arrows), what Withdraw / Deposit / vendor follow
							local soon = (i - first < ahead) and (not capped or (ahead > 1 and not gated))
							table.insert(e.uses, { key = key, name = c.name, prof = prof, skill = p.skill, step = s, amount = amt, now = (i == first) and not capped, soon = soon })
							need[m[1]] = e
						end end
					end
				end
			end
		end
	end
	if not skipChains then ns.ExpandChains(need) end
	return need
end

ns.BuildDemand = function() return BuildDemand() end

-- Donations support either guide, including alternative intermediate/direct
-- materials. Expand each profession's alternatives before taking their maximum.
-- Reserve a shared stock budget once per profession so different characters or
-- professions cannot each spend the same owned intermediate while expanding.
function ns.BuildSharedDemand(protectUnknown)
	local context = ns.ProductionContext()
	local groups = {}
	for _, route in ipairs({ "easiest", "tested" }) do
		for id, n in pairs(BuildDemand(route, true)) do
			for _, u in ipairs(n.uses) do
				local p = ns.CanonicalProf(u.prof) or u.prof
				groups[u.key] = groups[u.key] or {}
				groups[u.key][p] = groups[u.key][p] or { easiest = {}, tested = {} }
				local r = groups[u.key][p][route]
				r[id] = r[id] or { total = 0, uses = {} }
				r[id].total = r[id].total + u.amount
				r[id].uses[#r[id].uses + 1] = u
			end
		end
	end
	local remaining, need = {}, {}
	local function stock(id)
		if remaining[id] == nil then remaining[id] = ns.Owned(id) or 0 end
		return remaining[id]
	end
	for _, key in ipairs(ns.Chars()) do
		for _, p in ipairs(ns.PROF_ORDER) do
			local group = groups[key] and groups[key][p]
			if group then
				local best, balances = {}, {}
				for _, route in ipairs({ "easiest", "tested" }) do
					local demand = group[route]
					balances[route] = ns.ExpandChains(demand, stock, context, protectUnknown == true)
					for id, n in pairs(demand) do
						if not best[id] or n.total > best[id].total then best[id] = n end
					end
				end
				for id, n in pairs(best) do
					remaining[id] = math.min(balances.easiest[id] or stock(id), balances.tested[id] or stock(id))
					need[id] = need[id] or { total = 0, uses = {} }
					need[id].total = need[id].total + n.total
					for _, u in ipairs(n.uses) do need[id].uses[#need[id].uses + 1] = u end
				end
			end
		end
	end
	return need
end

-- Keep donated alternative-route materials useful on this account. Only the
-- selected guide's quantities are current/soon (withdraw/vendor planning);
-- alternative quantities are reserve stock, protected from sale and mail-away.
function ns.BuildStockDemand()
	local need = BuildDemand()
	for id, shared in pairs(ns.BuildSharedDemand(true)) do
		local have, per = {}, {}
		for _, u in ipairs(need[id] and need[id].uses or {}) do
			have[u.key] = have[u.key] or {}
			have[u.key][u.prof] = (have[u.key][u.prof] or 0) + u.amount
		end
		for _, u in ipairs(shared.uses) do
			per[u.key] = per[u.key] or {}
			local e = per[u.key][u.prof]
			if not e then
				e = {}
				for k, v in pairs(u) do e[k] = v end
				e.amount = 0
				per[u.key][u.prof] = e
			end
			e.amount = e.amount + u.amount
		end
		for key, profs in pairs(per) do for prof, u in pairs(profs) do
			local extra = u.amount - (have[key] and have[key][prof] or 0)
			if extra > 0 then
				u.amount, u.now, u.soon = extra, false, false
				need[id] = need[id] or { total=0, uses={} }
				need[id].total = need[id].total + extra
				need[id].uses[#need[id].uses+1] = u
			end
		end end
	end
	return need
end

-- A stored learned recipe is evidence only for the character/profession scanned.
-- A trainer source or another character's skill is never proof of learning it.
function ns.RecipeReady(key, prof, rid, rec, snapshot)
	local c = ns.db.chars[key]
	prof = ns.CanonicalProf(prof) or prof
	local skill
	for p, pr in pairs(c and c.profs or {}) do
		if (ns.CanonicalProf(p) or p) == prof then skill = pr.skill break end
	end
	if not skill or not snapshot or snapshot.unavailable or type(snapshot.at) ~= "number" or skill < snapshot.at or not rec or rec.unlearned then return false end
	local src = ns.RSRC and ns.RSRC[rid]
	if src and ((src[4] and src[4] ~= prof) or (src[2] == "T" and skill < (src[1] or 0))) then return false end
	return true
end

function ns.ProductionContext(only)
	local ctx = { ready = {}, chars = only and { only } or ns.Chars(), profs = {} }
	for _, key in ipairs(ctx.chars) do
		local c = ns.db.chars[key]
		for p in pairs(c and c.profs or {}) do
			local prof = ns.CanonicalProf(p) or p
			ctx.profs[prof] = ctx.profs[prof] or {}
			ctx.profs[prof][#ctx.profs[prof] + 1] = key
		end
		local per = {}
		for p, snapshot in pairs(c and c.recipes or {}) do
			local prof = ns.CanonicalProf(p) or p
			for rid, rec in pairs(snapshot.list or {}) do
				if rec.out and rec.made and rec.made > 0 and rec.mats and #rec.mats > 0 and ns.RecipeReady(key, prof, rid, rec, snapshot) then
					local old = per[rec.out]
					if not old or rid < old.rid then
						per[rec.out] = { key=key, prof=prof, rid=rid, name=rec.name, made=rec.made, mats=rec.mats, ready=true }
					end
				end
			end
		end
		for out, pr in pairs(per) do
			ctx.ready[out] = ctx.ready[out] or {}
			ctx.ready[out][#ctx.ready[out] + 1] = pr
		end
	end
	return ctx
end

-- Catalog possibilities protect stock when scans/learning are missing. They are
-- forecasts only: never current withdrawals, make/buy alternatives or donations.
local function PossibleProducers(ctx)
	local out = {}
	for sid, r in pairs(ns.ALL_RECIPES or {}) do
		if r[2] and r[2] > 0 and #r[4] > 0 and ctx.profs[r[1]] then
			if not out[r[2]] or sid < out[r[2]].rid then
				out[r[2]] = { prof=r[1], made=r[3] or 1, mats=r[4], rid=sid }
			end
		end
	end
	for id, ch in pairs(ns.CHAINS or {}) do
		if not out[id] and ctx.profs[ch[1]] then out[id] = { prof=ch[1], made=ch[2], mats=ch[3] } end
	end
	-- Unknown-to-catalog client recipes can still protect their exact scanned mats.
	for _, key in ipairs(ctx.chars) do
		local c = ns.db.chars[key]
		for p, snapshot in pairs(c and c.recipes or {}) do
			local prof = ns.CanonicalProf(p) or p
			if ctx.profs[prof] then for _, rec in pairs(snapshot.list or {}) do
				if rec.out and rec.mats and #rec.mats > 0 and not out[rec.out] then
					out[rec.out] = { prof=prof, made=rec.made or 1, mats=rec.mats }
				end
			end end
		end
	end
	return out
end

function ns.ProducerFor(id, preferred, ctx, allowUnknown)
	ctx = ctx or ns.ProductionContext()
	local list = ctx.ready[id]
	if list then
		for _, pr in ipairs(list) do if pr.key == preferred then return pr end end
		return list[1]
	end
	if not allowUnknown then return nil end
	ctx.possible = ctx.possible or PossibleProducers(ctx)
	local pr = ctx.possible[id]
	if not pr then return nil end
	local key = ctx.profs[pr.prof] and ctx.profs[pr.prof][1]
	for _, k in ipairs(ctx.profs[pr.prof] or {}) do if k == preferred then key = k break end end
	if not key then return nil end
	return { key=key, prof=pr.prof, made=pr.made, mats=pr.mats, ready=false,
		reason="Open " .. pr.prof .. " on " .. (ns.db.chars[key].name or "that character") .. " and /cc scan; train the conversion if missing." }
end

function ns.ConversionHint(id, key, ctx)
	local pr = ns.ProducerFor(id, key or ns.charKey, ctx, true)
	if not pr then return nil end
	if not pr.ready then return "Conversion unverified. " .. pr.reason end
	if pr.key ~= (key or ns.charKey) then return "Conversion is available on " .. (ns.db.chars[pr.key].name or "an alt") .. ", not this character." end
	return "Learned conversion available on this character; craft it in the profession window."
end

-- Compatibility for callers: only actual learned, capable producers, never inferred.
function ns.AutoProducers(key)
	local ctx, out = ns.ProductionContext(key), {}
	for id in pairs(ctx.ready) do out[id] = ns.ProducerFor(id, key or ns.charKey, ctx) end
	return out
end

-- Conversion recipes behind the selected guide are already planned by its
-- finished/intermediate allocation, not an additional independent skill-up job.
function ns.GuideConversions(key, prof)
	local c, outputs = ns.db.chars[key], {}
	local g = ns.GuideFor(prof, key)
	local pr = c and c.profs[prof]
	local first = g and pr and ns.StepIndex(g.steps, pr.skill)
	if not first then return outputs end
	local context = ns.ProductionContext(key)
	local function visit(id, depth)
		if outputs[id] or depth >= 4 then return end
		outputs[id] = true
		local producer = ns.ProducerFor(id, key, context)
		if producer then for _, m in ipairs(producer.mats) do visit(m[1], depth+1) end end
	end
	local keeps = ns.KeepFilter(prof, g.steps, first, pr.skill)
	local last = math.min(#g.steps, first + ns.StepsAhead(key, prof) - 1)
	for i=first,last do for _, m in ipairs(g.steps[i].mats) do if keeps(g.steps[i],m[1]) then visit(m[1],0) end end end
	return outputs
end

-- Material chains: what a needed material is made from (ore -> bar -> bronze, cloth -> bolt,
-- hide -> cured hide, light -> medium -> heavy leather). Used only when one of your characters
-- has the profession that makes it. These catalog entries protect unknown
-- reserve stock; readiness always comes from that character's learned recipe scan.
ns.CHAINS = {
	[2840] = { "Mining", 1, { { 2770, 1 } }, 1 },             -- Copper Bar <- Copper Ore
	[3576] = { "Mining", 1, { { 2771, 1 } }, 65 },             -- Tin Bar <- Tin Ore
	[2841] = { "Mining", 2, { { 2840, 1 }, { 3576, 1 } }, 65 }, -- Bronze Bar (2) <- Copper Bar + Tin Bar
	[2842] = { "Mining", 1, { { 2775, 1 } }, 75 },             -- Silver Bar
	[3575] = { "Mining", 1, { { 2772, 1 } }, 125 },             -- Iron Bar
	[3577] = { "Mining", 1, { { 2776, 1 } }, 155 },             -- Gold Bar
	[3859] = { "Mining", 1, { { 3575, 1 }, { 3857, 1 } }, 165 }, -- Steel Bar <- Iron Bar + Coal
	[3860] = { "Mining", 1, { { 3858, 1 } }, 175 },             -- Mithril Bar
	[6037] = { "Mining", 1, { { 7911, 1 } }, 230 },             -- Truesilver Bar
	[12359] = { "Mining", 1, { { 10620, 1 } }, 250 },           -- Thorium Bar
	[2996] = { "Tailoring", 1, { { 2589, 2 } }, 1 },          -- Bolt of Linen Cloth
	[2997] = { "Tailoring", 1, { { 2592, 3 } }, 75 },          -- Bolt of Woolen Cloth
	[4305] = { "Tailoring", 1, { { 4306, 4 } }, 125 },          -- Bolt of Silk Cloth
	[4339] = { "Tailoring", 1, { { 4338, 5 } }, 175 },          -- Bolt of Mageweave
	[14048] = { "Tailoring", 1, { { 14047, 5 } }, 250 },        -- Bolt of Runecloth
	[2318] = { "Leatherworking", 1, { { 2934, 3 } }, 1 },     -- Light Leather <- Ruined Leather Scraps
	[2319] = { "Leatherworking", 1, { { 2318, 4 } }, 100 },     -- Medium Leather <- Light Leather
	[4234] = { "Leatherworking", 1, { { 2319, 5 } }, 150 },     -- Heavy Leather <- Medium Leather
	[4231] = { "Leatherworking", 1, { { 783, 1 }, { 4289, 1 } }, 35 },  -- Cured Light Hide
	[4233] = { "Leatherworking", 1, { { 4232, 1 }, { 4289, 1 } }, 100 }, -- Cured Medium Hide
	[4236] = { "Leatherworking", 1, { { 4235, 1 }, { 4289, 1 } }, 150 }, -- Cured Heavy Hide
	[8172] = { "Leatherworking", 1, { { 8169, 1 }, { 8150, 1 } }, 200 }, -- Cured Thick Hide
}

-- need[id].uses gain the raw mats behind each needed material you don't have enough of, carrying the
-- same character, profession, step and "now" flag (so withdraw, keep and sell all follow the chain).
function ns.ExpandChains(need, stock, ctx, protectUnknown)
	stock = stock or ns.Owned
	ctx = ctx or ns.ProductionContext()
	if protectUnknown == nil then protectUnknown = true end
	local free, roots, deferred, unknownSurplus = {}, {}, {}, {}
	local function owned(id)
		if free[id] == nil then free[id] = stock(id) or 0 end
		return free[id]
	end
	local function copy(u)
		local v = {} for k, x in pairs(u) do v[k] = x end return v
	end
	for id, n in pairs(need) do
		for _, u in ipairs(n.uses) do roots[#roots + 1] = { id=id, use=u } end
	end
	local function priority(u) return u.blocked and 4 or (u.now and 1 or (u.soon and 2 or 3)) end
	table.sort(roots, function(a, b)
		local x, y = a.use, b.use
		if priority(x) ~= priority(y) then return priority(x) < priority(y) end
		if x.key ~= y.key then
			if x.key == ns.charKey then return true end
			if y.key == ns.charKey then return false end
			return x.key < y.key
		end
		if (x.step.from or 0) ~= (y.step.from or 0) then return (x.step.from or 0) < (y.step.from or 0) end
		if x.prof ~= y.prof then return x.prof < y.prof end
		return a.id < b.id
	end)
	local visit
	local function ingredients(id, missing, u, pr, depth, path)
		local crafts = math.ceil(missing / pr.made)
		-- Surplus output from a batch can satisfy the next use without crafting twice.
		local extra = crafts * pr.made - missing
		free[id] = owned(id) + extra
		if not pr.ready or u.blocked then unknownSurplus[id] = (unknownSurplus[id] or 0) + extra end
		for _, m in ipairs(pr.mats) do
			if m[1] ~= id and m[2] > 0 then
				local v = copy(u)
				v.amount, v.via = crafts * m[2], id
				v.key, v.name, v.prof = pr.key, ns.db.chars[pr.key].name, pr.prof
				for p, skill in pairs(ns.db.chars[pr.key].profs or {}) do if (ns.CanonicalProf(p) or p) == pr.prof then v.skill = skill.skill break end end
				if pr.key ~= u.key or not pr.ready or u.blocked then v.now, v.soon = false, false end
				v.blocked = u.blocked or not pr.ready
				v.reason = u.reason or pr.reason
				local n = need[m[1]] or { total=0, uses={} }
				n.total = n.total + v.amount n.uses[#n.uses + 1] = v need[m[1]] = n
				visit(m[1], v, depth + 1, path)
			end
		end
	end
	visit = function(id, u, depth, path)
		local take = math.min(owned(id), u.amount)
		free[id] = owned(id) - take
		local missing = u.amount - take
		if missing <= 0 or depth >= 4 or path[id] then return end
		local pr = ns.ProducerFor(id, u.key, ctx, protectUnknown)
		if not pr then return end
		path[id] = true
		if not pr.ready and not u.blocked then
			-- Unverified forecasts may not spend stock ahead of any ready/current work.
			local trail = {} for k,v in pairs(path) do trail[k]=v end
			deferred[#deferred + 1] = {id=id, missing=missing, use=u, pr=pr, depth=depth, path=trail}
		else ingredients(id, missing, u, pr, depth, path) end
		path[id] = nil
	end
	for _, r in ipairs(roots) do visit(r.id, r.use, 0, {}) end
	for _, r in ipairs(deferred) do ingredients(r.id, r.missing, r.use, r.pr, r.depth, r.path) end
	-- A possible-but-unverified batch cannot lend phantom output to another
	-- profession's ready work. Known batch leftovers can be reused across groups.
	for id, extra in pairs(unknownSurplus) do free[id] = math.max((free[id] or 0) - extra, 0) end
	return free
end

-- Material ids: everything in a guide, in a scanned recipe, or a Trade Goods item anyone owns
local function IsMaterial(id, recipeMats)
	local classID = select(6, ns.GetItemInfoInstant(id))
	if classID==nil then return false end -- unknown type is not permission to bank/sell
	if classID==2 or classID==4 then return recipeMats[id] or (ns.REAGENTS and ns.REAGENTS[id]) or false end
	if ns.ITEM_NAMES[id] or recipeMats[id] or (ns.REAGENTS and ns.REAGENTS[id]) then return true end
	return classID == 7 -- Tradeskill / Trade Goods
end

-- recipeUses[id] = { {key, name, prof, recipeID, rec, qty} }
local function BuildRecipeUses()
	local uses = {}
	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		for prof, r in pairs(c.recipes or {}) do
			for rid, rec in pairs(r.list or {}) do
				for _, m in ipairs(rec.mats or {}) do
					uses[m[1]] = uses[m[1]] or {}
					table.insert(uses[m[1]], { key = key, name = c.name, prof = prof, rid = rid, rec = rec, qty = m[2], ready = ns.RecipeReady(key, prof, rid, rec, r) })
				end
			end
		end
	end
	return uses
end

-- Reagents NPC vendors sell: no point selling them on the AH
ns.VENDOR_REAGENTS = {
	[3371] = true, [3372] = true, [8925] = true, [18256] = true, -- vials
	[2320] = true, [2321] = true, [4291] = true, [8343] = true, [14341] = true, -- thread
	[2880] = true, [3466] = true, [4289] = true, [2324] = true, [2678] = true, [2692] = true, [3713] = true, -- flux, salt, bleach, spices
	[2604] = true, [2605] = true, [4340] = true, [4341] = true, [4342] = true, [6260] = true, [6261] = true, [2325] = true, [10290] = true, -- dyes
	[4470] = true, [4399] = true, [4400] = true, [6217] = true, [247786] = true, [159] = true, [6530] = true, [7005] = true, [2901] = true, [5956] = true,
	-- sold by many vendors in Forever (QuestieDB Forever), audit 2026-12-07
	[3857] = true, [10648] = true, [10647] = true, [18567] = true, [4389] = true,           -- coal, parchment, ink, elemental flux, gyrochronatom
	[2723] = true, [2594] = true, [2596] = true, [2686] = true, [2894] = true,              -- drinks for first aid / cooking
	[1179] = true, [1205] = true, [1645] = true, [1708] = true, [8766] = true, [4536] = true, -- milk, juices, nectar, dew, apple
	[10284] = true, [11291] = true, [17034] = true, [17035] = true, [272941] = true,        -- flour, star wood, seeds, thick logs
	[4605] = true, [17194] = true, [17196] = true,                                           -- red-speckled mushroom, holiday spices / spirits
}

ns.VENDOR_STACKS_KEPT = 2   -- stacks of each vendor reagent your professions use kept on hand

-- Which of your characters really uses each vendor reagent (Bob 2026-12-29): one whose leveling guide
-- asks for it or who has learned a recipe with it. A recipe nobody learned is no reason to keep
-- something any vendor sells. uses[id] = { key, prof, what }, the current character first.
local function BuildVendorUse(need, recipeUses)
	local out = {}
	local function claim(id, key, prof, what)
		if not out[id] or (key == ns.charKey and out[id].key ~= key) then
			out[id] = { key = key, prof = ns.CanonicalProf and ns.CanonicalProf(prof) or prof, what = what }
		end
	end
	for id in pairs(ns.VENDOR_REAGENTS) do
		for _, u in ipairs(need[id] and need[id].uses or {}) do claim(id, u.key, u.prof, "leveling") end
		for _, u in ipairs(recipeUses[id] or {}) do
			if not u.rec.unlearned then claim(id, u.key, u.prof, u.rec.name) end
		end
		if ns.FISHING_LURES[id] then
			for _, key in ipairs(ns.Chars()) do if ns.KeepLure(id, key) then claim(id, key, "Fishing", "fishing") end end
		end
	end
	-- a profession whose window CowCraft never saw: any recipe within the character's skill may be learned
	for _, key in ipairs(ns.Chars()) do
		local c, seen = ns.db.chars[key], {}
		for p in pairs(c.recipes or {}) do seen[ns.CanonicalProf(p) or p] = true end
		for p, pr in pairs(c.profs or {}) do
			local cp = ns.CanonicalProf(p) or p
			if not seen[cp] then
				for rid, r in pairs(ns.ALL_RECIPES or {}) do
					local src = ns.RSRC and ns.RSRC[rid]
					if r[1] == cp and (not src or (src[1] or 0) <= (pr.skill or 0)) then
						for _, m in ipairs(r[4] or {}) do
							if ns.VENDOR_REAGENTS[m[1]] then claim(m[1], key, cp, "a recipe you may know (open " .. p .. " once)") end
						end
					end
				end
			end
		end
	end
	return out
end
-- how many of a vendor reagent stay on hand on top of what leveling needs: none when nobody uses it
local function VendorKeep(id, use)
	if not use[id] then return 0 end
	local stack = select(8, ns.GetItemInfo(id))
	return ns.VENDOR_STACKS_KEPT * ((type(stack) == "number" and stack > 1) and stack or 20)
end
-- how many of a vendor reagent your account can sell
function ns.VendorSpare(id)
	local a = ns.Analyze()
	local n = a.need[id]
	return math.max(0, (ns.Owned(id) or 0) - (n and n.total or 0) - VendorKeep(id, a.vendorUse))
end

-- Which unlearned recipes are worth keeping mats for (a "Hold for a recipe"), Bob 2026-12-28.
-- /cc holdfor soon (default):
--   * recipes you'd train on the way: still a skill-up for the character (not grey) and at most
--     HOLD_REACH skill points ahead. A recipe that gives no skill any more is forgotten.
--   * money recipes (ns.MoneyRecipe), skill-up or not: kept, and the Sell tab says to get them first.
-- "all": every unlearned recipe (before 1.0.86); "none": never.
-- Other mats are crafted, mailed or sold. Learned recipes that only need a fresh scan still hold.
ns.HOLD_REACH = 50
ns.MONEY_PROFIT = 5000   -- copper per craft, over what the mats would sell for
function ns.HoldMode()
	local m = ns.db.settings.holdFor
	return (m == "all" or m == "none") and m or "soon"
end
local function UseSkill(u)
	local c = ns.db.chars[u.key]
	for p, pr in pairs(c and c.profs or {}) do
		if (ns.CanonicalProf(p) or p) == (ns.CanonicalProf(u.prof) or u.prof) then return pr.skill or 0 end
	end
	return 0
end
-- An unlearned recipe worth going after for gold: at least 50 silver profit per craft over selling the
-- mats, a price that isn't one seller's dream, proof that the product sells, a known place to get the
-- recipe within reach of the character's skill, and a recipe price that 20 crafts earn back.
-- Returns the profit per craft, or nil.
function ns.MoneyRecipe(u)
	local rec = u.rec
	local src = ns.RSRC and ns.RSRC[u.rid]
	if not rec.unlearned or not src or not src[1] or (src[2] or "") == "" or src[1] > UseSkill(u) + ns.HOLD_REACH then return nil end
	local cost, made = ns.RecipeMatCost(rec.mats), rec.made or 1
	local value = ns.NetSale(rec.out, ns.Price(rec.out))
	if not cost or not value then return nil end
	local profit = value * made - cost
	if profit < ns.MONEY_PROFIT or not ns.GoodProfit(profit, cost) or ns.PriceRisk(rec.out, cost / made) then return nil end
	local d = ns.Demand(rec.out)
	if not d or d.slow or d.meh or not ((d.perDay or 0) >= 1 or (d.rate or 0) > 0 or (d.mine or 0) > 0) then return nil end
	local price = src[3] and src[3] > 0 and ns.Price(src[3])
	if price and price > profit * 20 then return nil end
	return profit
end
function ns.WorthHolding(u)
	local mode, rec = ns.HoldMode(), u.rec
	if mode == "all" or not rec.unlearned then return true end
	if mode == "none" then return false end
	local cost = ns.RecipeMatCost(rec.mats)
	-- a price nobody pays is no reason to keep a stack
	if ns.PriceRisk(rec.out, cost and cost / (rec.made or 1)) then return false end
	local skill = UseSkill(u)
	if skill >= 300 or rec.diff == 3 then return false end   -- 3 = grey: no skill-ups left
	local src = ns.RSRC and ns.RSRC[u.rid]
	return src ~= nil and (src[1] or 0) > 0 and src[1] <= skill + ns.HOLD_REACH
end

-- ---------------------------------------------------------------------------
-- Big gold crafts (Bob 2026-12-29): the mats of a profession's money makers are never sold, posted or
-- given to friends' leveling while one of your characters has that profession. They stay with that
-- character, or Mail mats sends them there. Item and spell facts checked on Wowhead Forever 2026-12-29.
-- ---------------------------------------------------------------------------
-- The crafts with a cooldown of days, whatever today's prices or the character's skill say:
-- { profession, product, { mats }, spell }
ns.SIGNATURE_CRAFTS = {
	{ "Alchemy", 12360, { 12359, 12363 }, 17187 },          -- Arcanite Bar: Thorium Bar, Arcane Crystal
	{ "Alchemy", 251290, { 251291, 248819 }, 1317279 },     -- Legionite Bar: Heavy Thorium Bar, Fel Crystal
	{ "Leatherworking", 15409, { 8150 }, 19566 },           -- Refined Deeprock Salt: a Salt Shaker, no recipe
	{ "Tailoring", 14342, { 14256 }, 18560 },               -- Mooncloth: Felcloth
}
-- Consumables and tools that sell steadily across the region (TSM, 2026-12-29: 50s+ per craft, 10+ sold
-- a day). Once learned their mats are kept without proof of sales, unless known prices say it loses money.
ns.STEADY_CRAFTS = {
	[17559] = true, [17561] = true, [17563] = true, [17566] = true,   -- essence transmutes (23 h cooldown)
	[1293559] = true, [1293560] = true,                               -- Flasks of Natural Accuracy / Aggression
	[22757] = true,                                                   -- Elemental Sharpening Stone
	[22704] = true, [1293850] = true,                                 -- Field Repair Bot 74A, Swiftstrike Shot
	[1306532] = true, [1254966] = true,                               -- Wild Leather / Mystic Rugged Armor Kit
	[27724] = true,                                                   -- Cenarion Herb Bag
	[1250154] = true,                                                 -- Twice-Spiced Raptor Slice
}
ns.SALT_SHAKER = 15846

-- a learned recipe that earns real money: 50 silver or more per craft, at a price that isn't one
-- seller's dream, for a product that sells steadily. How many you still have to sell doesn't matter.
-- Without the steady sales a maxed smith would never sell an Iron Bar again (some plan always pays).
local function BigGold(rid, rec)
	if not rec.out or IsBoP(rec.out) then return false end
	local made = rec.made and rec.made > 0 and rec.made or 1
	local cost, value = ns.RecipeMatCost(rec.mats), ns.NetSale(rec.out, ns.Price(rec.out))
	local profit = cost and value and value * made - cost
	if ns.STEADY_CRAFTS[rid] then return not profit or profit > 0 end
	if not profit or profit < ns.MONEY_PROFIT or not ns.GoodProfit(profit, cost) then return false end
	local d = ns.Demand(rec.out)
	if not d or d.slow or ns.PriceRisk(rec.out, cost / made) then return false end
	-- really sells: often in the region, regularly on your realm between your scans, or for you
	return ((d.perDay or 0) >= (d.local_ and 2 or 10) and (d.rate or 1) >= 0.3) or (d.mine or 0) >= 0.5
end

-- mats[id] = who keeps it: { {key, prof, skill, out, ready, sig, via}, ... }, best user first
local function BuildGoldMats()
	local mats, products = {}, {}
	local s = ns.db.settings
	if s.goldMats == false then return mats end
	local function add(id, key, prof, out, ready, sig, via)
		if ns.VENDOR_REAGENTS[id] or (s.goldMatOff and s.goldMatOff[id]) then return end
		mats[id] = mats[id] or {}
		table.insert(mats[id], { key = key, prof = prof, skill = UseSkill({ key = key, prof = prof }), out = out, ready = ready, sig = sig, via = via })
	end
	local ctx
	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		local has, known = {}, {}
		for p in pairs(c.profs or {}) do has[ns.CanonicalProf(p) or p] = true end
		for p, r in pairs(c.recipes or {}) do
			local prof = ns.CanonicalProf(p) or p
			for rid, rec in pairs(r.list or {}) do
				if rec.mats and #rec.mats > 0 and ns.RecipeReady(key, p, rid, rec, r) then
					known[rid] = true
					if BigGold(rid, rec) then
						products[rec.out] = true
						for _, m in ipairs(rec.mats) do add(m[1], key, prof, rec.out, true) end
					end
				end
			end
		end
		for _, g in ipairs(ns.SIGNATURE_CRAFTS) do
			if has[g[1]] then
				local ready = known[g[4]] or (g[2] == 15409 and UseSkill({ key = key, prof = g[1] }) >= 250)
				products[g[2]] = true
				for _, id in ipairs(g[3]) do
					add(id, key, g[1], g[2], ready, true)
					-- what one of yours makes that mat from (Thorium Ore for a miner) is kept as well
					ctx = ctx or ns.ProductionContext()
					local pr = ns.ProducerFor(id, key, ctx, false)
					for _, m in ipairs(pr and pr.mats or {}) do add(m[1], pr.key, pr.prof, g[2], true, true, id) end
				end
			end
		end
	end
	-- what a money craft makes is there to be sold, even when another one uses it (Arcanite Bars)
	for id in pairs(products) do mats[id] = nil end
	for _, list in pairs(mats) do
		table.sort(list, function(a, b)
			if (a.sig or false) ~= (b.sig or false) then return a.sig == true end
			if (a.ready or false) ~= (b.ready or false) then return a.ready == true end
			if a.skill ~= b.skill then return a.skill > b.skill end
			if a.key ~= b.key then return a.key < b.key end
			return a.out < b.out
		end)
	end
	return mats
end
-- who keeps this mat for a big gold craft (list, best user first), or nil when it may be sold
function ns.GoldMats() return ns.Analyze().goldMats or {} end
function ns.GoldMat(id) return ns.GoldMats()[id] end
-- "kept for Arcanite Bar, a big gold craft (Pinky, Alchemy)"
function ns.GoldMatWhy(id)
	local list = ns.GoldMat(id)
	if not list then return nil end
	local u = list[1]
	for _, x in ipairs(list) do if x.key == ns.charKey then u = x break end end
	return ("kept for %s%s, a big gold craft (%s, %s): never sold"):format(ns.ItemName(u.out), u.via and (" (makes " .. ns.ItemName(u.via) .. ")") or "",
		ns.db.chars[u.key].name or "?", u.prof)
end

-- Best way to turn surplus of `id` into gold. Returns an advice table.
-- ctx (second pass) = { spare = {id -> spare count}, value = {id -> what one is worth to you} }:
-- the other mats of a recipe then cost what they're worth to you (or more if they're held for
-- something better), and you can only craft as many as your spare other mats allow.
local function SellAdvice(id, count, recipeUses, ctx, goldMats)
	local gross = ns.Price(id)
	local raw = gross and ns.NetSale(id, gross)   -- after the AH cut and deposit risk
	local vendor = ns.VendorPrice(id)
	local best, future, slowBest, later
	for _, u in ipairs(recipeUses[id] or {}) do
		local rec = u.rec
		if rec.out and not IsBoP(rec.out) then
			local outValue = ns.NetSale(rec.out, ns.Price(rec.out))
			if outValue then
				local cost, unknown = 0, false
				local maxCrafts = math.floor(count / u.qty)
				local others = {}
				for _, m in ipairs(rec.mats) do
					if m[1] ~= id then
						local p
						if ns.VENDOR_REAGENTS[m[1]] then
							p = ns.VendorBuyPrice(m[1]) or ns.Price(m[1])
						else
							p = ctx and ctx.value[m[1]] or ns.OpportunityValue(m[1])
							if not p or p<=0 then p=ns.Price(m[1]) or ns.VendorBuyPrice(m[1]) end
							if ctx then
								-- held for a better recipe you haven't learned yet: don't use it up here
								local spare = ctx.held[m[1]] and 0 or (ctx.spare[m[1]] or 0)
								maxCrafts = math.min(maxCrafts, math.floor(spare / m[2]))
								table.insert(others, m)
							end
						end
						if p then cost = cost + p * m[2] else unknown = true end
					end
				end
				-- does the product actually sell? skip slow sellers, and don't make more than a few days of sales
				local d = ns.Demand(rec.out)
				local made = rec.made or 1
				if not unknown and d and not (not u.ready) and d.cap then
					maxCrafts = math.min(maxCrafts, math.max(math.floor(d.cap / made), 0))
				end
				if not unknown and d and (d.slow or (d.cap and d.cap <= 0 and not (not u.ready))) then
					local perUnit = (outValue * made - cost) / u.qty
					if perUnit > 0 and (not slowBest or perUnit > slowBest.perUnit) then slowBest = { perUnit = perUnit, use = u, demand = d } end
				elseif not unknown then
					local perUnit = (outValue * made - cost) / u.qty
					if (not u.ready) then
						local money = ns.HoldMode() ~= "none" and ns.MoneyRecipe(u) or nil
						if money or ns.WorthHolding(u) then
							if not future or perUnit > future.perUnit then future = { perUnit = perUnit, use = u, money = money } end
						elseif (not later or perUnit > later.perUnit) and not ns.PriceRisk(rec.out, ns.RecipeMatCost(rec.mats)) then
							later = { perUnit = perUnit, use = u }
						end
					elseif maxCrafts > 0 and (not best or perUnit > best.perUnit) then
						best = { perUnit = perUnit, use = u, crafts = maxCrafts, others = others, demand = d }
					end
				end
			end
		end
	end
	local a = { id = id, count = count, raw = gross, net = raw, vendor = vendor, demand = ns.Demand(id) }
	-- a craft that would pay more but whose product doesn't sell (or you already have plenty of)
	local disposal=math.max(raw or 0,vendor or 0)
	if slowBest and slowBest.perUnit > (best and best.perUnit or 0) and slowBest.perUnit > disposal * 1.15 then a.slowCraft = slowBest end
	if ns.VENDOR_REAGENTS[id] then
		-- never posted or held for a recipe: any vendor sells it again
		a.kind = (vendor or 0) > 0 and "vendor" or "keep"
		a.value = (vendor or 0) * count
		return a
	elseif best and best.crafts > 0 and best.perUnit > disposal * 1.15 and best.perUnit > 0 then
		a.kind = "craft"
		a.craft = best
		local used = best.crafts * best.use.qty
		a.value = best.perUnit * used + disposal * math.max(count - used, 0)
	elseif raw and (not vendor or raw > vendor * 1.1) then
		a.kind = "ah"
		a.value = raw * count
	elseif vendor then
		a.kind = raw and "vendor" or "vendor_or_ah"
		a.value = vendor * count
	else
		a.kind = "noprice"
		a.value = 0
	end
	-- a recipe you haven't learned yet would make this worth clearly more: say hold it, not sell it
	local floor = (a.kind == "craft") and a.craft.perUnit or disposal
	if a.kind ~= "keep" and future and future.perUnit > 0 and future.perUnit > floor * 1.15 then
		a.future = future
		a.sellKind = a.kind
		a.kind = "hold"
	elseif a.kind ~= "keep" and later and later.perUnit > 0 and later.perUnit > floor * 1.15 then
		a.learn = later   -- only a tip on the Sell tab: nothing waits for it
	end
	-- a mat of a big gold craft: may be crafted, never sold
	if goldMats and goldMats[id] and a.kind ~= "keep" and a.kind ~= "craft" and a.kind ~= "hold" then
		a.sellKind, a.kind = a.kind, "goldmat"
	end
	return a
end

-- professions of the logged-in character, or nil when the filter is off / not known yet
function ns.MyProfs()
	if ns.db.settings.filter == false then return nil end
	local c = ns.db.chars[ns.charKey]
	if not c or not c.profs or not next(c.profs) then return nil end
	local my = {}
	for prof in pairs(c.profs) do my[ns.CanonicalProf and ns.CanonicalProf(prof) or prof] = true end
	return my
end

function ns.IsRelevant(id)
	local a = ns.Analyze()
	return a.relevant(id)
end

-- Main analysis, cached until something changes
function ns.Analyze()
	if ns.cache then return ns.cache end
	ns.ClearPrices()
	local need = ns.BuildStockDemand()
	local recipeUses = BuildRecipeUses()
	local goldMats = BuildGoldMats()
	local vendorUse = BuildVendorUse(need, recipeUses)

	-- filter: only this character's professions (you mail other mats to the right alts)
	local my = ns.MyProfs()
	local itemProfs = {}
	local function addProf(id, prof)
		itemProfs[id] = itemProfs[id] or {}
		itemProfs[id][prof] = true
	end
	if my then
		-- both routes: a mat on either one belongs to that profession
		local function addGuide(prof, g)
			for _, st in ipairs(g.steps) do
				for _, m in ipairs(st.mats or {}) do addProf(m[1], prof) end
			end
		end
		for prof, g in pairs(ns.CRAFT_GUIDES) do addGuide(prof, g) end
		for prof, e in pairs(ns.EASIEST_GUIDES or {}) do
			addGuide(prof, e.Alliance)
			if e.Horde ~= e.Alliance then addGuide(prof, e.Horde) end
		end
		for id, list in pairs(recipeUses) do
			for _, u in ipairs(list) do
				addProf(id, u.prof)
			end
		end
		for id, n in pairs(need) do
			for _, u in ipairs(n.uses) do
				addProf(id, u.prof)
			end
		end
		for id, list in pairs(goldMats) do
			for _, u in ipairs(list) do addProf(id, u.prof) end
		end
	end
	-- an item counts if one of my professions uses it; then only count it on alts that share that profession
	local function Relevant(id)
		if not my then return true end
		for prof in pairs(itemProfs[id] or {}) do if my[prof] then return true end end
		return false
	end
	local function OwnedFiltered(id)
		-- Filtering is presentation only. Every character's stock and needs keep
		-- their place in the account allocation, even on a different profession.
		return ns.Owned(id)
	end

	local recipeMats = {}
	for id in pairs(recipeUses) do recipeMats[id] = true end

	-- pass 1: how many of each material are spare, and what one is worth to you on its own
	local items, ctx = {}, { spare = {}, value = {}, held = {} }
	local useful, surplus = {}, {}
	for id in pairs(ns.AllOwnedIDs()) do
		if IsMaterial(id, recipeMats) and Relevant(id) then
			local have, where = OwnedFiltered(id)
			local n = need[id]
			-- items you put on hold (for crafts he plans to learn) never go to the sell list
			local hold = ns.db.settings.hold and ns.db.settings.hold[id]
			local keep = hold and (hold == 0 and math.huge or hold) or 0
			keep = math.max(keep, ns.ToolKeep(id) or 0)
			-- vendor-bought reagents your professions use (vials, thread, dyes, flux, ...): a couple of
			-- stacks stay on hand for crafting; only the rest is spare (Bob 2026-12-08). One nobody uses is
			-- all spare (Bob 2026-12-29)
			if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] then
				keep = math.max(keep, VendorKeep(id, vendorUse))
			end
			if ns.KeepDrink(id) then keep = math.huge end
			if n then table.insert(useful, { id = id, have = have, where = where, need = n }) end
			local extra = have - (n and n.total or 0) - keep
			if extra > 0 then
				ctx.spare[id] = extra
				local first = SellAdvice(id, extra, recipeUses)
				local v = math.max(first.net or 0,first.vendor or 0)
				if first.kind == "hold" then v = math.max(v or 0, first.future.perUnit) ctx.held[id] = true end
				ctx.value[id] = v
				table.insert(items, { id = id, extra = extra, where = where, partial = (n ~= nil) or keep > 0 })
			end
		end
	end
	-- pass 2: advice, with each recipe's other mats costed and limited by what you can spare
	for _, it in ipairs(items) do
		local adv = SellAdvice(it.id, it.extra, recipeUses, ctx, goldMats)
		adv.where, adv.partial = it.where, it.partial
		table.insert(surplus, adv)
	end
	table.sort(useful, function(a, b) return ns.ItemName(a.id) < ns.ItemName(b.id) end)
	table.sort(surplus, function(a, b)
		if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
		return ns.ItemName(a.id) < ns.ItemName(b.id)
	end)
	ns.cache = { need = need, useful = useful, surplus = surplus, recipeUses = recipeUses, recipeMats = recipeMats, relevant = Relevant, goldMats = goldMats, vendorUse = vendorUse }
	return ns.cache
end

-- Recipes this character knows that still give skill and that can be made from what's owned
function ns.LiveRecipes(key, prof)
	local c = ns.db.chars[key]
	local r = c and c.recipes and c.recipes[prof]
	if not r then return nil end
	local list = {}
	for rid, rec in pairs(r.list) do
		if ns.RecipeReady(key, prof, rid, rec, r) and rec.diff and rec.diff <= 1 and rec.mats and #rec.mats > 0 then
			local can = math.huge
			for _, m in ipairs(rec.mats) do
				local have = ns.Owned(m[1])
				can = math.min(can, math.floor(have / m[2]))
			end
			-- real cost of a skill-up: mats minus what the product brings back (AH or vendor)
			local net = ns.RecipeMatCost(rec.mats)
			if net and rec.out then
				net = net - math.max(ns.NetSale(rec.out, ns.Price(rec.out)) or 0, ns.VendorPrice(rec.out) or 0) * (rec.made or 1)
			end
			table.insert(list, { rid = rid, rec = rec, can = can, net = net })
		end
	end
	table.sort(list, function(a, b)
		if (a.can > 0) ~= (b.can > 0) then return a.can > 0 end
		if a.rec.diff ~= b.rec.diff then return a.rec.diff < b.rec.diff end
		-- same difficulty: cheapest skill-up first, unknown prices last (same rule as the crafting panel)
		if (a.net ~= nil) ~= (b.net ~= nil) then return a.net ~= nil end
		if a.net and a.net ~= b.net then return a.net < b.net end
		return a.can > b.can
	end)
	return list, r.at, r.when
end

-- true / false if this character's recipes were read, nil if we don't know yet
function ns.KnowsRecipe(key, prof, step)
	local c = ns.db.chars[key]
	local r = c and c.recipes and c.recipes[prof]
	if step.learn == "Known" then return true end
	if not r then return nil end
	if step.spell and r.list[step.spell] then return not r.list[step.spell].unlearned end
	for _, rec in pairs(r.list) do
		if rec.name == step.name and not rec.unlearned then return true end
	end
	return false
end

function ns.IsMaterialItem(id)
	local a = ns.Analyze()
	return IsMaterial(id, a.recipeMats)
end

-- ---------------------------------------------------------------------------
-- Map pins: coordinates in the guide are links; clicking one puts the game's map pin there
-- (tracked on screen), and a TomTom arrow too when TomTom is installed.
-- ---------------------------------------------------------------------------

local zoneMaps
-- the map for a zone as the data writes it: "Goldshire, Elwynn Forest", "Tanaris (Gadgetzan)",
-- "Stormwind" (the map is "Stormwind City")
function ns.ZoneMapID(zone)
	if not (zone and C_Map and C_Map.GetMapChildrenInfo) then return nil end
	if not zoneMaps then
		zoneMaps = {}
		for _, root in ipairs({ 946, 947 }) do
			for _, m in ipairs(C_Map.GetMapChildrenInfo(root, nil, true) or {}) do
				local n = m.name and m.name:lower()
				-- zones and cities over continents and dungeons when names clash
				if n and (not zoneMaps[n] or m.mapType == 3) then zoneMaps[n] = m.mapID end
			end
		end
	end
	local z = zone:gsub("%b()", ""):match("([^,]+)%s*$")
	z = z and z:match("^%s*(.-)%s*$"):lower()
	if not z or z == "" then return nil end
	if zoneMaps[z] then return zoneMaps[z] end
	for n, id in pairs(zoneMaps) do
		if n:sub(1, #z + 1) == z .. " " then return id end   -- "stormwind" -> "stormwind city"
	end
end

local pins, pinKeys = {}, {}
-- "(x, y)" as a clickable link that pins name's spot in zone (map: the game's map id, when known)
function ns.PinLink(name, zone, x, y, map)
	if not (x and y) or x < 0 or y < 0 then return "" end   -- -1 = inside a dungeon
	local key = (name or "") .. "|" .. (zone or "") .. "|" .. x .. "|" .. y
	local n = pinKeys[key]
	if not n then
		table.insert(pins, { name = name, zone = zone, x = x, y = y, map = map })
		n = #pins
		pinKeys[key] = n
	end
	return ("|cff66bbff|Hcowcraft:pin:%d|h(%s, %s)|h|r"):format(n, x, y)
end

function ns.PinInfo(n) return pins[tonumber(n)] end

function ns.SetPin(n)
	local p = pins[tonumber(n)]
	if not p then return end
	local map = p.map or ns.ZoneMapID(p.zone)
	local where = (p.name and (p.name .. ", ") or "") .. (p.zone or "?") .. " (" .. p.x .. ", " .. p.y .. ")"
	if not map then return ns.say("couldn't find " .. (p.zone or "that zone") .. " on the map. It's at " .. where .. ".") end
	local done = false
	if TomTom and TomTom.AddWaypoint then
		pcall(TomTom.AddWaypoint, TomTom, map, p.x / 100, p.y / 100, { title = p.name or "CowCraft", from = "CowCraft" })
		done = true
	end
	if C_Map and C_Map.SetUserWaypoint and UiMapPoint and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(map)) then
		local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(map, p.x / 100, p.y / 100))
		if ok then
			if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
			done = true
		end
	end
	if done then ns.say("map pin set: " .. where .. ". Open your map (M) to see it.")
	else ns.say("couldn't set a map pin there. It's at " .. where .. ".") end
end

-- Sort places nearest-first from where you're standing. pos(item) returns map id (or zone name), x, y
-- (0-100). Other continents come after this one, places with no known spot last; ties keep their order.
-- Away from any map (instances, loading) the order is left alone.
local function WorldPos(map, x, y)
	if not (map and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
	local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
	if ok and cont and pos then return cont, pos.x, pos.y end
end
local lastPos   -- where you last were outdoors: used inside instances, where there's no position
function ns.PlayerWorldPos()
	if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
		local map = C_Map.GetBestMapForUnit("player")
		local p = map and C_Map.GetPlayerMapPosition(map, "player")
		if p then
			local c, x, y = WorldPos(map, (p.x or p:GetXY()) * 100, (p.y or select(2, p:GetXY())) * 100)
			if c then lastPos = { c, x, y } end
		end
	end
	if lastPos then return lastPos[1], lastPos[2], lastPos[3] end
end
function ns.SortNearest(items, pos)
	local pc, px, py = ns.PlayerWorldPos()
	if not pc then return items end
	local d = {}
	for i, it in ipairs(items) do
		local map, x, y = pos(it)
		if type(map) == "string" then map = ns.ZoneMapID(map) end
		local c, wx, wy = WorldPos(map, x, y)
		if not c then d[it] = 3e9 + i
		elseif c ~= pc then d[it] = 2e9 + i
		else d[it] = math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2) end
	end
	table.sort(items, function(a, b) return d[a] < d[b] end)
	return items
end

-- a trainer's zone: from the data, or the game's name for its map (Forever-only zones)
function ns.TrainerZone(t)
	if t.zone then return t.zone end
	local info = t.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(t.map)
	return info and info.name or "?"
end

-- Exact recipe relations and rank training are separate. Rank caps never prove
-- that an NPC teaches an individual recipe, nor that the character learned it.
function ns.TrainerDataSupported()
    local toc=GetBuildInfo and select(4,GetBuildInfo())
    return type(toc)~="number" or (toc>=16000 and toc<20000)
end
function ns.TrainersFor(prof, skill, faction, minCap, recipeID)
    local all=ns.TRAINERS and ns.TRAINERS[prof]
    if not ns.TrainerDataSupported() then return {} end
    if not all then return nil end
    local allowed=recipeID and ns.TRAINER_TEACHES and ns.TRAINER_TEACHES[prof] and ns.TRAINER_TEACHES[prof][recipeID]
    local ids={};for _,id in ipairs(allowed or {}) do ids[id]=true end
    local fac=faction=="Alliance" and "A" or (faction=="Horde" and "H" or nil)
    local out={}
    for _,t in ipairs(all) do
        local teaches=recipeID and ids[t.id] or (not recipeID and minCap and t.ranks and t.ranks[minCap])
        if teaches and (not fac or t.faction=="both" or t.faction==fac) then out[#out+1]=t end
    end
    table.sort(out,function(a,b) return a.name<b.name end)
    ns.SortNearest(out,function(t) return t.map or t.zone,t.x,t.y end)
    -- trainers behind a quest chain come last, however near they are
    local open,gated={},{}
    for _,t in ipairs(out) do table.insert(t.gate and gated or open,t) end
    for _,t in ipairs(gated) do open[#open+1]=t end
    return open,minCap
end
ns.TRAINER_RANK={[75]="Apprentice",[150]="Journeyman",[225]="Expert",[300]="Artisan"}
function ns.TrainerText(prof, skill, faction, minCap, max, recipeID)
    local list=ns.TrainersFor(prof,skill,faction,minCap,recipeID)
    if not ns.TrainerDataSupported() then return "a "..prof.." trainer (Forever teaching data is not verified for this client ruleset)" end
    -- A trainer's title is one rank above what it teaches, so name the rank taught.
    local level=recipeID and ns.TRAINER_LEVEL and ns.TRAINER_LEVEL[prof] and ns.TRAINER_LEVEL[prof][recipeID] or (not recipeID and minCap)
    local rank=ns.TRAINER_RANK[level or 0]
    local who=rank and ("a trainer who teaches "..rank.." "..prof) or ("a "..prof.." trainer")
    if not list or #list==0 then
        return who.." (not verified who that is for "..(faction or "your faction").."; ask a city guard)"
    end
    local parts={}
    -- Specialists (weaponsmiths, tribal leatherworkers, ...) teach some rank recipes
    -- too; name the ordinary rank trainers first when there are any.
    if recipeID and (max or 2)<=2 then
        local known={};for _,t in ipairs(list) do if t.cap>0 then known[#known+1]=t end end
        if #known>0 then list=known end
    end
    for i=1,math.min(max or 2,#list) do
        local t=list[i];local zone=ns.TrainerZone(t)
        local note=t.gate and " ["..t.gate.."]" or (recipeID and t.cap==0 and " [specialist, may need a specialization or quest]") or ""
        local side=(faction~="Alliance" and faction~="Horde") and (t.faction=="A" and " [Alliance]" or t.faction=="H" and " [Horde]" or " [both factions]") or ""
        parts[#parts+1]=t.name..side..note..", "..zone..(t.map and t.x and (" "..ns.PinLink(t.name,zone,t.x,t.y,t.map)) or "")
    end
    return table.concat(parts," or ")..(recipeID and rank and " ("..(#parts>1 and "they teach " or "teaches ")..rank.." "..prof..")" or "")
end

-- ---------------------------------------------------------------------------
-- Lockboxes (for rogues) and Waylaid Crates (Forever's Merchant's Favor turn-ins)
-- ---------------------------------------------------------------------------

-- Lockpicking skill each locked item needs (Classic values; Forever keeps Lockpicking 1-300, cap
-- 5 x level, learned at 16). Anything else that says "Requires Lockpicking (N)" is learned from its
-- tooltip into db.lockSkill.
ns.LOCKBOXES = {
	[4632] = 1, [4633] = 25, [4634] = 70, [4636] = 125, [4637] = 175, [4638] = 225,   -- Ornate Bronze .. Reinforced Steel Lockbox
	[5758] = 225, [5759] = 225, [5760] = 225,                                          -- Mithril, Thorium, Eternium Lockbox
	[6354] = 1, [6355] = 70, [13875] = 175, [13918] = 250,                             -- fished locked chests
	[16882] = 1, [16883] = 70, [16884] = 175, [16885] = 250,                           -- pickpocketed junkboxes
	[12033] = 275,                                                                     -- Thaurissan Family Jewels
}

local scanTip
local function TipLines(bag, slot)
	local lines = {}
	if C_TooltipInfo and C_TooltipInfo.GetBagItem then
		local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
		if ok and data and data.lines then
			for _, l in ipairs(data.lines) do table.insert(lines, l.leftText or "") end
			return lines
		end
	end
	if not CreateFrame then return lines end
	if not scanTip then
		scanTip = CreateFrame("GameTooltip", "CowCraftScanTip", nil, "GameTooltipTemplate")
	end
	scanTip:SetOwner(UIParent, "ANCHOR_NONE")
	scanTip:ClearLines()
	if not pcall(scanTip.SetBagItem, scanTip, bag, slot) then return lines end
	local n = scanTip:NumLines()
	if type(n) ~= "number" then return lines end
	for i = 1, n do
		local fs = _G["CowCraftScanTipTextLeft" .. i]
		table.insert(lines, fs and fs:GetText() or "")
	end
	return lines
end

-- Lockpicking needed to open an item, or nil if it isn't locked. bag/slot (optional) lets the
-- tooltip teach CowCraft a box it doesn't know yet.
function ns.LockboxSkill(id, bag, slot)
	if not id then return nil end
	if ns.LOCKBOXES[id] then return ns.LOCKBOXES[id] end
	ns.db.lockSkill = ns.db.lockSkill or {}
	local known = ns.db.lockSkill[id]
	if known ~= nil then return known or nil end
	if not bag then return nil end
	local locked, need = false, nil
	local lines = TipLines(bag, slot)
	if #lines == 0 then return nil end   -- tooltip not ready: ask again next time
	for _, t in ipairs(lines) do
		if t == (LOCKED or "Locked") then locked = true end
		local n = t:match("Lockpicking%s*%((%d+)%)")
		if n then need = tonumber(n) end
	end
	if need then ns.db.lockSkill[id] = need return need end
	-- remembered as "not a lockbox" only for items that aren't locked at all
	if not locked then ns.db.lockSkill[id] = false end
	return nil
end

-- a character's Lockpicking: the skill line when seen, else the cap (5 x level) for a rogue of 16+
function ns.CharLockpick(key)
	local c = key and ns.db.chars[key]
	if not c or c.class ~= "ROGUE" then return nil end
	local cap = (c.level or 0) >= 16 and (c.level or 0) * 5 or 0
	if c.lockpick then return c.lockpick end
	return cap > 0 and cap or nil
end

-- Waylaid Crates: each one is filled with ONE of its bundles (item, amount), then turned in for
-- Merchant's Favor (Dokimi at the Crossroads / Marcy Baker at Three Corners). Bundles from
-- outof.games (Dec 2026).
ns.CRATES = {
	[248682] = { "Apprentice Herbs", { { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } } },
	[248686] = { "Journeyman Herbs", { { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } } },
	[248690] = { "Earthly Expert Herbs", { { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } } },
	[248691] = { "Flowering Expert Herbs", { { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } } },
	[248695] = { "Earthly Artisan Herbs", { { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } } },
	[248696] = { "Flowering Artisan Herbs", { { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } } },
	[248683] = { "Apprentice Ore", { { 2770, 20 }, { 2771, 20 } } },
	[248687] = { "Journeyman Ore", { { 2775, 10 }, { 2772, 20 } } },
	[248692] = { "Expert Ore", { { 2776, 10 }, { 3858, 20 } } },
	[248697] = { "Artisan Ore", { { 7911, 10 }, { 10620, 20 }, { 11370, 20 } } },
	[248684] = { "Apprentice Textiles", { { 2318, 20 }, { 2589, 40 } } },   -- 40 Linen was bugged in the beta
	[248688] = { "Journeyman Textiles", { { 2319, 20 }, { 2592, 20 }, { 4306, 40 } } },
	[248693] = { "Expert Textiles", { { 4234, 20 }, { 4338, 40 } } },
	[248698] = { "Artisan Textiles", { { 4304, 20 }, { 8170, 20 }, { 14047, 40 } } },
	[248685] = { "Apprentice Curiosities", { { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } } },
	[248689] = { "Journeyman Curiosities", { { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } } },
	[248694] = { "Expert Curiosities", { { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } } },
	[248699] = { "Artisan Curiosities", { { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } } },
	[248702] = { "Apprentice Fabrics", { { 2996, 20 }, { 4231, 2 } } },
	[248705] = { "Journeyman Fabrics", { { 2997, 6 }, { 4305, 10 }, { 4233, 2 } } },
	[248708] = { "Expert Fabrics", { { 4339, 8 }, { 4236, 2 } } },
	[248711] = { "Artisan Fabrics", { { 14048, 8 }, { 8172, 2 } } },
	[248703] = { "Apprentice Ingots", { { 2840, 20 }, { 3576, 20 }, { 2841, 10 } } },
	[248706] = { "Journeyman Ingots", { { 2842, 10 }, { 3575, 20 } } },
	[248709] = { "Expert Ingots", { { 3860, 20 }, { 3859, 15 }, { 3577, 10 } } },
	[248712] = { "Artisan Ingots", { { 11371, 2 }, { 6037, 10 }, { 12359, 20 } } },
	[248704] = { "Apprentice Parts", { { 4359, 16 }, { 4361, 16 }, { 4363, 4 } } },
	[248707] = { "Journeyman Parts", { { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } } },
	[248710] = { "Expert Parts", { { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } } },
	[248713] = { "Artisan Parts", { { 15994, 5 }, { 18631, 5 }, { 16000, 2 } } },
}

-- gathered fill items: profession and the skill that gathers them (node / skinning / disenchanting
-- skill as in Classic; disenchanting = the Enchanting skill for the item level that gives it)
ns.GATHERED = {
	-- herbs
	[2447] = { "Herbalism", 1 }, [765] = { "Herbalism", 1 }, [2449] = { "Herbalism", 15 }, [785] = { "Herbalism", 50 },
	[2450] = { "Herbalism", 70 }, [3820] = { "Herbalism", 85 }, [2453] = { "Herbalism", 100 }, [3355] = { "Herbalism", 115 },
	[3369] = { "Herbalism", 120 }, [3356] = { "Herbalism", 125 }, [3357] = { "Herbalism", 150 }, [3818] = { "Herbalism", 160 },
	[3821] = { "Herbalism", 170 }, [3358] = { "Herbalism", 185 }, [3819] = { "Herbalism", 195 }, [4625] = { "Herbalism", 205 },
	[8831] = { "Herbalism", 210 }, [8836] = { "Herbalism", 220 }, [8838] = { "Herbalism", 230 }, [8839] = { "Herbalism", 235 },
	[8845] = { "Herbalism", 245 }, [8846] = { "Herbalism", 250 }, [13464] = { "Herbalism", 260 }, [13463] = { "Herbalism", 270 },
	[13465] = { "Herbalism", 280 }, [13466] = { "Herbalism", 285 }, [13467] = { "Herbalism", 290 },
	-- ore
	[2770] = { "Mining", 1 }, [2771] = { "Mining", 65 }, [2775] = { "Mining", 75 }, [2772] = { "Mining", 125 },
	[2776] = { "Mining", 155 }, [3858] = { "Mining", 175 }, [7911] = { "Mining", 230 }, [10620] = { "Mining", 245 },
	[11370] = { "Mining", 230 },
	-- leather
	[2318] = { "Skinning", 1 }, [2319] = { "Skinning", 100 }, [4234] = { "Skinning", 150 }, [4304] = { "Skinning", 200 },
	[8170] = { "Skinning", 250 },
	-- disenchanting
	[10940] = { "Enchanting", 1 }, [10939] = { "Enchanting", 1 }, [10978] = { "Enchanting", 1 }, [11084] = { "Enchanting", 50 },
	[11083] = { "Enchanting", 50 }, [11082] = { "Enchanting", 50 }, [11138] = { "Enchanting", 75 }, [11139] = { "Enchanting", 100 },
	[11137] = { "Enchanting", 100 }, [11135] = { "Enchanting", 100 }, [11177] = { "Enchanting", 125 }, [11178] = { "Enchanting", 150 },
	[11176] = { "Enchanting", 150 }, [11175] = { "Enchanting", 150 }, [14343] = { "Enchanting", 175 }, [14344] = { "Enchanting", 200 },
}

-- who can come by an item: { { prof, skill, recipe mats or nil, made } ... } (gathering, then crafting).
-- Cloth has none: it drops for everyone.
local producers = {}
function ns.ItemProducers(id)
	if producers[id] then return producers[id] end
	local list = {}
	local g = ns.GATHERED[id]
	if g then table.insert(list, { prof = g[1], skill = g[2] }) end
	local best = {}
	for sid, r in pairs(ns.ALL_RECIPES or {}) do
		if r[2] == id and r[1] ~= "Alchemy" then   -- alchemy transmutes are cooldowns: not a way to fill a crate
			local sk = ns.RSRC and ns.RSRC[sid] and ns.RSRC[sid][1] or 1
			if not best[r[1]] or sk < best[r[1]].skill then best[r[1]] = { prof = r[1], skill = sk, mats = r[4], made = r[3] or 1 } end
		end
	end
	for _, p in pairs(best) do table.insert(list, p) end
	producers[id] = list
	return list
end
ns.TipLines = TipLines

-- ---------------------------------------------------------------------------
-- Recipe items (patterns, plans, formulae, schematics, manuals, cooking recipes)
-- ---------------------------------------------------------------------------
local RECIPE_SUBCLASS = { [1] = "Leatherworking", [2] = "Tailoring", [3] = "Engineering", [4] = "Blacksmithing",
	[5] = "Cooking", [6] = "Alchemy", [7] = "First Aid", [8] = "Enchanting", [9] = "Fishing" }
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9

-- is this a recipe item? Returns its profession ("?" when it can't be told) and the name of what it teaches
function ns.RecipeInfo(id)
	if not id then return nil end
	local classID, subID
	if C_Item and C_Item.GetItemInfoInstant then
		local r = { pcall(C_Item.GetItemInfoInstant, id) }
		if r[1] then classID, subID = r[7], r[8] end
	end
	if not classID and GetItemInfoInstant then
		local r = { pcall(GetItemInfoInstant, id) }
		if r[1] then classID, subID = r[7], r[8] end
	end
	local name = ns.ItemName(id)
	local prefix, rest = name:match("^(%a+):%s*(.+)$")
	local byPrefix = ({ Pattern = true, Plans = true, Formula = true, Schematic = true, Manual = true, Recipe = true })[prefix or ""]
	if classID ~= RECIPE_CLASS and not (classID == nil and byPrefix) then return nil end
	if subID == 0 then return nil end   -- books
	local prof = RECIPE_SUBCLASS[subID]
	if not prof then
		prof = ({ Pattern = nil, Plans = "Blacksmithing", Formula = "Enchanting", Schematic = "Engineering", Manual = "First Aid" })[prefix or ""] or "?"
	end
	return prof, rest or name
end

-- has a character learned the recipe that teaches `craft`? true / false (not learned, or not seen yet)
function ns.RecipeLearned(key, prof, craft, id, bag, slot)
	if key == ns.charKey and bag then
		for _, t in ipairs(TipLines(bag, slot)) do
			if t == (ITEM_SPELL_KNOWN or "Already known") then return true end
		end
	end
	local c = ns.db.chars[key]
	for p, r in pairs(c and c.recipes or {}) do
		if (ns.CanonicalProf(p) or p) == prof then
			for _, rec in pairs(r.list or {}) do
				if rec.name == craft and not rec.unlearned then return true end
			end
		end
	end
	return false
end

-- your characters with the profession that haven't learned it, highest skill first (closest to using it)
function ns.RecipeOwnNeeders(prof, craft, id, bag, slot)
	local list = {}
	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		for p, pr in pairs(c.profs or {}) do
			if (ns.CanonicalProf(p) or p) == prof and not ns.RecipeLearned(key, prof, craft, id, bag, slot) then
				table.insert(list, { key = key, skill = pr.skill or 0 })
			end
		end
	end
	table.sort(list, function(a, b) return a.skill > b.skill end)
	return list
end

-- does any of your characters have the profession at all?
function ns.AccountHasProf(prof)
	for _, key in ipairs(ns.Chars()) do
		for p in pairs(ns.db.chars[key].profs or {}) do
			if (ns.CanonicalProf(p) or p) == prof then return true end
		end
	end
	return false
end

-- everything a profession uses or gathers: its recipes' reagents, its material chains, what it gathers
-- (fishing: the raw fish cooking uses). Vendor reagents are left out.
local profItems = {}
function ns.ProfItems(prof)
	if profItems[prof] then return profItems[prof] end
	local t = {}
	for _, r in pairs(ns.ALL_RECIPES or {}) do
		if r[1] == prof then for _, m in ipairs(r[4] or {}) do t[m[1]] = true end end
	end
	for _, ch in pairs(ns.CHAINS or {}) do
		if ch[1] == prof then for _, m in ipairs(ch[3]) do t[m[1]] = true end end
	end
	for id, g in pairs(ns.GATHERED or {}) do if g[1] == prof then t[id] = true end end
	if prof == "Fishing" then
		for _, r in pairs(ns.ALL_RECIPES or {}) do
			if r[1] == "Cooking" then
				for _, m in ipairs(r[4] or {}) do
					local n = ns.ItemName(m[1])
					if n:find("^Raw ") or n:find("Clam") or n:find("Fish") or n:find("Eel") then t[m[1]] = true end
				end
			end
		end
	end
	for id in pairs(ns.VENDOR_REAGENTS or {}) do t[id] = nil end
	profItems[prof] = t
	return t
end

-- Who gets a mat first when several of your characters want it for leveling (Bob's order, 2026-12-07).
-- Each family lists professions best first; any other primary profession comes after them, and
-- Cooking, First Aid and Fishing always come last. Metal: settings.metalFirst ("Engineering", Bob's
-- group, or "Blacksmithing"; /cc metalfirst). Elemental mats and gems: whoever is furthest from 300.
local FAMILY = {
	cloth = { ids = { 2589, 2592, 4306, 4338, 14047, 2996, 2997, 4305, 4339, 14048 }, order = { "Tailoring", "Leatherworking", "Engineering", "Blacksmithing" } },
	leather = { ids = { 2934, 2318, 2319, 4234, 4304, 8170, 783, 4232, 4235, 8169, 8171, 4231, 4233, 4236, 8172 }, order = { "Leatherworking", "Tailoring", "Engineering", "Blacksmithing" } },
	metal = { ids = { 2840, 3576, 2841, 2842, 3575, 3577, 3859, 3860, 6037, 12359, 11371, 12360, 2835, 2836, 2838, 7912, 12365 }, order = "metal" },
	ore = { ids = { 2770, 2771, 2775, 2772, 2776, 3858, 7911, 10620, 11370 }, order = { "Mining" } },
	enchanting = { ids = { 10938, 10939, 10940, 10978, 10998, 11082, 11083, 11084, 11134, 11135, 11137, 11138, 11139, 11174, 11175, 11176, 11177, 11178, 14343, 14344, 16202, 16203, 16204 }, order = { "Enchanting" } },
	elemental = { ids = { 7067, 7068, 7069, 7070, 7075, 7076, 7077, 7078, 7079, 7080, 7081, 7082, 7972, 12803, 12808, 774, 818, 1210, 1206, 1705, 1529, 3864, 7909, 7910, 7971, 5500, 5498, 13926, 12364, 12361, 12799, 12800 }, order = "skill" },
}
ns.MAT_FAMILY = {}
for name, f in pairs(FAMILY) do for _, id in ipairs(f.ids) do ns.MAT_FAMILY[id] = name end end
for id, g in pairs(ns.GATHERED or {}) do if g[1] == "Herbalism" then ns.MAT_FAMILY[id] = "herbs" end end
FAMILY.herbs = { order = { "Alchemy" } }

local SECONDARY_PROF = { Cooking = true, ["First Aid"] = true, Fishing = true }
-- rank of a profession's claim on a mat: lower goes first; "skill" = tie-break by skill (elemental)
function ns.MatRank(prof, id)
	if SECONDARY_PROF[prof] then return 100 end
	local fam = FAMILY[ns.MAT_FAMILY[id] or ""]
	if not fam then return 50 end
	local order = fam.order
	if order == "skill" then return 50, true end
	if order == "metal" then
		local first = ns.db and ns.db.settings and ns.db.settings.metalFirst or "Engineering"
		order = first == "Blacksmithing" and { "Blacksmithing", "Engineering" } or { "Engineering", "Blacksmithing" }
	end
	for i, p in ipairs(order) do if p == prof then return i end end
	return #order + 1
end

-- ---------------------------------------------------------------------------
-- Mage scrolls (Forever's mage-only Comprehension skill, max 5 x level). Checked on Wowhead Forever
-- 2026-12-08. Untranslated scrolls ("Scroll: KWYJIBO") drop for everyone, sell for 15c, and a mage
-- deciphers them with Comprehend Scroll at Comprehension 1 / 15 / 50 / 175 into a random scroll of
-- that tier. Deciphered scrolls are mage-only consumables (stack of 5) with a level requirement.
-- ---------------------------------------------------------------------------
ns.MAGE_CIPHERS = {
	[211780] = 1, [211785] = 1, [211786] = 1, [211787] = 1,
	[211784] = 15, [211853] = 15, [211854] = 15, [211855] = 15,
	[213543] = 50, [213544] = 50, [213545] = 50, [213546] = 50, [213547] = 50,
	[281015] = 175, [281016] = 175, [281017] = 175, [281018] = 175,
}
-- deciphered scrolls: level needed to use them
ns.MAGE_SCROLLS = {
	[215257] = 1, [275067] = 5, [274947] = 5, [213564] = 1, [275069] = 5,
	[217495] = 16, [277484] = 16, [277483] = 16, [277487] = 16, [277485] = 16, [277488] = 16, [277489] = 16, [277486] = 16, [277490] = 16,
	[277493] = 25, [277496] = 25, [277494] = 25, [277497] = 25, [277498] = 25, [277495] = 25, [277492] = 25, [277491] = 25, [217496] = 25,
	[277504] = 46, [277499] = 46, [277500] = 46, [277501] = 46, [277502] = 46, [277503] = 46,
}

-- "cipher", Comprehension needed / "scroll", level needed / nil. bag/slot lets a tooltip teach
-- CowCraft a cipher it doesn't know ("Requires Comprehension (N)").
function ns.MageScroll(id, bag, slot)
	if not id then return nil end
	if ns.MAGE_CIPHERS[id] then return "cipher", ns.MAGE_CIPHERS[id] end
	if ns.MAGE_SCROLLS[id] then return "scroll", ns.MAGE_SCROLLS[id] end
	ns.db.mageCipher = ns.db.mageCipher or {}
	if ns.db.mageCipher[id] then return "cipher", ns.db.mageCipher[id] end
	if bag and slot then
		for _, t in ipairs(TipLines(bag, slot)) do
			local n = type(t) == "string" and t:match("Requires " .. (ns.COMPREHENSION_NAME or "Comprehension") .. " %((%d+)%)")
			if n then ns.db.mageCipher[id] = tonumber(n) return "cipher", tonumber(n) end
		end
	end
	return nil
end

-- a character's use of a scroll: 2 = can use it now, 1 = a mage who will (too low yet, or skill
-- unknown), nil = not a mage
function ns.MageFit(key, kind, req)
	local c = ns.db.chars[key]
	if not c or c.class ~= "MAGE" then return nil end
	if kind == "scroll" then return (c.level or 0) >= req and 2 or 1 end
	-- skill not seen yet: guess from its cap (5 x level)
	local sk = c.comprehension or (c.level or 0) * 5
	return sk >= req and 2 or 1, sk
end


-- which of your characters uses an item: key, profession (and for a vendor reagent what for), or nil.
-- Vendor reagents only count with a real use (BuildVendorUse); other mats with any recipe of the profession.
local reagentOf = {}   -- prof -> { [item] = true }, vendor reagents included
local function ProfReagents(prof)
	if reagentOf[prof] then return reagentOf[prof] end
	local t = {}
	for _, r in pairs(ns.ALL_RECIPES or {}) do
		if r[1] == prof then for _, m in ipairs(r[4] or {}) do t[m[1]] = true end end
	end
	reagentOf[prof] = t
	return t
end
function ns.AccountUser(id)
	if ns.VENDOR_REAGENTS[id] then
		local u = ns.Analyze().vendorUse[id]
		if u then return u.key, u.prof, u.what end
		return nil
	end
	for _, key in ipairs(ns.Chars()) do
		for p in pairs(ns.db.chars[key].profs or {}) do
			local cp = ns.CanonicalProf and ns.CanonicalProf(p) or p
			if ProfReagents(cp)[id] or ns.ProfItems(cp)[id] then return key, cp end
		end
	end
end

-- ---------------------------------------------------------------------------
-- A profession at 300: the leveling guide is over, so the Guide tab shows what to make, which
-- recipes to go and get, and what to gather. Advice only: nothing here holds, moves or buys mats
-- (that stays with SellAdvice / ns.MoneyRecipe, GoldCrafts and the mail plan).
-- ---------------------------------------------------------------------------
ns.ENDGAME_SKILL = 300

-- how hard a recipe is to get for a faction: rank (1 easiest) and a word for it; nil = no known source
function ns.RecipeEase(rid, faction)
	local src = ns.RSRC and ns.RSRC[rid]
	if ns.QUEST_TRAINERS and ns.QUEST_TRAINERS[rid] then return 4, "Quest" end
	if not src then return nil end
	if src[2] == "T" then return 1, "Trainer" end
	local e, quest = src[3] > 0 and ns.RITEM and ns.RITEM[src[3]], ns.RECIPE_QUESTS and ns.RECIPE_QUESTS[rid]
	local fac = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	local other = false
	if e and e.v then
		for _, k in ipairs(e.v) do
			local n = ns.RNPC and ns.RNPC[k]
			if n and (not fac or n[5]:find(fac, 1, true)) then
				if e.rep or ns.REP_VENDORS[n[1]] then return 3, "Reputation" end
				return 2, "Vendor"
			end
		end
		other = true
	end
	if quest or src[2]:find("4", 1, true) then return 4, "Quest" end
	if e and e.d then return 5, "Drop" end
	if e and (e.wd or e.o) then return 6, "World drop" end
	if other then return 7, "Other faction's vendor" end
	if src[2] ~= "" then return 8, "Source not verified" end
	return nil
end

-- long cooldowns, so "per craft" isn't read as "as often as you like"
function ns.CooldownNote(rid, name, c)
	local e = c and c.cooldowns and c.cooldowns[rid]
	if e and (e.duration or 0) > 3600 then return ("%d hour cooldown"):format(math.floor(e.duration / 3600 + 0.5)) end
	if rid == 18560 or (name or ""):find("^Transmute") then return "has a cooldown" end
end

-- everything the Guide tab shows for a maxed crafting profession of one character:
--   gold   = learned crafts that pay now (ns.GoldCrafts)
--   get    = recipes to get that pay: 50s+ profit per craft and proof that the product sells
--   maybe  = the same without that proof, at a doubtful price, or with a recipe that takes 20+ crafts to
--            earn back or that your faction can't simply buy
--   useful = recipes the class guides name that this character doesn't have; have = the ones it does
--   other  = the remaining recipes from skill 250 up; nosource = wanted, but nobody knows where it is
-- scanned = false: the profession window was never read, so nothing is known to be learned.
function ns.EndgameRecipes(key, prof)
	key = key or ns.charKey
	prof = ns.CanonicalProf(prof) or prof
	local c = ns.db.chars[key]
	local snap, skill = nil, 0
	for p, r in pairs(c and c.recipes or {}) do if (ns.CanonicalProf(p) or p) == prof and not r.unavailable then snap = r end end
	for p, pr in pairs(c and c.profs or {}) do if (ns.CanonicalProf(p) or p) == prof then skill = pr.skill or 0 end end
	local res = { scanned = snap ~= nil, gold = {}, get = {}, maybe = {}, useful = {}, have = {}, other = {}, nosource = {} }
	for _, g in ipairs(c and ns.GoldCrafts(key) or {}) do
		if (ns.CanonicalProf(g.prof) or g.prof) == prof then table.insert(res.gold, g) end
	end

	local function Consider(rid, cat, rec)
		if rec and rec.name and not (rec.mats and #rec.mats > 0) then rec = { name = rec.name, out = rec.out, made = rec.made, unlearned = rec.unlearned, mats = nil } end
		local src, picks = ns.RSRC and ns.RSRC[rid], ns.GUIDE_PICKS and ns.GUIDE_PICKS[rid]
		local e = { rid = rid, prof = prof, key = key, picks = picks, skill = src and src[1] or 0,
			out = rec and rec.out or (cat and cat[2] > 0 and cat[2]) or nil,
			made = rec and rec.made or cat and cat[3] or 1,
			mats = rec and rec.mats or cat and cat[4] or {} }
		if e.made <= 0 then e.made = 1 end
		e.item = src and src[3] > 0 and src[3] or nil
		e.name = rec and rec.name or nil
		e.ease, e.how = ns.RecipeEase(rid, c and c.faction)
		if rec and not rec.unlearned then
			if picks then table.insert(res.have, e) end
			return
		end
		if not e.ease or e.skill > skill then
			if picks then table.insert(res.nosource, e) end
			return
		end
		-- does it pay?
		local cost = #e.mats > 0 and ns.RecipeMatCost(e.mats)
		local price = e.out and not IsBoP(e.out) and ns.Price(e.out)
		local value = price and ns.NetSale(e.out, price)
		if cost and value then
			e.cost, e.price, e.profit = cost, price, value * e.made - cost
			e.demand = ns.Demand(e.out)
			local d = e.demand
			if e.profit >= ns.MONEY_PROFIT and ns.GoodProfit(e.profit, cost) and not (d and d.slow) then
				e.risk = ns.PriceRisk(e.out, cost / e.made)
				e.recipePrice = e.item and ns.Price(e.item)
				e.payback = e.recipePrice and math.ceil(e.recipePrice / e.profit)
				-- best first: profit, weighed by how surely and how often the product sells
				e.expected = e.profit * ns.SellChance(e.out) * math.min(d and d.perDay or 1, 5) / 5
				local sells = d and not d.meh and ((d.perDay or 0) >= 1 or (d.rate or 0) > 0 or (d.mine or 0) > 0)
				-- a vendor or trainer sells it for a fixed price: the AH price is no hurdle then
				local dear = e.payback and e.payback > 20 and e.ease > 3
				local hard = e.ease >= 7 and not e.recipePrice
				e.money = (sells and not e.risk and not dear and not hard) and "get" or "maybe"
				e.dear, e.hard = dear or nil, hard or nil
				if not sells then e.unproven = true end
			end
		end
		if picks and e.skill >= 100 then table.insert(res.useful, e) end   -- beginner recipes are no goal
		if e.money then table.insert(res[e.money], e)
		elseif not picks and e.skill >= 250 then table.insert(res.other, e) end
	end
	local seen = {}
	for rid, r in pairs(ns.ALL_RECIPES or {}) do
		if r[1] == prof then
			seen[rid] = true
			Consider(rid, r, snap and snap.list and snap.list[rid])
		end
	end
	for rid, rec in pairs(snap and snap.list or {}) do if not seen[rid] then Consider(rid, nil, rec) end end

	local function Paying(a, b)
		if a.expected ~= b.expected then return a.expected > b.expected end
		return a.rid < b.rid
	end
	local function Wanted(a, b)
		local x, y = #ns.PickSpecs(a), #ns.PickSpecs(b)
		if x ~= y then return x > y end
		if (a.ease or 9) ~= (b.ease or 9) then return (a.ease or 9) < (b.ease or 9) end
		if a.skill ~= b.skill then return a.skill > b.skill end
		return a.rid < b.rid
	end
	table.sort(res.get, Paying) table.sort(res.maybe, Paying)
	table.sort(res.useful, Wanted) table.sort(res.have, Wanted) table.sort(res.nosource, Wanted)
	table.sort(res.other, function(a, b)
		if a.ease ~= b.ease then return a.ease < b.ease end
		if a.skill ~= b.skill then return a.skill > b.skill end
		return a.rid < b.rid
	end)
	return res
end

-- the specializations whose guide links a craft: list of names, true when it's on a gear page
function ns.PickSpecs(e)
	if e.specs then return e.specs, e.gear end
	local on, list = {}, {}
	for _, k in ipairs({ "g", "c" }) do
		for _, i in ipairs(e.picks and e.picks[k] or {}) do
			if not on[i] then on[i] = true table.insert(list, i) end
		end
	end
	table.sort(list)
	for i, n in ipairs(list) do list[i] = ns.GUIDE_SPECS[n] end
	e.specs, e.gear = list, e.picks and e.picks.g and true or false
	return list, e.gear
end

-- a readable name for a recipe the profession window hasn't shown yet
function ns.EndgameName(e)
	if e.name then return e.name end
	if e.out then return ns.ItemName(e.out) end
	local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e.rid) or GetSpellInfo and GetSpellInfo(e.rid)
	if n then return n end
	if e.item then local s = ns.ItemName(e.item) return s:match("^%a+:%s*(.+)$") or s end
	return e.prof .. " recipe " .. e.rid
end

-- recipe items worth pricing in an AH scan, so the guide can say what the recipe itself costs
function ns.EndgameScanItems(key, prof, set)
	local r, n = ns.EndgameRecipes(key, prof), 0
	for _, list in ipairs({ r.get, r.maybe, r.useful }) do
		for _, e in ipairs(list) do
			if n >= 40 then return end
			if e.item and not set[e.item] and not IsBoP(e.item) then set[e.item] = true n = n + 1 end
		end
	end
end

-- what a maxed gatherer can bring home, best price first: { id, net, demand }
local FARM_KIND = { Herbalism = "herb", Mining = "mine", Skinning = "skin", Fishing = "fish" }
local gathers = {}
function ns.EndgameGather(prof)
	prof = ns.CanonicalProf(prof) or prof
	local kind = FARM_KIND[prof]
	if not kind then return {} end
	if not gathers[prof] then
		local set = {}
		for id, list in pairs(ns.FARM_DATA or {}) do
			for _, s in ipairs(list) do if s.kind == kind then set[id] = true break end end
		end
		for id, g in pairs(ns.GATHERED) do if g[1] == prof then set[id] = true end end
		gathers[prof] = set
	end
	local out = {}
	for id in pairs(gathers[prof]) do
		local p = ns.Price(id)
		local d = p and ns.Demand(id)
		if p and not (d and d.slow) and not ns.VENDOR_REAGENTS[id] then
			table.insert(out, { id = id, price = p, net = ns.NetSale(id, p), demand = d })
		end
	end
	table.sort(out, function(a, b) if a.net ~= b.net then return a.net > b.net end return a.id < b.id end)
	return out
end
