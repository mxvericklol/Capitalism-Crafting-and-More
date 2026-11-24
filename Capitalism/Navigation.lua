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
    local px, py = me:GetXY()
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
    local facing = GetPlayerFacing()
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

-- seconds to walk (or ride) that far
function FG.NavSeconds(yards)
    local speed = 7
    if IsMounted and IsMounted() then speed = ((UnitLevel and UnitLevel("player") or 1) >= 60) and 14 or 11 end
    return yards * 1.4 / speed                      -- 1.4: the way round cliffs and walls is longer than the straight line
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
        local px, py = pos:GetXY()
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
