"""Collecting mail: one inbox read per half second, one name walk, no price wipe, no hidden buy lists, one mail plan at the end."""
import runpy
import sys
from pathlib import Path
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
local clock, timers = 1000, {}
GetTime = function() return clock end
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
local inbox = {}
local function inboxUpdate() ns._PostEvent('MAIL_INBOX_UPDATE')
  for _, f in ipairs(FRAMES) do local e = rawget(f, '_events')
    if e and e.MAIL_INBOX_UPDATE and f._OnEvent then f._OnEvent(f, 'MAIL_INBOX_UPDATE') end end end

-- 3000 priced items; one of them has a name the game hasn't loaded yet
local store = ns.AHStore('faction')
for id = 500001, 503000 do store[id] = {} end
local loaded, lookups = {}, 0
local base = ns.GetItemInfo
ns.GetItemInfo = function(id)
  lookups = lookups + 1
  if type(id) == 'string' then return nil end
  if id == 502000 and not loaded[id] then return nil end
  if id > 500000 and id <= 503000 then return 'Thing '..id, '|Hitem:'..id..'|h' end
  return base(id)
end
GetInboxNumItems = function() return #inbox, #inbox end
GetInboxHeaderInfo = function(i) return nil, nil, 'Alliance Auction House', 'Auction successful: '..inbox[i], 1900, 0, 29 end
GetInboxInvoiceInfo = function(i) return 'seller', inbox[i], 'x', 2000, 2000, 0, 100, nil, nil, nil, 1 end
ns.db.sales, ns.db.invoiceReceipts, ns.db.mailSeen = {}, {}, {}
ns.me.ahPending = {}
for i = 1, 30 do inbox[i] = 'Nobody knows '..i end
inbox[31], inbox[32] = 'Thing 500007', 'Thing 502000'

local wipes, clear = 0, ns.ClearPrices
ns.ClearPrices = function() wipes = wipes + 1 return clear() end
local lists, buy = 0, ns.AHBuyList
ns.AHBuyList = function(...) lists = lists + 1 return buy(...) end
local panel = ns.EnsureAHPanel()
panel:Show() ns.UpdateBuy() assert(lists > 0, 'an open auction house still gets its buy lists: '..lists)
panel:Hide() lists, wipes = 0, 0

-- 1. a burst of inbox updates: read once, all names looked up in one walk
for i = 1, 20 do inboxUpdate() end
run(1)
assert(ns.SalesStore()[500007].sold == 1, 'the sale is counted')
assert(lookups < 5000, 'one walk over the names, not one per mail: '..lookups)
assert(wipes == 1, 'one new sale, one price reset: '..wipes)
assert(lists == 0, 'no buy list for a closed auction house: '..lists)

-- 2. taking mail out: nothing new to count, nothing recalculated
lookups, wipes = 0, 0
for i = 1, 10 do table.remove(inbox, 1) inboxUpdate() run(0.4) end
run(1)
assert(wipes == 0, 'taking mail keeps the prices: '..wipes)
assert(lookups < 400, 'unknown names do not walk the list again: '..lookups)

-- 3. the game loads the missing name: the waiting sale is counted without another inbox update
loaded[502000] = true
assert(not ns.SalesStore()[502000])
for _, f in ipairs(FRAMES) do local e = rawget(f, '_events')
  if e and e.GET_ITEM_INFO_RECEIVED and f._OnEvent then f._OnEvent(f, 'GET_ITEM_INFO_RECEIVED', 502000, true) end end
run(1)
assert(ns.SalesStore()[502000].sold == 1, 'late name counted')

-- 4. the mail panel plans once the bags are quiet, or after 10 seconds of steady changes
ns.MakeDockable = function(f) return f end ns.MakeScalable = function() end ns.DockPanel = function() end ns.AttachTo = function() end
MailFrame = CreateFrame('Frame') MailFrame:Show()
ns._MailEvent('MAIL_SHOW') run(3)
local plans, plan = 0, ns.PlanMail
ns.PlanMail = function(...) plans = plans + 1 return plan(...) end
for i = 1, 15 do ns._MailEvent('BAG_UPDATE_DELAYED') run(0.3) end
assert(plans == 0, 'no plan while mail comes in: '..plans)
run(1) assert(plans == 1, 'one plan when done: '..plans)
plans = 0
for i = 1, 50 do ns._MailEvent('BAG_UPDATE_DELAYED') run(0.5) end
assert(plans >= 2 and plans <= 3, 'steady changes still refresh now and then: '..plans)
run(5) plans = 0 ns._MailEvent('BAG_UPDATE_DELAYED') run(0.8)
assert(plans == 1, 'a single change shows quickly')
''')
print('collecting mail does not replan, rescan names or wipe prices per mail')
