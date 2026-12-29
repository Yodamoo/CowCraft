-- CowCraft window, tooltip lines and slash commands.

local ADDON, ns = ...

local ORANGE, YELLOW, GREEN, GREY = "|cffff8040", "|cffffff00", "|cff40c040", "|cff808080"
local DIFF_COLOR = { [0] = ORANGE, [1] = YELLOW, [2] = GREEN, [3] = GREY }
local HEAD, DIM, GOOD, BAD, NOTE = "|cffffd100", "|cffa0a0a0", "|cff40ff40", "|cffff5050", "|cff9fd7ff"
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local QMARK = "Interface\\Icons\\INV_Misc_QuestionMark"

local state = { tab = "overview" }
local frame, content, lines

-- The window is a list of entries:
--   "text"                plain line ("\001text" = big header)
--   {t="box"}             the "What to do now" box at the top of a tab
--   {t="sec"}             a section header you can click to fold
--   {t="row"}             one thing: icon, colour tag, a title line, one short line under it,
--                         and the details (tip) on hover, or inline with "Show details" ticked
-- Anything added while its section is folded is skipped.
local skipping = false
local function Add(e) if not skipping then table.insert(lines, e) end end

local function L(fmt, ...)
	if select("#", ...) > 0 then fmt = fmt:format(...) end
	Add(fmt)
end

-- header line (bigger font)
local function H(fmt, ...)
	if select("#", ...) > 0 then fmt = fmt:format(...) end
	Add("\001" .. fmt)
end

-- colour tags: label and pill colour. Same words everywhere.
ns.TAGS = {
	now     = { "Do now", 0.20, 0.62, 0.20 },
	usenow  = { "Use now", 0.20, 0.62, 0.20 },
	craft   = { "Craft", 0.15, 0.55, 0.35 },
	sell    = { "Sell", 0.80, 0.62, 0.05 },
	hold    = { "Hold", 0.20, 0.42, 0.85 },
	learn   = { "Learn first", 0.90, 0.45, 0.10 },
	capped  = { "Capped", 0.80, 0.20, 0.20 },
	missing = { "Missing", 0.80, 0.20, 0.20 },
	have    = { "Have it", 0.25, 0.50, 0.25 },
	keep    = { "Keep", 0.40, 0.40, 0.40 },
	mail    = { "Mail", 0.60, 0.35, 0.80 },
	vendor  = { "Vendor", 0.50, 0.38, 0.25 },
	noprice = { "No price", 0.40, 0.40, 0.40 },
	later   = { "Later", 0.35, 0.35, 0.35 },
	done    = { "Done", 0.25, 0.50, 0.25 },
	ready   = { "Ready", 0.20, 0.62, 0.20 },
	skill   = { "Skill up", 0.85, 0.65, 0.10 },
	get     = { "Get recipe", 0.90, 0.45, 0.10 },
	gather  = { "Gather", 0.15, 0.55, 0.35 },
}

-- section header: returns true if it's open
local function Section(id, title, count, closedByDefault, hint)
	local st = ns.db.settings
	st.collapsed = st.collapsed or {}
	local k = state.tab .. ":" .. id
	local closed = st.collapsed[k]
	if closed == nil then closed = closedByDefault and true or false end
	skipping = false
	table.insert(lines, { t = "sec", text = title, count = count, key = k, closed = closed, hint = hint })
	skipping = closed
	return not closed
end

local function Row(r) r.t = "row" Add(r) end

local function Box(title, items)
	skipping = false
	table.insert(lines, { t = "box", text = title, items = items })
end

local function ItemIcon(id)
	local t = id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
	if not t and id and GetItemIcon then t = GetItemIcon(id) end
	return t or QMARK
end

