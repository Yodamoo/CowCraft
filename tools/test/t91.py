"""Actual buy/merchant callbacks reject changed quotes; Settings recovery uses real keys."""
import sys,runpy
from pathlib import Path
sys.argv=['t91'];sys.dont_write_bytecode=True
lua=runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns=NS;GetBuildInfo=function() return '', '', '',16001 end
ns.db.chars={[ns.charKey]=ns.me};ns.me.profs={Alchemy={skill=152,max=225}};ns.me.recipes={};ns.me.bank={};ns.db.account.bank={};ns.db.settings.mailTo={};ns.db.friends={};ns.me.routes={Alchemy='tested'};ns.EASIEST_GUIDES={}
local function guide() return {steps={{from=152,to=160,name='Test potion',crafts=10,mats={{765,2},{3371,1}}}}} end
ns.CRAFT_GUIDES.Alchemy=guide();BAGS={[0]={}};ns.ScanBags(true)
local dialog;ns.Dialog=function(d) dialog=d end
local requested,paid,canceled=0,0,0
C_Item.GetItemCount=function(id) local n=0;for _,b in pairs(BAGS) do for _,x in pairs(b) do if x and x[1]==id then n=n+x[2] end end end;return n end
C_AuctionHouse={MakeItemKey=function(id) return {itemID=id} end,SendSearchQuery=function() end,
 GetNumCommoditySearchResults=function() return 1 end,GetCommoditySearchResultInfo=function() return {quantity=100,unitPrice=20} end,
 StartCommoditiesPurchase=function(id,n) requested=n end,ConfirmCommoditiesPurchase=function() paid=paid+1 end,CancelCommoditiesPurchase=function() canceled=canceled+1 end}
ns.EnsureAHPanel();ns.StartBuying(false,'Alchemy');assert(dialog and dialog.onAccept);dialog.onAccept()
ns._BuyEvent('COMMODITY_SEARCH_RESULTS_UPDATED',765);ns._BuyUI.go._OnClick();assert(requested==20)
ns._BuyEvent('COMMODITY_PRICE_UPDATED',20,400)
BAGS[0]={{765,20}};ns._BuyUI.go._OnClick();assert(paid==0 and canceled==1,'gained stock after quote must cancel confirmation')
ns.StopBuying()
-- Real merchant action: same item index is not proof of unchanged price/unit/demand.
local price,pack,item=100,1,3371;local bought=0
GetMerchantNumItems=function() return 1 end;GetMerchantItemID=function() return item end
GetMerchantItemInfo=function() return 'Empty Vial',nil,price,pack,-1,true,nil,false end
GetMerchantItemMaxStack=function() return 20 end;GetMoney=function() return 1000000 end
BuyMerchantItem=function() bought=bought+1 end
for _,f in ipairs(FRAMES) do if rawget(f,'_events') and f._events.MERCHANT_SHOW and f._OnEvent then f._OnEvent(f,'MERCHANT_SHOW') end end
local function prepare() ns.cache=nil;price=100;pack=1;item=3371;ns.CRAFT_GUIDES.Alchemy=guide();ns.BuyReagents('Alchemy');assert(dialog and dialog.onAccept) end
prepare();price=101;dialog.onAccept();assert(bought==0,'changed vendor price')
prepare();pack=2;dialog.onAccept();assert(bought==0,'changed vendor purchase unit')
prepare();item=999;dialog.onAccept();assert(bought==0,'changed vendor slot identity')
prepare();ns.CRAFT_GUIDES.Alchemy={steps={}};ns.cache=nil;dialog.onAccept();assert(bought==0,'changed reagent demand')
-- Context and Settings mutate only an explicitly selected control.
ns.CRAFT_GUIDES.Alchemy=guide();ns.db.settings.frame={point='TOP',x=999,y=999};ns.db.settings.craftPanelPos={'TOP',1};ns.db.settings.mailPanelPos={'TOP',1};ns.db.settings.mailRecipientsPos={'TOP',1};ns.db.settings.scale={mail=2,recipients=2};ns.db.settings.hold={[765]=0}
CowCraftMailRecipients=CreateFrame('Frame');local centered=false;CowCraftMailRecipients.SetPoint=function(_,point) if point=='CENTER' then centered=true end end
local settings=ns.db.settings;ns.ShowSettings();assert(settings.hold[765]==0)
local reset,friendToggle,holds
for _,r in ipairs(dialog.rows) do if r.cells[1]=='Position / scale recovery' then reset=r elseif r.cells[1]=='Friends receive eligible materials' then friendToggle=r elseif r.cells[1]=='Held items' then holds=r end end
assert(reset and friendToggle and holds);friendToggle.action.fn();assert(settings.mailFriends==false)
ns.ShowSettings();for _,r in ipairs(dialog.rows) do if r.cells[1]=='Position / scale recovery' then r.action.fn();break end end
assert(not settings.frame and not settings.craftPanelPos and not settings.mailPanelPos and not settings.mailRecipientsPos and next(settings.scale)==nil and settings.hold[765]==0 and centered,'layout recovery preserves stock/holds and clears effective persisted keys')
ns.ShowSettings();for _,r in ipairs(dialog.rows) do if r.cells[1]=='Held items' then r.action.fn();break end end
assert(dialog.rows[1].action);dialog.rows[1].action.fn();assert(settings.hold[765]==nil,'individual hold recovery')
''')
print('live action callbacks: stale buy quote, merchant identity/price/unit/demand and effective settings recovery passed')
