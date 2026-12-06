-- CowCraft core: saved data, profession/recipe scanning, bag and bank scanning.
-- Everything is stored account-wide in CowCraftDB so every character can see every other one.

local ADDON, ns = ...

local CC = CreateFrame("Frame")
ns.CC = CC

ns.DEFAULT_PRICE = "first(dbmarket, dbminbuyout, dbregionmarketavg)"

local function say(msg) print("|cff66ccffCowCraft:|r " .. msg) end
ns.say = say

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
	me.profs = me.profs or {}
	me.bags = me.bags or {}
	me.bank = me.bank or {}
	me.recipes = me.recipes or {}
	ns.me = me
end

function ns.CanonicalProf(name, skillLine)
	if skillLine and ns.PROF_BY_SKILLLINE[skillLine] then return ns.PROF_BY_SKILLLINE[skillLine] end
	if not name then return nil end
	name = ns.PROF_ALIASES[name] or name
	for _, p in ipairs(ns.PROF_ORDER) do
		if p == name then return p end
	end
	return nil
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

function ns.ScanProfessions()
	local found = {}
	if GetProfessions and GetProfessionInfo then
		local list = { GetProfessions() }
		for i = 1, 6 do
			local idx = list[i]
			if idx then
				local pname, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(idx)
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

function ns.ScanRecipes()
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
		local ri = T.GetRecipeInfo(id)
		if ri and ri.name then
			-- unlearned recipes are kept too (flagged) so spare mats can be held for them
			local rec = { name = ri.name, diff = ri.relativeDifficulty, ups = ri.numSkillUps, mats = {}, unlearned = not ri.learned or nil }
			local ok, sch = pcall(T.GetRecipeSchematic, id, false)
			if ok and sch then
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
			-- tools the recipe asks for ("Requires: Arclight Spanner"), so they're never sold
			if T.GetRecipeRequirements then
				local okR, reqs = pcall(T.GetRecipeRequirements, id)
				if okR and type(reqs) == "table" then
					ns.db.toolNames = ns.db.toolNames or {}
					for _, q in ipairs(reqs) do
						if q.name and q.name ~= "" and not q.name:find("Anvil") and not q.name:find("Forge") then
							ns.db.toolNames[q.name] = ns.CanonicalProf and ns.CanonicalProf(prof) or prof
						end
					end
				end
			end
			out[id] = rec
			n = n + 1
		end
	end
	if n > 0 then
		me.recipes[prof] = { at = skill, when = time(), list = out }
		ns.Changed()
	end
end

-- ---------------------------------------------------------------------------
-- Bags and bank
-- ---------------------------------------------------------------------------

ns.NumSlots, ns.SlotItem = NumSlots, SlotItem

local function CountBags(bags)
	local t, slots = {}, 0
	for _, bag in ipairs(bags) do
		slots = slots + NumSlots(bag)
		for slot = 1, NumSlots(bag) do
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

function ns.ScanBags()
	me.bags = CountBags(BagList())
	me.bagsSeen = time()
	ns.Changed()
end

function ns.ScanBank()
	if not bankOpen then return end
	-- a bank that reads as zero slots isn't really readable (closing): keep the last good scan
	local t, slots = CountBags(BankList())
	if slots == 0 then return end
	me.bank = t
	me.bankSeen = time()
	local acct = AccountBankList()
	if #acct > 0 then
		local t = CountBags(acct)
		if next(t) then
			db.account.bank = t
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
		if ns.Refresh then ns.Refresh() end
		if ns.UpdateBankPanel then ns.UpdateBankPanel() end
	end)
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local bagTimer
local function QueueBags()
	if bagTimer then return end
	bagTimer = C_Timer.NewTimer(1, function()
		bagTimer = nil
		ns.ScanBags()
		if bankOpen then ns.ScanBank() end
	end)
end

local recipeTimer
local function QueueRecipes()
	if recipeTimer then recipeTimer:Cancel() end
	recipeTimer = C_Timer.NewTimer(0.6, function()
		recipeTimer = nil
		ns.ScanRecipes()
	end)
end

CC:SetScript("OnEvent", function(self, event, arg1)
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
		C_Timer.After(0.5, ns.ScanProfessions)
	elseif event == "PLAYER_LEVEL_UP" then
		me.level = arg1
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
	elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
		QueueRecipes()
	elseif event == "CHAT_MSG_SKILL" then
		C_Timer.After(0.3, ns.ScanProfessions)
	end
end)

CC:RegisterEvent("ADDON_LOADED")
CC:RegisterEvent("PLAYER_LOGIN")
for _, ev in ipairs({ "SKILL_LINES_CHANGED", "TRADE_SKILL_NAME_UPDATE", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED",
	"BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED",
	"TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "CHAT_MSG_SKILL",
	"MAIL_CLOSED", "MAIL_SEND_SUCCESS", "AUCTION_HOUSE_CLOSED", "MERCHANT_CLOSED" }) do
	pcall(CC.RegisterEvent, CC, ev)
end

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