local function SpellIcon(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
	if GetSpellTexture then return GetSpellTexture(id) end
end

local function Plural(n, one, many) return n .. " " .. (n == 1 and one or (many or one .. "s")) end
local function Are(n) return n == 1 and "is" or "are" end

ns.PROF_ICON = {
	Alchemy = "Interface\\Icons\\Trade_Alchemy", Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
	Enchanting = "Interface\\Icons\\Trade_Engraving", Engineering = "Interface\\Icons\\Trade_Engineering",
	Leatherworking = "Interface\\Icons\\Trade_LeatherWorking", Tailoring = "Interface\\Icons\\Trade_Tailoring",
	Mining = "Interface\\Icons\\Trade_Mining", Herbalism = "Interface\\Icons\\Trade_Herbalism",
	Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", Cooking = "Interface\\Icons\\INV_Misc_Food_15",
	["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", Fishing = "Interface\\Icons\\Trade_Fishing",
}
local function PIcon(p) return "|T" .. (ns.PROF_ICON[p] or "Interface\\Icons\\INV_Misc_QuestionMark") .. ":16:16|t" end

-- skill bar made of tinted inline textures: green = skill, dark yellow = room to your cap, grey = rest to 300
local function Bar(skill, max)
	local W = 140
	local a = math.floor(W * math.min(skill, 300) / 300 + 0.5)
	local b = math.floor(W * math.min(math.max(max or skill, skill), 300) / 300 + 0.5) - a
	local c = W - a - b
	local function seg(w, r, g, bl)
		if w <= 0 then return "" end
		return ("|TInterface\\Buttons\\WHITE8X8:10:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(w, r, g, bl)
	end
	return seg(a, 60, 200, 60) .. seg(b, 120, 110, 30) .. seg(c, 50, 50, 50)
end

local function link(kind, arg1, arg2, text)
	return ("|Hcowcraft:%s:%s:%s|h%s|h"):format(kind, arg1 or "", arg2 or "", text)
end

local function ClassName(c)
	local color = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
	if color and color.colorStr then return "|c" .. color.colorStr .. c.name .. "|r" end
	return c.name
end

local function Ago(t)
	if not t then return "never" end
	local d = time() - t
	if d < 120 then return "just now" end
	if d < 7200 then return math.floor(d / 60) .. "m ago" end
	if d < 172800 then return math.floor(d / 3600) .. "h ago" end
	return math.floor(d / 86400) .. "d ago"
end

local function WhereText(where)
	local parts = {}
	for _, w in ipairs(where) do
		local bits = {}
		if w.bags > 0 then table.insert(bits, w.bags .. " bags") end
		if w.bank > 0 then table.insert(bits, w.bank .. " bank") end
		-- other characters' counts are snapshots from their last login / bank visit: say how old
		local age = ""
		local c = w.key and w.key ~= ns.charKey and ns.db.chars[w.key]
		if c then
			local seen = math.min(c.bagsSeen or 0, w.bank > 0 and (c.bankSeen or 0) or math.huge)
			if seen > 0 and time() - seen > 3600 then age = " (seen " .. Ago(seen) .. ")" end
		elseif not w.key and w.bank > 0 and ns.db.account.seen and time() - ns.db.account.seen > 3600 then
			age = " (seen " .. Ago(ns.db.account.seen) .. ")"
		end
		table.insert(parts, w.name .. " " .. table.concat(bits, ", ") .. age)
	end
	return table.concat(parts, "; ")
end

-- where to get a raw material (herb, ore, leather, cloth, meat...): from MatSources.lua (QuestieDB
-- Forever data) plus a few general rules for skinning and cloth. nil if we know nothing.
local MOB_RANGE = {
	[2318] = { "Skin beasts", 5, 20 }, [2319] = { "Skin beasts", 15, 30 }, [4234] = { "Skin beasts", 25, 40 },
	[4304] = { "Skin beasts", 35, 50 }, [8170] = { "Skin beasts", 45, 60 },
	[2589] = { "Drops from humanoids", 5, 20 }, [2592] = { "Drops from humanoids", 15, 30 }, [4306] = { "Drops from humanoids", 25, 40 },
	[4338] = { "Drops from humanoids", 35, 50 }, [14047] = { "Drops from humanoids", 45, 60 },
}
function ns.MatSourceText(id, key)
	if ns.FarmText then return ns.FarmText(id,key) end
	local out = {}
	local r = MOB_RANGE[id]
	if r then table.insert(out, ("%s level %d-%d."):format(r[1], r[2], r[3])) end
	local m = ns.MATSRC and ns.MATSRC[id]
	if m then
		local cls, sub
		if C_Item and C_Item.GetItemInfoInstant then cls, sub = select(6, C_Item.GetItemInfoInstant(id)) end
		local node = (cls == 7 and (sub == 9 or sub == 7))
		if m.g then
			table.insert(out, (node and (sub == 9 and "Herb nodes in " or "Mining nodes in ") or "Found in ") .. table.concat(m.g, ", ", 1, math.min(4, #m.g)) .. ".")
		end
		if m.d and not node and not r then
			table.insert(out, ("Drops from %d kinds of mobs, mostly level %d-%d: %s."):format(m.d[1], m.d[2], m.d[3], table.concat(m.d[4], ", ")))
		end
	end
	if #out == 0 then return nil end
	return table.concat(out, " ")
end

local function ProfList(c)
	local list = {}
	for _, p in ipairs(ns.PROF_ORDER) do
		if c.profs and c.profs[p] then table.insert(list, p) end
	end
	return list
end

local function MatsText(mats, mult)
	local t = {}
	for _, m in ipairs(mats) do
		table.insert(t, math.ceil(m[2] * (mult or 1)) .. " " .. ns.ItemLink(m[1]))
	end
	return table.concat(t, ", ")
end

-- ---------------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------------

-- what a profession wants next: text, tag
local function ProfStatus(c, p, pr)
	if pr.skill >= 300 then return "Maxed: click for what makes gold and which recipes to get", "done" end
	if pr.max and pr.max < 300 and pr.skill >= pr.max - 5 then
		local need, rank = ns.RankLevel(p, pr.max)
		if need and c.level and c.level < need then
			return ("Capped soon: %s needs level %d (you're %d)"):format(rank or "the next rank", need, c.level), "capped"
		elseif rank and pr.skill >= pr.max then
			return ("Capped at %d: train %s to keep going"):format(pr.max, rank), "learn"
		end
	end
	local g = ns.GuideFor(p, c)
	if g then
		local i = ns.StepIndex(g.steps, pr.skill)
		local s = i and g.steps[i]
		if s then return ("Make %s (%d-%d)"):format(s.name, s.from, s.to), "now" end
	end
	local gg = ns.GATHER_GUIDES[p]
	if gg then
		local i = ns.StepIndex(gg.steps, pr.skill)
		local s = i and gg.steps[i]
		if s then return "Gather in " .. s.zones, "now" end
	end
	return "", nil
end

local function CooldownLeft(e)
	local left = (e.readyAt or 0) - time()
	if left <= 0 then return nil end
	return math.floor(left / 3600) .. "h " .. math.floor(left % 3600 / 60) .. "m"
end

local function ViewOverview()
	local src = ns.PriceSourceName()
	local me = ns.db.chars[ns.charKey]
	-- what to do now (this character)
	local todo = {}
	if me then
		if not me.bankSeen then table.insert(todo, BAD .. "Open your bank once|r so I can count what's in it.") end
		for _, p in ipairs(ProfList(me)) do
			local txt, tag = ProfStatus(me, p, me.profs[p])
			if tag == "now" or tag == "learn" or tag == "capped" then
				table.insert(todo, PIcon(p) .. " " .. p .. ": " .. (tag == "now" and txt or (NOTE .. txt .. "|r")))
			end
		end
		for _, e in pairs(me.cooldowns or {}) do
			if not CooldownLeft(e) then table.insert(todo, GOOD .. e.name .. " is ready.|r") end
		end
	end
	if not src then table.insert(todo, BAD .. "No prices yet:|r open the auction house and click 'Scan my professions'.") end
	if #todo == 0 then table.insert(todo, "Nothing to level right now. Check " .. HEAD .. "Sell / AH|r for gold.") end
	table.insert(todo, DIM .. "Click a profession below to open its guide. Hover anything for details.|r")
	Box("What to do now", todo)

	for _, key in ipairs(ns.Chars()) do
		local c = ns.db.chars[key]
		local title = ("%s  %slevel %s|r"):format(ClassName(c), DIM, c.level or "?")
		if key == ns.charKey then title = title .. "  " .. NOTE .. "(you)|r" end
		if Section("char:" .. key, title) then
			local profs = ProfList(c)
			if #profs == 0 then L("    " .. DIM .. "No professions recorded yet: log in this character once.|r") end
			for _, p in ipairs(profs) do
				local pr = c.profs[p]
				local txt, tag = ProfStatus(c, p, pr)
				Row({ icon = ns.PROF_ICON[p] or QMARK, tag = tag,
					text = ("%s  %s  %s%d/%d|r"):format("|cff66ccff" .. p .. "|r", Bar(pr.skill, pr.max), pr.skill >= 300 and GOOD or "|cffffffff", pr.skill, pr.max or 0),
					sub = txt,
					tip = { "Click to open the " .. p .. (pr.skill >= ns.ENDGAME_SKILL and " end-game guide for " or " leveling guide for ") .. c.name .. "." },
					onClick = function() state.tab, state.char, state.prof = "guide", key, p ns.Refresh() end })
			end
			for _, e in pairs(c.cooldowns or {}) do
				local left = CooldownLeft(e)
				Row({ icon = "Interface\\Icons\\INV_Misc_StoneTablet_05", tag = left and "later" or "ready", text = e.name,
					sub = left and ("Ready in " .. left) or "Ready to use" })
			end
			local bank = c.bankSeen and ("bank " .. Ago(c.bankSeen)) or (BAD .. "bank not seen yet: open it once|r")
			L("    %sLast checked: bags %s, %s|r", DIM, Ago(c.bagsSeen), bank)
		end
	end
	if Section("setup", "Prices and setup", nil, true) then
		L("Prices: " .. (src and (src .. (src == "TSM" and (" (" .. ns.db.settings.priceSource .. ")") or "")) or (BAD .. "none yet|r")))
		local P = ns.AHStore and ns.AHStore()
		local n, newest = 0, 0
		for _, p in pairs(P or {}) do n = n + 1 newest = math.max(newest, p.t or 0) end
		L("CowCraft's own AH scans: " .. (n > 0 and (n .. " items, newest " .. Ago(newest) .. ". Prices under 2 days old are used first.") or "none yet. Click 'Scan my professions' at the auction house."))
		L(DIM .. "Log in each character once, open their bank, and open each profession window so I can read recipes and colors.|r")
		L(DIM .. "Leveling routes: Wowhead WoW: Forever profession guides (wowhead.com/forever). Gathering 225-300 uses Classic node data.|r")
	end
end

-- recipes vendors sell in limited stock (Wowhead "stock" column, plus what CowCraft saw at vendors)
function ns.IsLimited(id)
	local seen = ns.db and ns.db.limited and ns.db.limited[id]
	if seen ~= nil then return seen end
	return ns.LIMITED and ns.LIMITED[id] or false
end

-- short warning for a limited-stock recipe, with the AH price when there is one
function ns.LimitedNote(id)
	if not id or not ns.IsLimited(id) then return "" end
	local p = ns.Price(id)
	return " |cffff9933Limited stock, may be sold out: check the AH first" .. (p and (" (~" .. ns.Money(p) .. ")") or "") .. ".|r"
end

-- where to get a guide step's recipe, as text (picks vendors for this character's faction)
local function SourceText(key, prof, s, long)
	if s.learn == "Known" then return "known from the start" end
	local special = s.note and s.note:match("[Tt]aught") and s.note
	local c = ns.db.chars[key]
	local questTrainer = s.spell and ns.QuestTrainerText(s.spell, c and c.faction, long)
	if questTrainer then return questTrainer end
	if s.learn == "Trainer" then
		if special then return special end
		if s.spell and ns.RECIPE_QUESTS[s.spell] then return ns.RecipeSourceText(prof, s.spell, key, long) end
		local t = ns.TrainerText(prof, s.from, c and c.faction, nil, long and 3 or 2, s.spell)
		return t and ("train it at " .. t) or ("trainer source unverified for " .. prof)
	end
	local fac = c and c.faction == "Horde" and "H" or (c and c.faction == "Alliance" and "A") or nil
	local item
	for name, id in pairs(ns.RECIPE_ITEMS) do
		if s.learn:find(name, 1, true) then item = id break end
	end
	local found = {}
	for name, v in pairs(ns.VENDORS) do
		if s.learn:find(name, 1, true) and (not fac or v.faction == "both" or v.faction == fac) then
			table.insert(found, { name = name, v = v })
		end
	end
	table.sort(found, function(a, b) return a.name < b.name end)
	ns.SortNearest(found, function(f) return f.v.zone, f.v.x, f.v.y end)
	local vend = {}
	for _, f in ipairs(found) do
		local name, v = f.name, f.v
		table.insert(vend, name .. ", " .. v.zone .. (v.x and (" " .. ns.PinLink(name, v.zone, v.x, v.y)) or ""))
	end
	if #vend == 0 and s.spell then
		local t = ns.RecipeSourceText(prof, s.spell, key, long)
		if t then return t end
	end
	local txt = "buy " .. (item and (long and ns.ItemLink(item) or ns.ItemName(item)) or "the recipe")
	txt = txt .. (#vend > 0 and (" from " .. table.concat(vend, " or ")) or (" (" .. s.learn .. ")"))
	if item and ns.IsLimited(item) and #vend > 0 then
		txt = txt .. ns.LimitedNote(item)
	elseif long and item then
		local p = ns.Price(item)
		if p then txt = txt .. DIM .. "  or on the AH ~" .. ns.Money(p) .. "|r" end
	end
	return txt
end

-- where to get any Forever recipe by its spell id, from RecipeSources.lua
local CODE_WORDS = { ["1"] = "crafted", ["2"] = "drops from monsters", ["4"] = "a quest reward", ["5"] = "sold by a vendor",
	["6"] = "a trainer", ["16"] = "fished up", ["21"] = "pickpocketed" }
local function NpcText(k)
	local n = ns.RNPC and ns.RNPC[k]
	if not n then return nil end
	local where = (n[2] ~= "" and n[2] or nil)
	if where and n[3] then where = where .. " " .. ns.PinLink(n[1], n[2], n[3], n[4]) end
	return n[1] .. (where and (", " .. where) or "")
end
function ns.RecipeSourceText(prof, rid, key, long)
	local r = ns.RSRC and rid and ns.RSRC[rid]
	if not r then
		if ns.TRAINER_TEACHES and ns.TRAINER_TEACHES[prof] and ns.TRAINER_TEACHES[prof][rid] then
			local c=ns.db.chars[key or ns.charKey]
			return "Source: "..ns.TrainerText(prof,nil,c and c.faction,nil,long and 3 or 2,rid).."; skill requirement not recorded here"
		end
		return nil
	end
	local skill, code, item = r[1], r[2], r[3]
	local c = ns.db.chars[key or ns.charKey]
	local faction = c and c.faction
	local questTrainer = ns.QuestTrainerText(rid, faction, long)
	if questTrainer then return questTrainer end
	if code == "T" then
		local t = ns.TrainerText(prof, skill, faction, nil, long and 3 or 2, rid)
		local quest = ns.RecipeQuestText(rid, faction, long)
		return "train it at " .. (t or ("a " .. prof .. " trainer; exact teacher unverified")) .. " (needs " .. skill .. ")" .. (quest and ("; or " .. quest) or "")
	end
	local e = item ~= 0 and ns.RITEM[item]
	local parts = {}
	if e then
		local fac = faction == "Horde" and "H" or (faction == "Alliance" and "A") or nil
		if e.v then
			local mine, any = {}, {}
			local vs = {}
			for i, k in ipairs(e.v) do vs[i] = k end
			ns.SortNearest(vs, function(k) local n = ns.RNPC[k] if n then return n[2], n[3], n[4] end end)
			for _, k in ipairs(vs) do
				local n = ns.RNPC[k]
				local t = NpcText(k)
				if t then
					table.insert(any, t)
					if n and (not fac or n[5]:find(fac, 1, true)) then table.insert(mine, t) end
				end
			end
			local list = #mine > 0 and mine or any
			local shown, locked = {}, nil
			for i = 1, math.min(#list, long and 3 or 2) do shown[i] = list[i] end
			for _, k in ipairs(e.rep and {} or vs) do
				local n = ns.RNPC[k]
				if n and (#mine == 0 or not fac or n[5]:find(fac, 1, true)) then locked = locked or ns.REP_VENDORS[n[1]] end
			end
			if #shown > 0 then
				table.insert(parts, "sold by " .. table.concat(shown, " or ")
					.. (e.rep and " (needs Honored reputation with them)" or locked and (" (" .. locked .. ")") or "")
					.. (#mine == 0 and fac and " (not your faction's vendor)" or ""))
			end
		end
		if e.d then
			local dn = {}
			local ds = {}
			for i, k in ipairs(e.d) do ds[i] = k end
			ns.SortNearest(ds, function(k) local n = ns.RNPC[k] if n then return n[2], n[3], n[4] end end)
			for i = 1, math.min(#ds, 2) do local t = NpcText(ds[i]) if t then table.insert(dn, t) end end
			if #dn > 0 then table.insert(parts, "drops from " .. table.concat(dn, " or ")) end
		end
		if e.wd then table.insert(parts, "a world drop from monsters") end
		if e.o then table.insert(parts, "found in treasure chests") end
		-- other ways Wowhead lists that the details above don't cover
		for w in code:gmatch("[^,]+") do
			if (w == "2" and not e.d and not e.wd) or w == "16" or w == "21" then table.insert(parts, CODE_WORDS[w]) end
		end
	end
	local quest = ns.RecipeQuestText(rid, faction, long)
	if quest then table.insert(parts, quest)
	elseif code:find("4", 1, true) then table.insert(parts, "a quest reward (quest and pickup location not verified)") end
	-- A newly resolved quest must not hide other source tags whose details are still missing.
	for w in code:gmatch("[^,]+") do
		if (w == "5" and not (e and e.v)) or w == "1" or w == "6"
			or (not e and (w == "2" or w == "16" or w == "21")) then
			table.insert(parts, CODE_WORDS[w] .. " (source details not verified)")
		end
	end
	if #parts == 0 then
		local words = {}
		for w in code:gmatch("[^,]+") do if CODE_WORDS[w] then table.insert(words, CODE_WORDS[w]) end end
		if #words == 0 then return "Wowhead lists no source for it in Forever: it's usually learned with the profession itself, or isn't obtainable yet (needs " .. skill .. ")" end
		table.insert(parts, table.concat(words, " or ") .. " (no details on where yet)")
	end
	local txt = table.concat(parts, "; ")
	if e and e.lv then
		local lvl = c and c.level
		txt = txt .. ((lvl and lvl < e.lv) and (BAD .. " (the recipe needs character level " .. e.lv .. ", you're " .. lvl .. ")|r") or (" (recipe needs level " .. e.lv .. ")"))
	end
	if item ~= 0 then
		local p = ns.Price(item)
		local lim = e and e.v and ns.IsLimited(item)
		txt = "get " .. (long and ns.ItemLink(item) or ns.ItemName(item)) .. ": " .. txt .. (lim and ns.LimitedNote(item) or (p and (DIM .. "  or AH ~" .. ns.Money(p) .. "|r") or ""))
	end
	return txt .. " (needs " .. skill .. ")"
end

-- where to get an unlearned recipe that a "Hold it" tip waits for
local HoldSourceText
function ns.HoldSourceText(u) return HoldSourceText(u) end
HoldSourceText = function(u)
	local g = ns.GuideFor(u.prof, u.key)
	if g then
		for _, s in ipairs(g.steps) do
			if (s.spell and s.spell == u.rid) or s.name == u.rec.name then return SourceText(u.key, u.prof, s, true) end
		end
	end
	for name, id in pairs(ns.RECIPE_ITEMS) do
		if name:match("^[^:]+: (.+)$") == u.rec.name then
			local p = ns.Price(id)
			if ns.IsLimited(id) then return "buy " .. ns.ItemLink(id) .. ns.LimitedNote(id) end
			return "buy " .. ns.ItemLink(id) .. (p and (DIM .. "  (AH ~" .. ns.Money(p) .. ")|r") or "")
		end
	end
	local t = ns.RecipeSourceText(u.prof, u.rid, u.key, true)
	if t then return t end
	return "I don't know where this one comes from yet (it's not in my recipe data). Ask your " .. u.prof .. " trainer first, a higher-tier one if yours doesn't have it"
end

local function LearnText(key, prof, s)
	local k = ns.KnowsRecipe(key, prof, s)
	if k == true then return GOOD .. "learned|r" end
	if k == false then return BAD .. "not learned yet|r: " .. SourceText(key, prof, s) end
	return DIM .. "how to get it: " .. SourceText(key, prof, s) .. "|r"
end

local function StepIcon(prof, s)
	return SpellIcon(s.spell) or ns.PROF_ICON[prof] or QMARK
end

-- the recipes still to get on the route, in order, with where to get them
local function RecipesToGet(key, prof, g, first)
	local seen, list = {}, {}
	for n = first, #g.steps do
		local s = g.steps[n]
		if not seen[s.name] and s.learn ~= "Known" then
			seen[s.name] = true
			local k = ns.KnowsRecipe(key, prof, s)
			if k ~= true then table.insert(list, { s = s, k = k }) end
		end
	end
	if #list == 0 then return end
	if Section("recipes", "Recipes to get", #list, false, "Every recipe on the route you don't have yet, in the order you'll need them.") then
		if list[1].k == nil then L("    " .. DIM .. "Open your " .. prof .. " window once so I can tick off the ones you already have.|r") end
		for i, e in ipairs(list) do
			local s = e.s
			Row({ icon = StepIcon(prof, s), indent = 0, tag = (i == 1) and "learn" or "later",
				text = ("|cffffffff%s|r  %sneeded at %d|r"):format(s.name, DIM, s.from),
				sub = SourceText(key, prof, s),
				tip = { "Where to get it:", SourceText(key, prof, s, true) } })
		end
	end
end

-- short "where is it" text for a mats row
local function WhereShort(where)
	if #where == 0 then return "" end
	return WhereText(where)
end

local drawContext   -- who can make what, worked out once per redraw
local function MatRow(id, want, indent)
	local have, where = ns.Owned(id)
	local ok = have >= want
	local p = ns.Price(id)
	local tip = {}
	if #where > 0 then table.insert(tip, "Where: " .. WhereText(where)) end
	if p then table.insert(tip, "AH price: " .. ns.Money(p) .. " each") end
	if ns.MaterialAllocation then
		local a=ns.MaterialAllocation(id)
		table.insert(tip,("Allocation: %d current, %d selected next, %d future/alternate reserve, %d free here; %d bought in mail."):format(a.now,a.selected,a.reserve,a.free,a.inTransit))
		local owners={};for name,n in pairs(a.owners) do owners[#owners+1]=name..": "..n end;table.sort(owners);table.insert(tip,table.concat(owners,"; "))
	end
	if not ok and not drawContext then drawContext = ns.ProductionContext() end
	local conversion = not ok and ns.ConversionHint(id, state.char or ns.charKey, drawContext)
	if conversion then table.insert(tip, conversion) end
	local from = ns.MatSourceText(id, state.char or ns.charKey)
	if from then table.insert(tip, "Where to get it: " .. from) end
	local mail = (not ok and ns.InMailbox) and ns.InMailbox(id) or 0
	if mail > 0 then table.insert(tip, mail .. " bought on the AH and still in your mailbox: the AH buy button counts them as yours") end
	if not ok and p then table.insert(tip, "Buying the missing " .. (want - have) .. " costs about " .. ns.Money(p * (want - have))) end
	Row({ icon = ItemIcon(id), item = id, indent = indent, tag = ok and "have" or "missing",
		text = ("%s  %sneed %d|r, have %s%d|r"):format(ns.ItemLink(id), DIM, want, ok and GOOD or BAD, have),
		sub = ok and WhereShort(where) or (BAD .. "missing " .. (want - have) .. "|r" .. (mail > 0 and ("|cffffd100  (" .. mail .. " bought, still in your mailbox)|r") or "") .. (p and (DIM .. "  ~" .. ns.Money(p * (want - have)) .. " on the AH|r") or "")),
		tip = tip, onClick = function() ns.ShowFarm(id,state.char or ns.charKey) end })
	if conversion then L("    " .. NOTE .. conversion .. "|r") end
end

local ViewEndgame, ViewEndgameGather   -- below
local function ViewCraftGuide(key, c, prof, pr, g, todo)
	local skill = pr.skill
	if skill >= ns.ENDGAME_SKILL then return ViewEndgame(key, c, prof, todo) end
	local i = ns.StepIndex(g.steps, skill)
	if not i then return end
	local s = g.steps[i]
	local left = (skill >= s.from) and ns.CraftsLeft(s, skill) or s.crafts
	local capped = pr.max and pr.max < 300 and skill >= pr.max
	local known = ns.KnowsRecipe(key, prof, s)

	-- summary lines for the box
	local missing = 0
	for _, m in ipairs(s.mats) do
		if ns.Owned(m[1]) < math.ceil(m[2] * left) then missing = missing + 1 end
	end
	if capped then
		local need, rank = ns.RankLevel(prof, pr.max)
		table.insert(todo, BAD .. "Capped at " .. pr.max .. ".|r Train " .. (rank or "the next rank") ..
			((need and c.level and c.level < need) and (" (needs level " .. need .. ", you're " .. c.level .. ")") or "") .. " to keep going.")
		table.insert(todo, "After that: make " .. s.name .. " about " .. left .. " times.")
	else
		if known == false then table.insert(todo, NOTE .. "Learn " .. s.name .. " first:|r " .. SourceText(key, prof, s)) end
		table.insert(todo, ("Make %s|cffffffff%s|r about %s%d|r times (skill %d to %d)."):format(known == false and "then " or "", s.name, GOOD, left, s.from, s.to))
		if skill < s.from then table.insert(todo, BAD .. "Nothing in the guide gives skill at " .. skill .. ".|r Use an orange or yellow recipe below to reach " .. s.from .. ".") end
	end
	if missing > 0 then
		table.insert(todo, BAD .. "You're missing " .. Plural(missing, "material") .. ".|r 'Shop: my steps' shows native shopping.")
	else
		table.insert(todo, GOOD .. "You have all the mats for this step.|r Craft it from the CowCraft panel in your profession window.")
	end

	local stepTag = capped and "capped" or (known == false and "learn" or "now")
	if Section("step", capped and "After you train the next rank" or "Current step", nil, false) then
		local tip = { "Recipe: " .. LearnText(key, prof, s) }
		if s.note then table.insert(tip, s.note) end
		Row({ icon = StepIcon(prof, s), tag = stepTag,
			text = ("|cffffffff%s|r  %sskill %d-%d|r"):format(s.name, DIM, s.from, s.to),
			sub = ("Make about %s%d|r.  "):format(GOOD, left) .. (s.note and (NOTE .. s.note .. "|r") or LearnText(key, prof, s)),
			tip = tip })
		for _, m in ipairs(s.mats) do MatRow(m[1], math.ceil(m[2] * left), 24) end
	end

	RecipesToGet(key, prof, g, i)

	local live, at, when = ns.LiveRecipes(key, prof)
	if live then
		if Section("live", "Your recipes that still give skill", #live, false, "Orange or yellow recipes you know, read from your profession window.") then
			if at and at ~= skill then L("    " .. DIM .. "Read at skill " .. (at or 0) .. " (" .. Ago(when) .. "). Open the profession window to refresh colors.|r") end
			if #live == 0 then L("    " .. DIM .. "None are orange or yellow. Follow the current step and train new recipes.|r") end
			for n = 1, math.min(10, #live) do
				local e = live[n]
				local col = DIFF_COLOR[e.rec.diff] or ""
				local made = e.rec.out and ns.ItemLink(e.rec.out) or (col .. e.rec.name .. "|r")
				Row({ icon = e.rec.out and ItemIcon(e.rec.out) or ns.PROF_ICON[prof] or QMARK, item = e.rec.out,
					tag = e.can > 0 and "skill" or "missing",
					text = ("%s  %s%s|r"):format(made, col, e.rec.diff == 0 and "orange (always a skill-up)" or "yellow (usually a skill-up)"),
					sub = e.can > 0 and (GOOD .. "You can make " .. e.can .. "|r") or (DIM .. "Needs " .. MatsText(e.rec.mats) .. "|r") })
			end
		end
	else
		L(DIM .. "Open your " .. prof .. " window on " .. c.name .. " so I can read which recipes are orange or yellow.|r")
	end

	if Section("later", "Coming up", #g.steps - i, true, "The rest of the route to 300, including recipes you haven't learned yet.") then
		for n = i + 1, #g.steps do
			local st = g.steps[n]
			local k = ns.KnowsRecipe(key, prof, st)
			Row({ icon = StepIcon(prof, st), tag = (k == false) and "learn" or "later",
				text = ("%s%d-%d|r  |cffffffff%s|r x%d"):format(DIM, st.from, st.to, st.name, st.crafts),
				sub = MatsText(st.mats, st.crafts),
				tip = { "Recipe: " .. LearnText(key, prof, st) } })
		end
	end

	-- shopping list to 300
	local total, list = {}, {}
	for n = i, #g.steps do
		local st = g.steps[n]
		local l = ns.CraftsLeft(st, skill)
		for _, m in ipairs(st.mats) do
			if not total[m[1]] then table.insert(list, m[1]) end
			total[m[1]] = (total[m[1]] or 0) + math.ceil(m[2] * l)
		end
	end
	local cost, unknown, miss = 0, 0, 0
	for _, id in ipairs(list) do
		local m = math.max(0, total[id] - ns.Owned(id))
		if m > 0 then
			miss = miss + 1
			local p = ns.Price(id)
			if p then cost = cost + p * m else unknown = unknown + 1 end
		end
	end
	local title = "Everything you need to reach 300  " .. DIM .. (miss > 0 and ("(missing " .. miss .. ", ~" .. ns.Money(cost) .. ")") or "(you have it all)") .. "|r"
	if Section("shop", title, nil, true, "Made items like bars or bolts count too. 'Shop: next tiers' shows native shopping.") then
		for _, id in ipairs(list) do MatRow(id, total[id], 0) end
		if unknown > 0 then L("    " .. DIM .. unknown .. " items have no price yet.|r") end
	end
end

local function ViewGatherGuide(prof, pr, gg, todo)
	local skill = pr.skill
	if skill >= ns.ENDGAME_SKILL then return ViewEndgameGather(prof, todo) end
	local i = ns.StepIndex(gg.steps, skill)
	local s = i and gg.steps[i]
	if s then table.insert(todo, ("Gather in |cffffffff%s|r (skill %d to %d)."):format(s.zones, s.from, s.to)) end
	table.insert(todo, DIM .. gg.tip .. "|r")
	if Section("gather", "Where to gather", nil, false) then
		for n = (i or 1), #gg.steps do
			local st = gg.steps[n]
			local tip = {}
			if st.nodes then table.insert(tip, "Nodes: " .. st.nodes) end
			if st.note then table.insert(tip, st.note) end
			if st.classic then table.insert(tip, "(Classic data, no Forever guide for this range yet)") end
			Row({ icon = ns.PROF_ICON[prof] or QMARK, tag = (n == i) and "now" or "later",
				text = ("%s%d-%d|r  |cffffffff%s|r"):format(DIM, st.from, st.to, st.zones),
				sub = st.nodes and (DIM .. st.nodes .. "|r") or st.note, tip = tip })
		end
	end
end

-- ---------------------------------------------------------------------------
-- Guide tab at 300: gold crafts, recipes to get and where, end-game picks (ns.EndgameRecipes)
-- ---------------------------------------------------------------------------
local function EndgameLabel(e) return e.out and ns.ItemLink(e.out) or ("|cffffffff" .. ns.EndgameName(e) .. "|r") end
local function EndgameSource(e, long)
	return ns.RecipeSourceText(e.prof, e.rid, e.key, long) or "no known source yet"
end
local function SpecText(e, max)
	local list = ns.PickSpecs(e)
	local t = table.concat(list, ", ", 1, math.min(max, #list))
	return #list > max and (t .. " and " .. (#list - max) .. " more") or t
end
local function EndgameTip(e, c)
	local tip = { "Where to get it: " .. EndgameSource(e, true) }
	if #e.mats > 0 then table.insert(tip, "Mats: " .. MatsText(e.mats) .. (e.made ~= 1 and (" (makes " .. e.made .. ")") or "")) end
	if e.profit and e.profit > 0 then
		table.insert(tip, ("Mats ~%s, sells for ~%s%s: about %s profit per craft"):format(ns.Money(math.floor(e.cost)), ns.Money(e.price), e.made ~= 1 and " each" or "", ns.Money(math.floor(e.profit))))
		table.insert(tip, "Sales: " .. ns.DemandText(e.demand))
	end
	local cd = ns.CooldownNote(e.rid, ns.EndgameName(e), c)
	if cd then table.insert(tip, "Cooldown: " .. cd) end
	if e.recipePrice then table.insert(tip, ("The recipe is ~%s on the AH: %s to earn that back"):format(ns.Money(e.recipePrice), Plural(e.payback, "craft"))) end
	for _, w in ipairs(e.risk or {}) do table.insert(tip, BAD .. "Careful:|r " .. w) end
	if e.picks then
		local _, gear = ns.PickSpecs(e)
		table.insert(tip, (gear and "In the gear guide for: " or "In the enchant and consumable guide for: ") .. SpecText(e, 30))
	end
	return tip
end
local function EndgameIcon(e) return e.out and ItemIcon(e.out) or SpellIcon(e.rid) or ns.PROF_ICON[e.prof] or QMARK end
local function PayRow(e, c)
	local cd = ns.CooldownNote(e.rid, ns.EndgameName(e), c)
	local why = e.risk and "doubtful price" or e.unproven and "no proof yet that it sells" or e.dear and "the recipe costs more than 20 crafts earn" or e.hard and "the recipe is hard to get for your faction"
	Row({ icon = EndgameIcon(e), item = e.out, tag = "get",
		text = ("%s  %s+%s|r%s per craft (mats %s%s)|r"):format(EndgameLabel(e), GOOD, ns.Money(math.floor(e.profit)), DIM, ns.Money(math.floor(e.cost)) .. DIM, cd and (", " .. cd) or ""),
		sub = (why and (BAD .. "Careful: " .. why .. ".|r ") or "") .. EndgameSource(e), tip = EndgameTip(e, c) })
end
local MAX_ROWS = 40
local function More(list, shown) if #list > shown then L("    " .. DIM .. "and " .. (#list - shown) .. " more.|r") end end

function ViewEndgame(key, c, prof, todo)
	local r = ns.EndgameRecipes(key, prof)
	for rid, e in pairs(c.cooldowns or {}) do
		local rec = ns.ALL_RECIPES[rid]
		if rec and rec[1] == prof and not CooldownLeft(e) then table.insert(todo, GOOD .. e.name .. " is ready.|r") end
	end
	if not r.scanned then
		table.insert(todo, BAD .. "Open your " .. prof .. " window once|r on " .. c.name .. " so I can tell which recipes you already have. Until then everything is listed.")
	end
	if not ns.PriceSourceName() then table.insert(todo, BAD .. "No prices yet:|r open the auction house and click 'Scan my professions' to see what makes gold.") end
	local best = r.gold[1]
	if best and not best.risk then
		table.insert(todo, GOOD .. "Best craft you know:|r " .. ns.ItemLink(best.rec.out) .. ", about " .. ns.Money(math.floor(best.profit)) .. " profit each time" .. (best.cap and (". The AH takes about " .. best.cap .. " right now") or "") .. ".")
	end
	local get = r.get[1]
	if get then
		table.insert(todo, NOTE .. "Best recipe to get:|r " .. EndgameLabel(get) .. ", about " .. ns.Money(math.floor(get.profit)) .. " per craft. " .. EndgameSource(get) .. ".")
	end
	local want
	for _, e in ipairs(r.useful) do if e ~= get then want = e break end end
	if want then
		table.insert(todo, NOTE .. "Most wanted by raiders:|r " .. EndgameLabel(want) .. " (named in " .. #ns.PickSpecs(want) .. " of " .. #ns.GUIDE_SPECS .. " class guides). " .. EndgameSource(want) .. ".")
	end
	if #todo == 0 then table.insert(todo, "Nothing pays better than selling the mats right now, and you have every recipe the class guides name.") end

	if Section("eg_gold", "Make gold with what you know", #r.gold, false, "Recipes you have learned that sell for more than their mats, after the AH cut.") then
		if #r.gold == 0 then L("    " .. DIM .. (r.scanned and "None pays at today's prices. Scan the AH again another day." or "Open your " .. prof .. " window first.") .. "|r") end
		for i = 1, math.min(10, #r.gold) do
			local g = r.gold[i]
			local cd = ns.CooldownNote(g.rid, g.rec.name, c)
			local tip = { "Mats: " .. MatsText(g.rec.mats), "Sales: " .. ns.DemandText(ns.Demand(g.rec.out)), "Make it from the CowCraft panel in your profession window." }
			for _, w in ipairs(g.risk or {}) do table.insert(tip, BAD .. "Careful:|r " .. w) end
			Row({ icon = ItemIcon(g.rec.out), item = g.rec.out, tag = "craft",
				text = ("%s  %s+%s|r%s per craft%s|r"):format(ns.ItemLink(g.rec.out), GOOD, ns.Money(math.floor(g.profit)), DIM, cd and (", " .. cd) or ""),
				sub = (g.risk and (BAD .. "Careful: doubtful price.|r ") or "") .. DIM .. "Mats: " .. MatsText(g.rec.mats) .. "|r", tip = tip })
		end
		More(r.gold, 10)
	end
	if Section("eg_get", "Recipes to get: they make gold", #r.get, false, "Recipes you don't have that earn at least 50 silver per craft over their mats, for things that really sell. Best first: profit, weighed by how well it sells.") then
		if #r.get == 0 then L("    " .. DIM .. "None at today's prices. A fresh AH scan may change that.|r") end
		for i = 1, math.min(12, #r.get) do PayRow(r.get[i], c) end
		More(r.get, 12)
	end
	if Section("eg_useful", "Recipes to get: wanted for raids and dungeons", #r.useful, false, "Crafts that Wowhead's Forever class guides name for gear, enchants or consumables. Most-named first. Good for you, your guild, or selling as a service.") then
		if #r.useful == 0 then L("    " .. DIM .. (ns.GUIDE_PICKS and "You have every one of them." or "No guide data.") .. "|r") end
		for i = 1, math.min(MAX_ROWS, #r.useful) do
			local e = r.useful[i]
			Row({ icon = EndgameIcon(e), item = e.out, tag = "get",
				text = ("%s  %s%s|r"):format(EndgameLabel(e), DIM, e.how .. (e.profit and e.profit >= ns.MONEY_PROFIT and e.money == "get" and (", also +" .. ns.Money(math.floor(e.profit)) .. " per craft") or "")),
				sub = "For " .. SpecText(e, 3) .. ". " .. DIM .. EndgameSource(e) .. "|r", tip = EndgameTip(e, c) })
		end
		More(r.useful, MAX_ROWS)
	end
	if #r.maybe > 0 and Section("eg_maybe", "Might make gold, not proven", #r.maybe, true, "The price looks good, but it may be one seller's dream, nothing shows it sells, or the recipe itself is expensive.") then
		for i = 1, math.min(12, #r.maybe) do PayRow(r.maybe[i], c) end
		More(r.maybe, 12)
	end
	if #r.have > 0 and Section("eg_have", "Raid and dungeon recipes you already have", #r.have, true, "Offer these to your guild or in trade chat.") then
		for i = 1, math.min(MAX_ROWS, #r.have) do
			local e = r.have[i]
			Row({ icon = EndgameIcon(e), item = e.out, tag = "done", text = EndgameLabel(e), sub = DIM .. "For " .. SpecText(e, 3) .. "|r", tip = EndgameTip(e, c) })
		end
		More(r.have, MAX_ROWS)
	end
	if #r.other > 0 and Section("eg_other", "Other high-level recipes you don't have", #r.other, true, "Skill 250 and up, easiest to get first.") then
		for i = 1, math.min(MAX_ROWS, #r.other) do
			local e = r.other[i]
			Row({ icon = EndgameIcon(e), item = e.out, tag = "later", text = ("%s  %s%s|r"):format(EndgameLabel(e), DIM, e.how), sub = DIM .. EndgameSource(e) .. "|r", tip = EndgameTip(e, c) })
		end
		More(r.other, MAX_ROWS)
	end
	if #r.nosource > 0 and Section("eg_nosource", "Named in guides, but nobody lists where to get it yet", #r.nosource, true, "Not obtainable yet, or not recorded by Wowhead and QuestieDB.") then
		for i = 1, math.min(MAX_ROWS, #r.nosource) do
			local e = r.nosource[i]
			Row({ icon = EndgameIcon(e), item = e.out, tag = "later", text = EndgameLabel(e), sub = DIM .. "For " .. SpecText(e, 3) .. (e.skill > ns.ENDGAME_SKILL and (". Needs skill " .. e.skill) or "") .. "|r", tip = EndgameTip(e, c) })
		end
		More(r.nosource, MAX_ROWS)
	end
end

function ViewEndgameGather(prof, todo)
	local list = ns.EndgameGather(prof)
	if #list == 0 then
		table.insert(todo, GOOD .. "Maxed out.|r " .. (ns.PriceSourceName() and "No prices for what you gather yet: scan the auction house." or "Scan the auction house to see what sells best."))
		return
	end
	table.insert(todo, GOOD .. "Worth the most per item:|r " .. ns.ItemLink(list[1].id) .. ", about " .. ns.Money(math.floor(list[1].net)) .. " each. Rare things are worth more but take longer to find.")
	if Section("eg_gather", "What sells best", #list, false, "Price per item after the AH cut. How fast you find it isn't counted. Click a row for places and map pins.") then
		for i = 1, math.min(15, #list) do
			local e = list[i]
			local from = ns.MatSourceText(e.id, state.char or ns.charKey)
			Row({ icon = ItemIcon(e.id), item = e.id, tag = "gather", text = ("%s  %s%s|r%s each|r"):format(ns.ItemLink(e.id), GOOD, ns.Money(math.floor(e.net)), DIM),
				sub = DIM .. (from or "no recorded place") .. "|r", tip = { "Sales: " .. ns.DemandText(e.demand), "Click for all recorded places." },
				onClick = function() ns.ShowFarm(e.id, state.char or ns.charKey) end })
		end
		More(list, 15)
	end
end

local function ViewGuide()
	if not state.char or not ns.db.chars[state.char] then state.char = ns.charKey end
	local c = ns.db.chars[state.char]
	local profs = ProfList(c)
	if not state.prof or not c.profs[state.prof] then state.prof = profs[1] end
	local prof = state.prof
	if not prof or not c.profs[prof] then
		Box("What to do now", { "No professions recorded for " .. c.name .. " yet. Log in that character once." })
		return
	end
	local pr = c.profs[prof]
	local maxed = pr.skill >= ns.ENDGAME_SKILL
	if not maxed then L(DIM .. "Click a material row for character-aware farms, coordinates and acquisition sources.|r") end
	ns.charFaction = c.faction
	local g, gg = ns.GuideFor(prof, c), ns.GATHER_GUIDES[prof]
	-- build the sections first (they fill the summary), then put the box on top
	local todo = {}
	local hint = not maxed and ns.RankHint(prof, pr.skill, pr.max, c)
	if hint then table.insert(todo, NOTE .. hint .. "|r") end
	local top = #lines
	if gg then ViewGatherGuide(prof, pr, gg, todo) end
	if g then
		if gg and not maxed then H(HEAD .. "Smelting|r " .. DIM .. "(gives Mining skill up to 185)|r") end
		ViewCraftGuide(state.char, c, prof, pr, g, todo)
	end
	skipping = false
	local src = (g or gg)
	L("")
	if maxed then
		L(DIM .. "Profit is after the AH cut, at your faction's prices. Recipes named by class guides: Wowhead WoW: Forever, read " .. (ns.GUIDE_READ or "?") .. ". Sources: Wowhead and QuestieDB.|r")
	elseif src then
		L(DIM .. "Route: " .. src.source .. " - " .. src.url .. "|r")
	end
	table.insert(lines, top + 1, ("\001%s %s  %s   %s  |cffffffff%d/%d|r"):format(PIcon(prof), prof, ClassName(c), Bar(pr.skill, pr.max), pr.skill, pr.max or 0))
	table.insert(lines, top + 2, { t = "box", text = maxed and "Maxed: what to do now" or "What to do now", items = todo })
end

local function FilterLine()
	local my = ns.MyProfs()
	if my then
		local list = {}
		for p in pairs(my) do table.insert(list, p) end
		table.sort(list)
		L(DIM .. "Only showing " .. table.concat(list, ", ") .. " (this character's professions, and alts that share them).  /cc filter off shows everything.|r")
	elseif ns.db.settings.filter == false then
		L(DIM .. "Showing every profession.  /cc filter on shows only this character's.|r")
	end
end

local function ViewMats()
	L(DIM .. "Click a material for farms / sources. Choose the farming character there; stock and mail plans stay unchanged.|r")
	local a = ns.Analyze()
	-- missing for the steps each character works on (current step, or more with the step arrows)
	local missing, missCost = {}, 0
	for id, n in pairs(a.need) do
		local nowAmt = 0
		for _, use in ipairs(n.uses) do if use.soon and not use.via then nowAmt = nowAmt + use.amount end end -- raw mats behind a bar aren't "missing"
		local have = ns.Owned(id)
		if nowAmt > have then
			table.insert(missing, { id = id, miss = nowAmt - have })
			local p = ns.Price(id)
			if p then missCost = missCost + p * (nowAmt - have) end
		end
	end
	table.sort(missing, function(x, y) return ns.ItemName(x.id) < ns.ItemName(y.id) end)

	-- group each item's uses by character + profession
	local rows, mails, nowCount = {}, 0, 0
	for _, u in ipairs(a.useful) do
		local groups, order = {}, {}
		for _, use in ipairs(u.need.uses) do
			local gk = use.key .. "|" .. use.prof
			local gr = groups[gk]
			if not gr then
				gr = { name = use.name, key = use.key, prof = use.prof, skill = use.skill, now = 0, later = 0, steps = {}, seen = {} }
				groups[gk] = gr
				table.insert(order, gk)
			end
			if use.soon then gr.now = gr.now + use.amount else gr.later = gr.later + use.amount end
			if not gr.seen[use.step.name] then gr.seen[use.step.name] = true table.insert(gr.steps, use.step.name) end
		end
		local mailTo, anyNow = nil, false
		local tip = {}
		for _, gk in ipairs(order) do
			local gr = groups[gk]
			local holds = false
			for _, w in ipairs(u.where) do if w.key == gr.key then holds = true end end
			if not holds and not mailTo then mailTo = gr.name end
			if gr.now > 0 then anyNow = true end
			table.insert(tip, ("%s %s %d: %d now, %d later (%s)"):format(gr.name, gr.prof, gr.skill, gr.now, gr.later, table.concat(gr.steps, ", ")))
		end
		for _, use in ipairs(u.need.uses) do if use.reason then table.insert(tip, "Reserved: " .. use.reason) break end end
		table.insert(tip, "Where: " .. WhereText(u.where))
		local from = ns.MatSourceText(u.id, state.char or ns.charKey)
		if from then table.insert(tip, "Where to get more: " .. from) end
		local gr = groups[order[1]]
		local sub = gr and ("%s %s: %s%d now|r, %d later"):format(gr.name, gr.prof, gr.now > 0 and GOOD or DIM, gr.now, gr.later) or ""
		local allocation=ns.MaterialAllocation(u.id)
		sub=sub..(" | Current %d / next %d / reserve %d / free here %d / AH mail %d"):format(allocation.now,allocation.selected,allocation.reserve,allocation.free,allocation.inTransit)
		if #order > 1 then sub = sub .. DIM .. "  (+" .. (#order - 1) .. " more)|r" end
		if mailTo then sub = sub .. "  " .. NOTE .. "mail to " .. mailTo .. "|r" mails = mails + 1 end
		if anyNow then nowCount = nowCount + 1 end
		table.insert(rows, { icon = ItemIcon(u.id), item = u.id, tag = mailTo and "mail" or (anyNow and "usenow" or "keep"),
			text = ("%s  %shave %d|r"):format(ns.ItemLink(u.id), u.have >= u.need.total and GOOD or YELLOW, u.have),
			sub = sub, tip = tip, onClick = function() ns.ShowFarm(u.id,state.char or ns.charKey) end })
	end

	local todo = {}
	if #a.useful == 0 then
		table.insert(todo, "Nothing counted yet. Log in your characters and open their banks so I can count.")
	else
		table.insert(todo, Plural(#a.useful, "material") .. " your characters still need for leveling: don't sell " .. (#a.useful == 1 and "it." or "them."))
		if nowCount > 0 then table.insert(todo, GOOD .. Plural(nowCount, "item") .. " " .. Are(nowCount) .. " for the steps you're working on.|r Withdraw selected at your bank previews what you need.") end
		if mails > 0 then table.insert(todo, NOTE .. Plural(mails, "item") .. " " .. Are(mails) .. " needed on another character:|r mail " .. (mails == 1 and "it" or "them") .. " over.") end
	end
	if #missing > 0 then
		table.insert(todo, BAD .. "Missing " .. Plural(#missing, "material") .. " for the steps you're working on|r" .. (missCost > 0 and (" (~" .. ns.Money(missCost) .. " on the AH)") or "") .. ".")
	end
	Box("What to do now", todo)
	FilterLine()

	if #missing > 0 and Section("missing", "Missing for the steps you're working on", #missing, false, "Buy or farm these to finish the steps you picked (current step, or more with the arrows in the bank and AH panels).") then
		for _, m in ipairs(missing) do
			local p = ns.Price(m.id)
			local from = ns.MatSourceText(m.id, state.char or ns.charKey)
			Row({ icon = ItemIcon(m.id), item = m.id, tag = "missing",
				text = ("%s  %sneed %d more|r"):format(ns.ItemLink(m.id), BAD, m.miss),
				sub = p and (DIM .. "about " .. ns.Money(p * m.miss) .. " on the AH|r") or (DIM .. "no AH price yet|r"),
				tip = { p and ("AH price: " .. ns.Money(p) .. " each") or "No AH price yet.", from and ("Where to get it: " .. from) or nil }, onClick = function() ns.ShowFarm(m.id,state.char or ns.charKey) end })
		end
	end
	skipping = false
	if Section("useful", "Keep for leveling", #rows, false, "Counts are all your characters' bags and banks. Hover a row to see which steps use it.") then
		for _, r in ipairs(rows) do Row(r) end
	end
end

local function ViewSell()
	local a = ns.Analyze()
	local reserved = ns.SellingReserve()
	local _, sellingName = ns.SellingTarget()
	Row({tag="mail",text="Optional selling / bank character", sub=sellingName or "Off / unconfigured (click to set up)",
		tip={"Account-local setting. Choose your own known character and enable AH and/or vendor surplus. Mail mats always previews selling mail."}, onClick=ns.ShowSellingCharacter})
	for id, e in pairs(reserved) do
		Row({icon=ItemIcon(id), item=id, tag="mail", text=ns.ItemLink(id) .. " x" .. e.n,
			sub="Mail mats to " .. e.to .. " for " .. e.category .. " sale", tip={"Reserved from automatic source-character sales; excludes crafting and other legitimate needs."}})
	end
	local gear = {}
	for id in pairs(ns.AllOwnedIDs()) do
		local de = ns.DisenchantVerdict(id)
		if de then gear[#gear + 1] = {id=id, verdict=de} end
	end
	table.sort(gear, function(x,y) return x.id < y.id end)
	if #gear > 0 and Section("disenchant", "Gear for disenchanting", #gear, true,
		"Mail mats sends these to your own enchanter first; without one, greens go to a friend who enchants. Check the value first: untick single pieces in the mailbox preview.") then
		for _, e in ipairs(gear) do
			Row({icon=ItemIcon(e.id), item=e.id, tag="keep",
				text=ns.ItemLink(e.id), sub=e.verdict.why, tip={e.verdict.why}})
		end
	end
	local src = ns.PriceSourceName()
	local B = { craft = {}, ah = {}, hold = {}, goldmat = {}, other = {} }
	local total, ahTotal = 0, 0
	for _, s in ipairs(a.surplus) do
		if reserved[s.id] then
			local copy={} for k,v in pairs(s) do copy[k]=v end
			copy.count=math.max(0,s.count-reserved[s.id].n)
			copy.value=s.count>0 and (s.value or 0)*copy.count/s.count or 0
			s=copy
		end
		if s.count > 0 then
			local key = (s.kind == "craft" or s.kind == "ah" or s.kind == "hold" or s.kind == "goldmat") and s.kind or "other"
			table.insert(B[key], s)
			if key ~= "goldmat" then total = total + (s.value or 0) end
			if s.kind == "ah" then ahTotal = ahTotal + (s.value or 0) end
		end
	end

	local todo = {}
	if #B.craft > 0 then
		local s = B.craft[1]
		table.insert(todo, GOOD .. "Craft first:|r " .. Plural(#B.craft, "material") .. " " .. Are(#B.craft) .. " worth more made into something (best: " .. ns.ItemLink(s.craft.use.rec.out) .. ").")
	end
	if #B.ah > 0 then table.insert(todo, YELLOW .. "Sell on the AH:|r " .. Plural(#B.ah, "item") .. ", about " .. ns.Money(ahTotal) .. ". At the auction house, 'Post my sell list' in the CowCraft panel posts them.") end
	-- recipes that would make real money: get these first (one line per recipe, best first)
	local get, seenGet = {}, {}
	for _, s in ipairs(B.hold) do
		local f = s.future
		local k = f.money and (f.use.key .. ":" .. f.use.rid)
		if k and not seenGet[k] then seenGet[k] = true table.insert(get, f) end
	end
	table.sort(get, function(x, y) if x.money ~= y.money then return x.money > y.money end return x.use.rid < y.use.rid end)
	for i = 1, math.min(#get, 3) do
		local f = get[i]
		table.insert(todo, GOOD .. "Get this recipe:|r " .. ns.ItemLink(f.use.rec.out) .. " for " .. f.use.name .. " makes about " .. ns.Money(math.floor(f.money)) .. " per craft. " .. HoldSourceText(f.use))
	end
	table.sort(B.hold, function(x, y)
		local a, b = x.future.money or 0, y.future.money or 0
		if a ~= b then return a > b end
		return x.id < y.id
	end)
	if #B.hold > 0 then table.insert(todo, NOTE .. "Hold:|r " .. Plural(#B.hold, "item") .. " will be worth more once you learn a recipe.") end
	if #B.goldmat > 0 then table.insert(todo, NOTE .. "Kept for big gold crafts:|r " .. Plural(#B.goldmat, "material") .. ". Nothing sells these.") end
	if #B.other > 0 then table.insert(todo, DIM .. Plural(#B.other, "other item") .. ": vendor, keep, or wait for a price scan.|r") end
	if #a.surplus == 0 then table.insert(todo, "Nothing spare to sell right now.") end
	if not src then table.insert(todo, BAD .. "No prices yet,|r so I can only show vendor prices. Open the auction house and click 'Scan my professions'.") end
	if total > 0 then table.insert(todo, "Rough total of everything here: " .. ns.Money(total)) end
	Box("What to do now", todo)
	FilterLine()

	local function Title(s)
		return ("%s x%d%s"):format(ns.ItemLink(s.id), s.count, s.partial and (DIM .. " spare|r") or "")
	end
	local function Base(s, tag, sub, tip)
		table.insert(tip, "Where: " .. WhereText(s.where))
		if s.slowCraft then
			local sc = s.slowCraft
			local why = sc.demand.slow and ("it rarely sells (" .. ns.DemandText(sc.demand) .. ")")
				or ("you already have " .. (sc.demand.have or 0) .. ", about " .. ns.DemandText(sc.demand))
			table.insert(tip, ("Skipped crafting %s (would be ~%s each): %s."):format(ns.ItemName(sc.use.rec.out), ns.Money(sc.perUnit), why))
		end
		if s.learn then
			local u = s.learn.use
			table.insert(tip, ("Would be worth ~%s each if %s learned %s (%s): %s. Nothing is kept for it; /cc holdfor all keeps mats for every unlearned recipe."):format(ns.Money(s.learn.perUnit), u.name, ns.ItemName(u.rec.out), u.prof, HoldSourceText(u)))
		end
		Row({ icon = ItemIcon(s.id), item = s.id, tag = tag, text = Title(s), sub = sub, tip = tip })
	end

	if #B.craft > 0 and Section("craft", "Craft into something worth more", #B.craft, false, "Making these sells for more than the raw mats. Profit already counts the other mats.") then
		for _, s in ipairs(B.craft) do
			local u = s.craft.use
			local d = s.craft.demand
			local tip = { ("About %s per %s crafted, vs %s selling it raw."):format(ns.Money(s.craft.perUnit), ns.ItemName(s.id), s.raw and ns.Money(s.raw) or "no AH price") }
			local also = {}
			for _, m in ipairs(s.craft.others or {}) do table.insert(also, ns.ItemLink(m[1]) .. " x" .. m[2]) end
			if #also > 0 then table.insert(tip, "Each one also uses " .. table.concat(also, ", ") .. ".") end
			table.insert(tip, ns.ItemName(u.rec.out) .. ": " .. ns.DemandText(d) .. (d and d.meh and " (sells slowly: post a few at a time)" or (d and d.cap and "; capped at about 3 days of sales" or "")))
			-- vendor reagents (spices, vials...) you still have to buy for these crafts
			local buy = {}
			for _, m in ipairs(u.rec.mats or {}) do
				if ns.VENDOR_REAGENTS[m[1]] then
					local short = m[2] * s.craft.crafts - ns.Owned(m[1])
					if short > 0 then table.insert(buy, short .. " " .. ns.ItemName(m[1])) end
				end
			end
			if #buy > 0 then table.insert(tip, 1, "Buy " .. table.concat(buy, ", ") .. " from a vendor first ('CowCraft: reagents' on the vendor buys just enough).") end
			local stale = ns.PriceFresh and not (ns.PriceFresh(u.rec.out) and ns.PriceFresh(s.id))
			if stale then table.insert(tip, "Prices aren't from a recent CowCraft scan: scan at the auction house to be sure this still pays.") end
			Base(s, "craft", ("Make %s%d|r %s on %s: ~%s each%s%s%s"):format(GOOD, s.craft.crafts, ns.ItemLink(u.rec.out), u.name, ns.Money(s.craft.perUnit),
				d and d.meh and (YELLOW .. "  sells slowly|r") or "",
				#buy > 0 and (NOTE .. "  buy " .. table.concat(buy, ", ") .. " from a vendor first|r") or "",
				stale and (DIM .. "  (old prices)|r") or ""), tip)
		end
	end
	skipping = false
	if #B.ah > 0 and Section("ah", "Sell on the AH", #B.ah, false, "Not needed for leveling and worth more on the AH than at a vendor.") then
		for _, s in ipairs(B.ah) do
			local tip = { ("Listed at about %s each. After the 5%% AH cut and the deposit risk you keep about %s (%s total)."):format(ns.Money(s.raw), ns.Money(math.floor(s.net or s.raw)), ns.Money(s.value)) }
			if s.demand then table.insert(tip, ns.DemandText(s.demand)) end
			Base(s, "sell", ("~%s each, ~%s net total%s"):format(ns.Money(s.raw), ns.Money(math.floor(s.value)),
				s.demand and s.demand.slow and (BAD .. "  slow seller|r") or ""), tip)
		end
	end
	skipping = false
	local finds = ns.NeutralFinds()
	if #finds > 0 and Section("neutral", "May pay more on the cross-faction AH", #finds, true, "Things you own or can make, by what you'd keep after that house's 15% cut and five times higher deposit. These are asking prices: check how it sells before moving a lot.") then
		for i = 1, math.min(#finds, 25) do
			local f = finds[i]
			local d = f.sales
			local sold = (d.sold + d.expired) > 0 and ("  you sold %d, %d expired there"):format(d.sold, d.expired) or ""
			Row({ icon = ItemIcon(f.id), item = f.id, tag = "sell", text = ns.ItemLink(f.id),
				sub = ("keep ~%s there, ~%s on your AH%s"):format(ns.Money(math.floor(f.neutral)), ns.Money(math.max(0, math.floor(f.faction))), DIM .. sold .. "|r"),
				tip = { ("Cross-faction AH: listed at %s, scanned %s. %s: listed at %s."):format(ns.Money(f.np), ns.AgeText(f.nage or 0), ns.HouseName(), ns.Money(f.fp)),
					"Sell advice, Mail mats and the bank still go by your own faction's auction house." } })
		end
	end
	skipping = false
	if #B.hold > 0 and Section("hold", "Hold for a recipe", #B.hold, false, "For recipes that still give skill-ups, and recipes that make real money (get those first).") then
		for _, s in ipairs(B.hold) do
			local u = s.future.use
			local where = HoldSourceText(u)
			local tip = { ("Once %s learns %s (%s), each one is worth about %s vs %s now."):format(u.name, ns.ItemName(u.rec.out), u.prof, ns.Money(s.future.perUnit), s.raw and ns.Money(s.raw) or "no AH price"),
				"Get the recipe: " .. where, "/cc hold keeps it off this list for good." }
			Base(s, "hold", (s.future.money and (GOOD .. "Get this recipe first.|r ") or "") .. ("Worth ~%s each once %s learns %s"):format(ns.Money(s.future.perUnit), u.name, ns.ItemLink(u.rec.out)), tip)
		end
	end
	skipping = false
	if #B.goldmat > 0 and Section("goldmat", "Kept for big gold crafts", #B.goldmat, false, "Mats of your professions' money makers: never vendored, posted or given away. /cc goldmats <item> lets one be sold after all.") then
		for _, s in ipairs(B.goldmat) do
			local tip = {}
			for _, u in ipairs(ns.GoldMat(s.id) or {}) do
				table.insert(tip, ("%s: %s (%s)%s"):format(ns.ItemName(u.out), ns.db.chars[u.key].name or "?", u.prof, u.ready and "" or ", not learned yet or skill too low"))
			end
			local why = ns.GoldMatWhy(s.id)
			Base(s, "keep", why:sub(1, 1):upper() .. why:sub(2), tip)
		end
	end
	skipping = false
	if #B.other > 0 and Section("other", "Vendor, keep, or no price yet", #B.other, false) then
		for _, s in ipairs(B.other) do
			if s.kind == "keep" then
				Base(s, "keep", DIM .. "Vendor-bought reagent: keep a few for crafting, or sell it back|r", {})
			elseif s.kind == "vendor" and ns.VENDOR_REAGENTS[s.id] then
				Base(s, "vendor", (ns.AccountUser(s.id) and "Vendor the extra: more than your characters keep on hand" or "Vendor it: none of your characters has a recipe or guide step for it") .. " (" .. ns.Money(s.vendor) .. " each)", {})
			elseif s.kind == "vendor" then
				Base(s, "vendor", ("Vendor it: AH price %s is below vendor %s"):format(ns.Money(s.raw), ns.Money(s.vendor)), {})
			elseif s.kind == "vendor_or_ah" then
				Base(s, "noprice", ("No AH price yet: post after a price scan, or vendor for %s each"):format(ns.Money(s.vendor)), {})
			else
				Base(s, "noprice", "No price data: post it on the AH after a price scan", {})
			end
		end
	end
	skipping = false
	local holds = ns.db.settings.hold or {}
	local nh = 0
	for _ in pairs(holds) do nh = nh + 1 end
	if nh > 0 and Section("holdlist", "Your hold list", nh, true, "Never suggested for selling. Right-click one (or /cc unhold <item>) to release it.") then
		for id, n in pairs(holds) do
			Row({ icon = ItemIcon(id), item = id, tag = "hold", text = ns.ItemLink(id), sub = n == 0 and "keeping all of it" or ("keeping " .. n) })
		end
	end
	skipping = false
	L("")
	L(DIM .. "Craft and hold ideas use the recipes in your characters' profession windows (open each one once to record them).|r")
end

local function ViewHelp()
	ns.db.settings.seenHelp = true
	Box("Welcome to CowCraft", {
		"CowCraft keeps track of every character's professions and the mats in their bags and banks, then tells you what to " ..
			GOOD .. "level|r, what to " .. GOOD .. "craft|r, what to " .. NOTE .. "keep|r and what to " .. YELLOW .. "sell|r.",
		"To start: log in each character once, open their bank once, and open each profession window once.",
		"Each tab starts with a " .. HEAD .. "What to do now|r box. Hover any row for details, click a section header to fold it.",
		"Tick " .. HEAD .. "Show details|r (top right) to see every detail without hovering.",
	})
	if Section("tabs", "The tabs") then
		local T = {
			{ "overview", "Overview", "Interface\\Icons\\INV_Misc_Book_09", "All your characters and professions at a glance. Click a profession to open its guide." },
			{ "guide", "Guide", "Interface\\Icons\\INV_Misc_Note_01", "Leveling: the step you're on, the mats it needs, recipes to get and where, and a shopping list to 300. At 300 it turns into an end-game guide: what makes gold, and which recipes to get and where." },
			{ "mats", "Mats to keep", "Interface\\Icons\\INV_Misc_Bag_10", "Things your characters will still use for leveling, so you don't sell them by mistake." },
			{ "sell", "Sell / AH", "Interface\\Icons\\INV_Misc_Coin_02", "Spare mats: what to craft into something worth more, what to sell, what to hold." },
		}
		for _, t in ipairs(T) do
			Row({ icon = t[3], text = HEAD .. t[2] .. "|r", sub = t[4], tip = { "Click to open " .. t[2] .. "." },
				onClick = function() state.tab = t[1] ns.Refresh() end })
		end
	end
	if Section("tags", "What the tags mean") then
		local T = {
			{ "now", "The thing to do next." }, { "learn", "Learn this recipe (or rank) before you can do the step." }, { "get", "A recipe worth getting once the profession is maxed." },
			{ "capped", "Your skill is at its cap: train the next rank." },
			{ "missing", "You don't have enough of this yet." }, { "have", "You have enough." },
			{ "craft", "Make it into something that sells for more than the raw mats." },
			{ "sell", "Not needed for leveling: sell it on the AH." },
			{ "hold", "Worth more later, once you learn a recipe that uses it." },
			{ "keep", "Hang on to it, one of your characters needs it." }, { "usenow", "Needed for the step you're on now." },
			{ "mail", "Another character needs it: mail it over." }, { "skill", "A recipe you know that still gives skill." },
		}
		for _, t in ipairs(T) do Row({ tag = t[1], text = t[2] }) end
	end
	if Section("buttons", "Buttons in other windows") then
		Row({ icon = "Interface\\Icons\\Trade_Alchemy", text = HEAD .. "Profession window|r", sub = "A CowCraft panel with craft buttons for leveling and for gold, and 'Buy vendor reagents'." })
		Row({ icon = "Interface\\Icons\\INV_Misc_Bag_10", text = HEAD .. "Bank|r", sub = "Deposit spare mats, or withdraw what you need now. You always see the list first." })
		Row({ icon = "Interface\\Icons\\INV_Misc_Coin_01", text = HEAD .. "Vendor|r", sub = "'CowCraft: reagents' buys vials, thread and so on, only as many as your mats can use." })
		Row({ icon = "Interface\\Icons\\INV_Misc_Coin_03", text = HEAD .. "Auction house|r", sub = "A CowCraft panel next to the AH: scan prices for this character's crafts, buy missing mats, and post your sell list. Review and click each buy or post. TSM and Auctionator are optional." })
		Row({ icon = "Interface\\Icons\\INV_Misc_Note_01", text = HEAD .. "Shop buttons|r", sub = "Guide: native shopping preview and live buying at the AH; optional exports in Settings." })
		Row({ icon = "Interface\\Icons\\INV_Misc_Coin_02", text = HEAD .. "Send sell list to TSM|r", sub = "On the Sell / AH tab: TSM posts your spare mats with its own undercut and price floor." })
	end
	if Section("cmds", "Slash commands", nil, true) then
		L("/cc  opens this window.  /cc guide, /cc mats, /cc sell, /cc help open a tab.")
		L("/cc filter on|off  only this character's professions, or everything.")
		L("/cc hold [item] 40  keep 40 (or all) of an item off the sell list.  /cc unhold [item]")
		L("/cc goldmats on|off, or /cc goldmats <item>  never sell the mats of your professions' big gold crafts (Arcane Crystal, Felcloth, Deeprock Salt...); an item switches that one off or on again")
		L("/cc holdfor soon|all|none  which recipes you have not learned keep their mats: ones that still give skill-ups or make real money (soon), all, or none")
		L("/cc cap 150  most you'll pay when buying, in % of the usual price.  /cc floor 70  least you'll post for.  /cc duration 24  auction length.  /cc scanage 60  skip prices scanned in the last 60 min.")
		L("/cc mailto  who gets each profession's mats (/cc mailto leatherworking Bertha, or clear).  /cc mailconfirm  list before mailing on/off.  /cc mailfriends  friends included automatically on/off.  /cc needs  friends' needs (off|on to stop sharing yours).")
		L("/cc find <items>  ask friends' CowCraft who has spare of them (only spare after their leveling).  /cc found  list answers.  /cc want <n> <item>  request it.")
		L("/cc item <link>  how CowCraft sees one item (recipe level, who learns it, bank or bags).")
		L("/cc request  ask friends' CowCraft for the mats you're missing for one recipe (also the Ask friends button at the mailbox).  /cc metalfirst engineering|blacksmithing  who gets bars first.  /cc tiers on|off  keep only the current + next tier (on) or the whole route.  /cc route easiest|tested <profession> [character]  which Wowhead route that profession follows (default Easiest).")
		L("Conversions use learned recipes scanned on the character that can craft them. Open that profession and /cc scan; train missing conversions. Unverified conversion materials stay reserved, without ready withdrawals or make-it-yourself shopping. Bank movements still take whole stacks.")
		L("Material donations cover both available routes (overlapping quantities use the larger requirement). Alternative-route materials stay protected as reserve stock; guide shopping and current-step withdrawals follow the selected route.")
		L("/cc selling  optional selling / bank character setup. Also on Sell / AH and mailbox Recipients. Choose an own known character, enable auction and/or vendor surplus independently. Off by default; Mail mats previews every selling mail. Clear disables both.")
		L("/cc share  guildmates with CowCraft share their latest AH scans (on by default).  /cc share off  stop.  /cc share Name  send yours to a friend. The cross-faction AH (Booty Bay, Gadgetzan, Everlook) is shared separately.")
		L("/cc house  which auction house you have open.  /cc house faction|neutral  correct it for this auctioneer.")
		L("/cc transmute  transmute cooldown alarm.  /cc scan  rescan.  /cc tooltip  item tooltip lines on/off.")
	end
end

-- ---------------------------------------------------------------------------
-- Frame
-- ---------------------------------------------------------------------------

local pool = {}
local toolbarButtons = {}
local scroll

local function ToolbarButton(i)
	local b = toolbarButtons[i]
	if not b then
		b = CreateFrame("Button", nil, frame.toolbar, "UIPanelButtonTemplate")
		b:SetHeight(22)
		toolbarButtons[i] = b
	end
	b:Show()
	return b
end

-- character and profession buttons above the Guide view
local function BuildToolbar()
	local bar = frame.toolbar
	for _, b in ipairs(toolbarButtons) do b:Hide() end
	if not frame.tsmButton then
		local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		b:SetSize(160, 24)
		b:SetText("Send sell list to TSM")
		-- right after the last tab, so it can't slide over "Sell / AH" on a narrow window
		b:SetPoint("LEFT", frame.tabs[#frame.tabs], "RIGHT", 8, 0)
		b:SetScript("OnClick", function() ns.ShowTSMExport() end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Send sell list to TSM")
			GameTooltip:AddLine("Gives you a TSM import string with everything here that's ready for the AH, so TSM can post it with your undercut and price floor.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		frame.tsmButton = b
	end
	frame.tsmButton:SetShown(state.tab == "sell" and TSM_API ~= nil)
	if state.tab ~= "guide" then
		bar:Hide()
		if frame.buyStep then frame.buyStep:Hide() frame.buyAll:Hide() end
		if frame.routeButton then frame.routeButton:Hide() end
		scroll:SetPoint("TOPLEFT", 14, -70)
		return
	end
	bar:Show()
	if not state.char or not ns.db.chars[state.char] then state.char = ns.charKey end
	local c = ns.db.chars[state.char]
	local profs = ProfList(c)
	if not state.prof or not c.profs[state.prof] then state.prof = profs[1] end
	-- shopping buttons (crafting professions only)
	if not frame.buyStep then
		local function mk(text, tip, all)
			local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
			b:SetSize(150, 22)
			b:SetText(text)
			b:SetScript("OnClick", function() ns.ShowShopping(state.char, state.prof, all) end)
			b:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:SetText(text)
				GameTooltip:AddLine(tip, 1, 1, 1, true)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			return b
		end
		frame.buyAll = mk("Shop: next tiers", "Native buy-or-make shopping preview of your missing leveling stock (this tier + next; /cc tiers off = all the way to 300), with a price cap per item. You see the list and total first.", true)
		frame.buyStep = mk("Shop: my steps", "Native buy-or-make shopping preview of the mats still missing for the steps you picked for this profession (the arrows in the AH and bank panels: current step up to the next 10), with a price cap per item. You see the list and total first.", false)
	end
	-- which Wowhead route this character follows for the selected profession
	if not frame.routeButton then
		local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
		b:SetSize(150, 22)
		b:SetScript("OnClick", function()
			ns.SetRoute(state.char, state.prof, ns.RouteOf(state.char, state.prof) == "easiest" and "tested" or "easiest")
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Leveling route")
			GameTooltip:AddLine("Tried & Tested: the route Wowhead's writers played in Forever.", 1, 1, 1, true)
			GameTooltip:AddLine("Easiest: Wowhead's calculated planner (experimental): fewer crafts, but it doesn't know prices and some recipes need reputation.", 1, 1, 1, true)
			GameTooltip:AddLine("Click to switch for this profession on this character. Easiest is the default. Guide and shopping follow this choice; shared donations cover both available routes.", 0.6, 0.6, 0.6, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		frame.routeButton = b
	end
	frame.routeButton:SetText(ns.RouteOf(state.char, state.prof) == "easiest" and "Route: Easiest" or "Route: Tried & Tested")
	-- both are about leveling: gone once the profession is maxed
	local leveling = state.prof and c.profs[state.prof].skill < ns.ENDGAME_SKILL
	local canShop = leveling and ns.CRAFT_GUIDES[state.prof] and true or false
	local canRoute = leveling and ns.EASIEST_GUIDES and ns.EASIEST_GUIDES[state.prof] and true or false
	frame.buyStep:SetShown(canShop)
	frame.buyAll:SetShown(canShop)
	frame.routeButton:SetShown(canRoute)

	-- flow layout: character tabs, then profession tabs, wrapping to a new row when a row is full;
	-- the Route/Shop buttons go at the right end of the first row with room for them, else on a row of their own
	local W = bar:GetWidth()
	if not W or W < 100 then W = frame:GetWidth() - 28 end
	local ROW, GAP = 26, 4
	local rows = {} -- used width per row
	local row = 0
	local function place(b, newRow)
		local w = b:GetWidth()
		if newRow or (rows[row] or 0) > 0 and rows[row] + GAP + w > W then row = row + 1 end
		rows[row] = rows[row] or 0
		local x = rows[row] > 0 and rows[row] + GAP or 0
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -(row - 1) * ROW)
		rows[row] = x + w
	end
	local n = 0
	local first = true
	for _, key in ipairs(ns.Chars()) do
		local ch = ns.db.chars[key]
		n = n + 1
		local b = ToolbarButton(n)
		b:SetText(key == state.char and ClassName(ch) or ("|cff909090" .. ch.name .. "|r"))
		b:SetWidth(math.max(80, b:GetFontString():GetStringWidth() + 24))
		place(b, first)
		first = false
		if key == state.char then b:LockHighlight() else b:UnlockHighlight() end
		b:SetScript("OnClick", function() state.char = key state.prof = nil ns.Refresh() end)
	end
	first = true
	for _, p in ipairs(profs) do
		n = n + 1
		local b = ToolbarButton(n)
		local pr = c.profs[p]
		b:SetText(PIcon(p) .. " " .. (p == state.prof and ("|cffffffff" .. p .. "|r") or ("|cff909090" .. p .. "|r")) .. " " .. pr.skill)
		b:SetWidth(b:GetFontString():GetStringWidth() + 24)
		place(b, first)
		first = false
		if p == state.prof then b:LockHighlight() else b:UnlockHighlight() end
		b:SetScript("OnClick", function() state.prof = p ns.Refresh() end)
	end
	if row == 0 then row = 1 rows[1] = 0 end
	-- right-hand cluster, laid out right to left
	local cluster = {}
	for _, b in ipairs({ frame.buyAll, frame.buyStep, frame.routeButton }) do
		if b:IsShown() then
			b:SetWidth(math.max(100, b:GetFontString():GetStringWidth() + 24))
			table.insert(cluster, b)
		end
	end
	if #cluster > 0 then
		local cw = -GAP
		for _, b in ipairs(cluster) do cw = cw + b:GetWidth() + GAP end
		local target
		for r = 1, row do
			if rows[r] + 12 + cw <= W then target = r break end
		end
		if not target then row = row + 1 target = row end
		local x = 0
		for _, b in ipairs(cluster) do
			b:ClearAllPoints()
			b:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -x, -(target - 1) * ROW)
			x = x + b:GetWidth() + GAP
		end
	end
	bar:SetHeight(row * ROW)
	scroll:SetPoint("TOPLEFT", 14, -(72 + row * ROW + 2))
end

local function ShowRowTip(r)
	local e = r.e
	if not e then return end
	if e.t == "sec" then
		GameTooltip:SetOwner(r, "ANCHOR_TOPLEFT")
		GameTooltip:SetText((e.text or ""):gsub("|T.-|t", ""), 1, 0.82, 0)
		if e.hint then GameTooltip:AddLine(e.hint, 1, 1, 1, true) end
		GameTooltip:AddLine(e.closed and "Click to show this section." or "Click to fold this section.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	elseif e.t == "row" and e.tip and #e.tip > 0 then
		GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
		GameTooltip:SetText(e.text or "", 1, 1, 1, 1, true)
		if e.sub and e.sub ~= "" then GameTooltip:AddLine(e.sub, 0.8, 0.8, 0.8, true) end
		GameTooltip:AddLine(" ")
		for _, t in ipairs(e.tip) do GameTooltip:AddLine(t, 1, 0.82, 0.5, true) end
		ns.KeepHint(e)
		GameTooltip:Show()
	elseif e.t == "row" and e.item then
		GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink("item:" .. e.item)
		ns.KeepHint(e)
		GameTooltip:Show()
	end
end

-- Sell tab: right-click an item row to keep it (never suggested for selling), again to release it
function ns.KeepHint(e)
	if state.tab ~= "sell" or not e.item then return end
	local held = ns.db.settings.hold and ns.db.settings.hold[e.item]
	GameTooltip:AddLine(held and "Right-click: stop keeping it (it can show up to sell again)" or "Right-click: keep it, never suggest selling it", 0.4, 0.8, 1, true)
end

local function ToggleKeep(id)
	ns.db.settings.hold = ns.db.settings.hold or {}
	if ns.db.settings.hold[id] then
		ns.db.settings.hold[id] = nil
		ns.say(ns.ItemLink(id) .. " is no longer kept: it can show up to sell again.")
	else
		ns.db.settings.hold[id] = 0
		ns.say(ns.ItemLink(id) .. ": keeping all of it. It won't be suggested for selling, posting or banking as spare. Right-click it in 'Your hold list' to undo.")
	end
	GameTooltip:Hide()
	ns.Changed()
end

local OnLink -- set below

local function GetRow(i)
	local r = pool[i]
	if r then return r end
	r = CreateFrame("Button", nil, content)
	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints()
	-- hover: a faint warm tint (a plain colour texture; vertex alpha isn't honoured on highlights)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	r.hl:SetColorTexture(1, 0.85, 0.4, 0.08)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.tagbg = r:CreateTexture(nil, "ARTWORK")
	r.tagbg:SetTexture(WHITE8)
	r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.text = r:CreateFontString(nil, "OVERLAY")
	r.text:SetJustifyH("LEFT")
	r.text:SetWordWrap(true)
	r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.sub:SetJustifyH("LEFT")
	r.sub:SetWordWrap(true)
	r.sub:SetTextColor(0.78, 0.78, 0.78)
	r:SetHyperlinksEnabled(true)
	r:SetScript("OnHyperlinkClick", function(self, ...) OnLink(self, ...) end)
	r:SetScript("OnHyperlinkEnter", function(self, linkStr)
		if linkStr:match("^item:") then
			GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
			GameTooltip:SetHyperlink(linkStr)
			GameTooltip:Show()
		elseif linkStr:match("^cowcraft:pin:") then
			local p = ns.PinInfo(linkStr:match("^cowcraft:pin:(%d+)"))
			GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
			GameTooltip:SetText("Map pin")
			if p then GameTooltip:AddLine("Click to put a map pin on " .. (p.name or "this spot") .. " in " .. (p.zone or "?") .. ".", 1, 1, 1, true) end
			GameTooltip:Show()
		end
	end)
	r:SetScript("OnHyperlinkLeave", function(self)
		GameTooltip:Hide()
		if self:IsMouseOver() then ShowRowTip(self) end
	end)
	r:SetScript("OnEnter", ShowRowTip)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnClick", function(self, button)
		local e = self.e
		if not e then return end
		if button == "RightButton" then
			if state.tab == "sell" and e.t == "row" and e.item then ToggleKeep(e.item) end
			return
		end
		if e.t == "sec" then
			local st = ns.db.settings
			st.collapsed = st.collapsed or {}
			st.collapsed[e.key] = not e.closed
			GameTooltip:Hide()
			ns.Refresh()
		elseif e.onClick then
			e.onClick()
		end
	end)
	pool[i] = r
	return r
end

local function Render()
	if not frame or not frame:IsShown() then return end
	BuildToolbar()
	lines = {}
	drawContext = nil
	skipping = false
	local ok, err = pcall(function()
		if state.tab == "overview" then ViewOverview()
		elseif state.tab == "guide" then ViewGuide()
		elseif state.tab == "mats" then ViewMats()
		elseif state.tab == "help" then ViewHelp()
		else ViewSell() end
	end)
	skipping = false
	if ok and ns.ContextText then
		table.insert(lines,1,{t="row",tag="keep",text="Context / Settings / Recovery",sub=ns.ContextText(state.tab=="guide" and state.char or ns.charKey,state.tab=="guide" and state.prof or nil),tip={"Click to change existing choices or recover an exclusion / panel position. Prices are estimates; Easiest is a fixed craft-count route, not a live cheapest-route guarantee."},onClick=function() ns.ShowSettings(state.tab=="guide" and state.char or ns.charKey,state.tab=="guide" and state.prof or nil) end})
	end
	if not ok then
		lines = { BAD .. "CowCraft error: " .. tostring(err) .. "|r" }
	end
	local details = ns.db.settings.details
	local W = scroll:GetWidth()
	content:SetWidth(W)
	local y, zebra = 0, false
	for i, e in ipairs(lines) do
		local r = GetRow(i)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
		r:SetWidth(W)
		r.icon:Hide() r.tag:Hide() r.tagbg:Hide() r.sub:Hide()
		r.icon:SetTexCoord(0, 1, 0, 1)
		r.text:ClearAllPoints() r.sub:ClearAllPoints()
		local h, gapBefore, gapAfter = 0, 0, 0
		if type(e) == "string" then
			r.e = nil
			r.hl:SetShown(false)
			r.bg:SetColorTexture(0, 0, 0, 0)
			local header = e:sub(1, 1) == "\001"
			if header then e = e:sub(2) gapBefore = (i > 1) and 6 or 0 end
			r.text:SetFontObject(header and GameFontNormalLarge or GameFontHighlight)
			r.text:SetPoint("TOPLEFT", 4, -2)
			r.text:SetWidth(W - 8)
			r.text:SetText(e == "" and " " or e)
			h = math.max(header and 18 or 12, r.text:GetStringHeight()) + 4
			zebra = false
		elseif e.t == "box" then
			r.e = e
			r.hl:SetShown(false)
			r.bg:SetColorTexture(0.16, 0.13, 0.03, 0.9)
			r.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
			r.icon:SetSize(28, 28)
			r.icon:SetPoint("TOPLEFT", 8, -8)
			r.icon:Show()
			r.text:SetFontObject(GameFontHighlight)
			r.text:SetPoint("TOPLEFT", 44, -8)
			r.text:SetWidth(W - 54)
			local t = { HEAD .. e.text .. "|r" }
			for _, it in ipairs(e.items) do table.insert(t, "|cffffd100•|r " .. it) end
			r.text:SetText(table.concat(t, "\n"))
			r.text:SetSpacing(3)
			h = math.max(44, r.text:GetStringHeight() + 16)
			gapAfter = 6
		elseif e.t == "sec" then
			r.e = e
			r.hl:SetShown(true)
			r.bg:SetColorTexture(0.22, 0.20, 0.30, 0.85)
			r.icon:SetTexture(e.closed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
			r.icon:SetSize(14, 14)
			r.icon:SetPoint("LEFT", 6, 0)
			r.icon:Show()
			r.text:SetFontObject(GameFontNormal)
			r.text:SetPoint("LEFT", 26, 0)
			r.text:SetWidth(W - 32)
			r.text:SetSpacing(0)
			r.text:SetText(e.text .. (e.count and ("  |cffa0a0a0(" .. e.count .. ")|r") or ""))
			h = 22
			gapBefore = (i > 1) and 6 or 0
			gapAfter = 2
			zebra = false
		else -- row
			r.e = e
			r.hl:SetShown(((e.tip or e.item or e.onClick)) and true or false)
			zebra = not zebra
			r.bg:SetColorTexture(1, 1, 1, zebra and 0.04 or 0)
			local x = 6 + (e.indent or 0)
			if e.icon then
				r.icon:SetTexture(e.icon)
				r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				r.icon:SetSize(24, 24)
				r.icon:SetPoint("TOPLEFT", x, -4)
				r.icon:Show()
				x = x + 30
			end
			if e.tag and ns.TAGS[e.tag] then
				local tg = ns.TAGS[e.tag]
				r.tag:SetText(tg[1])
				local tw = math.max(52, r.tag:GetStringWidth() + 12)
				r.tagbg:SetVertexColor(tg[2], tg[3], tg[4], 0.9)
				r.tagbg:SetSize(tw, 15)
				r.tagbg:SetPoint("TOPLEFT", x, -5)
				r.tag:ClearAllPoints()
				r.tag:SetPoint("CENTER", r.tagbg, "CENTER", 0, 0)
				r.tagbg:Show() r.tag:Show()
				x = x + tw + 8
			end
			r.text:SetFontObject(GameFontHighlight)
			r.text:SetSpacing(0)
			r.text:SetPoint("TOPLEFT", x, -5)
			r.text:SetWidth(W - x - 6)
			r.text:SetText(e.text or "")
			h = r.text:GetStringHeight() + 8
			local sub = e.sub or ""
			if details and e.tip and #e.tip > 0 then
				sub = (sub ~= "" and (sub .. "\n") or "") .. DIM .. table.concat(e.tip, "\n") .. "|r"
			end
			if sub ~= "" then
				r.sub:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -2)
				r.sub:SetWidth(W - x - 6)
				r.sub:SetText(sub)
				r.sub:Show()
				h = h + r.sub:GetStringHeight() + 2
			end
			h = math.max(e.icon and 32 or 24, h + 2)
		end
		y = y + gapBefore
		r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
		r:SetHeight(h)
		r:Show()
		y = y + h + gapAfter
	end
	for i = #lines + 1, #pool do pool[i]:Hide() pool[i].e = nil end
	content:SetHeight(math.max(1, y))
	for _, b in ipairs(frame.tabs) do
		if b.key == state.tab then b:LockHighlight() else b:UnlockHighlight() end
	end
	if frame.helpButton then
		if state.tab == "help" then frame.helpButton:LockHighlight() else frame.helpButton:UnlockHighlight() end
	end
end
ns.Refresh = Render

OnLink = function(self, linkStr, text, button)
	local kind, a1, a2 = linkStr:match("^cowcraft:([^:]*):([^:]*):?(.*)$")
	if kind then
		if kind == "pin" then return ns.SetPin(a1) end
		if kind == "guide" then
			state.tab, state.char, state.prof = "guide", a1, a2
		end
		Render()
		return
	end
	if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
		local _, l = ns.GetItemInfo(linkStr)
		ChatEdit_InsertLink(l or text)
		return
	end
	SetItemRef(linkStr, text, button)
end

local function SavePosition()
	local st = ns.db.settings
	st.frame = st.frame or {}
	local point, _, rel, x, y = frame:GetPoint()
	st.frame.point, st.frame.rel, st.frame.x, st.frame.y = point, rel, x, y
	st.frame.w, st.frame.h = frame:GetWidth(), frame:GetHeight()
end

local function Build()
	frame = CreateFrame("Frame", "CowCraftFrame", UIParent, "BackdropTemplate")
	local st = ns.db.settings.frame or {}
	frame:SetSize(st.w or 760, st.h or 560)
	frame:SetPoint(st.point or "CENTER", UIParent, st.rel or "CENTER", st.x or 0, st.y or 0)
	frame:SetFrameStrata("HIGH")
	frame:SetMovable(true)
	frame:SetResizable(true)
	if frame.SetResizeBounds then frame:SetResizeBounds(740, 380, 1400, 1000) end
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function() frame:StopMovingOrSizing() SavePosition() end)
	frame:SetClampedToScreen(true)
	frame:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 16, edgeSize = 24,
		insets = { left = 6, right = 6, top = 6, bottom = 6 },
	})
	frame:SetBackdropColor(0.04, 0.04, 0.07, 0.96)
	tinsert(UISpecialFrames, "CowCraftFrame")

	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(24, 24)
	icon:SetPoint("TOPLEFT", 14, -12)
	icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
	title:SetText("CowCraft |cffa0a0a0- professions for all your characters|r")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- "How to use" button and "Show details" tick box on the title row
	local help = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	help:SetSize(100, 22)
	help:SetText("? How to use")
	help:SetPoint("TOPRIGHT", -34, -12)
	help:SetScript("OnClick", function() state.tab = (state.tab == "help") and "overview" or "help" Render() end)
	frame.helpButton = help
	local det = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
	det:SetSize(22, 22)
	det:SetPoint("RIGHT", help, "LEFT", -96, 0)
	local detText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	detText:SetPoint("LEFT", det, "RIGHT", 2, 0)
	detText:SetText("Show details")
	det:SetChecked(ns.db.settings.details and true or false)
	det:SetScript("OnClick", function(self) ns.db.settings.details = self:GetChecked() and true or nil Render() end)
	det:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Show details")
		GameTooltip:AddLine("Shows every row's details under it, instead of only when you hover.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	det:SetScript("OnLeave", function() GameTooltip:Hide() end)

	frame.tabs = {}
	local tabs = { { "overview", "Overview" }, { "guide", "Guide" }, { "mats", "Mats to keep" }, { "sell", "Sell / AH" } }
	local prev
	for _, t in ipairs(tabs) do
		local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		b:SetSize(130, 24)
		b.key = t[1]
		b:SetText(t[2])
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 14, -42) end
		b:SetScript("OnClick", function() state.tab = t[1] Render() end)
		table.insert(frame.tabs, b)
		prev = b
	end

	frame.toolbar = CreateFrame("Frame", nil, frame)
	frame.toolbar:SetPoint("TOPLEFT", 14, -72)
	frame.toolbar:SetPoint("TOPRIGHT", -14, -72)
	frame.toolbar:SetHeight(50)

	scroll = CreateFrame("ScrollFrame", "CowCraftScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 14, -70)
	scroll:SetPoint("BOTTOMRIGHT", -34, 16)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(700, 1)
	scroll:SetScrollChild(content)

	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -6, 6)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function() frame:StopMovingOrSizing() SavePosition() Render() end)

	frame:SetScript("OnShow", function()
		ns.ScanBags()
		Render()
	end)
	frame:Hide()
end

function ns.Toggle(tab, prof)
	if not frame then Build() end
	if tab then
		state.tab = tab
		if prof then state.char, state.prof = ns.charKey, prof end
		frame:Show()
		Render()
	elseif frame:IsShown() then
		frame:Hide()
	else
		if not ns.db.settings.seenHelp then state.tab = "help" end
		frame:Show()
	end
end

-- the profession window button and panel live in Craft.lua


function CowCraft_OnCompartmentClick() ns.Toggle() end

-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------

-- "Alliance AH 1s 20c  (your scan, 2h ago)" for each of the two auction houses, and how the item sells there
local function PriceLine(tt, id, h)
	local price, from, age, who = ns.HousePrice(id, h)
	if not price then
		tt:AddLine("  " .. ns.HouseName(h) .. "  |cffa0a0a0no price yet|r", 1, 1, 1)
		return
	end
	local src = from == "shared" and ((who or "?") .. "'s scan") or from == "auctionator" and "Auctionator" or from == "own" and "your scan" or from == "tsm" and "TSM" or ""
	tt:AddLine("  " .. ns.HouseName(h) .. "  " .. ns.Money(price) .. "  |cffa0a0a0" .. src .. (age and (", " .. ns.AgeText(age)) or "") .. "|r", 1, 1, 1)
	local d, bits = ns.HouseSales(id, h), {}
	if d.sold + d.expired > 0 then table.insert(bits, ("you sold %d, %d expired"):format(d.sold, d.expired)) end
	if d.perDay and d.perDay >= 0.1 then table.insert(bits, ("~%s/day gone from the listings"):format(d.perDay >= 10 and math.floor(d.perDay + 0.5) or math.floor(d.perDay * 10 + 0.5) / 10)) end
	if #bits > 0 then tt:AddLine("    |cffa0a0a0" .. table.concat(bits, ", ") .. "|r", 1, 1, 1) end
end
local function AddPrices(tt, id)
	if not ns.HousePrice(id) and not ns.HousePrice(id, "neutral") then return end
	PriceLine(tt, id)
	PriceLine(tt, id, "neutral")
	local c = ns.CompareHouses(id)
	if c and c.better == "neutral" then
		tt:AddLine(("  Cross-faction may pay more: keep ~%s instead of ~%s"):format(ns.Money(math.floor(c.neutral)), ns.Money(math.max(0, math.floor(c.faction)))), 0.25, 1, 0.25, true)
	end
end

local function AddTooltip(tt, id)
	if not id or not ns.db or not ns.db.settings.tooltip then return end
	local ok, a = pcall(ns.Analyze)
	if not ok then return end
	local have, where = ns.Owned(id)
	local need = a.need[id]
	if have == 0 and not need then
		-- nothing to do with it, but its prices are still worth seeing
		if ns.HousePrice(id) or ns.HousePrice(id, "neutral") then
			tt:AddLine(" ")
			tt:AddLine("|cff66ccffCowCraft:|r", 1, 1, 1)
			AddPrices(tt, id)
		end
		return
	end
	tt:AddLine(" ")
	if have > 0 then tt:AddLine("|cff66ccffCowCraft:|r you have " .. have .. "  |cffa0a0a0" .. WhereText(where) .. "|r", 1, 1, 1, true) end
	local de = ns.DisenchantVerdict and ns.DisenchantVerdict(id)
	if de then
		tt:AddLine("  " .. de.why, 1, 0.82, 0, true)
		for _, heldID in pairs(ns.db.settings.gearVeto or {}) do
			if heldID==id then tt:AddLine("  Unticked gear copies stay protected; review them at the mailbox.",1,.82,0,true) break end
		end
	end
	AddPrices(tt, id)
	if need then
		local per = {}
		for _, u in ipairs(need.uses) do
			local k = u.name .. " " .. u.prof
			per[k] = (per[k] or 0) + u.amount
		end
		for k, n in pairs(per) do tt:AddLine("  Leveling: " .. k .. " needs " .. n, 0.25, 1, 0.25) end
		local from = ns.MatSourceText(id)
		if from then tt:AddLine("  Get it: " .. from, 0.62, 0.84, 1, true) end
	end
	local goldWhy = have > 0 and ns.GoldMatWhy(id)
	if goldWhy then tt:AddLine("  " .. goldWhy:sub(1, 1):upper() .. goldWhy:sub(2), 1, 0.82, 0, true) end
	local selling = ns.SellingReserve()[id]
	if selling then tt:AddLine("  Mail mats: " .. selling.n .. " surplus for " .. selling.to .. " (" .. selling.category .. "); reserved from local sales", 1, 0.82, 0) end
	for _, s in ipairs(a.surplus) do
		if s.id == id and s.kind ~= "goldmat" then
			local txt
			if selling then txt = "After selling-character mail: " .. math.max(0,s.count-selling.n) .. " other surplus copies follow normal sale advice"
			elseif s.kind == "hold" then txt = "Hold: worth more as " .. ns.ItemName(s.future.use.rec.out) .. " once " .. s.future.use.name .. " learns it (bank it till then)"
			elseif s.kind == "craft" then txt = "Best use: craft " .. ns.ItemName(s.craft.use.rec.out) .. " (" .. s.craft.use.name .. ")"
			elseif s.kind == "ah" then txt = "Spare: sell on AH ~" .. ns.Money(s.raw) .. " each"
			elseif s.kind == "keep" then txt = "Spare: vendor-bought reagent, keep or vendor"
			elseif s.kind == "vendor" then txt = "Spare: vendor it (" .. ns.Money(s.vendor) .. ")"
			else txt = "Spare: no AH price yet" end
			tt:AddLine("  " .. txt, 1, 0.82, 0)
			break
		end
	end
end

ns._Tooltip = AddTooltip   -- for the test harness

local hooked = false
local function HookTooltips()
	if hooked then return end
	hooked = true
	if TooltipDataProcessor and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
			if (tt == GameTooltip or tt == ItemRefTooltip) and data and data.id then AddTooltip(tt, data.id) end
		end)
	else
		GameTooltip:HookScript("OnTooltipSetItem", function(tt)
			local _, l = tt:GetItem()
			local id = l and tonumber(l:match("item:(%d+)"))
			AddTooltip(tt, id)
		end)
	end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", HookTooltips)

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------

SLASH_COWCRAFT1 = "/cowcraft"
SLASH_COWCRAFT2 = "/cc"
SlashCmdList.COWCRAFT = function(msg)
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local cmd, rest = msg:match("^(%S*)%s*(.*)$")
	cmd = cmd:lower()
	if cmd == "diagnostics" then ns.ShowPlannerDiagnostics()
	elseif cmd == "" then ns.Toggle()
	elseif cmd == "guide" then ns.Toggle("guide")
	elseif cmd == "mats" then ns.Toggle("mats")
	elseif cmd == "sell" or cmd == "ah" then ns.Toggle("sell")
	elseif cmd == "help" or cmd == "?" then ns.Toggle("help")
	elseif cmd == "settings" or cmd == "recovery" then ns.ShowSettings()
	elseif cmd == "perf" then ns.PerfReport()
	elseif cmd == "farm" or cmd == "sources" then ns.ShowFarm(tonumber(rest:match("item:(%d+)") or rest),state.char or ns.charKey)
	elseif cmd == "fastscan" then ns.StartPriceScan("mine")
	elseif cmd == "scan" then
		ns.ScanProfessions() ns.ScanBags() ns.ScanRecipes()
		ns.say("rescanned professions and bags (open your bank to rescan it).")
	elseif cmd == "price" then
		if rest == "" then
			ns.say("price source is " .. ns.db.settings.priceSource .. "  (/cc price default to reset)")
		else
			ns.db.settings.priceSource = (rest == "default") and ns.DEFAULT_PRICE or rest
			ns.Changed()
			ns.say("price source set to " .. ns.db.settings.priceSource)
		end
	elseif cmd == "hold" or cmd == "unhold" then
		local id = tonumber(rest:match("item:(%d+)") or "")
		local amount = tonumber(rest:match("%]|h|r%s+(%d+)%s*$") or rest:match("^%d+%s+(%d+)%s*$") or "")
		if not id then
			local name, n = rest:match("^(.-)%s+(%d+)$")
			if name then amount = tonumber(n) else name = rest end
			id = tonumber(name)
			if not id and name ~= "" then
				local _, l = ns.GetItemInfo(name)
				id = l and tonumber(l:match("item:(%d+)"))
			end
		end
		if not id then
			ns.say("shift-click the item into the command: /cc hold [Item] 40  (no number = keep all of it)")
			return
		end
		ns.db.settings.hold = ns.db.settings.hold or {}
		if cmd == "hold" then
			ns.db.settings.hold[id] = amount or 0
			ns.db.settings.holdAt = ns.db.settings.holdAt or {}
			ns.db.settings.holdAt[id] = time()   -- reminder again in 30 days
			ns.say(ns.ItemLink(id) .. (amount and (": keeping " .. amount) or ": keeping all of it") .. ", it won't show up as something to sell.")
		else
			ns.db.settings.hold[id] = nil
			ns.say(ns.ItemLink(id) .. " is no longer on hold.")
		end
		ns.Changed()
	elseif cmd == "goldmats" then
		local s, id = ns.db.settings, tonumber(rest:match("item:(%d+)") or rest)
		if not id and rest ~= "" and rest ~= "on" and rest ~= "off" then
			local _, l = ns.GetItemInfo(rest)
			id = l and tonumber(l:match("item:(%d+)"))
			if not id then ns.say("I don't know that item: shift-click it into the command, /cc goldmats [Item].") return end
		end
		if id then
			s.goldMatOff = s.goldMatOff or {}
			s.goldMatOff[id] = not s.goldMatOff[id] or nil
			ns.say(ns.ItemLink(id) .. (s.goldMatOff[id] and " may be sold again, even when a big gold craft uses it." or " is kept again when one of your professions' big gold crafts uses it."))
			ns.Changed()
			return
		end
		if rest == "on" or rest == "off" then s.goldMats = rest == "on" ns.Changed() end
		ns.say("mats of your professions' big gold crafts are " .. (s.goldMats == false and "sold like any other (/cc goldmats on keeps them)." or "never sold (/cc goldmats off, or /cc goldmats [Item] for one item)."))
	elseif cmd == "holdfor" then
		local modes = { soon = "recipes that still give skill-ups (up to " .. ns.HOLD_REACH .. " points ahead) or make real money", all = "every recipe you haven't learned", none = "no unlearned recipe" }
		if modes[rest] then
			ns.db.settings.holdFor = rest
			ns.Changed()
		end
		ns.say("keeping mats for " .. modes[ns.HoldMode()] .. ". Change it with /cc holdfor soon, all or none.")
	elseif cmd == "holds" then
		ns.HoldReminder(true)
	elseif cmd == "route" then
		-- /cc route [easiest|tested] [profession] [character name]
		local a, who = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
		a = (a or ""):lower()
		local prof
		for _, p in ipairs(ns.PROF_ORDER) do
			local prefix = who:sub(1, #p):lower()
			if prefix == p:lower() and (who:sub(#p + 1, #p + 1) == " " or #who == #p) then
				prof, who = p, who:sub(#p + 1):match("^%s*(.-)%s*$")
				break
			end
		end
		local key = ns.charKey
		if who and who ~= "" then
			key = nil
			for k, c in pairs(ns.db.chars) do
				if c.name and c.name:lower() == who:lower() then key = k end
			end
			if not key then print("|cff66ccffCowCraft:|r no character called " .. who .. ".") return end
		end
		if a == "easiest" or a == "tested" then
			local c = ns.db.chars[key]
			if not prof and state.tab == "guide" and state.char == key then prof = state.prof end
			if not prof then
				local choices = {}
				for p in pairs(c.profs or {}) do if ns.EASIEST_GUIDES[p] then choices[#choices + 1] = p end end
				if #choices == 1 then prof = choices[1] end
			end
			if not prof or not c.profs[prof] then
				print("|cff66ccffCowCraft:|r choose a profession: /cc route " .. a .. " <profession> [character], or use the Route button on its Guide tab.")
				return
			end
			ns.SetRoute(key, prof, a)
		else
			for _, k in ipairs(ns.Chars()) do
				local c = ns.db.chars[k]
				for _, p in ipairs(ProfList(c)) do
					local g = ns.GuideFor(p, c)
					if g then print("|cff66ccffCowCraft:|r " .. (c.name or k) .. " / " .. p .. ": " .. ns.RouteName(g.easiest and "easiest" or "tested")) end
				end
			end
			print("|cff66ccffCowCraft:|r /cc route easiest|tested <profession> [character]  (or the Route button on the Guide tab). Default: Easiest where available.")
		end
	elseif cmd == "tiers" then
		local a = (rest or ""):lower()
		if a == "off" then ns.db.settings.tierKeep = false elseif a == "on" then ns.db.settings.tierKeep = nil end
		ns.cache = nil ns.Changed()
		print("|cff66ccffCowCraft:|r leveling stock: " .. (ns.db.settings.tierKeep == false and "whole route to 300 is kept"
			or ("current + next tier of leather, cloth and metal; other mats while a step within " .. ns.KEEP_WINDOW .. " points uses them")) .. ".  /cc tiers on|off")
	elseif cmd == "why" then
		local name = rest and rest:match("^%s*(.-)%s*$") or ""
		local id = tonumber(name) or tonumber(name:match("item:(%d+)") or "")
		if not id and name ~= "" then
			local _, l = ns.GetItemInfo(name)
			id = l and tonumber(l:match("item:(%d+)"))
		end
		local found = false
		for _, r in ipairs(ns.BagReasons and ns.BagReasons() or {}) do
			if not id or r.id == id then
				ns.say(ns.ItemLink(r.id) .. " x" .. r.count .. ": " .. r.why)
				found = true
			end
		end
		if not found then ns.say(id and "that item isn't a material in your bags." or "no materials in your bags.") end
	elseif cmd == "item" then
		-- debug: how CowCraft classifies one item, and why
		local name = rest and rest:match("^%s*(.-)%s*$") or ""
		local id = tonumber(name) or tonumber(name:match("item:(%d+)") or "")
		if not id and name ~= "" then
			local _, l = ns.GetItemInfo(name)
			id = l and tonumber(l:match("item:(%d+)"))
		end
		if not id then ns.say("usage: /cc item <item id, link or name> (shift-click the item into chat)") return end
		local bag, slot, where
		local function look(list, label)
			for _, b in ipairs(list or {}) do
				for s = 1, (C_Container.GetContainerNumSlots(b) or 0) do
					local info = not bag and C_Container.GetContainerItemInfo(b, s)
					if info and info.itemID == id then bag, slot, where = b, s, label end
				end
			end
		end
		look(ns.BagList and ns.BagList(), "bags")
		look(ns.BankList and ns.BankList(), "bank")
		local classID, subID
		if C_Item and C_Item.GetItemInfoInstant then
			local r = { pcall(C_Item.GetItemInfoInstant, id) }
			if r[1] then classID, subID = r[7], r[8] end
		end
		local c = ns.db.chars[ns.charKey] or {}
		ns.say(ns.ItemLink(id) .. " (" .. id .. "): class " .. tostring(classID) .. "/" .. tostring(subID) .. ", found in " .. (where and (where .. " " .. bag .. ":" .. slot) or "neither bags nor open bank") .. ", own level req " .. tostring((select(5, ns.GetItemInfo(id)))))
		local prof, craft = ns.RecipeInfo and ns.RecipeInfo(id)
		if prof then
			local lv, src = ns.RecipeReqLevel(id, bag, slot)
			local later = ns.RecipeForLater(id, bag, slot)
			local limit = c.level and (math.floor(c.level / 2) * 2 + 1)
			local names = {}
			for _, n in ipairs(ns.RecipeOwnNeeders(prof, craft, id, bag, slot)) do table.insert(names, ns.Short and ns.Short(n.key) or n.key) end
			ns.say("  recipe: " .. prof .. " / " .. tostring(craft) .. ". Level " .. tostring(lv) .. " (" .. tostring(src or "unknown") .. "). You're " .. tostring(c.level) .. ", you keep up to " .. tostring(limit) .. ".")
			ns.say("  still to learn it: " .. (#names > 0 and table.concat(names, ", ") or "nobody") .. ". " .. (later and "Bank: waits in the bank (for later)." or (lv and "Bank: may come out when its profession is selected for withdrawal." or "Bank: level unknown, stays where it is.")))
		else
			ns.say("  not a recipe. Material: " .. tostring(ns.IsMaterialItem and ns.IsMaterialItem(id)) .. ", lockbox skill " .. tostring(ns.LockboxSkill and ns.LockboxSkill(id, bag, slot)) .. ", Waylaid Crate " .. tostring(ns.CRATES and ns.CRATES[id] and true or false) .. ", vendor reagent " .. tostring(ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] and true or false))
			local mk, mreq
			if ns.MageScroll then mk, mreq = ns.MageScroll(id, bag, slot) end
			if mk then
				local v, _, _, why = ns.ScrollVerdict(id, bag, slot)
				ns.say("  mage " .. (mk == "cipher" and ("untranslated scroll, needs Comprehension " .. mreq) or ("scroll, needs level " .. mreq)) .. ": " .. tostring(v) .. " (" .. tostring(why) .. ")")
			end
			if ns.CRATES and ns.CRATES[id] and ns.CrateVerdict then ns.say("  crate: " .. tostring((ns.CrateVerdict(id)))) end
			if ns.BagReasons then
				for _, r in ipairs(ns.BagReasons()) do if r.id == id then ns.say("  in bags because: " .. r.why) end end
			end
		end
	elseif cmd == "post" or cmd == "tsm" then
		ns.ShowTSMExport()
	elseif cmd == "transmute" or cmd == "tm" or cmd == "cd" then
		ns.CooldownCommand(rest)
	elseif cmd == "cap" then
		local n = tonumber(rest)
		if n and n >= 100 then ns.db.settings.capPct = n end
		ns.say("shopping list price cap: " .. (ns.db.settings.capPct or 150) .. "% of the usual price.")
	elseif cmd == "selling" or cmd == "mailto" or cmd == "mailconfirm" or cmd == "mailfriends" or cmd == "needs" or cmd == "request" or cmd == "requests" or cmd == "ask" or cmd == "metalfirst" or cmd == "find" or cmd == "found" or cmd == "want" then
		if ns.MailCommand then ns.MailCommand(cmd, rest) end
	elseif cmd == "dock" then
		if ns.DockReport then ns.DockReport() end
	elseif cmd == "share" then
		if ns.ShareCommand then ns.ShareCommand(rest) end
	elseif cmd == "house" then
		ns.SetHouse(rest:lower())
	elseif cmd == "versioncheck" then
		if ns.ToggleVersionCheck then ns.ToggleVersionCheck() end
	elseif cmd == "scanage" then
		local n = tonumber(rest)
		if n and n >= 0 then ns.db.settings.scanAge = n end
		ns.say("prices younger than " .. (ns.db.settings.scanAge or 60) .. " min are skipped when scanning (/cc scanage <minutes>, 0 = always rescan).")
		if ns.UpdateAHPanel then ns.UpdateAHPanel() end
	elseif cmd == "floor" then
		local n = tonumber(rest)
		if n and n >= 10 and n <= 200 then ns.db.settings.floorPct = n end
		ns.say("posting floor: " .. (ns.db.settings.floorPct or 70) .. "% of the usual price (never under vendor price).")
	elseif cmd == "duration" then
		local h = tonumber(rest)
		local map = { [2] = 1, [8] = 2, [24] = 3 }
		if h and map[h] then ns.db.settings.postDuration = map[h] end
		ns.say("auction length: " .. ({ 2, 8, 24 })[ns.db.settings.postDuration or 3] .. "h  (/cc duration 2, 8 or 24)")
	elseif cmd == "filter" then
		if rest == "off" then ns.db.settings.filter = false
		elseif rest == "on" then ns.db.settings.filter = nil
		elseif ns.db.settings.filter == false then ns.db.settings.filter = nil
		else ns.db.settings.filter = false end
		ns.cache = nil
		ns.say(ns.db.settings.filter == false and "showing every profession's mats on every character."
			or "showing only this character's professions (and alts that share them).")
		if ns.Refresh then ns.Refresh() end
	elseif cmd == "tooltip" then
		ns.db.settings.tooltip = not ns.db.settings.tooltip
		ns.say("tooltip lines " .. (ns.db.settings.tooltip and "on" or "off"))
	elseif cmd == "forget" and rest ~= "" then
		for key, c in pairs(ns.db.chars) do
			if c.name and c.name:lower() == rest:lower() then
				ns.db.chars[key] = nil
				ns.say("forgot " .. c.name)
			end
		end
		ns.Changed()
	else
		ns.say("/cc opens the window. /cc guide | mats | sell | help | scan | why [item] | hold <item> [n] | unhold <item> | cap <percent> | scanage <minutes> | floor <percent> | duration <hours> | post | transmute [test|sound|snooze|on|off] | price <TSM price string> | filter on|off | tooltip | versioncheck | forget <name>")
	end
end
