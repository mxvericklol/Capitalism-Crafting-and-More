-- Capitalism!: user interface (only shown while the Auction House is open)
local ADDON, FG = ...
local D = FG.Data

local ROW_H, NUM_ROWS = 22, 15
local FRAME_W, FRAME_H = 660, 532
local MAX_COLS = 7
local LIST_LEFT = 18

local function AHFrame() return AuctionHouseFrame or AuctionFrame end

local GOLD = "|cffffd100"
local GRAY = "|cff888888"
local SNAP_MARK = "|cffff8040*|r"

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Money(c, snap)
    if c == nil then return GRAY .. "-|r" end
    return FG.FormatMoney(c) .. (snap and SNAP_MARK or "")
end

local function Signed(c, snap)
    if c == nil then return GRAY .. "-|r" end
    local color = c >= 0 and "|cff33ff33" or "|cffff4040"
    return color .. FG.FormatMoney(c, true) .. "|r" .. (snap and SNAP_MARK or "")
end

local function Percent(p)
    if p == nil then return GRAY .. "-|r" end
    local color = p >= 0 and "|cff33ff33" or "|cffff4040"
    return string.format("%s%d%%|r", color, math.floor(p + 0.5))
end

local function SkillText(required, have)
    if not required or required <= 0 then return "-" end
    if have and have < required then return "|cffff4040" .. required .. "|r" end
    return tostring(required)
end

local function ReagentNote(tag)
    if tag == "vendor" then return " |cff66ccff(vendor)|r" end
    return ""
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------
local Views = {}

-- ---- Active gold: skinning ------------------------------------------------

-- the dungeon entrance icon from the world map ("Dungeon" atlas, the one Leatrix Maps draws); a text tag only when the
-- client reports that the atlas does not exist
function FG.InstanceMark()
    local api = C_Texture and C_Texture.GetAtlasInfo
    if not api or api("Dungeon") then
        return " |A:Dungeon:16:16|a"
    end
    return " |cff66ccff[Inst]|r"
end

