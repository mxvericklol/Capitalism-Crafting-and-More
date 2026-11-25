-- Capitalism!: Modern GUI - Profit.
-- Overview (lifetime profit, the stock in each state, the last two weeks), Crafts (every crafted item: unsold, auctioned, sold, profit),
-- Best Earners (what made the most gold: crafts, routes, items gathered, quests) and Tracker (the manual realtime profit tracker).
-- The numbers come from the ledger (Ledger.lua) and the tracker (Tracker.lua).
local ADDON, FG = ...
local M = FG.M

local CW = 766
local ROWS, ROW_H = 13, 24

local function Money(c)
    if c == nil then return "|cff8890a0?|r" end
    return FG.FormatMoney(c)
end

local function Signed(c)
    if c == nil or c == 0 then return Money(c or 0) end
    return (c >= 0 and "|cff4dd08a+" or "|cffed5c54-") .. FG.FormatMoney(math.abs(c), true) .. "|r"
end

local KIND = {
    craft = { "Crafting", "gold" }, route = { "Route", "green" }, tracker = { "Tracker", "blue" }, quest = { "Quest", "gold" },
    item = { "Item gathered", "mute" }, sold = { "Item sold", "blue" },
}

local function ItemTip(owner, id)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = false
    if id and id > 0 and GameTooltip.SetItemByID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, id) end
    if not ok and id and id > 0 then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) end
    return ok
end

local P = { sub = "overview", stockFilter = "all", earnFilter = "all" }

local function Tile(parent, x, y, w, h, label, tip)
    local b = M.Panel(parent, "panel", "border")
    b:SetSize(w, h)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b.label = M.Text(b, 10, "mute")
    b.label:SetPoint("TOPLEFT", 10, -8)
    b.label:SetText(label:upper())
    b.value = M.Text(b, 15, "text")
    b.value:SetPoint("BOTTOMLEFT", 10, 7)
    if tip then
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(s) GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(tip, 1, 1, 1, true); GameTooltip:Show() end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return b
end

function M.ProfitRefresh()
    if P.root and P.root:IsVisible() then P.Refresh() end
end
FG.LedgerChanged = function() M.ProfitRefresh() end
FG.TrackerChanged = function() M.ProfitRefresh() end
FG.TrackerTick = function() if P.sub == "tracker" and P.root and P.root:IsVisible() then P.RefreshTracker() end end

