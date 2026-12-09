# Conservative BoE routing: sources and coverage

## Approved behavior

The final user direction replaces the unpublished price prototype. All confirmed eligible unbound/BoE gear goes to the own capable enchanter preview regardless of price, possible materials or auction expirations. A capable current character keeps it to disenchant here. An own enchanter who is not capable retains priority; gear waits rather than going to a friend. Held, bound/locked, profession-protected and unknown eligibility items remain safe.

The user explicitly accepted conservative missing-data handling: uncertain outputs, eligibility or capabilities must not be guessed. This is no longer a publication blocker for own routing. No 95% value engine, 3g exception or auction-failure gear-mail trigger remains. Non-gear commodity expiration policies remain intact.

Gear always requires a mailbox preview. Individual x/+ vetoes persist by client item GUID, conservatively by item ID if no stable copy API exists. Unknown/unbound gear is shown with a blocked reason. Copy identity, vetoes, holds and recipients are rechecked by the actual attachment/send queue. Replanning cannot restore vetoed gear or mark it for automatic AH/vendor sale.

## Friend routing and honest limits

**Trusted production possible-output mappings: 0 items. Actual friend gear shipments remain deferred in 1.0.68.** This is a deliberate consequence of the accepted caution policy, not a claim that the game has no disenchant outcomes. Own routing has no output-data dependency.

The friend path is implemented for future provenance-backed complete per-item possible output sets. Each possible material must have a positive current shortfall sufficient for its conservative maximum quantity; no guaranteed random outcome is promised. Current needs come from known orange/yellow/green Enchanting recipes in a skill-matched profession snapshot under 48 hours old, with a maximum three-craft batch per material, minus account-owned materials and known potential materials in owned gear. Capped, stale or mismatched snapshots publish no new needs. It never uses future guide/whole-route wishes or profit-craft suggestions.

A separate timestamped E message shares these current needs and skill through the existing opt-in guild/group sharing protocol. Old W wish lists cannot enable gear routing. Recipients must pass existing full-name, skip, friend settings, typed-name and freshness rules and have enough skill for the item. No typed name bypasses own priority or safety checks. Direct material mail, prior planned gear and successful gear-mail maximum reservations reduce the available need. Known outgoing friend reservations are retained for seven days, conservatively risking under-supply; offline inventories and other senders are not globally synchronized, so this cannot promise perfect cross-player oversupply prevention.

`disenchant_outputs.json` is deliberately empty. To extend it, add an eligible item record with `verified_forever: true`, `complete: true`, `reviewed`, `sources`, and `materials: [[itemID, verifiedMaximumQuantity], ...]`. Source evidence must establish the complete possible-output set and safe quantity bounds for that actual Forever item, not just a Classic bracket or sample count. The generator rejects records without review/provenance fields. No observation sampler or required third-party addon was added.

## Client eligibility snapshot

Source: [wago.tools](https://wago.tools), Forever build **1.60.1.71309**, fetched 2026-12-09. URLs and SHA-256 for `Item.csv`, `ItemSparse.csv`, `ItemDisenchantLoot.csv` are recorded in `disenchant_items.json`.

All weapon/armor records at quality 2 or higher were inventoried, without profession, guide or recipe filtering. Classification counts from the available records:

| Classification | Items |
|---|---:|
| Unbound/BoE, client bracket, no exclusion/special-loot flag | 1,140 |
| Binding outside unbound/BoE | 2,419 |
| NO_DISENCHANT flag | 1,618 |
| Special loot table flag | 30 |
| No matching client disenchant bracket | 32 |

The 54 client bracket records cover weapon/armor uncommon and rare ilvl 5â€“99 and epic ilvl 40â€“99. All currently have `SkillRequired=0`; routing still requires known Enchanting >=1. The generator retains each item's required skill, so capability is not hardcoded from quality/color. Items absent from the snapshot or with mismatched live class/quality/ilvl are protected. This is **available dataset coverage, not a full game census**. For example, Barbed Club 15222 is absent from this client `ItemSparse` snapshot despite having a public Forever item page.

Client data verifies bracket/flags/skill, **not random material outcomes**: the latter are server-side. Special-loot and no-bracket records need separate verified mechanics and remain outside automation.

Reproduce generated Lua offline:

```sh
python tools/gen/disenchant.py
python tools/test/run.py
```

To refresh the pinned snapshot, download the three CSV URLs in the JSON provenance to a review directory, then run `python tools/gen/disenchant.py --refresh path/to/csv-directory`. Review flags, counts and build before accepting any changed generated data. No installed addon or saved variables are read.

## Bounded source review

The prior expected-value investigation is preserved in the local backup checkpoint, not enabled in the addon. For the final material-tier design the sources were checked again on 2026-12-09:

- [WoW-Professions Forever guide](https://www.wow-professions.com/forever/disenchanting-guide) documents skill 1 capability and a broad material table keyed by required equip level, not item level. Its generic rare-to-shard rule conflicts with changed low-level Forever rarity data elsewhere; it is insufficient for automatic complete per-item output sets.
- [BootyBayBroker Forever evidence table](https://bootybaybroker.com/forever/crafting/disenchant) labels broad ranges observed or inferred, including low-level rare exceptions and the Greater Magic Essence weapon correction. Independent source/sample provenance is not established sufficiently to generalize to every item. Inferred records are not imported.
- [ForeverDB disenchanting](https://foreverdb.net/disenchanting) distinguishes Classic data from player-recorded Forever data, but its purportedly observed single-material armor 5–15, 46–50 and 61+ rows conflict with other tables and do not establish a complete per-item possibility set. They are not imported.
- [Azeroth DB Greater Magic Essence](https://azeroth.wiki/forever/items/greater-magic-essence) and [Illusion Dust](https://azeroth.wiki/forever/items/illusion-dust) give tier hints without sufficient complete per-item provenance. They are not used to guess friend shipments.
- [EnchantQuex README at db2ee05](https://github.com/Zorgie/EnchantQuex/blob/db2ee050175f6d67155d4f4e53b2dcd74921c832/README.md) warns that Wowhead Forever reuses Classic observations with changed Forever item rarity/level metadata. Thus a large sample on a Forever-branded page alone is not validation. Wowhead XML/tooltip endpoints returned metadata but no usable complete outcome distribution.
- DisenchantForever and ProfessionsForever explicitly use Classic server yield tables. DisenchantBuddy has Forever corrections but conflicting ranges. CraftShuffle reports limited live casts and starts from Classic estimates; it does not establish complete global output coverage. No proprietary implementation was copied.
- The earlier MaxDPS per-item audit found sample/coverage/completeness fields but could not verify independent Forever outcome provenance. No audit records were imported. No installed addons or saved variables were read, and TSM/Auctionator are not required.

## Verification and activation

`tools/test/t83.py` uses real routing/planning/dialog/queue code under fake WoW APIs. Synthetic complete output records exercise the otherwise deferred friend path and are never packaged as production data. `python tools/test/run.py` runs all 16 regression scripts; generated Lua is checked against the snapshot generator. No in-game testing is claimed.

1.0.68 adds `DisenchantData.lua` and `Disenchant.lua` to the TOC: **a full game restart is required after updating**, because `/reload` cannot discover those new files. No local AddOns installation is performed. In-game checks remain: mailbox x/+ preview and actual one-mail delivery, current/alt routing, bank deposit/withdraw/clear-out and unknown-item reasons; current-need sharing can be checked between two updated clients. Actual friend gear delivery stays deferred until trusted output records exist.
