import sys
BS = chr(92)


def patch(path, pairs):
    s = open(path, encoding='utf8', newline='').read()
    nl = '\r\n' if '\r\n' in s else '\n'
    s = s.replace('\r\n', '\n')
    for a, b in pairs:
        assert a in s, (path, a[:70])
        s = s.replace(a, b, 1)
    open(path, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))


# ---------------------------------------------------------------- Farm.lua
patch('Capitalism/Farm.lua', [
    # config
    ('Farm.STOP_RADIUS = 25\n',
     '''Farm.STOP_RADIUS = 25
-- A zone with one way through it (Mount Hyjal) is a sweep, not a loop: it starts at a flight master at the bottom, works up through the zone and
-- ends at the flight master at the top, and the way back is the flight. start / finish are flight masters of the zone (percent of its map).
Farm.SWEEP = {
    [616] = { start = { name = "Bluebell", px = 55.0, py = 82.8 }, finish = { name = "Fayran Elthas", px = 68.6, py = 44.0 } },
}
Farm.FLIGHT_SPEED, Farm.FLIGHT_LOAD = 32, 12                             -- yards a second on a taxi, and the seconds to board and land
'''),
    # Dist: the flight between the two masters costs no walking
    ('''local function Dist(a, b)
    local e = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
''', '''local function Dist(a, b)
    if a.flight and b.flight then return 0 end                      -- the flight back from the end of a sweep to its start: no walking
    local e = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
'''),
    # the end points of a sweep
    ('local stopKey = 0\n', '''local stopKey = 0

-- the two flight masters of a sweep as stops with nothing to gather
local function SweepEnds(zone, zy)
    local cfg = Farm.SWEEP[zone]
    if not (cfg and zy) then return nil end
    local field = FG.Terrain and FG.Terrain.Field(zone) or nil
    local function Make(p, role)
        stopKey = stopKey + 1
        return { x = p.px / 100 * zy.w, y = p.py / 100 * zy.h, px = p.px, py = p.py, n = 0, value = 0, work = 0, types = {}, k = stopKey, field = field,
                 flight = true, keep = true, label = p.name, role = role }
    end
    local a, b = Make(cfg.start, "start"), Make(cfg.finish, "finish")
    local yards = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
    a.backSeconds = yards / Farm.FLIGHT_SPEED + Farm.FLIGHT_LOAD
    b.backSeconds = a.backSeconds
    return a, b
end
'''),
    # Tour: a sweep keeps its first and last stop where they are
    ('local function Tour(stops)\n    local n = #stops\n    if n <= 2 then return stops end\n    local order, used = {}, {}\n    local cur = 1\n    for i = 2, n do if stops[i].x < stops[cur].x then cur = i end end\n    for _ = 1, n do\n',
     '''local function Tour(stops, sweep)
    local n = #stops
    if n <= 2 then return stops end
    local order, used = {}, {}
    local cur = 1
    local last
    if sweep then
        -- start at the first flight master, end at the second: the others are visited in between
        for i, s in ipairs(stops) do
            if s.role == "start" then cur = i elseif s.role == "finish" then last = i; used[i] = true end
        end
    else
        for i = 2, n do if stops[i].x < stops[cur].x then cur = i end end
    end
    for _ = 1, (last and n - 1 or n) do
'''),
    ('        if not best then break end\n        cur = best\n    end\n    local start = debugprofilestop',
     '        if not best then break end\n        cur = best\n    end\n    if last then order[#order + 1] = stops[last] end\n    local start = debugprofilestop'),
    ('                local c, e = order[j], order[j % n + 1]\n                if a ~= e then',
     '                local c, e = order[j], order[j % n + 1]\n                if a ~= e and not (sweep and j == n) then               -- (the flight back is not an edge to move)'),
    # Hop: a leg between two stops in seconds
    ('-- the numbers of a lap over `order`\n', '''-- seconds from one stop to the next: the flight back of a sweep takes what it takes, the rest is a walk or a ride
local function Hop(a, b, mountSpeed)
    if a.flight and b.flight then return a.backSeconds or 60 end
    return Leg(Dist(a, b), mountSpeed)
end

-- the numbers of a lap over `order`
'''),
    ('        travel = travel + Leg(d, mountSpeed)\n        value = value + order[i].value\n',
     '        travel = travel + Hop(order[i], order[i % n + 1], mountSpeed)\n        value = value + order[i].value\n'),
    # Prune
    ('    local function Leg2(i, j) return Leg(Dist(order[i], order[j]), mount) end',
     '    local function Leg2(i, j) return Hop(order[i], order[j], mount) end'),
    ('        return order[i].value / math.max(saved + order[i].work, 0.1)\n',
     '        if order[i].keep then return math.huge end                  -- the flight masters of a sweep stay\n        return order[i].value / math.max(saved + order[i].work, 0.1)\n'),
    # Absorb
    ('        out[#out + 1] = { x = s2.x, y = s2.y, px = s2.px, py = s2.py, n = s2.n, value = s2.value, work = s2.work, types = types, k = s2.k, field = s2.field }\n',
     '        out[#out + 1] = { x = s2.x, y = s2.y, px = s2.px, py = s2.py, n = s2.n, value = s2.value, work = s2.work, types = types, k = s2.k, field = s2.field,\n                          flight = s2.flight, keep = s2.keep, label = s2.label, role = s2.role, backSeconds = s2.backSeconds }\n'),
    ('                    local d = math.sqrt((a.x - r.x) ^ 2 + (a.y - r.y) ^ 2) + math.sqrt((r.x - b.x) ^ 2 + (r.y - b.y) ^ 2) - math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)\n                    if not bd or d < bd then bi, bd = i, d end',
     '                    local d = math.sqrt((a.x - r.x) ^ 2 + (a.y - r.y) ^ 2) + math.sqrt((r.x - b.x) ^ 2 + (r.y - b.y) ^ 2) - math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)\n                    if not (a.flight and b.flight) and (not bd or d < bd) then bi, bd = i, d end'),
    ('                    local detour = Leg(Dist(a, r), mount) + Leg(Dist(r, b), mount) - Leg(Dist(a, b), mount)',
     '                    local detour = Hop(a, r, mount) + Hop(r, b, mount) - Hop(a, b, mount)'),
    # RouteFor
    ('local function RouteFor(kind, zone, chosen, stopsList, mount, restStops, rest)\n    local order = Tour(stopsList)\n',
     '''local function RouteFor(kind, zone, chosen, stopsList, mount, restStops, rest)
    local sweep = Farm.SWEEP[zone]
    local sa, sb
    if sweep then
        sa, sb = SweepEnds(zone, ZoneYards(zone))
        if sa then
            local withEnds = { sa, sb }
            for _, s in ipairs(stopsList) do withEnds[#withEnds + 1] = s end
            stopsList = withEnds
        else
            sweep = nil
        end
    end
    local order = Tour(stopsList, sweep ~= nil)
'''),
    ('    ev.kind, ev.zone, ev.order, ev.respawn = kind, zone, order, respawn\n    ev.stops = #order\n',
     '    ev.kind, ev.zone, ev.order, ev.respawn = kind, zone, order, respawn\n    ev.sweep = sweep ~= nil or nil\n    ev.stops = #order - (sweep and 2 or 0)\n'),
    # Build: one variant for a sweep zone
    ('                    if #stops >= 24 then                                  -- a small zone is one loop: no regions to choose from',
     '                    if #stops >= 24 and not Farm.SWEEP[z] then            -- a small zone is one loop (a sweep is one whole way through): no regions to choose from'),
])

