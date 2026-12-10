import sys, runpy
sys.argv=['x']
g=runpy.run_path(__import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)),'harness.py'))
lua=g['lua']; show=g['show']
q='''local ns=NS ns.db.settings.filter=false ns.cache=nil local a=ns.Analyze(); local out={} for _,id in ipairs({4234,4461,7067,4236,1529,3864}) do local n=a.need[id]; local s={} for _,u in ipairs(n and n.uses or {}) do s[#s+1]=u.step.name.." "..u.amount end out[#out+1]=id..": "..table.concat(s,", ") end return table.concat(out," | ")'''
lua.execute('NS.db.chars["Mr Smythe-Forever"].faction="Alliance"')
print('TESTED ', lua.execute(q))
lua.execute('NS.SetRoute("Mr Smythe-Forever","Leatherworking","easiest")')
print('EASIEST', lua.execute(q))
for c in ['', 'mats']: pass

lua.execute('''
local ns = NS
ns.cache = nil
local a = {need=ns.BuildDemand()}
assert(a.need[4461] and a.need[7067], "easiest route requires raptor hide and elemental earth")
ns.SetRoute("Mr Smythe-Forever","Leatherworking","tested")
ns.cache = nil
local b = {need=ns.BuildDemand()}
assert(not b.need[4461] and not b.need[7067], "selected Tested planning must not inherit Easiest mats")
''')
