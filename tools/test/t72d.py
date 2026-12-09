import sys, runpy
sys.argv=['x']
g=runpy.run_path(__import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)),'harness.py'))
lua=g['lua']
print(lua.execute('''local ns=NS local bad={} local n=0
for prof,e in pairs(ns.EASIEST_GUIDES) do for _,fac in ipairs({"Alliance","Horde"}) do local g=e[fac]
  local prev=1
  for i,s in ipairs(g.steps) do n=n+1
    if not (s.from<s.to) or s.from~=prev or not s.spell or s.crafts<1 or (#s.mats==0 and s.name~="Disenchant") then bad[#bad+1]=prof..fac..i..s.name.." "..s.from.."-"..s.to end
    prev=s.to
    for _,m in ipairs(s.mats) do if not ns.ITEM_NAMES[m[1]] then bad[#bad+1]="noname "..m[1] end end
  end
  if prev~=300 then bad[#bad+1]=prof..fac.." ends "..prev end
  if g.skillLine~=ns.CRAFT_GUIDES[prof].skillLine then bad[#bad+1]=prof.." skillLine" end
end end
assert(n > 0 and #bad == 0, table.concat(bad, " | "))
return n.." steps; problems: "..table.concat(bad," | ")'''))
