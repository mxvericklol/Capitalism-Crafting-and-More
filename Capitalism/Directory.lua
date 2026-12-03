-- Capitalism!: the directory of trainers and vendors (engine). The Modern page "Trainers & Vendors" (Modern/Directory.lua) shows it.
--
-- Trainers : our own list of the profession trainers (Data_Training.lua: every rank, who can use them), and with the QuestieDB addon
--            installed every NPC that is flagged as a trainer.
-- Vendors  : with QuestieDB (its NPC and item databases, read through their public API only) every NPC that sells things and every item a
--            vendor sells; without it, the vendors we know for the crafting staples (Data_Vendors.lua).
-- Both are put in categories by what they do (cooking supplies, the cooking trainer, ...), and an item name can be searched: the item's
-- sellers, and for a craft the trainers who teach it, are listed, and the nearest one can be navigated to.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local Dir = { byId = {}, cats = {}, catByKey = {}, soldBy = {}, sells = {}, itemNames = {}, itemSeen = {}, progress = 0, auctioneers = {}, ahItems = {} }
FG.Dir = Dir

-- the NPC flags of this database (the older numbering): 4 vendor, 16 trainer, 128 innkeeper (who sells food and drink)
local FLAG_TRAINER, FLAG_VENDOR, FLAG_INN, FLAG_AUCTIONEER = 16, 4, 128, 4096

local band = (bit and bit.band) or function(a, b) return (a % (b * 2) >= b) and b or 0 end

---------------------------------------------------------------------------
-- Which side can use an NPC
---------------------------------------------------------------------------
local function PlayerSide()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    return f == "Horde" and "H" or (f == "Alliance" and "A" or nil)
end

