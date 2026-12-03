-- Capitalism!: vendor prices learned from the merchants you visit.
-- The addon ships the price of the common crafting staples (D.vendorBuy). Every merchant window you open adds what it sells for
-- gold without a stock limit (thread, vials, dyes, flux, salt...) to db.vendorLearned, and those prices are merged into D.vendorBuy,
-- so a reagent a vendor sells is costed at the vendor price everywhere (crafts, leveling plans, Merchant's Favor, the queue).
local ADDON, FG = ...
local D = FG.Data
D.vendorBuy = D.vendorBuy or {}
-- the shipped prices of what vendors sell (Data_VendorPrices.lua, per unit, unlimited stock)
for id, p in pairs(D.vendorPrices or {}) do
    if type(p) == "number" and p > 0 then D.vendorBuy[id] = p end
end

local function Changed()
    FG.bestCache = nil
    FG.craftGen = (FG.craftGen or 0) + 1
end

-- merges the learned prices into the shipped table (a price seen in game wins: it is this server's)
local function Merge()
    local learned = FG.db and FG.db.vendorLearned
    if type(learned) ~= "table" then return end
    for id, p in pairs(learned) do
        if type(id) == "number" and type(p) == "number" and p > 0 then D.vendorBuy[id] = p end
    end
end
FG.MergeVendorPrices = Merge

-- reads one merchant slot: item id, price of one unit, unlimited stock, paid in gold only
local function Slot(i)
    local id = GetMerchantItemID and GetMerchantItemID(i)
    if not id and GetMerchantItemLink then
        local link = GetMerchantItemLink(i)
        id = link and tonumber(link:match("item:(%d+)"))
    end
    if not id then return nil end
    local price, stack, avail, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
        if ok and type(info) == "table" then
            price, stack, avail, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
        end
    end
    price, stack, avail = FG.Plain(price, stack, avail)
    if not price or price <= 0 or extended then return nil end
    if avail and avail >= 0 then return nil end          -- limited stock (recipes, rare goods): not a steady supply
    stack = (stack and stack > 0) and stack or 1
    return id, price / stack
end

local function Learn()
    if not (FG.db and GetMerchantNumItems) then return end
    local n = GetMerchantNumItems() or 0
    if n <= 0 then return end
    FG.db.vendorLearned = FG.db.vendorLearned or {}
    local learned, changed = FG.db.vendorLearned, false
    for i = 1, n do
        local ok, id, unit = pcall(Slot, i)
        if ok and id and unit then
            -- keep the cheapest price seen (a reputation discount is the price you pay at your usual vendor)
            local old = learned[id]
            if not old or unit < old then
                learned[id] = unit
                if D.vendorBuy[id] ~= unit then D.vendorBuy[id] = unit; changed = true end
            end
        end
    end
    if changed then Changed() end
end
FG.LearnMerchant = Learn

local ev = CreateFrame("Frame")
for _, name in ipairs({ "PLAYER_LOGIN", "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do pcall(ev.RegisterEvent, ev, name) end
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then Merge()
    elseif FG.db then C_Timer.After(0.2, Learn) end              -- the slots fill in a moment after the window opens
end)
