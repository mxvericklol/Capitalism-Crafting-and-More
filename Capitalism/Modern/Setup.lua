-- Capitalism!: first-run setup. Shows the Classic and Modern windows side by side (small live drawings, not screenshots) so the choice
-- is made with both in view. The choice is kept in db.uiStyle and can be changed any time in Settings, or with /cap setup.
local ADDON, FG = ...
local M = FG.M

local BW, BH = 420, 400

-- a miniature of the Classic window: dark panel, gold frame, side tabs, rows of items with prices
local function ClassicPreview(parent)
    local f = M.Panel(parent, { 0.06, 0.05, 0.04 }, { 0.5, 0.4, 0.15 })
    local tabs = { "Items", "Profit", "Best Crafts", "Professions" }
    for i, n in ipairs(tabs) do
        local t = M.Panel(f, i == 1 and { 0.25, 0.2, 0.08 } or { 0.12, 0.1, 0.07 }, { 0.5, 0.4, 0.15 })
        t:SetSize(78, 18)
        t:SetPoint("TOPLEFT", 8 + (i - 1) * 80, -8)
        local s = M.Text(t, 9, i == 1 and "gold" or "mute", "CENTER")
        s:SetPoint("CENTER")
        s:SetText(n)
    end
    local hdr = { "Item", "Cost", "Sells", "Profit", "Margin", "Skill" }
    local xs = { 10, 130, 190, 245, 305, 350 }
    for i, h in ipairs(hdr) do
        local s = M.Text(f, 9, "gold")
        s:SetPoint("TOPLEFT", xs[i], -36)
        s:SetText(h)
    end
    local rows = {
        { "Rough Sharpening Stone", "2g 10s", "5g 20s", "+3g 10s", "148%", "1-60" },
        { "Linen Bandage", "18s", "52s", "+34s", "188%", "1-90" },
        { "Copper Rod", "1g 05s", "1g 80s", "+75s", "71%", "5-80" },
        { "Smoking Heart", "4g 90s", "9g 40s", "+4g 50s", "92%", "20-55" },
        { "Heavy Linen Bandage", "42s", "1g 10s", "+68s", "162%", "40-130" },
        { "Handstitched Leather", "11s", "36s", "+25s", "227%", "55-100" },
        { "Light Armor Kit", "9s", "28s", "+19s", "211%", "30-95" },
        { "Coarse Grinding Stone", "1g 90s", "3g 35s", "+1g 45s", "76%", "20-75" },
    }
    for r, row in ipairs(rows) do
        local y = -52 - (r - 1) * 20
        if r % 2 == 0 then
            local bg = f:CreateTexture(nil, "BACKGROUND")
            bg:SetColorTexture(1, 1, 1, 0.04)
            bg:SetPoint("TOPLEFT", 6, y + 2); bg:SetSize(BW - 12, 18)
        end
        for i, v in ipairs(row) do
            local col = (i == 4) and "green" or (i == 1 and "text" or "mute")
            local s = M.Text(f, 9, col)
            s:SetPoint("TOPLEFT", xs[i], y)
            s:SetText(v)
        end
    end
    local note = M.Text(f, 10, "mute", "CENTER")
    note:SetPoint("BOTTOM", 0, 14)
    note:SetText("Tables, columns, sorting and filters")
    return f
end

