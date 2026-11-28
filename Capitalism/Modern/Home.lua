-- Capitalism!: Modern GUI - Home, the dashboard.
--   top    : a greeting, and the gold on this character (what it gained today, and all your characters on this realm together)
--   tiles  : profit today, this week, lifetime, and what your crafted stock is worth (unsold + listed)
--   middle : profit of the last 14 days as a bar chart, and how fresh your Auction House prices are
--   bottom : your professions with their skill bars, what is running now (the tracker or a route, live) and your crates and writs
-- Everything animates in when the page opens: the tiles fade in one after another, the amounts count up, the bars of the chart grow and
-- the skill bars fill. Clicking a card opens the page it comes from.
-- Gold per character is noted here (db.gold): the money on login and whenever it changes, and what it was when the day began.
local ADDON, FG = ...
local M = FG.M

local CW = 766
local LEFT_W, RIGHT_W = 470, 288
local H = {}

local function Money(c) return FG.FormatMoney(c or 0) end
local function Signed(c)
    if not c or c == 0 then return Money(0) end
    return (c >= 0 and "|cff4dd08a+" or "|cffed5c54-") .. FG.FormatMoney(math.abs(c), true) .. "|r"
end

---------------------------------------------------------------------------
-- Gold per character
---------------------------------------------------------------------------
local function CharKey()
    return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end
local function Today() return date("%Y-%m-%d") end

local function NoteGold()
    if not (FG.db and GetMoney) then return end
    local ok, money = pcall(GetMoney)
    if not ok or type(money) ~= "number" then return end
    FG.db.gold = FG.db.gold or {}
    local k = CharKey()
    local g = FG.db.gold[k] or {}
    if g.day ~= Today() then g.day, g.dayStart = Today(), g.money or money end   -- the first sight of the day starts it
    g.money, g.t = money, time()
    FG.db.gold[k] = g
end

function H.Gold()
    NoteGold()
    local g = FG.db.gold and FG.db.gold[CharKey()]
    if not g then return nil end
    local realm = "-" .. (GetRealmName and GetRealmName() or "?")
    local all, chars = 0, 0
    for k, v in pairs(FG.db.gold) do
        if k:sub(-#realm) == realm and v.money then all, chars = all + v.money, chars + 1 end
    end
    return g.money, (g.day == Today()) and (g.money - (g.dayStart or g.money)) or 0, all, chars
end

local goldEv = CreateFrame("Frame")
goldEv:RegisterEvent("PLAYER_ENTERING_WORLD")
goldEv:RegisterEvent("PLAYER_MONEY")
goldEv:SetScript("OnEvent", function()
    NoteGold()
    if H.root and H.root:IsVisible() then H.RefreshGold() end
end)

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------
local function Card(parent, x, y, w, h, title, page)
    local c = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    c:SetBackdropColor(M.RGB("panel")); c:SetBackdropBorderColor(M.RGB("border"))
    c:SetSize(w, h)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if title then
        c.title = M.Text(c, 10, "mute")
        c.title:SetPoint("TOPLEFT", 12, -10)
        c.title:SetText(title)
    end
    if page then
        c.go = M.Text(c, 10, "dim", "RIGHT")
        c.go:SetPoint("TOPRIGHT", -12, -10)
        c.go:SetText("open  >")
        c:SetScript("OnEnter", function(s) s:SetBackdropBorderColor(M.RGB("gold")); s.go:SetTextColor(M.RGB("gold")) end)
        c:SetScript("OnLeave", function(s) s:SetBackdropBorderColor(M.RGB("border")); s.go:SetTextColor(M.RGB("dim")) end)
        c:SetScript("OnClick", function() M.Show(page) end)
    end
    return c
end

local function Kpi(parent, x, w, label, tip, color, page)
    local t = Card(parent, x, -84, w, 64, nil, page)
    if t.go then t.go:Hide() end
    t.accent = t:CreateTexture(nil, "ARTWORK")
    t.accent:SetPoint("TOPLEFT", 1, -1); t.accent:SetPoint("BOTTOMLEFT", 1, 1); t.accent:SetWidth(3)
    t.accent:SetColorTexture(M.RGB(color))
    t.label = M.Text(t, 10, "mute"); t.label:SetPoint("TOPLEFT", 14, -10); t.label:SetText(label:upper())
    t.value = M.Text(t, 17, "text"); t.value:SetPoint("TOPLEFT", 14, -26)
    t.note = M.Text(t, 10, "dim"); t.note:SetPoint("BOTTOMLEFT", 14, 8); t.note:SetWidth(w - 24)
    t:SetScript("OnEnter", function(s)
        s:SetBackdropBorderColor(M.RGB("gold"))
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(label, 1, 0.82, 0.25); GameTooltip:AddLine(tip, 1, 1, 1, true)
        if s.extra then for _, l in ipairs(s.extra) do GameTooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8) end end
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function(s) s:SetBackdropBorderColor(M.RGB("border")); GameTooltip:Hide() end)
    return t
