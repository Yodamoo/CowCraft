-- CowCraft cooldown alarm: transmutes (and other long profession cooldowns like Mooncloth or the
-- Salt Shaker). Tracks every character. When one is ready on the character you're playing you get a
-- big flashing banner plus a sound, repeated every few minutes until you do it, snooze it or dismiss
-- it. In combat it waits until combat ends. It only uses a plain frame (no secure/protected code).

local ADDON, ns = ...

local REPEAT = 300 -- seconds between repeat alarms
local CHECK = 15
local SOUNDS = {
	{ name = "Raid warning", kit = 8959 },
	{ name = "Ready check", kit = 8960 },
	{ name = "Alarm clock", kit = 12867 },
	{ name = "Level up", kit = 888 },
}

local function settings()
	local s = ns.db.settings
	s.cd = s.cd or { on = true, sound = 1, snooze = 15 }
	return s.cd
end

local function IsTracked(name, cd)
	if not name then return false end
	if name:find("^Transmute") then return true end
	return cd and cd > 3600
end

local function Store(key, id, name, readyAt)
	local c = ns.db.chars[key]
	if not c then return end
	c.cooldowns = c.cooldowns or {}
	local e = c.cooldowns[id] or {}
	-- already ready: keep the old time so a dismissed alarm stays dismissed
	if not (readyAt <= time() and e.readyAt and e.readyAt <= time()) then e.readyAt = readyAt end
	e.name = name
	c.cooldowns[id] = e
end

-- read cooldowns from the open profession window
function ns.ScanCooldowns()
	local T = C_TradeSkillUI
	if not (T and T.GetAllRecipeIDs and T.GetRecipeCooldown) then return end
	if T.IsTradeSkillLinked and T.IsTradeSkillLinked() then return end
	for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
		local ri = ns.TradeInfo(id)
		if ri and ri.learned then
			local cd = T.GetRecipeCooldown(id)
			if IsTracked(ri.name, cd) then
				Store(ns.charKey, id, ri.name, time() + (cd or 0))
				local e = ns.me.cooldowns[id]
				if cd and cd > 3600 then e.duration = math.max(e.duration or 0, cd) end
			end
		end
	end
end

local function SpellCooldownLeft(spellID)
	if C_Spell and C_Spell.GetSpellCooldown then
		local info = C_Spell.GetSpellCooldown(spellID)
		if info and info.duration and info.duration > 60 then
			return info.startTime + info.duration - GetTime()
		end
	elseif GetSpellCooldown then
		local start, dur = GetSpellCooldown(spellID)
		if dur and dur > 60 then return start + dur - GetTime() end
	end
end

-- ---------------------------------------------------------------------------
-- The alarm banner
-- ---------------------------------------------------------------------------

local banner, lastAlarm, pendingCombat = nil, 0, false

local function BuildBanner()
	banner = CreateFrame("Frame", "CowCraftAlarm", UIParent, "BackdropTemplate")
	banner:SetSize(560, 110)
	banner:SetPoint("TOP", UIParent, "TOP", 0, -140)
	banner:SetFrameStrata("FULLSCREEN_DIALOG")
	banner:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
		tile = true, tileSize = 16, edgeSize = 32,
		insets = { left = 8, right = 8, top = 8, bottom = 8 },
	})
	banner:SetBackdropColor(0.35, 0.05, 0.4, 0.95)
	banner:SetMovable(true)
	banner:EnableMouse(true)
	banner:RegisterForDrag("LeftButton")
	banner:SetScript("OnDragStart", banner.StartMoving)
	banner:SetScript("OnDragStop", banner.StopMovingOrSizing)
	ns.MakeScalable(banner, "alarm")
	local icon = banner:CreateTexture(nil, "ARTWORK")
	icon:SetSize(56, 56)
	icon:SetPoint("LEFT", 18, 6)
	icon:SetTexture("Interface\\Icons\\INV_Misc_StoneTablet_05")
	banner.title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	banner.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 14, 2)
	banner.title:SetText("|cffffd100TRANSMUTE READY!|r")
	banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	banner.text:SetPoint("TOPLEFT", banner.title, "BOTTOMLEFT", 0, -6)
	banner.text:SetPoint("RIGHT", banner, "RIGHT", -16, 0)
	banner.text:SetJustifyH("LEFT")
	local function btn(text, x, fn)
		local b = CreateFrame("Button", nil, banner, "UIPanelButtonTemplate")
		b:SetSize(110, 22)
		b:SetText(text)
		b:SetPoint("BOTTOMRIGHT", banner, "BOTTOMRIGHT", x, 12)
		b:SetScript("OnClick", fn)
		return b
	end
	btn("Dismiss", -14, function() ns.DismissAlarm() end)
	banner.snooze = btn("Snooze", -130, function() ns.SnoozeAlarm() end)
	-- pulsing glow
	local ag = banner:CreateAnimationGroup()
	ag:SetLooping("BOUNCE")
	local a = ag:CreateAnimation("Alpha")
	a:SetFromAlpha(1)
	a:SetToAlpha(0.55)
	a:SetDuration(0.6)
	banner.pulse = ag
	banner:Hide()
end

local function InCombat() return InCombatLockdown() or UnitAffectingCombat("player") end

local function ReadyHere()
	local list = {}
	local now = time()
	for id, e in pairs(ns.me and ns.me.cooldowns or {}) do
		if e.readyAt and e.readyAt <= now and e.dismissed ~= e.readyAt then
			table.insert(list, { id = id, e = e })
		end
	end
	table.sort(list, function(a, b) return a.e.name < b.e.name end)
	return list
end

