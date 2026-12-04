-- Capitalism!: the best use of your next hour. Every way the addon knows to make gold, on one ranked list, from the numbers it already
-- works out (nothing is built here; routes that are not worked out yet say so):
--   craft : Today's Picks - what the crafts make once sold, in the time it takes to buy, craft and post them
--   route : the best route of each gathering kind and combat (elite hunts and dungeon runs among them), in gold per hour
--   writ  : Craftsman's Writs worth doing: the coins they pay less what they cost, in the time to fetch and hand them in
--   sell  : what is in your bags, sold the best way (auction, vendor, disenchant)
--   flip  : items listed well under their usual price, to buy and post again (Flips.lua)
-- Each entry: { kind, title, detail, minutes, gold (copper in those minutes), rate (copper an hour), note, risky, go = function }.
-- FG.NextHourPlan() fills one hour: the one-off tasks that pay best for their time first, then the best route for the rest of it.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local CRAFT_OVERHEAD = 300          -- seconds to buy the materials and post the crafts
local WRIT_MINUTES = 15             -- fetching the item and handing a writ in (travel)
local SELL_MINUTES = 5              -- one round of selling at the Auction House or a vendor
local MAX_CRAFTS = 8                -- the best crafts listed (the page shows five)
local CRAFT_MAX_MINUTES = 15        -- one craft in a plan: no longer than this at the anvil (it is a plan for an hour or two)
local CRAFT_MAX_COUNT = 10          -- ... and no more than this many of one item (a few to post, not a stockpile)
local MAX_WRITS = 3

local function Open(page, setup)
    local M = FG.M
    if not M then return end
    if not M.Ensure():IsShown() then FG:ToggleUI(true) end
    if setup then pcall(setup) end
    M.Show(page)
end

local function Crafts(out)
    local best = FG:HasLiveData() and FG.BestCrafts and FG:BestCrafts()
    if not best then return end
    local n = 0
    for _, e in ipairs(best.craft) do
        if n >= MAX_CRAFTS then break end
        if e.unitProfit and e.unitProfit > 0 and (e.crafts or 0) > 0 then
            n = n + 1
            -- how many: what the market takes in a day (more only waits on the Auction House), and what fits in a quarter of an hour
            local yield = math.max(1, e.r[5] or 1)
            local per = math.max(1, (e.seconds or 0) / e.crafts)
            local byDay = e.perDay and math.max(1, math.ceil(e.perDay / yield)) or 3
            local byTime = math.max(1, math.floor(CRAFT_MAX_MINUTES * 60 / per))
            local crafts = math.min(e.crafts, byDay, byTime, CRAFT_MAX_COUNT)
            local gold = e.unitProfit * crafts
            local minutes = math.max(1, (per * crafts + CRAFT_OVERHEAD) / 60)
            local r = e.r
            out[#out + 1] = {
                kind = "craft", title = L["Craft %d %s"]:format(crafts, e.name),
                detail = e.perDay and (L["sells up to %s a day"]):format(FG.FormatPerDay(e.perDay)) or L["sales not known yet"],
                minutes = minutes, gold = gold, rate = gold * 60 / minutes,
                note = L["profit once sold"], risky = not e.proven,
                itemId = e.itemId,
                go = function() FG:QueueAdd(r, crafts); Open("queue") end, goLabel = L["Queue"],
            }
        end
    end
end

local KINDS = { "mining", "herbalism", "skinning", "combat" }
local KIND_LABEL = { mining = "Mining", herbalism = "Herbalism", skinning = "Skinning", combat = "Combat" }

local function Routes(out, only)
    local Farm = FG.Farm
    if not (Farm and Farm.Cached and FG.GatherOptsFor) then return end
    for _, kind in ipairs(only and { only } or KINDS) do
        local usable = kind == "combat" or (FG.GatherRank and (FG:GatherRank(kind) or 0) > 0)
        if usable then
            local ok, routes, busy = pcall(Farm.Cached, kind, FG.GatherOptsFor(kind), true)      -- (quick: no route data loaded)
            local r = ok and routes and routes[1]
            local label = L[KIND_LABEL[kind]]
            if r and (r.gph or 0) > 0 then
                local where = r.dungeonName or r.zoneName or FG:ZoneName(r.zone)
                local tag = r.dungeon and L[" (dungeon run)"] or (r.elite and L[" (elite hunt)"] or "")
                out[#out + 1] = {
                    kind = "route", title = ("%s: %s%s"):format(label, where, tag),
                    detail = L["%d minutes a lap"]:format(math.floor((r.lap or 0) / 60 + 0.5)),
                    minutes = 60, gold = r.gph, rate = r.gph, route = r, routeKind = kind,
                    risky = (r.volatile or 0) >= 0.2, note = (r.volatile or 0) >= 0.2 and L["prices may not hold"] or nil,
                    go = function()
                        -- the Gather page opens on this kind with this very route selected (Modern/Gather.lua finds it: FG.GatherWant)
                        Open("gather", function()
                            FG.db.mgather = FG.db.mgather or {}
                            FG.db.mgather.kind, FG.db.mgather.sel = kind, nil
                            FG.GatherWant = { kind = kind, route = r, zone = r.zone, name = r.types and r.types[1] and r.types[1].name,
                                              dungeon = r.dungeon and true or false }
                        end)
                    end, goLabel = L["Open"],
                }
            elseif not busy then
                out[#out + 1] = {
                    kind = "route", title = label .. L[": routes not worked out yet"], detail = L["Open Gather to work them out (a minute or two)."],
                    minutes = 60, gold = nil, rate = nil, pending = true,
                    go = function()
                        Open("gather", function() FG.db.mgather = FG.db.mgather or {}; FG.db.mgather.kind = kind end)
                    end, goLabel = L["Open"],
                }
            end
        end
    end
