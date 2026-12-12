"""Bank control clicks share explicit per-character focus with real withdrawal/shopping plans."""
import runpy
import sys
from pathlib import Path
sys.argv = ['t98']
sys.dont_write_bytecode = True
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS
GetBuildInfo=function() return '', '', '',16001 end
local key=ns.charKey
ns.db.chars={[key]=ns.me};ns.me.profs={Alchemy={skill=1,max=75},Cooking={skill=1,max=75},FirstAid={skill=1,max=75}}
ns.me.recipes={};ns.me.bags={};ns.me.bank={};ns.me.bankFocus=nil
ns.db.account.bank={};ns.db.friends={};ns.db.settings.mailTo={};ns.db.settings.buyProf={};ns.db.settings.lastProf={[key]='Cooking'}
ns.EASIEST_GUIDES={};ns.me.routes={};ns.CRAFT_GUIDES={}
for _,p in ipairs({'Alchemy','Cooking','FirstAid'}) do
 ns.me.routes[p]='tested'
 ns.CRAFT_GUIDES[p]={steps={{from=1,to=10,name=p..' one',crafts=2,mats={{765,2},{3371,1}}},{from=10,to=20,name=p..' two',crafts=3,mats={{2447,1}}}}}
 ns.SetStepsAhead(key,p,1)
end
BAGS={[0]={false,false,false,false},[6]={{765,4},{765,4},{765,4},{2447,3},{2447,3},false}}
ns.ScanBags(true)
local function event(e)
 for _,f in ipairs(FRAMES) do if rawget(f,'_events') and f._events[e] and f._OnEvent then f._OnEvent(f,e) end end
