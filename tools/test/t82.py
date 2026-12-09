"""Real source consumers, all-recipe coverage, faction and missing-data regressions."""
import hashlib
import json
from pathlib import Path
import runpy
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
local key = ns.charKey
local c = ns.db.chars[key]
c.faction = 'Alliance'
local a = ns.RecipeSourceText('Alchemy', 1231583, key, true)
assert(a:find('Odd Child', 1, true) and a:find('Alchemy 270', 1, true))
assert(a:find('My First Alchemy Set', 1, true) and a:find('My First Real Potion', 1, true))
assert(a:find('42.83, 72.76', 1, true) and a:find('Moonbrook barn', 1, true))
assert(a:find('pickup/start', 1, true) and a:find('turn in', 1, true))
assert(not a:find('Renferrel', 1, true), 'character faction selects the available chain')
local pin = tonumber(a:match('cowcraft:pin:(%d+)'))
assert(ns.PinInfo(pin).map == 1436 and ns.PinInfo(pin).x == 42.83)
-- Guide's special note used to bypass the normal source formatter.
local hold = ns.HoldSourceText({key=key, prof='Alchemy', rid=1231583, rec={name='Major Discolored Healing Potion'}})
assert(hold:find('42.83, 72.76', 1, true) and hold:find('My First Alchemy Set', 1, true))
c.faction = 'Horde'
local h = ns.RecipeSourceText('Alchemy', 1231583, key, true)
assert(h:find('Renferrel', 1, true) and h:find('Rane Yorick', 1, true))
assert(h:find('53.46, 13.43', 1, true) and h:find('42.8, 40.86', 1, true))
assert(h:find('Return to Quinn', 1, true) and h:find('Wild Eyes', 1, true))
assert(not h:find('Odd Child', 1, true))
assert(ns.QuestSourceText(92109, 'Horde', true):find('unavailable', 1, true))
assert(not ns.QuestSourceText(92109, 'Horde', true):find('cowcraft:pin', 1, true))
c.faction = nil
local unknown = ns.RecipeSourceText('Alchemy', 1231583, key, true)
assert(unknown:find('Alliance:', 1, true) and unknown:find('Horde:', 1, true))
assert(ns.QuestSourceText(99999999, nil, true):find('Quest #99999999', 1, true))
assert(ns.QuestSourceText(99999999, nil, true):find('not verified', 1, true))
-- Actual data without a pickup pin stays honest; no objective is substituted.
assert(ns.QuestSourceText(7604, nil, true):find('location not verified', 1, true))
-- Separate pickup object and recipient for a direct-learned cooking recipe.
local cook = ns.RecipeSourceText('Cooking', 24801, key, true)
assert(cook:find('Sharing the Knowledge', 1, true) and cook:find('Calandrath', 1, true))
assert(cook:find('pickup/start', 1, true) and cook:find('turn in', 1, true))
local missing = ns.RecipeSourceText('Leatherworking', 1255024, key, true)
assert(missing:find('quest and pickup location not verified', 1, true))
assert(ns.RecipeSourceText('Engineering', 28327, key, true):find('sold by ', 1, true))
assert(ns.QuestSourceText(92755, nil, true):find('Friendly with Gelkis', 1, true))
local count = 0
for rid, ids in pairs(ns.RECIPE_QUESTS) do
    local r = ns.RSRC[rid]
    assert(r and #ids > 0)
    for _, faction in ipairs({'Alliance', 'Horde', 'Unknown'}) do
        c.faction = faction
        for _, long in ipairs({false, true}) do
            local text = ns.RecipeSourceText(r[4], rid, key, long)
            assert(type(text) == 'string' and #text > 0)
        end
    end
    count = count + 1
end
assert(count == 102)
local unlocks = 0
for rid in pairs(ns.QUEST_TRAINERS) do
    assert(ns.QuestTrainerText(rid, 'Alliance', false):find('Odd Child', 1, true))
    assert(ns.QuestTrainerText(rid, 'Horde', false):find('Renferrel', 1, true))
    unlocks = unlocks + 1
end
assert(unlocks == 6, 'all discolored potion tiers share unlock routes')
-- All source records and all professions remain printable, including unmapped sources.
for rid, r in pairs(ns.RSRC) do
    local text = ns.RecipeSourceText(r[4], rid, key, false)
    assert(type(text) == 'string' and #text > 0)
end
''')

data = json.loads((root / 'tools/gen/quest_sources.json').read_text(encoding='utf-8'))
assert data['source_recipe_count'] == 2181
assert len(data['profession_counts']) == 10
assert len(data['recipe_items']) == 76
assert len(data['unresolved_quest_source_spells']) == 2
for q in data['quests'].values():
    for field in ('start', 'finish'):
        for endpoint in q.get(field, []):
            for pos in endpoint['locations']:
                assert 0 <= pos['x'] <= 100 and 0 <= pos['y'] <= 100
                assert pos['map'] >= 1000 and pos['zone']
targets = [root / 'CowCraft/QuestData.lua', root / 'tools/gen/QUEST-COVERAGE.md']
before = [hashlib.sha256(t.read_bytes()).digest() for t in targets]
subprocess.run([sys.executable, 'tools/gen/quests.py'], cwd=root, check=True)
assert [hashlib.sha256(t.read_bytes()).digest() for t in targets] == before, 'snapshot reproduces Lua and coverage report exactly'
print('all source spells, quest formatting, faction fallbacks, guide Hold-it, pins and generation passed')
