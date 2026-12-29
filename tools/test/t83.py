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

function GetBuildInfo() return "1.60.1","71309","",16001 end
function UnitName() return "Pinky" end
local ns,id,alt=NS,2316,"Mr Smythe-Forever"
local mine=ns.db.chars[ns.charKey]
local originalInfo=ns.GetItemInfo
local quality,level,class,bind=2,22,4,2
ns.GetItemInfo=function(i)
 if i==id then return "Test BoE","item:"..id,quality,level,17,"Armor","Cloth",1,"INVTYPE_CHEST",0,408,class,1,bind end
 return originalInfo(i)
end
ns.db.settings.hold={} ns.db.settings.gearVeto={} ns.db.settings.mailSkip={}
ns.db.settings.mailTo={Enchanting="Stranger Person"}
ns.db.chars[alt].profs.Enchanting={skill=1,max=75}
mine.profs.Enchanting=nil
assert(next(ns.DE_OUTPUTS)==nil,"unverified output sets must never ship")
local prices,strikes=ns.Price,ns.Strikes
ns.Price=function() error("DE disposition must not read price") end
ns.Strikes=function() error("DE disposition must not read auction failures") end
local function v() return ns.DisenchantVerdict(id) end
assert(v().action=="mail" and v().key==alt and v().why:find("check its value first"))
mine.profs.Enchanting={skill=1,max=75} assert(v().action=="here")
mine.profs.Enchanting=nil
ns.db.chars[alt].profs.Enchanting.skill=0 assert(v().action=="wait" and v().why:find("own"))
ns.db.chars[alt].profs.Enchanting.skill=1
ns.db.settings.mailSkip[ns.CharMailName(alt):lower()]=true assert(v().action=="wait")
ns.db.settings.mailSkip={}
ns.db.settings.hold[id]=0 assert(v().action=="wait") ns.db.settings.hold[id]=nil
ns.DE_ITEMS[id][4]=50 assert(v().action=="wait") ns.DE_ITEMS[id][4]=1
bind=1 assert(v().action=="wait") bind=2
local data=ns.DE_ITEMS[id] ns.DE_ITEMS[id]=nil assert(v().action=="mail","gear missing from the snapshot still mails") ns.DE_ITEMS[id]=data
ns.DE_NO[id]=true assert(v().action=="wait") ns.DE_NO[id]=nil
level=23 assert(v().action=="mail") level=4 assert(v().action=="wait") level=22
local tool=ns.ToolKeep ns.ToolKeep=function(i) return i==id and 1 or nil end assert(v().action=="wait") ns.ToolKeep=tool
-- Every generated positive record reaches the same own-recipient policy, including rare/epic tiers.
local testInfo=ns.GetItemInfo
ns.GetItemInfo=function(i)
 local d=ns.DE_ITEMS[i]
 if d then return "Snapshot gear","item:"..i,d[2],d[3],1,"","",1,"INVTYPE_CHEST",0,1,d[1],1,2 end
 return originalInfo(i)
end
local total,qualities=0,{}
for item,d in pairs(ns.DE_ITEMS) do
 total=total+1 qualities[d[2]]=true
 local verdict=ns.DisenchantVerdict(item)
 assert(verdict and (verdict.action=="mail" or verdict.action=="wait"))
 if not ns.ToolKeep(item) and not ns.KeepDrink(item) then assert(verdict.action=="mail" and verdict.key==alt) end
end
assert(total==1140 and qualities[2] and qualities[3] and qualities[4])
ns.GetItemInfo=testInfo
ns.Price,ns.Strikes=prices,strikes
local bound,locked=false,false
BAGS={[0]={{id,1},{id,1}},[6]={}}
C_Container.GetContainerItemInfo=function(b,s)
 local x=BAGS[b] and BAGS[b][s]
 if x then return {itemID=x[1],stackCount=x[2],isBound=bound,isLocked=locked} end
end
local nextGuid=0
ItemLocation={CreateFromBagAndSlot=function(_,b,s) return {bag=b,slot=s} end}
C_Item.GetItemGUID=function(loc)
 local x=BAGS[loc.bag] and BAGS[loc.bag][loc.slot]
 if x then if not x.guid then nextGuid=nextGuid+1 x.guid="Item-test-"..nextGuid end return x.guid end
