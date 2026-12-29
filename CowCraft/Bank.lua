-- CowCraft bank helper: a small panel shown while the bank is open.
--  * Deposit spare mats: materials in your bags that this character doesn't need for the step it's on
--    now go to the bank (things marked to sell on the AH stay in your bags).
--  * Withdraw: takes out what this character needs for its current steps, plus spare mats that are
--    marked to sell on the AH (never held items).
-- Only whole stacks are moved, one at a time, into empty slots. Nothing is ever sold or deleted.
-- You always see the list and confirm first.

local ADDON, ns = ...

local MOVE_DELAY = 0.25

-- profession tools: never moved
local TOOLS = setmetatable({}, { __index = function(_, id) return ns.ToolKeep(id) ~= nil end })

local SELL_KINDS = { ah = true, vendor = true, vendor_or_ah = true, noprice = true }

local function GetFree(bags, id)
	local family = (C_Item and C_Item.GetItemFamily and C_Item.GetItemFamily(id)) or (GetItemFamily and GetItemFamily(id)) or 0
	for _, bag in ipairs(bags) do
		local bagFamily = 0
		if C_Container and C_Container.GetContainerNumFreeSlots then
			local _, f = C_Container.GetContainerNumFreeSlots(bag)
			bagFamily = f or 0
		end
		if bagFamily == 0 or (family and bit.band(family, bagFamily) > 0) then
			for slot = 1, ns.NumSlots(bag) do
				if not ns.SlotItem(bag, slot) then return bag, slot end
			end
		end
	end
end

local function Stacks(bags)
	local list = {}
	for _, bag in ipairs(bags) do
		for slot = 1, ns.NumSlots(bag) do
			local id, count = ns.SlotItem(bag, slot)
			if id then table.insert(list, { bag = bag, slot = slot, id = id, count = count or 1 }) end
		end
	end
	return list
end

-- what this character needs right now (current guide step of each of its professions)
local function Canon(p) return ns.CanonicalProf and ns.CanonicalProf(p) or p end
-- only: nil = every profession, a name = that one, a table = a set of names
local function Is(only, prof)
	if not only then return true end
	if type(only) == "table" then return only[Canon(prof)] == true end
	return Canon(prof) == only
end

-- Per-character active work. nil preserves the legacy default (all professions);
-- an explicitly empty set means none. Selection never moves items.
local function Focus()
	local c = ns.db.chars[ns.charKey]
	local f = c and c.bankFocus
	if not f then return nil end
	local mine, out = {}, {}
	for _, p in ipairs(ns.MyCraftProfs()) do mine[p] = true end
	for p in pairs(f) do if mine[p] then out[p] = true end end
	return out
end
ns.BankFocus = Focus

local function SetFocus(prof, on)
	local c = ns.db.chars[ns.charKey]
	if not c then return end
	if not c.bankFocus then
		c.bankFocus = {}
		for _, p in ipairs(ns.MyCraftProfs()) do c.bankFocus[p] = true end
	end
	c.bankFocus[prof] = on or nil
	-- a new choice here is what "Buy missing mats" at the auction house uses next
	if ns.db.settings.buyProf then ns.db.settings.buyProf[ns.charKey] = nil end
	if ns.UpdateBuy then ns.UpdateBuy() end
end
local function NeedNow(only)
	local a = ns.Analyze()
	local need = {}
	for id, n in pairs(a.need) do
		for _, u in ipairs(n.uses) do
			-- the guide steps you picked for that profession (the step arrows), learned or not: picking
			-- them means you're going to train them (Bob 2026-12-09)
			if u.soon and u.key == ns.charKey and Is(only, u.prof) then need[id] = (need[id] or 0) + u.amount end
		end
	end
	return need, a
end


-- mats for the "craft this to sell" tips that this character can craft itself
local function CraftNeed(a, only)
	local need, seen = {}, {}
	for _, s in ipairs(a.surplus) do
		if s.kind == "craft" and s.craft and s.craft.use.key == ns.charKey and (s.craft.crafts or 0) > 0 and Is(only, s.craft.use.prof) then
			-- two tips can point at the same recipe (one per mat): count that recipe once
			local rid = s.craft.use.rid
			if not seen[rid] or s.craft.crafts > seen[rid].crafts then seen[rid] = { mats = s.craft.use.rec.mats or {}, crafts = s.craft.crafts } end
		end
	end
	for _, r in pairs(seen) do
		for _, m in ipairs(r.mats) do need[m[1]] = (need[m[1]] or 0) + m[2] * r.crafts end
	end
	return need
end

-- mats for the "Skill up" recipes this character knows (orange / yellow, not the guide step itself):
-- enough crafts to cover the skill points left to its cap, best recipes first (1 craft per point
-- for orange, 2 for yellow), only recipes you have the mats for somewhere.
local function SkillNeed(only)
	local c = ns.db.chars[ns.charKey]
	local need, why = {}, {}
	for prof, p in pairs(c and c.profs or {}) do
		if not Is(only, prof) then p = { skill = 300, max = 300 } end
		local capped = p.max and p.max < 300 and p.skill >= p.max
		local live = (not capped) and p.skill < 300 and ns.LiveRecipes(ns.charKey, prof)
		if live and #live > 0 then
			local g = ns.GuideFor(prof)
			local i = g and ns.StepIndex(g.steps, p.skill)
			local stepName = i and g.steps[i].name
			local conversions = ns.GuideConversions(ns.charKey, prof)
			local points = (p.max or 300) - p.skill
			for _, e in ipairs(live) do
				if points <= 0 then break end
				-- how many this character can make from its OWN bags + bank (alts' mats don't count;
				-- vendor reagents are assumed bought)
				local can = math.huge
				for _, m in ipairs(e.rec.mats) do
					if not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[m[1]]) then
						can = math.min(can, math.floor(((c.bags[m[1]] or 0) + (c.bank[m[1]] or 0)) / m[2]))
					end
				end
				if can == math.huge then can = 0 end
				if can > 0 and e.rec.name ~= stepName and not conversions[e.rec.out] then
					local per = (e.rec.diff == 0) and 1 or 2
					local crafts = math.min(can, points * per)
					for _, m in ipairs(e.rec.mats) do need[m[1]] = (need[m[1]] or 0) + m[2] * crafts why[m[1]] = why[m[1]] or e.rec.name end
					points = points - math.ceil(crafts / per)
				end
			end
		end
	end
	return need, why
end

