# Historical data baseline and refresh

`python tools/gen/legacy.py --check` reproduces all six historical runtime tables
in isolation: GuideData, GatherData, SourceData, TrainerData, MatSources and
RecipeSources. Easiest and the recipe catalog are regenerated from their existing
checked-in JSON/text inputs. `--write` writes the same outputs for a reviewed change.
The former `genlua.py` and `matsrc.py` entry points now invoke this documented pipeline.

The legacy input tables and their normalized SHA256 values are pinned to CowCraft
commit 33a449c1bcc694291085f0dd69793fdc8ef19d6f in `legacy_sources.json`.
They are explicit legacy source inputs, not a claim that the missing historical
scrapers or their upstream revisions were recovered. Trainer rows are reproducible
without reading an installed third-party addon. The original external trainer
importer remains available in tools/gen_trainers.py for separately reviewed input.

To import a genuinely reviewed replacement baseline, prepare the six files in an
isolated directory, inventory changes and evidence, then run:

```
python tools/gen/legacy.py --capture path/to/reviewed/files --revision SOURCE_REVISION --source SOURCE_URL
python tools/gen/legacy.py --write
python tools/gen/legacy.py --check
python tools/test/run.py
```

This records explicit provenance and new hashes; it does not download or execute
the imported Lua. Review the input diff as well as generated outputs. Do not label
a newly captured old snapshot “fresh” or invent absent NPC/quest/recipe data.
Keep QUEST-COVERAGE.md and DISENCHANT-SOURCES.md limits visible: unresolved quest
relations/pins, Classic-derived gathering ranges, incomplete upstream provenance,
and zero trusted production friend disenchant yield mappings remain unchanged.


Since1.0.75, TrainerData is rebuilt from the newly pinned recipe-to-NPC/rank relations in trainer_sources.json via trainers.py after restoring the historical baseline. The historical TrainerData input remains for provenance but no longer controls the final trainer output. See TRAINER-SOURCES.md and generated TRAINER-COVERAGE.md; this targeted source recovery does not refresh the other legacy datasets. The legacy --check/--write pipeline includes that deterministic trainer rebuild.
