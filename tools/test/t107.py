"""Mats of a profession's big gold crafts are never sold, posted or given away, on any character."""
import sys, runpy
from pathlib import Path
sys.argv = ['t107']; sys.dont_write_bytecode = True
lua = runpy.run_path(str(Path(__file__).with_name('harness.py')))['lua']
lua.execute(r'''
local ns = NS
GetBuildInfo = function() return '','','',16001 end
ns.IsBankOpen = function() return true end
local SALT, RSALT, THORIUM, CRYSTAL, BAR, ORE, FEL, MOON, SHAKER = 8150, 15409, 12359, 12363, 12360, 10620, 14256, 14342, 15846
local EARTH, STONE, SHARP = 7067, 12365, 18262
region = nil
local price = { [SALT]=1, [RSALT]=108000, [THORIUM]=1700, [CRYSTAL]=96000, [BAR]=240000, [ORE]=1500, [FEL]=7000, [MOON]=370000 }
for id, n in pairs({ [SALT]='Deeprock Salt', [RSALT]='Refined Deeprock Salt', [THORIUM]='Thorium Bar', [CRYSTAL]='Arcane Crystal', [BAR]='Arcanite Bar',
 [ORE]='Thorium Ore', [FEL]='Felcloth', [MOON]='Mooncloth', [EARTH]='Elemental Earth', [STONE]='Dense Stone', [SHARP]='Elemental Sharpening Stone' }) do ITEMS[id] = { n, 1, 250 } end
TSM_API.GetCustomPriceValue = function(s, i) local id = tonumber(i:match('%d+'))
 if s:find('RegionSaleRate') then return region and region[1]*1000 elseif s:find('RegionSoldPerDay') then return region and region[2]*1000 end
 if s:find('Region') or s:find('Sale') or s:find('Num') then return nil end return price[tonumber(i:match('%d+'))] end
ns.EASIEST_GUIDES = {} for p in pairs(ns.CRAFT_GUIDES) do ns.CRAFT_GUIDES[p] = nil end
ns.db.settings.hold = {} ns.db.friends = {} ns.db.account.bank = {} ns.db.settings.mailTo = {}
local function has(list, id) for _, m in ipairs(list) do if m.id == id then return m end end end
local function fresh() ns.ClearPrices() ns.cache = nil end
-- `items` in the bags of a character with `profs`; the same stacks in its bank when inBank
local function setup(profs, items, inBank, recipes)
 ns.db.chars = { [ns.charKey] = ns.me } ns.me.level = 60
 ns.me.profs, ns.me.recipes = {}, recipes or {}
 for p, sk in pairs(profs) do ns.me.profs[p] = { skill = sk, max = 300 } end
 local row, count = { false }, {}
 for _, id in ipairs(items) do row[#row+1] = { id, 20 } count[id] = 20 end
 BAGS = { [0] = inBank and { false, false, false } or row, [6] = inBank and row or { false } }
 ns.me.bank = inBank and count or {} ns.ScanBags(true) fresh()
end
local function kind(id) for _, s in ipairs(ns.Analyze().surplus) do if s.id == id then return s.kind end end end
local function sold(id) return has(ns.VendorSellList(), id) or has(ns.PostList(), id) or ns.SellPlan()[id] end

-- Bertha: Deeprock Salt at the vendor. No recipe window shows the Salt Shaker, so nothing knew its use.
setup({ Leatherworking = 300 }, { SALT, RSALT })
ns.db.settings.goldMats = false fresh() assert(has(ns.VendorSellList(), SALT), 'fixture: salt was never for sale')
ns.db.settings.goldMats = nil fresh()
assert(kind(SALT) == 'goldmat' and not sold(SALT), 'salt is sold')
assert(ns.GoldMatWhy(SALT):find('Refined Deeprock Salt', 1, true) and ns.GoldMatWhy(SALT):find('Leatherworking', 1, true))
assert(has(ns.PostList(), RSALT), 'the product itself must stay for sale')
assert(ns.SpareForFriends(SALT) == 0 and not ns.SellingMailable({ id=SALT, count=20, bag=0, slot=2 }))
local why for _, r in ipairs(ns.BagReasons()) do if r.id == SALT then why = r.why end end assert(why, 'no bag reason')
assert(has(ns.PlanDeposit(), SALT), 'without a shaker the salt goes to the bank')
ns.me.bags[SHAKER] = 1 assert(ns.GoldNeed(ns.Analyze())[SALT] == 5, 'no salt kept with the shaker')
-- one item released, then everything back
SlashCmdList.COWCRAFT('goldmats 8150') fresh() assert(has(ns.VendorSellList(), SALT), 'release ignored')
SlashCmdList.COWCRAFT('goldmats 8150') fresh() assert(not sold(SALT))
SlashCmdList.COWCRAFT('goldmats off') fresh() assert(sold(SALT)) SlashCmdList.COWCRAFT('goldmats on') fresh() assert(not sold(SALT))
-- nobody with the profession: sold as before
setup({ Alchemy = 300 }, { SALT }) assert(not ns.GoldMat(SALT))

-- the alchemist, whatever the skill or prices; Arcanite itself sells
for _, skill in ipairs({ 200, 300 }) do
 setup({ Alchemy = skill }, { THORIUM, CRYSTAL, BAR })
 assert(not sold(THORIUM) and not sold(CRYSTAL), 'arcanite mats sold at ' .. skill)
 assert(sold(BAR), 'arcanite bars stuck at ' .. skill)
end
price[BAR] = 50000 fresh() assert(not sold(CRYSTAL), 'a bad price day sells the crystals') price[BAR] = 240000
-- the bank: Clear out leaves them there with a reason, Withdraw never takes them out to sell
setup({ Alchemy = 300 }, { THORIUM, CRYSTAL }, true)
assert(not has(ns.PlanClearOut(), CRYSTAL) and ns.clearStays[CRYSTAL]:find('Arcanite Bar', 1, true), tostring(ns.clearStays[CRYSTAL]))
assert(not has(ns.PlanWithdraw('all'), CRYSTAL))
ns.me.bankTouched = { [CRYSTAL] = 1 } assert(not ns.IsStale(CRYSTAL), 'old stock counts as stale')
-- felcloth for the tailor
setup({ Tailoring = 260 }, { FEL, MOON }) assert(not sold(FEL) and sold(MOON))

-- another character holds them: Mail mats sends all of them to the alchemist, a miner keeps the ore
local SMELT = 16153
setup({ Mining = 300 }, { THORIUM, CRYSTAL, ORE }, false, { Mining = { at=300, when=time(), list={ [SMELT]={ name='Smelt Thorium', out=THORIUM, made=1, diff=3, mats={{ORE,1}} } } } })
ns.db.chars['Airlia Luna-Forever'] = { name='Airlia Luna', class='DRUID', level=60, faction='Alliance', profs={ Alchemy={skill=290,max=300} }, bags={}, bank={}, recipes={} }
fresh()
local got = {}
for _, m in ipairs(ns.PlanMail()) do for _, it in ipairs(m.items) do got[it.id] = (got[it.id] or 0) + it.count assert(m.key == 'Airlia Luna-Forever') end end
assert(got[CRYSTAL] == 20 and got[THORIUM] == 20 and not got[ORE], 'arcanite mats not mailed to the alchemist')
assert(not sold(CRYSTAL) and not sold(THORIUM) and not sold(ORE))
-- unticked in the preview: they stay, still not for sale
local skipped = ns.MailSkipped ns.MailSkipped = function() return true end fresh()
assert(#ns.PlanMail() == 0 and ns.mailKept[CRYSTAL].why:find('Arcanite Bar', 1, true) and not sold(CRYSTAL)) ns.MailSkipped = skipped
-- a typed name for Alchemy still wins
ns.db.settings.mailTo = { Alchemy = 'Pinky' } fresh() ns.PlanMail() ns.db.settings.mailTo = {}

-- learned recipes of every other profession: real profit counts, small change, losses and unlearned ones don't
price[EARTH], price[STONE], price[SHARP] = 16000, 800, 60000
local function smith(unlearned) return { Blacksmithing = { at=300, when=time(), list={ [22757]={ name='Elemental Sharpening Stone', out=SHARP, made=1, diff=3, unlearned=unlearned, mats={{EARTH,2},{STONE,3}} } } } } end
setup({ Blacksmithing = 300 }, { EARTH, STONE }, false, smith()) assert(ns.GoldMat(EARTH) and not sold(EARTH) and not sold(STONE))
price[SHARP] = nil fresh() assert(ns.GoldMat(EARTH), 'steady seller forgotten without a price')
price[SHARP] = 20000 fresh() assert(not ns.GoldMat(EARTH), 'a losing craft keeps mats') price[SHARP] = 60000
setup({ Blacksmithing = 300 }, { EARTH }, false, smith(true)) assert(not ns.GoldMat(EARTH), 'unlearned recipe keeps mats')
local function generic(out, value) price[out] = value setup({ Engineering = 300 }, { EARTH }, false, { Engineering = { at=300, when=time(), list={ [999]={ name='X', out=out, made=1, diff=3, mats={{EARTH,2}} } } } }) return ns.GoldMat(EARTH) end
assert(not generic(16000, 60000), 'kept without proof of sales')
region = { 0.4, 3 } assert(not generic(16000, 60000), 'a rare sale keeps mats')
region = { 0.4, 30 } assert(generic(16000, 60000) and not generic(16000, 36000) and not generic(16000, 9000000), 'profit rule wrong') region = nil

-- vendor reagents are never affected, and what shows them draws
for id in pairs(ns.Analyze().goldMats) do assert(not ns.VENDOR_REAGENTS[id]) end
for _, g in ipairs(ns.SIGNATURE_CRAFTS) do assert(#g[3] > 0) end
for rid in pairs(ns.STEADY_CRAFTS) do assert(ns.ALL_RECIPES[rid], 'unknown recipe ' .. rid) end
setup({ Leatherworking = 300 }, { SALT }) OUT = {} ns.Toggle('sell')
local t = table.concat(OUT, '\n') assert(t:find('Kept for big gold crafts', 1, true) and not t:find('CowCraft error', 1, true), t:match('CowCraft error[^\n]*'))
local lines = {} local tt = { AddLine=function(_, s) lines[#lines+1] = s end } ns._Tooltip(tt, SALT)
assert(table.concat(lines, '\n'):find('Kept for Refined Deeprock Salt', 1, true), 'tooltip silent')
print('t107 ok')
''')
