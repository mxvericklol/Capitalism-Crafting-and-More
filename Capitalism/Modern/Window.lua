-- Capitalism!: the Modern GUI - window, icon rail, pages.
-- Only used when Settings (or the first-run setup) says GUI style = Modern. Classic is always still there: every page that is not built
-- yet, and any page that fails, offers to open the Classic window instead.
local ADDON, FG = ...
local M = FG.M

local W, H, RAIL = 900, 580, 78
M.pages = {}
M.order = {}

-- a page: key, label, icon texture, build(parentFrame) -> page table with optional :Refresh()
function M.AddPage(key, label, icon, build)
    M.pages[key] = { key = key, label = label, icon = icon, build = build }
    M.order[#M.order + 1] = key
end

local function Style() return FG.db and FG.db.uiStyle end

---------------------------------------------------------------------------
-- Opening the Classic window from the Modern one (and back)
---------------------------------------------------------------------------
function M.OpenClassic()
    if M.frame then M.frame:Hide() end
    FG.classicToggle(FG, true)
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
function M.Ensure()
    if M.frame then return M.frame end
    local f = M.Panel(UIParent, "bg", "frame")
    f:SetSize(W, H)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) if not FG.db.lockPos then s:StartMoving() end end)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, rp, x, y = s:GetPoint()
        FG.db.mpos = { p, rp, x, y }
    end)
    f:Hide()
    M.frame = f
    if UISpecialFrames then tinsert(UISpecialFrames, "CapitalismModernFrame") end
    _G["CapitalismModernFrame"] = f

    -- rail
    local rail = M.Panel(f, "rail", "rail")
    rail:SetPoint("TOPLEFT", 1, -1)
    rail:SetPoint("BOTTOMLEFT", 1, 1)
    rail:SetWidth(RAIL)
    f.rail = rail
    local logo = M.Text(rail, 13, "gold", "CENTER")
    logo:SetPoint("TOP", 0, -14)
    logo:SetText("CAPITALISM!")
    logo:SetFont(M.FONT, 9, "OUTLINE")

    -- content
    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", rail, "TOPRIGHT", 0, 0)
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.content = content

    local close = M.Button(f, "x", 26, 26)
    close:SetPoint("TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetFrameLevel(content:GetFrameLevel() + 10)

    f.railButtons = {}
    local y = -44
    for _, key in ipairs(M.order) do
        local pg = M.pages[key]
        local b = CreateFrame("Button", nil, rail)
        b:SetSize(RAIL - 8, 62)
        b:SetPoint("TOP", rail, "TOP", 0, y)
        b.bar = b:CreateTexture(nil, "OVERLAY")
        b.bar:SetColorTexture(M.RGB("gold"))
        b.bar:SetPoint("TOPLEFT", -4, -6); b.bar:SetPoint("BOTTOMLEFT", -4, 6); b.bar:SetWidth(3)
        b.bar:Hide()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(30, 30)
        b.icon:SetPoint("TOP", 0, -6)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if type(pg.icon) == "string" and pg.icon:find("^atlas:") then b.icon:SetAtlas(pg.icon:sub(7)) b.icon:SetTexCoord(0, 1, 0, 1)
        else b.icon:SetTexture(pg.icon) end
        b.label = M.Text(b, 10, "mute", "CENTER")
        b.label:SetPoint("BOTTOM", 0, 6)
        b.label:SetText(pg.label)
        b:SetScript("OnEnter", function(s) if M.current ~= key then s.label:SetTextColor(M.RGB("text")) end end)
        b:SetScript("OnLeave", function(s) if M.current ~= key then s.label:SetTextColor(M.RGB("mute")) end end)
        b:SetScript("OnClick", function() M.Show(key) end)
        f.railButtons[key] = b
        y = y - 66
    end

    local classic = M.Button(rail, "Classic", RAIL - 16, 22)
    classic:SetPoint("BOTTOM", 0, 10)
    classic.tip = "Open the Classic window (all the detail)."
    classic:SetScript("OnClick", function() M.OpenClassic() end)

    return f
end

local function BuildPage(key)
    local pg = M.pages[key]
    if not pg or pg.frame then return pg end
    local holder = CreateFrame("Frame", nil, M.frame.content)
    holder:SetAllPoints(M.frame.content)
    holder:Hide()
    pg.frame = holder
    local ok, res = pcall(pg.build, holder)
    if ok and type(res) == "table" then pg.obj = res
    else
        pg.failed = true
        local t = M.Text(holder, 14, "red", "CENTER")
        t:SetPoint("CENTER", 0, 20)
        t:SetText("This page could not be built.")
        local b = M.Button(holder, "Open the Classic window", 200, 28, true)
        b:SetPoint("CENTER", 0, -16)
        b:SetScript("OnClick", M.OpenClassic)
        if not ok then geterrorhandler()(res) end
    end
    return pg
end

function M.Show(key)
    local f = M.Ensure()
    key = M.pages[key] and key or M.order[1]
    local pg = BuildPage(key)
    for k, p in pairs(M.pages) do
        if p.frame then p.frame:SetShown(k == key) end
        local rb = f.railButtons[k]
        if rb then
            rb.bar:SetShown(k == key)
            rb.label:SetTextColor(M.RGB(k == key and "gold" or "mute"))
            rb.icon:SetVertexColor(k == key and 1 or 0.7, k == key and 1 or 0.7, k == key and 1 or 0.75)
        end
    end
    M.current = key
    if FG.db then FG.db.mpage = key end
    if pg.obj and pg.obj.Refresh then
        local ok, err = pcall(pg.obj.Refresh, pg.obj)
        if not ok then geterrorhandler()(err) end
    end
    return f
end

function M.Place()
    local f = M.Ensure()
    f:ClearAllPoints()
    local p = FG.db.mpos
    if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("CENTER", UIParent, "CENTER", 0, 20) end
    f:SetScale(FG.db.scale or 1)
end

function M.Toggle(anywhere)
    if not FG.ahOpen and not anywhere then
        FG:Print("Open the Auction House to use Capitalism!, or type /cap to open it anywhere.")
        return
    end
    local f = M.Ensure()
    if f:IsShown() then f:Hide() return end
    FG.standalone = not FG.ahOpen
    M.Place()
    f:Show()
    M.Show(FG.db.mpage)
end

---------------------------------------------------------------------------
-- Dispatch: the Classic entry points stay as they are; the Modern GUI is used instead when it is the chosen style
---------------------------------------------------------------------------
FG.classicToggle = FG.ToggleUI
function FG:ToggleUI(anywhere)
    if Style() == "modern" then return M.Toggle(anywhere) end
    return FG.classicToggle(self, anywhere)
end

local classicShow, classicClosed = FG.OnAuctionHouseShow, FG.OnAuctionHouseClosed
function FG:OnAuctionHouseShow()
    if Style() ~= "modern" then return classicShow(self) end
    self.ahOpen = true
    self.dataNoticeShown = false
    C_Timer.After(0, function()
        if not FG.ahOpen then return end
        FG:EnsureUI()                                  -- the Classic window is built but kept hidden
        FG:CreateAuctionHouseButton()
        FG:ApplySettings()
        if FG.db.autoShow then M.Place(); M.Ensure():Show(); M.Show(FG.db.mpage) end
        if not FG:HasLiveData() and not FG.dataNoticeShown and FG.db.noDataPopup then
            FG.dataNoticeShown = true
            FG:Print("No price data yet. Open Capitalism! and use Scan Now (or Auctionator's scan) to fill the prices.")
        end
    end)
end

function FG:OnAuctionHouseClosed()
    classicClosed(self)
    if M.frame and not self.standalone then M.frame:Hide() end
end

local applyOrig = FG.ApplySettings
function FG:ApplySettings()
    applyOrig(self)
    if M.frame then M.frame:SetScale(self.db.scale or 1) end
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local ICON = {
    home = "Interface\\Icons\\INV_Misc_Book_09", gold = "Interface\\Icons\\INV_Misc_Coin_01", cart = "Interface\\Icons\\INV_Misc_Bag_10",
    gather = "Interface\\Icons\\INV_Pick_02", profit = "Interface\\Icons\\INV_Misc_Coin_17", train = "Interface\\Icons\\INV_Scroll_03",
    gear = "Interface\\Icons\\INV_Gizmo_02",
}

local function Heading(parent, title, sub)
    local t = M.Text(parent, 22, "text")
    t:SetPoint("TOPLEFT", 28, -24)
    t:SetFont(M.FONT, 22, "")
    t:SetText(title)
    if sub then
        local s = M.Text(parent, 12, "mute")
        s:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6)
        s:SetText(sub)
    end
    return t
