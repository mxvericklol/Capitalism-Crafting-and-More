-- Capitalism!: terrain data. Where it is possible to walk, learned from the players of the addon.
--
-- The game gives an add-on no map of the ground: no heights, no cliffs, no walls. The only honest source is where a player really walked.
-- So while the add-on is loaded (not only during a route) it notes the ground the player walks, rides or swims on, in a grid of 250 x 250
-- cells on each zone map (a cell is 0.4 percent of the map, about 15 to 30 yards). What is kept per cell:
--   walked (1)   the player walked or rode through it
--   swim   (2)   the player swam through it (slow, avoided when there is another way)
--   near   (4)   ground round the player while walking (T.SpreadYards, 25 yards by default): open ground is wide, so the ground beside a walk is
--                walkable too. It spreads out from where the player is and stops at a wall (a cliff of the zone map, another zone's ground),
--                so it never reaches over a ridge. Ground really walked counts a little more than ground beside a walk.
-- Each step between two samples is drawn cell by cell, so a path is an unbroken line of cells. A path is only drawn between samples that
-- are close in time and in space: a flight, a portal, a loading screen, death, a fall or a mount in the air breaks the line, so the data
-- never claims a way over a cliff. Nothing is kept inside instances, on a taxi, while dead, or while flying.
--
-- The data is a few thousand numbers per zone: it is saved in the saved variables, can be exported as a text code (/cap terrain), and
-- codes from other players can be imported and merged. Data_Terrain.lua (when it exists) carries the merged data shipped with the add-on.
-- Routes use it as costs: known ground is cheap, the ground next to it is nearly as good, unknown ground is expensive (not forbidden,
-- since the data is never complete).
local ADDON, FG = ...
local D = FG.Data

local T = {}
FG.Terrain = T

T.GRID = 250
local GRID = T.GRID
local F_WALK, F_SWIM, F_NEAR = 1, 2, 4
T.F_WALK, T.F_SWIM, T.F_NEAR = F_WALK, F_SWIM, F_NEAR
T.SPREAD_YARDS = 25                -- the default reach of the ground beside a walk (FG.db.terrainSpread overrides it; 0 turns it off)

local MAX_STEP_YARDS = 45          -- a step longer than this between two samples is not a walk (a teleport, a flight, a loading screen)
local MIN_STEP_YARDS = 5           -- samples are taken after this much movement
local TICK = 0.4

local zones = {}                   -- map id -> { cells = { [index] = flags }, shipped = { ... }, n = number of own cells, dirty }

---------------------------------------------------------------------------
-- Text format: runs of cells, in base 36
---------------------------------------------------------------------------
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
    if n == 0 then return "0" end
    local s = ""
    while n > 0 do
        local d = n % 36
        s = DIGITS:sub(d + 1, d + 1) .. s
        n = (n - d) / 36
    end
    return s
end

local function FromB36(s)
    local n = 0
    for i = 1, #s do
        local d = DIGITS:find(s:sub(i, i), 1, true)
        if not d then return nil end
        n = n * 36 + (d - 1)
    end
    return n
end

-- cells -> "delta.length:flags,delta.length:flags,..." (delta from the end of the run before)
local function Encode(cells)
    local idx = {}
    for i in pairs(cells) do idx[#idx + 1] = i end
    table.sort(idx)
    local out, pos = {}, 0
    local i = 1
    while i <= #idx do
        local start, flag = idx[i], cells[idx[i]]
        local len = 1
        while idx[i + len] and idx[i + len] == start + len and cells[idx[i + len]] == flag do len = len + 1 end
        out[#out + 1] = B36(start - pos) .. "." .. B36(len) .. ":" .. flag
        pos = start + len
        i = i + len
    end
    return table.concat(out, ",")
end

local function Decode(text, into)
    into = into or {}
    local pos, n = 0, 0
    for tok in (text or ""):gmatch("[^,]+") do
        local d, l, f = tok:match("^(%w+)%.(%w+):(%d)$")
        d, l, f = d and FromB36(d), l and FromB36(l), tonumber(f)
        if not (d and l and f) then return into, false end
        local start = pos + d
        if start + l > GRID * GRID or l > GRID * GRID then return into, false end
        for k = start, start + l - 1 do into[k] = (into[k] and bit.bor(into[k], f)) or f end
        pos = start + l
        n = n + l
    end
    return into, true
end
T.Encode, T.Decode = Encode, Decode

---------------------------------------------------------------------------
-- Zone data: the shipped data and the own data, kept apart (only the own data is exported)
---------------------------------------------------------------------------
local function DB()
    FG.db.terrain = FG.db.terrain or { v = 1, zones = {} }
    return FG.db.terrain
end

local function Zone(map)
    local z = zones[map]
    if z then return z end
    z = { cells = {}, shipped = {}, n = 0, map = map }
    local own = DB().zones[map]
    if own then
        Decode(own, z.cells)
        for _ in pairs(z.cells) do z.n = z.n + 1 end
    end
    local ship = D.terrain and D.terrain[map]
    if ship then Decode(ship, z.shipped) end
    zones[map] = z
    return z
end

local function Flags(z, idx) return (z.cells[idx] or 0), (z.shipped[idx] or 0) end

function T.CellIndex(x, y)                 -- x, y 0 to 1 on the zone map
    local cx, cy = math.floor(x * GRID), math.floor(y * GRID)
    if cx < 0 or cy < 0 or cx >= GRID or cy >= GRID then return nil end
    return cy * GRID + cx, cx, cy
end

-- the flags of the cell of a point (own and shipped data together), 0 when nothing is known
function T.Cell(map, x, y)
    local idx = T.CellIndex(x, y)
    if not idx then return 0 end
    local z = Zone(map)
    local a, b = Flags(z, idx)
    return bit.bor(a, b)
end

-- is there known ground within `radius` cells of the point?
function T.Near(map, x, y, radius)
    local idx, cx, cy = T.CellIndex(x, y)
    if not idx then return false end
    local z = Zone(map)
    radius = radius or 1
    for dy = -radius, radius do
        for dx = -radius, radius do
            local nx, ny = cx + dx, cy + dy
            if nx >= 0 and ny >= 0 and nx < GRID and ny < GRID then
                local i = ny * GRID + nx
                if z.cells[i] or z.shipped[i] then return true end
            end
        end
    end
    return false
end

function T.ZoneCells(map)
    local z = Zone(map)
    return z.cells, z.shipped, z.n
end

function T.OwnCount()
    local total, nz = 0, 0
    for map, z in pairs(DB().zones) do
        local zz = zones[map]
        if zz then total = total + zz.n else total = total + 1 end
        nz = nz + 1
    end
    for map, zz in pairs(zones) do
        if not DB().zones[map] and zz.n > 0 then nz = nz + 1; total = total + zz.n end
    end
    return total, nz
end

function T.Save()
    local db = DB()
    for map, z in pairs(zones) do
        if z.dirty then
            db.zones[map] = Encode(z.cells)
            z.dirty = false
        end
    end
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
local rec = { map = nil, cx = nil, cy = nil, x = nil, y = nil, w = nil, h = nil, t = 0, fallT = nil, samples = 0 }
T.rec = rec

local function Enabled() return not (FG.db and FG.db.terrainRecord == false) end
function T.IsRecording() return Enabled() and rec.live == true end

-- draw the cells between two cells (Bresenham), each one a walked cell
local function Mark(z, cx, cy, flag)
    local idx = cy * GRID + cx
    local old = z.cells[idx]
    if not old then
        z.cells[idx] = flag
        z.n = z.n + 1
        z.dirty = true
        if T.MarkField then T.MarkField(z.map, idx, flag, true) end           -- the route field of this map takes it at once
    elseif bit.band(old, flag) == 0 then
        z.cells[idx] = bit.bor(old, flag)
        z.dirty = true
        if T.MarkField then T.MarkField(z.map, idx, z.cells[idx], false) end
    end
end

local function Line(z, x0, y0, x1, y1, flag)
    local dx, dy = math.abs(x1 - x0), -math.abs(y1 - y0)
    local sx, sy = x0 < x1 and 1 or -1, y0 < y1 and 1 or -1
    local err = dx + dy
    local guard = 0
    while guard < 200 do
        guard = guard + 1
        if x0 >= 0 and y0 >= 0 and x0 < GRID and y0 < GRID then Mark(z, x0, y0, flag) end
        if x0 == x1 and y0 == y1 then break end
        local e2 = 2 * err
        if e2 >= dy then err = err + dy; x0 = x0 + sx end
        if e2 <= dx then err = err + dx; y0 = y0 + sy end
    end
end

-- The ground beside a walk: from the player's cell, the cells within the reach (in yards, so it is the same on a small zone map and on a
-- big one) that can be reached without passing a wall, marked "near". A flood over the four sides of each cell, so it cannot slip through
-- the corner of a wall.
function T.SpreadYards()
    local v = FG.db and FG.db.terrainSpread
    if type(v) == "number" then return math.max(0, math.min(80, v)) end
    return T.SPREAD_YARDS
end

local N4X, N4Y = { 1, -1, 0, 0 }, { 0, 0, 1, -1 }
local function Spread(z, map, cx, cy)
    local R = T.SpreadYards()
    if R <= 0 or not (rec.w and rec.h) then return end
    local cw, ch = rec.w / GRID, rec.h / GRID
    if R < cw and R < ch then return end
    local R2 = R * R
    local wallAt = T.WallAt
    local seen = { [cy * GRID + cx] = true }
    local qx, qy, qi = { cx }, { cy }, 1
    while qi <= #qx do
        local x, y = qx[qi], qy[qi]
        qi = qi + 1
        for n = 1, 4 do
            local nx, ny = x + N4X[n], y + N4Y[n]
            if nx >= 0 and ny >= 0 and nx < GRID and ny < GRID then
                local i = ny * GRID + nx
                if not seen[i] and ((nx - cx) * cw) ^ 2 + ((ny - cy) * ch) ^ 2 <= R2 then
                    seen[i] = true
                    if not (wallAt and wallAt(map, nx, ny)) then
                        Mark(z, nx, ny, F_NEAR)
                        qx[#qx + 1], qy[#qy + 1] = nx, ny
                    end
                end
            end
        end
    end
end
T.Spread = Spread                  -- (for tests)

local function Break() rec.x, rec.y, rec.cx, rec.cy = nil, nil, nil, nil end

local function CanRecord()
    if IsInInstance then
        local inInstance = IsInInstance()
        if inInstance then return false end
    end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return false end
    if UnitOnTaxi and UnitOnTaxi("player") then return false end
    if IsFlying and IsFlying() then return false end
    return true
end

local isZoneMap = {}                -- map id -> true for a zone map (its type never changes: asked once, not 2.5 times a second)
local function Tick()
    rec.live = false
    if not (Enabled() and FG.db and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    if not CanRecord() then Break() return end
    local map = C_Map.GetBestMapForUnit("player")
    if not map then Break() return end
    -- zone maps only (3): not a continent, the world or a dungeon
    if C_Map.GetMapInfo and Enum and Enum.UIMapType then
        local zone = isZoneMap[map]
        if zone == nil then
            local ok, info = pcall(C_Map.GetMapInfo, map)
            zone = not (ok and info and info.mapType ~= Enum.UIMapType.Zone)
            isZoneMap[map] = zone
        end
        if not zone then Break() return end
    end
    local pos = C_Map.GetPlayerMapPosition(map, "player")
    if not pos then Break() return end
    local x, y = FG.Plain(pos:GetXY())
    if not (x and y) or (x == 0 and y == 0) then Break() return end
    rec.live = true
    -- the last spot outside, for the dungeon doors (Farm.LearnDoor reads it on going in)
    local last = T.lastSpot or {}
    last.map, last.x, last.y, last.t = map, x, y, GetTime()
    T.lastSpot = last
    -- a fall (more than a moment in the air) breaks the path: nothing is claimed about the way down
    if IsFalling and IsFalling() then
        rec.fallT = rec.fallT or GetTime()
        if GetTime() - rec.fallT > 0.6 then Break() end
        return
    end
    rec.fallT = nil
    if rec.map ~= map then rec.map, rec.w, rec.h = map, nil, nil; Break() end
    if not rec.w and FG.MapYards then rec.w, rec.h = FG.MapYards(map) end
    if not rec.w then return end
    local cx, cy = math.floor(x * GRID), math.floor(y * GRID)
    if cx < 0 or cy < 0 or cx >= GRID or cy >= GRID then Break() return end
    local flag = (IsSwimming and IsSwimming()) and F_SWIM or F_WALK
    local z = Zone(map)
    if not rec.x then
        rec.x, rec.y, rec.cx, rec.cy = x, y, cx, cy
        Mark(z, cx, cy, flag)
        if flag == F_WALK then Spread(z, map, cx, cy) end
        return
    end
    local dist = math.sqrt(((x - rec.x) * rec.w) ^ 2 + ((y - rec.y) * rec.h) ^ 2)
    if dist < MIN_STEP_YARDS then return end
    if dist > MAX_STEP_YARDS then              -- not a walk: a flight, a portal, a loading screen
        rec.x, rec.y, rec.cx, rec.cy = x, y, cx, cy
        Mark(z, cx, cy, flag)
        if flag == F_WALK then Spread(z, map, cx, cy) end
        return
    end
    Line(z, rec.cx, rec.cy, cx, cy, flag)
    if flag == F_WALK then Spread(z, map, cx, cy) end           -- (every few yards: the spreads overlap into one wide band)
    rec.x, rec.y, rec.cx, rec.cy = x, y, cx, cy
    rec.samples = rec.samples + 1
    rec.lastAt = GetTime()
end

T.Tick = Tick                      -- (for tests: one sample of the recorder)

local acc = 0
local frame = CreateFrame("Frame")
frame:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < TICK then return end
    acc = 0
    local ok, err = pcall(Tick)
    if not ok and FG.db then FG.db.terrainError = tostring(err) end
end)

local ev = CreateFrame("Frame")
for _, name in ipairs({ "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "ZONE_CHANGED_NEW_AREA" }) do pcall(ev.RegisterEvent, ev, name) end
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then T.Save() else Break() end
end)

-- keep what was recorded in the saved variables every few minutes as well (a crash does not write them, a reload or a logout does)
C_Timer.NewTicker(180, function() if FG.db then T.Save() end end)

---------------------------------------------------------------------------
-- Export and import: a text code
---------------------------------------------------------------------------
local function Checksum(s)
    local sum = 0
    for i = 1, #s do sum = (sum * 31 + s:byte(i)) % 1000000007 end
    return B36(sum)
end

-- "CAPT1|checksum|map=cells|map=cells|..." for the own data (the shipped data is not part of it)
function T.Export(onlyMap)
    T.Save()
    local parts = {}
    local maps = {}
    for map in pairs(DB().zones) do maps[#maps + 1] = map end
    table.sort(maps)
    for _, map in ipairs(maps) do
        if not onlyMap or map == onlyMap then
            local data = DB().zones[map]
            if data and data ~= "" then parts[#parts + 1] = map .. "=" .. data end
        end
    end
    local body = table.concat(parts, "|")
    return "CAPT1|" .. Checksum(body) .. "|" .. body, #parts
end

-- merge a code into the own data; returns the number of zones merged, or nil and why
function T.Import(code)
    code = (code or ""):gsub("%s+", "")
    local head, sum, body = code:match("^(CAPT1)|(%w+)|(.*)$")
    if not head then return nil, "That is not a Capitalism! terrain code." end
    if Checksum(body) ~= sum then return nil, "The code is damaged (the check sum does not match): copy it again, all of it." end
    local merged, cells = 0, 0
    for part in body:gmatch("[^|]+") do
        local map, data = part:match("^(%d+)=(.*)$")
        map = tonumber(map)
        if map and data then
            local into, ok = Decode(data, {})
            if ok then
                local z = Zone(map)
                for i, f in pairs(into) do
                    local old = z.cells[i]
                    if not old then z.cells[i] = f; z.n = z.n + 1; cells = cells + 1
                    else z.cells[i] = bit.bor(old, f) end
                end
                z.dirty = true
                merged = merged + 1
            end
        end
    end
    T.Save()
    return merged, cells
end

---------------------------------------------------------------------------
-- How much of what matters is known: the farm spawn points of a zone that have known ground next to them
---------------------------------------------------------------------------
-- zone id -> map id and the spawn points ({x, y percent}) of that zone, nodes and beasts together
-- Without the route data (Capitalism_Routes, loaded on demand) there are none yet: nothing here loads it, since the recorder and the map
-- overlay ask all the time; what was worked out without them is made again when it arrives (the hook at the end of this file).
local spawnCache
local function SpawnPoints()
    if spawnCache then return spawnCache end
    if not FG.RouteDataLoaded() then return {} end
    spawnCache = {}
    local function Add(tbl)
        for _, byZone in pairs(tbl or {}) do
            for zone, pts in pairs(byZone) do
                local list = spawnCache[zone]
                if not list then list = {}; spawnCache[zone] = list end
                for k, p in ipairs(pts) do
                    local xi = math.floor(p / 1001)
                    list[#list + 1] = { xi / 1000, (p - xi * 1001) / 1000 }       -- tenths of a percent -> 0 to 1
                    if T.Yield and k % 2000 == 0 then T.Yield() end
                end
            end
        end
    end
    Add(D.farmNodes)
    Add(D.farmMobs)
    return spawnCache
end

-- for every zone with spawn data: { zone, map, name, points, covered, cells }
function T.Coverage()
    local out = {}
    for zone, pts in pairs(SpawnPoints()) do
        local map = FG.MapIDForZone and FG:MapIDForZone(zone)
        if map and #pts >= 8 then
            local z = Zone(map)
            local covered = 0
            for _, p in ipairs(pts) do
                if T.Near(map, p[1], p[2], 2) then covered = covered + 1 end
            end
            local own = z.n
            local shipped = 0
            for _ in pairs(z.shipped) do shipped = shipped + 1 end
            out[#out + 1] = { zone = zone, map = map, name = FG:ZoneName(zone), points = #pts, covered = covered, cells = own, shipped = shipped }
        end
    end
    table.sort(out, function(a, b)
        local fa, fb = a.covered / a.points, b.covered / b.points
        if fa ~= fb then return fa < fb end
        return a.points > b.points
    end)
    return out
end

function T.SpawnPoints(zone) return SpawnPoints()[zone] end
function T.SpawnPointsByZone() return SpawnPoints() end

---------------------------------------------------------------------------
-- The ground, for the routes. Every cell has two numbers:
--   cost   what the path finder avoids (steering): open ground 1, a road a little less, slopes more, a cliff or another zone's ground a wall
--   time   how much slower than open ground it is to cross (what a walk really takes): 1 on open ground, a road or ground players walked,
--          up to 1.5 on a heavy slope or in water, 40 on a wall
-- Distances and times use time; only the choice of the way uses cost. A way is never shorter than the straight line (time is 1 or more).
--
-- Where the numbers come from, the later overriding the earlier:
--   1. the 2D zone map (Data_TerrainPrior.lua): read from the map art, which often takes dark forest or blighted ground for mountains, so its
--      slopes only steer the way (B to D), and only its cliffs (F) are walls
--   2. the spawn points of every node and beast of the zone (Data_Farm.lua): somebody gathered or killed there, so the ground round them is
--      walkable whatever the map art says
--   3. the ground players really walked (recorded, imported, shipped in Data_Terrain.lua)
-- Another zone's ground (the zone mask) is a wall.
--
-- The grid is square on the map but not in yards (a zone map is about 1.5 times wider than tall in yards), so every step is weighed by its
-- real length: sx, sy are the width and the height of a cell relative to a square cell of the same area.
---------------------------------------------------------------------------
local PRIOR_COST = { A = 1.0, B = 1.8, C = 4.0, D = 10.0, E = 0.85, F = 5000 }
local PRIOR_TIME = { A = 1.0, B = 1.05, C = 1.2, D = 1.5, E = 1.0, F = 40 }
local WALKED_COST, SWIM_COST, SPAWN_COST, NEAR_COST = 0.8, 5.0, 1.0, 0.9
local SWIM_TIME, WALL_TIME = 1.5, 40
local OUT_COST = 3000
local WALL = 1000                  -- a cell that costs this or more is a wall
local MIN_COST = 0.8               -- the cheapest cell there is (for the A* estimate)
local SPAWN_RADIUS = 1             -- cells round a spawn point that are known to be walkable (3 x 3 cells, about 40 x 25 yards)
local PG = 125
T.WALL = WALL

-- Walls checked by hand, where the map art cannot tell a ridge from forest: { [zone] = { { x1, y1, x2, y2 }, ... } }, the line of the ridge in
-- percent of the zone map. Each is drawn about 3 cells thick (EXCLUDE_HALF either side), so neither a diagonal step nor the coarse grid
-- slips through. Keep this list short: only ridges a player has reported.
local EXCLUDE_HALF = 1.6
T.EXCLUDE = {
    -- Mount Hyjal: the ridge between the south-west valley and the valley to its north-east (the map art calls two thirds of Hyjal "steep", so the
    -- prior cannot see it). Reported 2026-11-25: a mining route crossed it.
    [616] = {
        { 41.5, 41.8, 45.1, 46.3 },
        { 45.1, 46.3, 48.0, 48.2 },
        { 48.0, 48.2, 51.0, 49.4 },
    },
}

local priors = {}
local function Prior(zone)
    local p = priors[zone]
    if p ~= nil then return p end
    local s = D.terrainPrior and D.terrainPrior[zone]
    if not s then priors[zone] = false return false end
    p = {}
    local pos = 0
    for code, len in s:gmatch("(%u)([%l%d]+)") do
        local n = FromB36(len)
        for k = pos, pos + n - 1 do p[k] = code end
        pos = pos + n
    end
    priors[zone] = p
    return p
end

---------------------------------------------------------------------------
-- The zone itself. A zone's map is a rectangle, and the art round the zone (its neighbours, mountains, the sea) is on it too. A route must stay in
-- its own zone: the game's continent map says which zone is at a point, so every cell of the zone's rectangle is asked once (a 63 x 63 sample,
-- kept in the saved variables) and the cells that are another zone's are walls.
-- Asking takes about 12 000 calls the first time: inside a route build it gives the game its turn every row (T.Yield, set by Farm.Build).
---------------------------------------------------------------------------
local MASK_N = 63
local masks = {}

local function ContinentMap(map)
    if not (C_Map and C_Map.GetMapInfo) then return nil end
    local info = C_Map.GetMapInfo(map)
    local guard = 0
    while info and guard < 10 do
        if info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Continent) then return info.mapID end
        if not info.parentMapID or info.parentMapID == 0 then return nil end
        info = C_Map.GetMapInfo(info.parentMapID)
        guard = guard + 1
    end
end

-- { n = 63, cells = { [j * 63 + i] = 1 inside the zone / 0 outside } } for a zone's map, or nil when the game cannot say
function T.ZoneMask(map)
    if not map then return nil end
    local m = masks[map]
    if m ~= nil then return m or nil end
    local saved = FG.db and FG.db.zoneMasks and FG.db.zoneMasks[map]
    if saved and #saved == MASK_N * MASK_N then
        local cells = {}
        for i = 1, #saved do cells[i - 1] = saved:byte(i) == 49 and 1 or 0 end
        m = { n = MASK_N, cells = cells }
        masks[map] = m
        return m
    end
    local cont = ContinentMap(map)
    if not (cont and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and C_Map.GetMapInfoAtPosition and CreateVector2D) then
        masks[map] = false
        return nil
    end
    local raw, inside = {}, 0
    for j = 0, MASK_N - 1 do
        for i = 0, MASK_N - 1 do
            local x, y = (i + 0.5) / MASK_N, (j + 0.5) / MASK_N
            local v = 0
            local ok, inst, world = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
            if ok and world then
                local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, inst, world, cont)
                if ok2 and pos then
                    local px, py = pos:GetXY()
                    local ok3, info = pcall(C_Map.GetMapInfoAtPosition, cont, px, py)
                    if ok3 and info and info.mapID then
                        if info.mapID == map then v = 1
                        else
                            local ci = C_Map.GetMapInfo(info.mapID)
                            if ci and ci.parentMapID == map then v = 1 end         -- a part of this zone
                        end
                    end
                end
            end
            raw[j * MASK_N + i] = v
            inside = inside + v
        end
        if T.Yield then T.Yield() end
        if masks[map] ~= nil then return masks[map] or nil end    -- worked out meanwhile (by a call that did not wait)
    end
    if inside < MASK_N * MASK_N * 0.08 then              -- the game could not place the zone: no mask
        masks[map] = false
        return nil
    end
    -- a cell next to the zone is the zone's (the edge of a sample is rough, and spots stand right on the border)
    local cells, out = {}, {}
    for j = 0, MASK_N - 1 do
        for i = 0, MASK_N - 1 do
            local v = raw[j * MASK_N + i]
            if v == 0 then
                for dj = -1, 1 do
                    for di = -1, 1 do
                        local a, b = i + di, j + dj
                        if a >= 0 and b >= 0 and a < MASK_N and b < MASK_N and raw[b * MASK_N + a] == 1 then v = 1 end
                    end
                end
            end
            cells[j * MASK_N + i] = v
            out[#out + 1] = v == 1 and "1" or "0"
        end
    end
    m = { n = MASK_N, cells = cells }
    masks[map] = m
    if FG.db then
        FG.db.zoneMasks = FG.db.zoneMasks or {}
        FG.db.zoneMasks[map] = table.concat(out)
    end
    return m
end

---------------------------------------------------------------------------
-- The field of a zone: { zone, map, cost, time, sx, sy, ... }. A field is two tables of 62 500 cells, so only the few used last are kept.
-- Ground recorded while you walk goes into the field at once (T.MarkField, called by the recorder): the field is not made again for it.
---------------------------------------------------------------------------
local fields, fieldsByMap, fieldTick, FIELDS_KEPT = {}, {}, 0, 6

local function Evict()
    local n, oldest, oz = 0, nil, nil
    for zone, f in pairs(fields) do
        n = n + 1
        if not oldest or f.used < oldest then oldest, oz = f.used, zone end
    end
    if n > FIELDS_KEPT and oz then
        local f = fields[oz]
        fields[oz] = nil
        if f and f.map and fieldsByMap[f.map] == f then fieldsByMap[f.map] = nil end
    end
end

-- the size of a cell relative to a square one of the same area (1, 1 when the game does not say how big the map is)
local function CellShape(map)
    local w, h
    if map and FG.MapYards then w, h = FG.MapYards(map) end              -- (both values: "a and f()" would keep only the first)
    if not (w and h and w > 0 and h > 0) then return 1, 1, nil end
    local g = math.sqrt(w * h)
    return w / g, h / g, g / GRID                         -- sx, sy, and the yards of a square cell of that area
end

local function Neighbours(sx, sy)
    local dx = { 1, -1, 0, 0, 1, 1, -1, -1 }
    local dy = { 0, 0, 1, -1, 1, -1, 1, -1 }
    local w = {}
    for n = 1, 8 do w[n] = math.sqrt((dx[n] * sx) ^ 2 + (dy[n] * sy) ^ 2) end
    return dx, dy, w
end

function T.Field(zone)
    fieldTick = fieldTick + 1
    local map = FG.MapIDForZone and FG:MapIDForZone(zone)
    local z = map and Zone(map)
    local own = z and z.n or 0
    local f = fields[zone]
    if f and f.own == own then f.used = fieldTick return f end
    local prior = Prior(zone)
    local cost, time = {}, {}
    for cy = 0, GRID - 1 do
        local prow = math.floor(cy / 2) * PG
        for cx = 0, GRID - 1 do
            local code = prior and prior[prow + math.floor(cx / 2)] or "A"
            local i = cy * GRID + cx
            cost[i], time[i] = PRIOR_COST[code] or 1, PRIOR_TIME[code] or 1
        end
        if T.Yield and cy % 10 == 9 then T.Yield() end               -- (inside a route build only: the game gets its turn)
    end
    -- ground that is another zone's: a wall, so no way of a route runs through it
    local mask = map and T.ZoneMask(map)
    if mask then
        local N = mask.n
        for cy = 0, GRID - 1 do
            local my = math.floor(cy * N / GRID)
            for cx = 0, GRID - 1 do
                if mask.cells[my * N + math.floor(cx * N / GRID)] == 0 then
                    local i = cy * GRID + cx
                    cost[i], time[i] = OUT_COST, WALL_TIME
                end
            end
            if T.Yield and cy % 10 == 9 then T.Yield() end
        end
    end
    -- the spawn points, and the flight masters of the zone (people stand at both): walkable ground, whatever the map art says
    local spawns = {}
    for _, p in ipairs(SpawnPoints()[zone] or {}) do spawns[#spawns + 1] = p end
    if map and FG.MapIDForName then
        for _, fl in ipairs(D.flights or {}) do
            if FG:MapIDForName(fl[3]) == map then spawns[#spawns + 1] = { fl[4] / 100, fl[5] / 100 } end
        end
    end
    if #spawns > 0 then
        for _, p in ipairs(spawns) do
            local pcx, pcy = math.floor(p[1] * GRID), math.floor(p[2] * GRID)
            for dy = -SPAWN_RADIUS, SPAWN_RADIUS do
                for dx = -SPAWN_RADIUS, SPAWN_RADIUS do
                    local cx, cy = pcx + dx, pcy + dy
                    if cx >= 0 and cy >= 0 and cx < GRID and cy < GRID then
                        local i = cy * GRID + cx
                        if cost[i] > SPAWN_COST then cost[i], time[i] = SPAWN_COST, 1 end
                    end
                end
            end
        end
    end
    local sx, sy, cellYards = CellShape(map)
    local ndx, ndy, nw = Neighbours(sx, sy)
    f = { zone = zone, map = map, cost = cost, time = time, own = own, pairs = {}, used = fieldTick,
          prior = (prior and true or false) or (mask ~= nil), masked = mask ~= nil,
          sx = sx, sy = sy, cellYards = cellYards, ndx = ndx, ndy = ndy, nw = nw }
    if z then
        local function Apply(cells)
            for i, fl in pairs(cells) do
                if bit.band(fl, F_WALK) ~= 0 then
                    if cost[i] > WALKED_COST then cost[i] = WALKED_COST end
                    time[i] = 1
                elseif bit.band(fl, F_NEAR) ~= 0 then      -- beside a walk: walkable (a wall stays a wall)
                    if cost[i] < WALL then
                        if cost[i] > NEAR_COST then cost[i] = NEAR_COST end
                        time[i] = 1
                    end
                elseif cost[i] < WALL then                 -- only ever swum: water is slow (and a wall stays a wall)
                    cost[i], time[i] = SWIM_COST, SWIM_TIME
                end
            end
        end
        Apply(z.shipped)
        Apply(z.cells)
    end
    -- ridges checked by hand that the map art misses: walls, whatever the evidence beside them says
    local ex = T.EXCLUDE[zone]
    if ex then
        f.excluded = {}
        for _, seg in ipairs(ex) do
            local ax, ay, bx, by = seg[1] / 100 * GRID, seg[2] / 100 * GRID, seg[3] / 100 * GRID, seg[4] / 100 * GRID
            local len2 = math.max((bx - ax) ^ 2 + (by - ay) ^ 2, 1e-6)
            for cy = math.max(0, math.floor(math.min(ay, by) - 3)), math.min(GRID - 1, math.ceil(math.max(ay, by) + 3)) do
                for cx = math.max(0, math.floor(math.min(ax, bx) - 3)), math.min(GRID - 1, math.ceil(math.max(ax, bx) + 3)) do
                    local px, py = cx + 0.5, cy + 0.5
                    local t = math.max(0, math.min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / len2))
                    local qx, qy = ax + t * (bx - ax), ay + t * (by - ay)
                    if (px - qx) ^ 2 + (py - qy) ^ 2 <= EXCLUDE_HALF * EXCLUDE_HALF then
                        local i = cy * GRID + cx
                        cost[i], time[i] = PRIOR_COST.F, WALL_TIME
                        f.excluded[i] = true
                    end
                end
            end
        end
    end
    if map and fieldsByMap[map] and fieldsByMap[map] ~= f then fieldsByMap[map] = nil end
    fields[zone] = f
    if map then fieldsByMap[map] = f end
    Evict()
    return f
end

-- the recorder found a new cell (or a new flag on one): the field of that map, if one is kept, takes it at once
function T.MarkField(map, idx, flags, isNew)
    local f = fieldsByMap[map]
    if not f then return end
    if isNew then f.own = f.own + 1 end
    if f.excluded and f.excluded[idx] then return end         -- a ridge checked by hand stays a wall
    if bit.band(flags, F_WALK) ~= 0 then
        if f.cost[idx] > WALKED_COST then f.cost[idx] = WALKED_COST end
        f.time[idx] = 1
    elseif bit.band(flags, F_NEAR) ~= 0 then
        if f.cost[idx] < WALL then
            if f.cost[idx] > NEAR_COST then f.cost[idx] = NEAR_COST end
            f.time[idx] = 1
        end
    elseif f.cost[idx] < WALL and f.cost[idx] > WALKED_COST then
        f.cost[idx], f.time[idx] = SWIM_COST, SWIM_TIME
    end
    -- (the coarse ground and what was worked out from it stay as they are until the field is made again: a few cells do not change them)
end

-- the average time factor along the straight line between two points (0 to 1 on the zone map): how much longer than over open ground the
-- straight way takes; 1 or more, and far more when the line crosses a wall
function T.LineMult(f, x1, y1, x2, y2)
    local time = f.time
    local cx0, cy0 = math.floor(x1 * GRID), math.floor(y1 * GRID)
    local cx1, cy1 = math.floor(x2 * GRID), math.floor(y2 * GRID)
    cx0, cy0 = math.max(0, math.min(GRID - 1, cx0)), math.max(0, math.min(GRID - 1, cy0))
    cx1, cy1 = math.max(0, math.min(GRID - 1, cx1)), math.max(0, math.min(GRID - 1, cy1))
    local dx, dy = math.abs(cx1 - cx0), -math.abs(cy1 - cy0)
    local sx, sy = cx0 < cx1 and 1 or -1, cy0 < cy1 and 1 or -1
    local err = dx + dy
    local sum, n = 0, 0
    local guard = 0
    while guard < 600 do
        guard = guard + 1
        sum = sum + time[cy0 * GRID + cx0]
        n = n + 1
        if cx0 == cx1 and cy0 == cy1 then break end
        local e2 = 2 * err
        if e2 >= dy then err = err + dy; cx0 = cx0 + sx end
        if e2 <= dx then err = err + dx; cy0 = cy0 + sy end
    end
    return math.max(1, sum / n)
end

-- the straight distance between two cells, in square-cell units (the real length of the step on the ground)
local function Straight(f, ax, ay, bx, by)
    return math.sqrt(((bx - ax) * f.sx) ^ 2 + ((by - ay) * f.sy) ^ 2)
end

-- Is the straight line between two cells as good as the way it replaces? Every cell it touches (a diagonal step touches the two cells beside
-- it as well, so a line cannot slip between two walls at their corner) must be no wall and cost no more than `limit`: the dearest cell of the
-- searched way it would replace (and at least open ground), so a shortcut never cuts over a slope the way went round.
local function LineClear(cost, n, ax, ay, bx, by, limit)
    local dx, dy = math.abs(bx - ax), -math.abs(by - ay)
    local sx, sy = ax < bx and 1 or -1, ay < by and 1 or -1
    local err = dx + dy
    local x, y = ax, ay
    local guard = 0
    while guard < 2000 do
        guard = guard + 1
        local c = cost[y * n + x]
        if not c or c >= WALL or c > limit then return false end
        if x == bx and y == by then return true end
        local e2 = 2 * err
        local mx, my = e2 >= dy, e2 <= dx
        if mx and my then                                    -- a diagonal step: both cells beside it count
            local c1, c2 = cost[y * n + x + sx], cost[(y + sy) * n + x]
            if not c1 or not c2 or c1 >= WALL or c2 >= WALL or c1 > limit or c2 > limit then return false end
        end
        if mx then err = err + dy; x = x + sx end
        if my then err = err + dx; y = y + sy end
    end
    return false
end

-- String pulling: from each corner of a searched way, the farthest cell ahead (up to 64 cells) that a clear straight line reaches becomes
-- the next corner. The staircase of grid steps becomes the few bends that are really there. cells: from the start to the goal.
local function Pull(cost, n, cells, extra)
    local out = { cells[1] }
    local at = 1
    local m = #cells
    while at < m do
        local ax, ay = cells[at] % n, math.floor(cells[at] / n)
        local nextAt = at + 1
        local worst = 1
        for k = at + 1, math.min(m, at + 64) do
            local c = cost[cells[k]] or 1
            if c > worst then worst = c end
        end
        for k = math.min(m, at + 64), at + 2, -1 do
            local bx, by = cells[k] % n, math.floor(cells[k] / n)
            -- the limit: the dearest cell between here and there on the searched way
            local limit = 1
            for q = at, k do local c = cost[cells[q]] or 1; if c > limit then limit = c end end
            if LineClear(cost, n, ax, ay, bx, by, limit * 1.0001) and (not extra or extra(ax, ay, bx, by)) then nextAt = k break end
        end
        out[#out + 1] = cells[nextAt]
        at = nextAt
    end
    return out
end
T.Pull = Pull

-- A*: the cheapest way over the cells, as waypoints (0 to 1 on the zone map) at its bends, and how many times longer than the straight line
-- the way takes to walk (1 or more). Returns nil when there is no way within the search limit. A diagonal step is only taken when both cells
-- beside it are no wall (a way cannot slip between two walls at their corner).
local FINE_LIMIT = 16000
local function FineSearch(f, x1, y1, x2, y2)
    local cost, time = f.cost, f.time
    local ndx, ndy, nw, fsx, fsy = f.ndx, f.ndy, f.nw, f.sx, f.sy
    local sx, sy = math.max(0, math.min(GRID - 1, math.floor(x1 * GRID))), math.max(0, math.min(GRID - 1, math.floor(y1 * GRID)))
    local tx, ty = math.max(0, math.min(GRID - 1, math.floor(x2 * GRID))), math.max(0, math.min(GRID - 1, math.floor(y2 * GRID)))
    local start, goal = sy * GRID + sx, ty * GRID + tx
    if start == goal then return { { x2, y2 } }, 1 end
    local floor, sqrt = math.floor, math.sqrt
    local HW = MIN_COST * 1.15                          -- the estimate: the straight line at the cheapest cost, a little over-weighted (faster, nearly as good)
    local function H(cx, cy) return sqrt(((cx - tx) * fsx) ^ 2 + ((cy - ty) * fsy) ^ 2) * HW end
    local g, came, closed = { [start] = 0 }, {}, {}
    local hk, hv, hn = { H(sx, sy) }, { start }, 1     -- binary heap: keys and cells side by side
    local expanded = 0
    while hn > 0 and expanded < FINE_LIMIT do
        local idx = hv[1]
        hk[1], hv[1] = hk[hn], hv[hn]
        hk[hn], hv[hn] = nil, nil
        hn = hn - 1
        local i = 1
        while true do
            local l = i * 2
            local m = i
            if l <= hn and hk[l] < hk[m] then m = l end
            if l < hn and hk[l + 1] < hk[m] then m = l + 1 end
            if m == i then break end
            hk[m], hk[i], hv[m], hv[i] = hk[i], hk[m], hv[i], hv[m]
            i = m
        end
        if idx == goal then break end
        if not closed[idx] then
            closed[idx] = true
            expanded = expanded + 1
            if T.Yield and expanded % 4000 == 0 then T.Yield() end
            local cy = floor(idx / GRID)
            local cx = idx - cy * GRID
            local gc, base = g[idx], cost[idx]
            for n = 1, 8 do
                local nx, ny = cx + ndx[n], cy + ndy[n]
                if nx >= 0 and ny >= 0 and nx < GRID and ny < GRID then
                    local ni = ny * GRID + nx
                    if not closed[ni] and (n <= 4 or (cost[cy * GRID + nx] < WALL and cost[ny * GRID + cx] < WALL)) then
                        local ng = gc + nw[n] * (base + cost[ni]) * 0.5
                        local old = g[ni]
                        if not old or ng < old then
                            g[ni] = ng
                            came[ni] = idx
                            hn = hn + 1
                            local j = hn
                            hk[j], hv[j] = ng + H(nx, ny), ni
                            while j > 1 do
                                local p = floor(j / 2)
                                if hk[p] <= hk[j] then break end
                                hk[p], hk[j], hv[p], hv[j] = hk[j], hk[p], hv[j], hv[p]
                                j = p
                            end
                        end
                    end
                end
            end
        end
    end
    if not came[goal] then return nil end
    -- back from the goal: the time of the way, and a waypoint every 6 cells
    local cells = {}
    local i = goal
    while i and i ~= start do cells[#cells + 1] = i; i = came[i] end
    cells[#cells + 1] = start
    local walk = 0
    for k = #cells, 2, -1 do
        local a, b = cells[k], cells[k - 1]
        local ay, by = floor(a / GRID), floor(b / GRID)
        walk = walk + Straight(f, a - ay * GRID, ay, b - by * GRID, by) * (time[a] + time[b]) * 0.5
    end
    -- the corners of the way: string pulling over the cells from the start to the goal
    local forward = {}
    for k = #cells, 1, -1 do forward[#forward + 1] = cells[k] end
    local corners = Pull(cost, GRID, forward)
    local pts = {}
    for k = 2, #corners do
        local cx, cy = corners[k] % GRID, floor(corners[k] / GRID)
        pts[#pts + 1] = { (cx + 0.5) / GRID, (cy + 0.5) / GRID }
    end
    if #pts == 0 then pts[1] = { x2, y2 } end
    pts[#pts] = { x2, y2 }
    local straight = Straight(f, sx, sy, tx, ty)
    return pts, math.max(1, walk / math.max(straight, 1))
end

---------------------------------------------------------------------------
-- The coarse ground: one cell for 2 x 2 of the fine ones (125 x 125). Cheap enough to search a whole zone from one point (a Dijkstra), which is
-- how true walking distances are found (the way round the ridges, not the straight line through them).
---------------------------------------------------------------------------
local CG = math.floor(GRID / 2)
local DijkstraFrom

local function Coarse(f)
    local c = f.ccost
    if c then return c, f.ctime end
    local cost, time = f.cost, f.time
    c = {}
    local t = {}
    for cy = 0, CG - 1 do
        for cx = 0, CG - 1 do
            local i0 = cy * 2 * GRID + cx * 2
            local i1, i2, i3 = i0 + 1, i0 + GRID, i0 + GRID + 1
            local k = cy * CG + cx
            c[k] = (cost[i0] + cost[i1] + cost[i2] + cost[i3]) / 4
            t[k] = (time[i0] + time[i1] + time[i2] + time[i3]) / 4
        end
        if T.Yield and cy % 25 == 24 then T.Yield() end
    end
    f.ccost, f.ctime = c, t
    return c, t
end

-- the cheapest cost from a cell (or several) to every cell, or until `goal` is reached: dist[cell] (steering), prev[cell], tm[cell] (the time
-- of that way, in square coarse cells of open ground)
local function Dijkstra(f, start, goal)
    local c, tf = Coarse(f)
    local NDX, NDY, NW = f.ndx, f.ndy, f.nw
    local dist, prev, tm = {}, {}, {}
    local hk, hv, hn = {}, {}, 0
    local starts = type(start) == 'table' and start or { start }
    for _, st in ipairs(starts) do
        dist[st] = 0
        tm[st] = 0
        hn = hn + 1
        hk[hn], hv[hn] = 0, st
    end
    local floor = math.floor
    local pops = 0
    while hn > 0 do
        pops = pops + 1
        if T.Yield and pops % 1000 == 0 then T.Yield() end
        local k, idx = hk[1], hv[1]
        hk[1], hv[1] = hk[hn], hv[hn]
        hk[hn], hv[hn] = nil, nil
        hn = hn - 1
        local i = 1
        while true do
            local l = i * 2
            local m = i
            if l <= hn and hk[l] < hk[m] then m = l end
            if l < hn and hk[l + 1] < hk[m] then m = l + 1 end
            if m == i then break end
            hk[m], hk[i], hv[m], hv[i] = hk[i], hk[m], hv[i], hv[m]
            i = m
        end
        if k <= dist[idx] then                       -- (a stale entry of the heap is skipped)
            if idx == goal then break end
            local cy = floor(idx / CG)
            local cx = idx - cy * CG
            local base, tb, tmi = c[idx], tf[idx], tm[idx]
            for n = 1, 8 do
                local nx, ny = cx + NDX[n], cy + NDY[n]
                if nx >= 0 and ny >= 0 and nx < CG and ny < CG and (n <= 4 or (c[cy * CG + nx] < WALL and c[ny * CG + cx] < WALL)) then
                    local ni = ny * CG + nx
                    local w = NW[n]
                    local ng = k + w * (base + c[ni]) * 0.5
                    local old = dist[ni]
                    if not old or ng < old then
                        dist[ni], prev[ni] = ng, idx
                        tm[ni] = tmi + w * (tb + tf[ni]) * 0.5
                        hn = hn + 1
                        local j = hn
                        hk[j], hv[j] = ng, ni
                        while j > 1 do
                            local p = floor(j / 2)
                            if hk[p] <= hk[j] then break end
                            hk[p], hk[j], hv[p], hv[j] = hk[j], hk[p], hv[j], hv[p]
                            j = p
                        end
                    end
                end
            end
        end
    end
    return dist, prev, tm
end

DijkstraFrom = function(f, sources) return (Dijkstra(f, sources)) end

local function CoarseCell(x, y)
    return math.max(0, math.min(CG - 1, math.floor(y * CG))) * CG + math.max(0, math.min(CG - 1, math.floor(x * CG)))
end
T.CoarseCell = CoarseCell

-- from a point to a list of points: how many times longer than the straight line the cheapest way takes to walk (1 or more)
function T.RatiosFrom(f, x, y, targets)
    local _, _, tm = Dijkstra(f, CoarseCell(x, y))
    local out = {}
    local sc = CoarseCell(x, y)
    local sx, sy = sc % CG, math.floor(sc / CG)
    for key, p in pairs(targets) do
        local tc = CoarseCell(p[1], p[2])
        local tx, ty = tc % CG, math.floor(tc / CG)
        local straight = Straight(f, sx, sy, tx, ty)
        local d = tm[tc]
        out[key] = (d and straight >= 1.5) and math.max(d / straight, 1) or 1
    end
    return out
end

-- the cheapest way between two points over the coarse ground, as waypoints every few cells (0 to 1 on the zone map); nil when there is none
function T.CoarsePath(f, x1, y1, x2, y2)
    local a, b = CoarseCell(x1, y1), CoarseCell(x2, y2)
    if a == b then return { { x2, y2 } }, 1 end
    local dist, prev, tm = Dijkstra(f, a, b)
    if not dist[b] then return nil end
    local cells, i = {}, b
    while i and i ~= a do cells[#cells + 1] = i; i = prev[i] end
    local forward = { a }
    for k = #cells, 1, -1 do forward[#forward + 1] = cells[k] end
    -- a coarse cell is 2 x 2 fine ones: a shortcut must also stay off the fine walls (the corners of a coarse line can touch them)
    local fine = f.cost
    local function FineClear(ax, ay, bx, by)
        return LineClear(fine, GRID, ax * 2 + 1, ay * 2 + 1, bx * 2 + 1, by * 2 + 1, WALL - 1)
    end
    local corners = Pull(Coarse(f), CG, forward, FineClear)
    local pts = {}
    for k = 2, #corners do
        pts[#pts + 1] = { (corners[k] % CG + 0.5) / CG, (math.floor(corners[k] / CG) + 0.5) / CG }
    end
    if #pts == 0 then pts[1] = { x2, y2 } end
    pts[#pts] = { x2, y2 }
    local straight = Straight(f, a % CG, math.floor(a / CG), b % CG, math.floor(b / CG))
    return pts, math.max(1, (tm[b] or 0) / math.max(straight, 1))
end

-- Does the straight line between two points (0 to 1 on the zone map) stay off walls (a cliff, another zone)? Corners included.
function T.Clear(f, x1, y1, x2, y2)
    local function C(v) return math.max(0, math.min(GRID - 1, math.floor(v * GRID))) end
    return LineClear(f.cost, GRID, C(x1), C(y1), C(x2), C(y2), WALL - 1)
end

-- the cheapest way between two points: the fine ground first (a short way), the coarse ground when that is too much to search
function T.FindPath(f, x1, y1, x2, y2)
    local pts, ratio = FineSearch(f, x1, y1, x2, y2)
    if pts then return pts, ratio end
    return T.CoarsePath(f, x1, y1, x2, y2)
end

-- how far a spot is from open ground or a road (cost 1 or less), in steering cost: a spot a few cells up a slope is a short climb; one behind a
-- ridge is not. (The spawn points are walkable ground themselves, so this says little about them: the routes no longer filter by it.)
function T.Reach(f)
    if f.reach then return f.reach end
    local c = Coarse(f)
    local sources = {}
    for idx, v in pairs(c) do if v <= 1.05 then sources[#sources + 1] = idx end end
    local dist = DijkstraFrom(f, sources)
    f.reach = dist
    return dist
end

-- Which cells are one piece of ground: the walkable cells (nothing that is another zone's or a wall) joined to their neighbours. A spot in a piece the rest
-- of the zone cannot walk to has no way to it that stays in the zone, so a route leaves it out. comp[cell] = the piece's number.
function T.Components(f)
    if f.comp then return f.comp end
    local c = Coarse(f)
    local NDX, NDY = f.ndx, f.ndy
    local comp, label = {}, 0
    local filled = 0
    for first = 0, CG * CG - 1 do
        if not comp[first] and c[first] and c[first] < WALL then
            label = label + 1
            local stack, sp = { first }, 1
            comp[first] = label
            while sp > 0 do
                local idx = stack[sp]
                sp = sp - 1
                filled = filled + 1
                if T.Yield and filled % 2000 == 0 then T.Yield() end      -- (inside a route build only: the game gets its turn)
                local cy = math.floor(idx / CG)
                local cx = idx - cy * CG
                for n = 1, 8 do
                    local nx, ny = cx + NDX[n], cy + NDY[n]
                    if nx >= 0 and ny >= 0 and nx < CG and ny < CG then
                        local ni = ny * CG + nx
                        if not comp[ni] and c[ni] < WALL then
                            comp[ni] = label
                            sp = sp + 1
                            stack[sp] = ni
                        end
                    end
                end
            end
        end
    end
    f.comp = comp
    return comp
end

-- the zone (area id) of a map: zones with a map reading or spawn points, found by name
local zoneOfMap
function T.ZoneOfMap(map)
    if not zoneOfMap then
        zoneOfMap = {}
        for zone in pairs(D.terrainPrior or {}) do
            local m = FG.MapIDForZone and FG:MapIDForZone(zone)
            if m then zoneOfMap[m] = zone end
        end
        for zone in pairs(SpawnPoints()) do
            local m = FG.MapIDForZone and FG:MapIDForZone(zone)
            if m and not zoneOfMap[m] then zoneOfMap[m] = zone end
        end
    end
    return zoneOfMap[map]
end

-- the cost field of the zone that is on a map (the other way round from T.Field(zone id))
function T.FieldForMap(map)
    local zone = T.ZoneOfMap(map)
    return zone and T.Field(zone) or nil
end

-- Is a cell a wall, for the ground beside a walk? A cliff of the zone map, or another zone's ground when the zone's outline is already known
-- (it is never worked out here: that takes thousands of calls, and the recorder runs all the time).
function T.WallAt(map, cx, cy)
    local f = fieldsByMap[map]
    if f then return f.cost[cy * GRID + cx] >= WALL end
    local zone = T.ZoneOfMap(map)
    local prior = zone and Prior(zone)
    if prior and prior[math.floor(cy / 2) * PG + math.floor(cx / 2)] == "F" then return true end
    local m = masks[map]
    if m == nil and FG.db and FG.db.zoneMasks and FG.db.zoneMasks[map] then m = T.ZoneMask(map) end      -- (a saved outline: quick to read)
    if m then
        local N = m.n
        if m.cells[math.floor(cy * N / GRID) * N + math.floor(cx * N / GRID)] == 0 then return true end
    end
    return false
end

-- the route data arrived (RouteData.lua): the spawn points, the zones found from them and the fields built without their evidence go
FG.OnRouteData(function()
    spawnCache, zoneOfMap = nil, nil
    fields, fieldsByMap = {}, {}
end)
