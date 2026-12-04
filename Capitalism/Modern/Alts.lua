-- Capitalism!: the Alts page. Every character of the realm that has used the addon, as cards like the Professions page: class and
-- level, gold on hand, the two main professions with their skill bars (they fill when the page opens) and the transmute cooldown.
-- A card opens that character: gold, what its bags and bank are worth, every profession, its cooldowns and a snapshot of its bank
-- (and bags) as it was the last time it was opened. The data: Alts.lua.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local A = FG.Alts
local CONTENT_W = 766
local GAP, COLS, CH = 10, 3, 128
local CW = math.floor((CONTENT_W - (COLS - 1) * GAP) / COLS)
local ROWS = 3
local ITEM_ROW = 24

-- the class colours: the game's own, or these when it has none
local CLASS_RGB = {
    WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 }, HUNTER = { 0.67, 0.83, 0.45 }, ROGUE = { 1, 0.96, 0.41 },
    PRIEST = { 1, 1, 1 }, SHAMAN = { 0, 0.44, 0.87 }, MAGE = { 0.25, 0.78, 0.92 }, WARLOCK = { 0.53, 0.53, 0.93 },
    DRUID = { 1, 0.49, 0.04 },
}
local function ClassColor(cls)
    local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if c then return c.r, c.g, c.b end
    local t = cls and CLASS_RGB[cls]
    if t then return t[1], t[2], t[3] end
    return M.RGB("text")
end

-- A card's border is its class colour and stays that colour. On the border line itself (nothing spreads past it) a lighter shade of the
-- same colour comes and goes, softly: a line one screen pixel wide exactly on the border, and a fainter one just inside it, their
-- brightness rising and falling slowly in a wave across the cards; under the mouse a little brighter. The lines are measured in screen
-- pixels, not in UI units: at most UI scales a unit is not a whole pixel, and a 1 unit line comes out one pixel thick on one edge and two
-- on another.
local GLOW_SPEED, GLOW_FPS = 1.2, 20                         -- the pulse: how fast, updates a second
local GLOW_CORE, GLOW_SOFT = { 0.10, 0.22 }, { 0.03, 0.08 }  -- the alpha of the line and of the one inside it, at the low and high of the pulse
local GLOW_LIGHT = 0.35                                      -- how much lighter than the class colour (a share of the way to white)
local SIDES = { "top", "bottom", "left", "right" }

-- one screen pixel, in the UI units of a frame
local function Pixel(f)
    local h = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
    local scale = f.GetEffectiveScale and f:GetEffectiveScale() or 1
    if not h or h <= 0 or not scale or scale <= 0 then return 1 end
    return 768 / h / scale
end

-- a line along one side, `inset` pixels in from the edge, one pixel thick
local function PlaceEdge(t, g, side, inset, px)
    local o, w = inset * px, px
    t:ClearAllPoints()
    if side == "top" or side == "bottom" then
        local y = side == "top" and -o or o
        local a = side == "top" and "TOP" or "BOTTOM"
        t:SetPoint(a .. "LEFT", g, a .. "LEFT", o, y)
        t:SetPoint(a .. "RIGHT", g, a .. "RIGHT", -o, y)
        t:SetHeight(w)
    else
        local x = side == "left" and o or -o
        local a = side == "left" and "LEFT" or "RIGHT"
        t:SetPoint("TOP" .. a, g, "TOP" .. a, x, -o - w)
        t:SetPoint("BOTTOM" .. a, g, "BOTTOM" .. a, x, o + w)
        t:SetWidth(w)
    end
end
local function MakeGlow(c)
    local g = CreateFrame("Frame", nil, c)
    g:SetAllPoints(c)
    g:SetFrameLevel(c:GetFrameLevel() + 1)
    g.core, g.soft = {}, {}
    for k = 1, #SIDES do
        for _, list in ipairs({ g.core, g.soft }) do
            local t = g:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(1, 1, 1, 1)
            list[k] = t
        end
    end
    c.glow = g
