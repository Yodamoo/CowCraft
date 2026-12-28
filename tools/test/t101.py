"""Every trainer named for a rank or recipe teaches that rank (reviewed table), for all professions."""
import json,runpy,sys
from pathlib import Path
sys.argv=['t101'];sys.dont_write_bytecode=True
root=Path(__file__).resolve().parents[2]
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
tiers=json.loads((root/'tools/gen/trainer_tiers.json').read_text(encoding='utf8'))['professions']
NEXT={'Journeyman':75,'Expert':150,'Artisan':225,'Master':300}
for prof,npcs in tiers.items():
    for n,e in npcs.items():
        if e['basis']=='title':assert e['ranks']==[NEXT[e['title'].split()[0]]],(prof,n,e)
lua.globals().REVIEW=lua.table_from({p:lua.table_from({int(n):lua.table_from({c:True for c in e['ranks']}) for n,e in t.items()}) for p,t in tiers.items()})
lua.execute(r'''
local ns=NS;local key=ns.charKey;local c=ns.db.chars[key]
local function names(s,...) for _,n in ipairs({...}) do assert(s:find(n,1,true),n..' missing in: '..s) end end
local function never(s,...) for _,n in ipairs({...}) do assert(not s:find(n,1,true),n..' wrongly in: '..s) end end
-- Bob's screenshots: Tailoring 75/75, level 10+, Stormwind.
c.faction='Alliance';c.level=20
local hint=ns.RankHint('Tailoring',75,75,c)
names(hint,'Learn Journeyman from ');never(hint,'Lawrence Schneider','Georgio Bolero')
local text=ns.TrainerText('Tailoring',75,'Alliance',150,50);names(text,'Sellandus','Jormund Stonebrow',"Me'lynn");never(text,'Lawrence Schneider','Georgio Bolero','Eldrin','Timothy')
text=ns.TrainerText('Tailoring',150,'Alliance',225,50);names(text,'Georgio Bolero','Charles Worth');never(text,'Sellandus','Lawrence Schneider')
text=ns.TrainerText('Tailoring',225,'Alliance',300,50);names(text,'Timothy Worthington');never(text,'Georgio Bolero','Meilosh')
text=ns.RecipeSourceText('Tailoring',3839,key,true) -- Bolt of Silk Cloth, 100
names(text,'needs 100','teach Journeyman Tailoring');never(text,'Lawrence Schneider','Georgio Bolero','recorded Forever')
-- Every rank and recipe, both factions: named rank trainers teach that rank.
local faction={Alliance='A',Horde='H'}
local checked=0
for prof,list in pairs(ns.TRAINERS) do
 for _,t in ipairs(list) do
  for cap in pairs(t.ranks) do assert(REVIEW[prof][t.id][cap],prof..' '..t.name) end
  for cap in pairs(REVIEW[prof][t.id]) do assert(t.ranks[cap],prof..' '..t.name) end
 end
 for fac in pairs(faction) do
  for _,cap in ipairs({150,225,300}) do
   local rank=({[150]='Journeyman',[225]='Expert',[300]='Artisan'})[cap]
   local got=ns.TrainersFor(prof,cap-75,fac,cap)
   for _,t in ipairs(got) do assert(REVIEW[prof][t.id][cap]) end
   c.faction=fac;c.level=60;local h=ns.RankHint(prof,cap-75,cap-75,c)
   if ns.RankSourceText(prof,rank,fac) then names(h,rank=='Expert' and 'the book' or 'the quest') else assert(#got>0,prof..rank..fac) end
   never(h,'not verified')
  end
  for rid in pairs(ns.TRAINER_TEACHES[prof]) do
   local level=ns.TRAINER_LEVEL[prof][rid]
   if level then for _,t in ipairs(ns.TrainersFor(prof,0,fac,nil,rid)) do assert(t.cap==0 or REVIEW[prof][t.id][level],prof..' '..rid..' '..t.name);checked=checked+1 end end
  end
 end
end
assert(checked>1000)
-- Books and quests name the right faction's NPC; quest-chain trainers come last.
names(ns.RankSourceText('Cooking','Expert','Alliance'),'Shandrina');never(ns.RankSourceText('Cooking','Expert','Alliance'),'Wulan')
names(ns.RankSourceText('First Aid','Artisan','Horde'),'Gregory Victor','225');names(ns.RankSourceText('Fishing','Expert',nil),'Old Man Heming')
assert(not ns.RankSourceText('Cooking','Journeyman','Alliance') and not ns.RankSourceText('Tailoring','Expert','Alliance'))
local lw=ns.TrainersFor('Leatherworking',150,'Alliance',225);assert(lw[1].name=='Telonis' and lw[#lw].name=='Jarael')
assert(ns.RankLevel('Fishing',150)==20 and ns.RankLevel('Mining',150)==10)
''')
print('all trainer ranks match the reviewed table; reported Tailoring case, recipes, books and quests passed')
