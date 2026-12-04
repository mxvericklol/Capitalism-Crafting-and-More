-- Capitalism!: the selling assistant.
--   FG.PostPrice(id): what to post an item at - just under the cheapest listing, but not under a single stray listing far below the
--     market (the robust price is followed then), never under what a vendor pays (after the cut), and a word when the price is low today
--     against its usual (Price history): holding may pay more.
--   Reminders: at the Auction House, how many of your auctions (from the ledger) were undercut since your last scan, and what in your bags
--     is worth posting; at a vendor, what in your bags sells best there. One chat line each time the window opens.
--   FG.Undercut(): your active auctions whose price is above the cheapest listing of your last scan.
local ADDON, FG = ...
local L = FG.L

local STRAY = 0.7               -- a cheapest listing under this share of the robust price is a stray: not followed
local UNDERCUT = 1              -- copper under the price to beat
local LOW_DAY = 0.75            -- today's price under this share of its usual: "low today"

function FG.PostPrice(id)
    local e = FG.db and FG.db.prices and FG.db.prices[id]
    if not (e and e.p and e.p > 0) then return nil end
    local robust, cheapest = e.p, e.m or e.p
    local base, note = cheapest, nil
    if cheapest < robust * STRAY then base, note = robust, L["one listing far below the market is ignored"] end
    local price = math.max(1, base - UNDERCUT)
    local vendor = FG.VendorSellPrice and FG:VendorSellPrice(id, nil) or 0
    local floor = vendor > 0 and math.ceil(vendor / (1 - FG.AH_CUT)) + 1 or 0
    if price < floor then price, note = floor, L["a vendor pays more than the market: this is the least worth posting at"] end
    local s = FG.PriceStats and FG.PriceStats(id)
    if s and s.median and s.now and s.now < s.median * LOW_DAY then
        note = L["the price is low today (usual %s): holding may pay more"]:format(FG.FormatMoney(math.floor(s.median)))
    end
    return price, note
end

-- your auctions that someone listed cheaper since: { { a = auction, cheapest = copper }, ... }
function FG.Undercut()
    local out = {}
    if not (FG.Ledger and FG.db and FG.db.prices) then return out end
    local led = FG:Ledger()
    local scanT = FG.db.scanTime or 0
    local neutral = (FG.db.ahActive == "neutral")
    for _, a in ipairs(led.auctions or {}) do
        -- (only auctions of the kind of Auction House whose prices are in use: faction or neutral)
        if a.state == "active" and a.unit and a.t and a.t < scanT and (a.ah == "n") == neutral then
            local e = FG.db.prices[a.id]
            local cheapest = e and (e.m or e.p)
            if cheapest and cheapest < a.unit - 0.5 then out[#out + 1] = { a = a, cheapest = cheapest } end
        end
    end
    return out
end

-- what in your bags is best sold this way ("auction" | "vendor"): count of kinds, copper, the biggest names
local function Best(action)
    if not FG.BagAdvice then return 0, 0, {} end
    local n, total, list = 0, 0, {}
    for _, e in ipairs(FG.BagAdvice()) do
        if e.use.action == action and e.use.value > 0 then
            n, total = n + 1, total + e.use.value * e.count
            list[#list + 1] = { e.id, e.use.value * e.count }
        end
    end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local names = {}
    for i = 1, math.min(3, #list) do names[i] = FG:ItemName(list[i][1]) end
    return n, total, names
end
FG.SellBest = Best

local function Remind(event)
    if not FG.db or FG.db.sellReminders == false then return end
    if event == "AUCTION_HOUSE_SHOW" then
        local under = FG.Undercut()
        if #under > 0 then
            FG:Print(L["%d of your auctions were undercut since you posted them: cancel and post again to sell first."]:format(#under))
        end
        local n, total, names = Best("auction")
        if n > 0 then
            FG:Print(L["Worth posting from your bags: %d items, about %s (%s)."]:format(n, FG.FormatMoney(math.floor(total)), table.concat(names, ", ")))
        end
    elseif event == "MERCHANT_SHOW" then
        local n, total = Best("vendor")
        if n > 0 then
            FG:Print(L["Best sold to a vendor: %d items in your bags, %s in all (Economy > My bags lists them)."]:format(n, FG.FormatMoney(math.floor(total))))
        end
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "MERCHANT_SHOW" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event)
    if C_Timer then C_Timer.After(1.5, function() pcall(Remind, event) end) else pcall(Remind, event) end
end)
