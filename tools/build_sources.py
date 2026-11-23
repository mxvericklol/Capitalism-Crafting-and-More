"""Builds Capitalism/Data_Sources.lua: where each crafting recipe comes from.

Input : tools/data/ForeverGold_recipe_sources.json  {"lists": {profession: [item rows]}, "enrich": {itemId: {...}}}
        tools/data/ForeverGold_recipes.json         (the craft list)
Output: Capitalism/Data_Sources.lua
"""
import json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = json.load(open(os.path.join(HERE, "data", "ForeverGold_recipe_sources.json"), encoding="utf-8"))
REC = json.load(open(os.path.join(HERE, "data", "ForeverGold_recipes.json"), encoding="utf-8"))
OUT = os.path.join(ROOT, "Capitalism", "Data_Sources.lua")

lists, enrich = SRC["lists"], SRC["enrich"]


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace(chr(10), "\\n") + '"'


def norm(name):
    name = name.split(": ", 1)[-1]
    return re.sub(r"[^a-z0-9]+", " ", name.lower()).strip()


def zones_of(loc):
    if not loc:
        return []
    out = []
    for z in loc:
        if isinstance(z, int) and z > 0 and z not in out:
            out.append(z)
    return out


def fac_code(a, h):
    """0 = both factions (or unknown), 1 = Alliance only, 2 = Horde only; a / h = reaction of the Alliance / Horde"""
    ua = a in (0, 1)
    uh = h in (0, 1)
    if ua and not uh:
        return 1
    if uh and not ua:
        return 2
    return 0


def lua_zones(z):
    return "{" + ",".join(str(x) for x in z) + "}"


HORDE_QUESTS = {}
try:
    HORDE_QUESTS = json.load(open(os.path.join(HERE, "data", "ForeverGold_horde_quest_givers.json"), encoding="utf-8"))
except OSError:
    pass

QG = {"quests": {}, "items": {}}
try:
    QG = json.load(open(os.path.join(HERE, "data", "ForeverGold_quest_givers.json"), encoding="utf-8"))
except OSError:
    pass


def quest_row(qid, name, lvl):
    if qid in PLATE and QI:
        return plate_row(qid, name)
    """quest row with the NPC that hands the quest out (fields 11-12), when known"""
    g = (QG["quests"].get(str(qid)) or {}).get("g")
    if g and g.get("t") == "npc":
        return row("q", qid, name, lvl or 0, 0, zones_of(g.get("zones")), 0, 0, 0, giver=(g["name"], g["id"]))
    return row("q", qid, name, lvl or 0, 0, [], 0, 0)


# quests that start from an item (the Enchanted Thorium Platemail books are made from two dropped halves)
QI = {}
try:
    QI = json.load(open(os.path.join(HERE, "data", "ForeverGold_quest_items.json"), encoding="utf-8"))
    for k, v in QI["npcq"].items():
        if k.isdigit() and v.get("g"):
            QG["quests"][k] = v
except OSError:
    pass

PLATE = {   # quest id -> (volume, bottom half item, top half item)
    7649: ("I", 18779, 18780), 7650: ("II", 18781, 18782), 7651: ("III", 18783, 18784),
}
ZONE_NAME = {1583: "Blackrock Spire", 2557: "Dire Maul", 2017: "Stratholme", 2057: "Scholomance"}


def plate_row(qid, name):
    vol, bot, top = PLATE[qid]
    lines = ["Starts from the book |cffffd100Enchanted Thorium Platemail|r (Volume %s), made by combining two halves:" % vol]
    zs = []
    for label, it in (("Top Half", top), ("Bottom Half", bot)):
        d = QI["books"][str(it)]["drops"][0].split("/")
        npc, mob, lo, hi, loc, cl, boss, cnt, outof = d
        z = int(loc.strip("[]").split(",")[0])
        zs.append(z)
        pct = 100.0 * int(cnt) / int(outof)
        lines.append("|cffc0c0c0%s|r - %s, %s (%.1f%%)" % (label, mob, ZONE_NAME.get(z, "?"), pct))
    return row("q", qid, name, 60, 0, zs, 0, 0, 0, giver=None, extra=chr(10).join(lines))


