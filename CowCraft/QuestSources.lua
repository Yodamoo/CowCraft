-- Shared quest source presentation for every profession, guide and Hold-it consumer.
local _, ns = ...

local function QuestName(id)
	local q = ns.QUEST_SOURCES and ns.QUEST_SOURCES[id]
	return '"' .. (q and q.name or ns.RQUEST and ns.RQUEST[id] or ("Quest #" .. id)) .. '"'
end

local function Endpoints(entries, long)
	local parts = {}
	for _, e in ipairs(entries or {}) do
		local places = {}
		for i, p in ipairs(e.locations or {}) do
			if i <= (long and 3 or 1) then
				table.insert(places, p.zone .. " " .. ns.PinLink(e.name, p.zone, p.x, p.y, p.map))
			end
		end
		local extra = #(e.locations or {}) > (long and 3 or 1) and " (multiple spawn points)" or ""
		table.insert(parts, (e.kind == "Item" and "use " or "") .. e.name
			.. (#places > 0 and (", " .. table.concat(places, " / ") .. extra) or " (location not verified)"))
	end
	return #parts > 0 and table.concat(parts, " or ") or "pickup location not verified"
end

function ns.QuestSourceText(id, faction, long)
	local q = ns.QUEST_SOURCES and ns.QUEST_SOURCES[id]
	local text = QuestName(id)
	if not q or q.missing then return text .. " (pickup location not verified)" end
	local fac = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	if fac and q.faction and not q.faction:find(fac, 1, true) then
		return text .. " (unavailable to your faction)"
	end
	text = text .. ": pickup/start at " .. Endpoints(q.start, long)
	if long and #q.finish > 0 then
		-- Keep turn-in labels explicit, even when the giver and recipient coincide.
		text = text .. "; turn in at " .. Endpoints(q.finish, long)
	end
	local needs = {}
	for _, group in ipairs({ {q.all, "complete all: "}, {q.any, "complete one: "} }) do
		local names = {}
		for _, prior in ipairs(group[1] or {}) do table.insert(names, QuestName(prior)) end
		if #names > 0 then table.insert(needs, group[2] .. table.concat(names, ", ")) end
	end
	if (q.level or 0) > 1 then table.insert(needs, "level " .. q.level) end
	if q.skill then
		local prof = ({[171]="Alchemy", [164]="Blacksmithing", [333]="Enchanting", [202]="Engineering",
			[165]="Leatherworking", [197]="Tailoring", [185]="Cooking", [129]="First Aid", [186]="Mining"})[q.skill[1]]
		table.insert(needs, (prof or ("profession #" .. tostring(q.skill[1])))
			.. (q.skill[2] and (" " .. q.skill[2]) or " (rank not verified)"))
	end
	if q.minRep then
		local factionName = ({[92]="Gelkis Clan Centaur", [93]="Magram Clan Centaur", [576]="Timbermaw Hold"})[q.minRep[1]]
		local rank = ({[0]="Neutral", [3000]="Friendly", [9000]="Honored", [21000]="Revered", [42000]="Exalted"})[q.minRep[2]]
		table.insert(needs, (rank or ("reputation " .. tostring(q.minRep[2]))) .. " with "
			.. (factionName or ("faction #" .. tostring(q.minRep[1]))))
	end
	if (q.classes or 0) ~= 0 then table.insert(needs, "class restriction") end
	if q.raceRestricted then table.insert(needs, "race restriction") end
	if q.restricted then table.insert(needs, "additional quest/reputation/specialization restrictions") end
	if #needs > 0 then text = text .. " (requires " .. table.concat(needs, "; ") .. ")" end
	if q.note then text = text .. ". " .. q.note end
	if not fac and q.faction and q.faction ~= "AH" then
		text = text .. (q.faction == "A" and " [Alliance]" or q.faction == "H" and " [Horde]" or " [faction restricted]")
	end
	return text
end

function ns.RecipeQuestText(rid, faction, long)
	local ids = ns.RECIPE_QUESTS and ns.RECIPE_QUESTS[rid]
	if not ids then return nil end
	local list, other = {}, {}
	local fac = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	for _, id in ipairs(ids) do
		local q = ns.QUEST_SOURCES and ns.QUEST_SOURCES[id]
		local text = ns.QuestSourceText(id, faction, long)
		if not fac or not q or not q.faction or q.faction:find(fac, 1, true) then table.insert(list, text)
		else table.insert(other, text) end
	end
	return "quest reward from " .. table.concat(#list > 0 and list or other, " or ")
end

function ns.QuestTrainerText(rid, faction, long)
	local routes = ns.QUEST_TRAINERS and ns.QUEST_TRAINERS[rid]
	if not routes then return nil end
	local fac = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	local parts = {}
	for _, route in ipairs(routes) do
		if not fac or route.faction == fac then
			local q = ns.QUEST_SOURCES[route.trainer_quest]
			local trainer = Endpoints(q and q.finish, long)
			local chain = {}
			for _, id in ipairs(route.chain) do table.insert(chain, QuestName(id)) end
			local r = ns.RSRC and ns.RSRC[rid]
			local text = "train it at " .. trainer .. (r and (" (needs Alchemy " .. r[1] .. ")") or "")
				.. "; first complete " .. table.concat(chain, " -> ")
				.. "; start with " .. ns.QuestSourceText(route.chain[1], faction, long)
			if long then
				for i = 2, #route.chain do text = text .. "; then " .. ns.QuestSourceText(route.chain[i], faction, true) end
			end
			text = text .. ". " .. route.note
			if not fac then text = (route.faction == "A" and "Alliance: " or "Horde: ") .. text end
			table.insert(parts, text)
		end
	end
	return #parts > 0 and table.concat(parts, " / ") or nil
end
