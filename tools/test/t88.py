"""Account protection is independent of UI filtering; ordinary mail sends exact reviewed stock."""
import runpy, sys
from pathlib import Path
sys.argv=['t88']; sys.dont_write_bytecode=True
def case(src):
    lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
    lua.execute("GetBuildInfo=function() return '', '', '',16001 end")
    lua.execute(src)
case(r'''
local ns=NS
ns.db.chars={[ns.charKey]=ns.me,['Audit-Alt']={name='Audit Alt',profs={['First Aid']={skill=150,max=225}},bags={},bank={},recipes={},routes={['First Aid']='tested'}}}
ns.me.profs={Tailoring={skill=300,max=300}}; ns.me.routes={Tailoring='tested'}; ns.me.bank={}; ns.me.recipes={};ns.db.account.bank={};ns.db.settings.mailTo={};ns.db.settings.hold={};ns.db.friends={}
BAGS={[0]={}};for i=1,10 do BAGS[0][i]={4306,20} end;ns.ScanBags(true)
local function amount(list) local n=0;for _,e in ipairs(list) do if e.id==4306 then n=n+(e.qty or e.count) end end;return n end
TSM_API.GetCustomPriceValue=function() return 1000 end
local mail=0;for _,m in ipairs(ns.PlanMail()) do if m.key=='Audit-Alt' then mail=mail+amount(m.items) end end
assert(mail==123,'shipped-guide reference allocation')
for _,filter in ipairs({true,false}) do
 ns.db.settings.filter=filter and nil or false;ns.cache=nil
 assert(amount(ns.PostList())<=77,'cannot sell own-alt reserved cloth')
 assert(not ns.TSMSellString():find('i:4306',1,true),'item-only export cannot express partial reserve')
 TSM_API.GetCustomPriceValue=function() return 100 end;ns.ClearPrices();ns.cache=nil
 assert(amount(ns.VendorSellList())<=77,'vendor uses same account allocation')
 TSM_API.GetCustomPriceValue=function() return 1000 end;ns.ClearPrices();ns.cache=nil
end
''')
case(r'''
local ns=NS;ns.db.chars={[ns.charKey]=ns.me};ns.me.profs={};ns.me.recipes={};ns.me.bank={};ns.db.account.bank={};ns.db.settings.filter=false;ns.db.settings.mailTo={};ns.db.settings.hold={};ns.db.settings.mailFriends=true
ns.db.friends={['Audit Friend']={profs={Tailoring=100},t=time(),want={Tailoring={[4306]=20}}}}
BAGS={[0]={{4306,20}}};ns.ScanBags(true)
assert(#ns.PostList()==0 and not ns.TSMSellString():find('i:4306',1,true),'friend reserved ID must not be exported')
''')
case(r'''
local ns=NS;ns.db.chars={[ns.charKey]=ns.me};ns.me.profs={};ns.me.recipes={};ns.me.bank={};ns.db.account.bank={};ns.db.settings.mailTo={};ns.db.settings.hold={};ns.db.settings.mailFriends=true;ns.db.settings.mailConfirm=true
ns.db.friends={['Audit Friend']={profs={Herbalism=100},t=time(),want={Herbalism={[765]=10}}}}
BAGS={[0]={{765,10},false,false}};MailFrame=CreateFrame('Frame');MailFrame:Show();PENDING={}
ns.UpdateMailPanel=function() end
local info=C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo=function(b,s) assert(type(b)=='number' and type(s)=='number','real container API requires bag and slot');return info(b,s) end
local dialog;ns.Dialog=function(d) dialog=d end
local sent,attachments=0,{}
ClearSendMail=function() for _,x in pairs(attachments) do for i=1,3 do if not BAGS[0][i] then BAGS[0][i]=x break end end end;attachments={} end
ClickSendMailItemButton=function(i) attachments[i]=CURSOR;CURSOR=nil end
GetSendMailItem=function(i) local x=attachments[i];if x then return 'material',x[1],nil,x[2],1 end end
SendMail=function(to) assert(to=='Audit Friend');sent=sent+1 end
geterrorhandler=function() return error end
C_Container.SplitContainerItem=function(b,s,n) local x=BAGS[b][s];CURSOR={x[1],n};x[2]=x[2]-n end
ns.GetFree=function() for i=1,3 do if not BAGS[0][i] then return 0,i end end end
local function flush() for i=1,100 do if #PENDING==0 then return end;table.remove(PENDING,1)() end;error('timer avalanche') end
ns.DoMail();ns.db.settings.hold[765]=0;dialog.onAccept();assert(sent==0,'new hold stops ordinary mail')
ns.db.settings.hold={};ns.DoMail();BAGS[0][1][2]=20;dialog.onAccept();flush()
assert(sent==1 and attachments[1][2]==10 and BAGS[0][1][2]==10,'grown stack split to exact reviewed quantity')
ns._MailEvent('MAIL_SEND_SUCCESS');assert(ns.db.friends['Audit Friend'].mailed[765].n==10,'ledger equals actual manifest')
ns.CloseMailWindows();attachments={};ns.db.friends['Audit Friend'].mailed=nil;BAGS[0]={{765,20},false,false};ns.GetFree=function() end
ns.DoMail();dialog.onAccept();flush();assert(sent==1,'no-space fallback must not oversend')
ns.CloseMailWindows();BAGS[0]={{765,10},false,false};ns.DoMail();ns.db.friends['Audit Friend'].want.Herbalism[765]=0;dialog.onAccept();assert(sent==1,'changed need stops before attaching')
''')
print('account/alt/friend sale budget, conservative exports and exact normal mail/ledger passed')
