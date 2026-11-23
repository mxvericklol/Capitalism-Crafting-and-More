"""Builds the Capitalism! addon data files (Lua) from the scraped JSON."""
import json, re, os, collections

D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data") + os.sep
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism") + os.sep
os.makedirs(OUT, exist_ok=True)

rec = json.load(open(D + "ForeverGold_recipes.json"))

# --- required skill: Booty Bay Broker's number is not the required skill (it runs about 5-20 points
# higher), so use Wowhead's "learned at" value from the profession spell lists whenever the craft
# can be matched; otherwise translate the BBB number with the most common BBB -> Wowhead pairing.
from collections import Counter, defaultdict
_sp = json.load(open(D + "ForeverGold_spell_lists.json"))
_by_item, _by_name = {}, {}
for _prof, _rows in _sp.items():
    for _sid, _name, _skill, _src, _item in _rows:
        if _item:
            _by_item.setdefault((_prof, _item), _skill)
        _by_name.setdefault((_prof, _name), _skill)
_pairs = defaultdict(Counter)
for _r in rec["recipes"]:
    _w = _by_item.get((_r["prof"], _r["item"]), _by_name.get((_r["prof"], _r["name"])))
    if _w is not None:
        _r["skill_real"] = _w
        _pairs[_r["skill"]][_w] += 1
_fixed = _est = 0
for _r in rec["recipes"]:
    if "skill_real" in _r:
        _r["skill"] = _r["skill_real"]
        _fixed += 1
    elif _pairs.get(_r["skill"]):
        _r["skill"] = _pairs[_r["skill"]].most_common(1)[0][0]
        _est += 1
print("required skill: from Wowhead", _fixed, "estimated", _est)
skin = json.load(open(D + "ForeverGold_skinning.json"))
gath = json.load(open(D + "ForeverGold_gathering.json"))
tg = rec["tradegoods"]  # id -> [name, subclass, marketValue, qty]

PROF = {"leatherworking": "LW", "engineering": "ENG", "alchemy": "ALC",
        "blacksmithing": "BS", "tailoring": "TAI", "cooking": "COOK"}
QUAL = {"poor": 0, "common": 1, "uncommon": 2, "rare": 3, "epic": 4, "legendary": 5}

ZONES = {
    1: "Dun Morogh", 3: "Badlands", 4: "Blasted Lands", 8: "Swamp of Sorrows", 10: "Duskwood",
    11: "Wetlands", 12: "Elwynn Forest", 14: "Durotar", 15: "Dustwallow Marsh", 16: "Azshara",
    17: "The Barrens", 28: "Western Plaguelands", 33: "Stranglethorn Vale", 36: "Alterac Mountains",
    38: "Loch Modan", 40: "Westfall", 41: "Deadwind Pass", 44: "Redridge Mountains",
    45: "Arathi Highlands", 46: "Burning Steppes", 47: "The Hinterlands", 51: "Searing Gorge",
    85: "Tirisfal Glades", 130: "Silverpine Forest", 139: "Eastern Plaguelands", 141: "Teldrassil",
    148: "Darkshore", 215: "Mulgore", 267: "Hillsbrad Foothills", 331: "Ashenvale",
    357: "Feralas", 361: "Felwood", 400: "Thousand Needles", 405: "Desolace",
    406: "Stonetalon Mountains", 440: "Tanaris", 490: "Un'Goro Crater", 493: "Moonglade",
    616: "Mount Hyjal", 618: "Winterspring", 1377: "Silithus", 1519: "Stormwind City",
    1537: "Ironforge", 1637: "Orgrimmar", 1638: "Thunder Bluff", 1497: "Undercity",
    # dungeons / raids
    209: "Shadowfang Keep", 491: "Razorfen Kraul", 718: "Wailing Caverns", 719: "Blackfathom Deeps",
    722: "Razorfen Downs", 796: "Scarlet Monastery", 1176: "Zul'Farrak", 1337: "Uldaman",
    1477: "Sunken Temple", 1581: "The Deadmines", 1583: "Blackrock Spire", 1584: "Blackrock Depths",
    1977: "Zul'Gurub", 2017: "Stratholme", 2057: "Scholomance", 2100: "Maraudon",
    2159: "Onyxia's Lair", 2557: "Dire Maul", 2597: "Alterac Valley", 2677: "Blackwing Lair",
    2717: "Molten Core", 3428: "Ahn'Qiraj", 3429: "Ruins of Ahn'Qiraj",
}
INSTANCES = [209, 491, 718, 719, 722, 796, 1176, 1337, 1477, 1581, 1583, 1584, 1977, 2017,
             2057, 2100, 2159, 2557, 2597, 2677, 2717, 3428, 3429]

