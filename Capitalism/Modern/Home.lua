-- Capitalism!: Modern GUI - Home, the dashboard.
--   top    : a greeting, and the gold on this character (what it gained today, and all your characters on this realm together)
--   tiles  : profit today, this week, lifetime, and what your crafted stock is worth (unsold + listed)
--   middle : profit of the last 14 days as a bar chart, and today's picks (4 crafts worth making now, 2 recipes you are missing out on)
--   header : under the greeting, how fresh your Auction House prices are
--   bottom : your professions with their skill bars, what is running now (the tracker or a route, live) and your crates and writs
-- Everything animates in when the page opens: the tiles fade in one after another, the amounts count up, the bars of the chart grow and
-- the skill bars fill. Clicking a card opens the page it comes from.
-- Gold per character is noted here (db.gold): the money on login and whenever it changes, and what it was when the day began.
local ADDON, FG = ...
local L = FG.L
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
    M.Skin(c)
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
        c.go:SetText(L["open  >"])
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
    H.hello = M.Text(p, 22, M.classic and "gold" or "text"); H.hello:SetPoint("TOPLEFT", 28, -24)
    H.sub = M.Text(p, 12, "mute"); H.sub:SetPoint("TOPLEFT", H.hello, "BOTTOMLEFT", 0, -6)
    -- how fresh the prices are, after the date (hover: the details)
    H.prices = M.Text(p, 12, "mute"); H.prices:SetPoint("LEFT", H.sub, "RIGHT", 14, 0)
    local ph = CreateFrame("Frame", nil, p)
    ph:SetAllPoints(H.prices); ph:EnableMouse(true)
    ph:SetScript("OnEnter", function(s) if H.PricesTip then H.PricesTip(s) end end)
    ph:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Settings: a gear and its name in the open space left of the gold, at the height of the greeting (lit under the mouse)
    local cog = CreateFrame("Button", nil, p)
    cog:SetSize(104, 28)
    cog:SetPoint("TOPRIGHT", p, "TOPRIGHT", -290, -22)
    cog.tex = cog:CreateTexture(nil, "ARTWORK")
    cog.tex:SetSize(24, 24)
    cog.tex:SetPoint("LEFT", 0, 0)
    local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("GM-icon-settings") and "GM-icon-settings"
    if atlas then cog.tex:SetAtlas(atlas)
    else cog.tex:SetTexture("Interface\\Icons\\Trade_Engineering"); cog.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    cog.label = M.Text(cog, 13, "mute")
    cog.label:SetPoint("LEFT", cog.tex, "RIGHT", 7, 0)
    cog.label:SetText(L["Settings"])
    local function Lit(on)
        local k = on and 1 or 0.85
        cog.tex:SetVertexColor(k, k, k)
        cog.label:SetTextColor(M.RGB(on and "gold" or "mute"))
    end
    Lit(false)
    cog:SetScript("OnEnter", function() Lit(true) end)
    cog:SetScript("OnLeave", function() Lit(false) end)
    cog:SetScript("OnMouseDown", function() cog.tex:SetPoint("LEFT", 1, -1) end)
    cog:SetScript("OnMouseUp", function() cog.tex:SetPoint("LEFT", 0, 0) end)
    cog:SetScript("OnClick", function() M.Show("settings") end)
    H.cog = cog
    if M.classic then cog:Hide() end                               -- (Classic: the gear on the name plate at the top of the window)
    local goldLabel = M.Text(p, 10, "mute", "RIGHT"); goldLabel:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -22)
    goldLabel:SetText(L["GOLD ON HAND"])
    H.gold = M.Text(p, 18, "text", "RIGHT"); H.gold:SetPoint("TOPRIGHT", goldLabel, "BOTTOMRIGHT", 0, -4)
    H.goldNote = M.Text(p, 10, "dim", "RIGHT"); H.goldNote:SetPoint("TOPRIGHT", H.gold, "BOTTOMRIGHT", 0, -4)
    local goldHit = CreateFrame("Frame", nil, p)
    goldHit:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -18); goldHit:SetSize(220, 56); goldHit:EnableMouse(true)
    goldHit:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Gold on your characters"], 1, 0.82, 0.25)
        local realm = "-" .. (GetRealmName and GetRealmName() or "?")
        local rows = {}
        for k, v in pairs(FG.db.gold or {}) do if k:sub(-#realm) == realm and v.money then rows[#rows + 1] = { k:sub(1, -#realm - 1), v.money } end end
        table.sort(rows, function(a, b) return a[2] > b[2] end)
        for _, r in ipairs(rows) do GameTooltip:AddDoubleLine(r[1], Money(r[2]), 1, 1, 1) end
        GameTooltip:AddLine(L["A character is added the first time it logs in with Capitalism! on."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    goldHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- tiles
    local tw = (CW - 3 * 8) / 4
    H.kpi = {
        Kpi(p, 28, tw, L["Profit today"], L["Everything booked today: crafting sales, routes, the tracker and quest gold."], "gold", "profit"),
        Kpi(p, 28 + (tw + 8), tw, L["This week"], L["The last 7 days, against the 7 before."], "green", "profit"),
        Kpi(p, 28 + 2 * (tw + 8), tw, L["Lifetime profit"], L["Everything the ledger has booked since you started."], "blue", "profit"),
        Kpi(p, 28 + 3 * (tw + 8), tw, L["Stock value"], L["What your crafted pieces would fetch: unsold at today's prices, and listed at their price after the cut."],
            { 0.75, 0.45, 1 }, "profit"),
    }

    -- the chart
    local chart = Card(p, 28, -160, LEFT_W, 168, L["PROFIT, LAST 14 DAYS"], "profit")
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
            GameTooltip:AddLine(L["Total: "] .. Signed(d.copper), 1, 1, 1)
            for _, k in ipairs({ "craft", "route", "tracker", "quest" }) do
                if (d.d[k] or 0) ~= 0 then GameTooltip:AddLine(KIND[k] .. ": " .. Signed(d.d[k]), 0.8, 0.8, 0.8) end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(s) s.fill:SetAlpha(s.alpha or 0.85); GameTooltip:Hide() end)
        chart.bars[i] = b
    end
    chart.empty = M.Text(chart, 11, "dim", "CENTER"); chart.empty:SetPoint("CENTER", 0, 4); chart.empty:SetWidth(380); chart.empty:SetWordWrap(true)
    chart.empty:SetText(L["Nothing booked in the last two weeks. Run the tracker, a route, or sell a craft, and your days show up here."])

    -- today's picks: the best crafts to make now and the recipes you are missing out on (the news of the day, kept short)
    local pk = Card(p, 28 + LEFT_W + 8, -160, RIGHT_W, 168, L["TODAY'S PICKS"], "economy")
    H.picks = pk
    pk.rows = {}
    for i = 1, 6 do
        local r = CreateFrame("Button", nil, pk)
        r:SetSize(RIGHT_W - 20, 21)
        -- four crafts, then the label of the recipes to learn in its own gap, then the two recipes
        r:SetPoint("TOPLEFT", 10, -24 - (i - 1) * 20 - (i > 4 and 15 or 0))
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16); r.icon:SetPoint("LEFT", 2, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.val = M.Text(r, 10, "green", "RIGHT"); r.val:SetPoint("RIGHT", -2, 0)
        r.name = M.Text(r, 11, "text"); r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0); r.name:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.06)
        r:SetScript("OnEnter", function(s) if s.e then H.PickTip(s, s.e) end end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s) if s.e and FG.ShowRowMenu then FG:ShowRowMenu(s, s.e) end end)
        pk.rows[i] = r
    end
    pk.missed = M.Text(pk, 9, "dim"); pk.missed:SetPoint("TOPLEFT", 12, -24 - 4 * 20 - 3)
    pk.missed:SetText(L["LEARN RECIPES"])
    pk.empty = M.Text(pk, 11, "dim", "CENTER"); pk.empty:SetPoint("CENTER", 0, -6); pk.empty:SetWidth(RIGHT_W - 30); pk.empty:SetWordWrap(true)

    -- professions
    local pr = Card(p, 28, -336, LEFT_W, 232, L["YOUR PROFESSIONS"], "professions")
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
    pr.cd = M.Text(pr, 11, "mute"); pr.cd:SetPoint("BOTTOMLEFT", 12, 10); pr.cd:SetWidth(LEFT_W - 24); pr.cd:SetWordWrap(false)
    pr.empty = M.Text(pr, 12, "dim", "CENTER"); pr.empty:SetPoint("CENTER", 0, 0); pr.empty:SetWidth(380); pr.empty:SetWordWrap(true)
    pr.empty:SetText(L["No professions yet. The Professions page plans the cheapest way to level any of them."])

    -- live
    local live = Card(p, 28 + LEFT_W + 8, -336, RIGHT_W, 112, L["LIVE NOW"], "profit")
    H.live = live
    live.dot = live:CreateTexture(nil, "OVERLAY")
    live.dot:SetSize(8, 8); live.dot:SetPoint("LEFT", live.title, "RIGHT", 6, 0)
    live.dot:SetTexture("Interface\\AddOns\\Capitalism\\Modern\\circle.tga")
    live.pulse = M.Pulse(live.dot)
    live.what = Line(live, 13, "text", 12, -30, RIGHT_W - 24)
    live.made = Line(live, 17, "gold", 12, -50, RIGHT_W - 24)
    live.rate = Line(live, 11, "mute", 12, -74, RIGHT_W - 24)
    live.btn = M.Button(live, L["Start tracker"], 112, 22, true)
    live.btn:SetPoint("BOTTOMRIGHT", -10, 10)
    live.btn:SetScript("OnClick", function()
        local T = FG.Tracker
        if T and not T.Active() and T.Start then T.Start() end
        H.RefreshLive()
    end)

    -- crates & writs
    local fv = Card(p, 28 + LEFT_W + 8, -456, RIGHT_W, 112, L["CRATES & WRITS"], "favor")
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
    if secs < 3600 then return L["%d min ago"]:format(math.floor(secs / 60)) end
    if secs < 172800 then return L["%d h ago"]:format(math.floor(secs / 3600)) end
    return L["%d days ago"]:format(math.floor(secs / 86400))
