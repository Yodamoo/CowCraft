"""Shared verdict priorities and real mail/sell integration after extraction."""
import runpy
import sys
from pathlib import Path
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
function GetBuildInfo() return '1.16', '1', '', 16001 end
local me, alt = ns.charKey, 'Mr Smythe-Forever'
local mine, other = ns.db.chars[me], ns.db.chars[alt]
ns.db.settings.mailFriends = true
ns.db.friends = {['Friend Rogue']={t=time(), seen=time(), profs={Lockpicking=100, MageLevel=40}}}
local lp = 0
ns.LockboxSkill = function(id) if id == 900001 then return 50 end end
ns.CharLockpick = function(key) if key == alt then return lp end end
assert(ns.LockboxVerdict(900001) == 'friend')
lp = 60
local v, to, key = ns.LockboxVerdict(900001)
assert(v == 'alt' and key == alt, 'capable own rogue wins over equally capable friend')
lp = 20 ns.db.settings.mailFriends = false
assert(ns.LockboxVerdict(900001) == 'later')
ns.db.settings.mailTo = {Lockboxes=ns.CharMailName(alt)}
assert(ns.LockboxVerdict(900001) == 'later', 'typed recipient must be capable too')
lp = 60 assert(ns.LockboxVerdict(900001) == 'alt')
ns.db.settings.mailTo = {Lockboxes='Unknown Friend'}
assert(ns.LockboxVerdict(900001) == 'later', 'unknown skill must not be guessed')
ns.db.settings.mailTo = {}
-- Scrolls keep own future mage priority over a friend who could use one today.
ns.MageScroll = function(id) if id == 900002 then return 'scroll', 30 end end
ns.MageFit = function(key) if key == alt then return 1 end end
other.class, other.level = 'MAGE', 20
ns.db.settings.mailFriends = true
v, to, key = ns.ScrollVerdict(900002)
assert(v == 'alt' and key == alt)
ns.MageFit = function(key) if key == me then return 2 end end
assert(ns.ScrollVerdict(900002) == 'here')
ns.MageFit = function() return nil end
assert(ns.ScrollVerdict(900002) == 'friend')
-- A recipe ignores typed recipients and keeps unknown friend knowledge safe.
ns.RecipeInfo = function(id) if id == 900003 then return 'Alchemy', 'Test Recipe' end end
ns.RecipeOwnNeeders = function() return {{key=alt, skill=1}} end
ns.db.settings.mailTo = {Alchemy='Other Friend'}
v, to, key = ns.RecipeVerdict(900003)
assert(v == 'alt' and key == alt)
ns.RecipeOwnNeeders = function() return {} end
ns.db.friends['Friend Rogue'].profs.Alchemy = 20
assert(ns.RecipeVerdict(900003) == 'ask', 'unknown recipes must never be sold on a guess')
-- Crates share reservations: only the first can claim the same held bundle.
ns.CRATES[900004] = {'Test crate', {{900005,5}}}
ns.ItemProducers = function() return {} end
mine.bags[900005], mine.bank[900005] = 5, nil
ns.db.settings.mailTo = {}
local crates = ns.CrateVerdicts({{id=900004,count=2}})
assert(crates[1].verdict == 'here' and crates[2].verdict == 'sell')
mine.bags[900005] = nil
assert(ns.CrateVerdict(900004) == 'sell')
-- Real Mail planner: typed herb destination wins; vendor reagents never leave.
ns.db.settings.mailTo = {Alchemy='Typed Friend', Herbalism='Typed Friend'}
local mails = ns.PlanMail()
local sent = {}
for _, mail in ipairs(mails) do for _, item in ipairs(mail.items) do
  assert(item.id ~= 3371, 'vendor-bought vials must never be automatically mailed')
  sent[item.id] = mail.to
end end
assert(sent[765] == 'Typed Friend', 'typed destination overrides own alchemy leveling')
-- No refresh loop: planning a stable inventory must not schedule another UI refresh.
ns.ScanBags(true)
local changed = 0
ns.Changed = function() changed = changed + 1 end
for i=1,3 do ns.PlanMail() ns.SellPlan() end
assert(changed == 0, 'planning unchanged bags must not refresh itself')
-- Lockboxes remain excluded from sale even when nobody can open them.
BAGS[3] = {{900001,1}}
ns.db.settings.mailTo = {} ns.db.settings.mailFriends = false lp = 0
assert(ns.SellPlan()[900001] == nil)
''')
print('shared recipe/scroll/crate/lockbox priorities, typed mail and refresh assertions passed')