-- a miniature of the Modern window: rail with icons, profession cards with bars
local function ModernPreview(parent)
    local f = M.Panel(parent, "bg", "frame")
    local rail = M.Panel(f, "rail", "rail")
    rail:SetPoint("TOPLEFT", 1, -1); rail:SetPoint("BOTTOMLEFT", 1, 1); rail:SetWidth(46)
    local icons = { "INV_Misc_Book_09", "INV_Misc_Coin_01", "INV_Misc_Bag_10", "INV_Pick_02", "INV_Scroll_03" }
    for i, ic in ipairs(icons) do
        local b = M.IconBox(rail, 28, "Interface\\Icons\\" .. ic, i == 1 and "gold" or "border")
        b:SetPoint("TOP", 0, -10 - (i - 1) * 36)
    end
    local t = M.Text(f, 14, "text")
    t:SetPoint("TOPLEFT", 62, -14)
    t:SetText("Your professions")
    local cards = {
        { "Leatherworking", "Interface\\Icons\\INV_Misc_ArmorKit_17", 0.72, "216 / 300" },
        { "Skinning", "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", 0.45, "135 / 300" },
        { "First Aid", "Interface\\Icons\\Spell_Holy_SealOfSalvation", 0.9, "270 / 300" },
        { "Cooking", "Interface\\Icons\\INV_Misc_Food_15", 0.2, "60 / 300" },
    }
    for i, c in ipairs(cards) do
        local card = M.Panel(f, "panel", "border")
        card:SetSize(166, 100)
        card:SetPoint("TOPLEFT", 62 + ((i - 1) % 2) * 176, -42 - math.floor((i - 1) / 2) * 110)
        local ic = M.IconBox(card, 34, c[2], "gold")
        ic:SetPoint("TOPLEFT", 10, -10)
        local n = M.Text(card, 12, "text")
        n:SetPoint("TOPLEFT", ic, "TOPRIGHT", 8, -2)
        n:SetText(c[1])
        local s = M.Text(card, 10, "mute")
        s:SetPoint("TOPLEFT", n, "BOTTOMLEFT", 0, -4)
        s:SetText(c[4])
        local bar = M.Bar(card, 146, 9, "gold")
        bar:SetPoint("BOTTOMLEFT", 10, 30)
        bar:SetProgress(0)
        card.bar, card.target = bar, c[3]
        local btn = M.Panel(card, "gold", "gold")
        btn:SetSize(146, 16)
        btn:SetPoint("BOTTOM", 0, 8)
        local bl = M.Text(btn, 9, "goldDark", "CENTER")
        bl:SetPoint("CENTER")
        bl:SetText("Plan route")
        f["card" .. i] = card
    end
    local note = M.Text(f, 10, "mute", "CENTER")
    note:SetPoint("BOTTOM", 20, 14)
    note:SetText("Big buttons, icons and one clear route")
    -- the bars fill when the preview opens
    f:SetScript("OnShow", function(s)
        for i = 1, 4 do
            local c = s["card" .. i]
            c.bar:SetProgress(0, true)
            C_Timer.After(0.15 * i, function() c.bar:SetProgress(c.target) end)
        end
    end)
    return f
end

local function Choice(parent, which, title, tagline, make, x)
    local box = M.Panel(parent, "panel", "border")
    box:SetSize(BW + 24, 548 - 120)
    box:SetPoint("TOPLEFT", x, -112)
    local h = M.Text(box, 20, "text")
    h:SetPoint("TOPLEFT", 16, -14)
    h:SetText(title)
    local sub = M.Text(box, 12, "mute")
    sub:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -4)
    sub:SetText(tagline)
    local pv = make(box)
    pv:SetSize(BW, 280)
    pv:SetPoint("TOPLEFT", 12, -66)
    local btn = M.Button(box, "Use " .. title, BW, 34, which == "modern")
    btn:SetPoint("BOTTOM", 0, 14)
    btn:SetScript("OnClick", function()
        FG.db.uiStyle = which
        FG.db.setupDone = true
        M.setup:Hide()
        FG:Print(("%s window selected. You can change this any time in Settings (or type /cap setup)."):format(title))
    end)
    -- hover highlight on the whole box
    box:EnableMouse(true)
    box:SetScript("OnEnter", function(s) s:SetBackdropBorderColor(M.RGB("gold")) end)
    box:SetScript("OnLeave", function(s) s:SetBackdropBorderColor(M.RGB("border")) end)
    return box
end

function FG:ShowSetup()
    if not M.setup then
        local f = M.Panel(UIParent, "bg", "frame")
        f:SetSize(944, 580)
        f:SetPoint("CENTER", 0, 20)
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local t = M.Text(f, 26, "gold", "CENTER")
        t:SetPoint("TOP", 0, -22)
        t:SetText("Welcome to Capitalism!")
        local s = M.Text(f, 14, "text", "CENTER")
        s:SetPoint("TOP", t, "BOTTOM", 0, -10)
        s:SetText("Pick the look you like. You can switch any time in Settings.")
        local s2 = M.Text(f, 12, "mute", "CENTER")
        s2:SetPoint("TOP", s, "BOTTOM", 0, -6)
        s2:SetText("Both show the same prices and routes.")
        Choice(f, "classic", "Classic", "For advanced users: as much information as possible.", ClassicPreview, 24)
        Choice(f, "modern", "Modern", "Simple and clean: big buttons, icons and one clear route.", ModernPreview, 476)
        local later = M.Button(f, "Decide later", 120, 24)
        later:SetPoint("BOTTOM", 0, 14)
        later:SetScript("OnClick", function() f:Hide() end)
        later.tip = "Classic stays in use until you choose. This screen comes back next time you log in."
        f:SetScript("OnShow", function() end)
        M.setup = f
    end
    M.setup:Show()
    M.setup:Raise()
end

-- first run: when no style has been chosen yet, offer the choice a few seconds after login
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(4, function()
        if FG.db and not FG.db.setupDone and not InCombatLockdown() then FG:ShowSetup() end
    end)
end)
