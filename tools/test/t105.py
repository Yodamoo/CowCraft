"""A maxed profession's Guide tab: gold crafts, recipes to get and where, guide picks, gathering."""
import sys, runpy, subprocess
from pathlib import Path
root = Path(__file__).resolve().parents[2]
subprocess.run([sys.executable, '-B', str(root / 'tools/gen/endgame.py'), '--check'], check=True)
sys.argv = ['t105']; sys.dont_write_bytecode = True
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
GetBuildInfo = function() return '','','',16001 end
local price, rate, sold = {}, {}, {}
TSM_API.GetCustomPriceValue = function(s, i)
 local id = tonumber(i:match('%d+'))
 if s:find('RegionSaleRate') then return rate[id] and rate[id]*1000 elseif s:find('RegionSoldPerDay') then return sold[id] and sold[id]*1000
 elseif s:find('Sale') or s:find('Num') then return nil end
 return price[id]
end
ns.db.chars = { [ns.charKey] = ns.me }
local me = ns.me
me.level, me.faction, me.cooldowns, me.recipes = 60, 'Alliance', {}, {}
local function fresh() ns.ClearPrices() ns.cache = nil end
local function find(list, rid) for i, e in ipairs(list) do if e.rid == rid then return e, i end end end
local ARCANITE, BAR, CRYSTAL, THORIUM, RECIPE = 17187, 12360, 12363, 12359, 12958
me.profs = { Alchemy = { skill = 300, max = 300 } }
price[BAR], price[CRYSTAL], price[THORIUM], price[RECIPE] = 240000, 95000, 1700, 50000
rate[BAR], sold[BAR] = 0.87, 97 fresh()

