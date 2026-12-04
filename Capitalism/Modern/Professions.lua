-- Capitalism!: Modern GUI - Professions: every profession on one page (learned or not), and for each one the cheapest level-up route.
-- It uses the planner in Leveling.lua and the same route banner (Banner.lua); only the screens differ.
local ADDON, FG = ...
local L = FG.L
local M = FG.M
local D = FG.Data

local ICONS = {
    alchemy = "Interface\\Icons\\Trade_Alchemy", blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    cooking = "Interface\\Icons\\INV_Misc_Food_15", enchanting = "Interface\\Icons\\Trade_Engraving",
    engineering = "Interface\\Icons\\Trade_Engineering", ["first-aid"] = "Interface\\Icons\\Spell_Holy_SealOfSalvation",
    leatherworking = "Interface\\Icons\\Trade_LeatherWorking", mining = "Interface\\Icons\\Trade_Mining",
    tailoring = "Interface\\Icons\\Trade_Tailoring", herbalism = "Interface\\Icons\\Trade_Herbalism", skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    lockpicking = "Interface\\Icons\\Spell_Nature_MoonKey", fishing = "Interface\\Icons\\Trade_Fishing",
}
local STEP_COLOR = { orange = { 1, 0.54, 0.19 }, yellow = { 1, 0.88, 0.25 }, green = { 0.25, 0.85, 0.3 }, gray = { 0.5, 0.5, 0.5 } }
local COLOR_TEXT = { orange = "|cffff8a30", yellow = "|cffffe040", green = "|cff40e040", gray = "|cff9a9a9a" }
local MAT_ROWS = 4

local function Money(c)
    if c == nil then return "|cff888888?|r" end
    return FG.FormatMoney(math.floor(c + 0.5))
end

-- the signed result of a cost and what it sells for: green with a plus when it gains, red with a minus when it loses
local function Signed(cost, back)
    local net = cost - back
    local c = math.floor(math.abs(net) + 0.5)
    local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local txt = (g > 0 and (g .. "g ") or "") .. ((g > 0 or s > 0) and (s .. "s ") or "") .. k .. "c"
    if net > 0 then return "|cffff5555-" .. txt .. "|r" end
    return "|cff55dd77+" .. txt .. "|r"
end

local function ItemCount(id)
    if FG.OwnedCount then return FG:OwnedCount(id) end          -- (bags, bank and Auction House purchases still in the mailbox)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

local function Opts(db) return { vendor = db.vendor, drops = db.drops, ah = db.ah } end

local P = { costs = {} }           -- state of the page
function P.Rank(key)
    if FG.IsGatherKey(key) then return (FG:GatherRank(key)) end
    return FG:LevelProfessionRank(key)
end
local function Cfg()
    local c = FG.db.mprof
    if not c or c.v ~= 2 then                      -- vendor and drop recipes are on by default
        c = { v = 2, vendor = true, drops = true, ah = c and c.ah or false }
        FG.db.mprof = c
    end
    return c
end

---------------------------------------------------------------------------
-- The route view
---------------------------------------------------------------------------
local function Compute()
    local st = P.st
    local cfg = Cfg()
    local ok, plan = pcall(FG.LevelPlanCached, FG, st.key, st.from, st.to, Opts(cfg))
    if not ok then geterrorhandler()(plan); plan = nil end
    P.plan = plan
    if plan then
        local sel = st.sel
        if st.selTrain then                                   -- a trainer row stays selected while the route still has that rank
            local still = false
            for _, tr in ipairs(plan.trains or {}) do if tr.rank == st.selTrain.rank then st.selTrain, still = tr, true end end
            if not still then st.selTrain = nil end
        end
        if not (sel and plan.steps[sel] and not plan.steps[sel].gap) then
            st.sel, st.selLearn, st.selTool, st.selTrain = nil, false, nil, nil
            for i, step in ipairs(plan.steps) do if not step.gap then st.sel = i break end end
        end
    end
end

