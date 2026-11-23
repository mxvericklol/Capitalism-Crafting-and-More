"""One-off patch: Favor tab = two main sub tabs (Waylaid, Writs) with independent tier check boxes."""
import os

p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism", "UI.lua")
s = open(p, encoding="utf8").read()


def rep(a, b):
    global s
    assert a in s, a
    s = s.replace(a, b, 1)


# tier check boxes: ticked = show that tier; nothing ticked = show every tier
rep('''local function CrateBuild(tier)''', '''-- independent tier filters: tick any combination; with nothing ticked every tier shows
local function TierWanted(ui, prefix, tier)
    local names = { "Apprentice", "Journeyman", "Expert", "Artisan" }
    local any = false
    for _, n in ipairs(names) do
        if ui[prefix .. n] then any = true end
    end
    if not any then return true end
    return ui[prefix .. names[tier]] and true or false
end

local function CrateBuild(tier)''')
rep('''            if (tier == nil or ctier == tier) and not (ui.onlyLevel and lvl > myLevel) then''',
    '''            if TierWanted(ui, "waylaid", ctier) and not (ui.onlyLevel and lvl > myLevel) then''')
rep('''        checks = { { key = "onlyLevel", label = "Only crates I can use" } },''', '''        checks = {
            { key = "waylaidApprentice", label = "Apprentice" },
            { key = "waylaidJourneyman", label = "Journeyman" },
            { key = "waylaidExpert",     label = "Expert" },
            { key = "waylaidArtisan",    label = "Artisan" },
            { key = "onlyLevel",         label = "Only usable" },
        },''')
rep('''        key = "crates_" .. (tier or "ALL"),''', '''        key = "favor_waylaid",''')

# writs
rep('''local function WritBuild(ui, ctx)
    local out = {}
    for _, w in ipairs(D.writs or {}) do
        local id, name, prof, tier, craftId, npc, zone, pouch, rep = w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9]
        local price, tag = FG:GetPrice(id)
        if price then''', '''local function WritBuild(ui, ctx)
    local out = {}
    for _, w in ipairs(D.writs or {}) do
        local id, name, prof, tier, craftId, npc, zone, pouch, rep = w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9]
        local price, tag = FG:GetPrice(id)
        if price and TierWanted(ui, "writ", tier + 1) then''')
rep('''        search = "Search writ...",
        checks = {},''', '''        search = "Search writ...",
        checks = {
            { key = "writJourneyman", label = "Journeyman" },
            { key = "writExpert",     label = "Expert" },
            { key = "writArtisan",    label = "Artisan" },
        },''')

# sub tabs
rep('''    { name = "Favor", subs = { { label = "All", view = CrateView(nil) } } },''',
    '''    { name = "Favor", subs = { { label = "Waylaid", view = CrateView(nil) } } },''')
rep('''for i, name in ipairs(TIER_NAMES) do
    table.insert(FG.Tabs[5].subs, { label = name, view = CrateView(i) })
end
''', '')

# five check boxes available
rep("    for i = 1, 3 do\n        local cb = MakeCheck(", "    for i = 1, 5 do\n        local cb = MakeCheck(")
open(p, "w", encoding="utf8", newline="\n").write(s)
print("ok")
