-- Capitalism!: sales per day, estimated from the player's own Full Scans (no shipped numbers, no web).
--
-- Every Full Scan stores, per item, how many were listed and how long they had left. Comparing two scans:
--   units listed in the old scan
--   - units that ran out of time in between (estimated from their remaining-time band)
--   - units still listed now
--   = units that were bought (or cancelled) in between
-- That figure is divided by the days between the scans and averaged over the last ~2 weeks of scans.
-- Buyers take the cheapest units first, so no more units count as sold than were listed near the market price in the old scan
-- (c, see Scan.lua Settle): dear listings that vanish were cancelled or reposted, not bought. Cancels of cheap units still count,
-- so the figure is shown as "up to".
local ADDON, FG = ...

-- remaining-time bands of an auction, in hours: {from, to}
local BANDS = { { 0, 0.5 }, { 0.5, 2 }, { 2, 12 }, { 12, 48 } }
local MIN_GAP_HOURS = 0.5       -- scans closer together than this do not tell us anything
local MAX_GAP_HOURS = 48        -- further apart than this and every auction has expired: start a new baseline
local WINDOW_DAYS = 14          -- older history fades out so the number follows the market

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

-- On disk each item is one short string "q,c,sold,days,b1,b2,b3,b4" (a table per item made the history ~800 KB).
-- Older saves hold tables: both are read.
local function Num(v)
    if not v then return "" end
    if v == math.floor(v) then return ("%d"):format(v) end
    return ("%.4g"):format(v)
end
local function PackH(h)
    local b = h.b or {}
    return table.concat({ Num(h.q or 0), Num(h.c), Num(h.sold or 0), Num(h.days or 0), Num(b[1] or 0), Num(b[2] or 0), Num(b[3] or 0), Num(b[4] or 0) }, ",")
end
local function UnpackH(v)
    if type(v) == "table" then return v end
    if type(v) ~= "string" then return nil end
    local q, c, sold, days, b1, b2, b3, b4 = v:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*)$")
    if not q then return nil end
    return { q = tonumber(q) or 0, c = tonumber(c), sold = tonumber(sold) or 0, days = tonumber(days) or 0,
             b = { tonumber(b1) or 0, tonumber(b2) or 0, tonumber(b3) or 0, tonumber(b4) or 0 } }
end

-- Saves from before 2.3.0 hold a table per item (about 5 MB in memory for 7,000 items); they were only packed at the next scan.
-- Packed once at load instead (Core.lua, ADDON_LOADED).
function FG:PackHistory()
    local h = self.db and self.db.history
    if type(h) ~= "table" then return end
    for id, v in pairs(h) do
        if type(v) == "table" then h[id] = PackH(v) end
    end
end

-- Called with the result of a finished Full Scan: result[itemId] = { p = unitPrice, q = quantity, b = {n1, n2, n3, n4} }
function FG:RecordScanHistory(result, now)
    local db = self.db
    local H = {}
    for id, v in pairs(db.history or {}) do H[id] = UnpackH(v) end
    local last = db.historyTime
    local gapH = last and ((now - last) / 3600) or nil
    if gapH and gapH < MIN_GAP_HOURS then return end      -- keep the older scan as the baseline

    if gapH and gapH <= MAX_GAP_HOURS then
        local days = gapH / 24
        for id, h in pairs(H) do
            local e = result[id]
            local now_q = e and e.q or 0
            local expired = 0
            for b = 1, 4 do
                local lo, hi = BANDS[b][1], BANDS[b][2]
                expired = expired + (h.b[b] or 0) * clamp((gapH - lo) / (hi - lo), 0, 1)
            end
            local sold = math.max(0, (h.q - expired) - now_q)
            if h.c and sold > h.c then sold = h.c end
            h.sold = (h.sold or 0) + sold
            h.days = (h.days or 0) + days
            if h.days > WINDOW_DAYS then
                local k = WINDOW_DAYS / h.days
                h.sold, h.days = h.sold * k, h.days * k
            end
        end
    elseif gapH then
        for _, h in pairs(H) do h.sold, h.days = 0, 0 end        -- too long ago to compare
    end

    -- the new scan becomes the baseline for the next comparison
    for id, h in pairs(H) do
        if not result[id] then h.q, h.b, h.c = 0, { 0, 0, 0, 0 }, nil end
    end
    for id, e in pairs(result) do
        local h = H[id]
        if not h then h = { sold = 0, days = 0 }; H[id] = h end
        h.q = e.q
        h.c = (e.c and e.c < e.q) and e.c or nil
        h.b = e.b or { 0, 0, e.q, 0 }
    end
    for id, h in pairs(H) do                                  -- forget items that are gone and never sold
        if h.q == 0 and (h.sold or 0) < 0.01 and (h.days or 0) > 5 then H[id] = nil end
    end
    local packed = {}
    for id, h in pairs(H) do packed[id] = PackH(h) end
    db.history = packed
    db.historyTime = now
end

-- Estimated units sold per day, and how many days of scans it is based on. nil until two Full Scans are far enough apart.
function FG:SoldPerDay(id)
    local H = self.db and self.db.history
    local v = H and H[id]
    if not v then return nil end
    local sold, days
    if type(v) == "string" then
        sold, days = v:match("^[^,]*,[^,]*,([^,]*),([^,]*),")
        sold, days = tonumber(sold), tonumber(days)
    else
        sold, days = v.sold, v.days
    end
    if not (sold and days) or days < 0.02 then return nil end
    return sold / days, days
end

function FG.FormatPerDay(v)
    if not v then return nil end
    if v < 0.05 then return "0" end
    if v < 10 then return string.format("%.1f", v) end
    return string.format("%.0f", v)
end

function FG:HasSalesHistory()
    return self.db and self.db.history and self.db.historyTime and next(self.db.history) ~= nil
end
