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
local function NeedNow(only)
	local a = ns.Analyze()
	local need = {}
	for id, n in pairs(a.need) do
		for _, u in ipairs(n.uses) do
			-- leave mats for recipes you haven't learned yet in the bank (false = known unlearned; nil = recipes not read yet)
			if u.now and u.key == ns.charKey and (not only or Canon(u.prof) == only) and ns.KnowsRecipe(u.key, u.prof, u.step) ~= false then need[id] = (need[id] or 0) + u.amount end
		end
	end
	return need, a
end


-- mats for the "craft this to sell" tips that this character can craft itself
local function CraftNeed(a, only)
	local need, seen = {}, {}
	for _, s in ipairs(a.surplus) do
		if s.kind == "craft" and s.craft and s.craft.use.key == ns.charKey and (s.craft.crafts or 0) > 0 and (not only or Canon(s.craft.use.prof) == only) then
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
		if only and Canon(prof) ~= only then p = { skill = 300, max = 300 } end
		local capped = p.max and p.max < 300 and p.skill >= p.max
		local live = (not capped) and p.skill < 300 and ns.LiveRecipes(ns.charKey, prof)
		if live and #live > 0 then
			local g = ns.CRAFT_GUIDES[prof]
			local i = g and ns.StepIndex(g.steps, p.skill)
			local stepName = i and g.steps[i].name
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
				if can > 0 and e.rec.name ~= stepName then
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
	for _, g in ipairs(ns.GoldCrafts(ns.charKey)) do
		local ok, crafts = not only or Canon(g.prof) == only, g.cap or 20
		for _, m in ipairs(g.rec.mats) do
			if held[m[1]] then ok = false end
			if not ns.VENDOR_REAGENTS[m[1]] then
				local have = (c.bags[m[1]] or 0) + (c.bank[m[1]] or 0) - (used[m[1]] or 0)
				crafts = math.min(crafts, math.floor(math.max(have, 0) / m[2]))
			end
		end
		if ok and crafts > 0 then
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

-- bags (no reagent bag as a target: it only takes some reagents)
local function TargetBags()
	local list = {}
	for b = 0, (NUM_BAG_SLOTS or 4) do table.insert(list, b) end
	return list
end

function ns.PlanDeposit()
	local need, a = NeedNow()
	local spare = SellSpare(a)
	for id, n in pairs(CraftNeed(a)) do need[id] = (need[id] or 0) + n end
	for id, n in pairs(SkillNeed()) do need[id] = (need[id] or 0) + n end
	for id, n in pairs(GoldNeed(a)) do need[id] = math.max(need[id] or 0, n) end
	local kept, moves = {}, {}
	for _, st in ipairs(Stacks(ns.BagList())) do
		local id = st.id
		if not TOOLS[id] and not spare[id] and ns.IsMaterialItem(id) and a.relevant(id) then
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

ns.NeedNow, ns.CraftNeed, ns.SkillNeed = NeedNow, CraftNeed, SkillNeed

