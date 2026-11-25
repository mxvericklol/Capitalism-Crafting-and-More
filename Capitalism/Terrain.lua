-- Capitalism!: terrain data. Where it is possible to walk, learned from the players of the addon.
--
-- The game gives an add-on no map of the ground: no heights, no cliffs, no walls. The only honest source is where a player really walked.
-- So while the add-on is loaded (not only during a route) it notes the ground the player walks, rides or swims on, in a grid of 250 x 250
-- cells on each zone map (a cell is 0.4 percent of the map, about 15 to 30 yards). What is kept per cell:
--   walked (1)   the player walked or rode through it
--   swim   (2)   the player swam through it (slow, avoided when there is another way)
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
local F_WALK, F_SWIM = 1, 2
T.F_WALK, T.F_SWIM = F_WALK, F_SWIM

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
    z = { cells = {}, shipped = {}, n = 0 }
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
    elseif bit.band(old, flag) == 0 then
        z.cells[idx] = bit.bor(old, flag)
        z.dirty = true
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

local function Tick()
    rec.live = false
    if not (Enabled() and FG.db and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    if not CanRecord() then Break() return end
    local map = C_Map.GetBestMapForUnit("player")
    if not map then Break() return end
    -- zone maps only (3): not a continent, the world or a dungeon
    if C_Map.GetMapInfo and Enum and Enum.UIMapType then
        local ok, info = pcall(C_Map.GetMapInfo, map)
        if ok and info and info.mapType ~= Enum.UIMapType.Zone then Break() return end
    end
    local pos = C_Map.GetPlayerMapPosition(map, "player")
    if not pos then Break() return end
    local x, y = pos:GetXY()
    if not x or (x == 0 and y == 0) then Break() return end
    rec.live = true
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
        return
    end
    local dist = math.sqrt(((x - rec.x) * rec.w) ^ 2 + ((y - rec.y) * rec.h) ^ 2)
    if dist < MIN_STEP_YARDS then return end
    if dist > MAX_STEP_YARDS then              -- not a walk: a flight, a portal, a loading screen
        rec.x, rec.y, rec.cx, rec.cy = x, y, cx, cy
        Mark(z, cx, cy, flag)
        return
    end
    Line(z, rec.cx, rec.cy, cx, cy, flag)
    rec.x, rec.y, rec.cx, rec.cy = x, y, cx, cy
    rec.samples = rec.samples + 1
    rec.lastAt = GetTime()
end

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
local spawnCache
local function SpawnPoints()
    if spawnCache then return spawnCache end
    spawnCache = {}
    local function Add(tbl)
        for _, byZone in pairs(tbl or {}) do
            for zone, pts in pairs(byZone) do
                local list = spawnCache[zone]
                if not list then list = {}; spawnCache[zone] = list end
                for _, p in ipairs(pts) do
                    local xi = math.floor(p / 1001)
                    list[#list + 1] = { xi / 1000, (p - xi * 1001) / 1000 }       -- tenths of a percent -> 0 to 1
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
-- The cost of ground, for the routes
--   from the 2D zone map (Data_TerrainPrior.lua): open ground 1, mountains 2.2 to 8 (crossed only when there is no way round), roads 0.55
--   from what players walked: a walked cell costs 0.6, whatever the map says (a path between peaks is a path)
-- A cost of 2 means: walking there takes twice as long as the same distance on open ground.
---------------------------------------------------------------------------
local PRIOR_COST = { A = 1.0, B = 7.0, C = 22.0, D = 80.0, E = 0.55, F = 5000 }       -- the ridges are close to walls: a path goes round them unless there is no way round
local WALKED_COST, SWIM_COST = 0.6, 3.0
local PG = 125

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
        local c = PRIOR_COST[code] or 1
        for k = pos, pos + n - 1 do p[k] = c end
        pos = pos + n
    end
    priors[zone] = p
    return p
end

local fields = {}
-- the cost field of a zone (zone id): { cost = { [cell index] = cost }, map, pairs = cache of line costs }
function T.Field(zone)
    local map = FG.MapIDForZone and FG:MapIDForZone(zone)
    local z = map and Zone(map)
    local own = z and z.n or 0
    local f = fields[zone]
    if f and f.own == own then return f end
    local prior = Prior(zone)
    local cost = {}
    for cy = 0, GRID - 1 do
        local prow = math.floor(cy / 2) * PG
        for cx = 0, GRID - 1 do
            cost[cy * GRID + cx] = prior and prior[prow + math.floor(cx / 2)] or 1
        end
    end
    if z then
        local function Apply(cells)
            for i, fl in pairs(cells) do
                if bit.band(fl, F_WALK) ~= 0 then
                    if cost[i] > WALKED_COST then cost[i] = WALKED_COST end
                else
                    cost[i] = SWIM_COST                    -- only ever swum: water is slow
                end
            end
        end
        Apply(z.shipped)
        Apply(z.cells)
    end
    f = { zone = zone, map = map, cost = cost, own = own, pairs = {}, prior = prior and true or false }
    fields[zone] = f
    return f
end

-- the average cost along the straight line between two points (0 to 1 on the zone map): how much longer than open ground it takes
function T.LineMult(f, x1, y1, x2, y2)
    local cost = f.cost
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
        sum = sum + cost[cy0 * GRID + cx0]
        n = n + 1
        if cx0 == cx1 and cy0 == cy1 then break end
        local e2 = 2 * err
        if e2 >= dy then err = err + dy; cx0 = cx0 + sx end
        if e2 <= dx then err = err + dx; cy0 = cy0 + sy end
    end
    return sum / n
end

-- A*: the cheapest way over the cells, as waypoints (0 to 1 on the zone map) every few cells, and the cost relative to open ground
-- (the length of the way times its cost, divided by the straight distance). Returns nil when there is no way.
local NEIGH = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 }, { 1, 1, 1.414 }, { 1, -1, 1.414 }, { -1, 1, 1.414 }, { -1, -1, 1.414 } }
local function FineSearch(f, x1, y1, x2, y2)
    local cost = f.cost
    local sx, sy = math.max(0, math.min(GRID - 1, math.floor(x1 * GRID))), math.max(0, math.min(GRID - 1, math.floor(y1 * GRID)))
    local tx, ty = math.max(0, math.min(GRID - 1, math.floor(x2 * GRID))), math.max(0, math.min(GRID - 1, math.floor(y2 * GRID)))
    local start, goal = sy * GRID + sx, ty * GRID + tx
    if start == goal then return { { x2, y2 } }, 1 end
    local g, came, closed = { [start] = 0 }, {}, {}
    -- binary heap of { f, index }
    local heap, hn = {}, 0
    local function Push(fv, idx)
        hn = hn + 1
        heap[hn] = { fv, idx }
        local i = hn
        while i > 1 do
            local p = math.floor(i / 2)
            if heap[p][1] <= heap[i][1] then break end
            heap[p], heap[i] = heap[i], heap[p]
            i = p
        end
    end
    local function Pop()
        local top = heap[1]
        heap[1] = heap[hn]
        heap[hn] = nil
        hn = hn - 1
        local i = 1
        while true do
            local l, r, m = i * 2, i * 2 + 1, i
            if l <= hn and heap[l][1] < heap[m][1] then m = l end
            if r <= hn and heap[r][1] < heap[m][1] then m = r end
            if m == i then break end
            heap[m], heap[i] = heap[i], heap[m]
            i = m
        end
        return top
    end
    local function H(cx, cy)                       -- octile distance at the cheapest cost, a little over-weighted (faster, nearly as good)
        local dx, dy = math.abs(cx - tx), math.abs(cy - ty)
        return (math.max(dx, dy) + 0.414 * math.min(dx, dy)) * 0.55 * 1.25
    end
    Push(H(sx, sy), start)
    local expanded = 0
    while hn > 0 and expanded < 14000 do
        local cur = Pop()
        local idx = cur[2]
        if idx == goal then break end
        if not closed[idx] then
            closed[idx] = true
            expanded = expanded + 1
            local cx, cy = idx % GRID, math.floor(idx / GRID)
            local gc = g[idx]
            for _, nb in ipairs(NEIGH) do
                local nx, ny = cx + nb[1], cy + nb[2]
                if nx >= 0 and ny >= 0 and nx < GRID and ny < GRID then
                    local ni = ny * GRID + nx
                    if not closed[ni] then
                        local ng = gc + nb[3] * (cost[idx] + cost[ni]) / 2
                        if not g[ni] or ng < g[ni] then
                            g[ni] = ng
                            came[ni] = idx
                            Push(ng + H(nx, ny), ni)
                        end
                    end
                end
            end
        end
    end
    if not came[goal] then return nil end
    -- back from the goal; a waypoint every 6 cells
    local cells = {}
    local i = goal
    while i and i ~= start do cells[#cells + 1] = i; i = came[i] end
    local pts = {}
    for k = #cells, 1, -1 do
        if (#cells - k) % 6 == 5 or k == 1 then
            local cx, cy = cells[k] % GRID, math.floor(cells[k] / GRID)
            pts[#pts + 1] = { (cx + 0.5) / GRID, (cy + 0.5) / GRID }
        end
    end
    pts[#pts] = { x2, y2 }
    local straight = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2)
    return pts, g[goal] / math.max(straight, 1)
end


---------------------------------------------------------------------------
-- The coarse ground: one cell for 2 x 2 of the fine ones (125 x 125). Cheap enough to search a whole zone from one point (a Dijkstra), which is
-- how a zone with one way through it gets true walking distances (the way round the ridges, not the straight line through them).
---------------------------------------------------------------------------
local CG = math.floor(GRID / 2)
local DijkstraFrom

local function Coarse(f)
    local c = f.ccost
    if c then return c end
    local cost = f.cost
    c = {}
    for cy = 0, CG - 1 do
        for cx = 0, CG - 1 do
            local i0 = cy * 2 * GRID + cx * 2
            c[cy * CG + cx] = (cost[i0] + cost[i0 + 1] + cost[i0 + GRID] + cost[i0 + GRID + 1]) / 4
        end
    end
    f.ccost = c
    return c
end

local CNEIGH = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 }, { 1, 1, 1.414 }, { 1, -1, 1.414 }, { -1, 1, 1.414 }, { -1, -1, 1.414 } }

-- the cheapest cost from a cell to every cell (or until `goal` is reached): dist[cell], prev[cell]
local NDX = { 1, -1, 0, 0, 1, 1, -1, -1 }
local NDY = { 0, 0, 1, -1, 1, -1, 1, -1 }
local NW = { 1, 1, 1, 1, 1.414, 1.414, 1.414, 1.414 }

local function Dijkstra(f, start, goal)
    local c = Coarse(f)
    local tf = f.ctime
    if not tf then                                   -- the time factor of a cell: its cost on walkable ground, a slope is a little slower than level ground
        tf = {}
        for idx, v in pairs(c) do tf[idx] = v <= 1.05 and v or 1.6 end
        f.ctime = tf
    end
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
    while hn > 0 do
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
                if nx >= 0 and ny >= 0 and nx < CG and ny < CG then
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

-- costs from a point to a list of points: how many times longer than the straight line over open ground the cheapest way is (1 or more)
function T.RatiosFrom(f, x, y, targets)
    local _, _, dist = Dijkstra(f, CoarseCell(x, y))                  -- the time of the way, not the cost that steers it
    local out = {}
    local sc = CoarseCell(x, y)
    local sx, sy = sc % CG, math.floor(sc / CG)
    for key, p in pairs(targets) do
        local tc = CoarseCell(p[1], p[2])
        local tx, ty = tc % CG, math.floor(tc / CG)
        local straight = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2)
        local d = dist[tc]
        out[key] = (d and straight >= 1.5) and math.max(d / straight, 0.5) or 1
    end
    return out
