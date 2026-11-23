"""Quick check of the leveling planner maths (same rules as Capitalism/Leveling.lua) on the shipped snapshot prices."""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism")
core = open(os.path.join(ROOT, "Data_Core.lua"), encoding="utf8").read()


def block(name, end):
    a = core.index(name + " = {")
    return core[a:core.index(end, a)] if end else core[a:]


snap = {int(k): int(v) for k, v in re.findall(r"\[(\d+)\]=(\d+)", block("D.snap", "D.vendorBuy"))}
vb = {int(k): int(v) for k, v in re.findall(r"\[(\d+)\]=(\d+)", block("D.vendorBuy", None))}
lev = open(os.path.join(ROOT, "Data_Leveling.lua"), encoding="utf8").read()
for i, p in re.findall(r"\[(\d+)\]=(\d+),", lev[lev.index("D.levelSnap"):]):
    snap.setdefault(int(i), int(p))
names = {int(m.group(1)): m.group(2) for m in re.finditer(r'\[(\d+)\]="((?:[^"\\]|\\.)*)"', block("D.names", "D.snap"))}


def price(i):
    p, v = snap.get(i), vb.get(i)
    if v and (not p or v < p):
        return v
    return p


key = sys.argv[1] if len(sys.argv) > 1 else "leatherworking"
a = lev.index('["%s"]={' % key)
b = lev.index("\n},", a)
recs = []
for line in lev[a:b].split("\n")[1:]:
    m = re.match(r'\{(\d+),"(.*?)",(\d+),(\d+),(\d+),(\d+),(\d+),(\d+),([\d.]+),(\d+),\{(.*)\}\},', line)
    if not m:
        continue
    sid, name, L, O, Y, G, Z, prod, yld, src, reag = m.groups()
    L, Y, G, Z = int(L), int(Y), int(G), int(Z)
    Y = max(Y, L); G = max(G, Y); Z = max(Z, G)
    if Z <= Y or int(src) != 1:
        continue
    rg = [(int(x), int(y)) for x, y in re.findall(r"\{(\d+),(\d+)\}", reag)]
    cost = 0
    ok = True
    for i, q in rg:
        p = price(i)
        if p is None:
            ok = False
            break
        cost += p * q
    if ok:
        recs.append(dict(name=name, L=L, Y=Y, G=G, Z=Z, cost=cost, net=cost))
print(key, "usable trainer recipes with prices:", len(recs))
cur = None
steps = []
for s in range(1, 300):
    best = None
    for r in recs:
        if s < r["L"] or s >= r["Z"]:
            continue
        ch = 1.0 if s < r["Y"] else (r["Z"] - s) / (r["Z"] - r["Y"])
        k = r["net"] / ch * (1.15 if ch < 1 else 1) + (1 - ch) * 0.001
        if best is None or k < best[0]:
            best = (k, r, ch)
    if not best:
        if cur is None or cur["gap"] is False:
            cur = dict(gap=True, s0=s, s1=s + 1)
            steps.append(cur)
        else:
            cur["s1"] = s + 1
        continue
    k, r, ch = best
    if cur and not cur["gap"] and cur["r"] is r:
        cur["s1"] = s + 1
        cur["n"] += 1 / ch
        cur["cost"] += r["cost"] / ch
    else:
        cur = dict(gap=False, r=r, s0=s, s1=s + 1, n=1 / ch, cost=r["cost"] / ch)
        steps.append(cur)
total = 0
for st in steps:
    if st["gap"]:
        print("  %3d-%3d  (no priced recipe)" % (st["s0"], st["s1"]))
    else:
        total += st["cost"]
        print("  %3d-%3d  %-34s x%-4d  %8.1fg" % (st["s0"], st["s1"], st["r"]["name"][:34], round(st["n"] + 0.49), st["cost"] / 10000))
print("total %.1fg" % (total / 10000))