-- Why is each material in your bags staying there? Same rules as Deposit, in words.
-- Returns { {id=, count=, why=, tag=} } for every material in this character's bags.
function ns.BagReasons()
	local a = ns.Analyze()
	local now = NeedNow()
	local skill, skillWhy = SkillNeed()
	local craft, gold = CraftNeed(a), GoldNeed(a)
	local kind = {}
	for _, s in ipairs(a.surplus) do kind[s.id] = s end
	local hold = ns.db.settings.hold or {}
	local deposit = {}
	for _, m in ipairs(ns.PlanDeposit()) do deposit[m.id] = (deposit[m.id] or 0) + m.count end
	local total = {}
	for _, st in ipairs(Stacks(ns.BagList())) do total[st.id] = (total[st.id] or 0) + st.count end
	local out = {}
	for id, n in pairs(total) do
		local why, tag
		if ns.ToolKeep(id) then why, tag = "profession tool, always kept", "keep"
		elseif not ns.IsMaterialItem(id) then why = nil
		elseif hold[id] then why, tag = "on your hold list (/cc unhold or right-click it on the Sell tab)", "hold"
		elseif deposit[id] and deposit[id] >= n then
			local s = kind[id]
			if s and s.kind == "hold" and s.future and s.future.use then
				local u = s.future.use
				local src = ns.HoldSourceText and ns.HoldSourceText(u)
				why = "held for " .. (u.rec and u.rec.name or "a recipe") .. " (" .. (u.name or "your character") .. " hasn't learned it): Deposit keeps it in the bank till then"
					.. (src and (". Get the recipe: " .. src) or "")
			else
				why = "not needed now: Deposit puts it in the bank"
			end
			tag = "bank"
		elseif not a.relevant(id) then why, tag = "not for this character's professions: CowCraft leaves it to you (mail it to the alt that uses it)", "mail"
		elseif now[id] then why, tag = "needed for your current guide step", "now"
		elseif skill[id] then why, tag = "for " .. (skillWhy[id] or "a skill-up recipe") .. ", a skill-up you can make now", "craft"
		elseif craft[id] then why, tag = "craft it into something worth more (Sell tab tip)", "craft"
		elseif gold[id] then why, tag = "for a 'Make gold' craft in the crafting panel", "craft"
		elseif kind[id] and kind[id].kind == "vendor" then why, tag = "spare: sell it to a vendor (the AH pays less)", "vendor"
		elseif kind[id] and (kind[id].kind == "ah" or kind[id].kind == "vendor_or_ah" or kind[id].kind == "noprice") then why, tag = "spare: post it on the AH", "sell"
		else why, tag = "kept (no rule moves it)", "keep" end
		if why then
			if deposit[id] and deposit[id] < n then why = why .. " (" .. deposit[id] .. " extra go to the bank)" end
			table.insert(out, { id = id, count = n, why = why, tag = tag })
		end
	end
	table.sort(out, function(x, y) if x.tag ~= y.tag then return x.tag < y.tag end return ns.ItemName(x.id) < ns.ItemName(y.id) end)
	return out
end

-- spare mats in bags that are worth more at a vendor than on the AH: whole stacks only
function ns.VendorSellList()
	local a = ns.Analyze()
	local spare = {}
	for _, s in ipairs(a.surplus) do if s.kind == "vendor" and a.relevant(s.id) then spare[s.id] = s.count end end
	local hold = ns.db.settings.hold or {}
	local list, used = {}, {}
	for _, st in ipairs(Stacks(ns.BagList())) do
		local id = st.id
		if spare[id] and not hold[id] and not ns.ToolKeep(id) and (used[id] or 0) + st.count <= spare[id] then
			used[id] = (used[id] or 0) + st.count
			table.insert(list, st)
		end
	end
	return list
end

function ns.PlanWithdraw()
	local only = ns.BuyProf and ns.BuyProf()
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
	local got, moves = {}, {}
	for _, st in ipairs(Stacks(ns.BankList())) do
		local id = st.id
		local missing = (need[id] or 0) + (craft[id] or 0) - (inBags[id] or 0) - (got[id] or 0)
		if missing > 0 then
			table.insert(moves, { from = st, id = id, count = st.count, why = (need[id] or 0) > (inBags[id] or 0) + (got[id] or 0) and "level" or "craft" })
			got[id] = (got[id] or 0) + st.count
		elseif spare[id] and not TOOLS[id] then
			-- only whole stacks that fit inside the spare amount, so nothing you need gets pulled for selling
			local taken = got[id] or 0
			if taken + st.count <= spare[id] then
				table.insert(moves, { from = st, id = id, count = st.count, why = "sell" })
				got[id] = taken + st.count
			end
		end
	end
	return moves
end

