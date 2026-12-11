"""1.0.76: a Waylaid Crate mailed to an own alt must not break the mail plan (Held was an
undefined global in Mail.lua), and planner diagnostics show a safe error kind + call chain."""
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
ns.db.settings.mailTo = {} ns.db.settings.mailFriends = false
ns.CRATES[900004] = {'Test crate', {{900005,5}}}
-- the alt holds a whole bundle: crate goes to the alt (score 3)
other.bags[900005] = 5
BAGS[3] = {{900004,1}}
ns.ScanBags(true)
local ok, mails = ns.TryPlan('Mail plan', ns.PlanMail)
assert(ok, 'mail plan failed: ' .. ns.PlannerDiagnostics())
local sent
for _, m in ipairs(mails) do for _, it in ipairs(m.items) do if it.id == 900004 then sent = m.to end end end
assert(sent == ns.CharMailName(alt), 'crate must go to the alt holding the bundle')
-- the alt can make the bundle (score 2), we hold the mats: crate + mats go along
other.bags[900005] = nil
ns.ItemProducers = function(id) if id == 900005 then return {{prof='Tailoring', skill=1, mats={{900006,2}}, made=1}} end return {} end
other.profs = other.profs or {} other.profs.Tailoring = {skill=50}
BAGS[4] = {{900006,10}}
ns.ScanBags(true)
ok, mails = ns.TryPlan('Mail plan', ns.PlanMail)
assert(ok, 'mail plan failed (make path): ' .. ns.PlannerDiagnostics())
-- diagnostics: safe Lua error kind and addon call chain, never data text
ns.say = function() end
ns.TryPlan('Probe', function() local t = nil return t.x end)
local d = ns.PlannerDiagnostics()
assert(d:find("Probe:", 1, true) and d:find("attempt to index", 1, true), d)
ns.TryPlan('Probe2', function() error('Mail.lua:9: PRIVATE Bob item', 0) end)
d = ns.PlannerDiagnostics()
assert(d:find('Probe2: Mail.lua:9', 1, true) and not d:find('PRIVATE', 1, true), d)
''')
print('crate-to-alt mail plan and diagnostics assertions passed')
