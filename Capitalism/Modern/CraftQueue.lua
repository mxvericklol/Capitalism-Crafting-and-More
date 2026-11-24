-- Capitalism!: Modern GUI - Craft Queue.
-- The crafts you plan to make, the full list of materials they need (what you have, what is still to buy) and what it all comes to:
-- the cost, and the profit when sold. Each craft shows the profit it makes at the Auction House, or at a vendor when a vendor pays more.
-- The queue itself (FG:QueueList / QueueAdd / QueueCompute) is the one of the Classic window (Queue.lua): both windows show the same list.
local ADDON, FG = ...
local M = FG.M

local ROWS, ROW_H = 14, 26
local LW, RW = 404, 366                -- widths of the two lists

local function Money(c)
    if c == nil then return "|cff8890a0?|r" end
    return FG.FormatMoney(c)
end

local function Signed(c)
    if c == nil then return "|cff8890a0?|r" end
    return (c >= 0 and "|cff4dd08a" or "|cffed5c54") .. (c > 0 and "+" or "") .. FG.FormatMoney(c, true) .. "|r"
end

local function ItemTip(owner, id)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = false
    if id and id > 0 and GameTooltip.SetItemByID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, id) end
    if not ok and id and id > 0 then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) end
    return ok
end

local P = {}

-- the profit of one craft: the sign, the amount, and where it is sold when that is not the Auction House
local function ProfitText(e)
    if e.profit == nil then
        if e.cost == nil then return "|cff8890a0no price for a material|r" end
        return "|cff8890a0no sale price|r"
    end
    local tag = e.via == "vendor" and " |cff6fa8ffvendor|r" or ""
    return Signed(e.profit) .. tag
end

function M.QueueRefresh()
    if not (P.frame and P.frame:IsVisible()) then return end
    P.Refresh()
end

function M.QueueOpen()
    if M.Show then M.Show("queue") end
end

