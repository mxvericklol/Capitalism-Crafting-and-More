-- Capitalism!: the window of the terrain data (/cap terrain, or the Map data button of the Gather page) and the heat map on the world map.
--   * the list of zones, the ones that need data most first: how many of the farm spawn points of the zone have known ground next to them
--   * export: a text code of everything you recorded, to send to the author or another player; import: paste a code to merge it
--   * the world map button: draws the known ground of the zone on the map (green: yours, blue: shipped with the add-on) and marks every
--     spawn point that still has no known ground near it in red, so you can see where to walk
local ADDON, FG = ...
local L = FG.L
local T = FG.Terrain
local UI = {}
FG.TerrainUI = UI

local CIRCLE = "Interface\\AddOns\\Capitalism\\Modern\\circle.tga"
local function M() return FG.M end

---------------------------------------------------------------------------
-- The text window (export and import)
---------------------------------------------------------------------------
local textWin
local function TextWindow()
    if textWin then return textWin end
    local m = M()
    local f = m.Panel(UIParent, "bg", "frame")
    f:SetSize(560, 330)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = m.Text(f, 14, "text")
    f.title:SetPoint("TOPLEFT", 14, -12)
    f.help = m.Text(f, 11, "mute")
    f.help:SetPoint("TOPLEFT", 14, -34)
    f.help:SetWidth(530); f.help:SetWordWrap(true); f.help:SetHeight(30); f.help:SetJustifyV("TOP")
    local box = m.Panel(f, "track", "border")
    box:SetPoint("TOPLEFT", 14, -70)
    box:SetPoint("BOTTOMRIGHT", -14, 48)
    local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(500)
    eb:SetHeight(220)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    sf:SetScrollChild(eb)
    sf:EnableMouse(true)
    sf:SetScript("OnMouseDown", function() eb:SetFocus() end)
    f.edit = eb
    f.go = m.Button(f, L["Import"], 110, 26, true)
    f.go:SetPoint("BOTTOMLEFT", 14, 12)
    f.close = m.Button(f, L["Close"], 90, 26)
    f.close:SetPoint("BOTTOMRIGHT", -14, 12)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.status = m.Text(f, 11, "mute")
    f.status:SetPoint("LEFT", f.go, "RIGHT", 12, 0)
    f.status:SetWidth(300)
    f:Hide()
    if UISpecialFrames then _G["CapitalismTerrainText"] = f; tinsert(UISpecialFrames, "CapitalismTerrainText") end
    textWin = f
    return f
end

function UI.ShowExport()
    local f = TextWindow()
    local code, zones = T.Export()
    f.title:SetText(L["Export the map data"])
    f.help:SetText(zones > 0 and (L["The code of %d zone%s. Click in the box, press Ctrl+A and Ctrl+C, and send it (Discord, a file). It holds only what you recorded."]):format(zones, zones == 1 and "" or "s")
        or L["Nothing recorded yet: walk around with the add-on on, and come back."])
    f.edit:SetText(code)
    f.edit:HighlightText()
    f.go:Hide()
    f.status:SetText("")
    f:Show()
    f.edit:SetFocus()
end

function UI.ShowImport()
    local f = TextWindow()
    f.title:SetText(L["Import map data"])
    f.help:SetText(L["Paste a code (Ctrl+V) from another player, then click Import. It is merged with what you have; nothing is overwritten."])
    f.edit:SetText("")
    f.go:Show()
    f.go:SetScript("OnClick", function()
        local merged, extra = T.Import(f.edit:GetText())
        if merged then
            f.status:SetText((L["|cff4dd08aMerged %d zone%s, %d new cells.|r"]):format(merged, merged == 1 and "" or "s", extra or 0))
            if UI.Refresh then UI.Refresh() end
            if UI.HeatRefresh then UI.HeatRefresh() end
        else
            f.status:SetText("|cffed5c54" .. tostring(extra) .. "|r")
        end
    end)
    f.status:SetText("")
    f:Show()
    f.edit:SetFocus()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local win
local ROWS, ROW_H = 12, 24

