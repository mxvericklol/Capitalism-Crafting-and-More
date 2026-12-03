-- Capitalism!: measures in game what the data can only estimate, from your own hand-ins.
--   Crates: the Merchant's Favor a filled Waylaid Crate gives (16 of 30 crate values are not confirmed). When Favor goes up and a crate
--           left your bags a moment before, the gain is that crate's.
--   Writs : the coins a Craftsman's Writ pays (all writ pouch values are estimates from player reports). When a writ leaves your bags,
--           the money that comes in the next moments is its pay; if a pouch (an item with "Pouch" in its name) comes instead, the money
--           looted when that pouch is opened is.
-- db.favorLog[crate] = { n, sum }   db.writLog[writ] = { n, sum }   Favor.lua uses the averages once there are any.
local ADDON, FG = ...
local D = FG.Data

local FAVOR_CURRENCY = 3402             -- Merchant's Favor (Wowhead: WoW Forever currency 3402)
local WINDOW = 8                        -- seconds between a hand-in and its reward

local S = {}
FG.SelfLog = S

local crateIds, writIds
local function Ids()
    if crateIds then return end
    crateIds, writIds = {}, {}
    for _, c in ipairs(D.crates or {}) do crateIds[c[1]] = true end
    for _, w in ipairs(D.writs or {}) do writIds[w[1]] = true end
end

local function Counts() return FG.BagCounts() end

local function Favor()
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, FAVOR_CURRENCY)
    if not ok or type(info) ~= "table" then return nil end
    return FG.Plain(info.quantity)
end

local function Money()
    local ok, m = pcall(GetMoney)
    return ok and FG.Plain(m) or nil
end

local function Log(key, id, value)
    if not (FG.db and id and value and value > 0) then return end
    FG.db[key] = FG.db[key] or {}
    local e = FG.db[key][id] or { n = 0, sum = 0 }
    e.n, e.sum = e.n + 1, e.sum + value
    FG.db[key][id] = e
end
S.Log = Log

-- the measured average, or nil
function S.Favor(crate) local e = FG.db and FG.db.favorLog and FG.db.favorLog[crate] return e and e.n > 0 and e.sum / e.n or nil, e and e.n end
function S.Pouch(writ) local e = FG.db and FG.db.writLog and FG.db.writLog[writ] return e and e.n > 0 and e.sum / e.n or nil, e and e.n end

local last = {}                         -- bag counts, favor and money at the last look
local recent = {}                       -- { id, kind = "crate"|"writ", t } items that just left the bags
local pouches = {}                      -- [pouch item id] = writ id (a pouch a writ gave)
local openedPouch                       -- { writ, t, money } a pouch that just left the bags
local early = {}                        -- { kind = "favor"|"money", gain, t } a reward seen before the bags showed what was handed in

local function Look()
    Ids()
    local now = GetTime()
    local counts, favor, money = Counts(), Favor(), Money()
    if last.counts then
        for id, n in pairs(last.counts) do
            local gone = n - (counts[id] or 0)
            if gone > 0 then
                if crateIds[id] then recent[#recent + 1] = { id = id, kind = "crate", n = gone, t = now }
                elseif writIds[id] then recent[#recent + 1] = { id = id, kind = "writ", n = gone, t = now }
                elseif pouches[id] then openedPouch = { writ = pouches[id], t = now, n = gone }; pouches[id] = nil end
            end
        end
        -- a pouch that came right after a writ was handed in
        for id, n in pairs(counts) do
            if n > (last.counts[id] or 0) and not crateIds[id] and not writIds[id] then
                local name = FG.ItemName and FG:ItemName(id) or ""
                if type(name) == "string" and name:find("Pouch") then
                    for i = #recent, 1, -1 do
                        local r = recent[i]
                        if r.kind == "writ" and now - r.t < WINDOW then pouches[id] = r.id; r.pouch = true; break end
                    end
                end
            end
        end
    end
    if favor and last.favor and favor > last.favor then early[#early + 1] = { kind = "favor", gain = favor - last.favor, t = now } end
    if money and last.money and money > last.money then early[#early + 1] = { kind = "money", gain = money - last.money, t = now } end
    -- match the rewards (seen now or a moment ago) with what was handed in
    for i = #early, 1, -1 do
        local g = early[i]
        local used = false
        if g.kind == "favor" then                                   -- Favor: the crate that just left
            for j = #recent, 1, -1 do
                local r = recent[j]
                if r.kind == "crate" and g.t >= r.t - 2 and math.abs(now - r.t) < WINDOW then
                    Log("favorLog", r.id, g.gain / r.n); table.remove(recent, j); used = true; break
                end
            end
        elseif openedPouch and now - openedPouch.t < WINDOW and g.t >= openedPouch.t then    -- money: an opened pouch
            Log("writLog", openedPouch.writ, g.gain / openedPouch.n); openedPouch = nil; used = true
        else                                                        -- or a writ that pays directly
            for j = #recent, 1, -1 do
                local r = recent[j]
                if r.kind == "writ" and not r.pouch and g.t >= r.t - 2 and math.abs(now - r.t) < WINDOW then
                    Log("writLog", r.id, g.gain / r.n); table.remove(recent, j); used = true; break
                end
            end
        end
        if used or now - g.t > WINDOW then table.remove(early, i) end
    end
    for i = #recent, 1, -1 do if now - recent[i].t > (recent[i].pouch and 600 or WINDOW) then table.remove(recent, i) end end
    last.counts, last.favor, last.money = counts, favor or last.favor, money or last.money
end
S.Look = Look

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event)
    if not FG.db then return end
    if event == "PLAYER_LOGIN" then
        if C_Timer then C_Timer.After(3, function() pcall(Look) end) end
        return
    end
    pcall(Look)
end)
