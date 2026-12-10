import lupa, re, sys
from lupa.lua51 import LuaRuntime
lua = LuaRuntime(unpack_returned_tuples=True)
stub = r'''
table.unpack = unpack
load = loadstring
local function obj()
  local o = {}
  return setmetatable(o, {__index=function(t,k)
    if k:sub(1,1):match("%l") then return nil end
    if k=="SetEnabled" then return function(self,v) self._enabled=v end end
    if k=="RegisterEvent" then return function(self,e) self._events=rawget(self,"_events") or {}; self._events[e]=true end end
    if k=="Enable" then return function(self) self._enabled=true end end
    if k=="Disable" then return function(self) self._enabled=false end end
    if k=="GetWidth" then return function() return 610 end end
    if k=="GetStringHeight" then return function() return 12 end end
    if k=="GetStringWidth" then return function() return 50 end end
    if k=="GetFrameLevel" then return function() return 1 end end
    if k=="IsShown" then return function(self) return self._shown end end
    if k=="Show" then return function(self) self._shown=true; if self._onshow then self._onshow() end end end
    if k=="Hide" then return function(self) self._shown=false end end
    if k=="SetScript" then return function(self,n,f) if n=="OnShow" then self._onshow=f end; self["_"..n]=f end end
    if k=="SetText" then return function(self,t) self._text=t; OUT[#OUT+1]=t end end
    if k=="CreateFontString" then return function() return obj() end end
    return function() return obj() end end})
end
OUT = {}
FRAMES = {}
function CreateFrame(_, name) local o = obj(); FRAMES[#FRAMES+1] = o; if name then _G[name]=o end; return o end
UIParent = obj(); GameTooltip = obj(); ItemRefTooltip=obj()
UISpecialFrames = {}; tinsert = table.insert; wipe = function(t) for k in pairs(t) do t[k]=nil end return t end
C_Timer = { After=function(s,f) PENDING[#PENDING+1]=f end, NewTimer=function(s,f) PENDING[#PENDING+1]=f; return {Cancel=function() end} end }
PENDING = {}
time = os.time
function UnitFullName() return "Pinky", "Forever" end
function GetRealmName() return "Forever" end
function UnitClass() return "Warlock","WARLOCK" end
function UnitFactionGroup() return "Alliance" end
function UnitLevel() return 40 end
function GetProfessions() return 1, 2, nil, 4, 5 end
local P = { {"Alchemy",nil,152,225,0,0,171}, {"Herbalism",nil,180,225,0,0,182}, nil, {"Fishing",nil,60,75,0,0,356}, {"Cooking",nil,40,75,0,0,185} }
function GetProfessionInfo(i) return table.unpack(P[i]) end
NUM_BAG_SLOTS=4
BAGS = { [0]={ {765,20}, {2447,15}, {3371,30}, {2589,40}, {4306, 12} }, [1]={ {2770, 33} } }
C_Container = { GetContainerNumSlots=function(b) return BAGS[b] and #BAGS[b] or 0 end,
  GetContainerItemInfo=function(b,s) local x=BAGS[b][s]; return {itemID=x[1], stackCount=x[2]} end }
ITEMS = { [765]={"Silverleaf",1,4}, [2447]={"Peacebloom",1,4}, [3371]={"Empty Vial",1,1}, [2589]={"Linen Cloth",1,13}, [4306]={"Silk Cloth",1,150}, [3820]={"Stranglekelp",1,15}, [2770]={"Copper Ore",1,5}, [3385]={"Lesser Mana Potion",1,100} }
C_Item = { GetItemInfo=function(id) local x=ITEMS[id]; if not x then return nil end; return x[1], "|cffffffff|Hitem:"..id.."|h["..x[1].."]|h|r", x[2], 1,1,"","",20,"",0,x[3],7,0,0 end,
  GetItemInfoInstant=function(id) return id, "", "", "", 0, 7, 0 end, RequestLoadItemDataByID=function() end }
TSM_API = { GetCustomPriceValue=function(s, i) local id=tonumber(i:match("%d+")); local t={[765]=30,[2447]=20,[3820]=500,[2589]=40,[4306]=900,[3385]=2500,[3371]=4,[785]=50,[3827]=5000} return t[id] end }
C_TradeSkillUI = { GetAllRecipeIDs=function() return {3173, 2331, 3452, 11479} end, IsTradeSkillReady=function() return true end,
  GetBaseProfessionInfo=function() return {professionName="Alchemy", skillLevel=152, maxSkillLevel=225} end,
  GetRecipeInfo=function(id) if id==3173 then return {name="Lesser Mana Potion", learned=true, relativeDifficulty=1, numSkillUps=1} end; if id==3452 then return {name="Mana Potion", learned=false, relativeDifficulty=0} end; if id==11479 then return {name="Transmute: Iron to Gold", learned=true, relativeDifficulty=3} end return {name="Minor Mana Potion", learned=true, relativeDifficulty=3} end,
  GetRecipeSchematic=function(id) if id==3173 then return {outputItemID=3385, quantityMin=1, quantityMax=1, reagentSlotSchematics={ {reagents={{itemID=785}}, quantityRequired=1}, {reagents={{itemID=3820}}, quantityRequired=1}, {reagents={{itemID=3371}}, quantityRequired=1} } } end
     if id==3452 then return {outputItemID=3827, quantityMin=1, reagentSlotSchematics={ {reagents={{itemID=4306}}, quantityRequired=1} } } end
     return {outputItemID=2455, quantityMin=1, reagentSlotSchematics={}} end }
RAID_CLASS_COLORS = { WARLOCK={colorStr="ff8787ed"} }
SlashCmdList = {}
StaticPopupDialogs = {}
function StaticPopup_Show(n, text, _, data) print("POPUP: "..text); data.fn() end
function InCombatLockdown() return false end
CURSOR=nil
function CursorHasItem() return CURSOR ~= nil end
function ClearCursor() CURSOR=nil end
bit = { band=function(a,b) return 0 end }
NUM_BAG_SLOTS=4
Enum = { BagIndex = { CharacterBankTab_1 = 6, CharacterBankTab_2 = 7 } }
BAGS[6] = { {2589, 20}, {2449, 10}, {785, 9}, {4306, 5}, {3820,200}, {785, 40}, false, false, false }
BAGS[7] = { false, false }
BAGS[2] = { false, false, false }
C_Container.GetContainerNumSlots=function(b) return BAGS[b] and #BAGS[b] or 0 end
C_Container.GetContainerItemInfo=function(b,s) local x=BAGS[b] and BAGS[b][s]; if not x then return nil end; return {itemID=x[1], stackCount=x[2]} end
C_Container.GetContainerNumFreeSlots=function(b) return 1, 0 end
C_Container.PickupContainerItem=function(b,s) if CURSOR then BAGS[b][s]=CURSOR; CURSOR=nil else CURSOR=BAGS[b][s]; BAGS[b][s]=false end end
Auctionator = { API = { v1 = { ConvertToSearchString=function(c,t) return t.searchString..";;;;;;;;;"..tostring(t.maxPrice)..";;#;;"..t.quantity end, CreateShoppingList=function(c,n,l) print("LIST "..n..": "..table.concat(l," | ")) end } } }
function OUTPRINT() end
function UnitAffectingCombat() return false end
function PlaySound(k) print("SOUND", k) end
function GetTime() return os.time() end
C_TradeSkillUI.GetRecipeCooldown=function(id) if id==11479 then return 0 end return nil end
function GetCoinTextureString(c) return c.."c" end
'''
lua.execute(stub)
import os
d=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','CowCraft')+'/'
for f in [l.strip() for l in open(d+'CowCraft.toc', encoding='utf-8') if l.strip().endswith('.lua')]:
    src=open(d+f, encoding="utf-8").read()
    fn=lua.execute('return function(src, name) local f, e = load(src, name); if not f then error(e) end; return f end')(src, f)
    lua.eval('function(f, ns) f("CowCraft", ns) end')(fn, lua.eval('NS or (function() NS={} return NS end)()'))
