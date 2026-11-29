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
local SyncTarget                   -- (the Target Enemy button: defined at the end)

-- a route of mobs (Skinning, Combat): its hotspots are left by kills, not by nodes
local function MobRoute(route) return route and (route.kind == "skinning" or route.kind == "combat") or false end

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
        -- only runs of the current route model: an estimate of an older model is not comparable
        if r.kind == kind and r.seconds >= 600 and (r.estimate or 0) > 0 and r.model == FG.Farm.MODEL then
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
-- the name of a spell: C_Spell on retail-style clients (the global GetSpellInfo can be missing there), the old global otherwise
local function SpellName(id)
    if not id then return nil end
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, id)
        if ok and name then return name end
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(info) == "table" and info.name then return info.name end
    end
    if GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, id)
        if ok and name then return name end
    end
    return nil
end

local HARVEST = {}                 -- spell names that count as a harvest: Mining, Herb Gathering, Skinning
local function HarvestNames()
    if next(HARVEST) then return HARVEST end
    for _, id in ipairs({ 2575, 2576, 3564, 10248, 29354, 2366, 2368, 3570, 11993, 28695, 8613, 8617, 8618, 10768 }) do
        local name = SpellName(id)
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

-- A run books what it makes as it goes (Ledger.lua LedgerRouteSync), so a reload, a logout or a disconnect loses nothing. The few numbers
-- the ledger and the calibration need are kept in db.routeLive (the route itself is too big to keep): a run that a reload ended is
-- closed with them at the next login.
local function Sync(final, s)
    s = s or state
    if not (s and s.live) then return end
    local v = s.live
    v.active, v.gold, v.harvests, v.kills, v.laps, v.itemList = s.active, s.gold, s.harvests, s.kills, s.laps, s.itemList
    pcall(FG.LedgerRouteSync, FG, v, final)
end

-- the run's line in the calibration (db.farmRuns): only runs of a minute or more
local function Finish(v)
    if (v.active or 0) < 60 then return end
    FG.db.farmRuns = FG.db.farmRuns or {}
    table.insert(FG.db.farmRuns, { kind = v.kind, zone = v.zone, seconds = math.floor(v.active), gold = v.gold or 0, harvests = v.harvests or 0,
                                   kills = v.kills or 0, laps = v.laps or 0, estimate = v.estimate, at = v.startedAt, model = v.model })
    while #FG.db.farmRuns > 60 do table.remove(FG.db.farmRuns, 1) end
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
    local any = false
    for id, c in pairs(now) do
        local prev = state.bag[id] or 0
        if c > prev then Gain(id, c - prev); any = true end
    end
    state.bag = now
    if any then Sync() end
end

---------------------------------------------------------------------------
-- Messages in the middle of the screen: big, short, fading ("Hotspot 3: 5 spawn points", "Node detected: Mithril Deposit")
---------------------------------------------------------------------------
local popup
function Run.Popup(text, r, g, b)
    if not popup then
        popup = CreateFrame("Frame", nil, UIParent)
        popup:SetSize(900, 60)
        popup:SetPoint("CENTER", UIParent, "CENTER", 0, 170)
        popup:SetFrameStrata("HIGH")
        popup.text = popup:CreateFontString(nil, "OVERLAY")
        popup.text:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 22, "OUTLINE")
        popup.text:SetPoint("CENTER")
        popup:SetScript("OnUpdate", function(f, dt)
            f.t = (f.t or 0) + dt
            if f.t > 3.5 then f:Hide() return end
            f:SetAlpha(f.t < 2.5 and 1 or (3.5 - f.t))
        end)
    end
    popup.text:SetText(text)
    popup.text:SetTextColor(r or 1, g or 0.82, b or 0.25)
    popup.t = 0
    popup:SetAlpha(1)
    popup:Show()
end

-- Find Minerals / Find Herbs: is the tracking of the route's profession on? true, false, or nil when the character does not have it
local TRACK = { mining = { 2580, "Find Minerals" }, herbalism = { 2383, "Find Herbs" } }
function Run.TrackingOn(kind)
    local t = TRACK[kind]
    if not (t and C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo) then return nil end
    local ok, n = pcall(C_Minimap.GetNumTrackingTypes)
    if not ok or type(n) ~= "number" then return nil end
    for i = 1, n do
        local ok2, info = pcall(C_Minimap.GetTrackingInfo, i)
        if ok2 and type(info) == "table" and (info.spellID == t[1] or info.name == t[2]) then return info.active and true or false end
    end
    return nil
