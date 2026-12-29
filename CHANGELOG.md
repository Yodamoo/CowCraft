# Changelog

## 1.0.91

- Fix: lag while collecting mail at the mailbox. For every inbox update CowCraft did far too much work:
  - To record your auction sales it matches the item name in each mail to an item. For a name it couldn't match it searched its whole price list (thousands of items), for each such mail, on every update. Now all names are looked up once per visit or so and remembered.
  - After each read it forgot all prices, so every following plan priced everything again. Now it only does that when there is a new sale.
  - Once you had opened the auction house, its closed "Buy missing mats" panel kept working out two shopping lists on every update. A closed panel does nothing now; it refreshes when you open the auction house.
  - The mail panel planned all your mail again after each item you took. It now waits until your bags are quiet for a moment, or 10 seconds at most. Mail mats and Details still plan from your bags as they are at the click.
- An auction sale whose item name the game was still loading is now counted as soon as the name arrives.
- `/cc perf` also lists the time spent on auction mail and the mail panel.

Cross-checked: sales and expired counts (both auction houses), purchases waiting in the mailbox, the buy list when the auction house opens, bank profession picks, Mail mats, sending and Details. Checked: mocked Lua 5.1 regressions including new t109, mutation, package and version checks, and timing with real saved data outside the game. Not in-game testing. /reload is enough from 1.0.90 down to 1.0.87: no files added, TOC load list unchanged.

## 1.0.90

- New rule for materials that vendors sell (drinks, thread, spices, coal, vials...). They used to be kept forever as soon as any recipe of a profession used them, learned or not: 13 Sweet Nectar stayed in the bank of a character with Cooking 17, for two recipes that need Cooking 180. Now one stays only if:
  - one of your characters has learned a recipe with it,
  - a leveling guide still asks for it, or
  - it's the drink you use at your level (or a lure, for a character who fishes).
- Everything else goes to the vendor: Clear out takes it from the bank and the vendor's "sell spare" button sells it.
- Fix: past two spare stacks of a vendor material, the extra was meant to be sold but never was. Now it is. What you're about to craft with is not counted as extra.
- What another character of yours needs still stays, and still isn't mailed. The bank's reasons now say who uses it and for what.
- If CowCraft never saw a profession's window, it counts every recipe within that character's skill as possibly learned. Open the window once to clear that up.

Cross-checked: Clear out, Withdraw, Deposit, the vendor button, AH post list, Mail mats, 30-day stale stock, holds, Make gold batches and the Sell tab agree. Checked: mocked Lua 5.1 regressions including new t108, mutation, package and version checks, and the two Sweet Nectar recipes on Wowhead Forever. Not in-game testing. /reload is enough from 1.0.89, 1.0.88 or 1.0.87: no files added, TOC load list unchanged.

## 1.0.89

- New rule: mats of your professions' **big gold crafts are never sold**. The vendor's "sell spare" button offered a leatherworker's Deeprock Salt, because refining it is done with a Salt Shaker and never shows up in the profession window. Now it stays, and so does everything like it:
  - The crafts with a cooldown of days, always, whatever your skill or today's prices: Arcanite (Thorium Bar, Arcane Crystal), Legionite (Heavy Thorium Bar, Fel Crystal), Refined Deeprock Salt (Deeprock Salt) and Mooncloth (Felcloth). A miner of yours keeps the Thorium Ore for it too.
  - In every profession, any recipe you know that earns 50 silver or more per craft and really sells (about 10 a day in the region, or proof from your own scans or sales), at a price that isn't doubtful. A list of steady sellers (essence transmutes, two flasks, Elemental Sharpening Stone, Field Repair Bot, Swiftstrike Shot, two armor kits, Cenarion Herb Bag, Twice-Spiced Raptor Slice) counts even without price data.
- What the craft makes (Arcanite Bars, Mooncloth...) still sells as usual.
- If a character without the profession has these mats, Mail mats sends all of them to your character who does.
- The item tooltip, the bank's reasons and a new part of the Sell tab, "Kept for big gold crafts", say what each one is kept for.
- `/cc goldmats [item]` lets one item be sold after all, `/cc goldmats off` turns the rule off.
- With a Salt Shaker in your bags, the bank buttons keep or take out some Deeprock Salt.

Cross-checked: vendor button, AH post list, selling character, 30-day stale stock, bank Deposit, Withdraw and Clear out, friends' leveling needs and "Who has it?" all leave these mats alone. Mats a friend asks for by name for a recipe can still go to them, as before, and names you typed under Recipients still win. Vendor-bought reagents are unchanged. Checked: mocked Lua 5.1 regressions including new t107, mutation, package and version checks, and the crafts against Wowhead Forever and auction prices of 29 December. Not in-game testing. /reload is enough from 1.0.88 or 1.0.87: no files added, TOC load list unchanged.

## 1.0.88

- Fix: greens are now mailed to your enchanter. Until now CowCraft only accepted gear it found in a list of 1,140 items from the game's data files. Most green drops, everything "of the Bear" and the like, aren't in those files, so they were kept back as "unverified". CowCraft now goes by the item itself: any tradable green, blue or epic weapon or armor that can be disenchanted.
- They go to your own enchanter first, preferring one who is still leveling. **Check the value first**: the mail preview always opens and shows the auction price CowCraft knows (or that it knows none) and the vendor price. Skip copy keeps a piece.
- No enchanter of your own? Greens go to a friend who shares with CowCraft and has Enchanting, still-leveling friends first. The preview says that this gives the item away. Blues and epics are never sent to a friend this way. "Friends too" turns it off.
- Shorter, clearer reasons for gear in the preview, tooltips and Sell tab.

Cross-checked: bank Deposit all, Withdraw and Clear out hand the same gear over for mailing; the AH post list, the vendor button, the selling character and the Sell tab leave it alone. Soulbound, held, skipped and undisenchantable items, shirts, tabards and fishing poles stay with you. Checked: mocked Lua 5.1 regressions including new t106, mutation, package and version checks. Not in-game testing. /reload is enough from 1.0.87: no files added, TOC load list unchanged.

## 1.0.87

- New: an end-game guide for maxed professions. At 300 the Guide tab stops being a leveling guide and shows what the profession is good for now:
  - **Make gold with what you know**: your learned recipes that sell for more than their mats.
  - **Recipes to get: they make gold**: recipes you don't have that earn at least 50 silver per craft and really sell, with the profit, what the mats cost, where to get the recipe (trainer, vendor, reputation, quest or drop, with map pins where known) and how many crafts earn back its price. Best first.
  - **Recipes to get: wanted for raids and dungeons**: crafts that Wowhead's Forever class guides name for gear, enchants or consumables, with which classes want them. Most-named first.
  - Folded below: recipes that might pay but aren't proven, raid recipes you already have, other high-level recipes, and ones nobody lists a source for yet.
  - Maxed gatherers see what sells best per item; click a row for places and map pins.
- The tab is now called "Guide". The Shop and Route buttons hide for a maxed profession.
- Recipe tooltips and guides say when a vendor needs reputation (Guardians of Hyjal, Thorium Brotherhood, Zandalar, Argent Dawn, Cenarion Circle, Timbermaw) or often takes Merchant's Favor.
- An AH scan also prices up to 40 suggested recipes per maxed profession, so it takes a little longer on those characters.
- Crafts like Mooncloth are no longer called a doubtful price only because their mats are cheap, when TSM's region data shows they sell well (half or more sell, 5+ a day). Without TSM nothing changes.

Cross-checked: the new guide is advice only. It doesn't hold, move, mail, buy or post anything. The Mooncloth change is shared: Make gold, bank Withdraw/Deposit, mail and the Sell tab can now plan more than two of such a craft, and keep mats for such a recipe if you still need to get it. Checked: mocked Lua 5.1 regressions including new t105 for all professions and both factions, mutation, package and version checks, and the ranking against real auction prices of 28 December. Not in-game testing. /reload is enough from 1.0.86: no files added, TOC load list unchanged.

## 1.0.86

- Fix banks filling up with mats that never come out. CowCraft kept every material that would be worth more in *any* recipe you hadn't learned, forever: even recipes a maxed cook skipped 175 points ago, and even when the "worth" was a silly asking price. Now it only keeps mats for unlearned recipes that still give you skill-ups and are at most 50 points ahead. If a recipe is grey for you, its mats are crafted into something you do know, mailed, or sold.
- Exception: recipes that make real money. If an unlearned recipe earns at least 50 silver per craft over selling the mats, the product really sells, and CowCraft knows where to get the recipe, the mats stay and the Sell tab puts "Get this recipe" at the top with where to find it.
- For other skipped recipes the Sell tab tooltip still says what a mat would be worth. Nothing waits for them.
- Clear out now lists what stays in the bank and why (which recipe, leveling, to craft, hold list, tool...), instead of saying nothing for held mats. It also counts what it doesn't handle: gear, quest items, food and bags.
- New `/cc holdfor soon|all|none`: `soon` is the new default, `all` is how it worked before, `none` never keeps mats for unlearned recipes. `/cc hold [item]` still keeps anything you name.

Cross-checked: bank Deposit, Withdraw and Clear out, Mail mats, AH post, the vendor "sell spare" button, Make gold and the Sell tab all read this one decision. Mats for leveling, skill-ups and crafts, your hold list, tools and drinks are protected as before. Prices are your faction's auction house, as in 1.0.85. Checked: mocked Lua 5.1 regressions including new t104, mutation, package and version checks. Not in-game testing. /reload is enough from 1.0.85: no files added, TOC load list unchanged.

## 1.0.85

- Item tooltips now show two auction prices: your faction's auction house and the cross-faction one (Booty Bay, Gadgetzan, Everlook), each with whose scan it is and how old. This works for every item with a known price, not only things you own or need. When the cross-faction house would leave you clearly more after its costs, the tooltip says so.
- Scans are saved per auction house. The CowCraft panel at the auction house shows which one you have open. The game does not say so itself, so CowCraft goes by the auctioneer, then the deposit. For an auctioneer it doesn't know (like Quickcoin in the trading camps) it may guess and shows a "?": click the name, or use `/cc house faction` / `/cc house neutral`, and it remembers.
- Price sharing covers both houses separately, so one person can scan each. Cross-faction prices are kept for a week (faction prices 2 days, as before) and go to either faction. Everyone needs 1.0.85 to swap cross-faction prices.
- Sales are tracked per auction house from your mail: a sale's invoice shows the 15% or 5% cut. Tooltips show how many you sold and how many expired on each, and how fast listings disappear between scans. New Sell tab section "May pay more on the cross-faction AH".
- Posting at a cross-faction auctioneer uses its 15% cut and five times higher deposit for the floor price and the "you'd get" line.
- Fix: scanning at a goblin auctioneer used to overwrite your faction's prices. If you did that before, rescan your faction's auction house once.
- Fix: the estimated deposit, used until the real one is known, was half of what Forever charges.

