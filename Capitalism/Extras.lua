-- Capitalism!: the small things players expect of an addon.
--   * an entry in the game's Options > AddOns list (open the window, the settings, the setup)
--   * key bindings (Bindings.xml): open/close the window, start/stop the profit tracker
--   * /cap errors: the error log in a box to copy into a bug report
--   * a short "what's new" line in the chat once after an update
local ADDON, FG = ...
local L = FG.L

local WHATS_NEW = {
    "Prices use the 5 cheapest units, not one stray listing; sales per day ignore cancelled listings.",
    "Cooldown crafts (Mooncloth, transmutes) are suggested once per cooldown.",
    "Vendor prices are learned from every merchant you visit; materials you can make are costed at their crafting price.",
    "Over 400 more crafts in the profit lists: Enchanting, smelting, First Aid and the Forever gear sets.",
    "The profit tracker no longer counts equipment set changes as loot.",
}

---------------------------------------------------------------------------
-- Key bindings (the names shown in the game's Key Bindings window)
---------------------------------------------------------------------------
BINDING_HEADER_CAPITALISM = "Capitalism!"
BINDING_NAME_CAPITALISM_TOGGLE = "Open / close the window"
BINDING_NAME_CAPITALISM_TRACKER = "Start / stop the profit tracker"

function FG:ToggleTracker()
    local T = self.Tracker
    if not T then return end
    if T.Active() then T.Stop() else T.Start() end
end

-- called by Bindings.xml
function Capitalism_Binding(what)
    if what == "tracker" then FG:ToggleTracker()
    elseif FG.ToggleUI then FG:ToggleUI(true) end
end

---------------------------------------------------------------------------
-- Options > AddOns
---------------------------------------------------------------------------
local function OptionsPanel()
    local p = CreateFrame("Frame")
    p.name = "Capitalism!"
    local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(L["Capitalism! Crafting & More"])
    local ver = C_AddOns and C_AddOns.GetAddOnMetadata
    ver = ver and ver(ADDON, "Version") or ""
    local sub = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    sub:SetWidth(560)
    sub:SetJustifyH("LEFT")
    sub:SetText(L["Version "] .. ver .. L[".  Gold making, crafting profits, gathering and combat routes, crates and writs.\n"]
        .. L["All settings are on the Settings page of the Capitalism! window. Type /cap help for the chat commands."])
    local function Button(text, y, fn)
        local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
        b:SetSize(220, 24)
        b:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, y)
        b:SetText(text)
        b:SetScript("OnClick", fn)
        return b
    end
    local function Close()
        if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
    end
    local function Open(page)
        Close()
        local M = FG.M
        if not (M and M.Ensure and M.Show) then return end
        if not M.Ensure():IsShown() then FG:ToggleUI(true) end
        M.Show(page)
    end
    Button("Open Capitalism!", -16, function() Open("home") end)
    Button("Settings", -46, function() Open("settings") end)
    Button("Setup screen", -76, function() Close(); if FG.ShowSetup then FG:ShowSetup() end end)
    Button("Copy the error log", -106, function() Close(); FG:ShowErrors() end)
    -- the parts of the item tooltip (Tooltip.lua)
    local head = p:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    head:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -150)
    head:SetText(L["Item tooltip (below the Auction House price)"])
    p.checks = {}
    for i, part in ipairs(FG.TIP_PARTS or {}) do
        local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", head, "BOTTOMLEFT", ((i - 1) % 2) * 260, -6 - math.floor((i - 1) / 2) * 26)
        local label = cb.Text or cb.text or cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        if not (cb.Text or cb.text) then label:SetPoint("LEFT", cb, "RIGHT", 2, 0) end
        label:SetText(part[2])
        cb:SetScript("OnClick", function(s)
            FG.db.tip = FG.db.tip or {}
            FG.db.tip[part[1]] = s:GetChecked() and nil or false
            FG.tipGen = (FG.tipGen or 0) + 1
        end)
        cb.part = part[1]
        p.checks[#p.checks + 1] = cb
    end
    local rem = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    rem:SetSize(24, 24)
    rem:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6 - math.ceil(#(FG.TIP_PARTS or {}) / 2) * 26 - 10)
    local rl = rem.Text or rem.text or rem:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    if not (rem.Text or rem.text) then rl:SetPoint("LEFT", rem, "RIGHT", 2, 0) end
    rl:SetText(L["Selling reminders at the Auction House and vendors (undercut auctions, what to sell)"])
    rem:SetScript("OnClick", function(s) FG.db.sellReminders = s:GetChecked() and nil or false end)
    p:SetScript("OnShow", function(s)
        rem:SetChecked(not (FG.db and FG.db.sellReminders == false))
        for _, cb in ipairs(s.checks) do cb:SetChecked(not (FG.db and FG.db.tip and FG.db.tip[cb.part] == false)) end
    end)
    return p
end

local function RegisterOptions()
    local p = OptionsPanel()
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok = pcall(function()
            local cat = Settings.RegisterCanvasLayoutCategory(p, p.name)
            Settings.RegisterAddOnCategory(cat)
        end)
        if ok then return end
    end
end

---------------------------------------------------------------------------
-- /cap errors: a box with the log, selected, ready for Ctrl+C
---------------------------------------------------------------------------
local box
function FG:ShowErrors()
    local list = self.db and self.db.errors or {}
    local lines = {}
    local ver = C_AddOns and C_AddOns.GetAddOnMetadata
    lines[1] = "Capitalism! " .. tostring(ver and ver(ADDON, "Version") or "?") .. " - " .. #list .. " error(s)"
    for _, e in ipairs(list) do lines[#lines + 1] = (e.t or "") .. "  " .. tostring(e.m) end
    if #list == 0 then lines[#lines + 1] = "No errors logged." end
    if not box then
        box = CreateFrame("Frame", "CapitalismErrorBox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        box:SetSize(620, 380)
        box:SetPoint("CENTER")
        box:SetFrameStrata("DIALOG")
        box:SetMovable(true)
        box:EnableMouse(true)
        box:RegisterForDrag("LeftButton")
        box:SetScript("OnDragStart", box.StartMoving)
        box:SetScript("OnDragStop", box.StopMovingOrSizing)
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                              tile = true, tileSize = 32, edgeSize = 32, insets = { left = 8, right = 8, top = 8, bottom = 8 } })
        end
        local t = box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        t:SetPoint("TOPLEFT", 18, -16)
        t:SetText(L["Capitalism! error log - press Ctrl+C to copy"])
        local close = CreateFrame("Button", nil, box, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
        local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 18, -40)
        sf:SetPoint("BOTTOMRIGHT", -36, 18)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetAutoFocus(false)
        eb:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        eb:SetWidth(560)
        eb:SetScript("OnEscapePressed", function() box:Hide() end)
        sf:SetScrollChild(eb)
        box.edit = eb
        if UISpecialFrames then table.insert(UISpecialFrames, "CapitalismErrorBox") end
    end
    box.edit:SetText(table.concat(lines, "\n"))
    box:Show()
    box.edit:SetFocus()
    box.edit:HighlightText()
end

---------------------------------------------------------------------------
-- Login: options entry, what's new
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    pcall(RegisterOptions)
    local get = C_AddOns and C_AddOns.GetAddOnMetadata
    local ver = get and get(ADDON, "Version")
    if not (FG.db and ver) then return end
    local last = FG.db.lastVersion
    FG.db.lastVersion = ver
    -- (a new install sees the setup screen instead; a player from before this note existed has finished the setup)
    if ((last and last ~= ver) or (not last and FG.db.setupDone)) and C_Timer then
        C_Timer.After(6, function()
            FG:Print((L["updated to %s. New:"]):format(ver))
            for _, l in ipairs(WHATS_NEW) do print("   - " .. l) end
        end)
    end
end)
