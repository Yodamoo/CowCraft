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
]
for label, filename, before, after in mutations:
    with tempfile.TemporaryDirectory(prefix='cowcraft-regression-') as folder:
        root = Path(folder).resolve()
        assert root.is_relative_to(Path(tempfile.gettempdir()).resolve())
        for subdir in ('CowCraft', 'tools/test'):
            shutil.copytree(repo / subdir, root / subdir,
                            ignore=shutil.ignore_patterns('__pycache__', '*.out'))
        target = root / filename
        source = target.read_text(encoding='utf-8')
        assert source.count(before) == 1, (label, 'mutation target changed')
        target.write_text(source.replace(before, after), encoding='utf-8')
        result = subprocess.run(
            [sys.executable, str(root / 'tools/test/run.py')],
            capture_output=True, text=True, encoding='utf-8', timeout=60,
            env={**os.environ, 'PYTHONIOENCODING': 'utf-8'},
        )
        assert result.returncode != 0, f'Gate missed: {label}'
        expected = {'empty account bank retained': 't79.py',
                    'mail failure treated as empty': 't78.py',
                    'withdraw/sell mismatch': 't77.py'}[label]
        assert 'FAIL ' + expected in result.stdout, result.stdout + result.stderr
        print(f'DETECTED {label} ({expected}; runner exited nonzero)')
