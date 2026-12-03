-- Capitalism!: the route data on demand. The spawn points of every ore vein, herb and beast, and the combat mobs with their drops (about
-- 3 MB in memory) are only needed by routes: building or showing them, the routes on the Next Hour page, the zones and map of a gathering
-- plan, the route banner and the Mobs list of the Economy page. They live in a second addon, Capitalism_Routes (LoadOnDemand), which is
-- loaded the first time one of those asks: FG.NeedRouteData(). Everything else, and the login, goes without it.
--
-- Code that keeps something worked out from that data (an index, a cache) registers with FG.OnRouteData(fn): it is told when the data
-- arrives, so nothing made without it is kept.
local ADDON, FG = ...
local L = FG.L

local ROUTES = "Capitalism_Routes"
local loaded, tried = false, false
local hooks = {}

-- is the route data there (without loading it)?
function FG.RouteDataLoaded() return loaded end

-- something made from the route data is to be made again once it arrives
function FG.OnRouteData(fn) hooks[#hooks + 1] = fn end

local function Ready()
    loaded = true
    for _, fn in ipairs(hooks) do
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- makes sure the route data is there; true when it is. Tried once a session: an addon that is disabled stays disabled until a reload.
function FG.NeedRouteData()
    if loaded then return true end
    local D = FG.Data
    if D.combatMobs and D.farmNodes then Ready() return true end        -- (already there: the offline tests load it directly)
    if tried then return false end
    tried = true
    local load = C_AddOns and C_AddOns.LoadAddOn
    if not load then return false end
    -- Capitalism_Routes has a private table of its own: Capitalism! hands over its table for the moment of the load (Host.lua), and
    -- takes the global away again at once
    Capitalism_RouteHost = FG
    local ok, done, why = pcall(load, ROUTES)
    Capitalism_RouteHost = nil
    if ok and done and D.combatMobs and D.farmNodes then
        Ready()
        return true
    end
    local reason = (not ok and tostring(done)) or (why and _G["ADDON_" .. tostring(why)]) or tostring(why or "?")
    FG:Print((L["The route data (Capitalism! Route data, Capitalism_Routes) could not be loaded: %s. Routes, the Mobs list and the maps of gathering plans need it: enable it in the AddOns list and reload."]):format(tostring(reason)))
    return false
end
