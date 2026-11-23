-- Capitalism!: the route banner. A small movable banner that follows a profession route from the Professions tab and says what to
-- do next: get a missing tool, learn the recipe (with a map waypoint to the trainer), buy materials, craft. It is built from the
-- same plan the Professions tab shows, made again from your current skill every time something changes, so it never goes stale.
local ADDON, FG = ...
local D = FG.Data

local banner
local taskIndex = 1

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

---------------------------------------------------------------------------
-- Trainer for a recipe
---------------------------------------------------------------------------
-- the nearest trainer (with known coordinates) that can teach a profession recipe learned at `learnedAt`
function FG:TrainerFor(profName, learnedAt)
    local ranks = D.training and D.training[profName]
    if not ranks then return nil end
    local pick
    for _, rk in ipairs(ranks) do
        if rk[2] <= math.max(learnedAt or 1, 1) then pick = rk end
    end
    pick = pick or ranks[1]
    local fac = self:PlayerFaction()
    local here = self.ContinentOf and self.ContinentOf(self.PlayerMapID and self.PlayerMapID())
    local best, bestSpot, bestSame
    for _, t in ipairs(pick[6]) do
        local react = (fac == 2) and t[5] or t[4]
        if fac == nil or react >= 0 then
            local spots = self:NPCSpots(t[1])
            local sp = spots[1]
            if sp then
                local same = (self.ContinentOf and self.ContinentOf(sp.mapID) == here) and true or false
                if not best or (same and not bestSame) then best, bestSpot, bestSame = t, sp, same end
            end
        end
    end
    return best and { id = best[1], name = best[2] } or nil
end

