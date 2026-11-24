-- Capitalism!: adds "Capitalism! - <Auction House price>" to item tooltips.
local ADDON, FG = ...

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
    elseif GetContainerItemInfo then
        local ok, _, count, _, _, _, _, _, _, _, itemId = pcall(GetContainerItemInfo, bag, slot)
        if ok and itemId == id then return count or 1 end
    end
    return 1
end

local function AddPrice(tooltip, id)
    if not id or not FG.db or FG.db.tooltipPrice == false then return end
    if tooltip.GetName and tooltip:GetName() == SCAN_TIP then return end
    local price = FG:GetPrice(id)
    if not price or price <= 0 then return end
    local count = StackCount(tooltip, id)
    -- a stack shows both: the whole stack, then one item (70s 0c / 10s 0c for a stack of 7)
    local text = count > 1 and (FG.FormatMoney(price * count) .. " / " .. FG.FormatMoney(price)) or FG.FormatMoney(price)
    local trust, listed = FG:PriceTrust(id, nil)
    if trust then
        tooltip:AddLine("|cffffd100Capitalism!|r - " .. text .. " |cffff9933(only " .. (listed or "a few") .. " listed - may be manipulated)|r")
    else
        tooltip:AddLine("|cffffd100Capitalism!|r - " .. text)
    end
end

local hooked = false
local function Hook()
    if hooked then return end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if data and data.id then AddPrice(tooltip, data.id) end
        end)
        hooked = true
        return
    end
    -- older client without tooltip data: use the item tooltip script
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.HookScript then
            tip:HookScript("OnTooltipSetItem", function(t)
                local _, link = t:GetItem()
                local id = link and tonumber(link:match("item:(%d+)"))
                AddPrice(t, id)
            end)
        end
    end
    hooked = true
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", Hook)
