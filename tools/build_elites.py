"""Builds Capitalism/Data_Elites.lua:
  eliteMobs[name]  = { health (0 = unknown), { [zone] = packed points }, { [zone] = how many are up at once } }   (open world)
  dungeonBeasts[instance zone] = { { name, count per clear, elite 0/1, health }, ... }
  dungeonEntrances[instance zone] = { name, outdoor zone, x, y }
Facts read offline: QuestieDB on disk (spawns, patrol paths, dungeon entrances), Data_Skinning.lua (levels, class, loot sample
sizes), Wowhead health values gathered by hand (WOWHEAD_HP below)."""
import sys, re, os, json, statistics
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import qdb

ADDONS = r"C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns"
A = os.path.join(ADDONS, "Capitalism")
db = qdb.Load(os.path.join(ADDONS, "QuestieDB", "QuestieDB_Forever.toc"))

WOWHEAD_HP = dict(map(int, kv.split(":")) for kv in (
    "11785:4755,11786:4953,12801:32370,10882:2559,728:4801,7040:7359,7044:7113,7041:5319,2757:11075,11885:35532,193:6876,6130:7727,"
    "12800:31440,12802:22659,7436:8352,7435:8097,5056:1452,5756:1452,6498:7842,6129:5319,6131:5691,12121:9156,12122:9156,2635:4185,"
    "10321:31440,10992:2865,7043:6030,9461:7599,7977:6702,4887:804,7462:18312,6499:8097,731:5577,3653:1452,12803:323700,10663:17226,"
    "8718:48832,5224:5757,5225:5970,8196:6645,1225:1452,6502:7599,1045:8613,1047:9156,1046:7107,4512:1020,7045:7842,1048:9432,"
    "1050:9711,4304:1110,2726:5544,10664:36624,7046:8613,10737:13734,10741:13734,335:1584,11357:3052,10662:16194,6503:7599,"
    "6501:7359,1756:6104,4374:9432,730:5320,13602:3831,6504:7842,8198:7113,6500:7842,2681:6876,1049:7770").split(","))

# raids and battlegrounds: no farming runs there
NOT_DUNGEON = {1977, 2677, 2717, 3428, 3429, 2159, 2597}
# single bosses of a dungeon (one per clear): the loot samples of the others are counted against theirs
ANCHORS = {
    209: ["Razorclaw the Butcher", "Rethilgore", "Odo the Blindwatcher", "Fenrus the Devourer", "Wolf Master Nandos"],
    491: ["Agathelos the Raging"], 718: ["Kresh", "Skum"], 719: ["Ghamoo-ra", "Aku'mai"], 2100: ["Rotgrip"],
    1477: ["Hazzas", "Morphaz", "Weaver", "Dreamscythe"],
    1583: ["Gyth", "Gizrul the Slavener", "Halycon", "Overlord Wyrmthalak", "Solakar Flamewreath"],
}
DEFAULT_TOP = 10          # no boss to count against: the most killed beast of the dungeon is taken as 10 a clear
MAX_COUNT = 30

src = open(os.path.join(A, "Data_Skinning.lua"), encoding="utf-8").read()
rows = re.findall(r'^\{"([^"]+)",(\d+),(\d+),\{([^}]*)\},(\d+),(\d+),', src, re.M)
core = open(os.path.join(A, "Data_Core.lua"), encoding="utf-8").read()
inst = {int(z) for z in re.findall(r"\[(\d+)\]=true", core.split("D.instances = {")[1].split("}")[0])}

# NPC ids by name
ids = sorted({int(m.group(1)) for k in db.kv for m in [re.match(r"X-Npc-(\d+)-S$", k)] if m})
byName = {}
for i in ids:
    r = db.row("Npc", i)
    n = r.get(1); n = n.decode() if isinstance(n, bytes) else n
    byName.setdefault(n, []).append((i, r))


def asmap(v):
    if isinstance(v, list): return {k + 1: x for k, x in enumerate(v)}
    return v or {}


def pack(x, y): return round(x * 10) * 1001 + round(y * 10)


def ok(p): return isinstance(p, list) and len(p) >= 2 and isinstance(p[0], (int, float)) and isinstance(p[1], (int, float)) and p[0] >= 0 and p[1] >= 0


def thin(pts, n):
    if len(pts) <= n: return pts
    step = len(pts) / n
    return [pts[int(k * step)] for k in range(n)]


# named beasts that are one of a kind: the data lists every place one can appear, but there is only ever one (and it comes back slowly)
UNIQUE = {"Arikara", "Bhag'thera", "Blacklash", "Carnage", "Emberstrife", "Gammerita", "Ghostmaw", "King Bangalash", "Krek the Noxious",
          "Lord Lakmaeran", "Occulus", "Ol' Sooty", "Ombassa", "Scryer", "Shy-Rotam", "Sian-Rotam", "Singe", "Spellmaw", "Manaclaw",
          "Stormheart", "Tethis", "The Abominable Greench", "Tick", "Elder Saltwater Crocolisk", "Enraged Panther", "Phantim",
          "Frenzied Black Drake", "Subdued Dragonspawn", "Agathelos the Raging"}
