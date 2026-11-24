-- Capitalism!: error log. Lua errors that come from this addon are kept (the last 30) in the saved variables (CapitalismDB.errors),
-- so a problem can be diagnosed from the file even when the error pop-up is switched off. Nothing is sent anywhere.
local ADDON, FG = ...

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

-- a short state note, written when the saved variables are flushed (reload or logout)
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:SetScript("OnEvent", function()
    if not FG.db then return end
    local M = FG.M
    FG.db.lastState = { style = FG.db.uiStyle, page = M and M.current, build = (GetBuildInfo and select(4, GetBuildInfo())) or 0,
                        time = date and date("%Y-%m-%d %H:%M:%S") or "" }
end)
