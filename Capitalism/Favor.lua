-- Capitalism!: Waylaid Crates and Craftsman's Writs (engine). The Modern page "Crates & Writs" (Modern/Favor.lua) and the Home
-- dashboard show it.
--
-- Crates : a crate is filled with ONE of its bundles (one item, a fixed number of it) and handed in for Merchant's Favor. For every crate:
--            the crate's Auction House price, every bundle priced as the cheapest way to get the items (Auction House, vendor, or crafting
--            them from their materials), the cheapest bundle, and the cost per Merchant's Favor.
--          For the crates in your bags (and bank): what is still missing. Items you already have count, so the cheapest bundle to COMPLETE
--            your crates can be a different one from the cheapest bundle from scratch.
-- Writs  : a writ asks for one crafted item and pays a coin pouch (an estimate from player reports) and reputation. For every writ: the
--            writ's price, the item's cost (bought or crafted, whichever is cheaper), and the coins it nets. For writs you own the writ
--            is already paid for, so what counts is what the item still costs.
-- Prices of what is missing are walked up the listings of your last scan (FG:LadderAverage), so buying 40 of something is priced as 40,
-- not as 40 times the cheapest one.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local F = {}
FG.Favor = F

F.TIER_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan" }
F.WRIT_TIERS = { "Journeyman", "Expert", "Artisan" }           -- writ tier 1-3

-- how many of an item you have: bags, and the bank once it has been opened
function F.Owned(id)
    if not id then return 0 end
    local n
    if C_Item and C_Item.GetItemCount then
        local ok, c = pcall(C_Item.GetItemCount, id, true)
        if ok and type(c) == "number" then n = c end
    end
    return (n or 0) + (FG.OnWayCount and FG:OnWayCount(id) or 0)   -- (and Auction House purchases still in the mailbox)
end

-- the recipe that makes an item (the first one in the data), for crafting a bundle or a writ's item
local makes
local function Maker(id)
    if not makes then
        makes = {}
        for _, r in ipairs(D.recipes or {}) do
            if r[4] and not makes[r[4]] then makes[r[4]] = r end
        end
    end
    return makes[id]
end

-- What one unit of an item costs, the cheapest way, when `qty` of them are needed:
--   { unit, how = "ah" | "vendor" | "craft", ah, vendor, craft, recipe, known }  (unit nil when nothing prices it)
function F.UnitCost(id, qty)
    qty = math.max(1, qty or 1)
    local out = {}
    local ah = FG:GetPrice(id)
    if ah then out.ah = FG:LadderAverage(id, qty) or ah end
    local vb = D.vendorBuy and D.vendorBuy[id]
    if vb and vb > 0 then out.vendor = vb end
    local r = Maker(id)
    if r then
        local e = FG:EvalRecipe(r)
        if e and e.cost then
            out.craft = e.cost / math.max(1, r[5] or 1)
            out.recipe = r
            out.known = FG.IsCraftKnown and FG:IsCraftKnown(r) or false
        end
    end
    -- crafting only wins when it is clearly cheaper (it costs time); a recipe you do not know only when nothing else prices the item
    local best, how = nil, nil
    if out.ah then best, how = out.ah, "ah" end
    if out.vendor and (not best or out.vendor < best) then best, how = out.vendor, "vendor" end
    if out.craft and (out.known or not best) and (not best or out.craft < best * 0.9) then best, how = out.craft, "craft" end
    out.unit, out.how = best, how
    return out
end

---------------------------------------------------------------------------
-- Crates
---------------------------------------------------------------------------
-- one bundle of a crate, for `crates` crates, counting what you already have (`have`, shared by every bundle of that item)
local function PriceBundle(b, crates, have)
    local need = b[2] * crates
    local missing = math.max(0, need - have)
    local full = F.UnitCost(b[1], need)                   -- from scratch: all of it
    local miss = missing > 0 and F.UnitCost(b[1], missing) or full
    return {
        id = b[1], qty = b[2], need = need, have = math.min(have, need), missing = missing,
        unit = full.unit, how = full.how, full = full.unit and full.unit * b[2] or nil,
        missUnit = miss.unit, missHow = miss.how, complete = missing == 0 and 0 or (miss.unit and miss.unit * missing or nil),
        recipe = miss.recipe or full.recipe, known = miss.known or full.known,
    }
end

