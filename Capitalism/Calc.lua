-- Capitalism!: Calculator tab (shopping list), "Purchase" button and the right-click menu
local ADDON, FG = ...
local D = FG.Data

local LIST_ROWS, LIST_ROW_H = 16, 22
local MAT_ROWS, MAT_ROW_H = 8, 21
local PANEL_X, PANEL_W = 288, 354
local GRAY = "|cff888888"

-- Solid bordered panel used behind every tab's content (sits below the window's widgets)
function FG.CreatePanel(parent, x, w, r, g, b)
    local pnl = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    pnl:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -68)
    pnl:SetSize(w, 398)
    pnl:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    pnl:SetBackdropColor(r, g, b, 0.95)
    pnl:SetBackdropBorderColor(1, 0.82, 0, 0.9)
    return pnl
end
local SNAP_MARK = "|cffff8040*|r"

local function Money(c)
    if c == nil then return GRAY .. "?|r" end
    return FG.FormatMoney(c)
end

local function Signed(c)
    if c == nil then return GRAY .. "?|r" end
    local color = c >= 0 and "|cff33ff33" or "|cffff4040"
    return color .. FG.FormatMoney(c, true) .. "|r"
end

local function BuildIndex()
    if FG.recipeIndex then return end
    FG.recipeIndex = {}
    for _, r in ipairs(D.recipes) do FG.recipeIndex[r[1]] = r end
end

local function ProfName(code)
    local p = FG.PROF[code]
    return p and p.name or code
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
    if not ok then
        ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id)
    end
    if not ok then GameTooltip:AddLine(FG:ItemName(id), 1, 1, 1) end
end

---------------------------------------------------------------------------
-- View definition used by the tab / sub tab machinery in UI.lua
---------------------------------------------------------------------------
function FG.CalcView(profCode, queue)
    return {
        key = "calc_" .. (queue and "QUEUE" or (profCode or "ALL")),
        calc = true,
        calcQueue = queue and true or false,
        calcProf = profCode,
        cols = {},
        checks = {},
        items = function() return FG:CalcItemIds() end,
    }
end

---------------------------------------------------------------------------
-- Maths
---------------------------------------------------------------------------
function FG:CalcSelected()
    BuildIndex()
    local c = self.db.calc
    return c and c.recipe and self.recipeIndex[c.recipe] or nil
end

