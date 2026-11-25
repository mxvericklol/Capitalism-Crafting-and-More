"""Builds tools/data/auctioneers.json (read by build_vendor_seed.py into Capitalism/Data_Vendors.lua) from the Wowhead pulls kept in
tools/data/wowhead_auctioneers.json:  { "<npc id>": { "name": ..., "faction": "<the Faction line of the NPC page>", "zones": { "<zone id>": [[x, y], ...] } } }
(the zones are Wowhead's g_mapperData of the NPC page, the faction the 'Faction:' quick fact).
Who can use an auctioneer follows its city: Stormwind, Ironforge, Darnassus -> Alliance; Orgrimmar, Undercity, Thunder Bluff -> Horde;
Gadgetzan, Booty Bay, Everlook (the neutral houses) -> both.  An NPC with no zone is left out."""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "data", "wowhead_auctioneers.json")
OUT = os.path.join(HERE, "data", "auctioneers.json")

SIDE = {"stormwind": "A", "ironforge": "A", "darnassus": "A", "exodar": "A", "gnomeregan exiles": "A",
        "orgrimmar": "H", "undercity": "H", "thunder bluff": "H", "silvermoon": "H", "darkspear trolls": "H",
        "gadgetzan": "AH", "booty bay": "AH", "everlook": "AH", "ratchet": "AH", "steamwheedle cartel": "AH"}

raw = json.load(open(SRC, encoding="utf8"))
rows = []
for npc, e in raw.items():
    zones = e.get("zones") or {}
    if not zones:
        continue
    spots = []
    for z, pts in zones.items():
        # one spot per zone: the middle of the points (the auctioneers of a house stand a few yards apart)
        x = sum(p[0] for p in pts) / len(pts)
        y = sum(p[1] for p in pts) / len(pts)
        spots.append([int(z), round(x, 1), round(y, 1)])
    fac = SIDE.get((e.get("faction") or "").lower(), "")
    rows.append([int(npc), e["name"], fac, spots])
rows.sort(key=lambda r: r[0])
json.dump(rows, open(OUT, "w", encoding="utf8"), ensure_ascii=False, indent=0)
print(len(rows), "auctioneers")
