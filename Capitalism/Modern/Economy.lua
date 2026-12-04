-- Capitalism!: Modern GUI - two pages of lists on one engine:
--   Economy:  what to do with the market - Gathering (what skinning, herbalism and mining are worth), Crafting (profit of every recipe),
--             Flips (bargains, vendor resale, crafts from vendor materials) and Recipes (what each costs to learn, limited patterns too).
--   Database: looking things up - Items (every item with a price), Mobs (every mob: level, where it spawns, every drop with its chance,
--             what a kill is worth) and My bags (the best use of everything you carry).
-- The lists are defined in Views.lua; a page draws them: tabs for the lists, chips for the profession (or the kind), a search box, the
-- filters of that list, and a table whose columns can be sorted. Each page keeps its own choice (db.mecon, db.mdb).
local ADDON, FG = ...
local L = FG.L
local M = FG.M
local D = FG.Data

local W = 766
local ROWS, ROW_H = 14, 22
local MAXC = 8

local ECON_SECTIONS = {
    { key = "gather", label = L["Gathering"], tab = 1, icon = "Interface\\Icons\\Trade_Herbalism",
      tip = L["What skinning, herbalism and mining are worth: the price of what you gather, and where."] },
    { key = "craft", label = L["Crafting"], tab = 2, icon = "Interface\\Icons\\Trade_Engineering", menu = true,
      tip = L["Every recipe: what it costs to make, what it sells for, the profit and how fast it sells."] },
    { key = "flips", label = L["Flips"], tab = 3, icon = "Interface\\Icons\\INV_Misc_Coin_02",
      tip = L["Buy low, sell higher: on the Auction House under its usual price, from a vendor to the Auction House, from the Auction House to a vendor, crafts from vendor materials, and patterns vendors sell a few at a time."] },
    { key = "recipes", label = L["Recipes"], tab = 4, icon = "Interface\\Icons\\INV_Scroll_03", menu = true,
      tip = L["What each recipe costs to learn, and what you get back by making it."] },
}
FG.LocalizeLater(ECON_SECTIONS, { label = true, tip = true })
local DB_SECTIONS = {
    { key = "items", label = L["Items"], items = true, icon = "Interface\\Icons\\INV_Misc_Bag_10",
      tip = L["Every item with an Auction House price or used in a recipe: price, how many are listed and how fast it sells."] },
    { key = "mobs", label = L["Mobs"], mobs = true, icon = "Interface\\Icons\\INV_Misc_MonsterClaw_04",
      menu = true, menuTitle = L["Mob type"], menuFormat = L["Mob type: %s"],             -- (the kinds of mob in a dropdown, not a row of chips)
      tip = L["Every mob in the database: its level, where it spawns, every drop with its chance, and what a kill is worth at today's prices. Search a mob, or an item to see who drops it. Click a mob for its full drop list and to navigate to it."] },
}
FG.LocalizeLater(DB_SECTIONS, { label = true, tip = true, menuTitle = true, menuFormat = true })
-- (sections that moved: a saved choice of an older version finds its new place)
local MOVED = { vendor = "flips", bags = "items" }

local E = { views = {}, cache = {} }

-- the page being drawn (Economy or Database): its sections and where its choice is kept. Set by the page before anything reads it.
local CTX = { sections = ECON_SECTIONS, cfgKey = "mecon", default = "craft" }
local function Cfg()
    local c = FG.db[CTX.cfgKey]
    if not c then c = { section = CTX.default, sub = {}, search = "" }; FG.db[CTX.cfgKey] = c end
    c.sub = c.sub or {}
    if MOVED[c.section] then c.section = MOVED[c.section] end
    return c
end

---------------------------------------------------------------------------
-- The Items list (the details are in the tooltip)
---------------------------------------------------------------------------
local ITEM_FILTERS = { { "all", "All" }, { "crafted", "Crafted" }, { "recipes", "Recipe items" } }

-- Every item with a price is a few thousand. The list is made a slice at a time (120 items every 30 ms) and every item is on it at once:
-- its name from the shipped data, the names kept from earlier sessions, or the game's own cache. An item none of them knows shows as
-- "Item #id" until its name comes. Names are never asked for in bulk: every answer the server sends is an event that every addon
-- watching items handles (bags, loot lists, tooltips), and a few hundred of them at once froze the game for seconds. The rows on screen
-- ask for their own names, and the rest are asked for ten a second while the list is open (TRICKLE).
local TRICKLE, TRICKLE_TRIES = 10, 3
local shippedNames, craftedSet, recipeSet, reagentSet
local function ShippedName(id)
    if not shippedNames then
        shippedNames, craftedSet, recipeSet, reagentSet = {}, {}, {}, {}
        for itemId, name in pairs(D.recipeMarketNames or {}) do shippedNames[itemId] = name end
        for _, data in pairs(D.recipeSrc or {}) do
            if data[1] and data[1] ~= 0 then
                recipeSet[data[1]] = true
                if data[2] and not shippedNames[data[1]] then shippedNames[data[1]] = data[2] end
            end
        end
        for _, r in ipairs(D.recipes or {}) do
            craftedSet[r[4]] = true
            for _, g in ipairs(r[11] or {}) do if g[1] then reagentSet[g[1]] = true end end
        end
    end
    return (D.names and D.names[id]) or shippedNames[id]
end