end

-- the cheapest way between two points over the coarse ground, as waypoints every few cells (0 to 1 on the zone map); nil when there is none
function T.CoarsePath(f, x1, y1, x2, y2)
    local a, b = CoarseCell(x1, y1), CoarseCell(x2, y2)
    if a == b then return { { x2, y2 } }, 1 end
    local dist, prev = Dijkstra(f, a, b)
    if not dist[b] then return nil end
    local cells, i = {}, b
    while i and i ~= a do cells[#cells + 1] = i; i = prev[i] end
    local pts = {}
    for k = #cells, 1, -1 do
        if (#cells - k) % 3 == 2 or k == 1 then
            pts[#pts + 1] = { (cells[k] % CG + 0.5) / CG, (math.floor(cells[k] / CG) + 0.5) / CG }
        end
    end
    pts[#pts] = { x2, y2 }
    return pts, dist[b]
end

-- the cheapest way between two points: the fine ground first (a short way), the coarse ground when that is too much to search
function T.FindPath(f, x1, y1, x2, y2)
    local pts, ratio = FineSearch(f, x1, y1, x2, y2)
    if pts then return pts, ratio end
    return T.CoarsePath(f, x1, y1, x2, y2)
end

-- how far a spot is from ground a player can walk on, in cost: the cheapest way from any open or road cell (cost 1 or less) to every cell. A spot a few
-- cells up a slope is a short climb from the road; one behind a ridge or a cliff is not worth the trip.
function T.Reach(f)
    if f.reach then return f.reach end
    local c = Coarse(f)
    local sources = {}
    for idx, v in pairs(c) do if v <= 1.05 then sources[#sources + 1] = idx end end
    local dist = DijkstraFrom(f, sources)
    f.reach = dist
    return dist
end

-- the cost field of the zone that is on a map (the other way round from T.Field(zone id)): zones with a map reading, found by name
local zoneOfMap
function T.FieldForMap(map)
    if not zoneOfMap then
        zoneOfMap = {}
        for zone in pairs(D.terrainPrior or {}) do
            local m = FG.MapIDForZone and FG:MapIDForZone(zone)
            if m then zoneOfMap[m] = zone end
        end
    end
    local zone = zoneOfMap[map]
    return zone and T.Field(zone) or nil
end