-- mats for the crafting panel's "Make gold" recipes (same rule as the panel: ns.GoldCrafts), as many
-- crafts as about 3 days of sales (20 when there's no sale data) and this character's own mats allow.
-- Recipes that would use a held mat (worth more later) are left out.
local function GoldNeed(a, only)
	local c = ns.db.chars[ns.charKey]
	local need = {}
	if not (c and ns.GoldCrafts) then return need end
	local held = {}
	for _, s in ipairs(a.surplus or {}) do if s.kind == "hold" then held[s.id] = true end end
	for id, n in pairs(ns.db.settings.hold or {}) do held[id] = true end
	local used = {}
	-- the Salt Shaker isn't in the profession window: keep a few Deeprock Salt with it
	if Is(only, "Leatherworking") and (c.bags[ns.SALT_SHAKER] or 0) > 0 and ns.GoldMat(8150) and not held[8150] then need[8150] = 5 end
	for _, g in ipairs(ns.GoldCrafts(ns.charKey)) do
		local ok, crafts = Is(only, g.prof), g.cap or 20
		-- only recipes with a mat you own (not vendor-only ones like a Basic Campfire Kit from Simple
		-- Wood): the crafting panel's Make gold shows the same, and the vendor button never buys more
		-- vendor mats than your own mats can use
		local main = false
		for _, m in ipairs(g.rec.mats) do
			if held[m[1]] then ok = false end
			if not ns.VENDOR_REAGENTS[m[1]] then
				main = true
				local have = (c.bags[m[1]] or 0) + (c.bank[m[1]] or 0) - (used[m[1]] or 0)
				crafts = math.min(crafts, math.floor(math.max(have, 0) / m[2]))
			end
		end
		if ok and main and crafts > 0 then
			for _, m in ipairs(g.rec.mats) do
				need[m[1]] = (need[m[1]] or 0) + m[2] * crafts
				used[m[1]] = (used[m[1]] or 0) + m[2] * crafts
			end
		end
	end
	return need
end

local function SellSpare(a)
	local spare = {}
	for _, s in ipairs(a.surplus) do
		if SELL_KINDS[s.kind] then spare[s.id] = s.count end
	end
	return spare
end

-- Spares in your bags that really leave them: Post my sell list or the vendor button sells them, or
-- Mail mats sends them to a friend who needs them for leveling. Deposit leaves exactly these in your
-- bags and banks other spares; the bank panel's "staying in bags" says the same.
-- Returns soldBy[id] = "ah" | "vendor", friend[id] = amount Mail sends to friends.
local leavesFor, leavesSold, leavesFriend
local function SpareLeaves(a)
	-- one answer per Analyze() result (the bank panel asks several times per refresh)
	if leavesFor == a then return leavesSold, leavesFriend end
	local soldBy, friend = {}, {}
	local ok1, plist = ns.TryPlan("Post list", ns.PostList)
	if not ok1 then error(plist, 0) end
	for _, p in ipairs(plist) do soldBy[p.id] = "ah" end
	local ok2, vlist = ns.TryPlan("Vendor list", ns.VendorSellList)
	if not ok2 then error(vlist, 0) end
	for _, st in ipairs(vlist) do soldBy[st.id] = soldBy[st.id] or "vendor" end
	for _, sp in ipairs(a.surplus) do
		local f = SELL_KINDS[sp.kind] and ns.FriendNeed and ns.FriendNeed(sp.id) or 0
		if f > 0 then friend[sp.id] = f end
	end
	for id, e in pairs(ns.SellingReserve()) do friend[id] = (friend[id] or 0) + e.n end
	-- the planners above may rebuild Analyze(); remember the result for the current one
	if ns.cache == a then leavesFor, leavesSold, leavesFriend = a, soldBy, friend end
	return soldBy, friend
end

-- bags (no reagent bag as a target: it only takes some reagents)
local function TargetBags()
	local list = {}
	for b = 0, (NUM_BAG_SLOTS or 4) do table.insert(list, b) end
	return list
end

-- The level a recipe is for. Forever patterns have no required level of their own (GetItemInfo says 0):
-- the "Requires Level N" in their tooltip belongs to the item it makes. So read the tooltip (bag/slot when
-- we have it, else by item id), take the highest "Requires Level", and remember it per item.
-- Returns level (0 = no level needed), source text; nil when it can't be told yet.
local function ReqLevelFromLines(lines)
	if not lines or #lines == 0 then return nil end
	local fmt = (ITEM_MIN_LEVEL or "Requires Level %d"):gsub("%%d", "(%%d+)")
	local best = 0
	for _, t in ipairs(lines) do
		local n = type(t) == "string" and tonumber(t:match(fmt))
		if n and n > best then best = n end
	end
	return best
end
local function TipLinesById(id)
	local lines = {}
	if C_TooltipInfo and C_TooltipInfo.GetItemByID then
		local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
		if ok and data and data.lines then
			for _, l in ipairs(data.lines) do table.insert(lines, l.leftText or "") end
		end
	end
	return lines
end
function ns.RecipeReqLevel(id, bag, slot)
	ns.db.recipeLevel = ns.db.recipeLevel or {}
	local lv, src
	if bag and slot and ns.TipLines then lv, src = ReqLevelFromLines(ns.TipLines(bag, slot)), "tooltip" end
	if not lv or lv == 0 then
		local l2 = ReqLevelFromLines(TipLinesById(id))
		if l2 and (not lv or l2 > lv) then lv, src = l2, "tooltip (by id)" end
	end
	local own = select(5, ns.GetItemInfo(id))
	if own and own > (lv or 0) then lv, src = own, "item level req" end
	if lv and lv > 0 then
		ns.db.recipeLevel[id] = lv
	elseif ns.db.recipeLevel[id] then
		lv, src = ns.db.recipeLevel[id], "remembered"
	end
	return lv, src
end

-- A recipe this character will learn itself but can't use before its next training level (the next
-- even level, when you're back in town anyway; Bob: level 16 keeps a level 17 pattern, banks 18+).
-- Unknown level = stays.
function ns.RecipeForLater(id, bag, slot)
	if not ns.RecipeInfo then return false end
	local prof, craft = ns.RecipeInfo(id)
	if not prof or prof == "?" then return false end
	local c = ns.db.chars[ns.charKey]
	local req = ns.RecipeReqLevel(id, bag, slot)
	-- you train at even levels: anything you can only use from your next even level on can wait in the
	-- bank until you're back in town then (level 14 or 15 -> keep up to 15, level 16 -> keep up to 17)
	if not req or not c or not c.level or req <= math.floor(c.level / 2) * 2 + 1 then return false end
	for _, n in ipairs(ns.RecipeOwnNeeders(prof, craft, id)) do
		if n.key == ns.charKey then return true, req end
	end
	return false
end

-- Waylaid Crates (ns.CrateVerdict, Mail.lua), shared by every bank button: bag crates first, then
-- bank ones. Returns per stack ("bag:slot") the verdicts of the crates in it, and the bundle mats that
-- crates you fill here still need from the bank. Verdicts: here (fill now), wait (you'll fill it
-- yourself later: lives in the bank), alt / friend (mail), sell.
local function CratePlan(hold, inBags)
	local crateWhy, crateMats = {}, {}
	if not ns.CrateVerdicts then return crateWhy, crateMats end
	hold = hold or ns.db.settings.hold or {}
	if not inBags then
		inBags = {}
		for _, st in ipairs(Stacks(ns.BagList())) do inBags[st.id] = (inBags[st.id] or 0) + st.count end
	end
	local cs = {}
	for _, st in ipairs(Stacks(ns.BagList())) do if ns.CRATES[st.id] and not hold[st.id] then table.insert(cs, st) end end
	if ns.IsBankOpen and ns.IsBankOpen() then
		for _, st in ipairs(Stacks(ns.BankList())) do if ns.CRATES[st.id] and not hold[st.id] then table.insert(cs, st) end end
	end
	for _, v in ipairs(ns.CrateVerdicts(cs)) do
		local st = v.st
		if v.verdict == "here" and v.opt then crateMats[v.opt[1]] = (crateMats[v.opt[1]] or 0) + v.opt[2] end
		local short = v.to and v.to:match("^[^%-]+") or nil
		local why = ({ here = "fill here", alt = "mail to " .. tostring(short), friend = "mail to " .. tostring(short), sell = "to sell", wait = "fill it later" })[v.verdict]
		local k = st.bag .. ":" .. st.slot
		crateWhy[k] = crateWhy[k] or {}
		table.insert(crateWhy[k], { verdict = v.verdict, why = why })
	end
	for id, n in pairs(crateMats) do crateMats[id] = n - (inBags[id] or 0) end
	return crateWhy, crateMats
end
-- a stack of crates that all wait for you to fill them later
local function CratesWait(crateWhy, st)
	local list = crateWhy[st.bag .. ":" .. st.slot]
	if not list then return false end
	for _, v in ipairs(list) do if v.verdict ~= "wait" then return false end end
	return true
end

-- items you unticked in the Deposit list: they stay in your bags (both Deposit buttons)
local function NoDeposit()
	ns.db.settings.noDeposit = ns.db.settings.noDeposit or {}
	return ns.db.settings.noDeposit
end
ns.NoDeposit = NoDeposit

-- Deposit keeps selected work on hand (legacy nil = all; explicitly empty = none)
function ns.PlanDeposit()
	local focus = Focus()
	local need, a = NeedNow(focus)
	local spare = SellSpare(a)
	local soldBy, friend = SpareLeaves(a)
	for id in pairs(spare) do if not soldBy[id] and not friend[id] then spare[id] = nil end end
	for id, n in pairs(CraftNeed(a, focus)) do need[id] = (need[id] or 0) + n end
	for id, n in pairs(SkillNeed(focus)) do need[id] = (need[id] or 0) + n end
	for id, n in pairs(GoldNeed(a, focus)) do need[id] = math.max(need[id] or 0, n) end
	local kept, moves = {}, {}
	local crateWhy = CratePlan()
	local skip = NoDeposit()
	for _, st in ipairs(Stacks(ns.BagList())) do
		local id = st.id
		local de=ns.DisenchantVerdict(id,st.bag,st.slot)
		if skip[id] then
			-- you chose to keep it in your bags
		elseif CratesWait(crateWhy, st)
			or (de and de.bank == true)
			or ns.RecipeForLater(id, st.bag, st.slot) or (ns.ScrollVerdict and ns.ScrollVerdict(id, st.bag, st.slot) == "later")
			or (ns.LockboxVerdict and not ns.MageScroll(id) and ns.LockboxVerdict(id, st.bag, st.slot) == "later") then
			table.insert(moves, { from = st, id = id, count = st.count, toBank = true })
		elseif not de and not TOOLS[id] and not ns.KeepDrink(id) and not spare[id] and not ns.CRATES[id] and ns.IsMaterialItem(id) and a.relevant(id) then
			local want = need[id] or 0
			if (kept[id] or 0) < want then
				kept[id] = (kept[id] or 0) + st.count
			else
				table.insert(moves, { from = st, id = id, count = st.count, toBank = true })
			end
		end
	end
	return moves
end

-- "Deposit all": every profession material in your bags goes to the bank, even what you need for
-- leveling or would sell (for when you're not doing professions right now). Tools and your drinks stay.
function ns.PlanDepositAll()
	local moves = {}
	local crateWhy = CratePlan()
	for _, st in ipairs(Stacks(ns.BagList())) do
		local id = st.id
		local info = C_Container.GetContainerItemInfo(st.bag, st.slot)
		local de=ns.DisenchantVerdict(id,st.bag,st.slot)
		if not NoDeposit()[id] and ((de and (de.bank or de.action=="mail" or de.action=="here")) or CratesWait(crateWhy, st) or ns.RecipeForLater(id, st.bag, st.slot) or (ns.ScrollVerdict and ns.ScrollVerdict(id, st.bag, st.slot) == "later")
			or (ns.LockboxVerdict and not ns.MageScroll(id) and ns.LockboxVerdict(id, st.bag, st.slot) == "later") or (not de and not TOOLS[id] and not ns.ToolKeep(id) and not ns.KeepDrink(id) and not ns.CRATES[id] and ns.IsMaterialItem(id))) and not (info and info.isLocked) then
			table.insert(moves, { from = st, id = id, count = st.count, toBank = true })
		end
	end
	return moves
end

ns.NeedNow, ns.CraftNeed, ns.SkillNeed = NeedNow, CraftNeed, SkillNeed
ns.GoldNeed, ns.Stacks, ns.GetFree = GoldNeed, Stacks, GetFree

-- Why is each material in your bags staying there? Same rules as Deposit, in words.
-- Returns { {id=, count=, why=, tag=} } for every material in this character's bags.
function ns.BagReasons()
	local a = ns.Analyze()
	local selling = ns.SellingReserve()
	local focus = Focus()
	local now = NeedNow(focus)
	local skill, skillWhy = SkillNeed(focus)
	local craft, gold = CraftNeed(a, focus), GoldNeed(a, focus)
	local kind = {}
	for _, s in ipairs(a.surplus) do kind[s.id] = s end
	local soldBy, friend = SpareLeaves(a)
	local hold = ns.db.settings.hold or {}
	local deposit = {}
	for _, m in ipairs(ns.PlanDeposit()) do deposit[m.id] = (deposit[m.id] or 0) + m.count end
	local total, gearReasons = {}, {}
	for _, st in ipairs(Stacks(ns.BagList())) do
		total[st.id] = (total[st.id] or 0) + st.count
		local de=ns.DisenchantVerdict(st.id,st.bag,st.slot)
		if de then
			gearReasons[st.id]=gearReasons[st.id] or {}
			gearReasons[st.id][de.why]=true
		end
	end
	local out = {}
	for id, n in pairs(total) do
		local why, tag
		if ns.ToolKeep(id) then why, tag = "profession tool, always kept", "keep"
		elseif ns.KeepLure(id) then why, tag = "fishing lure: kept for fishing", "keep"
		elseif ns.KeepDrink(id) then why, tag = "your drink: kept until you can use the next one up", "keep"
		elseif NoDeposit()[id] and ns.IsMaterialItem(id) then why, tag = "you unticked it in the Deposit list: stays in your bags", "keep"
		elseif gearReasons[id] then
			local reasons={} for text in pairs(gearReasons[id]) do reasons[#reasons+1]=text end table.sort(reasons)
			why,tag=table.concat(reasons,"; "),"keep"
			if deposit[id] and deposit[id]>=n then why,tag="Deposit: bank verified gear for later enchanter review; "..why,"bank" end
		elseif selling[id] then why, tag = "surplus reserved for your selling character: " .. selling[id].to .. " (Mail mats)", "mail"
		elseif not ns.IsMaterialItem(id) then why = nil
		elseif hold[id] then why, tag = "on your hold list (/cc unhold or right-click it on the Sell tab)", "hold"
		elseif deposit[id] and deposit[id] >= n then
			local s = kind[id]
			if s and s.kind == "hold" and s.future and s.future.use then
				local u = s.future.use
				local src = ns.HoldSourceText and ns.HoldSourceText(u)
				why = "held for " .. (u.rec and u.rec.name or "a recipe") .. " (" .. (u.name or "your character") .. " hasn't learned it): Deposit keeps it in the bank till then"
					.. (src and (". Get the recipe: " .. src) or "")
			elseif focus and not next(focus) then
				why = "you're not leveling a profession right now (all unmarked): Deposit puts it in the bank"
			elseif focus then
				local names = {}
				for p in pairs(focus) do table.insert(names, p) end
				table.sort(names)
				why = "not needed for " .. table.concat(names, " / ") .. " (what you're leveling): Deposit puts it in the bank"
			else
				why = "not needed now: Deposit puts it in the bank"
			end
			tag = "bank"
		elseif not a.relevant(id) then
			local sp = ns.SellPlan and ns.SellPlan()[id]
			if sp then why, tag = "nobody gets it by mail: " .. (ns.SellWhere(id) == "vendor" and "the vendor's 'sell spare' button sells it" or "Post my sell list (AH) sells it") .. " (" .. (sp.why or "") .. ")", "sell"
			elseif ns.GoldMat(id) then why, tag = ns.GoldMatWhy(id) .. ". Mail mats sends it there", "mail"
			else why, tag = "not for this character's professions: Mail mats sends it to the character or friend who needs it", "mail" end
		elseif now[id] then
			local via
			for _, u in ipairs(a.need[id] and a.need[id].uses or {}) do if u.soon and u.via then via = u.via break end end
			local n = 1
			for _, u in ipairs(a.need[id] and a.need[id].uses or {}) do if u.soon and u.key == ns.charKey then n = math.max(n, ns.StepsAhead(ns.charKey, u.prof)) end end
			local steps = "your " .. ns.StepsLabel(n)
			why = via and ("you make " .. ns.ItemName(via) .. " from it, for " .. steps) or ("needed for " .. steps)
			tag = "now"
		elseif skill[id] then why, tag = "for " .. (skillWhy[id] or "a skill-up recipe") .. ", a skill-up you can make now", "craft"
		elseif craft[id] then why, tag = "craft it into something worth more (Sell tab tip)", "craft"
		elseif gold[id] then why, tag = "for a 'Make gold' craft in the crafting panel", "craft"
		elseif a.need[id] then
			local reason
			for _, u in ipairs(a.need[id].uses) do if u.reason then reason = u.reason break end end
			why, tag = reason and ("conversion reserve: " .. reason) or "reserve for later guide steps or an alternative route", "keep"
		elseif ns.GoldMat(id) then why, tag = ns.GoldMatWhy(id), "keep"
		elseif friend[id] and kind[id] and SELL_KINDS[kind[id].kind] then why, tag = "spare: a friend needs " .. friend[id] .. " for leveling, Mail mats sends it", "mail"
		elseif soldBy[id] == "vendor" then why, tag = "spare: the vendor's 'sell spare' button sells it (the AH pays less)", "vendor"
		elseif soldBy[id] == "ah" then why, tag = "spare: Post my sell list (AH) posts it", "sell"
		else why, tag = "kept (no rule moves it)", "keep" end
		if why then
			if deposit[id] and deposit[id] < n then why = why .. " (" .. deposit[id] .. " extra go to the bank)" end
			table.insert(out, { id = id, count = n, why = why, tag = tag })
		end
	end
	table.sort(out, function(x, y) if x.tag ~= y.tag then return x.tag < y.tag end return ns.ItemName(x.id) < ns.ItemName(y.id) end)
	return out
end

-- AH or vendor for something you're selling: the AH when it nets more than the vendor pays (or the
-- vendor pays nothing), else the vendor
function ns.SellWhere(id)
	local de = ns.DisenchantVerdict(id)
	if de then return "keep" end
	local v = ns.VendorPrice(id) or 0
	if v <= 0 then return "ah" end
	-- rule 8: two expired auctions since it last sold: the vendor takes it
	if ns.Strikes and ns.Strikes(id) >= (ns.STRIKES or 2) then return "vendor" end
	local p = ns.Price(id)
	if not p then return (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) and "vendor" or "ah" end
	local net = ns.NetSale(id, p) or 0
	-- rule 7: when the AH pays less than ~5 silver per stack more than the vendor, it's not worth the
	-- deposit and the wait
	local stack = select(8, ns.GetItemInfo(id))
	stack = (type(stack) == "number" and stack > 0) and stack or 1
	if (net - v) * stack < ns.CHEAP_PER_STACK then return "vendor" end
	return "ah"
end
ns.CHEAP_PER_STACK = 500   -- copper

-- spare mats in bags that are worth more at a vendor than on the AH: whole stacks only
function ns.VendorSellList(extra, raw, mailState)
	local a = ns.Analyze()
	local spare = {}
	for _, s in ipairs(a.surplus) do
		if a.relevant(s.id) and (s.kind == "vendor" or ((s.kind == "ah" or s.kind == "vendor_or_ah" or s.kind == "noprice") and ns.SellWhere(s.id) == "vendor")) then
			-- rule 5: what friends need for leveling is mailed, not vendored
			local n = s.count - (ns.FriendNeed and ns.FriendNeed(s.id) or 0)
			if n > 0 then spare[s.id] = n end
		end
	end
	local hold = ns.db.settings.hold or {}
	-- anything the plan says to sell (mats nobody gets, lockboxes / recipes / crates / scrolls nobody
	-- can use) that a vendor pays more for than the AH
	if ns.SellPlan then
		for id, e in pairs(ns.SellPlan(extra, true, mailState)) do
			if ns.SellWhere(id) == "vendor" then spare[id] = math.max(spare[id] or 0, e.n) end
		end
	end
	-- rule 8 / 11: your crafted goods that expired twice: gear goes to your enchanter (Mail mats), the
	-- rest to the vendor
	local function struck(id)
		if id and not hold[id] and ns.Strikes and ns.Strikes(id) >= (ns.STRIKES or 2) and (ns.VendorPrice(id) or 0) > 0
			and not ns.DisenchantVerdict(id) and not (a.need and a.need[id]) then
			spare[id] = math.huge
		end
	end
	for _, r in pairs(ns.SellingRecipes("vendor")) do
		for _, rec in pairs(r.list or {}) do struck(rec.out) end
	end
	-- and any other gear you posted that expired twice (drops, bought items): Mail says "vendor it"
	for id in pairs(ns.SalesStore and ns.SalesStore() or {}) do
		if type(id) == "number" and ns.DisenchantGear(id) then struck(id) end
	end
	-- extra vendor reagents: never the ones this character is about to craft with (the vendor button
	-- just bought them for that)
	do
		local craft, skill, gold = CraftNeed(a), SkillNeed(), GoldNeed(a)
		for id, n in pairs(spare) do
			if ns.VENDOR_REAGENTS[id] and a.relevant(id) then spare[id] = math.max(0, n - (skill[id] or 0) - math.max(craft[id] or 0, gold[id] or 0)) end
		end
	end
	local list, used = {}, {}
	local all = Stacks(ns.BagList())
	for _, st in ipairs(extra or {}) do table.insert(all, st) end
	local budget=ns.DispositionBudget(extra,mailState)
	if budget then for id,n in pairs(spare) do spare[id]=math.min(n,budget[id] or 0) end end
	if not raw then
		local total = {}
		for _, st in ipairs(all) do total[st.id] = (total[st.id] or 0) + st.count end
		for id, e in pairs(ns.SellingReserve(extra)) do spare[id] = math.max(0, math.min(spare[id] or 0, total[id] or 0) - e.n) end
	end
	for _, st in ipairs(all) do
		local id = st.id
		local n = math.min(st.count, (spare[id] or 0) - (used[id] or 0))
		if n > 0 and (raw or n == st.count) and not ns.DisenchantVerdict(id, st.bag, st.slot) and not hold[id] and not ns.GoldMat(id) and not ns.ToolKeep(id) and not ns.KeepDrink(id) then
			used[id] = (used[id] or 0) + n
			table.insert(list, {id=id, bag=st.bag, slot=st.slot, count=n})
		end
	end
	return list
end

-- How much of some bank stacks the selling panels would really take, with those stacks counted as if
-- they were in your bags: Post my sell list a quantity (minus what's already in your bags), the vendor
-- button whole stacks. Withdraw and Clear out both ask this, so nothing comes out "to sell" that the
-- AH panel or the vendor button then leaves alone (Bob's silk bug, 2026-12-09).
-- Returns sellQty[id] (AH), vendorKeys["bag:slot"], sellIds[id] = "ah" | "vendor".
local function SaleTakes(cands, inBags)
	local sellQty, vendorKeys, sellIds = {}, {}, {}
	if #cands == 0 then return sellQty, vendorKeys, sellIds end
	local candKey = {}
	for _, c in ipairs(cands) do candKey[c.bag .. ":" .. c.slot] = true end
	local ok1, plist = ns.TryPlan("Post list", ns.PostList, cands)
	if not ok1 then error(plist, 0) end
	for _, p in ipairs(plist) do
		local q = p.qty - (inBags[p.id] or 0)
		if q > 0 then sellIds[p.id] = "ah" sellQty[p.id] = q end
	end
	local ok2, vlist = ns.TryPlan("Vendor list", ns.VendorSellList, cands)
	if not ok2 then error(vlist, 0) end
	for _, st in ipairs(vlist) do
		if st.bag and candKey[st.bag .. ":" .. st.slot] then vendorKeys[st.bag .. ":" .. st.slot] = true sellIds[st.id] = sellIds[st.id] or "vendor" end
	end
	return sellQty, vendorKeys, sellIds
end
ns.SaleTakes = SaleTakes

-- prof: a profession, "all", or nil for the auction house buy list's choice
function ns.PlanWithdraw(prof)
	local sellingKey=ns.SellingTarget()
	local sellingOn=sellingKey and sellingKey~=ns.charKey and ((ns.db.settings.selling or {}).ah==true or (ns.db.settings.selling or {}).vendor==true)
	local only
	if prof == "all" then only = nil
	elseif prof then only = prof
	else only = ns.BuyFocus and ns.BuyFocus() end
	if type(only) == "table" and not next(only) then return {} end
	local function ProfMaterial(id)
		if not only then return true end
		if not ns.ProfItems then return false end
		if type(only) ~= "table" then return ns.ProfItems(only)[id] end
		for p in pairs(only) do if ns.ProfItems(p)[id] then return true end end
		return false
	end
	local need, a = NeedNow(only)
	local spare = SellSpare(a)
	local craft = CraftNeed(a, only)
	for id, n in pairs((SkillNeed(only))) do need[id] = (need[id] or 0) + n end
	-- "Make gold" crafts: the larger of this and the craft-to-sell tips (they often overlap)
	for id, n in pairs(GoldNeed(a, only)) do
		local cur = (need[id] or 0) + (craft[id] or 0)
		if n > cur then craft[id] = (craft[id] or 0) + (n - cur) end
	end
	local inBags = {}
	for _, st in ipairs(Stacks(ns.BagList())) do inBags[st.id] = (inBags[st.id] or 0) + st.count end
	local got, moves, sellCands = {}, {}, {}
	local crateWhy, crateMats = CratePlan(nil, inBags)
	for _, st in ipairs(Stacks(ns.BankList())) do
		local id = st.id
		-- recipes this character will learn and can use before its next even level come out with their
		-- profession's button (or All); ones for later wait in the bank
		-- Waylaid Crates you can fill now come out with All, and so does their bundle
		if (not only or only == "all") and not got[id] then
			local list = crateWhy[st.bag .. ":" .. st.slot]
			local here = false
			for _, v in ipairs(list or {}) do if v.verdict == "here" then here = true end end
			if here then
				table.insert(moves, { from = st, id = id, count = st.count, why = "crate", whyText = "fill here" })
				got[id] = st.count
				st.taken = true
			elseif (crateMats[id] or 0) > 0 then
				crateMats[id] = crateMats[id] - st.count
				table.insert(moves, { from = st, id = id, count = st.count, why = "crate", whyText = "for a crate" })
				got[id] = (got[id] or 0) + st.count
				st.taken = true
			end
		end
		-- mage scrolls this mage can use now come out with All
		if not only or only == "all" then
			local v = ns.ScrollVerdict and ns.ScrollVerdict(id, st.bag, st.slot)
			if v == "here" and not got[id] then
				table.insert(moves, { from = st, id = id, count = st.count, why = "learn", whyText = "to use" })
				got[id] = st.count
			end
		end
		local rprof, rcraft
		if ns.RecipeInfo then rprof, rcraft = ns.RecipeInfo(id) end
		if rprof and rprof ~= "?" and Is(only, rprof) and ns.RecipeReqLevel(id, st.bag, st.slot) and not ns.RecipeForLater(id, st.bag, st.slot) then
			for _, n in ipairs(ns.RecipeOwnNeeders(rprof, rcraft, id)) do
				if n.key == ns.charKey and not got[id] then
					table.insert(moves, { from = st, id = id, count = st.count, why = "learn" })
					got[id] = st.count
				end
			end
		end
		local de = ns.DisenchantVerdict(id, st.bag, st.slot)
		if de and Is(only, "Enchanting") and not st.taken then
			if de.action == "mail" or de.action == "here" then
				table.insert(moves, {from=st, id=id, count=st.count, why="mail", whyText=de.why})
				got[id], st.taken = (got[id] or 0)+st.count, true
			end
		end
		local missing = (need[id] or 0) + (craft[id] or 0) - (inBags[id] or 0) - (got[id] or 0)
		if st.taken then
			-- already coming out (crate / bundle)
		elseif missing > 0 then
			table.insert(moves, { from = st, id = id, count = st.count, why = (need[id] or 0) > (inBags[id] or 0) + (got[id] or 0) and "level" or "craft" })
			got[id] = (got[id] or 0) + st.count
		elseif (spare[id] or sellingOn) and not TOOLS[id] and not ns.KeepDrink(id) and not (ns.db.settings.hold or {})[id]
			and ProfMaterial(id) then
			-- only whole stacks that fit inside the spare amount, so nothing you need gets pulled for selling;
			-- a profession's button only pulls spares of that profession's own mats
			local taken = got[id] or 0
			if sellingOn or taken + st.count <= spare[id] then
				table.insert(sellCands, { id = id, count = st.count, bag = st.bag, slot = st.slot, st = st })
				got[id] = taken + st.count
			end
		end
	end
	-- spares come out only when Post my sell list or the vendor button really sells them (the same
	-- check Clear out makes); anything else stays in the bank
	local sellQty, vendorKeys = SaleTakes(sellCands, inBags)
	local sellingSlots={}
	if sellingOn then
		for _,mail in ipairs(ns.PlanMail(sellCands)) do if mail.selling then
			for _,it in ipairs(mail.items) do sellingSlots[it.bag .. ":" .. it.slot]=mail.to end
		end end
	end
	for _, c in ipairs(sellCands) do
		if sellingSlots[c.bag .. ":" .. c.slot] then
			table.insert(moves,{from=c.st,id=c.id,count=c.count,why="mail",whyText="mail surplus to " .. sellingSlots[c.bag .. ":" .. c.slot]})
		elseif vendorKeys[c.bag .. ":" .. c.slot] then
			table.insert(moves, { from = c.st, id = c.id, count = c.count, why = "sell", whyText = "to vendor" })
		elseif (sellQty[c.id] or 0) > 0 then
			sellQty[c.id] = sellQty[c.id] - c.count
			table.insert(moves, { from = c.st, id = c.id, count = c.count, why = "sell", whyText = "to sell (AH)" })
		end
	end
	return moves
end

-- "Clear out": everything in the bank this character doesn't need for any of its own professions
-- (leveling the whole route, skill-ups, its crafts to sell), to mail away, post or vendor in one go.
-- Held items, tools and your drinks stay. Whole stacks only.
function ns.PlanClearOut()
	local a = ns.Analyze()
	local selling = ns.SellingReserve(Stacks(ns.BankList()))
	local me = ns.charKey
	local keep = {}
	local need = ns.BuildStockDemand and ns.BuildStockDemand() or a.need
	for id, n in pairs(need) do
		for _, u in ipairs(n.uses) do if u.key == me then keep[id] = (keep[id] or 0) + u.amount end end
	end
	for id, n in pairs(CraftNeed(a)) do keep[id] = (keep[id] or 0) + n end
	for id, n in pairs((SkillNeed())) do keep[id] = (keep[id] or 0) + n end
	for id, n in pairs(GoldNeed(a)) do keep[id] = math.max(keep[id] or 0, n) end
	local held = {}
	for _, s in ipairs(a.surplus or {}) do if s.kind == "hold" then held[s.id] = true end end
	local hold = ns.db.settings.hold or {}
	local inBags = {}
	for _, st in ipairs(Stacks(ns.BagList())) do inBags[st.id] = (inBags[st.id] or 0) + st.count end
	local left = {}
	for id, n in pairs(keep) do left[id] = n - (inBags[id] or 0) end
	local moves = {}
	local crateWhy, crateMats = CratePlan(hold, inBags)
	-- materials this character doesn't need come out only for a job another panel really does: "mail to
	-- <name>" when Mail mats would send them (the same plan, with these stacks counted as in your bags),
	-- "to sell" when Post my sell list or the vendor button would sell them. Anything else stays, and the
	-- dialog says why (ns.clearStays).
	local cands, candKey = {}, {}
	do
		local left2 = {}
		for id, n in pairs(left) do left2[id] = n end
		for _, st in ipairs(Stacks(ns.BankList())) do
			local id = st.id
			if ns.IsMaterialItem(id) and not TOOLS[id] and not ns.KeepDrink(id) and not hold[id] and not held[id]
				and not ns.CRATES[id] and not (ns.MageScroll and ns.MageScroll(id)) and not (crateMats[id] and crateMats[id] > 0) then
				if (left2[id] or 0) > 0 then left2[id] = left2[id] - st.count
				else
					local c = { id = id, count = st.count, bag = st.bag, slot = st.slot }
					table.insert(cands, c)
					candKey[st.bag .. ":" .. st.slot] = true
				end
			end
		end
	end
	local mailTo, sellIds, sellQty, vendorKeys, staleOut = {}, {}, {}, {}, {}
	ns.clearStays = {}
	if #cands > 0 then
		if ns.PlanMail then
			local saved = { ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept }
			local ok, mails = ns.TryPlan("Mail plan", ns.PlanMail, cands)
			ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept = saved[1], saved[2], saved[3]
			if not ok then error(mails, 0) end
			for _, m in ipairs(mails) do
				for _, it in ipairs(m.items) do mailTo[it.id] = mailTo[it.id] or (m.to and m.to:match("^[^%-]+")) end
			end
		end
		-- how much each panel would really take (SaleTakes, shared with Withdraw)
		sellQty, vendorKeys, sellIds = SaleTakes(cands, inBags)
		local kinds = {}
		for _, sp in ipairs(a.surplus or {}) do kinds[sp.id] = sp end
		for _, c in ipairs(cands) do
			-- rule 9: stale stock (untouched 30+ days, nobody of yours needs it) comes out to sell or give
			if not mailTo[c.id] and not sellIds[c.id] and ns.IsStale and ns.IsStale(c.id) then
				ns.StaleSell()[c.id] = true
				staleOut[c.id] = true
			end
		end
		for _, c in ipairs(cands) do
			if not mailTo[c.id] and not sellIds[c.id] and not staleOut[c.id] then
				local n = a.need and a.need[c.id]
				local sp = kinds[c.id]
				local why
				if ns.GoldMat(c.id) then why = ns.GoldMatWhy(c.id)
				elseif sp and sp.kind == "craft" then why = "worth more crafted (Sell tab)"
				elseif n and a.relevant(c.id) then why = "your characters still need it for leveling"
				elseif ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[c.id] and ns.AccountUser(c.id) then 
					local key, _, what = ns.AccountUser(c.id)
					if key == me then why = "you use it for " .. tostring(what) .. " (up to " .. ns.VENDOR_STACKS_KEPT .. " stacks stay)"
					else why = (ns.CharMailName(key) or "an alt") .. " uses it for " .. tostring(what) .. " (vendor mats aren't mailed)" end
				elseif not (ns.Price(c.id) or (ns.VendorPrice(c.id) or 0) > 0) then why = "no AH or vendor price known yet"
				else why = "nothing would mail or sell it" end
				ns.clearStays[c.id] = why
			end
		end
	end
	for _, st in ipairs(Stacks(ns.BankList())) do
		local id = st.id
		local lock = not hold[id] and ns.LockboxSkill and ns.LockboxSkill(id, st.bag, st.slot)
		local rprof, rcraft
		if not hold[id] and ns.RecipeInfo then rprof, rcraft = ns.RecipeInfo(id) end
		local de = ns.DisenchantVerdict(id, st.bag, st.slot)
		if de then
			if de.action == "mail" or de.action == "here" then
				table.insert(moves, {from=st, id=id, count=st.count, why="mail", whyText=de.why})
			else ns.clearStays[id] = de.why end
		elseif rprof and ns.RecipeVerdict then

			-- recipes (ns.RecipeVerdict): learn here now, mail to the character / friend who needs it, or
			-- sell once friends were asked; ones for later and ones still being asked about stay
			local v, to = ns.RecipeVerdict(id, st.bag, st.slot)
			if v == "here" then table.insert(moves, { from = st, id = id, count = st.count, why = "learn" })
			elseif v == "alt" or v == "friend" then table.insert(moves, { from = st, id = id, count = st.count, why = "mail", whyText = "mail to " .. tostring(to and to:match("^[^%-]+")) })
			elseif v == "sell" then table.insert(moves, { from = st, id = id, count = st.count, why = selling[id] and "mail" or "sell", whyText=selling[id] and ("mail surplus to " .. selling[id].to) or nil }) end
		elseif lock and not (ns.MageScroll and ns.MageScroll(id)) and ns.LockboxVerdict then
			local v, to = ns.LockboxVerdict(id, st.bag, st.slot)
			if v == "here" then table.insert(moves, { from = st, id = id, count = st.count, why = "open" })
			elseif v == "alt" or v == "friend" then table.insert(moves, { from = st, id = id, count = st.count, why = "rogue" })
			elseif v == "sell" then table.insert(moves, { from = st, id = id, count = st.count, why = "sell" }) end
		elseif not hold[id] and ns.MageScroll and ns.MageScroll(id, st.bag, st.slot) then
			-- mage scrolls: out for another mage or to sell; this mage's stay (All withdraws usable ones)
			local v, to = ns.ScrollVerdict(id, st.bag, st.slot)
			if v == "alt" or v == "friend" then
				table.insert(moves, { from = st, id = id, count = st.count, why = "mail", whyText = "mail to " .. tostring(to and to:match("^[^%-]+")) })
			elseif v == "sell" then
				table.insert(moves, { from = st, id = id, count = st.count, why = selling[id] and "mail" or "sell", whyText = selling[id] and ("mail surplus to " .. selling[id].to) or "to sell" })
			end
		elseif crateWhy[st.bag .. ":" .. st.slot] then
			-- a stack moves as a whole: it comes out when any crate in it has somewhere to go
			local out
			for _, v in ipairs(crateWhy[st.bag .. ":" .. st.slot]) do if v.verdict ~= "wait" and not out then out = v end end
			if out then table.insert(moves, { from = st, id = id, count = st.count, why = "crate", whyText = out.why }) end
		elseif (crateMats[id] or 0) > 0 and not hold[id] then
			crateMats[id] = crateMats[id] - st.count
			table.insert(moves, { from = st, id = id, count = st.count, why = "crate", whyText = "for a crate" })
		elseif candKey[st.bag .. ":" .. st.slot] then
			if mailTo[id] then
				table.insert(moves, { from = st, id = id, count = st.count, why = "mail", whyText = "mail to " .. mailTo[id] })
			elseif staleOut[id] then
				table.insert(moves, { from = st, id = id, count = st.count, why = "sell", whyText = "stale: sell or give" })
			elseif vendorKeys[st.bag .. ":" .. st.slot] then
				table.insert(moves, { from = st, id = id, count = st.count, why = "sell", whyText = "to vendor" })
			elseif (sellQty[id] or 0) > 0 then
				sellQty[id] = sellQty[id] - st.count
				table.insert(moves, { from = st, id = id, count = st.count, why = "sell", whyText = "to sell (AH)" })
			elseif sellIds[id] then
				ns.clearStays[id] = "kept on hand (a couple of stacks of vendor mats stay in the bank)"
			end
		end
	end
	-- everything else that stays gets its reason too, so a full bank is never a mystery. Things that
	-- aren't profession materials (gear, quest items, food, bags) are only counted.
	local out, kinds = {}, {}
	for _, m in ipairs(moves) do out[m.from.bag .. ":" .. m.from.slot] = true end
	for _, s in ipairs(a.surplus or {}) do kinds[s.id] = s end
	local crafts = CraftNeed(a)
	local _, skillWhy = SkillNeed()
	local gold = GoldNeed(a)
	ns.clearCount, ns.clearOther = {}, 0
	for _, st in ipairs(Stacks(ns.BankList())) do
		local id = st.id
		if not out[st.bag .. ":" .. st.slot] then
			local why = ns.clearStays[id]
			if not why then
				local s = kinds[id]
				local crate = crateWhy[st.bag .. ":" .. st.slot]
				if hold[id] then why = "on your hold list (/cc unhold)"
				elseif TOOLS[id] then why = "profession tool"
				elseif ns.KeepDrink(id) then why = "your drink"
				elseif crate then why = "crate you'll fill later"
				elseif ns.MageScroll and ns.MageScroll(id, st.bag, st.slot) then why = select(4, ns.ScrollVerdict(id, st.bag, st.slot))
				elseif ns.LockboxSkill and ns.LockboxSkill(id, st.bag, st.slot) then why = select(4, ns.LockboxVerdict(id, st.bag, st.slot))
				elseif ns.RecipeInfo and ns.RecipeInfo(id) then why = select(4, ns.RecipeVerdict(id, st.bag, st.slot))
				elseif ns.IsMaterialItem(id) then
					if s and s.kind == "hold" and s.future then
						local u = s.future.use
						why = (s.future.money and "makes gold: get the recipe " or "held for ") .. (u.rec.name or "a recipe") .. " (" .. u.prof .. ")" .. (s.future.money and "" or ", not learned yet")
					elseif crafts[id] or gold[id] then why = "to craft and sell: Withdraw selected gets it"
					elseif skillWhy[id] then why = "skill-up: " .. skillWhy[id]
					elseif need[id] then
						local u
						for _, x in ipairs(need[id].uses) do if x.key == me then u = u or x end end
						why = "for leveling" .. (u and (" " .. u.prof) or "")
					end
				end
			end
			if why then
				ns.clearStays[id] = why
				ns.clearCount[id] = (ns.clearCount[id] or 0) + st.count
			else ns.clearOther = ns.clearOther + 1 end
		end
	end
	return moves
end

-- run the queue: one stack at a time, re-checking every slot before touching it
local running
local function Run(moves, label, valid)
	if running then return end
	if InCombatLockdown() then ns.say("not in combat, sorry.") return end
	running = { moves = moves, i = 0, done = 0 }
	local function step()
		if not running then return end
		running.i = running.i + 1
		local m = running.moves[running.i]
		if not m then
			ns.say(label .. " done: moved " .. running.done .. " stacks.")
			running = nil
			ns.ScanBags()
			ns.ScanBank()
			return
		end
		if not ns.IsBankOpen() or InCombatLockdown() or (valid and not valid()) then
			ns.say(label .. " stopped (bank closed, combat or selection changed). Moved " .. running.done .. " stacks.")
			running = nil
			return
		end
		local id, count = ns.SlotItem(m.from.bag, m.from.slot)
		local info = C_Container.GetContainerItemInfo(m.from.bag, m.from.slot)
		if id == m.id and not (info and info.isLocked) then
			local bag, slot = GetFree(m.toBank and ns.BankList() or TargetBags(), id)
			if not bag then
				ns.say(label .. " stopped: no free " .. (m.toBank and "bank" or "bag") .. " slot. Moved " .. running.done .. " stacks.")
				running = nil
				return
			end
			ClearCursor()
			C_Container.PickupContainerItem(m.from.bag, m.from.slot)
			C_Container.PickupContainerItem(bag, slot)
			if CursorHasItem() then
				ClearCursor() -- put it back where it came from
				ns.say(label .. " stopped: couldn't place " .. ns.ItemName(id) .. ". Moved " .. running.done .. " stacks.")
				running = nil
				return
			end
			running.done = running.done + 1
		end
		C_Timer.After(MOVE_DELAY, step)
	end
	step()
end

StaticPopupDialogs["COWCRAFT_CONFIRM"] = {
	text = "%s",
	button1 = OKAY or "OK",
	button2 = CANCEL or "Cancel",
	OnAccept = function(self, data) if data and data.fn then data.fn() end end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

function ns.Confirm(text, fn)
	StaticPopup_Show("COWCRAFT_CONFIRM", text, nil, { fn = fn })
end

-- one row per item: total count moved, and (withdraw) why
local WHY = { level = "|cff40ff40for leveling|r", craft = "|cff9fd7ffto craft|r", sell = "|cffffd100to sell|r", mail = "|cffd0a0ffto mail away|r", open = "|cff40ff40to open|r", learn = "|cff40ff40to learn|r", rogue = "|cffd0a0fffor a rogue|r", crate = "|cffd0a0ffcrate to fill|r" }
local function Rows(moves, withWhy)
	local per, why, order, txt = {}, {}, {}, {}
	for _, m in ipairs(moves) do
		if not per[m.id] then per[m.id] = 0 table.insert(order, m.id) end
		per[m.id] = per[m.id] + m.count
		why[m.id] = why[m.id] or m.why
		if m.whyText and not txt[m.id] then txt[m.id] = "|cffd0a0ff" .. m.whyText .. "|r" end
	end
	local rows = {}
	for _, id in ipairs(order) do
		local cells = { ns.ItemCell(id), "x" .. per[id] }
		if withWhy then cells[3] = txt[id] or WHY[why[id]] or "" end
		table.insert(rows, { id = id, cells = cells })
	end
	return rows
end

-- Describe the same explicit set the planner uses, with each profession's own steps.
local function StepsNote(prof)
	local list = {}
	if type(prof) == "table" then
		for p in pairs(prof) do list[#list+1] = p end
		table.sort(list)
	elseif prof and prof ~= "all" then list = {prof}
	else list = ns.MyCraftProfs() end
	local parts = {}
	for _, p in ipairs(list) do parts[#parts+1] = p .. ": " .. ns.StepsLabel(ns.StepsAhead(ns.charKey, p)) end
	return #parts > 0 and table.concat(parts, ", ") or "none selected"
end
local function Selected()
	local f = Focus()
	if f then return f end
	f = {}
	for _, p in ipairs(ns.MyCraftProfs()) do f[p] = true end
	return f
end
local function SelectionStamp()
	local f, parts = Selected(), {ns.charKey}
	for _, p in ipairs(ns.MyCraftProfs()) do
		if f[p] then parts[#parts+1] = p .. ":" .. ns.StepsAhead(ns.charKey,p) .. ":" .. ns.RouteOf(ns.charKey,p) end
	end
	table.sort(parts)
	return table.concat(parts,"|")
end

-- Deposit list rows: x on each unticks it (stays in your bags from now on); unticked items in your
-- bags are listed under it with + to deposit them again. again() shows the list once more.
local function DepositRows(moves, again)
	local rows = Rows(moves)
	for _, r in ipairs(rows) do
		r.action = { text = "x", tip = "Don't deposit " .. ns.ItemName(r.id) .. ": it stays in your bags (also next time) until you tick it back with +.",
			fn = function() NoDeposit()[r.id] = true again() end }
	end
	local inBags = {}
	for _, st in ipairs(Stacks(ns.BagList())) do inBags[st.id] = (inBags[st.id] or 0) + st.count end
	local off = {}
	for id in pairs(NoDeposit()) do if inBags[id] then table.insert(off, id) end end
	table.sort(off, function(x, y) return ns.ItemName(x) < ns.ItemName(y) end)
	if #off > 0 then
		table.insert(rows, { noAction = true, cells = { "|cffa0a0a0Unticked, staying in your bags:|r", "" } })
		for _, id in ipairs(off) do
			table.insert(rows, { id = id, cells = { ns.ItemCell(id), "|cffa0a0a0x" .. inBags[id] .. "|r" },
				action = { text = "+", tip = "Deposit " .. ns.ItemName(id) .. " again when it's not needed.", fn = function() NoDeposit()[id] = nil again() end } })
		end
	end
	return rows
end

function ns.DoDeposit()
	local ok, moves = ns.TryPlan("Deposit plan", ns.PlanDeposit)
	if not ok then return end
	if #moves == 0 and not next(NoDeposit()) then ns.say("nothing to deposit: your bags only hold what you need now (or things to sell).") return end
	local focus = Focus()
	local names = {}
	for p in pairs(focus or {}) do table.insert(names, p) end
	table.sort(names)
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Box_02",
		title = "Deposit spare mats",
		sub = #moves .. " stack" .. (#moves == 1 and "" or "s") .. " go into your bank" .. (#names > 0 and (", keeping what " .. table.concat(names, " and ") .. " needs.") or "."),
		cols = { { "Item", 260 }, { "Amount", 80, "RIGHT" } },
		rows = DepositRows(moves, ns.DoDeposit),
		note = "Mats for the steps you picked (" .. StepsNote(Focus()) .. "), things to sell, fishing lures and anything you untick (x) stay in your bags. Whole stacks only; nothing is sold or deleted.",
		accept = #moves > 0 and "Deposit" or "OK",
		info = #moves == 0 or nil,
		onAccept = function() if #moves > 0 then Run(moves, "Deposit") end end,
	})
end

function ns.DoWithdraw(prof)
	if not ns.IsBankOpen() then ns.say("open the bank first.") return end
	local selected = type(prof) == "table"
	if selected and not next(prof) then ns.say("no professions selected: click a profession first.") return end
	local stamp = selected and SelectionStamp()
	local ok, moves = ns.TryPlan("Withdraw plan", ns.PlanWithdraw, prof)
	if not ok then return end
	if #moves == 0 then ns.say("nothing to withdraw: you already carry what you need, and nothing in the bank is marked to sell.") return end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue",
		title = "Withdraw for " .. (selected and "selected professions" or ((not prof or prof == "all") and "all professions" or (prof .. ", " .. ns.StepsLabel(ns.StepsAhead(ns.charKey, prof))))),
		sub = #moves .. " stack" .. (#moves == 1 and "" or "s") .. " come out of your bank.",
		cols = { { "Item", 220 }, { "Amount", 70, "RIGHT" }, { "Why", 100, "RIGHT" } },
		rows = Rows(moves, true),
		note = "For leveling: the steps you picked (" .. StepsNote(prof) .. "; the arrows under each profession and at the AH), learned or not yet, and skill-ups. To craft: crafts CowCraft suggests selling. To sell: spare mats marked for the AH.",
		accept = "Withdraw",
		onAccept = function()
			if selected and stamp ~= SelectionStamp() then ns.say("selection, character, route or steps changed: review Withdraw selected again.") return end
			Run(moves, "Withdraw", selected and function() return stamp == SelectionStamp() end or nil)
		end,
	})
end

-- the bank stacks Clear out leaves alone, one row per item with the reason
local function StaysRows(rows)
	local list = {}
	for id in pairs(ns.clearCount or {}) do table.insert(list, id) end
	table.sort(list, function(x, y)
		local a, b = ns.clearStays[x], ns.clearStays[y]
		if a ~= b then return a < b end
		return ns.ItemName(x) < ns.ItemName(y)
	end)
	if #list > 0 and #rows > 0 then table.insert(rows, { cells = { "|cffa0a0a0Staying in the bank:|r", "", "" } }) end
	for _, id in ipairs(list) do
		table.insert(rows, { id = id, cells = { ns.ItemCell(id), "x" .. ns.clearCount[id], "|cffa0a0a0" .. ns.clearStays[id] .. "|r" } })
	end
	return rows
end
function ns.DoClearOut()
	local ok, moves = ns.TryPlan("Clear out plan", ns.PlanClearOut)
	if not ok then return end
	local none = #moves == 0
	local other = (ns.clearOther or 0) > 0 and (" " .. ns.clearOther .. " more slot" .. (ns.clearOther == 1 and " holds" or "s hold") .. " things that aren't profession materials (gear, quest items, food, bags): CowCraft leaves those to you.") or ""
	local rows = StaysRows(Rows(moves, true))
	if none and #rows == 0 then ns.say("nothing to clear out: your bank has no profession materials." .. other) return end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Bag_08",
		title = none and "Nothing to clear out" or "Clear out the bank",
		sub = none and "Everything CowCraft handles in here has a reason to stay:"
			or (#moves .. " stack" .. (#moves == 1 and "" or "s") .. " this character doesn't need for any of its professions come out."),
		cols = { { "Item", 220 }, { "Amount", 60, "RIGHT" }, { "Why", 270, "RIGHT" } },
		rows = rows,
		note = (none and "" or "Then mail them (Mail mats at the mailbox), post them (AH panel) or sell to a vendor. ")
			.. "Held for a recipe: /cc holdfor soon, all or none sets which unlearned recipes keep mats." .. other,
		accept = none and "OK" or "Withdraw",
		info = none or nil,
		onAccept = function() if not none then Run(moves, "Clear out") end end,
	})
end

function ns.DoDepositAll()
	local ok, moves = ns.TryPlan("Deposit all plan", ns.PlanDepositAll)
	if not ok then return end
	if #moves == 0 and not next(NoDeposit()) then ns.say("nothing to deposit: no profession materials in your bags.") return end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Box_04",
		title = "Deposit all mats",
		sub = #moves .. " stack" .. (#moves == 1 and "" or "s") .. " of profession materials go into your bank, including what you need for leveling.",
		cols = { { "Item", 260 }, { "Amount", 80, "RIGHT" } },
		rows = DepositRows(moves, ns.DoDepositAll),
		note = "For when you're not crafting right now. Get them back later with Withdraw selected. Profession tools, fishing lures, your drinks and anything you untick (x) stay in your bags.",
		accept = #moves > 0 and "Deposit all" or "OK",
		info = #moves == 0 or nil,
		onAccept = function() if #moves > 0 then Run(moves, "Deposit all") end end,
	})
end

-- ---------------------------------------------------------------------------
-- Panel shown while the bank is open
-- ---------------------------------------------------------------------------

local panel
local function Button(parent, text, w, tip, fn)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 24)
	b:SetText(text)
	b:SetScript("OnClick", fn)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(text)
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function BuildPanel()
	panel = CreateFrame("Frame", "CowCraftBankPanel", UIParent, "BackdropTemplate")
	panel:SetSize(420, 84)
	local pos = ns.db.settings.bankPanel
	if pos then panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else panel:SetPoint("TOP", UIParent, "TOP", 0, -90) end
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
		ns.db.settings.bankPanel = { p, r, x, y }
	end)
	ns.MakeScalable(panel, "bank", function(f)
		local p, _, r, x, y = f:GetPoint()
		ns.db.settings.bankPanel = { p, r, x, y }
	end)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -8)
	title:SetText("CowCraft bank |cffa0a0a0" .. (ns.VERSION or "") .. "|r")
	panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status:SetPoint("TOPRIGHT", -10, -9)
	-- what's in your bags and why, as readable lines (hover for every reason)
	panel.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.info:SetPoint("TOPLEFT", 10, -26)
	panel.info:SetWidth(400)
	panel.info:SetJustifyH("LEFT")
	panel.info:SetSpacing(2)
	local why = CreateFrame("Button", nil, panel)
	why:SetPoint("TOPLEFT", panel.info, "TOPLEFT")
	why:SetPoint("BOTTOMRIGHT", panel.info, "BOTTOMRIGHT")
	why:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Why these mats stay in your bags")
		local list = ns.BagReasons()
		local n, nb = 0, 0
		for _, r in ipairs(list) do
			if r.tag ~= "bank" then
				n = n + 1
				if n <= 25 then GameTooltip:AddLine(ns.ItemName(r.id) .. " x" .. r.count .. ": |cffffd080" .. r.why .. "|r", 1, 1, 1, true) end
			end
		end
		if n == 0 then GameTooltip:AddLine("Nothing: every material in your bags goes to the bank.", 1, 1, 1, true) end
		if n > 25 then GameTooltip:AddLine("and " .. (n - 25) .. " more (/cc why)", 0.7, 0.7, 0.7) end
		for _, r in ipairs(list) do
			if r.tag == "bank" then
				if nb == 0 then GameTooltip:AddLine(" ") GameTooltip:AddLine("Going to the bank (Deposit):", 1, 0.82, 0) end
				nb = nb + 1
				if nb <= 15 then GameTooltip:AddLine(ns.ItemName(r.id) .. " x" .. r.count .. ": |cffa0a0a0" .. r.why .. "|r", 1, 1, 1, true) end
			end
		end
		GameTooltip:Show()
	end)
	why:SetScript("OnLeave", function() GameTooltip:Hide() end)

	panel.dep = Button(panel, "Deposit spare mats", 236,
		"Moves materials into the bank that the professions you're leveling don't need right now (the selected professions; all by default, none if you deselect every button). Things marked to sell on the AH stay in your bags. You'll see the list first.",
		ns.DoDeposit)
	panel.dep:SetPoint("TOPLEFT", panel.info, "BOTTOMLEFT", 0, -8)
	panel.depAll = Button(panel, "Deposit all mats", 160,
		"Puts every profession material in your bags into the bank, even what you need for leveling or would sell. For when you're not crafting right now: Withdraw selected gets them back. Tools and your drinks stay. You'll see the list first.",
		function() ns.DoDepositAll() end)
	panel.depAll:SetPoint("LEFT", panel.dep, "RIGHT", 4, 0)
	panel.wlabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	panel.wlabel:SetPoint("TOPLEFT", panel.dep, "BOTTOMLEFT", 0, -8)
	panel.wlabel:SetText("Select professions (click to toggle):")
	panel.wbtns = {}
	panel.withdraw = Button(panel, "Withdraw selected", 180,
		"Preview one combined withdrawal for the selected professions, using each profession's own steps. Selection alone never moves items. Includes their suggested crafts and eligible sale stock, as before.",
		function() ns.DoWithdraw(Selected()) end)
