-- Capitalism!: Modern GUI - Profit.
-- Three tabs: Overview (lifetime profit, the stock in each state, the last two weeks and the best earners), Crafts (the crafted items in three
-- sections: Unsold, Auctioned, Sold) and Manual Profit Tracker (the manual realtime profit tracker).
-- The numbers come from the ledger (Ledger.lua) and the tracker (Tracker.lua).
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local CW = 766
local ROW_H = 24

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

local P = { sub = "overview" }

local function Tile(parent, x, y, w, h, label, tip)
    local b = M.Panel(parent, "panel", "border")
    b:SetSize(w, h)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b.label = M.Text(b, 10, "mute")
    b.label:SetPoint("TOPLEFT", 10, -8)
    b.label:SetText(label)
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

---------------------------------------------------------------------------
-- Overview
---------------------------------------------------------------------------
local function BuildOverview(v)
    local labels = {
        { L["LIFETIME PROFIT"], L["Crafting + routes + tracker + quests. Items you sold that you did not craft are not added again: they were counted when you gathered them."] },
        { L["CRAFTING"], L["Profit of crafted items that were sold: what they fetched after the Auction House cut, minus the cost of their materials."] },
        { L["ROUTES"], L["The value of what your gathering routes brought in (items at their sale value, coin)."] },
        { L["TRACKER"], L["What the manual profit tracker counted: items into your bags, coin looted."] },
        { L["QUESTS"], L["Gold quests gave you while the manual tracker was running."] },
    }
    P.tiles = {}
    local tw = (CW - 4 * 8) / 5
    for i, l in ipairs(labels) do P.tiles[i] = Tile(v, 28 + (i - 1) * (tw + 8), 0, tw, 46, l[1], l[2]) end
    P.tiles[1].value:SetTextColor(M.RGB("gold"))
    local stock = {
        { L["UNSOLD"], L["Crafted pieces that are not listed or sold yet, and what they would fetch."] },
        { L["AUCTIONED"], L["Pieces listed at the Auction House and still waiting, and what they will fetch after the cut."] },
        { L["SOLD"], L["Pieces sold at the Auction House or to a vendor."] },
    }
    P.stock = {}
    local sw = (CW - 2 * 8) / 3
    for i, l in ipairs(stock) do P.stock[i] = Tile(v, 28 + (i - 1) * (sw + 8), -56, sw, 46, l[1], l[2]) end

    local chart = M.Panel(v, "panel", "border")
    chart:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -112)
    chart:SetSize(CW, 132)
    chart.title = M.Text(chart, 10, "mute")
    chart.title:SetPoint("TOPLEFT", 10, -8)
    chart.title:SetText(L["PROFIT, LAST 14 DAYS"])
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
            GameTooltip:AddLine(L["Total: "] .. Signed(d.copper), 1, 1, 1)
            for _, k in ipairs({ "craft", "route", "tracker", "quest" }) do
                if (d.d[k] or 0) ~= 0 then GameTooltip:AddLine(KIND[k][1] .. ": " .. Signed(d.d[k]), 0.8, 0.8, 0.8) end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        chart.bars[i] = b
    end
    P.chart = chart

    -- the best earners: only the top few, all kinds together
    local rec = M.Text(v, 10, "mute")
    rec:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -256)
    rec:SetText(L["BEST EARNERS"])
    P.best = {}
    for i = 1, 5 do
        local r = CreateFrame("Button", nil, v)
        r:SetSize(CW, 24)
        r:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -272 - (i - 1) * 26)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel")); r.bg:SetAlpha(i % 2 == 0 and 0.5 or 0.25)
        r.bar = r:CreateTexture(nil, "BORDER")
        r.bar:SetColorTexture(M.RGB("gold")); r.bar:SetAlpha(0.14)
        r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
        r.rank = M.Text(r, 11, "dim", "CENTER"); r.rank:SetPoint("LEFT", 0, 0); r.rank:SetWidth(26)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 32, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 58, 0); r.name:SetWidth(380)
        r.kind = M.Text(r, 10, "mute"); r.kind:SetPoint("LEFT", 446, 0); r.kind:SetWidth(120)
        r.val = M.Text(r, 12, "text", "RIGHT"); r.val:SetPoint("RIGHT", -10, 0); r.val:SetWidth(160)
        r:SetScript("OnEnter", function(s) if s.id then ItemTip(s, s.id); GameTooltip:Show() end end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        P.best[i] = r
    end
    P.empty = M.Text(v, 12, "mute", "CENTER")
    P.empty:SetPoint("TOP", v, "TOP", 0, -310)
    P.empty:SetWidth(600); P.empty:SetWordWrap(true)
    P.empty:SetText(L["Nothing earned yet. Sell something you crafted, finish a route or run the tracker, and your best earners show up here."])
end

---------------------------------------------------------------------------
-- Crafts: three sections
---------------------------------------------------------------------------
-- each section has its own colour: a tinted background and an outline of the same colour
local SEC_COLOR = {
    unsold = { fill = { 0.135, 0.115, 0.07 }, line = { 0.80, 0.63, 0.25 }, text = { 1, 0.82, 0.30 } },
    auctioned = { fill = { 0.07, 0.10, 0.17 }, line = { 0.30, 0.52, 0.85 }, text = { 0.44, 0.66, 1 } },
    sold = { fill = { 0.07, 0.135, 0.10 }, line = { 0.25, 0.65, 0.45 }, text = { 0.30, 0.82, 0.54 } },
}
local SEC = {
    { key = "unsold", title = L["Unsold"], cols = { { "Pieces", 330, 70 }, { "Cost", 410, 110 }, { "Would fetch", 530, 220 } } },
    { key = "auctioned", title = L["Auctioned"], cols = { { "Pieces", 330, 70 }, { "Price each", 410, 110 }, { "Listed", 530, 220 } } },
    { key = "sold", title = L["Sold"], cols = { { "Pieces", 330, 70 }, { "Cost", 410, 110 }, { "Profit", 530, 220 } } },
}
FG.LocalizeLater(SEC, { title = true })
local SECTION_ROWS = 4
local EMPTY = {
    unsold = L["Nothing waiting. Items you craft show up here until you list or sell them."],
    auctioned = L["Nothing listed. Items you post at the Auction House show up here until they sell."],
    sold = L["Nothing sold yet."],
}
FG.LocalizeLater(EMPTY, { unsold = true, auctioned = true, sold = true })

local function BuildCrafts(v)
    P.sec = {}
    local top = 0
    local panelH = 30 + SECTION_ROWS * ROW_H + 10
    for si, sec in ipairs(SEC) do
        local col = SEC_COLOR[sec.key]
        local box = M.Panel(v, col.fill, col.line)
        box:SetPoint("TOPLEFT", v, "TOPLEFT", 22, top + 6)
        box:SetSize(CW + 12, panelH - 2)
        local accent = box:CreateTexture(nil, "ARTWORK")                 -- a strip of the colour down the left edge
        accent:SetColorTexture(col.line[1], col.line[2], col.line[3], 1)
        accent:SetPoint("TOPLEFT", 0, 0); accent:SetPoint("BOTTOMLEFT", 0, 0); accent:SetWidth(4)
        local hd = M.Text(box, 11, col.text)
        hd:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -8)
        hd:SetText(sec.title:upper())
        local sum = M.Text(box, 10, "mute", "RIGHT")
        sum:SetPoint("TOPRIGHT", box, "TOPRIGHT", -50, -8)       -- the right edge of the last column
        for _, c in ipairs(sec.cols) do
            local h = M.Text(box, 9, "dim", "RIGHT")
            h:SetPoint("TOPLEFT", box, "TOPLEFT", c[2] - 22, -22)
            h:SetWidth(c[3])
            h:SetText(c[1]:upper())
        end
        local list = M.List(box, CW, SECTION_ROWS * ROW_H, ROW_H, function(l, i)
            local r = CreateFrame("Button", nil, l)
            r.bg = r:CreateTexture(nil, "BACKGROUND")
            r.bg:SetAllPoints(); r.bg:SetColorTexture(col.line[1] * 0.5, col.line[2] * 0.5, col.line[3] * 0.5); r.bg:SetAlpha(i % 2 == 0 and 0.30 or 0.14)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 6, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 30, 0); r.name:SetWidth(270)
            r.c = {}
            for k, c in ipairs(sec.cols) do
                r.c[k] = M.Text(r, 12, "text", "RIGHT")
                r.c[k]:SetPoint("LEFT", r, "LEFT", c[2] - 28, 0)
                r.c[k]:SetWidth(c[3])
            end
            r:SetScript("OnEnter", function(s)
                if not s.id then return end
                if ItemTip(s, s.id) then
                    local ls = FG:LedgerListings(s.id)
                    if #ls > 0 then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine(L["Auctioned:"], 1, 0.82, 0.25)
                        for _, a in ipairs(ls) do
                            GameTooltip:AddLine((L["%dx at %s each, listed %s"]):format(a.qty, FG.FormatMoney(a.unit, true), date("%d %b %H:%M", a.t)), 0.8, 0.8, 0.8)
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
            if sec.key == "unsold" then
                r.c[1]:SetText("|cffffd24d" .. d.unsold .. "|r")
                r.c[2]:SetText(Money(math.floor(d.cost * d.unsold / math.max(1, d.made))))
                local w = FG.ProfitUnitValue and FG:ProfitUnitValue(d.id) or 0
                r.c[3]:SetText(w > 0 and Money(math.floor(w * d.unsold)) or L["|cff8890a0no price|r"])
            elseif sec.key == "auctioned" then
                r.c[1]:SetText("|cff6fa8ff" .. d.listed .. "|r")
                local unit, when = 0, 0
                for _, a in ipairs(FG:LedgerListings(d.id)) do unit, when = math.max(unit, a.unit), math.max(when, a.t) end
                r.c[2]:SetText(unit > 0 and Money(unit) or L["|cff8890a0?|r"])
                r.c[3]:SetText(when > 0 and date("%d %b %H:%M", when) or "")
            else
                r.c[1]:SetText(d.sold)
                r.c[2]:SetText(Money(math.floor(d.cost * d.sold / math.max(1, d.made))))
                r.c[3]:SetText(Signed(math.floor(d.profit)))
            end
        end)
        list:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -36)
        local empty = M.Text(box, 11, "dim", "CENTER")
        empty:SetPoint("TOP", box, "TOP", 0, -62)
        empty:SetWidth(560)
        empty:SetText(EMPTY[sec.key])
        P.sec[si] = { key = sec.key, list = list, empty = empty, sum = sum }
        top = top - panelH - 4
    end
