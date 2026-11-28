-- Capitalism!: core logic (database, price resolution, profit maths, events, slash commands)
local ADDON, FG = ...
local D = FG.Data

-- WoW Forever is a retail-style client: item APIs live in C_Item, and there is no skill list.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
FG.GetItemInfo = GetItemInfo

-- the version is the one in Capitalism.toc (## Version), so there is only one place to change it
do
    local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, v = false, nil
    if meta then ok, v = pcall(meta, ADDON, "Version") end
    FG.version = (ok and v) or "2.2.0"
end
FG.AH_CUT = 0.05                              -- auction house cut
FG.OWN_FRESH_SECONDS = 6 * 3600               -- own scan counts as "fresh" for this long
FG.SCARCE = { [249427] = true, [249428] = true, [249429] = true } -- Pristine Leather / Hide / Scale

FG.PROF_ORDER = { "LW", "ENG", "ALC", "BS", "TAI", "COOK" }
-- line = the game's skill line id (the same in every language)
FG.PROF = {
    LW   = { name = "Leatherworking", line = 165 },
    ENG  = { name = "Engineering",    line = 202 },
    ALC  = { name = "Alchemy",        line = 171 },
    BS   = { name = "Blacksmithing",  line = 164 },
    TAI  = { name = "Tailoring",      line = 197 },
    COOK = { name = "Cooking",        line = 185 },
}
FG.LINE = { Skinning = 393, Herbalism = 182, Mining = 186 }

local NAME_TO_LINE = {
    Skinning = 393, Herbalism = 182, Mining = 186, Leatherworking = 165, Engineering = 202,
    Alchemy = 171, Blacksmithing = 164, Tailoring = 197, Cooking = 185,
}

local QUALITY_COLORS = {
    [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000",
}

local defaults = {
    source = "auto",          -- auto | own | auctionator
    prices = {},              -- [itemId] = { p = lowestUnitBuyout, q = quantityListed }
    scanTime = nil,
    scanKind = nil,
    autoShow = true,          -- open the window together with the Auction House
    showButton = true,        -- "Capitalism!" button on the Auction House
    noDataPopup = true,       -- "needs Auction House data" popup
    lockPos = false,          -- lock the window position
    tooltipPrice = true,      -- show the Auction House price in item tooltips
    hideThin = false,         -- hide items whose Auction House price looks parked or manipulated
    minimapButton = true,     -- the button on the minimap that opens the window (MinimapButton.lua)
    minimapPos = 200,         -- where it sits round the minimap: degrees, 0 = right, counter-clockwise
    scale = 1.0,              -- window scale
    pos = nil,
    ui = {
        tab = 1,
        sub = { 1, 1, 1 },
        onlySkill = false,
        hideElites = false,
        hideDungeons = true,
        hideLosses = true,
        sort = {},
    },
}

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
-- Secret values: in combat (and in some places) the game hands out some numbers - your speed, your facing, your position - as "secret"
-- values that an add-on may not compare or calculate with (doing so is an error, every time). FG.Plain gives back the values it was given,
-- with every secret one replaced by nil, so the caller simply skips that moment: FG.Plain(GetUnitSpeed("player")).
local isSecret = rawget(_G, "issecretvalue")
function FG.Plain(a, b, c, d)
    if isSecret then
        if isSecret(a) then a = nil end
        if isSecret(b) then b = nil end
        if isSecret(c) then c = nil end
        if isSecret(d) then d = nil end
    end
    return a, b, c, d
end

function FG:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Capitalism!|r " .. tostring(msg))
end

function FG.FormatMoney(c, plain)
    if c == nil then return "|cff888888?|r" end
    local neg = c < 0
    if neg then c = -c end
    c = math.floor(c + 0.5)
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local k = c % 100
    local out
    if plain then
        out = (g > 0 and (g .. "g ") or "") .. ((g > 0 or s > 0) and (s .. "s ") or "") .. k .. "c"
    else
        local parts = {}
        if g > 0 then parts[#parts + 1] = "|cffffd700" .. g .. "g|r" end
        if g > 0 or s > 0 then parts[#parts + 1] = "|cffc7c7cf" .. s .. "s|r" end
        parts[#parts + 1] = "|cffeda55f" .. k .. "c|r"
        out = table.concat(parts, " ")
    end
    if neg then out = "-" .. out end
    return out
end

-- The player's faction, read from the game: 1 = Alliance, 2 = Horde, nil = unknown. Nothing assumes one of them.
function FG:PlayerFaction()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    if f == "Alliance" then return 1 end
    if f == "Horde" then return 2 end
    return nil
end

-- Item names. The game only knows an item's name once its data is loaded, and an item that has just come into the bags (or one never
-- seen this session) often is not: asking then gives nothing. So a missing name is asked for (RequestLoadItemDataByID), and when it
-- arrives (GET_ITEM_INFO_RECEIVED) it is kept in db.itemNames - the next session knows it at once - and the open views are drawn
-- again (FG:ItemNamesChanged). Until then the name from the shipped data, or "Item #id", stands in.
local namePending = {}

local function KnownName(id)
    local name = GetItemInfo and GetItemInfo(id)
    if not name and C_Item and C_Item.GetItemNameByID then
        local ok, n = pcall(C_Item.GetItemNameByID, id)
        if ok then name = n end
    end
    if name == "" then name = nil end
    return name
end

function FG:ItemName(id)
    if id == nil then return "?" end
    local name = KnownName(id)
    if name then
        local cache = FG.db and FG.db.itemNames
        if cache and cache[id] and cache[id] ~= name then cache[id] = name end      -- (a renamed item)
        return name
    end
    name = D.names[id] or (FG.db and FG.db.itemNames and FG.db.itemNames[id])
    if type(id) == "number" and not namePending[id] and C_Item and C_Item.RequestLoadItemDataByID then
        namePending[id] = true
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
    return name or ("Item #" .. tostring(id))
end

-- a name asked for has arrived: keep it, and draw the open lists again (once, a moment after the last one)
local namesDirty
function FG:OnItemNameArrived(id, ok)
    if not (id and namePending[id] == true) then return end
    if ok == false then namePending[id] = "unknown" return end     -- (the server does not know this item: not asked again)
    namePending[id] = nil
    local name = KnownName(id)
    if name and FG.db then
        if not D.names[id] then
            FG.db.itemNames = FG.db.itemNames or {}
            FG.db.itemNames[id] = name
        end
    end
    if namesDirty then return end
    namesDirty = true
    C_Timer.After(0.3, function()
        namesDirty = false
        if FG.ItemNamesChanged then FG:ItemNamesChanged() end
    end)
end

-- what shows item names, drawn again when names arrive
function FG:ItemNamesChanged()
    if self.Tracker and self.Tracker.RefreshNames then pcall(self.Tracker.RefreshNames) end
    if self.FarmRun and self.FarmRun.RefreshNames then pcall(self.FarmRun.RefreshNames) end
    local M = self.M
    if M and M.frame and M.frame:IsShown() and M.current and M.pages and M.pages[M.current] then
        local obj = M.pages[M.current].obj
        if obj and obj.Refresh then pcall(obj.Refresh, obj, "names") end      -- "names": a quiet redraw, no opening animation
    end
end

function FG:ItemIcon(id)
    if GetItemInfoInstant then
        local _, _, _, _, icon = GetItemInfoInstant(id)
        if icon then return icon end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

function FG:ColoredItemName(id, quality)
    local name = self:ItemName(id)
    local q
    if GetItemInfo and id then
        local _, _, qq = GetItemInfo(id)
        q = qq
    end
    q = q or quality or 1
    return "|c" .. (QUALITY_COLORS[q] or QUALITY_COLORS[1]) .. name .. "|r"
end

function FG:ZoneName(z)
    if D.zones[z] then return D.zones[z] end
    if C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, z)
        if ok and name and name ~= "" then return name end
    end
    return "Forever zone #" .. tostring(z)
end

function FG:ZoneList(zones, maxShown)
    if not zones or #zones == 0 then return "-" end
    local out = {}
    for i, z in ipairs(zones) do
        if maxShown and i > maxShown then
            out[#out + 1] = "+" .. (#zones - maxShown) .. " more"
            break
        end
        out[#out + 1] = self:ZoneName(z)
    end
    return table.concat(out, ", ")
end

function FG.SkinSkillFor(level)
    if level <= 10 then return 1 end
    if level <= 20 then return level * 10 - 100 end
    return level * 5
end

---------------------------------------------------------------------------
-- Player skills
---------------------------------------------------------------------------
-- Skill ranks keyed by skill line id. The Forever client has no skill list
-- (GetNumSkillLines is nil), so professions are read with GetProfessions.
function FG:RefreshSkills()
    local t = {}
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local ok, a, b, c, d, e = pcall(GetProfessions)
        if ok then
            for _, idx in pairs({ a, b, c, d, e }) do
                if idx then
                    local _, _, rank, _, _, _, line = GetProfessionInfo(idx)
                    if line then t[line] = rank end
                end
            end
        end
    end
    if next(t) == nil and type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        for i = 1, GetNumSkillLines() do
            local name, isHeader, _, rank = GetSkillLineInfo(i)
            if name and not isHeader and NAME_TO_LINE[name] then t[NAME_TO_LINE[name]] = rank end
        end
    end
    self.skills = t
    return t
end

-- line: a skill line id such as FG.LINE.Skinning or FG.PROF.LW.line. Returns nil if not learned.
function FG:SkillRank(line)
    if not self.skills then self:RefreshSkills() end
    return self.skills[line]
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------
function FG:AuctionatorAvailable()
    return Auctionator and Auctionator.API and Auctionator.API.v1
        and Auctionator.API.v1.GetAuctionPriceByItemID and true or false
end

function FG:AuctionatorPrice(id)
    if not self:AuctionatorAvailable() then return nil end
    local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ADDON, id)
    if ok and type(p) == "number" and p > 0 then return p end
    return nil
end

function FG:OwnPrice(id)
    local e = self.db.prices[id]
    if e and e.p and e.p > 0 then return e.p, e.q end
    return nil
end

function FG:OwnFresh()
    return self.db.scanTime ~= nil and (time() - self.db.scanTime) < self.OWN_FRESH_SECONDS
end

-- Age of Auctionator's data in days (probed with a few common items), or nil if unknown.
function FG:AuctionatorAgeDays()
    if not self:AuctionatorAvailable() then return nil end
    local now = GetTime()
    if self.atrAgeCache and now - self.atrAgeCache.t < 30 then return self.atrAgeCache.v end
    local v
    local fn = Auctionator.API.v1.GetAuctionAgeByItemID
    if fn then
        for _, id in ipairs({ 2770, 2318, 4306, 2589 }) do   -- Copper Ore, Light Leather, Silk Cloth, Linen Cloth
            local ok, age = pcall(fn, ADDON, id)
            if ok and type(age) == "number" then v = age; break end
        end
    end
    self.atrAgeCache = { t = now, v = v }
    return v
end

-- Returns price (copper, per unit) and a tag: "own" (your scan) | "atr" (Auctionator). Nothing is shipped with the
-- addon: without a scan or Auctionator there is simply no price.
function FG:GetPrice(id)
    local src = self.db.source
    local order
    if src == "own" then
        order = { "own" }
    elseif src == "auctionator" then
        order = { "atr", "own" }
    else
        -- auto: whichever of our own scan and Auctionator's data is fresher goes first
        local ownAge = self.db.scanTime and ((time() - self.db.scanTime) / 86400) or nil
        local atrAge = self:AuctionatorAgeDays()
        if ownAge and (not atrAge or ownAge <= atrAge) then
            order = { "own", "atr" }
        else
            order = { "atr", "own" }
        end
    end
    for _, o in ipairs(order) do
        local p
        if o == "own" then p = self:OwnPrice(id)
        else p = self:AuctionatorPrice(id) end
        if p and p > 0 then return p, o end
    end
    return nil
end

-- Cost of one reagent: the cheaper of the vendor price and the auction house
function FG:ReagentPrice(id)
    local ah, tag = self:GetPrice(id)
    local vb = D.vendorBuy[id]
    if vb and (not ah or vb < ah) then return vb, "vendor" end
    return ah, tag
end

-- Average price per unit for buying `qty` units by walking the listings of the last full scan, cheapest first (nil when the
-- scan has no listings for the item, when prices come from Auctionator, or when a vendor sells it without limit).
-- What is beyond the listed supply is priced at the dearest listing plus 25%.
function FG:LadderAverage(id, qty)
    if not qty or qty <= 0 or self.db.source == "auctionator" or D.vendorBuy[id] then return nil end
    local e = self.db.prices[id]
    local l = e and e.l
    if not l or #l < 2 then return nil end
    local cost, need = 0, qty
    for i = 1, #l, 2 do
        local take = math.min(need, l[i + 1])
        cost = cost + take * l[i]
        need = need - take
        if need <= 0 then break end
    end
    if need > 0 then cost = cost + need * l[#l - 1] * 1.25 end
    return cost / qty
end

function FG:ListedQuantity(id)
    local _, q = self:OwnPrice(id)
    return q
end

-- Is the Auction House price of an item a market price? Few units listed, or a price on few units that is far above what the
-- item costs to make or the vendor pays, looks like a parked or manipulated listing.
--   returns nil (trusted, or nothing to judge by), or "thin" / "spike", and the number of units listed
-- unitCost: what one unit costs to make (optional). Only judged against the player's own scan, which knows the quantities.
FG.TRUST_MIN_LISTED = 4      -- 3 or fewer units listed is not a market
FG.TRUST_SPIKE = 25          -- on 10 units or fewer, a price over this many times the cost / vendor price is distrusted
function FG:PriceTrust(id, unitCost)
    local price, tag = self:GetPrice(id)
    if not price or tag ~= "own" then return nil end
    local listed = self:ListedQuantity(id)
    if not listed then return nil end
    if listed < self.TRUST_MIN_LISTED then return "thin", listed end
    if listed <= 10 then
        local vendor = self:VendorSellPrice(id, nil) or 0
        if price > self.TRUST_SPIKE * math.max(unitCost or 0, vendor, 1) then return "spike", listed end
    end
    return nil, listed
end

-- a warning icon after a price that is not trusted
local WARN = " |TInterface\\DialogFrame\\DialogAlertIcon:13:13|t"
function FG.TrustMark(status)
    return status and WARN or ""
end

function FG.TrustText(status, listed)
    if status == "thin" then
        return "Only " .. (listed or "a few") .. " listed: the price may be parked or manipulated, so profit uses the vendor price."
    elseif status == "spike" then
        return "The price on the " .. (listed or "few") .. " units listed is far above what this costs to make: it looks manipulated, so profit uses the vendor price."
    end
end

-- Is there any auction data (your scan or Auctionator) to work with?
function FG:HasLiveData()
    if self.db.scanTime then return true end
    if self:AuctionatorAvailable() then
        local probe = self:AuctionatorPrice(2770) or self:AuctionatorPrice(2318) -- Copper Ore / Light Leather
        if probe then return true end
    end
    return false
end

function FG:SourceDescription()
    local src = self.db.source
    local parts = {}
    if self.db.scanTime and src ~= "auctionator" then
        local age = time() - self.db.scanTime
        local txt
        if age < 120 then txt = "just now"
        elseif age < 7200 then txt = math.floor(age / 60) .. " min ago"
        elseif age < 172800 then txt = math.floor(age / 3600) .. " h ago"
        else txt = math.floor(age / 86400) .. " d ago" end
        parts[#parts + 1] = "own scan " .. txt
    end
    if self:AuctionatorAvailable() and src ~= "own" then parts[#parts + 1] = "Auctionator" end
    if #parts == 0 then return "no price data yet: run a Full Scan" end
    return table.concat(parts, " + ")
end

local SOURCE_ORDER = { "auto", "own", "auctionator" }
local SOURCE_LABEL = { auto = "Auto", own = "Own scan", auctionator = "Auctionator" }
function FG:SourceLabel() return SOURCE_LABEL[self.db.source] or "Auto" end
function FG:CycleSource()
    local cur = 1
    for i, s2 in ipairs(SOURCE_ORDER) do if s2 == self.db.source then cur = i end end
    cur = cur % #SOURCE_ORDER + 1
    if SOURCE_ORDER[cur] == "auctionator" and not self:AuctionatorAvailable() then
        cur = cur % #SOURCE_ORDER + 1
    end
    self.db.source = SOURCE_ORDER[cur]
end

---------------------------------------------------------------------------
-- Crafting / vendor flip maths
---------------------------------------------------------------------------
-- The shipped data already carries each item's vendor sell price; only ask the game for items it lacks.
function FG.ItemInfo(id)
    -- this client has C_Item.GetItemInfo (the global GetItemInfo can be missing): the same values, in the same order
    local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if f then return f(id) end
end

function FG:VendorSellPrice(itemId, baked)
    if baked and baked > 0 then return baked end
    local _, _, _, _, _, _, _, _, _, _, sell = FG.ItemInfo(itemId)
    if sell and sell > 0 then return sell end
    return 0
end

-- Returns a table describing one recipe at current prices, or nil if a reagent has no price.
function FG:EvalRecipe(r)
    local cost = 0
    local lines = {}
    for i, g in ipairs(r[11]) do
        local p, tag = self:ReagentPrice(g[1])
        if not p then return nil end
        cost = cost + p * g[2]
        lines[i] = { id = g[1], qty = g[2], price = p, tag = tag }
    end
    local itemId, yield = r[4], r[5]
    local ahUnit = self:GetPrice(itemId)
    local sell, profit, margin
    local vend = self:VendorSellPrice(itemId, r[6]) * yield
    local trust
    if ahUnit then
        trust = self:PriceTrust(itemId, cost / math.max(yield, 1))
        -- a price that is not a market price is not what the item will sell for: the vendor price is
        sell = trust and vend or ahUnit * yield * (1 - self.AH_CUT)
        profit = sell - cost
        margin = cost > 0 and (profit / cost * 100) or 0
    end
    return {
        r = r, cost = cost, lines = lines,
        ahUnit = ahUnit, sell = sell, profit = profit, margin = margin, trust = trust,
        listed = ahUnit and self:ListedQuantity(itemId) or nil,
        vendor = vend, vprofit = vend - cost,
        vmargin = cost > 0 and ((vend - cost) / cost * 100) or 0,
        perDay = self:SoldPerDay(itemId),
    }
end

---------------------------------------------------------------------------
-- Skinning
---------------------------------------------------------------------------
function FG:EvalMob(m)
    local ev, scarce = 0, 0
    local drops = {}
    local anyTrust
    for _, d in ipairs(m[7]) do
        local p, tag = self:GetPrice(d[1])
        if p then
            local trust = self:PriceTrust(d[1], nil)
            if trust then                                   -- a parked or manipulated price: the vendor price is what it is worth
                anyTrust = trust
                p = self:VendorSellPrice(d[1], nil) or 0
            end
            local v = d[2] * d[3] * p * (1 - self.AH_CUT)
            ev = ev + v
            if self.SCARCE[d[1]] then scarce = scarce + v end
            drops[#drops + 1] = { id = d[1], rate = d[2], stack = d[3], price = p, value = v, tag = tag }
        end
    end
    table.sort(drops, function(a, b) return a.value > b.value end)
    local isDungeon = false
    for _, z in ipairs(m[4]) do if D.instances[z] then isDungeon = true end end
    return {
        m = m, ev = ev, scarce = scarce, drops = drops, trust = anyTrust,
        skill = FG.SkinSkillFor(m[3]), dungeon = isDungeon, elite = (m[5] == 1 or m[5] == 2),
    }
end

---------------------------------------------------------------------------
-- Gathering
---------------------------------------------------------------------------
function FG:EvalGather(entry)
    local id, objs = entry[1], entry[2]
    local best, minSkill
    for _, o in ipairs(objs) do
        if not best or o[4] > best[4] then best = o end
        if o[4] > 0 and (not minSkill or o[2] < minSkill) then minSkill = o[2] end
    end
    local sorted = {}
    for _, o in ipairs(objs) do sorted[#sorted + 1] = o end
    table.sort(sorted, function(a, b) return a[4] > b[4] end)
    local zones, seen = {}, {}
    for i = 1, math.min(#sorted, 3) do
        for _, z in ipairs(sorted[i][3]) do
            if not seen[z] then seen[z] = true; zones[#zones + 1] = z end
        end
    end
    local price, tag = self:GetPrice(id)
    local trust, rawPrice
    if price then
        trust = self:PriceTrust(id, nil)
        if trust then
            rawPrice = price
            local vendor = self:VendorSellPrice(id, nil) or 0
            if vendor > 0 then price = vendor end           -- ranked by what it is really worth, flagged in the list
        end
    end
    return {
        id = id, objs = sorted, price = price, tag = tag, trust = trust, rawPrice = rawPrice,
        skill = minSkill or 0, bonus = (best and best[4] < 0.5) or false,
        zones = zones, listed = self:ListedQuantity(id),
    }
end

---------------------------------------------------------------------------
-- Events / slash
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
FG.eventFrame = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
-- Events that may not exist in every client are registered defensively (an unknown event name is an error).
for _, name in ipairs({
    "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "GET_ITEM_INFO_RECEIVED",
    "REPLICATE_ITEM_LIST_UPDATE", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
    "AUCTION_ITEM_LIST_UPDATE",   -- only the old Classic auction house uses this one
}) do
    pcall(ev.RegisterEvent, ev, name)
end

ev:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        -- the addon used to be called Capitalism: carry its saved settings and prices over once
        if next(CapitalismDB or {}) == nil and type(ForeverGoldDB) == "table" then
            CapitalismDB = ForeverGoldDB
        end
        CapitalismDB = CapitalismDB or {}
        CopyDefaults(CapitalismDB, defaults)
        if CapitalismDB.source == "snapshot" then CapitalismDB.source = "auto" end   -- the snapshot no longer exists
        FG.db = CapitalismDB
    elseif event == "PLAYER_LOGIN" then
        FG:RefreshSkills()
        if FG.RegisterAuctionator then FG:RegisterAuctionator() end
    elseif event == "SKILL_LINES_CHANGED" or event == "SPELLS_CHANGED" then
        FG:RefreshSkills()
    elseif event == "AUCTION_HOUSE_SHOW" then
        if FG.OnAuctionHouseShow then FG:OnAuctionHouseShow() end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if FG.OnAuctionHouseClosed then FG:OnAuctionHouseClosed() end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        if FG.OnReplicateUpdate then FG:OnReplicateUpdate() end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        if FG.OnCommodityResults then FG:OnCommodityResults(arg1) end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        if FG.OnItemResults then FG:OnItemResults(arg1) end
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        if FG.OnAuctionListUpdate then FG:OnAuctionListUpdate() end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        FG:OnItemNameArrived(arg1, ...)
        if FG.OnItemInfo then FG:OnItemInfo() end
    end
end)

SLASH_CAPITALISM1 = "/capitalism"
SLASH_CAPITALISM2 = "/cap"
SlashCmdList["CAPITALISM"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "scan" then
        if FG.StartFullScan then FG:StartFullScan() end
    elseif msg:find("^spell") then
        -- /cap spell <spell id>: what the game's tooltip says about a recipe (tools, cast time) - for checking the data
        local sid = tonumber(msg:match("(%d+)"))
        if not sid then FG:Print("Use /cap spell <spell id>, for example /cap spell 3501"); return end
        local lines = FG.SpellLines and FG.SpellLines(sid) or {}
        if #lines == 0 then FG:Print("No tooltip for spell " .. sid .. " (it may not be loaded yet: try again).") return end
        FG:Print("Spell " .. sid .. ":")
        for _, l in ipairs(lines) do print("  " .. tostring(l)) end
        local tools = FG.ParseTools and FG.ParseTools(lines) or {}
        FG:Print("Tools read: " .. (#tools > 0 and table.concat(tools, ", ") or "none"))
    elseif msg == "route" or msg == "route stop" then
        if FG.RouteActive and FG:RouteActive() then
            FG:RouteStop()
            FG:Print("Route stopped.")
        else
            FG:Print("No route is being followed. Open the Professions tab and press Follow.")
        end
    elseif msg == "flights" then
        local k = FG.db.flightKnown and FG.db.flightKnown[(UnitGUID and UnitGUID("player")) or "player"] or {}
        local names = {}
        for name in pairs(k) do names[#names + 1] = name end
        table.sort(names)
        FG:Print(("Flight points learned from your flight map: %d%s"):format(#names, #names > 0 and (": " .. table.concat(names, ", ")) or ". Open a flight map (talk to a flight master) to teach the addon."))
    elseif msg:find("^npc") then
        -- /cap npc <npc id>: where we and QuestieDB (if installed) place an NPC - for checking the data
        local id = tonumber(msg:match("(%d+)"))
        if not id then FG:Print("Use /cap npc <npc id>, for example /cap npc 11557"); return end
        local function Show(label, list)
            if not list or #list == 0 then FG:Print("  " .. label .. ": no coordinates"); return end
            for _, sp in ipairs(list) do
                FG:Print(("  %s: %s (%s)  %.1f, %.1f"):format(label, FG:ZoneName(sp[1]) or "?", tostring(sp[1]), sp[3], sp[4]))
            end
        end
        local nm = rawget(_G, "NpcDB") and NpcDB.name and NpcDB.name(id)
        FG:Print("NPC " .. id .. (nm and (" - " .. nm) or "") .. ":")
        Show("Capitalism!", D.npcSpots and D.npcSpots[id])
        Show("QuestieDB", FG.QuestieSpots and FG:QuestieSpots(id))
        if not rawget(_G, "NpcDB") then FG:Print("  (QuestieDB is not installed or not loaded)") end
    elseif msg:find("^model") then
        local nums = {}
        for n in msg:gmatch("%-?[%d%.]+") do nums[#nums + 1] = tonumber(n) end
        FG.db.portrait = FG.db.portrait or {}
        local c = FG.db.portrait
        if #nums == 0 then c.scale, c.x, c.y, c.z = nil, nil, nil, nil
        else c.scale, c.x, c.y, c.z = nums[1], nums[2], nums[3], nums[4] end
        if FG.ApplyPortraitCamera then FG:ApplyPortraitCamera() end
        FG:Print(("Portrait camera: distance %s, x %s, y %s, z %s  (/cap model alone resets it)"):format(
            tostring(c.scale or 1.55), tostring(c.x or 0), tostring(c.y or 0), tostring(c.z or 0)))
    elseif msg == "guidecmp" then
        -- our routes next to Wowhead's step-by-step guides (Data_Spawns.lua: FG.Data.guideCmp), priced with the same scan
        local rev = {}
        for id, nm in pairs(FG.Data.names or {}) do rev[nm:lower()] = id end
        local out = {}
        local function Money(c) return FG.FormatMoney(c or 0, true) end
        for _, pr in ipairs(FG.Data.levelingProfs or {}) do
            local key = pr[1]
            local steps = FG.Data.guideCmp and FG.Data.guideCmp[key]
            if steps then
                local recs = {}
                for _, r in ipairs(FG:LevelRecipes(key)) do recs[r.name:lower()] = r end
                -- Wowhead's guide: what the materials cost, and what the products leave over for a vendor
                local produced, buyQty, unknown, crafts = {}, {}, {}, 0
                local sale = 0
                for _, st in ipairs(steps) do
                    crafts = crafts + st[4]
                    for _, m in ipairs(st[5]) do
                        local id = rev[m[2]:lower()]
                        if not id then unknown[#unknown + 1] = m[2]
                        else
                            local covered = math.min(m[1], produced[id] or 0)       -- made earlier in the guide: not bought
                            produced[id] = (produced[id] or 0) - covered
                            buyQty[id] = (buyQty[id] or 0) + (m[1] - covered)
                        end
                    end
                    local rec = recs[st[3]:lower()]
                    if rec and rec.product and rec.product > 0 then
                        produced[rec.product] = (produced[rec.product] or 0) + st[4] * (rec.yield or 1)
                    end
                end
                local mats = 0
                for id, q in pairs(buyQty) do
                    local unit = FG:LadderAverage(id, q) or FG:ReagentPrice(id)
                    if unit then mats = mats + unit * q else unknown[#unknown + 1] = FG:ItemName(id) end
                end
                for id, q in pairs(produced) do sale = sale + (FG:VendorSellPrice(id, nil) or 0) * q end
                local ok, plan = pcall(FG.LevelPlan, FG, key, 1, 300, { vendor = true, drops = true })
                local rec = { guideCrafts = crafts, guideMaterials = Money(mats), guideVendorSale = Money(sale), guideNet = Money(mats - sale),
                              unknownNames = table.concat(unknown, "; ") }
                if ok and plan then
                    local ourMats = plan.total - (plan.fees or 0) - (plan.toolCost or 0)
                    rec.ourCrafts, rec.ourMaterials, rec.ourFees, rec.ourTools = plan.crafts, Money(ourMats), Money(plan.fees), Money(plan.toolCost)
                    rec.ourVendorSale, rec.ourNet = Money(plan.vendorValue), Money(ourMats - plan.vendorValue)
                    rec.ourAHValue = Money(plan.ahValue)
                    local lines = {}
                    for _, stp in ipairs(plan.steps) do
                        if not stp.gap then
                            lines[#lines + 1] = ("%d-%d %s x%d (%s)"):format(stp.s0, stp.s1, stp.rec.name, stp.crafts, Money(stp.cost))
                        end
                    end
                    rec.ourSteps = lines
                end
                local gl = {}
                for _, st in ipairs(steps) do gl[#gl + 1] = ("%d-%d %s x%d"):format(st[1], st[2], st[3], st[4]) end
                rec.guideSteps = gl
                out[key] = rec
            end
        end
        FG.db.guideCmp = out
        FG:Print("guidecmp done: /reload to write CapitalismDB.guideCmp to disk.")
    elseif msg == "planstats" or msg == "planstats debug" then
        -- how often the leveling plan was made again this session, and how long that took; "debug" prints every plan as it is made
        local s = FG.planStats or { made = 0, kept = 0, ms = 0, maxMs = 0 }
        FG:Print(("Leveling plans this session: %d made (%.0f ms on average, longest %.0f ms), %d kept after a bag change."):format(
            s.made, s.made > 0 and s.ms / s.made or 0, s.maxMs, s.kept))
        if msg == "planstats debug" then
            FG.db.planDebug = not FG.db.planDebug or nil
            FG:Print("Printing each plan as it is made: " .. (FG.db.planDebug and "on" or "off"))
        end
    elseif msg == "perf" then
        -- how long the planner takes (milliseconds), cold and warm: written to CapitalismDB.perf (read it after /reload)
        local out = {}
        local function T(label, fn)
            local t0 = debugprofilestop()
            local ok, err = pcall(fn)
            out[#out + 1] = ("%-34s %7.1f ms%s"):format(label, debugprofilestop() - t0, ok and "" or (" ERROR " .. tostring(err)))
        end
        for _, pr in ipairs(FG.Data.levelingProfs or {}) do
            local key = pr[1]
            T("recipes " .. key, function() FG:LevelRecipes(key) end)
        end
        for _, pr in ipairs(FG.Data.levelingProfs or {}) do
            local key = pr[1]
            T("plan cold " .. key, function() FG:LevelPlan(key, 1, 300, { vendor = true, drops = true }) end)
            T("plan warm " .. key, function() FG:LevelPlan(key, 1, 300, { vendor = true, drops = true }) end)
        end
        for _, key in ipairs({ "mining", "herbalism", "skinning" }) do
            T("gather cold " .. key, function() FG:GatherPlan(key, 1, 300, { scratch = true }) end)
            T("gather warm " .. key, function() FG:GatherPlan(key, 1, 300, { scratch = true }) end)
        end
        if FG.M and FG.M.Ensure then T("modern window build", function() FG.M.Ensure() end) end
        FG.db.perf = out
        FG:Print("perf done: /reload to write CapitalismDB.perf to disk.")
    elseif msg == "priceaudit" then
        -- where the costs of the leveling routes come from: written to CapitalismDB.priceAudit (read it after /reload)
        local out = { scanAgeHours = FG.db.scanTime and (time() - FG.db.scanTime) / 3600 or -1, source = FG.db.source, items = 0 }
        for _ in pairs(FG.db.prices or {}) do out.items = out.items + 1 end
        for _, pr in ipairs(FG.Data.levelingProfs or {}) do
            local key = pr[1]
            local ok, plan = pcall(FG.LevelPlan, FG, key, 1, 300, { vendor = true, drops = true })
            local rec = { }
            if ok and plan then
                rec.total, rec.fees, rec.tools, rec.crafts, rec.steps = plan.total, plan.fees, plan.toolCost, plan.crafts, #plan.steps
                local partial, unpriced, top = 0, {}, {}
                for _, st in ipairs(plan.steps) do if st.partial then partial = partial + 1 end end
                for _, m in ipairs(FG:LevelMaterials(plan, nil)) do
                    local base, tag = FG:ReagentPrice(m.id)
                    local unit = FG:LevelUnitPrice(m.id, true)
                    if not base then unpriced[#unpriced + 1] = FG:ItemName(m.id) .. " x" .. m.qty
                    else
                        local e = FG.db.prices[m.id]
                        top[#top + 1] = { cost = (unit or base) * m.qty, line = ("%s x%d: unit %s (lowest %s, %s, listed %s, ladder %s)"):format(
                            FG:ItemName(m.id), m.qty, FG.FormatMoney(unit or base, true), FG.FormatMoney(base, true), tag or "?",
                            tostring(e and e.q), (e and e.l) and "yes" or "no") }
                    end
                end
                table.sort(top, function(x, y) return x.cost > y.cost end)
                rec.partialSteps, rec.unpriced = partial, unpriced
                rec.top = {}
                for i = 1, math.min(5, #top) do rec.top[i] = top[i].line end
            else
                rec.error = tostring(plan)
            end
            out[key] = rec
        end
        FG.db.priceAudit = out
        FG:Print("priceaudit done: /reload to write CapitalismDB.priceAudit to disk.")
    elseif msg == "simall" then
        -- the gathering routes for every race, written to CapitalismDB.simLog (read it after /reload): for checking the starting zones
        local races = { "Human", "Dwarf", "Gnome", "NightElf", "Orc", "Troll", "Tauren", "Scourge", "SkyborneAlliance", "SkyborneHorde" }
        local out = {}
        for _, race in ipairs(races) do
            FG.testRace = race
            for _, key in ipairs({ "mining", "herbalism", "skinning" }) do
                local ok, plan = pcall(FG.GatherPlan, FG, key, 1, 300, { scratch = true })
                local lines = {}
                if ok and plan then
                    for i, st in ipairs(plan.steps) do
                        if i > 9 then break end
                        if st.train then
                            lines[#lines + 1] = ("TRAIN %s: %s (%s)"):format(st.rankName, st.trainer and st.trainer.name or "?", st.zone or "?")
                        elseif st.node then
                            lines[#lines + 1] = ("%s %d-%d [%s] %s"):format(st.node.name, st.s0, st.s1,
                                (st.zones and st.zones[1]) and FG:ZoneName(st.zones[1]) or "any", st.node.levels and ("lvl " .. st.node.levels) or "")
                        end
                    end
                else
                    lines[1] = "ERROR " .. tostring(plan)
                end
                out[race .. "/" .. key] = lines
            end
        end
        FG.testRace = nil
        FG.db.simLog = out
        FG:Print("simall done: /reload to write CapitalismDB.simLog to disk.")
    elseif msg:find("^gather") then
        local key = msg:match("^gather%s+(%S+)") or "mining"
        local plan = FG.GatherPlan and FG:GatherPlan(key, 1, 300)
        local rows = FG.Data[key == "herbalism" and "herbs" or "ores"]
        local first = rows and rows[1] and rows[1][2] and rows[1][2][1]
        FG:Print(("gather %s: nodes=%s steps=%d rows=%s first=%s req=%s rate=%s"):format(key, tostring(plan and plan.nodes), plan and #plan.steps or -1,
            tostring(rows and #rows), tostring(first and first[1]), tostring(first and first[2]), tostring(first and first[4])))
    elseif msg == "selftest" then
        if FG.SelfTest then FG:SelfTest() end
    elseif msg == "legs" then
        FG.db.legsDebug = FG.FarmRun.DebugLegs()
        FG:Print("Legs written to the saved variables (legsDebug).")
    elseif msg == "mask" then
        -- how much of each zone's map is the zone itself (the game's continent map decides)
        local out = {}
        for zone in pairs(FG.Data.terrainPrior or {}) do
            local map = FG:MapIDForZone(zone)
            local m = map and FG.Terrain.ZoneMask(map)
            if m then
                local n = 0
                for i = 0, m.n * m.n - 1 do n = n + m.cells[i] end
                out[#out + 1] = ("%s %d%%"):format(FG:ZoneName(zone), math.floor(n * 100 / (m.n * m.n)))
            else
                out[#out + 1] = (FG:ZoneName(zone) or tostring(zone)) .. " none"
            end
        end
        table.sort(out)
        FG.db.maskDebug = table.concat(out, "; ")
        FG:Print("Zone masks: " .. FG.db.maskDebug:sub(1, 240) .. " ... (written to the saved variables)")
    elseif msg == "dir export" then
        if FG.Dir then FG:Print(("%d auctioneers written to the saved variables (reload to save them)."):format(FG.Dir.ExportAuctioneers())) end
    elseif msg == "dir" then
        if FG.Dir then FG:Print(FG.Dir.Stats()) end
    elseif msg == "ledger test" then
        if FG.LedgerSelfTest then FG:LedgerSelfTest() end
    elseif msg:find("^detect") then
        -- /cap detect on|off: "Node detected" / "Herb detected" on a gathering route. The game names the vein or herb you are next to (about 10
        -- yards) through its soft target for interaction, which is only on for a gamepad by default: this turns it on for keyboard and mouse
        -- (the game setting SoftTargetInteract), and off puts back what it was.
        local want = msg:match("^detect%s+(%a+)")
        local cur = GetCVar and GetCVar("SoftTargetInteract")
        if want == "on" then
            if cur ~= "3" then FG.db.softInteractWas = cur end
            if SetCVar then SetCVar("SoftTargetInteract", "3") end
            FG:Print("Node detection on: walking up to a vein or a herb of your route shows \"Node detected\" (the game's interact targeting is on for keyboard and mouse now; /cap detect off puts it back).")
        elseif want == "off" then
            if SetCVar then SetCVar("SoftTargetInteract", FG.db.softInteractWas or "1") end
            FG.db.softInteractWas = nil
            FG:Print("Node detection off: the game's interact targeting is back to how it was.")
        else
            FG:Print(("Node detection is %s. Use /cap detect on or /cap detect off."):format((cur == "2" or cur == "3") and "on" or "off"))
        end
    elseif msg:find("^terrain spread") then
        -- /cap terrain spread <yards>: how far round you the ground counts as walkable while you walk (0 = only the ground you walk on)
        local v = tonumber(msg:match("(%d+)"))
        if v then FG.db.terrainSpread = math.max(0, math.min(80, v)) end
        local now = FG.Terrain and FG.Terrain.SpreadYards and FG.Terrain.SpreadYards() or 0
        FG:Print(("Map data: the ground within %d yards of you counts as walkable while you walk%s. Use /cap terrain spread <0-80>."):format(now,
            now == 0 and " (off: only the ground you walk on)" or ""))
    elseif msg == "terrain" or msg == "mapdata" then
        if FG.TerrainUI then FG.TerrainUI.Toggle() end
    elseif msg == "minimap" then
        FG.db.minimapButton = not (FG.db.minimapButton ~= false)
        if FG.UpdateMinimapButton then FG:UpdateMinimapButton() end
        FG:Print("Minimap button " .. (FG.db.minimapButton and "shown." or "hidden. Type /cap minimap to show it again."))
    elseif msg == "setup" or msg == "style" then
        if FG.ShowSetup then FG:ShowSetup() end
    elseif msg == "reset" then
        FG.db.pos = nil
        if FG.ResetPosition then FG:ResetPosition() end
        FG:Print("Window position reset.")
    elseif msg == "clear" then
        FG.db.prices = {}
        FG.db.history, FG.db.historyTime = nil, nil
        FG.db.scanTime = nil
        FG:Print("Stored scan data and sales history cleared; run a Full Scan to get prices again.")
        if FG.RefreshUI then FG:RefreshUI() end
    elseif msg == "auto" then
        FG.db.autoShow = not FG.db.autoShow
        FG:Print("Auto-open with the Auction House: " .. (FG.db.autoShow and "on" or "off"))
    elseif msg == "help" or msg == "?" then
        FG:Print("/cap - open or close the window anywhere (scans and Purchase still need the Auction House)")
        FG:Print("/cap scan - run a full Auction House scan")
        FG:Print("/cap model <distance> <x> <y> <z> - adjust how the NPC head is framed in the recipe dialog")
        FG:Print("/cap auto - toggle opening automatically with the Auction House")
        FG:Print("/cap reset - reset window position;  /cap clear - forget stored scan data")
    else
        if FG.ToggleUI then FG:ToggleUI(true) end
    end
end
