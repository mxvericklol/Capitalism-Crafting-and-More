-- Capitalism!: the profit ledger (engine). The Modern Profit page (Modern/Profit.lua) shows it.
--
-- Crafting : every item you CREATE becomes a lot (how many, what its materials cost per piece). A lot's pieces are "Unsold" until they are
--            posted at the Auction House ("Auctioned") or sold to a vendor; then they are "Sold" and the profit is booked.
-- Auctions : the posting is remembered (item, how many, the price, how long). "A buyer has been found for your auction" in the chat sells it
--            at once (the price after the Auction House cut). The mailbox is the fallback: the "Auction successful" mail, when you collect its
--            money, sells a listing the chat never told us about (you were offline) and corrects the amount of one it did.
--            An "Auction expired" / "Auction cancelled" mail puts the pieces back to Unsold.
-- Routes   : every finished route run, and every session of the manual tracker, is booked with what it made.
-- Best earners: everything above is also summed per method (a crafted item, a route, an item gathered, a quest) for the ranking.
-- Lifetime profit = crafting profit + routes + tracker + quest gold. Items sold that were not crafted are kept apart (they were counted when
-- they were gathered, so counting them again would count them twice).
local ADDON, FG = ...
local LT = FG.L
local D = FG.Data
local floor = math.floor

