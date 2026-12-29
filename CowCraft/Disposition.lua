-- Shared item disposition. Mail supplies naming/settings adapters once at load time;
-- decisions remain callable through the existing ns interfaces by every panel.
local ADDON, ns = ...
function ns.InitDisposition(ctx)
local Canon, Settings, MailTo = ctx.Canon, ctx.Settings, ctx.MailTo
local Friends, FullName, IsForever = ctx.Friends, ctx.FullName, ctx.IsForever
local SyncOn, NameHash, Now = ctx.SyncOn, ctx.NameHash, ctx.Now
local FRIEND_MAX_AGE = ctx.friendMaxAge
local LOCKBOX_KEY, CRATE_KEY = "Lockboxes", "Waylaid crates"
local function ProfSkill(profs, prof)
	for p, v in pairs(profs or {}) do
		if Canon(p) == prof then return type(v) == "table" and (v.skill or 0) or tonumber(v) end
	end
end
local function Held(key, id)
	local c = key and ns.db.chars[key]
	return c and ((c.bags[id] or 0) + (c.bank[id] or 0)) or 0
end

-- mailable friends: fresh, not yours, with a full name on Forever
local function FriendTargets(now)
	local list = {}
	for name, f in pairs(Friends()) do
		local seen = math.max(f.seen or 0, f.t or 0)
		local full = FullName(name)
		if now - seen < FRIEND_MAX_AGE and not ns.OwnCharByName(name) and full and (not IsForever() or full:find("%s")) then
			table.insert(list, { name = name, full = full, profs = f.profs or {} })
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

-- how well someone can fill a crate: 3 = holds a whole bundle, 2 = gathers or makes one now,
-- 1 = has a profession for it but isn't skilled enough yet, 0 = can't.
-- Returns score, bundle, producer
local function CrateFit(crate, profs, held)
	local best, bOpt, bProd, bSkill = 0
	for _, o in ipairs(crate[2]) do
		if held and held(o[1]) >= o[2] then return 3, o end
		for _, p in ipairs(ns.ItemProducers(o[1])) do
			local sk = ProfSkill(profs, p.prof)
			if sk then
				local sc = sk >= p.skill and 2 or 1
				if sc > best or (sc == best and sk - p.skill > bSkill) then best, bOpt, bProd, bSkill = sc, o, p, sk - p.skill end
			end
		end
	end
	return best, bOpt, bProd
end

