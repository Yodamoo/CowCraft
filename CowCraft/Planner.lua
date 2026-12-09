-- Safe, session-only diagnostics. Never retain raw errors: they can contain names,
-- item links, chat text or saved data. Only addon source locations are copied.
local ADDON, ns = ...
local failures, warned = {}, {}

function ns.PlannerErrorText(label)
	return label .. " failed. Action stopped; /reload and retry. If it repeats, copy /cc diagnostics."
end

function ns.TryPlan(label, fn, ...)
	local ok, result, secondary = pcall(fn, ...)
	if ok and type(result) == "table" then
		failures[label], warned[label] = nil, nil
		return true, result, secondary
	end
	local file, line = tostring(result):match("([%w_]+%.lua):(%d+):")
	local location = "source unavailable"
	if file then
		-- Only a file in this addon's TOC is eligible for diagnostics.
		local allowed = { Core=true, Advice=true, Bank=true, Post=true, Mail=true,
			Disposition=true, Craft=true, Buy=true, UI=true, Planner=true }
		if allowed[file:gsub("%.lua$", "")] then location = file .. ":" .. line end
	end
	failures[label] = label .. ": " .. location
	if not warned[label] then ns.say(ns.PlannerErrorText(label)) warned[label] = true end
	return false, ns.PlannerErrorText(label)
end

function ns.PlannerDiagnostics()
	local lines = { "CowCraft " .. (ns.VERSION or "unknown") .. " planner diagnostics" }
	for _, value in pairs(failures) do lines[#lines + 1] = value end
	if #lines == 1 then lines[#lines + 1] = "No current planner failures." end
	table.sort(lines)
	return table.concat(lines, "\n")
end

function ns.ShowPlannerDiagnostics()
	local f = ns.plannerDiagnosticFrame
	if not f then
		f = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
		f:SetSize(540, 200) f:SetPoint("CENTER") f:SetFrameStrata("DIALOG")
		local edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
		edit:SetMultiLine(true) edit:SetAutoFocus(true) edit:SetFontObject(ChatFontNormal)
		edit:SetSize(490, 140) edit:SetPoint("TOPLEFT", 25, -35)
		edit:SetScript("OnEscapePressed", function() f:Hide() end)
		f.edit = edit ns.plannerDiagnosticFrame = f
	end
	f:Show() f.edit:SetText(ns.PlannerDiagnostics()) f.edit:SetFocus() f.edit:HighlightText()
end