def row(kind, i, name, mn, mx, zones, cls, value, boss=0, head=None, giver=None, extra=None):
    val = ("%.4f" % value).rstrip("0").rstrip(".") if isinstance(value, float) else str(value)
    s = "{%s,%d,%s,%d,%d,%s,%d,%s,%d" % (q(kind), i or 0, q(name or "?"), mn or 0, mx or 0,
                                       lua_zones(zones), cls or 0, val or "0", boss)
    if extra:
        s += "," + q(head or "") + "," + (q(giver[0]) if giver else "false") + "," + (str(giver[1]) if giver else "false") + "," + q(extra)
    elif giver:
        s += "," + q(head or "") + "," + q(giver[0]) + "," + str(giver[1])
    elif head:
        s += "," + q(head)
    return s + "}"


def sources_for(x):
    en = enrich.get(str(x["id"]), {})
    src = x.get("source") or []
    sm = x.get("sm") or []
    out, seen = [], set()
    facs = []

    def add(key, text, fac=0):
        if key in seen:
            return
        seen.add(key)
        out.append(text)
        facs.append(fac)

    for d in (en.get("d") or [])[:5]:
        npc, name, mn, mx, loc, cls, boss, cnt, outof = d
        rate = (cnt / outof) if outof else 0.0
        add(("d", npc), row("d", npc, name, mn, mx, zones_of(loc), cls, round(rate, 4), boss))
    for s in (en.get("s") or [])[:6]:
        npc, name, loc, react, cost, mn, mx = s
        r2 = list(react or []) + [None, None]
        add(("v", npc), row("v", npc, name, 0, 0, zones_of(loc), 0, cost if isinstance(cost, int) else 0),
            fac_code(r2[0], r2[1]))
    for s in (en.get("q") or [])[:3]:
        qid, name, lvl, side, cat = s
        add(("q", qid), quest_row(qid, name, lvl), {1: 1, 2: 2}.get(side, 0))
    for s in (en.get("o") or [])[:3]:
        oid, name, loc, cnt, outof = s
        rate = (cnt / outof) if outof else 0.0
        add(("o", oid), row("o", oid, name, 0, 0, zones_of(loc), 0, round(rate, 4)))
    for s in (en.get("p") or [])[:2]:
        npc, name, loc, mn, mx, cnt, outof = s
        rate = (cnt / outof) if outof else 0.0
        add(("p", npc), row("p", npc, name, mn, mx, zones_of(loc), 0, round(rate, 4)))

    # what the list page itself knows (used when there is no detail page data)
    for m in sm:
        t, ti, name, z = m.get("t"), m.get("ti"), m.get("n"), m.get("z")
        zs = [z] if isinstance(z, int) and z > 0 else []
        if t == 1 and ti:
            if 2 in src:
                add(("d", ti), row("d", ti, name, 0, 0, zs, 0, 0.0, 1 if m.get("bd") else 0))
            elif 5 in src:
                add(("v", ti), row("v", ti, name, 0, 0, zs, 0, 0))
        elif t == 2 and ti:
            add(("o", ti), row("o", ti, name, 0, 0, zs, 0, 0))
        elif t == 5 and ti:
            add(("q", ti), quest_row(ti, name, 0) if (str(ti) in QG["quests"] or ti in PLATE) else row("q", ti, name, 0, 0, zs, 0, 0))
    if not out:
        zs = []
        for m in sm:
            z = m.get("z")
            if isinstance(z, int) and z > 0 and z not in zs:
                zs.append(z)
        if 2 in src:
            out.append(row("w", 0, "", 0, 0, zs, 0, 0))
        elif 5 in src:
            out.append(row("g", 0, "various vendors", 0, 0, zs, 0, 0, 0, "This recipe is |cffffffffsold by|r"))
        elif 4 in src and QG["items"].get(str(x["id"])):
            iq = QG["items"][str(x["id"])]
            g = iq.get("giver")
            gz = zones_of(g.get("zones")) if g else []
            out.append(row("q", iq["qid"], iq["qname"], iq.get("qlvl") or 0, 0, gz, 0, 0, 0,
                           giver=(g["name"], g["id"]) if g and g.get("t") == "npc" else None))
            if iq.get("side") == 3:
                facs.append(0)      # one quest for both factions
            else:
                facs.append(1)      # the Alliance version of the quest
                hq = HORDE_QUESTS.get(str(x["id"]))
                hg = hq and hq.get("g")
                if hg and hg.get("t") == "npc":
                    out.append(row("q", hq["qid"], hq["qname"], iq.get("qlvl") or 0, 0, zones_of(hg.get("zones")), 0, 0, 0,
                                   giver=(hg["name"], hg["id"])))
                else:
                    out.append(row("g", 0, "the Horde version of this quest (giver not recorded yet)", 0, 0, [], 0, 0, 0,
                                   "Horde players get this quest from"))
                facs.append(2)
        elif 4 in src:
            out.append(row("g", 0, "a quest reward", 0, 0, zs, 0, 0, 0, "This recipe comes from"))
        elif 3 in src:
            out.append(row("g", 0, "a PvP vendor", 0, 0, zs, 0, 0, 0, "This recipe is bought from"))
    while len(facs) < len(out):
        facs.append(0)
    return out[:6], facs[:6]