end

---------------------------------------------------------------------------
-- Manual Profit Tracker
---------------------------------------------------------------------------
local function BuildTracker(v)
    local d = M.Text(v, 12, "mute")
    d:SetPoint("TOPLEFT", v, "TOPLEFT", 28, 0)
    d:SetWidth(CW); d:SetWordWrap(true); d:SetHeight(34); d:SetJustifyV("TOP")
    d:SetText(L["Run your own route, quest, or farm anything: start the tracker and it counts what comes into your bags (at what it sells for), the coin you loot and the gold quests give you."])
    P.trackBtn = M.Button(v, L["Start Tracker"], 190, 34, true)
    P.trackBtn:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -44)
    P.trackBtn:SetScript("OnClick", function()
        local T = FG.Tracker
        if T.Active() then T.Stop() else T.Start() end
        P.RefreshTracker()
    end)
    P.trackPause = M.Button(v, L["Pause"], 90, 34)
    P.trackPause:SetPoint("LEFT", P.trackBtn, "RIGHT", 8, 0)
    P.trackPause:SetScript("OnClick", function() FG.Tracker.Pause(); P.RefreshTracker() end)
    P.trackShow = M.Button(v, L["Show window"], 120, 34)
    P.trackShow:SetPoint("LEFT", P.trackPause, "RIGHT", 8, 0)
    P.trackShow:SetScript("OnClick", function() FG.Tracker.Show() end)
    P.tt = {}
    local tl = { L["TIME"], L["PROFIT SO FAR"], L["GOLD / HOUR"], L["QUEST GOLD"] }
    local ttw = (CW - 3 * 8) / 4
    for i, l in ipairs(tl) do P.tt[i] = Tile(v, 28 + (i - 1) * (ttw + 8), -96, ttw, 46, l) end
    local st = M.Text(v, 10, "mute")
    st:SetPoint("TOPLEFT", v, "TOPLEFT", 28, -156)
    st:SetText(L["PAST SESSIONS AND ROUTE RUNS"])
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
    P.sessEmpty:SetText(L["No sessions yet."])
