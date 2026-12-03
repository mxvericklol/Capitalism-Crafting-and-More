-- Capitalism!: what your other characters hold. Each character notes what is in its bags (whenever they change) and in its bank
-- (whenever the bank is open), so the Craft Queue, the crates and the item tooltip can say "on your other characters: 12".
-- db.inventory[char] = { name, t, bags = "id:n,id:n,...", bank = "id:n,..." }   (packed strings: a table per item was too big)
local ADDON, FG = ...
local L = FG.L

local Inv = {}
FG.Inventory = Inv

local function CharKey()
    return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

local function Pack(t)
    local out = {}
    for id, n in pairs(t) do out[#out + 1] = id .. ":" .. n end
    table.sort(out)
    return table.concat(out, ",")
end
local function Unpack(s)
    local t = {}
    if type(s) ~= "string" then return t end
    for id, n in s:gmatch("(%d+):(%d+)") do t[tonumber(id)] = tonumber(n) end
    return t
end
Inv.Pack, Inv.Unpack = Pack, Unpack

local function Read(bags)
    local out = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return out end
    for _, bag in ipairs(bags) do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
        for slot = 1, (ok and slots) or 0 do
            local ok2, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok2 and type(info) == "table" and info.itemID then
                local id, n = FG.Plain(info.itemID, info.stackCount)
                if id then out[id] = (out[id] or 0) + (n or 1) end
            end
        end
    end
    return out
end

local function Own()
    local db = FG.db
    if not db then return nil end
    db.inventory = db.inventory or {}
    local k = CharKey()
    local c = db.inventory[k]
    if not c then c = {}; db.inventory[k] = c end
    c.name = UnitName and UnitName("player") or "?"
    c.t = time()
    return c
end

local function BankList()
    local t = { BANK_CONTAINER or -1 }
    local first = (NUM_BAG_SLOTS or 4) + 1
    for b = first + 1, first + (NUM_BANKBAGSLOTS or 6) do t[#t + 1] = b end
    if REAGENTBANK_CONTAINER then t[#t + 1] = REAGENTBANK_CONTAINER end
    return t
end

function Inv.SaveBags() local c = Own(); if c then c.bags = Pack(FG.BagCounts()) end end
function Inv.SaveBank() local c = Own(); if c then c.bank = Pack(Read(BankList())); c.bankT = time() end end

-- how many of an item your OTHER characters of this realm hold: total, { { name, bags, bank }, ... }
local cache, cacheT = nil, 0
function Inv.Others(id)
    if not (FG.db and FG.db.inventory and id) then return 0, {} end
    if not cache or GetTime() - cacheT > 5 then
        cache, cacheT = {}, GetTime()
        local realm = "-" .. (GetRealmName and GetRealmName() or "?")
        local me = CharKey()
        for k, c in pairs(FG.db.inventory) do
            if k ~= me and k:sub(-#realm) == realm then
                cache[#cache + 1] = { name = c.name or k, bags = Unpack(c.bags), bank = Unpack(c.bank) }
            end
        end
    end
    local total, who = 0, {}
    for _, c in ipairs(cache) do
        local a, b = c.bags[id] or 0, c.bank[id] or 0
        if a + b > 0 then
            total = total + a + b
            who[#who + 1] = { name = c.name, bags = a, bank = b }
        end
    end
    table.sort(who, function(x, y) return x.bags + x.bank > y.bags + y.bank end)
    return total, who
end

-- tooltip lines: "On your other characters: 12" and who holds them (at most 4)
function Inv.AddTooltip(tt, id)
    local total, who = Inv.Others(id)
    if total <= 0 then return end
    tt:AddDoubleLine(L["On your other characters:"], tostring(total), 0.7, 0.7, 0.7, 1, 1, 1)
    for i, w in ipairs(who) do
        if i > 4 then break end
        local where = (w.bags > 0 and w.bank > 0) and (w.bags .. " bags, " .. w.bank .. " bank") or (w.bank > 0 and (w.bank .. " in the bank") or tostring(w.bags))
        tt:AddDoubleLine("   " .. w.name, where, 0.6, 0.6, 0.6, 0.8, 0.8, 0.8)
    end
end

local pending = false
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_LOGOUT" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local bankOpen = false
ev:SetScript("OnEvent", function(_, event)
    if not FG.db then return end
    if event == "BANKFRAME_OPENED" then bankOpen = true; pcall(Inv.SaveBank); return end
    if event == "BANKFRAME_CLOSED" then if bankOpen then pcall(Inv.SaveBank) end bankOpen = false; return end
    if event == "PLAYERBANKSLOTS_CHANGED" then if bankOpen then pcall(Inv.SaveBank) end return end
    if event == "PLAYER_LOGOUT" then pcall(Inv.SaveBags); if bankOpen then pcall(Inv.SaveBank) end return end
    if pending or not C_Timer then return end
    pending = true
    C_Timer.After(2, function()
        pending = false
        pcall(Inv.SaveBags)
        if bankOpen and BankFrame and BankFrame.IsShown and not BankFrame:IsShown() then bankOpen = false end
        if bankOpen then pcall(Inv.SaveBank) end
    end)
end)
