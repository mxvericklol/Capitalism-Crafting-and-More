-- Capitalism!: Profit tab (side tab). Farming session + lifetime stats, and the crafting ledger, with simple charts.
local ADDON, FG = ...
local D = FG.Data

local GOLD = "|cffffd100"
local GRAY = "|cff9a9a9a"
local GREEN = "|cff40e040"
local RED = "|cffff5050"
local PANEL_X, PANEL_W = 288, 354
local CHART_DAYS = 14

local function Money(c, plain)
    return FG.FormatMoney(math.floor((c or 0) + 0.5), plain)
end

local function Signed(c)
    c = math.floor((c or 0) + 0.5)
    if c >= 0 then return GREEN .. FG.FormatMoney(c, true) .. "|r" end
    return RED .. FG.FormatMoney(c, true) .. "|r"
end

local function Clock(secs)
    secs = math.max(0, math.floor(secs))
    return string.format("%02d:%02d:%02d", math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60)
end

local function Hours(secs)
    return string.format("%.1f h", secs / 3600)
end

---------------------------------------------------------------------------
-- Little widgets
---------------------------------------------------------------------------
-- a framed tile: small label, big value
local function MakeTile(parent, x, y, w, h)
    local t = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    t:SetSize(w, h)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    t:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    t:SetBackdropColor(0.04, 0.06, 0.12, 0.9)
    t:SetBackdropBorderColor(0.6, 0.45, 0.15, 0.9)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 8, -6)
    t.value = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    t.value:SetPoint("TOPLEFT", t, "TOPLEFT", 8, -21)
    t.value:SetWidth(w - 12)
    t.value:SetJustifyH("LEFT")
    t.value:SetWordWrap(false)
    t.sub = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    t.sub:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 8, 5)
    t.sub:SetWidth(w - 12)
    t.sub:SetJustifyH("LEFT")
    t.sub:SetWordWrap(false)
    return t
end

