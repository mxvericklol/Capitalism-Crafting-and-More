def patch(path, pairs):
    s = open(path, encoding='utf8', newline='').read()
    nl = '\r\n' if '\r\n' in s else '\n'
    s = s.replace('\r\n', '\n')
    for a, b in pairs:
        assert a in s, (path, a[:70])
        s = s.replace(a, b, 1)
    open(path, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))


COARSE = '''
---------------------------------------------------------------------------
-- The coarse ground: one cell for 2 x 2 of the fine ones (125 x 125). Cheap enough to search a whole zone from one point (a Dijkstra), which is
-- how a zone with one way through it gets true walking distances (the way round the ridges, not the straight line through them).
---------------------------------------------------------------------------
local CG = math.floor(GRID / 2)

local function Coarse(f)
    local c = f.ccost
    if c then return c end
    local cost = f.cost
    c = {}
    for cy = 0, CG - 1 do
        for cx = 0, CG - 1 do
            local i0 = cy * 2 * GRID + cx * 2
            c[cy * CG + cx] = (cost[i0] + cost[i0 + 1] + cost[i0 + GRID] + cost[i0 + GRID + 1]) / 4
        end
    end
    f.ccost = c
    return c
end

local CNEIGH = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 }, { 1, 1, 1.414 }, { 1, -1, 1.414 }, { -1, 1, 1.414 }, { -1, -1, 1.414 } }

-- the cheapest cost from a cell to every cell (or until `goal` is reached): dist[cell], prev[cell]
local function Dijkstra(f, start, goal)
    local c = Coarse(f)
    local dist, prev, done = { [start] = 0 }, {}, {}
    local hk, hv, hn = { 0 }, { start }, 1
    while hn > 0 do
        local k, idx = hk[1], hv[1]
        hk[1], hv[1] = hk[hn], hv[hn]
        hk[hn], hv[hn] = nil, nil
        hn = hn - 1
        local i = 1
        while true do
            local l, r, m = i * 2, i * 2 + 1, i
            if l <= hn and hk[l] < hk[m] then m = l end
            if r <= hn and hk[r] < hk[m] then m = r end
            if m == i then break end
            hk[m], hk[i], hv[m], hv[i] = hk[i], hk[m], hv[i], hv[m]
            i = m
        end
        if not done[idx] then
            done[idx] = true
            if idx == goal then break end
            local cx, cy = idx % CG, math.floor(idx / CG)
            local base = c[idx]
            for _, nb in ipairs(CNEIGH) do
                local nx, ny = cx + nb[1], cy + nb[2]
                if nx >= 0 and ny >= 0 and nx < CG and ny < CG then
                    local ni = ny * CG + nx
                    if not done[ni] then
                        local ng = k + nb[3] * (base + c[ni]) / 2
                        local old = dist[ni]
                        if not old or ng < old then
                            dist[ni], prev[ni] = ng, idx
                            hn = hn + 1
                            local j = hn
                            hk[j], hv[j] = ng, ni
                            while j > 1 do
                                local p = math.floor(j / 2)
                                if hk[p] <= hk[j] then break end
                                hk[p], hk[j], hv[p], hv[j] = hk[j], hk[p], hv[j], hv[p]
                                j = p
                            end
                        end
                    end
                end
            end
        end
    end
    return dist, prev
end

local function CoarseCell(x, y)
    return math.max(0, math.min(CG - 1, math.floor(y * CG))) * CG + math.max(0, math.min(CG - 1, math.floor(x * CG)))
end
T.CoarseCell = CoarseCell

-- costs from a point to a list of points: how many times longer than the straight line over open ground the cheapest way is (1 or more)
function T.RatiosFrom(f, x, y, targets)
    local dist = Dijkstra(f, CoarseCell(x, y))
    local out = {}
    local sc = CoarseCell(x, y)
    local sx, sy = sc % CG, math.floor(sc / CG)
    for key, p in pairs(targets) do
        local tc = CoarseCell(p[1], p[2])
        local tx, ty = tc % CG, math.floor(tc / CG)
        local straight = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2)
        local d = dist[tc]
        out[key] = (d and straight >= 1.5) and math.max(d / straight, 0.5) or 1
    end
    return out
end

-- the cheapest way between two points over the coarse ground, as waypoints every few cells (0 to 1 on the zone map); nil when there is none
function T.CoarsePath(f, x1, y1, x2, y2)
    local a, b = CoarseCell(x1, y1), CoarseCell(x2, y2)
    if a == b then return { { x2, y2 } }, 1 end
    local dist, prev = Dijkstra(f, a, b)
    if not dist[b] then return nil end
    local cells, i = {}, b
    while i and i ~= a do cells[#cells + 1] = i; i = prev[i] end
    local pts = {}
    for k = #cells, 1, -1 do
        if (#cells - k) % 3 == 2 or k == 1 then
            pts[#pts + 1] = { (cells[k] % CG + 0.5) / CG, (math.floor(cells[k] / CG) + 0.5) / CG }
        end
    end
    pts[#pts] = { x2, y2 }
    return pts, dist[b]
end
'''

