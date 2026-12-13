"""Selling character: real Lua decisions, UI, preview, attachments and send guards."""
import runpy
import sys
from pathlib import Path

sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS
local me,alt,bank=ns.charKey,"Mr Smythe-Forever","Bank-Seller"
local c=ns.db.chars[me]
function GetBuildInfo() return "1.60.1","71309","",16001 end
c.name="Source Person" c.profs={} c.recipes={} c.bank={}
ns.db.chars[alt].profs={} ns.db.chars[alt].recipes={} ns.db.chars[alt].bags={} ns.db.chars[alt].bank={}
ns.db.chars[bank]={name="Bank Seller",class="WARRIOR",level=60,profs={},recipes={},bags={},bank={}}
ns.db.account.bank={} ns.db.friends={}
ns.db.settings.filter=true ns.db.settings.mailTo={} ns.db.settings.mailSkip={} ns.db.settings.hold={}
ns.db.settings.selling=nil
ns.BagList=function() return {0} end ns.BankList=function() return {6} end
local A,V,P=2589,4306,900201
ITEMS[P]={"Finished Widget",1,10}
local instant=ns.GetItemInfoInstant
ns.GetItemInfoInstant=function(id) if id==P then return id,"","","",0,15,0 end return instant(id) end
local where=ns.SellWhere
-- Prices are fixtures; eligibility, demand, all routing and every action remain real.
ns.SellWhere=function(id) if id==A or id==P then return "ah" elseif id==V then return "vendor" end return where(id) end
local function reset(stacks)
 BAGS={[0]=stacks or {},[6]={}}
 ns.ScanBags(true) ns.cache=nil PENDING={}
end
local function quantity(list,id,field)
 local n=0 for _,e in ipairs(list) do if e.id==id then n=n+(e[field or "qty"] or 0) end end return n
end
local function mailQty(to,id)
 local n=0 for _,m in ipairs(ns.PlanMail()) do if m.to==to then for _,it in ipairs(m.items) do if it.id==id then n=n+it.count end end end end return n
