-- Capitalism!: adds "Capitalism! - <Auction House price>" to item tooltips, and below it (each part can be switched off in
-- Options > AddOns > Capitalism!, db.tip[part] = false):
--   sales  : sold per day (up to), and the price trend of the last days (PriceHistory.lua)
--   craft  : for an item you can craft, what it costs to make and the profit after the cut
--   recipe : for a pattern, plan or recipe, what it teaches and whether you know it
--   vendor : what a vendor sells it for
--   de     : what disenchanting it gives (Disenchant.lua)
--   used   : "used in N of your recipes"
--   alts   : how many your other characters hold (Inventory.lua)
-- (also in the window: Settings > Item tooltips)
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

FG.TIP_PARTS = {
    { "sales", L["Sales per day and price trend"] },
    { "post", L["Suggested post price"] },
    { "craft", L["Craft cost and profit"] },
    { "recipe", L["What a pattern teaches"] },
    { "vendor", L["Vendor price"] },
    { "de", L["Disenchant value"] },
    { "used", L["Used in your recipes"] },
    { "alts", L["Counts on your other characters"] },
}
FG.LocalizeLater(FG.TIP_PARTS, { [2] = true })
local function On(part) local t = FG.db and FG.db.tip return not (t and t[part] == false) end

local SCAN_TIP = "CapitalismItemScanTip"     -- our own hidden tooltip (Items tab): never add the line there

-- how many of the item are in the stack the tooltip is for (a bag slot), 1 anywhere else
local function StackCount(tooltip, id)
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    if not owner then return 1 end
    local bag, slot
    if owner.GetBagID and owner.GetID then
        bag, slot = owner:GetBagID(), owner:GetID()
    elseif owner.GetParent and owner:GetParent() and owner:GetParent().GetID and owner.GetID then
        bag, slot = owner:GetParent():GetID(), owner:GetID()
    end
    if not (bag and slot and bag >= 0 and bag <= 12 and slot > 0) then return 1 end
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and info and info.itemID == id then return info.stackCount or 1 end
    end
    return 1
end

