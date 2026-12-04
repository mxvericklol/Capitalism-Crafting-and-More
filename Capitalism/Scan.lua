-- Capitalism!: auction house scanning.
-- WoW Forever uses the retail-style auction house (C_AuctionHouse), so:
--   * Full Scan   = C_AuctionHouse.ReplicateItems()  (server allows it once every 15 minutes)
--   * Targeted    = one search per item (commodity or item search), throttled
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local floor = math.floor
local function clamp(x, lo, hi) if x < lo then return lo elseif x > hi then return hi end return x end
-- A full scan is read a slice at a time: as many auctions as fit in READ_BUDGET_MS of a frame (at least READ_MIN), so a fast computer
-- reads a big Auction House in a second or two and a slow one keeps its frame rate.
local READ_BUDGET_MS, READ_MIN, READ_MAX = 8, 200, 20000
local FULL_TIMEOUT = 120      -- seconds to wait for the server to answer a full scan
local ITEM_TIMEOUT = 6        -- seconds to wait for one item search
local REPLICATE_COOLDOWN = 15 * 60

FG.scan = nil
FG.status = ""
FG.modernAH = (C_AuctionHouse ~= nil and C_AuctionHouse.ReplicateItems ~= nil)

function FG:SetStatus(text)
    self.status = text or ""
    if self.UpdateStatus then self:UpdateStatus() end
end

function FG:ScanBusy() return self.scan ~= nil end

