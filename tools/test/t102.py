"""Vials and thread other characters still need for leveling must not grey out a Make gold recipe."""
import sys, runpy
from pathlib import Path
sys.argv = ['t102']; sys.dont_write_bytecode = True
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
local function findLocal(root, wanted, seen)
 seen = seen or {} if type(root) ~= 'function' or seen[root] then return end seen[root] = true
 for i=1,100 do local n,v = debug.getupvalue(root,i) if not n then break end if n == wanted then return v end end
 for i=1,100 do local n,v = debug.getupvalue(root,i) if not n then break end if type(v) == 'function' then local a = findLocal(v,wanted,seen) if a then return a end end end
end
GetBuildInfo = function() return '','','',16001 end
-- 38 herbs and 54 vials here; an alt's leveling step wants 59 vials
local HERB, VIAL, OUT_ID, RID = 2447, 3371, 3385, 3173
ns.db.settings.hold = {} ns.db.account.bank = {} ns.me.bank = {} ns.me.recipes = {} ns.EASIEST_GUIDES = {}
ns.me.profs = { Alchemy = { skill = 258, max = 300 } }
ns.CRAFT_GUIDES.Alchemy = nil
ns.CRAFT_GUIDES['First Aid'] = { steps = { { from=1, to=60, name='Alt step', crafts=59, mats={ {VIAL,1} } } } }
ns.db.chars = { [ns.charKey] = ns.me, ['Alt-Forever'] = { name='Alt', profs={ ['First Aid']={ skill=1, max=75 } }, bags={}, bank={}, recipes={}, routes={ ['First Aid']='tested' } } }
BAGS = { [0] = { {HERB,38}, {VIAL,54} } } ns.ScanBags(true)
C_Item.GetItemCount = function(id) return ns.me.bags[id] or 0 end
C_TradeSkillUI.GetAllRecipeIDs = function() return {RID} end
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionName='Alchemy', skillLevel=258, maxSkillLevel=300 } end
C_TradeSkillUI.GetRecipeInfo = function() return { name='Lesser Mana Potion', learned=true, relativeDifficulty=3 } end
C_TradeSkillUI.GetRecipeSchematic = function() return { outputItemID=OUT_ID, quantityMin=1, quantityMax=1, reagentSlotSchematics={
 { reagents={{itemID=HERB}}, quantityRequired=1 }, { reagents={{itemID=VIAL}}, quantityRequired=1 } } } end
ns.ScanRecipes() ns.cache = nil
local collect = findLocal(ns.RefreshCraftPanel, 'Collect')
local function gold() ns.cache = nil local _,_,_,g = collect() assert(#g == 1, 'one Make gold recipe') return g[1] end

assert(ns.BuildStockDemand()[VIAL].total >= 59 and (ns.DispositionBudget()[VIAL] or 0) == 0, 'fixture: no vial is spare')
local g = gold()
assert(g.physical == 38 and g.can == 38 and not g.protection, 'vials for an alt grey out the craft: '..tostring(g.can))

-- the button really starts the craft
local started
C_TradeSkillUI.CraftRecipe = function(_, n) started = n end
findLocal(ns.RefreshCraftPanel, 'Craft')(RID, 38, true)
assert(started == 38, 'the click is refused')

-- those vials are still never sold or mailed
for _, st in ipairs(ns.VendorSellList()) do assert(st.id ~= VIAL, 'needed vials offered to the vendor') end
for _, p in ipairs(ns.PostList()) do assert(p.id ~= VIAL, 'needed vials posted') end
for _, m in ipairs(ns.PlanMail(nil, true)) do for _, it in ipairs(m.items) do assert(it.id ~= VIAL, 'vendor mats mailed') end end

-- no vials left: the row asks for a vendor visit instead
ns.me.bags[VIAL] = nil BAGS[0][2] = false
g = gold() assert(g.can == 0 and g.noVendor == 38 and #g.lacking == 1, 'missing vials ask for the vendor')
ns.me.bags[VIAL] = 54 BAGS[0][2] = {VIAL,54}

-- a hold still keeps vials back
ns.db.settings.hold = { [VIAL] = 0 }
g = gold() assert(g.can == 0 and g.protection and g.limitMat == VIAL, 'held vials spent')

-- herbs someone needs for leveling stay protected, and the button says so
ns.db.settings.hold = {}
ns.CRAFT_GUIDES['First Aid'].steps[1].mats = { {HERB,1} }
g = gold() assert(g.can == 0 and g.physical == 38 and g.limitMat == HERB, 'needed herbs spent')
local tip = {}
GameTooltip.SetOwner = function() end
GameTooltip.SetText = function(_, t) tip[#tip+1] = t end
GameTooltip.AddLine = function(_, t) tip[#tip+1] = t end
ProfessionsFrame = CreateFrame('Frame', 'ProfessionsFrame') ProfessionsFrame:Show()
local make = CreateFrame
CreateFrame = function(kind, ...) local f = make(kind, ...) if kind == 'ScrollFrame' then f.ScrollBar = make('Frame') end return f end
ns.MakeDockable = function(f) return f end ns.MakeScalable = function() end ns.DockPanel = function() end ns.AttachTo = function() end
ns.cache = nil ns.ToggleCraftPanel(true)
local row
for _, f in ipairs(FRAMES) do local e = rawget(f, 'e') if type(e) == 'table' and e.id == RID and e.profit then row = f end end
assert(row and row.all._enabled == false, 'protected row stays disabled')
tip = {} row.all._OnEnter(row.all)
local text = table.concat(tip, '\n')
assert(text:find('Peacebloom is set aside') and text:find('First Aid: ') and not text:find('Not enough mats'), text)
''')
print('vendor reagents never grey out a Make gold craft; protected herbs say who they are for')
