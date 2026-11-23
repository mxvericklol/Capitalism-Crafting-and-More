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