local skinView = {
    key = "skin",
    icons = false,
    search = "Search mob...",
    checks = {
        { key = "onlySkill",    label = "Only mobs I can skin" },
        { key = "hideElites",   label = "Hide elites" },
        { key = "hideDungeons", label = "Hide dungeons/raids" },
    },
    cols = {
        { label = "Mob",       w = 190, sort = function(e) return e.name:lower() end, asc = true,
          text = function(e) return e.name .. (e.elite and " |cffff8800[Elite]|r" or "") .. (e.dungeon and FG.InstanceMark() or "") end },
        { label = "Lvl",       w = 42, sort = function(e) return e.m[3] end,
          text = function(e) return e.m[2] == e.m[3] and tostring(e.m[3]) or (e.m[2] .. "-" .. e.m[3]) end },
        { label = "Skill",     w = 42, sort = function(e) return e.skill end,
          text = function(e, ctx) return SkillText(e.skill, ctx.skinning) end },
        { label = "Where",     w = 150, sort = function(e) return FG:ZoneName(e.m[4][1] or 0):lower() end, asc = true,
          text = function(e) return FG:ZoneList(e.m[4], 1) .. (#e.m[4] > 1 and (" +" .. (#e.m[4] - 1)) or "") end },
        { label = "Gold/skin", w = 92, sort = function(e) return e.ev end,
          text = function(e) return Money(e.ev, e.snap) end },
        { label = "Scarce",    w = 70, sort = function(e) return e.scarce end,
          text = function(e) return e.scarce > 0 and Money(e.scarce) or (GRAY .. "-|r") end },
    },
    defaultSort = { col = 5, desc = true },
}

function skinView.build(ui, ctx)
    local out = {}
    for _, m in ipairs(D.mobs) do
        local e = FG:EvalMob(m)
        if e.ev > 0 then
            local ok = true
            if ui.hideElites and e.elite then ok = false end
            if ui.hideDungeons and e.dungeon then ok = false end
            if ui.onlySkill and ctx.skinning and e.skill > ctx.skinning then ok = false end
            if ok then
                e.name = m[1]
                out[#out + 1] = e
            end
        end
    end
    return out
end

function skinView.tooltip(e)
    local m = e.m
    GameTooltip:AddLine(m[1], 1, 1, 1)
    GameTooltip:AddLine(string.format("Level %s   |   Skinning skill needed: %d",
        m[2] == m[3] and m[3] or (m[2] .. "-" .. m[3]), e.skill), 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Zones: " .. FG:ZoneList(m[4], 6), 0.7, 0.9, 1, true)
    if e.elite then GameTooltip:AddLine("Elite mob", 1, 0.55, 0) end
    if e.dungeon then GameTooltip:AddLine("Found in a dungeon or raid", 0.4, 0.8, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Skin drops (rate x average stack, after AH cut):", 1, 0.82, 0)
    for _, d in ipairs(e.drops) do
        local name = FG:ItemName(d.id)
        if FG.SCARCE[d.id] then name = name .. " |cffff66ff[Scarce]|r" end
        GameTooltip:AddDoubleLine(
            string.format("%s  %.1f%% x%.1f", name, d.rate * 100, d.stack),
            Money(d.value, d.tag == "snap"))
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Value per skin:", Money(e.ev, e.snap))
    GameTooltip:AddLine(string.format("Sample: %d skinnings on Wowhead", m[6]), 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Right-click: show on the map", 0.5, 1, 0.5)
end

function skinView.items()
    local ids, seen = {}, {}
    for _, m in ipairs(D.mobs) do
        for _, d in ipairs(m[7]) do
            if not seen[d[1]] then seen[d[1]] = true; ids[#ids + 1] = d[1] end
        end
    end
    return ids
end

-- ---- Active gold: herbalism / mining ---------------------------------------
local function GatherView(key, dataKey, skillName, label)
    local v = {
        key = key,
        icons = true,
        search = "Search...",
        checks = { { key = "onlySkill", label = "Only what I can gather" } },
        cols = {
            { label = label, w = 186, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.id) .. (e.bonus and " |cff88aaff(bonus drop)|r" or "") end },
            { label = "Skill", w = 44, sort = function(e) return e.skill end,
              text = function(e, ctx) return SkillText(e.skill, ctx.gather) end },
            { label = "Price", w = 100, sort = function(e) return e.price or 0 end,
              text = function(e) return Money(e.price, e.snap) .. FG.TrustMark(e.trust) end },
            { label = "Listed", w = 56, sort = function(e) return e.listed or 0 end,
              text = function(e) return e.listed and tostring(e.listed) or (GRAY .. "-|r") end },
            { label = "Where", w = 180, sort = function(e) return FG:ZoneName(e.zones[1] or 0):lower() end, asc = true,
              text = function(e) return FG:ZoneList(e.zones, 2) end },
        },
        defaultSort = { col = 3, desc = true },
    }
    function v.build(ui, ctx)
        local out = {}
        for _, entry in ipairs(D[dataKey]) do
            local e = FG:EvalGather(entry)
            if e.price then
                e.name = FG:ItemName(e.id)
                e.itemId = e.id
                ctx.gather = FG:SkillRank(FG.LINE[skillName])
                if not (ui.onlySkill and ctx.gather and e.skill > ctx.gather) then
                    out[#out + 1] = e
                end
            end
        end
        return out
    end
    function v.tooltip(e)
        GameTooltip:AddLine(FG:ItemName(e.id), 1, 1, 1)
        GameTooltip:AddDoubleLine("Price:", Money(e.price, e.snap))
        if e.trust then
            GameTooltip:AddLine(FG.TrustText(e.trust, e.listed) or "", 1, 0.7, 0.2, true)
            if e.rawPrice then GameTooltip:AddDoubleLine("Listed price:", Money(e.rawPrice)) end
        end
        if e.listed then GameTooltip:AddDoubleLine("Listed on AH:", tostring(e.listed)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Where it comes from (drop chance per node):", 1, 0.82, 0)
        for i, o in ipairs(e.objs) do
            if i > 8 then break end
            GameTooltip:AddDoubleLine(
                string.format("%s  |cffcccccc(%s %d)|r", o[1], skillName, o[2]),
                string.format("%.1f%%", o[4] * 100))
            GameTooltip:AddLine("   " .. FG:ZoneList(o[3], 5), 0.7, 0.9, 1, true)
        end
        if e.bonus then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Bonus drop: only found while gathering other nodes.", 0.55, 0.7, 1, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: take me there (waypoint, arrow and directions)", 0.5, 1, 0.5)
        GameTooltip:AddLine("Right-click: show the zone on the map", 0.5, 1, 0.5)
    end
    function v.items()
        local ids = {}
        for _, entry in ipairs(D[dataKey]) do ids[#ids + 1] = entry[1] end
        return ids
    end
    return v
end

local herbView = GatherView("herb", "herbs", "Herbalism", "Herb")
local mineView = GatherView("mine", "ores", "Mining", "Ore")

-- ---- Crafting / vendor flips ------------------------------------------------
local function ReagentTooltip(e, vendorMode)
    local r = e.r
    GameTooltip:AddLine(FG:ColoredItemName(r[4], r[10]), 1, 1, 1)
    local prof = FG.PROF[r[2]]
    GameTooltip:AddLine(string.format("%s - skill %d%s", prof and prof.name or r[2], r[3],
        r[5] > 1 and ("   (makes " .. r[5] .. ")") or ""), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Materials (buy on the Auction House):", 1, 0.82, 0)
    for _, l in ipairs(e.lines) do
        GameTooltip:AddDoubleLine(
            string.format("%dx %s%s", l.qty, FG:ItemName(l.id), ReagentNote(l.tag)),
            Money(l.price * l.qty) .. "  |cff999999(" .. FG.FormatMoney(l.price, true) .. " ea)|r")
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Total material cost:", Money(e.cost, e.snap))
    if vendorMode then
        GameTooltip:AddDoubleLine("Vendor sell price" .. (r[5] > 1 and (" x" .. r[5]) or "") .. ":", Money(e.vendor))
        GameTooltip:AddDoubleLine("Instant profit:", Signed(e.vprofit))
        if e.sell then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("For comparison, AH sale (after cut):", Money(e.sell))
        end
    else
        GameTooltip:AddDoubleLine("AH price" .. (r[5] > 1 and (" x" .. r[5]) or "") .. ":",
            Money(e.ahUnit and e.ahUnit * r[5] or nil, e.snap))
        GameTooltip:AddDoubleLine("After AH cut:", Money(e.sell))
        if e.trust then
            GameTooltip:AddLine(FG.TrustText(e.trust, e.listed), 1, 0.7, 0.2, true)
        end
        GameTooltip:AddDoubleLine("Profit:", Signed(e.profit))
        if e.perDay then
            GameTooltip:AddLine(string.format("About %s sold per day (estimated from your scans)", FG.FormatPerDay(e.perDay)), 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine("Sales per day: needs two Full Scans a few hours apart", 0.6, 0.6, 0.6)
        end
        GameTooltip:AddDoubleLine("Vendor would pay:", Money(e.vendor))
    end
end

local function CraftBuild(profFilter, mode)
    return function(ui, ctx)
        local out = {}
        for _, r in ipairs(D.recipes) do
            if profFilter == nil or r[2] == profFilter then
                local e = FG:EvalRecipe(r)
                if e then
                    local keep
                    if mode == "craft" then
                        keep = e.profit ~= nil and (not ui.hideLosses or e.profit > 0)
                    else
                        keep = (not ui.hideLosses) or e.vprofit > 0
                    end
                    if keep and ui.onlySkill then
                        local rank = FG:SkillRank(FG.PROF[r[2]].line)
                        if rank and r[3] > rank then keep = false end
                    end
                    if keep then
                        e.name = D.names[r[4]] or ("item:" .. r[4])
                        e.itemId = r[4]
                        out[#out + 1] = e
                    end
                end
            end
        end
        return out
    end
end

local function RecipeItems(entries)
    local ids, seen = {}, {}
    local function add(id) if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    for i = 1, math.min(#entries, 60) do
        local e = entries[i]
        add(e.r[4])
        for _, g in ipairs(e.r[11]) do add(g[1]) end
    end
    return ids
end

local function CraftView(profCode)
    local v = {
        key = "craft_" .. profCode,
        icons = true,
        search = "Search recipe...",
        checks = {
            { key = "onlySkill",  label = "Only my skill level" },
            { key = "hideLosses", label = "Hide unprofitable" },
        },
        cols = {
            { label = "Recipe", w = 168, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.r[4], e.r[10]) .. (e.r[5] > 1 and (" x" .. e.r[5]) or "") end },
            { label = "Skill",  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[profCode]) end },
            { label = "Cost",   w = 86, sort = function(e) return e.cost end,
              text = function(e) return Money(e.cost) end },
            { label = "Sells",  w = 86, sort = function(e) return e.sell or 0 end,
              text = function(e) return Money(e.sell, e.snap) .. FG.TrustMark(e.trust) end },
            { label = "Profit", w = 90, sort = function(e) return e.profit or -1e12 end,
              text = function(e) return Signed(e.profit, e.snap) end },
            { label = "Margin", w = 50, sort = function(e) return e.margin or -1e12 end,
              text = function(e) return Percent(e.margin) end },
            { label = "/day",   w = 42, sort = function(e) return e.perDay or 0 end,
              text = function(e) return e.perDay and FG.FormatPerDay(e.perDay) or (GRAY .. "-|r") end },
        },
        defaultSort = { col = 5, desc = true },
    }
    v.build = CraftBuild(profCode, "craft")
    v.tooltip = function(e) ReagentTooltip(e, false) end
    v.items = RecipeItems
    return v
end

local function VendorView(profCode)
    local v = {
        key = "vendor_" .. (profCode or "ALL"),
        icons = true,
        search = "Search recipe...",
        checks = {
            { key = "onlySkill",  label = "Only my skill level" },
            { key = "hideLosses", label = "Hide unprofitable" },
        },
        cols = {
            { label = "Recipe", w = 170, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.r[4], e.r[10]) .. (e.r[5] > 1 and (" x" .. e.r[5]) or "") end },
            { label = "Prof",   w = 46, sort = function(e) return e.r[2] end, asc = true,
              text = function(e) return e.r[2] end },
            { label = "Skill",  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[e.r[2]]) end },
            { label = "Cost",   w = 86, sort = function(e) return e.cost end,
              text = function(e) return Money(e.cost) end },
            { label = "Vendor", w = 86, sort = function(e) return e.vendor end,
              text = function(e) return Money(e.vendor) end },
            { label = "Profit", w = 90, sort = function(e) return e.vprofit end,
              text = function(e) return Signed(e.vprofit, e.snap) end },
            { label = "Margin", w = 46, sort = function(e) return e.vmargin end,
              text = function(e) return Percent(e.vmargin) end },
        },
        defaultSort = { col = 6, desc = true },
    }
    v.build = CraftBuild(profCode, "vendor")
    v.tooltip = function(e) ReagentTooltip(e, true) end
    v.items = RecipeItems
    return v
end

-- ---- Recipes: pattern / plan / recipe items to farm and sell -----------------
local recipeRowIndex
local function RecipeRow(recipeId)
    if not recipeRowIndex then
        recipeRowIndex = {}
        for _, r in ipairs(D.recipes) do recipeRowIndex[r[1]] = r end
    end
    return recipeRowIndex[recipeId]
end

local function RecipesBuild(profFilter)
    return function(ui, ctx)
        local out, seen = {}, {}
        for recipeId, data in pairs(D.recipeSrc or {}) do
            local itemId = data[1]
            local r = RecipeRow(recipeId)
            if itemId and itemId ~= 0 and r and not seen[itemId] and (profFilter == nil or r[2] == profFilter) then
                local price, tag = FG:GetPrice(itemId)
                if price then
                    local keep = true
                    if ui.onlySkill then
                        local rank = FG:SkillRank(FG.PROF[r[2]].line)
                        if rank and r[3] > rank then keep = false end
                    end
                    local ordered = FG:OrderedSources(data)
                    local first = ordered[1] and ordered[1].s
                    if keep and ui.onlyDrops then
                        local drops = false
                        for _, s in ipairs(data[3] or {}) do
                            if s[1] == "d" or s[1] == "p" or s[1] == "o" or s[1] == "c" or s[1] == "w" then drops = true end
                        end
                        keep = drops
                    end
                    if keep then
                        seen[itemId] = true
                        if not D.names[itemId] then D.names[itemId] = data[2] end
                        out[#out + 1] = {
                            r = r, srcs = ordered, first = first,
                            name = data[2], itemId = itemId, price = price, snap = (tag == "snap"),
                            net = math.floor(price * (1 - FG.AH_CUT)),
                            perDay = FG:SoldPerDay(itemId),
                            listed = FG:ListedQuantity(itemId),
                            trust = FG:PriceTrust(itemId, nil),
                        }
                    end
                end
            end
        end
        return out
    end
end

local function RecipesTooltip(e)
    local r = e.r
    GameTooltip:AddLine(FG:ColoredItemName(e.itemId, 2), 1, 1, 1)
    local prof = FG.PROF[r[2]]
    GameTooltip:AddLine(string.format("Teaches %s  (%s skill %d)", D.names[r[4]] or "?", prof and prof.name or r[2], r[3]),
        0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("AH price:", Money(e.price, e.snap))
    if e.trust then GameTooltip:AddLine(FG.TrustText(e.trust, e.listed), 1, 0.7, 0.2, true) end
    GameTooltip:AddDoubleLine("After AH cut:", Money(e.net, e.snap))
    if e.perDay then
        GameTooltip:AddDoubleLine("Estimated sold per day:", FG.FormatPerDay(e.perDay) .. " |cff999999(from your scans)|r")
        GameTooltip:AddDoubleLine("Estimated gold per day:", Money(math.floor(e.net * e.perDay)))
    end
    if e.listed then GameTooltip:AddDoubleLine("Listed on AH:", tostring(e.listed)) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Where it comes from:", 1, 0.82, 0)
    for i, src in ipairs(e.srcs) do
        if i > 6 then break end
        GameTooltip:AddLine(FG.SourceRowText(src.s, src.fac), 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: recipe location, map and Calculator", 0.5, 1, 0.5)
end

local function RecipesView(profCode)
    local v = {
        key = "recipes_" .. (profCode or "ALL"),
        icons = true,
        search = "Search recipe...",
        checks = {
            { key = "onlySkill", label = "Only my skill level" },
            { key = "onlyDrops", label = "Drops only" },
        },
        cols = {
            { label = "Recipe", w = 170, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.itemId, 2) end },
            { label = "Skill",  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[e.r[2]]) end },
            { label = "Source", w = 162, sort = function(e) return e.first and e.first[3]:lower() or "" end, asc = true,
              text = function(e) return e.first and FG.SourceBrief(e.first) or (GRAY .. "-|r") end },
            { label = "Price",  w = 92, sort = function(e) return e.price end,
              text = function(e) return Money(e.price, e.snap) .. FG.TrustMark(e.trust) end },
            { label = "/day",   w = 48, sort = function(e) return e.perDay or 0 end,
              text = function(e) return e.perDay and FG.FormatPerDay(e.perDay) or (GRAY .. "-|r") end },
            { label = "Listed", w = 48, sort = function(e) return e.listed or 0 end,
              text = function(e) return e.listed and tostring(e.listed) or (GRAY .. "-|r") end },
        },
        defaultSort = { col = 4, desc = true },
    }
    v.build = RecipesBuild(profCode)
    v.tooltip = RecipesTooltip
    v.items = function(entries)
        local ids = {}
        for i = 1, math.min(#entries, 60) do ids[#ids + 1] = entries[i].itemId end
        return ids
    end
    return v
end

-- ---- Waylaid crates: buy the crate, fill it with the cheapest bundle, hand it in for Merchant's Favor ----
local TIER_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan" }

-- independent tier filters: tick any combination; with nothing ticked every tier shows
local function TierWanted(ui, prefix, tier)
    local names = { "Apprentice", "Journeyman", "Expert", "Artisan" }
    local any = false
    for _, n in ipairs(names) do
        if ui[prefix .. n] then any = true end
    end
    if not any then return true end
    return ui[prefix .. names[tier]] and true or false
end

local function CrateBuild(tier)
    return function(ui, ctx)
        local out = {}
        local myLevel = UnitLevel and UnitLevel("player") or 60
        for _, c in ipairs(D.crates or {}) do
            local id, name, ctier, quality, lvl, favor, sure, bundles = c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8]
            if TierWanted(ui, "waylaid", ctier) and not (ui.onlyLevel and lvl > myLevel) then
                local crate, tag = FG:GetPrice(id)
                if crate then
                    local best, list = nil, {}
                    for _, b in ipairs(bundles) do
                        local p, btag = FG:ReagentPrice(b[1])
                        local cost = p and p * b[2] or nil
                        local entry = { id = b[1], qty = b[2], cost = cost, tag = btag }
                        list[#list + 1] = entry
                        if cost and (not best or cost < best.cost) then best = entry end
                    end
                    if best then
                        local total = crate + best.cost
                        out[#out + 1] = {
                            name = name, itemId = id, crateId = id, quality = quality, lvl = lvl, tier = ctier,
                            favor = favor, sure = sure, crate = crate, best = best, bundles = list, total = total,
                            per = total / favor, snap = (tag == "snap" or best.tag == "snap"),
                            listed = FG:ListedQuantity(id),
                        }
                    end
                end
            end
        end
        return out
    end
end

local function CrateTooltip(e)
    GameTooltip:AddLine(FG:ColoredItemName(e.crateId, e.quality), 1, 1, 1)
    GameTooltip:AddLine(string.format("%s crate - needs level %d", TIER_NAMES[e.tier] or "?", e.lvl), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Crate on the AH:", Money(e.crate, e.snap))
    if e.listed then GameTooltip:AddDoubleLine("Listed on AH:", tostring(e.listed)) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Fill it with ONE of these bundles (cheapest in green):", 1, 0.82, 0)
    for _, b in ipairs(e.bundles) do
        local left = string.format("%dx %s", b.qty, FG:ItemName(b.id))
        local right = b.cost and Money(b.cost) or (GRAY .. "no price|r")
        if b == e.best then
            GameTooltip:AddDoubleLine("|cff40e040" .. left .. "|r", right)
        else
            GameTooltip:AddDoubleLine(left, right)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Crate + cheapest bundle:", Money(e.total, e.snap))
    GameTooltip:AddDoubleLine("Merchant's Favor on hand-in:", tostring(e.favor) .. (e.sure and "" or " |cffff8040(estimate)|r"))
    GameTooltip:AddDoubleLine("Cost per Merchant's Favor:", Money(math.floor(e.per), e.snap))
    if not e.sure then
        GameTooltip:AddLine("Expert and Artisan rewards follow the Apprentice/Journeyman pattern; they are not listed on Wowhead yet.", 0.6, 0.6, 0.6, true)
    end
end

local function CrateView(tier)
    local v = {
        key = "favor_waylaid",
        icons = true,
        search = "Search crate...",
        checks = {
            { key = "waylaidApprentice", label = "Apprentice" },
            { key = "waylaidJourneyman", label = "Journeyman" },
            { key = "waylaidExpert",     label = "Expert" },
            { key = "waylaidArtisan",    label = "Artisan" },
            { key = "onlyLevel",         label = "Only usable" },
        },
        cols = {
            { label = "Crate", w = 142, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.crateId, e.quality) .. "" end },
            { label = "Crate cost", w = 68, sort = function(e) return e.crate end,
              text = function(e) return Money(e.crate, e.snap) end },
            { label = "Cheapest bundle", w = 120, sort = function(e) return e.best.cost end,
              text = function(e) return string.format("%dx %s", e.best.qty, FG:ItemName(e.best.id)) end },
            { label = "Bundle", w = 66, sort = function(e) return e.best.cost end,
              text = function(e) return Money(e.best.cost) end },
            { label = "Total", w = 66, sort = function(e) return e.total end,
              text = function(e) return Money(e.total, e.snap) end },
            { label = "Favor", w = 38, sort = function(e) return e.favor end,
              text = function(e) return tostring(e.favor) .. (e.sure and "" or "|cffff8040*|r") end },
            { label = "Per Favor", w = 62, sort = function(e) return e.per end, asc = true,
              text = function(e) return Money(math.floor(e.per), e.snap) end },
        },
        defaultSort = { col = 7, desc = false },
    }
    v.build = CrateBuild(tier)
    v.tooltip = CrateTooltip
    v.items = function(entries)
        local ids, seen = {}, {}
        local function add(id) if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
        for i = 1, math.min(#entries, 40) do
            add(entries[i].crateId)
            for _, b in ipairs(entries[i].bundles) do add(b.id) end
        end
        return ids
    end
    return v
end

-- ---- Training: which trainer to visit for each profession rank ------------------
local RANK_COLORS = { "|cffcccccc", "|cff40e040", "|cff4da6ff", "|cffc060ff" }
local RANK_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local TRAIN_LABEL = { Leatherworking = "Leather", Engineering = "Engineer", Blacksmithing = "Smithing",
    Enchanting = "Enchant", Herbalism = "Herbs" }

local function TrainingBuild(profName)
    return function(ui, ctx)
        local out = {}
        local myLevel = UnitLevel and UnitLevel("player") or 60
        for _, r in ipairs(D.training[profName] or {}) do
            local rank, skill, lvl, cost, book, trainers = r[1], r[2], r[3], r[4], r[5], r[6]
            local base = { rank = rank, skill = skill, lvl = lvl, cost = cost, prof = profName, myLevel = myLevel }
            if book then
                local e = { name = book, trainer = book, book = true, a = 1, h = 1, order = 0 }
                for k, v in pairs(base) do e[k] = v end
                out[#out + 1] = e
            else
                local limit = (rank <= 2) and 4 or 6
                local half = math.ceil(limit / 2)
                local na, nh, shown = 0, 0, 0
                for i, t in ipairs(trainers) do
                    local a, h = t[4], t[5]
                    local okA, okH = a >= 0, h >= 0
                    local keep
                    if ui.trainAll then
                        keep = (not ui.trainAlliance or okA) and (not ui.trainHorde or okH)
                    elseif ui.trainAlliance then
                        keep = okA and na < limit
                    elseif ui.trainHorde then
                        keep = okH and nh < limit
                    else
                        keep = (okA and na < half) or (okH and nh < half)
                    end
                    if keep then
                        if okA then na = na + 1 end
                        if okH then nh = nh + 1 end
                        local mineF = FG:PlayerFaction()
                        local mineOk = (mineF == nil) or (mineF == 1 and okA) or (mineF == 2 and okH)
                        local e = {
                            name = t[2], trainer = t[2], zones = t[3], a = a, h = h, npcLevel = t[6], id = nil, npcId = t[1],
                            title = t[2], order = i + (mineOk and 0 or 500), note = t[7],
                            kindText = t[7] and ((t[7]:find("^Quest") and "Quest") or "Book") or nil,
                        }
                        for k, v in pairs(base) do e[k] = v end
                        out[#out + 1] = e
                    end
                end
            end
        end
        return out
    end
end

local function TrainingTooltip(e)
    GameTooltip:AddLine(e.trainer, 1, 1, 1)
    GameTooltip:AddLine(string.format("%s %s", RANK_NAMES[e.rank] or "?", e.prof), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Needs skill:", tostring(e.skill))
    GameTooltip:AddDoubleLine("Needs character level:", tostring(e.lvl))
    if e.note then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(e.note, 1, 0.82, 0, true)
    else
        GameTooltip:AddDoubleLine("Training cost:", FG.FormatMoney(e.cost))
    end
    if e.zones and #e.zones > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Location:", FG:ZoneList(e.zones, 4))
        local f = (e.a >= 0 and e.h >= 0) and "Alliance and Horde" or (e.a >= 0 and "Alliance" or "Horde")
        GameTooltip:AddDoubleLine("Serves:", f)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Right-click: show on the map", 0.5, 1, 0.5)
    elseif e.book then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("This rank is learned from a book or quest instead of a trainer.", 0.8, 0.8, 0.8, true)
    end
end

local function TrainingView(profName)
    local v = {
        key = "training_" .. profName,
        icons = false,
        search = "Search trainer or zone...",
        checks = {
            { key = "trainAlliance", label = "Alliance trainers only", off = "trainHorde" },
            { key = "trainHorde",    label = "Horde trainers only",    off = "trainAlliance" },
            { key = "trainAll",      label = "Show every trainer" },
        },
        cols = {
            { label = "Rank", w = 92, sort = function(e) return e.rank * 1000 + e.order end, asc = true,
              text = function(e) return RANK_COLORS[e.rank] .. RANK_NAMES[e.rank] .. "|r" end },
            { label = "Needs", w = 92, sort = function(e) return e.skill end, asc = true,
              text = function(e)
                  local c = (e.myLevel < e.lvl) and "|cffff4040" or "|cffdddddd"
                  return string.format("%sskill %d, lvl %d|r", c, e.skill, e.lvl)
              end },
            { label = "Trainer", w = 158, sort = function(e) return e.trainer:lower() end, asc = true,
              text = function(e) return e.book and (GRAY .. e.trainer .. "|r") or ("|cffffffff" .. e.trainer .. "|r") end },
            { label = "Location", w = 128, sort = function(e) return e.zones and FG:ZoneName(e.zones[1] or 0):lower() or "" end, asc = true,
              text = function(e) return (e.zones and #e.zones > 0) and ("|cff66ccff" .. FG:ZoneList(e.zones, 2) .. "|r") or (GRAY .. "-|r") end },
            { label = "Faction", w = 56, sort = function(e) return (e.a >= 0 and 1 or 0) + (e.h >= 0 and 2 or 0) end,
              text = function(e)
                  if e.a >= 0 and e.h >= 0 then return "|cffdddddd" .. "Both|r" end
                  if e.a >= 0 then return "|cff4da6ffAlliance|r" end
                  return "|cffff5050Horde|r"
              end },
            { label = "Cost", w = 36, sort = function(e) return e.cost end,
              text = function(e) return e.kindText and ("|cffffd100" .. e.kindText .. "|r") or FG.FormatMoney(e.cost) end },
        },
        defaultSort = { col = 1, desc = false },
    }
    v.build = TrainingBuild(profName)
    v.tooltip = TrainingTooltip
    v.items = function() return {} end
    return v
end

-- ---- Craftsman's Writs (inside the Favor tab) -------------------------------------
local WRIT_TIER = { "Jour", "Exp", "Art" }
local WRIT_TIER_FULL = { "Journeyman", "Expert", "Artisan" }
local writProducts

local function WritCraftCost(itemId)
    if not itemId or itemId == 0 then return nil end
    if not writProducts then
        writProducts = {}
        for _, r in ipairs(D.recipes or {}) do
            if not writProducts[r[4]] then writProducts[r[4]] = r end
        end
    end
    local best
    local r = writProducts[itemId]
    if r then
        local e = FG:EvalRecipe(r)
        if e and e.cost then best = e.cost / ((r[5] and r[5] > 0) and r[5] or 1) end
    end
    local ah = FG:GetPrice(itemId)
    if ah and (not best or ah < best) then best = ah end
    return best
end

local function WritBuild(ui, ctx)
    local out = {}
    for _, w in ipairs(D.writs or {}) do
        local id, name, prof, tier, craftId, npc, zone, pouch, rep = w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9]
        local price, tag = FG:GetPrice(id)
        if price and TierWanted(ui, "writ", tier + 1) then
            local cost = WritCraftCost(craftId)
            out[#out + 1] = {
                name = "Writ: " .. name, itemId = id, id = id, prof = prof, tier = tier, price = price, pouch = pouch,
                rep = rep, npc = npc, zone = zone, zoneName = zone, title = name, cost = cost, snap = (tag == "snap"),
                net = cost and (pouch - price - cost) or nil,
                listed = FG:ListedQuantity(id),
            }
        end
    end
    return out
end

local function WritTooltip(e)
    GameTooltip:AddLine("Craftsman's " .. e.name, 0.4, 0.7, 1)
    GameTooltip:AddLine(string.format("%s - %s writ", e.prof, WRIT_TIER_FULL[e.tier] or "?"), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Writ on the AH:", Money(e.price, e.snap))
    if e.listed then GameTooltip:AddDoubleLine("Listed on the AH:", tostring(e.listed)) end
    GameTooltip:AddDoubleLine("Item to hand in:", e.cost and Money(e.cost) or (GRAY .. "unknown|r"))
    GameTooltip:AddDoubleLine("Coin pouch reward (average):", Money(e.pouch))
    GameTooltip:AddDoubleLine("Reputation:", "+" .. e.rep)
    GameTooltip:AddDoubleLine("Net coins:", e.net and Signed(e.net) or (GRAY .. "unknown|r"))
    GameTooltip:AddLine(" ")
    if e.npc and e.npc ~= "" then
        GameTooltip:AddDoubleLine("Hand in to:", e.npc)
        GameTooltip:AddDoubleLine("Where:", e.zone ~= "" and e.zone or "unknown")
        GameTooltip:AddLine("Right-click: show the zone on the map", 0.5, 1, 0.5)
    else
        GameTooltip:AddLine("The hand-in NPC is not known yet.", 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine("The item must stay tradeable (not soulbound) to be handed in. Pouch values are estimates from player reports.", 0.6, 0.6, 0.6, true)
end

local function WritView()
    return {
        key = "favor_writs",
        icons = true,
        search = "Search writ...",
        checks = {
            { key = "writJourneyman", label = "Journeyman" },
            { key = "writExpert",     label = "Expert" },
            { key = "writArtisan",    label = "Artisan" },
        },
        cols = {
            { label = "Writ", w = 168, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return "|cff0070dd" .. e.name:gsub("^Writ: ", "") .. "|r" end },
            { label = "Lvl", w = 40, sort = function(e) return e.tier end,
              text = function(e) return WRIT_TIER[e.tier] end },
            { label = "Prof", w = 100, sort = function(e) return e.prof end, asc = true,
              text = function(e) return e.prof end },
            { label = "Item", w = 76, sort = function(e) return e.cost or 1e12 end, asc = true,
              text = function(e) return e.cost and Money(e.cost) or (GRAY .. "?|r") end },
            { label = "Writ", w = 76, sort = function(e) return e.price end, asc = true,
              text = function(e) return Money(e.price, e.snap) end },
            { label = "Net", w = 90, sort = function(e) return e.net or -1e12 end,
              text = function(e) return e.net and Signed(e.net) or (GRAY .. "?|r") end },
        },
        defaultSort = { col = 6, desc = true },
        build = WritBuild,
        tooltip = WritTooltip,
        items = function(entries)
            local ids = {}
            for i = 1, math.min(#entries, 40) do ids[#ids + 1] = entries[i].id end
            return ids
        end,
    }
end

-- tabs with three or more sub tabs choose them from a dropdown; two or fewer stay buttons
local function UsesDropdown(tab)
    if tab.dropdown ~= nil then return tab.dropdown end
    return #tab.subs >= 3
end

-- Top level tabs and their sub tabs
-- ---- Best Crafts: what to craft today with the recipes you know, and what is worth learning -------------------------
local function BestView(mode)
    local learn = (mode == "learn")
    local v = {
        key = "best_" .. mode,
        icons = true,
        search = "Search recipe...",
        checks = {},
    }
    if learn then
        v.cols = {
            { label = "Recipe", w = 160, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.r[4], e.r[10]) .. (e.r[5] > 1 and (" x" .. e.r[5]) or "") end },
            { label = "Skill",  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[e.r[2]]) end },
            { label = "Learn from", w = 130, sort = function(e) return e.first and e.first[3]:lower() or (e.trainer and "trainer" or "~") end, asc = true,
              text = function(e)
                  if e.first then return FG.SourceBrief(e.first) end
                  if e.trainer then return "Trainer" end
                  return GRAY .. "unknown|r"
              end },
            { label = "Cost",   w = 74, sort = function(e) return e.learnCost or 1e12 end, asc = true,
              text = function(e) return e.learnCost and ((e.learnEst and "~" or "") .. Money(e.learnCost)) or (GRAY .. "?|r") end },
            { label = "Profit", w = 76, sort = function(e) return e.unitProfit or 0 end,
              text = function(e) return Money(e.unitProfit) end },
            { label = "Pays back", w = 62, sort = function(e) return e.payback or 1e12 end, asc = true,
              text = function(e) return e.payback and (e.payback .. " crafts") or (GRAY .. "-|r") end },
        }
        v.defaultSort = { col = 5, desc = true }
    else
        v.cols = {
            { label = "Recipe", w = 172, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.r[4], e.r[10]) .. (e.r[5] > 1 and (" x" .. e.r[5]) or "") end },
            { label = "Craft", w = 44, sort = function(e) return e.crafts end,
              text = function(e) return "|cffffffff" .. e.crafts .. "|r" end },
            { label = "Cost", w = 80, sort = function(e) return e.totalCost end,
              text = function(e) return Money(e.totalCost) end },
            { label = "Profit", w = 88, sort = function(e) return e.score end,
              text = function(e) return Signed(e.totalProfit) .. FG.TrustMark(e.trust) end },
            { label = "Each", w = 70, sort = function(e) return e.unitProfit end,
              text = function(e) return Money(e.unitProfit) end },
            { label = "Time", w = 56, sort = function(e) return e.seconds end,
              text = function(e) return FG.FormatDuration and FG.FormatDuration(e.seconds) or "" end },
        }
        v.defaultSort = { col = 4, desc = true }
    end
    v.build = function(ui, ctx)
        local best = FG:BestCrafts()
        local out = {}
        for _, e in ipairs(learn and best.learn or best.craft) do out[#out + 1] = e end
        return out
    end
    v.tooltip = function(e)
        ReagentTooltip(e, false)
        GameTooltip:AddLine(" ")
        if learn then
            GameTooltip:AddLine("Worth learning", 1, 0.82, 0)
            if e.soon then GameTooltip:AddLine("Needs " .. e.r[3] .. " skill: a little above yours.", 1, 0.6, 0.2, true) end
            if e.first then GameTooltip:AddLine("From: " .. FG.SourceBrief(e.first), 1, 1, 1, true) end
            if e.trainer then GameTooltip:AddLine("Learned from your profession trainer.", 1, 1, 1, true) end
            if e.learnCost then
                GameTooltip:AddDoubleLine("Cost to learn:", (e.learnEst and "~" or "") .. Money(e.learnCost))
            end
            if e.payback then GameTooltip:AddLine("Pays for itself after about " .. e.payback .. " crafts.", 0.7, 0.9, 0.7, true) end
            GameTooltip:AddDoubleLine("Profit per craft:", Money(e.unitProfit))
        else
            GameTooltip:AddLine("Craft today", 1, 0.82, 0)
            GameTooltip:AddDoubleLine("Craft:", "|cffffffff" .. e.crafts .. "|r  (" .. (e.crafts * (e.r[5] or 1)) .. " items)")
            GameTooltip:AddDoubleLine("Materials:", Money(e.totalCost))
            GameTooltip:AddDoubleLine("Expected profit:", Money(e.totalProfit))
            GameTooltip:AddLine(e.proven and "Based on your own sales numbers for this item."
                or "No sales data for this item yet, so it ranks lower: scan more often to learn how fast it sells.", 0.7, 0.7, 0.7, true)
            if e.coveredCrafts and e.coveredCrafts > 0 then
                GameTooltip:AddLine("Your bags already hold materials for " .. e.coveredCrafts .. " crafts.", 0.7, 0.9, 0.7, true)
            end
        end
        GameTooltip:AddLine("Sale value assumes about 15% below the listed price as units sell.", 0.6, 0.6, 0.6, true)
    end
    v.items = RecipeItems
    return v
end

FG.Tabs = {
    { name = "Gathering", dropLabel = "Gathering", subs = {
        { label = "Skinning",   view = skinView },
        { label = "Herbalism",  view = herbView },
        { label = "Mining",     view = mineView },
    } },
    { name = "Crafting", dropLabel = "Profession", subs = {} },
    { name = "Vendor Flips", dropLabel = "Profession", subs = { { label = "All", view = VendorView(nil) } } },
    { name = "Recipes", dropLabel = "Profession", subs = { { label = "All", view = RecipesView(nil) } } },
    { name = "Favor", subs = { { label = "Waylaid", view = CrateView(nil) } } },
    { name = "Training", dropLabel = "Profession", subs = {} },
    { name = "Calculator", calc = true, dropLabel = "Profession", subs = { { label = "All", view = FG.CalcView(nil) } } },
    { name = "Settings", subs = { { label = "General", view = { key = "settings", settings = true } } } },
    -- side tab on the right edge of the window (not part of the bottom tab row)
    { name = "Items", side = true, dropLabel = "Show", tip = "Every item with a saved Auction House price: description, price and sales per day.", subs = {
        { label = "All",      view = { key = "items_all",     itemsView = true, filter = "all" } },
        { label = "Crafted",  view = { key = "items_crafted", itemsView = true, filter = "crafted" } },
        { label = "Recipes",  view = { key = "items_recipes", itemsView = true, filter = "recipes" } },
    } },
    { name = "Profit", side = true, tip = "Track the gold you earn: farming sessions, crafted items and auction sales, with lifetime stats.", subs = {
        { label = "Farming",  view = { key = "profit_farm",  profitView = true, mode = "farm" } },
        { label = "Crafting", view = { key = "profit_craft", profitView = true, mode = "craft" } },
    } },
    { name = "Best Crafts", side = true, dropLabel = "Show", tip = "What to craft today with the recipes you already know, how many to make and what it should bring - and recipes you do not know yet that would have made the list.", subs = {
        { label = "Craft today",    view = BestView("craft") },
        { label = "Worth learning", view = BestView("learn") },
    } },
    { name = "Professions", side = true, dropLabel = "Profession", tip = "Leveling planner: the cheapest way to level every profession, with orange recipes preferred and yellow ones where needed, plus the craft queue.", subs = {} },
}
for _, p in ipairs(D.levelingProfs or {}) do
    table.insert(FG.Tabs[#FG.Tabs].subs, { label = p[2], view = { key = "level_" .. p[1], levelView = true, prof = p[1] } })
end
for _, code in ipairs(FG.PROF_ORDER) do
    table.insert(FG.Tabs[2].subs, { label = FG.PROF[code].name, view = CraftView(code) })
    table.insert(FG.Tabs[3].subs, { label = code == "COOK" and "Cooking" or FG.PROF[code].name, view = VendorView(code) })
    table.insert(FG.Tabs[4].subs, { label = code == "COOK" and "Cooking" or FG.PROF[code].name, view = RecipesView(code) })
    table.insert(FG.Tabs[7].subs, { label = FG.PROF[code].name, view = FG.CalcView(code) })
end
table.insert(FG.Tabs[7].subs, { label = "Queue", button = true, view = FG.CalcView(nil, true) })
table.insert(FG.Tabs[5].subs, { label = "Writs", view = WritView() })
for _, name in ipairs(D.trainingOrder) do
    table.insert(FG.Tabs[6].subs, { label = name, view = TrainingView(name) })
end

---------------------------------------------------------------------------
-- Frame construction
---------------------------------------------------------------------------
local function MakeCheck(name, parent, label, onClick)
    local cb = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local t = _G[name .. "Text"]
    t:SetText(label)
    t:SetFontObject(GameFontHighlightSmall)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    cb.label = t
    return cb
end

function FG:EnsureUI()
    if self.frame then return end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "CapitalismFrame", UIParent, template)
    self.frame = f
    f:SetSize(FRAME_W, FRAME_H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    f:SetScript("OnDragStart", function(s) if not FG.db.lockPos then s:StartMoving() end end)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, rp, x, y = s:GetPoint()
        FG.db.pos = { p, rp, x, y }
    end)
    f:Hide()

    -- header
    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(300, 64)
    header:SetPoint("TOP", f, "TOP", 0, 12)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", header, "TOP", 0, -14)
    title:SetText("Capitalism!")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    -- sub tab buttons
    self.subButtons = {}
    for i = 1, 12 do
        local b = CreateFrame("Button", "CapitalismSub" .. i, f, "UIPanelButtonTemplate")
        b:SetSize(86, 22)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT + (i - 1) * 88, -44)
        b:SetID(i)
        b:SetScript("OnClick", function(s) FG:SelectSub(s:GetID()) end)
        self.subButtons[i] = b
    end

    -- dropdown that replaces the sub tab buttons on tabs with many sub tabs (Professions)
    local dd = CreateFrame("Button", "CapitalismSubDropdown", f, "UIPanelButtonTemplate")
    dd:SetSize(230, 24)
    dd:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT, -42)
    dd:SetText("Choose...")
    -- a real arrow on the right edge says "this opens a menu" more cleanly than a letter in the text
    dd.arrow = dd:CreateTexture(nil, "OVERLAY")
    dd.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")      -- the submenu arrow of WoW's own menus
    dd.arrow:SetRotation(-math.pi / 2)                                       -- turned to point down
    dd.arrow:SetSize(14, 14)
    dd.arrow:SetPoint("RIGHT", dd, "RIGHT", -9, -3)
    -- a pressed WoW button moves its text 1 px right and down; the arrow does the same
    dd:HookScript("OnMouseDown", function(btn)
        if btn:IsEnabled() then
            btn.arrow:ClearAllPoints()
            btn.arrow:SetPoint("RIGHT", btn, "RIGHT", -8, -4)
        end
    end)
    local function ArrowUp(btn)
        btn.arrow:ClearAllPoints()
        btn.arrow:SetPoint("RIGHT", btn, "RIGHT", -9, -3)
    end
    dd:HookScript("OnMouseUp", ArrowUp)
    dd:HookScript("OnHide", ArrowUp)
    local fs = dd:GetFontString()
    if fs then
        fs:ClearAllPoints()
        fs:SetPoint("CENTER", dd, "CENTER", -8, 0)
    end
    dd:SetScript("OnClick", function(btn)
        local tab = FG.Tabs[FG.db.ui.tab]
        if not (tab and UsesDropdown(tab)) then return end
        local items = {}
        for i, sub in ipairs(tab.subs) do
            if not sub.button then
                items[#items + 1] = { text = sub.label, func = function() FG:SelectSub(i) end }
            end
        end
        FG:ShowMenu(btn, tab.dropLabel or "Choose", items)
    end)
    dd:Hide()
    self.subDropdown = dd

    -- solid bordered panel behind the list (hidden on the Calculator tab, which has its own two)
    self.listPanel = FG.CreatePanel(f, 13, 635, 0.04, 0.07, 0.12)

    -- search box
    local search = CreateFrame("EditBox", "CapitalismSearch", f, "InputBoxTemplate")
    search:SetSize(130, 20)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT + 6, -74)
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)
    search:SetScript("OnTextChanged", function(s)
        FG.searchText = (s:GetText() or ""):lower()
        if s.hint then s.hint:SetShown(s:GetText() == "" and not s:HasFocus()) end
        if FG.frame:IsShown() then FG:ApplyView(); FG:UpdateList() end
    end)
    search:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    search.hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    search.hint:SetPoint("LEFT", search, "LEFT", 2, 0)
    search:SetScript("OnEditFocusGained", function(s) s.hint:Hide() end)
    search:SetScript("OnEditFocusLost", function(s) s.hint:SetShown(s:GetText() == "") end)
    self.search = search

    -- check boxes (up to 3, labelled per view)
    self.checks = {}
    for i = 1, 5 do
        local cb = MakeCheck("CapitalismCheck" .. i, f, "", function(checked)
            local c = FG.currentView.checks[i]
            FG.db.ui[c.key] = checked
            if checked and c.off then              -- exclusive filters (Alliance only / Horde only)
                FG.db.ui[c.off] = false
                for j, other in ipairs(FG.currentView.checks) do
                    if other.key == c.off and FG.checks[j] then FG.checks[j]:SetChecked(false) end
                end
            end
            FG:RefreshUI()
        end)
        self.checks[i] = cb
    end

    -- column headers
    self.headers = {}
    for i = 1, MAX_COLS do
        local h = CreateFrame("Button", nil, f)
        h:SetHeight(18)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.text:SetPoint("LEFT", h, "LEFT", 2, 0)
        h.arrow = h:CreateTexture(nil, "OVERLAY")
        h.arrow:SetSize(8, 8)
        h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        h.arrow:SetPoint("LEFT", h.text, "RIGHT", 3, 0)
        h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        h:SetID(i)
        h:SetScript("OnClick", function(s) FG:SortBy(s:GetID()) end)
        self.headers[i] = h
    end

    -- list rows
    local scroll = CreateFrame("ScrollFrame", "CapitalismScroll", f, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT, -122)
    scroll:SetSize(FRAME_W - 2 * LIST_LEFT - 22, NUM_ROWS * ROW_H)
    scroll:SetScript("OnVerticalScroll", function(s, offset)
        FauxScrollFrame_OnVerticalScroll(s, offset, ROW_H, function() FG:UpdateList() end)
    end)
    self.scroll = scroll
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local calcMode = FG.currentView and FG.currentView.calc
        local sb = _G[calcMode and "CapitalismCalcScrollScrollBar" or "CapitalismScrollScrollBar"]
        if sb then sb:SetValue(sb:GetValue() - delta * ROW_H * 3) end
    end)

    self.rows = {}
    for i = 1, NUM_ROWS do
        local row = CreateFrame("Button", nil, f)
        row:SetSize(FRAME_W - 2 * LIST_LEFT - 24, ROW_H)
        row:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT, -122 - (i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.cells = {}
        for c = 1, MAX_COLS do
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            row.cells[c] = fs
        end
        row:SetScript("OnEnter", function(s)
            local e = s.entry
            if e and FG.currentView and FG.currentView.tooltip then
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                FG.currentView.tooltip(e)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(s, button)
            local e = s.entry
            if button == "RightButton" then
                if e then FG:ShowRowMenu(s, e) end
                return
            end
            if e and e.itemId and IsShiftKeyDown() then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(e.itemId)
                if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            elseif e and e.npcId then
                -- a trainer: waypoint, GPS arrow and directions (a boat, a flight...) to the trainer; the zone if we have no position
                if not FG:ShowNPC(e.npcId, e.trainer) then FG:ShowZonesOnMap(e.zones, e.trainer) end
            end
        end)
        self.rows[i] = row
    end

    -- status + footer buttons
    self.statusText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.statusText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", LIST_LEFT + 4, 50)
    self.statusText:SetWidth(FRAME_W - 2 * LIST_LEFT - 10)
    self.statusText:SetJustifyH("LEFT")
    self.statusText:SetWordWrap(false)

    local scanBtn = CreateFrame("Button", "CapitalismFullScan", f, "UIPanelButtonTemplate")
    scanBtn:SetSize(100, 24)
    scanBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", LIST_LEFT, 16)
    scanBtn:SetText("Full Scan")
    scanBtn:SetScript("OnClick", function() FG:StartFullScan() end)
    scanBtn:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Full Scan", 1, 0.82, 0)
        GameTooltip:AddLine("Reads the whole Auction House in one query (the server allows this once every 15 minutes). Prices are then stored by Capitalism!.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    scanBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.scanBtn = scanBtn

    local tabBtn = CreateFrame("Button", "CapitalismTabScan", f, "UIPanelButtonTemplate")
    tabBtn:SetSize(100, 24)
    tabBtn:SetPoint("LEFT", scanBtn, "RIGHT", 6, 0)
    tabBtn:SetText("Scan Tab")
    tabBtn:SetScript("OnClick", function()
        local v = FG.currentView
        if v and v.items then FG:StartTargetedScan(v.items(FG.entries or {})) end
    end)
    tabBtn:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Scan Tab", 1, 0.82, 0)
        GameTooltip:AddLine("Looks up only the items used by the list you are viewing, one by one. Slower than a Full Scan but has no cooldown.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tabBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.tabScanBtn = tabBtn

    local srcBtn = CreateFrame("Button", "CapitalismSource", f, "UIPanelButtonTemplate")
    srcBtn:SetSize(150, 24)
    srcBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -LIST_LEFT, 16)
    srcBtn:SetScript("OnClick", function()
        FG:CycleSource()
        FG:RefreshUI()
    end)
    srcBtn:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Price source (click to change)", 1, 0.82, 0)
        GameTooltip:AddLine("Auto: your own scan or Auctionator, whichever is more recent.", 1, 1, 1, true)
        GameTooltip:AddLine("Own scan: only prices Capitalism! scanned.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Auctionator: its stored prices (if installed).", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:Show()
    end)
    srcBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.sourceBtn = srcBtn

    -- bottom tabs (PanelTabButtonTemplate is the tab style used across this client)
    self.tabButtons = {}
    for i, t in ipairs(FG.Tabs) do
      if not t.side then
        local tab = CreateFrame("Button", "CapitalismFrameTab" .. i, f, "PanelTabButtonTemplate")
        tab:SetID(i)
        if tab.Text then tab.Text:SetText(t.name) else tab:SetText(t.name) end
        if i == 1 then
            tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 14, 3)
        else
            tab:SetPoint("TOPLEFT", self.tabButtons[i - 1], "TOPRIGHT", 1, 0)
        end
        tab:SetScript("OnClick", function(s) FG:SelectTab(s:GetID()) end)
        pcall(function() if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end end)
        self.tabButtons[i] = tab
      end
    end

    -- side tabs on the right edge of the window (Items, Profit)
    self.sideTabs = {}
    local sideN = 0
    for idx, t in ipairs(FG.Tabs) do
        if t.side then
            sideN = sideN + 1
            -- styled like the bottom tabs: dark panel, gold text, brighter gold border when selected
            local sb = CreateFrame("Button", "CapitalismSideTab" .. sideN, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
            sb:SetSize(74, 34)
            sb:SetPoint("TOPLEFT", f, "TOPRIGHT", -6, -50 - (sideN - 1) * 38)
            sb:SetFrameLevel(f:GetFrameLevel() + 6)
            sb:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = false, edgeSize = 14,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            sb.text = sb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            sb.text:SetPoint("CENTER", sb, "CENTER", 2, 0)
            sb.text:SetText(t.name)
            sb.tip = t.tip
            function sb:SetActive(on)
                self.active = on
                if on then
                    self:SetBackdropColor(0.22, 0.15, 0.05, 1)
                    self:SetBackdropBorderColor(1, 0.82, 0, 1)
                    self.text:SetTextColor(1, 1, 1)
                else
                    self:SetBackdropColor(0.08, 0.05, 0.03, 0.97)
                    self:SetBackdropBorderColor(0.6, 0.45, 0.15, 1)
                    self.text:SetTextColor(1, 0.82, 0)
                end
            end
            sb:SetActive(false)
            sb:SetID(idx)
            sb:SetScript("OnEnter", function(s2)
                if not s2.active then s2:SetBackdropColor(0.16, 0.1, 0.04, 1) end
                GameTooltip:SetOwner(s2, "ANCHOR_RIGHT")
                GameTooltip:AddLine(FG.Tabs[s2:GetID()].name, 1, 0.82, 0)
                if s2.tip then GameTooltip:AddLine(s2.tip, 1, 1, 1, true) end
                GameTooltip:Show()
            end)
            sb:SetScript("OnLeave", function(s2)
                if not s2.active then s2:SetBackdropColor(0.08, 0.05, 0.03, 0.97) end
                GameTooltip:Hide()
            end)
            sb:SetScript("OnClick", function(s2) FG:SelectTab(s2:GetID()) end)
            self.sideTabs[idx] = sb
        end
    end

    self:BuildCalcUI(f)
    self:BuildSettingsUI(f)
    self:BuildItemsUI(f)
    self:BuildProfitUI(f)
    self:BuildLevelUI(f)
    self:CreateAuctionHouseButton()
    self:ApplyPosition()

    -- data notice
    StaticPopupDialogs["CAPITALISM_NEEDS_DATA"] = {
        text = "|cffffd100Capitalism!|r needs Auction House data to show live profits.\n\nClick |cffffffffScan Now|r to run a Full Scan (allowed once every 15 minutes), or scan with Auctionator. Prices always come from your own scans.",
        button1 = "Scan Now",
        button2 = "Later",
        OnAccept = function() FG:StartFullScan() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    self:SelectTab(self.db.ui.tab or 1, true)
end

function FG:CreateAuctionHouseButton()
    local ah = AHFrame()
    if self.ahButton or not ah then return end
    local b = CreateFrame("Button", "CapitalismAHButton", ah, "UIPanelButtonTemplate")
    b:SetSize(104, 20)
    b:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -34, -4)
    b:SetFrameLevel(ah:GetFrameLevel() + 20)
    b:SetText("Capitalism!")
    b:SetScript("OnClick", function() FG:ToggleUI() end)
    self.ahButton = b
end

function FG:ApplyPosition()
    local f = self.frame
    if not f then return end
    f:ClearAllPoints()
    local p = self.db.pos
    if p and p[1] then
        f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    elseif AHFrame() and self.ahOpen and not self.standalone then
        f:SetPoint("TOPLEFT", AHFrame(), "TOPRIGHT", 0, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
    end
end

function FG:ResetPosition()
    self.db.pos = nil
    self:ApplyPosition()
end

---------------------------------------------------------------------------
-- Tab / sub tab selection
---------------------------------------------------------------------------
function FG:SelectTab(i, skipRefresh)
    local tab = FG.Tabs[i] or FG.Tabs[1]
    self.db.ui.tab = FG.Tabs[i] and i or 1
    for n, tb in ipairs(self.tabButtons or {}) do
        if n == self.db.ui.tab then
            if PanelTemplates_SelectTab then PanelTemplates_SelectTab(tb) end
        else
            if PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tb) end
        end
    end
    for idx, sb in pairs(self.sideTabs or {}) do sb:SetActive(idx == self.db.ui.tab) end
    local subs = tab.subs
    -- size each button to its text (long names like Leatherworking), shrinking the padding so the
    -- whole row always fits inside the window
    local textW, count, sumText = {}, 0, 0
    for n, b in ipairs(self.subButtons) do
        local s = subs[n]
        if s then
            b:SetText(s.label)
            local fs = b:GetFontString()
            textW[n] = fs and fs:GetStringWidth() or 60
            count = count + 1
            sumText = sumText + textW[n]
        end
    end
    local gap = 2
    local avail = FRAME_W - 2 * LIST_LEFT - 6
    if count > 9 then
        -- many sub tabs (Training): two rows of equally sized buttons with the full names
        local perRow = math.ceil(count / 2)
        local w = math.floor((avail - gap * (perRow - 1)) / perRow)
        for n, b in ipairs(self.subButtons) do
            if textW[n] then
                local row, col = math.floor((n - 1) / perRow), (n - 1) % perRow
                b:SetWidth(w)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", self.frame, "TOPLEFT", LIST_LEFT + col * (w + gap), -42 - row * 24)
                b:Show()
            else
                b:Hide()
            end
        end
        self.subShift = 24
    else
        self.subShift = 0
    local pad = count > 0 and math.floor((avail - sumText - gap * (count - 1)) / count) or 28
    pad = math.max(8, math.min(28, pad))
    local subX = LIST_LEFT
    for n, b in ipairs(self.subButtons) do
        if textW[n] then
            local w = math.ceil(textW[n] + pad)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self.frame, "TOPLEFT", subX, -44)
            subX = subX + w + gap
            b:Show()
        else
            b:Hide()
        end
    end
    end
    if self.subDropdown then
        local useDrop = UsesDropdown(tab)
        self.subDropdown:SetShown(useDrop and true or false)
        if useDrop then
            self.subShift = 0
            -- the dropdown replaces the buttons, except sub tabs flagged button (Calculator > Queue)
            local x = LIST_LEFT + 238
            for n, b in ipairs(self.subButtons) do
                local s = subs[n]
                if s and s.button then
                    b:SetWidth(76)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -43)
                    b:Show()
                    x = x + 78
                else
                    b:Hide()
                end
            end
        end
    end
    local sub = self.db.ui.sub[self.db.ui.tab] or 1
    if not subs[sub] then sub = 1 end
    self.db.ui.sub[self.db.ui.tab] = sub
    self:SelectSub(sub, skipRefresh)
end

function FG:SelectSub(n, skipRefresh)
    local tab = FG.Tabs[self.db.ui.tab]
    local sub = tab.subs[n] or tab.subs[1]
    self.db.ui.sub[self.db.ui.tab] = tab.subs[n] and n or 1
    for i, b in ipairs(self.subButtons) do
        if i == self.db.ui.sub[self.db.ui.tab] then b:LockHighlight() else b:UnlockHighlight() end
    end
    if self.subDropdown and UsesDropdown(tab) then
        local idx = self.db.ui.sub[self.db.ui.tab]
        self.dropChoice = self.dropChoice or {}
        if not sub.button then self.dropChoice[self.db.ui.tab] = idx end
        local ci = self.dropChoice[self.db.ui.tab]
        if not (ci and tab.subs[ci]) then
            ci = 1
            for i, s2 in ipairs(tab.subs) do
                if not s2.button then ci = i; break end
            end
        end
        self.subDropdown:SetText((tab.dropLabel or "View") .. ": " .. tab.subs[ci].label)
    end
    self.currentView = sub.view
    self:LayoutView()
    self.search:SetText("")
    self.searchText = ""
    if not skipRefresh then self:RefreshUI() end
end

function FG:LayoutView()
    local v = self.currentView
    local f = self.frame

    if self.listPanel then self.listPanel:SetShown(not (v.calc or v.settings or v.itemsView or v.profitView or v.levelView)) end
    self:ItemsHide()
    self:ProfitHide()
    self:LevelHide()
    if v.levelView then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcHide()
        self:SettingsHide()
        self:LevelShow(v)
        return
    end
    if v.profitView then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcHide()
        self:SettingsHide()
        self:ProfitShow(v)
        return
    end
    if v.itemsView then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcHide()
        self:SettingsHide()
        self:ItemsShow()
        return
    end
    if v.settings then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcHide()
        self:SettingsShow()
        return
    end
    self:SettingsHide()
    if v.calc then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcLayout(v)
        return
    end
    self:CalcHide()
    self.search:Show()
    self.scroll:Show()

    -- a second row of sub tabs pushes the whole list down
    local shift = self.subShift or 0
    self.visRows = NUM_ROWS - math.ceil(shift / ROW_H)
    self.search:ClearAllPoints()
    self.search:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT + 6, -74 - shift)
    self.scroll:ClearAllPoints()
    self.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT, -122 - shift)
    self.scroll:SetSize(FRAME_W - 2 * LIST_LEFT - 22, self.visRows * ROW_H)
    for i, row in ipairs(self.rows) do
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT, -122 - shift - (i - 1) * ROW_H)
    end
    if self.listPanel then
        self.listPanel:ClearAllPoints()
        self.listPanel:SetPoint("TOPLEFT", f, "TOPLEFT", 13, -68 - shift)
        self.listPanel:SetHeight(398 - shift)
    end

    self.search.hint:SetText(v.search or "Search...")
    self.search.hint:SetShown(self.search:GetText() == "")

    -- check boxes
    local x = LIST_LEFT + 150
    for i, cb in ipairs(self.checks) do
        local c = v.checks and v.checks[i]
        if c then
            cb.label:SetText(c.label)
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", f, "TOPLEFT", x, -72 - shift)
            cb:SetChecked(self.db.ui[c.key] and true or false)
            cb:Show()
            x = x + 22 + cb.label:GetStringWidth() + 12
        else
            cb:Hide()
        end
    end

    -- columns
    local offset = v.icons and 22 or 0
    local colX = 0
    self.colX = {}
    for i = 1, MAX_COLS do
        local col = v.cols[i]
        local h = self.headers[i]
        if col then
            local x0 = colX + (i == 1 and offset or 0)
            self.colX[i] = x0
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT + colX, -102 - shift)
            h:SetWidth(col.w + (i == 1 and offset or 0))
            h.text:SetText(col.label)
            h:Show()
            colX = colX + col.w + (i == 1 and offset or 0)
        else
            h:Hide()
        end
    end
    for _, row in ipairs(self.rows) do
        row.icon:SetShown(v.icons and true or false)
        for i = 1, MAX_COLS do
            local col = v.cols[i]
            local fs = row.cells[i]
            if col then
                fs:ClearAllPoints()
                local x0 = 0
                for k = 1, i - 1 do x0 = x0 + v.cols[k].w end
                x0 = x0 + offset
                if i == 1 then x0 = offset end
                fs:SetPoint("LEFT", row, "LEFT", x0 + 3, 0)
                fs:SetWidth(col.w - 6)
                fs:Show()
            else
                fs:Hide()
            end
        end
    end
end

function FG:SortBy(colIndex)
    local key = self.currentView.key
    local s = self.db.ui.sort[key]
    -- three clicks: the column's first direction, the other direction, then no sort chosen (the list's own order)
    local first = not self.currentView.cols[colIndex].asc
    if not s or s.col ~= colIndex then
        self.db.ui.sort[key] = { col = colIndex, desc = first }
    elseif s.desc == first then
        s.desc = not first
    else
        self.db.ui.sort[key] = nil
    end
    self:ApplyView()
    self:UpdateList()
end

---------------------------------------------------------------------------
-- Building and displaying the list
---------------------------------------------------------------------------
function FG:RefreshUI()
    if not self.frame or not self.frame:IsShown() or not self.currentView then return end
    self:RefreshSkills()
    if self.currentView.levelView then
        self:LevelUpdate()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    if self.currentView.profitView then
        self:ProfitUpdate()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    if self.currentView.itemsView then
        self:ItemsUpdate()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    if self.currentView.settings then
        self:SettingsRefresh()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    if self.currentView.calc then
        self:CalcUpdate()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    self.ctx = {
        skinning = self:SkillRank(FG.LINE.Skinning),
        prof = {},
    }
    for code, p in pairs(FG.PROF) do self.ctx.prof[code] = self:SkillRank(p.line) end
    self.base = self.currentView.build(self.db.ui, self.ctx) or {}
    if self.db.hideThin then                                  -- Settings: hide items whose price is not a market price
        local kept = {}
        for _, e in ipairs(self.base) do
            if not e.trust then kept[#kept + 1] = e end
        end
        self.base = kept
    end
    self:ApplyView()
    self:UpdateList()
    self:UpdateStatus()
    self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
end

-- search filter + sort over the built list
function FG:ApplyView()
    local v = self.currentView
    if not v or not v.cols or #v.cols == 0 or not self.base then return end
    local list = {}
    local q = self.searchText or ""
    for _, e in ipairs(self.base) do
        if q == "" or (e.name and e.name:lower():find(q, 1, true)) then list[#list + 1] = e end
    end
    local s = self.db.ui.sort[v.key] or v.defaultSort
    local col = v.cols[s.col] or v.cols[1]
    local keyf, desc = col.sort, s.desc
    table.sort(list, function(a, b)
        local ka, kb = keyf(a), keyf(b)
        if ka == kb then return (a.name or "") < (b.name or "") end
        if type(ka) ~= type(kb) then return tostring(ka) < tostring(kb) end
        if desc then return ka > kb end
        return ka < kb
    end)
    self.entries = list
    for i, h in ipairs(self.headers) do
        if v.cols[i] then
            if i == s.col then
                h.arrow:Show()
                if desc then h.arrow:SetTexCoord(0, 0.5625, 1, 0) else h.arrow:SetTexCoord(0, 0.5625, 0, 1) end
            else
                h.arrow:Hide()
            end
        end
    end
end

function FG:UpdateList()
    local entries = self.entries or {}
    local v = self.currentView
    if not v then return end
    if v.settings then return end
    if v.levelView then self:LevelUpdate(); return end
    if v.profitView then self:ProfitUpdate(); return end
    if v.itemsView then self:ItemsUpdate(); return end
    if v.calc then self:CalcUpdate(); return end
    local vis = self.visRows or NUM_ROWS
    FauxScrollFrame_Update(self.scroll, #entries, vis, ROW_H)
    local offset = FauxScrollFrame_GetOffset(self.scroll)
    for i, row in ipairs(self.rows) do
        local e = (i <= vis) and entries[offset + i] or nil
        if e then
            row.entry = e
            if v.icons and e.itemId then row.icon:SetTexture(FG:ItemIcon(e.itemId)) end
            for c, col in ipairs(v.cols) do
                row.cells[c]:SetText(col.text(e, self.ctx or {}))
            end
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
    if #entries == 0 then
        self.emptyText = self.emptyText or self.listPanel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        self.emptyText:SetPoint("CENTER", self.frame, "CENTER", 0, 20)
        self.emptyText:SetWidth(420)
        self.emptyText:SetText(self:HasLiveData() and "Nothing to show with the current filters and prices."
            or "No price data yet. Run a Full Scan (button below) or use Auctionator, then this list fills in.")
        self.emptyText:Show()
    elseif self.emptyText then
        self.emptyText:Hide()
    end
end

function FG:UpdateStatus()
    if not self.statusText then return end
    local text
    if self.scan then
        text = "|cffffd100" .. (self.status or "Scanning...") .. "|r"
    else
        local n = self.entries and #self.entries or 0
        local noun = "entries"
        if self.currentView and self.currentView.calc then
            n = self.calcList and #self.calcList or 0
            noun = "recipes"
        end
        text = string.format("%d %s   |   Prices: %s", n, noun, self:SourceDescription())
        if self.currentView and self.currentView.settings then text = "Settings   |   Prices: " .. self:SourceDescription() end
        if self.currentView and self.currentView.profitView then
            text = "Profit tracker   |   Prices: " .. self:SourceDescription()
        end
        if self.currentView and self.currentView.levelView then
            text = "Leveling planner   |   Prices: " .. self:SourceDescription()
        end
        if self.currentView and self.currentView.itemsView then
            text = string.format("%d items   |   Prices: %s", self.itemsList and #self.itemsList or 0, self:SourceDescription())
        end
        if self.status and self.status ~= "" then text = text .. "   |   " .. self.status end
    end
    self.statusText:SetText(text)
    if self.scanBtn then
        if self.scan then self.scanBtn:Disable(); self.tabScanBtn:Disable()
        else self.scanBtn:Enable(); self.tabScanBtn:Enable() end
    end
end

function FG:OnItemInfo()
    if self.itemInfoPending or not (self.frame and self.frame:IsShown()) then return end
    self.itemInfoPending = true
    C_Timer.After(0.4, function()
        FG.itemInfoPending = false
        if FG.frame and FG.frame:IsShown() then FG:UpdateList() end
    end)
end

---------------------------------------------------------------------------
-- Auction house show/hide
---------------------------------------------------------------------------
function FG:ToggleUI(anywhere)
    if not self.ahOpen and not anywhere then
        self:Print("Open the Auction House to use Capitalism!, or type /cap to open it anywhere.")
        return
    end
    self:EnsureUI()
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self.standalone = not self.ahOpen
        self:ApplyPosition()
        self.frame:Show()
        self:RefreshUI()
    end
end

function FG:OnAuctionHouseShow()
    self.ahOpen = true
    if not (self.frame and self.frame:IsShown()) then self.standalone = false end
    self.dataNoticeShown = false
    -- the Blizzard AH frame may not exist yet at the instant the event fires
    C_Timer.After(0, function()
        if not FG.ahOpen then return end
        FG:EnsureUI()
        FG:CreateAuctionHouseButton()
        FG:ApplySettings()
        FG:ApplyPosition()
        if FG.db.autoShow then
            FG.frame:Show()
            FG:RefreshUI()
        end
        if not FG:HasLiveData() and not FG.dataNoticeShown and FG.db.noDataPopup then
            FG.dataNoticeShown = true
            FG:Print("No price data yet. Click |cffffffffScan Now|r in the window (or use Auctionator's scan) to fill the price columns.")
            StaticPopup_Show("CAPITALISM_NEEDS_DATA")
        elseif FG:HasLiveData() and not FG.db.scanTime then
            FG:Print("Using Auctionator prices. Click 'Full Scan' to store your own.")
        end
    end)
end

function FG:OnAuctionHouseClosed()
    self.ahOpen = false
    if self.frame and not self.standalone then self.frame:Hide() end
    if StaticPopup_Hide then StaticPopup_Hide("CAPITALISM_NEEDS_DATA") end
    if self.scan then
        self.scan = nil
        self.updater:Hide()
        self:SetStatus("Scan cancelled: the Auction House was closed.")
    end
end
