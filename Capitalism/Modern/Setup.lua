-- Capitalism!: first-run setup. Shows the window in both looks side by side (small live drawings made with the real widgets, one in each
-- look) so the choice is made with both in view. The choice is kept in db.uiStyle and can be changed any time in Settings, or /cap setup.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local BW, BH = 420, 400

-- a miniature of the window: rail with icons, profession cards with bars (drawn in whichever look is in use)
local function Preview(parent)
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
    t:SetText(L["Your professions"])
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
        n:SetText(L[c[1]])
        local s = M.Text(card, 10, "mute")
        s:SetPoint("TOPLEFT", n, "BOTTOMLEFT", 0, -4)
        s:SetText(c[4])
        local bar = M.Bar(card, 146, 9, "gold")
        bar:SetPoint("BOTTOMLEFT", 10, 30)
        bar:SetProgress(0)
        card.bar, card.target = bar, c[3]
        local btn = M.Panel(card, "btn", "btnEdge")
        btn:SetSize(146, 16)
        btn:SetPoint("BOTTOM", 0, 8)
        local bl = M.Text(btn, 9, "btnText", "CENTER")
        bl:SetPoint("CENTER")
        bl:SetText(L["Plan route"])
        f["card" .. i] = card
    end
    local note = M.Text(f, 10, "mute", "CENTER")
    note:SetPoint("BOTTOM", 20, 14)
    note:SetText(M.classic and L["Stone, gold borders and red buttons"] or L["Flat panels, soft colours, clean lines"])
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
    local pv = M.WithStyle(which, make, box)
    pv:SetSize(BW, 280)
    pv:SetPoint("TOPLEFT", 12, -66)
    local btn = M.Button(box, L["Use "] .. title, BW, 34, true)
    btn:SetPoint("BOTTOM", 0, 14)
    btn:SetScript("OnClick", function()
        FG.db.setupDone = true
        M.SetStyle(which)
        M.setup:Hide()
        FG:Print((L["%s look selected. You can change it any time in Settings (or type /cap setup)."]):format(title))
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
        t:SetText(L["Welcome to Capitalism!"])
        local s = M.Text(f, 14, "text", "CENTER")
        s:SetPoint("TOP", t, "BOTTOM", 0, -10)
        s:SetText(L["Pick the look you like. You can switch any time in Settings."])
        local s2 = M.Text(f, 12, "mute", "CENTER")
        s2:SetPoint("TOP", s, "BOTTOM", 0, -6)
        s2:SetText(L["Same pages, same features: only the look changes."])
        Choice(f, "classic", "Classic", "Blizzard's own frames: stone, gold borders, red buttons.", Preview, 24)
        Choice(f, "modern", "Modern", "Flat and clean: soft colours and simple lines.", Preview, 476)
        local lang = M.LanguagePicker(f, 170)
        lang:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -22)
        f.lang = lang
        local later = M.Button(f, L["Decide later"], 120, 24)
        later:SetPoint("BOTTOM", 0, 14)
        later:SetScript("OnClick", function() f:Hide() end)
        later.tip = L["Modern stays in use until you choose. This screen comes back next time you log in."]
        f:SetScript("OnShow", function() end)
        M.setup = f
    end
    if M.setup.lang then M.setup.lang.Refresh() end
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
