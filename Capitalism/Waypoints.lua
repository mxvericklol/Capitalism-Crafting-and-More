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
        pcall(function()
            if FG.tomtomUid and TomTom.RemoveWaypoint then TomTom:RemoveWaypoint(FG.tomtomUid) end
            FG.tomtomUid = TomTom:AddWaypoint(mapID, x / 100, y / 100, { title = title or "Capitalism!", persistent = false, minimap = true, world = true })
        end)
        done = true
    end
    return done
end

-- Spots from the QuestieDB addon when it is installed (optional): its NPC database is the same kind of data, built and corrected by
-- the Questie team, and it covers many NPCs we have no coordinates for (drop mobs, quest givers...). We only read it through its
-- public API at run time; nothing of it is copied into this addon.
-- returns { { zoneId, 0, x, y }, ... } (x, y in percent of the zone map), or nil
function FG:QuestieSpots(npcId)
    local db = rawget(_G, "NpcDB")
    if not (db and db.spawns) then return nil end
    local ok, spawns = pcall(db.spawns, npcId)
    if not (ok and type(spawns) == "table") then return nil end
    local out = {}
    for zone, list in pairs(spawns) do
        if type(list) == "table" and #list > 0 then
            local sx, sy, n = 0, 0, 0
            for _, p in ipairs(list) do
                if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) then sx, sy, n = sx + p[1], sy + p[2], n + 1 end
            end
            if n > 0 then out[#out + 1] = { zone, 0, math.floor(sx / n * 10 + 0.5) / 10, math.floor(sy / n * 10 + 0.5) / 10 } end
        end
    end
    return #out > 0 and out or nil
end

-- the known spots of an NPC as { mapID, zoneName, x, y }, the one nearest the player (same continent first) first.
-- Our own data comes first; QuestieDB fills in the NPCs we do not have.
function FG:NPCSpots(npcId)
    local list = {}
    local source = D.npcSpots and D.npcSpots[npcId]
    if not (source and #source > 0) then source = self:QuestieSpots(npcId) or {} end
    for _, sp in ipairs(source) do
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
    if self.NavSet then self:NavSet({ map = s.mapID, x = s.x, y = s.y, name = name or "NPC", zone = s.zone }) end    -- the GPS arrow follows it
    if ok then
        self:Print(("Waypoint set: %s in %s (%.1f, %.1f)."):format(name or "NPC", s.zone or "?", s.x, s.y))
    else
        self:Print(("%s is in %s at about %.1f, %.1f (this client could not place a waypoint)."):format(name or "NPC", s.zone or "?", s.x, s.y))
    end
    if #spots > 1 then self:Print(("(%s has %d spots: the nearest one was used.)"):format(name or "NPC", #spots)) end
    return true
end
