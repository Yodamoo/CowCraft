"""Reproduce legacy generated tables without claiming new source verification.

--check builds in isolation; --write updates generated files. Importing a reviewed
replacement requires --capture DIR --revision REV --source URL and creates new
explicit baseline hashes. It never fetches data or executes imported Lua.
"""
import argparse,hashlib,json,shutil,subprocess,sys,tempfile
from pathlib import Path
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[1]
NAMES=['GuideData.lua','GatherData.lua','SourceData.lua','TrainerData.lua','MatSources.lua','RecipeSources.lua']
MARKERS={'GuideData.lua':'-- EASIEST START (tools/gen/easiest.py)','RecipeSources.lua':'-- BEGIN all-recipes'}
def normalized(p):return p.read_text(encoding='utf-8').replace('\r\n','\n')
def sha(s):return hashlib.sha256(s.encode()).hexdigest()
def main():
 a=argparse.ArgumentParser(description=__doc__);a.add_argument('--check',action='store_true');a.add_argument('--write',action='store_true');a.add_argument('--capture',type=Path);a.add_argument('--revision');a.add_argument('--source');args=a.parse_args()
 if args.capture:
  if not args.revision or not args.source:a.error('capture requires explicit reviewed revision and source URL')
  (HERE/'legacy').mkdir(exist_ok=True);files={}
  for name in NAMES:
   s=normalized(args.capture/name);marker=MARKERS.get(name)
   if marker:s=s[:s.index(marker)].rstrip('\n')+'\n'
   (HERE/'legacy'/name).write_text(s,encoding='utf-8');files[name]=sha(s)
  pins={'schema':1,'revision':args.revision,'source':args.source,'status':'Pinned legacy baseline. Original upstream generation provenance is incomplete; this does not establish freshness or full-game accuracy. Review imported evidence before accepting updates.','files':files}
  (HERE/'legacy_sources.json').write_text(json.dumps(pins,indent=2)+'\n',encoding='utf-8');print('Captured reviewed legacy baseline');return
 pins=json.loads((HERE/'legacy_sources.json').read_text(encoding='utf-8'))
 for name in NAMES:assert sha(normalized(HERE/'legacy'/name))==pins['files'][name],f'Unreviewed baseline change: {name}'
 with tempfile.TemporaryDirectory(prefix='cowcraft-data-') as td:
  target=Path(td);(target/'CowCraft').mkdir();(target/'tools/gen').mkdir(parents=True)
  for name in NAMES:shutil.copyfile(HERE/'legacy'/name,target/'CowCraft'/name)
  for name in ['allrecipes.py','wh_recipes.txt','easiest.py','easiest.json','trainers.py','trainer_sources.json','trainer_tiers.json']:shutil.copyfile(HERE/name,target/'tools/gen'/name)
  subprocess.run([sys.executable,str(target/'tools/gen/allrecipes.py'),str(target/'tools/gen/wh_recipes.txt'),str(target/'CowCraft/RecipeSources.lua')],check=True)
  subprocess.run([sys.executable,str(target/'tools/gen/easiest.py')],check=True)
  subprocess.run([sys.executable,str(target/'tools/gen/trainers.py'),'--write'],check=True)
  for name in NAMES:
   s=normalized(target/'CowCraft'/name)
   if args.write:(ROOT/'CowCraft'/name).write_text(s,encoding='utf-8')
   else:assert s==normalized(ROOT/'CowCraft'/name),f'Generated data differs: {name}'
 print('Six outputs reproduced exactly: five legacy baselines plus pinned Forever trainer relations.')
if __name__=='__main__':main()
