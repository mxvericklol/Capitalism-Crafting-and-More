-- Capitalism!: the theme and the widgets every page is made of.
-- Two looks, one set of pages: Modern (flat panels with 1 pixel borders, soft colours) and Classic (Blizzard's own frames: the dialog
-- border, gold-edged tooltip borders, red buttons, check boxes and the stock scroll knob). The look is chosen in Settings; every widget
-- reads it when it is made, so a change of look takes a reload.
local ADDON, FG = ...
local L = FG.L
local M = FG.M or {}
FG.M = M

local PALETTE = {
    -- Modern: a dark window you can see the world through, panels and cards a step lighter with clear edges, buttons edged brighter still
    modern = {
        window = { 0.035, 0.04, 0.055 }, bg = { 0.035, 0.04, 0.055 }, rail = { 0.025, 0.028, 0.04 }, panel = { 0.105, 0.115, 0.158 }, panel2 = { 0.155, 0.17, 0.228 },
        track = { 0.03, 0.035, 0.05 }, border = { 0.27, 0.29, 0.37 }, frame = { 0.62, 0.5, 0.21 }, btnLine = { 0.42, 0.45, 0.56 },
        gold = { 0.949, 0.757, 0.306 }, goldDark = { 0.14, 0.11, 0.02 }, goldBg = { 0.14, 0.12, 0.07 },
        text = { 0.91, 0.9, 0.86 }, mute = { 0.55, 0.565, 0.627 }, dim = { 0.4, 0.41, 0.47 },
        green = { 0.298, 0.816, 0.541 }, red = { 0.93, 0.36, 0.33 }, blue = { 0.35, 0.66, 1 }, purple = { 0.71, 0.55, 1 },
        btn = { 0.949, 0.757, 0.306 }, btnEdge = { 0.949, 0.757, 0.306 }, btnText = { 0.14, 0.11, 0.02 },
    },
    -- Classic: the colours of Blizzard's own windows - near black brown, gold-brown edges, the yellow of GameFontNormal, red buttons
    classic = {
        window = { 0.07, 0.055, 0.04 }, bg = { 0.07, 0.055, 0.04 }, rail = { 0.05, 0.04, 0.03 }, panel = { 0.11, 0.085, 0.06 }, panel2 = { 0.16, 0.12, 0.08 },
        track = { 0.04, 0.03, 0.02 }, border = { 0.5, 0.4, 0.2 }, frame = { 0.75, 0.6, 0.25 }, btnLine = { 0.5, 0.4, 0.2 },
        gold = { 1, 0.82, 0 }, goldDark = { 0.2, 0.12, 0 }, goldBg = { 0.24, 0.17, 0.04 },
        text = { 0.97, 0.95, 0.9 }, mute = { 0.76, 0.69, 0.53 }, dim = { 0.52, 0.46, 0.35 },
        green = { 0.25, 1, 0.25 }, red = { 1, 0.25, 0.2 }, blue = { 0.45, 0.75, 1 }, purple = { 0.75, 0.55, 1 },
        btn = { 0.56, 0.08, 0.05 }, btnEdge = { 1, 0.82, 0 }, btnText = { 1, 0.86, 0.1 },
    },
}
M.C = {}
for k, v in pairs(PALETTE.modern) do M.C[k] = { v[1], v[2], v[3] } end

-- the colours of a look, copied into M.C in place (code that kept a colour table keeps seeing the current look)
function M.UsePalette(name)
    local pal = PALETTE[name] or PALETTE.modern
    for k, v in pairs(pal) do
        local c = M.C[k] or {}
        c[1], c[2], c[3] = v[1], v[2], v[3]
        M.C[k] = c
    end
    M.look = PALETTE[name] and name or "modern"
    M.classic = (M.look == "classic")
end

-- the look chosen in Settings ("modern" until one is chosen)
function M.Style() return (FG.db and FG.db.uiStyle == "classic") and "classic" or "modern" end

-- every widget asks for the look when it is made; the first one (after the saved settings are loaded) sets it
local function Themed()
    if not M.themed and FG.db then
        M.themed = true
        M.UsePalette(M.Style())
    end
end
M.Themed = Themed

-- build something in a given look (the setup screen draws a small Modern and a small Classic window side by side)
function M.WithStyle(name, fn, ...)
    Themed()
    local was = M.look or "modern"
    M.UsePalette(name)
    local ok, res = pcall(fn, ...)
    M.UsePalette(was)
    if not ok then geterrorhandler()(res) end
    return res
end

