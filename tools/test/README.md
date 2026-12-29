# CowCraft regression checks

From the repository root, using Python 3.12:

```sh
python -m pip install -r tools/test/requirements.txt
python tools/test/run.py
python tools/test/check_mutations.py
```

The runner discovers `t[0-9]*.py`, runs each in an isolated process, and exits nonzero on any failure. Each process has a 60-second timeout. The harness loads the real TOC in order under Lupa's Lua 5.1 runtime. It supplies fake WoW APIs and synthetic character data; these are not in-game tests. The mutation check is optional and works only in temporary copies: it verifies nonzero runner exits for an empty-bank regression, swallowed mail failure, and a held item wrongly withdrawn for sale.

## Coverage

- t72/b: route selection and material demand; t72c: guide/UI smoke; t72d: guide data invariants; t72e: command/planner smoke that propagates errors.
- t73: visible toolbar buttons stay within bounds and do not overlap.
- t74: friend-request resend, whisper throttling, and in-transit quantities.
- t75: mailbox purchases reduce missing quantities by item ID, preserve other items, support removal, and reconcile complete/truncated/fresh inbox states. No row-order snapshots.
- t76: profession step settings, limits, legacy settings and bank/AH display agreement.
- t77: every tested withdrawal marked for sale has an AH or vendor destination; at least one sale withdrawal must be exercised.
- t78: safety planner failure blocks post/vendor/mail/bank/buy previews; SellPlan restores temporary mail state and propagates failure; empty success, diagnostics privacy, warning deduplication and recovery.
- t79: account bank capability/access matrix and ownership after clearing readable empty storage.
- t80: recipe/scroll/lockbox/crate priorities, typed recipients, vendor reagent exclusion, crate bundle reservations and stable-inventory refresh behavior.
- t81: actual Post/Mail panels disable actions on error and recover to ordinary empty messages; buy-panel failures do not show false success or repeatedly warn when the full-route calculation succeeds.
- t82: every input recipe source formats successfully; all quest-linked sources handle both/unknown factions, missing quests/coordinates, pickup versus turn-in, special trainer unlocks, guide Hold-it text and pin maps. Verifies the coverage inventory and byte-for-byte quest data regeneration. See [coverage gaps and provenance](../gen/QUEST-COVERAGE.md).
- t94: a Waylaid Crate routed to an own alt (holding or making the bundle) keeps the mail plan working; diagnostics show a safe error kind and never data text.
- t100: with a controlled clock, repeated recipe-list updates on an idle open window cause no replanning, redraw or second read of fixed recipe data; skill-ups and new recipes are still seen promptly; a 40-craft run replans at most every 10 seconds while row counts follow; closing the window mid-scan keeps the saved recipes.
- t102: vials other characters need for leveling never grey out a Make gold recipe, the button click starts the craft, those vials are still never sold or mailed, and holds and needed herbs stay protected with a tooltip naming who they are for.
- t103: faction and cross-faction auction houses: auctioneer/deposit/town detection and remembered picks, separate prices and sales, invoice-cut classification without double counting older mail, separate sharing with old-version messages intact, Auctionator's mixed list, tooltip lines and costs.
- t104: mats for a recipe the character skipped long ago, one that is grey or far ahead, or one only "worth it" at an asking price nobody pays are sold instead of held; a skill-up recipe within 50 points still holds, and so does a proven money recipe, which is named first on the Sell tab; `/cc holdfor` modes and the hold list work; Clear out gives a reason for every material that stays.

- t105: at 300 the Guide tab becomes the end-game guide: learned gold crafts, recipes to get only with a known source, within skill and with proof of sales, doubtful ones apart, guide picks reproduced from their input, every crafting profession drawn for both factions, gathering by price; 299 still shows the leveling guide, bank plans don't change, and only maxed professions add recipe prices to a scan.

## Release gating

`tests.yml` runs on PRs and pushes to main and is reusable. `release.yml` calls that same workflow with `needs: tests` on its release job. This covers manual releases too. GitHub branch protection is a separate repository setting and has not been changed. These workflows have been reviewed locally; GitHub-hosted execution awaits a push/PR. Publication must be verified from the release workflow result.

