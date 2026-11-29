"""Builds Capitalism/Data_Combat.lua from the Wowhead pull (tools/data/combat/capitalism_pull_npc.json, made by pull_combat.js):

  FG.Data.combatMobs = { { name, level, health (0 = unknown), class (0 normal, 1 elite), creature type, kills sampled,
                           { item, chance, stack, vendor copper, ... },    -- every drop worth listing (see KEEP_*)
                           other,                                          -- copper a kill gives from the other drops (vendor prices)
                           { item, chance, stack, vendor copper, ... },    -- what skinning it gives (per skin)
                           { [zone] = packed points } }, ... }

Chances are per kill, pulled toward zero for small samples (20 more kills of nothing), as the gathering data does.
Rare spawns, beasts of cities and instances, and beasts with no loot data are left out. Several NPCs of one name are one beast (their
spawns together; the loot of the one looted most)."""
import html, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = r"C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Capitalism"
PULL = os.path.join(HERE, "data", "combat", "capitalism_pull_npc.json")
AH = os.path.join(HERE, "data", "combat_ah_prices.json")

KEEP_RATE = 0.01            # a drop with at least this chance a kill is listed on its own (priced live in game)
KEEP_EV = 30                # ... or one that adds at least this much copper to a kill at its market price
                            # (the rest, mostly rare world drops, is folded into "other" at vendor prices)
# Random gear (green and better, not a trade good or a recipe) is always folded in at its vendor price: a few sell well, most do not, and
# the Auction House takes only a handful of each. Without it the file would list some 17,000 world drops.
RECIPE = re.compile(r"^(Pattern|Recipe|Plans|Formula|Schematic|Manual|Design):")
try:
    TRADE = {row[0] for row in json.load(open(os.path.join(HERE, "data", "combat", "capitalism_pull_list.json"), encoding="utf-8"))[0]["items"]}
except Exception:
    TRADE = set()
SHRINK = 20
CITIES = {1519, 1537, 1637, 1638, 1497, 1657}

recs = json.load(open(PULL, encoding="utf-8"))
core = open(os.path.join(ADDON, "Data_Core.lua"), encoding="utf-8").read()
inst = {int(z) for z in re.findall(r"\[(\d+)\]=true", core.split("D.instances = {")[1].split("}")[0])}
try:
    ah = json.load(open(AH, encoding="utf-8"))
    ah = {int(k): (v[0] if isinstance(v, list) and v else (v or 0)) for k, v in ah.items()}
except Exception:
    ah = {}


def fact(f, key):
    m = re.search(r"\|" + key + r": ([^|]+)", f)
    return m.group(1).strip() if m else None


def level(f):
    v = fact(f, "Level")
    if not v: return None
    n = [int(x) for x in re.findall(r"\d+", v)]
    return round(sum(n) / len(n)) if n else None


def rate(count, outof):
    return count / (outof + SHRINK) if outof > 0 else 0


def stack(row):
    return (row[3] + row[4]) / 2 if len(row) >= 5 else 1


def kills(r):
    """How many kills the loot is counted over. Every drop row has its own count (the page's total is often of another table)."""
    return max([d[2] for d in r.get("drops") or [] if len(d) > 2] + [0])


def clean(name):
    """The mob's name without its title: "Twilight Master &lt;Twilight's Hammer&gt;" -> "Twilight Master"."""
    name = html.unescape(name)
    return re.sub(r"\s*<[^>]*>\s*$", "", name).strip()


def fmt(x):
    s = ("%.4f" % x).rstrip("0").rstrip(".")
    return s[1:] if s.startswith("0.") else s


by_name, skipped = {}, {"rare": 0, "noloot": 0, "nolevel": 0, "nozone": 0}
for r in recs:
    f = r.get("facts") or ""
    cls = (fact(f, "Classification") or "Normal").lower()
    if "rare" in cls: skipped["rare"] += 1; continue
    lv = level(f)
    if not lv: skipped["nolevel"] += 1; continue
    if not kills(r): skipped["noloot"] += 1; continue
    zones = {}
    for z, pts in (r.get("zones") or {}).items():
        z = int(z)
        if z in inst or z in CITIES or not pts: continue
        zones[z] = pts
    if not zones: skipped["nozone"] += 1; continue
    name = clean(r["name"])
    e = by_name.get(name)
    if e:
        for z, pts in zones.items(): e["zones"].setdefault(z, []).extend(pts)
        if kills(r) > kills(e["rec"]): e["rec"], e["level"], e["cls"] = r, lv, cls
        continue
    by_name[name] = {"rec": r, "level": lv, "cls": cls, "zones": zones}

