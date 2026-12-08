# Builds the "Easiest" leveling routes (Wowhead Forever's calculated planner, from skill 1, level 60,
# per faction) into CowCraft/GuideData.lua, between the EASIEST markers.
# Input: tools/gen/easiest.json, scraped from the planner on each
# wowhead.com/forever/profession-leveling-guides/<prof> page (Alliance and Horde button each).
import json, re, sys, os
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.join(here, '..', '..', 'CowCraft')
gd_path = os.path.join(root, 'GuideData.lua')
d = json.load(open(os.path.join(here, 'easiest.json')))
gd = open(gd_path).read()
START, END = '-- EASIEST START (tools/gen/easiest.py)', '-- EASIEST END'
if START in gd:
    gd = gd[:gd.index(START)] + gd[gd.index(END) + len(END) + 1:]

PROF = {'alchemy': 'Alchemy', 'blacksmithing': 'Blacksmithing', 'enchanting': 'Enchanting', 'engineering': 'Engineering',
        'leatherworking': 'Leatherworking', 'tailoring': 'Tailoring', 'cooking': 'Cooking', 'first-aid': 'First Aid'}
skillLine = {m.group(1): m.group(2) for m in re.finditer(r'G\["([^"]+)"\] = \{ skillLine = (\d+)', gd)}
# Tried & Tested Disenchant step (Easiest just says "2 -> 20" there)
dis = re.search(r'\t\{ from = 2, to = 20, name = "Disenchant".*\},\n', gd).group(0)
# exact reagents per craft: ns.ALL_RECIPES in RecipeSources.lua (spell -> prof, item, qty, mats)
rs = open(os.path.join(root, 'RecipeSources.lua')).read()
rs = rs[rs.index('ns.ALL_RECIPES'):]
ALL = {int(m.group(1)): [(int(a), int(b)) for a, b in re.findall(r'\{(\d+),(\d+)\}', m.group(2))]
       for m in re.finditer(r'^\[(\d+)\]=\{"[^"]*",\d+,\d+,\{(.*)\}\},?$', rs, re.M)}
# Tried & Tested steps by spell: "Known" and notes (special trainers, keep-the-tool) carry over
TT = {}
for m in re.finditer(r'spell = (\d+),.*?learn = "([^"]*)"(?:, note = "((?:[^"\\]|\\.)*)")?', gd[:gd.index('ns.ITEM_NAMES')]):
    TT.setdefault(int(m.group(1)), (m.group(2), m.group(3)))
names = dict(re.findall(r'\[(\d+)\] = "((?:[^"\\]|\\.)*)"', gd[gd.index('ns.ITEM_NAMES'):]))

def ls(s): return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'

def steps_for(prof, raw):
    out, pend_note, pend_tools = [], None, []
    for x in raw:
        k = x['k']
        if k == 'buy':
            pend_note = re.sub(r'\s*\d+$', '', (x.get('txt') or '').strip()).split('\n')[0]
            continue
        if k == 'tool':
            pend_tools.append(x)
            continue
        if k == 'text':
            if prof == 'Enchanting' and x['f'] == 2:
                out.append(dis.rstrip('\n'))
            continue
        f, t = x['f'], x['t']
        for tl in pend_tools:   # a tool comes before the step that needs it: one craft, one skill point
            out.append(step(tl, f, f + 1, 1, 'Keep the %s in your bags: the next recipes need it.' % tl['n']))
            f += 1
        pend_tools = []
        if f >= t:   # the tool's own skill point already covered this step
            pend_note = None
            continue
        out.append(step(x, f, t, x['c'], pend_note))
        pend_note = None
    return out

def step(x, f, t, crafts, note):
    mats = []
    for iid, tot, nm in x['m']:
        if iid is not None: names.setdefault(str(iid), nm)
    if x['s'] in ALL:
        mats = ['{%d, %d}' % m for m in ALL[x['s']]]
    else:
        for iid, tot, nm in x['m']:   # no recipe data: per craft from Wowhead's totals
            if iid is None or tot % x['c']: continue
            mats.append('{%d, %d}' % (iid, tot // x['c']))
        print('no recipe data, mats from totals:', x['n'], mats)
    tt = TT.get(x['s'])
    if tt and tt[1] and not note and not tt[1].startswith('Craft '): note = tt[1].replace('\\"', '"')
    src = (x['src'] or '').split(' \u2022 ')
    if src[0] == 'Trainer':
        learn = 'Known' if (tt and tt[0] == 'Known') else 'Trainer'
    else:
        learn = src[0] + ' ' + x['n'] + ' ' + (src[1] if len(src) > 1 else '')
        learn = learn.replace(' and 1 more', '').replace(' and 2 more', '').replace(' and 3 more', '').replace(' and 4 more', '')
        learn = re.sub(r', [^,]+$', '', learn).strip()   # drop the zone, keep vendor name
    s = '\t{ from = %d, to = %d, name = %s, spell = %d, crafts = %d, mats = {%s}, learn = %s' % (
        f, t, ls(x['n']), x['s'], crafts, ', '.join(mats), ls(learn))
    if note: s += ', note = ' + ls(note)
    return s + ' },'

lines = [START, '-- Wowhead Forever "Easiest" planner routes (experimental, calculated from skill 1, level 60), scraped 2026-12-08.',
         '-- Per faction; a character uses them when its route is set to Easiest (/cc route).',
         'ns.EASIEST_GUIDES = {}', 'local E = ns.EASIEST_GUIDES']
for slug, prof in PROF.items():
    r = d[slug]
    a, h = steps_for(prof, r['Alliance']), steps_for(prof, r['Horde'])
    head = '{ skillLine = %s, easiest = true, source = "Wowhead (Forever, Easiest, calculated)", url = "https://www.wowhead.com/forever/profession-leveling-guides/%s", steps = {' % (skillLine[prof], slug)
    lines.append('E[%s] = {}' % ls(prof))
    lines.append('E[%s].Alliance = %s' % (ls(prof), head))
    lines += a + ['} }']
    if a == h:
        lines.append('E[%s].Horde = E[%s].Alliance' % (ls(prof), ls(prof)))
    else:
        lines.append('E[%s].Horde = %s' % (ls(prof), head))
        lines += h + ['} }']
lines.append(END)
# new item names go into ns.ITEM_NAMES
have = set(re.findall(r'\[(\d+)\] = "', gd[gd.index('ns.ITEM_NAMES'):]))
add = ['\t[%s] = %s,' % (i, ls(n)) for i, n in sorted(names.items(), key=lambda z: int(z[0])) if i not in have]
if add:
    i = gd.rindex('}')
    gd = gd[:i] + '\n'.join(add) + '\n' + gd[i:]
gd = gd.rstrip('\n') + '\n' + '\n'.join(lines) + '\n'
open(gd_path, 'w').write(gd)
print('added names', len(add))