-- never scanned: everything is offered, nothing is claimed to be learned
local r = ns.EndgameRecipes(ns.charKey, 'Alchemy')
assert(not r.scanned and #r.have == 0 and #r.gold == 0)
local e = find(r.get, ARCANITE)
assert(e and e.how == 'Vendor' and e.payback == 1 and e.profit > 100000, 'Arcanite missing')
assert(ns.RecipeSourceText('Alchemy', ARCANITE, ns.charKey, true):find('Pestlezugg', 1, true))
assert(ns.CooldownNote(ARCANITE, 'Transmute: Arcanite', me))

-- learned: a gold craft, no longer a recipe to get
local rec = { name='Transmute: Arcanite', out=BAR, made=1, diff=3, mats={{THORIUM,1},{CRYSTAL,1}} }
me.recipes.Alchemy = { at=300, when=time(), list={ [ARCANITE]=rec } } fresh()
r = ns.EndgameRecipes(ns.charKey, 'Alchemy')
assert(r.scanned and r.gold[1].rid == ARCANITE and not find(r.get, ARCANITE) and not find(r.useful, ARCANITE))
assert(find(r.have, ARCANITE), 'learned guide pick not listed as owned')
rec.unlearned = true fresh() r = ns.EndgameRecipes(ns.charKey, 'Alchemy')
assert(#r.gold == 0 and find(r.get, ARCANITE), 'known but unlearned recipe not offered')

-- no proof of sales, dead product, expensive recipe, thin profit
rate[BAR], sold[BAR] = nil, nil fresh() r = ns.EndgameRecipes(ns.charKey, 'Alchemy')
assert(find(r.maybe, ARCANITE).unproven and not find(r.get, ARCANITE), 'unproven sale promoted')
rate[BAR], sold[BAR] = 0.001, 0.1 fresh() r = ns.EndgameRecipes(ns.charKey, 'Alchemy')
assert(not find(r.maybe, ARCANITE) and not find(r.get, ARCANITE), 'dead product promoted')
rate[BAR], sold[BAR] = 0.87, 97 price[BAR] = 99000 fresh() r = ns.EndgameRecipes(ns.charKey, 'Alchemy')
assert(not find(r.get, ARCANITE), 'loss promoted') price[BAR] = 240000
assert(find(r.useful, ARCANITE), 'guide pick lost when it does not pay')

-- real sales overrule the "too good to be true" check, for the Make gold panel as well
local MOON = 14342
price[MOON] = 370000 rate[MOON], sold[MOON] = 0.87, 113 fresh()
assert(not ns.PriceRisk(MOON, 13000), 'proven product called doubtful')
rate[MOON], sold[MOON] = 0.87, 1 fresh() assert(ns.PriceRisk(MOON, 13000), 'rarely sold product trusted')

-- a recipe above your skill or without a known source is never something to get
for _, prof in ipairs({ 'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Cooking', 'First Aid', 'Mining' }) do
 for _, fac in ipairs({ 'Alliance', 'Horde' }) do
  me.faction = fac me.profs = { [prof] = { skill=300, max=300 } } me.recipes = {} fresh()
  local q = ns.EndgameRecipes(ns.charKey, prof)
  for _, l in ipairs({ q.get, q.maybe, q.useful, q.other }) do for _, x in ipairs(l) do
   assert(x.skill <= 300 and x.ease and ns.RSRC[x.rid][4] == prof, prof .. ' ' .. x.rid)
   assert(ns.RecipeSourceText(prof, x.rid, ns.charKey, true), 'no source text ' .. x.rid)
  end end
  assert(prof == 'Mining' or #q.useful > 0, prof .. ' has no guide picks')
  -- the tab draws, for both the crafting and the shopping toolbar
  OUT = {} ns.Toggle('guide', prof)
  local t = table.concat(OUT, '\n')
  assert(not t:find('CowCraft error', 1, true), t:match('CowCraft error[^\n]*'))
  assert(t:find('Maxed: what to do now', 1, true) and t:find('wanted for raids', 1, true) and not t:find('Route: Easiest', 1, true) and not t:find('Leveling route', 1, true))
 end
end
-- reputation vendors are not sold as a simple shopping trip
me.faction = 'Alliance'
local rank, how = ns.RecipeEase(1292944, 'Alliance') assert(rank == 3 and how == 'Reputation')
assert(ns.RecipeSourceText('Tailoring', 1292944, ns.charKey):find('Guardians of Hyjal', 1, true))
assert(select(2, ns.RecipeEase(17561, 'Alliance')) and ns.RecipeEase(11478, 'Horde') == 1)

-- gathering: best price first, rows open the farm window
me.profs = { Herbalism = { skill=300, max=300 } }
price[13468], price[13463] = 65000, 900 fresh()
local g = ns.EndgameGather('Herbalism') assert(g[1].id == 13468 and g[2].id == 13463)
OUT = {} ns.Toggle('guide', 'Herbalism') local t = table.concat(OUT, '\n')
assert(t:find('What sells best', 1, true) and not t:find('CowCraft error', 1, true))

-- 299 is still the leveling guide
me.profs = { Alchemy = { skill=299, max=300 } } OUT = {} ns.Toggle('guide', 'Alchemy') t = table.concat(OUT, '\n')
assert(t:find('Current step', 1, true) and not t:find('Maxed: what', 1, true))

-- advice only: opening the guide changes no plan; scans price the suggested recipes, once maxed only
local function scans(id) for _, x in ipairs((ns.ScanList('mine'))) do if x == id then return true end end end
me.profs = { Alchemy = { skill=300, max=300 } } me.recipes = { Alchemy = { at=300, when=time(), list={ [ARCANITE]=rec } } } fresh()
assert(scans(RECIPE), 'recipe price not scanned')
local bagsBefore, holds = #ns.PlanDeposit(), ns.db.settings.hold
ns.EndgameRecipes(ns.charKey, 'Alchemy') ns.cache = nil
assert(#ns.PlanDeposit() == bagsBefore and ns.db.settings.hold == holds)
me.profs.Alchemy.skill = 200 fresh() assert(not scans(RECIPE), 'leveling scan got longer')
''')
print('ok')
