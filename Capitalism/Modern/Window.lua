-- Capitalism!: the window, its page rail and the pages. One window for both looks: Modern (flat and clean) and Classic (Blizzard's own
-- frames: stone, gold borders, red buttons). Theme.lua paints every widget in the look chosen in Settings.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local W, H, RAIL = 900, 580, 78
local CIRCLE = "Interface\\AddOns\\Capitalism\\Modern\\circle.tga"
local RING = "Interface\\AddOns\\Capitalism\\Modern\\ring.tga"
M.pages = FG.LocalizeLater({}, { label = true, short = true })     -- (page names written at load: translated at ADDON_LOADED)
M.order = {}

-- a page: key, label, icon texture, build(parentFrame) -> page table with optional :Refresh(), its place, and a short name for the rail
function M.AddPage(key, label, icon, build, index, short)
    M.pages[key] = { key = key, label = label, icon = icon, build = build, short = short }
    if index then table.insert(M.order, math.min(index, #M.order + 1), key) else M.order[#M.order + 1] = key end
end

local function Style() return FG.db and FG.db.uiStyle end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
function M.Ensure()
    if M.frame then return M.frame end
    M.Themed()
    local f = M.Panel(UIParent, "window", "frame")
    -- Classic: the dialog border is thick, so the window grows around it and the pages keep the same room inside
    local INS = M.classic and 10 or 1
    f:SetSize(W + 2 * (INS - 1), H + 2 * (INS - 1))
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
    if not M.classic then rail:SetBackdropBorderColor(M.RGB("border")) end
    rail:SetPoint("TOPLEFT", INS, -INS)
    rail:SetPoint("BOTTOMLEFT", INS, INS)
    rail:SetWidth(RAIL)
    f.rail = rail
    if FG.db and FG.db.bgAlpha then M.ApplyBackground() end          -- (a background chosen in Settings; Modern's default comes with its colours)
    local logo = M.Text(rail, 13, "gold", "CENTER")
    logo:SetPoint("TOP", 0, -14)
    logo:SetText(L["CAPITALISM!"])
    logo:SetFont(M.FONT, 9, "OUTLINE")
    if M.classic then
        -- Classic: the name sits on the gold header plate at the top of the window, like Blizzard's option windows
        logo:Hide()
        local plate = f:CreateTexture(nil, "OVERLAY")
        plate:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
        plate:SetSize(300, 64)
        plate:SetPoint("TOP", f, "TOP", 0, 12)
        local name = M.Text(f, 13, "gold", "CENTER")
        name:SetPoint("TOP", plate, "TOP", -11, -14)                   -- (a little left: the name and the gear after it sit centred)
        name:SetText(L["Capitalism!"])
        f.plate, f.plateText = plate, name
        -- Settings: a gear after the name, on every page (lit under the mouse)
        local gear = CreateFrame("Button", nil, f)
        gear:SetSize(18, 18)
        gear:SetPoint("LEFT", name, "RIGHT", 6, 0)
        gear:SetFrameStrata(f:GetFrameStrata())
        gear:SetFrameLevel(f:GetFrameLevel() + 20)
        gear.tex = gear:CreateTexture(nil, "OVERLAY")
        gear.tex:SetAllPoints()
        local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("GM-icon-settings") and "GM-icon-settings"
        if atlas then gear.tex:SetAtlas(atlas)
        else gear.tex:SetTexture("Interface\\Icons\\Trade_Engineering"); gear.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        local function Lit(on) local k = on and 1 or 0.8; gear.tex:SetVertexColor(k, k * 0.95, k * 0.8) end
        Lit(false)
        gear:SetScript("OnEnter", function(s)
            Lit(true)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(L["Settings"], 1, 1, 1); GameTooltip:Show()
        end)
        gear:SetScript("OnLeave", function() Lit(false); GameTooltip:Hide() end)
        gear:SetScript("OnMouseDown", function() gear.tex:ClearAllPoints(); gear.tex:SetPoint("TOPLEFT", 1, -1); gear.tex:SetPoint("BOTTOMRIGHT", 1, -1) end)
        gear:SetScript("OnMouseUp", function() gear.tex:ClearAllPoints(); gear.tex:SetAllPoints() end)
        gear:SetScript("OnClick", function() M.Show("settings") end)
        f.plateGear = gear
    end

    -- content
    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", rail, "TOPRIGHT", 0, 0)
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -INS, INS)
    f.content = content

    local close
    if M.classic then
        close = CreateFrame("Button", nil, f, "UIPanelCloseButton")             -- the stock red X
        close:SetPoint("TOPRIGHT", -4, -4)
    else
        close = M.Button(f, "x", 26, 26)
        close:SetPoint("TOPRIGHT", -8, -8)
    end
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetFrameLevel(content:GetFrameLevel() + 10)

    -- the top of the rail: Home, the dashboard (greyed out on it). Settings: the gear on the Home page (and /cap settings), so the page
    -- icons keep the room at the foot of the rail.
    local home = M.Button(rail, L["Home"], RAIL - 12, 22)
    home:SetPoint("TOP", rail, "TOP", 0, -8)
    home.label:SetFont(M.FONT, 10, "")
    home:SetScript("OnClick", function() M.Show("home") end)
    logo:Hide()                                                    -- (its place is Home now)
    f.homeBtn, f.logo = home, logo

    f.railButtons = {}
    -- the rail's order: the pages that are part of the addon in this order, any other after them
    local PREF = { home = 1, nexthour = 2, professions = 3, economy = 4, database = 5, queue = 6, gather = 7, profit = 8, train = 9, favor = 10, alts = 11, pocket = 12, settings = 13 }
    table.sort(M.order, function(a, b) return (PREF[a] or 50) < (PREF[b] or 50) end)
    local y = -34
    -- the pages share the rail between Home and the Full Scan button: 60 pixels each while they fit, closer together when there are more.
    -- Home and Settings are not on it (Home at the top of the rail, Settings a gear on the Home page).
    local OFF_RAIL = { home = true, settings = true }
    local shown = 0
    for _, key in ipairs(M.order) do if not OFF_RAIL[key] then shown = shown + 1 end end
    local step = math.min(60, math.floor((H - 34 - 36) / math.max(1, shown)))
    -- the icon circle, smaller when tight: with less than 50 pixels the label sits right under it and the circle takes what is left
    local D = step >= 60 and 36 or (step >= 50 and 34 or math.max(24, math.min(32, step - 15)))
    local tight = step < 50                                   -- (eleven pages and more: the label right under a smaller icon, one line)
    for _, key in ipairs(M.order) do
        local pg = M.pages[key]
        if not OFF_RAIL[key] then
        local b = CreateFrame("Button", nil, rail)
        b:SetSize(RAIL - 8, step - 2)
        b:SetPoint("TOP", rail, "TOP", 0, y)
        b.bar = b:CreateTexture(nil, "OVERLAY")
        b.bar:SetColorTexture(M.RGB("gold"))
        b.bar:SetPoint("TOPLEFT", -4, -6); b.bar:SetPoint("BOTTOMLEFT", -4, 6); b.bar:SetWidth(3)
        b.bar:Hide()
        if M.classic then
            -- Classic: a square icon in the stock action slot border, lit on hover like an action button
            b.disc = b:CreateTexture(nil, "ARTWORK", nil, 0)
            b.disc:SetSize(D - 4, D - 4)
            b.disc:SetPoint("TOP", 0, -3)
            b.disc:SetColorTexture(0, 0, 0, 0.7)
            b.icon = b:CreateTexture(nil, "ARTWORK", nil, 1)
            b.icon:SetSize(D - 6, D - 6)
            b.icon:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
            b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            b.ring = b:CreateTexture(nil, "ARTWORK", nil, 2)
            b.ring:SetSize((D - 4) * 1.75, (D - 4) * 1.75)
            b.ring:SetPoint("CENTER", b.disc, "CENTER", 0, -1)
            b.ring:SetTexture("Interface\\Buttons\\UI-Quickslot2")
            b.ring:SetVertexColor(M.RGB("border"))
            b.hl = b:CreateTexture(nil, "HIGHLIGHT")
            b.hl:SetAllPoints(b.icon)
            b.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
            b.hl:SetBlendMode("ADD")
        else
        -- the icon sits in a circle: a dark disc behind, the icon cut round, and a thin ring around it
        b.disc = b:CreateTexture(nil, "ARTWORK", nil, 0)
        b.disc:SetSize(D, D)
        b.disc:SetPoint("TOP", 0, D == 36 and -2 or -1)
        b.disc:SetTexture(CIRCLE)
        b.disc:SetVertexColor(M.RGB("track"))
        b.icon = b:CreateTexture(nil, "ARTWORK", nil, 1)
        b.icon:SetSize(D - 6, D - 6)
        b.icon:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local mask = b:CreateMaskTexture()
        mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(b.icon)
        b.icon:AddMaskTexture(mask)
        b.ring = b:CreateTexture(nil, "ARTWORK", nil, 2)
        b.ring:SetSize(D, D)
        b.ring:SetPoint("CENTER", b.disc, "CENTER", 0, 0)
        b.ring:SetTexture(RING)
        b.ring:SetVertexColor(M.RGB("border"))
        end
        if type(pg.icon) == "string" and pg.icon:find("^atlas:") then b.icon:SetAtlas(pg.icon:sub(7)) b.icon:SetTexCoord(0, 1, 0, 1)
        else b.icon:SetTexture(pg.icon) end
        b.label = M.Text(b, 10, "mute", "CENTER")
        b.label:SetPoint("BOTTOM", 0, 4)
        local railLabel = pg.short or ({ favor = L["Favor"], train = L["Vendors"] })[key] or pg.label
        if #railLabel > 11 then                               -- a long name takes two small lines
            b.label:SetFont(M.FONT, 9, "")
            b.label:SetWidth(RAIL - 6)
            b.label:SetWordWrap(true)
            b.label:SetSpacing(0)
            b.label:ClearAllPoints()
            b.label:SetPoint("TOP", b.disc, "BOTTOM", 0, -1)                  -- right under the icon, so the two lines never touch it
        end
        if tight then
            b.label:SetFont(M.FONT, 9, "")
            b.label:SetWidth(RAIL - 6)
            b.label:SetWordWrap(false)
            b.label:ClearAllPoints()
            b.label:SetPoint("TOP", b.disc, "BOTTOM", 0, M.classic and -3 or -2)
        end
        b.label:SetText(railLabel)
        if tight then M.FitText(b.label, 9, 7) end
        b:SetScript("OnEnter", function(s) if M.current ~= key then s.label:SetTextColor(M.RGB("text")); s.ring:SetVertexColor(M.RGB("mute")) end end)
        b:SetScript("OnLeave", function(s) if M.current ~= key then s.label:SetTextColor(M.RGB("mute")); s.ring:SetVertexColor(M.RGB("border")) end end)
        b:SetScript("OnClick", function() M.Show(key) end)
        f.railButtons[key] = b
        y = y - step
        end
    end

    -- Full Scan (Scan.lua): the whole Auction House in one query, once every 15 minutes. The button shows what it can do right now: the
    -- time left on the cooldown, the progress of a scan, or that the Auction House is closed. When a scan ends, the page is drawn again.
    local scan = M.Button(rail, L["Full Scan"], RAIL - 16, 22, true)
    scan:SetPoint("BOTTOM", 0, 8)                                -- (at the foot of the rail)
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
        local label = L["Full Scan"]
        if st == "busy" then
            local s = FG.scan
            if s.state == "reading" and (s.n or 0) > 0 then label = (L["Scan %d%%"]):format(math.floor((s.i or 0) / s.n * 100))
            else label = L["Scanning..."] end
        elseif st == "cooldown" then
            local l = Left()
            label = ("%d:%02d"):format(math.floor(l / 60), l % 60)
        end
        -- one look for each state and hover, painted only when it changes (painting it four times a second, and the hover painting
        -- it another way in between, made it flicker): ready - the gold main button; scanning - a gold label; closed or cooling
        -- down - a quiet label, lit like any button under the mouse
        local hover = scan.hovered and true or false
        local look = st .. "|" .. label .. "|" .. tostring(hover)
        if look ~= scan.look then
            scan.look = look
            scan.primary = (st == "ready")
            scan:SetLabel(label)
            scan.Paint(hover and "hover" or "normal")
            if st == "busy" then scan.label:SetTextColor(M.RGB("gold"))
            elseif st ~= "ready" and not hover then scan.label:SetTextColor(M.RGB("mute")) end
        end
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
        if st == "closed" then FG:Print(L["Open the Auction House first: a Full Scan reads it."]) return end
        if st == "busy" then return end
        FG:StartFullScan()                      -- (on cooldown it says how long is left)
        Paint()
    end)
    scan:SetScript("OnEnter", function(s)
        s.hovered = true
        Paint()
        local st = M.ScanState()
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Full Scan"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Reads the whole Auction House in one query and stores every price (the server allows it once every 15 minutes)."], 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        if st == "busy" then GameTooltip:AddLine(FG.status ~= "" and FG.status or L["Scanning..."], 1, 0.82, 0, true)
        elseif st == "closed" then GameTooltip:AddLine(L["Open the Auction House to scan."], 1, 0.45, 0.35, true)
        elseif st == "cooldown" then
            local l = Left()
            GameTooltip:AddLine((L["Next Full Scan in %d min %d s."]):format(math.floor(l / 60), l % 60), 1, 0.82, 0, true)
        else GameTooltip:AddLine(L["Ready: click to scan."], 0.4, 0.9, 0.5) end
        local last = FG.db and FG.db.scanTime
        if last then
            local age = time() - last
            GameTooltip:AddLine(age < 3600 and (L["Last scan: %d min ago"]):format(math.floor(age / 60))
                or (L["Last scan: %.1f hours ago"]):format(age / 3600), 0.7, 0.7, 0.7)
        end
        GameTooltip:Show()
    end)
    scan:SetScript("OnLeave", function(s) s.hovered = false; Paint(); GameTooltip:Hide() end)
    scan:SetScript("OnMouseDown", function(s) s.Paint("down") end)
    scan:SetScript("OnMouseUp", function(s) s.look = nil; Paint() end)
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
        t:SetText(L["This page could not be built."])
        local b = M.Button(holder, L["Reload the interface"], 200, 28, true)
        b:SetPoint("CENTER", 0, -16)
        b:SetScript("OnClick", function() ReloadUI() end)
        if not ok then
            pg.err = tostring(res)
            FG:Print(L["|cffff6060Modern page error:|r "] .. pg.err)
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
    if f.homeBtn then f.homeBtn:SetEnabled(key ~= "home") end      -- (on the dashboard itself: Home greyed out)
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
    M.Repixel()
