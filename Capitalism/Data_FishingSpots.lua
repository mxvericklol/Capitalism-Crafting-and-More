-- Capitalism!: where to fish, zone by zone, for the Fishing leveling guide (FishingGuide.lua). Written by hand.
--
-- skill: the fishing skill at which no fish gets away in the zone (Classic's zone fishing levels + 95: Forever's own are not published).
--        Below it some catches escape; a lure adds to the skill for this (not for skill-ups). Every catch can raise the skill wherever you
--        fish: the zone only decides the getaways, the fish you get (gold) and how far it is.
-- spot:  { x, y, where } a place to stand: a dock or the shore by a town (approximate; the arrow takes you there, the water is beside it).
--        Zones without a spot are still used; the guide then opens the zone map.
-- faction: "A" or "H" for a spot in a town of that faction (the other faction is not sent there); nil for anyone.
local ADDON, FG = ...
FG.Data = FG.Data or {}
local D = FG.Data

D.fishZones = {
    -- the starting zones: no getaways from skill 25 (a Shiny Bauble does it from skill 1)
    [12]  = { skill = 25, faction = "A", spot = { 51.5, 66.0, "Crystal Lake, east of Goldshire" } },
    [1]   = { skill = 25, faction = "A", spot = { 70.0, 56.0, "Helm's Bed Lake, east Dun Morogh" } },
    [141] = { skill = 25, faction = "A", spot = { 56.5, 62.5, "Lake Al'Ameth, south of Dolanaar" } },
    [14]  = { skill = 25, faction = "H", spot = { 59.5, 43.0, "the shore east of Razor Hill" } },
    [215] = { skill = 25, faction = "H", spot = { 40.0, 50.0, "Stonebull Lake, west of Bloodhoof Village" } },
    [85]  = { skill = 25, faction = "H", spot = { 64.0, 46.0, "Brightwater Lake, north of Brill" } },
    -- skill 75
    [17]  = { skill = 75, spot = { 63.5, 38.0, "the docks of Ratchet" } },
    [148] = { skill = 75, faction = "A", spot = { 36.0, 46.0, "the shore of Auberdine" } },
    [40]  = { skill = 75, faction = "A", spot = { 31.5, 45.0, "the coast west of Sentinel Hill" } },
    [38]  = { skill = 75, faction = "A", spot = { 40.5, 39.0, "the loch, north-east of Thelsamar" } },
    [130] = { skill = 75, faction = "H" },
    -- skill 150
    [331] = { skill = 150, spot = { 12.0, 32.0, "Zoram Strand, by Zoram'gar Outpost" } },
    [44]  = { skill = 150, faction = "A", spot = { 31.0, 50.5, "Lake Everstill, by Lakeshire" } },
    [11]  = { skill = 150, faction = "A", spot = { 8.0, 62.0, "the docks of Menethil Harbor" } },
    [267] = { skill = 150, faction = "A", spot = { 50.0, 61.0, "the shore of Southshore" } },
    [10]  = { skill = 150 },
    [406] = { skill = 150 },
    -- skill 225
    [33]  = { skill = 225, spot = { 27.0, 77.5, "the docks of Booty Bay" } },
    [15]  = { skill = 225, spot = { 59.0, 60.5, "Nat Pagle's island, south of Theramore" } },
    [405] = { skill = 225, faction = "H", spot = { 21.5, 72.5, "the coast by Shadowprey Village" } },
    [45]  = { skill = 225 },
    [8]   = { skill = 225 },
    [400] = { skill = 225 },
    -- skill 300
    [440] = { skill = 300, spot = { 67.0, 23.0, "the docks of Steamwheedle Port" } },
    [357] = { skill = 300, faction = "A", spot = { 31.0, 45.5, "Feathermoon Stronghold" } },
    [493] = { skill = 300, minLevel = 50, spot = { 54.0, 44.0, "Lake Elune'ara, Nighthaven" } },          -- (through Felwood or Winterspring)
    [618] = { skill = 300, spot = { 55.0, 45.0, "Lake Kel'Theril, west of Everlook" } },
    [28]  = { skill = 300, spot = { 63.0, 70.0, "Darrowmere Lake, by Caer Darrow" } },
    [16]  = { skill = 300 },
    [47]  = { skill = 300 },
    [490] = { skill = 300 },
    [361] = { skill = 300 },
}

-- the gear: a pole (needed), and lures (they add to the skill against getaways; never to skill-ups) with the skill each needs
D.fishGear = {
    pole = 6256,                                                   -- Fishing Pole
    lures = { { id = 6529, bonus = 25, skill = 1 },                -- Shiny Bauble
              { id = 6530, bonus = 50, skill = 50 },               -- Nightcrawlers
              { id = 6532, bonus = 75, skill = 100 } },            -- Bright Baubles
}