-- every crate: filter = { tier = 1-4 or nil, usable = true to hide crates above your level }
function F.Crates(filter)
    filter = filter or {}
    local myLevel = UnitLevel and UnitLevel("player") or 60
    local out = {}
    for _, c in ipairs(D.crates or {}) do
        local id, name, tier, quality, lvl, favor, sure, bundles = c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8]
        local seen = FG.SelfLog and FG.SelfLog.Favor(id)            -- measured at your own hand-ins (SelfLog.lua)
        if seen then favor, sure = math.floor(seen + 0.5), true end
        local owned = F.Owned(id)
        if (not filter.tier or filter.tier == tier) and not (filter.usable and lvl > myLevel and owned == 0) then
            local e = { id = id, name = name, tier = tier, quality = quality, lvl = lvl, favor = favor, sure = sure, owned = owned,
                        usable = lvl <= myLevel, bundles = {} }
            e.crate = FG:GetPrice(id)
            e.listed = FG:ListedQuantity(id)
            for i, b in ipairs(bundles) do
                local pb = PriceBundle(b, math.max(1, owned), F.Owned(b[1]))
                e.bundles[i] = pb
                if pb.full and (not e.best or pb.full < e.best.full) then e.best = pb end
                if pb.complete and (not e.fill or pb.complete < e.fill.complete
                    or (pb.complete == e.fill.complete and pb.have > e.fill.have)) then e.fill = pb end
            end
            if e.crate and e.best then
                e.total = e.crate + e.best.full
                e.per = e.total / math.max(1, favor)
            end
            -- for crates you own: how far the bundle you are closest to (or the cheapest to finish) has got
            if owned > 0 and e.fill then
                e.progress = e.fill.need > 0 and e.fill.have / e.fill.need or 0
                e.toComplete = e.fill.complete
            end
            out[#out + 1] = e
        end
    end
    return out
end

-- crates you have, the ones nearest to done first
function F.OwnedCrates()
    local out = {}
    for _, e in ipairs(F.Crates()) do
        if e.owned > 0 then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        local ca, cb = a.toComplete or math.huge, b.toComplete or math.huge
        if ca ~= cb then return ca < cb end
        return a.name < b.name
    end)
    return out
end

-- the crates worth buying, cheapest Merchant's Favor first (crates with no price at the end)
function F.CheapestCrates(filter)
    local out = F.Crates(filter)
    table.sort(out, function(a, b)
        if (a.per ~= nil) ~= (b.per ~= nil) then return a.per ~= nil end
        if a.per and b.per and a.per ~= b.per then return a.per < b.per end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------
-- Writs
---------------------------------------------------------------------------
-- does the player have this profession (any rank)?
local PROF_LINE = { Alchemy = 171, Blacksmithing = 164, Cooking = 185, Enchanting = 333, Engineering = 202, ["First Aid"] = 129,
                    Leatherworking = 165, Tailoring = 197, Mining = 186, Herbalism = 182, Skinning = 393 }
function F.HasProfession(name)
    local line = PROF_LINE[name]
    return line and FG:SkillRank(line) ~= nil or false
end

-- every writ: filter = { tier = 1-3 or nil, mine = true for the professions you have }
function F.Writs(filter)
    filter = filter or {}
    local out = {}
    for _, w in ipairs(D.writs or {}) do
        local id, name, prof, tier, craftId, npc, zone, pouch, rep = w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9]
        local paid, paidN = FG.SelfLog and FG.SelfLog.Pouch(id)     -- measured from your own pouches (SelfLog.lua)
        if paid then pouch = math.floor(paid + 0.5) end
        local owned = F.Owned(id)
        local mine = F.HasProfession(prof)
        if (not filter.tier or filter.tier == tier) and not (filter.mine and not mine and owned == 0) then
            local e = { id = id, name = name, prof = prof, tier = tier, craftId = craftId ~= 0 and craftId or nil, npc = npc,
                        zone = zone, pouch = pouch or 0, rep = rep or 0, owned = owned, mine = mine }
            e.price = FG:GetPrice(id)
            e.listed = FG:ListedQuantity(id)
            if e.craftId then
                e.haveItem = F.Owned(e.craftId)
                e.item = F.UnitCost(e.craftId, 1)
                e.itemCost = e.item.unit
                local missing = math.max(0, math.max(1, owned) - e.haveItem)
                e.missing = missing
                if missing == 0 then e.toComplete = 0
                elseif e.itemCost then e.toComplete = (F.UnitCost(e.craftId, missing).unit or e.itemCost) * missing end
            end
            -- buying a writ and doing it: pouch - writ - item; a writ you own is paid for: pouch - what is still missing
            if e.price and e.itemCost then e.net = e.pouch - e.price - e.itemCost end
            if owned > 0 and e.toComplete then e.netOwned = e.pouch * owned - e.toComplete end
            out[#out + 1] = e
        end
    end
    return out
end

function F.OwnedWrits()
    local out = {}
    for _, e in ipairs(F.Writs()) do
        if e.owned > 0 then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        local na, nb = a.netOwned or -math.huge, b.netOwned or -math.huge
        if na ~= nb then return na > nb end
        return a.name < b.name
    end)
    return out
