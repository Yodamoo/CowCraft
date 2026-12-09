"""Build quest source data for ALL known recipes, not just guide steps.

python tools/gen/quests.py --refresh dist/questiedb
python tools/gen/quests.py                 # reproduce from the checked-in snapshot
Uses QuestieDB's own Forever static merger (including authored corrections).
Never substitutes Era data or objective spawns for quest pickup locations.
"""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[2]
SNAPSHOT = Path(__file__).with_name('quest_sources.json')


def plain(value):
    if hasattr(value, 'items'):
        keys = list(value.keys())
        if keys and set(keys) == set(range(1, len(keys) + 1)):
            return [plain(value[i]) for i in range(1, len(keys) + 1)]
        return {str(k): plain(v) for k, v in value.items()}
    return value


def refresh(path):
    path = Path(path).resolve()
    revision = subprocess.check_output(['git', '-C', str(path), 'rev-parse', 'HEAD'], text=True).strip()
    lua = LuaRuntime(unpack_returned_tuples=True)
    before = Path.cwd()
    try:
        os.chdir(path)
        loaded, _ = lua.execute('return dofile("tools/export/inline.lua").loadForever(true)')
    finally:
        os.chdir(before)
    db = {k: loaded[k]['entities'] for k in ('Quest', 'Npc', 'Object', 'Item')}
    ns = lua.table()
    lua.execute('return function(ns, src) assert(loadstring(src))("CowCraft", ns) end')(
        ns, (ROOT / 'CowCraft/RecipeSources.lua').read_text(encoding='utf-8'))
    # Map IDs are Forever DBC mappings. Do not turn legacy dungeon entrance aliases into pins.
    mapping = (path / 'support/Forever/Zones/areaIdToUiMapId.lua').read_text(encoding='utf-8')
    import re
    map_comments = {}
    for area, mid, comment in re.findall(r'\[(\d+)\] = (\d+),?\s*-- ([^\n]+)', mapping):
        if int(mid) >= 1000 and int(area) > 0:
            map_comments[int(area)] = (int(mid), comment.strip().split(' -> ')[-1])

    def endpoint(kind, ident):
        row = db[kind][ident]
        result = {'kind': kind, 'id': ident, 'name': row[1] if row else f'{kind} #{ident}', 'locations': []}
        if row:
            spawns = row[7 if kind == 'Npc' else 4] if kind != 'Item' else None
            for area, coords in sorted(spawns.items()) if spawns else []:
                if area not in map_comments:
                    continue
                mid, zone = map_comments[area]
                for _, pair in sorted(coords.items()):
                    x, y = pair[1], pair[2]
                    if x is not None and y is not None and 0 <= x <= 100 and 0 <= y <= 100:
                        result['locations'].append({'zone': zone, 'map': mid, 'x': round(x, 2), 'y': round(y, 2)})
            if kind == 'Npc':
                result['faction'] = row[13] or ''
        return result

    quests, recipes, missing, recipe_items = {}, {}, [], {}

    def quest(qid):
        if str(qid) in quests:
            return
        q = db['Quest'][qid]
        if not q:
            quests[str(qid)] = {'name': ns.RQUEST[qid] or f'Quest #{qid}', 'missing': True}
            return
        entry = {'name': q[1], 'level': q[4], 'races': q[6] or 0, 'classes': q[7] or 0,
                 'start': [], 'finish': [], 'all': sorted((q[12] or lua.table()).values()),
                 'any': sorted((q[13] or lua.table()).values())}
        race_mask = int(entry['races'])
        a = any(race_mask & (1 << bit) for bit in (0, 2, 3, 6, 32))
        h = any(race_mask & (1 << bit) for bit in (1, 4, 5, 7, 33))
        entry['faction'] = (('A' if a else '') + ('H' if h else '')) or 'AH'
        entry['raceRestricted'] = race_mask not in (0, 4294967373, 8589934770, 12884902143)
        for field, index in (('start', 2), ('finish', 3)):
            for i, kind in enumerate(('Npc', 'Object', 'Item'), 1):
                ids = q[index] and q[index][i]
                for ident in sorted(ids.values()) if ids else []:
                    entry[field].append(endpoint(kind, ident))
        entry['skill'] = plain(q[18]) if q[18] else None
        entry['minRep'] = plain(q[19]) if q[19] else None
        # Keep restrictions visible, without claiming to evaluate current availability.
        entry['restricted'] = any(q[i] is not None and q[i] != 0 for i in (19, 20, 25, 30, 31, 32, 33, 34, 35, 36))
        quests[str(qid)] = entry
        for prereq in entry['all'] + entry['any']:
            quest(prereq)

    for sid, r in sorted(ns.RSRC.items()):
        item = r[3]
        old = ns.RITEM[item]
        current = db['Item'][item]
        qids = set(old.q.values() if old and old.q else [])
        qids.update(current[6].values() if current and current[6] else [])
        if qids:
            recipes[str(sid)] = sorted(qids)
            for qid in qids:
                quest(qid)
        elif '4' in r[2].split(','):
            missing.append({'spell': sid, 'profession': r[4], 'item': item,
                            'name': current[1] if current else 'direct spell / unknown item'})
    # Audit every quest-reward recipe ITEM, including ones without a known spell mapping.
    for iid, row in sorted(db['Item'].items()):
        if row[12] == 9 and row[6]:
            qids = sorted(row[6].values())
            recipe_items[str(iid)] = {'name': row[1], 'quests': qids,
                                     'spells': sorted(s for s, r in ns.RSRC.items() if r[3] == iid)}
            for qid in qids:
                quest(qid)
    # Include every previously named reward quest even if its recipe mapping is absent.
    for qid in ns.RQUEST.keys():
        quest(qid)
    # Explicit trainer-unlock chains, independently reviewed on Forever Wowhead pages.
    for qid in (92109, 92110, 429, 91920, 91921):
        quest(qid)
    overrides = json.loads(Path(__file__).with_name('quest_overrides.json').read_text(encoding='utf-8'))
    # Reward tables on reviewed Forever pages give names; resolve exact names in the
    # merged DB and require the reviewed count (e.g. two faction versions).
    for sid, spec in overrides.get('recipe_quest_names', {}).items():
        matches = sorted(qid for qid, q in db['Quest'].items() if q[1] == spec['name'])
        if len(matches) != spec['count']:
            raise ValueError(f"Review quest name mapping for {sid}: {spec}, matches={matches}")
        overrides['recipe_quests'][sid] = matches
        overrides['sources'].append(spec['source'])
    for sid, qids in overrides['recipe_quests'].items():
        recipes[sid] = qids
        for qid in qids:
            quest(qid)
    for qid, note in overrides['quest_notes'].items():
        if qid in quests:
            quests[qid]['note'] = note
    for qid, name in overrides.get('quest_names', {}).items():
        if qid in quests:
            quests[qid]['name'] = name
    for iid, spells in overrides.get('recipe_item_spells', {}).items():
        recipe_items[iid]['reviewed_spells'] = spells
    missing = [r for r in missing if str(r['spell']) not in recipes]
    # Match reviewed trainer groups by output name; covers every tier, outside guides too.
    unlocks = {}
    for group in overrides['trainer_groups']:
        for sid, r in ns.ALL_RECIPES.items():
            made = db['Item'][r[2]]
            if made and group['output_name_contains'] in made[1]:
                unlocks[str(sid)] = group['routes']
        for route in group['routes']:
            for qid in route['chain']:
                quest(qid)
    report = {'revision': revision, 'source': 'https://github.com/Questie/QuestieDB',
              'source_recipe_count': len(list(ns.RSRC.keys())),
              'profession_counts': dict(Counter(r[4] for r in ns.RSRC.values())),
              'quest_profession_counts': dict(Counter(ns.RSRC[int(s)][4] for s in recipes)),
              'scope': 'RSRC recipe spells and RITEM quest rewards, joined with merged Forever Item.questRewards; not a complete game census',
              'recipes': recipes, 'quests': quests, 'recipe_items': recipe_items,
              'trainer_unlocks': unlocks, 'reviewed_sources': sorted(set(overrides['sources'])),
              'unresolved_quest_source_spells': missing}
    SNAPSHOT.write_text(json.dumps(report, indent=2, ensure_ascii=False, sort_keys=True) + '\n', encoding='utf-8', newline='\n')


