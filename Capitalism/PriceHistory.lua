-- Capitalism!: a daily price per item from your own Full Scans, for the items that matter to the addon (every material and product of
-- a recipe, everything gathered). It shows whether an item is dear or cheap against its last days: "12% above its 10-day average",
-- "cheap right now". db.priceDays[id] = "first day;p1,p2,..."  (day = days since 1970, one price per day, empty = no scan that day;
-- the last price of a day wins). Kept for DAYS days.
local ADDON, FG = ...
local D = FG.Data

local DAYS = 10
local MIN_DAYS = 3                  -- a trend needs this many earlier days
local CHEAP, DEAR = 0.8, 1.25       -- today against the median of the earlier days

local tracked
local function Tracked()
    if tracked then return tracked end
    tracked = {}
    for _, r in ipairs(D.recipes or {}) do
        tracked[r[4]] = true
        for _, g in ipairs(r[11]) do tracked[g[1]] = true end
    end
    for _, key in ipairs({ "herbs", "ores" }) do
        for _, e in ipairs(D[key] or {}) do if e[1] then tracked[e[1]] = true end end
    end
    for _, m in ipairs(D.skinning or {}) do
        for _, d in ipairs(m[7] or {}) do tracked[d[1]] = true end
    end
    return tracked
end

local function Today() return math.floor(time() / 86400) end

local function Unpack(s)
    if type(s) ~= "string" then return nil end
    local first, rest = s:match("^(%d+);(.*)$")
    if not first then return nil end
    local out, i = {}, 0
    for v in (rest .. ","):gmatch("([^,]*),") do
        out[tonumber(first) + i] = tonumber(v)
        i = i + 1
    end
    return tonumber(first), out
end

local function Pack(first, days, last)
    local t = {}
    for d = first, last do t[#t + 1] = days[d] and tostring(math.floor(days[d] + 0.5)) or "" end
    return first .. ";" .. table.concat(t, ",")
end

-- called with the prices of a finished Full Scan: prices[id] = { p = price, q = listed }
function FG:RecordPriceDay(prices)
    local db = self.db
    if not db or type(prices) ~= "table" then return end
    db.priceDays = db.priceDays or {}
    local H, want, today = db.priceDays, Tracked(), Today()
    local from = today - DAYS + 1
    for id in pairs(want) do
        local e = prices[id]
        local first, days = Unpack(H[id])
        if e and e.p and e.p > 0 and (e.q or 0) >= 1 then
            days = days or {}
            days[today] = e.p
            first = first and math.max(first, from) or today
            local lo = today
            for d = from, today do if days[d] then lo = d break end end
            H[id] = Pack(lo, days, today)
        elseif first and first < from then
            -- not listed today: the old days still age out
            local lo
            for d = from, today do if days[d] then lo = d break end end
            if lo then
                local hi = lo
                for d = lo, today do if days[d] then hi = d end end
                H[id] = Pack(lo, days, hi)
            else
                H[id] = nil
            end
        end
    end
    for id in pairs(H) do if not want[id] then H[id] = nil end end
end

-- { days = { {day, price}, ... }, median of the earlier days, today's price, ratio } or nil
function FG.PriceStats(id)
    local H = FG.db and FG.db.priceDays
    local first, days = Unpack(H and H[id])
    if not first then return nil end
    local today = Today()
    local list, earlier = {}, {}
    for d = today - DAYS + 1, today do
        if days[d] then
            list[#list + 1] = { d, days[d] }
            if d < today then earlier[#earlier + 1] = days[d] end
        end
    end
    local now = FG.GetPrice and FG:GetPrice(id)
    if #earlier < MIN_DAYS or not now then return { days = list, now = now } end
    table.sort(earlier)
    local med = earlier[math.floor((#earlier + 1) / 2)]
    return { days = list, median = med, now = now, ratio = med > 0 and now / med or nil, n = #earlier }
end

-- "12% above its 10-day average" / "cheap right now: 25% below ..." (coloured), or nil without enough days
function FG.PriceTrend(id)
    local s = FG.PriceStats(id)
    if not (s and s.ratio) then return nil end
    local pct = math.floor(math.abs(s.ratio - 1) * 100 + 0.5)
    if pct < 5 then return "|cffc8ccd6at its " .. s.n .. "-day usual|r" end
    if s.ratio <= CHEAP then return ("|cff4dd08acheap right now: %d%% below its %d-day usual|r"):format(pct, s.n) end
    if s.ratio >= DEAR then return ("|cffed5c54dear right now: %d%% above its %d-day usual|r"):format(pct, s.n) end
    return ("|cffc8ccd6%d%% %s its %d-day usual|r"):format(pct, s.ratio > 1 and "above" or "below", s.n)
end

-- true when an item is clearly cheaper than its usual (for lists)
function FG.IsCheapNow(id)
    local s = FG.PriceStats(id)
    return s and s.ratio and s.ratio <= CHEAP or false
end