end
-- the lines on the border: in pixels from the edge (the Classic tooltip border's line sits about 3 UI units in)
local function LayoutGlow(c)
    local g = c.glow
    local px = Pixel(c)
    local at = M.classic and math.floor(3 / px + 0.5) or 0
    if g.px == px and g.at == at then return end
    g.px, g.at = px, at
    for k, side in ipairs(SIDES) do
        PlaceEdge(g.core[k], g, side, at, px)
        PlaceEdge(g.soft[k], g, side, at + 1, px)
    end
end
local function PaintCard(c)
    local r, g, b = c.cr or 0.5, c.cg or 0.5, c.cb or 0.5
    c:SetBackdropBorderColor(r, g, b, 1)
    LayoutGlow(c)
    local lr, lg, lb = r + (1 - r) * GLOW_LIGHT, g + (1 - g) * GLOW_LIGHT, b + (1 - b) * GLOW_LIGHT
    for _, t in ipairs(c.glow.core) do t:SetVertexColor(lr, lg, lb) end
    for _, t in ipairs(c.glow.soft) do t:SetVertexColor(lr, lg, lb) end
end
local function Glow(c, i, t)
    local w = 0.5 + 0.5 * math.sin(t * GLOW_SPEED - i * 0.7)
    local lift = c.hover and 0.12 or 0
    local core = GLOW_CORE[1] + (GLOW_CORE[2] - GLOW_CORE[1]) * w + lift
    local soft = GLOW_SOFT[1] + (GLOW_SOFT[2] - GLOW_SOFT[1]) * w + lift * 0.4
    for _, tex in ipairs(c.glow.core) do tex:SetAlpha(core) end
    for _, tex in ipairs(c.glow.soft) do tex:SetAlpha(soft) end
    c.glowAlpha = core                                        -- (the tests read it)
end
local function ClassName(cls)
    return cls and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls]) or (cls:sub(1, 1) .. cls:sub(2):lower())) or ""
end
-- the class in the game's round class icons
local CLASS_TEX = "Interface\\TargetingFrame\\UI-Classes-Circles"
local function SetClassIcon(box, cls)
    local tc = cls and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cls]
    if tc then
        box.tex:SetTexture(CLASS_TEX)
        box.tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    else
        box.tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        box.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end
local function Money(c) return c and FG.FormatMoneyShort(c) or "|cff8b93a0-|r" end
local function SkillText(p) return p.max and p.max > 0 and ("%d / %d"):format(p.rank, p.max) or tostring(p.rank) end

-- "Level 60 Warrior"
local function Who(e)
    local s = e.level and (L["Level %d"]):format(e.level) or ""
    local cls = ClassName(e.class)
    if cls ~= "" then s = (s ~= "" and (s .. " ") or "") .. cls end
    return s
end

-- the transmute line of a card: ready, the time left, or the first other cooldown
local function CooldownLine(key)
    local list, tr = A.Cooldowns(key)
    local e = tr or list[1]
    if not e then return nil end
    local label = e.group == "transmute" and L["Transmute"] or e.label
    if e.left <= 0 then return "|cff4dd08a" .. (L["%s: ready"]):format(label) .. "|r" end
    return "|cff8b93a0" .. (L["%s: %s"]):format(label, A.Left(e.left)) .. "|r"
end

-- what a list of items is worth at Auction House prices (items without a price count nothing)
local function Worth(items)
    local total = 0
    for id, n in pairs(items) do
        local p = FG.GetPrice and FG:GetPrice(id)
        if type(p) == "number" then total = total + p * n end
    end
    return total
end