end

local function Writs(out)
    local F = FG.Favor
    if not (F and F.BestWrits) then return end
    local ok, list = pcall(F.BestWrits, { mine = true })
    if not ok then return end
    local n = 0
    for _, e in ipairs(list) do
        if n >= MAX_WRITS then break end
        local net = (e.owned or 0) > 0 and e.netOwned and (e.netOwned / e.owned) or e.net
        if net and net > 0 then
            n = n + 1
            out[#out + 1] = {
                kind = "writ", title = L["Writ: %s"]:format(e.name), detail = L["hand in at %s"]:format(e.zone or "?"),
                minutes = WRIT_MINUTES, gold = net, rate = net * 60 / WRIT_MINUTES,
                note = (e.owned or 0) > 0 and L["you have it"] or L["buy the writ"], risky = true,
                go = function() Open("favor") end, goLabel = L["Open"],
            }
        end
    end
end

local function Repost(out)
    local under = FG.Undercut and FG.Undercut() or {}
    if #under > 0 then
        out[#out + 1] = {
            kind = "sell", title = L["Repost %d undercut auctions"]:format(#under),
            detail = L["someone listed cheaper since you posted them"], minutes = SELL_MINUTES, gold = nil, rate = nil,
            note = L["cancel them at the Auction House and post again at the suggested price"],
        }
    end
end

local function Sell(out)
    if not FG.BagAdvice then return end
    local total, n = 0, 0
    for _, e in ipairs(FG.BagAdvice()) do
        local u = e.use
        if (u.action == "auction" or u.action == "vendor") and u.value > 0 then total, n = total + u.value * e.count, n + 1 end
    end
    if total > 0 then
        out[#out + 1] = {
            kind = "sell", title = L["Sell what is in your bags (%d items)"]:format(n),
            detail = L["at the Auction House or a vendor, whichever pays more"], minutes = SELL_MINUTES, gold = total,
            rate = total * 60 / SELL_MINUTES, note = L["My bags beside the Auction House lists them"],
            go = function()
                if FG.ahOpen and FG.AHBags then FG.AHBags.Set(true)
                else FG:Print(L["Open the Auction House: My bags beside it lists what to sell."]) end
            end,
            goLabel = L["Sell"],
        }
    end
end

-- every option, best gold an hour first (entries with no number yet at the end)
-- (the routes a kind at a time: Build works the list out a part per frame)
local PART_NAMES = {}
local function Parts()
    local parts = { Sell, Repost, Crafts }
    PART_NAMES[Sell], PART_NAMES[Repost], PART_NAMES[Crafts] = "sell", "repost", "crafts"
    for _, kind in ipairs(KINDS) do
        local fn = function(out) Routes(out, kind) end
        PART_NAMES[fn] = "routes " .. kind
        parts[#parts + 1] = fn
    end
    parts[#parts + 1] = Writs
    parts[#parts + 1] = FG.FlipOptions
    parts[#parts + 1] = FG.FishingOptions
    PART_NAMES[Writs] = "writs"
    if FG.FlipOptions then PART_NAMES[FG.FlipOptions] = "flips" end
    if FG.FishingOptions then PART_NAMES[FG.FishingOptions] = "fishing" end
    return parts
end

-- What working the list out costs in game (the offline tests cannot see the game's own calls): each part's time and garbage, and
-- every frame over 50 ms in the 20 seconds after the planner starts working, with what ran just before it. Kept in
-- CapitalismDB.plannerPerf (the last three times), read from the file after a /reload.
local WATCH_SECONDS, SLOW_FRAME = 20, 0.05
local watch = { run = nil, untilT = 0, last = nil, frame = nil }
local function Now() return debugprofilestop and debugprofilestop() or 0 end
function FG.PlannerWatch(why)
    if not (FG.db and CreateFrame) then return end
    local run = watch.run
    if not run or GetTime() > watch.untilT then
        run = { at = time and time() or 0, why = why, parts = {}, frames = {}, memKB = math.floor(collectgarbage("count")) }
        FG.db.plannerPerf = FG.db.plannerPerf or {}
        table.insert(FG.db.plannerPerf, 1, run)
        while #FG.db.plannerPerf > 3 do table.remove(FG.db.plannerPerf) end
        watch.run = run
    else
        run.why = run.why .. "," .. why
    end
    watch.untilT = GetTime() + WATCH_SECONDS
    watch.last = watch.last or why
    if not watch.frame then
        watch.frame = CreateFrame("Frame")
        watch.frame:SetScript("OnUpdate", function(f, elapsed)
            if GetTime() > watch.untilT then f:Hide() return end
            if elapsed > SLOW_FRAME and #watch.run.frames < 40 then
                watch.run.frames[#watch.run.frames + 1] = ("%.0f ms after %s"):format(elapsed * 1000, watch.last or "?")
            end
            watch.last = nil
        end)
    end
    watch.frame:Show()
end
local function Part(fn, out)
    if not fn then return end
    local name = PART_NAMES[fn] or "?"
    local t0, m0 = Now(), collectgarbage("count")
    local ok, err = pcall(fn, out)
    if watch.run and GetTime() <= watch.untilT then
        watch.run.parts[#watch.run.parts + 1] = ("%-18s %6.1f ms %7.0f KB"):format(name, Now() - t0, collectgarbage("count") - m0)
        watch.last = name
    end
    if not ok and geterrorhandler then geterrorhandler()(err) end
end
local function Rank(out)
    table.sort(out, function(a, b)
        if (a.rate ~= nil) ~= (b.rate ~= nil) then return a.rate ~= nil end
        if a.rate and b.rate and a.rate ~= b.rate then return a.rate > b.rate end
        return a.title < b.title
    end)
    return out
end
function FG.NextHour()
    local out = {}
    for _, fn in ipairs(Parts()) do Part(fn, out) end
    return Rank(out)
end

-- The list does not change much in a quarter of an hour, and working it out reads every craft, route, flip and bag item: so it is kept
-- (KEEP seconds, or until the next scan or price source) and, when it is old, worked out again one part a frame (STEP seconds apart,
-- never in combat) while the old one stays on screen. FG.NextHourCached(done) gives the list it has now (nil the very first time) and
-- calls done(list) when a new one is ready.
local KEEP, STEP = 900, 0.05
local kept = { list = nil, at = nil, stamp = nil, building = false, waiting = {} }
local function KeptStamp()
    local db = FG.db or {}
    return tostring(db.scanTime or 0) .. "|" .. tostring(db.source or "") .. (db.ahActive or "")
end
local function Build()
    if kept.building then return end
    kept.building = true
    FG.PlannerWatch("build")
    local parts, out, i = Parts(), {}, 0
    local function Step()
        if InCombatLockdown and InCombatLockdown() then C_Timer.After(1, Step) return end
        i = i + 1
        if i <= #parts then
            Part(parts[i], out)
            C_Timer.After(STEP, Step)
            return
        end
        kept.list, kept.at, kept.stamp, kept.building = Rank(out), GetTime(), KeptStamp(), false
        local waiting = kept.waiting
        kept.waiting = {}
        for _, cb in ipairs(waiting) do
            local ok, err = pcall(cb, kept.list)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end
    end
    Step()
end
function FG.NextHourCached(done)
    local fresh = kept.list and kept.stamp == KeptStamp() and (GetTime() - (kept.at or 0)) < KEEP
    if not fresh then
        if done then kept.waiting[#kept.waiting + 1] = done end
        Build()
    end
    return kept.list
end
-- forget the kept list (a recipe learned, the tests)
function FG.NextHourForget() kept.list, kept.at = nil, nil end

-- the time you have (an hour unless said: Today's Planner lets you pick 30 minutes to 3 hours): the one-off tasks that pay best for their
-- time, then the best route for what is left. { steps = { entry, minutes, gold }, gold, left }
function FG.NextHourPlan(list, minutes)
    list = list or FG.NextHour()
    local budget = minutes or (FG.db and FG.db.planMinutes) or 60
    local left, steps, gold = budget, {}, 0
    local bestRoute
    for _, e in ipairs(list) do
        if e.kind == "route" and e.rate and (not bestRoute or e.rate > bestRoute.rate) then bestRoute = e end
    end
    -- crafting takes at most a third of the time and three crafts; limited patterns are left out (rarely there, a trip to a vendor)
    local craftCap, craftUsed, craftN = math.max(15, budget / 3), 0, 0
    for _, e in ipairs(list) do
        if e.kind ~= "route" and e.rate and e.gold and e.minutes <= left and e.flipKind ~= "pattern" then
            -- a one-off is worth doing when it pays better for its time than the best route would
            local ok = not bestRoute or e.rate > bestRoute.rate
            if e.kind == "craft" then ok = ok and craftN < 3 and craftUsed + e.minutes <= craftCap end
            if ok then
                steps[#steps + 1] = { entry = e, minutes = e.minutes, gold = e.gold }
                left, gold = left - e.minutes, gold + e.gold
                if e.kind == "craft" then craftN, craftUsed = craftN + 1, craftUsed + e.minutes end
            end
        end
    end
    if bestRoute and left >= 10 then
        local g = bestRoute.rate * left / 60
        steps[#steps + 1] = { entry = bestRoute, minutes = left, gold = g }
        gold, left = gold + g, 0
    end
    return { steps = steps, gold = gold, left = left }
end
