-- Safe, session-only diagnostics. Never retain raw errors: they can contain names,
-- item links, chat text or saved data. Only addon source locations are copied.
local ADDON, ns = ...
local failures, warned = {}, {}

function ns.PlannerErrorText(label)
	return label .. " failed. Action stopped; /reload and retry. If it repeats, copy /cc diagnostics."
end

local ALLOWED = { Core=true, Advice=true, Bank=true, Post=true, Mail=true,
	Disposition=true, Craft=true, Buy=true, UI=true, Planner=true }

-- Only Lua's own runtime messages are kept, rebuilt from code identifiers alone
-- (never item names, character names or other text that came from data).
local function SafeKind(err)
	err = tostring(err)
	local op, scope, name, what = err:match("attempt to (%a+) (%a+) '([%w_]+)' %(a (%a+) value%)")
	if op then return ("attempt to %s %s '%s' (a %s value)"):format(op, scope, name, what) end
	op, what = err:match("attempt to (%a+) a (%a+) value")
	if op then return ("attempt to %s a %s value"):format(op, what) end
	local a, b = err:match("attempt to compare (%a+) with (%a+)")
	if a then return ("attempt to compare %s with %s"):format(a, b) end
	local n, fn = err:match("bad argument #(%d+) to '([%w_.:]+)'")
	if n then return ("bad argument #%s to '%s'"):format(n, fn) end
	for _, k in ipairs({ "stack overflow", "table index is nil", "table index is NaN", "invalid value", "invalid order function for sorting" }) do
		if err:find(k, 1, true) then return k end
	end
end

-- addon source locations of the failing call chain (file:line only)
local function Trace()
	local out, seen = {}, {}
	local stack = debugstack and debugstack(3, 20, 0)
	if type(stack) ~= "string" then return out end
	for file, line in stack:gmatch("CowCraft[/\\]([%w_]+%.lua)[^:]*:(%d+):") do
		local loc = file .. ":" .. line
		if ALLOWED[file:gsub("%.lua$", "")] and not seen[loc] and #out < 6 then seen[loc] = true out[#out + 1] = loc end
	end
	return out
end

function ns.TryPlan(label, fn, ...)
	local args, nargs = { ... }, select("#", ...)
	local chain
	local ok, result, secondary = xpcall(function() return fn(unpack(args, 1, nargs)) end,
		function(err) chain = Trace() return err end)
	if ok and type(result) == "table" then
		failures[label], warned[label] = nil, nil
		return true, result, secondary
	end
	local file, line = tostring(result):match("([%w_]+%.lua):(%d+):")
	local location = "source unavailable"
	if file then
		-- Only a file in this addon's TOC is eligible for diagnostics.
		if ALLOWED[file:gsub("%.lua$", "")] then location = file .. ":" .. line end
	end
	local text = label .. ": " .. location
	if ok then text = text .. " (planner returned no list)"
	else
		local kind = SafeKind(result)
		if kind then text = text .. ": " .. kind end
		if chain and #chain > 0 then text = text .. "\n  via " .. table.concat(chain, " < ") end
	end
	failures[label] = text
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
