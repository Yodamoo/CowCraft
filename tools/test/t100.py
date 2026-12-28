"""Crafting smoothness: no scan loop while the window is open, no replanning after every cast."""
import runpy
import sys
from pathlib import Path
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
-- a clock and timers that fire in order
local clock, timers = 1000, {}
GetTime = function() return clock end
debugprofilestop = function() return clock * 1000 end
C_Timer.After = function(s, f) timers[#timers+1] = {at=clock+s, f=f} end
C_Timer.NewTimer = function(s, f) local t = {at=clock+s, f=f} timers[#timers+1] = t
  return {Cancel=function() t.dead = true end} end
local function run(sec)
  local stop, guard = clock + sec, 0
  while true do
    local best
    for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < timers[best].at) then best = i end end
    if not best then break end
    guard = guard + 1 assert(guard < 20000, 'timer loop')
    local t = table.remove(timers, best)
    clock = math.max(clock, t.at)
    if not t.dead then t.f() end
  end
  clock = stop
end
local function fire(event, ...)
  for _, f in ipairs(FRAMES) do
    local events = rawget(f, '_events')
    if events and events[event] and f._OnEvent then f._OnEvent(f, event, ...) end
  end
end
-- frames made while loading registered through pcall(frame.RegisterEvent, frame, event); unit events do not
local function cast(event, id) ns.CC._OnEvent(ns.CC, event, 'player', 'guid', id) end

-- Tailoring with 300 recipes; one turns 2 linen cloth into a bolt
local T = C_TradeSkillUI
local calls, skill, learned, open = {}, 23, {}, true
local function hit(k) calls[k] = (calls[k] or 0) + 1 end
local ids = {} for i = 1, 300 do ids[i] = 700000 + i end
learned[700001] = true
T.GetAllRecipeIDs = function() return open and ids or {} end
T.GetBaseProfessionInfo = function() return open and {professionName='Tailoring', skillLevel=skill, maxSkillLevel=75} or nil end
T.GetRecipeInfo = function(id) hit('info') return {name='Recipe '..id, learned=learned[id] or false, relativeDifficulty=1, numAvailable=0} end
-- the game answers some recipe reads with another list update: this is the loop
T.GetRecipeSchematic = function(id) hit('schematic') C_Timer.After(0.01, function() fire('TRADE_SKILL_LIST_UPDATE') end)
  return {outputItemID=2996, quantityMin=1, quantityMax=1, reagentSlotSchematics={{reagents={{itemID=2589}}, quantityRequired=2}}} end
T.GetRecipeRequirements = function(id) hit('tools') C_Timer.After(0.01, function() fire('TRADE_SKILL_LIST_UPDATE') end) return {} end
T.GetRecipeCooldown = function() hit('cooldown') end
local linen = 200
BAGS = {[0]={{2589, linen}}}
C_Item.GetItemCount = function(id) return id == 2589 and linen or 0 end
ns.me.profs = {Tailoring={skill=skill, max=75}}
ns.me.recipes = {}
GetProfessions = function() return 1 end
GetProfessionInfo = function() return 'Tailoring', nil, skill, 75, 0, 0, 197 end

-- a visible crafting panel without drawing it
ProfessionsFrame = CreateFrame('Frame') ProfessionsFrame:Show()
local CF = CreateFrame
CreateFrame = function(kind, ...) local f = CF(kind, ...) if kind == 'ScrollFrame' then f.ScrollBar = CF('Frame') end return f end
ns.MakeDockable = function(f) return f end ns.MakeScalable = function() end ns.DockPanel = function() end ns.AttachTo = function() end
local plans, redraws = 0, 0
local analyze, recount = ns.Analyze, 0
ns.Analyze = function(...) if not ns.cache then plans = plans + 1 end return analyze(...) end
ns.Refresh = function() redraws = redraws + 1 end
local baseRecount = ns.RecountCraftPanel
ns.RecountCraftPanel = function() recount = recount + 1 return baseRecount() end

fire('TRADE_SKILL_SHOW') ns.ToggleCraftPanel(true) fire('BAG_UPDATE_DELAYED') fire('SKILL_LINES_CHANGED')
run(5)
local list = ns.me.recipes.Tailoring and ns.me.recipes.Tailoring.list
assert(list and list[700001] and not list[700001].unlearned and list[700002].unlearned and list[700300], 'every recipe is read')
assert(calls.schematic == 300 and calls.tools == 300, 'fixed recipe data is read once, got '..calls.schematic..'/'..calls.tools)

-- 1. window open, doing nothing, the game keeps sending list updates: nothing is replanned or redrawn
calls, plans, redraws = {}, 0, 0
for i = 1, 60 do fire('TRADE_SKILL_LIST_UPDATE') fire('SKILL_LINES_CHANGED') fire('BAG_UPDATE_DELAYED') run(1) end
assert(not calls.schematic and not calls.tools, 'no recipe is read twice')
assert(redraws == 0, 'an idle window must not redraw the main window, got '..redraws)
assert(plans == 0, 'an idle window must not replan, got '..plans)
assert((calls.info or 0) <= 5 * 300, 'unchanged scans get rarer, got '..(calls.info or 0) / 300)

-- 2. a new recipe is still picked up right away although scans had become rare
learned[700002] = true fire('NEW_RECIPE_LEARNED', 700002) run(1.5)
assert(not ns.me.recipes.Tailoring.list[700002].unlearned, 'learned recipe seen within 1.5 seconds')
-- ... and so is a skill-up
skill = 24 fire('CHAT_MSG_SKILL') run(2)
assert(ns.me.profs.Tailoring.skill == 24 and ns.me.recipes.Tailoring.at == 24, 'skill-up seen')

-- 3. a stack of 40 fast crafts
run(5) plans, redraws, recount = 0, 0, 0
local row
for _, f in ipairs(FRAMES) do local e = rawget(f, 'e') if type(e) == 'table' and e.id == 700001 then row = f end end
assert(row and row.e.can == 100, 'the row shows what the cloth makes')
UnitCastingInfo = function() return 'Bolt', 'Bolt', 1, 0, 0, true end
for i = 1, 40 do
  cast('UNIT_SPELLCAST_START', 700001) run(1)
  linen = linen - 2 BAGS[0][1][2] = linen
  cast('UNIT_SPELLCAST_SUCCEEDED', 700001) fire('BAG_UPDATE_DELAYED') fire('TRADE_SKILL_LIST_UPDATE') run(0.2)
end
assert(plans <= 6, '48 seconds of crafting replans at most every 10 seconds, got '..plans)
assert(redraws <= 6, 'main window likewise, got '..redraws)
assert(recount >= 30, 'counts on the rows keep following, got '..recount)
run(1)
local during = row.e.can
assert(during <= 62, 'the count followed the cloth, got '..during)
run(5)
assert(ns.me.bags[2589] == 120, 'saved bag count is right after crafting')
assert(not ns.CraftingNow())
local now
for _, f in ipairs(FRAMES) do local e = rawget(f, 'e') if type(e) == 'table' and e.id == 700001 then now = e.can end end
assert(now == 60, 'full refresh after the last craft, got '..tostring(now))

-- 4. closing the window while a scan is waiting keeps the good recipe list
fire('NEW_RECIPE_LEARNED') open = false fire('TRADE_SKILL_CLOSE') run(5)
assert(not ns.me.recipes.Tailoring.unavailable and ns.me.recipes.Tailoring.list[700300])
ns.PerfReport()
''')
print('open window stays idle, recipe data read once, crafting does not replan per cast')
