-- Capitalism!: open the world map at a zone / dungeon
local ADDON, FG = ...
local D = FG.Data

-- Wowhead zone ids are AreaTable ids. The map UI uses uiMapIDs, so we match by name.
local mapIndex

local TYPE_RANK = {}   -- lower is better: zone, then dungeon, then anything else
local function Rank(t)
    if Enum and Enum.UIMapType then
        if t == Enum.UIMapType.Zone then return 1 end
        if t == Enum.UIMapType.Dungeon then return 2 end
        if t == Enum.UIMapType.Continent then return 3 end
    end
    return 4
end

local function BuildMapIndex()
    if mapIndex then return mapIndex end
    mapIndex = {}
    if not (C_Map and C_Map.GetMapInfo) then return mapIndex end
    for id = 1, 3000 do
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if ok and info and info.name and info.name ~= "" then
            local key = info.name:lower()
            local cur = mapIndex[key]
            local rank = Rank(info.mapType)
            if not cur or rank < cur.rank then mapIndex[key] = { id = id, rank = rank } end
        end
    end
    return mapIndex
end

-- the map of a zone or city by its name (as the game names it), or nil
function FG:MapIDForName(name)
    local e = name and BuildMapIndex()[name:lower()]
    return e and e.id or nil
end

function FG:MapIDForZone(zoneId)
    local name = self:ZoneName(zoneId)
    if not name or name:find("^Forever zone #") then return nil, name end
    local e = BuildMapIndex()[name:lower()]
    return e and e.id or nil, name
end

function FG:OpenMap(mapID)
    if OpenWorldMap then
        if pcall(OpenWorldMap, mapID) then return true end
    end
    if WorldMapFrame then
        if ShowUIPanel then pcall(ShowUIPanel, WorldMapFrame) else WorldMapFrame:Show() end
        if WorldMapFrame.SetMapID then
            return (pcall(WorldMapFrame.SetMapID, WorldMapFrame, mapID))
        end
    end
    return false
end

-- same, for a zone given by its name (writ hand-in zones come as names)
function FG:ShowZoneNameOnMap(name, what)
    local e = name and name ~= "" and BuildMapIndex()[name:lower()]
    if e and self:OpenMap(e.id) then
        self:Print(("Showing %s on the map%s."):format(name, what and (" (" .. what .. ")") or ""))
        return true
    end
    self:Print(("The map for %s could not be opened."):format(name or "that location"))
    return false
end

-- Opens the map at the first of the given zones that has a map. Returns true on success.
function FG:ShowZonesOnMap(zones, what)
    if not zones or #zones == 0 then
        self:Print("No location is known" .. (what and (" for " .. what) or "") .. ".")
        return false
    end
    local firstName
    for _, z in ipairs(zones) do
        local id, name = self:MapIDForZone(z)
        firstName = firstName or name
        if id and self:OpenMap(id) then
            self:Print(("Showing %s on the map%s."):format(name, what and (" (" .. what .. ")") or ""))
            return true
        end
    end
    self:Print(("The map for %s could not be opened (this client has no map with that name)."):format(firstName or "that location"))
    return false
end

---------------------------------------------------------------------------
-- The world map with OpenMap (a stitched map you can zoom over the whole world): the canvas then shows more than the zone, and the map's id
-- is that of the zone under the view. Anything drawn on the canvas has to be placed in the canvas's own space: FG:MapFrame gives the
-- way from a zone's 0-1 coordinates to the canvas's (canvas = offset + coordinate * scale), the same on the plain map and on OpenMap's.
---------------------------------------------------------------------------
function FG:MapStitched()
    local api = _G.OpenMapAPI
    return api and api.IsStitched and api.IsStitched() and true or false
end

-- ox, oy, sx, sy for a zone's map on the canvas now showing; nil when that zone is not on it
function FG:MapFrame(zoneMap)
    if not (zoneMap and WorldMapFrame and WorldMapFrame.GetMapID) then return nil end
    local ok, host = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
    if not (ok and host) then return nil end
    if self:MapStitched() then
        local api = _G.OpenMapAPI
        local u0, v0 = api.WorldFromMap(zoneMap, 0, 0)
        local u1, v1 = api.WorldFromMap(zoneMap, 1, 1)
        if not (u0 and u1) then return nil end
        local x0, y0 = api.MapFromWorld(host, u0, v0)
        local x1, y1 = api.MapFromWorld(host, u1, v1)
        if not (x0 and x1) then return nil end
        return x0, y0, x1 - x0, y1 - y0
    end
    if host ~= zoneMap then return nil end
    return 0, 0, 1, 1
end

-- the frame level for what we draw on the canvas: over OpenMap's stitched art when that is up
function FG:MapOverlayLevel(canvas, extra)
    local base = canvas:GetFrameLevel() + extra
    local api = _G.OpenMapAPI
    if self:MapStitched() and api.ArtTopLevel then
        local top = api.ArtTopLevel()
        if top and top + 2 > base then base = top + 2 end
    end
    return math.min(base, 9990)
end

-- called when the map's view changes (zoom, pan, switch between OpenMap's map and the game's): fn is run a moment later, once
local mapWatchers, mapWatchHooked = {}, false
function FG:WatchMapView(fn)
    mapWatchers[#mapWatchers + 1] = fn
    if mapWatchHooked then return end
    local api = _G.OpenMapAPI
    if not (api and api.RegisterCallback) then return end
    mapWatchHooked = true
    local owner = {}
    local pending = false
    local function Fire()
        if pending then return end
        pending = true
        C_Timer.After(0.15, function()
            pending = false
            for _, f in ipairs(mapWatchers) do pcall(f) end
        end)
    end
    pcall(api.RegisterCallback, owner, "OpenMap_ViewChanged", Fire)
    pcall(api.RegisterCallback, owner, "OpenMap_StitchedChanged", Fire)
end
