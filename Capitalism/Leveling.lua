-- Capitalism!: profession leveling planner (engine).
--
-- Every recipe has four skill thresholds (from Wowhead): it is ORANGE from its learn skill until yellow, YELLOW until
-- green, GREEN until gray and GRAY from then on. Crafting an orange recipe always raises the skill by 1; yellow and
-- green recipes only sometimes. Blizzard does not publish the exact odds, so the usual community model is used:
--     chance = 1                              while orange
--     chance = (gray - skill) / (gray - yellow)   from yellow up to gray   (about 75% on average while yellow, 25% green)
-- The planner picks, for every skill point, the recipe with the lowest EXPECTED cost (found as a shortest path, see LevelPlan):
--     cost of one craft (materials minus what a vendor pays for the product) / chance of a skill-up
-- Orange recipes get a small bonus (yellow ones count 15% more expensive), so yellow recipes are only chosen where
-- they are clearly cheaper or where no orange recipe exists - the "crunch" levels.
local ADDON, FG = ...
local D = FG.Data

local YELLOW_PENALTY = 1.15

FG.levelIndex = FG.levelIndex or {}
local recsByProf = {}

-- skill line ids so the planner can start at the player's current skill
local SWITCH_COST = 100      -- copper: starting a different recipe costs this (plus SWITCH_SCALE of one point's cost)
local SWITCH_SCALE = 0.5
-- Auction-house value of what a recipe makes. The market only takes so many units at about the listed price, and a thinly
-- stocked or spiking price is not a market, so a stretch of crafts is valued like this: the first K units at the AH price
-- (after the cut and a slippage haircut), the rest at the vendor price.
local AH_HAIRCUT = 0.15      -- sellers undercut and the price slips as units are sold
local AH_SELL_DAYS = 7       -- K = a week of the item's sales (from the player's own scans); without sales data, 30% of what is listed
local AH_MIN_LISTED = 4      -- 3 or fewer units listed is not a market
local AH_SPIKE = 25          -- a price on 10 or fewer units that is over this many times the cost to make / vendor price is distrusted
local GREEN_RISK = 2        -- weight of the green-skill risk penalty (see the planner loop)
local MIN_CHANCE = 0.35      -- skill-up chance below which a recipe is a last resort
local INTERMEDIATE_SAVING = 5   -- copper per unit: an intermediate is only crafted when that saves at least this
local CRAFT_EFFORT = 15      -- copper of "effort" per craft, so a nearly free recipe is not spammed
local LINES = { alchemy = 171, blacksmithing = 164, cooking = 185, enchanting = 333, engineering = 202,
                ["first-aid"] = 129, leatherworking = 165, mining = 186, tailoring = 197 }

function FG:LevelProfessionRank(key)
    local line = LINES[key]
    return line and self:SkillRank(line) or nil
end

