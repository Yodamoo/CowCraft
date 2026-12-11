-- CowCraft shopping: turns the missing mats of a guide step (or the whole route to 300) into an
-- Auctionator shopping list with a quantity and a price cap per item. Buying itself happens in
-- Auctionator's Shopping tab: Blizzard requires your click for every purchase, so no add-on can buy
-- on its own.

local ADDON, ns = ...

local function CapPct() return ns.db.settings.capPct or 150 end

function ns.ShowShopping(key,prof,all)
	if key==ns.charKey and ns.AHOpen and ns.AHOpen() then return ns.StartBuying(all,prof) end
	local ok,list,covered=ns.TryPlan("Shopping preview",ns.ShoppingPlan,key,all,prof)
	if not ok then return end
	local rows={}
	for _,e in ipairs(list) do local id=e.id;rows[#rows+1]={id=id,cells={ns.ItemName(id),tostring(e.qty),e.cap and ns.Money(e.cap) or "unknown cap",e.note or "buy missing quantity"},action={text="Sources",tip="Farms and other acquisition options for the selected character",fn=function() ns.ShowFarm(id,key) end}} end
	for _,e in ipairs(covered or {}) do rows[#rows+1]={id=e.id,cells={ns.ItemName(e.id),"0","covered",e.note or "owned / pending mail"}} end
	ns.Dialog({title="Native shopping: "..(ns.CharMailName(key) or "?").." / "..prof,sub="Selected guide and learned buy-or-make strategy; nothing purchased here.",cols={{"Item",190},{"Buy",45},{"Max each",100},{"Why",250}},rows=rows,
		note=key==ns.charKey and "Open the auction house and use CowCraft Buy missing mats. It rechecks live listings, quantities and caps. No other addon is required." or "Viewing an alt: log in that character to buy/craft its plan. Stock is counted once; learned conversions belong to this selected character.",accept="Close",info=true})
end

-- items still missing (across all your characters) for this step or the whole route
function ns.BuyList(key, prof, all)
	local c = ns.db.chars[key]
	local g = ns.GuideFor(prof, key)
	local pr = c and c.profs[prof]
	if not g or not pr then return {} end
	local first = ns.StepIndex(g.steps, pr.skill)
	if not first then return {} end
	-- all: true = the route to 300, a number = that many steps from the current one, else the steps
	-- picked for this profession (the arrows at the AH and the bank)
	if not all then all = ns.StepsAhead and ns.StepsAhead(key, prof) or 1 end
	local last = all == true and #g.steps or (type(all) == "number" and math.min(#g.steps, first + math.max(all, 1) - 1)) or first
	local total, order = {}, {}
	-- only what CowCraft keeps for leveling (current + next tier, ns.KeepFilter): buying further ahead
	-- would just put it on the sell list
	local keeps = ns.KeepFilter and ns.KeepFilter(prof, g.steps, first, pr.skill) or function() return true end
	for i = first, last do
		local s = g.steps[i]
		local left = ns.CraftsLeft(s, pr.skill)
		for _, m in ipairs(s.mats) do if keeps(s, m[1]) then
			if not total[m[1]] then table.insert(order, m[1]) end
			total[m[1]] = (total[m[1]] or 0) + math.ceil(m[2] * left)
		end end
	end
	local list, covered = {}, {}
	for _, id in ipairs(order) do
		-- AH purchases still in this character's mailbox count as yours: never buy them twice
		local owned = ns.Owned(id)
		local mail = ns.InMailbox and ns.InMailbox(id, key) or 0
		local missing = total[id] - owned - mail
		if missing <= 0 and total[id] > 0 and not ns.VENDOR_REAGENTS[id] then
			table.insert(covered, { id = id, qty = total[id], have = owned, mail = mail })
		end
		if missing > 0 and not ns.VENDOR_REAGENTS[id] then
			local price = ns.Price(id)
			local minBuy
			if TSM_API and TSM_API.GetCustomPriceValue then
				local ok, v = pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", "i:" .. id)
				if ok and type(v) == "number" and v > 0 then minBuy = v end
			end
			local cap = price and math.ceil(price * CapPct() / 100) or nil
			table.insert(list, { id = id, qty = missing, need = total[id], have = owned, mail = mail, price = price, cap = cap, high = (price and minBuy and minBuy > price * 1.25) or false })
		end
	end
	return list, covered
end

-- where you keep an item, short: "bags", "bank", "bags + bank", an alt's name
function ns.WhereText(id)
	local _, where = ns.Owned(id)
	local parts = {}
	for _, w in ipairs(where or {}) do
		if w.key == ns.charKey then
			if w.bags > 0 then table.insert(parts, "bags") end
			if w.bank > 0 then table.insert(parts, "bank") end
		else
			table.insert(parts, w.name or w.key)
		end
	end
	return #parts > 0 and table.concat(parts, " + ") or "?"
end

function ns.SendToAuctionator(key, prof, all)
	local API = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (API and API.CreateShoppingList and API.ConvertToSearchString) then
		ns.say("no Auctionator, no problem: open the auction house and use \"Buy missing mats\" in the CowCraft panel next to it.")
		return
	end
	local list,covered = ns.ShoppingPlan(key, all, prof)
	if #list == 0 then
		ns.say("nothing to buy: you already have the mats for " .. (all == true and "your leveling stock" or ("your " .. ns.StepsLabel(ns.StepsAhead(key, prof)))) .. " (vendor items like vials and thread aren't included).")
		return
	end
	local strings, rows, total, unknown, high = {}, {}, 0, 0, 0
	for _, it in ipairs(list) do
		local name = ns.ItemName(it.id)
		table.insert(strings, API.ConvertToSearchString(ADDON, { searchString = name, isExact = true, quantity = it.qty, maxPrice = it.cap }))
		if it.price then total = total + it.price * it.qty else unknown = unknown + 1 end
		if it.high then high = high + 1 end
		table.insert(rows, { id = it.id, cells = { ns.ItemCell(it.id), "x" .. it.qty, it.cap and ns.Money(it.cap) or "|cffa0a0a0no cap|r", it.high and "|cffff5050pricey now|r" or ((it.mail or 0) > 0 and ("|cffffd100+" .. it.mail .. " in mailbox|r") or "") } })
	end
	local listName = "CowCraft " .. prof
	ns.Dialog({
		icon = "Interface\\Icons\\INV_Misc_Note_01",
		title = "Auctionator shopping list",
		sub = "Makes the list \"" .. listName .. "\" in Auctionator. Nothing is bought yet: you buy each one in its Shopping tab.",
		cols = { { "Item", 210 }, { "Amount", 60, "RIGHT" }, { "Max each", 95, "RIGHT" }, { "", 85, "RIGHT" } },
		rows = rows,
		foot = "About " .. ns.Money(total) .. " in total" .. (unknown > 0 and ("|cffff5050 + " .. unknown .. " without a price|r") or "") .. ".",
		note = "Same buy-or-make strategy as native CowCraft shopping, using the selected character's learned conversions and allocated stock. Collect pending mail before crafting. " .. (high > 0 and (high .. " item(s) cost more than usual right now.") or ""),
		accept = "Make the list",
		onAccept = function()
		local ok, err = pcall(API.CreateShoppingList, ADDON, listName, strings)
		if ok then
			ns.say("shopping list \"" .. listName .. "\" is ready. At the AH open Auctionator > Shopping, pick it and click Search, then buy what you want. Price caps are " .. CapPct() .. "% of the usual price (/cc cap <percent> to change).")
		else
			ns.say("Auctionator refused the list: " .. tostring(err))
		end
	end,
	})
end

-- ---------------------------------------------------------------------------
-- Posting: TSM already posts with undercut and price floors (one click per post, Blizzard's rule),
-- so instead of a second poster CowCraft hands TSM the list of things to sell as an import string.
-- ---------------------------------------------------------------------------

function ns.TSMSellString()
	local ids, partial = {}, {}
	for _, s in ipairs(ns.PostList()) do
		-- An item-only import cannot express a per-copy reservation or quantity.
		-- Include only IDs whose entire recorded account stock is eligible here.
		if s.qty < (ns.Owned(s.id) or 0) then table.insert(partial, ns.ItemName(s.id) .. " (" .. s.qty .. " safe here; reserved copies omitted)")
		else table.insert(ids, "i:" .. s.id) end
	end
	table.sort(ids)
	return table.concat(ids, ","), #ids, partial
end

local exportFrame
function ns.ShowTSMExport()
	local str, n, partial = ns.TSMSellString()
	if n == 0 then ns.say("nothing on the Sell list is ready for the AH right now.") return end
	if not exportFrame then
		local f = CreateFrame("Frame", "CowCraftExport", UIParent, "BackdropTemplate")
		f:SetSize(520, 300)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 16, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
		f:SetBackdropColor(0.04, 0.04, 0.07, 0.97)
		f:EnableMouse(true)
		f:SetMovable(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		ns.MakeScalable(f, "export")
		tinsert(UISpecialFrames, "CowCraftExport")
		f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		f.text:SetPoint("TOPLEFT", 16, -16)
		f.text:SetPoint("TOPRIGHT", -16, -16)
		f.text:SetJustifyH("LEFT")
		local sc = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
		sc:SetPoint("TOPLEFT", 16, -130)
		sc:SetPoint("BOTTOMRIGHT", -36, 44)
		f.edit = CreateFrame("EditBox", nil, sc)
		f.edit:SetMultiLine(true)
		f.edit:SetFontObject(ChatFontNormal)
		f.edit:SetWidth(450)
		f.edit:SetAutoFocus(false)
		f.edit:SetScript("OnEscapePressed", function() f:Hide() end)
		sc:SetScrollChild(f.edit)
		local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		close:SetSize(100, 22)
		close:SetText(CLOSE or "Close")
		close:SetPoint("BOTTOM", 0, 14)
		close:SetScript("OnClick", function() f:Hide() end)
		exportFrame = f
	end
	exportFrame.text:SetText(("|cffffd100%d fully unreserved AH item IDs.|r This import carries no quantities: TSM's operation controls what gets posted. Review its amounts/prices after stock changes. Copy into TSM > Groups > Import and assign your Auctioning operation. Partially reserved IDs are omitted.%s"):format(
		n, #partial > 0 and ("\n|cffa0a0a0Not included (you still need some for leveling): " .. table.concat(partial, ", ") .. ".|r") or ""))
	exportFrame.edit:SetText(str)
	exportFrame:Show()
	exportFrame.edit:SetFocus()
	exportFrame.edit:HighlightText()
end
