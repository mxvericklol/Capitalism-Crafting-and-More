p = 'Capitalism/FarmRun.lua'
s = open(p, encoding='utf8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')

i = s.index('function Run.MapRefresh()')
j = s.index('local function HookMap()')

NEW = r'''-- A smooth curve through the points of a way (canvas pixels): Catmull-Rom between the points, then a point every few pixels. The ends stay where they are.
local function Smooth(pts, step)
    -- drop points that sit on top of each other
    local p = { pts[1] }
    for k = 2, #pts do
        local a = p[#p]
        if (pts[k][1] - a[1]) ^ 2 + (pts[k][2] - a[2]) ^ 2 >= (step * 0.6) ^ 2 or k == #pts then p[#p + 1] = pts[k] end
    end
    if #p < 3 then return p end
    local out = { p[1] }
    for k = 1, #p - 1 do
        local p0, p1, p2, p3 = p[math.max(k - 1, 1)], p[k], p[k + 1], p[math.min(k + 2, #p)]
        local len = math.sqrt((p2[1] - p1[1]) ^ 2 + (p2[2] - p1[2]) ^ 2)
        local n = math.max(1, math.floor(len / step + 0.5))
        for q = 1, n do
            local t = q / n
            local t2, t3 = t * t, t * t * t
            out[#out + 1] = {
                0.5 * (2 * p1[1] + (-p0[1] + p2[1]) * t + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2 + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3),
                0.5 * (2 * p1[2] + (-p0[2] + p2[2]) * t + (2 * p0[2] - 5 * p1[2] + 4 * p2[2] - p3[2]) * t2 + (-p0[2] + 3 * p1[2] - 3 * p2[2] + p3[2]) * t3),
            }
        end
    end
    return out
end

local function Segment(list, n, f, layer)
    local l = list[n]
    if not l then
        l = f:CreateLine(nil, "OVERLAY", nil, layer)
        list[n] = l
    end
    return l
end

function Run.MapRefresh()
    local route = MAP.route
    if not (route and route.order and WorldMapFrame and WorldMapFrame:IsShown()) then HideMap() return end
    local zy = FG.Farm.ZoneYards(route.zone)
    local ox, oy, sx, sy = FG:MapFrame(zy and zy.map)           -- where the zone sits on the canvas (OpenMap's stitched map: anywhere)
    if not ox then HideMap() return end
    local f = Overlay()
    if not f then return end
    f:SetFrameLevel(FG:MapOverlayLevel(f:GetParent(), 40))       -- (OpenMap raises its art when the view changes)
    local w, h = f:GetWidth(), f:GetHeight()
    if not w or w <= 0 then return end
    -- the stops in the order they are walked: the running route's (it may start elsewhere), else the route's own
    local order = (state and state.route == route and state.stops) or route.order
    local n = #order
    -- the colour and the icon of a spot: the kind of node that is worth the most there
    local color, iconOf = {}, {}
    for i, t in ipairs(route.types) do
        color[t.name] = PALETTE[(i - 1) % #PALETTE + 1]
        iconOf[t.name] = t.icon
    end
    local current = state and state.route == route and state.idx or 0
    local ratio = UIParent:GetEffectiveScale() / math.max(f:GetEffectiveScale(), 0.01)
    local pending = false
    MAP.budget = debugprofilestop() + 12                       -- ms of path finding this pass; the rest follows in the next one
    -- the line: every leg's way, joined, smoothed, drawn as short line pieces (a dark one under a light one)
    local segN = 0
    local function Draw(pts)
        if #pts < 2 then return end
        local sm = Smooth(pts, 5 * ratio)
        for k = 1, #sm - 1 do
            if segN >= 2500 then return end
            segN = segN + 1
            local a, b = sm[k], sm[k + 1]
            local u = Segment(MAP.under, segN, f, 0)
            u:SetThickness(5.5 * ratio)
            u:SetColorTexture(0.05, 0.04, 0.02, 0.75)
            u:SetStartPoint("TOPLEFT", f, a[1], -a[2])
            u:SetEndPoint("TOPLEFT", f, b[1], -b[2])
            u:Show()
            local l = Segment(MAP.lines, segN, f, 1)
            l:SetThickness(3 * ratio)
            l:SetColorTexture(1, 0.82, 0.25, 0.97)
            l:SetStartPoint("TOPLEFT", f, a[1], -a[2])
            l:SetEndPoint("TOPLEFT", f, b[1], -b[2])
            l:Show()
        end
    end
    local strand = {}
    local function Flush()
        if #strand > 1 then Draw(strand) end
        strand = {}
    end
    for i, s in ipairs(order) do
        local nxt = order[i % n + 1]
        if s.flight and nxt.flight then
            Flush()                                              -- the way back of a sweep is a flight: no line
        else
            local pts = LegPath(route, i, s, nxt)
            if not pts then
                pending = true
                pts = { { s.px / 100, s.py / 100 }, { nxt.px / 100, nxt.py / 100 } }
            end
            if #strand == 0 then strand[1] = { (ox + s.px / 100 * sx) * w, (oy + s.py / 100 * sy) * h } end
            for k = 1, #pts do
                strand[#strand + 1] = { (ox + pts[k][1] * sx) * w, (oy + pts[k][2] * sy) * h }
            end
        end
    end
    Flush()
    for k = segN + 1, math.max(#MAP.lines, #MAP.under) do
        if MAP.lines[k] then MAP.lines[k]:Hide() end
        if MAP.under[k] then MAP.under[k]:Hide() end
    end
    -- the stops: an icon with a ring, and the step number above it ("Start Here" over the first step)
    local num = 0
    for i, s in ipairs(order) do
        local pin = MAP.pins[i]
        if not pin then
            pin = { icon = f:CreateTexture(nil, "OVERLAY", nil, 2), ring = f:CreateTexture(nil, "OVERLAY", nil, 3), text = f:CreateFontString(nil, "OVERLAY") }
            pin.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
            pin.ring:SetTexture(RING_TEX)
            pin.text:SetJustifyH("CENTER")
            MAP.pins[i] = pin
        end
        local best, bv
        for name, c in pairs(s.types) do
            if not bv or c > bv then best, bv = name, c end
        end
        local size = (i == current) and 20 or 13
        local col = (best and color[best]) or PALETTE[1]
        pin.icon:SetSize((size - 3) * ratio, (size - 3) * ratio)
        pin.ring:SetSize(size * ratio, size * ratio)
        pin.icon:ClearAllPoints(); pin.ring:ClearAllPoints()
        pin.icon:SetPoint("CENTER", f, "TOPLEFT", (ox + s.px / 100 * sx) * w, -(oy + s.py / 100 * sy) * h)
        pin.ring:SetPoint("CENTER", pin.icon, "CENTER", 0, 0)
        local ic = best and iconOf[best]
        pin.icon:SetTexture(s.flight and "Interface\\Icons\\Ability_Druid_FlightForm" or (ic and FG:ItemIcon(ic)) or "Interface\\Icons\\INV_Misc_QuestionMark")
        if i == current then pin.ring:SetVertexColor(1, 0.9, 0.3) else pin.ring:SetVertexColor(col[1], col[2], col[3]) end
        pin.icon:Show(); pin.ring:Show()
        -- the label: a flight master starts or ends a sweep; every other stop is a numbered step
        local label
        if s.flight then
            label = (s.role == "start") and "|cffffd24dStart Here|r" or "|cffffd24dFinish|r"
        else
            num = num + 1
            label = (i == 1) and ("|cffffd24dStart Here|r\n" .. num) or tostring(num)
        end
        pin.text:SetFont(FG.M and FG.M.FONT or "Fonts\\FRIZQT__.TTF", (i == 1 or s.flight) and 12 * ratio or 11 * ratio, "OUTLINE")
        pin.text:SetText(label)
        pin.text:ClearAllPoints()
        pin.text:SetPoint("BOTTOM", pin.icon, "TOP", 0, (size * 0.5 + 1) * ratio)
        pin.text:SetTextColor(1, 1, 1)
        pin.text:Show()
    end
    if pending then C_Timer.After(0.05, Run.MapRefresh) end
    for i = n + 1, #MAP.pins do MAP.pins[i].icon:Hide(); MAP.pins[i].ring:Hide(); MAP.pins[i].text:Hide() end
end

'''
s = s[:i] + NEW + s[j:]

