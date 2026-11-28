-- Capitalism!: Settings tab (options saved in CapitalismDB)
local ADDON, FG = ...

local GOLD = "|cffffd100"
local GRAY = "|cff9a9a9a"
local GREEN = "|cff40e040"
local RED = "|cffff5050"

-- Check box options: key in the saved variables, label, description, default
local OPTIONS = {
    { key = "autoShow",    label = "Automatically open when opening the Auction House",
      desc = "Show the Capitalism! window as soon as the Auction House opens. When disabled, use the Capitalism! button or /cap.",
      default = true },
    { key = "showButton",  label = "Show the \"Capitalism!\" button on the Auction House",
      desc = "The button in the top right corner of the Auction House that opens and closes this window.",
      default = true },
    { key = "noDataPopup", label = "Ask to scan when there is no Auction House data",
      desc = "Shows the \"Scan Now\" popup when you open the Auction House without any price data.",
      default = true },
    { key = "tooltipPrice", label = "Show the Auction House price in item tooltips",
      desc = "Adds a \"Capitalism! - price\" line to item tooltips, from your scan or Auctionator.",
      default = true },
    { key = "hideThin",    label = "Hide items with unreliable prices",
      desc = "Hides items whose price looks parked or manipulated. Otherwise they show a warning icon.",
      default = false },
    { key = "lockPos",     label = "Lock the window position",
      desc = "Stops the window from being dragged by accident.",
      default = false },
}

function FG:ApplySettings()
    local db = self.db
    if self.frame then
        self.frame:SetScale(db.scale or 1)
    end
    if self.ahButton then
        self.ahButton:SetShown(db.showButton ~= false)
    end
    if self.UpdateMinimapButton then self:UpdateMinimapButton() end
end

local function StateText(on)
    return on and (GREEN .. "[Enabled]|r") or (RED .. "[Disabled]|r")
end

function FG:SettingsRefresh()
    local S = self.settingsUI
    if not S then return end
    for _, o in ipairs(S.opts) do
        local on = self.db[o.key] and true or false
        o.check:SetChecked(on)
        o.state:SetText(StateText(on))
    end
    local sc = self.db.scale or 1
    S.slider:SetValue(sc)
    S.scaleText:SetText(string.format("%d%%", math.floor(sc * 100 + 0.5)))
    S.sourceBtn:SetText(self:SourceLabel())
end

function FG:SettingsShow()
    if self.settingsFrame then
        self.settingsFrame:Show()
        self:SettingsRefresh()
    end
end

function FG:SettingsHide()
    if self.settingsFrame then self.settingsFrame:Hide() end
end