CITIES = {1519, 1537, 1637, 1638, 1497, 1657}       # guards and city pets: nothing to farm
elite_rows, dungeon, done = [], {}, set()
for name, minL, maxL, zones, cls, sample in rows:
    zs = [int(z) for z in zones.split(",") if z]
    sample = int(sample)
    if sample < 30: continue
    for z in zs:
        if z in inst and z not in NOT_DUNGEON:
            dungeon.setdefault(z, []).append((name, int(minL), int(maxL), int(cls), sample))
    if cls != "1" or name in done: continue
    done.add(name)
    npcs = byName.get(name, [])
    pts, live, hp = {}, {}, 0
    for i, r in npcs:
        if i in WOWHEAD_HP and not hp: hp = WOWHEAD_HP[i]
        for z, sp in asmap(db.field("Npc", i, 7, r)).items():
            z = int(z)
            if z in inst or z in CITIES: continue
            good = [p for p in (sp or []) if ok(p)]
            live[z] = live.get(z, 0) + len(good)
            pts.setdefault(z, []).extend(good)
        for z, paths in asmap(db.field("Npc", i, 8, r)).items():           # the patrol paths of beasts that walk about
            z = int(z)
            if z in inst or z in CITIES: continue
            for path in (paths or []):
                pts.setdefault(z, []).extend(thin([p for p in (path or []) if ok(p)], 12))
    if not pts: continue
    zp = {}
    for z, plist in pts.items():
        if live.get(z, 0) < 1: continue
        seen, packed = set(), []
        for x, y in plist:
            k = pack(x, y)
            if k not in seen: seen.add(k); packed.append(k)
        zp[z] = thin(packed, 40)
    if name in UNIQUE:
        for z in zp: live[z] = 1
    if zp:
        elite_rows.append('["%s"]={%d,{%s},{%s}}' % (name.replace('"', '\\"'), hp,
            ",".join("[%d]={%s}" % (z, ",".join(map(str, v))) for z, v in sorted(zp.items())),
            ",".join("[%d]=%d" % (z, live[z]) for z in sorted(zp))))

# dungeon entrances (QuestieDB support file: { name, alt ids, parent zone, {{zone, x, y}, ...} })
dtxt = open(os.path.join(ADDONS, "QuestieDB", "support", "Forever", "Zones", "dungeons.lua"), encoding="utf-8").read()
ent = {}
for m in re.finditer(r'\[(\d+)\]\s*=\s*\{"([^"]+)",(?:\{[^}]*\}|nil),(\d+),\{\{(\d+),\s*([\d.]+),\s*([\d.]+)\}', dtxt):
    ent[int(m.group(1))] = (m.group(2), int(m.group(4)), float(m.group(5)), float(m.group(6)))

drows, erows, report = [], [], []
for z, lst in sorted(dungeon.items()):
    if z not in ent: report.append("no entrance for %d" % z); continue
    samples = {n: s for n, _, _, _, s in lst}
    anchors = [samples[a] for a in ANCHORS.get(z, []) if a in samples]
    runs = max(anchors) if anchors else max(samples.values()) / DEFAULT_TOP
    beasts = []
    for name, minL, maxL, cls, s in sorted(lst, key=lambda r: -r[4]):
        if cls in (2, 4): continue                                   # rare spawns: not there every clear
        cnt = 1 if name in ANCHORS.get(z, []) else max(1, min(MAX_COUNT, round(s / runs)))
        hp = 0
        for i, r in byName.get(name, []):
            if i in WOWHEAD_HP: hp = WOWHEAD_HP[i]; break
        beasts.append('{"%s",%d,%d,%d}' % (name.replace('"', '\\"'), cnt, 1 if cls == 1 else 0, hp))
        report.append("%5d %-28s x%-2d %s" % (z, name, cnt, "elite" if cls == 1 else ""))
    drows.append("[%d]={%s}" % (z, ",".join(beasts)))
    n, pz, x, y = ent[z]
    erows.append('[%d]={"%s",%d,%s,%s}' % (z, n.replace('"', '\\"'), pz, x, y))

with open(os.path.join(A, "Data_Elites.lua"), "w", encoding="utf-8", newline="\n") as f:
    f.write("-- Generated by build_elites.py - do not edit by hand.\n")
    f.write("-- eliteMobs[name] = { health (0 = unknown), { [zone] = packed points: spawns and patrol paths }, { [zone] = beasts up at once } }\n")
    f.write("-- dungeonBeasts[instance] = { { name, beasts in one clear (estimated from loot samples), elite 0/1, health (0 = unknown) }, ... }\n")
    f.write("-- dungeonEntrances[instance] = { name, outdoor zone, x, y }\n")
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\n")
    f.write("FG.Data.eliteMobs = {\n" + ",\n".join(elite_rows) + "\n}\n")
    f.write("FG.Data.dungeonBeasts = {\n" + ",\n".join(drows) + "\n}\n")
    f.write("FG.Data.dungeonEntrances = {\n" + ",\n".join(erows) + "\n}\n")
print("elite beasts", len(elite_rows), "dungeons", len(drows))
print("\n".join(report))
