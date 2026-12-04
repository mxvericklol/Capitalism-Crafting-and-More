-- Capitalism!: "Show Recipe Location" dialog (drawn with the theme's widgets: Modern or Classic, Modern/Theme.lua)
-- D.recipeSrc[recipeId] = { recipeItemId (0 = none), "Pattern: Name", { source, ... } }
-- source = { kind, id, name, minLevel, maxLevel, {zoneIds}, classification, value, boss [, headline] }
--   kind: "d" dropped by (value = drop chance 0-1)      "v" sold by (value = copper cost)
--         "q" quest reward (minLevel = quest level)     "o" found in an object (value = chance)
--         "c" found inside an item (value = chance)     "p" pick-pocketed from (value = chance)
--         "t" taught by a trainer                       "w" world drop (zones only)
--         "g" free text (name = text, headline = first line)
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local W, H = 470, 466
local MAX_ROWS = 4
local PAD = 24

local GRAY = "|cff9a9a9a"
local WHITE = "|cffffffff"
local GOLD = "|cffffd100"
local CYAN = "|cff66ccff"
local GREEN = "|cff40e040"
local ORANGE = "|cffff8a30"
local RED = "|cffff4a4a"

local KIND = {
    d = { head = "Dropped by",         short = "Drop",       color = "|cffff6a4d" },
    v = { head = "Purchased from",     short = "Vendor",     color = "|cff40e040" },
    q = { head = "Quest reward from",  short = "Quest",      color = "|cffffd100" },
    o = { head = "Found in",           short = "Container",  color = "|cffc08040" },
    c = { head = "Found inside",       short = "Container",  color = "|cffc08040" },
    p = { head = "Pick-pocketed from", short = "Pickpocket", color = "|cffb080ff" },
    t = { head = "Taught by",          short = "Trainer",    color = "|cff66ccff" },
    w = { head = "World drop in",      short = "World drop", color = "|cffff9fe0" },
    g = { head = "Source",             short = "Source",     color = "|cffaaaaaa" },
}

---------------------------------------------------------------------------
-- Small formatting helpers
---------------------------------------------------------------------------
local function Classification(s)
    if s[9] == 1 then return " " .. RED .. "[Boss]|r" end
    if s[7] == 1 then return " " .. ORANGE .. "[Elite]|r" end
    if s[7] == 2 then return " " .. ORANGE .. "[Rare Elite]|r" end
    if s[7] == 4 then return " |cffc0c0ff[Rare]|r" end
    return ""
end

local function MaxLevel(s)
    local a, b = s[4], s[5]
    if b and b > 0 then return b end
    if a and a > 0 then return a end
    return nil
end

local function DiffColor(lvl)
    local me = UnitLevel and UnitLevel("player") or 60
    local d = lvl - me
    if d >= 5 then return "|cffff2020" end
    if d >= 3 then return "|cffff8000" end
    if d >= -2 then return "|cffffff00" end
    return "|cff40c040"
end

local function LevelText(s)
    local a, b = s[4], s[5]
    if not a or a <= 0 then return nil end
    local txt = (b and b > a) and (a .. "-" .. b) or tostring(a)
    return DiffColor(MaxLevel(s)) .. txt .. "|r"
end

local function ZoneText(s)
    if not s[6] or #s[6] == 0 then return nil end
    return CYAN .. FG:ZoneList(s[6], 3) .. "|r"
end

local function ChanceInfo(v)
    if not v or v <= 0 then return nil end
    local p = v * 100
    local color = (p < 1 and RED) or (p < 5 and ORANGE) or (p < 15 and "|cffffff00") or GREEN
    local txt = p < 0.1 and "< 0.1%" or string.format("%.1f%%", p)
    local oneIn = math.floor(1 / v + 0.5)
    return color .. txt .. "|r" .. (oneIn > 1 and (GRAY .. "   (about 1 in " .. oneIn .. ")|r") or "")
end

local FACTION_TAG = { [1] = " |cff4da6ff[Alliance]|r", [2] = " |cffff5050[Horde]|r" }

-- the sources of a recipe, the player's own faction (and neutral ones) first; each entry = { s = source, fac = 0/1/2 }
function FG:OrderedSources(data)
    local list = {}
    local mine = self:PlayerFaction()
    for i, s in ipairs(data and data[3] or {}) do
        list[#list + 1] = { s = s, fac = (data[4] and data[4][i]) or 0, i = i }
    end
    if mine then
        table.sort(list, function(a, b)
            local ra = (a.fac == 0 or a.fac == mine) and 0 or 1
            local rb = (b.fac == 0 or b.fac == mine) and 0 or 1
            if ra ~= rb then return ra < rb end
            return a.i < b.i
        end)
    end
    return list
end

local function RowText(s, fac)
    local k = KIND[s[1]] or KIND.g
    local out = k.color .. k.short .. "|r  " .. WHITE .. (s[3] ~= "" and s[3] or "?") .. "|r" .. (FACTION_TAG[fac or 0] or "")
    local bits = {}
    local lvl = LevelText(s)
    if (s[1] == "d" or s[1] == "p") and lvl then bits[#bits + 1] = "lvl " .. lvl end
    if s[1] == "v" and s[8] and s[8] > 0 then bits[#bits + 1] = FG.FormatMoney(s[8]) end
    if s[1] ~= "v" and s[1] ~= "q" and s[8] and s[8] > 0 then
        bits[#bits + 1] = string.format("%.1f%%", s[8] * 100)
    end
    if s[1] == "q" and s[11] then bits[#bits + 1] = "from " .. s[11] end
    if s[6] and #s[6] > 0 then bits[#bits + 1] = FG:ZoneName(s[6][1]) end
    if #bits > 0 then out = out .. "  " .. GRAY .. table.concat(bits, " - ") .. "|r" end
    return out
end

-- Shared with the Recipes tab
FG.SourceRowText = RowText
function FG.SourceBrief(s)
    local k = KIND[s[1]] or KIND.g
    local out = k.color .. k.short .. "|r " .. (s[3] ~= "" and s[3] or "?")
    if s[1] == "q" and s[11] then out = out .. " " .. GRAY .. "(" .. s[11] .. ")|r" end
    if (s[1] == "d" or s[1] == "p" or s[1] == "o" or s[1] == "c") and s[8] and s[8] > 0 then
        out = out .. " " .. GRAY .. string.format("%.1f%%", s[8] * 100) .. "|r"
    end
    return out
end

-- one sentence that reads well, with the key words coloured
local function Describe(s)
    local who = WHITE .. (s[3] or "?") .. "|r"
    local zone = s[6] and #s[6] > 0 and (CYAN .. FG:ZoneName(s[6][1]) .. "|r") or nil
    local k = s[1]
    if k == "d" then
        return "Defeat " .. who .. (zone and (" in " .. zone) or "") .. " for a chance to find this recipe on the body."
    elseif k == "v" then
        return "Buy it from " .. who .. (zone and (" in " .. zone) or "") .. "."
    elseif k == "t" then
        return "Visit " .. who .. (zone and (" in " .. zone) or "") .. " to learn it for a small fee."
    elseif k == "q" then
        if s[13] then return s[13] end        -- quest that starts from an item: the full story is stored
        if s[11] then
            return "Complete the quest " .. who .. ", given by " .. WHITE .. s[11] .. "|r" ..
                (zone and (" in " .. zone) or "") .. ", to receive it."
        end
        return "Complete the quest " .. who .. " to receive it."
    elseif k == "p" then
        return "Pick the pocket of " .. who .. (zone and (" in " .. zone) or "") .. " for a chance at it."
    elseif k == "o" then
        return "Open " .. who .. (zone and (" in " .. zone) or "") .. " to find it."
    elseif k == "c" then
        return "Open " .. who .. " to find it inside."
    elseif k == "w" then
        return "It can drop from enemies" .. (zone and (" around " .. zone) or "") .. "; there is no single place to farm it."
    elseif k == "g" then
        -- (the heading already names it: a sentence of advice, not the same words again)
        if (s[10] or ""):find("no source on Forever", 1, true) then
            return GRAY .. "Look for it on the Auction House, or ask in Trade chat.|r"
        elseif (s[3] or ""):find("probably known", 1, true) then
            return GRAY .. "There is no pattern for it: a trainer usually teaches it, or every character starts with it.|r"
        end
        return ""
    end
    return GRAY .. (s[3] or "") .. "|r"
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local dlg
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local FONTS = {
    GameFontNormalLarge = { 16, "gold" }, GameFontNormal = { 12, "gold" }, GameFontNormalSmall = { 11, "gold" },
    GameFontHighlight = { 12, "text" }, GameFontHighlightSmall = { 11, "text" },
}
local function MakeText(parent, font, w, justify)
    local spec = FONTS[font or "GameFontHighlight"] or FONTS.GameFontHighlight
    local fs = FG.M.Text(parent, spec[1], spec[2], justify or "LEFT")
    fs:SetWordWrap(true)
    if w then fs:SetWidth(w) end
    return fs
end

local function Divider(parent, y)
    local M = FG.M
    local t = parent:CreateTexture(nil, "ARTWORK")
    local r, g, b = M.RGB(M.classic and "gold" or "border")
    t:SetColorTexture(r, g, b, M.classic and 0.45 or 1)
    t:SetSize(W - PAD * 2 - 6, M.ScreenPixel and M.ScreenPixel(parent) or 1)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + 3, y)
    return t
end

-- a round coloured disc (circle via the portrait mask; a plain square if masks are unavailable)
local function Disc(frame, size, r, g, b, layer, sub)
    local t = frame:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetColorTexture(r, g, b, 1)
    t:SetSize(size, size)
    pcall(function()
        local m = frame:CreateMaskTexture()
        m:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(t)
        t:AddMaskTexture(m)
    end)
    return t
end

-- Camera for the 3D head. The model fills the whole circle and the camera sits far enough back
-- that the head (and its hair) stays inside it, so no cut edges show.
--   /cap model <distance> <x> <y> <z>   adjusts it live (defaults 1.55 0 0 0)
local function ApplyCamera(m)
    local c = (FG.db and FG.db.portrait) or {}
    pcall(function()
        if m.SetPortraitZoom then m:SetPortraitZoom(1) end
        if m.SetCamDistanceScale then m:SetCamDistanceScale(c.scale or 1.55) end
        if m.SetPosition then m:SetPosition(c.x or 0, c.y or 0, c.z or 0) end
    end)
end

function FG:ApplyPortraitCamera()
    if dlg and dlg.portrait and dlg.portrait.model then ApplyCamera(dlg.portrait.model) end
end

local function BuildPortrait(f)
    local p = CreateFrame("Frame", nil, f)
    p:SetSize(96, 96)
    p:SetFrameLevel(f:GetFrameLevel() + 12)
    -- half of it sits outside the top-left corner of the window
    p:SetPoint("CENTER", f, "TOPLEFT", 8, -8)
    f.portrait = p

    local ring = Disc(p, 92, 0.95, 0.74, 0.12, "BACKGROUND", 1)
    ring:SetPoint("CENTER", p, "CENTER", 0, 0)
    local ring2 = Disc(p, 88, 0.30, 0.20, 0.04, "BACKGROUND", 2)
    ring2:SetPoint("CENTER", p, "CENTER", 0, 0)
    local bg = Disc(p, 84, 0.05, 0.06, 0.10, "BACKGROUND", 3)
    bg:SetPoint("CENTER", p, "CENTER", 0, 0)

    -- item icon fallback (round)
    p.icon = p:CreateTexture(nil, "ARTWORK")
    p.icon:SetSize(56, 56)
    p.icon:SetPoint("CENTER", p, "CENTER", 0, 0)
    pcall(function()
        local m = p:CreateMaskTexture()
        m:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(p.icon)
        p.icon:AddMaskTexture(m)
    end)

    -- 3D head (framed by the camera below so the model's rectangle never shows)
    local ok, model = pcall(CreateFrame, "PlayerModel", nil, p)
    if ok and model then
        model:SetSize(84, 84)
        model:SetPoint("CENTER", p, "CENTER", 0, 0)
        pcall(model.SetScript, model, "OnModelLoaded", function(m) ApplyCamera(m) end)
        model:SetFrameLevel(p:GetFrameLevel() + 1)
        model:Hide()
        p.model = model
    end

    -- level badge (bottom left), like a unit frame
    local badge = CreateFrame("Frame", nil, p)
    badge:SetSize(34, 34)
    badge:SetFrameLevel(p:GetFrameLevel() + 6)
    badge:SetPoint("CENTER", p, "BOTTOMLEFT", 14, 12)
    local b1 = Disc(badge, 32, 0.95, 0.74, 0.12, "BACKGROUND", 1)
    b1:SetPoint("CENTER", badge, "CENTER", 0, 0)
    local b2 = Disc(badge, 27, 0.07, 0.07, 0.10, "BACKGROUND", 2)
    b2:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    badge.text:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badge:Hide()
    p.badge = badge
    return p
end

local function HasSpot(s)
    return (s and s[2] and s[2] > 0 and FG.NPCSpots and #FG:NPCSpots(s[2]) > 0) and true or false
end

local function Build()
    if dlg then return dlg end
    local M = FG.M
    local f = M.Panel(UIParent, "bg", "frame")                 -- Modern: flat with a gold edge; Classic: the dialog border
    _G["CapitalismSourceFrame"] = f
    dlg = f
    f:SetSize(W, H)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    pcall(f.SetClampRectInsets, f, -40, 0, 0, 40)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing() end)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "CapitalismSourceFrame") end

    local close
    if M.classic then
        close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    else
        close = M.Button(f, "x", 24, 24)
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
        close:SetScript("OnClick", function() f:Hide() end)
    end

    -- title, to the right of the portrait
    f.title = MakeText(f, "GameFontNormalLarge", W - 150)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -17)
    f.title:SetWordWrap(false)

    -- solid, bordered content panel (same look as the main window)
    local panel = M.Panel(f, "panel", "border")
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -46)
    panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    close:SetFrameLevel(panel:GetFrameLevel() + 10)
    f.panel = panel

    BuildPortrait(f)

    -- everything written inside the panel lives on a frame above it, otherwise the panel covers the text
    local content = CreateFrame("Frame", nil, f)
    content:SetAllPoints(f)
    content:SetFrameLevel(panel:GetFrameLevel() + 2)
    f.content = content

    local cw = W - PAD * 2 - 6
    f.subtitle = MakeText(content, "GameFontHighlightSmall", cw)
    f.subtitle:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 3, -58)
    f.subtitle:SetWordWrap(false)

    -- headline: "Dropped by" + name
    f.known = MakeText(content, "GameFontHighlight", cw)
    f.known:SetPoint("TOPLEFT", f.subtitle, "BOTTOMLEFT", 0, -8)
    f.headKind = MakeText(content, "GameFontNormal", cw)
    f.headKind:SetPoint("TOPLEFT", f.known, "BOTTOMLEFT", 0, -10)
    f.headName = MakeText(content, "GameFontNormalLarge", cw)
    f.headName:SetPoint("TOPLEFT", f.headKind, "BOTTOMLEFT", 0, -2)
    f.headName:SetWordWrap(false)

    -- facts table
    f.labels, f.values = {}, {}
    for i = 1, 3 do
        local l = MakeText(content, "GameFontNormalSmall", 92)
        local v = MakeText(content, "GameFontHighlight", cw - 98)
        if i == 1 then
            l:SetPoint("TOPLEFT", f.headName, "BOTTOMLEFT", 0, -9)
        else
            l:SetPoint("TOPLEFT", f.labels[i - 1], "BOTTOMLEFT", 0, -6)
        end
        v:SetPoint("LEFT", l, "RIGHT", 6, 0)
        v:SetWordWrap(false)
        f.labels[i], f.values[i] = l, v
    end

    -- description
    f.desc = MakeText(content, "GameFontHighlightSmall", cw)
    f.desc:SetPoint("TOPLEFT", f.labels[3], "BOTTOMLEFT", 0, -10)
    f.desc:SetWordWrap(true)
    f.desc:SetSpacing(2)

    -- other sources
    local y0 = -280
    f.div1 = Divider(content, y0 + 8)
    f.othersTitle = MakeText(content, "GameFontNormalSmall", cw)
    f.othersTitle:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 3, y0 - 2)
    f.othersTitle:SetText(GOLD .. L["All known sources|r "] .. GRAY .. L["(click one to look at it)|r"])
    f.rows = {}
    for i = 1, MAX_ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(cw, 17)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 3, y0 - 16 - (i - 1) * 18)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.sel = b:CreateTexture(nil, "BACKGROUND")
        b.sel:SetAllPoints()
        b.sel:SetColorTexture(1, 0.82, 0, 0.22)
        b.sel:Hide()
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b, "LEFT", 5, 0)
        b.text:SetWidth(cw - 10)
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        b:SetScript("OnClick", function(s) if s.index then f:Select(s.index) end end)
        f.rows[i] = b
    end

    -- auction house
    local ayDiv = y0 - 16 - MAX_ROWS * 18 - 4
    f.div2 = Divider(content, ayDiv)
    f.ahLabel = MakeText(content, "GameFontNormalSmall", 100)
    f.ahLabel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 3, ayDiv - 11)
    f.ahLabel:SetText(GOLD .. L["Auction House|r"])
    f.ahLine = MakeText(content, "GameFontHighlight", cw - 230)
    f.ahLine:SetPoint("LEFT", f.ahLabel, "RIGHT", 4, 0)
    f.ahLine:SetWordWrap(false)
    f.ahBtn = M.Button(f, L["Check AH"], 104, 22)
    f.ahBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD - 4, ayDiv - 6)
    f.ahBtn:SetFrameLevel(panel:GetFrameLevel() + 5)
    f.ahBtn:SetScript("OnClick", function() f:CheckAH() end)
    f.ahBtn:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(L["Check the Auction House"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Searches the Auction House for this recipe and updates the price. Needs the Auction House to be open."], 1, 1, 1, true)
        GameTooltip:Show()
    end)

    -- bottom buttons (above the panel)
    f.locBtn = M.Button(f, L["Navigate"], 170, 28, true)
    f.locBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD + 3, 24)
    f.locBtn:SetFrameLevel(panel:GetFrameLevel() + 5)
    f.locBtn:SetScript("OnClick", function() f:Navigate() end)
    f.locBtn:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(L["Navigate"], 1, 0.82, 0)
        if s:IsEnabled() then
            GameTooltip:AddLine(L["Sets a waypoint and the arrow to the nearest spot of this source. With no known spot, shows its zone on the map."], 1, 1, 1, true)
        else
            GameTooltip:AddLine(L["No location is recorded for this source."], 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    f.closeBtn = M.Button(f, L["Close"], 110, 28)
    f.closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - 4, 24)
    f.closeBtn:SetFrameLevel(panel:GetFrameLevel() + 5)
    f.closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- refresh the price after a Check AH scan finishes
    local acc = 0
    f:SetScript("OnUpdate", function(s, elapsed)
        if not s.waitingScan then return end
        acc = acc + elapsed
        if acc < 0.5 then return end
        acc = 0
        if not FG.scan then
            s.waitingScan = false
            s:UpdateAH()
        end
    end)

    ---------------------------------------------------------------------
    function f:SetPortraitFor(s, r)
        local p = self.portrait
        local npc = s and (s[1] == "d" or s[1] == "v" or s[1] == "p" or s[1] == "t") and s[2] or nil
        if s and s[1] == "q" and s[12] then npc = s[12] end      -- the NPC who gives the quest
        local shown = false
        if p.model and npc and npc > 0 then
            shown = pcall(function()
                p.model:Show()
                p.model:ClearModel()
                p.model:SetCreature(npc)
                ApplyCamera(p.model)
            end)
        end
        if p.model then p.model:SetShown(shown) end
        p.icon:SetShown(not shown)
        if not shown then
            local it = (self.data and self.data[1] ~= 0 and self.data[1]) or (r and r[4])
            if it then p.icon:SetTexture(FG:ItemIcon(it)) end
        end
        local lvl = s and (s[1] == "d" or s[1] == "p") and MaxLevel(s) or nil
        if lvl then
            p.badge.text:SetText(lvl)
            p.badge:Show()
        else
            p.badge:Hide()
        end
    end

    function f:Select(i)
        self.index = i
        local data = self.data
        local srcs = self.srcs or {}
        local s = srcs[i]
        local fac = self.srcFac and self.srcFac[i] or 0
        for n, row in ipairs(self.rows) do row.sel:SetShown(n == i) end
        self:SetPortraitFor(s, self.recipe)
        for n = 1, 3 do self.labels[n]:SetText(""); self.values[n]:SetText("") end
        if not s then
            self.headKind:SetText(GRAY .. L["Source unknown|r"])
            self.headName:SetText("")
            self.desc:SetText("")
            self.locBtn:SetEnabled(false)
            return
        end
        local k = KIND[s[1]] or KIND.g
        self.headKind:SetText(k.color .. ((s[10] and s[10] ~= "" and s[10]) or (s[1] == "q" and s[11] and L["Quest reward"] or k.head)) .. "|r")
        local facts = {}
        if s[1] == "w" then
            self.headName:SetText(ZoneText(s) or (WHITE .. L["the world|r"]))
        elseif s[1] == "g" then
            self.headName:SetText(WHITE .. (s[3] or "") .. "|r")
        else
            self.headName:SetText(WHITE .. (s[3] or "?") .. "|r" .. Classification(s))
            local lvl = LevelText(s)
            if (s[1] == "d" or s[1] == "p") and lvl then facts[#facts + 1] = { "Level", lvl } end
            if s[1] == "q" and s[11] then facts[#facts + 1] = { "Given by", WHITE .. s[11] .. "|r" } end
            if s[1] == "q" and s[4] and s[4] > 0 then facts[#facts + 1] = { "Quest level", DiffColor(s[4]) .. s[4] .. "|r" } end
            local ch = (s[1] ~= "v" and s[1] ~= "q" and s[1] ~= "t") and ChanceInfo(s[8]) or nil
            if ch then facts[#facts + 1] = { "Drop chance", ch } end
            if s[1] == "v" then
                local price
                if s[14] and s[15] then
                    -- a price in a currency (Merchant's Favor) rather than gold
                    local ok, info = pcall(function() return C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(s[14]) end)
                    local cname = ok and type(info) == "table" and info.name or (s[14] == 3402 and "Merchant's Favor" or "currency")
                    price = WHITE .. s[15] .. "|r " .. cname
                elseif s[8] and s[8] > 0 then
                    price = FG.FormatMoney(s[8])
                end
                facts[#facts + 1] = { "Price", price or (GRAY .. "see the vendor|r") }
            end
            if s[1] == "t" then
                local pr = self.recipe and FG.PROF[self.recipe[2]]
                facts[#facts + 1] = { "Teaches", WHITE .. (pr and pr.name or "this profession") .. "|r " .. GRAY .. "recipes|r" }
            end
            facts[#facts + 1] = { "Location", ZoneText(s) or (GRAY .. "not recorded|r") }
        end
        for n, fact in ipairs(facts) do
            if n > 3 then break end
            self.labels[n]:SetText(GOLD .. fact[1] .. "|r")
            self.values[n]:SetText(fact[2])
        end
        local text = Describe(s)
        local mine = FG:PlayerFaction()
        if fac ~= 0 and mine and fac ~= mine then
            text = text .. "\n|cffff8040This source is for the " .. (fac == 1 and "Alliance" or "Horde") .. ", not your faction.|r"
        elseif fac ~= 0 and not mine then
            text = text .. "\n|cff9a9a9aOnly for the " .. (fac == 1 and "Alliance" or "Horde") .. ".|r"
        end
        self.desc:SetText(text)
        self.locBtn:SetEnabled(HasSpot(s) or (s[6] and #s[6] > 0) or false)
    end

    -- Navigate: an NPC with known spots gets a waypoint and the arrow to the nearest one (Directory.lua, the Trainers & Vendors page);
    -- a source without one shows its zone on the map
    function f:Navigate()
        local s = self.srcs and self.srcs[self.index or 1]
        if not s then return end
        if HasSpot(s) and FG.Dir and FG.Dir.NavigateTo then
            FG.Dir.NavigateTo({ id = s[2], name = s[3] or "NPC" })
            return
        end
        if s[6] and #s[6] > 0 then FG:ShowZonesOnMap(s[6], s[3]) end
    end

    -- "You already know this recipe", and the alts that know it (each character's recipes are saved when its profession window
    -- opens: BestCrafts.lua, db.knownRecipes by character)
    function f:UpdateKnown(r)
        local lines = {}
        if r and FG.IsCraftKnown and FG:IsCraftKnown(r) then lines[1] = GREEN .. L["You already know this recipe."] .. "|r" end
        local kr = FG.db and FG.db.knownRecipes
        local spells = r and FG.RecipeSpells and FG.RecipeSpells(r) or {}
        local alts = {}
        if kr and FG.Alts and FG.Alts.List then
            for _, e in ipairs(FG.Alts.List()) do
                local k = (not e.mine) and e.guid and kr[e.guid]
                if type(k) == "table" then
                    for _, sid in ipairs(spells) do
                        if k[sid] then alts[#alts + 1] = e.name; break end
                    end
                end
            end
        end
        table.sort(alts)
        for i, name in ipairs(alts) do
            if i > 2 then
                lines[#lines + 1] = CYAN .. (L["... and %d more of your characters."]):format(#alts - 2) .. "|r"
                break
            end
            lines[#lines + 1] = CYAN .. (L["%s already knows this recipe."]):format(name) .. "|r"
        end
        self.known:SetText(table.concat(lines, "\n"))
    end

    function f:UpdateAH()
        local data = self.data
        if not data or data[1] == 0 then return end
        local p, tag = FG:GetPrice(data[1])
        if p then
            local src = (tag == "own" and "your last scan") or "Auctionator"
            self.ahLine:SetText(FG.FormatMoney(p) .. " " .. GRAY .. "(" .. src .. ")|r")
        else
            self.ahLine:SetText(GRAY .. L["not in your last scan|r"])
        end
        self.ahBtn:SetEnabled(FG.ahOpen and not FG.scan and true or false)
    end

    function f:CheckAH()
        local data = self.data
        if not data or data[1] == 0 then return end
        if not FG.ahOpen then FG:Print(L["Open the Auction House first."]); return end
        D.names[data[1]] = data[2]
        FG:StartTargetedScan({ data[1] })
        self.waitingScan = true
        self:UpdateAH()
    end

    return f
end

---------------------------------------------------------------------------
-- Public entry point
---------------------------------------------------------------------------
function FG:ShowRecipeLocation(r)
    local f = Build()
    local data = D.recipeSrc and D.recipeSrc[r[1]]
    local prof = FG.PROF[r[2]]
    f.recipe = r
    f.data = data
    f.srcs, f.srcFac = {}, {}
    f.index = nil
    f:UpdateKnown(r)
    f.subtitle:SetText(GRAY .. (prof and prof.name or "") .. L[" - skill "] .. r[3] .. "|r")

    if not data then
        f.title:SetText(self:ColoredItemName(r[4], r[10]))
        f:SetPortraitFor(nil, r)
        f.headKind:SetText(GRAY .. L["No recipe item found|r"])
        f.headName:SetText("")
        for n = 1, 3 do f.labels[n]:SetText(""); f.values[n]:SetText("") end
        f.desc:SetText(L["Wowhead lists no pattern, plan or recipe item for this craft. It is usually taught by a profession trainer, or learned automatically."])
        for _, row in ipairs(f.rows) do row:Hide() end
        f.othersTitle:Hide()
        f.div1:Hide()
        f.div2:Hide()
        f.ahLabel:Hide(); f.ahLine:Hide(); f.ahBtn:Hide()
        f.locBtn:SetEnabled(false)
        f:UpdateKnown(r)
        f:Show()
        return
    end

    local noItem = (data[1] == 0)          -- trainer recipes have no pattern/plan item
    if noItem then
        f.title:SetText(self:ColoredItemName(r[4], r[10]))
    else
        f.title:SetText(GOLD .. data[2] .. "|r")
        f.subtitle:SetText(GRAY .. L["Teaches |r"] .. self:ColoredItemName(r[4], r[10]) ..
            GRAY .. "  -  " .. (prof and prof.name or "") .. L[" skill "] .. r[3] .. "|r")
    end
    local ordered = self:OrderedSources(data)
    local srcs = {}
    f.srcs, f.srcFac = srcs, {}
    for i, e in ipairs(ordered) do srcs[i] = e.s; f.srcFac[i] = e.fac end
    f.div1:SetShown(#srcs > 1)
    f.othersTitle:SetShown(#srcs > 1)
    for i, row in ipairs(f.rows) do
        local s = srcs[i]
        if s and #srcs > 1 then
            row.index = i
            row.text:SetText(RowText(s, f.srcFac[i]))
            row:Show()
        else
            row.index = nil
            row:Hide()
        end
    end
    f.div2:Show()
    f.ahLabel:SetShown(not noItem)
    f.ahLine:SetShown(not noItem)
    f.ahBtn:SetShown(not noItem)
    f:Select(1)
    if not noItem then f:UpdateAH() end
    f:Show()
end
