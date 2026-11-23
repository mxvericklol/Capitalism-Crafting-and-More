"""Shared by build_crates.py: parse the scraped crate data and map item names to ids."""
import json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))


def load_names():
    txt = open(os.path.join(HERE, "..", "Capitalism", "Data_Core.lua"), encoding="utf8").read()
    a = txt.index("D.names = {")
    seg = txt[a:txt.index("D.snap", a)]
    names = {}
    for m in re.finditer(r'\[(\d+)\]="((?:[^"\\]|\\.)*)"', seg):
        names[m.group(2).replace('\\"', '"')] = int(m.group(1))
    mk = json.load(open(os.path.join(HERE, "data", "ForeverGold_recipe_market.json"), encoding="utf8"))
    for x in mk:
        names.setdefault(x["name"], x["id"])
    extra = os.path.join(HERE, "data", "ForeverGold_crate_items.json")
    if os.path.exists(extra):
        for k, v in json.load(open(extra, encoding="utf8")).items():
            names[k] = v
    return names


def load_crates():
    raw = json.load(open(os.path.join(HERE, "data", "ForeverGold_crates.json"), encoding="utf8"))
    crates = []
    for cid, text in raw.items():
        if not cid.isdigit():
            continue
        parts = text.split(" | ")
        name, quality, lvl = parts[0], int(parts[1]), int(parts[2])
        body = " | ".join(parts[3:])
        if cid == "248683":
            bundles = ["20 Copper Ore", "20 Tin Ore"]           # page text carried comments; read by hand
        else:
            body = re.split(r"Crafting Reagent", body)[0]
            bundles = [x.strip() for x in body.split(" ; ") if x.strip() and x.strip() != ">"]
        parsed = []
        for b in bundles:
            m = re.match(r"(\d+) (.+)$", b)
            if m:
                parsed.append((int(m.group(1)), m.group(2).strip()))
        tier = 1
        for i, t in enumerate(("Apprentice", "Journeyman", "Expert", "Artisan")):
            if name.startswith(t) or (" " + t + " ") in (" " + name + " "):
                tier = i + 1
        crates.append({"id": int(cid), "name": name, "quality": quality, "lvl": lvl, "tier": tier, "bundles": parsed})
    return crates


if __name__ == "__main__":
    names = load_names()
    crates = load_crates()
    need = sorted({n for c in crates for _, n in c["bundles"]})
    print(len(crates), "crates;", len(need), "bundle items;", "missing:")
    print([n for n in need if n not in names])
    print([c["name"] for c in crates if not c["bundles"]])
