-- Capitalism!: the Scouting page. Every seller a scouting scan found, like a list of routes, in two views:
--   Crafts - who mass-produces crafts (every profession, or one): how many auctions, of how many crafts, what they ask and what they make
--            (what their crafts fetch at the market price after the cut, less what they cost to make)
--   Drops  - who farms: sellers listing a mass amount of a drop (essences, cloth, leather, herbs, ore, skins) - worth 10 gold or more at the
--            market price, and well above what the other sellers of it list
-- A seller opens to every item of theirs in the view. The data: Pocket.lua.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local CONTENT_W = 766
local ROW_H, ROWS = 24, 15

local function Money(c) return c and FG.FormatMoneyShort(c) or "|cff8b93a0-|r" end
local function Signed(c)
    if not c then return "|cff8b93a0-|r" end
    if c >= 0 then return "|cff4dd08a+|r" .. FG.FormatMoneyShort(c) end
    return "|cffff6060-|r" .. FG.FormatMoneyShort(-c)
end
local function Ago(t)
    if FG.Alts and FG.Alts.Ago then return FG.Alts.Ago(t) end
    return ""
end

-- a header row of column titles: { x, width, justify } (the texts are set by the view)
local function Columns(parent, p, y, cols)
    local out = {}
    for i, c in ipairs(cols) do
        local t = M.Text(parent, 10, "mute", c[3] or "LEFT")
        t:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + c[1], y)
        t:SetWidth(c[2])
        out[i] = t
    end
    return out
end
local function SetTitles(heads, titles)
    for i, t in ipairs(heads) do t:SetText(titles[i] or "") end
end

-- a list row: a stripe, a highlight, and cells placed like the columns
local function RowBase(list, i)
    local r = CreateFrame("Button", nil, list)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
    return r
end
local function Cell(r, size, color, x, w, justify)
    local t = M.Text(r, size, color, justify or "LEFT")
    t:SetPoint("LEFT", r, "LEFT", x, 0)
    t:SetWidth(w); t:SetWordWrap(false)
    return t
end
local function Pct(x) return x and (math.floor(x * 100 + 0.5) .. "%") or "|cff8b93a0-|r" end