end

local function OnHarvest()
    if not state or state.paused then return end
    state.harvests = state.harvests + 1
    StartClock()
    state.lastHarvest = GetTime()
    if MobRoute(state.route) then return end
    local st = state.stop
    if st then st.got = (st.got or 0) + 1; st.lastGot = GetTime() end
    if st and st.hot and st.arrived then
        Run.Popup(("Gathered %d  (%d spawn points here)"):format(st.got, st.hot.count or 0), 0.35, 0.9, 0.5)
    end
end

-- Node detection: the game does not let an add-on read the minimap's Find Minerals / Find Herbs dots, but it names the object the soft
-- target (interact) is on - a vein or a herb within about 10 yards, when soft targeting for interaction is on (/cap detect on).
local detected = {}
local function OnSoftInteract()
    if not (state and state.phase == "loop" and not state.paused) then return end
    local kind = state.route.kind
    if kind ~= "mining" and kind ~= "herbalism" and not FG.Farm.HYBRID[kind] then return end
    local name = UnitName and FG.Plain(UnitName("softinteract"))
    if type(name) ~= "string" or name == "" then return end
    local known = false
    for _, t in ipairs(state.route.types or {}) do
        if t.name == name then known = true; kind = t.kind or kind break end          -- (a hybrid: the profession of that node)
    end
    if not known then return end
    local now = GetTime()
    if detected[name] and now - detected[name] < 6 then return end
    detected[name] = now
    Run.Popup(((kind == "mining") and "Node detected: " or "Herb detected: ") .. name, 0.4, 0.85, 1)
end

local function OnLoot()
    local s = state
    if not s or s.paused or not MobRoute(s.route) then return end
    local guid
    if GetLootSourceInfo and GetNumLootItems then
        local okN, n = pcall(GetNumLootItems)
        if okN and (FG.Plain(n) or 0) > 0 then
            local ok, g = pcall(GetLootSourceInfo, 1)
            if ok then guid = FG.Plain(g) end
        end
    end
    if type(guid) == "string" then
        if not (guid:find("^Creature") or guid:find("^Vehicle")) then return end        -- (a chest, a node, an item)
        s.looted = s.looted or {}
        if s.looted[guid] then return end
        s.looted[guid] = true
    elseif GetTime() - (s.lastHarvest or 0) < 3 then
        return
    end
    StartClock()
    local st = s.stop
    if st and st.hot and st.arrived then
        st.got = (st.got or 0) + 1
        st.lastGot = GetTime()
        Run.Popup(("Looted %d of about %d here"):format(st.got, st.hot.count or 0), 0.35, 0.9, 0.5)
    end
end

local ev = CreateFrame("Frame")
for _, name in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "BAG_UPDATE_DELAYED", "CHAT_MSG_MONEY", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_SOFT_INTERACT_CHANGED",
                        "LOOT_OPENED" }) do pcall(ev.RegisterEvent, ev, name) end
