"""Mailbox tool explanations must agree with real protection, even without professions."""
import runpy,sys
from pathlib import Path
sys.argv=['t95'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS
local function no(list,id) for _,e in ipairs(list) do assert(e.id~=id,'protected tool entered action plan '..id) end end
local function check(id)
 BAGS={[0]={{id,1},{765,2}}};ns.ScanBags(true);ns.cache=nil
 for _,m in ipairs(ns.PlanMail()) do no(m.items,id) end
 local k=ns.mailKept[id];assert(k and k.n==1 and k.why:find('profession tool') and not k.why:find('sell it'),'mailbox must explain protection, not vendor purchase source')
 no(ns.VendorSellList(),id);no(ns.PlanDeposit(),id);no(ns.PlanDepositAll(),id)
 -- Existing AH policy reserves tools for recorded users, while unused/excess
 -- copies may be deliberately posted. Do not change that policy for a text fix.
 if ns.ToolKeep(id,ns.charKey)>0 then no(ns.PostList(),id) end
 assert(not ns.SellingMailable({id=id,bag=0,slot=1,count=1}),'selling-character mail rejects tools')
end
ns.db.chars={[ns.charKey]=ns.me};ns.me.profs={};ns.me.bank={};ns.db.settings.hold={}
-- All established IDs, including rods, replacement knives, fishing and multi-purpose tools.
for id in pairs(ns.TOOLS) do check(id) end
for _,p in ipairs({'Mining','Blacksmithing','Engineering','Enchanting','Skinning'}) do
 ns.me.profs={[p]={skill=1,max=75}};check(2901);check(5956)
end
-- Scanned localized names remain recognized without a current profession snapshot.
local info=ns.GetItemInfo;ns.GetItemInfo=function(id) if id==900001 then return 'Outil localise' end;return info(id) end
ns.db.toolNames={['Outil localise']='Engineering'};ns.me.profs={};check(900001)
ns.db.settings.hold[2901]=0;check(2901)
-- Multiple copies are counted exactly once; no metadata-dependent gear pass doubles them.
BAGS={[0]={{2901,2},{5956,1}}};ns.ScanBags(true);ns.cache=nil;ns.PlanMail();assert(ns.mailKept[2901].n==2 and ns.mailKept[5956].n==1)
''')
print('mailbox explanations and tool protection across profession snapshots passed')
