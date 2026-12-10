-- CowCraft's confirm window: title, item rows with icons and quality colours, aligned columns,
-- coin icons, a footer and OK / Cancel. Used for every "are you sure?" in the addon (ns.Dialog).

local ADDON, ns = ...

local dlg
local ROW_H, MAX_ROWS = 20, 12

function ns.QualityColor(id)
	local q = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
	local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	return c and c.hex or "|cffffffff"
end

-- an item's name in its quality colour, for dialog rows
function ns.ItemCell(id) return ns.QualityColor(id) .. ns.ItemName(id) .. "|r" end

function ns.ItemIcon(id)
	return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function BuildDialog()
	dlg = CreateFrame("Frame", "CowCraftDialog", UIParent, "BackdropTemplate")
	dlg:SetSize(480, 200)
	dlg:SetPoint("CENTER", 0, 80)
	dlg:SetFrameStrata("DIALOG")
	dlg:SetToplevel(true)
	dlg:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
		tile = true, tileSize = 16, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
	dlg:SetBackdropColor(0.04, 0.04, 0.07, 0.97)
	dlg:EnableMouse(true)
	dlg:SetMovable(true)
	dlg:RegisterForDrag("LeftButton")
	dlg:SetScript("OnDragStart", dlg.StartMoving)
	dlg:SetScript("OnDragStop", dlg.StopMovingOrSizing)
	dlg:SetClampedToScreen(true)
	tinsert(UISpecialFrames, "CowCraftDialog")
	dlg.icon = dlg:CreateTexture(nil, "ARTWORK")
	dlg.icon:SetSize(32, 32)
	dlg.icon:SetPoint("TOPLEFT", 18, -16)
	dlg.title = dlg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	dlg.title:SetPoint("TOPLEFT", dlg.icon, "TOPRIGHT", 10, -1)
	dlg.sub = dlg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	dlg.sub:SetPoint("TOPLEFT", dlg.title, "BOTTOMLEFT", 0, -3)
	dlg.sub:SetPoint("RIGHT", -18, 0)
	dlg.sub:SetJustifyH("LEFT")
	dlg.head = {}
	dlg.line = dlg:CreateTexture(nil, "ARTWORK")
	dlg.line:SetColorTexture(0.8, 0.65, 0.2, 0.5)
	dlg.line:SetHeight(1)
	dlg.scroll = CreateFrame("ScrollFrame", nil, dlg, "UIPanelScrollFrameTemplate")
	dlg.content = CreateFrame("Frame", nil, dlg.scroll)
	dlg.content:SetSize(420, 1)
	dlg.scroll:SetScrollChild(dlg.content)
	dlg.rows = {}
	dlg.foot = dlg:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dlg.foot:SetJustifyH("LEFT")
	dlg.note = dlg:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	dlg.note:SetJustifyH("LEFT")
	dlg.ok = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
	dlg.ok:SetSize(150, 24)
	dlg.ok:SetPoint("BOTTOMRIGHT", dlg, "BOTTOM", -4, 16)
	dlg.no = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
	dlg.no:SetSize(150, 24)
	dlg.no:SetPoint("BOTTOMLEFT", dlg, "BOTTOM", 4, 16)
	dlg.no:SetText(CANCEL or "Cancel")
	dlg.no:SetScript("OnClick", function() dlg:Hide() end)
end