end
event('BANKFRAME_OPENED');ns.ScanBank();ns.UpdateBankPanel()
local panel=CowCraftBankPanel;assert(panel and panel:IsShown())
local function button(p) for _,b in ipairs(panel.wbtns) do if b.prof==p then return b end end;error(p) end
local function click(p) local b=button(p);b._OnClick(b,'LeftButton') end
local preview,dialogs,moves=nil,0,0
ns.Dialog=function(d) preview=d;dialogs=dialogs+1 end
local pickup=C_Container.PickupContainerItem
C_Container.PickupContainerItem=function(...) moves=moves+1;return pickup(...) end
-- Legacy nil means all, and is shown as all selected. Ordinary clicks now toggle.
assert(button('Alchemy')._text:find('%[%+%]'))
click('Cooking');click('FirstAid')
assert(ns.BankFocus().Alchemy and not ns.BankFocus().Cooking and dialogs==0 and moves==0)
assert(ns.BuyProf()=='Alchemy' and ns.BuyFocus().Alchemy and not ns.BuyFocus().Cooking)
GetMerchantNumItems=function() return 1 end;GetMerchantItemID=function() return 3371 end
GetMerchantItemInfo=function() return 'Empty Vial',nil,10,1,-1,true,nil,false end
GetMerchantItemMaxStack=function() return 20 end
event('MERCHANT_SHOW');local reagents=ns.PlanReagents();assert(#reagents==1 and reagents[1].lots==2,'vendor focus follows Alchemy only')
local function qty(list,id) local n=0;for _,e in ipairs(list) do if e.id==id then n=n+(e.count or e.need or 0) end end;return n end
assert(qty(ns.AHBuyList(false),765)==0,'bank stock already covers only Alchemy')
ns.me.bank={};assert(qty(ns.AHBuyList(false),765)==4,'only Alchemy shopping demand, not other current professions')
ns.ScanBank()
panel.withdraw._OnClick();assert(preview and preview.onAccept and moves==0,'withdraw click opens preview only')
assert(qty(ns.PlanWithdraw(ns.BankFocus()),765)==4)
-- Empty stays empty, including reopen/refresh and last-prof fallback.
click('Alchemy');assert(next(ns.BankFocus())==nil and not panel.withdraw._enabled)
assert(next(ns.BuyFocus())==nil and ns.BuyProf()==nil and #ns.AHBuyList(false)==0)
assert(ns.BuyProfLabel()=='no professions selected' and #ns.PlanWithdraw()==0 and #ns.PlanReagents()==0)
ns.EnsureAHPanel();ns.UpdateBuy();assert(ns._BuyUI.prof._text=='For: none' and ns._BuyUI.info._text:find('No professions selected'),'AH explicitly shows empty active work')
ns.CycleBuyProf();assert(ns.BuyProf()=='Alchemy','AH explicit override stays available')
click('Alchemy');click('Alchemy');assert(next(ns.BuyFocus())==nil,'new bank choice clears AH override')
local old=dialogs;panel.withdraw._OnClick();assert(dialogs==old and moves==0)
event('BANKFRAME_CLOSED');event('BANKFRAME_OPENED');ns.UpdateBankPanel()
assert(next(ns.BankFocus())==nil and not panel.withdraw._enabled)
-- Per-profession arrows and overlap combine in one real plan, stock counted once.
click('Alchemy');click('Cooking');button('Cooking').stepper.more._OnClick()
assert(ns.StepsAhead(key,'Alchemy')==1 and ns.StepsAhead(key,'Cooking')==2 and dialogs==old)
local plan=ns.PlanWithdraw(ns.BankFocus())
assert(qty(plan,765)==8 and qty(plan,2447)==3,'two professions sum shared input, Cooking alone adds next-step input')
panel.withdraw._OnClick();assert(preview.title=='Withdraw for selected professions' and preview.note:find('Cooking') and moves==0)
local accept=preview.onAccept;click('Cooking');accept();assert(moves==0,'stale selection stops reviewed action')
panel.withdraw._OnClick();button('Alchemy').stepper.more._OnClick();preview.onAccept();assert(moves==0,'stale step count stops action')
panel.withdraw._OnClick();ns.charKey='Different-Forever';preview.onAccept();assert(moves==0,'changed acting character stops action');ns.charKey=key
panel.withdraw._OnClick();event('BANKFRAME_CLOSED');preview.onAccept();assert(moves==0,'closed bank stops action')
event('BANKFRAME_OPENED');ns.UpdateBankPanel()
-- Select all is selection-only; Clear out and both Deposit actions remain explicit previews.
old=dialogs;click('all');assert(dialogs==old and moves==0 and ns.BankFocus().FirstAid)
local calls={};local dc=ns.DoClearOut
ns.DoClearOut=function() calls.clear=true end;click('clear');assert(calls.clear)
ns.DoClearOut=dc
-- Actual Deposit buttons keep their original callbacks; no movement before confirmation.
BAGS[0][4]={2447,1};ns.ScanBags(true)
panel.dep._OnClick();assert(moves==0);panel.depAll._OnClick();assert(preview.title=='Deposit all mats' and moves==0)
-- Selection belongs to the acting character. Existing explicit selections migrate unchanged.
local other='Other-Forever';ns.db.chars[other]={name='Other',profs={Alchemy={skill=1,max=75}},bankFocus={},bags={},bank={},recipes={},routes={Alchemy='tested'}}
ns.charKey=other;ns.UpdateBankPanel();assert(next(ns.BankFocus())==nil and not panel.withdraw._enabled)
click('Alchemy');assert(ns.BankFocus().Alchemy)
ns.charKey=key;ns.UpdateBankPanel();assert(ns.BankFocus().Cooking and ns.BankFocus().FirstAid)
BAGS[0][4]=false;ns.ScanBags(true)
-- Successful verified selection action actually moves after preview confirmation.
click('Cooking');click('FirstAid');ns.SetStepsAhead(key,'Alchemy',1);ns.UpdateBankPanel()
panel.withdraw._OnClick();preview.onAccept();assert(moves==2 and BAGS[0][1][1]==765)
-- A queue must stop if selection changes before the next stack.
event('BANKFRAME_CLOSED');PENDING={};event('BANKFRAME_OPENED');ns.UpdateBankPanel();click('Cooking');click('FirstAid');ns.SetStepsAhead(key,'Cooking',1)
panel.withdraw._OnClick();preview.onAccept();local before=moves;click('Cooking')
local pending=PENDING;PENDING={};for _,fn in ipairs(pending) do fn() end
assert(moves==before,'queued move stops when selection changes')
-- Every supported crafting profession uses the same toggle contract.
local supported=0
for _,p in ipairs(ns.PROF_ORDER) do
 ns.CRAFT_GUIDES[p]=ns.CRAFT_GUIDES[p] or {steps={}}
 ns.me.profs[p]={skill=1,max=75};ns.me.routes[p]='tested'
end
ns.me.bankFocus={};ns.UpdateBankPanel();old=dialogs
for _,p in ipairs(ns.MyCraftProfs()) do
 supported=supported+1;click(p);assert(ns.BankFocus()[p]);click(p);assert(not ns.BankFocus()[p])
end
assert(supported>=8 and dialogs==old and moves==before,'all supported buttons are selection only')
-- Unknown/stale profession names cannot revive a removed profession or empty intent.
ns.me.bankFocus={ObsoleteProfession=true};ns.UpdateBankPanel();assert(next(ns.BankFocus())==nil)

''')
print('bank toggles, empty persistence, per-prof steps/overlap, shopping focus, preview/stale/closed/queued guards and character intent passed')
