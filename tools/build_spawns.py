"""Builds Capitalism/Data_Spawns.lua: where ore veins, herbs and skinnable beasts are, as a few hot spots per zone.
Source: Wowhead (Forever) object and NPC pages, spawn coordinates (g_mapperData), reduced in the browser to 1 percent grid cells
(x, y, count) and saved as tools/data/Capitalism_gather_spawns*.json, with the names in tools/data/Capitalism_gather_objs.json.

For every (name, zone) the cells are grouped into hot spots (weighted k-means, so thick areas get a hot spot each) and the hot spots are put
in a loop order (nearest neighbour, then 2-opt), so a route can walk them one after the other and start again.
    nodeSpawns[name] = { [zoneId] = { total, x1, y1, x2, y2, ... } }      x, y in percent of the zone map, in loop order"""
import glob, json, math, os, random

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
OUT = os.path.join(HERE, "..", "Capitalism", "Data_Spawns.lua")
random.seed(7)


def kmeans(points, k, iters=30):
    """points: [(x, y, w)]"""
    if len(points) <= k:
        return [(x, y, w) for x, y, w in points]
    # start from the heaviest cells spread apart (farthest point seeding)
    pts = sorted(points, key=lambda p: -p[2])
    cent = [pts[0][:2]]
    while len(cent) < k:
        best, bd = None, -1
        for x, y, w in pts[:400]:
            d = min((x - cx) ** 2 + (y - cy) ** 2 for cx, cy in cent) * (0.5 + w)
            if d > bd:
                best, bd = (x, y), d
        cent.append(best)
    for _ in range(iters):
        groups = [[] for _ in cent]
        for p in points:
            i = min(range(len(cent)), key=lambda c: (p[0] - cent[c][0]) ** 2 + (p[1] - cent[c][1]) ** 2)
            groups[i].append(p)
        new = []
        for g, c in zip(groups, cent):
            if not g:
                new.append(c)
                continue
            w = sum(p[2] for p in g)
            new.append((sum(p[0] * p[2] for p in g) / w, sum(p[1] * p[2] for p in g) / w))
        if new == cent:
            break
        cent = new
    out = []
    for g, c in zip(groups, cent):
        w = sum(p[2] for p in g)
        if w:
            out.append((c[0], c[1], w))
    return out


def loop_order(pts):
    """pts: [(x, y, w)] -> same points in a short loop order"""
    if len(pts) <= 3:
        return pts
    d = lambda a, b: math.hypot(a[0] - b[0], a[1] - b[1])
    order = [min(pts, key=lambda p: p[0])]
    rest = [p for p in pts if p is not order[0]]
    while rest:
        nxt = min(rest, key=lambda p: d(order[-1], p))
        order.append(nxt)
        rest.remove(nxt)
    improved = True
    while improved:                                      # 2-opt on the closed loop
        improved = False
        n = len(order)
        for i in range(n - 1):
            for j in range(i + 2, n):
                a, b = order[i], order[i + 1]
                c, e = order[j], order[(j + 1) % n]
                if a is e:
                    continue
                if d(a, c) + d(b, e) < d(a, b) + d(c, e) - 1e-9:
                    order[i + 1:j + 1] = reversed(order[i + 1:j + 1])
                    improved = True
    return order


def hotspots(cells, total):
    k = max(3, min(14, round(math.sqrt(total) * 0.9)))
    pts = [(x, y, c) for x, y, c in cells]
    hs = kmeans(pts, k)
    # a hot spot with almost nothing in it is not worth a stop
    keep = [h for h in hs if h[2] >= max(1, 0.03 * total)]
    return loop_order(keep or hs)


def merge(parts):
    """parts: list of {zone: {n, cells}} -> {zone: (n, cells)}"""
    out = {}
    for part in parts:
        for z, v in part.items():
            if not str(z).lstrip("-").isdigit() or not isinstance(v, dict) or "cells" not in v:
                continue                                  # "parent" and other non-zone keys of the page data
            e = out.setdefault(int(z), [0, []])
            e[0] += v["n"]
            e[1] += v["cells"]
    return out


