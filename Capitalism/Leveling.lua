-- Capitalism!: profession leveling planner (engine).
--
-- Every recipe has four skill thresholds (from Wowhead): it is ORANGE from its learn skill until yellow, YELLOW until
-- green, GREEN until gray and GRAY from then on. Crafting an orange recipe always raises the skill by 1; yellow and
-- green recipes only sometimes. Blizzard does not publish the exact odds, so the usual community model is used:
--     chance = 1                              while orange
--     chance = (gray - skill) / (gray - yellow)   from yellow up to gray   (about 75% on average while yellow, 25% green)
-- For every single skill point the planner takes the recipe with the lowest EXPECTED cost:
--     cost of one craft (materials minus what a vendor pays for the product) / chance of a skill-up
-- Orange recipes get a small bonus (yellow ones count 15% more expensive), so yellow recipes are only chosen where
-- they are clearly cheaper or where no orange recipe exists - the "crunch" levels.
local ADDON, FG = ...
local D = FG.Data

local YELLOW_PENALTY = 1.15

FG.levelIndex = FG.levelIndex or {}
local recsByProf = {}

-- skill line ids so the planner can start at the player's current skill
local MIN_CHANCE = 0.35      -- skill-up chance below which a recipe is a last resort
local CRAFT_EFFORT = 15      -- copper of "effort" per craft, so a nearly free recipe is not spammed
local LINES = { alchemy = 171, blacksmithing = 164, cooking = 185, enchanting = 333, engineering = 202,
                ["first-aid"] = 129, leatherworking = 165, mining = 186, tailoring = 197 }

function FG:LevelProfessionRank(key)
    local line = LINES[key]
    return line and self:SkillRank(line) or nil
end

