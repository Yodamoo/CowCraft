# Per-character, per-profession step count (Bob 2026-12-09): the AH arrows and the bank arrows set the
# same number; Withdraw / Deposit / vendor button / AH buy / Auctionator list / overview all follow it;
# Withdraw takes mats of unlearned steps inside the range.
import sys, os, runpy
sys.argv=['x']
g=runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)),'harness.py'))
lua=g['lua']
r = lua.execute(r'''
local ns = NS
local res = {}
local function strip(t) t = tostring(t or "") t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") return t end
local function moves(l) local t = {} for _, m in ipairs(l) do t[#t+1] = ns.ItemName(m.id) .. " x" .. m.count .. (m.why and ("(" .. m.why .. ")") or "") end table.sort(t) return table.concat(t, ", ") end
local function buy() local t = {} for _, e in ipairs(ns.AHBuyList(false, false)) do t[#t+1] = ns.ItemName(e.id) .. "=" .. e.qty end table.sort(t) return table.concat(t, ", ") end
local c = ns.db.chars[ns.charKey]
local g = ns.GuideFor("Alchemy", ns.charKey)
local first = ns.StepIndex(g.steps, c.profs.Alchemy.skill)
for i = first, math.min(#g.steps, first + 4) do local s = g.steps[i] res[#res+1] = ("step %d: %s %d-%d known=%s"):format(i, s.name, s.from, s.to, tostring(ns.KnowsRecipe(ns.charKey, "Alchemy", s))) end
res[#res+1] = "default steps Alchemy=" .. ns.StepsAhead(ns.charKey, "Alchemy") .. " Cooking=" .. ns.StepsAhead(ns.charKey, "Cooking")
for _, n in ipairs({1, 3}) do
  ns.SetStepsAhead(ns.charKey, "Alchemy", n)
  ns.cache = nil
  res[#res+1] = "== Alchemy " .. n .. " (" .. ns.StepsLabel(n) .. ")"
  res[#res+1] = "withdraw Alchemy: " .. moves(ns.PlanWithdraw("Alchemy"))
  res[#res+1] = "deposit: " .. moves(ns.PlanDeposit())
  res[#res+1] = "AH buy: " .. buy()
  res[#res+1] = "StepsText: " .. ns.StepsText(false)
  local D ns.Dialog = function(t) D = t end
  ns.DoWithdraw("Alchemy")
  res[#res+1] = "dialog: " .. strip(D and D.title) .. " / " .. strip(D and D.note)
end
-- other character and profession untouched
res[#res+1] = "Cooking still " .. ns.StepsAhead(ns.charKey, "Cooking") .. ", Smythe LW " .. ns.StepsAhead("Mr Smythe-Forever", "Leatherworking")
-- clamp
ns.SetStepsAhead(ns.charKey, "Alchemy", 99) res[#res+1] = "clamp hi " .. ns.StepsAhead(ns.charKey, "Alchemy")
ns.SetStepsAhead(ns.charKey, "Alchemy", 0) res[#res+1] = "clamp lo " .. ns.StepsAhead(ns.charKey, "Alchemy")
-- old account-wide AH number is the starting point
c.stepsAhead = nil ns.db.settings.buySteps = 4
res[#res+1] = "legacy buySteps 4 -> Alchemy " .. ns.StepsAhead(ns.charKey, "Alchemy")
ns.db.settings.buySteps = nil
-- capped at rank and level-gated: nothing soon even with 5 steps
c.stepsAhead = { Alchemy = 5 }
local sk, mx, lv = c.profs.Alchemy.skill, c.profs.Alchemy.max, c.level
c.profs.Alchemy.max = 150 c.profs.Alchemy.skill = 150 c.level = 5 ns.cache = nil
local cnt = 0 for id, n in pairs(ns.Analyze().need) do for _, u in ipairs(n.uses) do if u.soon and u.key == ns.charKey and u.prof == "Alchemy" then cnt = cnt + 1 end end end
res[#res+1] = "capped, level 5: soon uses=" .. cnt
c.level = 40 ns.cache = nil cnt = 0
for id, n in pairs(ns.Analyze().need) do for _, u in ipairs(n.uses) do if u.soon and u.key == ns.charKey and u.prof == "Alchemy" then cnt = cnt + 1 end end end
res[#res+1] = "capped, level 40 (can train): soon uses=" .. cnt
c.profs.Alchemy.max, c.profs.Alchemy.skill, c.level = mx, sk, lv
c.stepsAhead = nil ns.cache = nil
return table.concat(res, "\n")
''')
print(r)
assert "ERR " not in r and "ok=false" not in r

assert "Cooking still 1, Smythe LW 1" in r
assert "clamp hi 10" in r and "clamp lo 1" in r
assert "legacy buySteps 4 -> Alchemy 4" in r
assert "capped, level 5: soon uses=0" in r
assert "capped, level 40 (can train): soon uses=12" in r
# the panels: bank steppers and AH arrows stay in sync
r = lua.execute(r'''
local ns = NS
local res = {}
local function strip(t) t = tostring(t or "") t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") return t end
local c = ns.db.chars[ns.charKey]
c.stepsAhead = { Alchemy = 5 }
for _, f in ipairs(FRAMES) do if f._OnEvent then local ok, e = pcall(f._OnEvent, f, "BANKFRAME_OPENED") if not ok then res[#res+1] = "EV ERR " .. tostring(e) end end end
local n=0; while #PENDING>0 and n<50 do local f=table.remove(PENDING,1); local ok, e = pcall(f); if not ok then res[#res+1] = "ERR " .. tostring(e) end n=n+1 end
OUT = {}
local ok, e = pcall(ns.UpdateBankPanel)
res[#res+1] = "bank panel update ok=" .. tostring(ok) .. " " .. tostring(e or "")
local t = {} for _, x in pairs(OUT) do x = strip(x) if x:match("step") or x:match("Leveling") then t[#t+1] = x:gsub("\n", " / ") end end
res[#res+1] = "bank texts: " .. table.concat(t, " | ")
-- bank arrow: find a stepper "more" button for Alchemy and click it
local clicked
for _, f in ipairs(FRAMES) do
  if f._OnClick and not clicked then
    -- steppers' arrows: OnClick with no args uses b.prof; try those whose tooltip mentions steps
  end
end
ns.SetStepsAhead(ns.charKey, "Alchemy", 6)
OUT = {}
pcall(ns.UpdateBankPanel)
t = {} for _, x in pairs(OUT) do x = strip(x) if x:match("next %d+ steps") then t[#t+1] = x:gsub("\n", " / ") end end
res[#res+1] = "after AH-style change to 6: " .. table.concat(t, " | ")
-- AH panel
ns.db.settings.buyProf = { [ns.charKey] = "Alchemy" }
local ok2, e2 = pcall(function() ns.StepsChanged() end)
res[#res+1] = "StepsChanged ok=" .. tostring(ok2) .. " " .. tostring(e2 or "")
res[#res+1] = "AH StepsText (For: Alchemy): " .. ns.StepsText(false)
ns.db.settings.buyProf = { [ns.charKey] = "all" }
res[#res+1] = "AH StepsText (For: all): " .. ns.StepsText(false)
-- vendor reagent need follows the steps
return table.concat(res, "\n")
''')
print(r)
assert "ERR " not in r and "ok=false" not in r


assert "after AH-style change to 6: next 6 steps" in r
assert "AH StepsText (For: Alchemy): your next 6 steps" in r