-- copper value of ONE item: the Auction House price after the cut, or the vendor price if that is higher
function FG:ProfitUnitValue(id)
    local net = 0
    local ah = self:GetPrice(id)
    if ah then net = ah * (1 - self.AH_CUT) end
    local GetItemInfo = FG.GetItemInfo or (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    local sell = GetItemInfo and select(11, GetItemInfo(id))
    return math.max(net, sell or 0)
end

local DAYS_KEPT = 90
local RECENT_KEPT = 40
local DURATION_HOURS = { 12, 24, 48 }

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
function FG:Ledger()
    local db = self.db
    db.ledger = db.ledger or {}
    local L = db.ledger
    L.lots = L.lots or {}              -- { id, t, n, unit (cost of one piece), unsold, listed, sold, vendored, rev, profit, queued }
    L.auctions = L.auctions or {}      -- { id, name, qty, unit, t, expires, state = active|sold|expired|cancelled, net, paid, basis, picks = { {lot, n} } }
    L.earn = L.earn or {}              -- earn[kind][key] = { label, copper, n, id }
    L.days = L.days or {}              -- days["2026-11-24"] = { craft, route, tracker, quest, sold }
    L.recent = L.recent or {}          -- the latest bookings: { t, kind, label, copper }
    L.sessions = L.sessions or {}      -- sessions of the manual tracker
    L.seenMail = L.seenMail or {}
    return L
end

local function DayKey(t) return date("%Y-%m-%d", t or time()) end

local function Day(L, t)
    local k = DayKey(t)
    local d = L.days[k]
    if not d then
        d = {}
        L.days[k] = d
        local cutoff = DayKey((t or time()) - DAYS_KEPT * 86400)
        for key in pairs(L.days) do if key < cutoff then L.days[key] = nil end end
    end
    return d
end

local function ItemName(id) return FG:ItemName(id) end

-- book copper (positive or negative) to a kind (craft, route, tracker, quest, item, sold) under a key, for the ranking and the day chart
-- kinds counted in the lifetime profit: craft, route, tracker, quest. "item" is what was gathered (an estimate, inside route and tracker
-- totals already: kept for the ranking only) and "sold" is what non-crafted items fetched (revenue: kept apart).
function FG:LedgerBook(kind, key, label, copper, id, quiet)
    local L = self:Ledger()
    L.earn[kind] = L.earn[kind] or {}
    local e = L.earn[kind][key]
    if not e then
        e = { label = label, copper = 0, n = 0, id = id }
        L.earn[kind][key] = e
    end
    e.copper, e.n = e.copper + copper, e.n + 1
    e.label = label or e.label
    local d = Day(L)
    if kind ~= "item" then d[kind] = (d[kind] or 0) + copper end
    if not quiet and copper ~= 0 then
        table.insert(L.recent, 1, { t = time(), kind = kind, label = label, copper = copper })
        while #L.recent > RECENT_KEPT do table.remove(L.recent) end
    end
    if self.LedgerChanged then self:LedgerChanged() end
end

---------------------------------------------------------------------------
-- Crafts: lots
---------------------------------------------------------------------------
local productRecipe
local function RecipeFor(id)
    if not productRecipe then
        productRecipe = {}
        for _, r in ipairs(D.recipes or {}) do
            if not productRecipe[r[4]] then productRecipe[r[4]] = r end
        end
    end
    return productRecipe[id]
end

-- the item a craft queue entry makes: { rid = recipe id } (Data_Recipes.lua) or { sid = spell id } (the leveling planner)
local recipeById
local function QueueProduct(q)
    if q.rid then
        if not recipeById then
            recipeById = {}
            for _, r in ipairs(D.recipes or {}) do recipeById[r[1]] = r end
        end
        local r = recipeById[q.rid]
        return r and r[4]
    elseif q.sid then
        local rec = FG.levelIndex and FG.levelIndex[q.sid]
        return rec and rec.product
    end
end

-- The lots are kept to the last 600. Auctions point at their lots by position, so when the oldest lots go, every pointer moves down with
-- them, and a pointer at a lot that is gone is dropped.
local MAX_LOTS = 600
local function TrimLots(L)
    local drop = #L.lots - MAX_LOTS
    if drop <= 0 then return end
    for _ = 1, drop do table.remove(L.lots, 1) end
    for _, a in ipairs(L.auctions) do
        if a.picks then
            local kept = {}
            for _, p in ipairs(a.picks) do
                if p[1] > drop then kept[#kept + 1] = { p[1] - drop, p[2] } end
            end
            a.picks = kept
        end
    end
end

local function OnCrafted(id, qty)
    local r = RecipeFor(id)
    if not r then return end                                   -- not one of the crafts we know
    local L = FG:Ledger()
    local unit = 0
    local ok, e = pcall(FG.EvalRecipe, FG, r)
    if ok and e and e.cost then unit = e.cost / ((r[5] and r[5] > 0) and r[5] or 1) end
    local queued = false
    if FG.QueueList then
        local okq, list = pcall(FG.QueueList, FG)
        if okq and type(list) == "table" then
            for _, q in ipairs(list) do if QueueProduct(q) == id then queued = true break end end
        end
    end
    -- pieces made together in one session join one lot (the same item, made within the hour, not yet sold)
    local lot = L.lots[#L.lots]
    if lot and lot.id == id and time() - lot.t < 3600 and lot.sold == 0 and lot.vendored == 0 and lot.listed == 0 then
        lot.unit = (lot.unit * lot.n + unit * qty) / (lot.n + qty)
        lot.n, lot.unsold = lot.n + qty, lot.unsold + qty
    else
        L.lots[#L.lots + 1] = { id = id, t = time(), n = qty, unit = unit, unsold = qty, listed = 0, sold = 0, vendored = 0, rev = 0, profit = 0, queued = queued }
        TrimLots(L)
    end
    if FG.LedgerChanged then FG:LedgerChanged() end
end

-- the oldest pieces of an item with a state: take n of them (from the oldest lots first); returns how many were taken and their cost
local function TakeFrom(L, id, from, to, n)
    local taken, cost, picks = 0, 0, {}
    for i, lot in ipairs(L.lots) do
        if lot.id == id and taken < n and (lot[from] or 0) > 0 then
            local t = math.min(n - taken, lot[from])
            lot[from], lot[to] = lot[from] - t, (lot[to] or 0) + t
            taken, cost = taken + t, cost + t * lot.unit
            picks[#picks + 1] = { i, t }
        end
    end
    return taken, cost, picks
end

-- a sale of pieces that were listed: book the revenue and the profit to their lots
local function BookSale(L, a, revenue, state)
    local profit = revenue - (a.basis or 0)
    for _, p in ipairs(a.picks or {}) do
        local lot = L.lots[p[1]]
        if lot then
            local share = (a.qty > 0) and (p[2] / a.qty) or 0
            lot.listed = math.max(0, lot.listed - p[2])
            lot[state] = (lot[state] or 0) + p[2]
            lot.rev, lot.profit = lot.rev + revenue * share, lot.profit + profit * share
        end
    end
    if (a.basis or 0) > 0 or #(a.picks or {}) > 0 then
        FG:LedgerBook("craft", a.id, ItemName(a.id), floor(profit), a.id)
    else
        FG:LedgerBook("sold", a.id, ItemName(a.id), floor(revenue), a.id)
    end
    return profit
end

---------------------------------------------------------------------------
-- Auctions: posting, selling, expiring
---------------------------------------------------------------------------
local pendingPost

local function RecordListing(id, qty, unit, hours)
    local L = FG:Ledger()
    local taken, basis, picks = TakeFrom(L, id, "unsold", "listed", qty)
    local a = { id = id, name = ItemName(id), qty = qty, unit = unit, t = time(), expires = time() + (hours or 48) * 3600,
                state = "active", basis = basis, picks = picks, crafted = taken,
                ah = (FG.ahKind == "neutral") and "n" or nil }          -- (posted at a neutral Auction House)
    L.auctions[#L.auctions + 1] = a
    while #L.auctions > 400 do table.remove(L.auctions, 1) end
    if FG.LedgerChanged then FG:LedgerChanged() end
    return a
end

local function ActiveByName(L, name, state)
    name = (name or ""):lower()
    for _, a in ipairs(L.auctions) do
        if a.state == (state or "active") and (a.name or ""):lower() == name and not (state == "sold" and a.paid) then return a end
    end
end

local function NetOf(a) return floor(a.unit * a.qty * (1 - FG.AH_CUT)) end

-- Part of a stacked listing sold (a commodity is bought a few at a time): the n pieces sold become an auction of their own, with their
-- share of the cost and of the lots; the rest stays listed.
local function SplitOff(L, a, n)
    local b = { id = a.id, name = a.name, qty = n, unit = a.unit, t = a.t, expires = a.expires, state = "active", picks = {}, crafted = 0 }
    local left = n
    local share = n / a.qty
    b.basis = (a.basis or 0) * share
    a.basis = (a.basis or 0) - b.basis
    for _, p in ipairs(a.picks or {}) do
        if left <= 0 then break end
        local t = math.min(left, p[2])
        if t > 0 then
            b.picks[#b.picks + 1] = { p[1], t }
            p[2], left = p[2] - t, left - t
            b.crafted = b.crafted + t
        end
    end
    a.crafted = math.max(0, (a.crafted or 0) - b.crafted)
    a.qty = a.qty - n
    L.auctions[#L.auctions + 1] = b
    return b
end

-- how many pieces of a listing a sale mail paid for
local function PiecesPaid(a, money)
    local each = a.unit * (1 - FG.AH_CUT)
    if each <= 0 then return a.qty end
    return math.max(1, math.min(a.qty, floor(money / each + 0.5)))
end

-- "A buyer has been found for your auction of X": a single piece is sold at its price after the cut. A stack (a commodity) can be
-- bought a few at a time and the message does not say how many: that listing is booked when its mail pays, from the money.
local function OnBuyerFound(name)
    local L = FG:Ledger()
    local a = ActiveByName(L, name)
    if not a then return end
    if (a.qty or 1) > 1 then
        a.buyerSeen = true
        FG:Print((LT["A buyer took some of your %s: booked when the mail arrives."]):format(a.name or name))
        return
    end
    a.state, a.net, a.soldAt, a.paid = "sold", NetOf(a), time(), false
    local profit = BookSale(L, a, a.net, "sold")
    FG:Print((LT["Sold %dx %s: %s."]):format(a.qty, a.name, FG.FormatMoney(floor(profit), true)))
end

-- the money of a sale mail was collected
local function OnMoneyCollected(name, money, count)
    local L = FG:Ledger()
    local a = ActiveByName(L, name, "sold")
    if a then
        a.paid = true
        local diff = money - (a.net or 0)                        -- what the mail really paid against what we worked out
        if diff ~= 0 then
            a.net = money
            for _, p in ipairs(a.picks or {}) do
                local lot = L.lots[p[1]]
                if lot then lot.rev, lot.profit = lot.rev + diff * (p[2] / math.max(1, a.qty)), lot.profit + diff * (p[2] / math.max(1, a.qty)) end
            end
            FG:LedgerBook((a.crafted or 0) > 0 and "craft" or "sold", a.id, ItemName(a.id), diff, a.id, true)
        end
        return
    end
    a = ActiveByName(L, name)                                    -- sold while you were offline, or a stack: the mail is the first we hear of it
    if a then
        local n = (count and count >= 1) and math.min(count, a.qty) or PiecesPaid(a, money)
        if n < a.qty then a = SplitOff(L, a, n) end
        a.state, a.net, a.soldAt, a.paid = "sold", money, time(), true
        local profit = BookSale(L, a, money, "sold")
        FG:Print((LT["Sold %dx %s: %s."]):format(a.qty, a.name, FG.FormatMoney(floor(profit), true)))
        return
    end
    local id
    for _, x in ipairs(L.auctions) do if (x.name or ""):lower() == (name or ""):lower() then id = x.id break end end
    FG:LedgerBook("sold", id or ("mail:" .. (name or "?")), name or "Auction sale", money, id)   -- an auction we never saw being posted
end

-- an auction ended without a buyer (expired or cancelled): its pieces are unsold again
local function OnReturned(name, state)
    local L = FG:Ledger()
    local a = ActiveByName(L, name)
    if not a then return end
    a.state = state
    for _, p in ipairs(a.picks or {}) do
        local lot = L.lots[p[1]]
        if lot then lot.listed, lot.unsold = math.max(0, lot.listed - p[2]), lot.unsold + p[2] end
    end
    if FG.LedgerChanged then FG:LedgerChanged() end
end

-- listings that ran out of time with no mail about it yet are given back after a day of grace
local function ExpireOld()
    local L = FG:Ledger()
    local now = time()
    for _, a in ipairs(L.auctions) do
        if a.state == "active" and a.expires and now > a.expires + 24 * 3600 then
            OnReturned(a.name, "expired")
        end
    end
end

---------------------------------------------------------------------------
-- Hooks: the game's posting calls (a post only counts once the game confirms it)
---------------------------------------------------------------------------
local function ItemIdOf(location)
    if not location then return nil end
    if C_Item and C_Item.GetItemID then
        local ok, id = pcall(C_Item.GetItemID, location)
        if ok then return id end
    end
end

local function HookPosting()
    local ah = C_AuctionHouse
    if not ah then return end
    if ah.PostItem then
        hooksecurefunc(ah, "PostItem", function(location, duration, quantity, bid, buyout)
            local id = ItemIdOf(location)
            if id then pendingPost = { id = id, qty = quantity or 1, unit = floor(((buyout or bid or 0) / math.max(1, quantity or 1))), hours = DURATION_HOURS[duration] or 48, at = GetTime() } end
        end)
    end
    if ah.PostCommodity then
        hooksecurefunc(ah, "PostCommodity", function(location, duration, quantity, unitPrice)
            local id = ItemIdOf(location)
            if id then pendingPost = { id = id, qty = quantity or 1, unit = unitPrice or 0, hours = DURATION_HOURS[duration] or 48, at = GetTime() } end
        end)
    end
end

---------------------------------------------------------------------------
-- Vendors: pieces that leave the bags while a merchant is open
---------------------------------------------------------------------------
local merchantOpen, bagSnap
local function BagCounts() return FG.BagCounts() end

-- A piece only counts as sold when the vendor paid for it: the gold you got since the last look at the bags is shared out over what
-- left them, at each item's vendor price. What left without gold coming in was used up some other way - by a craft (the materials of
-- what you make while a merchant is open), a quest, or deleting it - and is not a sale.
local moneySnap
local function Money()
    local m = GetMoney and FG.Plain(GetMoney())
    return type(m) == "number" and m or nil
end

local function OnVendorBags()
    if not (merchantOpen and bagSnap) then return end
    local now = BagCounts()
    local money = Money()
    local budget = (money and moneySnap) and (money - moneySnap) or 0          -- what the vendor paid since the last look
    local L = FG:Ledger()
    for id, before in pairs(bagSnap) do
        local gone = before - (now[id] or 0)
        if gone > 0 and budget > 0 then
            local unitPrice = FG.VendorSellPrice and FG:VendorSellPrice(id, nil) or 0
            -- as many as the gold covers (a vendor pays at least 1 copper a piece)
            local paidFor = unitPrice > 0 and math.min(gone, floor(budget / unitPrice + 0.5)) or 0
            if paidFor > 0 then
                budget = budget - unitPrice * paidFor
                local taken, cost = TakeFrom(L, id, "unsold", "vendored", paidFor)
                if taken > 0 then
                    local revenue = unitPrice * taken
                    local profit = revenue - cost
                    FG:LedgerBook("craft", id, ItemName(id), floor(profit), id)
                    FG:Print((LT["Sold %dx %s to a vendor: %s."]):format(taken, ItemName(id), FG.FormatMoney(floor(profit), true)))
                end
            end
        end
    end
    bagSnap, moneySnap = now, money
end

---------------------------------------------------------------------------
-- Chat and mail
---------------------------------------------------------------------------
local function MakePattern(fmt)
    if type(fmt) ~= "string" then return nil end
    fmt = fmt:gsub("%%s", "\001"):gsub("%%d", "\002")
    fmt = fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    fmt = fmt:gsub("\001", "(.-)"):gsub("\002", "(%%d+)")
    return "^" .. fmt .. "$"
end

local pats
local function Patterns()
    if pats then return pats end
    pats = {
        created = { { MakePattern(LOOT_ITEM_CREATED_SELF_MULTIPLE), true }, { MakePattern(LOOT_ITEM_CREATED_SELF), false } },
        buyer = MakePattern(ERR_AUCTION_SOLD_S or "A buyer has been found for your auction of %s."),
        sold = MakePattern(AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s"),
        expired = MakePattern(AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s"),
        removed = MakePattern(AUCTION_REMOVED_MAIL_SUBJECT or "Auction cancelled: %s"),
    }
    return pats
end

-- the item name of a link or a plain name; a mail subject can end in the count, "Linen Cloth (5)": that comes back as the second value
local function NameOfLinkOrText(s)
    if not s then return nil end
    local n = s:match("%[(.-)%]") or s
    local base, count = n:match("^(.-)%s*%((%d+)%)$")
    if base and base ~= "" then return base, tonumber(count) end
    return n
end

local function ParseCreated(msg)
    for _, e in ipairs(Patterns().created) do
        if e[1] then
            if e[2] then
                local link, n = msg:match(e[1])
                if link then return tonumber(link:match("item:(%d+)")), tonumber(n) or 1 end
            else
                local link = msg:match(e[1])
                if link then return tonumber(link:match("item:(%d+)")), 1 end
            end
        end
    end
end

local GetNum = GetInboxNumItems or (C_Mail and C_Mail.GetNumItems)
local GetHeader = GetInboxHeaderInfo or (C_Mail and C_Mail.GetInboxHeaderInfo)

local function MailSnapshot()
    local out = {}
    if not (GetNum and GetHeader) then return out end
    local n = GetNum()
    n = type(n) == "number" and n or 0
    for i = 1, n do
        local _, _, _, subject, money, _, daysLeft = GetHeader(i)
        if type(subject) == "string" then out[#out + 1] = { subject = subject, money = type(money) == "number" and money or 0, days = daysLeft } end
    end
    return out
end

local lastMail
local function OnMailChanged()
    local now = MailSnapshot()
    local P = Patterns()
    local L = FG:Ledger()
    -- expired and cancelled auctions that are waiting in the inbox: the pieces are back (their mail is only noted once)
    for _, m in ipairs(now) do
        local name = P.expired and m.subject:match(P.expired)
        local state = "expired"
        if not name then name = P.removed and m.subject:match(P.removed); state = "cancelled" end
        if name then
            local key = m.subject .. "|" .. tostring(m.days and floor(m.days * 4) or 0)
            if not L.seenMail[key] then
                L.seenMail[key] = time()
                OnReturned(name, state)
            end
        end
    end
    for k, t in pairs(L.seenMail) do if time() - t > 40 * 86400 then L.seenMail[k] = nil end end
    -- sale mails whose money was taken
    if lastMail then
        local remaining = {}
        for _, m in ipairs(now) do
            if m.money > 0 then
                local k = m.subject .. "\n" .. m.money
                remaining[k] = (remaining[k] or 0) + 1
            end
        end
        for _, m in ipairs(lastMail) do
            if m.money > 0 then
                local k = m.subject .. "\n" .. m.money
                if remaining[k] and remaining[k] > 0 then
                    remaining[k] = remaining[k] - 1
                else
                    local name = P.sold and m.subject:match(P.sold)
                    if name then
                        local item, count = NameOfLinkOrText(name)
                        OnMoneyCollected(item, m.money, count)
                    end
                end
            end
        end
    end
    lastMail = now
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_LOOT", "CHAT_MSG_SYSTEM", "AUCTION_HOUSE_AUCTION_CREATED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
                     "MERCHANT_SHOW", "MERCHANT_CLOSED", "BAG_UPDATE_DELAYED", "PLAYER_LOGIN" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, msg)
    msg = FG.Plain(msg)                                  -- (a secret value in combat: that message is skipped)
    if msg == nil and event:find("^CHAT_MSG") then return end
    if event == "PLAYER_LOGIN" then
        HookPosting()
        C_Timer.After(5, function() if FG.db then ExpireOld() end end)
        return
    end
    if not FG.db then return end
    if event == "CHAT_MSG_LOOT" then
        local id, qty = ParseCreated(msg or "")
        if id then OnCrafted(id, qty) end
    elseif event == "CHAT_MSG_SYSTEM" then
        local name = Patterns().buyer and (msg or ""):match(Patterns().buyer)
        if not name and msg and msg:lower():find("buyer", 1, true) then
            -- the wording differs: any message about a buyer that names one of our listings
            local low = msg:lower()
            for _, x in ipairs(FG:Ledger().auctions) do
                if x.state == "active" and x.name and low:find(x.name:lower(), 1, true) then name = x.name break end
            end
        end
        if name then OnBuyerFound(NameOfLinkOrText((name:gsub("%.$", "")))) end
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        if pendingPost and GetTime() - pendingPost.at < 15 then
            RecordListing(pendingPost.id, pendingPost.qty, pendingPost.unit, pendingPost.hours)
        end
        pendingPost = nil
    elseif event == "MAIL_SHOW" then
        lastMail = MailSnapshot()
        OnMailChanged()
    elseif event == "MAIL_INBOX_UPDATE" then
        OnMailChanged()
    elseif event == "MAIL_CLOSED" then
        lastMail = nil
    elseif event == "MERCHANT_SHOW" then
        merchantOpen, bagSnap, moneySnap = true, BagCounts(), Money()
    elseif event == "MERCHANT_CLOSED" then
        merchantOpen, bagSnap, moneySnap = false, nil, nil
    elseif event == "BAG_UPDATE_DELAYED" then
        OnVendorBags()
    end
end)

---------------------------------------------------------------------------
-- What the pages ask for
---------------------------------------------------------------------------
local LIFETIME = { craft = true, route = true, tracker = true, quest = true }

-- totals: lifetime profit and what it is made of, and the stock in each state
function FG:LedgerTotals()
    local L = self:Ledger()
    local t = { craft = 0, route = 0, tracker = 0, quest = 0, sold = 0, unsold = 0, listed = 0, unsoldValue = 0, listedValue = 0, soldPieces = 0 }
    for kind in pairs(LIFETIME) do
        for _, e in pairs(L.earn[kind] or {}) do t[kind] = t[kind] + e.copper end
    end
    for _, e in pairs(L.earn.sold or {}) do t.sold = t.sold + e.copper end
    t.lifetime = t.craft + t.route + t.tracker + t.quest
    for _, lot in ipairs(L.lots) do
        t.unsold, t.listed, t.soldPieces = t.unsold + lot.unsold, t.listed + lot.listed, t.soldPieces + lot.sold + lot.vendored
        if lot.unsold > 0 then
            local v = self.ProfitUnitValue and self:ProfitUnitValue(lot.id) or 0
            t.unsoldValue = t.unsoldValue + v * lot.unsold
        end
    end
    for _, a in ipairs(L.auctions) do
        if a.state == "active" then t.listedValue = t.listedValue + floor(a.unit * a.qty * (1 - self.AH_CUT)) end
    end
    return t
end

-- the crafted items, one row each: made, unsold, auctioned, sold; filter = "all" | "unsold" | "auctioned" | "sold"
function FG:LedgerStock(filter)
    local L = self:Ledger()
    local byId, list = {}, {}
    for _, lot in ipairs(L.lots) do
        local r = byId[lot.id]
        if not r then
            r = { id = lot.id, made = 0, unsold = 0, listed = 0, sold = 0, cost = 0, rev = 0, profit = 0, last = 0 }
            byId[lot.id] = r
            list[#list + 1] = r
        end
        r.made, r.unsold, r.listed = r.made + lot.n, r.unsold + lot.unsold, r.listed + lot.listed
        r.sold = r.sold + lot.sold + lot.vendored
        r.cost, r.rev, r.profit = r.cost + lot.unit * lot.n, r.rev + lot.rev, r.profit + lot.profit
        r.last = math.max(r.last, lot.t)
    end
    local out = {}
    for _, r in ipairs(list) do
        r.name = ItemName(r.id)
        if filter == "unsold" then if r.unsold > 0 then out[#out + 1] = r end
        elseif filter == "auctioned" then if r.listed > 0 then out[#out + 1] = r end
        elseif filter == "sold" then if r.sold > 0 then out[#out + 1] = r end
        else out[#out + 1] = r end
    end
    table.sort(out, function(a, b) return a.last > b.last end)
    return out
end

-- the active listings of an item (for a tooltip)
function FG:LedgerListings(id)
    local out = {}
    for _, a in ipairs(self:Ledger().auctions) do
        if a.id == id and a.state == "active" then out[#out + 1] = a end
    end
    return out
end

-- the ranking: kind = nil for all
function FG:LedgerEarners(kind)
    local L = self:Ledger()
    local out = {}
    for k, byKey in pairs(L.earn) do
        if not kind or kind == "all" or kind == k then
            for key, e in pairs(byKey) do
                if e.copper ~= 0 then out[#out + 1] = { kind = k, key = key, label = e.label or tostring(key), copper = e.copper, n = e.n, id = e.id } end
            end
        end
    end
    table.sort(out, function(a, b) return a.copper > b.copper end)
    return out
end

-- profit per day for the last n days, oldest first
function FG:LedgerDays(n)
    local L = self:Ledger()
    local out = {}
    local now = time()
    for i = n - 1, 0, -1 do
        local t = now - i * 86400
        local d = L.days[DayKey(t)] or {}
        local v = (d.craft or 0) + (d.route or 0) + (d.tracker or 0) + (d.quest or 0)
        out[#out + 1] = { key = DayKey(t), label = date("%d", t), copper = v, d = d }
    end
    return out
end

function FG:LedgerClear()
    self.db.ledger = nil
    self:Ledger()
    self:Print(LT["The profit ledger was cleared."])
    if self.LedgerChanged then self:LedgerChanged() end
end

---------------------------------------------------------------------------
-- Bookings from routes and the tracker
---------------------------------------------------------------------------
-- a finished route run: gold = what it made, items = the materials it gained { id, n, gold }
function FG:LedgerRoute(label, kind, gold, seconds, items)
    if not gold or gold <= 0 then return end
    self:LedgerBook("route", label, label, gold)
    for _, it in ipairs(items or {}) do
        if it.gold and it.gold > 0 then self:LedgerBook("item", it.id, ItemName(it.id), it.gold, it.id, true) end
    end
    local L = self:Ledger()
    table.insert(L.sessions, 1, { t = time() - (seconds or 0), secs = seconds or 0, gold = gold, kind = "route", label = label })
    while #L.sessions > 60 do table.remove(L.sessions) end
end

-- a finished manual tracker session
-- The manual tracker books as it goes (see Tracker.lua): each call adds what was counted since the last one, so a reload, a logout
-- or a disconnect in the middle of a session loses nothing. s.booked holds what is already in the ledger. The session's row
-- (L.sessions) and its line in the latest bookings (L.recent) are found by the session's id and updated in place: a table shared
-- between two saved variables would come back as two copies after a reload.
local function Add(L, kind, key, label, copper, id, newEntry)
    L.earn[kind] = L.earn[kind] or {}
    local e = L.earn[kind][key]
    if not e then
        e = { label = label, copper = 0, n = 0, id = id }
        L.earn[kind][key] = e
    end
    e.copper = e.copper + copper
    if newEntry then e.n = e.n + 1 end
    e.label = label or e.label
    if kind ~= "item" then
        local d = Day(L)
        d[kind] = (d[kind] or 0) + copper
    end
end

local function FindBy(list, sid)
    for i, e in ipairs(list) do if e.sid == sid then return e, i end end
end

-- Books what a running session counted since the last call. how = { kind, key, label (of the booking), row (the session's name on
-- the Profit page), made (copper so far, items and coin), quest (quest gold so far, booked apart) }.
-- final: the session ends here, so its row is made even when it made nothing.
local function SyncSession(self, s, how, final)
    local L = self:Ledger()
    local b = s.booked
    if not b then
        b = { items = {} }
        s.booked = b
    end
    b.items = b.items or {}
    local changed = false
    local made = how.made or 0
    if made ~= (b.made or 0) then
        Add(L, how.kind, how.key, how.label, made - (b.made or 0), nil, not b.madeOnce)
        b.made, b.madeOnce, changed = made, true, true
    end
    local quest = how.quest or 0
    if quest ~= (b.quest or 0) then
        Add(L, "quest", "quests", "Quest rewards", quest - (b.quest or 0), nil, not b.questOnce)
        b.quest, b.questOnce, changed = quest, true, true
    end
    for _, it in ipairs(s.itemList or {}) do
        local was = b.items[it.id]
        if (it.gold or 0) ~= (was or 0) then
            Add(L, "item", it.id, ItemName(it.id), (it.gold or 0) - (was or 0), it.id, was == nil)
            b.items[it.id], changed = it.gold or 0, true
        end
    end
    local total = made + quest
    local sid = s.sid
    local row = FindBy(L.sessions, sid)
    if not row and (total ~= 0 or final) then
        row = { t = how.t0 or time(), kind = how.kind, label = how.row, sid = sid }
        table.insert(L.sessions, 1, row)
        while #L.sessions > 60 do table.remove(L.sessions) end
    end
    if row then row.secs, row.gold = math.floor(how.secs or 0), total end
    if changed then
        local rec = FindBy(L.recent, sid)
        if not rec then
            rec = { t = time(), kind = how.kind, label = how.label, sid = sid }
            table.insert(L.recent, 1, rec)
            while #L.recent > RECENT_KEPT do table.remove(L.recent) end
        end
        rec.copper = total
        if self.LedgerChanged then self:LedgerChanged() end
    end
end

-- the manual tracker (Tracker.lua)
function FG:LedgerTrackerSync(s, final)
    if not s then return end
    s.sid = s.sid or s.t0
    SyncSession(self, s, { kind = "tracker", key = "tracker", label = LT["Manual profit tracker"], row = "Manual tracker", t0 = s.t0,
                           secs = s.active, made = (s.itemsGold or 0) + (s.coin or 0), quest = s.quest }, final)
end

-- a route run (FarmRun.lua): s = { sid, label, startedAt, active, gold (items and coin), itemList }
function FG:LedgerRouteSync(s, final)
    if not (s and s.sid) then return end
    SyncSession(self, s, { kind = "route", key = s.label, label = s.label, row = s.label, t0 = s.startedAt, secs = s.active,
                           made = s.gold }, final and (s.gold or 0) > 0)
end

-- (the old name: one final booking of a whole session)
function FG:LedgerTracker(session) self:LedgerTrackerSync(session, true) end

---------------------------------------------------------------------------
-- A way to try it without an Auction House: /cap ledger test
---------------------------------------------------------------------------
function FG:LedgerSelfTest()
    local L = self:Ledger()
    local id = 2589                                   -- Linen Cloth: a piece with a known name and vendor price
    L.lots[#L.lots + 1] = { id = id, t = time(), n = 5, unit = 10, unsold = 5, listed = 0, sold = 0, vendored = 0, rev = 0, profit = 0, queued = false, test = true }
    local a = RecordListing(id, 3, 40, 12)
    OnBuyerFound(a.name)
    OnMoneyCollected(a.name, NetOf(a) - 2)
    self:Print((LT["Ledger test: listed 3 of 5 %s at %s each, sold, mail paid 2c less than expected. Lifetime: %s."]):format(a.name, FG.FormatMoney(40, true), FG.FormatMoney(self:LedgerTotals().lifetime, true)))
end
