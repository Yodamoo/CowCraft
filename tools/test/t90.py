"""Economic alternatives, price observation age, shared shopping and invoice identity."""
import sys,runpy
from pathlib import Path
sys.argv=['t90'];sys.dont_write_bytecode=True
def case(src):
    lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
    lua.execute(r'''
function findLocal(root,wanted,seen)
 seen=seen or {};if type(root)~='function' or seen[root] then return end;seen[root]=true
 for i=1,100 do local n,v=debug.getupvalue(root,i);if not n then break end;if n==wanted then return v,root,i end end
 for i=1,100 do local n,v=debug.getupvalue(root,i);if not n then break end;if type(v)=='function' then local a,b,c=findLocal(v,wanted,seen);if a then return a,b,c end end end
end
GetBuildInfo=function() return '', '', '',16001 end
''');lua.execute(src)
case(r'''
local ns=NS;TSM_API=nil;Auctionator=nil
local record=findLocal(ns._ScanEvent,'Record');assert(record)
ns.AHStore()[765]={m=10000,t=time()-10*86400,q=20,n=1};record(765,{})
local p,age=ns.OwnPrice(765);assert(p==10000 and age>=10*86400 and not ns.PriceFresh(765),'empty search cannot renew observed price')
assert(ns.AHStore()[765].searchAt==time())
''')
case(r'''
local ns=NS;local advice=findLocal(ns.Analyze,'SellAdvice');assert(advice)
ns.Price=function(id) return id==765 and 100 or 200 end;ns.VendorPrice=function(id) return id==765 and 1000 or 1 end;ns.DepositPer=function() return 0 end;ns.Demand=function() return nil end
local a=advice(765,1,{[765]={{key=ns.charKey,prof='Alchemy',rid=999,qty=1,ready=true,rec={out=3385,made=1,mats={{765,1}}}}}},{value={},spare={},held={}})
assert(a.kind=='vendor' and not a.craft,'190c craft must not beat 1000c vendor disposal')
assert(ns.RecipeMatCost({{765,1}})>=1000,'other consumed materials retain vendor opportunity')
''')
case(r'''
local ns=NS;ns.db.chars={[ns.charKey]=ns.me};ns.me.profs={Tailoring={skill=1,max=75}};ns.me.bags={[2589]=20};ns.me.bank={};ns.me.routes={Tailoring='tested'};ns.db.account.bank={}
ns.CRAFT_GUIDES.Tailoring={steps={{from=1,to=10,name='Test',crafts=10,mats={{2996,1}}}}};ns.EASIEST_GUIDES={}
ns.me.recipes={Tailoring={at=1,when=time(),list={[2963]={name='Bolt of Linen Cloth',out=2996,made=1,mats={{2589,2}},diff=0}}}}
assert(#ns.ShoppingPlan(ns.charKey,false,'Tailoring')==0 and #ns.AHBuyList(false,'Tailoring')==0)
BAGS={[0]={{2589,20}}};ns.ScanBags(true)
assert(ns.SafeProfitCount({{2589,1}},20)==0,'current learned conversion ingredients cannot be spent on unrelated profit')
local allocation=ns.MaterialAllocation(2589);assert(allocation.now==20 and allocation.free==0 and next(allocation.owners),'converted demand and producer attribution visible')
local called=0;Auctionator.API.v1.CreateShoppingList=function() called=called+1 end;ns.SendToAuctionator(ns.charKey,'Tailoring',false);assert(called==0,'optional export must use same covered conversion plan')
local alt='Audit-Other';ns.db.chars[alt]={name='Audit Other',profs={Tailoring={skill=1,max=75}},bags={},bank={},recipes={},routes={Tailoring='tested'}}
assert(#ns.ShoppingPlan(alt,false,'Tailoring')==1,'alt cannot borrow logged-in character learned capability')
''')
case(r'''
local ns=NS;local clock=2000000000;time=function() return clock end
local n=2;local expiration=clock+29*86400
GetInboxNumItems=function() return n end
GetInboxHeaderInfo=function() return nil,nil,'Auction House','Auction successful: Silverleaf',1900,nil,(expiration-clock)/86400 end
GetInboxInvoiceInfo=function() return 'seller','Silverleaf',nil,0,2000,nil,nil,nil,nil,nil,20 end
ns.db.mailSeen={};ns.db.invoiceReceipts={};ns.db.sales={}
ns.ReadAuctionMail();assert(ns.SalesStore()[765].sold==40)
clock=clock+3599;ns.ReadAuctionMail();assert(ns.SalesStore()[765].sold==40,'time boundary/reread cannot duplicate')
n=1;ns.ReadAuctionMail();n=2;ns.ReadAuctionMail();assert(ns.SalesStore()[765].sold==40,'removed/reordered rows cannot recount')
n=3;ns.ReadAuctionMail();assert(ns.SalesStore()[765].sold==60,'new identical multiplicity counted once')
AUCTION_EXPIRED_MAIL_SUBJECT='Auction expired: %s';GetInboxHeaderInfo=function() return nil,nil,'Auction House','Auction expired: Silverleaf',0,nil,(expiration-clock)/86400 end
GetInboxInvoiceInfo=function() return nil end;GetInboxItem=function() return 'Silverleaf',765,nil,20 end
n=2;ns.ReadAuctionMail();ns.ReadAuctionMail();assert(ns.SalesStore()[765].expired==40,'identical expired invoices count separately, reread once')
''')
case(r'''
local ns=NS;ns.db.settings.hold={[765]=0};ns.db.chars={[ns.charKey]=ns.me};ns.me.bank={};ns.me.profs={Alchemy={skill=152,max=225}};ns.me.recipes={};ns.db.account.bank={}
C_Item.GetItemCount=function(id) return id==765 and 20 or 0 end
C_TradeSkillUI.GetAllRecipeIDs=function() return {3173} end
C_TradeSkillUI.GetRecipeSchematic=function() return {outputItemID=3385,quantityMin=1,quantityMax=1,reagentSlotSchematics={{reagents={{itemID=765}},quantityRequired=1}}} end
ns.ScanRecipes() -- a full rescan (/cc scan) drops the recipe data remembered for the session
local collect=findLocal(ns.RefreshCraftPanel,'Collect');local _,_,skills,gold=collect()
assert(#gold==1 and gold[1].physical==20 and gold[1].can==0 and gold[1].protection,'held stock not recommended as profit')
assert(#skills>0 and skills[1].can==20,'manual/skill-up physical crafting remains separate')
local make=CreateFrame;CreateFrame=function(kind,...) local f=make(kind,...);if kind=='ScrollFrame' then f.ScrollBar=make('Frame') end;return f end
local before=ns.db.settings.selling;ns.ShowSettings();assert(ns.db.settings.selling==before,'opening settings does not change preferences')
''')
print('price/search age, vendor opportunity, target-aware shopping, invoice multiplicity and crafting intent passed')
