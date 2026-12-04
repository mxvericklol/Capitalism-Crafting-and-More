-- Capitalism!: "Best Crafts" (side tab). What to craft today with the recipes the player already knows - how many, and what it
-- should bring - and which recipes the player does not know yet would have made the list ("worth learning").
--
-- For every recipe of a profession the player has:
--   * unit profit = what one craft sells for after the Auction House cut and a slippage haircut, minus the materials; a price that
--     is plainly manipulated (see FG:PriceObvious) is replaced by the vendor price
--   * how many to make = the units the market takes in a few days (from the player's own scans: sales per day, else a share of
--     what is listed), never more than a sensible batch
--   * total profit = crafts x unit profit; recipes with proven sales rank ahead of unproven ones
local ADDON, FG = ...
local D = FG.Data

local HAIRCUT = 0.15            -- sellers undercut and the price slips as units are sold
local CRAFT_DAYS = 3            -- the market is assumed to take this many days of sales at about the listed price
local MAX_CRAFTS = 60           -- never suggest more crafts than this in one go
local UNPROVEN = 0.6            -- rank weight of an item with no sales data
local LEARN_SOON = 25           -- recipes up to this many skill points above the player's skill are shown as "soon"

---------------------------------------------------------------------------
-- Which recipes the character knows
---------------------------------------------------------------------------
local function CharKey()
    return (UnitGUID and UnitGUID("player")) or "player"
end

local function KnownTable(create)
    local db = FG.db
    if not db then return nil end
    if create then db.knownRecipes = db.knownRecipes or {} end
    local k = db.knownRecipes and db.knownRecipes[CharKey()]
    if not k and create then
        k = {}
        db.knownRecipes[CharKey()] = k
    end
    return k
end

-- Learned recipes are read from the profession window whenever it is opened or updated (the game only lists them then) and
-- remembered, so the list also works with the window closed.
local function ScanProfessionWindow()
    local known = KnownTable(true)
    if not known then return end
    local n, added = 0, 0
    if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
        local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
        if ok and type(ids) == "table" then
            for _, id in ipairs(ids) do
                local ok2, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
                if ok2 and type(info) == "table" and info.learned then
                    if not known[id] then known[id] = true; added = added + 1 end
                    n = n + 1
                end
            end
        end
    end
    -- the window sends updates while it is open (after every craft): lists and costs are worked out again only when a recipe is new
    if added > 0 then
        FG.bestCache = nil
        FG.craftGen = (FG.craftGen or 0) + 1      -- (reagent costs that craft what you know are worked out again)
    end
end

function FG:IsRecipeKnown(sid)
    local k = KnownTable(false)
    if k and k[sid] then return true end
    local ok, r = pcall(function() return (IsPlayerSpell and IsPlayerSpell(sid)) or (IsSpellKnown and IsSpellKnown(sid)) end)
    return ok and r and true or false
end

-- The rows of D.recipes carry Wowhead's recipe id, not the spell the profession window lists (and that IsRecipeKnown keeps). The spells
-- come from D.leveling (spell ids), matched by the profession and the item made. A row with no match keeps its own id.
local spellIndex
local function RecipeSpells(r)
    if not spellIndex then
        spellIndex = {}
        for key, rows in pairs(D.leveling or {}) do
            for _, l in ipairs(rows) do
                if l[8] and l[8] ~= 0 then
                    local k = key .. ":" .. l[8]
                    spellIndex[k] = spellIndex[k] or {}
                    table.insert(spellIndex[k], l[1])
                end
            end
        end
    end
    local prof = FG.PROF[r[2]]
    return prof and spellIndex[(prof.key or prof.name:lower()) .. ":" .. r[4]] or { math.abs(r[1]) }
end
FG.RecipeSpells = RecipeSpells

-- is the D.recipes row r known to the character? Returns the spell that is known (else the first spell of the recipe) too.
function FG:IsCraftKnown(r)
    local spells = RecipeSpells(r)
    for _, sid in ipairs(spells) do
        if self:IsRecipeKnown(sid) then return true, sid end
    end
    return false, spells[1]
end

local ev = CreateFrame("Frame")
for _, name in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "CRAFT_SHOW", "CRAFT_UPDATE",
                        "NEW_RECIPE_LEARNED" }) do
    pcall(ev.RegisterEvent, ev, name)
end
ev:SetScript("OnEvent", function(_, event)
    if not FG.db then return end
    C_Timer.After(0.3, ScanProfessionWindow)
end)

---------------------------------------------------------------------------
-- Market depth
---------------------------------------------------------------------------
-- how many units of an item the market takes in `days` days at about the listed price, and whether that comes from real sales data
function FG:MarketUnits(item, days)
    local listed = self:ListedQuantity(item)
    local perDay = self.SoldPerDay and self:SoldPerDay(item)
    local k
    if perDay then k = math.ceil(perDay * days)
    elseif listed then k = math.floor(listed * 0.3)
    else k = 3 end
    -- measured sales decide (a slow seller gets one craft, not three: seen in game, "Craft 3 ... sells up to 0 a day"); a guess
    -- from the listings or nothing at all gets a few. Only an item that does sell counts as proven.
    k = math.max(perDay and 1 or 3, k)
    if listed then k = math.min(k, math.max(listed, 5)) end
    return k, (perDay or 0) > 0, perDay
end

