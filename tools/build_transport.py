"""Builds Capitalism/Data_Transport.lua: flight masters, ship docks and zeppelin towers with their map coordinates, and the routes
between docks. Source: Wowhead's guide "Flight Points, Zeppelins, and Ships - WoW: Forever" (updated 2026-11-18), cross-checked with the
connections listed on the Warcraft Wiki's World of Warcraft: Forever page (the routes agree). Coordinates are percent of the map named in
the "Location" column (a city's own map for its flight master and docks).
The Deeprun Tram is left out on purpose: both ends are in Alliance cities on one continent, and the guide's Ironforge coordinates do
not match the Ironforge map."""
import os

HERE = os.path.dirname(os.path.abspath(__file__))

# (flight master, place, map, x, y)
FLIGHT_ALLIANCE = """
Daelyshia|Astranaar|Ashenvale|34.4|48.0
Jarrodenus|Talrendis Point|Azshara|11.8|77.6
Caylais Moonfeather|Auberdine|Darkshore|36.4|45.6
Baritanas Skyriver|Nijel's Point|Desolace|64.6|10.6
Baldruc|Theramore|Dustwallow Marsh|67.4|51.4
Mishellena|Talonbranch Glade|Felwood|62.4|24.2
Fyldren Moonfeather|Feathermoon Stronghold|Feralas|30.2|43.2
Thyssiana|Thalanaar|Feralas|89.4|45.8
Sindrayl|Moonglade|Moonglade|48.2|67.2
Bluebell|Mount Hyjal|Mount Hyjal|55.0|82.8
Fayran Elthas|Mount Hyjal|Mount Hyjal|68.6|44.0
Cloud Skydancer|Cenarion Hold|Silithus|50.6|34.4
Teloren|Stonetalon Peak|Stonetalon Mountains|36.4|7.2
Bera Stonehammer|Gadgetzan|Tanaris|51.0|29.2
Vesprystus|Rut'theran Village|Teldrassil|58.4|94.0
Bragok|Ratchet|The Barrens|63.0|37.2
Gryfe|Marshal's Refuge|Un'Goro Crater|45.2|5.8
Maethrya|Everlook|Winterspring|62.2|36.6
Cedrik Prose|Refuge Point|Arathi Highlands|45.8|46.2
Alexandra Constantine|Nethergarde Keep|Blasted Lands|65.6|24.4
Borgus Stoutarm|Morgan's Vigil|Burning Steppes|84.4|68.2
Gryth Thurden|Ironforge|Ironforge|55.6|47.8
Felicia Maline|Darkshire|Duskwood|77.6|44.4
Khaelyn Steelwing|Light's Hope Chapel|Eastern Plaguelands|81.6|59.2
Dungar Longdrink|Stormwind City|Stormwind City|71.0|72.6
Darla Harris|Southshore|Hillsbrad Foothills|49.4|52.4
Guthrum Thunderfist|Aerie Peak|The Hinterlands|11.0|46.2
Thorgrum Borrelson|Thelsamar|Loch Modan|33.8|50.8
Ariena Stormfeather|Lakeshire|Redridge Mountains|25.6|59.6
Gretchen Mayberry|Farholde Keep|Riverglades|60.6|81.6
Lanie Reed|Thorium Point|Searing Gorge|37.8|30.6
Gyll|Booty Bay|Stranglethorn Vale|27.6|77.6
Bibilfaz Featherwhistle|Chillwind Camp|Western Plaguelands|42.8|85.2
Thor|Sentinel Hill|Westfall|56.6|52.6
Shellei Brondir|Menethil Harbor|Wetlands|9.6|59.6
"""
FLIGHT_HORDE = """
Vhulgra|Splintertree Post|Ashenvale|73.2|61.6
Andruk|Zoram'gar Outpost|Ashenvale|12.2|33.8
Kroum|Valormok|Azshara|22.0|49.6
Thalon|Shadowprey Village|Desolace|21.6|74.0
Doras|Orgrimmar|Orgrimmar|45.2|63.8
Shardi|Brackenwall Village|Dustwallow Marsh|35.6|31.8
Brakkar|Bloodvenom Post|Felwood|34.4|53.8
Shyn|Camp Mojache|Feralas|75.4|44.2
Faustron|Moonglade|Moonglade|32.2|66.4
Bluebell|Mount Hyjal|Mount Hyjal|55.0|82.8
Fayran Elthas|Mount Hyjal|Mount Hyjal|68.6|44.0
Tal|Thunder Bluff|Thunder Bluff|46.8|50.0
Runk Windtamer|Cenarion Hold|Silithus|48.8|36.6
Tharm|Sun Rock Retreat|Stonetalon Mountains|45.2|59.8
Bulkrek Ragefist|Gadgetzan|Tanaris|51.6|25.4
Devrak|The Crossroads|The Barrens|51.6|30.4
Omusa Thunderhorn|Camp Taurajo|The Barrens|44.4|59.2
Bragok|Ratchet|The Barrens|63.0|37.2
Nyse|Freewind Post|Thousand Needles|45.2|49.2
Gryfe|Marshal's Refuge|Un'Goro Crater|45.2|5.8
Yugrek|Everlook|Winterspring|60.4|36.4
Urda|Hammerfall|Arathi Highlands|73.4|36.8
Gorrik|Kargath|Badlands|2.4|44.0
Vahgruk|Flame Crest|Burning Steppes|65.6|24.2
Georgia|Light's Hope Chapel|Eastern Plaguelands|80.2|57.0
Zarise|Tarren Mill|Hillsbrad Foothills|60.2|18.6
Gorkas|Revantusk Village|The Hinterlands|81.6|81.8
Grakna|Rog'mar|Riverglades|59.6|45.0
Grisha|Thorium Point|Searing Gorge|34.8|30.8
Karos Razok|The Sepulcher|Silverpine Forest|45.6|42.6
Thysta|Grom'gol Base Camp|Stranglethorn Vale|32.6|28.4
Gringer|Booty Bay|Stranglethorn Vale|26.8|77.2
Breyk|Stonard|Swamp of Sorrows|46.0|54.6
Michael Garrett|Undercity|Undercity|63.6|48.6
"""