local function Prepare(key)
    if recsByProf[key] then return recsByProf[key] end
    local out = {}
    for _, r in ipairs(D.leveling and D.leveling[key] or {}) do
        local L, Y, G, Z = r[3], r[5], r[6], r[7]
        if r[2] == "Smelt Copper" then L, Y = 1, math.max(Y, 25) end        -- Wowhead lists it as learned at 25
        Y = math.max(Y, L)
        G = math.max(G, Y)
        Z = math.max(Z, G)
        if Z > Y then
            local rec = {
                sid = r[1], name = r[2], L = L, Y = Y, G = G, Z = Z, product = r[8], yield = r[9] or 1,
                src = r[10], reagents = r[11], key = key,
            }
            out[#out + 1] = rec
            FG.levelIndex[rec.sid] = rec
        end
    end
    recsByProf[key] = out
    return out
end

function FG:LevelRecipes(key) return Prepare(key) end

-- chance that one craft at skill s raises the skill
function FG.LevelChance(rec, s)
    if s < rec.L or s >= rec.Z then return 0 end
    if s < rec.Y then return 1 end
    return (rec.Z - s) / (rec.Z - rec.Y)
end

-- "orange" / "yellow" / "green" / "gray" at skill s
function FG.LevelColor(rec, s)
    if s < rec.Y then return "orange" end
    if s < rec.G then return "yellow" end
    if s < rec.Z then return "green" end
    return "gray"
end

-- cost of one craft (copper) from the materials that have a price, and the same net of what a vendor pays for the
-- product. rec.partial is true when some material has no price at all (then the cost is only a lower bound).
function FG:LevelCraftCost(rec)
    if rec.costStamp == self.priceStamp then return rec.cost, rec.net end
    local cost, unknown = 0, false
    for _, g in ipairs(rec.reagents) do
        local p = self:ReagentPrice(g[1])
        if p then cost = cost + p * g[2] else unknown = true end
    end
    local salvage = 0
    if rec.product and rec.product > 0 then
        salvage = (self:VendorSellPrice(rec.product, nil) or 0) * rec.yield
    end
    rec.cost, rec.net, rec.partial, rec.costStamp = cost, math.max(0, cost - salvage), unknown, self.priceStamp
    return rec.cost, rec.net
end

-- the best recipe for each skill point from..to-1, then grouped into steps
function FG:LevelPlan(key, from, to, opts)
    opts = opts or {}
    from = math.max(1, math.floor(from or 1))
    to = math.min(300, math.floor(to or 300))
    local recs = Prepare(key)
    -- prices are re-read at most once a minute, and whenever the scan or the price source changes
    self.priceStamp = tostring(self.db.scanTime or 0) .. "|" .. (self.db.source or "") .. "|" .. math.floor(GetTime() / 60)
    local usable, partial = {}, {}
    for _, rec in ipairs(recs) do
        local ok = rec.src == 1 or (rec.src == 2 and opts.vendor) or (rec.src == 3 and opts.drops)
        if ok then
            self:LevelCraftCost(rec)
            if rec.partial then partial[#partial + 1] = rec else usable[#usable + 1] = rec end
        end
    end

    local steps, gaps = {}, {}
    local cur
    local function pick(list, s, floor)
        local best, bestKey, bestChance
        for _, rec in ipairs(list) do
            local ch = FG.LevelChance(rec, s)
            if ch >= floor and ch > 0 then
                local key2 = (rec.net + CRAFT_EFFORT) / ch
                if ch < 1 then key2 = key2 * YELLOW_PENALTY end
                key2 = key2 + (1 - ch) * 0.001                   -- ties: prefer the surer recipe
                if not bestKey or key2 < bestKey then best, bestKey, bestChance = rec, key2, ch end
            end
        end
        return best, bestChance
    end
    for s = from, to - 1 do
        -- recipes whose materials all have a price come first; the others only fill levels nothing else covers
        -- a recipe is only used while it still raises the skill reasonably often (otherwise a very cheap recipe
        -- would be crafted hundreds of times); below that chance it is a last resort
        local best, bestChance = pick(usable, s, MIN_CHANCE)
        if not best then best, bestChance = pick(partial, s, MIN_CHANCE) end
        if not best then best, bestChance = pick(usable, s, 0) end
        if not best then best, bestChance = pick(partial, s, 0) end
        if best then
            if cur and cur.rec == best then
                cur.s1 = s + 1
                cur.expected = cur.expected + 1 / bestChance
                cur.cost = cur.cost + best.cost / bestChance
                cur.chance1 = bestChance
            else
                cur = { rec = best, s0 = s, s1 = s + 1, expected = 1 / bestChance, cost = best.cost / bestChance,
                        chance0 = bestChance, chance1 = bestChance }
                steps[#steps + 1] = cur
            end
        else
            gaps[#gaps + 1] = s
            if not (cur and cur.gap) then
                cur = { gap = true, s0 = s, s1 = s + 1 }
                steps[#steps + 1] = cur
            else
                cur.s1 = s + 1
            end
        end
    end

    local total, crafts, vendorTotal, ahTotal = 0, 0, 0, 0
    for _, st in ipairs(steps) do
        if not st.gap then
            st.crafts = math.ceil(st.expected - 1e-9)
            st.partial = st.rec.partial
            st.color0 = FG.LevelColor(st.rec, st.s0)
            st.color1 = FG.LevelColor(st.rec, st.s1 - 1)
            total = total + st.cost
            crafts = crafts + st.crafts
            -- what the finished items sell for: to a vendor, or on the Auction House after the cut
            -- (items without an Auction House price are counted at their vendor price)
            local rec = st.rec
            local made = st.expected * rec.yield
            local v, a = 0, nil
            if rec.product and rec.product > 0 then
                v = (self:VendorSellPrice(rec.product, nil) or 0) * made
                local ah = self:GetPrice(rec.product)
                if ah then a = ah * made * (1 - self.AH_CUT) end
            end
            st.vendorValue = v
            st.ahValue = a or v
            st.ahPriced = a ~= nil
            vendorTotal = vendorTotal + st.vendorValue
            ahTotal = ahTotal + st.ahValue
        end
    end
    return { steps = steps, gaps = gaps, total = total, crafts = crafts, from = from, to = to,
             vendorValue = vendorTotal, ahValue = ahTotal }
end

-- materials of one step (or of the whole plan when step is nil): { {id, qty}, ... }
function FG:LevelMaterials(plan, step)
    local need, order = {}, {}
    local function add(st)
        if st.gap then return end
        for _, g in ipairs(st.rec.reagents) do
            if not need[g[1]] then need[g[1]] = 0; order[#order + 1] = g[1] end
            need[g[1]] = need[g[1]] + g[2] * st.crafts
        end
    end
    if step then add(step) else for _, st in ipairs(plan.steps) do add(st) end end
    local out = {}
    for _, id in ipairs(order) do out[#out + 1] = { id = id, qty = need[id] } end
    return out
end

-- add the steps of a plan to the craft queue (Calculator > Queue)
function FG:LevelAddToQueue(plan, step)
    local added = 0
    local function add(st)
        if not st.gap then
            self:QueueAddLevel(st.rec.sid, math.ceil(st.crafts * st.rec.yield))
            added = added + 1
        end
    end
    if step then add(step) else for _, st in ipairs(plan.steps) do add(st) end end
    return added
end