SKIN_NAMES = {
    249427: "Pristine Leather", 249428: "Pristine Hide", 249429: "Pristine Scale",
    248825: "Fel Leather", 248824: "Fel Hide", 4304: "Thick Leather", 8170: "Rugged Leather",
    2318: "Light Leather", 2319: "Medium Leather", 4234: "Heavy Leather", 4235: "Heavy Hide",
    4232: "Medium Hide", 783: "Light Hide", 8169: "Thick Hide", 8171: "Rugged Hide",
    8154: "Scorpid Scale", 15408: "Heavy Scorpid Scale", 15416: "Black Dragonscale",
    15417: "Devilsaur Leather", 15419: "Warbear Leather", 8165: "Worn Dragonscale",
    8167: "Turtle Scale", 6470: "Deviate Scale", 6471: "Perfect Deviate Scale",
    7428: "Shadowcat Hide", 8368: "Thick Wolfhide", 15412: "Green Dragonscale",
    15415: "Blue Dragonscale", 15422: "Frostsaber Leather", 15423: "Chimera Leather",
    20381: "Dreamscale",
}


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(x):
    if isinstance(x, float):
        return ("%.4f" % x).rstrip("0").rstrip(".")
    return str(x)


# ---------------------------------------------------------------- names + prices
names = {}
snap = {}
vendor_buy = {}
for i, (n, sub, mv, qty) in tg.items():
    names[int(i)] = n
    snap[int(i)] = mv
names.update(SKIN_NAMES)

recipes = []
for r in rec["recipes"]:
    names[r["item"]] = r["name"]
    for rid, rname, qty, unit, vprice, book in r["reg"]:
        names[rid] = rname
        if unit:
            snap[rid] = unit            # lowest buyout / vendor price (what BBB used)
        if vprice:
            vendor_buy[rid] = vprice
    if r["sf"] and r["y"]:
        snap[r["item"]] = int(round(r["sf"] / r["y"]))
    recipes.append(r)

# ---------------------------------------------------------------- Data_Core.lua
with open(OUT + "Data_Core.lua", "w", encoding="utf-8") as f:
    f.write("-- Generated by build_data.py - do not edit by hand.\n")
    f.write("-- Snapshot source: Booty Bay Broker (US PvP, Alliance AH) + Wowhead Forever, %s\n" % rec["generated"][:10])
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\nlocal D = FG.Data\n")
    f.write('D.snapshotDate = "%s"\n' % rec["generated"][:10])
    f.write('D.snapshotMarket = "%s"\n' % rec["market"])
    f.write("D.zones = {\n")
    for k, v in sorted(ZONES.items()):
        f.write("  [%d]=%s,\n" % (k, q(v)))
    f.write("}\nD.instances = {\n")
    for k in INSTANCES:
        f.write("  [%d]=true,\n" % k)
    f.write("}\nD.names = {\n")
    for k, v in sorted(names.items()):
        f.write("  [%d]=%s,\n" % (k, q(v)))
    f.write("}\nD.snap = {\n")
    for k, v in sorted(snap.items()):
        f.write("  [%d]=%d,\n" % (k, v))
    f.write("}\nD.vendorBuy = {\n")
    for k, v in sorted(vendor_buy.items()):
        f.write("  [%d]=%d,\n" % (k, v))
    f.write("}\n")

