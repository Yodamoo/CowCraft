import sys, runpy
sys.argv=['x']
g=runpy.run_path(__import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)),'harness.py'))
lua=g['lua']; show=g['show']
lua.execute('for k,c in pairs(NS.db.chars) do c.faction="Horde" end')
show('route easiest'); show('route easiest Mr Smythe')
for c in ['', 'guide', 'mats', 'sell', 'bank', 'needs', 'why', 'tiers']:
    try:
        lua.execute('OUT={}'); show(c); print('OK', c)
    except Exception as e: raise AssertionError((c, e))
print(lua.execute('local ns=NS ns.cache=nil local ok,e=pcall(function() return #ns.AHBuyList(true,false) end) assert(ok, e) return tostring(ok).." "..tostring(e)'))
print(lua.execute('local ns=NS local ok,e=pcall(function() local m=ns.BuyList("Mr Smythe-Forever","Leatherworking",true) local s={} for _,x in ipairs(m) do s[#s+1]=x.id..":"..x.qty end return table.concat(s,",") end) assert(ok, e) return tostring(ok).." "..tostring(e)'))
print(lua.execute('local ns=NS local ok,e=pcall(function() return ns.PlanMail and #ns.PlanMail() end) assert(ok, e) return tostring(ok).." "..tostring(e)'))
