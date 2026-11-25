import sys
p = sys.argv[1]
s = open(p, encoding='utf8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')
BS = chr(92)


def rep(a, b):
    global s
    assert a in s, a[:60]
    s = s.replace(a, b, 1)


rep('local MAP = { lines = {}, pins = {}, dots = {} }\nlocal DOT_TEX = "Interface' + BS * 2 + 'AddOns' + BS * 2 + 'Capitalism' + BS * 2 + 'Modern' + BS * 2 + 'circle.tga"',
    'local MAP = { lines = {}, pins = {}, dots = {}, legs = {} }\nlocal LINE_TEX = "Interface' + BS * 2 + 'AddOns' + BS * 2 + 'Capitalism' + BS * 2 + 'Modern' + BS * 2 + 'line.tga"')

rep('local function HideMap()\n', '''-- The way between two stops as map fractions (0-1): the cheapest way over the ground when the add-on knows it, else straight. Worked out a few
-- legs at a time (a small time budget per refresh) and kept, so opening the map never stalls.
local function LegPath(route, i, a, b)
    local key = route.zone .. ":" .. i
    local leg = MAP.legs[key]
    if leg and leg.ax == a.px and leg.ay == a.py and leg.bx == b.px and leg.by == b.py then return leg.pts end
    if MAP.budget and debugprofilestop() > MAP.budget then return nil end
    local pts
    if FG.Terrain and FG.Terrain.FindPath and FG.Terrain.Field then
        local ok, p = pcall(FG.Terrain.FindPath, FG.Terrain.Field(route.zone), a.px / 100, a.py / 100, b.px / 100, b.py / 100)
        if ok and p and #p > 1 then pts = p end
    end
    pts = pts or { { a.px / 100, a.py / 100 }, { b.px / 100, b.py / 100 } }
    MAP.legs[key] = { ax = a.px, ay = a.py, bx = b.px, by = b.py, pts = pts }
    return pts
end

local function HideMap()
''')

a = s.index('    local dotN = 0\n    for i, s in ipairs(order) do')
b = s.index('        local pin = MAP.pins[i]')
new = '''    local dotN = 0
    local ratio = UIParent:GetEffectiveScale() / math.max(f:GetEffectiveScale(), 0.01)
    local tile = 14 * ratio                                    -- one piece of the line: a square that holds a bar the full width of it
    local pending = false
    MAP.budget = debugprofilestop() + 12                       -- ms of path finding this pass; the rest follows in the next one
    local function Lay(x1, y1, x2, y2, carry)
        -- lay tiles end to end along one stretch; carry is the distance already covered inside the current tile
        local dx, dy = x2 - x1, y2 - y1
        local len = math.sqrt(dx * dx + dy * dy)
        if len < 0.01 then return carry end
        local ux, uy = dx / len, dy / len
        local angle = math.atan2(-dy, dx)
        local pos = -carry
        while pos + tile <= len + 0.5 do
            if dotN >= 3000 then break end
            dotN = dotN + 1
            local t = MAP.dots[dotN]
            if not t then
                t = f:CreateTexture(nil, "OVERLAY", nil, 1)
                t:SetTexture(LINE_TEX)
                MAP.dots[dotN] = t
            end
            local mid = pos + tile / 2
            t:SetSize(tile, tile)
            t:ClearAllPoints()
            t:SetPoint("CENTER", f, "TOPLEFT", x1 + ux * mid, -(y1 + uy * mid))
            t:SetRotation(angle)
            t:SetVertexColor(1, 0.82, 0.25, 0.95)
            t:Show()
            pos = pos + tile
        end
        return len - pos                                       -- what is left over after the last whole tile
    end
    for i, s in ipairs(order) do
        local nxt = order[i % n + 1]
        local pts = LegPath(route, i, s, nxt)
        if not pts then
            pending = true
            pts = { { s.px / 100, s.py / 100 }, { nxt.px / 100, nxt.py / 100 } }
        end
        local carry = 0
        for k = 1, #pts - 1 do
            carry = Lay(pts[k][1] * w, pts[k][2] * h, pts[k + 1][1] * w, pts[k + 1][2] * h, carry)
        end
'''
s = s[:a] + new + s[b:]
rep('    for i = dotN + 1, #MAP.dots do MAP.dots[i]:Hide() end\n',
    '    for i = dotN + 1, #MAP.dots do MAP.dots[i]:Hide() end\n    if pending then C_Timer.After(0.05, Run.MapRefresh) end\n')
# the question-mark fallback had a single backslash (an invalid escape): fix it
rep('"Interface' + BS + 'Icons' + BS + 'INV_Misc_QuestionMark"', '"Interface' + BS * 2 + 'Icons' + BS * 2 + 'INV_Misc_QuestionMark"')
open(p, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))

g = 'Modern/Gather.lua'
t = open(g, encoding='utf8', newline='').read()
assert '"Show on map"' in t
open(g, 'w', encoding='utf8', newline='').write(t.replace('"Show on map"', '"Preview route"'))
print("patched")
