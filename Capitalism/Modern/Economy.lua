-- Capitalism!: Modern GUI - Economy: everything that is auction data in one place. Five lists, one at a time:
--   Gathering (what skinning, herbalism and mining are worth), Crafting (profit of every recipe), Vendor flips (buy from a vendor,
--   sell on the Auction House), Recipes (what each recipe costs to learn and what it is worth) and Items (every item with a price).
-- The lists are the ones of the Classic window (UI.lua builds them); this page only draws them in the Modern style: tabs for the lists,
-- chips for the profession, a search box, the filters of that list, and a table whose columns can be sorted.
local ADDON, FG = ...
local M = FG.M
local D = FG.Data

local W = 766
local ROWS, ROW_H = 14, 22
local MAXC = 8

local SECTIONS = {
    { key = "gather", label = "Gathering", tab = 1, icon = "Interface\\Icons\\Trade_Herbalism",
      tip = "What skinning, herbalism and mining are worth: the price of what you gather, and where." },
    { key = "craft", label = "Crafting", tab = 2, icon = "Interface\\Icons\\Trade_Engineering",
      tip = "Every recipe: what it costs to make, what it sells for, the profit and how fast it sells." },
    { key = "vendor", label = "Vendor flips", tab = 3, icon = "Interface\\Icons\\INV_Misc_Coin_02",
      tip = "Recipes whose materials a vendor sells: buy there, craft, sell on the Auction House." },
    { key = "recipes", label = "Recipes", tab = 4, icon = "Interface\\Icons\\INV_Scroll_03",
      tip = "What each recipe costs to learn, and what you get back by making it." },
    { key = "items", label = "Items", items = true, icon = "Interface\\Icons\\INV_Misc_Bag_10",
      tip = "Every item with a saved Auction House price: price, how many are listed and how fast it sells." },
}

local E = { views = {}, cache = {} }

local function Cfg()
    FG.db.mecon = FG.db.mecon or { section = "craft", sub = {}, search = "" }
    return FG.db.mecon
end

---------------------------------------------------------------------------
-- The Items list (the Items tab of the Classic window, without its panel: the details are in the tooltip)
---------------------------------------------------------------------------
local ITEM_FILTERS = { { "all", "All" }, { "crafted", "Crafted" }, { "recipes", "Recipe items" } }

-- Every item with a price is a few thousand. Asking the game for all their names at once freezes it (the Classic tab learned that
-- the hard way), so the list is made a slice at a time: 120 items every 30 ms, asking for the names the game has not loaded in small
-- numbers, and the table is redrawn now and then as it grows.
local shippedNames, craftedSet, recipeSet
local function ShippedName(id)
    if not shippedNames then
        shippedNames, craftedSet, recipeSet = {}, {}, {}
        for itemId, name in pairs(D.recipeMarketNames or {}) do shippedNames[itemId] = name end
        for _, data in pairs(D.recipeSrc or {}) do
            if data[1] and data[1] ~= 0 then
                recipeSet[data[1]] = true
                if data[2] and not shippedNames[data[1]] then shippedNames[data[1]] = data[2] end
            end
        end
        for _, r in ipairs(D.recipes or {}) do craftedSet[r[4]] = true end
    end
    return (D.names and D.names[id]) or shippedNames[id]
end

