# CowCraft

A profession helper for **WoW: Forever**. It guides your profession leveling, keeps track of the mats on all your characters, and tells you what to craft, keep and sell. Type `/cc` in game.

Confirmed eligible own BoEs go to your capable enchanter **to hold and review**, regardless of gold value or missing price data. Current learned leveling needs help choose among own alts; unknown outputs do not block the established own route or promise a material. A capable logged-in enchanter keeps gear locally. Choose whether to sell manually or disenchant later; CowCraft never disenchants it. Gear always previews with per-copy skips. Gear missing from the client data file (most random-enchant drops) is judged by its live item details since 1.0.88. **Check the value first**: the preview shows the AH and vendor price it knows. Without an own enchanter, greens go to a friend who enchants.1.0.79 permits `/reload` from1.0.78 (same loaded files); the earlier1.0.78 full restart remains necessary if it was never done.

Click a material in Guide or Mats for **farms / acquisition sources**, or use `/cc farm <item ID or item link>`. Choose the farming character, compare the shortlist and use **Pin** or **Details**. Advice weighs recorded character level and gathering skill separately; old alt scans, unknown requirements and source leads stay labeled. Native shopping previews also offer Sources. No other addon is required, and CowCraft never travels, fights or gathers for you.

The source inventory covers544 current catalog material IDs;247 have mapped candidates, including inherited unverified leads. Others show recorded vendor, processing, disenchant or quest options, or an explicit gap. Leather research spans ordinary tiers/hides and special skins. These are best-supported character fits, not a measured globally fastest farm or guaranteed yield. [Farming sources and limits](tools/gen/FARM-SOURCES.md), [exact coverage/gaps](tools/gen/FARM-COVERAGE.md). **Fully restart WoW when updating from1.0.77 to1.0.78**, because FarmData.lua and Farm.lua are new loaded files.

## Install (the easy way)