-- bar chart with one bar per day
local function MakeChart(parent, x, y, w, h, n)
    local C = { bars = {}, n = n, h = h }
    local bg = parent:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0, 0, 0, 0.35)
    bg:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    bg:SetSize(w, h)
    C.top = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    C.top:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 3, y - 2)
    C.left = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    C.left:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - h - 2)
    C.right = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    C.right:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + w, y - h - 2)
    C.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    C.empty:SetPoint("CENTER", bg, "CENTER", 0, 0)
    C.empty:SetText("Nothing recorded yet")
    local gap = 4
    local bw = math.floor((w - gap * (n + 1)) / n)
    for i = 1, n do
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(bw, h)
        b:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", gap + (i - 1) * (bw + gap), 0)
        b.fill = b:CreateTexture(nil, "ARTWORK")
        b.fill:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
        b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
        b.fill:SetHeight(1)
        b.fill:SetColorTexture(1, 0.82, 0, 0.9)
        b.hl = b:CreateTexture(nil, "HIGHLIGHT")
        b.hl:SetAllPoints()
        b.hl:SetColorTexture(1, 1, 1, 0.08)
        b:SetScript("OnEnter", function(s)
            if not s.info then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(s.info.label, 1, 0.82, 0)
            GameTooltip:AddLine(s.info.text, 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        C.bars[i] = b
    end
    -- data = { {label=, value=, text=} ... } oldest first; colour: gold for >= 0, red for < 0
    function C:Set(data)
        local maxv = 0
        for _, d in ipairs(data) do maxv = math.max(maxv, math.abs(d.value)) end
        self.empty:SetShown(maxv == 0)
        self.top:SetText(maxv > 0 and (GRAY .. FG.FormatMoney(math.floor(maxv), true) .. "|r") or "")
        for i, b in ipairs(self.bars) do
            local d = data[i]
            b.info = d
            if d and maxv > 0 then
                local hh = math.max(1, (math.abs(d.value) / maxv) * (self.h - 16))
                b.fill:SetHeight(d.value == 0 and 1 or hh)
                if d.value < 0 then b.fill:SetColorTexture(1, 0.3, 0.3, 0.9) else b.fill:SetColorTexture(1, 0.82, 0, 0.9) end
            else
                b.fill:SetHeight(1)
            end
        end
        self.left:SetText(data[1] and (GRAY .. data[1].label .. "|r") or "")
        self.right:SetText(data[#data] and (GRAY .. data[#data].label .. "|r") or "")
    end
    return C
end

-- top-N list with horizontal bars
local function MakeTop(parent, x, y, w, rows)
    local T = { rows = {} }
    for i = 1, rows do
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(w, 20)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - (i - 1) * 22)
        row.bar = row:CreateTexture(nil, "BACKGROUND")
        row.bar:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.bar:SetHeight(18)
        row.bar:SetColorTexture(0.9, 0.7, 0.15, 0.28)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(w - 130)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.value:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.value:SetWidth(120)
        row.value:SetJustifyH("RIGHT")
        T.rows[i] = row
    end
    T.w = w
    -- list = { {id=, value=, text=} ... } best first
    function T:Set(list)
        local maxv = 0
        for _, e in ipairs(list) do maxv = math.max(maxv, math.abs(e.value)) end
        for i, row in ipairs(self.rows) do
            local e = list[i]
            if e then
                row.icon:SetTexture(FG:ItemIcon(e.id))
                row.name:SetText(FG:ColoredItemName(e.id))
                row.value:SetText(e.text)
                row.bar:SetWidth(math.max(2, (maxv > 0 and math.abs(e.value) / maxv or 0) * self.w))
                row:Show()
            else
                row:Hide()
            end
        end
    end
    return T
end

---------------------------------------------------------------------------
-- Data helpers for the charts
---------------------------------------------------------------------------
local function DaySeries(field)
    local p = FG:ProfitDB()
    local out = {}
    local now = time()
    for i = CHART_DAYS - 1, 0, -1 do
        local t = now - i * 86400
        local key = date("%Y-%m-%d", t)
        local d = p.days[key]
        local v = d and d[field] or 0
        out[#out + 1] = { label = date("%m/%d", t), value = v, text = Money(v, true) }
    end
    return out
end

local function TopFarm(n)
    local p = FG:ProfitDB()
    local list = {}
    for id, v in pairs(p.farm.byItem) do list[#list + 1] = { id = id, value = v, text = Money(v, true) } end
    table.sort(list, function(a, b) return a.value > b.value end)
    for i = #list, n + 1, -1 do list[i] = nil end
    return list
end

local function TopCraft(n)
    local p = FG:ProfitDB()
    local list = {}
    for id, l in pairs(p.craft.byItem) do
        if l.sold > 0 then
            list[#list + 1] = { id = id, value = l.profit, text = Signed(l.profit) }
        end
    end
    table.sort(list, function(a, b) return a.value > b.value end)
    for i = #list, n + 1, -1 do list[i] = nil end
    return list
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
function FG:BuildProfitUI(f)
    if self.profitFrame then return end
    local fr = CreateFrame("Frame", nil, f)
    fr:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    fr:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    fr:Hide()
    self.profitFrame = fr
    local U = {}
    self.profitUI = U

    local left = FG.CreatePanel(fr, 13, 258, 0.04, 0.07, 0.12)
    local right = FG.CreatePanel(fr, PANEL_X - 12, 648 - (PANEL_X - 12), 0.11, 0.07, 0.03)
    local c = CreateFrame("Frame", nil, fr)
    c:SetAllPoints(fr)
    c:SetFrameLevel(math.max(left:GetFrameLevel(), right:GetFrameLevel()) + 5)

    ---------------------------------------------------------------- farming, left
    local F = CreateFrame("Frame", nil, c)
    F:SetAllPoints(c)
    U.farmLeft = F
    local t = F:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -78)
    t:SetText("Farming session")
    U.status = F:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    U.status:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -102)
    U.clock = F:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    -- a real 28 pt font: scaling a small font with SetTextHeight looks grainy
    U.clock:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 28, "")
    U.clock:SetTextColor(1, 1, 1)
    U.clock:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -122)
    U.gold = F:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    U.gold:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -156)
    U.gold:SetWidth(232)
    U.gold:SetJustifyH("LEFT")
    U.rate = F:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    U.rate:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -182)
    U.rate:SetWidth(232)
    U.rate:SetJustifyH("LEFT")
    U.looted = F:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.looted:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -202)

    U.start = CreateFrame("Button", nil, F, "UIPanelButtonTemplate")
    U.start:SetSize(120, 24)
    U.start:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -226)
    U.start:SetScript("OnClick", function()
        if FG:ProfitActive() then FG:ProfitStop() else FG:ProfitStart() end
    end)
    U.start:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Counts the items you loot and the coin you pick up while it runs.", 1, 1, 1, true)
        GameTooltip:AddLine("Items are valued at the Auction House price after the 5% cut (or the vendor price if higher).", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    U.start:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local reset = CreateFrame("Button", nil, F, "UIPanelButtonTemplate")
    reset:SetSize(90, 24)
    reset:SetPoint("TOPLEFT", F, "TOPLEFT", 152, -226)
    reset:SetText("Restart")
    reset:SetScript("OnClick", function() FG:ProfitResetSession() end)
    U.restart = reset

    local lh = F:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lh:SetPoint("TOPLEFT", F, "TOPLEFT", 26, -262)
    lh:SetText("Latest loot")
    U.loot = {}
    for i = 1, 8 do
        local row = CreateFrame("Frame", nil, F)
        row:SetSize(226, 18)
        row:SetPoint("TOPLEFT", F, "TOPLEFT", 24, -278 - (i - 1) * 19)
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 20, 0)
        row.name:SetWidth(118)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.value = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.value:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.value:SetWidth(84)
        row.value:SetJustifyH("RIGHT")
        U.loot[i] = row
    end

    ---------------------------------------------------------------- crafting, left
    local K = CreateFrame("Frame", nil, c)
    K:SetAllPoints(c)
    U.craftLeft = K
    local kt = K:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    kt:SetPoint("TOPLEFT", K, "TOPLEFT", 26, -78)
    kt:SetText("Crafted items")
    local kh = K:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    kh:SetPoint("TOPLEFT", K, "TOPLEFT", 26, -100)
    kh:SetWidth(226)
    kh:SetJustifyH("LEFT")
    kh:SetText("Made / sold, and the profit once sold")
    U.craftRows = {}
    for i = 1, 15 do
        local row = CreateFrame("Frame", nil, K)
        row:SetSize(226, 22)
        row:SetPoint("TOPLEFT", K, "TOPLEFT", 24, -118 - (i - 1) * 22)
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(92)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.count:SetPoint("LEFT", row, "LEFT", 116, 0)
        row.count:SetWidth(40)
        row.count:SetJustifyH("CENTER")
        row.profit = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.profit:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.profit:SetWidth(70)
        row.profit:SetJustifyH("RIGHT")
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(s)
            local l = s.ledger
            if not l then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(FG:ItemName(s.id), 1, 1, 1)
            GameTooltip:AddDoubleLine("Crafted:", tostring(l.n))
            GameTooltip:AddDoubleLine("Sold:", tostring(l.sold))
            GameTooltip:AddDoubleLine("Still unsold:", tostring(l.unsold))
            GameTooltip:AddDoubleLine("Materials spent:", Money(l.cost, true))
            GameTooltip:AddDoubleLine("Money from sales:", Money(l.rev, true))
            GameTooltip:AddDoubleLine("Profit:", Signed(l.profit))
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        U.craftRows[i] = row
    end
    U.craftEmpty = K:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    U.craftEmpty:SetPoint("TOPLEFT", K, "TOPLEFT", 26, -130)
    U.craftEmpty:SetWidth(220)
    U.craftEmpty:SetJustifyH("LEFT")
    U.craftEmpty:SetText("Nothing crafted yet. Craft something and its materials are recorded; the profit appears when you collect the sale from your mail.")

    ---------------------------------------------------------------- right: tiles, chart, top list
    local R = CreateFrame("Frame", nil, c)
    R:SetAllPoints(c)
    U.right = R
    U.rightTitle = R:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    U.rightTitle:SetPoint("TOPLEFT", R, "TOPLEFT", PANEL_X, -78)
    StaticPopupDialogs["CAPITALISM_CLEAR_PROFIT"] = {
        text = "Clear ALL Capitalism! profit tracking data?" .. string.char(10, 10) .. "This removes the running session, lifetime totals, the daily charts and the crafted-item ledger. It cannot be undone.",
        button1 = "Clear everything",
        button2 = "Cancel",
        OnAccept = function() FG:ProfitClearAll() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    local clearBtn = CreateFrame("Button", nil, R, "UIPanelButtonTemplate")
    clearBtn:SetSize(112, 20)
    clearBtn:SetPoint("TOPLEFT", R, "TOPLEFT", PANEL_X + PANEL_W - 112, -76)
    clearBtn:SetText("Clear all data")
    clearBtn:SetScript("OnClick", function() StaticPopup_Show("CAPITALISM_CLEAR_PROFIT") end)
    clearBtn:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Clear all profit tracking data", 1, 0.82, 0)
        GameTooltip:AddLine("Farming and crafting stats, charts and the crafted-item ledger. You are asked to confirm.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    clearBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    U.clearBtn = clearBtn

    local tw, th = (PANEL_W - 8) / 2, 48
    U.tiles = {
        MakeTile(R, PANEL_X, -102, tw, th),
        MakeTile(R, PANEL_X + tw + 8, -102, tw, th),
        MakeTile(R, PANEL_X, -102 - th - 6, tw, th),
        MakeTile(R, PANEL_X + tw + 8, -102 - th - 6, tw, th),
    }
    U.chartTitle = R:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    U.chartTitle:SetPoint("TOPLEFT", R, "TOPLEFT", PANEL_X, -212)
    U.chart = MakeChart(R, PANEL_X, -228, PANEL_W, 84, CHART_DAYS)
    U.topTitle = R:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    U.topTitle:SetPoint("TOPLEFT", R, "TOPLEFT", PANEL_X, -334)
    U.top = MakeTop(R, PANEL_X, -350, PANEL_W, 4)
    U.note = R:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    U.note:SetPoint("TOPLEFT", R, "TOPLEFT", PANEL_X, -440)
    U.note:SetWidth(PANEL_W)
    U.note:SetJustifyH("LEFT")

    -- timer for the running session
    local acc = 0
    fr:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 1 then return end
        acc = 0
        if FG:ProfitActive() and FG.currentView and FG.currentView.mode == "farm" then FG:ProfitUpdateFarmLeft() end
    end)
end

---------------------------------------------------------------------------
-- Updating
---------------------------------------------------------------------------
function FG:ProfitUpdateFarmLeft()
    local U = self.profitUI
    if not U then return end
    local p = self:ProfitDB()
    local s = p.live
    local active = s ~= nil
    U.status:SetText(active and (GREEN .. "Tracking|r") or (RED .. "Stopped|r"))
    U.start:SetText(active and "Stop" or "Start")
    if active then U.restart:Enable() else U.restart:Disable() end
    local secs = active and (time() - s.t0) or 0
    local gold = active and s.gold or 0
    U.clock:SetText(Clock(secs))
    U.gold:SetText(Money(gold))
    local perHour = secs > 60 and gold / (secs / 3600) or 0
    U.rate:SetText(GOLD .. "Gold per hour: |r" .. (secs > 60 and Money(perHour, true) or (GRAY .. "needs a minute|r")))
    U.looted:SetText(GRAY .. (active and (s.items .. " items looted") or "Press Start, then go farm") .. "|r")
    for i, row in ipairs(U.loot) do
        local e = active and s.recent[i]
        if e then
            row.icon:SetTexture(self:ItemIcon(e.id))
            row.name:SetText((e.qty > 1 and (e.qty .. "x ") or "") .. self:ColoredItemName(e.id))
            row.value:SetText(Money(e.value, true))
            row:Show()
        else
            row:Hide()
        end
    end
end

function FG:ProfitUpdate()
    local U = self.profitUI
    if not U or not self.profitFrame or not self.profitFrame:IsShown() then return end
    local v = self.currentView
    local mode = v and v.mode or "farm"
    local p = self:ProfitDB()
    U.farmLeft:SetShown(mode == "farm")
    U.craftLeft:SetShown(mode == "craft")

    if mode == "farm" then
        self:ProfitUpdateFarmLeft()
        local f = p.farm
        local secs = f.secs + self:ProfitElapsed()
        local avg = secs > 60 and f.total / (secs / 3600) or 0
        U.rightTitle:SetText("Lifetime farming")
        local T = U.tiles
        T[1].label:SetText("Total gold earned");  T[1].value:SetText(Money(f.total, true)); T[1].sub:SetText(f.items .. " items looted")
        T[2].label:SetText("Time farmed");         T[2].value:SetText(Hours(secs));            T[2].sub:SetText(f.sessions .. " sessions")
        T[3].label:SetText("Average per hour");    T[3].value:SetText(secs > 60 and Money(avg, true) or "-"); T[3].sub:SetText("all sessions")
        T[4].label:SetText("Best session");        T[4].value:SetText(Money(f.best, true));    T[4].sub:SetText("single run")
        U.chartTitle:SetText("Gold farmed per day (last " .. CHART_DAYS .. " days)")
        U.chart:Set(DaySeries("farm"))
        U.topTitle:SetText("Best earners (total value looted)")
        U.top:Set(TopFarm(4))
        U.note:SetText("Loot counts at its AH value after the 5% cut; coin as it is.")
    else
        local c = p.craft
        local roi = c.cost > 0 and (c.profit / c.cost * 100) or 0
        U.rightTitle:SetText("Lifetime crafting")
        local T = U.tiles
        T[1].label:SetText("Profit from crafts");   T[1].value:SetText(Signed(c.profit));        T[1].sub:SetText(c.sold .. " sold")
        T[2].label:SetText("Return on materials");  T[2].value:SetText(c.cost > 0 and string.format("%d%%", math.floor(roi + 0.5)) or "-"); T[2].sub:SetText("profit / materials")
        T[3].label:SetText("Money from sales");     T[3].value:SetText(Money(c.revenue, true));  T[3].sub:SetText("collected from mail")
        T[4].label:SetText("Crafts made");          T[4].value:SetText(tostring(c.crafts));       T[4].sub:SetText(p.ah.count .. " auctions paid out")
        U.chartTitle:SetText("Crafting profit per day (last " .. CHART_DAYS .. " days)")
        U.chart:Set(DaySeries("craft"))
        U.topTitle:SetText("Most profitable crafts")
        U.top:Set(TopCraft(4))
        U.note:SetText("Counted when you collect an \"Auction successful\" mail. Profit = money - materials.")

        -- left list: crafted items, biggest profit (or most crafted) first
        local list = {}
        for id, l in pairs(c.byItem) do list[#list + 1] = { id = id, l = l } end
        table.sort(list, function(a, b)
            if a.l.profit ~= b.l.profit then return a.l.profit > b.l.profit end
            return a.l.n > b.l.n
        end)
        U.craftEmpty:SetShown(#list == 0)
        for i, row in ipairs(U.craftRows) do
            local e = list[i]
            if e then
                row.id, row.ledger = e.id, e.l
                row.icon:SetTexture(self:ItemIcon(e.id))
                row.name:SetText(self:ColoredItemName(e.id))
                row.count:SetText(e.l.n .. "/" .. e.l.sold)
                row.profit:SetText(e.l.sold > 0 and Signed(e.l.profit) or (GRAY .. "unsold|r"))
                row:Show()
            else
                row.ledger = nil
                row:Hide()
            end
        end
    end
end

function FG:ProfitShow(v)
    if not self.profitFrame then return end
    self.profitFrame:Show()
    self:ProfitUpdate()
end

function FG:ProfitHide()
    if self.profitFrame then self.profitFrame:Hide() end
end