end

-- Home: one big card per profession with the skill bar
M.AddPage("home", "Home", ICON.home, function(p)
    Heading(p, "Your professions", "Pick a profession to plan the cheapest way to level it.")
    local cards = {}
    local obj = {}
    local empty = M.Text(p, 13, "mute", "CENTER")
    empty:SetPoint("CENTER", 0, 0)
    empty:SetText("No professions learned yet. Visit a trainer to learn one.")
    empty:Hide()
    function obj:Refresh()
        local list = {}
        if GetProfessions and GetProfessionInfo then
            local a, b, c, d, e = GetProfessions()
            for _, idx in pairs({ a, b, c, d, e }) do
                if idx then
                    local name, icon, rank, max = GetProfessionInfo(idx)
                    if name then list[#list + 1] = { name = name, icon = icon, rank = rank or 0, max = max or 300 } end
                end
            end
        end
        empty:SetShown(#list == 0)
        for _, c in ipairs(cards) do c:Hide() end
        local cw, ch, gap = 250, 150, 16
        for i, pr in ipairs(list) do
            local c = cards[i]
            if not c then
                c = M.Panel(p, "panel", "border")
                c:SetSize(cw, ch)
                c.icon = M.IconBox(c, 52, nil, "gold")
                c.icon:SetPoint("TOPLEFT", 16, -16)
                c.name = M.Text(c, 16, "text")
                c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 12, -4)
                c.skill = M.Text(c, 12, "mute")
                c.skill:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -6)
                c.bar = M.Bar(c, cw - 32, 12, "gold")
                c.bar:SetPoint("BOTTOMLEFT", 16, 50)
                c.pct = M.Text(c, 11, "gold", "RIGHT")
                c.pct:SetPoint("BOTTOMRIGHT", c.bar, "TOPRIGHT", 0, 4)
                c.go = M.Button(c, "Plan route", cw - 32, 28, true)
                c.go:SetPoint("BOTTOM", 0, 12)
                cards[i] = c
            end
            c:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + ((i - 1) % 3) * (cw + gap), -96 - math.floor((i - 1) / 3) * (ch + gap))
            c.icon:SetIcon(pr.icon)
            c.name:SetText(pr.name)
            c.skill:SetText(("%d / %d"):format(pr.rank, pr.max))
            c.pct:SetText(("%d%%"):format(math.floor(pr.rank / math.max(1, pr.max) * 100)))
            c.bar:SetProgress(0, true)
            c.bar:SetColor(pr.rank >= pr.max and "green" or "gold")
            c.bar:SetProgress(pr.rank / math.max(1, pr.max))
            c.go:SetLabel(pr.rank >= pr.max and "Maxed out" or "Plan route")
            c.go:SetEnabled(pr.rank < pr.max)
            c.go.tip = "The step by step level-up route is built in the next update of the Modern GUI. Use Classic > Professions for now."
            c.go:SetScript("OnClick", function() M.OpenClassic() end)
            c:Show()
        end
    end
    return obj