end

local function Line(parent, size, color, x, y, w)
    local fs = M.Text(parent, size, color)
    fs:SetPoint("TOPLEFT", x, y)
    if w then fs:SetWidth(w) end
    return fs
end

local KIND = { craft = "Crafting", route = "Routes", tracker = "Tracker", quest = "Quests" }

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function Build(p)
    H.root = p
    -- greeting and gold
    H.hello = M.Text(p, 22, "text"); H.hello:SetPoint("TOPLEFT", 28, -24)
    H.sub = M.Text(p, 12, "mute"); H.sub:SetPoint("TOPLEFT", H.hello, "BOTTOMLEFT", 0, -6)
    local goldLabel = M.Text(p, 10, "mute", "RIGHT"); goldLabel:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -22)
    goldLabel:SetText("GOLD ON HAND")
    H.gold = M.Text(p, 18, "text", "RIGHT"); H.gold:SetPoint("TOPRIGHT", goldLabel, "BOTTOMRIGHT", 0, -4)
    H.goldNote = M.Text(p, 10, "dim", "RIGHT"); H.goldNote:SetPoint("TOPRIGHT", H.gold, "BOTTOMRIGHT", 0, -4)
    local goldHit = CreateFrame("Frame", nil, p)
    goldHit:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -18); goldHit:SetSize(220, 56); goldHit:EnableMouse(true)
    goldHit:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Gold on your characters", 1, 0.82, 0.25)
        local realm = "-" .. (GetRealmName and GetRealmName() or "?")
        local rows = {}
        for k, v in pairs(FG.db.gold or {}) do if k:sub(-#realm) == realm and v.money then rows[#rows + 1] = { k:sub(1, -#realm - 1), v.money } end end
        table.sort(rows, function(a, b) return a[2] > b[2] end)
        for _, r in ipairs(rows) do GameTooltip:AddDoubleLine(r[1], Money(r[2]), 1, 1, 1) end
        GameTooltip:AddLine("A character is added the first time it logs in with Capitalism! on.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    goldHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- tiles
    local tw = (CW - 3 * 8) / 4
    H.kpi = {
        Kpi(p, 28, tw, "Profit today", "Everything booked today: crafting sales, routes, the tracker and quest gold.", "gold", "profit"),
        Kpi(p, 28 + (tw + 8), tw, "This week", "The last 7 days, against the 7 before.", "green", "profit"),
        Kpi(p, 28 + 2 * (tw + 8), tw, "Lifetime profit", "Everything the ledger has booked since you started.", "blue", "profit"),
        Kpi(p, 28 + 3 * (tw + 8), tw, "Stock value", "What your crafted pieces would fetch: unsold at today's prices, and listed at their price after the cut.",
            { 0.75, 0.45, 1 }, "profit"),
    }

    -- the chart
    local chart = Card(p, 28, -160, LEFT_W, 168, "PROFIT, LAST 14 DAYS", "profit")
    H.chart = chart
    chart.max = M.Text(chart, 9, "dim"); chart.max:SetPoint("TOPLEFT", 12, -26)
    chart.bars = {}
    local area = CreateFrame("Frame", nil, chart)
    area:SetPoint("TOPLEFT", 12, -40); area:SetPoint("BOTTOMRIGHT", -12, 22)
    chart.area = area
    local grid = {}
    for i = 0, 2 do
        local g = area:CreateTexture(nil, "BACKGROUND")
        g:SetColorTexture(M.RGB("border")); g:SetAlpha(0.45); g:SetHeight(1)
        g:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", 0, i * 50); g:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, i * 50)
        grid[#grid + 1] = g
    end
    local bw = (LEFT_W - 24) / 14
    for i = 1, 14 do
        local b = CreateFrame("Frame", nil, area)
        b:SetSize(bw - 6, 100)
        b:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", (i - 1) * bw + 3, 0)
        b.fill = b:CreateTexture(nil, "ARTWORK")
        b.fill:SetPoint("BOTTOMLEFT"); b.fill:SetPoint("BOTTOMRIGHT"); b.fill:SetHeight(0.001)
        b.cap = b:CreateTexture(nil, "OVERLAY")                       -- a bright line on top of the bar
        b.cap:SetPoint("BOTTOMLEFT", b.fill, "TOPLEFT"); b.cap:SetPoint("BOTTOMRIGHT", b.fill, "TOPRIGHT"); b.cap:SetHeight(2)
        b.lab = M.Text(chart, 9, "dim", "CENTER"); b.lab:SetPoint("TOP", b, "BOTTOM", 0, -4)
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(s)
            s.fill:SetAlpha(1)
            local d = s.day
            if not d then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(d.key, 1, 1, 1)
            GameTooltip:AddLine("Total: " .. Signed(d.copper), 1, 1, 1)
            for _, k in ipairs({ "craft", "route", "tracker", "quest" }) do
                if (d.d[k] or 0) ~= 0 then GameTooltip:AddLine(KIND[k] .. ": " .. Signed(d.d[k]), 0.8, 0.8, 0.8) end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(s) s.fill:SetAlpha(s.alpha or 0.85); GameTooltip:Hide() end)
        chart.bars[i] = b
    end
    chart.empty = M.Text(chart, 11, "dim", "CENTER"); chart.empty:SetPoint("CENTER", 0, 4); chart.empty:SetWidth(380); chart.empty:SetWordWrap(true)
    chart.empty:SetText("Nothing booked in the last two weeks. Run the tracker, a route, or sell a craft, and your days show up here.")

    -- market data
    local mk = Card(p, 28 + LEFT_W + 8, -160, RIGHT_W, 168, "AUCTION HOUSE PRICES", "economy")
    H.market = mk
    mk.state = Line(mk, 15, "text", 12, -30)
    mk.bar = M.Bar(mk, RIGHT_W - 24, 8, "green"); mk.bar:SetPoint("TOPLEFT", 12, -56)
    mk.age = Line(mk, 11, "mute", 12, -72, RIGHT_W - 24)
    mk.items = Line(mk, 11, "mute", 12, -92, RIGHT_W - 24)
    mk.atr = Line(mk, 11, "mute", 12, -110, RIGHT_W - 24)
    mk.hint = Line(mk, 10, "dim", 12, -132, RIGHT_W - 24); mk.hint:SetWordWrap(true); mk.hint:SetHeight(28); mk.hint:SetJustifyV("TOP")

    -- professions
    local pr = Card(p, 28, -336, LEFT_W, 232, "YOUR PROFESSIONS", "professions")
    H.prof = pr
    pr.rows = {}
    for i = 1, 5 do
        local r = CreateFrame("Frame", nil, pr)
        r:SetSize(LEFT_W - 24, 36)
        r:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 39)
        r.icon = M.IconBox(r, 30, nil, "border"); r.icon:SetPoint("LEFT", 0, 0)
        r.name = M.Text(r, 12, "text"); r.name:SetPoint("TOPLEFT", 40, -3)
        r.rank = M.Text(r, 11, "mute", "RIGHT"); r.rank:SetPoint("TOPRIGHT", 0, -3)
        r.bar = M.Bar(r, LEFT_W - 24 - 40, 9, "gold"); r.bar:SetPoint("BOTTOMLEFT", 40, 4)
        pr.rows[i] = r
    end
    pr.empty = M.Text(pr, 12, "dim", "CENTER"); pr.empty:SetPoint("CENTER", 0, 0); pr.empty:SetWidth(380); pr.empty:SetWordWrap(true)
    pr.empty:SetText("No professions yet. The Professions page plans the cheapest way to level any of them.")

    -- live
    local live = Card(p, 28 + LEFT_W + 8, -336, RIGHT_W, 112, "LIVE NOW", "profit")
    H.live = live
    live.dot = live:CreateTexture(nil, "OVERLAY")
    live.dot:SetSize(8, 8); live.dot:SetPoint("LEFT", live.title, "RIGHT", 6, 0)
    live.dot:SetTexture("Interface\\AddOns\\Capitalism\\Modern\\circle.tga")
    live.pulse = M.Pulse(live.dot)
    live.what = Line(live, 13, "text", 12, -30, RIGHT_W - 24)
    live.made = Line(live, 17, "gold", 12, -50, RIGHT_W - 24)
    live.rate = Line(live, 11, "mute", 12, -74, RIGHT_W - 24)
    live.btn = M.Button(live, "Start tracker", 112, 22, true)
    live.btn:SetPoint("BOTTOMRIGHT", -10, 10)
    live.btn:SetScript("OnClick", function()
        local T = FG.Tracker
        if T and not T.Active() and T.Start then T.Start() end
        H.RefreshLive()
    end)

    -- crates & writs
    local fv = Card(p, 28 + LEFT_W + 8, -456, RIGHT_W, 112, "CRATES & WRITS", "favor")
    H.favor = fv
    fv.have = Line(fv, 13, "text", 12, -30, RIGHT_W - 24)
    fv.cost = Line(fv, 11, "mute", 12, -52, RIGHT_W - 24)
    fv.best = Line(fv, 11, "mute", 12, -70, RIGHT_W - 24)
    fv.writ = Line(fv, 11, "mute", 12, -88, RIGHT_W - 24)

    -- live numbers once a second while the page is open
    local acc = 0
    p:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 1 then return end
        acc = 0
        H.RefreshLive()
    end)
    return H
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
function H.RefreshGold(anim)
    local money, today, all, chars = H.Gold()
    if not money then H.gold:SetText("") return end
    if anim then M.CountMoney(H.gold, money, math.floor(money * 0.6)) else M.CountMoney(H.gold, money) end
    local parts = {}
    if today ~= 0 then parts[#parts + 1] = Signed(today) .. " today" end
    if chars > 1 then parts[#parts + 1] = ("%d characters: %s"):format(chars, FG.FormatMoney(all, true)) end
    H.goldNote:SetText(table.concat(parts, "   "))
end

local function Ago(secs)
    if secs < 90 then return "just now" end
    if secs < 3600 then return math.floor(secs / 60) .. " min ago" end
    if secs < 172800 then return math.floor(secs / 3600) .. " h ago" end
    return math.floor(secs / 86400) .. " days ago"
end

local function RefreshMarket(anim)
    local mk = H.market
    local db = FG.db
    local n = 0
    for _ in pairs(db.prices or {}) do n = n + 1 end
    local atr = FG.AuctionatorAvailable and FG:AuctionatorAvailable()
    local atrAge = atr and FG.AuctionatorAgeDays and FG:AuctionatorAgeDays()
    local age = db.scanTime and (time() - db.scanTime) or nil
    -- freshness: full at a scan this hour, empty after 3 days
    local fresh = age and math.max(0, 1 - age / (3 * 86400)) or 0
    if atrAge and (not age or atrAge * 86400 < age) then fresh = math.max(fresh, 1 - atrAge / 3) end
    local col = fresh > 0.85 and "green" or (fresh > 0.5 and "gold" or "red")
    mk.bar:SetColor(col)
    if anim then mk.bar:SetProgress(0, true) end
    mk.bar:SetProgress(fresh)
    if not age and not atr then
        mk.state:SetText("|cffed5c54No prices yet|r")
        mk.age:SetText("No Full Scan has been made.")
        mk.hint:SetText("Open the Auction House and press Scan Now: every profit on every page comes from it.")
    else
        mk.state:SetText(fresh > 0.85 and "|cff4dd08aFresh|r" or (fresh > 0.5 and "|cffffd24dA little old|r" or "|cffed5c54Stale|r"))
        mk.age:SetText(age and ("Last Full Scan: " .. Ago(age)) or "No Full Scan of your own yet.")
        mk.hint:SetText(fresh > 0.85 and "Prices are current." or "Scan again at the Auction House for current prices (a Full Scan is allowed every 15 minutes).")
    end
    mk.items:SetText(("%s items priced from your scans"):format(n > 0 and n or "No"))
    mk.atr:SetText(atr and ("Auctionator: on" .. (atrAge and (", data " .. (atrAge < 1 and "from today" or (math.floor(atrAge) .. " days old"))) or "")) or "Auctionator: not installed")
end

local function RefreshChart(anim)
    local chart = H.chart
    local days = FG.LedgerDays and FG:LedgerDays(14) or {}
    local top = 0
    for _, d in ipairs(days) do top = math.max(top, math.abs(d.copper)) end
    chart.empty:SetShown(top == 0)
    chart.max:SetText(top > 0 and ("best day " .. FG.FormatMoney(top, true)) or "")
    local maxH = chart.area:GetHeight()
    if not maxH or maxH < 10 then maxH = 106 end
    local targets = {}
    for i, b in ipairs(chart.bars) do
        local d = days[i]
        b.day = d
        local v = d and d.copper or 0
        local today = i == #chart.bars
        local col = v < 0 and "red" or (today and "gold" or "green")
        b.fill:SetColorTexture(M.RGB(col)); b.cap:SetColorTexture(M.RGB(col))
        b.alpha = today and 1 or 0.7
        b.fill:SetAlpha(b.alpha); b.cap:SetAlpha(1)
        b.cap:SetShown(v ~= 0)
        b:SetHeight(maxH)
        b.lab:SetText(d and d.label or "")
        b.lab:SetTextColor(M.RGB(today and "gold" or "dim"))
        targets[i] = top > 0 and math.max(v ~= 0 and 2 or 0, math.abs(v) / top * maxH) or 0
    end
    if not anim then
        for i, b in ipairs(chart.bars) do b.fill:SetHeight(math.max(0.001, targets[i])) end
        return
    end
    -- the bars grow one after another
    chart.animId = (chart.animId or 0) + 1
    local id, t = chart.animId, 0
    for _, b in ipairs(chart.bars) do b.fill:SetHeight(0.001) end
    M.Animate(function(dt)
        if chart.animId ~= id then return true end
        t = t + dt
        local done = true
        for i, b in ipairs(chart.bars) do
            local k = math.max(0, math.min(1, (t - (i - 1) * 0.035) / 0.45))
            if k < 1 then done = false end
            k = 1 - (1 - k) ^ 3
            b.fill:SetHeight(math.max(0.001, targets[i] * k))
        end
        return done
    end)
end

local function Professions()
    local out = {}
    if not (GetProfessions and GetProfessionInfo) then return out end
    local ok, a, b, c, d, e, f = pcall(GetProfessions)
    if not ok then return out end
    for _, idx in pairs({ a, b, c, d, e, f }) do
        if idx then
            local ok2, name, icon, rank, maxRank = pcall(GetProfessionInfo, idx)
            if ok2 and name then
                if FG.Plain then rank, maxRank = FG.Plain(rank, maxRank) end
                out[#out + 1] = { name = name, icon = icon, rank = rank or 0, max = maxRank or 75 }
            end
        end
    end
    table.sort(out, function(x, y) return x.rank > y.rank end)
    return out
end

local CAPS = { 75, 150, 225, 300 }
local function RefreshProfessions(anim)
    local pr = H.prof
    local list = Professions()
    pr.empty:SetShown(#list == 0)
    for i, r in ipairs(pr.rows) do
        local e = list[i]
        r:SetShown(e ~= nil)
        if e then
            r.icon:SetIcon(e.icon)
            r.name:SetText(e.name)
            local capped = e.rank >= e.max
            local nextCap
            for _, c in ipairs(CAPS) do if c > e.max then nextCap = c break end end
            r.rank:SetText(("%d / %d"):format(e.rank, e.max) .. (capped and nextCap and "  |cffffd24dtrain the next rank|r" or ""))
            r.bar:SetColor(capped and (nextCap and "gold" or "green") or "blue")
            r.icon:SetAccent(capped and "gold" or "border")
            if anim then r.bar:SetProgress(0, true) end
            r.bar:SetProgress(e.max > 0 and e.rank / e.max or 0)
        end
    end
end

local function Clock(s)
    s = math.floor(s or 0)
    local fl = math.floor
    if s >= 3600 then return ("%d:%02d:%02d"):format(fl(s / 3600), fl((s % 3600) / 60), s % 60) end
    return ("%d:%02d"):format(fl(s / 60), s % 60)
end

function H.RefreshLive()
    local live = H.live
    if not live then return end
    local route = FG.FarmRun and FG.FarmRun.Active() and FG.db.routeLive
    local T = FG.Tracker
    local st = T and T.Active() and T.State()
    local made, secs, label, paused, estimate
    if route then
        made, secs, label, estimate = route.gold or 0, route.active or 0, route.label or "Route", route.estimate
    elseif st then
        made = (st.itemsGold or 0) + (st.coin or 0) + (st.quest or 0)
        secs, label, paused = st.active or 0, "Manual profit tracker", st.paused
    end
    if made then
        live.dot:Show(); live.pulse:Show()
        live.dot:SetVertexColor(M.RGB(paused and "gold" or "green"))
        live.what:SetText(label .. (paused and "  |cffffd24d(paused)|r" or ""))
        live.made:SetText(FG.FormatMoney(made))
        local gph = secs > 30 and made / secs * 3600 or nil
        live.rate:SetText(Clock(secs) .. (gph and ("   |cffe8e6dc" .. FG.FormatMoney(math.floor(gph), true) .. "|r an hour") or "")
            .. (estimate and ("   |cff8890a0est. " .. FG.FormatMoney(math.floor(estimate), true) .. "|r") or ""))
        live.btn:Hide()
        live.rate:ClearAllPoints(); live.rate:SetPoint("TOPLEFT", 12, -74)
    else
        live.dot:Hide(); live.pulse:Hide()
        live.what:SetText("Nothing running")
        live.made:SetText("")
        live.rate:SetText("Start the tracker, or a route on the Gather page.")
        live.rate:ClearAllPoints(); live.rate:SetPoint("TOPLEFT", 12, -52)       -- up under the title, clear of the button
        live.btn:SetShown(T ~= nil)
    end
end

local function RefreshFavor()
    local fv = H.favor
    local F = FG.Favor
    if not F then return end
    local ok, s = pcall(F.Summary)
    if not ok or not s then fv.have:SetText("|cff8890a0Not available|r") return end
    if s.crates + s.writs > 0 then
        fv.have:SetText(("%d crate%s, %d writ%s in your bags"):format(s.crates, s.crates == 1 and "" or "s", s.writs, s.writs == 1 and "" or "s"))
        fv.cost:SetText("To complete: " .. FG.FormatMoney(s.toComplete, true) .. (s.unknown and " |cff8890a0(some unpriced)|r" or ""))
    else
        fv.have:SetText("None in your bags")
        fv.cost:SetText("")
    end
    fv.best:SetText(s.bestCrate and ("Cheapest favor: |cffffd24d%s|r (%s)"):format(FG.FormatMoney(math.floor(s.bestCrate.per), true), s.bestCrate.name)
        or "Cheapest favor: |cff8890a0scan for prices|r")
    fv.writ:SetText(s.bestWrit and ("Best writ: %s (%s)"):format(Signed(s.bestWrit.net), s.bestWrit.name)
        or "Best writ: |cff8890a0none priced for your professions|r")
end

local function RefreshKpi(anim)
    local days = FG.LedgerDays and FG:LedgerDays(14) or {}
    local today, week, prev = 0, 0, 0
    for i, d in ipairs(days) do
        if i == #days then today = d.copper end
        if i > #days - 7 then week = week + d.copper else prev = prev + d.copper end
    end
    local yday = days[#days - 1] and days[#days - 1].copper or 0
    local t = FG.LedgerTotals and FG:LedgerTotals() or { lifetime = 0, unsoldValue = 0, listedValue = 0 }
    local k = H.kpi
    local from = anim and 0 or nil
    M.CountMoney(k[1].value, today, from, true)
    k[1].note:SetText(("yesterday %s"):format(FG.FormatMoney(yday, true)))
    M.CountMoney(k[2].value, week, from, true)
    local diff = week - prev
    k[2].note:SetText(prev ~= 0 and ((diff >= 0 and "|cff4dd08a^ " or "|cffed5c54v ") .. FG.FormatMoney(math.abs(diff), true) .. "|r vs the week before")
        or "no week before to compare")
    M.CountMoney(k[3].value, t.lifetime or 0, from)
    k[3].note:SetText(("crafting %s"):format(FG.FormatMoney(t.craft or 0, true)))
    k[3].extra = {
        { "Crafting", Signed(t.craft) }, { "Routes", Signed(t.route) }, { "Tracker", Signed(t.tracker) }, { "Quests", Signed(t.quest) },
    }
    local stock = (t.unsoldValue or 0) + (t.listedValue or 0)
    M.CountMoney(k[4].value, stock, from)
    k[4].note:SetText(("%d unsold, %d listed"):format(t.unsold or 0, t.listed or 0))
end

local function Greeting()
    local h = tonumber(date("%H")) or 12
    local part = h < 5 and "Good night" or (h < 12 and "Good morning" or (h < 18 and "Good afternoon" or "Good evening"))
    local name = UnitName and UnitName("player") or "friend"
    local _, class = UnitClass and UnitClass("player")
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then name = ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name) end
    H.hello:SetText(part .. ", " .. name)
    local lvl = UnitLevel and UnitLevel("player")
    H.sub:SetText(("%s%s   %s"):format(GetRealmName and GetRealmName() or "", lvl and ("   Level " .. lvl) or "", date("%A %d %B")))
end

-- anim = the page just opened: everything plays in
function H.Refresh(anim)
    if not H.root then return end
    Greeting()
    local steps = { RefreshKpi, RefreshChart, RefreshMarket, RefreshProfessions, H.RefreshLive, RefreshFavor }
    for _, fn in ipairs(steps) do
        local ok, err = pcall(fn, anim)
        if not ok then geterrorhandler()(err) end
    end
    H.RefreshGold(anim)
    if anim then
        local cards = { H.kpi[1], H.kpi[2], H.kpi[3], H.kpi[4], H.chart, H.market, H.prof, H.live, H.favor }
        for i, c in ipairs(cards) do M.FadeIn(c, (i - 1) * 0.045, 0.3) end
    end
end

-- the ledger and the tracker change what the tiles show (the Profit page listens too)
local soon
local function Soon()
    if soon or not (H.root and H.root:IsVisible()) then return end
    soon = true
    C_Timer.After(0.5, function()
        soon = false
        if H.root and H.root:IsVisible() then pcall(RefreshKpi, false); pcall(RefreshChart, false); H.RefreshLive() end
    end)
end
local prevLedger, prevTracker = FG.LedgerChanged, FG.TrackerChanged
FG.LedgerChanged = function(...) if prevLedger then prevLedger(...) end Soon() end
FG.TrackerChanged = function(...) if prevTracker then prevTracker(...) end Soon() end

local bagEv = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED" }) do pcall(bagEv.RegisterEvent, bagEv, e) end
bagEv:SetScript("OnEvent", function(_, event)
    if not (H.root and H.root:IsVisible()) then return end
    if event == "SKILL_LINES_CHANGED" then pcall(RefreshProfessions) else pcall(RefreshFavor) end
end)

M.pages.home.build = function(p)
    Build(p)
    return { Refresh = function(_, why) H.Refresh(why ~= "names") end }
end