-- recipes by material: reagent id -> { rows }
local usedBy
local function UsedBy(id)
    if not usedBy then
        usedBy = {}
        for _, r in ipairs(D.recipes or {}) do
            for _, g in ipairs(r[11]) do
                local t = usedBy[g[1]]
                if not t then t = {}; usedBy[g[1]] = t end
                t[#t + 1] = r
            end
        end
    end
    return usedBy[id]
end

-- the lines below the price, worked out once per item every few seconds (tooltips are drawn again and again)
-- (kept while the prices (FG:PriceGen), the tooltip parts switched on (FG.tipGen, Extras.lua) and the 10 s slot stay the same)
local memo, memoGen, memoTip, memoSlot = {}, nil, nil, nil
local function Extra(id, bound)
    local gen, tip, slot = FG:PriceGen(), FG.tipGen, math.floor(GetTime() / 10)
    if gen ~= memoGen or tip ~= memoTip or slot ~= memoSlot then memo, memoGen, memoTip, memoSlot = {}, gen, tip, slot end
    local key = bound and -id or id
    local m = memo[key]
    if m then return m end
    m = {}
    local money = FG.FormatMoney
    if On("sales") and not bound then
        local perDay = FG.SoldPerDay and FG:SoldPerDay(id)
        local trend = FG.PriceTrend and FG.PriceTrend(id)
        local txt = perDay and ("sells up to " .. FG.FormatPerDay(perDay) .. " a day") or nil
        if trend then txt = (txt and (txt .. "  ") or "") .. trend end
        if txt then m[#m + 1] = { "   " .. txt } end
    end
    if On("post") and FG.PostPrice and not bound then
        local have = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id) or 0
        if (FG.Plain(have) or 0) > 0 then
            local price, note = FG.PostPrice(id)
            if price then m[#m + 1] = { L["   post at "] .. money(price) .. (note and ("  |cff8890a0(" .. note .. ")|r") or "") } end
        end
    end
    local maker = FG.RecipeForItem and FG.RecipeForItem(id)
    if maker and maker[4] == id and On("craft") then
        local e = FG:EvalRecipe(maker)
        if e and e.cost then
            local y = math.max(1, maker[5] or 1)
            local line = "   craft: " .. money(math.floor(e.cost / y))
            if e.profit then
                line = line .. ((e.profit >= 0) and ("  |cff4dd08aprofit " .. money(math.floor(e.profit / y)) .. "|r") or ("  |cffed5c54loss " .. money(math.floor(-e.profit / y)) .. "|r"))
            end
            if FG.IsCraftKnown and FG:IsCraftKnown(maker) then line = line .. "  |cff8890a0(you know it)|r" end
            m[#m + 1] = { line }
        end
    end
    if maker and maker[4] ~= id and On("recipe") then
        local known = FG.IsCraftKnown and FG:IsCraftKnown(maker)
        local prof = FG.PROF[maker[2]]
        local e = FG:EvalRecipe(maker)
        local line = "   teaches " .. (D.names[maker[4]] or FG:ItemName(maker[4])) .. " (" .. (prof and prof.name or maker[2]) .. " " .. maker[3] .. ")"
        if e and e.profit then line = line .. ((e.profit >= 0) and ("  |cff4dd08a+" .. money(math.floor(e.profit)) .. " a craft|r") or "") end
        m[#m + 1] = { line .. (known and "  |cff8890a0(known)|r" or "  |cffffd24d(not known)|r") }
    end
    if On("vendor") then
        local vb = D.vendorBuy and D.vendorBuy[id]
        if vb then m[#m + 1] = { "   vendors sell it for " .. money(math.floor(vb + 0.5)) } end
    end
    if On("de") and FG.DisenchantValue then
        local v, note = FG.DisenchantValue(id)
        if v and v > 0 then m[#m + 1] = { "   disenchants for about " .. money(math.floor(v)) .. (note and ("  |cff8890a0" .. note .. "|r") or "") } end
    end
    if On("used") then
        local rows = UsedBy(id)
        if rows then
            local mine = 0
            for _, r in ipairs(rows) do if FG.IsCraftKnown and FG:IsCraftKnown(r) then mine = mine + 1 end end
            if mine > 0 then m[#m + 1] = { ("   used in %d of your recipes"):format(mine) }
            elseif #rows > 0 then m[#m + 1] = { ("   used in %d recipes"):format(#rows) } end
        end
    end
    memo[key] = m
    return m
end

local function AddExtra(tooltip, id, bound)
    for _, l in ipairs(Extra(id, bound)) do tooltip:AddLine(l[1], 0.75, 0.75, 0.75) end
    if On("alts") and FG.Inventory then FG.Inventory.AddTooltip(tooltip, id) end
end

-- Is this copy bound (soulbound, account-bound, quest item)? It can't go on the Auction House, so no price, sales or post lines.
local BOUND
local function BoundTexts()
    if not BOUND then
        BOUND = {}
        for _, k in ipairs({ "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_QUEST", "ITEM_ACCOUNTBOUND_UNTIL_EQUIP" }) do
            local t = _G[k]
            if type(t) == "string" then BOUND[t] = true end
        end
    end
    return BOUND
end
local function TextBound(t)
    return type(t) == "string" and BoundTexts()[t] == true
end
local function IsBound(tooltip, data)
    local ok, bound = pcall(function()
        local lines = data and data.lines
        if lines then
            for i = 1, math.min(#lines, 6) do
                if lines[i] and TextBound(lines[i].leftText) then return true end
            end
        end
        -- (the drawn lines too: some clients leave leftText out of the data)
        local name = tooltip.GetName and tooltip:GetName()
        if not name then return false end
        for i = 2, 6 do
            local fs = _G[name .. "TextLeft" .. i]
            if fs and fs.GetText and TextBound(fs:GetText()) then return true end
        end
        return false
    end)
    return ok and bound or false
end
FG.TooltipIsBound = IsBound

local function AddPrice(tooltip, id, link, data)
    if not id or not FG.db or FG.db.tooltipPrice == false then return end
    if tooltip.GetName and tooltip:GetName() == SCAN_TIP then return end
    if IsBound(tooltip, data) then
        pcall(AddExtra, tooltip, id, true)
        return
    end
    if not link and tooltip.GetItem then
        local ok, _, l = pcall(tooltip.GetItem, tooltip)
        if ok then link = l end
    end
    local price, ptag
    if link and FG.LinkPrice then price, ptag = FG:LinkPrice(link) end
    if not price then price = FG:GetPrice(id) end
    if not price or price <= 0 then
        local ok = pcall(AddExtra, tooltip, id)           -- (no AH price: a crafted item, a pattern or what your alts hold still tell)
        return
    end
    local count = StackCount(tooltip, id)
    -- a stack shows both: the whole stack, then one item (70s 0c / 10s 0c for a stack of 7)
    local text = count > 1 and (FG.FormatMoney(price * count) .. " / " .. FG.FormatMoney(price)) or FG.FormatMoney(price)
    if ptag == "suffix" then text = text .. L["  |cff8890a0(this suffix)|r"] end
    local trust, listed = FG:PriceTrust(id, nil)
    if trust then
        tooltip:AddLine(L["|cffffd100Capitalism!|r - "] .. text .. L[" |cffff9933(only "] .. (listed or L["a few"]) .. L[" listed - may be manipulated)|r"])
    else
        tooltip:AddLine(L["|cffffd100Capitalism!|r - "] .. text)
    end
    pcall(AddExtra, tooltip, id)
end

local hooked = false
local function Hook()
    if hooked then return end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if data and data.id then AddPrice(tooltip, data.id, data.hyperlink, data) end
        end)
        hooked = true
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", Hook)
