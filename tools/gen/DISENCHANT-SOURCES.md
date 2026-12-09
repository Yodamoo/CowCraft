# Disenchant draft: publication blocked

The requested global feature is **not complete**. The shared routing/value engine and mocked cross-panel tests are local work for review. There are **zero approved production yield records**, deliberately. Do not publish this draft as a completed 95% disenchant-value feature. Both version declarations remain 1.0.67. The coordinator requested a publication hold pending adequate data or explicit acceptance of reduced scope.

## Rules implemented in the draft

- Compare the expected material replacement value, less 30 copper postage per mailed item, against 95% of the better of vendor proceeds and net AH proceeds. Current-character disenchanting pays no postage. Materials are intended for use, so they have no selling cut; intact AH value uses CowCraft's cut/deposit-risk calculation.
- Require fresh (under 48 hours), positive, non-risky prices. CowCraft scans, shared scans and Auctionator may qualify; untimed TSM prices alone do not. Apply existing `PriceRisk` checks, including thin listings and price jumps. Unknown AH value cannot be replaced by zero to declare an item cheap.
- Two or more recorded auction expirations since the last recorded sale independently bypass the DE value test **below 3g realistic net intact value**. At or above 3g, continue intact selling if materials are below 95% or unknown. Subsequent expirations do not force vendor selling. A sale resets expiration counting.
- Use only own sufficiently skilled enchanters. Prefer a capable current character; otherwise highest known skill. Holds, bound/locked copies, tools, missing recipient capability and unknown eligibility stay safe. Material typed recipients and friend requests cannot redirect this special gear path.
- `DisenchantVerdict` supplies mail, SellPlan, posting/vendor protections, bank deposit/withdraw/clear-out, gear advice and tooltips. No planner calls `Changed` or starts a recursive refresh. Deposit all can intentionally bank snapshot gear; normal Deposit leaves mail/current DE gear on hand and banks waiting gear. All/Enchanting withdrawal and Clear out retrieve gear only for a verified shared action.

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

The 54 client bracket records cover weapon/armor uncommon and rare ilvl 5–99 and epic ilvl 40–99. All currently have `SkillRequired=0`; routing still requires known Enchanting >=1. The generator retains each item's required skill, so capability is not hardcoded from quality/color. Items absent from the snapshot or with mismatched live class/quality/ilvl are protected. This is **available dataset coverage, not a full game census**. For example, Barbed Club 15222 is absent from this client `ItemSparse` snapshot despite having a public Forever item page.

Client data verifies bracket/flags/skill, **not random material outcomes**: the latter are server-side. Special-loot and no-bracket records need separate verified mechanics and remain outside automation.

Reproduce generated Lua offline:

```sh
python tools/gen/disenchant.py
python tools/test/run.py
```

To refresh the pinned snapshot, download the three CSV URLs in the JSON provenance to a review directory, then run `python tools/gen/disenchant.py --refresh path/to/csv-directory`. Review flags, counts and build before accepting any changed generated data. No installed addon or saved variables are read.

## Yield-source investigation and blocker

1. [DisenchantForever](https://github.com/APGM82/DisenchantForever/tree/97276233877110f4c6022e8ff9fb8b5e2efc0d1f) identifies client bracket/flag sources, but explicitly uses vmangos/Classic 1.12 for yields and marks the new rare 5–15 bracket unconfirmed. Its documentation confirms server outcomes are absent from the client data. Not sufficient as verified Forever outcomes.
2. [DisenchantBuddy](https://github.com/BreakBB/DisenchantBuddy/tree/afd4550fb72a47b1c191dd93173497e923311f69) includes a Forever weapons correction but differs from other Forever sources at weapon 26–30, high-level dust quantities, and rare crystal probabilities. No blanket adoption of its Classic tables.
3. [CraftShuffle](https://github.com/Vystery/CraftShuffle/tree/bfdb31a5544c24e6dfa35227d2732266ad9f2821) explicitly starts from vanilla estimates and learns local outcomes. Its source reports 71 Forever casts supporting uncommon armor 21–25 and reports own casts supporting a weapon 26–30 essence correction. Those two bands represent at most 58 of the 1,140 snapshot items before off-hand/other exceptions. This is too narrow and insufficient for the requested global feature; neither band is shipped as approved data. No proprietary implementation was copied.
4. [ProfessionsForever](https://github.com/ProfessionsForever/Professions_Forever) generates its tables from cmangos Classic, with local observation recording. This is not an independently verified full Forever yield dataset.
5. [Wowhead Forever Dark Leather Cloak](https://www.wowhead.com/forever/item=2316/dark-leather-cloak) was checked via page, XML and tooltip endpoints. XML/tooltip return metadata but no complete DE distribution; full HTML requests returned HTTP 403. [EnchantQuex's source documentation](https://github.com/Zorgie/EnchantQuex/tree/db2ee050175f6d67155d4f4e53b2dcd74921c832) explicitly warns that Wowhead Forever reuses Classic observations with Forever item levels/rarities, which can misclassify changed items. Therefore neither large sample counts nor Forever page branding alone verifies a Forever outcome.
6. [MaxDPS Forever](https://maxdps.com/forever/professions/enchanting) provides per-item `item-triage-data` JSON, including `sample`, `covered`, `complete`, and `[material, chance, averageGivenDrop]`. Brown Linen Robe has 5,699 samples but only 0.8005 covered and is explicitly incomplete; Deadly Blunderbuss has 182 samples but 0.7582 covered and is incomplete. Sandals of the Insurgent has 309 samples, 0.9968 covered and a complete flag. These are promising records for audit, but no reliable evidence was found that they are independent live Forever observations rather than the inherited data issue above. The audit attempted all 1,140 IDs; HTTP failures were not treated as missing-data proofs. A slower retry cached 117 successful item pages (27 with some DE data, six marked complete with >=100 samples) before being stopped once source reliability was unresolved. `tools/gen/fetch_disenchant.py` preserves a reproducible read-only audit path and ignored cache; none of these unverified results were imported into runtime data.
7. [Forever Mastery](https://forevermastery.com/en/tools/disenchant) cites WoW-Professions and client brackets, uses a floor for epic quantities, and is not an authoritative full server distribution. [Azeroth DB](https://azeroth.wiki/forever/items/greater-magic-essence) exposes expected yields by band but without enough sample/provenance evidence to resolve conflicts.
8. Existing TSM integration was inspected. A destroy-value result alone would hide distribution provenance/freshness and make core functionality depend on an optional addon. No validated Forever-specific full distribution API was established. No local addon or saved-variable files were inspected.

Next acceptable inputs: independently verified per-item Forever drop distributions (with explicit exception coverage), authoritative server tables, or a supported Forever-specific API with testable provenance and reliable prices. Alternative reduced scope needs the user's explicit acceptance through the coordinator. A large unvalidated learning sampler was intentionally not built as a substitute.

## Verification and activation

`t83.py` tests the production engine with explicitly synthetic yield/price fixtures; these fixtures are **not production yield data**. It checks exact 95% and 3g boundaries, 30c postage/current exemption, fees/deposit/vendor floor, unknown/stale/risky prices, zero/one/two/many expirations and reset after sale, skill/capability, binding/locks/holds, own/current/no recipient, friend/typed-name protection, and agreement of mail/bank/AH/vendor/reasons. The generator's Lua output is checked byte-for-byte.

No in-game testing. No push, release or AddOns installation. This draft adds `DisenchantData.lua` and `Disenchant.lua` to the TOC: **if eventually released and installed, a full game restart is required** for client file discovery. Nothing needs activating now because the draft has not been installed or published.
