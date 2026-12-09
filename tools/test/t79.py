"""Synthetic account bank capability/access matrix, not an in-game reproduction."""
import runpy
import sys
from pathlib import Path
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
ns.CC._OnEvent(ns.CC, 'BANKFRAME_OPENED')
local function seed()
  ns.db.account.bank = {[765]=99}
  ns.db.account.seen = 123
end
local function retained()
  assert(ns.db.account.bank[765] == 99 and ns.db.account.seen == 123)
end
seed() ns.ScanBank() retained() -- enum absent: unsupported
Enum.BagIndex.AccountBankTab_1 = 13
Enum.BankType = {Account=2}
BAGS[13] = {false, false}
C_Bank = {CanUseBank=function(kind) assert(kind == 2) return true end}
seed() ns.ScanBank()
assert(next(ns.db.account.bank) == nil and ns.db.account.seen ~= 123,
  'readable empty account bank must clear old ownership')
assert(ns.Owned(765) < 99, 'cleared account counts must reach ownership helpers')
BAGS[13] = {{765,7},false}
ns.ScanBank() assert(ns.db.account.bank[765] == 7)
BAGS[13] = {} seed() ns.ScanBank() retained() -- closing: zero slots
BAGS[13] = {false,false}
C_Bank.CanUseBank = function() return false end
seed() ns.ScanBank() retained() -- inaccessible, even with cached slot counts
BAGS[13] = {{765,7},false}
seed() ns.ScanBank() retained() -- denied access beats cached contents too
C_Bank.CanUseBank = function() error('unavailable') end
seed() ns.ScanBank() retained()
C_Bank = nil BAGS[13] = {false,false}
seed() ns.ScanBank() retained() -- no predicate: empty is ambiguous
BAGS[13] = {{765,7},false}
ns.ScanBank() assert(ns.db.account.bank[765] == 7) -- legacy positive evidence
C_Bank = {CanUseBank=function() return true end}
local old = C_Container.GetContainerNumSlots
C_Container.GetContainerNumSlots = function(bag) if bag == 13 then error('not ready') end return old(bag) end
seed() ns.ScanBank() retained() -- errors preserve snapshot
C_Container.GetContainerNumSlots = old
ns.CC._OnEvent(ns.CC, 'BANKFRAME_CLOSED')
BAGS[13] = {false,false}
seed() ns.ScanBank() retained()
''')
print('account-bank supported/empty/unsupported/denied/closing/error assertions passed')