-- the list of the route: a "Train <rank>" row where a rank's cap falls (and "Learn <profession>" first when you do not have it), a
-- "Learn <recipe>" row before each step whose recipe has to be learned, then the step itself
local function Entries(plan)
    local out = {}
    local trains, placed = plan and plan.trains or {}, {}
    for i, step in ipairs(plan and plan.steps or {}) do
        for n, tr in ipairs(trains) do
            -- right where the skill reaches the cap: before the first step that starts at it or later
            if not placed[n] and (step.s0 >= tr.at or i == #plan.steps) then
                placed[n] = true
                out[#out + 1] = { pi = i, step = step, train = tr }
            end
        end
        if not step.gap then
            for _, t in ipairs(step.tools or {}) do out[#out + 1] = { pi = i, step = step, tool = t } end
            if step.needLearn then out[#out + 1] = { pi = i, step = step, learn = true } end
        end
        out[#out + 1] = { pi = i, step = step }
    end
    return out
end

local function ProfDisplayName(key)
    for _, pr in ipairs(D.levelingProfs or {}) do if pr[1] == key then return pr[2] end end
    return key
end

-- where a recipe is learned: the trainer (nearest, with a position), a vendor's pattern, or a pattern that drops or comes from a quest
-- (bought on the Auction House). Returns a short line, the trainer, the pattern ({ item, name, sources, price }) and a longer text.
local SRC_WORD = { d = "Drops from", v = "Sold by", q = "Quest:", o = "Found in" }
local function LearnInfo(step)
    local rec = step.rec
    if rec.src == 1 then
        local t = FG:TrainerFor(ProfDisplayName(rec.key), rec.L)
        if t then
            local sp = FG:NPCSpots(t.id)[1]
            return ("Trainer: %s%s"):format(t.name, sp and sp.zone and (", " .. sp.zone) or ""), t
        end
        return "Learn it from your profession trainer."
    end
    local pat = FG:LevelPattern(rec)
    local pname = pat and pat.name or ("the pattern of " .. rec.name)
    local av = FG:PatternAvail(pat)
    local ways = {}
    if av.auction then ways[#ways + 1] = "Auction" end
    if av.vendor then ways[#ways + 1] = "Vendor" end
    if av.quest then ways[#ways + 1] = "Quest" end
    if av.drop then ways[#ways + 1] = "Drop" end
    local short = #ways > 0 and ("Available from " .. table.concat(ways, ", ")) or "Where to get it is not known"
    local where = {}
    for i, src in ipairs(pat and pat.sources or {}) do
        if i > 3 then break end
        local z = src[6] and src[6][1] and FG:ZoneName(src[6][1]) or nil
        local rate = (src[1] == "d" and src[8] and src[8] > 0) and (" (%.1f%%)"):format(src[8] * 100) or ""
        where[#where + 1] = ("%s %s%s%s"):format(SRC_WORD[src[1]] or "From", src[3] or "?", z and (", " .. z) or "", rate)
    end
    local ah
    if not av.auction then ah = av.bop and "Binds on pickup: not sold on the Auction House" or "Not sold on the Auction House"
    elseif pat.price then ah = "On the Auction House: about " .. Money(pat.price)
    else ah = "Not on the Auction House right now (scan again)" end
    -- a quest-only pattern: the quest (its level and where always; skill, reputation and the chain when it has them) instead of
    -- the list of sources
    local quest = (not av.auction) and av.quest and FG:RecipeQuest(pat) or nil
    local long
    if quest then
        long = pname .. "\n" .. ah .. "\n\n" .. table.concat(FG:QuestText(quest), "\n")
    else
        long = pname .. "\n" .. ah .. (#where > 0 and ("\n" .. table.concat(where, "\n")) or "")
    end
    return short, nil, pat, long, av, quest
end

local function MatLines()
    local plan, st = P.plan, P.st
    if not plan then return {} end
    local step = (not st.whole) and plan.steps[st.sel] or nil
    if not st.whole and not step then return {} end
    local out = {}
    for _, m in ipairs(FG:LevelMaterials(plan, step)) do
        local have = ItemCount(m.id)
        local price = FG:ReagentPrice(m.id)
        if not price then
            for _, stp in ipairs(plan.steps) do
                for _, t in ipairs(stp.tools or {}) do if t.id == m.id and t.price then price = t.price end end
            end
        end
        local buy = math.max(m.qty - have, 0)
        local crafted = false                            -- a tool you make yourself (a Runed rod) cannot be bought on the Auction House
        for _, stp in ipairs(plan.steps) do
            for _, t in ipairs(stp.tools or {}) do if t.id == m.id and t.crafted then crafted = true end end
        end
        out[#out + 1] = { id = m.id, need = m.qty, have = have, buy = buy, price = price, total = price and price * buy or nil, crafted = crafted,
                          tag = select(2, FG:ReagentPrice(m.id)), ah = FG:GetPrice(m.id), vendor = D.vendorBuy and D.vendorBuy[m.id] }
    end
    table.sort(out, function(a, b) return (a.total or 0) > (b.total or 0) end)
    return out
end

local function StepIcon(rec)
    return (rec.product and rec.product > 0) and FG:ItemIcon(rec.product)
        or FG:ItemIcon(rec.reagents[1] and rec.reagents[1][1] or 0)
end

local function BuildRoute(p)
    local R = {}
    local W = 766
    local function Label(txt, size, color, x, y, anchor)
        local t = M.Text(p, size, color)
        t:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
        t:SetText(txt)
        return t
    end

    R.back = M.Button(p, L["<  All professions"], 130, 26)
    R.back:SetPoint("TOPLEFT", 28, -20)
    R.back:SetScript("OnClick", function() P.ShowOverview() end)

    R.follow = M.Button(p, L["Start route"], 140, 30, true)
    R.follow:SetPoint("TOPRIGHT", p, "TOPRIGHT", -50, -18)
    R.follow.tipText = "Shows a small banner at the top of the screen with what to do next: get a tool, learn the recipe (with a waypoint to the trainer), buy materials and craft."
    R.follow.tip = R.follow.tipText
    R.follow:SetScript("OnClick", function()
        local st = P.st
        if FG:RouteActive(st.key) then FG:RouteStop()
        else FG:RouteStart(st.key, (P.plan and P.plan.to) or st.to or 300, Opts(Cfg())) end
        R.Refresh()
    end)

    R.icon = M.IconBox(p, 46, nil, "gold")
    R.icon:SetPoint("TOPLEFT", 28, -58)
    R.title = M.Text(p, 22, M.classic and "gold" or "text")
    R.title:SetPoint("TOPLEFT", R.icon, "TOPRIGHT", 14, -2)
    R.sub = M.Text(p, 12, "mute")
    R.sub:SetPoint("TOPLEFT", R.title, "BOTTOMLEFT", 0, -5)

    -- from / to boxes
    local function NumBox(x, which)
        local box = M.Panel(p, "track", "border")
        box:SetSize(52, 26)
        box:SetPoint("TOPRIGHT", p, "TOPRIGHT", x, -64)
        local eb = CreateFrame("EditBox", nil, box)
        eb:SetPoint("TOPLEFT", 6, -2); eb:SetPoint("BOTTOMRIGHT", -6, 2)
        eb:SetFont(M.FONT, 13, "")
        eb:SetTextColor(M.RGB("text"))
        eb:SetJustifyH("CENTER")
        eb:SetAutoFocus(false)
        eb:SetNumeric(true)
        eb:SetMaxLetters(3)
        local function Apply()
            local st = P.st
            if not st then return end
            local v = tonumber(eb:GetText())
            local f0, t0 = st.from, st.to
            if v then
                if which == "from" then st.from = math.max(1, math.min(299, v)); if st.to <= st.from then st.to = math.min(300, st.from + 1) end
                else st.to = math.max(st.from + 1, math.min(300, v)) end
            end
            eb:ClearFocus()
            if st.from ~= f0 or st.to ~= t0 then st.sel = nil; R.Update() else R.UpdateHeader() end
        end
        eb:SetScript("OnEnterPressed", Apply)
        eb:SetScript("OnEditFocusLost", function() Apply() end)
        eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        eb:SetScript("OnEditFocusGained", function(s) box:SetBackdropBorderColor(M.RGB("gold")); s:HighlightText() end)
        box.eb = eb
        return box
    end
    R.full = M.Button(p, L["Full path"], 84, 26)
    R.full:SetPoint("TOPRIGHT", p, "TOPRIGHT", -232, -64)
    R.full.tip = L["Show the whole route, skill 1 to 300, whatever skill you have now."]
    R.full:SetScript("OnClick", function() local st = P.st; st.from, st.to, st.sel = 1, 300, nil; R.Update() end)
    R.toBox = NumBox(-50, "to")
    local toL = M.Text(p, 12, "mute", "RIGHT")
    toL:SetPoint("RIGHT", R.toBox, "LEFT", -6, 0)
    toL:SetText("to")
    R.fromBox = NumBox(-50 - 52 - 6 - 14 - 12, "from")
    local fromL = M.Text(p, 12, "mute", "RIGHT")
    fromL:SetPoint("RIGHT", R.fromBox, "LEFT", -6, 0)
    fromL:SetText(L["Skill"])

    -- options
    local function Opt(x, label, key, tip)
        local sw = M.Switch(p, function() return Cfg()[key] end, function(v)
            Cfg()[key] = v
            P.st.sel = nil
            R.Update()
        end)
        sw:SetPoint("TOPLEFT", p, "TOPLEFT", x, -118)
        local l = M.Text(p, 12, "text")
        l:SetPoint("LEFT", sw, "RIGHT", 8, 0)
        l:SetText(label)
        local hit = CreateFrame("Frame", nil, p)
        hit:SetPoint("TOPLEFT", sw, "TOPLEFT"); hit:SetPoint("BOTTOMRIGHT", l, "BOTTOMRIGHT")
        hit:SetScript("OnEnter", function(s) GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(tip, 1, 1, 1, true); GameTooltip:Show() end)
        hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return sw
    end
    R.sw = {
        Opt(28, "Vendor recipes", "vendor", "Also use recipes whose pattern a vendor sells (you must buy and learn them). Trainer recipes are always used."),
        Opt(190, "Drop recipes", "drops", "Also use recipes that drop or come from quests. Only turn this on if you already know them."),
        Opt(340, "Auction Sell", "ah", "Also value what you craft at its Auction House price when choosing recipes. Only as many units as the market takes in about a week count at that price. Never costs more than the normal route after selling."),
    }

    -- stat tiles
    R.stats = {}
    local defs = { { "Materials", "INV_Misc_Coin_01" }, { "Recipes and tools", "INV_Scroll_03" }, { "Total cost", "INV_Misc_Coin_02" }, { "After vendor sale", "INV_Misc_Coin_17" } }
    local tw = (W - 3 * 12) / 4
    for i, d in ipairs(defs) do
        local t = M.Panel(p, "panel", "border")
        t:SetSize(tw, 58)
        t:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (tw + 12), -150)
        local ic = M.IconBox(t, 34, "Interface\\Icons\\" .. d[2], "border")
        ic:SetPoint("LEFT", 10, 0)
        t.label = M.Text(t, 10, "mute")
        t.label:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, 0)
        t.label:SetText(FG.Upper(d[1]))
        t.value = M.Text(t, 15, "text")
        t.value:SetPoint("BOTTOMLEFT", ic, "BOTTOMRIGHT", 10, 0)
        R.stats[i] = t
    end

    -- the route strip: one coloured piece per step, as wide as the skill points it covers
    R.routeLabel = Label(L["YOUR ROUTE"], 10, "mute", 28, -224)
    R.strip = M.Panel(p, "track", "border")
    R.strip:SetSize(W, 16)
    R.strip:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -242)
    R.segs = {}

    -- body: steps on the left, the selected step on the right
    R.list = M.List(p, 330, 296, 42, function(list, i)
        local r = CreateFrame("Button", nil, list, BackdropTemplateMixin and "BackdropTemplate" or nil)
        M.Skin(r)
        r.icon = M.IconBox(r, 30, nil, "border")
        r.icon:SetPoint("LEFT", 6, 0)
        r.name = M.Text(r, 12, "text")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1)
        r.name:SetWidth(190)
        r.sub = M.Text(r, 10, "mute")
        r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 1)
        r.count = M.Text(r, 12, "gold", "RIGHT")
        r.count:SetPoint("RIGHT", -8, 0)
        r.dot = r:CreateTexture(nil, "OVERLAY")
        r.dot:SetSize(3, 30)
        r.dot:SetPoint("LEFT", r, "LEFT", 0, 0)
        r:SetScript("OnClick", function(s) P.st.sel = s.planIndex; P.st.selLearn = s.learn and true or false; P.st.selTool = s.tool; P.st.selTrain = s.train; P.st.whole = false; R.Update(true) end)
        r:SetScript("OnEnter", function(s) if not s.isSel then s:SetBackdropBorderColor(M.RGB("mute")) end end)
        r:SetScript("OnLeave", function(s) if not s.isSel then s:SetBackdropBorderColor(M.RGB("border")) end end)
        return r
    end, function(r, e, index)
        local step = e.step
        r.index, r.planIndex, r.learn, r.tool, r.train = index, e.pi, e.learn, e.tool, e.train
        local sel = (P.st.sel == e.pi) and ((P.st.selLearn and true or false) == (e.learn and true or false))
            and (P.st.selTool == e.tool) and (P.st.selTrain == e.train) and not P.st.whole
        r.isSel = sel
        r:SetBackdropColor(M.RGB(sel and "panel2" or "panel"))
        r:SetBackdropBorderColor(M.RGB(sel and "gold" or "border"))
        r.name:ClearAllPoints()
        if e.tool then r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0) else r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1) end
        if e.train then
            local tr = e.train
            r.icon:SetIcon("Interface\\Icons\\INV_Misc_Book_09")
            r.name:SetText(tr.learn and (L["Learn "] .. tr.prof) or (L["Train "] .. tr.rankName .. " " .. tr.prof))
            r.name:SetTextColor(0.78, 0.55, 1)
            r.sub:SetText(tr.learn and (L["Needs level %d"]):format(tr.minLevel or 1)
                or (L["Before skill %d  -  from skill %d, level %d"]):format(tr.at, tr.minSkill, tr.minLevel))
            r.count:SetText(Money(tr.cost or 0))
            r.dot:SetColorTexture(0.75, 0.45, 1)
        elseif e.tool then
            local t = e.tool
            r.icon:SetIcon(t.id and FG:ItemIcon(t.id) or "Interface\\Icons\\INV_Hammer_20")
            r.name:SetText((t.crafted and L["Make "] or L["Get "]) .. ((t.id and FG:ItemName(t.id)) or t.name or L["a tool"]))
            r.name:SetTextColor(M.RGB("blue"))
            r.sub:SetText("")
            r.count:SetText(t.price and Money(t.price) or L["|cff888888?|r"])
            r.dot:SetColorTexture(M.RGB("blue"))
        elseif e.learn then
            r.icon:SetIcon("Interface\\Icons\\INV_Scroll_03")
            r.name:SetText(L["Learn "] .. step.rec.name)
            r.name:SetTextColor(M.RGB("gold"))
            local short, _, _, _, av = LearnInfo(step)
            r.sub:SetText(short)
            -- no price: "?" while the Auction House may still list it, "-" for a pattern it cannot sell
            r.count:SetText((step.fee or 0) > 0 and Money(step.fee) or ((av and not av.auction) and L["|cff888888-|r"] or L["|cff888888?|r"]))
            r.dot:SetColorTexture(M.RGB("gold"))
        elseif step.gap then
            r.icon:SetIcon("Interface\\Icons\\INV_Misc_QuestionMark")
            r.name:SetText(L["No priced recipe"])
            r.name:SetTextColor(M.RGB("mute"))
            r.sub:SetText((L["Skill %d to %d  -  scan the Auction House"]):format(step.s0, step.s1))
            r.count:SetText("")
            r.dot:SetColorTexture(M.RGB("dim"))
        else
            r.icon:SetIcon(StepIcon(step.rec))
            r.name:SetText(step.rec.name)
            r.name:SetTextColor(M.RGB("text"))
            r.sub:SetText((L["Skill %d to %d"]):format(step.s0, step.s1))
            r.count:SetText("x" .. step.crafts .. (step.partial and "*" or ""))
            local c = STEP_COLOR[step.color0] or STEP_COLOR.gray
            r.dot:SetColorTexture(c[1], c[2], c[3])
        end
    end)
    R.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -268)

    local d = M.Panel(p, "panel", "border")
    d:SetSize(W - 330 - 14, 296)
    d:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + 330 + 14, -268)
    R.detail = d
    d.icon = M.IconBox(d, 44, nil, "gold")
    d.icon:SetPoint("TOPLEFT", 14, -12)
    d.title = M.Text(d, 16, "text")
    d.title:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 12, -2)
    d.title:SetWidth(330)
    d.range = M.Text(d, 11, "mute")
    d.range:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -5)
    d.range:SetWidth(d:GetWidth() - 14 - 44 - 12 - 14)
    d.mode = M.Segments(p, { { "step", L["This step"] }, { "whole", L["Whole route"] } },
        function() return P.st and P.st.whole and "whole" or "step" end,
        function(k) P.st.whole = (k == "whole"); R.Update(true) end, 160)
    d.mode:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28, -214)
    d.info = M.Text(d, 11, "mute")
    d.info:SetPoint("TOPLEFT", 14, -66)
    d.tools = M.Text(d, 11, "mute")
    d.tools:SetPoint("TOPLEFT", 14, -82)
    d.tools:SetWidth(d:GetWidth() - 28)

    local hy = -104
    d.heads = {}
    local function Head(txt, x, w, just)
        local h = M.Text(d, 10, "mute", just)
        h:SetPoint("TOPLEFT", x, hy)
        h:SetWidth(w)
        h:SetText(txt)
        d.heads[#d.heads + 1] = h
    end
    -- a trainer row has no materials: where they go, how this rank is trained (the trainer, a cookbook or a quest)
    d.trainText = M.Text(d, 11, "text")
    d.trainText:SetPoint("TOPLEFT", 14, hy)
    d.trainText:SetWidth(d:GetWidth() - 28)
    d.trainText:SetWordWrap(true)
    d.trainText:Hide()
    Head("MATERIALS", 14, 130); Head("NEED", 160, 40, "CENTER"); Head("HAVE", 204, 40, "CENTER"); Head("COST", 246, 70, "RIGHT")
    d.mats = {}
    for i = 1, MAT_ROWS do
        local row = CreateFrame("Frame", nil, d)
        row:SetSize(d:GetWidth() - 28, 22)
        row:SetPoint("TOPLEFT", d, "TOPLEFT", 14, hy - 14 - (i - 1) * 22)
        row:EnableMouse(true)
        row:EnableMouseWheel(true)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18); row.icon:SetPoint("LEFT", 0, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = M.Text(row, 11, "text")
        row.name:SetPoint("LEFT", 24, 0); row.name:SetWidth(112)
        row.need = M.Text(row, 11, "text", "CENTER"); row.need:SetPoint("LEFT", 146, 0); row.need:SetWidth(40)
        row.have = M.Text(row, 11, "text", "CENTER"); row.have:SetPoint("LEFT", 190, 0); row.have:SetWidth(40)
        row.cost = M.Text(row, 11, "text", "RIGHT"); row.cost:SetPoint("LEFT", 232, 0); row.cost:SetWidth(70)
        row.vtag = M.Text(row, 9, "dim")                       -- "(vendor)": the cost shown is the vendor's price
        row.vtag:SetPoint("LEFT", 306, 0)
        -- a small map icon next to "(vendor)": the nearest vendor that sells it, for your faction
        row.compass = CreateFrame("Button", nil, row)
        row.compass:SetSize(14, 14)
        row.compass.tex = row.compass:CreateTexture(nil, "ARTWORK")
        row.compass.tex:SetAllPoints()
        row.compass.tex:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
        row.compass.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.compass:SetScript("OnEnter", function(s)
            local l = row.line
            if not l then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            local v = FG:NearestVendor(l.id)
            GameTooltip:AddLine(L["Nearest vendor"], 1, 0.82, 0)
            if v then
                GameTooltip:AddLine(v.name .. (v.zone and (L["  |cff9a9a9a"] .. v.zone .. "|r") or ""), 1, 1, 1)
                GameTooltip:AddLine(L["Click to set a waypoint and get directions."], 0.7, 0.7, 0.7, true)
            else
                GameTooltip:AddLine(L["No vendor with a known position for your faction."], 1, 0.5, 0.4, true)
            end
            GameTooltip:Show()
        end)
        row.compass:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.compass:SetScript("OnClick", function()
            local l = row.line
            local v = l and FG:NearestVendor(l.id)
            if v then
                if not FG:ShowNPC(v.npcId, v.name) then FG:Print(L["No position known for "] .. v.name .. ".") end
            else
                FG:Print(L["No vendor with a known position for that item."])
            end
        end)
        row.btn = M.Button(row, L["Buy"], 44, 20)
        row.btn:SetPoint("RIGHT", 0, 0)
        row.btn.tip = L["Opens this item in the Auction House with the quantity set. Nothing is bought until you click Buy there."]
        row.btn:SetScript("OnClick", function() local l = row.line; if l and l.buy > 0 then FG:PurchaseItem(l.id, l.buy) end end)
        row:SetScript("OnMouseWheel", function(_, delta) P.matOffset = math.max(0, (P.matOffset or 0) - delta); R.UpdateDetail() end)
        row:SetScript("OnEnter", function(s)
            local l = s.line
            if not l then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. l.id) then GameTooltip:AddLine(FG:ItemName(l.id), 1, 1, 1) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["Price each:"], Money(l.price))
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        d.mats[i] = row
    end
    d.more = M.Text(d, 10, "dim")
    d.more:SetPoint("TOPLEFT", 14, hy - 14 - MAT_ROWS * 22 - 1)
    d.total = M.Text(d, 12, "text")
    d.total:SetPoint("BOTTOMLEFT", 14, 62)
    d.after = M.Text(d, 12, "text")
    d.after:SetPoint("BOTTOMLEFT", 14, 42)
    d.addStep = M.Button(d, L["Queue this step"], 130, 24)
    d.addStep:SetPoint("BOTTOMLEFT", 14, 8)
    d.addStep:SetScript("OnClick", function()
        local plan, step = P.plan, P.plan and P.plan.steps[P.st.sel]
        if step and not step.gap then
            FG:LevelAddToQueue(plan, step)
            FG:Print((L["Queued %d x %s. The combined materials list is on the Craft Queue page."]):format(step.crafts, step.rec.name))
        end
    end)
    d.goTrainer = M.Button(d, L["Go to trainer"], 130, 24, true)
    d.goTrainer:SetPoint("BOTTOMLEFT", 14, 8)
    d.goTrainer:Hide()
    d.goTrainer:SetScript("OnClick", function()
        local tr = d.goTrainer.train
        if tr then FG:NavToTrainer(tr.prof, tr.rank) R.UpdateDetail() return end
        local q = d.goTrainer.quest
        if q then FG:NavToQuest(q.id) R.UpdateDetail() return end
        local pat = d.goTrainer.pattern
        if pat then
            if FG.ahOpen then FG:PurchaseItem(pat.item, 1)
            else FG:Print((L["Open the Auction House to buy %s."]):format(pat.name or "the pattern")) end
            return
        end
        local t = d.goTrainer.trainer
        if t then FG:ShowNPC(t.id, t.name) end
    end)
    d.addAll = M.Button(d, L["Queue whole route"], 140, 24)
    d.addAll:SetPoint("BOTTOMRIGHT", -14, 8)
    d.addAll:SetScript("OnClick", function()
        if P.plan then
            local n = FG:LevelAddToQueue(P.plan, nil)
            FG:Print((L["Queued %d steps. The combined materials list is on the Craft Queue page."]):format(n))
        end
    end)

    R.empty = M.Text(p, 14, "mute", "CENTER")
    R.empty:SetPoint("CENTER", p, "CENTER", 0, -90)
    R.emptyHint = M.Text(p, 12, "dim", "CENTER")
    R.emptyHint:SetPoint("TOP", R.empty, "BOTTOM", 0, -8)

    ------------------------------------------------------------ updating
    function R.UpdateStrip()
        local plan = P.plan
        local steps = plan and plan.steps or {}
        local span = plan and (plan.to - plan.from) or 0
        local x = 1
        for i, step in ipairs(steps) do
            local seg = R.segs[i]
            if not seg then
                seg = CreateFrame("Button", nil, R.strip)
                seg.tex = seg:CreateTexture(nil, "ARTWORK")
                seg.tex:SetAllPoints()
                seg.hl = seg:CreateTexture(nil, "OVERLAY")
                seg.hl:SetAllPoints(); seg.hl:SetColorTexture(1, 1, 1, 0.25); seg.hl:Hide()
                seg:SetScript("OnClick", function(s) if not s.gap then
                        P.st.sel, P.st.selLearn, P.st.selTool, P.st.selTrain, P.st.whole = s.index, false, nil, nil, false
                        R.Update(true)
                        for n, e in ipairs(R.entries or {}) do if e.pi == s.index and not e.learn then R.list:ScrollTo(n) break end end
                    end
                end)
                seg:SetScript("OnEnter", function(s)
                    s.hl:Show()
                    GameTooltip:SetOwner(s, "ANCHOR_TOP")
                    GameTooltip:AddLine(s.label or "", 1, 1, 1)
                    GameTooltip:Show()
                end)
                seg:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
                R.segs[i] = seg
            end
            local w = math.max(2, (W - 2) * (step.s1 - step.s0) / math.max(1, span))
            seg:ClearAllPoints()
            seg:SetPoint("TOPLEFT", R.strip, "TOPLEFT", x, -1)
            seg:SetSize(math.max(1, w - 1), 14)
            x = x + w
            seg.index, seg.gap = i, step.gap
            seg.label = step.gap and (L["No priced recipe, skill %d to %d"]):format(step.s0, step.s1)
                or (L["%s: skill %d to %d (x%d)"]):format(step.rec.name, step.s0, step.s1, step.crafts)
            local c = step.gap and STEP_COLOR.gray or (STEP_COLOR[step.color0] or STEP_COLOR.gray)
            seg.tex:SetColorTexture(c[1], c[2], c[3], (P.st.sel == i and not P.st.whole) and 1 or 0.6)
            seg:Show()
        end
        for i = #steps + 1, #R.segs do R.segs[i]:Hide() end
    end

    function R.UpdateDetail()
        local plan, st = P.plan, P.st
        local step = plan and plan.steps[st.sel]
        local D2 = R.detail
        if st.whole then
            D2.title:SetText(L["Whole route"])
            D2.icon:SetIcon("Interface\\Icons\\INV_Misc_Book_09")
            D2.range:SetText(plan and (L["Skill %d to %d"]):format(plan.from, plan.to) or "")
            D2.info:SetText(plan and (L["Crafting time about "] .. FG.FormatDuration(plan.seconds or 0)) or "")
            D2.tools:SetText((plan and (plan.toolCost or 0) > 0) and (L["Tools to buy: "] .. Money(plan.toolCost)) or "")
        elseif st.selTrain then
            local tr = st.selTrain
            D2.title:SetText(tr.learn and (L["Learn "] .. tr.prof) or (L["Train "] .. tr.rankName .. " " .. tr.prof))
            D2.icon:SetIcon("Interface\\Icons\\INV_Misc_Book_09")
            local lvl = FG.Plain(UnitLevel and UnitLevel("player"))
            local lvlText = ("level %d"):format(tr.minLevel or 1)
            if lvl and tr.minLevel and lvl < tr.minLevel then lvlText = "|cffff8040" .. lvlText .. " (you are " .. lvl .. ")|r" end
            D2.range:SetText(tr.learn and L["Do this first."] or (L["Your skill stops at %d until you train it."]):format(tr.at))
            D2.info:SetText((L["Cost: %s   |cff8b93a0Needs %s%s|r"]):format(Money(tr.cost or 0), tr.learn and "" or ("skill " .. tr.minSkill .. ", "), lvlText))
            local t = FG:NearestTrainer(tr.prof, tr.rank)
            P.trainNote = t and t.note or nil
            if t then
                local away = t.seconds and ("  |cff8b93a0" .. FG.FormatDuration(t.seconds) .. "|r") or ""
                D2.tools:SetText((L["Closest: %s%s%s"]):format(t.name, t.zone and (", " .. t.zone) or "", away))
            else
                D2.tools:SetText(L["|cffff8040No trainer with a known position for your faction.|r"])
            end
            D2.goTrainer.trainer, D2.goTrainer.train, D2.goTrainer.pattern, D2.goTrainer.quest = nil, tr, nil, nil
        elseif st.selTool and step and not step.gap then
            local t = st.selTool
            D2.title:SetText((t.crafted and L["Make "] or L["Get "]) .. ((t.id and FG:ItemName(t.id)) or t.name or L["a tool"]))
            D2.icon:SetIcon(t.id and FG:ItemIcon(t.id) or "Interface\\Icons\\INV_Hammer_20")
            D2.range:SetText((L["Needed from skill %d (%s)"]):format(step.s0, step.rec.name))
            D2.info:SetText(L["Cost: "] .. (t.price and Money(t.price) or L["|cff888888no price|r"]))
            D2.tools:SetText(t.crafted and ((t.how or L["Make it yourself"]) .. L[". The price is its materials and the recipe."])
                or L["Buy it on the Auction House or from a vendor."])
            D2.goTrainer.trainer, D2.goTrainer.train, D2.goTrainer.pattern, D2.goTrainer.quest = nil, nil, nil, nil
        elseif st.selLearn and step and not step.gap then
            local rec = step.rec
            D2.title:SetText(L["Learn "] .. rec.name)
            D2.icon:SetIcon("Interface\\Icons\\INV_Scroll_03")
            D2.range:SetText((L["Needed from skill %d"]):format(step.s0))
            local text, trainer, pat, long, av, quest = LearnInfo(step)
            D2.goTrainer.quest = quest
            D2.info:SetText((step.fee or 0) > 0 and (L["Cost: "] .. Money(step.fee) .. (step.feeEst and L["  |cff8b93a0(estimate)|r"] or ""))
                or (av and not av.auction and L["Cost: |cff888888none (not sold on the Auction House)|r"])
                or L["Cost: |cff888888no Auction House price yet|r"])
            D2.tools:SetText(text)
            P.learnText = long
            -- the Buy pattern button only for a pattern the Auction House can sell
            D2.goTrainer.trainer, D2.goTrainer.train, D2.goTrainer.pattern = trainer, nil, (not trainer) and av and av.auction and pat and pat.item and pat or nil
        elseif step and not step.gap then
            local rec = step.rec
            D2.title:SetText(rec.name)
            D2.icon:SetIcon(StepIcon(rec))
            D2.range:SetText((L["%sOrange to %d|r   %sYellow to %d|r   %sGreen to %d|r"]):format(
                COLOR_TEXT.orange, rec.Y - 1, COLOR_TEXT.yellow, rec.G - 1, COLOR_TEXT.green, rec.Z - 1))
            local learn = (step.fee and step.fee > 0) and ("   |cffffd100Learn: " .. Money(step.fee) .. "|r") or ""
            D2.info:SetText((L["Skill %d to %d:  |cffffffff%d crafts|r   about %s%s"]):format(step.s0, step.s1, step.crafts, FG.FormatDuration(step.seconds or 0), learn))
            local need = {}
            for _, t in ipairs(rec.toolList or {}) do need[#need + 1] = (t.id and FG:ItemName(t.id)) or t.name or "?" end
            -- a camping station (the Sewing Machine, ...): set up from its item, which needs a skill
            local st = rec.station
            local stText = st and (L["Station: %s (%s %d to set up)"]):format((st.id and FG:ItemName(st.id)) or st.name,
                L[st.prof or ""] or "", st.skill) or nil
            if #need == 0 then D2.tools:SetText(stText or "")
            else
                local miss = (step.tools and #step.tools > 0) and (" |cffff8040(to buy: " .. Money(step.toolCost or 0) .. ")|r") or " |cff40e040(you have it)|r"
                D2.tools:SetText(L["Needs: "] .. table.concat(need, ", ") .. miss .. (stText and ("   " .. stText) or ""))
            end
        else
            D2.title:SetText(L["Nothing selected"])
            D2.icon:SetIcon("Interface\\Icons\\INV_Misc_QuestionMark")
            D2.range:SetText(L["Pick a step on the left."])
            D2.info:SetText(""); D2.tools:SetText("")
        end
        D2.mode:Refresh()

        local trainMode = st.selTrain and not st.whole
        local learnMode = trainMode or ((st.selLearn or st.selTool) and step and not step.gap and not st.whole)
        local lines
        if learnMode and st.selTool and st.selTool.crafted then
            -- a tool you make: the parts of its recipe, each with where to get it (vendor or the Auction House)
            lines = {}
            for _, m in ipairs(FG:ToolMaterials(st.selTool)) do
                local have = ItemCount(m.id)
                local price, tag = FG:ReagentPrice(m.id)
                local buy = math.max(m.qty - have, 0)
                lines[#lines + 1] = { id = m.id, need = m.qty, have = have, buy = buy, price = price, tag = tag,
                                      total = price and price * buy or nil, ah = FG:GetPrice(m.id), vendor = D.vendorBuy and D.vendorBuy[m.id] }
            end
        else
            lines = learnMode and {} or MatLines()
        end
        local off = math.min(P.matOffset or 0, math.max(0, #lines - MAT_ROWS))
        P.matOffset = off
        -- buyTotal: what is still to buy (what is in your bags is not); matTotal: what all the materials are worth, yours too (the
        -- profit after selling counts them: using what you own still costs you what you could have sold it for)
        local buyTotal, matTotal = 0, 0
        for _, l in ipairs(lines) do
            buyTotal = buyTotal + (l.total or 0)
            matTotal = matTotal + (l.price or 0) * (l.need or 0)
        end
        for i, row in ipairs(D2.mats) do
            local l = lines[off + i]
            if l then
                row.line = l
                row.icon:SetTexture(FG:ItemIcon(l.id))
                row.name:SetText(FG:ColoredItemName(l.id))
                row.need:SetText(tostring(l.need))
                row.have:SetText((l.have >= l.need and "|cff55dd77" or "|cffffffff") .. l.have .. "|r")
                row.cost:SetText(l.total and Money(l.total) or L["|cff888888?|r"])
                -- a vendor item can still be bought on the Auction House (a trip to the vendor is a bother when it is about as cheap there)
                local ahOk = l.ah ~= nil
                row.vtag:SetText(l.tag == "vendor" and L["(vendor)"] or "")
                row.vtag:ClearAllPoints()                                   -- right after the item name
                row.vtag:SetPoint("LEFT", row, "LEFT", 24 + math.min(row.name:GetStringWidth(), 112) + 5, 0)
                row.compass:ClearAllPoints()
                row.compass:SetPoint("LEFT", row.vtag, "RIGHT", 4, 0)
                row.compass:SetShown(l.tag == "vendor")
                row.btn:SetLabel(l.crafted and L["Make"] or ((l.tag == "vendor" and not ahOk) and L["Vendor"] or L["Buy"]))
                row.btn:SetEnabled(l.buy > 0 and not l.crafted and (l.tag ~= "vendor" or ahOk))
                if l.vendor then
                    row.btn.tip = (L["Vendor: %s each%s"]):format(Money(l.vendor), ahOk and ("  |  Auction House: " .. Money(l.ah) .. " each. Buy opens it there.") or ". Only a vendor sells it.")
                else
                    row.btn.tip = L["Opens this item in the Auction House with the quantity set. Nothing is bought until you click Buy there."]
                end
                row:Show()
            else
                row.line = nil
                row:Hide()
            end
        end
        local toolMats = learnMode and st.selTool and st.selTool.crafted
        local learnText = learnMode and st.selLearn and not trainMode and P.learnText
        for _, h in ipairs(D2.heads) do h:SetShown(not (trainMode or learnText)) end
        D2.trainText:SetShown((trainMode or learnText) and true or false)
        if learnText then D2.trainText:SetText(learnText) end
        if trainMode then
            D2.trainText:SetText((P.trainNote and ("|cffffd100" .. P.trainNote .. "|r\n\n") or "")
                .. L["|cff8b93a0Navigate sets a waypoint and the arrow to the closest trainer of this rank for your faction, with directions for boats and flights.|r"])
        end
        D2.more:SetText(trainMode and "" or toolMats and L["Vendor items are bought from a vendor, the rest on the Auction House."] or learnMode and L["Nothing to buy for this row: its cost is in the route total."] or (#lines > MAT_ROWS and L["scroll for more materials"] or ""))
        if toolMats then
            local fee = st.selTool.makeRec and st.selTool.makeRec.fee or 0
            local known = FG.IsRecRecipeKnown and st.selTool.makeRec and FG.IsRecRecipeKnown(st.selTool.makeRec)
            D2.total:SetText(L["To buy: "] .. Money(buyTotal) .. ((fee > 0 and not known) and (L["   + recipe "] .. Money(fee)) or ""))
        else
            D2.total:SetText(trainMode and (L["Training: "] .. Money(st.selTrain.cost or 0)) or learnMode and (st.selTool and (L["Tool: "] .. Money(st.selTool.price)) or (L["Recipe: "] .. Money(step.fee))) or (L["To buy: "] .. Money(buyTotal)))
        end
        local vV, aV, fee
        if st.whole then vV, aV, fee = plan and plan.vendorValue or 0, plan and plan.ahValue or 0, plan and plan.fees or 0
        elseif step and not step.gap then vV, aV, fee = step.vendorValue or 0, step.ahValue or 0, step.fee or 0 end
        if learnMode then
            D2.after:SetText("")
        elseif vV then
            D2.after:SetText((L["After selling:  to a vendor %s    on the AH %s"]):format(Signed(matTotal + fee, vV), Signed(matTotal + fee, aV)))
        else
            D2.after:SetText("")
        end
        D2.addStep:SetEnabled(step and not step.gap and not st.whole and true or false)
        D2.addStep:SetShown(not learnMode)
        local tr = trainMode and D2.goTrainer.train
        local pat = learnMode and st.selLearn and D2.goTrainer.pattern
        -- a quest-only pattern: the button goes to the next quest of its chain, by name
        local quest = learnMode and st.selLearn and D2.goTrainer.quest
        local nextQ = quest and FG:QuestNext(quest.id)
        local label = tr and "Navigate to closest trainer" or (nextQ and ("Go to quest: " .. nextQ.name)) or (pat and "Buy pattern") or "Go to trainer"
        D2.goTrainer:SetLabel(label)
        D2.goTrainer:SetWidth(tr and 200 or (nextQ and math.min(300, math.max(160, #label * 7 + 24))) or 130)
        D2.goTrainer:SetShown(learnMode and (D2.goTrainer.trainer or tr or pat or nextQ) and true or false)
        D2.addAll:SetEnabled(plan and #plan.steps > 0 and true or false)
    end

    function R.UpdateHeader()
        local plan, st = P.plan, P.st
        R.icon:SetIcon(ICONS[st.key])
        local name = st.key
        for _, pr in ipairs(D.levelingProfs or {}) do if pr[1] == st.key then name = pr[2] end end
        R.title:SetText(name)
        local mine = FG:LevelProfessionRank(st.key)
        local work = plan and ("   %d crafts, about %s"):format(plan.crafts, FG.FormatDuration(plan.seconds or 0)) or ""
        R.sub:SetText((mine and (L["You are at skill "] .. mine .. ".") or L["Not learned: the route from scratch."]) .. work)
        if not R.fromBox.eb:HasFocus() then R.fromBox.eb:SetText(tostring(st.from)) end
        if not R.toBox.eb:HasFocus() then R.toBox.eb:SetText(tostring(st.to)) end
        R.fromBox:SetBackdropBorderColor(M.RGB("border")); R.toBox:SetBackdropBorderColor(M.RGB("border"))
        R.follow:SetLabel(FG:RouteActive(st.key) and L["Stop route"] or L["Start route"])
        -- a profession you have not learned has no route to follow (the banner would only say so)
        local active = FG:RouteActive(st.key)
        R.follow:SetEnabled(mine ~= nil or active)
        R.follow.tip = (mine == nil and not active) and L["Learn this profession first, then you can follow its route."] or R.follow.tipText
        for _, sw in ipairs(R.sw) do sw:Refresh() end
        if plan then
            local extras = (plan.fees or 0) + (plan.toolCost or 0)
            R.stats[1].value:SetText(Money(plan.total - extras))
            R.stats[2].value:SetText(Money(extras))
            R.stats[3].value:SetText(Money(plan.total))
            local back = Cfg().ah and plan.ahValue or plan.vendorValue
            R.stats[4].label:SetText(Cfg().ah and L["AFTER AH SALE"] or L["AFTER VENDOR SALE"])
            R.stats[4].value:SetText(Signed(plan.total, back or 0))
        end
    end

    function R.Update(light)
        if not light then Compute() end
        local plan, st = P.plan, P.st
        local steps = plan and plan.steps or {}
        R.UpdateHeader()
        R.entries = Entries(plan)
        R.list:SetData(R.entries, true)
        R.UpdateStrip()
        R.UpdateDetail()
        local none = #steps == 0
        R.list:SetShown(not none)
        R.detail:SetShown(not none)
        R.strip:SetShown(not none)
        R.routeLabel:SetShown(not none)
        R.detail.mode:SetShown(not none)
        R.empty:SetShown(none)
        R.emptyHint:SetShown(none)
        if none then
            if st.from >= 300 then
                R.empty:SetText(L["You are already at skill 300. Congratulations!"])
                R.emptyHint:SetText(L["Set the first number lower to see the route from the start."])
            elseif plan then
                R.empty:SetText(L["No recipes found for this range."])
                R.emptyHint:SetText(L["Try turning on Vendor recipes or Drop recipes."])
            else
                R.empty:SetText(L["The route could not be calculated."])
                R.emptyHint:SetText(L["Run a Full Scan, then try again."])
            end
        end
    end
    R.Refresh = R.Update
    return R
end

---------------------------------------------------------------------------
-- The route view of a gathering profession (Mining, Herbalism): which node, where, and when to see the trainer
---------------------------------------------------------------------------
local function BuildGather(p)
    local G = {}
    local W = 766
    local kindName = function() return FG.GatherKinds[P.st.key].name end

    G.back = M.Button(p, L["<  All professions"], 130, 26)
    G.back:SetPoint("TOPLEFT", 28, -20)
    G.back:SetScript("OnClick", function() P.ShowOverview() end)

    G.follow = M.Button(p, L["Start route"], 140, 30, true)
    G.follow:SetPoint("TOPRIGHT", p, "TOPRIGHT", -50, -18)
    G.follow.tip = L["Shows a small banner at the top of the screen with what to do next: learn the profession, get the tool, which zone to gather in, and when to see the trainer."]
    G.follow:SetScript("OnClick", function()
        local st = P.st
        if FG:RouteActive(st.key) then FG:RouteStop() else FG:RouteStart(st.key, st.to or 300, {}) end
        G.UpdateHeader()
    end)

    G.icon = M.IconBox(p, 46, nil, "gold")
    G.icon:SetPoint("TOPLEFT", 28, -58)
    G.title = M.Text(p, 22, M.classic and "gold" or "text")
    G.title:SetPoint("TOPLEFT", G.icon, "TOPRIGHT", 14, -2)
    G.sub = M.Text(p, 12, "mute")
    G.sub:SetPoint("TOPLEFT", G.title, "BOTTOMLEFT", 0, -5)

    local function NumBox(x, which)
        local box = M.Panel(p, "track", "border")
        box:SetSize(52, 26)
        box:SetPoint("TOPRIGHT", p, "TOPRIGHT", x, -64)
        local eb = CreateFrame("EditBox", nil, box)
        eb:SetPoint("TOPLEFT", 6, -2); eb:SetPoint("BOTTOMRIGHT", -6, 2)
        eb:SetFont(M.FONT, 13, "")
        eb:SetTextColor(M.RGB("text"))
        eb:SetJustifyH("CENTER")
        eb:SetAutoFocus(false)
        eb:SetNumeric(true)
        eb:SetMaxLetters(3)
        local function Apply()
            local st = P.st
            if not (st and st.gather) then return end
            local v = tonumber(eb:GetText())
            local f0, t0 = st.from, st.to
            if v then
                if which == "from" then st.from = math.max(1, math.min(299, v)); if st.to <= st.from then st.to = math.min(300, st.from + 1) end
                else st.to = math.max(st.from + 1, math.min(300, v)) end
            end
            eb:ClearFocus()
            if st.from ~= f0 or st.to ~= t0 then st.sel = nil; G.Update() else G.UpdateHeader() end
        end
        eb:SetScript("OnEnterPressed", Apply)
        eb:SetScript("OnEditFocusLost", function() Apply() end)
        eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        eb:SetScript("OnEditFocusGained", function(s) box:SetBackdropBorderColor(M.RGB("gold")); s:HighlightText() end)
        box.eb = eb
        return box
    end
    G.full = M.Button(p, L["Full path"], 84, 26)
    G.full:SetPoint("TOPRIGHT", p, "TOPRIGHT", -232, -64)
    G.full.tip = L["Show the whole route, skill 1 to 300, from learning the profession to the last trainer, whatever you have now."]
    G.full:SetScript("OnClick", function() local st = P.st; st.from, st.to, st.sel = 1, 300, nil; G.Update() end)
    G.toBox = NumBox(-50, "to")
    local toL = M.Text(p, 12, "mute", "RIGHT")
    toL:SetPoint("RIGHT", G.toBox, "LEFT", -6, 0)
    toL:SetText("to")
    G.fromBox = NumBox(-50 - 52 - 6 - 14 - 12, "from")
    local fromL = M.Text(p, 12, "mute", "RIGHT")
    fromL:SetPoint("RIGHT", G.fromBox, "LEFT", -6, 0)
    fromL:SetText(L["Skill"])

    local hint = M.Text(p, 11, "dim")
    hint:SetPoint("TOPLEFT", 28, -118)
    hint:SetText(L["Gathering levels this profession: no crafting. Counts are estimates from how often each one is found."])
    G.hint = hint

    G.stats = {}
    local defs = { { "Gathers", "INV_Pick_02" }, { "Worth", "INV_Misc_Coin_01" }, { "Trainer fees", "INV_Scroll_03" }, { "Skill points", "INV_Misc_Book_09" } }
    local tw = (W - 3 * 12) / 4
    for i, d in ipairs(defs) do
        local t = M.Panel(p, "panel", "border")
        t:SetSize(tw, 58)
        t:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (tw + 12), -150)
        local ic = M.IconBox(t, 34, "Interface\\Icons\\" .. d[2], "border")
        ic:SetPoint("LEFT", 10, 0)
        t.label = M.Text(t, 10, "mute")
        t.label:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, 0)
        t.label:SetText(FG.Upper(d[1]))
        t.value = M.Text(t, 15, "text")
        t.value:SetPoint("BOTTOMLEFT", ic, "BOTTOMRIGHT", 10, 0)
        G.stats[i] = t
    end

    G.routeLabel = M.Text(p, 10, "mute")
    G.routeLabel:SetPoint("TOPLEFT", 28, -224)
    G.routeLabel:SetText(L["YOUR ROUTE"])
    G.strip = M.Panel(p, "track", "border")
    G.strip:SetSize(W, 16)
    G.strip:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -242)
    G.segs = {}

    G.list = M.List(p, 330, 296, 42, function(list, i)
        local r = CreateFrame("Button", nil, list, BackdropTemplateMixin and "BackdropTemplate" or nil)
        M.Skin(r)
        r.icon = M.IconBox(r, 30, nil, "border")
        r.icon:SetPoint("LEFT", 6, 0)
        r.name = M.Text(r, 12, "text")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1)
        r.name:SetWidth(190)
        r.sub = M.Text(r, 10, "mute")
        r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 1)
        r.count = M.Text(r, 12, "gold", "RIGHT")
        r.count:SetPoint("RIGHT", -8, 0)
        r.dot = r:CreateTexture(nil, "OVERLAY")
        r.dot:SetSize(3, 30)
        r.dot:SetPoint("LEFT", r, "LEFT", 0, 0)
        r:SetScript("OnClick", function(s) P.st.sel = s.index; G.Update(true) end)
        r:SetScript("OnEnter", function(s) if P.st.sel ~= s.index then s:SetBackdropBorderColor(M.RGB("mute")) end end)
        r:SetScript("OnLeave", function(s) if P.st.sel ~= s.index then s:SetBackdropBorderColor(M.RGB("border")) end end)
        return r
    end, function(r, step, index)
        r.index = index
        local sel = (P.st.sel == index)
        r:SetBackdropColor(M.RGB(sel and "panel2" or "panel"))
        r:SetBackdropBorderColor(M.RGB(sel and "gold" or "border"))
        if step.train and step.lock then
            r.icon:SetIcon(ICONS.lockpicking)
            r.name:SetText(L["Learn Pick Lock"])
            r.name:SetTextColor(M.RGB("gold"))
            r.sub:SetText((L["Rogue trainer, level %d"]):format(step.minLevel or 16))
            r.count:SetText("")
            r.dot:SetColorTexture(M.RGB("gold"))
        elseif step.train then
            r.icon:SetIcon("Interface\\Icons\\INV_Scroll_03")
            r.name:SetText(step.learn and (L["Learn "] .. kindName()) or (L["Train "] .. step.rankName))
            r.name:SetTextColor(M.RGB("gold"))
            r.sub:SetText(step.learn and (L["Needs level %d"]):format(step.minLevel or 1)
                or (L["At skill %d  -  from skill %d, level %d"]):format(step.at, step.minSkill or step.at, step.minLevel or 1))
            r.count:SetText(Money(step.cost))
            r.dot:SetColorTexture(M.RGB("gold"))
        elseif step.gap then
            r.icon:SetIcon("Interface\\Icons\\INV_Misc_QuestionMark")
            r.name:SetText(L["Nothing to gather"])
            r.name:SetTextColor(M.RGB("mute"))
            r.sub:SetText((L["Skill %d to %d"]):format(step.s0, step.s1))
            r.count:SetText("")
            r.dot:SetColorTexture(M.RGB("dim"))
        else
            r.icon:SetIcon(step.node.iconPath or FG:ItemIcon(step.node.item))
            r.name:SetText(step.node.name)
            r.name:SetTextColor(M.RGB("text"))
            r.sub:SetText((L["Skill %d to %d"]):format(step.s0, step.s1) .. (step.needLevel and (L["  -  level "] .. step.needLevel) or ""))
            r.count:SetText(tostring(step.count))
            local c = STEP_COLOR[step.color0] or STEP_COLOR.gray
            r.dot:SetColorTexture(c[1], c[2], c[3])
        end
    end)
    G.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -268)

    local d = M.Panel(p, "panel", "border")
    d:SetSize(W - 330 - 14, 296)
    d:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + 330 + 14, -268)
    G.detail = d
    d.icon = M.IconBox(d, 44, nil, "gold")
    d.icon:SetPoint("TOPLEFT", 14, -12)
    d.title = M.Text(d, 16, "text")
    d.title:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 12, -2)
    d.title:SetWidth(330)
    d.range = M.Text(d, 11, "mute")
    d.range:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -5)
    d.info = M.Text(d, 12, "mute")
    d.info:SetPoint("TOPLEFT", 14, -68)
    d.info2 = M.Text(d, 11, "mute")
    d.info2:SetPoint("TOPLEFT", 14, -86)
    d.whereHead = M.Text(d, 10, "mute")
    d.whereHead:SetPoint("TOPLEFT", 14, -112)
    d.rows = {}
    for i = 1, 4 do
        local row = CreateFrame("Frame", nil, d)
        row:SetSize(d:GetWidth() - 28, 24)
        row:SetPoint("TOPLEFT", d, "TOPLEFT", 14, -126 - (i - 1) * 26)
        row.name = M.Text(row, 13, "text")
        row.name:SetPoint("LEFT", 0, 0)
        row.btn = M.Button(row, L["Show on map"], 100, 22)
        row.btn:SetPoint("RIGHT", 0, 0)
        row.name:SetWidth(row:GetWidth() - 108)              -- (never under the button)
        d.rows[i] = row
    end
    d.note = M.Text(d, 10, "dim")
    d.note:SetPoint("BOTTOMLEFT", 14, 12)
    d.note:SetWidth(d:GetWidth() - 28)
    d.note:SetWordWrap(true)
    -- a trainer step: "Navigate to closest trainer", at the bottom right (the note beside it gets narrower)
    d.nav = M.Button(d, L["Navigate to closest trainer"], 200, 24, true)
    d.nav:SetPoint("BOTTOMRIGHT", -14, 8)
    d.nav:Hide()

    ------------------------------------------------------------ updating
    function G.UpdateStrip()
        local plan = P.gplan
        local steps = plan and plan.steps or {}
        local span = plan and (plan.to - plan.from) or 0
        local x, n = 1, 0
        for i, step in ipairs(steps) do
            if not step.train and step.s1 > step.s0 then
                n = n + 1
                local seg = G.segs[n]
                if not seg then
                    seg = CreateFrame("Button", nil, G.strip)
                    seg.tex = seg:CreateTexture(nil, "ARTWORK")
                    seg.tex:SetAllPoints()
                    seg.hl = seg:CreateTexture(nil, "OVERLAY")
                    seg.hl:SetAllPoints(); seg.hl:SetColorTexture(1, 1, 1, 0.25); seg.hl:Hide()
                    seg:SetScript("OnClick", function(s) if not s.gap then P.st.sel = s.index; G.Update(true); G.list:ScrollTo(s.index) end end)
                    seg:SetScript("OnEnter", function(s) s.hl:Show(); GameTooltip:SetOwner(s, "ANCHOR_TOP"); GameTooltip:AddLine(s.label or "", 1, 1, 1); GameTooltip:Show() end)
                    seg:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
                    G.segs[n] = seg
                end
                local w = math.max(2, (W - 2) * (step.s1 - step.s0) / math.max(1, span))
                seg:ClearAllPoints()
                seg:SetPoint("TOPLEFT", G.strip, "TOPLEFT", x, -1)
                seg:SetSize(math.max(1, w - 1), 14)
                x = x + w
                seg.index, seg.gap = i, step.gap
                seg.label = step.gap and (L["Nothing to gather, skill %d to %d"]):format(step.s0, step.s1)
                    or (L["%s: skill %d to %d (about %d)"]):format(step.node.name, step.s0, step.s1, step.count)
                local c = step.gap and STEP_COLOR.gray or (STEP_COLOR[step.color0] or STEP_COLOR.gray)
                seg.tex:SetColorTexture(c[1], c[2], c[3], (P.st.sel == i) and 1 or 0.6)
                seg:Show()
            end
        end
        for i = n + 1, #G.segs do G.segs[i]:Hide() end
    end

    local function Rows(items)
        for i, row in ipairs(d.rows) do
            local it = items[i]
            if it then
                row.name:SetText(it.text)
                row.btn:SetLabel(it.label or L["Show on map"])
                row.btn:SetWidth(it.width or 100)
                row.btn:SetScript("OnClick", it.go)
                row.btn:SetShown(it.label ~= false)
                row.name:SetWidth(row:GetWidth() - (it.label == false and 0 or ((it.width or 100) + 8)))
                row:Show()
            else
                row:Hide()
            end
        end
    end

    function G.UpdateDetail()
        local plan, st = P.gplan, P.st
        local step = plan and plan.steps[st.sel]
        local D2 = G.detail
        if step and step.train and step.lock then
            D2.title:SetText(L["Learn Pick Lock"])
            D2.icon:SetIcon(ICONS.lockpicking)
            D2.range:SetText(L["Do this first."])
            D2.info:SetText((L["From any Rogue trainer, at level %d."]):format(step.minLevel or 16))
            D2.info2:SetText(L["Pick Lock needs Thieves' Tools: from a poison vendor or the Auction House."])
            D2.whereHead:SetText(L["THE LEVEL 16 ROGUE QUEST (FREE SKILL-UPS AND THIEVES' TOOLS)"])
            Rows({
                { text = L["|cffffd100Alliance:|r Redridge Rendezvous, then Alther's Mill"], label = false },
                { text = L["|cffffd100Horde:|r Wrenix of Ratchet, then Plundering the Plunderers"], label = false },
                { text = L["|cff8b93a0The level 20 poison quest needs a lockpicking of about 70-80.|r"], label = false },
            })
            D2.nav:Hide(); D2.note:SetWidth(D2:GetWidth() - 28)
            D2.note:SetText(FG:IsRogue() and "" or L["Only Rogues can learn Pick Lock."])
        elseif step and step.fish then
            local n, pl = step.node, step.place
            D2.title:SetText(n.where)
            D2.icon:SetIcon(ICONS.fishing)
            local bonus, lure = FG.FishLure(step.s0)
            D2.range:SetText((L["No getaways from skill %d"]):format(step.noGetaways)
                .. ((lure and step.s0 < step.noGetaways) and ("  " .. (L["(%s: +%d)"]):format(FG:ItemName(lure), bonus)) or ""))
            D2.info:SetText((L["Skill %d to %d:  |cffffffff%d catches|r  (about %s)"]):format(step.s0, step.s1, step.count,
                FG.FormatDuration(step.minutes * 60)))
            D2.info2:SetText(step.value > 0 and (L["What you catch is worth about %s"]):format(Money(step.value))
                or L["|cff888888No price data for these fish yet|r"])
            D2.whereHead:SetText(L["WHERE"])
            local z = n.zone
            local spot = pl.info.spot
            local items = {}
            if spot then
                items[1] = { text = FG:ZoneName(z) .. (L["  |cff8b93a0(%.0f, %.0f)|r"]):format(spot[1], spot[2]), label = L["Navigate"], width = 90,
                    go = function()
                        local map = FG:MapIDForZone(z)
                        if not map then return end
                        FG:SetWaypoint(map, spot[1], spot[2], spot[3])
                        if FG.NavSet then FG:NavSet({ map = map, x = spot[1], y = spot[2], name = spot[3], zone = FG:ZoneName(z) }) end
                    end }
            else
                items[1] = { text = FG:ZoneName(z) .. L["  |cff8b93a0any water in the zone|r"], go = function() FG:ShowZonesOnMap({ z }, n.where) end }
            end
            items[#items + 1] = { text = (L["|cff8b93a0Level %d and up; a catch every 13 s or so|r"]):format(step.needLevel), label = false }
            Rows(items)
            D2.nav:Hide(); D2.note:SetWidth(D2:GetWidth() - 28)
            D2.note:SetText(L["Up to skill 75 every catch gives a point; then it takes more (about 10 a point at 300). A lure only stops getaways."])
        elseif step and step.node and step.lock then
            D2.nav:Hide(); D2.note:SetWidth(D2:GetWidth() - 28)
            local n = step.node
            D2.title:SetText(n.name)
            D2.icon:SetIcon(n.iconPath)
            D2.range:SetText((L["%sA point every pick to %d|r   %sFewer to %d|r   %sNone from %d|r"]):format(
                COLOR_TEXT.orange, n.full, COLOR_TEXT.green, n.gray - 1, COLOR_TEXT.gray, n.gray))
            D2.info:SetText((L["Skill %d to %d:  |cffffffff%d picks|r"]):format(step.s0, step.s1, step.count))
            local lvl = UnitLevel and UnitLevel("player") or 0
            D2.info2:SetText((L["Needs level %d  (the skill can be at most 5 x your level)"]):format(step.needLevel)
                .. ((lvl > 0 and lvl < step.needLevel) and (L["  |cffff8a30you are %d|r"]):format(lvl) or ""))
            D2.whereHead:SetText(n.where:upper())
            local items = {}
            for _, z in ipairs(step.zones or n.zones) do
                local sp = FG.Data.nodeSpawns and FG.Data.nodeSpawns[n.name] and FG.Data.nodeSpawns[n.name][z]
                items[#items + 1] = { text = FG:ZoneName(z) .. (sp and (L["  |cff8b93a0"] .. sp[1] .. L[" boxes|r"]) or ""),
                    go = function() FG:ShowAreaOnMap(z, sp, n.name) end }
            end
            Rows(items)
            D2.note:SetText(n.note or "")
        elseif step and step.train then
            D2.title:SetText(step.learn and (L["Learn "] .. kindName()) or (L["Train "] .. step.rankName .. " " .. kindName()))
            D2.icon:SetIcon("Interface\\Icons\\INV_Scroll_03")
            D2.range:SetText(step.learn and L["Do this first."] or (L["Gathering stops at skill %d until you train."]):format(step.at))
            D2.info:SetText(L["Cost: "] .. Money(step.cost))
            D2.info2:SetText((L["You can train it from skill %d, at character level %d."]):format(step.minSkill, step.minLevel))
            D2.whereHead:SetText("TRAINER")
            local items = {}
            -- the closest trainer of this rank for your faction, from where you are now (your start zone when the game cannot say)
            local t = FG:NearestTrainer(kindName(), step.rank)
            if t then
                items[1] = { text = t.name .. (t.zone and (L["  |cff8b93a0"] .. t.zone .. "|r") or ""), label = false }
                if t.seconds then items[2] = { text = L["|cff8b93a0About "] .. FG.FormatDuration(t.seconds) .. L[" away|r"], label = false } end
                if t.note then items[#items + 1] = { text = "|cffffd100" .. t.note .. "|r", label = false } end
            else
                items[1] = { text = L["|cff888888No trainer with a known position for your faction|r"], label = false }
            end
            Rows(items)
            D2.nav:SetScript("OnClick", function() FG:NavToTrainer(kindName(), step.rank) end)
            D2.nav:SetShown(t ~= nil)
            D2.note:SetWidth(D2:GetWidth() - 28 - 200 - 12)
            D2.note:SetText(L["Sets a waypoint and the arrow to the closest trainer of this rank for your faction."])
        elseif step and step.node then
            D2.nav:Hide(); D2.note:SetWidth(D2:GetWidth() - 28)
            local n = step.node
            D2.title:SetText(n.name)
            D2.icon:SetIcon(FG:ItemIcon(n.item))
            D2.range:SetText((L["%sOrange to %d|r   %sYellow to %d|r   %sGreen to %d|r"]):format(
                COLOR_TEXT.orange, n.req + 24, COLOR_TEXT.yellow, n.req + 49, COLOR_TEXT.green, n.req + 99))
            local noun = FG.GatherKinds[st.key].noun
            D2.info:SetText((L["Skill %d to %d:  |cffffffff%d %ss|r"]):format(step.s0, step.s1, step.count, noun))
            local ore = FG:ItemName(n.item)
            D2.info2:SetText((L["You get about %d x %s%s"]):format(math.floor(step.ore + 0.5), ore,
                step.value and ("  (worth " .. Money(step.value) .. ")") or ""))
            D2.whereHead:SetText(n.generic and L["NO DATA FOR THESE LEVELS YET: ANY BEAST OF THE LEVEL, NEAR YOU"] or n.levels and (L["WHERE TO FIND THEM (level "] .. n.levels .. L[", most found first)"]) or L["WHERE TO FIND IT (most found first)"])
            local items = {}
            for i, z in ipairs(step.zones or n.zones) do
                local sp = FG.Data.nodeSpawns and FG.Data.nodeSpawns[n.name] and FG.Data.nodeSpawns[n.name][z]
                local spots = sp and #sp >= 5 and ((#sp - 1) / 2) or nil
                -- the exact spawn points of the zone (the route walks the best of them) when we have them
                local exact = FG.Data.farmNodes and FG.Data.farmNodes[n.name] and FG.Data.farmNodes[n.name][z]
                exact = exact or (FG.Data.farmMobs and FG.Data.farmMobs[n.name] and FG.Data.farmMobs[n.name][z])
                if exact and #exact >= 6 then spots = #exact end
                items[#items + 1] = { text = FG:ZoneName(z) .. (spots and (L["  |cff8b93a0"] .. spots .. L[" spawn points|r"]) or ""),
                    go = function() FG:ShowZonesOnMap({ z }, n.name) end }
            end
            Rows(items)
            D2.note:SetText(L["Counts are estimates (the ore you get is a minimum)."])
        else
            D2.title:SetText(L["Nothing selected"])
            D2.icon:SetIcon("Interface\\Icons\\INV_Misc_QuestionMark")
            D2.range:SetText(L["Pick a step on the left."])
            D2.nav:Hide(); D2.note:SetWidth(D2:GetWidth() - 28)
            D2.info:SetText(""); D2.info2:SetText(""); D2.whereHead:SetText("")
            Rows({})
            D2.note:SetText("")
        end
    end

    function G.UpdateHeader()
        local plan, st = P.gplan, P.st
        G.icon:SetIcon(ICONS[st.key])
        G.title:SetText(kindName())
        local mine = FG:GatherRank(st.key)
        if st.key == "lockpicking" then
            local lvl = UnitLevel and UnitLevel("player") or 1
            G.sub:SetText(mine and (L["You are at skill %d; your level lets you reach %d."]):format(mine, FG.LockCap(lvl))
                or (FG:IsRogue() and L["You have not learned Pick Lock - this is the route from scratch."]
                    or L["Only Rogues can pick locks - this is the route for a Rogue."]))
            G.hint:SetText(L["Pick locked boxes and footlockers. Counts are estimates from the Forever guides; the skill can be at most 5 x your level."])
        elseif st.key == "fishing" then
            G.sub:SetText(mine and (L["You are at skill "] .. mine .. ".") or L["You have not learned Fishing - this is the route from scratch."])
            G.hint:SetText(L["Every catch can raise the skill wherever you fish: the places are picked for your level, no getaways, and what the fish are worth."])
        else
            G.sub:SetText(mine and (L["You are at skill "] .. mine .. ".") or L["You have not learned this profession - this is the route from scratch."])
            G.hint:SetText(L["Gathering levels this profession: no crafting. Counts are estimates from how often each one is found."])
        end
        if not G.fromBox.eb:HasFocus() then G.fromBox.eb:SetText(tostring(st.from)) end
        if not G.toBox.eb:HasFocus() then G.toBox.eb:SetText(tostring(st.to)) end
        G.fromBox:SetBackdropBorderColor(M.RGB("border")); G.toBox:SetBackdropBorderColor(M.RGB("border"))
        G.follow:SetLabel(FG:RouteActive(st.key) and L["Stop route"] or L["Start route"])
        if plan then
            local kind = FG.GatherKinds[st.key]
            G.stats[1].value:SetText(plan.nodes .. " " .. (kind.nouns or (kind.noun .. "s")))
            G.stats[1].label:SetText(plan.lock and "PICKS" or (plan.fish and L["CATCHES"] or "GATHERS"))
            G.stats[4].label:SetText(L["SKILL POINTS"])
            if plan.fish then
                G.stats[2].label:SetText(L["FISH WORTH"])
                G.stats[2].value:SetText(plan.value > 0 and Money(plan.value) or L["|cff888888no price data|r"])
                G.stats[3].label:SetText(L["TRAINER FEES"])
                G.stats[3].value:SetText(plan.fees > 0 and Money(plan.fees) or "none")
                G.stats[4].label:SetText(L["FISHING TIME"])
            elseif plan.lock then
                G.stats[2].label:SetText(L["LEVEL NEEDED"])
                G.stats[2].value:SetText(tostring(plan.needLevel))
                G.stats[3].label:SetText("TOOL")
                G.stats[3].value:SetText(L["Thieves' Tools"])
            else
                G.stats[2].label:SetText(st.key == "herbalism" and L["HERBS WORTH"] or (st.key == "skinning" and L["LEATHER WORTH"] or L["ORE WORTH"]))
                G.stats[2].value:SetText(plan.value > 0 and Money(plan.value) or L["|cff888888no price data|r"])
                G.stats[3].label:SetText(L["TRAINER FEES"])
                G.stats[3].value:SetText(plan.fees > 0 and Money(plan.fees) or "none")
            end
            G.stats[4].value:SetText(plan.fish and FG.FormatDuration(plan.seconds or 0) or tostring(plan.to - plan.from))
        end
    end

    function G.Update(light)
        local st = P.st
        if not light then
            local ok, plan = pcall(FG.GatherPlan, FG, st.key, st.from, st.to, { scratch = st.from <= 1 })
            if not ok then geterrorhandler()(plan); plan = nil end
            P.gplan = plan
            if plan then
                local cur = plan.steps[st.sel]
                if not (cur and not cur.gap) then
                    st.sel = nil
                    for i, s in ipairs(plan.steps) do if not s.gap and not s.train then st.sel = i break end end
                    if not st.sel then for i, s in ipairs(plan.steps) do if not s.gap then st.sel = i break end end end
                end
            end
        end
        local plan = P.gplan
        local steps = plan and plan.steps or {}
        G.UpdateHeader()
        G.list:SetData(steps, true)
        G.UpdateStrip()
        G.UpdateDetail()
        local none = #steps == 0
        G.list:SetShown(not none); G.detail:SetShown(not none); G.strip:SetShown(not none); G.routeLabel:SetShown(not none)
    end
    return G
end

---------------------------------------------------------------------------
-- The overview: every profession
---------------------------------------------------------------------------
-- the cost to 300 shown on the overview cards: kept in the saved variables for as long as the prices stay the same, so opening the
-- window does not make the planner run for every profession each time
local function CardStamp()
    local cfg = Cfg()
    return FG:PlanStamp():gsub("|%d+$", "") .. "|" .. (cfg.vendor and 1 or 0) .. (cfg.drops and 1 or 0)
end

local function PlanTotal(key, rank)
    FG.db.cardCosts = FG.db.cardCosts or {}
    local cc = FG.db.cardCosts
    local stamp = CardStamp()
    if cc.stamp ~= stamp then cc = { stamp = stamp }; FG.db.cardCosts = cc end
    local k = key .. ":" .. (rank or 1)
    if cc[k] then return cc[k], true end
    local cfg = Cfg()
    local ok, plan = pcall(FG.LevelPlanCached, FG, key, rank or 1, 300, Opts(cfg))
    local total = ok and plan and plan.total or nil
    if total then cc[k] = total end
    return total
end

local function BuildOverview(p)
    local O = { cards = {} }
    -- the five gathering cards on one row; the crafting ones four to a row, wider
    local gap, vgap, ch = 10, 10, 130
    local COLS = { gather = 5, craft = 4 }
    local CW = { gather = math.floor((766 - 4 * gap) / 5), craft = math.floor((766 - 3 * gap) / 4) }
    -- the gathering cards always in this order; the crafting ones learned first, then by name
    local GATHER_ORDER = { mining = 1, herbalism = 2, skinning = 3, fishing = 4, lockpicking = 5 }
    local profs = { { "mining", "Mining", "gather" }, { "herbalism", "Herbalism", "gather" }, { "skinning", "Skinning", "gather" },
                    { "fishing", "Fishing", "gather" }, { "lockpicking", "Lockpicking", "gather" } }
    for _, pr in ipairs(D.levelingProfs or {}) do
        if pr[1] ~= "mining" then profs[#profs + 1] = { pr[1], pr[2], "craft" } end      -- Mining is gathered, not crafted
    end
    O.titles = {}
    for i, label in ipairs({ L["GATHERING"], L["CRAFTING"] }) do
        local t = M.Text(p, 11, "gold")
        t:SetText(label)
        O.titles[i] = t
    end
    for i, pr in ipairs(profs) do
        local key = pr[1]
        local c = CreateFrame("Button", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
        M.Skin(c)
        local cw = CW[pr[3]]
        c:SetSize(cw, ch)
        c.key = key
        c.section = pr[3]
        c.icon = M.IconBox(c, 34, ICONS[key], "gold")
        c.icon:SetPoint("TOPLEFT", 12, -14)
        c.name = M.Text(c, 13, "text")
        c.name:SetWidth(cw - 12 - 34 - 8 - 8)
        c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, -1)
        c.name:SetWordWrap(false)
        c.name:SetText(L[pr[2]])
        M.FitText(c.name, 13, 10)                         -- (a long name, more so translated, gets a smaller font, not cut)
        c.status = M.Text(c, 11, "mute")
        c.status:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -6)
        c.bar = M.Bar(c, cw - 24, 8, "gold")
        c.bar:SetPoint("TOPLEFT", c.icon, "BOTTOMLEFT", 0, -18)
        c.cost = M.Text(c, 11, "text")
        c.cost:SetPoint("TOPLEFT", c.bar, "BOTTOMLEFT", 0, -11)
        c.cost:SetWidth(cw - 24)
        c.cost:SetWordWrap(false)
        c.go = M.Text(c, 10, "gold", "RIGHT")
        c.go:SetPoint("BOTTOMRIGHT", -12, 9)
        c:SetScript("OnClick", function() P.ShowRoute(key) end)
        c:SetScript("OnEnter", function(s) s:SetBackdropBorderColor(M.RGB("gold")) end)
        c:SetScript("OnLeave", function(s) s:SetBackdropBorderColor(M.RGB(s.learned and "border" or "border")) end)
        O.cards[#O.cards + 1] = c
    end

    local gen = 0
    function O.Refresh()
        gen = gen + 1
        local mygen = gen
        -- learned professions first, then the others; each group in the planner's order
        local order = {}
        for _, c in ipairs(O.cards) do
            c.rank = P.Rank(c.key)
            order[#order + 1] = c
        end
        table.sort(order, function(a, b)
            if a.section ~= b.section then return a.section == "gather" end
            if a.section == "gather" then return (GATHER_ORDER[a.key] or 9) < (GATHER_ORDER[b.key] or 9) end
            if (a.rank ~= nil) ~= (b.rank ~= nil) then return a.rank ~= nil end
            return a.name:GetText() < b.name:GetText()
        end)
        -- two sections, each starting on its own row under its own title
        O.titles[1]:ClearAllPoints(); O.titles[1]:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -92)
        O.titles[2]:ClearAllPoints(); O.titles[2]:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -92 - (ch + vgap) - 40)
        local counts = { gather = 0, craft = 0 }
        local queue = {}
        for i, c in ipairs(order) do
            c:ClearAllPoints()
            local n = counts[c.section]
            counts[c.section] = n + 1
            local top = (c.section == "gather") and -112 or (-112 - (ch + vgap) - 40)
            local cols, cw = COLS[c.section], CW[c.section]
            c:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (n % cols) * (cw + gap), top - math.floor(n / cols) * (ch + vgap))
            local learned = c.rank ~= nil
            c.learned = learned
            c:SetBackdropColor(M.RGB(learned and "panel" or "rail"))
            c:SetBackdropBorderColor(M.RGB("border"))
            c.icon.tex:SetDesaturated(not learned)
            c.icon:SetAccent(learned and "gold" or "border")
            c.name:SetTextColor(M.RGB(learned and "text" or "mute"))
            if learned then
                c.status:SetText((L["Skill %d / 300"]):format(c.rank))
                c.status:SetTextColor(M.RGB("gold"))
                c.bar:SetColor(c.rank >= 300 and "green" or "gold")
                c.bar:SetProgress(0, true)
                c.bar:SetProgress(c.rank / 300)
                c.go:SetText(c.rank >= 300 and L["Maxed out"] or L["Plan route  >"])
            elseif c.key == "lockpicking" and not FG:IsRogue() then
                c.status:SetText(L["Rogues only"])
                c.status:SetTextColor(M.RGB("dim"))
                c.bar:SetProgress(0, true)
                c.go:SetText(L["Preview route  >"])
            else
                c.status:SetText(L["Not learned"])
                c.status:SetTextColor(M.RGB("dim"))
                c.bar:SetProgress(0, true)
                c.go:SetText(L["Preview route  >"])
            end
            c.go:SetTextColor(M.RGB(learned and "gold" or "mute"))
            local cached = P.costs[c.key]
            c.cost:SetText(cached and cached.text or L["|cff888888Working out the cost...|r"])
            if not cached then queue[#queue + 1] = c end
        end
        -- the costs are worked out one at a time, so the window opens at once
        local function Next()
            if mygen ~= gen or not p:IsVisible() then return end
            local c = table.remove(queue, 1)
            if not c then return end
            local text
            local total, fromCache
            if FG.IsGatherKey(c.key) then
                local ok, gp = pcall(FG.GatherPlan, FG, c.key, c.rank and c.rank < 300 and c.rank or 1, 300, { noLoad = true })
                if ok and gp then
                    if c.rank and c.rank >= 300 then text = "|cff55dd77Nothing left to level.|r"
                    elseif gp.lock then text = ("Pick %d locks"):format(gp.nodes)
                    elseif gp.fish then text = (L["Fish %d catches"]):format(gp.nodes)
                    else text = ("Gather %d %ss"):format(gp.nodes, FG.GatherKinds[c.key].noun) end
                end
                if not text then text = "|cff888888No data|r" end
            else
                total, fromCache = PlanTotal(c.key, c.rank and c.rank < 300 and c.rank or 1)
            end
            if text then
            elseif c.rank and c.rank >= 300 then text = "|cff55dd77Nothing left to level.|r"
            elseif total then text = L["To 300: "] .. FG.FormatMoneyShort(total)
            else text = "|cff888888No price data yet|r" end
            P.costs[c.key] = { text = text }
            c.cost:SetText(text)
            C_Timer.After((fromCache or FG.IsGatherKey(c.key) and false) and 0.01 or 0.35, Next)
        end
        C_Timer.After(0.05, Next)
    end
    return O
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
M.AddPage("professions", "Professions", M.ICON.gather, function(p)
    local head = M.Heading(p, L["Professions"], L["Every profession and its cheapest route to 300. Pick one to see the steps."])
    P.head = head
    local over = CreateFrame("Frame", nil, p); over:SetAllPoints(p)
    local route = CreateFrame("Frame", nil, p); route:SetAllPoints(p); route:Hide()
    local gather = CreateFrame("Frame", nil, p); gather:SetAllPoints(p); gather:Hide()
    P.over, P.route, P.gather = over, route, gather
    P.O = BuildOverview(over)
    P.R = BuildRoute(route)
    P.G = BuildGather(gather)
    -- the heading belongs to the overview only
    local function Titles(show)
        head:SetShown(show)
        if head.subFs then head.subFs:SetShown(show) end
    end

    function P.ShowOverview()
        P.st = nil
        route:Hide(); gather:Hide(); over:Show()
        Titles(true)
        P.O.Refresh()
    end
    function P.ShowRoute(key)
        local mine = P.Rank(key)
        local from = (mine and mine < 300) and mine or 1
        if FG.IsGatherKey(key) then
            P.st = { key = key, from = from, to = 300, sel = nil, gather = true }
            over:Hide(); route:Hide(); gather:Show()
            Titles(false)
            P.G.Update()
            return
        end
        gather:Hide()
        P.st = { key = key, from = from, to = 300, sel = nil, whole = false }
        P.matOffset = 0
        over:Hide(); route:Show()
        Titles(false)
        if C_Item and C_Item.RequestLoadItemDataByID then
            for _, rec in ipairs(FG:LevelRecipes(key)) do
                for _, g in ipairs(rec.reagents) do pcall(C_Item.RequestLoadItemDataByID, g[1]) end
            end
        end
        P.R.Update()
    end

    local obj = {}
    function obj:Refresh()
        if (GetTime() - (P.costsAt or 0)) > 60 then P.costs, P.costsAt = {}, GetTime() end   -- prices may have changed
        if P.st then (P.st.gather and P.G or P.R).Update() else P.ShowOverview() end
    end
    P.obj = obj
    return obj
end, 2)

-- A while after login the costs of the overview cards are worked out in the background, one profession every few seconds (out of
-- combat), so that the first time the window opens they are already there.
local warm = CreateFrame("Frame")
warm:RegisterEvent("PLAYER_ENTERING_WORLD")
warm:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(30, function()
        local keys = {}
        for _, pr in ipairs(D.levelingProfs or {}) do
            if pr[1] ~= "mining" then keys[#keys + 1] = pr[1] end
        end
        local function Step()
            local key = table.remove(keys, 1)
            if not key then return end
            if InCombatLockdown and InCombatLockdown() then
                table.insert(keys, 1, key)
            elseif FG.db then
                local rank = FG:LevelProfessionRank(key)
                pcall(PlanTotal, key, rank and rank < 300 and rank or 1)
            end
            C_Timer.After(4, Step)
        end
        Step()
    end)
end)

-- changes in the bags or item names refresh the route view
local ev = CreateFrame("Frame")
for _, name in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }) do pcall(ev.RegisterEvent, ev, name) end
local pending
local function UpdateSoon()
    if pending or not (P.st and ((P.st.gather and P.gather) or P.route):IsVisible()) then return end
    pending = true
    C_Timer.After(0.4, function()
        pending = false
        if P.st and ((P.st.gather and P.gather) or P.route):IsVisible() then (P.st.gather and P.G or P.R).Update(true) end
    end)
end
ev:SetScript("OnEvent", UpdateSoon)
if FG.OnWayListen then FG:OnWayListen(UpdateSoon) end                 -- (an Auction House purchase, or its mail collected)

-- the banner can stop the route (its X button, its menu): the Follow button follows
for _, fn in ipairs({ "RouteStart", "RouteStop" }) do
    local orig = FG[fn]
    if orig then
        FG[fn] = function(...)
            local r = orig(...)
            if P.st and not P.st.gather and P.route and P.route:IsVisible() and P.R then P.R.UpdateHeader() end
            if P.st and P.st.gather and P.gather and P.gather:IsVisible() and P.G then P.G.UpdateHeader() end
            return r
        end
    end
end

-- the route banner's "open the planner" lands here
function M.OpenRoute(prof)
    local f = M.Ensure()
    if not f:IsShown() then M.Place(); f:Show() end
    M.Show("professions")
    if prof and P.ShowRoute then P.ShowRoute(prof) end
end
function FG:OpenProfessionPlanner(prof) return M.OpenRoute(prof) end
