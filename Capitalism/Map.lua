-- Capitalism!: open the world map at a zone / dungeon
local ADDON, FG = ...
local L = FG.L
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
    -- the data names zones in English; on a client in another language the maps carry translated names. Each English name is
    -- linked to its map through the zone's area id (C_Map.GetAreaInfo gives the area's name in the client's language).
    if C_Map.GetAreaInfo then
        for z, english in pairs(D.zones or {}) do
            local key = english:lower()
            if not mapIndex[key] then
                local ok, here = pcall(C_Map.GetAreaInfo, z)
                local e = ok and type(here) == "string" and mapIndex[here:lower()]
                if e then mapIndex[key] = e end
            end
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
        self:Print((L["Showing %s on the map%s."]):format(name, what and (" (" .. what .. ")") or ""))
        return true
    end
    self:Print((L["The map for %s could not be opened."]):format(name or "that location"))
    return false
end

-- Opens the map at the first of the given zones that has a map. Returns true on success.
function FG:ShowZonesOnMap(zones, what)
    if self.ClearMapHighlight then self:ClearMapHighlight() end
    if not zones or #zones == 0 then
        self:Print(L["No location is known"] .. (what and (L[" for "] .. what) or "") .. ".")
        return false
    end
    local firstName
    for _, z in ipairs(zones) do
        local id, name = self:MapIDForZone(z)
        firstName = firstName or name
        if id and self:OpenMap(id) then
            self:Print((L["Showing %s on the map%s."]):format(name, what and (" (" .. what .. ")") or ""))
            return true
        end
    end
    self:Print((L["The map for %s could not be opened (this client has no map with that name)."]):format(firstName or "that location"))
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

---------------------------------------------------------------------------
-- A highlight on the world map: a circle around each area of the given spots (spots closer than GAP percent of the map are one area), with
-- a label. Used by "Show on map" for lockpicking: the boxes of a zone are often in one or two camps. It stays while the map shows that zone
-- and goes when the map is closed or another place is shown.
---------------------------------------------------------------------------
local HL = { rings = {}, fills = {}, labels = {} }
local RING_TEX = "Interface\\AddOns\\Capitalism\\Modern\\ring.tga"
local FILL_TEX = "Interface\\AddOns\\Capitalism\\Modern\\circle.tga"
local GAP, PAD, MIN_R = 8, 1.5, 2.5          -- percent of the zone map

