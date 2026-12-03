-- Capitalism!: a Broker (LibDataBroker) feed for Titan Panel, ChocolateBar, Bazooka and other display addons.
--   text   : today's profit, or the live tracker while a session runs
--   tooltip: gold on hand, today, this week, the tracker, the plan for the next hour, profession cooldowns
--   click  : left opens the window, right opens Today's Planner
-- The library is not shipped with Capitalism!: every display addon loads it, so the feed is made at login when it is there.
local ADDON, FG = ...
local L = FG.L

local ICON = "Interface\\Icons\\INV_Misc_Coin_17"
local obj

local function Money(c, signed)
    c = math.floor(c or 0)
    local s = FG.FormatMoney(math.abs(c))
    if signed then s = ((c < 0) and "-" or "+") .. s end
    return s
end

local function Today()
    local d = FG.LedgerDays and FG:LedgerDays(1)
    return d and d[1] and d[1].copper or 0
end

local function Week()
    local sum = 0
    for _, d in ipairs(FG.LedgerDays and FG:LedgerDays(7) or {}) do sum = sum + (d.copper or 0) end
    return sum
end

local function TrackerLine()
    local T = FG.Tracker
    if not (T and T.Active and T.Active()) then return nil end
    local s = T.State()
    local gold = T.Total()
    local secs = s and s.t0 and math.max(1, time() - s.t0) or nil
    return gold, secs and (gold * 3600 / secs) or nil
end

local function Text()
    local gold = TrackerLine()
    if gold then return L["Tracker "] .. Money(gold) end
    return L["Today "] .. Money(Today(), true)
end

local function Update()
    if not (obj and FG.db) then return end
    local ok, t = pcall(Text)
    obj.text = ok and t or "Capitalism!"
end
FG.BrokerUpdate = Update

local function CachedPlan()
    local list = FG.NextHourCached and FG.NextHourCached()
    if not list then return nil end
    local ok, plan = pcall(FG.NextHourPlan, list)
    return ok and plan or nil
end

local function Tooltip(tt)
    tt:AddLine("Capitalism!", 1, 0.82, 0)
    tt:AddDoubleLine(L["Gold on hand"], Money(GetMoney and GetMoney() or 0), 0.8, 0.8, 0.8, 1, 1, 1)
    tt:AddDoubleLine(L["Profit today"], Money(Today(), true), 0.8, 0.8, 0.8, 1, 1, 1)
    tt:AddDoubleLine(L["This week"], Money(Week(), true), 0.8, 0.8, 0.8, 1, 1, 1)
    local gold, perHour = TrackerLine()
    if gold then
        tt:AddDoubleLine(L["Profit tracker"], Money(gold) .. (perHour and ("  (" .. Money(perHour) .. L[" an hour"] .. ")") or ""), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if FG.NextHourPlan then
        local plan = CachedPlan()
        if plan and #plan.steps > 0 then
            tt:AddLine(" ")
            tt:AddDoubleLine(L["Today's planner"], Money(plan.gold), 1, 0.82, 0, 1, 1, 1)
            for i, st in ipairs(plan.steps) do
                if i > 4 then break end
                tt:AddDoubleLine("  " .. st.entry.title, ("%d min  %s"):format(st.minutes, Money(st.gold)), 0.85, 0.85, 0.85, 0.7, 0.7, 0.7)
            end
        end
    end
    local cd = FG.Cooldowns and FG.Cooldowns.Summary and FG.Cooldowns.Summary(3)
    if cd then
        tt:AddLine(" ")
        tt:AddLine(L["Cooldowns: "] .. cd, 0.85, 0.85, 0.85, true)
    end
    tt:AddLine(" ")
    tt:AddLine(L["Left-click: open Capitalism!   Right-click: today's planner"], 0.6, 0.6, 0.6)
end

FG.BrokerTooltip = Tooltip

local function Click(_, button)
    local M = FG.M
    if not M then return end
    if button == "RightButton" then
        local f = M.Ensure()
        if not f:IsShown() then M.Toggle(true) end
        M.Show("nexthour")
    else
        M.Toggle(true)
    end
end

local function Create()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    if not LDB or obj then return end
    obj = LDB:NewDataObject("Capitalism!", {
        type = "data source",
        label = "Capitalism!",
        text = "Capitalism!",
        icon = ICON,
        OnClick = Click,
        OnTooltipShow = function(tt) local ok, err = pcall(Tooltip, tt) if not ok then tt:AddLine(tostring(err), 1, 0.3, 0.3) end end,
    })
    Update()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, Update) end
end
FG.BrokerCreate = Create

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() pcall(Create) end)
