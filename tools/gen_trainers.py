# Build CowCraft's TrainerData from What's Training's Forever ("Camelot") recipe sources.
# Usage: python3 tools/gen_trainers.py "<WoW>/_forever_/Interface/AddOns/WhatsTraining_RecipeSources/Camelot" > CowCraft/TrainerData.lua
import re, sys
src = sys.argv[1]   # .../WhatsTraining_RecipeSources/Camelot
PROFS = {  # profession: (file, rank spells Journeyman, Expert, Artisan)
 "Alchemy": ("Alchemy", 3101, 3464, 11611), "Blacksmithing": ("Blacksmithing", 3100, 3538, 9785),
 "Enchanting": ("Enchanting", 7412, 7413, 13920), "Engineering": ("Engineering", 4037, 4038, 12656),
 "Leatherworking": ("Leatherworking", 3104, 3811, 10662), "Tailoring": ("Tailoring", 3909, 3910, 12180),
}
MAPS = {1429:"Elwynn Forest",1453:"Stormwind City",1455:"Ironforge",1457:"Darnassus",1458:"Undercity",1454:"Orgrimmar",
 1456:"Thunder Bluff",1434:"Stranglethorn Vale",1412:"Mulgore",1420:"Tirisfal Glades",1438:"Teldrassil",1413:"The Barrens",
 1440:"Ashenvale",1426:"Dun Morogh",1411:"Durotar",1432:"Loch Modan",1431:"Duskwood",1417:"Arathi Highlands",1424:"Hillsbrad Foothills",
 1416:"Alterac Mountains",1425:"The Hinterlands",1444:"Feralas",1435:"Swamp of Sorrows",1446:"Tanaris",1452:"Winterspring",
 1451:"Silithus",1442:"Stonetalon Mountains",1443:"Desolace",1445:"Dustwallow Marsh",1448:"Felwood",1447:"Azshara",1418:"Badlands",
 1427:"Searing Gorge",1428:"Burning Steppes",1419:"Blasted Lands",1422:"Western Plaguelands",1423:"Eastern Plaguelands",
 1450:"Moonglade",1441:"Thousand Needles",1449:"Un'Goro Crater",1421:"Silverpine Forest",1436:"Westfall",1433:"Redridge Mountains",
 1437:"Wetlands",1439:"Darkshore",1430:"Deadwind Pass",2521:"Zephras Isle",2482:"Mount Hyjal"}
AREAS = {1337: "Uldaman (inside the dungeon)"}   # trainers inside instances: no map pin
S = {}
for line in open(f"{src}/Data.lua", encoding="utf-8"):
    m = re.match(r'^s\[(\d+)\]=\{kind="npc",id=(\d+),name="((?:[^"\\]|\\.)*)"(?:,side="(\w+)")?,places=\{\{area=(\d+)\}\}', line)
    if m and int(m.group(5)) in AREAS:
        i, nid, name, side, area = m.groups()
        S[int(i)] = dict(id=int(nid), name=name, side=side, map=None, zone=AREAS[int(area)])
        continue
    m = re.match(r'^s\[(\d+)\]=\{kind="npc",id=(\d+),name="((?:[^"\\]|\\.)*)"(?:,side="(\w+)")?,places=\{\{area=(\d+),map=(\d+),pins=\{(-?[\d.]+),(-?[\d.]+)', line)
    if m:
        i, nid, name, side, area, mp, x, y = m.groups()
        S[int(i)] = dict(id=int(nid), name=name.replace('\\"', '"'), side=side, map=int(mp), x=float(x), y=float(y))
out = ["-- Profession trainers in WoW: Forever, where they stand and the highest rank each one teaches",
       "-- (cap: 75 Apprentice, 150 Journeyman, 225 Expert, 300 Artisan). Generated from What's Training's",
       "-- Forever recipe sources (MIT): every trainer that teaches the profession's recipes; the cap is the",
       "-- highest rank spell it teaches. map = the game's map id (zone is filled in from it when missing).",
       "local ADDON, ns = ...", "ns.TRAINERS = {}"]
report = []
for prof, (fn, jour, exp, art) in PROFS.items():
    teach, ranks = {}, {}
    for line in open(f"{src}/{fn}.lua", encoding="utf-8"):
        m = re.match(r'^r\[(\d+)\]=\{.*?trainers=\{([\d,]+)\}', line)
        if not m: continue
        spell, ts = int(m.group(1)), [int(t) for t in m.group(2).split(",")]
        for t in ts:
            teach[t] = True
            if spell in (jour, exp, art): ranks.setdefault(t, set()).add(spell)
    rows = []
    for t in teach:
        n = S.get(t)
        if not n: continue
        r = ranks.get(t, set())
        cap = 300 if art in r else 225 if exp in r else 150 if jour in r else 75
        fac = {"Alliance": "A", "Horde": "H"}.get(n["side"], "both")
        rows.append((cap, fac, n))
    rows.sort(key=lambda r: (r[1], r[0], r[2]["name"]))
    out.append(f'ns.TRAINERS["{prof}"] = {{')
    for cap, fac, n in rows:
        name = n["name"].replace('"', '\\"')
        if n["map"] is None:
            out.append(f'\t{{ name = "{name}", faction = "{fac}", zone = "{n["zone"]}", cap = {cap} }},')
            continue
        zone = MAPS.get(n["map"])
        z = f'zone = "{zone}", ' if zone else ""
        out.append(f'\t{{ name = "{name}", faction = "{fac}", {z}map = {n["map"]}, x = {round(n["x"],1)}, y = {round(n["y"],1)}, cap = {cap} }},')
    out.append("}")
    report.append(f"{prof}: {len(rows)} trainers, caps " + ",".join(str(sum(1 for r in rows if r[0]==c)) for c in (75,150,225,300)))
out.append("")
out.append("-- notes shown when no trainer for a rank is known (none right now)")
out.append("ns.TRAINER_NOTES = {}")
print("\n".join(out))
print("\n".join(report), file=sys.stderr)
