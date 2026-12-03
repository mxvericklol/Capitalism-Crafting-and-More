-- Capitalism!: your characters, for the Alts page (Modern/Alts.lua). Each character notes who it is when it logs in and whenever that
-- changes: level, class, race, its professions and their skill, where it is and when it was last seen. With what other files keep for
-- every character - gold (Modern/Home.lua: db.gold), bags and bank (Inventory.lua: db.inventory), cooldowns (Cooldowns.lua:
-- db.cooldowns) and known recipes (BestCrafts.lua: db.knownRecipes, by GUID) - that is the whole page.
-- db.chars[char] = { name, class, race, level, faction, zone, guild, guid, t, profs = { [key] = { rank, max } } }
local ADDON, FG = ...
local L = FG.L

local A = {}
FG.Alts = A

local function CharKey()
    return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end
A.CharKey = CharKey

-- every profession a character can have: the addon's key, the game's skill line, the English name, and main = a primary profession
A.PROFS = {
    { "alchemy", 171, "Alchemy", true }, { "blacksmithing", 164, "Blacksmithing", true }, { "enchanting", 333, "Enchanting", true },
    { "engineering", 202, "Engineering", true }, { "herbalism", 182, "Herbalism", true }, { "leatherworking", 165, "Leatherworking", true },
    { "mining", 186, "Mining", true }, { "skinning", 393, "Skinning", true }, { "tailoring", 197, "Tailoring", true },
    { "cooking", 185, "Cooking" }, { "first-aid", 129, "First Aid" }, { "fishing", 356, "Fishing" }, { "lockpicking", 633, "Lockpicking" },
}
A.ICONS = {
    alchemy = "Interface\\Icons\\Trade_Alchemy", blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    cooking = "Interface\\Icons\\INV_Misc_Food_15", enchanting = "Interface\\Icons\\Trade_Engraving",
    engineering = "Interface\\Icons\\Trade_Engineering", ["first-aid"] = "Interface\\Icons\\Spell_Holy_SealOfSalvation",
    leatherworking = "Interface\\Icons\\Trade_LeatherWorking", mining = "Interface\\Icons\\Trade_Mining",
    tailoring = "Interface\\Icons\\Trade_Tailoring", herbalism = "Interface\\Icons\\Trade_Herbalism",
    skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", lockpicking = "Interface\\Icons\\Spell_Nature_MoonKey",
    fishing = "Interface\\Icons\\Trade_Fishing",
}
local BY_KEY = {}
for i, p in ipairs(A.PROFS) do BY_KEY[p[1]] = { line = p[2], name = p[3], main = p[4] and true or false, order = i } end
A.BY_KEY = BY_KEY

local function Plain(...) if FG.Plain then return FG.Plain(...) end return ... end

-- this character's professions: { [key] = { rank, max } } (max = the highest skill its training allows, when the game says)
local function ReadProfs()
    local byLine = {}
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e = pcall(GetProfessions)
        if ok then
            for _, idx in pairs({ a, b, c, d, e }) do
                local ok2, _, _, rank, max, _, _, line = pcall(GetProfessionInfo, idx)
                rank, max, line = Plain(rank, max, line)
                if ok2 and type(line) == "number" then byLine[line] = { rank or 0, max } end
            end
        end
    end
    if FG.RefreshSkills then pcall(FG.RefreshSkills, FG) end
    for line, rank in pairs(FG.skills or {}) do
        if not byLine[line] then byLine[line] = { rank } end
    end
    local out = {}
    for _, p in ipairs(A.PROFS) do
        local r
        if p[1] == "lockpicking" then
            if FG.LockRank then
                local ok, rank, max = pcall(FG.LockRank, FG)
                if ok and rank then r = { rank, (max and max > 0) and max or nil } end
            end
        else
            r = byLine[p[2]]
        end
        if r then out[p[1]] = r end
    end
    return out
end

-- notes this character as it is now
function A.Save()
    local db = FG.db
    if not (db and UnitName) then return end
    db.chars = db.chars or {}
    local k = CharKey()
    local c = db.chars[k] or {}
    db.chars[k] = c
    c.name = Plain(UnitName("player")) or c.name
    if UnitClass then local _, cls = UnitClass("player"); c.class = Plain(cls) or c.class end
    if UnitRace then local _, race = UnitRace("player"); c.race = Plain(race) or c.race end
    if UnitLevel then c.level = Plain(UnitLevel("player")) or c.level end
    if UnitFactionGroup then c.faction = Plain(UnitFactionGroup("player")) or c.faction end
    if GetRealZoneText then local ok, z = pcall(GetRealZoneText); z = Plain(z); if ok and z and z ~= "" then c.zone = z end end
    if GetGuildInfo then local ok, g = pcall(GetGuildInfo, "player"); g = Plain(g); if ok then c.guild = g end end
    if UnitGUID then c.guid = Plain(UnitGUID("player")) or c.guid end
    c.t = time()
    local profs = ReadProfs()
    if next(profs) or not c.profs then c.profs = profs end        -- (very early after login the game may list none yet)
end

---------------------------------------------------------------------------
-- What the page shows
---------------------------------------------------------------------------
local function Realm() return "-" .. (GetRealmName and GetRealmName() or "?") end

