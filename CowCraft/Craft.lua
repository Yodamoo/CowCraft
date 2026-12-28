-- CowCraft crafting panel: sits next to the profession window (it doesn't replace it, so TSM and the
-- default window keep working). Shows only the crafts worth doing right now:
--  * Skill up: recipes you know that are orange or yellow, the guide's pick first
--  * Make gold: recipes you know whose result sells for more than the mats cost (TSM/Auctionator prices)
-- Each row has Craft 1 / Craft all buttons (Blizzard allows crafting from a button click).

local ADDON, ns = ...

local T = C_TradeSkillUI
local panel, rows = nil, {}
local ROWS = 18
local DIFF_COLOR = { [0] = "|cffff8040", [1] = "|cffffff00", [2] = "|cff40c040", [3] = "|cff808080" }

local function Parent() return ProfessionsFrame or TradeSkillFrame end
local Fit, LayoutRows   -- forward (panel height, row layout)

local function CurrentProf()
	local info = T and T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
	if not info then return nil end
	return ns.CanonicalProf(info.professionName) or ns.CanonicalProf(nil, info.professionID), info
end

local function MatCost(sch)
	local cost = 0
	for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
		local r = slot.reagents and slot.reagents[1]
		local basic = slot.required ~= false
		if Enum and Enum.CraftingReagentType and slot.reagentType then
			basic = basic and slot.reagentType == Enum.CraftingReagentType.Basic
		end
		if r and r.itemID and basic then
			local p
			if ns.VENDOR_REAGENTS[r.itemID] then p = ns.VendorBuyPrice(r.itemID) or ns.Price(r.itemID)
			else p = ns.Price(r.itemID) or ns.VendorBuyPrice(r.itemID);if p then p=math.max(p,ns.OpportunityValue(r.itemID)) end end
			if not p then return nil end
			cost = cost + p * (slot.quantityRequired or 1)
		end
	end
	return cost
end

-- how many you can make from your bags, and how many counting the bank too
local function ItemCount(id, bank)
	local f = (C_Item and C_Item.GetItemCount) or GetItemCount
	return f and f(id, bank) or 0
end
-- returns: makeable from bags, from bags + bank, and from bags + bank if you bought the vendor
-- reagents (vials, spices, thread...), plus which vendor reagents are short {id, per craft, have}
local function CanMake(sch)
	if not sch or not sch.reagentSlotSchematics then return nil end
	local can, withBank, noVendor, any
	local short = {}
	local bankMat, bankN
	for _, slot in ipairs(sch.reagentSlotSchematics) do
		local r = slot.reagents and slot.reagents[1]
		local basic = slot.required ~= false
		if Enum and Enum.CraftingReagentType and slot.reagentType then
			basic = basic and slot.reagentType == Enum.CraftingReagentType.Basic
		end
		if r and r.itemID and basic then
			local q = math.max(slot.quantityRequired or 1, 1)
			local inBank = ItemCount(r.itemID, true)
			local inBags = ItemCount(r.itemID, false)
			local n, b = math.floor(inBags / q), math.floor(inBank / q)
			if b > n and (not bankMat or n == 0) then bankMat, bankN = r.itemID, inBank - inBags end
			can = can and math.min(can, n) or n
			withBank = withBank and math.min(withBank, b) or b
			if ns.VENDOR_REAGENTS[r.itemID] then
				table.insert(short, { r.itemID, q, inBank })
			else
				noVendor = noVendor and math.min(noVendor, b) or b
			end
			any = true
		end
	end
	if not any then return nil end
	noVendor = noVendor or withBank
	-- vendor reagents that limit you: fewer than the main mats could use
	local lacking = {}
	for _, v in ipairs(short) do
		if math.floor(v[3] / v[2]) < noVendor then table.insert(lacking, v) end
	end
	return can, withBank, noVendor, lacking, bankMat, bankN
end
ns.CanMakeSchematic = CanMake

local function VendorText(lacking, crafts)
	local t = {}
	for _, v in ipairs(lacking or {}) do
		local n = math.max(v[2] * crafts - v[3], 0)
		if n > 0 then table.insert(t, n .. " " .. ns.ItemName(v[1])) end
	end
	return table.concat(t, ", ")
end

local itemsLoading   -- the last Collect met items the game had not loaded yet

