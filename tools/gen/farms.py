"""Reproduce material acquisition facts; --refresh uses reviewed QuestieDB static data.

No spawn count, old loot percentage, or source label is a measured farming rate.
"""
import argparse, hashlib, json, os, re, subprocess
from collections import Counter, defaultdict
from pathlib import Path
from lupa.lua51 import LuaRuntime
from trainers import literal

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
# Reviewed canonical outdoor/city maps in the pinned Forever map support. No
# battleground, continent, dungeon entrance alias, or unknown future map inferred
# from its numeric range. Refresh requires explicit review of additions.
OUTDOOR_MAPS = set(range(1411,1459)) - {1414,1415}
OUTDOOR_MAPS.update((2482,2521,2524,2548,2652))

def sha(p): return hashlib.sha256(p.read_text(encoding='utf8').encode('utf8')).hexdigest()

def refresh(path):
    path = path.resolve()
    rev = subprocess.check_output(['git','-C',str(path),'rev-parse','HEAD'],text=True).strip()
    assert not subprocess.check_output(['git','-C',str(path),'status','--porcelain','--untracked-files=no'],text=True).strip(), 'Review upstream edits before import'
    lua = LuaRuntime(unpack_returned_tuples=True)
    before = Path.cwd()
    try:
        os.chdir(path)
        loaded, _ = lua.execute('return dofile("tools/export/inline.lua").loadForever(true)')
    finally: os.chdir(before)
    npcs, objects, items = [loaded[k]['entities'] for k in ('Npc','Object','Item')]
    ns = lua.table()
    lua.execute('return function(ns,s) assert(loadstring(s))("CowCraft",ns) end')(ns,(ROOT/'CowCraft/RecipeSources.lua').read_text(encoding='utf8'))
    universe = set(ns.REAGENTS.keys())
    profs = defaultdict(set)
    for _, r in ns.ALL_RECIPES.items():
        for _, m in r[4].items(): profs[r[1]].add(int(m[1])); universe.add(int(m[1]))
    curation = json.loads((HERE/'farm_curated.json').read_text(encoding='utf8'))
    mapping = {}; excluded_maps=set()
    dungeon_text=(path/'support/Forever/Zones/dungeons.lua').read_text(encoding='utf8')
    instance_areas=set()
    for primary,aliases in re.findall(r'^\s*\[(\d+)\] = \{"[^\"]+",(nil|\{[\d,]+\})',dungeon_text,re.M):
        instance_areas.add(int(primary));instance_areas.update(map(int,re.findall(r'\d+',aliases)))
    for a,m,z in re.findall(r'\[(\d+)\] = (\d+),?\s*-- ([^\n]+)',(path/'support/Forever/Zones/areaIdToUiMapId.lua').read_text(encoding='utf8')):
        if int(a)>0 and int(m) in OUTDOOR_MAPS and int(a) not in instance_areas:
            mapping[int(a)]=(int(m),z.strip().split(' -> ')[-1])
        else:excluded_maps.add((int(a),int(m)))
    def locations(row, field, zone=None):
        out=[]
        for area, points in sorted(row[field].items()) if row and row[field] else []:
            if area not in mapping: continue
            mid,z=mapping[area]
            if zone and z!=zone: continue
            valid=[]
            for _,xy in sorted(points.items()):
                x,y=xy[1],xy[2]
                if xy[3] not in (None,0) :continue # phase-only state is not evaluated
                if x is not None and y is not None and 0<=x<=100 and 0<=y<=100:
                    valid.append({'map':mid,'zone':z,'x':round(x,2),'y':round(y,2)})
            # An actual recorded point, never an invented average or zone centre.
            if valid: out.append(valid[len(valid)//2])
        return out
    def npc(nid, kind, src, confidence, note=''):
        r=npcs[nid]
        if not r or not r[1]: return None
        v={'id':int(nid),'target':r[1],'kind':kind,'source':src,'confidence':confidence,
           'rank':int(r[6] or 0),'friendly':r[13] or '', 'note':note}
        if r[4] and r[4]>0: v['lo']=int(r[4])
        if r[5] and r[5]>0: v['hi']=int(r[5])
        return v
    nameids=defaultdict(list); objectnames=defaultdict(list)
    for nid,n in npcs.items():
        if n[1]: nameids[n[1]].append(nid)
    for oid,o in objects.items():
        if o[1]:objectnames[o[1]].append(oid)
    farms=defaultdict(list); unresolved=[]
    for group in curation['candidates']:
        for name in group['targets']:
            found=False
            isobject=group.get('targetKind')=='Object'
            for nid in sorted((objectnames if isobject else nameids)[name]):
                locs=locations((objects if isobject else npcs)[nid],4 if isobject else 7,group.get('zone'))
                if not locs: continue
                found=True
                base=({'id':int(nid),'target':name,'kind':group['kind'],'source':group['source'],'confidence':group['confidence'],'note':group.get('note','')} if isobject else npc(nid,group['kind'],group['source'],group['confidence'],group.get('note','')))
                base['editorial']=group.get('editorial',False)
                if 'priority' in group:base['priority']=group['priority']
                if 'skill' in group: base['skill']=group['skill']
                if group.get('prefer'): base['prefer']=group['prefer']
                for loc in locs:
                    for item in group['items']: farms[item].append({**base,**loc})
            if not found: unresolved.append({'items':group['items'],'target':name,'zone':group.get('zone'),'reason':'no safe mapped outdoor spawn in pinned data'})
    questie_url='https://github.com/Questie/QuestieDB/tree/'+rev
    acquisition={}
    nodes=curation['nodes']
    for iid in sorted(universe):
        r=items[iid]
        if not r: continue
        ac={}
        vs=[]
        for nid in sorted(r[14].values()) if r[14] else []:
            n=npcs[nid]
            if n and n[1]:vs.append({'id':int(nid),'name':n[1],'friendly':n[13] or ''})
        if vs:ac['vendors']=vs
        qs=[]
        for qid in sorted(r[6].values()) if r[6] else []:
            q=loaded['Quest']['entities'][qid]
            if q and q[1]:qs.append({'id':int(qid),'name':q[1]})
        if qs:ac['quests']=qs
        if ac:acquisition[iid]=ac
        candidates=[]
        for oid in sorted(r[3].values()) if r[3] else []:
            o=objects[oid]
            if not o or not o[1]: continue
            spec=nodes.get(o[1]); fishing=bool(re.search(r'\b(School|Fishing Pool)\b',o[1]))
            if not spec and not fishing: continue # chests/quest containers are not gather nodes
            for loc in locations(o,4):
                e={'id':int(oid),'target':o[1],'kind':spec['kind'] if spec else 'fish',
                   'source':questie_url,'confidence':'Inherited source / Forever map conversion',**loc}
                if spec:e['skill']=spec['skill'];e['requirementSource']=spec['source'];e['requirementConfidence']=spec['confidence']
                candidates.append(e)
        # Keep level/zone diversity. Sampling controls package size, not an efficiency claim.
        seen=set()
        for e in candidates:
            key=(e['kind'],e['zone'],e.get('skill'))
            if key not in seen and len(seen)<24: farms[iid].append(e);seen.add(key)
        if not farms[iid]:
            seen=set()
            leads=[]
            for nid in sorted(r[2].values()) if r[2] else []:
                ambiguous=r[12]==7 and r[13]==6
                e=npc(nid,'lead' if ambiguous else 'drop',questie_url,
                      'Inherited source lead; loot/skinning mode unverified' if ambiguous else 'Inherited loot lead; availability unverified')
                if not e or e['rank']!=0: continue
                for loc in locations(npcs[nid],7): leads.append({**e,**loc})
            for e in sorted(leads,key=lambda x:(x.get('lo',999),x['id'],x['map'])):
                key=(e['zone'],e.get('lo',0)//10,e['friendly'])
                if key not in seen and len(seen)<20:farms[iid].append(e);seen.add(key)
    # Local danger model uses recorded nearby NPC spawns, NOT gathering skill or
    # invented zone-centre coordinates. 3 map-percent is only an approximate
    # neighbourhood; unknown/moved enemies and access are always caveated.
    grid=defaultdict(list)
    for nid,r in npcs.items():
        if not r[4] or not r[5] or r[4]<=0:continue
        for area,points in r[7].items() if r[7] else []:
            if area not in mapping:continue
            mid,_=mapping[area]
            for _,xy in points.items():
                x,y=xy[1],xy[2]
                if xy[3] not in (None,0):continue
                if x is not None and y is not None and 0<=x<=100 and 0<=y<=100:
                    grid[(mid,int(x//5),int(y//5))].append((x,y,int(r[4]),int(r[5]),r[13] or '',int(r[6] or 0)))
    for entries in farms.values():
        for e in entries:
            if e['kind'] not in ('herb','mine','fish'):continue
            for faction in ('A','H'):
                near=[]
                for gx in range(int(e['x']//5)-1,int(e['x']//5)+2):
                    for gy in range(int(e['y']//5)-1,int(e['y']//5)+2):
                        near.extend(n for n in grid[(e['map'],gx,gy)] if faction not in n[4] and (n[0]-e['x'])**2+(n[1]-e['y'])**2<=9)
                if near:e['risk'+faction]={'lo':min(n[2] for n in near),'hi':max(n[3] for n in near),'elite':any(n[5] in (1,3) for n in near)}
    # No duplicated curated/legacy rows; no fake pins for instances or missing positions.
    for iid, entries in farms.items():
        seen=set();out=[]
        for e in entries:
            key=(e['kind'],e['id'],e['map'])
            if key not in seen: out.append(e);seen.add(key)
        farms[iid]=out
    trees={name:subprocess.check_output(['git','-C',str(path),'rev-parse','HEAD:'+name],text=True).strip() for name in ('src','support/Forever')}
    lua.execute('return function(ns,s) assert(loadstring(s))("CowCraft",ns) end')(ns,(ROOT/'CowCraft/MatSources.lua').read_text(encoding='utf8'))
    hints=sorted(int(i) for i in ns.MATSRC.keys() if i not in universe)
    return {'schema':1,'revision':rev,'source':questie_url,'source_trees':trees,'loader_sha256_lf':sha(path/'tools/export/inline.lua'),'curation_sha256':sha(HERE/'farm_curated.json'),
            'catalog_sha256':sha(ROOT/'CowCraft/RecipeSources.lua'), 'farms':dict(sorted(farms.items())),
            'materials':sorted(universe),'legacy_hint_ids_outside_catalog':hints,'professions':{k:sorted(v) for k,v in sorted(profs.items())},'unresolved':unresolved,
            'notes':curation['notes'],'acquisition':acquisition,'node_requirements':nodes,'excluded_area_maps':sorted(excluded_maps),
            'reviewed_outdoor_maps':sorted(OUTDOOR_MAPS),'excluded_instance_areas':sorted(instance_areas)}

def generate(d):
    lines=['-- Generated by tools/gen/farms.py; source facts, never measured rates.',
           '-- Provenance, licenses and limits: tools/gen/FARM-SOURCES.md; FARM-COVERAGE.md.',
           'local _,ns=...','ns.FARM_DATA={}']
    for iid,rows in sorted(d['farms'].items(),key=lambda x:int(x[0])):
        if rows:lines.append('ns.FARM_DATA['+str(iid)+']='+literal(rows))
    lines.append('ns.FARM_NOTES={'+','.join('['+str(i)+']='+literal(s) for i,s in sorted(d['notes'].items(),key=lambda x:int(x[0])))+'}')
    lines.append('ns.FARM_MATERIALS='+literal(d['materials']))
    lines.append('ns.FARM_ACQUISITION={'+','.join('['+str(i)+']='+literal(v) for i,v in sorted(d['acquisition'].items(),key=lambda x:int(x[0])))+'}')
    return '\n'.join(lines)+'\n'

def coverage(d):
    farms=d['farms'];counts=Counter(e['kind'] for rows in farms.values() for e in rows)
    lines=['# Farming source coverage','', 'Pinned QuestieDB '+d['revision']+'. See FARM-SOURCES.md for provenance and ranking limits.',
           '',str(len(d['materials']))+' catalog material IDs; '+str(sum(bool(farms.get(str(i),farms.get(i))) for i in d['materials']))+' have at least one mapped candidate. This includes inherited leads, not verified live farms.',
           '', '| Profession | Distinct inputs | With mapped candidate |','|---|---:|---:|']
    for p,ids in d['professions'].items():lines.append(f'| {p} | {len(ids)} | {sum(bool(farms.get(str(i),farms.get(i))) for i in ids)} |')
    lines+=['','Candidate rows by kind: '+', '.join(f'{k}: {n}' for k,n in sorted(counts.items()))+'.',
            '', str(len(d['legacy_hint_ids_outside_catalog']))+' additional legacy source-hint IDs are outside this recipe-input inventory (some are gear, crates or old content). Their readable legacy hints remain available; they are not claimed as catalog materials or verified farms: '+', '.join(map(str,d['legacy_hint_ids_outside_catalog']))+'.',
            '', '## Materials without a mapped farm candidate','',', '.join(str(i) for i in d['materials'] if not farms.get(str(i),farms.get(i))),
            '', 'These still open acquisition Details: vendor, recipe processing, disenchant or quest hints when recorded; otherwise explicitly no verified farm/pin. Vendor/trainer positions are never substituted for farming coordinates.',
            '', '## Curated targets without a safe outdoor pin','']
    lines += [str(e['items'])+' — '+e['target']+' ('+str(e.get('zone') or 'unknown zone')+'): '+e['reason'] for e in d['unresolved']]
    return '\n'.join(lines)+'\n'

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--refresh',type=Path);p.add_argument('--write',action='store_true');p.add_argument('--check',action='store_true');a=p.parse_args()
    pin=HERE/'farm_sources.json'
    if a.refresh:
        d=refresh(a.refresh);pin.write_text(json.dumps(d,indent=2,sort_keys=True,ensure_ascii=False)+'\n',encoding='utf8')
    else:d=json.loads(pin.read_text(encoding='utf8'))
    assert d['schema']==1 and d['curation_sha256']==sha(HERE/'farm_curated.json'),'Review/reimport changed curation'
    assert d['catalog_sha256']==sha(ROOT/'CowCraft/RecipeSources.lua'),'Reinventory changed catalog'
    for path,text in [(ROOT/'CowCraft/FarmData.lua',generate(d)),(HERE/'FARM-COVERAGE.md',coverage(d))]:
        if a.write:path.write_text(text,encoding='utf8')
        elif a.check:assert path.read_text(encoding='utf8')==text,str(path)+' differs; regenerate/review'
    print('Farm facts:',len(d['materials']),'catalog inputs;',sum(bool(x) for x in d['farms'].values()),'with mapped candidates')
if __name__=='__main__':main()
