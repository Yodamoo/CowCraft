"""Mail client readback lifecycle: actual controls, split bundles, native tuples and bounded safety."""
import runpy
import sys
from pathlib import Path
sys.argv = ['t99']
sys.dont_write_bytecode = True

setup = r'''
local ns=NS;TSM_API=nil;Auctionator=nil
NOTICES={};local say=ns.say;ns.say=function(t)NOTICES[#NOTICES+1]=t;say(t)end
GetBuildInfo=function()return '', '', '',16001 end
NOW=0;local epoch=time();time=function()return epoch+math.floor(NOW)end;GetTime=function()return NOW end
TIMERS={};PENDING={}
C_Timer.After=function(delay,fn)TIMERS[#TIMERS+1]={at=NOW+delay,fn=fn}end
C_Timer.NewTimer=function(delay,fn)local t={at=NOW+delay,fn=fn};TIMERS[#TIMERS+1]=t;return {Cancel=function()t.cancel=true end}end
function pump(dt)
 local untilTime=NOW+dt
 for j=1,2000 do
  local first,k
  for i,t in ipairs(TIMERS)do if not first or t.at<first.at then first,k=t,i end end
  if not first or first.at>untilTime then NOW=untilTime;return end
  table.remove(TIMERS,k);NOW=first.at;if not first.cancel then first.fn()end
 end
 error('timer avalanche')
end
ns.db.chars={[ns.charKey]=ns.me};ns.me.profs={};ns.me.recipes={};ns.me.bank={};ns.db.account.bank={}
ns.db.settings.mailTo={};ns.db.settings.hold={};ns.db.settings.mailSkip={};ns.db.settings.mailFriends=true;ns.db.settings.mailConfirm=true
ns.db.settings.selling=nil;ns.db.friends={};ns.EASIEST_GUIDES={}
local bertha='Audit Recipient-Forever'
-- Synthetic guide quantities model the reported bundle; no fabricated shipped recipe facts.
ns.CRAFT_GUIDES.FirstAid={steps={{from=1,to=10,name='Fixture',crafts=1,mats={{2450,5},{4232,1},{3173,2}}}}}
ns.db.chars[bertha]={name='Audit Recipient',level=40,class='WARRIOR',profs={FirstAid={skill=1,max=75}},routes={FirstAid='tested'},bags={},bank={},recipes={}}
ns.db.friends={
 ['Audit Other']={t=time(),profs={FirstAid=1},want={FirstAid={[2450]=1}}},
 ['Audit Leather']={t=time(),profs={Leatherworking=1},want={Leatherworking={[2318]=3}}},
 ['Audit Alchemist']={t=time(),profs={Alchemy=1},want={Alchemy={[3820]=7,[765]=7,[2452]=6}}},
 ['Audit Mage']={t=time(),class='MAGE',level=40,profs={MageLevel=40},want={}},
}
for id,name in pairs({[2450]='Briarthorn',[4232]='Medium Hide',[3173]='Bear Meat',[2318]='Light Hide',[2452]='Swiftthistle',[215257]='Known mage scroll'})do ITEMS[id]={name,1,1}end
BAGS={[0]={{2450,6},{4232,1},{3173,2},{215257,1},{2318,3},{3820,7},{765,7},{2452,6},false,false,false,false}}
ns.ScanBags(true);ns.cache=nil
MailFrame=CreateFrame('Frame');MailFrame:Show();SendMailFrame=nil
SendMailNameEditBox=CreateFrame('EditBox');SendMailNameEditBox.GetText=function(self)return self._text or ''end
SendMailSubjectEditBox=CreateFrame('EditBox')
GetSendMailMoney=function()return MONEY or 0 end;GetSendMailCOD=function()return COD or 0 end
SetSendMailMoney=function(n)MONEY=n end;SetSendMailCOD=function(n)COD=n end
GetMoney=function()return 1000000 end
ns.UpdateMailPanel=function()end
DIALOG=nil;ns.Dialog=function(d)DIALOG=d end
local info=C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo=function(b,s)assert(type(b)=='number' and type(s)=='number');return info(b,s)end
C_Container.GetContainerItemLink=function(b,s)local id=ns.SlotItem(b,s);return id and ('item:'..id..':0')end
SPLIT_LAG=0
local pickup=C_Container.PickupContainerItem
C_Container.SplitContainerItem=function(b,s,n)local x=BAGS[b][s];assert(x and x[2]>n);CURSOR={x[1],n};x[2]=x[2]-n;SPLIT_CURSOR=true end
C_Container.PickupContainerItem=function(b,s)
 if SPLIT_CURSOR and CURSOR and SPLIT_LAG>0 then
  local x=CURSOR;CURSOR=nil;SPLIT_CURSOR=false;C_Timer.After(SPLIT_LAG,function()BAGS[b][s]=x;NS._MailEvent('BAG_UPDATE_DELAYED')end)
 else SPLIT_CURSOR=false;pickup(b,s)end
end
ns.GetFree=function()for i=1,12 do if not BAGS[0][i]then return 0,i end end end
ACK_LAG=.05;ATTACHED={};VISIBLE={};SENDS={};CLEARS=0;SHAPE='modern';LAG=.25;HIDE=false;LINKS=true;BLOCK=false;PERMIT=false
HasSendMailItem=function(i)return ATTACHED[i]~=nil end
GetSendMailItemLink=function(i)local x=VISIBLE[i];if LINKS and x then return 'item:'..x[1]..':0' end end
GetSendMailItem=function(i)
 local x=VISIBLE[i];if HIDE or not x then return end
 if SHAPE=='legacy' then return 'Material',134183,x[2],1 end
 if SHAPE=='partial' then return 'Material',x[1],134183,nil,1 end
 return 'Material',x[1],134183,x[2],1
end
ClickSendMailItemButton=function(i)
 assert(not ATTACHED[i] and CURSOR);local x=CURSOR;CURSOR=nil;ATTACHED[i]=x
 if PLACEHOOK then PLACEHOOK(i,x)end
 C_Timer.After(LAG,function()if ATTACHED[i]==x then VISIBLE[i]=x;if VISIBLEHOOK then VISIBLEHOOK(i,x)end;ns._MailEvent('MAIL_SEND_INFO_UPDATE')end end)
end
ClearSendMail=function()
 CLEARS=CLEARS+1
 for _,x in pairs(ATTACHED)do local b,s=ns.GetFree();assert(b,'room to return owned attachments');BAGS[b][s]=x end
 ATTACHED={};VISIBLE={};ns._MailEvent('MAIL_SEND_INFO_UPDATE')
end
ERRORS={};geterrorhandler=function()return function(e)ERRORS[#ERRORS+1]=e end end
SendMail=function(to)
 if BLOCK and not PERMIT then error('fixture protected SendMail needs a player click')end
 assert(NS.CommTidy(to):lower()==NS.CommTidy(SendMailNameEditBox:GetText()):lower(),'native API receives reviewed full recipient')
 local row={to=to,items={}};for i,x in pairs(ATTACHED)do assert(VISIBLE[i]==x);row.items[x[1]]=(row.items[x[1]]or 0)+x[2]end
 SENDS[#SENDS+1]=row
 C_Timer.After(ACK_LAG,function()ATTACHED={};VISIBLE={};ns._MailEvent('MAIL_SEND_SUCCESS')end)
end
function start()ns.DoMail();assert(DIALOG and DIALOG.onAccept);DIALOG.onAccept()end
function qty(name,id)local n=0;for _,s in ipairs(SENDS)do if s.to==name then n=n+(s.items[id]or 0)end end;return n end
'''

