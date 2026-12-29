# CowCraft

Profession helper for WoW: Forever. Type `/cc` in game; the window opens with a "How to use" page.

1.0.79: /reload from1.0.78 (same filenames/load list).
Confirmed eligible own BoEs go to your enchanter to hold/review regardless of price.
Current learned leveling needs help choose among own alts; unknown yields remain honest.
The capable current enchanter keeps it here. Choose manual sale or disenchant later;
CowCraft never disenchants gear. Per-copy preview/veto and final send guards remain.
1.0.88: gear missing from the client data (most random-enchant drops) mails too. Check its value
first: the preview shows known AH/vendor prices. No own enchanter: greens go to a friend who enchants.

1.0.78: FULL RESTART from1.0.77 (new FarmData.lua and Farm.lua load-list entries).
Click Guide/Mats materials, a shopping Sources button, or use /cc farm <item ID or item link>.
Choose your farming character; Pin sets a recorded source point, Details shows alternatives,
requirements, scan ages and provenance. /cc scan refreshes the logged-in character's stats.
Character level and gathering skill are separate. Old alt data and unknown access/requirements
stay provisional. No movement, combat or gathering automation; no guaranteed fastest/hourly yield.
544 catalog materials inventoried,247 with mapped candidates including inherited unverified leads.
Others show acquisition alternatives or honest gaps. Source/provenance/coverage/licensing:
https://github.com/Yodamoo/CowCraft/blob/main/tools/gen/FARM-SOURCES.md

Updates: run CowCraftUpdater.exe, or download the latest zip from https://github.com/Yodamoo/CowCraft/releases

Credits: leveling routes from Wowhead's WoW: Forever profession guides; rank level requirements from Icy Veins;
recipe sources and material locations from Wowhead and QuestieDB WoW: Forever data. No paid guide content is included.

1.0.73: fully restart WoW after updating from 1.0.72 (new BulkScan and Settings modules).
At the AH, Native snapshot scans asking prices without TSM/Auctionator; server cooldown applies.
Use /cc settings for route/steps, sharing, full-name seller selection and individual recovery.
Current and alternate-route reservations protect safe profit recommendations; manual crafting is deliberate.
Requests persist until fulfilled/canceled. Mail stops if it cannot split the exact reviewed quantity.
Data coverage and historical provenance limits: see tools/gen documentation in the source repository.


### Bank profession selection (1.0.80)

Click a profession to toggle it on/off; the highlight and [+]/[-] text show selection. No items move on selection. Adjust the arrows below each profession, then click **Withdraw selected** and review the combined preview. **Select all** only selects; **Clear out**, **Deposit spare mats** and **Deposit all mats** remain separate actions. Whole stacks may exceed an exact shortfall.

Choices are saved per acting character. Existing choices are preserved; characters without a saved selection begin with all selected. All off means no current work, and disables Withdraw selected until you select again. The selection focuses AH shopping and vendor reagents unless you explicitly choose the AH **For:** override; selecting at the bank clears that override. It does not release account-wide own/friend/future reserves for sale/mail. A changed character, selection, route or step count requires a fresh withdrawal review. /reload activates1.0.80 from1.0.79; no added files.


### Mail preparation and recovery (1.0.81)

After the preview, CowCraft verifies each split stack and actual outgoing attachment before sending. **Preparing** can briefly appear while the client loads item data. It listens for mail/bag updates and waits at most six seconds per preparation stage; a timeout never bypasses safety. A real mismatch names the first slot and expected/actual item IDs/counts. All original needs, holds, recipients and per-copy gear checks still run before submission.

Finish any item drag and empty any existing manual mail draft before Mail mats. Unknown/changed/unexpected attachments are left for you to inspect and clear manually; CowCraft returns only exact verified items it placed itself. Stop cancels unsent preparation, not a mail already submitted to the server. An unresolved submitted mail blocks a new batch until success/failure; if the result remains unresolved, inspect the draft and connection before using /reload. A late confirmed success is counted once and does not restart a canceled batch. When the client requires clicks, use CowCraft's Send button for each ready mail. /reload activates1.0.81 from1.0.80; no added modules.