# the pools and the hide
s = s.replace("local MAP = { lines = {}, pins = {}, dots = {}, legs = {} }", "local MAP = { lines = {}, under = {}, pins = {}, dots = {}, legs = {} }", 1)
a = "local function HideMap()\n    for _, d in ipairs(MAP.dots) do d:Hide() end\n    for _, l in ipairs(MAP.lines) do l:Hide() end\n    for _, p in ipairs(MAP.pins) do p.icon:Hide(); p.ring:Hide() end\nend"
assert a in s, "hidemap"
s = s.replace(a, "local function HideMap()\n    for _, d in ipairs(MAP.dots) do d:Hide() end\n    for _, l in ipairs(MAP.lines) do l:Hide() end\n    for _, l in ipairs(MAP.under) do l:Hide() end\n    for _, p in ipairs(MAP.pins) do p.icon:Hide(); p.ring:Hide(); if p.text then p.text:Hide() end end\nend", 1)

# preview state
a = "function Run.ShowOnMap(route, open)\n    route = route and FG.Farm.Materialize(route)\n    if not (route and route.order) then return end\n    MAP.route = route\n"
assert a in s, "show"
s = s.replace(a, "function Run.ShowOnMap(route, open, preview)\n    route = route and FG.Farm.Materialize(route)\n    if not (route and route.order) then return end\n    MAP.route = route\n    MAP.preview = preview and true or false                 -- a preview from the Gather page (it can be stopped there); a running route is not one\n", 1)
a = "function Run.ClearMap()\n    MAP.route = nil\n    HideMap()\nend"
assert a in s, "clear"
s = s.replace(a, '''function Run.ClearMap()
    MAP.route = nil
    MAP.preview = false
    HideMap()
end

-- is this route (or any route, when none is given) being previewed on the map; and stop the preview (a running route stays on the map)
function Run.IsPreviewing(route)
    return MAP.preview and MAP.route ~= nil and (route == nil or MAP.route == route) or false
end

function Run.StopPreview()
    if not MAP.preview then return end
    MAP.preview = false
    if not state then Run.ClearMap() end
end''', 1)
open(p, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))

