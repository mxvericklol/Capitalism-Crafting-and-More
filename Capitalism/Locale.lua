-- Capitalism!: translations. Every text the player sees is written L["English text"]; the files in Locales\ hold each language's texts.
-- The language is the client's unless one is picked in Settings (db.language). A text that has no translation yet shows in English.
--   Locales\deDE.lua  frFR.lua  esES.lua (also esMX)  ruRU.lua
-- The saved choice is only known at ADDON_LOADED (saved variables come after the files run), so while the files load every text is
-- English; the tables of texts written then are named with FG.LocalizeLater and translated in place by FG.ApplyLanguage.
-- Also here: the names of mobs in the client's language. The data names mobs in English; the addon learns each mob's own name from its
-- NPC id (Data_MobIds.lua) whenever one is targeted, moused over or shows a nameplate, so "Target Enemy" finds it on any client.
local ADDON, FG = ...

local function Normal(code)
    if code == "enGB" then return "enUS" end
    if code == "esMX" then return "esES" end
    return code
end
FG.CLIENT_LOCALE = Normal(GetLocale and GetLocale() or "enUS")
FG.LOCALE = "enUS"                  -- the language in use (English until FG.ApplyLanguage)
-- the languages there are, in the order Settings lists them (each in its own language)
FG.LANGUAGES = { { "enUS", "English", "English" }, { "deDE", "Deutsch", "German" }, { "frFR", "Français", "French" },
                 { "esES", "Español", "Spanish" }, { "ruRU", "Русский", "Russian" } }
local KNOWN = {}
for _, e in ipairs(FG.LANGUAGES) do KNOWN[e[1]] = e end

local missing = {}
local L = setmetatable({}, { __index = function(t, k)
    if FG.LOCALE ~= "enUS" and k ~= nil then missing[k] = true end
    return k
end })
FG.L = L
FG.LocaleMissing = missing          -- (texts shown that have no translation: /cap locale lists them)

-- a locale file: FG.NewLocale("deDE") returns the table to fill. Every language is kept until the choice is known, then only that one.
local texts = {}
function FG.NewLocale(code)
    texts[code] = texts[code] or {}
    return texts[code]
end

-- a table of texts written while the files load: once the language is known, each string in a field named in keys (anywhere in it,
-- a few levels down) is replaced by its translation. Returns the table.
local later = {}
local DEFAULT_KEYS = { label = true, title = true, tip = true, search = true, emptyText = true, note = true, short = true }
function FG.LocalizeLater(t, keys)
    later[#later + 1] = { t, keys or DEFAULT_KEYS }
    return t
end

local function Translate(t, keys, depth, seen)
    if seen[t] or depth > 7 then return end
    seen[t] = true
    for k, v in pairs(t) do
        if type(v) == "string" then
            if keys[k] then
                local tr = rawget(L, v)
                if tr then t[k] = tr end
            end
        elseif type(v) == "table" and type(k) ~= "table" then
            Translate(v, keys, depth + 1, seen)
        end
    end
end

-- the language for this session: choice is db.language (nil or "auto": the client's). Once, at ADDON_LOADED.
-- the language a choice means: "auto" (or nothing, or one this version does not have) is the client's, English when the client's is
-- not one of them
local function Resolve(choice)
    if choice and choice ~= "auto" and KNOWN[choice] then return choice end
    return KNOWN[FG.CLIENT_LOCALE] and FG.CLIENT_LOCALE or "enUS"
end
FG.ResolveLanguage = Resolve

function FG.ApplyLanguage(choice)
    local code = Resolve(choice)
    if code ~= "enUS" and not texts[code] then code = "enUS" end
    FG.LOCALE = code
    for k, v in pairs(texts[code] or {}) do rawset(L, k, v) end
    texts = {}                                                  -- (the other languages are not needed again this session)
    for _, e in ipairs(later) do Translate(e[1], e[2], 1, {}) end
    later = {}
    -- Russian on a client in another language: the client's own font has no Cyrillic letters
    if code == "ruRU" and FG.CLIENT_LOCALE ~= "ruRU" and FG.M then FG.M.FONT = "Fonts\\FRIZQT___CYR.TTF" end
    return code
end

-- a label in capitals: its own translation when there is one ("ROUTES"), else the translation of the text, in capitals
function FG.Upper(s)
    local u = s:upper()
    return rawget(L, u) or (rawget(L, s) or s):upper()
end

-- a language's name for a button of the addon: in its own language, but Russian in English letters while the font has no Cyrillic ones
-- (the game's menus draw every alphabet)
function FG.LanguageName(choice, forMenu)
    if choice == nil or choice == "auto" then
        return (L["Automatic (%s)"]):format(FG.LanguageName(Resolve(nil), forMenu))
    end
    local e = KNOWN[choice]
    if not e then return tostring(choice) end
    if not forMenu and choice == "ruRU" and FG.LOCALE ~= "ruRU" and FG.CLIENT_LOCALE ~= "ruRU" then return e[3] end
    return e[2]
end

-- a new choice (Settings, the setup screen): kept in db.language; the texts change after a reload, which is offered
function FG.SetLanguage(choice)
    if not FG.db then return end
    FG.db.language = (choice ~= "auto") and choice or nil
    if Resolve(FG.db.language) == FG.LOCALE then return end
    if StaticPopupDialogs and StaticPopup_Show then
        StaticPopupDialogs["CAPITALISM_RELOAD_LANGUAGE"] = StaticPopupDialogs["CAPITALISM_RELOAD_LANGUAGE"] or {
            text = L["Capitalism! changes its language after the interface reloads. Reload now?"],
            button1 = ACCEPT or "Reload", button2 = CANCEL or "Later",
            OnAccept = function() ReloadUI() end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
        StaticPopup_Show("CAPITALISM_RELOAD_LANGUAGE")
    else
        FG:Print(L["The new language shows after /reload."])
    end
end

---------------------------------------------------------------------------
-- Mob names in the client's language
---------------------------------------------------------------------------
local english = FG.CLIENT_LOCALE == "enUS"
local byId                                    -- npc id -> English name (from Data_MobIds.lua)

local function NpcId(guid)
    if type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

local function Learn(unit)
    if english or not (FG.db and UnitGUID and UnitName) then return end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok then return end
    guid = FG.Plain and FG.Plain(guid) or guid
    local id = NpcId(guid)
    if not id then return end
    if not byId then
        byId = {}
        for name, ids in pairs(FG.Data.mobIds or {}) do for _, i in ipairs(ids) do byId[i] = name end end
    end
    local en = byId[id]
    if not en then return end
    local ok2, name = pcall(UnitName, unit)
    name = ok2 and FG.Plain and FG.Plain(name) or name
    if type(name) ~= "string" or name == "" then return end
    FG.db.mobNames = FG.db.mobNames or {}
    FG.db.mobNames[en] = name
end

-- the mob's name as this client writes it (the English name until it has been seen once)
function FG.MobName(englishName)
    if english or not englishName then return englishName end
    local t = FG.db and FG.db.mobNames
    return (t and t[englishName]) or englishName
end

if not english then
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_TARGET_CHANGED" then Learn("target")
        elseif event == "UPDATE_MOUSEOVER_UNIT" then Learn("mouseover")
        elseif unit then Learn(unit) end
    end)
end