end

-- Selection-only profession buttons, plus Select all and the separate Clear out action.
-- under each profession's button: [<] next 5 steps [>], the same number as the AH panel's arrows
local COLS, BW, BH, SH = 3, 130, 22, 18
local CELL = BH + SH + 6
local function Stepper(b)
	local st = CreateFrame("Frame", nil, panel)
	st:SetSize(BW, SH)
	st:SetPoint("TOP", b, "BOTTOM", 0, -1)
	st.text = st:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	st.text:SetPoint("CENTER")
	local function Arrow(dir)
		local a = CreateFrame("Button", nil, st)
		a:SetSize(SH, SH)
		local tex = dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage"
		a:SetNormalTexture(tex .. "-Up") a:SetPushedTexture(tex .. "-Down") a:SetDisabledTexture(tex .. "-Disabled")
		a:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		a:SetPoint(dir < 0 and "LEFT" or "RIGHT", st, dir < 0 and "LEFT" or "RIGHT", 0, 0)
		a:SetScript("OnClick", function()
			local p = b.prof
			if not p or p == "all" or p == "clear" then return end
			ns.SetStepsAhead(ns.charKey, p, ns.StepsAhead(ns.charKey, p) + dir)
			ns.UpdateBankPanel()
		end)
		a:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(dir < 0 and "Fewer steps" or "More steps")
			GameTooltip:AddLine("How many guide steps of " .. (b.prof or "this profession") .. " this character works on, from the one it's on (1-" .. ns.MAX_STEPS .. "). Withdraw takes their mats out (learned or not yet), Deposit keeps them in your bags, and the vendor button buys their vials and thread. Same number as the arrows at the auction house.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		a:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return a
	end
	st.less, st.more = Arrow(-1), Arrow(1)
	b.stepper = st
end

local function WithdrawButton(i)
	local b = panel.wbtns[i]
	if b then return b end
	b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	b:SetSize(BW, BH)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetPoint("TOPLEFT", panel.wlabel, "BOTTOMLEFT", ((i - 1) % COLS) * (BW + 5), -4 - math.floor((i - 1) / COLS) * CELL)
	Stepper(b)
	b:SetScript("OnClick", function(self, button)
		local p = self.prof
		if p == "clear" then
			ns.DoClearOut()
		elseif p == "all" then
			for _, name in ipairs(ns.MyCraftProfs()) do SetFocus(name, true) end
		else
			SetFocus(p, not Selected()[p])
		end
		ns.UpdateBankPanel()
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		local p = self.prof
		if p == "clear" then
			GameTooltip:SetText("Clear out the bank")
			GameTooltip:AddLine("Takes out everything this character doesn't need for any of its professions (leveling to 300, skill-ups, crafts to sell), so you can mail it to whoever needs it, post it or vendor it in one go. Held items, tools and your drinks stay. You'll see the list first.", 1, 1, 1, true)
		elseif p == "all" then
			GameTooltip:SetText("Select all professions")
			GameTooltip:AddLine("Selects every crafting profession for this character. No items move until Withdraw selected is clicked and its preview confirmed. Clear out is a separate bank action.", 1, 1, 1, true)
		else
			local on = Selected()[p]
			GameTooltip:SetText((on and "Selected: " or "Not selected: ") .. p)
			GameTooltip:AddLine("Click to toggle. No items move. Active selection also focuses AH shopping and Deposit spare mats; account-wide reserves remain protected. Steps: " .. ns.StepsLabel(ns.StepsAhead(ns.charKey, p)) .. ". Use Withdraw selected to review the combined list.", 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.wbtns[i] = b
	return b
end

local GROUPS = {
	{ "now", "For your leveling steps" }, { "craft", "To craft" }, { "sell", "To post on the AH" },
	{ "vendor", "To sell to a vendor" }, { "hold", "On hold" }, { "mail", "For your other characters" },
	{ "keep", "Kept" }, { "bank", "Deposit will bank" },
}
local PER_GROUP = 6

local function InfoText(reasons)
	local by = {}
	for _, r in ipairs(reasons) do
		by[r.tag] = by[r.tag] or {}
		table.insert(by[r.tag], r)
	end
	local lines = {}
	local focus = Focus()
	if focus and next(focus) then
		local names = {}
		for p in pairs(focus) do table.insert(names, p) end
		table.sort(names)
		for k, p in ipairs(names) do names[k] = p .. " (" .. ns.StepsLabel(ns.StepsAhead(ns.charKey, p)) .. ")" end
		table.insert(lines, "|cff40ff40Leveling: " .. table.concat(names, ", ") .. "|r")
	elseif focus then
		table.insert(lines, "|cffa0a0a0No professions selected. Click a profession or Select all; Deposit banks inactive profession mats.|r")
	end
	for _, g in ipairs(GROUPS) do
		local list = by[g[1]]
		if list then
			local parts = {}
			for k, r in ipairs(list) do
				if k > PER_GROUP then table.insert(parts, "|cffa0a0a0and " .. (#list - PER_GROUP) .. " more|r") break end
				table.insert(parts, ns.ItemName(r.id) .. " x" .. r.count)
			end
			table.insert(lines, "|cff9fd7ff" .. g[2] .. ":|r " .. table.concat(parts, ", "))
		end
	end
	if #lines == 0 or (#lines == 1 and focus) then table.insert(lines, "|cffa0a0a0No materials in your bags.|r") end
	table.insert(lines, "|cffa0a0a0(hover for why)|r")
	return table.concat(lines, "\n")
end

local function UpdateStatus()
	if not panel or not panel:IsShown() then return end
	local ok1, dep = ns.TryPlan("Deposit plan", ns.PlanDeposit)
	panel.status:SetText(("|cffa0a0a0%s stacks to deposit|r"):format(ok1 and #dep or "?"))
	local ok3, reasons = ns.TryPlan("Bag reasons", ns.BagReasons)
	panel.info:SetText((ns.ContextText and ns.ContextText(ns.charKey,ns.BuyProf()).."\n" or "")..(ok3 and InfoText(reasons) or ns.PlannerErrorText("Bag reasons")))
	-- withdraw buttons
	local profs = ns.MyCraftProfs()
	local focus = Selected()
	local list = {}
	for _, p in ipairs(profs) do table.insert(list, p) end
	if #profs > 1 or #profs == 0 then table.insert(list, "all") end
	table.insert(list, "clear")
	for i, p in ipairs(list) do
		local b = WithdrawButton(i)
		b.prof = p
		b:SetText(p == "all" and "Select all" or p == "clear" and "|cffffd100Clear out|r" or (focus[p] and ("|cff40ff40[+] " .. p .. "|r") or ("[-] " .. p)))
		if focus[p] then b:LockHighlight() else b:UnlockHighlight() end
		b:Show()
		if p == "all" or p == "clear" then b.stepper:Hide()
		else
			local n = ns.StepsAhead(ns.charKey, p)
			b.stepper.text:SetText((n > 1 and "|cffffd100" or "|cffa0a0a0") .. ns.StepsLabel(n) .. "|r")
			b.stepper.less:SetEnabled(n > 1) b.stepper.more:SetEnabled(n < ns.MAX_STEPS)
			b.stepper:Show()
		end
	end
	for i = #list + 1, #panel.wbtns do panel.wbtns[i]:Hide() panel.wbtns[i].stepper:Hide() end
	local rows = math.ceil(#list / COLS)
	panel.withdraw:ClearAllPoints()
	panel.withdraw:SetPoint("TOPLEFT", panel.wlabel, "BOTTOMLEFT", 0, -4 - rows * CELL)
	panel.withdraw:SetEnabled(next(focus) ~= nil and ns.IsBankOpen())
	local h = 26 + panel.info:GetStringHeight() + 8 + 24 + 8 + 12 + 4 + rows * CELL + 24 + 10
	panel:SetHeight(math.floor(h + 0.5))
end
ns.UpdateBankPanel = UpdateStatus

local ev = CreateFrame("Frame")
ev:RegisterEvent("BANKFRAME_OPENED")
ev:RegisterEvent("BANKFRAME_CLOSED")
ev:SetScript("OnEvent", function(_, event)
	if event == "BANKFRAME_OPENED" then
		if not panel then BuildPanel() end
		panel:Show()
		C_Timer.After(0.6, UpdateStatus)
	elseif panel then
		panel:Hide()
		running = nil
	end
end)