local function Summary(moves)
	local per, order = {}, {}
	for _, m in ipairs(moves) do
		if not per[m.id] then per[m.id] = 0 table.insert(order, m.id) end
		per[m.id] = per[m.id] + m.count
	end
	local parts = {}
	for i, id in ipairs(order) do
		if i > 12 then table.insert(parts, "and " .. (#order - 12) .. " more") break end
		table.insert(parts, ns.ItemName(id) .. " x" .. per[id])
	end
	return table.concat(parts, ", "), order, per
end

-- run the queue: one stack at a time, re-checking every slot before touching it
local running
local function Run(moves, label)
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
		if not ns.IsBankOpen() or InCombatLockdown() then
			ns.say(label .. " stopped (bank closed or combat). Moved " .. running.done .. " stacks.")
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

function ns.DoDeposit()
	local moves = ns.PlanDeposit()
	if #moves == 0 then ns.say("nothing to deposit: your bags only hold what you need now (or things to sell).") return end
	local text = Summary(moves)
	ns.Confirm(("CowCraft: deposit %d stacks into your bank?\n\n%s\n\n(Mats for your current steps and things to sell stay in your bags.)"):format(#moves, text),
		function() Run(moves, "Deposit") end)
end

function ns.DoWithdraw()
	local moves = ns.PlanWithdraw()
	if #moves == 0 then ns.say("nothing to withdraw: you already carry what you need, and nothing in the bank is marked to sell.") return end
	local lev, sell, craft = {}, {}, {}
	for _, m in ipairs(moves) do table.insert(m.why == "level" and lev or (m.why == "craft" and craft or sell), m) end
	local t1, t2, t3 = Summary(lev), Summary(sell), Summary(craft)
	ns.Confirm(("CowCraft: withdraw %d stacks?\n\n%s%s%s"):format(#moves,
		#lev > 0 and ("For leveling now: " .. t1 .. "\n\n") or "",
		#craft > 0 and ("To craft and sell: " .. t3 .. "\n\n") or "",
		#sell > 0 and ("To sell on the AH: " .. t2) or ""),
		function() Run(moves, "Withdraw") end)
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
	title:SetText("CowCraft bank")
	panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status:SetPoint("TOPRIGHT", -10, -9)
	local d = Button(panel, "Deposit spare mats", 190,
		"Moves materials this character doesn't need for its current steps into the bank. Things marked to sell on the AH stay in your bags. You'll see the list first.",
		ns.DoDeposit)
	d:SetPoint("BOTTOMLEFT", 10, 8)
	local w = Button(panel, "Withdraw needed + AH", 190,
		"Takes out what this character needs for its current steps, the mats for crafts CowCraft suggests selling, and spare mats marked to sell on the AH (never held ones). You'll see the list first.\n\nRight-click to switch between one profession and all of them (same choice as the auction house buy list).",
		ns.DoWithdraw)
	w:SetPoint("BOTTOMRIGHT", -10, 8)
	w:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	w:SetScript("OnClick", function(_, button)
		if button == "RightButton" then ns.CycleBuyProf() if ns.UpdateBankPanel then ns.UpdateBankPanel() end return end
		ns.DoWithdraw()
	end)
	panel.wbtn = w
	-- "why is this still in my bags?"
	local why = CreateFrame("Button", nil, panel)
	why:SetPoint("TOPLEFT", 10, -26)
	why:SetSize(400, 16)
	why.text = why:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	why.text:SetAllPoints()
	why.text:SetJustifyH("LEFT")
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
	panel.why = why
end

local function UpdateStatus()
	if not panel or not panel:IsShown() then return end
	local ok1, dep = pcall(ns.PlanDeposit)
	local ok2, wd = pcall(ns.PlanWithdraw)
	if panel.wbtn then panel.wbtn:SetText(ns.BuyProf and ns.BuyProf() and ("Withdraw: " .. ns.BuyProf()) or "Withdraw needed + AH") end
	panel.status:SetText(("|cffa0a0a0to deposit: %s  to withdraw: %s|r"):format(ok1 and #dep or "?", ok2 and #wd or "?"))
	local ok3, reasons = pcall(ns.BagReasons)
	if ok3 and panel.why then
		local c = {}
		for _, r in ipairs(reasons) do c[r.tag] = (c[r.tag] or 0) + 1 end
		local parts = {}
		local names = { now = "for your step", craft = "to craft", vendor = "to vendor", sell = "to post", mail = "other professions", hold = "held", keep = "kept" }
		for _, t in ipairs({ "now", "craft", "vendor", "sell", "mail", "hold", "keep" }) do
			if c[t] then table.insert(parts, c[t] .. " " .. names[t]) end
		end
		panel.why.text:SetText(#parts > 0 and ("|cff9fd7ffStaying in bags:|r " .. table.concat(parts, ", ") .. " |cffa0a0a0(hover for why)|r") or "|cffa0a0a0Nothing extra stays in your bags.|r")
	end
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
