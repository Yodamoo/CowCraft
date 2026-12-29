"""Vendor-sold materials stay only for a learned recipe, a guide step or your drink; the rest is sold."""
import sys, runpy
from pathlib import Path
sys.argv = ['t108']; sys.dont_write_bytecode = True
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
ns.IsBankOpen = function() return true end
local NECTAR, COAL, VIAL, TEA, HERB, POTION = 1708, 3857, 3371, 1249960, 765, 3385
for id, n in pairs({ [NECTAR]='Sweet Nectar', [COAL]='Coal', [6530]='Nightcrawlers' }) do ITEMS[id] = { n, 1, 50 } end
TSM_API.GetCustomPriceValue = function(s, i) local id = tonumber(i:match('%d+')) if s:find('Region') or s:find('Sale') or s:find('Num') then return nil end return ({ [NECTAR]=90000, [HERB]=30, [POTION]=9000 })[id] end
ns.EASIEST_GUIDES = {} for p in pairs(ns.CRAFT_GUIDES) do ns.CRAFT_GUIDES[p] = nil end
ns.db.settings.hold, ns.db.friends, ns.db.account.bank, ns.db.settings.mailTo = {}, {}, {}, {}
local ALT = 'Airlia Luna-Forever'
local function has(list, id) for _, m in ipairs(list) do if m.id == id then return m end end end
local function fresh() ns.ClearPrices() ns.cache = nil end
local function recipe(id, unlearned, diff) return { at=300, when=time(), list={ [TEA]={ name='Triage Tea', out=249868, made=1, diff=diff or 1, unlearned=unlearned, mats={{id,1}} } } } end
-- stacks of one item in the bank (or bags); recipes and an optional alt
local function setup(id, stacks, o)
 o = o or {} ns.db.chars = { [ns.charKey] = ns.me } ns.me.level, ns.me.class = o.level or 40, 'WARLOCK'
 ns.me.profs, ns.me.recipes = o.profs or { Cooking = { skill = 17, max = 75 } }, o.recipes or { Cooking = recipe(id, true) }
 if o.alt then ns.db.chars[ALT] = { name='Airlia Luna', class='DRUID', level=21, faction='Alliance', profs=o.alt.profs, bags={}, bank={}, recipes=o.alt.recipes or {} } end
 local row, n = {}, 0 for _, q in ipairs(stacks) do row[#row+1] = { id, q } n = n + q end
 BAGS = { [0] = o.bags and row or { false, false, false }, [6] = o.bags and { false } or row }
 ns.me.bank = o.bags and {} or { [id] = n } ns.ScanBags(true) fresh()
end
local function out(id) local n = 0 for _, m in ipairs(ns.PlanClearOut()) do if m.id == id then n = n + m.count assert(m.why == 'sell' and m.whyText == 'to vendor', tostring(m.whyText)) end end return n end
local function vendored(id) local n = 0 for _, m in ipairs(ns.VendorSellList()) do if m.id == id then n = n + m.count end end return n end

-- Bob's bank: only unlearned recipes use it, so it leaves, to the vendor and never to the AH
setup(NECTAR, { 13 }) assert(not ns.AccountUser(NECTAR) and out(NECTAR) == 13, 'unlearned recipe still keeps it')
assert(has(ns.PlanWithdraw('all'), NECTAR), 'Withdraw all disagrees with Clear out')
setup(NECTAR, { 13 }, { bags = true }) assert(vendored(NECTAR) == 13 and not has(ns.PostList(), NECTAR) and not has(ns.PlanDeposit(), NECTAR) and #ns.PlanMail() == 0)
local why for _, r in ipairs(ns.BagReasons()) do if r.id == NECTAR then why = r.why end end assert(why:find('vendor'), why)
OUT = {} ns.Toggle('sell') local t = table.concat(OUT, '\n') assert(t:find('none of your characters has a recipe', 1, true) and not t:find('CowCraft error', 1, true)) ns.Toggle('sell')
ns.db.settings.hold = { [NECTAR] = 0 } fresh() assert(vendored(NECTAR) == 0, 'a hold is ignored') ns.db.settings.hold = {}
-- your drink stays while it's yours
setup(NECTAR, { 13 }, { level = 30 }) assert(out(NECTAR) == 0 and ns.clearStays[NECTAR] == 'your drink')

-- learned (grey too): two stacks stay, the third goes
for _, diff in ipairs({ 1, 3 }) do
 setup(NECTAR, { 20, 20 }, { recipes = { Cooking = recipe(NECTAR, nil, diff) } })
 assert(out(NECTAR) == 0 and ns.clearStays[NECTAR]:find('Triage Tea', 1, true), tostring(ns.clearStays[NECTAR]))
 setup(NECTAR, { 20, 20, 20 }, { recipes = { Cooking = recipe(NECTAR, nil, diff) } }) assert(out(NECTAR) == 20, 'extra stacks never sell')
end

-- an alt's: stays with the alt's name, never mailed; extras go
local miner = { profs = { Mining = { skill = 200, max = 225 } }, recipes = { Mining = recipe(COAL) } }
setup(COAL, { 2 }, { alt = miner }) assert(out(COAL) == 0 and ns.clearStays[COAL]:find('Airlia', 1, true) and #ns.PlanMail() == 0, tostring(ns.clearStays[COAL]))
setup(COAL, { 20, 20, 20 }, { alt = miner }) assert(out(COAL) == 20)
miner.recipes = { Mining = recipe(COAL, true) } setup(COAL, { 2 }, { alt = miner }) assert(out(COAL) == 2)
-- a guide step alone is enough
ns.CRAFT_GUIDES.Mining = { steps = { { from=200, to=210, name='Steel Bar', learn='Trainer', crafts=4, mats={{COAL,4}} } } }
setup(COAL, { 2 }, { alt = miner }) assert(ns.Analyze().need[COAL], 'fixture: guide asks nothing') assert(out(COAL) == 0 and ns.clearStays[COAL]) ns.CRAFT_GUIDES.Mining = nil
-- a profession window never opened: recipes within the skill may be learned, ones above can't be
miner.recipes = {} miner.profs.Mining.skill = 200 setup(COAL, { 2 }, { alt = miner }) assert(out(COAL) == 0)
miner.profs.Mining.skill = 74 setup(COAL, { 2 }, { alt = miner }) assert(out(COAL) == 2)
-- a fishing alt's lures
setup(6530, { 5 }, { alt = { profs = { Fishing = { skill = 50, max = 75 } } } }) assert(ns.AccountUser(6530) == ALT)

-- vials bought for a Make gold batch bigger than two stacks are not sold back
local brew = { Alchemy = { at=300, when=time(), list={ [3173]={ name='Lesser Mana Potion', out=POTION, made=1, diff=3, mats={{HERB,1},{VIAL,1}} } } } }
local function alchemist(herbs)
 setup(VIAL, { 20, 20, 20, 20 }, { bags = true, profs = { Alchemy = { skill = 300, max = 300 } }, recipes = brew })
 for _ = 1, herbs / 20 do table.insert(BAGS[0], { HERB, 20 }) end ns.ScanBags(true) fresh() end
alchemist(0) assert(vendored(VIAL) == 40, 'spare vials: ' .. vendored(VIAL))
local gold = ns.GoldNeed ns.db.settings.dummy = nil
alchemist(80) local a = ns.Analyze() local want = math.max(ns.GoldNeed(a)[VIAL] or 0, ns.CraftNeed(a)[VIAL] or 0) assert(want > 0, 'fixture: nothing to brew')
assert(vendored(VIAL) <= math.max(0, 40 - want), 'vials for the batch are sold: ' .. want .. ' ' .. vendored(VIAL))
print('t108 ok')
''')
