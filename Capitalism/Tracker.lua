-- Capitalism!: the manual profit tracker. The run window of the gathering routes, without the navigation: start it at any time (running your own
-- route, questing, anything) and it counts what comes into your bags at what it sells for (the Auction House after its cut, or the vendor price
-- when that is more), the coin you loot and the gold quests give you. What it counts is booked to the profit ledger at once, and the
-- running session is kept in the saved variables: a /reload, a logout or a disconnect picks the session up where it was. Stop (or
-- Reset, which starts a new session) only closes it.
-- (A crash of the game itself still loses what changed since the last reload or logout: the game writes saved variables only then.)
-- Items that come into the bags from a mailbox, a vendor, the bank, the Auction House or a trade are not counted (they were not made on your
-- way): the bags are measured again when those windows close.
local ADDON, FG = ...
local L = FG.L

local T = {}
FG.Tracker = T

local state                        -- the session, or nil
local hud

local function M() return FG.M end

local function Clock(s)
    s = math.floor(s + 0.5)
    local h = math.floor(s / 3600)
    local m = math.floor((s % 3600) / 60)
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s % 60) end
    return ("%d:%02d"):format(m, s % 60)
end

local function Money(c) return FG.FormatMoney(c or 0) end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
local function BagCounts()
    local out = {}
    for id, n in pairs(FG.BagCounts()) do out[id] = n end              -- (a copy: the shared read is never changed)
    -- what you wear counts too (0 ammo, 1-19 gear, 20-23 bags): changing gear or an equipment set moves items between you and your
    -- bags, and that is not a gain
    if GetInventoryItemID then
        for slot = 0, 23 do
            local ok, id = pcall(GetInventoryItemID, "player", slot)
            id = ok and FG.Plain(id) or nil
            if id then out[id] = (out[id] or 0) + 1 end
        end
    end
    return out
end

local function UnitValue(id)
    local ah = FG.Farm and FG.Farm.SellValue and FG.Farm.SellValue(id) or 0
    local vendor = FG:VendorSellPrice(id, nil) or 0
    if vendor == 0 and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return math.max(ah, vendor)
end

local ShowGain, Draw

local function Sync() if state then FG:LedgerTrackerSync(state) end end

local function Total()
    local items = 0
    for _, it in ipairs(state.itemList) do items = items + it.gold end
    return items
end