M.AddPage("pocket", L["Scouting"], "Interface\\Icons\\INV_Misc_Spyglass_03", function(p)
    local P = { frame = p }
    local PW = FG.Pocket
    local function Mode() return FG.db.ui.scoutMode == "drops" and "drops" or "crafts" end
    local function Prof() return Mode() == "crafts" and (FG.db.ui.scoutProf or "all") or nil end
    local function ProfName(k)
        if not k or k == "all" then return L["All professions"] end
        return FG.PROF and FG.PROF[k] and L[FG.PROF[k].name] or k
    end
    local head = M.Heading(p, L["Scouting"], L["Who mass-produces crafts, and who farms goods in bulk."])

    ---------------------------------------------------------------------------
    -- Every seller
    ---------------------------------------------------------------------------
    local ov = CreateFrame("Frame", nil, p)
    ov:SetAllPoints(p)
    P.ov = ov
    ov.scan = M.Button(ov, L["Scout"], 130, 26, true)
    ov.scan:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -26)            -- clear of the window's close button
    ov.scan:SetScript("OnClick", function() FG:StartScoutScan(Mode(), Prof()); P.Refresh() end)
    ov.sum = M.Text(ov, 10, "mute", "RIGHT")
    ov.sum:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -60)
    ov.sum:SetWidth(330); ov.sum:SetWordWrap(false)
    -- the view: Crafts or Drops
    ov.mode = M.Segments(ov, { { "crafts", L["Crafts"] }, { "drops", L["Drops"] } }, Mode,
        function(k) FG.db.ui.scoutMode = k; P.Refresh() end, 170)
    ov.mode:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -80)
    -- Crafts: the profession
    ov.prof = M.Button(ov, "", 160, 26)
    ov.prof:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + 180, -80)
    ov.prof:SetScript("OnClick", function(s)
        local items = { { text = L["All professions"], func = function() FG.db.ui.scoutProf = "all"; P.Refresh() end } }
        for _, e in ipairs(PW.Professions()) do
            local k = e.key
            items[#items + 1] = { text = e.name, func = function() FG.db.ui.scoutProf = k; P.Refresh() end }
        end
        FG:ShowMenu(s, L["Profession"], items)
    end)
    -- Crafts: only sellers with several auctions
    ov.sw = M.Switch(ov, function() return FG.db.ui.pocketAll ~= true end, function(v) FG.db.ui.pocketAll = not v; P.Refresh() end)
    ov.sw:SetPoint("TOPRIGHT", p, "TOPRIGHT", -228, -83)
    ov.swText = M.Text(ov, 11, "text")
    ov.swText:SetPoint("LEFT", ov.sw, "RIGHT", 8, 0)
    ov.swText:SetText(L["Only mass producers (3+ auctions)"])
    ov.heads = Columns(ov, p, -114, {
        { 30, 180 }, { 214, 60, "RIGHT" }, { 280, 46, "RIGHT" }, { 340, 200 }, { 546, 90, "RIGHT" }, { 642, 106, "RIGHT" },
    })
    ov.list = M.List(ov, CONTENT_W, ROWS * ROW_H, ROW_H, function(list, i)
        local r = RowBase(list, i)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Cell(r, 12, "text", 30, 180)
        r.auctions = Cell(r, 11, "text", 214, 60, "RIGHT")
        r.kinds = Cell(r, 11, "text", 280, 46, "RIGHT")
        r.top = Cell(r, 11, "mute", 340, 200)
        r.listed = Cell(r, 11, "text", 546, 90, "RIGHT")
        r.profit = Cell(r, 11, "text", 642, 106, "RIGHT")
        r:SetScript("OnClick", function(s) if s.e then P.Open(s.e.name) end end)
        r:SetScript("OnEnter", function(s)
            if not s.e then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(s.e.name, 1, 1, 1)
            if Mode() == "drops" then
                GameTooltip:AddLine((L["%d items in mass amounts: %d in all"]):format(s.e.kinds, s.e.units), 0.8, 0.8, 0.8)
            else
                GameTooltip:AddLine((L["%d auctions of %d crafts, %d items in all"]):format(s.e.auctions, s.e.kinds, s.e.units), 0.8, 0.8, 0.8)
            end
            GameTooltip:AddLine((L["Seen %s"]):format(Ago(s.e.seen)), 0.55, 0.58, 0.63)
            GameTooltip:AddLine(L["Click to see everything they post."], 1, 0.82, 0)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, e)
        r.e = e
        local drops = Mode() == "drops"
        r.icon:SetTexture(e.top and FG:ItemIcon(e.top) or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.name:SetText(e.name)
        r.auctions:SetText(drops and e.units or e.auctions)
        r.kinds:SetText(e.kinds)
        r.top:SetText(e.top and (FG:ColoredItemName(e.top) .. (e.topA > 1 and ("|cff8b93a0 x" .. e.topA .. "|r") or "")) or "")
        r.listed:SetText(Money(e.listed))
        r.profit:SetText(Signed(e.profit))
    end)
    ov.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -132)
    M.Backing(ov, 20, -108, CONTENT_W + 16, (132 + ROWS * ROW_H + 6) - 108)
    ov.empty = M.Text(ov, 12, "mute", "CENTER")
    ov.empty:SetPoint("TOP", ov.list, "TOP", 0, -60)
    ov.empty:SetWidth(560); ov.empty:SetWordWrap(true)
    ov.note = M.Text(ov, 10, "dim")
    ov.note:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -(132 + ROWS * ROW_H + 14))
    ov.note:SetWidth(CONTENT_W); ov.note:SetWordWrap(true)

    -- while a scouting scan runs: its progress on the page, twice a second
    local tick = 0
    ov:SetScript("OnUpdate", function(_, dt)
        tick = tick + (dt or 0)
        if tick < 0.5 then return end
        tick = 0
        if FG.scan and FG.scan.watch then ov.sum:SetText(FG.status or ""); ov.scan:SetEnabled(false)
        elseif not ov.scan:IsEnabled() and not FG.scan and FG.ahOpen then ov.scan:SetEnabled(true) end
    end)

    function P.FillList()
        local mode, prof = Mode(), Prof()
        local drops = mode == "drops"
        ov.mode:Refresh()
        ov.prof:SetShown(not drops)
        ov.prof:SetLabel(ProfName(prof) .. "  v")
        ov.sw:SetShown(not drops); ov.swText:SetShown(not drops)
        if drops then
            SetTitles(ov.heads, { L["Seller"], L["Units"], L["Items"], L["Farms most"], L["Market value"], L["After the cut"] })
            ov.note:SetText((L["Drops: a seller shows when they list a mass amount of an item - worth %s or more at the market price, and at least twice what the median seller of it lists. Market value: at your last full scan's prices."]):format(FG.FormatMoneyShort(PW.DROP_MIN)))
            ov.scan.tip = L["Searches the drops (essences, cloth, leather, herbs, ore, skins) listed for 10 gold or more at your last full scan, the most gold first (up to 300, about a second each), and notes who posts them. The Auction House must be open."]
        else
            SetTitles(ov.heads, { L["Seller"], L["Auctions"], L["Crafts"], L["Posts most"], L["Listed for"], L["Est. profit"] })
            ov.note:SetText(L["Est. profit: what their crafts fetch at the market price (your last full scan) after the cut, less what they cost to make at today's prices. Materials (bars, cloth, leather, essences) are left out."])
            ov.scan.tip = (L["Searches the crafts of %s that were listed at your last full scan, the most profitable first (up to 300, about a second each; with every profession, they take turns), and notes who posts each one. The Auction House must be open."]):format(ProfName(prof))
        end
        local all = PW.Sellers(mode, prof)
        local only = not drops and FG.db.ui.pocketAll ~= true
        local rows = {}
        for _, e in ipairs(all) do if not only or e.several then rows[#rows + 1] = e end end
        ov.list:SetData(rows, true)
        ov.sw:Refresh()
        ov.scan:SetEnabled(not FG.scan and FG.ahOpen and true or false)
        local t, n = PW.LastScan(mode)
        if FG.scan and FG.scan.watch then
            ov.sum:SetText(FG.status or "")
        elseif t then
            ov.sum:SetText((drops and L["Last scouting of drops %s: %d searched, %d sellers"] or L["Last scouting of crafts %s: %d searched, %d sellers (%d shown)"])
                :format(Ago(t), n or 0, #all, #rows))
        else
            ov.sum:SetText(FG.ahOpen and "" or L["Open the Auction House to scout."])
        end
        ov.empty:SetShown(#rows == 0)
        if not t then
            ov.empty:SetText(drops and L["No scouting of drops yet. At the Auction House, pick Drops and click Scout: it searches the drops listed at your last full scan and notes who posts them in mass amounts."]
                or L["No scouting of crafts yet. At the Auction House, click Scout: it searches the crafts listed at your last full scan, one at a time, and notes who posts them. (A full scan does not say who posted an auction; an item search does.)"])
        elseif drops then
            ov.empty:SetText(L["Nobody lists a mass amount of a drop right now."])
        elseif #all > 0 then
            ov.empty:SetText(L["Nobody posts 3 or more crafts here right now. Turn off the switch to see every seller."])
        else
            ov.empty:SetText(prof ~= "all" and (L["No sellers of %s crafts found. Scout with this profession picked to search its crafts."]):format(ProfName(prof))
                or L["The scouting scan found no other sellers of crafts."])
        end
    end

    ---------------------------------------------------------------------------
    -- One seller
    ---------------------------------------------------------------------------
    local d = CreateFrame("Frame", nil, p)
    d:SetAllPoints(p)
    d:Hide()
    P.detail = d
    d.back = M.Button(d, L["All sellers"], 130, 24)
    d.back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -26)
    d.back:SetScript("OnClick", function() P.Close() end)
    d.name = M.Text(d, 22, "text")
    d.name:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -24)
    d.sub = M.Text(d, 11, "mute")
    d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -6)
    d.sub:SetWidth(560); d.sub:SetWordWrap(false)
    d.tiles = {}
    local tw = (CONTENT_W - 3 * 8) / 4
    for i = 1, 4 do
        local b = M.Panel(d, "panel", "border")
        b:SetSize(tw, 46)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (tw + 8), -80)
        b.label = M.Text(b, 10, "mute")
        b.label:SetPoint("TOPLEFT", 10, -8)
        b.value = M.Text(b, 15, "text")
        b.value:SetPoint("BOTTOMLEFT", 10, 7)
        d.tiles[i] = b
    end
    local DROWS = 13
    d.heads = Columns(d, p, -146, {
        { 30, 224 }, { 256, 54, "RIGHT" }, { 314, 86, "RIGHT" }, { 404, 86, "RIGHT" }, { 494, 86, "RIGHT" }, { 584, 96, "RIGHT" }, { 684, 66, "RIGHT" },
    })
    d.list = M.List(d, CONTENT_W, DROWS * ROW_H, ROW_H, function(list, i)
        local r = RowBase(list, i)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Cell(r, 11, "text", 30, 224)
        r.auctions = Cell(r, 11, "text", 256, 54, "RIGHT")
        r.each = Cell(r, 11, "mute", 314, 86, "RIGHT")
        r.market = Cell(r, 11, "text", 404, 86, "RIGHT")
        r.cost = Cell(r, 11, "mute", 494, 86, "RIGHT")
        r.profit = Cell(r, 11, "text", 584, 96, "RIGHT")
        r.known = Cell(r, 10, "mute", 684, 66, "RIGHT")
        r:SetScript("OnEnter", function(s)
            if not s.e then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, s.e.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine((L["%s posts %d (%d auctions), the cheapest at %s each"]):format(P.name or "", s.e.units, s.e.auctions, Money(s.e.lowest)), 1, 0.82, 0, true)
            if s.e.median then
                GameTooltip:AddLine((L["The median seller of it lists %d."]):format(math.floor(s.e.median + 0.5)), 0.8, 0.8, 0.8, true)
            end
            GameTooltip:AddLine((L["Searched %s"]):format(Ago(s.e.t)), 0.55, 0.58, 0.63)
            GameTooltip:AddLine(L["Right-click: Find item on AH (and for a craft: Craft Queue, where to learn it)"], 0.55, 0.58, 0.63, true)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s, button)
            if not s.e then return end
            if button == "RightButton" then FG:ShowRowMenu(s, { itemId = s.e.id })
            elseif IsShiftKeyDown() and ChatEdit_InsertLink then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(s.e.id)
                if link then ChatEdit_InsertLink(link) end
            end
        end)
        return r
    end, function(r, e)
        r.e = e
        local drops = Mode() == "drops"
        r.icon:SetTexture(FG:ItemIcon(e.id))
        r.name:SetText(FG:ColoredItemName(e.id) .. (e.units > 1 and ("|cff8b93a0 x" .. e.units .. "|r") or ""))
        r.auctions:SetText(drops and e.units or e.auctions)
        r.each:SetText(Money(e.each))
        r.market:SetText(Money(e.market))
        if drops then
            r.cost:SetText(Pct(e.share))
            r.profit:SetText(Money(e.profit))
            r.known:SetText("")
        else
            r.cost:SetText(Money(e.cost))
            r.profit:SetText(Signed(e.profit))
            if not e.r then r.known:SetText("")
            elseif e.known then r.known:SetText("|cff4dd08a" .. L["you know it"] .. "|r")
            else r.known:SetText(L["not known"]) end
        end
    end)
    d.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -164)
    M.Backing(d, 20, -140, CONTENT_W + 16, (164 + DROWS * ROW_H + 6) - 140)

    function P.FillDetail()
        local mode, prof = Mode(), Prof()
        local drops = mode == "drops"
        local rows = PW.Seller(P.name, mode, prof)
        if #rows == 0 then P.Close() return end
        local units, auctions, listed, profit, seen = 0, 0, 0, nil, 0
        for _, e in ipairs(rows) do
            units, auctions = units + e.units, auctions + e.auctions
            listed = listed + (drops and (e.market or 0) * e.units or e.listed)
            if e.profit then profit = (profit or 0) + e.profit end
            if (e.t or 0) > seen then seen = e.t end
        end
        d.name:SetText(P.name)
        if drops then
            d.sub:SetText((L["Mass listings of %d drops: %d items in %d auctions  -  seen %s"]):format(#rows, units, auctions, Ago(seen)))
            SetTitles(d.heads, { L["Item"], L["Units"], L["Their price"], L["Market"], L["Share"], L["After the cut"], "" })
            local t = { { L["UNITS"], units }, { L["ITEMS"], #rows }, { L["MARKET VALUE"], Money(listed) }, { L["AFTER THE CUT"], Money(profit) } }
            for i, b in ipairs(d.tiles) do b.label:SetText(t[i][1]); b.value:SetText(t[i][2]) end
        else
            d.sub:SetText((L["%d items in %d auctions  -  seen %s"]):format(units, auctions, Ago(seen)) .. (prof ~= "all" and ("  -  " .. ProfName(prof)) or ""))
            SetTitles(d.heads, { L["Craft"], L["Auctions"], L["Their price"], L["Market"], L["Your cost"], L["Profit, all"], L["Recipe"] })
            local t = { { L["AUCTIONS"], auctions }, { L["CRAFTS"], #rows }, { L["LISTED FOR"], Money(listed) }, { L["EST. PROFIT"], Signed(profit) } }
            for i, b in ipairs(d.tiles) do b.label:SetText(t[i][1]); b.value:SetText(t[i][2]) end
        end
        d.list:SetData(rows, true)
    end

    function P.Open(name)
        P.name = name
        head:Hide(); if head.subFs then head.subFs:Hide() end
        ov:Hide()
        d:Show()
        d.list.offset = 0
        P.FillDetail()
    end
    function P.Close()
        P.name = nil
        d:Hide()
        head:Show(); if head.subFs then head.subFs:Show() end
        ov:Show()
        P.FillList()
    end
    function P.Refresh()
        if P.name then P.FillDetail() else P.FillList() end
    end

    local obj = {}
    function obj:Refresh() P.Refresh() end
    P.obj = obj
    FG.PocketPage = P
    return obj
end, nil, L["Scouting"])
