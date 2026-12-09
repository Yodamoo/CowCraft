# CowCraft project guidance

- When a user gives a recipe or profession as an example of a requested fix, apply the fix across all professions and all recipes in the game, including recipes outside leveling guides. Inventory coverage against the available input datasets and report missing or uncertain data explicitly. Never invent coordinates or claim complete game coverage from an incomplete dataset.
- Keep generated data reproducible through its generator and checked-in source inputs. See `tools/gen/QUEST-SOURCES.md` for quest sources and their limitations.
- Never read `.env`, publish character saved data, or change other addons as part of CowCraft work.