-- the tools of a recipe as { { id, name }, ... }
function FG.ToolListFromIds(ids)
    local out = {}
    for _, id in ipairs(ids or {}) do out[#out + 1] = { id = id, name = D.names and D.names[id] } end
    return out
end

local function Prepare(key)
    if recsByProf[key] then return recsByProf[key] end
    local out = {}
    for _, r in ipairs(D.leveling and D.leveling[key] or {}) do
        local L, Y, G, Z = r[3], r[5], r[6], r[7]
        if r[2] == "Smelt Copper" then L, Y = 1, math.max(Y, 25) end        -- Wowhead lists it as learned at 25
        -- no learn skill in the data (1) for a recipe that turns yellow late: its real requirement is not known, so it is only
        -- used from its yellow threshold on, never earlier (Smelt Elementium, for one, needs skill 300)
        if L <= 1 and Y > 30 then L = Y end
        Y = math.max(Y, L)
        G = math.max(G, Y)
        Z = math.max(Z, G)
        if Z > Y then
            local rec = {
                sid = r[1], name = r[2], L = L, Y = Y, G = G, Z = Z, product = r[8], yield = r[9] or 1,
                src = r[10], reagents = r[11], key = key, fee = r[12] or 0, cd = (r[13] == 1), feeEst = (r[14] == 1),
                toolList = FG.ToolListFromIds(D.recipeTools and D.recipeTools[r[1]]), cast = D.castTime and D.castTime[r[1]] or nil,
                checked = D.toolChecked and D.toolChecked[r[1]] == 1 or false,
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

-- price of one unit of a material: the cheaper of vendor and AH, where the AH price can be the average price for the whole
-- quantity the route needs (set by LevelPlan from the auction listings, see self.levelAvg)
-- plain = true: the market price only (what the route really costs); otherwise the units the player already owns are priced
-- at what they could be sold for (not free: self.levelOwned[id] = { frac = share of the route's need that is owned, value })
function FG:LevelUnitPrice(id, plain)
    local p, tag = self:ReagentPrice(id)
    local avg = self.levelAvg and self.levelAvg[id]
    if p and avg and tag ~= "vendor" and avg > p then p = avg end
    local own = (not plain) and self.levelOwned and self.levelOwned[id]
    if own then
        if p then p = p * (1 - own.frac) + own.value * own.frac else p = own.value end
    end
    return p, tag
end

-- recipes of one profession that make an item (only ones anybody can learn from a trainer or that are known from the start;
-- no cooldowns) - used to craft intermediate materials (Bolt of Linen Cloth, Cured Light Hide...) instead of buying them
local producersByProf = {}
local function Producers(key)
    local pr = producersByProf[key]
    if pr then return pr end
    pr = {}
    for _, rec in ipairs(Prepare(key)) do
        if rec.src == 1 and not rec.cd and rec.product and rec.product > 0 then
            pr[rec.product] = pr[rec.product] or {}
            table.insert(pr[rec.product], rec)
        end
    end
    producersByProf[key] = pr
    return pr
end

-- cheapest way to get one unit of a material: buy it, or craft it from its own materials (two levels deep at most)
function FG:LevelUnitCost(key, id, depth, rec, plain)
    local buy = self:LevelUnitPrice(id, plain)
    local list = depth <= 2 and Producers(key)[id] or nil
    local craft, made
    if list then
        for _, pr in ipairs(list) do
            if pr ~= rec and pr.L <= rec.Y then
                local c, ok = 0, true
                for _, g in ipairs(pr.reagents) do
                    local u = self:LevelUnitCost(key, g[1], depth + 1, pr, plain)
                    if not u then ok = false break end
                    c = c + u * g[2]
                end
                if ok then
                    c = (c + CRAFT_EFFORT) / pr.yield
                    if not craft or c < craft then craft, made = c, pr end
                end
            end
        end
    end
    if craft and (not buy or craft < buy - INTERMEDIATE_SAVING) then return craft, made end
    return buy
end

-- adds the raw materials for `qty` units of an item to out (crafted intermediates are broken down)
local function Expand(self, key, id, qty, depth, rec, out)
    local _, made = self:LevelUnitCost(key, id, depth, rec)
    if made then
        for _, g in ipairs(made.reagents) do
            Expand(self, key, g[1], qty * g[2] / made.yield, depth + 1, made, out)
        end
    else
        out[id] = (out[id] or 0) + qty
    end
end

-- the trusted auction price of a recipe's product (copper per unit, after the cut and haircut) and how many units the market
-- takes at about that price; nil, 0 when there is no trustworthy market
function FG:LevelMarket(rec, unitCost)
    if rec.mktStamp == self.priceStamp then return rec.mktUnit, rec.mktK end
    rec.mktStamp, rec.mktUnit, rec.mktK = self.priceStamp, nil, 0
    local item = rec.product
    if not item or item <= 0 then return nil, 0 end
    local price = self:GetPrice(item)
    if not price then return nil, 0 end
    local listed = self:ListedQuantity(item)
    if self:PriceTrust(item, unitCost) then return nil, 0 end          -- thin or spiking: not a market (see Core.lua)
    local perDay = self.SoldPerDay and self:SoldPerDay(item)
    local k
    if perDay then k = math.ceil(perDay * AH_SELL_DAYS)
    elseif listed then k = math.floor(listed * 0.3)
    else k = 5 end
    k = math.max(3, k)
    if listed then k = math.min(k, math.max(listed, 5)) end
    rec.mktUnit, rec.mktK = price * (1 - self.AH_CUT) * (1 - AH_HAIRCUT), k
    return rec.mktUnit, k
end

-- what n crafts of a recipe are worth: value, units valued at the AH price, AH price per unit
function FG:LevelSaleValue(rec, n)
    local units = n * (rec.yield or 1)
    local vendor = (rec.product and rec.product > 0) and (self:VendorSellPrice(rec.product, nil) or 0) or 0
    local unit, k = self:LevelMarket(rec, (rec.mcost or rec.cost or 0) / math.max(rec.yield or 1, 1))
    if unit and unit > vendor and k > 0 then
        local atAH = math.min(units, k)
        return atAH * unit + (units - atAH) * vendor, atAH, unit
    end
    return units * vendor, 0, nil
end

-- cost of one craft (copper) from the materials that have a price, and the same net of what a vendor pays for the
-- product. rec.partial is true when some material has no price at all (then the cost is only a lower bound).
-- rec.matList = the raw materials of one craft (intermediates that are cheaper to make than to buy are broken down).
function FG:LevelCraftCost(rec)
    if rec.costStamp == self.priceStamp then return rec.cost, rec.net end
    local cost, unknown, mcost = 0, false, 0
    local raw, order = {}, {}
    for _, g in ipairs(rec.reagents) do
        local u = self:LevelUnitCost(rec.key, g[1], 1, rec)
        if u then cost = cost + u * g[2] else unknown = true end
        local m = self:LevelUnitCost(rec.key, g[1], 1, rec, true)
        if m then mcost = mcost + m * g[2] end
        if raw[g[1]] == nil then order[#order + 1] = g[1] end
        Expand(self, rec.key, g[1], g[2], 1, rec, raw)
    end
    local list = {}
    for id, q in pairs(raw) do list[#list + 1] = { id, q } end
    table.sort(list, function(x, y) return x[1] < y[1] end)
    rec.matList = list
    rec.mcost = mcost
    local salvage = 0
    if rec.product and rec.product > 0 then
        if self.levelAHOn then
            -- (auction mode) what a craft returns on average over the crafts the route is expected to make of this recipe
            local n = (self.levelSaleN and self.levelSaleN[rec.sid]) or 10
            salvage = self:LevelSaleValue(rec, n) / n
        else
            salvage = (self:VendorSellPrice(rec.product, nil) or 0) * rec.yield
        end
    end
    rec.cost, rec.net, rec.partial, rec.costStamp = cost, math.max(0, cost - salvage), unknown, self.priceStamp
    return rec.cost, rec.net
end

-- seconds one craft of a recipe takes: its cast time from the game (at least 1.5 s, as the game makes every craft wait a
-- moment) plus half a second between crafts. Only a tip: the planner does not use it.
function FG:LevelCraftSeconds(rec)
    if rec.secs then return rec.secs end
    if rec.cast then
        rec.secs = math.max(rec.cast, 1.5) + 0.5
        return rec.secs
    end
    local ms
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, rec.sid)
        ms = ok and type(info) == "table" and info.castTime or nil
    end
    if not ms and GetSpellInfo then
        local ok, _, _, _, cast = pcall(GetSpellInfo, rec.sid)
        ms = ok and cast or nil
    end
    local secs = math.max((ms and ms > 0) and ms / 1000 or 0, 1.5) + 0.5
    if ms then rec.secs = secs end            -- (not remembered while the game has not loaded the spell yet)
    return secs
end

function FG.FormatDuration(secs)
    secs = math.floor(secs + 0.5)
    if secs < 90 then return secs .. " s" end
    local mins = math.floor(secs / 60 + 0.5)
    if mins < 60 then return mins .. " min" end
    return string.format("%d h %02d min", math.floor(mins / 60), mins % 60)
end

-- how many of an item the player has (bags, and the bank when it has been opened)
local function OwnedCount(id)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    if GetItemCount then
        local ok, n = pcall(GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

-- what an owned item is worth to its owner: the better of vendor price and AH price after the cut, 15% off so that using
-- it is only a slight favourite over selling it
local function OwnValue(self, id)
    local v = self:VendorSellPrice(id, nil) or 0
    local ah = self:GetPrice(id)
    if ah then v = math.max(v, ah * (1 - self.AH_CUT)) end
    return v * 0.85
end

-- Tools that nobody sells on the Auction House (the Runed enchanting rods) are made: the price of such a tool is what it costs to make
-- from its materials, whichever profession makes the parts, plus the recipe's fee when it is not known yet.
local productIndex
local function ProductRec(id)
    if not productIndex then
        productIndex = {}
        for _, p in ipairs(D.levelingProfs or {}) do
            for _, r in ipairs(Prepare(p[1])) do
                if r.product and r.product > 0 and not r.cd and not productIndex[r.product] then productIndex[r.product] = r end
            end
        end
    end
    return productIndex[id]
end

local function MadeCost(self, id, depth)
    local p = self:ReagentPrice(id)
    if p then return p, nil end
    if depth > 3 then return nil end
    local rec = ProductRec(id)
    if not rec then return nil end
    local cost = 0
    for _, g in ipairs(rec.reagents) do
        local u = MadeCost(self, g[1], depth + 1)
        if not u then return nil end
        cost = cost + u * g[2]
    end
    local fee = (rec.fee > 0 and not (FG.IsRecipeKnown and FG.IsRecipeKnown(rec))) and rec.fee or 0
    return (cost + CRAFT_EFFORT) / (rec.yield or 1) + fee, rec
end

-- what to bring to make a tool: the materials of its recipe, with parts nobody sells (the Copper Rod without an Auction House price)
-- broken down into their own materials: { { id, qty }, ... }
function FG:ToolMaterials(t)
    local raw = {}
    local function add(id, qty, depth)
        if self:ReagentPrice(id) or depth > 3 then raw[id] = (raw[id] or 0) + qty return end
        local rec = ProductRec(id)
        if not rec then raw[id] = (raw[id] or 0) + qty return end
        for _, g in ipairs(rec.reagents) do add(g[1], qty * g[2] / (rec.yield or 1), depth + 1) end
    end
    if t and t.makeRec then
        for _, g in ipairs(t.makeRec.reagents) do add(g[1], g[2], 1) end
    end
    local out = {}
    for id, q in pairs(raw) do out[#out + 1] = { id = id, qty = math.ceil(q - 1e-9) } end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- tools a recipe needs that the player does not carry: { { id, name, price, crafted, how }, ... } (price is nil for a tool we cannot price)
function FG:LevelMissingTools(rec)
    local out = {}
    for _, t in ipairs(rec.toolList or {}) do
        local have = OwnedCount(t.id or t.name) > 0
        for _, alt in ipairs((not have and t.id and D.toolAlt and D.toolAlt[t.id]) or {}) do   -- a better tool does the same job
            if OwnedCount(alt) > 0 then have = true break end
        end
        if not have then
            local price, made = nil, nil
            if t.id then price, made = MadeCost(self, t.id, 1) end
            out[#out + 1] = { id = t.id, name = t.name, price = price, crafted = made ~= nil,
                              how = made and ("Make it: " .. made.name) or nil, makeRec = made }
        end
    end
    return out
end

-- Reading a recipe's tools and cast time from the game itself. The shipped data covers most recipes; for the rest (and as a
-- check on the ones that were inferred) the tooltip of the recipe's spell is read the first time a plan uses it and kept in
-- the saved variables (CapitalismDB.spellInfo).
local scanTip
local function SpellLines(sid)
    local out = {}
    if C_TooltipInfo and C_TooltipInfo.GetSpellByID then
        local ok, data = pcall(C_TooltipInfo.GetSpellByID, sid)
        if ok and type(data) == "table" and data.lines then
            for _, l in ipairs(data.lines) do out[#out + 1] = tostring(l.leftText or "") end
            if #out > 0 then return out end
        end
    end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "CapitalismSpellScanTip", nil, "GameTooltipTemplate")
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    scanTip:ClearLines()
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    if pcall(scanTip.SetSpellByID, scanTip, sid) then
        for i = 1, scanTip:NumLines() do
            local fs = _G["CapitalismSpellScanTipTextLeft" .. i]
            out[#out + 1] = fs and fs:GetText() or ""
        end
    end
    return out
end
FG.SpellLines = SpellLines

local function Clean(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "Tools: Blacksmith Hammer" (one line) or "Tools:" followed by the names (one or more lines, up to "Reagents:")
local function ParseTools(lines)
    local names, collecting = {}, false
    for _, raw in ipairs(lines) do
        local line = Clean(raw)
        local rest = line:match("^[^:]*[Tt]ools?:%s*(.*)$")
        if rest then
            collecting = true
            line = rest
        elseif collecting and (line == "" or line:find("^[^:]+:$") or line:find("^[^:]+:%s")) then
            collecting = false
        end
        if collecting and line ~= "" then
            for name in line:gmatch("[^,]+") do
                name = Clean(name)
                if name ~= "" then names[#names + 1] = name end
            end
        end
    end
    return names
end
FG.ParseTools = ParseTools

local function ApplyInfo(rec, info)
    local list = {}
    for _, name in ipairs(info.t or {}) do
        local id = D.toolIds and D.toolIds[name:lower()] or nil
        list[#list + 1] = { id = id, name = name }
    end
    rec.toolList = list
    if info.c and info.c > 0 then rec.cast, rec.secs = info.c, nil end
    rec.checked = true
end

-- applies what was read earlier, or reads the tooltip now; true when it changed what the plan shows
function FG:LevelReadSpell(rec)
    if rec.checked then return false end
    self.db.spellInfo = self.db.spellInfo or {}
    local info = self.db.spellInfo[rec.sid]
    if not info then
        rec.reads = (rec.reads or 0) + 1
        if rec.reads > 3 then rec.checked = true return false end
        if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, rec.sid) end
        local lines = SpellLines(rec.sid)
        if #lines == 0 then return false end
        local name = Clean(lines[1])
        if name == "" or name == "Retrieving item information" then return false end
        local cast
        local text = table.concat(lines, "\n")
        local n, unit = text:match("([%d%.]+) (%a+) cast")
        if n then cast = tonumber(n) * ((unit and unit:lower():find("^min")) and 60 or 1) end
        info = { t = ParseTools(lines), c = cast }
        self.db.spellInfo[rec.sid] = info
    end
    local before = #(rec.toolList or {})
    local old = {}
    for _, t in ipairs(rec.toolList or {}) do old[#old + 1] = t.name or tostring(t.id) end
    ApplyInfo(rec, info)
    local new = {}
    for _, t in ipairs(rec.toolList) do new[#new + 1] = t.name or tostring(t.id) end
    table.sort(old); table.sort(new)
    return table.concat(old, ",") ~= table.concat(new, ",") or before ~= #rec.toolList
end

-- is the recipe already known to the player?
local function KnownRecipe(rec)
    local ok, known = pcall(function()
        return (IsPlayerSpell and IsPlayerSpell(rec.sid)) or (IsSpellKnown and IsSpellKnown(rec.sid))
    end)
    return ok and known and true or false
end

-- the best recipe for each skill point from..to-1, then grouped into steps
FG.IsRecipeKnown = KnownRecipe

function FG:LevelSolve(key, from, to, opts)
    opts = opts or {}
    from = math.max(1, math.floor(from or 1))
    to = math.min(300, math.floor(to or 300))
    local recs = Prepare(key)
    -- prices are re-read at most once a minute, and whenever the scan or the price source changes
    self.priceStamp = tostring(self.db.scanTime or 0) .. "|" .. (self.db.source or "") .. "|" .. math.floor(GetTime() / 60) .. "|" .. (self.levelRound or 0)
    local usable, partial = {}, {}
    for _, rec in ipairs(recs) do
        local ok = rec.src == 1 or (rec.src == 2 and opts.vendor) or (rec.src == 3 and opts.drops)
        if ok then
            self:LevelCraftCost(rec)
            rec.learnFee = (rec.fee > 0 and not KnownRecipe(rec)) and rec.fee or 0
            -- a tool the player does not have is bought with the first recipe that needs it
            for _, t in ipairs(self:LevelMissingTools(rec)) do rec.learnFee = rec.learnFee + (t.price or 0) end
            if rec.partial then partial[#partial + 1] = rec else usable[#usable + 1] = rec end
        end
    end

    -- 1. Which recipe for each skill point. A shortest-path search over (skill, recipe): the cost of a point is the expected
    --    cost of that recipe at that skill, and STARTING a different recipe costs a toll (SWITCH_COST), so the route
    --    keeps to a few long stretches instead of hopping between near-identical recipes.
    local INF = math.huge
    local tiers = { { usable, MIN_CHANCE }, { partial, MIN_CHANCE }, { usable, 0 }, { partial, 0 } }
    local choice, chanceAt = {}, {}
    local backs, prevList, prevCost, segFrom = {}, {}, {}, nil

    local function Flush(last)                       -- walk the winning path of the finished segment back
        if not segFrom then return end
        local rec, bestCost = nil, INF
        for _, e in ipairs(prevList) do
            if e.cost < bestCost then rec, bestCost = e.rec, e.cost end
        end
        for lvl = last, segFrom, -1 do
            choice[lvl] = rec
            rec = backs[lvl][rec]
        end
        backs, prevList, prevCost, segFrom = {}, {}, {}, nil
    end

    for s = from, to - 1 do
        -- recipes whose materials all have a price come first; the others only fill levels nothing else covers.
        -- A recipe is only a first choice while it still raises the skill reasonably often.
        local cands
        for _, t in ipairs(tiers) do
            local list, floor = t[1], t[2]
            local found = {}
            for _, rec in ipairs(list) do
                local ch = FG.LevelChance(rec, s)
                if ch >= floor and ch > 0 and not (rec.cd and ch < 1) then
                    local key2 = (rec.net + CRAFT_EFFORT) / ch
                    if ch < 1 then
                        -- yellow recipes cost a little extra; green ones also carry a penalty that grows as the chance of a
                        -- skill-up falls (a bad run needs many more crafts): tested on real prices, it halves the green
                        -- points of a route and cuts the extra crafts of a bad run by about two thirds for ~0-3% more gold
                        local pen = YELLOW_PENALTY
                        if s >= rec.G then pen = pen + GREEN_RISK * math.sqrt(1 - ch) end
                        key2 = key2 * pen
                    end
                    key2 = key2 + (1 - ch) * 0.001           -- ties: prefer the surer recipe
                    found[#found + 1] = { rec = rec, ch = ch, key = key2 }
                end
            end
            if #found > 0 then cands = found break end
        end
        if not cands then
            Flush(s - 1)                                     -- a level nothing covers ends the segment
        else
            if not segFrom then segFrom = s end
            local minKey = INF
            for _, c in ipairs(cands) do minKey = math.min(minKey, c.key) end
            local toll = SWITCH_COST + SWITCH_SCALE * minKey
            local bestPrev, bestRec, bestPrev2, bestRec2 = INF, nil, INF, nil
            for _, e in ipairs(prevList) do
                if e.cost < bestPrev then
                    bestPrev2, bestRec2 = bestPrev, bestRec
                    bestPrev, bestRec = e.cost, e.rec
                elseif e.cost < bestPrev2 then
                    bestPrev2, bestRec2 = e.cost, e.rec
                end
            end
            local starting = (#prevList == 0)
            local nextList, nextCost, back = {}, {}, {}
            for _, c in ipairs(cands) do
                local stay = (not c.rec.cd) and prevCost[c.rec] or nil    -- a cooldown recipe is used for one point only
                local fee = c.rec.learnFee or 0                            -- learning a recipe is paid when it is first used
                local base, baseRec = bestPrev, bestRec
                if baseRec == c.rec and bestPrev2 < INF then base, baseRec = bestPrev2, bestRec2 end
                local cost, from2
                if starting then
                    cost, from2 = c.key + fee, false
                elseif stay and stay <= base + toll + fee then
                    cost, from2 = stay + c.key, c.rec
                else
                    cost, from2 = base + toll + fee + c.key, baseRec
                end
                nextList[#nextList + 1] = { rec = c.rec, cost = cost }
                nextCost[c.rec] = cost
                back[c.rec] = from2
                chanceAt[s] = chanceAt[s] or {}
                chanceAt[s][c.rec] = c.ch
            end
            backs[s] = back
            prevList, prevCost = nextList, nextCost
        end
    end
    Flush(to - 1)

    -- 2. Group the chosen recipes into steps (one step per stretch of the same recipe)
    local steps, gaps = {}, {}
    local cur
    local paid = {}
    local toolSeen = {}
    for s = from, to - 1 do
        local best = choice[s]
        local bestChance = best and chanceAt[s][best]
        if best then
            if cur and cur.rec == best then
                cur.s1 = s + 1
                cur.expected = cur.expected + 1 / bestChance
                cur.cost = cur.cost + best.mcost / bestChance
                cur.chance1 = bestChance
            else
                local learn = best.fee > 0 and not KnownRecipe(best) and best.fee or 0
                cur = { rec = best, s0 = s, s1 = s + 1, expected = 1 / bestChance, cost = best.mcost / bestChance,
                        chance0 = bestChance, chance1 = bestChance, fee = paid[best] and 0 or learn, feeEst = best.feeEst,
                        tools = {}, toolCost = 0 }
                for _, t in ipairs(self:LevelMissingTools(best)) do
                    local tkey = t.id or t.name
                    if not toolSeen[tkey] then
                        toolSeen[tkey] = true
                        cur.tools[#cur.tools + 1] = t
                        cur.toolCost = cur.toolCost + (t.price or 0)
                    end
                end
                paid[best] = true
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

    -- recipes of this plan that were not read from Wowhead: read their tooltips in the game; if that changes a recipe's tools,
    -- the plan is made again once (the tool cost is part of it)
    if not self.levelReading then
        local changed = false
        for _, st in ipairs(steps) do
            if not st.gap and self:LevelReadSpell(st.rec) then changed = true end
        end
        if changed then
            self.levelReading = true
            local again = self:LevelSolve(key, from, to, opts)
            self.levelReading = false
            return again
        end
    end
    local total, crafts, vendorTotal, ahTotal, feeTotal, secsTotal, toolTotal = 0, 0, 0, 0, 0, 0, 0
    for _, st in ipairs(steps) do
        if not st.gap then
            st.crafts = math.ceil(st.expected - 1e-9)
            st.partial = st.rec.partial
            st.color0 = FG.LevelColor(st.rec, st.s0)
            st.color1 = FG.LevelColor(st.rec, st.s1 - 1)
            total = total + st.cost + (st.fee or 0) + (st.toolCost or 0)
            toolTotal = toolTotal + (st.toolCost or 0)
            st.seconds = st.crafts * self:LevelCraftSeconds(st.rec)
            secsTotal = secsTotal + st.seconds
            feeTotal = feeTotal + (st.fee or 0)
            crafts = crafts + st.crafts
            -- what the finished items sell for: to a vendor, or on the Auction House after the cut
            -- (items without an Auction House price are counted at their vendor price)
            local rec = st.rec
            local made = st.expected * rec.yield
            local v = 0
            if rec.product and rec.product > 0 then
                v = (self:VendorSellPrice(rec.product, nil) or 0) * made
            end
            local val, atAH, unit = self:LevelSaleValue(rec, st.expected)
            st.vendorValue = v
            st.ahValue = val                                  -- depth-aware: the market takes only so many units at its price
            st.ahUnits, st.ahUnit = atAH, unit
            vendorTotal = vendorTotal + st.vendorValue
            ahTotal = ahTotal + st.ahValue
        end
    end
    return { steps = steps, gaps = gaps, total = total, crafts = crafts, from = from, to = to,
             vendorValue = vendorTotal, ahValue = ahTotal, fees = feeTotal, seconds = secsTotal, toolCost = toolTotal }
end

-- materials of one step (or of the whole plan when step is nil): { {id, qty}, ... }
function FG:LevelMaterials(plan, step)
    local need, order = {}, {}
    local function add(st)
        if st.gap then return end
        for _, t in ipairs(st.tools or {}) do               -- a missing tool is one more thing to buy
            if t.id and not need[t.id] then need[t.id] = 1; order[#order + 1] = t.id end
        end
        for _, g in ipairs(st.rec.matList or st.rec.reagents) do
            if not need[g[1]] then need[g[1]] = 0; order[#order + 1] = g[1] end
            need[g[1]] = need[g[1]] + math.ceil(g[2] * st.crafts - 1e-9)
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

-- Prices that depend on the route itself: buying a lot of one material pushes the auction price up (listings are walked
-- cheapest first), and units the player already owns are not bought. The first pass plans with the lowest price of every
-- material; then the route's total need of each material is priced that way and the plan is made again - twice at most.
function FG:LevelPlan(key, from, to, opts)
    self.levelAvg, self.levelOwned, self.levelRound = nil, nil, 0
    local plan = self:LevelSolve(key, from, to, opts)
    for round = 1, 2 do
        local avg, own, any = {}, {}, false
        for _, m in ipairs(self:LevelMaterials(plan, nil)) do
            local a = self.LadderAverage and self:LadderAverage(m.id, m.qty)
            if a then avg[m.id], any = a, true end
            local have = OwnedCount(m.id)
            if have > 0 and m.qty > 0 then
                own[m.id], any = { frac = math.min(have, m.qty) / m.qty, value = OwnValue(self, m.id) }, true
            end
        end
        if not any then break end
        self.levelAvg, self.levelOwned, self.levelRound = avg, own, round
        plan = self:LevelSolve(key, from, to, opts)
    end
    if opts and opts.ah then
        -- Auction-aware route (optional). The plan is made again with recipes valued at what their products really bring
        -- (see LevelSaleValue), using the crafts the previous plan makes of each recipe; a few rounds, averaging the crafts
        -- so the route does not swing between two recipes. The route with the lowest cost after selling wins, and that includes
        -- the ordinary vendor-valued route, so this never ends worse than not using it.
        local function Net(pl) return pl.total - pl.ahValue end
        local best, bestNet = plan, Net(plan)
        self.levelAHOn, self.levelSaleN = true, {}
        for round = 1, 3 do
            for _, st in ipairs(plan.steps) do
                if not st.gap then
                    local sid = st.rec.sid
                    local prev = self.levelSaleN[sid]
                    self.levelSaleN[sid] = prev and (prev + st.expected) / 2 or st.expected
                end
            end
            self.levelRound = 10 + round
            plan = self:LevelSolve(key, from, to, opts)
            local net = Net(plan)
            if net < bestNet - 1e-6 then best, bestNet = plan, net end
        end
        self.levelAHOn, self.levelSaleN = false, nil
        plan = best
    end
    self.levelOwned = nil
    return plan
end

---------------------------------------------------------------------------
-- Capitalism!: gathering professions (Mining, Herbalism) are levelled by gathering, not by crafting. This plans such a route:
-- which node to gather at each skill level, where, and when to go to the trainer.
--
-- A node (Copper Vein, Peacebloom...) has a skill requirement R and gives a skill-up with the same odds model as a recipe:
--     always while skill < R + 25 (orange), then falling through yellow (R + 25) and green (R + 50) to nothing at R + 100 (gray).
-- Several nodes qualify at most skill levels, so the choice is by effort: the expected number of nodes per skill point
-- (1 / chance) times how hard the node is to find. The data has how many of each node were seen (Data_Gathering.lua), and
-- effort grows as (rarest / this node) ^ 0.35, so a node that is on every hillside beats a rare one with a slightly better chance.
-- Trainer steps come at the skill caps of the ranks (75, 150, 225): that is where gathering stops until the next rank is learned.

local KINDS = {
    mining = { name = "Mining", data = "ores", line = 186, noun = "node", skip = { "Amber" } },
    herbalism = { name = "Herbalism", data = "herbs", line = 182, noun = "plant", skip = {} },
    skinning = { name = "Skinning", data = "mobs", line = 393, noun = "skin", skip = {}, mobs = true },
}
-- leather and hides: what a skinned beast gives (the data lists other drops of the same mobs)
local SKIN_ITEMS = { [783] = true, [2318] = true, [2319] = true, [4232] = true, [4234] = true, [4235] = true, [4304] = true,
                     [8169] = true, [8170] = true, [8171] = true, [15407] = true, [15408] = true, [15409] = true, [15410] = true,
                     [15412] = true, [15414] = true, [15415] = true, [15416] = true, [15417] = true, [15419] = true, [15422] = true,
                     [15423] = true, [17012] = true, [15564] = true, [8165] = true, [8167] = true, [8154] = true, [8172] = true }
FG.GatherKinds = KINDS

-- Which faction a zone belongs to (area ids): the other faction's home zones and cities are hostile ground, so they are not used for
-- a route. Everything not listed (the Barrens, Ashenvale, Hillsbrad, Stranglethorn...) can be used by both.
local ZONE_FACTION = {
    [12] = "A", [1] = "A", [141] = "A", [40] = "A", [38] = "A", [44] = "A", [10] = "A", [11] = "A", [148] = "A",
    [1519] = "A", [1537] = "A", [1657] = "A",
    [14] = "H", [215] = "H", [85] = "H", [130] = "H", [17] = "H", [1637] = "H", [1638] = "H", [1497] = "H",   -- 17: the Barrens
}
-- where each race starts (the zone of its first levels): used for the early examples of a route
local RACE_START = { Human = 12, Dwarf = 1, Gnome = 1, NightElf = 141, Orc = 14, Troll = 14, Tauren = 215, Scourge = 85, Undead = 85,
                    Skyborne = 16593 }          -- Skyborne: neutral, starts on Zephras Isle
FG.ZoneFactionTable = ZONE_FACTION

-- the level range of a zone { lowest, highest } (area ids): a zone that is too high for the skill you have is not chosen while a
-- lower one has the same node. The comfortable zone level for a skill is about skill / 4 (skill 125: level 31, 225: level 56).
-- Zones not listed are not judged.
local ZONE_LEVEL = {
    [12] = { 1, 10 }, [1] = { 1, 10 }, [141] = { 1, 10 }, [14] = { 1, 10 }, [215] = { 1, 10 }, [85] = { 1, 10 },
    [40] = { 10, 20 }, [38] = { 10, 20 }, [148] = { 10, 20 }, [130] = { 10, 20 }, [17] = { 10, 25 }, [44] = { 15, 25 },
    [10] = { 18, 30 }, [11] = { 20, 30 }, [331] = { 18, 30 }, [406] = { 15, 27 }, [267] = { 20, 30 }, [400] = { 25, 35 },
    [45] = { 30, 40 }, [405] = { 30, 40 }, [33] = { 30, 45 }, [3] = { 35, 45 }, [8] = { 35, 45 }, [15] = { 35, 45 },
    [16591] = { 40, 50 },                                              -- Riverglades
    [357] = { 40, 50 }, [440] = { 40, 50 }, [47] = { 40, 50 }, [51] = { 43, 50 }, [4] = { 45, 55 }, [16] = { 45, 55 },
    [490] = { 48, 55 }, [361] = { 48, 55 }, [46] = { 50, 58 }, [28] = { 51, 58 }, [139] = { 53, 60 }, [618] = { 53, 60 },
    [1377] = { 55, 60 },
}
FG.ZoneLevelTable = ZONE_LEVEL
-- is this zone worth farming for this node? A zone with only a few spawns next to the main zone is not (23 dire wolves in Elwynn Forest
-- against 220 in Duskwood): fewer than a fifth of the best zone's spawns, and under 100 in all. Nothing is known about a node without
-- spawn data, so it counts.
local function Dense(n, z)
    local spawns = D.nodeSpawns and D.nodeSpawns[n.name]
    local sp = spawns and spawns[z]
    if not sp then return spawns == nil end
    local most = 0
    for _, e in pairs(spawns) do if e[1] > most then most = e[1] end end
    return sp[1] >= 100 or sp[1] >= most * 0.2
end

local function ZonePenalty(zones, skill)
    local comfy = skill / 4
    local best
    for _, z in ipairs(zones) do
        local zl = ZONE_LEVEL[z]
        local pen = zl and math.max(0, zl[1] - comfy) or 0
        if not best or pen < best then best = pen end
    end
    return best or 0
end

-- races and their faction, for trying the routes of another race (/cap simall); the real race and faction are used otherwise
local RACE_FACTION = { Human = 1, Dwarf = 1, Gnome = 1, NightElf = 1, Orc = 2, Troll = 2, Tauren = 2, Scourge = 2, Undead = 2,
                       SkyborneAlliance = 1, SkyborneHorde = 2 }      -- (a Skyborne player picks a faction; these two are for /cap simall)
local NEUTRAL_START = 16593        -- Zephras Isle: the start zone of a race this addon does not know (both factions can be there)

function FG:EffectiveFaction()
    if self.testRace then return RACE_FACTION[self.testRace] end
    return self:PlayerFaction()
end

function FG:StartZone()
    local raceFile = self.testRace
    if not raceFile then
        if not UnitRace then return nil end
        local _, r = UnitRace("player")
        raceFile = r
    end
    if not raceFile then return nil end
    if raceFile:lower():find("skyborne", 1, true) then return NEUTRAL_START end      -- High Order and Windshaper Skyborne
    return RACE_START[raceFile] or RACE_START[(raceFile:gsub("^%l", string.upper))] or NEUTRAL_START
end

-- the continent of a zone (for "near the start zone"), cached
local zoneContinent = {}
local function ZoneContinent(self, z)
    local c = zoneContinent[z]
    if c == nil then
        c = false
        local map = self.MapIDForZone and self:MapIDForZone(z)
        if map and self.ContinentOf then c = self.ContinentOf(map) or false end
        zoneContinent[z] = c
    end
    return c or nil
end

-- the zones of a node this player can use: not the other faction's home zones
local function UsableZones(self, zones)
    local f = self:EffectiveFaction()
    if not f then return zones end
    local mine = (f == 1) and "A" or "H"
    local out = {}
    for _, z in ipairs(zones or {}) do
        local owner = ZONE_FACTION[z]
        if not owner or owner == mine then out[#out + 1] = z end
    end
    return out
end
FG.GatherUsableZones = UsableZones
local RANK_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local EFFORT_POWER = 0.35

function FG.IsGatherKey(key) return KINDS[key] ~= nil end

-- skill and the highest skill the player's rank allows (75, 150...), or nil when the profession is not learned
function FG:GatherRank(key)
    local k = KINDS[key]
    if not (k and GetProfessions and GetProfessionInfo) then return nil end
    local ok, a, b, c, d, e = pcall(GetProfessions)
    if not ok then return nil end
    for _, idx in pairs({ a, b, c, d, e }) do
        if idx then
            local _, _, rank, maxRank, _, _, line = GetProfessionInfo(idx)
            if line == k.line then return rank or 0, maxRank or 75 end
        end
    end
    return nil
end

-- node list of one kind: { name, req, sample, zones, item, rate }
local cache = {}
-- skinning: one "node" per kind of beast. The skill needed to skin a beast depends on its level (FG.SkinSkillFor)
local function MobNodes(k)
    local list = {}
    for _, m in ipairs(D[k.data] or {}) do
        local name, minL, maxL, zones, class, sample, drops = m[1], m[2], m[3], m[4], m[5], m[6], m[7]
        local dungeon = false
        for _, z in ipairs(zones) do if D.instances and D.instances[z] then dungeon = true end end
        if class == 0 and not dungeon and #zones > 0 and sample >= 30 then
            local item, rate
            for _, d in ipairs(drops) do
                if SKIN_ITEMS[d[1]] and (not rate or d[2] > rate) then item, rate = d[1], d[2] end
            end
            local lvl = math.floor((minL + maxL) / 2 + 0.5)
            local req = FG.SkinSkillFor(lvl)
            if item and rate >= 0.1 and req <= 300 then
                local seen, zs = {}, {}
                for _, z in ipairs(zones) do if not seen[z] and #zs < 4 then seen[z] = true; zs[#zs + 1] = z end end
                list[#list + 1] = { name = name, req = req, sample = sample, zones = zs, item = item, rate = rate, lvl = lvl,
                                    levels = minL == maxL and tostring(minL) or (minL .. "-" .. maxL), rows = {} }
            end
        end
    end
    -- beasts of level 17 and under (Data_Spawns.lua): the market data has none of them
    local haveLow = false
    for _, m in ipairs(D.mobsLow or {}) do
        local name, minL, maxL, zones, sample = m[1], m[2], m[3], m[4], m[5]
        local dungeon = false
        for _, z in ipairs(zones) do if D.instances and D.instances[z] then dungeon = true end end
        if not dungeon and #zones > 0 and sample >= 30 then
            local lvl = math.floor((minL + maxL) / 2 + 0.5)
            list[#list + 1] = { name = name, req = FG.SkinSkillFor(lvl), sample = sample, zones = zones, item = 2318, rate = 0.5, lvl = lvl,
                                levels = minL == maxL and tostring(minL) or (minL .. "-" .. maxL), rows = {} }
            haveLow = true
        end
    end
    -- without that data the skill points below 80 are "any beast of that level", near you
    if k.name == "Skinning" and not haveLow then
        local function Generic(lvl, label)
            list[#list + 1] = { name = "Any beast, level " .. label, req = FG.SkinSkillFor(lvl), sample = 0, zones = {}, item = 2318, rate = 0.65,
                                levels = label, generic = true, rows = {} }
        end
        Generic(10, "1-10")
        for lvl = 11, 17 do Generic(lvl, tostring(lvl)) end
    end
    return list
end

-- every zone with spawn data (Data_Spawns.lua) is a zone where the node can be found, most spawns first, after the zones the loot
-- data names: the loot data only keeps the top three, and a start zone is often not among them
local function AddSpawnZones(list)
    for _, n in ipairs(list) do
        local spawns = D.nodeSpawns and D.nodeSpawns[n.name]
        if spawns then
            local zs = {}
            for z, sp in pairs(spawns) do zs[#zs + 1] = { z, sp[1] } end
            table.sort(zs, function(a, b) return a[2] > b[2] end)
            local seen = {}
            for _, z in ipairs(n.zones) do seen[z] = true end
            for _, e in ipairs(zs) do
                if not seen[e[1]] and #n.zones < 14 then n.zones[#n.zones + 1] = e[1]; seen[e[1]] = true end
            end
        end
    end
end

local function Nodes(key)
    if cache[key] then return cache[key] end
    local k = KINDS[key]
    if k.mobs then
        local list = MobNodes(k)
        AddSpawnZones(list)
        local maxSample = 1
        for _, n in ipairs(list) do maxSample = math.max(maxSample, n.sample) end
        for _, n in ipairs(list) do
            n.weight = n.generic and 3.5 or (maxSample / math.max(n.sample, 1)) ^ EFFORT_POWER     -- real beasts win where there are any
        end
        table.sort(list, function(a, b) return a.req < b.req end)
        cache[key] = list
        return list
    end
    local byName, list = {}, {}
    for _, entry in ipairs(D[k.data] or {}) do
        local item = entry[1]
        for _, n in ipairs(entry[2]) do
            local name, req, zones, rate, sample = n[1], n[2], n[3], n[4], n[5]
            local skip = false
            for _, bad in ipairs(k.skip) do if name:find(bad, 1, true) then skip = true end end
            if rate >= 0.5 and req <= 300 and not skip then
                local id = name .. ":" .. req
                local node = byName[id]
                if not node then
                    node = { name = name, req = req, sample = 0, zones = {}, item = item, rate = rate, rows = {} }
                    byName[id] = node
                    list[#list + 1] = node
                end
                node.sample = node.sample + sample
                node.rows[#node.rows + 1] = { zones = zones, sample = sample }
            end
        end
    end
    local maxSample = 1
    for _, n in ipairs(list) do
        table.sort(n.rows, function(a, b) return a.sample > b.sample end)
        local seen = {}
        for _, r in ipairs(n.rows) do
            for _, z in ipairs(r.zones) do
                if not seen[z] and #n.zones < 4 then seen[z] = true; n.zones[#n.zones + 1] = z end
            end
        end
        maxSample = math.max(maxSample, n.sample)
    end
    for _, n in ipairs(list) do n.weight = (maxSample / math.max(n.sample, 1)) ^ EFFORT_POWER end
    AddSpawnZones(list)
    table.sort(list, function(a, b) return a.req < b.req end)
    cache[key] = list
    return list
end

-- chance that a gather at skill s raises the skill
function FG.GatherChance(node, s)
    local R = node.req
    if s < R then return 0 end
    if s < R + 25 then return 1 end
    if s >= R + 100 then return 0 end
    return (R + 100 - s) / 75
end

function FG.GatherColor(node, s)
    local R = node.req
    if s < R + 25 then return "orange" elseif s < R + 50 then return "yellow" elseif s < R + 100 then return "green" end
    return "gray"
end

local function OrePrice(self, id)
    local p = self.ReagentPrice and self:ReagentPrice(id)
    return p
end

-- the plan from skill `from` up to `to`: { steps = { gather and train steps }, from, to, nodes, value, fees }
-- the zones of a step, nearest first: the race's start zone, then your own faction's zones on the start zone's continent, then the
-- rest of that continent, then your faction's zones elsewhere, then the rest (stable: the original order breaks ties)
local function StartFirst(self, zones, startZone, skill, node)
    if not startZone then return zones end
    local f = self:EffectiveFaction()
    local mine = f and ((f == 1) and "A" or "H") or nil
    local cont = ZoneContinent(self, startZone)
    local scored = {}
    for i, z in ipairs(zones) do
        local owner = ZONE_FACTION[z]
        local same = cont and ZoneContinent(self, z) == cont
        local score
        if node and not Dense(node, z) then score = 9                         -- too few spawns to farm: last
        elseif z == startZone then score = 0
        elseif same and owner and owner == mine then score = 1
        elseif same then score = 2
        elseif owner and owner == mine then score = 3
        else score = 4 end
        local zl = ZONE_LEVEL[z]
        scored[#scored + 1] = { z, score, i, (zl and skill) and math.max(0, zl[1] - skill / 4) or 0 }
    end
    table.sort(scored, function(a, b)
        if a[2] ~= b[2] then return a[2] < b[2] end
        if a[4] ~= b[4] then return a[4] < b[4] end
        return a[3] < b[3]
    end)
    local out = {}
    for _, e in ipairs(scored) do out[#out + 1] = e[1] end
    return out
end

-- opts.scratch: plan as for a new character (learn the profession, every trainer step), whatever the player has now
-- opts.fitLevel: only beasts the character level can handle (skinning), for the route banner
function FG:GatherPlan(key, from, to, opts)
    opts = opts or {}
    local k = KINDS[key]
    local nodes = Nodes(key)
    from = math.max(1, math.floor(from or 1))
    to = math.min(300, math.floor(to or 300))
    local rank, maxRank = self:GatherRank(key)
    local steps, cur = {}, nil

    -- the trainer steps: learning the profession first, then the next rank at each cap the route reaches
    local training = D.training and D.training[k.name] or {}
    local function TrainStep(rankIndex, atSkill)
        local rk = training[rankIndex]
        if not rk then return nil end
        local t = self:TrainerFor(k.name, rk[2], (opts.scratch or not rank) and self:StartZone() or nil)
        local sp = t and self:NPCSpots(t.id)[1]
        return { train = true, rank = rankIndex, rankName = RANK_NAMES[rankIndex] or ("Rank " .. rankIndex), cost = rk[4], minSkill = rk[2],
                 minLevel = rk[3], at = atSkill, trainer = t, zone = sp and sp.zone, s0 = atSkill, s1 = atSkill }
    end
    if (not rank or opts.scratch) and from <= 1 then
        local st = TrainStep(1, 1)
        if st then st.learn = true; steps[#steps + 1] = st end
    end

    local caps = { 75, 150, 225 }
    local function MaybeTrain(s)
        for i, cap in ipairs(caps) do
            if s == cap and (opts.scratch or not (maxRank and maxRank > cap)) then
                local st = TrainStep(i + 1, cap)
                if st then steps[#steps + 1] = st; cur = nil end
            end
        end
    end

    local faction = self:EffectiveFaction() or 0
    local startZone = self:StartZone()
    local startCont = startZone and ZoneContinent(self, startZone) or nil
    local myLevel = (opts.fitLevel and rank and UnitLevel and UnitLevel("player")) or nil     -- a learned profession: only beasts you can kill
    for s = from, to - 1 do
        MaybeTrain(s)
        local best, bestKey, bestCh
        local green, greenKey, greenCh                           -- green nodes: a last resort, only when nothing orange or yellow fits
        for _, n in ipairs(nodes) do
            local ch = FG.GatherChance(n, s)
            if n.usable == nil or n.usableFor ~= faction then
                n.usableFor = faction
                n.usableZones = n.generic and n.zones or UsableZones(self, n.zones)
                n.usable = n.generic or #n.usableZones > 0
            end
            if not n.usable then ch = 0 end
            local fits = true
            if k.mobs and myLevel and n.req > FG.SkinSkillFor(myLevel + 3) then fits = false end
            if ch > 0 and fits then
                -- gathering is free (crafting costs gold), so a yellow node is as good as an orange one: the choice only starts to
                -- mind when the node turns green. The estimate of how many gathers it takes still uses the real chance.
                local pch = (s < n.req + 50) and 1 or ch
                local key2 = n.weight / pch
                -- The zone where this race starts: people begin gathering there, so in the early levels it comes first by a wide margin
                -- (the plants, veins and beasts are right at the start), and later only by a little.
                if startZone and not n.generic then
                    local inStart = false
                    for _, z in ipairs(n.usableZones) do
                        if z == startZone and Dense(n, z) then key2 = key2 * (s < 100 and 0.3 or 0.8); inStart = true break end
                    end
                    -- not in the start zone itself (Teldrassil has no ore): somewhere else on the same continent is still near
                    if not inStart and startCont and s < 100 then
                        for _, z in ipairs(n.usableZones) do
                            if ZoneContinent(self, z) == startCont and Dense(n, z) then key2 = key2 * 0.6 break end
                        end
                    end
                end
                -- a zone far above the level that goes with this skill is a poor place to gather (Riverglades, level 40, at skill 125)
                local zpen = ZonePenalty(n.usableZones, s)
                if zpen > 0 and not n.generic then key2 = key2 * (1 + zpen * 0.15) end
                -- early on, stay with beasts a new character can kill: the "comfortable" level grows with the skill
                if k.mobs and n.lvl and s < 100 then
                    local comfy = 5 + s / 5
                    if n.lvl > comfy then key2 = key2 * (1 + (n.lvl - comfy) * 0.6) end
                end
                if s < n.req + 50 then
                    if not best or key2 < bestKey then best, bestKey, bestCh = n, key2, ch end
                elseif not green or key2 < greenKey then
                    green, greenKey, greenCh = n, key2, ch
                end
            end
        end
        if not best then best, bestCh = green, greenCh end
        -- stay with the node you are on while it is orange or yellow, up to the next skill cap (75, 150, 225): people quest
        -- while they gather, and a cap is where a trainer visit and a new start come anyway
        if cur and cur.node and cur.node ~= best and not (s == 75 or s == 150 or s == 225) then
            local stay = cur.node
            local chS = FG.GatherChance(stay, s)
            local fitsS = not (k.mobs and myLevel and stay.req > FG.SkinSkillFor(myLevel + 3))
            if chS > 0 and s < stay.req + 50 and stay.usable and fitsS then best, bestCh = stay, chS end
        end
        if best then
            if cur and cur.node == best then
                cur.s1 = s + 1
                cur.expected = cur.expected + 1 / bestCh
            else
                cur = { node = best, s0 = s, s1 = s + 1, expected = 1 / bestCh, zones = StartFirst(self, best.usableZones, startZone, s, best) }
                steps[#steps + 1] = cur
            end
        else
            cur = nil
            local last = steps[#steps]
            if last and last.gap then last.s1 = s + 1 else steps[#steps + 1] = { gap = true, s0 = s, s1 = s + 1 } end
        end
    end

    -- A short step is not worth a trip to another zone (one skinning level in Riverglades, then all the way back): the step before or
    -- after it takes those skill points instead, even if it is a little worse there. Only when neither node can give a skill-up on
    -- those levels does the short step stay.
    local function Covers(node, s0, s1)
        for lvl = s0, s1 - 1 do
            if FG.GatherChance(node, lvl) <= 0 then return false end
        end
        return true
    end
    local MIN_SPAN, MIN_GATHERS = 12, 8
    local merged = true
    while merged do
        merged = false
        for i, st in ipairs(steps) do
            if st.node and #steps > 1 and ((st.s1 - st.s0) < MIN_SPAN or st.expected < MIN_GATHERS) then
                local prev, nxt = steps[i - 1], steps[i + 1]
                if prev and prev.node and Covers(prev.node, st.s0, st.s1) then
                    prev.s1 = st.s1
                    table.remove(steps, i)
                    merged = true
                    break
                elseif nxt and nxt.node and Covers(nxt.node, st.s0, st.s1) then
                    nxt.s0 = st.s0
                    table.remove(steps, i)
                    merged = true
                    break
                end
            end
        end
    end
    for _, st in ipairs(steps) do                        -- the gathers of a step: one per skill point, divided by the chance of a skill-up
        if st.node then
            local exp = 0
            for lvl = st.s0, st.s1 - 1 do exp = exp + 1 / math.max(FG.GatherChance(st.node, lvl), 0.01) end
            st.expected = exp
        end
    end
    local total, value, fees = 0, 0, 0
    for _, st in ipairs(steps) do
        if st.train then
            fees = fees + (st.cost or 0)
        elseif st.node then
            st.count = math.ceil(st.expected - 1e-9)
            st.color0, st.color1 = FG.GatherColor(st.node, st.s0), FG.GatherColor(st.node, st.s1 - 1)
            st.chance0, st.chance1 = FG.GatherChance(st.node, st.s0), FG.GatherChance(st.node, st.s1 - 1)
            st.ore = st.expected * st.node.rate
            local price = OrePrice(self, st.node.item)
            st.value = price and st.ore * price or nil
            total = total + st.count
            value = value + (st.value or 0)
        end
    end
    return { steps = steps, from = from, to = to, nodes = total, value = value, fees = fees, kind = key }
end

---------------------------------------------------------------------------
-- The nearest vendor that sells an item, for the player's faction (Data_Spawns.lua: vendorSellers)
---------------------------------------------------------------------------
-- vendorSellers[itemId] = { { npcId, name, { zoneIds }, reaction of the Alliance, reaction of the Horde }, ... }   (reaction: -1 hostile)
-- Not a vendor of the other faction (hostile to you, or in its home zones), then the one that takes the least time to reach (the travel
-- planner of Routes.lua: walking, boats, flights); without a position for you, the first one with a known place.
function FG:NearestVendor(itemId)
    local list = D.vendorSellers and D.vendorSellers[itemId]
    if not list then return nil end
    local f = self:EffectiveFaction()
    local best, bestSecs
    for _, v in ipairs(list) do
        local reactA, reactH = v[4], v[5]
        local react = (f == 2) and reactH or ((f == 1) and reactA or 1)
        local zoneOk = (#v[3] == 0) or (#UsableZones(self, v[3]) > 0)
        if react and react >= 0 and zoneOk then
            local sp = self:NPCSpots(v[1])[1]
            if sp then
                local dest = { map = sp.mapID, x = sp.x, y = sp.y, name = v[2], zone = sp.zone, npcId = v[1] }
                local ok, legs, total = pcall(self.PlanTravel, self, dest)
                local secs = (ok and legs and total) or 1e9
                if not best or secs < bestSecs then best, bestSecs = dest, secs end
            end
        end
    end
    return best, bestSecs
end

---------------------------------------------------------------------------
-- Plans are kept for a while: making one takes 15 to 275 ms (the whole route 1-300 of a crafting profession), and the same plan is
-- asked for again and again (the overview, then the route view of the same profession). A plan stays valid until the prices change
-- (a new scan, another price source), the bags change, or two minutes have passed.
---------------------------------------------------------------------------
local planCache, planCacheStamp = {}, nil
local bagEv = CreateFrame("Frame")
pcall(bagEv.RegisterEvent, bagEv, "BAG_UPDATE_DELAYED")
bagEv:SetScript("OnEvent", function() FG.bagStamp = (FG.bagStamp or 0) + 1 end)

function FG:PlanStamp()
    return tostring(self.db and self.db.scanTime or 0) .. "|" .. tostring(self.db and self.db.source or "") .. "|" .. (FG.bagStamp or 0)
end

function FG:LevelPlanCached(key, from, to, opts)
    opts = opts or {}
    local stamp = self:PlanStamp()
    if stamp ~= planCacheStamp then planCache, planCacheStamp = {}, stamp end
    local k = ("%s:%d:%d:%d%d%d"):format(key, from or 1, to or 300, opts.vendor and 1 or 0, opts.drops and 1 or 0, opts.ah and 1 or 0)
    local hit = planCache[k]
    if hit and GetTime() - hit.t < 120 then return hit.plan end
    local plan = self:LevelPlan(key, from, to, opts)
    planCache[k] = { plan = plan, t = GetTime() }
    return plan
end