# ---------------------------------------------------------------- Gather: the button
g = 'Capitalism/Modern/Gather.lua'
t = open(g, encoding='utf8', newline='').read()
gnl = '\r\n' if '\r\n' in t else '\n'
t = t.replace('\r\n', '\n')
a = '''    d.map:SetScript("OnClick", function()
        local r = P.selected
        if r and FG.FarmRun and FG.FarmRun.ShowOnMap then FG.FarmRun.ShowOnMap(r, true)
        elseif r and FG.ShowZonesOnMap then FG:ShowZonesOnMap({ r.zone }, r.types[1] and r.types[1].name or "Route") end
    end)'''
assert a in t, "gather click"
t = t.replace(a, '''    -- the button previews the selected route on the map, and while it is on the map it stops the preview
    function P.PreviewLabel()
        local run = FG.FarmRun
        local on = run and run.IsPreviewing and P.selected and run.IsPreviewing(P.selected)
        d.map:SetLabel(on and "Stop Preview" or "Preview route")
    end
    d.map:SetScript("OnClick", function()
        local r = P.selected
        local run = FG.FarmRun
        if r and run and run.IsPreviewing and run.IsPreviewing(r) then
            run.StopPreview()
        elseif r and run and run.ShowOnMap then run.ShowOnMap(r, true, true)
        elseif r and FG.ShowZonesOnMap then FG:ShowZonesOnMap({ r.zone }, r.types[1] and r.types[1].name or "Route") end
        P.PreviewLabel()
    end)
    d.map:HookScript("OnShow", function() P.PreviewLabel() end)''', 1)
a = "    function P.Select(route)\n        P.selected = route\n"
assert a in t, "select"
t = t.replace(a, a + "        if P.PreviewLabel then P.PreviewLabel() end\n", 1)
open(g, 'w', encoding='utf8', newline='').write(t.replace('\n', gnl))
print('patched')
