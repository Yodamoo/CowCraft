# AH purchases still in the mailbox count as owned in the buy list (never bought twice), the shop
# dialog says exactly what it buys and why, and a mailbox visit drops what's no longer in the inbox
import sys, os, runpy, re
sys.argv=['x']
g=runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)),'harness.py'))
lua=g['lua']
r = lua.execute(r'''
local ns = NS
local res = {}
local function strip(t) t = tostring(t or "") t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") return t end
local function list()
  local l = ns.AHBuyList(false, false)
  local t = {}
  for _, e in ipairs(l) do t[#t+1] = ns.ItemName(e.id) .. "=" .. e.qty .. "(need " .. tostring(e.need) .. " have " .. tostring(e.have) .. " mail " .. tostring(e.mail) .. ")" end
  return table.concat(t, ", "), l
end
local before, l0 = list()
res[#res+1] = "before: " .. before
local target = assert(l0[1], "fixture needs a missing item")
-- buy 3 of the first missing item on the AH
COUNT = {}
function GetItemCount(id) return COUNT[id] or 0 end
C_AuctionHouse = C_AuctionHouse or {}
NS._BuyEvent = NS._BuyEvent
local c = ns.db.chars[ns.charKey]
c.ahPending = { { id = target.id, qty = 3, t = time() - 120, had = 0 } }
local after, l1 = list()
local byId = {} for _, e in ipairs(l1) do byId[e.id] = e end
assert(byId[target.id].qty == math.max(0, target.qty - 3))
assert(byId[target.id].mail == 3)
for _, e in ipairs(l0) do if e.id ~= target.id then assert(byId[e.id].qty == e.qty) end end
res[#res+1] = "with 3 in mailbox: " .. after
-- dialog
local D
ns.Dialog = function(t) D = t end
ns.StartBuying(false)
assert(D and #D.rows > 0)
local rows = {}
for _, r in ipairs(D.rows) do local cs = {} for _, x in ipairs(r.cells) do cs[#cs+1] = strip(x) end rows[#rows+1] = table.concat(cs, " | ") .. (r.noAction and "" or "  [x]") end
res[#res+1] = "dialog: " .. strip(D.title) .. " / " .. strip(D.sub) .. "\n    " .. table.concat(rows, "\n    ")
-- x on the mailbox row: forgotten, list again
for _, r in ipairs(D.rows) do if r.mailId then D.rowAction.fn(r) break end end
assert(#c.ahPending == 0)
res[#res+1] = "after x: pending=" .. #c.ahPending .. " list: " .. list()
-- mailbox visit: inbox holds 2 of them -> 2; then empty -> gone
c.ahPending = { { id = target.id, qty = 3, t = time() - 120, had = 0 } }
INBOX = { { target.id, 2 } }
function GetInboxNumItems() return #INBOX, #INBOX end
function GetInboxItem(i, j) if j == 1 and INBOX[i] then return "x", INBOX[i][1], nil, INBOX[i][2] end end
function GetInboxInvoiceInfo() return "buyer" end
ns._BuyReconcile()
assert(c.ahPending[1].qty == 2)
res[#res+1] = "inbox has 2: pending qty=" .. tostring(c.ahPending[1] and c.ahPending[1].qty)
INBOX = {}
ns._BuyReconcile()
assert(#c.ahPending == 0)
res[#res+1] = "inbox empty: pending=" .. #c.ahPending
-- a purchase 5 s old isn't dropped (mail may not have arrived yet)
c.ahPending = { { id = target.id, qty = 3, t = time() - 5, had = 0 } }
ns._BuyReconcile()
assert(#c.ahPending == 1)
res[#res+1] = "fresh purchase kept=" .. #c.ahPending
-- more mail than shown: nothing dropped
c.ahPending = { { id = target.id, qty = 3, t = time() - 120, had = 0 } }
function GetInboxNumItems() return 0, 60 end
ns._BuyReconcile()
assert(#c.ahPending == 1)
res[#res+1] = "inbox truncated kept=" .. #c.ahPending
-- taken out (bags +3), then crafted right away: bag update already cleared it
COUNT[target.id] = 3
ns.InMailbox(target.id)
assert(#c.ahPending == 0)
res[#res+1] = "arrived in bags: pending=" .. #c.ahPending
return table.concat(res, "\n")
''')
print(r)