local function Gain(id, qty)
    local e = state.items[id]
    local isNew = not e
    if not e then
        e = { id = id, n = 0, gold = 0 }
        state.items[id] = e
        state.itemList[#state.itemList + 1] = e
    end
    e.unit = UnitValue(id)
    e.n = e.n + qty
    e.gold = e.unit * e.n
    state.itemsGold = Total()
    if ShowGain then ShowGain(e, isNew) end
end

local function CharKey()
    return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

-- while one of these windows is open, what moves in the bags is not what you made
local BUSY = { MERCHANT_SHOW = "merchant", AUCTION_HOUSE_SHOW = "ah", MAIL_SHOW = "mail", BANKFRAME_OPENED = "bank", TRADE_SHOW = "trade", GUILDBANKFRAME_OPENED = "gbank" }
local FREE = { MERCHANT_CLOSED = "merchant", AUCTION_HOUSE_CLOSED = "ah", MAIL_CLOSED = "mail", BANKFRAME_CLOSED = "bank", TRADE_CLOSED = "trade", GUILDBANKFRAME_CLOSED = "gbank" }

-- A paused tracker starts again by itself with the next thing you gain (an item, coin, quest gold): that gain is counted.
-- What moves while a vendor, the mailbox, the bank, the Auction House or a trade is open does not wake it.
local function Wake()
    if not (state and state.paused) then return end
    state.paused = false
    FG:Print(L["Profit tracker resumed: you gained something."])
    if FG.TrackerChanged then FG:TrackerChanged() end
end

local function OnBags()
    if not state then return end
    local now = BagCounts()
    if state.loading or next(state.busy) or not state.bag then state.bag = now return end
    if state.paused then
        local gained = false
        for id, c in pairs(now) do if c > (state.bag[id] or 0) then gained = true break end end
        if not gained then state.bag = now return end
        Wake()
    end
    local any = false
    for id, c in pairs(now) do
        local prev = state.bag[id] or 0
        if c > prev then Gain(id, c - prev); any = true end
    end
    state.bag = now
    if any then Sync() end
end

local ev = CreateFrame("Frame")
local names = { "BAG_UPDATE_DELAYED", "CHAT_MSG_MONEY", "QUEST_TURNED_IN", "EQUIPMENT_SWAP_PENDING", "EQUIPMENT_SWAP_FINISHED" }
for k in pairs(BUSY) do names[#names + 1] = k end
for k in pairs(FREE) do names[#names + 1] = k end
for _, name in ipairs(names) do pcall(ev.RegisterEvent, ev, name) end

local function CoinFromMessage(msg)
    local g = GOLD_AMOUNT and msg:match((GOLD_AMOUNT:gsub("%%d", "(%%d+)")))
    local s = SILVER_AMOUNT and msg:match((SILVER_AMOUNT:gsub("%%d", "(%%d+)")))
    local c = COPPER_AMOUNT and msg:match((COPPER_AMOUNT:gsub("%%d", "(%%d+)")))
    return (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
end

ev:SetScript("OnEvent", function(_, event, a, b, c)
    a, b, c = FG.Plain(a, b, c)                          -- (secret values in combat are skipped)
    if not state then return end
    if BUSY[event] then state.busy[BUSY[event]] = true return end
    if FREE[event] then
        state.busy[FREE[event]] = nil
        C_Timer.After(0.5, function() if state and not next(state.busy) then state.bag = BagCounts() end end)
        return
    end
    if event == "EQUIPMENT_SWAP_PENDING" then
        state.busy.equip = true                              -- an equipment set is being put on: the bags shuffle
    elseif event == "EQUIPMENT_SWAP_FINISHED" then
        C_Timer.After(0.5, function()
            if not state then return end
            state.busy.equip = nil
            if not next(state.busy) then state.bag = BagCounts() end
        end)
    elseif event == "BAG_UPDATE_DELAYED" then
        OnBags()
    elseif event == "CHAT_MSG_MONEY" then
        local coin = CoinFromMessage(a or "")
        if coin > 0 and not (state.lastQuest and GetTime() - state.lastQuest.at < 2 and state.lastQuest.money == coin) then
            Wake()
            state.coin = state.coin + coin
            Sync()
        end
    elseif event == "QUEST_TURNED_IN" then
        local money = tonumber(c) or 0                          -- (questID, experience, money)
        if money > 0 then
            Wake()
            state.quest = state.quest + money
            state.quests = state.quests + 1
            state.lastQuest = { at = GetTime(), money = money }
            Sync()
        elseif not state.paused then
            state.quests = state.quests + 1
        end
    end
end)

function T.Total()
    if not state then return 0 end
    return (state.itemsGold or 0) + state.coin + state.quest
end

---------------------------------------------------------------------------
-- The window: the run window of a route, without the arrow
---------------------------------------------------------------------------
local function BuildHud()
    if hud then return hud end
    local m = M()
    local f = m.Panel(UIParent, "bg", "frame")
    f:SetSize(264, 246)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, rp, x, y = s:GetPoint()
        FG.db.trackerPos = { p, rp, x, y }
    end)
    local pos = FG.db.trackerPos or FG.db.farmPos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 60) end

    f.icon = m.IconBox(f, 32, "Interface\\Icons\\INV_Misc_Coin_17", "gold")
    f.icon:SetPoint("TOPLEFT", 10, -10)
    f.title = m.Text(f, 13, "text")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, -1)
    f.title:SetWidth(180)
    f.title:SetText(L["Tracking Profit"])
    f.sub = m.Text(f, 10, "mute")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.sub:SetWidth(180)
    f.close = m.Button(f, "x", 20, 20)
    f.close:SetPoint("TOPRIGHT", -6, -6)
    f.close.tip = L["Stop the tracker"]
    f.close:SetScript("OnClick", function() T.Stop() end)

    -- the big number: what has been made
    local big = CreateFrame("Frame", nil, f)
    big:SetPoint("TOPLEFT", 10, -52)
    big:SetSize(244, 44)
    local bg = big:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(m.RGB("panel"))
    f.bigLabel = m.Text(big, 9, "mute")
    f.bigLabel:SetPoint("TOPLEFT", 10, -7)
    f.bigLabel:SetText(L["PROFIT SO FAR"])
    f.big = m.Text(big, 17, "gold")
    f.big:SetPoint("BOTTOMLEFT", 10, 7)

    f.stats = {}
    local labels = { "TIME", "GOLD / HOUR", "ITEMS", "QUEST GOLD" }
    for i, l in ipairs(labels) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local t = m.Panel(f, "panel", "border")
        t:SetSize(120, 38)
        t:SetPoint("TOPLEFT", 10 + col * 124, -102 - row * 42)
        t.label = m.Text(t, 9, "mute"); t.label:SetPoint("TOPLEFT", 7, -5); t.label:SetText(l)
        t.value = m.Text(t, 13, "text"); t.value:SetPoint("BOTTOMLEFT", 7, 5)
        f.stats[i] = t
    end
    f.counts = m.Text(f, 10, "mute")
    f.counts:SetPoint("TOPLEFT", 12, -192)
    f.counts:SetWidth(240)

    f.pause = m.Button(f, L["Pause"], 74, 22)
    f.pause:SetPoint("BOTTOMLEFT", 10, 10)
    f.pause.tip = L["Stop the clock until you gain something (an item, coin or quest gold): the tracker then resumes by itself"]
    f.pause:SetScript("OnClick", function() T.Pause() end)
    f.reset = m.Button(f, L["Reset"], 74, 22)
    f.reset:SetPoint("LEFT", f.pause, "RIGHT", 6, 0)
    f.reset.tip = L["Close this session (what it counted is already booked) and start a new count from nothing"]
    f.reset:SetScript("OnClick", function() T.Reset() end)
    f.stopBtn = m.Button(f, L["Stop"], 74, 22, true)
    f.stopBtn:SetPoint("LEFT", f.reset, "RIGHT", 6, 0)
    f.stopBtn:SetScript("OnClick", function() T.Stop() end)

    -- what came into the bags: a row per item, new ones fade in, an item already there just goes up
    local lp = m.Panel(f, "bg", "frame")
    lp:SetWidth(264)
    lp:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -3)
    lp.title = m.Text(lp, 9, "mute")
    lp.title:SetPoint("TOPLEFT", 10, -8)
    lp.title:SetText(L["ITEMS GAINED"])
    lp.sum = m.Text(lp, 9, "mute", "RIGHT")
    lp.sum:SetPoint("TOPRIGHT", -10, -8)
    lp.rows = {}
    lp:Hide()
    f.loot = lp

    f:Hide()
    hud = f
    return f