# index recipe items by profession + normalised name
index = {}
for prof, items in lists.items():
    for x in items:
        key = (prof, norm(x["name"]))
        cur = index.get(key)
        has = str(x["id"]) in enrich
        if cur is None or (has and str(cur["id"]) not in enrich):
            index[key] = x

# ---- trainer-taught recipes (spell lists + per-spell "taught by" tables) ----
SPELLS, TRAINERS = {}, {}
try:
    SPELLS = json.load(open(os.path.join(HERE, "data", "ForeverGold_spell_lists.json"), encoding="utf-8"))
    TRAINERS = json.load(open(os.path.join(HERE, "data", "ForeverGold_trainers.json"), encoding="utf-8"))
except OSError:
    pass
spell_by_item, spell_by_name = {}, {}
for sp_prof, sp_rows in SPELLS.items():
    for sid, sname, skill, ssrc, sitem in sp_rows:
        if sitem:
            spell_by_item.setdefault((sp_prof, sitem), (sid, ssrc))
        spell_by_name.setdefault((sp_prof, sname), (sid, ssrc))


def trainer_sources(r):
    sp = spell_by_item.get((r["prof"], r["item"])) or spell_by_name.get((r["prof"], r["name"]))
    if not sp:
        return None
    sid, src = sp
    rows = TRAINERS.get(str(sid))
    if rows:
        # up to three trainers every faction can use (Alliance-only and Horde-only ones counted separately)
        seen, out, facs = set(), [], []
        per = {0: 0, 1: 0, 2: 0}
        for t in rows:
            npc, name, loc, ra, rh = t
            zs = zones_of(loc)
            key = (name, tuple(zs))
            if key in seen:
                continue
            fc = fac_code(ra, rh)
            if per[fc] >= 3:
                continue
            seen.add(key)
            per[fc] += 1
            out.append(row("t", npc, name, 0, 0, zs, 0, 0))
            facs.append(fc)
        return out, facs
    if 6 in src:
        return None          # trainer spell whose trainers were not collected
    if not src:
        return [row("g", 0, "probably known from the start or taught by a trainer", 0, 0, [], 0, 0, 0,
                    "No source is recorded on Wowhead")], [0]
    return None


n = nt = 0
with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("-- Generated by build_sources.py - do not edit by hand.\n")
    f.write("-- recipeSrc[recipeId] = {recipeItemId (0 = none), name, {{kind,id,name,minL,maxL,{zones},class,value,boss[,head]}, ...}, {faction of each source: 0 both, 1 Alliance, 2 Horde}}\n")
    f.write("local ADDON, FG = ...\nFG.Data = FG.Data or {}\nFG.Data.recipeSrc = {\n")
    for r in REC["recipes"]:
        x = index.get((r["prof"], norm(r["name"])))
        srcs, facs = sources_for(x) if x else (None, None)
        if srcs:
            f.write("[%d]={%d,%s,{\n%s},{%s}},\n" % (r["id"], x["id"], q(x["name"]), ",\n".join(srcs) + "\n",
                                                    ",".join(str(v) for v in facs)))
            n += 1
            continue
        ts = trainer_sources(r)
        if ts:
            tsrc, tfac = ts
            f.write("[%d]={0,%s,{\n%s},{%s}},\n" % (r["id"], q(r["name"]), ",\n".join(tsrc) + "\n",
                                                    ",".join(str(v) for v in tfac)))
            n += 1
            nt += 1
    f.write("}\n")
print("recipes with a source:", n, "of", len(REC["recipes"]), "(trainer/other:", nt, ")")
print(os.path.getsize(OUT), "bytes")