M.AddPage("alts", L["Characters"], "Interface\\Icons\\INV_Misc_GroupNeedMore", function(p)
    local P = { frame = p }
    local head = M.Heading(p, L["Your characters"], L["Your characters' gold, professions and cooldowns. Click one for its bank."])

    ---------------------------------------------------------------------------
    -- The cards
    ---------------------------------------------------------------------------
    local ov = CreateFrame("Frame", nil, p)
    ov:SetAllPoints(p)
    P.ov = ov
    ov.sum = M.Text(ov, 11, "mute")
    ov.sum:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -86)
    ov.pages = M.Text(ov, 10, "mute", "RIGHT")
    ov.pages:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28, -86)
    ov.empty = M.Text(ov, 12, "mute", "CENTER")
    ov.empty:SetPoint("CENTER", p, "CENTER", 0, 0)
    ov.empty:SetWidth(520)
    ov.empty:SetText(L["No characters yet: each one appears here once it has logged in with Capitalism! on."])

    local cards = {}
    for i = 1, COLS * ROWS do
        local c = CreateFrame("Button", nil, ov, BackdropTemplateMixin and "BackdropTemplate" or nil)
        M.Skin(c)
        c:SetSize(CW, CH)
        c:SetBackdropColor(M.RGB("panel"))
        local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
        c:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + col * (CW + GAP), -106 - row * (CH + GAP))
        c.icon = M.IconBox(c, 34, nil, "border")
        c.icon:SetPoint("TOPLEFT", 12, -12)
        c.gold = M.Text(c, 12, "gold", "RIGHT")
        c.gold:SetPoint("TOPRIGHT", -12, -14)
        c.name = M.Text(c, 14, "text")
        c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, -1)
        c.name:SetWidth(CW - 12 - 34 - 8 - 80)
        c.name:SetWordWrap(false)
        c.sub = M.Text(c, 10, "mute")
        c.sub:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -4)
        c.sub:SetWidth(CW - 12 - 34 - 8 - 12)
        c.sub:SetWordWrap(false)
        c.profs = {}
        for j = 1, 2 do
            local r = {}
            local y = -54 - (j - 1) * 24
            r.icon = c:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(18, 18)
            r.icon:SetPoint("TOPLEFT", 12, y)
            r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.name = M.Text(c, 10, "text")
            r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 7, 1)
            r.rank = M.Text(c, 10, "mute", "RIGHT")
            r.rank:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, y + 1)
            r.bar = M.Bar(c, CW - 12 - 18 - 7 - 12, 5, "gold")
            r.bar:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 7, 0)
            c.profs[j] = r
        end
        c.none = M.Text(c, 10, "dim")
        c.none:SetPoint("TOPLEFT", 12, -60)
        c.none:SetText(L["No profession noted yet"])
        c.cd = M.Text(c, 10, "mute")
        c.cd:SetPoint("BOTTOMLEFT", 12, 10)
        c.seen = M.Text(c, 10, "dim", "RIGHT")
        c.seen:SetPoint("BOTTOMRIGHT", -12, 10)
        c:SetScript("OnClick", function(s) if s.e then P.Open(s.e.key) end end)
        MakeGlow(c)
        c:SetScript("OnEnter", function(s) s.hover = true; Glow(s, i, GetTime()) end)
        c:SetScript("OnLeave", function(s) s.hover = false; Glow(s, i, GetTime()) end)
        cards[i] = c
    end
    P.cards = cards
    -- the shimmer runs only while the cards are on screen (an OnUpdate does nothing while its frame is hidden)
    local since = 0
    ov:SetScript("OnUpdate", function(_, dt)
        since = since + (dt or 0)
        if since < 1 / GLOW_FPS then return end
        since = 0
        local t = GetTime()
        for i, c in ipairs(cards) do
            if c:IsShown() then Glow(c, i, t) end
        end
    end)
    local offset = 0                                                   -- (rows scrolled, with more than nine characters)
    ov:EnableMouseWheel(true)
    ov:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, offset - delta)
        P.RefreshCards(true)
    end)

    local function FillCard(c, e, animate)
        c.e = e
        SetClassIcon(c.icon, e.class)
        c.icon:SetAccent(e.mine and "gold" or "border")
        c.name:SetText(e.name)
        c.name:SetTextColor(ClassColor(e.class))
        M.FitText(c.name, 14, 11)
        local where = e.zone and ("  -  " .. e.zone) or ""
        c.sub:SetText(Who(e) .. where)
        c.gold:SetText(Money(e.gold))
        c.cr, c.cg, c.cb = ClassColor(e.class)
        if not e.class then c.cr, c.cg, c.cb = M.RGB("border") end
        c:SetBackdropColor(M.RGB("panel"))
        PaintCard(c)
        Glow(c, 1, GetTime())
        local two = A.MainTwo(e)
        c.none:SetShown(two[1] == nil)
        for j, r in ipairs(c.profs) do
            local pr = two[j]
            local on = pr ~= nil
            r.icon:SetShown(on); r.name:SetShown(on); r.rank:SetShown(on); r.bar:SetShown(on)
            if on then
                r.icon:SetTexture(A.ICONS[pr.key])
                r.name:SetText(L[pr.name])
                r.rank:SetText(SkillText(pr))
                local frac = math.min(1, pr.rank / 300)
                r.bar:SetColor(pr.rank >= 300 and "green" or "gold")
                if animate then
                    r.bar:SetProgress(0, true)
                    C_Timer.After(0.05 * j, function() r.bar:SetProgress(frac) end)
                else
                    r.bar:SetProgress(frac, true)
                end
            end
        end
        c.cd:SetText(CooldownLine(e.key) or "")
        c.seen:SetText(e.mine and L["playing now"] or A.Ago(e.seen))
    end

    function P.RefreshCards(quiet)
        local list = A.List()
        P.list = list
        local rows = math.ceil(#list / COLS)
        offset = math.max(0, math.min(offset, rows - ROWS))
        local gold, n = 0, #list
        for _, e in ipairs(list) do gold = gold + (e.gold or 0) end
        ov.sum:SetText((L["%d characters   Gold on all of them: %s"]):format(n, FG.FormatMoneyShort(gold)))
        ov.pages:SetText(rows > ROWS and (L["Scroll for more (%d - %d of %d)"]):format(offset * COLS + 1, math.min(n, (offset + ROWS) * COLS), n) or "")
        ov.empty:SetShown(n == 0)
        for i, c in ipairs(cards) do
            local e = list[offset * COLS + i]
            c:SetShown(e ~= nil)
            if e then FillCard(c, e, not quiet) end
        end
    end

    ---------------------------------------------------------------------------
    -- One character
    ---------------------------------------------------------------------------
    local d = CreateFrame("Frame", nil, p)
    d:SetAllPoints(p)
    d:Hide()
    P.detail = d
    d.back = M.Button(d, L["All characters"], 130, 24)
    d.back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -26)               -- clear of the window's close button
    d.back:SetScript("OnClick", function() P.Close() end)
    d.icon = M.IconBox(d, 44, nil, "gold")
    d.icon:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -22)
    d.name = M.Text(d, 22, "text")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 10, -2)
    d.sub = M.Text(d, 11, "mute")
    d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -5)
    d.sub:SetWidth(560); d.sub:SetWordWrap(false)

    -- four tiles: gold on hand, today, bags, bank
    d.tiles = {}
    local TILES = { { L["GOLD ON HAND"] }, { L["TODAY"] }, { L["BAGS WORTH"], L["What the items in its bags fetch on the Auction House."] },
                    { L["BANK WORTH"], L["What the items in its bank fetch on the Auction House."] } }
    local tw = (CONTENT_W - 3 * 8) / 4
    for i, t in ipairs(TILES) do
        local b = M.Panel(d, "panel", "border")
        b:SetSize(tw, 46)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (tw + 8), -80)
        b.label = M.Text(b, 10, "mute")
        b.label:SetPoint("TOPLEFT", 10, -8)
        b.label:SetText(t[1])
        b.value = M.Text(b, 15, "text")
        b.value:SetPoint("BOTTOMLEFT", 10, 7)
        if t[2] then
            b:EnableMouse(true)
            b:SetScript("OnEnter", function(s) GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(t[2], 1, 1, 1, true); GameTooltip:Show() end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        d.tiles[i] = b
    end
    d.tiles[1].value:SetTextColor(M.RGB("gold"))

    -- left: professions, then cooldowns
    local LW = 300
    local function Title(text, x, y)
        local t = M.Text(d, 11, "gold")
        t:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
        t:SetText(text)
        return t
    end
    d.profTitle = Title(L["PROFESSIONS"], 28, -142)
    d.profRows = {}
    for i = 1, 7 do
        local r = CreateFrame("Frame", nil, d)
        r:SetSize(LW, 30)
        r:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -162 - (i - 1) * 32)
        r.icon = M.IconBox(r, 26, nil, "border")
        r.icon:SetPoint("LEFT", 0, 0)
        r.name = M.Text(r, 11, "text")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
        r.rank = M.Text(r, 10, "mute", "RIGHT")
        r.rank:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
        r.bar = M.Bar(r, LW - 34, 7, "gold")
        r.bar:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 1)
        d.profRows[i] = r
    end
    d.noProf = M.Text(d, 11, "dim")
    d.noProf:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -166)
    d.noProf:SetText(L["No profession noted yet: log in on this character once."])
    d.cdTitle = Title(L["COOLDOWNS"], 28, -400)
    d.cdLines = {}
    for i = 1, 4 do
        local l = M.Text(d, 11, "text")
        l:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -420 - (i - 1) * 18)
        l:SetWidth(LW); l:SetWordWrap(false)
        d.cdLines[i] = l
    end
    d.recipes = M.Text(d, 10, "mute")
    d.recipes:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 46)
    d.recipes:SetWidth(LW)
    d.forget = M.Button(d, L["Forget this character"], 170, 24)
    d.forget:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 14)
    d.forget.tip = L["Removes this character from Capitalism!'s lists (for one you deleted or moved). It comes back if it logs in again."]
    d.forget:SetScript("OnClick", function()
        local key = P.key
        if not key then return end
        if StaticPopupDialogs and StaticPopup_Show then
            StaticPopupDialogs["CAPITALISM_FORGET_CHAR"] = StaticPopupDialogs["CAPITALISM_FORGET_CHAR"] or {
                button1 = ACCEPT or "Yes", button2 = CANCEL or "No",
                timeout = 0, whileDead = true, hideOnEscape = true,
            }
            local dlg = StaticPopupDialogs["CAPITALISM_FORGET_CHAR"]
            dlg.text = (L["Forget %s? Its gold, bags, bank and cooldowns are removed from Capitalism!."]):format((key:match("^(.-)%-") or key))
            dlg.OnAccept = function() if A.Forget(key) then P.Close() end end
            StaticPopup_Show("CAPITALISM_FORGET_CHAR")
        elseif A.Forget(key) then
            P.Close()
        end
    end)

    -- right: the bank (or bags) snapshot
    local RX, RW = 28 + LW + 30, CONTENT_W - LW - 30
    d.bankTitle = Title(L["BANK"], RX, -142)
    P.where = "bank"
    d.seg = M.Segments(d, { { "bank", L["Bank"] }, { "bags", L["Bags"] } }, function() return P.where end,
        function(k) P.where = k; P.FillItems() end, 140)
    d.seg:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28, -136)
    d.when = M.Text(d, 10, "mute")
    d.when:SetPoint("TOPLEFT", d.bankTitle, "BOTTOMLEFT", 0, -4)
    d.when:SetWidth(RW - 150); d.when:SetWordWrap(false)
    d.list = M.List(d, RW, 13 * ITEM_ROW, ITEM_ROW, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = M.Text(r, 11, "text")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetWidth(RW - 10 - 28 - 160); r.name:SetWordWrap(false)
        r.each = M.Text(r, 10, "mute", "RIGHT")
        r.each:SetPoint("RIGHT", -86, 0)
        r.worth = M.Text(r, 11, "text", "RIGHT")
        r.worth:SetPoint("RIGHT", -6, 0)
        r:SetScript("OnEnter", function(s)
            if not s.e then return end
            GameTooltip:SetOwner(s, "ANCHOR_LEFT")
            pcall(GameTooltip.SetItemByID, GameTooltip, s.e.id)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s)
            if s.e and IsShiftKeyDown() and ChatEdit_InsertLink then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(s.e.id)
                if link then ChatEdit_InsertLink(link) end
            end
        end)
        return r
    end, function(r, e)
        r.e = e
        r.icon:SetTexture(FG:ItemIcon(e.id))
        r.name:SetText(FG:ColoredItemName(e.id) .. (e.n > 1 and ("|cff8b93a0 x" .. e.n .. "|r") or ""))
        r.each:SetText(e.price and (e.n > 1 and FG.FormatMoneyShort(e.price) or "") or "")
        r.worth:SetText(e.price and FG.FormatMoneyShort(e.price * e.n) or "|cff8b93a0-|r")
    end)
    d.list:SetPoint("TOPLEFT", p, "TOPLEFT", RX, -184)
    M.Backing(d, RX - 10, -130, RW + 18, (184 + 13 * ITEM_ROW + 8) - 130)
    d.itemsEmpty = M.Text(d, 11, "mute", "CENTER")
    d.itemsEmpty:SetPoint("CENTER", d.list, "CENTER", 0, 0)
    d.itemsEmpty:SetWidth(RW - 40)

    function P.FillItems()
        local e = P.entry
        if not e then return end
        local bags, bank, bankT = A.Items(e.key)
        local items = P.where == "bank" and bank or bags
        local rows = {}
        for id, n in pairs(items) do
            local price = FG.GetPrice and FG:GetPrice(id)
            rows[#rows + 1] = { id = id, n = n, price = type(price) == "number" and price or nil }
        end
        table.sort(rows, function(a, b)
            local wa, wb = (a.price or 0) * a.n, (b.price or 0) * b.n
            if wa ~= wb then return wa > wb end
            return a.id < b.id
        end)
        d.list:SetData(rows)
        d.bankTitle:SetText(P.where == "bank" and L["BANK"] or L["BAGS"])
        if P.where == "bank" then
            d.when:SetText(bankT and (L["As it was %s"]):format(A.Ago(bankT)) or "")
            d.itemsEmpty:SetText(bankT and L["The bank was empty."] or (L["No bank snapshot yet: open the bank on %s once."]):format(e.name))
        else
            d.when:SetText(e.mine and L["Now"] or (L["As it was %s"]):format(A.Ago(e.seen)))
            d.itemsEmpty:SetText(L["Nothing in the bags."])
        end
        d.itemsEmpty:SetShown(#rows == 0)
        d.seg:Refresh()
    end

    function P.FillDetail(animate)
        local e
        for _, x in ipairs(A.List()) do if x.key == P.key then e = x end end
        if not e then P.Close() return end
        P.entry = e
        SetClassIcon(d.icon, e.class)
        d.name:SetText(e.name)
        d.name:SetTextColor(ClassColor(e.class))
        local parts = { Who(e) }
        if e.guild and e.guild ~= "" then parts[#parts + 1] = "<" .. e.guild .. ">" end
        if e.zone then parts[#parts + 1] = e.zone end
        parts[#parts + 1] = e.mine and L["playing now"] or (L["seen %s"]):format(A.Ago(e.seen))
        d.sub:SetText(table.concat(parts, "  -  "))
        local bags, bank, bankT = A.Items(e.key)
        d.tiles[1].value:SetText(Money(e.gold))
        local today = e.goldToday
        d.tiles[2].value:SetText(today and ((today >= 0 and "|cff4dd08a+" or "|cffff6060-") .. FG.FormatMoneyShort(math.abs(today)) .. "|r") or Money(nil))
        d.tiles[3].value:SetText(Money(Worth(bags)))
        d.tiles[4].value:SetText(bankT and Money(Worth(bank)) or Money(nil))
        -- professions
        local profs = A.Profs(e)
        d.noProf:SetShown(#profs == 0)
        for i, r in ipairs(d.profRows) do
            local pr = profs[i]
            r:SetShown(pr ~= nil)
            if pr then
                r.icon:SetIcon(A.ICONS[pr.key])
                r.icon:SetAccent(pr.main and "gold" or "border")
                r.name:SetText(L[pr.name])
                r.rank:SetText(SkillText(pr))
                local frac = math.min(1, pr.rank / 300)
                r.bar:SetColor(pr.rank >= 300 and "green" or "gold")
                if animate then
                    r.bar:SetProgress(0, true)
                    C_Timer.After(0.06 * i, function() r.bar:SetProgress(frac) end)
                else
                    r.bar:SetProgress(frac, true)
                end
            end
        end
        -- cooldowns
        local cds = A.Cooldowns(e.key)
        for i, l in ipairs(d.cdLines) do
            local c = cds[i]
            if c then
                local label = c.group == "transmute" and L["Transmute"] or c.label
                l:SetText(c.left <= 0 and ("|cff4dd08a" .. (L["%s: ready"]):format(label) .. "|r") or (L["%s: %s"]):format(label, A.Left(c.left)))
            else
                l:SetText(i == 1 and ("|cff8b93a0" .. L["No profession cooldowns noted."] .. "|r") or "")
            end
        end
        local n = A.RecipeCount(e)
        d.recipes:SetText(n and (L["Recipes known: %d"]):format(n) or L["Recipes known: open its profession windows once to note them."])
        d.forget:SetShown(not e.mine)
        P.FillItems()
    end

    function P.Open(key)
        P.key = key
        P.where = "bank"
        head:Hide(); if head.subFs then head.subFs:Hide() end
        ov:Hide()
        d:Show()
        P.FillDetail(true)
    end
    function P.Close()
        P.key, P.entry = nil, nil
        d:Hide()
        head:Show(); if head.subFs then head.subFs:Show() end
        ov:Show()
        P.RefreshCards()
    end

    local obj = {}
    function obj:Refresh(why)
        if A.Save then pcall(A.Save) end                       -- (this character as it is right now)
        if P.key then P.FillDetail(why ~= "names") else P.RefreshCards(why == "names") end
    end
    P.obj = obj
    FG.AltsPage = P
    return obj
end, nil, L["Alts"])
