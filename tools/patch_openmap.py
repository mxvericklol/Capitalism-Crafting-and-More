import sys
p = sys.argv[1]
s = open(p, encoding='utf8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')


def rep(a, b):
    global s
    assert a in s, a[:70]
    s = s.replace(a, b, 1)


# overlay level: above OpenMap's stitched art
rep('    f:SetFrameLevel(canvas:GetFrameLevel() + 40)\n    MAP.frame = f\n    return f\n',
    '    f:SetFrameLevel(FG:MapOverlayLevel(canvas, 40))\n    MAP.frame = f\n    return f\n')
rep('    local f = Overlay()\n    if not f then return end\n    local w, h = f:GetWidth(), f:GetHeight()\n    if not w or w <= 0 then return end\n    local order = route.order',
    '    local f = Overlay()\n    if not f then return end\n    f:SetFrameLevel(FG:MapOverlayLevel(f:GetParent(), 40))       -- (OpenMap raises its art when the view changes)\n    local w, h = f:GetWidth(), f:GetHeight()\n    if not w or w <= 0 then return end\n    local order = route.order')

# zone check: the plain map must be on the zone; OpenMap's stitched map shows it from anywhere
rep('    local ok, mapId = pcall(WorldMapFrame.GetMapID, WorldMapFrame)\n    if not (zy and ok and mapId == zy.map) then HideMap() return end\n',
    '    local ox, oy, sx, sy = FG:MapFrame(zy and zy.map)           -- where the zone sits on the canvas (OpenMap\'s stitched map: anywhere)\n    if not ox then HideMap() return end\n')

# the path points and the pins go through the zone -> canvas transform
rep('            carry = Lay(pts[k][1] * w, pts[k][2] * h, pts[k + 1][1] * w, pts[k + 1][2] * h, carry)',
    '            carry = Lay((ox + pts[k][1] * sx) * w, (oy + pts[k][2] * sy) * h, (ox + pts[k + 1][1] * sx) * w, (oy + pts[k + 1][2] * sy) * h, carry)')
rep('        pin.icon:SetPoint("CENTER", f, "TOPLEFT", s.px / 100 * w, -s.py / 100 * h)',
    '        pin.icon:SetPoint("CENTER", f, "TOPLEFT", (ox + s.px / 100 * sx) * w, -(oy + s.py / 100 * sy) * h)')

# the same zoom: line and pins follow OpenMap's zoom and its switch between maps
rep('local function HookMap()\n    if MAP.hooked or not WorldMapFrame then return end\n    MAP.hooked = true\n',
    'local function HookMap()\n    if MAP.hooked or not WorldMapFrame then return end\n    MAP.hooked = true\n    FG:WatchMapView(Run.MapRefresh)                          -- OpenMap: zoom and pan\n')
open(p, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))
print('patched')