objs = json.load(open(os.path.join(DATA, "Capitalism_gather_objs.json"), encoding="utf8"))
names = {}                                               # object id -> node name
for item, lists in objs.items():
    for lv, lst in lists.items():
        if isinstance(lst, list):
            for x in lst:
                if x["count"] / max(x["outof"], 1) >= 0.5:
                    names[x["id"]] = x["name"]

spawns = {}
for fn in sorted(glob.glob(os.path.join(DATA, "Capitalism_gather_spawns*.json"))):
    spawns.update(json.load(open(fn, encoding="utf8")))

byName = {}
for oid, zones in spawns.items():
    nm = names.get(int(oid))
    if nm and zones:
        byName.setdefault(nm, []).append(zones)

# skinnable beasts: spawn points of the chosen beasts (by name), and the low-level beasts the market data does not have
skinFile = os.path.join(DATA, "Capitalism_skin_data.json")
low = []
if os.path.exists(skinFile):
    sd = json.load(open(skinFile, encoding="utf8"))
    for rec in sd["np1"].values():
        if rec["spawns"]:
            byName.setdefault(rec["name"], []).append(rec["spawns"])
    mobs = {}
    for item, lst in sd["sk1"].items():
        for m in lst:
            zs = [z for z in (m.get("loc") or []) if z > 0]
            if m.get("cls") != 0 or not zs or "min" not in m:
                continue
            e = mobs.setdefault(m["id"], {"name": m["name"], "min": m["min"], "max": m["max"], "zones": zs, "outof": 0})
            e["outof"] = max(e["outof"], m["outof"])
    low = sorted([m for m in mobs.values() if m["max"] <= 17], key=lambda m: (m["min"], -m["outof"]))

lines = ["-- Generated by build_spawns.py - do not edit by hand.",
         "-- nodeSpawns[node name] = { [zoneId] = { total spawns, x1, y1, x2, y2, ... } }  hot spots in loop order, x, y in percent of the zone map",
         "local ADDON, FG = ...", "FG.Data = FG.Data or {}", "FG.Data.nodeSpawns = {"]
count = 0
for nm in sorted(byName):
    zones = merge(byName[nm])
    parts = []
    for z in sorted(zones):
        total, cells = zones[z]
        if total < 3:
            continue
        hs = hotspots(cells, total)
        coords = ",".join("%.1f,%.1f" % (x, y) for x, y, _ in hs)
        parts.append("[%d]={%d,%s}" % (z, total, coords))
        count += len(hs)
    if parts:
        lines.append('[%s]={%s},' % (json.dumps(nm), ",".join(parts)))
lines.append("}")
lines.append("-- mobsLow = { {name, min level, max level, {zoneIds}, kills seen}, ... }  beasts of level 17 and under (skinning)")
lines.append("FG.Data.mobsLow = {")
for m in low:
    lines.append("{%s,%d,%d,{%s},%d}," % (json.dumps(m["name"]), m["min"], m["max"], ",".join(str(z) for z in m["zones"][:4]), m["outof"]))
lines.append("}")
# vendors that sell the items the planner buys from vendors (Wowhead "sold by" lists)
vfile = os.path.join(DATA, "Capitalism_vendor_sellers.json")
if os.path.exists(vfile):
    vs = json.load(open(vfile, encoding="utf8"))
    lines.append("-- vendorSellers[itemId] = { {npcId, name, {zoneIds}, reaction of the Alliance, reaction of the Horde (false: none)}, ... }")
    lines.append("FG.Data.vendorSellers = {")
    for item in sorted(vs, key=int):
        rows = []
        for v in vs[item] or []:
            zones = [z for z in (v.get("loc") or []) if z > 0]
            react = v.get("react") or [None, None]
            def r(x):
                return "false" if x is None else str(int(x))
            rows.append("{%d,%s,{%s},%s,%s}" % (v["id"], json.dumps(v["name"]), ",".join(str(z) for z in zones[:3]), r(react[0]), r(react[1])))
        lines.append("[%s]={%s}," % (item, ",".join(rows)))
    lines.append("}")
open(OUT, "w", encoding="utf8", newline="\n").write("\n".join(lines) + "\n")
print("nodes:", len(byName), "hot spots:", count, "low-level beasts:", len(low))
