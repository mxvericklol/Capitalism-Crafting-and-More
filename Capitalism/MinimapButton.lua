-- Capitalism!: the minimap button. A round button on the edge of the minimap: left-click opens or closes the Capitalism! window (anywhere,
-- not only at the Auction House), right-click opens it on Settings, and dragging moves it round the minimap. Where it sits is kept as an
-- angle (db.minimapPos, degrees, 0 = right, counter-clockwise); Settings > "Minimap button" (db.minimapButton) shows or hides it.
local ADDON, FG = ...

local BUTTON_SIZE = 31
local EDGE = 10                    -- how far outside the minimap's edge the button's centre sits
local DEFAULT_POS = 200

local button

-- Which quarters of the minimap are round (true) or square (false), for minimap shapes other than round: { bottom-right, bottom-left,
-- top-right, top-left } as quarter 1..4 below. Addons that make the minimap square set GetMinimapShape.
local SHAPES = {
    ROUND = { true, true, true, true }, SQUARE = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true }, ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false }, ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true }, ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true }, ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true }, ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true }, ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

-- the point on the minimap's edge at an angle: on the circle for a round quarter, on the square's border for a square one
local function Place(angleDeg)
    if not (button and Minimap) then return end
    local a = math.rad(angleDeg or DEFAULT_POS)
    local cx, cy = math.cos(a), math.sin(a)
    local quarter = 1
    if cx < 0 then quarter = quarter + 1 end
    if cy > 0 then quarter = quarter + 2 end
    local shape = (GetMinimapShape and GetMinimapShape()) or "ROUND"
    local round = (SHAPES[shape] or SHAPES.ROUND)[quarter]
    local rw = Minimap:GetWidth() / 2 + EDGE
    local rh = Minimap:GetHeight() / 2 + EDGE
    local x, y
    if round then
        x, y = cx * rw, cy * rh
    else
        -- a square corner: go out along the angle until the square's border, then stay on it
        local dw, dh = math.sqrt(2) * rw - 10, math.sqrt(2) * rh - 10
        x = math.max(-rw, math.min(cx * dw, rw))
        y = math.max(-rh, math.min(cy * dh, rh))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- the angle from the minimap's centre to the mouse
local function CursorAngle()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    return math.deg(math.atan2(py - my, px - mx)) % 360
end

local function OpenSettings()
    local f = FG.M and FG.M.frame
    if FG.db and FG.db.uiStyle == "modern" and FG.M then
        if not (f and f:IsShown()) then FG:ToggleUI(true) end
        if FG.M.Show then FG.M.Show("settings") end
    elseif FG.ToggleUI then
        FG:ToggleUI(true)
    end
end

local function Build()
    if button then return button end
    button = CreateFrame("Button", "CapitalismMinimapButton", Minimap)
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    -- the usual minimap button look: a dark disc, the coin, and the gold tracking ring round it
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    button.icon = icon
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(53, 53)
    ring:SetPoint("TOPLEFT")

    -- the icon sinks a little while pressed
    button:SetScript("OnMouseDown", function() icon:SetTexCoord(0, 1, 0, 1) end)
    button:SetScript("OnMouseUp", function() icon:SetTexCoord(0.05, 0.95, 0.05, 0.95) end)

    button:SetScript("OnClick", function(_, which)
        if which == "RightButton" then OpenSettings()
        elseif FG.ToggleUI then FG:ToggleUI(true) end
    end)
    button:SetScript("OnDragStart", function(s)
        s:LockHighlight()
        GameTooltip:Hide()
        s:SetScript("OnUpdate", function()
            local angle = CursorAngle()
            if FG.db then FG.db.minimapPos = angle end
            Place(angle)
        end)
    end)
    button:SetScript("OnDragStop", function(s)
        s:SetScript("OnUpdate", nil)
        s:UnlockHighlight()
        icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    end)
    button:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cffffd100Capitalism!|r")
        GameTooltip:AddLine("Left-click: open or close the window", 1, 1, 1)
        GameTooltip:AddLine("Right-click: Settings", 1, 1, 1)
        GameTooltip:AddLine("Drag: move round the minimap", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

-- shows or hides the button as the setting says (Settings, /cap minimap), and puts it where it was left
function FG:UpdateMinimapButton()
    if not (self.db and Minimap) then return end
    if self.db.minimapButton == false then
        if button then button:Hide() end
        return
    end
    Build()
    Place(self.db.minimapPos or DEFAULT_POS)
    button:Show()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    FG:UpdateMinimapButton()
    -- addons that make the minimap square say so after they load: place it again a moment later
    if C_Timer then C_Timer.After(1, function() if button and button:IsShown() then Place(FG.db and FG.db.minimapPos) end end) end
end)