---------------------------------------------------------------------------
-- The tasks of the current step
---------------------------------------------------------------------------
function FG:RouteTasks()
    local r = self.db and self.db.route
    if not r then return nil end
    local rank = self:LevelProfessionRank(r.prof)
    if not rank then return nil, r end
    if rank >= r.to then return {}, r, rank end
    local plan = self:LevelPlan(r.prof, rank, r.to, { vendor = r.vendor, drops = r.drops, ah = r.ah })
    local step
    for _, st in ipairs(plan.steps) do
        if not st.gap then step = st break end
    end
    if not step then return {}, r, rank, plan end
    local rec = step.rec
    local tasks = {}
    for _, t in ipairs(step.tools or {}) do
        local name = (t.id and self:ItemName(t.id)) or t.name or "a tool"
        tasks[#tasks + 1] = { kind = "tool", text = "Get " .. name .. (t.price and (" (about " .. self.FormatMoney(t.price) .. ")") or ""),
            go = t.id and function()
                if FG.ahOpen then FG:PurchaseItem(t.id, 1) else FG:Print("Open the Auction House to buy " .. name .. ".") end
            end or nil }
    end
    if (step.fee or 0) > 0 then
        local prof = nil
        for _, p in ipairs(D.levelingProfs or {}) do if p[1] == r.prof then prof = p[2] end end
        local trainer = rec.src == 1 and prof and self:TrainerFor(prof, rec.L) or nil
        if trainer then
            tasks[#tasks + 1] = { kind = "learn", text = "Learn " .. rec.name .. " from " .. trainer.name .. " (" .. self.FormatMoney(step.fee) .. ")",
                go = function() if not FG:ShowNPC(trainer.id, trainer.name) then FG:Print("No map position for " .. trainer.name .. " yet.") end end }
        else
            tasks[#tasks + 1] = { kind = "learn", text = "Learn " .. rec.name .. (rec.src == 2 and " (buy the pattern from a vendor)" or ""), go = nil }
        end
    end
    local short = {}
    for _, m in ipairs(self:LevelMaterials(plan, step)) do
        local buy = math.max(m.qty - ItemCount(m.id), 0)
        if buy > 0 then short[#short + 1] = { id = m.id, buy = buy } end
    end
    if #short > 0 then
        table.sort(short, function(a, b) return a.buy > b.buy end)
        local first = short[1]
        local text = ("Buy %d %s"):format(first.buy, self:ItemName(first.id) or "?")
        if #short > 1 then text = text .. (" and %d more"):format(#short - 1) end
        tasks[#tasks + 1] = { kind = "buy", text = text, go = function()
            if FG.ahOpen then FG:PurchaseItem(first.id, first.buy) else FG:Print("Open the Auction House to buy the materials.") end
        end }
    end
    tasks[#tasks + 1] = { kind = "craft", text = ("Craft %d %s (skill %d to %d)"):format(step.crafts, rec.name, step.s0, step.s1), go = nil }
    return tasks, r, rank, plan, step
end

---------------------------------------------------------------------------
-- The banner
---------------------------------------------------------------------------
local ICON = {
    tool = "Interface\\Icons\\INV_Hammer_20", learn = "Interface\\Icons\\INV_Misc_Book_09",
    buy = "Interface\\Icons\\INV_Misc_Coin_01", craft = "Interface\\Icons\\Trade_BlackSmithing",
}

local function Build()
    if banner then return banner end
    local f = CreateFrame("Frame", "CapitalismRouteBanner", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(400, 62)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.05, 0.05, 0.1, 0.92)
    f:SetBackdropBorderColor(0.8, 0.62, 0.15, 1)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, rp, x, y = s:GetPoint()
        if FG.db then FG.db.bannerPos = { p, rp, x, y } end
    end)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("LEFT", 10, 0)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 0)
    f.title:SetPoint("RIGHT", f, "RIGHT", -110, 0)
    f.title:SetJustifyH("LEFT")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.text:SetPoint("RIGHT", f, "RIGHT", -110, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(true)

    local function Btn(label, w, x)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(w, 20)
        b:SetPoint("TOPRIGHT", f, "TOPRIGHT", x, -8)
        b:SetText(label)
        return b
    end
    f.go = Btn("Go", 44, -26)
    f.go:SetScript("OnClick", function()
        local t = f.tasks and f.tasks[taskIndex]
        if t and t.go then t.go() end
    end)
    f.prev = Btn("<", 22, -76)
    f.prev:SetScript("OnClick", function() taskIndex = math.max(1, taskIndex - 1); FG:BannerRender() end)
    f.next = Btn(">", 22, -52)
    f.next:SetScript("OnClick", function() taskIndex = math.min(#(f.tasks or {}), taskIndex + 1); FG:BannerRender() end)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetSize(22, 22)
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 1, 1)
    f.close:SetScript("OnClick", function() FG:RouteStop() end)
    f.close:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Stop following this route", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    f.close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:Hide()
    banner = f
    return f
end

function FG:BannerRender()
    local f = Build()
    local tasks, r, rank, plan, step = self:RouteTasks()
    if not r then f:Hide() return end
    f.tasks = tasks or {}
    local prof = r.prof
    for _, p in ipairs(D.levelingProfs or {}) do if p[1] == r.prof then prof = p[2] end end
    if not tasks then
        f.title:SetText(prof)
        f.text:SetText("|cffff8040This character does not have " .. prof .. ".|r")
        f.icon:SetTexture(ICON.craft)
        f.go:Hide(); f.prev:Hide(); f.next:Hide()
        f:Show()
        return
    end
    if #tasks == 0 then
        f.title:SetText(prof .. " " .. (rank or "?") .. "/" .. r.to)
        f.text:SetText("|cff40e040Route finished. Nice work!|r")
        f.icon:SetTexture(ICON.craft)
        f.go:Hide(); f.prev:Hide(); f.next:Hide()
        f:Show()
        return
    end
    taskIndex = math.min(math.max(taskIndex, 1), #tasks)
    local t = tasks[taskIndex]
    f.title:SetText(("%s  %d to %d   |cff999999step %d of %d|r"):format(prof, rank or 0, r.to, taskIndex, #tasks))
    f.text:SetText(t.text)
    f.icon:SetTexture(ICON[t.kind] or ICON.craft)
    f.go:SetShown(t.go ~= nil)
    f.prev:SetShown(#tasks > 1)
    f.next:SetShown(#tasks > 1)
    f.prev:SetEnabled(taskIndex > 1)
    f.next:SetEnabled(taskIndex < #tasks)
    f:Show()
end

local pending
function FG:BannerRefresh()
    if not (self.db and self.db.route) or pending then return end
    pending = true
    C_Timer.After(0.8, function()
        pending = false
        if FG.db and FG.db.route then
            local ok, err = pcall(FG.BannerRender, FG)
            if not ok then FG.db.routeError = tostring(err) end
        end
    end)
end

function FG:RouteStart(prof, to, opts, silent)
    opts = opts or {}
    self.db.route = { prof = prof, to = math.min(300, to or 300), vendor = opts.vendor, drops = opts.drops, ah = opts.ah }
    taskIndex = 1
    local f = Build()
    if self.db.bannerPos then
        local p = self.db.bannerPos
        f:ClearAllPoints()
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    elseif not f:GetPoint() then
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    self:BannerRender()
    if not silent then self:Print("Following the route: the banner shows what to do next. Drag it where you like.") end
end

function FG:RouteStop()
    if self.db then self.db.route = nil end
    if banner then banner:Hide() end
end

function FG:RouteActive(prof)
    local r = self.db and self.db.route
    return r and (prof == nil or r.prof == prof) and true or false
end

local ev = CreateFrame("Frame")
for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_SHOW",
                        "AUCTION_HOUSE_CLOSED", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do
    pcall(ev.RegisterEvent, ev, name)
end
ev:SetScript("OnEvent", function(_, event)
    if not (FG.db and FG.db.route) then return end
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(3, function() if FG.db.route then FG:RouteStart(FG.db.route.prof, FG.db.route.to, FG.db.route, true) end end)
        return
    end
    FG:BannerRefresh()
end)
