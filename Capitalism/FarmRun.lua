-- Capitalism!: the farming route runner and its run window.
-- Start a route on the Gather page and the window closes; a small window you can drag anywhere takes its place. It points at the next
-- stop (an arrow and the distance), moves on to the next one when the node is picked (or the beast is skinned), and keeps count: time,
-- gold made, things harvested, kills, laps and the gold per hour you are really making next to the estimate. Getting to the start of
-- the route (another zone, a boat, a flight) is done by the route assistant's navigation. Every finished run is kept, and the estimates
-- of that profession are corrected by what your runs really made (Farm.Calibration).
local ADDON, FG = ...
local D = FG.Data

local Run = {}
FG.FarmRun = Run

local RADIUS = 18                  -- yards: close enough to a step to be on it, and on to the next one

local state                        -- the run in progress, or nil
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
-- Calibration: what the runs of a profession really made against the estimate
---------------------------------------------------------------------------
function Run.Calibration(kind)
    local runs = FG.db and FG.db.farmRuns
    if not runs then return 1, 0 end
    local sum, n = 0, 0
    for i = #runs, 1, -1 do
        local r = runs[i]
        if r.kind == kind and r.seconds >= 600 and (r.estimate or 0) > 0 then
            sum = sum + math.min(3, (r.gold * 3600 / r.seconds) / r.estimate)
            n = n + 1
            if n >= 5 then break end
        end
    end
    if n == 0 then return 1, 0 end
    return math.max(0.25, math.min(2, sum / n)), n
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
local HARVEST = {}                 -- spell names that count as a harvest: Mining, Herb Gathering, Skinning
local function HarvestNames()
    if next(HARVEST) then return HARVEST end
    for _, id in ipairs({ 2575, 2576, 3564, 10248, 29354, 2366, 2368, 3570, 11993, 28695, 8613, 8617, 8618, 10768 }) do
        local name = GetSpellInfo and GetSpellInfo(id)
        if name then HARVEST[name] = true end
    end
    return HARVEST
end

local function CoinFromMessage(msg)
    local total = 0
    local g = GOLD_AMOUNT and msg:match((GOLD_AMOUNT:gsub("%%d", "(%%d+)")))
    local s = SILVER_AMOUNT and msg:match((SILVER_AMOUNT:gsub("%%d", "(%%d+)")))
    local c = COPPER_AMOUNT and msg:match((COPPER_AMOUNT:gsub("%%d", "(%%d+)")))
    total = (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
    return total
end

-- The bags are the truth: what is in them when the route starts is the baseline, and anything that comes into them after that is what the
-- route made. Each item counts at what it sells for (the Auction House after its cut, or the vendor price when that is more).
local function BagCounts()
    local out = {}
    local bags = (NUM_BAG_SLOTS or 4) + 1
    for bag = 0, bags do
        local slots = (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag))
            or (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
        for slot = 1, slots do
            local id, count
            if C_Container and C_Container.GetContainerItemInfo then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info then id, count = info.itemID, info.stackCount end
            elseif GetContainerItemInfo then
                local _, c, _, _, _, _, _, _, _, i = GetContainerItemInfo(bag, slot)
                id, count = i, c
            end
            if id then out[id] = (out[id] or 0) + (count or 1) end
        end
    end
    return out
end

local function UnitValue(id)
    local ah = FG.Farm.SellValue(id)
    local vendor = FG:VendorSellPrice(id, nil) or 0
    if vendor == 0 and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return math.max(ah, vendor)
end

local function StartClock()
    if state and not state.clock then state.clock = true end
end

local ShowGain                         -- (defined with the window)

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
    local total = state.coin
    for _, it in ipairs(state.itemList) do total = total + it.gold end
    state.gold = total
    StartClock()
    if ShowGain then ShowGain(e, isNew) end
end

local function OnBags()
    if not state or not state.bag then return end
    local now = BagCounts()
    if state.phase ~= "loop" or state.paused then state.bag = now return end
    for id, c in pairs(now) do
        local prev = state.bag[id] or 0
        if c > prev then Gain(id, c - prev) end
    end
    state.bag = now
end

local function OnHarvest()
    if not state or state.paused then return end
    state.harvests = state.harvests + 1
    StartClock()
    local st = state.stop
    if st then st.got = (st.got or 0) + 1; st.lastGot = GetTime() end
end

local ev = CreateFrame("Frame")
for _, name in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "BAG_UPDATE_DELAYED", "CHAT_MSG_MONEY", "CHAT_MSG_COMBAT_XP_GAIN" }) do pcall(ev.RegisterEvent, ev, name) end
ev:SetScript("OnEvent", function(_, event, a, b, c)
    if not state then return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a == "player" then
            local name = GetSpellInfo and c and GetSpellInfo(c)
            if name then
                -- the spells you cast during a run are kept (db.farmDebug) so a gathering spell this list does not know can be added
                local dbg = FG.db.farmDebug or {}
                FG.db.farmDebug = dbg
                if not dbg[name] then dbg[name] = c end
                if HarvestNames()[name] or name == "Skinning" or name == "Mining" or name == "Herb Gathering" or name:find("Herb", 1, true)
                    or name:find("Mining", 1, true) or name:find("Skinning", 1, true) then
                    OnHarvest()
                end
            end
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        OnBags()
    elseif event == "CHAT_MSG_MONEY" then
        if not state.paused then
            local coin = CoinFromMessage(a)
            state.coin = state.coin + coin
            state.gold = state.gold + coin
            if coin > 0 then StartClock() end
        end
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        -- "X dies, you gain N experience": a kill of yours (the combat log events are closed to add-ons in this client)
        if not state.paused then state.kills = state.kills + 1 end
    end
end)

