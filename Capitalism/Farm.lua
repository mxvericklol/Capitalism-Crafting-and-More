-- Capitalism!: farming routes and gold per hour (Mining, Herbalism, Skinning), from the exact spawn points of the nodes and beasts (Data_Farm.lua).
-- Two kinds of route:
--   Mining, Herbalism: one long PASS through the zone that picks up every node worth the walk, from one end to the other. Ore and herbs come
--                      back slowly, so a zone is cleared once and then you move on (another zone, another route). Every node is up when
--                      you get there; the gold per hour is what the pass brings divided by how long it takes.
--   Skinning:          a LOOP round a compact area of 15 or more beasts, walked again and again: beasts come back fast. A lap shorter than
--                      the respawn time finds only part of them back, so the estimate keeps the lap time and the value together.
--   value of a stop  = what the things it gives sell for (your Auction House prices, after the cut; the vendor price when a price is not
--                      a market price)
--   time             = the walk (or ride) between the stops over the ground (Terrain.lua: the way round mountains and walls), plus the
--                      time spent at each stop (cast and loot, or kill and skin)
-- The estimates are starting values. The route runner (FarmRun.lua) measures the real thing, and your runs correct the estimates.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local Farm = {}
FG.Farm = Farm

---------------------------------------------------------------------------
-- Assumptions (seconds, yards per second)
---------------------------------------------------------------------------
Farm.RESPAWN = { mining = 600, herbalism = 300, skinning = 180, combat = 180 }       -- how long a node or a beast takes to come back
Farm.RESPAWN_RARE = 900                                                 -- a beast with only a few spawns in the zone
Farm.HANDLE = { mining = 5.5, herbalism = 4.5 }
-- A vein takes several taps to empty (2 to 4, a player guide for Forever; 3 on average): every tap is a cast and loots its own batch, so a
-- vein is worth the batch times the taps and takes the cast times the taps. The chances in the data are per tap (per time looted).
Farm.TAPS = { mining = 3 }
Farm.TAP_TIME = 3.5                         -- cast and loot at one node
Farm.SKIN_TIME = 5                                                      -- skin and loot one beast
Farm.PULL_TIME = 2                                                      -- walking to a beast and starting the fight
Farm.LOOT_TIME = 2                                                      -- looting a kill (combat routes: everything it drops)
-- Nobody farms with perfect efficiency: a mob that joins in, a player of the other faction, a pause to check the bags, a missed node, a wrong
-- turn. Every walk and every gather takes this many times as long as the clean numbers say (the value of a lap is not changed).
Farm.DOWNTIME = 2
Farm.DETOUR = 1.1                                                       -- trees, rocks and the odd wrong turn: the ground itself (slopes, walls) is in the distances
Farm.RUN = FG.WALK_SPEED or 7                                          -- (set to the character's own run speed when routes are made: FG:RunSpeed)
Farm.STOP_RADIUS = 25
-- Skinning areas: a loop round a part of the zone with at least this many beasts (fewer only when a zone has no bigger group: "small area")
Farm.MIN_MOBS, Farm.MIN_MOBS_FALLBACK = 15, 10
Farm.AREA_RADII = { 150, 250, 400 }                                     -- yards: the sizes of area that are tried round each centre
Farm.AREA_SEEDS = 12                                                    -- centres tried per zone (the densest groups, apart from each other)
Farm.AREA_REFINE = 3                                                    -- of the areas tried, this many best are planned in full
Farm.LOOP_KINDS = { skinning = true, combat = true }                    -- the kinds whose routes are loops (the others are one pass)
-- Hybrid routes: two gathering professions on one route, "primary+secondary" (any two of mining, herbalism and skinning, in either order).
-- The PRIMARY sets the path: the route is a hotspot pass (groups of spawn points within what the minimap shows) whose hotspots grow round the
-- primary's spawns; the secondary's nodes or beasts inside a hotspot are gathered there, and elsewhere the secondary gets a hotspot of its own
-- only where it pays as well as the route (Farm.HYBRID_KEEP_SECONDARY). Every target keeps its own profession (t.kind): its skill, its gather
-- or kill time and the spawn points it shares with others of the same profession (Farm.Pool) stay its own. Beasts are killed and skinned once
-- as the pass goes by (no loop: the nodes do not come back that fast).
Farm.HYBRID_PARTS = { mining = true, herbalism = true, skinning = true }
Farm.HYBRID = setmetatable({}, { __index = function(t, kind)
    if type(kind) ~= "string" then return nil end
    local a, b = kind:match("^(%a+)%+(%a+)$")
    if not (a and b and a ~= b and Farm.HYBRID_PARTS[a] and Farm.HYBRID_PARTS[b]) then return nil end
    local parts = { a, b }
    rawset(t, kind, parts)
    return parts
end })
local KIND_LABEL = { mining = "Mining", herbalism = "Herbalism", skinning = "Skinning", combat = "Combat" }
function Farm.Parts(kind) return Farm.HYBRID[kind] or { kind } end
function Farm.KindLabel(kind)
    local out = {}
    for _, k in ipairs(Farm.Parts(kind)) do out[#out + 1] = KIND_LABEL[k] or k end
    return table.concat(out, " + ")
end
-- the skill limit for one profession of a route: opts.skills[kind] for a hybrid, opts.skill for one profession
local function SkillFor(opts, kind)
    if opts.skills then return opts.skills[kind] end
    return opts.skill
end
-- the settings a route keeps (to make it again, Farm.Materialize)
local function KeepOpts(opts)
    return { skill = opts.skill, skills = opts.skills, fit = opts.fit, mount = opts.mount, level = opts.level, hotspots = opts.hotspots,
             skinSkill = opts.skinSkill, item = opts.item }
end
-- A zone with one way through it (Mount Hyjal) is a sweep, not a loop: it starts at a flight master at the bottom, works up through the zone and
-- ends at the flight master at the top, and the way back is the flight. start / finish are flight masters of the zone (percent of its map).
Farm.SWEEP = {
    [616] = { start = { name = "Bluebell", px = 55.0, py = 82.8 }, finish = { name = "Fayran Elthas", px = 68.6, py = 44.0 } },
}
-- Gathering routes cover a zone: every spot of every kind you can gather is a stop, and only the ones far from the way that earn little for the
-- trip are left out. A route is one long way through the zone, not a short loop over its richest corner.
Farm.KEEP_RATIO = 0.3                                                    -- a stop is dropped only if it earns less than this part of what the route earns a second, trip included
-- A hybrid route is about the best of two professions, not about covering the zone: a stop stays only when it earns close to what the route
-- earns per second (the weaker profession adds the nodes worth the walk, and does not water the route down with cheap ones far off the way)
Farm.HYBRID_KEEP_SECONDARY = 1.0                                         -- a hotspot of the secondary alone stays only when it pays at least the route's rate
Farm.MAX_STOPS = 240                                                     -- the most stops a zone's route plans over (the richest ones when there are more)
-- rare nodes: the data lists every place the node can be, but only a few of them have one at a time
Farm.RARE = { ["Black Lotus"] = { active = 0.12, respawn = 2700 }, ["Hakkari Thorium Vein"] = { active = 0.3, respawn = 1800 },
              -- Mount Hyjal: Demonsage and Marefoil share their spawn points with Mountain Silversage, and players report very low spawn rates
              ["Demonsage"] = { active = 0.2, respawn = 900 }, ["Marefoil"] = { active = 0.2, respawn = 900 } }
-- items a node gives several of (average per drop): Demonsage drops 1 to 3 (a player report, Wowhead's Forever page of the node)
Farm.STACK = { [248821] = 2 }                                                   -- spawn points this close are one stop

-- health of a normal mob and damage per second of a player, by level (piecewise linear): the first guesses for the kill time
local MOB_HP = { { 1, 45 }, { 10, 230 }, { 20, 620 }, { 30, 1250 }, { 40, 2300 }, { 50, 3700 }, { 60, 5600 }, { 70, 8500 } }
local PLAYER_DPS = { { 1, 4 }, { 10, 22 }, { 20, 45 }, { 30, 75 }, { 40, 110 }, { 50, 150 }, { 60, 200 }, { 70, 260 } }

local function Interp(tbl, x)
    if x <= tbl[1][1] then return tbl[1][2] end
    for i = 2, #tbl do
        local a, b = tbl[i - 1], tbl[i]
        if x <= b[1] then return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1]) end
    end
    return tbl[#tbl][2]
end

---------------------------------------------------------------------------
-- Elites and dungeons (Data_Elites.lua). Elite beasts are slow and dangerous: they have about 1.7 times the health of a normal beast
-- of their level (the real health where Wowhead gives it), they hit hard enough that a solo player rests after most fights, and a
-- fight can go wrong. Their routes are labelled [ELITE] (a hunt: a loop over where they stand and walk) or [DUNGEON] (a clear of an
-- instance, run again and again), and they are never mixed into the normal routes.
---------------------------------------------------------------------------
Farm.ELITE_HP = 1.7                -- health of an elite against a normal beast of its level, when the real health is not known
Farm.HUNT_RADIUS = 150            -- yards: an elite is big and seen from afar, so a hunt's stops gather the places within this of each other
Farm.ELITE_RESPAWN = 420           -- seconds: an open-world elite comes back more slowly than a normal beast (an estimate)
Farm.ELITE_REST = 0.6              -- after an elite fight: eating and bandaging, as a part of the fight's time (none when you out-level it by 10)
Farm.DEATH_SECONDS = { elite = 150, dungeon = 300 }        -- a death: the run back and the time to get going again (a wipe inside a dungeon)
Farm.DUNGEON_WALK = 12             -- seconds of walking inside a dungeon for every beast of the clear
Farm.DUNGEON_RESET = 90            -- out of the instance, reset it, back in
Farm.DUNGEON_MIN_RUN = 720         -- the game allows 5 instances an hour: a run takes at least 12 minutes of the hour
-- raids and battlegrounds have no runs (their data is left out); the dungeons are the rest of D.instances

-- the chance that fighting an elite of this level kills you (solo): about 1 in 30 at your own level, far more above it, almost
-- nothing once you out-level it by 5
function Farm.DeathChance(mobLevel, playerLevel)
    local d = (mobLevel or 0) - (playerLevel or 60)
    return math.min(0.6, math.max(0.002, 0.03 + 0.04 * d))
end

-- the time one elite takes: the fight, the skin, the pull, the rest after it and the expected cost of dying
function Farm.EliteWork(mobLevel, playerLevel, hp, inDungeon)
    local kill = Farm.KillSeconds(mobLevel, playerLevel, (hp and hp > 0) and hp or Interp(MOB_HP, mobLevel) * Farm.ELITE_HP)
    local rest = Farm.ELITE_REST * kill * math.max(0, math.min(1, ((mobLevel or 0) - (playerLevel or 60) + 10) / 10))
    local death = Farm.DeathChance(mobLevel, playerLevel) * Farm.DEATH_SECONDS[inDungeon and "dungeon" or "elite"]
    return kill + rest + death, kill
end

local function Settings()
    FG.db.farm = FG.db.farm or {}
    return FG.db.farm
end
Farm.Settings = Settings

-- seconds to kill a beast of this level (the measured value of the player replaces the guess once there is one)
function Farm.KillSeconds(mobLevel, playerLevel, hp)
    local s = Settings()
    local dps = Interp(PLAYER_DPS, playerLevel) * (s.dpsMul or 1)
    return (hp and hp > 0 and hp or Interp(MOB_HP, mobLevel)) / math.max(dps, 1)
end

-- the speed of a mount (yards a second), or nil on foot: the character's own (measured, or its level's when it has a mount; Navigation.lua).
-- assume = true: as if it had a mount (the Gather page's "Mounted", to plan for one)
function Farm.MountSpeed(playerLevel, assume)
    if FG.MountSpeedFor then return FG:MountSpeedFor(playerLevel, assume) end
    if playerLevel >= 60 then return 14 end
    if playerLevel >= 40 then return 11.2 end
    return nil
end

---------------------------------------------------------------------------
-- Points: packed as x * 1001 + y, both in tenths of a percent of the zone map
---------------------------------------------------------------------------
local function Unpack(p)
    local xi = math.floor(p / 1001)
    return xi / 10, (p - xi * 1001) / 10
end
Farm.Unpack = Unpack
local function PointKey(px, py) return math.floor(px * 10 + 0.5) * 1001 + math.floor(py * 10 + 0.5) end

local zoneSize = {}
local function ZoneYards(zone)
    local z = zoneSize[zone]
    if z == nil then
        z = false
        local map = FG.MapIDForZone and FG:MapIDForZone(zone)
        local w, h
        if map and FG.MapYards then w, h = FG.MapYards(map) end
        if w then z = { map = map, w = w, h = h } end
        zoneSize[zone] = z
    end
    return z or nil
end
Farm.ZoneYards = ZoneYards

---------------------------------------------------------------------------
-- What things are worth
---------------------------------------------------------------------------
-- copper one unit sells for: the Auction House price after the cut
-- Routes are valued at the lowest price an item is listed for (your Full Scan keeps the cheapest unit price; Auctionator gives its lowest
-- buyout), after the cut. A price that may not hold (few listed, a spike, or more than the market takes: Farm.ItemRisk) is not cut: the route
-- keeps its value and is marked, so a good route is never hidden for want of sales data. A plainly manipulated price (FG:PriceObvious: far
-- above the item's own usual price) is left out: the item counts at the vendor price (ItemValue).
local function SellValue(id)
    local p = FG:GetPrice(id)
    if not p then return 0 end
    if FG.PriceObvious and FG:PriceObvious(id, nil) then return 0 end
    return p * (1 - FG.AH_CUT)
end
Farm.SellValue = SellValue

---------------------------------------------------------------------------
-- Targets: the kinds of node or beast of a profession, with the skill they need, what one gives, and where they are
---------------------------------------------------------------------------
local cache = {}

-- The routes depend on the prices (a new scan or another price source), your measured kill speed and mount speed, and the model itself
-- (Farm.MODEL: raised whenever the way routes are worked out changes). Not on your bags, and not on your finished runs: what the runs teach is
-- applied to the routes as they are handed out (Farm.Calibrate), without working them out again.
Farm.MODEL = 38
-- what a route's shape depends on besides the prices: fight speed, the model, mount and run speed, the corridor width
local function GeoStamp()
    local fs = FG.db.farm or {}
    local ms = FG.MountSpeedFor and FG:MountSpeedFor() or 0
    local rs = FG.RunSpeed and FG:RunSpeed() or 7
    return (fs.dpsMul or 1) .. "|" .. Farm.MODEL .. "|" .. math.floor((ms or 0) * 2 + 0.5)
        .. "|" .. math.floor(rs * 2 + 0.5) .. "|" .. math.floor(Farm.CorridorYards() / 5 + 0.5)
end
local function Stamp()
    local db = FG.db
    return tostring(db.scanTime or 0) .. "|" .. tostring(db.source or "") .. (db.ahActive or "") .. "|" .. GeoStamp()
end

-- copper one item is worth: the Auction House (after the cut), or the vendor when it is not sold there (gray items)
local requested = {}
local function ItemValue(id)
    local v = SellValue(id)
    if v > 0 then return v end
    if not requested[id] and C_Item and C_Item.RequestLoadItemDataByID then
        requested[id] = true
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
    return FG:VendorSellPrice(id, nil) or 0
end

local function GatherTargets(kind)
    local k = FG.GatherKinds[kind]
    local acc, order = {}, {}
    for _, entry in ipairs(D[k.data] or {}) do
        local item = entry[1]
        for _, n in ipairs(entry[2]) do
            local name, req, zones, rate, sample = n[1], n[2], n[3], n[4], n[5]
            local skip = false
            for _, bad in ipairs(k.skip) do if name:find(bad, 1, true) then skip = true end end
            if not skip and rate > 0 and D.farmNodes and D.farmNodes[name] then
                local a = acc[name]
                if not a then a = { name = name, req = req, items = {}, sample = 0 }; acc[name] = a; order[#order + 1] = a end
                local it = a.items[item]
                if not it then it = { id = item, rs = 0, s = 0 }; a.items[item] = it end
                it.rs, it.s = it.rs + rate * sample, it.s + sample
                a.sample = a.sample + sample
            end
        end
    end
    local list = {}
    for _, a in ipairs(order) do
        -- the loot table of the node (its object page): every item with its chance and the size of the stack it comes in (most herbs give
        -- 1 to 3). Without it, the older data: the herb or ore, and the stones and gems of the item pages.
        local nl = D.nodeLoot and D.nodeLoot[a.name]
        local extra = (not nl) and D.nodeExtra and D.nodeExtra[a.name]
        if nl then
            a.items = {}
            local sample = nl[1]
            for i = 2, #nl, 3 do a.items[nl[i]] = { id = nl[i], rs = nl[i + 1] * sample, s = sample, stack = nl[i + 2] } end
        end
        if extra then
            for i = 1, #extra, 2 do
                local id, rate = extra[i], extra[i + 1]
                if not a.items[id] then a.items[id] = { id = id, rs = rate * 1000, s = 1000 } end
            end
        end
        -- what one node gives is every item it can give: the expected value is the sum of chance x quantity x price. Chance drops count
        -- like the main item (a node that gives a 7% extra worth 20 gold is worth 1g 40s more). A chance seen on few nodes is pulled
        -- towards zero (20 more samples of nothing), so one lucky find does not make a node look rich.
        local value, chance, parts = 0, 0, {}
        for _, it in pairs(a.items) do
            local avg = it.rs / math.max(it.s, 1)
            avg = avg * it.s / (it.s + 20) * (it.stack or Farm.STACK[it.id] or 1)
            local per = avg                                         -- one tap
            avg = avg * (Farm.TAPS[kind] or 1)                      -- the whole vein
            local unit = ItemValue(it.id)
            value = value + avg * unit
            if per < 0.5 then chance = chance + avg * unit end
            parts[#parts + 1] = { id = it.id, rate = avg, unit = unit }
        end
        table.sort(parts, function(x, y) return x.rate * x.unit > y.rate * y.unit end)
        list[#list + 1] = { kind = kind, name = a.name, req = a.req, value = value, chance = chance, parts = parts, handle = Farm.HANDLE[kind] + ((Farm.TAPS[kind] or 1) - 1) * Farm.TAP_TIME, respawn = Farm.RESPAWN[kind],
                            points = D.farmNodes[a.name], icon = parts[1] and parts[1].id }
    end
    return list
end

-- Beasts that only exist while somebody is doing a quest (an escort quest's ambush, for example): they are never standing in the world,
-- so a route for them cannot work. { [beast name] = { [zone id] = true } }: that zone's spawn points of the beast are left out.
Farm.QUEST_ONLY = {
    ["Coyote Prowler"] = { [16591] = true },           -- Riverglades: only spawns during an escort quest
}

-- what a beast gives (Data_Skinning row m): its loot parts, the value of a kill and the part of it from chance drops
local function MobValue(m)
    local parts, chance, value = {}, 0, 0
    local loot = D.mobLoot and D.mobLoot[m[1]]
    if loot then
        -- everything the beast drops, with its chance and stack (item pages of the beast): skins, meat, gems, cloth, gray items
        for i = 1, #loot, 3 do
            local id, rate, stack = loot[i], loot[i + 1], loot[i + 2]
            local unit = ItemValue(id)
            local v = rate * stack * unit
            value = value + v
            if rate < 0.5 then chance = chance + v end
            parts[#parts + 1] = { id = id, rate = rate * stack, unit = unit }
        end
        table.sort(parts, function(x, y) return x.rate * x.unit > y.rate * y.unit end)
    else
        local ev = FG:EvalMob(m)
        value = 0
        for _, d in ipairs(ev.drops) do
            local unit = ItemValue(d.id)                        -- (a plainly manipulated price counts at the vendor price)
            local v = d.rate * (d.stack or 1) * unit
            value = value + v
            parts[#parts + 1] = { id = d.id, rate = d.rate * (d.stack or 1), unit = unit }
            if d.rate < 0.5 then chance = chance + v end
        end
    end
    return parts, chance, value
end

local function MobTargets(kind)
    local list = {}
    local dungeon = {}            -- the beasts of the dungeons, by name: what one kill gives (Data_Elites.lua says how many a clear has)
    local added = {}
    local function Add(name, minL, maxL, value, parts, sample, chance, elite)
        if added[name] then return end                     -- (a beast listed twice in the data)
        added[name] = true
        local pts = D.farmMobs and D.farmMobs[name]
        local e = elite and D.eliteMobs and D.eliteMobs[name]
        if elite then pts = e and e[2] end
        if not pts then return end
        local skip = Farm.QUEST_ONLY[name]
        if skip then
            local kept, any = {}, false
            for zone, points in pairs(pts) do
                if not skip[zone] then kept[zone] = points; any = true end
            end
            if not any then return end
            pts = kept
        end
        local info = D.mobInfo and D.mobInfo[name]
        local lvl = (info and info[1] > 0) and info[1] or math.floor((minL + maxL) / 2 + 0.5)
        local hp = info and info[2] > 0 and info[2] or nil
        if elite and e[1] > 0 then hp = e[1] end
        local t = { kind = kind, name = name, req = FG.SkinSkillFor(lvl), level = lvl, levels = minL == maxL and tostring(minL) or (minL .. "-" .. maxL),
                    value = value, chance = chance or 0, parts = parts, respawn = Farm.RESPAWN.skinning, points = pts, mob = true, sample = sample,
                    hp = hp, icon = parts[1] and parts[1].id }
        if elite then
            -- an elite: only some of the places in the data (spawns and the paths it walks) have one at a time
            t.elite, t.respawn, t.activeByZone = true, Farm.ELITE_RESPAWN, {}
            for z, zp in pairs(pts) do
                t.activeByZone[z] = math.min(1, ((e[3] and e[3][z]) or 1) / math.max(#zp, 1))
            end
        end
        list[#list + 1] = t
    end
    for _, m in ipairs(D.mobs or {}) do
        local name, minL, maxL, zones, class, sample = m[1], m[2], m[3], m[4], m[5], m[6]
        local inDungeon = false
        for _, z in ipairs(zones) do if D.instances and D.instances[z] then inDungeon = true end end
        if sample >= 30 and (class == 0 or class == 1) then
            local parts, chance, value = MobValue(m)
            if #parts > 0 then
                if inDungeon and not dungeon[name] then
                    local lvl = math.floor((minL + maxL) / 2 + 0.5)
                    dungeon[name] = { name = name, level = lvl, levels = minL == maxL and tostring(minL) or (minL .. "-" .. maxL), req = FG.SkinSkillFor(lvl),
                                      value = value, chance = chance, parts = parts, icon = parts[1] and parts[1].id, elite = class == 1 }
                end
                if class == 0 and not inDungeon then Add(name, minL, maxL, value, parts, sample, chance)
                elseif class == 1 and D.eliteMobs and D.eliteMobs[name] then Add(name, minL, maxL, value, parts, sample, chance, true) end
            end
        end
    end
    local have = {}
    for _, t in ipairs(list) do have[t.name] = true end
    for _, m in ipairs(D.mobsLow or {}) do               -- beasts of level 17 and under: a skin or two
        local name, minL, maxL, zones, sample = m[1], m[2], m[3], m[4], m[5]
        if not have[name] and sample >= 30 then
            local unit = SellValue(2318)
            Add(name, minL, maxL, 0.5 * unit, { { id = 2318, rate = 0.5, unit = unit } }, sample)
        end
    end
    return list, dungeon
end

---------------------------------------------------------------------------
-- Combat (Data_Combat.lua, from Wowhead's Forever pages): every mob worth killing for its loot, not only beasts. A kill is worth everything it
-- drops: chance x stack x price of each item (the Auction House after the cut, else the vendor), plus the rare world drops and the random gear
-- at their vendor price (t.other). Coin is not in the estimate (the run window counts it). A character with Skinning also skins what it can
-- (Prepare adds the skin when opts.skinSkill reaches it). Elites make hunts of their own ([ELITE]); rare spawns are not in the data.
---------------------------------------------------------------------------
local function CombatParts(list)
    local parts, value, chance = {}, 0, 0
    for i = 1, #(list or {}), 4 do
        local id, rate, stack, vendor = list[i], list[i + 1], list[i + 2], list[i + 3]
        local unit = SellValue(id)
        if unit <= 0 then unit = vendor or 0 end
        local v = rate * stack * unit
        value = value + v
        if rate < 0.5 then chance = chance + v end
        parts[#parts + 1] = { id = id, rate = rate * stack, unit = unit }
    end
    table.sort(parts, function(x, y) return x.rate * x.unit > y.rate * y.unit end)
    return parts, value, chance
end

-- Rogues pick a mob's pocket before the kill: with Pick Pocket known (and db.pickpocket not off), what a pick takes (Data_Pickpocket.lua)
-- adds to every mob's value. A Junkbox is worth what it holds when its contents are known (D.boxContents), else what a vendor pays.
local PICK_POCKET = 921
local function PickOn()
    if FG.db and FG.db.pickpocket == false then return false end
    local ok, known = pcall(function() return IsPlayerSpell and IsPlayerSpell(PICK_POCKET) end)
    return ok and known or false
end
Farm.PickOn = PickOn
local function BoxValue(id)
    local c = D.boxContents and D.boxContents[id]
    if not c then return nil end
    local v = 0
    for i = 1, #c, 3 do
        local u = SellValue(c[i])
        if u <= 0 then u = FG:VendorSellPrice(c[i], nil) or 0 end
        v = v + c[i + 1] * c[i + 2] * u
    end
    return v
end
Farm.BoxValue = BoxValue
local function PickParts(name)
    local list = D.pickpocket and D.pickpocket[name]
    if not list then return nil, 0 end
    local parts, value = {}, 0
    for i = 1, #list, 3 do
        local id, rate, stack = list[i], list[i + 1], list[i + 2]
        local unit = BoxValue(id) or SellValue(id)
        if unit <= 0 then unit = FG:VendorSellPrice(id, nil) or 0 end
        value = value + rate * stack * unit
        parts[#parts + 1] = { id = id, rate = rate * stack, unit = unit, pick = true }
    end
    return parts, value
end
Farm.PickParts = PickParts

local function CombatTargets()
    local list = {}
    local pickOn = PickOn()
    for _, m in ipairs(D.combatMobs or {}) do
        local name, lvl, hp, elite, ctype, sample, drops, other, skin, pts = m[1], m[2], m[3], m[4] == 1, m[5], m[6], m[7], m[8], m[9], m[10]
        local parts, value, chance = CombatParts(drops)
        value, chance = value + (other or 0), chance + (other or 0)
        local t = { kind = "combat", name = name, req = 1, level = lvl, levels = tostring(lvl), value = value, chance = chance, parts = parts,
                    other = other or 0, respawn = elite and Farm.ELITE_RESPAWN or Farm.RESPAWN.combat, points = pts, mob = true, sample = sample,
                    hp = hp > 0 and hp or nil, elite = elite or nil, ctype = ctype, icon = parts[1] and parts[1].id }
        if pickOn then
            local pp, pv = PickParts(name)
            if pp and pv > 0 then
                t.value, t.pick = t.value + pv, pv
                for _, x in ipairs(pp) do t.parts[#t.parts + 1] = x end
                table.sort(t.parts, function(x, y) return x.rate * x.unit > y.rate * y.unit end)
            end
        end
        if skin and #skin > 0 then
            local sp, sv = CombatParts(skin)
            if sv > 0 then t.skin = { parts = sp, value = sv, req = FG.SkinSkillFor and FG.SkinSkillFor(lvl) or lvl * 5 } end
        end
        if t.value > 0 or t.skin then list[#list + 1] = t end
    end
    return list
end

-- the item a mob gives, a kill (its loot, or the skin when you take it): the part of t (nil when it does not drop it)
local function PartOf(t, id)
    for _, x in ipairs(t.parts or {}) do if x.id == id then return x end end
end
Farm.PartOf = PartOf

-- The items a combat route can be aimed at (the Combat tab's target): every item some mob drops at least once in 100 kills (or skins),
-- with its value, the best chance a kill and how many kinds of mob give it. Best value a kill first.
Farm.TARGET_MIN_RATE = 0.01
function Farm.CombatItems()
    local by, list = {}, {}
    for _, t in ipairs(Farm.Targets("combat")) do
        local parts = {}
        for _, x in ipairs(t.parts) do parts[#parts + 1] = x end
        if t.skin then for _, x in ipairs(t.skin.parts) do parts[#parts + 1] = x end end
        for _, x in ipairs(parts) do
            if x.rate >= Farm.TARGET_MIN_RATE and x.unit > 0 then
                local e = by[x.id]
                if not e then e = { id = x.id, unit = x.unit, best = 0, mobs = 0 }; by[x.id] = e; list[#list + 1] = e end
                e.mobs = e.mobs + 1
                if x.rate > e.best then e.best, e.bestMob, e.level = x.rate, t.name, t.level end
            end
        end
    end
    table.sort(list, function(a, b)
        local va, vb = a.unit * a.best, b.unit * b.best
        if va ~= vb then return va > vb end
        return a.id < b.id
    end)
    return list
end

function Farm.Targets(kind)
    FG.NeedRouteData()                                  -- (the spawn points and mobs: Capitalism_Routes, loaded the first time)
    local stamp = Stamp()
    local c = cache[kind]
    if c and c.stamp == stamp then return c.list, c.dungeon end
    local list, dungeon
    if Farm.HYBRID[kind] then
        list = {}
        for _, part in ipairs(Farm.HYBRID[kind]) do
            for _, t in ipairs(Farm.Targets(part)) do list[#list + 1] = t end           -- (each keeps its own t.kind)
        end
    elseif kind == "skinning" then list, dungeon = MobTargets(kind)
    elseif kind == "combat" then list = CombatTargets()
    else list = GatherTargets(kind) end
    cache[kind] = { stamp = stamp, list = list, dungeon = dungeon or {} }
    return list, cache[kind].dungeon
end

-- the beasts of the dungeons, by name (what a kill gives): the clears of Data_Elites.lua are made of them
function Farm.DungeonTargets(kind)
    local _, dungeon = Farm.Targets(kind)
    return dungeon or {}
end

---------------------------------------------------------------------------
-- Shared spawn points. In the data many kinds of ore sit on exactly the same spots (99 percent of the Gold, Silver, Truesilver and Dark Iron
-- spots are also the spot of another vein; Mithril 84, Thorium 82, Tin 77, Iron 69). A spot like that is one place where one of several
-- veins is up at a time, so a vein of one kind is only there part of the time: 1 / (the kinds that share the spot). It counts all the
-- kinds of the spot, also those you cannot mine: they take their turns too. Herbs share far less (Earthroot 19 percent, most under 10).
---------------------------------------------------------------------------
local POOL_R = 0.35                    -- percent of the zone map
local poolCache = {}
-- targets or pools worked out before the route data arrived are made again with it
FG.OnRouteData(function() cache = {}; poolCache = {} end)

function Farm.Pool(kind, zone)
    local key = kind .. ":" .. zone
    local hit = poolCache[key]
    if hit then return hit end
    local all = {}
    for _, t in ipairs(Farm.Targets(kind)) do if t.points[zone] then all[#all + 1] = t end end
    local grid, pts = {}, {}
    for ti, t in ipairs(all) do
        for i, p in ipairs(t.points[zone]) do
            local x, y = Unpack(p)
            local gx, gy = math.floor(x / POOL_R), math.floor(y / POOL_R)
            local e = { x = x, y = y, t = ti, i = i }
            pts[#pts + 1] = e
            local k2 = gx * 4096 + gy
            grid[k2] = grid[k2] or {}
            table.insert(grid[k2], e)
        end
    end
    local out = {}
    for _, t in ipairs(all) do out[t.name] = {} end
    for _, e in ipairs(pts) do
        local gx, gy = math.floor(e.x / POOL_R), math.floor(e.y / POOL_R)
        local others, n = {}, 1
        for dx = -1, 1 do
            for dy = -1, 1 do
                local bucket = grid[(gx + dx) * 4096 + (gy + dy)]
                if bucket then
                    for _, o in ipairs(bucket) do
                        if o.t ~= e.t and not others[o.t] and (o.x - e.x) ^ 2 + (o.y - e.y) ^ 2 < POOL_R * POOL_R then
                            others[o.t] = true
                            n = n + 1
                        end
                    end
                end
            end
        end
        out[all[e.t].name][e.i] = n
    end
    poolCache[key] = out
    return out
end

---------------------------------------------------------------------------
-- Loops
---------------------------------------------------------------------------
-- the distance between two stops in yards of walking: the straight distance times how hard the ground between them is (Terrain.lua: the 2D
-- map says where the mountains and roads are, what players walked overrides it). Worked out once per pair.
-- True walking distances. A zone whose ground the add-on knows (a prior) has them for the pairs of stops whose straight line crosses ridges or cliffs
-- (the line would go through them; the way goes round): from such a stop the cheapest way over the ground to every spawn point of the zone, as how many
-- times longer than the straight line it is, worked out once and kept. A zone with one way through it (Farm.SWEEP) has them for every stop.
-- A leg is the straight distance times how much slower than open ground its ground is (Terrain.LineMult: 1 or more, never less: a road or a
-- walked path is not shorter than the straight line). A line that crosses hard ground (a heavy slope, a wall, another zone) is not walked
-- straight: for those the real way over the ground is searched (a Dijkstra from the stop to every spawn point of the zone, kept).
Farm.BLOCK_M = 1.25                        -- a straight line whose average time factor is above this crosses hard ground
Farm.ROW_BUDGET_MS = 1500                  -- the time one zone may spend on those searches in a route build (after it, the straight line's factor is used)
Farm.ROW_BUDGET_MAIN_MS = 120              -- the same outside a build (a route made again to be shown or run): the game must not stall
local rowBudget = 0                        -- ms of searches left for the work running now (set by the callers)
local yieldedMs = 0                        -- ms given back to the game so far (the budgets count only the time spent working)
local function Now() return debugprofilestop and debugprofilestop() or 0 end

local function Universe(f)
    if f.universe then return f.universe end
    local all = {}
    local cfg = Farm.SWEEP[f.zone]
    if cfg then
        all[PointKey(cfg.start.px, cfg.start.py)] = { cfg.start.px / 100, cfg.start.py / 100 }
        all[PointKey(cfg.finish.px, cfg.finish.py)] = { cfg.finish.px / 100, cfg.finish.py / 100 }
    end
    for _, p in ipairs(FG.Terrain.SpawnPoints(f.zone) or {}) do all[PointKey(p[1] * 100, p[2] * 100)] = { p[1], p[2] } end      -- (their points are 0 to 1)
    f.universe = all
    return all
end

local function Row(f, s)
    f.exact = f.exact or {}
    local row = f.exact[s.pk]
    if row then return row end
    local t0, y0 = Now(), yieldedMs
    row = FG.Terrain.RatiosFrom(f, s.px / 100, s.py / 100, Universe(f))
    f.exact[s.pk] = row
    rowBudget = rowBudget - ((Now() - t0) - (yieldedMs - y0))
    return row
end

local function Dist(a, b)
    if a.flight and b.flight then return 0 end                      -- the flight back from the end of a sweep to its start: no walking
    local e = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
    local f = a.field
    if not f or not a.k or not b.k then return e end
    local ex = f.exact
    if ex and a.pk and b.pk then
        local row = ex[a.pk]
        local m = row and row[b.pk]
        if not m then
            row = ex[b.pk]
            m = row and row[a.pk]
        end
        if m then return e * m end
    end
    local key = a.k < b.k and (a.k * 1048576 + b.k) or (b.k * 1048576 + a.k)
    local m = f.pairs[key]
    if not m then
        m = FG.Terrain.LineMult(f, a.px / 100, a.py / 100, b.px / 100, b.py / 100)
        if m > Farm.BLOCK_M and f.prior and a.pk and b.pk and rowBudget > 0 then
            local row = Row(f, a)
            if Farm.Yielder then Farm.Yielder() end
            m = row[b.pk] or m
        end
        f.pairs[key] = m
    end
    return e * m
end

local stopKey = 0

-- the two flight masters of a sweep as stops with nothing to gather
local function SweepEnds(zone, zy)
    local cfg = Farm.SWEEP[zone]
    if not (cfg and zy) then return nil end
    local field = FG.Terrain and FG.Terrain.Field(zone) or nil
    local function Make(p, role)
        stopKey = stopKey + 1
        return { x = p.px / 100 * zy.w, y = p.py / 100 * zy.h, px = p.px, py = p.py, n = 0, value = 0, work = 0, types = {}, k = stopKey, field = field,
                 flight = true, keep = true, label = p.name, role = role, pk = PointKey(p.px, p.py) }
    end
    local a, b = Make(cfg.start, "start"), Make(cfg.finish, "finish")
    local yards = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
    a.backSeconds = FG.TaxiSeconds and FG:TaxiSeconds(yards) or (yards / 30 + 20)
    b.backSeconds = a.backSeconds
    return a, b
end

-- stops: the spawn points of the chosen targets in one zone, points closer than STOP_RADIUS are one stop
local function MakeStops(zone, targets, radius)
    local zy = ZoneYards(zone)
    if not zy then return nil end
    local field = FG.Terrain and FG.Terrain.Field(zone) or nil
    local stops = {}
    local cell = radius or Farm.STOP_RADIUS
    local grid = {}
    for _, t in ipairs(targets) do
        local pts = t.points[zone]
        if pts then
            local pool = (not t.mob) and Farm.Pool(t.kind, zone)[t.name] or nil
            for pi, p in ipairs(pts) do
                local px, py = Unpack(p)
                local share = pool and (1 / (pool[pi] or 1)) or 1
                local active = (t.activeByZone and t.activeByZone[zone]) or t.active        -- (an elite: a few beasts over many places)
                if active and active < share then share = active end
                local x, y = px / 100 * zy.w, py / 100 * zy.h
                local gx, gy = math.floor(x / cell), math.floor(y / cell)
                local found
                for dx = -1, 1 do
                    for dy = -1, 1 do
                        local bucket = grid[(gx + dx) * 4096 + (gy + dy)]
                        if bucket then
                            for _, s in ipairs(bucket) do
                                if (s.x - x) ^ 2 + (s.y - y) ^ 2 <= cell * cell then found = s break end
                            end
                        end
                        if found then break end
                    end
                    if found then break end
                end
                if found then
                    -- the stop sits in the middle of its spawn points (weighted), so the arrow leads to the group, not to its edge
                    local w0 = found.n
                    local wt = w0 + share
                    if wt > 0 then
                        found.x, found.y = (found.x * w0 + x * share) / wt, (found.y * w0 + y * share) / wt
                        found.px, found.py = (found.px * w0 + px * share) / wt, (found.py * w0 + py * share) / wt
                    end
                    found.n = found.n + share
                    found.value = found.value + t.value * share
                    found.work = found.work + t.work * share * Farm.DOWNTIME
                    found.types[t.name] = (found.types[t.name] or 0) + share
                else
                    stopKey = stopKey + 1
                    local s = { x = x, y = y, px = px, py = py, n = share, value = t.value * share, work = t.work * share * Farm.DOWNTIME, types = { [t.name] = share },
                                k = stopKey, field = field, pk = p }
                    stops[#stops + 1] = s
                    local key = gx * 4096 + gy
                    grid[key] = grid[key] or {}
                    table.insert(grid[key], s)
                end
            end
        end
    end
    if #stops > Farm.MAX_STOPS then                      -- a zone with a great many spots: the richest ones, in a steady order
        table.sort(stops, function(a, b)
            if a.value ~= b.value then return a.value > b.value end
            return a.k < b.k
        end)
        while #stops > Farm.MAX_STOPS do stops[#stops] = nil end
    end
    -- (every spawn point is a place somebody gathered or killed, so it is walkable ground: Terrain.lua marks it so; no spot is left out for
    -- looking like a mountain on the map art)
    if field and field.prior then
        -- only the biggest piece of ground of the zone: a spot the rest cannot walk to without leaving the zone (or crossing a wall) is left out
        if FG.Terrain.Components and #stops > 0 then
            local comp = FG.Terrain.Components(field)
            local sums, count = {}, 0
            for _, s in ipairs(stops) do
                s.comp = comp[FG.Terrain.CoarseCell(s.px / 100, s.py / 100)] or 0
                sums[s.comp] = (sums[s.comp] or 0) + s.value
            end
            local best, bv
            for c2, v in pairs(sums) do
                count = count + 1
                if not bv or v > bv then best, bv = c2, v end
            end
            if count > 1 then
                local kept2 = {}
                for _, s in ipairs(stops) do if s.comp == best then kept2[#kept2 + 1] = s end end
                stops = kept2
            end
        end
    end
    return stops, zy
end

-- a short closed tour: nearest neighbour, then 2-opt for a little while
-- True walking distances for a zone (Farm.SWEEP): from every spawn point (and the two flight masters) the cheapest way over the ground to every other,
-- kept as how many times longer than the straight line it is. Done a few points at a time (Yield) while the routes are built.
local function Exact(zone, list, Yield)
    local cfg = Farm.SWEEP[zone]
    if not (cfg and FG.Terrain and FG.Terrain.RatiosFrom) then return end
    local f = FG.Terrain.Field(zone)
    for _, st in ipairs(list) do
        if st.pk and not (f.exact and f.exact[st.pk]) then
            Row(f, st)
            if Yield then Yield() end
        end
    end
end

-- A clock of the time spent working (not the frames given back to the game in between): a long improvement loop gives the game its turn
-- inside a route build (Farm.Yielder) and still keeps to its time budget.
local function WorkClock()
    local c = { work = 0, t = Now(), y = yieldedMs }
    function c.Spent()
        c.work = c.work + (Now() - c.t) - (yieldedMs - c.y)
        if Farm.Yielder then Farm.Yielder() end
        c.t, c.y = Now(), yieldedMs
        return c.work
    end
    return c
end

-- 2-opt over a ring of stops, within a time budget (work time: the frames given to the game do not count)
local function TwoOpt(order, sweep)
    local n = #order
    local clock = WorkClock()
    local budget = sweep and 120 or (n > 60 and 80 or 25)
    local improved = true
    local passes = 0
    while improved and passes < (sweep and 40 or 12) do
        improved = false
        passes = passes + 1
        for i = 1, n - 2 do
            if clock.Spent() > budget then improved = false break end
            local a, b = order[i], order[i + 1]
            for j = i + 2, n do
                local c, e = order[j], order[j % n + 1]
                if a ~= e and not (sweep and j == n) then               -- (the flight back is not an edge to move)
                    local delta = Dist(a, c) + Dist(b, e) - Dist(a, b) - Dist(c, e)
                    if delta < -1e-6 then
                        local lo, hi = i + 1, j
                        while lo < hi do order[lo], order[hi] = order[hi], order[lo]; lo = lo + 1; hi = hi - 1 end
                        improved = true
                        a, b = order[i], order[i + 1]
                    end
                end
            end
        end
        if clock.Spent() > budget then break end
    end
    return order
end

local function RingLength(order)
    local n, total = #order, 0
    for i = 1, n do total = total + Dist(order[i], order[i % n + 1]) end
    return total
end

-- The tree start: the shortest set of links that joins every stop (a minimum spanning tree, by straight distance), walked depth first with
-- the nearest branch first. A zone with valleys and dead ends comes out as one branch after the other, where the nearest-neighbour start
-- leaves a valley half done and comes back for the rest.
local function TreeOrder(stops)
    local n = #stops
    local root = 1
    for i = 2, n do if stops[i].x < stops[root].x then root = i end end
    local inTree, best, parent = { [root] = true }, {}, {}
    local children = {}
    for i = 1, n do children[i] = {} end
    for i = 1, n do
        if i ~= root then best[i] = (stops[i].x - stops[root].x) ^ 2 + (stops[i].y - stops[root].y) ^ 2; parent[i] = root end
    end
    for _ = 2, n do
        if Farm.Yielder then Farm.Yielder() end                    -- (inside a build: the game gets its turn)
        local pick, pd
        for i = 1, n do
            if not inTree[i] and (not pd or best[i] < pd) then pick, pd = i, best[i] end
        end
        if not pick then break end
        inTree[pick] = true
        local list = children[parent[pick]]
        list[#list + 1] = pick
        local ps = stops[pick]
        for i = 1, n do
            if not inTree[i] then
                local d = (stops[i].x - ps.x) ^ 2 + (stops[i].y - ps.y) ^ 2
                if d < best[i] then best[i], parent[i] = d, pick end
            end
        end
    end
    local order = {}
    local function Walk(i)
        order[#order + 1] = stops[i]
        local here = stops[i]
        table.sort(children[i], function(x, y)
            local dx = (stops[x].x - here.x) ^ 2 + (stops[x].y - here.y) ^ 2
            local dy = (stops[y].x - here.x) ^ 2 + (stops[y].y - here.y) ^ 2
            if dx ~= dy then return dx < dy end
            return x < y
        end)
        for _, c in ipairs(children[i]) do Walk(c) end
    end
    Walk(root)
    return order
end

local function Tour(stops, sweep)
    local n = #stops
    if n <= 2 then return stops end
    local order, used = {}, {}
    local cur = 1
    local last
    if sweep then
        -- start at the first flight master, end at the second: the others are visited in between
        for i, s in ipairs(stops) do
            if s.role == "start" then cur = i elseif s.role == "finish" then last = i; used[i] = true end
        end
    else
        for i = 2, n do if stops[i].x < stops[cur].x then cur = i end end
    end
    for _ = 1, (last and n - 1 or n) do
        order[#order + 1] = stops[cur]
        used[cur] = true
        if Farm.Yielder then Farm.Yielder() end
        local best, bd
        local c = stops[cur]
        for i = 1, n do
            if not used[i] then
                local d
                if sweep then d = Dist(stops[i], c) else d = (stops[i].x - c.x) ^ 2 + (stops[i].y - c.y) ^ 2 end      -- a sweep: the way over the ground, not the straight line across a cliff
                if not bd or d < bd then best, bd = i, d end
            end
        end
        if not best then break end
        cur = best
    end
    if last then order[#order + 1] = stops[last] end
    order = TwoOpt(order, sweep)
    if sweep or n < 8 then return order end
    -- the tree start as well: the shorter of the two, after the same improvement, is kept
    local tree = TwoOpt(TreeOrder(stops), false)
    if #tree == n and RingLength(tree) < RingLength(order) - 1e-6 then
        Farm.treeWins = (Farm.treeWins or 0) + 1
        return tree
    end
    Farm.nnWins = (Farm.nnWins or 0) + 1
    return order
end

-- seconds to get from one stop to the next
local function Leg(d, mountSpeed)
    d = d * Farm.DETOUR
    if mountSpeed and d > 70 then return (d / mountSpeed + 2) * Farm.DOWNTIME end         -- mount up for a long leg
    return d / Farm.RUN * Farm.DOWNTIME
end

-- seconds from one stop to the next: the flight back of a sweep takes what it takes, the rest is a walk or a ride
local function Hop(a, b, mountSpeed)
    if a.flight and b.flight then return a.backSeconds or 60 end
    return Leg(Dist(a, b), mountSpeed)
end

-- the numbers of a route over `order`. loop = true: a loop walked again and again (the way back to the first stop is part of it, and a lap
-- shorter than the respawn time finds only part of the stops back). Otherwise one pass: it ends at its last stop and every stop is up.
local function Evaluate(order, mountSpeed, respawn, loop)
    local n = #order
    local travel, yards, value, work = 0, 0, 0, 0
    local legs = (loop or (order[1] and order[1].flight)) and n or n - 1          -- (a sweep's last leg is the flight back)
    for i = 1, n do
        if i <= legs then
            local d = Dist(order[i], order[i % n + 1])
            yards = yards + d
            travel = travel + Hop(order[i], order[i % n + 1], mountSpeed)
        end
        value = value + order[i].value
        work = work + order[i].work
        for _, c in ipairs(order[i].covers or {}) do              -- a node beside the path: a short detour from the corridor
            value, work = value + c.value, work + c.work
            travel = travel + Leg(c.detour, mountSpeed)
            yards = yards + c.detour
        end
    end
    local eff = 1
    if loop then
        for _ = 1, 4 do
            local t = travel + eff * work
            eff = math.min(1, t / respawn)
        end
    end
    local lap = travel + eff * work
    return { lap = lap, travel = travel, work = work, yards = yards, value = value * eff, fullValue = value, eff = eff,
             gph = lap > 0 and value * eff * 3600 / lap or 0 }
end

---------------------------------------------------------------------------
-- Routes
---------------------------------------------------------------------------
-- opts: skill (nil = every node), level, mount ("auto" | "on" | "off"), kind
local function Prepare(kind, opts)
    local level = opts.level or (UnitLevel and UnitLevel("player")) or 60
    -- "auto": a mount only when the character has one; "on": as if it had one (its level's speed); "off": on foot
    local mount
    if opts.mount == "on" then mount = Farm.MountSpeed(level, true)
    elseif opts.mount ~= "off" then mount = Farm.MountSpeed(level) end
    Farm.RUN = FG.RunSpeed and FG:RunSpeed() or 7
    local targets = {}
    local usable = FG.GatherUsableZones
    for _, t in ipairs(Farm.Targets(kind)) do
        -- (an elite fits your level only when it is not above it: at level + 3 it would kill you)
        local fits = not opts.fit or not t.mob or t.level <= level + (t.elite and 0 or 3)
        local limit = SkillFor(opts, t.kind)
        local skins = t.skin and opts.skinSkill and t.skin.req <= opts.skinSkill
        -- a combat route aimed at one item: only the mobs that give it (from the loot, or from the skin when you can take it)
        local aimed = true
        if opts.item and t.kind == "combat" then
            local x = PartOf(t, opts.item) or (skins and t.skin and PartOf(t.skin, opts.item))
            aimed = type(x) == "table" and x.rate >= Farm.TARGET_MIN_RATE / 2          -- (x is false when the skin is above your skill)
            if aimed and not PartOf(t, opts.item) then skins = "must" end              -- (the item is the skin: always skin)
        end
        if aimed and (t.value > 0 or skins) and (not limit or t.req <= limit) and fits then
            local copy = {}
            for k2, v in pairs(t) do copy[k2] = v end
            if t.kind == "combat" then
                -- a kill: the fight, the pull and the loot, and the skin when you can take it
                local fight = t.elite and Farm.EliteWork(t.level, level, t.hp) or Farm.KillSeconds(t.level, level, t.hp)
                local base = fight + Farm.PULL_TIME + Farm.LOOT_TIME
                -- the skin only when it earns, for its own seconds, at least what the kill does (a cheap hide is left on a rich mob)
                if skins == true and t.value > 0 and t.skin.value / Farm.SKIN_TIME < t.value / base then skins = false end
                copy.work = base + (skins and Farm.SKIN_TIME or 0)
                if t.elite then copy.death = Farm.DeathChance(t.level, level) end
                if skins then
                    copy.value = t.value + t.skin.value
                    copy.parts = {}
                    for _, x in ipairs(t.parts) do copy.parts[#copy.parts + 1] = x end
                    for _, x in ipairs(t.skin.parts) do copy.parts[#copy.parts + 1] = x end
                    table.sort(copy.parts, function(x, y) return x.rate * x.unit > y.rate * y.unit end)
                    copy.icon = copy.parts[1] and copy.parts[1].id or copy.icon
                    copy.skinned = true
                end
            elseif t.elite then
                copy.work = Farm.EliteWork(t.level, level, t.hp) + Farm.SKIN_TIME + Farm.PULL_TIME
                copy.death = Farm.DeathChance(t.level, level)
            elseif t.mob then
                copy.work = Farm.KillSeconds(t.level, level, t.hp) + Farm.SKIN_TIME + Farm.PULL_TIME
            else
                copy.work = t.handle + (mount and 1.5 or 0)
            end
            local rare = Farm.RARE[t.name]
            if rare then
                copy.respawn, copy.active = rare.respawn, rare.active          -- MakeStops scales the stops by it
            end
            targets[#targets + 1] = copy
        end
    end
    local zones = {}
    for _, t in ipairs(targets) do
        for z in pairs(t.points) do zones[z] = zones[z] or {} ; table.insert(zones[z], t) end
    end
    return targets, zones, mount, level, usable
end

-- Tighten a route: a stop that costs more time than it earns (a spot far off the way, or one where a node is rarely up) is dropped. The order
-- stays as it is, so nothing has to be walked again.
--   opt.loop    the route is a loop (the respawn counts: see Evaluate); otherwise a pass, where every stop is up
--   opt.gain    drop stops only while that makes the route pay more per hour (a compact skinning area); otherwise keep the zone: a stop
--               goes only when it earns far less than the route does (Farm.KEEP_RATIO)
--   opt.minMobs never go under this many beasts (the stops' counts)
local function Prune(order, mount, respawn, opt)
    opt = opt or {}
    local n = #order
    if n <= 6 then return order end
    local loop, minMobs = opt.loop, opt.minMobs or 0
    local mobs = 0
    for i = 1, n do mobs = mobs + (order[i].n or 1) end
    -- the stops as a ring (previous and next), with the totals of the lap kept up to date: dropping a stop only changes the two legs
    -- around it, so every step is a few lookups, not a new lap
    local prev, nxt, alive = {}, {}, {}
    for i = 1, n do prev[i], nxt[i], alive[i] = (i - 2) % n + 1, i % n + 1, true end
    local function Leg2(i, j) return Hop(order[i], order[j], mount) end
    local travel, work, value = 0, 0, 0
    for i = 1, n do
        travel = travel + Leg2(i, nxt[i])
        work, value = work + order[i].work, value + order[i].value
    end
    local function Rate(tr, wk, vl)
        local eff = 1
        if loop then for _ = 1, 4 do eff = math.min(1, (tr + eff * wk) / respawn) end end
        local lap = tr + eff * wk
        return lap > 0 and vl * eff * 3600 / lap or 0
    end
    local ratio = {}
    local function Ratio(i)
        local p, q = prev[i], nxt[i]
        local saved = Leg2(p, i) + Leg2(i, q) - Leg2(p, q)
        if order[i].keep then return math.huge end                  -- the flight masters of a sweep stay
        return order[i].value / math.max(saved + order[i].work, 0.1)
    end
    for i = 1, n do ratio[i] = Ratio(i) end
    local best = Rate(travel, work, value)
    -- how much of the route's rate a stop must earn to stay (opt.keepSecondary: a hotspot of a hybrid's secondary profession alone)
    local function Th(i)
        if opt.gain then return 1 end
        return (order[i].secondary and opt.keepSecondary) or opt.keep or Farm.KEEP_RATIO
    end
    local count = n
    while count > 6 do
        local worst, wk
        for i = 1, n do
            if alive[i] then
                local key = ratio[i] / Th(i)
                if not wk or key < wk then worst, wk = i, key end
            end
        end
        local wr = ratio[worst]
        if wr == math.huge then break end                             -- only the kept ends are left
        local p, q = prev[worst], nxt[worst]
        local newTravel = travel - Leg2(p, worst) - Leg2(worst, q) + Leg2(p, q)
        local g = Rate(newTravel, work - order[worst].work, value - order[worst].value)
        if mobs - (order[worst].n or 1) < minMobs then break end
        if not opt.gain then
            -- keep the zone: a stop goes only when it earns far less than the route does (a spot far off the way, a lone rare node)
            if wr >= Th(worst) * best / 3600 then break end
        elseif g <= best * 1.001 then break end
        mobs = mobs - (order[worst].n or 1)
        travel, work, value, best = newTravel, work - order[worst].work, value - order[worst].value, g
        alive[worst] = false
        nxt[p], prev[q] = q, p
        count = count - 1
        ratio[p], ratio[q] = Ratio(p), Ratio(q)
    end
    if count == n then return order end
    local out = {}
    local start
    for i = 1, n do if alive[i] then start = i break end end
    local k = start
    for _ = 1, count do out[#out + 1] = order[k]; k = nxt[k] end
    return out
end

-- On the way: the loop is planned for the most valuable kinds, but it passes other spots (a vein of another kind next to the path, a lesser
-- herb in the middle of the loop). Those are picked up as well: a spot within a stop's reach joins that stop, a spot a short step off the
-- path becomes a stop of its own when what it gives pays better than half of what the loop earns per second.
Farm.ON_THE_WAY_YARDS = 60
local function Absorb(order, rest, mount, respawn)
    local out = {}
    for _, s2 in ipairs(order) do
        local types = {}
        for k2, v in pairs(s2.types) do types[k2] = v end
        out[#out + 1] = { x = s2.x, y = s2.y, px = s2.px, py = s2.py, n = s2.n, value = s2.value, work = s2.work, types = types, k = s2.k, field = s2.field, pk = s2.pk,
                          flight = s2.flight, keep = s2.keep, label = s2.label, role = s2.role, backSeconds = s2.backSeconds,
                          members = s2.members, hot = s2.hot }                                -- (a hotspot keeps its spawn points)
    end
    if not rest or #rest == 0 or #out < 2 then return out end
    local ev = Evaluate(out, mount, respawn, false)
    local rate = ev.value / math.max(ev.lap, 1)
    for _, r in ipairs(rest) do
        if r.value > 0 then
            local merged
            for _, o in ipairs(out) do
                if not o.flight and (o.x - r.x) ^ 2 + (o.y - r.y) ^ 2 <= Farm.STOP_RADIUS ^ 2 then merged = o break end
            end
            if merged then
                merged.n = merged.n + r.n
                merged.value = merged.value + r.value
                merged.work = merged.work + r.work
                for k2, v in pairs(r.types) do merged.types[k2] = (merged.types[k2] or 0) + v end
            else
                local n = #out
                local bi, bd
                for i = 1, n do
                    local a, b = out[i], out[i % n + 1]
                    -- straight distances only: a spot worth picking up is next to the path, and this is the cheap way to find which leg
                    local d = math.sqrt((a.x - r.x) ^ 2 + (a.y - r.y) ^ 2) + math.sqrt((r.x - b.x) ^ 2 + (r.y - b.y) ^ 2) - math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
                    if not (a.flight and b.flight) and (not bd or d < bd) then bi, bd = i, d end
                end
                if bd and bd <= Farm.ON_THE_WAY_YARDS then
                    local a, b = out[bi], out[bi % n + 1]
                    local detour = Hop(a, r, mount) + Hop(r, b, mount) - Hop(a, b, mount)
                    if r.value >= 0.5 * rate * (detour + r.work) then
                        local types = {}
                        for k2, v in pairs(r.types) do types[k2] = v end
                        table.insert(out, bi + 1, { x = r.x, y = r.y, px = r.px, py = r.py, n = r.n, value = r.value, work = r.work, types = types, k = r.k, field = r.field, pk = r.pk })
                    end
                end
            end
        end
    end
    return out
end

-- A route is one way through the zone: from one end to the other, a short step from each node to the next. The ring the tour made is cut at its
-- longest leg, then improved as an open way (2-opt with both ends free) where a long step costs far more than its length (so many short steps are
-- better than a few long ones). A group of a few stops that only a very long step reaches is left out: not worth the trip.
Farm.LONG_LEG = 600                                            -- yards: a step longer than this is a trip of its own
Farm.FAR_STOPS = 10                                            -- a group of this many stops or fewer, behind a trip, is left out
local function OpenPath(order)
    local n = #order
    local function P(a, b)
        local d = Dist(a, b)
        return d + d * d / 500
    end
    local bi, bd = 1, -1
    for i = 1, n do
        local d = P(order[i], order[i % n + 1])
        if d > bd then bi, bd = i, d end
    end
    local path = {}
    for k = 1, n do path[k] = order[(bi + k - 1) % n + 1] end
    local clock = WorkClock()
    local passes, improved = 0, true
    while improved and passes < 20 do
        improved = false
        passes = passes + 1
        for i = 1, n - 1 do
            for j = i + 1, n do
                local old, new = 0, 0
                if i > 1 then old = old + P(path[i - 1], path[i]); new = new + P(path[i - 1], path[j]) end
                if j < n then old = old + P(path[j], path[j + 1]); new = new + P(path[i], path[j + 1]) end
                if new < old - 1e-6 then
                    local lo, hi = i, j
                    while lo < hi do path[lo], path[hi] = path[hi], path[lo]; lo = lo + 1; hi = hi - 1 end
                    improved = true
                end
            end
            if clock.Spent() > 250 then improved = false break end
        end
    end
    -- leave out a small group behind a very long step
    while #path > Farm.FAR_STOPS * 2 do
        local m, li, ld = #path, nil, Farm.LONG_LEG
        for i = 1, m - 1 do
            local d = Dist(path[i], path[i + 1])
            if d > ld then li, ld = i, d end
        end
        if not li then break end
        local cut
        if li <= Farm.FAR_STOPS and li <= m - li then cut = { 1, li }
        elseif m - li <= Farm.FAR_STOPS then cut = { li + 1, m } end
        if not cut then break end
        local out = {}
        for k = 1, m do if k < cut[1] or k > cut[2] then out[#out + 1] = path[k] end end
        path = out
    end
    return path
end

---------------------------------------------------------------------------
-- The corridor: a pass does not have to stop at every node. Herbs and ore show on the minimap (Find Herbs, Find Minerals), so a node close to
-- the path is seen on the way and picked up with a short detour. A stop is dropped from the path when every node it covered is still within
-- the corridor of the shortened path, and the straight way that replaces it is open ground (no wall, no hard slope) and not too long. What
-- it gave stays in the route: its nodes are "covered" by the stop the path passes them from, with the detour to fetch them (there and back).
-- The ends of the pass and the flight masters of a sweep always stay.
---------------------------------------------------------------------------
Farm.CORRIDOR_SHARE, Farm.CORRIDOR_MIN, Farm.CORRIDOR_MAX, Farm.CORRIDOR_DEFAULT = 0.6, 40, 90, 70
Farm.CORRIDOR_LEG = 400                                        -- yards: no straight leg of the corridor is longer (the arrow still needs bends)
Farm.CORRIDOR_LINE = 1.15                                      -- a leg whose ground is slower than this (Terrain.LineMult) is not cut straight

-- the corridor's half width in yards: a share of what the minimap shows when it is zoomed fully out, within limits
function Farm.CorridorYards()
    if C_Minimap and C_Minimap.GetViewRadius and Minimap and Minimap.GetZoom then
        local okZ, zoom = pcall(Minimap.GetZoom, Minimap)
        local ok, r = pcall(C_Minimap.GetViewRadius)
        zoom, r = FG.Plain(zoom, r)
        if okZ and ok and zoom == 0 and type(r) == "number" and r > 0 then
            return math.max(Farm.CORRIDOR_MIN, math.min(Farm.CORRIDOR_MAX, r * Farm.CORRIDOR_SHARE))
        end
    end
    return Farm.CORRIDOR_DEFAULT
end

-- What fetching a node beside the path costs over walking the path: you turn off a little before it and come back a little after it
-- (Farm.CORRIDOR_RUNUP yards each way), so a node d yards off the path costs 2 * (sqrt(d^2 + r^2) - r) yards more, not 2 * d.
Farm.CORRIDOR_RUNUP = 50
local function Extra(d)
    local r = Farm.CORRIDOR_RUNUP
    return 2 * (math.sqrt(d * d + r * r) - r)
end
Farm.CorridorExtra = Extra

-- the distance from a point to a segment, in yards (the points carry x, y in yards)
local function SegDist(p, a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    local l2 = dx * dx + dy * dy
    local t = l2 > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) or 0
    local qx, qy = a.x + t * dx, a.y + t * dy
    return math.sqrt((p.x - qx) ^ 2 + (p.y - qy) ^ 2)
end

local function Corridor(order, R, Yield)
    local n = #order
    if n <= 3 then return order end
    -- the path as a list with links; every stop starts as its own witness (it lies on the path)
    local nodes = {}
    for i, st in ipairs(order) do
        nodes[i] = { s = st, prev = i - 1 >= 1 and i - 1 or nil, next = i + 1 <= n and i + 1 or nil, alive = true, held = {} }
    end
    local held = {}                                             -- held[stop] = the extra yards of fetching it from the path (0 on the path)
    -- the segments of the path, each with the stops it covers ("witnesses"); a segment is named by its first node
    local function Seg(i) return nodes[i].s, nodes[nodes[i].next].s end
    local function Covered(p, skipA, skipB)
        -- the first live segment (but the two being replaced) within R of p
        for i = 1, n do
            if i % 64 == 0 and Yield then Yield() end
            local nd = nodes[i]
            if nd.alive and nd.next and i ~= skipA and i ~= skipB then
                local a, b = Seg(i)
                if SegDist(p, a, b) <= R then return i end
            end
        end
    end
    local removed, rounds = 0, 0
    repeat
        rounds = rounds + 1
        local any = false
        -- the stops whose removal saves the most walking first
        local moves = {}
        for i = 2, n - 1 do
            local nd = nodes[i]
            if nd.alive and nd.prev and nd.next and not nd.s.keep and not nd.s.flight then
                local a, b = nodes[nd.prev].s, nodes[nd.next].s
                local gain = math.sqrt((a.x - nd.s.x) ^ 2 + (a.y - nd.s.y) ^ 2) + math.sqrt((nd.s.x - b.x) ^ 2 + (nd.s.y - b.y) ^ 2)
                    - math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
                moves[#moves + 1] = { i = i, gain = gain }
            end
        end
        table.sort(moves, function(x, y) if x.gain ~= y.gain then return x.gain > y.gain end return x.i < y.i end)
        for _, mv in ipairs(moves) do
            local i = mv.i
            local nd = nodes[i]
            if nd.alive and nd.prev and nd.next then
                local pi, ni = nd.prev, nd.next
                local a, b = nodes[pi].s, nodes[ni].s
                local len = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
                local ok = len <= Farm.CORRIDOR_LEG
                local f = a.field
                if ok and f and a.px and b.px then
                    ok = FG.Terrain.Clear(f, a.px / 100, a.py / 100, b.px / 100, b.py / 100)
                        and FG.Terrain.LineMult(f, a.px / 100, a.py / 100, b.px / 100, b.py / 100) <= Farm.CORRIDOR_LINE
                end
                if ok then
                    -- everything the two old segments covered (and the stop itself) must still be covered: by the new segment, or another one.
                    -- And the route must not get slower: the walking saved has to pay for the extra fetching it causes.
                    local moving = { nd.s }
                    for _, c in ipairs(nodes[pi].held) do moving[#moving + 1] = c end
                    for _, c in ipairs(nd.held) do moving[#moving + 1] = c end
                    local place = {}
                    local added = 0
                    for _, c in ipairs(moving) do
                        local d = SegDist(c, a, b)
                        local seg = pi
                        if d > R then
                            seg = Covered(c, pi, i)
                            if not seg then ok = false break end
                            local sa, sb = Seg(seg)
                            d = SegDist(c, sa, sb)
                        end
                        local e = Extra(d)
                        added = added + e - (held[c] or 0)
                        place[#place + 1] = { c, seg, e }
                    end
                    if ok and mv.gain < added then ok = false end
                    if ok then
                        nodes[pi].held = {}
                        nd.held = {}
                        nd.alive = false
                        nodes[pi].next, nodes[ni].prev = ni, pi
                        for _, pl in ipairs(place) do
                            local c, seg = pl[1], pl[2]
                            nodes[seg].held[#nodes[seg].held + 1] = c
                            held[c] = pl[3]
                        end
                        removed, any = removed + 1, true
                    end
                end
            end
            if Yield then Yield() end
        end
    until not any or rounds >= 8
    if removed == 0 then return order end
    -- the stops that stay, each with the nodes it covers (the detour: to the node and back from the segment that passes it)
    local out = {}
    local i = 1
    while i do
        local nd = nodes[i]
        local st = nd.s
        local covers = {}
        if nd.next then
            local a, b = Seg(i)
            for _, c in ipairs(nd.held) do
                covers[#covers + 1] = { x = c.x, y = c.y, px = c.px, py = c.py, value = c.value, work = c.work, types = c.types, n = c.n,
                                        detour = Extra(SegDist(c, a, b)) }
            end
        end
        st.covers = #covers > 0 and covers or nil
        out[#out + 1] = st
        i = nd.next
    end
    return out
end
Farm.Corridor = Corridor

---------------------------------------------------------------------------
-- Find Minerals Optimization (a setting of the Gather page): hotspots instead of single spawns. Ore and herbs only stand on some of their spawn
-- points at a time, and Find Minerals / Find Herbs show the ones that are there on the minimap. So the route leads to the middle of a group of
-- spawn points (a hotspot, a circle of Farm.HotspotYards), the minimap shows which of them have a node, the player picks those and moves on
-- to the next hotspot. The hotspots are joined like the branches of a tree (the shortest links between them, walked branch by branch) and
-- then improved, so the route goes from group to group through the zone and does not come back.
--   a hotspot: the spawn point with the most value within the radius around it (not yet in a hotspot), the middle of the spawn points it
--   gathers (when that is walkable ground), and every one of them within the radius of that middle with no wall between: until every spawn
--   point is in one. What a hotspot gives is all its spawn points; its time is their gathering plus the walk from the middle through them
--   (the nearest next).
---------------------------------------------------------------------------
Farm.HOTSPOT_YARDS = 100                                       -- the radius of a hotspot (no more than what the minimap shows: Farm.DetectYards)

-- how far Find Minerals / Find Herbs show nodes: what the minimap shows when it is zoomed fully out (150 yards on WoW Forever)
function Farm.DetectYards()
    if C_Minimap and C_Minimap.GetViewRadius and Minimap and Minimap.GetZoom then
        local okZ, zoom = pcall(Minimap.GetZoom, Minimap)
        local ok, r = pcall(C_Minimap.GetViewRadius)
        zoom, r = FG.Plain(zoom, r)
        if okZ and ok and zoom == 0 and type(r) == "number" and r > 0 then return r end
    end
    return 150
end

function Farm.HotspotYards()
    return math.min(Farm.HOTSPOT_YARDS, Farm.DetectYards())
end

-- seedOk(stop): which spawn points may start a hotspot (all when nil). When no more may, the spawn points not in a hotspot are the second
-- result (a hybrid: the secondary's spots far from the primary's hotspots).
local function Hotspots(stops, R, Yield, zy, seedOk)
    local n = #stops
    local cell = R
    local grid = {}
    local function Key(x, y) return math.floor(x / cell) * 65536 + math.floor(y / cell) end
    for i, st in ipairs(stops) do
        local k = Key(st.x, st.y)
        grid[k] = grid[k] or {}
        table.insert(grid[k], i)
    end
    local function Near(x, y, fn)
        local gx, gy = math.floor(x / cell), math.floor(y / cell)
        for dx = -1, 1 do
            for dy = -1, 1 do
                for _, i in ipairs(grid[(gx + dx) * 65536 + (gy + dy)] or {}) do fn(i, stops[i]) end
            end
        end
    end
    local R2 = R * R
    local done = {}
    local left = n
    local out = {}
    while left > 0 do
        -- the seed: the spawn point with the most value within the radius (of what is not in a hotspot yet)
        local best, bestV
        for i, st in ipairs(stops) do
            if not done[i] and (not seedOk or seedOk(st)) then
                local v = 0
                Near(st.x, st.y, function(j, o)
                    if not done[j] and (o.x - st.x) ^ 2 + (o.y - st.y) ^ 2 <= R2 then v = v + o.value end
                end)
                if not bestV or v > bestV or (v == bestV and st.k < stops[best].k) then best, bestV = i, v end
            end
            if i % 32 == 0 and Yield then Yield() end
        end
        if not best then break end                                     -- (no spawn point left that may start one)
        local seed = stops[best]
        -- the middle of what the seed gathers (weighted by value); the seed itself when the middle is no walkable ground
        local sx, sy, sw = 0, 0, 0
        Near(seed.x, seed.y, function(j, o)
            if not done[j] and (o.x - seed.x) ^ 2 + (o.y - seed.y) ^ 2 <= R2 then
                local w = math.max(o.value, 1)
                sx, sy, sw = sx + o.x * w, sy + o.y * w, sw + w
            end
        end)
        local cx, cy = sx / sw, sy / sw
        local cpx, cpy = cx / zy.w * 100, cy / zy.h * 100                -- (yards on the zone map -> percent of it)
        local f = seed.field
        if f and not FG.Terrain.Clear(f, cpx / 100, cpy / 100, cpx / 100, cpy / 100) then
            cx, cy, cpx, cpy = seed.x, seed.y, seed.px, seed.py
        end
        -- its spawn points: within the radius of the middle, with no wall on the way (the seed always)
        local members = {}
        Near(cx, cy, function(j, o)
            if not done[j] and (o.x - cx) ^ 2 + (o.y - cy) ^ 2 <= R2 then
                if j == best or not f or FG.Terrain.Clear(f, cpx / 100, cpy / 100, o.px / 100, o.py / 100) then members[#members + 1] = j end
            end
        end)
        local seen = false
        for _, j in ipairs(members) do if j == best then seen = true end end
        if not seen then members[#members + 1] = best end
        stopKey = stopKey + 1
        local h = { x = cx, y = cy, px = cpx, py = cpy, n = 0, value = 0, work = 0, types = {}, k = stopKey, field = f, pk = seed.pk,
                    hot = { radius = R }, members = {} }
        -- the walk inside the hotspot: from the middle through its spawn points, the nearest next
        local loopYards, px2, py2 = 0, cx, cy
        local todo = {}
        for _, j in ipairs(members) do todo[#todo + 1] = j end
        while #todo > 0 do
            local bi, bd
            for q, j in ipairs(todo) do
                local o = stops[j]
                local d = (o.x - px2) ^ 2 + (o.y - py2) ^ 2
                if not bd or d < bd then bi, bd = q, d end
            end
            local o = stops[todo[bi]]
            loopYards = loopYards + math.sqrt(bd)
            px2, py2 = o.x, o.y
            table.remove(todo, bi)
        end
        -- (no way back to the middle: from the last node you head on to the next hotspot, which the leg between the middles already counts)
        h.work = loopYards * Farm.DETOUR / Farm.RUN * Farm.DOWNTIME            -- (seconds, with the same slack as every walk)
        h.hot.loopYards = loopYards
        for _, j in ipairs(members) do
            local o = stops[j]
            done[j] = true
            left = left - 1
            h.n = h.n + o.n
            h.value = h.value + o.value
            h.work = h.work + o.work                                          -- gathering it
            for name, c in pairs(o.types) do h.types[name] = (h.types[name] or 0) + c end
            local mt = {}
            for name, c in pairs(o.types) do mt[name] = c end
            h.members[#h.members + 1] = { x = o.x, y = o.y, px = o.px, py = o.py, types = mt, n = o.n, value = o.value }
        end
        h.hot.count = #h.members
        out[#out + 1] = h
        if Yield then Yield() end
    end
    local rest = {}
    for i, st in ipairs(stops) do if not done[i] then rest[#rest + 1] = st end end
    return out, rest
end
Farm.Hotspots = Hotspots

-- one route over the given stops. loop = true: a loop walked again and again (skinning); otherwise one pass through the zone.
-- opt (for a loop): minMobs, the fewest beasts the loop may keep
local function RouteFor(kind, zone, chosen, stopsList, mount, restStops, rest, loop, opt)
    local sweep = (not loop) and Farm.SWEEP[zone] or nil
    local sa, sb
    if sweep then
        sa, sb = SweepEnds(zone, ZoneYards(zone))
        if sa then
            local withEnds = { sa, sb }
            for _, s in ipairs(stopsList) do withEnds[#withEnds + 1] = s end
            stopsList = withEnds
        else
            sweep = nil
        end
    end
    local order = Tour(stopsList, sweep ~= nil)
    local respawn, wsum, rsum = 300, 0, 0
    for _, t in ipairs(chosen) do                 -- the respawn of the mix: weighted by what each kind is worth in the route
        local w = t.value * #(t.points[zone] or {})
        wsum, rsum = wsum + w, rsum + w * t.respawn
    end
    if wsum > 0 then respawn = rsum / wsum end
    if loop then
        order = Prune(order, mount, respawn, { loop = true, gain = true, minMobs = opt and opt.minMobs or 0 })
    else
        order = Prune(order, mount, respawn, { keep = opt and opt.keep, keepSecondary = opt and opt.keepSecondary })
        order = Absorb(order, restStops, mount, respawn)
        if not sweep and #order > 2 then order = OpenPath(order) end
        if not (opt and opt.hotspots) then
            for _, st in ipairs(order) do st.covers = nil end
            order = Corridor(order, Farm.CorridorYards(), Farm.Yielder)
        end
    end
    local ev = Evaluate(order, mount, respawn, loop)
    ev.open = (not loop and not sweep) or nil
    ev.loop = loop or nil
    ev.hotspots = (opt and opt.hotspots) or nil
    ev.kind, ev.zone, ev.order, ev.respawn = kind, zone, order, respawn
    ev.sweep = sweep ~= nil or nil
    ev.stops = #order - (sweep and 2 or 0)
    local nodes, types, byName = 0, {}, {}
    local covered = 0
    for _, s in ipairs(order) do
        for name, c in pairs(s.types) do
            nodes = nodes + c
            byName[name] = (byName[name] or 0) + c
        end
        for _, cv in ipairs(s.covers or {}) do
            covered = covered + 1
            for name, c in pairs(cv.types) do
                nodes = nodes + c
                byName[name] = (byName[name] or 0) + c
            end
        end
    end
    ev.covered = covered
    ev.nodes = math.floor(nodes + 0.5)
    for name, c in pairs(byName) do
        c = math.floor(c + 0.5)
        for _, list in ipairs({ chosen, rest or {} }) do
            for _, t in ipairs(list) do
                if t.name == name and c > 0 then types[#types + 1] = { name = name, kind = t.kind, count = c, value = t.value, chance = t.chance, req = t.req, icon = t.icon, parts = t.parts, level = t.levels } end
            end
        end
    end
    table.sort(types, function(a, b) return a.value * a.count > b.value * b.count end)
    ev.types = types
    ev.mount = mount
    return ev
end

-- A hybrid route (Farm.HYBRID): one hotspot pass through the zone. The hotspots grow round the primary's spawn points and take in every spot
-- of the secondary within their radius; the secondary's spots far from them become hotspots of their own, kept only where they pay as well as
-- the route. Elites are left out (a hunt of their own). nil when the zone has nothing of the primary.
local function HybridRoute(kind, zone, ts, mount, Yield)
    local parts = Farm.HYBRID[kind]
    local prim, sec = {}, {}
    for _, t in ipairs(ts) do
        if not t.elite then
            if t.kind == parts[1] then prim[#prim + 1] = t elseif t.kind == parts[2] then sec[#sec + 1] = t end
        end
    end
    if #prim == 0 then return nil end
    local zy = ZoneYards(zone)
    local chosen = {}
    for _, t in ipairs(prim) do chosen[#chosen + 1] = t end
    for _, t in ipairs(sec) do chosen[#chosen + 1] = t end
    -- the spawn points of both professions made into stops together, exactly as a normal route does it: one piece of ground (a spot the rest
    -- cannot walk to is left out, whichever profession it is for). A stop with anything of the primary is the primary's; the others are the
    -- secondary's.
    local isPrim = {}
    for _, t in ipairs(prim) do isPrim[t.name] = true end
    local ps, ss = {}, {}
    for _, st in ipairs(MakeStops(zone, chosen) or {}) do
        local p = false
        for name in pairs(st.types) do if isPrim[name] then p = true break end end
        if p then ps[#ps + 1] = st else st.secondary = true; ss[#ss + 1] = st end
    end
    if #ps < 3 then return nil end
    -- a zone with one way through it (Mount Hyjal): the true walking distances between every spot and the two flight masters, worked out
    -- first, exactly as the normal routes do (Build), so the pass goes round the ridges and not across them
    if Farm.SWEEP[zone] and Yield then
        local everything = {}
        for _, st in ipairs(ps) do everything[#everything + 1] = st end
        for _, st in ipairs(ss) do everything[#everything + 1] = st end
        for _, e in ipairs({ SweepEnds(zone, zy) }) do everything[#everything + 1] = e end
        Exact(zone, everything, Yield)
    end
    local R = Farm.HotspotYards()
    local function Assemble(secStops)
        local all = {}
        for _, st in ipairs(ps) do all[#all + 1] = st end
        for _, st in ipairs(secStops) do all[#all + 1] = st end
        if Yield then Yield() end
        local hs, rest = Hotspots(all, R, Yield, zy, function(st) return not st.secondary end)
        if #rest > 0 then
            for _, h in ipairs((Hotspots(rest, R, Yield, zy))) do h.secondary = true; hs[#hs + 1] = h end
        end
        if #hs < 2 then return nil end
        return RouteFor(kind, zone, chosen, hs, mount, nil, nil, false, { hotspots = true, keepSecondary = Farm.HYBRID_KEEP_SECONDARY })
    end
    local r = Assemble(ss)
    -- A spot of the secondary inside a hotspot costs its own time (a beast: the fight and the skinning; a node: the cast) and a few steps.
    -- It stays only when it earns what the route earns in that time; otherwise the route is made again without it.
    if r and r.gph and r.gph > 0 and #ss > 0 then
        local rate = r.gph / 3600 * Farm.HYBRID_KEEP_SECONDARY
        local steps = 2 * Farm.STOP_RADIUS / Farm.RUN * Farm.DETOUR * Farm.DOWNTIME
        local kept = {}
        for _, st in ipairs(ss) do
            if st.value / math.max(st.work + steps, 0.1) >= rate then kept[#kept + 1] = st end
        end
        if #kept < #ss then
            local r2 = Assemble(kept)
            if r2 and r2.gph >= r.gph then r = r2 end
        end
    end
    if r then
        r.hybrid = true
        r.secondaryHotspots = 0
        for _, st in ipairs(r.order) do if st.secondary then r.secondaryHotspots = r.secondaryHotspots + 1 end end
    end
    return r, chosen
end

-- Prices that may not hold. The gold per hour assumes every item sells at its lowest listing; for some items that is not safe:
--   "thin"   only a few are listed (Core.lua FG:PriceTrust): one seller sets the price
--   "spike"  the price on the few listed is far above what a vendor pays: it may be parked or manipulated
--   "flood"  the route brings in more in a session than the market takes: about a third of what sells in a day (the sales history of the
--            Full Scans, once 12 hours of scans stand behind it), or without that half of what is listed
-- Farm.ItemRisk(id, perHour) -> reason ("thin" | "spike" | "flood") and the figures behind it, or nil. Nothing is cut: the route is marked.
Farm.SESSION_HOURS = 2
Farm.SAT_MIN_DAYS = 0.5
Farm.VOLATILE_SHARE = 0.2                  -- a route is marked when at least this part of its value comes from prices that may not hold
function Farm.ItemRisk(id, perHour)
    if not FG:GetPrice(id) then return nil end                         -- (vendor items: no market to move)
    local trust, listed = FG:PriceTrust(id, nil)
    if trust == "dear" then return nil end                             -- (not counted at that price: see SellValue)
    if trust then return trust, listed end
    local perDay, days = FG:SoldPerDay(id)
    if perDay and (days or 0) < Farm.SAT_MIN_DAYS then perDay = nil end
    local cap
    if perDay then cap = math.max(perDay * 0.35, 3)
    else
        listed = listed or FG:ListedQuantity(id)
        if listed then cap = math.max(listed * 0.5, 5) end
    end
    local sold = (perHour or 0) * Farm.SESSION_HOURS
    if cap and sold > cap then return "flood", math.floor(cap + 0.5), math.floor(sold + 0.5), perDay ~= nil, listed end
    return nil
end

-- the route's prices that may not hold: route.volatile (the part of its value they make), route.risky ({ { id, reason, a, b }, ... },
-- the biggest first, at most 5)
local function Saturation(route)
    route.sat, route.volatile, route.risky = 1, 0, nil
    if route.lap <= 0 then return end
    local scale = route.eff * 3600 / route.lap
    local items, list = {}, {}
    for _, t in ipairs(route.types) do
        for _, p in ipairs(t.parts or {}) do
            local e = items[p.id]
            if not e then e = { id = p.id, units = 0, unit = p.unit }; items[p.id] = e; list[#list + 1] = e end
            e.units = e.units + t.count * p.rate * scale
        end
    end
    local total, risky = 0, 0
    local flagged = {}
    for _, e in ipairs(list) do
        local v = e.units * e.unit
        total = total + v
        local why, a, b, sales, listed = Farm.ItemRisk(e.id, e.units)
        if why then
            risky = risky + v
            flagged[#flagged + 1] = { id = e.id, why = why, a = a, b = b, sales = sales, listed = listed, v = v }
        end
    end
    table.sort(flagged, function(x, y) return x.v > y.v end)
    while #flagged > 5 do flagged[#flagged] = nil end
    for _, f in ipairs(flagged) do f.v = nil end
    route.volatile = total > 0 and risky / total or 0
    route.risky = #flagged > 0 and flagged or nil
end

---------------------------------------------------------------------------
-- Skinning areas: the best compact group of beasts of a zone, as a loop. Around the densest groups (centres apart from each other) circles of
-- a few sizes are tried; each one with enough beasts gets a quick loop (nearest neighbour) and its gold per hour, and the best few are then
-- planned in full (the loop improved over the ground, the stops that do not pay dropped while the area keeps its beasts).
---------------------------------------------------------------------------
local function QuickLoop(stops)
    local n = #stops
    if n <= 2 then return stops end
    local order, used, cur = {}, {}, 1
    for i = 2, n do if stops[i].x < stops[cur].x then cur = i end end
    for _ = 1, n do
        order[#order + 1] = stops[cur]
        used[cur] = true
        local best, bd
        local c = stops[cur]
        for i = 1, n do
            if not used[i] then
                local d = (stops[i].x - c.x) ^ 2 + (stops[i].y - c.y) ^ 2
                if not bd or d < bd then best, bd = i, d end
            end
        end
        if not best then break end
        cur = best
    end
    return order
end

-- A mob area as a loop of hotspots (the tree-style circles of the Optimization routes): the area's spawn points gathered into circles of
-- Farm.HotspotYards() round their richest groups, walked as a loop. A hotspot's count is the mobs in it (the run window moves on once you
-- have looted about that many, or when you head for the next); the loop keeps only the hotspots that pay for the walk, so where mobs come
-- back slowly it settles on a few rich ones (or one: a single circle to stay in and farm as they respawn).
local function AreaLoop(kind, z, ts, members, mount, minMobs, Yield)
    local zy = ZoneYards(z)
    if zy and #members >= 4 then
        local hs = Hotspots(members, Farm.HotspotYards(), Yield, zy)
        if #hs >= 1 then
            for _, h in ipairs(hs) do h.hot.count = math.max(1, math.floor(h.n + 0.5)) end
            return RouteFor(kind, z, ts, hs, mount, nil, nil, true, { minMobs = minMobs, hotspots = true })
        end
    end
    return RouteFor(kind, z, ts, members, mount, nil, nil, true, { minMobs = minMobs })
end

local function SkinArea(kind, z, ts, mount, Yield)
    local stops = MakeStops(z, ts)
    if not stops or #stops < 3 then return nil end
    Yield()
    local respawn = Farm.RESPAWN[kind] or Farm.RESPAWN.skinning
    -- the centres: every stop scored by the value of the beasts within 200 yards, the best ones that are not next to a better one
    local scored = {}
    for _, s in ipairs(stops) do
        local val = 0
        for _, o in ipairs(stops) do
            if (o.x - s.x) ^ 2 + (o.y - s.y) ^ 2 <= 40000 then val = val + o.value end
        end
        scored[#scored + 1] = { s = s, val = val }
        Yield()
    end
    Yield()
    table.sort(scored, function(a, b) if a.val ~= b.val then return a.val > b.val end return a.s.k < b.s.k end)
    local seeds = {}
    for _, e in ipairs(scored) do
        local near = false
        for _, sd in ipairs(seeds) do
            if (sd.x - e.s.x) ^ 2 + (sd.y - e.s.y) ^ 2 < 120 * 120 then near = true break end
        end
        if not near then seeds[#seeds + 1] = e.s end
        if #seeds >= Farm.AREA_SEEDS then break end
    end
    -- the circles round each centre, with a quick loop each
    local cands = {}
    for _, sd in ipairs(seeds) do
        for _, R in ipairs(Farm.AREA_RADII) do
            local members, mobs = {}, 0
            for _, o in ipairs(stops) do
                if (o.x - sd.x) ^ 2 + (o.y - sd.y) ^ 2 <= R * R then members[#members + 1] = o; mobs = mobs + o.n end
            end
            if mobs >= Farm.MIN_MOBS_FALLBACK and #members >= 3 then
                local ev = Evaluate(QuickLoop(members), mount, respawn, true)
                cands[#cands + 1] = { members = members, mobs = mobs, gph = ev.gph, seed = sd, R = R }
            end
            Yield()
        end
    end
    if #cands == 0 then return nil end
    -- the areas with enough beasts come first; a zone without one offers its best smaller group
    local big = {}
    for _, c in ipairs(cands) do if c.mobs >= Farm.MIN_MOBS then big[#big + 1] = c end end
    local pool = #big > 0 and big or cands
    local minMobs = #big > 0 and Farm.MIN_MOBS or Farm.MIN_MOBS_FALLBACK
    table.sort(pool, function(a, b) return a.gph > b.gph end)
    local best
    for i = 1, math.min(Farm.AREA_REFINE, #pool) do
        local c = pool[i]
        local r = AreaLoop(kind, z, ts, c.members, mount, minMobs, Yield)
        r.area = { px = c.seed.px, py = c.seed.py, radius = c.R }
        r.small = (#big == 0) or nil
        if not best or r.gph > best.gph then best = r end
        Yield()
    end
    return best
end

---------------------------------------------------------------------------
-- [ELITE] hunts: elites are few and many of them walk about, so no compact area has 15 of them. A hunt is a loop over every place the
-- zone's elites stand or walk (each place counts for its share of the few that are up at a time), walked again and again; the places
-- that do not pay for the walk are dropped. The time of a kill includes the rest after it and the risk (Farm.EliteWork).
---------------------------------------------------------------------------
local function Risk(route, ts, level)
    -- deaths an hour: the kills of a lap times the chance each one goes wrong
    local per = 0
    for _, ty in ipairs(route.types or {}) do
        for _, t in ipairs(ts) do
            if t.name == ty.name then per = per + ty.count * (route.eff or 1) * (t.death or Farm.DeathChance(t.level, level)) end
        end
    end
    route.deaths = route.lap > 0 and per * 3600 / route.lap or 0
end

local function Hunt(kind, z, ts, mount, level, Yield)
    local stops = MakeStops(z, ts, Farm.HUNT_RADIUS)
    if not stops or #stops < 3 then return nil end
    Yield()
    local r = RouteFor(kind, z, ts, stops, mount, nil, nil, true, { minMobs = 0 })
    if not r or (r.nodes or 0) < 1 or r.gph <= 0 then return nil end
    r.elite, r.hunt = true, true
    Risk(r, ts, level)
    return r
end

---------------------------------------------------------------------------
-- [DUNGEON] clears: every beast of the dungeon (Data_Elites.lua: how many of each one clear has, estimated from how often each is
-- looted against its bosses), killed and skinned, then out, reset and in again. The game allows 5 instances an hour, so a run takes at
-- least 12 minutes of the hour. A beast you cannot skin yet is still in the way: its fight counts, its skin does not. The route is
-- the dungeon's entrance: inside, you clear it.
---------------------------------------------------------------------------
-- Where a dungeon's door is. The addon ships only which zone it is in (Data_Elites.lua, from Wowhead's dungeon pages); the spot in that
-- zone comes from the game itself: the dungeon entrance pins of the world map when the client has them, else the spot you last stood on
-- outside before you went in (learned the first time, kept in db.dungeonDoors). Returns name, zone, x, y (0-100), or nil when not known.
local doorPins = {}                -- instance -> { x, y } from the map pins, or false (asked once a session)
local function DoorName(s)
    s = FG.Plain(s)
    if type(s) ~= "string" or s == "" then return nil end
    return (s:lower():gsub("^the ", ""))
end

local function DoorPin(inst, name, zone)
    local get = C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap
    local mapID = get and FG:MapIDForZone(zone)
    if not mapID then return false end
    local ok, list = pcall(get, mapID)
    if not ok or type(list) ~= "table" or #list == 0 then return false end
    local want = { DoorName(name) }
    if C_Map and C_Map.GetAreaInfo then                                  -- the dungeon's name in the game's language
        local okA, area = pcall(C_Map.GetAreaInfo, inst)
        if okA then want[#want + 1] = DoorName(area) end
    end
    local pick
    for pass = 1, 2 do                                                    -- the same name first, then one that holds the other
        for _, e in ipairs(list) do
            local n = type(e) == "table" and DoorName(e.name)
            if n then
                for _, w in ipairs(want) do
                    if n == w or (pass == 2 and (n:find(w, 1, true) or w:find(n, 1, true))) then pick = e break end
                end
            end
            if pick then break end
        end
        if pick then break end
    end
    if not pick and #list == 1 then pick = list[1] end
    local pos = pick and pick.position
    if not (pos and pos.GetXY) then return false end
    local x, y = FG.Plain(pos:GetXY())
    if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return false end
    return { math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 }
end

function Farm.DungeonEntrance(inst)
    local ent = D.dungeonEntrances and D.dungeonEntrances[inst]
    if not ent then return nil end
    local name, zone = ent[1], ent[2]
    local learned = FG.db and FG.db.dungeonDoors and FG.db.dungeonDoors[inst]
    if learned then return name, zone, learned[1], learned[2] end
    if doorPins[inst] == nil then
        local ok, spot = pcall(DoorPin, inst, name, zone)
        doorPins[inst] = ok and spot or false
    end
    local spot = doorPins[inst]
    if spot then return name, zone, spot[1], spot[2] end
    return nil
end

-- on going into a dungeon: the last spot outside (the terrain recorder's, on the map of the dungeon's own zone) is its door
function Farm.LearnDoor()
    if not (FG.db and IsInInstance and GetInstanceInfo) then return end
    local inside, kind = IsInInstance()
    if not FG.Plain(inside) or FG.Plain(kind) ~= "party" then return end
    local spot = FG.Terrain and FG.Terrain.lastSpot
    if not spot or not GetTime or GetTime() - spot.t > 300 then return end
    local here = DoorName(GetInstanceInfo())
    if not here then return end
    for inst, ent in pairs(D.dungeonEntrances or {}) do
        local area
        if C_Map and C_Map.GetAreaInfo then
            local ok, a = pcall(C_Map.GetAreaInfo, inst)
            area = ok and DoorName(a) or nil
        end
        if here == DoorName(ent[1]) or here == area then
            if FG:MapIDForZone(ent[2]) == spot.map then
                FG.db.dungeonDoors = FG.db.dungeonDoors or {}
                FG.db.dungeonDoors[inst] = { math.floor(spot.x * 1000 + 0.5) / 10, math.floor(spot.y * 1000 + 0.5) / 10 }
            end
            return
        end
    end
end

do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function() pcall(Farm.LearnDoor) end)
end

local function DungeonRoute(kind, inst, beasts, opts, mount, level)
    local ename, ezone, ex, ey = Farm.DungeonEntrance(inst)
    if not ex then return nil end
    local zy = ZoneYards(ezone)
    if not zy then return nil end
    local cat = Farm.DungeonTargets(kind)
    local value, work, kills, perRun, top = 0, 0, 0, 0, 0
    local types, names = {}, {}
    for _, b in ipairs(beasts) do
        local name, count, elite, hp = b[1], b[2], b[3] == 1, b[4]
        local t = cat[name]
        if t then
            if opts.fit and t.level > level + (elite and 0 or 3) then return nil end          -- a beast above you: not a run for you
            top = math.max(top, t.level)
            local fight, risk
            if elite then
                fight = Farm.EliteWork(t.level, level, hp, true)
                risk = Farm.DeathChance(t.level, level)
            else
                fight = Farm.KillSeconds(t.level, level, hp > 0 and hp or nil)
                risk = 0
            end
            local skins = (not opts.skill or t.req <= opts.skill) and t.value > 0
            work = work + count * (fight + Farm.PULL_TIME + Farm.DUNGEON_WALK + (skins and Farm.SKIN_TIME or 0)) * Farm.DOWNTIME
            kills = kills + count
            perRun = perRun + count * risk
            if skins then
                value = value + count * t.value
                types[#types + 1] = { name = name, count = count, value = t.value, chance = t.chance, req = t.req, icon = t.icon, parts = t.parts,
                                      level = t.levels, elite = elite or nil }
                names[#names + 1] = name
            end
        end
    end
    if value <= 0 or #types == 0 then return nil end
    table.sort(types, function(a, b) return a.value * a.count > b.value * b.count end)
    local run = work + Farm.DUNGEON_RESET
    local lap = math.max(run, Farm.DUNGEON_MIN_RUN)
    stopKey = stopKey + 1
    local tc = {}
    for _, ty in ipairs(types) do tc[ty.name] = ty.count end
    local stop = { x = ex / 100 * zy.w, y = ey / 100 * zy.h, px = ex, py = ey, n = kills, value = value, work = work, types = tc,
                   k = stopKey, pk = 0, label = ename .. L[" entrance"] }
    return { kind = kind, zone = ezone, dungeon = inst, dungeonName = ename, loop = true, lap = lap, run = run, travel = 0, work = work,
             yards = 0, value = value, fullValue = value, eff = 1, gph = value * 3600 / lap, order = { stop }, stops = 1, nodes = kills,
             covered = 0, types = types, mount = mount, respawn = lap, deaths = perRun * 3600 / lap, topLevel = top, names = names }
end

-- One build at a time: the work of a build shares its helpers (the yield of the ground searches, the progress shown on the Gather page), so a
-- build asked for while another runs waits for it.
local building, buildQueue = false, {}

-- all the routes of a profession, best gold per hour first. It works through the zones a few at a time (so the game does not
-- stall) and calls done(routes) at the end. stale(): true once nobody wants these routes any more (another filter or target item was
-- picked): a build that has not started is dropped, and one that is running stops at the next zone (done is still called, and ignored).
function Farm.Build(kind, opts, done, stale)
    if building then
        buildQueue[#buildQueue + 1] = { kind, opts, done, stale }
        return
    end
    if stale and stale() then
        local nxt = table.remove(buildQueue, 1)
        if nxt then Farm.Build(nxt[1], nxt[2], nxt[3], nxt[4]) end
        return
    end
    building = true
    opts = opts or {}
    local okPrep, targets, zones, mount, level = pcall(Prepare, kind, opts)
    if not okPrep then
        -- an error before the work starts must not leave the builder busy for good (every later build would wait forever): it is
        -- reported, the build ends with no routes, and the next one runs
        building = false
        if geterrorhandler then geterrorhandler()(targets) end
        if done then pcall(done, {}) end
        local nxt = table.remove(buildQueue, 1)
        if nxt then Farm.Build(nxt[1], nxt[2], nxt[3], nxt[4]) end
        return
    end
    local loop = Farm.LOOP_KINDS[kind] and true or false
    local zoneList = {}
    for z in pairs(zones) do
        local ok = true
        if opts.fit then
            local zl = FG.ZoneLevelTable and FG.ZoneLevelTable[z]
            if zl and zl[1] > level + 5 then ok = false end
        end
        local usableZones = FG.GatherUsableZones and FG:GatherUsableZones({ z }) or { z }
        if #usableZones == 0 then ok = false end
        if ok and ZoneYards(z) then zoneList[#zoneList + 1] = z end
    end
    table.sort(zoneList)
    local routes = {}
    Farm.progress = { kind = kind, done = 0, total = #zoneList }
    local sliceStart = 0
    -- the work yields once its time slice (8 ms) is used, so the game keeps drawing
    local function Yield()
        if Now() - sliceStart > 8 then
            local t = Now()
            coroutine.yield()
            yieldedMs = yieldedMs + (Now() - t)
        end
    end
    local function Work()
        for zi, z in ipairs(zoneList) do
            if stale and stale() then Farm.progress.done = #zoneList return end          -- nobody waits for these any more
            Farm.progress.done = zi - 1
            rowBudget = Farm.ROW_BUDGET_MS                                             -- every zone gets its own time for the ground searches
            local ts = zones[z]
            if FG.Terrain then FG.Terrain.Field(z).pairs = {} end                      -- the line costs of the zone before: not needed any more
            Yield()
            table.sort(ts, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
            local best
            local names = {}
            for c = 1, #ts do names[c] = ts[c].name end
            if Farm.HYBRID[kind] then
                local chosen
                best, chosen = HybridRoute(kind, z, ts, mount, Yield)
                if best then
                    names = {}
                    for c = 1, #chosen do names[c] = chosen[c].name end
                    if best.nodes < 5 then best = nil end
                end
            elseif loop then
                -- the normal beasts make the zone's area loop; its elites a hunt of their own ([ELITE]), never mixed in
                local normal, elites = {}, {}
                for _, t in ipairs(ts) do
                    if t.elite then elites[#elites + 1] = t else normal[#normal + 1] = t end
                end
                names = {}
                for c = 1, #normal do names[c] = normal[c].name end
                if #normal > 0 then best = SkinArea(kind, z, normal, mount, Yield) end
                if #elites > 0 then
                    local h = Hunt(kind, z, elites, mount, level, Yield)
                    if h then
                        local en = {}
                        for c = 1, #elites do en[c] = elites[c].name end
                        h.spec = { zone = z, names = en, k = 1, g = 1, hunt = true }
                        h.opts = KeepOpts(opts)
                        h.score = h.gph
                        routes[#routes + 1] = h
                    end
                end
            else
                if Farm.SWEEP[z] then
                    local ends = { SweepEnds(z, ZoneYards(z)) }
                    local everything = MakeStops(z, ts) or {}
                    for _, e in ipairs(ends) do everything[#everything + 1] = e end
                    Exact(z, everything, Yield)
                end
                -- the whole zone: every kind you can gather, in one pass
                local stops = MakeStops(z, ts)
                Yield()
                if stops and #stops >= 3 then
                    if opts.hotspots then
                        local hs = Hotspots(stops, Farm.HotspotYards(), Yield, ZoneYards(z))
                        if #hs >= 2 then best = RouteFor(kind, z, ts, hs, mount, nil, nil, false, { hotspots = true }) end
                    else
                        best = RouteFor(kind, z, ts, stops, mount, nil, nil, false)
                    end
                    if best and best.nodes < 5 then best = nil end
                end
            end
            if best then
                best.spec = { zone = z, names = names, k = 1, g = 1 }                  -- how to make the same route again (Farm.Materialize)
                best.opts = KeepOpts(opts)
                best.score = best.gph
                routes[#routes + 1] = best
            end
            Yield()
        end
        -- the dungeons: one clear run each ([DUNGEON]; skinning: Data_Elites.lua has its clears)
        if kind == "skinning" and not (stale and stale()) then
            for inst, beasts in pairs(D.dungeonBeasts or {}) do
                local r = DungeonRoute(kind, inst, beasts, opts, mount, level)
                if r then
                    r.spec = { zone = r.zone, names = r.names, k = 1, g = 1, dungeon = inst }
                    r.names = nil
                    r.opts = KeepOpts(opts)
                    r.score = r.gph
                    routes[#routes + 1] = r
                end
                Yield()
            end
        end
        Farm.progress.done = #zoneList
    end
    local co = coroutine.create(Work)
    -- the ground searches (Farm.lua's exact distances, Terrain.lua's zone outline) give the game its turn too: only inside this work
    Farm.Yielder = function() if coroutine.running() == co then Yield() end end
    if FG.Terrain then FG.Terrain.Yield = Farm.Yielder end
    local function Finish()
        for _, r in ipairs(routes) do
            if opts.item and r.lap and r.lap > 0 then
                local per = 0
                for _, ty in ipairs(r.types or {}) do
                    local x = PartOf(ty, opts.item)
                    if x then per = per + ty.count * x.rate end
                end
                r.item, r.itemPerHour = opts.item, per * (r.eff or 1) * 3600 / r.lap
            end
            Saturation(r)
            r.rawGph = r.gph
        end
        Farm.Calibrate(kind, routes)
        for _, r in ipairs(routes) do r.zoneName = r.dungeonName or FG:ZoneName(r.zone) end
        Farm.progress = nil
        Farm.Yielder = nil
        if FG.Terrain then FG.Terrain.Yield = nil end
        rowBudget = 0
        building = false
        if done then
            local ok, err = pcall(done, routes)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end
        local nxt = table.remove(buildQueue, 1)
        if nxt then Farm.Build(nxt[1], nxt[2], nxt[3], nxt[4]) end
    end
    local function Pump()
        sliceStart = debugprofilestop and debugprofilestop() or 0
        local ok, err = coroutine.resume(co)
        if not ok then
            if geterrorhandler then geterrorhandler()(err) end
            Finish()
        elseif coroutine.status(co) == "dead" then
            Finish()
        else
            C_Timer.After(0, Pump)                                         -- the next frame: 8 ms of work a frame
        end
    end
    Pump()
end

-- What your own runs of a profession made against the estimate corrects every route of it (FarmRun.Calibration). Applied whenever routes are
-- handed out, from the estimate the route was worked out with (rawGph), so a finished run does not make the routes come out again.
-- What each item of a route makes (the Gather page's "Show drops"): every item its nodes or mobs give, with the chance per node or kill,
-- how many an hour and the gold an hour it adds. The loot tables are read again (a saved route keeps only the 3 biggest items of each
-- kind), at today's prices; the shares are then scaled so they add up to the route's gold per hour (which also has the market's limit
-- and your runs' correction in it). Returns { items = { { id, perHour, gph, chance, per = "kill"|"node", sources = { { name, rate } } } },
-- other = gold an hour from the drops priced together (combat: rare world drops and gear at vendor price), total = route.gph }.
function Farm.RouteDrops(route)
    if not (route and route.types and (route.lap or 0) > 0) then return nil end
    local byName = {}
    for _, t in ipairs(Farm.Targets(route.kind)) do byName[(t.kind or route.kind) .. "|" .. t.name] = t end
    for _, t in pairs(Farm.DungeonTargets(route.kind)) do byName[route.kind .. "|" .. t.name] = byName[route.kind .. "|" .. t.name] or t end
    local scale = (route.eff or 1) * 3600 / route.lap
    local items, list, other, raw = {}, {}, 0, 0
    for _, ty in ipairs(route.types) do
        local t = byName[(ty.kind or route.kind) .. "|" .. ty.name]
        local parts = {}
        local kept = {}
        for _, x in ipairs(ty.parts or {}) do kept[x.id] = x end
        if t then
            for _, x in ipairs(t.parts or {}) do parts[#parts + 1] = x end
            -- a combat mob that was skinned on this route: its skin too (the route's own items say so)
            if t.skin then
                local skinned = false
                for _, x in ipairs(t.skin.parts) do if kept[x.id] then skinned = true end end
                if skinned then for _, x in ipairs(t.skin.parts) do parts[#parts + 1] = x end end
            end
            if t.other and t.other > 0 then other = other + ty.count * t.other * scale end
        else
            parts = ty.parts or {}
        end
        local mob = t and t.mob or (ty.kind or route.kind) == "skinning" or route.kind == "combat"
        for _, x in ipairs(parts) do
            local per = ty.count * x.rate * scale
            local e = items[x.id]
            if not e then
                e = { id = x.id, perHour = 0, gph = 0, units = 0, takes = 0, per = mob and "kill" or "node", sources = {} }
                items[x.id] = e; list[#list + 1] = e
            end
            e.perHour = e.perHour + per
            e.gph = e.gph + per * x.unit
            e.units, e.takes = e.units + ty.count * x.rate, e.takes + ty.count
            e.sources[#e.sources + 1] = { name = ty.name, rate = x.rate }
            raw = raw + per * x.unit
        end
    end
    raw = raw + other
    -- the market's limit and your runs' correction: the shares are scaled to the route's own gold per hour
    local f = raw > 0 and (route.gph or raw) / raw or 1
    for _, e in ipairs(list) do
        e.gph = e.gph * f
        e.chance = e.takes > 0 and e.units / e.takes or 0
        e.risk, e.riskA, e.riskB, e.riskSales, e.riskListed = Farm.ItemRisk(e.id, e.perHour)                -- (a price that may not hold)
        table.sort(e.sources, function(a, b) return a.rate > b.rate end)
    end
    table.sort(list, function(a, b) if a.gph ~= b.gph then return a.gph > b.gph end return a.id < b.id end)
    return { items = list, other = other * f, total = route.gph or raw, factor = f }
end

function Farm.Calibrate(kind, routes)
    local cal, calRuns = 1, 0
    if FG.FarmRun and FG.FarmRun.Calibration then cal, calRuns = FG.FarmRun.Calibration(kind) end
    for _, r in ipairs(routes or {}) do
        local raw = r.rawGph or r.gph
        r.rawGph = raw
        if calRuns > 0 then r.gph, r.cal, r.calRuns = raw * cal, cal, calRuns
        else r.gph, r.cal, r.calRuns = raw, nil, nil end
    end
    table.sort(routes or {}, function(a, b) return a.gph > b.gph end)
    for rank, r in ipairs(routes or {}) do r.rank = rank end
    return routes
end

-- routes of a profession kept for as long as the prices and the settings stay the same
local routeCache = {}

-- The skill in the cache key: only the skill levels where another kind of node or beast comes within reach matter (skill 87 and 88 give the
-- same routes), so a skill-up does not make the routes come out again unless it opens a new kind.
-- The steps (the skill each kind of node or beast needs) come from the route data (Capitalism_Routes, about 20 MB once loaded). They are
-- remembered in the save (db.farmSteps, per addon version and model), so a key - and the saved routes it finds - needs no route data: the
-- planner's routes and the Gather page's list of saved routes open without loading it.
local function AddonVersion()
    local f = (C_AddOns and C_AddOns.GetAddOnMetadata)
    local ok, v = pcall(f or function() end, "Capitalism", "Version")
    return ok and v or "?"
end
local stepsChecked = {}
local function SkillSteps(kind)
    local db = FG.db
    local stamp = AddonVersion() .. "|" .. Farm.MODEL
    db.farmSteps = (db.farmSteps and db.farmSteps.v == stamp) and db.farmSteps or { v = stamp }
    local steps = db.farmSteps[kind]
    -- (kept steps are used as they are; once the route data is loaded anyway, they are checked against it once a session)
    if steps and (not FG.RouteDataLoaded() or stepsChecked[kind]) then return steps end
    stepsChecked[kind] = FG.RouteDataLoaded() or nil
    local seen, list = {}, {}
    for _, t in ipairs(Farm.Targets(kind)) do
        if t.req and not seen[t.req] then seen[t.req] = true; list[#list + 1] = t.req end
    end
    table.sort(list)
    db.farmSteps[kind] = list
    return list
end
Farm.SkillSteps = SkillSteps
local function SkillKey(kind, skill)
    if not skill then return "all" end
    local top = 0
    for _, req in ipairs(SkillSteps(kind)) do
        if req <= skill and req > top then top = req end
    end
    return tostring(top)
end

local function Slot(kind, opts)
    local sk
    if Farm.HYBRID[kind] then
        local parts = {}
        for _, part in ipairs(Farm.HYBRID[kind]) do parts[#parts + 1] = SkillKey(part, SkillFor(opts, part)) end
        -- "h3": the hybrids of this version (routes saved by earlier ones, made another way, are never used again)
        sk = "h3," .. table.concat(parts, ",")
    elseif kind == "combat" then
        sk = "c1," .. (opts.skinSkill and SkillKey("skinning", opts.skinSkill) or "noskin")      -- (what you can skin changes the routes)
            .. (PickOn() and ",pp" or "")                                                          -- (and a Rogue's pockets)
    else
        sk = SkillKey(kind, opts.skill)
    end
    if Farm.LOOP_KINDS[kind] then sk = sk .. ",hs1" end
    return kind .. "|" .. sk .. "|" .. tostring(opts.fit) .. "|" .. tostring(opts.mount)
        .. (opts.hotspots and ("|hot" .. math.floor(Farm.HotspotYards() + 0.5)) or "")
        .. (opts.item and ("|i" .. opts.item) or "")
end

local function Key(kind, opts)
    return Slot(kind, opts) .. "|" .. (opts.level or 0) .. "|" .. Stamp()
end
local function GeoKey(kind, opts)
    return Slot(kind, opts) .. "|" .. (opts.level or 0) .. "|" .. GeoStamp()
end

-- the routes as they are saved between sessions, with their stops (and the nodes each stop covers): making them again takes a search of the
-- whole zone, and a route that is shown or started must be the one that was worked out. Only what a route needs is kept, not the ground.
local function SlimTypes(types)
    local out = {}
    for i, t in ipairs(types or {}) do
        local tc = {}
        for k2, v in pairs(t) do if k2 ~= "parts" then tc[k2] = v end end
        tc.parts = {}
        for _, p in ipairs(t.parts or {}) do
            if #tc.parts < 3 then tc.parts[#tc.parts + 1] = { id = p.id, rate = p.rate, unit = p.unit } end
        end
        out[i] = tc
    end
    return out
end
local function Slim(routes)
    local out = {}
    for _, r in ipairs(routes) do
        local c = {}
        for k2, v in pairs(r) do
            if k2 ~= "order" then c[k2] = v end
        end
        if r.order then
            c.order = {}
            for i, s2 in ipairs(r.order) do
                local types = {}
                for k2, v in pairs(s2.types) do types[k2] = v end
                local covers
                for _, cv in ipairs(s2.covers or {}) do
                    covers = covers or {}
                    local ct = {}
                    for k2, v in pairs(cv.types) do ct[k2] = v end
                    covers[#covers + 1] = { x = cv.x, y = cv.y, px = cv.px, py = cv.py, value = cv.value, work = cv.work, types = ct, n = cv.n, detour = cv.detour }
                end
                local members
                for _, m in ipairs(s2.members or {}) do
                    members = members or {}
                    local mt = {}
                    for k2, v in pairs(m.types) do mt[k2] = v end
                    members[#members + 1] = { x = m.x, y = m.y, px = m.px, py = m.py, types = mt, n = m.n, value = m.value }
                end
                c.order[i] = { x = s2.x, y = s2.y, px = s2.px, py = s2.py, n = s2.n, value = s2.value, work = s2.work, types = types, k = s2.k, pk = s2.pk,
                               flight = s2.flight, keep = s2.keep, label = s2.label, role = s2.role, backSeconds = s2.backSeconds, covers = covers,
                               members = members, hot = s2.hot and { radius = s2.hot.radius, count = s2.hot.count } or nil }
            end
        end
        c.types = SlimTypes(r.types)
        out[#out + 1] = c
    end
    return out
end

-- On disk the stops of a route are packed into one short string each: thousands of small tables with long numbers made the saved variables
-- several megabytes (slow to load at login and to write at logout). Node names become numbers into the route's own name list, numbers keep
-- 6 digits, and the yards (x, y) are worked out again from the map position (px, py) and the zone's size. Flight-master stops (rare, with
-- labels) stay tables around their string.
local PACK_V = 2
local function Num(v)
    if v == nil then return "" end
    if v == math.floor(v) and v > -1e15 and v < 1e15 then return ("%d"):format(v) end          -- (keys and counts stay exact)
    return ("%.6g"):format(v)
end
local function PackTypes(types, names, index)
    local t = {}
    for name, share in pairs(types or {}) do
        local i = index[name]
        if not i then i = #names + 1; names[i] = name; index[name] = i end
        t[#t + 1] = i .. "=" .. Num(share)
    end
    table.sort(t)
    return table.concat(t, "+")
end
local function PackStop(s, names, index)
    local m, cv = {}, {}
    for _, o in ipairs(s.members or {}) do
        m[#m + 1] = table.concat({ Num(o.px), Num(o.py), Num(o.n), Num(o.value), PackTypes(o.types, names, index) }, ",")
    end
    for _, o in ipairs(s.covers or {}) do
        cv[#cv + 1] = table.concat({ Num(o.px), Num(o.py), Num(o.n), Num(o.value), Num(o.work), Num(o.detour), PackTypes(o.types, names, index) }, ",")
    end
    local str = table.concat({
        table.concat({ Num(s.px), Num(s.py), Num(s.n), Num(s.value), Num(s.work), Num(s.k), Num(s.pk) }, ","),
        PackTypes(s.types, names, index),
        s.members and table.concat(m, "/") or "-",
        s.covers and table.concat(cv, "/") or "-",
        s.hot and (Num(s.hot.radius) .. "," .. Num(s.hot.count)) or "",
    }, ";")
    if s.flight or s.keep or s.label or s.role or s.backSeconds then
        return { s = str, flight = s.flight, keep = s.keep, label = s.label, role = s.role, backSeconds = s.backSeconds }
    end
    return str
end
local function Pack(routes)
    local out = {}
    for _, r in ipairs(Slim(routes)) do
        if r.order then
            local names, index, packed = {}, {}, {}
            for i, s in ipairs(r.order) do packed[i] = PackStop(s, names, index) end
            r.order, r.packed, r.names = nil, packed, names
        end
        out[#out + 1] = r
    end
    return out
end

local function Fields(str, sep)
    local t = {}
    for v in (str .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = v end
    return t
end
local function N(v) return v ~= "" and tonumber(v) or nil end
local function UnpackTypes(str, names)
    local t = {}
    if str == "" then return t end
    for _, kv in ipairs(Fields(str, "+")) do
        local i, share = kv:match("^(%d+)=(.*)$")
        local name = i and names[tonumber(i)]
        if name then t[name] = tonumber(share) end
    end
    return t
end
local function UnpackStop(p, names, zy)
    local extra
    if type(p) == "table" then extra, p = p, p.s end
    local sec = Fields(p, ";")
    local b = Fields(sec[1], ",")
    local function XY(o)
        if zy and o.px then o.x, o.y = o.px / 100 * zy.w, o.py / 100 * zy.h end
        return o
    end
    local s = XY({ px = N(b[1]), py = N(b[2]), n = N(b[3]), value = N(b[4]), work = N(b[5]), k = N(b[6]), pk = N(b[7]),
                   types = UnpackTypes(sec[2] or "", names) })
    if sec[3] and sec[3] ~= "-" then
        s.members = {}
        if sec[3] ~= "" then
            for _, e in ipairs(Fields(sec[3], "/")) do
                local f = Fields(e, ",")
                s.members[#s.members + 1] = XY({ px = N(f[1]), py = N(f[2]), n = N(f[3]), value = N(f[4]), types = UnpackTypes(f[5] or "", names) })
            end
        end
    end
    if sec[4] and sec[4] ~= "-" then
        s.covers = {}
        if sec[4] ~= "" then
            for _, e in ipairs(Fields(sec[4], "/")) do
                local f = Fields(e, ",")
                s.covers[#s.covers + 1] = XY({ px = N(f[1]), py = N(f[2]), n = N(f[3]), value = N(f[4]), work = N(f[5]), detour = N(f[6]),
                                               types = UnpackTypes(f[7] or "", names) })
            end
        end
    end
    if sec[5] and sec[5] ~= "" then
        local h = Fields(sec[5], ",")
        s.hot = { radius = N(h[1]), count = N(h[2]) }
    end
    if extra then
        s.flight, s.keep, s.label, s.role, s.backSeconds = extra.flight, extra.keep, extra.label, extra.role, extra.backSeconds
    end
    return s
end
-- the saved routes as the add-on uses them (a copy: what is saved stays packed). A route's stops are unpacked the first time they are asked
-- for (the list of routes only needs the totals; a route shown on the map or started needs its stops), so opening the page does not stall.
local function UnpackOrder(packed, names, zone)
    local zy = ZoneYards(zone)
    local order = {}
    for i, p in ipairs(packed) do order[i] = UnpackStop(p, names or {}, zy) end
    return order
end
local origin = setmetatable({}, { __mode = "k" })      -- an unpacked route -> the saved route it came from (Repack)
local function Unpack(saved)
    local out = {}
    for _, r in ipairs(saved) do
        local c = {}
        origin[c] = r
        for k2, v in pairs(r) do if k2 ~= "packed" and k2 ~= "names" then c[k2] = v end end
        if r.packed then
            local packed, names = r.packed, r.names
            setmetatable(c, { __index = function(t, k)
                if k ~= "order" then return nil end
                setmetatable(t, nil)
                local ok, order = pcall(UnpackOrder, packed, names, t.zone)
                order = ok and order or nil
                rawset(t, "order", order)
                return order
            end })
        end
        out[#out + 1] = c
    end
    return out
end
-- Routes priced again (Rescore) are saved again: their stops did not change, so the packed stops of the saved route they came from are
-- kept as they are. Packing them again meant unpacking every stop of every route first: 70-80 ms and 16-22 MB of garbage for one
-- profession, in one frame, the first time Today's Planner or the Gather page read the routes after a scan.
local function Repack(routes)
    local out = {}
    for _, r in ipairs(routes) do
        local src = origin[r]
        if src and src.packed then
            local c = {}
            for k2, v in pairs(r) do if k2 ~= "order" then c[k2] = v end end
            c.types = SlimTypes(r.types)
            c.packed, c.names = src.packed, src.names
            out[#out + 1] = c
        else
            out[#out + 1] = Pack({ r })[1]
        end
    end
    return out
end
Farm.PackRoutes, Farm.UnpackRoutes, Farm.RepackRoutes = Pack, Unpack, Repack       -- (for tests)

-- Saved slots: a slot made by an older model, or one with other prices that cannot be priced again (saved before slots kept their
-- geometry key), goes. Of the rest the MAX_SLOTS used last are kept (each is one profession with one set of settings).
Farm.MAX_SLOTS = 4
local function PruneStale()
    local fc = FG.db and FG.db.farmCache
    if not fc then return end
    local db = FG.db
    local want = "|" .. tostring(db.scanTime or 0) .. "|" .. tostring(db.source or "") .. (db.ahActive or "") .. "|"
    local model = "|" .. Farm.MODEL .. "|"
    local live = {}
    for k2, v in pairs(fc) do
        local key = type(v) == "table" and v.key
        local current = type(key) == "string" and key:find(want, 1, true)
        local reusable = type(v) == "table" and type(v.geo) == "string"
        if type(key) ~= "string" or v.v ~= PACK_V or not key:find(model, 1, true) or not (current or reusable) then fc[k2] = nil
        else live[#live + 1] = { k2, v.used or 0 } end
    end
    table.sort(live, function(a, b) return a[2] > b[2] end)
    for i = Farm.MAX_SLOTS + 1, #live do fc[live[i][1]] = nil end
end
Farm.PruneStale = PruneStale

-- After a new scan the saved routes are priced again instead of being searched for again (about 3 minutes for three professions): the
-- stops, the path, the lap time and the share of the respawns do not depend on prices; only what each kind of node or beast is worth
-- does. Every kind on the route takes today's value (Farm.Targets), the gold an hour scales with it, and the market's limits are
-- checked again. When prices moved so far that other stops would win (a kind that makes a real part of the route's value is worth
-- less than half or more than twice what it was) the routes are worked out again.
Farm.RESCORE_SHIFT = 2
local function Rescore(kind, routes)
    local byName = {}
    for _, t in ipairs(Farm.Targets(kind)) do byName[(t.kind or kind) .. "|" .. t.name] = t end
    for _, t in pairs(Farm.DungeonTargets(kind)) do byName[kind .. "|" .. t.name] = byName[kind .. "|" .. t.name] or t end
    local function Old(r)
        local old = 0
        for _, ty in ipairs(r.types or {}) do old = old + (ty.value or 0) * (ty.count or 0) end
        return old
    end
    for _, r in ipairs(routes) do                       -- first: may they be priced again at all (nothing is changed before)
        local old = Old(r)
        for _, ty in ipairs(r.types or {}) do
            local t = byName[(ty.kind or kind) .. "|" .. ty.name]
            local was = ty.value or 0
            local now = t and t.value or 0
            local share = old > 0 and was * (ty.count or 0) / old or 0
            if share > 0.25 and (now <= 0 or was <= 0 or now / was > Farm.RESCORE_SHIFT or was / now > Farm.RESCORE_SHIFT) then return nil end
        end
    end
    for _, r in ipairs(routes) do
        local old, new = Old(r), 0
        for _, ty in ipairs(r.types or {}) do
            local t = byName[(ty.kind or kind) .. "|" .. ty.name]
            if t then
                ty.value = t.value or 0
                local parts = {}
                for _, x in ipairs(t.parts or {}) do
                    if #parts < 3 then parts[#parts + 1] = { id = x.id, rate = x.rate, unit = x.unit } end
                end
                ty.parts = parts
            else
                ty.value = 0
            end
            new = new + ty.value * (ty.count or 0)
        end
        local f = old > 0 and new / old or 1
        r.gph = (r.rawGph or r.gph or 0) * f
        if r.value then r.value = r.value * f end
        if r.fullValue then r.fullValue = r.fullValue * f end
        r.rescored = true
        if r.lap and r.eff then Saturation(r) end
        r.rawGph, r.score = r.gph, r.gph
    end
    return routes
end
Farm.Rescore = Rescore

-- the saved routes of a slot, ready to use: nil if there are none for this key
local cleaned = false
local function Saved(slot, key, kind, geo, quick)
    if not cleaned then                                                       -- stale saves go (once a session)
        cleaned = true
        PruneStale()
    end
    local saved = FG.db.farmCache[slot]
    if not (saved and saved.routes and #saved.routes > 0) then return nil end
    if saved.key == key then
        saved.used = time()
        local ok, routes = pcall(Unpack, saved.routes)
        return ok and routes or nil
    end
    if not (kind and geo and saved.geo == geo) then return nil end
    if quick and not FG.RouteDataLoaded() then
        -- (pricing them again needs the route data: the routes as they were last priced, marked stale, nothing kept or saved)
        local ok, routes = pcall(Unpack, saved.routes)
        if not ok or not routes then return nil end
        return routes, true
    end
    -- other prices, same ground and settings: priced again, and kept under the new key
    local ok, routes = pcall(Unpack, saved.routes)
    if not ok or not routes then return nil end
    local ok2, priced = pcall(Rescore, kind, routes)
    if not ok2 or not priced then return nil end
    Farm.Calibrate(kind, priced)
    for _, r in ipairs(priced) do r.zoneName = r.dungeonName or FG:ZoneName(r.zone) end
    saved.key, saved.used = key, time()
    local ok3, packed = pcall(Repack, priced)
    if ok3 then saved.routes = packed end
    return priced
end

-- keeps the routes of a slot, and forgets the other slots of the same kind that were made with other prices or an older model (their key
-- can never match again)
local function Save(kind, slot, key, routes, geo)
    FG.db.farmCache[slot] = { key = key, geo = geo, routes = Pack(routes), v = PACK_V, used = time() }
    PruneStale()
end

-- the routes if they are already there (in the memory, or saved for these prices and settings), without working anything out
Farm.Keys = function(kind, opts) return Slot(kind, opts), Key(kind, opts), GeoKey(kind, opts) end      -- (the tests)

-- quick (Today's Planner): never loads the route data. Routes saved with other prices come as they were last priced (third value true)
-- instead of being priced again; the Gather page prices them when it opens.
function Farm.Cached(kind, opts, quick)
    local key = Key(kind, opts)
    local c = routeCache[kind]
    if c and c.key == key and c.routes then return Farm.Calibrate(kind, c.routes) end
    if c and c.key == key and not c.routes then return nil, true end                 -- being worked out right now
    FG.db.farmCache = FG.db.farmCache or {}
    local saved, stale = Saved(Slot(kind, opts), key, kind, GeoKey(kind, opts), quick)
    if saved and stale then return Farm.Calibrate(kind, saved), false, true end
    if saved then
        routeCache[kind] = { key = key, routes = saved, waiting = {} }
        return Farm.Calibrate(kind, saved)
    end
    return nil
end

-- Routes come from the memory, or from the saved ones, as long as the prices and the settings are the same; they are only worked out
-- again after a new scan (or another price source), when you ask for it (Recalculate), when a new kind comes within your skill, or when the
-- model changes.
function Farm.Routes(kind, opts, done)
    local key = Key(kind, opts)
    local slot = Slot(kind, opts)
    local c = routeCache[kind]
    if c and c.key == key then
        if c.routes then done(Farm.Calibrate(kind, c.routes), true) return end
        c.waiting[#c.waiting + 1] = done
        return
    end
    FG.db.farmCache = FG.db.farmCache or {}
    local geo = GeoKey(kind, opts)
    local saved = Saved(slot, key, kind, geo)
    if saved then
        routeCache[kind] = { key = key, routes = saved, waiting = {} }
        done(Farm.Calibrate(kind, saved), true)
        return
    end
    c = { key = key, waiting = { done } }
    routeCache[kind] = c
    -- (routes asked for with other settings or another target item take this build's place: it is then stale)
    Farm.Build(kind, opts, function(routes)
        if routeCache[kind] ~= c then return end
        c.routes = routes
        local ok, err = pcall(Save, kind, slot, key, routes, geo)
        if not ok and geterrorhandler then geterrorhandler()(err) end
        for _, cb in ipairs(c.waiting) do
            local ok, err = pcall(cb, routes, false)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end
        c.waiting = {}
    end, function() return routeCache[kind] ~= c end)
end

function Farm.Invalidate(kind)
    if kind then routeCache[kind] = nil else routeCache = {} end
    if FG.db then
        if kind then
            for k2 in pairs(FG.db.farmCache or {}) do if k2:sub(1, #kind + 1) == kind .. "|" then FG.db.farmCache[k2] = nil end end
        else
            FG.db.farmCache = nil
        end
    end
    cache = {}
end

-- A route kept without its stops gets them back: the same targets, the same zone (and, for a skinning loop, the same area).
function Farm.Materialize(r)
    if r.order then return r end
    local spec = r.spec
    if not spec then return r end
    local targets, _, mount, level = Prepare(r.kind, r.opts or {})
    if spec.dungeon then                                     -- a dungeon: its entrance
        local made = DungeonRoute(r.kind, spec.dungeon, D.dungeonBeasts and D.dungeonBeasts[spec.dungeon] or {}, r.opts or {}, mount, level)
        if made then r.order = made.order end
        return r
    end
    local byName = {}
    for _, t in ipairs(targets) do byName[t.name] = t end
    local chosen = {}
    for _, nm in ipairs(spec.names) do
        if byName[nm] then chosen[#chosen + 1] = byName[nm] end
    end
    local stops = MakeStops(spec.zone, chosen, spec.hunt and Farm.HUNT_RADIUS or nil)
    if not stops then return r end
    rowBudget = Farm.ROW_BUDGET_MAIN_MS
    local made
    if Farm.HYBRID[r.kind] then
        made = HybridRoute(r.kind, spec.zone, chosen, mount, nil)
        rowBudget = 0
        if made then r.order = made.order end
        return r
    end
    if spec.hunt then
        made = RouteFor(r.kind, spec.zone, chosen, stops, mount, nil, nil, true, { minMobs = 0 })
    elseif r.loop and r.area then
        local zy = ZoneYards(spec.zone)
        local cx, cy = r.area.px / 100 * zy.w, r.area.py / 100 * zy.h
        local members = {}
        for _, o in ipairs(stops) do
            if (o.x - cx) ^ 2 + (o.y - cy) ^ 2 <= r.area.radius ^ 2 then members[#members + 1] = o end
        end
        if #members >= 3 then
            made = AreaLoop(r.kind, spec.zone, chosen, members, mount, r.small and Farm.MIN_MOBS_FALLBACK or Farm.MIN_MOBS, nil)
        end
    else
        made = RouteFor(r.kind, spec.zone, chosen, stops, mount, nil, nil, false)
    end
    rowBudget = 0
    if made then r.order = made.order end
    return r
end

---------------------------------------------------------------------------
-- Loops for the leveling routes (Professions): the same exact spawn points, ground costs, pass-by pickups and pruning as the gold routes,
-- but what a stop is worth is the chance that gathering there raises your skill (orange 100 percent, yellow less, gray none), not gold.
-- A node of another kind next to the way that still gives skill-ups is picked up on the way. Returns the stops in loop order, or nil.
---------------------------------------------------------------------------
function Farm.HasPoints(name, zone)
    FG.NeedRouteData()
    local a = D.farmNodes and D.farmNodes[name]
    local b = D.farmMobs and D.farmMobs[name]
    local pts = (a and a[zone]) or (b and b[zone])
    return pts and #pts >= 6 or false
end

function Farm.LevelLoop(kind, zone, mainName, skill)
    FG.NeedRouteData()
    if not ZoneYards(zone) then return nil end
    local level = (UnitLevel and UnitLevel("player")) or 1
    local mount = Farm.MountSpeed(level)
    Farm.RUN = FG.RunSpeed and FG:RunSpeed() or 7
    local main, rest = nil, {}
    for _, t in ipairs(Farm.Targets(kind)) do
        if t.points[zone] and not t.elite then                                   -- (no elites in the leveling loops)
            local chance = FG.GatherChance({ req = t.req }, skill)
            local c = {}
            for k2, v in pairs(t) do c[k2] = v end
            c.value = math.max(chance, t.name == mainName and 0.2 or 0)
            if t.mob then c.work = Farm.KillSeconds(t.level, level, t.hp) + Farm.SKIN_TIME + Farm.PULL_TIME
            else c.work = Farm.HANDLE[kind] or t.handle end                       -- one tap: a node gives a single skill point
            c.respawn = Farm.RESPAWN[kind]
            if t.name == mainName then main = c elseif c.value > 0 then rest[#rest + 1] = c end
        end
    end
    if not main then return nil end
    table.sort(rest, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
    local stops = MakeStops(zone, { main })
    if not stops or #stops < 3 then return nil end
    local restStops = #rest > 0 and MakeStops(zone, rest) or nil
    rowBudget = Farm.ROW_BUDGET_MAIN_MS
    local order = Tour(stops)
    order = Prune(order, mount, main.respawn, { loop = true })
    order = Absorb(order, restStops, mount, main.respawn)
    rowBudget = 0
    return order
end