end)

-- pages that are staged: they say so and open Classic
local function Staged(key, label, icon, title, sub)
    M.AddPage(key, label, icon, function(p)
        Heading(p, title, sub)
        local t = M.Text(p, 14, "mute", "CENTER")
        t:SetPoint("CENTER", 0, 24)
        t:SetText("This page is still being built for the Modern style.")
        local b = M.Button(p, "Use the Classic window for this", 240, 30, true)
        b:SetPoint("CENTER", 0, -14)
        b:SetScript("OnClick", M.OpenClassic)
        return {}
    end)
end
Staged("gold", "Make Gold", ICON.gold, "Make gold", "The best crafts to sell, recipes worth learning, flips and writs.")
Staged("shop", "Shopping", ICON.cart, "Shopping list", "Everything to buy for your route, in one place.")
Staged("gather", "Gather", ICON.gather, "Gather", "Where to farm, what it is worth.")
Staged("profit", "Profit", ICON.profit, "Profit", "What sells, and what it is worth.")
Staged("train", "Trainers", ICON.train, "Trainers", "Nearest trainers and the way there.")

M.AddPage("settings", "Settings", ICON.gear, function(p)
    Heading(p, "Settings", "Saved automatically.")
    local y = -100
    local function Row(label, desc, control)
        local l = M.Text(p, 13, "text")
        l:SetPoint("TOPLEFT", 28, y)
        l:SetText(label)
        local d = M.Text(p, 11, "mute")
        d:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -4)
        d:SetText(desc)
        control:SetPoint("TOPRIGHT", p, "TOPRIGHT", -32, y + 2)
        y = y - 48
    end
    local obj = { switches = {} }
    Row("GUI style", "Modern is the clean, simple one. Classic has all the detail.",
        M.Segments(p, { { "classic", "Classic" }, { "modern", "Modern" } },
            function() return FG.db.uiStyle or "classic" end,
            function(k)
                FG.db.uiStyle = k
                if k == "classic" then M.frame:Hide(); FG.classicToggle(FG, true) end
            end, 200))
    local opts = {
        { "autoShow", "Open with the Auction House", "Show Capitalism! as soon as the Auction House opens." },
        { "showButton", "Auction House button", "The Capitalism! button on the Auction House." },
        { "tooltipPrice", "Prices in tooltips", "Adds the Auction House price to item tooltips." },
        { "hideThin", "Hide unreliable prices", "Hides items whose price looks parked or manipulated." },
        { "lockPos", "Lock window position", "Stops the window from being dragged by accident." },
    }
    for _, o in ipairs(opts) do
        local sw = M.Switch(p, function() return FG.db[o[1]] and true or false end, function(v)
            FG.db[o[1]] = v
            FG:ApplySettings()
        end)
        obj.switches[#obj.switches + 1] = sw
        Row(o[2], o[3], sw)
    end
    local reset = M.Button(p, "Show the setup screen again", 220, 28)
    reset:SetPoint("TOPLEFT", 28, y - 6)
    reset:SetScript("OnClick", function() FG:ShowSetup() end)
    function obj:Refresh() for _, s in ipairs(self.switches) do s:Refresh() end end
    return obj
end)
