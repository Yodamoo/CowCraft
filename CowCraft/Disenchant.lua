-- One read-only decision for mail, bank, AH, vendor and explanations.
local _, ns = ...
ns.DE_TOLERANCE = 0.95
ns.DE_RESELL_MIN = 30000
ns.DE_POSTAGE = 30 -- conservatively charge one attachment's postage per item (no batching discount)

local function FreshPrice(id)
	local p = ns.Price(id)
	if not p or p <= 0 or not ns.PriceFresh(id) or ns.PriceRisk(id) then return nil end
	return p
end

-- Per-item distributions must have reviewed Forever provenance. No Classic bracket inference.
-- The current draft intentionally has no approved yield records: see DISENCHANT-SOURCES.md.
-- Each row is {material, probability, min quantity, max quantity}; one random outcome per cast.
function ns.DisenchantYields(id)
	local rows = ns.DE_YIELDS[id]
	if rows then return rows, "reviewed Forever per-item estimate" end
end

function ns.DisenchantValue(id)
	local rows, source = ns.DisenchantYields(id)
	if not rows then return nil, "no verified Forever yield estimate for this item" end
	local value = 0
	for _, r in ipairs(rows) do
		local price = FreshPrice(r[1])
		if not price then return nil, "scan materials: missing, stale or risky material price" end
		-- Materials are for use, valued at replacement cost, without an AH selling fee.
		value = value + r[2] * (r[3] + r[4]) / 2 * price
	end
	return value, source
end

function ns.OwnEnchanter(id)
	local d = id and ns.DE_ITEMS[id]
	local required = d and d[4] or 1
	local best, bestSk
	for _, k in ipairs(ns.Chars()) do
		for p, pr in pairs(ns.db.chars[k].profs or {}) do
			local sk = type(pr) == "table" and pr.skill or tonumber(pr)
			if (ns.CanonicalProf and ns.CanonicalProf(p) or p) == "Enchanting" and sk and sk >= required then
				-- A capable current character wins; otherwise highest skill, then stable Chars order.
				if k == ns.charKey then return k end
				if not bestSk or sk > bestSk then best, bestSk = k, sk end
			end
		end
	end
	return best
end

-- nil: outside this feature; otherwise {action=mail/here/wait/sell, key, why, values...}.
-- bag/slot verifies a particular copy. Item-level calls are conservative reservations only;
-- action consumers must also check each copy for binding/locks before moving or selling it.
function ns.DisenchantVerdict(id, bag, slot)
	local _, _, q, _, _, _, _, _, _, _, _, class = ns.GetItemInfo(id)
	if (class ~= 2 and class ~= 4) or not q or q < 2 then return nil end
	if (ns.db.settings.hold or {})[id] ~= nil then return {action="wait", why="on your hold list"} end
	if ns.ToolKeep(id) or ns.KeepDrink(id) then return {action="wait", why="protected profession item"} end
	if bag ~= nil then
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if not info or info.itemID ~= id or info.isBound or info.isLocked then
			return {action="wait", why="bound, locked or unavailable: keep this copy"}
		end
	end
	local d = ns.DE_ITEMS[id]
	if not d then return {action="wait", why="disenchant eligibility not verified in the Forever snapshot: keep safe"} end
	-- Refuse mismatched live metadata (patch/item revisions) instead of applying an old bracket.
	if d[1] ~= class or d[2] ~= q or d[3] ~= select(4, ns.GetItemInfo(id)) then
		return {action="wait", why="item changed since the Forever eligibility snapshot: keep safe"}
	end
	local key = ns.OwnEnchanter(id)
	local postage = key and key ~= ns.charKey and ns.DE_POSTAGE or 0
	local mats, source = ns.DisenchantValue(id)
	local vendor = select(11, ns.GetItemInfo(id))
	local price = FreshPrice(id)
	local ah = price and ns.NetSale(id, price)
	local intact = ah and vendor and math.max(vendor, ah) or nil
	-- Known high vendor value alone is enough to protect against destruction, not to declare cheap.
	local high = (intact and intact >= ns.DE_RESELL_MIN) or (vendor and vendor >= ns.DE_RESELL_MIN)
	local net = mats and mats - postage
	local eligible = intact and net and net * 100 >= intact * 95
	local strikes = ns.Strikes(id)
	local fallback = strikes >= ns.STRIKES and intact and not high
	local estimate = (mats and ("expected materials " .. ns.Money(mats) .. ", postage " .. ns.Money(postage)) or source)
		.. (intact and ("; intact net " .. ns.Money(intact)) or "; intact AH value unknown, stale or risky")
	local v = {key=key, mats=mats, postage=postage, intact=intact, ah=ah, high=high, strikes=strikes}
	if eligible or fallback then
		local why = (eligible and "materials meet 95% of intact net" or "two or more expired auctions; intact net below 3g") .. ": " .. estimate
		if not key then v.action, v.why = "wait", "no capable own enchanter: keep safe; " .. why
		elseif key == ns.charKey then v.action, v.why = "here", "disenchant here; " .. why
		else v.action, v.why = "mail", "disenchant on " .. ns.CharMailName(key) .. "; " .. why end
	elseif high then
		v.action, v.retry, v.why = "sell", true, "keep selling: intact value at least 3g; " .. estimate
	elseif not intact or not mats then
		v.action, v.why = "wait", "keep safe until values are known; " .. estimate
	else
		v.action, v.why = "sell", "sell intact: materials below 95%; " .. estimate
	end
	return v
end

-- Compatibility interface: reserves qualifying gear even when its recipient is unavailable.
function ns.DisenchantGear(id)
	local v = ns.DisenchantVerdict(id)
	return v and v.action ~= "sell" or false
end