---------------------------------------------------------------------------
-- The lists
---------------------------------------------------------------------------
local function FeeBySpell()
    if FG.feeIndex then return FG.feeIndex end
    FG.feeIndex = {}
    for _, rows in pairs(D.leveling or {}) do
        for _, r in ipairs(rows) do FG.feeIndex[r[1]] = { fee = r[12] or 0, est = r[14] == 1, src = r[10] } end
    end
    return FG.feeIndex
end

-- spells with a shared cooldown (Mooncloth, transmutes): D.leveling column 13
local cooldownSpells
local function IsCooldownCraft(r)
    if not cooldownSpells then
        cooldownSpells = {}
        for _, rows in pairs(D.leveling or {}) do
            for _, l in ipairs(rows) do if l[13] == 1 then cooldownSpells[l[1]] = true end end
        end
    end
    for _, sid in ipairs(RecipeSpells(r)) do if cooldownSpells[sid] then return true end end
    return false
end
FG.IsCooldownCraft = IsCooldownCraft

local function Evaluate(self, r, rank)
    local e = self:EvalRecipe(r)
    if not e then return nil end
    local yield = (r[5] and r[5] > 0) and r[5] or 1
    local vendor = e.vendor or 0
    local sellHair
    local obvious = e.trust == "dear"                       -- (plainly manipulated: see FG:PriceObvious)
    if obvious or not e.ahUnit then
        sellHair = vendor                                   -- not a market price (or no price): what the vendor pays
    else
        sellHair = math.max(vendor, e.ahUnit * yield * (1 - self.AH_CUT) * (1 - HAIRCUT))
    end
    local unitProfit = sellHair - e.cost
    if unitProfit <= 0 then return nil end
    local units, proven, perDay = self:MarketUnits(r[4], CRAFT_DAYS)
    if obvious or not e.ahUnit then units, proven = 10, false end
    local crafts = math.min(MAX_CRAFTS, math.max(1, math.ceil(units / yield)))
    e.cooldown = IsCooldownCraft(r)
    if e.cooldown then crafts = 1 end                   -- one craft per cooldown, however much the market takes
    -- how many crafts the materials in the bags already cover
    local covered
    for _, l in ipairs(e.lines) do
        local have = FG.OwnedCount and FG:OwnedCount(l.id) or (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(l.id, true)) or 0
        local n = math.floor(have / l.qty)
        covered = covered and math.min(covered, n) or n
    end
    e.unitProfit, e.crafts, e.totalProfit = unitProfit, crafts, unitProfit * crafts
    e.totalCost = e.cost * crafts
    e.proven, e.coveredCrafts = proven, covered or 0
    e.score = e.totalProfit * (proven and 1 or UNPROVEN)
    e.itemId, e.name = r[4], D.names[r[4]] or FG:ItemName(r[4])
    local cast
    for _, sid in ipairs(RecipeSpells(r)) do cast = cast or (D.castTime and D.castTime[sid]) end
    e.seconds = crafts * (math.max(cast or 3, 1.5) + 0.5)
    e.perDay = perDay
    e.margin = e.cost > 0 and (unitProfit / e.cost * 100) or 0
    return e
end

-- returns { craft = { entries }, learn = { entries } }, cached until a scan, a price source change or a recipe learned
function FG:BestCrafts()
    local stamp = self:PriceGen()
    local c = self.bestCache
    if c and c.stamp == stamp then return c end
    c = { stamp = stamp, craft = {}, learn = {} }
    self.bestCache = c
    if not (D.recipes and self.db) then return c end
    local fees = FeeBySpell()
    for _, r in ipairs(D.recipes) do
        local prof = FG.PROF[r[2]]
        local rank = prof and self:SkillRank(prof.line)
        if rank and r[3] <= rank + LEARN_SOON then
            local known, sid = self:IsCraftKnown(r)
            -- (a recipe made at a camping station you cannot set up yet, such as the Sewing Machine below Leatherworking 300, is left out)
            if self.StationAllows and not self:StationAllows(sid or r[1]) then
            elseif known and r[3] <= rank then
                local e = Evaluate(self, r, rank)
                if e then e.known = true; c.craft[#c.craft + 1] = e end
            elseif not known and (not self.SpecAllows or self:SpecAllows(sid or r[1])) then   -- (not a recipe of a spec you lack)
                local e = Evaluate(self, r, rank)
                if e then
                    e.known = false
                    e.soon = r[3] > rank
                    local data = D.recipeSrc and D.recipeSrc[r[1]]
                    local f = fees[sid]
                    if data then
                        local ordered = self.OrderedSources and self:OrderedSources(data)
                        e.first = ordered and ordered[1] and ordered[1].s or nil
                        e.recipeItem = data[1]
                        local p = data[1] and data[1] ~= 0 and self:GetPrice(data[1]) or nil
                        e.learnCost = (f and f.fee > 0) and f.fee or p
                        e.learnEst = f and f.est or false
                    elseif f then
                        e.learnCost, e.learnEst, e.trainer = f.fee, f.est, true
                    end
                    e.payback = (e.learnCost and e.unitProfit > 0) and math.ceil(e.learnCost / e.unitProfit) or nil
                    c.learn[#c.learn + 1] = e
                end
            end
        end
    end
    table.sort(c.craft, function(a, b) return a.score > b.score end)
    table.sort(c.learn, function(a, b) return a.score > b.score end)
    return c
end

function FG:BestCraftsReset() self.bestCache = nil end
