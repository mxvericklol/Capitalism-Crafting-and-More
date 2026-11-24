-- Capitalism!: craft queue for the Calculator tab. Several crafts, one combined shopping list.
local ADDON, FG = ...
local D = FG.Data

local PANEL_X, PANEL_W = 288, 354
local MAT_ROW_H = 22
local Q_ROWS, Q_ROW_H = 4, 20
local QM_ROWS = 8
local GRAY = "|cff888888"
local SNAP_MARK = "|cffff8040*|r"

local function Money(c)
    if c == nil then return GRAY .. "?|r" end
    return FG.FormatMoney(c)
end

local function Signed(c)
    if c == nil then return GRAY .. "?|r" end
    local color = c >= 0 and "|cff33ff33" or "|cffff4040"
    return color .. (c > 0 and "+" or "") .. FG.FormatMoney(c, true) .. "|r"
end

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    if GetItemCount then
        local ok, n = pcall(GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

local function ItemTooltip(owner, id)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = false
    if GameTooltip.SetItemByID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, id) end
    if not ok then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) end
    if not ok then GameTooltip:AddLine(FG:ItemName(id), 1, 1, 1) end
end

local function RecipeIndex()
    if not FG.recipeIndex then
        FG.recipeIndex = {}
        for _, r in ipairs(D.recipes) do FG.recipeIndex[r[1]] = r end
    end
    return FG.recipeIndex
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function FG:QueueList()
    self.db.calc = self.db.calc or { qty = 1 }
    self.db.calc.queue = self.db.calc.queue or {}
    return self.db.calc.queue
end