end
ns.BagList=function() return {0} end ns.BankList=function() return {6} end
ns.NumSlots=function(b) return BAGS[b] and #BAGS[b] or 0 end
ns.SlotItem=function(b,s) local x=BAGS[b] and BAGS[b][s]; if x then return x[1],x[2] end end
ns.ScanBags=function(quiet) if quiet~=nil then assert(quiet) end end
ns.ScanBank=function() end
ns.Changed=function() error("recursive refresh") end
local analysis={need={},surplus={},useful={},recipeMats={},relevant=function() return false end}
ns.Analyze=function() return analysis end
ns.BuildDemand=function() return {} end ns.AccountWants=function() return {} end
ns.GoldCrafts=function() return {} end ns.AccountUser=function() end
mine.recipes={Tailoring={list={[123]={out=id,mats={},name="Test"}}}}
local mails=ns.PlanMail()
assert(#mails==1 and #mails[1].items==2 and mails[1].key==alt)
assert(#ns.PostList()==0 and #ns.VendorSellList()==0 and ns.SellPlan()[id]==nil and ns.SellWhere(id)=="keep")
assert(#ns.PlanDeposit()==0 and #ns.PlanDepositAll()==2)
assert(#ns.BagReasons()==1)
ns.GearVeto(id,0,1,true)
assert(#ns.PlanMail()[1].items==1 and ns.PlanMail()[1].items[1].slot==2)
assert(#ns.PostList()==0 and #ns.VendorSellList()==0)
assert(ns.BagReasons()[1].why:find("unticked"))
ns.GearVeto(id,0,1,false)
bound=true assert(#ns.PlanMail()==0 and #ns.PostList()==0) bound=false
locked=true assert(#ns.PlanMail()==0 and #ns.PostList()==0) locked=false
BAGS[0]={} BAGS[6]={{id,1},{id,1}}
assert(#ns.PlanWithdraw("all")==2 and #ns.PlanWithdraw("Enchanting")==2 and #ns.PlanClearOut()==2)
ns.GearVeto(id,6,1,true) assert(#ns.PlanWithdraw("all")==1 and #ns.PlanClearOut()==1) ns.GearVeto(id,6,1,false)
BAGS[6]={} BAGS[0]={{id,1},{id,1}}
ns.SalesStore()[id]={ev={{1,"expired",1},{2,"expired",1},{3,"expired",1}}}
-- Friend path: no production output data means safe waiting, even with old whole-route wish lists.
ns.db.chars[alt].profs.Enchanting=nil
ns.db.settings.mailTo={}
local friend="Enchant Friend"
ns.db.friends={[friend]={t=time(),profs={Enchanting=30},want={Enchanting={[10940]=9999}}}}
assert(v().action=="mail" and v().friend==friend and v().why:find("check its value") and #ns.PostList()==0 and #ns.VendorSellList()==0)
quality=3 -- blues stay strict without an own enchanter; the green fallback is t106
assert(v().action=="wait" and #ns.PlanMail()==0)
-- Explicit synthetic COMPLETE possible-output set exercises future verified-data path, never shipped.
ns.DE_OUTPUTS[id]={{10940,6},{10998,3},{10978,1}}
local f=ns.db.friends[friend]
f.deNeed={t=time(),skill=30,items={[10940]=12,[10998]=6,[10978]=2}}
assert(v().action=="mail" and v().friend==friend)
local fm=ns.PlanMail() assert(#fm==1 and #fm[1].items==2)
f.deNeed.items[10998]=3
fm=ns.PlanMail() assert(#fm==1 and #fm[1].items==1)
f.deMailed={[10998]={n=3,t=time()}} assert(#ns.PlanMail()==0) f.deMailed=nil
f.mailed={[10998]={n=3,t=time()}} assert(#ns.PlanMail()==0) f.mailed=nil
f.deNeed.items[10998]=6
assert(#ns.PlanDisenchantMail(ns.Stacks({0}),{{to=friend,friend=friend,items={{id=10998,count=6}}}})==0)
f.deNeed.t=time()-ns.DE_NEED_AGE assert(v().action=="wait") f.deNeed.t=time()
f.t=time()-8*86400 assert(v().action=="wait") f.t=time()
f.deNeed.skill=31 assert(v().action=="wait") f.deNeed.skill=30
ns.db.settings.mailFriends=false assert(v().action=="wait") ns.db.settings.mailFriends=true
ns.db.settings.shareNeeds=false assert(v().action=="wait") ns.db.settings.shareNeeds=true
ns.db.settings.mailTo={Enchanting="Other Person"} assert(v().action=="wait") ns.db.settings.mailTo={}
ns.db.settings.mailSkip[friend:lower()]=true assert(v().action=="wait") ns.db.settings.mailSkip={}
ns.db.chars[alt].profs.Enchanting={skill=0,max=75} assert(v().action=="wait")
ns.db.chars[alt].profs.Enchanting.skill=1 assert(v().key==alt) -- own before capable friend
ns.db.chars[alt].profs.Enchanting=nil
quality=2
-- Demand comes only from fresh, known recipes that can currently give skill, net of owned stock.
mine.profs.Enchanting={skill=30,max=75}
mine.recipes.Enchanting={at=30,when=time(),list={
 [1]={diff=0,mats={{10940,2}}},[2]={diff=2,mats={{10998,1}}},
 [3]={diff=3,mats={{10978,9}}},[4]={diff=0,unlearned=true,mats={{16204,20}}}}}
local owned,ids=ns.Owned,ns.AllOwnedIDs
ns.Owned=function() return 0 end ns.AllOwnedIDs=function() return {} end
local need,sk=ns.CurrentEnchantNeeds(ns.charKey)
assert(sk==30 and need[10940]==6 and need[10998]==3 and need[10978]==nil and need[16204]==nil)
ns.Owned=function(i) return i==10940 and 4 or 0 end
assert(ns.CurrentEnchantNeeds(ns.charKey)[10940]==2)
mine.recipes.Enchanting.at=29 assert(ns.CurrentEnchantNeeds(ns.charKey)==nil) mine.recipes.Enchanting.at=30
mine.recipes.Enchanting.when=time()-ns.DE_NEED_AGE-1 assert(ns.CurrentEnchantNeeds(ns.charKey)==nil) mine.recipes.Enchanting.when=time()
mine.profs.Enchanting.max=30 assert(ns.CurrentEnchantNeeds(ns.charKey)==nil) mine.profs.Enchanting.max=75
ns.Owned,ns.AllOwnedIDs=owned,ids
-- New message decoder rejects stale/out-of-order snapshots and doesn't use W data as E.
local b36=ns._B36 local t=b36(time())
ns._OnNeeds("E:"..friend..":"..t..":"..b36(30)..":2/2:"..b36(10940)..",6;","GUILD","Other Sender")
assert(f.deNeed.items[10940]==12)
ns._OnNeeds("E:"..friend..":"..t..":"..b36(30)..":1/1:"..b36(10940)..",6;","GUILD","Other Sender")
f=ns.db.friends[friend] assert(f.deNeed.items[10940]==6 and f.deNeed.items[10998]==nil)
-- Actual dialog and send queue: per-copy veto, refresh, then attachment+SendMail.
ns.DE_OUTPUTS[id]=nil
mine.profs.Enchanting=nil ns.db.chars[alt].profs.Enchanting={skill=1,max=75}
BAGS[0]={{id,1},{id,1}} ns.db.settings.gearVeto={} ns.db.settings.mailConfirm=false
ns.UpdateMailPanel=function() end
MailFrame=CreateFrame("Frame") MailFrame:Show()
local sent,attached=0,{}
GetMoney=function() return 1000000 end
ClearSendMail=function() attached={} end
ClickSendMailItemButton=function(i) assert(CURSOR); attached[#attached+1]=CURSOR; CURSOR=nil end
GetSendMailItem=function(i) local x=attached[i]; if x then return 'gear',x[1],nil,x[2],2 end end
SendMail=function(to) sent=sent+1 assert(to==ns.CharMailName(alt)) end
geterrorhandler=function() return function(e) error(e) end end
local originalFrame=CreateFrame
CreateFrame=function(kind,...)
 local frame=originalFrame(kind,...)
 if kind=="ScrollFrame" then frame.ScrollBar=originalFrame("Frame") end
 return frame
end
ns.DoMail() assert(sent==0 and #CowCraftDialog.rows>=2,"gear must force preview even with mailconfirm off")
CowCraftDialog.rows[1].act._OnClick()
assert(ns.DisenchantVerdict(id,0,1).action=="wait")
ns.DoMail() -- refresh must preserve veto, never restore it
CowCraftDialog.ok._OnClick()
assert(sent==1 and #attached==1 and BAGS[0][1] and BAGS[0][2]==false,"only ticked copy may actually attach/send")
ns._MailEvent("MAIL_SEND_SUCCESS") ns.CloseMailWindows()
-- Changing hold/veto after review stops the actual queue, rather than substituting another copy.
BAGS[0]={{id,1},{id,1}} ns.db.settings.gearVeto={} attached={}
ns.DoMail() ns.GearVeto(id,0,1,true)
local before=sent CowCraftDialog.ok._OnClick()
assert(sent==before and #attached==0)
ns.CloseMailWindows()
assert(#ns.PostList()==0 and #ns.VendorSellList()==0)

quality=3
-- Actual friend delivery records possible material reservations, never guaranteed loot.
ns.db.chars[alt].profs.Enchanting=nil ns.db.settings.gearVeto={}
BAGS[0]={{id,1}}
ns.DE_OUTPUTS[id]={{10940,6},{10998,3},{10978,1}}
f=ns.db.friends[friend] f.t=time() f.profs.Enchanting=30
f.deNeed={t=time(),skill=30,items={[10940]=6,[10998]=3,[10978]=1}} f.deMailed=nil
SendMail=function(to) sent=sent+1 assert(to==friend) end
ns.DoMail() before=sent CowCraftDialog.ok._OnClick()
assert(sent==before+1 and #attached==1)
ns._MailEvent("MAIL_SEND_SUCCESS")
assert(f.deMailed[10940].n==6 and f.deMailed[10998].n==3 and f.deMailed[10978].n==1)
ns.CloseMailWindows()
BAGS[0]={{id,1}} assert(#ns.PlanMail()==0)
ns.DE_OUTPUTS[id]=nil

''')
print('Own-first conservative BoE, friend demand gates, cross-panel and actual preview/send veto assertions passed')
