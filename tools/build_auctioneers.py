"""Reads the auctioneers that /cap dir export wrote to the saved variables (CapitalismDB.dirExport: id|name|faction|zone,x,y;zone,x,y#...) and keeps them in
tools/data/auctioneers.json, which build_vendor_seed.py writes into Capitalism/Data_Vendors.lua as FG.Data.auctioneers.
Usage: build_auctioneers.py <path to WTF/Account/<account>/SavedVariables/Capitalism.lua>"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "data", "auctioneers.json")

text = open(sys.argv[1], encoding="utf8", errors="ignore").read()
m = re.search(r'\["dirExport"\] = "(.*?)",\n', text, re.S)
if not m:
    sys.exit("no dirExport in that file: run /cap dir export in the game and /reload")
rows = []
for chunk in m.group(1).split("#"):
    if not chunk:
        continue
    npc, name, fac, spots = chunk.split("|")
    rows.append([int(npc), name.replace("\\", ""), fac, [[int(z), float(x), float(y)] for z, x, y in (s.split(",") for s in spots.split(";"))]])
rows.sort(key=lambda r: r[0])
json.dump(rows, open(OUT, "w", encoding="utf8"), ensure_ascii=False, indent=0)
print(len(rows), "auctioneers")
