"""Pinned Forever trainer/recipe relations. Import static source text; never execute it."""
import argparse,hashlib,json,re,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
PROFS={'Alchemy':[2259,3101,3464,11611],'Blacksmithing':[2018,3100,3538,9785],'Enchanting':[7411,7412,7413,13920],'Engineering':[4036,4037,4038,12656],'Leatherworking':[2108,3104,3811,10662],'Tailoring':[3908,3909,3910,12180],'Cooking':[2550,3102,3413,18260],'First Aid':[3273,3274,7924,10846],'Fishing':[7620,7731,7732,18248],'Herbalism':[2366,2368,3570,11993],'Mining':[2575,2576,3564,10248],'Skinning':[8613,8617,8618,10768]}
def literal(v):
 if isinstance(v,str):return json.dumps(v,ensure_ascii=False)
 if isinstance(v,bool):return 'true' if v else 'false'
 if isinstance(v,(int,float)):return str(v)
 if isinstance(v,list):return '{'+','.join(literal(x) for x in v)+'}'
 return '{'+','.join('['+literal(k)+']='+literal(x) for k,x in sorted(v.items(),key=lambda p:str(p[0])))+'}'
def capture(src,revision,url):
 assert re.fullmatch(r'[0-9a-f]{40}',revision),'Pin a full reviewed upstream commit'
 raw={};hashes={}
 for name in ['Data']+[x.replace(' ','') for x in PROFS]:
  b=(src/(name+'.lua')).read_bytes();hashes[name+'.lua']=hashlib.sha256(b).hexdigest();raw[name]=b.decode('utf8')
 sources={}
 for line in raw['Data'].splitlines():
  m=re.match(r'^s\[(\d+)\]=\{kind="npc",id=(\d+),name="((?:[^"\\]|\\.)*)"(.*)$',line)
  if not m:continue
  sid,nid,name,rest=m.groups();side=re.search(r',side="([^"]+)"',rest)
  assert not side or side.group(1) in ('Alliance','Horde','Neutral','Both'),'Unreviewed faction value'
  n={'id':int(nid),'name':json.loads('"'+name+'"'),'faction':{'Alliance':'A','Horde':'H'}.get(side.group(1) if side else '', 'both')}
  area=re.search(r'places=\{\{area=(\d+)',rest);mp=re.search(r',map=(\d+),pins=\{(-?[\d.]+),(-?[\d.]+)',rest)
  if mp:
   mapid,x,y=int(mp[1]),float(mp[2]),float(mp[3]);assert 0<=x<=100 and 0<=y<=100;n.update(map=mapid,x=x,y=y)
  elif area:n['zone']={'1337':'Uldaman (inside the dungeon)','722':'Razorfen Downs (inside the dungeon)'}.get(area[1]) or 'Area '+area[1]+' (location unverified)'
  else:n['zone']='Location unverified'
  sources[int(sid)]=n
 npcs={};profs={};missing=[]
 for prof in PROFS:
  recipes={};rankspells=dict(zip(PROFS[prof],[75,150,225,300]));rankcaps={}
  for line in raw[prof.replace(' ','')].splitlines():
   m=re.match(r'^r\[(\d+)\]=\{.*?trainers=\{([\d,]+)\}',line)
   if not m:continue
   rid=int(m[1]);ids=[]
   for sid in map(int,m[2].split(',')):
    n=sources.get(sid)
    if not n:missing.append({'profession':prof,'spell':rid,'source_index':sid});continue
    nid=n['id'];assert str(nid) not in npcs or npcs[str(nid)]==n
    npcs[str(nid)]=n;ids.append(nid)
    if rid in rankspells:rankcaps.setdefault(str(nid),[]).append(rankspells[rid])
   ids=sorted(set(ids));assert str(rid) not in recipes or recipes[str(rid)]==ids,'Conflicting duplicate trainer relation'
   recipes[str(rid)]=ids
  profs[prof]={'recipes':recipes,'rank_caps':{k:sorted(set(v)) for k,v in rankcaps.items()}}
 return {'schema':1,'ruleset':'Forever/Camelot','source':url,'revision':revision,'raw_sha256':hashes,'npcs':npcs,'professions':profs,'unresolved_sources':missing,'license':(src/'LICENSE').read_text(encoding='utf8')}
