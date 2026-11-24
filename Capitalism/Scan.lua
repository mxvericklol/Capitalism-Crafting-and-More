-- Capitalism!: auction house scanning.
-- WoW Forever uses the retail-style auction house (C_AuctionHouse), so:
--   * Full Scan   = C_AuctionHouse.ReplicateItems()  (server allows it once every 15 minutes)
--   * Scan Tab    = one search per item (commodity or item search), throttled
-- The old Classic QueryAuctionItems API is kept as a fallback for clients that still use it.
local ADDON, FG = ...
local D = FG.Data

local floor = math.floor
local function clamp(x, lo, hi) if x < lo then return lo elseif x > hi then return hi end return x end
local CHUNK = 500             -- auctions read per frame during a full scan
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
local function AddResult(result, itemId, unit, qty, band)
    local e = result[itemId]
    if not e then
        e = { p = unit, q = qty, b = { 0, 0, 0, 0 } }
        result[itemId] = e
    else
        e.q = e.q + qty
        if unit < e.p then e.p = unit end
    end
    band = band or 3
    e.b[band] = e.b[band] + qty
    if LadderWanted(itemId) then
        local l = e.l
        if not l then l = {}; e.l = l end
        l[#l + 1] = unit
        l[#l + 1] = qty
    end
end

-- modern full scan: one replicate entry (0-based index)
local function ReadReplicate(i, result)
    local info = { C_AuctionHouse.GetReplicateItemInfo(i) }
    local count, buyout, saleStatus, itemId = info[3], info[10], info[16], info[17]
    if not itemId or not count or count < 1 or not buyout or buyout < 1 then return end
    if saleStatus == 1 then return end
    local band
    if C_AuctionHouse.GetReplicateItemTimeLeft then
        local ok, tl = pcall(C_AuctionHouse.GetReplicateItemTimeLeft, i)
        if ok and type(tl) == "number" then band = clamp(tl + 1, 1, 4) end    -- Enum.AuctionHouseTimeLeftBand is 0-3
    end
    AddResult(result, itemId, buyout / count, count, band or 3)
end

-- legacy full scan / targeted: one list entry (1-based index)
local function ReadLegacy(i, result, onlyId)
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, saleStatus, itemId = GetAuctionItemInfo("list", i)
    if not itemId or not count or count < 1 or not buyout or buyout < 1 then return end
    if saleStatus == 1 then return end
    if onlyId and itemId ~= onlyId then return end
    AddResult(result, itemId, buyout / count, count)
end

local function Finish(self, ok, msg)
    local s = self.scan
    self.scan = nil
    self.updater:Hide()
    if ok and s then
        local n = 0
        if s.kind == "full" then
            local fresh = {}
            for id, e in pairs(s.result) do fresh[id] = { p = floor(e.p + 0.5), q = e.q, l = e.l and PackLadder(e.l) or nil }; n = n + 1 end
            self.db.prices = fresh
            if self.RecordScanHistory then self:RecordScanHistory(s.result, time()) end
        else
            for id, e in pairs(s.result) do
                self.db.prices[id] = { p = floor(e.p + 0.5), q = e.q }
                n = n + 1
            end
        end
        self.db.scanTime = time()
        self.db.scanKind = s.kind
        if s.external then
            self:Print(("Another addon's full scan was read too - %d item prices updated."):format(n))
            self:SetStatus(("Full scan (from another addon): %d items"):format(n))
        else
            self:Print(("Scan finished - %d item prices updated."):format(n))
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
    if not self.ahOpen then self:Print("Open the Auction House first."); return end
    if self.scan then self:Print("A scan is already running."); return end

    if self.modernAH then
        local last = self.db.lastReplicate
        if last and (time() - last) < REPLICATE_COOLDOWN then
            local left = REPLICATE_COOLDOWN - (time() - last)
            self:Print(("Full scans are limited to once every 15 minutes - about %d min %d s left. Use 'Scan Tab' meanwhile."):format(floor(left / 60), left % 60))
            self:SetStatus("Full scan on cooldown - use 'Scan Tab'")
            return
        end
        self.db.lastReplicate = time()
        self.scan = { kind = "full", mode = "modern", state = "waiting", t0 = GetTime(), result = {} }
        self.updater:Show()
        self:SetStatus("Full scan requested - waiting for the server (this can take a while)...")
        C_AuctionHouse.ReplicateItems()
        return
    end

    -- legacy Classic auction house
    local canQuery, canMass = CanSendAuctionQuery()
    if not canQuery then self:Print("The Auction House is busy - try again in a moment."); return end
    if not canMass then
        self:Print("Full scans are limited to once every 15 minutes. Use 'Scan Tab' to refresh the items on screen.")
        self:SetStatus("Full scan on cooldown - use 'Scan Tab'")
        return
    end
    self.scan = { kind = "full", mode = "legacy", state = "waiting", t0 = GetTime(), result = {} }
    self.updater:Show()
    self:SetStatus("Full scan requested - waiting for the server...")
    QueryAuctionItems("", nil, nil, 0, false, -1, true)
end

-- A full scan that another addon (Auctionator and the like) asked for: the game answers every ReplicateItems call with the same list, so
-- the add-on reads it as well and keeps its prices up to date without a second request (the server allows one every 15 minutes).
-- It is noticed in two ways: the call itself (hooked, so the status shows at once) and the answer (REPLICATE_ITEM_LIST_UPDATE with no
-- scan of ours waiting, in case the call was missed).
local function ForeignScan(state, n)
    if FG.scan or not FG.ahOpen or not FG.modernAH then return end
    FG.db.lastReplicate = time()
    FG.scan = { kind = "full", mode = "modern", state = state, t0 = GetTime(), result = {}, external = true, n = n, i = 0 }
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

function FG:OnAuctionListUpdate()   -- legacy only
    local s = self.scan
    if not s or s.mode ~= "legacy" then return end
    if s.kind == "full" and s.state == "waiting" then
        local n = GetNumAuctionItems("list")
        if n and n > 0 then
            s.state = "reading"
            s.n, s.i = n, 1
            self:SetStatus(("Reading %d auctions..."):format(n))
        end
    elseif s.kind == "targeted" and s.state == "waiting" then
        local item = s.queue[s.qi]
        if not item then return end
        local n = GetNumAuctionItems("list") or 0
        for i = 1, n do ReadLegacy(i, s.result, item.id) end
        local perPage = NUM_AUCTION_ITEMS_PER_PAGE or 50
        if n >= perPage and s.page < 4 then
            s.page = s.page + 1
            s.state = "send"
        else
            s.qi, s.page, s.state = s.qi + 1, 0, "send"
        end
    end
end

---------------------------------------------------------------------------
-- Targeted scan (one search per item)
---------------------------------------------------------------------------
function FG:StartTargetedScan(ids)
    if not self.ahOpen then self:Print("Open the Auction House first."); return end
    if self.scan then self:Print("A scan is already running."); return end
    local queue, seen = {}, {}
    for _, id in ipairs(ids or {}) do
        if not seen[id] then
            seen[id] = true
            local name = (FG.GetItemInfo and FG.GetItemInfo(id)) or D.names[id]
            if name then queue[#queue + 1] = { id = id, name = name } end
        end
    end
    if #queue == 0 then self:Print("Nothing to scan on this tab."); return end
    self.scan = {
        kind = "targeted", mode = self.modernAH and "modern" or "legacy",
        state = "send", queue = queue, qi = 1, page = 0, retry = 0, result = {}, t0 = GetTime(),
    }
    if self.modernAH and C_Item and C_Item.RequestLoadItemDataByID then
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
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, 1)
        local qty = C_AuctionHouse.GetCommoditySearchResultsQuantity(itemID)
        if info and info.unitPrice and info.unitPrice > 0 then
            s.result[itemID] = { p = info.unitPrice, q = qty or info.quantity or 0 }
        end
        NextItem(s)
    elseif s.retry < 2 then
        s.retry, s.state = s.retry + 1, "send"      -- the server sometimes answers empty before the data arrives
    else
        NextItem(s)
    end
end

function FG:OnItemResults(itemKey)
    local s = self.scan
    if not s or s.mode ~= "modern" or s.kind ~= "targeted" or s.state ~= "waiting" then return end
    if type(itemKey) ~= "table" or itemKey.itemID ~= s.cur then return end
    local n = C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
    if n > 0 then
        local best, qty = nil, 0
        for i = 1, math.min(n, 50) do
            local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
            if info and info.buyoutAmount and info.buyoutAmount > 0 then
                local q = info.quantity or 1
                local unit = info.buyoutAmount / q
                qty = qty + q
                if not best or unit < best then best = unit end
            end
        end
        if best then s.result[s.cur] = { p = best, q = qty } end
        NextItem(s)
    elseif s.retry < 2 then
        s.retry, s.state = s.retry + 1, "send"
    else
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
    if not FG.ahOpen then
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
                Finish(FG, false, "No answer from the server for the full scan. If Auctionator (or another addon) already did a full scan in the last 15 minutes, the server ignores a second one - try 'Scan Tab', or set Prices to Auctionator.")
            end
        elseif s.state == "reading" then
            if s.mode == "modern" then
                local last = math.min(s.i + CHUNK - 1, s.n - 1)
                for i = s.i, last do ReadReplicate(i, s.result) end
                s.i = last + 1
                if s.i >= s.n then Finish(FG, true)
                else FG:SetStatus(("Reading auctions... %d%%"):format(floor(s.i / s.n * 100))) end
            else
                local last = math.min(s.i + CHUNK - 1, s.n)
                for i = s.i, last do ReadLegacy(i, s.result) end
                s.i = last + 1
                if s.i > s.n then Finish(FG, true)
                else FG:SetStatus(("Reading auctions... %d%%"):format(floor(s.i / s.n * 100))) end
            end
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
        if s.mode == "modern" then
            if C_AuctionHouse.IsThrottledMessageSystemReady() then
                s.state, s.tsent, s.cur = "waiting", GetTime(), item.id
                FG:SetStatus(("Scanning %d/%d: %s"):format(s.qi, #s.queue, item.name))
                C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(item.id), SortsPrice(), false)
            end
        elseif CanSendAuctionQuery() then
            s.state, s.tsent = "waiting", GetTime()
            FG:SetStatus(("Scanning %d/%d: %s"):format(s.qi, #s.queue, item.name))
            QueryAuctionItems(item.name, nil, nil, s.page, false, -1, false, true)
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
        local ok = pcall(Auctionator.API.v1.RegisterForDBUpdate, ADDON, function()
            if FG.RefreshUI then FG:RefreshUI() end
        end)
        self.atrRegistered = ok and true or false
    end
end
