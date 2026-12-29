"""Optional gate self-check: known regressions must fail in isolated temporary copies."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[2]
mutations = [
    ('empty account bank retained', 'CowCraft/Core.lua',
     'if ok and counts and slots > 0 and bankOpen then',
     'if ok and counts and next(counts) and slots > 0 and bankOpen then'),
    ('mail failure treated as empty', 'CowCraft/Disposition.lua',
     'if not ok then error(mails, 0) end',
     'if not ok then mails = {} end'),
    ('withdraw/sell mismatch', 'tools/test/t77.py',
     'local took = {}',
     'ns.db.settings.hold = ns.db.settings.hold or {} ns.db.settings.hold[999999] = true\n    cands[#cands+1] = {id=999999, count=1, bag=6, slot=1}\n    local took = {}'),
    ('own mail stock double reserved', 'CowCraft/Disposition.lua',
     'math.max(ownSent[id] or 0, reserve)',
     '((ownSent[id] or 0) + reserve)'),
    ('source AH ignores selling reserve', 'CowCraft/Post.lua',
     'e.qty = e.qty - (reserved[e.id] and reserved[e.id].n or 0)',
     'e.qty = e.qty'),
    ('prepared selling mail ignores changed needs', 'CowCraft/Mail.lua',
     'if not reserve[id] or reserve[id].n<n then',
     'if false then'),
]
mutations += [
    ('future conversions spend current stock first', 'CowCraft/Advice.lua',
     'return priority(x) < priority(y)', 'return priority(x) > priority(y)'),
    ('unlearned conversion treated as ready', 'CowCraft/Advice.lua',
     'or not rec or rec.unlearned then return false end',
     'or not rec then return false end'),
]
mutations += [('maxed guide offers recipes nobody sells yet', 'CowCraft/Advice.lua',
               'if not e.ease or e.skill > skill then', 'if e.skill > skill then')]
mutations += [('trainer cap substitutes for recipe relation', 'CowCraft/Advice.lua',
               'recipeID and ids[t.id]', 'recipeID and t.cap >= (skill or 0)')]
mutations += [('rank text names trainers without that rank', 'CowCraft/Advice.lua',
               't.ranks and t.ranks[minCap])', 't.ranks)')]
mutations += [('farming ignores combat level', 'CowCraft/Farm.lua',
               'elseif danger>level+2 then block(', 'elseif false then block(')]
mutations += [('own enchanter ignores current leveling', 'CowCraft/Disenchant.lua',
               'local fit=matches and 2 or (active and not outputs and 1 or 0)', 'local fit=0')]
mutations += [('greens missing from the client snapshot stay home', 'CowCraft/Disenchant.lua',
               'local ok, no = ns.GearEligible(id, bag, slot)', 'local ok, no = d and true, "unlisted"')]
mutations += [('empty bank focus becomes all shopping', 'CowCraft/Advice.lua',
               '\treturn f\nend\n\nfunction ns.BuyProfLabel()', '\treturn f and next(f) and f or nil\nend\n\nfunction ns.BuyProfLabel()')]
mutations += [('mail pending data treated as changed', 'CowCraft/Mail.lua',
               'if state=="changed" then return Stop', 'if state=="changed" or state=="pending" then return Stop')]
mutations += [('unchanged recipe scan redraws', 'CowCraft/Core.lua',
               'if not changed then return false end', '')]
mutations += [('vials for others block make gold', 'CowCraft/Disposition.lua',
               'if h~=nil or not ns.VENDOR_REAGENTS[m[1]] then', 'if true then')]
mutations += [('skipped recipes hold stock forever', 'CowCraft/Advice.lua',
               'if skill >= 300 or rec.diff == 3 then return false end', '')]
mutations += [('mats of big gold crafts advised for sale', 'CowCraft/Advice.lua',
               'if goldMats and goldMats[id] and', 'if false and')]
mutations += [('unlearned recipes keep vendor mats', 'CowCraft/Advice.lua',
               'if not u.rec.unlearned then claim(', 'if true then claim(')]
mutations += [('unmatched auction mail walks every name again', 'CowCraft/Post.lua',
               'if not walkedAt or GetTime() - walkedAt >= ns.NAME_REWALK then', 'if true then')]
mutations += [('closed auction house redraws on mail', 'CowCraft/Buy.lua',
               'Reconcile()   -- the auction house panel redraws when it opens', 'Reconcile() ns.AHBuyList(false)')]
mutations += [('mail panel plans per looted item', 'CowCraft/Mail.lua',
               'if settleBy then return end', 'if true then return UpdatePanel() end')]
for label, filename, before, after in [('isolated baseline',None,None,None)]+mutations:
    with tempfile.TemporaryDirectory(prefix='cowcraft-regression-') as folder:
        root = Path(folder).resolve()
        assert root.is_relative_to(Path(tempfile.gettempdir()).resolve())
        for subdir in ('CowCraft', 'tools/test', 'tools/gen'):
            shutil.copytree(repo / subdir, root / subdir,
                            ignore=shutil.ignore_patterns('__pycache__', '*.out'))
        if filename:
            target = root / filename
            source = target.read_text(encoding='utf-8')
            assert source.count(before) == 1, (label, 'mutation target changed')
            target.write_text(source.replace(before, after), encoding='utf-8')
        result = subprocess.run(
            [sys.executable, str(root / 'tools/test/run.py')],
            capture_output=True, text=True, encoding='utf-8', timeout=60,
            env={**os.environ, 'PYTHONIOENCODING': 'utf-8'},
        )
        if not filename:
            assert result.returncode==0,result.stdout+result.stderr
            print('PASS isolated unmodified baseline',flush=True)
            continue
        assert result.returncode != 0, f'Gate missed: {label}'
        expected = {'empty account bank retained': 't79.py',
                    'mail failure treated as empty': 't78.py',
                    'withdraw/sell mismatch': 't77.py',
                    'own mail stock double reserved': 't86.py',
                    'source AH ignores selling reserve': 't86.py',
                    'prepared selling mail ignores changed needs': 't86.py',
                    'future conversions spend current stock first': 't87.py',
                    'unlearned conversion treated as ready': 't87.py',
                    'trainer cap substitutes for recipe relation': 't93.py',
                    'rank text names trainers without that rank': 't101.py',
                    'farming ignores combat level': 't96.py',
                    'own enchanter ignores current leveling': 't97.py',
                    'empty bank focus becomes all shopping': 't98.py',
                    'mail pending data treated as changed': 't99.py',
                    'unchanged recipe scan redraws': 't100.py',
                    'vials for others block make gold': 't102.py',
                    'skipped recipes hold stock forever': 't104.py',
                    'maxed guide offers recipes nobody sells yet': 't105.py',
                'greens missing from the client snapshot stay home': 't106.py',
                    'mats of big gold crafts advised for sale': 't107.py',
                    'unlearned recipes keep vendor mats': 't108.py',
                    'unmatched auction mail walks every name again': 't109.py',
                    'closed auction house redraws on mail': 't109.py',
                    'mail panel plans per looted item': 't109.py'}[label]
        assert 'FAIL ' + expected in result.stdout, result.stdout + result.stderr
        print(f'DETECTED {label} ({expected}; runner exited nonzero)')
