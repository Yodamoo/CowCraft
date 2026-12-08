import sys, runpy
sys.argv=['x']
g=runpy.run_path(__import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)),'harness.py'))
lua=g['lua']; show=g['show']
lua.execute('NS.db.chars["Pinky-Forever"].faction="Alliance"')
show('guide')
show('route easiest')
lua.execute('NS.Refresh()')
print('-----after easiest')
lua.execute('OUT={}'); lua.execute('NS.Refresh()')
import re
for t in list(lua.eval('OUT').values()):
    t=re.sub(r'\|c[0-9a-fA-F]{8}|\|r|\|T[^|]*\|t','',str(t))
    if t.strip(): print(t[:160])
