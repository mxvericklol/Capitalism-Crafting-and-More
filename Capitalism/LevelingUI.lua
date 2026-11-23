-- Capitalism!: Professions tab (side tab): the leveling planner window.
local ADDON, FG = ...
local D = FG.Data

local GRAY = "|cff9a9a9a"
local GOLD = "|cffffd100"
local ROWS, ROW_H = 13, 22
local MAT_ROWS = 5
local PANEL_X, PANEL_W = 288, 354

local COLOR_TEXT = { orange = "|cffff8a30", yellow = "|cffffe040", green = "|cff40e040", gray = "|cff9a9a9a" }

local function Money(c)
    if c == nil then return GRAY .. "?|r" end
    return FG.FormatMoney(math.floor(c + 0.5))
end

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    if GetItemCount then
        local ok, n = pcall(GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

local function ProfName(key)
    for _, p in ipairs(D.levelingProfs or {}) do
        if p[1] == key then return p[2] end
    end
    return key
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local function State()
    FG.levelState = FG.levelState or { vendor = false, drops = false, all = false, whole = false, ah = false }
    return FG.levelState
end

function FG:LevelCompute()
    local st = State()
    local key = st.key
    if not key then return nil end
    local from, to = st.from or 1, st.to or 300
    if st.all then from, to = 1, 300 end
    local plan = self:LevelPlan(key, from, to, { vendor = st.vendor, drops = st.drops, ah = st.ah })
    self.levelPlan = plan
    -- keep the selection on a real step
    local sel = st.sel
    if not (sel and plan.steps[sel] and not plan.steps[sel].gap) then
        st.sel = nil
        for i, step in ipairs(plan.steps) do
            if not step.gap then st.sel = i; break end
        end
    end
    return plan
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------
function FG:LevelUpdateList()
    local U = self.levelUI
    if not U then return end
    local plan = self.levelPlan
    local steps = plan and plan.steps or {}
    FauxScrollFrame_Update(self.levelScroll, #steps, ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(self.levelScroll)
    local st = State()
    for i, row in ipairs(self.levelRows) do
        local step = steps[offset + i]
        if step then
            row.index = offset + i
            row.step = step
            if step.gap then
                row.range:SetText(string.format("%d-%d", step.s0, step.s1))
                row.name:SetText(GRAY .. "no priced recipe (scan the AH)|r")
                row.count:SetText("")
                row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            else
                local rec = step.rec
                row.range:SetText(string.format("%d-%d", step.s0, step.s1))
                local first, last = COLOR_TEXT[step.color0], COLOR_TEXT[step.color1]
                row.name:SetText((first or "") .. rec.name .. "|r")
                row.count:SetText(GRAY .. "x" .. step.crafts .. (step.partial and "*" or "") .. "|r")
                local icon = (rec.product and rec.product > 0) and self:ItemIcon(rec.product)
                    or self:ItemIcon(rec.reagents[1] and rec.reagents[1][1] or 0)
                row.icon:SetTexture(icon)
            end
            row.sel:SetShown(st.sel == offset + i)
            row:Show()
        else
            row.step = nil
            row:Hide()
        end
    end
    if #steps == 0 then
        local from = plan and plan.from or 1
        local to = plan and plan.to or 300
        U.noHint:SetText("")
        if from >= 300 then
            U.noSteps:SetText("You're already level 300. Congrats!")
            U.noHint:SetText('Select "Show all levels" to view the path anyway.')
        elseif from >= to then
            U.noSteps:SetText("Set the second number higher than the first.")
        else
            U.noSteps:SetText("No recipes found for this range.")
        end
    end
    U.noSteps:SetShown(#steps == 0)
    U.noHint:SetShown(#steps == 0)
end

local function MatLines(self)
    local plan = self.levelPlan
    local st = State()
    if not plan then return {} end
    local step = (not st.whole) and plan.steps[st.sel] or nil
    if not st.whole and not step then return {} end
    local mats = self:LevelMaterials(plan, step)
    local out = {}
    for _, m in ipairs(mats) do
        local have = ItemCount(m.id)
        local buy = math.max(m.qty - have, 0)
        local price, tag = self:ReagentPrice(m.id)
        out[#out + 1] = { id = m.id, need = m.qty, have = have, buy = buy, price = price, tag = tag,
                          total = price and price * buy or nil }
    end
    table.sort(out, function(a, b) return (a.total or 0) > (b.total or 0) end)
    return out
end

function FG:LevelUpdatePanel()
    local U = self.levelUI
    if not U then return end
    local plan = self.levelPlan
    local st = State()
    local step = plan and plan.steps[st.sel]

    -- headline numbers
    if plan then
        local text = string.format("%s %d-%d  |  ~%d crafts (%s)  |  %s",
            ProfName(st.key), plan.from, plan.to, plan.crafts, FG.FormatDuration(plan.seconds or 0), Money(plan.total))
        if #plan.gaps > 0 then text = text .. "  |cffff8040(" .. #plan.gaps .. " gaps)|r" end
        U.summary:SetText(text)
    end

    if st.whole then
        U.title:SetText("Whole path")
        U.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
        U.info:SetText(GRAY .. "Every material, skill " .. (plan and plan.from or 1) .. "-" .. (plan and plan.to or 300) .. "|r")
        U.chance:SetText("")
        U.time:SetText(plan and ("Crafting time: about " .. FG.FormatDuration(plan.seconds or 0)) or "")
        U.tools:SetText((plan and (plan.toolCost or 0) > 0) and ("Tools to buy: " .. Money(plan.toolCost)) or "")
    elseif step and not step.gap then
        local rec = step.rec
        U.title:SetText(rec.name)
        local icon = (rec.product and rec.product > 0) and self:ItemIcon(rec.product)
            or self:ItemIcon(rec.reagents[1] and rec.reagents[1][1] or 0)
        U.icon:SetTexture(icon)
        U.info:SetText(string.format("%sOrange to %d|r  %sYellow to %d|r  %sGreen to %d|r",
            COLOR_TEXT.orange, rec.Y - 1, COLOR_TEXT.yellow, rec.G - 1, COLOR_TEXT.green, rec.Z - 1))
        -- (the skill-up chance of a step is in its tooltip in the list; the colour thresholds are on the line above)
        U.chance:SetText(string.format("Skill %d-%d: |cffffffff%d crafts|r", step.s0, step.s1, step.crafts))
        local learn = (step.fee and step.fee > 0) and ("   |cffffd100Learn: " .. (step.feeEst and "~" or "") .. Money(step.fee) .. "|r") or ""
        U.time:SetText("Crafting time: about " .. FG.FormatDuration(step.seconds or 0) .. learn)
        local need = {}
        for _, t in ipairs(rec.toolList or {}) do
            need[#need + 1] = (t.id and FG:ItemName(t.id)) or t.name or "?"
        end
        if #need == 0 then
            U.tools:SetText("")
        else
            local missing = (step.tools and #step.tools > 0) and (" |cffff8040(to buy: " .. Money(step.toolCost or 0) .. ")|r") or " |cff40e040(you have it)|r"
            U.tools:SetText("Needs: " .. table.concat(need, ", ") .. missing)
        end
    else
        U.title:SetText("Nothing selected")
        U.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        U.info:SetText("")
        U.chance:SetText(GRAY .. "Pick a step on the left.|r")
        U.time:SetText("")
        U.tools:SetText("")
    end

    local lines = MatLines(self)
    local off = math.min(self.levelMOffset or 0, math.max(0, #lines - MAT_ROWS))
    self.levelMOffset = off
    local totalBuy, total = 0, 0
    for _, l in ipairs(lines) do
        if l.price then total = total + l.price * l.need; totalBuy = totalBuy + (l.total or 0) end
    end
    for i, row in ipairs(U.mats) do
        local l = lines[off + i]
        if l then
            row.line = l
            row.icon:SetTexture(self:ItemIcon(l.id))
            row.name:SetText(self:ColoredItemName(l.id))
            row.need:SetText(tostring(l.need))
            row.have:SetText((l.have >= l.need and "|cff33ff33" or "|cffffffff") .. l.have .. "|r")
            row.cost:SetText(l.total and Money(l.total) or (GRAY .. "?|r"))
            if l.buy > 0 then row.btn:Enable() else row.btn:Disable() end
            row:Show()
        else
            row.line = nil
            row:Hide()
        end
    end
    U.more:SetText(#lines > MAT_ROWS and (GRAY .. "scroll with the mouse wheel for more|r") or "")
    U.totals:SetText("Materials: " .. Money(totalBuy))
    -- what the items already in the bags cover (at the market price): not part of "Materials" any more
    local owned = 0
    for _, l in ipairs(lines) do
        if l.price then owned = owned + math.min(l.have, l.need) * l.price end
    end
    U.subt:SetText("Cost subtracted from items you already have: " .. Money(owned))
    -- what the crafted items sell for, and the cost once they are sold
    local vendorV, ahV, matCost
    if st.whole then
        vendorV, ahV, matCost = plan and plan.vendorValue or 0, plan and plan.ahValue or 0, plan and plan.total or 0
    elseif step and not step.gap then
        vendorV, ahV, matCost = step.vendorValue or 0, step.ahValue or 0, step.cost
    end
    local function After(cost, back)
        local net = cost - back
        -- one colour for the whole amount: red with a minus when the path loses money, green with a plus when it gains
        local function Plain(c)
            c = math.floor(math.abs(c) + 0.5)
            local gold, silver, copper = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
            local out = ""
            if gold > 0 then out = out .. gold .. "g " end
            if gold > 0 or silver > 0 then out = out .. silver .. "s " end
            return out .. copper .. "c"
        end
        if net > 0 then return "|cffff4040-" .. Plain(net) .. "|r" end
        return "|cff40e040+" .. Plain(net) .. "|r"
    end
    local feeV = (st.whole and plan and plan.fees) or (step and step.fee) or 0
    if matCost then
        U.sellV:SetText("Total Cost to Vendor: " .. After(totalBuy + feeV, vendorV))
        U.sellA:SetText("Total Cost to AH: " .. After(totalBuy + feeV, ahV))
    else
        U.sellV:SetText("")
        U.sellA:SetText("")
    end
    U.btnStep:SetText(st.whole and "Whole path" or "This step")
    U.modeBtn:SetText(st.whole and "Show one step" or "Show whole path")
    if step and not step.gap then U.addStep:Enable() else U.addStep:Disable() end
    if plan and #plan.steps > 0 then U.addAll:Enable() else U.addAll:Disable() end
end

function FG:LevelUpdate()
    local U = self.levelUI
    if not U or not self.levelFrame or not self.levelFrame:IsShown() then return end
    self:LevelCompute()
    self:LevelUpdateList()
    self:LevelUpdatePanel()
    local st = State()
    if not U.from:HasFocus() then U.from:SetText(tostring(st.from or 1)) end
    if not U.to:HasFocus() then U.to:SetText(tostring(st.to or 300)) end
    U.vendor:SetChecked(st.vendor)
    U.drops:SetChecked(st.drops)
    U.all:SetChecked(st.all)
    U.follow:SetText(FG:RouteActive(st.key) and "Stop" or "Follow")
    U.ah:SetChecked(st.ah)
end

function FG:LevelShow(v)
    if not self.levelFrame then return end
    local st = State()
    if st.key ~= v.prof then
        st.key = v.prof
        local mine = self:LevelProfessionRank(v.prof)
        st.from = mine or 1
        st.to = 300
        st.sel = nil
        st.whole = false
        self.levelMOffset = 0
        if self.levelScroll then FauxScrollFrame_SetOffset(self.levelScroll, 0) end
    end
    self.levelFrame:Show()
    -- make the client load the item names we are about to show
    if C_Item and C_Item.RequestLoadItemDataByID then
        for _, rec in ipairs(self:LevelRecipes(v.prof)) do
            for _, g in ipairs(rec.reagents) do pcall(C_Item.RequestLoadItemDataByID, g[1]) end
        end
    end
    self:LevelUpdate()
end

function FG:LevelHide()
    if self.levelFrame then self.levelFrame:Hide() end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
function FG:BuildLevelUI(f)
    if self.levelFrame then return end
    local fr = CreateFrame("Frame", nil, f)
    fr:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    fr:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    fr:Hide()
    self.levelFrame = fr
    local U = {}
    self.levelUI = U

    local left = FG.CreatePanel(fr, 13, 258, 0.04, 0.07, 0.12)
    local right = FG.CreatePanel(fr, PANEL_X - 12, 648 - (PANEL_X - 12), 0.11, 0.07, 0.03)
    local c = CreateFrame("Frame", nil, fr)
    c:SetAllPoints(fr)
    c:SetFrameLevel(math.max(left:GetFrameLevel(), right:GetFrameLevel()) + 5)

    ---------------------------------------------------------------- left: controls
    local function Label(text, x, y)
        local fs = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", c, "TOPLEFT", x, y)
        fs:SetText(text)
        return fs
    end
    local function NumBox(name, x, y, key)
        local eb = CreateFrame("EditBox", name, c, "InputBoxTemplate")
        eb:SetSize(38, 20)
        eb:SetPoint("TOPLEFT", c, "TOPLEFT", x, y)
        eb:SetAutoFocus(false)
        eb:SetNumeric(true)
        eb:SetMaxLetters(3)
        eb:SetJustifyH("CENTER")
        eb:SetScript("OnEnterPressed", function(s)
            local n = tonumber(s:GetText())
            local st = State()
            if n then st[key] = math.max(1, math.min(300, n)) end
            if st.from and st.to and st.from > st.to then st.from, st.to = st.to, st.from end
            st.all = false
            st.sel = nil
            s:ClearFocus()
            FG:LevelUpdate()
        end)
        eb:SetScript("OnEscapePressed", function(s) s:ClearFocus(); FG:LevelUpdate() end)
        return eb
    end
    Label("Skill", 26, -80)
    U.from = NumBox("CapitalismLevelFrom", 58, -76, "from")
    Label("to", 101, -80)
    U.to = NumBox("CapitalismLevelTo", 120, -76, "to")
    -- Follow: shows the route banner (Banner.lua) for this profession, built from the plan in this tab
    U.follow = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    U.follow:SetSize(66, 20)
    U.follow:SetPoint("TOPLEFT", c, "TOPLEFT", 176, -76)
    U.follow:SetScript("OnClick", function()
        local st = State()
        if FG:RouteActive(st.key) then
            FG:RouteStop()
        else
            local plan = FG.levelPlan
            FG:RouteStart(st.key, plan and plan.to or st.to or 300, { vendor = st.vendor, drops = st.drops, ah = st.ah })
        end
        FG:LevelUpdate()
    end)
    U.follow:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Follow this route", 1, 0.82, 0)
        GameTooltip:AddLine("Shows a small banner that tells you what to do next: get a tool, learn the recipe (with a map waypoint to the trainer), buy materials and craft. It updates as your skill and bags change.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    U.follow:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local function Check(name, x, y, text, key, tip)
        local cb = CreateFrame("CheckButton", name, c, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", c, "TOPLEFT", x, y)
        local t = _G[name .. "Text"]
        t:SetText(text)
        t:SetFontObject(GameFontHighlightSmall)
        cb:SetScript("OnClick", function(s)
            local st = State()
            st[key] = s:GetChecked() and true or false
            st.sel = nil
            FG:LevelUpdate()
        end)
        cb:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return cb
    end
    U.vendor = Check("CapitalismLevelVendor", 22, -100, "Vendor recipes", "vendor",
        "Also use recipes whose pattern is sold by a vendor (you must buy and learn them). Trainer recipes are always used.")
    U.drops = Check("CapitalismLevelDrops", 134, -100, "Drop recipes", "drops",
        "Also use recipes that drop or come from quests. Only tick this if you already know them.")

    U.all = Check("CapitalismLevelAll", 22, -124, "Show all levels", "all",
        "Show the best path for every level from 1 to 300 instead of starting at your current skill.")
    U.ah = Check("CapitalismLevelAH", 134, -124, "Auction Sell", "ah",
        "Also value what you craft at its Auction House price when choosing recipes. Only as many units as the market takes in about a week (from your own scans) count at that price, the rest at the vendor price, and thinly stocked or spiking prices are ignored. The result is compared with the normal route and never costs more after selling.")

    ---------------------------------------------------------------- left: steps list
    local hdr = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hdr:SetPoint("TOPLEFT", c, "TOPLEFT", 24, -148)
    hdr:SetText("Skill          Craft")
    local scroll = CreateFrame("ScrollFrame", "CapitalismLevelScroll", c, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", c, "TOPLEFT", 18, -162)
    scroll:SetSize(222, ROWS * ROW_H)
    scroll:SetScript("OnVerticalScroll", function(s, offset)
        FauxScrollFrame_OnVerticalScroll(s, offset, ROW_H, function() FG:LevelUpdateList() end)
    end)
    self.levelScroll = scroll
    fr:EnableMouseWheel(true)
    fr:SetScript("OnMouseWheel", function(_, delta)
        local bar = _G["CapitalismLevelScrollScrollBar"]
        if bar then bar:SetValue(bar:GetValue() - delta * ROW_H * 3) end
    end)
    self.levelRows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, c)
        row:SetSize(220, ROW_H)
        row:SetPoint("TOPLEFT", c, "TOPLEFT", 18, -162 - (i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(1, 0.82, 0, 0.2)
        row.sel:Hide()
        row.range = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.range:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.range:SetWidth(58)
        row.range:SetJustifyH("LEFT")
        row.range:SetWordWrap(false)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 62, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 82, 0)
        row.name:SetWidth(100)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.count:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.count:SetWidth(34)
        row.count:SetJustifyH("RIGHT")
        row:SetScript("OnClick", function(s)
            if s.step and not s.step.gap then
                local st = State()
                st.sel = s.index
                st.whole = false
                FG.levelMOffset = 0
                FG:LevelUpdateList()
                FG:LevelUpdatePanel()
            end
        end)
        row:SetScript("OnEnter", function(s)
            local step = s.step
            if not step or step.gap then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(step.rec.name, 1, 1, 1)
            GameTooltip:AddLine(string.format("Skill %d to %d, about %d crafts", step.s0, step.s1, step.crafts), 0.8, 0.8, 0.8)
            GameTooltip:AddDoubleLine("Expected cost:", Money(step.cost))
            GameTooltip:AddDoubleLine("Crafting time:", "about " .. FG.FormatDuration(step.seconds or 0))
            if step.ahUnit and (step.ahUnits or 0) > 0 then
                GameTooltip:AddLine(string.format("Auction House value counts about %d of the %d items made (what the market takes); the rest is valued at the vendor price.",
                    math.floor(step.ahUnits + 0.5), math.floor(step.crafts * (step.rec.yield or 1) + 0.5)), 0.7, 0.7, 0.7, true)
            end
            if step.rec.toolList and #step.rec.toolList > 0 then
                local names = {}
                for _, t in ipairs(step.rec.toolList) do names[#names + 1] = (t.id and FG:ItemName(t.id)) or t.name or "?" end
                GameTooltip:AddLine("Needs: " .. table.concat(names, ", "), 1, 0.82, 0)
            end
            GameTooltip:AddLine(string.format("Chance of a skill-up: %d%% at the start, %d%% at the end",
                math.floor(step.chance0 * 100 + 0.5), math.floor(step.chance1 * 100 + 0.5)), 0.7, 0.7, 0.7, true)
            if step.partial then
                GameTooltip:AddLine("*Some materials have no known price, so the cost is a lower bound. Scan the Auction House.", 1, 0.5, 0.25, true)
            end
            if step.chance0 < 1 then
                GameTooltip:AddLine("Includes yellow/green crafts: no orange recipe is cheaper here.", 1, 0.9, 0.4, true)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.levelRows[i] = row
    end
    U.noSteps = c:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    U.noSteps:SetPoint("TOPLEFT", c, "TOPLEFT", 26, -196)
    U.noSteps:SetWidth(210)
    U.noSteps:SetJustifyH("LEFT")
    U.noSteps:SetText("")
    U.noHint = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    U.noHint:SetPoint("TOPLEFT", U.noSteps, "BOTTOMLEFT", 0, -6)
    U.noHint:SetWidth(210)
    U.noHint:SetJustifyH("LEFT")
    U.noHint:Hide()
    U.noSteps:Hide()

    ---------------------------------------------------------------- right
    U.summary = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.summary:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -76)
    U.summary:SetWidth(PANEL_W)
    U.summary:SetJustifyH("LEFT")
    U.summary:SetWordWrap(false)

    U.icon = c:CreateTexture(nil, "ARTWORK")
    U.icon:SetSize(32, 32)
    U.icon:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -98)
    U.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    U.title:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X + 40, -98)
    U.title:SetWidth(PANEL_W - 40)
    U.title:SetJustifyH("LEFT")
    U.title:SetWordWrap(false)
    U.info = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.info:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X + 40, -118)
    U.info:SetWidth(PANEL_W - 40)
    U.info:SetJustifyH("LEFT")
    U.info:SetWordWrap(false)
    U.chance = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.chance:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -140)
    U.chance:SetWidth(PANEL_W)
    U.chance:SetJustifyH("LEFT")
    U.chance:SetWordWrap(false)

    -- one line of tips under the skill line: crafting time and the tools the recipe needs
    U.time = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.time:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -176)
    U.time:SetWidth(PANEL_W)
    U.time:SetJustifyH("LEFT")
    U.time:SetWordWrap(false)

    U.tools = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.tools:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -190)
    U.tools:SetWidth(PANEL_W)
    U.tools:SetJustifyH("LEFT")
    U.tools:SetWordWrap(false)

    U.modeBtn = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    U.modeBtn:SetSize(130, 20)
    U.modeBtn:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X + PANEL_W - 130, -158)
    U.modeBtn:SetScript("OnClick", function()
        local st = State()
        st.whole = not st.whole
        FG.levelMOffset = 0
        FG:LevelUpdatePanel()
    end)
    U.btnStep = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    U.btnStep:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -161)
    U.btnStep:SetText("This step")

    local function Header(text, x, w, just)
        local fs = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X + x, -212)
        fs:SetWidth(w)
        fs:SetJustifyH(just or "LEFT")
        fs:SetText(text)
    end
    Header("Materials", 22, 104)
    Header("Need", 128, 34, "CENTER")
    Header("Have", 164, 34, "CENTER")
    Header("Cost", 200, 86, "RIGHT")

    U.mats = {}
    for i = 1, MAT_ROWS do
        local row = CreateFrame("Frame", nil, c)
        row:SetSize(PANEL_W, 22)
        row:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -228 - (i - 1) * 22)
        row:EnableMouse(true)
        row:EnableMouseWheel(true)
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.05 or 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(104)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.need = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.need:SetPoint("LEFT", row, "LEFT", 128, 0)
        row.need:SetWidth(34)
        row.need:SetJustifyH("CENTER")
        row.have = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.have:SetPoint("LEFT", row, "LEFT", 164, 0)
        row.have:SetWidth(34)
        row.have:SetJustifyH("CENTER")
        row.cost = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.cost:SetPoint("LEFT", row, "LEFT", 200, 0)
        row.cost:SetWidth(86)
        row.cost:SetJustifyH("RIGHT")
        row.cost:SetWordWrap(false)
        local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btn:SetSize(62, 20)
        btn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        btn:SetText("Purchase")
        btn:SetScript("OnClick", function()
            local l = row.line
            if l and l.buy > 0 then FG:PurchaseItem(l.id, l.buy) end
        end)
        btn:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_TOP")
            GameTooltip:AddLine("Opens this item in the Auction House with the quantity set. Nothing is bought until you click Buy.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.btn = btn
        row:SetScript("OnMouseWheel", function(_, delta)
            FG.levelMOffset = math.max(0, (FG.levelMOffset or 0) - delta)
            FG:LevelUpdatePanel()
        end)
        row:SetScript("OnEnter", function(s)
            local l = s.line
            if not l then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. l.id)
            if not ok then GameTooltip:AddLine(FG:ItemName(l.id), 1, 1, 1) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Price each:", Money(l.price))
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        U.mats[i] = row
    end
    U.more = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    U.more:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, -228 - MAT_ROWS * 22 - 2)

    local sepY = -228 - MAT_ROWS * 22 - 16
    local sep = c:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(1, 0.82, 0, 0.4)
    sep:SetSize(PANEL_W, 1)
    sep:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, sepY)
    U.totals = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.totals:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, sepY - 6)
    U.totals:SetWidth(PANEL_W)
    U.totals:SetJustifyH("LEFT")

    U.subt = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.subt:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, sepY - 22)
    U.subt:SetWidth(PANEL_W)
    U.subt:SetJustifyH("LEFT")
    U.subt:SetWordWrap(false)

    U.sellV = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.sellV:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, sepY - 38)
    U.sellV:SetWidth(PANEL_W)
    U.sellV:SetJustifyH("LEFT")
    U.sellV:SetWordWrap(false)
    U.sellA = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    U.sellA:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, sepY - 54)
    U.sellA:SetWidth(PANEL_W)
    U.sellA:SetJustifyH("LEFT")
    U.sellA:SetWordWrap(false)

    U.addStep = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    U.addStep:SetSize(150, 22)
    U.addStep:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X, sepY - 76)
    U.addStep:SetText("Add step to queue")
    U.addStep:SetScript("OnClick", function()
        local st = State()
        local plan = FG.levelPlan
        local step = plan and plan.steps[st.sel]
        if step and not step.gap then
            FG:LevelAddToQueue(plan, step)
            FG:Print(("Queued %d x %s. See Calculator > Queue for the combined shopping list."):format(step.crafts, step.rec.name))
        end
    end)
    U.addAll = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    U.addAll:SetSize(180, 22)
    U.addAll:SetPoint("TOPLEFT", c, "TOPLEFT", PANEL_X + PANEL_W - 180, sepY - 76)
    U.addAll:SetText("Add whole path to queue")
    U.addAll:SetScript("OnClick", function()
        local plan = FG.levelPlan
        if plan then
            local n = FG:LevelAddToQueue(plan, nil)
            FG:Print(("Queued %d steps of the %s plan. See Calculator > Queue for the combined shopping list."):format(n, ProfName(State().key)))
        end
    end)

    local ev = CreateFrame("Frame")
    pcall(ev.RegisterEvent, ev, "BAG_UPDATE_DELAYED")
    ev:SetScript("OnEvent", function()
        if FG.levelFrame and FG.levelFrame:IsShown() then FG:LevelUpdatePanel() end
    end)
end