end
reset({{A,100},{V,20}})
local normalPost=quantity(ns.PostList(),A)
assert(normalPost==100 and #ns.PlanMail()==0 and next(ns.SellingReserve())==nil,"default behavior")
assert(not ns.SetSellingTarget("Other Friend"))
assert(ns.SetSellingTarget(bank) and next(ns.SellingReserve())==nil,"choosing does not enable")
ns.db.settings.selling.key="missing" ns.db.settings.selling.ah=true
assert(ns.SellingTarget()==nil and next(ns.SellingReserve())==nil)
ns.db.settings.selling.key=bank ns.db.settings.selling.vendor=false
assert(mailQty("Bank Seller",A)==100 and mailQty("Bank Seller",V)==0)
assert(quantity(ns.PostList(),A)==0 and quantity(ns.VendorSellList(),V,"count")==20)
ns.db.settings.selling.ah=false ns.db.settings.selling.vendor=true
assert(mailQty("Bank Seller",A)==0 and mailQty("Bank Seller",V)==20)
assert(quantity(ns.PostList(),A)==100 and quantity(ns.VendorSellList(),V,"count")==0)
ns.db.settings.selling.ah=true
assert(not ns.SellPlan()[A] and not ns.SellPlan()[V])
-- Exact known key and a complete Forever mail identity are mandatory.
ns.db.chars[bank].name="Bank" ns.db.chars[bank].realm=nil
assert(ns.SellingTarget()==nil and #ns.PlanMail()==0)
ns.db.chars[bank].name="Bank Seller"
ns.db.settings.selling.key=me assert(next(ns.SellingReserve())==nil)
ns.db.settings.selling.key=bank
ns.db.chars[bank].name=c.name assert(next(ns.SellingReserve())==nil,"duplicate-key self identity never mails")
ns.db.chars[bank].name="Bank Seller"
-- Own leveling demand and its outgoing mail reserve the SAME sixty copies once.
local function guide(n,id) return {steps={{from=1,to=10,crafts=1,name="Fixture",mats={{id,n}}}}} end
ns.CRAFT_GUIDES.Tailoring=guide(60,A)
ns.EASIEST_GUIDES.Tailoring={Alliance=guide(40,A),Horde=guide(40,A)}
ns.db.chars[alt].profs={Tailoring={skill=1,max=75}}
ns.cache=nil
assert(ns.BuildStockDemand()[A].total==60)
assert(mailQty(ns.CharMailName(alt),A)==60,"alt receives both-route maximum")
assert(mailQty("Bank Seller",A)==40,"own mail must not reserve demand twice")
local m=ns.PlanMail() local found=false
for _,mail in ipairs(m) do if mail.selling then for _,it in ipairs(mail.items) do if it.id==A then found=it.count==40 and it.split end end end end
assert(found,"partial stack")
-- Bank candidate inputs remain immutable when own mail splits their stack.
reset({}) BAGS[6]={{A,100}} c.bank={[A]=100} ns.cache=nil
local extra={{id=A,count=100,bag=6,slot=1}}
local bankPlan=ns.PlanMail(extra) local bankQty=0
for _,mail in ipairs(bankPlan) do if mail.selling then for _,it in ipairs(mail.items) do bankQty=bankQty+it.count end end end
assert(bankQty==40 and extra[1].count==100,"bank partial allocations do not mutate caller stock")
c.bank={} reset({{A,100},{V,20}})
-- Friends and explicit recipients precede selling; alternate-route stock stays.
ns.db.friends={["Other Friend"]={t=time(),profs={Tailoring=1},want={Tailoring={[A]=15}}}}
ns.cache=nil
assert(mailQty("Other Friend",A)==15 and mailQty("Bank Seller",A)==25)
ns.db.settings.mailTo={Tailoring="Other Friend"}
assert(mailQty("Other Friend",A)==100 and mailQty("Bank Seller",A)==0)
ns.db.settings.mailTo={} ns.db.friends={} ns.db.chars[alt].profs={}
ns.cache=nil
-- Vendor-category surplus also supports partial quantities independently.
c.profs={Tailoring={skill=1,max=75}}
ns.CRAFT_GUIDES.Tailoring=guide(60,V) ns.EASIEST_GUIDES.Tailoring={Alliance=guide(40,V),Horde=guide(40,V)}
reset({{V,100}})
assert(mailQty("Bank Seller",V)==40 and #ns.VendorSellList()==0,"partial vendor surplus reserved before automatic sale")
ns.db.settings.selling.vendor=false assert(mailQty("Bank Seller",V)==0)
ns.db.settings.selling.vendor=true c.profs={} ns.cache=nil
-- Holds, unknown data, bound/locked copies, vendor reagents and BoE uncertainty.
local oldInfo=C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo=function(b,s)
 local info=oldInfo(b,s) local x=BAGS[b] and BAGS[b][s]
 if info and x then info.isBound=x.bound info.isLocked=x.locked end return info
end
reset({{A,30,bound=true},{A,20},{A,10,locked=true},{3371,30},{900299,1}})
assert(mailQty("Bank Seller",A)==20 and mailQty("Bank Seller",3371)==0 and mailQty("Bank Seller",900299)==0)
ns.db.settings.hold[A]=0 assert(mailQty("Bank Seller",A)==0) ns.db.settings.hold[A]=nil
local keep=ns.ToolKeep ns.ToolKeep=function(id) if id==A then return 1 end return keep(id) end
assert(mailQty("Bank Seller",A)==0) ns.ToolKeep=keep
local drink=ns.KeepDrink ns.KeepDrink=function(id) return id==A or drink(id) end
assert(mailQty("Bank Seller",A)==0) ns.KeepDrink=drink
local originalInfo=ns.GetItemInfo
ns.GetItemInfo=function(id) if id==2316 then return "BoE","item:2316",2,22,17,"Armor","Cloth",1,"INVTYPE_CHEST",0,408,4,1,2 end return originalInfo(id) end
reset({{2316,1}})
assert(mailQty("Bank Seller",2316)==0 and next(ns.SellingReserve())==nil,"DE unknown yield stays protected")
ns.GetItemInfo=originalInfo
-- Profit crafting and explicit non-sale advice still win over this destination.
local analysis=ns.Analyze
ns.Analyze=function() return {need={},surplus={{id=A,count=100,kind="craft"}},recipeMats={},relevant=function() return true end} end
reset({{A,100}})
assert(mailQty("Bank Seller",A)==0 and next(ns.SellingReserve())==nil,"craft advice is not surplus for sale")
ns.Analyze=analysis ns.cache=nil
-- Finished products qualify only via existing recipe-product eligibility.
c.recipes={Engineering={list={{out=P,mats={},name="Widget"}}}}
reset({{P,7}})
assert(mailQty("Bank Seller",P)==7 and quantity(ns.PostList(),P)==0)
local source=ns.charKey ns.charKey=bank
local sourceScan=ns.ScanBags ns.ScanBags=function() end
ns.db.chars[source].bags={} ns.db.chars[bank].bags={[P]=7} ns.cache=nil
assert(#ns.PlanMail()==0 and quantity(ns.PostList(),P)==7,"destination can sell known product without self mail")
-- The selling character still honours own and friend needs before sale.
BAGS[0]={{A,100}} ns.db.chars[bank].bags={[A]=100}
ns.CRAFT_GUIDES.Tailoring=guide(60,A) ns.EASIEST_GUIDES.Tailoring={Alliance=guide(40,A),Horde=guide(40,A)}
ns.db.chars[alt].profs={Tailoring={skill=1,max=75}} ns.cache=nil
assert(mailQty(ns.CharMailName(alt),A)==60 and quantity(ns.PostList(),A)==40,"destination keeps legitimate own-alt allocations")
ns.db.friends={["Other Friend"]={t=time(),profs={Tailoring=1},want={Tailoring={[A]=15}}}} ns.cache=nil
assert(mailQty("Other Friend",A)==15 and quantity(ns.PostList(),A)==25,"destination protects friend allocations")
ns.db.friends={} ns.db.chars[alt].profs={} BAGS[0]={{P,7}} ns.db.chars[bank].bags={[P]=7}
ns.db.settings.selling.ah=false ns.cache=nil
assert(quantity(ns.PostList(),P)==0,"disabled category restores original recipe scope")
ns.db.settings.selling.ah=true ns.charKey=source ns.ScanBags=sourceScan ns.db.chars[bank].bags={} c.recipes={} ns.cache=nil
-- Bank planners and reasons share the reservation, Deposit all remains explicit.
reset({{A,100}})
assert(quantity(ns.PostList(),A)==0 and #ns.PlanDeposit()==0)
assert(#ns.PlanDepositAll()==1 and ns.BagReasons()[1].why:find("selling character"))
BAGS[0]={} BAGS[6]={{A,100}} c.bank={[A]=100} ns.ScanBags(true) ns.cache=nil
ns.IsBankOpen=function() return true end
local clear=ns.PlanClearOut() assert(#clear==1 and clear[1].why=="mail" and clear[1].whyText:find("Bank Seller"))
local withdraw=ns.PlanWithdraw("all") assert(#withdraw==1 and withdraw[1].why=="mail","withdraw agrees with final destination")
c.bank={} reset({{A,100}})
ns.SetSellingTarget(nil)
assert(quantity(ns.PostList(),A)==100 and #ns.PlanMail()==0,"clear restores existing actions")
-- Actual controls are discoverable from slash and the mailbox recipients window.
SlashCmdList.COWCRAFT("selling")
assert(CowCraftSellingCharacter and CowCraftSellingCharacter:IsShown())
local choose,ah,vendor,clearButton
for _,f in ipairs(FRAMES) do
 if f._text=="Choose own character..." then choose=f end
 if f._text=="Auction-sale items: OFF" then ah=f end
 if f._text=="Vendor-sale items: OFF" then vendor=f end
 if f._text=="Clear / disable both" then clearButton=f end
end
assert(choose and ah and vendor and clearButton)
local pickerDialog;local oldDialog=ns.Dialog;ns.Dialog=function(d) pickerDialog=d end
choose._OnClick();assert(pickerDialog and #pickerDialog.rows>0);pickerDialog.rows[1].action.fn();ns.Dialog=oldDialog
assert(ns.db.settings.selling.key and not ns.db.settings.selling.ah)
ah._OnClick() assert(ns.db.settings.selling.ah and not ns.db.settings.selling.vendor)
vendor._OnClick() assert(ns.db.settings.selling.vendor)
clearButton._OnClick() assert(not ns.SellingTarget() and not ns.db.settings.selling.ah and not ns.db.settings.selling.vendor)
ns.ShowRecipients()
local setup=false for _,f in ipairs(FRAMES) do if f._text=="Optional selling / bank character..." then setup=true assert(f._OnClick==ns.ShowSellingCharacter) end end
assert(setup)

-- Real mailbox preview, split/attachment path, and final send revalidation.
ns.SetSellingTarget(bank) ns.db.settings.selling.ah=true
local dialog,sendCount,attachments=nil,0,{}
ns.Dialog=function(d) dialog=d end
ns.UpdateMailPanel=function() end
MailFrame=CreateFrame("Frame") MailFrame:Show()
SendMailFrame=nil
function GetMoney() return 100000 end
function GetSendMailItem(i) local x=attachments[i] if x then return "Item",x[1],0,x[2],1 end end
function ClearSendMail()
 for _,x in pairs(attachments) do
  local placed=false
  for s=1,5 do if not BAGS[0][s] then BAGS[0][s]=x placed=true break end end
  assert(placed,"fixture has space to return attachments")
 end
 attachments={}
end
function ClickSendMailItemButton(i) attachments[i]=CURSOR CURSOR=nil end
function SendMail() sendCount=sendCount+1 end
C_Container.SplitContainerItem=function(b,s,n)
 local x=BAGS[b][s] assert(x and x[2]>=n) CURSOR={x[1],n} x[2]=x[2]-n
end
ns.GetFree=function() for s=1,5 do if not BAGS[0][s] then return 0,s end end end
local function flush() for i=1,2000 do if #PENDING==0 then return end table.remove(PENDING,1)() end error("timer avalanche") end
reset({{A,100}})
ns.db.settings.mailConfirm=false
ns.DoMail() assert(dialog and dialog.accept=="Send all" and sendCount==0,"selling always previews")
-- Per-item exclusion leaves it protected from source sales; + restores it.
local itemRow for _,r in ipairs(dialog.rows) do if r.id==A then itemRow=r end end
assert(itemRow.action) itemRow.action.fn()
assert(ns.db.settings.sellingSkip[A] and mailQty("Bank Seller",A)==0 and quantity(ns.PostList(),A)==0)
for _,r in ipairs(dialog.rows) do if r.id==A and r.action and r.action.text=="Restore item" then r.action.fn() break end end
assert(not ns.db.settings.sellingSkip[A])
-- Recipient exclusion independently works and remains reversible.
for _,r in ipairs(dialog.rows) do if r.cells[1]=="Selling character" then r.action.fn() break end end
assert(ns.MailSkipped("Bank Seller") and #ns.PlanMail()==0 and quantity(ns.PostList(),A)==0)
ns.db.settings.mailSkip={} ns.DoMail()
ns.db.settings.hold[A]=0 dialog.onAccept()
assert(sendCount==0,"preview cannot send after hold changes") ns.db.settings.hold[A]=nil
-- Needs introduced after preview are checked before any attachment.
ns.CRAFT_GUIDES.Tailoring=guide(60,A) ns.EASIEST_GUIDES.Tailoring={Alliance=guide(40,A),Horde=guide(40,A)}
ns.DoMail() ns.db.chars[alt].profs={Tailoring={skill=1,max=75}} ns.cache=nil
dialog.onAccept() assert(sendCount==0 and next(attachments)==nil)
ns.db.chars[alt].profs={} ns.cache=nil
-- Changes while a split timer is pending are checked with actual attachments.
ns.CRAFT_GUIDES.Tailoring=guide(60,A) ns.db.chars[alt].profs={Tailoring={skill=1,max=75}}
reset({{A,100}})
-- Skip the alt's mail while retaining its sixty reserved copies.
ns.db.settings.mailSkip[ns.CharMailName(alt):lower()]=ns.CharMailName(alt)
ns.DoMail() dialog.onAccept()
ns.CRAFT_GUIDES.Tailoring=guide(80,A) ns.cache=nil
flush() assert(sendCount==0,"new demand while attaching blocks SendMail")
-- Successful partial split keeps all sixty reserved copies in the source bag.
ClearSendMail() ns.CRAFT_GUIDES.Tailoring=guide(60,A) reset({{A,100}})
ns.DoMail() dialog.onAccept() flush()
assert(sendCount==1 and attachments[1][2]==40 and BAGS[0][1][2]==60,"exact partial send")
ns._MailEvent("MAIL_FAILED") ClearSendMail()
-- No split slot must never fall back to mailing a whole own-account stack.
local getFree=ns.GetFree ns.GetFree=function() end reset({{A,100}})
ns.DoMail() dialog.onAccept() flush()
assert(sendCount==1 and next(attachments)==nil and BAGS[0][1][2]==100,"no-space fallback keeps reserved stock")
ns.GetFree=getFree
-- A later own mail must not reserve demand already fulfilled in this send run.
ns.db.settings.mailSkip={} reset({{A,100}})
ns.DoMail() dialog.onAccept() flush()
assert(sendCount==2 and attachments[1][2]==60,"own leveling mail goes first")
attachments={} ns._MailEvent("MAIL_SEND_SUCCESS") flush()
ns.SendPrepared() flush()
assert(sendCount==3 and attachments[1][2]==40,"selling follows successful own mail without double reserve")
ns._MailEvent("MAIL_FAILED")
ClearSendMail() ns.db.settings.mailSkip={} ns.db.chars[alt].profs={} reset({{A,100}})
ns.DoMail() dialog.onAccept() flush()
assert(sendCount==4 and attachments[1][1]==A and attachments[1][2]==100,"actual send receives exact surplus")
attachments[1][2]=99 ns.SendPrepared()
assert(sendCount==4 and attachments[1][2]==99,"changed actual attachment quantity cannot send or auto-clear an unverified draft")
-- Planner errors restore hypothetical stock and scanning adapters before failing closed.
reset({{A,60}})
local bags,scan,post=c.bags,ns.ScanBags,ns.PostList
ns.PostList=function() error("synthetic planner failure") end
local ok=ns.TryPlan("Selling surplus",ns.SellingReserve,{{id=A,count=40,prepared=true}})
assert(not ok and c.bags==bags and ns.ScanBags==scan and c.bags[A]==60,"failed final check restores state")
ns.PostList=post
''')
# Reload real addon modules against the same synthetic saved account settings.
root = Path(__file__).resolve().parents[2]
lua.execute('NS={} PENDING={}')
for name in (root / 'CowCraft/CowCraft.toc').read_text().splitlines():
    if name.endswith('.lua'):
        lua.eval('function(src) assert(loadstring(src))("CowCraft",NS) end')(
            (root / 'CowCraft' / name).read_text(encoding='utf-8'))
lua.execute('''
NS.CC._OnEvent(NS.CC,"ADDON_LOADED","CowCraft")
assert(NS.SellingTarget()=="Bank-Seller" and NS.db.settings.selling.ah==true)
assert(NS.db.settings.selling.vendor==false,"independent disabled category persists")
''')
print('selling character default/identity/categories, surplus/protections, bank/UI and real mail revalidation passed')