---------------------------------------------------------------------------
-- The stops
---------------------------------------------------------------------------
local function StopDest(route, stop)
    local zy = FG.Farm.ZoneYards(route.zone)
    return { map = zy.map, x = stop.px, y = stop.py, name = route.zoneName .. ", stop", zone = route.zoneName }
end

local function Relative(route, stop)
    local dest = stop.dest
    if not dest then dest = StopDest(route, stop); stop.dest = dest end
    return FG:NavRelative(dest)
end

-- the order the stops are walked in, starting at the one nearest to the player when they are in the zone
-- Where a loop starts and which way it goes depends on how you get there. You arrive at one place (where a flight lets you off, where you
-- stand, the edge of the zone you walk in from); the first stop should be one you reach without walking through the others (a stop you pass
-- is a node cleared before the loop begins, and the loop then comes back to it empty), and the loop should lead away from the entry and
-- come back to it at the end.
local PASS_YARDS, PASS_SECONDS = 30, 20

local function SegmentDistance(p, a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and math.max(0, math.min(1, ((p.cx - a.x) * dx + (p.cy - a.y) * dy) / len2)) or 0
    local qx, qy = a.x + t * dx, a.y + t * dy
    return math.sqrt((p.cx - qx) ^ 2 + (p.cy - qy) ^ 2)
end

local function Rotate(route)
    local order = route.order
    local n = #order
    if route.sweep then                                -- a sweep starts at its first flight master and ends at the last: no turning it round
        local out = {}
        for i, s in ipairs(order) do
            s.got, s.lastGot, s.arrived = nil, nil, nil
            out[i] = s
        end
        local east, south = Relative(route, out[1])
        return out, east and math.sqrt(east * east + south * south) or nil
    end
    local zy = FG.Farm.ZoneYards(route.zone)
    if zy then
        for _, s in ipairs(order) do
            if not s.cx then
                local c, ex, sy = FG:NavPoint(zy.map, s.px / 100, s.py / 100)
                s.cont, s.cx, s.cy = c, ex, sy
            end
        end
    end
    -- the arrival point: from the travel plan to the middle of the loop
    local anchor
    if zy and order[1].cx then
        local mx, my = 0, 0
        for _, s in ipairs(order) do mx, my = mx + s.cx, my + s.cy end
        mx, my = mx / n, my / n
        local mid, md = order[1], nil
        for _, s in ipairs(order) do
            local d = (s.cx - mx) ^ 2 + (s.cy - my) ^ 2
            if not md or d < md then mid, md = s, d end
        end
        local ok, _, _, from = pcall(FG.PlanTravel, FG, { map = zy.map, x = mid.px, y = mid.py, name = "route" })
        if ok and from and from.cont == mid.cont and from.ex then anchor = { x = from.ex, y = from.sy } end
        -- Someone who is somewhere else gets there by flying, and starts at a flight master. If the plan does not end at one (the flight
        -- point is not known yet, or it is a walk), the flight master of the zone nearest to the middle of the loop is where they start.
        local east, south = Relative(route, mid)
        local far = not east or (east * east + south * south) > 1500 * 1500
        if far and not (from and from.kind == "flight") then
            local fac = UnitFactionGroup and UnitFactionGroup("player")
            local bestF, bd
            for _, f in ipairs(FG.Data.flights or {}) do
                local who = f[6]
                if who == "B" or fac == nil or (who == "A" and fac == "Alliance") or (who == "H" and fac == "Horde") then
                    local map = FG:MapIDForName(f[3])
                    if map then
                        local c, ex, sy = FG:NavPoint(map, f[4] / 100, f[5] / 100)
                        if c == mid.cont then
                            local d = (ex - mx) ^ 2 + (sy - my) ^ 2
                            if d < 4000 ^ 2 and (not bd or d < bd) then bestF, bd = { x = ex, y = sy }, d end      -- one in or next to the zone
                        end
                    end
                end
            end
            if bestF then anchor = bestF end
        end
    end
    local best, forward = 1, true
    if anchor then
        local bc
        for i, s in ipairs(order) do
            local passed = 0
            for j, o in ipairs(order) do
                if j ~= i and SegmentDistance(o, anchor, s) <= PASS_YARDS then passed = passed + 1 end
            end
            local cost = math.sqrt((s.cx - anchor.x) ^ 2 + (s.cy - anchor.y) ^ 2) / 7 + passed * PASS_SECONDS
            if not bc or cost < bc then best, bc = i, cost end
        end
        local nxt, prv = order[best % n + 1], order[(best - 2) % n + 1]
        local dn = (nxt.cx - anchor.x) ^ 2 + (nxt.cy - anchor.y) ^ 2
        local dp = (prv.cx - anchor.x) ^ 2 + (prv.cy - anchor.y) ^ 2
        forward = dn >= dp                       -- lead away from the entry; the loop closes back towards it
    else
        local bd
        for i, s in ipairs(order) do
            local east, south = Relative(route, s)
            if east then
                local d = east * east + south * south
                if not bd or d < bd then best, bd = i, d end
            end
        end
    end
    local out = {}
    for i = 0, n - 1 do
        local s = order[((forward and (best - 1 + i) or (best - 1 - i)) % n) + 1]
        s.got, s.lastGot, s.arrived = nil, nil, nil
        out[#out + 1] = s
    end
    local east, south = Relative(route, out[1])
    return out, east and math.sqrt(east * east + south * south) or nil
end

-- The way to the stop you are heading for: the cheapest way over the ground (Terrain.lua) from where you stand, as waypoints. The arrow points
-- at the next waypoint, not straight at the stop, so it leads round mountains and along roads. Made again every few seconds.
local function PlanPath()
    local s = state
    s.path, s.pathI, s.pathAt = nil, 1, GetTime()
    local zy = FG.Farm.ZoneYards(s.route.zone)
    if not (zy and FG.Terrain and C_Map and C_Map.GetPlayerMapPosition) then return end
    local pos = C_Map.GetPlayerMapPosition(zy.map, "player")
    if not pos then return end
    local px, py = pos:GetXY()
    if not px or (px == 0 and py == 0) then return end
    local ok, pts = pcall(FG.Terrain.FindPath, FG.Terrain.Field(s.route.zone), px, py, s.stop.px / 100, s.stop.py / 100)
    if ok and pts and #pts > 1 then s.path = pts end
end

local function Advance()
    local s = state
    s.idx = s.idx + 1
    if Run.MapRefresh then C_Timer.After(0, Run.MapRefresh) end
    if s.idx > #s.stops then
        s.idx = 1
        s.laps = s.laps + 1
        s.lapTimes[#s.lapTimes + 1] = s.active - s.lapStart
        s.lapStart = s.active
    end
    s.stop = s.stops[s.idx]
    PlanPath()
    s.stop.got, s.stop.lastGot, s.stop.arrived = nil, nil, nil
    s.cleared = false
end

---------------------------------------------------------------------------
-- The run window
---------------------------------------------------------------------------
local function BuildHud()
    if hud then return hud end
    local m = M()
    local f = m.Panel(UIParent, "bg", "frame")
    f:SetSize(264, 250)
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
        FG.db.farmPos = { p, rp, x, y }
    end)
    local pos = FG.db.farmPos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 60) end

    f.icon = m.IconBox(f, 32, nil, "gold")
    f.icon:SetPoint("TOPLEFT", 10, -10)
    f.title = m.Text(f, 13, "text")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, -1)
    f.title:SetWidth(180)
    f.sub = m.Text(f, 10, "mute")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.sub:SetWidth(180)
    f.close = m.Button(f, "x", 20, 20)
    f.close:SetPoint("TOPRIGHT", -6, -6)
    f.close.tip = "Stop the route"
    f.close:SetScript("OnClick", function() Run.Stop() end)

    -- the arrow and the distance
    local nav = CreateFrame("Frame", nil, f)
    nav:SetPoint("TOPLEFT", 10, -52)
    nav:SetSize(244, 50)
    local bg = nav:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(m.RGB("panel"))
    f.arrow = nav:CreateTexture(nil, "ARTWORK")
    f.arrow:SetSize(36, 36)
    f.arrow:SetPoint("LEFT", 9, 0)
    f.arrow:SetVertexColor(FG.ARROW_COLOR[1], FG.ARROW_COLOR[2], FG.ARROW_COLOR[3])
    f.arrow:SetTexture("Interface\\AddOns\\Capitalism\\Modern\\arrow_v4.tga")
    f.next = m.Text(nav, 12, "text")
    f.next:SetPoint("TOPLEFT", nav, "TOPLEFT", 54, -12)       -- the two text lines sit centred on the same line as the arrow
    f.next:SetWidth(190)
    f.dist = m.Text(nav, 10, "mute")
    f.dist:SetPoint("TOPLEFT", f.next, "BOTTOMLEFT", 0, -3)
    f.dist:SetWidth(190)

    -- the numbers
    f.stats = {}
    local labels = { "TIME", "GOLD MADE", "GOLD / HOUR", "ESTIMATE" }
    for i, l in ipairs(labels) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local t = m.Panel(f, "panel", "border")
        t:SetSize(120, 38)
        t:SetPoint("TOPLEFT", 10 + col * 124, -106 - row * 42)
        t.label = m.Text(t, 9, "mute"); t.label:SetPoint("TOPLEFT", 7, -5); t.label:SetText(l)
        t.value = m.Text(t, 13, "text"); t.value:SetPoint("BOTTOMLEFT", 7, 5)
        f.stats[i] = t
    end
    f.counts = m.Text(f, 11, "mute")
    f.counts:SetPoint("TOPLEFT", 12, -194)
    f.counts:SetWidth(240)

    f.pause = m.Button(f, "Pause", 74, 22)
    f.pause:SetPoint("BOTTOMLEFT", 10, 10)
    f.pause:SetScript("OnClick", function() Run.Pause() end)
    f.skip = m.Button(f, "Skip stop", 74, 22)
    f.skip:SetPoint("LEFT", f.pause, "RIGHT", 6, 0)
    f.skip.tip = "Go on to the next stop"
    f.skip:SetScript("OnClick", function() if state and state.phase == "loop" then Advance() end end)
    f.stopBtn = m.Button(f, "Stop", 74, 22, true)
    f.stopBtn:SetPoint("LEFT", f.skip, "RIGHT", 6, 0)
    f.stopBtn:SetScript("OnClick", function() Run.Stop() end)

    -- the materials gained, attached under the window: a row per item, new ones fade in, the quantity of one already there just goes up
    local lp = m.Panel(f, "bg", "frame")
    lp:SetWidth(264)
    lp:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -3)
    lp.title = m.Text(lp, 9, "mute")
    lp.title:SetPoint("TOPLEFT", 10, -8)
    lp.title:SetText("MATERIALS GAINED")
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
        lp.more:SetText(("+ %d more items  -  %s"):format(rest, Money(restGold)))
        lp.more:Show()
    else
        lp.more:Hide()
    end
    lp:SetHeight(30 + shown * LOOT_ROW + (rest > 0 and 14 or 0))
    lp:Show()
    if state then lp.sum:SetText(Money(state.gold)) end