# ---------------------------------------------------------------- Terrain.lua: steeper ground costs
patch('Capitalism/Terrain.lua', [
    ('local PRIOR_COST = { A = 1.0, B = 2.2, C = 4.5, D = 8.0, E = 0.55 }',
     'local PRIOR_COST = { A = 1.0, B = 3.0, C = 10.0, D = 40.0, E = 0.55 }       -- the ridges are close to walls: a path goes round them unless there is no way round'),
])

# ---------------------------------------------------------------- FarmRun.lua
patch('Capitalism/FarmRun.lua', [
    # Rotate: a sweep is walked from its start
    ('local function Rotate(route)\n    local order = route.order\n    local n = #order\n',
     '''local function Rotate(route)
    local order = route.order
    local n = #order
    if route.sweep then                                -- a sweep starts at its first flight master and ends at the last: no turning it round
        local out = {}
        for i, s in ipairs(order) do
            s.got, s.lastGot, s.arrived = nil, nil, nil
            out[i] = s
        end
        local east, south = Relative(route, out[1])
        return out, east and math.sqrt(east * east + south * south) or nil
    end
'''),
    # the stops that are flight masters: nothing to gather, move on when you are there
    ('            if stop.arrived then\n                local inCombat = UnitAffectingCombat and UnitAffectingCombat("player")\n',
     '            if stop.arrived and stop.flight then\n                if now - stop.arrived > 1.5 then Advance() end           -- a flight master: nothing to gather here\n            elseif stop.arrived then\n                local inCombat = UnitAffectingCombat and UnitAffectingCombat("player")\n'),
    ('            f.next:SetText(("Stop %d of %d"):format(s.idx, #s.stops))\n            local what = ""\n',
     '''            f.next:SetText(("Stop %d of %d"):format(s.idx, #s.stops))
            local what = ""
            if stop.flight then
                f.next:SetText(stop.role == "start" and (s.laps > 0 and ("Fly back to " .. stop.label) or ("Start at " .. stop.label)) or ("Finish at " .. stop.label))
                what = stop.role == "start" and "flight master" or "flight master: take the flight back"
            end
'''),
    # the map: the flight back is not a line, and a flight master has its own icon
    ('        local nxt = order[i % n + 1]\n        local pts = LegPath(route, i, s, nxt)\n',
     '        local nxt = order[i % n + 1]\n        local flightLeg = s.flight and nxt.flight\n        local pts = (not flightLeg) and LegPath(route, i, s, nxt) or nil\n'),
    ('        if not pts then\n            pending = true\n            pts = { { s.px / 100, s.py / 100 }, { nxt.px / 100, nxt.py / 100 } }\n        end\n        local carry = 0\n        for k = 1, #pts - 1 do',
     '        if not pts and not flightLeg then\n            pending = true\n            pts = { { s.px / 100, s.py / 100 }, { nxt.px / 100, nxt.py / 100 } }\n        end\n        local carry = 0\n        for k = 1, (pts and #pts or 1) - 1 do'),
    ('        local ic = best and iconOf[best]\n        pin.icon:SetTexture(ic and FG:ItemIcon(ic) or "Interface' + BS * 2 + 'Icons' + BS * 2 + 'INV_Misc_QuestionMark")',
     '        local ic = best and iconOf[best]\n        pin.icon:SetTexture(s.flight and "Interface' + BS * 2 + 'Icons' + BS * 2 + 'Ability_Druid_FlightForm" or (ic and FG:ItemIcon(ic)) or "Interface' + BS * 2 + 'Icons' + BS * 2 + 'INV_Misc_QuestionMark")'),
])
print("patched")

patch('Capitalism/Farm.lua', [
    ('                if (o.x - r.x) ^ 2 + (o.y - r.y) ^ 2 <= Farm.STOP_RADIUS ^ 2 then merged = o break end',
     '                if not o.flight and (o.x - r.x) ^ 2 + (o.y - r.y) ^ 2 <= Farm.STOP_RADIUS ^ 2 then merged = o break end'),
])
print("patched 2")