# docks and towers: id, from place, to place, map, x, y, kind (ship / zeppelin / ferry), who (A, H, B = both)
DOCKS = [
    ("rut-auber",  "Rut'theran Village", "Auberdine", "Teldrassil", 54.8, 97.2, "ship", "A"),
    ("auber-rut",  "Auberdine", "Rut'theran Village", "Darkshore", 33.3, 39.8, "ship", "A"),
    ("auber-sw",   "Auberdine", "Stormwind City", "Darkshore", 30.5, 40.9, "ship", "A"),
    ("sw-auber",   "Stormwind City", "Auberdine", "Stormwind City", 21.8, 56.9, "ship", "A"),
    ("auber-men",  "Auberdine", "Menethil Harbor", "Darkshore", 32.3, 44.1, "ship", "A"),
    ("men-south",  "Menethil Harbor", "Southshore", "Wetlands", 4.5, 56.7, "ship", "A"),
    ("south-auber", "Southshore", "Auberdine", "Hillsbrad Foothills", 50.7, 70.4, "ship", "A"),
    ("ratchet-bb", "Ratchet", "Booty Bay", "The Barrens", 63.8, 38.8, "ship", "B"),
    ("bb-ratchet", "Booty Bay", "Ratchet", "Stranglethorn Vale", 25.7, 73.1, "ship", "B"),
    ("ther-men",   "Theramore Isle", "Menethil Harbor", "Dustwallow Marsh", 71.7, 56.7, "ship", "A"),
    ("men-ther",   "Menethil Harbor", "Theramore Isle", "Wetlands", 4.7, 63.8, "ship", "A"),
    ("feath-main", "Feathermoon Isle", "the Forgotten Coast", "Feralas", 31.0, 39.5, "ferry", "A"),
    ("main-feath", "the Forgotten Coast", "Feathermoon Isle", "Feralas", 43.5, 42.6, "ferry", "A"),
    ("steam-pow",  "Steamwheedle Port", "Powderfuse Port", "Tanaris", 68.6, 23.0, "ship", "B"),
    ("pow-steam",  "Powderfuse Port", "Steamwheedle Port", "Riverglades", 80.6, 54.6, "ship", "B"),
    ("val-dal",    "Valanaar Skydocks", "Dalaran", "Zephras Isle", 65.8, 83.8, "ship", "A"),
    ("dal-val",    "Dalaran", "Valanaar Skydocks", "Alterac Mountains", 12.8, 51.2, "ship", "A"),
    ("org-grom",   "Orgrimmar", "Grom'gol Base Camp", "Durotar", 50.5, 12.7, "zeppelin", "H"),
    ("grom-org",   "Grom'gol Base Camp", "Orgrimmar", "Stranglethorn Vale", 31.2, 30.4, "zeppelin", "H"),
    ("org-und",    "Orgrimmar", "Undercity", "Durotar", 51.0, 13.9, "zeppelin", "H"),
    ("und-org",    "Undercity", "Orgrimmar", "Tirisfal Glades", 60.6, 58.9, "zeppelin", "H"),
    ("und-grom",   "Undercity", "Grom'gol Base Camp", "Tirisfal Glades", 61.9, 58.9, "zeppelin", "H"),
    ("grom-und",   "Grom'gol Base Camp", "Undercity", "Stranglethorn Vale", 31.5, 29.1, "zeppelin", "H"),
    ("val-tb",     "Valanaar Skydocks", "Thunder Bluff", "Zephras Isle", 57.7, 81.0, "zeppelin", "H"),
    ("tb-val",     "Thunder Bluff", "Valanaar Skydocks", "Mulgore", 34.3, 26.1, "zeppelin", "H"),
]