end

function M.Toggle(anywhere)
    if not FG.ahOpen and not anywhere then
        FG:Print(L["Open the Auction House to use Capitalism!, or type /cap to open it anywhere."])
        return
    end
    local f = M.Ensure()
    if f:IsShown() then f:Hide() return end
    FG.standalone = not FG.ahOpen
    M.Place()
    f:Show()
    M.Show("home")
end

---------------------------------------------------------------------------
-- The entry points: the slash command, the minimap button, the Auction House opening and closing, settings
---------------------------------------------------------------------------
local function AHFrame() return AuctionHouseFrame end

function FG:ToggleUI(anywhere) return M.Toggle(anywhere) end

-- the "Capitalism!" button on the Auction House
function FG:CreateAuctionHouseButton()
    local ah = AHFrame()
    if self.ahButton or not ah then return end
    local b = CreateFrame("Button", "CapitalismAHButton", ah, "UIPanelButtonTemplate")
    b:SetSize(104, 20)
    b:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -34, -4)
    b:SetFrameLevel(ah:GetFrameLevel() + 20)
    b:SetText(L["Capitalism!"])
    b:SetScript("OnClick", function() FG:ToggleUI() end)
    self.ahButton = b
end

function FG:OnAuctionHouseShow()
    self.ahOpen = true
    C_Timer.After(0, function()                       -- the Blizzard Auction House frame may not exist yet when the event fires
        if not FG.ahOpen then return end
        FG:CreateAuctionHouseButton()
        FG:ApplySettings()
        if FG.db.autoShow then
            local f = M.Ensure()
            if not f:IsShown() then
                FG.standalone = false
                M.Place(); f:Show(); M.Show(FG.db.mpage)
            end
        end
    end)