def case(src):
    lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
    lua.execute(setup + src)

case(r'''
local ns=NS;local plan=ns.PlanMail();assert(#plan==5 and plan[1].to=='Audit Recipient' and #plan[1].items==3)
local stacks,total=0,0;for _,m in ipairs(plan)do for _,it in ipairs(m.items)do stacks=stacks+1;total=total+it.count end end
assert(stacks==9 and total==33,'reported bundle size fixture')
start();assert(#SENDS==0,'first mail waits for real attachment data')
for i=1,100 do ns._MailEvent('MAIL_SEND_INFO_UPDATE')end
ns._MailEvent('MAIL_SEND_SUCCESS');assert(#SENDS==0,'unrelated early success is ignored')
pump(10)
assert(#SENDS==5,'all five first/subsequent mails succeed without an optional integration')
assert(qty('Audit Recipient',2450)==5 and qty('Audit Recipient',4232)==1 and qty('Audit Recipient',3173)==2)
assert(qty('Audit Other',2450)==1 and qty('Audit Mage',215257)==1 and qty('Audit Leather',2318)==3)
assert(qty('Audit Alchemist',3820)==7 and qty('Audit Alchemist',765)==7 and qty('Audit Alchemist',2452)==6)
assert(ns.db.friends['Audit Other'].mailed[2450].n==1 and ns.db.friends['Audit Alchemist'].mailed[765].n==7)
ns._MailEvent('MAIL_SEND_SUCCESS');pump(1);assert(#SENDS==5 and ns.db.friends['Audit Other'].mailed[2450].n==1,'duplicate success cannot double count or loop')
''')
case(r'''
SHAPE='legacy';start();pump(10);assert(#SENDS==5,'link-backed four-return API is read without treating texture/quality as item/count')
''')
case(r'''
SHAPE='partial';start();pump(1);assert(#SENDS==0)
SHAPE='modern';NS._MailEvent('MAIL_SEND_INFO_UPDATE');pump(10);assert(#SENDS==5,'partially cached data waits and resumes once verified')
''')
case(r'''
SHAPE='legacy';LINKS=false;start();pump(10);assert(#SENDS==0 and CLEARS==0 and next(ATTACHED),'missing independent legacy identity fails closed and leaves draft alone')
''')
case(r'''
VISIBLEHOOK=function(i,x)x[2]=x[2]+1 end;start();pump(10)
assert(#SENDS==0 and CLEARS==0 and next(ATTACHED),'known quantity mismatch is not a readiness retry or auto-clear')
local found=false;for _,s in ipairs(NOTICES)do if type(s)=='string' and s:find('expected item 2450 x5',1,true)then found=true end end;assert(found,'bounded actual-versus-expected diagnostic')
''')
case(r'''
PLACEHOOK=function()ATTACHED[12]={2447,1};VISIBLE[12]=ATTACHED[12]end
start();pump(10);assert(#SENDS==0 and CLEARS==0 and ATTACHED[12],'never clear a manual/unexpected attachment')
''')
case(r'''
ATTACHED[1]={2447,2};VISIBLE[1]=ATTACHED[1];start();pump(10)
assert(#SENDS==0 and CLEARS==0 and ATTACHED[1][2]==2,'existing manual draft is refused before any pickup/clear')
''')
case(r'''
HIDE=true;start();pump(12);assert(#SENDS==0 and CLEARS==0 and next(ATTACHED))
local n=#TIMERS;pump(20);assert(#SENDS==0 and #TIMERS<=n,'timeout cannot send or leave unbounded retries')
''')
case(r'''
start();pump(.2);NS.CloseMailWindows();pump(10);assert(#SENDS==0,'closure invalidates late split/attach callbacks')
-- Old callbacks cannot attach into a new run/draft.
ATTACHED={};VISIBLE={};BAGS[0]={{2450,6},{4232,1},{3173,2},false,false,false,false,false,false,false,false,false};NS.ScanBags(true)
start();pump(10);assert(#SENDS==2 and qty('Audit Recipient',2450)==5 and qty('Audit Other',2450)==1)
''')
case(r'''
start();pump(.2);NS._MailEvent('PLAYER_REGEN_DISABLED');pump(10);assert(#SENDS==0,'combat cancels waiting')
''')
case(r'''
VISIBLEHOOK=function(i)if i==3 then SendMailNameEditBox:SetText('Different Recipient')end end
start();pump(10);assert(#SENDS==0 and CLEARS==0,'edited recipient never silently overwritten or sent')
''')
case(r'''
VISIBLEHOOK=function(i)if i==3 then NS.db.settings.hold[2450]=0 end end
start();pump(10);assert(#SENDS==0,'new hold while waiting still checked by final real material planner')
''')
case(r'''
BLOCK=true;start();pump(2);assert(#SENDS==0 and #ERRORS==1,'original protected error stays visible; no automatic retry')
assert(not NS.db.friends['Audit Other'].mailed,'no ledger update before actual success')
PERMIT=true;for i=1,15 do NS._ClickSend();pump(.9)end
assert(#SENDS==5,'one player click per remaining ready mail can complete protected fallback')
''')
case(r'''
start();pump(.2);NS._MailEvent('MAIL_FAILED');pump(10)
assert(#SENDS==0 and not NS.db.friends['Audit Other'].mailed,'failed mail never credits delivery')
''')
case(r'''
SPLIT_LAG=.4;start();pump(10);assert(#SENDS==5,'delayed destination of split is verified before pickup/attachment')
''')
case(r'''
VISIBLEHOOK=function(i,x)x[1]=2447 end;start();pump(10);assert(#SENDS==0 and CLEARS==0,'wrong actual item never sends or auto-clears')
''')
case(r'''
local item=GetSendMailItem;GetSendMailItem=function(i)local x=VISIBLE[i];if x then return 'Material',999,134183,x[2],1 end;return item(i)end
start();pump(10);assert(#SENDS==0 and CLEARS==0,'API id/link conflict is a real mismatch')
''')
case(r'''
ClickSendMailItemButton=function()end;start();pump(10);assert(#SENDS==0 and CURSOR and CURSOR[1]==2450 and CURSOR[2]==5,'failed native attachment leaves cursor for deliberate user recovery')
''')
case(r'''
NS.AttachTo=function()end;NS.DockPanel=function()end -- layout is outside this action test
NS._MailEvent('MAIL_SHOW');start();pump(.2);CowCraftMailPanel.stop._OnClick();pump(10);assert(#SENDS==0,'actual Stop control cancels delayed preparation')
''')
case(r'''
VISIBLEHOOK=function(i)if i==3 then MONEY=100 end end;start();pump(10);assert(#SENDS==0 and MONEY==100 and CLEARS==0,'manual gold/COD draft edits are not sent or cleared')
''')
case(r'''
GetSendMailItem=nil;start();pump(10);assert(#SENDS==0 and CLEARS==0 and not next(ATTACHED),'missing item API cannot begin unverifiable pickup')
''')
case(r'''
NS.db.chars['Audit Recipient-Forever']=nil;ACK_LAG=2;start();pump(.26);assert(#SENDS==1)
NS.CloseMailWindows();NS.DoMail();assert(#SENDS==1,'new run cannot overlap an unconfirmed submitted mail')
NS.AttachTo=function()end;NS.DockPanel=function()end;NS._MailEvent('MAIL_SHOW');pump(.6)
assert(CowCraftMailPanel.send._enabled==false and CowCraftMailPanel.status._text=='Awaiting confirmation','pending canceled mail has an honest blocked UI')
pump(3);assert(#SENDS==1 and NS.db.friends['Audit Mage'].mailed[215257].n==1,'late confirmed success after Stop still credits exact friend receipt once without sending more')
NS._MailEvent('MAIL_SEND_SUCCESS');assert(NS.db.friends['Audit Mage'].mailed[215257].n==1)
''')
case(r'''
NS.db.chars['Audit Recipient-Forever']=nil
SendMail=function()SENDS[#SENDS+1]={};C_Timer.After(.05,function()NS._MailEvent('MAIL_FAILED')end)end
start();pump(2);assert(#SENDS==1 and not NS.db.friends['Audit Mage'].mailed,'server failure after actual attempt cannot credit receipt')
''')
case(r'''
local attempts=0;SendMail=function()attempts=attempts+1 end
start();pump(5);assert(attempts==1,'unconfirmed native attempt never automatically retries')
NS._ClickSend();assert(attempts==2,'timeout fallback requires another explicit user click')
NS.CloseMailWindows();pump(10);assert(attempts==2)
NS._MailEvent('MAIL_FAILED')
''')
case(r'''
local read=GetSendMailItem;GetSendMailItem=function(i)if not VISIBLE[i]then return nil,nil,0,0,-1 end;return read(i)end
start();pump(10);assert(#SENDS==5,'empty modern slots with sentinel texture/count/quality are not phantom attachments')
''')
case(r'''
VISIBLEHOOK=function()SendMailNameEditBox:SetText(SendMailNameEditBox:GetText():gsub(' ','-'):upper())end
start();pump(10);assert(#SENDS==5,'case/separator normalization preserves full Forever recipient identity')
''')
case(r'''
VISIBLEHOOK=function(i)if i==3 then SendMailNameEditBox:SetText('Audit Different')end end
start();pump(10);assert(#SENDS==0,'a shared first name never substitutes another surname')
''')
case(r'''
local native=SendMail;SendMail=function(to)native(to);error('fixture error after native submission')end
start();for i=1,15 do pump(.9);NS._ClickSend()end;pump(1)
assert(#SENDS==5 and #ERRORS==5 and NS.db.friends['Audit Other'].mailed[2450].n==1,'error after native submission preserves real receipt, once-only allocation and manual continuation')
''')
case(r'''
SHAPE='legacy';local read=GetSendMailItem
GetSendMailItem=function(i)local x=VISIBLE[i];if x then return 'Material',x[1],x[2],1 end;return read(i)end
start();pump(10);assert(#SENDS==5,'legacy texture number coinciding with an item ID cannot select the modern count/quality positions')
''')
case(r'''
BLOCK=true;start();pump(5);assert(#ERRORS==1 and #SENDS==0)
SHAPE='partial';NS._ClickSend();SHAPE='modern';NS._MailEvent('MAIL_SEND_INFO_UPDATE');pump(.5)
assert(#ERRORS==1 and #SENDS==0,'manual mode never submits from a delayed readiness event')
PERMIT=true;NS._ClickSend();pump(.1);assert(#SENDS==1,'one click after verified Ready submits the reviewed mail')
NS.CloseMailWindows()
''')
print('mail first-bundle readiness, five recipients/nine stacks/33 items, modern/legacy/partial APIs, exact guards/cancellation/timeout and click fallback passed')
