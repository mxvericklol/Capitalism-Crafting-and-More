p = 'Capitalism/Directory.lua'
s = open(p, encoding='utf8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')


def rep(a, b):
    global s
    assert a in s, a[:70]
    s = s.replace(a, b, 1)


rep('local FLAG_TRAINER, FLAG_VENDOR, FLAG_INN = 16, 4, 128',
    'local FLAG_TRAINER, FLAG_VENDOR, FLAG_INN, FLAG_AUCTIONEER = 16, 4, 128, 4096')
rep('local Dir = { byId = {}, cats = {}, catByKey = {}, soldBy = {}, sells = {}, itemNames = {}, itemSeen = {}, progress = 0 }',
    'local Dir = { byId = {}, cats = {}, catByKey = {}, soldBy = {}, sells = {}, itemNames = {}, itemSeen = {}, progress = 0, auctioneers = {}, ahItems = {} }')

# the scan: auctioneers too
rep('''            local isT, isV = band(flags, FLAG_TRAINER) > 0, (band(flags, FLAG_VENDOR) > 0 or band(flags, FLAG_INN) > 0)
            if isT or isV then''', '''            local isT, isV = band(flags, FLAG_TRAINER) > 0, (band(flags, FLAG_VENDOR) > 0 or band(flags, FLAG_INN) > 0)
            local isA = band(flags, FLAG_AUCTIONEER) > 0
            if isT or isV or isA then''')
rep('''                    if isT and not e.trainer then''', '''                    if isA and not e.auctioneer then
                        e.auctioneer = true
                        Dir.auctioneers[#Dir.auctioneers + 1] = e
                        AddToCategory(e, "Services", "Auctioneers")
                    end
                    if isT and not e.trainer then''')

# the Auction House items: every item with a saved price can be searched
rep('''    -- the vendors of the seed that QuestieDB does not flag: they are vendors all the same''', '''    -- 3. the items of the Auction House (the saved scan prices): searchable, and an auctioneer provides them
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
    -- the vendors of the seed that QuestieDB does not flag: they are vendors all the same''')

# order of the category groups: Trainers, Vendors, Services
rep('''            if a.group ~= b.group then return a.group == "Trainers" end''', '''            if a.group ~= b.group then
                local g = { Trainers = 1, Vendors = 2, Services = 3 }
                return (g[a.group] or 9) < (g[b.group] or 9)
            end''')

# tiers of a trainer
rep('''-- a few numbers about what was read (for /cap dir)''', '''-- the tier of a profession trainer and the skill levels it takes you through: { tier text, skill text, level text } or nil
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

-- a few numbers about what was read (for /cap dir)''')

# the providers of an Auction House item: the auctioneers nearest to the player
rep('''    table.sort(out, function(a, b)
        local ua, ub = Dir.Usable(a.e), Dir.Usable(b.e)''', '''    if Dir.ahItems[itemId] then
        for _, e in ipairs(Dir.NearestAuctioneers(6)) do out[#out + 1] = { e = e, note = "Auction House", kind = "auctioneer" } end
    end
    table.sort(out, function(a, b)
        if (a.kind == "auctioneer") ~= (b.kind == "auctioneer") then return b.kind == "auctioneer" end
        local ua, ub = Dir.Usable(a.e), Dir.Usable(b.e)''')

rep('''function Dir.NavigateClosest(rows)''', '''-- the n auctioneers nearest to the player that the player can use
function Dir.NearestAuctioneers(n)
    local pc, px, py = PlayerPoint()
    local cands = {}
    for _, e in ipairs(Dir.auctioneers) do
        if Dir.Usable(e) then
            local s, c = BestSpot(e, pc, px, py)
            if s then cands[#cands + 1] = { e = e, cost = c } end
        end
    end
    table.sort(cands, function(a, b) return a.cost < b.cost end)
    local out = {}
    for i = 1, math.min(n, #cands) do out[i] = cands[i].e end
    return out
end

function Dir.NavigateClosest(rows)''')
open(p, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))
print('ok')
