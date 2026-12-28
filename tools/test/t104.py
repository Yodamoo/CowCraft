"""Mats for recipes a character skipped long ago don't fill the bank, and Clear out explains what stays."""
import sys, runpy
from pathlib import Path
sys.argv = ['t104']; sys.dont_write_bytecode = True
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
GetBuildInfo = function() return '','','',16001 end
ns.IsBankOpen = function() return true end
-- 1015 Lean Wolf Flank: Lean Wolf Steak needs Cooking 125 and was never learned
local MEAT, STEAK, RID = 1015, 12209, 15853
local OTHER, OUT2, RID2 = 2672, 2680, 2539      -- a learned recipe
ITEMS[MEAT] = {'Lean Wolf Flank',1,10} ITEMS[STEAK] = {'Lean Wolf Steak',1,10}
ITEMS[OTHER] = {'Stringy Wolf Meat',1,10} ITEMS[OUT2] = {'Spiced Wolf Meat',1,10}
assert(ns.RSRC[RID] and ns.RSRC[RID][1] == 125, 'recipe data moved')
local price = { [MEAT]=200, [STEAK]=700, [OTHER]=20, [OUT2]=300 }
TSM_API.GetCustomPriceValue = function(s, i) if s:find('Region') or s:find('Sale') or s:find('Num') then return nil end return price[tonumber(i:match('%d+'))] end
ns.EASIEST_GUIDES = {} ns.CRAFT_GUIDES.Cooking = nil
ns.db.settings.hold = {} ns.db.settings.mailFriends = false ns.db.friends = {} ns.db.account.bank = {}
ns.db.chars = { [ns.charKey] = ns.me }
ns.me.level = 40
local function setup(skill, diff)
 ns.me.profs = { Cooking = { skill = skill, max = 300 } }
 ns.me.recipes = { Cooking = { at = skill, when = time(), list = {
  [RID] = { name='Lean Wolf Steak', out=STEAK, made=1, diff=diff or 0, unlearned=true, mats={{MEAT,1}} },
  [RID2] = { name='Spiced Wolf Meat', out=OUT2, made=1, diff=3, mats={{OTHER,1}} } } } }
 BAGS = { [0] = { false, false, false, false }, [6] = { {MEAT,15}, {OTHER,5}, {999001,1} } }
 ns.me.bank = { [MEAT]=15, [OTHER]=5 } ns.ScanBags(true) ns.cache = nil
end
ns.GetItemInfoInstant = function(id) return id,'','','',0,id==999001 and 12 or 7,0 end C_Item.GetItemInfoInstant = ns.GetItemInfoInstant
local function moved(list, id) for _, m in ipairs(list) do if m.id == id then return m end end end
local function kind(id) for _, s in ipairs(ns.Analyze().surplus) do if s.id == id then return s.kind, s end end end

-- skill passed the recipe long ago: sold, with a tip, from Clear out and Withdraw
setup(300)
local k, s = kind(MEAT)
assert(k == 'ah' and s.learn and s.learn.use.rid == RID, 'skipped recipe still blocks: ' .. tostring(k))
assert(moved(ns.PlanClearOut(), MEAT), 'Clear out leaves the meat')
assert(moved(ns.PlanWithdraw({Cooking=true}), MEAT), 'Withdraw leaves the meat')
-- what stays has a reason, other things are only counted
assert(not moved(ns.PlanClearOut(), OTHER) and ns.clearStays[OTHER]:find('craft'), 'craftable stock has no reason')
assert(ns.clearCount[OTHER] == 5 and ns.clearOther == 1, 'counts wrong')
-- the selling panel takes it
local bag = ns.PostList({ {id=MEAT,count=15,bag=6,slot=1} })
assert(moved(bag, MEAT), 'AH panel does not sell it')

-- the recipe is just ahead: kept, and Clear out says for what
setup(100)
assert(kind(MEAT) == 'hold', 'recipe within reach not held')
assert(not moved(ns.PlanClearOut(), MEAT) and ns.clearStays[MEAT]:find('Lean Wolf Steak'), 'hold is unexplained')
-- learnable and still a skill-up: kept; grey: forgotten
setup(130, 1) assert(kind(MEAT) == 'hold', 'skill-up recipe not held')
setup(220, 3) assert(kind(MEAT) == 'ah', 'grey recipe held')
-- far ahead: not kept
setup(50) assert(kind(MEAT) == 'ah', 'far recipe held')
-- an asking price nobody pays is no reason to hold
setup(100) price[STEAK] = 900000 ns.cache = nil assert(kind(MEAT) == 'ah', 'fantasy price held') price[STEAK] = 700

-- a real money recipe is kept even when grey, and named; without proof of sales it isn't
local realDemand, sells = ns.Demand, { perDay=10, rate=0.5, cap=30 }
ns.Demand = function(id) if id == STEAK then return sells end return realDemand(id) end
price[STEAK] = 9000 price[MEAT] = 2500
setup(300, 3) local mk, ms = kind(MEAT)
assert(mk == 'hold' and ms.future.money >= ns.MONEY_PROFIT, 'money recipe not held')
assert(not moved(ns.PlanClearOut(), MEAT) and ns.clearStays[MEAT]:find('get the recipe Lean Wolf Steak'), 'money reason')
sells = { perDay=0, cap=3 } setup(300, 3) assert(kind(MEAT) == 'ah', 'unsold product held')
sells = false setup(300, 3) assert(kind(MEAT) == 'ah', 'no sale data held')
sells = { perDay=10, rate=0.5, cap=30 }
setup(50) assert(kind(MEAT) == 'ah', 'money recipe out of reach held')
ns.db.settings.holdFor = 'none' setup(300, 3) assert(kind(MEAT) == 'ah', 'none keeps money recipe') ns.db.settings.holdFor = nil
ns.Demand = realDemand price[STEAK] = 700 price[MEAT] = 200

-- the switch
ns.db.settings.holdFor = 'all' setup(300) assert(kind(MEAT) == 'hold', 'all')
ns.db.settings.holdFor = 'none' setup(100) assert(kind(MEAT) == 'ah', 'none')
ns.db.settings.holdFor = nil
-- your own hold list always wins, and is named
setup(300) ns.db.settings.hold = { [MEAT] = 0 } ns.cache = nil
assert(not moved(ns.PlanClearOut(), MEAT) and ns.clearStays[MEAT]:find('hold list'), 'hold list ignored')
ns.db.settings.hold = {}
-- dialog: nothing moves without a confirm, and an empty plan never runs
local shown ns.Dialog = function(t) shown = t end
setup(300) ns.DoClearOut() assert(shown and not shown.info and #shown.rows == 3, 'dialog rows')
BAGS[6][1] = false ns.me.bank[MEAT] = nil ns.cache = nil shown = nil
ns.DoClearOut() assert(shown.info and shown.title == 'Nothing to clear out' and #shown.rows == 1) shown.onAccept()
assert(BAGS[6][2][1] == OTHER, 'item moved')
''')
print('ok')