-- build the two lists from the open profession window
local function Collect()
	if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsNPCCrafting and T.IsNPCCrafting()) then return nil end
	local prof, info = CurrentProf()
	if not prof or not T.GetAllRecipeIDs then return nil end
	local skill = info and info.skillLevel or 0
	local guideName
	local g = ns.GuideFor(prof)
	if g then
		local i = ns.StepIndex(g.steps, skill)
		if i then guideName = g.steps[i].name end
	end
	local skillList, goldList = {}, {}
	itemsLoading = false
	for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
		local ri = ns.TradeInfo(id)
		local src = ns.RSRC and ns.RSRC[id]
		if ri and ri.learned and (not src or ((not src[4] or src[4] == prof) and (src[2] ~= "T" or skill >= (src[1] or 0)))) then
			local sch = ns.TradeSchematic(id)
			local ok = sch ~= nil
			-- Forever leaves numAvailable at 0, so count from the reagents in your bags ourselves
			local can, withBank, noVendor, lacking, bankMat, bankN = CanMake(sch)
			can = can or ri.numAvailable or 0
			local e = { id = id, name = ri.name, icon = ri.icon, diff = ri.relativeDifficulty, can = can, bank = withBank or can, guide = (ri.name == guideName),
				noVendor = noVendor or 0, lacking = lacking, out = ok and sch and sch.outputItemID, bankMat = bankMat, bankN = bankN }
			if ri.relativeDifficulty and ri.relativeDifficulty <= 1 then
				-- what a skill-up really costs: the mats, minus what the product brings back (AH after the
				-- cut, or the vendor if that pays more). nil when a price is missing.
				local cost = ok and sch and MatCost(sch)
				if cost and e.out then
					local made = ((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2
					local back = math.max(ns.NetSale(e.out, ns.Price(e.out)) or 0, ns.VendorPrice(e.out) or 0)
					e.net = cost - back * made
				elseif cost then
					e.net = cost
				end
				table.insert(skillList, e)
			end
			if ok and sch and sch.outputItemID then
				local itemName, _, _, _, _, _, _, _, _, _, _, _, _, bind = ns.GetItemInfo(sch.outputItemID)
				if not itemName then itemsLoading = true end
				local value = ns.NetSale(sch.outputItemID, ns.Price(sch.outputItemID))  -- after AH cut and deposit risk
				local cost = MatCost(sch)
				if value and cost and bind ~= 1 then
					local made = ((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2
					local profit = value * made - cost
					-- skip products that hardly sell, or that you already have a few days' worth of
					local d = ns.Demand(sch.outputItemID)
					local dead = d and (d.slow or (d.cap and d.cap <= 0))
					if ns.GoodProfit(profit, cost) and not dead then
						local g2 = { id = id, name = ri.name, icon = ri.icon, diff = ri.relativeDifficulty, can = e.can, bank = e.bank, profit = profit,
							noVendor = e.noVendor, lacking = e.lacking, out = e.out, bankMat = e.bankMat, bankN = e.bankN,
							cap = d and d.cap and math.max(math.floor(d.cap / made), 1), meh = d and d.meh,
							value = value, cost = cost, made = made, demand = d,
							risk = ns.PriceRisk(sch.outputItemID, cost / made) }
						-- risky price: make a couple to test the market, not a stack
						if g2.risk then g2.cap = math.min(g2.cap or 2, 2) end
						table.insert(goldList, g2)
					end
				end
			end
		end
	end
	table.sort(skillList, function(a, b)
		if a.guide ~= b.guide then return a.guide end
		if (a.can > 0) ~= (b.can > 0) then return a.can > 0 end
		if a.diff ~= b.diff then return a.diff < b.diff end
		-- same difficulty: the cheapest skill-up first (a profitable one is cheapest); unknown prices last
		if (a.net ~= nil) ~= (b.net ~= nil) then return a.net ~= nil end
		if a.net and a.net ~= b.net then return a.net < b.net end
		return a.name < b.name
	end)
	-- the Sell / AH tab's "craft this to sell" tips for this character and profession always show here, on top,
	-- so both windows agree (the tip is about using up spare mats, so it can rank below pure-profit recipes)
	local tips = {}
	local a = ns.Analyze and ns.Analyze()
	for _, s in ipairs(a and a.surplus or {}) do
		if s.kind == "craft" and s.craft and s.craft.use.key == ns.charKey and s.craft.use.prof == prof then
			local t = tips[s.craft.use.rid]
			local n = s.craft.crafts or 0
			if not t or n > t.n then tips[s.craft.use.rid] = { n = n, perCraft = s.craft.perUnit * s.craft.use.qty, mat = s.id } end
		end
	end
	local byId = {}
	for _, g2 in ipairs(goldList) do byId[g2.id] = g2 end
	for rid, t in pairs(tips) do
		local g2 = byId[rid]
		if not g2 then
			local ri = ns.TradeInfo(rid)
			if ri and ri.learned then
				local sch = ns.TradeSchematic(rid)
				local ok = sch ~= nil
				local can, withBank, noVendor, lacking, bankMat, bankN = CanMake(sch)
				local out = ok and sch and sch.outputItemID
				g2 = { id = rid, name = ri.name, icon = ri.icon, diff = ri.relativeDifficulty, can = can or 0, bank = withBank or can or 0, profit = t.perCraft,
					noVendor = noVendor or 0, lacking = lacking, out = out, bankMat = bankMat, bankN = bankN,
					value = out and ns.NetSale(out, ns.Price(out)), cost = ok and sch and MatCost(sch),
					made = ok and sch and ((sch.quantityMin or 1) + (sch.quantityMax or sch.quantityMin or 1)) / 2, demand = out and ns.Demand(out) }
				table.insert(goldList, g2)
			end
		end
		if g2 then
			g2.tip = true
			g2.tipMat = t.mat
			g2.cap = math.min(g2.cap or t.n, t.n)
		end
	end
	-- only recipes you can actually make (mats in bags or bank); the rest is noise once you've used the mats up
	local live = {}
	for _, g2 in ipairs(goldList) do
		-- also recipes where only a vendor reagent (spices, vials...) is missing: buy it and go
		if (g2.can or 0) > 0 or (g2.bank or 0) > 0 or ((g2.noVendor or 0) > 0 and g2.lacking and #g2.lacking > 0) then table.insert(live, g2) end
	end
	goldList = live
	table.sort(goldList, function(a, b)
		if (a.tip or false) ~= (b.tip or false) then return a.tip end
		if (a.risk ~= nil) ~= (b.risk ~= nil) then return b.risk ~= nil end   -- risky prices last
		return a.profit > b.profit
	end)
	-- at the rank cap nothing gives skill until the next rank is learned
	local cap = info and info.maxSkillLevel
	local capped = cap and cap > 0 and cap < 300 and skill >= cap and cap or nil
	if capped then skillList = {} end
	if #goldList>0 then
		local budget=ns.DispositionBudget()
		local bankExtra={};for id,n in pairs(ns.me.bank or {}) do bankExtra[#bankExtra+1]={id=id,count=n} end
		local bankBudget=ns.DispositionBudget(bankExtra)
		for _,g2 in ipairs(goldList) do
			local sch=ns.TradeSchematic(g2.id)
			local mats={};for _,s in ipairs(sch and sch.reagentSlotSchematics or {}) do
				if s.required~=false and s.reagents and s.reagents[1] then mats[#mats+1]={s.reagents[1].itemID,s.quantityRequired or 1} end
			end
			g2.physical=g2.can;g2.can,g2.limitMat=ns.SafeProfitCount(mats,g2.can,budget)
			g2.bank=ns.SafeProfitCount(mats,g2.bank,bankBudget)
			g2.noVendor=ns.SafeProfitCount(mats,g2.noVendor,bankBudget)
			if g2.can<g2.physical then g2.protection="Reserved for leveling, holds or mail; use the profession window for deliberate manual crafting." end
		end
	end
	return prof, skill, skillList, goldList, guideName, capped
end

local function Craft(id, n, profit)
	if InCombatLockdown() then ns.say("not in combat.") return end
	if not n or n < 1 then return end
	if profit then
		local ok,sch=pcall(T.GetRecipeSchematic,id,false)
		if not ok or not sch then return ns.say("recipe changed: review again.") end
		local mats={};for _,s in ipairs(sch.reagentSlotSchematics or {}) do if s.required~=false and s.reagents and s.reagents[1] then mats[#mats+1]={s.reagents[1].itemID,s.quantityRequired or 1} end end
		local value=sch.outputItemID and ns.NetSale(sch.outputItemID,ns.Price(sch.outputItemID));local cost=MatCost(sch)
		local made=((sch.quantityMin or 1)+(sch.quantityMax or sch.quantityMin or 1))/2
		if not value or not cost or not ns.GoodProfit(value*made-cost,cost) or ns.SafeProfitCount(mats,(CanMake(sch)))<n then return ns.say("profit or protected stock changed: review again. Manual crafting remains in your profession window.") end
	end
	if T.CraftRecipe then
		local ok, err = pcall(T.CraftRecipe, id, n)
		if not ok then ns.say("couldn't start that craft: " .. tostring(err)) end
	elseif DoTradeSkill then
		DoTradeSkill(id, n)
	end
end

local function MakeRow(i)
	local r = CreateFrame("Frame", nil, panel.content)
	r:SetHeight(22)
	r:EnableMouse(true)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(18, 18)
	r.icon:SetPoint("LEFT", 0, 0)
	r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.text:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
	r.text:SetPoint("RIGHT", r, "RIGHT", -96, 0)
	r.text:SetJustifyH("LEFT")
	r.text:SetWordWrap(true)
	r.one = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
	r.one:SetSize(44, 18)
	r.one:SetText("1")
	r.one:SetPoint("RIGHT", r, "RIGHT", -48, 0)
	r.all = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
	r.all:SetSize(44, 18)
	r.all:SetText("All")
	r.all:SetPoint("RIGHT", r, "RIGHT", 0, 0)
	r.header = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.header:SetPoint("LEFT", 0, 0)
	r.header:SetJustifyH("LEFT")
	rows[i] = r
	return r
end

local function SetRow(r, e)
	r.e = e
	r.header:Hide()
	r.icon:Show() r.text:Show() r.one:Show() r.all:Show()
	if e.icon then r.icon:SetTexture(e.icon) else r.icon:SetTexture(nil) end
	local col = DIFF_COLOR[e.diff] or "|cffffffff"
	local inBank = e.can == 0 and (e.bank or 0) > 0
	local needVendor = e.can == 0 and (e.bank or 0) == 0 and (e.noVendor or 0) > 0 and e.lacking and #e.lacking > 0
	local fresh = not e.out or not ns.PriceFresh or ns.PriceFresh(e.out)
	local extra = e.profit and (" |cff40ff40+" .. ns.Money(e.profit) .. "|r" .. (e.meh and " |cffffff00slow|r" or "") .. (e.risk and " |cffff9933risky price|r" or "")
		.. (e.tip and " |cff9fd7ff(uses spare " .. ns.ItemName(e.tipMat) .. ")|r" or "")) or ""
	local allN = e.cap and math.min(e.can, e.cap) or e.can
	local star = e.guide and "|cff9fd7ff* |r" or ""
	local count = inBank and ("|cffffff00(" .. (e.bankMat and ((e.bankN or 0) .. " " .. ns.ItemName(e.bankMat) .. " in bank: makes " .. e.bank) or (e.bank .. " in bank")) .. ")|r")
		or needVendor and ("|cffffff00(needs " .. VendorText(e.lacking, math.min(e.noVendor, e.cap or e.noVendor)) .. " from a vendor)|r")
		or ("|cffa0a0a0(" .. e.can .. ")|r")
	if e.profit and not fresh then extra = extra .. " |cffa0a0a0(old price)|r" end
	r.text:SetText(star .. col .. e.name .. "|r " .. count .. extra .. (e.protection and " |cffff9933reserved mats|r" or ""))
	r:SetScript("OnEnter", function(self) ns.CraftRowTip(self, e, inBank, needVendor, fresh) end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r.one:SetEnabled(e.can > 0)
	r.all:SetEnabled(e.can > 0)
	r.all:SetText(inBank and "Bank" or needVendor and "Vendor" or ((allN and allN > 0 and allN < 100) and tostring(allN) or "All"))
	r.all:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		if needVendor then
			local n = math.min(e.noVendor, e.cap or e.noVendor)
			GameTooltip:SetText("Buy " .. VendorText(e.lacking, n) .. " first")
			GameTooltip:AddLine("You have the other mats for " .. n .. ". At a vendor that sells it, click 'CowCraft: reagents' (or 'Buy vendor reagents' here): it buys just enough.", 1, 1, 1, true)
		elseif inBank then
			GameTooltip:SetText("The mats are in your bank")
			GameTooltip:AddLine("Take them out first (CowCraft's Withdraw button at the bank), then you can make " .. e.bank .. ".", 1, 1, 1, true)
		elseif e.can == 0 and (e.physical or 0) > 0 then
			-- the mats are there, but none of them are spare: say which one and who it's for
			GameTooltip:SetText("Your " .. (e.limitMat and ns.ItemName(e.limitMat) or "mats") .. " is set aside")
			if e.limitMat then
				if (ns.db.settings.hold or {})[e.limitMat] then GameTooltip:AddLine("You put it on hold.", 1, 1, 1, true) end
				local owners = {}
				for who, n in pairs(ns.MaterialAllocation(e.limitMat).owners) do table.insert(owners, who .. ": " .. n) end
				table.sort(owners)
				for _, line in ipairs(owners) do GameTooltip:AddLine(line, 1, 1, 1, true) end
			end
			GameTooltip:AddLine("You have the mats for " .. e.physical .. ", but leveling, a hold or mail needs them first. To make it anyway, use Create in the profession window.", 1, 0.7, 0.3, true)
		elseif e.can == 0 then
			GameTooltip:SetText("Not enough mats in your bags")
		else
			GameTooltip:SetText("Make " .. allN .. (e.cap and e.cap < e.can and " (about 3 days of sales)" or ""))
		end
		if e.profit and not fresh then
			GameTooltip:AddLine("Prices aren't from a recent CowCraft scan: scan at the auction house to be sure it still pays.", 0.7, 0.7, 0.7, true)
		end
		GameTooltip:Show()
	end)
	r.all:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r.all:SetMotionScriptsWhileDisabled(true)
	r.one:SetScript("OnClick", function() Craft(e.id, 1,e.profit~=nil) end)
	r.all:SetScript("OnClick", function() Craft(e.id, allN,e.profit~=nil) end)
end

local function AgeText(sec)
	if sec < 3600 then return math.max(1, math.floor(sec / 60)) .. " min ago" end
	if sec < 48 * 3600 then return math.floor(sec / 3600) .. " h ago" end
	return math.floor(sec / 86400) .. " days ago"
end

local function PriceLine(id)
	local from, age, who = ns.PriceFrom(id)
	if from == "own" then return "your scan, " .. AgeText(age) end
	if from == "shared" then return "from " .. who .. "'s scan, " .. AgeText(age) end
	if from == "auctionator" then return "from Auctionator, " .. AgeText(age) end
	if from == "tsm" then return "from TSM" end
	return "no price yet"
end

-- full details for a crafting-panel row (the row text can be cut short)
function ns.CraftRowTip(self, e, inBank, needVendor, fresh)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(e.name, 1, 0.82, 0)
	if e.protection then GameTooltip:AddLine(e.protection,1,.7,.3,true) end
	local W = 1
	if e.can > 0 then
		GameTooltip:AddLine("You can make " .. e.can .. " with what's in your bags.", W, W, W, true)
	end
	if inBank then
		GameTooltip:AddLine("Mats are in your bank: " .. (e.bankMat and ((e.bankN or 0) .. " " .. ns.ItemName(e.bankMat) .. ", ") or "") .. "enough for " .. e.bank .. ". Withdraw them at the bank first.", 1, 1, 0, true)
	end
	if needVendor then
		local n = math.min(e.noVendor, e.cap or e.noVendor)
		GameTooltip:AddLine("Needs a vendor reagent: buy " .. VendorText(e.lacking, n) .. " (you have the other mats for " .. n .. ").", 1, 1, 0, true)
	end
	if e.tip and e.tipMat then
		GameTooltip:AddLine("Uses up your spare " .. ns.ItemName(e.tipMat) .. " (the Sell tab's craft-to-sell tip).", 0.62, 0.84, 1, true)
	end
	if e.cap and e.can > 0 and e.cap < e.can then
		GameTooltip:AddLine("Make about " .. e.cap .. ": that's roughly 3 days of sales.", W, W, W, true)
	end
	if e.net and not e.profit then
		GameTooltip:AddLine(" ")
		if e.net <= 0 then
			GameTooltip:AddLine("Skill-up that pays: " .. ns.Money(-e.net) .. " profit per craft after selling what it makes.", 0.25, 1, 0.25, true)
		else
			GameTooltip:AddLine("Costs about " .. ns.Money(e.net) .. " per craft after selling what it makes.", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:AddLine("Among recipes of the same colour, the cheapest skill-up is listed first.", 0.6, 0.6, 0.6, true)
	end
	if e.profit then
		GameTooltip:AddLine(" ")
		local each = e.made and e.made ~= 1 and (" (makes ~" .. (math.floor(e.made * 10 + 0.5) / 10) .. ")") or ""
		if e.value then
			GameTooltip:AddDoubleLine("Sells for, after 5% AH cut and deposit risk", ns.Money(math.floor(e.value + 0.5)) .. " each", W, W, W, W, W, W)
		end
		if e.cost then
			GameTooltip:AddDoubleLine("Mats per craft" .. each .. " (vendor reagents at vendor price)", ns.Money(math.floor(e.cost + 0.5)), W, W, W, W, W, W)
		end
		GameTooltip:AddDoubleLine("Profit per craft", ns.Money(math.floor(e.profit + 0.5)), 0.25, 1, 0.25, 0.25, 1, 0.25)
		local safe=math.min(e.can,e.cap or e.can)
		GameTooltip:AddLine("Safe profit crafts here: "..safe.."; physical/manual capacity: "..(e.physical or e.can)..". Estimated modeled total gain: "..ns.Money(e.profit*safe)..". No sale guarantee.",1,1,1,true)
		if e.risk then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Risky price: it may not sell for this", 1, 0.6, 0.2)
			for _, w in ipairs(e.risk) do GameTooltip:AddLine("- " .. w, 1, 0.8, 0.55, true) end
			GameTooltip:AddLine("Make one or two and see if they sell before making more (the button stops at 2).", 0.8, 0.8, 0.8, true)
		end
		if e.demand or e.out then
			GameTooltip:AddLine("Demand: " .. ns.DemandText(e.demand or (e.out and ns.Demand(e.out))) .. (e.meh and " (slow seller)" or ""), 0.8, 0.8, 0.8, true)
		end
		if e.out then
			GameTooltip:AddLine("Price: " .. PriceLine(e.out) .. (fresh and "" or ". Scan at the auction house to be sure it still pays."), 0.7, 0.7, 0.7, true)
		end
	end
	GameTooltip:AddLine("1 = make one. The right button makes them all (or says what to do first).", 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

local function SetHeader(r, text)
	r.e = nil
	r:SetScript("OnEnter", nil)
	r.icon:Hide() r.text:Hide() r.one:Hide() r.all:Hide()
	r.header:SetText(text)
	r.header:Show()
end

-- panel height: the classic fixed size beside the window; docked above / below it, as tall as the
-- rows shown, never more than the room on screen (scrolls when that's too small)
local TOP, FOOT = 30, 54
Fit = function(p)
	if not p.scroll then return end
	local need = p.contentH or (p.nItems or ROWS) * 23
	local h = TOP + ROWS * 23 + FOOT
	if ns.PanelWide and ns.PanelWide(p) then
		h = TOP + need + FOOT
		local room = ns.PanelRoom(p)
		p.ccRoom = room
		if room and h > room then h = math.max(room, TOP + 23 + FOOT) end
	end
	p:SetHeight(h)
	local over = need > h - TOP - FOOT + 1
	p.scroll.ScrollBar:SetShown(over)
	p.scroll:SetPoint("BOTTOMRIGHT", over and -30 or -10, FOOT)
	p.content:SetHeight(math.max(need, 1))
	if not over then p.scroll:SetVerticalScroll(0) end
end

-- stack the rows; a row is as tall as its text needs (long "Make gold" lines wrap instead of
-- being cut off), then fit the panel to them
LayoutRows = function()
	if not panel or not panel.content or panel.laying then return end
	panel.laying = true
	local w = panel.content:GetWidth()
	local y = 0
	for i = 1, ROWS do
		local r = rows[i]
		if r and r:IsShown() then
			local h = 22
			if r.text:IsShown() then
				r.text:SetWidth(math.max(w - 22 - 96, 60))
				h = math.max(22, math.ceil(r.text:GetStringHeight()) + 6)
			end
			r:SetHeight(h)
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -y)
			r:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -y)
			y = y + h + 1
		end
	end
	panel.contentH = y
	Fit(panel)
	panel.laying = nil
end

-- which profession and skill the panel should be showing (cheap: no recipe is read)
local function WindowKey()
	local prof, info = CurrentProf()
	return prof and (prof .. "|" .. (info.skillLevel or 0) .. "|" .. (info.maxSkillLevel or 0)
		.. "|" .. #(T.GetAllRecipeIDs and T.GetAllRecipeIDs() or {})) or ""
end

-- While a stack is being crafted: only recount what the rows on screen can still make. Order, prices
-- and advice follow when you stop. Reserved ("make gold") counts can only go down here, never up.
function ns.RecountCraftPanel()
	if not panel or not panel:IsShown() then return end
	for i = 1, ROWS do
		local r = rows[i]
		local e = r and r:IsShown() and r.e
		local can, bank, noVendor, lacking, bankMat, bankN
		if e then can, bank, noVendor, lacking, bankMat, bankN = CanMake(ns.TradeSchematic(e.id)) end
		if can then
			if e.profit then can, bank, noVendor = math.min(e.can, can), math.min(e.bank or 0, bank), math.min(e.noVendor or 0, noVendor) end
			if can ~= e.can or bank ~= e.bank or noVendor ~= e.noVendor then
				e.can, e.bank, e.noVendor, e.lacking, e.bankMat, e.bankN = can, bank, noVendor, lacking, bankMat, bankN
				SetRow(r, e)
			end
		end
	end
end

local function RefreshCraftPanel()
	if not panel or not panel:IsShown() then return end
	local key = WindowKey()
	if panel.windowKey ~= key then panel.windowKey, panel.itemTries = key, 0 end
	local prof, skill, skillList, goldList, guideName, capped = Collect()
	local items = {}
	if not prof then
		table.insert(items, { header = "Open one of your professions." })
	else
		panel.title:SetText("CowCraft: " .. prof .. " " .. skill)
		if ns.HasProf(prof) then
			ns.db.settings.lastProf = ns.db.settings.lastProf or {}
			ns.db.settings.lastProf[ns.charKey] = prof
		end
		table.insert(items, { header = "Skill up" })
		if capped then
			local need, rank = ns.RankLevel(prof, capped)
			local c = ns.db.chars[ns.charKey]
			local lvl = c and c.level or 0
			table.insert(items, { header = "|cffff5050Capped at " .. capped .. ": no skill-ups until you learn " .. (rank or "the next rank") .. ".|r" })
			if need and lvl < need then
				table.insert(items, { header = "|cffff5050" .. (rank or "It") .. " needs level " .. need .. " (you're " .. lvl .. ").|r" })
			else
				table.insert(items, { header = "|cffa0a0a0Where: see the Guide button above.|r" })
			end
		elseif #skillList == 0 then
			table.insert(items, { header = "|cffa0a0a0No orange or yellow recipes: train new ones (see the guide).|r" })
		end
		-- leave room for the gold list (at least its Sell-tab tips)
		local nTips = 0
		for _, g2 in ipairs(goldList) do if g2.tip then nTips = nTips + 1 end end
		for n = 1, math.min(#skillList, math.max(3, math.min(9, ROWS - 4 - nTips))) do table.insert(items, skillList[n]) end
		table.insert(items, { header = "Make gold" .. (ns.PriceSourceName() and "" or " |cffff5050(no price observations yet: scan at the AH)|r") })
		if #goldList == 0 then
			table.insert(items, { header = "|cffa0a0a0Nothing profitable you have the mats for.|r" })
		end
		for n = 1, math.min(#goldList, ROWS - #items) do table.insert(items, goldList[n]) end
		if guideName then panel.foot:SetText("|cff9fd7ff*|r = the guide's pick right now   (n) = how many you can make") end
	end
	if panel.buy then
		local linked = (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsNPCCrafting and T.IsNPCCrafting())
		panel.buy:SetShown(prof and not linked and ns.HasProf(prof))
	end
	panel.nItems = math.min(#items, ROWS)
	for i = 1, ROWS do
		local r = rows[i] or MakeRow(i)
		local e = items[i]
		if not e then r:Hide()
		else
			r:Show()
			if e.header then SetHeader(r, e.header) else SetRow(r, e) end
		end
	end
	LayoutRows()
	-- items that weren't loaded can't be judged yet (soulbound, name): look again, a few times at most
	if itemsLoading and panel.itemTries < 3 then
		panel.itemTries = panel.itemTries + 1
		C_Timer.After(2, ns.QueueCraftPanel)
	end
end
function ns.RefreshCraftPanel() ns.Timed("crafting panel", RefreshCraftPanel) end

local function Build()
	panel = CreateFrame("Frame", "CowCraftCraftPanel", UIParent, "BackdropTemplate")
	panel:SetSize(380, 30 + ROWS * 23 + 54)
	panel:SetFrameStrata("HIGH")
	panel:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	panel:SetBackdropColor(0.04, 0.04, 0.07, 0.96)
	panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.title:SetPoint("TOPLEFT", 10, -9)
	local guide = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	guide:SetSize(80, 20)
	guide:SetText("Guide")
	guide:SetPoint("TOPRIGHT", -8, -6)
	guide:SetScript("OnClick", function() ns.Toggle("guide", (CurrentProf())) end)
	panel.scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
	panel.scroll:SetPoint("TOPLEFT", 10, -TOP)
	panel.scroll:SetPoint("BOTTOMRIGHT", -10, FOOT)
	panel.content = CreateFrame("Frame", nil, panel.scroll)
	panel.content:SetSize(360, 1)
	panel.scroll:SetScrollChild(panel.content)
	panel.scroll:HookScript("OnSizeChanged", function(_, w)
		if math.abs(panel.content:GetWidth() - w) < 0.5 then return end
		panel.content:SetWidth(w)
		LayoutRows()   -- text wraps differently at the new width
	end)
	panel.ccSideHeight = TOP + ROWS * 23 + FOOT
	ns.MakeDockable(panel, "craft", "craftPanelPos", "TR", Fit):SetPoint("RIGHT", guide, "LEFT", -36, 0)
	panel.foot = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.foot:SetPoint("BOTTOMLEFT", 10, 36)
	panel.buy = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.buy:SetSize(150, 22)
	panel.buy:SetText("Buy vendor reagents")
	panel.buy:SetPoint("BOTTOMLEFT", 8, 8)
	panel.buy:SetScript("OnClick", function() ns.BuyReagents((CurrentProf())) end)
	panel.buy:SetScript("OnEnter", function(self) ns.ReagentTooltip(self, (CurrentProf())) end)
	panel.buy:SetScript("OnLeave", function() GameTooltip:Hide() end)
	ns.MakeScalable(panel, "craft")
	panel:Hide()
end

local function Place()
	local p = Parent()
	ns.AttachTo(panel, p)
	ns.DockPanel(panel, p)
end

function ns.ToggleCraftPanel(show)
	if not panel then Build() end
	if show == nil then show = not panel:IsShown() end
	ns.db.settings.craftPanel = show
	if show then
		Place()
		panel:Show()
		ns.RefreshCraftPanel()
	else
		panel:Hide()
	end
end

-- toggle button on the profession window
local toggle
local function ShowToggle()
	local p = Parent()
	if not p then return end
	if not toggle then
		toggle = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
		toggle:SetSize(110, 22)
		toggle:SetText("CowCraft")
		toggle:SetPoint("TOPRIGHT", p, "TOPRIGHT", -60, -1)
		toggle:SetScript("OnClick", function() ns.ToggleCraftPanel() end)
		toggle:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("CowCraft")
			GameTooltip:AddLine("Show or hide the crafts worth doing now: skill-ups and gold makers, with craft buttons.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
		p:HookScript("OnHide", function() if panel then panel:Hide() end end)
	end
	toggle:SetFrameLevel(p:GetFrameLevel() + 30)
	toggle:Show()
	if ns.db.settings.craftPanel ~= false then ns.ToggleCraftPanel(true) end
end

local pending
local function Queue()
	if pending then return end
	pending = true
	C_Timer.After(0.4, function()
		pending = false
		if not panel or not panel:IsShown() then return end
		if ns.CraftingNow() then ns.Timed("crafting panel recount", ns.RecountCraftPanel) end
		ns.WhenCalm("craft panel", ns.RefreshCraftPanel)
	end)
end
ns.QueueCraftPanel = Queue

-- the recipe list "updated": only redraw for another profession, skill or number of recipes. Changes to
-- the recipes themselves come from Core.lua's scan, which calls ns.QueueCraftPanel.
local checking
local function CheckWindow()
	if checking then return end
	checking = true
	C_Timer.After(0.4, function()
		checking = false
		if panel and panel:IsShown() and WindowKey() ~= panel.windowKey then Queue() end
	end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "BAG_UPDATE_DELAYED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
	if event == "TRADE_SKILL_SHOW" then
		C_Timer.After(0.2, ShowToggle)
	elseif event == "TRADE_SKILL_CLOSE" then
		if panel then panel:Hide() end
	elseif event == "TRADE_SKILL_LIST_UPDATE" then
		CheckWindow()
	else
		Queue()
	end
end)


-- ---------------------------------------------------------------------------
-- Vendor reagents (vials, thread, flux, dyes...): buy what the current guide
-- step and the "craft to sell" tips need, from the vendor that's open.
-- Only for this character's own professions. Always asks first.
-- ---------------------------------------------------------------------------

function ns.HasProf(prof)
	local c = ns.db.chars[ns.charKey]
	return c and c.profs and c.profs[prof] ~= nil
end

local merchantOpen = false

local function Count(id)
	local f = (C_Item and C_Item.GetItemCount) or GetItemCount
	if f then return f(id, true) or 0 end -- bags + this character's bank
	local c = ns.db.chars[ns.charKey]
	return c and ((c.bags[id] or 0) + (c.bank[id] or 0)) or 0
end

-- needed vendor-type mats for this character, optionally one profession: id -> amount
local function MerchantSells()
	local set = {}
	if merchantOpen and GetMerchantNumItems then
		for i = 1, GetMerchantNumItems() do
			local id = GetMerchantItemID and GetMerchantItemID(i)
			if id then set[id] = true end
		end
	end
	return set
end

-- vendor reagents this character needs, optionally one profession: id -> amount.
-- Never more than the other mats this character owns (bags + bank) can actually use.
local function ReagentNeed(prof)
	local focus = prof and {[prof]=true} or (ns.BuyFocus and ns.BuyFocus())
	local function selected(p) return not focus or focus[p] end
	local a = ns.Analyze()
	local sold = MerchantSells()
	local function isVendor(id) return ns.VENDOR_REAGENTS[id] or sold[id] end
	local need, used = {}, {}
	local function avail(id) return math.max(Count(id) - (used[id] or 0), 0) end
	local function add(mats, crafts)
		for _, m in ipairs(mats) do
			if isVendor(m[1]) then need[m[1]] = (need[m[1]] or 0) + m[2] * crafts
			else used[m[1]] = (used[m[1]] or 0) + m[2] * crafts end
		end
	end
	-- leveling: the crafts left in the steps you picked (the step arrows; learned or not yet), capped by
	-- the main mats you have
	local steps = {}
	for id, n in pairs(a.need) do
		for _, u in ipairs(n.uses) do
			if u.soon and not u.via and u.key == ns.charKey and selected(u.prof) then
				for _, m in ipairs(u.step.mats or {}) do
					if m[1] == id and m[2] > 0 then
						local left = math.ceil(u.amount / m[2])
						if not steps[u.step] or left > steps[u.step] then steps[u.step] = left end
					end
				end
			end
		end
	end
	for step, left in pairs(steps) do
		local crafts = left
		for _, m in ipairs(step.mats or {}) do
			if not isVendor(m[1]) then crafts = math.min(crafts, math.floor(avail(m[1]) / m[2])) end
		end
		if crafts > 0 then add(step.mats, crafts) end
	end
	-- craft-to-sell: only as many crafts as your spare mats make (after leveling's share);
	-- several tips for one recipe count once
	local perRecipe = {}
	for _, s in ipairs(a.surplus) do
		if s.kind == "craft" and s.craft and s.craft.use.key == ns.charKey and (s.craft.crafts or 0) > 0
			and selected(s.craft.use.prof) then
			local u = s.craft.use
			local crafts = math.floor(math.min(s.count, avail(s.id)) / u.qty)
			for _, m in ipairs(u.rec.mats or {}) do
				if m[1] ~= s.id and not isVendor(m[1]) then
					crafts = math.min(crafts, math.floor(avail(m[1]) / m[2]))
				end
			end
			local cur = perRecipe[u.rid]
			if crafts > 0 and (not cur or crafts > cur.crafts) then perRecipe[u.rid] = { mats = u.rec.mats or {}, crafts = crafts } end
		end
	end
	local tipNeed = {}
	for _, r in pairs(perRecipe) do
		for _, m in ipairs(r.mats) do
			if isVendor(m[1]) then tipNeed[m[1]] = (tipNeed[m[1]] or 0) + m[2] * r.crafts end
		end
	end
	-- the same recipes the crafting panel and the bank's Withdraw use: known Skill up recipes (orange /
	-- yellow, crafts to cover the points to the cap) and Make gold recipes, as many as this character's
	-- own mats allow. Make gold and craft-to-sell tips overlap: the larger counts.
	if ns.SkillNeed then
		for id, n in pairs((ns.SkillNeed(focus))) do
			if isVendor(id) then need[id] = (need[id] or 0) + n end
		end
	end
	if ns.GoldNeed then
		for id, n in pairs(ns.GoldNeed(a, focus)) do
			if isVendor(id) then tipNeed[id] = math.max(tipNeed[id] or 0, n) end
		end
	end
	for id, n in pairs(tipNeed) do need[id] = (need[id] or 0) + n end
	for id in pairs(need) do if not isVendor(id) then need[id] = nil end end
	return need
end

local function MerchantInfo(i)
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local t = C_MerchantFrame.GetItemInfo(i)
		if t then return t.name, t.price, t.stackCount or 1, t.numAvailable, t.isPurchasable ~= false, t.hasExtendedCost end
	end
	if GetMerchantItemInfo then
		local name, _, price, qty, avail, purch, _, ext = GetMerchantItemInfo(i)
		return name, price, qty or 1, avail, purch ~= false, ext
	end
end

-- plan = { {index, id, lots, per, cost, short} }, total copper, notes
function ns.PlanReagents(prof)
	local need = ReagentNeed(prof)
	local plan, total, notes = {}, 0, {}
	if not merchantOpen or not GetMerchantNumItems then return plan, total, notes end
	for i = 1, GetMerchantNumItems() do
		local id = GetMerchantItemID and GetMerchantItemID(i)
		local want = id and need[id]
		if want then
			local missing = want - Count(id)
			if missing > 0 then
				local name, price, per, avail, ok, ext = MerchantInfo(i)
				if ext then
					table.insert(notes, (name or ns.ItemName(id)) .. " costs something other than gold, skipped")
				elseif ok and price then
					per = math.max(per or 1, 1)
					local lots = math.ceil(missing / per)
					local short
					if avail and avail >= 0 and lots > avail then short = lots - avail lots = avail end
					if lots > 0 then
						table.insert(plan, { index = i, id = id, lots = lots, per = per, cost = lots * price, short = short })
						total = total + lots * price
					end
					if short then table.insert(notes, ns.ItemName(id) .. ": the vendor only has " .. (avail * per) .. " in stock") end
				end
			end
			need[id] = nil
		end
	end
	return plan, total, notes
end

function ns.ReagentTooltip(self, prof)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Buy vendor reagents")
	GameTooltip:AddLine("Buys the vials, thread, flux, dyes etc. that your current guide step and CowCraft's craft-to-sell tips need, minus what you already have in bags and bank. Shows the list and price first.", 1, 1, 1, true)
	if not merchantOpen then
		GameTooltip:AddLine("Talk to a vendor that sells them first.", 1, 0.5, 0.25, true)
	end
	GameTooltip:Show()
end

local buying
function ns.BuyReagents(prof)
	if buying then return end
	if prof and not ns.HasProf(prof) then ns.say("this character doesn't have " .. prof .. ".") return end
	if not merchantOpen then ns.say("open a vendor that sells reagents (a trade goods or profession supplies vendor) first.") return end
	local plan, total, notes = ns.PlanReagents(prof)
	if #plan == 0 then
		ns.say("nothing to buy here: you already have the reagents you need, or this vendor doesn't sell them." .. (#notes > 0 and (" " .. table.concat(notes, "; ")) or ""))
		return
	end
	local rows = {}
	for _, e in ipairs(plan) do table.insert(rows, { id = e.id, cells = { ns.ItemCell(e.id), "x" .. (e.lots * e.per), ns.Money(e.cost) } }) end
	local money = GetMoney and GetMoney() or 0
	local warn = {}
	for _, n in ipairs(notes) do table.insert(warn, n) end
	if total > money then table.insert(warn, "|cffff5050You don't have enough gold for all of it; I'll buy in this order until it runs out.|r") end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Bag_09",
		title = "Buy vendor reagents",
		sub = "Just enough for your leveling steps (" .. ((prof and ns.StepsLabel(ns.StepsAhead(ns.charKey, prof))) or "the steps you picked") .. ") and suggested crafts, minus what you already have.",
		cols = { { "Item", 240 }, { "Amount", 70, "RIGHT" }, { "Cost", 100, "RIGHT" } },
		rows = rows,
		foot = "Total: " .. ns.Money(total) .. "   |cffa0a0a0(you have " .. ns.Money(money) .. ")|r",
		note = #warn > 0 and table.concat(warn, "\n") or nil,
		accept = "Buy",
		onAccept = function()
		local queue = {}
		for _, e in ipairs(plan) do
			local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(e.index)) or 1
			if e.per > 1 then
				for _ = 1, e.lots do table.insert(queue, { e = e, n = 1 }) end
			else
				local left = e.lots
				while left > 0 do
					local n = math.min(left, math.max(maxStack, 1))
					table.insert(queue, { e = e, n = n })
					left = left - n
				end
			end
		end
		buying = { i = 0, spent = 0, purchased={}, counts={} }
		for _,e in ipairs(plan) do buying.counts[e.id]=Count(e.id) end
		local function step()
			buying.i = buying.i + 1
			local q = queue[buying.i]
			if not q or not merchantOpen then
				local done = buying.i - 1
				buying = nil
				ns.say(q and ("vendor closed, stopped after " .. done .. " purchases.") or "bought your vendor reagents.")
				return
			end
			-- the vendor list can change; make sure this slot still sells the same item
			if GetMerchantItemID(q.e.index) ~= q.e.id then buying = nil ns.say("the vendor's list changed, stopped.") return end
			local _, price,per,_,purch,extended = MerchantInfo(q.e.index)
			if not purch or extended or per~=q.e.per or not price or price~=q.e.cost/q.e.lots then buying=nil ns.say("vendor price or purchase unit changed: review again.") return end
			local allowed=0
			for _,e in ipairs(ns.PlanReagents(prof)) do if e.id==q.e.id and e.index==q.e.index then allowed=e.lots break end end
			local notSeen=math.max(0,(buying.purchased[q.e.id] or 0)-math.max(0,Count(q.e.id)-(buying.counts[q.e.id] or 0)))
			allowed=math.max(0,allowed-math.ceil(notSeen/q.e.per))
			q.n=math.min(q.n,allowed)
			if q.n<=0 then buying=nil ns.say("vendor reagent needs changed: stopped; review again.") return end
			if price and GetMoney and GetMoney() < price * (q.e.per > 1 and 1 or q.n) then buying = nil ns.say("out of gold, stopped.") return end
			if q.e.per > 1 then BuyMerchantItem(q.e.index) else BuyMerchantItem(q.e.index, q.n) end
			buying.purchased[q.e.id]=(buying.purchased[q.e.id] or 0)+q.n*q.e.per
			C_Timer.After(0.3, step)
		end
		step()
	end,
	})
end

-- a matching button on the vendor window itself
local mbtn
local function MerchantButton()
	if not MerchantFrame then return end
	if not mbtn then
		mbtn = CreateFrame("Button", nil, MerchantFrame, "UIPanelButtonTemplate")
		mbtn:SetSize(130, 22)
		mbtn:SetText("CowCraft: reagents")
		mbtn:SetPoint("TOPRIGHT", MerchantFrame, "TOPRIGHT", -30, -28)
		mbtn:SetFrameLevel(MerchantFrame:GetFrameLevel() + 30)
		mbtn:SetScript("OnClick", function() ns.BuyReagents(ns.BuyProf()) end)
		mbtn:SetScript("OnEnter", function(self) ns.ReagentTooltip(self, ns.BuyProf()) end)
		mbtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	-- only when this vendor sells something your own professions need
	local plan = ns.PlanReagents(ns.BuyProf())
	mbtn:SetText(ns.BuyProf() and ("CowCraft: " .. ns.BuyProf():sub(1, 9)) or "CowCraft: reagents")
	mbtn:SetShown(#plan > 0)
	ns.VendorSellButton()
end

-- sell spare mats that pay more at a vendor than on the AH (list and confirm first)
local sbtn, selling
function ns.VendorSellButton()
	if not MerchantFrame or not ns.VendorSellList then return end
	if not sbtn then
		sbtn = CreateFrame("Button", nil, MerchantFrame, "UIPanelButtonTemplate")
		sbtn:SetSize(130, 22)
		sbtn:SetText("CowCraft: sell spare")
		sbtn:SetPoint("TOPRIGHT", MerchantFrame, "TOPRIGHT", -164, -28)
		sbtn:SetFrameLevel(MerchantFrame:GetFrameLevel() + 30)
		sbtn:SetScript("OnClick", function() ns.SellSpareToVendor() end)
		sbtn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Sell spare mats to this vendor")
			GameTooltip:AddLine("Spare materials that pay more here than on the auction house. Never tools, held items, or anything your steps or crafts need. Shows the list first.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		sbtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	local ok, list = ns.TryPlan("Vendor list", ns.VendorSellList)
	sbtn:SetShown(not ok or #list > 0)
	sbtn:SetEnabled(ok)
end

function ns.SellSpareToVendor()
	if selling then return end
	local ok, list = ns.TryPlan("Vendor list", ns.VendorSellList)
	if not ok then return end
	if #list == 0 then ns.say("nothing spare to sell to a vendor.") return end
	local per, order, total = {}, {}, 0
	for _, st in ipairs(list) do
		if not per[st.id] then per[st.id] = 0 table.insert(order, st.id) end
		per[st.id] = per[st.id] + st.count
		total = total + (ns.VendorPrice(st.id) or 0) * st.count
	end
	local rows = {}
	for _, id in ipairs(order) do
		local v = ns.VendorPrice(id)
		table.insert(rows, { id = id, cells = { ns.ItemCell(id), "x" .. per[id], v and ns.Money(v * per[id]) or "|cffa0a0a0?|r" } })
	end
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Coin_01",
		title = "Sell spare mats to this vendor",
		sub = "These pay more here than on the auction house.",
		cols = { { "Item", 240 }, { "Amount", 70, "RIGHT" }, { "You get", 100, "RIGHT" } },
		rows = rows,
		foot = "About " .. ns.Money(total) .. " in total.",
		note = "Never tools, held items, or anything your steps or crafts need. You can buy back from the vendor if you change your mind.",
		accept = "Sell",
		onAccept = function()
		selling = { i = 0 }
		local function step()
			selling.i = selling.i + 1
			local st = list[selling.i]
			if not st or not merchantOpen or InCombatLockdown() then
				selling = nil
				ns.say(st and "vendor closed, stopped selling." or "sold your spare mats.")
				ns.ScanBags()
				return
			end
			local id, count = ns.SlotItem(st.bag, st.slot)
			ns.cache=nil
			local ok, current=ns.TryPlan("Vendor list",ns.VendorSellList)
			if not ok then selling=nil return end
			local allowed=false
			for _,e in ipairs(current) do if e.id==st.id and e.bag==st.bag and e.slot==st.slot and e.count==count then allowed=true break end end
			if allowed and id == st.id and count == st.count then C_Container.UseContainerItem(st.bag, st.slot) end
			C_Timer.After(0.25, step)
		end
		step()
	end,
	})
end

local mev = CreateFrame("Frame")
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE" }) do pcall(mev.RegisterEvent, mev, e) end
mev:SetScript("OnEvent", function(_, event)
	if event == "MERCHANT_CLOSED" then
		merchantOpen = false
		if mbtn then mbtn:Hide() end
	else
		merchantOpen = true
		if event == "MERCHANT_SHOW" then C_Timer.After(0.3, ns.LearnVendorPrices) end
		if not buying then C_Timer.After(0.2, MerchantButton) end
	end
end)

-- remember what vendors charge for reagents (copper per item), so craft profit uses the real price
function ns.LearnVendorPrices()
	if not GetMerchantNumItems then return end
	-- remember which recipes this vendor sells in limited stock (numAvailable >= 0; -1 = unlimited)
	ns.db.limited = ns.db.limited or {}
	for i = 1, GetMerchantNumItems() do
		local id = GetMerchantItemID and GetMerchantItemID(i)
		local classID = id and select(6, ns.GetItemInfoInstant(id))
		if classID == 9 then -- Recipe
			local avail
			if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
				local info = C_MerchantFrame.GetItemInfo(i)
				avail = info and info.numAvailable
			elseif GetMerchantItemInfo then
				avail = select(5, GetMerchantItemInfo(i))
			end
			if avail then ns.db.limited[id] = avail >= 0 end
		end
	end
	ns.db.vendorBuy = ns.db.vendorBuy or {}
	for i = 1, GetMerchantNumItems() do
		local id = GetMerchantItemID and GetMerchantItemID(i)
		local price, qty
		if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
			local info = C_MerchantFrame.GetItemInfo(i)
			if info then price, qty = info.price, info.stackCount end
		elseif GetMerchantItemInfo then
			local _, _, pr, q = GetMerchantItemInfo(i)
			price, qty = pr, q
		end
		if id and price and price > 0 and ns.VENDOR_REAGENTS[id] then
			ns.db.vendorBuy[id] = math.floor(price / math.max(qty or 1, 1) + 0.5)
		end
	end
end
