-- Capitalism!: Modern GUI - Gather: the farming hub.
-- The best routes for Mining, Herbalism and Skinning, ranked by estimated gold per hour (Farm.lua works them out from the exact spawn
-- points, your Auction House prices, walking or riding speed and, for beasts, respawn and how long a kill takes). Mining and Herbalism: one
-- pass through a zone that picks up every node worth the walk. Skinning: a loop round an area of 15 or more beasts, farmed again and again.
-- A switch keeps only the routes for your skill and level. Starting a route closes this window and opens the small run window (FarmRun.lua).
local ADDON, FG = ...
local M = FG.M
local Farm = FG.Farm

local W = 764
local ROWS, ROW_H = 6, 34

local KINDS = {
    { key = "mining", label = "Mining", icon = "Interface\\Icons\\Trade_Mining", noun = "nodes", tip = "Ore veins: one long pass through a zone that picks up every vein worth the walk. Clear the zone, then move on to the next one." },
    { key = "herbalism", label = "Herbalism", icon = "Interface\\Icons\\Trade_Herbalism", noun = "plants", tip = "Herbs: one long pass through a zone that picks up every herb worth the walk. Clear the zone, then move on to the next one." },
    { key = "skinning", label = "Skinning", icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", noun = "beasts", tip = "Beasts: a loop round an area with 15 or more of them, farmed again and again while they respawn." },
}

local function Cfg()
    FG.db.mgather = FG.db.mgather or { kind = "mining", onlySkill = true, mount = "auto" }
    return FG.db.mgather
end

local function KindInfo(key)
    for _, k in ipairs(KINDS) do if k.key == key then return k end end
    return KINDS[1]
end

local function Money(c) return FG.FormatMoney(c or 0) end

local function Opts()
    local cfg = Cfg()
    local o = { mount = cfg.mount }
    if cfg.onlySkill then
        o.skill = FG:GatherRank(cfg.kind) or 1
        o.fit = true
    end
    o.level = UnitLevel and UnitLevel("player") or 60
    -- Find Minerals Optimization: routes of hotspots for mining and herbalism (skinning is always a loop of beasts)
    if cfg.hotspots and cfg.kind ~= "skinning" then o.hotspots = true end
    return o
end

local P = {}

-- elite hunts and dungeon runs are marked: they are slower and far more dangerous than a normal loop
local TAG_COLOR = "|cffff6b5b"
local function Tag(r)
    if r.dungeon then return TAG_COLOR .. "[DUNGEON]|r " end
    if r.elite then return TAG_COLOR .. "[ELITE]|r " end
    return ""
end

local function Titles(r, max)
    local names = {}
    for i, t in ipairs(r.types) do
        if i > max then names[#names + 1] = ("+%d more"):format(#r.types - max) break end
        names[#names + 1] = ("%s |cff8b93a0x%d|r"):format(t.name, t.count)
    end
    return Tag(r) .. table.concat(names, "   ")
end

M.AddPage("gather", "Gather", M.ICON.gather, function(p)
    M.Heading(p, "Gather", "The best routes for gold per hour. Pick a profession; the top route is the one to run.")
    P.frame = p

    -- the three professions
    local pw = 150
    P.pills = {}
    for i, k in ipairs(KINDS) do
        local b = CreateFrame("Button", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        b:SetSize(pw, 38)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (pw + 8), -84)
        b.icon = M.IconBox(b, 26, k.icon, "border")
        b.icon:SetPoint("LEFT", 8, 0)
        b.label = M.Text(b, 13, "text")
        b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
        b.label:SetText(k.label)
        b.kind = k
        b:SetScript("OnClick", function() Cfg().kind = k.key; Cfg().sel = nil; P.Refresh() end)
        b:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(k.label, 1, 0.82, 0)
            GameTooltip:AddLine(k.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        P.pills[i] = b
    end

    -- Find Minerals Optimization: hotspots (groups of spawn points) instead of every single spawn
    P.hotSw = M.Switch(p, function() return Cfg().hotspots and true or false end, function(v) Cfg().hotspots = v; Cfg().sel = nil; P.Refresh() end)
    P.hotSw:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + 3 * (pw + 8) + 6, -93)
    P.hotText = M.Text(p, 11, "text")
    P.hotText:SetPoint("LEFT", P.hotSw, "RIGHT", 8, 0)
    P.hotText:SetText("Find Minerals Optimization")
    local hotTip = CreateFrame("Frame", nil, p)
    hotTip:SetPoint("TOPLEFT", P.hotSw, "TOPLEFT", 0, 0)
    hotTip:SetPoint("BOTTOMRIGHT", P.hotText, "BOTTOMRIGHT", 0, 0)
    hotTip:EnableMouse(false)
    hotTip:SetScript("OnEnter", function(sw)
        GameTooltip:SetOwner(sw, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(Cfg().kind == "herbalism" and "Find Herbs Optimization" or "Find Minerals Optimization", 1, 0.82, 0)
        GameTooltip:AddLine(("The route leads to the middle of hotspots (spawn points within %d yards of each other) instead of to every spawn. Find Minerals or Find Herbs on your minimap shows which of them have a node: gather those, then the arrow points to the next hotspot."):format(FG.Farm.HotspotYards()), 1, 1, 1, true)
        GameTooltip:AddLine("Hotspots go from group to group through the zone and never come back. The estimate assumes every spawn has a node, so it reads lower than the plain route; you save the walks to empty spawns.", 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("Works for Mining and Herbalism. /cap detect on adds \"Node detected\" when you walk up to one.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    hotTip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    P.hotTip = hotTip
    P.hotSw:HookScript("OnEnter", function() hotTip:GetScript("OnEnter")(hotTip) end)
    P.hotSw:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- filters
    P.skillSw = M.Switch(p, function() return Cfg().onlySkill end, function(v) Cfg().onlySkill = v; Cfg().sel = nil; P.Refresh() end)
    P.skillSw:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -136)
    P.skillText = M.Text(p, 11, "text")
    P.skillText:SetPoint("LEFT", P.skillSw, "RIGHT", 8, 0)
    local mountText = M.Text(p, 11, "mute")
    mountText:SetPoint("TOPRIGHT", p, "TOPRIGHT", -262, -140)
    mountText:SetText("Travel")
    P.mount = M.Segments(p, { { "auto", "Auto" }, { "off", "On foot" }, { "on", "Mounted" } },
        function() return Cfg().mount end, function(v) Cfg().mount = v; Cfg().sel = nil; P.Refresh() end, 228)
    P.mount:SetPoint("TOPRIGHT", p, "TOPRIGHT", -26, -133)
    -- what the three mean (the level alone never makes a character mounted: many have no mount yet)
    local mountTip = CreateFrame("Frame", nil, p)
    mountTip:SetAllPoints(mountText)
    mountTip:EnableMouse(true)
    mountTip:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Travel", 1, 0.82, 0)
        GameTooltip:AddLine("Auto: on your mount when you have one, else on foot at your own run speed.", 1, 1, 1, true)
        GameTooltip:AddLine("On foot: always on foot.", 1, 1, 1, true)
        GameTooltip:AddLine("Mounted: as if you had a mount (160% at level 40, 200% at 60): to see what one would bring.", 1, 1, 1, true)
        local run = FG.RunSpeed and FG:RunSpeed() or 7
        local ms = FG.MountSpeedFor and FG:MountSpeedFor()
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Your run speed: %.1f yards a second (%d%%)"):format(run, math.floor(run / 7 * 100 + 0.5)), 0.7, 0.7, 0.7)
        GameTooltip:AddLine(ms and ("Your mount: %.1f yards a second (%d%%)"):format(ms, math.floor(ms / 7 * 100 + 0.5)) or "No mount found on this character", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    mountTip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- the table
    local header = CreateFrame("Frame", nil, p)
    header:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -166)
    header:SetSize(W, 22)
    local bar = header:CreateTexture(nil, "BACKGROUND")
    bar:SetAllPoints(); bar:SetColorTexture(M.RGB("panel"))
    local function Head(text, x, w, just)
        local fs = M.Text(header, 10, "mute", just)
        fs:SetPoint("LEFT", x, 0); fs:SetWidth(w)
        fs:SetText(text)
        return fs
    end
    Head("ROUTE", 40, 300)
    P.headNodes = Head("NODES", W - 284, 60, "RIGHT")
    Head("TIME", W - 218, 84, "RIGHT")
    Head("GOLD / HOUR", W - 128, 108, "RIGHT")

    P.list = M.List(p, W, ROWS * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.sel = r:CreateTexture(nil, "BORDER")
        r.sel:SetAllPoints(); r.sel:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.14); r.sel:Hide()
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.08)
        r.rank = M.Text(r, 12, "gold", "CENTER")
        r.rank:SetPoint("LEFT", 0, 0); r.rank:SetWidth(30)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(24, 24); r.icon:SetPoint("LEFT", 34, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.title = M.Text(r, 12, "text")
        r.title:SetPoint("TOPLEFT", 66, -4); r.title:SetWidth(W - 360)
        r.sub = M.Text(r, 10, "mute")
        r.sub:SetPoint("TOPLEFT", 66, -19); r.sub:SetWidth(W - 360)
        r.nodes = M.Text(r, 11, "text", "RIGHT")
        r.nodes:SetPoint("RIGHT", r, "RIGHT", -224, 0); r.nodes:SetWidth(60)
        r.lap = M.Text(r, 11, "text", "RIGHT")
        r.lap:SetPoint("RIGHT", r, "RIGHT", -134, 0); r.lap:SetWidth(84)
        r.gph = M.Text(r, 12, "text", "RIGHT")
        r.gph:SetPoint("RIGHT", r, "RIGHT", -10, 0); r.gph:SetWidth(122)
        r:SetScript("OnClick", function(s) if s.route then Cfg().sel = s.route.key; P.Select(s.route) end end)
        return r
    end, function(r, route, index)
        r.route = route
        r.rank:SetText(index)
        local first = route.types[1]
        r.icon:SetTexture(first and first.icon and FG:ItemIcon(first.icon) or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.title:SetText(Titles(route, 3))
        local lv = ""
        local zl = FG.ZoneLevelTable and FG.ZoneLevelTable[route.zone]
        if zl then lv = ("  |cff8b93a0(level %d-%d)|r"):format(zl[1], zl[2]) end
        local what = route.loop and (route.small and "   |cffd9b04dsmall area (under 15 beasts)|r" or "   |cff8b93a0loop|r")
            or (route.hotspots and "   |cff8b93a0hotspots|r" or "   |cff8b93a0one pass|r")
        if route.dungeon then
            lv = ("  |cff8b93a0(beasts up to level %d)|r"):format(route.topLevel or 0)
            what = "   " .. TAG_COLOR .. "clear run, 5 an hour: slow and dangerous|r"
        elseif route.elite then
            what = "   " .. TAG_COLOR .. "elite hunt: slow and dangerous|r"
        end
        r.sub:SetText(route.zoneName .. lv .. what)
        r.nodes:SetText(route.nodes)
        r.lap:SetText(FG.FormatDuration and FG.FormatDuration(route.lap) or (math.floor(route.lap / 60 + 0.5) .. " min"))
        r.gph:SetText(Money(route.gph))
        r.sel:SetShown(Cfg().sel == route.key)
    end)
    P.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -190)

    P.empty = M.Text(p, 13, "mute", "CENTER")
    P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 0)

    ---------------------------------------------------------------- the selected route
    local d = M.Panel(p, "panel", "border")
    d:SetSize(W, 148)
    d:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -404)
    P.detail = d
    d.tiles = {}
    local labels = { "GOLD / HOUR", "LAP", "VALUE PER LAP", "BACK EACH LAP" }
    for i, l in ipairs(labels) do
        local t = M.Panel(d, "bg", "border")
        t:SetSize(118, 44)
        t:SetPoint("TOPLEFT", d, "TOPLEFT", 10 + (i - 1) * 124, -10)
        t.label = M.Text(t, 9, "mute"); t.label:SetPoint("TOPLEFT", 8, -7); t.label:SetText(l)
        t.value = M.Text(t, 14, "text"); t.value:SetPoint("BOTTOMLEFT", 8, 6)
        d.tiles[i] = t
    end
    d.types = {}
    for i = 1, 3 do
        local fs = M.Text(d, 11, "text")
        fs:SetPoint("TOPLEFT", d, "TOPLEFT", 12, -62 - (i - 1) * 15)
        fs:SetWidth(540)
        d.types[i] = fs
    end
    d.note = M.Text(d, 10, "mute")
    d.note:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 12, 8)
    d.note:SetWidth(540)
    d.note:SetWordWrap(true)
    d.note:SetHeight(26)
    d.note:SetJustifyV("BOTTOM")

    d.start = M.Button(d, "Start route", 190, 34, true)
    d.start:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -12)
    d.start:SetScript("OnClick", function()
        local r = P.selected
        if not r then return end
        if FG.FarmRun and FG.FarmRun.Start then FG.FarmRun.Start(r) else FG:Print("The route runner is not loaded.") end
    end)
    d.map = M.Button(d, "Preview route", 190, 26)
    d.map:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -54)
    -- the button previews the selected route on the map, and while it is on the map it stops the preview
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
    d.map:HookScript("OnShow", function() P.PreviewLabel() end)
    -- the ground the add-on knows (recorded from the players' walks): the window to see, share and merge it
    local md = M.Button(p, "Map data", 96, 24)
    md:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28, -52)
    md.tip = "The ground the add-on knows from where players walked: routes use it to go round mountains. Share yours and import others."
    md:SetScript("OnClick", function() if FG.TerrainUI then FG.TerrainUI.Open() end end)
    d.rebuild = M.Button(d, "Recalculate", 190, 26)
    d.rebuild:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -86)
    d.rebuild.tip = "Work the routes out again from the current prices."
    d.rebuild:SetScript("OnClick", function() P.Load(true) end)

    P.autoLoad = {}
    P.loadBtn = M.Button(p, "Load routes", 190, 36, true)
    P.loadBtn:SetPoint("CENTER", P.list, "CENTER", 0, -34)
    P.loadBtn:SetScript("OnClick", function() P.Load(false) end)
    P.loadBtn:Hide()
    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 12)

    ---------------------------------------------------------------- behaviour
    function P.Select(route)
        P.selected = route
        if P.PreviewLabel then P.PreviewLabel() end
        P.list:Update()
        local d2 = P.detail
        d2:SetShown(route ~= nil)
        if not route then return end
        -- a loop (skinning) is told in laps and how many beasts are back each lap; a pass in the time it takes and its stops
        local loop = route.loop
        local dun = route.dungeon
        d2.tiles[2].label:SetText(dun and "RUN" or (loop and "LAP" or "PASS TIME"))
        d2.tiles[3].label:SetText(dun and "VALUE PER RUN" or (loop and "VALUE PER LAP" or "VALUE PER PASS"))
        d2.tiles[4].label:SetText(dun and "RUNS AN HOUR" or (loop and "BACK EACH LAP" or "STOPS"))
        d2.tiles[1].value:SetText(Money(route.gph))
        d2.tiles[2].value:SetText(FG.FormatDuration and FG.FormatDuration(dun and (route.run or route.lap) or route.lap) or (math.floor(route.lap / 60 + 0.5) .. " min"))
        d2.tiles[3].value:SetText(Money(route.value))
        if dun then
            d2.tiles[4].value:SetText(("%.1f"):format(3600 / math.max(route.lap, 1)))
            d2.tiles[4].value:SetTextColor(M.RGB("text"))
        elseif loop then
            d2.tiles[4].value:SetText(("%d%%"):format(math.floor((route.eff or 1) * 100 + 0.5)))
            d2.tiles[4].value:SetTextColor(M.RGB((route.eff or 1) >= 0.95 and "green" or "gold"))
        else
            d2.tiles[4].value:SetText(tostring(route.stops or 0))
            d2.tiles[4].value:SetTextColor(M.RGB("text"))
        end
        for i, fs in ipairs(d2.types) do
            local t = route.types[i]
            if i == 3 and #route.types > 3 then
                -- more kinds than fit: the third line says how many more there are (the table above names the biggest)
                fs:SetText(("|cff8b93a0+ %d more kinds on this route|r"):format(#route.types - 2))
                fs:Show()
            elseif t then
                local skill = t.req and t.req > 1 and ("  |cff8b93a0skill %d|r"):format(t.req) or ""
                local extra = (t.chance or 0) > 0 and t.value > 0 and (t.chance / t.value) >= 0.02
                    and ("  |cff8b93a0%d%% from chance drops|r"):format(math.floor(t.chance / t.value * 100 + 0.5)) or ""
                fs:SetText(("|cffe8e6dc%s|r  |cff8b93a0x%d|r   %s each%s%s"):format(t.name, t.count, Money(t.value), skill, extra))
                fs:Show()
            else
                fs:Hide()
            end
        end
        -- short: the long wording does not fit under the targets
        local parts
        if route.dungeon or route.elite then
            -- the danger first: solo at your level, about this many deaths an hour (their time is already in the gold per hour)
            local danger = TAG_COLOR .. ("~%.1f deaths an hour solo"):format(route.deaths or 0) .. "|r"
            if route.dungeon then
                parts = { danger, ("%d beasts a clear (estimated)"):format(route.nodes or 0), "times include fights, rest after elites and resets" }
                if (route.run or 0) < (route.lap or 0) then parts[#parts + 1] = "the 5 instances an hour limit sets the pace" end
            else
                parts = { danger, ("hunt loop: %d stops, %d yards, %s"):format(route.stops, math.floor(route.yards), route.mount and "mounted" or "on foot"),
                          "times include rest after each elite" }
            end
            if route.sat and route.sat < 0.98 then parts[#parts + 1] = ("selling this much lowers prices (values cut to %d%%)"):format(math.floor(route.sat * 100 + 0.5)) end
            d2.note:SetText(table.concat(parts, "  |  "))
            return
        end
        parts = { ("%s: %d stops, %d yards, %s"):format(route.loop and "loop" or (route.hotspots and "hotspots" or "one pass"), route.stops, math.floor(route.yards),
            route.mount and "mounted" or "on foot") }
        if route.loop then parts[#parts + 1] = ("%d beasts"):format(route.nodes or 0) end
        parts[#parts + 1] = ("times include %dx downtime"):format(Farm.DOWNTIME or 1)
        if route.loop and (route.eff or 1) < 0.95 then parts[#parts + 1] = ("only ~%d%% of the beasts are back by the next lap"):format(math.floor(route.eff * 100 + 0.5)) end
        if route.sat and route.sat < 0.98 then parts[#parts + 1] = ("selling this much lowers prices (values cut to %d%%)"):format(math.floor(route.sat * 100 + 0.5)) end
        if route.cal then parts[#parts + 1] = ("corrected by your last %d runs (x%.2f)"):format(route.calRuns, route.cal) end
        d2.note:SetText(table.concat(parts, "  |  "))
    end

    local token = 0
    function P.Refresh(force)
        local cfg = Cfg()
        local kind = KindInfo(cfg.kind)
        for _, b in ipairs(P.pills) do
            local on = b.kind.key == kind.key
            b:SetBackdropColor(M.RGB(on and "goldBg" or "panel"))
            b:SetBackdropBorderColor(M.RGB(on and "gold" or "border"))
            b.label:SetTextColor(M.RGB(on and "gold" or "text"))
            b.icon:SetAccent(on and "gold" or "border")
        end
        P.skillSw:Refresh(true)
        P.mount.Refresh()
        P.hotSw:Refresh(true)
        local gatherKind = kind.key ~= "skinning"
        P.hotSw:SetShown(gatherKind); P.hotText:SetShown(gatherKind)
        P.hotText:SetText(kind.key == "herbalism" and "Find Herbs Optimization" or "Find Minerals Optimization")
        local rank = FG:GatherRank(kind.key)
        local lvl = UnitLevel and UnitLevel("player") or 0
        P.skillText:SetText(rank and ("Only my skill and level  |cff8b93a0(%s %d, level %d)|r"):format(kind.label, rank, lvl)
            or ("Only my skill and level  |cff8b93a0(%s not learned yet, level %d)|r"):format(kind.label, lvl))
        P.headNodes:SetText(kind.noun:upper())
        P.loadBtn:Hide()
        if not FG:HasLiveData() then
            P.list:SetData({}, false); P.detail:Hide()
            P.empty:SetText("No price data yet. Scan the Auction House (or use Auctionator) and the routes fill in.")
            P.empty:Show(); P.status:SetText("")
            return
        end
        if force then P.Load(true) return end
        -- routes already worked out for these prices and settings come at once; otherwise nothing is worked out until you ask
        -- (after the first time for a profession, changing a filter works them out again by itself)
        local routes = Farm.Cached(kind.key, Opts())
        if routes then P.Show(routes) return end
        if P.autoLoad[kind.key] then P.Load(false) return end
        token = token + 1
        P.list:SetData({}, false)
        P.detail:Hide()
        P.empty:SetText(("The %s routes are not worked out yet for the current prices.\nIt takes a little while and the game may stutter."):format(kind.label))
        P.empty:SetWordWrap(true)
        P.empty:SetWidth(420)
        P.empty:ClearAllPoints()
        P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 26)
        P.empty:Show()
        P.loadBtn:Show()
        P.status:SetText("Prices: " .. FG:SourceDescription())
    end

    function P.Show(routes)
        local cfg = Cfg()
        for i, r in ipairs(routes) do r.key = r.zone .. ":" .. (r.types[1] and r.types[1].name or i) .. ":" .. i end
        P.loadBtn:Hide()
        P.list:SetData(routes, false)
        P.empty:SetShown(#routes == 0)
        P.empty:ClearAllPoints(); P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 0)
        if #routes == 0 then P.empty:SetText("No routes for this filter. Turn off 'Only my skill and level' to see them all.") end
        local pick
        for _, r in ipairs(routes) do if r.key == cfg.sel then pick = r end end
        P.Select(pick or routes[1])
        P.status:SetText(("%d routes   |   Prices: %s"):format(#routes, FG:SourceDescription()))
    end

    function P.Load(force)
        local kind = KindInfo(Cfg().kind)
        P.autoLoad[kind.key] = true
        P.loadBtn:Hide()
        token = token + 1
        local mine = token
        P.list:SetData({}, false)
        P.detail:Hide()
        P.empty:ClearAllPoints(); P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 0)
        P.empty:SetText("Working out the routes...")
        P.empty:Show()
        P.status:SetText("Prices: " .. FG:SourceDescription())
        if force then Farm.Invalidate(kind.key) end
        local ticker
        ticker = C_Timer.NewTicker(0.4, function()
            local pr = Farm.progress
            if mine ~= token then ticker:Cancel() return end
            if pr and pr.kind == kind.key then
                P.empty:SetText(("Working out the routes...  %d of %d zones"):format(pr.done, pr.total))
            end
        end)
        Farm.Routes(kind.key, Opts(), function(routes)
            ticker:Cancel()
            if mine ~= token or not p:IsVisible() then return end
            P.Show(routes)
        end)
    end

    local obj = {}
    function obj:Refresh() P.Refresh() end
    return obj
end, 5)