# ---------------------------------------------------------------- Data_Recipes.lua
# row = {recipeId, prof, skill, itemId, yield, vendorSellPerUnit, vendorFloor, soldLow, soldHigh, quality, {{id,qty},...}}
with open(OUT + "Data_Recipes.lua", "w", encoding="utf-8") as f:
    f.write("-- Generated by build_data.py - do not edit by hand.\n")
    f.write("-- row = {recipeId, prof, skill, itemId, yield, vendorSell, vendorFloor(0/1), soldLow, soldHigh, quality, {{reagentId, qty}, ...}}\n")
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\nFG.Data.recipes = {\n")
    n = 0
    for r in recipes:
        lo, hi = (r["sold"] or [0, 0])
        regs = ",".join("{%d,%d}" % (g[0], g[2]) for g in r["reg"])
        f.write("{%d,%s,%d,%d,%d,%d,%d,%s,%s,%d,{%s}},\n" % (
            r["id"], q(PROF[r["prof"]]), r["skill"], r["item"], r["y"] or 1, r["vs"] or 0,
            r["vf"], num(round(lo or 0, 1)), num(round(hi or 0, 1)), QUAL.get(r["q"], 1), regs))
        n += 1
    f.write("}\n")
print("recipes written:", n)

# ---------------------------------------------------------------- Data_Skinning.lua
# Wowhead lists several NPC ids for one creature; merge them by (name, level range, zones, class).
groups = {}
for item, rows in skin.items():
    for mid, name, mn, mx, loc, cls, cnt, outof, ps in rows:
        zs = tuple(int(z) for z in loc.split("/") if z and not z.startswith("-"))
        key = (name, mn, mx, zs, cls)
        g = groups.setdefault(key, {"n": {}, "items": {}})
        g["n"][mid] = max(g["n"].get(mid, 0), outof)
        avg = 1.0
        pairs = re.findall(r"(\d+):([\d.]+)", ps or "")
        if pairs:
            avg = sum(int(a) * float(b) / 100 for a, b in pairs)
        it = g["items"].setdefault(int(item), [0, 0, 0.0])
        it[0] += cnt
        it[1] += outof
        it[2] += avg * cnt
keep = []
for key, g in groups.items():
    name, mn, mx, zs, cls = key
    n = sum(g["n"].values())
    drops = []
    for item, (cnt, outof, stacksum) in g["items"].items():
        if cnt > 0 and outof > 0:
            drops.append((item, round(cnt / outof, 4), round(stacksum / cnt, 3)))
    if n >= 60 and 20 <= mx <= 70 and drops:
        keep.append((name, mn, mx, zs, cls, n, sorted(drops)))
keep.sort(key=lambda x: (x[0], x[1], x[3]))
with open(OUT + "Data_Skinning.lua", "w", encoding="utf-8") as f:
    f.write("-- Generated by build_data.py - do not edit by hand.\n")
    f.write("-- mob = {name, minLevel, maxLevel, {zoneIds}, classification(0 normal,1 elite,2 rare elite,4 rare), sampleSize, {{itemId, dropRate, avgStack}, ...}}\n")
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\nFG.Data.mobs = {\n")
    for name, mn, mx, zs, cls, n, drops in keep:
        dd = ",".join("{%d,%s,%s}" % (i, num(r), num(a)) for i, r, a in drops)
        f.write("{%s,%d,%d,{%s},%d,%d,{%s}},\n" % (q(name), mn, mx, ",".join(map(str, zs)), cls, n, dd))
    f.write("}\n")
print("mobs written:", len(keep))

# ---------------------------------------------------------------- Data_Gathering.lua
herb_ids = [int(i) for i, v in tg.items() if v[1] == "Herb" and i in gath and gath[i]]
ore_ids = [2770, 2771, 2772, 2775, 2776, 3858, 7911, 10620, 11370, 248815, 249391, 249425, 249426]


def gather_rows(ids):
    out = []
    for i in ids:
        objs = gath.get(str(i)) or []
        rows = []
        for name, skill, loc, cnt, outof in objs:
            if not outof:
                continue
            zs = []
            for z in loc.split("/"):
                if z and not z.startswith("-") and int(z) not in zs:
                    zs.append(int(z))
            rows.append((name, skill, zs, round(cnt / outof, 4), outof))
        out.append((i, rows))
    return out


with open(OUT + "Data_Gathering.lua", "w", encoding="utf-8") as f:
    f.write("-- Generated by build_data.py - do not edit by hand.\n")
    f.write("-- entry = {itemId, {{nodeName, skillRequired, {zoneIds}, itemDropRateFromNode, sampleSize}, ...}}\n")
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\n")
    for key, ids in (("herbs", herb_ids), ("ores", ore_ids)):
        f.write("FG.Data.%s = {\n" % key)
        for i, rows in gather_rows(ids):
            f.write("{%d,{" % i)
            f.write(",".join("{%s,%d,{%s},%s,%d}" % (q(n), s, ",".join(map(str, z)), num(r), o)
                             for n, s, z, r, o in rows))
            f.write("}},\n")
        f.write("}\n")
print("herbs", len(herb_ids), "ores", len(ore_ids))

for fn in os.listdir(OUT):
    print(fn, os.path.getsize(OUT + fn))
