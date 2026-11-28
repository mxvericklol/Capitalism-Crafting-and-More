-- Capitalism!: profit tracker (engine). The window for it is in ProfitUI.lua.
--
-- Farming   : while a session is running, every item you LOOT (chat loot messages) and every coin you loot is valued
--             at its Auction House price after the 5% cut (or the vendor price when that is higher).
-- Crafting  : every item you CREATE is recorded with the cost of its materials. When you collect the money of an
--             "Auction successful" mail, that money is matched to the crafted item, so profit = money - material cost.
-- Both feed lifetime totals and a per-day history (last 90 days).
local ADDON, FG = ...
local D = FG.Data

local GetItemInfo = FG.GetItemInfo or (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo or function() end
local floor = math.floor

local DAYS_KEPT = 90
local RECENT_KEPT = 12

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
function FG:ProfitDB()
    local db = self.db
    db.profit = db.profit or {}
    local p = db.profit
    p.days = p.days or {}                                          -- ["2026-11-22"] = { farm = copper, craft = copper }
    p.farm = p.farm or { total = 0, secs = 0, sessions = 0, best = 0, items = 0, coin = 0, byItem = {} }
    p.craft = p.craft or { crafts = 0, cost = 0, revenue = 0, profit = 0, sold = 0, byItem = {} }
    p.ah = p.ah or { revenue = 0, count = 0 }
    p.sessions = p.sessions or {}
    return p
end

local function DayKey(t) return date("%Y-%m-%d", t or time()) end

local function Day(p, t)
    local k = DayKey(t)
    local d = p.days[k]
    if not d then
        d = { farm = 0, craft = 0 }
        p.days[k] = d
        -- forget old days
        local cutoff = DayKey((t or time()) - DAYS_KEPT * 86400)
        for key in pairs(p.days) do
            if key < cutoff then p.days[key] = nil end
        end
    end
    return d
end

---------------------------------------------------------------------------
-- Valuing items
---------------------------------------------------------------------------
-- copper value of ONE item: AH price after the cut, or the vendor price if that is higher
function FG:ProfitUnitValue(id)
    local net = 0
    local ah = self:GetPrice(id)
    if ah and not self:PriceTrust(id, nil) then net = ah * (1 - self.AH_CUT) end      -- a parked or manipulated price is not what loot sells for
    local _, _, _, _, _, _, _, _, _, _, sell = GetItemInfo(id)
    return math.max(net, sell or 0)
end

---------------------------------------------------------------------------
-- Farming session
---------------------------------------------------------------------------
function FG:ProfitActive()
    local p = self:ProfitDB()
    return p.live ~= nil
end

function FG:ProfitElapsed()
    local p = self:ProfitDB()
    if not p.live then return 0 end
    return math.max(0, time() - p.live.t0)
end

function FG:ProfitStart()
    local p = self:ProfitDB()
    if p.live then return end
    p.live = { t0 = time(), gold = 0, items = 0, recent = {} }
    self:Print("Profit tracker started: looted items and coin are being counted.")
    if self.ProfitUpdate then self:ProfitUpdate() end
end

function FG:ProfitStop()
    local p = self:ProfitDB()
    local s = p.live
    if not s then return end
    local secs = math.max(0, time() - s.t0)
    p.farm.secs = p.farm.secs + secs
    p.farm.sessions = p.farm.sessions + 1
    if s.gold > p.farm.best then p.farm.best = s.gold end
    table.insert(p.sessions, 1, { t = s.t0, secs = secs, gold = s.gold })
    while #p.sessions > 20 do table.remove(p.sessions) end
    p.live = nil
    self:Print(("Profit tracker stopped: %s in %d min."):format(self.FormatMoney(s.gold, true), floor(secs / 60)))
    if self.ProfitUpdate then self:ProfitUpdate() end
end

-- wipes every profit statistic: running session, lifetime totals, daily history, crafted-item ledger
function FG:ProfitClearAll()
    self.db.profit = nil
    self:ProfitDB()
    self:Print("All profit tracking data was cleared.")
    if self.ProfitUpdate then self:ProfitUpdate() end
end

function FG:ProfitResetSession()
    local p = self:ProfitDB()
    if p.live then p.live = { t0 = time(), gold = 0, items = 0, recent = {} } end
    if self.ProfitUpdate then self:ProfitUpdate() end
end

local function AddFarm(id, qty, value)
    local p = FG:ProfitDB()
    local s = p.live
    if not s then return end
    s.gold = s.gold + value
    p.farm.total = p.farm.total + value
    Day(p).farm = Day(p).farm + value
    if id then
        s.items = s.items + qty
        p.farm.items = p.farm.items + qty
        p.farm.byItem[id] = (p.farm.byItem[id] or 0) + value
        table.insert(s.recent, 1, { id = id, qty = qty, value = value })
        while #s.recent > RECENT_KEPT do table.remove(s.recent) end
    else
        p.farm.coin = p.farm.coin + value
    end
    if FG.ProfitUpdate then FG:ProfitUpdate() end
end

---------------------------------------------------------------------------
-- Chat message patterns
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
        loot = { { MakePattern(LOOT_ITEM_SELF_MULTIPLE), true }, { MakePattern(LOOT_ITEM_SELF), false } },
        created = { { MakePattern(LOOT_ITEM_CREATED_SELF_MULTIPLE), true }, { MakePattern(LOOT_ITEM_CREATED_SELF), false } },
        sold = MakePattern(AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s"),
    }
    return pats
end

local function ParseItem(msg, list)
    for _, e in ipairs(list) do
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

-- "You loot 3 Silver 20 Copper" -> copper
local function ParseMoney(msg)
    local function part(word, fallback)
        return tonumber(msg:match("(%d+)%s+" .. (word or fallback))) or 0
    end
    return part(GOLD, "Gold") * 10000 + part(SILVER, "Silver") * 100 + part(COPPER, "Copper")
end

---------------------------------------------------------------------------
-- Crafting ledger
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

local function OnCrafted(id, qty)
    if not id then return end
    local r = RecipeFor(id)
    if not r then return end                       -- not one of the crafts we know
    local p = FG:ProfitDB()
    local unit = 0
    local e = FG:EvalRecipe(r)
    if e and e.cost then unit = e.cost / ((r[5] and r[5] > 0) and r[5] or 1) end
    local l = p.craft.byItem[id]
    if not l then
        l = { n = 0, cost = 0, unsold = 0, sold = 0, rev = 0, profit = 0 }
        p.craft.byItem[id] = l
    end
    l.n, l.cost, l.unsold = l.n + qty, l.cost + unit * qty, l.unsold + qty
    p.craft.crafts = p.craft.crafts + qty
    if FG.ProfitUpdate then FG:ProfitUpdate() end
end

local nameToId
local function ItemIdByName(name)
    if not nameToId then
        nameToId = {}
        for id, n in pairs(D.names or {}) do nameToId[n:lower()] = id end
    end
    return nameToId[(name or ""):lower()]
end

-- money received from one "Auction successful" mail
local function OnAuctionSold(name, money)
    local p = FG:ProfitDB()
    local id = ItemIdByName(name)
    local l = id and p.craft.byItem[id]
    p.ah.revenue = p.ah.revenue + money
    p.ah.count = p.ah.count + 1
    if not (l and l.unsold > 0) then return end        -- an auction that was not one of our crafts
    local unitNet = (FG:GetPrice(id) or 0) * (1 - FG.AH_CUT)
    local qty = 1
    if unitNet > 0 then qty = math.max(1, floor(money / unitNet + 0.5)) end
    qty = math.min(qty, l.unsold)
    local cost = qty * (l.cost / math.max(1, l.n))
    local profit = money - cost
    l.unsold, l.sold = l.unsold - qty, l.sold + qty
    l.rev, l.profit = l.rev + money, l.profit + profit
    p.craft.revenue, p.craft.cost = p.craft.revenue + money, p.craft.cost + cost
    p.craft.profit, p.craft.sold = p.craft.profit + profit, p.craft.sold + qty
    Day(p).craft = Day(p).craft + profit
    -- (no chat line here: the ledger, Ledger.lua, reports every sale; this older record only feeds the Classic Profit tab)
    if FG.ProfitUpdate then FG:ProfitUpdate() end
end

---------------------------------------------------------------------------
-- Mailbox: money of sale mails that disappeared from the inbox = money collected
---------------------------------------------------------------------------
local GetNum = GetInboxNumItems or (C_Mail and C_Mail.GetNumItems)
local GetHeader = GetInboxHeaderInfo or (C_Mail and C_Mail.GetInboxHeaderInfo)

local function MailSnapshot()
    local out = {}
    if not (GetNum and GetHeader) then return out end
    local n = GetNum()
    n = type(n) == "number" and n or 0
    for i = 1, n do
        local _, _, _, subject, money = GetHeader(i)
        if type(subject) == "string" and type(money) == "number" and money > 0 then
            out[#out + 1] = { subject = subject, money = money }
        end
    end
    return out
end

local lastMail
local function OnMailChanged()
    local now = MailSnapshot()
    if lastMail then
        -- multiset difference: sale mails that had money before and no longer do
        local remaining = {}
        for _, m in ipairs(now) do
            local k = m.subject .. "\n" .. m.money
            remaining[k] = (remaining[k] or 0) + 1
        end
        local soldPat = Patterns().sold
        for _, m in ipairs(lastMail) do
            local k = m.subject .. "\n" .. m.money
            if remaining[k] and remaining[k] > 0 then
                remaining[k] = remaining[k] - 1
            else
                local name = soldPat and m.subject:match(soldPat)
                if name then OnAuctionSold(name, m.money) end
            end
        end
    end
    lastMail = now
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, msg, ...)
    msg = FG.Plain(msg)                                  -- (a secret value in combat: that message is skipped)
    if msg == nil and event:find("^CHAT_MSG") then return end
    if not FG.db then return end
    if event == "CHAT_MSG_LOOT" then
        local P = Patterns()
        local id, qty = ParseItem(msg, P.created)
        if id then OnCrafted(id, qty); return end
        id, qty = ParseItem(msg, P.loot)
        if id and FG:ProfitActive() then
            AddFarm(id, qty, floor(FG:ProfitUnitValue(id) * qty))
        end
    elseif event == "CHAT_MSG_MONEY" then
        if FG:ProfitActive() then
            local c = ParseMoney(msg)
            if c > 0 then AddFarm(nil, 0, c) end
        end
    elseif event == "MAIL_SHOW" then
        lastMail = MailSnapshot()
    elseif event == "MAIL_INBOX_UPDATE" then
        OnMailChanged()
    elseif event == "MAIL_CLOSED" then
        lastMail = nil
    end
end)
