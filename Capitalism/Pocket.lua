-- Capitalism!: Scouting, the data. Who mass-produces crafts on the Auction House, and who farms and sells goods in bulk.
-- A full scan does not say who posted an auction on WoW: Forever (only your own come with a name), but an item search does: each auction
-- of an item search carries its sellers. A scouting scan searches items that were listed at the last full scan, one at a time (the
-- targeted scan of Scan.lua, so the search throttle is respected), and notes every seller of every one. Two kinds of items:
--   crafts - what recipes make to be sold (gear, bags, potions, ...); every profession, or the one picked on the page
--   drops  - what people farm: reagents filed as Trade Goods (essences, cloth, leather, bars), herbs, ore, skins. A seller's listing of a
--            drop counts only when it is a mass amount: worth Pocket.DROP_MIN or more at the market price, and well above what the other
--            sellers of that item list (Pocket.NORM times the median seller), so the usual piles of cheap cloth do not fill the list.
--   db.pocket[ahKind] = { modes = { crafts = { t, n }, drops = { t, n } },
--                         items = { [itemId] = { t = time searched, q = units listed by everyone, s = { [seller] = { units, auctions,
--                                   total buyout, lowest each } } } } }
-- Each item search replaces what was known of that item, so a seller who sold out drops off it. Items not searched for a week are dropped.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local Pocket = {}
FG.Pocket = Pocket
Pocket.MAX = 300            -- items a scouting scan searches (about a second each)
Pocket.ROWS = 200           -- auctions read from one item search (they come cheapest first)
Pocket.MASS = 3             -- crafts: a seller counts as a mass producer from this many auctions
Pocket.DROP_MIN = 100000    -- drops: a listing counts from this much (10 gold) at the market price
Pocket.NORM = 2             -- drops: ... and this many times what the median seller of the item lists (with 3 sellers or more)
local KEEP = 7 * 24 * 3600

local function Store(kind)
    local db = FG.db
    db.pocket = db.pocket or {}
    local k = kind or FG:AHActive()
    db.pocket[k] = db.pocket[k] or { items = {} }
    db.pocket[k].items = db.pocket[k].items or {}
    db.pocket[k].modes = db.pocket[k].modes or {}
    return db.pocket[k]
end
Pocket.Store = Store
local function Stored(kind)
    return FG.db and FG.db.pocket and FG.db.pocket[kind or FG:AHActive()]
end

---------------------------------------------------------------------------
-- What an item is
---------------------------------------------------------------------------
-- a material: an item that some recipe uses as a reagent and that the game files as a Trade Good (bars, bolts of cloth, leather, essences,
-- parts). A reagent that is not a Trade Good (a flask some recipe uses) stays a craft, and so do explosives and devices.
local reagents, isMat = nil, {}
local KEEP_SUB = { [2] = true, [3] = true }        -- Trade Goods: Explosives, Devices
local function ItemClass(id)
    local f = C_Item and C_Item.GetItemInfoInstant
    if not f then return nil end
    local ok, _, _, _, _, _, classID, subID = pcall(f, id)
    if ok then return classID, subID end
    return nil
end
function Pocket.IsMaterial(id)
    local m = isMat[id]
    if m ~= nil then return m end
    if not reagents then
        reagents = {}
        for _, r in ipairs(D.recipes or {}) do
            for _, g in ipairs(r[11] or {}) do reagents[g[1]] = true end
        end
    end
    m = false
    if reagents[id] then
        local classID, subID = ItemClass(id)
        m = classID == nil or (classID == 7 and not KEEP_SUB[subID])     -- (no class known: a reagent is taken as a material)
    end
    isMat[id] = m
    return m
end
local IsMaterial = Pocket.IsMaterial

-- a craft: an item a recipe makes that is not a material. Returns its recipe.
function Pocket.CraftRecipe(id)
    if IsMaterial(id) then return nil end
    local r = FG.RecipeForItem and FG.RecipeForItem(id)
    if r and r[4] == id and r[11] then return r end
    return nil
end
local CraftRecipe = Pocket.CraftRecipe

-- a drop: what people farm - a material (unless a vendor sells it), an herb, an ore, a skin
local gathered
function Pocket.IsDrop(id)
    if not gathered then
        gathered = {}
        for _, h in ipairs(D.herbs or {}) do gathered[h[1]] = true end
        for _, o in ipairs(D.ores or {}) do gathered[o[1]] = true end
        for _, m in ipairs(D.mobs or {}) do
            for _, d in ipairs(m[7] or {}) do gathered[d[1]] = true end
        end
    end
    if D.vendorBuy and D.vendorBuy[id] then return false end
    return gathered[id] == true or IsMaterial(id)
