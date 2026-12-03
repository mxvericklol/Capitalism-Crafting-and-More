-- Capitalism!: profession cooldowns across your characters (Mooncloth, transmutes, the Salt Shaker, and every other craft the
-- leveling data marks as a cooldown). Each character notes when its own cooldowns are ready again; the list shows them for every
-- character of the realm, and a chat line says when one is ready (once). db.cooldowns[char] = { name, class, t, list = { [group] =
-- { label, spell, ready } } }   ready = time() when it can be used again (0 = ready now). Setting: db.cdAlerts (false = no chat line).
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local CD = {}
FG.Cooldowns = CD

local SALT_SHAKER = 15846               -- an item with a cooldown of its own (Leatherworking: Refined Deeprock Salt)

local function CharKey()
    return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

-- the cooldown crafts: spell id -> { group, label }. Transmutes share one cooldown: one group.
local spells
local function Spells()
    if spells then return spells end
    spells = {}
    for key, rows in pairs(D.leveling or {}) do
        for _, l in ipairs(rows) do
            if l[13] == 1 then
                local name = type(l[2]) == "string" and l[2] or ("Spell " .. l[1])
                local group, label = "s" .. l[1], name
                if name:find("^Transmute") then group, label = "transmute", "Transmute" end
                spells[l[1]] = { group = group, label = label, prof = key }
            end
        end
    end
    return spells
end

local function Known(sid)
    if FG.IsRecipeKnown and FG:IsRecipeKnown(sid) then return true end
    local ok, r = pcall(function() return IsPlayerSpell and IsPlayerSpell(sid) end)
    return ok and r or false
end

-- seconds left on a spell's cooldown (nil when the game does not say), ignoring the global cooldown
local function SpellLeft(sid)
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, sid)
        if ok and type(info) == "table" then start, duration = info.startTime, info.duration end
    end
    start, duration = FG.Plain(start, duration)
    if type(start) ~= "number" or type(duration) ~= "number" then return nil end
    if start <= 0 or duration <= 2 then return 0 end
    return math.max(0, start + duration - GetTime())
end

local function ItemLeft(id)
    local fn = C_Container and C_Container.GetItemCooldown
    if not fn then return nil end
    local ok, start, duration = pcall(fn, id)
    if not ok then return nil end
    start, duration = FG.Plain(start, duration)
    if type(start) ~= "number" or type(duration) ~= "number" then return nil end
    if start <= 0 or duration <= 2 then return 0 end
    return math.max(0, start + duration - GetTime())
end

local function Own(create)
    local db = FG.db
    if not db then return nil end
    db.cooldowns = db.cooldowns or {}
    local k = CharKey()
    local c = db.cooldowns[k]
    if not c and create then
        c = { list = {} }
        db.cooldowns[k] = c
    end
    return c
end

local function Set(c, group, label, spell, left)
    local now = time()
    local e = c.list[group]
    local ready = left > 0 and math.floor(now + left) or 0
    if not e then e = { label = label, spell = spell }; c.list[group] = e end
    if ready > now then e.alerted = nil end                         -- on cooldown again: say so when it is ready
    e.ready, e.label, e.spell = ready, label, spell
end

-- reads this character's cooldowns from the game
function CD.Update()
    local c = Own(true)
    if not c then return end
    c.name = UnitName and UnitName("player") or "?"
    c.class = UnitClass and select(2, UnitClass("player")) or nil
    c.t = time()
    local seen = {}
    for sid, s in pairs(Spells()) do
        if not seen[s.group] and Known(sid) then
            local left = SpellLeft(sid)
            if left then seen[s.group] = true; Set(c, s.group, s.label, sid, left) end
        end
    end
    local owned = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(SALT_SHAKER, true) or 0
    if (FG.Plain(owned) or 0) > 0 then
        local left = ItemLeft(SALT_SHAKER)
        if left then seen.salt = true; Set(c, "salt", "Salt Shaker", nil, left) end
    end
end

-- every cooldown of the realm's characters: { { char, class, label, ready, left, mine }, ... } soonest first
function CD.All()
    local out = {}
    local realm = "-" .. (GetRealmName and GetRealmName() or "?")
    local now, me = time(), CharKey()
    for k, c in pairs(FG.db and FG.db.cooldowns or {}) do
        if k:sub(-#realm) == realm then
            for _, e in pairs(c.list or {}) do
                out[#out + 1] = { char = c.name or k, class = c.class, label = e.label, ready = e.ready or 0,
                                  left = math.max(0, (e.ready or 0) - now), mine = (k == me) }
            end
        end
    end
    table.sort(out, function(a, b) if a.left ~= b.left then return a.left < b.left end return a.label < b.label end)
    return out
end

function CD.Format(left)
    if left <= 0 then return "ready" end
    if left < 3600 then return ("%dm"):format(math.ceil(left / 60)) end
    if left < 86400 then return ("%dh %dm"):format(math.floor(left / 3600), math.floor(left % 3600 / 60)) end
    return ("%dd %dh"):format(math.floor(left / 86400), math.floor(left % 86400 / 3600))
end

-- one line for the Home page: "Mooncloth ready · Transmute 5h 10m (Alt)"
function CD.Summary(n)
    local parts = {}
    for i, e in ipairs(CD.All()) do
        if i > (n or 3) then break end
        local who = e.mine and "" or (" (" .. e.char .. ")")
        parts[#parts + 1] = (e.left <= 0 and "|cff4dd08a" or "|cffc8ccd6") .. e.label .. " " .. CD.Format(e.left) .. "|r" .. who
    end
    return #parts > 0 and table.concat(parts, "  ·  ") or nil
end

function CD.Print()
    local all = CD.All()
    if #all == 0 then FG:Print(L["No profession cooldowns known yet. Log in on each crafter once (and open its profession window)."]) return end
    FG:Print(L["Profession cooldowns:"])
    for _, e in ipairs(all) do print(("   %s - %s: %s"):format(e.char, e.label, CD.Format(e.left))) end
end

-- the chat line when one comes off cooldown (each character's, once)
local function Alerts()
    if not FG.db or FG.db.cdAlerts == false then return end
    local realm = "-" .. (GetRealmName and GetRealmName() or "?")
    local now = time()
    for k, c in pairs(FG.db.cooldowns or {}) do
        if k:sub(-#realm) == realm then
            for _, e in pairs(c.list or {}) do
                if (e.ready or 0) > 0 and e.ready <= now and not e.alerted then
                    e.alerted = true
                    FG:Print((L["%s is ready%s."]):format(e.label, k == CharKey() and "" or (" on " .. (c.name or k))))
                end
            end
        end
    end
end
CD.Alerts = Alerts

local pending = false
local function Soon()
    if pending or not C_Timer then return end
    pending = true
    C_Timer.After(1, function() pending = false; pcall(CD.Update) end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SPELL_UPDATE_COOLDOWN", "TRADE_SKILL_SHOW", "BAG_UPDATE_COOLDOWN", "NEW_RECIPE_LEARNED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
    if not FG.db then return end
    if event == "PLAYER_LOGIN" then
        if C_Timer then
            C_Timer.After(5, function() pcall(CD.Update); pcall(Alerts) end)
            if C_Timer.NewTicker then C_Timer.NewTicker(30, function() pcall(Alerts) end) end
        end
    else
        Soon()
    end
end)