end

local function Draw()
    local s = state
    if not (s and hud and hud:IsShown()) then return end
    local f = hud
    local route = s.route
    local first = route.types[1]
    f.title:SetText(first and first.name or "Route")
    f.sub:SetText(route.zoneName .. (s.paused and "   |cffffd100paused|r" or ""))
    if first and first.icon then f.icon:SetIcon(FG:ItemIcon(first.icon)) end
    f.stats[1].value:SetText(s.clock and Clock(s.active) or "starts at 1st gather")
    f.stats[1].value:SetFont(FG.M.FONT, s.clock and 13 or 10, "")
    f.stats[2].value:SetText(Money(s.gold))
    local rate = s.active > 60 and s.gold * 3600 / s.active or nil
    f.stats[3].value:SetText(rate and Money(rate) or "...")
    if rate then f.stats[3].value:SetTextColor(FG.M.RGB(rate >= route.gph and "green" or "text")) else f.stats[3].value:SetTextColor(FG.M.RGB("mute")) end
    f.stats[4].value:SetText(Money(route.gph))
    local noun = route.kind == "skinning" and "skinned" or "harvested"
    local line = ("%d %s"):format(s.harvests, noun)
    if route.kind == "skinning" then line = line .. ("   %d kills"):format(s.kills) end
    line = line .. ("   lap %d"):format(s.laps + 1)
    if #s.lapTimes > 0 then
        local sum = 0
        for _, t in ipairs(s.lapTimes) do sum = sum + t end
        line = line .. ("  (avg %s)"):format(Clock(sum / #s.lapTimes))
    end
    f.counts:SetText(line)
    f.pause:SetLabel(s.paused and "Resume" or "Pause")
    if s.phase == "travel" then
        f.next:SetText("Heading to the route")
        f.dist:SetText("Follow the arrow panel at the top")
        f.ae = nil
        f.arrow:SetVertexColor(0.6, 0.6, 0.6)
    end
end

---------------------------------------------------------------------------
-- The loop
---------------------------------------------------------------------------
local acc = 0
local function Update(_, dt)
    local s = state
    if not s then return end
    if hud and hud.ae then FG.ArrowStep(hud.arrow, hud.ae, hud.as, dt) end        -- every frame, so the arrow turns smoothly
    acc = acc + dt
    if acc < 0.1 then return end
    local step = acc
    acc = 0
    if s.paused then Draw() return end
    if s.clock then s.active = s.active + step end          -- the clock starts with the first thing you gather
    if s.phase == "loop" then
        local stop = s.stop
        local east, south = Relative(s.route, stop)
        local yards = east and math.sqrt(east * east + south * south)
        local f = hud
        -- the arrow: at the next waypoint of the way, when there is one
        local ae, as = east, south
        if yards and yards > 40 then
            if not s.path or GetTime() - (s.pathAt or 0) > 6 then PlanPath() end
            local zy = FG.Farm.ZoneYards(s.route.zone)
            while s.path and zy do
                local wp = s.path[s.pathI]
                if not wp then break end
                local we, ws = FG:NavRelative({ map = zy.map, x = wp[1] * 100, y = wp[2] * 100 })
                if not we then break end
                if math.sqrt(we * we + ws * ws) < 16 and s.pathI < #s.path then s.pathI = s.pathI + 1
                else ae, as = we, ws break end
            end
        end
        if yards then
            f.ae, f.as = ae, as
            f.arrow:SetVertexColor(FG.ARROW_COLOR[1], FG.ARROW_COLOR[2], FG.ARROW_COLOR[3])
            f.next:SetText(("Stop %d of %d"):format(s.idx, #s.stops))
            local what = ""
            if stop.flight then
                f.next:SetText(stop.role == "start" and (s.laps > 0 and ("Fly back to " .. stop.label) or ("Start at " .. stop.label)) or ("Finish at " .. stop.label))
                what = stop.role == "start" and "flight master" or "flight master: take the flight back"
            end
            for name, c in pairs(stop.types) do what = what .. (what ~= "" and ", " or "") .. name .. (c > 1 and (" x" .. c) or "") end
            f.dist:SetText(("%d yards  -  %s"):format(math.floor(yards + 0.5), what))
            local now = GetTime()
            if yards <= RADIUS and not stop.arrived then stop.arrived = now end
            if stop.arrived then
                -- On to the next step as soon as you are at this one: the node (herb, ore, beast) is not always there, and one that is can be
                -- gathered while the arrow already points on. A flight master waits a moment (you board it, or land from it).
                if stop.flight then
                    if now - stop.arrived > 1.5 then Advance() end
                else
                    Advance()
                end
            end
        else
            f.next:SetText("Stop " .. s.idx .. " of " .. #s.stops)
            f.dist:SetText("No position (are you in the zone of the route?)")
            f.ae = nil
        f.arrow:SetVertexColor(0.6, 0.6, 0.6)
        end
    end
    Draw()
end

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", Update)

---------------------------------------------------------------------------
-- Start, pause, stop
---------------------------------------------------------------------------
local function BeginLoop()
    if not state then return end
    state.phase = "loop"
    state.bag = BagCounts()
    FG:NavClear()
    state.stop = state.stops[state.idx]
    PlanPath()
    state.stop.got, state.stop.lastGot, state.stop.arrived = nil, nil, nil
    FG:Print("Route started: " .. state.route.zoneName .. ". Follow the arrow.")
end

function Run.Active() return state ~= nil end

function Run.Start(route)
    route = route and FG.Farm.Materialize(route)           -- a route kept between sessions has no stops yet
    if not (route and route.order and #route.order > 0) then FG:Print("This route could not be made again: use Recalculate on the Gather page.") return end
    if state then Run.Stop(true) end
    local m = M()
    if m and m.frame then m.frame:Hide() end
    local stops, near = Rotate(route)
    state = { route = route, stops = stops, idx = 1, phase = "travel", active = 0, lapStart = 0, laps = 0, lapTimes = {},
              items = {}, itemList = {}, gold = 0, coin = 0, harvests = 0, kills = 0, startedAt = time(), paused = false }
    state.stop = stops[1]
    state.clock = false
    local h = BuildHud()
    for _, r in ipairs(h.loot.rows) do r:Hide() end
    wipe(h.loot.rows)
    h.loot:Hide()
    h:Show()
    Run.ShowOnMap(route, false)                      -- the loop is on the world map as soon as it is opened on this zone
    -- already there: start at once; otherwise the route assistant's navigation takes the player to the first stop
    local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local zy = FG.Farm.ZoneYards(route.zone)
    if zy and here == zy.map and near and near < 600 then
        BeginLoop()
    else
        local dest = StopDest(route, stops[1])
        dest.name = "Start of the route: " .. route.zoneName
        dest.loopNext = BeginLoop
        FG:SetWaypoint(dest.map, dest.x, dest.y, dest.name)
        FG:NavSet(dest)
        FG:Print("Heading to the start of the route in " .. route.zoneName .. ".")
    end
    Draw()
end

function Run.Pause()
    if not state then return end
    state.paused = not state.paused
    Draw()
end

function Run.Stop(silent)
    local s = state
    if not s then return end
    state = nil
    if hud then hud:Hide(); if hud.loot then hud.loot:Hide() end end
    if Run.ClearMap then Run.ClearMap() end
    FG:NavClear()
    if s.active >= 60 then
        FG.db.farmRuns = FG.db.farmRuns or {}
        table.insert(FG.db.farmRuns, { kind = s.route.kind, zone = s.route.zone, seconds = math.floor(s.active), gold = s.gold, harvests = s.harvests,
                                       kills = s.kills, laps = s.laps, estimate = s.route.rawGph or s.route.gph, at = s.startedAt })
        while #FG.db.farmRuns > 60 do table.remove(FG.db.farmRuns, 1) end
    end
    if FG.LedgerRoute and s.gold > 0 then
        local kindName = (s.route.kind or "route"):gsub("^%l", string.upper)
        pcall(FG.LedgerRoute, FG, kindName .. ": " .. (s.route.zoneName or "?"), s.route.kind, s.gold, math.floor(s.active), s.itemList)
    end
    if not silent then
        local rate = s.active > 0 and s.gold * 3600 / s.active or 0
        FG:Print(("Route finished: %s in %s, %s made (%s an hour), %d %s."):format(s.route.zoneName, Clock(s.active), Money(s.gold), Money(rate),
            s.harvests, s.route.kind == "skinning" and "skinned" or "harvested"))
    end
end

---------------------------------------------------------------------------
-- The route on the world map: the loop as a line, an icon on every spawn (the item the spot gives), the stop you are heading for ringed
-- in gold. It shows while the world map is on the zone of the route, for a running route and for the preview of the Gather page.
---------------------------------------------------------------------------
local MAP = { lines = {}, under = {}, pins = {}, dots = {}, legs = {} }
local LINE_TEX = "Interface\\AddOns\\Capitalism\\Modern\\line.tga"
local RING_TEX = "Interface\\AddOns\\Capitalism\\Modern\\ring.tga"
local PALETTE = { { 1, 0.82, 0.25 }, { 0.35, 0.9, 0.5 }, { 0.4, 0.7, 1 }, { 0.95, 0.5, 0.35 }, { 0.8, 0.5, 1 }, { 0.9, 0.9, 0.9 } }

local function MapCanvas()
    if not WorldMapFrame then return nil end
    if WorldMapFrame.GetCanvas then return WorldMapFrame:GetCanvas() end
    return WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
end

local function Overlay()
    if MAP.frame then return MAP.frame end
    local canvas = MapCanvas()
    if not canvas then return nil end
    local f = CreateFrame("Frame", nil, canvas)
    f:SetAllPoints(canvas)
    f:SetFrameLevel(FG:MapOverlayLevel(canvas, 40))
    MAP.frame = f
    return f
end

-- The way between two stops as map fractions (0-1): the cheapest way over the ground when the add-on knows it, else straight. Worked out a few
-- legs at a time (a small time budget per refresh) and kept, so opening the map never stalls.
local function LegPath(route, i, a, b)
    local key = route.zone .. ":" .. i
    local leg = MAP.legs[key]
    if leg and leg.ax == a.px and leg.ay == a.py and leg.bx == b.px and leg.by == b.py then return leg.pts end
    if MAP.budget and debugprofilestop() > MAP.budget then return nil end
    local pts
    if FG.Terrain and FG.Terrain.FindPath and FG.Terrain.Field then
        local search = (route.sweep and FG.Terrain.CoarsePath) or FG.Terrain.FindPath      -- a zone with true distances: the same coarse ground they came from
        local ok, p = pcall(search, FG.Terrain.Field(route.zone), a.px / 100, a.py / 100, b.px / 100, b.py / 100)
        if ok and p and #p >= 1 then
            pts = { { a.px / 100, a.py / 100 } }                  -- the waypoints start after the first cell
            for _, q in ipairs(p) do pts[#pts + 1] = q end
        end
    end
    pts = pts or { { a.px / 100, a.py / 100 }, { b.px / 100, b.py / 100 } }
    MAP.legs[key] = { ax = a.px, ay = a.py, bx = b.px, by = b.py, pts = pts }
    return pts
end

local function HideMap()
    for _, d in ipairs(MAP.dots) do d:Hide() end
    for _, l in ipairs(MAP.lines) do l:Hide() end
    for _, l in ipairs(MAP.under) do l:Hide() end
    for _, p in ipairs(MAP.pins) do p.icon:Hide(); p.ring:Hide(); if p.text then p.text:Hide() end end
end

-- A smooth curve through the points of a way (canvas pixels): Catmull-Rom between the points, then a point every few pixels. The ends stay where they are.
local function Smooth(pts, step)
    -- drop points that sit on top of each other
    local p = { pts[1] }
    for k = 2, #pts do
        local a = p[#p]
        if (pts[k][1] - a[1]) ^ 2 + (pts[k][2] - a[2]) ^ 2 >= (step * 0.6) ^ 2 or k == #pts then p[#p + 1] = pts[k] end
    end
    if #p < 3 then return p end
    local out = { p[1] }
    for k = 1, #p - 1 do
        local p0, p1, p2, p3 = p[math.max(k - 1, 1)], p[k], p[k + 1], p[math.min(k + 2, #p)]
        local len = math.sqrt((p2[1] - p1[1]) ^ 2 + (p2[2] - p1[2]) ^ 2)
        local n = math.max(1, math.floor(len / step + 0.5))
        for q = 1, n do
            local t = q / n
            local t2, t3 = t * t, t * t * t
            out[#out + 1] = {
                0.5 * (2 * p1[1] + (-p0[1] + p2[1]) * t + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2 + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3),
                0.5 * (2 * p1[2] + (-p0[2] + p2[2]) * t + (2 * p0[2] - 5 * p1[2] + 4 * p2[2] - p3[2]) * t2 + (-p0[2] + 3 * p1[2] - 3 * p2[2] + p3[2]) * t3),
            }
        end
    end
    return out
end

local function Segment(list, n, f, layer)
    local l = list[n]
    if not l then
        l = f:CreateLine(nil, "OVERLAY", nil, layer)
        list[n] = l
    end
    return l
end

function Run.MapRefresh()
    local route = MAP.route
    if not (route and route.order and WorldMapFrame and WorldMapFrame:IsShown()) then HideMap() return end
    local zy = FG.Farm.ZoneYards(route.zone)
    local ox, oy, sx, sy = FG:MapFrame(zy and zy.map)           -- where the zone sits on the canvas (OpenMap's stitched map: anywhere)
    if not ox then HideMap() return end
    local f = Overlay()
    if not f then return end
    f:SetFrameLevel(FG:MapOverlayLevel(f:GetParent(), 40))       -- (OpenMap raises its art when the view changes)
    local w, h = f:GetWidth(), f:GetHeight()
    if not w or w <= 0 then return end
    -- the stops in the order they are walked: the running route's (it may start elsewhere), else the route's own
    local order = (state and state.route == route and state.stops) or route.order
    local n = #order
    -- the colour and the icon of a spot: the kind of node that is worth the most there
    local color, iconOf = {}, {}
    for i, t in ipairs(route.types) do
        color[t.name] = PALETTE[(i - 1) % #PALETTE + 1]
        iconOf[t.name] = t.icon
    end
    local current = state and state.route == route and state.idx or 0
    local ratio = UIParent:GetEffectiveScale() / math.max(f:GetEffectiveScale(), 0.01)
    local pending = false
    MAP.budget = debugprofilestop() + 12                       -- ms of path finding this pass; the rest follows in the next one
    -- the line: every leg's way, joined, smoothed, drawn as short line pieces (a dark one under a light one)
    local segN = 0
    local function Draw(pts)
        if #pts < 2 then return end
        local sm = Smooth(pts, 5 * ratio)
        for k = 1, #sm - 1 do
            if segN >= 2500 then return end
            segN = segN + 1
            local a, b = sm[k], sm[k + 1]
            local u = Segment(MAP.under, segN, f, 0)
            u:SetThickness(5.5 * ratio)
            u:SetColorTexture(0.05, 0.04, 0.02, 0.75)
            u:SetStartPoint("TOPLEFT", f, a[1], -a[2])
            u:SetEndPoint("TOPLEFT", f, b[1], -b[2])
            u:Show()
            local l = Segment(MAP.lines, segN, f, 1)
            l:SetThickness(3 * ratio)
            l:SetColorTexture(1, 0.82, 0.25, 0.97)
            l:SetStartPoint("TOPLEFT", f, a[1], -a[2])
            l:SetEndPoint("TOPLEFT", f, b[1], -b[2])
            l:Show()
        end
    end
    local strand = {}
    local function Flush()
        if #strand > 1 then Draw(strand) end
        strand = {}
    end
    for i, s in ipairs(order) do
        local nxt = order[i % n + 1]
        if s.flight and nxt.flight then
            Flush()                                              -- the way back of a sweep is a flight: no line
        else
            local pts = LegPath(route, i, s, nxt)
            if not pts then
                pending = true
                pts = { { s.px / 100, s.py / 100 }, { nxt.px / 100, nxt.py / 100 } }
            end
            if #strand == 0 then strand[1] = { (ox + s.px / 100 * sx) * w, (oy + s.py / 100 * sy) * h } end
            for k = 1, #pts do
                strand[#strand + 1] = { (ox + pts[k][1] * sx) * w, (oy + pts[k][2] * sy) * h }
            end
        end
    end
    Flush()
    for k = segN + 1, math.max(#MAP.lines, #MAP.under) do
        if MAP.lines[k] then MAP.lines[k]:Hide() end
        if MAP.under[k] then MAP.under[k]:Hide() end
    end
    -- the stops: an icon with a ring, and the step number above it ("Start Here" over the first step)
    local num = 0
    for i, s in ipairs(order) do
        local pin = MAP.pins[i]
        if not pin then
            pin = { icon = f:CreateTexture(nil, "OVERLAY", nil, 2), ring = f:CreateTexture(nil, "OVERLAY", nil, 3), text = f:CreateFontString(nil, "OVERLAY") }
            pin.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
            pin.ring:SetTexture(RING_TEX)
            pin.text:SetJustifyH("CENTER")
            MAP.pins[i] = pin
        end
        local best, bv
        for name, c in pairs(s.types) do
            if not bv or c > bv then best, bv = name, c end
        end
        local size = (i == current) and 20 or 13
        local col = (best and color[best]) or PALETTE[1]
        pin.icon:SetSize((size - 3) * ratio, (size - 3) * ratio)
        pin.ring:SetSize(size * ratio, size * ratio)
        pin.icon:ClearAllPoints(); pin.ring:ClearAllPoints()
        pin.icon:SetPoint("CENTER", f, "TOPLEFT", (ox + s.px / 100 * sx) * w, -(oy + s.py / 100 * sy) * h)
        pin.ring:SetPoint("CENTER", pin.icon, "CENTER", 0, 0)
        local ic = best and iconOf[best]
        pin.icon:SetTexture(s.flight and "Interface\\Icons\\Ability_Druid_FlightForm" or (ic and FG:ItemIcon(ic)) or "Interface\\Icons\\INV_Misc_QuestionMark")
        if i == current then pin.ring:SetVertexColor(1, 0.9, 0.3) else pin.ring:SetVertexColor(col[1], col[2], col[3]) end
        pin.icon:Show(); pin.ring:Show()
        -- the label: a flight master starts or ends a sweep; every other stop is a numbered step
        local label
        if s.flight then
            label = (s.role == "start") and "|cffffd24dStart Here|r" or "|cffffd24dFinish|r"
        else
            num = num + 1
            label = (i == 1) and ("|cffffd24dStart Here|r\n" .. num) or tostring(num)
        end
        pin.text:SetFont(FG.M and FG.M.FONT or "Fonts\\FRIZQT__.TTF", (i == 1 or s.flight) and 12 * ratio or 11 * ratio, "OUTLINE")
        pin.text:SetText(label)
        pin.text:ClearAllPoints()
        pin.text:SetPoint("BOTTOM", pin.icon, "TOP", 0, (size * 0.5 + 1) * ratio)
        pin.text:SetTextColor(1, 1, 1)
        pin.text:Show()
    end
    if pending then C_Timer.After(0.05, Run.MapRefresh) end
    for i = n + 1, #MAP.pins do MAP.pins[i].icon:Hide(); MAP.pins[i].ring:Hide(); MAP.pins[i].text:Hide() end
end

local function HookMap()
    if MAP.hooked or not WorldMapFrame then return end
    MAP.hooked = true
    FG:WatchMapView(Run.MapRefresh)                          -- OpenMap: zoom and pan
    if WorldMapFrame.HookScript then pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow", function() C_Timer.After(0.05, Run.MapRefresh) end) end
    if hooksecurefunc and WorldMapFrame.OnMapChanged then
        pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", function() C_Timer.After(0.05, Run.MapRefresh) end)
    end
end

-- put a route on the map (and open the map on its zone when open is true)
function Run.ShowOnMap(route, open, preview)
    route = route and FG.Farm.Materialize(route)
    if not (route and route.order) then return end
    MAP.route = route
    MAP.preview = preview and true or false                 -- a preview from the Gather page (it can be stopped there); a running route is not one
    HookMap()
    if open then
        local zy = FG.Farm.ZoneYards(route.zone)
        if zy and FG.OpenMap then FG:OpenMap(zy.map) end
    end
    C_Timer.After(0.1, Run.MapRefresh)
end

function Run.ClearMap()
    MAP.route = nil
    MAP.preview = false
    HideMap()
end

-- is this route (or any route, when none is given) being previewed on the map; and stop the preview (a running route stays on the map)
function Run.IsPreviewing(route)
    return MAP.preview and MAP.route ~= nil and (route == nil or MAP.route == route) or false
end

function Run.StopPreview()
    if not MAP.preview then return end
    MAP.preview = false
    if not state then Run.ClearMap() end
end

-- the stops of a loop in the order to walk them for someone who arrives from elsewhere (used by the leveling routes too)
function Run.RotateStops(zone, order)
    local ok, out = pcall(Rotate, { zone = zone, zoneName = FG:ZoneName(zone), order = order })
    return (ok and out) or order
end