function FG:QueueAdd(r, qty)
    qty = math.max(1, math.floor(tonumber(qty) or 1))
    local q = self:QueueList()
    for _, e in ipairs(q) do
        if e.rid == r[1] then
            e.qty = e.qty + qty
            self:Print(("Craft queue: %s is now x%d."):format(D.names[r[4]] or "craft", e.qty))
            self:CalcQueueUpdate()
            return
        end
    end
    q[#q + 1] = { rid = r[1], qty = qty }
    self:Print(("Added %dx %s to the craft queue (%d in the queue)."):format(qty, D.names[r[4]] or "craft", #q))
    self:CalcQueueUpdate()
end

-- recipes from the leveling planner are queued by spell id
function FG:QueueAddLevel(sid, qty)
    qty = math.max(1, math.floor(tonumber(qty) or 1))
    self:LevelEnsureIndex()
    local rec = self.levelIndex[sid]
    local q = self:QueueList()
    for _, e in ipairs(q) do
        if e.sid == sid then
            e.qty = e.qty + qty
            self:CalcQueueUpdate()
            return
        end
    end
    q[#q + 1] = { sid = sid, qty = qty }
    self:CalcQueueUpdate()
end

function FG:LevelEnsureIndex()
    if self.levelIndexReady then return end
    for _, p in ipairs(D.levelingProfs or {}) do self:LevelRecipes(p[1]) end
    self.levelIndexReady = true
end

function FG:QueueCompute()
    local index = RecipeIndex()
    self:LevelEnsureIndex()
    local out = { entries = {}, mats = {}, cost = 0, buyCost = 0, sell = 0, missing = 0, snap = false }
    local need, order = {}, {}
    for _, e in ipairs(self:QueueList()) do
        local r = index[e.rid]
        local lvl = e.sid and self.levelIndex[e.sid]
        if lvl then
            -- same shape as a D.recipes row: [4] product, [5] yield, [10] quality, [11] reagents
            r = { lvl.sid, lvl.key, lvl.L, lvl.product, lvl.yield, 0, 0, 0, 0, 1, lvl.reagents, levelName = lvl.name }
        end
        if r then
            local yield = (r[5] and r[5] > 0) and r[5] or 1
            local crafts = math.ceil(e.qty / yield)
            local row = { e = e, r = r, crafts = crafts, made = crafts * yield }
            if r.levelName then
                if r[4] and r[4] > 0 then
                    row.nameText, row.icon = self:ColoredItemName(r[4], 1), self:ItemIcon(r[4])
                else
                    row.nameText = "|cffffffff" .. r.levelName .. "|r"
                    row.icon = self:ItemIcon(r[11][1] and r[11][1][1] or 0)
                end
            else
                row.nameText, row.icon = self:ColoredItemName(r[4], r[10]), self:ItemIcon(r[4])
            end
            local rowCost = 0
            for _, g in ipairs(r[11]) do
                if not need[g[1]] then need[g[1]] = 0; order[#order + 1] = g[1] end
                need[g[1]] = need[g[1]] + g[2] * crafts
                local p = self:ReagentPrice(g[1])
                if p and rowCost then rowCost = rowCost + p * g[2] * crafts else rowCost = nil end
            end
            local ahUnit, tag = self:GetPrice(r[4])
            local vendorNet = (r[4] and r[4] > 0) and (self:VendorSellPrice(r[4], r[6]) or 0) * row.made or 0
            local ahNet
            if ahUnit then
                if self:PriceTrust(r[4], rowCost and rowCost / math.max(1, row.made) or nil) then
                    out.sell = out.sell + vendorNet                                                -- not a market price
                    row.untrusted = true
                else
                    ahNet = ahUnit * row.made * (1 - self.AH_CUT)
                    out.sell = out.sell + ahNet
                end
                if tag == "snap" then out.snap = true end
            end
            -- what this craft is worth: the Auction House or the vendor, whichever pays more
            row.cost, row.ahNet, row.vendorNet = rowCost, ahNet, vendorNet
            if ahNet and ahNet >= vendorNet then row.revenue, row.via = ahNet, "AH"
            elseif vendorNet > 0 then row.revenue, row.via = vendorNet, "vendor" end
            row.profit = (rowCost and row.revenue) and (row.revenue - rowCost) or nil
            out.best = (out.best or 0) + (row.revenue or 0)            out.entries[#out.entries + 1] = row
        end
    end
    for _, id in ipairs(order) do
        local n = need[id]
        local have = ItemCount(id)
        local buy = math.max(n - have, 0)
        local price, tag = self:ReagentPrice(id)
        if price then
            out.cost = out.cost + price * n
            out.buyCost = out.buyCost + price * buy
            if tag == "snap" then out.snap = true end
        else
            out.missing = out.missing + 1
        end
        out.mats[#out.mats + 1] = { id = id, need = n, have = have, buy = buy, price = price, tag = tag,
                                    total = price and price * buy or nil }
    end
    table.sort(out.mats, function(a, b) return (a.total or 0) > (b.total or 0) end)
    out.profit = (out.missing == 0 and out.sell > 0) and (out.sell - out.cost) or nil
    out.best = out.best or 0
    out.bestProfit = (out.missing == 0 and out.best > 0) and (out.best - out.cost) or nil
    return out
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------
function FG:CalcQueueUpdate()
    if self.M and self.M.QueueRefresh then self.M.QueueRefresh() end      -- the Modern Craft Queue page shows the same queue
    local P = self.calcUI
    local Q = P and P.queue
    if not Q or not Q:IsShown() then return end
    local c = self:QueueCompute()
    Q.title:SetText(("Craft queue  |cffffffff(%d craft%s)|r"):format(#c.entries, #c.entries == 1 and "" or "s"))
    Q.empty:SetShown(#c.entries == 0)
    if #c.entries > 0 then Q.clear:Enable() else Q.clear:Disable() end

    local qOff = math.min(self.queueQOffset or 0, math.max(0, #c.entries - Q_ROWS))
    self.queueQOffset = qOff
    for i, row in ipairs(Q.rows) do
        local e = c.entries[qOff + i]
        if e then
            row.entry = e
            row.icon:SetTexture(e.icon)
            row.name:SetText(e.nameText)
            row.qty:SetText("x" .. e.e.qty)
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

    local mOff = math.min(self.queueMOffset or 0, math.max(0, #c.mats - QM_ROWS))
    self.queueMOffset = mOff
    for i, row in ipairs(Q.mats) do
        local l = c.mats[mOff + i]
        if l then
            row.line = l
            row.icon:SetTexture(self:ItemIcon(l.id))
            row.name:SetText(self:ColoredItemName(l.id))
            row.need:SetText(tostring(l.need))
            row.have:SetText((l.have >= l.need and "|cff33ff33" or "|cffffffff") .. l.have .. "|r")
            row.cost:SetText(l.total and (Money(l.total) .. (l.tag == "snap" and SNAP_MARK or "")) or (GRAY .. "?|r"))
            if l.buy > 0 then row.btn:Enable() else row.btn:Disable() end
            row:Show()
        else
            row.line = nil
            row:Hide()
        end
    end
    Q.more:SetText((#c.mats > QM_ROWS or #c.entries > Q_ROWS) and (GRAY .. "scroll with the mouse wheel for more|r") or "")

    local vals = {
        Money(c.cost) .. (c.snap and SNAP_MARK or ""),
        Money(c.buyCost),
        c.best > 0 and Money(c.best) or (GRAY .. "no sale price|r"),
        Signed(c.bestProfit),
    }
    for i, v in ipairs(vals) do Q.sumR[i]:SetText(v) end
end

function FG:BuildCalcQueueUI(calc, P)
    local Q = CreateFrame("Frame", nil, calc)
    Q:SetPoint("TOPLEFT", calc, "TOPLEFT", 0, 0)
    Q:SetPoint("BOTTOMRIGHT", calc, "BOTTOMRIGHT", 0, 0)
    Q:Hide()
    P.queue = Q

    Q.title = Q:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Q.title:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, -76)

    Q.clear = CreateFrame("Button", nil, Q, "UIPanelButtonTemplate")
    Q.clear:SetSize(90, 20)
    Q.clear:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X + PANEL_W - 90, -74)
    Q.clear:SetText("Clear queue")
    Q.clear:SetScript("OnClick", function()
        wipe(FG:QueueList())
        FG:CalcQueueUpdate()
    end)

    Q.empty = Q:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    Q.empty:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, -104)
    Q.empty:SetWidth(PANEL_W)
    Q.empty:SetJustifyH("LEFT")
    Q.empty:SetText("The queue is empty. |cffffffffClick a recipe|r on the left to add it, or use |cffffffffAdd to queue|r on the other Calculator tabs and |cffffffffright-click|r menus.")

    Q.rows = {}
    for i = 1, Q_ROWS do
        local row = CreateFrame("Frame", nil, Q)
        row:SetSize(PANEL_W, Q_ROW_H)
        row:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, -102 - (i - 1) * Q_ROW_H)
        row:EnableMouse(true)
        row:EnableMouseWheel(true)
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(170)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.qty:SetPoint("LEFT", row, "LEFT", 196, 0)
        row.qty:SetWidth(46)
        row.qty:SetJustifyH("RIGHT")
        local function Btn(text, x, fn)
            local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            b:SetSize(24, 18)
            b:SetPoint("LEFT", row, "LEFT", x, 0)
            b:SetText(text)
            b:SetScript("OnClick", function() if row.entry then fn(row.entry.e) end end)
        end
        Btn("-", 250, function(e) e.qty = math.max(1, e.qty - 1); FG:CalcQueueUpdate() end)
        Btn("+", 276, function(e) e.qty = e.qty + 1; FG:CalcQueueUpdate() end)
        Btn("x", 308, function(e)
            local q = FG:QueueList()
            for k, v in ipairs(q) do
                if v == e then table.remove(q, k); break end
            end
            FG:CalcQueueUpdate()
        end)
        row:SetScript("OnMouseWheel", function(_, delta)
            FG.queueQOffset = math.max(0, (FG.queueQOffset or 0) - delta)
            FG:CalcQueueUpdate()
        end)
        row:SetScript("OnEnter", function(s)
            if s.entry then
                if s.entry.r[4] and s.entry.r[4] > 0 then
                    ItemTooltip(s, s.entry.r[4])
                else
                    GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(s.entry.r.levelName or "Craft", 1, 1, 1)
                end
                local en = s.entry
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine("Auction House (after the cut):", en.ahNet and Money(en.ahNet) or (en.untrusted and "price not trusted" or "no price"))
                GameTooltip:AddDoubleLine("Vendor:", en.vendorNet and en.vendorNet > 0 and Money(en.vendorNet) or "-")
                GameTooltip:AddDoubleLine("Profit" .. (en.via == "vendor" and " (sold to a vendor)" or ""), Signed(en.profit))
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Q.rows[i] = row
    end

    local y0 = -102 - Q_ROWS * Q_ROW_H - 10
    local function Header(text, x, w, just)
        local fs = Q:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X + x, y0)
        fs:SetWidth(w)
        fs:SetJustifyH(just or "LEFT")
        fs:SetText(text)
    end
    Header("Shopping list", 22, 104)
    Header("Need", 128, 34, "CENTER")
    Header("Have", 164, 34, "CENTER")
    Header("Still to buy", 200, 86, "RIGHT")

    Q.mats = {}
    for i = 1, QM_ROWS do
        local row = CreateFrame("Frame", nil, Q)
        row:SetSize(PANEL_W, MAT_ROW_H)
        row:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, y0 - 16 - (i - 1) * MAT_ROW_H)
        row:EnableMouse(true)
        row:EnableMouseWheel(true)
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(104)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.need = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.need:SetPoint("LEFT", row, "LEFT", 128, 0)
        row.need:SetWidth(34)
        row.need:SetJustifyH("CENTER")
        row.have = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.have:SetPoint("LEFT", row, "LEFT", 164, 0)
        row.have:SetWidth(34)
        row.have:SetJustifyH("CENTER")
        row.cost = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.cost:SetPoint("LEFT", row, "LEFT", 200, 0)
        row.cost:SetWidth(86)
        row.cost:SetJustifyH("RIGHT")
        row.cost:SetWordWrap(false)
        local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btn:SetSize(62, 20)
        btn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        btn:SetText("Purchase")
        btn:SetScript("OnClick", function()
            local l = row.line
            if l and l.buy > 0 then FG:PurchaseItem(l.id, l.buy) end
        end)
        row.btn = btn
        row:SetScript("OnMouseWheel", function(_, delta)
            FG.queueMOffset = math.max(0, (FG.queueMOffset or 0) - delta)
            FG:CalcQueueUpdate()
        end)
        row:SetScript("OnEnter", function(s)
            local l = s.line
            if not l then return end
            ItemTooltip(s, l.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Price each:", Money(l.price))
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Q.mats[i] = row
    end
    Q.more = Q:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    Q.more:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, y0 - 16 - QM_ROWS * MAT_ROW_H - 2)

    local sepY = y0 - 16 - QM_ROWS * MAT_ROW_H - 16
    local sep = Q:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(1, 0.82, 0, 0.4)
    sep:SetSize(PANEL_W, 1)
    sep:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, sepY)
    local labels = { "Materials (full cost)", "Still to buy", "Sale value (AH or vendor)", "Projected profit" }
    Q.sumR = {}
    for i, text in ipairs(labels) do
        local y = sepY - 5 - (i - 1) * 15
        local l = Q:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X, y)
        l:SetWidth(190)
        l:SetJustifyH("LEFT")
        l:SetText(text)
        local r = Q:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r:SetPoint("TOPLEFT", Q, "TOPLEFT", PANEL_X + PANEL_W - 150, y)
        r:SetWidth(150)
        r:SetJustifyH("RIGHT")
        Q.sumR[i] = r
    end
end