## Account-bank capability and remaining live checks

The original `next(t)` guard reproducibly retains old counts after a synthetic supported bank is emptied. Empty counts are now accepted only with positive readable slot counts and `C_Bank.CanUseBank(Enum.BankType.Account) == true`. Explicit denial, an API error, zero slots, or a closed bank preserves the last good snapshot. Clients without that predicate retain legacy positive-content scans, but ambiguous empty scans cannot erase saved ownership.

API presence is not proof that Forever enables the feature. [The API reference](https://warcraft.wiki.gg/wiki/API:C_Bank.CanUseBank) documents the access predicate; [current reporting](https://www.pcgamer.com/games/world-of-warcraft/why-alts-are-part-of-world-of-warcraft-forevers-core-progression-plans/) describes account-wide banks as a possible future Forever feature. This is a defensive fix for supported clients, not a claim of an in-game Forever reproduction. No live API query was run on the installed client.

Recommended checks on the actual client after installing:

1. Bank Deposit, Deposit all, Withdraw and Clear out previews match Mail mats, AH Post and vendor choices, including the reported Silk Cloth setup; bank idle refresh remains smooth.
2. Typed names and own-character priorities, unknown/insufficient typed lockbox skill, recipes, mage scrolls, crate bundles, held items, friends and vendor reagents behave as expected.
3. Post/Mail/vendor failure messages, disabled buttons, `/cc diagnostics` selection/copy and recovery display correctly with real frames (fault injection only in a private development environment).
4. Confirm whether the client actually supports an account bank. If enabled, remove its final stack and verify ownership drops; close/switch the bank and verify good counts are retained. If unavailable, record that rather than describing a live reproduction.
5. Verify optional TSM/Auctionator prices, buy rechecks and profession advice on real data.

The user authorizes pushing and releasing CowCraft updates after the relevant automatic checks pass. Keep TOC/Version.lua/changelog versions consistent and report any remaining live checks clearly. Installing either new module in 1.0.66 requires a full game restart.

## Module boundary

`Planner.lua` loads after Core and provides safe planner boundaries and session-only diagnostics. `Disposition.lua` loads immediately before Mail and installs the existing `ns.*Verdict`, `ns.CrateVerdicts` and `ns.SellPlan` interfaces through `InitDisposition`. Mail supplies its existing naming/settings/friend adapters once during loading. Mail still owns recipients, communication, attachment preparation and sending; Bank/Post/vendor still call the same public decision functions. This bounded extraction retains the SellPlan-to-PlanMail dependency instead of rewriting the material-priority algorithm. Both new files are tracked by Version.lua.

## Conservative BoE routing (t83)

`t83.py` checks the real own-first verdict, current skill-up demand and friend-message decoder, real mail/bank/AH/vendor planners, and actual dialog row clicks followed by the attachment/send queue. It verifies veto persistence across refresh, changed-selection queue rejection, per-copy identity, current/alt/incapable/unknown recipients, binding/locks/holds, no price/strike dependency, stale/unknown friend data, synthetic complete output reservations, and generated data reproduction. Synthetic friend mappings are test fixtures only; production has zero trusted output records and defers friend shipments. These are mocked Lua 5.1 checks, not in-game testing.

### Offline whisper transport (t84)

Uses a controlled timer and simulated WoW events with the real needs/recipe and price serializers. A substantial synthetic account produces 71 offline sends over 71 simulated seconds on 1.0.68; 1.0.69 stops after the first failure. Checks exact full names (including Forever hyphen/space aliases), same-first-name isolation, localized/positional/missing formats, recipient cooldown without automatic retry, cross-prefix cancellation, other peers/broadcasts, one-second rate, new-Q recovery, duplicate-Q throttling, stale/fresh offline rosters, missing/broken APIs, synchronous send exceptions and complete 400-item price transfers. Existing t74/t83 retain request in-transit and current-need/reservation coverage. These are mocked API tests, not live game tests.

The shared transport lives in existing Core.lua; Mail.lua, Scan.lua and Version.lua retain their existing protocol formats. It listens to system errors without filtering them, correlates exact recent CowCraft whisper recipients (ten-second window), purges that peer's unsent packets and rejects new traffic for 60 seconds unless a new peer handshake arrives. No packet retry timer, persisted connectivity assumption, saved-data deletion or diagnostic character log is added. Client roster API availability and localized error delivery still need a real Forever check; guarded absent APIs fall back to the system-error path.

### Profession preferences and alternative-route donations (t85)

Historical fixtures now explicitly select Tested per profession in harness.py so existing planner regressions retain their original inputs. t85 clears those explicit choices and checks the production Easiest default for all 12 supported professions, legacy global values, independent character/profession choices, actual Route button and slash commands, target-character BuyList/BuildDemand, and a reload of every addon module against the synthetic saved database. Both-route donation tests use synthetic complete guides with unique/overlapping materials, missing alternatives, intermediate-versus-direct materials, multiple characters/professions, shared stock allocation, actual W serialization/decoding, empty-list clearing inside the throttle, real FriendNeed/PlanMail in-transit accounting and typed/disabled/stale safeguards. Reserve-only stock is checked through Analyze, mail, sell/AH/vendor, bank clear-out and current-step withdrawal. t83 retains the separate current Enchanting and synthetic friend BoE safety tests. All APIs/data here are mocked; no in-game test is claimed.

### Optional selling / bank character (t86)

Exercises real Lua mail, sale, bank and UI functions against synthetic inventory/price/guide data: default disabled, exact known character keys, invalid and incomplete Forever identities, self destination, independent AH/vendor switches, sixty own-route copies plus forty sale copies, both-route maxima, friends/typed recipients, partial vendor quantities, immutable bank candidate inputs, bound/locked/unknown/vendor-reagent/tool/drink/hold/craft and BoE protections, eligible finished products at source and destination, clearing/restoring behavior, Deposit/Deposit all/Withdraw/Clear out and reasons. Actual setup controls and slash command are clicked, followed by item/recipient preview exclusions and the real attachment/send queue. Checks changed holds/demand before attachment and during a split timer, no-free-slot refusal, exact successful partial quantities, successful own mail followed by forty surplus without duplicate reservation, changed actual attachments, and cleanup after a failed prepared planner.

The decision graph is `SellingReserve â†’ raw PostList/VendorSellList â†’ raw SellPlan â†’ base PlanMail`; ordinary sale lists subtract that reservation, while ordinary PlanMail appends its mailable copies after legitimate uses. The destination reuses recorded account recipe-product rules, with the existing conservative gear/DE verdicts. No dataset coverage was expanded. The six mutation checks include duplicate own-stock reservation, source AH suppression and prepared-demand bypass. The outgoing attachment API signature was checked against [GetSendMailItem](https://warcraft.wiki.gg/wiki/API:GetSendMailItem); actual Forever API/client behavior remains a live check.

Live checks after `/reload` from 1.0.70: inspect full-identity setup controls on the real UI, enable each category independently, confirm partial surplus and both types of exclusions at a mailbox, send to an own selling character and sell there, inspect bank/AH/vendor previews and smooth idle refresh. Check binding/API and full-bag error messages on Forever. The setup remains off for accounts that do not configure it; no private saved settings were accessed or changed. All automated checks use mocked APIs, not in-game testing.

### Conversion stock and character readiness (t87)

`t87.py` reproduces the real Easiest Leatherworking skill-175 failure: bank125 Thick +750 Heavy must not withdraw Heavy for the current step; Heavy sufficient for the step must not also withdraw Medium. It checks isolated ten-Thick conversions from Heavy/Medium/Light/scraps, mixed stock, multiple selected steps, intentional whole-stack rounding, competition across characters and batch leftovers (including separate shared-needs groups), plus coloured conversion recipes that must not duplicate guide allocation. Learned/unlearned/missing/insufficient/stale/unavailable records, actual ScanRecipes invalidation/recovery and unchanged-scan broadcast suppression, capable-alt mail attribution, forced AH choices and shared direct-stock reservations are exercised through real Lua consumers. All 22 static chain outputs plus Thick/Rugged upgrades use production recipe ratios with explicitly synthetic learned snapshots; these are dataset coverage checks, not a full-game claim. t85's synthetic chain cases now provide explicit learned snapshots rather than relying on static readiness. Existing t83/t84/t86 preserve Enchanting, offline transport and optional-selling protections. Two added mutation cases reject reversed stock priority and unlearned readiness, bringing the mutation gate to eight failures detected. These tests use mocked APIs, not live WoW.


1.0.73 additions: t88 covers shipped-guide cross-profession stock, safe exports and exact ordinary mail with strict container arguments; t89 covers the native bulk scanner without TSM/Auctionator, observed/shared ages, chunked commits and rollback across scope changes; t90 covers vendor opportunity, target-aware shopping, invoice multiplicity, held/manual intent and conversion protection; t91 invokes real buy/vendor callbacks and Settings recovery. These are mocked Lua 5.1 client tests, not in-game tests.

Installer tests: `cd updater && go test -v ./...` executes the actual installer against isolated fake Forever directories, including invalid packages, digest/path rejection, retained backups, swap/corruption rollback, activation classification and links/junctions. Link tests may skip when the OS denies creation; CI runs Linux and Windows. `python tools/package.py` validates the runtime/version/TOC and `python tools/gen/legacy.py --check` reproduces six pinned legacy outputs without treating historical inputs as fresh upstream evidence.


t92 invokes the real mailbox controls with a large synthetic friend/gear roster, verifies compact summary and complete read-only details/full names, unchanged preview entry and visible failures, then exercises real bank/mail/sale planners for bound/unbound copies and current-vs-alt Enchanting capability. This is not live rendering or a policy certification.


t93 renders the real Tested/Easiest Darnassus guide paths and checks explicit recipe/rank separation, all504 pinned relations across12 professions, faction filters, real nearest sorter, viewed-character rank hint, unknowns and no phantom learned readiness. It checks deterministic trainer generation. Community source relations and mock output are not live trainer offer validation.

The mutation gate now first passes an isolated unmodified baseline with required generator inputs, then detects nine injected regressions, including replacing explicit trainer membership with a rank-cap guess.

- `t95.py`: mailbox tool reasons, every known tool, missing/current/localized profession snapshots, exact copy counts and existing vendor/mail/bank/AH protection policy.
- `t96.py`: shared farming/acquisition service for every catalog input,42/281 and higher-level rankings, missing/old/alt/unknown scans, piecewise skinning versus node/fishing requirements, combat/faction/unknown danger, real UI/slash/pin/choose-character/shopping paths, no inferred learning and deterministic source generation. Mutation gate also proves ignoring combat level fails.
- `t106.py`: greens missing from the client snapshot, own enchanter and friend fallback, value reminder, exclusions, bank/AH/vendor agreement.
- `t107.py`: mats of big gold crafts (Salt Shaker, Arcanite, Mooncloth, learned money recipes) are never vendored, posted, called stale or given to friends; own-character mail, bank reasons, tooltip, Sell tab, releases and price rules.
- `t108.py`: vendor-sold materials stay only for a learned recipe, a guide step, a drink or a fisher's lure, up to two spare stacks; unlearned recipes keep nothing, an alt's stay with the alt's name, holds and Make gold batches are safe.
- `t97.py`: price-independent own BoE holding, current-leveling versus maxed-alt selection, known/unknown outputs, preserved fallback/current retention, stale scans, per-copy safeguards and actual preview/attachment/final send checks. No automatic DE or new friend price policy.

- t98: actual bank controls toggle without action, preserve empty/per-character intent, combine shared materials with distinct step counts, focus native shopping, and reject stale/closed/changed queued withdrawals; every supported profession button.

- t99: faithful five-return modern/independently linked legacy mail API, asynchronous split/attachment/partial-cache lifecycles, first bundle and five-recipient 5+1 split/scroll fixture, manual draft/identity/count/recipient/money guards, bounded events/timeouts, Stop/closure/combat/late-callback isolation, click-required submission and success/failure receipts after cancellation. Prior send fixtures now supply the documented quality return; they no longer imply modern tuple shape can be inferred from truncated fake values. API evidence/limits: [MAIL-CLIENT.md](MAIL-CLIENT.md).