local function Build()
    if win then return win end
    local m = M()
    local f = m.Panel(UIParent, "bg", "frame")
    f:SetSize(600, 470)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f.title = m.Text(f, 18, "text")
    f.title:SetPoint("TOPLEFT", 20, -16)
    f.title:SetText(L["Map data"])
    f.sub = m.Text(f, 11, "mute")
    f.sub:SetPoint("TOPLEFT", 20, -42)
    f.sub:SetWidth(560)
    f.close = m.Button(f, "x", 24, 24)
    f.close:SetPoint("TOPRIGHT", -10, -10)
    f.close:SetScript("OnClick", function() f:Hide() end)

    -- the switches
    f.rec = m.Switch(f, function() return FG.db.terrainRecord ~= false end, function(v) FG.db.terrainRecord = v end)
    f.rec:SetPoint("TOPLEFT", 20, -68)
    local rt = m.Text(f, 12, "text")
    rt:SetPoint("LEFT", f.rec, "RIGHT", 8, 0)
    rt:SetText(L["Record the ground I walk (in the background, always)"])
    f.heat = m.Switch(f, function() return FG.db.terrainHeat ~= false end, function(v) FG.db.terrainHeat = v; if UI.HeatRefresh then UI.HeatRefresh() end end)
    f.heat:SetPoint("TOPLEFT", 20, -96)
    local ht = m.Text(f, 12, "text")
    ht:SetPoint("LEFT", f.heat, "RIGHT", 8, 0)
    ht:SetText(L["Show the known ground on the world map"])

    -- the list
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 20, -128)
    header:SetSize(560, 20)
    local bar = header:CreateTexture(nil, "BACKGROUND")
    bar:SetAllPoints(); bar:SetColorTexture(m.RGB("panel"))
    local function Head(text, x, w, just)
        local fs = m.Text(header, 10, "mute", just)
        fs:SetPoint("LEFT", x, 0); fs:SetWidth(w); fs:SetText(text)
    end
    Head(L["ZONE (the ones that need data most first)"], 8, 260)
    Head("SPAWNS", 270, 70, "RIGHT")
    Head("COVERED", 346, 120, "RIGHT")
    Head("CELLS", 474, 70, "RIGHT")
    f.list = m.List(f, 560, ROWS * ROW_H, ROW_H, function(list)
        local r = CreateFrame("Frame", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, 0.04)
        r.name = m.Text(r, 12, "text"); r.name:SetPoint("LEFT", 8, 0); r.name:SetWidth(260)
        r.pts = m.Text(r, 11, "mute", "RIGHT"); r.pts:SetPoint("LEFT", 270, 0); r.pts:SetWidth(70)
        r.cov = m.Text(r, 12, "text", "RIGHT"); r.cov:SetPoint("LEFT", 346, 0); r.cov:SetWidth(120)
        r.cells = m.Text(r, 11, "mute", "RIGHT"); r.cells:SetPoint("LEFT", 474, 0); r.cells:SetWidth(70)
        return r
    end, function(r, c)
        r.name:SetText(c.name)
        r.pts:SetText(c.points)
        local frac = c.covered / math.max(c.points, 1)
        local col = frac >= 0.8 and "|cff4dd08a" or (frac >= 0.4 and "|cfff2c14e" or "|cffed5c54")
        r.cov:SetText((L["%s%d%%|r  |cff8890a0(%d)|r"]):format(col, math.floor(frac * 100 + 0.5), c.covered))
        r.cells:SetText(c.cells + c.shipped)
    end)
    f.list:SetPoint("TOPLEFT", 20, -150)

    f.export = m.Button(f, L["Export"], 110, 28, true)
    f.export:SetPoint("BOTTOMLEFT", 20, 14)
    f.export:SetScript("OnClick", UI.ShowExport)
    f.import = m.Button(f, L["Import"], 110, 28)
    f.import:SetPoint("LEFT", f.export, "RIGHT", 8, 0)
    f.import:SetScript("OnClick", UI.ShowImport)
    f.note = m.Text(f, 10, "mute")
    f.note:SetPoint("LEFT", f.import, "RIGHT", 14, 0)
    f.note:SetWidth(330); f.note:SetWordWrap(true); f.note:SetHeight(28); f.note:SetJustifyV("MIDDLE")
    f.note:SetText(L["Routes get smoother with every zone: known ground is cheap to walk, unknown ground is avoided when there is another way."])
    f:Hide()
    _G["CapitalismTerrainWindow"] = f
    if UISpecialFrames then tinsert(UISpecialFrames, "CapitalismTerrainWindow") end
    win = f
    return f
end

