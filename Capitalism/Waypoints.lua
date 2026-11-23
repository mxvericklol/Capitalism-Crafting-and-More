-- Capitalism!: map waypoints for NPCs (vendors that sell a recipe, trainers, quest givers).
-- Coordinates come from Data_NPCs.lua (Wowhead): D.npcSpots[npcId] = { { zoneId, uiMapId, x, y }, ... } with x and y in percent of
-- the zone map. The map is found by zone NAME in this client (FG:MapIDForZone), because Wowhead's map ids are not guaranteed to be
-- the ones this client uses; the id Wowhead gives is only used when its name matches.
local ADDON, FG = ...
local D = FG.Data

-- the continent map a map belongs to (or the map itself)
local function ContinentOf(mapID)
    local guard = 0
    while mapID and guard < 8 do
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if not (ok and info) then return nil end
        if Enum and Enum.UIMapType and info.mapType == Enum.UIMapType.Continent then return info.mapID end
        mapID = info.parentMapID
        guard = guard + 1
    end
    return nil
end

FG.ContinentOf = ContinentOf
local function PlayerMap()
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then return id end
    end
end

FG.PlayerMapID = PlayerMap

-- places the game's map waypoint (and TomTom's arrow when TomTom is installed); true on success
function FG:SetWaypoint(mapID, x, y, title)
    if not (mapID and x and y) then return false end
    local done = false
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local can = true
        if C_Map.CanSetUserWaypointOnMap then
            local ok, v = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
            can = ok and v
        end
        if can then
            local ok = pcall(function()
                C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x / 100, y / 100))
                if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
            end)
            done = ok
        end
    end
    if TomTom and TomTom.AddWaypoint then
        pcall(function() TomTom:AddWaypoint(mapID, x / 100, y / 100, { title = title or "Capitalism!", persistent = false, minimap = true, world = true }) end)
        done = true
    end
    return done
end

-- the known spots of an NPC as { mapID, zoneName, x, y }, the one nearest the player (same continent first) first
function FG:NPCSpots(npcId)
    local list = {}
    for _, sp in ipairs(D.npcSpots and D.npcSpots[npcId] or {}) do
        local mapID, name = self:MapIDForZone(sp[1])
        if not mapID and sp[2] and sp[2] > 0 then mapID = sp[2] end       -- Wowhead's own map id when the name did not match
        if mapID then list[#list + 1] = { mapID = mapID, zone = name or self:ZoneName(sp[1]), x = sp[3], y = sp[4] } end
    end
    local here = ContinentOf(PlayerMap())
    table.sort(list, function(a, b)
        local ac, bc = ContinentOf(a.mapID) == here, ContinentOf(b.mapID) == here
        if ac ~= bc then return ac end
        return false
    end)
    return list
end

-- "Show Location" for an NPC: opens the map on the nearest of its spots and puts a waypoint on it. Returns false when we have no
-- coordinates (the caller falls back to showing the zone).
function FG:ShowNPC(npcId, name)
    local spots = self:NPCSpots(npcId)
    local s = spots[1]
    if not s then return false end
    local ok = self:SetWaypoint(s.mapID, s.x, s.y, name)
    self:OpenMap(s.mapID)
    if ok then
        self:Print(("Waypoint set: %s in %s (%.1f, %.1f)."):format(name or "NPC", s.zone or "?", s.x, s.y))
    else
        self:Print(("%s is in %s at about %.1f, %.1f (this client could not place a waypoint)."):format(name or "NPC", s.zone or "?", s.x, s.y))
    end
    if #spots > 1 then self:Print(("(%s has %d spots: the nearest one was used.)"):format(name or "NPC", #spots)) end
    return true
end
