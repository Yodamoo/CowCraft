import sys, runpy
sys.argv=['x']
g=runpy.run_path(__import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)),'harness.py'))
lua=g['lua']; show=g['show']
show('route')
print(lua.execute('''local ns=NS
local k="Mr Smythe-Forever"
local g=ns.GuideFor("Leatherworking",k); local i=ns.StepIndex(g.steps,148)
local a=g.source.." step "..g.steps[i].name
ns.db.chars[k].faction="Alliance"
ns.SetRoute(k,"Leatherworking","easiest")
g=ns.GuideFor("Leatherworking",k); i=ns.StepIndex(g.steps,148)
local b=g.source.." step "..g.steps[i].name.." "..g.steps[i].from.."-"..g.steps[i].to
ns.db.chars[k].faction="Horde"
g=ns.GuideFor("Leatherworking",k); i=ns.StepIndex(g.steps,166)
local c=g.steps[i].name
-- mining (no easiest) falls back
local m=ns.GuideFor("Mining",k) and ns.GuideFor("Mining",k).source
-- current char (alchemy) stays tested
local d=ns.GuideFor("Alchemy").source
return a.." || "..b.." || horde166 "..c.." || "..tostring(m).." || "..d'''))
# demand includes easiest mats now (Heavy Armor Kit -> heavy leather 4234, raptor hide belt alliance)
print(lua.execute('''local ns=NS ns.cache=nil local a=ns.Analyze(); local n=a.need[4234]; local s={} for _,u in ipairs(n and n.uses or {}) do s[#s+1]=u.name.." "..u.prof.." "..u.step.name.." "..u.amount end return table.concat(s,"; ")'''))
show('route')
show('route tested Mr Smythe')
print(lua.execute('''local ns=NS ns.cache=nil local a=ns.Analyze(); local n=a.need[4234]; local s={} for _,u in ipairs(n and n.uses or {}) do s[#s+1]=u.step.name.." "..u.amount end return table.concat(s,"; ")'''))

lua.execute('''
local ns = NS
local key = "Mr Smythe-Forever"
assert(ns.GuideFor("Leatherworking", key).source:find("Tried & Tested", 1, true))
ns.SetRoute(key,"Leatherworking","easiest")
assert(ns.GuideFor("Leatherworking", key).source:find("Easiest", 1, true))
assert(ns.GuideFor("Alchemy").source:find("Tried & Tested", 1, true))
''')