function UI.Refresh()
    if not (win and win:IsShown()) then return end
    local cov = T.Coverage()
    local cells, zones = T.OwnCount()
    win.sub:SetText((L["%s  |  your own data: %s cells in %d zone%s"]):format(T.IsRecording() and "|cff4dd08aRecording now|r" or "Recording", cells, zones, zones == 1 and "" or "s"))
    win.list:SetData(cov, true)
    win.rec:Refresh(true)
    win.heat:Refresh(true)
end

function UI.Toggle()
    local f = Build()
    if f:IsShown() then f:Hide() else f:Show(); UI.Refresh() end
end

function UI.Open()
    local f = Build()
    f:Show()
    UI.Refresh()
end

C_Timer.NewTicker(4, function() if win and win:IsShown() then UI.Refresh() end end)

---------------------------------------------------------------------------
-- The heat map on the world map
---------------------------------------------------------------------------
local HEAT = { runs = {}, dots = {} }
local overlay, button

local function MapCanvas()
    if not WorldMapFrame then return nil end
    if WorldMapFrame.GetCanvas then return WorldMapFrame:GetCanvas() end
    return WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
end

local function Overlay()
    if overlay then return overlay end
    local canvas = MapCanvas()
    if not canvas then return nil end
    overlay = CreateFrame("Frame", nil, canvas)
    overlay:SetAllPoints(canvas)
    overlay:SetFrameLevel(FG:MapOverlayLevel(canvas, 60))
    return overlay
end

local legend
local function HideHeat()
    HEAT.sig = nil
    for _, t in ipairs(HEAT.runs) do t:Hide() end
    for _, t in ipairs(HEAT.dots) do t:Hide() end
    if legend then legend:Hide(); if legend.holder then legend.holder:Hide() end end
end

