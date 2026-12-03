-- Capitalism!: flips - buy low, sell at the usual price.
--   Under the usual price: an item whose cheapest listing is well below its usual price of the last days (Price history), that sells
--     (sales per day), bought up to what sells in a day or two and posted again at the usual price.
--   Vendor resale: an item a vendor sells without a stock limit that the Auction House pays clearly more for, as much as sells in a day.
--   AH to vendor: an item listed on the Auction House for less than a vendor pays for it: buy it and sell it to any vendor.
-- FG.Flips(kind) -> { { id, buy, sell, units, profit, perDay, why }, ... } best profit first. FG.FlipOptions adds the best few to the
-- Next Hour list.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local CHEAP = 0.7                -- the cheapest listing at most this share of the usual price
local MIN_PROFIT = 2000          -- copper a flip must make to be listed
local VENDOR_EDGE = 1.3          -- the AH price after the cut at least this many times the vendor price
local DAYS = 1.5                 -- buy what sells in this many days
-- Anyone can restock a vendor good, so a reseller is one of several and gets a small share of what sells; and the sales of cheap,
-- heavily listed goods are overstated (big stacks are cancelled and reposted). Hence a share and a hard cap on the units.
local VENDOR_SHARE = 0.25
local VENDOR_MAX_UNITS = 100

local function Units(perDay, listed)
    local u = math.floor((perDay or 0) * DAYS)
    if listed then u = math.min(u, listed) end
    return u
end

local function Cheap()
    local out = {}
    local prices = FG.db and FG.db.prices
    if not (prices and FG.PriceStats) then return out end
    for id in pairs(FG.db.priceDays or {}) do
        local e = prices[id]
        local s = e and FG.PriceStats(id)
        if s and s.median and e.p then
            local buy = e.m or e.p
            local perDay = FG.SoldPerDay and FG:SoldPerDay(id)
            if buy < s.median * CHEAP and perDay and perDay >= 1 and not (FG.PriceObvious and FG:PriceObvious(id, nil)) then
                -- the cheap units: the ones under the usual price (a ladder when the scan kept one, else the 5 cheapest)
                local cheapUnits = math.min(e.q or 1, 5)
                if e.l then
                    cheapUnits = 0
                    for i = 1, #e.l, 2 do if e.l[i] < s.median * CHEAP then cheapUnits = cheapUnits + e.l[i + 1] end end
                end
                local units = math.min(cheapUnits, math.max(1, Units(perDay)))
                local sell = s.median * (1 - FG.AH_CUT)
                local profit = (sell - buy) * units
                if units > 0 and profit >= MIN_PROFIT then
                    out[#out + 1] = { id = id, buy = buy, sell = sell, units = units, profit = profit, perDay = perDay, usual = s.median,
                                      why = L["%d%% under its %d-day usual"]:format(math.floor((1 - buy / s.median) * 100 + 0.5), s.n or 0) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.profit > b.profit end)
    return out
end

local function Vendor()
    local out = {}
    for id, vb in pairs(D.vendorBuy or {}) do
        local ah = FG:GetPrice(id)
        if ah and vb and vb > 0 and not (FG.PriceObvious and FG:PriceObvious(id, nil)) then
            local sell = ah * (1 - FG.AH_CUT)
            local perDay = FG.SoldPerDay and FG:SoldPerDay(id)
            if sell >= vb * VENDOR_EDGE and perDay and perDay >= 1 then
                local units = Units(perDay * VENDOR_SHARE, FG:ListedQuantity(id))
                units = math.max(1, math.min(units, VENDOR_MAX_UNITS))
                local profit = (sell - vb) * units
                if profit >= MIN_PROFIT then
                    out[#out + 1] = { id = id, buy = vb, sell = sell, units = units, profit = profit, perDay = perDay,
                                      why = L["a vendor sells it for %s"]:format(FG.FormatMoney(math.floor(vb + 0.5))) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.profit > b.profit end)
    return out
end

