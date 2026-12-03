-- Capitalism!: Modern GUI - Trainers & Vendors.
-- Left (blue outline): the search and its filter, and the categories (the trainers of each profession, the vendors by what they do, the
-- auctioneers). Right (green outline): the NPCs of the chosen category, or of an item you searched. The button at the bottom right
-- navigates to the NPC selected in the list (left-click a row), else to the nearest of the list, and while a navigation runs it stops it.
-- Search an item by name: vendor items, craftable items and every item of the Auction House. Pick one and the page shows who provides it
-- (vendors that sell it, trainers that teach the craft that makes it, the nearest auctioneers). Right-click any NPC to navigate to it.
-- The data is in Directory.lua.
local ADDON, FG = ...
local L = FG.L
local M = FG.M

local ROW_H = 24
local PANEL_TOP, PANEL_H = -84, 470
local LEFT_X, LEFT_W = 22, 236
local RIGHT_X, RIGHT_W = 264, 536

local P = { cat = nil, item = nil, other = false }

local FILTER = { fill = { 0.07, 0.10, 0.17 }, line = { 0.30, 0.52, 0.85 } }           -- search and categories: blue
local RESULT = { fill = { 0.07, 0.135, 0.10 }, line = { 0.25, 0.65, 0.45 } }           -- the list of NPCs: green

-- the zone of an NPC: where its coordinates are (the same as the navigation uses), else the zone the database names for it
local function Zone(e)
    if e.zoneName == nil then
        local ok, spots = pcall(FG.NPCSpots, FG, e.id)
        local z = ok and spots and spots[1] and spots[1].zone
        local name = z or (e.zone and FG:ZoneName(e.zone)) or ""
        if name:find("^Forever zone") then name = "" end              -- a zone the game has no name for
        e.zoneName = name
    end
    return e.zoneName
end

local function ItemTip(owner, id)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = false
    if id and id > 0 and GameTooltip.SetItemByID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, id) end
    if not ok and id and id > 0 then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) end
    return ok
end

-- the item's name in its quality colour; the name we have when the game has not loaded the item yet
local function ItemLabel(id, name)
    local c = FG:ColoredItemName(id)
    if not c or c:find("item:%d") then return name or ("item " .. id) end
    return c
end

local function Kind(e)
    if e.auctioneer then return "auctioneer" end
    if (e.trainer or e.recipeTrainer) and not (e.vendor or e.recipeVendor) then return "trainer" end
    return "vendor"
end

local NPC_ICON = { trainer = "Interface\\Icons\\INV_Misc_Book_09", vendor = "Interface\\Icons\\INV_Misc_Bag_10",
    auctioneer = "Interface\\Icons\\INV_Misc_Coin_01" }

-- the NPC search: show a list of NPCs (the ones of a name, or every match), one of them picked when asked
function P.ShowNPCs(label, list, pick)
    P.npcs = { label = label, list = list }
    P.item, P.cat = nil, nil
    P.sel, P.selKind = pick, nil
    P.Refresh()
end

