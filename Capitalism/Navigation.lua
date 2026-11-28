-- Capitalism!: navigation. Where a destination is relative to you (yards, direction), for the GPS arrow of the route assistant
-- (Banner.lua), and a hint for how to cross to another continent.
--
-- A destination is { map = uiMapId, x, y (percent of the zone map), name, zone }. All the maths is done on the map of the continent
-- you are on: your position and the destination's, in yards east and south of you. Everything that can fail in a given client
-- (a missing map API, being in an instance) returns nil and a reason, and the assistant then just shows the waypoint text.
local ADDON, FG = ...

local TWO_PI = 2 * math.pi
local nav = { dest = nil }
FG.Nav = nav

local continentCache = {}
local function Continent(map)
    if not map then return nil end
    if continentCache[map] then return continentCache[map] end
    local c = FG.ContinentOf and FG.ContinentOf(map)
    if c then continentCache[map] = c end
    return c
end

-- width and height of a map in yards (measured from its corners in the world, so it holds whichever way the axes run)
local yardsCache = {}
local function MapYards(map)
    local c = yardsCache[map]
    if c then return c[1], c[2] end
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local function World(u, v)
        local ok, _, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(u, v))
        if ok and pos then return pos:GetXY() end
    end
    local ax, ay = World(0, 0)
    local bx, by = World(1, 0)
    local cx, cy = World(0, 1)
    if not (ax and bx and cx) then return nil end
    local w, h = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2), math.sqrt((cx - ax) ^ 2 + (cy - ay) ^ 2)
    if w <= 0 or h <= 0 then return nil end
    yardsCache[map] = { w, h }
    return w, h
end

FG.MapYards = MapYards                -- (also used by the farming estimates: the size of a zone map in yards)

-- the destination on the map of the continent you are on (cached: it does not move)
local destCache = {}
local function DestOnContinent(dest, cont)
    local key = tostring(dest.map) .. ":" .. dest.x .. ":" .. dest.y .. ":" .. cont
    local c = destCache[key]
    if c then return c[1], c[2] end
    local ok, instance, world = pcall(C_Map.GetWorldPosFromMapPos, dest.map, CreateVector2D(dest.x / 100, dest.y / 100))
    if not (ok and world and C_Map.GetMapPosFromWorldPos) then return nil end
    local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, instance, world, cont)
    if not (ok2 and pos) then return nil end
    local x, y = pos:GetXY()
    destCache[key] = { x, y }
    return x, y
end

-- a point on a map (position 0 to 1) on the map of its continent, in yards from the top left corner: continent, east, south
function FG:NavPoint(map, x01, y01)
    local cont = Continent(map)
    if not (cont and C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local ok, instance, world = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x01, y01))
    if not (ok and world) then return nil end
    local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, instance, world, cont)
    if not (ok2 and pos) then return nil end
    local w, h = MapYards(cont)
    if not w then return nil end
    local x, y = pos:GetXY()
    return cont, x * w, y * h
end

