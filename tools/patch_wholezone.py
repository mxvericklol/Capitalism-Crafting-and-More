p = 'Capitalism/Farm.lua'
s = open(p, encoding='utf8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')


def rep(a, b):
    global s
    assert a in s, a[:70]
    s = s.replace(a, b, 1)


# the settings
rep('Farm.MAX_LAP_YARDS = 7000 ', '''-- Routes cover a zone: every spot of every kind you can gather is a stop, and only the ones far from the way that earn little for the trip
-- are left out. A route is one long way through the zone, not a short loop over its richest corner.
Farm.WHOLE_ZONE = true
Farm.KEEP_RATIO = 0.3                                                    -- a stop is dropped only if it earns less than this part of what the route earns a second, trip included
Farm.MAX_STOPS = 240                                                     -- the most stops a zone's route plans over (the richest ones when there are more)
Farm.MAX_LAP_YARDS = 7000 ''')

# MakeStops: the cap
rep('''    if field and field.prior and FG.Terrain.Reach then''', '''    if #stops > Farm.MAX_STOPS then                      -- a zone with a great many spots: the richest ones, in a steady order
        table.sort(stops, function(a, b)
            if a.value ~= b.value then return a.value > b.value end
            return a.k < b.k
        end)
        while #stops > Farm.MAX_STOPS do stops[#stops] = nil end
    end
    if field and field.prior and FG.Terrain.Reach then''')

# Tour: more time for a long tour
rep("    local budget = sweep and 120 or 25\n", "    local budget = sweep and 120 or (n > 60 and 80 or 25)\n")

# Prune: only the stops that really do not pay
rep('''        local g = Rate(newTravel, work - order[worst].work, value - order[worst].value)
        if g <= best * 1.001 then break end''', '''        local g = Rate(newTravel, work - order[worst].work, value - order[worst].value)
        if Farm.WHOLE_ZONE then
            -- keep the zone: a stop goes only when it earns far less than the route does (a spot far off the way, a lone rare node)
            if wr >= Farm.KEEP_RATIO * best / 3600 then break end
        elseif g <= best * 1.001 then break end''')

# Build: all kinds, the whole zone
rep("            for cut = 1, math.min(#ts, 3) do\n", "            for cut = (Farm.WHOLE_ZONE and #ts or 1), (Farm.WHOLE_ZONE and #ts or math.min(#ts, 3)) do\n")
rep("                    if #stops >= 24 and not Farm.SWEEP[z] then ", "                    if #stops >= 24 and not Farm.SWEEP[z] and not Farm.WHOLE_ZONE then ")
rep("Farm.MODEL = 26", "Farm.MODEL = 27")
open(p, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))
print('ok')
