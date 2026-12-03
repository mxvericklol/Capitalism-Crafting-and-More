-- Capitalism!: travel legs. How to get from where you are to a destination: walk, take a ship, zeppelin or ferry between docks, or fly
-- between flight points you have discovered - whichever is quickest. The planner is a shortest-path search over a small graph: you,
-- the destination, the docks and towers (Data_Transport.lua) and your discovered flight points, with walking links between any two
-- points on the same continent. The plan is made again every second from where you are, so it follows you onto a ship or a
-- flight without any bookkeeping.
--
-- Times are estimates: walking or riding at the speeds of Navigation.lua (your mount and your flights are measured in the game), 5 minutes
-- for a ship or zeppelin (waiting and sailing). Which flight points connect directly is not known to the addon, so flight points you have
-- discovered on the same continent are treated as connected (a flight's path is taken as a quarter longer than the straight line): the
-- flight map of the game is the final word. Nobody walks across the sea: an island (Teldrassil, Zephras Isle) is only left by boat or flight.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local HOP_SECONDS = { ship = 330, zeppelin = 300, ferry = 150 }
-- A straight line on the map is not a walk: cliffs, walls and water make the real way longer (about 40 percent on average, a lot more in
-- the mountains), so walking takes longer than the map says. And the best way is not only the quickest: a flight can be left alone while
-- you do something else, a walk cannot, so a flight counts as shorter than it is and a walk as longer. The times shown are the estimates of
-- the real time; the bias only decides which way is chosen.
local WALK_BIAS = 1.3
local FLY_BIAS = 0.7
local DOCK_NAMES = { ship = "boat", zeppelin = "zeppelin", ferry = "ferry" }

---------------------------------------------------------------------------
-- Discovered flight points (the game only lists them when the flight map is open, so they are remembered)
---------------------------------------------------------------------------
local function CharKey() return (UnitGUID and UnitGUID("player")) or "player" end

local function Norm(name)
    name = (name or ""):lower():gsub(",.*$", ""):gsub(" city$", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^the ", "")
    return name
end

-- Is the flight point of this place (the data's name) one you have discovered (the flight map's names)? The two often differ a little:
-- "Feathermoon" for Feathermoon Stronghold, "Refuge Pointe" for Refuge Point, "Grom'gol" for Grom'gol Base Camp, "Crossroads" for The
-- Crossroads. So a name that is the start of the other counts as the same place.
local function IsKnown(known, place)
    local n = Norm(place)
    if known[n] then return true end
    for k in pairs(known) do
        local a, b = Norm(k), n
        if #a > #b then a, b = b, a end
        if #a >= 4 and b:sub(1, #a) == a then return true end
    end
    return false
end
FG.FlightKnownMatch = IsKnown                                  -- (for tests)

local function KnownFlights(create)
    local db = FG.db
    if not db then return nil end
    if create then db.flightKnown = db.flightKnown or {} end
    local t = db.flightKnown and db.flightKnown[CharKey()]
    if not t and create then
        t = {}
        db.flightKnown[CharKey()] = t
    end
    return t
end

local function ScanTaxi()
    local known = KnownFlights(true)
    if not known then return end
    local n = 0
    local maps = { 1414, 1415 }                               -- Kalimdor and the Eastern Kingdoms; other ids are tried too
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and id then maps[#maps + 1] = id end
    end
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        for _, map in ipairs(maps) do
            local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, map)
            if ok and type(nodes) == "table" then
                for _, node in ipairs(nodes) do
                    local state = node.state
                    -- Enum.FlightPathState: 0 current, 1 reachable, 2 unreachable (not discovered)
                    if node.name and (state == 0 or state == 1) then known[Norm(node.name)] = true; n = n + 1 end
                end
            end
        end
    end
    if n == 0 and NumTaxiNodes and TaxiNodeName and TaxiNodeGetType then       -- the older flight map interface
        for i = 1, NumTaxiNodes() do
            local kind = TaxiNodeGetType(i)
            if kind == "CURRENT" or kind == "REACHABLE" then known[Norm(TaxiNodeName(i))] = true end
        end
    end
    FG.routeNodes = nil
end

local ev = CreateFrame("Frame")
for _, name in ipairs({ "TAXIMAP_OPENED" }) do pcall(ev.RegisterEvent, ev, name) end
ev:SetScript("OnEvent", function() C_Timer.After(0.2, ScanTaxi) end)

function FG:KnownFlightCount()
    local k = KnownFlights(false)
    local n = 0
    for _ in pairs(k or {}) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- The graph
---------------------------------------------------------------------------
local function Faction() return UnitFactionGroup and UnitFactionGroup("player") end

local function Allowed(who)
    local f = Faction()
    return who == "B" or (who == "A" and f == "Alliance") or (who == "H" and f == "Horde") or f == nil
end

-- Islands: the maps you cannot walk off (by name, as this client names them). A map is on an island when it, or a map it is part of, is one.
local ISLAND_NAMES = { ["teldrassil"] = "teldrassil", ["darnassus"] = "teldrassil", ["rut'theran village"] = "teldrassil",
                       ["zephras isle"] = "zephras" }
local islandOf = {}
local function Island(map)
    if not map then return "main" end
    local v = islandOf[map]
    if v then return v end
    v = "main"
    local id, guard = map, 0
    while id and guard < 8 and C_Map and C_Map.GetMapInfo do
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if not (ok and info) then break end
        local isl = info.name and ISLAND_NAMES[info.name:lower()]
        if isl then v = isl break end
        if Enum and Enum.UIMapType and info.mapType == Enum.UIMapType.Continent then break end
        id = info.parentMapID
        guard = guard + 1
    end
    islandOf[map] = v
    return v
end
FG.MapIsland = Island

-- nodes with their position on their continent's map, in yards (built once, rebuilt when the flight points or faction change)
local function BuildNodes()
    if FG.routeNodes then return FG.routeNodes end
    local nodes = {}
    local function Add(n)
        local map = FG:MapIDForName(n.mapName)
        if not map then return end
        local cont, ex, sy = FG:NavPoint(map, n.x / 100, n.y / 100)
        if not cont then return end
        n.map, n.cont, n.ex, n.sy = map, cont, ex, sy
        n.island = Island(map)
        n.index = #nodes + 1
        nodes[#nodes + 1] = n
    end
    local byId = {}
    for _, d in ipairs(D.docks or {}) do
        if Allowed(d[8]) then
            local n = { kind = d[7], id = d[1], from = d[2], to = d[3], mapName = d[4], x = d[5], y = d[6], label = d[2] }
            Add(n)
            if n.index then byId[d[1]] = n end
        end
    end
    -- the dock a ship arrives at: the reverse route's dock, else any dock of that place
    for _, n in pairs(byId) do
        local arrive
        for _, m in pairs(byId) do
            if m.from == n.to and m.to == n.from then arrive = m break end
        end
        if not arrive then
            for _, m in pairs(byId) do
                if m.from == n.to then arrive = m break end
            end
        end
        n.arrive = arrive
    end
    local known = KnownFlights(false)
    if known and next(known) then
        for _, f in ipairs(D.flights or {}) do
            if Allowed(f[6]) and IsKnown(known, f[2]) then
                Add({ kind = "flight", master = f[1], label = f[2], mapName = f[3], x = f[4], y = f[5] })
            end
        end
    end
    FG.routeNodes = nodes
    return nodes
end

function FG:RouteGraphReset() self.routeNodes = nil end

local function Dist(a, b) return math.sqrt((a.ex - b.ex) ^ 2 + (a.sy - b.sy) ^ 2) end


-- legs from `from` ({ map, x01, y01 } position of the player) to `dest` ({ map, x, y percent, name }), or nil
-- each leg: { kind = "walk"|"ship"|"zeppelin"|"ferry"|"fly", node (where the leg starts or goes), text, secs }
function FG:PlanTravel(dest)
    if not (dest and dest.map and C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local pmap = C_Map.GetBestMapForUnit("player")
    local ppos = pmap and C_Map.GetPlayerMapPosition(pmap, "player")
    if not ppos then return nil end
    local px, py = FG.Plain(ppos:GetXY())
    if not (px and py) then return nil end
    local pc, pex, psy = self:NavPoint(pmap, px, py)
    local tc, tex, tsy = self:NavPoint(dest.map, dest.x / 100, dest.y / 100)
    if not (pc and tc) then return nil end
    local S = { kind = "start", cont = pc, ex = pex, sy = psy, label = "you", island = Island(pmap) }
    local T = { kind = "dest", cont = tc, ex = tex, sy = tsy, label = dest.name or L["the destination"], map = dest.map, x = dest.x, y = dest.y,
                island = Island(dest.map) }
    local nodes = BuildNodes()
    local all = { S, T }
    for _, n in ipairs(nodes) do all[#all + 1] = n end
    local N = #all
    local speed = self:TravelSpeed()

    -- the cost of going from node a to node b, and how (nil if there is no link)
    -- returns the cost used to choose, how, and the estimated seconds
    local function Edge(a, b)
        if a.kind == "start" or a.kind == "dest" or a.kind == "flight" or a.kind == "ship" or a.kind == "zeppelin" or a.kind == "ferry" then
            -- riding a ship or zeppelin (a dock to its arrival dock)
            if HOP_SECONDS[a.kind] and a.arrive == b then return HOP_SECONDS[a.kind] * FLY_BIAS, a.kind, HOP_SECONDS[a.kind] end
            if a.kind == "flight" and b.kind == "flight" and a.cont == b.cont and a ~= b then
                local secs = FG:TaxiSeconds(Dist(a, b))
                return secs * FLY_BIAS, "fly", secs
            end
        end
        if a.cont == b.cont and a ~= b and (a.island or "main") == (b.island or "main") then
            local secs = Dist(a, b) * FG.WALK_DETOUR / speed
            return secs * WALK_BIAS, "walk", secs
        end
        return nil
    end

    -- Dijkstra (the graph is small)
    local dist, prev, via, done, real = {}, {}, {}, {}, {}
    for i = 1, N do dist[i] = math.huge end
    dist[1], real[1] = 0, 0
    for _ = 1, N do
        local u, best = nil, math.huge
        for i = 1, N do
            if not done[i] and dist[i] < best then u, best = i, dist[i] end
        end
        if not u then break end
        done[u] = true
        if u == 2 then break end
        for v = 1, N do
            if not done[v] then
                local cost, how, secs = Edge(all[u], all[v])
                if cost and dist[u] + cost < dist[v] then
                    dist[v], prev[v], via[v], real[v] = dist[u] + cost, u, how, real[u] + secs
                end
            end
        end
    end
    if dist[2] == math.huge then return nil end

    local path = {}
    local v = 2
    while v and v ~= 1 do
        table.insert(path, 1, { node = all[v], how = via[v], from = all[prev[v]], secs = real[v] - real[prev[v]] })
        v = prev[v]
    end
    -- the legs, as short instructions: walking to a flight master or a dock and then using it is one leg ("Fly from Ironforge to
    -- Southshore", "Take the boat from Southshore to Auberdine"), and the arrow points at the flight master or the dock
    local legs = {}
    local i = 1
    while i <= #path do
        local p = path[i]
        local n, nextp = p.node, path[i + 1]
        if p.how == "walk" and n.kind == "flight" and nextp and nextp.how == "fly" then
            legs[#legs + 1] = { kind = "fly", target = n, secs = p.secs + nextp.secs, toLabel = nextp.node.label,
                text = (L["Fly from %s to %s"]):format(n.label, nextp.node.label) }
            i = i + 2
        elseif p.how == "walk" and HOP_SECONDS[n.kind] and nextp and nextp.how == n.kind then
            legs[#legs + 1] = { kind = n.kind, target = n, secs = p.secs + nextp.secs, toLabel = n.to,
                text = (L["Take the %s from %s to %s"]):format(DOCK_NAMES[n.kind], n.from, n.to) }
            i = i + 2
        elseif p.how == "walk" then
            legs[#legs + 1] = { kind = "walk", target = n, secs = p.secs, text = n.kind == "dest" and (L["Walk to "] .. n.label) or (L["Walk to "] .. n.label) }
            i = i + 1
        elseif p.how == "fly" then                                   -- already at the flight master
            legs[#legs + 1] = { kind = "fly", target = p.from, secs = p.secs, toLabel = n.label,
                text = (L["Fly from %s to %s"]):format(p.from.label, n.label) }
            i = i + 1
        elseif HOP_SECONDS[p.how] then                               -- already at the dock
            legs[#legs + 1] = { kind = p.how, target = p.from, secs = p.secs, toLabel = p.from.to,
                text = (L["Take the %s from %s to %s"]):format(DOCK_NAMES[p.how], p.from.from, p.from.to) }
            i = i + 1
        else
            i = i + 1
        end
    end
    local total = real[2]
    -- the place you are at when the last walk to the destination starts (where a flight or a boat lets you off, or where you stand)
    local last = path[#path]
    -- walking straight there is not worth a "route": report it as a plain walk
    return legs, total, last and last.from
end