end

function FG:OnAuctionHouseClosed()
    self.ahOpen = false
    if M.frame and not self.standalone then M.frame:Hide() end
    if self.scan then
        self.scan = nil
        if self.updater then self.updater:Hide() end
        self:SetStatus("Scan cancelled: the Auction House was closed.")
    end
end

function FG:ApplySettings()
    local db = self.db
    if M.frame then M.frame:SetScale(db.scale or 1); M.Repixel() end
    if self.ahButton then self.ahButton:SetShown(db.showButton ~= false) end
    if self.UpdateMinimapButton then self:UpdateMinimapButton() end
end

-- the window background (Settings): how see-through the window and the rail are, at once
function M.ApplyBackground()
    local f = M.frame
    if not f then return end
    if M.classic then
        local a = M.BgAlpha()
        f:SetBackdropColor(1, 1, 1, a)
        if f.rail then f.rail:SetBackdropColor(0.8, 0.8, 0.8, a) end
    else
        f:SetBackdropColor(M.RGB("window"))
        if f.rail then f.rail:SetBackdropColor(M.RGB("rail")) end
    end
end

-- prices or data changed (a scan, Auctionator, /cap clear): the page on screen shows them again
function FG:RefreshUI()
    local pg = M.frame and M.frame:IsShown() and M.current and M.pages[M.current]
    if pg and pg.obj and pg.obj.Refresh then
        local ok, err = pcall(pg.obj.Refresh, pg.obj, "data")
        if not ok then geterrorhandler()(err) end
    end