RANKS=[75,150,225,300]
def skills(root):
 return {a:int(b) for a,b in re.findall(r'^\[(\d+)\]=\{(\d+),"',(root/'CowCraft/RecipeSources.lua').read_text(encoding='utf8'),re.M)}
def reviewed(data,tiers,skill):
 """Apply the reviewed rank table (trainer_tiers.json) to the upstream relations.
 Upstream credits several NPCs with ranks and recipes they do not offer, so a recipe's rank is the
 lowest one among NPCs whose upstream rank agrees with the review, raised to the rank its skill
 needs, and only NPCs teaching that rank stay."""
 out={}
 for prof,p in data['professions'].items():
  t=tiers['professions'][prof];known={n for ids in p['recipes'].values() for n in ids}
  assert known=={int(n) for n in t},'Trainer rank review does not match NPCs: '+prof
  ranks={int(n):e['ranks'] for n,e in t.items()};status={int(n):e['status'] for n,e in t.items()}
  assert all(set(r)<=set(RANKS) and bool(r)==(status[n]=='rank') for n,r in ranks.items())
  up={n:max(p['rank_caps'].get(str(n),[75])) for n in known}
  spells=dict(zip(PROFS[prof],RANKS));recipes={};level={}
  for rid,ids in p['recipes'].items():
   if int(rid) in spells:tier=spells[int(rid)]
   else:tier=min([max(ranks[n]) for n in ids if ranks[n] and max(ranks[n])==up[n]] or [0])
   need=next((c for c in RANKS if c>=skill.get(rid,0)),300)
   if tier and tier<need and any(need in ranks[n] for n in ids):tier=need
   keep=[n for n in ids if tier in ranks[n]]
   if keep:
    # name the lowest rank that covers the recipe when these trainers teach that one as well
    level[rid]=need if need<tier and all(need in ranks[n] for n in keep) else tier
    keep+=[n for n in ids if status[n]=='special']
   recipes[rid]=sorted(keep or ids)
  out[prof]={'recipes':recipes,'level':level,'ranks':ranks,'gate':{int(n):e['gate'] for n,e in t.items() if 'gate' in e}}
 return out
def generate(data,tiers,skill):
 assert data['schema']==1 and data['ruleset']=='Forever/Camelot'
 lines=['--[['+data['license']+']]','-- Generated by tools/gen/trainers.py from pinned Forever/Camelot community data.', '-- Ranks and recipe teachers corrected by the reviewed tools/gen/trainer_tiers.json; not live availability.', '-- MIT upstream attribution/provenance: tools/gen/TRAINER-SOURCES.md and TRAINER-LICENSE.txt.', 'local _,ns=...','ns.TRAINER_NPCS={}']
 for nid,n in sorted(data['npcs'].items(),key=lambda x:int(x[0])):lines.append('ns.TRAINER_NPCS['+nid+']='+literal(n))
 lines+=['ns.TRAINERS={}','ns.TRAINER_TEACHES={}','-- rank a trainer must teach to offer the recipe (75 Apprentice, 150 Journeyman, 225 Expert, 300 Artisan)','ns.TRAINER_LEVEL={}','ns.TRAINER_NOTES={}']
 for prof,p in sorted(reviewed(data,tiers,skill).items()):
  rows=[]
  for nid in sorted(p['ranks']):
   n=dict(data['npcs'][str(nid)]);caps=p['ranks'][nid];n['cap']=max(caps or [0]);n['ranks']={c:True for c in caps}
   if nid in p['gate']:n['gate']=p['gate'][nid]
   rows.append(n)
  lines.append('ns.TRAINERS['+literal(prof)+']='+literal(rows))
  lines.append('ns.TRAINER_TEACHES['+literal(prof)+']={'+','.join('['+rid+']='+literal(ids) for rid,ids in sorted(p['recipes'].items(),key=lambda x:int(x[0])))+'}')
  lines.append('ns.TRAINER_LEVEL['+literal(prof)+']={'+','.join('['+rid+']='+str(c) for rid,c in sorted(p['level'].items(),key=lambda x:int(x[0])))+'}')
 return '\n'.join(lines)+'\n'