def literal(v):
    if v is None:
        return 'nil'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, list):
        return '{' + ','.join(literal(x) for x in v) + '}'
    return '{' + ','.join('[' + literal(int(k) if k.isdigit() else k) + ']=' + literal(x) for k, x in sorted(v.items())) + '}'


def build():
    data = json.loads(SNAPSHOT.read_text(encoding='utf-8'))
    lines = ['-- Generated by tools/gen/quests.py from quest_sources.json. Do not edit.',
             '-- QuestieDB Forever static data (authored corrections included); revision ' + data['revision'],
             '-- Pickup/turn-in only. Coordinates are dataset evidence, not in-game validation.',
             'local _, ns = ...', 'ns.QUEST_SOURCES = {']
    for qid, q in sorted(data['quests'].items(), key=lambda x: int(x[0])):
        lines.append('[' + qid + ']=' + literal(q) + ',')
    lines += ['}', 'ns.RECIPE_QUESTS = ' + literal(data['recipes']),
              'ns.QUEST_TRAINERS = ' + literal(data['trainer_unlocks'])]
    (ROOT / 'CowCraft/QuestData.lua').write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    counts = Counter()
    for q in data['quests'].values():
        counts['quests'] += 1
        counts['with_pickup_pin'] += any(e['locations'] for e in q.get('start', []))
        counts['with_turnin_pin'] += any(e['locations'] for e in q.get('finish', []))
    print(dict(counts), 'recipe spells', len(data['recipes']), 'unresolved', len(data['unresolved_quest_source_spells']))
    lines = ['# Quest recipe source coverage', '',
             'Generated by `python tools/gen/quests.py` from the checked-in snapshot. Do not hand-edit.', '',
             f"QuestieDB Forever revision: `{data['revision']}` (static merger with authored corrections).", '',
             f"Inventory: {data['source_recipe_count']} source recipe spells across {len(data['profession_counts'])} professions; "
             f"{len(data['recipes'])} mapped quest recipe spells; {len(data['trainer_unlocks'])} trainer-unlock recipe spells (overlap possible).", '',
             f"{counts['quests']} quests including prerequisites; {counts['with_pickup_pin']} have a mapped outdoor pickup pin; "
             f"{counts['with_turnin_pin']} have a mapped outdoor turn-in pin. These counts include prerequisite quests, not just reward quests.", '',
             f"{len(data['recipe_items'])} quest-reward recipe items in merged Forever Item data were inventoried independently of guides.", '',
             'These are input-dataset counts, not proof of full game coverage. Quest-source tags without a verified quest relation remain explicit fallbacks. '
             'Inherited converted coordinates are not independent live Forever sightings. See [provenance and limitations](QUEST-SOURCES.md).', '',
             '| Profession | Source spells | Quest-linked spells | Quest-tagged without relation |',
             '|---|---:|---:|---:|']
    missing_counts = Counter(r['profession'] for r in data['unresolved_quest_source_spells'])
    for p, n in sorted(data['profession_counts'].items()):
        lines.append(f"| {p} | {n} | {data['quest_profession_counts'].get(p, 0)} | {missing_counts[p]} |")
    lines += ['', '## Unresolved quest-source spells', '',
              '| Spell | Profession | Recipe item / name |', '|---|---|---|']
    for r in data['unresolved_quest_source_spells']:
        lines.append(f"| [{r['spell']}](https://www.wowhead.com/forever/spell={r['spell']}) | {r['profession']} | {r['item']}: {r['name']} |")
    lines += ['', '## Recipe items without an RSRC item-to-spell link', '',
              'These are raw inventory gaps; reviewed direct-spell overrides can still supply the recipe source.', '',
              '| Item | Name | Reward quests | Reviewed spell mapping |', '|---|---|---|---|']
    for iid, item in sorted(data['recipe_items'].items(), key=lambda x: int(x[0])):
        if not item['spells']:
            lines.append(f"| {iid} | {item['name']} | {', '.join(map(str, item['quests']))} | {', '.join(map(str, item.get('reviewed_spells', []))) or 'unresolved'} |")
    for field, title in [('start', 'Quests without a safe outdoor pickup pin'), ('finish', 'Quests without a safe outdoor turn-in pin')]:
        lines += ['', '## ' + title, '']
        for qid, q in sorted(data['quests'].items(), key=lambda x: int(x[0])):
            if not any(e['locations'] for e in q.get(field, [])):
                lines.append(f"- {qid}: {q['name']}")
    lines += ['', '## Reviewed Forever reward/trainer sources', '']
    lines += [f'- [Forever source]({url})' for url in data['reviewed_sources']]
    lines += ['', 'Odd Child coordinate correction:', '',
              f"- [Authored Forever NPC correction](https://github.com/Questie/QuestieDB/blob/{data['revision']}/src/corrections/Forever/foreverNPCFixes.lua#L714) supplies Westfall 42.83, 72.76 for NPC 249713.",
              '- Older Wowhead comments give approximately 41,79; these were not substituted for the maintained Forever correction.', '']
    Path(__file__).with_name('QUEST-COVERAGE.md').write_text('\n'.join(lines), encoding='utf-8', newline='\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--refresh', metavar='QUESTIEDB_CHECKOUT')
    args = parser.parse_args()
    if args.refresh:
        refresh(args.refresh)
    build()
