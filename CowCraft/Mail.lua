-- CowCraft mailing: sends spare materials from your bags to whoever needs them for leveling.
--  * Recipients per profession (/cc mailto or the "Recipients" button at the mailbox): a typed name
--    gets that profession's mats; left blank, your own character with that profession does; with
--    neither, that profession's mats aren't mailed.
--  * Order: what this character needs itself stays; then your other characters' leveling needs
--    (whole route, not just the next step); then your alts' profitable crafts; then recipes, lockboxes
--    and Waylaid Crates (your characters first); then friends' leveling needs (their CowCraft tells
--    yours what they need, over the guild / group addon channel). Your own characters always come
--    before friends. Anything nobody needs stays with you to sell.
--  * One click sends every mail (12 attachments each), one after the other. A preview list comes
--    first unless you turn it off.

local ADDON, ns = ...

local GOOD, BAD, DIM, HEAD = "|cff40ff40", "|cffff5050", "|cffa0a0a0", "|cffffd100"
local NPREFIX = "CowCraftNd"
local MAX_ATTACH = ATTACHMENTS_MAX_SEND or 12
local FRIEND_MAX_AGE = 7 * 86400
local LOCKBOX_KEY, CRATE_KEY = "Lockboxes", "Waylaid crates"   -- recipient rows besides the professions

local PlanBoxes
local function Canon(p) return ns.CanonicalProf and ns.CanonicalProf(p) or p end
local function Settings() return ns.db.settings end
local function MailTo()
	Settings().mailTo = Settings().mailTo or {}
	return Settings().mailTo
end
local function ConfirmOn() return Settings().mailConfirm ~= false end
-- people you unticked in the Mail mats list: they get nothing until ticked again. name -> name
local function Skipped()
	Settings().mailSkip = Settings().mailSkip or {}
	return Settings().mailSkip
end
function ns.MailSkipped(name) return name and Skipped()[(name:gsub("%-.*", "")):lower()] ~= nil end
local function Short(name) return name and (Ambiguate and Ambiguate(name, "none") or name:gsub("%-.*", "")) end
local function Lower(s) return s and s:lower() or "" end

-- Forever names are "Firstname Surname", and mail needs both. Forever realms have no name, and where
-- other versions of the game put the realm (UnitFullName, "Name-Realm" in guild and friends lists
-- and addon messages) Forever puts the surname. So what CowCraft saved as a character's realm is
-- its surname there.
local function RealmName()
	local r = GetNormalizedRealmName and GetNormalizedRealmName() or ""
	if r == "" then r = ((GetRealmName and GetRealmName()) or ""):gsub("[%s%-]", "") end
	return r
end
local function IsForever()
	local toc = GetBuildInfo and select(4, GetBuildInfo())
	return (toc and toc >= 16000 and toc < 20000) or RealmName() == ""
end
local function Sep()
	local c = Constants and Constants.CharacterNameSeparatorConsts
	local s = c and c.CHARACTERNAME_SURNAME_SEPARATOR
	return (type(s) == "string" and s ~= "") and s or " "
end
-- a name as Forever's lists and messages give it, tidied to "First Surname": a realm tag on the end
-- ("-camwow...realm..." or your own realm) is dropped, and "First-Surname" gets its space
local function Tidy(name)
	if type(name) ~= "string" or name == "" then return nil end
	local rest, tag = name:match("^(.+)%-([^%-]+)$")
	if tag then
		local plain = tag:lower():gsub("[%s%-]", "")
		if plain:match("^camwow%a+%d+realm%d+%a+$") or (RealmName() ~= "" and plain == RealmName():lower()) then name = rest end
	end
	local first, surname = name:match("^([^%s%-]+)[%s%-]+([^%s%-]+)$")
	if first then return first .. Sep() .. surname end
	return name
end

-- Full names of people you know, by first name: your friends list, guild roster and any players
-- around you, kept for the session. A first name that two people share isn't guessed.
local known, knownAt = {}, 0
local function Learn(name)
	local full = Tidy(name)
	local first = full and full:match("^(%S+)%s")
	if not first then return end
	local k = first:lower()
	if known[k] == nil or known[k] == full then known[k] = full else known[k] = false end
end
local function LearnLists()
	if GetTime() - knownAt < 30 then return end
	knownAt = GetTime()
	if C_FriendList and C_FriendList.GetNumFriends then
		for i = 1, C_FriendList.GetNumFriends() or 0 do
			local info = C_FriendList.GetFriendInfoByIndex(i)
			if info and info.name then Learn(info.name) end
		end
	end
	if IsInGuild and IsInGuild() and GetNumGuildMembers then
		for i = 1, GetNumGuildMembers() or 0 do Learn((GetGuildRosterInfo(i))) end
	end
end
-- a player's full name from a unit you can see (party, raid, target): UnitName gives first, surname
function ns.LearnUnitName(unit)
	if not (UnitExists and UnitExists(unit) and UnitIsPlayer and UnitIsPlayer(unit)) then return end
	local first, surname = UnitName(unit)
	if type(first) == "string" and type(surname) == "string" and surname ~= "" then Learn(first .. "-" .. surname) end
end

-- a name from a guild or friends list, an addon message or typed in, as mail needs it: with the
-- surname, looked up in your friends list and guild when only the first name is known
local function FullName(name)
	if not name or name == "" then return name end
	if not IsForever() then return Short(name) end
	local full = Tidy(name)
	if full and not full:find("%s") then
		LearnLists()
		local hit = known[full:lower()]
		if hit then return hit end
	end
	return full
end
ns.MailFullName = FullName
ns.CommTidy = function(name) return IsForever() and Tidy(name) or name end

-- one of your characters, as mail needs it
function ns.CharMailName(key)
	local c = key and ns.db.chars[key]
	if not c or not c.name then return nil end
	if c.name:find("%s") then return c.name end   -- already "First Surname"
	if IsForever() and c.realm and c.realm ~= "" and c.realm:gsub("[%s%-]", "") ~= RealmName() then
		return c.name .. Sep() .. c.realm
	end
	return c.name
end

-- ---------------------------------------------------------------------------
-- What each of your characters still needs for leveling (whole route), per profession:
-- { [key] = { [prof] = { [id] = qty } } }, counting only what that character holds itself
-- (mats sitting on another character still need mailing).
-- ---------------------------------------------------------------------------
function ns.AccountWants(demand)
	local need = demand or ns.BuildStockDemand()
	local want = {}
	for id, n in pairs(need) do
		local per = {}
		for _, u in ipairs(n.uses) do
			per[u.key] = per[u.key] or {}
			local p = Canon(u.prof)
			per[u.key][p] = (per[u.key][p] or 0) + u.amount
		end
		for key, profs in pairs(per) do
			local c = ns.db.chars[key]
			local own = c and ((c.bags[id] or 0) + (c.bank[id] or 0)) or 0
			for p, amt in pairs(profs) do
				local left = amt - own
				own = math.max(own - amt, 0)
				if left > 0 then
					want[key] = want[key] or {}
					want[key][p] = want[key][p] or {}
					want[key][p][id] = math.ceil(left)
				end
			end
		end
	end
	return want
end

-- ---------------------------------------------------------------------------
-- Friends' needs: every CowCraft in the guild / group tells the others what its characters still
-- need for leveling (net of what that account already owns). Small and throttled: one message a
-- second, sent at login, when joining a group, after crafting/looting settles (at most every 10 min).
--   "C:<char>:<prof>=<skill>,..."      a character and its professions
--   "W:<char>:<prof>:<i>/<n>:id,qty;"  what it needs (base 36), in parts
--   "Q"                                 please send yours
-- ---------------------------------------------------------------------------
local function Queue(msg, channel, target)
	return ns.CommQueue(NPREFIX, msg, channel, target)
end
local function B36(n) n = math.floor(n) local s, d = "", "0123456789abcdefghijklmnopqrstuvwxyz" repeat local r = n % 36 s = d:sub(r + 1, r + 1) .. s n = (n - r) / 36 until n == 0 return s end

local function SyncOn() return Settings().shareNeeds ~= false end
-- one clock for everybody: server time, so relayed data can be compared ("newest wins")
local function Now() return (GetServerTime and GetServerTime()) or time() end
ns.ServerNow = Now
-- short hash of a recipe name (shared lists of known recipes stay small): base 36, ~6 chars
local function NameHash(name)
	local h = 7
	name = (name or ""):lower()
	for i = 1, #name do h = (h * 31 + name:byte(i)) % 2147483629 end
	return B36(h)
end
ns.RecipeNameHash = NameHash

-- what this account still needs, net of everything it owns (so friends only fill real gaps)
local function NetWants()
	local need = ns.BuildSharedDemand()
	local want = {}
	for id, n in pairs(need) do
		local left = (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) and 0 or (n.total - (ns.Owned(id) or 0))
		if left > 0 then
			-- hand the shortfall to the uses in order: current steps first
			local uses = {}
			for _, u in ipairs(n.uses) do table.insert(uses, u) end
			table.sort(uses, function(a, b) if (a.now or false) ~= (b.now or false) then return a.now == true end return (a.step and a.step.from or 0) < (b.step and b.step.from or 0) end)
			for _, u in ipairs(uses) do
				if left <= 0 then break end
				local amt = math.min(left, u.amount)
				local name = ns.CharMailName(u.key)
				if name then
					local p = Canon(u.prof)
					want[name] = want[name] or {}
					want[name][p] = want[name][p] or {}
					want[name][p][id] = math.ceil((want[name][p][id] or 0) + amt)
				end
				left = left - amt
			end
		end
	end
	return want
end

local lastSent = {}
ns.CommOnReset(function(key)
	for k in pairs(lastSent) do
		if k:sub(1,7) == "WHISPER" and ns.CommName(k:sub(8)) == key then lastSent[k] = nil end
	end
end)
local function Friends()
	ns.db.friends = ns.db.friends or {}
	return ns.db.friends
