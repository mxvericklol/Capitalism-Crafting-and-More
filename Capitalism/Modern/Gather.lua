-- Capitalism!: Modern GUI - Gather: the farming hub.
-- The best routes for Mining, Herbalism and Skinning, ranked by estimated gold per hour (Farm.lua works them out from the exact spawn
-- points, your Auction House prices, walking or riding speed and, for beasts, respawn and how long a kill takes). Mining and Herbalism: one
-- pass through a zone that picks up every node worth the walk. Skinning: a loop round an area of 15 or more beasts, farmed again and again.
-- Combat: the same kind of loop round any mobs, for everything they drop (Data_Combat.lua), and optionally aimed at one item.
-- A switch keeps only the routes for your skill and level. Starting a route closes this window and opens the small run window (FarmRun.lua).
local ADDON, FG = ...
local L = FG.L
local M = FG.M
local Farm = FG.Farm

local W = 764
local ROWS, ROW_H = 5, 34
-- The top of the page, in three rows: the kinds of route (the full width); the kind's own options on the left (Find Minerals
-- Optimization, the hybrid's two skills, or Combat's target item) with Travel on the right; then "Only my skill and level".
local ROW2_Y, ROW3_Y = -132, -168

local KINDS = {
    { key = "mining", label = L["Mining"], icon = "Interface\\Icons\\Trade_Mining", noun = "nodes", tip = L["Ore veins: one long pass through a zone that picks up every vein worth the walk. Clear the zone, then move on to the next one."] },
    { key = "herbalism", label = L["Herbalism"], icon = "Interface\\Icons\\Trade_Herbalism", noun = "plants", tip = L["Herbs: one long pass through a zone that picks up every herb worth the walk. Clear the zone, then move on to the next one."] },
    { key = "skinning", label = L["Skinning"], icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", noun = "beasts", tip = L["Beasts: a loop round an area with 15 or more of them, farmed again and again while they respawn."] },
    { key = "hybrid", label = L["Hybrid"], icon = "Interface\\Icons\\INV_Misc_Flower_02", noun = "spawns", hybrid = true,
      tip = L["Two professions on one route: pick a Primary and a Secondary skill. The route is one pass of hotspots through the zone, built round the Primary's spawns; the Secondary's nodes or beasts in each hotspot are gathered there, and it gets hotspots of its own only where they pay as well. The run window has a button for the tracking the next stop needs."] },
    { key = "combat", label = L["Combat"], icon = "Interface\\Icons\\Ability_DualWield", noun = "mobs", combat = true,
      tip = L["Mobs killed for their loot: a loop round an area of 15 or more, farmed while they respawn. A kill is worth everything it drops (each item's chance from Wowhead's Forever pages x its price), and the skin too when your Skinning pays for the time. Pick a target item to see only the mobs that drop it."] },
}
FG.LocalizeLater(KINDS, { label = true, tip = true })
local SKILLS = { "herbalism", "mining", "skinning" }

local function Cfg()
    FG.db.mgather = FG.db.mgather or { kind = "mining", onlySkill = true, mount = "auto" }
    local cfg = FG.db.mgather
    local a, b = tostring(cfg.kind):match("^(%a+)%+(%a+)$")          -- (a hybrid kept by an earlier version: "mining+herbalism")
    if a then cfg.kind, cfg.primary, cfg.secondary = "hybrid", a, b end
    return cfg
end

-- the two skills of a hybrid route: what was picked, else the gathering professions the character has (the highest first)
local function HybridPair()
    local cfg = Cfg()
    if not (cfg.primary and cfg.secondary and cfg.primary ~= cfg.secondary) then
        local have = {}
        for _, k in ipairs(SKILLS) do have[#have + 1] = { k = k, r = FG:GatherRank(k) or -1 } end
        table.sort(have, function(a, b) if a.r ~= b.r then return a.r > b.r end return a.k < b.k end)
        cfg.primary, cfg.secondary = have[1].k, have[2].k
    end
    return cfg.primary, cfg.secondary
end

-- the kind of route the page asks Farm.lua for: a profession, or "primary+secondary"
local function RouteKind()
    local cfg = Cfg()
    if cfg.kind == "hybrid" then
        local a, b = HybridPair()
        return a .. "+" .. b
    end
    return cfg.kind
end

local function KindInfo(key)
    for _, k in ipairs(KINDS) do if k.key == key then return k end end
    return KINDS[1]
end

local function Money(c) return FG.FormatMoney(c or 0) end

-- the options the routes of a kind are asked for with (the page's own settings); kind defaults to the page's
local function OptsFor(kind)
    local cfg = Cfg()
    kind = kind or RouteKind()
    local base = Farm.HYBRID[kind] and "hybrid" or kind
    local o = { mount = cfg.mount }
    if cfg.onlySkill then
        local parts = Farm.HYBRID[kind]
        if parts then
            o.skills = {}
            for _, part in ipairs(parts) do o.skills[part] = FG:GatherRank(part) or 1 end
        else
            o.skill = FG:GatherRank(kind) or 1
        end
        o.fit = true
    end
    o.level = UnitLevel and UnitLevel("player") or 60
    if base == "combat" then
        o.skill, o.skills = nil, nil
        o.skinSkill = FG:GatherRank("skinning")
        o.item = cfg.item
    end
    if cfg.hotspots and (kind == "mining" or kind == "herbalism") then o.hotspots = true end
    return o
end
FG.GatherOptsFor = OptsFor
FG.GatherRouteKind = function() return RouteKind() end

local function Opts()
    local cfg = Cfg()
    local o = { mount = cfg.mount }
    if cfg.onlySkill then
        local parts = Farm.HYBRID[RouteKind()]
        if parts then
            o.skills = {}
            for _, part in ipairs(parts) do o.skills[part] = FG:GatherRank(part) or 1 end
        else
            o.skill = FG:GatherRank(cfg.kind) or 1
        end
        o.fit = true
    end
    o.level = UnitLevel and UnitLevel("player") or 60
    if cfg.kind == "combat" then
        o.skill, o.skills = nil, nil
        o.skinSkill = FG:GatherRank("skinning")                       -- (skins are taken when you can: what you know, not a filter)
        o.item = cfg.item
    end
    -- Find Minerals Optimization: routes of hotspots for mining and herbalism (skinning is always a loop of beasts)
    if cfg.hotspots and (cfg.kind == "mining" or cfg.kind == "herbalism") then o.hotspots = true end
    return o
end

local P = {}
FG.GatherP = P                       -- (the page's state: for the tests)

-- elite hunts and dungeon runs are marked: they are slower and far more dangerous than a normal loop
local TAG_COLOR = "|cffff6b5b"
local function Tag(r)
    if r.dungeon then return TAG_COLOR .. "[DUNGEON]|r " end
    if r.elite then return TAG_COLOR .. "[ELITE]|r " end
    return ""
end

-- the items that make a combat route's value, biggest share first: { { id, share }, ... }
local function RouteItems(r)
    local by, total = {}, 0
    for _, t in ipairs(r.types or {}) do
        local v = (t.value or 0) * (t.count or 0)
        total = total + v
        for _, x in ipairs(t.parts or {}) do by[x.id] = (by[x.id] or 0) + t.count * x.rate * x.unit end
    end
    local list = {}
    for id, v in pairs(by) do if total > 0 then list[#list + 1] = { id, v / total } end end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    return list
end

local function ItemsLine(r, n)
    if r.item and r.itemPerHour then
        return ("   |cffd9b04d%.1f %s an hour|r"):format(r.itemPerHour, FG:ItemName(r.item))
    end
    local bits = {}
    for i, e in ipairs(RouteItems(r)) do
        if i > n or e[2] < 0.05 then break end
        bits[#bits + 1] = ("%s %d%%"):format(FG:ItemName(e[1]), math.floor(e[2] * 100 + 0.5))
    end
    return #bits > 0 and ("   |cff8b93a0" .. table.concat(bits, ", ") .. "|r") or ""
end

-- prices that may not hold (Farm.ItemRisk): the warning mark, and what it means for one item
local WARN = "|TInterface\\DialogFrame\\DialogAlertIcon:12:12|t"
local function RiskText(why, a, b, sales, listed)
    if why == "thin" then return ("only %d listed: one seller sets the price"):format(a or 0) end
    if why == "spike" then return ("the price on the %d listed is far above the vendor price: it may be parked or manipulated"):format(a or 0) end
    if why == "flood" then
        return sales and ("you would sell %d a session; the market takes %d (sales of your scans)"):format(b or 0, a or 0)
            or ("you would sell %d a session; %d are listed in all (no sales history yet)"):format(b or 0, listed or (a or 0) * 2)
    end
    return "the price may not hold"
end
local function Volatile(r) return (r.volatile or 0) >= (Farm.VOLATILE_SHARE or 0.2) end

local function Titles(r, max)
    local names = {}
    for i, t in ipairs(r.types) do
        if i > max then names[#names + 1] = ("+%d more"):format(#r.types - max) break end
        names[#names + 1] = ("%s |cff8b93a0x%d|r"):format(t.name, t.count)
    end
    return Tag(r) .. table.concat(names, "   ")
end

M.AddPage("gather", "Gather", M.ICON.gather, function(p)
    M.Heading(p, L["Gather"], L["The best routes by gold per hour. Pick a profession."])
    P.frame = p

    -- the kinds of route
    local pw = math.floor((W - (#KINDS - 1) * 8) / #KINDS)
    P.pills = {}
    for i, k in ipairs(KINDS) do
        local b = CreateFrame("Button", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
        M.Skin(b)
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
    P.hotSw:SetPoint("TOPLEFT", p, "TOPLEFT", 28, ROW2_Y - 2)
    P.hotText = M.Text(p, 11, "text")
    P.hotText:SetPoint("LEFT", P.hotSw, "RIGHT", 8, 0)
    P.hotText:SetText(L["Find Minerals Optimization"])
    local hotTip = CreateFrame("Frame", nil, p)
    hotTip:SetPoint("TOPLEFT", P.hotSw, "TOPLEFT", 0, 0)
    hotTip:SetPoint("BOTTOMRIGHT", P.hotText, "BOTTOMRIGHT", 0, 0)
    hotTip:EnableMouse(false)
    hotTip:SetScript("OnEnter", function(sw)
        GameTooltip:SetOwner(sw, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(Cfg().kind == "herbalism" and L["Find Herbs Optimization"] or L["Find Minerals Optimization"], 1, 0.82, 0)
        GameTooltip:AddLine((L["The route leads to the middle of hotspots (spawn points within %d yards of each other) instead of to every spawn. Find Minerals or Find Herbs on your minimap shows which of them have a node: gather those, then the arrow points to the next hotspot."]):format(FG.Farm.HotspotYards()), 1, 1, 1, true)
        GameTooltip:AddLine(L["Hotspots go from group to group through the zone and never come back. The estimate assumes every spawn has a node, so it reads lower than the plain route; you save the walks to empty spawns."], 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine(L["Works for Mining and Herbalism. /cap detect on adds \"Node detected\" when you walk up to one."], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    hotTip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    P.hotTip = hotTip
    P.hotSw:HookScript("OnEnter", function() hotTip:GetScript("OnEnter")(hotTip) end)
    P.hotSw:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- the two skills of a hybrid: click for the next skill, right-click for the one before (never both the same)
    P.pick = {}
    for i, role in ipairs({ "primary", "secondary" }) do
        local b = M.Button(p, "", 220, 24)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * 228, ROW2_Y)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.label:SetFont(M.FONT, 12, "")
        b:SetScript("OnClick", function(_, btn)
            local cfg = Cfg()
            HybridPair()
            local other = role == "primary" and cfg.secondary or cfg.primary
            local at = 1
            for k, v in ipairs(SKILLS) do if v == cfg[role] then at = k end end
            repeat
                at = (at + (btn == "RightButton" and -2 or 0)) % #SKILLS + 1
            until SKILLS[at] ~= other
            cfg[role] = SKILLS[at]
            cfg.sel = nil
            P.Refresh()
        end)
        b.tip = role == "primary"
            and L["Primary skill: the route is built round its spawns. Click for the next skill, right-click for the one before."]
            or L["Secondary skill: gathered inside the Primary's hotspots, with hotspots of its own only where it pays as well. Click for the next skill, right-click for the one before."]
        b:Hide()
        P.pick[role] = b
    end

    -- Combat: the target item (click: the list; right-click: any item again)
    P.target = M.Button(p, "", 260, 24)
    P.target:SetPoint("TOPLEFT", p, "TOPLEFT", 28, ROW2_Y)
    P.target:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    P.target.label:SetFont(M.FONT, 12, "")
    P.target.tip = L["Target item: only the mobs that drop it, and how many an hour each route gives. Click to pick one, right-click for any item. With Skinning, a mob is also skinned where the skin pays for its time."]
    P.target:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then
            Cfg().item = nil; Cfg().sel = nil
            P.pickList:Hide()
            P.Refresh()
            return
        end
        P.pickList:SetShown(not P.pickList:IsShown())
    end)
    P.target:Hide()
    P.skinNote = M.Text(p, 10, "mute")
    P.skinNote:SetPoint("LEFT", P.target, "RIGHT", 12, 0)
    P.skinNote:SetWidth(210)

    -- the list of target items: search, then click one
    local pl = M.Panel(p, "panel", "gold")
    pl:SetSize(330, 318)
    pl:SetPoint("TOPLEFT", P.target, "BOTTOMLEFT", 0, -4)
    pl:SetFrameStrata("DIALOG")
    pl:EnableMouse(true)
    pl:Hide()
    P.pickList = pl
    local sbox = M.Panel(pl, "track", "border")
    sbox:SetSize(306, 26)
    sbox:SetPoint("TOPLEFT", pl, "TOPLEFT", 12, -10)
    local eb = CreateFrame("EditBox", nil, sbox)
    eb:SetPoint("TOPLEFT", 8, -3); eb:SetPoint("BOTTOMRIGHT", -8, 3)
    eb:SetFont(M.FONT, 12, "")
    eb:SetTextColor(M.RGB("text"))
    eb:SetAutoFocus(false)
    local hint = M.Text(sbox, 12, "dim")
    hint:SetPoint("LEFT", 10, 0)
    hint:SetText(L["Search an item..."])
    eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(e) e:ClearFocus() end)
    eb:SetScript("OnTextChanged", function(e) hint:SetShown(e:GetText() == ""); P.FillPicker() end)
    P.pickSearch = eb
    P.pickItems = M.List(pl, 312, 270, 30, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.1)
        r.sel = r:CreateTexture(nil, "BACKGROUND")
        r.sel:SetAllPoints(); r.sel:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.16)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 11, "text"); r.name:SetPoint("TOPLEFT", 32, -2); r.name:SetWidth(180)
        r.sub = M.Text(r, 9, "mute"); r.sub:SetPoint("TOPLEFT", 32, -15); r.sub:SetWidth(260)
        r.value = M.Text(r, 11, "text", "RIGHT"); r.value:SetPoint("TOPRIGHT", -4, -2); r.value:SetWidth(90)
        r:SetScript("OnClick", function(s2)
            Cfg().item = s2.id or nil; Cfg().sel = nil
            P.pickList:Hide()
            P.Refresh()
        end)
        r:SetScript("OnEnter", function(s2)
            if not s2.id then return end
            GameTooltip:SetOwner(s2, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(s2.id)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, e)
        r.id = e.id
        r.sel:SetShown((Cfg().item or false) == (e.id or false))
        if not e.id then
            r.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
            r.name:SetText(L["Any item"])
            r.sub:SetText(L["the best gold per hour, from everything the mobs drop"])
            r.value:SetText("")
            return
        end
        r.icon:SetTexture(FG:ItemIcon(e.id))
        r.name:SetText(FG:ItemName(e.id))
        r.sub:SetText((L["best %.1f%% a kill (%s, level %d)  |  %d %s"]):format(e.best * 100, e.bestMob, e.level, e.mobs, e.mobs == 1 and "mob" or "mobs"))
        r.value:SetText(Money(e.unit))
    end)
    P.pickItems:SetPoint("TOPLEFT", pl, "TOPLEFT", 10, -42)
    function P.FillPicker(keep)
        local q = (P.pickSearch:GetText() or ""):lower()
        local data = { { id = nil } }
        for _, e in ipairs(Farm.CombatItems()) do
            if q == "" or FG:ItemName(e.id):lower():find(q, 1, true) then data[#data + 1] = e end
        end
        P.pickItems:SetData(data, keep)
    end
    pl:SetScript("OnShow", function() P.FillPicker() end)
    p:HookScript("OnHide", function() pl:Hide() end)

    -- filters
    P.skillSw = M.Switch(p, function() return Cfg().onlySkill end, function(v) Cfg().onlySkill = v; Cfg().sel = nil; P.Refresh() end)
    P.skillSw:SetPoint("TOPLEFT", p, "TOPLEFT", 28, ROW3_Y)
    P.skillText = M.Text(p, 11, "text")
    P.skillText:SetPoint("LEFT", P.skillSw, "RIGHT", 8, 0)
    local mountText = M.Text(p, 11, "mute")
    mountText:SetPoint("TOPRIGHT", p, "TOPRIGHT", -262, ROW2_Y - 7)
    mountText:SetText(L["Travel"])
    P.mount = M.Segments(p, { { "auto", L["Auto"] }, { "off", L["On foot"] }, { "on", L["Mounted"] } },
        function() return Cfg().mount end, function(v) Cfg().mount = v; Cfg().sel = nil; P.Refresh() end, 228)
    P.mount:SetPoint("TOPRIGHT", p, "TOPRIGHT", -26, ROW2_Y + 1)
    -- what the three mean (the level alone never makes a character mounted: many have no mount yet)
    local mountTip = CreateFrame("Frame", nil, p)
    mountTip:SetAllPoints(mountText)
    mountTip:EnableMouse(true)
    mountTip:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Travel"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Auto: on your mount when you have one, else on foot at your own run speed."], 1, 1, 1, true)
        GameTooltip:AddLine(L["On foot: always on foot."], 1, 1, 1, true)
        GameTooltip:AddLine(L["Mounted: as if you had a mount (160% at level 40, 200% at 60): to see what one would bring."], 1, 1, 1, true)
        local run = FG.RunSpeed and FG:RunSpeed() or 7
        local ms = FG.MountSpeedFor and FG:MountSpeedFor()
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine((L["Your run speed: %.1f yards a second (%d%%)"]):format(run, math.floor(run / 7 * 100 + 0.5)), 0.7, 0.7, 0.7)
        GameTooltip:AddLine(ms and (L["Your mount: %.1f yards a second (%d%%)"]):format(ms, math.floor(ms / 7 * 100 + 0.5)) or L["No mount found on this character"], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    mountTip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- the table
    local header = CreateFrame("Frame", nil, p)
    header:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -198)
    header:SetSize(W, 22)
    local bar = header:CreateTexture(nil, "BACKGROUND")
    bar:SetAllPoints(); bar:SetColorTexture(M.RGB("panel"))
    local function Head(text, x, w, just)
        local fs = M.Text(header, 10, "mute", just)
        fs:SetPoint("LEFT", x, 0); fs:SetWidth(w)
        fs:SetText(text)
        return fs
    end
    Head(L["ROUTE"], 40, 300)
    P.headNodes = Head(L["NODES"], W - 284, 60, "RIGHT")
    Head(L["TIME"], W - 218, 84, "RIGHT")
    Head(L["GOLD / HOUR"], W - 128, 108, "RIGHT")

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
        r:SetScript("OnEnter", function(s)
            local rt = s.route
            if not (rt and rt.risky) then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine((L["Prices that may not hold: %d%% of this route's value"]):format(math.floor((rt.volatile or 0) * 100 + 0.5)), 1, 0.7, 0.3)
            GameTooltip:AddLine(L["The route is valued at each item's lowest listing; these may sell for less."], 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine(" ")
            for _, x in ipairs(rt.risky) do
                GameTooltip:AddLine(FG:ItemName(x.id), 1, 0.82, 0)
                GameTooltip:AddLine("  " .. RiskText(x.why, x.a, x.b, x.sales, x.listed), 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
        local what = route.loop and (route.small and "   |cffd9b04dsmall area (under 15 beasts)|r" or (route.hotspots and "   |cff8b93a0hotspot loop|r" or "   |cff8b93a0loop|r"))
            or (route.hotspots and "   |cff8b93a0hotspots|r" or "   |cff8b93a0one pass|r")
        if route.dungeon then
            lv = ("  |cff8b93a0(beasts up to level %d)|r"):format(route.topLevel or 0)
            what = "   " .. TAG_COLOR .. "clear run, 5 an hour: slow and dangerous|r"
        elseif route.elite then
            what = "   " .. TAG_COLOR .. "elite hunt: slow and dangerous|r"
        end
        r.sub:SetText(route.zoneName .. lv .. what .. P.Split(route) .. (route.kind == "combat" and ItemsLine(route, 2) or "")
            .. (Volatile(route) and ("   " .. WARN .. L[" |cffffb347prices may not hold|r"]) or ""))
        r.nodes:SetText(route.nodes)
        r.lap:SetText(FG.FormatDuration and FG.FormatDuration(route.lap) or (math.floor(route.lap / 60 + 0.5) .. L[" min"]))
        r.gph:SetText(Money(route.gph))
        r.sel:SetShown(Cfg().sel == route.key)
    end)
    P.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -222)
    M.Backing(p, 20, -192, W + 16, 206)

    P.empty = M.Text(p, 13, "mute", "CENTER")
    P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 0)

    ---------------------------------------------------------------- the selected route
    local d = M.Panel(p, "panel", "border")
    d:SetSize(W, 148)
    d:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -404)
    P.detail = d
    d.tiles = {}
    local labels = { L["GOLD / HOUR"], L["LAP"], L["VALUE PER LAP"], L["BACK EACH LAP"] }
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

    d.start = M.Button(d, L["Start route"], 190, 34, true)
    d.start:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -12)
    d.start:SetScript("OnClick", function()
        local r = P.selected
        if not r then return end
        if FG.FarmRun and FG.FarmRun.Start then FG.FarmRun.Start(r) else FG:Print(L["The route runner is not loaded."]) end
    end)
    d.map = M.Button(d, L["Preview route"], 190, 26)
    d.map:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -54)
    -- the button previews the selected route on the map, and while it is on the map it stops the preview
    function P.PreviewLabel()
        local run = FG.FarmRun
        local on = run and run.IsPreviewing and P.selected and run.IsPreviewing(P.selected)
        d.map:SetLabel(on and L["Stop Preview"] or L["Preview route"])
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
    local md = M.Button(p, L["Map data"], 96, 24)
    md:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28, -52)
    md.tip = L["The ground the add-on knows from where players walked: routes use it to go round mountains. Share yours and import others."]
    md:SetScript("OnClick", function() if FG.TerrainUI then FG.TerrainUI.Open() end end)
    d.rebuild = M.Button(d, L["Recalculate"], 190, 26)
    d.rebuild:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -86)
    d.rebuild.tip = L["Work the routes out again from the current prices."]
    d.rebuild:SetScript("OnClick", function() P.Load(true) end)
    d.drops = M.Button(d, L["Show drops"], 190, 24)
    d.drops:SetPoint("TOPRIGHT", d, "TOPRIGHT", -12, -118)
    d.drops.tip = L["Every item this route gives: its chance per node or kill, how many an hour and the gold an hour it adds."]
    d.drops:SetScript("OnClick", function()
        if P.drops:IsShown() and P.drops.route == P.selected then P.drops:Hide() return end
        P.ShowDrops(P.selected)
    end)

    ---------------------------------------------------------------- the drops of the selected route
    local DW, DROW = 640, 26
    local dp = M.Panel(p, "bg", "gold")
    dp:SetSize(DW, 440)                                  -- (twelve rows, and under them a note of up to two lines)
    dp:SetPoint("CENTER", p, "CENTER", 0, -10)
    dp:SetFrameStrata("DIALOG")
    dp:EnableMouse(true)
    dp:Hide()
    P.drops = dp
    dp.title = M.Text(dp, 14, "gold")
    dp.title:SetPoint("TOPLEFT", 16, -14); dp.title:SetWidth(DW - 130)
    dp.sub = M.Text(dp, 10, "mute")
    dp.sub:SetPoint("TOPLEFT", 16, -34); dp.sub:SetWidth(DW - 130)
    local close = M.Button(dp, L["Close"], 80, 24)
    close:SetPoint("TOPRIGHT", -14, -12)
    close:SetScript("OnClick", function() dp:Hide() end)
    local dh = CreateFrame("Frame", nil, dp)
    dh:SetPoint("TOPLEFT", 12, -56); dh:SetSize(DW - 24, 20)
    local dhb = dh:CreateTexture(nil, "BACKGROUND")
    dhb:SetAllPoints(); dhb:SetColorTexture(M.RGB("panel"))
    local COLS = { { L["ITEM"], 34, 210, "LEFT" }, { L["CHANCE"], 250, 92, "RIGHT" }, { L["PER HOUR"], 346, 70, "RIGHT" }, { L["GOLD / HOUR"], 420, 92, "RIGHT" },
                   { L["SHARE"], 524, 80, "LEFT" } }
    for _, c in ipairs(COLS) do
        local fs = M.Text(dh, 10, "mute", c[4])
        fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3]); fs:SetText(c[1])
    end
    dp.list = M.List(dp, DW - 24, 12 * DROW, DROW, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.08)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20); r.icon:SetPoint("LEFT", 6, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.cells = {}
        for k, c in ipairs(COLS) do
            if k < 5 then
                local fs = M.Text(r, 11, k == 1 and "text" or (k == 4 and "gold" or "text"), c[4])
                fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3])
                r.cells[k] = fs
            end
        end
        r.track = r:CreateTexture(nil, "ARTWORK")
        r.track:SetPoint("LEFT", COLS[5][2], 0); r.track:SetSize(COLS[5][3], 8)
        r.track:SetColorTexture(M.RGB("track"))
        r.bar = r:CreateTexture(nil, "OVERLAY")
        r.bar:SetPoint("LEFT", r.track, "LEFT", 0, 0); r.bar:SetHeight(8)
        r.bar:SetColorTexture(M.RGB("gold"))
        r.pct = M.Text(r, 10, "mute", "RIGHT")
        r.pct:SetPoint("RIGHT", r, "RIGHT", -2, 0); r.pct:SetWidth(32)
        r:SetScript("OnEnter", function(s)
            local e = s.entry
            if not e then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            if e.id then GameTooltip:SetItemByID(e.id) else GameTooltip:AddLine(s.cells[1]:GetText() or "", 1, 0.82, 0) end
            if e.risk then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L["Price may not hold: "] .. RiskText(e.risk, e.riskA, e.riskB, e.riskSales, e.riskListed), 1, 0.7, 0.3, true)
            end
            if e.sources then
                GameTooltip:AddLine(" ")
                for k, src in ipairs(e.sources) do
                    if k > 8 then GameTooltip:AddLine((L["+ %d more"]):format(#e.sources - 8), 0.6, 0.6, 0.6) break end
                    GameTooltip:AddDoubleLine(src.name, P.Chance(src.rate, e.per), 1, 1, 1, 1, 0.82, 0)
                end
            elseif e.note then
                GameTooltip:AddLine(e.note, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, e)
        r.entry = e
        r.icon:SetTexture(e.id and FG:ItemIcon(e.id) or "Interface\\Icons\\INV_Misc_Bag_10")
        r.cells[1]:SetText(e.id and (FG:ColoredItemName(e.id) .. (e.risk and (" " .. WARN) or "")) or e.label)
        r.cells[2]:SetText(e.id and P.Chance(e.chance, e.per) or "")
        r.cells[3]:SetText(e.id and (e.perHour >= 10 and ("%d"):format(math.floor(e.perHour + 0.5)) or ("%.1f"):format(e.perHour)) or "")
        r.cells[4]:SetText(Money(math.floor(e.gph + 0.5)))
        local share = P.drops.total > 0 and e.gph / P.drops.total or 0
        r.bar:SetWidth(math.max(0.001, COLS[5][3] * math.min(1, share)))
        r.bar:SetShown(share > 0.002)
        r.pct:SetText(("%d%%"):format(math.floor(share * 100 + 0.5)))
    end)
    dp.list:SetPoint("TOPLEFT", dp, "TOPLEFT", 12, -78)
    dp.note = M.Text(dp, 10, "mute")
    dp.note:SetPoint("BOTTOMLEFT", 16, 12); dp.note:SetWidth(DW - 32)
    dp.note:SetWordWrap(true)
    p:HookScript("OnHide", function() dp:Hide() end)

    -- "4.5% a kill", "0.08% a node", "x2.6 a node" (several of it every time)
    function P.Chance(rate, per)
        rate = rate or 0
        if rate >= 1 then return ("x%.1f a %s"):format(rate, per or "node") end
        local pct = rate * 100
        return ((pct < 0.1 and "%.2f%%" or (pct < 10 and "%.1f%%" or "%d%%")) .. " a %s"):format(pct < 10 and pct or math.floor(pct + 0.5), per or "node")
    end

    function P.ShowDrops(route)
        local dr = route and Farm.RouteDrops(route)
        if not dr then dp:Hide() return end
        local same = dp.route == route and dp:IsShown()
        dp.route = route
        dp.total = dr.total
        local names = {}
        for i, t in ipairs(route.types) do
            if i > 3 then names[#names + 1] = ("+%d more"):format(#route.types - 3) break end
            names[#names + 1] = t.name
        end
        dp.title:SetText((L["Drops: %s  |cff8b93a0(%s)|r"]):format(route.zoneName or "?", table.concat(names, ", ")))
        local per = route.loop and (route.dungeon and "run" or "lap") or "pass"
        dp.sub:SetText((L["%s an hour in all   |   %d %s a %s   |   chances are per %s, at today's prices"]):format(Money(route.gph),
            route.nodes or 0, route.kind == "combat" and "mobs" or ((route.kind == "skinning") and "beasts" or "spawns"), per,
            (dr.items[1] and dr.items[1].per) or "node"))
        local data = {}
        for _, e in ipairs(dr.items) do if e.gph >= 0.5 or e.perHour >= 0.05 then data[#data + 1] = e end end
        if dr.other >= 0.5 then
            data[#data + 1] = { label = L["|cff8b93a0Other drops (rare world drops and gear, at vendor price)|r"], gph = dr.other,
                                note = L["Drops too rare to list one by one, and random green and better gear (only a few of each sell on the Auction House), counted at what a vendor pays."] }
        end
        dp.list:SetData(data, same)
        local bits = {}
        if (route.eff or 1) < 0.98 then bits[#bits + 1] = ("only %d%% of the spawns are back each lap"):format(math.floor((route.eff or 1) * 100 + 0.5)) end
        local nRisk = 0
        for _, e in ipairs(dr.items) do if e.risk then nRisk = nRisk + 1 end end
        if nRisk > 0 then bits[#bits + 1] = ("%s %d %s may not hold (hover for why)"):format(WARN, nRisk, nRisk == 1 and "price" or "prices") end
        if math.abs(dr.factor - 1) > 0.02 then
            bits[#bits + 1] = ("the gold an hour of each item is scaled x%.2f by your own runs' correction"):format(dr.factor)
        end
        bits[#bits + 1] = "prices are the lowest listing after the cut; hover an item for the chance from each node or mob"
        dp.note:SetText(table.concat(bits, "   |   "))
        dp:Show()
    end

    P.autoLoad = {}
    P.loadBtn = M.Button(p, L["Load routes"], 190, 36, true)
    P.loadBtn:SetPoint("CENTER", P.list, "CENTER", 0, -34)
    P.loadBtn:SetScript("OnClick", function() P.Load(false) end)
    P.loadBtn:Hide()
    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 12)

    ---------------------------------------------------------------- behaviour
    -- a hybrid route: how its value divides between the professions ("Mining 38%  Herbalism 62%")
    function P.Split(route)
        if not Farm.HYBRID[route.kind] then return "" end
        local by, total = {}, 0
        for _, t in ipairs(route.types or {}) do
            if t.kind then
                local v = (t.value or 0) * (t.count or 0)
                by[t.kind] = (by[t.kind] or 0) + v
                total = total + v
            end
        end
        if total <= 0 then return "" end
        local bits = {}
        for _, part in ipairs(Farm.HYBRID[route.kind]) do
            bits[#bits + 1] = ("%s %d%%"):format(Farm.KindLabel(part), math.floor((by[part] or 0) / total * 100 + 0.5))
        end
        return "   |cff8b93a0" .. table.concat(bits, "  ") .. "|r"
    end
    -- "! 62% of the value from prices that may not hold (Essence of Water: ...)"
    function P.RiskNote(route)
        local x = route.risky and route.risky[1]
        local more = route.risky and #route.risky > 1 and (" +%d more"):format(#route.risky - 1) or ""
        return ("%s |cffffb347%d%% of the value from prices that may not hold|r%s"):format(WARN, math.floor((route.volatile or 0) * 100 + 0.5),
            x and (" (%s: %s%s)"):format(FG:ItemName(x.id), RiskText(x.why, x.a, x.b, x.sales, x.listed), more) or "")
    end

    function P.Select(route)
        P.selected = route
        if P.PreviewLabel then P.PreviewLabel() end
        P.list:Update()
        local d2 = P.detail
        d2:SetShown(route ~= nil)
        if P.drops:IsShown() then if route then P.ShowDrops(route) else P.drops:Hide() end end      -- (follows the selection)
        if not route then return end
        -- a loop (skinning) is told in laps and how many beasts are back each lap; a pass in the time it takes and its stops
        local loop = route.loop
        local dun = route.dungeon
        d2.tiles[2].label:SetText(dun and "RUN" or (loop and "LAP" or L["PASS TIME"]))
        d2.tiles[3].label:SetText(dun and L["VALUE PER RUN"] or (loop and L["VALUE PER LAP"] or L["VALUE PER PASS"]))
        d2.tiles[4].label:SetText(dun and L["RUNS AN HOUR"] or (loop and L["BACK EACH LAP"] or "STOPS"))
        d2.tiles[1].value:SetText(Money(route.gph))
        d2.tiles[2].value:SetText(FG.FormatDuration and FG.FormatDuration(dun and (route.run or route.lap) or route.lap) or (math.floor(route.lap / 60 + 0.5) .. L[" min"]))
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
                fs:SetText((L["|cff8b93a0+ %d more kinds on this route|r"]):format(#route.types - 2))
                fs:Show()
            elseif t then
                local skill = t.req and t.req > 1 and ("  |cff8b93a0skill %d|r"):format(t.req) or ""
                if route.kind == "combat" then
                    local top = t.parts and t.parts[1]
                    skill = ("  |cff8b93a0level %s%s|r"):format(t.level or "?",
                        top and (", mostly %s (%.1f%% a kill)"):format(FG:ItemName(top.id), top.rate * 100) or "")
                end
                local extra = route.kind ~= "combat" and (t.chance or 0) > 0 and t.value > 0 and (t.chance / t.value) >= 0.02
                    and ("  |cff8b93a0%d%% from chance drops|r"):format(math.floor(t.chance / t.value * 100 + 0.5)) or ""
                fs:SetText((L["|cffe8e6dc%s|r  |cff8b93a0x%d|r   %s each%s%s"]):format(t.name, t.count, Money(t.value), skill, extra))
                fs:Show()
            else
                fs:Hide()
            end
        end
        -- short: the long wording does not fit under the targets
        local parts
        if route.dungeon or route.elite then
            -- the danger first: solo at your level, about this many deaths an hour (their time is already in the gold per hour)
            local danger = TAG_COLOR .. ("%.1f deaths an hour solo"):format(route.deaths or 0) .. "|r"
            if route.dungeon then
                parts = { danger, ("%d beasts a clear (estimated)"):format(route.nodes or 0), "times include fights, rest after elites and resets" }
                if (route.run or 0) < (route.lap or 0) then parts[#parts + 1] = "the 5 instances an hour limit sets the pace" end
            else
                parts = { danger, ("hunt loop: %d stops, %d yards, %s"):format(route.stops, math.floor(route.yards), route.mount and "mounted" or "on foot"),
                          "times include rest after each elite" }
            end
            if Volatile(route) then table.insert(parts, 2, P.RiskNote(route)) end
            d2.note:SetText(table.concat(parts, "  |  "))
            return
        end
        parts = { ("%s: %d stops, %d yards, %s"):format(route.loop and (route.hotspots and "hotspot loop" or "loop") or (route.hotspots and "hotspots" or "one pass"), route.stops, math.floor(route.yards),
            route.mount and "mounted" or "on foot") }
        if route.loop then parts[#parts + 1] = ("%d %s"):format(route.nodes or 0, route.kind == "combat" and "mobs" or "beasts") end
        if route.kind == "combat" then parts[#parts + 1] = "coin not counted, random gear at vendor price" end
        if route.hybrid and Farm.HYBRID[route.kind] then
            parts[#parts + 1] = ("%d of them for %s alone"):format(route.secondaryHotspots or 0, Farm.KindLabel(Farm.HYBRID[route.kind][2]))
        end
        parts[#parts + 1] = ("times include %dx downtime"):format(Farm.DOWNTIME or 1)
        if route.loop and (route.eff or 1) < 0.95 then parts[#parts + 1] = ("only %d%% of the beasts are back by the next lap"):format(math.floor(route.eff * 100 + 0.5)) end
        if Volatile(route) then table.insert(parts, 1, P.RiskNote(route)) end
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
        local gatherKind = kind.key == "mining" or kind.key == "herbalism"
        if kind.hybrid then
            local a, b = HybridPair()
            P.pick.primary:SetLabel(L["|cff8b93a0Primary:|r  "] .. Farm.KindLabel(a))
            P.pick.secondary:SetLabel(L["|cff8b93a0Secondary:|r  "] .. Farm.KindLabel(b))
        end
        P.pick.primary:SetShown(kind.hybrid == true); P.pick.secondary:SetShown(kind.hybrid == true)
        local combat = kind.combat == true
        P.target:SetShown(combat); P.skinNote:SetShown(combat)
        if not combat then P.pickList:Hide() end
        if combat then
            local item = cfg.item
            P.target:SetLabel(L["|cff8b93a0Target:|r  "] .. (item and FG:ItemName(item) or L["Any item"]))
            local sr = FG:GatherRank("skinning")
            P.skinNote:SetText(sr and (L["Skins counted  |cff8b93a0(Skinning %d)|r"]):format(sr) or L["Loot only  |cff8b93a0(no Skinning)|r"])
        end
        -- the hover area over the switch's label goes too, or it sits on top of the combat Target button and takes its clicks
        P.hotSw:SetShown(gatherKind); P.hotText:SetShown(gatherKind); P.hotTip:SetShown(gatherKind)
        P.hotText:SetText(kind.key == "herbalism" and L["Find Herbs Optimization"] or L["Find Minerals Optimization"])
        local lvl = UnitLevel and UnitLevel("player") or 0
        if combat then
            P.skillText:SetText((L["Only my level  |cff8b93a0(level %d)|r"]):format(lvl))
        elseif kind.hybrid then
            local bits = {}
            for _, part in ipairs(Farm.HYBRID[RouteKind()]) do
                local r2 = FG:GatherRank(part)
                local label = Farm.KindLabel(part)
                bits[#bits + 1] = r2 and (label .. " " .. r2) or (label .. " not learned")
            end
            P.skillText:SetText((L["Only my skill and level  |cff8b93a0(%s, level %d)|r"]):format(table.concat(bits, ", "), lvl))
        else
            local rank = FG:GatherRank(kind.key)
            P.skillText:SetText(rank and (L["Only my skill and level  |cff8b93a0(%s %d, level %d)|r"]):format(kind.label, rank, lvl)
                or (L["Only my skill and level  |cff8b93a0(%s not learned yet, level %d)|r"]):format(kind.label, lvl))
        end
        P.headNodes:SetText(({ nodes = L["NODES"], plants = L["PLANTS"], beasts = L["BEASTS"], spawns = L["SPAWNS"], mobs = L["MOBS"] })[kind.noun]
            or kind.noun:upper())
        P.loadBtn:Hide()
        if not FG:HasLiveData() then
            P.list:SetData({}, false); P.detail:Hide()
            P.empty:SetText(L["Scan for data...  Open the Auction House and click Full Scan."])
            P.empty:Show(); P.status:SetText("")
            return
        end
        if force then P.Load(true) return end
        -- routes already worked out for these prices and settings come at once; otherwise nothing is worked out until you ask
        -- (after the first time for a profession, changing a filter works them out again by itself)
        local routes = Farm.Cached(RouteKind(), Opts())
        if routes then token = token + 1; P.Show(routes) return end           -- (a build still running for another tab is not drawn here)
        if P.autoLoad[RouteKind()] then P.Load(false) return end
        token = token + 1
        P.list:SetData({}, false)
        P.detail:Hide()
        local what = kind.hybrid and Farm.KindLabel(RouteKind()) or kind.label
        if kind.combat and cfg.item then what = "Combat (" .. FG:ItemName(cfg.item) .. ")" end
        P.empty:SetText((L["The %s routes are not worked out yet for the current prices.\nIt takes a little while and the game may stutter."]):format(what))
        P.empty:SetWordWrap(true)
        P.empty:SetWidth(420)
        P.empty:ClearAllPoints()
        P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 26)
        P.empty:Show()
        P.loadBtn:Show()
        P.status:SetText(L["Prices: "] .. FG:SourceDescription())
    end

    function P.Show(routes)
        local cfg = Cfg()
        for i, r in ipairs(routes) do r.key = r.zone .. ":" .. (r.types[1] and r.types[1].name or i) .. ":" .. i end
        P.loadBtn:Hide()
        local same = P.shownRoutes == routes and #P.list.data == #routes
        P.shownRoutes = routes
        P.list:SetData(routes, same)
        P.empty:SetShown(#routes == 0)
        P.empty:ClearAllPoints(); P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 0)
        if #routes == 0 then
            local item = cfg.kind == "combat" and cfg.item
            P.empty:SetText(item and (L["No mob that drops %s makes a route for this filter. Turn off 'Only my level', or pick another item."]):format(FG:ItemName(item))
                or L["No routes for this filter. Turn off 'Only my skill and level' to see them all."])
        end
        -- a route asked for from elsewhere (Today's Planner): the same route, or the one of the same zone and first target
        local want = FG.GatherWant
        if want and #routes > 0 and want.kind == cfg.kind then
            FG.GatherWant = nil
            for _, r in ipairs(routes) do
                local first = r.types and r.types[1] and r.types[1].name
                if r == want.route or (r.zone == want.zone and first == want.name and (r.dungeon and true or false) == want.dungeon) then
                    cfg.sel = r.key
                    break
                end
            end
        end
        local pick, at
        for i, r in ipairs(routes) do if r.key == cfg.sel then pick, at = r, i end end
        if not pick and routes[1] then pick, at = routes[1], 1; cfg.sel = routes[1].key end     -- (the one shown is the one lit)
        if at then P.list:ScrollTo(at) end
        P.Select(pick)
        P.status:SetText((L["%d routes   |   Prices: %s"]):format(#routes, FG:SourceDescription()))
    end

    function P.Load(force)
        local rk = RouteKind()
        P.autoLoad[rk] = true
        P.loadBtn:Hide()
        token = token + 1
        local mine = token
        P.list:SetData({}, false)
        P.detail:Hide()
        P.empty:ClearAllPoints(); P.empty:SetPoint("CENTER", P.list, "CENTER", 0, 0)
        P.empty:SetText(L["Working out the routes..."])
        P.empty:Show()
        P.status:SetText(L["Prices: "] .. FG:SourceDescription())
        if force then Farm.Invalidate(rk) end
        local ticker
        ticker = C_Timer.NewTicker(0.4, function()
            local pr = Farm.progress
            if mine ~= token then ticker:Cancel() return end
            if pr and pr.kind == rk then
                P.empty:SetText((L["Working out the routes...  %d of %d zones"]):format(pr.done, pr.total))
            end
        end)
        Farm.Routes(rk, Opts(), function(routes)
            ticker:Cancel()
            -- (a build that finished after you picked another kind is kept for that kind, not drawn into the tab on screen)
            if mine ~= token or RouteKind() ~= rk or not p:IsVisible() then return end
            P.Show(routes)
        end)
    end

    local obj = {}
    function obj:Refresh(why)
        if why == "names" then
            P.list:Update()
            if P.selected then P.Select(P.selected) end                  -- (the details; Show drops too, in place)
            if P.pickList:IsShown() then P.FillPicker(true) end
            local cfg = Cfg()
            if cfg.kind == "combat" and cfg.item then P.target:SetLabel(L["|cff8b93a0Target:|r  "] .. FG:ItemName(cfg.item)) end
            return
        end
        P.Refresh()
    end
    return obj
end, 5)