local function ItemsState()
    local stamp = FG:PlanStamp():gsub("|%d+$", "")
    local S = E.items
    if S and S.stamp == stamp then return S end
    S = { stamp = stamp, list = {}, ids = {}, i = 1, pending = {}, requested = 0, rounds = 0, running = false, done = false }
    for id in pairs(FG.db.prices or {}) do S.ids[#S.ids + 1] = id end
    S.total, S.settled = #S.ids, 0          -- the progress shown counts items settled over all rounds, so it never goes back
    ShippedName(0)
    E.items = S
    return S
end

local function PumpItems(redraw)
    local S = ItemsState()
    if S.running or (S.done and #S.pending == 0) then return S end
    S.running = true
    local function Slice()
        if E.items ~= S then S.running = false return end
        local n = 0
        while S.i <= #S.ids and n < 120 do
            local id = S.ids[S.i]
            S.i = S.i + 1
            n = n + 1
            local price = FG:GetPrice(id)
            S.settled = S.settled + 1
            if price then
                local name = ShippedName(id) or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
                if name then
                    S.list[#S.list + 1] = { id = id, name = name, lname = name:lower(), price = price, crafted = craftedSet[id], recipe = recipeSet[id] }
                else
                    S.pending[#S.pending + 1] = id
                    S.settled = S.settled - 1
                    if C_Item and C_Item.RequestLoadItemDataByID and S.requested < 600 then
                        S.requested = S.requested + 1
                        pcall(C_Item.RequestLoadItemDataByID, id)
                    end
                end
            end
        end
        if S.i <= #S.ids then
            if S.i % 2400 < 120 then redraw() end
            C_Timer.After(0.03, Slice)
        else
            S.running, S.done = false, true
            -- names the game had not loaded yet: asked again a little later (a few rounds)
            if #S.pending > 0 and S.rounds < 8 then
                S.rounds = S.rounds + 1
                local again = S.pending
                S.pending, S.ids, S.i, S.requested, S.done = {}, again, 1, 0, false
                C_Timer.After(2.5, function() PumpItems(redraw) end)
            end
            redraw()
        end
    end
    Slice()
    return S
end

local function ItemsView(filter)
    local v = E.views["items_" .. filter]
    if v then return v end
    v = {
        key = "items_" .. filter, icons = true, search = "Search item...", itemsFilter = filter,
        defaultSort = { col = 1, desc = false },
        cols = {
            { label = "Item", w = 300, asc = true, sort = function(e) return e.lname end,
              text = function(e) return FG:ColoredItemName(e.id) end },
            { label = "Price", w = 120, sort = function(e) return e.price end,
              text = function(e) return FG.FormatMoney(e.price) .. FG.TrustMark(FG:PriceTrust(e.id, nil)) end },
            { label = "Listed", w = 80, sort = function(e) return FG:ListedQuantity(e.id) or 0 end,
              text = function(e) local q = FG:ListedQuantity(e.id); return q and tostring(q) or "|cff9a9a9a-|r" end },
            { label = "Sold / day", w = 90,
              sort = function(e) if e.pd == nil then e.pd = FG:SoldPerDay(e.id) or -1 end return e.pd end,
              text = function(e) local p = FG:SoldPerDay(e.id); return p and FG.FormatPerDay(p) or "|cff9a9a9a-|r" end },
            { label = "After the cut", w = 110, sort = function(e) return e.price end,
              text = function(e) return FG.FormatMoney(math.floor(e.price * (1 - FG.AH_CUT))) end },
        },
    }
    v.build = function()
        local S = PumpItems(E.redraw or function() end)
        if filter == "all" then return S.list end
        local out = {}
        for _, e in ipairs(S.list) do
            if (filter == "crafted" and e.crafted) or (filter == "recipes" and e.recipe) then out[#out + 1] = e end
        end
        return out
    end
    v.tooltip = function(e)
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. e.id)
        if not ok then GameTooltip:AddLine(e.name, 1, 1, 1) end
        GameTooltip:AddLine(" ")
        local price, tag = FG:GetPrice(e.id)
        GameTooltip:AddDoubleLine("Auction price:", price and FG.FormatMoney(price) or "-")
        local listed = FG:ListedQuantity(e.id)
        if listed then GameTooltip:AddDoubleLine("Listed:", tostring(listed)) end
        local perDay = FG:SoldPerDay(e.id)
        GameTooltip:AddDoubleLine("Sold per day:", perDay and FG.FormatPerDay(perDay) or "not enough scans yet")
        local _, _, _, _, _, _, _, _, _, _, sell = GetItemInfo(e.id)
        if sell and sell > 0 then GameTooltip:AddDoubleLine("Vendors pay:", FG.FormatMoney(sell)) end
        local vb = D.vendorBuy and D.vendorBuy[e.id]
        if vb then GameTooltip:AddDoubleLine("Vendors sell for:", FG.FormatMoney(vb)) end
    end
    E.views["items_" .. filter] = v
    return v
end

---------------------------------------------------------------------------
-- What the current choice is: a section, a profession (sub) and so a view
---------------------------------------------------------------------------
local function Subs(sec)
    if sec.items then
        local out = {}
        for _, f in ipairs(ITEM_FILTERS) do out[#out + 1] = { label = f[2], view = ItemsView(f[1]) } end
        return out
    end
    local tab = FG.Tabs and FG.Tabs[sec.tab]
    return tab and tab.subs or {}
end

local function Section()
    local c = Cfg()
    for _, s in ipairs(SECTIONS) do if s.key == c.section then return s end end
    return SECTIONS[2]
end

local function CurrentView()
    local sec = Section()
    local subs = Subs(sec)
    local i = math.min(math.max(Cfg().sub[sec.key] or 1, 1), math.max(#subs, 1))
    return subs[i] and subs[i].view, subs, i
end

---------------------------------------------------------------------------
-- Building the list: build, hide unreliable prices, search, sort
---------------------------------------------------------------------------
local function Context()
    local ctx = { skinning = FG:SkillRank(FG.LINE.Skinning), prof = {} }
    for code, p in pairs(FG.PROF or {}) do ctx.prof[code] = FG:SkillRank(p.line) end
    return ctx
end

local function Stamp(v)
    local parts = { FG:PlanStamp(), FG.db.hideThin and 1 or 0 }
    for _, c in ipairs(v.checks or {}) do parts[#parts + 1] = FG.db.ui[c.key] and 1 or 0 end
    return table.concat(parts, "|")
end

local function BaseList(v, force)
    local c = E.cache[v.key]
    local stamp = Stamp(v)
    if v.itemsFilter then stamp = stamp .. "|" .. (E.items and #E.items.list or 0) end
    if c and c.stamp == stamp and not force then return c.list end
    FG:RefreshSkills()
    E.ctx = Context()
    local ok, list = pcall(v.build, FG.db.ui, E.ctx)
    if not ok then geterrorhandler()(list); list = {} end
    list = list or {}
    if FG.db.hideThin and not v.itemsFilter then
        local kept = {}
        for _, e in ipairs(list) do if not e.trust then kept[#kept + 1] = e end end
        list = kept
    end
    E.cache[v.key] = { stamp = stamp, list = list }
    return list
end

local function Sorted(v, base)
    local q = (Cfg().search or ""):lower()
    local list = {}
    for _, e in ipairs(base) do
        if q == "" or (e.name and e.name:lower():find(q, 1, true)) then list[#list + 1] = e end
    end
    local s = FG.db.ui.sort[v.key] or v.defaultSort
    local col = v.cols[s.col] or v.cols[1]
    local keyf, desc = col.sort, s.desc
    table.sort(list, function(a, b)
        local ka, kb = keyf(a), keyf(b)
        if ka == kb then return (a.name or "") < (b.name or "") end
        if type(ka) ~= type(kb) then return tostring(ka) < tostring(kb) end
        if desc then return ka > kb end
        return ka < kb
    end)
    return list
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
M.AddPage("economy", "Economy", M.ICON.gold, function(p)
    M.Heading(p, "Economy", "Everything auction-related in one place: pick a list, a profession, then sort by any column.")
    local P = { pills = {}, chips = {} }

    -- the five lists
    local pw = (W - 4 * 8) / 5
    for i, sec in ipairs(SECTIONS) do
        local b = CreateFrame("Button", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        b:SetSize(pw, 38)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (pw + 8), -84)
        b.icon = M.IconBox(b, 26, sec.icon, "border")
        b.icon:SetPoint("LEFT", 8, 0)
        b.label = M.Text(b, 13, "text")
        b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
        b.label:SetText(sec.label)
        b.sec = sec
        b:SetScript("OnClick", function() Cfg().section = sec.key; P.Refresh(true) end)
        b:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(sec.label, 1, 0.82, 0)
            GameTooltip:AddLine(sec.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        P.pills[i] = b
    end

    -- chips: the profession (or the kind of item)
    for i = 1, 12 do
        local c = M.Button(p, "", 62, 24)
        c:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * 64, -132)
        c.label:SetFont(M.FONT, 10, "")
        c:SetScript("OnClick", function(s) Cfg().sub[Section().key] = s.index; P.Refresh(true) end)
        P.chips[i] = c
    end

    -- search and the filters of the list
    local sbox = M.Panel(p, "track", "border")
    sbox:SetSize(230, 26)
    sbox:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -166)
    local eb = CreateFrame("EditBox", nil, sbox)
    eb:SetPoint("TOPLEFT", 8, -2); eb:SetPoint("BOTTOMRIGHT", -8, 2)
    eb:SetFont(M.FONT, 12, "")
    eb:SetTextColor(M.RGB("text"))
    eb:SetAutoFocus(false)
    local hint = M.Text(sbox, 12, "dim")
    hint:SetPoint("LEFT", 10, 0)
    local pending
    eb:SetScript("OnTextChanged", function(s)
        hint:SetShown(s:GetText() == "")
        Cfg().search = s:GetText()
        if pending then return end
        pending = true
        C_Timer.After(0.25, function() pending = false; P.Refresh(false) end)
    end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function() sbox:SetBackdropBorderColor(M.RGB("gold")) end)
    eb:SetScript("OnEditFocusLost", function() sbox:SetBackdropBorderColor(M.RGB("border")) end)
    P.search, P.hint = eb, hint

    P.checks = {}
    for i = 1, 2 do
        local holder = CreateFrame("Frame", nil, p)
        holder:SetSize(190, 24)
        holder:SetPoint("TOPRIGHT", p, "TOPRIGHT", -28 - (2 - i) * 200, -167)
        holder.sw = M.Switch(holder, function() return holder.key and FG.db.ui[holder.key] end, function(v)
            if holder.key then FG.db.ui[holder.key] = v; P.Refresh(true) end
        end)
        holder.sw:SetPoint("LEFT", 0, 0)
        holder.text = M.Text(holder, 11, "text")
        holder.text:SetPoint("LEFT", holder.sw, "RIGHT", 8, 0)
        P.checks[i] = holder
    end

    -- the table: a header you can click to sort, and the rows
    P.header = CreateFrame("Frame", nil, p)
    P.header:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -202)
    P.header:SetSize(W, 22)
    local bar = P.header:CreateTexture(nil, "BACKGROUND")
    bar:SetAllPoints(); bar:SetColorTexture(M.RGB("panel"))
    P.heads = {}
    for i = 1, MAXC do
        local h = CreateFrame("Button", nil, P.header)
        h.text = M.Text(h, 10, "mute")
        h:SetScript("OnClick", function(s)
            local v = P.view
            if not (v and v.cols[s.index]) then return end
            -- three clicks: the column's first direction, the other direction, then back to the list's own order (no sort chosen)
            local cur = FG.db.ui.sort[v.key]
            local first = not v.cols[s.index].asc
            if not cur or cur.col ~= s.index then FG.db.ui.sort[v.key] = { col = s.index, desc = first }
            elseif cur.desc == first then FG.db.ui.sort[v.key] = { col = s.index, desc = not first }
            else FG.db.ui.sort[v.key] = nil end
            P.Refresh(false)
        end)
        P.heads[i] = h
    end

    P.list = M.List(p, W, ROWS * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        r.stripe:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.C.gold[1], M.C.gold[2], M.C.gold[3], 0.10)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16); r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.cells = {}
        for c = 1, MAXC do r.cells[c] = M.Text(r, 11, "text") end
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnEnter", function(s)
            local e, v = s.entry, P.view
            if not (e and v) then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            if v.tooltip then v.tooltip(e)
            elseif e.itemId then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. e.itemId) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s, button)
            local e = s.entry
            if not e then return end
            if button == "RightButton" then
                if FG.ShowRowMenu then pcall(FG.ShowRowMenu, FG, s, e) end
            elseif IsShiftKeyDown() and (e.itemId or e.id) and ChatEdit_InsertLink then
                local _, link = FG.GetItemInfo and FG.GetItemInfo(e.itemId or e.id)
                if link then ChatEdit_InsertLink(link) end
            elseif e.npcId and FG.ShowNPC then
                if not FG:ShowNPC(e.npcId, e.trainer) and FG.ShowZonesOnMap then FG:ShowZonesOnMap(e.zones, e.trainer) end
            end
        end)
        return r
    end, function(r, e)
        local v = P.view
        r.entry = e
        if v.icons and (e.itemId or e.id) then r.icon:SetTexture(FG:ItemIcon(e.itemId or e.id)); r.icon:Show() else r.icon:Hide() end
        for c = 1, MAXC do
            local col = v.cols[c]
            if col then r.cells[c]:SetText(col.text(e, E.ctx or {})); r.cells[c]:Show() else r.cells[c]:Hide() end
        end
    end)
    P.list:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -226)

    P.empty = M.Text(p, 13, "mute", "CENTER")
    P.empty:SetPoint("CENTER", p, "CENTER", 0, -40)
    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 28, 14)

    -- the columns of the current list: x and width of each, scaled to the width of the table
    function P.Layout(v)
        local total = 0
        for _, c in ipairs(v.cols) do total = total + c.w end
        local avail = W - 30 - 12
        local scale = avail / total
        local x = 26
        P.colx = {}
        for i, c in ipairs(v.cols) do
            local w = c.w * scale
            local just = c.asc and "LEFT" or "RIGHT"
            local h = P.heads[i]
            h:ClearAllPoints(); h:SetPoint("LEFT", P.header, "LEFT", x, 0); h:SetSize(w - 6, 22); h.index = i
            h.text:ClearAllPoints(); h.text:SetAllPoints(h); h.text:SetJustifyH(just)
            h:Show()
            for _, row in ipairs(P.list.rows) do
                local fs = row.cells[i]
                fs:ClearAllPoints(); fs:SetPoint("LEFT", row, "LEFT", x, 0); fs:SetWidth(w - 6); fs:SetJustifyH(just)
            end
            x = x + w
        end
        for i = #v.cols + 1, MAXC do P.heads[i]:Hide() end
    end

    function P.Refresh(rebuild)
        local sec = Section()
        local v, subs, subIndex = CurrentView()
        P.view = v
        for _, b in ipairs(P.pills) do
            local on = b.sec == sec
            b:SetBackdropColor(M.RGB(on and "goldBg" or "panel"))
            b:SetBackdropBorderColor(M.RGB(on and "gold" or "border"))
            b.label:SetTextColor(M.RGB(on and "gold" or "text"))
            b.icon:SetAccent(on and "gold" or "border")
        end
        local chipW = math.min(112, math.floor((W - (math.max(#subs, 1) - 1) * 4) / math.max(#subs, 1)))
        for i, c in ipairs(P.chips) do
            local s = subs[i]
            if s then
                c:Show(); c.index = i; c:SetLabel(s.label)
                c:SetSize(chipW, 24)
                c:ClearAllPoints(); c:SetPoint("TOPLEFT", p, "TOPLEFT", 28 + (i - 1) * (chipW + 4), -132)
                c:SetBackdropColor(i == subIndex and 0.16 or 0.14, i == subIndex and 0.14 or 0.155, i == subIndex and 0.07 or 0.215, 1)
                c:SetBackdropBorderColor(M.RGB(i == subIndex and "gold" or "border"))
                c.label:SetTextColor(M.RGB(i == subIndex and "gold" or "mute"))
                c.Paint = function() end
            else
                c:Hide()
            end
        end
        if not v then return end
        P.hint:SetText(v.search or "Search...")
        if P.search:GetText() ~= (Cfg().search or "") then P.search:SetText(Cfg().search or "") end
        for i, holder in ipairs(P.checks) do
            local c = v.checks and v.checks[i]
            if c then holder.key = c.key; holder.text:SetText(c.label); holder.sw:Refresh(); holder:Show() else holder.key = nil; holder:Hide() end
        end
        P.Layout(v)
        local chosen = FG.db.ui.sort[v.key]
        local s = chosen or v.defaultSort
        for i, col in ipairs(v.cols) do
            local on = chosen and (s.col == i)
            P.heads[i].text:SetText(col.label:upper() .. (on and (s.desc and "  v" or "  ^") or ""))
            P.heads[i].text:SetTextColor(M.RGB(on and "gold" or "mute"))
        end
        local base = BaseList(v)
        local list = Sorted(v, base)
        P.list:SetData(list, rebuild == false)
        P.empty:SetShown(#list == 0)
        if #list == 0 then
            P.empty:SetText(FG:HasLiveData() and "Nothing matches. Try another profession, or clear the search and filters."
                or "No price data yet. Scan the Auction House (or use Auctionator) and this fills in.")
        end
        local loading = (v.itemsFilter and E.items and not E.items.done)
            and ("   |   loading item names " .. E.items.settled .. " / " .. E.items.total) or ""
        P.status:SetText(("%d entries   |   Prices: %s%s"):format(#list, FG:SourceDescription(), loading))

    end

    P.frame = p
    E.redraw = function() if p:IsVisible() then P.Refresh(false) end end
    local obj = {}
    function obj:Refresh() E.retries = 0; P.Refresh(false) end
    return obj
end, 3)
