-- Capitalism!: Items tab (side tab). Every item with a saved Auction House price: a list on the left,
-- description / price / sales per day on the right. No profit maths here, just the item data.
local ADDON, FG = ...
local D = FG.Data
-- this client is retail-style: item info lives in C_Item and the old global may not exist
local GetItemInfo = FG.GetItemInfo or (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo or function() end

local GOLD = "|cffffd100"
local GRAY = "|cff9a9a9a"
local WHITE = "|cffffffff"
local ROWS, ROW_H = 16, 22
local PANEL_X, PANEL_W = 288, 354

local QUALITY_COLORS = {
    [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000",
}

-- Item names / qualities are looked up from the client at most ONCE per item and kept here. Asking the client
-- again and again for items it has not loaded yet is what made this tab lag (every request fires an event that
-- redraws the tab, which asks again).
local nameCache, qualityCache, asked = {}, {}, {}
-- names we ship with the addon: recipe items (patterns, plans...) and crates are not in D.names
local shippedNames
local function ShippedName(id)
    if not shippedNames then
        shippedNames = {}
        for itemId, name in pairs(D.recipeMarketNames or {}) do shippedNames[itemId] = name end
        for _, data in pairs(D.recipeSrc or {}) do
            if data[1] and data[1] ~= 0 and data[2] and not shippedNames[data[1]] then shippedNames[data[1]] = data[2] end
        end
    end
    return (D.names and D.names[id]) or shippedNames[id]
end

local function NameOf(id)
    local n = nameCache[id]
    if n then return n end
    n = ShippedName(id)
    local tries = asked[id] or 0
    if (not n or not qualityCache[id]) and tries < 3 then
        asked[id] = tries + 1
        local gn, _, gq = GetItemInfo(id)
        if gn then n = n or gn end
        if gq then qualityCache[id] = gq end
    end
    if n then nameCache[id] = n end
    return n
end

local SOURCE_TEXT = { own = "your scan", atr = "Auctionator" }

-- which items are crafted / which are recipe items (for the Crafted and Recipes sub tabs)
local craftedSet, recipeSet
local function BuildSets()
    if craftedSet then return end
    craftedSet, recipeSet = {}, {}
    for _, r in ipairs(D.recipes or {}) do craftedSet[r[4]] = true end
    for _, data in pairs(D.recipeSrc or {}) do
        if data[1] and data[1] ~= 0 then recipeSet[data[1]] = true end
    end
end

-- description = the tooltip text of the item, read from a hidden tooltip
local scanTip
local function Description(id)
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "CapitalismItemScanTip", UIParent, "GameTooltipTemplate")
    end
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    local ok = pcall(scanTip.SetHyperlink, scanTip, "item:" .. id)
    if not ok then return nil end
    local lines = {}
    for i = 2, scanTip:NumLines() do
        local fs = _G["CapitalismItemScanTipTextLeft" .. i]
        local t = fs and fs:GetText()
        if t and t ~= "" then lines[#lines + 1] = t end
        if #lines >= 14 then break end
    end
    if #lines == 0 then return nil end
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
function FG:ItemsBuildList()
    local v = self.currentView
    local filter = v and v.filter or "all"
    local q = (self.itemsSearch or ""):lower()
    local seen, list = {}, {}
    self.itemsMissing = 0
    local function consider(id)
        if seen[id] then return end
        seen[id] = true
        local price = self:GetPrice(id)
        if not price then return end
        if filter == "crafted" or filter == "recipes" then
            BuildSets()
            if filter == "recipes" and not recipeSet[id] then return end
            if filter == "crafted" and not craftedSet[id] then return end
        end
        local name = NameOf(id)
        if not name then
            if not nameCache[id] then self.itemsMissing = self.itemsMissing + 1 end   -- still loading
            return
        end
        if q ~= "" and not name:lower():find(q, 1, true) then return end
        list[#list + 1] = { id = id, name = name, lname = name:lower(), price = price }
    end
    for id in pairs(self.db.prices or {}) do consider(id) end    -- the items of your own scans
    table.sort(list, function(a, b) return a.lname < b.lname end)
    self.itemsList = list
end

function FG:ItemsUpdateList()
    local I = self.itemsUI
    if not I then return end
    local list = self.itemsList or {}
    FauxScrollFrame_Update(self.itemsScroll, #list, ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(self.itemsScroll)
    for i, row in ipairs(self.itemsRows) do
        local e = list[offset + i]
        if e then
            row.entry = e
            row.icon:SetTexture(self:ItemIcon(e.id))
            row.name:SetText("|c" .. (QUALITY_COLORS[qualityCache[e.id] or 1] or QUALITY_COLORS[1]) .. e.name .. "|r")
            row.price:SetText(self.FormatMoney(e.price) .. FG.TrustMark(self:PriceTrust(e.id, nil)))
            row.sel:SetShown(self.itemsSelected == e.id)
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
    if #list == 0 then
        I.noResults:SetText(next(self.db.prices or {}) == nil
            and "No items yet. Run a Full Scan (button below): every item found in the Auction House is listed here."
            or "No items match.")
    end
    I.noResults:SetShown(#list == 0)
end

---------------------------------------------------------------------------
-- The right side
---------------------------------------------------------------------------
function FG:ItemsSelect(id)
    self.itemsSelected = id
    self:ItemsUpdateList()
    self:ItemsUpdatePanel()
end

local function ValueRow(I, i, label, value)
    I.labels[i]:SetText(GOLD .. label .. "|r")
    I.values[i]:SetText(value or (GRAY .. "-|r"))
end

function FG:ItemsUpdatePanel()
    local I = self.itemsUI
    if not I then return end
    local id = self.itemsSelected
    if not id then
        I.empty:Show()
        I.detail:Hide()
        return
    end
    I.empty:Hide()
    I.detail:Show()

    local name, _, quality, ilvl, minLevel, itype, subtype, stack, _, _, sell = GetItemInfo(id)
    I.icon:SetTexture(self:ItemIcon(id))
    I.name:SetText(self:ColoredItemName(id, quality))
    local bits = {}
    if itype and itype ~= "" then bits[#bits + 1] = itype end
    if subtype and subtype ~= "" and subtype ~= itype then bits[#bits + 1] = subtype end
    if ilvl and ilvl > 1 then bits[#bits + 1] = "item level " .. ilvl end
    if minLevel and minLevel > 1 then bits[#bits + 1] = "requires level " .. minLevel end
    I.sub:SetText(GRAY .. (#bits > 0 and table.concat(bits, "  -  ") or "item " .. id) .. "|r")

    local desc = Description(id)
    I.desc:SetText(desc or (GRAY .. "Loading the item description... (hover the item once if it stays empty)|r"))

    local price, tag = self:GetPrice(id)
    local trust, listedNow = self:PriceTrust(id, nil)
    ValueRow(I, 1, "Auction price", price and (self.FormatMoney(price) .. " " .. GRAY .. "(" ..
        (SOURCE_TEXT[tag] or "?") .. ")|r" .. FG.TrustMark(trust)) or nil)
    local listed = self:ListedQuantity(id)
    ValueRow(I, 2, "Listed on the AH", listed and tostring(listed) or nil)
    local perDay, days = self:SoldPerDay(id)
    local sales
    if perDay then
        sales = FG.FormatPerDay(perDay) .. " " .. GRAY .. "per day (estimate, " ..
            (days < 1 and string.format("%d h", math.floor(days * 24 + 0.5)) or string.format("%.1f days", days)) ..
            " of scans)|r"
    elseif self:HasSalesHistory() then
        sales = GRAY .. "not enough scan history yet|r"
    else
        sales = GRAY .. "needs two Full Scans a few hours apart|r"
    end
    ValueRow(I, 3, "Sold per day", sales)
    ValueRow(I, 4, "After the AH cut", price and self.FormatMoney(math.floor(price * (1 - self.AH_CUT))) or nil)
    ValueRow(I, 5, "Vendors pay", (sell and sell > 0) and self.FormatMoney(sell) or nil)
    local vb = D.vendorBuy and D.vendorBuy[id]
    ValueRow(I, 6, "Vendors sell for", vb and self.FormatMoney(vb) or nil)

    if self.ahOpen and not self.scan then I.checkBtn:Enable() else I.checkBtn:Disable() end
end

function FG:ItemsUpdate()
    if not self.itemsUI then return end
    -- names that were still loading: retry a few times, at most once every 2 seconds, then stop
    if (self.itemsMissing or 0) > 0 and not self.itemsRetryPending and (self.itemsRetries or 0) < 4 then
        self.itemsRetryPending = true
        C_Timer.After(2, function()
            FG.itemsRetryPending = false
            FG.itemsRetries = (FG.itemsRetries or 0) + 1
            if FG.itemsFrame and FG.itemsFrame:IsShown() then
                FG:ItemsBuildList()
                FG:ItemsUpdateList()
            end
        end)
    end
    self:ItemsUpdateList()
    self:ItemsUpdatePanel()
end

function FG:ItemsShow()
    if not self.itemsFrame then return end
    self.itemsFrame:Show()
    self.itemsRetries = 0
    self:ItemsBuildList()
    self:ItemsUpdate()
end

function FG:ItemsHide()
    if self.itemsFrame then self.itemsFrame:Hide() end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
function FG:BuildItemsUI(f)
    if self.itemsFrame then return end
    local fr = CreateFrame("Frame", nil, f)
    fr:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    fr:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    fr:Hide()
    self.itemsFrame = fr
    local I = { labels = {}, values = {} }
    self.itemsUI = I

    local left = FG.CreatePanel(fr, 13, 258, 0.04, 0.07, 0.12)
    local right = FG.CreatePanel(fr, PANEL_X - 12, 648 - (PANEL_X - 12), 0.11, 0.07, 0.03)
    -- everything sits on a frame above the panels (text on a parent frame is drawn underneath them)
    local c = CreateFrame("Frame", nil, fr)
    c:SetAllPoints(fr)
    c:SetFrameLevel(math.max(left:GetFrameLevel(), right:GetFrameLevel()) + 5)

    -- search
    local sb = CreateFrame("EditBox", "CapitalismItemsSearch", c, "InputBoxTemplate")
    sb:SetSize(196, 20)
    sb:SetPoint("TOPLEFT", c, "TOPLEFT", 24, -76)
    sb:SetAutoFocus(false)
    sb:SetMaxLetters(40)
    sb.hint = sb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sb.hint:SetPoint("LEFT", sb, "LEFT", 2, 0)
    sb.hint:SetText("Search item...")
    sb:SetScript("OnTextChanged", function(s)
        FG.itemsSearch = s:GetText() or ""
        s.hint:SetShown(FG.itemsSearch == "" and not s:HasFocus())
        if FG.itemsFrame:IsShown() then
            FG:ItemsBuildList()
            local bar = _G["CapitalismItemsScrollScrollBar"]
            if bar then bar:SetValue(0) end
            FG:ItemsUpdateList()
        end
    end)
    sb:SetScript("OnEditFocusGained", function(s) s.hint:Hide() end)
    sb:SetScript("OnEditFocusLost", function(s) s.hint:SetShown(s:GetText() == "") end)
    sb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    I.search = sb

    -- list
    local scroll = CreateFrame("ScrollFrame", "CapitalismItemsScroll", c, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", c, "TOPLEFT", 18, -102)
    scroll:SetSize(222, ROWS * ROW_H)
    scroll:SetScript("OnVerticalScroll", function(s, offset)
        FauxScrollFrame_OnVerticalScroll(s, offset, ROW_H, function() FG:ItemsUpdateList() end)
    end)
    self.itemsScroll = scroll
    fr:EnableMouseWheel(true)
    fr:SetScript("OnMouseWheel", function(_, delta)
        local bar = _G["CapitalismItemsScrollScrollBar"]
        if bar then bar:SetValue(bar:GetValue() - delta * ROW_H * 3) end
    end)

    self.itemsRows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, c)
        row:SetSize(220, ROW_H)
        row:SetPoint("TOPLEFT", c, "TOPLEFT", 18, -102 - (i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(1, 0.82, 0, 0.2)
        row.sel:Hide()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(108)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.price = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.price:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.price:SetWidth(86)
        row.price:SetJustifyH("RIGHT")
        row.price:SetWordWrap(false)
        row:SetScript("OnClick", function(s, button)
            if not s.entry then return end
            if IsShiftKeyDown() then
                local _, link = GetItemInfo(s.entry.id)
                if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
                return
            end
            FG:ItemsSelect(s.entry.id)
        end)
        row:SetScript("OnEnter", function(s)
            if s.entry then
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. s.entry.id)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.itemsRows[i] = row
    end
    I.noResults = c:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    I.noResults:SetPoint("TOPLEFT", c, "TOPLEFT", 30, -140)
    I.noResults:SetWidth(210)
    I.noResults:SetJustifyH("LEFT")
    I.noResults:SetText("No items match.")
    I.noResults:Hide()

    -- right: nothing selected
    I.empty = c:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    I.empty:SetPoint("CENTER", c, "TOPLEFT", PANEL_X + PANEL_W / 2, -230)
    I.empty:SetWidth(300)
    I.empty:SetText("Pick an item on the left to see its description, Auction House price and sales per day.")

    -- right: details
    local d = CreateFrame("Frame", nil, c)
    d:SetAllPoints(c)
    d:Hide()
    I.detail = d
    I.icon = d:CreateTexture(nil, "ARTWORK")
    I.icon:SetSize(40, 40)
    I.icon:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -78)
    I.name = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    I.name:SetPoint("TOPLEFT", I.icon, "TOPRIGHT", 10, -2)
    I.name:SetWidth(PANEL_W - 60)
    I.name:SetJustifyH("LEFT")
    I.sub = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    I.sub:SetPoint("TOPLEFT", I.name, "BOTTOMLEFT", 0, -4)
    I.sub:SetWidth(PANEL_W - 60)
    I.sub:SetJustifyH("LEFT")

    local div = d:CreateTexture(nil, "ARTWORK")
    div:SetColorTexture(1, 0.82, 0, 0.35)
    div:SetSize(PANEL_W, 1)
    div:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -128)

    I.desc = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    I.desc:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -138)
    I.desc:SetWidth(PANEL_W)
    I.desc:SetJustifyH("LEFT")
    I.desc:SetJustifyV("TOP")
    I.desc:SetHeight(140)
    I.desc:SetWordWrap(true)
    I.desc:SetSpacing(2)

    local div2 = d:CreateTexture(nil, "ARTWORK")
    div2:SetColorTexture(1, 0.82, 0, 0.35)
    div2:SetSize(PANEL_W, 1)
    div2:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -288)

    for i = 1, 6 do
        local y = -298 - (i - 1) * 21
        I.labels[i] = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        I.labels[i]:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, y)
        I.values[i] = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        I.values[i]:SetPoint("TOPRIGHT", d, "TOPLEFT", PANEL_X + PANEL_W, y)
        I.values[i]:SetJustifyH("RIGHT")
    end

    local btn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    btn:SetSize(150, 22)
    btn:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -432)
    btn:SetText("Check AH price")
    btn:SetScript("OnClick", function()
        local id = FG.itemsSelected
        if id and FG.ahOpen and not FG.scan then
            FG:StartTargetedScan({ id })
        end
    end)
    btn:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Looks this item up in the Auction House and stores its current price (the Auction House must be open).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    I.checkBtn = btn
end