function Dir.Usable(e)
    local side = PlayerSide()
    if not side or not e.fac or e.fac == "" then return true end
    return e.fac:find(side, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- Categories: what an NPC does
---------------------------------------------------------------------------
local PROFS = D.trainingOrder or { "Leatherworking", "Engineering", "Alchemy", "Blacksmithing", "Tailoring", "Enchanting", "Cooking", "First Aid", "Fishing", "Herbalism", "Mining", "Skinning" }

-- vendor categories, first match wins: { label, { words in the NPC's title or name } }
local VENDOR_RULES = {
    { "Cooking supplies", { "cooking" } },
    { "Alchemy supplies", { "alchemy", "alchemist" } },
    { "Blacksmithing & mining supplies", { "blacksmith", "mining", "miner" } },
    { "Engineering supplies", { "engineer" } },
    { "Leatherworking & skinning supplies", { "leatherwork", "skinning", "tanner" } },
    { "Tailoring supplies", { "tailor", "cloth" } },
    { "Enchanting supplies", { "enchant" } },
    { "First aid supplies", { "first aid", "bandage" } },
    { "Fishing supplies", { "fishing", "fisher" } },
    { "Herbalism supplies", { "herb" } },
    { "Reagents", { "reagent", "poison", "gem" } },
    { "Food & drink", { "food", "drink", "baker", "bread", "vintner", "butcher", "fruit", "cheese", "tavern", "innkeeper", "barkeep" } },
    { "Ammunition & ranged", { "ammo", "arrow", "bullet", "bow", "gun", "ranged", "thrown" } },
    { "Weapons", { "weapon", "sword", "axe", "mace", "dagger", "staff", "polearm" } },
    { "Armor", { "armor", "armour", "shield", "mail", "plate" } },
    { "Mounts & pets", { "mount", "horse", "ram", "kodo", "raptor", "wolf", "pet", "riding", "stable" } },
    { "Trade goods", { "trade goods", "trade supplies", "supplies" } },
    { "General goods", { "general", "merchant", "vendor", "goods", "wares" } },
}

local function Has(s, words)
    for _, w in ipairs(words) do if s:find(w, 1, true) then return true end end
    return false
end

local function VendorCategory(sub, name)
    local s = ((sub or "") .. " " .. (name or "")):lower()
    for _, r in ipairs(VENDOR_RULES) do
        if Has(s, r[2]) then return r[1] end
    end
    return "Other vendors"
end

local function TrainerCategory(sub, name, prof)
    if prof then return prof end
    local s = ((sub or "") .. " " .. (name or "")):lower()
    for _, p in ipairs(PROFS) do
        if s:find(p:lower(), 1, true) then return p end
    end
    if s:find("class", 1, true) or s:find("warrior") or s:find("mage") or s:find("rogue") or s:find("priest") or s:find("paladin") or s:find("hunter")
        or s:find("druid") or s:find("shaman") or s:find("warlock") then return "Class trainers" end
    if s:find("weapon", 1, true) then return "Weapon masters" end
    if s:find("riding", 1, true) or s:find("mount", 1, true) then return "Riding trainers" end
    return "Other trainers"
end

local function Category(group, label)
    local key = group .. "|" .. label
    local c = Dir.catByKey[key]
    if not c then
        c = { key = key, group = group, label = label, entries = {} }
        Dir.catByKey[key] = c
        Dir.cats[#Dir.cats + 1] = c
    end
    return c
end

local function AddToCategory(e, group, label)
    local c = Category(group, label)
    c.entries[#c.entries + 1] = e
    e.cats = e.cats or {}
    e.cats[#e.cats + 1] = c
end

---------------------------------------------------------------------------
-- Entries
---------------------------------------------------------------------------
-- an NPC: { id, name, sub (title), zone, fac ("A", "H", "AH" or nil), trainer, vendor, prof, ranks }
local function Entry(id, name)
    local e = Dir.byId[id]
    if not e then
        e = { id = id, name = name or ("NPC " .. id) }
        Dir.byId[id] = e
    elseif name and (not e.name or e.name:find("^NPC ")) then
        e.name = name
    end
    return e
end
Dir.Entry = Entry

local function FactionOf(a, h)
    local ua, uh = (a or 0) >= 0, (h or 0) >= 0
    if ua and uh then return "AH" elseif ua then return "A" elseif uh then return "H" end
    return nil
end

-- our own profession trainers: instant
local function LoadTrainers()
    for prof, ranks in pairs(D.training or {}) do
        for _, row in ipairs(ranks) do
            local rank, minSkill, minLevel, cost, _, list = row[1], row[2], row[3], row[4], row[5], row[6]
            for _, t in ipairs(list or {}) do
                local e = Entry(t[1], t[2])
                if not e.trainer then
                    e.trainer, e.prof, e.sub = true, prof, prof .. " Trainer"
                    e.zone = (t[3] and t[3][1]) or e.zone
                    e.fac = FactionOf(t[4], t[5])
                    e.ranks = {}
                    AddToCategory(e, "Trainers", prof)
                end
                e.ranks[#e.ranks + 1] = { rank = rank, skill = minSkill, level = minLevel, cost = cost }
            end
        end
    end
end

-- the auctioneers (Data_Auctioneers.lua): they need no other addon; their spots are put with the NPC spots the navigation reads
local function LoadAuctioneers()
    D.npcSpots = D.npcSpots or {}
    for _, a in ipairs(D.auctioneers or {}) do
        local id, name, fac, spots = a[1], a[2], a[3], a[4]
        local e = Entry(id, name)
        e.fac = e.fac or (fac ~= "" and fac or nil)
        e.zone = e.zone or (spots[1] and spots[1][1])
        if not e.auctioneer then
            e.auctioneer = true
            Dir.auctioneers[#Dir.auctioneers + 1] = e
            AddToCategory(e, "Services", "Auctioneers")
        end
        if not D.npcSpots[id] then
            local list = {}
            for _, sp in ipairs(spots) do list[#list + 1] = { sp[1], 0, sp[2], sp[3] } end
            D.npcSpots[id] = list
        end
    end
end

-- the vendors of the staples we know (no QuestieDB): item -> vendors
local function LoadSeed()
    for item, list in pairs(D.vendorSeed or {}) do
        for _, v in ipairs(list) do
            local e = Entry(v[1], v[2])
            if not e.vendor then
                e.vendor = true
                e.zone = e.zone or v[3]
                e.fac = e.fac or FactionOf(v[4], v[5])
                e.seed = true
            end
            local sold = Dir.sells[e.id]
            if not sold then sold = {}; Dir.sells[e.id] = sold end
            sold[#sold + 1] = item
        end
        Dir.soldBy[item] = Dir.soldBy[item] or {}
        local s = Dir.soldBy[item]
        for _, v in ipairs(list) do s[#s + 1] = v[1] end
    end
end

---------------------------------------------------------------------------
-- QuestieDB: every trainer and vendor, and what vendors sell (read in slices, so the game keeps drawing)
---------------------------------------------------------------------------
local function Questie()
    local n, i = rawget(_G, "NpcDB"), rawget(_G, "ItemDB")
    if n and n.GetAllIds and n.npcFlags then return n, i end
    return nil
end

function Dir.HasQuestie() return Questie() ~= nil end

local co, loading
function Dir.Loading() return loading end
function Dir.Ready() return Dir.ready end

local function Work(npcDB, itemDB)
    local function Slice()
        if debugprofilestop() - Dir.sliceStart > 8 then
            coroutine.yield()
        end
    end
    -- 1. NPCs
    local ids = npcDB.GetAllIds()
    local total = #ids
    for i = 1, total do
        local id = ids[i]
        local flags = npcDB.npcFlags(id)
        if flags and flags > 0 then
            Dir.flagCount = Dir.flagCount or {}
            Dir.flagCount[flags] = (Dir.flagCount[flags] or 0) + 1
            local isT, isV = band(flags, FLAG_TRAINER) > 0, (band(flags, FLAG_VENDOR) > 0 or band(flags, FLAG_INN) > 0)
            local isA = band(flags, FLAG_AUCTIONEER) > 0 and npcDB.spawns and npcDB.spawns(id) ~= nil
            if isT or isV or isA then
                local name = npcDB.name(id)
                if name then
                    local e = Entry(id, name)
                    e.sub = e.sub or npcDB.subName(id)
                    e.zone = e.zone or npcDB.zoneID(id)
                    e.fac = e.fac or npcDB.friendlyToFaction(id)
                    if isA and not e.auctioneer then
                        e.auctioneer = true
                        Dir.auctioneers[#Dir.auctioneers + 1] = e
                        AddToCategory(e, "Services", "Auctioneers")
                    end
                    if isT and not e.trainer then
                        e.trainer = true
                        AddToCategory(e, "Trainers", TrainerCategory(e.sub, name, nil))
                    end
                    if isV and not e.vendorCat then
                        e.vendor, e.vendorCat = true, true
                        AddToCategory(e, "Vendors", VendorCategory(e.sub, name))
                    end
                end
            end
        end
        Dir.progress = 0.5 * i / total
        Slice()
    end
    -- 2. items: who sells what
    if itemDB and itemDB.GetAllIds and itemDB.vendors then
        local items = itemDB.GetAllIds()
        local n = #items
        for i = 1, n do
            local id = items[i]
            local v = itemDB.vendors(id)
            if v and #v > 0 then
                Dir.soldBy[id] = Dir.soldBy[id] or v
                local nm = itemDB.name(id)
                if nm and not Dir.itemSeen[id] then
                    Dir.itemSeen[id] = true
                    Dir.itemNames[#Dir.itemNames + 1] = { id = id, name = nm, low = nm:lower() }
                end
                for _, npc in ipairs(v) do
                    local list = Dir.sells[npc]
                    if not list then list = {}; Dir.sells[npc] = list end
                    list[#list + 1] = id
                end
            end
            Dir.progress = 0.5 + 0.5 * i / n
            Slice()
        end
    end
    -- 3. the items of the Auction House (the saved scan prices): searchable, and an auctioneer provides them
    local prices = FG.db and FG.db.prices
    if prices then
        local n = 0
        for id in pairs(prices) do
            Dir.ahItems[id] = true
            if not Dir.itemSeen[id] then
                local nm = (itemDB and itemDB.name and itemDB.name(id)) or (D.names and D.names[id])
                if nm then
                    Dir.itemSeen[id] = true
                    Dir.itemNames[#Dir.itemNames + 1] = { id = id, name = nm, low = nm:lower(), ah = true }
                end
            end
            n = n + 1
            if n % 200 == 0 then Slice() end
        end
    end
    -- the vendors of the seed that QuestieDB does not flag: they are vendors all the same
    for npc in pairs(Dir.sells) do
        local e = Dir.byId[npc]
        if e and not e.vendorCat then
            e.vendor, e.vendorCat = true, true
            AddToCategory(e, "Vendors", VendorCategory(e.sub, e.name))
        end
    end
end

-- the crafts: what teaches an item, and the recipes we can search by their product
local productRecipes, recipeItem
local function IndexRecipes()
    if productRecipes then return end
    productRecipes, recipeItem = {}, {}
    for _, r in ipairs(D.recipes or {}) do
        local list = productRecipes[r[4]]
        if not list then list = {}; productRecipes[r[4]] = list end
        list[#list + 1] = r
        local src = D.recipeSrc and D.recipeSrc[r[1]]
        if src and src[1] and src[1] ~= 0 then
            recipeItem[src[1]] = recipeItem[src[1]] or {}
            table.insert(recipeItem[src[1]], r)
        end
        local nm = D.names and D.names[r[4]]
        if nm and not Dir.itemSeen[r[4]] then
            Dir.itemSeen[r[4]] = true
            Dir.itemNames[#Dir.itemNames + 1] = { id = r[4], name = nm, low = nm:lower() }
        end
        -- the vendors and trainers of the recipe (Wowhead): known by name for the NPC search, also without QuestieDB
        for j, s in ipairs(src and src[3] or {}) do
            if (s[1] == "v" or s[1] == "t") and s[2] and s[3] then
                local e = Entry(s[2], s[3])
                e.zone = e.zone or (s[6] and s[6][1])
                if not e.fac then
                    local f = src[4] and src[4][j]
                    e.fac = (f == 1 and "A") or (f == 2 and "H") or nil
                end
                if s[1] == "v" then e.recipeVendor = true else e.recipeTrainer = true end
            end
        end
    end
end

-- the NPCs whose name (or title) contains the text: the names that start with it first, then the rest, by name
function Dir.SearchNPCs(text, limit)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return {} end
    IndexRecipes()
    local starts, has, title = {}, {}, {}
    for _, e in pairs(Dir.byId) do
        if e.name and not e.name:find("^NPC %d") then
            if not e.low or e.lowOf ~= e.name then e.low, e.lowOf = e.name:lower(), e.name end
            local p = e.low:find(text, 1, true)
            if p == 1 then starts[#starts + 1] = e
            elseif p then has[#has + 1] = e
            elseif e.sub and e.sub:lower():find(text, 1, true) then title[#title + 1] = e end
        end
    end
    local function ByName(a, b)
        if a.low ~= b.low then return a.low < b.low end
        local ua, ub = Dir.Usable(a), Dir.Usable(b)
        if ua ~= ub then return ua end
        return a.id < b.id
    end
    local out = {}
    for _, t in ipairs({ starts, has, title }) do
        table.sort(t, ByName)
        for _, e in ipairs(t) do
            if #out >= (limit or 30) then return out end
            out[#out + 1] = e
        end
    end
    return out
end

-- what an NPC is, in a word or two: "Alchemy trainer", "recipe vendor", its title...
function Dir.Role(e)
    if e.auctioneer then return "Auctioneer" end
    if e.sub and e.sub ~= "" then return e.sub end
    if e.trainer or e.recipeTrainer then return e.prof and (e.prof .. " trainer") or "Trainer" end
    if e.recipeVendor then return "Recipe vendor" end
    if e.vendor then return "Vendor" end
    return ""
end

-- the tier of a profession trainer and the skill levels it takes you through: { tier text, skill text, level text } or nil
local TIER_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local TIER_COLORS = { "|cffcccccc", "|cff40e040", "|cff4da6ff", "|cffc060ff" }
Dir.TIER_NAMES, Dir.TIER_COLORS = TIER_NAMES, TIER_COLORS
function Dir.Tiers(e)
    if not (e.ranks and #e.ranks > 0) then return nil end
    local lo, hi, minSkill, minLevel = 99, 0, 99999, 99999
    for _, rk in ipairs(e.ranks) do
        lo, hi = math.min(lo, rk.rank), math.max(hi, rk.rank)
        minSkill, minLevel = math.min(minSkill, rk.skill), math.min(minLevel, rk.level)
    end
    local function Name(r) return TIER_COLORS[r] .. (TIER_NAMES[r] or "?") .. "|r" end
    local tier = (lo == hi) and Name(lo) or (Name(lo) .. " - " .. Name(hi))
    local skill = ("%d - %d"):format(minSkill, hi * 75)                 -- a tier carries you to 75, 150, 225 or 300
    return tier, skill, minLevel
end

-- the order of the trainers: the lowest tiers first (a trainer that carries you to 75, then 150, then 225, then 300), the highest at the bottom
function Dir.TrainerKey(e)
    if not (e.ranks and #e.ranks > 0) then return 9000 end
    local hi, lo = 0, 99999
    for _, rk in ipairs(e.ranks) do hi, lo = math.max(hi, rk.rank), math.min(lo, rk.skill) end
    return hi * 1000 + lo / 1000
end

-- the auctioneers as the game's databases give them: written to the saved variables as lines (a tool: /cap dir export); tools/build_auctioneers.py makes Data_Auctioneers.lua of them
function Dir.ExportAuctioneers()
    local out = {}
    for _, e in ipairs(Dir.auctioneers) do
        local spots = FG.QuestieSpots and FG:QuestieSpots(e.id) or (D.npcSpots and D.npcSpots[e.id]) or {}
        local parts = {}
        for _, sp in ipairs(spots) do parts[#parts + 1] = ("%d,%.1f,%.1f"):format(sp[1], sp[3], sp[4]) end
        if #parts > 0 then out[#out + 1] = ("%d|%s|%s|%s"):format(e.id, e.name, e.fac or "", table.concat(parts, ";")) end
    end
    FG.db.dirExport = table.concat(out, "#")
    return #out
end

-- a few numbers about what was read (for /cap dir)
function Dir.Stats()
    local nT, nV, nCat = 0, 0, #Dir.cats
    for _, e in pairs(Dir.byId) do
        if e.trainer then nT = nT + 1 end
        if e.vendor then nV = nV + 1 end
    end
    local nSold = 0
    for _ in pairs(Dir.soldBy) do nSold = nSold + 1 end
    local top = {}
    for f, n in pairs(Dir.flagCount or {}) do top[#top + 1] = { f, n } end
    table.sort(top, function(a, b) return a[2] > b[2] end)
    local s = {}
    for i = 1, math.min(8, #top) do s[#s + 1] = top[i][1] .. "x" .. top[i][2] end
    local g1, g2 = UnitFactionGroup and UnitFactionGroup("player")
    local ex = ""
    for _, e in pairs(Dir.byId) do
        if e.name == "Borya" or e.name == "Alexandra Bolero" then ex = ex .. (" %s:%s:%s:%s"):format(e.name, tostring(e.fac), tostring(e.zone), tostring(rawget(_G, "NpcDB") and NpcDB.friendlyToFaction(e.id))) end
    end
    Dir.sampleFac = ex
    local au = {}
    for i, e in ipairs(Dir.auctioneers) do
        local sp = FG:NPCSpots(e.id)
        au[#au + 1] = ("%s[%s|%s|%d]"):format(e.name, tostring(e.zone), sp[1] and sp[1].zone or "-", #sp)
    end
    ex = ex .. " AUC=" .. #Dir.auctioneers .. ": " .. table.concat(au, "; ")
    if FG.db then FG.db.dirDebug = table.concat(au, "; ") end
    return ("faction=%s/%s side=%s ready=%s questie=%s trainers=%d vendors=%d categories=%d itemsSold=%d names=%d flags: %s |%s"):format(tostring(g1), tostring(g2), tostring(PlayerSide()), tostring(Dir.ready), tostring(Dir.HasQuestie()), nT, nV, nCat, nSold, #Dir.itemNames, table.concat(s, " "), ex)
end

-- starts reading everything (once); done() when finished; progress is Dir.progress (0 to 1)
function Dir.Load(done)
    if Dir.ready or loading then
        if done and Dir.ready then done() end
        return
    end
    loading = true
    LoadTrainers()
    LoadAuctioneers()
    LoadSeed()
    IndexRecipes()
    local npcDB, itemDB = Questie()
    local function Finish()
        loading, Dir.ready, Dir.progress = false, true, 1
        -- the seed vendors that nothing else categorised
        for _, e in pairs(Dir.byId) do
            if e.vendor and not e.vendorCat then
                e.vendorCat = true
                AddToCategory(e, "Vendors", VendorCategory(e.sub, e.name))
            end
        end
        local order = {}
        for i, p in ipairs(PROFS) do order[p] = i end
        table.sort(Dir.cats, function(a, b)
            if a.group ~= b.group then
                local g = { Services = 1, Trainers = 2, Vendors = 3 }       -- the auctioneers first
                return (g[a.group] or 9) < (g[b.group] or 9)
            end
            local oa, ob = order[a.label], order[b.label]
            if oa or ob then return (oa or 99) < (ob or 99) end
            return a.label < b.label
        end)
        for _, c in ipairs(Dir.cats) do
            if c.group == "Trainers" then
                table.sort(c.entries, function(a, b)
                    local ka, kb = Dir.TrainerKey(a), Dir.TrainerKey(b)
                    if ka ~= kb then return ka < kb end
                    return (a.name or "") < (b.name or "")
                end)
            else
                table.sort(c.entries, function(a, b) return (a.name or "") < (b.name or "") end)
            end
        end
        if done then done() end
    end
    if not npcDB then Finish() return end
    co = coroutine.create(function() Work(npcDB, itemDB) end)
    local function Pump()
        Dir.sliceStart = debugprofilestop()
        local ok, err = coroutine.resume(co)
        if not ok then
            if geterrorhandler then geterrorhandler()(err) end
            Finish()
        elseif coroutine.status(co) == "dead" then
            Finish()
        else
            C_Timer.After(0.03, Pump)
        end
    end
    Pump()
end

---------------------------------------------------------------------------
-- Searching items, and who provides one
---------------------------------------------------------------------------
-- the items whose name contains the text (the names that start with it first)
function Dir.Search(text, limit)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return {} end
    local starts, has = {}, {}
    for _, it in ipairs(Dir.itemNames) do
        local p = it.low:find(text, 1, true)
        if p == 1 then starts[#starts + 1] = it elseif p then has[#has + 1] = it end
    end
    local function ByName(a, b) return a.low < b.low end
    table.sort(starts, ByName)
    table.sort(has, ByName)
    local out = {}
    for _, t in ipairs({ starts, has }) do
        for _, it in ipairs(t) do
            if #out >= (limit or 30) then return out end
            out[#out + 1] = it
        end
    end
    return out
end

-- the NPCs that provide an item: vendors that sell it, trainers that teach the craft that makes it, and who sells the recipe
-- returns rows { e = entry, note = "sells it" | "teaches <recipe>" | "sells the recipe" }
function Dir.Providers(itemId, withOther)
    IndexRecipes()
    local out, seen = {}, {}
    local function Add(id, note, kind, name, zone)
        local key = id .. "|" .. note
        if seen[key] then return end
        seen[key] = true
        local e = Entry(id, name)
        if not e.sub and rawget(_G, "NpcDB") then e.sub = NpcDB.subName and NpcDB.subName(id) end
        if not e.zone then e.zone = zone or (rawget(_G, "NpcDB") and NpcDB.zoneID and NpcDB.zoneID(id)) end
        if rawget(_G, "NpcDB") and NpcDB.name and (not name) and e.name:find("^NPC ") then e.name = NpcDB.name(id) or e.name end
        if not e.fac and rawget(_G, "NpcDB") and NpcDB.friendlyToFaction then e.fac = NpcDB.friendlyToFaction(id) end
        out[#out + 1] = { e = e, note = note, kind = kind }
    end
    for _, id in ipairs(Dir.soldBy[itemId] or {}) do Add(id, "sells it", "vendor") end
    for _, r in ipairs(productRecipes[itemId] or {}) do
        local src = D.recipeSrc and D.recipeSrc[r[1]]
        local rname = src and src[2] or "the recipe"
        for _, s in ipairs(src and src[3] or {}) do
            if s[1] == "t" then Add(s[2], "teaches " .. rname:gsub("^%a+:%s*", ""), "trainer", s[3], s[6] and s[6][1])
            elseif s[1] == "v" then Add(s[2], "sells the recipe", "vendor", s[3], s[6] and s[6][1]) end
        end
    end
    for _, r in ipairs(recipeItem[itemId] or {}) do
        local src = D.recipeSrc and D.recipeSrc[r[1]]
        for _, s in ipairs(src and src[3] or {}) do
            if s[1] == "v" then Add(s[2], "sells it", "vendor", s[3], s[6] and s[6][1]) end
        end
    end
    if Dir.ahItems[itemId] then
        for _, e in ipairs(Dir.NearestAuctioneers(8)) do out[#out + 1] = { e = e, note = L["Auction House"], kind = "auctioneer" } end
        if withOther then                                    -- the other faction's houses too (the page's switch is on)
            for _, e in ipairs(Dir.NearestAuctioneers(6, true)) do out[#out + 1] = { e = e, note = L["Auction House"], kind = "auctioneer" } end
        end
    end
    table.sort(out, function(a, b)
        if (a.kind == "auctioneer") ~= (b.kind == "auctioneer") then return b.kind == "auctioneer" end
        local ua, ub = Dir.Usable(a.e), Dir.Usable(b.e)
        if ua ~= ub then return ua end
        local ka, kb = Dir.TrainerKey(a.e), Dir.TrainerKey(b.e)
        if ka ~= kb then return ka < kb end
        return (a.e.name or "") < (b.e.name or "")
    end)
    return out
end

-- the items a vendor sells (names), for a tooltip
function Dir.Sold(npcId, limit)
    local out = {}
    for _, id in ipairs(Dir.sells[npcId] or {}) do
        out[#out + 1] = id
        if #out >= (limit or 14) then break end
    end
    return out
end

---------------------------------------------------------------------------
-- Where, and the nearest
---------------------------------------------------------------------------
local function PlayerPoint()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local x, y = FG.Plain(pos:GetXY())
    if not (x and y) or (x == 0 and y == 0) then return nil end
    return FG:NavPoint(map, x, y)
end

-- the best spot of an NPC for the player now, with a rough cost in seconds (same continent: the walk; elsewhere: a large number)
local function BestSpot(e, pc, px, py)
    local spots = FG:NPCSpots(e.id)
    local best, bc
    for _, s in ipairs(spots) do
        local cont, ex, sy = FG:NavPoint(s.mapID, s.x / 100, s.y / 100)
        local cost
        if cont and pc and cont == pc then cost = FG.NavSeconds(math.sqrt((ex - px) ^ 2 + (sy - py) ^ 2)) else cost = 5000 end
        if not bc or cost < bc then best, bc = s, cost end
    end
    return best, bc
end

local function Go(e, s)
    FG:SetWaypoint(s.mapID, s.x, s.y, e.name)
    if FG.NavSet then FG:NavSet({ map = s.mapID, x = s.x, y = s.y, name = e.name, zone = s.zone }) end
    FG:Print((L["Navigating to %s in %s (%.1f, %.1f)."]):format(e.name, s.zone or "?", s.x, s.y))
end

-- navigate to this NPC (its nearest spot); false when no coordinates are known
function Dir.NavigateTo(e)
    local pc, px, py = PlayerPoint()
    local s = BestSpot(e, pc, px, py)
    if not s then
        FG:Print((L["No coordinates are known for %s."]):format(e.name))
        return false
    end
    Go(e, s)
    return true
end

-- the nearest of some entries ({ e = entry } rows), by the time it takes to get there; the ones the player cannot use are left out
function Dir.Closest(rows)
    local pc, px, py = PlayerPoint()
    local cands = {}
    for _, r in ipairs(rows) do
        local e = r.e or r
        if Dir.Usable(e) then
            local s, c = BestSpot(e, pc, px, py)
            if s then cands[#cands + 1] = { e = e, s = s, cost = c } end
        end
    end
    if #cands == 0 then return nil end
    table.sort(cands, function(a, b) return a.cost < b.cost end)
    -- the few nearest by distance get the route assistant's estimate (flights, boats, zeppelins), the others cannot beat them
    local best, bt
    for i = 1, math.min(4, #cands) do
        local c = cands[i]
        local t = c.cost
        if FG.PlanTravel then
            local ok, legs, total = pcall(FG.PlanTravel, FG, { map = c.s.mapID, x = c.s.x, y = c.s.y, name = c.e.name })
            if ok and legs and total then t = total end
        end
        if not bt or t < bt then best, bt = c, t end
    end
    return best.e, best.s, bt
end

-- the n auctioneers nearest to the player that the player can use (other = true: the ones the player cannot use, the other faction's)
function Dir.NearestAuctioneers(n, other)
    local pc, px, py = PlayerPoint()
    local cands = {}
    for _, e in ipairs(Dir.auctioneers) do
        if Dir.Usable(e) ~= (other and true or false) then
            local s, c = BestSpot(e, pc, px, py)
            if s then cands[#cands + 1] = { e = e, cost = c, where = s.zone or s.mapID } end
        end
    end
    table.sort(cands, function(a, b) return a.cost < b.cost end)
    -- one auctioneer for each place (a house has several auctioneers standing together): the nearest cities first
    local out, seen = {}, {}
    for _, c in ipairs(cands) do
        if not seen[c.where] and #out < n then
            seen[c.where] = true
            out[#out + 1] = c.e
        end
    end
    return out
end

-- the nearest auctioneer of all of them (not only the few listed): false when none has a known place
function Dir.NavigateClosestAuctioneer()
    local rows = {}
    for _, e in ipairs(Dir.auctioneers) do rows[#rows + 1] = { e = e } end
    return Dir.NavigateClosest(rows)
end

function Dir.NavigateClosest(rows)
    local e, s = Dir.Closest(rows)
    if not e then
        FG:Print(L["None of them has known coordinates that you can use."])
        return false
    end
    Go(e, s)
    return true
end
