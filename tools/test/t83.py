"""Disenchant boundaries and agreement of the real Lua planners (mock APIs, not game testing)."""
import importlib.util
import runpy
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.argv = ['test']
root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('de_generator', root / 'tools/gen/disenchant.py')
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)
assert gen.render() == (root / 'CowCraft/DisenchantData.lua').read_text()
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
function GetBuildInfo() return "1.60.1", "71309", "", 16001 end
local ns = NS
local realInfo = ns.GetItemInfo
local id, alt = 2316, "Mr Smythe-Forever"
local q, ilvl, class, equip, vendor = 2, 22, 4, "INVTYPE_CHEST", 10000
ns.GetItemInfo = function(i)
 if i == id then return "Test gear", "item:"..id, q, ilvl, 10, "Armor", "Cloth", 1, equip, 0, vendor, class, 1, 2 end
 return realInfo(i)
end
local price, value, fresh, risky = 50000, 48000, true, false
local actualPrice, actualFresh, actualRisk, actualValue, actualNet = ns.Price, ns.PriceFresh, ns.PriceRisk, ns.DisenchantValue, ns.NetSale
ns.Price = function(i) return i == id and price or 10000 end
ns.PriceFresh = function() return fresh end
ns.PriceRisk = function() return risky and {"one inflated asking price"} or nil end
ns.NetSale = function(i, p) return i == id and p or p * .95 end
ns.DisenchantValue = function() return value, "unknown material value" end
local sales = ns.SalesStore()
local function events(n, sold)
 local ev = {}
 for i=1,n do ev[#ev+1]={i,"expired",1} end
 if sold then ev[#ev+1]={n+1,"sold",1} end
 sales[id]={ev=ev, sold=0, expired=n}
end
local mine = ns.db.chars[ns.charKey]
mine.profs.Enchanting=nil
ns.db.chars[alt].profs.Enchanting={skill=1,max=75}
ns.db.settings.hold={}
events(0)
local function verdict() return ns.DisenchantVerdict(id) end
-- 5g intact: 4g80 qualifies; 4g75 qualifies exactly AFTER 30c postage; 4g doesn't.
assert(verdict().action == "mail")
value=47530 assert(verdict().action == "mail")
value=47529 assert(verdict().action == "sell")
value=40000 assert(verdict().action == "sell")
assert(verdict().retry and verdict().intact == 50000)
events(1) assert(verdict().action == "sell")
events(2) assert(verdict().action == "sell")
events(9) assert(verdict().action == "sell") -- high-value exception persists
value=nil assert(verdict().action == "sell" and verdict().why:find("unknown material"))
value=40000
price=30000 assert(verdict().action == "mail") -- value rule wins at high value
value=10000 assert(verdict().action == "sell") -- exact 3g protects
price=29999 assert(verdict().action == "mail") -- independent two-strike fallback
events(1) assert(verdict().action == "sell")
events(0) assert(verdict().action == "sell")
events(2,true) assert(ns.Strikes(id)==0 and verdict().action == "sell")
events(2)
value=nil assert(verdict().action == "mail") -- DE value test alone is bypassed
fresh=false assert(verdict().action == "wait") -- can't declare unknown intact value cheap
fresh=true risky=true assert(verdict().action == "wait")
risky=false
-- Known high vendor value protects even when AH price is missing/risky.
vendor=30000 risky=true assert(verdict().action == "sell")
vendor=10000 risky=false
ns.db.chars[alt].profs.Enchanting.skill=0 assert(verdict().action == "wait")
ns.db.chars[alt].profs.Enchanting.skill=1 assert(verdict().action == "mail")
ns.DE_ITEMS[id][4]=50 assert(verdict().action == "wait") -- per-item required skill
ns.DE_ITEMS[id][4]=1
mine.profs.Enchanting={skill=1,max=75}
value=price*.95
events(0) assert(verdict().action == "here" and verdict().postage==0)
mine.profs.Enchanting=nil
ns.db.settings.hold[id]=0 assert(verdict().action == "wait")
ns.db.settings.hold[id]=1 assert(verdict().action == "wait")
ns.db.settings.hold[id]=nil
-- No unverified public yield data ships: explicitly inject synthetic distributions to test the engine.
assert(ns.DisenchantYields(id)==nil and next(ns.DE_YIELDS)==nil)
ns.DE_YIELDS[id]={{10940,.75,4,6},{10998,.15,1,2},{10978,.10,1,1}}
-- Expected value is the sum of random outcomes, not the most valuable possible roll.
ns.DisenchantValue=actualValue
ns.Price=function(i) return ({[10940]=100,[10998]=200,[10978]=300})[i] end
assert(math.abs(ns.DisenchantValue(id) - (375+45+30)) < .001)
local rows=ns.DisenchantYields(id) assert(#rows==3 and rows[1][2]==.75)
fresh=false assert(ns.DisenchantValue(id)==nil)
fresh=true risky=true assert(ns.DisenchantValue(id)==nil)
risky=false
ns.Price=function(i) return i~=10998 and 100 or nil end
assert(ns.DisenchantValue(id)==nil)

assert(ns.DisenchantYields(10019)==nil) -- rare not silently treated as a Classic shard
assert(ns.DE_ITEMS[11287]==nil) -- client NO_DISENCHANT flag, not merely green weapon
assert(ns.DE_ITEMS[279246]==nil) -- special loot / own table
local count=0 for _, d in pairs(ns.DE_ITEMS) do
 count=count+1 assert(d[4]>=1 and (d[1]==2 or d[1]==4))
end assert(count==1140)
-- Real fee/deposit function is used, and vendor wins when it pays more.
ns.Price=function(i) return i==id and price or 10000 end
ns.NetSale=actualNet
local dep, chance, cut=ns.DepositPer, ns.SellChance, ns.AH_CUT
ns.DepositPer=function() return 1000 end ns.SellChance=function() return .5 end ns.AH_CUT=.05
ns.DisenchantValue=function() return value,"test" end
price=40000 vendor=38000 value=40000
assert(verdict().intact==38000) -- net AH = 37500
vendor=10000 assert(verdict().intact==37500)
ns.NetSale=actualNet ns.DepositPer=dep ns.SellChance=chance ns.AH_CUT=cut
ns.NetSale=function(i,p) return p end
-- Real mail, sell, post, vendor and bank plans on the same bag/bank stacks.
local bound, locked=false,false
BAGS={[0]={{id,1}}, [6]={}}
C_Container.GetContainerItemInfo=function(b,s)
 local x=BAGS[b] and BAGS[b][s]
 if x then return {itemID=x[1], stackCount=x[2], isBound=bound, isLocked=locked} end
end
ns.BagList=function() return {0} end ns.BankList=function() return {6} end
ns.NumSlots=function(b) return BAGS[b] and #BAGS[b] or 0 end
ns.SlotItem=function(b,s) local x=BAGS[b] and BAGS[b][s]; if x then return x[1],x[2] end end
ns.ScanBags=function(quiet) assert(quiet,"planning must be quiet") end
ns.ScanBank=function() end
ns.Changed=function() error("recursive planner refresh") end
local a={need={},surplus={},useful={},recipeMats={},relevant=function() return false end}
ns.Analyze=function() return a end
ns.BuildDemand=function() return {} end ns.AccountWants=function() return {} end
ns.GoldCrafts=function() return {} end
ns.AccountUser=function() end
ns.db.settings.mailTo={Enchanting="Stranger Person"}
mine.recipes={Tailoring={list={[123]={out=id,mats={},name="Test"}}}}
price=20000 value=20000 vendor=10000 events(0)
local mails=ns.PlanMail()
assert(#mails==1 and mails[1].key==alt and mails[1].items[1].id==id)
assert(ns.SellPlan()[id]==nil and #ns.PostList()==0 and #ns.VendorSellList()==0)
assert(ns.SellWhere(id)=="keep")
assert(#ns.PlanDeposit()==0)
assert(#ns.PlanDepositAll()==1)
local why=ns.BagReasons() assert(#why==1 and why[1].why:find("disenchant"))
-- Bound/locked copies never become mail/post/vendor candidates.
bound=true assert(#ns.PlanMail()==0 and #ns.PostList()==0 and #ns.VendorSellList()==0)
bound=false locked=true assert(#ns.PlanMail()==0 and #ns.PostList()==0 and #ns.VendorSellList()==0)
locked=false
ns.db.chars[alt].profs.Enchanting.skill=0
assert(#ns.PlanMail()==0 and ns.mailKept[id].why:find("no capable"))
assert(#ns.PostList()==0 and #ns.VendorSellList()==0)
ns.db.chars[alt].profs.Enchanting.skill=1
mine.profs.Enchanting={skill=1,max=75}
assert(#ns.PlanMail()==0 and ns.mailKept[id].why:find("disenchant here"))
mine.profs.Enchanting=nil
-- Clear-out and Withdraw All/Enchanting pull gear for actual mail or current disenchant.
BAGS[0]={} BAGS[6]={{id,1}}
assert(#ns.PlanClearOut()==1)
assert(#ns.PlanWithdraw("all")==1)
assert(#ns.PlanWithdraw("Enchanting")==1)
ns.db.settings.hold[id]=0
assert(#ns.PlanClearOut()==0 and #ns.PlanWithdraw("all")==0)
ns.db.settings.hold[id]=nil
ns.db.chars[alt].profs.Enchanting.skill=0
assert(#ns.PlanClearOut()==0 and ns.clearStays[id]:find("no capable"))
ns.db.chars[alt].profs.Enchanting.skill=1
BAGS[0]={{id,1}} BAGS[6]={}
-- High-value low/unknown DE gear remains postable after many expirations; never forced to vendor.
price=50000 value=40000 events(7)
assert(#ns.PlanMail()==0 and ns.SellPlan()[id])
assert(#ns.PostList()==1 and ns.SellWhere(id)=="ah" and #ns.VendorSellList()==0)
value=nil assert(#ns.PostList()==1)
bound=true assert(#ns.PostList()==0 and #ns.VendorSellList()==0)
bound=false locked=true assert(#ns.PostList()==0 and #ns.VendorSellList()==0)
locked=false
price=20000 assert(#ns.PlanMail()==1 and #ns.PostList()==0 and #ns.VendorSellList()==0)
events(2,true) assert(#ns.PlanMail()==0) -- unknown DE stays safe after reset
-- Actual non-supported rare/epic/high level eligibility still reaches the independent fallback.
local old=ns.DE_ITEMS[id]
q,ilvl=4,60 ns.DE_ITEMS[id]={4,4,60,1}
events(2) assert(verdict().action=="mail")
price=50000 assert(verdict().action=="sell")
ns.DE_ITEMS[id]=nil assert(verdict().action=="wait")
ns.DE_ITEMS[id]=old q,ilvl=2,22
''')
print('Disenchant threshold, protection, recipient, coverage and cross-planner assertions passed')
