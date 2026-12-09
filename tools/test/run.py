"""Run every regression in a fresh process; any assertion or Lua error fails CI."""
from pathlib import Path
import os
import subprocess
import sys

root = Path(__file__).resolve().parent
tests = sorted(root.glob("t[0-9]*.py"))
if not tests:
    raise SystemExit("No regression tests discovered")
failed = []
for test in tests:
    result = subprocess.run(
        [sys.executable, str(test)], cwd=root.parent.parent,
        env={**os.environ, "PYTHONIOENCODING": "utf-8"},
        capture_output=True, text=True, encoding="utf-8", timeout=60,
    )
    print(f"{'PASS' if result.returncode == 0 else 'FAIL'} {test.name}", flush=True)
    if result.returncode:
        print(result.stdout + result.stderr)
        failed.append(test.name)
print(f"{len(tests) - len(failed)}/{len(tests)} passed")
sys.exit(bool(failed))
