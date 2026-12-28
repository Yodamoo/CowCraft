# End-game guide sources

`endgame_picks.json` holds only item and spell ids that are both craftable and linked on Wowhead's WoW: Forever class guides (`bis-gear` and `enchants-consumables-pve-<role>` pages, 27 specializations, read 2026-12-28 in a browser). No guide text is stored. `endgame.py` turns it into `ns.GUIDE_PICKS` at the end of `CowCraft/QuestSources.lua`; `--check` verifies the block.

Limits: a link means the guide names the craft (including alternatives and situational items), not that it is best. The feral tank page did not exist. Guides change: reread and regenerate when a new raid opens.

Reputation notes (`ns.REP_VENDORS`) were read the same day from method.gg, icy-veins, Warcraft Tavern and rankedboost. Ranks differ per recipe and are not listed. Which trading camp vendors besides the tailoring ones charge Merchant's Favor is inferred from them standing in the same camps.
