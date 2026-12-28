# Forever trainer relations

The previous importer collected all NPCs teaching any recipe, retained each NPC's highest rank spell, and discarded individual recipe relations and NPC IDs. Runtime then assumed any trainer with a sufficiently high rank cap taught a recipe. That implication is false, including within a skill tier.

1.0.75 pins the MIT [What's Training Forever/Camelot recipe sources](https://github.com/fusionpit/WhatsTraining/tree/d81477db4d413fe0238058c97ecd0ba36daecdf5/WhatsTraining_RecipeSources/Camelot), commit d81477db4d413fe0238058c97ecd0ba36daecdf5. All13 input file SHA256 values are in trainer_sources.json. Normalized NPC IDs, names, faction, recorded positions, explicit recipe links and separate rank-spell links are preserved. Full upstream MIT notice is in TRAINER-LICENSE.txt and the generated runtime Lua. No upstream Lua is executed by import. No installed addon/private data is needed.

```
python tools/gen/trainers.py --check
python tools/gen/trainers.py --import path/to/reviewed/Camelot --revision FULL_COMMIT_SHA --source REVIEWED_SOURCE_URL --write
python tools/gen/legacy.py --check
python tools/test/run.py
```

For import, put upstream LICENSE beside the13 Lua input files. Review raw revisions/hashes, normalized JSON and generated Lua/coverage together. The former tools/gen_trainers.py now delegates to this pipeline with the same flags. It no longer performs a lossy max-cap-only extraction from an arbitrary installed folder. The legacy reproduction pipeline incorporates this new pinned trainer generator; original historical TrainerData remains a labeled baseline, not the current output authority.

## Reported Darnassus case

The uniquely matching NPC in current data is Telonis, ID4212, Darnassus map1457, recorded64.43,21.54. The user also confirmed this was the trainer covering up to225, with another needed for300. His Expert rank spell is3811 (cap225); an NPC title containing Artisan is not the trained Artisan rank10662 (cap300). Telonis has explicit Thick Armor Kit10487 and Nightscape Headband10507 links. Nightscape Pants10548 and Boots10558 list Drakk Stonehand11097, Hahrana Ironhide11098 and an additional Caryssia Moonhunter7870 relation, not Telonis. Caryssia has no recorded rank spells in this snapshot; short text prefers an ordinary rank-teaching NPC that also has the exact recipe relation, while long details label additional access-unverified sources.

Independent Forever guide corroboration: [Icy Veins Leatherworking](https://www.icy-veins.com/wow-forever/leatherworking-leveling-guide), rank table and150-225 section, explicitly names Drakk/Hahrana for Nightscape Pants; [Method trainer table](https://www.method.gg/wow-forever/leatherworking-in-wow-forever-leveling-guide-and-trainers) distinguishes Telonis Expert from Drakk/Hahrana Artisan. Their coordinates/wording are not substituted for source pins or treated as exact recipe matrices. Old Classic comments and NPC titles are insufficient evidence of current Forever offers.

The user tentatively recalled Nightscape Pants. Pants/Boots reproduce the proven code defect; Headband remains a recorded Telonis source and any contrary live report would need its exact recipe/build/prerequisite context. No live trainer service list was inspected. Existing learned scans remain the sole capability/readiness evidence; source relations never manufacture learning.

## Limits

See generated TRAINER-COVERAGE.md for every profession and current catalog gaps. All467 current trainer-tagged catalog spell IDs have explicit links in this snapshot;504 total recipe/rank IDs across12 professions reference302 NPCs. This is complete processing of these inputs, not full-game coverage or live offer verification. Actual minimum skill text remains separately sourced from the existing recipe catalog; guide step start is not a learning threshold. Rank-up instructions use the reviewed rank table (below), never recipe-level guesses. Faction filters apply before distance sorting; unknown faction labels alternatives. Missing relations/faction matches return an explicit unverified-teacher fallback without fabricated NPCs/pins. Level, specialization, quest access and live trainer filters may still matter.

Known non-Forever client interface versions suppress these trainer recommendations with an explicit ruleset warning. The snapshot remains labeled Forever if client version metadata is unavailable; it is never labeled a live offer. Existing non-trainer source datasets retain their own documented limits.

## Rank review (1.0.83)

The upstream snapshot (like Wowhead's NPC pages) credits some trainers with ranks and recipes they do not offer. Reported in game on 2026-12-28: Lawrence Schneider (Journeyman Tailor) offers only Apprentice Tailoring and Georgio Bolero (Artisan Tailor) refuses a 75/75 tailor, although both are recorded with Journeyman and Expert.

`trainer_tiers.json` holds the reviewed ranks for each profession/NPC pair, with title and basis, and overrides the upstream rank links. `trainer_sources.json` stays the upstream snapshot, except that Henry Stern's zone is now named (Razorfen Downs).

- Rule: title minus one rank. Stated in Wowhead's Forever Tailoring overview, matches the in-game report and all wow-professions Forever trainer pages.
- Untitled or multi-rank NPCs follow the explicit rank lists of those guides.
- Status `unverified` (six NPCs) means the guides conflict or do not list the NPC. They are never suggested for a rank and only named for a recipe if nobody else is recorded.
- Status `special` are specialization, quest and single-recipe sources.
- A recipe belongs to the lowest rank at which an NPC with agreeing data teaches it, raised when its skill requirement needs a higher rank. Only NPCs teaching that rank (and specialists) are kept.

Known disagreement: Wowhead's Enchanting overview lists the Journeyman and Expert titles with both lower ranks. The general rule and wow-professions are followed instead. Whether a higher trainer also teaches lower-rank recipes is not verified, so it is not suggested. The Apprentice-only "Junior" gathering trainers in starting areas are not in the snapshot.