-- the areas of spots (x, y in percent): single-link groups, each { cx, cy, pts }
local function Areas(spots)
    local pts = {}
    for i = 2, #spots - 1, 2 do pts[#pts + 1] = { spots[i], spots[i + 1] } end
    local group, areas = {}, {}
    for i = 1, #pts do
        if not group[i] then
            local a = { i }
            group[i] = a
            local k = 1
            while k <= #a do
                local p = pts[a[k]]
                for j = 1, #pts do
                    if not group[j] and (pts[j][1] - p[1]) ^ 2 + (pts[j][2] - p[2]) ^ 2 <= GAP * GAP then
                        group[j] = a; a[#a + 1] = j
                    end
                end
                k = k + 1
            end
            local list = {}
            for _, j in ipairs(a) do list[#list + 1] = pts[j] end
            areas[#areas + 1] = list
        end
    end
    return areas
end

local function HideHighlight()
    for _, t in ipairs(HL.rings) do t:Hide() end
    for _, t in ipairs(HL.fills) do t:Hide() end
    for _, t in ipairs(HL.labels) do t:Hide() end
end

function FG:MapHighlightRefresh()
    local cur = HL.cur
    if not (cur and WorldMapFrame and WorldMapFrame:IsShown()) then HideHighlight() return end
    local ox, oy, sx, sy = self:MapFrame(cur.map)
    if not ox then HideHighlight() return end
    local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas() or (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child)
    if not canvas then return end
    local f = HL.frame
    if not f then
        f = CreateFrame("Frame", nil, canvas)
        f:SetAllPoints(canvas)
        HL.frame = f
    end
    f:SetFrameLevel(self:MapOverlayLevel(canvas, 35))
    local w, h = f:GetWidth(), f:GetHeight()
    if not w or w <= 0 then return end
    local ratio = UIParent:GetEffectiveScale() / math.max(f:GetEffectiveScale(), 0.01)
    local function Px(x, y) return (ox + x / 100 * sx) * w, (oy + y / 100 * sy) * h end
    local n = 0
    for _, area in ipairs(cur.areas) do
        -- the circle: centred on the middle of the area's spots, out to the farthest one (canvas pixels, so it is round on the map)
        local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
        for _, p in ipairs(area) do
            local px, py = Px(p[1], p[2])
            x0, y0, x1, y1 = math.min(x0, px), math.min(y0, py), math.max(x1, px), math.max(y1, py)
        end
        local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        local unit = math.abs(sx * w) / 100              -- canvas pixels per percent of the zone's width
        local r = 0
        for _, p in ipairs(area) do
            local px, py = Px(p[1], p[2])
            r = math.max(r, math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2))
        end
        r = math.max(r + PAD * unit, MIN_R * unit)
        n = n + 1
        local fill = HL.fills[n]
        if not fill then
            fill = f:CreateTexture(nil, "OVERLAY", nil, 0)
            fill:SetTexture(FILL_TEX)
            HL.fills[n] = fill
        end
        fill:SetSize(2 * r, 2 * r)
        fill:SetVertexColor(1, 0.82, 0.25, 0.12)
        fill:ClearAllPoints(); fill:SetPoint("CENTER", f, "TOPLEFT", cx, -cy); fill:Show()
        local ring = HL.rings[n]
        if not ring then
            ring = f:CreateTexture(nil, "OVERLAY", nil, 1)
            ring:SetTexture(RING_TEX)
            HL.rings[n] = ring
        end
        ring:SetSize(2 * r, 2 * r)
        ring:SetVertexColor(1, 0.82, 0.25, 0.95)
        ring:ClearAllPoints(); ring:SetPoint("CENTER", f, "TOPLEFT", cx, -cy); ring:Show()
        local label = HL.labels[n]
        if not label then
            label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            label:SetShadowOffset(1, -1)
            HL.labels[n] = label
        end
        label:SetScale(ratio)
        label:SetText(cur.label .. (#area > 1 and ("  (" .. #area .. L[" spots)"]) or ""))
        label:ClearAllPoints(); label:SetPoint("BOTTOM", f, "TOPLEFT", cx / ratio, (-cy + r) / ratio + 2)
        label:Show()
    end
    for k = n + 1, #HL.rings do HL.rings[k]:Hide(); HL.fills[k]:Hide(); HL.labels[k]:Hide() end
end

local function HookHighlight()
    if HL.hooked or not WorldMapFrame then return end
    HL.hooked = true
    local function Later() C_Timer.After(0.05, function() FG:MapHighlightRefresh() end) end
    FG:WatchMapView(function() FG:MapHighlightRefresh() end)
    if WorldMapFrame.HookScript then
        pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnHide", function() HL.cur = nil; HideHighlight() end)
    end
    if hooksecurefunc and WorldMapFrame.OnMapChanged then pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", Later) end
end

function FG:ClearMapHighlight()
    HL.cur = nil
    HideHighlight()
end

-- Opens the map at zone (an AreaTable id) and circles the areas of spots ({ total, x1, y1, ... } in percent, as in Data_Spawns).
function FG:ShowAreaOnMap(zone, spots, label)
    local id, name = self:MapIDForZone(zone)
    if not (id and self:OpenMap(id)) then
        return self:ShowZonesOnMap({ zone }, label)
    end
    HL.cur = nil; HideHighlight()
    if spots and #spots >= 3 then
        HL.cur = { map = id, areas = Areas(spots), label = label or "" }
        HookHighlight()
        C_Timer.After(0.05, function() FG:MapHighlightRefresh() end)
    end
    self:Print((L["Showing %s on the map%s."]):format(name, label and (" (" .. label .. ", circled)") or ""))
    return true
end
