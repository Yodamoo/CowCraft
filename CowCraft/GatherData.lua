-- Gathering profession leveling routes.
-- Up to 225: Wowhead's WoW: Forever Mining, Herbalism, Skinning and Fishing overviews (Nov 2026).
-- 225 to 300 (marked "classic"): node skill requirements and zones as in Classic Era; Forever keeps
-- the same node requirements, but has not published its own route for these levels yet.
local ADDON, ns = ...

ns.GATHER_GUIDES = {
	Mining = {
		source = "Wowhead (Forever Mining overview)",
		url = "https://www.wowhead.com/forever/guide/professions/mining/overview-leveling",
		tip = "One skill point per node at most. Forever keeps nodes yellow a little longer than Classic did. Smelting gives skill up to 185 (see the smelting steps).",
		steps = {
			{ from = 1, to = 65, nodes = "Copper Vein", zones = "Any starter zone" },
			{ from = 65, to = 125, nodes = "Copper, Tin (65), Silver (75)", zones = "Ashenvale, Redridge Mountains, The Barrens, Thousand Needles" },
			{ from = 125, to = 175, nodes = "Tin, Silver, Iron Deposit (125), Gold Vein (155)", zones = "Arathi Highlands, Desolace, Stranglethorn Vale, Thousand Needles" },
			{ from = 175, to = 225, nodes = "Gold, Mithril Deposit (175), Truesilver (230 soon)", zones = "Azshara, Tanaris, The Hinterlands" },
			{ from = 225, to = 250, nodes = "Mithril, Truesilver Deposit (230)", zones = "Tanaris, Searing Gorge, Badlands, The Hinterlands", classic = true },
			{ from = 250, to = 275, nodes = "Truesilver, Small Thorium Vein (245)", zones = "Un'Goro Crater, Burning Steppes, Searing Gorge, Felwood", classic = true },
			{ from = 275, to = 300, nodes = "Small and Rich Thorium Vein (275)", zones = "Un'Goro Crater, Winterspring, Eastern Plaguelands, Burning Steppes", classic = true },
		},
	},
	Herbalism = {
		source = "Wowhead (Forever Herbalism overview)",
		url = "https://www.wowhead.com/forever/guide/professions/herbalism/overview-leveling",
		tip = "No tool needed. Turn on Find Herbs. Herb boosts (Herbalist's Gloves, glove enchants) let you pick higher herbs early.",
		steps = {
			{ from = 1, to = 70, nodes = "Peacebloom, Silverleaf, Earthroot (15)", zones = "Any starting zone" },
			{ from = 70, to = 115, nodes = "Mageroyal, Briarthorn, Stranglekelp (underwater)", zones = "Darkshore, Loch Modan, Silverpine Forest" },
			{ from = 115, to = 170, nodes = "Bruiseweed, Wild Steelbloom, Kingsblood (125), Liferoot (150)", zones = "Hillsbrad Foothills, Wetlands, Stonetalon Mountains" },
			{ from = 170, to = 205, nodes = "Kingsblood, Liferoot, Fadeleaf, Goldthorn, Khadgar's Whisker (185)", zones = "Stranglethorn Vale, Arathi Highlands" },
			{ from = 205, to = 225, nodes = "Wintersbite, Firebloom, Purple Lotus", zones = "Alterac Mountains, Tanaris, Searing Gorge" },
			{ from = 225, to = 260, nodes = "Purple Lotus, Sungrass (230), Gromsblood (250), Golden Sansam (260)", zones = "Feralas, The Hinterlands, Felwood, Azshara", classic = true },
			{ from = 260, to = 300, nodes = "Dreamfoil (270), Mountain Silversage (280), Plaguebloom (285), Icecap (290)", zones = "Un'Goro Crater, Felwood, Winterspring, Eastern Plaguelands", classic = true },
		},
	},
	Skinning = {
		source = "Wowhead (Forever Skinning overview)",
		url = "https://www.wowhead.com/forever/guide/professions/skinning/overview-leveling",
		tip = "Loot the corpse fully first. You can skin other players' kills. Max skinnable mob level is roughly your skill / 5 (above level 20).",
		steps = {
			{ from = 1, to = 75, zones = "Any starter zone (Durotar, Elwynn Forest)" },
			{ from = 75, to = 125, zones = "The Barrens, Loch Modan, Darkshore" },
			{ from = 125, to = 175, zones = "Ashenvale, Duskwood, Hillsbrad Foothills, Wetlands" },
			{ from = 175, to = 225, zones = "Arathi Highlands, Stranglethorn Vale, Thousand Needles (raptors near Refuge Point)" },
			{ from = 225, to = 265, zones = "Feralas, Tanaris, Un'Goro Crater", classic = true },
			{ from = 265, to = 300, zones = "Un'Goro Crater, Winterspring, Burning Steppes, Silithus", classic = true },
		},
	},
	Fishing = {
		source = "Wowhead (Forever Fishing overview)",
		url = "https://www.wowhead.com/forever/guide/professions/fishing/overview-leveling",
		tip = "Skill comes from the number of catches, not the zone. Use Shiny Bauble below 25. Fish you catch feed the Cooking guide.",
		steps = {
			{ from = 1, to = 75, zones = "Any starter zone" },
			{ from = 75, to = 150, zones = "A capital city (Undercity has useless Sickly Looking Fish)", note = "Train Journeyman Fishing in a capital at 75." },
			{ from = 150, to = 225, zones = "Dustwallow Marsh or Stranglethorn Vale", note = "Expert Fishing is a book (Expert Fishing - The Bass and You) from Old Man Heming in Booty Bay, or the AH." },
			{ from = 225, to = 300, zones = "Tanaris (Raw Summer Bass / Raw Winter Squid)", note = "Artisan Fishing is a quest in Dustwallow Marsh." },
		},
	},
}

-- Skill line ids and names. Names are the enUS ones GetProfessionInfo returns.
ns.PROF_BY_SKILLLINE = {
	[171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
	[165] = "Leatherworking", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid",
	[186] = "Mining", [182] = "Herbalism", [393] = "Skinning", [356] = "Fishing",
}
ns.PROF_ALIASES = { Smelting = "Mining" }
ns.PROF_ORDER = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring",
	"Mining", "Herbalism", "Skinning", "Cooking", "First Aid", "Fishing" }

-- Rank caps. Forever: Expert Cooking and First Aid come from a book, Artisan from a quest.
ns.RANKS = {
	{ cap = 75, name = "Journeyman", at = 50, level = 10 },
	{ cap = 150, name = "Expert", at = 125, level = 20 },
	{ cap = 225, name = "Artisan", at = 200, level = 35 },
	{ cap = 300 },
}