-- yards east and south from you to the destination, or nil and why: "continent" (it is on another continent), "here" (no position
-- for you: an instance, for example), "unknown"
function FG:NavRelative(dest)
    if not (dest and dest.map and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil, "unknown" end
    local mine = Continent(C_Map.GetBestMapForUnit("player"))
    if not mine then return nil, "here" end
    if Continent(dest.map) ~= mine then return nil, "continent" end
    local me = C_Map.GetPlayerMapPosition(mine, "player")
    if not me then return nil, "here" end
    local tx, ty = DestOnContinent(dest, mine)
    if not tx then return nil, "unknown" end
    local w, h = MapYards(mine)
    if not w then return nil, "unknown" end
    local px, py = FG.Plain(me:GetXY())
    if not (px and py) then return nil, "here" end
    return (tx - px) * w, (ty - py) * h
end

-- clockwise angle from where you face to the destination (0 = straight ahead), 0 to 2 pi. GetPlayerFacing is 0 facing north and
-- grows towards the west
function FG.NavTurn(east, south, facing)
    return (math.atan2(east, -south) + facing) % TWO_PI
end

-- The arrow is one calm colour (a green arrowhead with a white outline) and turns smoothly: every frame it eases towards the direction of the target, which
-- is worked out again from where you face right now, so it follows a turn of the camera without steps.
FG.ARROW_COLOR = { 1, 1, 1 }                    -- the colours (white outline, green fill) are in the image: it is not tinted
function FG.ArrowStep(tex, east, south, dt)
    if not east or not GetPlayerFacing then return end
    local facing = FG.Plain(GetPlayerFacing())
    if not facing then return end
    local target = -FG.NavTurn(east, south, facing)             -- SetRotation turns counter-clockwise
    local cur = tex.cur or target
    local diff = (target - cur + math.pi) % (2 * math.pi) - math.pi
    cur = cur + diff * (1 - math.exp(-math.min(dt, 0.1) * 18))
    tex.cur = cur
    tex:SetRotation(cur)
end

-- green straight ahead, gold to the side, red behind (no longer used by the arrows)
function FG.NavColor(turn)
    local off = math.abs((turn + math.pi) % TWO_PI - math.pi) / math.pi
    local a, b, t = { 0.35, 1, 0.35 }, { 1, 0.82, 0.25 }, off * 2
    if off > 0.5 then a, b, t = { 1, 0.82, 0.25 }, { 1, 0.3, 0.25 }, (off - 0.5) * 2 end
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end

---------------------------------------------------------------------------
-- Speeds: one model for the farm routes, the travel planner and the arrow, read from the game where it can be.
--   on foot   the character's own run speed (GetUnitSpeed: a race, a talent, boots or a druid's form make it more than the base 7 yards a
--             second): the speed it runs at most of the time, so a short boost (Sprint, Dash) does not count
--   mounted   only when the character can ride: it has a mount (the mount journal) or has been seen riding. The speed is the one measured on
--             its mount, else the mount speed of its level (160% at 40, 200% at 60). Many characters of that level have no mount yet
--             (mounts cost a lot of gold), so the level alone never makes a character mounted.
--   flight    measured on a flight (the average), else 30 yards a second
---------------------------------------------------------------------------
FG.WALK_SPEED = 7                   -- the base run speed
FG.WALK_DETOUR = 1.3                -- a walk across a continent is longer than the straight line (hills, rivers, walls, roads that bend)
FG.TAXI_SPEED, FG.TAXI_OVERHEAD, FG.TAXI_DETOUR = 30, 20, 1.25   -- a flight: yards a second, seconds to board and land, its path against the straight line

local function SpeedDB()
    if not FG.db then return nil end
    FG.db.speeds = FG.db.speeds or {}
    local sp = FG.db.speeds
    sp.mount = sp.mount or {}
    sp.run = sp.run or {}
    return sp
end

local function CharKey() return (UnitGUID and UnitGUID("player")) or "player" end

-- the mount speed of a level (the riding of the game): 160% at 40, 200% at 60
local function LevelMountSpeed(level)
    if level >= 60 then return FG.WALK_SPEED * 2 end
    if level >= 40 then return FG.WALK_SPEED * 1.6 end
    return nil
end

-- does the character have a mount it can use? (the mount journal; read again when a mount is learned)
local hasMount
function FG:HasMount()
    if hasMount ~= nil then return hasMount end
    local J = C_MountJournal
    if not (J and J.GetMountIDs and J.GetMountInfoByID) then return nil end           -- (nil: the game cannot say)
    local found = false
    local ok = pcall(function()
        for _, id in ipairs(J.GetMountIDs()) do
            local info = { J.GetMountInfoByID(id) }
            if info[11] and info[5] then found = true break end                       -- collected, and usable by this character
        end
    end)
    if not ok then return nil end
    hasMount = found
    return found
end
do
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "NEW_MOUNT_ADDED", "COMPANION_LEARNED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function() hasMount = nil end)
end