end
local IsDrop = Pocket.IsDrop

-- the professions the Crafts view can be narrowed to: { key, name }, by name
function Pocket.Professions()
    local seen, list = {}, {}
    for _, r in ipairs(D.recipes or {}) do
        local k = r[2]
        if k and not seen[k] and FG.PROF and FG.PROF[k] and k ~= "SMELT" then
            seen[k] = true
            list[#list + 1] = { key = k, name = L[FG.PROF[k].name] }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

---------------------------------------------------------------------------
-- The scan
---------------------------------------------------------------------------
local function Listed(id) return FG.ListedQuantity and FG:ListedQuantity(id) end

-- the items to search. crafts: every craft listed at the last full scan, the most profitable first; with "all" the professions take turns,
-- so each gets its share of the searches. drops: every drop listed, the most gold listed first (nothing under DROP_MIN in all).
function Pocket.Candidates(mode, prof, max)
    max = max or Pocket.MAX
    local ids = {}
    if mode == "drops" then
        local list, seen = {}, {}
        local function Try(id)
            if seen[id] then return end
            seen[id] = true
            local q = Listed(id)
            local p = q and q > 0 and FG:GetPrice(id)
            if p and p * q >= Pocket.DROP_MIN and IsDrop(id) then list[#list + 1] = { id = id, v = p * q } end
        end
        for _, r in ipairs(D.recipes or {}) do for _, g in ipairs(r[11] or {}) do Try(g[1]) end end
        for _, h in ipairs(D.herbs or {}) do Try(h[1]) end
        for _, o in ipairs(D.ores or {}) do Try(o[1]) end
        for _, m in ipairs(D.mobs or {}) do for _, d in ipairs(m[7] or {}) do Try(d[1]) end end
        table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.id < b.id end)
        for i = 1, math.min(#list, max) do ids[i] = list[i].id end
        return ids
    end
    local by, order, seen = {}, {}, {}
    for _, r in ipairs(D.recipes or {}) do
        local id = r[4]
        if id and not seen[id] then
            seen[id] = true
            local rr = CraftRecipe(id)
            local q = rr and Listed(id)
            if q and q > 0 and (prof == nil or prof == "all" or rr[2] == prof) then
                local e = FG:EvalRecipe(rr)
                local k = rr[2] or "?"
                if not by[k] then by[k] = {}; order[#order + 1] = k end
                by[k][#by[k] + 1] = { id = id, profit = e and e.profit, listed = q }
            end
        end
    end
    for _, k in ipairs(order) do
        table.sort(by[k], function(a, b)
            if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
            if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
            if a.listed ~= b.listed then return a.listed > b.listed end
            return a.id < b.id
        end)
    end
    table.sort(order)
    local i = 1
    while #ids < max do                                -- (the professions take turns: the best of each, then the next of each, ...)
        local any = false
        for _, k in ipairs(order) do
            local e = by[k][i]
            if e and #ids < max then ids[#ids + 1] = e.id; any = true end
        end
        if not any then break end
        i = i + 1
    end
    return ids
end

-- mode "crafts" (prof: a profession key, or "all") or "drops"
function FG:StartScoutScan(mode, prof)
    mode = mode == "drops" and "drops" or "crafts"
    if not self.ahOpen then self:Print(L["Open the Auction House first."]); return end
    if self.scan then self:Print(L["A scan is already running."]); return end
    local ids = Pocket.Candidates(mode, prof)
    if #ids == 0 then
        if mode == "drops" then self:Print(L["Scouting needs a full scan first: it searches the drops that scan found listed for 10 gold or more."])
        else self:Print(L["Scouting needs a full scan first: it searches the crafts that scan found listed."]) end
        return
    end
    self:StartTargetedScan(ids)
    local s = self.scan
    if s and s.kind == "targeted" then
        s.watch, s.watchMode = {}, mode
        if mode == "drops" then
            self:Print((L["Scouting: searching %d drops for their sellers, the most gold listed first (about a second each)."]):format(#s.queue))
        else
            self:Print((L["Scouting: searching %d crafts for their sellers, the most profitable first (about a second each)."]):format(#s.queue))
        end
    end
end
FG.StartWatchScan = function(self) return self:StartScoutScan("crafts", "all") end      -- (the old name)

-- your own name, as an auction's seller would be written
local function Me()
    return UnitName and UnitName("player")
end

-- one search answered: note who posts it. kind "item" (key = the itemKey) or "commodity" (key = the itemID); n results.
function Pocket.Take(s, id, kind, key, n)
    if not (s and s.watch and id) then return end
    local sellers, total = {}, 0
    local me = Me()
    local api = C_AuctionHouse
    for i = 1, math.min(n or 0, Pocket.ROWS) do
        local info
        if kind == "commodity" then info = api.GetCommoditySearchResultInfo(key, i)
        else info = api.GetItemSearchResultInfo(key, i) end
        if info then
            local q = info.quantity or 1
            total = total + q
            local buy = kind == "commodity" and info.unitPrice and info.unitPrice * q or info.buyoutAmount
            local owners = info.owners
            if not info.containsOwnerItem and buy and buy > 0 and type(owners) == "table" then
                -- (a commodity row can be several sellers at one price: the units are shared out between them)
                local cnt = #owners
                for _, who in ipairs(owners) do
                    if type(who) == "string" and who ~= "" and who ~= "player" and who ~= me then
                        local e = sellers[who]
                        if not e then e = { 0, 0, 0, nil }; sellers[who] = e end
                        e[1] = e[1] + q / math.max(cnt, 1)
                        e[2] = e[2] + 1
                        e[3] = e[3] + buy / math.max(cnt, 1)
                        local each = buy / q
                        if not e[4] or each < e[4] then e[4] = each end
                    end
                end
            end
        end
    end
    s.watch[id] = { s = sellers, q = total }
end

-- a search that came back empty (after its retries): nobody posts it now
function Pocket.Empty(s, id)
    if s and s.watch and id and s.watch[id] == nil then s.watch[id] = { s = {}, q = 0 } end
end

-- the scan ended (done, or cut short): keep what it read
function Pocket.Save(s)
    if not (s and s.watch) then return end
    local st = Store(s.ah)
    local now = time()
    local n = 0
    for id, w in pairs(s.watch) do
        for _, e in pairs(w.s) do
            e[1] = math.floor(e[1] + 0.5)
            e[3] = math.floor(e[3] + 0.5)
            e[4] = e[4] and math.floor(e[4] + 0.5) or 0
        end
        st.items[id] = { t = now, q = w.q, s = w.s }
        n = n + 1
    end
    for id, it in pairs(st.items) do
        if not it.t or now - it.t > KEEP then st.items[id] = nil end
    end
    local mode = s.watchMode or "crafts"
    if n > 0 then st.modes[mode] = { t = now, n = n } end
    st.t, st.n = nil, nil                           -- (the first version's single time and count)
    FG.db.sellerProbe = nil                         -- (the one-off check of a full scan's seller names: no longer used)
    local sellers = Pocket.Sellers(mode, "all", s.ah)
    if mode == "drops" then
        FG:Print((L["Scouting: %d drops searched, %d sellers listing a mass amount. See the Scouting page."]):format(n, #sellers))
    else
        FG:Print((L["Scouting: %d crafts searched, %d sellers noted. See the Scouting page."]):format(n, #sellers))
    end
end

-- when a mode was last scanned: time, items searched (nil: never)
function Pocket.LastScan(mode, kind)
    local st = Stored(kind)
    local m = st and st.modes and st.modes[mode]
    if m then return m.t, m.n end
    if mode == "crafts" and st and st.t then return st.t, st.n end
    return nil
end

---------------------------------------------------------------------------
-- What the sellers make
---------------------------------------------------------------------------
-- what one item fetches: its market price (the last full scan), after the cut. A seller's own asking price says nothing of what it sells for.
local function NetEach(id)
    local p = FG:GetPrice(id)
    return p and p * (1 - FG.AH_CUT) or nil
end
Pocket.NetEach = NetEach

-- what one craft costs you to make, each (nil when a reagent has no price), and its recipe
local function CostEach(id)
    local r = CraftRecipe(id)
    if not r then return nil, nil end
    local e = FG:EvalRecipe(r)
    if not e or not e.cost then return nil, r end
    return e.cost / math.max(r[5] or 1, 1), r
end
Pocket.CostEach = CostEach

-- the median units a seller of an item lists
local function Median(it)
    local u = {}
    for _, e in pairs(it.s or {}) do u[#u + 1] = e[1] end
    if #u == 0 then return 0, 0 end
    table.sort(u)
    local m = #u % 2 == 1 and u[(#u + 1) / 2] or (u[#u / 2] + u[#u / 2 + 1]) / 2
    return m, #u
end

-- a seller's listing of a drop that counts: a mass amount (worth DROP_MIN at the market price, and NORM times the median seller when
-- there are three sellers or more). Returns its market value, or nil.
function Pocket.MassDrop(it, e, id)
    local p = FG:GetPrice(id)
    if not p then return nil end
    local value = e[1] * p
    if value < Pocket.DROP_MIN then return nil end
    local med, n = Median(it)
    if n >= 3 and e[1] < Pocket.NORM * med then return nil end
    return value
end
local MassDrop = Pocket.MassDrop

-- does an item belong to the view: crafts (of a profession, or "all") or drops
local function InView(id, mode, prof)
    if mode == "drops" then return IsDrop(id) end
    local r = CraftRecipe(id)
    return r ~= nil and (prof == nil or prof == "all" or r[2] == prof)
end

-- every seller in a view. Each: name, auctions, units, kinds, listed, profit, seen, top (the item they post most), topA, several.
--   crafts: listed = what they ask in all; profit = what their crafts fetch at the market price after the cut, less your cost to make
--           them (nil when none has both); several = a mass producer (Pocket.MASS auctions or more)
--   drops:  only their mass listings; listed = what those are worth at the market price; profit = that after the cut; several = true
function Pocket.Sellers(mode, prof, kind)
    mode = mode == "drops" and "drops" or "crafts"
    local st = Stored(kind)
    local by, list = {}, {}
    if not st then return list, nil end
    local per = {}                                  -- (crafts: the profit of one of each, worked out once)
    for id, it in pairs(st.items or {}) do
        if InView(id, mode, prof) then
            for who, e in pairs(it.s or {}) do
                local value = mode == "crafts" or MassDrop(it, e, id)
                if value then
                    local x = by[who]
                    if not x then
                        x = { name = who, auctions = 0, units = 0, kinds = 0, listed = 0, seen = 0, topA = 0, topV = 0 }
                        by[who] = x
                        list[#list + 1] = x
                    end
                    x.auctions = x.auctions + e[2]
                    x.units = x.units + e[1]
                    x.kinds = x.kinds + 1
                    if (it.t or 0) > x.seen then x.seen = it.t end
                    if mode == "drops" then
                        x.listed = x.listed + value
                        x.profit = (x.profit or 0) + value * (1 - FG.AH_CUT)
                        if value > x.topV then x.top, x.topA, x.topV = id, e[1], value end
                    else
                        x.listed = x.listed + e[3]
                        if e[2] > x.topA or (e[2] == x.topA and id < (x.top or math.huge)) then x.top, x.topA = id, e[2] end
                        if per[id] == nil then
                            local c, net = CostEach(id), NetEach(id)
                            per[id] = (c and net) and (net - c) or false
                        end
                        if per[id] then x.profit = (x.profit or 0) + per[id] * e[1] end
                    end
                end
            end
        end
    end
    for _, x in ipairs(list) do x.several = mode == "drops" or x.auctions >= Pocket.MASS end
    table.sort(list, function(a, b)
        local pa, pb = a.profit or -math.huge, b.profit or -math.huge
        if pa ~= pb then return pa > pb end
        if a.listed ~= b.listed then return a.listed > b.listed end
        return a.name < b.name
    end)
    return list, st
end

-- one seller's items in a view: id, units, auctions, each (their average asking price), lowest, listed, market (the market price, each),
-- t (searched), and
--   crafts: cost (yours, each), profit (all of them, at the market price), known, r
--   drops:  share (of all units listed of it), median (units the median seller lists), profit (worth after the cut)
function Pocket.Seller(name, mode, prof, kind)
    mode = mode == "drops" and "drops" or "crafts"
    local st = Stored(kind)
    local rows = {}
    if not st then return rows end
    for id, it in pairs(st.items or {}) do
        local e = it.s and it.s[name]
        if e and InView(id, mode, prof) then
            local each = e[1] > 0 and e[3] / e[1] or e[4]
            local row = { id = id, units = e[1], auctions = e[2], listed = e[3], lowest = e[4], each = each, t = it.t, market = FG:GetPrice(id) }
            if mode == "drops" then
                local value = MassDrop(it, e, id)
                if value then
                    row.share = (it.q or 0) > 0 and e[1] / it.q or nil
                    row.median = Median(it)
                    row.profit = value * (1 - FG.AH_CUT)
                    rows[#rows + 1] = row
                end
            else
                local cost, r = CostEach(id)
                local net = NetEach(id)
                row.cost, row.r = cost, r
                row.profit = (cost and net) and ((net - cost) * e[1]) or nil
                row.known = r and FG.IsCraftKnown and FG:IsCraftKnown(r) or false
                rows[#rows + 1] = row
            end
        end
    end
    table.sort(rows, function(a, b)
        local pa, pb = a.profit or -math.huge, b.profit or -math.huge
        if pa ~= pb then return pa > pb end
        return a.id < b.id
    end)
    return rows
end
