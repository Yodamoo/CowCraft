"""Two auction houses: detection, separate price/sales memory, sharing, tooltip and posting costs."""
import sys,runpy
from pathlib import Path
sys.argv=['t103'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;TSM_API=nil;Auctionator=nil
UnitName=function() return 'Tester' end;GetBuildInfo=function() return '','','',16001 end
local clock=2000000000;time=function() return clock end;GetTime=time
local timers={};C_Timer.After=function(d,fn) timers[#timers+1]={d,fn} end
local function drain(max) for _=1,2000 do local ix;for i,t in ipairs(timers) do if t[1]<=max then ix=i break end end;if not ix then return end;table.remove(timers,ix)[2]() end;error('timer avalanche') end
local said={};ns.say=function(t) said[#said+1]=t end
ns.UpdateAHPanel=function() end
local guid,map,depRatio='Creature-0-1-0-1-8670-0000',1453,0.6
UnitGUID=function(u) return u=='npc' and guid or nil end
C_Map={GetBestMapForUnit=function() return map end}
local price=2000
C_AuctionHouse={ReplicateItems=function() end,GetNumReplicateItems=function() return 1 end,
 GetReplicateItemInfo=function() return nil,nil,20,nil,nil,nil,nil,nil,nil,price,nil,nil,nil,nil,nil,nil,765,true end,
 CalculateCommodityDeposit=function(id,dur,n) return ({[2589]=13,[2770]=5})[id] and ({[2589]=13,[2770]=5})[id]*n*depRatio or 0 end}
local function open(npc,m) guid=npc and ('Creature-0-1-0-1-'..npc..'-0000') or nil;map=m or 1453;ns._ScanEvent('AUCTION_HOUSE_SHOW') end
local function close() ns._ScanEvent('AUCTION_HOUSE_CLOSED') end
local function scan(p) price=p;clock=clock+901;assert(ns.StartBulkScan());ns._BulkEvent('REPLICATE_ITEM_LIST_UPDATE');drain(0.05);assert(not ns.ScanRunning()) end

-- detection: known auctioneers win over everything
ns.db.ah,ns.db.shared,ns.db.deposit={},{},{}
open(8670);local h,sure=ns.AHHouse();assert(h=='faction' and sure);close()
open(258878);h,sure=ns.AHHouse();assert(h=='neutral' and not sure,'unconfirmed auctioneer: a guess, and says so');close()
depRatio=3;open(258878);h,sure=ns.AHHouse();assert(h=='neutral' and sure,'the deposit proves it');close()
open(999999);assert(ns.AHHouse()=='neutral');close()
depRatio=0.6;open(8661);assert(ns.AHHouse()=='neutral' and ns.db.ahDepositTells==false);close()
open(258878);h,sure=ns.AHHouse();assert(h=='neutral' and not sure,'a deposit that never changes proves nothing');close()
depRatio=3;open(9858);assert(ns.db.ahDepositTells==true);close();depRatio=0.6
open(258878);h,sure=ns.AHHouse();assert(h=='faction' and sure,'low deposit is proof once the client is known to tell');close()
ns.db.ahDepositTells=nil;open(999999,1446);h,sure=ns.AHHouse();assert(h=='neutral' and not sure);close()
open(999999);ns.SetHouse('neutral');close();open(999999);h,sure=ns.AHHouse();assert(h=='neutral' and sure,'your pick is remembered');close()
UnitGUID=function() error('secret') end;ns._ScanEvent('AUCTION_HOUSE_SHOW');assert(ns.AHHouse()=='faction');close()
UnitGUID=function(u) return u=='npc' and guid or nil end
assert(ns.AHHouse()=='faction')

-- separate prices; the advice price stays the faction one
open(8670);scan(2000);close();open(8661);scan(6000);close()
assert(ns.OwnPrice(765)==100 and ns.OwnPrice(765,'neutral')==300 and ns.Price(765)==100)
assert(ns.HousePrice(765)==100 and ns.HousePrice(765,'neutral')==300)
local neutral=ns.AHStore('neutral');UnitFactionGroup=function() return 'Horde' end;ns.ClearPrices()
assert(ns.AHStore('neutral')==neutral and not ns.OwnPrice(765),'both factions share the neutral market only')
UnitFactionGroup=function() return 'Alliance' end;ns.ClearPrices()

-- costs: 15% cut, five times the deposit, own sale rates
assert(ns.AHCut()==0.05 and ns.AHCut('neutral')==0.15)
assert(math.abs(ns.DepositPer(765)-4*0.6)<0.001 and math.abs(ns.DepositPer(765,'neutral')-4*3)<0.001)
local c=ns.CompareHouses(765);assert(c.better=='neutral' and c.neutral<300*0.85 and c.faction<95)
assert(ns.CompareHouses(2447)==nil)

-- sales by house, from the invoice's cut; the sender is learned for expired mail in any language
local mails={}
AUCTION_EXPIRED_MAIL_SUBJECT='Expired: %s'
GetInboxNumItems=function() return #mails end
GetInboxHeaderInfo=function(i) local m=mails[i] return nil,nil,m.from,m.subject,m.money or 0,nil,m.days end
GetInboxInvoiceInfo=function(i) local m=mails[i] if m.cut then return 'seller','Silverleaf',nil,m.total,m.total,10,m.cut,nil,nil,nil,20 end end
GetInboxItem=function() return 'Silverleaf',765,nil,20 end
ns.db.sales,ns.db.invoiceReceipts,ns.db.ahSender={},{},{}
mails={{from='Allianz',subject='Sold',money=1900,days=20,total=2000,cut=100},{from='Schwarzmeer',subject='Sold',money=5100,days=21,total=6000,cut=900},
 {from='Schwarzmeer',subject='Expired: Silverleaf',days=22},{from='Allianz',subject='Expired: Silverleaf',days=23}}
ns.ReadAuctionMail();ns.ReadAuctionMail()
local f,n=ns.SalesStore()[765],ns.SalesStore('neutral')[765]
assert(f.sold==20 and f.expired==20 and n.sold==20 and n.expired==20,'one count per mail and house')
assert(ns.HouseSales(765,'neutral').mine==0.5 and ns.Strikes(765)<=1,'neutral expirations never send an item to the vendor')
-- a neutral mail an older version already counted is not counted again
ns.db.sales,ns.db.invoiceReceipts={},{}
mails={{from='Blackwater Auction House',subject='Expired: Silverleaf',days=22}}
ns.db.invoiceReceipts[table.concat({ns.charKey,'expired',765,20,0,'Expired: Silverleaf',0},'|')]={{expires=clock+22*86400,count=1}}
ns.ReadAuctionMail();assert(not ns.SalesStore('neutral')[765])
mails[2]={from='Blackwater Auction House',subject='Expired: Silverleaf',days=25};ns.ReadAuctionMail()
assert(ns.SalesStore('neutral')[765].expired==20)
mails={}

-- sharing: each house offered, asked and stored apart; old versions' messages still work
local sent={};ns.CommQueue=function(p,m,ch,to) sent[#sent+1]={m=m,ch=ch,to=to} return true end
local function got(pat) for _,s in ipairs(sent) do if s.m:find(pat) then return s end end end
local function msg(m,from) ns._ShareEvent('CHAT_MSG_ADDON','CowCraftAH',m,'WHISPER',from) end
IsInGuild=function() return true end;clock=clock+1000;ns._OfferAll()
assert(got('^O:Forever~16001:Alliance:') and got('^O:Forever~16001:Neutral:'))
sent={};msg('R:Forever~16001:Neutral:0','Peer One');msg('R:Forever~16001:Alliance:0','Peer One')
local nd,fd=got('^N:'),got('^D:');assert(got('^T:1$') and nd and got('^F$') and got('^S:1$') and fd and got('^E$'))
assert(nd.m~=fd.m)
-- receive someone else's neutral scan on an account that never saw that house
ns.db.ah[ns.PriceScope('neutral')]=nil;ns.ClearPrices();sent={}
msg('D:l9,8c,k,0;','Peer Two');msg('N:l9,8c,k,0;','Peer Two');assert(not ns.HousePrice(765,'neutral'),'unasked data is ignored')
msg('O:Forever~16001:Neutral:10:1','Peer Two');assert(got('^R:Forever~16001:Neutral:0$'))
msg('D:l9,5,k,0;','Peer Two');msg('T:1','Peer Two');msg(nd.m,'Peer Two');msg('F','Peer Two')
local v,from,age,who=ns.HousePrice(765,'neutral');assert(v==300 and from=='shared' and who=='Peer Two')
assert(ns.HousePrice(765)==100 and not next(ns.SharedStore()),'neutral prices never reach the faction market')
clock=clock+4*86400;assert(ns.HousePrice(765,'neutral')==300,'kept for a week')
clock=clock+4*86400;assert(not ns.HousePrice(765,'neutral'))
clock=clock-8*86400
msg('O:Forever~16001:Horde:10:1','Peer Three');assert(not got('^R:Forever~16001:Horde'),'other faction refused')

-- Auctionator mixes both houses: after it scans the neutral one its prices from that day aren't used
Auctionator={API={v1={GetAuctionPriceByItemID=function() return 777 end,GetAuctionAgeByItemID=function() return 0 end}}}
clock=clock+3600
ns._AtrEvent('x');assert(ns.AuctionatorPrice(765)==777)
ns.db.atrNeutral={['Forever~16001']=clock};assert(ns.AuctionatorPrice(765)==nil)
ns.db.atrScan={['Forever~16001']=clock+5};clock=clock+10;assert(ns.AuctionatorPrice(765)==777)
Auctionator=nil;ns.db.atrNeutral,ns.db.atrScan=nil,nil;ns.ClearPrices()

-- tooltip: both houses, also for things you neither own nor need
local lines={};local tt={AddLine=function(_,t) lines[#lines+1]=t end}
ns.db.settings.tooltip=true
ns._Tooltip(tt,765);local all=table.concat(lines,'\n')
assert(all:find('Alliance AH') and all:find('Cross%-faction AH') and all:find("Peer Two's scan") and all:find('may pay more'),all)
lines={};ns.AHStore('neutral')[4999]={m=500,q=3,t=clock,observedAt=clock};ns.ClearPrices();ns._Tooltip(tt,4999);all=table.concat(lines,'\n')
assert(all:find('Alliance AH  |cffa0a0a0no price yet') and all:find('Cross%-faction AH'),all)
lines={};ns._Tooltip(tt,4998);assert(#lines==0,'no prices, no lines')
assert(ns.NeutralFinds()[1].id==765)
ns.Toggle('sell')
print('two auction houses passed')
''')