def coverage(data,root):
 catalog={}
 for rid,prof in re.findall(r'^\[(\d+)\]=\{\d+,"T",\d+,"([^"]+)"\}',(root/'CowCraft/RecipeSources.lua').read_text(encoding='utf8'),re.M):catalog.setdefault(prof,[]).append(rid)
 lines=['# Trainer source coverage','', 'Generated from pinned Forever/Camelot community data, revision '+data['revision']+'.', '', '| Profession | Recorded recipe/rank spell IDs | Existing catalog trainer tags | Tags with explicit NPC relations |', '|---|---:|---:|---:|']
 gaps=[]
 for prof,p in sorted(data['professions'].items()):
  tagged=catalog.get(prof,[]);missing=[rid for rid in tagged if not p['recipes'].get(rid)];gaps+= [(prof,rid) for rid in missing]
  lines.append('| '+prof+' | '+str(len(p['recipes']))+' | '+str(len(tagged))+' | '+str(len(tagged)-len(missing))+' |')
 lines+=['',str(len(data['npcs']))+' distinct recorded NPCs; '+str(len(data['unresolved_sources']))+' unresolved upstream source indices in this snapshot.', '', 'Unmatched existing trainer tags: '+(', '.join(p+'/'+r for p,r in gaps) or 'none in the current catalog')+'.', '', 'These are catalog/snapshot coverage counts, not a full-game census or proof that an NPC currently offers a recipe. Rank spells and recipe spells are distinct relations. Prerequisite quests, specialization, level, filters and patch state can still affect a live trainer. Additional NPCs without recorded rank training are labeled access-unverified; a short suggestion prefers a rank-teaching NPC only when it also has the exact recipe relation. Map pins reproduce recorded map/coordinates; no live travel was tested. Other source kinds and missing future recipes remain outside these counts.']
 return '\n'.join(lines)+'\n'
def main():
 a=argparse.ArgumentParser(description=__doc__);a.add_argument('--import',dest='src',type=Path);a.add_argument('--revision');a.add_argument('--source');a.add_argument('--write',action='store_true');a.add_argument('--check',action='store_true');a.add_argument('--root',type=Path,default=ROOT);args=a.parse_args();pin=args.root/'tools/gen/trainer_sources.json'
 if args.src:
  if not args.revision or not args.source:a.error('import requires explicit revision and source URL')
  data=capture(args.src,args.revision,args.source);pin.write_text(json.dumps(data,ensure_ascii=False,indent=2,sort_keys=True)+'\n',encoding='utf8')
 else:data=json.loads(pin.read_text(encoding='utf8'))
 tiers=json.loads((args.root/'tools/gen/trainer_tiers.json').read_text(encoding='utf8'));text=generate(data,tiers,skills(args.root));target=args.root/'CowCraft/TrainerData.lua';report=coverage(data,args.root);reportpath=args.root/'tools/gen/TRAINER-COVERAGE.md'
 if args.write:target.write_text(text,encoding='utf8');reportpath.write_text(report,encoding='utf8')
 elif args.check:
  assert target.read_text(encoding='utf8').replace('\r\n','\n')==text,'Trainer data differs: regenerate/review'
  assert reportpath.read_text(encoding='utf8')==report,'Trainer coverage differs: regenerate/review'
 else:sys.stdout.write(text)
 print('Trainer relations: '+', '.join(p+':'+str(len(v['recipes'])) for p,v in data['professions'].items()),file=sys.stderr)
if __name__=='__main__':main()
