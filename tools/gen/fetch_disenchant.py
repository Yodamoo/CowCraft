"""Audit every snapshot item against public Forever per-item observations, never Classic brackets.

Raw item records stay in ignored dist. A reviewed snapshot can be imported by disenchant.py.
"""
import concurrent.futures
import json
from pathlib import Path
import re
import urllib.request
import time

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / 'dist/de-observations'

def fetch(item):
    target = CACHE / (item + '.json')
    if target.exists():
        return json.loads(target.read_text())
    time.sleep(.35)
    url = 'https://maxdps.com/forever/items/' + item
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
        with urllib.request.urlopen(req, timeout=25) as response:
            html = response.read().decode('utf-8')
        match = re.search(r'<script[^>]+id="item-triage-data"[^>]*>(.*?)</script>', html, re.S)
        data = json.loads(match[1])
        assert data['id'] == int(item), 'item identity mismatch'
        result = {'id': int(item), 'url': url, 'disenchant': data['disenchant']}
        target.write_text(json.dumps(result, sort_keys=True) + '\n', encoding='utf-8')
        return result
    except Exception as exc:
        return {'id': int(item), 'error': type(exc).__name__, 'status': getattr(exc, 'code', None)}

if __name__ == '__main__':
    CACHE.mkdir(parents=True, exist_ok=True)
    items = json.loads((ROOT / 'tools/gen/disenchant_items.json').read_text())['items']
    records = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        for record in pool.map(fetch, items):
            records.append(record)
            if len(records) % 100 == 0:
                print(f'{len(records)}/{len(items)} audited', flush=True)
    (ROOT / 'dist/de-audit.json').write_text(json.dumps(records, indent=2) + '\n')
    print('Audit saved to dist/de-audit.json', flush=True)
