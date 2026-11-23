-- Capitalism!: adds "Capitalism! - <Auction House price>" to item tooltips.
local ADDON, FG = ...

local SCAN_TIP = "CapitalismItemScanTip"     -- our own hidden tooltip (Items tab): never add the line there

local function AddPrice(tooltip, id)
    if not id or not FG.db or FG.db.tooltipPrice == false then return end
    if tooltip.GetName and tooltip:GetName() == SCAN_TIP then return end
    local price = FG:GetPrice(id)
    if not price or price <= 0 then return end
    local trust, listed = FG:PriceTrust(id, nil)
    if trust then
        tooltip:AddLine("|cffffd100Capitalism!|r - " .. FG.FormatMoney(price) .. " |cffff9933(only " .. (listed or "a few") .. " listed - may be manipulated)|r")
    else
        tooltip:AddLine("|cffffd100Capitalism!|r - " .. FG.FormatMoney(price))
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