-- AH to vendor: the listings under what a vendor pays (the price ladder of the scan when it kept one, else only the cheapest listing)
local AH_VENDOR_EDGE = 1.1          -- a vendor pays at least this many times the listing
local function AhVendor()
    local out = {}
    for id, e in pairs(FG.db and FG.db.prices or {}) do
        local buy = type(e) == "table" and (e.m or e.p)
        if buy and buy > 0 then
            local vendor = FG:VendorSellPrice(id, nil) or 0
            if vendor >= buy * AH_VENDOR_EDGE then
                local units, cost = 0, 0
                if e.l then
                    for i = 1, #e.l, 2 do
                        if e.l[i] * AH_VENDOR_EDGE <= vendor then units, cost = units + e.l[i + 1], cost + e.l[i] * e.l[i + 1] end
                    end
                end
                if units == 0 then units, cost = 1, buy end
                local profit = vendor * units - cost
                if profit >= MIN_PROFIT / 2 then
                    out[#out + 1] = { id = id, buy = cost / units, sell = vendor, units = units, profit = profit,
                                      perDay = FG.SoldPerDay and FG:SoldPerDay(id),
                                      why = L["a vendor pays %s"]:format(FG.FormatMoney(math.floor(vendor + 0.5))) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.profit > b.profit end)
    return out
end

-- Limited patterns: a pattern, plan or recipe a vendor sells a few at a time (Data_PatternVendors.lua), worth clearly more on the
-- Auction House. Buy the vendor's stock (no more than the AH takes in a day or two) and post it.
local function Pattern()
    local out = {}
    for id, vendors in pairs(D.patternVendors or {}) do
        local v = vendors[1]
        local ah = FG:GetPrice(id)
        if v and ah and not (FG.PriceObvious and FG:PriceObvious(id, nil)) then
            local sell = ah * (1 - FG.AH_CUT)
            local cost = v[5]
            if sell >= cost * VENDOR_EDGE and sell - cost >= MIN_PROFIT then
                local perDay = FG.SoldPerDay and FG:SoldPerDay(id)
                local listed = FG:ListedQuantity(id) or 0
                local units = math.max(1, math.min(v[4], perDay and math.max(1, math.floor(perDay * DAYS)) or math.max(1, math.floor(listed / 2))))
                out[#out + 1] = { id = id, buy = cost, sell = sell, units = units, profit = (sell - cost) * units, perDay = perDay,
                                  npc = v[1], npcName = v[2], zone = v[3], stock = v[4],
                                  why = L["%s sells %d at a time (%s)"]:format(v[2], v[4], v[3] > 0 and FG:ZoneName(v[3]) or L["on the map"]) }
            end
        end
    end
    table.sort(out, function(a, b) return a.profit > b.profit end)
    return out
end

function FG.Flips(kind)
    if kind == "vendor" then return Vendor() end
    if kind == "pattern" then return Pattern() end
    if kind == "ahvendor" then return AhVendor() end
    return Cheap()
end

-- the Planner's list: the best three of each kind (limited patterns last: they are rarely there)
local FLIP_TITLE = { cheap = "AH under market: %dx %s", vendor = "Vendor to AH: %dx %s", ahvendor = "AH to Vendor: %dx %s",
                     pattern = "Limited pattern: %dx %s" }
function FG.FlipOptions(out)
    for _, kind in ipairs({ "cheap", "vendor", "ahvendor", "pattern" }) do
        for i, f in ipairs(FG.Flips(kind)) do
            if i > 3 then break end
            local minutes = (kind == "vendor" and 15) or (kind == "pattern" and 20) or 5
            local id = f.id
            out[#out + 1] = {
                kind = "flip", flipKind = kind, itemId = id,
                title = L[FLIP_TITLE[kind]]:format(f.units, FG:ItemName(id)),
                detail = f.why, minutes = minutes, gold = f.profit, rate = f.profit * 60 / minutes,
                note = kind == "ahvendor" and L["sell them to any vendor"] or L["profit once sold; sells up to %s a day"]:format(FG.FormatPerDay(f.perDay or 0)),
                risky = kind ~= "ahvendor",
                go = function()
                    if kind == "pattern" then
                        if not (FG.ShowNPC and FG:ShowNPC(f.npc, f.npcName)) and FG.ShowZonesOnMap then FG:ShowZonesOnMap({ f.zone }, f.npcName) end
                    elseif kind == "vendor" and FG.Favor and FG.Favor.Get then FG.Favor.Get(id, f.units, "vendor")
                    elseif FG.PurchaseItem then FG:PurchaseItem(id, f.units) end
                end,
                goLabel = (kind == "buy" and L["Buy"]) or ((kind == "vendor" or kind == "pattern") and L["Vendor"]) or L["Buy"],
            }
        end
    end
end