end

-- the best writs to buy and do, most coins first (unknown at the end)
function F.BestWrits(filter)
    local out = F.Writs(filter)
    table.sort(out, function(a, b)
        if (a.net ~= nil) ~= (b.net ~= nil) then return a.net ~= nil end
        if a.net and b.net and a.net ~= b.net then return a.net > b.net end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------
-- Buying: the Auction House search with the amount typed in (FG:PurchaseItem never buys: the last click is yours). Items a vendor sells
-- go to the nearest vendor instead, and items to craft go to the Craft Queue.
---------------------------------------------------------------------------
function F.Get(id, qty, how, recipe)
    qty = math.max(1, math.floor(qty or 1))
    local name = FG:ItemName(id)
    if how == "craft" and recipe then
        FG:QueueAdd(recipe, math.ceil(qty / math.max(1, recipe[5] or 1)))
        return "queued"
    end
    local Dir = FG.Dir
    if how == "vendor" and Dir and Dir.Providers and Dir.NavigateClosest then
        local function Go()
            local ok, rows = pcall(Dir.Providers, id)
            local vendors = {}
            for _, r in ipairs(ok and rows or {}) do
                if r.kind == "vendor" and r.note == "sells it" then vendors[#vendors + 1] = r end
            end
            if #vendors > 0 then
                FG:Print((L["%dx %s: a vendor sells it, navigating to the nearest one."]):format(qty, name))
                Dir.NavigateClosest(vendors)
            else
                FG:Print((L["%dx %s: sold by vendors, but none with known coordinates."]):format(qty, name))
            end
        end
        if Dir.Ready and Dir.Ready() then Go() elseif Dir.Load then Dir.Load(Go) end
        return "vendor"
    end
    if not FG.ahOpen then
        -- away from the Auction House: the way to the nearest one
        FG:Print((L["%dx %s is bought at the Auction House: open it and press Buy again."]):format(qty, name))
        if Dir and Dir.NavigateClosestAuctioneer then
            local function Go() Dir.NavigateClosestAuctioneer() end
            if Dir.Ready and Dir.Ready() then Go() elseif Dir.Load then Dir.Load(Go) end
        end
        return "closed"
    end
    FG:PurchaseItem(id, qty)
    return "ah"
end

-- what a Buy button does, in a few words (its label and its tooltip)
function F.GetLabel(how)
    if how == "craft" then return L["Queue"], L["Add the craft to the Craft Queue."] end
    if how == "vendor" then return L["Vendor"], L["A vendor sells it: navigate to the nearest one."] end
    if not FG.ahOpen then return L["Go to AH"], L["Navigate to the nearest Auction House. Once it is open, this button searches the item for you."] end
    return L["Buy"], L["Search the Auction House for it with the amount filled in. You make the last click."]
end

-- a short summary for the Home dashboard. One pass over the crates and one over the writs (it used to be two of each), kept until the
-- bags (FG.bagStamp, Leveling.lua), the prices or the known recipes (FG:PriceGen) change, or 30 s pass (the bank, a level up).
local sumCache, sumGen, sumBags, sumSlot
function F.Summary()
    local gen, bags, slot = FG:PriceGen(), FG.bagStamp, math.floor(GetTime() / 30)
    if sumCache and gen == sumGen and bags == sumBags and slot == sumSlot then return sumCache end
    local s = { crates = 0, writs = 0, toComplete = 0, net = 0, unknown = false }
    local myLevel = UnitLevel and UnitLevel("player") or 60
    local best
    for _, e in ipairs(F.Crates()) do
        if e.owned > 0 then
            s.crates = s.crates + e.owned
            if e.toComplete then s.toComplete = s.toComplete + e.toComplete else s.unknown = true end
        end
        -- the cheapest Merchant's Favor among the crates you could use (F.CheapestCrates({ usable = true })[1])
        if e.per and not (e.lvl > myLevel and e.owned == 0)
            and (not best or e.per < best.per or (e.per == best.per and e.name < best.name)) then best = e end
    end
    s.bestCrate = best
    local bw
    for _, e in ipairs(F.Writs()) do
        if e.owned > 0 then
            s.writs = s.writs + e.owned
            if e.toComplete then s.toComplete = s.toComplete + e.toComplete else s.unknown = true end
            if e.netOwned then s.net = s.net + e.netOwned end
        end
        -- the best writ of your professions (F.BestWrits({ mine = true })[1])
        if e.net and (e.mine or e.owned > 0) and (not bw or e.net > bw.net or (e.net == bw.net and e.name < bw.name)) then bw = e end
    end
    s.bestWrit = bw
    sumCache, sumGen, sumBags, sumSlot = s, gen, bags, slot
    return s
end
