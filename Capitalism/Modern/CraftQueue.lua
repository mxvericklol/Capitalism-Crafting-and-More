-- Capitalism!: Modern GUI - Craft Queue.
-- The crafts you plan to make, the full list of materials they need (what you have, what is still to buy) and what it all comes to:
-- the cost, and the profit when sold. Each craft shows the profit it makes at the Auction House, or at a vendor when a vendor pays more.
-- The queue itself (FG:QueueList / QueueAdd / QueueCompute) is in Queue.lua.
local ADDON, FG = ...
local L = FG.L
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
local D = FG.Data

---------------------------------------------------------------------------
-- Search: every craftable recipe, not only the ones the Auction House prices. The recipe list (D.recipes) and, for what it does not
-- have (enchants, cooking, smelting and other crafts without an item to sell), the leveling planner's recipes.
---------------------------------------------------------------------------
local LEVEL_PROF = {}
for _, lp in ipairs(D.levelingProfs or {}) do LEVEL_PROF[lp[1]] = lp[2] end

local function SearchIndex()
    if P.index then return P.index end
    local idx, byProduct = {}, {}
    for _, r in ipairs(D.recipes or {}) do
        local name = (D.names and D.names[r[4]]) or FG:ItemName(r[4])
        local prof = FG.PROF[r[2]]
        idx[#idx + 1] = { r = r, name = name, prof = prof and prof.name or r[2], skill = r[3], item = r[4] }
        byProduct[r[4]] = true
    end
    for key, rows in pairs(D.leveling or {}) do
        for _, row in ipairs(rows) do
            local product = row[8] or 0
            if not (product > 0 and byProduct[product]) then
                local first = row[11] and row[11][1] and row[11][1][1]
                idx[#idx + 1] = { sid = row[1], name = row[2], prof = LEVEL_PROF[key] or key, skill = row[3],
                                  item = product > 0 and product or nil, icon = first }
            end
        end
    end
    for _, e in ipairs(idx) do e.low = (e.name or ""):lower() end
    P.index = idx
    return idx
end

-- names that start with the text first, then names that have it; each by skill, then name
local function Search(text, limit)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return {} end
    local starts, has = {}, {}
    for _, e in ipairs(SearchIndex()) do
        local at = e.low:find(text, 1, true)
        if at == 1 then starts[#starts + 1] = e elseif at then has[#has + 1] = e end
    end
    local function Order(a, b)
        if a.skill ~= b.skill then return (a.skill or 0) < (b.skill or 0) end
        return a.low < b.low
    end
    table.sort(starts, Order); table.sort(has, Order)
    local out = {}
    for _, list in ipairs({ starts, has }) do
        for _, e in ipairs(list) do
            if #out >= limit then return out end
            out[#out + 1] = e
        end
    end
    return out
end

local function AddToQueue(e, qty)
    if e.r then FG:QueueAdd(e.r, qty)
    elseif e.sid then FG:QueueAddLevel(e.sid, qty); FG:Print((L["Added %dx %s to the craft queue."]):format(qty, e.name)) end
end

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
    M.Heading(p, L["Craft Queue"], L["What you plan to craft, what to buy, and what it earns."])
    P.frame = p

    -- the search: any craftable recipe, added to the queue with a click
    local sbox = M.Panel(p, "track", "border")
    sbox:SetSize(330, 28)
    sbox:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -30)                  -- clear of the window's close button
    local eb = CreateFrame("EditBox", nil, sbox)
    eb:SetPoint("TOPLEFT", 8, -3); eb:SetPoint("BOTTOMRIGHT", -8, 3)
    eb:SetFont(M.FONT, 12, "")
    eb:SetTextColor(M.RGB("text"))
    eb:SetAutoFocus(false)
    local hint = M.Text(sbox, 12, "dim")
    hint:SetPoint("LEFT", 10, 0)
    hint:SetText(L["Search any recipe to queue it..."])
    P.search = eb
    local DD_ROWS = 12
    local dd = M.Panel(p, "panel2", "gold")
    dd:SetPoint("TOPRIGHT", sbox, "BOTTOMRIGHT", 0, -2)
    dd:SetWidth(330)
    dd:SetFrameStrata("DIALOG")
    dd:Hide()
    P.dd = dd
    dd.rows = {}
    for i = 1, DD_ROWS do
        local r = CreateFrame("Button", nil, dd)
        r:SetSize(322, 22)
        r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16); r.icon:SetPoint("LEFT", 4, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.add = M.Text(r, 13, "gold", "RIGHT"); r.add:SetPoint("RIGHT", -6, 0); r.add:SetText("+")
        r.prof = M.Text(r, 10, "dim", "RIGHT"); r.prof:SetPoint("RIGHT", r.add, "LEFT", -8, 0)
        r.name = M.Text(r, 11, "text"); r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0); r.name:SetPoint("RIGHT", r.prof, "LEFT", -6, 0)
        r:SetScript("OnClick", function(s)
            if not s.e then return end
            AddToQueue(s.e, IsShiftKeyDown and IsShiftKeyDown() and 5 or 1)
        end)
        r:SetScript("OnEnter", function(s)
            local e = s.e
            if not e then return end
            if not (e.item and ItemTip(s, e.item)) then
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:AddLine(e.name, 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(e.prof, L["skill "] .. (e.skill or "?"), 1, 0.82, 0.25, 1, 1, 1)
            GameTooltip:AddLine(L["Click: add 1 to the queue.  Shift-click: add 5."], 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        dd.rows[i] = r
    end
    dd.none = M.Text(dd, 11, "dim"); dd.none:SetPoint("TOPLEFT", 10, -8); dd.none:SetText(L["No recipe by that name."])
    local function ShowResults()
        local text = eb:GetText() or ""
        hint:SetShown(text == "")
        if #text < 2 then dd:Hide() return end
        local res = Search(text, DD_ROWS)
        for i, r in ipairs(dd.rows) do
            local e = res[i]
            r.e = e
            if e then
                if e.item then
                    r.icon:SetTexture(FG:ItemIcon(e.item))
                    local nm = FG:ColoredItemName(e.item, e.r and e.r[10] or nil)
                    r.name:SetText((nm and not nm:find("Item #", 1, true)) and nm or e.name)     -- (a name the game has not loaded yet)
                else
                    r.icon:SetTexture(FG:ItemIcon(e.icon or 0))
                    r.name:SetText(e.name)
                end
                r.prof:SetText(("%s %d"):format(e.prof, e.skill or 0))
                r:Show()
            else
                r:Hide()
            end
        end
        dd.none:SetShown(#res == 0)
        dd:SetHeight(math.max(1, #res) * 22 + 8)
        dd:Show()
    end
    P.ShowResults = ShowResults
    eb:SetScript("OnTextChanged", function() ShowResults() end)
    eb:SetScript("OnEscapePressed", function(s) s:SetText(""); s:ClearFocus(); dd:Hide() end)
    eb:SetScript("OnEnterPressed", function(s)
        local first = dd:IsShown() and dd.rows[1].e
        if first then AddToQueue(first, 1) end
        s:ClearFocus()
    end)
    eb:SetScript("OnEditFocusGained", function() sbox:SetBackdropBorderColor(M.RGB("gold")); ShowResults() end)
    eb:SetScript("OnEditFocusLost", function()
        sbox:SetBackdropBorderColor(M.RGB("border"))
        C_Timer.After(0.15, function() if not dd:IsMouseOver() then dd:Hide() end end)
    end)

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
    P.clear = M.Button(p, L["Clear queue"], 92, 20)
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
                GameTooltip:AddLine(e.r.levelName or L["Craft"], 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["Crafts / items made:"], e.crafts .. " / " .. e.made, 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine(L["Materials:"], Money(e.cost), 0.7, 0.7, 0.7)
            GameTooltip:AddDoubleLine(L["Auction House (after the cut):"], e.ahNet and Money(e.ahNet) or (e.untrusted and L["|cffff8040price not trusted|r"] or L["|cff8890a0no price|r"]), 0.7, 0.7, 0.7)
            GameTooltip:AddDoubleLine(L["Vendor:"], e.vendorNet > 0 and Money(e.vendorNet) or L["|cff8890a0-|r"], 0.7, 0.7, 0.7)
            GameTooltip:AddDoubleLine(L["Profit:"], ProfitText(e), 0.7, 0.7, 0.7)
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
    P.empty:SetText(L["Nothing queued yet.\nSearch any recipe above, right-click one in the Economy lists, or use Queue this step in Professions."])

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
    Head(L["TO BUY"], 206, 70, "RIGHT")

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
        r.buy = M.Button(r, L["Buy"], 44, 18)
        r.buy:SetPoint("LEFT", 282, 0)
        r.buy.tip = L["Search this item on the Auction House with the amount filled in. You make the final click."]
        r.buy:SetScript("OnClick", function()
            local l = r.line
            if l and l.buy > 0 then FG:PurchaseItem(l.id, l.buy) end
        end)
        r:SetScript("OnEnter", function(s)
            local l = s.line
            if not l then return end
            ItemTip(s, l.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["Price each:"], l.price and (Money(l.price) .. (l.tag == "vendor" and L["  |cff6fa8ff(vendor)|r"] or "")) or L["|cff8890a0no price|r"], 0.7, 0.7, 0.7)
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
        r.cost:SetText(l.buy > 0 and (l.total and FG.FormatMoneyShort(l.total) or L["|cff8890a0?|r"]) or L["|cff4dd08a-|r"])
        r.buy:SetShown(l.buy > 0)
    end)
    P.matList:SetPoint("TOPLEFT", p, "TOPLEFT", rx, ly - 22)
    local top, bottom = ly + 8, ly - 22 - ROWS * ROW_H - 6
    M.Backing(p, lx - 8, top, LW + 10, top - bottom)
    M.Backing(p, rx - 6, top, RW + 14, top - bottom)

    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 12)

    function P.Refresh()
        local c = FG:QueueCompute()
        P.computed = c
        P.qTitle:SetText((L["QUEUED CRAFTS  (%d)"]):format(#c.entries))
        P.mTitle:SetText((L["MATERIALS  (%d)"]):format(#c.mats))
        P.clear:SetEnabled(#c.entries > 0)
        P.empty:SetShown(#c.entries == 0)
        P.queueList:SetData(c.entries, true)
        P.matList:SetData(c.mats, true)
        P.tiles[1].value:SetText(Money(c.cost))
        P.tiles[2].value:SetText(Money(c.buyCost))
        P.tiles[3].value:SetText(c.best > 0 and Money(c.best) or L["|cff8890a0none|r"])
        P.tiles[4].value:SetText(Signed(c.bestProfit))
        local note = ""
        if c.missing > 0 then note = ("   |   %d material%s without a price: the totals leave them out"):format(c.missing, c.missing == 1 and "" or "s") end
        P.status:SetText(L["Prices: "] .. FG:SourceDescription() .. note)
    end

    local obj = {}
    function obj:Refresh() P.Refresh() end
    return obj
end, 4)
