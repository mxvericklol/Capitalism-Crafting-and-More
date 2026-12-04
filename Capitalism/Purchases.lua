-- Capitalism!: what you bought at the Auction House and have not taken from the mailbox yet ("on the way").
-- A purchase goes to the mailbox, not the bags. Until you collect it, it still counts as yours: the route's "Buy materials" steps, the
-- Craft Queue's shopping list, the profession planner and the other "how many do you have" counts use FG:OwnedCount, which adds it.
--
-- A purchase is seen three ways, and the same one seen twice counts once:
--   * a commodity (stackable goods): the game's ConfirmCommoditiesPurchase(item, amount), then COMMODITY_PURCHASE_SUCCEEDED
--   * a single auction bought out: PlaceBid(auction, amount) at its buyout price, then AUCTION_HOUSE_PURCHASE_COMPLETED(auction)
--   * the chat line "You won an auction for X" (a bid that won, or a purchase the first two missed), a moment later
-- The mailbox has the last word: while it is open, what waits in "Auction won" mails is what is still on the way. What is no longer
-- there was collected (it is in the bags now, counted by the game), so it stops counting here. Mail is kept 30 days, so is a purchase.
--
-- db.onWay[character] = { { id = item, n = amount, t = time() }, ... }   oldest first; mail is per character, so is this
local ADDON, FG = ...
local L = FG.L

local P = {}
FG.Purchases = P

local KEEP = 30 * 86400          -- a mail waits 30 days
local SAME = 10                  -- seconds: the same purchase seen two ways arrives within this
local CHAT_WAIT = 1.5            -- seconds: the chat line waits for the game's own confirmation (which knows the amount)
local FRESH = 30                 -- seconds: a purchase this new may not be in the mailbox yet

local function CharKey()
    return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

local function Plain(...)
    if FG.Plain then return FG.Plain(...) end
    return ...
end

-- this character's list (made when first needed)
local function List()
    local db = FG.db
    if not db then return nil end
    db.onWay = db.onWay or {}
    local k = CharKey()
    local t = db.onWay[k]
    if not t then
        t = {}
        db.onWay[k] = t
    end
    return t
end

---------------------------------------------------------------------------
-- What the rest of the addon asks
---------------------------------------------------------------------------
-- how many of an item this character bought and has not taken from the mailbox
function FG:OnWayCount(id)
    local all = FG.db and FG.db.onWay
    local list = all and all[CharKey()]
    if not (list and id) then return 0 end
    local n = 0
    for _, r in ipairs(list) do
        if r.id == id then n = n + (r.n or 0) end
    end
    return n
end

-- how many of an item you have: the bags and the bank (as the game counts them; bank = false leaves it out) plus what is on the way
function FG:OwnedCount(id, bank)
    if not id then return 0 end
    local n = 0
    if C_Item and C_Item.GetItemCount then
        local ok, c = pcall(C_Item.GetItemCount, id, bank ~= false)
        if ok and type(c) == "number" then n = c end
    end
    return n + self:OnWayCount(id)
end

