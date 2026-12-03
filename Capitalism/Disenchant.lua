-- Capitalism!: what disenchanting an item gives, and the best thing to do with what is in your bags (disenchant, sell on the Auction
-- House, sell to a vendor, or keep). The table is the Classic one (item level, quality, armour or weapon); WoW Forever may differ in
-- places, so the value is shown as "about". Values are what the results sell for on your Auction House after the cut.
local ADDON, FG = ...
local D = FG.Data

local DUST = { strange = 10940, soul = 11083, vision = 11137, dream = 11176, illusion = 16204 }
local ESS = { lmagic = 10938, gmagic = 10939, lastral = 10998, gastral = 11082, lmystic = 11134, gmystic = 11135,
              lnether = 11174, gnether = 11175, leternal = 16202, geternal = 16203 }
local SHARD = { sglim = 10978, lglim = 11084, sglow = 11138, lglow = 11139, srad = 11177, lrad = 11178, sbril = 14343, lbril = 14344,
                nexus = 20725 }
local NAMES = {
    [10940] = "Strange Dust", [11083] = "Soul Dust", [11137] = "Vision Dust", [11176] = "Dream Dust", [16204] = "Illusion Dust",
    [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence", [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence",
    [11134] = "Lesser Mystic Essence", [11135] = "Greater Mystic Essence", [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
    [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence", [10978] = "Small Glimmering Shard", [11084] = "Large Glimmering Shard",
    [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard", [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard",
    [14343] = "Small Brilliant Shard", [14344] = "Large Brilliant Shard", [20725] = "Nexus Crystal",
}
for id, n in pairs(NAMES) do D.names[id] = D.names[id] or n end

-- uncommon (green) items: { max item level, dust, dust qty, essence, essence qty, shard }  (armour: 75% dust, 20% essence, 5% shard;
-- weapons: 20% dust, 75% essence, 5% shard). qty = the average of the range.
local GREEN = {
    { 15, DUST.strange, 1.5, ESS.lmagic, 1.5, nil },
    { 20, DUST.strange, 2.5, ESS.gmagic, 1.5, SHARD.sglim },
    { 25, DUST.strange, 5, ESS.lastral, 1.5, SHARD.sglim },
    { 30, DUST.soul, 1.5, ESS.gastral, 1.5, SHARD.lglim },
    { 35, DUST.soul, 3.5, ESS.lmystic, 1.5, SHARD.sglow },
    { 40, DUST.vision, 1.5, ESS.gmystic, 1.5, SHARD.lglow },
    { 45, DUST.vision, 3.5, ESS.lnether, 1.5, SHARD.srad },
    { 50, DUST.dream, 1.5, ESS.gnether, 1.5, SHARD.lrad },
    { 55, DUST.dream, 3.5, ESS.leternal, 1.5, SHARD.sbril },
    { 60, DUST.illusion, 1.5, ESS.geternal, 1.5, SHARD.lbril },
    { 70, DUST.illusion, 3.5, ESS.geternal, 2.5, SHARD.lbril },
}
-- rare (blue) items: one shard; a Nexus Crystal now and then from level 56
local BLUE = {
    { 25, SHARD.sglim }, { 30, SHARD.lglim }, { 35, SHARD.sglow }, { 40, SHARD.lglow }, { 45, SHARD.srad }, { 50, SHARD.lrad },
    { 55, SHARD.sbril }, { 99, SHARD.lbril },
}
-- epic items
local PURPLE = { { 45, SHARD.srad, 3 }, { 50, SHARD.lrad, 3 }, { 55, SHARD.sbril, 3 }, { 60, SHARD.nexus, 1 }, { 99, SHARD.nexus, 1.5 } }

-- what disenchanting gives: { { id, chance, qty }, ... } or nil when it cannot be disenchanted
function FG.DisenchantResults(id)
    if not (FG.ItemInfo and id) then return nil end
    local name, _, quality, ilvl, _, _, _, _, equip, _, _, classID = FG.ItemInfo(id)
    if not name or not quality or not ilvl then return nil end
    if classID ~= 2 and classID ~= 4 then return nil end                     -- weapons and armour only
    if classID == 4 and (equip == nil or equip == "" or equip == "INVTYPE_BODY" or equip == "INVTYPE_TABARD") then return nil end
    local weapon = classID == 2
    if quality == 2 then
        for _, row in ipairs(GREEN) do
            if ilvl <= row[1] then
                local out = {
                    { row[2], weapon and 0.2 or 0.75, row[3] },
                    { row[4], weapon and 0.75 or 0.2, row[5] },
                }
                if row[6] then out[#out + 1] = { row[6], 0.05, 1 } end
                return out
            end
        end
    elseif quality == 3 then
        if ilvl < 11 then return nil end
        for _, row in ipairs(BLUE) do
            if ilvl <= row[1] then
                if ilvl >= 56 then return { { row[2], 0.995, 1 }, { SHARD.nexus, 0.005, 1 } } end
                return { { row[2], 1, 1 } }
            end
        end
    elseif quality == 4 then
        if ilvl < 40 then return nil end
        for _, row in ipairs(PURPLE) do
            if ilvl <= row[1] then return { { row[2], 1, row[3] } } end
        end
    end
    return nil
end

-- copper the results of one disenchant sell for (after the Auction House cut), or nil
function FG.DisenchantValue(id)
    local res = FG.DisenchantResults(id)
    if not res then return nil end
    local v, priced = 0, false
    for _, r in ipairs(res) do
        local p = FG:GetPrice(r[1])
        if p then v = v + r[2] * r[3] * p * (1 - FG.AH_CUT); priced = true end
    end
    if not priced then return nil end
    return v
end

-- the best use of one item: action = "disenchant" | "auction" | "vendor" | "keep", value (copper), and the three values
function FG.BestUse(id, link)
    local vendor = (FG.VendorSellPrice and FG:VendorSellPrice(id, nil)) or 0
    local ah = link and FG.LinkPrice and FG:LinkPrice(link) or FG:GetPrice(id)
    local ahNet = ah and ah * (1 - FG.AH_CUT) or nil
    local de = FG.DisenchantValue(id)
    local canDE = FG.CanDisenchant and FG.CanDisenchant() or false
    local best, value = "vendor", vendor
    if ahNet and ahNet > value * 1.1 then best, value = "auction", ahNet end
    if de and canDE and de > value then best, value = "disenchant", de end
    if value <= 0 then best = "keep" end
    return { action = best, value = value, vendor = vendor, ah = ahNet, de = de, canDE = canDE }
end

-- the player is an enchanter (disenchanting is learned with Enchanting)
function FG.CanDisenchant()
    if FG.SkillRank then
        local r = FG:SkillRank(333)
        if r and r > 0 then return true end
    end
    local ok, known = pcall(function() return IsPlayerSpell and IsPlayerSpell(13262) end)
    return ok and known or false
end

-- everything in the bags with a better use than keeping it: { { id, count, use = BestUse } }
function FG.BagAdvice()
    local out, seen = {}, {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return out end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
        for slot = 1, (ok and slots) or 0 do
            local ok2, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok2 and type(info) == "table" and info.itemID then
                local id, n = FG.Plain(info.itemID, info.stackCount)
                if id then
                    if seen[id] then seen[id].count = seen[id].count + (n or 1)
                    else
                        local e = { id = id, count = n or 1, bound = info.isBound, link = info.hyperlink }
                        seen[id] = e
                        out[#out + 1] = e
                    end
                end
            end
        end
    end
    for _, e in ipairs(out) do
        e.use = FG.BestUse(e.id, e.link)
        if e.bound and e.use.action == "auction" then          -- a soulbound item cannot be auctioned
            e.use.ah = nil
            local u = e.use
            u.action, u.value = "vendor", u.vendor
            if u.de and u.canDE and u.de > u.value then u.action, u.value = "disenchant", u.de end
        end
    end
    return out
end
