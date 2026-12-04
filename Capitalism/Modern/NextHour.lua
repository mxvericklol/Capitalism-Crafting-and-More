-- Capitalism!: the "Today's Planner" page. The plan for the time you have (30 minutes to 3 hours: db.planMinutes; NextHour.lua: the
-- one-off tasks that pay best, then the best route for the rest), and below it every way to make gold the addon knows, ranked by gold an
-- hour, each with a button that takes you there.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local P = {}
local ROW_H, ROWS = 34, 9
local KIND_ICON = {
    craft = "Interface\\Icons\\Trade_BlackSmithing", route = "Interface\\Icons\\INV_Pick_02", writ = "Interface\\Icons\\INV_Scroll_06",
    sell = "Interface\\Icons\\INV_Misc_Coin_02", flip = "Interface\\Icons\\INV_Misc_Coin_17",
}
local KIND_NAME = { craft = "Craft", route = "Route", writ = "Writ", sell = "Sell", flip = "Flip" }

local function Money(c) return FG.FormatMoney(math.floor(c or 0)) end
local function Minutes(m)
    if m >= 60 then
        local mins = math.floor(m + 0.5)
        if mins % 60 == 0 then return (L["%d h"]):format(mins / 60) end
        return FG.FormatDuration(mins * 60)
    end
    return L["%d min"]:format(math.max(1, math.floor(m + 0.5)))
end
local function Budget() return (FG.db and FG.db.planMinutes) or 60 end

-- The list comes from FG.NextHourCached (NextHour.lua): kept for a quarter of an hour or until the next scan, and worked out again in
-- the background a part per frame. Opening the page, picking a time, names and prices arriving only draw what is kept.
local function EntryIcon(e)
    if e.itemId and FG.ItemIcon then return FG:ItemIcon(e.itemId) end
    return KIND_ICON[e.kind] or KIND_ICON.sell
end

