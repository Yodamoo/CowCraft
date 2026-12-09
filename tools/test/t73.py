# Guide toolbar layout: no button may overlap another, at several window widths and character counts
import sys, os, runpy, re
sys.argv=['x']
g=runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)),'harness.py'))
lua=g['lua']; show=g['show']
lua.execute(r'''
ALL = {}
local function strip(t) t=tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t","II") return t end
local function obj(parent)
  local o = {_w=0,_h=0,_parent=parent}
  ALL[#ALL+1]=o
  return setmetatable(o, {__index=function(t,k)
    if k:sub(1,1):match("%l") or k:sub(1,1)=="_" then return nil end
    if k=="SetSize" then return function(s,w,h) s._w,s._h=w,h end end
    if k=="SetWidth" then return function(s,w) s._w=w end end
    if k=="SetHeight" then return function(s,h) s._h=h end end
    if k=="GetWidth" then return function(s) return s._w end end
    if k=="GetHeight" then return function(s) return s._h end end
    if k=="ClearAllPoints" then return function(s) s._pts={} end end
    if k=="SetPoint" then return function(s,p,rel,rp,x,y) s._pts=s._pts or {}; if type(rel)=="number" then x,y=rel,rp rel=nil end s._pts[#s._pts+1]={p,rel,rp,x or 0,y or 0} end end
    if k=="GetFontString" then return function(s) s._fs=s._fs or obj(); s._fs._owner=s return s._fs end end
    if k=="GetStringWidth" then return function(s) local tx = s._owner and s._owner._text or s._text return #strip(tx)*7 end end
    if k=="GetStringHeight" then return function() return 12 end end
    if k=="IsShown" then return function(s) return s._shown end end
    if k=="Show" then return function(s) s._shown=true; if s._onshow then s._onshow() end end end
    if k=="Hide" then return function(s) s._shown=false end end
    if k=="SetShown" then return function(s,v) s._shown=v and true or false end end
    if k=="SetScript" then return function(s,n,f) if n=="OnShow" then s._onshow=f end; s["_"..n]=f end end
    if k=="SetText" then return function(s,t) s._text=t; OUT[#OUT+1]=t end end
    if k=="GetText" then return function(s) return s._text end end
    if k=="CreateFontString" or k=="CreateTexture" then return function() return obj() end end
    return function() return obj() end end})
end
CreateFrame = function(_, name, parent) local o=obj(parent) if name then _G[name]=o end return o end
for i, n in ipairs({"Airlia Luna","Anastriana Shadowmane"}) do
  CowCraftDB.chars[n.."-Forever"] = { name=n, class="DRUID", level=30, profs={Cooking={skill=40,max=75}}, bags={}, bank={}, recipes={} }
end
''')
show('guide')
def check(label):
    bad = lua.execute(r'''
local f = CowCraftFrame
local bar
for _, o in ipairs(ALL) do if o._parent == f and o._h == ROWH then end end
local boxes = {}
for _, o in ipairs(ALL) do
  if o._shown and o._pts and #o._pts == 1 and o._text and o._parent and o._parent._parent == f and o._parent ~= f then
    bar = o._parent
    local p = o._pts[1]
    local W = f._w - 28
    local x = p[1] == "TOPLEFT" and p[4] or (W + p[4] - o._w)
    boxes[#boxes+1] = {o._text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""), x, -p[5], o._w, W}
  end
end
local out = {}
for i = 1, #boxes do local a = boxes[i]
  if a[2] < 0 or a[2] + a[4] > a[5] + 0.1 then out[#out+1] = "OUT OF BAR: " .. a[1] end
  for j = i + 1, #boxes do local b = boxes[j]
    if a[3] == b[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4] then out[#out+1] = "OVERLAP: " .. a[1] .. " / " .. b[1] end
  end
end
out[#out+1] = "rows=" .. (bar and bar._h/26 or "?") .. " buttons=" .. #boxes
return table.concat(out, "\n")
''')
    assert "OVERLAP:" not in bad and "OUT OF BAR:" not in bad, (label, bad)
    assert "buttons=11" in bad, (label, bad)
    print(label, bad)
for w in (740, 760, 900, 1100):
    lua.execute('CowCraftFrame._w=%d NS.Refresh()' % w)
    check('w=%d' % w)
lua.execute('local f=CowCraftFrame for k,c in pairs(CowCraftDB.chars) do if c.name=="Mr Smythe" then f._w=740 end end NS.Refresh()')