end

local function Build(p)
    M.Heading(p, L["Profit"], L["What your crafts, routes and quests have made, and what is still waiting to sell."])
    P.root = p
    local subs = M.Segments(p, { { "overview", L["Overview"] }, { "crafts", L["Crafts"] }, { "tracker", L["Manual Profit Tracker"] } },
        function() return P.sub end,
        function(k) P.sub = k; P.Refresh() end, 560)
    subs:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -88)
    P.views = {}
    for _, k in ipairs({ "overview", "crafts", "tracker" }) do
        local v = CreateFrame("Frame", nil, p)
        v:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -124)
        v:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
        v:Hide()
        P.views[k] = v
    end
    BuildOverview(P.views.overview)
    BuildCrafts(P.views.crafts)
    BuildTracker(P.views.tracker)

    local clear = M.Button(p, L["Clear profit data"], 140, 22)
    clear:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -32, 12)
    clear.tip = L["Forget the ledger: crafts, auctions, bookings, sessions. Cannot be undone."]
    -- a confirmation box: the page is dimmed and nothing is cleared until "Clear everything" is pressed
    local dim = CreateFrame("Frame", nil, p)
    dim:SetAllPoints(p)
    dim:SetFrameLevel(p:GetFrameLevel() + 40)
    dim:EnableMouse(true)
    dim.bg = dim:CreateTexture(nil, "BACKGROUND")
    dim.bg:SetAllPoints(); dim.bg:SetColorTexture(0, 0, 0, 0.6)
    local box = M.Panel(dim, "bg", "gold")
    box:SetSize(420, 150)
    box:SetPoint("CENTER", dim, "CENTER", 0, 10)
    local bt = M.Text(box, 15, "text")
    bt:SetPoint("TOPLEFT", 20, -18)
    bt:SetText(L["Clear all profit data?"])
    local bd = M.Text(box, 12, "mute")
    bd:SetPoint("TOPLEFT", bt, "BOTTOMLEFT", 0, -10)
    bd:SetWidth(380); bd:SetWordWrap(true); bd:SetHeight(48); bd:SetJustifyV("TOP")
    bd:SetText(L["This forgets your crafts, auctions, earnings, best earners and tracker sessions. It cannot be undone."])
    local yes = M.Button(box, L["Clear everything"], 150, 28, true)
    yes:SetPoint("BOTTOMLEFT", 20, 16)
    yes:SetScript("OnClick", function() dim:Hide(); FG:LedgerClear() end)
    local no = M.Button(box, L["Cancel"], 110, 28)
    no:SetPoint("LEFT", yes, "RIGHT", 10, 0)
    no:SetScript("OnClick", function() dim:Hide() end)
    dim:Hide()
    dim:SetScript("OnKeyDown", nil)
    clear:SetScript("OnClick", function() dim:Show() end)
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