1. Download **[CowCraftUpdater.exe](https://github.com/Yodamoo/CowCraft/releases/latest/download/CowCraftUpdater.exe)** (this link always gives the newest one).
2. Run it. A small CowCraft window opens, finds your WoW: Forever folder, and shows the installed and newest version. Click **Install** (or **Update**).
   - If it can't find WoW, click **Changeâ€¦** and pick your **World of Warcraft** folder. It remembers it.
   - Windows may say "Windows protected your PC" because the program isn't signed. Click **More info**, then **Run anyway**. You only see this the first time.
3. Follow the updater activation message, then type `/cc`. Updating from 1.0.72 to 1.0.73 requires a full game restart for the new Lua files.

The updater validates the exact package and target, stages it under `_forever_\CowCraftBackups`, retains the previous addon there for rollback, and swaps only `Interface\AddOns\CowCraft`. It preserves your game settings and other addons.

### Keep it updated by itself (optional)

At the bottom of the updater window:

- **Keep running in the system tray**: closing the window leaves a little cow icon in the tray, and it checks for a new CowCraft every 6 hours. Click the cow to open it, right-click it to quit.
- **Install updates automatically**: installs new versions by itself and pops up a note. Without it, it just tells you an update is out.
- **Start with Windows**: starts in the tray when you log in. Untick it to turn it off again (it uses your normal Windows startup list, no admin rights needed).

The updater also updates itself when a new version comes out.

"Start with Windows" just puts a **CowCraft Updater** shortcut in your Startup folder (press Win+R, type `shell:startup`). It runs the updater from wherever it is when you tick the box, so keep it somewhere permanent (not a folder you clean out) and tick the box again if you move it.

### If Windows Defender or your antivirus blocks it

The updater is a small, unsigned program made by a guild member, so antivirus sometimes flags it by mistake ("false positive"). The full source code is in this repository and it only talks to GitHub and writes to `AddOns\CowCraft`, retained `_forever_\CowCraftBackups`, its settings file (`%APPDATA%\CowCraftUpdater`) and the Startup shortcut if you ask for one.

- **To allow it:** open **Windows Security â†’ Virus & threat protection â†’ Protection history**, click the CowCraft Updater entry, then **Actions â†’ Allow on device** (or **Restore**). Download it again if it was deleted.
- **To help get it unflagged for everyone:** submit it to Microsoft as a false positive at [microsoft.com/wdsi/filesubmission](https://www.microsoft.com/en-us/wdsi/filesubmission): choose **Home customer**, upload `CowCraftUpdater.exe`, pick **Incorrectly detected as malware/malicious**, and enter the detection name shown in Protection history. Microsoft usually clears it within a few days.
- **Or skip the updater:** install by hand with the zip (below).

**Manual install:** download `CowCraft-x.y.z.zip` from Releases and unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so that you end up with `AddOns\CowCraft\CowCraft.toc`.

## First time in game

Log in each character once, open their bank once, and open each profession window once, so CowCraft can see your skills, recipes and mats. The window opens with a **How to use** page that explains everything.

## Native scanning and safe decisions

At the AH, **Native snapshot** collects general asking prices without TSM or Auctionator. Progress and Cancel are visible; the server limits requests to about once per 15 minutes. Unsupported/busy clients retain targeted scans. Empty or incomplete results never make an old price look freshly observed. Prices are scoped to realm, faction and client ruleset. Older unscoped price history is retained but not used; rescan, and update friends' addons to exchange scoped prices.

Buy and Post use live item checks because snapshot prices can change. Unknown demand stays unknown: one snapshot cannot prove sell-through or regional demand. Optional TSM data enriches estimates; optional Auctionator shopping export uses the same selected plan. TSM item imports cannot enforce quantities, so fully or partly reserved item IDs are omitted conservatively; review your TSM operations yourself.

Open **Settings / Recovery** from the persistent context row or `/cc settings`. It exposes existing routes, selected steps, sharing, seller switches, holds, exclusions and layout recovery without resetting preferences. Seller selection shows full known own names; auction and vendor switches remain independent and OFF by default. Requests persist until fulfilled or canceled; their age is separate from snapshot freshness, and Refresh resends current needs.

Current/next needs and future or alternate-route reserves stay distinct. **Free here** means unreserved physical copies on the acting character, after mail reservations and holds; bank and in-transit quantities are separate. Make gold shows safe quantities and estimated gain after modeled disposal costs; it does not silently spend held or reserved stock. Manual crafting remains a deliberate action. Ordinary mail stops for review if it cannot split the exact safe quantity. Easiest is a fixed craft-count guide, not a guarantee of cheapest cost, available recipes or minimum travel.

## What it does

- **Overview**: every character's professions, skill and what to do next.
- **Guide**: the step you're on, the mats it needs (counted across all characters), recipes to get and where, and a shopping list to 300. Once a profession is maxed it turns into an end-game guide: what makes gold with the recipes you know, which recipes to get for gold or for raids and where, and for gatherers what sells best.
- **Mats to keep**: what your characters still need for leveling, so you don't sell it by mistake.
- **Sell / AH**: spare mats, sorted into craft-into-something-worth-more, sell, hold for a recipe, or vendor.
- **Crafting panel** next to the profession window: one-click crafts for skill-ups and gold.
- **Bank panel**: deposit spare mats, withdraw what you need now.
- **Vendor button**: buys vials, spices, thread and so on, never more than your other mats can use. "Sell spare" also sells vendor-bought materials none of your characters has a learned recipe or guide step for, and anything past two spare stacks of the rest.
- **Auction house panel**: price scan for your professions only, buy missing mats, post your sell list (one click per buy or post, as Blizzard requires). Learns what actually sells for you from your auction mail.
- Works on its own. **TradeSkillMaster** and **Auctionator** are used as extra price sources if you have them.

## Commands

### Optional selling / bank character

Leave this unconfigured to keep the usual behavior. For an account that uses a selling alt, open **Sell / AH â†’ Optional selling / bank character**, **mailbox â†’ Recipients â†’ Optional selling / bank character**, or `/cc selling`. Log in the desired character once first. Click **Choose next own character** until its full name and saved identity appear, then enable **Auction-sale items**, **Vendor-sale items**, or both. These switches are independent and start off. **Clear / disable both** removes the destination; switching off one category restores its normal local sale behavior.

At the mailbox, click **Mail mats**. Selling mail always shows a preview, even if ordinary mail confirmation is off. Use **x** on an item to exclude that selling item, or on the selling-character row to exclude the recipient; **+** restores exclusions. Exclusions keep the reserved surplus safe from source-character automatic sales. Nothing sends outside this user-triggered workflow. A partial stack needs a free bag slot; otherwise mailing stops rather than sending reserved crafting materials.

Only items already eligible for CowCraft's conservative AH or vendor sale decisions can go there. This includes eligible finished products; green/blue/epic gear with uncertain or disenchant use stays protected. Both guide routes, own/alts' leveling, typed recipients, friends, profit crafts, special-item verdicts, holds, tools, drinks, binding and unknown data retain their protections. The destination can sell eligible received recipe products using the account's recorded recipes, and never mails surplus to itself. Deposit leaves selling surplus ready for mail; Deposit all still deliberately banks materials, and Withdraw/Clear out identify eligible bank surplus for mailing. Bank movement uses whole stacks, while mail sends only the surplus quantity. The setting is local to your account and is never advertised as a friend's target.

Version 1.0.71 needs `/reload` when updating from 1.0.70: the runtime file set and TOC load order are unchanged. Live Forever UI/mailbox behavior still needs an in-game check.

`/cc` opens the window. `/cc help`, `/cc guide`, `/cc mats`, `/cc sell` open a tab.
`/cc filter on|off`, `/cc hold [item] 40`, `/cc unhold [item]`, `/cc holdfor soon|all|none`, `/cc goldmats on|off|[item]`, `/cc cap 150`, `/cc floor 70`, `/cc duration 24`, `/cc scanage 60`, `/cc transmute`, `/cc tooltip`.

`/cc diagnostics` opens a selectable, copyable report for current planning failures. Try `/reload` and repeat the action first. Reports contain addon version and source locations; raw error text, inventories and character names are excluded.

`/cc perf` lists how often CowCraft did its heavy work since login and how long the longest one took.


## Development checks

Run `python -m pip install -r tools/test/requirements.txt`, then `python tools/test/run.py` from the repository root. See [test coverage and live checks](tools/test/README.md). Pull requests run this suite, and the release workflow requires it to pass before building or publishing.

Quest recipe sources show pickup pins, detailed turn-ins and prerequisite notes across professions, including recipes outside guides. See the [source pipeline](tools/gen/QUEST-SOURCES.md) and [coverage report](tools/gen/QUEST-COVERAGE.md) for provenance and unresolved data. Examples of requested recipe/profession changes apply across all professions and recipes; report dataset gaps rather than assuming an example limits scope.

## Credits and data

- Leveling routes: [Wowhead](https://www.wowhead.com/forever) WoW: Forever "Tried & Tested" profession leveling guides and profession overviews.
- Rank level requirements: [Icy Veins](https://www.icy-veins.com/).
- Recipe sources, vendors, and where materials drop: [Wowhead](https://www.wowhead.com/forever) and [QuestieDB](https://github.com/Questie/Questie) WoW: Forever data.
- No paid guide content is included.

Made by the Cow Tippers guild.

## BoE gear for own-enchanter review

Mail mats offers eligible unbound gear to your own capable enchanter first, regardless of prices, auction failures or material tier. A capable current character keeps it here for review and chooses manual sale or disenchant later. Fresh current learned leveling needs help choose among own alts; unknown outputs never become a new routing gate or a material promise, and the broader capable-own fallback remains. An incapable own enchanter keeps priority over friends; the gear waits safely. Held, bound, locked, protected or uncertain items are never automatically sold or mailed through this path.

Gear always has a mailbox confirmation preview. Use **x** on a gear row to veto that copy, **+** to restore it; the choice persists across refreshes. Stable client item GUIDs track individual copies. If that API is unavailable, a veto conservatively protects every copy of that item instead. Hover the row for its full reason. The actual queue rechecks selection, copy identity and recipient before sending. Existing non-gear rows still let you untick an entire recipient.

Friends additionally need a fresh, separate list of materials for their currently known Enchanting recipes that can give skill, and complete trustworthy possible-output data for the gear. Ordinary whole-route wish lists do not qualify. Every possible result must be needed, with maximum-output reservations against direct materials, earlier gear and known mail in transit. There are zero trusted production output mappings, so blues and epics do not go to friends yet. Since 1.0.88 **greens** go to a sharing friend with Enchanting (still leveling first, then highest skill) when you have no enchanter of your own; the preview says it gives the item away. Own routing does not need output data. The user explicitly approved keeping uncertain items safe while better Forever evidence becomes available.

The generated client eligibility snapshot has 1,140 positive unbound/BoE records, not every item in the game. Unlisted weapons and armor (green to epic, in a client disenchant bracket, not flagged, not shirts/tabards/fishing poles) are eligible from live item details. Metadata that has not loaded stays protected. See [disenchant sources and coverage](tools/gen/DISENCHANT-SOURCES.md). The earlier1.0.68 update needed a full restart for new files.1.0.79 permits /reload from1.0.78 (same runtime file list); older required restarts remain if never done. Authorized published artifacts are automatically installed after verification with retained rollback backups, without controlling WoW.

### Profession routes and material donations

The Guide route is saved separately for each profession on each character. Unset choices now default to Easiest, including existing characters: the old character-wide setting is retired rather than copied into every profession. Valid saved profession choices persist across reloads. Professions without an Easiest guide use their available guide. Change one with the Route button or `/cc route easiest|tested <profession> [character]` (for example, `/cc route tested First Aid`). The command can use the displayed Guide profession when the target character matches; otherwise specify the profession if more than one can be chosen.

Guide shopping and current-step planning follow the chosen route. Donations from friends support **both** available guides within the existing material tier/skill horizons: unique materials are included and overlapping quantities use the larger requirement, not the sum of two complete routes. Different professions/characters still need separate materials. Intermediate crafts are resolved before comparing alternatives; owned stock is deducted once and the sender's mail ledger is deducted once across eligible professions. A route edit refreshes shared needs; empty lists remove obsolete wishes. Existing friend freshness, typed-recipient, opt-out, own-character priority and transport limits apply.

Alternative-route materials are reserve stock on the receiving account: bank clear-out, selling and mail-away protect them, while current-step withdrawal and shopping stay on the selected guide. Current Enchanting skill-up needs and friend BoE eligibility remain separate and conservative; combined guide wishes never satisfy that gear gate. This uses the existing guide datasets and does not add missing guides or claim full-game recipe coverage.

### Conversion readiness and current-step stock

CowCraft allocates finished materials and intermediate stock to selected/current steps before future reserve demand. A shared budget prevents separate recipes, professions or characters from spending the same stock twice. Conversion batches can share leftover output with the next use. The separate skill-up planner does not add the same selected-guide conversions a second time; unrelated skill-up/profit jobs can still cause their own legitimate withdrawals. Bank movements still take whole stacks, so a final stack can exceed the exact shortfall. Conversion chains remain bounded to four links and do not automatically craft anything.

A conversion is ready only when the actual character has that profession and a usable learned recipe scan. Recorded trainer requirements are checked; an unspecified catalog source does not override a current learned scan (for example, the starting Light Leather conversion). Missing profession records, explicit unlearned recipes, unavailable scans, or snapshots taken at a higher skill do not establish readiness. Open each relevant character's profession window and use `/cc scan`; train missing conversions, then rescan. A ready window returning no readable recipes invalidates readiness while retaining its old material data as reserve until a successful scan. Actual recipe/skill/difficulty changes refresh shared needs through the coalesced transport; unchanged scans do not repeatedly broadcast.

A capable alt can receive precursor materials for conversion, attributed to that alt; these are not presented as local current withdrawals or local make-it-yourself AH alternatives. If nobody has a verified learned conversion, available catalog/scanned inputs remain protected reserve stock, with scan/train guidance. Such unknown precursor forecasts are excluded from shared donation requests; the directly needed finished material can still be requested or bought. Missing recipes outside the existing catalog cannot have their inputs inferred. The current Enchanting skill-up/BoE gate stays separate from broad guide wishes, and the optional selling character still receives only verified surplus after protected allocations.


### Mailbox and bound gear (1.0.74)

The mailbox summary stays short; **Details** shows full names, friend snapshots/requests and individual keep reasons. Mail mats retains its preview, per-copy gear exclusions and exact final revalidation. Bound equipment is not ordinary profession banking stock on a non-enchanter, even if an alt enchants. Unknown/held equipment remains safe. A verified copy usable by the current enchanter can stay for local disenchanting. Gear is never automatically declared unwanted merely because it is bound: manually review and right-click the copy at Blizzard's vendor window if you choose to sell it.

[POLICY-REVIEW.md](POLICY-REVIEW.md) records the source-based Blizzard rules review and limits. CowCraft is not Blizzard-certified; exposed APIs and passing tests cannot guarantee account safety. Its native bank/vendor/mail batching is initiated by you at the relevant open window; AH purchases/posts and crafting retain their player controls. The review found no layer hopping, unlocker, simulated input or game-memory access. Existing sharing is optional in Settings; needs/price sharing defaults are ON and exchange character/profession/material information with peers, not just local UI state. No personal SavedVariables were inspected for this review.


### Recipe teachers versus profession ranks (1.0.75)

Guide and recipe-source hints now use explicit recorded recipe-to-NPC relations. A trainer's title or highest trainable rank does not prove it teaches every recipe below that cap. Since 1.0.83 ranks come from a reviewed table (tools/gen/trainer_tiers.json): a trainer's title is one rank above what it teaches, and a recipe only names trainers who teach its rank. Known faction filters precede nearest-source sorting; unknown faction alternatives are labeled. Exact missing sources stay unverified without invented trainers or pins. Source hints do not imply your character has learned a recipe: open that character's profession window and scan it as before.

For the reported Darnassus case, Telonis is recorded for Expert rank/earlier recipes, while Nightscape Pants and Boots have different recorded teachers. These are community Forever snapshot records, not live-offer verification; trainer filters, level, rank, quests and specialization can matter. [Trainer provenance](tools/gen/TRAINER-SOURCES.md) and [coverage](tools/gen/TRAINER-COVERAGE.md) document all12 supported professions and the current catalog limits. Mailbox, bound gear and earlier safety behavior are preserved.


### Bank profession selection (1.0.80)

Click a profession to toggle it on/off; the highlight and [+]/[-] text show selection. No items move on selection. Adjust the arrows below each profession, then click **Withdraw selected** and review the combined preview. **Select all** only selects; **Clear out**, **Deposit spare mats** and **Deposit all mats** remain separate actions. Whole stacks may exceed an exact shortfall.

Choices are saved per acting character. Existing choices are preserved; characters without a saved selection begin with all selected. All off means no current work, and disables Withdraw selected until you select again. The selection focuses AH shopping and vendor reagents unless you explicitly choose the AH **For:** override; selecting at the bank clears that override. It does not release account-wide own/friend/future reserves for sale/mail. A changed character, selection, route or step count requires a fresh withdrawal review. /reload activates1.0.80 from1.0.79; no added files.


### Mail preparation and recovery (1.0.81)

After the preview, CowCraft verifies each split stack and actual outgoing attachment before sending. **Preparing** can briefly appear while the client loads item data. It listens for mail/bag updates and waits at most six seconds per preparation stage; a timeout never bypasses safety. A real mismatch names the first slot and expected/actual item IDs/counts. All original needs, holds, recipients and per-copy gear checks still run before submission.

Finish any item drag and empty any existing manual mail draft before Mail mats. Unknown/changed/unexpected attachments are left for you to inspect and clear manually; CowCraft returns only exact verified items it placed itself. Stop cancels unsent preparation, not a mail already submitted to the server. An unresolved submitted mail blocks a new batch until success/failure; if the result remains unresolved, inspect the draft and connection before using /reload. A late confirmed success is counted once and does not restart a canceled batch. When the client requires clicks, use CowCraft's Send button for each ready mail. /reload activates1.0.81 from1.0.80; no added modules.