end

-- The list under the window is short: the items worth the most come first (then the ones you have the most of), LOOT_MAX of them, and what does
-- not fit is counted in one line at the bottom. A new item fades in; an item that moves up or down the list just changes row.
local LOOT_ROW, LOOT_MAX = 20, 8

ShowGain = function(e, isNew)
    if not hud then return end
    local lp = hud.loot
    local m = M()
    local list = {}
    for _, it in ipairs(state.itemList) do list[#list + 1] = it end
    table.sort(list, function(x, y)
        if x.gold ~= y.gold then return x.gold > y.gold end
        if x.n ~= y.n then return x.n > y.n end
        return x.id < y.id
    end)
    local shown = math.min(#list, LOOT_MAX)
    for i = 1, shown do
        local it = list[i]
        local row = lp.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, lp)
            row:SetSize(244, LOOT_ROW)
            row:SetPoint("TOPLEFT", lp, "TOPLEFT", 10, -22 - (i - 1) * LOOT_ROW)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 0, 0)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.name = m.Text(row, 11, "text")
            row.name:SetPoint("LEFT", 22, 0); row.name:SetWidth(112)
            row.qty = m.Text(row, 11, "gold", "RIGHT")
            row.qty:SetPoint("LEFT", 136, 0); row.qty:SetWidth(34)
            row.val = m.Text(row, 11, "text", "RIGHT")
            row.val:SetPoint("RIGHT", 0, 0); row.val:SetWidth(70)
            lp.rows[i] = row
        end
        if row.itemId ~= it.id then
            row.itemId = it.id
            row.icon:SetTexture(FG:ItemIcon(it.id))
            row.name:SetText(FG:ColoredItemName(it.id))
            if lp:IsShown() or isNew then                     -- an item that comes into the list fades in
                row:SetAlpha(0)
                local t = 0
                m.Animate(function(dt)
                    t = t + dt
                    row:SetAlpha(math.min(1, t / 0.35))
                    return t >= 0.35
                end)
            end
        end
        row.qty:SetText("x" .. it.n)
        row.val:SetText(Money(it.gold))
        row:Show()
    end
    for i = shown + 1, #lp.rows do
        lp.rows[i]:Hide()
        lp.rows[i].itemId = nil
    end
    -- what is not listed: how many items, and what they came to
    local rest, restGold = #list - shown, 0
    for i = shown + 1, #list do restGold = restGold + list[i].gold end
    if not lp.more then
        lp.more = m.Text(lp, 10, "mute")
        lp.more:SetPoint("BOTTOMLEFT", 10, 8)
    end
    if rest > 0 then
        lp.more:SetText((L["+ %d more items  -  %s"]):format(rest, Money(restGold)))
        lp.more:Show()
    else
        lp.more:Hide()
    end
    lp:SetHeight(30 + shown * LOOT_ROW + (rest > 0 and 14 or 0))
    lp:Show()
    if state then lp.sum:SetText(Money(state.itemsGold or 0)) end