-- the character's run speed on foot (yards a second)
function FG:RunSpeed()
    local sp = SpeedDB()
    local h = sp and sp.run[CharKey()]
    if h then
        local best, bt, total = nil, 0, 0
        for k, t in pairs(h) do
            total = total + t
            if t > bt then best, bt = k, t end
        end
        if best and total >= 20 then return math.max(FG.WALK_SPEED, best / 10) end
    end
    if GetUnitSpeed then
        local _, run = FG.Plain(GetUnitSpeed("player"))
        if run and run >= FG.WALK_SPEED and run < 30 and not (IsMounted and IsMounted()) then return run end
    end
    return FG.WALK_SPEED
end

-- the mount speed of this character (yards a second), or nil when it does not ride. assume = true: as if it had a mount (to plan for one)
function FG:MountSpeedFor(level, assume)
    level = level or (UnitLevel and UnitLevel("player")) or 1
    local sp = SpeedDB()
    local measured = sp and sp.mount[CharKey()]
    if measured then return measured end
    if assume or self:HasMount() then return LevelMountSpeed(level) end
    return nil
end

-- the speed of a journey over land: on a mount when the character rides (a mount is used for anything longer than a few steps), else on foot
function FG:TravelSpeed()
    if IsMounted and IsMounted() and GetUnitSpeed then
        local _, run = FG.Plain(GetUnitSpeed("player"))
        if run and run > FG.WALK_SPEED then return run end
    end
    return self:MountSpeedFor() or self:RunSpeed()
end

-- seconds a flight of that many yards (straight line) takes
function FG:TaxiSeconds(yards)
    local sp = SpeedDB()
    local speed = (sp and sp.taxi) or FG.TAXI_SPEED
    return yards * FG.TAXI_DETOUR / speed + FG.TAXI_OVERHEAD
end

-- The measuring, twice a second. GetUnitSpeed gives the speed you move at now and the speed you would run at (on a mount: the mount's).
--   on a flight: the speed now, averaged over the flight
--   on a mount (on the ground): its run speed, the fastest that held for 3 samples in a row (a buff of a moment does not count)
--   on foot: the run speed, counted in half seconds, so the speed of most of the time wins (kept for the last few hours of play)
do
    local streak, last = 0, nil
    local acc = 0
    local f = CreateFrame("Frame")
    f:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 0.5 then return end
        acc = 0
        local sp = SpeedDB()
        if not (sp and GetUnitSpeed) then return end
        local now, run = FG.Plain(GetUnitSpeed("player"))
        if now == nil or run == nil then return end                -- (secret in combat: nothing is measured then)
        if UnitOnTaxi and UnitOnTaxi("player") then
            if now > 10 and now < 80 then sp.taxi = sp.taxi and (sp.taxi * 0.98 + now * 0.02) or now end
            streak, last = 0, nil
            return
        end
        if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
        if IsSwimming and IsSwimming() then return end
        local key = CharKey()
        if IsMounted and IsMounted() then
            if not (IsFlying and IsFlying()) and run > FG.WALK_SPEED + 0.5 and run < 40 then
                if last and math.abs(run - last) < 0.05 then streak = streak + 1 else streak = 1 end
                last = run
                if streak >= 3 then
                    local old = sp.mount[key]
                    if not old or run > old + 0.05 then sp.mount[key] = math.floor(run * 10 + 0.5) / 10 end
                end
            end
            return
        end
        streak, last = 0, nil
        if run >= FG.WALK_SPEED - 0.05 and run < 30 then
            local h = sp.run[key]
            if not h then h = {}; sp.run[key] = h end
            local k = math.floor(run * 10 + 0.5)
            h[k] = (h[k] or 0) + 0.5
            -- keep it to the recent past: past about 3 hours the counts are halved
            local total = 0
            for _, t in pairs(h) do total = total + t end
            if total > 10800 then for k2, t in pairs(h) do h[k2] = t / 2 end end
        end
    end)
end

-- seconds to walk (or ride) that far in a straight line across the land
function FG.NavSeconds(yards)
    return yards * FG.WALK_DETOUR / FG:TravelSpeed()
end

-- "5 s", "2 min"
function FG.NavDuration(secs)
    secs = math.floor(secs + 0.5)
    if secs < 60 then return secs .. " s" end
    return math.floor(secs / 60 + 0.5) .. " min"
end