-- every character of this realm the addon has seen: { key, name, class, level, gold, seen, mine, ... } the one played now first, then
-- the highest level, then by name
function A.List()
    local db = FG.db
    if not db then return {} end
    local realm, me = Realm(), CharKey()
    local keys = {}
    for _, src in ipairs({ db.chars, db.gold, db.inventory, db.cooldowns }) do
        for k in pairs(src or {}) do
            if type(k) == "string" and k:sub(-#realm) == realm then keys[k] = true end
        end
    end
    local out = {}
    for k in pairs(keys) do
        local c = db.chars and db.chars[k] or {}
        local g = db.gold and db.gold[k]
        local inv = db.inventory and db.inventory[k]
        local cd = db.cooldowns and db.cooldowns[k]
        local seen = math.max(c.t or 0, g and g.t or 0, inv and inv.t or 0, cd and cd.t or 0)
        out[#out + 1] = {
            key = k, mine = (k == me),
            name = c.name or (inv and inv.name) or (cd and cd.name) or k:match("^(.-)%-") or k,
            class = c.class or (cd and cd.class), race = c.race, level = c.level, faction = c.faction, zone = c.zone, guild = c.guild,
            guid = c.guid, profs = c.profs or {},
            gold = (k == me and GetMoney and Plain(GetMoney())) or (g and g.money), goldToday = (g and g.day == date("%Y-%m-%d")) and ((g.money or 0) - (g.dayStart or g.money or 0)) or nil,
            seen = seen,
        }
    end
    table.sort(out, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        return a.name < b.name
    end)
    return out
end

-- a character's professions, the two main ones first (the higher skill first), then the others: { { key, rank, max, main }, ... }
function A.Profs(e)
    local list = {}
    for key, r in pairs(e.profs or {}) do
        local p = BY_KEY[key]
        if p then list[#list + 1] = { key = key, rank = r[1] or 0, max = r[2], main = p.main, name = p.name, order = p.order } end
    end
    table.sort(list, function(a, b)
        if a.main ~= b.main then return a.main end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.order < b.order
    end)
    return list
end

-- the two to show on a card: the main professions; a secondary one fills a place no main one takes
function A.MainTwo(e)
    local list = A.Profs(e)
    return { list[1], list[2] }
end

-- a character's cooldowns: { { group, label, ready, left }, ... } the soonest first. transmute = the transmute one, or nil
function A.Cooldowns(key)
    local c = FG.db and FG.db.cooldowns and FG.db.cooldowns[key]
    local out, transmute = {}, nil
    local now = time()
    for group, e in pairs(c and c.list or {}) do
        local r = { group = group, label = e.label or group, ready = e.ready or 0, left = math.max(0, (e.ready or 0) - now) }
        out[#out + 1] = r
        if group == "transmute" then transmute = r end
    end
    table.sort(out, function(a, b) if a.left ~= b.left then return a.left < b.left end return a.label < b.label end)
    return out, transmute
end

-- what a character carries and has in the bank: { [id] = count } each, and when the bank was last seen (nil: never)
function A.Items(key)
    local inv = FG.db and FG.db.inventory and FG.db.inventory[key]
    local U = FG.Inventory and FG.Inventory.Unpack
    if not (inv and U) then return {}, {}, nil end
    return U(inv.bags), U(inv.bank), inv.bankT or (inv.bank and inv.bank ~= "" and inv.t) or nil
end

-- the recipes a character has been seen to know (its profession windows opened at least once)
function A.RecipeCount(e)
    local k = e.guid and FG.db and FG.db.knownRecipes and FG.db.knownRecipes[e.guid]
    if type(k) ~= "table" then return nil end
    local n = 0
    for _ in pairs(k) do n = n + 1 end
    return n
end

-- forgets a character (one that was deleted or moved): never the one played now
function A.Forget(key)
    local db = FG.db
    if not db or key == CharKey() then return false end
    local c = db.chars and db.chars[key]
    if c and c.guid and db.knownRecipes then db.knownRecipes[c.guid] = nil end
    for _, t in ipairs({ db.chars, db.gold, db.inventory, db.cooldowns }) do if t then t[key] = nil end end
    return true
end

-- "now", "5 min ago", "3 h ago", "2 days ago"
function A.Ago(t)
    if not t or t <= 0 then return L["never"] end
    local age = time() - t
    if age < 120 then return L["just now"] end
    if age < 7200 then return L["%d min ago"]:format(math.floor(age / 60)) end
    if age < 172800 then return L["%d h ago"]:format(math.floor(age / 3600)) end
    return L["%d days ago"]:format(math.floor(age / 86400))
end

-- "4 h 10 min", "25 min"
function A.Left(s)
    s = math.max(0, math.floor(s or 0))
    if s >= 86400 then return L["%d d %d h"]:format(math.floor(s / 86400), math.floor(s % 86400 / 3600)) end
    if s >= 3600 then return L["%d h %d min"]:format(math.floor(s / 3600), math.floor(s % 3600 / 60)) end
    return L["%d min"]:format(math.max(1, math.floor(s / 60)))
end

---------------------------------------------------------------------------
-- When to note
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "ZONE_CHANGED_NEW_AREA", "PLAYER_GUILD_UPDATE", "PLAYER_LOGOUT" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local pending = false
ev:SetScript("OnEvent", function(_, event)
    if not FG.db then return end
    if event == "PLAYER_LOGOUT" then pcall(A.Save) return end
    if pending or not C_Timer then return end
    pending = true
    C_Timer.After(event == "PLAYER_LOGIN" and 3 or 2, function()
        pending = false
        pcall(A.Save)
    end)
end)
