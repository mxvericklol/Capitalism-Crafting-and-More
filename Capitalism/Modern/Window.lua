-- Capitalism!: the Modern GUI - window, icon rail, pages.
-- Only used when Settings (or the first-run setup) says GUI style = Modern. Classic is always still there: every page that is not built
-- yet, and any page that fails, offers to open the Classic window instead.
local ADDON, FG = ...
local M = FG.M

local W, H, RAIL = 900, 580, 78
local CIRCLE = "Interface\\AddOns\\Capitalism\\Modern\\circle.tga"
local RING = "Interface\\AddOns\\Capitalism\\Modern\\ring.tga"
M.pages = {}
M.order = {}

-- a page: key, label, icon texture, build(parentFrame) -> page table with optional :Refresh()
function M.AddPage(key, label, icon, build, index)
    M.pages[key] = { key = key, label = label, icon = icon, build = build }
    if index then table.insert(M.order, math.min(index, #M.order + 1), key) else M.order[#M.order + 1] = key end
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
    local y = -34
    -- the pages share the rail above the Classic button: 60 pixels each while they fit, closer together when there are more
    local step = math.min(60, math.floor((H - 34 - 64) / math.max(1, #M.order)))          -- (below them: Full Scan and Classic)
    for _, key in ipairs(M.order) do
        local pg = M.pages[key]
        local b = CreateFrame("Button", nil, rail)
        b:SetSize(RAIL - 8, step - 2)
        b:SetPoint("TOP", rail, "TOP", 0, y)
        b.bar = b:CreateTexture(nil, "OVERLAY")
        b.bar:SetColorTexture(M.RGB("gold"))
        b.bar:SetPoint("TOPLEFT", -4, -6); b.bar:SetPoint("BOTTOMLEFT", -4, 6); b.bar:SetWidth(3)
        b.bar:Hide()
        -- the icon sits in a circle: a dark disc behind, the icon cut round, and a thin ring around it
        b.disc = b:CreateTexture(nil, "ARTWORK", nil, 0)
        b.disc:SetSize(36, 36)
        b.disc:SetPoint("TOP", 0, -2)
        b.disc:SetTexture(CIRCLE)
        b.disc:SetVertexColor(M.RGB("track"))
        b.icon = b:CreateTexture(nil, "ARTWORK", nil, 1)
        b.icon:SetSize(30, 30)
        b.icon:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local mask = b:CreateMaskTexture()
        mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(b.icon)
        b.icon:AddMaskTexture(mask)
        b.ring = b:CreateTexture(nil, "ARTWORK", nil, 2)
        b.ring:SetSize(36, 36)
        b.ring:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
        b.ring:SetTexture(RING)
        b.ring:SetVertexColor(M.RGB("border"))
        if type(pg.icon) == "string" and pg.icon:find("^atlas:") then b.icon:SetAtlas(pg.icon:sub(7)) b.icon:SetTexCoord(0, 1, 0, 1)
        else b.icon:SetTexture(pg.icon) end
        b.label = M.Text(b, 10, "mute", "CENTER")
        b.label:SetPoint("BOTTOM", 0, 4)
        if #pg.label > 11 then                                -- a long name takes two small lines
            b.label:SetFont(M.FONT, 9, "")
            b.label:SetWidth(RAIL - 6)
            b.label:SetWordWrap(true)
            b.label:SetSpacing(0)
            b.label:SetPoint("BOTTOM", 0, 1)
        end
        b.label:SetText(pg.label)
        b:SetScript("OnEnter", function(s) if M.current ~= key then s.label:SetTextColor(M.RGB("text")); s.ring:SetVertexColor(M.RGB("mute")) end end)
        b:SetScript("OnLeave", function(s) if M.current ~= key then s.label:SetTextColor(M.RGB("mute")); s.ring:SetVertexColor(M.RGB("border")) end end)
        b:SetScript("OnClick", function() M.Show(key) end)
        f.railButtons[key] = b
        y = y - step
    end

    local classic = M.Button(rail, "Classic", RAIL - 16, 22)
    classic:SetPoint("BOTTOM", 0, 10)
    classic.tip = "Open the Classic window (all the detail)."
    classic:SetScript("OnClick", function() M.OpenClassic() end)

    -- Full Scan (Scan.lua): the whole Auction House in one query, once every 15 minutes. The button shows what it can do right now: the
    -- time left on the cooldown, the progress of a scan, or that the Auction House is closed. When a scan ends, the page is drawn again.
    local scan = M.Button(rail, "Full Scan", RAIL - 16, 22, true)
    scan:SetPoint("BOTTOM", classic, "TOP", 0, 4)
    scan.label:SetFont(M.FONT, 10, "")
    f.scan = scan
    local COOLDOWN = 15 * 60
    local function Left()
        local last = FG.db and FG.db.lastReplicate
        if not (FG.modernAH and last) then return 0 end
        return math.max(0, COOLDOWN - (time() - last))
    end
    function M.ScanState()
        if FG.scan then return "busy" end
        if not FG.ahOpen then return "closed" end
        if Left() > 0 then return "cooldown" end
        return "ready"
    end
    local wasBusy = false
    local function Paint()
        local st = M.ScanState()
        local label = "Full Scan"
        if st == "busy" then
            local s = FG.scan
            if s.state == "reading" and (s.n or 0) > 0 then label = ("Scan %d%%"):format(math.floor((s.i or 0) / s.n * 100))
            else label = "Scanning..." end
        elseif st == "cooldown" then
            local l = Left()
            label = ("%d:%02d"):format(math.floor(l / 60), l % 60)
        end
        scan.primary = (st == "ready")
        scan:SetLabel(label)
        scan.Paint(scan:IsMouseOver() and "hover" or "normal")
        if st ~= "ready" and not scan.primary then scan.label:SetTextColor(M.RGB(st == "busy" and "gold" or "mute")) end
        -- a scan just ended (finished, or the Auction House closed): the page shows the new prices
        if wasBusy and st ~= "busy" then
            local pg = M.current and M.pages[M.current]
            if pg and pg.obj and pg.obj.Refresh then pcall(pg.obj.Refresh, pg.obj, "scan") end
        end
        wasBusy = (st == "busy")
    end
    M.PaintScan = Paint
    scan:SetScript("OnClick", function()
        local st = M.ScanState()
        if st == "closed" then FG:Print("Open the Auction House first: a Full Scan reads it.") return end
        if st == "busy" then return end
        FG:StartFullScan()                      -- (on cooldown it says how long is left)
        Paint()
    end)
    scan:SetScript("OnEnter", function(s)
        s.Paint("hover")
        local st = M.ScanState()
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Full Scan", 1, 0.82, 0)
        GameTooltip:AddLine("Reads the whole Auction House in one query and stores every price (the server allows it once every 15 minutes).", 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        if st == "busy" then GameTooltip:AddLine(FG.status ~= "" and FG.status or "Scanning...", 1, 0.82, 0, true)
        elseif st == "closed" then GameTooltip:AddLine("Open the Auction House to scan.", 1, 0.45, 0.35, true)
        elseif st == "cooldown" then
            local l = Left()
            GameTooltip:AddLine(("Next Full Scan in %d min %d s."):format(math.floor(l / 60), l % 60), 1, 0.82, 0, true)
        else GameTooltip:AddLine("Ready: click to scan.", 0.4, 0.9, 0.5) end
        local last = FG.db and FG.db.scanTime
        if last then
            local age = time() - last
            GameTooltip:AddLine(age < 3600 and ("Last scan: %d min ago"):format(math.floor(age / 60))
                or ("Last scan: %.1f hours ago"):format(age / 3600), 0.7, 0.7, 0.7)
        end
        GameTooltip:Show()
    end)
    scan:SetScript("OnLeave", function(s) s.Paint("normal"); GameTooltip:Hide() end)
    local acc = 0
    scan:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 0.25 then return end
        acc = 0
        Paint()
    end)
    Paint()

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
        if not ok then
            pg.err = tostring(res)
            FG:Print("|cffff6060Modern page error:|r " .. pg.err)
            local e = M.Text(holder, 10, "dim", "CENTER")
            e:SetPoint("TOP", t, "BOTTOM", 0, -60)
            e:SetWidth(700); e:SetWordWrap(true)
            e:SetText(pg.err)
            geterrorhandler()(res)
        end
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
            rb.ring:SetVertexColor(M.RGB(k == key and "gold" or "border"))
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
        t.subFs = s
    end
    return t
end
M.Heading = Heading
M.ICON = ICON

-- Home: the dashboard (Modern/Home.lua builds it)
M.AddPage("home", "Home", ICON.home, function() return {} end)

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
Staged("profit", "Profit", ICON.profit, "Profit", "What sells, and what it is worth.")
Staged("train", "Trainers & Vendors", ICON.train, "Trainers & Vendors", "Every trainer and vendor, and the way there.")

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
        { "minimapButton", "Minimap button", "A button on the minimap that opens Capitalism!. Drag it to move it round the minimap." },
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