local function Build(p)
    M.Heading(p, "Profit", "What your crafts, routes and quests have made, and what is still waiting to sell.")
    P.root = p

    local subs = M.Segments(p, { { "overview", "Overview" }, { "crafts", "Crafts" }, { "earners", "Best Earners" }, { "tracker", "Tracker" } },
        function() return P.sub end,
        function(k) P.sub = k; P.Refresh() end, 480)
    subs:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -88)

    P.views = {}
    for _, k in ipairs({ "overview", "crafts", "earners", "tracker" }) do
        local v = CreateFrame("Frame", nil, p)
        v:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -124)
        v:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
        v:Hide()
        P.views[k] = v
    end

    ------------------------------------------------------------ Overview
    local v = P.views.overview
    local labels = {
        { "Lifetime profit", "Crafting + routes + tracker + quests. Items you sold that you did not craft are not added again: they were counted when you gathered them." },
        { "Crafting", "Profit of crafted items that were sold: what they fetched after the Auction House cut, minus the cost of their materials." },
        { "Routes", "The value of what your gathering routes brought in (items at their sale value, coin)." },
        { "Tracker", "What the manual profit tracker counted: items into your bags, coin looted." },
        { "Quests", "Gold quests gave you while the manual tracker was running." },
    }
    P.tiles = {}
    local tw = (CW - 4 * 8) / 5
    for i, l in ipairs(labels) do P.tiles[i] = Tile(v, 28 + (i - 1) * (tw + 8), 0, tw, 46, l[1], l[2]) end
    P.tiles[1].value:SetTextColor(M.RGB("gold"))
    local stock = {
        { "Unsold", "Crafted pieces that are not listed or sold yet, and what they would fetch." },
        { "Auctioned", "Pieces listed at the Auction House and still waiting, and what they will fetch after the cut." },
        { "Sold", "Pieces sold at the Auction House or to a vendor." },
    }
    P.stock = {}
    local sw = (CW - 2 * 8) / 3
    for i, l in ipairs(stock) do P.stock[i] = Tile(v, 28 + (i - 1) * (sw + 8), -56, sw, 46, l[1], l[2]) end

    local chart = M.Panel(v, "panel", "border")
    chart:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -112)
    chart:SetSize(CW, 132)
    chart.title = M.Text(chart, 10, "mute")
    chart.title:SetPoint("TOPLEFT", 10, -8)
    chart.title:SetText("PROFIT, LAST 14 DAYS")
    chart.max = M.Text(chart, 10, "dim", "RIGHT")
    chart.max:SetPoint("TOPRIGHT", -10, -8)
    chart.bars = {}
    local bw = (CW - 28) / 14
    for i = 1, 14 do
        local b = CreateFrame("Frame", nil, chart)
        b:SetSize(bw - 4, 90)
        b:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", 14 + (i - 1) * bw, 18)
        b.fill = b:CreateTexture(nil, "ARTWORK")
        b.fill:SetColorTexture(M.RGB("gold"))
        b.fill:SetPoint("BOTTOMLEFT"); b.fill:SetPoint("BOTTOMRIGHT")
        b.fill:SetHeight(1)
        b.lab = M.Text(chart, 9, "dim", "CENTER")
        b.lab:SetPoint("TOP", b, "BOTTOM", 0, -3)
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(s)
            local d = s.day
            if not d then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(d.key, 1, 1, 1)
            GameTooltip:AddLine("Total: " .. Signed(d.copper), 1, 1, 1)
            for _, k in ipairs({ "craft", "route", "tracker", "quest" }) do
                if (d.d[k] or 0) ~= 0 then GameTooltip:AddLine(KIND[k][1] .. ": " .. Signed(d.d[k]), 0.8, 0.8, 0.8) end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        chart.bars[i] = b
    end
    P.chart = chart

    local rec = M.Text(v, 10, "mute")
    rec:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -256)
    rec:SetText("RECENT")
    P.recent = {}
    for i = 1, 6 do
        local r = CreateFrame("Frame", nil, v)
        r:SetSize(CW, 22)
        r:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -272 - (i - 1) * 24)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel")); r.bg:SetAlpha(i % 2 == 0 and 0.5 or 0.25)
        r.kind = M.Text(r, 10, "mute"); r.kind:SetPoint("LEFT", 10, 0); r.kind:SetWidth(90)
        r.label = M.Text(r, 12, "text"); r.label:SetPoint("LEFT", 108, 0); r.label:SetWidth(440)
        r.val = M.Text(r, 12, "text", "RIGHT"); r.val:SetPoint("RIGHT", -10, 0); r.val:SetWidth(120)
        r.when = M.Text(r, 10, "dim", "RIGHT"); r.when:SetPoint("RIGHT", r.val, "LEFT", -10, 0); r.when:SetWidth(70)
        P.recent[i] = r
    end
    P.empty = M.Text(v, 12, "mute", "CENTER")
    P.empty:SetPoint("TOP", v, "TOP", 0, -300)
    P.empty:SetWidth(600); P.empty:SetWordWrap(true)
    P.empty:SetText("Nothing booked yet. Craft something, post it at the Auction House, finish a route or start the tracker, and it shows up here.")

    ------------------------------------------------------------ Crafts
    v = P.views.crafts
    local seg = M.Segments(v, { { "all", "All" }, { "unsold", "Unsold" }, { "auctioned", "Auctioned" }, { "sold", "Sold" } },
        function() return P.stockFilter end,
        function(k) P.stockFilter = k; P.RefreshCrafts() end, 340)
    seg:SetPoint("TOPLEFT", v, "TOPLEFT", 28, 0)
    local cols = { { "Item", 28, 250, "LEFT" }, { "Made", 282, 50, "RIGHT" }, { "Unsold", 340, 60, "RIGHT" }, { "Auctioned", 408, 74, "RIGHT" },
                   { "Sold", 490, 50, "RIGHT" }, { "Cost", 548, 90, "RIGHT" }, { "Profit", 646, 112, "RIGHT" } }
    for _, c in ipairs(cols) do
        local h = M.Text(v, 10, "mute", c[4])
        h:SetPoint("TOPLEFT", v, "TOPLEFT", c[2], -36)
        h:SetWidth(c[3])
        h:SetText(c[1]:upper())
    end
    P.stockList = M.List(v, CW, ROWS * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel")); r.bg:SetAlpha(i % 2 == 0 and 0.5 or 0.25)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 6, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 30, 0); r.name:SetWidth(226)
        r.c = {}
        for k = 2, 7 do
            r.c[k] = M.Text(r, 12, "text", "RIGHT")
            r.c[k]:SetPoint("LEFT", r, "LEFT", cols[k][2] - 28, 0)
            r.c[k]:SetWidth(cols[k][3])
        end
        r:SetScript("OnEnter", function(s)
            if not s.id then return end
            if ItemTip(s, s.id) then
                local ls = FG:LedgerListings(s.id)
                if #ls > 0 then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("Auctioned:", 1, 0.82, 0.25)
                    for _, a in ipairs(ls) do
                        GameTooltip:AddLine(("%dx at %s each, listed %s"):format(a.qty, FG.FormatMoney(a.unit, true), date("%d %b %H:%M", a.t)), 0.8, 0.8, 0.8)
                    end
                end
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, d)
        r.id = d.id
        r.icon:SetTexture(FG:ItemIcon(d.id))
        r.name:SetText(FG:ColoredItemName(d.id))
        r.c[2]:SetText(d.made)
        r.c[3]:SetText(d.unsold > 0 and ("|cffffd24d" .. d.unsold .. "|r") or "|cff6b7280-|r")
        r.c[4]:SetText(d.listed > 0 and ("|cff6fa8ff" .. d.listed .. "|r") or "|cff6b7280-|r")
        r.c[5]:SetText(d.sold > 0 and d.sold or "|cff6b7280-|r")
        r.c[6]:SetText(Money(math.floor(d.cost)))
        r.c[7]:SetText(d.sold > 0 and Signed(math.floor(d.profit)) or "|cff6b7280waiting|r")
    end)
    P.stockList:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -52)
    P.stockEmpty = M.Text(v, 12, "mute", "CENTER")
    P.stockEmpty:SetPoint("TOP", v, "TOP", 0, -140)
    P.stockEmpty:SetWidth(560); P.stockEmpty:SetWordWrap(true)

    ------------------------------------------------------------ Best earners
    v = P.views.earners
    local eseg = M.Segments(v, { { "all", "All" }, { "craft", "Crafting" }, { "route", "Routes" }, { "item", "Items gathered" }, { "sold", "Items sold" }, { "quest", "Quests" } },
        function() return P.earnFilter end,
        function(k) P.earnFilter = k; P.RefreshEarners() end, 560)
    eseg:SetPoint("TOPLEFT", v, "TOPLEFT", 28, 0)
    P.earnList = M.List(v, CW, ROWS * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel")); r.bg:SetAlpha(i % 2 == 0 and 0.5 or 0.25)
        r.bar = r:CreateTexture(nil, "BORDER")
        r.bar:SetColorTexture(M.RGB("gold")); r.bar:SetAlpha(0.14)
        r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
        r.rank = M.Text(r, 11, "dim", "RIGHT"); r.rank:SetPoint("LEFT", 0, 0); r.rank:SetWidth(24)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 32, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 58, 0); r.name:SetWidth(330)
        r.kind = M.Text(r, 10, "mute"); r.kind:SetPoint("LEFT", 396, 0); r.kind:SetWidth(110)
        r.n = M.Text(r, 10, "dim", "RIGHT"); r.n:SetPoint("LEFT", 508, 0); r.n:SetWidth(50)
        r.val = M.Text(r, 12, "text", "RIGHT"); r.val:SetPoint("RIGHT", -2, 0); r.val:SetWidth(180)
        r:SetScript("OnEnter", function(s) if s.id then ItemTip(s, s.id); GameTooltip:Show() end end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, d, idx)
        r.id = d.id
        r.rank:SetText(idx)
        local icon = d.id and FG:ItemIcon(d.id) or (d.kind == "route" and "Interface\\Icons\\INV_Pick_02") or (d.kind == "quest" and "Interface\\Icons\\INV_Misc_Note_01")
            or (d.kind == "tracker" and "Interface\\Icons\\INV_Misc_Coin_17") or "Interface\\Icons\\INV_Misc_QuestionMark"
        r.icon:SetTexture(icon)
        r.name:SetText(d.id and FG:ColoredItemName(d.id) or d.label)
        local k = KIND[d.kind] or { d.kind, "mute" }
        r.kind:SetText(k[1]); r.kind:SetTextColor(M.RGB(k[2]))
        r.n:SetText(d.n > 1 and ("x" .. d.n) or "")
        r.val:SetText(Signed(d.copper))
        r.bar:SetWidth(math.max(2, (CW - 10) * math.max(0, d.copper) / math.max(1, P.earnMax or 1)))
    end)
    P.earnList:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -40)
    P.earnEmpty = M.Text(v, 12, "mute", "CENTER")
    P.earnEmpty:SetPoint("TOP", v, "TOP", 0, -140)
    P.earnEmpty:SetWidth(560); P.earnEmpty:SetWordWrap(true)
    P.earnEmpty:SetText("Nothing to rank yet. Sell something you crafted, finish a route or run the tracker.")

    ------------------------------------------------------------ Tracker
    v = P.views.tracker
    local d = M.Text(v, 12, "mute")
    d:SetPoint("TOPLEFT", v, "TOPLEFT", 28, 0)
    d:SetWidth(CW); d:SetWordWrap(true); d:SetHeight(34); d:SetJustifyV("TOP")
    d:SetText("Run your own route, quest, or farm anything: start the tracker and it counts what comes into your bags (at what it sells for), the coin you loot and the gold quests give you.")
    P.trackBtn = M.Button(v, "Start tracker", 190, 34, true)
    P.trackBtn:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -44)
    P.trackBtn:SetScript("OnClick", function()
        local T = FG.Tracker
        if T.Active() then T.Stop() else T.Start() end
        P.RefreshTracker()
    end)
    P.trackPause = M.Button(v, "Pause", 90, 34)
    P.trackPause:SetPoint("LEFT", P.trackBtn, "RIGHT", 8, 0)
    P.trackPause:SetScript("OnClick", function() FG.Tracker.Pause(); P.RefreshTracker() end)
    P.trackShow = M.Button(v, "Show window", 120, 34)
    P.trackShow:SetPoint("LEFT", P.trackPause, "RIGHT", 8, 0)
    P.trackShow:SetScript("OnClick", function() FG.Tracker.Show() end)
    P.tt = {}
    local tl = { "Time", "Profit so far", "Gold / hour", "Quest gold" }
    local ttw = (CW - 3 * 8) / 4
    for i, l in ipairs(tl) do P.tt[i] = Tile(v, 28 + (i - 1) * (ttw + 8), -96, ttw, 46, l) end
    local st = M.Text(v, 10, "mute")
    st:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -156)
    st:SetText("PAST SESSIONS AND ROUTE RUNS")
    P.sessions = {}
    for i = 1, 7 do
        local r = CreateFrame("Frame", nil, v)
        r:SetSize(CW, 22)
        r:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -172 - (i - 1) * 24)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel")); r.bg:SetAlpha(i % 2 == 0 and 0.5 or 0.25)
        r.label = M.Text(r, 12, "text"); r.label:SetPoint("LEFT", 10, 0); r.label:SetWidth(300)
        r.when = M.Text(r, 11, "dim"); r.when:SetPoint("LEFT", 320, 0); r.when:SetWidth(150)
        r.dur = M.Text(r, 11, "mute", "RIGHT"); r.dur:SetPoint("LEFT", 470, 0); r.dur:SetWidth(80)
        r.val = M.Text(r, 12, "text", "RIGHT"); r.val:SetPoint("RIGHT", -10, 0); r.val:SetWidth(180)
        P.sessions[i] = r
    end
    P.sessEmpty = M.Text(v, 12, "mute", "CENTER")
    P.sessEmpty:SetPoint("TOP", v, "TOP", 0, -200)
    P.sessEmpty:SetWidth(560)
    P.sessEmpty:SetText("No sessions yet.")

    local clear = M.Button(p, "Clear profit data", 140, 22)
    clear:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -32, 12)
    clear.tip = "Forget the ledger: crafts, auctions, bookings, sessions. Cannot be undone."
    clear:SetScript("OnClick", function()
        if P.confirm then FG:LedgerClear(); P.confirm = nil; clear:SetLabel("Clear profit data")
        else P.confirm = true; clear:SetLabel("Click again to clear"); C_Timer.After(4, function() P.confirm = nil; clear:SetLabel("Clear profit data") end) end
    end)
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local function Clock(s)
    s = math.floor((s or 0) + 0.5)
    local h = math.floor(s / 3600)
    local m = math.floor((s % 3600) / 60)
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s % 60) end
    return ("%d:%02d"):format(m, s % 60)
