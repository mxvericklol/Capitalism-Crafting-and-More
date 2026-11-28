-- Capitalism!: the Modern GUI - theme and widgets.
-- The Modern GUI is a second, separate interface (this folder). It reads the same planner, price and route code as the Classic GUI and
-- never changes it. Everything here is flat panels with 1 pixel borders, the game's own icons, and small animations.
local ADDON, FG = ...
local M = FG.M or {}
FG.M = M

M.C = {
    bg = { 0.078, 0.086, 0.118 }, rail = { 0.055, 0.063, 0.086 }, panel = { 0.102, 0.114, 0.161 }, panel2 = { 0.14, 0.155, 0.215 },
    track = { 0.047, 0.055, 0.078 }, border = { 0.165, 0.18, 0.247 }, frame = { 0.33, 0.27, 0.11 },
    gold = { 0.949, 0.757, 0.306 }, goldDark = { 0.14, 0.11, 0.02 }, goldBg = { 0.14, 0.12, 0.07 },
    text = { 0.91, 0.9, 0.86 }, mute = { 0.55, 0.565, 0.627 }, dim = { 0.4, 0.41, 0.47 },
    green = { 0.298, 0.816, 0.541 }, red = { 0.93, 0.36, 0.33 }, blue = { 0.35, 0.66, 1 },
}

function M.RGB(key)
    local c = type(key) == "table" and key or M.C[key] or M.C.text
    return c[1], c[2], c[3]
end

M.FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- a font string: size in pixels, colour name or { r, g, b }
function M.Text(parent, size, color, justify, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(M.FONT, size, "")
    fs:SetTextColor(M.RGB(color or "text"))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local FLAT = {
    bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
}

-- a flat panel with a 1 pixel border
function M.Panel(parent, fill, border)
    local f = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetBackdrop(FLAT)
    f:SetBackdropColor(M.RGB(fill or "panel"))
    f:SetBackdropBorderColor(M.RGB(border or "border"))
    return f
end

function M.Paint(f, fill, border)
    if fill then f:SetBackdropColor(M.RGB(fill)) end
    if border then f:SetBackdropBorderColor(M.RGB(border)) end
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
    b.inner = w - 2
    b.cur, b.target = 0, 0
    b.clip = CreateFrame("Frame", nil, b)
    b.clip:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.clip:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    b.clip:SetWidth(0.001)
    if b.clip.SetClipsChildren then b.clip:SetClipsChildren(true) end
    b.fill = b.clip:CreateTexture(nil, "ARTWORK")
    b.fill:SetAllPoints(b.clip)
    b.fill:SetColorTexture(M.RGB(color or "gold"))
    b.shine = b.clip:CreateTexture(nil, "OVERLAY")
    b.shine:SetSize(26, h)
    b.shine:SetColorTexture(1, 1, 1, 0.13)
    b.phase = math.random()

    local function Apply()
        b.clip:SetWidth(math.max(0.001, b.cur * b.inner))
        b.clip:SetShown(b.cur > 0.002)
    end
    function b:SetColor(color2) self.fill:SetColorTexture(M.RGB(color2)) end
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
    -- the shine: only while the bar is on screen and has something filled
    b:SetScript("OnUpdate", function(s, dt)
        if s.cur < 0.05 then s.shine:Hide() return end
        s.shine:Show()
        s.phase = (s.phase + dt * 0.35) % 1.6
        local fw = s.cur * s.inner
        s.shine:ClearAllPoints()
        s.shine:SetPoint("LEFT", s.clip, "LEFT", (s.phase - 0.2) / 1.2 * fw - 13, 0)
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
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(w, h or 26)
    b:SetBackdrop(FLAT)
    b.primary = primary and true or false
    b.label = M.Text(b, 12, primary and "goldDark" or "text", "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(text or "")
    local function Paint(state)
        if not b:IsEnabled() then
            b:SetBackdropColor(0.09, 0.1, 0.14, 1); b:SetBackdropBorderColor(M.RGB("border"))
            b.label:SetTextColor(M.RGB("dim"))
            return
        end
        if b.primary then
            local k = state == "down" and 0.85 or (state == "hover" and 1.08 or 1)
            local r, g, bl = M.RGB("gold")
            b:SetBackdropColor(math.min(1, r * k), math.min(1, g * k), math.min(1, bl * k), 1)
            b:SetBackdropBorderColor(r, g, bl)
            b.label:SetTextColor(M.RGB("goldDark"))
        else
            if state == "hover" then b:SetBackdropColor(0.18, 0.2, 0.28, 1); b:SetBackdropBorderColor(M.RGB("gold"))
            elseif state == "down" then b:SetBackdropColor(0.1, 0.11, 0.16, 1); b:SetBackdropBorderColor(M.RGB("gold"))
            else b:SetBackdropColor(M.RGB("panel2")); b:SetBackdropBorderColor(M.RGB("border")) end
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
    f.tex:SetPoint("TOPLEFT", 2, -2)
    f.tex:SetPoint("BOTTOMRIGHT", -2, 2)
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
            b:SetBackdropColor(on and 0.16 or 0.09, on and 0.14 or 0.1, on and 0.07 or 0.14, 1)
            b:SetBackdropBorderColor(on and M.C.gold[1] or M.C.border[1], on and M.C.gold[2] or M.C.border[2], on and M.C.gold[3] or M.C.border[3])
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
    f.thumb:SetColorTexture(M.RGB("border"))
    f.thumb:SetWidth(6)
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
        f.thumb:SetColorTexture(M.RGB("gold"))
    end)
    f.bar:SetScript("OnMouseUp", function(bar)
        bar:SetScript("OnUpdate", nil)
        f.thumb:SetColorTexture(M.RGB("mute"))
    end)
    f.bar:SetScript("OnEnter", function() if not f.bar:GetScript("OnUpdate") then f.thumb:SetColorTexture(M.RGB("mute")) end end)
    f.bar:SetScript("OnLeave", function() if not f.bar:GetScript("OnUpdate") then f.thumb:SetColorTexture(M.RGB("border")) end end)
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