end

-- the prices line in the header: fresh (scanned this day), a little old, stale (3 days), or none yet
local function RefreshMarket()
    local age = FG.db.scanTime and (time() - FG.db.scanTime) or nil
    if not age then
        H.prices:SetText(FG.UsingAuctionator and FG:UsingAuctionator() and L["|cffffd24dPrices: Auctionator until your first Full Scan|r"]
            or L["|cffed5c54Scan for data...|r"])
        return
    end
    local col = age < 86400 and "|cff4dd08a" or (age < 3 * 86400 and "|cffffd24d" or "|cffed5c54")
    H.prices:SetText((L["%sPrices: scanned %s|r"]):format(col, Ago(age)))
end

function H.PricesTip(owner)
    local n = 0
    for _ in pairs(FG.db.prices or {}) do n = n + 1 end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Auction House prices"], 1, 0.82, 0.25)
    if FG.db.scanTime then
        GameTooltip:AddLine(L["Last Full Scan: "] .. Ago(time() - FG.db.scanTime), 1, 1, 1)
        GameTooltip:AddLine(n .. L[" items priced from your scan."], 0.8, 0.8, 0.8)
        GameTooltip:AddLine(L["Every price comes from your own scan. Scan again at the Auction House (once every 15 minutes) to keep them current."], 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine(L["No Full Scan yet: open the Auction House and click Full Scan."], 1, 1, 1, true)
        if FG.UsingAuctionator and FG:UsingAuctionator() then
            GameTooltip:AddLine(L["Until then, Auctionator's prices fill in."], 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Today's picks
---------------------------------------------------------------------------
-- A pick is a good flip, not just the biggest number: profit per craft, how much of it there is (margin), and whether it sells.
local function PickScore(e)
    local margin = math.max(0.25, math.min(3, (e.margin or 0) / 100))
    local sells = e.perDay and math.min(1.5, 0.6 + e.perDay / 10) or 0.6
    return (e.unitProfit or 0) * math.sqrt(margin) * sells * (e.proven and 1 or 0.75)
end

local function Top(list, n)
    local out, seen = {}, {}
    local sorted = {}
    for _, e in ipairs(list or {}) do sorted[#sorted + 1] = e end
    for _, e in ipairs(sorted) do e.pick = PickScore(e) end
    table.sort(sorted, function(a, b) return a.pick > b.pick end)
    for _, e in ipairs(sorted) do
        if #out >= n then break end
        if not seen[e.itemId] then seen[e.itemId] = true; out[#out + 1] = e end
    end
    return out
end

local function Short(name, n)
    name = name or "?"
    if #name <= n then return name end
    return name:sub(1, n - 1) .. "."
end

local function RefreshPicks()
    local pk = H.picks
    local best = FG:HasLiveData() and FG.BestCrafts and FG:BestCrafts() or nil
    local crafts = best and Top(best.craft, 4) or {}
    local learn = best and Top(best.learn, 2) or {}
    local rows = {}
    for i = 1, 4 do rows[i] = crafts[i] or false end
    for i = 1, 2 do rows[4 + i] = learn[i] or false end
    for i, r in ipairs(pk.rows) do
        local e = rows[i]
        r.e = e or nil
        if e then
            r.icon:SetTexture(FG:ItemIcon(e.itemId))
            r.name:SetText(Short(e.name, 24))
            r.name:SetTextColor(M.RGB(i > 4 and "mute" or "text"))
            r.val:SetText((L["+%s  |cff%s%d%%|r"]):format(FG.FormatMoney(math.floor(e.unitProfit), true), i > 4 and "8890a0" or "c8c8c8", math.floor(e.margin + 0.5)))
            r:Show()
        else
            r:Hide()
        end
    end
    pk.missed:SetShown(learn[1] ~= nil)
    if not FG:HasLiveData() then
        pk.empty:SetText(L["Scan for data...  Open the Auction House and click Full Scan."])
    elseif #crafts == 0 and #learn == 0 then
        pk.empty:SetText(L["Nothing yet: open your profession window once so Capitalism! knows your recipes."])
    else
        pk.empty:SetText("")
    end
    pk.empty:SetShown(#crafts == 0 and #learn == 0)
end

-- the tooltip of a pick: short and to the point
function H.PickTip(owner, e)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name, 1, 1, 1)
    GameTooltip:AddLine(e.known and L["Craft today"] or L["A recipe worth learning"], 1, 0.82, 0.25)
    GameTooltip:AddDoubleLine(L["Profit / craft:"], FG.FormatMoney(math.floor(e.unitProfit)), 0.8, 0.8, 0.8)
    GameTooltip:AddDoubleLine(L["Margin:"], math.floor(e.margin + 0.5) .. "%", 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Sells / day (up to):"], e.perDay and FG.FormatPerDay(e.perDay) or L["not known yet"], 0.8, 0.8, 0.8, 1, 1, 1)
    if e.known then
        GameTooltip:AddDoubleLine(L["Make:"], e.crafts .. "  (" .. FG.FormatMoney(math.floor(e.totalProfit), true) .. ")", 0.8, 0.8, 0.8, 1, 1, 1)
        if e.cooldown then GameTooltip:AddLine(L["Cooldown craft: one per cooldown."], 1, 0.6, 0.2) end
    else
        if e.first and FG.SourceBrief then GameTooltip:AddLine(L["From: "] .. FG.SourceBrief(e.first), 1, 1, 1, true)
        elseif e.trainer then GameTooltip:AddLine(L["From: your profession trainer"], 1, 1, 1, true) end
        if e.learnCost then GameTooltip:AddDoubleLine(L["To learn:"], FG.FormatMoney(e.learnCost), 0.8, 0.8, 0.8) end
        if e.payback then GameTooltip:AddLine(L["Pays for itself after "] .. e.payback .. L[" crafts."], 0.6, 0.9, 0.6) end
        if e.soon then GameTooltip:AddLine(L["Needs skill "] .. e.r[3] .. L[": a little above yours."], 1, 0.6, 0.2) end
    end
    GameTooltip:AddLine(L["Click: add to the Craft Queue, or where to learn it."], 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function RefreshChart(anim)
    local chart = H.chart
    local days = FG.LedgerDays and FG:LedgerDays(14) or {}
    local top = 0
    for _, d in ipairs(days) do top = math.max(top, math.abs(d.copper)) end
    chart.empty:SetShown(top == 0)
    chart.max:SetText(top > 0 and (L["best day "] .. FG.FormatMoney(top, true)) or "")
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
    local cd = FG.Cooldowns and FG.Cooldowns.Summary(3)
    pr.cd:SetText(cd and (L["Cooldowns:  "] .. cd) or "")
    if #list >= 5 then pr.cd:SetText("") end                       -- (five professions fill the card)
    pr.empty:SetShown(#list == 0)
    for i, r in ipairs(pr.rows) do
        local e = list[i]
        r:SetShown(e ~= nil)
        if e then
            r.icon:SetIcon(e.icon)
            r.name:SetText(L[e.name])
            local capped = e.rank >= e.max
            local nextCap
            for _, c in ipairs(CAPS) do if c > e.max then nextCap = c break end end
            r.rank:SetText(("%d / %d"):format(e.rank, e.max) .. (capped and nextCap and L["  |cffffd24dtrain the next rank|r"] or ""))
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
        live.what:SetText(label .. (paused and L["  |cffffd24d(paused)|r"] or ""))
        live.made:SetText(FG.FormatMoney(made))
        local gph = secs > 30 and made / secs * 3600 or nil
        live.rate:SetText(Clock(secs) .. (gph and (L["   |cffe8e6dc"] .. FG.FormatMoney(math.floor(gph), true) .. L["|r an hour"]) or "")
            .. (estimate and (L["   |cff8890a0est. "] .. FG.FormatMoney(math.floor(estimate), true) .. "|r") or ""))
        live.btn:Hide()
        live.rate:ClearAllPoints(); live.rate:SetPoint("TOPLEFT", 12, -74)
    else
        live.dot:Hide(); live.pulse:Hide()
        live.what:SetText(L["Nothing running"])
        live.made:SetText("")
        live.rate:SetText(L["Start the tracker, or a route on the Gather page."])
        live.rate:ClearAllPoints(); live.rate:SetPoint("TOPLEFT", 12, -52)       -- up under the title, clear of the button
        live.btn:SetShown(T ~= nil)
    end
end

local function RefreshFavor()
    local fv = H.favor
    local F = FG.Favor
    if not F then return end
    local ok, s = pcall(F.Summary)
    if not ok or not s then fv.have:SetText(L["|cff8890a0Not available|r"]) return end
    if s.crates + s.writs > 0 then
        fv.have:SetText((L["%d crate%s, %d writ%s in your bags"]):format(s.crates, s.crates == 1 and "" or "s", s.writs, s.writs == 1 and "" or "s"))
        fv.cost:SetText(L["To complete: "] .. FG.FormatMoney(s.toComplete, true) .. (s.unknown and L[" |cff8890a0(some unpriced)|r"] or ""))
    else
        fv.have:SetText(L["None in your bags"])
        fv.cost:SetText("")
    end
    fv.best:SetText(s.bestCrate and (L["Cheapest favor: |cffffd24d%s|r (%s)"]):format(FG.FormatMoney(math.floor(s.bestCrate.per), true), s.bestCrate.name)
        or L["Cheapest favor: |cff8890a0scan for prices|r"])
    fv.writ:SetText(s.bestWrit and (L["Best writ: %s (%s)"]):format(Signed(s.bestWrit.net), s.bestWrit.name)
        or L["Best writ: |cff8890a0none priced for your professions|r"])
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
    k[1].note:SetText((L["yesterday %s"]):format(FG.FormatMoney(yday, true)))
    M.CountMoney(k[2].value, week, from, true)
    local diff = week - prev
    k[2].note:SetText(prev ~= 0 and ((diff >= 0 and L["|cff4dd08a^ "] or L["|cffed5c54v "]) .. FG.FormatMoney(math.abs(diff), true) .. L["|r vs the week before"])
        or L["no week before to compare"])
    M.CountMoney(k[3].value, t.lifetime or 0, from)
    k[3].note:SetText((L["crafting %s"]):format(FG.FormatMoney(t.craft or 0, true)))
    k[3].extra = {
        { "Crafting", Signed(t.craft) }, { "Routes", Signed(t.route) }, { "Tracker", Signed(t.tracker) }, { "Quests", Signed(t.quest) },
    }
    local stock = (t.unsoldValue or 0) + (t.listedValue or 0)
    M.CountMoney(k[4].value, stock, from)
    k[4].note:SetText((L["%d unsold, %d listed"]):format(t.unsold or 0, t.listed or 0))
end

local function Greeting()
    local h = tonumber(date("%H")) or 12
    local part = (h >= 5 and h < 12) and "Good morning" or ((h >= 12 and h < 18) and "Good afternoon" or "Good evening")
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
    local steps = { RefreshKpi, RefreshChart, RefreshMarket, RefreshPicks, RefreshProfessions, H.RefreshLive, RefreshFavor }
    for _, fn in ipairs(steps) do
        local ok, err = pcall(fn, anim)
        if not ok then geterrorhandler()(err) end
    end
    H.RefreshGold(anim)
    if anim then
        local cards = { H.kpi[1], H.kpi[2], H.kpi[3], H.kpi[4], H.chart, H.picks, H.prof, H.live, H.favor }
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
