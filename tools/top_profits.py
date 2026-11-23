"""Prints the best Leatherworking AH profits and vendor flips from the built-in snapshot (used for marketing images)."""
import os, re

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism")
core = open(os.path.join(ROOT, "Data_Core.lua"), encoding="utf8").read()


def block(name, end):
    a = core.index(name + " = {")
    b = core.index(end, a) if end else len(core)
    return core[a:b]


names = {int(m.group(1)): m.group(2) for m in re.finditer(r'\[(\d+)\]="((?:[^"\\]|\\.)*)"', block("D.names", "D.snap"))}
snap = {int(k): int(v) for k, v in re.findall(r"\[(\d+)\]=(\d+)", block("D.snap", "D.vendorBuy"))}
vb = {int(k): int(v) for k, v in re.findall(r"\[(\d+)\]=(\d+)", block("D.vendorBuy", None))}

rows = []
pat = re.compile(r'\{(\d+),"(\w+)",(\d+),(\d+),(\d+),(\d+),(\d+),([\d.]+),([\d.]+),(\d+),\{(.*)\}\},?')
for line in open(os.path.join(ROOT, "Data_Recipes.lua"), encoding="utf8"):
    m = pat.match(line)
    if not m:
        continue
    rid, prof, skill, item, yld, vs, vf, lo, hi, q, reag = m.groups()
    rg = [(int(a), int(b)) for a, b in re.findall(r"\{(\d+),(\d+)\}", reag)]
    cost, ok = 0, True
    for i, qq in rg:
        p, v = snap.get(i), vb.get(i)
        if v and (not p or v < p):
            p = v
        if not p:
            ok = False
            break
        cost += p * qq
    ah = snap.get(int(item))
    if not ok or not ah:
        continue
    sell = ah * int(yld) * 0.95
    rows.append(dict(prof=prof, skill=int(skill), name=names.get(int(item), "?"), cost=cost, sell=sell,
                     profit=sell - cost, lo=float(lo), hi=float(hi), q=int(q),
                     vprofit=int(vs) * int(yld) - cost))


def g(c):
    c = int(round(c)); return "%dg %ds %dc" % (c // 10000, (c // 100) % 100, c % 100)


print("LEATHERWORKING by profit (>= 3 sold/day)")
for x in sorted([x for x in rows if x["prof"] == "LW" and x["lo"] >= 3], key=lambda x: -x["profit"])[:14]:
    print(" ", x["name"], "| skill", x["skill"], "| cost", g(x["cost"]), "| sells", g(x["sell"]), "| profit", g(x["profit"]),
          "| /day", x["lo"], "-", x["hi"], "| q", x["q"])
print("VENDOR FLIPS")
for x in sorted([x for x in rows if x["vprofit"] > 0], key=lambda x: -x["vprofit"])[:10]:
    print(" ", x["prof"], x["name"], "| cost", g(x["cost"]), "| profit", g(x["vprofit"]))