-- the spawn points of the zones that are on a map
local function PointsOfMap(map)
    local out = {}
    for zone in pairs(T.SpawnPointsByZone()) do
        if FG:MapIDForZone(zone) == map then
            for _, p in ipairs(T.SpawnPoints(zone)) do out[#out + 1] = p end
        end
    end
    return out
end

function UI.HeatRefresh()
    local dbg = { at = GetTime and GetTime() or 0 }
    FG.db.terrainDebug = dbg
    if not (FG.db and FG.db.terrainHeat ~= false and WorldMapFrame and WorldMapFrame:IsShown()) then dbg.stage = "off or map hidden" HideHeat() return end
    local ok, map = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
    dbg.map = map
    if not (ok and map) then dbg.stage = "no map id" HideHeat() return end
    local f = Overlay()
    if not f then dbg.stage = "no overlay" return end
    f:SetFrameLevel(FG:MapOverlayLevel(f:GetParent(), 60))
    local w, h = f:GetWidth(), f:GetHeight()
    dbg.w, dbg.h = w, h
    if not w or w <= 0 then dbg.stage = "no width" return end
    local own, shipped, ownN = T.ZoneCells(map)
    local ratio = UIParent:GetEffectiveScale() / math.max(f:GetEffectiveScale(), 0.01)
    -- the same map, size and cells as the last drawing: nothing to draw again (the 3-second refresh sorts every known cell and moves
    -- thousands of textures, which the open map felt as a hitch)
    local sig = ("%s:%.1f:%.1f:%s:%.3f"):format(tostring(map), w, h, tostring(ownN), ratio)
    if HEAT.sig == sig then dbg.stage = "unchanged" return end
    HEAT.sig = sig
    dbg.stage = "drawing"
    local GRID = T.GRID
    -- the known cells as runs along a row
    local idx = {}
    for i in pairs(own) do idx[#idx + 1] = i end
    for i in pairs(shipped) do if not own[i] then idx[#idx + 1] = i end end
    table.sort(idx)
    local cw, ch = w / GRID, h / GRID
    local minSize = 3 * ratio                       -- a cell is a few pixels on a map: keep every one visible
    local n = 0
    local i = 1
    while i <= #idx and n < 3500 do
        local start = idx[i]
        local len = 1
        local ownRun = own[start] ~= nil
        while idx[i + len] and idx[i + len] == start + len and ((own[idx[i + len]] ~= nil) == ownRun) and (start + len) % GRID ~= 0 do len = len + 1 end
        local row, col = math.floor(start / GRID), start % GRID
        n = n + 1
        local t = HEAT.runs[n]
        if not t then t = f:CreateTexture(nil, "OVERLAY", nil, 1); HEAT.runs[n] = t end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", f, "TOPLEFT", col * cw, -row * ch)
        t:SetSize(math.max(len * cw, minSize), math.max(ch, minSize))
        if ownRun then t:SetColorTexture(0.2, 0.9, 0.35, 0.40) else t:SetColorTexture(0.3, 0.6, 1, 0.35) end
        t:Show()
        i = i + len
    end
    for k = n + 1, #HEAT.runs do HEAT.runs[k]:Hide() end
    -- the spawn points that have no known ground near them
    local d, total = 0, 0
    for _, p in ipairs(PointsOfMap(map)) do
        total = total + 1
        if d < 900 and not T.Near(map, p[1], p[2], 2) then
            d = d + 1
            local t = HEAT.dots[d]
            if not t then t = f:CreateTexture(nil, "OVERLAY", nil, 3); t:SetTexture(CIRCLE); HEAT.dots[d] = t end
            t:SetSize(7 * ratio, 7 * ratio)
            t:ClearAllPoints()
            t:SetPoint("CENTER", f, "TOPLEFT", p[1] * w, -p[2] * h)
            t:SetVertexColor(1, 0.25, 0.2, 0.85)
            t:Show()
        end
    end
    for k = d + 1, #HEAT.dots do HEAT.dots[k]:Hide() end
    if not legend then
        -- on the map window itself, not on the canvas (the canvas can be bigger than what you see)
        local holder = CreateFrame("Frame", nil, WorldMapFrame)
        holder:SetFrameStrata("FULLSCREEN_DIALOG")
        holder:SetAllPoints(WorldMapFrame)
        legend = holder:CreateFontString(nil, "OVERLAY")
        legend:SetFont(FG.M.FONT, 13, "OUTLINE")
        legend:SetPoint("TOPLEFT", WorldMapFrame, "TOPLEFT", 60, -70)
        legend:SetJustifyH("LEFT")
        legend.holder = holder
    end
    legend.holder:Show()
    local own_n, ship_n = 0, 0
    for _ in pairs(own) do own_n = own_n + 1 end
    for _ in pairs(shipped) do ship_n = ship_n + 1 end
    local needs = total > 0 and (" |cffff4030" .. d .. " of " .. total .. " spawn points need data (red)|r") or " |cff9aa0b0(no farm spawn points here)|r"
    if not FG.RouteDataLoaded() then needs = L["  |cff9aa0b0(spawn points: shown once a route has loaded the route data)|r"] end
    legend:SetText((L["|cff33e066Map data|r  your ground: %d cells (green)   shipped: %d (blue)  %s"]):format(own_n, ship_n, needs))
    legend:Show()
    dbg.runs, dbg.dots, dbg.own, dbg.legend = n, d, own_n, legend:GetText()
end

local function MakeButton()
    if button or not WorldMapFrame then return end
    local m = M()
    button = m.Button(WorldMapFrame, L["Map data"], 84, 22)
    button:SetFrameStrata("FULLSCREEN")
    button:ClearAllPoints()
    button:SetPoint("TOPRIGHT", WorldMapFrame, "TOPRIGHT", -200, -4)
    button.tip = L["Show or hide the ground the add-on knows (green: yours, blue: shipped) and the spawn points that still need data (red). Shift-click: the map data window."]
    button:SetScript("OnClick", function()
        if IsShiftKeyDown() then UI.Open() return end
        FG.db.terrainHeat = not (FG.db.terrainHeat ~= false)
        UI.HeatRefresh()
        if win then win.heat:Refresh(true) end
    end)
end

local hooked
local function HookMap()
    if hooked or not WorldMapFrame then return end
    hooked = true
    MakeButton()
    if WorldMapFrame.HookScript then pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow", function() C_Timer.After(0.1, UI.HeatRefresh) end) end
    if hooksecurefunc and WorldMapFrame.OnMapChanged then
        pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", function() C_Timer.After(0.1, UI.HeatRefresh) end)
    end
    C_Timer.NewTicker(3, function()
        if FG.db and FG.db.terrainHeat ~= false and WorldMapFrame and WorldMapFrame:IsShown() then UI.HeatRefresh() end
    end)
end

local init = CreateFrame("Frame")
init:RegisterEvent("PLAYER_LOGIN")
init:SetScript("OnEvent", function() C_Timer.After(2, HookMap) end)