rows, items_kept, items_other = [], 0, 0
names = {}                  # the names of the items listed (the shipped names fill in until the game has loaded an item)
for name in sorted(by_name):
    e = by_name[name]
    r = e["rec"]
    info = r.get("items") or {}
    total = kills(r)
    drops, other = [], 0.0
    for d in r.get("drops") or []:
        iid, cnt = d[0], d[1]
        it = info.get(str(iid)) or [0, 0, 0, ""]
        sell = it[0] or 0
        price = max(it[1] or 0, ah.get(iid, 0))
        ch = rate(cnt, d[2] if len(d) > 2 and d[2] else total)
        if ch <= 0 or (sell <= 0 and price <= 0): continue
        st = stack(d)
        gear = (it[2] or 0) >= 2 and iid not in TRADE and not RECIPE.match(it[3] or "")
        if not gear and (ch >= KEEP_RATE or ch * st * max(price, sell) >= KEEP_EV):
            drops.append((iid, ch, st, sell)); items_kept += 1
            if it[3]: names[iid] = html.unescape(it[3])
        else:
            other += ch * st * sell; items_other += 1
    skin, sk_total = [], sum(s[1] for s in r.get("skin") or [])
    for s in r.get("skin") or []:
        it = info.get(str(s[0])) or [0, 0, 0, ""]
        ch = rate(s[1], s[2]) if len(s) > 2 and s[2] else s[1] / max(sk_total, 1)
        if ch >= 0.005:
            skin.append((s[0], ch, stack(s), it[0] or 0))
            if it[3]: names[s[0]] = html.unescape(it[3])
    if not drops and not skin and other <= 0: continue
    drops.sort(key=lambda x: -x[1])
    z = ",".join("[%d]={%s}" % (zz, ",".join(str(p) for p in sorted(set(pts)))) for zz, pts in sorted(e["zones"].items()))
    rows.append('{"%s",%d,%d,%d,"%s",%d,{%s},%d,{%s},{%s}}' % (
        name.replace('"', '\\"'), e["level"], r.get("hp") or 0, 1 if "elite" in e["cls"] else 0,
        (fact(r.get("facts") or "", "Type") or "").replace('"', ""), total,
        ",".join("%d,%s,%s,%d" % (i, fmt(c), fmt(s), v) for i, c, s, v in drops), round(other),
        ",".join("%d,%s,%s,%d" % (i, fmt(c), fmt(s), v) for i, c, s, v in skin), z))

out = os.path.join(ADDON, "Data_Combat.lua")
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write("-- Generated by tools/build_combat.py from the Wowhead pull - do not edit by hand.\n")
    f.write("-- combatMobs: { name, level, health, elite 0/1, type, kills sampled, { item, chance a kill, stack, vendor copper, ... }, other drops' copper,\n")
    f.write("--               { skinning: item, chance, stack, vendor copper, ... }, { [zone] = packed points (x * 1001 + y, tenths of a percent) } }\n")
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\n")
    f.write("FG.Data.combatMobs = {\n" + ",\n".join(rows) + "\n}\n")
    # the names, kept where the other data files have none
    f.write("local N = {\n" + ",\n".join('[%d]="%s"' % (i, n.replace("\\", "\\\\").replace('"', '\\"')) for i, n in sorted(names.items())) + "\n}\n")
    f.write("FG.Data.names = FG.Data.names or {}\nfor id, n in pairs(N) do if not FG.Data.names[id] then FG.Data.names[id] = n end end\n")
print("names", len(names), "| mobs", len(rows), "| drops listed", items_kept, "folded into 'other'", items_other, "| skipped", skipped,
      "| %d KB" % (os.path.getsize(out) // 1024))
