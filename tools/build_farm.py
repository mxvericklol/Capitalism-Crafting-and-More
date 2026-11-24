"""Builds Capitalism/Data_Farm.lua: the exact spawn points of ore veins, herbs and skinnable beasts, for the farming routes.
Sources (tools/data):
  Capitalism_farm_objects.json  {object id: {zone id: [[x, y], ...]}}   Wowhead object pages (full 0.1 percent precision)
  Capitalism_obj_names.json     {object id: node name}
  Capitalism_farm_mobs.json     {npc id: {zone id: [[x, y], ...]}}      Wowhead npc pages (when pulled); until then the 1 percent
                                 cells of Capitalism_skin_data.json (np1) are used
Points of the same node name in the same zone are merged (ids that differ only by where they are), points closer than 0.3 percent are
one spawn, and each point is stored as one number: round(x * 10) * 1001 + round(y * 10).
    farmNodes[node name][zone id] = { packed points }
    farmMobs[beast name][zone id]  = { packed points }"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
OUT = os.path.join(HERE, "..", "Capitalism", "Data_Farm.lua")
MERGE = 0.3


def load(name):
    p = os.path.join(DATA, name)
    return json.load(open(p, encoding="utf8")) if os.path.exists(p) else None


def dedupe(points):
    kept = []
    grid = {}
    for x, y in sorted(points):
        gx, gy = int(x / MERGE), int(y / MERGE)
        near = False
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for qx, qy in grid.get((gx + dx, gy + dy), ()):
                    if (qx - x) ** 2 + (qy - y) ** 2 < MERGE ** 2:
                        near = True
                        break
                if near:
                    break
            if near:
                break
        if not near:
            kept.append((x, y))
            grid.setdefault((gx, gy), []).append((x, y))
    return kept


def pack(points):
    return ",".join(str(round(x * 10) * 1001 + round(y * 10)) for x, y in points)


def merge_by_name(records, names):
    out = {}
    for rid, zones in records.items():
        nm = names.get(rid)
        if not nm:
            continue
        for z, pts in zones.items():
            if not z.lstrip("-").isdigit() or int(z) <= 0:
                continue
            out.setdefault(nm, {}).setdefault(int(z), []).extend((float(p[0]), float(p[1])) for p in pts)
    return out


objs = load("Capitalism_farm_objects.json")
onames = load("Capitalism_obj_names.json")
nodes = merge_by_name(objs, onames)

mobs = {}
info = {}                                   # beast name -> { level, hp }
loot = {}                                   # beast name -> { item id: [kills weighted chance, stack] }
mob_file = load("Capitalism_farm_mobs.json")        # { npc id: { z: { zone: [[x, y]] }, hp, lv, d: [[item, count, outof, min, max]], s: [...] } }
mob_ids = load("Capitalism_mob_ids.json") or {}     # { npc id: { n: name, a, b, o } }
if mob_file:
    recs = {}
    for nid, rec in mob_file.items():
        nm = (mob_ids.get(nid) or {}).get("n")
        if not nm:
            continue
        recs.setdefault(nm, []).append((nid, rec))
    for nm, lst in recs.items():
        for nid, rec in lst:
            for z, pts in rec["z"].items():
                if int(z) > 0:
                    mobs.setdefault(nm, {}).setdefault(int(z), []).extend((float(p[0]), float(p[1])) for p in pts)
        # level and health: the average over the ids of that name; loot: weighted by the kills it was counted in
        lv = [r["lv"] for _, r in lst if r.get("lv")]
        hp = [r["hp"] for _, r in lst if r.get("hp")]
        if lv or hp:
            info[nm] = (round(sum(lv) / len(lv)) if lv else 0, round(sum(hp) / len(hp)) if hp else 0)
        acc = {}
        total = sum(max(r["s"][0][2] if r["s"] else 0, r["d"][0][2] if r["d"] else 0) for _, r in lst) or 1
        for _, r in lst:
            for row in r["d"] + r["s"]:
                item, count, outof, smin, smax = row
                a = acc.setdefault(item, [0, 0, 0])
                a[0] += count
                a[1] += outof
                a[2] = max(a[2], (smin + smax) / 2)
        # the skin tab and the loot tab can both list an item: keep the larger chance
        best = {}
        for _, r in lst:
            seen = {}
            for row in r["d"] + r["s"]:
                item, count, outof, smin, smax = row
                if outof and count / outof > seen.get(item, (0,))[0]:
                    seen[item] = (count / outof, (smin + smax) / 2, outof)
            for item, (rate, stack, outof) in seen.items():
                b = best.setdefault(item, [0, 0, 0])
                b[0] += rate * outof
                b[1] += outof
                b[2] = max(b[2], stack)
        loot[nm] = {item: (b[0] / b[1], b[2]) for item, b in best.items() if b[1] and b[0] / b[1] >= 0.004}
    source = "exact (beasts of level 30 and up), 1 percent cells for the rest"
    # beasts the page pull did not cover keep the 1 percent cells of the first pull
    sk = load("Capitalism_skin_data.json")
    for rec in sk["np1"].values():
        if rec["name"] in mobs:
            continue
        for z, v in rec["spawns"].items():
            if not str(z).lstrip("-").isdigit() or not isinstance(v, dict) or "cells" not in v or int(z) <= 0:
                continue
            mobs.setdefault(rec["name"], {}).setdefault(int(z), []).extend((c[0], c[1]) for c in v["cells"])
else:
    sk = load("Capitalism_skin_data.json")
    for rec in sk["np1"].values():
        for z, v in rec["spawns"].items():
            if not str(z).lstrip("-").isdigit() or not isinstance(v, dict) or "cells" not in v or int(z) <= 0:
                continue
            mobs.setdefault(rec["name"], {}).setdefault(int(z), []).extend((c[0], c[1]) for c in v["cells"])
    source = "1 percent cells"

# chance drops of nodes: the stones and gems a vein can give (item pages, "mined from object")
extra = {}
items_file = load("Capitalism_farm_items.json")           # { item id: { o: [[object id, object name, count, outof]] } }
if items_file:
    for iid, rec in items_file.items():
        for oid, oname, count, outof in rec["o"]:
            if outof >= 30 and count > 0:
                e = extra.setdefault(oname, {}).setdefault(int(iid), [0, 0])
                e[0] += count
                e[1] += outof

# everything a node gives, from the loot table on its object page: chance and the size of the stack. The page only gives the range of
# a stack (1 to 3 for most herbs), not how often each size comes, so a stack is counted a little under the middle of the range.
STACK_POS = 0.35
yields = load("Capitalism_node_yields.json") or {}      # { object id: [[item, count, outof, min, max]] }
loot_by_node = {}
for oid, rows in yields.items():
    nm = names_by_obj = onames.get(oid)
    if not nm or not rows:
        continue
    outof = max(r[2] for r in rows)
    # some pages count the opens of a whole loot pool (Mithril Deposit: 242,000 opens, 22,000 Mithril Ore): the main item is then taken
    # to drop about 95 percent of the time, as it does everywhere else, and the number of opens is worked out from that
    main = max(r[1] for r in rows)
    if main / outof < 0.5:
        outof = main / 0.95
    e = loot_by_node.setdefault(nm, {"outof": 0, "items": {}})
    e["outof"] += outof
    for item, count, o, smin, smax in rows:
        it = e["items"].setdefault(item, [0, 0.0])
        it[0] += count
        it[1] += count * (smin + (smax - smin) * STACK_POS)

lines = ["-- Generated by tools/build_farm.py - do not edit by hand.",
         "-- farmNodes[node name][zone id] = packed points, x and y in tenths of a percent of the zone map: round(x * 10) * 1001 + round(y * 10)",
         "-- farmMobs[beast name][zone id] = packed points (spawn positions: " + source + ")",
         "local ADDON, FG = ...", "FG.Data = FG.Data or {}"]
total = 0
for var, table_ in (("farmNodes", nodes), ("farmMobs", mobs)):
    lines.append("FG.Data.%s = {" % var)
    for nm in sorted(table_):
        parts = []
        for z in sorted(table_[nm]):
            pts = dedupe(table_[nm][z])
            if len(pts) < 2:
                continue
            total += len(pts)
            parts.append("[%d]={%s}" % (z, pack(pts)))
        if parts:
            lines.append("[%s]={%s}," % (json.dumps(nm), ",".join(parts)))
    lines.append("}")
lines.append("-- mobInfo[beast name] = { level, health }")
lines.append("FG.Data.mobInfo = {")
for nm in sorted(info):
    lines.append("[%s]={%d,%d}," % (json.dumps(nm), info[nm][0], info[nm][1]))
lines.append("}")
lines.append("-- mobLoot[beast name] = { item id, chance, average stack, ... }  everything it drops (loot and skin) at 0.4 percent or more")
lines.append("FG.Data.mobLoot = {")
for nm in sorted(loot):
    if loot[nm]:
        flat = []
        for item, (rate, stack) in sorted(loot[nm].items(), key=lambda kv: -kv[1][0]):
            flat.append("%d,%.4f,%.2f" % (item, rate, stack))
        lines.append("[%s]={%s}," % (json.dumps(nm), ",".join(flat)))
lines.append("}")
lines.append("-- nodeLoot[node name] = { times looted, item id, chance, average stack, ... }  all the loot of a node (object pages)")
lines.append("FG.Data.nodeLoot = {")
for nm in sorted(loot_by_node):
    e = loot_by_node[nm]
    flat = []
    for item, (count, stacksum) in sorted(e["items"].items(), key=lambda kv: -kv[1][0]):
        if count / e["outof"] >= 0.0003:
            flat.append("%d,%.5f,%.2f" % (item, count / e["outof"], stacksum / count))
    lines.append("[%s]={%d,%s}," % (json.dumps(nm), e["outof"], ",".join(flat)))
lines.append("}")
lines.append("-- nodeExtra[node name] = { item id, chance, ... }  stones and gems a node can give (not in the herb and ore data)")
lines.append("FG.Data.nodeExtra = {")
for nm in sorted(extra):
    flat = ",".join("%d,%.5f" % (item, c / o) for item, (c, o) in sorted(extra[nm].items()))
    lines.append("[%s]={%s}," % (json.dumps(nm), flat))
lines.append("}")
open(OUT, "w", encoding="utf8", newline="\n").write("\n".join(lines) + "\n")
print("points:", total, "nodes:", len(nodes), "mobs:", len(mobs), "source:", source, "bytes:", os.path.getsize(OUT))