M.AddPage("nexthour", L["Today's Planner"], "Interface\\Icons\\INV_Misc_PocketWatch_01", function(p)
    M.Heading(p, L["Today's planner"], L["Every way to make gold, ranked by gold an hour."])
    P.frame = p
    local W = p:GetWidth() > 0 and p:GetWidth() or 822

    -- the plan
    local plan = M.Panel(p, "panel", "gold")
    plan:SetPoint("TOPLEFT", 28, -86)
    plan:SetPoint("TOPRIGHT", -28, -86)
    plan:SetHeight(122)
    P.plan = plan
    plan.title = M.Text(plan, 10, "mute")
    plan.title:SetPoint("TOPLEFT", 14, -10)
    plan.title:SetText(L["THE BEST MIX FOR THE TIME YOU HAVE"])
    -- how long you have
    local seg = M.Segments(plan, { { 30, L["30 min"] }, { 60, L["1 h"] }, { 120, L["2 h"] }, { 180, L["3 h"] } },
        Budget, function(k) FG.db.planMinutes = k; P.obj:Refresh("budget") end, 220)
    seg:SetPoint("TOPRIGHT", plan, "TOPRIGHT", -12, -10)
    plan.seg = seg
    plan.gold = M.Text(plan, 24, "gold")
    plan.gold:SetPoint("TOPLEFT", 14, -26)
    plan.sub = M.Text(plan, 11, "mute")
    plan.sub:SetPoint("LEFT", plan.gold, "RIGHT", 12, -2)
    plan.steps = {}
    for i = 1, 4 do
        local s = M.Text(plan, 11, "text")
        s:SetPoint("TOPLEFT", 14, -58 - (i - 1) * 15)
        s:SetPoint("RIGHT", plan, "RIGHT", -14, 0)
        s:SetWordWrap(false)
        plan.steps[i] = s
    end

    -- every option
    local head = M.Text(p, 10, "mute")
    head:SetPoint("TOPLEFT", 28, -220)
    head:SetText(L["EVERY OPTION, BY KIND: THE BEST GOLD AN HOUR FIRST"])
    local cols = { { L["TIME"], 470 }, { L["GOLD"], 548 }, { L["PER HOUR"], 640 } }
    for _, c in ipairs(cols) do
        local t = M.Text(p, 10, "mute", "RIGHT")
        t:SetPoint("TOPLEFT", 28 + c[2] - 90, -220)
        t:SetWidth(86)
        t:SetText(c[1])
    end
    P.list = M.List(p, W - 56, ROWS * ROW_H, ROW_H, function(list)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, 0.04)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(24, 24); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.title = M.Text(r, 12, "text")
        r.title:SetPoint("TOPLEFT", 36, -3); r.title:SetWidth(390); r.title:SetWordWrap(false)
        r.detail = M.Text(r, 10, "mute")
        r.detail:SetPoint("TOPLEFT", 36, -18); r.detail:SetWidth(390); r.detail:SetWordWrap(false)
        r.time = M.Text(r, 11, "text", "RIGHT"); r.time:SetPoint("LEFT", 380, 0); r.time:SetWidth(86)
        r.gold = M.Text(r, 11, "text", "RIGHT"); r.gold:SetPoint("LEFT", 458, 0); r.gold:SetWidth(86)
        r.rate = M.Text(r, 12, "gold", "RIGHT"); r.rate:SetPoint("LEFT", 550, 0); r.rate:SetWidth(86)
        r.go = M.Button(r, L["Open"], 70, 22)
        r.go:SetPoint("RIGHT", -6, 0)
        r.go:SetScript("OnClick", function() local e = r.entry if e and e.go then e.go() end end)
        r:SetScript("OnEnter", function(s)
            local e = s.entry
            if not e or e.header then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.title, 1, 1, 1, true)
            if e.detail then GameTooltip:AddLine(e.detail, 0.8, 0.8, 0.8, true) end
            if e.note then GameTooltip:AddLine(e.note, 1, 0.82, 0.25, true) end
            if e.risky then GameTooltip:AddLine(L["An estimate: prices or sales may not hold."], 1, 0.6, 0.2, true) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, e)
        r.entry = e
        -- a group's heading: ROUTES, CRAFTS, OTHER
        local head = e.header ~= nil
        r.icon:SetShown(not head); r.time:SetShown(not head); r.gold:SetShown(not head); r.rate:SetShown(not head)
        r.stripe:SetShown(not head)
        local x = head and 4 or 36
        r.title:ClearAllPoints(); r.title:SetPoint("TOPLEFT", x, -3)
        r.detail:ClearAllPoints(); r.detail:SetPoint("TOPLEFT", x, -18)
        if head then
            r.title:SetText("|cffffd100" .. e.header .. "|r")
            r.detail:SetText(e.sub or "")
            r.go:Hide()
            return
        end
        r.icon:SetTexture(EntryIcon(e))
        r.title:SetText(e.title)
        r.detail:SetText((L[KIND_NAME[e.kind] or ""] or "") .. (e.detail and ("  -  " .. e.detail) or ""))
        r.time:SetText(e.gold and Minutes(e.minutes) or "")
        r.gold:SetText(e.gold and Money(e.gold) or L["|cff8890a0-|r"])
        r.rate:SetText(e.rate and Money(e.rate) or "")
        r.go:SetLabel(e.goLabel or L["Open"])
        r.go:SetShown(e.go ~= nil)
    end)
    P.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -236)
    M.Backing(p, 20, -212, W - 40, (236 + ROWS * ROW_H + 6) - 212)
    P.empty = M.Text(p, 12, "dim", "CENTER")
    P.empty:SetPoint("TOP", P.list, "TOP", 0, -40)
    P.empty:SetWidth(520); P.empty:SetWordWrap(true)

    -- the list by kind: the 3 best routes, the 5 best crafts, then everything else (limited patterns last: they are rarely there)
    local function Grouped(list)
        local routes, crafts, other, patterns = {}, {}, {}, {}
        for _, e in ipairs(list) do
            if e.kind == "route" then routes[#routes + 1] = e
            elseif e.kind == "craft" then crafts[#crafts + 1] = e
            elseif e.flipKind == "pattern" then patterns[#patterns + 1] = e
            else other[#other + 1] = e end
        end
        for _, e in ipairs(patterns) do other[#other + 1] = e end
        local out = {}
        local function Group(title, sub, items, max)
            if #items == 0 then return end
            out[#out + 1] = { header = title, sub = sub }
            for i = 1, math.min(max or #items, #items) do out[#out + 1] = items[i] end
        end
        Group(L["ROUTES"], L["gathering, combat and fishing: the best three"], routes, 3)
        Group(L["CRAFTS"], L["what sells in a day, a quarter of an hour at most each"], crafts, 5)
        Group(L["OTHER"], L["selling, flips and writs"], other)
        return out
    end

    local obj = {}
    P.obj = obj
    FG.PlannerPage = obj
    local drawn
    local function Ready(list)
        if P.frame and P.frame:IsVisible() and list ~= drawn then obj:Refresh("ready") end
    end
    function obj:Refresh(why)
        if not drawn and FG.PlannerWatch then FG.PlannerWatch("open") end      -- (the first time on screen: CapitalismDB.plannerPerf)
        P.plan.seg:Refresh()
        local list = FG.NextHourCached and FG.NextHourCached(Ready)
        if not list then                                     -- (the very first time: being worked out, a moment)
            P.list:SetData({})
            P.empty:Show()
            P.empty:SetText(L["Working out the plan..."])
            P.plan.gold:SetText("-"); P.plan.sub:SetText("")
            for _, s in ipairs(P.plan.steps) do s:SetText("") end
            return
        end
        if why ~= nil and why ~= "ready" and why ~= "budget" and list == drawn then return end       -- (names, prices: the list kept is already on screen)
        drawn = list
        local plan = FG.NextHourPlan and FG.NextHourPlan(list, Budget()) or { steps = {}, gold = 0 }
        P.list:SetData(Grouped(list))
        local live = FG:HasLiveData()
        P.empty:SetShown(#list == 0)
        P.empty:SetText(live and L["Nothing to rank yet: open your profession window once and the Gather page, so the addon knows your recipes and routes."]
            or L["Scan for data...  Open the Auction House and click Full Scan."])
        P.plan.gold:SetText(plan.gold > 0 and Money(plan.gold) or "-")
        local crafts = false
        for _, st in ipairs(plan.steps) do if st.entry.kind == "craft" then crafts = true end end
        P.plan.sub:SetText(plan.gold <= 0 and L["no plan yet"]
            or (crafts and L["if you follow this plan (crafts pay once they sell)"] or L["if you follow this plan"]))
        for i, s in ipairs(P.plan.steps) do
            local st = plan.steps[i]
            if st then
                s:SetText((L["%d.  %s  |cff8890a0%s, %s|r"]):format(i, st.entry.title, Minutes(st.minutes), Money(st.gold)))
            else
                s:SetText("")
            end
        end
    end
    return obj
end, 2, L["Planner"])
