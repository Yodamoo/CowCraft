"""Failures stop actions, preserve planner side effects, and differ from empty plans."""
import runpy
import sys
from pathlib import Path
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
local messages, dialogs = {}, 0
ns.say = function(text) messages[#messages+1] = text end
ns.Dialog = function() dialogs = dialogs + 1 end
local boxes, recipes, kept = {}, {}, {}
ns.mailBoxesStuck, ns.mailRecipesAsk, ns.mailKept = boxes, recipes, kept
ns.PlanMail = function()
  ns.mailKept = { private = true }
  error('Mail.lua:321: PRIVATE CHARACTER AND DATA', 0)
end
assert(not pcall(ns.SellPlan), 'mail failure must invalidate selling')
assert(ns.mailBoxesStuck == boxes and ns.mailRecipesAsk == recipes and ns.mailKept == kept)
assert(not pcall(ns.PostList), 'AH must not return a partial sell list')
assert(not pcall(ns.VendorSellList), 'vendor must not return a partial sell list')
ns.StartPosting()
ns.StartPosting()
assert(dialogs == 0 and #messages == 1, 'no action preview or repeated warning')
assert(messages[1]:find('failed', 1, true) and not messages[1]:find('nothing', 1, true))
assert(ns.PlannerDiagnostics():find('Mail.lua:321', 1, true))
assert(not ns.PlannerDiagnostics():find('PRIVATE', 1, true))
assert(not messages[1]:find('PRIVATE', 1, true))
ns.SellSpareToVendor()
SendMailFrame = CreateFrame('Frame') SendMailFrame:Show()
ns.DoMail()
assert(dialogs == 0, 'mail/vendor failures must stop before confirmation')
-- Nested bank safety checks cannot turn failure into a successful partial answer.
assert(not pcall(ns.SaleTakes, {{id=4306, count=5, bag=6, slot=4}}, {}))
for _, pair in ipairs({{'PlanDeposit','DoDeposit'}, {'PlanWithdraw','DoWithdraw'},
  {'PlanClearOut','DoClearOut'}, {'PlanDepositAll','DoDepositAll'}}) do
  ns[pair[1]] = function() error('Bank.lua:55: PRIVATE', 0) end
  ns[pair[2]]()
end
ns.AHBuyList = function() error('Buy.lua:22: PRIVATE', 0) end
ns.StartBuying(false)
assert(dialogs == 0, 'bank and buy failures must stop before confirmation')
-- Successful empty plans keep ordinary empty messages and clear the failure.
ns.PlanMail = function() ns.mailKept = {} return {} end
ns.DoMail()
assert(messages[#messages]:find('nothing to mail', 1, true))
ns.PostList = function() return {} end
ns.StartPosting()
assert(messages[#messages]:find('nothing to post', 1, true))
ns.VendorSellList = function() return {} end
ns.SellSpareToVendor()
assert(messages[#messages]:find('nothing spare', 1, true))
assert(dialogs == 0)
local ok, empty = ns.TryPlan('Empty', function() return {} end)
assert(ok and next(empty) == nil)
assert(not ns.TryPlan('Invalid', function() return nil end))
-- Recovery allows a later failure to warn once again.
local count = #messages
ns.TryPlan('Empty', function() error('private') end)
ns.TryPlan('Empty', function() error('private') end)
assert(#messages == count + 1)
ns.TryPlan('Empty', function() return {} end)
ns.TryPlan('Empty', function() error('private') end)
assert(#messages == count + 2)
ns.ShowPlannerDiagnostics()
assert(ns.plannerDiagnosticFrame.edit._text == ns.PlannerDiagnostics())
''')
print('planner failure, privacy, recovery and normal empty assertions passed')
