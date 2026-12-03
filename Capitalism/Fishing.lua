-- Capitalism!: fishing for gold. Each zone's catch (Data_Fishing.lua: Wowhead's WoW Forever counts of what its waters gave) priced at
-- the Auction House after the cut (or what a vendor pays when that is more), at about FISH_SECONDS a catch (cast, bite, loot), as gold an
-- hour. Pools are not counted (they move); the estimate is open water. FG.FishingZones() -> { { zone, name, gph, catches, top = {...} } }
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local FISH_SECONDS = 13
local FISHING_LINE = 356

local function Unit(id)
    local ah = FG:GetPrice(id)
    local v = ah and ah * (1 - FG.AH_CUT) or 0
    local vendor = FG.VendorSellPrice and FG:VendorSellPrice(id, nil) or 0
    return math.max(v, vendor)
end

function FG.FishingRank()
    return FG.SkillRank and FG:SkillRank(FISHING_LINE) or nil
end

function FG.FishingZones()
    local out = {}
    local perHour = 3600 / FISH_SECONDS
    for zone, list in pairs(D.fishing or {}) do
        local value, top = 0, {}
        for i = 1, #list, 3 do
            local id, rate, stack = list[i], list[i + 1], list[i + 2]
            local v = rate * stack * Unit(id)
            value = value + v
            top[#top + 1] = { id = id, rate = rate, v = v }
        end
        table.sort(top, function(a, b) return a.v > b.v end)
        if value > 0 then
            out[#out + 1] = { zone = zone, name = FG:ZoneName(zone), gph = value * perHour, catches = perHour, top = top }
        end
    end
    table.sort(out, function(a, b) return a.gph > b.gph end)
    return out
end

-- the Next Hour list: the best fishing zone, when the character fishes
function FG.FishingOptions(out)
    local rank = FG.FishingRank()
    if not rank or rank <= 0 then return end
    local best = FG.FishingZones()[1]
    if not best then return end
    local names = {}
    for i = 1, math.min(3, #best.top) do names[i] = FG:ItemName(best.top[i].id) end
    out[#out + 1] = {
        kind = "route", title = L["Fishing: %s"]:format(best.name),
        detail = L["about %d catches an hour: %s"]:format(math.floor(best.catches), table.concat(names, ", ")),
        minutes = 60, gold = best.gph, rate = best.gph, risky = true, note = L["open water; pools pay more"],
        go = function()
            local map = FG.MapIDForZone and FG:MapIDForZone(best.zone)
            if map and FG.OpenMap then FG:OpenMap(map) end
        end, goLabel = L["Map"],
    }
end

function FG.PrintFishing()
    local list = FG.FishingZones()
    if #list == 0 then FG:Print(L["No fishing data, or no prices yet: run a Full Scan."]) return end
    FG:Print(L["Fishing, gold an hour in open water (best zones):"])
    for i = 1, math.min(8, #list) do
        local z = list[i]
        local names = {}
        for k = 1, math.min(3, #z.top) do names[k] = FG:ItemName(z.top[k].id) end
        print(("   %s: %s  (%s)"):format(z.name, FG.FormatMoney(math.floor(z.gph)), table.concat(names, ", ")))
    end
end
