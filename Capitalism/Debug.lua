-- Capitalism!: error log. Lua errors that come from this addon are kept (the last 30) in the saved variables (CapitalismDB.errors),
-- so a problem can be diagnosed from the file even when the error pop-up is switched off. Nothing is sent anywhere.
local ADDON, FG = ...
local L = FG.L

local pending = {}
local function Record(msg)
    msg = tostring(msg)
    if not msg:find("Capitalism", 1, true) then return end
    local entry = { t = date and date("%Y-%m-%d %H:%M:%S") or "", m = msg:sub(1, 600) }
    if not FG.db then pending[#pending + 1] = entry return end
    local list = FG.db.errors
    if type(list) ~= "table" then list = {}; FG.db.errors = list end
    for _, e in ipairs(pending) do list[#list + 1] = e end
    pending = {}
    list[#list + 1] = entry
    while #list > 30 do table.remove(list, 1) end
end

local previous = geterrorhandler and geterrorhandler()
if seterrorhandler then
    seterrorhandler(function(msg)
        pcall(Record, msg)
        if previous then return previous(msg) end
    end)
end

---------------------------------------------------------------------------
-- /cap selftest: checks the route, terrain and travel code in the running game and writes what it found to CapitalismDB.selfTest (read it
-- after /reload). The gathering routes are built for all three professions; the longest frame while they build says whether the game
-- stuttered. Nothing is changed but the route cache (it is filled, as the Gather page would fill it).
---------------------------------------------------------------------------
function FG:SelfTest()
    local out = { started = date("%Y-%m-%d %H:%M:%S"), version = FG.version, checks = {} }
    FG.db.selfTest = out
    local function Note(k, v) out.checks[#out.checks + 1] = k .. ": " .. tostring(v) end
    local function Try(k, fn)
        local ok, res = pcall(fn)
        Note(k, ok and res or ("ERROR " .. tostring(res)))
    end
    Note("errors logged (all time)", #(FG.db.errors or {}))
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    local px, py
    if pos then px, py = FG.Plain(pos:GetXY()) end
    Note("player map", tostring(map) .. " at " .. (px and ("%.3f, %.3f"):format(px, py) or "?"))
    Try("map yards", function() local w, h = FG.MapYards(map) return ("%.0f x %.0f"):format(w or -1, h or -1) end)
    Try("terrain field", function()
        local f = FG.Terrain.FieldForMap(map)
        if not f then return "none for this map" end
        return ("zone %s sx %.3f sy %.3f cell %.1f yd prior %s masked %s"):format(tostring(f.zone), f.sx, f.sy, f.cellYards or -1, tostring(f.prior), tostring(f.masked))
    end)
    Try("path 25% east of you", function()
        local f = FG.Terrain.FieldForMap(map)
        if not (f and px) then return "no field or position" end
        local t0 = debugprofilestop()
        local pts, ratio = FG.Terrain.FindPath(f, px, py, math.min(0.98, px + 0.25), py)
        return ("%s points, x%.2f, %.1f ms"):format(pts and #pts or "nil", ratio or -1, debugprofilestop() - t0)
    end)
    Try("corridor half width (yards)", function() return FG.Farm.CorridorYards() end)
    Try("island of this map / Teldrassil / Darkshore", function()
        return ("%s / %s / %s"):format(FG.MapIsland(map), FG.MapIsland(FG:MapIDForName("Teldrassil")), FG.MapIsland(FG:MapIDForName("Darkshore")))
    end)
    Try("speeds", function()
        return ("run %.2f, has mount %s, mount %s (if it had one %s), travel %.1f, taxi 1000 yd %.0f s, measured taxi %s"):format(FG:RunSpeed(),
            tostring(FG:HasMount()), tostring(FG:MountSpeedFor()), tostring(FG:MountSpeedFor(nil, true)), FG:TravelSpeed(),
            FG:TaxiSeconds(1000), tostring(FG.db.speeds and FG.db.speeds.taxi))
    end)
    Try("travel to Dolanaar (Teldrassil)", function()
        local m = FG:MapIDForName("Teldrassil")
        local legs, total = FG:PlanTravel({ map = m, x = 55.6, y = 52.0, name = "Dolanaar" })
        if not legs then return "no plan" end
        local t = {}
        for _, l in ipairs(legs) do t[#t + 1] = l.kind .. ": " .. l.text end
        return ("%d legs, %.0f s: %s"):format(#legs, total or -1, table.concat(t, " | "))
    end)
    Try("travel to Darkshore (Auberdine)", function()
        local m = FG:MapIDForName("Darkshore")
        local legs, total = FG:PlanTravel({ map = m, x = 37.0, y = 44.0, name = "Auberdine" })
        if not legs then return "no plan" end
        local t = {}
        for _, l in ipairs(legs) do t[#t + 1] = l.kind .. ": " .. l.text end
        return ("%d legs, %.0f s: %s"):format(#legs, total or -1, table.concat(t, " | "))
    end)
    -- The frames: first 20 seconds with nothing of ours running (the baseline: the game, combat, other add-ons), then the route builds,
    -- one after the other. For both: the longest frame, how many went over 50 and 100 ms, and for the builds what was being built then.
    local function Watcher()
        local w = { worst = 0, frames = 0, over50 = 0, over100 = 0, at = "" }
        w.frame = CreateFrame("Frame")
        w.frame:SetScript("OnUpdate", function(_, dt)
            w.frames = w.frames + 1
            if dt > 0.05 then w.over50 = w.over50 + 1 end
            if dt > 0.1 then w.over100 = w.over100 + 1 end
            if dt > w.worst then
                w.worst = dt
                local pr = FG.Farm.progress
                w.at = pr and ("%s zone %d of %d"):format(pr.kind, pr.done + 1, pr.total) or "between builds"
            end
        end)
        function w.Stop() w.frame:SetScript("OnUpdate", nil) end
        function w.Text() return ("longest %.0f ms (%s), %d frames over 50 ms, %d over 100 ms, of %d"):format(w.worst * 1000, w.at, w.over50, w.over100, w.frames) end
        return w
    end
    local kinds, i = { "mining", "herbalism", "skinning" }, 0
    local level = UnitLevel("player")
    local watch
    local function Next()
        i = i + 1
        local kind = kinds[i]
        if not kind then
            watch.Stop()
            Note("frames while building", watch.Text())
            out.finished = date("%Y-%m-%d %H:%M:%S")
            FG:Print((L["Self test done. Building: %s. /reload to write CapitalismDB.selfTest to disk."]):format(watch.Text()))
            return
        end
        local t0 = GetTime()
        FG.Farm.Invalidate(kind)
        FG.Farm.Routes(kind, { mount = "auto", level = level }, function(routes)
            local lines = {}
            for r = 1, math.min(5, #routes) do
                local x = routes[r]
                lines[#lines + 1] = ("%d %s %s stops %d (+%d covered) nodes %d yards %d time %.0f min eff %.2f gph %.1fg%s"):format(r, x.zoneName or "?",
                    x.loop and "loop" or (x.sweep and "sweep" or "pass"), x.stops or 0, x.covered or 0, x.nodes or 0, math.floor(x.yards or 0), (x.lap or 0) / 60,
                    x.eff or 1, (x.gph or 0) / 10000, x.small and " SMALL" or "")
            end
            Note(kind .. " routes", ("%d in %.1f s"):format(#routes, GetTime() - t0))
            out[kind] = lines
            FG:Print((L["Self test: %s - %d routes in %.1f s."]):format(kind, #routes, GetTime() - t0))
            C_Timer.After(0.1, Next)
        end)
    end
    FG:Print(L["Self test: measuring the frames for 20 seconds with nothing running, then building the gathering routes..."])
    local base = Watcher()
    C_Timer.After(20, function()
        base.Stop()
        Note("frames, baseline (nothing of ours running)", base.Text())
        FG:Print(L["Self test baseline: "] .. base.Text())
        watch = Watcher()
        Next()
    end)
end

-- a short state note, written when the saved variables are flushed (reload or logout)
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:SetScript("OnEvent", function()
    if not FG.db then return end
    local M = FG.M
    FG.db.lastState = { style = FG.db.uiStyle, page = M and M.current, build = (GetBuildInfo and select(4, GetBuildInfo())) or 0,
                        time = date and date("%Y-%m-%d %H:%M:%S") or "" }
end)