function P.RefreshOverview()
    local t = FG:LedgerTotals()
    P.tiles[1].value:SetText(Signed(t.lifetime))
    P.tiles[2].value:SetText(Signed(t.craft))
    P.tiles[3].value:SetText(Signed(t.route))
    P.tiles[4].value:SetText(Signed(t.tracker))
    P.tiles[5].value:SetText(Signed(t.quest))
    P.stock[1].value:SetText((L["%d  |cff8890a0worth|r %s"]):format(t.unsold, Money(math.floor(t.unsoldValue))))
    P.stock[2].value:SetText((L["%d  |cff8890a0worth|r %s"]):format(t.listed, Money(math.floor(t.listedValue))))
    P.stock[3].value:SetText((L["%d  |cff8890a0pieces|r"]):format(t.soldPieces))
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
    P.chart.max:SetText(L["top day "] .. FG.FormatMoney(mx, true))
    local top = FG:LedgerEarners("all")
    local best = math.max(1, top[1] and top[1].copper or 1)
    for i, r in ipairs(P.best) do
        local d = top[i]
        if d and d.copper > 0 then
            r.id = d.id
            r.rank:SetText(i)
            local icon = d.id and FG:ItemIcon(d.id) or (d.kind == "route" and "Interface\\Icons\\INV_Pick_02") or (d.kind == "quest" and "Interface\\Icons\\INV_Misc_Note_01")
                or "Interface\\Icons\\INV_Misc_Coin_17"
            r.icon:SetTexture(icon)
            r.name:SetText(d.id and FG:ColoredItemName(d.id) or d.label)
            local k = KIND[d.kind] or { d.kind, "mute" }
            r.kind:SetText(k[1]); r.kind:SetTextColor(M.RGB(k[2]))
            r.val:SetText(Signed(d.copper))
            r.bar:SetWidth(math.max(2, (CW - 10) * d.copper / best))
            r:Show()
        else
            r:Hide()
        end
    end
    P.empty:SetShown(not (top[1] and top[1].copper > 0))