local function ItemsState()
    local stamp = FG:PlanStamp():gsub("|%d+$", "")
    local S = E.items
    if S and S.stamp == stamp then return S end
    S = { stamp = stamp, list = {}, ids = {}, i = 1, unnamed = {}, ui = 1, gen = 0, running = false, done = false, trickling = false }
    ShippedName(0)
    -- every item with a price, and every item a recipe makes, teaches or uses (with or without a price: Price shows -)
    local seen = {}
    local function Add(id) if id and id > 0 and not seen[id] then seen[id] = true; S.ids[#S.ids + 1] = id end end
    for id in pairs(FG.db.prices or {}) do Add(id) end
    for id in pairs(craftedSet) do Add(id) end
    for id in pairs(recipeSet) do Add(id) end
    for id in pairs(reagentSet) do Add(id) end
    S.total, S.settled = #S.ids, 0
    E.items = S
    return S
end

-- a name the addon or the game already has, without asking the server
local function KnownItemName(id)
    local name = ShippedName(id) or (FG.db.itemNames and FG.db.itemNames[id])
    if not name and C_Item and C_Item.GetItemNameByID then
        local ok, n = pcall(C_Item.GetItemNameByID, id)
        if ok and n and n ~= "" then name = n end
    end
    return name
end

-- the items still without a name, ten a second while the list is on screen: a name the game has now is taken, the others are asked
-- for (each a few times at most); the list is drawn again when names came, at most every few seconds
local function Trickle(S, redraw)
    if S.trickling then return end
    S.trickling = true
    local lastDraw, changed = 0, false
    local function Tick()
        if E.items ~= S or S.ui > #S.unnamed then
            S.trickling = false
            if changed and E.items == S then S.gen = S.gen + 1; redraw() end
            return
        end
        local P = E.itemsVisible
        if not (P and P()) then S.trickling = false return end            -- (picked up again when the list is shown)
        local n = 0
        while S.ui <= #S.unnamed and n < TRICKLE do
            local e = S.unnamed[S.ui]
            S.ui = S.ui + 1
            n = n + 1
            local name = KnownItemName(e.id)
            if name then
                e.name, e.lname, e.unnamed = name, name:lower(), nil
                changed = true
            elseif (e.tries or 0) < TRICKLE_TRIES then
                e.tries = (e.tries or 0) + 1
                if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, e.id) end
                S.unnamed[#S.unnamed + 1] = e                         -- (looked at again once the others had their turn)
            end
        end
        if changed and GetTime() - lastDraw > 5 then
            changed, lastDraw = false, GetTime()
            S.gen = S.gen + 1
            redraw()
        end
        C_Timer.After(1, Tick)
    end
    C_Timer.After(1, Tick)
end

local function PumpItems(redraw)
    local S = ItemsState()
    if S.done then
        if S.ui <= #S.unnamed then Trickle(S, redraw) end
        return S
    end
    if S.running then return S end
    S.running = true
    local function Slice()
        if E.items ~= S then S.running = false return end
        local n = 0
        while S.i <= #S.ids and n < 120 do
            local id = S.ids[S.i]
            S.i = S.i + 1
            n = n + 1
            local price = FG:GetPrice(id)
            S.settled = S.settled + 1
            if price or craftedSet[id] or recipeSet[id] or reagentSet[id] then
                local name = KnownItemName(id)
                local e = { id = id, name = name or ("Item #" .. id), price = price, crafted = craftedSet[id], recipe = recipeSet[id] }
                e.lname = e.name:lower()
                if not name then e.unnamed = true; S.unnamed[#S.unnamed + 1] = e end
                S.list[#S.list + 1] = e
            end
        end
        if S.i <= #S.ids then
            if S.i % 2400 < 120 then S.gen = S.gen + 1; redraw() end
            C_Timer.After(0.03, Slice)
        else
            S.running, S.done = false, true
            S.gen = S.gen + 1
            redraw()
            if #S.unnamed > 0 then Trickle(S, redraw) end
        end
    end
    Slice()
    return S
end

FG.EconItems = function() return E.items end      -- (the Items list being made: for the tests)

local function ItemsView(filter)
    local v = E.views["items_" .. filter]
    if v then return v end
    v = {
        key = "items_" .. filter, icons = true, search = L["Search item..."], itemsFilter = filter,
        defaultSort = { col = 1, desc = false },
        cols = {
            { label = L["Item"], w = 300, asc = true, sort = function(e) return e.lname end,
              text = function(e) return FG:ColoredItemName(e.id) end },
            { label = L["Price"], w = 120, sort = function(e) return e.price or 0 end,
              text = function(e)
                  if not e.price then return "|cff9a9a9a-|r" end
                  return FG.FormatMoney(e.price) .. FG.TrustMark(FG:PriceTrust(e.id, nil))
              end },
            { label = L["Listed"], w = 80, sort = function(e) return FG:ListedQuantity(e.id) or 0 end,
              text = function(e) local q = FG:ListedQuantity(e.id); return q and tostring(q) or "|cff9a9a9a-|r" end },
            { label = L["Sold / day"], w = 90,
              sort = function(e) if e.pd == nil then e.pd = FG:SoldPerDay(e.id) or -1 end return e.pd end,
              text = function(e) local p = FG:SoldPerDay(e.id); return p and FG.FormatPerDay(p) or "|cff9a9a9a-|r" end },
            { label = L["After the cut"], w = 110, sort = function(e) return e.price or 0 end,
              text = function(e) return e.price and FG.FormatMoney(math.floor(e.price * (1 - FG.AH_CUT))) or "|cff9a9a9a-|r" end },
        },
    }
    v.build = function()
        local S = PumpItems(E.redraw or function() end)
        if filter == "all" then return S.list end
        local out = {}
        for _, e in ipairs(S.list) do
            if (filter == "crafted" and e.crafted) or (filter == "recipes" and e.recipe) then out[#out + 1] = e end
        end
        return out
    end
    v.tooltip = function(e)
        FG.ItemTipHead(e.id, e.name)
        local price, tag = FG:GetPrice(e.id)
        GameTooltip:AddDoubleLine(L["Auction price:"], price and FG.FormatMoney(price) or "-")
        local own = FG.db.prices and FG.db.prices[e.id]
        if own and own.m and tag == "own" then GameTooltip:AddDoubleLine(L["Cheapest listing:"], FG.FormatMoney(own.m), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
        local listed = FG:ListedQuantity(e.id)
        if listed then GameTooltip:AddDoubleLine(L["Listed:"], tostring(listed)) end
        local perDay = FG:SoldPerDay(e.id)
        GameTooltip:AddDoubleLine(L["Sold per day (up to):"], perDay and FG.FormatPerDay(perDay) or L["not enough scans yet"])
        local trend = FG.PriceTrend and FG.PriceTrend(e.id)
        if trend then GameTooltip:AddLine(trend) end
        local _, _, _, _, _, _, _, _, _, _, sell = FG.ItemInfo(e.id)
        if sell and sell > 0 then GameTooltip:AddDoubleLine(L["Vendors pay:"], FG.FormatMoney(sell)) end
        local vb = D.vendorBuy and D.vendorBuy[e.id]
        if vb then GameTooltip:AddDoubleLine(L["Vendors sell for:"], FG.FormatMoney(vb)) end
    end
    E.views["items_" .. filter] = v
    return v
end

---------------------------------------------------------------------------
-- The Mobs list: the mobs of Data_Combat.lua (Wowhead's WoW Forever pages)
---------------------------------------------------------------------------
-- D.combatMobs row: { name, level, health, elite 0/1, type, kills sampled, { item, chance, stack, vendor, ... }, other copper,
--                     { skin: item, chance, stack, vendor, ... }, { [zone] = { packed points } } }
local MOB_TYPES = { Beast = true, Humanoid = true, Elemental = true, Undead = true, Demon = true, Dragonkin = true, Mechanical = true, Giant = true }
local MOB_FILTERS = { { "all", "All" }, { "Beast", "Beasts" }, { "Humanoid", "Humanoids" }, { "Elemental", "Elementals" }, { "Undead", "Undead" },
                      { "Demon", "Demons" }, { "Dragonkin", "Dragonkin" }, { "elite", "Elites" }, { "skin", "Skinnable" } }

-- what one of an item is worth: the Auction House after the cut, or the vendor when it pays more
local function UnitValue(id, vendor)
    local p = FG:GetPrice(id)
    local ah = p and p * (1 - FG.AH_CUT) or 0
    return math.max(ah, vendor or 0)
end
E.UnitValue = UnitValue

local function Unpack(v) return math.floor(v / 1001) / 10, (v % 1001) / 10 end
E.Unpack = Unpack

-- the mobs, read once: { name, level, hp, elite, ctype, sample, drops = { { id, chance, stack, vendor, skin } }, other, zones = { { id, n, pts } } }
local function Mobs()
    FG.NeedRouteData()                                  -- (the mobs: Capitalism_Routes, loaded the first time the list is shown)
    if E.mobs then return E.mobs end
    local out = {}
    for _, m in ipairs(D.combatMobs or {}) do
        local e = { name = m[1], level = m[2], hp = m[3], elite = m[4] == 1, ctype = MOB_TYPES[m[5]] and m[5] or nil, sample = m[6],
                    drops = {}, other = m[8] or 0, zones = {} }
        local d = m[7] or {}
        for i = 1, #d, 4 do e.drops[#e.drops + 1] = { id = d[i], chance = d[i + 1], stack = d[i + 2], vendor = d[i + 3] } end
        local sk = m[9] or {}
        for i = 1, #sk, 4 do e.drops[#e.drops + 1] = { id = sk[i], chance = sk[i + 1], stack = sk[i + 2], vendor = sk[i + 3], skin = true } end
        e.skin = #sk > 0
        for z, pts in pairs(m[10] or {}) do e.zones[#e.zones + 1] = { id = z, n = #pts, pts = pts } end
        table.sort(e.zones, function(a, b) return a.n > b.n end)
        e.spawns = 0
        for _, z in ipairs(e.zones) do e.spawns = e.spawns + z.n end
        -- the search: the mob's name and the names of what it drops (the names we have now; no item is asked for)
        local words = { e.name:lower() }
        for _, x in ipairs(e.drops) do
            local nm = (D.names and D.names[x.id]) or (FG.db.itemNames and FG.db.itemNames[x.id])
            if nm then words[#words + 1] = nm:lower() end
        end
        e.search = table.concat(words, "\1")
        out[#out + 1] = e
    end
    E.mobs = out
    return out
end

-- a mob priced: what a kill is worth (the loot, and the skin as a separate figure), and the drop that makes the most of it
local function PriceMob(e)
    local loot, skin, best, bestV = e.other, 0, nil, -1
    for _, x in ipairs(e.drops) do
        x.each = UnitValue(x.id, x.vendor)
        x.perKill = x.chance * x.stack * x.each
        if x.skin then skin = skin + x.perKill else loot = loot + x.perKill end
        if not x.skin and x.perKill > bestV then best, bestV = x, x.perKill end
    end
    e.value, e.skinValue, e.best = loot, skin, best
    e.itemId = (best or e.drops[1] or {}).id                 -- the icon of the row (and shift-click links it)
end

local function MobZone(e)
    local z = e.zones[1]
    if not z then return "|cff9a9a9a-|r" end
    local name = FG:ZoneName(z.id)
    if name:find("^Forever zone") then name = "?" end
    return name .. (#e.zones > 1 and ("|cff8b93a0  +" .. (#e.zones - 1) .. "|r") or "")
end
E.MobZone = MobZone

local function Pct(c)
    local pct = (c or 0) * 100
    if pct >= 100 then return ("x%.1f"):format(c) end
    return (pct < 0.1 and "%.2f%%" or (pct < 10 and "%.1f%%" or "%d%%")):format(pct < 10 and pct or math.floor(pct + 0.5))
end
E.Pct = Pct

local function MobsView(filter)
    local v = E.views["mobs_" .. filter]
    if v then return v end
    v = {
        key = "mobs_" .. filter, icons = true, search = L["Search a mob, or an item it drops..."], mobsFilter = filter,
        defaultSort = { col = 5, desc = true },
        cols = {
            { label = L["Mob"], w = 230, asc = true, sort = function(e) return e.name:lower() end,
              text = function(e) return e.name .. (e.elite and "  |cffffb347elite|r" or "") end },
            { label = L["Level"], w = 54, sort = function(e) return e.level end, text = function(e) return tostring(e.level) end },
            { label = L["Type"], w = 90, asc = true, sort = function(e) return e.ctype or "~" end,
              text = function(e) return e.ctype and ("|cffc0c6d0" .. e.ctype .. "|r") or "|cff9a9a9a-|r" end },
            { label = L["Where"], w = 170, asc = true, sort = function(e) return MobZone(e) end, text = MobZone },
            { label = L["Value / kill"], w = 110, sort = function(e) return e.value end,
              text = function(e) return FG.FormatMoney(math.floor(e.value + 0.5)) end },
            { label = L["Best drop"], w = 200, asc = true, sort = function(e) return e.best and FG:ItemName(e.best.id) or "~" end,
              text = function(e)
                  if not e.best then return "|cff9a9a9a-|r" end
                  return FG:ColoredItemName(e.best.id) .. "|cff8b93a0  " .. Pct(e.best.chance) .. "|r"
              end },
        },
    }
    v.build = function()
        local out = {}
        for _, e in ipairs(Mobs()) do
            local keep = filter == "all" or (filter == "elite" and e.elite) or (filter == "skin" and e.skin) or e.ctype == filter
            if keep then PriceMob(e); out[#out + 1] = e end
        end
        return out
    end
    v.tooltip = function(e)
        GameTooltip:AddLine(e.name, 1, 1, 1)
        GameTooltip:AddLine((L["Level %d%s%s%s"]):format(e.level, e.elite and " elite" or "", e.ctype and (" " .. e.ctype) or "",
            (e.hp or 0) > 0 and ("   |cff8b93a0" .. e.hp .. " health|r") or ""), 0.8, 0.8, 0.8)
        if #e.zones > 0 then
            local names = {}
            for i, z in ipairs(e.zones) do
                if i > 4 then names[#names + 1] = ("+%d more"):format(#e.zones - 4) break end
                names[#names + 1] = FG:ZoneName(z.id)
            end
            GameTooltip:AddLine(table.concat(names, ", "), 0.9, 0.8, 0.4, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(L["A kill is worth:"], FG.FormatMoney(math.floor(e.value + 0.5)), 1, 0.82, 0, 1, 1, 1)
        if e.skinValue > 0 then GameTooltip:AddDoubleLine(L["The skin, on top:"], FG.FormatMoney(math.floor(e.skinValue + 0.5)), 1, 0.82, 0, 1, 1, 1) end
        local list = {}
        for _, x in ipairs(e.drops) do list[#list + 1] = x end
        table.sort(list, function(a, b) return a.perKill > b.perKill end)
        GameTooltip:AddLine(" ")
        for i, x in ipairs(list) do
            if i > 10 then GameTooltip:AddLine((L["+ %d more drops"]):format(#list - 10), 0.6, 0.6, 0.6) break end
            GameTooltip:AddDoubleLine(FG:ColoredItemName(x.id) .. (x.skin and L[" |cff8b93a0(skinning)|r"] or ""), Pct(x.chance), 1, 1, 1, 1, 0.82, 0)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click for every drop and where it spawns."], 0.6, 0.6, 0.6)
    end
    v.click = function(e) if E.ShowMob then E.ShowMob(e) end end
    E.views["mobs_" .. filter] = v
    return v
end

---------------------------------------------------------------------------
-- What the current choice is: a section, a profession (sub) and so a view
---------------------------------------------------------------------------
local function Subs(sec)
    if sec.mobs then
        local out = {}
        for _, f in ipairs(MOB_FILTERS) do out[#out + 1] = { label = L[f[2]], view = MobsView(f[1]) } end
        return out
    end
    if sec.items then
        local out = {}
        for _, f in ipairs(ITEM_FILTERS) do out[#out + 1] = { label = L[f[2]], view = ItemsView(f[1]) } end
        return out
    end
    local tab = FG.Tabs and FG.Tabs[sec.tab]
    return tab and tab.subs or {}
end

local function Section()
    local c = Cfg()
    for _, s in ipairs(CTX.sections) do if s.key == c.section then return s end end
    for _, s in ipairs(CTX.sections) do if s.key == CTX.default then return s end end
    return CTX.sections[1]
end

local function CurrentView()
    local sec = Section()
    local subs = Subs(sec)
    local i = math.min(math.max(Cfg().sub[sec.key] or 1, 1), math.max(#subs, 1))
    return subs[i] and subs[i].view, subs, i
end

---------------------------------------------------------------------------
-- Building the list: build, hide unreliable prices, search, sort
---------------------------------------------------------------------------
local function Context()
    local ctx = { skinning = FG:SkillRank(FG.LINE.Skinning), prof = {} }
    for code, p in pairs(FG.PROF or {}) do ctx.prof[code] = FG:SkillRank(p.line) end
    return ctx
end

local function Stamp(v)
    local parts = { FG:PlanStamp(), FG.db.hideThin and 1 or 0 }
    for _, c in ipairs(v.checks or {}) do parts[#parts + 1] = FG.db.ui[c.key] and 1 or 0 end
    return table.concat(parts, "|")
end

local function BaseList(v, force)
    local c = E.cache[v.key]
    local stamp = Stamp(v)
    if v.itemsFilter then stamp = stamp .. "|" .. (E.items and E.items.gen or 0) end
    if c and c.stamp == stamp and not force then return c.list end
    FG:RefreshSkills()
    E.ctx = Context()
    local ok, list = pcall(v.build, FG.db.ui, E.ctx)
    if not ok then geterrorhandler()(list); list = {} end
    list = list or {}
    if FG.db.hideThin and not v.itemsFilter and not v.mobsFilter then
        local kept = {}
        for _, e in ipairs(list) do if not e.trust then kept[#kept + 1] = e end end
        list = kept
    end
    E.cache[v.key] = { stamp = stamp, list = list }
    return list
end

local function Sorted(v, base)
    local q = (Cfg().search or ""):lower()
    local list = {}
    for _, e in ipairs(base) do
        if q == "" or ((e.search or (e.name and e.name:lower()) or ""):find(q, 1, true)) then list[#list + 1] = e end
    end
    local s = FG.db.ui.sort[v.key] or v.defaultSort
    local col = v.cols[s.col] or v.cols[1]
    local keyf, desc = col.sort, s.desc
    local known
    if FG.db.ui.learnedFirst and FG.IsCraftKnown then
        for _, c in ipairs(v.checks or {}) do
            if c.key == "learnedFirst" then
                known = {}
                for _, e in ipairs(list) do known[e] = e.r and FG:IsCraftKnown(e.r) and true or false end
            end
        end
    end
    table.sort(list, function(a, b)
        if known and known[a] ~= known[b] then return known[a] end
        local ka, kb = keyf(a), keyf(b)
        if ka == kb then return (a.name or "") < (b.name or "") end
        if type(ka) ~= type(kb) then return tostring(ka) < tostring(kb) end
        if desc then return ka > kb end
        return ka < kb
    end)
    return list
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local function BuildPage(p, ctx, title, subtitle)
    local head = M.Heading(p, title, subtitle)
    local P = { pills = {}, chips = {} }
    local SECTIONS = ctx.sections
    local Use                                            -- (this page becomes the one the engine draws: defined below)

    -- the lists
    -- each button as wide as its label (labels differ a lot in length, more so translated), the spare width shared out evenly;
    -- if they do not fit, a smaller font and icon
    local GAP = 6
    local size, icon, widths, need
    for _, try in ipairs({ { 12, 24 }, { 11, 20 }, { 10, 18 } }) do
        size, icon, widths, need = try[1], try[2], {}, 0
        local probe = M.Text(p, size, "text")
        for i, sec in ipairs(SECTIONS) do
            probe:SetText(sec.label)
            widths[i] = 8 + icon + 6 + math.ceil(probe:GetStringWidth()) + 8
            need = need + widths[i]
        end
        probe:Hide()
        if need + (#SECTIONS - 1) * GAP <= W then break end
    end
    local spare = math.max(0, (W - (#SECTIONS - 1) * GAP - need) / #SECTIONS)
    local x = 28
    for i, sec in ipairs(SECTIONS) do
        local b = CreateFrame("Button", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
        M.Skin(b)
        local bw = widths[i] + spare
        b:SetSize(bw, 38)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", x, -84)
        x = x + bw + GAP
        b.icon = M.IconBox(b, icon, sec.icon, "border")
        b.icon:SetPoint("LEFT", 8, 0)
        b.label = M.Text(b, size, "text")
        b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        b.label:SetJustifyH("LEFT")
        b.label:SetWordWrap(false)
        b.label:SetText(sec.label)
        b.sec = sec
        b:SetScript("OnClick", function() Use(); Cfg().section = sec.key; P.Refresh(true) end)
        b:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(sec.label, 1, 0.82, 0)
            GameTooltip:AddLine(sec.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        P.pills[i] = b
    end

    -- chips: the profession (or the kind of item)
    for i = 1, 12 do
        local c = M.Button(p, "", 62, 24)
        c:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * 64, -132)
        c.label:SetFont(M.FONT, 10, "")
        c:SetScript("OnClick", function(s) Use(); Cfg().sub[Section().key] = s.index; P.Refresh(true) end)
        P.chips[i] = c
    end
    local chipProbe = M.Text(p, 10, "text")
    chipProbe:Hide()
    -- a list filtered by profession: one button, "Profession: All", that opens the choice (instead of a row of chips)
    P.menu = M.Button(p, "", 230, 26)
    P.menu:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -131)
    P.menu.label:SetFont(M.FONT, 11, "")
    P.menu:SetScript("OnClick", function(s)
        Use()
        local sec = Section()
        local items = {}
        for i, sub in ipairs(Subs(sec)) do
            items[#items + 1] = { text = sub.label, func = function() Use(); Cfg().sub[sec.key] = i; P.Refresh(true) end }
        end
        FG:ShowMenu(s, sec.menuTitle or L["Profession"], items)
    end)
    P.menu:Hide()

    -- search and the filters of the list
    local sbox = M.Panel(p, "track", "border")
    sbox:SetSize(230, 26)
    sbox:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -166)
    local eb = CreateFrame("EditBox", nil, sbox)
    eb:SetPoint("TOPLEFT", 8, -2); eb:SetPoint("BOTTOMRIGHT", -8, 2)
    eb:SetFont(M.FONT, 12, "")
    eb:SetTextColor(M.RGB("text"))
    eb:SetAutoFocus(false)
    local hint = M.Text(sbox, 12, "dim")
    hint:SetPoint("LEFT", 10, 0)
    local pending
    eb:SetScript("OnTextChanged", function(s)
        hint:SetShown(s:GetText() == "")
        Use()
        Cfg().search = s:GetText()
        if pending then return end
        pending = true
        C_Timer.After(0.25, function() pending = false; P.Refresh(false) end)
    end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function() sbox:SetBackdropBorderColor(M.RGB("gold")) end)
    eb:SetScript("OnEditFocusLost", function() sbox:SetBackdropBorderColor(M.RGB("border")) end)
    P.search, P.hint = eb, hint

    -- Economy only: which Auction House's data the whole add-on uses, faction or neutral (Scan.lua). Above every list.
    if ctx.cfgKey == "mecon" and FG.SetAHMode then
        P.ahSeg = M.Segments(p, { { "faction", L["Faction AH"] }, { "neutral", L["Neutral AH"] } },
            function() return FG:AHActive() end,
            function(k) Use(); FG:SetAHMode(k) end, 220)
        P.ahSeg:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -24)               -- clear of the window's close button
        -- (the subtitle stops short of it: a longer translation is cut off with ... instead of running underneath)
        if head.subFs then head.subFs:SetWidth(W - 220 - 44); head.subFs:SetJustifyH("LEFT"); head.subFs:SetWordWrap(false) end
        for _, b in ipairs(P.ahSeg.buttons) do
            b:SetScript("OnEnter", function(s)
                GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(s.key == "neutral" and L["Neutral Auction House"] or L["Faction Auction House"], 1, 0.82, 0)
                GameTooltip:AddLine(s.key == "neutral"
                    and L["Gadgetzan, Booty Bay and Everlook: one Auction House for both factions, with its own auctions."]
                    or L["The Auction House of your faction's cities."], 1, 1, 1, true)
                GameTooltip:AddLine(L["Every price, list and route of the add-on uses the data of the one you pick. Each keeps its own scans."], 0.8, 0.8, 0.8, true)
                local t = FG:AHScanTime(s.key)
                local age = t and (time() - t)
                GameTooltip:AddLine(not age and L["Not scanned yet."] or (age < 3600 and (L["Last scan: %d min ago"]):format(math.floor(age / 60))
                    or (L["Last scan: %.1f hours ago"]):format(age / 3600)), 0.7, 0.7, 0.7)
                if FG.ahOpen and FG.ahKind then
                    GameTooltip:AddLine((FG.ahKind == "neutral" and L["The open Auction House is neutral."]
                        or L["The open Auction House is your faction's."]), 0.4, 0.9, 0.5, true)
                end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
    end

    P.checks = {}
    local NCHECK, CHECK_W = 3, 176                  -- (three switches right of the search box: 230 wide at x 28)
    for i = 1, NCHECK do
        local holder = CreateFrame("Frame", nil, p)
        holder:SetSize(CHECK_W - 6, 24)
        holder:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28 - (NCHECK - i) * CHECK_W, -167)
        holder.sw = M.Switch(holder, function() return holder.key and FG.db.ui[holder.key] end, function(v)
            if holder.key then FG.db.ui[holder.key] = v; P.Refresh(true) end
        end)
        holder.sw:SetPoint("LEFT", 0, 0)
        holder.text = M.Text(holder, 11, "text")
        holder.text:SetPoint("LEFT", holder.sw, "RIGHT", 8, 0)
        holder.text:SetWidth(CHECK_W - 42)
        P.checks[i] = holder
    end

    -- the table: a header you can click to sort, and the rows
    P.header = CreateFrame("Frame", nil, p)
    P.header:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -202)
    P.header:SetSize(W, 22)
    local bar = P.header:CreateTexture(nil, "BACKGROUND")
    bar:SetAllPoints(); bar:SetColorTexture(M.RGB("panel"))
    P.heads = {}
    for i = 1, MAXC do
        local h = CreateFrame("Button", nil, P.header)
        h.text = M.Text(h, 10, "mute")
        h:SetScript("OnClick", function(s)
            local v = P.view
            if not (v and v.cols[s.index]) then return end
            -- three clicks: the column's first direction, the other direction, then back to the list's own order (no sort chosen)
            local cur = FG.db.ui.sort[v.key]
            local first = not v.cols[s.index].asc
            if not cur or cur.col ~= s.index then FG.db.ui.sort[v.key] = { col = s.index, desc = first }
            elseif cur.desc == first then FG.db.ui.sort[v.key] = { col = s.index, desc = not first }
            else FG.db.ui.sort[v.key] = nil end
            P.Refresh(false)
        end)
        P.heads[i] = h
    end

    P.list = M.List(p, W, ROWS * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.cells = {}
        for c = 1, MAXC do r.cells[c] = M.Text(r, 11, "text") end
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        -- the warning mark after a price that is not trusted: under the mouse, a small window that says why (clicks go to the row)
        r.mark = CreateFrame("Button", nil, r)
        r.mark:SetSize(16, 16)
        r.mark:SetFrameLevel(r:GetFrameLevel() + 2)
        r.mark:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.mark:Hide()
        r.mark:SetScript("OnEnter", function(s)
            if r.LockHighlight then r:LockHighlight() end             -- (the row stays lit while the mouse is on its mark)
            if not (s.id and FG:ShowTrustTip(s, s.id, s.unitCost)) then local enter = r:GetScript("OnEnter") if enter then enter(r) end end
        end)
        r.mark:SetScript("OnLeave", function()
            if r.UnlockHighlight then r:UnlockHighlight() end
            GameTooltip:Hide()
        end)
        r.mark:SetScript("OnClick", function(_, button) local click = r:GetScript("OnClick") if click then click(r, button) end end)
        r:SetScript("OnEnter", function(s)
            local e, v = s.entry, P.view
            if not (e and v) then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            if v.tooltip then v.tooltip(e)
            elseif e.itemId then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. e.itemId) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s, button)
            local e = s.entry
            if not e then return end
            local v = P.view
            if v and v.click and not IsShiftKeyDown() then v.click(e, button) return end
            if button == "RightButton" then
                if FG.ShowRowMenu then pcall(FG.ShowRowMenu, FG, s, e) end
            elseif IsShiftKeyDown() and (e.itemId or e.id) and ChatEdit_InsertLink then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(e.itemId or e.id)
                if link then ChatEdit_InsertLink(link) end
            elseif e.npcId and FG.ShowNPC then
                if not FG:ShowNPC(e.npcId, e.trainer) and FG.ShowZonesOnMap then FG:ShowZonesOnMap(e.zones, e.trainer) end
            end
        end)
        return r
    end, function(r, e)
        local v = P.view
        r.entry = e
        if v.icons and (e.itemId or e.id) then r.icon:SetTexture(FG:ItemIcon(e.itemId or e.id)); r.icon:Show() else r.icon:Hide() end
        local markAt
        for c = 1, MAXC do
            local col = v.cols[c]
            if col then
                local text = col.text(e, E.ctx or {})
                r.cells[c]:SetText(text); r.cells[c]:Show()
                if not markAt and type(text) == "string" and text:find(FG.TRUST_ICON, 1, true) then markAt = c end
            else
                r.cells[c]:Hide()
            end
        end
        -- the mark sits at the end of its cell's text
        local mk = r.mark
        if markAt then
            local fs = r.cells[markAt]
            local tw = fs:GetStringWidth() or 0
            local just = fs.GetJustifyH and fs:GetJustifyH() or "LEFT"
            mk:ClearAllPoints()
            if just == "RIGHT" then mk:SetPoint("RIGHT", fs, "RIGHT", 2, 0)
            elseif just == "CENTER" then mk:SetPoint("CENTER", fs, "CENTER", tw / 2 - 7, 0)
            else mk:SetPoint("LEFT", fs, "LEFT", math.max(0, tw - 15), 0) end
            mk.id = e.itemId or e.id or (e.r and e.r[4])
            mk.unitCost = e.unitCost or ((e.r and e.cost) and e.cost / math.max(1, e.r[5] or 1)) or nil
            mk:Show()
        else
            mk.id = nil
            mk:Hide()
        end
    end)
    P.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -226)

    P.empty = M.Text(p, 13, "mute", "CENTER")
    P.empty:SetPoint("CENTER", p, "CENTER", 0, -40)
    M.Backing(p, 18, -158, W + 20, (226 + ROWS * ROW_H + 8) - 158)
    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 14)

    -- the columns of the current list: x and width of each, scaled to the width of the table
    function P.Layout(v)
        local total = 0
        for _, c in ipairs(v.cols) do total = total + c.w end
        local avail = W - 30 - 12
        local scale = avail / total
        local x = 26
        P.colx = {}
        for i, c in ipairs(v.cols) do
            local w = c.w * scale
            local just = c.asc and "LEFT" or "RIGHT"
            local h = P.heads[i]
            h:ClearAllPoints(); h:SetPoint("LEFT", P.header, "LEFT", x, 0); h:SetSize(w - 6, 22); h.index = i
            h.text:ClearAllPoints(); h.text:SetAllPoints(h); h.text:SetJustifyH(just)
            h:Show()
            for _, row in ipairs(P.list.rows) do
                local fs = row.cells[i]
                fs:ClearAllPoints(); fs:SetPoint("LEFT", row, "LEFT", x, 0); fs:SetWidth(w - 6); fs:SetJustifyH(just)
            end
            x = x + w
        end
        for i = #v.cols + 1, MAXC do P.heads[i]:Hide() end
    end

    function P.Refresh(rebuild)
        Use()
        if P.ahSeg then P.ahSeg.Refresh() end
        local sec = Section()
        local v, subs, subIndex = CurrentView()
        P.view = v
        for _, b in ipairs(P.pills) do
            local on = b.sec == sec
            b:SetBackdropColor(M.RGB(on and "goldBg" or "panel"))
            b:SetBackdropBorderColor(M.RGB(on and "gold" or "border"))
            b.label:SetTextColor(M.RGB(on and "gold" or "text"))
            b.icon:SetAccent(on and "gold" or "border")
        end
        -- a profession list: the menu button instead of the chips
        P.menu:SetShown(sec.menu and true or false)
        if sec.menu then
            local cur = subs[subIndex]
            P.menu:SetLabel((sec.menuFormat or L["Profession: %s"]):format(cur and cur.label or L["All"]) .. "  v")
            subs = {}
        end
        -- each chip as wide as its label when they all fit on the row; else all the same width
        local widths, need = {}, 0
        for i, s in ipairs(subs) do
            chipProbe:SetText(s.label)
            widths[i] = math.max(54, math.ceil(chipProbe:GetStringWidth()) + 22)
            need = need + widths[i] + 4
        end
        local even = math.min(112, math.floor((W - (math.max(#subs, 1) - 1) * 4) / math.max(#subs, 1)))
        local fit = need - 4 <= W
        local cx = 28
        for i, c in ipairs(P.chips) do
            local s = subs[i]
            if s then
                local chipW = fit and widths[i] or even
                c:Show(); c.index = i; c:SetLabel(s.label)
                c:SetSize(chipW, 24)
                c:ClearAllPoints(); c:SetPoint("TOPLEFT", p, "TOPLEFT", cx, -132)
                cx = cx + chipW + 4
                c:SetBackdropColor(i == subIndex and 0.16 or 0.14, i == subIndex and 0.14 or 0.155, i == subIndex and 0.07 or 0.215, 1)
                c:SetBackdropBorderColor(M.RGB(i == subIndex and "gold" or "border"))
                c.label:SetTextColor(M.RGB(i == subIndex and "gold" or "mute"))
                c.Paint = function() end
            else
                c:Hide()
            end
        end
        if not v then return end
        P.hint:SetText(v.search or L["Search..."])
        if P.search:GetText() ~= (Cfg().search or "") then P.search:SetText(Cfg().search or "") end
        local skip = #P.checks - #(v.checks or {})              -- (fewer switches than slots: they keep to the right)
        for i, holder in ipairs(P.checks) do
            local c = v.checks and v.checks[i - skip]
            if c then
                holder.key = c.key; holder.text:SetText(c.label); M.FitText(holder.text, 11, 9); holder.sw:Refresh(); holder:Show()
            else holder.key = nil; holder:Hide() end
        end
        P.Layout(v)
        local chosen = FG.db.ui.sort[v.key]
        local s = chosen or v.defaultSort
        for i, col in ipairs(v.cols) do
            local on = chosen and (s.col == i)
            P.heads[i].text:SetText(col.label:upper() .. (on and (s.desc and "  v" or "  ^") or ""))
            P.heads[i].text:SetTextColor(M.RGB(on and "gold" or "mute"))
        end
        local base = BaseList(v)
        local list = Sorted(v, base)
        P.list:SetData(list, rebuild == false)
        P.empty:SetShown(#list == 0)
        if #list == 0 and v.mobsFilter then
            P.empty:SetText(L["No mob matches. Try another kind, or clear the search."])
        elseif #list == 0 and v.emptyText then
            P.empty:SetText(v.emptyText)
        elseif #list == 0 then
            P.empty:SetText(FG:HasLiveData() and L["Nothing matches. Try another profession, or clear the search and filters."]
                or L["Scan for data...  Open the Auction House and click Full Scan."])
        end
        local loading = (v.itemsFilter and E.items and not E.items.done)
            and (L["   |   loading items %d / %d"]):format(E.items.settled, E.items.total) or ""
        P.status:SetText((L["%d entries   |   Prices: %s%s"]):format(#list, FG:SourceDescription(), loading))

    end

    -------------------------------------------------------------- the mob card: every drop, and where it spawns
    local MW, MROW = 720, 24
    local mc = M.Panel(p, "bg", "gold")
    mc:SetSize(MW, 440)
    mc:SetPoint("CENTER", p, "CENTER", 0, -14)
    mc:SetFrameStrata("DIALOG")
    mc:EnableMouse(true)
    mc:Hide()
    P.mobCard = mc
    mc.title = M.Text(mc, 15, "gold")
    mc.title:SetPoint("TOPLEFT", 16, -14); mc.title:SetWidth(MW - 130)
    mc.sub = M.Text(mc, 11, "mute")
    mc.sub:SetPoint("TOPLEFT", 16, -36); mc.sub:SetWidth(MW - 130)
    local mclose = M.Button(mc, L["Close"], 80, 24)
    mclose:SetPoint("TOPRIGHT", -14, -12)
    mclose:SetScript("OnClick", function() mc:Hide() end)

    local DROPS_W = 470
    local MCOLS = { { L["ITEM"], 32, 196, "LEFT" }, { L["CHANCE"], 230, 62, "RIGHT" }, { L["STACK"], 294, 40, "RIGHT" }, { L["EACH"], 336, 62, "RIGHT" },
                    { L["A KILL"], 400, 62, "RIGHT" } }
    local mh = CreateFrame("Frame", nil, mc)
    mh:SetPoint("TOPLEFT", 12, -60); mh:SetSize(DROPS_W, 20)
    local mhb = mh:CreateTexture(nil, "BACKGROUND")
    mhb:SetAllPoints(); mhb:SetColorTexture(M.RGB("panel"))
    for _, c in ipairs(MCOLS) do
        local fs = M.Text(mh, 10, "mute", c[4])
        fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3]); fs:SetText(c[1])
    end
    mc.list = M.List(mc, DROPS_W, 13 * MROW, MROW, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.08)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 6, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.cells = {}
        for k, c in ipairs(MCOLS) do
            local fs = M.Text(r, 11, k == 5 and "gold" or "text", c[4])
            fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3])
            r.cells[k] = fs
        end
        r:SetScript("OnEnter", function(s)
            local x = s.entry
            if not (x and x.id) then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            if not pcall(GameTooltip.SetItemByID, GameTooltip, x.id) then GameTooltip:AddLine(FG:ItemName(x.id), 1, 1, 1) end
            GameTooltip:AddLine(" ")
            local price = FG:GetPrice(x.id)
            GameTooltip:AddDoubleLine(L["Auction price:"], price and FG.FormatMoney(price) or "-")
            if (x.vendor or 0) > 0 then GameTooltip:AddDoubleLine(L["Vendors pay:"], FG.FormatMoney(x.vendor)) end
            if x.skin then GameTooltip:AddLine(L["Skinned from the corpse (needs Skinning)."], 0.6, 0.8, 1, true) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s)
            local x = s.entry
            if x and x.id and IsShiftKeyDown() and ChatEdit_InsertLink then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(x.id)
                if link then ChatEdit_InsertLink(link) end
            end
        end)
        return r
    end, function(r, x)
        r.entry = x
        if x.header then
            r.icon:Hide()
            r.cells[1]:SetText("|cffffd100" .. x.header .. "|r")
            for k = 2, 5 do r.cells[k]:SetText("") end
            return
        end
        r.icon:Show()
        r.icon:SetTexture(x.id and FG:ItemIcon(x.id) or "Interface\\Icons\\INV_Misc_Bag_10")
        if not x.id then
            r.cells[1]:SetText(L["|cff8b93a0Other drops (rare world drops and gear)|r"])
            for k = 2, 4 do r.cells[k]:SetText("") end
            r.cells[5]:SetText(FG.FormatMoney(math.floor(x.perKill + 0.5)))
            return
        end
        r.cells[1]:SetText(FG:ColoredItemName(x.id))
        r.cells[2]:SetText(E.Pct(x.chance))
        r.cells[3]:SetText(x.stack > 1 and ("x" .. x.stack) or "")
        r.cells[4]:SetText(x.each > 0 and FG.FormatMoney(math.floor(x.each + 0.5)) or L["|cff9a9a9a-|r"])
        r.cells[5]:SetText(FG.FormatMoney(math.floor(x.perKill + 0.5)))
    end)
    mc.list:SetPoint("TOPLEFT", mc, "TOPLEFT", 12, -82)

    -- where it spawns: a button for each zone (the number of spawns), which navigates to the thick of them (or the nearest when you are there)
    local zp = M.Panel(mc, "panel", "border")
    zp:SetPoint("TOPLEFT", mc, "TOPLEFT", DROPS_W + 24, -60)
    zp:SetSize(MW - DROPS_W - 36, 13 * MROW + 22)
    local zt = M.Text(zp, 10, "mute")
    zt:SetPoint("TOPLEFT", 10, -8); zt:SetText(L["WHERE IT SPAWNS"])
    mc.zones = {}
    for i = 1, 9 do
        local b = M.Button(zp, "", MW - DROPS_W - 56, 26)
        b:SetPoint("TOPLEFT", zp, "TOPLEFT", 10, -26 - (i - 1) * 32)
        b.label:SetFont(M.FONT, 11, "")
        b:SetScript("OnClick", function(s) if s.zone then E.GoTo(mc.mob, s.zone) end end)
        b:Hide()
        mc.zones[i] = b
    end
    mc.noZone = M.Text(zp, 11, "mute")
    mc.noZone:SetPoint("TOPLEFT", 10, -30); mc.noZone:SetWidth(MW - DROPS_W - 56); mc.noZone:SetWordWrap(true)
    mc.noZone:SetText(L["No spawn points are known for this mob."])
    mc.note = M.Text(mc, 10, "mute")
    mc.note:SetPoint("BOTTOMLEFT", 16, 12); mc.note:SetWidth(MW - 32)
    mc.note:SetWordWrap(true)
    p:HookScript("OnHide", function() mc:Hide() end)

    -- the point to go to in a zone: the nearest spawn when you are in that zone, else the spawn with the most others around it
    function E.Spot(z, mapID)
        local here = FG.PlayerMapID and FG.PlayerMapID()
        local px, py
        if here == mapID and C_Map and C_Map.GetPlayerMapPosition then
            local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if ok and pos then px, py = FG.Plain(pos:GetXY()); if px and py then px, py = px * 100, py * 100 end end
        end
        local best, bestK
        for _, v in ipairs(z.pts) do
            local x, y = E.Unpack(v)
            local k
            if px then
                k = -((x - px) ^ 2 + (y - py) ^ 2)
            else
                k = 0
                for _, w in ipairs(z.pts) do
                    local x2, y2 = E.Unpack(w)
                    if (x - x2) ^ 2 + (y - y2) ^ 2 < 16 then k = k + 1 end
                end
            end
            if not bestK or k > bestK then best, bestK = { x, y }, k end
        end
        return best
    end

    function E.GoTo(e, z)
        local mapID = FG:MapIDForZone(z.id)
        local zone = FG:ZoneName(z.id)
        if not mapID then FG:Print((L["The map for %s could not be found."]):format(zone)) return end
        local pt = E.Spot(z, mapID)
        if not pt then return end
        FG:SetWaypoint(mapID, pt[1], pt[2], e.name)
        FG:OpenMap(mapID)
        if FG.NavSet then FG:NavSet({ map = mapID, x = pt[1], y = pt[2], name = e.name, zone = zone }) end
        FG:Print((L["Navigating to %s in %s (%.1f, %.1f), where most of them spawn."]):format(e.name, zone, pt[1], pt[2]))
    end

    function E.ShowMob(e)
        PriceMob(e)
        mc.mob = e
        mc.title:SetText(e.name .. (e.elite and L["  |cffffb347elite|r"] or ""))
        local bits = { ("Level %d"):format(e.level) }
        if e.ctype then bits[#bits + 1] = e.ctype end
        if (e.hp or 0) > 0 then bits[#bits + 1] = e.hp .. " health" end
        bits[#bits + 1] = "a kill is worth " .. FG.FormatMoney(math.floor(e.value + 0.5))
        if e.skinValue > 0 then bits[#bits + 1] = "+ " .. FG.FormatMoney(math.floor(e.skinValue + 0.5)) .. " skinned" end
        mc.sub:SetText(table.concat(bits, "   |   "))
        local loot, skin = {}, {}
        for _, x in ipairs(e.drops) do if x.skin then skin[#skin + 1] = x else loot[#loot + 1] = x end end
        local function ByValue(a, b) if a.perKill ~= b.perKill then return a.perKill > b.perKill end return a.chance > b.chance end
        table.sort(loot, ByValue); table.sort(skin, ByValue)
        local data = {}
        for _, x in ipairs(loot) do data[#data + 1] = x end
        if e.other >= 1 then data[#data + 1] = { perKill = e.other } end
        if #skin > 0 then
            data[#data + 1] = { header = "Skinning" }
            for _, x in ipairs(skin) do data[#data + 1] = x end
        end
        mc.list:SetData(data, false)
        for i, b in ipairs(mc.zones) do
            local z = e.zones[i]
            if z then
                local name = FG:ZoneName(z.id)
                if name:find("^Forever zone") then name = "Zone " .. z.id end
                b.zone = z
                b:SetLabel((L["%s  |cff8b93a0%d %s|r"]):format(name, z.n, z.n == 1 and "spawn" or "spawns"))
                b.tip = L["Navigate to "] .. e.name .. L[" in "] .. name .. L[": the map opens with a waypoint where most of them spawn (the nearest one when you are in the zone)."]
                b:Show()
            else
                b.zone = nil
                b:Hide()
            end
        end
        mc.noZone:SetShown(#e.zones == 0)
        mc.note:SetText((L["Chances are per kill, from %d kills recorded on Wowhead's WoW Forever pages. Values: the Auction House after the cut, or the vendor price when it pays more. Click a zone to navigate there."]):format(e.sample or 0))
        mc:Show()
    end

    P.frame = p
    local redraw = function() if p:IsVisible() then P.Refresh(false) end end
    local itemsVisible = function() return p:IsVisible() and P.view ~= nil and P.view.itemsFilter ~= nil end
    local myShow, myGo, mySpot = E.ShowMob, E.GoTo, E.Spot
    Use = function()
        CTX = ctx
        E.redraw, E.ShowMob, E.GoTo, E.Spot, E.itemsVisible = redraw, myShow, myGo, mySpot, itemsVisible
    end
    local obj = {}
    function obj:Refresh(why)
        E.retries = 0
        P.Refresh(false)
        if mc:IsShown() and mc.mob then mc.list:Update() end
    end
    return obj
end

M.AddPage("economy", L["Economy"], M.ICON.gold, function(p)
    return BuildPage(p, { sections = ECON_SECTIONS, cfgKey = "mecon", default = "craft" }, L["Economy"],
        L["What to make, gather and flip at today's prices."])
end, 3)
M.AddPage("database", L["Database"], "Interface\\Icons\\INV_Misc_Book_09", function(p)
    return BuildPage(p, { sections = DB_SECTIONS, cfgKey = "mdb", default = "items" }, L["Database"],
        L["Every item, every mob and its drops, and your bags."])
end, 4)