Cross-checked: Sell advice, Make gold, Mail mats, bank Deposit/Withdraw/Clear out, the buy list and vendor buttons still go by your faction's auction house only, and an auction that expired on the cross-faction house doesn't count towards "vendor it". Auctionator keeps both houses in one price list, so after it scans a cross-faction house its prices from that day are not used until it scans your faction's again. TSM can't be separated either. Checked: mocked Lua 5.1 regressions including new t103, mutation, package and version checks. Not in-game testing. /reload is enough from 1.0.84: no files added, TOC load list unchanged.

## 1.0.84

- Fix greyed-out "Make gold" buttons saying "Not enough mats in your bags" when the mats were right there. Vials, thread and other vendor reagents were counted as saved for your characters' leveling, so with 59 Empty Vials wanted across your characters and 54 in your bags, none were free and Elixir of Minor Agility could not be crafted from the panel. Vendor reagents no longer limit a craft (you can always buy more), unless you put them on hold.
- Fix the "Make gold" 1 and All buttons: the check made when you click failed with an error, so no craft started.
- Rows that are ready no longer say "needs from a vendor" with no item named, and mats waiting in your bank show up as "in bank" again.
- When a button really is greyed out because the mats are needed elsewhere, its tooltip now names the material and who it is for, instead of "Not enough mats".

Cross-checked: herbs, ore, cloth and other real materials that your characters need for leveling, holds and mail are still protected. Bank Deposit/Withdraw, Mail mats, AH post/buy, the vendor "sell spare" button, sharing and craft-to-sell advice follow the same rules as before: needed vials are still never sold or mailed, and the vendor button buys the same amounts. Checked: mocked Lua 5.1 regressions including new t102, mutation, package and version checks. Not in-game testing. /reload is enough from 1.0.83: no files added, TOC load list unchanged.

## 1.0.83

- Fix wrong trainers in the leveling guide. In Forever a trainer's title is one rank above what they teach: a Journeyman Tailor teaches Apprentice, an Expert Tailor teaches Journeyman, an Artisan Tailor teaches Expert and a Master teaches Artisan. CowCraft used community data that gave some trainers ranks they don't teach, so it sent a 75 Tailor to Lawrence Schneider (Apprentice only) and Georgio Bolero (Expert only) instead of Sellandus.
- All 302 recorded trainers in all 12 professions were checked. Ranks come from a reviewed table, and recipes only name trainers who teach the rank the recipe belongs to. Trainers whose rank could not be confirmed are no longer suggested for ranks. Trainers behind a quest chain (Jarael, Melanori) come last and say so.
- Expert and Artisan Cooking, First Aid and Fishing now name the book or quest, who has it for your faction, and a map pin.
- Expert Fishing needs character level 20 and Artisan level 35 (it said 10 and 25). Deneb Walker is in Stromgarde Keep, not Refuge Pointe.
- Clearer text: who teaches it and which rank, instead of "recorded Forever rank trainer (check level, rank...)".

Cross-checked: Guide tab, "Recipes to get", recipe tooltips and hold tips share this one trainer lookup. Bank, Mail mats, AH, vendor, shopping and sharing do not use trainer names; their skill requirements are unchanged. Checked against Wowhead Forever (overview guides and trainer lists), wow-professions Forever and QuestieDB Forever: names, factions and positions already matched. New t101 checks every rank and recipe for both factions. Not in-game testing. /reload is enough from 1.0.82: no files added, TOC load list unchanged.

## 1.0.82

- Fix the game freezing about once a second while a profession window is open, crafting or not. Every "recipe list updated" message from the game made CowCraft read every recipe of the profession again (hundreds for Tailoring), work out all its advice again and redraw, even when nothing had changed.
- What a recipe takes and makes is now read once per session, a few milliseconds per frame. Scans that find nothing new change nothing on screen and get rarer (2 up to 30 seconds). A skill-up, a new recipe or another profession is still picked up right away.
- While you craft a stack, the crafting panel only recounts what its rows can still make. Order, prices and advice update when you stop, or every 10 seconds during a long run. Reserved "make gold" counts can go down in between, never up.
- The Guide tab redraws about three times faster (measured outside the game).
- New `/cc perf`: how often CowCraft did its heavy work since login and how long the longest one took.

Cross-checked: bank, Mail mats, AH post/buy, vendor buttons and tooltips use the same bag and recipe data and rules as before; bag counts are still saved within about a second. The main window and the bank panel also wait until a craft run ends. `/cc scan` still rereads everything. Checked: 33 mocked Lua 5.1 regressions (new t100 covers an idle open window, a 40-craft run, skill-ups, new recipes and closing the window mid-scan), 14 detected mutations, package and version checks. Not in-game testing. /reload is enough from 1.0.81: no files added, TOC load list unchanged.

## 1.0.81

- Fix first-mail attachment readiness: verify each split/attachment through mail-info/bag events with a bounded retry, instead of immediately treating not-yet-readable item data as a changed attachment. Normalize the documented modern five-return API, with independent item links required for legacy four-return data. Never substitute planned identity/count or force send after timeout.
- Preserve exact final material/gear/selling/recipient guards. Report a concise first-slot expected/actual mismatch or data timeout. Refuse existing manual drafts, changed recipients and money/COD; leave unexpected/unknown attachments and a busy cursor alone. Only exact verified items placed by this run may be returned during safe cleanup.
- Invalidate late preparation callbacks on Stop/closure/combat and keep the player-click send fallback. A submitted mail may still finish after Stop: no further mail starts while its result is unresolved, and a later confirmed receipt is credited once without resuming the queue.

Checked:32 mocked Lua5.1 regressions,13 detected mutations, generator/package/version/TOC and updater gates. Reproduced the old zero-sent failure with delayed modern-API readback; new five-recipient/nine-stack/33-item fixture passes. Not in-game testing. /reload suffices from1.0.80: runtime filenames and ordered TOC unchanged.

## 1.0.80

- Bank profession buttons now toggle selection only. **Withdraw selected** previews one combined withdrawal using each selected profession's own step count. **Select all** selects without moving items; **Clear out** and both Deposit actions remain separate previews. Selection has text markers as well as highlight/color.
- Preserve per-character saved choices and the all-professions default for a character without a saved choice. Deselecting everything stays empty across refresh/reopen and no longer silently buys for all professions or the last opened profession. AH shopping, vendor reagent focus and bank reasons follow the selection; AH For: remains an explicit override. Account-wide own/friend/reserve protections are unchanged.
- Stop selected withdrawal previews/queues when the character, selection, route or step counts change, or the bank closes. Whole-stack bank movement remains deliberate.

Checked:31 mocked Lua5.1 regressions,12 detected mutations, generation/package/version/TOC checks and hosted installer/build gates. Not in-game testing. /reload suffices from1.0.79: runtime filenames and ordered TOC entries unchanged.

## 1.0.79

- Treat confirmed eligible own-account BoE transfers as **hold for review**. No item/DE price, missing quote, age, profitability or auction failures can block the own route. The receiving enchanter chooses manual sale or disenchant later; CowCraft never disenchants gear. The capable logged-in enchanter retains it locally, without mail loops.
- Prefer an own alt whose fresh, skill-matched learned leveling recipes need a known possible material. When outputs are unknown, prefer an active own leveler's holding/review destination over a maxed alt, without claiming a current material match. Otherwise retain the established broad capable-own fallback: no new strict output/current-tier gate. Owned gear is not assumed already destroyed when selecting its own holder. Stale/future/mismatched/unlearned snapshots cannot establish current leveling priority.
- Clarify mailbox and bank explanations, including the distinction between unknown eligibility and missing price. Keep per-copy review/veto, bound/tools/holds/metadata safety, final recipient/attachment checks, disposal protections and the unchanged strict friend trusted-output/current-need gate. Production trusted output mappings remain empty; no guessed yields or friend pricing policy added.

Checked:30 mocked Lua5.1 regressions,11 detected mutations including reverting current-leveling priority, generation/package/version/TOC checks. Not in-game testing. /reload suffices from1.0.78: actual runtime filenames and ordered TOC entries unchanged.

## 1.0.78

- Click guide/Mats materials or use `/cc farm <item ID or item link>` for character-aware farming and other acquisition options. Choose a known own farming character, compare a compact shortlist, inspect full requirements/age/source Details and set native map pins. Native shopping previews also expose sources; integrations remain optional.
- Weigh character combat level separately from gathering skill. The level42/Skinning281 Thick Leather case prefers documented Dustwallow Firemanes over high-level Un'Goro raptors; higher-level farmers can get a different ordering. Missing/old/alt skill scans, unknown requirements/danger, friendly NPCs, elites, access and inherited source leads stay explicit. Level/skill changes refresh advice without changing stock, routes, crafting readiness or mail/sale decisions.
- Research all five ordinary leather/hide tiers, scraps and special skins, plus cloth/node/pool and other material sources. The shared system inventories all544 current catalog reagent IDs;247 have mapped candidates, including inherited unverified leads. The rest retain recorded vendor/processing/disenchant/quest hints or an honest no-source/no-pin message. This is not full-game coverage or a measured universally fastest route. No invented yields/hour or live crowding claims.
- Add reproducible pinned inputs, source/coverage/licensing notes and required generation checks. Exclude instance/battleground/phase-only/unknown-map points, keep actual recorded points separate from route/access promises, and use a labeled approximate nearby-enemy model for nodes/pools. Missing native map APIs fall back to readable coordinates.

Checked:29 mocked Lua5.1 regression scripts; ten injected mutation checks; source/output reproduction, package/version/TOC checks and bounded rendering benchmarks without repeated profession scans. Not live WoW testing. **Full game restart required from1.0.77**: FarmData.lua and Farm.lua are new TOC entries.

## 1.0.77