end

function FG:ResetPosition()
    self.db.mpos = nil
    if M.frame then M.Place() end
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
    local t = M.Text(parent, 22, M.classic and "gold" or "text")          -- Classic: page titles in Blizzard gold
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

-- Language: a button with the language in use that opens the list of languages (Settings and the setup screen)
function M.LanguagePicker(parent, w)
    local b = M.Button(parent, "", w or 170, 24)
    local function Label() b.label:SetText(FG.LanguageName(FG.db and FG.db.language) .. "  v") end
    b.Refresh = Label
    b.tip = L["The language of Capitalism!'s texts. Automatic uses the game's language."]
    b:SetScript("OnClick", function(s)
        local items = { { text = FG.LanguageName("auto", true), func = function() FG.SetLanguage("auto"); Label() end } }
        for _, e in ipairs(FG.LANGUAGES or {}) do
            local code = e[1]
            items[#items + 1] = { text = FG.LanguageName(code, true), func = function() FG.SetLanguage(code); Label() end }
        end
        FG:ShowMenu(s, L["Language"], items)
    end)
    Label()
    local t = M.Text(parent, 12, "text", "RIGHT")
    t:SetPoint("RIGHT", b, "LEFT", -8, 0)
    t:SetText(L["Language"])
    b.text = t
    return b
end
M.ICON = ICON

-- Home: the dashboard (Modern/Home.lua builds it)
M.AddPage("home", "Home", ICON.home, function() return {} end)

-- the places of two pages in the rail (Modern/Profit.lua and Modern/Directory.lua give them their build)
local function Placeholder(key, label, icon)
    M.AddPage(key, label, icon, function(p)
        local t = M.Text(p, 14, "mute", "CENTER")
        t:SetPoint("CENTER", 0, 0)
        t:SetText(L["This page could not be loaded."])
        return {}
    end)
end
Placeholder("profit", "Profit", ICON.profit)
Placeholder("train", "Trainers & Vendors", ICON.train)

-- Settings: three cards. General (the window), Auction House (prices and selling), Item tooltips (each part of the tooltip on its own).
M.AddPage("settings", L["Settings"], ICON.gear, function(p)
    Heading(p, L["Settings"], L["Saved automatically."])
    local obj = { controls = {} }
    local lang = M.LanguagePicker(p, 170)
    lang:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28, -36)
    obj.controls[#obj.controls + 1] = lang
    local COLW, GAP = 377, 12
    local function Card(x, y, w, h, title)
        local c = M.Panel(p, "panel", "border")
        c:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
        c:SetSize(w, h)
        local t = M.Text(c, 10, "gold")
        t:SetPoint("TOPLEFT", 14, -12)
        t:SetText(title)
        c.y = -36
        return c
    end
    -- a row: the label, a line saying what it does (unless the control is wide), the control on the right
    local function Row(card, label, desc, control, wide)
        local l = M.Text(card, 12, "text")
        l:SetPoint("TOPLEFT", 14, card.y)
        l:SetText(label)
        control:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, card.y + 3)
        if desc and not wide then
            local d = M.Text(card, 10, "mute")
            d:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -3)
            d:SetWidth(card:GetWidth() - 28 - 52)
            d:SetWordWrap(true)
            d:SetText(desc)
        end
        card.y = card.y - (wide and 36 or 42)
        obj.controls[#obj.controls + 1] = control
    end
    local function Switch(card, key, after, inverse)
        return M.Switch(card, function()
            local v = FG.db[key]
            if inverse then return v ~= false end
            return v and true or false
        end, function(v)
            if inverse then FG.db[key] = (not v) and false or nil else FG.db[key] = v end
            if after then after(v) end
            FG:ApplySettings()
        end)
    end

    local gen = Card(28, -84, COLW, 292, L["GENERAL"])
    Row(gen, L["Look"], nil, M.Segments(gen, { { "classic", L["Classic"] }, { "modern", L["Modern"] } },
        function() return M.Style() end, function(k) M.SetStyle(k) end, 160), true)
    Row(gen, L["Window size"], nil, M.Segments(gen, { { 0.8, "80%" }, { 0.9, "90%" }, { 1, "100%" }, { 1.1, "110%" }, { 1.2, "120%" } },
        function() return FG.db.scale or 1 end, function(k) FG.db.scale = k; FG:ApplySettings() end, 220), true)
    Row(gen, L["Window background"], nil, M.Segments(gen, { { 1, "100%" }, { 0.9, "90%" }, { 0.8, "80%" }, { 0.7, "70%" }, { 0.6, "60%" } },
        function() return math.floor(M.BgAlpha() * 10 + 0.5) / 10 end, function(k) FG.db.bgAlpha = k; M.ApplyBackground() end, 220), true)
    Row(gen, L["Minimap button"], L["Drag it to move it round the minimap."], Switch(gen, "minimapButton"))
    Row(gen, L["Lock window position"], L["Stops the window from being dragged by accident."], Switch(gen, "lockPos"))
    Row(gen, L["Cooldown alerts"], L["A chat line when a profession cooldown is ready."], Switch(gen, "cdAlerts", nil, true))

    local ah = Card(28 + COLW + GAP, -84, COLW, 292, L["AUCTION HOUSE"])
    Row(ah, L["Open with the Auction House"], L["Show Capitalism! as soon as the Auction House opens."], Switch(ah, "autoShow"))
    Row(ah, L["Auction House button"], L["The Capitalism! button on the Auction House."], Switch(ah, "showButton"))
    Row(ah, L["My bags beside the Auction House"], L["Your bags and the best use of each item, on the right."],
        Switch(ah, "ahBags", function() if FG.AHBags then pcall(FG.AHBags.Apply) end end, true))
    Row(ah, L["Hide unreliable prices"], L["Hides items whose price looks parked or manipulated."], Switch(ah, "hideThin"))
    Row(ah, L["Make materials you can craft"], L["Bars, bolts and hides at what they cost to make."],
        M.Switch(ah, function() return FG.db.craftMats ~= "buy" end, function(v)
            FG.db.craftMats = (not v) and "buy" or nil
            FG.bestCache = nil
            if FG.RefreshUI then FG:RefreshUI() end
        end))

    -- the item tooltip: the price line, then every part below it, three to a row
    local tip = Card(28, -388, COLW * 2 + GAP, 124, L["ITEM TOOLTIPS"])
    local parts = { { "tooltipPrice", L["Auction House price"], db = true } }
    for _, part in ipairs(FG.TIP_PARTS or {}) do parts[#parts + 1] = { part[1], part[2] } end
    parts[#parts + 1] = { "sellReminders", L["Selling reminders (chat)"], db = true, inverse = true }
    local cw = (COLW * 2 + GAP - 28) / 3
    for i, part in ipairs(parts) do
        local sw = M.Switch(tip, function()
            if part.db then
                local v = FG.db[part[1]]
                if part.inverse then return v ~= false end
                return v and true or false
            end
            return not (FG.db.tip and FG.db.tip[part[1]] == false)
        end, function(v)
            if part.db then
                if part.inverse then FG.db[part[1]] = (not v) and false or nil else FG.db[part[1]] = v end
                FG:ApplySettings()
            else
                FG.db.tip = FG.db.tip or {}
                FG.db.tip[part[1]] = v and nil or false
            end
            FG.tipGen = (FG.tipGen or 0) + 1
        end)
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        sw:SetPoint("TOPLEFT", tip, "TOPLEFT", 14 + col * cw, -36 - row * 27)
        local t = M.Text(tip, 11, "text")
        t:SetPoint("LEFT", sw, "RIGHT", 8, 0)
        t:SetWidth(cw - 56); t:SetWordWrap(false)
        t:SetText(part[2])
        M.FitText(t, 11, 9)
        obj.controls[#obj.controls + 1] = sw
    end

    local reset = M.Button(p, L["Show the setup screen again"], 220, 28)
    reset:SetPoint("TOPLEFT", 28, -524)
    reset:SetScript("OnClick", function() FG:ShowSetup() end)
    local errs = M.Button(p, L["Copy the error log"], 160, 28)
    errs:SetPoint("LEFT", reset, "RIGHT", 10, 0)
    errs:SetScript("OnClick", function() if FG.ShowErrors then FG:ShowErrors() end end)
    function obj:Refresh() for _, c in ipairs(self.controls) do if c.Refresh then c:Refresh() end end end
    return obj
end)
