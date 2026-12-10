"""Current-first conversion stock, actual character readiness and planner integration (mock APIs)."""
import runpy
import sys
from pathlib import Path

sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns, key = NS, NS.charKey
local c = ns.db.chars[key]
local alt = 'Audit Alt-Forever'
function GetBuildInfo() return '1.60.1','71309','',16001 end
function UnitName() return 'Audit Person' end
ns.IsBankOpen=function() return true end
PENDING={}
local realTested, realEasy = ns.CRAFT_GUIDES.Leatherworking, ns.EASIEST_GUIDES.Leatherworking
local function snapshot(skill, spells)
 local r={at=skill,when=time(),list={}}
 for _,sid in ipairs(spells or {2881,20648,20649,20650,22331}) do
  local data=assert(ns.ALL_RECIPES[sid])
  r.list[sid]={out=data[2],made=data[3],mats=data[4],name='conversion '..sid,diff=3}
 end
 return r
end
local function reset(bags, bank, skill, learned)
 skill=skill or 175
 for k in pairs(ns.db.chars) do if k~=key then ns.db.chars[k]=nil end end
 c.name='Audit Crafter' c.level=60
 c.profs={Leatherworking={skill=skill,max=300}} c.bags={} c.bank={}
 c.recipes=learned==false and {} or {Leatherworking=snapshot(skill)}
 c.routes={Leatherworking='easiest'} c.stepsAhead={Leatherworking=1}
 ns.db.account.bank={} ns.db.friends={}
 ns.db.settings.selling=nil ns.db.settings.mailTo={} ns.db.settings.hold={}
 ns.db.settings.filter=false ns.db.settings.tierKeep=nil
 BAGS={[0]={},[6]={},[7]={}}
 for _,v in ipairs(bags or {}) do BAGS[0][#BAGS[0]+1]=v c.bags[v[1]]=(c.bags[v[1]] or 0)+v[2] end
 for _,v in ipairs(bank or {}) do BAGS[6][#BAGS[6]+1]=v c.bank[v[1]]=(c.bank[v[1]] or 0)+v[2] end
 ns.cache=nil
end
local function leveling(id)
 local n=0 for _,v in ipairs(ns.PlanWithdraw('Leatherworking')) do if v.id==id and v.why=='level' then n=n+v.count end end return n
end
-- Real released guide and the precise reported leak, with learned conversions.
reset({},{{4304,125},{4234,750}})
assert(ns.NeedNow('Leatherworking')[4304]==125)
assert(not ns.NeedNow('Leatherworking')[4234] and leveling(4234)==0,'finished current stock prevents precursor withdrawal')
for _,rec in pairs(c.recipes.Leatherworking.list) do rec.diff=1 end
ns.cache=nil
assert(not ns.SkillNeed('Leatherworking')[4234] and leveling(4234)==0,'skill-up planning must not add the same selected-guide conversion again')
reset({},{{4234,750},{2319,1000}})
assert(leveling(4234)==750 and not ns.NeedNow('Leatherworking')[2319] and leveling(2319)==0,'enough Heavy prevents Medium withdrawal')
for _,rec in pairs(c.recipes.Leatherworking.list) do rec.diff=1 end
ns.cache=nil
assert(leveling(4234)==750 and leveling(2319)==0,'coloured conversions do not duplicate chain allocation')

-- A ten-Thick current step and a separate later step: later deficits stay reserve.
local g={source='synthetic current and later',url=realEasy.Alliance.url,easiest=true,steps={
 {from=175,to=176,crafts=2,name='Thick Armor Kit',spell=10487,learn='Trainer',mats={{4304,5}}},
 {from=176,to=200,crafts=10,name='Later craft',learn='Trainer',mats={{4304,5}}}}}
ns.CRAFT_GUIDES.Leatherworking=g ns.EASIEST_GUIDES.Leatherworking={Alliance=g,Horde=g}
for _,case in ipairs({{4234,60},{2319,300},{2318,1200},{2934,3600}}) do
 reset({},{{case[1],case[2]}})
 assert(ns.NeedNow('Leatherworking')[case[1]]==case[2] and leveling(case[1])==case[2],'multi-hop ratio '..case[1])
end
reset({},{{4304,4},{4234,36},{2319,300}})
assert(ns.NeedNow('Leatherworking')[4234]==36 and not ns.NeedNow('Leatherworking')[2319])
assert(leveling(4304)==4 and leveling(4234)==36 and leveling(2319)==0)
reset({},{{4304,4},{4234,60}})
assert(ns.NeedNow('Leatherworking')[4234]==36 and leveling(4234)==60,'intentional whole-stack rounding remains')
reset({},{{4234,30},{2319,150}})
assert(ns.NeedNow('Leatherworking')[2319]==150 and leveling(4234)==30 and leveling(2319)==150)
reset({{4304,10}},{{4234,60}})
assert(not ns.NeedNow('Leatherworking')[4234] and leveling(4234)==0)
reset({},{{4304,10},{4234,300}})
c.stepsAhead.Leatherworking=2 ns.cache=nil
assert(ns.NeedNow('Leatherworking')[4234]==300 and leveling(4234)==300,'multiple selected steps share finished stock once')

-- Missing/unlearned/stale/insufficient-skill records never grant local capability.
reset({{4234,30}},{{4234,30}},175,false)
assert(not ns.AutoProducers(key)[4304] and not ns.NeedNow('Leatherworking')[4234])
assert(ns.Analyze().need[4234] and not ns.BuildSharedDemand()[4234],'unknown precursors are protected, not donated as ready conversions')
assert(ns.ConversionHint(4304,key):find('scan') and ns.ConversionHint(4304,key):find('train'))
assert(not ns.SellPlan()[4234])
for _,v in ipairs(ns.PostList()) do assert(v.id~=4234) end
for _,v in ipairs(ns.VendorSellList()) do assert(v.id~=4234) end
for _,v in ipairs(ns.PlanClearOut()) do assert(v.id~=4234) end
for _,v in ipairs(ns.PlanMail()) do for _,it in ipairs(v.items) do assert(it.id~=4234) end end
-- Static chain metadata must also never imply a learned recipe.
assert(not ns.AutoProducers(key)[2319] and not ns.AutoProducers(key)[4234])
reset({},{{4234,60}})
c.recipes.Leatherworking.list[20650].unlearned=true ns.cache=nil
assert(not ns.AutoProducers(key)[4304] and leveling(4234)==0)
c.recipes.Leatherworking.list[20650].unlearned=nil
c.profs.Leatherworking.skill=174 ns.cache=nil
assert(not ns.AutoProducers(key)[4304])
c.recipes.Leatherworking.at=174
assert(not ns.AutoProducers(key)[4304],'verified trainer minimum still applies to a lower-skill learned record')
c.profs.Leatherworking.skill=175 c.recipes.Leatherworking.at=200 ns.cache=nil
assert(not ns.AutoProducers(key)[4304],'stale higher-skill snapshot is not readiness')

-- An unspecified catalog source is not an authoritative training requirement:
-- Light Leather is Known in the actual guide from skill 1, while its unspecified
-- RSRC row says 20. The character's learned skill-1 scan is the evidence.
reset({}, {}, 1)
c.recipes.Leatherworking=snapshot(1,{2881})
assert(ns.AutoProducers(key)[2318],'learned starting conversion must not be rejected by an unspecified source level')

-- Actual ScanRecipes refresh changes capability immediately; no inferred training.
reset({},{{4234,60}},175,false)
C_TradeSkillUI.GetBaseProfessionInfo=function() return {professionName='Leatherworking',skillLevel=175,maxSkillLevel=300} end
C_TradeSkillUI.GetAllRecipeIDs=function() return {20650} end
local learned=false
C_TradeSkillUI.GetRecipeInfo=function() return {name='Thick Leather',learned=learned,relativeDifficulty=3} end
C_TradeSkillUI.GetRecipeSchematic=function() return {outputItemID=4304,quantityMin=1,quantityMax=1,
 reagentSlotSchematics={{quantityRequired=6,reagents={{itemID=4234}}}}} end
local refresh=ns.RouteNeedsChanged local changes=0
ns.RouteNeedsChanged=function() changes=changes+1 refresh() end
ns.ScanRecipes() assert(not ns.AutoProducers(key)[4304] and changes==1)
ns.ScanRecipes() assert(changes==1,'unchanged scan must not repeatedly broadcast')
learned=true ns.ScanRecipes()
assert(ns.AutoProducers(key)[4304] and leveling(4234)==60)
learned=false ns.ScanRecipes()
assert(not ns.AutoProducers(key)[4304] and leveling(4234)==0 and changes==3,'new unlearned scan invalidates old producer')
learned=true ns.ScanRecipes() assert(ns.AutoProducers(key)[4304] and changes==4)
C_TradeSkillUI.GetAllRecipeIDs=function() return {} end
ns.ScanRecipes() assert(not ns.AutoProducers(key)[4304] and changes==5,'empty ready scan cannot keep stale readiness')
ns.ScanRecipes() assert(changes==5)
C_TradeSkillUI.GetAllRecipeIDs=function() return {20650} end
ns.ScanRecipes() assert(ns.AutoProducers(key)[4304] and changes==6,'a complete scan restores readiness')
ns.RouteNeedsChanged=refresh

-- Capable alt is attributed to that alt, not the insufficient/unscanned character.
reset({{4234,60}},{},175,false)
ns.db.chars[alt]={name='Audit Alt',level=60,class='ROGUE',profs={Leatherworking={skill=175,max=300}},
 bags={},bank={},recipes={Leatherworking=snapshot(175)}}
ns.cache=nil
assert(not ns.AutoProducers(key)[4304] and ns.AutoProducers(alt)[4304])
local need=ns.NeedNow('Leatherworking') assert(not need[4234])
local wants=ns.AccountWants()
assert(wants[alt] and wants[alt].Leatherworking[4234]>=60)
local sent=0 for _,m in ipairs(ns.PlanMail()) do if m.key==alt then for _,it in ipairs(m.items) do if it.id==4234 then sent=sent+it.count end end end end
assert(sent==60 and ns.ConversionHint(4304,key):find('Audit Alt'))

-- Cheapest AH alternatives require this character, preserve direct selected stock,
-- and never let a forced 'make' override readiness.
local price=ns.Price
ns.Price=function(id) return id==4304 and 100 or 1 end
ns.makePick[4304]='make'
local list=ns.CheapestRoutes({{id=4304,qty=10}})
assert(#list==1 and list[1].id==4304 and not list[1].swap,'alt cannot be advertised as local make')
c.recipes.Leatherworking=snapshot(175) ns.cache=nil
list=ns.CheapestRoutes({{id=4304,qty=10}},{[4234]=60})
local raw=0 for _,it in ipairs(list) do if it.id==4234 then raw=raw+it.qty end end
assert(raw==60,'Heavy already reserved for direct work is not free to convert')
ns.makePick={} ns.Price=price

-- Two professions need separate quantities; owned/AH-mail stock is subtracted once.
reset({{4304,3}},{},175,false)
c.profs.Tailoring={skill=175,max=300}
local tg={source='synthetic other profession',steps={{from=175,to=176,crafts=1,name='Other recipe',mats={{4304,7}}}}}
local oldTailor=ns.CRAFT_GUIDES.Tailoring
ns.CRAFT_GUIDES.Tailoring=tg c.routes.Tailoring='tested' ns.cache=nil
local before=ns.InMailbox ns.InMailbox=function(id) return id==4304 and 2 or 0 end
list=ns.AHBuyList(false,false)
local thick for _,it in ipairs(list) do if it.id==4304 then thick=it end end
assert(thick and thick.need==17 and thick.have==3 and thick.mail==2 and thick.qty==12,'sum direct requirements then deduct ownership/mail once')
ns.InMailbox=before ns.CRAFT_GUIDES.Tailoring=oldTailor

-- Direct ExpandChains checks competition across people/steps and batch outputs.
reset({},{{4234,60},{2319,300}})
ns.db.chars[alt]={name='Audit Alt',level=60,profs={Leatherworking={skill=175,max=300}},bags={},bank={},recipes={Leatherworking=snapshot(175)}}
local function use(k,amount,now) return {key=k,name=ns.db.chars[k].name,prof='Leatherworking',skill=175,
 step={from=175,name='test'},amount=amount,now=now,soon=now} end
local demand={[4304]={total=30,uses={use(key,10,true),use(alt,10,true),use(key,10,false)}}}
ns.ExpandChains(demand)
local nowMed,laterMed=0,0
for _,u in ipairs(demand[2319].uses) do if u.soon then nowMed=nowMed+u.amount else laterMed=laterMed+u.amount end end
assert(nowMed==300 and laterMed==300,'ready selected work spends Heavy before later demand, once across characters')

-- All shipped conversion families, including the dynamic Thick/Rugged upgrades.
reset({}, {}, 300)
c.profs={Leatherworking={skill=300,max=300},Mining={skill=300,max=300},Tailoring={skill=300,max=300}}
c.recipes={}
local outputs={} for id in pairs(ns.CHAINS) do outputs[id]=true end outputs[4304]=true outputs[8170]=true
for sid,r in pairs(ns.ALL_RECIPES) do if outputs[r[2]] then
 local src=ns.RSRC[sid]
 if src and src[1]<=300 then
  c.recipes[r[1]]=c.recipes[r[1]] or {at=300,when=time(),list={}}
  c.recipes[r[1]].list[sid]={out=r[2],made=r[3],mats=r[4],name='family '..sid,diff=3}
 end
end end
local ctx=ns.ProductionContext() local count=0
for id in pairs(outputs) do
 local pr=assert(ns.ProducerFor(id,key,ctx),'missing family '..id)
 local u=use(key,2,true) u.prof=pr.prof u.skill=300
 local d={[id]={total=2,uses={u}}}
 ns.ExpandChains(d,function() return 0 end,ctx,false)
 for _,m in ipairs(pr.mats) do
  local qty=0 for _,v in ipairs(d[m[1]].uses) do if v.via==id then qty=qty+v.amount end end
  assert(qty==math.ceil(2/pr.made)*m[2],'family ratio '..id)
 end
 count=count+1
end
assert(count==24,'inventory all 22 static chains plus Thick and Rugged')
local u=use(key,1,true) u.prof='Mining'
demand={[2841]={total=2,uses={u,use(key,1,true)}}} demand[2841].uses[2].prof='Mining'
ns.ExpandChains(demand,function() return 0 end,ctx,false)
assert(demand[2840].total==1 and demand[3576].total==1,'one Bronze batch covers two one-unit uses')
-- Both-route donation groups also reuse a known batch's excess across characters.
local oldMining, oldMiningEasy=ns.CRAFT_GUIDES.Mining,ns.EASIEST_GUIDES.Mining
local bronzeSid
for sid,r in pairs(ns.ALL_RECIPES) do if r[2]==2841 then bronzeSid=sid break end end
local bronze=ns.ALL_RECIPES[bronzeSid]
local mg={steps={{from=65,to=66,crafts=1,name='Synthetic Bronze use',mats={{2841,1}}}}}
ns.CRAFT_GUIDES.Mining=mg ns.EASIEST_GUIDES.Mining={Alliance=mg,Horde=mg}
reset({}, {}, 65)
c.profs={Mining={skill=65,max=300}}
c.recipes={Mining={at=65,list={[bronzeSid]={name='Bronze',out=2841,made=bronze[3],mats=bronze[4]}}}}
ns.db.chars[alt]={name='Audit Alt',level=60,profs={Mining={skill=65,max=300}},bags={},bank={},recipes=c.recipes}
local shared=ns.BuildSharedDemand()
assert(shared[2840].total==1 and shared[3576].total==1,'shared groups cannot request two Bronze batches for two units')
ns.CRAFT_GUIDES.Mining=oldMining ns.EASIEST_GUIDES.Mining=oldMiningEasy
-- Main Guide exposes missing-conversion guidance without triggering a recursive refresh.
reset({},{{4234,60}},175,false)
ns.Toggle('guide','Leatherworking')
local hint=false for _,t in ipairs(OUT) do if type(t)=='string' and t:find('Conversion unverified',1,true) then hint=true end end
assert(hint,'guide tells player to scan/train')
OUT={} ns.Toggle('mats')
for _,t in ipairs(OUT) do assert(not (type(t)=='string' and t:find('CowCraft error',1,true)),'Mats view must render protected conversion reserve') end
ns.CRAFT_GUIDES.Leatherworking=realTested ns.EASIEST_GUIDES.Leatherworking=realEasy
''')
print('real-guide stock priority, learned readiness/scan/alt, reserve/mail/sale/AH and all conversion families passed')
