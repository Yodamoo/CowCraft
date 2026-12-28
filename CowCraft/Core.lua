-- CowCraft core: saved data, profession/recipe scanning, bag and bank scanning.
-- Everything is stored account-wide in CowCraftDB so every character can see every other one.

local ADDON, ns = ...

local CC = CreateFrame("Frame")
ns.CC = CC

-- Shared addon transport. A successful API call only queues a packet; delivery can
-- still fail later through CHAT_MSG_SYSTEM. Never filter that user-visible event.
-- Keep recipient state in memory only; saved friend/price/need data is untouched.
local commOut, commBlocked, commRecent, commSeen, commReset = {}, {}, {}, {}, {}
local commSending = false
function ns.CommName(name)
	if type(name) ~= "string" or name == "" then return nil end
	-- CommTidy understands Forever surnames and its optional internal realm tag.
	-- Never expand a bare first name: that could cancel a different same-first peer.
	if ns.CommTidy then name = ns.CommTidy(name) end
	return name:lower()
end
function ns.CommOnReset(fn) commReset[#commReset + 1] = fn end
local function CommPurge(key)
	for i = #commOut, 1, -1 do
		if commOut[i].key == key then table.remove(commOut, i) end
	end
end
local function CommOffline(key)
	commBlocked[key] = GetTime() + 60
	commSeen[key] = nil
	CommPurge(key)
end
-- Only a new handshake from the actual peer lifts a failed-recipient cooldown.
-- No retry timer, replay of partial packets, or saved last-seen connectivity guess.
function ns.CommPeerSeen(sender)
	local key = ns.CommName(sender)
	if not key then return end
	commSeen[key] = GetTime()
	if commBlocked[key] then
		commBlocked[key] = nil
		commRecent[key] = nil
		for _, fn in ipairs(commReset) do fn(key) end
	end
end
local function CommRosterOffline(key, refreshed)
	-- Incoming handshakes can precede refreshed roster data at login. Unknown or
	-- missing APIs are not evidence of connectivity (nor a reason to drop data).
	-- Do not re-read an indefinitely stale offline snapshot after a proven login.
	-- A later roster event may supersede it; send failures always supersede it.
	if commSeen[key] and (not refreshed or GetTime() - commSeen[key] < 5) then return false end
	if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
		local ok, n = pcall(C_FriendList.GetNumFriends)
		if ok and type(n) == "number" then for i = 1, n do
			local good, info = pcall(C_FriendList.GetFriendInfoByIndex, i)
			if good and type(info) == "table" and ns.CommName(info.name) == key and info.connected == false then return true end
		end end
	end
	if GetNumGuildMembers and GetGuildRosterInfo then
		local ok, n = pcall(GetNumGuildMembers)
		if ok and type(n) == "number" then for i = 1, n do
			local good, name, _, _, _, _, _, _, _, online = pcall(GetGuildRosterInfo, i)
			if good and ns.CommName(name) == key and online == false then return true end
		end end
	end
	return false
end
local function CommPump()
	if commSending then return end
	local m = table.remove(commOut, 1)
	while m and m.key and ((commBlocked[m.key] and GetTime() < commBlocked[m.key]) or CommRosterOffline(m.key)) do
		CommOffline(m.key)
		m = table.remove(commOut, 1)
	end
	if not m then return end
	commSending = true
	if C_ChatInfo and C_ChatInfo.SendAddonMessage then
		if m.key then commRecent[m.key] = GetTime() end
		local ok = pcall(C_ChatInfo.SendAddonMessage, m.prefix, m.msg, m.channel, m.target)
		if not ok and m.key then CommOffline(m.key) end
	end
	C_Timer.After(1, function() commSending = false CommPump() end)
end
function ns.CommQueue(prefix, msg, channel, target)
	local key = channel == "WHISPER" and ns.CommName(target) or nil
	if channel == "WHISPER" and not key then return false end
	if key and commBlocked[key] and GetTime() < commBlocked[key] then return false end
	if #commOut >= 520 then return false end
	commOut[#commOut + 1] = {prefix=prefix, msg=msg, channel=channel, target=target, key=key}
	CommPump()
	return true
end
local function CommSystem(text)
	if type(text) ~= "string" then return end
	local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S
	if type(fmt) ~= "string" then return end
	-- Escape all Lua pattern characters, then replace exactly one localized %s.
	local start, stop = fmt:find("%s", 1, true)
	if not start then start, stop = fmt:find("%1$s", 1, true) end
	if not start then return end
	local before, after = fmt:sub(1, start - 1), fmt:sub(stop + 1)
	if before:find("%%") or after:find("%%") then return end
	local function esc(s) return (s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")) end
	local name = text:match("^" .. esc(before) .. "(.+)" .. esc(after) .. "$")
	local key = ns.CommName(name)
	-- Correlate only exact names recently whispered by CowCraft. Manual failures
	-- without CowCraft traffic do nothing; the original error always remains visible.
	if key and commRecent[key] and GetTime() - commRecent[key] <= 10 then CommOffline(key) end
end
local commEv = CreateFrame("Frame")
commEv:RegisterEvent("CHAT_MSG_SYSTEM")
commEv:RegisterEvent("FRIENDLIST_UPDATE")
commEv:RegisterEvent("GUILD_ROSTER_UPDATE")
commEv:SetScript("OnEvent", function(_, event, text)
	if event == "CHAT_MSG_SYSTEM" then CommSystem(text) else
		local peers = {}
		for _, m in ipairs(commOut) do if m.key then peers[m.key] = true end end
		for key in pairs(peers) do if CommRosterOffline(key, true) then CommOffline(key) end end
	end
end)

ns.DEFAULT_PRICE = "first(dbmarket, dbminbuyout, dbregionmarketavg)"

local function say(msg) print("|cff66ccffCowCraft:|r " .. msg) end
ns.say = say

-- Put a CowCraft panel on the same layer as the window it sits next to, so clicking either
-- window brings both forward together instead of the panel floating over everything.
-- The panel stays a child of UIParent (as a child of the window, window movers would treat it as
-- part of that window) and follows the window's layer while shown.
-- Falls back to its own high layer when there is no host window.
local function Follow(self)
	local h = self.ccHost
	if not h then return end
	local strata, level = h:GetFrameStrata(), h:GetFrameLevel() + 1
	if self:GetFrameStrata() ~= strata then self:SetFrameStrata(strata) end
	if self:GetFrameLevel() ~= level then self:SetFrameLevel(level) end
	-- docked above/below: re-fit when the window moves and the room on screen changes
	if self.ccOnDock and ns.PanelWide(self) then
		local now = GetTime()
		if not self.ccRoomAt or now - self.ccRoomAt > 0.2 then
			self.ccRoomAt = now
			local room = ns.PanelRoom(self)
			if room and math.abs(room - (self.ccRoom or 0)) > 1 then self.ccOnDock(self) end
		end
	end
end
function ns.AttachTo(f, host)
	f.ccHost = host
	if not f.ccFollow then
		f.ccFollow = true
		f:HookScript("OnUpdate", Follow)
	end
	if host then Follow(f) else f:SetFrameStrata("HIGH") end
end

-- Docking: with snapping on, a dropped panel docks at the nearest spot around its window.
-- Left/right: the top or bottom corner on that side. The right side goes past anything
-- sticking out of the window's right edge (the profession window's side tabs).
-- Top/bottom (panels that support it): above or below the window, stretched to its width (back to
-- normal width elsewhere), as tall as their contents and the room on screen allow.
-- Modes: TR/BR/TL/BL = docked at that corner, T/B = above/below, "free" = where it was dropped.

-- how far (screen units) the host's children stick out past its right edge
local function SideTabs(host)
	local hr = host:GetRight()
	if not hr then return 0 end
	local H, out = hr * host:GetEffectiveScale(), 0
	for _, c in ipairs({ host:GetChildren() }) do
		if c.IsShown and c:IsShown() then
			local l, r = c:GetLeft(), c:GetRight()
			if l and r then
				local cs = c:GetEffectiveScale()
				local L, R = l * cs, r * cs
				if R > H + 1 and L > H - 80 and R - H < 160 then out = math.max(out, R - H) end
			end
		end
	end
	return out
end

local function DockMode(f)
	local d = ns.db.settings.dock
	return d and d[f.ccDockKey] or f.ccDockDefault or "TR"
end

-- panels docked at the same corner of the same window stack instead of covering each other:
-- the one shown first takes the corner, the next goes below it (above it at bottom corners).
local docked, shownSeq = {}, 0
local STACK = { TR = { "TOPLEFT", "BOTTOMLEFT", -4 }, TL = { "TOPRIGHT", "BOTTOMRIGHT", -4 },
	BR = { "BOTTOMLEFT", "TOPLEFT", 4 }, BL = { "BOTTOMRIGHT", "TOPRIGHT", 4 } }
-- One column per side: panels at the top corner first (in the order they opened), then the
-- ones at the bottom corner. With a top panel on that side, bottom panels line up under the column
-- (a tall bottom panel would otherwise grow up over the top one); without one they stack upward.
local SIDE = { TR = "R", BR = "R", TL = "L", BL = "L" }
local function Snapped(o)
	local sn = ns.db.settings.snap
	return not (sn and sn[o.ccDockKey] == false)
end
local function Column(host, side)
	local top, bottom = {}, {}
	for o in pairs(docked) do
		local m = DockMode(o)
		if o:IsShown() and o.ccDockHost == host and SIDE[m] == side and Snapped(o) then
			table.insert((m == "TR" or m == "TL") and top or bottom, o)
		end
	end
	local by = function(a, b) return (a.ccShownAt or 0) < (b.ccShownAt or 0) end
	table.sort(top, by) table.sort(bottom, by)
	return top, bottom
end
-- returns the panel to attach to and the anchor { point, relativePoint, y }
local function StackedOn(f, host, mode)
	local side = SIDE[mode]
	if not side then return nil end
	local top, bottom = Column(host, side)
	local isTop = (mode == "TR" or mode == "TL")
	local list = {}
	for _, o in ipairs(top) do if o ~= f then table.insert(list, o) end end
	local down = side == "R" and { "TOPLEFT", "BOTTOMLEFT", -4 } or { "TOPRIGHT", "BOTTOMRIGHT", -4 }
	if isTop then
		-- under the top panels that opened before this one
		local prev
		for _, o in ipairs(list) do if (o.ccShownAt or 0) < (f.ccShownAt or 0) then prev = o end end
		return prev, down
	end
	if #list > 0 then
		-- bottom panel with a top column: below the last top panel, then the earlier bottom ones
		local prev = list[#list]
		for _, o in ipairs(bottom) do if o ~= f and (o.ccShownAt or 0) < (f.ccShownAt or 0) then prev = o end end
		return prev, down
	end
	local prev
	for _, o in ipairs(bottom) do if o ~= f and (o.ccShownAt or 0) < (f.ccShownAt or 0) then prev = o end end
	return prev, STACK[mode]
end
local function Restack(host)
	for other in pairs(docked) do
		if other:IsShown() and other.ccDockHost == host and STACK[DockMode(other)] then ns.DockPanel(other, host, true, true) end
	end
end

-- /cc dock: where every docked panel is and why (for bug reports)
function ns.DockReport()
	for f in pairs(docked) do
		local snap = ns.db.settings.snap
		local p, rel, rp, x, y = f:GetPoint()
		local relName = rel and (rel.GetName and rel:GetName()) or tostring(rel)
		say(("%s: %s, snap %s, %s, at %s of %s %s (%d, %d)"):format(f.ccDockKey or "?", DockMode(f),
			(snap and snap[f.ccDockKey] == false) and "off" or "on", f:IsShown() and "shown" or "hidden",
			tostring(p), tostring(relName), tostring(rp), math.floor(x or 0), math.floor(y or 0)))
	end
end

function ns.DockPanel(f, host, again, restacking)
	local mode = DockMode(f)
	-- Snap off: the panel stays where you put it (never docked or stacked)
	local snap = ns.db.settings.snap
	if snap and f.ccDockKey and snap[f.ccDockKey] == false then mode = "free" end
	f.ccDockHost = host
	if not docked[f] then
		docked[f] = true
		f.ccShownAt = f.ccShownAt or 0
		f:HookScript("OnShow", function(self)
			shownSeq = shownSeq + 1
			self.ccShownAt = shownSeq
			if self.ccDockHost then Restack(self.ccDockHost) end
		end)
		f:HookScript("OnHide", function(self) if self.ccDockHost then Restack(self.ccDockHost) end end)
	end
	if not f:IsShown() or (f.ccShownAt or 0) == 0 then shownSeq = shownSeq + 1 f.ccShownAt = shownSeq end
	f:ClearAllPoints()
	local under, st
	if host and STACK[mode] then under, st = StackedOn(f, host, mode) end
	if under then
		if f.ccBaseWidth then f:SetWidth(f.ccBaseWidth) end
		f:SetPoint(st[1], under, st[2], 0, st[3])
		if f.ccOnDock then f.ccOnDock(f) end
		if not restacking then Restack(host) end
		return
	end
	if f.ccBaseWidth and not (host and (mode == "T" or mode == "B")) then f:SetWidth(f.ccBaseWidth) end
	if mode == "free" or not host then
		local pos = f.ccPosKey and ns.db.settings[f.ccPosKey]
		if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
		elseif host then f:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, 0)
		else f:SetPoint("CENTER") end
		if f.ccOnDock then f.ccOnDock(f) end
		return
	end
	if mode == "TR" or mode == "BR" then
		local x = 4 + SideTabs(host) / f:GetEffectiveScale()
		if mode == "TR" then f:SetPoint("TOPLEFT", host, "TOPRIGHT", x, 0)
		else f:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", x, 0) end
		-- the window may lay out its tabs a moment after it shows
		if not again then C_Timer.After(0.1, function() if f:IsShown() and DockMode(f) == mode then ns.DockPanel(f, host, true) end end) end
		if f.ccOnDock then f.ccOnDock(f) end
		if not restacking then Restack(host) end
		return
	elseif mode == "TL" then f:SetPoint("TOPRIGHT", host, "TOPLEFT", -4, 0)
	elseif mode == "BL" then f:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", -4, 0)
	elseif mode == "T" then
		f:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 0, 4)
		f:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", 0, 4)
	else
		f:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, -4)
		f:SetPoint("TOPRIGHT", host, "BOTTOMRIGHT", 0, -4)
	end
	if f.ccOnDock then f.ccOnDock(f) end
	if host and not restacking then Restack(host) end
