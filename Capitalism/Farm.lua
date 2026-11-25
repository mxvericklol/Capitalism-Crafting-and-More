-- Capitalism!: farming routes and gold per hour (Mining, Herbalism, Skinning).
-- For every zone it builds loops over the exact spawn points of the nodes (or beasts) worth gathering (Data_Farm.lua), and estimates how
-- much gold an hour each loop makes:
--   value of a stop  = what the things it gives sell for (your Auction House prices, after the cut; the vendor price when a price is not
--                      a market price)
--   time of a lap    = the walk (or ride) round the loop plus the time spent at each stop (cast and loot, or kill and skin)
--   respawn          = a lap shorter than the respawn time finds only part of its nodes back, so the stops give less: the estimate
--                      keeps the lap time and the value together (a bigger loop is worth it when a small one comes back empty)
-- The estimates are starting values. The route runner (FarmRun.lua) measures the real thing (time per stop, kill time, respawn) and
-- they replace the guesses.
local ADDON, FG = ...
local D = FG.Data

local Farm = {}
FG.Farm = Farm

---------------------------------------------------------------------------
-- Assumptions (seconds, yards per second)
---------------------------------------------------------------------------
Farm.RESPAWN = { mining = 600, herbalism = 300, skinning = 180 }       -- how long a node or a beast takes to come back
Farm.RESPAWN_RARE = 900                                                 -- a beast with only a few spawns in the zone
Farm.HANDLE = { mining = 5.5, herbalism = 4.5 }
-- A vein takes several taps to empty (2 to 4, a player guide for Forever; 3 on average): every tap is a cast and loots its own batch, so a
-- vein is worth the batch times the taps and takes the cast times the taps. The chances in the data are per tap (per time looted).
Farm.TAPS = { mining = 3 }
Farm.TAP_TIME = 3.5                         -- cast and loot at one node
Farm.SKIN_TIME = 5                                                      -- skin and loot one beast
Farm.PULL_TIME = 2                                                      -- walking to a beast and starting the fight
-- Nobody farms with perfect efficiency: a mob that joins in, a player of the other faction, a pause to check the bags, a missed node, a wrong
-- turn. Every walk and every gather takes this many times as long as the clean numbers say (the value of a lap is not changed).
Farm.DOWNTIME = 2
Farm.DETOUR = 1.1                                                       -- paths are not straight lines (the ground cost of the map is in the distances too)
Farm.RUN = 7
Farm.STOP_RADIUS = 25
-- A zone with one way through it (Mount Hyjal) is a sweep, not a loop: it starts at a flight master at the bottom, works up through the zone and
-- ends at the flight master at the top, and the way back is the flight. start / finish are flight masters of the zone (percent of its map).
Farm.SWEEP = {
    [616] = { start = { name = "Bluebell", px = 55.0, py = 82.8 }, finish = { name = "Fayran Elthas", px = 68.6, py = 44.0 } },
}
Farm.REACH_MAX_OPEN = 260                                                -- the same for a zone with more ground to walk on: only spots deep inside a mountain or behind a cliff go
Farm.REACH_MAX = 130                                                     -- how hard a spot may be to reach from the walkable ground (cost units: about 6 cells of slope)
Farm.FLIGHT_SPEED, Farm.FLIGHT_LOAD = 32, 12                             -- yards a second on a taxi, and the seconds to board and land
-- Routes cover a zone: every spot of every kind you can gather is a stop, and only the ones far from the way that earn little for the trip
-- are left out. A route is one long way through the zone, not a short loop over its richest corner.
Farm.WHOLE_ZONE = true
Farm.KEEP_RATIO = 0.3                                                    -- a stop is dropped only if it earns less than this part of what the route earns a second, trip included
Farm.MAX_STOPS = 240                                                     -- the most stops a zone's route plans over (the richest ones when there are more)
Farm.MAX_LAP_YARDS = 7000                                               -- a loop longer than this loses pay in the choice of route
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

-- the speed of a mount by player level (Classic): none, then 60 percent at 40, 100 percent at 60
function Farm.MountSpeed(playerLevel)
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
-- copper one unit sells for: the Auction House price after the cut, or the vendor price when the price is not a market price
local function SellValue(id)
    local p = FG:GetPrice(id)
    if not p then return 0 end
    if FG:PriceTrust(id, nil) then return (FG:VendorSellPrice(id, nil) or 0) end
    return p * (1 - FG.AH_CUT)
