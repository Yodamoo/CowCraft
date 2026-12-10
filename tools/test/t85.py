"""Profession preferences and both-route donations through real Lua/UI/wire/planners."""
import runpy
import sys
from pathlib import Path

sys.argv = ['test']
root = Path(__file__).resolve().parents[2]
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
local key, alt = ns.charKey, "Mr Smythe-Forever"
local c, other = ns.db.chars[key], ns.db.chars[alt]
PENDING = {}
local function flush()
 for i=1,2000 do
  if #PENDING==0 then return end
  table.remove(PENDING,1)()
 end
 error("timer avalanche")
end
function GetBuildInfo() return "1.60.1","71309","",16001 end
function UnitName() return "Sender Person" end
function IsInGuild() return true end
function IsInGroup() return false end
function IsInRaid() return false end
local sent = {}
C_ChatInfo = { SendAddonMessage=function(p,m,ch,to) sent[#sent+1]={msg=m,ch=ch,to=to} end }
-- Legacy global values (including implicit nil Tested) all become Easiest.
for _, legacy in ipairs({"tested","easiest","absent"}) do
 c.routes=nil c.route=legacy~="absent" and legacy or nil
 for _, p in ipairs(ns.PROF_ORDER) do
  assert(ns.RouteOf(key,p)=="easiest",p.." default")
  local g=ns.GuideFor(p,key)
  local e=ns.EASIEST_GUIDES[p]
  assert(g==(e and (e.Alliance or e.Horde) or ns.CRAFT_GUIDES[p]),p.." fallback")
 end
 assert(c.route==nil,"legacy choice retired")
end
-- Every supported profession can save independently, on both characters.
for _, p in ipairs(ns.PROF_ORDER) do
 c.routes=nil other.routes=nil
 ns.SetRoute(key,p,"tested")
 for _, q in ipairs(ns.PROF_ORDER) do
  assert(ns.RouteOf(key,q)==(q==p and "tested" or "easiest"),p.." leaks into "..q)
  assert(ns.RouteOf(alt,q)=="easiest","character leak")
 end
end
c.routes={Alchemy="tested"} c.route="easiest"
assert(ns.RouteOf(key,"Alchemy")=="tested" and ns.RouteOf(key,"Cooking")=="easiest")
ns.Toggle("guide","Alchemy")
local routeButton
for _, f in ipairs(FRAMES) do if rawget(f,"_text")=="Route: Tried & Tested" then routeButton=f end end
assert(routeButton and routeButton._OnClick,"actual route button")
routeButton._OnClick() ns.Refresh()
assert(ns.RouteOf(key,"Alchemy")=="easiest" and routeButton._text=="Route: Easiest")
ns.Toggle("guide","Cooking") routeButton._OnClick() ns.Refresh()
assert(ns.RouteOf(key,"Cooking")=="tested" and ns.RouteOf(key,"Alchemy")=="easiest")
ns.Toggle("guide","Alchemy")
assert(routeButton._text=="Route: Easiest","UI switch reads selected profession")
SlashCmdList.COWCRAFT("route tested First Aid Mr Smythe") -- not learned: reject
assert(ns.RouteOf(alt,"First Aid")=="easiest")
SlashCmdList.COWCRAFT("route tested leatherworking Mr Smythe")
assert(ns.RouteOf(alt,"Leatherworking")=="tested" and ns.RouteOf(key,"Alchemy")=="easiest")
flush() sent={}

-- Synthetic complete alternative guides isolate max/union/accounting from data changes.
local A,B,C,D,E,F=900101,900102,900103,900104,900105,900106
local function guide(name,mats)
 return {source=name,easiest=name=="easy",steps={{from=1,to=10,crafts=1,name=name,mats=mats}}}
end
ns.CRAFT_GUIDES.Alchemy=guide("tested",{{A,80},{B,30}})
ns.EASIEST_GUIDES.Alchemy={Alliance=guide("easy",{{A,100},{C,40}})}
ns.CRAFT_GUIDES.Tailoring=guide("tested",{{A,20},{D,10}})
ns.EASIEST_GUIDES.Tailoring={Alliance=guide("easy",{{A,10},{E,50}})}
ns.CRAFT_GUIDES.Mining=guide("tested",{{F,12}}) ns.EASIEST_GUIDES.Mining=nil
c.name="Sender Crafter" other.name="Sender Miner"
c.profs={Alchemy={skill=1,max=75},Tailoring={skill=1,max=75}}
other.profs={Alchemy={skill=1,max=75},Mining={skill=1,max=75}}
for _,e in pairs(ns.EASIEST_GUIDES) do e.Horde=e.Horde or e.Alliance end
c.recipes={} other.recipes={} c.bags={[A]=30} c.bank={}
other.bags={[A]=10} other.bank={}
ns.db.account.bank={} ns.CHAINS={}
c.routes={Alchemy="easiest",Tailoring="tested"}
other.routes={Alchemy="tested"} ns.cache=nil
local demand=ns.BuildDemand()
assert(demand[A].total==200 and demand[B].total==30 and demand[C].total==40)
assert(demand[D] and not demand[E],"selected route planning")
local function qty(list,id) for _,e in ipairs(list) do if e.id==id then return e.qty end end return 0 end
assert(qty(ns.BuyList(key,"Alchemy",true),B)==0 and qty(ns.BuyList(key,"Alchemy",true),C)==40)
assert(qty(ns.BuyList(alt,"Alchemy",true),B)==30 and qty(ns.BuyList(alt,"Alchemy",true),C)==0)
local want=ns.AccountWants()
assert(want[key].Alchemy[C]==40 and want[key].Alchemy[B]==30 and want[alt].Alchemy[B]==30)
local shared=ns.BuildSharedDemand()
assert(shared[A].total==220,"max per profession/character, then sum")
assert(shared[B].total==60 and shared[C].total==80 and shared[D].total==10 and shared[E].total==50)
assert(shared[F].total==12,"single available guide counted once")
-- Chain stock deducted after max, not separately in each alternative route.
ns.CHAINS={[A]={"Alchemy",1,{{900107,2}}}}
c.recipes.Alchemy={at=1,when=time(),list={[900201]={name="Synthetic conversion",out=A,made=1,mats={{900107,2}},diff=3}}}
other.recipes.Alchemy=c.recipes.Alchemy
assert(ns.BuildSharedDemand()[900107].total==360,"220 max union minus 40 owned, times two")
ns.CHAINS={} c.recipes={} other.recipes={}
-- A route needing ten bolts (twenty cloth) versus one directly needing thirty
-- cloth must request thirty cloth, not fifty. Shared intermediate stock cannot
-- be reused by a second profession/character.
do
 local savedProfs, savedOther = c.profs, other.profs
 local tested,easy=ns.CRAFT_GUIDES.Alchemy,ns.EASIEST_GUIDES.Alchemy
 c.profs={Alchemy={skill=1,max=75}} other.profs={}
 ns.CRAFT_GUIDES.Alchemy=guide("tested",{{900108,10}})
 ns.EASIEST_GUIDES.Alchemy={Alliance=guide("easy",{{900109,30}})}
 ns.CHAINS={[900108]={"Alchemy",1,{{900109,2}}}}
 c.recipes.Alchemy={at=1,when=time(),list={[900202]={name="Synthetic conversion",out=900108,made=1,mats={{900109,2}},diff=3}}}
 other.recipes.Alchemy=c.recipes.Alchemy
 assert(ns.BuildSharedDemand()[900109].total==30,"intermediate/direct route max")
 c.bags[900108]=5
 other.profs={Alchemy={skill=1,max=75}}
 assert(ns.BuildSharedDemand()[900109].total==60,"two characters still need separate alternatives")
 ns.EASIEST_GUIDES.Alchemy={Alliance=guide("easy",{{900108,10}})}
 assert(ns.BuildSharedDemand()[900109].total==30,"five owned bolts used once across two characters")
 c.bags[900108]=nil c.profs=savedProfs other.profs=savedOther
 ns.CRAFT_GUIDES.Alchemy=tested ns.EASIEST_GUIDES.Alchemy=easy ns.CHAINS={} c.recipes={} other.recipes={}
end
-- Donated alternate-only material is reserve stock, never a selected current need.
local stock=ns.BuildStockDemand()
assert(stock[E].total==50)
for _,u in ipairs(stock[E].uses) do assert(not u.now and not u.soon) end
BAGS={[0]={{E,30}}} ns.ScanBags(true) ns.cache=nil
assert(ns.Analyze().need[E].total==50)
for _,row in ipairs(ns.Analyze().surplus) do assert(row.id~=E,"alternative mats must not be surplus") end
ns.db.friends={["Other Friend"]={t=time(),profs={Tailoring=1},want={Tailoring={[E]=100}}}}
for _,mail in ipairs(ns.PlanMail()) do for _,it in ipairs(mail.items) do assert(it.id~=E,"own alternative stock precedes friends") end end
assert(not ns.SellPlan()[E])
for _,it in ipairs(ns.PostList()) do assert(it.id~=E) end
for _,it in ipairs(ns.VendorSellList()) do assert(it.id~=E) end
ns.IsBankOpen=function() return true end
BAGS[6]={{E,30}} BAGS[0]={} ns.ScanBags(true) c.bank={[E]=30} ns.cache=nil
for _,it in ipairs(ns.PlanClearOut()) do assert(it.id~=E,"keep alternate bank stock") end
for _,it in ipairs(ns.PlanWithdraw("Tailoring")) do assert(it.id~=E,"reserve is not selected current-step withdrawal") end
ns.db.friends={} BAGS={} c.bags={[A]=30} c.bank={} ns.cache=nil
ns.SendNeeds("GUILD",nil,true) flush()
local initial=sent sent={}
-- Feed real wire packets into a separate account; names now become friends.
local senderChars=ns.db.chars
local senderKey=ns.charKey
ns.db.chars={["Receiver-Forever"]={name="Receiver",class="WARRIOR",level=60,profs={},bags={},bank={},recipes={}}}
ns.charKey="Receiver-Forever" ns.db.friends={} ns.cache=nil
function UnitName() return "Receiver" end
for _,m in ipairs(initial) do ns._OnNeeds(m.msg,"GUILD","Sender Person") end
local mineName=ns.CharMailName(senderKey) -- sender missing from receiver account
mineName=senderChars[senderKey].name
local friend=ns.db.friends[mineName]
assert(friend and friend.want.Alchemy[B]==30 and friend.want.Alchemy[C]==40)
assert(friend.want.Tailoring[D]==10 and friend.want.Tailoring[E]==50)
local sum=0
for _,f in pairs(ns.db.friends) do for _,items in pairs(f.want or {}) do sum=sum+(items[A] or 0) end end
assert(sum==180,"account stock deducted once from combined 220")
assert(ns.FriendNeed(A)==180,"receiver consumes real shared union")
-- Two professions needing the same item: one ledger entry is deducted ONCE.
friend.want.Alchemy[A]=60 friend.want.Tailoring[A]=20
friend.mailed={[A]={n=15,t=time()}}
for name,f in pairs(ns.db.friends) do if name~=mineName then f.want={} end end
assert(ns.FriendNeed(A)==65,"in-transit deduction once across professions")
-- Actual mail planner agrees, and ignores stale/disabled/typed-elsewhere needs.
BAGS={[0]={{A,100}}}
local plan=ns.PlanMail()
local amount=0 for _,mail in ipairs(plan) do for _,it in ipairs(mail.items) do if it.id==A then amount=amount+it.count end end end
assert(amount==65,"mail planner agrees with FriendNeed")
ns.db.settings.mailTo={Alchemy="Somebody Else",Tailoring="Somebody Else"}
assert(ns.FriendNeed(A)==0)
ns.db.settings.mailTo={} ns.db.settings.mailFriends=false assert(ns.FriendNeed(A)==0)
ns.db.settings.mailFriends=nil friend.t=time()-10000000 assert(ns.FriendNeed(A)==0)
friend.t=time()
-- Whole-route donation wishes never become current Enchanting/BoE eligibility.
assert(friend.deNeed==nil and ns.CurrentEnchantNeeds(ns.charKey)==nil)

-- Restore sender, remove an entire profession's demand and force refresh inside throttle.
local receiver=ns.db.friends
ns.db.chars=senderChars ns.charKey=senderKey ns.db.friends={} ns.cache=nil
c.profs.Tailoring.skill=300
ns.SetRoute(key,"Alchemy","tested") flush()
local update=sent sent={}
local empty=false
for _,m in ipairs(update) do if m.msg=="W:"..mineName..":Tailoring:1/1:" then empty=true end end
assert(empty,"empty list clears obsolete profession needs without ten-minute wait")
ns.db.chars={["Receiver-Forever"]={name="Receiver",profs={},bags={},bank={},recipes={}}}
ns.charKey="Receiver-Forever" ns.db.friends=receiver ns.cache=nil
for _,m in ipairs(update) do ns._OnNeeds(m.msg,"GUILD","Sender Person") end
assert(next(receiver[mineName].want.Tailoring)==nil,"real decoder clears stale needs")
ns.db.chars=senderChars ns.charKey=senderKey ns.db.friends={}
assert(ns.RouteOf(key,"Alchemy")=="tested" and ns.RouteOf(key,"Tailoring")=="tested")
-- Retain this synthetic SavedVariables table while reloading every addon module below.
PENDING={}
NS={}
''')
# Simulate /reload with the same saved database and a fresh addon namespace/module state.
for name in (root / 'CowCraft/CowCraft.toc').read_text().splitlines():
    if name.endswith('.lua'):
        lua.eval('function(src) local f=assert(loadstring(src)); f("CowCraft",NS) end')(
            (root / 'CowCraft' / name).read_text(encoding='utf-8'))
lua.execute('''
NS.CC._OnEvent(NS.CC,"ADDON_LOADED","CowCraft")
assert(NS.RouteOf(NS.charKey,"Alchemy")=="tested")
assert(NS.RouteOf(NS.charKey,"Tailoring")=="tested")
assert(NS.RouteOf("Mr Smythe-Forever","Alchemy")=="tested")
assert(NS.RouteOf(NS.charKey,"Cooking")=="easiest","new/unset profession default after reload")
''')
print('profession isolation, default migration, actual UI/planners, both-route wire/stock/transit/mail and reload passed')