-- a change of look: drawn at once when no window is built yet, otherwise after a reload (asked for)
function M.SetStyle(name)
    if name ~= "classic" and name ~= "modern" then return end
    local was = M.Style()
    FG.db.uiStyle = name
    if was == name then return end
    if not M.frame then M.UsePalette(name) return end
    if StaticPopupDialogs and StaticPopup_Show then
        StaticPopupDialogs["CAPITALISM_RELOAD_LOOK"] = StaticPopupDialogs["CAPITALISM_RELOAD_LOOK"] or {
            text = L["Capitalism! changes its look after the interface reloads. Reload now?"],
            button1 = ACCEPT or "Reload", button2 = CANCEL or "Later",
            OnAccept = function() ReloadUI() end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
        StaticPopup_Show("CAPITALISM_RELOAD_LOOK")
    else
        FG:Print(L["The new look shows after /reload."])
    end
end

-- How see-through the window is (Settings: Window background): the window ("window") and the rail take it; panels, cards and buttons
-- on them stay nearly solid, so they stand out against what shows through, and so does anything drawn in the window's dark colour
-- ("bg": the popups over a page - a route's drops, a mob's card - and the tiles), so nothing behind them reads through. Modern only: Classic draws Blizzard's own background textures (already
-- see-through), and its colours stay solid. The fills come back with their alpha, a fourth value.
local FILL_ALPHA = { bg = 0.98, panel = 0.94, panel2 = 0.97, track = 0.9, goldBg = 0.97 }
function M.BgAlpha()
    local a = FG.db and FG.db.bgAlpha
    if type(a) == "number" then return math.max(0.4, math.min(1, a)) end
    return M.classic and 1 or 0.8
end
function M.RGB(key)
    local c = type(key) == "table" and key or M.C[key] or M.C.text
    if not M.classic and type(key) == "string" then
        if key == "window" then return c[1], c[2], c[3], M.BgAlpha() end
        if key == "rail" then return c[1], c[2], c[3], math.min(1, M.BgAlpha() + 0.06) end
        local a = FILL_ALPHA[key]
        if a then return c[1], c[2], c[3], a end
    end
    return c[1], c[2], c[3]
end

M.FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- a font string: size in pixels, colour name or { r, g, b }
function M.Text(parent, size, color, justify, layer)
    Themed()
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(M.FONT, size, "")
    if M.classic then fs:SetShadowOffset(1, -1); fs:SetShadowColor(0, 0, 0, 1)
    else fs:SetShadowOffset(1, -1); fs:SetShadowColor(0, 0, 0, 0.8) end
    fs:SetTextColor(M.RGB(color or "text"))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local FLAT = {
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
}

-- Modern's borders are one SCREEN pixel wide. A border 1 UI unit wide is not a whole pixel at most UI scales, and the game rounds each
-- side on its own: one edge came out two pixels, the one across from it one (the window thicker on the left, a card on top). The edge
-- is sized in screen pixels instead (the Alts card glow does the same), and sized again when the window's or the game's scale changes.
local pixelBD, flatFrames = {}, setmetatable({}, { __mode = "k" })
local function ScreenPixel(f)
    local h = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
    local s = f.GetEffectiveScale and f:GetEffectiveScale() or 1
    if not h or h <= 0 or not s or s <= 0 then return 1 end
    return 768 / h / s
end
M.ScreenPixel = ScreenPixel
local function PlaceBevel(f, px)
    local hi, lo = f.bevel[1], f.bevel[2]
    hi:ClearAllPoints(); hi:SetPoint("TOPLEFT", px, -px); hi:SetPoint("TOPRIGHT", -px, -px); hi:SetHeight(px)
    lo:ClearAllPoints(); lo:SetPoint("BOTTOMLEFT", px, px); lo:SetPoint("BOTTOMRIGHT", -px, px); lo:SetHeight(px)
end
-- the flat backdrop with an edge of one screen pixel; the colours it had are kept (SetBackdrop paints a backdrop white)
local function SetFlat(f)
    flatFrames[f] = true
    local px = ScreenPixel(f)
    local key = math.floor(px * 10000 + 0.5)
    local bd = pixelBD[key]
    if not bd then
        bd = { bgFile = FLAT.bgFile, edgeFile = FLAT.edgeFile, edgeSize = px }
        pixelBD[key] = bd
    end
    if f.flatBD ~= bd then
        local fill, edge
        if f.flatBD and f.GetBackdropColor then
            fill, edge = { f:GetBackdropColor() }, { f:GetBackdropBorderColor() }
        end
        f.flatBD = bd
        f:SetBackdrop(bd)
        if fill and fill[1] then f:SetBackdropColor(unpack(fill)) end
        if edge and edge[1] then f:SetBackdropBorderColor(unpack(edge)) end
    end
    if type(f.bevel) == "table" then PlaceBevel(f, px) end