end
Farm.SellValue = SellValue

---------------------------------------------------------------------------
-- Targets: the kinds of node or beast of a profession, with the skill they need, what one gives, and where they are
---------------------------------------------------------------------------
local cache = {}

-- The routes depend on the prices (a new scan or another price source), your measured kill speed, your finished runs (they correct the
-- estimates) and the model itself (Farm.MODEL: raised whenever the way routes are worked out changes). Not on your bags: opening the window
-- does not make the routes come out again.
Farm.MODEL = 27
local function Stamp()
    local fs = FG.db.farm or {}
    local db = FG.db
    return tostring(db.scanTime or 0) .. "|" .. tostring(db.source or "") .. "|" .. (fs.dpsMul or 1) .. "|" .. Farm.MODEL .. "|" .. #(db.farmRuns or {})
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

local function MobTargets(kind)
    local list = {}
    local function Add(name, minL, maxL, value, parts, sample, chance)
        local pts = D.farmMobs and D.farmMobs[name]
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
        list[#list + 1] = { kind = kind, name = name, req = FG.SkinSkillFor(lvl), level = lvl, levels = minL == maxL and tostring(minL) or (minL .. "-" .. maxL),
                            value = value, chance = chance or 0, parts = parts, respawn = Farm.RESPAWN.skinning, points = pts, mob = true, sample = sample,
                            hp = info and info[2] > 0 and info[2] or nil,
                            icon = parts[1] and parts[1].id }
    end
    for _, m in ipairs(D.mobs or {}) do
        local name, minL, maxL, zones, class, sample = m[1], m[2], m[3], m[4], m[5], m[6]
        local dungeon = false
        for _, z in ipairs(zones) do if D.instances and D.instances[z] then dungeon = true end end
        if class == 0 and not dungeon and sample >= 30 and not (list[name]) then
            local parts, chance, value = {}, 0, 0
            local loot = D.mobLoot and D.mobLoot[name]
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
                value = ev.ev
                for _, d in ipairs(ev.drops) do
                    parts[#parts + 1] = { id = d.id, rate = d.rate * (d.stack or 1), unit = d.price * (1 - FG.AH_CUT) }
                    if d.rate < 0.5 then chance = chance + d.value end
                end
            end
            if #parts > 0 then Add(name, minL, maxL, value, parts, sample, chance) end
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
    return list
end

function Farm.Targets(kind)
    local stamp = Stamp()
    local c = cache[kind]
    if c and c.stamp == stamp then return c.list end
    local list = (kind == "skinning") and MobTargets(kind) or GatherTargets(kind)
    cache[kind] = { stamp = stamp, list = list }
    return list
end

---------------------------------------------------------------------------
-- Shared spawn points. In the data many kinds of ore sit on exactly the same spots (99 percent of the Gold, Silver, Truesilver and Dark Iron
-- spots are also the spot of another vein; Mithril 84, Thorium 82, Tin 77, Iron 69). A spot like that is one place where one of several
-- veins is up at a time, so a vein of one kind is only there part of the time: 1 / (the kinds that share the spot). It counts all the
-- kinds of the spot, also those you cannot mine: they take their turns too. Herbs share far less (Earthroot 19 percent, most under 10).
---------------------------------------------------------------------------
local POOL_R = 0.35                    -- percent of the zone map
local poolCache = {}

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
Farm.BLOCK_M = 2.5                         -- a straight line whose average ground cost is above this crosses hard ground
Farm.ROW_BUDGET_MS = 1800                  -- the time a zone may spend on them in a session (after it, the straight line's cost is used)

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
    local t0 = debugprofilestop and debugprofilestop() or 0
    row = FG.Terrain.RatiosFrom(f, s.px / 100, s.py / 100, Universe(f))
    f.exact[s.pk] = row
    f.rowMs = (f.rowMs or 0) + ((debugprofilestop and debugprofilestop() or 0) - t0)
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
        if m > Farm.BLOCK_M and f.prior and a.pk and b.pk and (f.rowMs or 0) < Farm.ROW_BUDGET_MS then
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
    a.backSeconds = yards / Farm.FLIGHT_SPEED + Farm.FLIGHT_LOAD
    b.backSeconds = a.backSeconds
    return a, b
end

-- stops: the spawn points of the chosen targets in one zone, points closer than STOP_RADIUS are one stop
local function MakeStops(zone, targets)
    local zy = ZoneYards(zone)
    if not zy then return nil end
    local field = FG.Terrain and FG.Terrain.Field(zone) or nil
    local stops = {}
    local cell = Farm.STOP_RADIUS
    local grid = {}
    for _, t in ipairs(targets) do
        local pts = t.points[zone]
        if pts then
            local pool = (not t.mob) and Farm.Pool(t.kind, zone)[t.name] or nil
            for pi, p in ipairs(pts) do
                local px, py = Unpack(p)
                local share = pool and (1 / (pool[pi] or 1)) or 1
                if t.active and t.active < share then share = t.active end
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
    if field and field.prior and FG.Terrain.Reach then
        -- only spots a player can get to: on the road or open ground, or a short climb from it (not deep inside a mountain, not behind a cliff)
        local reach = FG.Terrain.Reach(field)
        local kept = {}
        for _, s in ipairs(stops) do
            local r = reach[FG.Terrain.CoarseCell(s.px / 100, s.py / 100)]
            if r and r <= (Farm.SWEEP[zone] and Farm.REACH_MAX or Farm.REACH_MAX_OPEN) then kept[#kept + 1] = s end
        end
        stops = kept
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
    local start = debugprofilestop and debugprofilestop() or 0
    local budget = sweep and 120 or (n > 60 and 80 or 25)
    local improved = true
    local passes = 0
    while improved and passes < (sweep and 40 or 12) do
        improved = false
        passes = passes + 1
        for i = 1, n - 2 do
            if debugprofilestop and debugprofilestop() - start > budget then improved = false break end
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
        if debugprofilestop and debugprofilestop() - start > budget then break end
    end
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

-- the numbers of a lap over `order`
local function Evaluate(order, mountSpeed, respawn)
    local n = #order
    local travel, yards, value, work = 0, 0, 0, 0
    for i = 1, n do
        local d = Dist(order[i], order[i % n + 1])
        yards = yards + d
        travel = travel + Hop(order[i], order[i % n + 1], mountSpeed)
        value = value + order[i].value
        work = work + order[i].work
    end
    -- respawn: a lap shorter than the respawn time finds only part of the stops back
    local eff = 1
    for _ = 1, 4 do
        local t = travel + eff * work
        eff = math.min(1, t / respawn)
    end
    local lap = travel + eff * work
    return { lap = lap, travel = travel, work = work, yards = yards, value = value * eff, fullValue = value, eff = eff,
             gph = lap > 0 and value * eff * 3600 / lap or 0 }
end

-- k-means of stops (weighted by value) for the regions of a zone
local function Regions(stops, k)
    if #stops < k * 5 then return nil end
    local cent = {}
    local sorted = {}
    for i, s in ipairs(stops) do sorted[i] = s end
    table.sort(sorted, function(a, b) return a.value > b.value end)
    cent[1] = { x = sorted[1].x, y = sorted[1].y }
    while #cent < k do
        local best, bd
        for _, s in ipairs(sorted) do
            local d = math.huge
            for _, c in ipairs(cent) do d = math.min(d, (s.x - c.x) ^ 2 + (s.y - c.y) ^ 2) end
            if not bd or d > bd then best, bd = s, d end
        end
        cent[#cent + 1] = { x = best.x, y = best.y }
    end
    local groups
    for _ = 1, 12 do
        groups = {}
        for i = 1, k do groups[i] = {} end
        for _, s in ipairs(stops) do
            local bi, bd
            for i, c in ipairs(cent) do
                local d = (s.x - c.x) ^ 2 + (s.y - c.y) ^ 2
                if not bd or d < bd then bi, bd = i, d end
            end
            table.insert(groups[bi], s)
        end
        for i, g in ipairs(groups) do
            if #g > 0 then
                local sx, sy = 0, 0
                for _, s in ipairs(g) do sx = sx + s.x; sy = sy + s.y end
                cent[i] = { x = sx / #g, y = sy / #g }
            end
        end
    end
    local out = {}
    for _, g in ipairs(groups) do if #g >= 5 then out[#out + 1] = g end end
    return out
end

---------------------------------------------------------------------------
-- Routes
---------------------------------------------------------------------------
-- opts: skill (nil = every node), level, mount ("auto" | "on" | "off"), kind
local function Prepare(kind, opts)
    local level = opts.level or (UnitLevel and UnitLevel("player")) or 60
    local mount
    if opts.mount ~= "off" then mount = Farm.MountSpeed(opts.mount == "on" and math.max(level, 60) or level) end
    local targets = {}
    local usable = FG.GatherUsableZones
    for _, t in ipairs(Farm.Targets(kind)) do
        if t.value > 0 and (not opts.skill or t.req <= opts.skill) and (not opts.fit or not t.mob or t.level <= level + 3) then
            local copy = {}
            for k2, v in pairs(t) do copy[k2] = v end
            if t.mob then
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

-- Tighten a loop: a stop that costs more time than it earns (a spot far off the way, or one where a node is rarely up) is dropped while
-- that makes the loop pay more per hour. The loop stays closed and in order, so nothing has to be walked again.
local function Prune(order, mount, respawn)
    local n = #order
    if n <= 6 then return order end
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
        for _ = 1, 4 do eff = math.min(1, (tr + eff * wk) / respawn) end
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
    local count = n
    while count > 6 do
        local worst, wr
        for i = 1, n do
            if alive[i] and (not wr or ratio[i] < wr) then worst, wr = i, ratio[i] end
        end
        local p, q = prev[worst], nxt[worst]
        local newTravel = travel - Leg2(p, worst) - Leg2(worst, q) + Leg2(p, q)
        local g = Rate(newTravel, work - order[worst].work, value - order[worst].value)
        if Farm.WHOLE_ZONE then
            -- keep the zone: a stop goes only when it earns far less than the route does (a spot far off the way, a lone rare node)
            if wr >= Farm.KEEP_RATIO * best / 3600 then break end
        elseif g <= best * 1.001 then break end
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
                          flight = s2.flight, keep = s2.keep, label = s2.label, role = s2.role, backSeconds = s2.backSeconds }
    end
    if not rest or #rest == 0 or #out < 2 then return out end
    local ev = Evaluate(out, mount, respawn)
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

local function RouteFor(kind, zone, chosen, stopsList, mount, restStops, rest)
    local sweep = Farm.SWEEP[zone]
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
    for _, t in ipairs(chosen) do                 -- the respawn of the mix: weighted by what each kind is worth in the loop
        local w = t.value * #(t.points[zone] or {})
        wsum, rsum = wsum + w, rsum + w * t.respawn
    end
    if wsum > 0 then respawn = rsum / wsum end
    -- a beast with few spawns in the zone is a rare: it takes longer to come back
    if kind == "skinning" then
        local few = true
        for _, t in ipairs(chosen) do
            local pts = t.points[zone]
            if pts and #pts > 3 then few = false end
        end
        if few then respawn = Farm.RESPAWN_RARE end
    end
    order = Prune(order, mount, respawn)
    order = Absorb(order, restStops, mount, respawn)
    local ev = Evaluate(order, mount, respawn)
    ev.kind, ev.zone, ev.order, ev.respawn = kind, zone, order, respawn
    ev.sweep = sweep ~= nil or nil
    ev.stops = #order - (sweep and 2 or 0)
    local nodes, types, byName = 0, {}, {}
    for _, s in ipairs(order) do
        for name, c in pairs(s.types) do
            nodes = nodes + c
            byName[name] = (byName[name] or 0) + c
        end
    end
    ev.nodes = math.floor(nodes + 0.5)
    for name, c in pairs(byName) do
        c = math.floor(c + 0.5)
        for _, list in ipairs({ chosen, rest or {} }) do
            for _, t in ipairs(list) do
                if t.name == name and c > 0 then types[#types + 1] = { name = name, count = c, value = t.value, chance = t.chance, req = t.req, icon = t.icon, parts = t.parts, level = t.levels } end
            end
        end
    end
    table.sort(types, function(a, b) return a.value * a.count > b.value * b.count end)
    ev.types = types
    ev.mount = mount
    return ev
end

-- Selling pressure: the gold per hour assumes every item sells at today's price. A loop that brings in far more of an item than the
-- market takes in a day would push the price down. The market takes about a third of what sells in a day (the sales history of the Full
-- Scans; without it, about half of what is listed) in a two hour session; above that the price of those items falls in proportion.
Farm.SESSION_HOURS = 2
local function Saturation(route)
    if route.lap <= 0 then return end
    local scale = route.eff * 3600 / route.lap
    local items = {}
    for _, t in ipairs(route.types) do
        for _, p in ipairs(t.parts or {}) do
            local e = items[p.id]
            if not e then e = { id = p.id, units = 0, unit = p.unit }; items[p.id] = e end
            e.units = e.units + t.count * p.rate * scale
        end
    end
    local before, after = 0, 0
    for id, e in pairs(items) do
        local f = 1
        if FG:GetPrice(id) then                                     -- vendor items (gray) have no market to flood
            local perDay = FG:SoldPerDay(id)
            local cap
            if perDay then cap = math.max(perDay * 0.35, 3)
            else
                local listed = FG:ListedQuantity(id)
                if listed then cap = math.max(listed * 0.5, 5) end
            end
            local sold = e.units * Farm.SESSION_HOURS
            if cap and sold > cap then f = math.max(0.25, cap / sold) end
        end
        e.factor = f
        before = before + e.units * e.unit
        after = after + e.units * e.unit * f
    end
    route.sat = before > 0 and after / before or 1
    route.satItems = items
    route.gph = route.gph * route.sat
end

-- all the routes of a profession, best gold per hour first. It works through the zones a few at a time (so the game does not
-- stall) and calls done(routes) at the end.
function Farm.Build(kind, opts, done)
    opts = opts or {}
    local targets, zones, mount, level = Prepare(kind, opts)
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
    -- the work yields after every candidate loop once its time slice (8 ms) is used, so the game keeps drawing
    local function Yield()
        if debugprofilestop and debugprofilestop() - sliceStart > 8 then coroutine.yield() end
    end
    local function Work()
        for zi, z in ipairs(zoneList) do
            Farm.progress.done = zi - 1
            local ts = zones[z]
            if FG.Terrain then FG.Terrain.Field(z).pairs = {} end                      -- the line costs of the zone before: not needed any more
            table.sort(ts, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
            local best
            if Farm.SWEEP[z] then
                local ends = { SweepEnds(z, ZoneYards(z)) }
                local everything = MakeStops(z, ts) or {}
                for _, e in ipairs(ends) do everything[#everything + 1] = e end
                Exact(z, everything, Yield)
            end
            -- the best few kinds of target together (the most valuable first), the whole zone or just its best part
            for cut = (Farm.WHOLE_ZONE and #ts or 1), (Farm.WHOLE_ZONE and #ts or math.min(#ts, 3)) do
                local chosen = {}
                for c = 1, cut do chosen[c] = ts[c] end
                local stops = MakeStops(z, chosen)
                Yield()
                local rest = {}
                for c = cut + 1, #ts do rest[#rest + 1] = ts[c] end
                local restStops = #rest > 0 and MakeStops(z, rest) or nil
                Yield()
                if stops and #stops >= 3 then
                    local variants = { { stops = stops, k = 1, g = 1 } }
                    if #stops >= 24 and not Farm.SWEEP[z] and not Farm.WHOLE_ZONE then            -- a small zone is one loop (a sweep is one whole way through): no regions to choose from
                        for k = 2, 4 do
                            local rg = Regions(stops, k)
                            if rg then for gi, g in ipairs(rg) do variants[#variants + 1] = { stops = g, k = k, g = gi } end end
                        end
                    end
                    Yield()
                    local names = {}
                    for c = 1, cut do names[c] = chosen[c].name end
                    for vi, v in ipairs(variants) do
                        local r = RouteFor(kind, z, chosen, v.stops, mount, restStops, rest)
                        r.part = vi > 1
                        r.spec = { zone = z, names = names, k = v.k, g = v.g }          -- how to make the same loop again (Farm.Materialize)
                        r.opts = { skill = opts.skill, fit = opts.fit, mount = opts.mount, level = opts.level }
                        -- a loop over Farm.MAX_LAP_YARDS is a long walk to plan: it competes with its pay cut by how much too long it is
                        r.score = r.gph / math.max(1, r.yards / Farm.MAX_LAP_YARDS) ^ 1.5
                        if r.nodes >= 5 and (not best or r.score > best.score) then best = r end
                        Yield()
                    end
                end
            end
            if best then routes[#routes + 1] = best end
        end
        Farm.progress.done = #zoneList
    end
    local co = coroutine.create(Work)
    -- the ground distances are worked out as the routes are made: they give the game its turn too (only inside this work, never in another call)
    Farm.Yielder = function() if coroutine.running() == co then Yield() end end
    local function Finish()
        -- what your own runs of this profession made against the estimate corrects every route of it
        local cal, calRuns = 1, 0
        if FG.FarmRun and FG.FarmRun.Calibration then cal, calRuns = FG.FarmRun.Calibration(kind) end
        for _, r in ipairs(routes) do
            Saturation(r)
            r.rawGph = r.gph
            if calRuns > 0 then r.gph, r.cal, r.calRuns = r.gph * cal, cal, calRuns end
        end
        table.sort(routes, function(a, b) return a.gph > b.gph end)
        for rank, r in ipairs(routes) do
            r.rank = rank
            r.zoneName = FG:ZoneName(r.zone)
        end
        Farm.progress = nil
        Farm.Yielder = nil
        if done then done(routes) end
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
            C_Timer.After(0.03, Pump)
        end
    end
    Pump()
end

-- routes of a profession kept for as long as the prices and the settings stay the same
local routeCache = {}

-- the routes as they are saved between sessions: everything but the stops (a route that is started makes its own again)
local function Slim(routes)
    local out = {}
    for _, r in ipairs(routes) do
        local c = {}
        for k2, v in pairs(r) do
            if k2 ~= "order" and k2 ~= "satItems" then c[k2] = v end
        end
        if r.sweep and r.order then
            -- a sweep keeps its stops (making them again takes a search of the whole zone); only what the route needs, not the ground
            c.order = {}
            for i, s2 in ipairs(r.order) do
                local types = {}
                for k2, v in pairs(s2.types) do types[k2] = v end
                c.order[i] = { x = s2.x, y = s2.y, px = s2.px, py = s2.py, n = s2.n, value = s2.value, work = s2.work, types = types, k = s2.k, pk = s2.pk,
                               flight = s2.flight, keep = s2.keep, label = s2.label, role = s2.role, backSeconds = s2.backSeconds }
            end
        end
        c.types = {}
        for i, t in ipairs(r.types) do
            local tc = {}
            for k2, v in pairs(t) do if k2 ~= "parts" then tc[k2] = v end end
            tc.parts = {}
            for _, p in ipairs(t.parts or {}) do
                if #tc.parts < 3 then tc.parts[#tc.parts + 1] = { id = p.id, rate = p.rate, unit = p.unit } end
            end
            c.types[i] = tc
        end
        out[#out + 1] = c
    end
    return out
end

-- the routes if they are already there (in the memory, or saved for these prices and settings), without working anything out
function Farm.Cached(kind, opts)
    local key = kind .. "|" .. tostring(opts.skill) .. "|" .. tostring(opts.fit) .. "|" .. tostring(opts.mount) .. "|" .. (opts.level or 0) .. "|" .. Stamp()
    local c = routeCache[kind]
    if c and c.key == key and c.routes then return c.routes end
    if c and c.key == key and not c.routes then return nil, true end                 -- being worked out right now
    FG.db.farmCache = FG.db.farmCache or {}
    local saved = FG.db.farmCache[kind .. "|" .. tostring(opts.skill) .. "|" .. tostring(opts.fit) .. "|" .. tostring(opts.mount)]
    if saved and saved.key == key and saved.routes and #saved.routes > 0 then
        routeCache[kind] = { key = key, routes = saved.routes, waiting = {} }
        return saved.routes
    end
    return nil
end

-- Routes come from the memory, or from the saved ones, as long as the prices and the settings are the same; they are only worked out
-- again after a new scan (or another price source), when you ask for it (Recalculate), or when the model changes.
function Farm.Routes(kind, opts, done)
    local key = kind .. "|" .. tostring(opts.skill) .. "|" .. tostring(opts.fit) .. "|" .. tostring(opts.mount) .. "|" .. (opts.level or 0) .. "|" .. Stamp()
    local c = routeCache[kind]
    if c and c.key == key then
        if c.routes then done(c.routes, true) return end
        c.waiting[#c.waiting + 1] = done
        return
    end
    FG.db.farmCache = FG.db.farmCache or {}
    local saved = FG.db.farmCache[kind .. "|" .. tostring(opts.skill) .. "|" .. tostring(opts.fit) .. "|" .. tostring(opts.mount)]
    if saved and saved.key == key and saved.routes and #saved.routes > 0 then
        routeCache[kind] = { key = key, routes = saved.routes, waiting = {} }
        done(saved.routes, true)
        return
    end
    c = { key = key, waiting = { done } }
    routeCache[kind] = c
    Farm.Build(kind, opts, function(routes)
        if routeCache[kind] ~= c then return end
        c.routes = routes
        FG.db.farmCache[kind .. "|" .. tostring(opts.skill) .. "|" .. tostring(opts.fit) .. "|" .. tostring(opts.mount)] = { key = key, routes = Slim(routes) }
        for _, cb in ipairs(c.waiting) do pcall(cb, routes, false) end
        c.waiting = {}
    end)
end

function Farm.Invalidate(kind)
    if kind then routeCache[kind] = nil else routeCache = {} end
    if FG.db then
        if kind then
            for k2 in pairs(FG.db.farmCache or {}) do if k2:find("^" .. kind .. "|") then FG.db.farmCache[k2] = nil end end
        else
            FG.db.farmCache = nil
        end
    end
    cache = {}
end

-- A route kept without its stops gets them back: the same targets, the same zone, the same part of it.
function Farm.Materialize(r)
    if r.order then return r end
    local spec = r.spec
    if not spec then return r end
    local targets, _, mount = Prepare(r.kind, r.opts or {})
    local byName = {}
    for _, t in ipairs(targets) do byName[t.name] = t end
    local chosen, inChosen = {}, {}
    for _, nm in ipairs(spec.names) do
        if byName[nm] then chosen[#chosen + 1] = byName[nm]; inChosen[nm] = true end
    end
    local rest = {}                                    -- the other kinds of the zone: the same list, in the same order, as when the route was made
    for _, t in ipairs(targets) do
        if t.points[spec.zone] and not inChosen[t.name] then rest[#rest + 1] = t end
    end
    table.sort(rest, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
    local restStops = #rest > 0 and MakeStops(spec.zone, rest) or nil
    local stops = MakeStops(spec.zone, chosen)
    if not stops then return r end
    local group = stops
    if spec.k > 1 then
        local rg = Regions(stops, spec.k)
        group = rg and rg[spec.g] or stops
    end
    local made = RouteFor(r.kind, spec.zone, chosen, group, mount, restStops, rest)
    r.order = made.order
    return r
end

---------------------------------------------------------------------------
-- Loops for the leveling routes (Professions): the same exact spawn points, ground costs, pass-by pickups and pruning as the gold routes,
-- but what a stop is worth is the chance that gathering there raises your skill (orange 100 percent, yellow less, gray none), not gold.
-- A node of another kind next to the way that still gives skill-ups is picked up on the way. Returns the stops in loop order, or nil.
---------------------------------------------------------------------------
function Farm.HasPoints(name, zone)
    local a = D.farmNodes and D.farmNodes[name]
    local b = D.farmMobs and D.farmMobs[name]
    local pts = (a and a[zone]) or (b and b[zone])
    return pts and #pts >= 6 or false
end

function Farm.LevelLoop(kind, zone, mainName, skill)
    if not ZoneYards(zone) then return nil end
    local level = (UnitLevel and UnitLevel("player")) or 1
    local mount = Farm.MountSpeed(level)
    local main, rest = nil, {}
    for _, t in ipairs(Farm.Targets(kind)) do
        if t.points[zone] then
            local chance = FG.GatherChance({ req = t.req }, skill)
            local c = {}
            for k2, v in pairs(t) do c[k2] = v end
            c.value = math.max(chance, t.name == mainName and 0.2 or 0)
            if t.mob then c.work = Farm.KillSeconds(t.level, level, t.hp) + Farm.SKIN_TIME + Farm.PULL_TIME
            else c.work = t.handle end                                              -- one tap: a node gives a single skill point
            c.respawn = Farm.RESPAWN[kind]
            if t.name == mainName then main = c elseif c.value > 0 then rest[#rest + 1] = c end
        end
    end
    if not main then return nil end
    table.sort(rest, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
    local stops = MakeStops(zone, { main })
    if not stops or #stops < 3 then return nil end
    local restStops = #rest > 0 and MakeStops(zone, rest) or nil
    local order = Tour(stops)
    order = Prune(order, mount, main.respawn)
    order = Absorb(order, restStops, mount, main.respawn)
    return order
end
