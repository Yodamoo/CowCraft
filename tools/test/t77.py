# Bob 2026-12-09: Withdraw pulled Silk Cloth "to sell" on Pinky, but the AH post list, the vendor button
# and Mail all left it alone. Causes: Withdraw trusted the Sell-tab spare amount, while Post / vendor
# held it back for friends (ns.FriendNeed) whose First Aid is typed to Bob's own hunter, so Mail never
# sends it to them. Now: ns.FriendNeed follows Mail's own friend rule, and Withdraw / Deposit / bank
# reasons ask the selling panels themselves. Invariant: whatever comes out "to sell" is sold by a panel.
import sys, os, runpy
sys.argv=['x']
g=runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)),'harness.py'))
lua=g['lua']
r = lua.execute(r'''
local ns = NS
local res = {}
ns.IsBankOpen = function() return true end
GetBuildInfo = GetBuildInfo or function() return "1.15.8", "1", "", 11508 end
GetServerTime = GetServerTime or time
IsInGuild = IsInGuild or function() return true end
IsInGroup = IsInGroup or function() return false end
local c = ns.db.chars[ns.charKey]
c.profs["First Aid"] = { skill = 1, max = 75 }
-- an alt with First Aid that will want silk later, and First Aid typed to that alt
ns.db.chars["Anastriana-Shadowmane"] = { name = "Anastriana", realm = "Shadowmane", class = "HUNTER", level = 30, profs = { ["First Aid"] = { skill = 60, max = 75 }, Tailoring = { skill = 50, max = 75 } }, bags = {}, bank = {}, recipes = {} }
ns.db.settings.mailTo = { ["First Aid"] = "Anastriana Shadowmane" }
ns.db.settings.mailFriends = true
-- a friend whose CowCraft wants lots of silk for First Aid
ns.db.friends = ns.db.friends or {}
ns.db.friends["Drezd Thrakka"] = { t = time(), seen = time(), from = "Drezd Thrakka", want = { ["First Aid"] = { [4306] = 200 } }, profs = { ["First Aid"] = 100 } }
BAGS[6][8] = {4306, 20}
-- no held recipe for silk here (the harness's Mana Potion would hold it)
for _, r in pairs(c.recipes or {}) do if r.list then r.list[3452] = nil end end
pcall(ns.CC._OnEvent, ns.CC, "BANKFRAME_OPENED")
local n = 0 while #PENDING > 0 and n < 50 do local f = table.remove(PENDING, 1) pcall(f) n = n + 1 end
ns.ScanBags() pcall(ns.ScanBank)
ns.cache = nil
local function sum(list, f) local t = {} for _, x in ipairs(list) do if x.id == 4306 then t[#t+1] = f(x) end end return table.concat(t, ",") end
local checked = 0
local function check(label)
  ns.cache = nil
  if ns.ClearPrices then ns.ClearPrices() end
  res[#res+1] = "== " .. label .. ": FriendNeed silk=" .. ns.FriendNeed(4306) .. " SellWhere=" .. ns.SellWhere(4306)
  for _, p in ipairs({ "Alchemy", "First Aid", "all" }) do
    res[#res+1] = "  withdraw " .. p .. ": " .. sum(ns.PlanWithdraw(p), function(m) return m.count .. " " .. m.why .. "/" .. tostring(m.whyText) end)
  end
  res[#res+1] = "  clear out: " .. sum(ns.PlanClearOut(), function(m) return m.count .. " " .. tostring(m.whyText) end)
  res[#res+1] = "  post: " .. sum(ns.PostList(), function(p) return p.qty end) .. "  vendor: " .. sum(ns.VendorSellList(), function(st) return st.count end)
  local mails = ns.PlanMail() or {}
  local m = {}
  for _, x in ipairs(mails) do for _, it in ipairs(x.items) do if it.id == 4306 then m[#m+1] = x.to .. " " .. it.count end end end
  res[#res+1] = "  mail: " .. table.concat(m, ",")
  res[#res+1] = "  deposit: " .. sum(ns.PlanDeposit(), function(m) return m.count end)
  res[#res+1] = "  bags say: " .. sum(ns.BagReasons(), function(x) return x.tag .. " " .. x.why end)
  -- invariant over every item: each Withdraw "sell" move is taken by Post or the vendor button
  for _, p in ipairs({ "Alchemy", "First Aid", "Herbalism", "Cooking", "all" }) do
    local cands = {}
    for _, mv in ipairs(ns.PlanWithdraw(p)) do if mv.why == "sell" then cands[#cands+1] = { id = mv.id, count = mv.count, bag = mv.from.bag, slot = mv.from.slot } end end
    local took = {}
    for _, x in ipairs(ns.PostList(cands)) do took[x.id] = true end
    for _, x in ipairs(ns.VendorSellList(cands)) do took[x.id] = true end
    for _, x in ipairs(cands) do checked = checked + 1 if not took[x.id] then error("MISMATCH " .. p .. ": " .. ns.ItemName(x.id)) end end
  end
end
check("First Aid typed to own alt (Bob's setup)")
ns.db.settings.mailTo = {}
check("nothing typed: the friend gets it")
ns.db.settings.mailTo = { ["First Aid"] = "Drezd Thrakka" }
check("First Aid typed to the friend")
ns.db.settings.mailTo = {} ns.db.settings.mailFriends = false
check("friends off")
assert(checked > 0, "sell agreement test must exercise at least one withdrawal")
return table.concat(res, "\n")
''')
print(r)