-- What happens with one Waylaid Crate (Bob's order, 2026-12-08):
--   "here"   this character holds a whole bundle (bags + bank): fill it here, bundle comes out of the bank too
--   "alt"    else an alt that holds a bundle, or can gather / make one (also later, once skilled enough)
--   "friend" else a friend whose CowCraft shares a profession for it ("Friends too" on)
--   "sell"   else nobody you know can fill it: sell it
--   "wait"   this character gathers / makes a bundle itself (or will): it stays until you have one
-- A typed "Waylaid crates" recipient wins (typing this character keeps them here).
-- reserved: who -> item -> already promised to an earlier crate (pass the same table for each crate).
-- Returns verdict, mail name, char key, bundle, producer, score
function ns.CrateVerdict(id, reserved, now)
	local crate = ns.CRATES and ns.CRATES[id]
	if not crate then return nil end
	reserved = reserved or {}
	local me = ns.charKey
	local function heldBy(key)
		return function(item) return Held(key, item) - ((reserved[key] or {})[item] or 0) end
	end
	local t = MailTo()[CRATE_KEY]
	if t and t ~= "" then
		local own = ns.OwnCharByName(t)
		if own == me then return "here", nil, me, select(2, CrateFit(crate, ns.db.chars[me].profs, heldBy(me))) end
		local sc, o, p
		if own then sc, o, p = CrateFit(crate, ns.db.chars[own].profs, heldBy(own)) end
		return own and "alt" or "friend", own and ns.CharMailName(own) or FullName(t), own, o, p, sc or 0
	end
	local mine, myOpt, myProd = CrateFit(crate, ns.db.chars[me] and ns.db.chars[me].profs, heldBy(me))
	if mine == 3 then return "here", nil, me, myOpt, nil, 3 end
	local best, bKey, bOpt, bProd = 0
	for _, k in ipairs(ns.Chars()) do
		if k ~= me then
			local sc, o, p = CrateFit(crate, ns.db.chars[k].profs, heldBy(k))
			if sc > best then best, bKey, bOpt, bProd = sc, k, o, p end
		end
	end
	-- your own characters, best fit first; this one wins a tie (no mail needed)
	if best == 3 then return "alt", ns.CharMailName(bKey), bKey, bOpt, bProd, 3 end
	if mine >= best and mine > 0 then return "wait", nil, me, myOpt, myProd, mine end
	if best > 0 then return "alt", ns.CharMailName(bKey), bKey, bOpt, bProd, best end
	if Settings().mailFriends ~= false then
		local fBest, fTo, fOpt, fProd = 0
		for _, fr in ipairs(FriendTargets(now or time())) do
			local sc, o, p = CrateFit(crate, fr.profs, nil)
			if sc > fBest then fBest, fTo, fOpt, fProd = sc, fr.full, o, p end
		end
		if fBest > 0 then return "friend", fTo, nil, fOpt, fProd, fBest end
	end
	return "sell"
end

-- What happens with a mage scroll (untranslated "cipher" or deciphered "scroll"), Bob 2026-12-08:
--   "here"   this character is a mage who can use it now
--   "later"  this character is a mage who can't yet: it waits in the bank
--   "alt"    else one of your own mages (one who can use it now first, else the closest), even too low
--   "friend" else a friend's mage who can use it now, then one who will later
--   "sell"   else no mage you know: sell it
-- Typed recipients don't apply (like recipes). Returns verdict, mail name, key, why
function ns.ScrollVerdict(id, bag, slot, now)
	local kind, req = ns.MageScroll(id, bag, slot)
	if not kind then return nil end
	local me = ns.charKey
	local what = kind == "cipher" and ("Comprehension " .. req) or ("level " .. req)
	local mine = ns.MageFit(me, kind, req)
	if mine == 2 then return "here", nil, me, "use it here (" .. what .. ")" end
	if mine == 1 then return "later", nil, me, "for this mage later (" .. what .. ")" end
	local best, bKey, bVal
	for _, k in ipairs(ns.Chars()) do
		if k ~= me then
			local f = ns.MageFit(k, kind, req)
			if f then
				local c = ns.db.chars[k]
				local v = kind == "cipher" and (c.comprehension or (c.level or 0) * 5) or (c.level or 0)
				if not best or f > best or (f == best and v > bVal) then best, bKey, bVal = f, k, v end
			end
		end
	end
	if bKey then return "alt", ns.CharMailName(bKey), bKey, (best == 2 and "for your mage " or "for your mage, later: ") .. ns.CharMailName(bKey) .. " (" .. what .. ")" end
	if Settings().mailFriends ~= false then
		local fBest, fTo, fV = 0
		for _, fr in ipairs(FriendTargets(now or time())) do
			local lvl = tonumber(fr.profs.MageLevel)
			if lvl then
				local v = kind == "cipher" and (tonumber(fr.profs.Comprehension) or 0) or lvl
				local f = v >= req and 2 or 1
				if f > fBest or (f == fBest and v > fV) then fBest, fTo, fV = f, fr.full, v end
			end
		end
		if fTo then return "friend", fTo, nil, (fBest == 2 and "for a friend's mage " or "for a friend's mage, later: ") .. fTo .. " (" .. what .. ")" end
	end
	return "sell", nil, nil, "no mage you know: sell it"
end

-- What happens with a lockbox (Bob 2026-12-08: get it opened as fast as possible, unlike crates):
--   "here"   this character can open it
--   "alt"/"friend": a rogue who can open it now AND still gets skill from it (Lockpicking below the
--            box's skill + 75, green per the Forever guides), else any rogue who can open it now
--            (your own before friends' at each step)
--   "later"  nobody you know can open it yet: it waits in the bank until someone can (never mailed
--            to a rogue who can't open it, never sold)
-- A typed "Lockboxes" recipient wins.
local LOCK_GAIN = 75
function ns.LockboxVerdict(id, bag, slot, now)
	local need = ns.LockboxSkill(id, bag, slot)
	if not need then return nil end
	local me = ns.charKey
	local what = "Lockpicking " .. need
	local t = MailTo()[LOCKBOX_KEY]
	if t and t ~= "" then
		local own = ns.OwnCharByName(t)
		local lp = own and ns.CharLockpick(own)
		if not own then
			for _, fr in ipairs(FriendTargets(now or time())) do
				if fr.full == FullName(t) then lp = tonumber(fr.profs.Lockpicking) break end
			end
		end
		if not lp or lp < need then return "later", nil, me, "typed recipient cannot open it yet (" .. what .. ")" end
		if own == me then return "here", nil, me, "you typed this character for lockboxes" end
		return own and "alt" or "friend", own and ns.CharMailName(own) or FullName(t), own, "lockbox (" .. what .. "), typed recipient"
	end
	local mine = ns.CharLockpick(me)
	if mine and mine >= need then return "here", nil, me, "open it here (" .. what .. ")" end
	-- every rogue you know: { to, key, lp }
	local rogues = {}
	for _, k in ipairs(ns.Chars()) do
		local c = ns.db.chars[k]
		if k ~= me and c and c.class == "ROGUE" then table.insert(rogues, { to = ns.CharMailName(k), key = k, lp = ns.CharLockpick(k) or 0, own = true }) end
	end
	if Settings().mailFriends ~= false then
		for _, fr in ipairs(FriendTargets(now or time())) do
			local lp = tonumber(fr.profs.Lockpicking)
			if lp then table.insert(rogues, { to = fr.full, lp = lp, own = false }) end
		end
	end
	local function pick(test, prefer)
		local best
		for _, r in ipairs(rogues) do
			if test(r) and (not best or (r.own and not best.own) or (r.own == best.own and prefer(r, best))) then best = r end
		end
		return best
	end
	local function ret(r, why)
		return r.own and "alt" or "friend", r.to, r.key, why .. " (" .. what .. ", " .. (r.own and "your rogue" or "a friend's rogue") .. " has " .. r.lp .. ")"
	end
	local r = pick(function(x) return x.lp >= need and x.lp < need + LOCK_GAIN end, function(x, y) return x.lp < y.lp end)
	if r then return ret(r, "lockbox to open, with a skill-up") end
	r = pick(function(x) return x.lp >= need end, function(x, y) return x.lp > y.lp end)
	if r then return ret(r, "lockbox to open") end
	-- nobody can open it now: keep it (in the bank) until a rogue can; never mailed to a rogue who
	-- can't open it yet, never sold (Bob 2026-12-08)
	return "later", nil, me, "waiting for a rogue who can open it (" .. what .. ")"
end

-- What happens with a recipe (Bob 2026-12-08): "here" (learn it now), "later" (this character, but
-- not before its next training level: bank), "alt" (another of your characters still has to learn
-- it), "friend" (a friend's character with the profession that doesn't know it, from the recipe lists
-- friends' CowCraft share and relay, so it works while they're offline), "ask" (a friend has the
-- profession but we don't know their recipes yet: keep it, never sold on a guess), "sell" (nobody you
-- know can use it). Recipes ignore typed names. skip: names already given a copy.
function ns.RecipeVerdict(id, bag, slot, skip)
	local prof, craft = ns.RecipeInfo(id)
	if not prof then return nil end
	if prof == "?" then return "keep", nil, nil, "can't tell which profession it's for" end
	local me = ns.charKey
	skip = skip or {}
	local needers = ns.RecipeOwnNeeders(prof, craft, id, bag, slot)
	for _, n in ipairs(needers) do
		if n.key == me and not skip[me] then
			if ns.RecipeForLater and ns.RecipeForLater(id, bag, slot) then return "later", nil, me, "learn it here later (" .. prof .. ")" end
			return "here", nil, me, "learn it here (" .. prof .. " " .. n.skill .. ")"
		end
	end
	for _, n in ipairs(needers) do
		if n.key ~= me and not skip[n.key] then return "alt", ns.CharMailName(n.key), n.key, "recipe to learn (" .. prof .. " " .. n.skill .. ")" end
	end
	if Settings().mailFriends == false or not SyncOn() then return "sell", nil, nil, "your characters know it (Friends too is off): sell it" end
	local h = NameHash(craft)
	local wanted = ns.db.recipeWanted and ns.db.recipeWanted[id] or {}
	local best, bestSk, unknown = nil, -1, {}
	for _, fr in ipairs(FriendTargets(Now())) do
		local f = Friends()[fr.name] or {}
		local sk = ProfSkill(f.profs, prof)
		if not skip[fr.full] then
			local kn = f.known and f.known[prof]
			local needs
			if wanted[fr.name] and time() - wanted[fr.name] < 3 * 86400 then needs = true
			elseif sk and kn then needs = not kn.h[h]
			elseif sk then unknown[#unknown + 1] = fr.name end
			if needs and (sk or 0) > bestSk then best, bestSk = fr.full, sk or 0 end
		end
	end
	if best then return "friend", best, nil, "recipe a friend hasn't learned (" .. prof .. ")" end
	if #unknown > 0 then
		ns.AskRecipeIds({ [id] = true })
		table.sort(unknown)
		return "ask", nil, nil, "waiting to hear whether " .. table.concat(unknown, ", ") .. " knows it"
	end
	return "sell", nil, nil, "nobody you know can use it: sell it"
end

-- every bag item the plan says to sell, with why: { [id] = { n, why } }. Bank Clear out, AH posting
-- and the vendor button all read this, so nothing is withdrawn "to sell" that then can't be sold.
-- Covers mats no one of yours (or a friend) gets via Mail mats, and lockboxes, recipes, crates and
-- mage scrolls nobody you know can use.
function ns.SellPlan(extra, raw, mailState)
	local out = {}
	local hold = Settings().hold or {}
	if ns.StaleSell then
		for id in pairs(ns.StaleSell()) do if (ns.Owned(id) or 0) == 0 or hold[id] then ns.StaleSell()[id] = nil end end
	end
	local saved = { ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept }
	local ok, mails = true, mailState and mailState.mails
	if not mails then ok, mails = pcall(ns.PlanMail, extra, true) end
	local kept = mailState and mailState.kept or ns.mailKept or {}
	ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept = saved[1], saved[2], saved[3]
	if not ok then error(mails, 0) end
	local sent = {}
	for _, m in ipairs(mails) do for _, it in ipairs(m.items) do sent[it.id] = (sent[it.id] or 0) + it.count end end
	local an = ns.Analyze()
	local stacks = ns.Stacks(ns.BagList())
	for _, st in ipairs(extra or {}) do table.insert(stacks, st) end
	local crates = {}
	for _i, st in ipairs(stacks) do
		local id = st.id
		local info = st.bag and C_Container.GetContainerItemInfo(st.bag, st.slot)
		if not hold[id] and not (info and info.isBound) and not out[id] then
			local v, why, limit
			local de = ns.DisenchantVerdict(id, st.bag, st.slot)
			if de then v, why = de.action, de.why
			elseif ns.StaleSell and ns.StaleSell()[id] and ns.IsMaterialItem(id) and not (an.need and an.need[id]) and not (sent[id] and sent[id] > 0) then
				v, why = "sell", "stale: sat in the bank " .. (ns.STALE_DAYS or 30) .. "+ days and none of your characters needs it"
			elseif ns.CRATES[id] then table.insert(crates, st)
			elseif ns.MageScroll(id, st.bag, st.slot) then v, _, _, why = ns.ScrollVerdict(id, st.bag, st.slot)
			elseif ns.LockboxSkill(id, st.bag, st.slot) then v, _, _, why = ns.LockboxVerdict(id, st.bag, st.slot)
			elseif ns.RecipeInfo(id) then v, _, _, why = ns.RecipeVerdict(id, st.bag, st.slot)
			elseif ns.IsMaterialItem(id) and not ns.ToolKeep(id) and not ns.KeepDrink(id) and not an.relevant(id) and not ns.GoldMat(id) then
				-- a mat none of this character's professions use, that Mail mats isn't sending anywhere
				local k = kept[id]
				local over = ns.VENDOR_REAGENTS[id] and ns.AccountUser(id) and ns.VendorSpare(id) or 0
				if over > 0 then v, why, limit = "sell", "more than your characters keep on hand of something vendors sell", over
				elseif not (k and k.why and k.why:find("^none of your")) and not (k and k.why and k.why:find("^vendor mat none")) then v = nil
				else v, why = "sell", k.why end
			end
			if v == "sell" then
				local n = 0
				for _, s2 in ipairs(stacks) do if s2.id == id then n = n + s2.count end end
				out[id] = { n = math.min(n - (sent[id] or 0), limit or math.huge), why = why }
				if out[id].n <= 0 then out[id] = nil end
			end
		end
	end
	for _, v in ipairs(ns.CrateVerdicts(crates)) do
		if v.verdict == "sell" then
			out[v.st.id] = out[v.st.id] or { n = 0, why = "Waylaid Crate nobody you know can fill" }
			out[v.st.id].n = out[v.st.id].n + 1
		end
	end
	if not raw then
		for id, e in pairs(ns.SellingReserve(extra)) do
			if out[id] then out[id].n = out[id].n - e.n if out[id].n <= 0 then out[id] = nil end end
		end
	end
	return out
end

-- Account-local, exact character key only. Never resolve a friend's name or guess
-- a Forever surname. The category switches start off even after choosing a name.
function ns.SellingTarget()
	local s = Settings().selling or {}
	local c = type(s.key) == "string" and ns.db.chars[s.key]
	local name = c and c.name and ns.CharMailName(s.key)
	if not name or name == "" or (IsForever() and not name:find("%s")) then return nil end
	return s.key, name
end
function ns.SetSellingTarget(key)
	if key ~= nil and (type(key) ~= "string" or not ns.db.chars[key] or not ns.db.chars[key].name) then return false end
	Settings().selling = Settings().selling or {}
	Settings().selling.key = key
	if not key then Settings().selling.ah, Settings().selling.vendor = false, false end
	ns.Changed()
	return true
end
function ns.SellingMailable(st)
	local id = st.id
	local info = st.prepared and {} or (st.bag and C_Container.GetContainerItemInfo(st.bag, st.slot))
	local name, _, _, _, _, _, _, _, _, _, _, _, _, bind = ns.GetItemInfo(id)
	return name and (bind == 0 or bind == 2) and info and (st.prepared or info.itemID == id) and not info.isBound and not info.isLocked
		and not (Settings().hold or {})[id] and not ns.GoldMat(id) and not ns.ToolKeep(id) and not ns.KeepDrink(id)
		and not (ns.VENDOR_REAGENTS or {})[id] and not ns.DisenchantVerdict(id, st.bag, st.slot)
end

-- Acyclic decision graph: reserve -> raw sale lists -> raw SellPlan -> base
-- PlanMail. Raw lists retain existing conservative eligibility; no new item
-- classes become sellable. Existing mail allocations and route stock win.
function ns.SellingRecipes(category)
	local chars, groups = {ns.charKey}, {}
	if ns.SellingTarget() == ns.charKey and (Settings().selling or {})[category] == true then chars = ns.Chars() end
	for _, key in ipairs(chars) do
		for _, r in pairs(ns.db.chars[key] and ns.db.chars[key].recipes or {}) do groups[#groups+1] = r end
	end
	return groups
end
function ns.DispositionBudget(extra, mailState)
	local saved={ns.mailBoxesStuck,ns.mailRecipesAsk,ns.mailKept}
	local mails=mailState and mailState.mails or ns.PlanMail(extra,true)
	ns.mailBoxesStuck,ns.mailRecipesAsk,ns.mailKept=saved[1],saved[2],saved[3]
	local own,other,total={},{},{}
	for _,m in ipairs(mails) do for _,it in ipairs(m.items) do
		local ledger=m.key and own or other ledger[it.id]=(ledger[it.id] or 0)+it.count
	end end
	for _,st in ipairs(ns.Stacks(ns.BagList())) do total[st.id]=(total[st.id] or 0)+st.count end
	for _,st in ipairs(extra or {}) do total[st.id]=(total[st.id] or 0)+st.count end
	local demand=ns.BuildStockDemand()
	for id,n in pairs(total) do
		local reserve=math.max(0,(demand[id] and demand[id].total or 0)-math.max(0,(ns.Owned(id) or 0)-n))
		total[id]=math.max(0,n-math.max(own[id] or 0,reserve)-(other[id] or 0))
	end
	return total
end
function ns.SellingDestinationBudget(extra, mailState)
	if ns.SellingTarget() ~= ns.charKey then return nil end
	return ns.DispositionBudget(extra, mailState)
end

function ns.MaterialAllocation(id)
	local analysis=ns.Analyze()
	local n=analysis.need[id] -- includes learned/unknown conversion dependencies
	analysis.displayBudget=analysis.displayBudget or ns.DispositionBudget()
	local e={now=0,selected=0,reserve=0,owners={},owned=ns.Owned(id),inTransit=0}
	for _,u in ipairs(n and n.uses or {}) do
		local field=u.now and "now" or (u.soon and "selected" or "reserve")
		e[field]=e[field]+u.amount
		local owner=(ns.CharMailName(u.key) or u.name or "?").." / "..u.prof
		e.owners[owner]=(e.owners[owner] or 0)+u.amount
	end
	for _,key in ipairs(ns.Chars()) do e.inTransit=e.inTransit+(ns.InMailbox and ns.InMailbox(id,key) or 0) end
	e.free=analysis.displayBudget[id] or 0 -- physically free here, after mail too
	local h=(Settings().hold or {})[id];if h~=nil then e.free=h==0 and 0 or math.max(0,e.free-h) end
	return e
end
-- How many of `physical` crafts use only spare mats. Vendor reagents (vials, thread...) never limit it:
-- you can always buy more, and `physical` already counts the ones you have. Only a hold keeps them back.
-- Second result: the mat that lowered the count, if any.
function ns.SafeProfitCount(mats,physical,budget)
	budget=budget or ns.DispositionBudget()
	local n,limit=physical or math.huge,nil
	for _,m in ipairs(mats or {}) do
		local h=(Settings().hold or {})[m[1]]
		if h~=nil or not ns.VENDOR_REAGENTS[m[1]] then
			local free=budget[m[1]] or 0
			if h~=nil then free=h==0 and 0 or math.max(0,free-h) end
			local crafts=math.floor(free/math.max(1,m[2]))
			if crafts<n then n,limit=crafts,m[1] end
		end
	end
	return math.max(0,n==math.huge and 0 or n),limit
end
local function SellingReserve(extra, base)
	local key, to = ns.SellingTarget()
	local s = Settings().selling or {}
	if not key or key == ns.charKey or not (s.ah == true or s.vendor == true) then return {} end
	local sender=ns.CharMailName(ns.charKey)
	if sender and to:lower()==sender:lower() then return {} end
	local saved = {ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept}
	base = base or ns.PlanMail(extra, true)
	local mailState = {mails=base, kept=ns.mailKept}
	local ownSent, otherSent, total, safe = {}, {}, {}, {}
	for _, m in ipairs(base) do for _, it in ipairs(m.items) do
		local ledger = m.key and ownSent or otherSent
		ledger[it.id] = (ledger[it.id] or 0) + it.count
	end end
	local stacks = ns.Stacks(ns.BagList())
	for _, st in ipairs(extra or {}) do stacks[#stacks+1] = st end
	for _, st in ipairs(stacks) do
		total[st.id] = (total[st.id] or 0) + st.count
		if ns.SellingMailable(st) then safe[st.id] = (safe[st.id] or 0) + st.count end
	end
	local candidates = {}
	if s.ah == true then
		for _, e in ipairs(ns.PostList(extra, true, mailState)) do if ns.SellWhere(e.id) == "ah" then candidates[e.id] = e.qty end end
	end
	if s.vendor == true then
		for _, st in ipairs(ns.VendorSellList(extra, true, mailState)) do if ns.SellWhere(st.id) == "vendor" then candidates[st.id] = (candidates[st.id] or 0) + st.count end end
	end
	local demand, out = ns.BuildStockDemand(), {}
	for id, n in pairs(candidates) do
		local reserve = math.max(0, (demand[id] and demand[id].total or 0) - math.max(0, (ns.Owned(id) or 0) - (total[id] or 0)))
		-- Own mail fulfils stock demand; it must not reserve the same copies twice.
		local available = math.max(0, (safe[id] or 0) - math.max(ownSent[id] or 0, reserve) - (otherSent[id] or 0))
		local qty = math.min(n, available)
		if qty > 0 then out[id] = {n=qty, key=key, to=to, category=ns.SellWhere(id)} end
	end
	ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept = saved[1], saved[2], saved[3]
	return out
end
function ns.WithMailStock(extra, delivered, fn)
	local prepared=false
	for _,st in ipairs(extra or {}) do if st.prepared then prepared=true break end end
	if not prepared and not next(delivered or {}) then return fn() end
	-- Actual verified send attachments are no longer in bags. Evaluate them as
	-- held stock for Analyze as well as physical stacks, without writing saved
	-- data or emitting refreshes. Always restore adapters, even on planner error.
	ns.ScanBags(true)
	local scan, originals = ns.ScanBags, {}
	local function add(key,id,n)
		local c=ns.db.chars[key] if not c then return end
		if not originals[key] then
			originals[key]=c.bags local virtual={}
			for item,count in pairs(c.bags) do virtual[item]=count end
			c.bags=virtual
		end
		c.bags[id]=(c.bags[id] or 0)+n
	end
	for key,items in pairs(delivered or {}) do for id,n in pairs(items) do add(key,id,n) end end
	for _,st in ipairs(extra or {}) do if st.prepared then add(ns.charKey,st.id,st.count) end end
	ns.ScanBags=function() end ns.cache=nil
	local ok,result=pcall(fn)
	for key,bags in pairs(originals) do ns.db.chars[key].bags=bags end
	ns.ScanBags=scan ns.cache=nil
	if not ok then error(result,0) end
	return result
end
function ns.SellingReserve(extra, base, delivered)
	return ns.WithMailStock(extra,delivered,function() return SellingReserve(extra,base) end)
end

-- the same verdicts for a list of crate stacks, in order, sharing bundle reservations
function ns.CrateVerdicts(stacks)
	local reserved, out = {}, {}
	local now = time()
	for _, st in ipairs(stacks) do
		for _ = 1, st.count or 1 do
			local v, to, key, opt, prod, sc = ns.CrateVerdict(st.id, reserved, now)
			local who = key or to
			if who and opt and (v == "here" or sc == 3) then
				reserved[who] = reserved[who] or {}
				reserved[who][opt[1]] = (reserved[who][opt[1]] or 0) + opt[2]
			end
			table.insert(out, { st = st, verdict = v, to = to, key = key, opt = opt, prod = prod })
		end
	end
	return out
end

return FriendTargets
end