end

-- names that arrived after a row was drawn (an item new to the game client): drawn again (Core.lua FG:ItemNamesChanged)
function T.RefreshNames()
    if not (hud and hud.loot) then return end
    for _, row in ipairs(hud.loot.rows) do
        if row.itemId and row:IsShown() then row.name:SetText(FG:ColoredItemName(row.itemId)) end
    end
end

Draw = function()
    if not (hud and state) then return end
    local f = hud
    local s = state
    f.sub:SetText(s.paused and L["|cffffd100paused|r"] or (L["started "] .. date("%H:%M", s.t0)))
    local total = T.Total()
    f.big:SetText(Money(total))
    f.stats[1].value:SetText(Clock(s.active))
    local rate = s.active > 60 and total * 3600 / s.active or nil
    f.stats[2].value:SetText(rate and Money(rate) or "...")
    f.stats[3].value:SetText(tostring(#s.itemList > 0 and (function() local n = 0 for _, it in ipairs(s.itemList) do n = n + it.n end return n end)() or 0))
    f.stats[4].value:SetText(Money(s.quest))
    f.counts:SetText((L["%d quests   %s coin looted"]):format(s.quests, Money(s.coin)))
    f.pause:SetLabel(s.paused and L["Resume"] or L["Pause"])
end

-- runs only while a session runs: Keep and Restore show it, and it hides itself once the session is over
local acc = 0
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self, dt)
    if not state then self:Hide() return end
    acc = acc + dt
    if acc < 0.25 then return end
    local step = acc
    acc = 0
    if not state.paused then state.active = state.active + step end
    state.syncAcc = (state.syncAcc or 0) + step
    if state.syncAcc >= 5 then state.syncAcc = 0; Sync() end         -- (the session's time on the Profit page)
    Draw()
    if FG.TrackerTick then FG:TrackerTick() end
end)

---------------------------------------------------------------------------
-- Start, pause, reset, stop
---------------------------------------------------------------------------
function T.Active() return state ~= nil end
function T.State() return state end

local function Fresh()
    local t0 = time()
    return { t0 = t0, sid = t0 .. ":" .. math.random(100000, 999999), char = CharKey(), active = 0, items = {}, itemList = {}, itemsGold = 0,
             coin = 0, quest = 0, quests = 0, paused = false, busy = {}, bag = BagCounts() }
end

-- the running session lives in the saved variables, so it outlasts a reload
local function Keep(s)
    state = s
    if FG.db then FG.db.trackerLive = s end
    if s then driver:Show() end
end

local function ClearList()
    local h = BuildHud()
    for _, r in ipairs(h.loot.rows) do r:Hide() end
    wipe(h.loot.rows)
    h.loot:Hide()
    return h
end

function T.Start()
    if state then return end
    Keep(Fresh())
    ClearList():Show()
    Draw()
    FG:Print(L["Tracking profit: what comes into your bags, the coin you loot and the gold quests give you are being counted."])
    if FG.TrackerChanged then FG:TrackerChanged() end
end

function T.Pause()
    if not state then return end
    state.paused = not state.paused
    state.bag = BagCounts()                                  -- (paused: what is in the bags now is the mark a gain is measured from)
    Draw()
    if FG.TrackerChanged then FG:TrackerChanged() end
end

function T.Reset()
    local s = state
    if not s then return end
    FG:LedgerTrackerSync(s, true)
    local total = (s.itemsGold or 0) + s.coin + s.quest
    Keep(Fresh())
    ClearList()
    Draw()
    FG:Print((L["Profit tracker: %s in %s booked, counting again from nothing."]):format(FG.FormatMoney(total, true), Clock(s.active)))
    if FG.TrackerChanged then FG:TrackerChanged() end
end

function T.Stop()
    local s = state
    if not s then return end
    Keep(nil)
    if hud then hud:Hide(); hud.loot:Hide() end
    local total = (s.itemsGold or 0) + s.coin + s.quest
    FG:LedgerTrackerSync(s, true)
    FG:Print((L["Profit tracker stopped: %s in %s."]):format(FG.FormatMoney(total, true), Clock(s.active)))
    if FG.TrackerChanged then FG:TrackerChanged() end
end

function T.Show() if state and hud then hud:Show() end end

-- After a reload or a login: a session that was running carries on. Bags are measured again only once the game has filled them, so
-- what was already in them is not counted as gained. A session left running on another character is closed (it is already booked).
local function Restore()
    local s = FG.db and FG.db.trackerLive
    if type(s) ~= "table" or state then return end
    if s.char and s.char ~= CharKey() then
        FG.db.trackerLive = nil
        FG:LedgerTrackerSync(s, true)
        FG:Print((L["Profit tracker: the session left running on %s was closed (%s, already booked)."]):format(s.char,
            FG.FormatMoney((s.itemsGold or 0) + (s.coin or 0) + (s.quest or 0), true)))
        return
    end
    -- items[id] and itemList hold the same entries: saved, they come back as two copies, so items is made again from the list
    s.items = {}
    s.itemList = s.itemList or {}
    for _, it in ipairs(s.itemList) do s.items[it.id] = it end
    s.busy, s.lastQuest, s.bag, s.loading = {}, nil, nil, true
    s.active, s.coin, s.quest, s.quests = s.active or 0, s.coin or 0, s.quest or 0, s.quests or 0
    s.char = s.char or CharKey()
    state = s
    driver:Show()
    local h = ClearList()
    h:Show()
    if #s.itemList > 0 then ShowGain(nil, false) end
    Draw()
    C_Timer.After(3, function()
        if state ~= s then return end
        s.bag, s.loading = BagCounts(), nil
    end)
    FG:Print(L["Profit tracker: carrying on with the session started "] .. date("%H:%M", s.t0) .. ".")
    if FG.TrackerChanged then FG:TrackerChanged() end
end

local loginEv = CreateFrame("Frame")
pcall(loginEv.RegisterEvent, loginEv, "PLAYER_ENTERING_WORLD")
pcall(loginEv.RegisterEvent, loginEv, "PLAYER_LOGOUT")
loginEv:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then
        if state then
            FG:LedgerTrackerSync(state)
            state.bag = nil                                         -- (measured again at login; no need to save it)
        end
        return
    end
    loginEv:UnregisterEvent("PLAYER_ENTERING_WORLD")
    Restore()
end)
