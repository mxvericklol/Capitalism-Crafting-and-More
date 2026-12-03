-- Capitalism!: My bags beside the Auction House. A panel on the right of Blizzard's Auction House with what you carry that you should
-- sell (Disenchant.lua: its best use is the Auction House or a vendor), the most valuable first. Click one to put it in the sell form.
-- The "My bags" button on the Auction House shows or hides it (remembered: db.ahBags); Settings has the same switch.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local W, ROW = 300, 30
local USE = { auction = { "Auction", "green" }, vendor = { "Vendor", "gold" }, disenchant = { "Disenchant", "purple" }, keep = { "Keep", "dim" } }

local A = {}
FG.AHBags = A
local panel, toggle

local function On() return not (FG.db and FG.db.ahBags == false) end

-- the first bag slot that holds an item
local function SlotOf(id)
    if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
    for bag = 0, (NUM_BAG_SLOTS or 4) + 1 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and FG.Plain(info.itemID) == id then return bag, slot end
        end
    end
end

-- put an item in the Auction House's sell form (the commodity or the item one: the Auction House picks)
local function Post(id)
    local ah = AuctionHouseFrame
    local bag, slot = SlotOf(id)
    if not (ah and bag and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return false end
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    local ok = pcall(function()
        if ah.SetPostItem then ah:SetPostItem(loc) else error("no SetPostItem") end
    end)
    return ok
end

local function Build()
    local ah = AuctionHouseFrame
    if panel or not ah then return panel end
    M.Themed()
    local f = M.Panel(ah, "bg", "border")
    f:SetSize(W, 420)
    f:SetPoint("TOPLEFT", ah, "TOPRIGHT", 4, 0)
    f:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", 4, 0)
    f:SetFrameStrata(ah:GetFrameStrata())
    f:EnableMouse(true)
    panel = f

    f.title = M.Text(f, 14, "gold")
    f.title:SetPoint("TOPLEFT", 14, -12)
    f.title:SetText(L["My bags"])
    f.sub = M.Text(f, 10, "mute")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.sub:SetText(L["What in your bags is worth selling"])
    local close = M.Button(f, "x", 22, 22)
    close:SetPoint("TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() A.Set(false) end)


    f.list = M.List(f, W - 20, 10 * ROW, ROW, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 11, "text")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 1)
        r.name:SetWidth(W - 20 - 34 - 84); r.name:SetWordWrap(false)
        r.use = M.Text(r, 10, "mute")
        r.use:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
        r.worth = M.Text(r, 11, "text", "RIGHT")
        r.worth:SetPoint("RIGHT", -6, 0)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnEnter", function(s)
            if not s.e then return end
            GameTooltip:SetOwner(s, "ANCHOR_LEFT")
            pcall(GameTooltip.SetItemByID, GameTooltip, s.e.id)
            if s.e.use.action == "auction" then GameTooltip:AddLine(L["Click: put it in the sell form"], 0.5, 1, 0.5) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s, button)
            local e = s.e
            if not e then return end
            if IsShiftKeyDown() and ChatEdit_InsertLink then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(e.id)
                if link then ChatEdit_InsertLink(link) end
                return
            end
            if not Post(e.id) then FG:Print(L["Open the Auction House's Sell tab, then click the item again."]) end
        end)
        return r
    end, function(r, e)
        r.e = e
        r.icon:SetTexture(FG:ItemIcon(e.id))
        r.name:SetText(FG:ColoredItemName(e.id) .. (e.count > 1 and ("|cff8b93a0 x" .. e.count .. "|r") or ""))
        local u = USE[e.use.action] or { e.use.action, "mute" }
        r.use:SetText(L[u[1]])
        r.use:SetTextColor(M.RGB(u[2]))
        local total = (e.use.value or 0) * e.count
        r.worth:SetText(total > 0 and FG.FormatMoneyShort(total) or "|cff8b93a0-|r")
    end)
    f.list:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -54)

    f.empty = M.Text(f, 12, "mute", "CENTER")
    f.empty:SetPoint("CENTER", f, "CENTER", 0, 0)
    f.empty:SetWidth(W - 40)
    f.empty:SetText(L["Nothing to sell: your bags hold only what is worth keeping or disenchanting."])

    f.total = M.Text(f, 11, "text")
    f.total:SetPoint("BOTTOMLEFT", 14, 32)
    f.total2 = M.Text(f, 10, "mute")
    f.total2:SetPoint("BOTTOMLEFT", 14, 14)
    f.total2:SetWidth(W - 28)
    return f
end

function A.Refresh()
    if not (panel and panel:IsShown()) then return end
    local list, sums = {}, { auction = 0, vendor = 0 }
    for _, e in ipairs(FG.BagAdvice and FG.BagAdvice() or {}) do
        local worth = (e.use.value or 0) * e.count
        if sums[e.use.action] and worth > 0 then
            sums[e.use.action] = sums[e.use.action] + worth
            list[#list + 1] = e
        end
    end
    table.sort(list, function(a, b)
        local wa, wb = (a.use.value or 0) * a.count, (b.use.value or 0) * b.count
        if wa ~= wb then return wa > wb end
        return a.id < b.id
    end)
    panel.list:SetData(list, true)
    panel.empty:SetShown(#list == 0)
    panel.total:SetText((L["To sell: %s"]):format(FG.FormatMoneyShort(sums.auction + sums.vendor)))
    panel.total2:SetText((L["Auction House %s   Vendors %s"]):format(FG.FormatMoneyShort(sums.auction), FG.FormatMoneyShort(sums.vendor)))
end

-- shown or hidden (and remembered)
function A.Set(on)
    FG.db.ahBags = on and true or false
    A.Apply()
end

function A.Apply()
    local ah = AuctionHouseFrame
    if not (ah and FG.db) then return end
    if not toggle then
        toggle = M.Button(ah, L["My bags"], 84, 20)
        toggle:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -144, -4)
        toggle:SetFrameLevel(ah:GetFrameLevel() + 20)
        toggle.tip = L["Show or hide your bags beside the Auction House, with the best use of each item."]
        toggle:SetScript("OnClick", function() A.Set(not On()) end)
    end
    if On() then
        Build()
        if panel then panel:Show(); A.Refresh() end
    elseif panel then
        panel:Hide()
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "BAG_UPDATE_DELAYED" }) do pcall(ev.RegisterEvent, ev, e) end
local pending
ev:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_SHOW" then
        C_Timer.After(0.1, function() pcall(A.Apply) end)                 -- (Blizzard's frame is made when it first opens)
        return
    end
    if pending or not (panel and panel:IsShown()) then return end
    pending = true
    C_Timer.After(0.3, function() pending = false; pcall(A.Refresh) end)
end)
