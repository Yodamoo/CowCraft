-- CowCraft version check: one chat line, once, when
--   * the files were updated while WoW was running and the update adds files: WoW only reads the
--     file list (CowCraft.toc) at startup, so /reload isn't enough, the game needs a restart;
--   * a guildmate or group member has a newer CowCraft: update, then /reload (or restart, when
--     the new version adds files).
-- No popups. Turn it off with /cc versioncheck.
local ADDON, ns = ...

ns.VERSION = "1.0.80"   -- tools/release.sh keeps this in step with CowCraft.toc

-- every file in CowCraft.toc and something it defines: a missing one wasn't loaded
-- (add new files here; Version.lua itself is loaded last)
local FILES = {
	FarmData = "FARM_DATA", Farm = "FarmPlan",
	BulkScan = "StartBulkScan",
	Settings = "ShowSettings",
	DisenchantData = "DE_ITEMS", Disenchant = "DisenchantVerdict",
	GuideData = "CRAFT_GUIDES", GatherData = "GATHER_GUIDES", SourceData = "VENDORS", TrainerData = "TRAINERS",
	RecipeSources = "RSRC", MatSources = "MATSRC", Core = "CC", Advice = "PriceSourceName", Dialog = "Dialog",
	QuestData = "QUEST_SOURCES", QuestSources = "QuestSourceText",
	UI = "TAGS", Bank = "BankFocus", Shop = "BuyList", Craft = "CanMakeSchematic", Cooldowns = "ScanCooldowns",
	Scan = "AHStore", Buy = "AHBuyList", Post = "SalesStore", Mail = "PlanMail", Planner = "TryPlan", Disposition = "InitDisposition",
}
local PREFIX = "CowCraft"

-- a short fingerprint of the file list: two versions with different ones need a restart between them
local function FilesID()
	local names = {}
	for k in pairs(FILES) do table.insert(names, k) end
	table.sort(names)
	local h = 0
	for _, c in ipairs({ string.byte(table.concat(names, ","), 1, -1) }) do h = (h * 31 + c) % 2147483647 end
	return ("%x"):format(h)
end
local MY_FILES = FilesID()

local function Parts(v)
	local t = {}
	for n in tostring(v or ""):gmatch("%d+") do table.insert(t, tonumber(n)) end
	return t
end
-- 1 if a is newer than b, -1 if older, 0 if the same
local function Compare(a, b)
	local x, y = Parts(a), Parts(b)
	for i = 1, math.max(#x, #y) do
		local p, q = x[i] or 0, y[i] or 0
		if p ~= q then return p > q and 1 or -1 end
	end
	return 0
end
ns.CompareVersions = Compare

local function On() return not (ns.db and ns.db.settings and ns.db.settings.versionCheck == false) end

local function Say(msg) if ns.say then ns.say(msg) else print("|cff33ff99CowCraft|r: " .. msg) end end

-- files on disk vs what WoW loaded at startup
local function CheckLocal()
	local missing = {}
	for file, sym in pairs(FILES) do if ns[sym] == nil then table.insert(missing, file) end end
	local toc = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
	if #missing > 0 then
		table.sort(missing)
		Say("|cffff8040CowCraft " .. ns.VERSION .. " was installed while WoW was running and adds files ("
			.. table.concat(missing, ", ") .. "): exit and restart WoW to finish the update. Some features won't work until then.|r")
		return
	end
	if toc and Compare(ns.VERSION, toc) > 0 and ns.db and ns.db.settings.versionNoted ~= ns.VERSION then
		ns.db.settings.versionNoted = ns.VERSION
		Say("updated to " .. ns.VERSION .. ".")
	end
end

-- other players' versions, over the guild and group addon channels
local told, replied, lastHello = {}, {}, {}
ns.CommOnReset(function(key)
	for name in pairs(replied) do if ns.CommName(name) == key then replied[name] = nil end end
end)

local function Send(kind, channel, target)
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
	ns.CommQueue(PREFIX, kind .. ":" .. ns.VERSION .. ":" .. MY_FILES, channel, target)
end

local function Hello(channel)
	if not On() then return end
	if lastHello[channel] and GetTime() - lastHello[channel] < 300 then return end
	lastHello[channel] = GetTime()
	Send("HI", channel)
end

local function GroupChannel()
	if IsInRaid and IsInRaid() then return "RAID" end
	if IsInGroup and IsInGroup() then return "PARTY" end
end

local function OnMessage(text, channel, sender)
	if not On() or not text or not sender then return end
	local me = UnitName("player")
	local who = Ambiguate and Ambiguate(sender, "none") or sender
	if who == me then return end
	local kind, ver, files = text:match("^(%u+):([%d%.]+):(%x*)$")
	if not kind then return end
	if kind == "HI" then ns.CommPeerSeen(sender) end
	local cmp = Compare(ver, ns.VERSION)
	if cmp > 0 and not told[ver] then
		told[ver] = true
		local after = (files ~= "" and files ~= MY_FILES) and "then exit and restart WoW (it adds files, so /reload isn't enough)" or "then /reload"
		Say(("a newer CowCraft (%s) is out, %s has it. Update it, %s."):format(ver, who, after))
	elseif cmp < 0 and kind == "HI" then
		-- they have an older one: tell them (once per player per session)
		if not replied[sender] then
			replied[sender] = true
			Send("V", "WHISPER", sender)
		end
	end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("GROUP_JOINED")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
	if event == "PLAYER_LOGIN" then
		if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
		C_Timer.After(5, function()
			CheckLocal()
			if IsInGuild and IsInGuild() then Hello("GUILD") end
			local g = GroupChannel()
			if g then Hello(g) end
		end)
	elseif event == "GROUP_JOINED" then
		C_Timer.After(3, function() local g = GroupChannel() if g then Hello(g) end end)
	elseif event == "CHAT_MSG_ADDON" and a1 == PREFIX then
		OnMessage(a2, a3, a4)
	end
end)

-- /cc versioncheck: turn the update notes on or off
function ns.ToggleVersionCheck()
	ns.db.settings.versionCheck = not On()
	Say("version check " .. (On() and "on" or "off") .. ".")
end