end

local function Ago(t)
    local s = time() - t
    if s < 90 then return "just now" end
    if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
    if s < 129600 then return math.floor(s / 3600 + 0.5) .. " h ago" end
    return math.floor(s / 86400 + 0.5) .. " d ago"
end

function P.RefreshOverview()
    local t = FG:LedgerTotals()
    P.tiles[1].value:SetText(Signed(t.lifetime))
    P.tiles[2].value:SetText(Signed(t.craft))
    P.tiles[3].value:SetText(Signed(t.route))
    P.tiles[4].value:SetText(Signed(t.tracker))
    P.tiles[5].value:SetText(Signed(t.quest))
    P.stock[1].value:SetText(("%d  |cff8890a0worth|r %s"):format(t.unsold, Money(math.floor(t.unsoldValue))))
    P.stock[2].value:SetText(("%d  |cff8890a0worth|r %s"):format(t.listed, Money(math.floor(t.listedValue))))
    P.stock[3].value:SetText(("%d  |cff8890a0pieces|r"):format(t.soldPieces))
    local days = FG:LedgerDays(14)
    local mx = 1
    for _, d in ipairs(days) do mx = math.max(mx, math.abs(d.copper)) end
    for i, d in ipairs(days) do
        local b = P.chart.bars[i]
        b.day = d
        b.lab:SetText(d.label)
        b.fill:SetHeight(math.max(1, 90 * math.abs(d.copper) / mx))
        if d.copper < 0 then b.fill:SetColorTexture(M.RGB("red")) else b.fill:SetColorTexture(M.RGB("gold")) end
    end
    P.chart.max:SetText("top day " .. FG.FormatMoney(mx, true))
    local L = FG:Ledger()
    for i, r in ipairs(P.recent) do
        local e = L.recent[i]
        if e then
            local k = KIND[e.kind] or { e.kind, "mute" }
            r.kind:SetText(k[1]); r.kind:SetTextColor(M.RGB(k[2]))
            r.label:SetText(e.label or "")
            r.val:SetText(Signed(e.copper))
            r.when:SetText(Ago(e.t))
            r:Show()
        else
            r:Hide()
        end
    end
    P.empty:SetShown(#L.recent == 0)
end

function P.RefreshCrafts()
    local data = FG:LedgerStock(P.stockFilter)
    P.stockList.data = data
    P.stockList:Update()
    P.stockEmpty:SetShown(#data == 0)
    P.stockEmpty:SetText(P.stockFilter == "all" and "Nothing crafted yet. Items you make appear here as Unsold, move to Auctioned when you post them, and to Sold when they sell."
        or ("No " .. P.stockFilter .. " items."))
end

function P.RefreshEarners()
    local data = FG:LedgerEarners(P.earnFilter)
    P.earnMax = 1
    for _, d in ipairs(data) do P.earnMax = math.max(P.earnMax, d.copper) end
    P.earnList.data = data
    P.earnList:Update()
    P.earnEmpty:SetShown(#data == 0)
end

function P.RefreshTracker()
    local T = FG.Tracker
    local s = T.State()
    P.trackBtn:SetLabel(s and "Stop and book" or "Start tracker")
    P.trackPause:SetEnabled(s ~= nil)
    P.trackPause:SetLabel(s and s.paused and "Resume" or "Pause")
    P.trackShow:SetEnabled(s ~= nil)
    if s then
        local total = T.Total()
        P.tt[1].value:SetText(Clock(s.active))
        P.tt[2].value:SetText(Money(total))
        P.tt[3].value:SetText(s.active > 60 and Money(total * 3600 / s.active) or "...")
        P.tt[4].value:SetText(Money(s.quest))
    else
        for _, t in ipairs(P.tt) do t.value:SetText("|cff6b7280-|r") end
    end
    local L = FG:Ledger()
    for i, r in ipairs(P.sessions) do
        local e = L.sessions[i]
        if e then
            r.label:SetText((e.kind == "route" and "Route: " or "") .. (e.label or "Session"))
            r.when:SetText(date("%d %b %H:%M", e.t))
            r.dur:SetText(Clock(e.secs))
            r.val:SetText(Signed(e.gold))
            r:Show()
        else
            r:Hide()
        end
    end
    P.sessEmpty:SetShown(#L.sessions == 0)
end

function P.Refresh()
    for k, v in pairs(P.views) do v:SetShown(k == P.sub) end
    if P.sub == "overview" then P.RefreshOverview()
    elseif P.sub == "crafts" then P.RefreshCrafts()
    elseif P.sub == "earners" then P.RefreshEarners()
    else P.RefreshTracker() end
end

-- replaces the page the window held for Profit until now (it keeps its place in the rail)
local page = M.pages.profit
if page then
    page.build = function(p)
        local ok, err = pcall(Build, p)
        if not ok then
            geterrorhandler()(err)
            local t = M.Text(p, 14, "mute", "CENTER")
            t:SetPoint("CENTER", 0, 20)
            t:SetText("The Profit page could not be built.")
            local b = M.Button(p, "Use the Classic window for this", 240, 30, true)
            b:SetPoint("CENTER", 0, -20)
            b:SetScript("OnClick", M.OpenClassic)
            return {}
        end
        return { Refresh = P.Refresh }
    end
end