function FG:CalcItemIds()
    local r = self:CalcSelected()
    local ids = {}
    if r then
        ids[#ids + 1] = r[4]
        for _, g in ipairs(r[11]) do ids[#ids + 1] = g[1] end
    end
    return ids
end

function FG:CalcCompute()
    local r = self:CalcSelected()
    if not r then return nil end
    local qty = math.max(1, math.floor(tonumber(self.db.calc.qty) or 1))
    local yield = (r[5] and r[5] > 0) and r[5] or 1
    local crafts = math.ceil(qty / yield)
    local made = crafts * yield
    local lines, cost, buyCost, missing, snap = {}, 0, 0, 0, false
    for i, g in ipairs(r[11]) do
        local need = g[2] * crafts
        local have = ItemCount(g[1])
        local buy = math.max(need - have, 0)
        local price, tag = self:ReagentPrice(g[1])
        if price then
            cost = cost + price * need
            buyCost = buyCost + price * buy
            if tag == "snap" then snap = true end
        else
            missing = missing + 1
        end
        lines[i] = { id = g[1], need = need, have = have, buy = buy, price = price, tag = tag,
                     total = price and price * buy or nil }
    end
    local ahUnit, ahTag = self:GetPrice(r[4])
    local sell, profit, trust
    local vendor = self:VendorSellPrice(r[4], r[6]) * made
    if ahUnit then
        if ahTag == "snap" then snap = true end
        trust = self:PriceTrust(r[4], cost / math.max(made, 1))
        sell = trust and vendor or ahUnit * made * (1 - self.AH_CUT)      -- a parked or manipulated price is not what it sells for
        if missing == 0 then profit = sell - cost end
    end
    return {
        r = r, qty = qty, crafts = crafts, made = made, lines = lines,
        cost = cost, buyCost = buyCost, missing = missing, snap = snap,
        sell = sell, profit = profit, vendor = vendor, trust = trust, listed = ahUnit and self:ListedQuantity(r[4]) or nil,
        vprofit = (missing == 0) and (vendor - cost) or nil,
    }
end

---------------------------------------------------------------------------
-- Recipe list (left side)
---------------------------------------------------------------------------
function FG:CalcBuildList()
    BuildIndex()
    local q = (self.calcSearch or ""):lower()
    local prof = self.calcProf
    local list = {}
    for _, r in ipairs(D.recipes) do
        if not prof or r[2] == prof then
            local name = D.names[r[4]] or ("item:" .. r[4])
            if q == "" or name:lower():find(q, 1, true) then
                list[#list + 1] = { r = r, name = name }
            end
        end
    end
    table.sort(list, function(a, b)
        if a.name == b.name then return a.r[1] < b.r[1] end
        return a.name < b.name
    end)
    self.calcList = list
end

function FG:CalcSelect(r)
    self.db.calc = self.db.calc or { qty = 1 }
    if self.currentView and self.currentView.calcQueue then
        self:QueueAdd(r, 1)          -- on the Queue tab a click adds the recipe to the queue
        return
    end
    self.db.calc.recipe = r[1]
    self:CalcUpdate()
end

function FG:CalcUpdateList()
    local scroll = self.calcScroll
    if not scroll then return end
    local list = self.calcList or {}
    FauxScrollFrame_Update(scroll, #list, LIST_ROWS, LIST_ROW_H)
    local offset = FauxScrollFrame_GetOffset(scroll)
    local sel = self.db.calc and self.db.calc.recipe
    for i, row in ipairs(self.calcRows) do
        local e = list[offset + i]
        if e then
            local r = e.r
            row.entry = e
            row.icon:SetTexture(self:ItemIcon(r[4]))
            row.name:SetText(self:ColoredItemName(r[4], r[10]))
            row.skill:SetText(r[2] .. " " .. r[3])
            row.sel:SetShown(r[1] == sel)
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
    self.calcUI.noResults:SetShown(#list == 0)
end

function FG:CalcScrollToSelected()
    local sel = self.db.calc and self.db.calc.recipe
    if not sel or not self.calcList then return end
    for i, e in ipairs(self.calcList) do
        if e.r[1] == sel then
            local bar = _G["CapitalismCalcScrollScrollBar"]
            if bar then bar:SetValue(math.max(0, i - 4) * LIST_ROW_H) end
            return
        end
    end
end

---------------------------------------------------------------------------
-- Shopping list (right side)
---------------------------------------------------------------------------
function FG:CalcUpdatePanel(typing)
    local P = self.calcUI
    if not P then return end
    if self.currentView and self.currentView.calcQueue then
        self:CalcQueueUpdate()
        return
    end
    local c = self:CalcCompute()
    if not c then
        P.detail:Hide()
        P.empty:Show()
        return
    end
    P.empty:Hide()
    P.detail:Show()
    local r = c.r
    P.selIcon:SetTexture(self:ItemIcon(r[4]))
    P.selName:SetText(self:ColoredItemName(r[4], r[10]))
    P.selInfo:SetText(string.format("%s  |  skill %d%s", ProfName(r[2]), r[3],
        r[5] > 1 and ("  |  makes " .. r[5] .. " per craft") or ""))
    if not typing then P.qty:SetText(tostring(c.qty)) end

    local craftText = string.format("Crafts needed: |cffffffff%d|r   (%d item%s)", c.crafts, c.made, c.made == 1 and "" or "s")
    if c.missing > 0 then
        craftText = craftText .. "   |cffff4040" .. c.missing .. " material price(s) unknown: run a scan|r"
    end
    P.crafts:SetText(craftText)

    for i, row in ipairs(P.mats) do
        local l = c.lines[i]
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

    local vals = {
        Money(c.cost) .. (c.snap and SNAP_MARK or ""),
        Money(c.buyCost),
        c.sell and Money(c.sell) or (GRAY .. "no AH price|r"),
        Signed(c.profit),
        Money(c.vendor),
        Signed(c.vprofit),
    }
    for i, v in ipairs(vals) do P.sumR[i]:SetText(v) end
end

function FG:CalcUpdate()
    if not self.calcUI then return end
    self:CalcUpdateList()
    self:CalcUpdatePanel()
end

function FG:CalcLayout(v)
    self.db.calc = self.db.calc or { qty = 1 }
    self.calcProf = v.calcProf
    self.calcFrame:Show()
    if self.calcUI and self.calcUI.queue then self.calcUI.queue:SetShown(v.calcQueue and true or false) end
    if v.calcQueue then
        self.calcUI.detail:Hide()
        self.calcUI.empty:Hide()
    end
    self:CalcBuildList()
end

function FG:CalcHide()
    if self.calcFrame then self.calcFrame:Hide() end
end

---------------------------------------------------------------------------
-- Go to Calculator (used by the right-click menu)
---------------------------------------------------------------------------
function FG:GoToCalculator(r)
    self:EnsureUI()
    self.db.calc = self.db.calc or { qty = 1 }
    self.db.calc.recipe = r[1]
    local idx
    for i, t in ipairs(FG.Tabs) do if t.calc then idx = i end end
    if not idx then return end
    self.db.ui.sub[idx] = 1                       -- "All" so the recipe is always in the list
    self.calcUI.search:SetText("")
    self.frame:Show()
    self:SelectTab(idx)
    self:CalcScrollToSelected()
end

-- Generic right-click menu: items = { {text = "...", func = function() end}, ... }
function FG:ShowMenu(owner, title, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        local ok = pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
            root:CreateTitle(title)
            for _, it in ipairs(items) do root:CreateButton(it.text, it.func) end
        end)
        if ok then return end
    end
    if UIDropDownMenu_Initialize and ToggleDropDownMenu and UIDropDownMenu_CreateInfo then
        if not FG.menuFrame then
            FG.menuFrame = CreateFrame("Frame", "CapitalismContextMenu", UIParent, "UIDropDownMenuTemplate")
        end
        UIDropDownMenu_Initialize(FG.menuFrame, function(_, level)
            local info = UIDropDownMenu_CreateInfo()
            info.text = title
            info.isTitle = true
            info.notCheckable = true
            UIDropDownMenu_AddButton(info, level)
            for _, it in ipairs(items) do
                info = UIDropDownMenu_CreateInfo()
                info.text = it.text
                info.notCheckable = true
                info.func = it.func
                UIDropDownMenu_AddButton(info, level)
            end
        end, "MENU")
        ToggleDropDownMenu(1, nil, FG.menuFrame, "cursor", 0, 0)
        return
    end
    if items[1] then items[1].func() end   -- no menu API available: run the first action
end

-- Called by the list rows in every tab (right-click)
function FG:ShowRowMenu(owner, e)
    if not e then return end
    if e.r and e.r[11] then
        local r = e.r
        local M = self.M
        if M and M.frame and M.frame:IsShown() and M.pages and M.pages.queue then
            -- in the Modern window the queue is the Craft Queue page
            self:ShowMenu(owner, D.names[r[4]] or "Recipe", {
                { text = "Add to Craft Queue and open it", func = function() FG:QueueAdd(r, 1); M.Show("queue") end },
                { text = "Add to Craft Queue", func = function() FG:QueueAdd(r, 1) end },
                { text = "Show Recipe Location", func = function() FG:ShowRecipeLocation(r) end },
            })
            return
        end
        self:ShowMenu(owner, D.names[r[4]] or "Recipe", {
            { text = "Go to Calculator", func = function() FG:GoToCalculator(r) end },
            { text = "Add to craft queue", func = function() FG:QueueAdd(r, 1) end },
            { text = "Show Recipe Location", func = function() FG:ShowRecipeLocation(r) end },
        })
        return
    end
    if e.zoneName and e.zoneName ~= "" then
        self:ShowMenu(owner, e.title or "Location", {
            { text = "Show on map: " .. e.zoneName, func = function() FG:ShowZoneNameOnMap(e.zoneName, e.title) end },
        })
        return
    end
    local zones, title
    if e.m then zones, title = e.m[4], e.m[1]
    elseif e.zones then zones, title = e.zones, e.title or FG:ItemName(e.id) end
    if zones and #zones > 0 then
        local items = {}
        if e.npcId then
            items[#items + 1] = { text = "Take me there", func = function()
                if not FG:ShowNPC(e.npcId, e.trainer or title) then FG:ShowZonesOnMap(zones, title) end
            end }
        end
        for i, z in ipairs(zones) do
            if i > 12 then break end
            items[#items + 1] = {
                text = "Show on map: " .. FG:ZoneName(z),
                func = function() FG:ShowZonesOnMap({ z }, title) end,
            }
        end
        self:ShowMenu(owner, title or "Location", items)
    end
end

---------------------------------------------------------------------------
-- Purchase: search the item in the Auction House, open its page and type the
-- quantity. It never buys anything; the final click is always the player's.
-- (Same route Blizzard's own UI takes: search bar -> browse result row ->
-- commodity page -> quantity selection.)
---------------------------------------------------------------------------
local function FindBrowseResult(id)
    if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return nil end
    local ok, all = pcall(C_AuctionHouse.GetBrowseResults)
    if not ok or type(all) ~= "table" then return nil end
    for _, r in ipairs(all) do
        if r.itemKey and r.itemKey.itemID == id then return r end
    end
    return nil
end

-- Types the quantity on the commodity page once its prices are in. Returns true when done,
-- false to keep waiting, nil when the page that opened is not a commodity page.
local function ApplyQuantity(id, qty)
    local ah = AuctionHouseFrame
    local buy = ah and ah.CommoditiesBuyFrame
    local display = buy and buy.BuyDisplay
    if not (display and display:IsVisible()) then return false end
    if display.GetItemID and display:GetItemID() ~= id then return false end
    local key = C_AuctionHouse.MakeItemKey(id)
    if not (display.resultsLoaded and C_AuctionHouse.HasSearchResults(key)) then return false end
    -- Blizzard's own path: it caps the amount at what is for sale and prices it
    local ev = AuctionHouseFrameMixin and AuctionHouseFrameMixin.Event
        and AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged
    if ev and ah.TriggerEvent and pcall(ah.TriggerEvent, ah, ev, qty) then return true end
    local qi = display.QuantityInput
    if qi then
        if qi.SetQuantity and pcall(qi.SetQuantity, qi, qty) then return true end
        if qi.InputBox then
            qi.InputBox:SetText(tostring(qty))
            local h = qi.InputBox:GetScript("OnTextChanged")
            if h then pcall(h, qi.InputBox, true) end
            return true
        end
    end
    return false
end

function FG:PurchaseItem(id, qty)
    if not self.ahOpen then self:Print("Open the Auction House first."); return end
    qty = math.max(1, math.floor(qty or 1))
    local name = self:ItemName(id)
    local ah = AuctionHouseFrame
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end

    if not ah then
        -- Classic style Auction House
        pcall(function()
            if AuctionFrameTab1 then AuctionFrameTab1:Click() end
            if BrowseName then BrowseName:SetText(name) end
            if AuctionFrameBrowse_Search then AuctionFrameBrowse_Search() end
        end)
        self:Print(("Searching the Auction House for %s. You need %d: pick a listing and buy it yourself."):format(name, qty))
        return
    end

    -- 1) Buy tab, 2) search by name
    local ok = pcall(function()
        if ah.GetDisplayMode and ah.SetDisplayMode and AuctionHouseFrameDisplayMode
           and ah:GetDisplayMode() ~= AuctionHouseFrameDisplayMode.Buy then
            ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
        end
        ah.SearchBar:SetSearchText(name)
        ah.SearchBar:StartSearch()
    end)
    if not ok then
        self:Print("Could not drive the Auction House search; search for " .. name .. " by hand (need " .. qty .. ").")
        return
    end

    local token = (self.purchaseToken or 0) + 1
    self.purchaseToken = token
    local started = GetTime()
    local selected = false
    local pendingMsg = ("Opening %s with quantity %d..."):format(name, qty)
    self:Print(pendingMsg)

    local function Step()
        if FG.purchaseToken ~= token or not FG.ahOpen then return end
        local elapsed = GetTime() - started
        if not selected then
            -- 3) wait for the search results, then open the item's page like a row click would
            local row = FindBrowseResult(id)
            if row then
                local sel = pcall(function() ah:SelectBrowseResult(row) end)
                if sel then
                    selected = true
                    started = GetTime()
                    return C_Timer.After(0.25, Step)
                end
            end
            if elapsed > 10 then
                FG:Print(("%s is not listed on the Auction House right now (or the search was slow). The search is open; nothing was bought."):format(name))
                return
            end
        else
            -- 4) type the quantity once the page has its prices
            if ApplyQuantity(id, qty) then
                FG:Print(("%s is open with quantity %d. Check the price, then click Buy yourself."):format(name, qty))
                return
            end
            if elapsed > 8 then
                -- non-commodity items have no quantity box; commodity pages that never answered need a manual entry
                FG:Print(("%s is open. Set the quantity (%d) yourself if it is not filled in, then click Buy."):format(name, qty))
                return
            end
        end
        C_Timer.After(0.25, Step)
    end
    C_Timer.After(0.4, Step)
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
function FG:BuildCalcUI(f)
    if self.calcFrame then return end
    self.db.calc = self.db.calc or { qty = 1 }

    local calc = CreateFrame("Frame", nil, f)
    calc:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    calc:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    calc:Hide()
    self.calcFrame = calc
    local P = {}
    self.calcUI = P

    -- two clearly separated panels: recipe picker (left, cool blue-grey) and shopping list (right, warm)
    FG.CreatePanel(calc, 13, 258, 0.04, 0.07, 0.12)
    FG.CreatePanel(calc, PANEL_X - 12, 648 - (PANEL_X - 12), 0.11, 0.07, 0.03)

    -- search box
    local sb = CreateFrame("EditBox", "CapitalismCalcSearch", calc, "InputBoxTemplate")
    sb:SetSize(196, 20)
    sb:SetPoint("TOPLEFT", calc, "TOPLEFT", 24, -76)
    sb:SetAutoFocus(false)
    sb:SetMaxLetters(40)
    sb.hint = sb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sb.hint:SetPoint("LEFT", sb, "LEFT", 2, 0)
    sb.hint:SetText("Search recipe...")
    sb:SetScript("OnTextChanged", function(s)
        FG.calcSearch = s:GetText() or ""
        s.hint:SetShown(FG.calcSearch == "" and not s:HasFocus())
        if FG.calcFrame:IsShown() then
            FG:CalcBuildList()
            local bar = _G["CapitalismCalcScrollScrollBar"]
            if bar then bar:SetValue(0) end
            FG:CalcUpdateList()
        end
    end)
    sb:SetScript("OnEditFocusGained", function(s) s.hint:Hide() end)
    sb:SetScript("OnEditFocusLost", function(s) s.hint:SetShown(s:GetText() == "") end)
    sb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    P.search = sb

    -- recipe list
    local scroll = CreateFrame("ScrollFrame", "CapitalismCalcScroll", calc, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", calc, "TOPLEFT", 18, -102)
    scroll:SetSize(222, LIST_ROWS * LIST_ROW_H)
    scroll:SetScript("OnVerticalScroll", function(s, offset)
        FauxScrollFrame_OnVerticalScroll(s, offset, LIST_ROW_H, function() FG:CalcUpdateList() end)
    end)
    self.calcScroll = scroll

    self.calcRows = {}
    for i = 1, LIST_ROWS do
        local row = CreateFrame("Button", nil, calc)
        row:SetSize(220, LIST_ROW_H)
        row:SetPoint("TOPLEFT", calc, "TOPLEFT", 18, -102 - (i - 1) * LIST_ROW_H)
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
        row.name:SetWidth(140)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.skill = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.skill:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.skill:SetWidth(54)
        row.skill:SetJustifyH("RIGHT")
        row:SetScript("OnClick", function(s)
            if s.entry then FG:CalcSelect(s.entry.r) end
        end)
        row:SetScript("OnEnter", function(s)
            if s.entry then
                ItemTooltip(s, s.entry.r[4])
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(ProfName(s.entry.r[2]) .. " - skill " .. s.entry.r[3], 0.8, 0.8, 0.8)
                GameTooltip:AddLine("Click to calculate", 0.5, 1, 0.5)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.calcRows[i] = row
    end
    P.noResults = calc:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    P.noResults:SetPoint("TOPLEFT", calc, "TOPLEFT", 30, -140)
    P.noResults:SetText("No recipes match.")
    P.noResults:Hide()

    -- right side: nothing selected
    P.empty = calc:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    P.empty:SetPoint("CENTER", calc, "TOPLEFT", PANEL_X + PANEL_W / 2, -230)
    P.empty:SetWidth(300)
    P.empty:SetText("Pick a recipe on the left, or right-click a recipe in another tab and choose |cffffffffGo to Calculator|r.")

    -- right side: details
    local d = CreateFrame("Frame", nil, calc)
    d:SetPoint("TOPLEFT", calc, "TOPLEFT", 0, 0)
    d:SetPoint("BOTTOMRIGHT", calc, "BOTTOMRIGHT", 0, 0)
    d:Hide()
    P.detail = d

    P.selIcon = d:CreateTexture(nil, "ARTWORK")
    P.selIcon:SetSize(32, 32)
    P.selIcon:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -76)
    P.selName = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    P.selName:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + 40, -76)
    P.selName:SetWidth(PANEL_W - 40)
    P.selName:SetJustifyH("LEFT")
    P.selName:SetWordWrap(false)
    P.selInfo = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    P.selInfo:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + 40, -96)
    P.selInfo:SetWidth(PANEL_W - 40)
    P.selInfo:SetJustifyH("LEFT")
    P.selInfo:SetWordWrap(false)

    local qlabel = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    qlabel:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -122)
    qlabel:SetText("Quantity to craft:")
    local qb = CreateFrame("EditBox", "CapitalismCalcQty", d, "InputBoxTemplate")
    qb:SetSize(56, 20)
    qb:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + 122, -118)
    qb:SetAutoFocus(false)
    qb:SetNumeric(true)
    qb:SetMaxLetters(5)
    qb:SetJustifyH("CENTER")
    qb:SetScript("OnTextChanged", function(s, user)
        if not user then return end
        local n = tonumber(s:GetText())
        FG.db.calc.qty = (n and n > 0) and n or 1
        FG:CalcUpdatePanel(true)
    end)
    qb:SetScript("OnEditFocusLost", function() FG:CalcUpdatePanel() end)
    qb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    qb:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    P.qty = qb

    for k, n in ipairs({ 1, 5, 20, 100 }) do
        local b = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
        b:SetSize(36, 20)
        b:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + 188 + (k - 1) * 38, -118)
        b:SetText(tostring(n))
        b:SetScript("OnClick", function()
            qb:ClearFocus()
            FG.db.calc.qty = n
            FG:CalcUpdatePanel()
        end)
    end

    P.crafts = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    P.crafts:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -144)
    P.crafts:SetWidth(PANEL_W - 126)
    P.crafts:SetJustifyH("LEFT")
    P.crafts:SetWordWrap(false)
    local addQ = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    addQ:SetSize(120, 18)
    addQ:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + PANEL_W - 120, -144)
    addQ:SetText("Add to queue")
    addQ:SetScript("OnClick", function()
        local r = FG:CalcSelected()
        if r then FG:QueueAdd(r, tonumber(FG.db.calc.qty) or 1) end
    end)
    addQ:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Add this craft (and the quantity above) to the craft queue.", 1, 1, 1, true)
        GameTooltip:AddLine("The Queue sub tab shows the combined shopping list.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    addQ:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- column headers of the shopping list
    local function Header(text, x, w, just)
        local fs = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + x, -170)
        fs:SetWidth(w)
        fs:SetJustifyH(just or "LEFT")
        fs:SetText(text)
    end
    Header("Shopping list", 22, 104)
    Header("Need", 128, 34, "CENTER")
    Header("Have", 164, 34, "CENTER")
    Header("Still to buy", 200, 86, "RIGHT")

    P.mats = {}
    for i = 1, MAT_ROWS do
        local row = CreateFrame("Frame", nil, d)
        row:SetSize(PANEL_W, MAT_ROW_H)
        row:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, -186 - (i - 1) * MAT_ROW_H)
        row:EnableMouse(true)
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
        btn:SetScript("OnEnter", function(s)
            local l = row.line
            if not l then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine("Purchase", 1, 0.82, 0)
            if l.buy > 0 then
                GameTooltip:AddLine(("Opens %s in the Auction House with the quantity set to %d."):format(FG:ItemName(l.id), l.buy), 1, 1, 1, true)
                GameTooltip:AddLine("Nothing is bought until you click Buy yourself.", 0.6, 1, 0.6, true)
                if l.have > 0 then
                    GameTooltip:AddLine(("You already have %d, so only the missing %d are requested."):format(l.have, l.buy), 0.8, 0.8, 0.8, true)
                end
                if l.tag == "vendor" then
                    GameTooltip:AddLine("A vendor sells this cheaper than the Auction House.", 0.4, 0.8, 1, true)
                end
            else
                GameTooltip:AddLine("You already have enough of this.", 0.8, 0.8, 0.8, true)
            end
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.btn = btn

        row:SetScript("OnEnter", function(s)
            local l = s.line
            if not l then return end
            ItemTooltip(s, l.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Price each:", Money(l.price))
            if l.tag == "vendor" then GameTooltip:AddLine("Vendor price", 0.4, 0.8, 1)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        P.mats[i] = row
    end

    -- totals
    local sepY = -186 - MAT_ROWS * MAT_ROW_H - 6
    local sep = d:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(1, 0.82, 0, 0.4)
    sep:SetSize(PANEL_W, 1)
    sep:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, sepY)
    local labels = {
        "Materials (full cost)", "Still to buy", "Sell on AH",
        "Profit on AH", "Sell to vendor", "Profit to vendor",
    }
    P.sumR = {}
    for i, text in ipairs(labels) do
        local y = sepY - 6 - (i - 1) * 16
        local l = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X, y)
        l:SetWidth(190)
        l:SetJustifyH("LEFT")
        l:SetText(text)
        local r = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r:SetPoint("TOPRIGHT", d, "TOPLEFT", PANEL_X + PANEL_W, y)
        r:SetWidth(150)
        r:SetJustifyH("RIGHT")
        P.sumR[i] = r
    end

    self:BuildCalcQueueUI(calc, P)

    -- keep the "Have" column current
    local ev = CreateFrame("Frame")
    pcall(ev.RegisterEvent, ev, "BAG_UPDATE_DELAYED")
    ev:SetScript("OnEvent", function()
        if FG.frame and FG.frame:IsShown() and FG.currentView and FG.currentView.calc then
            FG:CalcUpdatePanel(FG.calcUI.qty:HasFocus())
        end
    end)
end
