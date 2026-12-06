-- Where to get the recipes the leveling guides use (from Wowhead WoW: Forever NPC pages, 2026-12-06).
-- faction: "A" Alliance, "H" Horde, "both" neutral.
local ADDON, ns = ...

ns.VENDORS = {
	["Alchemist Pestlezugg"] = { zone = "Tanaris (Gadgetzan)", x = 50.8, y = 27.0, faction = "both" },
	["Ulthir"] = { zone = "Darnassus", x = 55.4, y = 23.2, faction = "A" },
	["Algernon"] = { zone = "Undercity", x = 51.4, y = 74.4, faction = "H" },
	["Magnus Frostwake"] = { zone = "Western Plaguelands", x = 68.0, y = 77.4, faction = "both" },
	["Pexmit"] = { zone = "Mount Hyjal", x = 46.8, y = 80.4, faction = "both" },
	["Dalria"] = { zone = "Ashenvale", x = 35.0, y = 52.0, faction = "A" },
	["Kulwia"] = { zone = "Stonetalon Mountains", x = 45.4, y = 59.4, faction = "H" },
	["Lokhtos Darkbargainer"] = { zone = "Blackrock Depths (Thorium Brotherhood rep)", faction = "both" },
	["Mythrin'dir"] = { zone = "Darnassus", x = 61.0, y = 17.4, faction = "A" },
	["Daniel Bartlett"] = { zone = "Undercity", x = 64.0, y = 38.8, faction = "H" },
	["Lorelae Wintersong"] = { zone = "Moonglade", x = 48.4, y = 40.2, faction = "both" },
	["Gearcutter Cogspinner"] = { zone = "Ironforge", x = 67.8, y = 43.0, faction = "A" },
	["Sovik"] = { zone = "Orgrimmar", x = 75.0, y = 24.4, faction = "H" },
	["Xizzer Fizzbolt"] = { zone = "Winterspring", x = 60.8, y = 38.4, faction = "both" },
	["Rikqiz"] = { zone = "Stranglethorn Vale (Booty Bay)", x = 28.4, y = 76.0, faction = "both" },
	["Leonard Porter"] = { zone = "Western Plaguelands (Chillwind Camp)", x = 43.0, y = 84.2, faction = "A" },
	["Werg Thickblade"] = { zone = "Tirisfal Glades (Bulwark)", x = 82.5, y = 70.7, faction = "H" },
	["Zannok Hidepiercer"] = { zone = "Silithus", x = 81.8, y = 17.8, faction = "both" },
	["Darnall"] = { zone = "Moonglade", x = 51.4, y = 33.2, faction = "both" },
	["Meilosh"] = { zone = "Felwood (Timbermaw Hold, needs Timbermaw rep)", x = 65.2, y = 1.5, faction = "both" },
	["Mishta"] = { zone = "Silithus (Cenarion Hold)", x = 49.8, y = 36.4, faction = "both" },
	["Tharynn Bouden"] = { zone = "Elwynn Forest (Goldshire)", x = 41.8, y = 67.0, faction = "A" },
	["Naal Mistrunner"] = { zone = "Thunder Bluff", x = 50.2, y = 51.6, faction = "H" },
	["Kilxx"] = { zone = "The Barrens (Ratchet)", x = 62.8, y = 38.2, faction = "both" },
	["Kelsey Yance"] = { zone = "Stranglethorn Vale (Booty Bay)", x = 28.2, y = 74.4, faction = "both" },
	["Gikkix"] = { zone = "Tanaris (Gadgetzan)", x = 66.6, y = 22.0, faction = "both" },
	["Vivianna"] = { zone = "Feralas (Feathermoon)", x = 31.2, y = 43.4, faction = "A" },
	["Sheendra Tallgrass"] = { zone = "Feralas (Camp Mojache)", x = 74.4, y = 42.8, faction = "H" },
	["Deneb Walker"] = { zone = "Arathi Highlands (Refuge Pointe)", x = 27.0, y = 58.8, faction = "A" },
	["Balai Lok'Wein"] = { zone = "Dustwallow Marsh (Brackenwall)", x = 36.4, y = 30.4, faction = "H" },
}

-- recipe items sold by those vendors (also tradeable on the AH)
ns.RECIPE_ITEMS = {
	["Recipe: Philosopher's Stone"] = 9303, ["Recipe: Superior Mana Potion"] = 13477, ["Plans: Ebon Shiv"] = 8030,
	["Plans: Bold Dirk"] = 251468, ["Plans: Ornate Thorium Handaxe"] = 12819, ["Formula: Enchant Cloak - Minor Agility"] = 11039,
	["Formula: Enchant Bracer - Lesser Strength"] = 11101, ["Formula: Lesser Mana Oil"] = 20754,
	["Formula: Enchant Shield - Greater Stamina"] = 16217, ["Formula: Runed Arcanite Rod"] = 16243,
	["Formula: Enchant Cloak - Superior Defense"] = 16224, ["Schematic: Thorium Widget"] = 16042, ["Schematic: Thorium Tube"] = 16047,
	["Pattern: Gem-studded Leather Belt"] = 14635, ["Pattern: Wicked Leather Gauntlets"] = 15725,
	["Pattern: Heavy Scorpid Bracers"] = 15724, ["Pattern: Heavy Scorpid Helm"] = 15762, ["Pattern: Runecloth Cloak"] = 14472,
	["Pattern: Runecloth Boots"] = 14488, ["Pattern: Runecloth Cuffs"] = 254124, ["Pattern: Wisdom of the Timbermaw"] = 19215,
	["Pattern: Venomspew Gloves"] = 275580, ["Pattern: Venomspew Cord"] = 275581, ["Pattern: Venomspew Footpads"] = 275582,
	["Recipe: Longjaw Mud Snapper"] = 6328, ["Recipe: Bristle Whisker Catfish"] = 6330, ["Recipe: Mithril Head Trout"] = 17062,
	["Recipe: Spotted Yellowtail"] = 13939, ["Recipe: Mightfish Steak"] = 13948, ["Manual: Heavy Silk Bandage"] = 16112,
	["Manual: Mageweave Bandage"] = 16113,
}

for name, id in pairs(ns.RECIPE_ITEMS) do ns.ITEM_NAMES[id] = ns.ITEM_NAMES[id] or name end

-- recipes their vendors sell in limited stock (Wowhead WoW: Forever "stock" column, 2026-12-06).
-- true = limited (may be sold out), false = always in stock. Missing = not checked yet: CowCraft
-- also learns this when you open a vendor (ns.db.limited).
ns.LIMITED = {
	[13477] = true, [11039] = true, [11101] = true, [14635] = true, [15725] = true, [16042] = true,
	[16047] = true, [16217] = true, [16224] = true, [16243] = true,
	[9303] = false, [8030] = false, [12819] = false, [20754] = false, [251468] = false,
}
