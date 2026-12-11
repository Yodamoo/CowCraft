"""Exact trainer relations, faction/nearest/rank separation and source reproducibility."""
import runpy,sys,subprocess
from pathlib import Path
sys.argv=['t93'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;local key=ns.charKey;ns.db.chars[key].faction='Alliance'
local function has(list,id) for _,t in ipairs(list or {}) do if t.id==id then return true end end return false end
assert(ns.TRAINER_NPCS[4212].name=='Telonis' and ns.TRAINER_NPCS[4212].map==1457)
for _,skill in ipairs({0,74,75,149,150,174,175,199,200,205,210,224,225,299,300}) do
 local pants=ns.TrainersFor('Leatherworking',skill,'Alliance',nil,10548)
 assert(not has(pants,4212) and has(pants,11097),'NPC title/cap/route step cannot substitute for exact recipe')
 assert(has(ns.TrainersFor('Leatherworking',skill,'Alliance',nil,10507),4212),'valid Telonis recipe remains')
end
local text=ns.RecipeSourceText('Leatherworking',10548,key,true);assert(text:find('Drakk Stonehand') and not text:find('Telonis') and text:find('205'))
assert(not ns.RecipeSourceText('Leatherworking',10558,key,false):find('Telonis'))
assert(has(ns.TrainersFor('Leatherworking',125,'Alliance',225),4212))
assert(not has(ns.TrainersFor('Leatherworking',200,'Alliance',300),4212) and has(ns.TrainersFor('Leatherworking',200,'Alliance',300),11097))
ns.db.chars[key].faction='Horde';text=ns.RecipeSourceText('Leatherworking',10548,key,false);assert(text:find('Hahrana Ironhide') and not text:find('Drakk Stonehand') and not text:find('Telonis'))
text=ns.TrainerText('Leatherworking',205,nil,nil,10,10548);assert(text:find('[Alliance]',1,true) and text:find('[Horde]',1,true))
assert(ns.TrainerText('Leatherworking',205,'Neutral',nil,10,10548):find('[Horde]',1,true))
assert(ns.TrainerText('Leatherworking',100,'Alliance',nil,2,99999999):find('not verified'))
-- Real nearest sorter may reorder actual teachers, never add a nearer wrong NPC.
CreateVector2D=function(x,y) return {x=x,y=y} end
C_Map={};C_Map.GetWorldPosFromMapPos=function(map,p) return 1,{x=map==1425 and 0 or 100,y=0} end
ns.PlayerWorldPos=function() return 1,0,0 end
local nearest=ns.TrainersFor('Leatherworking',205,'Alliance',nil,10548);assert(nearest[1].id==11097 and not has(nearest,4212))
-- Every recorded trainer recipe and all twelve professions use the same membership path.
local count,profs=0,0
for prof,recipes in pairs(ns.TRAINER_TEACHES) do
 profs=profs+1
 for rid,ids in pairs(recipes) do
  local allowed={};for _,id in ipairs(ids) do allowed[id]=true end
  for _,faction in ipairs({'Alliance','Horde'}) do
   local list=ns.TrainersFor(prof,200,faction,nil,rid)
   for _,t in ipairs(list) do assert(allowed[t.id] and (t.faction=='both' or t.faction==(faction=='Alliance' and 'A' or 'H'))) end
  end
  count=count+1
 end
end
assert(profs==12 and count==504)
-- Exact upstream teacher data must not manufacture learned recipe readiness.
local c=ns.db.chars[key];c.profs={Leatherworking={skill=225,max=225}};c.recipes={};local rec={unlearned=true,mats={{4304,14}},out=8193,made=1}
assert(not ns.RecipeReady(key,'Leatherworking',10548,rec,{at=225,when=time(),list={[10548]=rec}}))
assert(not ns.RecipeReady(key,'Leatherworking',10548,nil,nil))
-- Render the shipped Tested and Easiest guide source paths, not just a formatter.
c.faction='Alliance';c.level=50;ns.charFaction='Horde'
local hint=ns.RankHint('Leatherworking',225,225,c);assert(hint:find('Drakk Stonehand') and not hint:find('Hahrana'),'viewed character faction')
for _,route in ipairs({'tested','easiest'}) do
 c.routes={Leatherworking=route};c.profs.Leatherworking.skill=route=='tested' and 210 or 211;ns.cache=nil;OUT={}
 ns.Toggle('guide','Leatherworking');local rendered=table.concat(OUT,'\n')
 assert(rendered:find('Drakk Stonehand') and not rendered:find('Telonis'),'real shipped current guide source')
end
-- Never present Forever relations as verified Classic/Era trainer offers.
local build=GetBuildInfo;GetBuildInfo=function() return '','','',11509 end
assert(#ns.TrainersFor('Leatherworking',205,'Alliance',nil,10548)==0 and ns.TrainerText('Leatherworking',205,'Alliance',nil,2,10548):find('client ruleset'))
GetBuildInfo=build
-- Unknown profession / faction-only gaps remain explicit, without invented pins.
assert(ns.TrainerText('Nonexistent',250,'Alliance',nil,2,10548):find('not verified'))
''')
root=Path(__file__).resolve().parents[2]
subprocess.run([sys.executable,str(root/'tools/gen/trainers.py'),'--check'],cwd=root,check=True)
print('Darnassus recipe/rank reproduction, 504 relations/12 professions, factions, nearest, unknowns and no phantom learning passed')