-- everything on the way: { { id, n }, ... } one row per item, the largest first
function FG:OnWayList()
    local by, out = {}, {}
    for _, r in ipairs((FG.db and FG.db.onWay and FG.db.onWay[CharKey()]) or {}) do
        if not by[r.id] then
            by[r.id] = { id = r.id, n = 0 }
            out[#out + 1] = by[r.id]
        end
        by[r.id].n = by[r.id].n + (r.n or 0)
    end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end

-- pages that draw a count can ask to be told when what is on the way changes (a bag change tells them the rest of the time)
local listeners = {}
function FG:OnWayListen(fn) listeners[#listeners + 1] = fn end

local function Changed()
    FG.bagStamp = (FG.bagStamp or 0) + 1                  -- (the profession plans look again, as after a bag change)
    if FG.db and FG.db.route and FG.BannerRefresh then pcall(FG.BannerRefresh, FG) end
    if FG.RefreshUI then pcall(FG.RefreshUI, FG) end
    for _, fn in ipairs(listeners) do pcall(fn) end
end

---------------------------------------------------------------------------
-- Booking a purchase
---------------------------------------------------------------------------
local recent = {}                -- purchases seen in the last few seconds: { id, n, at, how }

-- the same purchase, already seen another way? (an amount of nil matches any amount)
local function Seen(id, n, how)
    local now = GetTime()
    for i = #recent, 1, -1 do
        local r = recent[i]
        if now - r.at > SAME then
            table.remove(recent, i)
        elseif r.id == id and r.how ~= how and not r.matched and (n == nil or r.n == nil or r.n == n) then
            r.matched = true
            return true
        end
    end
    return false
end

local function Book(id, n, how)
    id, n = tonumber(id), tonumber(n)
    if not id or not n or n < 1 then return false end
    if Seen(id, n, how) then return false end
    recent[#recent + 1] = { id = id, n = n, at = GetTime(), how = how }
    local list = List()
    if not list then return false end
    list[#list + 1] = { id = id, n = n, t = time() }
    local name = (FG.ItemName and FG:ItemName(id)) or ("item " .. id)
    FG:Print((L["Bought %d %s. It counts as yours for routes and shopping lists until you take it from the mailbox."]):format(n, name))
    Changed()
    return true
end
P.Book = Book

---------------------------------------------------------------------------
-- The game's purchase calls (watched, never made: Capitalism! only fills in the search and the amount, you click Buy)
---------------------------------------------------------------------------
local commodity                  -- { id, n, at } the commodity purchase on its way
local bids = {}                  -- auction id -> { id, n, buyout, name, at }

local function ItemNameOf(id)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    local name = GetInfo and GetInfo(id)
    return name or (FG.ItemName and FG:ItemName(id))
end

local function Hook()
    local ah = C_AuctionHouse
    if not (ah and hooksecurefunc) then return end
    if ah.StartCommoditiesPurchase then
        hooksecurefunc(ah, "StartCommoditiesPurchase", function(itemID, quantity)
            itemID, quantity = Plain(itemID, quantity)
            commodity = { id = itemID, n = quantity, at = GetTime() }
        end)
    end
    if ah.ConfirmCommoditiesPurchase then
        hooksecurefunc(ah, "ConfirmCommoditiesPurchase", function(itemID, quantity)
            itemID, quantity = Plain(itemID, quantity)
            local c = commodity
            commodity = { id = itemID or (c and c.id), n = quantity or (c and c.n), at = GetTime() }
        end)
    end
    if ah.PlaceBid then
        hooksecurefunc(ah, "PlaceBid", function(auctionID, bidAmount)
            auctionID, bidAmount = Plain(auctionID, bidAmount)
            if not (auctionID and ah.GetAuctionInfoByID) then return end
            local ok, info = pcall(ah.GetAuctionInfoByID, auctionID)
            if not (ok and type(info) == "table" and info.itemKey and info.itemKey.itemID) then return end
            local id = info.itemKey.itemID
            local now = GetTime()
            for k, b in pairs(bids) do if now - b.at > 2 * 86400 then bids[k] = nil end end   -- (a bid is won when its auction ends)
            bids[auctionID] = { id = id, n = info.quantity or 1, name = ItemNameOf(id), at = GetTime(),
                                buyout = info.buyoutAmount ~= nil and (bidAmount or 0) >= info.buyoutAmount }
        end)
    end
end

-- "You won an auction for X" / "... for X (x48)": the item's name (or link) and the amount when the line gives one
local wonPattern
local function WonPattern()
    if wonPattern ~= nil then return wonPattern end
    local fmt = type(ERR_AUCTION_WON_S) == "string" and ERR_AUCTION_WON_S or "You won an auction for %s"
    fmt = fmt:gsub("%%s", "\001"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\001", "(.+)")
    wonPattern = "^" .. fmt .. "%.?$"
    return wonPattern
end

local nameIndex                  -- lower-case item name -> id, from the addon's own item names
local function IdOfName(name)
    if not name or name == "" then return nil end
    local low = name:lower()
    for _, b in pairs(bids) do
        if b.name and b.name:lower() == low then return b.id end
    end
    if commodity and commodity.id and (ItemNameOf(commodity.id) or ""):lower() == low then return commodity.id end
    local GetInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    local _, link = GetInfo and GetInfo(name)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if id then return id end
    if not nameIndex then
        nameIndex = {}
        for i, n in pairs((FG.Data and FG.Data.names) or {}) do
            if type(n) == "string" then nameIndex[n:lower()] = i end
        end
    end
    return nameIndex[low]
end

-- the chat line: its item, and the amount (nil when the line does not say)
function P.ParseWon(msg)
    if type(msg) ~= "string" then return nil end
    local what = msg:match(WonPattern())
    if not what then return nil end
    what = what:gsub("%.$", "")
    local n
    local base, count = what:match("^(.-)%s*%(%D*(%d+)%)$")
    if base and base ~= "" then what, n = base, tonumber(count) end
    if not n then
        local b2, c2 = what:match("^(.-)%s*[xX](%d+)$")
        if b2 and b2 ~= "" then what, n = b2, tonumber(c2) end
    end
    local id = tonumber(what:match("item:(%d+)"))
    local name = what:match("%[(.-)%]") or what
    return id or IdOfName(name), n, name
end

local function OnWonLine(msg)
    local id, n, name = P.ParseWon(msg)
    if not id then
        if name then FG:Print((L["Bought %s, but its item is not known: it is not counted until it is in your bags."]):format(name)) end
        return
    end
    C_Timer.After(CHAT_WAIT, function()
        local amount = n
        if not amount then
            -- the game's purchase of the same item knows the amount
            if commodity and commodity.id == id and GetTime() - commodity.at < SAME + CHAT_WAIT then amount = commodity.n end
            for _, b in pairs(bids) do
                if not amount and b.id == id and GetTime() - b.at < SAME + CHAT_WAIT then amount = b.n end
            end
        end
        if Seen(id, amount, "chat") then return end
        Book(id, amount or 1, "chat")
    end)
end

---------------------------------------------------------------------------
-- The mailbox: what still waits there
---------------------------------------------------------------------------
local wonSubject
local function WonSubject()
    if wonSubject ~= nil then return wonSubject end
    local fmt = type(AUCTION_WON_MAIL_SUBJECT) == "string" and AUCTION_WON_MAIL_SUBJECT or "Auction won: %s"
    fmt = fmt:gsub("%%s", "\001"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\001", "(.+)")
    wonSubject = "^" .. fmt .. "$"
    return wonSubject
end

-- item -> how many wait in "Auction won" mails; nil when the inbox cannot tell (not loaded, or more mail than it shows)
function P.InboxWon()
    local GetNum = GetInboxNumItems
    local GetHeader = GetInboxHeaderInfo
    if not (GetNum and GetHeader and GetInboxItem) then return nil end
    local num, total = GetNum()
    num = tonumber(num)
    if not num then return nil end
    if tonumber(total) and tonumber(total) > num then return nil end
    local out = {}
    for i = 1, num do
        local _, _, _, subject, _, _, _, itemCount = GetHeader(i)
        local won = type(subject) == "string" and subject:match(WonSubject()) ~= nil
        if not won and GetInboxInvoiceInfo then
            local ok, kind = pcall(GetInboxInvoiceInfo, i)
            won = ok and kind == "buyer"
        end
        if won and (tonumber(itemCount) or 1) > 0 then
            for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                local a, b, _, d = GetInboxItem(i, j)
                local id, count
                if type(b) == "number" then
                    id, count = b, d                                   -- name, itemID, texture, count, ...
                elseif a and GetInboxItemLink then                     -- (an older client: name, texture, count, ...)
                    local link = GetInboxItemLink(i, j)
                    id, count = type(link) == "string" and tonumber(link:match("item:(%d+)")), select(3, GetInboxItem(i, j))
                end
                if id then out[id] = (out[id] or 0) + (tonumber(count) or 1) end
            end
        end
    end
    return out
end

-- what is on the way, made to agree with the mailbox: purchases that are not there any more were collected
function P.Reconcile(won)
    won = won or P.InboxWon()
    local list = List()
    if not (list and won) then return false end
    local room = {}
    for id, n in pairs(won) do room[id] = n end
    local now, changed = time(), false
    -- the newest purchases may not have arrived yet: they stay, and take their share of what is there first
    for i = #list, 1, -1 do
        local r = list[i]
        if now - (r.t or 0) < FRESH then room[r.id] = math.max(0, (room[r.id] or 0) - r.n) end
    end
    for i = #list, 1, -1 do                                     -- newest first: the oldest are the ones collected
        local r = list[i]
        if now - (r.t or 0) >= FRESH then
            local left = room[r.id] or 0
            if left <= 0 then
                table.remove(list, i)
                changed = true
            elseif left < r.n then
                r.n, room[r.id], changed = left, 0, true
            else
                room[r.id] = left - r.n
            end
        end
    end
    if changed then Changed() end
    return changed
end

-- purchases older than a mail lasts are gone (an auction mail left unopened is deleted after 30 days)
local function Expire()
    local list = List()
    if not list then return end
    local now = time()
    for i = #list, 1, -1 do
        if now - (list[i].t or 0) > KEEP then table.remove(list, i) end
    end
end

function P.Clear()
    local list = List()
    if not list then return end
    for i = #list, 1, -1 do list[i] = nil end
    Changed()
end

-- /cap onway: what counts as on the way
function P.Report()
    local rows = FG:OnWayList()
    if #rows == 0 then
        FG:Print(L["Nothing bought is waiting in the mailbox."])
        return
    end
    local parts = {}
    for _, r in ipairs(rows) do parts[#parts + 1] = r.n .. " " .. ((FG.ItemName and FG:ItemName(r.id)) or r.id) end
    FG:Print(L["On the way in the mailbox: "] .. table.concat(parts, ", "))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local mailOpen, pending = false, false
local function ReconcileSoon()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        if mailOpen and FG.db then P.Reconcile() end
    end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
                     "CHAT_MSG_SYSTEM", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a1)
    if event == "PLAYER_LOGIN" then
        Hook()
        C_Timer.After(5, function() if FG.db then Expire() end end)
        return
    end
    if not FG.db then return end
    if event == "COMMODITY_PURCHASE_SUCCEEDED" then
        local c = commodity
        commodity = nil
        if c and c.id and GetTime() - c.at < 60 then Book(c.id, c.n, "event") end
    elseif event == "COMMODITY_PURCHASE_FAILED" then
        commodity = nil
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        local id = Plain(a1)
        local b = id and bids[id]
        bids[id or 0] = nil
        if b and b.buyout then Book(b.id, b.n, "event") end
    elseif event == "CHAT_MSG_SYSTEM" then
        local msg = Plain(a1)
        if type(msg) == "string" and msg:match(WonPattern()) then OnWonLine(msg) end
    elseif event == "MAIL_SHOW" then
        mailOpen = true
    elseif event == "MAIL_CLOSED" then
        mailOpen = false
    elseif event == "MAIL_INBOX_UPDATE" or event == "BAG_UPDATE_DELAYED" then
        if mailOpen then ReconcileSoon() end
    end
end)