---------------------------------------------------------------------------
-- Faction and neutral Auction Houses
---------------------------------------------------------------------------
-- The Auction Houses of Gadgetzan, Booty Bay and Everlook (and Forever's Auctioneer Quickcoin) list other auctions than the ones in
-- the faction capitals, so each kind keeps its own data: the prices, the sales history and the daily prices, and the time of its
-- last scan. The set in use sits in the usual fields of the saved table (db.prices, db.scanTime, ...), where every price reader
-- looks; the other one is parked in db.ahSets[kind]. Switching moves a few table references, nothing is copied or worked out.
--   db.ahMode   - your choice on the Economy page ("faction" | "neutral")
--   db.ahActive - the set in the usual fields now: your choice, or while an Auction House is open, that Auction House's own kind
-- A scan always goes into the set of the Auction House it read.
local SET_FIELDS = { "prices", "suffixPrices", "scanTime", "scanKind", "history", "historyTime", "priceDays" }

function FG:AHActive() return (self.db and self.db.ahActive) or "faction" end
function FG:AHMode() return (self.db and self.db.ahMode) or "faction" end

-- the time of the last scan of a set, in use or parked (nil: never scanned)
function FG:AHScanTime(kind)
    local db = self.db
    if not db then return nil end
    if kind == self:AHActive() then return db.scanTime end
    return db.ahSets and db.ahSets[kind] and db.ahSets[kind].scanTime
end

-- put set `kind` in the usual fields and park the other one. Returns true when it moved.
local function SwapSet(db, kind)
    local cur = db.ahActive or "faction"
    if cur == kind then return false end
    db.ahSets = db.ahSets or {}
    local park = {}
    for _, f in ipairs(SET_FIELDS) do park[f] = db[f] end
    db.ahSets[cur] = park
    local take = db.ahSets[kind] or {}
    for _, f in ipairs(SET_FIELDS) do db[f] = take[f] end
    db.ahSets[kind] = nil
    db.prices = db.prices or {}
    db.ahActive = kind
    return true
end

-- use the data of this kind of Auction House everywhere (prices, lists, routes). Returns true when it changed.
function FG:UseAHSet(kind)
    if not self.db or (kind ~= "faction" and kind ~= "neutral") then return false end
    if not SwapSet(self.db, kind) then return false end
    if self.PriceMemoReset then self:PriceMemoReset() end
    self.bestCache = nil
    if self.RefreshUI then self:RefreshUI() end
    return true
end

-- the Economy page's switch: your choice, kept. At an open Auction House of the other kind it shows your choice too (a scan there
-- still goes into that Auction House's own set).
function FG:SetAHMode(kind)
    if not self.db or (kind ~= "faction" and kind ~= "neutral") then return end
    self.db.ahMode = kind
    self:UseAHSet(kind)
end

-- the set the saved data had at logout is in the usual fields; the one chosen is put there (ADDON_LOADED)
function FG:AHSetsLoaded()
    if not self.db then return end
    SwapSet(self.db, self:AHMode())
end

-- Which kind of Auction House is open: the auctioneer you are talking to. Known auctioneers (Data_Vendors.lua: faction "AH" is
-- friendly to both factions, a neutral Auction House) decide; another one counts as a faction Auction House when the game names its
-- faction (Alliance or Horde) and as neutral when it has none. Returns kind, how ("npc" | "faction" | "unknown").
local auctioneerKind
function FG:DetectAHKind()
    if not auctioneerKind then
        auctioneerKind = {}
        for _, a in ipairs(D.auctioneers or {}) do
            if a[3] == "AH" then auctioneerKind[a[1]] = "neutral"
            elseif a[3] == "A" or a[3] == "H" then auctioneerKind[a[1]] = "faction" end
        end
    end
    local guid = UnitGUID and UnitGUID("npc")
    if type(guid) == "string" then
        local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")      -- Creature-0-server-instance-zone-npcId-spawn
        id = (kind == "Creature") and tonumber(id) or nil
        if id and auctioneerKind[id] then return auctioneerKind[id], "npc" end
    end
    if UnitExists and UnitExists("npc") then
        local f = UnitFactionGroup and UnitFactionGroup("npc")
        if f == "Alliance" or f == "Horde" then return "faction", "faction" end
        return "neutral", "faction"
    end
    return "faction", "unknown"
end

-- AUCTION_HOUSE_SHOW (Core.lua, before the pages hear of it): the open Auction House's own data is used while it is open
function FG:AHArrive()
    local kind, how = self:DetectAHKind()
    self.ahKind, self.ahKindHow = kind, how
    if self:UseAHSet(kind) then
        self:Print(kind == "neutral"
            and L["Neutral Auction House: its own prices are used while it is open (scans here keep them apart from your faction's)."]
            or L["Faction Auction House: its own prices are used while it is open (scans here keep them apart from the neutral ones)."])
    end
end

-- AUCTION_HOUSE_CLOSED: back to your choice
function FG:AHLeave()
    self.ahKind = nil
    self:UseAHSet(self:AHMode())
end

-- run fn with set `kind` in the usual fields (a scan's results go into the set of the Auction House it read), then put back the
-- set that was in use
local function WithSet(self, kind, fn)
    local before = self:AHActive()
    local moved = kind and kind ~= before and SwapSet(self.db, kind)
    local ok, err = pcall(fn)
    if moved then SwapSet(self.db, before) end
    if not ok then error(err, 0) end
end

---------------------------------------------------------------------------
-- Collecting results
---------------------------------------------------------------------------
-- Price ladders: for the materials of the leveling recipes the scan also keeps the listings (cheapest first, grouped into
-- at most 8 price steps) so the planner can price a big purchase by walking up the listings instead of assuming every unit
-- costs the lowest price.
local MAX_STEPS, STEP_BAND = 8, 1.10
local ladderItems
local function LadderWanted(id)
    if not ladderItems then
        ladderItems = {}
        for _, rows in pairs(D.leveling or {}) do
            for _, r in ipairs(rows) do
                for _, g in ipairs(r[11]) do ladderItems[g[1]] = true end
                if r[8] and r[8] > 0 then ladderItems[r[8]] = true end
            end
        end
    end
    return ladderItems[id]
end

local function PackLadder(raw)          -- raw = { unit1, qty1, unit2, qty2, ... } in any order  ->  { p1, q1, p2, q2, ... }
    local idx = {}
    for i = 1, #raw, 2 do idx[#idx + 1] = i end
    table.sort(idx, function(a, b) return raw[a] < raw[b] end)
    local out, steps = {}, 0
    local startP, sumP, sumQ
    local function Close()
        if sumQ and sumQ > 0 then
            out[#out + 1] = floor(sumP / sumQ + 0.5)
            out[#out + 1] = sumQ
        end
    end
    for _, i in ipairs(idx) do
        local unit, qty = raw[i], raw[i + 1]
        if not startP or (unit > startP * STEP_BAND and steps < MAX_STEPS) then
            if startP then Close() end
            steps = steps + 1
            startP, sumP, sumQ = unit, 0, 0
        end
        sumP = sumP + unit * qty
        sumQ = sumQ + qty
    end
    Close()
    return out
end

-- band: 1 short (<30 min), 2 medium (<2 h), 3 long (<12 h), 4 very long (up to 48 h); nil when unknown
-- Every listing is kept while the scan runs (e.raw = { unit1, qty1, ... }); Settle turns them into the stored price.
local function AddResult(result, itemId, unit, qty, band)
    local e = result[itemId]
    if not e then
        e = { p = unit, q = qty, b = { 0, 0, 0, 0 }, raw = {} }
        result[itemId] = e
    else
        e.q = e.q + qty
        if unit < e.p then e.p = unit end
    end
    band = band or 3
    e.b[band] = e.b[band] + qty
    local raw = e.raw
    raw[#raw + 1] = unit
    raw[#raw + 1] = qty
end

-- The price of an item is not its single cheapest listing, which one stray auction can drag far down: it is the average of the
-- cheapest ROBUST_UNITS units (all of them when fewer are listed). The cheapest listing is kept as m ("buy now") when it is lower.
-- c = units listed at up to MARKET_BAND x that price: the units a buyer takes first (Sales.lua counts sales from them).
local ROBUST_UNITS, MARKET_BAND = 5, 1.15
local function Settle(itemId, e)
    local raw = e.raw
    if not raw or #raw < 2 then e.m, e.c = e.p, e.q; return end
    local idx = {}
    for i = 1, #raw, 2 do idx[#idx + 1] = i end
    table.sort(idx, function(a, b) return raw[a] < raw[b] end)
    local need, sum, got = math.min(e.q, ROBUST_UNITS), 0, 0
    for _, i in ipairs(idx) do
        local take = math.min(need - got, raw[i + 1])
        sum, got = sum + take * raw[i], got + take
        if got >= need then break end
    end
    e.m = raw[idx[1]]
    e.p = got > 0 and sum / got or e.m
    local cap, c = e.p * MARKET_BAND, 0
    for _, i in ipairs(idx) do
        if raw[i] > cap then break end
        c = c + raw[i + 1]
    end
    e.c = c
    if LadderWanted(itemId) then e.l = raw end
    e.raw = nil
end

FG.ScanSettle = Settle                  -- (for tests)

local function Stored(e, ladder)
    local p = floor(e.p + 0.5)
    local m = e.m and floor(e.m + 0.5) or p
    return { p = p, m = (m < p) and m or nil, q = e.q, l = ladder and e.l and PackLadder(e.l) or nil }
end

-- Gear with a random suffix ("of the Bear", "of the Eagle") shares one item id; its price depends on the suffix. For weapons and
-- armour the scan reads the link too and keeps a price per suffix: result.suffix[id][suffix] = { cheapest, units }.
local isGear = {}
local function Gear(id)
    local g = isGear[id]
    if g == nil then
        g = false
        local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant      -- (once per item: isGear remembers the answer)
        if GetItemInfoInstant then
            local ok, _, _, _, _, _, classID = pcall(GetItemInfoInstant, id)
            g = ok and (classID == 2 or classID == 4) or false
        end
        isGear[id] = g
    end
    return g
end
local function SuffixOf(link)
    if type(link) ~= "string" then return nil end
    local sfx = link:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)")
    sfx = tonumber(sfx)
    if sfx and sfx ~= 0 then return sfx end
    return nil
end
FG.ItemSuffix = SuffixOf
local function AddSuffix(result, id, link, unit, qty)
    local sfx = SuffixOf(link)
    if not sfx then return end
    result.suffix = result.suffix or {}
    local t = result.suffix[id]
    if not t then t = {}; result.suffix[id] = t end
    local e = t[sfx]
    if not e then t[sfx] = { unit, qty } else e[2] = e[2] + qty; if unit < e[1] then e[1] = unit end end
end

-- full scan: one replicate entry (0-based index). The values are taken straight into locals: a table per auction would be 100,000
-- tables of garbage on a big Auction House.
local function ReadReplicate(i, result)
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, saleStatus, itemId = C_AuctionHouse.GetReplicateItemInfo(i)
    if not itemId or not count or count < 1 or not buyout or buyout < 1 then return end
    if saleStatus == 1 then return end
    local band
    if C_AuctionHouse.GetReplicateItemTimeLeft then
        local ok, tl = pcall(C_AuctionHouse.GetReplicateItemTimeLeft, i)
        if ok and type(tl) == "number" then band = clamp(tl + 1, 1, 4) end    -- Enum.AuctionHouseTimeLeftBand is 0-3
    end
    AddResult(result, itemId, buyout / count, count, band or 3)
    if Gear(itemId) and C_AuctionHouse.GetReplicateItemLink then
        local ok, link = pcall(C_AuctionHouse.GetReplicateItemLink, i)
        if ok then AddSuffix(result, itemId, link, buyout / count, count) end
    end
end

-- After the last auction of a full scan is read, the price of every item is worked out a slice per frame as well (7,000 items in
-- one frame was a stall of about a tenth of a second); Finish then stores them. Returns true when every item is done.
local function SettleSome(s)
    if not s.keys then
        s.keys, s.k, s.fresh = {}, 1, {}
        for id in pairs(s.result) do
            if type(id) == "number" then s.keys[#s.keys + 1] = id end       -- (result.suffix is the suffix prices, not an item)
        end
    end
    local t0 = debugprofilestop()
    local keys, result, fresh = s.keys, s.result, s.fresh
    while s.k <= #keys do
        local id = keys[s.k]
        local e = result[id]
        Settle(id, e)
        fresh[id] = Stored(e, true)
        s.k = s.k + 1
        if s.k % 50 == 0 and debugprofilestop() - t0 > READ_BUDGET_MS then return false end
    end
    return true
end

local function Finish(self, ok, msg)
    local s = self.scan
    self.scan = nil
    self.updater:Hide()
    if s and s.watch and self.Pocket then pcall(self.Pocket.Save, s) end      -- (Pocket Watcher: kept even when cut short)
    if ok and s then
        local n = 0
        WithSet(self, s.ah, function()                          -- (into the set of the Auction House the scan read)
        if s.kind == "full" then
            local fresh = s.fresh or {}                         -- (worked out a slice per frame: SettleSome)
            local suffix = s.result.suffix
            s.result.suffix = nil
            for id, e in pairs(s.result) do
                if not fresh[id] then Settle(id, e); fresh[id] = Stored(e, true) end
                n = n + 1
            end
            self.db.prices = fresh
            -- db.suffixPrices[id] = "suffix:price:units,..." (only items listed with more than one suffix: one suffix is the item price)
            local packed = {}
            for id, t in pairs(suffix or {}) do
                local parts, kinds = {}, 0
                for sfx, e in pairs(t) do kinds = kinds + 1; parts[#parts + 1] = sfx .. ":" .. floor(e[1] + 0.5) .. ":" .. e[2] end
                if kinds > 1 then packed[id] = table.concat(parts, ",") end
            end
            self.db.suffixPrices = packed
            if self.RecordScanHistory then self:RecordScanHistory(s.result, time()) end
            if self.RecordPriceDay then pcall(self.RecordPriceDay, self, fresh) end
        else
            for id, e in pairs(s.result) do
                Settle(id, e)
                self.db.prices[id] = Stored(e, false)
                n = n + 1
            end
        end
        self.db.scanTime = time()
        self.db.scanKind = s.kind
        end)
        if s.external then
            self:Print((L["Another addon's full scan was read too - %d item prices updated."]):format(n))
            self:SetStatus(("Full scan (from another addon): %d items"):format(n))
        else
            self:Print((L["Scan finished - %d item prices updated."]):format(n))
            self:SetStatus(("Scan finished: %d items"):format(n))
        end
    elseif msg and not (s and s.external) then
        self:Print(msg)
        self:SetStatus(msg)
    end
    if self.RefreshUI then self:RefreshUI() end
end

---------------------------------------------------------------------------
-- Full scan
---------------------------------------------------------------------------
function FG:StartFullScan()
    if not self.ahOpen then self:Print(L["Open the Auction House first."]); return end
    if self.scan then self:Print(L["A scan is already running."]); return end

    if not self.modernAH then self:Print(L["The Auction House is busy - try again in a moment."]); return end
    local last = self.db.lastReplicate
    if last and (time() - last) < REPLICATE_COOLDOWN then
        local left = REPLICATE_COOLDOWN - (time() - last)
        self:Print((L["Full scans are limited to once every 15 minutes - about %d min %d s left. Prices from your last scan are used meanwhile."]):format(floor(left / 60), left % 60))
        self:SetStatus("Full scan on cooldown - prices from your last scan are used")
        return
    end
    self.db.lastReplicate = time()
    self.scan = { kind = "full", mode = "modern", state = "waiting", t0 = GetTime(), result = {}, ah = self.ahKind or self:AHActive() }
    self.updater:Show()
    self:SetStatus("Full scan requested - waiting for the server (this can take a while)...")
    C_AuctionHouse.ReplicateItems()
end

-- A full scan that another addon (Auctionator and the like) asked for: the game answers every ReplicateItems call with the same list, so
-- the add-on reads it as well and keeps its prices up to date without a second request (the server allows one every 15 minutes).
-- It is noticed in two ways: the call itself (hooked, so the status shows at once) and the answer (REPLICATE_ITEM_LIST_UPDATE with no
-- scan of ours waiting, in case the call was missed).
local function ForeignScan(state, n)
    if FG.scan or not FG.ahOpen or not FG.modernAH then return end
    FG.db.lastReplicate = time()
    FG.scan = { kind = "full", mode = "modern", state = state, t0 = GetTime(), result = {}, external = true, n = n, i = 0,
                ah = FG.ahKind or FG:AHActive() }
    FG.updater:Show()
    if state == "reading" then FG:SetStatus(("Reading %d auctions from another addon's full scan..."):format(n))
    else FG:SetStatus("Another addon is running a full scan - reading it too...") end
end

if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.ReplicateItems then
    pcall(hooksecurefunc, C_AuctionHouse, "ReplicateItems", function() ForeignScan("waiting") end)
end

function FG:OnReplicateUpdate()
    local s = self.scan
    if not s then
        local n = C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems()
        local recent = self.db.scanTime and (time() - self.db.scanTime) < 60
        if n and n >= 200 and not recent and (not self.lastForeign or GetTime() - self.lastForeign > 30) then
            self.lastForeign = GetTime()
            ForeignScan("reading", n)
        end
        return
    end
    if s.mode ~= "modern" or s.kind ~= "full" or s.state ~= "waiting" then return end
    local n = C_AuctionHouse.GetNumReplicateItems()
    if n and n > 0 then
        s.state = "reading"
        s.n, s.i = n, 0
        self:SetStatus(("Reading %d auctions..."):format(n))
    end
end

---------------------------------------------------------------------------
-- Targeted scan (one search per item)
---------------------------------------------------------------------------
function FG:StartTargetedScan(ids)
    if not self.ahOpen then self:Print(L["Open the Auction House first."]); return end
    if self.scan then self:Print(L["A scan is already running."]); return end
    local queue, seen = {}, {}
    for _, id in ipairs(ids or {}) do
        if not seen[id] then
            seen[id] = true
            local name = (FG.GetItemInfo and FG.GetItemInfo(id)) or D.names[id]
            if name then queue[#queue + 1] = { id = id, name = name } end
        end
    end
    if #queue == 0 then self:Print(L["Nothing to scan on this tab."]); return end
    self.scan = {
        kind = "targeted", mode = "modern",
        state = "send", queue = queue, qi = 1, page = 0, retry = 0, result = {}, t0 = GetTime(), ah = self.ahKind or self:AHActive(),
    }
    if C_Item and C_Item.RequestLoadItemDataByID then
        for i = 1, math.min(#queue, 300) do C_Item.RequestLoadItemDataByID(queue[i].id) end
    end
    self.updater:Show()
    self:SetStatus(("Scanning %d items..."):format(#queue))
end

local function NextItem(s)
    s.qi, s.page, s.retry, s.state = s.qi + 1, 0, 0, "send"
end

function FG:OnCommodityResults(itemID)
    local s = self.scan
    if not s or s.mode ~= "modern" or s.kind ~= "targeted" or s.state ~= "waiting" or s.cur ~= itemID then return end
    local n = C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
    if n > 0 then
        -- the rows come cheapest first: the first few are enough for the price (Settle)
        local raw, best, listed = {}, nil, 0
        for i = 1, math.min(n, 20) do
            local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
            if info and info.unitPrice and info.unitPrice > 0 then
                local k = #raw; raw[k + 1], raw[k + 2] = info.unitPrice, info.quantity or 1
                listed = listed + (info.quantity or 1)
                if not best or info.unitPrice < best then best = info.unitPrice end
            end
        end
        local qty = C_AuctionHouse.GetCommoditySearchResultsQuantity(itemID)
        if best then s.result[itemID] = { p = best, q = math.max(qty or 0, listed), raw = raw } end
        if s.watch and FG.Pocket then FG.Pocket.Take(s, itemID, "commodity", itemID, n) end
        NextItem(s)
    elseif s.retry < 2 then
        s.retry, s.state = s.retry + 1, "send"      -- the server sometimes answers empty before the data arrives
    else
        if s.watch and FG.Pocket then FG.Pocket.Empty(s, itemID) end
        NextItem(s)
    end
end

function FG:OnItemResults(itemKey)
    local s = self.scan
    if not s or s.mode ~= "modern" or s.kind ~= "targeted" or s.state ~= "waiting" then return end
    if type(itemKey) ~= "table" or itemKey.itemID ~= s.cur then return end
    local n = C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
    if n > 0 then
        local best, qty, raw = nil, 0, {}
        for i = 1, math.min(n, 50) do
            local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
            if info and info.buyoutAmount and info.buyoutAmount > 0 then
                local q = info.quantity or 1
                local unit = info.buyoutAmount / q
                qty = qty + q
                local k = #raw; raw[k + 1], raw[k + 2] = unit, q
                if not best or unit < best then best = unit end
            end
        end
        if best then s.result[s.cur] = { p = best, q = qty, raw = raw } end
        if s.watch and FG.Pocket then FG.Pocket.Take(s, s.cur, "item", itemKey, n) end
        NextItem(s)
    elseif s.retry < 2 then
        s.retry, s.state = s.retry + 1, "send"
    else
        if s.watch and FG.Pocket then FG.Pocket.Empty(s, s.cur) end
        NextItem(s)
    end
end

---------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------
local updater = CreateFrame("Frame")
updater:Hide()
FG.updater = updater

local function SortsPrice()
    if Enum and Enum.AuctionHouseSortOrder then
        return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    end
    return {}
end

updater:SetScript("OnUpdate", function()
    local s = FG.scan
    if not s then updater:Hide(); return end
    if not FG.ahOpen and s.state ~= "settling" then       -- (once every auction is read, closing the Auction House does not matter)
        Finish(FG, false, "Scan cancelled: the Auction House was closed.")
        return
    end

    if s.kind == "full" then
        if s.state == "waiting" then
            if GetTime() - s.t0 > FULL_TIMEOUT then
                if s.external then                     -- another addon's scan that never answered: nothing to say
                    FG.scan = nil
                    updater:Hide()
                    FG:SetStatus("")
                    return
                end
                FG.db.lastReplicate = nil
                Finish(FG, false, "No answer from the server for the full scan. If Auctionator (or another addon) already did a full scan in the last 15 minutes, the server ignores a second one - wait for the 15 minutes to pass and scan again.")
            end
        elseif s.state == "reading" then
            local t0 = debugprofilestop()
            local i, n, result, done = s.i, s.n, s.result, 0
            while i < n and done < READ_MAX do
                ReadReplicate(i, result)
                i, done = i + 1, done + 1
                if done >= READ_MIN and done % 100 == 0 and debugprofilestop() - t0 > READ_BUDGET_MS then break end
            end
            s.i = i
            if s.i >= s.n then s.state = "settling"; FG:SetStatus("Working out the prices...")
            else FG:SetStatus(("Reading auctions... %d%%"):format(floor(s.i / s.n * 100))) end
        elseif s.state == "settling" then
            if SettleSome(s) then Finish(FG, true) end
        end
        return
    end

    -- targeted
    if s.state == "send" then
        local item = s.queue[s.qi]
        if not item then
            Finish(FG, true)
            return
        end
        if C_AuctionHouse.IsThrottledMessageSystemReady() then
            s.state, s.tsent, s.cur = "waiting", GetTime(), item.id
            FG:SetStatus(("Scanning %d/%d: %s"):format(s.qi, #s.queue, item.name))
            C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(item.id), SortsPrice(), false)
        end
    elseif s.state == "waiting" then
        if GetTime() - s.tsent > ITEM_TIMEOUT then
            if s.retry < 1 then s.retry, s.state = s.retry + 1, "send" else NextItem(s) end
        end
    end
end)

---------------------------------------------------------------------------
-- Auctionator: refresh our window whenever its database updates
---------------------------------------------------------------------------
function FG:RegisterAuctionator()
    if self.atrRegistered then return end
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.RegisterForDBUpdate then
        local waiting = false
        local ok = pcall(Auctionator.API.v1.RegisterForDBUpdate, ADDON, function()
            if waiting then return end
            waiting = true
            C_Timer.After(2, function()
                waiting = false
                if FG.RefreshUI then FG:RefreshUI() end
            end)
        end)
        self.atrRegistered = ok and true or false
    end
end