- Mailbox Details now identifies all recognized profession tools as kept out of Mail mats, including picks and hammers also sold by reagent vendors. It no longer recommends vendoring them from their purchase-source classification. Counts include every copy once, even replacement tools and missing profession snapshots. Existing deliberate AH spare-copy policy and all execution guards are unchanged.
- Preserve the 1.0.76 crate-planning and diagnostic fixes. Farming recommendations remain a separate work in progress.

Checked:28 mocked Lua5.1 regression scripts, nine mutation checks, package and data reproduction. Not in-game testing. /reload suffices from1.0.76: no filenames or ordered TOC entries changed.

## 1.0.76

- Fix "Mail plan unavailable. Mail plan failed." at the mailbox (Mail.lua:655). When a Waylaid Crate was routed to one of your own alts, the crate planner called a helper (`Held`, bags + bank of that alt) that had moved to Disposition.lua during an earlier refactor, so it was an undefined global and the whole mail plan stopped. Mail.lua now has its own copy; crate routing (here / alt / wait / friend / sell, bundle reservations, mats sent along) is unchanged.
- `/cc diagnostics` now shows what kind of error happened (for example "attempt to call global 'Held' (a nil value)") and the CowCraft call chain (file:line only). Only Lua's own error wording rebuilt from code identifiers is shown, never item, character or chat text.

Cross-checked: the same crate decision feeds Bank (Deposit, Deposit all, Withdraw All, Clear out via CratePlan), Post/vendor (SellPlan) and Mail; all go through PlanMail/TryPlan, so they were blocked by the same error whenever a crate went to an alt and work again now. Static scan of every CowCraft file for undefined globals found no other stray ones. 27 mocked Lua 5.1 scripts pass (new t94: crate to an alt holding the bundle, crate to an alt who can make it with mats sent along, diagnostics privacy); fails on 1.0.75. Not in-game testing. /reload is enough from 1.0.75: no files added or renamed, TOC load list unchanged.

## 1.0.75

- Choose recipe teachers from recorded recipe-to-NPC links, not a trainer's highest rank or the guide step's skill. Nightscape Pants/Boots no longer send Alliance characters to Telonis in Darnassus; the current source records Drakk Stonehand, with Horde guidance for Hahrana Ironhide. Valid earlier Telonis recipes remain.
- Apply the same shared logic to all12 supported professions. Rank-up instructions use separately recorded rank spells, faction filtering happens before nearest sorting, and missing relations return an explicit unverified-teacher hint. Additional sources with unrecorded access requirements are labeled; source data never counts as a learned recipe.
- Restore and pin the Forever/Camelot source matrix with NPC IDs, positions, raw input hashes, MIT notice and reproducible generator/import pipeline. It covers all467 current trainer-tagged catalog entries (504 recipe/rank IDs and302 NPCs), not every possible game recipe or live trainer offer. Check level, rank, specialization, quests and trainer filters. Existing quest-unlock hints remain first.

Cross-checked:26 mocked Lua5.1 scripts, including shipped Tested/Easiest Darnassus paths, exact relations across all professions, faction/nearest/rank boundaries, unknown fallbacks, viewed-character rank hints, generator reproduction and no phantom learned readiness. Existing stock/mail/DE/scanning/UI safety regressions retained; nine mutation checks detect injected regressions, including rank-cap inference. Not in-game testing. /reload from1.0.74: runtime filenames and ordered TOC load list unchanged.

## 1.0.74

- Make the mailbox panel compact: ready/empty state, mail/stack/item/recipient totals and a brief friends status. Full recipients, persistent requests and every keep/protection reason remain in Details; routing, preview, per-copy gear vetoes and final exact-send checks are unchanged. Keep the main controls together and important failures visible.
- Stop banking bound gear as profession materials on non-enchanters. Keeping a gear copy safe is no longer a banking instruction; Deposit all checks the actual copy and current character instead of accepting every disenchant-table entry. Verified bound gear can be local disenchant stock only on a capable current enchanter. Holds, exclusions, unknowns and equipment stay protected; otherwise review gear manually at a vendor rather than automatically declaring it unwanted. Unbound own-enchanter routing is preserved.
- Review runtime/action queues, sharing, updater and distribution against Blizzard's published addon rules. No confirmed prohibited layer manipulation, external input automation, unlocker or restriction bypass found. Document the actual player-initiated batching, sharing defaults, source-access limits and absence of Blizzard certification in POLICY-REVIEW.md. Remove an unsupported blanket-rule label from AH help; behavior is unchanged.

Cross-checked: 25 mocked Lua 5.1 regression scripts and eight mutation checks, including summary-to-details/full-name access, preserved preview entry, visible planner failures, bound/unbound copies, current vs alt Enchanting capability and both deposit modes. Mocked tests and source/disk checks are not in-game validation or a ban guarantee. Updating from 1.0.73 needs /reload: filenames and ordered TOC load list are unchanged.

## 1.0.73

- Protect every character's and friend's reserved materials independently of the profession being viewed. AH, vendor, mail, bank advice, safe profit work and conservative optional exports share the surplus budget. Ordinary mail now stops when an exact split is impossible and rechecks the actual attachments, recipient, needs and holds before sending.
- Add a native fast AH snapshot button, progress and cancellation with server cooldown, timeout, scope separation and bounded targeted fallback. TSM and Auctionator are optional; guides, prices, scanning, shopping, posting, crafting and mail work without either. A snapshot is an asking estimate, not a confirmed sale or a guaranteed scan time.
- Preserve the actual observation age when searches find nothing. Compare crafting against the best valid AH/vendor opportunity for consumed materials, use one learned-conversion shopping plan, count distinct identical auction invoices, and recheck changed buying/vendor quotes before acting.
- Show character, profession, route, selected steps and scan ages; explain current/reserve/free-here/in-transit quantities and owners. Make gold uses protected safe quantities while deliberate manual crafting remains available. Add Settings / Recovery, full-name seller selection and explicit exclusion labels. Requests stay persistent until fulfilled/canceled, with age and refresh controls. Easiest remains a fixed craft-count guide; cost and access vary.
- Validate updater packages, exact versions, TOC, hashes and target paths; stage safely, retain an outside-AddOns backup, and roll back failed swaps. Harden release gates and restore a reproducible, explicitly historical data baseline and reviewed import pipeline; no new NPC/recipe facts are invented.

Cross-checked: 24 mocked Lua 5.1 regression scripts, eight injected-failure checks, isolated actual Go installer rollback/path/package tests, runtime packaging and exact legacy data reproduction. Native scanner tests cover both integrations absent, chunking, cooldown, empty/invalid rows, cancellation, timeout, commit failure and faction changes during commit. These checks are not in-game testing. Updating from 1.0.72 requires a **full game restart** because BulkScan.lua and Settings.lua are new TOC entries.

## 1.0.72

- Fix conversion materials leaking from later guide steps into current bank withdrawals. Finished materials and intermediate stock now cover current/selected work before future reserves, with one allocation across characters, professions and recipes. Existing Thick Leather covers the current armor-kit step before Heavy is needed; enough Heavy prevents unnecessary Medium/Light withdrawal.
- Conversion readiness now requires a learned recipe scanned on the actual crafting character, its profession/skill and a usable recipe snapshot. Trainer availability, static chains and another character's skill no longer prove local capability. Capable alts receive their own precursor demand. Unknown or unreadable conversions keep catalog/scanned materials protected as reserve, without ready withdrawals, raw-material donation requests or local make-it-yourself shopping claims.
- Open the relevant profession window and use /cc scan to refresh learned recipes; train a conversion if it is missing. Guide/material/bank explanations show scan/train guidance or the capable alt. Actual recipe/capability changes refresh shared needs once through the existing throttled transport; unchanged scans do not repeatedly broadcast.
- The bank's independent skill-up planner no longer requests a conversion a second time when it is already part of the selected guide chain. Other skill-up and profit crafts retain their existing behavior.
- Shopping adds separate professions' requirements before subtracting owned/mail stock once, and protects material allocated to other selected work when comparing buy-versus-convert alternatives. Current skill-up/profit advice and current Enchanting needs use the same readiness check. Both-route donation/reserve behavior and the optional selling character's protections remain.

Cross-checked: 20 Lua 5.1 mocked regression scripts and eight mutation checks. Includes the real Easiest Leatherworking guide, mixed/finished/intermediate stock, multiple selected steps and characters, learned/unlearned/missing/stale scans, source skill checks, capable alts, shared reserves, buy/mail/sale/bank/UI paths and all 24 shipped chain outputs (22 static entries plus Thick/Rugged upgrades). No new conversion data or full-game coverage claim. Whole-stack bank rounding and the four-link chain bound remain; no automatic crafting. No in-game testing. Updating from 1.0.71 needs /reload only: no runtime file or TOC load-list additions.

## 1.0.71

- Add an optional own-account selling / bank character, unconfigured and disabled by default. Set it up on Sell / AH, mailbox Recipients, or `/cc selling`; choose a known own character by full identity and enable auction-sale and vendor-sale surplus separately. Clear disables both.
- Route only existing conservatively sellable surplus, including eligible finished products, after crafting and other needs. Reserve exact quantities from source AH/vendor actions and TSM export. Destination sale actions recognize account-recorded products without self-mail; uncertain gear and disenchant items remain protected.
- Selling mail always previews, with independent item and recipient exclusions. Recheck destination, settings, needs, protections and actual attachments before sending; partial stacks require a free slot. Successful own-character mail fulfils demand once, allowing the remaining surplus to follow safely.
- Bank Deposit, Withdraw/Clear out, bag reasons, tooltips and Sell / AH share the reservation. Deposit all retains its explicit bank-materials behavior. Source AH/vendor queues recheck their current sale plan at the action.

Cross-checked: 19 Lua 5.1 mocked regression scripts, including default/invalid/self/full-name targets, independent categories, partial AH/vendor quantities, bank-input immutability, both-route own demand, friend/typed priority, crafting/holds/tools/drinks/binding/unknown/BoE protections, eligible product sale at the destination, real setup/preview clicks and attachment/send guards, no-space behavior, successful own mail followed by surplus, and planner-error cleanup. Mutation gate rejects injected regressions. No in-game testing. Updating from 1.0.70 needs `/reload` only: existing runtime files and unchanged TOC Lua load list.

## 1.0.70