end
local function SendKnown(name, prof, t, owner, list, channel, target)
	local head = "K:" .. name .. ":" .. prof .. ":" .. B36(t) .. ":" .. owner .. ":"
	local chunks, buf = {}, ""
	for h in list:gmatch("[^,]+") do
		if #head + 8 + #buf + #h + 1 > 250 then table.insert(chunks, buf) buf = "" end
		buf = buf .. (buf == "" and "" or ",") .. h
	end
	if buf ~= "" then table.insert(chunks, buf) end
	if #chunks > 12 then return end
	for i, ch in ipairs(chunks) do Queue(head .. i .. "/" .. #chunks .. ":" .. ch, channel, target) end
end
local function SendNeeds(channel, target, force)
	if not SyncOn() then return end
	local key = channel .. (target or "")
	if not force and lastSent[key] and GetTime() - lastSent[key] < 600 then return false end
	lastSent[key] = GetTime()
	for _, k in ipairs(ns.Chars()) do
		local c = ns.db.chars[k]
		local parts = {}
		for prof, p in pairs(c.profs or {}) do table.insert(parts, Canon(prof) .. "=" .. (p.skill or 0)) end
		-- rogues: their Lockpicking, so friends' lockboxes can come to them
		local lp = ns.CharLockpick and ns.CharLockpick(k)
		if lp then table.insert(parts, "Lockpicking=" .. lp) end
		-- mages: Comprehension and level, so friends' mage scrolls can come to them
		if c.class == "MAGE" then
			table.insert(parts, "Comprehension=" .. (c.comprehension or 0))
			table.insert(parts, "MageLevel=" .. (c.level or 1))
		end
		if #parts > 0 then
			Queue("C:" .. ns.CharMailName(k) .. ":" .. table.concat(parts, ","), channel, target)   -- CowCraft before 1.0.52
			Queue("D:" .. ns.CharMailName(k) .. ":" .. B36(Now()) .. ":" .. (UnitName("player") or "?") .. ":" .. table.concat(parts, ","), channel, target)
		end
		local eneed, esk, etime = ns.CurrentEnchantNeeds(k)
		if eneed then
			local head = "E:" .. ns.CharMailName(k) .. ":" .. B36(etime) .. ":" .. B36(esk) .. ":"
			local chunks, buf = {}, ""
			local ids = {} for id,n in pairs(eneed) do if n > 0 then ids[#ids+1]=id end end table.sort(ids)
			for _, id in ipairs(ids) do
				local part = B36(id) .. "," .. B36(math.min(eneed[id],99999)) .. ";"
				if #head+#buf+#part+8>250 then chunks[#chunks+1]=buf buf="" end
				buf=buf..part
			end
			chunks[#chunks+1]=buf
			if #chunks <= 12 then for i,ch in ipairs(chunks) do Queue(head..i.."/"..#chunks..":"..ch,channel,target) end end
		end
		-- the recipes this character knows, per profession (hashed names), so friends know which
		-- recipe items it still needs even while it's offline
		for prof, r in pairs(c.recipes or {}) do
			local hs = {}
			for _, rec in pairs(r.list or {}) do if rec.name and not rec.unlearned then table.insert(hs, NameHash(rec.name)) end end
			if #hs > 0 then
				table.sort(hs)
				SendKnown(ns.CharMailName(k), Canon(prof), r.when or Now(), UnitName("player") or "?", table.concat(hs, ","), channel, target)
			end
		end
	end
	-- pass on what we know about other friends (newest wins on their side; sent only with this
	-- 10-minute broadcast, never on receipt, so nothing loops): professions and known recipes
	local relayed, cutoff = 0, Now() - 3 * 86400
	for name, f in pairs(Friends()) do
		if relayed >= 30 then break end
		if f.st and f.st > cutoff and f.profs and next(f.profs) and not ns.OwnCharByName(name) then
			local parts = {}
			for p, sk in pairs(f.profs) do table.insert(parts, p .. "=" .. sk) end
			Queue("D:" .. name .. ":" .. B36(f.st) .. ":" .. (f.from or "?") .. ":" .. table.concat(parts, ","), channel, target)
			for prof, kn in pairs(f.known or {}) do
				if kn.t and kn.t > cutoff and kn.list then SendKnown(name, prof, kn.t, f.from or "?", kn.list, channel, target) end
			end
			relayed = relayed + 1
		end
	end
	local wants = NetWants()
	-- Send empty lists too: switching routes can remove the last material for a
	-- profession (or finish its route). Omitting it leaves stale needs on friends.
	for _, k in ipairs(ns.Chars()) do
		local name, c = ns.CharMailName(k), ns.db.chars[k]
		if name then
			wants[name] = wants[name] or {}
			for prof in pairs(c.profs or {}) do
				local p = Canon(prof)
				wants[name][p] = wants[name][p] or {}
			end
		end
	end
	for name, profs in pairs(wants) do
		for prof, items in pairs(profs) do
			local chunks, buf = {}, ""
			local head = "W:" .. name .. ":" .. prof .. ":"
			for id, q in pairs(items) do
				local e = B36(id) .. "," .. B36(math.min(q, 99999)) .. ";"
				if #head + 8 + #buf + #e > 250 then table.insert(chunks, buf) buf = "" end
				buf = buf .. e
			end
			table.insert(chunks, buf)
			for i, ch in ipairs(chunks) do Queue(head .. i .. "/" .. #chunks .. ":" .. ch, channel, target) end
		end
	end
	return true
end
ns.SendNeeds = SendNeeds
ns._Queue, ns._B36, ns._SyncOn = Queue, B36, SyncOn

local function Broadcast(ask, force)
	if not SyncOn() then return end
	if IsInGuild and IsInGuild() then if ask then Queue("Q", "GUILD") end SendNeeds("GUILD", nil, force) end
	local g = (IsInRaid and IsInRaid() and "RAID") or (IsInGroup and IsInGroup() and "PARTY")
	if g then if ask then Queue("Q", g) end SendNeeds(g, nil, force) end
	if ns.SendRequests then ns.SendRequests() end
end

-- Explicit route edits and recipe capability changes bypass the ten-minute throttle.
-- Coalesce rapid clicks; retain the shared transport's rate/offline safeguards.
local routePending = false
function ns.RouteNeedsChanged()
	if routePending then return end
	routePending = true
	C_Timer.After(1, function()
		routePending = false
		local peers = {}
		for key, at in pairs(lastSent) do
			if key:sub(1, 7) == "WHISPER" and GetTime() - at < 600 then peers[#peers + 1] = key:sub(8) end
		end
		Broadcast(false, true)
		for _, peer in ipairs(peers) do SendNeeds("WHISPER", peer, true) end
	end)
end

-- ask friends' CowCraft who needs the recipes in your bags that none of your characters needs
local asked = {}
function ns.AskRecipeIds(ids)
	if not SyncOn() or Settings().mailFriends == false then return end
	for id in pairs(ids or {}) do
		if not asked[id] or GetTime() - asked[id] > 600 then
			asked[id] = GetTime()
			ns.db.recipeAsked = ns.db.recipeAsked or {}
			ns.db.recipeAsked[id] = time()
			local msg = "H:" .. B36(id)
			if IsInGuild and IsInGuild() then Queue(msg, "GUILD") end
			local g = (IsInRaid and IsInRaid() and "RAID") or (IsInGroup and IsInGroup() and "PARTY")
			if g then Queue(msg, g) end
		end
	end
end
function ns.AskRecipes()
	if not SyncOn() or Settings().mailFriends == false then return end
	local ok = pcall(ns.PlanMail)
	if not ok then return end
	ns.AskRecipeIds(ns.mailRecipesAsk)
end


local incoming = {}
local function OnNeeds(text, channel, sender)
	if not SyncOn() or not text or not sender then return end
	local from = Short(sender)
	if from == UnitName("player") then return end
	Learn(sender)   -- a Forever sender is "First Surname" (maybe with a realm tag)
	if text == "Q" then
		ns.CommPeerSeen(sender)
		local key = channel == "WHISPER" and "WHISPER" .. sender or channel
		if channel == "WHISPER" then SendNeeds("WHISPER", sender)
		elseif not SendNeeds(channel) then SendNeeds("WHISPER", sender) end   -- channel sent < 10 min ago: tell just them
		if ns.ReplyRequests then ns.ReplyRequests(sender) end
		return
	end
	local kind, rest = text:match("^(%u):(.*)$")
	if (kind == "R" or kind == "L") and ns._OnRequestMsg then return ns._OnRequestMsg(kind, rest, from) end
	if (kind == "F" or kind == "G") and ns._OnFind then return ns._OnFind(kind, rest, sender, from) end
	if kind == "H" then
		-- a friend asks which of your characters still need a recipe
		local id = tonumber(rest, 36)
		local prof, craft = id and ns.RecipeInfo(id)
		if not prof or prof == "?" then return end
		local names = {}
		for _, n in ipairs(ns.RecipeOwnNeeders(prof, craft, id)) do table.insert(names, ns.CharMailName(n.key)) end
		if #names > 0 then Queue("N:" .. rest .. ":" .. table.concat(names, ";"), "WHISPER", sender) end
		return
	elseif kind == "N" then
		local a, list = rest:match("^(%w+):(.*)$")
		local id = a and tonumber(a, 36)
		if not id then return end
		ns.db.recipeWanted = ns.db.recipeWanted or {}
		ns.db.recipeWanted[id] = ns.db.recipeWanted[id] or {}
		for name in list:gmatch("[^;]+") do
			if not ns.OwnCharByName(name) then ns.db.recipeWanted[id][name] = time() end
		end
		if ns.UpdateMailPanel then C_Timer.After(0.2, ns.UpdateMailPanel) end
		return
	elseif kind == "C" then
		local name, list = rest:match("^([^:]+):(.*)$")
		if not name or ns.OwnCharByName(name) then return end
		-- an older CowCraft sent the first name alone: the full name replaces that entry
		local first = name:match("^(%S+) ")
		if first and Friends()[first] and Friends()[first].from == from then Friends()[first] = nil end
		local f = Friends()[name] or {}
		if f.st and f.st >= Now() - 5 then return end   -- a D line (1.0.52+) carries the same, with its time
		f.profs, f.from, f.seen = {}, from, time()
		for p, sk in list:gmatch("([^=,]+)=(%d+)") do f.profs[p] = tonumber(sk) end
		f.want = f.want or {}
		Friends()[name] = f
	elseif kind == "D" then
		-- professions with the time they were true (from that player, or relayed by another friend)
		local name, t36, owner, list = rest:match("^([^:]+):(%w+):([^:]*):(.*)$")
		local t = t36 and tonumber(t36, 36)
		if not name or not t or ns.OwnCharByName(name) or t > Now() + 600 then return end
		local f = Friends()[name] or {}
		if f.st and f.st >= t then return end   -- we already know something newer
		f.profs, f.st = {}, t
		f.from = (owner ~= "" and owner ~= "?") and owner or f.from or from
		f.seen = math.max(f.seen or 0, t)
		for p, sk in list:gmatch("([^=,]+)=(%d+)") do f.profs[p] = tonumber(sk) end
		f.want = f.want or {}
		Friends()[name] = f
	elseif kind == "K" then
		local name, prof, t36, owner, i, n, data = rest:match("^([^:]+):([^:]+):(%w+):([^:]*):(%d+)/(%d+):(.*)$")
		local t = t36 and tonumber(t36, 36)
		i, n = tonumber(i), tonumber(n)
		if not name or not t or not i or n > 12 or ns.OwnCharByName(name) then return end
		local f = Friends()[name] or { profs = {}, from = owner }
		f.known = f.known or {}
		local cur = f.known[prof]
		if cur and cur.t and cur.t >= t and not (cur.partial and cur.t == t) then return end
		local pk = "K" .. name .. prof .. t
		if i == 1 then incoming[pk] = {} end
		local acc = incoming[pk]
		if not acc then return end
		table.insert(acc, data)
		if i == n then
			incoming[pk] = nil
			local list = table.concat(acc, ",")
			local h = {}
			for x in list:gmatch("[^,]+") do h[x] = true end
			f.known[prof] = { t = t, h = h, list = list }
			Friends()[name] = f
		end
	elseif kind == "E" then
		local name,t36,sk36,i,n,data=rest:match("^([^:]+):(%w+):(%w+):(%d+)/(%d+):(.*)$")
		local t,sk=tonumber(t36 or "",36),tonumber(sk36 or "",36)
		i,n=tonumber(i),tonumber(n)
		if not name or not t or not sk or not i or not n or i<1 or i>n or n>12 or sk<1 or sk>1000
			or ns.OwnCharByName(name) or t>Now()+60 or Now()-t>=ns.DE_NEED_AGE then return end
		local pk="E"..from..name..t
		if i==1 then incoming[pk]={next=1,items={}} end
		local acc=incoming[pk]
		if not acc or acc.next~=i then incoming[pk]=nil return end
		for a,b in data:gmatch("(%w+),(%w+);") do
			local id,q=tonumber(a,36),tonumber(b,36)
			if not id or not q or id<1 or q>99999 then incoming[pk]=nil return end
			acc.items[id]=q
		end
		acc.next=i+1
		if i==n then
			incoming[pk]=nil
			local f=Friends()[name] or {profs={},from=from}
			if f.deNeed and f.deNeed.t>t then return end
			f.deNeed={t=t,skill=sk,items=acc.items}
			f.profs=f.profs or {} f.profs.Enchanting=sk f.t=time()
			Friends()[name]=f
		end
	elseif kind == "W" then
		local name, prof, i, n, data = rest:match("^([^:]+):([^:]+):(%d+)/(%d+):(.*)$")
		i, n = tonumber(i), tonumber(n)
		if not name or ns.OwnCharByName(name) or not i or n > 20 then return end
		local pk = from .. name .. prof
		if i == 1 then incoming[pk] = {} end
		local t = incoming[pk]
		if not t then return end
		for a, b in data:gmatch("(%w+),(%w+);") do
			local id, q = tonumber(a, 36), tonumber(b, 36)
			if id and q and q > 0 and q < 100000 then t[id] = q end
		end
		if i == n then
			incoming[pk] = nil
			local f = Friends()[name] or { profs = {}, from = from }
			f.want = f.want or {}
			f.want[prof] = t
			f.t, f.from = time(), from
			-- what you mailed them before this list was made is already in it
			if f.mailed then for id, m in pairs(f.mailed) do if m.t <= f.t - 60 then f.mailed[id] = nil end end end
			Friends()[name] = f
		end
	end
end

-- /cc share: what each friend's CowCraft has told us (professions, leveling needs), and when
function ns.FriendsReport()
	local names = {}
	for name in pairs(Friends()) do table.insert(names, name) end
	table.sort(names)
	if #names == 0 then ns.say("No friends' CowCraft has shared professions or needs with you yet.") return end
	ns.say("Friends' characters (professions and leveling needs they shared):")
	local now = time()
	for _, name in ipairs(names) do
		local f = Friends()[name]
		local profs, wants = {}, 0
		for p, sk in pairs(f.profs or {}) do table.insert(profs, p .. " " .. sk) end
		table.sort(profs)
		for _, items in pairs(f.want or {}) do for _ in pairs(items) do wants = wants + 1 end end
		local seen = math.max(f.seen or 0, f.t or 0)
		local kn = {}
		for prof, k in pairs(f.known or {}) do local n = 0 for _ in pairs(k.h or {}) do n = n + 1 end table.insert(kn, prof .. " " .. n) end
		table.sort(kn)
		if #kn > 0 then table.insert(profs, "recipes known: " .. table.concat(kn, ", ")) end
		ns.say("  " .. name .. (f.from and f.from ~= name and (" (via " .. f.from .. ")") or "") .. ": " .. (#profs > 0 and table.concat(profs, ", ") or "no professions")
			.. "; needs " .. wants .. " kinds of mats; heard " .. (seen > 0 and ns.AgeText(now - seen) or "never")
			.. (now - seen >= FRIEND_MAX_AGE and " (too old: not mailed to)" or ""))
	end
end

-- your own character with that name (any realm), its key
function ns.OwnCharByName(name)
	local low = Lower(name)
	for key, c in pairs(ns.db.chars) do
		if c.name and (Lower(c.name) == low or Lower(ns.CharMailName(key)) == low) then return key end
	end
end

-- Combine eligible professions before deducting the per-item in-transit ledger.
-- One shipment must not be subtracted again for every profession using the item.
local function FriendWants(name, f, typedFor)
	local want, labels = {}, {}
	for prof, items in pairs(f.want or {}) do
		if ns.FriendGetsProf(name, prof, typedFor) then
			for id, n in pairs(items) do
				want[id] = (want[id] or 0) + n
				labels[id] = labels[id] and (labels[id] .. "/" .. prof) or prof
			end
		end
	end
	for id, n in pairs(want) do
		local sent = f.mailed and f.mailed[id] and f.mailed[id].n or 0
		want[id] = math.max(n - sent, 0)
	end
	return want, labels
end

-- ---------------------------------------------------------------------------
-- The plan: which stacks in your bags go to whom
-- ---------------------------------------------------------------------------

-- recipient for a profession: typed name, else your own character with it (the one leveling it
-- furthest from 300 first), else nil. Returns name, own key (nil for a friend), auto?
function ns.MailRecipient(prof)
	local typed = MailTo()[prof]
	if typed and typed ~= "" then
		local own = ns.OwnCharByName(typed)
		return own and ns.CharMailName(own) or FullName(typed), own, false
	end
	local best, bestSkill
	for _, key in ipairs(ns.Chars()) do
		if key ~= ns.charKey then
			local c = ns.db.chars[key]
			for p, pr in pairs(c.profs or {}) do
				if Canon(p) == prof and (not bestSkill or (pr.skill or 0) < bestSkill) then best, bestSkill = key, pr.skill or 0 end
			end
		end
	end
	if best then return ns.CharMailName(best), best, true end
	return nil
end

-- ---------------------------------------------------------------------------
-- Lockboxes go to a rogue whose Lockpicking opens them; Waylaid Crates to a character who holds a
-- whole bundle for them, or gathers / makes one (with what you have of that bundle, or its mats,
-- mailed along). Your own characters first, then friends' (their CowCraft shares professions and
-- Lockpicking) when "Friends too" is on. What this character can open or fill itself stays.
-- ---------------------------------------------------------------------------
local FriendTargets = ns.InitDisposition({
 Canon = Canon, Settings = Settings, MailTo = MailTo, Friends = Friends,
 FullName = FullName, IsForever = IsForever, SyncOn = SyncOn,
 NameHash = NameHash, Now = Now, friendMaxAge = FRIEND_MAX_AGE,
})

PlanBoxes = function(me, avail, special, give, typedFor, now, slots)
	local friendsOn = Settings().mailFriends ~= false
	local friends = friendsOn and FriendTargets(now) or {}
	local function typed(k)
		local t = typedFor[k]
		if not t then return nil end
		local own = ns.OwnCharByName(t)
		return own and ns.CharMailName(own) or FullName(t), own
	end
	ns.mailBoxesStuck = {}
	local ids = {}
	for id in pairs(special) do table.insert(ids, id) end
	table.sort(ids)
	-- recipes: your own characters that have the profession and haven't learned it come first, even
	-- if they're far from using it (never a friend while one of yours still can); then friends' characters
	-- whose CowCraft said they need it (ns.AskRecipes asks when the mailbox opens)
	-- mage scrolls (ns.ScrollVerdict): your mages first, even too low, then friends' mages
	for _, id in ipairs(ids) do
		local st = slots and slots[id] and slots[id][1]
		if (avail[id] or 0) > 0 and ns.MageScroll(id, st and st.bag, st and st.slot) then
			local v, to, key, why = ns.ScrollVerdict(id, st and st.bag, st and st.slot, now)
			if v == "alt" or v == "friend" then give(to, key, id, avail[id], why)
			elseif ns.mailKept then ns.mailKept[id] = { n = avail[id], why = why } end
		end
	end
	ns.mailRecipesAsk = {}
	for _, id in ipairs(ids) do
		local prof = not ns.MageScroll(id) and not ns.CRATES[id] and ns.RecipeInfo(id)
		local st = slots and slots[id] and slots[id][1]
		local skip = {}
		while prof and (avail[id] or 0) > 0 do
			local v, to, key, why = ns.RecipeVerdict(id, st and st.bag, st and st.slot, skip)
			if v == "alt" or v == "friend" then
				give(to, key, id, 1, why)
				skip[key or to] = true
			elseif v == "here" and (avail[id] or 0) > 1 and not skip[me] then
				-- one copy stays to learn here, the rest go on
				avail[id] = avail[id] - 1
				skip[me] = true
				if ns.mailKept then ns.mailKept[id] = { n = 1, why = why } end
			else
				if v == "ask" then ns.mailRecipesAsk[id] = true end
				if ns.mailKept then ns.mailKept[id] = { n = avail[id], why = why } end
				break
			end
		end
	end
	-- lockboxes (ns.LockboxVerdict)
	for _, id in ipairs(ids) do
		local st = slots and slots[id] and slots[id][1]
		if (avail[id] or 0) > 0 and not ns.MageScroll(id) and ns.LockboxSkill(id, st and st.bag, st and st.slot) then
			local v, to, key, why = ns.LockboxVerdict(id, st and st.bag, st and st.slot, now)
			if v == "alt" or v == "friend" then give(to, key, id, avail[id], why)
			elseif ns.mailKept then ns.mailKept[id] = { n = avail[id], why = why } end
		end
	end
	-- Waylaid Crates, one at a time (each takes one bundle): ns.CrateVerdict decides
	local reserved = {}   -- who -> item -> promised to an earlier crate
	local function Held(key, item)   -- that character's bags + bank (1.0.76: was an undefined global)
		local c = key and ns.db.chars[key]
		return c and (((c.bags or {})[item] or 0) + ((c.bank or {})[item] or 0)) or 0
	end
	local function heldBy(key)
		return function(item) return Held(key, item) - ((reserved[key] or {})[item] or 0) end
	end
	local function reserve(who, item, q)
		reserved[who] = reserved[who] or {}
		reserved[who][item] = (reserved[who][item] or 0) + q
	end
	for _, id in ipairs(ids) do
		local crate = ns.CRATES[id]
		local n = crate and avail[id] or 0
		while n > 0 do
			n = n - 1
			local v, to, key, opt, prod = ns.CrateVerdict(id, reserved, now)
			if v == "here" or v == "wait" then
				if v == "here" and opt then reserve(me, opt[1], opt[2]) end
				if ns.mailKept then ns.mailKept[id] = { n = (ns.mailKept[id] and ns.mailKept[id].n or 0) + 1, why = v == "here" and ("fill it here with " .. opt[2] .. " " .. ns.ItemName(opt[1])) or "you gather or make its bundle yourself" } end
			elseif v == "sell" then
				if ns.mailKept then ns.mailKept[id] = { n = (ns.mailKept[id] and ns.mailKept[id].n or 0) + 1, why = "nobody you know can fill it: sell it" } end
			end
			if v == "alt" or v == "friend" then
			local label = opt and (" with " .. opt[2] .. " " .. ns.ItemName(opt[1]) .. (prod and (" (" .. prod.prof .. ")") or "")) or ""
			give(to, key, id, 1, "Waylaid Crate: fill" .. label)
			if opt then
				local who = key or to
				-- bring along what you have of that bundle, else the mats to make it
				local short = opt[2] - (key and heldBy(key)(opt[1]) or 0)
				reserve(who, opt[1], opt[2])
				if short > 0 then
					short = short - give(to, key, opt[1], short, "for the " .. crate[1] .. " crate")
					if short > 0 and prod and prod.mats then
						local crafts = math.ceil(short / (prod.made or 1))
						for _, m in ipairs(prod.mats) do
							local q = crafts * m[2] - (key and heldBy(key)(m[1]) or 0)
							if q > 0 and (avail[m[1]] or 0) > 0 then
								give(to, key, m[1], q, "to make " .. ns.ItemName(opt[1]) .. " for the " .. crate[1] .. " crate")
								reserve(who, m[1], math.min(q, crafts * m[2]))
							end
						end
					end
				end
			end
			end
		end
	end
end

-- extra: more stacks to plan as if they were in your bags (bank Clear out asks "would Mail mats
-- send this?" with the bank stacks it's about to withdraw)
local function BasePlanMail(extra)
	ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept = {}, {}, {}
	local me = ns.charKey
	local c = ns.db.chars[me]
	if not c then return {} end
	ns.ScanBags(true)   -- quiet: the bank panel's refresh runs this planner
	local stacks = ns.Stacks(ns.BagList())
	for _, st in ipairs(extra or {}) do
		local copy={} for k,v in pairs(st) do copy[k]=v end
		table.insert(stacks, copy)
	end
	local vendorMats, gear = {}, {}
	local hold = Settings().hold or {}
	-- what's in your bags that may go (materials only; never tools, your drinks, held or bound items)
	local avail, slots, special = {}, {}, {}
	for _, st in ipairs(stacks) do
		local id = st.id
		local info = st.bag and C_Container.GetContainerItemInfo(st.bag, st.slot)
		-- Tools can also be sold by reagent vendors. That purchase source is not a
		-- disposal recommendation; ToolKeep returns 0 (still a tool) without a scan.
		local tool = ns.ToolKeep(id) ~= nil
		if tool then
			local kept = ns.mailKept[id]
			ns.mailKept[id] = { n = (kept and kept.n or 0) + st.count, why = "profession tool: kept out of Mail mats; review any spare copies yourself" }
		end
		-- vendor-bought mats (thread, vials, flux, ...) are never mailed: everyone buys their own
		local box = not (info and info.isBound) and not hold[id] and (ns.CRATES[id] or ns.MageScroll(id, st.bag, st.slot) or ns.LockboxSkill(id, st.bag, st.slot) or ns.RecipeInfo(id))
		if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] and not hold[id] and not tool then vendorMats[id] = (vendorMats[id] or 0) + st.count end
		local de = ns.DisenchantVerdict(id, st.bag, st.slot)
		if tool then
			-- Already accounted above, including uncommon replacement tools.
		elseif de then
			gear[#gear+1] = st
		elseif not box and ns.IsMaterialItem(id) and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) and not (info and info.isBound) and not ns.ToolKeep(id) and not ns.KeepDrink(id) and not hold[id] then
			avail[id] = (avail[id] or 0) + st.count
			slots[id] = slots[id] or {}
			table.insert(slots[id], st)
		elseif box then
			-- lockboxes go to a rogue, Waylaid Crates to whoever can fill them
			avail[id] = (avail[id] or 0) + st.count
			slots[id] = slots[id] or {}
			table.insert(slots[id], st)
			special[id] = true
		end
	end
	if not next(avail) then return ns.PlanDisenchantMail(gear) end
	local need = ns.BuildStockDemand()
	-- professions you typed a recipient for: that person gets them, even when this character levels
	-- the same profession (typing your own character here keeps them)
	local typedFor = {}   -- prof -> typed recipient
	for p, name in pairs(MailTo()) do if name ~= "" then typedFor[p] = name end end
	local function typedAway(prof)
		local t = typedFor[prof]
		return t and ns.OwnCharByName(t) ~= me
	end
	local sends = {}   -- { to, key, id, count, why }
	local friendKey   -- the friend entry being served (its CowCraft name), for bookkeeping after sending
	local function give(to, key, id, n, why, req)
		if ns.MailSkipped(to) then return 0 end   -- unticked: the next one in line gets it
		n = math.min(n, avail[id] or 0)
		if n <= 0 then return 0 end
		avail[id] = avail[id] - n
		-- friends: mail goes to the full name; their CowCraft entry stays under the name it came with
		table.insert(sends, { to = to, friend = friendKey, key = key, id = id, count = n, why = why, req = req })
		return n
	end
	-- 1b. a profession you typed a name for: everything it uses or gathers goes to that name. A typed
	-- name overrides everything else, this character's and your alts' leveling included.
	for prof, name in pairs(typedFor) do
		if typedAway(prof) and ns.ProfItems then
			local own = ns.OwnCharByName(name)
			local to = own and ns.CharMailName(own) or FullName(name)
			local items = ns.ProfItems(prof)
			local ids = {}
			-- mats another profession of your characters also uses (an herb alchemy wants too) only go when
			-- that profession is typed to the same name; otherwise they follow the normal needs
			local others = {}
			for _, k in ipairs(ns.Chars()) do
				for qp in pairs(ns.db.chars[k].profs or {}) do
					local q = Canon(qp)
					if q ~= prof and not (typedFor[q] and Lower(typedFor[q]) == Lower(name)) then others[q] = ns.ProfItems(q) end
				end
			end
			for id in pairs(avail) do
				local shared = false
				for _, t in pairs(others) do if t[id] then shared = true end end
				if items[id] and not special[id] and not shared then table.insert(ids, id) end
			end
			table.sort(ids)
			for _, id in ipairs(ids) do give(to, own, id, avail[id], prof .. " mats (you chose " .. name .. ")") end
		end
	end
	-- 1+2. leveling needs: this character's own and your alts', one claim per profession. Primary
	-- professions come before cooking, first aid and fishing, and a mat's own profession (cloth: tailoring)
	-- before the others; within the same rank this character keeps its own first, then your alts get theirs.
	local function Rank(prof, id) return (ns.MatRank(prof, id)) end
	local function BySkill(id) return select(2, ns.MatRank("", id)) end
	local function SkillOf(key, prof)
		for p, pr in pairs(ns.db.chars[key] and ns.db.chars[key].profs or {}) do if Canon(p) == prof then return pr.skill or 0 end end
		return 0
	end
	local claims = {}
	for id, n in pairs(need) do
		if avail[id] then
			local per = {}
			for _, u in ipairs(n.uses) do
				if u.key == me and not typedAway(Canon(u.prof)) then
					local p = Canon(u.prof)
					per[p] = (per[p] or 0) + u.amount
				end
			end
			local ps = {}
			for p in pairs(per) do table.insert(ps, p) end
			table.sort(ps, function(a, b) if Rank(a, id) ~= Rank(b, id) then return Rank(a, id) < Rank(b, id) end return a < b end)
			local bank = c.bank[id] or 0   -- what this character has in its bank covers its best claims first
			for _, p in ipairs(ps) do
				local b = math.min(bank, per[p])
				bank = bank - b
				if per[p] - b > 0 then table.insert(claims, { id = id, prof = p, rank = Rank(p, id), mine = true, amount = per[p] - b, skill = SkillOf(me, p) }) end
			end
		end
	end
	local wants = ns.AccountWants(need)
	for key, profs in pairs(wants) do
		if key ~= me then
			for prof, items in pairs(profs) do
				local to, toKey = ns.MailRecipient(prof)
				local name, nameKey = ns.CharMailName(key), key
				-- a typed name takes over the profession: only that character's own needs count (a friend's
				-- come from their CowCraft below)
				if typedFor[prof] then name, nameKey = (toKey == key) and to or nil, toKey end
				if name then
					for id, q in pairs(items) do
						if avail[id] then table.insert(claims, { id = id, prof = prof, rank = Rank(prof, id), to = name, key = nameKey, amount = q, skill = SkillOf(key, prof) }) end
					end
				end
			end
		end
	end
	table.sort(claims, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		-- elemental mats and gems: whoever is furthest from 300 first
		if a.id == b.id and BySkill(a.id) and a.skill ~= b.skill then return a.skill < b.skill end
		if (a.mine or false) ~= (b.mine or false) then return a.mine == true end
		if a.id ~= b.id then return a.id < b.id end
		return (a.to or "") < (b.to or "")
	end)
	for _, cl in ipairs(claims) do
		if cl.mine then
			local keep = math.min(avail[cl.id] or 0, cl.amount)
			if keep > 0 then
				avail[cl.id] = avail[cl.id] - keep
				local kk = ns.mailKept[cl.id] or { n = 0, ps = {} }
				kk.n = kk.n + keep
				kk.ps[cl.prof] = true
				ns.mailKept[cl.id] = kk
			end
		else
			give(cl.to, cl.key, cl.id, cl.amount, cl.prof .. " leveling")
		end
	end
	for _, kk in pairs(ns.mailKept) do
		if kk.ps then
			local ps = {}
			for p in pairs(kk.ps) do table.insert(ps, p) end
			table.sort(ps)
			kk.why = "your own " .. table.concat(ps, "/") .. " leveling"
		end
	end
	-- 2b. friends' requests for a recipe they want to craft: after your characters' leveling (never that
	-- stock), but before your alts' profit crafts (Bob: helping a friend craft beats a little gold)
	if Settings().mailFriends ~= false then
		local names = {}
		for name, f in pairs(Friends()) do if f.requests and next(f.requests) and not ns.OwnCharByName(name) then table.insert(names, name) end end
		table.sort(names)
		for _, name in ipairs(names) do
			local f = Friends()[name]
			local full = FullName(name)
			if full and (not IsForever() or full:find("%s")) then
				friendKey = name
				for rid, r in pairs(f.requests) do
					for id, q in pairs(r.mats or {}) do
						local sent = r.sent and r.sent[id] or 0
						if q - sent > 0 and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) then
							give(full, nil, id, q - sent, "persistent request for " .. ns.ItemName(r.out or 0) .. " x" .. (r.qty or 1) .. " (" .. name .. "; refreshed " .. ns.AgeText(time()-(r.t or time())) .. ")", rid)
						end
					end
				end
				friendKey = nil
			end
		end
	end
	-- 2c. mats of a big gold craft (ns.GoldMat): they stay here when this character has the profession,
	-- else all of them go to the one of yours who does. Nobody else gets them, and nothing sells them.
	local goldMats = ns.GoldMats()
	local goldIds = {}
	for id, n in pairs(avail) do if n > 0 and goldMats[id] and not special[id] then table.insert(goldIds, id) end end
	table.sort(goldIds)
	for _, id in ipairs(goldIds) do
		local mine = false
		for _, u in ipairs(goldMats[id]) do if u.key == me then mine = true end end
		if not mine then
			for _, u in ipairs(goldMats[id]) do
				local _, toKey = ns.MailRecipient(u.prof)
				local name = ns.CharMailName(u.key)
				-- a typed recipient for that profession wins over the alt
				if name and (not typedFor[u.prof] or toKey == u.key) then
					give(name, u.key, id, avail[id], "for " .. ns.ItemName(u.out) .. ", a big gold craft")
				end
			end
		end
		if avail[id] > 0 then
			ns.mailKept[id] = ns.mailKept[id] or { n = avail[id], why = ns.GoldMatWhy(id) }
			avail[id] = 0
		end
	end
	-- 3. your alts' profitable crafts (your own characters always come before friends), when this character has no profitable use for it itself
	local myGold = {}
	for _, g in ipairs(ns.GoldCrafts(me)) do for _, m in ipairs(g.rec.mats) do myGold[m[1]] = true end end
	for _, key in ipairs(ns.Chars()) do
		if key ~= me then
			local alt = ns.db.chars[key]
			for _, g in ipairs(ns.GoldCrafts(key)) do
				local prof = Canon(g.prof)
				local to, toKey = ns.MailRecipient(prof)
				-- a typed recipient for that profession wins over the alt
				if not typedFor[prof] or toKey == key then
					local crafts = g.cap or 20
					for _, m in ipairs(g.rec.mats) do
						if avail[m[1]] and avail[m[1]] > 0 and not myGold[m[1]] and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[m[1]]) then
							local q = m[2] * crafts - ((alt.bags[m[1]] or 0) + (alt.bank[m[1]] or 0))
							if q > 0 then give(ns.CharMailName(key), key, m[1], q, "to craft " .. ns.ItemName(g.rec.out) .. " for profit") end
						end
					end
				end
			end
		end
	end
	-- 4. recipes, lockboxes and Waylaid Crates (your characters first, then friends)
	PlanBoxes(me, avail, special, give, typedFor, time(), slots)
	-- 5. friends' leveling (from their CowCraft), typed recipients first
	local now = time()
	local flist = {}
	for name, f in pairs(Friends()) do
		if f.t and now - f.t < FRIEND_MAX_AGE and not ns.OwnCharByName(name) then table.insert(flist, name) end
	end
	table.sort(flist, function(a, b)
		local ta, tb = false, false
		for _, n in pairs(typedFor) do if Lower(n) == Lower(a) then ta = true end if Lower(n) == Lower(b) then tb = true end end
		if ta ~= tb then return ta end
		return a < b
	end)
	-- Forever mail needs the full name. A friend's character known only by its first name (sent by
	-- a CowCraft older than 1.0.29) and not in your friends list or guild is skipped, never guessed:
	-- ns.mailNoSurname lists them with the player who sent them.
	ns.mailNoSurname = {}
	for _, name in ipairs(flist) do
		local f = Friends()[name]
		local full = FullName(name)
		if IsForever() and not (full and full:find("%s")) then
			if next(f.want or {}) then ns.mailNoSurname[name] = f.from or "?" end
			f = { want = {} }
		end
		friendKey = name
		local wants, profs = FriendWants(name, f, typedFor)
		for id, w in pairs(wants) do
			if w > 0 then give(full, nil, id, w, profs[id] .. " leveling (" .. name .. "'s CowCraft)") end
		end
	end
	friendKey = nil
	-- say why everything else stays: nothing leaves your bags without a reason in the panel
	local an = ns.Analyze and ns.Analyze()
	for id, n in pairs(avail) do
		if n > 0 and not special[id] and not ns.mailKept[id] then
			local mine = an and an.relevant and an.relevant(id)
			ns.mailKept[id] = { n = n, why = mine and "spare for your own professions (craft or sell it)" or "none of your characters or friends needs it: sell it" }
		end
	end
	for id, n in pairs(vendorMats) do
		if not ns.mailKept[id] and not (an and an.relevant and an.relevant(id)) then
			local user, uprof = ns.AccountUser(id)
			ns.mailKept[id] = { n = n, why = user and ("vendor mat " .. (ns.CharMailName(user) or user) .. " uses for " .. uprof .. ": vendor mats aren't mailed, mail it yourself if you want")
				or "vendor mat none of your characters uses: sell it to a vendor" }
		end
	end
	-- whole stacks where they fit, split stacks for the rest
	local mails = {}
	local per = {}   -- to -> list of { id, count, from, split, why }
	local order = {}
	for _, s in ipairs(sends) do
		local key = Lower(s.to)
		if not per[key] then per[key] = { to = s.to, friend = s.friend, key = s.key, items = {} } table.insert(order, key) end
		local left = s.count
		local list = slots[s.id]
		while left > 0 and list and #list > 0 do
			local st = list[1]
			if st.count <= left then
				table.insert(per[key].items, { id = s.id, count = st.count, bag = st.bag, slot = st.slot, why = s.why, req = s.req })
				left = left - st.count
				table.remove(list, 1)
			else
				table.insert(per[key].items, { id = s.id, count = left, bag = st.bag, slot = st.slot, split = true, why = s.why, req = s.req })
				st.count = st.count - left
				left = 0
			end
		end
	end
	for _, key in ipairs(order) do
		local r = per[key]
		local cur
		for _, it in ipairs(r.items) do
			if not cur or #cur.items >= MAX_ATTACH then
				cur = { to = r.to, friend = r.friend, key = r.key, items = {} }
				table.insert(mails, cur)
			end
			table.insert(cur.items, it)
		end
	end
	for _, m in ipairs(ns.PlanDisenchantMail(gear, mails)) do mails[#mails+1]=m end
	return mails
end

function ns.PlanMail(extra, baseOnly)
	local mails = BasePlanMail(extra)
	if baseOnly then return mails end
	local reserved = ns.SellingReserve(extra, mails)
	local key, to = ns.SellingTarget()
	if not key or ns.MailSkipped(to) then return mails end
	local used = {}
	for _, m in ipairs(mails) do for _, it in ipairs(m.items) do
		local pos = it.bag .. ":" .. it.slot
		used[pos] = (used[pos] or 0) + it.count
	end end
	local stacks = ns.Stacks(ns.BagList())
	for _, st in ipairs(extra or {}) do stacks[#stacks+1] = st end
	local cur
	for _, st in ipairs(stacks) do
		local e = reserved[st.id]
		local left = st.count - (used[st.bag .. ":" .. st.slot] or 0)
		if e and e.n > 0 and left > 0 and ns.SellingMailable(st) and not (Settings().sellingSkip or {})[st.id] then
			local n = math.min(e.n, left)
			if not cur or #cur.items >= MAX_ATTACH then
				cur = {to=to, key=key, selling=true, items={}}
				mails[#mails+1] = cur
			end
			cur.items[#cur.items+1] = {id=st.id, count=n, bag=st.bag, slot=st.slot, split=n < st.count,
				selling=e.category, why="surplus for your selling character (" .. e.category .. ")"}
			e.n = e.n - n
		end
	end
	return mails
end

-- ---------------------------------------------------------------------------
-- Sending: one click starts it, each mail goes after the last one succeeded
-- ---------------------------------------------------------------------------
local run,mailNotice,pendingSend
local inClick = false   -- true while a click of yours is being handled (SendMail may need one)
local function Say(msg) ns.say(msg) end
local function Clicked(fn) inClick = true local ok, err = pcall(fn) inClick = false if not ok then geterrorhandler()(err) end end

local function MailOpen() return SendMailFrame and SendMailFrame:IsShown() or (MailFrame and MailFrame:IsShown()) end

-- The client may report a placed attachment before its item data is readable.
-- Never infer either identity or quantity from the plan. Modern tuple: name,
-- itemID, texture, count, quality. Legacy four-return clients require a real link.
local function Positive(n) return type(n)=="number" and n>0 and n<math.huge and n==math.floor(n) end
local function Pack(...) return {n=select("#",...),...} end
local function ReadAttachment(i)
	if not GetSendMailItem then return {present=true, pending=true, detail="item API unavailable"} end
	local values=Pack(pcall(GetSendMailItem,i))
	local ok,name,a,b,c,d=unpack(values,1,6)
	if not ok then return {present=true,pending=true,detail="item data unavailable"} end
	local link
	if GetSendMailItemLink then local good,v=pcall(GetSendMailItemLink,i);if good then link=v end end
	local linkID=type(link)=="string" and tonumber(link:match("item:(%d+):") or link:match("^item:(%d+)$"))
	local has=false
	if HasSendMailItem then local good,v=pcall(HasSendMailItem,i);has=good and v and true or false end
	local present=has or (name~=nil and name~="") or link~=nil
	if values.n>=6 then present=present or Positive(a) or Positive(c)
	else present=present or Positive(b) or (type(a)=="string" and a~="") end
	if not present then return {present=false} end
	local id,count
	if values.n>=6 then
		id,count=a,c
		if linkID and Positive(id) and id~=linkID then return {present=true,changed=true,detail="item/link identity disagrees"} end
	elseif values.n==5 and linkID then
		id,count=linkID,b -- legacy texture/count/quality, only with independent identity
	end
	if not Positive(id) or not Positive(count) then return {present=true,pending=true,detail="item/count data not ready"} end
	return {present=true,id=id,count=count,link=link}
end
local function CheckAttachments(r,n)
	local manifest={}
	for i=1,MAX_ATTACH do
		local got=ReadAttachment(i);local it=i<=n and r.cur.items[i]
		if it then
			local expected="slot "..i..": expected item "..it.id.." x"..it.count
			if got.changed then return "changed",expected.."; "..got.detail end
			if not got.present or got.pending then return "pending",expected.."; "..(got.detail or "attachment not ready") end
			if got.id~=it.id or got.count~=it.count then return "changed",expected..", found item "..got.id.." x"..got.count end
			if it.gear and it.attachLink and got.link and it.attachLink:match("item:[^|]+")~=got.link:match("item:[^|]+") then return "changed",expected.."; gear copy link changed" end
			manifest[#manifest+1]={id=got.id,count=got.count,prepared=true}
		elseif got.present then return "changed","unexpected attachment in slot "..i end
	end
	return "ready",manifest
end
local function DraftEmpty()
	for i=1,MAX_ATTACH do if ReadAttachment(i).present then return false end end
	return not ((GetSendMailMoney and GetSendMailMoney() or 0)>0 or (GetSendMailCOD and GetSendMailCOD() or 0)>0)
end
local function ClearOwned(r)
	-- A draft that contains unknown/changed/manual attachments belongs to the user.
	-- Clear only the exact slots this run placed, when every slot is still verified.
	if (pendingSend and pendingSend.r==r) or not MailOpen() or InCombatLockdown() or not r.cur or not r.owned or r.owned==0 or r.state=="send" or not ClearSendMail then return end
	if GetSendMailMoney and GetSendMailMoney()>0 then return end
	if GetSendMailCOD and GetSendMailCOD()>0 then return end
	if CheckAttachments(r,r.owned)=="ready" then ClearSendMail() end
end
local function Stop(msg,keepDraft)
	local r=run;run=nil -- invalidate callbacks before returning any verified owned items
	if r then
		if not keepDraft then ClearOwned(r) end
		if pendingSend and pendingSend.r==r then msg=msg.." A submitted mail may still finish; wait for its result." end
		if msg~="mailing stopped." then mailNotice=msg end
		Say(msg .. " Sent " .. r.sent .. " mail" .. (r.sent == 1 and "" or "s") .. ".")
	end
	if ns.UpdateMailPanel then ns.UpdateMailPanel() end
end

local function Active(r)
	if run~=r then return false end
	if not MailOpen() then Stop("mailing stopped: the mailbox closed.") return false end
	if InCombatLockdown() then Stop("mailing stopped: combat.") return false end
	return true
end
-- One outstanding wait per run. Events can wake it; only scheduled polls consume
-- the bounded retry budget. Session/wait identity makes late callbacks harmless.
local function Await(r,check,done,defer)
	local w={polls=0,deadline=GetTime()+6};r.wait=w
	local function attempt()
		if run~=r or r.wait~=w or not Active(r) then return end
		local state,detail=check()
		if state=="ready" then r.wait=nil;return done(detail) end
		if state=="changed" then return Stop("mailing stopped: "..detail..". Check the draft; review again.",true) end
		if w.polls>=40 or GetTime()>=w.deadline then
			return Stop("mailing stopped: attachment data timed out ("..detail.."). Check the draft; retry after clearing it manually.",true)
		end
	end
	w.wake=attempt
	local function poll()
		if run~=r or r.wait~=w then return end
		w.polls=w.polls+1;attempt()
		if run==r and r.wait==w then C_Timer.After(.15,poll) end
	end
	if not defer then attempt() end
	if run==r and r.wait==w then C_Timer.After(.15,poll) end
end

local function FreeSlot()
	return ns.GetFree(ns.BagList(), 0)
end

local SendNext

-- Replan against live bags plus verified prepared attachments. Delivered own
-- mail is represented once during this run; no saved stock is changed.
local function ValidateMaterialMail(m, extra)
	if m.selling then return true end -- separately checked with the sale budget
	local normal=false
	for _,it in ipairs(m.items) do if not it.gear then normal=true break end end
	if not normal then return true end
	local ok,plans=ns.TryPlan("Mail final check",function()
		return ns.WithMailStock(extra,run and run.delivered,function() return ns.PlanMail(extra,true) end)
	end)
	if not ok then return false end
	local available={}
	for _,mail in ipairs(plans) do
		if mail.to==m.to and mail.key==m.key then
			for _,it in ipairs(mail.items) do if not it.gear then
				local k=it.id..":"..tostring(it.req or "")
				available[k]=(available[k] or 0)+it.count
			end end
		end
	end
	for _,it in ipairs(m.items) do if not it.gear then
		local k=it.id..":"..tostring(it.req or "")
		if (Settings().hold or {})[it.id]~=nil or ns.MailSkipped(m.to) or (available[k] or 0)<it.count then return false end
		available[k]=available[k]-it.count
	end end
	return true
end

-- put one item on the mail: split it into a free slot first when only part of a stack goes
local function Attach(m,idx,done)
	local r=run
	if not r or not Active(r) then return end
	local it=m.items[idx]
	if not it then return done(true) end
	if CursorHasItem and CursorHasItem() then return Stop("mailing stopped: finish the item on your cursor first.",true) end
	local id,count=ns.SlotItem(it.bag,it.slot)
	if it.gear then
		local v=ns.DisenchantVerdict(it.id,it.bag,it.slot)
		if id~=it.id or ns.GearCopyKey(it.id,it.bag,it.slot)~=it.copyKey or not v or v.action~="mail" or v.to~=m.to then
			return Stop("mailing stopped: gear selection changed; review the preview again.")
		end
	end
	local info=C_Container.GetContainerItemInfo(it.bag,it.slot)
	if id~=it.id or (count or 0)<it.count or not info or info.isBound or info.isLocked then
		return Stop("mailing stopped: an item moved, changed or became unavailable; review again.")
	end
	if it.gear then
		it.attachLink=(C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(it.bag,it.slot)) or info.hyperlink
	end
	local function place(bag,slot)
		if not Active(r) then return end
		if CursorHasItem and CursorHasItem() then return Stop("mailing stopped: finish the item on your cursor first.",true) end
		local here,n=ns.SlotItem(bag,slot);local v=C_Container.GetContainerItemInfo(bag,slot)
		if here~=it.id or n~=it.count or not v or v.isBound or v.isLocked then return Stop("mailing stopped: prepared bag stack changed; review again.") end
		if ReadAttachment(idx).present then return Stop("mailing stopped: unexpected draft attachment; check the draft first.",true) end
		C_Container.PickupContainerItem(bag,slot)
		r.owned=idx
		ClickSendMailItemButton(idx)
		if CursorHasItem and CursorHasItem() then
			return Stop("mailing stopped: attachment was not accepted; finish the item on your cursor, then review again.",true)
		end
		Await(r,function() return CheckAttachments(r,idx) end,function() Attach(m,idx+1,done) end)
	end
	if (count or 0)>it.count then
		local fb,fs=FreeSlot()
		if not fb then return Stop("mailing stopped: a free bag slot is needed to send the exact reviewed quantity. Make room and review again.") end
		C_Container.SplitContainerItem(it.bag,it.slot,it.count)
		C_Container.PickupContainerItem(fb,fs)
		Await(r,function()
			local here,n=ns.SlotItem(fb,fs);local v=C_Container.GetContainerItemInfo(fb,fs)
			if here and (here~=it.id or n~=it.count or (v and v.isBound)) then return "changed","split stack changed in your bag" end
			if not here or not v or v.isLocked then return "pending","split stack is not ready" end
			return "ready"
		end,function() place(fb,fs) end,true)
	else place(it.bag,it.slot) end
end

SendNext = function()
	if not run then return end
	run.i = run.i + 1
	local m = run.mails[run.i]
	if not m then
		Say(("mailing done: %d mail%s sent."):format(run.sent, run.sent == 1 and "" or "s"))
		run = nil
		ns.ScanBags()
		ns.cache = nil
		if ns.UpdateMailPanel then ns.UpdateMailPanel() end
		return
	end
	if not MailOpen() then return Stop("mailing stopped: the mailbox closed.") end
	if InCombatLockdown() then return Stop("mailing stopped: combat.") end
	if not ValidateMaterialMail(m) then return Stop("mailing stopped: material needs, holds or recipient changed; review again.") end
	if m.selling then
		ns.cache=nil
		local ok,reserve = ns.TryPlan("Selling surplus", ns.SellingReserve, nil, nil, run.delivered)
		if not ok then return Stop("mailing stopped: selling surplus could not be checked.") end
		local requested = {}
		local key, to = ns.SellingTarget()
		for _, it in ipairs(m.items) do
			requested[it.id] = (requested[it.id] or 0) + it.count
			if key ~= m.key or to ~= m.to or ns.MailSkipped(to) or (Settings().sellingSkip or {})[it.id]
				or not ns.SellingMailable(it) or requested[it.id] > (reserve[it.id] and reserve[it.id].n or 0) then
				return Stop("mailing stopped: selling surplus changed; review the preview again.")
			end
		end
	end
	if not GetSendMailItem then return Stop("mailing stopped: this client cannot verify actual attachments.",true) end
	if not DraftEmpty() then return Stop("mailing stopped: clear the existing draft attachments or money manually first.",true) end
	if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
	local names, seen = {}, {}
	for _, it in ipairs(m.items) do
		local n = ns.ItemName(it.id)
		if not seen[n] then seen[n] = true table.insert(names, n) end
	end
	local subject = "CowCraft: " .. table.concat(names, ", ")
	if #subject > 60 then subject = subject:sub(1, 57) .. "..." end
	run.cur, run.subject = m, subject
	-- show it in Blizzard's send form too (its own Send button then works as well)
	if SendMailNameEditBox then SendMailNameEditBox:SetText(m.to) end
	if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(subject) end
	if SetSendMailMoney then SetSendMailMoney(0) end
	if SetSendMailCOD then SetSendMailCOD(0) end
	run.state,run.cur,run.owned = "attach",m,0
	local r=run
	Attach(m, 1, function()
		if run~=r or not Active(r) then return end
		if inClick or not run.manual then
			ns.SendPrepared()
		else
			run.state = "ready"   -- waits for a click on "Send"
			if ns.UpdateMailPanel then ns.UpdateMailPanel() end
		end
	end)
end

-- send the mail that's ready. If the game doesn't confirm it in a few seconds (it can insist
-- on a click of yours for each mail), the button turns into "Send next" for the rest.
function ns.SendPrepared()
	if not run or not run.cur then return end
	if not GetSendMailItem then return Stop("mailing stopped: this client cannot verify actual attachments.") end
	local r=run
	if r.state=="send" or not Active(r) then return end
	local state,manifest=CheckAttachments(r,#r.cur.items)
	if state=="pending" then
		r.state="verify"
		return Await(r,function() return CheckAttachments(r,#r.cur.items) end,function()
			if r.manual and not inClick then
				r.state="ready"
				if ns.UpdateMailPanel then ns.UpdateMailPanel() end
			else ns.SendPrepared() end
		end)
	elseif state~="ready" then return Stop("mailing stopped: "..manifest..". Check the draft; review again.",true) end
	if SendMailNameEditBox and SendMailNameEditBox.GetText then
		local name=SendMailNameEditBox:GetText()
		local expected=r.cur.to
		if IsForever() then name,expected=Tidy(name),Tidy(expected) end
		if type(name)=="string" and Lower(name)~=Lower(expected) then return Stop("mailing stopped: draft recipient changed; review again.",true) end
	end
	if (GetSendMailMoney and GetSendMailMoney() or 0)>0 or (GetSendMailCOD and GetSendMailCOD() or 0)>0 then
		return Stop("mailing stopped: draft money or COD changed; review again.",true)
	end
	if not ValidateMaterialMail(run.cur,manifest) then
		return Stop("mailing stopped: material needs, holds or recipient changed while attaching; review again.")
	end
	if run.cur.selling then
		local extra,want=manifest,{}
		for _,it in ipairs(manifest) do want[it.id]=(want[it.id] or 0)+it.count end
		ns.cache=nil
		local ok,reserve=ns.TryPlan("Selling surplus",ns.SellingReserve,extra,nil,run.delivered)
		if not ok then
			return Stop("mailing stopped: selling surplus could not be checked.")
		end
		for id,n in pairs(want) do
			if not reserve[id] or reserve[id].n<n then
				return Stop("mailing stopped: surplus needs changed; review again.")
			end
		end
	end
	for _, it in ipairs(run.cur.items) do
		if it.selling then
			local key, to = ns.SellingTarget()
			if key ~= run.cur.key or to ~= run.cur.to or ns.MailSkipped(to)
				or (Settings().selling or {})[it.selling] ~= true or (Settings().sellingSkip or {})[it.id]
				or (Settings().hold or {})[it.id] then
				return Stop("mailing stopped: selling character settings changed.")
			end
		end
		local verdict=it.gear and ns.DisenchantVerdict(it.id)
		if it.gear and (not verdict or verdict.action~="mail" or verdict.to~=run.cur.to
			or (ns.db.settings.hold or {})[it.id]~=nil or (ns.db.settings.gearVeto or {})[it.copyKey]) then
			return Stop("mailing stopped: gear selection or recipient changed.")
		end
	end
	run.state = "send"
	local token = {}
	run.token = token
	pendingSend={r=r,m=r.cur,token=token}
	C_Timer.After(3, function()
		if run and run.token == token and run.state == "send" then
			run.manual = true
			run.state = "ready"
			Say("no mail confirmation yet: review the draft, then click Send in the CowCraft mail panel (" .. run.i .. "/" .. #run.mails .. ").")
			if ns.UpdateMailPanel then ns.UpdateMailPanel() end
		end
	end)
	local ok,err=pcall(SendMail,r.cur.to,r.subject or "CowCraft","")
	if not ok then
		-- An error can occur after native submission too; retain the receipt until
		-- a real success/failure, and never infer failure/delivery from a Lua error.
		if run==r then r.manual=true end
		Say("mail action reported an error: review the client message and draft; wait for the result before another Send.")
		if ns.UpdateMailPanel then ns.UpdateMailPanel() end
		return geterrorhandler()(err) -- keep the original client error visible
	end

	if ns.UpdateMailPanel then ns.UpdateMailPanel() end
end

local function Start(mails)
	if run then return end
	if pendingSend then return Say("a submitted mail is still awaiting its result; no new mail started. Check the draft before retrying.") end
	mailNotice=nil
	run = { mails = mails, i = 0, sent = 0, delivered = {} }
	SendNext()
	if ns.UpdateMailPanel then ns.UpdateMailPanel() end
end

-- what a piece of gear might bring, so you can judge it before it is mailed off
local function GearValue(id)
	local ah = ns.Price(id)
	local vendor = select(11, ns.GetItemInfo(id))
	return (ah and ah > 0 and ("AH about " .. ns.Coins(ah) .. " (its random enchant can change that)") or "no AH price known")
		.. (vendor and vendor > 0 and (", vendor " .. ns.Coins(vendor)) or "")
end

local function Rows(mails, again)
	local rows, per, order = {}, {}, {}
	for _, m in ipairs(mails) do
		for _, it in ipairs(m.items) do
			if not it.gear then
			local k = m.to .. "|" .. it.id
			if not per[k] then per[k] = { to = m.to, id = it.id, n = 0, why = it.why, selling=it.selling } table.insert(order, k) end
			per[k].n = per[k].n + it.count
			end
		end
	end
	for _, k in ipairs(order) do
		local e = per[k]
		table.insert(rows, { id = e.id, cells = { ns.ItemCell(e.id), "x" .. e.n, e.to, DIM .. (e.why or "") .. "|r" },
			action = again and { text = e.selling and "Skip item" or "Skip recipient", tip = e.selling and "Exclude this selling item until restored. It stays reserved from automatic sales."
				or ("Don't mail " .. e.to .. " anything (also next time) until you tick them back with +. What they would get goes to the next one who needs it, or stays with you."),
				fn = function()
					if e.selling then Settings().sellingSkip = Settings().sellingSkip or {} Settings().sellingSkip[e.id] = true
					else Skipped()[(e.to:gsub("%-.*", "")):lower()] = e.to end
					again()
				end } or nil })
	end
	-- unticked people, with + to mail them again
	if again then
		for id in pairs(Settings().sellingSkip or {}) do
			table.insert(rows, {id=id, cells={ns.ItemCell(id), "", "selling character", "unticked; kept here"},
				action={text="Restore item", tip="Include this selling surplus again", fn=function() Settings().sellingSkip[id]=nil again() end}})
		end
		local _, sellingName = ns.SellingTarget()
		if sellingName then
			table.insert(rows, {cells={"Selling character", "", sellingName, ""}, action={text="Skip recipient",tip="Exclude this recipient",fn=function()
				Skipped()[(sellingName:gsub("%-.*", "")):lower()]=sellingName again()
			end}})
		end
		local off = {}
		for k, name in pairs(Skipped()) do table.insert(off, { k = k, name = name }) end
		table.sort(off, function(x, y) return x.k < y.k end)
		if #off > 0 then
			table.insert(rows, { cells = { DIM .. "Unticked, not mailed:|r", "", "", "" } })
			for _, o in ipairs(off) do
				table.insert(rows, { cells = { "", "", DIM .. o.name .. "|r", DIM .. "gets nothing|r" },
					action = { text = "Restore recipient", tip = "Mail " .. o.name .. " again.", fn = function() Skipped()[o.k] = nil again() end } })
			end
		end
	end
	local planned={}
	for _, m in ipairs(mails) do for _, it in ipairs(m.items) do if it.gear then planned[it.bag..":"..it.slot]=true end end end
	for _, st in ipairs(ns.Stacks(ns.BagList())) do
		local v=ns.DisenchantVerdict(st.id,st.bag,st.slot)
		if v and v.action=="mail" and not planned[st.bag..":"..st.slot] then v={action="wait",why="current material needs reserved by earlier mail: keep this copy"} end
		local info=C_Container.GetContainerItemInfo(st.bag,st.slot)
		if v and info and not info.isBound then
			local off=(Settings().gearVeto or {})[ns.GearCopyKey(st.id,st.bag,st.slot)]
			local eligible=ns.GearEligible(st.id,st.bag,st.slot)
			local why=v.why
			if v.action=="mail" then why="Check value: "..GearValue(st.id)..". "..why end
			rows[#rows+1]={id=st.id,tip=why,cells={ns.ItemCell(st.id),"x"..st.count,v.to or (v.action=="here" and "here" or "kept"),why},
				action=eligible and {text=off and "Restore copy" or "Skip copy",tip=off and "Tick this gear copy again" or "Untick this gear copy; it stays protected from mail and automatic selling",
				fn=function() ns.GearVeto(st.id,st.bag,st.slot,not off) ns.DoMail() end} or nil}
		end
	end
	return rows
end

function ns.DoMail()
	if run then return end
	if pendingSend then return Say("a submitted mail is still awaiting its result; check the draft before retrying.") end
	if not MailOpen() then return Say("open a mailbox first.") end
	local ok, mails = ns.TryPlan("Mail plan", ns.PlanMail)
	if not ok then return end
	local hasGear=false
	for _, m in ipairs(mails) do if m.selling then hasGear=true end end -- surplus always uses the preview too
	for _, st in ipairs(ns.Stacks(ns.BagList())) do
		local info=C_Container.GetContainerItemInfo(st.bag,st.slot)
		if info and not info.isBound and ns.DisenchantVerdict(st.id,st.bag,st.slot) then hasGear=true break end
	end
	if #mails == 0 and not hasGear and not next(Skipped()) and not next(Settings().sellingSkip or {}) then return Say("nothing to mail: nobody needs the mats in your bags for leveling (the rest stays with you to sell).") end
	local attach = 0
	for _, m in ipairs(mails) do attach = attach + #m.items end
	local postage = attach * 30
	if GetMoney and GetMoney() < postage then return Say("not enough money for postage (" .. ns.Coins(postage) .. ").") end
	if not ConfirmOn() and not hasGear and #mails > 0 then return Clicked(function() Start(mails) end) end
	local to = {}
	for _, m in ipairs(mails) do to[m.to] = true end
	local names = {}
	for n in pairs(to) do table.insert(names, n) end
	table.sort(names)
	ns._mailDialog = true
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Letter_15",
		title = "Mail mats",
		sub = #mails == 0 and "Nothing to mail to the people who are still ticked."
			or (#mails .. " mail" .. (#mails == 1 and "" or "s") .. " to " .. table.concat(names, ", ") .. ", postage about " .. ns.Coins(postage) .. "."),
		cols = { { "Item", 170 }, { "Amount", 55, "RIGHT" }, { "To", 100 }, { "Why", 170 } },
		rows = Rows(mails, ns.DoMail),
		info = #mails == 0 or nil,
		note = "Check the value of the gear before you send it: CowCraft can't tell if it's worth more on the AH than disenchanted. Skip copy keeps that piece. Nothing is disenchanted here. Hover a line for the full reason.",
		accept = #mails > 0 and "Send all" or "OK",
		onAccept = function() if #mails > 0 then Clicked(function() Start(mails) end) end end,
	})
end

-- ---------------------------------------------------------------------------
-- Recipients window: one line per profession
-- ---------------------------------------------------------------------------
local rwin
local sellingWindow
function ns.ShowSellingCharacter()
	if not sellingWindow then
		local w = CreateFrame("Frame", "CowCraftSellingCharacter", UIParent, "BackdropTemplate")
		sellingWindow = w
		w:SetSize(600, 210) w:SetPoint("CENTER") w:SetFrameStrata("DIALOG")
		w:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", tile=true, tileSize=16, edgeSize=14})
		w:SetBackdropColor(0.05, 0.05, 0.08, 0.98)
		tinsert(UISpecialFrames, "CowCraftSellingCharacter")
		local close = CreateFrame("Button", nil, w, "UIPanelCloseButton") close:SetPoint("TOPRIGHT", -2, -2)
		local title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("TOPLEFT", 14, -12) title:SetText("Optional selling / bank character (this account only)")
		w.status = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		w.status:SetPoint("TOPLEFT", 14, -38) w.status:SetWidth(570) w.status:SetJustifyH("LEFT")
		local function button(label, x, y, width, fn)
			local b=CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
			b:SetSize(width,24) b:SetPoint("TOPLEFT",x,y) b:SetText(label)
			b:SetScript("OnClick",function() if fn()==false then return end;ns.Changed() ns.ShowSellingCharacter() if ns.UpdateMailPanel then ns.UpdateMailPanel() end end)
			return b
		end
		button("Choose own character...",14,-72,220,function() ns.PickSellingCharacter();return false end)
		button("Clear / disable both",244,-72,180,function() ns.SetSellingTarget(nil) end)
		w.ah=button("",14,-104,220,function() Settings().selling=Settings().selling or {} Settings().selling.ah=not Settings().selling.ah end)
		w.vendor=button("",244,-104,220,function() Settings().selling=Settings().selling or {} Settings().selling.vendor=not Settings().selling.vendor end)
		local help=w:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
		help:SetPoint("TOPLEFT",14,-140) help:SetWidth(570) help:SetJustifyH("LEFT")
		help:SetText("Log in an own character once to make it available here. Choose until its full identity appears, then enable either sale category. Only existing sale surplus goes there, after crafting and other needs. At a mailbox, click Mail mats and review; x excludes an item or recipient. Nothing sends automatically. Disabled categories keep normal behavior.")
	end
	local key,to=ns.SellingTarget() local s=Settings().selling or {}
	sellingWindow.status:SetText(key and (to .. " [" .. key .. "]" .. (key==ns.charKey and " - selling here; never mails to itself" or " - surplus destination")) or "Unconfigured / invalid character: normal behavior; no selling mail")
	sellingWindow.ah:SetText("Auction-sale items: " .. (s.ah==true and "ON" or "OFF"))
	sellingWindow.vendor:SetText("Vendor-sale items: " .. (s.vendor==true and "ON" or "OFF"))
	sellingWindow:Show()
end
local function RecipientHint(prof)
	local typed = MailTo()[prof]
	if typed and typed ~= "" then
		local own = ns.OwnCharByName(typed)
		local f = Friends()[typed]
		if own then return GOOD .. "your character|r" end
		if f and f.t then return GOOD .. "their CowCraft shared its needs " .. (ns.AgeText and ns.AgeText(time() - f.t) or "") .. "|r" end
		return HEAD .. "no needs from their CowCraft yet: nothing is sent until they log in with it|r"
	end
	if prof == LOCKBOX_KEY then return DIM .. "blank: your rogue, else a friend's, whose Lockpicking opens each box|r" end
	if prof == CRATE_KEY then return DIM .. "blank: whoever holds, gathers or makes a bundle for each crate|r" end
	local name = ns.MailRecipient(prof)
	if name then return DIM .. "blank: goes to your " .. name .. "|r" end
	return DIM .. "blank: none of your characters has it|r"
end

-- names to offer when typing a recipient: your characters, friends whose CowCraft shared its
-- needs, your guild and your friends list. Each { name, label }.
function ns.MailNameList()
	local list, seen = {}, {}
	local function add(name, label)
		name = FullName(name)
		if not name or name == "" or seen[Lower(name)] then return end
		seen[Lower(name)] = true
		table.insert(list, { name = name, label = label })
	end
	for _, key in ipairs(ns.Chars()) do add(ns.CharMailName(key), "your character") end
	-- CowCraft friends by full name only (a first name alone can't be mailed on Forever)
	for name, f in pairs(Friends()) do
		local full = f.t and FullName(name)
		if full and (full:find("%s") or not IsForever()) then add(full, "CowCraft friend") end
	end
	if C_FriendList and C_FriendList.GetNumFriends then
		for i = 1, C_FriendList.GetNumFriends() or 0 do
			local info = C_FriendList.GetFriendInfoByIndex(i)
			if info and info.name then add(info.name, "friend") end
		end
	end
	if IsInGuild and IsInGuild() and GetNumGuildMembers then
		for i = 1, GetNumGuildMembers() or 0 do
			local name = GetGuildRosterInfo(i)
			if name then add(name, "guild") end
		end
	end
	return list
end

-- type a few letters: the rest of the first matching name is filled in (selected, so typing on
-- replaces it); Tab or Enter accepts it
local function AutoComplete(edit, userInput)
	if not userInput then return end
	local text = edit:GetText() or ""
	local prev = edit._prevLen or 0
	edit._prevLen = #text
	if #text == 0 or #text < prev then return end   -- deleting: don't fill back in
	local low = Lower(text)
	for _, e in ipairs(ns.MailNameList()) do
		if Lower(e.name):sub(1, #low) == low and #e.name > #text then
			edit:SetText(e.name)   -- with the name's own capitals
			edit:SetCursorPosition(#text)
			edit:HighlightText(#text, #e.name)
			edit._prevLen = #text
			return
		end
	end
end

ns._AutoComplete = AutoComplete

-- the little arrow next to each box: a list of names to pick from
local picker
local function ShowPicker(edit)
	if not picker then
		picker = CreateFrame("Frame", "CowCraftNamePicker", UIParent, "BackdropTemplate")
		picker:SetFrameStrata("FULLSCREEN_DIALOG")
		picker:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		picker:SetBackdropColor(0.05, 0.05, 0.08, 0.98)
		picker:EnableMouse(true)
		picker.btns = {}
		tinsert(UISpecialFrames, "CowCraftNamePicker")
	end
	if picker:IsShown() and picker.edit == edit then picker:Hide() return end
	picker.edit = edit
	local list = ns.MailNameList()
	local n = math.min(#list, 25)
	for i = 1, n do
		local b = picker.btns[i]
		if not b then
			b = CreateFrame("Button", nil, picker)
			b:SetSize(220, 16)
			b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 16)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b.text:SetAllPoints()
			b.text:SetJustifyH("LEFT")
			b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			b:SetScript("OnClick", function(self)
				picker.edit:SetText(self.name)
				picker.edit._prevLen = #self.name
				picker:Hide()
			end)
			picker.btns[i] = b
		end
		b.name = list[i].name
		b.text:SetText(list[i].name .. "  " .. DIM .. list[i].label .. "|r")
		b:Show()
	end
	for i = n + 1, #picker.btns do picker.btns[i]:Hide() end
	if n == 0 then picker:Hide() return end
	picker:SetSize(232, 12 + n * 16)
	picker:ClearAllPoints()
	picker:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", -4, -2)
	picker:Show()
end

local function UpdateRecipients()
	if not rwin then return end
	for _, row in ipairs(rwin.rows) do row.hint:SetText(RecipientHint(row.prof)) end
end

function ns.ShowRecipients()
	if not rwin then
		rwin = CreateFrame("Frame", "CowCraftMailRecipients", UIParent, "BackdropTemplate")
		local rowsFor = {}
		for _, p in ipairs(ns.PROF_ORDER) do table.insert(rowsFor, p) end
		table.insert(rowsFor, LOCKBOX_KEY)
		table.insert(rowsFor, CRATE_KEY)
		rwin:SetSize(600, 94 + #rowsFor * 26)
		local selling = CreateFrame("Button", nil, rwin, "UIPanelButtonTemplate")
		selling:SetSize(245, 24) selling:SetPoint("BOTTOMLEFT", 14, 12)
		selling:SetText("Optional selling / bank character...")
		selling:SetScript("OnClick", ns.ShowSellingCharacter)
		rwin:SetPoint("CENTER")
		rwin:SetFrameStrata("DIALOG")
		rwin:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		rwin:SetBackdropColor(0.05, 0.05, 0.08, 0.97)
		tinsert(UISpecialFrames, "CowCraftMailRecipients")
		local t = rwin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		t:SetPoint("TOPLEFT", 12, -10)
		t:SetText("Mail each profession's mats to...")
		local sub = rwin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sub:SetPoint("TOPLEFT", 12, -28)
		sub:SetText(DIM .. "Type a name (an alt or a friend), or leave it blank for your own character with that profession.|r")
		local close = CreateFrame("Button", nil, rwin, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		ns.MakeDockable(rwin, "mailRecipients", "mailRecipientsPos", "TL"):SetPoint("TOPRIGHT", -36, -6)
		ns.MakeScalable(rwin, "mailRecipients")
		rwin.rows = {}
		for i, prof in ipairs(rowsFor) do
			local y = -48 - (i - 1) * 26
			local l = rwin:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			l:SetPoint("TOPLEFT", 14, y - 4)
			l:SetText(prof)
			local e = CreateFrame("EditBox", nil, rwin, "InputBoxTemplate")
			e:SetSize(130, 20)
			e:SetPoint("TOPLEFT", 120, y)
			e:SetAutoFocus(false)
			e:SetText(MailTo()[prof] or "")
			e:SetScript("OnTextChanged", function(self, userInput)
				AutoComplete(self, userInput)
				local v = (self:GetText() or ""):match("^%s*(.-)%s*$")
				-- saved with the surname when your friends list or guild knows it
				if v ~= "" and not ns.OwnCharByName(v) then v = FullName(v) or v end
				MailTo()[prof] = v ~= "" and v or nil
				UpdateRecipients()
				if ns.UpdateMailPanel then ns.UpdateMailPanel() end
			end)
			e:SetScript("OnEnterPressed", function(self) self:HighlightText(0, 0) self:ClearFocus() end)
			e:SetScript("OnTabPressed", function(self) self:HighlightText(0, 0) self:SetCursorPosition(#(self:GetText() or "")) end)
			e:SetScript("OnEscapePressed", e.ClearFocus)
			local pick = CreateFrame("Button", nil, rwin)
			pick:SetSize(20, 20)
			pick:SetPoint("LEFT", e, "RIGHT", 2, 0)
			pick:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
			pick:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
			pick:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
			pick:SetScript("OnClick", function() ShowPicker(e) end)
			pick:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText("Pick a name")
				GameTooltip:AddLine("Your characters, friends with CowCraft, your friends list and your guild.", 1, 1, 1, true)
				GameTooltip:Show()
			end)
			pick:SetScript("OnLeave", function() GameTooltip:Hide() end)
			local h = rwin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			h:SetPoint("LEFT", pick, "RIGHT", 6, 0)
			h:SetWidth(300)
			h:SetJustifyH("LEFT")
			table.insert(rwin.rows, { prof = prof, edit = e, hint = h })
		end
	end
	UpdateRecipients()
	if MailFrame and MailFrame:IsShown() then ns.AttachTo(rwin, MailFrame) ns.DockPanel(rwin, MailFrame)
	else ns.AttachTo(rwin, nil) ns.DockPanel(rwin, nil) end
	rwin:Show()
end

-- ---------------------------------------------------------------------------
-- Panel next to the mailbox
-- ---------------------------------------------------------------------------
local panel
local function Presentation(mails)
    local rows,recipients,stacks,qty={}, {},0,0
    for _,m in ipairs(mails) do
        recipients[m.to]=true
        for _,it in ipairs(m.items) do
            stacks=stacks+1;qty=qty+it.count
            rows[#rows+1]={id=it.id,cells={"Ready: "..ns.ItemName(it.id),"x"..it.count,m.to,it.why or ""}}
        end
    end
    local people=0;for _ in pairs(recipients) do people=people+1 end
    local friends,requests,missing,kept=0,0,0,0
    for name,f in pairs(Friends()) do
        if f.t and time()-f.t<FRIEND_MAX_AGE then friends=friends+1;rows[#rows+1]={cells={"Friend needs",ns.AgeText(time()-f.t),name,"Recent profession snapshot"}} end
        for _,r in pairs(f.requests or {}) do requests=requests+1;rows[#rows+1]={cells={"Persistent request",ns.ItemName(r.out or 0).." x"..(r.qty or 1),name,"Until fulfilled or canceled; refreshed "..ns.AgeText(time()-(r.t or time()))}} end
    end
    for name,from in pairs(ns.mailNoSurname or {}) do missing=missing+1;rows[#rows+1]={cells={"Full name needed",name,from,"Not mailed; set a full name in Recipients or refresh the peer"}} end
    for id,why in pairs(ns.mailBoxesStuck or {}) do rows[#rows+1]={id=id,cells={ns.ItemName(id),"Kept","Lockbox",why}} end
    for id,k in pairs(ns.mailKept or {}) do kept=kept+k.n;rows[#rows+1]={id=id,cells={ns.ItemName(id),"x"..k.n,"Staying here",k.why}} end
    local info=#mails>0 and (#mails.." mail(s) / "..stacks.." stacks / "..qty.." items / "..people.." recipient(s)\n") or ""
    info=info.."Friend needs: "..friends.." recent / "..requests.." request(s)"
    if missing>0 then info=info.."\nNeeds attention: "..missing.." full name(s). See Details." end
    return info,rows,kept
end
function ns.ShowMailDetails()
    local ok,mails=true,run and run.mails
    if not mails then ok,mails=ns.TryPlan("Mail plan",ns.PlanMail) end
    if not ok then return ns.say(ns.PlannerErrorText("Mail plan")) end
    local _,rows=Presentation(mails)
    ns.Dialog({title="Mail details",sub="Full recipients, requests and keep reasons. This view does not send or change exclusions.",cols={{"Item / status",190},{"Amount / age",110},{"Recipient / scope",185},{"Reason",280}},rows=rows,accept="Close",info=true,
        note="Mail mats opens the usual preview, including each eligible gear copy and its veto. Hover a row for full text."})
end
local function BuildPanel()
	panel = CreateFrame("Frame", "CowCraftMailPanel", UIParent, "BackdropTemplate")
	panel:SetSize(300, 226)
	panel:SetPoint("CENTER")
	panel:SetFrameStrata("HIGH")
	panel:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	panel:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
	-- docks to the mailbox like the other CowCraft panels (snap, drag, resize with the corner grip)
	ns.MakeDockable(panel, "mail", "mailPanelPos", "TR"):SetPoint("TOPRIGHT", -40, -5)
	ns.MakeScalable(panel, "mail")
	-- belt and braces: if the mailbox is gone (walked away, closed by another addon), so are we
	local since = 0
	panel:SetScript("OnUpdate", function(self, el)
		since = since + el
		if since < 0.5 then return end
		since = 0
		if not (MailFrame and MailFrame:IsShown()) then ns.CloseMailWindows() end
	end)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -8)
	title:SetText("CowCraft mail |cffa0a0a0" .. (ns.VERSION or "") .. "|r")
	panel.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status=panel:CreateFontString(nil,"OVERLAY","GameFontNormal")
	panel.status:SetPoint("TOPLEFT",10,-28);panel.status:SetWidth(280);panel.status:SetJustifyH("LEFT")
	panel.info:SetPoint("TOPLEFT", 10, -50)
	panel.info:SetWidth(280)
	panel.info:SetJustifyH("LEFT")
	panel.send = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.send:SetSize(280, 26)
	panel.send:SetPoint("BOTTOMLEFT", 10, 84)
	panel.send:SetScript("OnClick", function()
		if run and run.state == "ready" then Clicked(ns.SendPrepared)
		elseif run then Stop("mailing stopped.")
		else ns.DoMail() end
	end)
	panel.stop = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.stop:SetSize(60, 20)
	panel.stop:SetPoint("BOTTOMRIGHT", -10, 58)
	panel.stop:SetText("Stop")
	panel.stop:SetScript("OnClick", function() Stop("mailing stopped.") end)
	panel.stop:Hide()
    panel.details=CreateFrame("Button",nil,panel,"UIPanelButtonTemplate")
    panel.details:SetSize(280,22);panel.details:SetPoint("BOTTOMLEFT",10,58);panel.details:SetText("Details...")
    panel.details:SetScript("OnClick",ns.ShowMailDetails)
    panel.send:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Mail mats")
		GameTooltip:AddLine("Sends materials through your existing recipients and crafting priorities. If configured, final sellable surplus goes to your own selling / bank character. Selling surplus always previews first; you can exclude items or recipients. Nothing sends until you start Mail mats.", 1, 1, 1, true)
		local ok, mails = ns.TryPlan("Mail plan", ns.PlanMail)
		if ok and #mails > 0 then
			GameTooltip:AddLine(" ")
			for _, r in ipairs(Rows(mails)) do GameTooltip:AddLine(ns.ItemName(r.id) .. " " .. r.cells[2] .. " to " .. r.cells[3], 0.8, 0.8, 0.8) end
		end
		GameTooltip:Show()
	end)
	panel.send:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.rcp = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.rcp:SetSize(138, 22)
	panel.rcp:SetPoint("BOTTOMLEFT", 10, 32)
	panel.rcp:SetText("Recipients...")
	panel.ask = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.ask:SetSize(138, 22)
	panel.ask:SetPoint("LEFT", panel.rcp, "RIGHT", 4, 0)
	panel.ask:SetText("Ask friends...")
	panel.ask:SetScript("OnClick", function() ns.ShowRequests() end)
	panel.ask:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Ask friends for mats")
		GameTooltip:AddLine("Pick a recipe you want to craft: friends' CowCraft mails you the mats you're missing, after their own characters' needs.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	panel.ask:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.rcp:SetScript("OnClick", ns.ShowRecipients)
	panel.confirm = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	panel.confirm:SetSize(22, 22)
	panel.confirm:SetPoint("BOTTOMLEFT", 8, 6)
	panel.confirm:SetScript("OnClick", function(self) Settings().mailConfirm = self:GetChecked() and true or false end)
	local cl = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cl:SetPoint("LEFT", panel.confirm, "RIGHT", 2, 0)
	cl:SetText("Show the list first")
	panel.friends = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	panel.friends:SetSize(22, 22)
	panel.friends:SetPoint("BOTTOMLEFT", 164, 6)
	panel.friends:SetScript("OnClick", function(self) Settings().mailFriends = self:GetChecked() and true or false if ns.UpdateMailPanel then ns.UpdateMailPanel() end end)
	panel.friends:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Friends too")
		GameTooltip:AddLine("On: friends whose CowCraft says they need a material for leveling get it (after your own characters).\nOff: only your own characters, plus anyone whose name you typed in the recipients.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	panel.friends:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local fl = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fl:SetPoint("LEFT", panel.friends, "RIGHT", 2, 0)
	fl:SetText("Friends too")
end

local function UpdatePanel()
	if not panel or not panel:IsShown() then return end
	panel.confirm:SetChecked(ConfirmOn())
	panel.friends:SetChecked(Settings().mailFriends ~= false)
	if run then
		panel.stop:Show();panel.details:SetWidth(208)
		panel.status:SetText("Mail in progress")
		local m = run.mails[run.i]
		if run.state == "ready" then
			panel.send:SetText(("Send mail %d / %d"):format(run.i,#run.mails))
			panel.info:SetText("To: "..(m and m.to or "?").."\n"..HEAD.."Ready: click Send to continue.|r")
		else
			panel.send:SetText((run.wait and "Preparing " or "Sending ") .. run.i .. "/" .. #run.mails .. "...")
			panel.info:SetText(HEAD .. (run.wait and "Waiting for verified item data, mail " or "Sending mail ") .. run.i .. " of " .. #run.mails .. (m and (" to " .. m.to) or "") .. "...|r")
		end
		panel:SetHeight(math.max(222,50+panel.info:GetStringHeight()+122))
		return
	end
	if pendingSend then
		panel.stop:Hide();panel.details:SetWidth(280)
		panel.send:SetEnabled(false);panel.send:SetText("Waiting for mail result")
		panel.status:SetText("Awaiting confirmation")
		panel.info:SetText("A submitted mail may still finish. No new mail starts until success/failure is known. Check the draft; /reload only after reviewing an unresolved result.")
		panel:SetHeight(math.max(222,50+panel.info:GetStringHeight()+122))
		return
	end
	panel.stop:Hide();panel.details:SetWidth(280)
	local ok, mails = ns.TryPlan("Mail plan", ns.PlanMail)
	panel.send:SetEnabled(ok)
    if not ok then panel.status:SetText(BAD.."Mail plan unavailable|r");panel.info:SetText(ns.PlannerErrorText("Mail plan"));panel:SetHeight(math.max(222,50+panel.info:GetStringHeight()+122));return end
    panel.status:SetText(#mails>0 and (GOOD.."Ready to mail|r") or "Nothing ready to send")
    local info,_,kept=Presentation(mails)
    panel.info:SetText(info..(mailNotice and ("\n"..BAD..mailNotice.."|r") or ""))
    panel.details:SetText(kept>0 and ("Details / "..kept.." kept") or "Details...")
    panel.send:SetText(#mails>0 and ("Mail mats ("..#mails..")") or "Mail mats")
    panel:SetHeight(math.max(222,50+panel.info:GetStringHeight()+122))
end
ns.UpdateMailPanel = UpdatePanel

-- Collecting mail changes your bags again and again. Planning all mail after each piece is what
-- stuttered, so the panel waits until the bags are quiet (or ns.CALM_WAIT seconds have passed).
-- Clicking Mail mats or Details always plans anew, so nothing is ever sent from an old list.
local SETTLE = 0.7
local settleAt, settleBy
local function SettlePanel()
	if run or not panel or not panel:IsShown() then return end
	local now = GetTime()
	settleAt = now + SETTLE
	if settleBy then return end
	settleBy = now + ns.CALM_WAIT
	local function check()
		local left = math.min(settleAt, settleBy) - GetTime()
		if left > 0 then return C_Timer.After(math.max(left, 0.05), check) end
		settleBy = nil
		if not run then ns.Timed("mail panel", UpdatePanel) end
	end
	C_Timer.After(SETTLE, check)
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_TARGET_CHANGED", "PLAYER_LOGIN", "GROUP_JOINED", "CHAT_MSG_ADDON", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED", "MAIL_SEND_INFO_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED" }) do ev:RegisterEvent(e) end
local function OnEvent(_, event, a1, a2, a3, a4)
	if event == "PLAYER_TARGET_CHANGED" then
		ns.LearnUnitName("target")
	elseif event == "GROUP_ROSTER_UPDATE" then
		local n = GetNumGroupMembers and GetNumGroupMembers() or 0
		local unit = IsInRaid and IsInRaid() and "raid" or "party"
		for i = 1, n do ns.LearnUnitName(unit .. i) end
	elseif event == "PLAYER_LOGIN" then
		if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(NPREFIX) end
		C_Timer.After(30, function() Broadcast(true) end)
	elseif event == "GROUP_JOINED" then
		C_Timer.After(8, function() Broadcast(true) end)
	elseif event == "CHAT_MSG_ADDON" and a1 == NPREFIX then
		OnNeeds(a2, a3, a4)
	elseif event == "MAIL_SHOW" then
		-- ask for a fresh guild roster, so first names can be matched to surnames
		if IsInGuild and IsInGuild() then
			if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif GuildRoster then pcall(GuildRoster) end
		end
		if not panel then BuildPanel() end
		if MailFrame then ns.AttachTo(panel, MailFrame) ns.DockPanel(panel, MailFrame) end
		panel:Show()
		C_Timer.After(0.5, UpdatePanel)
		C_Timer.After(1, ns.AskRecipes)
	elseif event == "MAIL_CLOSED" then
		ns.CloseMailWindows()
	elseif event == "MAIL_SEND_INFO_UPDATE" then
		if run and run.wait then run.wait.wake() end
	elseif event == "PLAYER_REGEN_DISABLED" then
		if run then Stop("mailing stopped: combat.") end
	elseif event == "MAIL_SEND_SUCCESS" then
		local receipt=pendingSend
		pendingSend=nil
		local r=receipt and receipt.r
		if r and r.token==receipt.token and r.cur==receipt.m then
			r.sent = r.sent + 1
			-- remember what friends got, so their old list doesn't ask for it again
			local m = r.cur
			if m.key and not m.selling then
				r.delivered[m.key]=r.delivered[m.key] or {}
				for _,it in ipairs(m.items) do r.delivered[m.key][it.id]=(r.delivered[m.key][it.id] or 0)+it.count end
			end
			if m and not m.key then
				local f = Friends()[m.friend or m.to]
				if f then
					f.mailed = f.mailed or {}
					for _, it in ipairs(m.items) do
						if it.deReserve then
							f.deMailed=f.deMailed or {}
							for id,n in pairs(it.deReserve) do
								local old=f.deMailed[id]
								f.deMailed[id]={n=(old and time()-old.t<ns.DE_TRANSIT_AGE and old.n or 0)+n,t=time()}
							end
						end
						local r = it.req and f.requests and f.requests[it.req]
						if r then
							r.sent = r.sent or {}
							r.sent[it.id] = (r.sent[it.id] or 0) + it.count
							r.sentAt = time()
						else
							local e = f.mailed[it.id] or { n = 0 }
							e.n, e.t = e.n + it.count, time()
							f.mailed[it.id] = e
						end
					end
				end
			end
			r.state, r.token, r.cur, r.owned, r.wait = "wait", nil, nil, 0, nil
			if run==r then
				C_Timer.After(0.6, function() if run==r then SendNext() end end)
				UpdatePanel()
			else
				ns.ScanBags();ns.cache=nil
				if ns.UpdateMailPanel then ns.UpdateMailPanel() end
			end
		end
	elseif event == "MAIL_FAILED" then
		pendingSend=nil
		if run then Stop("mailing stopped: the mail didn't go through (check the name).")
		elseif ns.UpdateMailPanel then ns.UpdateMailPanel() end
	elseif event == "BAG_UPDATE_DELAYED" then
		if run and run.wait then run.wait.wake() end
		SettlePanel()
		if ns.RequestsChanged then ns.RequestsChanged() end
	end
end
ev:SetScript("OnEvent", OnEvent)

-- everything CowCraft opened for the mailbox goes away with it
function ns.CloseMailWindows()
	if run then Stop("mailing stopped: the mailbox closed.") end
	if panel then panel:Hide() end
	if rwin then rwin:Hide() end
	if picker then picker:Hide() end
	if ns._mailDialog and ns.HideDialog then ns.HideDialog() end
	ns._mailDialog = nil
end
if MailFrame and MailFrame.HookScript then MailFrame:HookScript("OnHide", function() ns.CloseMailWindows() end) end
ns._MailEvent = function(...) OnEvent(ev, ...) end
ns._OnNeeds = OnNeeds

-- /cc mailto <profession> <name|clear>, /cc mailconfirm, /cc needs
function ns.MailCommand(cmd, rest)
	if cmd == "selling" then
		ns.ShowSellingCharacter()
	elseif cmd == "request" or cmd == "requests" or cmd == "ask" then
		ns.ShowRequests()
	elseif cmd == "find" then
		local items = ns.ParseItems(rest)
		if #items == 0 then return Say("usage: /cc find <shift-click items, or names separated by commas>") end
		ns.FindItems(items)
	elseif cmd == "found" then
		ns.ShowFound()
	elseif cmd == "want" then
		local n, what = (rest or ""):match("^%s*(%d+)%s+(.+)$")
		local items = ns.ParseItems(what or rest)
		if #items ~= 1 then return Say("usage: /cc want <amount> <one item link or name>") end
		ns.WantItem(items[1], tonumber(n) or 1)
	elseif cmd == "metalfirst" then
		local v = (rest or ""):lower()
		if v:find("^black") or v:find("^bs") then Settings().metalFirst = "Blacksmithing"
		elseif v:find("^eng") then Settings().metalFirst = "Engineering" end
		Say("bars, stones and metal go to " .. (Settings().metalFirst or "Engineering") .. " first (/cc metalfirst engineering|blacksmithing).")
	elseif cmd == "mailfriends" then
		Settings().mailFriends = Settings().mailFriends == false
		Say("mailing to friends automatically: " .. (Settings().mailFriends and "on (friends whose CowCraft needs a material get it, after your own characters)." or "off (only your own characters, plus names you typed in the recipients)."))
		if ns.UpdateMailPanel then ns.UpdateMailPanel() end
	elseif cmd == "mailconfirm" then
		Settings().mailConfirm = not ConfirmOn()
		Say("mail preview " .. (ConfirmOn() and "on: you see the list before anything is sent." or "off: Mail mats sends right away."))
	elseif cmd == "mailto" then
		local prof, name = (rest or ""):match("^%s*(.-)%s+(%S+)%s*$")
		local p = prof and Canon(prof:gsub("^%l", string.upper))
		if not p then
			local lines = {}
			for _, pr in ipairs(ns.PROF_ORDER) do
				local to, _, auto = ns.MailRecipient(pr)
				table.insert(lines, pr .. ": " .. (to and (to .. (auto and " (auto)" or "")) or "-"))
			end
			return Say("mail recipients: " .. table.concat(lines, ", ") .. ". /cc mailto <profession> <name|clear>")
		end
		MailTo()[p] = (name ~= "clear") and name or nil
		Say(p .. " mats go to " .. (MailTo()[p] or ((ns.MailRecipient(p)) or "nobody") .. " (auto)") .. ".")
	elseif cmd == "needs" then
		if rest == "off" or rest == "on" then
			Settings().shareNeeds = (rest == "on")
			return Say("sharing your leveling needs with guild/group CowCraft users: " .. rest .. ".")
		end
		local names = {}
		for name, f in pairs(Friends()) do
			local n = 0
			for _, items in pairs(f.want or {}) do for _ in pairs(items) do n = n + 1 end end
			table.insert(names, name .. " (" .. n .. " items" .. (f.t and (", " .. (ns.AgeText and ns.AgeText(time() - f.t) or "")) or "") .. ")")
		end
		table.sort(names)
		Say((#names > 0 and ("friends' needs: " .. table.concat(names, ", ")) or "no friends' needs yet.") .. " Yours are shared " .. (SyncOn() and "(on" or "(off") .. ", /cc needs off|on).")
		Broadcast(true)
	end
end
ns._ClickSend = function() if run and run.state == "ready" then Clicked(ns.SendPrepared) end end


-- ---------------------------------------------------------------------------
-- Requests: ask friends' CowCraft for the mats you're missing for one recipe. Friends fill them from
-- what's left after their own characters (never their leveling stock), before friends' leveling needs.
-- A request stays until the mats are in your bags/bank (account-wide) or you cancel it.
--   "R:<char>:<recipe>:<qty>:<product>:<i>/<n>:id,q;"  what's still missing (base 36), in parts
--   "L:<char>:<recipe>,<recipe>,..."                     the requests that character still has open
-- ---------------------------------------------------------------------------
local function Requests()
	ns.db.requests = ns.db.requests or {}
	return ns.db.requests
end

-- what a request still lacks: { [id] = qty }, vendor mats left out
function ns.RequestMissing(r)
	local miss = {}
	for _, m in ipairs(r.mats or {}) do
		local id, q = m[1], m[2] * (r.qty or 1)
		if not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) then
			local left = q - (ns.Owned(id) or 0)
			if left > 0 then miss[id] = left end
		end
	end
	return miss
end

local lastSig = {}
-- force = send even if unchanged; toChannel/toTarget = send only there (a reply to one friend), and
-- leave lastSig alone so the next guild/group broadcast still goes out when something changed
function ns.SendRequests(force, toChannel, toTarget)
	if not ns._SyncOn() then return end
	local Q, B = ns._Queue, ns._B36
	local channels = {}
	if toChannel then
		table.insert(channels, toChannel)
		force = true
	else
		if IsInGuild and IsInGuild() then table.insert(channels, "GUILD") end
		local g = (IsInRaid and IsInRaid() and "RAID") or (IsInGroup and IsInGroup() and "PARTY")
		if g then table.insert(channels, g) end
	end
	if #channels == 0 then return end
	local open = {}   -- char name -> list of recipe ids
	for k, r in pairs(Requests()) do
		local name = ns.CharMailName(r.key)
		local miss = ns.RequestMissing(r)
		if not next(miss) then
			Requests()[k] = nil
			ns.say("request done: you have everything for " .. (r.name or "?") .. " x" .. (r.qty or 1) .. ".")
		elseif name then
			open[name] = open[name] or {}
			table.insert(open[name], B(r.rid))
			local chunks, buf = {}, ""
			local head = "R:" .. name .. ":" .. B(r.rid) .. ":" .. (r.qty or 1) .. ":" .. B(r.out or 0) .. ":"
			local ids = {}
			for id in pairs(miss) do table.insert(ids, id) end
			table.sort(ids)
			for _, id in ipairs(ids) do
				local e = B(id) .. "," .. B(math.min(miss[id], 99999)) .. ";"
				if #head + 8 + #buf + #e > 250 then table.insert(chunks, buf) buf = "" end
				buf = buf .. e
			end
			if buf ~= "" then table.insert(chunks, buf) end
			local sig = table.concat(chunks, "|")
			if force or lastSig[k] ~= sig then
				if not toChannel then lastSig[k] = sig end
				for _, ch in ipairs(channels) do
					for i, part in ipairs(chunks) do Q(head .. i .. "/" .. #chunks .. ":" .. part, ch, toTarget) end
				end
			end
		end
	end
	-- every own character: its open requests (an empty list tells friends to drop old ones)
	for _, key in ipairs(ns.Chars()) do
		local name = ns.CharMailName(key)
		if name then
			local list = table.concat(open[name] or {}, ",")
			if force or lastSig["L" .. name] ~= list then
				if not toChannel then lastSig["L" .. name] = list end
				for _, ch in ipairs(channels) do Q("L:" .. name .. ":" .. list, ch, toTarget) end
			end
		end
	end
	if ns.UpdateRequests then ns.UpdateRequests() end
end

-- open requests go out again now and then, so friends who were offline or zoning still get them:
-- every 15 minutes while any are open (guild/group), and to each friend whose CowCraft says hello
-- (their login "Q"), whispered to them only, at most once per 5 minutes per friend
ns.REQUEST_RESEND = 900
local replied = {}
ns.CommOnReset(function(key)
	for name in pairs(replied) do if ns.CommName(name) == key then replied[name] = nil end end
end)
function ns.ReplyRequests(sender)
	if not sender or not next(Requests()) then return end
	if replied[sender] and GetTime() - replied[sender] < 300 then return end
	replied[sender] = GetTime()
	ns.SendRequests(true, "WHISPER", sender)
end
local function Resend()
	if ns.db and next(Requests()) then ns.SendRequests(true) end
	C_Timer.After(ns.REQUEST_RESEND, Resend)
end
local rs = CreateFrame("Frame")
rs:RegisterEvent("PLAYER_LOGIN")
rs:SetScript("OnEvent", function() C_Timer.After(ns.REQUEST_RESEND, Resend) end)

local pendingCheck
function ns.RequestsChanged()
	if not next(Requests()) or pendingCheck then return end
	pendingCheck = true
	C_Timer.After(20, function() pendingCheck = false ns.SendRequests() end)
end

local incomingReq = {}
function ns._OnRequestMsg(kind, rest, from)
	ns.db.friends = ns.db.friends or {}
	local F = ns.db.friends
	if kind == "R" then
		local name, rid, qty, out, i, n, data = rest:match("^([^:]+):(%w+):(%d+):(%w+):(%d+)/(%d+):(.*)$")
		i, n = tonumber(i), tonumber(n)
		if not name or ns.OwnCharByName(name) or not i or n > 20 then return end
		local pk = from .. name .. rid
		if i == 1 then incomingReq[pk] = {} end
		local t = incomingReq[pk]
		if not t then return end
		for a, b in data:gmatch("(%w+),(%w+);") do
			local id, q = tonumber(a, 36), tonumber(b, 36)
			if id and q and q > 0 and q < 100000 then t[id] = q end
		end
		if i == n then
			incomingReq[pk] = nil
			local f = F[name] or { profs = {}, from = from }
			f.requests = f.requests or {}
			local key = tonumber(rid, 36)
			-- a fresh list counts what the friend has picked up. Mail still on its way (or unopened in
			-- their mailbox) isn't counted yet, so keep that part of what you sent: requests are re-sent
			-- every 15 minutes now and would otherwise ask you for the same mats twice
			local old = f.requests[key]
			local nr = { mats = t, qty = tonumber(qty), out = tonumber(out, 36), t = time() }
			if old and old.sent and (old.sentAt or 0) > time() - 7 * 86400 then
				for id, s in pairs(old.sent) do
					local oldq = old.mats and old.mats[id] or 0
					local keep = math.min(s, math.max(0, (t[id] or 0) - (oldq - s)))
					if keep > 0 then nr.sent = nr.sent or {} nr.sent[id] = keep end
				end
				if nr.sent then nr.sentAt = old.sentAt end
			end
			f.requests[key] = nr
			f.from = from
			F[name] = f
		end
	elseif kind == "L" then
		local name, list = rest:match("^([^:]+):(.*)$")
		if not name or ns.OwnCharByName(name) then return end
		local f = F[name]
		if not f or not f.requests then return end
		local keep = {}
		for a in list:gmatch("%w+") do keep[tonumber(a, 36)] = true end
		for rid in pairs(f.requests) do if not keep[rid] then f.requests[rid] = nil end end
	end
	if ns.UpdateMailPanel then C_Timer.After(0.2, ns.UpdateMailPanel) end
end

-- this character's recorded recipes: { rid, prof, name, out, mats }
local function MyRecipes(filter)
	local c = ns.db.chars[ns.charKey]
	local list = {}
	filter = type(filter) == "string" and filter:lower() or ""
	for prof, r in pairs(c and c.recipes or {}) do
		for rid, rec in pairs(r.list or {}) do
			if rec.name and not rec.unlearned and rec.mats and #rec.mats > 0 and (filter == "" or rec.name:lower():find(filter, 1, true)) then
				table.insert(list, { rid = rid, prof = prof, name = rec.name, out = rec.out or rec.item, mats = rec.mats })
			end
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

function ns.AddRequest(rec, qty)
	qty = math.max(1, math.floor(tonumber(qty) or 1))
	local r = { key = ns.charKey, rid = rec.rid, prof = rec.prof, name = rec.name, out = rec.out, mats = rec.mats, qty = qty, t = time() }
	local miss = ns.RequestMissing(r)
	if not next(miss) then
		ns.say("you already have everything for " .. rec.name .. " x" .. qty .. " (vendor mats aren't asked for).")
		return
	end
	Requests()[ns.charKey .. ":" .. rec.rid] = r
	local parts = {}
	for id, q in pairs(miss) do table.insert(parts, q .. " " .. ns.ItemName(id)) end
	table.sort(parts)
	ns.say("asked friends for " .. table.concat(parts, ", ") .. (rec.prof == "Item" and "." or (" (for " .. rec.name .. " x" .. qty .. ").")))
	ns.SendRequests()
end

function ns.CancelRequest(k)
	local r = Requests()[k]
	Requests()[k] = nil
	if r then ns.say("request cancelled: " .. (r.name or "?") .. ".") end
	ns.SendRequests()
end

local qwin
function ns.UpdateRequests()
	if not qwin or not qwin:IsShown() then return end
	local list = MyRecipes(qwin.search:GetText())
	for i, row in ipairs(qwin.rrows) do
		local e = list[i]
		row.e = e
		if e then
			row.text:SetText((qwin.sel and qwin.sel.rid == e.rid and "|cff40ff40> " or "") .. e.name .. " |cffa0a0a0(" .. e.prof .. ")|r")
			row:Show()
		else row:Hide() end
	end
	local mine = {}
	for k, r in pairs(Requests()) do if r.key == ns.charKey then table.insert(mine, { k = k, r = r }) end end
	table.sort(mine, function(a, b) return a.r.t < b.r.t end)
	for i, row in ipairs(qwin.qrows) do
		local e = mine[i]
		row.k = e and e.k
		if e then
			local miss = ns.RequestMissing(e.r)
			local parts = {}
			for id, q in pairs(miss) do table.insert(parts, q .. " " .. ns.ItemName(id)) end
			table.sort(parts)
			row.text:SetText(e.r.name .. " x" .. e.r.qty .. " (persistent; " .. ns.AgeText(time()-(e.r.t or time())) .. "): " .. (#parts > 0 and ("missing " .. table.concat(parts, ", ")) or "complete"))
			row:Show()
		else row:Hide() end
	end
	qwin.none:SetShown(#mine == 0)
	qwin.go:SetEnabled(qwin.sel ~= nil)
	if qwin.find then qwin.find:SetEnabled(qwin.sel ~= nil) end
	qwin.go:SetText(qwin.sel and ("Ask for " .. qwin.sel.name) or "Pick a recipe")
end

function ns.ShowRequests()
	if not qwin then
		qwin = CreateFrame("Frame", "CowCraftRequests", UIParent, "BackdropTemplate")
		qwin:SetSize(460, 420)
		qwin:SetPoint("CENTER")
		qwin:SetFrameStrata("DIALOG")
		qwin:SetMovable(true)
		qwin:EnableMouse(true)
		qwin:RegisterForDrag("LeftButton")
		qwin:SetScript("OnDragStart", qwin.StartMoving)
		qwin:SetScript("OnDragStop", qwin.StopMovingOrSizing)
		qwin:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		qwin:SetBackdropColor(0.05, 0.05, 0.08, 0.97)
		tinsert(UISpecialFrames, "CowCraftRequests")
		local t = qwin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		t:SetPoint("TOPLEFT", 12, -10)
		t:SetText("Ask friends for mats")
		local sub = qwin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sub:SetPoint("TOPLEFT", 12, -28)
		sub:SetWidth(430)
		sub:SetJustifyH("LEFT")
		sub:SetText("|cffa0a0a0Pick a recipe this character knows (open its profession window once so CowCraft has it). Friends' CowCraft mails what you're missing, never vendor mats.|r")
		local close = CreateFrame("Button", nil, qwin, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		qwin.search = CreateFrame("EditBox", nil, qwin, "InputBoxTemplate")
		qwin.search:SetSize(200, 20)
		qwin.search:SetPoint("TOPLEFT", 18, -60)
		qwin.search:SetAutoFocus(false)
		qwin.search:SetScript("OnTextChanged", function() ns.UpdateRequests() end)
		qwin.search:SetScript("OnEscapePressed", qwin.search.ClearFocus)
		local sl = qwin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sl:SetPoint("LEFT", qwin.search, "RIGHT", 8, 0)
		sl:SetText("search")
		qwin.rrows = {}
		for i = 1, 8 do
			local b = CreateFrame("Button", nil, qwin)
			b:SetSize(420, 18)
			b:SetPoint("TOPLEFT", 16, -84 - (i - 1) * 18)
			b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b.text:SetPoint("LEFT", 2, 0)
			b:SetScript("OnClick", function(self) qwin.sel = self.e ns.UpdateRequests() end)
			qwin.rrows[i] = b
		end
		local ql = qwin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		ql:SetPoint("TOPLEFT", 18, -238)
		ql:SetText("How many crafts:")
		qwin.qty = CreateFrame("EditBox", nil, qwin, "InputBoxTemplate")
		qwin.qty:SetSize(40, 20)
		qwin.qty:SetPoint("LEFT", ql, "RIGHT", 8, 0)
		qwin.qty:SetAutoFocus(false)
		qwin.qty:SetNumeric(true)
		qwin.qty:SetText("1")
		qwin.go = CreateFrame("Button", nil, qwin, "UIPanelButtonTemplate")
		qwin.go:SetSize(160, 22)
		qwin.go:SetPoint("LEFT", qwin.qty, "RIGHT", 10, 0)
		qwin.go:SetScript("OnClick", function() if qwin.sel then ns.AddRequest(qwin.sel, qwin.qty:GetText()) ns.UpdateRequests() end end)
		-- just look: which friends have the missing mats spare (nothing is requested)
		qwin.find = CreateFrame("Button", nil, qwin, "UIPanelButtonTemplate")
		qwin.find:SetSize(96, 22)
		qwin.find:SetPoint("LEFT", qwin.go, "RIGHT", 4, 0)
		qwin.find:SetText("Who has it?")
		qwin.find:SetScript("OnClick", function()
			if not qwin.sel then return end
			local q = tonumber(qwin.qty:GetText()) or 1
			local miss = ns.RequestMissing({ mats = qwin.sel.mats, qty = q })
			local items = {}
			for id, n in pairs(miss) do table.insert(items, { id, n }) end
			if #items == 0 then return Say("you already have everything for " .. qwin.sel.name .. " x" .. q .. ".") end
			ns.FindItems(items)
		end)
		local yl = qwin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		yl:SetPoint("TOPLEFT", 12, -268)
		yl:SetText("Your open requests")
		qwin.none = qwin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qwin.none:SetPoint("TOPLEFT", 18, -288)
		qwin.none:SetWidth(420);qwin.none:SetJustifyH("LEFT")
		qwin.none:SetText("None. Requests persist until fulfilled or canceled; age is separate from friend snapshot freshness.")
		local refresh=CreateFrame("Button",nil,qwin,"UIPanelButtonTemplate");refresh:SetSize(140,22);refresh:SetPoint("BOTTOMLEFT",14,12);refresh:SetText("Refresh requests");refresh:SetScript("OnClick",function() ns.SendRequests(true);ns.UpdateRequests() end)
		qwin.qrows = {}
		for i = 1, 6 do
			local r = CreateFrame("Frame", nil, qwin)
			r:SetSize(430, 20)
			r:SetPoint("TOPLEFT", 16, -286 - (i - 1) * 20)
			r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.text:SetPoint("LEFT", 2, 0)
			r.text:SetPoint("RIGHT", r, "RIGHT", -70, 0)
			r.text:SetJustifyH("LEFT")
			r.cancel = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
			r.cancel:SetSize(64, 18)
			r.cancel:SetPoint("RIGHT", 0, 0)
			r.cancel:SetText("Cancel")
			r.cancel:SetScript("OnClick", function() if r.k then ns.CancelRequest(r.k) ns.UpdateRequests() end end)
			qwin.qrows[i] = r
		end
	end
	qwin:Show()
	ns.UpdateRequests()
end

-- ---------------------------------------------------------------------------
-- Find: ask friends' CowCraft whether they have spare of specific items. Nothing about their bags or
-- bank is shared: each answers privately, only for the items asked, and only what's spare after all
-- of their own characters' leveling needs (and anything they hold). Vendor mats are never asked for.
--   "F:<ask>:id,q;id,q;..."          the ask (guild / group), q = how many you're after
--   "G:<ask>:<holder>:id,n;..."      a whispered answer: n spare, mostly on <holder>
-- /cc find <items>, /cc found, /cc want <n> <item> (turns it into a normal request)
-- ---------------------------------------------------------------------------
local function Found()
	ns.db.found = ns.db.found or {}
	return ns.db.found
end
local findAsked = {}   -- ask ids we've answered (once each)
local myAsk         -- { id = ask id, items = {[id] = q}, t }

-- what your account can spare of an item for a friend: owned minus every own character's leveling
-- need, minus held amounts; vendor mats and tools never count
function ns.SpareForFriends(id)
	if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] then return 0 end
	if ns.ToolKeep and ns.ToolKeep(id) then return 0 end
	if ns.GoldMat(id) then return 0 end
	local hold = (Settings().hold or {})[id]
	if hold == 0 then return 0 end
	local total, where = ns.Owned(id)
	local need = ns.BuildStockDemand()[id]
	local spare = total - (need and need.total or 0) - (hold or 0)
	local holder, most = nil, 0
	for _, w in ipairs(where or {}) do
		if w.key and w.bags + w.bank > most then holder, most = w.key, w.bags + w.bank end
	end
	return math.max(0, math.floor(spare)), holder
end

function ns.ParseItems(text)
	local list = {}
	for id in (text or ""):gmatch("item:(%d+)") do table.insert(list, tonumber(id)) end
	if #list == 0 then
		for part in (text or ""):gmatch("[^,]+") do
			local name = part:match("^%s*(.-)%s*$")
			local id = tonumber(name)
			if not id and name ~= "" then
				local _, l = ns.GetItemInfo(name)
				id = l and tonumber(l:match("item:(%d+)"))
			end
			if id then table.insert(list, id) end
		end
	end
	return list
end

function ns.FindItems(items)
	if not SyncOn() then return Say("sharing with friends is off.") end
	local Qt, B = ns._Queue, ns._B36
	local asks, names = {}, {}
	for _, x in ipairs(items) do
		local id, q = type(x) == "table" and x[1] or x, type(x) == "table" and x[2] or 0
		if not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) and not asks[id] and #names < 20 then
			asks[id] = q
			table.insert(names, ns.ItemName(id))
		end
	end
	if #names == 0 then return Say("nothing to ask for (vendor mats aren't asked: everyone buys their own).") end
	local channels = {}
	if IsInGuild and IsInGuild() then table.insert(channels, "GUILD") end
	local g = (IsInRaid and IsInRaid() and "RAID") or (IsInGroup and IsInGroup() and "PARTY")
	if g then table.insert(channels, g) end
	if #channels == 0 then return Say("you're not in a guild or group, so no friend's CowCraft can hear you.") end
	local ask = B(time() % 1679616) .. B(math.random(0, 35))
	myAsk = { id = ask, items = asks, t = time(), answers = 0 }
	local head, buf, chunks = "F:" .. ask .. ":", "", {}
	for id, q in pairs(asks) do
		local e = B(id) .. "," .. B(math.min(q, 99999)) .. ";"
		if #head + #buf + #e > 250 then table.insert(chunks, buf) buf = "" end
		buf = buf .. e
	end
	if buf ~= "" then table.insert(chunks, buf) end
	for _, ch in ipairs(channels) do for _, part in ipairs(chunks) do Qt(head .. part, ch) end end
	Say("asked friends who has spare " .. table.concat(names, ", ") .. ". Answers show up here in a few seconds (/cc found lists them again).")
	C_Timer.After(15, function()
		if myAsk and myAsk.id == ask and myAsk.answers == 0 then Say("no friend has any of that spare right now (or nobody with CowCraft is online).") end
	end)
end

function ns._OnFind(kind, rest, sender, from)
	if kind == "F" then
		if Settings().mailFriends == false then return end
		local ask, data = rest:match("^(%w+):(.*)$")
		if not ask or findAsked[from .. ask] then return end
		findAsked[from .. ask] = true
		local parts, holderCount = {}, {}
		for a in data:gmatch("(%w+),%w+;") do
			local id = tonumber(a, 36)
			local n, holder = 0
			if id then n, holder = ns.SpareForFriends(id) end
			if n > 0 then
				table.insert(parts, ns._B36(id) .. "," .. ns._B36(math.min(n, 99999)) .. ";")
				if holder then holderCount[holder] = (holderCount[holder] or 0) + 1 end
			end
		end
		if #parts == 0 then return end
		local holder, best = nil, 0
		for k, n in pairs(holderCount) do if n > best then holder, best = k, n end end
		local head = "G:" .. ask .. ":" .. (holder and ns.CharMailName(holder) or UnitName("player")) .. ":"
		local buf = ""
		for _, e in ipairs(parts) do
			if #head + #buf + #e > 250 then ns._Queue(head .. buf, "WHISPER", sender) buf = "" end
			buf = buf .. e
		end
		if buf ~= "" then ns._Queue(head .. buf, "WHISPER", sender) end
	elseif kind == "G" then
		local ask, holder, data = rest:match("^(%w+):([^:]+):(.*)$")
		if not ask or not myAsk or myAsk.id ~= ask then return end   -- only answers to our own ask
		local got = {}
		for a, b in data:gmatch("(%w+),(%w+);") do
			local id, n = tonumber(a, 36), tonumber(b, 36)
			if id and n and n > 0 and n < 100000 and myAsk.items[id] then
				Found()[id] = Found()[id] or {}
				Found()[id][from] = { n = n, holder = holder, t = time() }
				table.insert(got, n .. " " .. ns.ItemLink(id))
			end
		end
		if #got > 0 then
			myAsk.answers = myAsk.answers + 1
			Say(from .. " has spare " .. table.concat(got, ", ") .. (holder ~= from and (" (mostly on " .. holder .. ")") or "") .. ". /cc want <amount> <item> asks for it.")
		end
	end
end

function ns.ShowFound()
	local now, lines = time(), {}
	for id, by in pairs(Found()) do
		for who, e in pairs(by) do
			if now - e.t < 3 * 86400 then
				table.insert(lines, ns.ItemName(id) .. ": " .. who .. " has " .. e.n .. " spare (" .. ns.AgeText(now - e.t) .. ")")
			else by[who] = nil end
		end
		if not next(by) then Found()[id] = nil end
	end
	table.sort(lines)
	if #lines == 0 then return Say("no answers yet. /cc find <items> asks friends who has spare.") end
	Say("friends with spare (last 3 days):")
	for _, l in ipairs(lines) do Say("  " .. l) end
end

-- a request for one item, not tied to a recipe: friends fill it like a recipe request
function ns.WantItem(id, qty)
	qty = math.max(1, math.floor(tonumber(qty) or 1))
	local name = ns.ItemName(id)
	local rid = 900000000 + id   -- item requests live above any spell id
	local have = ns.Owned(id) or 0
	ns.AddRequest({ rid = rid, prof = "Item", name = name, out = id, mats = { { id, qty + have } } }, 1)
end

-- ---------------------------------------------------------------------------
-- Keeping things moving (Bob 2026-12-08, rules 5 and 7 to 11)
-- ---------------------------------------------------------------------------

-- Rule 5: what friends still need of an item for leveling (their CowCraft's guide route, so the
-- cheapest way to their next points, minus what you've mailed since). Post and the vendor leave that
-- much alone; Mail mats sends it.
-- Would Mail mats (step 5, friends' leveling) send this friend mats for this profession? The one
-- rule both Mail and ns.FriendNeed use, so Post / vendor never hold back stock for a friend that
-- Mail won't mail to (Bob's silk bug, 2026-12-09: First Aid typed to his own hunter, so friends'
-- First Aid wants never get mail, but the vendor and AH kept leaving the silk for them).
function ns.FriendGetsProf(name, prof, typedFor)
	if not typedFor then
		typedFor = {}
		for p, n in pairs(MailTo()) do if n ~= "" then typedFor[p] = n end end
	end
	local typed = typedFor[prof]
	if typed then return Lower(typed) == Lower(name) end
	return Settings().mailFriends ~= false
end
-- a friend Mail mats can reach at all: fresh data, not one of your characters, full name on Forever
function ns.FriendMailable(name, f, now)
	f = f or Friends()[name]
	if not f or not f.t or (now or time()) - f.t >= FRIEND_MAX_AGE or ns.OwnCharByName(name) then return false end
	local full = FullName(name)
	if IsForever() and not (full and full:find("%s")) then return false end
	-- unticked in the Mail mats list: nothing is mailed (or held back) for them
	if ns.MailSkipped(full or name) or ns.MailSkipped(name) then return false end
	return true, full or name
end

function ns.FriendNeed(id)
	if not SyncOn() then return 0 end
	if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] then return 0 end
	if ns.GoldMat(id) then return 0 end   -- your own big gold craft comes first
	local now, total = time(), 0
	local typedFor = {}
	for p, n in pairs(MailTo()) do if n ~= "" then typedFor[p] = n end end
	for name, f in pairs(Friends()) do
		if ns.FriendMailable(name, f, now) then
			total = total + (FriendWants(name, f, typedFor)[id] or 0)
		end
	end
	return total
end

-- Rule 8: auctions of this item that expired since it last sold
function ns.Strikes(id)
	local e = ns.SalesStore and ns.SalesStore()[id]
	if not e or not e.ev then return 0 end
	local n = 0
	for i = #e.ev, 1, -1 do
		local k = e.ev[i][2]
		if k == "sold" then break end
		if k == "expired" then n = n + 1 end
	end
	return n
end
ns.STRIKES = 2

-- Rule 9: bank stock untouched for 30 days that none of your characters needs for leveling
ns.STALE_DAYS = 30
function ns.IsStale(id)
	local c = ns.db.chars[ns.charKey]
	local t = c and c.bankTouched and c.bankTouched[id]
	if not t or time() - t < ns.STALE_DAYS * 86400 then return false end
	local hold = Settings().hold or {}
	if hold[id] or ns.ToolKeep(id) or ns.KeepDrink(id) or ns.GoldMat(id) then return false end
	if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] and ns.AccountUser(id) then return false end
	local an = ns.Analyze()
	if an.need and an.need[id] then return false end
	return true
end
-- stale stock Clear out took out: sold (or given) from your bags until it's gone
local function StaleSell()
	ns.db.staleSell = ns.db.staleSell or {}
	ns.db.staleSell[ns.charKey] = ns.db.staleSell[ns.charKey] or {}
	return ns.db.staleSell[ns.charKey]
end
ns.StaleSell = StaleSell

-- Rule 10: a reminder for items on hold longer than 30 days
function ns.HoldReminder(force)
	local hold = Settings().hold or {}
	Settings().holdAt = Settings().holdAt or {}
	local at, now, old = Settings().holdAt, time(), {}
	for id in pairs(at) do if not hold[id] then at[id] = nil end end
	for id in pairs(hold) do
		at[id] = at[id] or now
		if now - at[id] > 30 * 86400 then table.insert(old, ns.ItemLink(id) .. " (" .. math.floor((now - at[id]) / 86400) .. " days)") end
	end
	if #old > 0 or force then
		Say(#old > 0 and ("on hold for over 30 days: " .. table.concat(old, ", ") .. ". Still want them? /cc hold <item> keeps it 30 more days, /cc unhold <item> lets CowCraft sell or give it.")
			or "nothing on hold for over 30 days.")
	end
end
local rem = CreateFrame("Frame")
rem:RegisterEvent("PLAYER_LOGIN")
rem:SetScript("OnEvent", function() C_Timer.After(25, function() if ns.db then ns.HoldReminder() end end) end)
