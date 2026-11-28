def patch(path, pairs):
    s = open(path, encoding='utf8', newline='').read()
    nl = '\r\n' if '\r\n' in s else '\n'
    s = s.replace('\r\n', '\n')
    for a, b in pairs:
        assert a in s, (path, a[:70])
        s = s.replace(a, b, 1)
    open(path, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))


patch('Capitalism/Terrain.lua', [
    ('''-- the cost field of the zone that is on a map (the other way round from T.Field(zone id))''', '''-- Which cells are one piece of ground: the walkable cells (nothing that is another zone's or a wall) joined to their neighbours. A spot in a piece the rest
-- of the zone cannot walk to has no way to it that stays in the zone, so a route leaves it out. comp[cell] = the piece's number.
function T.Components(f)
    if f.comp then return f.comp end
    local c = Coarse(f)
    local comp, label = {}, 0
    for first = 0, CG * CG - 1 do
        if not comp[first] and c[first] and c[first] < 1000 then
            label = label + 1
            local stack, sp = { first }, 1
            comp[first] = label
            while sp > 0 do
                local idx = stack[sp]
                sp = sp - 1
                local cy = math.floor(idx / CG)
                local cx = idx - cy * CG
                for n = 1, 8 do
                    local nx, ny = cx + NDX[n], cy + NDY[n]
                    if nx >= 0 and ny >= 0 and nx < CG and ny < CG then
                        local ni = ny * CG + nx
                        if not comp[ni] and c[ni] < 1000 then
                            comp[ni] = label
                            sp = sp + 1
                            stack[sp] = ni
                        end
                    end
                end
            end
        end
    end
    f.comp = comp
    return comp
end

-- the cost field of the zone that is on a map (the other way round from T.Field(zone id))'''),
])

patch('Capitalism/Farm.lua', [
    ('''        stops = kept
    end
''', '''        stops = kept
        -- only the biggest piece of ground of the zone: a spot the rest cannot walk to without leaving the zone (or crossing a wall) is left out
        if FG.Terrain.Components and #stops > 0 then
            local comp = FG.Terrain.Components(field)
            local sums, count = {}, 0
            for _, s in ipairs(stops) do
                s.comp = comp[FG.Terrain.CoarseCell(s.px / 100, s.py / 100)] or 0
                sums[s.comp] = (sums[s.comp] or 0) + s.value
            end
            local best, bv
            for c2, v in pairs(sums) do
                count = count + 1
                if not bv or v > bv then best, bv = c2, v end
            end
            if count > 1 then
                local kept2 = {}
                for _, s in ipairs(stops) do if s.comp == best then kept2[#kept2 + 1] = s end end
                stops = kept2
            end
        end
    end
'''),
    ("Farm.MODEL = 28", "Farm.MODEL = 29"),
])
print('ok')