- Save the Guide route independently for every profession on every character. Easiest is now the default for every unset choice, including existing characters; the former character-wide choice is retired. Tried & Tested remains an optional saved profession choice, and professions without an Easiest guide use their available guide.
- Friends' material wish lists now cover both available routes. Shared materials use the larger requirement for the two alternatives, rather than adding both routes together; different characters/professions still have separate needs. Owned stock and mail in transit are counted once. Intermediate crafts are resolved before comparing alternative material requirements.
- Keep donated alternative-route materials as reserve stock on the receiving account, including bank clear-out and mail/sell protections. Guide shopping and current-step withdrawals still follow that character/profession's chosen route. Route edits refresh shared needs promptly, and empty lists clear obsolete needs.
- The Route button and /cc route easiest|tested <profession> [character] now select one profession. Friend BoE gear routing still requires the separate fresh current Enchanting skill-up needs and trusted outputs; broad guide wishes do not qualify.

Cross-checked: 18 Lua 5.1 mocked regression scripts, including UI clicks, all supported profession preferences, migration/defaults, reload persistence, target-character shopping/planning, both-route wire messages, alternative/intermediate quantities, owned/in-transit accounting, friend mail, reserve protection, bank/AH/vendor paths and existing Enchanting/offline safeguards. No in-game testing. Updating from 1.0.69 needs /reload only: existing Lua files changed; no runtime files or TOC load-list changes.

## 1.0.69

- Stop queued addon whispers to a player after an exact-name offline error or confirmed offline roster state. Needs, recipe/request replies, AH prices and version replies share recipient cancellation and a one-second send limit; other players and broadcasts continue. The original system error remains visible.
- A fresh login/request handshake can restart sharing without deleting saved friend data or replaying an abandoned packet tail. Missing roster APIs and stale login rosters are handled conservatively; failed peers have a one-minute cooldown with no automatic retries.

Cross-checked: 17 Lua 5.1 mocked regression scripts. The previous version produced 71 failed sends over 71 simulated seconds in a controlled login/logout exchange; the fixed version produced one. Tests cover reconnection, full Forever names, localization, roster races, multi-prefix cancellation, price transfer, current Enchanting needs, in-transit requests and existing bank/mail/AH/vendor/advice protections. No in-game testing. Updating from 1.0.68 needs /reload only: existing Lua files changed; no TOC load-list changes.

## 1.0.68

- Mail mats now offers eligible unbound/BoE gear to your own capable enchanter, regardless of price, material tier or previous auction failures. If you are the enchanter it stays for disenchanting here; if your own enchanter cannot do it yet, it waits safely.
- Gear always gets a mailbox preview, even with ordinary mail confirmation turned off. Each physical copy has an x/+ veto; unticked gear stays protected from automatic mail, AH posting and vendor selling. The send queue rechecks selection and recipient before attaching/sending.
- Friends require fresh current Enchanting skill-up needs and trustworthy complete possible-material data, with conservative reservations against oversupply. **This release has zero trusted output mappings, so friend gear shipments remain deferred.** Existing whole-route wishes and uncertain Classic-derived tables do not qualify. Unknown eligibility, bound/held/locked gear and incapable recipients stay safe with an explanation.
- The reproducible Forever eligibility snapshot covers 1,140 unbound/BoE items across available weapon/armor qualities and levels; it is not a complete game census. No expected-value, 95%, 3g or auction-failure gear-mail rule remains.

Cross-checked: 16 Lua 5.1 mocked regression scripts, including actual dialog veto/refresh/attachment/send behavior, own/current/friend/no-recipient rules, freshness/current skill-up demand, and bank/mail/AH/vendor agreement. No in-game testing. Full game restart required for the two added Lua modules.

## 1.0.67

- Quest recipe sources now show named pickup/start locations with clickable coordinates where the Forever dataset supplies them. Detailed text distinguishes turn-in locations, lists prerequisites and requirements, selects faction-appropriate quests, and explicitly labels missing location data. This applies across professions and outside leveling guides through the shared source formatter.
- Discolored potion sources name the faction's unlock chain and special trainer, with pickup and trainer pins for every tier. Odd Child starts My First Alchemy Set in the Moonbrook barn, Westfall 42.83,72.76; Major is trained afterward at Alchemy 270, while the quest rewards Minor.
- Added a reproducible quest data pipeline and coverage report: 2,181 input source records, 102 quest-linked recipe spells, six special-trainer tiers and 190 quests including prerequisites. Blue Suede Armor and Silk Reagent Bag still lack verified quest relations; eight quests lack a safe outdoor pickup pin. This is dataset coverage, not a claim of complete game coverage or live verification.

Cross-checked: all 15 regression scripts pass under Lua 5.1 with mocked WoW APIs. Source regressions cover both factions, unknown data, guide/Hold-it sources, clickable pin data and deterministic generation; existing bank/mail/post/vendor, friend-priority and planner regressions also pass. No in-game testing. New Lua files require a full WoW restart when installed.

## 1.0.66

- Releases now wait for the automatic Lua regression suite. Pull requests run the same checks. The tests now fail on mail-count, guide-layout and bank/sell disagreements instead of only printing them.
- Failed safety calculations stop the affected post, mail, vendor or bank action. A failed plan no longer looks like an empty list. Retry after `/reload`; `/cc diagnostics` opens a copyable report containing addon source locations, without raw errors or character data. Buy-list failures also show an error instead of saying all materials are owned.
- A readable, accessible account bank can clear its old counts when emptied. Unsupported, inaccessible, closing or failed reads preserve the last good snapshot. This was reproduced with fake APIs, not in game; Forever account-bank availability is not confirmed on the installed client.
- Shared recipe, scroll, crate and lockbox decisions and the sell plan now live in `Disposition.lua`, with existing panel interfaces preserved. Typed lockbox recipients must have a known, sufficient opener skill; otherwise the box waits instead of being mailed to someone unable to open it.

Cross-checked: 14 regression scripts under Lua 5.1, including bank/mail/post/vendor agreement, typed recipients, own-character priority, vendor reagents, crate reservations, planner failures and unchanged-bag refresh behavior. Three isolated injected regressions were rejected by the test runner. No in-game testing. New Lua files require a full WoW restart when this update is installed.

## 1.0.65

From Ruga:
- **AH prices use Auctionator's scans.** CowCraft picks up Auctionator's full and quick scans right away, and its own scan waits while Auctionator is scanning. Prices use the newest of your scan, a guildmate's shared scan and Auctionator's. The prices panel and tooltips show where a price came from and how old it is.
- **Shopping: ore or bars.** Anything you can make gets a <> button in the shopping list, so you can buy bars or the ore to smelt them. The cheaper way is still the default, and ore or bars you already own are used first.
- **Fishing lures stay in a fisher's bags** instead of being deposited as Engineering mats.
- **Untick items and people.** In Deposit and Deposit all, x keeps an item in your bags (+ puts it back). In Mail mats, x skips a person and the next one in line gets their share.
- **Buying rechecks your bags and bank before each purchase**, so it buys less if you already picked some up, and warns you when nothing is left to buy.

Cross-checked: the repo's panel tests (t72 to t77: guide routes, bank, mail, buy list, vendor, sell advice) give the same results as 1.0.64. t75's row order shuffles between runs, same as before. None of this has been tried in game yet.

## 1.0.64

