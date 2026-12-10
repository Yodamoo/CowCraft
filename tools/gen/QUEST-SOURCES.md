# Quest recipe source pipeline

The user intends profession and recipe examples to apply to **all professions and all recipes**, including those outside leveling guides. `AGENTS.md` records this scope rule. This pipeline inventories every CowCraft `RSRC` record and independently scans every recipe-class item with quest rewards in the merged QuestieDB Forever data. It does not filter to guide steps.

## Reproducing and refreshing

`python tools/gen/quests.py` reproduces `CowCraft/QuestData.lua` and [QUEST-COVERAGE.md](QUEST-COVERAGE.md) from the checked-in `quest_sources.json` snapshot. It needs the existing test dependency, Lupa with Lua 5.1. No network or local WoW addon installation is required.

To refresh, check out [QuestieDB](https://github.com/Questie/QuestieDB), review its revision and Forever changes, then run:

```sh
python tools/gen/quests.py --refresh path/to/QuestieDB
python tools/test/run.py
```

The importer calls QuestieDB's own `tools/export/inline.lua` static merger with authored corrections enabled. This folds in the maintained Forever base, inherited corrections, generated base, traces and authored static corrections. It never reads installed addons or saved variables. `quest_overrides.json` holds reviewed Forever reward relations and trainer unlock groups that cannot be inferred from item rewards, with the source URLs. Exact quest-name lookups require the reviewed match count, including separate faction versions where listed. A changed count stops refresh for review. Both the snapshot and generated Lua should be reviewed together when refreshing. The importer runs the external checkout's Lua tooling; review that checkout before using it.

The original upstream scraping pipeline for the legacy data is not recovered. Restored `genlua.py` / `matsrc.py` entry points reproduce an explicitly pinned historical baseline; see [LEGACY-SOURCES.md](LEGACY-SOURCES.md) for its provenance, exact checks and reviewed import pipeline. This does not make legacy facts freshly verified. Quest companion data retains its separate source-backed pipeline.

## Provenance and limits

The snapshot records the exact QuestieDB commit and reviewed Wowhead **Forever** URLs. QuestieDB's [Forever data history](https://github.com/Questie/QuestieDB/blob/04f46495c08d394f1e315e24e2a2047d78385f5e/docs/forever-data.md) explains that inherited coordinates were converted using Era and Forever DBC map bounds. Such coordinates preserve assumed world positions; they do not prove that an NPC has not moved. Later authored Forever corrections override those positions. These data checks are not in-game testing.

Odd Child is **NPC 249713**, not a quest. The [authored Forever correction](https://github.com/Questie/QuestieDB/blob/04f46495c08d394f1e315e24e2a2047d78385f5e/src/corrections/Forever/foreverNPCFixes.lua#L714) gives **Westfall 42.83,72.76**. [Her Forever NPC page](https://www.wowhead.com/forever/npc=249713/odd-child) lists all six potion tiers, including [Major, spell 1231583](https://www.wowhead.com/forever/spell=1231583/major-discolored-healing-potion), at Alchemy **270**. Her Alliance chain is **92109 My First Alchemy Set -> 92110 My First Real Potion**. The reward is **Minor**, and higher tiers are trained afterward. The [Forever guide](https://www.wowhead.com/forever/guide/professions/alchemy/leveling-1-300) confirms the Moonbrook barn and the trainer unlock. Older Wowhead comments use approximately 41,79; the maintained Forever correction is used instead.

The Horde route starts with **429 Wild Hearts**, Rane Yorick, Silverpine **53.46,13.43**; it continues through **430 Return to Quinn**, **91920 Wild Eyes**, and **91921 Return to Quinn (Again)**. Apothecary Renferrel's dataset position is **42.8,40.86**. The full chain is shown conservatively because [Forever player reports](https://www.wowhead.com/forever/spell=1231583/major-discolored-healing-potion) describe needing the final return before training. No claim is made that this chain was completed in game.

Only valid 0–100 spawn coordinates with mapped outdoor Forever UI maps are emitted. Legacy dungeon entrance aliases and unknown positions never become fake pickup pins. Quest pickup NPC/object/item and turn-in endpoints stay separate. Objectives are not substituted for either. Multiple spawn points are labeled; the compact display shows one, the detailed display up to three. Missing endpoints retain readable names and an explicit unverified-location message.

Faction filtering uses quest race masks (including Forever's Skyborne masks), rather than assuming a neutral NPC makes a quest available to both factions. Unknown character faction shows labeled routes. Direct prerequisites, minimum level and profession skill are displayed. Race/class and additional restrictions are flagged; this is source guidance, not a live quest-availability evaluator. Dynamic Questie corrections, holiday state and player completion flags are not evaluated. Reviewed Lunar Festival sources have a seasonal note. Sacred Cloth's reported teaching failure is called out.

The coverage report lists every remaining quest-source tag without a verified relation, every raw recipe-item mapping gap (with reviewed mappings where resolved), and every quest without a safe outdoor endpoint pin. The final snapshot maps 102 recipe spells; all 76 recipe-class quest reward items in the merged dataset are accounted for by raw or reviewed spell mappings. Blue Suede Armor (1255024) and Silk Reagent Bag (1257412) still have quest tags without a safely verified quest relation. The Steam Tonk reward relation is verified on Forever quest 9249, but that quest has no merged QuestieDB entry, so its pickup remains explicitly unverified; existing vendor guidance is preserved. Eight quests lack a safe outdoor pickup pin, including dungeon/book cases; six lack turn-in pins. Missing item-to-spell relations, direct teaching spells and future recipes can remain absent from the input datasets. Thus even complete processing of these inputs must **not** be described as full game coverage.

## Consumers and verification

`QuestSources.lua` supplies shared quest and trainer-unlock text. `UI.lua` uses it for guide steps, generic `RecipeSourceText`, and `HoldSourceText`; the latter also feeds bank hold explanations. Vendors, drops, prices and limited-stock notes continue through the existing formatter. Material ownership, bank/mail/AH/vendor disposition, friend sharing and recipe eligibility calculations are unchanged.

`t82.py` loads the real TOC under mocked Lua 5.1 APIs. It exercises every source record, both factions and unknown-faction quest text, the reported guide/Hold-it path, all six trainer tiers, object pickup versus turn-in, unknown quests/locations, coordinate map data, and byte-for-byte generator reproduction. The existing regression suite checks the other systems. These are automated checks, not in-game tests.

Next in-game check after installation: fully restart WoW for the new Lua files in 1.0.67; open the Alchemy guide on Alliance and Horde characters; hover the source, click Odd Child/Rane/Renferrel pins, and confirm actual pickup/training availability. Also inspect a cooking quest with a different pickup/turn-in and a non-guide recipe's Hold-it explanation. Publishing follows the standing authorization in AGENTS.md; installing into the local AddOns folder is a separate action.
