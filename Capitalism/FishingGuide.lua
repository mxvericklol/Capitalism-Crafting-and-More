-- Capitalism!: the Fishing leveling guide: skill 1 to 300 on the Professions page under GATHERING, with the same route banner and arrow
-- as the other gathering professions. Leveling comes first; the gold of what you catch on the way decides between places that level you
-- just as fast.
--
-- How fishing levels (Classic, which Forever follows): every fish you land can raise the skill, wherever you fish. Up to skill 75 every
-- catch gives a point; then it takes more and more catches (about 1 + (skill - 75) / 25 a point: 10 at skill 300). The zone only decides
-- two things: whether fish get away (below the zone's skill some escape; a lure adds to the skill against that), and what you catch.
-- So the guide sends you to a place that is safe for your level, has no getaways for your skill (with a lure), and pays best, and moves
-- you on when your skill opens a better one. Training: Journeyman from skill 50 (level 10), Expert from Old Man Heming's book in Booty
-- Bay (skill 125, level 20), Artisan from Nat Pagle's quest in Dustwallow Marsh (skill 225, level 35) - Data_Training.lua.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local KIND = { name = "Fishing", noun = "catch", nouns = "catches", fish = true, line = 356, icon = "Interface\\Icons\\Trade_Fishing" }
FG.GatherKinds.fishing = KIND

local CATCH_SECONDS = 13           -- cast, bite and loot (Fishing.lua uses the same)
local SWITCH_GAIN = 1.25           -- another place has to pay this much more a catch before the guide moves you (travel costs time)
local MIN_SPAN = 15                -- a shorter stay somewhere is not worth the trip: the step before takes it

-- catches for one skill point at skill s
function FG.FishCatchesPerPoint(s)
    if s < 75 then return 1 end
    return 1 + (s - 75) / 25
end

-- the best lure you can use at skill s: bonus, item
local function Lure(s)
    local best
    for _, l in ipairs(D.fishGear and D.fishGear.lures or {}) do
        if s >= l.skill and (not best or l.bonus > best.bonus) then best = l end
    end
    return best and best.bonus or 0, best and best.id
end
FG.FishLure = Lure

-- what one catch is worth in each zone (Fishing.lua's open-water estimate), worked out again when the prices change
local values, valuesGen
local function Value(zone)
    local gen = FG:PriceGen()
    if gen ~= valuesGen then
        values, valuesGen = {}, gen
        local ok, list = pcall(FG.FishingZones)
        for _, z in ipairs(ok and list or {}) do values[z.zone] = z.gph / math.max(1, z.catches) end
    end
    return values[zone] or 0
end

-- the ranks: { rank, minSkill, minLevel, fee, cap }
local function Ranks()
    local out = {}
    for _, r in ipairs(D.training and D.training.Fishing or {}) do
        out[#out + 1] = { rank = r[1], minSkill = r[2], minLevel = r[3], fee = r[4] or 0, cap = r[1] * 75 }
    end
    return out
end

local function Faction(self)
    local f = self:EffectiveFaction()
    return f and ((f == 1) and "A" or "H") or nil
end

-- the places you can fish at skill s: not the other faction's towns or home zones, not far above your level
local function Places(self, level)
    local mine = Faction(self)
    local home = FG.ZoneFactionTable or {}
    local band = FG.ZoneLevelTable or {}
    -- where you are, where you started, and that continent: between places that are otherwise alike, the nearer one
    local function Cont(z)
        local map = self.MapIDForZone and self:MapIDForZone(z)
        if not (map and self.ContinentOf) then return nil end
        local ok, c = pcall(self.ContinentOf, map)
        return ok and c or nil
    end
    local hereMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local start = self.StartZone and self:StartZone()
    local startCont = start and Cont(start)
    local out = {}
    for z, info in pairs(D.fishZones or {}) do
        local ok = not (mine and info.faction and info.faction ~= mine) and not (mine and home[z] and home[z] ~= mine)
        local lv = band[z] or (info.minLevel and { info.minLevel, 60 })
        if ok and lv and lv[1] > level + 2 then ok = false end
        if ok then
            local map = self.MapIDForZone and self:MapIDForZone(z)
            out[#out + 1] = { zone = z, info = info, lo = lv and lv[1] or 1, hi = lv and lv[2] or 60,
                              inBand = lv and level >= lv[1] and level <= lv[2] + 5 or false,
                              here = hereMap ~= nil and map == hereMap, home = z == start,
                              near = startCont ~= nil and Cont(z) == startCont }
        end
    end
    table.sort(out, function(a, b) return a.zone < b.zone end)
    return out
end

-- how good a place is for one catch: its gold (at least a silver, so the nearer place wins between worthless catches), more where you
-- are, where you are leveling anyway, where you started and on that continent, less without a spot to send you to
local function Score(pl)
    local v = Value(pl.zone) + 100
    if pl.here then v = v * 1.5 end
    if pl.inBand then v = v * 1.3 end
    if pl.home then v = v * 1.3 elseif pl.near then v = v * 1.15 end
    if not pl.info.spot then v = v * 0.5 end
    return v
end

local function Where(pl)
    return pl.info.spot and pl.info.spot[3] or FG:ZoneName(pl.zone)
end

---------------------------------------------------------------------------
-- The plan, in the shape of FG:GatherPlan (Leveling.lua): the Professions page and the banner draw it the same way
--   opts.level: the character level to plan for (yours by default)
---------------------------------------------------------------------------
function FG:FishPlan(from, to, opts)
    opts = opts or {}
    from = math.max(1, math.floor(from or 1))
    to = math.min(300, math.floor(to or 300))
    local level = opts.level or (UnitLevel and FG.Plain(UnitLevel("player"))) or 60
    local skill, maxSkill = self:GatherRank("fishing")
    local ranks = Ranks()
    local places = Places(self, level)
    local steps, fees = {}, 0

    local function Train(rk, at)
        steps[#steps + 1] = { train = true, learn = rk.rank == 1, rank = rk.rank, rankName = FG.RANK_NAMES[rk.rank], prof = "Fishing",
                              at = at, minSkill = rk.minSkill, minLevel = rk.minLevel, cost = rk.fee, blocked = level < rk.minLevel,
                              s0 = at, s1 = at }
        fees = fees + rk.fee
    end
    -- the rank you have: from the game (its cap), else from the skill
    local have = 0
    if skill and not opts.scratch then
        for _, rk in ipairs(ranks) do if (maxSkill or 0) >= rk.cap then have = rk.rank end end
        if have == 0 then have = 1 end
    end
    if have == 0 and ranks[1] then Train(ranks[1], from); have = 1 end

    local cur
    for s = from, to - 1 do
        -- the rank's cap: the next rank first
        if s >= have * 75 and ranks[have + 1] then
            Train(ranks[have + 1], s)
            have = have + 1
            cur = nil
        end
        local bonus = Lure(s)
        local best, bestScore
        for _, pl in ipairs(places) do
            if s + bonus >= pl.info.skill then
                local sc = Score(pl)
                if not best or sc > bestScore then best, bestScore = pl, sc end
            end
        end
        if best and cur and cur.place ~= best and s + bonus >= cur.place.info.skill and bestScore < Score(cur.place) * SWITCH_GAIN then
            best = cur.place                                         -- (not worth the trip yet)
        end
        if best then
            if cur and cur.place == best then
                cur.s1 = s + 1
            else
                cur = { node = { name = Where(best), zone = best.zone, iconPath = KIND.icon, where = Where(best) }, place = best, fish = true,
                        zones = { best.zone }, s0 = s, s1 = s + 1 }
                steps[#steps + 1] = cur
            end
        else
            cur = nil
            local last = steps[#steps]
            if last and last.gap then last.s1 = s + 1 else steps[#steps + 1] = { gap = true, s0 = s, s1 = s + 1 } end
        end
    end

    -- a short stay goes to the place before it (when that one has no getaways there either)
    local merged = true
    while merged do
        merged = false
        for i, st in ipairs(steps) do
            local prev = steps[i - 1]
            if st.fish and prev and prev.fish and (st.s1 - st.s0) < MIN_SPAN and st.s0 + Lure(st.s0) >= prev.place.info.skill then
                prev.s1 = st.s1; table.remove(steps, i); merged = true; break
            end
        end
    end
    -- two stays at the same place (around a trainer step) are one place to go: they keep their own numbers
    local total, gold, secs = 0, 0, 0
    for _, st in ipairs(steps) do
        if st.fish then
            local n = 0
            for s = st.s0, st.s1 - 1 do n = n + FG.FishCatchesPerPoint(s) end
            st.expected = n
            st.count = math.ceil(n - 1e-9)
            st.value = st.count * Value(st.place.zone)
            st.minutes = st.count * CATCH_SECONDS / 60
            st.needLevel = math.max(1, st.place.lo)
            st.noGetaways = st.place.info.skill
            local per0 = FG.FishCatchesPerPoint(st.s0)
            st.color0 = per0 <= 1 and "orange" or (per0 <= 4 and "yellow" or "green")
            st.chance0, st.chance1 = 1 / per0, 1 / FG.FishCatchesPerPoint(st.s1 - 1)
            st.ore = 0
            total, gold, secs = total + st.count, gold + st.value, secs + st.count * CATCH_SECONDS
        end
    end
    return { steps = steps, from = from, to = to, nodes = total, value = gold, fees = fees, seconds = secs, kind = "fishing", fish = true,
             level = level }
end

---------------------------------------------------------------------------
-- The route banner (Banner.lua): learn Fishing, get a pole, train at the caps, then the place of the step with the arrow
---------------------------------------------------------------------------
local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

-- a pole in the bags or in the hands
local function HasPole()
    local pole = D.fishGear and D.fishGear.pole
    if pole and ItemCount(pole) > 0 then return true end
    if GetInventoryItemID then
        local ok, id = pcall(GetInventoryItemID, "player", 16)
        id = ok and FG.Plain(id) or nil
        if id and C_Item and C_Item.GetItemInfoInstant then
            local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(id)
            if classID == 2 and subClassID == 20 then return true end          -- (Weapon > Fishing Poles: any pole)
        end
    end
    return false
end
FG.FishHasPole = HasPole

local function Fmt(secs)
    return FG.FormatDuration and FG.FormatDuration(secs) or (math.floor(secs / 60) .. " min")
end

function FG:FishRouteTasks(r)
    local rank, maxSkill = self:GatherRank("fishing")
    local plan = self:FishPlan(rank or 1, r.to)
    local tasks = {}
    local function Add(t) t.stepKey = r.prof; tasks[#tasks + 1] = t end
    if rank and rank >= r.to then return {}, r, rank, plan end
    local level = UnitLevel and FG.Plain(UnitLevel("player")) or 1
    if not rank then
        for _, st in ipairs(plan.steps) do
            if st.train then Add(self:TrainTask(st)) break end
        end
        return tasks, r, 0, plan
    end
    if not HasPole() then
        local pole = D.fishGear.pole
        local name = self:ItemName(pole)
        if not name or name:find("^Item #") then name = "Fishing Pole" end
        Add({ key = "tool:" .. pole, kind = "tool", title = L["Get a tool"], text = L["Get "] .. name, icon = self:ItemIcon(pole),
              detail = L["From a fishing trainer's supplies vendor (about 23 copper), or the Auction House"],
              go = function() if FG.Favor and FG.Favor.Get then FG.Favor.Get(pole, 1, "vendor") end end, goLabel = L["Vendor"] })
    end
    -- at the cap of your rank: the next rank first (or the level it needs)
    if maxSkill and rank >= maxSkill and maxSkill < 300 then
        for _, st in ipairs(plan.steps) do
            if st.train and st.rank == math.floor(maxSkill / 75) + 1 then
                if level < st.minLevel then
                    Add({ key = "cap:fish:" .. rank, kind = "tool", title = L["Level up"], icon = KIND.icon,
                          text = (L["Reach level %d to train %s Fishing"]):format(st.minLevel, st.rankName),
                          detail = (L["Fishing stops at skill %d until then"]):format(maxSkill) })
                else
                    Add(self:TrainTask(st))
                end
                return tasks, r, rank, plan
            end
        end
    end
    local first
    for _, st in ipairs(plan.steps) do
        if st.fish and st.s1 > rank then first = st break end
    end
    if not first then return tasks, r, rank, plan end
    local bonus, lure = Lure(rank)
    local z = first.place.zone
    local zname = self:ZoneName(z)
    local text = (L["Fish until skill %d"]):format(first.s1)
    local left = 0
    for s = math.max(rank, first.s0), first.s1 - 1 do left = left + FG.FishCatchesPerPoint(s) end
    left = math.ceil(left)
    local detail = (L["%s  -  about %d catches (%s)"]):format(first.node.where, left, Fmt(left * CATCH_SECONDS))
    if rank < first.noGetaways and lure then
        detail = detail .. "  " .. (L["- use %s against getaways"]):format(self:ItemName(lure))
    end
    local spot = first.place.info.spot
    local map = self:MapIDForZone(z)
    if spot and map then
        Add({ key = "fish:" .. z .. ":" .. first.s0, kind = "gather", title = L["Fish"], text = text, icon = KIND.icon, detail = detail,
              dest = { map = map, x = spot[1], y = spot[2], zone = zname, name = spot[3] } })
    else
        Add({ key = "fish:" .. z .. ":" .. first.s0, kind = "gather", title = L["Fish"], text = text, icon = KIND.icon,
              detail = detail .. "  " .. L["- any water in the zone"],
              go = function() FG:ShowZonesOnMap({ z }, L["Fishing"]) end, goLabel = L["Map"] })
    end
    return tasks, r, rank, plan, first
end
