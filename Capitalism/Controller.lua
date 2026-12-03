-- Capitalism!: controller support. With the game's gamepad mode on (Options > Controls > Gamepad, CVar GamePadEnable), the open
-- Capitalism! window takes the pad's buttons, and gives them back to the game when it closes:
--   LB / RB     previous / next page          D-pad   move between the buttons and rows of the page (lists scroll at their edge)
--   A           press the highlighted one     B       close the window          Y   Today's Planner
-- The highlighted button shows its tooltip, as if the mouse were on it. Nothing is changed in the game's settings.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local C = {}
FG.Controller = C

local catcher, glow, hint, focus
local win

local function PadOn()
    if FG.db and FG.db.controller == false then return false end
    if not (GetCVarBool and GetCVarBool("GamePadEnable")) then return false end
    -- the gamepad mode can be on with no pad plugged in (seen in game: GamePadEnable 1, no device): only a connected pad counts
    local G = C_GamePad
    if G and G.GetAllDeviceIDs then
        local ok, ids = pcall(G.GetAllDeviceIDs)
        if ok and type(ids) == "table" and #ids == 0 then return false end
    end
    return true
end

local function PageFrame()
    local pg = M.pages and M.current and M.pages[M.current]
    return pg and pg.frame
end

-- every button of the page that can be pressed: shown, enabled, with something to do when clicked
local function Collect(frame, out)
    if not frame or not frame:IsVisible() then return out end
    local kids = { frame:GetChildren() }
    for _, k in ipairs(kids) do
        if k:IsVisible() then
            local isButton = k.IsObjectType and (k:IsObjectType("Button") or k:IsObjectType("CheckButton"))
            if isButton and (not k.IsEnabled or k:IsEnabled()) and k:GetScript("OnClick") and k:GetWidth() > 4 and k:GetHeight() > 4 then
                out[#out + 1] = k
            end
            Collect(k, out)
        end
    end
    return out
end
C.Collect = Collect

local function Center(f)
    local l, b, w, h = f:GetRect()
    if not l then return nil end
    return l + w / 2, b + h / 2
end

local function Leave()
    if focus then
        local fn = focus.GetScript and focus:GetScript("OnLeave")
        if fn then pcall(fn, focus) end
    end
end

local function SetFocus(b)
    Leave()
    focus = b
    if not glow then return end
    if not b then glow:Hide() return end
    glow:ClearAllPoints()
    glow:SetPoint("TOPLEFT", b, "TOPLEFT", -3, 3)
    glow:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 3, -3)
    glow:Show()
    local fn = b:GetScript("OnEnter")
    if fn then pcall(fn, b) end
end
C.SetFocus = SetFocus
function C.Focus() return focus end

-- the nearest button in a direction: ahead of us, weighing sideways distance more than distance ahead
local VEC = { up = { 0, 1 }, down = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }
local function Nearest(list, from, dir)
    local fx, fy = Center(from)
    if not fx then return nil end
    local v = VEC[dir]
    local best, bestScore
    for _, b in ipairs(list) do
        if b ~= from then
            local x, y = Center(b)
            if x then
                local dx, dy = x - fx, y - fy
                local ahead = dx * v[1] + dy * v[2]
                if ahead > 2 then
                    local side = math.abs(dx * v[2]) + math.abs(dy * v[1])
                    local score = ahead + side * 3
                    if not bestScore or score < bestScore then best, bestScore = b, score end
                end
            end
        end
    end
    return best
end
C.Nearest = Nearest

-- the first button: top left of the page
local function First(list)
    local best, bx, by
    for _, b in ipairs(list) do
        local x, y = Center(b)
        if x and (not best or y > by + 4 or (math.abs(y - by) <= 4 and x < bx)) then best, bx, by = b, x, y end
    end
    return best
end

-- a list at its edge: scroll it (its mouse wheel) and stay on the same row position
local function Scroll(from, dir)
    local f = from
    while f and f ~= win do
        local wheel = f.GetScript and f:GetScript("OnMouseWheel")
        if wheel then
            pcall(wheel, f, dir == "up" and 1 or -1)
            return true
        end
        f = f:GetParent()
    end
    return false
end

local function Move(dir)
    local page = PageFrame()
    if not page then return end
    local list = Collect(page, {})
    if #list == 0 then SetFocus(nil) return end
    if not focus or not focus:IsVisible() then SetFocus(First(list)) return end
    local nxt = Nearest(list, focus, dir)
    if nxt then SetFocus(nxt) return end
    if (dir == "up" or dir == "down") and Scroll(focus, dir) then SetFocus(focus) end   -- (the row now shows another entry)
end

local function Page(step)
    local order = M.order or {}
    local at = 1
    for i, k in ipairs(order) do if k == M.current then at = i end end
    local k = order[((at - 1 + step) % #order) + 1]
    if k then
        SetFocus(nil)
        M.Show(k)
    end
end

local DIRS = { PADDUP = "up", PADDDOWN = "down", PADDLEFT = "left", PADDRIGHT = "right" }
function C.Press(button)
    if DIRS[button] then Move(DIRS[button])
    elseif button == "PAD1" then
        if focus and focus:IsVisible() then
            local b = focus
            pcall(b.Click, b)
        else
            Move("down")
        end
    elseif button == "PAD2" then
        SetFocus(nil)
        if win then win:Hide() end
    elseif button == "PAD4" then
        SetFocus(nil)
        M.Show("nexthour")
    elseif button == "PADLSHOULDER" then Page(-1)
    elseif button == "PADRSHOULDER" then Page(1)
    end
end

local function Capture(on)
    if not catcher then return end
    local pad = on and PadOn()
    if catcher.EnableGamePadButton then pcall(catcher.EnableGamePadButton, catcher, pad and true or false) end
    if hint then hint:SetShown(pad and true or false) end
    if not pad then SetFocus(nil) end
end
C.Capture = Capture

local function Setup(f)
    if catcher or not f then return end
    win = f
    catcher = CreateFrame("Frame", nil, f)
    catcher:SetAllPoints(f)
    catcher:EnableMouse(false)
    catcher:SetScript("OnGamePadButtonDown", function(_, button) local ok, err = pcall(C.Press, button) if not ok then geterrorhandler()(err) end end)

    glow = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    glow:SetFrameStrata("TOOLTIP")
    if glow.SetBackdrop then
        glow:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
        glow:SetBackdropBorderColor(1, 0.82, 0.1, 0.95)
    end
    glow:EnableMouse(false)
    glow:Hide()

    hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", f, "BOTTOM", 0, -4)
    hint:SetText(L["A: press   B: close   LB / RB: page   D-pad: move   Y: today's planner"])
    hint:Hide()

    f:HookScript("OnShow", function() Capture(true) end)
    f:HookScript("OnHide", function() Capture(false) end)
    if f:IsShown() then Capture(true) end
end
C.Setup = Setup

-- the window is made the first time it opens: set up then
local ensure = M.Ensure
M.Ensure = function(...)
    local f = ensure(...)
    if not catcher then pcall(Setup, f) end
    return f
end

-- the gamepad switched on or off while the window is open
local ev = CreateFrame("Frame")
pcall(ev.RegisterEvent, ev, "CVAR_UPDATE")
pcall(ev.RegisterEvent, ev, "GAME_PAD_CONNECTED")
pcall(ev.RegisterEvent, ev, "GAME_PAD_DISCONNECTED")
ev:SetScript("OnEvent", function()
    if win and win:IsShown() then Capture(true) end
end)