---------------------------------------------------------------------------
-- Crossing to another continent: the connections between Eastern Kingdoms and Kalimdor (World of Warcraft: Forever)
---------------------------------------------------------------------------
-- { faction -> { "to Kalimdor", "to the Eastern Kingdoms" } }; neutral: Booty Bay and Ratchet
local CROSSINGS = {
    Alliance = {
        kalimdor = "Take the boat from Menethil Harbor (Wetlands) or Stormwind City to Auberdine (Darkshore).",
        eastern = "Take the boat from Auberdine (Darkshore) to Menethil Harbor (Wetlands) or to Stormwind City.",
    },
    Horde = {
        kalimdor = "Take the zeppelin from Undercity or Grom'gol Base Camp (Stranglethorn Vale) to Orgrimmar.",
        eastern = "Take the zeppelin from Orgrimmar to Undercity or to Grom'gol Base Camp (Stranglethorn Vale).",
    },
}
local NEUTRAL = "The goblin boat connects Booty Bay (Stranglethorn Vale) and Ratchet (The Barrens)."

-- text for getting from where you are to the continent of `destMap`, or nil
function FG:NavTravelHint(destMap)
    local mine = Continent(C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
    local to = Continent(destMap)
    if not (mine and to) or mine == to then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, to)
    local name = ok and info and info.name or "another continent"
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local key = name:lower():find("kalimdor") and "kalimdor" or "eastern"
    local route = CROSSINGS[faction or ""] and CROSSINGS[faction][key]
    return name, route, NEUTRAL
end

---------------------------------------------------------------------------
-- The active destination
---------------------------------------------------------------------------
function FG:NavSet(dest)
    nav.dest = dest
    nav.arrived, nav.arrivedAt, nav.legs, nav.wpKey, nav.planAt = false, nil, nil, nil, nil
    nav.flying = nil
    if self.NavChanged then self:NavChanged() end
end

-- Where the arrow points on a walk inside one zone: the next waypoint of the cheapest way over the ground (Terrain.lua: the zone map's
-- mountains and roads, and what players walked), not straight at the destination. Returns yards east and south of you, or nil (then the
-- arrow points straight).
function FG:NavWaypoint(dest)
    if not (dest and dest.map and dest.x and FG.Terrain and C_Map and C_Map.GetPlayerMapPosition and C_Map.GetBestMapForUnit) then return nil end
    local pmap = C_Map.GetBestMapForUnit("player")
    if pmap ~= dest.map then nav.path = nil return nil end
    local f = FG.Terrain.FieldForMap(dest.map)
    if not (f and f.prior) then return nil end
    local key = dest.map .. ":" .. dest.x .. ":" .. dest.y
    local now = GetTime()
    if nav.pathKey ~= key or not nav.path or now - (nav.pathAt or 0) > 6 then
        local pos = C_Map.GetPlayerMapPosition(pmap, "player")
        if not pos then return nil end
        local px, py = FG.Plain(pos:GetXY())
        if not (px and py) then return nil end
        local ok, pts = pcall(FG.Terrain.FindPath, f, px, py, dest.x / 100, dest.y / 100)
        nav.path, nav.pathI, nav.pathKey, nav.pathAt = (ok and pts) or nil, 1, key, now
    end
    local pts = nav.path
    if not pts then return nil end
    while pts[nav.pathI] do
        local wp = pts[nav.pathI]
        local e, s = FG:NavRelative({ map = dest.map, x = wp[1] * 100, y = wp[2] * 100 })
        if not e then return nil end
        if math.sqrt(e * e + s * s) < 16 and nav.pathI < #pts then nav.pathI = nav.pathI + 1 else return e, s end
    end
    return nil
end

function FG:NavClear()
    local had = nav.dest ~= nil
    nav.dest, nav.arrived, nav.arrivedAt, nav.legs, nav.wpKey, nav.planAt = nil, false, nil, nil, nil, nil
    nav.ae = nil
    nav.flying = nil
    if had and C_Map and C_Map.ClearUserWaypoint then                     -- the game's map pin goes with it
        pcall(C_Map.ClearUserWaypoint)
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, false) end
    end
    if self.NavChanged then self:NavChanged() end
end

function FG:NavActive() return nav.dest ~= nil end