end

-- true when docked above or below its window (stretched to the window's width)
function ns.PanelWide(f)
	local m = DockMode(f)
	return f.ccDockHost ~= nil and (m == "T" or m == "B")
end

-- height (in the panel's own units) there is on screen above / below the window, when docked there
function ns.PanelRoom(f)
	local host = f.ccDockHost
	if not (host and host:GetTop() and UIParent:GetTop()) then return nil end
	local hs, us, fs = host:GetEffectiveScale(), UIParent:GetEffectiveScale(), f:GetEffectiveScale()
	local room
	if DockMode(f) == "T" then room = UIParent:GetTop() * us - host:GetTop() * hs
	elseif DockMode(f) == "B" then room = host:GetBottom() * hs - UIParent:GetBottom() * us
	else return nil end
	return math.max(0, room / fs - 8)
end

local function SavePos(f)
	local l, t = f:GetLeft(), f:GetTop()
	if l and t then ns.db.settings[f.ccPosKey] = { "TOPLEFT", "BOTTOMLEFT", l, t } end
end

local function SnapOn(f)
	local s = ns.db.settings.snap
	return not (s and s[f.ccDockKey] == false)
end

-- every spot the panel can dock at, as screen rectangles { mode, left, top, width, height }
local function Spots(f, host)
	local fs, hs, us = f:GetEffectiveScale(), host:GetEffectiveScale(), UIParent:GetEffectiveScale()
	local hl, hr, ht, hb = host:GetLeft() * hs, host:GetRight() * hs, host:GetTop() * hs, host:GetBottom() * hs
	local gap = 4 * fs
	local w = (f.ccBaseWidth or f:GetWidth()) * fs
	local h = (f.ccSideHeight or f:GetHeight()) * fs
	local right = hr + SideTabs(host) + gap
	local spots = {
		{ "TR", right, ht, w, h }, { "BR", right, hb + h, w, h },
		{ "TL", hl - gap - w, ht, w, h }, { "BL", hl - gap - w, hb + h, w, h },
	}
	if f.ccWide then
		local above = UIParent:GetTop() * us - ht - gap - 8 * fs
		local below = hb - UIParent:GetBottom() * us - gap - 8 * fs
		if above > 100 * fs then table.insert(spots, { "T", hl, ht + gap + math.min(h, above), hr - hl, math.min(h, above) }) end
		if below > 100 * fs then table.insert(spots, { "B", hl, hb - gap, hr - hl, math.min(h, below) }) end
	end
	return spots
end

-- the dock spot nearest to where the panel is now (centre to centre)
local function Nearest(f, host)
	if not (host and host:IsShown() and host:GetLeft() and f:GetLeft()) then return nil end
	local fs = f:GetEffectiveScale()
	local cx, cy = (f:GetLeft() + f:GetRight()) / 2 * fs, (f:GetTop() + f:GetBottom()) / 2 * fs
	local best, bestD
	for _, sp in ipairs(Spots(f, host)) do
		local dx, dy = sp[2] + sp[4] / 2 - cx, sp[3] - sp[5] / 2 - cy
		local d = dx * dx + dy * dy
		if not bestD or d < bestD then best, bestD = sp, d end
	end
	return best
end

-- outline showing where the panel will land while it's dragged
local ghost
local function Ghost()
	if ghost then return ghost end
	ghost = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	ghost:SetFrameStrata("FULLSCREEN_DIALOG")
	ghost:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
	ghost:SetBackdropColor(0.25, 0.65, 1, 0.15)
	ghost:SetBackdropBorderColor(0.4, 0.8, 1, 0.9)
	ghost:EnableMouse(false)
	ghost:Hide()
	return ghost
end

local function ShowGhost(sp)
	local g, us = Ghost(), UIParent:GetEffectiveScale()
	g:ClearAllPoints()
	g:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", sp[2] / us, sp[3] / us)
	g:SetSize(sp[4] / us, sp[5] / us)
	g:Show()
end

local function Dock(f, mode)
	if mode == "free" then SavePos(f) end
	ns.db.settings.dock = ns.db.settings.dock or {}
	ns.db.settings.dock[f.ccDockKey] = mode
	ns.DockPanel(f, f.ccDockHost)
end

-- key: name of this panel's dock setting; posKey: settings field for its free position;
-- default: dock mode when none is saved; onDock(f): when set, the panel can also dock above / below
-- its window and onDock is called after every placement to fit its height (see ns.PanelRoom).
-- f.ccSideHeight, if set, is the panel's height beside the window (for the drag preview).
-- With snapping on (the default, a tick box returned for the panel's header) a dropped panel
-- always docks at the nearest spot, shown by an outline while dragging; off, it stays where dropped.
function ns.MakeDockable(f, key, posKey, default, onDock)
	f.ccDockKey, f.ccPosKey, f.ccDockDefault = key, posKey, default
	f.ccWide, f.ccOnDock = onDock ~= nil, onDock
	f:SetClampedToScreen(true)
	f.ccBaseWidth = f:GetWidth()
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	if not f:GetScript("OnDragStart") then f:SetScript("OnDragStart", f.StartMoving) end
	if not f:GetScript("OnDragStop") then f:SetScript("OnDragStop", f.StopMovingOrSizing) end
	f:HookScript("OnDragStart", function(self)
		if not SnapOn(self) then return end
		Ghost():SetScript("OnUpdate", function(g)
			local sp = Nearest(self, self.ccDockHost)
			if sp then ShowGhost(sp) else g:Hide() end
		end)
	end)
	f:HookScript("OnDragStop", function(self)
		if ghost then ghost:SetScript("OnUpdate", nil) ghost:Hide() end
		if self.SetUserPlaced then self:SetUserPlaced(false) end
		local sp = SnapOn(self) and Nearest(self, self.ccDockHost)
		Dock(self, sp and sp[1] or "free")
	end)
	-- a resize can move a free panel: keep where it ended up
	f:HookScript("OnHide", function(self)
		if ghost then ghost:SetScript("OnUpdate", nil) ghost:Hide() end
		if DockMode(self) == "free" then SavePos(self) end
	end)

	local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	cb:SetSize(20, 20)
	cb:SetChecked(SnapOn(f))
	local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("LEFT", cb, "RIGHT", 0, 1)
	label:SetText("Snap")
	cb:SetHitRectInsets(0, -label:GetStringWidth() - 2, 0, 0)
	cb:SetScript("OnClick", function(self)
		ns.db.settings.snap = ns.db.settings.snap or {}
		-- (not "x and false or nil": that is always nil in Lua, so Snap could never be turned off)
		if self:GetChecked() then ns.db.settings.snap[key] = nil else ns.db.settings.snap[key] = false end
		if not self:GetChecked() then
			SavePos(f)
			ns.db.settings.dock = ns.db.settings.dock or {}
			ns.db.settings.dock[key] = "free"
			ns.DockPanel(f, f.ccDockHost)
			if f.ccDockHost then Restack(f.ccDockHost) end
		end
		-- turning it on docks a loose panel right away
		if self:GetChecked() and DockMode(f) == "free" then
			local sp = Nearest(f, f.ccDockHost)
			if sp then Dock(f, sp[1]) end
		end
	end)
	cb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Snap to the window")
		GameTooltip:AddLine("On: when you let go of this panel it docks to the nearest side, top or bottom of its window (the outline shows where). Off: it stays wherever you drop it.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return cb
end

-- ---------------------------------------------------------------------------
-- Small API shims (Forever runs the modern client with Classic data)
-- ---------------------------------------------------------------------------

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
ns.GetItemInfo = GetItemInfo
ns.GetItemInfoInstant = GetItemInfoInstant

local function NumSlots(bag)
	if C_Container and C_Container.GetContainerNumSlots then
		return C_Container.GetContainerNumSlots(bag) or 0
	end
	return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end

local function SlotItem(bag, slot)
	if C_Container and C_Container.GetContainerItemInfo then
		local info = C_Container.GetContainerItemInfo(bag, slot)
		if info then return info.itemID, info.stackCount or 1 end
		return nil
	end
	local _, count, _, _, _, _, _, _, _, id = GetContainerItemInfo(bag, slot)
	return id, count
end

-- ---------------------------------------------------------------------------
-- Saved data
-- ---------------------------------------------------------------------------

local db, me
ns.charKey = nil

local function Init()
	CowCraftDB = CowCraftDB or {}
	db = CowCraftDB
	ns.db = db
	db.chars = db.chars or {}
	db.account = db.account or { bank = {} }
	db.settings = db.settings or {}
	db.settings.priceSource = db.settings.priceSource or ns.DEFAULT_PRICE
	if db.settings.tooltip == nil then db.settings.tooltip = true end

	local name, realm = UnitFullName("player")
	realm = realm or GetRealmName() or ""
	ns.charKey = name .. "-" .. realm:gsub("%s", "")
	db.chars[ns.charKey] = db.chars[ns.charKey] or {}
	me = db.chars[ns.charKey]
	me.name = name
	me.realm = realm
	me.class = select(2, UnitClass("player"))
	me.faction = UnitFactionGroup("player")
	me.level = UnitLevel("player")
	me.levelSeen = time()
	me.profs = me.profs or {}
	me.bags = me.bags or {}
	me.bank = me.bank or {}
	me.recipes = me.recipes or {}
	ns.me = me
end

local canonical
function ns.CanonicalProf(name, skillLine)
	if skillLine and ns.PROF_BY_SKILLLINE[skillLine] then return ns.PROF_BY_SKILLLINE[skillLine] end
	if not name then return nil end
	-- called thousands of times per plan: a lookup, not a walk through the list
	if not canonical then
		canonical = {}
		for _, p in ipairs(ns.PROF_ORDER) do canonical[p] = p end
	end
	return canonical[ns.PROF_ALIASES[name] or name]
end

-- ---------------------------------------------------------------------------
-- Staying smooth: timings, and holding heavy work back while you're crafting
-- ---------------------------------------------------------------------------

local function Now() return debugprofilestop and debugprofilestop() or GetTime() * 1000 end
local timings, eventCount = {}, {}
-- run fn and remember how long it took (session only, shown by /cc perf)
function ns.Timed(label, fn, ...)
	local t0 = Now()
	local result = fn(...)
	local ms = Now() - t0
	local e = timings[label] or { n = 0, total = 0, max = 0 }
	e.n, e.total, e.max = e.n + 1, e.total + ms, math.max(e.max, ms)
	timings[label] = e
	return result
end
function ns.PerfReport()
	local labels = {}
	for label in pairs(timings) do labels[#labels + 1] = label end
	table.sort(labels, function(a, b) return timings[a].total > timings[b].total end)
	ns.say("time CowCraft used since login or /reload:")
	for _, label in ipairs(labels) do
		local e = timings[label]
		ns.say(("  %s: %d times, average %.1f ms, longest %.1f ms"):format(label, e.n, e.total / e.n, e.max))
	end
	ns.say(("  recipe list updates from the game: %d"):format(eventCount.TRADE_SKILL_LIST_UPDATE or 0))
end

-- Crafting a stack finishes a cast every second or two and each one changes your bags. Replanning
-- everything after each cast is what stuttered, so heavy work waits until you stop (or 10 seconds
-- have passed) and then runs once.
ns.CALM_WAIT = 10
local casting, castAt = false, nil
function ns.CraftingNow()
	if not castAt then return false end
	if casting and GetTime() - castAt > 60 then casting = false end   -- missed the end of a cast
	return casting or GetTime() - castAt < 1.5
end
local waiting = {}
function ns.WhenCalm(key, fn)
	if waiting[key] then waiting[key].fn = fn return end
	if not ns.CraftingNow() then return fn() end
	local job = { fn = fn, by = GetTime() + ns.CALM_WAIT }
	waiting[key] = job
	local function check()
		if ns.CraftingNow() and GetTime() < job.by then return C_Timer.After(0.5, check) end
		waiting[key] = nil
		job.fn()
	end
	C_Timer.After(0.5, check)
end

-- ---------------------------------------------------------------------------
-- Profession levels
-- ---------------------------------------------------------------------------

local function SetProf(name, skill, max)
	if not name or not skill then return end
	local p = me.profs[name] or {}
	p.skill, p.max, p.seen = skill, max, time()
	me.profs[name] = p
end

local function ProfSignature()
	local t = {}
	for name, p in pairs(me.profs) do t[#t + 1] = name .. ":" .. tostring(p.skill) .. "/" .. tostring(p.max) end
	table.sort(t)
	t[#t + 1] = tostring(me.lockpick) .. "/" .. tostring(me.comprehension)
	return table.concat(t, ";")
end

local RecipesOutdated   -- forward (Recipes below)

function ns.ScanProfessions()
	local before = ProfSignature()
	local found = {}
	if GetProfessions and GetProfessionInfo then
		local list = { GetProfessions() }
		for i = 1, 6 do
			local idx = list[i]
			if idx then
				local pname, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(idx)
				if pname == (ns.COMPREHENSION_NAME or "Comprehension") then me.comprehension = rank end
				local canon = ns.CanonicalProf(pname, skillLine)
				if canon then
					SetProf(canon, rank, maxRank)
					found[canon] = true
				end
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		for i = 1, GetNumSkillLines() do
			local sname, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
			local canon = not isHeader and ns.CanonicalProf(sname)
			if not isHeader and rank and sname == (ns.LOCKPICKING_NAME or "Lockpicking") then me.lockpick = rank end
			if not isHeader and rank and sname == (ns.COMPREHENSION_NAME or "Comprehension") then me.comprehension = rank end
			if canon and rank then
				SetProf(canon, rank, maxRank)
				found[canon] = true
			end
		end
	end
	-- Only drop professions when the API clearly answered (avoids wiping data during loading)
	if next(found) then
		for pname in pairs(me.profs) do
			if not found[pname] then me.profs[pname] = nil end
		end
	end
	-- the game sends skill events far more often than skills change
	if ProfSignature() == before then return end
	RecipesOutdated()
	ns.Changed()
end

-- ---------------------------------------------------------------------------
-- Recipes: read the open profession window (C_TradeSkillUI on Forever)
-- ---------------------------------------------------------------------------

local function CurrentTradeSkillName()
	local T = C_TradeSkillUI
	if not T then return nil end
	if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
		or (T.IsNPCCrafting and T.IsNPCCrafting()) then
		return nil
	end
	local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
	if not info then return nil end
	local canon = ns.CanonicalProf(info.professionName) or ns.CanonicalProf(info.parentProfessionName)
	if not canon and info.professionID then
		canon = ns.CanonicalProf(nil, info.professionID)
	end
	return canon, info
end

local function SameRecipes(old, skill, list)
	if not old or old.unavailable or old.at ~= skill then return false end
	local count = 0
	for id, rec in pairs(list) do
		count = count + 1
		local prev = old.list and old.list[id]
		if not prev or prev.unlearned ~= rec.unlearned or prev.out ~= rec.out or prev.made ~= rec.made or prev.diff ~= rec.diff or #(prev.mats or {}) ~= #rec.mats then return false end
		for i, m in ipairs(rec.mats) do
			if prev.mats[i][1] ~= m[1] or prev.mats[i][2] ~= m[2] then return false end
		end
	end
	local before = 0 for _ in pairs(old.list or {}) do before = before + 1 end
	return count == before
end

-- Reading a recipe is slow in the game, and one profession has hundreds. What a recipe takes and
-- makes never changes, so that is read once per session. What can change (learned, colour) is kept
-- until something says it did.
local schematics, toolsRead, infos = {}, {}, {}
function ns.TradeSchematic(id)
	if schematics[id] then return schematics[id] end
	local ok, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, id, false)
	if not ok or not sch then return nil end
	-- no reagents listed: maybe not loaded yet, so ask again next time
	if sch.reagentSlotSchematics and #sch.reagentSlotSchematics > 0 then schematics[id] = sch end
	return sch
end
function ns.TradeInfo(id)
	if not infos[id] then infos[id] = C_TradeSkillUI.GetRecipeInfo(id) end
	return infos[id]
end

-- tools the recipe asks for ("Requires: Arclight Spanner"), so they're never sold
local function ReadTools(id, prof)
	local T = C_TradeSkillUI
	if toolsRead[id] or not T.GetRecipeRequirements then return end
	local ok, reqs = pcall(T.GetRecipeRequirements, id)
	if not ok or type(reqs) ~= "table" then return end
	toolsRead[id] = true
	ns.db.toolNames = ns.db.toolNames or {}
	for _, q in ipairs(reqs) do
		if q.name and q.name ~= "" and not q.name:find("Anvil") and not q.name:find("Forge") then
			ns.db.toolNames[q.name] = ns.CanonicalProf(prof) or prof
		end
	end
end

-- cached: use what the background reader (ReadRecipes) just collected. Otherwise (/cc scan) everything
-- is read again. Returns true / false when the recipes did / didn't change, nil when unreadable.
function ns.ScanRecipes(cached)
	if not cached then schematics, toolsRead, infos = {}, {}, {} end
	local T = C_TradeSkillUI
	if not T or not T.GetAllRecipeIDs then return end
	if T.IsTradeSkillReady and not T.IsTradeSkillReady() then return end
	local prof, info = CurrentTradeSkillName()
	if not prof then return end
	if info and info.skillLevel and info.skillLevel > 0 then
		SetProf(prof, info.skillLevel, info.maxSkillLevel)
	end
	local skill = me.profs[prof] and me.profs[prof].skill or 0
	local out = {}
	local n = 0
	for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
		local ri = ns.TradeInfo(id)
		if ri and ri.name then
			-- unlearned recipes are kept too (flagged) so spare mats can be held for them
			local rec = { name = ri.name, diff = ri.relativeDifficulty, ups = ri.numSkillUps, mats = {}, unlearned = not ri.learned or nil }
			local sch = ns.TradeSchematic(id)
			if sch then
				rec.out = sch.outputItemID
				rec.made = ((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2
				for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
					local r = slot.reagents and slot.reagents[1]
					local basic = (slot.required ~= false)
					if Enum and Enum.CraftingReagentType and slot.reagentType then
						basic = basic and slot.reagentType == Enum.CraftingReagentType.Basic
					end
					if r and r.itemID and basic then
						table.insert(rec.mats, { r.itemID, slot.quantityRequired or 1 })
					end
				end
			end
			ReadTools(id, prof)
			out[id] = rec
			n = n + 1
		end
	end
	if n > 0 then
		local changed = not SameRecipes(me.recipes[prof], skill, out)
		me.recipes[prof] = { at = skill, when = time(), list = out }
		-- Nothing new: don't replan or redraw. Doing that anyway can make the game send another
		-- "recipe list updated", which scanned again, and so on for as long as the window was open.
		if not changed then return false end
		ns.Changed()
		if ns.RouteNeedsChanged then ns.RouteNeedsChanged() end
		return true
	elseif me.recipes[prof] and not me.recipes[prof].unavailable then
		-- A ready window with no readable recipes cannot prove the old snapshot
		-- still works. Keep its material data as reserve until a successful scan.
		me.recipes[prof].unavailable = true
		ns.Changed()
		if ns.RouteNeedsChanged then ns.RouteNeedsChanged() end
		return true
	end
end

-- Reads the open profession a few milliseconds per frame, then calls done().
local READ_MS = 4
local reading
local function ReadRecipes(done)
	local T = C_TradeSkillUI
	local prof = CurrentTradeSkillName()
	local ids = prof and T.GetAllRecipeIDs and T.GetAllRecipeIDs() or {}
	local job, fresh, i = {}, {}, 0
	reading = job
	local function step()
		local t0 = Now()
		while i < #ids do
			i = i + 1
			local id = ids[i]
			fresh[id] = T.GetRecipeInfo(id)
			ns.TradeSchematic(id)
			ReadTools(id, prof)
			if Now() - t0 >= READ_MS then return end
		end
	end
	local function run()
		if reading ~= job then return end   -- window closed, or a newer read started
		ns.Timed("reading recipes (per frame)", step)
		if i < #ids then return C_Timer.After(0, run) end
		reading, infos = nil, fresh
		done()
	end
	run()
end

-- "Recipe list updated" says nothing about what changed, and reading recipes can itself cause more of
-- them. So: one scan at a time, and while scans keep finding nothing new they get rarer (2, 4, 8 ...
-- 30 seconds). A real change (skill-up, new recipe, other profession) scans right away again.
local GAP_MIN, GAP_MAX = 2, 30
local tradeOpen, recipeTimer, readAgain = false, nil, nil
local gap, lastScan = GAP_MIN, nil
local QueueRecipes
local function RunRecipes()
	recipeTimer = nil
	ns.WhenCalm("recipes", function()
		if not tradeOpen then return end
		ReadRecipes(function()
			local changed = ns.Timed("recipe scan", ns.ScanRecipes, true)
			lastScan = GetTime()
			if changed ~= nil then
				gap = changed and GAP_MIN or math.min(gap * 2, GAP_MAX)
				if ns.ScanCooldowns then ns.ScanCooldowns() end
				if changed and ns.QueueCraftPanel then ns.QueueCraftPanel() end
			end
			local again = readAgain
			readAgain = nil
			if again then QueueRecipes(again == "now") end
		end)
	end)
end
QueueRecipes = function(now)
	if now then gap, lastScan = GAP_MIN, nil end
	if reading then
		if now or not readAgain then readAgain = now and "now" or "later" end
		return
	end
	if recipeTimer then
		if not now then return end
		recipeTimer:Cancel()
	end
	recipeTimer = C_Timer.NewTimer(math.max(0.6, lastScan and lastScan + gap - GetTime() or 0), RunRecipes)
end
RecipesOutdated = function()
	infos = {}
	if tradeOpen then QueueRecipes(true) end
end
local function StopRecipes()
	tradeOpen, reading, readAgain = false, nil, nil
	if recipeTimer then recipeTimer:Cancel() recipeTimer = nil end
end

-- ---------------------------------------------------------------------------
-- Bags and bank
-- ---------------------------------------------------------------------------

ns.NumSlots, ns.SlotItem = NumSlots, SlotItem

local function CountBags(bags)
	local t, slots = {}, 0
	for _, bag in ipairs(bags) do
		local numSlots = NumSlots(bag)
		slots = slots + numSlots
		for slot = 1, numSlots do
			local id, count = SlotItem(bag, slot)
			if id then t[id] = (t[id] or 0) + (count or 1) end
		end
	end
	return t, slots
end

local function BagList()
	local list = {}
	local last = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0)
	for b = 0, last do table.insert(list, b) end
	return list
end

local function BankList()
	local list = {}
	local BI = Enum and Enum.BagIndex
	if BI and BI.CharacterBankTab_1 then
		for i = 1, 12 do
			local b = BI["CharacterBankTab_" .. i]
			if b then table.insert(list, b) end
		end
	else
		table.insert(list, BANK_CONTAINER or -1)
		local first = (NUM_BAG_SLOTS or 4) + 1
		for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do table.insert(list, b) end
	end
	if REAGENTBANK_CONTAINER then table.insert(list, REAGENTBANK_CONTAINER) end
	return list
end

local function AccountBankList()
	local list = {}
	local BI = Enum and Enum.BagIndex
	if BI and BI.AccountBankTab_1 then
		for i = 1, 8 do
			local b = BI["AccountBankTab_" .. i]
			if b then table.insert(list, b) end
		end
	end
	return list
end

ns.BagList, ns.BankList = BagList, BankList

local bankOpen = false
ns.IsBankOpen = function() return bankOpen end

local function SameCounts(a, b)
	if not a or not b then return false end
	for id, n in pairs(a) do if b[id] ~= n then return false end end
	for id in pairs(b) do if a[id] == nil then return false end end
	return true
end
ns.SameCounts = SameCounts

-- quiet: only refresh the panels when the bags really changed. Mail's planner rescans the bags each
-- time it runs, and the bank panel's refresh runs that planner, so an unconditional ns.Changed() there
-- made the bank panel refresh itself every half second (1.0.63 stutter)
function ns.ScanBags(quiet)
	local t = CountBags(BagList())
	me.bagsSeen = time()
	if quiet and SameCounts(me.bags, t) then return end
	me.bags = t
	ns.Changed()
end

function ns.ScanBank()
	if not bankOpen then return end
	-- a bank that reads as zero slots isn't really readable (closing): keep the last good scan
	local t, slots = CountBags(BankList())
	if slots == 0 then return end
	-- when each item's bank count last changed (stale-stock check, Clear out)
	me.bankTouched = me.bankTouched or {}
	local now = time()
	for id, n in pairs(t) do
		if not me.bankTouched[id] or (me.bank and me.bank[id] ~= n) then me.bankTouched[id] = now end
	end
	for id in pairs(me.bankTouched) do if not t[id] then me.bankTouched[id] = nil end end
	me.bank = t
	me.bankSeen = time()
	local acct = AccountBankList()
	if #acct > 0 then
		-- API presence alone doesn't prove this client has an accessible account bank.
		-- Preserve the last good snapshot on access denial, API errors or zero slots.
		local ok, counts, slots = pcall(function()
			local access
			if C_Bank and C_Bank.CanUseBank and Enum and Enum.BankType and Enum.BankType.Account then
				access = C_Bank.CanUseBank(Enum.BankType.Account)
				if access ~= true then return nil end
			end
			local counts, slots = CountBags(acct)
			-- Without the access predicate, positive contents are legacy evidence;
			-- an empty result is ambiguous and must not erase saved ownership.
			if access ~= true and not next(counts) then return nil end
			return counts, slots
		end)
		if ok and counts and slots > 0 and bankOpen then
			db.account.bank = counts
			db.account.seen = time()
		end
	end
	ns.Changed()
end

-- ---------------------------------------------------------------------------
-- Ownership helpers
-- ---------------------------------------------------------------------------

function ns.Chars()
	local list = {}
	for key, c in pairs(db.chars) do
		if c.name then table.insert(list, key) end
	end
	table.sort(list, function(a, b)
		if a == ns.charKey then return true end
		if b == ns.charKey then return false end
		return a < b
	end)
	return list
end

-- returns total, { {who, bags, bank}, ... }
function ns.Owned(id)
	local total, where = 0, {}
	for _, key in ipairs(ns.Chars()) do
		local c = db.chars[key]
		local b, k = c.bags[id] or 0, c.bank[id] or 0
		if b + k > 0 then
			total = total + b + k
			table.insert(where, { key = key, name = c.name, bags = b, bank = k })
		end
	end
	local a = db.account.bank and db.account.bank[id] or 0
	if a > 0 then
		total = total + a
		table.insert(where, { name = "Warband bank", bags = 0, bank = a })
	end
	return total, where
end

-- all item ids anyone owns
function ns.AllOwnedIDs()
	local ids = {}
	for _, c in pairs(db.chars) do
		for id in pairs(c.bags or {}) do ids[id] = true end
		for id in pairs(c.bank or {}) do ids[id] = true end
	end
	for id in pairs(db.account.bank or {}) do ids[id] = true end
	return ids
end

-- ---------------------------------------------------------------------------
-- Change notification (throttled)
-- ---------------------------------------------------------------------------

local pending = false
function ns.Changed()
	ns.cache = nil
	if pending then return end
	pending = true
	C_Timer.After(0.5, function()
		pending = false
		ns.WhenCalm("refresh", function()
			if ns.Refresh then ns.Timed("main window", ns.Refresh) end
			if ns.UpdateBankPanel then ns.Timed("bank panel", ns.UpdateBankPanel) end
		end)
	end)
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local CAST_EVENTS = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_STOP = true, UNIT_SPELLCAST_SUCCEEDED = true,
	UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_FAILED = true }

local bagTimer
local function QueueBags()
	if bagTimer then return end
	bagTimer = C_Timer.NewTimer(1, function()
		bagTimer = nil
		ns.Timed("bag scan", ns.ScanBags, true)
		if bankOpen then ns.ScanBank() end
	end)
end

local shownProf
local profTimer
local function QueueProfessions()
	if profTimer then return end
	profTimer = true
	C_Timer.After(0.5, function() profTimer = nil ns.ScanProfessions() end)
end

-- spellcasts of yours: is it a craft?
local function OnCast(event, spellID)
	if event == "UNIT_SPELLCAST_START" then
		if InCombatLockdown() then return end
		local trade = UnitCastingInfo and select(6, UnitCastingInfo("player"))
		if trade or (spellID and schematics[spellID]) then casting, castAt = true, GetTime() end
	elseif casting then
		casting, castAt = false, GetTime()
	end
end

CC:SetScript("OnEvent", function(self, event, arg1, arg2, arg3)
	if CAST_EVENTS[event] then
		if arg1 == "player" then OnCast(event, arg3) end
		return
	end
	eventCount[event] = (eventCount[event] or 0) + 1
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			Init()
			self:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "PLAYER_LOGIN" then
		C_Timer.After(3, function()
			ns.ScanProfessions()
			ns.ScanBags()
		end)
	elseif event == "SKILL_LINES_CHANGED" or event == "TRADE_SKILL_NAME_UPDATE" then
		QueueProfessions()
	elseif event == "PLAYER_LEVEL_UP" then
		me.level = arg1
		me.levelSeen = time()
		ns.Changed()
	elseif event == "BAG_UPDATE_DELAYED" or event == "MAIL_CLOSED" or event == "MAIL_SEND_SUCCESS"
		or event == "AUCTION_HOUSE_CLOSED" or event == "MERCHANT_CLOSED" then
		QueueBags()
	elseif event == "BANKFRAME_OPENED" then
		bankOpen = true
		C_Timer.After(0.3, ns.ScanBank)
	elseif event == "BANKFRAME_CLOSED" then
		-- the bank was rescanned on every change while open; reading it while it closes can come back empty
		bankOpen = false
		ns.Changed()
	elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "PLAYERREAGENTBANKSLOTS_CHANGED" then
		QueueBags()
	elseif event == "TRADE_SKILL_SHOW" or event == "NEW_RECIPE_LEARNED" then
		if event == "TRADE_SKILL_SHOW" then tradeOpen = true end
		RecipesOutdated()
	elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
		local prof = CurrentTradeSkillName()
		if prof ~= shownProf then shownProf = prof RecipesOutdated() else QueueRecipes() end
	elseif event == "TRADE_SKILL_LIST_UPDATE" then
		QueueRecipes()
	elseif event == "TRADE_SKILL_CLOSE" then
		StopRecipes()
	elseif event == "CHAT_MSG_SKILL" then
		QueueProfessions()
	end
end)

CC:RegisterEvent("ADDON_LOADED")
CC:RegisterEvent("PLAYER_LOGIN")
for _, ev in ipairs({ "SKILL_LINES_CHANGED", "TRADE_SKILL_NAME_UPDATE", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED",
	"BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED",
	"TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_CLOSE",
	"NEW_RECIPE_LEARNED", "CHAT_MSG_SKILL",
	"MAIL_CLOSED", "MAIL_SEND_SUCCESS", "AUCTION_HOUSE_CLOSED", "MERCHANT_CLOSED" }) do
	pcall(CC.RegisterEvent, CC, ev)
end
for ev in pairs(CAST_EVENTS) do pcall(CC.RegisterUnitEvent, CC, ev, "player") end

-- ---------------------------------------------------------------------------
-- Resizable panels: a grip in the bottom-right corner scales the whole panel
-- (layout unchanged). Drag to resize, right-click to reset. Saved per panel.
-- onMoved(frame) is called when a panel anchored to UIParent had to be re-anchored.
-- ---------------------------------------------------------------------------

local MIN_SCALE, MAX_SCALE = 0.6, 2

local function SetScaleKeepCorner(f, s, onMoved)
	local p, rel = f:GetPoint()
	local old = f:GetScale()
	local left, top = f:GetLeft(), f:GetTop()
	f:SetScale(s)
	-- frames placed on UIParent would drift when their offsets scale: pin the top-left corner
	if p and (rel == nil or rel == UIParent) and left and top then
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / s, top * old / s)
		if onMoved then onMoved(f) end
	end
end

function ns.MakeScalable(f, key, onMoved)
	ns.db.settings.scale = ns.db.settings.scale or {}
	local saved = ns.db.settings.scale[key]
	if saved then f:SetScale(saved) end
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetFrameLevel(f:GetFrameLevel() + 20)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:RegisterForClicks("RightButtonUp")
	local function Done()
		grip:SetScript("OnUpdate", nil)
		ns.db.settings.scale[key] = math.abs(f:GetScale() - 1) > 0.01 and f:GetScale() or nil
	end
	grip:SetScript("OnMouseDown", function(_, button)
		if button ~= "LeftButton" then return end
		local cx = GetCursorPosition() / UIParent:GetEffectiveScale()
		local s0 = f:GetScale()
		local w0 = f:GetWidth() * s0 * f:GetParent():GetScale() / UIParent:GetScale()
		grip:SetScript("OnUpdate", function()
			local x = GetCursorPosition() / UIParent:GetEffectiveScale()
			local s = s0 * (w0 + x - cx) / w0
			s = math.max(MIN_SCALE, math.min(MAX_SCALE, s))
			if math.abs(s - f:GetScale()) > 0.005 then SetScaleKeepCorner(f, s, onMoved) end
		end)
	end)
	grip:SetScript("OnMouseUp", Done)
	grip:SetScript("OnHide", Done)
	grip:SetScript("OnClick", function()
		SetScaleKeepCorner(f, 1, onMoved)
		Done()
	end)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Resize")
		GameTooltip:AddLine("Drag to make this panel bigger or smaller. Right-click to reset.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return grip
end