lua.execute('''
local ns = NS
ns.CC._OnEvent(ns.CC, "ADDON_LOADED", "CowCraft")
-- fake a second char
CowCraftDB.chars["Mr Smythe-Forever"] = { name="Mr Smythe", class="ROGUE", level=38, profs={Leatherworking={skill=148,max=150}, Skinning={skill=150,max=225}}, bags={[2319]=60,[765]=10}, bank={[4234]=12}, recipes={} }
-- Historical planner fixtures deliberately use Tested. Default/migration tests
-- clear these explicit profession choices in t85, rather than changing old expectations.
for _, c in pairs(ns.db.chars) do
 c.routes = {}
 for _, prof in ipairs(ns.PROF_ORDER) do c.routes[prof] = "tested" end
end
ns.CC._OnEvent(ns.CC, "PLAYER_LOGIN")
ns.CC._OnEvent(ns.CC, "TRADE_SKILL_SHOW")
local n=0; while #PENDING>0 and n<50 do local f=table.remove(PENDING,1); f(); n=n+1 end
''')
def show(cmd):
    lua.execute('OUT={}')
    lua.eval('function(c) SlashCmdList.COWCRAFT(c) local n=0; while #PENDING>0 and n<50 do local f=table.remove(PENDING,1); f(); n=n+1 end end')(cmd)
    out = list(lua.eval('OUT').values())
    for t in out:
        t = re.sub(r'\|c[0-9a-fA-F]{8}|\|r','',t); t=re.sub(r'\|H[^|]*\|h','',t).replace('|h','')
        if t.strip() and t not in ('Overview','Guide','Leveling mats','Sell / AH','CowCraft |cffa0a0a0- profession leveling') and 'profession leveling' not in t: print(t)
for c in sys.argv[1:]:
    print('=====', c); show(c)
