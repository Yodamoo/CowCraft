"""Generate pinned Forever trainer relations; see tools/gen/TRAINER-SOURCES.md.
Use --import DIR --revision SHA --source URL --write for a reviewed refresh.
"""
import runpy
from pathlib import Path
runpy.run_path(str(Path(__file__).with_name('gen')/'trainers.py'),run_name='__main__')