ev:SetScript("OnEvent", function(_, event, a, b, c)
    a, b, c = FG.Plain(a, b, c)                          -- (secret values in combat are skipped)
    if not state then return end
    if event == "PLAYER_SOFT_INTERACT_CHANGED" then OnSoftInteract() return end
    if event == "LOOT_OPENED" then OnLoot() return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a == "player" then
            local name = SpellName(c)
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
            local coin = CoinFromMessage(a or "")
            state.coin = state.coin + coin
            state.gold = state.gold + coin
            if coin > 0 then StartClock(); Sync() end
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
    if route.sweep or route.open then
        -- a sweep starts at its first flight master and ends at the last: no turning it round. A pass through the zone is walked from the end
        -- nearer to you (where you are now, or where the travel plan lets you off)
        local reverse = false
        if route.open and not route.sweep and n > 1 then
            local e1, s1 = Relative(route, order[1])
            local e2, s2 = Relative(route, order[n])
            if e1 and e2 and (e2 * e2 + s2 * s2) < (e1 * e1 + s1 * s1) then reverse = true end
        end
        local out = {}
        for i = 1, n do
            local s = order[reverse and (n - i + 1) or i]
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
-- (the arrow points straight at the stop: no way over the ground is planned for it any more)
local function PlanPath()
    if state then state.path, state.pathI, state.pathAt = nil, 1, GetTime() end
end

local function Advance()
    local s = state
    s.idx = s.idx + 1
    if s.route.open and s.idx > #s.stops then          -- an open route is over at its last stop
        C_Timer.After(0, function() if state == s then Run.Stop() end end)
        s.idx = #s.stops
        return
    end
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

    f.pause = m.Button(f, "Pause", 56, 22)
    f.pause:SetPoint("BOTTOMLEFT", 10, 10)
    f.pause:SetScript("OnClick", function() Run.Pause() end)
    f.skip = m.Button(f, "Skip", 56, 22)
    f.skip:SetPoint("LEFT", f.pause, "RIGHT", 6, 0)
    f.skip.tip = "Go on to the next stop"
    f.skip:SetScript("OnClick", function() if state and state.phase == "loop" then Advance() end end)
    f.reverse = m.Button(f, "Reverse", 56, 22)
    f.reverse:SetPoint("LEFT", f.skip, "RIGHT", 6, 0)
    f.reverse.tip = "Walk the route the other way from here"
    f.reverse:SetScript("OnClick", function() Run.Reverse() end)
    f.stopBtn = m.Button(f, "Stop", 56, 22, true)
    f.stopBtn:SetPoint("LEFT", f.reverse, "RIGHT", 6, 0)
    f.stopBtn:SetScript("OnClick", function() Run.Stop() end)

    -- Hybrid routes (two professions): one click turns on the tracking the next stop needs (Find Herbs / Find Minerals), the way the
    -- minimap's tracking menu does it (C_Minimap.SetTracking).
    local tb = m.Button(f, "", 244, 22)
    tb:SetPoint("BOTTOMLEFT", 10, 38)
    tb.tip = "A route of two professions: click to turn on the tracking the next stop needs (Find Herbs or Find Minerals). The button follows the route: it always offers the one the next stop needs."
    tb:SetScript("OnClick", function(self2) if self2.kind then Run.SetTracking(self2.kind) end end)
    tb:Hide()
    f.track = tb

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

-- names that arrived after a row was drawn (an item new to the game client): drawn again (Core.lua FG:ItemNamesChanged)
function Run.RefreshNames()
    if not (hud and hud.loot) then return end
    for _, row in ipairs(hud.loot.rows) do
        if row.itemId and row:IsShown() then row.name:SetText(FG:ColoredItemName(row.itemId)) end
    end
end

-- the profession a stop is mostly about (a hybrid route): the kind of its most valuable node
local function StopKind(route, stop, tracked)
    if not (route and stop and stop.types) then return nil end
    local best, bv
    for name, share in pairs(stop.types) do
        for _, t in ipairs(route.types or {}) do
            if t.name == name and t.kind and (not tracked or TRACK[t.kind]) then
                local v = (t.value or 0) * share
                if not bv or v > bv then best, bv = t.kind, v end
            end
        end
    end
    return best
end
Run.StopKind = StopKind

-- the tracking spell a hotspot needs: the route's own profession, or (a hybrid) the node kind worth the most there; nil for beasts only
local function TrackSpell(route, stop)
    local kind = FG.Farm.HYBRID[route.kind] and StopKind(route, stop, true) or route.kind
    return TRACK[kind] and TRACK[kind][2] or nil, kind
end

local function HasSkinning(route)
    if route.kind == "skinning" or route.kind == "combat" then return true end
    local parts = FG.Farm.HYBRID[route.kind]
    return parts and (parts[1] == "skinning" or parts[2] == "skinning") or false
end

-- turn on the tracking of a profession (true when it is on afterwards)
function Run.SetTracking(kind)
    local t = TRACK[kind]
    if not (t and C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo and C_Minimap.SetTracking) then
        FG:Print(("Turn on %s from the tracking menu of the minimap."):format(t and t[2] or "the tracking"))
        return false
    end
    local ok, n = pcall(C_Minimap.GetNumTrackingTypes)
    for i = 1, (ok and n) or 0 do
        local ok2, info = pcall(C_Minimap.GetTrackingInfo, i)
        if ok2 and type(info) == "table" and (info.spellID == t[1] or info.name == t[2]) then
            local done = pcall(C_Minimap.SetTracking, i, true)
            if not done then FG:Print(("Turn on %s from the tracking menu of the minimap."):format(t[2])) end
            return done
        end
    end
    FG:Print(("%s is not one of your tracking spells."):format(t[2]))
    return false
end

-- the tracking button of a hybrid route: the tracking the next stop needs, and whether it is on
local function DrawTrack(f, s)
    local tb = f.track
    if not tb then return end
    local hybrid = FG.Farm.HYBRID[s.route.kind] ~= nil
    local targets = MobRoute(s.route) or HasSkinning(s.route)
    tb:SetShown(hybrid)
    f:SetHeight(250 + (hybrid and 28 or 0) + (targets and 28 or 0))
    f.targetY = targets and (38 + (hybrid and 28 or 0)) or nil              -- (Target Enemy sits here: SyncTarget)
    if SyncTarget then SyncTarget() end
    if not hybrid then return end
    local kind = StopKind(s.route, s.stop, true)
    local t = kind and TRACK[kind]
    if not t then
        tb.kind = nil
        tb:SetLabel("|cff8890a0Next stop: beasts only, no tracking needed|r")
        return
    end
    tb.kind = kind
    if Run.TrackingOn(kind) then
        tb:SetLabel("|cff4dd08a" .. t[2] .. " is on|r  |cff8890a0for the next stop|r")
    else
        tb:SetLabel("Turn on " .. t[2] .. "  |cff8890a0for the next stop|r")
    end
end

local function Draw()
    local s = state
    if not (s and hud and hud:IsShown()) then return end
    local f = hud
    local route = s.route
    DrawTrack(f, s)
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
    local noun = (route.kind == "skinning" or route.kind == "combat") and "skinned" or "harvested"
    local line = ("%d %s"):format(s.harvests, noun)
    if HasSkinning(route) then line = line .. ("   %d kills"):format(s.kills) end
    if route.open then
        line = line .. ("   stop %d of %d"):format(s.idx, #s.stops)
    else
        line = line .. ("   lap %d"):format(s.laps + 1)
    end
    if not route.open and #s.lapTimes > 0 then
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
    if not s then
        if SyncTarget then SyncTarget() end                 -- (a Target Enemy button left over from a run that ended in combat)
        return
    end
    if hud and hud.ae then FG.ArrowStep(hud.arrow, hud.ae, hud.as, dt) end        -- every frame, so the arrow turns smoothly
    acc = acc + dt
    if acc < 0.1 then return end
    local step = acc
    acc = 0
    if s.paused then Draw() return end
    if s.clock then s.active = s.active + step end          -- the clock starts with the first thing you gather
    s.syncAcc = (s.syncAcc or 0) + step
    if s.syncAcc >= 5 then s.syncAcc = 0; Sync() end        -- (the run's time on the Profit page and in db.routeLive)
    if s.phase == "loop" then
        local stop = s.stop
        local east, south = Relative(s.route, stop)
        local yards = east and math.sqrt(east * east + south * south)
        local f = hud
        -- a dungeon run: the arrow leads to the entrance; inside there is no map position, the HUD says what to do
        if s.route.dungeon then
            f.next:SetText(("[DUNGEON] %s"):format(s.route.dungeonName or "Dungeon"))
            if yards and yards > 40 then
                f.ae, f.as = east, south
                f.arrow:SetVertexColor(FG.ARROW_COLOR[1], FG.ARROW_COLOR[2], FG.ARROW_COLOR[3])
                f.dist:SetText(("%d yards to the entrance"):format(math.floor(yards + 0.5)))
            else
                f.ae = nil
                f.arrow:SetVertexColor(0.6, 0.6, 0.6)
                f.dist:SetText("Clear and skin the beasts inside, then leave and reset the instance (5 an hour)")
            end
            Draw()
            return
        end
        -- the arrow points straight at the stop: the player finds the way round a hill or a cliff (a way over the ground the add-on works
        -- out can be wrong, the player's eyes are not)
        local ae, as = east, south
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
            if stop.covers then what = what .. ("  |cff8b93a0+%d nearby on the minimap|r"):format(#stop.covers) end
            f.dist:SetText(("%d yards  -  %s"):format(math.floor(yards + 0.5), what))
            local now = GetTime()
            -- A hotspot: lead to its middle; there the minimap (Find Minerals / Find Herbs) shows which of its spawn points have a node. While
            -- you gather, the arrow already points at the next hotspot; the route moves on when you leave this one towards the next (or when
            -- you have gathered as many as it has spawn points).
            if stop.hot then
                local R = stop.hot.radius or 100
                local count = stop.hot.count or 0
                local nextStop = s.stops[s.idx + 1] or ((not s.route.open) and s.stops[1]) or nil
                -- A hotspot of mobs: you are there once you are well inside the circle (the mobs come to you before the middle), and it is
                -- done when you have looted about as many as it has, or when you leave it for the next one (out of the circle, and nearer
                -- to the next). A route of one hotspot is a place to stay: each time it is cleared counts as a lap.
                local mob = MobRoute(s.route)
                if not stop.arrived then
                    f.next:SetText(("Hotspot %d of %d"):format(s.idx, #s.stops))
                    f.dist:SetText(mob and ("%d yards  -  about %d mobs: %s"):format(math.floor(yards + 0.5), count, what)
                        or ("%d yards  -  %d spawn points: %s"):format(math.floor(yards + 0.5), count, what))
                    if yards <= (mob and math.min(R * 0.6, 60) or 30) then
                        stop.arrived = now
                        local spell = TrackSpell(s.route, stop)
                        Run.Popup(mob and ("Hotspot %d: about %d mobs - kill and loot them"):format(s.idx, count)
                            or spell and ("Hotspot %d: %d spawn points - check %s on your minimap"):format(s.idx, count, spell)
                            or ("Hotspot %d: %d spawn points - the beasts round you"):format(s.idx, count))
                    end
                else
                    local ne, ns
                    if nextStop and nextStop ~= stop then ne, ns = Relative(s.route, nextStop) end
                    local nyards = ne and math.sqrt(ne * ne + ns * ns)
                    if mob then
                        f.next:SetText(#s.stops > 1 and ("Farming hotspot %d of %d"):format(s.idx, #s.stops) or "Farming the hotspot")
                        f.dist:SetText(("Kill and loot: %d of about %d"):format(stop.got or 0, count)
                            .. (nyards and ("  -  next hotspot %d yards"):format(math.floor(nyards + 0.5)) or ""))
                        if yards > R * 0.7 then f.ae, f.as = east, south                  -- (strayed: back to the middle)
                        elseif ne then f.ae, f.as = ne, ns else f.ae = nil end
                        if (stop.got or 0) >= count and count > 0 then Advance()
                        elseif nyards and yards > R and nyards < yards then Advance() end
                    else
                        f.next:SetText(("Clearing hotspot %d of %d"):format(s.idx, #s.stops))
                        f.dist:SetText(nyards and ("Gather what the minimap shows  -  next hotspot %d yards"):format(math.floor(nyards + 0.5))
                            or "Gather what the minimap shows  -  the last hotspot")
                        if ne then f.ae, f.as = ne, ns end
                        if (stop.got or 0) >= count and count > 0 then Advance()
                        elseif nyards and yards > R * 0.7 and nyards < yards then Advance() end
                    end
                end
                Draw()
                return
            end
            -- Rejoin further on: off the route (you went for a node, or took another way), a stop a little ahead can be much nearer than the
            -- one the arrow points at. Then the route goes on from there; it never sends you back.
            if yards > 60 and not stop.flight and not s.route.loop and now - (s.rejoinAt or 0) > 2 then
                s.rejoinAt = now
                local bestK, bestY
                for k = 1, 12 do
                    local j = s.idx + k
                    if j > #s.stops then
                        if s.route.open then break end
                        j = (j - 1) % #s.stops + 1
                    end
                    local cand = s.stops[j]
                    if cand.flight then break end
                    local ce, cs = Relative(s.route, cand)
                    if ce then
                        local cy = math.sqrt(ce * ce + cs * cs)
                        if cy < yards * 0.5 and cy < 120 and (not bestY or cy < bestY) then bestK, bestY = k, cy end
                    end
                end
                if bestK then
                    local j = s.idx + bestK - 1
                    if j <= #s.stops then s.idx = j; Advance()                 -- (one jump: one path to plan)
                    else for _ = 1, bestK do Advance() end end                -- (round the end of a loop: the laps are counted)
                    return
                end
            end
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
    if state.route.hotspots then
        local spell, kind = TrackSpell(state.route, state.stop)
        local on = spell and Run.TrackingOn(kind)
        if MobRoute(state.route) then Run.Popup("Route of hotspots: go to each circle and kill the mobs there (Target Enemy finds them)")
        elseif not spell then Run.Popup("Route of hotspots: go to the middle of each and take what is round you")
        elseif on == false then Run.Popup(spell .. " is off: turn it on to see which spawn points have a node", 1, 0.45, 0.35)
        else Run.Popup(("Route of hotspots: go to the middle of each, %s shows the nodes"):format(spell)) end
    end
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
    local t0 = state.startedAt
    state.live = { sid = "route:" .. t0 .. ":" .. math.random(100000, 999999), kind = route.kind, zone = route.zone, startedAt = t0,
                   label = FG.Farm.KindLabel(route.kind or "route") .. ": " .. (route.zoneName or "?"), zoneName = route.zoneName,
                   estimate = route.rawGph or route.gph, model = FG.Farm.MODEL, active = 0, gold = 0 }
    FG.db.routeLive = state.live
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

-- walk the route the other way: the stops after this one come in the other order (an open route: back towards where it began)
function Run.Reverse()
    local s = state
    if not (s and s.stops and #s.stops > 1) or s.phase ~= "loop" or s.route.sweep then return end
    local n = #s.stops
    local out = {}
    for i = n, 1, -1 do out[#out + 1] = s.stops[i] end
    s.stops = out
    s.idx = n - s.idx + 1
    s.stop = s.stops[s.idx]
    s.stop.arrived = nil
    PlanPath()
    if Run.MapRefresh then C_Timer.After(0, Run.MapRefresh) end
    FG:Print("Route reversed.")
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
    if SyncTarget then SyncTarget() end
    if Run.ClearMap then Run.ClearMap() end
    FG:NavClear()
    Sync(true, s)
    if s.live then Finish(s.live) end
    FG.db.routeLive = nil
    if not silent then
        local rate = s.active > 0 and s.gold * 3600 / s.active or 0
        FG:Print(("Route finished: %s in %s, %s made (%s an hour), %d %s."):format(s.route.zoneName, Clock(s.active), Money(s.gold), Money(rate),
            s.harvests, s.route.kind == "skinning" and "skinned" or "harvested"))
    end
end

-- a run that a reload, a logout or a disconnect ended: closed at the next login with what it had made (already booked)
local liveEv = CreateFrame("Frame")
pcall(liveEv.RegisterEvent, liveEv, "PLAYER_ENTERING_WORLD")
pcall(liveEv.RegisterEvent, liveEv, "PLAYER_LOGOUT")
liveEv:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then
        if state then Sync() end
        return
    end
    liveEv:UnregisterEvent("PLAYER_ENTERING_WORLD")
    local v = FG.db and FG.db.routeLive
    if type(v) ~= "table" or state then return end
    FG.db.routeLive = nil
    pcall(FG.LedgerRouteSync, FG, v, true)
    Finish(v)
    if (v.gold or 0) > 0 or (v.active or 0) >= 60 then
        FG:Print(("The route run in %s ended with the reload: %s in %s, booked to the Profit page."):format(v.zoneName or "?", Money(v.gold or 0),
            Clock(v.active or 0)))
    end
end)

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
-- a leg of the route on the map: the straight line between its stops (the line the arrow follows)
local function LegPath(route, i, a, b)
    return { { a.px / 100, a.py / 100 }, { b.px / 100, b.py / 100 } }
end

-- debug (/cap legs): each leg of the previewed route, how it was found
function Run.DebugLegs()
    local route = MAP.route
    if not (route and route.order) then return "no route previewed" end
    local f = FG.Terrain.Field(route.zone)
    local out = { ("zone %s masked=%s prior=%s sweep=%s"):format(tostring(route.zone), tostring(f and f.masked), tostring(f and f.prior), tostring(route.sweep)) }
    local n = #route.order
    for i, a in ipairs(route.order) do
        local b = route.order[i % n + 1]
        local d = math.sqrt((a.px - b.px) ^ 2 + (a.py - b.py) ^ 2)
        if d > 12 and not (route.open and i == n) then
            local ok, p, r = pcall(FG.Terrain.FindPath, f, a.px / 100, a.py / 100, b.px / 100, b.py / 100)
            if ok and p then
                local t = {}
                for _, q in ipairs(p) do t[#t + 1] = ("%.0f,%.0f"):format(q[1] * 100, q[2] * 100) end
                out[#out + 1] = "   path " .. table.concat(t, " ")
                local c = f.cost
                local mid = p[math.max(1, math.floor(#p / 2))]
                out[#out + 1] = ("   mid cost %s"):format(tostring(c[math.floor(mid[2] * 250) * 250 + math.floor(mid[1] * 250)]))
            end
            out[#out + 1] = ("%d: (%.0f,%.0f)->(%.0f,%.0f) d=%.0f ok=%s pts=%s ratio=%s"):format(i, a.px, a.py, b.px, b.py, d, tostring(ok), ok and p and #p or tostring(p), tostring(r))
        end
    end
    return table.concat(out, "\n")
end

local function HideMap()
    for _, t in ipairs(MAP.cpins or {}) do t:Hide() end
    for _, t in ipairs(MAP.hrings or {}) do t:Hide() end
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
        if route.open and i == n then
            Flush()                                              -- an open route does not go back to its first stop
        elseif s.flight and nxt.flight then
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
    -- the nodes the path passes (picked up with a short detour): a small, faint icon each
    MAP.cpins = MAP.cpins or {}
    local cn = 0
    MAP.hrings = MAP.hrings or {}
    local hn = 0
    for _, st in ipairs(order) do
        if st.hot and zy then
            hn = hn + 1
            local ring = MAP.hrings[hn]
            if not ring then
                ring = f:CreateTexture(nil, "OVERLAY", nil, 0)
                ring:SetTexture(RING_TEX)
                MAP.hrings[hn] = ring
            end
            local rw = 2 * (st.hot.radius or 100) / zy.w * sx * w
            local rh = 2 * (st.hot.radius or 100) / zy.h * sy * h
            ring:SetSize(rw, rh)
            ring:SetVertexColor(1, 0.82, 0.25, 0.35)
            ring:ClearAllPoints()
            ring:SetPoint("CENTER", f, "TOPLEFT", (ox + st.px / 100 * sx) * w, -(oy + st.py / 100 * sy) * h)
            ring:Show()
        end
    end
    for k = hn + 1, #MAP.hrings do MAP.hrings[k]:Hide() end
    for _, st in ipairs(order) do
        for _, cv in ipairs(st.covers or st.members or {}) do
            cn = cn + 1
            local t = MAP.cpins[cn]
            if not t then
                t = f:CreateTexture(nil, "OVERLAY", nil, 1)
                t:SetTexCoord(0.1, 0.9, 0.1, 0.9)
                MAP.cpins[cn] = t
            end
            local best, bv
            for name, c in pairs(cv.types) do if not bv or c > bv then best, bv = name, c end end
            local ic = best and iconOf[best]
            t:SetTexture((ic and FG:ItemIcon(ic)) or "Interface\\Icons\\INV_Misc_QuestionMark")
            t:SetSize(9 * ratio, 9 * ratio)
            t:SetAlpha(0.75)
            t:ClearAllPoints()
            t:SetPoint("CENTER", f, "TOPLEFT", (ox + cv.px / 100 * sx) * w, -(oy + cv.py / 100 * sy) * h)
            t:Show()
        end
    end
    for k = cn + 1, #MAP.cpins do MAP.cpins[k]:Hide() end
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

---------------------------------------------------------------------------
-- Target Enemy (mob routes): a button on the run window that targets the nearest of the route's mobs. Targeting is a protected action,
-- so it is a secure button running a macro the add-on writes: /targetexact for each mob of the route, the ones of the hotspot you are at
-- first. The game only lets an add-on change a secure button out of combat, so the button is its own frame over the window's row (the
-- window itself stays free to move and hide in combat), and its macro and place are brought up to date whenever you are out of combat.
---------------------------------------------------------------------------
local TARGET_NAME = "CapitalismTargetEnemy"
local MACRO_MAX = 255
local tbtn

local function MakeTargetButton()
    if tbtn then return tbtn end
    if InCombatLockdown and InCombatLockdown() then return nil end
    local m = M()
    if not m then return nil end
    local tmpl = "SecureActionButtonTemplate" .. (BackdropTemplateMixin and ",BackdropTemplate" or "")
    local b = CreateFrame("Button", TARGET_NAME, UIParent, tmpl)
    b:SetAttribute("type", "macro")
    b:SetAttribute("useOnKeyDown", false)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetFrameStrata("DIALOG")
    b:SetClampedToScreen(true)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        b:SetBackdropColor(m.RGB("panel2"))
        b:SetBackdropBorderColor(m.RGB("gold"))
    end
    b.label = m.Text(b, 11, "text", "CENTER")
    b.label:SetPoint("LEFT", 6, 0); b.label:SetPoint("RIGHT", -6, 0)
    b.label:SetText("Target Enemy")
    b:HookScript("OnEnter", function(self2)
        if self2.SetBackdropColor then self2:SetBackdropColor(0.18, 0.2, 0.28, 1) end
        GameTooltip:SetOwner(self2, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Target Enemy", 1, 0.82, 0)
        GameTooltip:AddLine("Targets the nearest living mob of this route, the ones of the hotspot you are at first.", 1, 1, 1, true)
        for i, n in ipairs(self2.names or {}) do GameTooltip:AddLine(("%d. %s"):format(i, n), 0.8, 0.8, 0.8) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("For a key: a macro with /click " .. TARGET_NAME .. ". The list follows the route only out of combat.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function(self2)
        if self2.SetBackdropColor then self2:SetBackdropColor(m.RGB("panel2")) end
        GameTooltip:Hide()
    end)
    b:Hide()
    tbtn = b
    return b
end
Run.MakeTargetButton = MakeTargetButton

-- the mobs to target, nearest first as far as the route knows: the hotspot you are at (its most common first), the next one, then the rest
-- of the route
local function TargetNames(s)
    local mobKind = {}
    for _, t in ipairs(s.route.types or {}) do
        local k = t.kind or s.route.kind
        if k == "skinning" or k == "combat" then mobKind[t.name] = t.count or 1 end
    end
    local out, seen = {}, {}
    local function From(types)
        local list = {}
        for name, c in pairs(types or {}) do if mobKind[name] and not seen[name] then list[#list + 1] = { name, c } end end
        table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
        for _, e in ipairs(list) do seen[e[1]] = true; out[#out + 1] = e[1] end
    end
    From(s.stop and s.stop.types)
    From(s.stops and s.stops[s.idx + 1] and s.stops[s.idx + 1].types)
    From(mobKind)
    return out
end
Run.TargetNames = TargetNames

-- the macro: the first name that has a living mob near you wins (/targetexact takes the nearest of a name; a corpse is let go)
local function TargetMacro(names)
    local lines, used = { "/cleartarget" }, {}
    local len = #lines[1]
    for i, n in ipairs(names) do
        local add = i == 1 and { "/targetexact " .. n } or { "/cleartarget [dead]", "/targetexact [noexists] " .. n }
        local more = 0
        for _, l in ipairs(add) do more = more + #l + 1 end
        if len + more + 20 > MACRO_MAX then break end
        for _, l in ipairs(add) do lines[#lines + 1] = l end
        len = len + more
        used[#used + 1] = n
    end
    lines[#lines + 1] = "/cleartarget [dead]"
    return table.concat(lines, "\n"), used
end
Run.TargetMacro = TargetMacro

SyncTarget = function()
    local b = tbtn or MakeTargetButton()
    if not b then return end
    if InCombatLockdown and InCombatLockdown() then return end          -- (a secure button: changed only out of combat)
    local s = state
    local want = s and hud and hud:IsShown() and hud.targetY and true or false
    if not want then
        if b:IsShown() then b:Hide() end
        return
    end
    -- over the window's row: the same place on the screen, in UIParent's units
    local l, bt = hud:GetLeft(), hud:GetBottom()
    if l and bt then
        local sc = hud:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local key = math.floor(l * 10) .. ":" .. math.floor(bt * 10) .. ":" .. hud.targetY .. ":" .. math.floor(sc * 100)
        if b.placed ~= key then
            b.placed = key
            b:SetSize(244 * sc, 22 * sc)
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", (l + 10) * sc, (bt + hud.targetY) * sc)
        end
    end
    local names = TargetNames(s)
    local text, used = TargetMacro(names)
    if text ~= b.macro then
        b.macro = text
        b:SetAttribute("macrotext", text)
        b.names = used
        b.label:SetText(used[1] and ("Target Enemy  |cff8b93a0(%s)|r"):format(used[1]) or "Target Enemy  |cff8b93a0(no mobs)|r")
    end
    if not b:IsShown() then b:Show() end
end
Run.SyncTarget = function() SyncTarget() end

-- made at load (out of combat), and brought up to date when a fight ends
local targetEv = CreateFrame("Frame")
pcall(targetEv.RegisterEvent, targetEv, "PLAYER_REGEN_ENABLED")
pcall(targetEv.RegisterEvent, targetEv, "PLAYER_LOGIN")
targetEv:SetScript("OnEvent", function() MakeTargetButton(); SyncTarget() end)