-- t = { icon, title, sub, cols = { {label, width, "LEFT"/"RIGHT"} }, rows = { {id=, cells={...}} },
--       foot, note, accept, onAccept, info, rowAction = { text, tip, fn(row) } }. info = just one OK
--       button (nothing to confirm). A row with id gets that item's icon in the first column and its
--       tooltip on hover. rowAction adds a small button at the end of each row (fn gets the row's
--       table; a row with noAction = true gets none). Many rows scroll.
function ns.Dialog(t)
	if not dlg then BuildDialog() end
	dlg.icon:SetTexture(t.icon)
	dlg.title:SetText(t.title)
	dlg.sub:SetText(t.sub or "")
	local W = 0
	for _, c in ipairs(t.cols) do W = W + c[2] end
	local hasAct = t.rowAction
	for _, r in ipairs(t.rows or {}) do if r.action then hasAct = true break end end
	local AW = hasAct and 26 or 0
	if hasAct then
		AW=math.max(AW,t.rowAction and #(t.rowAction.text or "x")*7+14 or 0)
		for _,r in ipairs(t.rows or {}) do if r.action then AW=math.max(AW,#(r.action.text or "x")*7+14) end end
	end
	W = W + AW
	local width = W + 60
	dlg:SetWidth(width)
	local top = -16 - 32 - math.max(0, dlg.sub:GetStringHeight() - 10) - 14
	-- column headers
	for _, h in ipairs(dlg.head) do h:Hide() end
	local x = 22
	for i, c in ipairs(t.cols) do
		local h = dlg.head[i] or dlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		dlg.head[i] = h
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", x, top)
		h:SetWidth(c[2] - 6)
		h:SetJustifyH(c[3] or "LEFT")
		h:SetText(c[1])
		h:Show()
		x = x + c[2]
	end
	dlg.line:ClearAllPoints()
	dlg.line:SetPoint("TOPLEFT", 20, top - 16)
	dlg.line:SetPoint("TOPRIGHT", -20, top - 16)
	-- rows
	local n = #t.rows
	local shown = math.min(n, MAX_ROWS)
	dlg.scroll:ClearAllPoints()
	dlg.scroll:SetPoint("TOPLEFT", 20, top - 20)
	dlg.scroll:SetSize(W + 4, shown * ROW_H)
	dlg.scroll.ScrollBar:SetShown(n > MAX_ROWS)
	dlg.scroll:SetVerticalScroll(0)
	dlg.content:SetSize(W, math.max(1, n * ROW_H))
	for i, r in ipairs(t.rows) do
		local row = dlg.rows[i]
		if not row then
			row = CreateFrame("Frame", nil, dlg.content)
			row:SetHeight(ROW_H)
			row.bg = row:CreateTexture(nil, "BACKGROUND")
			row.bg:SetAllPoints()
			row.icon = row:CreateTexture(nil, "ARTWORK")
			row.icon:SetSize(16, 16)
			row.icon:SetPoint("LEFT", 2, 0)
			row.cells = {}
			row:EnableMouse(true)
			row:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if self.id then GameTooltip:SetItemByID(self.id) else GameTooltip:SetText("Details") end
				if self.tip then GameTooltip:AddLine(self.tip,1,.82,.5,true) end
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", function() GameTooltip:Hide() end)
			dlg.rows[i] = row
		end
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
		row:SetWidth(W)
		row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
		row.id, row.tip = r.id, r.tip or table.concat(r.cells or {},"\n")
		row.icon:SetTexture(r.id and ns.ItemIcon(r.id) or nil)
		local cx = 0
		for j, c in ipairs(t.cols) do
			local fs = row.cells[j] or row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			row.cells[j] = fs
			fs:ClearAllPoints()
			local pad = (j == 1) and 22 or 0
			fs:SetPoint("LEFT", cx + pad, 0)
			fs:SetWidth(c[2] - 6 - pad)
			fs:SetJustifyH(c[3] or "LEFT")
			fs:SetWordWrap(false)
			fs:SetText(r.cells[j] or "")
			fs:Show()
			cx = cx + c[2]
		end
		for j = #t.cols + 1, #row.cells do row.cells[j]:Hide() end
		local act = r.action or (not r.noAction and t.rowAction)
		if act then
			if not row.act then
				row.act = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
				row.act:SetSize(22, ROW_H - 2)
				row.act:SetPoint("RIGHT", 0, 0)
				row.act:SetScript("OnLeave", function() GameTooltip:Hide() end)
			end
			row.act:SetText(act.text or "x")
			row.act:SetWidth(AW-4)
			row.act:SetScript("OnClick", function() act.fn(r) end)
			row.act:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(act.tip or "", 1, 1, 1, 1, true)
				GameTooltip:Show()
			end)
			row.act:Show()
		elseif row.act then
			row.act:Hide()
		end
		row:Show()
	end
	for i = n + 1, #dlg.rows do dlg.rows[i]:Hide() end
	-- footer
	local y = top - 20 - shown * ROW_H - 10
	dlg.foot:ClearAllPoints()
	dlg.foot:SetPoint("TOPLEFT", 22, y)
	dlg.foot:SetWidth(width - 44)
	dlg.foot:SetText(t.foot or "")
	y = y - dlg.foot:GetStringHeight() - 6
	dlg.note:ClearAllPoints()
	dlg.note:SetPoint("TOPLEFT", 22, y)
	dlg.note:SetWidth(width - 44)
	dlg.note:SetText(t.note or "")
	y = y - dlg.note:GetStringHeight() - 16
	dlg:SetHeight(-y + 24 + 16)
	dlg.ok:SetText(t.accept or (OKAY or "OK"))
	dlg.ok:ClearAllPoints()
	if t.info then
		dlg.no:Hide()
		dlg.ok:SetPoint("BOTTOM", dlg, "BOTTOM", 0, 16)
	else
		dlg.no:Show()
		dlg.ok:SetPoint("BOTTOMRIGHT", dlg, "BOTTOM", -4, 16)
	end
	dlg.ok:SetScript("OnClick", function() dlg:Hide() if t.onAccept then t.onAccept() end end)
	dlg:Show()
	dlg:Raise()
end


function ns.HideDialog() if dlg then dlg:Hide() end end
