def patch(path, pairs):
    s = open(path, encoding='utf8', newline='').read()
    nl = '\r\n' if '\r\n' in s else '\n'
    s = s.replace('\r\n', '\n')
    for a, b in pairs:
        assert a in s, (path, a[:70])
        s = s.replace(a, b, 1)
    open(path, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))


patch('Capitalism/Terrain.lua', [
    ('local fields = {}\n-- the cost field of a zone (zone id)', '''---------------------------------------------------------------------------
-- The zone itself. A zone's map is a rectangle, and the art round the zone (its neighbours, mountains, the sea) is on it too. A route must stay in
-- its own zone: the game's continent map says which zone is at a point, so every cell of the zone's rectangle is asked once (a 63 x 63 sample,
-- kept in the saved variables) and the cells that are another zone's cost almost nothing to be ruled out.
---------------------------------------------------------------------------
local OUT_COST = 3000
local MASK_N = 63
local masks = {}

local function ContinentMap(map)
    if not (C_Map and C_Map.GetMapInfo) then return nil end
    local info = C_Map.GetMapInfo(map)
    local guard = 0
    while info and guard < 10 do
        if info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Continent) then return info.mapID end
        if not info.parentMapID or info.parentMapID == 0 then return nil end
        info = C_Map.GetMapInfo(info.parentMapID)
        guard = guard + 1
    end
end

-- { n = 63, cells = { [j * 63 + i] = 1 inside the zone / 0 outside } } for a zone's map, or nil when the game cannot say
function T.ZoneMask(map)
    if not map then return nil end
    local m = masks[map]
    if m ~= nil then return m or nil end
    local saved = FG.db and FG.db.zoneMasks and FG.db.zoneMasks[map]
    if saved and #saved == MASK_N * MASK_N then
        local cells = {}
        for i = 1, #saved do cells[i - 1] = saved:byte(i) == 49 and 1 or 0 end
        m = { n = MASK_N, cells = cells }
        masks[map] = m
        return m
    end
    local cont = ContinentMap(map)
    if not (cont and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and C_Map.GetMapInfoAtPosition and CreateVector2D) then
        masks[map] = false
        return nil
    end
    local raw, inside = {}, 0
    for j = 0, MASK_N - 1 do
        for i = 0, MASK_N - 1 do
            local x, y = (i + 0.5) / MASK_N, (j + 0.5) / MASK_N
            local v = 0
            local ok, inst, world = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
            if ok and world then
                local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, inst, world, cont)
                if ok2 and pos then
                    local px, py = pos:GetXY()
                    local ok3, info = pcall(C_Map.GetMapInfoAtPosition, cont, px, py)
                    if ok3 and info and info.mapID then
                        if info.mapID == map then v = 1
                        else
                            local ci = C_Map.GetMapInfo(info.mapID)
                            if ci and ci.parentMapID == map then v = 1 end         -- a part of this zone
                        end
                    end
                end
            end
            raw[j * MASK_N + i] = v
            inside = inside + v
        end
    end
    if inside < MASK_N * MASK_N * 0.08 then              -- the game could not place the zone: no mask
        masks[map] = false
        return nil
    end
    -- a cell next to the zone is the zone's (the edge of a sample is rough, and spots stand right on the border)
    local cells, out = {}, {}
    for j = 0, MASK_N - 1 do
        for i = 0, MASK_N - 1 do
            local v = raw[j * MASK_N + i]
            if v == 0 then
                for dj = -1, 1 do
                    for di = -1, 1 do
                        local a, b = i + di, j + dj
                        if a >= 0 and b >= 0 and a < MASK_N and b < MASK_N and raw[b * MASK_N + a] == 1 then v = 1 end
                    end
                end
            end
            cells[j * MASK_N + i] = v
            out[#out + 1] = v == 1 and "1" or "0"
        end
    end
    m = { n = MASK_N, cells = cells }
    masks[map] = m
    if FG.db then
        FG.db.zoneMasks = FG.db.zoneMasks or {}
        FG.db.zoneMasks[map] = table.concat(out)
    end
    return m
end

local fields = {}
-- the cost field of a zone (zone id)'''),
    ('''    if z then
        local function Apply(cells)''', '''    -- ground that is another zone's: nearly impossible to be on, so no way of a route runs through it
    local mask = map and T.ZoneMask(map)
    if mask then
        local N = mask.n
        for cy = 0, GRID - 1 do
            local my = math.floor(cy * N / GRID)
            for cx = 0, GRID - 1 do
                if mask.cells[my * N + math.floor(cx * N / GRID)] == 0 then cost[cy * GRID + cx] = OUT_COST end
            end
        end
    end
    if z then
        local function Apply(cells)'''),
    ('    f = { zone = zone, map = map, cost = cost, own = own, pairs = {}, prior = prior and true or false }',
     '    f = { zone = zone, map = map, cost = cost, own = own, pairs = {}, prior = (prior and true or false) or (mask ~= nil), masked = mask ~= nil }'),
    # the time of a way: a wall or another zone is not a slope
    ('        for idx, v in pairs(c) do tf[idx] = v <= 1.05 and v or 1.6 end',
     '        for idx, v in pairs(c) do tf[idx] = (v <= 1.05 and v) or (v >= 1000 and 40) or 1.6 end'),
])

patch('Capitalism/Core.lua', [
    ('    elseif msg == "dir export" then\n', '''    elseif msg == "mask" then
        -- how much of each zone's map is the zone itself (the game's continent map decides)
        local out = {}
        for zone in pairs(FG.Data.terrainPrior or {}) do
            local map = FG:MapIDForZone(zone)
            local m = map and FG.Terrain.ZoneMask(map)
            if m then
                local n = 0
                for i = 0, m.n * m.n - 1 do n = n + m.cells[i] end
                out[#out + 1] = ("%s %d%%"):format(FG:ZoneName(zone), math.floor(n * 100 / (m.n * m.n)))
            else
                out[#out + 1] = (FG:ZoneName(zone) or tostring(zone)) .. " none"
            end
        end
        table.sort(out)
        FG.db.maskDebug = table.concat(out, "; ")
        FG:Print("Zone masks: " .. FG.db.maskDebug:sub(1, 240) .. " ... (written to the saved variables)")
    elseif msg == "dir export" then
'''),
])
print('ok')