local function ReadyOnAlts()
	local out = {}
	local now = time()
	for key, c in pairs(ns.db.chars) do
		if key ~= ns.charKey then
			for _, e in pairs(c.cooldowns or {}) do
				if e.readyAt and e.readyAt <= now then
					table.insert(out, c.name .. " (" .. e.name .. ")")
				end
			end
		end
	end
	table.sort(out)
	return out
end

local function Alarm(list, test)
	if not banner then BuildBanner() end
	local names = {}
	for _, x in ipairs(list) do table.insert(names, x.e.name) end
	banner.text:SetText(table.concat(names, ", ") .. "\n|cffa0a0a0Open the matching profession to use this cooldown.|r")
	banner.title:SetText(test and "|cffffd100TEST: PROFESSION COOLDOWN READY!|r" or "|cffffd100PROFESSION COOLDOWN READY!|r")
	banner.snooze:SetText("Snooze " .. settings().snooze .. "m")
	banner:Show()
	banner.pulse:Play()
	local snd = SOUNDS[settings().sound] or SOUNDS[1]
	PlaySound(snd.kit, "Master")
	if RaidNotice_AddMessage and RaidWarningFrame then
		RaidNotice_AddMessage(RaidWarningFrame, "CowCraft: " .. table.concat(names, ", ") .. " ready!", ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.3, b = 1 })
	end
	ns.say("|cffff66ff" .. table.concat(names, ", ") .. " is ready!|r")
	lastAlarm = GetTime()
end

function ns.DismissAlarm()
	for _, x in ipairs(ReadyHere()) do x.e.dismissed = x.e.readyAt end
	if banner then banner:Hide() banner.pulse:Stop() end
end

function ns.SnoozeAlarm()
	settings().snoozeUntil = time() + settings().snooze * 60
	if banner then banner:Hide() banner.pulse:Stop() end
	ns.say("transmute reminder snoozed for " .. settings().snooze .. " minutes.")
end

local function Check()
	if not ns.me or not settings().on then return end
	local list = ReadyHere()
	if #list == 0 then
		if banner and banner:IsShown() then banner:Hide() banner.pulse:Stop() end
		return
	end
	if settings().snoozeUntil and time() < settings().snoozeUntil then return end
	if InCombat() then pendingCombat = true return end
	if banner and banner:IsShown() then
		if GetTime() - lastAlarm >= REPEAT then Alarm(list) end
		return
	end
	if lastAlarm == 0 or GetTime() - lastAlarm >= REPEAT then Alarm(list) end
end
ns.CheckCooldowns = Check

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_SUCCEEDED",
	"TRADE_SKILL_SHOW" }) do   -- recipe list updates: Core.lua's recipe scan calls ScanCooldowns
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, unit, _, spellID)
	if event == "PLAYER_LOGIN" then
		C_Timer.After(8, function()
			local alts = ReadyOnAlts()
			if #alts > 0 and settings().on then
				ns.say("|cffff66ffready on your other characters:|r " .. table.concat(alts, ", "))
			end
			Check()
		end)
		C_Timer.NewTicker(CHECK, Check)
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- never show it over a fight
		if banner and banner:IsShown() then banner:Hide() banner.pulse:Stop() pendingCombat = true end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if pendingCombat then
			pendingCombat = false
			lastAlarm = 0
			C_Timer.After(2, Check)
		end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if unit ~= "player" or not spellID then return end
		local e = ns.me and ns.me.cooldowns and ns.me.cooldowns[spellID]
		local name = e and e.name or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)) or (GetSpellInfo and GetSpellInfo(spellID))
		if not (e or (name and name:find("^Transmute"))) then return end
		C_Timer.After(1, function()
			local left = SpellCooldownLeft(spellID) or (e and e.duration) or 86400
			Store(ns.charKey, spellID, name, time() + left)
			if banner and banner:IsShown() then banner:Hide() banner.pulse:Stop() end
			ns.say(name .. " done. Next one in about " .. math.floor(left / 3600 + 0.5) .. "h.")
		end)
	else
		C_Timer.After(0.8, ns.ScanCooldowns)
	end
end)

function ns.CooldownCommand(rest)
	local cmd, arg = rest:match("^(%S*)%s*(.*)$")
	local s = settings()
	if cmd == "test" then
		Alarm({ { e = { name = "Transmute: Arcanite (test)" } } }, true)
	elseif cmd == "off" or cmd == "on" then
		s.on = (cmd == "on")
		ns.say("transmute alarm " .. cmd .. ".")
	elseif cmd == "sound" then
		local n = tonumber(arg)
		if n and SOUNDS[n] then s.sound = n PlaySound(SOUNDS[n].kit, "Master") end
		local t = {}
		for i, x in ipairs(SOUNDS) do table.insert(t, i .. "=" .. x.name .. (i == s.sound and " (on)" or "")) end
		ns.say("sounds: " .. table.concat(t, ", ") .. ". /cc transmute sound <number>")
	elseif cmd == "snooze" then
		local n = tonumber(arg)
		if n and n > 0 then s.snooze = n end
		ns.say("snooze length is " .. s.snooze .. " minutes.")
	else
		local lines = {}
		for _, key in ipairs(ns.Chars()) do
			local c = ns.db.chars[key]
			for _, e in pairs(c.cooldowns or {}) do
				local left = (e.readyAt or 0) - time()
				table.insert(lines, c.name .. ": " .. e.name .. " - " .. (left <= 0 and "|cff40ff40READY|r" or (math.floor(left / 3600) .. "h " .. math.floor(left % 3600 / 60) .. "m")))
			end
		end
		ns.say(#lines > 0 and table.concat(lines, "; ") or "no transmutes recorded yet: open Alchemy once on each alchemist.")
		ns.say("/cc transmute test | sound <n> | snooze <minutes> | on | off")
	end
end
