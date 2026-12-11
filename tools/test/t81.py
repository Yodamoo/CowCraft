"""Actual Post and Mail panels show failure, disable actions, and recover to empty."""
import runpy
import sys
from pathlib import Path
sys.argv = ['test']
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
local warnings = 0
ns.say = function() warnings = warnings + 1 end
ns.PostList = function() error('Post.lua:99: PRIVATE', 0) end
local callback = ns.OnAHPanelBuilt[#ns.OnAHPanelBuilt]
callback(CreateFrame('Frame'))
assert(ns._PostUI.info._text:find('failed', 1, true))
assert(ns._PostUI.start._enabled == false)
ns.UpdatePost()
assert(warnings == 1)
ns.PostList = function() return {} end
ns.VendorSellList = function() return {} end
ns.UpdatePost()
assert(ns._PostUI.info._text:find('Nothing to post', 1, true))
assert(ns._PostUI.start._enabled == true)
ns.VendorSellList = function() error('Craft.lua:12: PRIVATE', 0) end
ns.UpdatePost()
assert(ns._PostUI.info._text:find('Vendor list failed', 1, true))
assert(ns._PostUI.start._enabled == false)
-- A successful full-route calculation must not silence a current-step failure each refresh.
ns.AHBuyList = function(all) if all then return {} end error('Buy.lua:10: PRIVATE', 0) end
ns.OnAHPanelBuilt[1](CreateFrame('Frame'))
assert(ns._BuyUI.info._text:find('Buy list failed', 1, true))
local before = warnings
ns.UpdateBuy() ns.UpdateBuy()
assert(warnings == before)
ns.AHBuyList = function() return {} end
ns.UpdateBuy()
assert(ns._BuyUI.info._text:find('You have the mats', 1, true))
-- Build the real mailbox panel via its event handler.
ns.PlanMail = function() error('Mail.lua:13: PRIVATE', 0) end
MailFrame = CreateFrame('Frame') MailFrame:Show()
ns.MakeDockable = function() return CreateFrame('Frame') end
ns.MakeScalable = function() end
ns.AttachTo = function() end ns.DockPanel = function() end
local events = {} for _, f in ipairs(FRAMES) do if f._OnEvent then events[#events+1]=f end end
for _, f in ipairs(events) do f._OnEvent(f, 'MAIL_SHOW') end
ns.UpdateMailPanel()
assert(CowCraftMailPanel.info._text:find('Mail plan failed', 1, true))
assert(CowCraftMailPanel.send._enabled == false)
ns.PlanMail = function() return {} end
ns.UpdateMailPanel()
assert(CowCraftMailPanel.status._text:find('Nothing ready to send', 1, true))
assert(CowCraftMailPanel.send._enabled == true)
''')
print('Post/Mail UI failure, action-disable and empty recovery assertions passed')