end

function P.RefreshCrafts()
    local t = FG:LedgerTotals()
    for _, sec in ipairs(P.sec) do
        local data = FG:LedgerStock(sec.key)
        sec.list.data = data
        sec.list:Update()
        sec.empty:SetShown(#data == 0)
        if sec.key == "unsold" then sec.sum:SetText((L["%d pieces, would fetch %s"]):format(t.unsold, FG.FormatMoney(math.floor(t.unsoldValue), true)))
        elseif sec.key == "auctioned" then sec.sum:SetText((L["%d pieces, will fetch %s"]):format(t.listed, FG.FormatMoney(math.floor(t.listedValue), true)))
        else sec.sum:SetText((L["%d pieces, %s profit"]):format(t.soldPieces, FG.FormatMoney(t.craft, true))) end
    end
end

function P.RefreshTracker()
    local T = FG.Tracker
    local s = T.State()
    P.trackBtn:SetLabel(s and L["Stop Tracker"] or L["Start Tracker"])
    P.trackPause:SetEnabled(s ~= nil)
    P.trackPause:SetLabel(s and s.paused and L["Resume"] or L["Pause"])
    P.trackShow:SetEnabled(s ~= nil)
    if s then
        local total = T.Total()
        P.tt[1].value:SetText(Clock(s.active))
        P.tt[2].value:SetText(Money(total))
        P.tt[3].value:SetText(s.active > 60 and Money(total * 3600 / s.active) or "...")
        P.tt[4].value:SetText(Money(s.quest))
    else
        for _, t in ipairs(P.tt) do t.value:SetText(L["|cff6b7280-|r"]) end
    end
    local L = FG:Ledger()
    for i, r in ipairs(P.sessions) do
        local e = L.sessions[i]
        if e then
            r.label:SetText((e.kind == "route" and L["Route: "] or "") .. (e.label or L["Session"]))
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
            t:SetText(L["The Profit page could not be built."])
            local b = M.Button(p, L["Reload the interface"], 240, 30, true)
            b:SetPoint("CENTER", 0, -20)
            b:SetScript("OnClick", function() ReloadUI() end)
            return {}
        end
        return { Refresh = P.Refresh }
    end
end
