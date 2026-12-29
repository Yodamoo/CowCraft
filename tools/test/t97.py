"""Price-independent own BoE holding, current-leveling priority and real send guards."""
import runpy,sys
from pathlib import Path
sys.argv=['t97'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;local id,low,high=2316,'Own Leveler-Forever','Own Maxed-Forever'
GetBuildInfo=function()return '1.60.1','71309','',16001 end
local mine=ns.me;ns.db.chars={[ns.charKey]=mine};mine.profs={};mine.recipes={};mine.bank={}
local function char(name,skill,mat)
 return {name=name,profs={Enchanting={skill=skill,max=skill==300 and 300 or 225}},bags={},bank={},recipes={Enchanting={at=skill,when=time(),list={[999]={diff=0,mats={{mat,2}}}}}}}
end
ns.db.chars[low]=char('Own Leveling Enchanter',30,10940)
ns.db.chars[high]=char('Own Maxed Enchanter',300,16204)
ns.db.friends={['Enchant Friend']={t=time(),profs={Enchanting=300},deNeed={t=time(),skill=300,items={[10940]=999}}}}
ns.db.settings.hold={};ns.db.settings.gearVeto={};ns.db.settings.mailSkip={};ns.db.settings.mailTo={Enchanting='Enchant Friend'}
ns.db.settings.selling={key=high,ah=true,vendor=true};ns.db.account.bank={}
local originalInfo=ns.GetItemInfo;local missing,changed,bound,locked=false,false,false,false
ns.GetItemInfo=function(i)
 local d=i==id and {4,2,22,1} or ns.DE_ITEMS[i]
 if i==id and missing then return nil end
 if d then return 'Reviewed BoE','item:'..i,d[2],d[3]+(changed and i==id and 1 or 0),1,'Armor','Cloth',1,'INVTYPE_CHEST',0,100,d[1],1,2 end
 return originalInfo(i)
end
C_Container.GetContainerItemInfo=function(b,s)
 assert(type(b)=='number' and type(s)=='number','container indices required')
 local x=BAGS[b] and BAGS[b][s];if x then return {itemID=x[1],stackCount=x[2],isBound=bound,isLocked=locked}end
end
ItemLocation={CreateFromBagAndSlot=function(_,b,s)return {bag=b,slot=s}end}
C_Item.GetItemGUID=function(loc)local x=BAGS[loc.bag] and BAGS[loc.bag][loc.slot];return x and x.guid end
ns.BagList=function()return {0}end;ns.BankList=function()return {6}end
local function bags()BAGS={[0]={{id,1,guid='Copy-one'}},[6]={}};ns.ScanBags(true);ns.cache=nil end
bags();assert(next(ns.DE_OUTPUTS)==nil,'production yields remain empty')
local price=ns.Price;local strikes=ns.Strikes
ns.Price=function()error('own route must not consult price')end;ns.Strikes=function()error('own route must not consult failed sales')end
local v=ns.DisenchantVerdict(id,0,1);assert(v.action=='mail' and v.key==low and v.why:find('outputs unknown') and v.why:find('manual sale'))
-- All supported rarity records keep routing broadly; this preference adds no
-- strict output/current-tier restriction to the established own eligibility rule.
local qualities={};for item,d in pairs(ns.DE_ITEMS)do if not qualities[d[2]] and not ns.ToolKeep(item)then qualities[d[2]]=true;assert(ns.DisenchantVerdict(item).key==low)end end
assert(qualities[2]and qualities[3]and qualities[4])
ns.Price=price;ns.Strikes=strikes
local function excludes(list)for _,e in ipairs(list)do assert(e.id~=id,'own review gear entered disposal/material plan')end end
for _,mode in ipairs({'high','low','missing','stale'})do
 ns.Price=function(i)if i==id then return mode=='high' and 100000000 or mode=='low' and 1 or nil end;return price(i)end
 ns.cache=nil;local mails=ns.PlanMail();assert(#mails==1 and mails[1].key==low and mails[1].items[1].gear)
 excludes(ns.PostList());excludes(ns.VendorSellList());assert(not ns.SellingMailable({id=id,bag=0,slot=1,count=1}))
 assert(ns.SellWhere(id)=='keep' and ns.SellPlan()[id]==nil and #ns.PlanDeposit()==0 and #ns.PlanDepositAll()==1)
end
ns.Price=price
-- Complete synthetic outputs can prefer an exact current material match rather
-- than a higher-skilled leveler. They never enter production generated data.
ns.DE_OUTPUTS[id]={{10940,6}}
ns.db.chars[high].profs.Enchanting={skill=100,max=225};ns.db.chars[high].recipes.Enchanting.at=100
assert(ns.OwnEnchanter(id)==low)
assert(ns.CurrentEnchantNeeds(low)[10940]==0 and ns.CurrentEnchantNeeds(low,true)[10940]==6,'candidate gear is not already consumed for own holder selection')
ns.db.chars[low].recipes.Enchanting.list[999].diff=3
assert(ns.OwnEnchanter(id)==high,'legacy capable fallback still accepts nonmatching/unknown current use')
ns.DE_OUTPUTS[id]=nil;ns.db.chars[low].recipes.Enchanting.list[999].diff=0
ns.db.chars[high].profs.Enchanting={skill=300,max=300};ns.db.chars[high].recipes.Enchanting.at=300
ns.db.chars[low].recipes.Enchanting.when=time()-ns.DE_NEED_AGE-1;assert(ns.OwnEnchanter(id)==high,'stale leveling claims do not outweigh broad capable fallback')
ns.db.chars[low].recipes.Enchanting.when=time()+1000;assert(ns.OwnEnchanter(id)==high,'future-dated snapshots cannot prove current leveling')
ns.db.chars[low].recipes.Enchanting.when=time();ns.db.chars[low].recipes.Enchanting.list[999].unlearned=true;assert(ns.OwnEnchanter(id)==high)
ns.db.chars[low].recipes.Enchanting.list[999].unlearned=nil
-- Current enchanter retains it for human choice, never a self/seller mail loop.
mine.profs.Enchanting={skill=1,max=75};assert(ns.DisenchantVerdict(id,0,1).action=='here' and #ns.PlanMail()==0)
excludes(ns.VendorSellList());excludes(ns.PostList());mine.profs.Enchanting=nil
local function wait()assert(ns.DisenchantVerdict(id,0,1).action=='wait' and #ns.PlanMail()==0)end
ns.db.settings.hold[id]=0;wait();ns.db.settings.hold={}
ns.GearVeto(id,0,1,true);wait();ns.GearVeto(id,0,1,false)
ns.db.settings.mailSkip[ns.CharMailName(low):lower()]=true;wait();ns.db.settings.mailSkip={}
bound=true;wait();bound=false;locked=true;wait();locked=false;missing=true;wait();missing=false;changed=true;assert(ns.DisenchantVerdict(id,0,1).action=='mail');changed=false
local data=ns.DE_ITEMS[id];ns.DE_ITEMS[id]=nil;assert(ns.DisenchantVerdict(id).key==low);ns.DE_ITEMS[id]=data
local tool=ns.ToolKeep;ns.ToolKeep=function(i)return i==id and 1 or tool(i)end;wait();ns.ToolKeep=tool
-- Friend strict trusted-output gate is unchanged, even with missing prices and
-- a huge current wish list. Own unknown outputs never enable friend shipments.
local save=ns.db.chars;ns.db.chars={[ns.charKey]=mine};local gi=ns.GetItemInfo
ns.GetItemInfo=function(i)local t={gi(i)};if i==id then t[3]=3 end;return unpack(t,1,14)end;wait();ns.GetItemInfo=gi;ns.db.chars=save
-- Actual preview/attachment/final SendPrepared, not just displayed verdicts.
MailFrame=CreateFrame('Frame');MailFrame:Show();ns.UpdateMailPanel=function()end
GetMoney=function()return 1000000 end;local dialog,sent,attached,hook=nil,0,{},nil
ns.Dialog=function(d)dialog=d end
ClearSendMail=function()
 for _,x in pairs(attached)do for j=1,3 do if not BAGS[0][j]then BAGS[0][j]=x;break end end end;attached={}
end
ClickSendMailItemButton=function(i)attached[i]=CURSOR;CURSOR=nil;if hook then hook()end end
GetSendMailItem=function(i)local x=attached[i];if x then return 'gear',x[1],nil,x[2],2 end end
SendMail=function(to)assert(to==ns.CharMailName(low));sent=sent+1 end
CastSpellByName=function()error('routing must never disenchant')end
ns.db.settings.mailConfirm=false;PENDING={}
local function flush()for j=1,100 do if #PENDING==0 then return end;table.remove(PENDING,1)()end;error('unbounded timers')end
ns.DoMail();assert(dialog and sent==0 and dialog.note:find('Nothing is disenchanted'),'mandatory review even with confirmation preference off')
ns.db.settings.hold[id]=0;dialog.onAccept();flush();assert(sent==0);ns.db.settings.hold={};ns.CloseMailWindows()
bags();ns.DoMail();hook=function()ns.db.chars[low].recipes.Enchanting.list[999].diff=3 end
dialog.onAccept();flush();assert(sent==0 and BAGS[0][1],'changed final destination after attaching stops and restores item')
hook=nil;ns.db.chars[low].recipes.Enchanting.list[999].diff=0;ns.CloseMailWindows();bags();ns.DoMail()
hook=function()ns.Price=function()error('price changed while preparing own transfer')end end
dialog.onAccept();flush();assert(sent==1 and #attached==1 and attached[1][1]==id,'missing/changed price cannot block a verified own transfer')
ns.Price=price;hook=nil;ns._MailEvent('MAIL_SEND_SUCCESS');ns.CloseMailWindows()
assert(next(ns.DE_OUTPUTS)==nil,'synthetic test mappings removed; production remains empty')
''')
print('own BoE holding/current-leveling priority, price independence, fallback, cross-panel and final-send safety passed')
