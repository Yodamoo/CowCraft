"""Real mailbox summary/details controls and bound-copy bank classification."""
import runpy,sys
from pathlib import Path
sys.argv=['t92'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS
MailFrame=CreateFrame('Frame');MailFrame:Show();ns.MakeDockable=function() return CreateFrame('Frame') end;ns.MakeScalable=function() end;ns.AttachTo=function() end;ns.DockPanel=function() end
local plan={{to='A Very Long Forever Surname',items={{id=765,count=20,why='Current herbs'}}},{to='Another Full Name',items={{id=2447,count=5,why='Friend request'}}}}
ns.PlanMail=function() return plan end;ns.mailKept={};ns.db.friends={};ns.mailNoSurname={}
for i=1,50 do ns.mailKept[900000+i]={n=1,why='Detailed protected gear reason '..i};ns.db.friends['Full Friend '..i]={t=time(),requests={}} end
ns.db.friends['Full Friend 1'].requests={[1]={out=2447,qty=2,t=time()-86400}}
for _,f in ipairs(FRAMES) do if rawget(f,"_events") and f._events.MAIL_SHOW then f._OnEvent(f,'MAIL_SHOW') end end
ns.UpdateMailPanel();local panel=CowCraftMailPanel
assert(panel.status._text:find('Ready') and panel.info._text:find('2 mail') and panel.info._text:find('25 items'))
assert(#panel.info._text<200 and not panel.info._text:find('Full Friend') and not panel.info._text:find('Detailed protected'),'roster and gear count cannot grow the compact summary')
local dialog;ns.Dialog=function(d) dialog=d end
panel.details._OnClick();assert(dialog and #dialog.rows==103,'all planned, roster, request and keep reasons remain accessible')
local found=false;for _,r in ipairs(dialog.rows) do if r.cells[3]=='A Very Long Forever Surname' then found=true end;assert(not r.action,'details is read-only') end;assert(found)
local clicks=0;ns.DoMail=function() clicks=clicks+1 end;panel.send._OnClick();assert(clicks==1,'same preview entry point')
plan={};ns.UpdateMailPanel();assert(panel.status._text=='Nothing ready to send')
ns.PlanMail=function() error('private detail') end;ns.UpdateMailPanel();assert(panel.send._enabled==false and panel.info._text:find('failed'),'important plan failures stay visible')
''')
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;GetBuildInfo=function() return '','','',16001 end
local id=10042;local info,instant=ns.GetItemInfo,ns.GetItemInfoInstant;local bound,locked,metadata=true,false,true
ns.GetItemInfo=function(x) if x==id and metadata then return "Enchanter's Cowl",'item:'..id,2,45,0,'Armor','Cloth',1,'INVTYPE_HEAD',0,100,4,1,2 end;if x==id then return nil end;return info(x) end
ns.GetItemInfoInstant=function(x) if x==id then return x,'','','',0,4,1 end;return instant(x) end
C_Container.GetContainerItemInfo=function(b,s) local x=BAGS[b] and BAGS[b][s];if x then local isBound=bound;if x.bound~=nil then isBound=x.bound end;return {itemID=x[1],stackCount=x[2],isBound=isBound,isLocked=locked} end end
ns.db.chars={[ns.charKey]=ns.me,Alt={name='Own Enchanter',profs={Enchanting={skill=300,max=300}},bags={},bank={},recipes={}}}
ns.me.profs={Alchemy={skill=150,max=225}};ns.me.recipes={};ns.me.bank={};ns.db.account.bank={};ns.db.friends={};ns.db.settings.mailTo={};ns.db.settings.hold={};ns.db.settings.gearVeto={};ns.db.settings.noDeposit={}
BAGS={[0]={{id,1},{765,20}},[6]={}};ns.ScanBags(true);ns.ITEM_NAMES[id]='Catalog name only'
local function contains(list) for _,m in ipairs(list) do if m.id==id then return true end end return false end
assert(not ns.IsMaterialItem(id),'catalog output/name is not an ordinary material')
assert(not contains(ns.PlanDeposit()) and not contains(ns.PlanDepositAll()),'bound gear on non-enchanter never banks despite capable alt')
assert(ns.DisenchantVerdict(id,0,1).action=='wait' and not ns.DisenchantVerdict(id,0,1).bank)
assert(not contains(ns.PostList()) and not contains(ns.VendorSellList()))
for _,m in ipairs(ns.PlanMail()) do assert(not contains(m.items)) end
local reason;for _,r in ipairs(ns.BagReasons()) do if r.id==id then reason=r.why end end;assert(reason and reason:find('manually at a vendor'))
assert(#ns.PlanDepositAll()>=1,'real materials remain bankable')
ns.me.profs.Enchanting={skill=1,max=75};ns.cache=nil
assert(ns.DisenchantVerdict(id,0,1).action=='here' and contains(ns.PlanDepositAll()) and not contains(ns.PlanDeposit()),'capable current enchanter keeps local work; deliberate all banks it')
ns.me.profs.Enchanting=nil;bound=false;ns.cache=nil
assert(ns.DisenchantVerdict(id,0,1).action=='mail' and contains(ns.PlanDepositAll()),'unbound verified own-alt route preserved')
-- Same item ID in distinct physical bound/unbound copies must not share eligibility.
BAGS[0]={{id,1,bound=true},{id,1,bound=false}};bound=false;ns.ScanBags(true);ns.cache=nil
local dep=ns.PlanDepositAll();local count=0;for _,m in ipairs(dep) do if m.id==id then count=count+1;assert(m.from.slot==2) end end;assert(count==1)
BAGS[0]={{id,1},{765,20}};ns.ScanBags(true);ns.cache=nil
bound=true;ns.db.settings.hold[id]=0;ns.cache=nil;assert(not contains(ns.PlanDeposit()) and not contains(ns.PlanDepositAll()))
ns.db.settings.hold={};locked=true;assert(not contains(ns.PlanDepositAll()));locked=false;metadata=false;assert(not contains(ns.PlanDepositAll()),'unknown metadata stays safe')
ns.DE_ITEMS[id]=nil;ns.GetItemInfoInstant=function(x) if x==id then return nil end;return instant(x) end;ns.cache=nil
assert(not ns.IsMaterialItem(id) and not contains(ns.PlanDepositAll()),'catalog name alone cannot bank an unknown item type')
''')
print('compact mailbox details/actions and bound gear current/alt capability banking passed')
