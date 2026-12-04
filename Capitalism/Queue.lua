-- Capitalism!: the craft queue (the Craft Queue page shows it). Several crafts, one combined shopping list.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data


local function ItemCount(id)
    if FG.OwnedCount then return FG:OwnedCount(id) end          -- (bags, bank and Auction House purchases still in the mailbox)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

local function RecipeIndex()
    if not FG.recipeIndex then
        FG.recipeIndex = {}
        for _, r in ipairs(D.recipes) do FG.recipeIndex[r[1]] = r end
    end
    return FG.recipeIndex
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function FG:QueueList()
    self.db.calc = self.db.calc or { qty = 1 }
    self.db.calc.queue = self.db.calc.queue or {}
    return self.db.calc.queue
end

function FG:QueueAdd(r, qty)
    qty = math.max(1, math.floor(tonumber(qty) or 1))
    local q = self:QueueList()
    for _, e in ipairs(q) do
        if e.rid == r[1] then
            e.qty = e.qty + qty
            self:Print((L["Craft queue: %s is now x%d."]):format(D.names[r[4]] or "craft", e.qty))
            self:CalcQueueUpdate()
            return
        end
    end
    q[#q + 1] = { rid = r[1], qty = qty }
    self:Print((L["Added %dx %s to the craft queue (%d in the queue)."]):format(qty, D.names[r[4]] or "craft", #q))
    self:CalcQueueUpdate()
end

-- recipes from the leveling planner are queued by spell id
function FG:QueueAddLevel(sid, qty)
    qty = math.max(1, math.floor(tonumber(qty) or 1))
    self:LevelEnsureIndex()
    local rec = self.levelIndex[sid]
    local q = self:QueueList()
    for _, e in ipairs(q) do
        if e.sid == sid then
            e.qty = e.qty + qty
            self:CalcQueueUpdate()
            return
        end
    end
    q[#q + 1] = { sid = sid, qty = qty }
    self:CalcQueueUpdate()
end

function FG:LevelEnsureIndex()
    if self.levelIndexReady then return end
    for _, p in ipairs(D.levelingProfs or {}) do self:LevelRecipes(p[1]) end
    self.levelIndexReady = true
end

function FG:QueueCompute()
    local index = RecipeIndex()
    self:LevelEnsureIndex()
    local out = { entries = {}, mats = {}, cost = 0, buyCost = 0, sell = 0, missing = 0 }
    local need, order = {}, {}
    for _, e in ipairs(self:QueueList()) do
        local r = index[e.rid]
        local lvl = e.sid and self.levelIndex[e.sid]
        if lvl then
            -- same shape as a D.recipes row: [4] product, [5] yield, [10] quality, [11] reagents
            r = { lvl.sid, lvl.key, lvl.L, lvl.product, lvl.yield, 0, 0, 0, 0, 1, lvl.reagents, levelName = lvl.name }
        end
        if r then
            local yield = (r[5] and r[5] > 0) and r[5] or 1
            local crafts = math.ceil(e.qty / yield)
            local row = { e = e, r = r, crafts = crafts, made = crafts * yield }
            if r.levelName then
                if r[4] and r[4] > 0 then
                    row.nameText, row.icon = self:ColoredItemName(r[4], 1), self:ItemIcon(r[4])
                else
                    row.nameText = "|cffffffff" .. r.levelName .. "|r"
                    row.icon = self:ItemIcon(r[11][1] and r[11][1][1] or 0)
                end
            else
                row.nameText, row.icon = self:ColoredItemName(r[4], r[10]), self:ItemIcon(r[4])
            end
            local rowCost = 0
            for _, g in ipairs(r[11]) do
                if not need[g[1]] then need[g[1]] = 0; order[#order + 1] = g[1] end
                need[g[1]] = need[g[1]] + g[2] * crafts
                local p = self:ReagentPrice(g[1])
                if p and rowCost then rowCost = rowCost + p * g[2] * crafts else rowCost = nil end
            end
            local ahUnit = self:GetPrice(r[4])
            local vendorNet = (r[4] and r[4] > 0) and (self:VendorSellPrice(r[4], r[6]) or 0) * row.made or 0
            local ahNet
            if ahUnit then
                ahNet = ahUnit * row.made * (1 - self.AH_CUT)
                out.sell = out.sell + ahNet
            end
            -- what this craft is worth: the Auction House or the vendor, whichever pays more
            row.cost, row.ahNet, row.vendorNet = rowCost, ahNet, vendorNet
            if ahNet and ahNet >= vendorNet then row.revenue, row.via = ahNet, "AH"
            elseif vendorNet > 0 then row.revenue, row.via = vendorNet, "vendor" end
            row.profit = (rowCost and row.revenue) and (row.revenue - rowCost) or nil
            out.best = (out.best or 0) + (row.revenue or 0)
            out.entries[#out.entries + 1] = row
        end
    end
    for _, id in ipairs(order) do
        local n = need[id]
        local have = ItemCount(id)
        local buy = math.max(n - have, 0)
        local price, tag = self:ReagentPrice(id)
        if price then
            out.cost = out.cost + price * n
            out.buyCost = out.buyCost + price * buy
        else
            out.missing = out.missing + 1
        end
        out.mats[#out.mats + 1] = { id = id, need = n, have = have, buy = buy, price = price, tag = tag,
                                    total = price and price * buy or nil }
    end
    table.sort(out.mats, function(a, b) return (a.total or 0) > (b.total or 0) end)
    out.profit = (out.missing == 0 and out.sell > 0) and (out.sell - out.cost) or nil
    out.best = out.best or 0
    out.bestProfit = (out.missing == 0 and out.best > 0) and (out.best - out.cost) or nil
    return out
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------
-- the queue changed: the Craft Queue page shows it again
function FG:CalcQueueUpdate()
    if self.M and self.M.QueueRefresh then self.M.QueueRefresh() end
end