M.AddPage("queue", "Craft Queue", M.ICON.cart, function(p)
    M.Heading(p, "Craft Queue", "The crafts you plan to make, everything to buy for them, and what they earn.")
    P.frame = p

    -- the summary: four tiles
    local tiles = {
        { "Materials (full cost)", "Everything the crafts use, at today's prices" },
        { "Still to buy", "What the crafts need that you do not have in your bags and bank" },
        { "Sale value", "What the crafts sell for: the Auction House (after its cut), or a vendor when a vendor pays more" },
        { "Projected profit", "Sale value minus the full cost of the materials" },
    }
    P.tiles = {}
    local tw = (LW + RW + 12 - 3 * 8) / 4
    for i, t in ipairs(tiles) do
        local b = M.Panel(p, "panel", "border")
        b:SetSize(tw, 46)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (tw + 8), -88)
        b.label = M.Text(b, 10, "mute")
        b.label:SetPoint("TOPLEFT", 10, -8)
        b.label:SetText(t[1]:upper())
        b.value = M.Text(b, 15, "text")
        b.value:SetPoint("BOTTOMLEFT", 10, 7)
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(s) GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(t[2], 1, 1, 1, true); GameTooltip:Show() end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        P.tiles[i] = b
    end

    ---------------------------------------------------------------- the queue (left)
    local lx, ly = 28, -150
    P.qTitle = M.Text(p, 11, "gold")
    P.qTitle:SetPoint("TOPLEFT", p, "TOPLEFT", lx, ly)
    P.clear = M.Button(p, "Clear queue", 92, 20)
    P.clear:SetPoint("TOPLEFT", p, "TOPLEFT", lx + LW - 92 - 10, ly + 4)
    P.clear:SetScript("OnClick", function() wipe(FG:QueueList()); FG:CalcQueueUpdate() end)

    P.queueList = M.List(p, LW, ROWS * ROW_H, ROW_H, function(list)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, 0.04)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 11, "text")
        r.name:SetPoint("LEFT", 28, 0); r.name:SetWidth(118)
        r.qty = M.Text(r, 12, "gold", "CENTER")
        r.qty:SetPoint("LEFT", 150, 0); r.qty:SetWidth(30)
        local function Small(text, x, fn, tip)
            local b = M.Button(r, text, 18, 18)
            b:SetPoint("LEFT", x, 0)
            b.tip = tip
            b:SetScript("OnClick", function() if r.entry then fn(r.entry.e, r.entry.r) end end)
            return b
        end
        Small("-", 182, function(e) e.qty = math.max(1, e.qty - 1); FG:CalcQueueUpdate() end, "One less")
        Small("+", 202, function(e) e.qty = e.qty + 1; FG:CalcQueueUpdate() end, "One more")
        r.profit = M.Text(r, 11, "text", "RIGHT")
        r.profit:SetPoint("LEFT", 224, 0); r.profit:SetWidth(132)
        r.remove = Small("x", 360, function(e)
            local q = FG:QueueList()
            for k, v in ipairs(q) do
                if v == e then table.remove(q, k); break end
            end
            FG:CalcQueueUpdate()
        end, "Take out of the queue")
        r:SetScript("OnEnter", function(s)
            local e = s.entry
            if not e then return end
            if not ItemTip(s, e.r[4]) then
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:AddLine(e.r.levelName or "Craft", 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Crafts / items made:", e.crafts .. " / " .. e.made, 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine("Materials:", Money(e.cost), 0.7, 0.7, 0.7)
            GameTooltip:AddDoubleLine("Auction House (after the cut):", e.ahNet and Money(e.ahNet) or (e.untrusted and "|cffff8040price not trusted|r" or "|cff8890a0no price|r"), 0.7, 0.7, 0.7)
            GameTooltip:AddDoubleLine("Vendor:", e.vendorNet > 0 and Money(e.vendorNet) or "|cff8890a0-|r", 0.7, 0.7, 0.7)
            GameTooltip:AddDoubleLine("Profit:", ProfitText(e), 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, e)
        r.entry = e
        r.icon:SetTexture(e.icon)
        r.name:SetText(e.nameText)
        r.qty:SetText("x" .. e.e.qty)
        r.profit:SetText(ProfitText(e))
    end)
    P.queueList:SetPoint("TOPLEFT", p, "TOPLEFT", lx, ly - 22)

    P.empty = M.Text(p, 12, "mute", "CENTER")
    P.empty:SetPoint("CENTER", P.queueList, "CENTER", 0, 20)
    P.empty:SetWidth(LW - 40); P.empty:SetWordWrap(true)
    P.empty:SetText("Nothing queued yet.\nRight-click a recipe in the Economy lists, or use Queue this step in Professions, to add it here.")

    ---------------------------------------------------------------- the materials (right)
    local rx = lx + LW + 12
    P.mTitle = M.Text(p, 11, "gold")
    P.mTitle:SetPoint("TOPLEFT", p, "TOPLEFT", rx, ly)
    local function Head(text, x, w, just)
        local fs = M.Text(p, 10, "mute", just)
        fs:SetPoint("TOPLEFT", p, "TOPLEFT", rx + x, ly - 4)
        fs:SetWidth(w)
        fs:SetText(text)
    end
    Head("NEED", 136, 34, "CENTER")
    Head("HAVE", 170, 34, "CENTER")
    Head("TO BUY", 206, 70, "RIGHT")

    P.matList = M.List(p, RW, ROWS * ROW_H, ROW_H, function(list)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, 0.04)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 11, "text")
        r.name:SetPoint("LEFT", 28, 0); r.name:SetWidth(106)
        r.need = M.Text(r, 11, "text", "CENTER")
        r.need:SetPoint("LEFT", 136, 0); r.need:SetWidth(34)
        r.have = M.Text(r, 11, "text", "CENTER")
        r.have:SetPoint("LEFT", 170, 0); r.have:SetWidth(34)
        r.cost = M.Text(r, 11, "text", "RIGHT")
        r.cost:SetPoint("LEFT", 206, 0); r.cost:SetWidth(70)
        r.buy = M.Button(r, "Buy", 44, 18)
        r.buy:SetPoint("LEFT", 282, 0)
        r.buy.tip = "Search this item on the Auction House with the amount filled in. You make the final click."
        r.buy:SetScript("OnClick", function()
            local l = r.line
            if l and l.buy > 0 then FG:PurchaseItem(l.id, l.buy) end
        end)
        r:SetScript("OnEnter", function(s)
            local l = s.line
            if not l then return end
            ItemTip(s, l.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Price each:", l.price and (Money(l.price) .. (l.tag == "vendor" and "  |cff6fa8ff(vendor)|r" or "")) or "|cff8890a0no price|r", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, l)
        r.line = l
        r.icon:SetTexture(FG:ItemIcon(l.id))
        r.name:SetText(FG:ColoredItemName(l.id))
        r.need:SetText(tostring(l.need))
        r.have:SetText((l.have >= l.need and "|cff4dd08a" or "|cffe8e6dc") .. l.have .. "|r")
        r.cost:SetText(l.buy > 0 and (l.total and Money(l.total) or "|cff8890a0?|r") or "|cff4dd08a-|r")
        r.buy:SetShown(l.buy > 0)
    end)
    P.matList:SetPoint("TOPLEFT", p, "TOPLEFT", rx, ly - 22)

    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 12)

    function P.Refresh()
        local c = FG:QueueCompute()
        P.computed = c
        P.qTitle:SetText(("QUEUED CRAFTS  (%d)"):format(#c.entries))
        P.mTitle:SetText(("MATERIALS  (%d)"):format(#c.mats))
        P.clear:SetEnabled(#c.entries > 0)
        P.empty:SetShown(#c.entries == 0)
        P.queueList:SetData(c.entries, true)
        P.matList:SetData(c.mats, true)
        P.tiles[1].value:SetText(Money(c.cost))
        P.tiles[2].value:SetText(Money(c.buyCost))
        P.tiles[3].value:SetText(c.best > 0 and Money(c.best) or "|cff8890a0none|r")
        P.tiles[4].value:SetText(Signed(c.bestProfit))
        local note = ""
        if c.missing > 0 then note = ("   |   %d material%s without a price: the totals leave them out"):format(c.missing, c.missing == 1 and "" or "s") end
        P.status:SetText("Prices: " .. FG:SourceDescription() .. note)
    end

    local obj = {}
    function obj:Refresh() P.Refresh() end
    return obj
end, 4)