def q(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def flights():
    a, h = {}, {}
    for text, side in ((FLIGHT_ALLIANCE, a), (FLIGHT_HORDE, h)):
        for line in text.strip().splitlines():
            name, place, mp, x, y = line.split("|")
            side[(place, mp, x, y)] = name
    out = {}
    for key, name in a.items():
        out[key] = [name, "A"]
    for key, name in h.items():
        if key in out:
            out[key][1] = "B"                    # the same spot in both lists: both factions can use it
        else:
            out[key] = [name, "H"]
    return out


out = ["-- Generated by build_transport.py - do not edit by hand.",
       "-- Wowhead guide \"Flight Points, Zeppelins, and Ships - WoW: Forever\" (2026-11-18), cross-checked with the Warcraft Wiki.",
       "-- flights = { {flight master, place, map name, x, y, who} }   who: A Alliance, H Horde, B both; x, y in percent of that map",
       "-- docks = { {id, from place, to place, map name, x, y, kind, who} }  (a ship, zeppelin or ferry leaves from this dock)",
       "local ADDON, FG = ...", "FG.Data = FG.Data or {}", "FG.Data.flights = {"]
for (place, mp, x, y), (name, who) in sorted(flights().items(), key=lambda kv: (kv[0][1], kv[0][0])):
    out.append("{%s,%s,%s,%s,%s,%s}," % (q(name), q(place), q(mp), x, y, q(who)))
out.append("}")
out.append("FG.Data.docks = {")
for d in DOCKS:
    out.append("{%s,%s,%s,%s,%s,%s,%s,%s}," % (q(d[0]), q(d[1]), q(d[2]), q(d[3]), d[4], d[5], q(d[6]), q(d[7])))
out.append("}")
open(os.path.join(HERE, "..", "Capitalism", "Data_Transport.lua"), "w", encoding="utf8", newline="\n").write("\n".join(out) + "\n")
print("flight points:", len(flights()), "docks:", len(DOCKS))
