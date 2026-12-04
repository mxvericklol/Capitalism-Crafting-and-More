-- Capitalism!: the list definitions (columns, filters, rows and tooltips) of the Economy page's Gathering, Crafting, Vendor flips
-- and Recipes sections. Each view: build(ui, ctx) -> entries, cols, checks, tooltip, items.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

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
    if tag == "craft" then return " |cff7fd07f(you make it)|r" end
    return ""
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------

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
    search = L["Search mob..."],
    checks = {
        { key = "onlySkill",    label = L["Only mobs I can skin"] },
        { key = "hideElites",   label = L["Hide elites"] },
        { key = "hideDungeons", label = L["Hide dungeons/raids"] },
    },
    cols = {
        { label = L["Mob"],       w = 190, sort = function(e) return e.name:lower() end, asc = true,
          text = function(e) return e.name .. (e.elite and " |cffff8800[Elite]|r" or "") .. (e.dungeon and FG.InstanceMark() or "") end },
        { label = L["Lvl"],       w = 42, sort = function(e) return e.m[3] end,
          text = function(e) return e.m[2] == e.m[3] and tostring(e.m[3]) or (e.m[2] .. "-" .. e.m[3]) end },
        { label = L["Skill"],     w = 42, sort = function(e) return e.skill end,
          text = function(e, ctx) return SkillText(e.skill, ctx.skinning) end },
        { label = L["Where"],     w = 150, sort = function(e) return FG:ZoneName(e.m[4][1] or 0):lower() end, asc = true,
          text = function(e) return FG:ZoneList(e.m[4], 1) .. (#e.m[4] > 1 and (" +" .. (#e.m[4] - 1)) or "") end },
        { label = L["Gold/skin"], w = 92, sort = function(e) return e.ev end,
          text = function(e) return Money(e.ev, e.snap) end },
        { label = L["Scarce"],    w = 70, sort = function(e) return e.scarce end,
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
    GameTooltip:AddLine(L["Zones: "] .. FG:ZoneList(m[4], 6), 0.7, 0.9, 1, true)
    if e.elite then GameTooltip:AddLine(L["Elite mob"], 1, 0.55, 0) end
    if e.dungeon then GameTooltip:AddLine(L["Found in a dungeon or raid"], 0.4, 0.8, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Skin drops (rate x average stack, after AH cut):"], 1, 0.82, 0)
    for _, d in ipairs(e.drops) do
        local name = FG:ItemName(d.id)
        if FG.SCARCE[d.id] then name = name .. " |cffff66ff[Scarce]|r" end
        GameTooltip:AddDoubleLine(
            string.format("%s  %.1f%% x%.1f", name, d.rate * 100, d.stack),
            Money(d.value, d.tag == "snap"))
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(L["Value per skin:"], Money(e.ev, e.snap))
    GameTooltip:AddLine(string.format("Sample: %d skinnings on Wowhead", m[6]), 0.6, 0.6, 0.6)
    GameTooltip:AddLine(L["Right-click: show on the map"], 0.5, 1, 0.5)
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
        search = L["Search..."],
        checks = { { key = "onlySkill", label = L["Only what I can gather"] } },
        cols = {
            { label = label, w = 186, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.id) .. (e.bonus and " |cff88aaff(bonus drop)|r" or "") end },
            { label = L["Skill"], w = 44, sort = function(e) return e.skill end,
              text = function(e, ctx) return SkillText(e.skill, ctx.gather) end },
            { label = L["Price"], w = 100, sort = function(e) return e.price or 0 end,
              text = function(e) return Money(e.price, e.snap) .. FG.TrustMark(e.trust) end },
            { label = L["Listed"], w = 56, sort = function(e) return e.listed or 0 end,
              text = function(e) return e.listed and tostring(e.listed) or (GRAY .. "-|r") end },
            { label = L["Where"], w = 180, sort = function(e) return FG:ZoneName(e.zones[1] or 0):lower() end, asc = true,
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
        FG.ItemTipHead(e.id)
        GameTooltip:AddDoubleLine(L["Price:"], Money(e.price, e.snap))
        if e.trust then
            GameTooltip:AddLine(FG.TrustText(e.trust, e.listed) or "", 1, 0.7, 0.2, true)
        end
        if e.listed then GameTooltip:AddDoubleLine(L["Listed on AH:"], tostring(e.listed)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Where it comes from (drop chance per node):"], 1, 0.82, 0)
        for i, o in ipairs(e.objs) do
            if i > 8 then break end
            GameTooltip:AddDoubleLine(
                string.format("%s  |cffcccccc(%s %d)|r", o[1], skillName, o[2]),
                string.format("%.1f%%", o[4] * 100))
            GameTooltip:AddLine("   " .. FG:ZoneList(o[3], 5), 0.7, 0.9, 1, true)
        end
        if e.bonus then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Bonus drop: only found while gathering other nodes."], 0.55, 0.7, 1, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: take me there (waypoint, arrow and directions)"], 0.5, 1, 0.5)
        GameTooltip:AddLine(L["Right-click: show the zone on the map"], 0.5, 1, 0.5)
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

-- The top of an Economy row's tooltip: the game's own tooltip of the item (its stats), then a blank line, then the market lines the
-- view adds. Only for an item the client already has: an item it still has to load redraws the tooltip when it arrives, which would
-- wipe the market lines, so that one shows its name (and is asked for, for the next time). The add-on's own price lines on item
-- tooltips (Tooltip.lua) are left out here: the view's lines say the same and more.
function FG.ItemTipHead(id, nameLine, r, g, b)
    local cached = id and (C_Item and C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(id))
    if id and cached == nil and FG.GetItemInfo then cached = FG.GetItemInfo(id) ~= nil end
    if cached then
        FG.tipItemOnly = true
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id)
        FG.tipItemOnly = nil
        if ok and GameTooltip:NumLines() > 0 then
            GameTooltip:AddLine(" ")
            return true
        end
    elseif id and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
    GameTooltip:AddLine(nameLine or (id and FG:ItemName(id)) or "?", r or 1, g or 1, b or 1)
    return false
end

-- ---- Crafting / vendor flips ------------------------------------------------
local function ReagentTooltip(e, vendorMode)
    local r = e.r
    FG.ItemTipHead(r[4], FG:ColoredItemName(r[4], r[10]))
    local prof = FG.PROF[r[2]]
    GameTooltip:AddLine(string.format("%s - skill %d%s", prof and prof.name or r[2], r[3],
        r[5] > 1 and ("   (makes " .. r[5] .. ")") or ""), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Materials (buy on the Auction House):"], 1, 0.82, 0)
    for _, l in ipairs(e.lines) do
        GameTooltip:AddDoubleLine(
            string.format("%dx %s%s", l.qty, FG:ItemName(l.id), ReagentNote(l.tag)),
            Money(l.price * l.qty) .. L["  |cff999999("] .. FG.FormatMoney(l.price, true) .. L[" ea)|r"])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(L["Total material cost:"], Money(e.cost, e.snap))
    if vendorMode then
        GameTooltip:AddDoubleLine(L["Vendor sell price"] .. (r[5] > 1 and (" x" .. r[5]) or "") .. ":", Money(e.vendor))
        GameTooltip:AddDoubleLine(L["Instant profit:"], Signed(e.vprofit))
        if e.sell then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["For comparison, AH sale (after cut):"], Money(e.sell))
        end
    else
        GameTooltip:AddDoubleLine(L["AH price"] .. (r[5] > 1 and (" x" .. r[5]) or "") .. ":",
            Money(e.ahUnit and e.ahUnit * r[5] or nil, e.snap))
        GameTooltip:AddDoubleLine(L["After AH cut:"], Money(e.sell))
        if e.trust then
            GameTooltip:AddLine(FG.TrustText(e.trust, e.listed), 1, 0.7, 0.2, true)
        end
        GameTooltip:AddDoubleLine(L["Profit:"], Signed(e.profit))
        if e.perDay then
            GameTooltip:AddLine(string.format("Up to %s sold per day (estimated from your scans)", FG.FormatPerDay(e.perDay)), 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine(L["Sales per day: needs two Full Scans a few hours apart"], 0.6, 0.6, 0.6)
        end
        GameTooltip:AddDoubleLine(L["Vendor would pay:"], Money(e.vendor))
    end
    if FG.IsCooldownCraft and FG.IsCooldownCraft(r) then
        GameTooltip:AddLine(L["Cooldown craft: you can make one per cooldown."], 1, 0.6, 0.2)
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
                        -- (with "Hide unprofitable" off, also the ones with no Auction House price yet: Sells shows -)
                        keep = not ui.hideLosses or (e.profit ~= nil and e.profit > 0)
                    else
                        keep = (not ui.hideLosses) or e.vprofit > 0
                    end
                    if keep and ui.onlySkill then
                        local rank = FG:SkillRank(FG.PROF[r[2]].line)
                        if rank and r[3] > rank then keep = false end
                    end
                    if keep then
                        e.name = D.names[r[4]] or FG:ItemName(r[4])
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
        key = "craft_" .. (profCode or "ALL"),
        icons = true,
        search = L["Search recipe..."],
        checks = {
            { key = "onlySkill",  label = L["Only my skill level"] },
            { key = "hideLosses", label = L["Hide unprofitable"] },
            { key = "learnedFirst", label = L["Learned recipes first"] },
        },
        cols = {
            { label = L["Recipe"], w = 168, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.r[4], e.r[10]) .. (e.r[5] > 1 and (" x" .. e.r[5]) or "") end },
            { label = L["Skill"],  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[profCode or e.r[2]]) end },
            { label = L["Cost"],   w = 86, sort = function(e) return e.cost end,
              text = function(e) return Money(e.cost) end },
            { label = L["Sells"],  w = 86, sort = function(e) return e.sell or 0 end,
              text = function(e) return Money(e.sell, e.snap) .. FG.TrustMark(e.trust) end },
            { label = L["Profit"], w = 90, sort = function(e) return e.profit or -1e12 end,
              text = function(e) return Signed(e.profit, e.snap) end },
            { label = L["Margin"], w = 50, sort = function(e) return e.margin or -1e12 end,
              text = function(e) return Percent(e.margin) end },
            { label = L["/day"],   w = 42, sort = function(e) return e.perDay or 0 end,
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
        search = L["Search recipe..."],
        checks = {
            { key = "onlySkill",  label = L["Only my skill level"] },
            { key = "hideLosses", label = L["Hide unprofitable"] },
            { key = "learnedFirst", label = L["Learned recipes first"] },
        },
        cols = {
            { label = L["Recipe"], w = 170, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.r[4], e.r[10]) .. (e.r[5] > 1 and (" x" .. e.r[5]) or "") end },
            { label = L["Prof"],   w = 46, sort = function(e) return e.r[2] end, asc = true,
              text = function(e) return e.r[2] end },
            { label = L["Skill"],  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[e.r[2]]) end },
            { label = L["Cost"],   w = 86, sort = function(e) return e.cost end,
              text = function(e) return Money(e.cost) end },
            { label = L["Vendor"], w = 86, sort = function(e) return e.vendor end,
              text = function(e) return Money(e.vendor) end },
            { label = L["Profit"], w = 90, sort = function(e) return e.vprofit end,
              text = function(e) return Signed(e.vprofit, e.snap) end },
            { label = L["Margin"], w = 46, sort = function(e) return e.vmargin end,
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
    FG.ItemTipHead(e.itemId, FG:ColoredItemName(e.itemId, 2))
    local prof = FG.PROF[r[2]]
    GameTooltip:AddLine(string.format("Teaches %s  (%s skill %d)", D.names[r[4]] or "?", prof and prof.name or r[2], r[3]),
        0.8, 0.8, 0.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(L["AH price:"], Money(e.price, e.snap))
    if e.trust then GameTooltip:AddLine(FG.TrustText(e.trust, e.listed), 1, 0.7, 0.2, true) end
    GameTooltip:AddDoubleLine(L["After AH cut:"], Money(e.net, e.snap))
    if e.perDay then
        GameTooltip:AddDoubleLine(L["Sold per day (up to):"], FG.FormatPerDay(e.perDay) .. L[" |cff999999(from your scans)|r"])
        GameTooltip:AddDoubleLine(L["Estimated gold per day:"], Money(math.floor(e.net * e.perDay)))
    end
    if e.listed then GameTooltip:AddDoubleLine(L["Listed on AH:"], tostring(e.listed)) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Where it comes from:"], 1, 0.82, 0)
    for i, src in ipairs(e.srcs) do
        if i > 6 then break end
        GameTooltip:AddLine(FG.SourceRowText(src.s, src.fac), 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Right-click: recipe location, map and Calculator"], 0.5, 1, 0.5)
end

local function RecipesView(profCode)
    local v = {
        key = "recipes_" .. (profCode or "ALL"),
        icons = true,
        search = L["Search recipe..."],
        checks = {
            { key = "onlySkill", label = L["Only my skill level"] },
            { key = "onlyDrops", label = L["Drops only"] },
        },
        cols = {
            { label = L["Recipe"], w = 170, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.itemId, 2) end },
            { label = L["Skill"],  w = 38, sort = function(e) return e.r[3] end,
              text = function(e, ctx) return SkillText(e.r[3], ctx.prof and ctx.prof[e.r[2]]) end },
            { label = L["Source"], w = 162, sort = function(e) return e.first and e.first[3]:lower() or "" end, asc = true,
              text = function(e) return e.first and FG.SourceBrief(e.first) or (GRAY .. "-|r") end },
            { label = L["Price"],  w = 92, sort = function(e) return e.price end,
              text = function(e) return Money(e.price, e.snap) .. FG.TrustMark(e.trust) end },
            { label = L["/day"],   w = 48, sort = function(e) return e.perDay or 0 end,
              text = function(e) return e.perDay and FG.FormatPerDay(e.perDay) or (GRAY .. "-|r") end },
            { label = L["Listed"], w = 48, sort = function(e) return e.listed or 0 end,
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

-- the sections of the Economy page, by number (Modern/Economy.lua: tab = 1..4)
FG.Tabs = {
    { name = "Gathering", subs = {
        { label = L["Skinning"],   view = skinView },
        { label = L["Herbalism"],  view = herbView },
        { label = L["Mining"],     view = mineView },
    } },
    { name = "Crafting", subs = {} },
    { name = "Flips", subs = {} },                                  -- (filled below, once FlipView is defined)
    { name = "Recipes", subs = { { label = L["All"], view = RecipesView(nil) } } },
}
for _, code in ipairs(FG.PROF_ORDER) do
    table.insert(FG.Tabs[2].subs, { label = FG.PROF[code].name, view = CraftView(code) })
    if not FG.PROF[code].key and code ~= "ENCH" then      -- (the professions added from the leveling data have no pattern list)
        table.insert(FG.Tabs[4].subs, { label = code == "COOK" and L["Cooking"] or FG.PROF[code].name, view = RecipesView(code) })
    end
end

-- ---- My bags: the best use of everything you carry (Disenchant.lua) ----------
local USE = { disenchant = "|cffb48cffDisenchant|r", auction = "|cff4dd08aAuction|r", vendor = "|cffffd24dVendor|r", keep = GRAY .. "Keep|r" }
local function BagView()
    local v = {
        key = "bags",
        icons = true,
        search = L["Search item..."],
        checks = { { key = "bagsHideKeep", label = L["Hide what to keep"] } },
        cols = {
            { label = L["Item"], w = 176, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.itemId) .. (e.count > 1 and (" x" .. e.count) or "") end },
            { label = L["Best use"], w = 76, sort = function(e) return e.use.action end, asc = true,
              text = function(e) return USE[e.use.action] or e.use.action end },
            { label = L["Worth"], w = 86, sort = function(e) return e.use.value * e.count end,
              text = function(e) return Money(e.use.value * e.count) end },
            { label = L["Vendor"], w = 78, sort = function(e) return e.use.vendor end,
              text = function(e) return e.use.vendor > 0 and Money(e.use.vendor) or (GRAY .. "-|r") end },
            { label = L["Auction"], w = 78, sort = function(e) return e.use.ah or 0 end,
              text = function(e) return e.use.ah and Money(e.use.ah) or (GRAY .. "-|r") end },
            { label = L["Disenchant"], w = 82, sort = function(e) return e.use.de or 0 end,
              text = function(e) return e.use.de and ((e.use.canDE and "" or GRAY) .. Money(e.use.de) .. (e.use.canDE and "" or "|r")) or (GRAY .. "-|r") end },
        },
        defaultSort = { col = 3, desc = true },
    }
    v.build = function(ui)
        local out = {}
        for _, e in ipairs(FG.BagAdvice and FG.BagAdvice() or {}) do
            if not (ui.bagsHideKeep and e.use.action == "keep") then
                e.itemId = e.id
                e.name = FG:ItemName(e.id) or ("Item " .. e.id)
                out[#out + 1] = e
            end
        end
        return out
    end
    v.tooltip = function(e)
        FG.ItemTipHead(e.itemId, FG:ColoredItemName(e.itemId))
        local u = e.use
        GameTooltip:AddDoubleLine(L["Best use:"], USE[u.action] or u.action)
        GameTooltip:AddDoubleLine(L["Vendor pays (each):"], u.vendor > 0 and Money(u.vendor) or "-")
        GameTooltip:AddDoubleLine(L["Auction House, after the cut:"], u.ah and Money(u.ah) or "-")
        GameTooltip:AddDoubleLine(L["Disenchant (about):"], u.de and Money(u.de) or "-")
        local res = FG.DisenchantResults and FG.DisenchantResults(e.itemId)
        if res then
            for _, r in ipairs(res) do
                GameTooltip:AddDoubleLine(("   %d%% %s x%s"):format(math.floor(r[2] * 100 + 0.5), FG:ItemName(r[1]), r[3]), Money(FG:GetPrice(r[1])), 0.7, 0.7, 0.7)
            end
        end
        if u.de and not u.canDE then GameTooltip:AddLine(L["You need Enchanting to disenchant."], 0.6, 0.6, 0.6) end
    end
    return v
end
FG.Tabs[5] = { name = "My Bags", subs = { { label = L["Best use"], view = BagView() } } }

-- ---- Flips: buy low, sell at the usual price (Flips.lua) ----------------------
local function FlipView(kind)
    local v = {
        key = "flips_" .. kind,
        icons = true,
        search = L["Search item..."],
        cols = {
            { label = L["Item"], w = 190, sort = function(e) return e.name:lower() end, asc = true,
              text = function(e) return FG:ColoredItemName(e.itemId) end },
            { label = L["Buy at"], w = 86, sort = function(e) return e.buy end, text = function(e) return Money(e.buy) end },
            { label = L["Sells for"], w = 86, sort = function(e) return e.sell end, text = function(e) return Money(e.sell) .. FG.TrustMark(e.trust) end },
            { label = L["Units"], w = 50, sort = function(e) return e.units end, text = function(e) return tostring(e.units) end },
            { label = L["Profit"], w = 90, sort = function(e) return e.profit end, text = function(e) return Signed(e.profit) end },
            { label = L["/day"], w = 46, sort = function(e) return e.perDay or 0 end,
              text = function(e) return e.perDay and FG.FormatPerDay(e.perDay) or (GRAY .. "-|r") end },
        },
        defaultSort = { col = 5, desc = true },
        emptyText = (kind == "cheap" and L["Nothing is listed well under its usual price right now. The usual price needs Full Scans on at least 4 different days."])
            or (kind == "vendor" and L["No vendor item sells on the Auction House for clearly more than a vendor asks right now."])
            or (kind == "ahvendor" and L["Nothing on the Auction House is listed under what a vendor pays for it right now."])
            or L["No limited-stock pattern is worth flipping at today's prices."],
    }
    v.build = function()
        local out = {}
        for _, f in ipairs(FG.Flips and FG.Flips(kind) or {}) do
            f.itemId = f.id
            f.name = FG:ItemName(f.id) or ("Item " .. f.id)
            if kind ~= "ahvendor" then f.trust, f.listed = FG:PriceTrust(f.id, nil) end     -- (a vendor's price needs no trust)
            out[#out + 1] = f
        end
        return out
    end
    v.tooltip = function(e)
        FG.ItemTipHead(e.itemId, FG:ColoredItemName(e.itemId))
        GameTooltip:AddLine(e.why, 1, 0.82, 0.25)
        GameTooltip:AddDoubleLine(L["Buy at:"], Money(e.buy))
        GameTooltip:AddDoubleLine(L["Sells for (after the cut):"], Money(e.sell))
        GameTooltip:AddDoubleLine(L["Units (what sells in a day or two):"], tostring(e.units))
        GameTooltip:AddDoubleLine(L["Profit:"], Signed(e.profit))
        if e.trust then GameTooltip:AddLine(FG.TrustText(e.trust, e.listed), 1, 0.7, 0.2, true) end
        GameTooltip:AddLine(L["Prices move: check the listing before you buy."], 0.6, 0.6, 0.6, true)
    end
    return v
end
-- Flips: items under their usual price, vendor items the Auction House pays more for, and crafts from vendor materials (every profession
-- in one list: the search finds one). Patterns that vendors sell a few at a time are with the recipes.
FG.Tabs[3].subs = { { label = L["AH under market"], view = FlipView("cheap") }, { label = L["Vendor to AH"], view = FlipView("vendor") },
                    { label = L["AH to Vendor"], view = FlipView("ahvendor") }, { label = L["Craft from vendor mats"], view = VendorView(nil) },
                    { label = L["Limited patterns"], view = FlipView("pattern") } }
-- every profession at once first, in the lists the profession menu filters
table.insert(FG.Tabs[2].subs, 1, { label = L["All"], view = CraftView(nil) })
-- (written while the files load: column names, check boxes, search hints and empty-list texts are translated at ADDON_LOADED)
FG.LocalizeLater(FG.Tabs, { label = true, search = true, emptyText = true })