Fix: the game stuttering every half second while the bank is open (Bob's report on 1.0.63).

- **Cause:** the bank panel's refresh asks Mail mats what it would send. Mail's planner rescans your bags each time, and a bag scan always told every panel "something changed, refresh". So the bank panel refreshed, which rescanned the bags, which refreshed it again half a second later, forever. 1.0.63 asked the planner from the bank panel a lot more often, so this got bad.
- Mail's planner now only triggers a refresh when your bags really changed. Bag changes, the mailbox and the AH still refresh everything as before.
- The bank panel also works out what the AH, the vendor and Mail take out of your bags once per refresh instead of three times. A bank refresh on Pinky's real data went from about 0.33 s to about 0.08 s in the test setup, which is faster than 1.0.62 too.

Cross-checked: nothing calls a refresh during a bank panel refresh any more (checked on Pinky's saved data). Withdraw, Deposit, Clear out, the AH post list, the vendor button and Mail give the same answers as 1.0.63. t77 has no mismatches. t72 to t76 still pass. t72e prints one less redundant redraw.

## 1.0.63

Fix: Withdraw no longer pulls things "to sell" that the AH panel, the vendor button and Mail mats then all leave alone (Bob's Silk Cloth on Pinky).

- **What went wrong:** your friends' CowCraft says they want Silk Cloth for First Aid. Because you typed First Aid to Anastriana in Mail mats, Mail never sends First Aid mats to friends. But Post my sell list and the vendor button still held the silk back "for friends", and Withdraw didn't ask either of them. So the silk came out "to sell" and then nothing sold or mailed it.
- **Friends' needs now follow Mail's own rule.** The AH post list and the vendor button only hold something back for a friend when Mail mats would actually mail it to them: the profession isn't typed to someone else, "Friends too" is on, and the friend's data is fresh and has a full name.
- **Withdraw asks the selling panels first.** A spare only comes out of the bank when Post my sell list or the vendor button really takes it. The Why column now says "to sell (AH)" or "to vendor". This is the same check Clear out already used.
- **A profession's Withdraw button only pulls spares of that profession's own mats.** Alchemy pulls spare herbs to sell, not cloth. All and Clear out still pull everything that's for sale.
- **Deposit and the bank panel's "staying in bags" line** use the same check. Spares stay in your bags only when a panel sells them, or when Mail sends them to a friend ("a friend needs N for leveling, Mail mats sends it"). The panel now says "the vendor's 'sell spare' button sells it" when the vendor is where it goes. Before, it said "post it on the AH" for some herbs the vendor button was really selling.

On Pinky right now: Silk Cloth comes out with First Aid, All or Clear out as "to vendor", and the vendor button sells it. Your own AH scan of silk is 3 days old, so if TSM's price is higher it says "to sell (AH)" instead, and Post my sell list posts it.

Cross-checked: Mail mats is unchanged (same friend rule, now shared). Bank Withdraw, Deposit, Clear out, the AH post list, the vendor button and the bank reasons now agree on every item. New test t77 checks that every Withdraw "to sell" item is sold by Post or the vendor button for each profession button, with First Aid typed to your own alt, untyped, typed to the friend, and with friends off. It fails on 1.0.62 and passes now. The same check on Pinky's real saved data found silk as the only mismatch before and none now. t72 to t76 still pass. t72e and t76 now show herbs under "To sell to a vendor", which is where the vendor button really sends them.

## 1.0.62

The step count now works everywhere, not just for AH buying (Bob's idea). Each character picks it **per profession**, from the current step up to the next 10.

- **Bank:** every profession's Withdraw button has a little **[<] next 5 steps [>]** under it. It's the same number as the arrows in the AH "Buy missing mats" panel, so turning Alchemy up to 5 at the auction house shows 5 at the bank too, and the other way round.
- **Withdraw** takes out the mats for all those steps, **including steps whose recipe you haven't learned yet**. Picking 5 steps means you're going to train them. Craft-to-sell tips still only use recipes you know. The Withdraw window title says how many steps it covers, like "Withdraw for Alchemy, next 5 steps".
- **Deposit** keeps those same steps' mats in your bags, so it no longer banks the herbs you just bought or withdrew for steps 2 to 5.
- **Vendor reagent button** buys vials and thread for those steps too, still only as many as the herbs and other mats you own can use.
- **AH panel:** the arrows change the profession shown on the "For:" button. With "For: all", they set all of this character's crafting professions to the same number, and the button says "Picked steps" when they differ. Each character has its own numbers. Your old AH setting is where everyone starts.
- **Overview and Guide:** "Missing for the steps you're working on" follows the count. The guide's Auctionator button is now "Shop: my steps". The AH price scan also covers the mats of those steps.
- If a profession is at its rank cap and the character isn't high enough level to train the next rank yet, nothing beyond the cap comes out of the bank.
- Leveling stock rules (this tier and the next, about 75 skill points) still decide what counts at all, so 10 steps never pulls mats that would end up on the sell list.

Cross-checked: Mail mats is unchanged. It already protects your whole leveling stock, which is wider than 10 steps, so nothing you bought or withdrew ahead gets mailed away. Posting and the Sell tab never sell leveling stock. Friends' shared needs are unchanged. Clear out is unchanged (it keeps everything this character needs). New test t76 covers Withdraw/Deposit/AH buy at 1 and 3 steps, per-profession and per-character numbers, the 1 to 10 limit, the old setting as the start, the rank cap with low and high character level, and the bank panel and AH sync. t72 to t75 still pass.

## 1.0.61

Fix: the AH "Buy missing mats" button no longer re-buys mats you already bought (Bob's Khadgar's Whisker / Goldthorn report), and it now says exactly what it will buy.

- AH purchases still in your mailbox now count as yours. The buy list subtracts them, so a second shopping trip only buys what's really still missing, instead of throwing up the "Check your mail first!" warning. That warning is gone.
- The shopping window has a **Buy** column (how many it will buy) and a **Why** column ("need 2, have 0", plus "+17 in mail" when mailbox purchases count). The top line says how many items in total it buys. Mailbox purchases it's counting get their own section, with an **x** button to say "not there any more".
- The bug behind it: a purchase was only forgotten when CowCraft saw it land in your bags, but it only looked when you opened the shop. Take the herbs out and craft with them straight away, and CowCraft never saw them arrive, so it kept thinking they were in the mail. Now it checks on every bag change, and every mailbox visit compares against what's really in your inbox (anything not there any more is forgotten, even if you already used it). Purchases less than 30 seconds old are left alone in case the mail hasn't arrived yet.
- The Leveling guide's "missing" line and the Auctionator shopping list also show "N bought, still in your mailbox".

Cross-checked: only the AH buy list (CowCraft's own buyer and the Auctionator list) counts mailbox purchases. Bank Deposit/Withdraw/Clear out, Mail mats, posting, the vendor button and advice still count bags + bank only, which is right because mailbox items can't be moved or sold until you take them out. Friends' shared needs also stay bags + bank (purchases get collected soon). New test t75 (mailbox counted, dialog rows, x button, inbox check, fresh purchase kept, over-50 inbox kept, arrival via bags); t72 to t74 still pass.

## 1.0.60

Ask friends requests now go out again, not just once (Bob's ask):

- Open requests are re-sent to the guild/group every 15 minutes while any are open, so friends whose game was loading or who missed them still get them.
- When a friend logs in, their CowCraft says hello; yours now whispers your open requests straight to them (at most once every 5 minutes per friend). That works even if the friend is on an older CowCraft (1.0.37 or newer), because only the sender's side changed for this part.
- Same fix for shared leveling needs: if your add-on already sent them to the guild in the last 10 minutes, a friend who just logged in now gets them whispered instead of waiting.
- No double mailing: a re-sent request still asks for the full amount until the friend actually takes the mats out of their mailbox, so the giver's CowCraft now remembers what it already mailed that hasn't been picked up yet and only offers the rest. Giver needs 1.0.60 for this part.

Cross-checked: only the friend-messaging part of Mail changed. Mail's "friends' requests" step uses the remembered amount; bank, AH posting/buying, vendor button, advice and the Ask friends window are unaffected (requests never fed them). Message volume stays inside the 1 message/second queue: a re-send is one message per request part plus one per character. New test t74 (re-send, whisper reply, 5-minute limit, mail-in-transit carry-over); t72/t73 still pass.

## 1.0.59

- Fix: on the Leveling guide tab the new "Route" button sat on top of your fourth character's tab (the stray "M" was Mr Smythe's tab peeking out), and the Shop buttons were squeezed next to it. The tab bar now lays itself out: character tabs, then profession tabs, wrapping to a new row if a row is full, and the Route/Shop buttons go at the right end of the first row that has room for them, otherwise on a row of their own. Buttons are sized to their text. Resizing the window re-flows it.
- Fix: on a narrow window the "Send sell list to TSM" button (Sell / AH tab) could slide over the "Sell / AH" tab; it now sits right after the tabs.

Cross-checked: layout only, no change to bank, mail, AH, vendor, shopping or advice logic. New test t73 checks the Guide tab bar for overlapping or clipped buttons at window widths 740 to 1100 with four characters; t72 tests still pass.

## 1.0.58

Pick your leveling route per character (Bob's choice):

- Wowhead's profession pages have two plans: "Tried & Tested in Forever" (what CowCraft has always used) and the newer calculated "Easiest" planner (marked experimental by Wowhead). CowCraft now has both for all 8 crafting professions: Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring, Cooking and First Aid, copied from skill 1, level 60, separately for Alliance and Horde (some recipes come from faction vendors).
- Each character picks one with the new "Route" button on the Guide tab, or `/cc route easiest|tested [character]` (`/cc route` lists everyone). Default stays Tried & Tested. Mining's smelting and the gathering professions have no Easiest plan on Wowhead, so they don't change.
- Easiest needs fewer crafts (Leatherworking: about 328 vs 421) but Wowhead says it hasn't been played in Forever yet and doesn't know prices. Some of its recipes need reputation (Girdle of the Dawn: Argent Dawn; Heavy Timbermaw Belt: Timbermaw Hold).
- Why Bertha saw Gem-studded Leather Belts: that's the Tried & Tested route (160-190). The Easiest planner uses Heavy Armor Kit / Frost Leather Cloak there instead.

Cross-checked: every system reads the character's route through one function (ns.GuideFor), so the Guide tab, Overview status, Leveling mats, bank Withdraw/Deposit/Clear out, Mail (own and alts' leveling needs, friends' needs we share), AH shopping lists, vendor reagent button, Sell advice and tier keeping all follow it. Mats on either route count as belonging to that profession for the profession filter. Test t72 checks all 258 Easiest steps (continuous 1-300, recipe, mats, names) and that demand, shopping and mail change with the route.

## 1.0.57

- Fix: "Buy vendor reagents" offered 756 Simple Wood for the Basic Campfire Kit. Make gold recipes made only from vendor mats (nothing of your own goes in) are no longer counted, so the button, like the crafting panel's Make gold list, only buys vendor mats your own mats can use.

Cross-checked: the same rule is shared by the bank's Withdraw (it no longer pulls stacks of vendor-only mats for such recipes) and the merchant "CowCraft: reagents" button. Cross-panel test (t65) 0 mismatches; t71 now reproduces the campfire case.

## 1.0.56

- Fix: "Buy vendor reagents" (craft panel and merchant button) now also buys for the crafting panel's Skill up and Make gold recipes, not only the guide's current step. Before, a Skill up line like "Soothing Turtle Bisque (needs 22 Soothing Spices from a vendor)" got "nothing to buy here". It still never buys more than the other mats you own can use.

Cross-checked: the button now uses the same Skill up / Make gold amounts as the bank's Withdraw, so the two agree. Bought vendor mats stay covered by the 2-stack keep (not sold, never mailed). Cross-panel test (t65) 0 mismatches; new test t71 reproduces the Soothing Spices case.

## 1.0.55

Leveling stock by tier (Bob's rule 1):

- CowCraft no longer keeps every mat for the whole route to 300. Leather, cloth and metal (ore, bars, stones) are kept for the tier you're on now plus the next one: a leatherworker on heavy leather keeps heavy and thick, and rugged becomes spare. Tiers: light / medium / heavy / thick / rugged leather (hides with their leather); linen / wool / silk / mageweave / runecloth (bolts with their cloth); copper / tin-bronze-silver / iron-steel-gold / mithril-truesilver / thorium (stones with their metal).
- Everything else, and all mats of Alchemy, Enchanting, Cooking, First Aid and Fishing (their mats don't fall into clean tiers), is kept while a guide step starting within the next 75 skill points uses it. A family the current step doesn't use (leather for a tailor at 120) also goes by the 75 points.
- `/cc tiers off` brings back the whole-route keeping; `/cc tiers on` restores tiers.
- The AH "Route to 300" button is now "Next tiers" and buys only what CowCraft keeps, so nothing you buy lands on the sell list.

Cross-checked: the change sits in the one shared leveling-demand calculation, so bank Deposit / Withdraw / Clear out, Mail mats (your alts' and friends' leveling needs), the needs shared with friends, AH post and buy lists, the vendor button and the Sell tab all follow it. Cross-panel test (t65) 0 mismatches; new test t70 checks the tiers per profession.

## 1.0.54

Keeping things moving (Bob's rules 5 and 7 to 11):

- Friends first on spare mats: whatever a friend's CowCraft says they still need for leveling (their cheapest guide route) is mailed to them before anything is posted or vendored, even pricey mats. Post and the vendor button leave that amount alone.
- Cheap stuff goes to the vendor: if the AH pays less than about 5 silver per stack more than a vendor, the item is vendored instead of posted.
- Two strikes: an item whose auctions expired twice since it last sold stops being posted. Friends who need it still get it; otherwise it's vendored.
- Gear that didn't sell (green to epic weapons/armor, expired twice) goes to your enchanter by Mail mats (or "disenchant it here" if you are the enchanter); with no enchanter it's vendored.
- Stale bank stock: anything untouched in the bank for 30 days that none of your characters needs comes out with Clear out ("stale: sell or give"), then Post / vendor / Mail handle it. Held items, tools, drinks and vendor mats your alts use are never stale. The 30 days start counting from this version.
- Hold reminder: a few seconds after login, CowCraft lists items on hold for over 30 days. `/cc holds` shows it any time.

Cross-checked: bank Deposit / Deposit all / Withdraw / Clear out, Mail mats (friends' needs, enchanter gear), AH post list, vendor button, Sell tab and bag reasons all use the same SellWhere / FriendNeed / strike decisions. Cross-panel test (t65) 0 mismatches; new test t69 covers each rule.

## 1.0.53

- Lockboxes are never mailed to a rogue who can't open them yet, and never sold. Order now: open it here if you can; else a rogue who can open it now and still gets skill from it; else any rogue who can open it now (yours first at each step). If nobody you know can open it, it's kept: "Deposit spare mats" and "Deposit all mats" put it in the bank, and Clear out sends it on as soon as a rogue (yours or a friend's) can open it. It shows "waiting for a rogue who can open it" in the mail panel and `/cc item`.
- Cross-checked: Deposit, Deposit all, Clear out, Mail mats, Post my sell list and the vendor button all read the same lockbox rule; a waiting lockbox is never posted or vendored. Lockbox, cross-panel and all earlier tests pass.

## 1.0.52

- Friends share what they know about each other. Each CowCraft now also sends the professions (with the time they were true) and the recipes each of its characters knows, and passes on what it heard about other friends: if Ruga is offline but Bertha saw Ruga's recipes, Bertha's CowCraft tells you. Newest information wins, and it's only passed on with the normal 10-minute update, so nothing loops or spams. `/cc share` shows how many recipes each friend knows.
- Recipes no longer get sold after a one-minute wait. A recipe goes to your own character who still has to learn it, else to a friend's character with the profession whose shared list doesn't have it. It's only sold when nobody you know can use it. If a friend has the profession but hasn't shared their recipe list yet (older CowCraft, or they never opened that profession window), the recipe is kept until you know.
- Lockboxes: getting them opened fast comes first (unlike crates). This character opens it if it can; else a rogue who can open it now and still gets skill from it (Lockpicking below the box's level + 75); else any rogue who can open it now; else a rogue who will later; else it's sold. Your own rogue goes first at each step, but never one who can't open it while someone else can.
- Vendor-bought reagents your professions use (vials, thread, dyes, flux, salt, ...): two stacks stay in the bank for crafting, the rest is sold. Vendor mats only one of your other characters uses aren't sold; they stay and say which character uses them.
- Clear out now withdraws only the amount Post or the vendor will actually sell.
- Cross-checked: bank Deposit / Deposit all / Withdraw / Clear out, Mail mats, Post my sell list, vendor button, Sell tab spare counts and friend sharing all use the same lockbox, recipe and vendor-mat rules. Cross-panel test, lockbox / recipe / relay tests and all earlier tests pass.

## 1.0.51

- Waylaid Crates you'll fill yourself later (you gather or make the bundle, but don't have it yet) now go to the bank with "Deposit spare mats" and "Deposit all mats", like mats. Withdraw All brings a crate out once you have its bundle, together with the bundle if that's in the bank.
- Crates you can fill now, or that are going to an alt, a friend or the AH, stay in your bags when you deposit.
- Cross-checked: all bank buttons, Clear out, Mail mats, Post my sell list and the vendor button use the same crate plan (one shared function). Crates that wait stay in the bank on Clear out, aren't mailed and aren't sold. Tests for crates, the cross-panel check and all earlier tests pass.

## 1.0.50

- Fixed: Clear out pulled Earthroot, Empty Vials, Gray Dye, Naga Scales and similar "to sell", but neither Post my sell list nor the vendor button sold them. Clear out now asks Mail mats, Post my sell list and the vendor button directly (with those bank stacks counted as if in your bags): a mat only comes out as "mail to <name>", "to sell (AH)" or "to vendor" when that panel really takes it. Anything else stays in the bank, and the Clear out window lists what stays and why (your characters still need it for leveling, held for a recipe, worth more crafted, no price known).
- `/cc why` explains bag mats that nobody gets by mail and which button sells them.

## 1.0.49

Bank, mailbox and AH now share one plan per item, so nothing gets withdrawn for a job no other panel does.

- New shared sell plan: everything the plan says to sell is what Post my sell list and the vendor's "sell spare" button sell (the AH when it nets more than the vendor, else the vendor). Before, mats none of this character's professions use (Naga Scales, seeds, other characters' vendor mats) came out of the bank "to sell" but no button would ever sell them.
- Lockboxes follow one order everywhere: open here, else your rogue who can open it, else your rogue who will later, else a friend's rogue (can now, then later), else sell. A rogue too low for a box keeps it in the bank (Deposit spare mats). Before, Clear out pulled every lockbox even when no rogue existed and Mail left it stuck.
- Recipes follow one order everywhere: learn here, bank for later, your character who still has to learn it, a friend whose CowCraft asked for it, else sell. Friends' CowCraft is asked first (now also from the bank and the AH, not only the mailbox); a recipe nobody claims within a minute is sold. Before, a recipe nobody needed stayed in the bank forever.
- The mail panel says why each lockbox, recipe, scroll or crate stays.

## 1.0.48

- Fixed: bank Clear out said "to mail away" for mats that Mail mats then never sent (vendor mats like Coarse Thread and Gray Dye, and mats none of your characters or friends need). Clear out now asks the same mail plan the mailbox uses: a mat only says "mail to <name>" when Mail mats would really send it there; everything else says "to sell".
- The mail panel's "Staying with you" line now gives a reason for every material it doesn't send: kept for your own leveling, spare for your own professions, nobody needs it (sell it), or vendor mat (never mailed).

## 1.0.47

- Mage scrolls (Forever's mage-only Comprehension skill) are routed like recipes, in mailing, the bank, the AH and the vendor button:
  - Untranslated scrolls ("Scroll: KWYJIBO" and the rest, all 17) need Comprehension 1 / 15 / 50 / 175 to decipher. Deciphered scrolls (familiars, imbues, Cryoblast, ...) need level 5 / 16 / 25 / 46.
  - This character is a mage who can use it: it stays (Withdraw All brings it out of the bank). A mage who can't yet: Deposit spare mats banks it.
  - Else your own mage gets it, one who can use it now first, else the closest, even if too low for now.
  - Else a friend's mage who can use it now, then one who will later. Else it's sold (AH when it has a price, otherwise the vendor).
  - The bank and mail previews say why ("for your mage, later: Airlia (Comprehension 50)").
- Your mages' Comprehension and level are now shared with friends' CowCraft, and `/cc item` shows how a scroll or crate is handled.

## 1.0.46

- New: ask friends who has spare of specific items, without sharing anyone's bags or bank.
  - `/cc find <items>` (shift-click one or more items, or type names separated by commas) asks guild and group CowCraft users.
  - Each friend's CowCraft answers privately, only for those items, and only with what's spare after all of their own characters' leveling needs (held items and tools never count, vendor mats are never asked for).
  - Answers show in chat ("Sneaky Pete has spare 14 Silk Cloth"), and `/cc found` lists the last 3 days of answers.
  - `/cc want <amount> <item>` turns it into a normal request: friends' Mail mats sends it from their spare, and it goes away by itself once you have it.
  - "Who has it?" button in the Ask friends window looks up the missing mats for the picked recipe.
  - Friends who turned off "Friends too" don't answer.

## 1.0.45

- Waylaid Crates follow one order everywhere (bank Clear out, Mail mats, AH posting, vendor):
  1. You hold a full bundle for it (bags or bank): it's filled here. Clear out pulls the crate **and** the bundle out of the bank.
  2. Else an alt holds a bundle or has a profession for it (skilled enough first, then one still leveling into it): mailed to that alt.
  3. Else a friend's CowCraft shares a profession for it: mailed to them.
  4. Else nobody you know can fill it: it's sold (AH when it has a price, otherwise a vendor).
  A crate this character gathers or makes the bundle for itself stays in the bank until you have the bundle. A typed "Waylaid crates" recipient still wins.
- Clear out's Why column says which case applies ("fill here", "mail to <name>", "to sell", "for a crate").
- `/cc share` now shows, for each person: how many of their AH prices you hold and use, their last offer, the last prices received from them and sent to them, plus every friend's character with their shared professions, how many mats they need and when you last heard from them.

## 1.0.44

- Fixed: recipes didn't go to the bank with "Deposit spare mats", and a level 20 pattern came out with the Leatherworking Withdraw button. WoW: Forever patterns have no level of their own; the "Requires Level 20" in their tooltip belongs to the item they make. CowCraft now reads that level from the tooltip (and remembers it), and a recipe whose level it can't tell stays where it is.
- New: `/cc item <link>` shows how CowCraft sees one item: recipe profession, its level and where that came from, who still has to learn it, and whether it waits in the bank or comes out.

## 1.0.43
- Withdraw buttons now take recipes out of the bank: a profession's button (or All) pulls that profession's recipes this character still has to learn and can use before its next even level. Recipes for later stay in the bank, and "Deposit spare mats" puts them back if they're in your bags. A recipe whose required level the game hasn't shown yet isn't moved.

## 1.0.42
- Recipe banking refined: a recipe only stays in your bags if you can use it before your next even (training) level. Level 14 or 15 keeps recipes up to level 15 and banks 16 and up; level 16 keeps up to 17 and banks 18 and up. You'll be back in town at the next even level to pick up the rest.

## 1.0.41
- Recipe banking now follows training levels. A recipe stays in your bags if you can use it by your next even level (when you're back in town to train): level 14 or 15 keeps level 16 recipes and banks level 17 and up; level 16 keeps up to 18.

## 1.0.40
- Recipes this character will learn itself, but that need more than 2 levels above its own, go to the bank with Deposit (and Deposit all). Example: a level 14 rogue keeps a level 16 pattern in its bags and banks the level 20 ones. Clear out leaves them in the bank until the character is within 2 levels. A recipe whose required level the game hasn't shown yet stays where it is. Recipes meant for another of your characters still come out to be mailed.

## 1.0.39
- Bank panel: new "Deposit all mats" button next to "Deposit spare mats". It puts every profession material from your bags into the bank, including what you need for leveling or would sell, for when you're taking a break from professions. You see the list first. Profession tools and your drinks stay in your bags. The Withdraw buttons bring mats back when you need them, and Clear out still pulls out what you don't need.

## 1.0.38
- Mat priority when several of your characters need the same mat for leveling:
  - Cloth and bolts: Tailoring, then Leatherworking, Engineering, Blacksmithing.
  - Leather and hides: Leatherworking, then Tailoring, Engineering, Blacksmithing.
  - Bars and stones: Engineering, then Blacksmithing (your group's choice; /cc metalfirst blacksmithing switches it).
  - Ore: Mining (smelting) first.
  - Herbs: Alchemy first.
  - Dust, essences and shards: Enchanting first.
  - Elemental mats and gems: whoever is furthest from 300.
  - Any other primary profession comes after the listed ones, and Cooking, First Aid and Fishing always come last.
- Friends' recipe requests now come before your alts' profit crafts, still after all of your characters' leveling.

## 1.0.37
- Ask friends for mats: the new "Ask friends..." button at the mailbox (or /cc request) opens a window where you pick a recipe this character knows and how many crafts you want. CowCraft asks your friends' CowCraft for only the mats you're still missing (counting everything on your account), never vendor mats.
- Friends fill requests from what's left after their own characters: their characters' leveling stock is never touched. Requests come before friends' general leveling needs. The mail preview shows them as "requested for <item> x10 (<name>)", and the mail panel lists who is asking for what.
- Requests have no time limit. A request goes away by itself once you have the mats, or when you press Cancel in the window. Friends need 1.0.37 to see and fill requests.

## 1.0.36
- When several of your characters need the same mat for leveling, primary professions now always come before Cooking, First Aid and Fishing, even when the secondary one belongs to the character at the mailbox. Example: linen goes to your tailor before your own First Aid.
- Cloth and bolts go to a tailor before an engineer, leatherworker or blacksmith.
- Within the same rank, the character at the mailbox keeps its own needs first, then your alts get theirs. A typed Recipients name still overrides all of this.

## 1.0.35
- Recipes are the one exception to typed Recipients names: a recipe always goes to (or stays with) your own character who has the profession and hasn't learned it, then to a friend who can learn it. A typed name never takes a recipe. The mail panel shows a recipe kept for the character at the mailbox as "learn it here".

## 1.0.34
- A name typed under Recipients now overrides everything for that profession, including leveling needs of the character at the mailbox and of your alts. Example: Cooking and Fishing typed to Airlia Luna sends all raw fish and cooking mats from your warlock to Airlia, even though the warlock could level cooking with them. Typing the character at the mailbox keeps them there. Mats another of your professions also uses (an herb alchemy wants too) still follow the normal needs unless that profession is typed to the same name. Vendor mats are still never mailed.
- The Lockboxes and Waylaid crates lines work the same way: a typed name gets them even if this character could open or fill them.
- The mail panel lists, per item, what stays in your bags and why (for example "Raw Longjaw Mud Snapper x10: your own Cooking leveling").

## 1.0.33
- Recipes: Mail mats now handles recipe items (patterns, plans, formulae, schematics, manuals, cooking recipes). A recipe goes to your own character who has that profession and hasn't learned it yet, however far they are from using it. If that's the character at the mailbox, it stays. Only when all your characters with that profession know it, or none of them has the profession, does it go to a friend. CowCraft asks friends' CowCraft which of their characters still need it, so friends need 1.0.33 too. Bank "Clear out" takes out recipes one of your characters (or a friend) still has to learn.
- Your own characters always come before friends: your alts' profitable crafts are now served before friends' leveling needs, and recipes, lockboxes and Waylaid Crates go to your characters first.
- The mail panel lists what stays with you and why (a recipe nobody has asked for yet, a lockbox no rogue can open, a crate nobody can fill, a recipe whose profession can't be told).
- Checked against Wowhead: all 30 Waylaid Crate bundle lists and all lockbox Lockpicking levels match. Disenchanting skill per crate bundle corrected (Large Glimmering Shard 50, glowing shards 75/100, radiant 125/150, brilliant 175/200).

## 1.0.32
- Lockboxes: Mail mats sends lockboxes, junkboxes and locked chests to your rogue whose Lockpicking can open them, otherwise to a friend's rogue (when "Friends too" is on). If the character at the mailbox can open them itself, they stay. Lockpicking comes from the skill list, or 5 x level for a rogue of 16+. CowCraft now shares each rogue's Lockpicking with friends.
- Waylaid Crates: all 30 labeled crates (Herbs, Ore, Textiles, Curiosities, Fabrics, Ingots, Parts) go to the character that already holds a full bundle for it, or that can gather or make one (herbalist, miner, skinner, enchanter, smelter, tailor, leatherworker, engineer, at the right skill). Your own characters first, then friends. What you have of that bundle, or the raw mats to make it (ore for bars, cloth for bolts and so on), goes along in the same mail. A crate the character at the mailbox can fill itself stays.
- Recipients has two new lines, Lockboxes and Waylaid crates, to send them all to one name instead.
- Bank "Clear out" now takes lockboxes and Waylaid Crates out of the bank too.

## 1.0.31
From Ruga:
- Mail never sends to a first name alone. A friend's character known only by its first name (shared by CowCraft older than 1.0.29) is no longer mailed, so mail doesn't fail.
- The mail panel lists those characters and who shared them: they need CowCraft 1.0.29 or newer, or you can type the full name under Recipients. They're left out of the recipient picker until the full name is known.

## 1.0.30
- Mail mats never mails vendor-bought mats (thread, vials, flux, dyes, salt, spices, coal, ink and the rest of the vendor list), the same as buying, selling and posting already skip them: everyone buys their own. They're also left out of the needs your CowCraft shares with friends.

## 1.0.29
From Ruga:
- Mail now fills in full Forever names (first name and surname), since mail needs both. Works for your alts, friends, guildmates and group members.
- A recipient typed with just a first name is looked up in your friends list, guild and group, and saved with the surname once found. If two people share that first name, CowCraft doesn't guess.

## 1.0.28
From Ruga:
- Buy missing mats: the "Current steps" button is now "< Next N steps >". The arrows pick 1 to 10 guide steps to buy for, and CowCraft remembers your choice.
- AH prices panel: an item counts as fresh (no rescan) when you or a guildmate scanned it recently, or Auctionator scanned it today, so full scans aren't repeated.
- The prices panel shows where its prices come from and how old they are (e.g. "120 yours 3h Â· 20 Yodamoo 1h Â· 40 Auctionator today"), and the scan bar shows a percentage.

## 1.0.27
- Snapped panels on the same side of a window now form one column, so they never cover each other. The mail panel and the Recipients window had snapped to different corners (top right and bottom right), and the tall Recipients window grew up over the mail panel. Panels at the top corner come first, in the order they opened, and bottom-corner panels line up under them. A bottom-corner panel on its own still sits at the bottom. The column re-lines itself whenever a panel opens or closes.

## 1.0.26
- Fixed: unticking "Snap" on a panel never saved, so panels kept snapping (a Lua slip: "x and false or nil" is always nil). It saves now, and an unticked panel stays where you put it. This was in every dockable panel (crafting, AH, mail, recipients).
- Fixed: /cc filter without on/off could turn the profession filter off but never back on (same slip).
- The mail and bank panels show the CowCraft version in their title, so it's easy to see which version is running.
- /cc dock lists every docked panel, its snap setting and where it's anchored (handy for bug reports).

## 1.0.25
- Snap off now really means off: an unticked panel stays exactly where you drag it, also the next time it opens, and other panels don't stack onto it. Unticking keeps it where it is right now. Before, the box only changed what happened when you let go of a drag, so reopening the window snapped it back.
- Snapped panels on the same corner of a window stack below each other (from 1.0.24). Turn Snap back on and drag a panel next to the window to dock it again.

## 1.0.24
- Docked panels no longer cover each other. When two CowCraft panels snap to the same corner of the same window (like the mail panel and the Recipients window on the mailbox), the one opened first takes the corner and the next one lines up below it (above it at the bottom corners). When one closes, the rest move up.
- The Recipients window is a bit wider and its notes are shorter, so they fit on one line.

## 1.0.23
- The mail panel now docks to the mailbox like the other CowCraft panels do to their host windows (Ruga's docking): it snaps to the nearest side of the mailbox when you drag it (outline preview, "Snap" tick box to turn it off), remembers where you put it, and resizes with the corner grip (right-click the grip to reset).
- The "Recipients per profession" window does the same, docked to the mailbox's left side by default.

## 1.0.22
- The CowCraft mail panel also checks twice a second whether the mailbox is still open and closes itself (and the recipients, name list and preview windows) when it isn't, on top of the close handling from 1.0.19.
- The mail panel grows to fit its text, so a long "Friends' needs from" list no longer runs past the buttons.

## 1.0.21
- "Clear out" button in the bank panel, next to the Withdraw buttons. It takes out everything this character doesn't need for any of its professions (leveling to 300, skill-ups, crafts to sell), so you can mail it to whoever needs it, post it or vendor it in one go. Held items, tools and your drinks stay in the bank. You see the list first; each row says whether it's to sell or to mail away.

## 1.0.20
- "Friends too" tick box at the mailbox (or /cc mailfriends). On (the default): friends whose CowCraft says they need a material for leveling get it, after your own characters. Off: Mail mats only sends to your own characters, plus anyone whose name you typed in the recipients.

## 1.0.19
Fixes from Ruga's first mailing test:
- Mail mats now fills in the recipient and subject in the mail form. If the game doesn't confirm a mail within 3 seconds, CowCraft takes it that the game wants a click per mail. The big button then turns into "Send to <name> (2/3)": one click per mail, with everything already attached and addressed. Blizzard's own Send button works too.
- Closing the mailbox now closes everything CowCraft opened for it: the mail panel, the recipients window, the name list and the preview list. A Stop button stops mailing part-way.

## 1.0.18
- Mail recipients autocomplete: type the first letters of a name and the rest is filled in (Tab or Enter keeps it, keep typing to change it). It suggests your own characters, friends whose CowCraft shared its needs, your friends list and your guild.
- A small arrow next to each name box opens a list of those names to pick from.

## 1.0.17
Completeness check against Wowhead's WoW Forever recipe lists (all 2,302 recipes in 9 professions) and Forever's QuestieDB:
- CowCraft now knows every item any Forever recipe uses (544 of them). Before, 173 of them weren't treated as materials until someone opened the recipe's profession window: potions and elixirs used by Leatherworking and Tailoring, raw fish for Cooking, elemental essences, dragonscales, power crystals, gear used in other recipes, and so on. Now they're kept, banked and mailed like any other material.
- Every Forever recipe (what it makes and from what) is built in. Trainer recipes your characters have the skill for count as known, so material chains and the cheapest-route buying work for things like bars, bolts, leather, bombs and tubes without opening the window first.
- 23 more vendor-sold reagents are treated as vendor items (not bought on the AH): Coal, Blank Parchment, Engineer's Ink, Elemental Flux, Gyrochronatom, Star Wood, Simple Flour, seeds, milk, juices and the drinks First Aid and Cooking use.
- 121 recipes still have no "where to learn it" info (they're new or missing in the source data), but CowCraft knows what they make and use.

## 1.0.16
**New file: exit and restart WoW after updating (/reload isn't enough).**
- Mailing: a CowCraft panel next to the mailbox with one "Mail mats" button. It sends the mats in your bags to whoever needs them for leveling, every mail one after the other (12 items per mail, stacks split to the exact amount).
- Who gets what: this character's own leveling mats stay. Then your other characters' leveling needs (the whole route to 300, not only the next step). Then friends' leveling needs. Then your alts' profitable crafts. Anything nobody needs stays with you to sell.
- Recipients per profession: "Recipients per profession..." at the mailbox, or /cc mailto leatherworking Bertha. A typed name gets that profession's mats. Left blank, your own character with that profession gets them. If you have nobody with that profession, nothing goes to your own characters for it (friends who need it still can).
- Friends' needs: CowCraft in your guild or group now shares each account's characters, professions and what they still need for leveling (net of what that account owns). Mats only go to a friend whose CowCraft says they need them, and CowCraft remembers what you sent so it isn't sent twice. /cc needs lists what you've received; /cc needs off stops sharing yours.
- A preview list shows before anything is sent (who, what, why, postage). Untick "Show the list before sending" or use /cc mailconfirm to send right away.

## 1.0.15
- Shared prices: CowCraft users in your guild or group share their latest auction house scans. When someone's scan is newer than yours (same realm and faction), CowCraft asks for it in the background and uses those prices until your own scan catches up. Item tooltips say "shared from <name>, 2h ago".
- Kept separate from your own scans, ignored after 2 days, and checked first: a shared price more than 5x off your own is thrown away. At most 400 prices per transfer, one small message a second, one request every 10 minutes.
- /cc share shows what you've received. /cc share off turns it off. /cc share <name> sends your prices to a friend outside the guild (they need CowCraft too).
- No WoW restart needed for this one: /reload is enough.

## 1.0.14
- Buy missing mats picks the cheapest way to get each material. If you can make it yourself (smelting, bolts, cured hides, or any recipe you've learned and opened), it compares buying it ready-made with buying its raw materials and making it, up to a few steps deep (ore, then bars, then bronze), using AH prices. Materials you already own count as free.
- The shopping window has a "Cheaper to make yourself" line for each switch, like "make 90 Bronze Bar yourself (first 45 Copper Bar, 45 Tin Bar), saves 84s vs buying Bronze Bar". While buying, the ore shows which bar it's for.
- If your own mats already cover it, the material moves to "Already have" with the same note instead of being bought.

## 1.0.13
- Raw materials that feed a material you need are no longer called spare. If a step needs Bronze Bars and you can smelt, your Tin and Copper Ore (and Tin/Copper Bars) are kept, withdrawn with the step's mats, and stay off the sell and post lists. Same for cloth behind bolts (Linen, Wool, Silk, Mageweave, Runecloth), hides and salt behind cured hides, and lighter leather behind heavier leather.
- Works for any recipe your characters have opened a profession window for, not just the built-in chains, and only counts what you still have to make (bars you already own come off first).
- If the smelter or tailor is an alt, the raw material is kept for that alt instead.
- /cc why and the bank panel say "you make Tin Bar from it, for your current guide step". The missing-mats list doesn't double up (ore isn't listed as missing on top of the bars).

## 1.0.12
Two more from Ruga.
- Buy missing mats also lists the step's mats you already have and where they are (bags, bank, an alt). When nothing is missing you get a "Nothing to buy" window showing what was counted, instead of a chat line.
- The guide names the nearest trainers and vendors from where you stand (other continents after yours), not just the first ones in the data. Recipe vendors and drop sources are sorted the same way.

## 1.0.11
- Post your sell list: each item in the list has an x button, and the posting panel a "Never post" button, to take an item off your sell list for good. It goes on your hold list; or click "Removed (N)" in the AH posting panel to see everything you removed and put any back with +.

## 1.0.10
- Drinks you still use are never suggested for selling, posting, vendoring or banking: water like Moonberry Juice stays until your character can drink the next tier up (Morning Glory Dew at 45). Only for classes with mana.

## 1.0.9
- Bank: clicking a profession's Withdraw button always withdraws now, also when that profession is already marked as the one you're leveling (before, a second click unmarked it and withdrew nothing). Right-click a profession's button to unmark it.

## 1.0.8
More from Ruga. After updating, restart WoW fully (a /reload isn't enough, there's a new file).
- Trainers rebuilt from What's Training's Forever data: 178 trainers (was 114), correct ranks (22 fixed, e.g. several Enchanting trainers only teach Apprentice), map pins for every trainer outside a dungeon, and the Artisan Enchanting trainer (Annora, inside Uldaman).
- Bank: unmarking the last profession now lets Deposit bank its mats, and unmarking opens the Deposit window right away. Right-click All still keeps everything.
- Gear prices from CowCraft's own scans were too high (searches were sorted wrong for gear). Gear now sorts by buyout like Auctionator, scans wait for listings to load, and record the full listing count. Posting waits for gear listings too.
- If your own scan says more than twice a fresh Auctionator price, Auctionator's price wins (also fixes already stored prices), and that scan's counts stop feeding risk and demand.
- Version check: CowCraft tells you in one chat line when an update needs a /reload or a restart, and when a guildmate or group member has a newer version. `/cc versioncheck` turns it off.

## 1.0.7
Changes from Ruga (thanks!). After updating, restart WoW fully (a /reload isn't enough, there's a new file).
- Every CowCraft panel can be resized with a corner grip (right-click the grip to reset), and remembers its size.
- Panels stay on their window's layer instead of floating over other windows.
- The crafting and AH panels snap to their window (left or right corners, or above/below for the crafting panel) with an outline preview. A "Snap" tick box turns it off.
- Bank: a Withdraw button per crafting profession plus All. Using one marks that profession as the one you're leveling, and Deposit then banks the rest. Click again or right-click to unmark.
- Bank: "Staying in bags" is now a full list grouped by reason.
- Without TSM, an Auctionator price from today or yesterday counts as fresh.
- "Buy missing mats" starts with the professions you marked at the bank.
- Shopping warns "Check your mail first!" when AH purchases are still in your mailbox.
- Make gold crafts get a "risky price" tag when the price looks like an asking price nobody pays. Risky crafts sort last and make at most 2.
- Skill-ups of the same colour are ranked cheapest first (mat cost minus what the result sells for).
- All confirmations use one clear window with item icons, columns and totals. Money shows as coin icons.
- Coordinates in the guide are clickable and set a map pin (plus a TomTom arrow if you have TomTom). 48 trainers got their missing coordinates.
- Fixed: the crafting tooltip now shows when an item was last scanned. "an Journeyman" typo fixed.

## 1.0.6
- Pick which profession to shop for: the "For:" button in the AH buy section switches between your professions and all of them. It starts on the profession window you opened last.
- The same choice applies to the vendor reagent button and to bank Withdraw (right-click Withdraw to switch).

## 1.0.5
- Skill-up mats only stay in your bags when this character has all the other mats for that recipe in its own bags or bank (alts' mats no longer count), so mats held for a recipe you haven't learned now go to the bank.
- Bank panel hover and `/cc why` name the recipe a held mat is waiting for and where to get it, and list what Deposit will bank.

## 1.0.4
- Recipes that vendors sell in limited stock now say "Limited stock, may be sold out: check the AH first" with the AH price, wherever the guide or a hold tip tells you where to buy them.
- CowCraft also learns which recipes are limited when you open a vendor.

## 1.0.3
- Bank panel shows what stays in your bags and why (hover it), and `/cc why [item]` explains any material.
- New 'CowCraft: sell spare' button at vendors: sells spare mats that pay more at a vendor than on the AH (shows the list first; never tools, held items or anything you need).

## 1.0.2
- Profession tools (Arclight Spanner, Blacksmith Hammer, Mining Pick, Skinning Knife, enchanting rods, fishing poles, Philosopher's Stone, Flint and Tinder...) are never suggested for selling, posting or banking. If you have extra copies, only the extras can be sold.
- Sell tab: right-click an item to keep it (never suggest selling it); right-click it in 'Your hold list' to undo.

## 1.0.1
- New updater: a proper window instead of a command prompt, with an Install/Update button, progress bar, what's new and your WoW folder.
- Updater can stay in the system tray, check for updates every 6 hours, install them automatically if you want, and start with Windows (all optional, off by default).
- The updater now updates itself.
- "Start with Windows" is a normal shortcut in your Startup folder. The updater has version details and isn't stripped, to make antivirus false alarms less likely.
- Crafting panel: wider, long rows wrap onto two lines, and hovering a row shows everything: what to do first (bank, vendor reagents), the spare mat it uses, sell price after the AH cut and deposit, mat cost, profit, demand and how old the prices are.

## 1.0.0
- First public release.
- Cleaner window: a "What to do now" box on every tab, foldable sections, rows with icons and colour tags, details on hover.
- "How to use" page on first open (`/cc help`).
- Built-in auction house panel: price scan for your professions, buy missing mats, post your sell list. TSM and Auctionator are optional.
- Learns what sells for you from your auction mail.
- Bank deposit / withdraw, vendor reagent buying, crafting panel with skill-up and gold-making crafts.
- Profit counts the 5% AH cut and the deposit you lose when an auction expires.