-- the NPCs that share a name (an NPC can be in the databases more than once, one for each place it stands)
function P.SameName(e)
    local out = {}
    for _, x in pairs(FG.Dir.byId) do if x.name == e.name then out[#out + 1] = x end end
    table.sort(out, function(a, b)
        local ua, ub = FG.Dir.Usable(a), FG.Dir.Usable(b)
        if ua ~= ub then return ua end
        return a.id < b.id
    end)
    return out
end

local function NavMenu(owner, e)
    FG:ShowMenu(owner, e.name, {
        { text = L["Navigate to this "] .. Kind(e), func = function() FG.Dir.NavigateTo(e); P.RefreshNav() end },
        { text = L["Show on the map"], func = function() if not FG:ShowNPC(e.id, e.name) then FG:Print((L["No coordinates are known for %s."]):format(e.name)) end end },
    })
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local COLS = { { "Name", 0, 140 }, { "Tier", 146, 146 }, { "Skill", 296, 66 }, { "Zone", 366, 134 } }

-- Class trainers: the class an NPC trains, from its title ("Warrior Trainer", "Mage Trainer"), in the game's class colour. In the
-- "Class trainers" category it takes the place of the Tier column (headed CLASS).
local CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
local function ClassOf(e)
    local s = ((e.sub or "") .. " " .. (e.name or "")):lower()
    for _, c in ipairs(CLASSES) do
        if s:find(c:lower(), 1, true) then
            local col = RAID_CLASS_COLORS and RAID_CLASS_COLORS[c:upper()]
            return col and ("|cff%02x%02x%02x%s|r"):format(col.r * 255, col.g * 255, col.b * 255, c) or c
        end
    end
    local t = (e.sub or ""):gsub("%s*[Tt]rainer%s*$", "")
    return t
end

local function Build(p)
    M.Heading(p, L["Trainers & Vendors"], L["Every trainer, vendor and auctioneer, by what they do. Search an NPC by name, or an item to see who provides it."])
    P.root = p
    local Dir = FG.Dir
    -- both panels in the look's own panel colours, like every other page (the blue and green of earlier versions stood out)
    local FILTER = { fill = M.C.panel, line = M.C.border, pick = M.C.gold }
    local RESULT = { fill = M.C.panel, line = M.C.border }

    -------------------------------------------------------------- the left panel: search and categories
    local fp = M.Panel(p, FILTER.fill, FILTER.line)
    fp:SetPoint("TOPLEFT", p, "TOPLEFT", LEFT_X, PANEL_TOP)
    fp:SetSize(LEFT_W, PANEL_H)
    local fstrip = fp:CreateTexture(nil, "ARTWORK")
    fstrip:SetColorTexture(FILTER.line[1], FILTER.line[2], FILTER.line[3], 1)
    fstrip:SetPoint("TOPLEFT", 0, 0); fstrip:SetPoint("BOTTOMLEFT", 0, 0); fstrip:SetWidth(4)
    fstrip:SetShown(not M.classic)
    P.fp = fp

    local sbox = M.Panel(fp, "track", "border")
    sbox:SetSize(LEFT_W - 24, 28)
    sbox:SetPoint("TOPLEFT", fp, "TOPLEFT", 14, -10)
    local eb = CreateFrame("EditBox", nil, sbox)
    eb:SetPoint("TOPLEFT", 8, -3); eb:SetPoint("BOTTOMRIGHT", -8, 3)
    eb:SetFont(M.FONT, 12, "")
    eb:SetTextColor(M.RGB("text"))
    eb:SetAutoFocus(false)
    local hint = M.Text(sbox, 12, "dim")
    hint:SetPoint("LEFT", 10, 0)
    hint:SetText(L["Search an NPC or an item..."])
    P.search = eb

    P.faction = M.Switch(fp, function() return P.other end, function(v) P.other = v; P.Refresh() end)
    P.faction:SetPoint("TOPLEFT", fp, "TOPLEFT", 14, -46)
    local ft = M.Text(fp, 11, "text")
    ft:SetPoint("LEFT", P.faction, "RIGHT", 8, 0)
    -- the other faction: Horde for an Alliance player, Alliance for a Horde one
    local mine = UnitFactionGroup and UnitFactionGroup("player")
    ft:SetText(L["Show "] .. (mine == "Horde" and L["Alliance"] or L["Horde"]))

    P.catList = M.List(fp, LEFT_W - 22, 17 * 22, 22, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        local pick = FILTER.pick or FILTER.line
        r.bg:SetAllPoints(); r.bg:SetColorTexture(pick[1], pick[2], pick[3]); r.bg:SetAlpha(0)
        r.text = M.Text(r, 12, "text"); r.text:SetPoint("LEFT", 10, 0); r.text:SetWidth(140)
        r.count = M.Text(r, 10, "dim", "RIGHT"); r.count:SetPoint("RIGHT", -4, 0); r.count:SetWidth(40)
        r:SetScript("OnEnter", function(s) if s.cat then s.bg:SetAlpha(0.22) end end)
        r:SetScript("OnLeave", function(s) s.bg:SetAlpha(s.cat == P.cat and 0.4 or 0) end)
        r:SetScript("OnClick", function(s)
            if not s.cat then return end
            P.cat, P.item, P.npcs = s.cat, nil, nil
            P.sel, P.selKind = nil, nil
            P.Refresh()
        end)
        return r
    end, function(r, d)
        if d.header then
            r.cat = nil
            r.text:SetText(FG.Upper(d.label)); r.text:SetTextColor(M.RGB("gold")); r.text:SetFont(M.FONT, 10, "")
            r.count:SetText("")
            r.bg:SetAlpha(0)
        else
            r.cat = d.cat
            r.text:SetText(L[d.cat.label]); r.text:SetTextColor(M.RGB("text")); r.text:SetFont(M.FONT, 12, "")
            r.count:SetText(d.n)
            r.bg:SetAlpha(d.cat == P.cat and 0.4 or 0)
        end
    end)
    P.catList:SetPoint("TOPLEFT", fp, "TOPLEFT", 8, -80)

    -------------------------------------------------------------- the right panel: the NPCs
    local rp = M.Panel(p, RESULT.fill, RESULT.line)
    rp:SetPoint("TOPLEFT", p, "TOPLEFT", RIGHT_X, PANEL_TOP)
    rp:SetSize(RIGHT_W, PANEL_H)
    local rstrip = rp:CreateTexture(nil, "ARTWORK")
    rstrip:SetColorTexture(RESULT.line[1], RESULT.line[2], RESULT.line[3], 1)
    rstrip:SetPoint("TOPLEFT", 0, 0); rstrip:SetPoint("BOTTOMLEFT", 0, 0); rstrip:SetWidth(4)
    rstrip:SetShown(not M.classic)
    P.rp = rp

    P.status = M.Text(rp, 10, "mute", "RIGHT")
    P.status:SetPoint("TOPRIGHT", rp, "TOPRIGHT", -14, -10)
    P.status:SetWidth(330)

    P.title = M.Text(rp, 13, "text")
    P.title:SetPoint("TOPLEFT", rp, "TOPLEFT", 16, -10)
    P.title:SetWidth(180)

    P.itemBox = M.Panel(rp, "panel", RESULT.line)
    P.itemBox:SetPoint("TOPLEFT", rp, "TOPLEFT", 12, -6)
    P.itemBox:SetSize(RIGHT_W - 24, 30)
    P.itemBox.icon = M.IconBox(P.itemBox, 22, nil, "gold")
    P.itemBox.icon:SetPoint("LEFT", 6, 0)
    P.itemBox.name = M.Text(P.itemBox, 13, "text")
    P.itemBox.name:SetPoint("LEFT", P.itemBox.icon, "RIGHT", 8, 0); P.itemBox.name:SetWidth(380)
    P.itemBox.clear = M.Button(P.itemBox, "x", 22, 22)
    P.itemBox.clear:SetPoint("RIGHT", -4, 0)
    P.itemBox.clear.tip = L["Back to the categories"]
    P.itemBox.clear:SetScript("OnClick", function() P.item, P.npcs = nil, nil; P.sel, P.selKind = nil, nil; eb:SetText(""); P.Refresh() end)
    P.itemBox:Hide()

    P.head = {}
    for i, c in ipairs(COLS) do
        local h = M.Text(rp, 9, "dim")
        h:SetPoint("TOPLEFT", rp, "TOPLEFT", 20 + c[2], -46)
        h:SetWidth(c[3])
        h:SetText(c[1]:upper())
        P.head[i] = h
    end

    P.npcList = M.List(rp, RIGHT_W - 20, 14 * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(RESULT.line[1] * 0.5, RESULT.line[2] * 0.5, RESULT.line[3] * 0.5); r.bg:SetAlpha(i % 2 == 0 and 0.30 or 0.14)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.RGB("gold")); r.hl:SetAlpha(0.08)
        -- the selected NPC: a gold tint and a bar on its left
        r.sel = r:CreateTexture(nil, "BORDER")
        r.sel:SetAllPoints(); r.sel:SetColorTexture(M.RGB("gold")); r.sel:SetAlpha(0.18); r.sel:Hide()
        r.selBar = r:CreateTexture(nil, "ARTWORK")
        r.selBar:SetPoint("TOPLEFT"); r.selBar:SetPoint("BOTTOMLEFT"); r.selBar:SetWidth(3)
        r.selBar:SetColorTexture(M.RGB("gold")); r.selBar:Hide()
        r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 8, 0); r.name:SetWidth(COLS[1][3] - 4)
        r.tier = M.Text(r, 11, "mute"); r.tier:SetPoint("LEFT", 8 + COLS[2][2], 0); r.tier:SetWidth(COLS[2][3])
        r.skill = M.Text(r, 11, "mute"); r.skill:SetPoint("LEFT", 8 + COLS[3][2], 0); r.skill:SetWidth(COLS[3][3])
        r.zone = M.Text(r, 11, "mute"); r.zone:SetPoint("LEFT", 8 + COLS[4][2], 0); r.zone:SetWidth(COLS[4][3])
        r:SetScript("OnClick", function(s, button)
            if not s.entry then return end
            if button == "RightButton" then NavMenu(s, s.entry) return end
            -- left-click selects the NPC (the big button then navigates to it); a second click lets it go
            if P.sel == s.entry then P.sel, P.selKind = nil, nil
            else P.sel, P.selKind = s.entry, s.kind end
            P.npcList:Update()
            P.RefreshNav()
        end)
        r:SetScript("OnEnter", function(s)
            local e = s.entry
            if not e then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.name, 1, 1, 1)
            if e.sub and e.sub ~= "" then GameTooltip:AddLine(e.sub, 0.7, 0.7, 0.7) end
            if s.note and s.note ~= "" then GameTooltip:AddLine(s.note, 0.5, 1, 0.5) end
            local z = Zone(e)
            if z ~= "" then GameTooltip:AddLine(z, 0.9, 0.8, 0.4) end
            if e.fac == "A" then GameTooltip:AddLine(L["Alliance"], 0.4, 0.6, 1) elseif e.fac == "H" then GameTooltip:AddLine(L["Horde"], 1, 0.4, 0.4) end
            if e.ranks then
                GameTooltip:AddLine(" ")
                table.sort(e.ranks, function(a, b) return a.rank < b.rank end)
                for _, rk in ipairs(e.ranks) do
                    GameTooltip:AddLine((L["%s: skill %d - %d, character level %d, %s"]):format(FG.Dir.TIER_NAMES[rk.rank] or "?", rk.skill, rk.rank * 75, rk.level, FG.FormatMoney(rk.cost or 0, true)), 0.8, 0.8, 0.8)
                end
            end
            local sold = FG.Dir.Sold(e.id, 12)
            if #sold > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L["Sells (some of it):"], 1, 0.82, 0.25)
                for _, id in ipairs(sold) do GameTooltip:AddLine(ItemLabel(id), 1, 1, 1) end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(P.sel == e and L["Click to unselect. Right-click to navigate."] or L["Click to select. Right-click to navigate."], 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, d)
        local e = d.e
        r.entry, r.note, r.kind = e, d.note, d.kind
        local selected = (P.sel ~= nil and P.sel == e)
        r.sel:SetShown(selected); r.selBar:SetShown(selected)
        r.name:SetText(e.name)
        r.name:SetTextColor(M.RGB(Dir.Usable(e) and "text" or "dim"))
        if P.classMode then
            r.tier:SetText(ClassOf(e))
            r.skill:SetText("")
        else
            local tier, skill = Dir.Tiers(e)
            r.tier:SetText(tier or (d.note == "sells the recipe" and L["recipe vendor"]) or (P.npcs and d.note) or "")
            r.skill:SetText(skill or "")
        end
        r.zone:SetText(Zone(e))
    end)
    P.npcList:SetPoint("TOPLEFT", rp, "TOPLEFT", 10, -60)
    P.empty = M.Text(rp, 12, "mute", "CENTER")
    P.empty:SetPoint("TOP", rp, "TOP", 0, -190)
    P.empty:SetWidth(420); P.empty:SetWordWrap(true)

    -- the button: navigate to the nearest of the list, or stop navigating
    P.navBtn = M.Button(rp, L["Navigate to closest trainer"], 230, 30, true)
    P.navBtn:SetPoint("BOTTOMRIGHT", rp, "BOTTOMRIGHT", -14, 12)
    P.navBtn:SetScript("OnClick", function()
        if FG.NavActive and FG:NavActive() then
            FG:NavClear()                                         -- the arrow, the navigation panel and the map pin go
        elseif P.sel then
            FG.Dir.NavigateTo(P.sel)                              -- the NPC picked in the list
        elseif P.rows then
            FG.Dir.NavigateClosest(P.rows)
        end
        P.RefreshNav()
    end)

    -- bottom left: the nearest auction house
    P.aucBtn = M.Button(rp, L["Navigate to closest auctioneer"], 230, 30)
    P.aucBtn:SetPoint("BOTTOMLEFT", rp, "BOTTOMLEFT", 14, 12)
    P.aucBtn:SetScript("OnClick", function()
        FG.Dir.NavigateClosestAuctioneer()
        P.RefreshNav()
    end)

    -------------------------------------------------------------- the matches of the search
    local dd = M.Panel(p, "panel2", "gold")
    dd:SetPoint("TOPLEFT", sbox, "BOTTOMLEFT", 0, -2)
    dd:SetSize(340, 9 * 24 + 6)
    dd:SetFrameLevel(p:GetFrameLevel() + 60)
    dd:Hide()
    P.dd = dd
    dd.list = M.List(dd, 334, 9 * 24, 24, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.RGB("gold")); r.hl:SetAlpha(0.15)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 6, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.text = M.Text(r, 12, "text"); r.text:SetPoint("LEFT", 30, 0); r.text:SetWidth(280)
        r:SetScript("OnClick", function(s)
            if s.npc then
                local e = s.npc
                dd:Hide()
                eb:ClearFocus()
                eb:SetText(e.name)
                P.ShowNPCs(e.name, P.SameName(e), e)
                return
            end
            if not s.it then return end
            P.item, P.npcs = s.it, nil
            P.cat = nil
            P.sel, P.selKind = nil, nil
            dd:Hide()
            eb:ClearFocus()
            eb:SetText(s.it.name)
            P.Refresh()
        end)
        r:SetScript("OnEnter", function(s)
            if s.npc then
                local e = s.npc
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                GameTooltip:AddLine(e.name, 1, 1, 1)
                local role = FG.Dir.Role(e)
                if role ~= "" then GameTooltip:AddLine(role, 0.7, 0.7, 0.7) end
                local z = Zone(e)
                if z ~= "" then GameTooltip:AddLine(z, 0.9, 0.8, 0.4) end
                if e.fac == "A" then GameTooltip:AddLine(L["Alliance"], 0.4, 0.6, 1) elseif e.fac == "H" then GameTooltip:AddLine(L["Horde"], 1, 0.4, 0.4) end
                GameTooltip:Show()
                return
            end
            if s.it and ItemTip(s, s.it.id) then GameTooltip:Show() end
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, it)
        if it.npc then
            local e = it.npc
            r.it, r.npc = nil, e
            r.icon:SetTexture(NPC_ICON[Kind(e)])
            local role, z = FG.Dir.Role(e), Zone(e)
            local extra = role .. ((role ~= "" and z ~= "") and ", " or "") .. z
            r.text:SetText((FG.Dir.Usable(e) and e.name or ("|cff8890a0" .. e.name .. "|r")) .. (extra ~= "" and (L["  |cff8890a0"] .. extra .. "|r") or ""))
            return
        end
        r.it, r.npc = it, nil
        r.icon:SetTexture(FG:ItemIcon(it.id))
        r.text:SetText(ItemLabel(it.id, it.name))
    end)
    dd.list:SetPoint("TOPLEFT", 3, -3)

    local pending
    eb:SetScript("OnTextChanged", function(s, user)
        hint:SetShown(s:GetText() == "")
        if not user then return end
        if pending then return end
        pending = true
        C_Timer.After(0.2, function()
            pending = false
            local res = {}
            for _, e in ipairs(FG.Dir.SearchNPCs(eb:GetText(), 12)) do res[#res + 1] = { npc = e } end
            for _, it in ipairs(FG.Dir.Search(eb:GetText(), 40 - #res)) do res[#res + 1] = it end
            if #res == 0 then dd:Hide() return end
            dd.list.data = res
            dd.list.offset = 0
            dd.list:Update()
            dd:SetHeight(math.min(#res, 9) * 24 + 6)
            dd:Show()
        end)
    end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus(); dd:Hide() end)
    -- Enter: every NPC whose name has the text (or the first item when no NPC has it)
    eb:SetScript("OnEnterPressed", function(s)
        local text = s:GetText() or ""
        local list = FG.Dir.SearchNPCs(text, 300)
        s:ClearFocus(); dd:Hide()
        if #list > 0 then
            P.ShowNPCs(('"%s"'):format(text), list)
        else
            local items = FG.Dir.Search(text, 1)
            if items[1] then
                P.item, P.npcs, P.cat = items[1], nil, nil
                P.sel, P.selKind = nil, nil
                s:SetText(items[1].name)
                P.Refresh()
            end
        end
    end)
    eb:SetScript("OnEditFocusGained", function() sbox:SetBackdropBorderColor(M.RGB("gold")) end)
    eb:SetScript("OnEditFocusLost", function() sbox:SetBackdropBorderColor(M.RGB("border")); C_Timer.After(0.15, function() if not dd:IsMouseOver() then dd:Hide() end end) end)

    -- the button follows the navigation: it says "Stop Navigating" while one runs
    local old = FG.NavChanged
    FG.NavChanged = function(...)
        if old then old(...) end
        if P.root and P.root:IsVisible() then P.RefreshNav() end
    end
    p:SetScript("OnShow", function() P.RefreshNav() end)
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local function CatRows()
    local Dir = FG.Dir
    local rows, lastGroup = {}, nil
    -- the auctioneers (Services) first, then the trainers and the vendors, also while the data is still loading
    local GROUP = { Services = 1, Trainers = 2, Vendors = 3 }
    local cats = {}
    for i, c in ipairs(Dir.cats) do cats[i] = c end
    local pos = {}
    for i, c in ipairs(cats) do pos[c] = i end
    table.sort(cats, function(a, b)
        local ga, gb = GROUP[a.group] or 9, GROUP[b.group] or 9
        if ga ~= gb then return ga < gb end
        return pos[a] < pos[b]
    end)
    for _, c in ipairs(cats) do
        local n = 0
        for _, e in ipairs(c.entries) do if P.other or Dir.Usable(e) then n = n + 1 end end
        if n > 0 then
            if c.group ~= lastGroup then rows[#rows + 1] = { header = true, label = c.group }; lastGroup = c.group end
            rows[#rows + 1] = { cat = c, n = n }
        end
    end
    return rows
end

-- the label of the big button: what it would navigate to, or "Stop Navigating" while a navigation runs
function P.RefreshNav()
    if not P.navBtn then return end
    local navigating = FG.NavActive and FG:NavActive()
    -- the auctioneer button is always there: the nearest auction house, whatever is shown
    P.aucBtn:Show()
    P.aucBtn:SetEnabled(#FG.Dir.auctioneers > 0)
    if navigating then
        P.navBtn:SetLabel(L["Stop Navigating"])
        P.navBtn:SetEnabled(true)
        return
    end
    local rows = P.rows or {}
    -- an NPC picked in the list: the button goes to it
    if P.sel then
        local word
        if P.item then word = P.selKind or Kind(P.sel)
        elseif P.cat then word = (P.cat.group == "Trainers") and "trainer" or ((P.cat.group == "Services") and "auctioneer" or "vendor")
        else word = Kind(P.sel) end
        P.navBtn:SetLabel(L["Navigate to selected "] .. word)
        P.navBtn:SetEnabled(true)
        return
    end
    local text = "Navigate to closest"
    if #rows > 0 then
        if P.item then
            local onlyTrainers = true
            for _, r in ipairs(rows) do if (r.kind or Kind(r.e)) ~= "trainer" then onlyTrainers = false break end end
            text = onlyTrainers and L["Navigate to closest trainer"] or L["Navigate to closest"]
        elseif P.cat then
            text = (P.cat.group == "Trainers") and L["Navigate to closest trainer"]
                or ((P.cat.label == "Auctioneers") and L["Navigate to closest auctioneer"] or L["Navigate to closest vendor"])
        end
    end
    P.navBtn:SetLabel(text)
    P.navBtn:SetEnabled(#rows > 0)
    -- on the Auctioneers list both buttons would say the same: the main one is enough
    if P.aucBtn then P.aucBtn:SetShown(not (P.cat and P.cat.label == "Auctioneers")) end
end

function P.Refresh()
    local Dir = FG.Dir
    if not P.root then return end
    -- reading the data: the trainers are there at once, the rest follows
    if not Dir.Ready() and not Dir.Loading() then
        Dir.Load(function() if P.root and P.root:IsVisible() then P.Refresh() end end)
    end
    if Dir.Loading() then
        P.status:SetText((L["Loading vendors and items... %d%%"]):format(math.floor(Dir.progress * 100)))
        P.status:SetTextColor(M.RGB("mute"))
        if not P.polling then
            P.polling = true
            C_Timer.After(0.5, function() P.polling = false; if P.root and P.root:IsVisible() then P.Refresh() end end)
        end
    else
        P.status:SetText(Dir.HasQuestie() and "" or L["The complete list needs the QuestieDB addon: only the vendors of the crafting staples are known without it."])
        P.status:SetTextColor(M.RGB("gold"))
    end
    local rows = CatRows()
    if not P.cat and not P.item and not P.npcs and rows[2] then P.cat = rows[2].cat end
    P.catList.data = rows
    P.catList:Update()
    -- the Class trainers category: a CLASS column where the others show the tier and the skill
    P.classMode = (not P.item) and (not P.npcs) and P.cat ~= nil and P.cat.label == "Class trainers"
    P.head[2]:SetText(P.classMode and "CLASS" or COLS[2][1]:upper())
    P.head[3]:SetText(P.classMode and "" or COLS[3][1]:upper())
    if P.npcs then
        -- the NPCs of a search: all of them (a name searched is wanted whatever its faction), the other faction dimmed
        P.itemBox:Show()
        P.title:Hide()
        P.itemBox.icon:SetIcon(NPC_ICON[P.sel and Kind(P.sel) or "vendor"])
        P.itemBox.name:SetText((L["NPCs: %s  |cff8890a0%d|r"]):format(P.npcs.label, #P.npcs.list))
        local shown, usable = {}, {}
        for _, e in ipairs(P.npcs.list) do
            shown[#shown + 1] = { e = e, note = Dir.Role(e) }
            if Dir.Usable(e) then usable[#usable + 1] = shown[#shown] end
        end
        P.rows = #usable > 0 and usable or shown
        P.npcList.data = shown
        P.npcList.offset = 0
        P.npcList:Update()
        P.empty:SetShown(#shown == 0)
        P.empty:SetText(L["No NPC by that name."])
    elseif P.item then
        -- who provides the item
        P.itemBox:Show()
        P.title:Hide()
        P.itemBox.icon:SetIcon(FG:ItemIcon(P.item.id))
        P.itemBox.name:SetText(ItemLabel(P.item.id, P.item.name))
        local list = Dir.Providers(P.item.id, P.other)
        local shown, usable = {}, {}
        for _, r in ipairs(list) do
            if P.other or Dir.Usable(r.e) then shown[#shown + 1] = r end
            if Dir.Usable(r.e) then usable[#usable + 1] = r end
        end
        P.rows = usable
        P.npcList.data = shown
        P.npcList.offset = 0
        P.npcList:Update()
        P.empty:SetShown(#shown == 0)
        P.empty:SetText(Dir.Loading() and L["Still reading the databases..."] or L["No vendor, trainer or auctioneer is known for this item."])
    else
        P.itemBox:Hide()
        P.title:Show()
        local c = P.cat
        local data, usable = {}, {}
        if c then
            for _, e in ipairs(c.entries) do
                if Dir.Usable(e) then usable[#usable + 1] = { e = e } end
                if P.other or Dir.Usable(e) then data[#data + 1] = { e = e } end
            end
            P.title:SetText((L["%s  |cff8890a0%d|r"]):format(c.label, #data))
        else
            P.title:SetText("")
        end
        P.rows = usable
        P.npcList.data = data
        P.npcList.offset = 0
        P.npcList:Update()
        P.empty:SetShown(#data == 0)
        P.empty:SetText(Dir.Loading() and L["Loading..."] or L["Nothing in this category for your faction."])
    end
    -- the selected NPC stays selected while it is in the list (a filter can take it out)
    if P.sel then
        local still = false
        for _, d in ipairs(P.npcList.data or {}) do if d.e == P.sel then still = true break end end
        if not still then P.sel, P.selKind = nil, nil end
    end
    P.RefreshNav()
end

-- replaces the page the window held for Trainers (it keeps its place in the rail)
local page = M.pages.train
if page then
    page.label = L["Trainers & Vendors"]
    page.build = function(p)
        local ok, err = pcall(Build, p)
        if not ok then
            geterrorhandler()(err)
            local t = M.Text(p, 14, "mute", "CENTER")
            t:SetPoint("CENTER", 0, 20)
            t:SetText(L["The Trainers & Vendors page could not be built."])
            local b = M.Button(p, L["Reload the interface"], 240, 30, true)
            b:SetPoint("CENTER", 0, -20)
            b:SetScript("OnClick", function() ReloadUI() end)
            return {}
        end
        return { Refresh = P.Refresh }
    end
end