function FG:BuildSettingsUI(f)
    if self.settingsFrame then return end
    local sf = CreateFrame("Frame", nil, f)
    sf:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    sf:Hide()
    self.settingsFrame = sf
    local S = { opts = {} }
    self.settingsUI = S

    local panel = FG.CreatePanel(sf, 13, 635, 0.05, 0.06, 0.09)
    -- everything sits on a frame above the panel (text on a parent would be drawn underneath it)
    local c = CreateFrame("Frame", nil, sf)
    c:SetAllPoints(sf)
    c:SetFrameLevel(panel:GetFrameLevel() + 5)

    local head = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    head:SetPoint("TOPLEFT", c, "TOPLEFT", 30, -76)
    head:SetText("Settings")
    local sub = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("LEFT", head, "RIGHT", 12, -2)
    sub:SetText(GRAY .. "Saved automatically and kept between sessions.|r")

    local y = -104
    for _, o in ipairs(OPTIONS) do
        local cb = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
        cb:SetSize(26, 26)
        cb:SetPoint("TOPLEFT", c, "TOPLEFT", 28, y)
        local label = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("TOPLEFT", c, "TOPLEFT", 60, y - 3)
        label:SetText(o.label)
        label:SetTextColor(1, 1, 1)
        local desc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
        desc:SetWidth(470)
        desc:SetJustifyH("LEFT")
        desc:SetText(GRAY .. o.desc .. "|r")
        local state = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        state:SetPoint("TOPRIGHT", c, "TOPRIGHT", -34, y - 3)
        cb:SetScript("OnClick", function(btn)
            FG.db[o.key] = btn:GetChecked() and true or false
            state:SetText(StateText(FG.db[o.key]))
            FG:ApplySettings()
            if o.key == "hideThin" and FG.RefreshUI then FG:RefreshUI() end     -- the lists change at once
        end)
        S.opts[#S.opts + 1] = { key = o.key, check = cb, state = state }
        y = y - 34
    end

    -- window scale
    local sl = CreateFrame("Slider", "CapitalismScaleSlider", c, "OptionsSliderTemplate")
    sl:SetPoint("TOPLEFT", c, "TOPLEFT", 64, y - 22)
    sl:SetWidth(230)
    sl:SetMinMaxValues(0.7, 1.3)
    sl:SetValueStep(0.05)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    local low, high, title = _G["CapitalismScaleSliderLow"], _G["CapitalismScaleSliderHigh"], _G["CapitalismScaleSliderText"]
    if low then low:SetText("70%") end
    if high then high:SetText("130%") end
    if title then title:SetText("") end
    local scaleLabel = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    scaleLabel:SetPoint("TOPLEFT", c, "TOPLEFT", 60, y - 3)
    scaleLabel:SetText("Window size")
    scaleLabel:SetTextColor(1, 1, 1)
    local scaleDesc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scaleDesc:SetPoint("LEFT", scaleLabel, "RIGHT", 10, 0)
    scaleDesc:SetText(GRAY .. "Scales the whole Capitalism! window.|r")
    S.scaleText = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    S.scaleText:SetPoint("LEFT", sl, "RIGHT", 16, 0)
    sl:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v * 20 + 0.5) / 20
        S.scaleText:SetText(string.format("%d%%", math.floor(v * 100 + 0.5)))
        S.pending = v
    end)
    -- applied on release: resizing the window while the handle is being dragged makes it jump
    sl:HookScript("OnMouseUp", function()
        if S.pending then
            FG.db.scale = S.pending
            FG:ApplySettings()
        end
    end)
    S.slider = sl
    y = y - 46

    -- price source and window position
    local srcLabel = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    srcLabel:SetPoint("TOPLEFT", c, "TOPLEFT", 60, y - 3)
    srcLabel:SetText("Price source")
    srcLabel:SetTextColor(1, 1, 1)
    local srcDesc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    srcDesc:SetPoint("LEFT", srcLabel, "RIGHT", 10, 0)
    srcDesc:SetText(GRAY .. "Auto, your own scan or Auctionator.|r")
    local sb = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    sb:SetSize(120, 22)
    sb:SetPoint("TOPRIGHT", c, "TOPRIGHT", -30, y + 2)
    sb:SetScript("OnClick", function()
        FG:CycleSource()
        FG:SettingsRefresh()
        FG:RefreshUI()
    end)
    S.sourceBtn = sb
    y = y - 28

    local posLabel = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    posLabel:SetPoint("TOPLEFT", c, "TOPLEFT", 60, y - 3)
    posLabel:SetText("Window position")
    posLabel:SetTextColor(1, 1, 1)
    local posDesc = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    posDesc:SetPoint("LEFT", posLabel, "RIGHT", 10, 0)
    posDesc:SetText(GRAY .. "Put the window back next to the Auction House.|r")
    local pb = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    pb:SetSize(120, 22)
    pb:SetPoint("TOPRIGHT", c, "TOPRIGHT", -30, y + 2)
    pb:SetText("Reset position")
    pb:SetScript("OnClick", function() FG:ResetPosition(); FG:Print("Window position reset.") end)
    y = y - 28

    local db = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    db:SetSize(150, 22)
    db:SetPoint("TOPLEFT", c, "TOPLEFT", 60, y)
    db:SetText("Restore defaults")
    db:SetScript("OnClick", function()
        for _, o in ipairs(OPTIONS) do FG.db[o.key] = o.default end
        FG.db.scale = 1
        FG:ApplySettings()
        FG:SettingsRefresh()
    end)

    local sb2 = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    sb2:SetSize(170, 22)
    sb2:SetPoint("LEFT", db, "RIGHT", 10, 0)
    sb2:SetText("Choose GUI style")
    sb2:SetScript("OnClick", function() if FG.ShowSetup then FG:ShowSetup() end end)

    self:ApplySettings()
end
