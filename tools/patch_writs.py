"""One-off patch: Craftsman's Writs sub tab inside the Favor tab."""
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism")


def edit(name, pairs):
    path = os.path.join(ROOT, name)
    s = open(path, encoding="utf8").read()
    for a, b in pairs:
        assert a in s, (name, a)
        s = s.replace(a, b, 1)
    open(path, "w", encoding="utf8", newline="\n").write(s)


edit("Map.lua", [('''-- Opens the map at the first of the given zones''', '''-- same, for a zone given by its name (writ hand-in zones come as names)
function FG:ShowZoneNameOnMap(name, what)
    local e = name and name ~= "" and BuildMapIndex()[name:lower()]
    if e and self:OpenMap(e.id) then
        self:Print(("Showing %s on the map%s."):format(name, what and (" (" .. what .. ")") or ""))
        return true
    end
    self:Print(("The map for %s could not be opened."):format(name or "that location"))
    return false
end

-- Opens the map at the first of the given zones''')])

edit("Calc.lua", [('''    local zones, title
    if e.m then zones, title = e.m[4], e.m[1]''', '''    if e.zoneName and e.zoneName ~= "" then
        self:ShowMenu(owner, e.title or "Location", {
            { text = "Show on map: " .. e.zoneName, func = function() FG:ShowZoneNameOnMap(e.zoneName, e.title) end },
        })
        return
    end
    local zones, title
    if e.m then zones, title = e.m[4], e.m[1]''')])

edit("Capitalism.toc", [("Data_Crates.lua\n", "Data_Crates.lua\nData_Writs.lua\n")])

edit("UI.lua", [
    ('''-- Top level tabs and their sub tabs
FG.Tabs = {''', '''-- ---- Craftsman's Writs (inside the Favor tab) -------------------------------------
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
        if price then
            local cost = WritCraftCost(craftId)
            out[#out + 1] = {
                name = "Writ: " .. name, itemId = id, id = id, prof = prof, tier = tier, price = price, pouch = pouch,
                rep = rep, npc = npc, zone = zone, zoneName = zone, title = name, cost = cost, snap = (tag == "snap"),
                net = cost and (pouch - price - cost) or nil,
                listed = FG:ListedQuantity(id) or (D.writListed and D.writListed[id]),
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
        checks = {},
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

-- Top level tabs and their sub tabs
FG.Tabs = {'''),
    ('''for i, name in ipairs(TIER_NAMES) do
    table.insert(FG.Tabs[5].subs, { label = name, view = CrateView(i) })
end''', '''for i, name in ipairs(TIER_NAMES) do
    table.insert(FG.Tabs[5].subs, { label = name, view = CrateView(i) })
end
table.insert(FG.Tabs[5].subs, { label = "Writs", view = WritView() })'''),
])
print("writs wired")
