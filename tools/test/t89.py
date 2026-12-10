"""Native snapshots and downstream prices with both integrations absent."""
import sys,runpy
from pathlib import Path
sys.argv=['t89'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;TSM_API=nil;Auctionator=nil;UnitName=function() return 'Tester' end;GetBuildInfo=function() return '', '', '',16001 end
local clock=2000000000;time=function() return clock end;GetTime=time
PENDING={};local timers={};C_Timer.After=function(delay,fn) timers[#timers+1]={delay,fn} end
local function drain(short) for j=1,1000 do local idx;for i,t in ipairs(timers) do if t[1]<=short then idx=i break end end;if not idx then return end;local t=table.remove(timers,idx);t[2]() end;error('timer avalanche') end
ns.AHOpen=function() return true end;ns.UpdateAHPanel=function() end;ns.Changed=function() ns.cache=nil end
ns.db.ah={};ns.db.bulkRequests={}
local sent=0;local count=503
C_AuctionHouse={ReplicateItems=function() sent=sent+1 end,GetNumReplicateItems=function() return count end,
 GetReplicateItemInfo=function(i)
  if i==501 then return nil end
  if i==502 then return 'bid only',nil,20,nil,nil,nil,nil,nil,nil,0,nil,nil,nil,nil,nil,nil,2447,true end
  return nil,nil,20,nil,nil,nil,nil,nil,nil,2000,nil,nil,nil,nil,nil,nil,765,false
 end}
assert(ns.StartBulkScan());assert(ns.ScanRunning() and sent==1)
ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');drain(0.05)
assert(not ns.ScanRunning());local p,age,r=ns.OwnPrice(765);assert(p==100 and age==0 and r.q==10020,'unit normalization and valid unloaded item IDs')
assert(not ns.OwnPrice(2447),'bid-only rows are not a zero price observation')
assert(ns.Price(765)==100 and ns.PriceFresh(765) and ns.PriceSourceName()=='CowCraft')
assert(not ns.StartBulkScan() and sent==1,'cooldown respected')
-- Unrelated event while idle cannot overwrite a snapshot.
count=0;ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(ns.OwnPrice(765)==100)
clock=clock+901;assert(ns.StartBulkScan());ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(ns.OwnPrice(765)==100)
-- An empty completed snapshot does not rejuvenate an old item price.
local _,oldAge=ns.OwnPrice(765);assert(oldAge==901)
clock=clock+901;assert(ns.StartBulkScan());ns.CancelScan();drain(999);assert(not ns.ScanRunning())
clock=clock+901;assert(ns.StartBulkScan());drain(999);assert(not ns.ScanRunning(),'timeout recovers without writes')
clock=clock+901;assert(ns.StartBulkScan());ns._BulkEvent('AUCTION_HOUSE_CLOSED');assert(not ns.ScanRunning())
-- Commit failure must restore records and release the scanner state.
clock=clock+901;count=2;C_AuctionHouse.GetReplicateItemInfo=function(i) return 'item',nil,1,nil,nil,nil,nil,nil,nil,2000000001,nil,nil,nil,nil,nil,nil,i==0 and 765 or 2447,true end
local record=ns.RecordSnapshotPrice;local writes=0;local completed=ns.db.bulkCompleted[ns.PriceScope()].at
ns.RecordSnapshotPrice=function(id,rows) writes=writes+1;record(id,rows);if writes==2 then error('injected commit failure') end end
assert(ns.StartBulkScan());ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(not ns.ScanRunning() and ns.OwnPrice(765)==100 and not ns.OwnPrice(2447) and ns.db.bulkCompleted[ns.PriceScope()].at==completed,'failed commit restored every touched record without false completion')
ns.RecordSnapshotPrice=record
clock=clock+901;assert(ns.StartBulkScan());ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(ns.OwnPrice(765)==2000000001,'no invented monetary ceiling')
-- Return to earlier value for the cross-scope assertions below.
ns.AHStore()[765].m=100;ns.ClearPrices()
-- Cancellation between commit batches restores even the already-written chunk.
clock=clock+901;count=130;C_AuctionHouse.GetReplicateItemInfo=function(i) return 'item',nil,1,nil,nil,nil,nil,nil,nil,100,nil,nil,nil,nil,nil,nil,200000+i,true end
assert(ns.StartBulkScan());ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(ns.ScanRunning() and ns.AHStore()[200000]);ns.CancelBulkScan();drain(0.05);assert(not ns.ScanRunning() and not ns.AHStore()[200000],'chunked commit cancellation restores staged writes')
-- Scope changes between commit chunks restore the captured store only.
clock=clock+901;local originalStore=ns.AHStore();assert(ns.StartBulkScan());ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(originalStore[200000])
UnitFactionGroup=function() return 'Horde' end;local otherStore=ns.AHStore();otherStore[200000]={m=777,t=clock,observedAt=clock};drain(0.05)
assert(not ns.ScanRunning() and not originalStore[200000],'old scope restored after interrupted commit')
assert(otherStore[200000] and otherStore[200000].m==777,'rollback must not alter the new scope')
UnitFactionGroup=function() return 'Alliance' end;ns.ClearPrices()
-- Throttle and malformed snapshot size fail closed without false completion.
clock=clock+901;C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end;local before=sent;assert(not ns.StartBulkScan() and sent==before)
C_AuctionHouse.IsThrottledMessageSystemReady=nil;assert(ns.StartBulkScan());count=-1;ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');assert(not ns.ScanRunning())
clock=clock+901;C_AuctionHouse.ReplicateItems=nil;assert(not ns.StartBulkScan(),'capability fallback')
local target=0;ns.StartScan=function(scope) target=target+1;assert(scope=='mine') end;ns.StartPriceScan('mine');assert(target==1)
-- Scope separation never leaks prices to another faction/ruleset.
UnitFactionGroup=function() return 'Horde' end;ns.ClearPrices();assert(ns.OwnPrice(765)==nil and ns.Price(765)==nil)
UnitFactionGroup=function() return 'Alliance' end;ns.ClearPrices();assert(ns.OwnPrice(765)==100)
-- A native-mode peer's actual observation age survives sharing, and D packets
-- cannot cross a faction switch between an offer and its response.
ns.db.ah={};ns.db.shared={};local peer='Native Peer';ns.db.settings.sharePrices=true
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','O:Forever~16001:Alliance:5:1','WHISPER',peer)
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','D:l9,2s,k,5;','WHISPER',peer) -- 765,100,20,5min
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','E','WHISPER',peer)
local value,from,sharedAge=ns.SharedPrice(765);assert(value==100 and sharedAge==300 and from==peer and ns.Price(765)==100)
clock=clock+601;ns.db.ah={};ns.db.shared={};ns.ClearPrices()
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','O:Forever~16001:Alliance:0:1','WHISPER',peer)
UnitFactionGroup=function() return 'Horde' end
ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH','D:l9,2s,k,0;','WHISPER',peer);assert(not ns.SharedPrice(765),'incoming transfer remains scoped')
UnitFactionGroup=function() return 'Alliance' end;ns.ClearPrices()
-- Native guide, mail, advice and safe-sale planners remain usable without integrations.
ns.cache=nil;assert(type(ns.Analyze())=='table' and type(ns.PlanMail())=='table' and type(ns.AHBuyList())=='table' and type(ns.PostList())=='table')
''')
print('native bulk chunking/events/cooldown/empty/timeout/cancel/fallback/scope and no-integration journey passed')