end
-- every Modern panel, card and button again (the window's scale or the game's UI scale changed)
function M.Repixel()
    if M.classic then return end
    for f in pairs(flatFrames) do SetFlat(f) end
end
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("UI_SCALE_CHANGED")
    ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
    ev:SetScript("OnEvent", function() M.Repixel() end)
end

-- Classic backdrops: the window (the dialog border on its dark background), the rail (dark background, tooltip border) and every other
-- panel (the gold-edged tooltip border; a flat 1 pixel edge on anything too small for it)
local DIALOG = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
local RAILBD = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 32, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local TIP = {
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
M.TIP_MIN = 18                                   -- the tooltip border needs this many pixels each way

-- a Classic panel keeps the colours it was given, so its backdrop can be changed (SetBackdrop resets them)
local function Remember(f)
    local sc, sbc = f.SetBackdropColor, f.SetBackdropBorderColor
    f.rawFill, f.rawEdge = sc, sbc
    f.SetBackdropColor = function(s, r, g, b, a) s.fillC = { r, g, b, a or 1 }; sc(s, r, g, b, a or 1) end
    f.SetBackdropBorderColor = function(s, r, g, b, a) s.edgeC = { r, g, b, a or 1 }; sbc(s, r, g, b, a or 1) end
end
local function UseBackdrop(f, bd)
    if f.bd == bd then return end
    f.bd = bd
    -- SetBackdrop paints the new backdrop white through SetBackdropColor (Blizzard's BackdropTemplateMixin), which would be kept as the
    -- panel's colour: keep the colours from before and put them back
    local fill, edge = f.fillC, f.edgeC
    f:SetBackdrop(bd)
    f.fillC, f.edgeC = fill, edge
    if fill then f.rawFill(f, unpack(fill)) end
    if edge then f.rawEdge(f, unpack(edge)) end
end
local function FitBackdrop(f)
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    UseBackdrop(f, (w >= M.TIP_MIN and h >= M.TIP_MIN) and TIP or FLAT)
end

-- the backdrop of a frame a page made itself (a card, a pill, a row): flat (Modern) or the tooltip border when there is room (Classic)
function M.Skin(f)
    Themed()
    if M.classic then
        Remember(f)
        UseBackdrop(f, FLAT)
        FitBackdrop(f)
        f:HookScript("OnSizeChanged", FitBackdrop)
    else
        M.Bevel(f)
        SetFlat(f)
    end
end

-- Modern: a faint light line just inside the top edge and a dark one inside the bottom, so a panel, card or button reads as raised
-- off the window (Classic's tooltip borders do this themselves)
local function Bevel(f)
    if M.classic or f.bevel then return end
    local hi = f:CreateTexture(nil, "BORDER")
    hi:SetColorTexture(1, 1, 1, 0.07)
    hi:SetPoint("TOPLEFT", 1, -1); hi:SetPoint("TOPRIGHT", -1, -1); hi:SetHeight(1)
    local lo = f:CreateTexture(nil, "BORDER")
    lo:SetColorTexture(0, 0, 0, 0.35)
    lo:SetPoint("BOTTOMLEFT", 1, 1); lo:SetPoint("BOTTOMRIGHT", -1, 1); lo:SetHeight(1)
    f.bevel = { hi, lo }
end
M.Bevel = Bevel

-- a panel: Modern - flat with a 1 pixel border; Classic - see above
function M.Panel(parent, fill, border)
    Themed()
    local f = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if M.classic then
        Remember(f)
        if border == "frame" then
            UseBackdrop(f, DIALOG)
            f:SetBackdropColor(1, 1, 1, 1)
            f:SetBackdropBorderColor(1, 1, 1, 1)
            return f
        elseif border == "rail" then
            UseBackdrop(f, RAILBD)
            f:SetBackdropColor(0.8, 0.8, 0.8, 1)
            f:SetBackdropBorderColor(M.RGB("border"))
            return f
        end
        UseBackdrop(f, FLAT)
        f:HookScript("OnSizeChanged", FitBackdrop)
    else
        if border ~= "frame" and border ~= "rail" then Bevel(f) end
        SetFlat(f)
    end
    f:SetBackdropColor(M.RGB(fill or "panel"))
    f:SetBackdropBorderColor(M.RGB(border or "border"))
    return f
end

-- A section of a page (a table with its header and filters, a column of a page): a solid, bordered area behind it, so the rows read
-- against one dark fill and not against the window (which can show the world through it) - the way the Professions page's panels do.
-- Drawn as textures on the page itself, at the very back: the page's own titles and texts, and every frame on it, stay above it.
-- x, y: its top left from the page's top left (y negative, down); w, h: its size.
function M.Backing(page, x, y, w, h, fill)
    local function Tex(layerSub)
        local t = page:CreateTexture(nil, "BACKGROUND", nil, layerSub)
        return t
    end
    local bg = Tex(-8)
    bg:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
    bg:SetSize(w, h)
    local r, g, b = M.RGB(fill or "track")
    bg:SetColorTexture(r, g, b, M.classic and 0.92 or 0.96)
    local px = (M.ScreenPixel and M.ScreenPixel(page)) or 1
    local edge = M.classic and px * 2 or px
    local er, eg, eb = M.RGB("border")
    local lines = {}
    for i = 1, 4 do
        local t = Tex(-7)
        t:SetColorTexture(er, eg, eb, M.classic and 0.85 or 1)
        lines[i] = t
    end
    lines[1]:SetPoint("TOPLEFT", bg, "TOPLEFT"); lines[1]:SetPoint("TOPRIGHT", bg, "TOPRIGHT"); lines[1]:SetHeight(edge)
    lines[2]:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT"); lines[2]:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT"); lines[2]:SetHeight(edge)
    lines[3]:SetPoint("TOPLEFT", bg, "TOPLEFT"); lines[3]:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT"); lines[3]:SetWidth(edge)
    lines[4]:SetPoint("TOPRIGHT", bg, "TOPRIGHT"); lines[4]:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT"); lines[4]:SetWidth(edge)
    return { bg = bg, lines = lines }
end

function M.Paint(f, fill, border)
    if fill then f:SetBackdropColor(M.RGB(fill)) end
    if border then f:SetBackdropBorderColor(M.RGB(border)) end
end

-- a font string whose text must stay on one line: the font goes down a point at a time (to `min`) until the text fits its width
function M.FitText(fs, size, min)
    local font, _, flags = fs:GetFont()
    local w = fs:GetWidth()
    for s = size, min or size - 3, -1 do
        fs:SetFont(font or M.FONT, s, flags or "")
        if not (w and w > 0) or fs:GetStringWidth() <= w then return s end
    end
    return min
end

---------------------------------------------------------------------------
-- Animation: one driver frame runs every active animation until it says it is done
---------------------------------------------------------------------------
local tickers = {}
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(_, dt)
    for i = #tickers, 1, -1 do
        if tickers[i](dt) then table.remove(tickers, i) end
    end
    if #tickers == 0 then driver:Hide() end
end)
function M.Animate(fn)
    tickers[#tickers + 1] = fn
    driver:Show()
end

local function Clamp(v) if v < 0 then return 0 elseif v > 1 then return 1 end return v end

---------------------------------------------------------------------------
-- Progress bar: fills smoothly to a new value, with a soft shine moving across the filled part
---------------------------------------------------------------------------
function M.Bar(parent, w, h, color)
    local b = M.Panel(parent, "track", "border")
    b:SetSize(w, h)
    if b.bevel then for _, t in ipairs(b.bevel) do t:Hide() end end
    b.inner = w - 2
    b.cur, b.target = 0, 0
    b.clip = CreateFrame("Frame", nil, b)
    b.clip:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.clip:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    b.clip:SetWidth(0.001)
    if b.clip.SetClipsChildren then b.clip:SetClipsChildren(true) end
    b.fill = b.clip:CreateTexture(nil, "ARTWORK")
    b.fill:SetAllPoints(b.clip)
    local function Fill(c)                              -- Classic: the stock status bar texture, tinted
        if M.classic then
            b.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
            b.fill:SetVertexColor(M.RGB(c))
        else
            b.fill:SetColorTexture(M.RGB(c))
        end
    end
    Fill(color or "gold")
    -- the glow: a soft light over the whole fill that slowly breathes, a little brighter at the end of the fill
    b.glow = b.clip:CreateTexture(nil, "OVERLAY")
    b.glow:SetAllPoints(b.clip)
    b.glow:SetColorTexture(1, 1, 1, 1)
    if b.glow.SetBlendMode then b.glow:SetBlendMode("ADD") end
    b.tip = b.clip:CreateTexture(nil, "OVERLAY")
    b.tip:SetPoint("TOPRIGHT", b.clip, "TOPRIGHT", 0, 0)
    b.tip:SetPoint("BOTTOMRIGHT", b.clip, "BOTTOMRIGHT", 0, 0)
    b.tip:SetWidth(3)
    b.tip:SetColorTexture(1, 1, 1, 1)
    if b.tip.SetBlendMode then b.tip:SetBlendMode("ADD") end
    b.phase = math.random() * 0.6

    local function Apply()
        b.clip:SetWidth(math.max(0.001, b.cur * b.inner))
        b.clip:SetShown(b.cur > 0.002)
    end
    function b:SetColor(color2) Fill(color2) end
    function b:SetProgress(v, instant)
        b.target = Clamp(v or 0)
        if instant or not b:IsVisible() then
            b.cur = b.target
            Apply()
            return
        end
        if b.animating then return end
        b.animating = true
        M.Animate(function(dt)
            local diff = b.target - b.cur
            if math.abs(diff) < 0.002 then
                b.cur, b.animating = b.target, false
                Apply()
                return true
            end
            b.cur = b.cur + diff * math.min(1, dt * 5)
            Apply()
        end)
    end
    -- the glow breathes (about 3 s a breath), only while the bar is on screen and has something filled
    b:SetScript("OnUpdate", function(s, dt)
        if s.cur < 0.02 then s.glow:Hide(); s.tip:Hide() return end
        s.phase = (s.phase + dt / 3) % 1
        local k = 0.5 - 0.5 * math.cos(s.phase * 2 * math.pi)       -- 0 to 1 and back, smoothly
        s.glow:SetAlpha(0.02 + 0.09 * k)
        s.tip:SetAlpha(0.15 + 0.3 * k)
        s.glow:Show(); s.tip:Show()
    end)
    Apply()
    return b
end

-- a number that counts up to its value
function M.CountTo(fs, to, format, from)
    local cur = from or 0
    local f = format or "%d"
    M.Animate(function(dt)
        local diff = to - cur
        if math.abs(diff) < 0.5 then fs:SetText(f:format(to)) return true end
        cur = cur + diff * math.min(1, dt * 6)
        fs:SetText(f:format(math.floor(cur + 0.5)))
    end)
end

-- an amount of money that counts from `from` (default: what it shows now) to `to`; signed = green "+" / red "-"
function M.CountMoney(fs, to, from, signed, plain)
    to = math.floor(to or 0)
    local function Fmt(v)
        v = math.floor(v + 0.5)
        if signed then
            if v == 0 then return FG.FormatMoney(0, plain) end
            return (v > 0 and "|cff4dd08a+" or "|cffed5c54-") .. FG.FormatMoney(math.abs(v), true) .. "|r"
        end
        return FG.FormatMoney(v, plain)
    end
    local cur = from or fs.moneyShown or 0
    fs.moneyShown = to
    fs.countId = (fs.countId or 0) + 1
    local id = fs.countId
    if not fs:IsVisible() or cur == to then fs:SetText(Fmt(to)) return end
    local t, dur = 0, 0.7
    M.Animate(function(dt)
        if fs.countId ~= id then return true end              -- a newer count took over
        t = t + dt
        local k = math.min(1, t / dur)
        k = 1 - (1 - k) ^ 3                                    -- ease out
        fs:SetText(Fmt(cur + (to - cur) * k))
        return k >= 1
    end)
end

-- fade a frame in after `delay` seconds (rows of a list that just got new data, cards of a page that just opened)
function M.FadeIn(f, delay, dur)
    if not f:IsVisible() then f:SetAlpha(1) return end
    f:SetAlpha(0)
    f.fadeId = (f.fadeId or 0) + 1
    local id, t = f.fadeId, -(delay or 0)
    dur = dur or 0.25
    M.Animate(function(dt)
        if f.fadeId ~= id then return true end
        t = t + dt
        if t <= 0 then return false end
        local k = math.min(1, t / dur)
        f:SetAlpha(k)
        return k >= 1
    end)
end

-- a soft pulse (a "live" dot): the alpha of a texture goes up and down while its frame is shown
function M.Pulse(tex, speed)
    local holder = CreateFrame("Frame", nil, tex:GetParent())
    local t = 0
    holder:SetScript("OnUpdate", function(_, dt)
        t = t + dt * (speed or 2.4)
        tex:SetAlpha(0.45 + 0.55 * (0.5 + 0.5 * math.sin(t)))
    end)
    return holder
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
function M.Button(parent, text, w, h, primary)
    Themed()
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(w, h or 26)
    if M.classic then
        Remember(b)
        UseBackdrop(b, ((h or 26) >= M.TIP_MIN and w >= M.TIP_MIN) and TIP or FLAT)
        b:HookScript("OnSizeChanged", FitBackdrop)
    else
        Bevel(b)
        SetFlat(b)
    end
    b.primary = primary and true or false
    b.label = M.Text(b, 12, primary and "btnText" or "text", "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    if primary and not M.classic then b.label:SetShadowColor(0, 0, 0, 0) end   -- (dark text on gold: a black shadow only smudges it)
    b.label:SetText(text or "")
    local function Paint(state)
        if M.classic then
            -- Classic: red buttons with gold text and a gold edge on hover; the main action a brighter red
            if not b:IsEnabled() then
                b:SetBackdropColor(0.13, 0.1, 0.08, 1); b:SetBackdropBorderColor(0.35, 0.3, 0.22)
                b.label:SetTextColor(0.5, 0.45, 0.38)
                return
            end
            local base = b.primary and { 0.62, 0.1, 0.06 } or { 0.36, 0.07, 0.05 }
            local k = state == "down" and 0.75 or (state == "hover" and 1.25 or 1)
            b:SetBackdropColor(math.min(1, base[1] * k), math.min(1, base[2] * k), math.min(1, base[3] * k), 1)
            if state == "normal" then b:SetBackdropBorderColor(M.RGB(b.primary and "gold" or "border"))
            else b:SetBackdropBorderColor(M.RGB("gold")) end
            b.label:SetTextColor(M.RGB(b.primary and "btnText" or "gold"))
            return
        end
        if not b:IsEnabled() then
            b:SetBackdropColor(0.09, 0.1, 0.14, 1); b:SetBackdropBorderColor(M.RGB("border"))
            b.label:SetTextColor(M.RGB("dim"))
            return
        end
        if b.primary then
            local k = state == "down" and 0.85 or (state == "hover" and 1.08 or 1)
            local r, g, bl = M.RGB("btn")
            b:SetBackdropColor(math.min(1, r * k), math.min(1, g * k), math.min(1, bl * k), 1)
            b:SetBackdropBorderColor(M.RGB("btnEdge"))
            b.label:SetTextColor(M.RGB("btnText"))
        else
            if state == "hover" then b:SetBackdropColor(0.21, 0.23, 0.31, 1); b:SetBackdropBorderColor(M.RGB("gold"))
            elseif state == "down" then b:SetBackdropColor(0.1, 0.11, 0.16, 1); b:SetBackdropBorderColor(M.RGB("gold"))
            else b:SetBackdropColor(M.RGB("panel2")); b:SetBackdropBorderColor(M.RGB("btnLine")) end
            b.label:SetTextColor(M.RGB("text"))
        end
    end
    b.Paint = Paint
    b:SetScript("OnEnter", function(s) Paint("hover"); if s.tip then GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(s.tip, 1, 1, 1, true); GameTooltip:Show() end end)
    b:SetScript("OnLeave", function() Paint("normal"); GameTooltip:Hide() end)
    b:SetScript("OnMouseDown", function() Paint("down") end)
    b:SetScript("OnMouseUp", function(s) Paint(s:IsMouseOver() and "hover" or "normal") end)
    local setEnabled = b.SetEnabled
    b.SetEnabled = function(s, on) setEnabled(s, on); Paint("normal") end
    function b:SetLabel(t) self.label:SetText(t) end
    Paint("normal")
    return b
end

-- an icon (the game's own) in a bordered square
function M.IconBox(parent, size, texture, accent)
    local f = M.Panel(parent, "track", accent or "border")
    f:SetSize(size, size)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    local pad = M.classic and 3 or 2                    -- (room for the Classic tooltip border)
    f.tex:SetPoint("TOPLEFT", pad, -pad)
    f.tex:SetPoint("BOTTOMRIGHT", -pad, pad)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if texture then f.tex:SetTexture(texture) end
    function f:SetIcon(t) self.tex:SetTexture(t) end
    function f:SetAccent(c) self:SetBackdropBorderColor(M.RGB(c)) end
    return f
end

-- a small label chip
function M.Chip(parent, text, color)
    local c = M.Panel(parent, "panel2", "border")
    c.text = M.Text(c, 11, color or "mute")
    c.text:SetPoint("CENTER")
    function c:SetLabel(t, col)
        self.text:SetText(t)
        if col then self.text:SetTextColor(M.RGB(col)) end
        self:SetSize(self.text:GetStringWidth() + 16, 20)
    end
    c:SetLabel(text or "", color)
    return c
end

-- an on/off switch: an oval track with a round knob that slides over
local CIRCLE = "Interface\\AddOns\\Capitalism\\Modern\\circle.tga"   -- a smooth, anti-aliased white circle
local function Pill(parent, w, h, level)
    local pill = { w = w, h = h }
    local function Cap(point, dx)
        local t = parent:CreateTexture(nil, "ARTWORK", nil, level)
        t:SetSize(h, h)
        t:SetPoint(point, parent, point, dx, 0)
        t:SetTexture(CIRCLE)
        return t
    end
    pill.l, pill.r = Cap("LEFT", 0), Cap("RIGHT", 0)
    pill.m = parent:CreateTexture(nil, "ARTWORK", nil, level)
    pill.m:SetPoint("LEFT", parent, "LEFT", h / 2, 0)
    pill.m:SetPoint("RIGHT", parent, "RIGHT", -h / 2, 0)
    pill.m:SetHeight(h)
    pill.m:SetColorTexture(1, 1, 1, 1)
    function pill:SetColor(r, g, b)
        self.l:SetVertexColor(r, g, b); self.r:SetVertexColor(r, g, b); self.m:SetVertexColor(r, g, b)
    end
    return pill
end

function M.Switch(parent, get, set)
    Themed()
    if M.classic then
        -- Classic: the stock check box
        local s = CreateFrame("Button", nil, parent)
        s:SetSize(26, 26)
        s.box = s:CreateTexture(nil, "ARTWORK")
        s.box:SetAllPoints()
        s.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
        s.check = s:CreateTexture(nil, "OVERLAY")
        s.check:SetAllPoints()
        s.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        s.hl = s:CreateTexture(nil, "HIGHLIGHT")
        s.hl:SetAllPoints()
        s.hl:SetTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
        s.hl:SetBlendMode("ADD")
        function s:Refresh() s.check:SetShown(get() and true or false) end
        s:SetScript("OnClick", function(self2) set(not get()); self2:Refresh() end)
        s:Refresh()
        return s
    end
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(38, 20)
    -- the border is a slightly bigger oval behind the fill
    s.border = Pill(s, 38, 20, 0)
    local inner = CreateFrame("Frame", nil, s)
    inner:SetPoint("TOPLEFT", 1, -1); inner:SetPoint("BOTTOMRIGHT", -1, 1)
    s.fill = Pill(inner, 36, 18, 1)
    s.knob = inner:CreateTexture(nil, "OVERLAY", nil, 3)           -- on the inner frame: a frame above the border and the fill
    s.knob:SetSize(14, 14)
    s.knob:SetTexture(CIRCLE)
    s.pos = nil                                           -- knob position: 0 off, 1 on
    local function Place(v) s.knob:ClearAllPoints(); s.knob:SetPoint("LEFT", s, "LEFT", 3 + v * 18, 0) end
    function s:Refresh(instant)
        local on = get() and true or false
        if on then
            s.border:SetColor(M.RGB("gold")); s.fill:SetColor(M.RGB("gold")); s.knob:SetVertexColor(0.14, 0.11, 0.02)
        else
            s.border:SetColor(M.RGB("border")); s.fill:SetColor(M.RGB("track")); s.knob:SetVertexColor(0.62, 0.64, 0.72)
        end
        local to = on and 1 or 0
        if instant or s.pos == nil or not s:IsVisible() then s.pos = to; Place(to) return end
        if s.pos == to then return end
        M.Animate(function(dt)
            local d = to - s.pos
            if math.abs(d) < 0.02 then s.pos = to; Place(to) return true end
            s.pos = s.pos + d * math.min(1, dt * 14)
            Place(s.pos)
        end)
    end
    s:SetScript("OnClick", function(self2) set(not get()); self2:Refresh() end)
    s:Refresh(true)
    return s
end

-- a segmented choice: options = { { key, label }, ... }
function M.Segments(parent, options, get, set, width)
    local f = CreateFrame("Frame", nil, parent)
    local n = #options
    local w = (width or 220) / n
    f:SetSize(w * n, 26)
    f.buttons = {}
    local function Refresh()
        for _, b in ipairs(f.buttons) do
            local on = (get() == b.key)
            if M.classic then b:SetBackdropColor(M.RGB(on and "goldBg" or "track"))
            else b:SetBackdropColor(on and 0.2 or 0.1, on and 0.165 or 0.11, on and 0.07 or 0.155, on and 1 or 0.95) end
            b:SetBackdropBorderColor(M.RGB(on and "gold" or (M.classic and "border" or "btnLine")))
            b.label:SetTextColor(M.RGB(on and "gold" or "mute"))
        end
    end
    for i, o in ipairs(options) do
        local b = M.Button(f, o[2], w, 26)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * w, 0)
        b.key = o[1]
        b.Paint = function() end
        b:SetScript("OnEnter", nil); b:SetScript("OnLeave", nil); b:SetScript("OnMouseDown", nil); b:SetScript("OnMouseUp", nil)
        b:SetScript("OnClick", function() set(o[1]); Refresh() end)
        f.buttons[i] = b
    end
    f.Refresh = Refresh
    Refresh()
    return f
end

-- a scrolling list with a fixed number of reusable rows (mouse wheel, slim scroll thumb)
-- create(list, i) -> a row frame; fill(row, data, index) sets it up
function M.List(parent, w, h, rowH, create, fill)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f:EnableMouseWheel(true)
    f.rows, f.data, f.offset = {}, {}, 0
    f.n = math.max(1, math.floor(h / rowH))
    for i = 1, f.n do
        local r = create(f, i)
        r:SetParent(f)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(i - 1) * rowH)
        r:SetSize(w - 10, rowH - 2)
        f.rows[i] = r
    end
    -- the scroll bar: click on the track to jump there, drag the thumb (the mouse wheel works too)
    f.bar = CreateFrame("Button", nil, f)
    f.bar:SetPoint("TOPRIGHT", 0, 0); f.bar:SetPoint("BOTTOMRIGHT", 0, 0); f.bar:SetWidth(10)
    f.track = f.bar:CreateTexture(nil, "BACKGROUND")
    f.track:SetColorTexture(M.RGB("track"))
    f.track:SetPoint("TOPRIGHT", 0, 0); f.track:SetPoint("BOTTOMRIGHT", 0, 0); f.track:SetWidth(6)
    f.thumb = f.bar:CreateTexture(nil, "ARTWORK")
    -- the thumb: a slim bar (Modern) or the stock scroll knob (Classic), lit while it is hovered or dragged
    local function Thumb(key)
        if M.classic then
            local k = key == "border" and 0.8 or 1
            f.thumb:SetVertexColor(k, k, key == "gold" and 0.6 or k)
        else
            f.thumb:SetColorTexture(M.RGB(key))
        end
    end
    if M.classic then
        f.thumb:SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
        f.thumb:SetTexCoord(0.2, 0.8, 0.125, 0.875)
        f.thumb:SetWidth(10)
        f.track:SetWidth(8)
    else
        f.thumb:SetWidth(6)
    end
    Thumb("border")
    local function FromCursor(grab)
        local total = #f.data
        if total <= f.n then return end
        local th = f.thumb:GetHeight()
        local _, cy = GetCursorPosition()
        local y = f.bar:GetTop() - cy / f.bar:GetEffectiveScale()            -- pixels from the top of the bar
        local frac = (y - (grab or th / 2)) / math.max(1, h - th)
        f.offset = math.floor(math.max(0, math.min(1, frac)) * (total - f.n) + 0.5)
        f:Update()
    end
    f.bar:SetScript("OnMouseDown", function(bar)
        local th = f.thumb:GetHeight()
        local _, cy = GetCursorPosition()
        local y = bar:GetTop() - cy / bar:GetEffectiveScale()
        local top = (h - th) * f.offset / math.max(1, #f.data - f.n)
        -- on the thumb: keep the point you grabbed; on the track: the thumb centres on the click
        local grab = (y >= top and y <= top + th) and (y - top) or (th / 2)
        f.grab = grab
        FromCursor(grab)
        bar:SetScript("OnUpdate", function() FromCursor(f.grab) end)
        Thumb("gold")
    end)
    f.bar:SetScript("OnMouseUp", function(bar)
        bar:SetScript("OnUpdate", nil)
        Thumb("mute")
    end)
    f.bar:SetScript("OnEnter", function() if not f.bar:GetScript("OnUpdate") then Thumb("mute") end end)
    f.bar:SetScript("OnLeave", function() if not f.bar:GetScript("OnUpdate") then Thumb("border") end end)
    function f:Update()
        local total = #self.data
        self.offset = math.max(0, math.min(self.offset, total - self.n))
        for i, r in ipairs(self.rows) do
            local d = self.data[self.offset + i]
            if d ~= nil then fill(r, d, self.offset + i); r:Show() else r:Hide() end
        end
        local show = total > self.n
        self.bar:SetShown(show)
        if show then
            local th = math.max(18, h * self.n / total)
            self.thumb:SetHeight(th)
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOPRIGHT", 0, -(h - th) * self.offset / (total - self.n))
        end
    end
    function f:SetData(d, keep)
        self.data = d or {}
        if not keep then self.offset = 0 end
        self:Update()
    end
    function f:ScrollTo(i)
        if i < self.offset + 1 then self.offset = i - 1 elseif i > self.offset + self.n then self.offset = i - self.n end
        self:Update()
    end
    f:SetScript("OnMouseWheel", function(s, delta) s.offset = s.offset - delta * 2; s:Update() end)
    return f
end
