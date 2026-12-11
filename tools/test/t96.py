"""Character-aware acquisition journeys, real data, boundaries, pins and reproduction."""
import json,runpy,subprocess,sys
from pathlib import Path
sys.argv=['t96'];sys.dont_write_bytecode=True
root=Path(__file__).resolve().parents[2]
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;Auctionator=nil;TSM_API=nil
local level=42;UnitLevel=function()return level end
ns.me.profs.Skinning={skill=281,max=300,seen=time()};ns.me.level=42
local p=ns.FarmPlan(4304);assert(p.best.zone=='Dustwallow Marsh' and not p.best.blocked)
local un=false;for _,e in ipairs(p.candidates)do if e.zone=="Un'Goro Crater" then un=true;assert(e.blocked and e.why:find('too high')) end end;assert(un)
assert(p.best.required<=281 and p.best.required>=200 and p.best.why:find('your scan 281'))
level=60;assert(ns.FarmPlan(4304).best.zone=="Un'Goro Crater",'documented pure-Thick priority can win when combat level permits')
level=42;ns.me.profs.Skinning.skill=100
for _,e in ipairs(ns.FarmPlan(4304).candidates)do assert(e.blocked and e.why:find('more gathering skill')) end
ns.me.profs.Skinning=nil;assert(ns.FarmPlan(4304).best.blocked and ns.FarmPlan(4304).best.why:find('learn Skinning'))
ns.me.profs.Skinning={skill=281,max=300};assert(ns.FarmPlan(4304).best.uncertain,'unknown scan age not fresh')
ns.me.profs.Skinning.seen=time()-86400;assert(ns.FarmPlan(4304).best.uncertain and ns.FarmPlan(4304).best.why:find('1d old'))
ns.me.profs.Skinning.seen=time()
local alt='Own Gatherer-Forever';ns.db.chars[alt]={name='Own Gatherer Fullname',level=20,levelSeen=time()-86400,faction='Horde',profs={Skinning={skill=281,max=300,seen=time()-86400}},recipes={},bags={},bank={}}
local a=ns.FarmPlan(4304,alt);assert(a.best.blocked and a.context:find('Own Gatherer Fullname') and a.context:find('recorded alt'))
ns.db.chars[alt].level=60;assert(not ns.FarmPlan(4304,alt).best.blocked and ns.FarmPlan(4304,alt).best.uncertain,'alt is a recorded fit, not live capability')
level=nil;ns.me.level=nil;assert(ns.FarmPlan(4304).best.uncertain);level=42;ns.me.level=42
for lv,need in pairs({[1]=1,[10]=1,[11]=10,[19]=90,[20]=100,[42]=210,[60]=300})do assert(ns.SkinSkillForLevel(lv)==need)end
-- Node minimum skill never comes from a combat-level formula. Nearby levels are
-- evidence, not permission: missing local danger remains Verify first.
ns.me.profs.Herbalism={skill=1,max=75,seen=time()}
local herb=ns.FarmPlan(765);assert(#herb.candidates>0)
for _,e in ipairs(herb.candidates)do if e.kind=='herb' then assert(e.required==1)end end
local old=ns.FARM_DATA[900001]
ns.FARM_DATA[900001]={{id=1,target='Test herb',kind='herb',skill=1,zone='Unknown dangers',map=1429,x=10,y=20,editorial=true,source='fixture',confidence='fixture'}}
assert(ns.FarmPlan(900001).best.uncertain and ns.FarmPlan(900001).best.why:find('enemy levels unknown'))
ns.FARM_DATA[900001][1].riskA={lo=50,hi=60,elite=false};assert(ns.FarmPlan(900001).best.blocked,'gathering skill does not authorize high enemies')
ns.FARM_DATA[900001]=old
ns.me.profs.Mining={skill=1,max=75,seen=time()}
local ore=ns.FarmPlan(2770);assert(#ore.candidates>0 and ore.best.prof=='Mining')
ns.me.profs.Fishing={skill=300,max=300,seen=time()}
local fish=ns.FarmPlan(6358);assert(#fish.candidates>0)
for _,e in ipairs(fish.candidates)do assert(e.required==nil and e.uncertain,'pool skill not invented from NPC or zone level')end
-- Opposing-faction farm hints do not make friendly NPCs farmable.
ns.me.faction='Alliance'
for _,e in ipairs(ns.FarmPlan(2592).candidates)do if e.target:find('Hillsbrad Farm')then assert(e.blocked)end end
local vendor=ns.FarmPlan(2320);assert(vendor.alternatives[1].kind=='vendor')
local craft=ns.FarmPlan(2996);local found=false
for _,e in ipairs(craft.alternatives)do if e.kind=='process'then found=true;assert(not e.why:find('Recorded learned'))end end;assert(found)
ns.me.profs.Tailoring={skill=75,max=150,seen=time()};ns.me.recipes.Tailoring={at=75,list={[2963]={out=2996,made=1,mats={{2589,2}}}}}
local learned=false;for _,e in ipairs(ns.FarmPlan(2996).alternatives)do if e.why:find('Recorded learned')then learned=true end end;assert(learned)
local de=false;for _,e in ipairs(ns.FarmPlan(10940).alternatives)do if e.why:find('disenchant')then de=true end end;assert(de)
assert(ns.FarmPlan(17012).alternatives[1] and ns.FarmText(17012):find('No verified farm'))
assert(not ns.FarmPlan(999999).best and ns.FarmPlan(999999).alternatives[1].kind=='unknown')
-- Every catalog material has an honest path; no addon dependency or game action.
for _,id in ipairs(ns.FARM_MATERIALS)do local v=ns.FarmPlan(id);assert(v.best or #v.alternatives>0);assert(ns.FarmText(id))end
-- Real slash entry, compact dialog, full Details and native optional map pins.
local dialog;ns.Dialog=function(d)dialog=d end
SlashCmdList.COWCRAFT('farm 4304');assert(dialog and dialog.title:find('farm / acquisition') and #dialog.rows<=9)
local details=dialog.rows[2].action;details.fn();assert(dialog.title:find('Details') and #dialog.rows>9)
local pin;for _,r in ipairs(dialog.rows)do if r.action and r.action.text=='Pin'then pin=r.action;assert(r.tip:find('http'));break end end;assert(pin)
C_Map=nil;pin.fn() -- documented coordinate fallback, no required map addon/API
local point;C_Map={SetUserWaypoint=function(p)point=p end};UiMapPoint={CreateFromCoordinates=function(m,x,y)return {map=m,x=x,y=y}end}
pin.fn();assert(point and point.x>=0 and point.x<=1 and point.y>=0 and point.y<=1)
SlashCmdList.COWCRAFT('farm |Hitem:4304:0|h[Thick Leather]|h');assert(dialog.title:find('farm / acquisition'))
local choose=dialog.rows[1].action;choose.fn();local selected
for _,r in ipairs(dialog.rows)do if r.cells[1]=='Own Gatherer Fullname'then selected=r.action end end;assert(selected);selected.fn();assert(dialog.sub:find('Own Gatherer Fullname'))
-- Absent/malformed pin facts never fabricate coordinates or offer Pin.
ns.FARM_DATA[900001]={{id=1,target='Unmapped target',kind='drop',source='fixture',confidence='unknown'}}
ns.ShowFarm(900001,nil,true);assert(not dialog.rows[1].action and dialog.rows[1].cells[2]:find('pin unavailable'))
ns.FARM_DATA[900001]=nil
local build=GetBuildInfo;GetBuildInfo=function()return '','','',11509 end
assert(not ns.FarmPlan(4304).best and ns.FarmPlan(4304).alternatives[1].why:find('client ruleset'))
GetBuildInfo=build
local originalPlan=ns.ShoppingPlan;ns.ShoppingPlan=function()return {{id=4304,qty=5}},{}end
ns.AHOpen=function()return false end;ns.ShowShopping(alt,'Leatherworking',1)
assert(dialog.rows[1].action.text=='Sources');dialog.rows[1].action.fn();assert(dialog.sub:find('Own Gatherer Fullname'),'shopping uses the selected character')
ns.ShoppingPlan=originalPlan
-- Actual guide material rows expose the same service, retaining stock / learned
-- recipes as data, not changing any route/mail/craft decision merely by viewing.
local before=ns.me.recipes.Tailoring.list[2963];ns.Toggle('guide','Tailoring')
local clicked=false
for _,f in ipairs(FRAMES)do local e=rawget(f,'e');if e and e.item and e.onClick then e.onClick();clicked=true;break end end
assert(clicked and ns.me.recipes.Tailoring.list[2963]==before)
local prior=ns.me.levelSeen;ns.CC._OnEvent(ns.CC,'PLAYER_LEVEL_UP',43);assert(ns.me.level==43 and ns.me.levelSeen>=prior)
''')
data=json.loads((root/'tools/gen/farm_sources.json').read_text(encoding='utf8'))
assert len(data['materials'])==544
assert len({str(i) for i in data['materials'] if data['farms'].get(str(i))})==247
assert not ({1459,1460,1461}&set(data['reviewed_outdoor_maps']))
for rows in data['farms'].values():
    for e in rows:
        assert e['map'] in data['reviewed_outdoor_maps'] and 0<=e['x']<=100 and 0<=e['y']<=100
        assert e['source'] and e['confidence'] and 'perHour' not in e
assert 718 in data['excluded_instance_areas'] and 1581 in data['excluded_instance_areas']
subprocess.run([sys.executable,str(root/'tools/gen/farms.py'),'--check'],cwd=root,check=True)
print('level42/281 fit, all-material journeys, unknowns, factions, processing, UI/pins and pinned reproduction passed')
