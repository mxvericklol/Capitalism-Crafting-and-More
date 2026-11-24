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