patch('Capitalism/Terrain.lua', [
    # the fine search gives up sooner, and the coarse one takes over
    ('function T.FindPath(f, x1, y1, x2, y2)\n    local cost = f.cost\n',
     'local function FineSearch(f, x1, y1, x2, y2)\n    local cost = f.cost\n'),
    ('    while hn > 0 and expanded < 40000 do', '    while hn > 0 and expanded < 14000 do'),
    ('-- the cost field of the zone that is on a map (the other way round from T.Field(zone id))',
     COARSE + '''
-- the cheapest way between two points: the fine ground first (a short way), the coarse ground when that is too much to search
function T.FindPath(f, x1, y1, x2, y2)
    local pts, ratio = FineSearch(f, x1, y1, x2, y2)
    if pts then return pts, ratio end
    return T.CoarsePath(f, x1, y1, x2, y2)
end

-- the cost field of the zone that is on a map (the other way round from T.Field(zone id))'''),
])

patch('Capitalism/Farm.lua', [
    # the key of a spawn point
    ('Farm.Unpack = Unpack\n', '''Farm.Unpack = Unpack
local function PointKey(px, py) return math.floor(px * 10 + 0.5) * 1001 + math.floor(py * 10 + 0.5) end
'''),
    # Dist: the true way when the zone has it
    ('    local f = a.field\n    if not f or not a.k or not b.k then return e end\n',
     '''    local f = a.field
    if not f or not a.k or not b.k then return e end
    local ex = f.exact                                            -- a zone with true distances (Farm.SWEEP): the way round the ridges
    if ex and a.pk and b.pk then
        local row = ex[a.pk]
        local m = row and row[b.pk]
        if m then return e * m end
    end
'''),
    # stops carry their point key
    ('                    local s = { x = x, y = y, px = px, py = py, n = share, value = t.value * share, work = t.work * share * Farm.DOWNTIME, types = { [t.name] = share },\n                                k = stopKey, field = field }',
     '                    local s = { x = x, y = y, px = px, py = py, n = share, value = t.value * share, work = t.work * share * Farm.DOWNTIME, types = { [t.name] = share },\n                                k = stopKey, field = field, pk = p }'),
    ('                 flight = true, keep = true, label = p.name, role = role }',
     '                 flight = true, keep = true, label = p.name, role = role, pk = PointKey(p.px, p.py) }'),
    ('local function Tour(stops, sweep)', '''-- True walking distances for a zone (Farm.SWEEP): from every spawn point (and the two flight masters) the cheapest way over the ground to every other,
-- kept as how many times longer than the straight line it is. Done a few points at a time (Yield) while the routes are built.
local function Exact(zone, list, Yield)
    local cfg = Farm.SWEEP[zone]
    if not (cfg and FG.Terrain and FG.Terrain.RatiosFrom) then return end
    local f = FG.Terrain.Field(zone)
    if not f.exact then
        f.exact = {}
        -- every point a route can use: all the spawn points of the zone, and the flight masters
        local all = { [PointKey(cfg.start.px, cfg.start.py)] = { cfg.start.px / 100, cfg.start.py / 100 },
                      [PointKey(cfg.finish.px, cfg.finish.py)] = { cfg.finish.px / 100, cfg.finish.py / 100 } }
        for _, p in ipairs(FG.Terrain.SpawnPoints(zone) or {}) do all[PointKey(p[1], p[2])] = { p[1] / 100, p[2] / 100 } end
        f.universe = all
    end
    for _, s in ipairs(list) do
        if s.pk and not f.exact[s.pk] then
            f.exact[s.pk] = FG.Terrain.RatiosFrom(f, s.px / 100, s.py / 100, f.universe)
            if Yield then Yield() end
        end
    end
end

local function Tour(stops, sweep)'''),
    # in Build: prepare the true distances of a sweep zone
    ('            local best\n            -- the best few kinds of target together',
     '''            local best
            if Farm.SWEEP[z] then
                local ends = { SweepEnds(z, ZoneYards(z)) }
                local everything = MakeStops(z, ts) or {}
                for _, e in ipairs(ends) do everything[#everything + 1] = e end
                Exact(z, everything, Yield)
            end
            -- the best few kinds of target together'''),
])
print("patched exact")
