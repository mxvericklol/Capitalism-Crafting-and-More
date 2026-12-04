-- Capitalism!: shared actions - the right-click menu, and Purchase (opens an item on the Auction House with the quantity typed in).
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

-- Generic right-click menu: items = { {text = "...", func = function() end}, ... }
function FG:ShowMenu(owner, title, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        local ok = pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
            root:CreateTitle(title)
            for _, it in ipairs(items) do root:CreateButton(it.text, it.func) end
        end)
        if ok then return end
    end
    if items[1] then items[1].func() end   -- no menu API available: run the first action
end

-- the right-click menu of a list row: a recipe (craft queue, where to learn it) or a place (the map, the way there)
-- the recipe of an item row (the Items list): the recipe that makes the item, else - for a pattern, plan or recipe item - the recipe it
-- teaches. Found once per item and kept.
local recipeOfItem
local function RecipeForItem(id)
    if not id then return nil end
    if not recipeOfItem then
        recipeOfItem = {}
        local byId = {}
        for _, r in ipairs(D.recipes or {}) do
            byId[r[1]] = r
            if not recipeOfItem[r[4]] then recipeOfItem[r[4]] = r end
        end
        for rid, data in pairs(D.recipeSrc or {}) do
            local item = data[1]
            if item and item ~= 0 and byId[rid] and not recipeOfItem[item] then recipeOfItem[item] = byId[rid] end
        end
    end
    return recipeOfItem[id]
end
FG.RecipeForItem = RecipeForItem

-- the item a row stands for (the Items list, a craft, a pattern, a gathered good), or nil for a mob or a place
local function RowItem(e, r)
    if e.drops or e.npcId or e.m or e.zoneName then return nil end
    local id = e.itemId or e.id or (r and r[4])
    return type(id) == "number" and id > 0 and id or nil
end
local function FindItem(id)
    return { text = L["Find item on AH"], func = function() FG:FindOnAH(id) end }
end

function FG:ShowRowMenu(owner, e)
    if not e then return end
    local r = e.r
    if not (r and r[11]) and not e.zones and not e.m and not e.zoneName then r = RecipeForItem(e.itemId or e.id) end
    if r and r[11] then
        local M = self.M
        local items = {
            { text = L["Add to Craft Queue and open it"], func = function() FG:QueueAdd(r, 1); if M and M.Show then M.Show("queue") end end },
            { text = L["Add to Craft Queue"], func = function() FG:QueueAdd(r, 1) end },
            { text = L["Show Recipe Location"], func = function() FG:ShowRecipeLocation(r) end },
        }
        local id = RowItem(e, r)
        if id then items[#items + 1] = FindItem(id) end
        self:ShowMenu(owner, D.names[r[4]] or "Recipe", items)
        return
    end
    if e.zoneName and e.zoneName ~= "" then
        self:ShowMenu(owner, e.title or "Location", {
            { text = L["Show on map: "] .. e.zoneName, func = function() FG:ShowZoneNameOnMap(e.zoneName, e.title) end },
        })
        return
    end
    local zones, title
    if e.m then zones, title = e.m[4], e.m[1]
    elseif e.zones then zones, title = e.zones, e.title or FG:ItemName(e.id) end
    if zones and #zones > 0 then
        local items = {}
        if e.npcId then
            items[#items + 1] = { text = L["Take me there"], func = function()
                if not FG:ShowNPC(e.npcId, e.trainer or title) then FG:ShowZonesOnMap(zones, title) end
            end }
        end
        for i, z in ipairs(zones) do
            if i > 12 then break end
            items[#items + 1] = {
                text = L["Show on map: "] .. FG:ZoneName(z),
                func = function() FG:ShowZonesOnMap({ z }, title) end,
            }
        end
        local id = RowItem(e, nil)
        if id then items[#items + 1] = FindItem(id) end
        self:ShowMenu(owner, title or "Location", items)
        return
    end
    -- an item with nothing else to offer (the Items list): its Auction House page
    local id = RowItem(e, nil)
    if id then self:ShowMenu(owner, FG:ItemName(id), { FindItem(id) }) end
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

-- Find item on AH: the Buy tab, the item searched and its page opened (the result selected), nothing typed or bought
function FG:FindOnAH(id)
    return self:PurchaseItem(id, 1, true)
end

function FG:PurchaseItem(id, qty, findOnly)
    if not self.ahOpen then self:Print(L["Open the Auction House first."]); return end
    qty = math.max(1, math.floor(qty or 1))
    local name = self:ItemName(id)
    local ah = AuctionHouseFrame
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end

    if not ah then return end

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
        self:Print(L["Could not drive the Auction House search; search for "] .. name .. L[" by hand (need "] .. qty .. ").")
        return
    end

    local token = (self.purchaseToken or 0) + 1
    self.purchaseToken = token
    local started = GetTime()
    local selected = false
    if not findOnly then self:Print(("Opening %s with quantity %d..."):format(name, qty)) end

    local function Step()
        if FG.purchaseToken ~= token or not FG.ahOpen then return end
        local elapsed = GetTime() - started
        if not selected then
            -- 3) wait for the search results, then open the item's page like a row click would
            local row = FindBrowseResult(id)
            if row then
                local sel = pcall(function() ah:SelectBrowseResult(row) end)
                if sel and findOnly then return end                     -- (found and open: that is all it does)
                if sel then
                    selected = true
                    started = GetTime()
                    return C_Timer.After(0.25, Step)
                end
            end
            if elapsed > 10 then
                FG:Print(findOnly and (L["%s is not listed on the Auction House right now (or the search was slow). The search is open."]):format(name)
                    or (L["%s is not listed on the Auction House right now (or the search was slow). The search is open; nothing was bought."]):format(name))
                return
            end
        else
            -- 4) type the quantity once the page has its prices
            if ApplyQuantity(id, qty) then
                FG:Print((L["%s is open with quantity %d. Check the price, then click Buy yourself."]):format(name, qty))
                return
            end
            if elapsed > 8 then
                -- non-commodity items have no quantity box; commodity pages that never answered need a manual entry
                FG:Print((L["%s is open. Set the quantity (%d) yourself if it is not filled in, then click Buy."]):format(name, qty))
                return
            end
        end
        C_Timer.After(0.25, Step)
    end
    C_Timer.After(0.4, Step)
end

