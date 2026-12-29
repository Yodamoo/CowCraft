"""Greens outside the client snapshot (random-enchant drops) reach the enchanter, with a value reminder."""
import runpy,sys
from pathlib import Path
sys.argv=['t106'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;local axe=15233 -- Savage Axe: Forever ilvl 39 green BoE, <Random enchantment>, not in ItemSparse
GetBuildInfo=function()return '1.60.1','71309','',16001 end
assert(ns.DE_ITEMS[axe]==nil and ns.DE_NO[axe]==nil)
local mine=ns.me;ns.db.chars={[ns.charKey]=mine};mine.profs={};mine.recipes={};mine.bank={}
local priest='Own Enchanter-Forever'
ns.db.chars[priest]={name='Own Enchanter',profs={Enchanting={skill=55,max=75}},bags={},bank={},recipes={}}
ns.db.settings.hold={};ns.db.settings.gearVeto={};ns.db.settings.mailSkip={};ns.db.settings.mailTo={}
local q,lv,loc,class,sub,bind=2,39,'INVTYPE_WEAPONMAINHAND',2,0,2;local info=ns.GetItemInfo
ns.GetItemInfo=function(i)if i==axe then return 'Savage Axe','item:'..i,q,lv,34,'Weapon','Axe',1,loc,0,10476,class,sub,bind end;return info(i)end
local bound=false
C_Container.GetContainerItemInfo=function(b,s)local x=BAGS[b] and BAGS[b][s];if x then return {itemID=x[1],stackCount=x[2],isBound=bound,isLocked=false}end end
ItemLocation={CreateFromBagAndSlot=function(_,b,s)return {bag=b,slot=s}end}
C_Item.GetItemGUID=function(l)return 'guid'..l.bag..'-'..l.slot end
ns.BagList=function()return {0}end;ns.BankList=function()return {6}end
BAGS={[0]={{axe,1}},[6]={}};ns.ScanBags(true);ns.cache=nil
local tip={};C_TooltipInfo={GetBagItem=function()local l={};for i,t in ipairs(tip)do l[i]={leftText=t}end;return {lines=l}end}
local function v()return ns.DisenchantVerdict(axe,0,1)end
assert(v().action=='mail' and v().key==priest and v().why:find('check its value first'))
local m=ns.PlanMail();assert(#m==1 and m[1].key==priest and m[1].items[1].id==axe)
assert(#ns.PostList()==0 and #ns.VendorSellList()==0 and ns.SellWhere(axe)=='keep' and #ns.PlanDepositAll()==1)
-- the bank hands it over too
BAGS={[0]={},[6]={{axe,1}}};ns.ScanBags(true);ns.cache=nil
assert(#ns.PlanWithdraw('all')==1 and #ns.PlanClearOut()==1)
BAGS={[0]={{axe,1}},[6]={}};ns.ScanBags(true);ns.cache=nil
-- preview: value first, with and without an AH price; the piece can be skipped
MailFrame=CreateFrame('Frame');MailFrame:Show();ns.UpdateMailPanel=function()end;GetMoney=function()return 1000000 end
local d;ns.Dialog=function(x)d=x end;local price=ns.Price
ns.db.settings.mailConfirm=false
ns.Price=function(i)if i==axe then return 25000 end;return price(i)end;ns.DoMail()
assert(d.note:find('Check the value') and d.rows[1].cells[4]:find('AH about') and d.rows[1].cells[4]:find('vendor'))
ns.Price=function(i)if i==axe then return nil end;return price(i)end;ns.DoMail()
assert(d.rows[1].cells[4]:find('no AH price known'));ns.Price=price
d.rows[1].action.fn();assert(#ns.PlanMail()==0 and #ns.VendorSellList()==0 and d.rows[1].action.text=='Restore copy')
d.rows[1].action.fn();assert(#ns.PlanMail()==1)
-- what must stay home
local function wait()assert(v().action=='wait' and #ns.PlanMail()==0)end
bound=true;wait();bound=false;bind=1;wait();bind=2;lv=4;wait();lv=39;q=5;wait();q=4;wait();q=2
loc='INVTYPE_BODY';wait();loc='INVTYPE_WEAPONMAINHAND';sub=20;wait();sub=0
q=1;assert(v()==nil);q=2
ns.DE_NO[axe]=true;wait();ns.DE_NO[axe]=nil
-- no own enchanter: greens (not blues) go to a friend who enchants, leveling ones first
ns.db.chars[priest]=nil
local function f(sk,t)return {t=t or time(),profs={Enchanting=sk}}end
ns.db.friends={['Maxed Friend']=f(300),['Low Friend']=f(130),['Mid Friend']=f(200),['Stale Friend']=f(250,time()-30*86400),['Plain Friend']={t=time(),profs={Cooking=5}}}
assert(v().friend=='Mid Friend' and v().why:find('gives it away'));assert(#ns.PlanMail()==1)
q=3;wait();q=2
ns.db.settings.mailSkip['mid friend']=true;assert(v().friend=='Low Friend');ns.db.settings.mailSkip={}
ns.db.settings.mailFriends=false;wait();ns.db.settings.mailFriends=true;ns.db.settings.shareNeeds=false;wait();ns.db.settings.shareNeeds=true
ns.db.friends={};wait()
-- "Cannot be disenchanted" on the game's own tooltip wins
ns.db.chars[priest]={name='Own Enchanter',profs={Enchanting={skill=1,max=75}},bags={},bank={},recipes={}}
assert(v().action=='mail');ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
tip={'Savage Axe','Cannot be disenchanted'};wait()
''')
print('unlisted greens: own enchanter, friend fallback, value reminder, exclusions and cross-panel checks passed')
