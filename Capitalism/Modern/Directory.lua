-- Capitalism!: Modern GUI - Trainers & Vendors.
-- Left: the categories (the trainers of each profession, the vendors by what they do). Right: the NPCs of the chosen category.
-- Search an item by name: pick it from the list and the page shows who provides it (vendors that sell it, trainers that teach the craft that
-- makes it), with a button to navigate to the nearest. Right-click any NPC to navigate to it.
-- The data is in Directory.lua.
local ADDON, FG = ...
local M = FG.M

local CW = 766
local LEFT_W, RIGHT_X, RIGHT_W = 224, 266, 528
local ROW_H = 24

local P = { cat = nil, item = nil, other = false }

local function Zone(e)
    if not e.zone then return "" end
    return FG:ZoneName(e.zone) or ""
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
    if e.trainer and not e.vendor then return "trainer" end
    return "vendor"
end

local function NavMenu(owner, e)
    local kind = Kind(e)
    FG:ShowMenu(owner, e.name, {
        { text = "Navigate to this " .. kind, func = function() FG.Dir.NavigateTo(e) end },
        { text = "Show on the map", func = function() if not FG:ShowNPC(e.id, e.name) then FG:Print(("No coordinates are known for %s."):format(e.name)) end end },
    })
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function Build(p)
    M.Heading(p, "Trainers & Vendors", "Every trainer and vendor, by what they do. Search an item to see who provides it.")
    P.root = p
    local Dir = FG.Dir

    -- search
    local sbox = M.Panel(p, "track", "border")
    sbox:SetSize(340, 28)
    sbox:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -88)
    local eb = CreateFrame("EditBox", nil, sbox)
    eb:SetPoint("TOPLEFT", 10, -3); eb:SetPoint("BOTTOMRIGHT", -10, 3)
    eb:SetFont(M.FONT, 12, "")
    eb:SetTextColor(M.RGB("text"))
    eb:SetAutoFocus(false)
    local hint = M.Text(sbox, 12, "dim")
    hint:SetPoint("LEFT", 12, 0)
    hint:SetText("Search an item: thread, heavy leather, spring water...")
    P.search = eb
    P.status = M.Text(p, 11, "mute")
    P.status:SetPoint("LEFT", sbox, "RIGHT", 14, 0)

    P.faction = M.Switch(p, function() return P.other end, function(v) P.other = v; P.Refresh() end)
    P.faction:SetPoint("TOPRIGHT", p, "TOPRIGHT", -150, -91)
    local ft = M.Text(p, 11, "text")
    ft:SetPoint("LEFT", P.faction, "RIGHT", 8, 0)
    ft:SetText("Other faction too")

    -- the categories (left)
    P.catList = M.List(p, LEFT_W, 17 * 22, 22, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel2")); r.bg:SetAlpha(0)
        r.text = M.Text(r, 12, "text"); r.text:SetPoint("LEFT", 10, 0); r.text:SetWidth(150)
        r.count = M.Text(r, 10, "dim", "RIGHT"); r.count:SetPoint("RIGHT", -4, 0); r.count:SetWidth(40)
        r:SetScript("OnEnter", function(s) if s.cat then s.bg:SetAlpha(0.5) end end)
        r:SetScript("OnLeave", function(s) s.bg:SetAlpha(s.cat == P.cat and 0.9 or 0) end)
        r:SetScript("OnClick", function(s)
            if not s.cat then return end
            P.cat, P.item = s.cat, nil
            P.Refresh()
        end)
        return r
    end, function(r, d)
        if d.header then
            r.cat = nil
            r.text:SetText(d.label:upper()); r.text:SetTextColor(M.RGB("gold")); r.text:SetFont(M.FONT, 10, "")
            r.count:SetText("")
            r.bg:SetAlpha(0)
        else
            r.cat = d.cat
            r.text:SetText(d.cat.label); r.text:SetTextColor(M.RGB("text")); r.text:SetFont(M.FONT, 12, "")
            r.count:SetText(d.n)
            r.bg:SetAlpha(d.cat == P.cat and 0.9 or 0)
        end
    end)
    P.catList:SetPoint("TOPLEFT", p, "TOPLEFT", 28, -128)

    -- the NPCs (right)
    P.head = {}
    local cols = { { "Name", 0, 190 }, { "What they do", 196, 170 }, { "Zone", 370, 150 } }
    for i, c in ipairs(cols) do
        local h = M.Text(p, 9, "dim")
        h:SetPoint("TOPLEFT", p, "TOPLEFT", RIGHT_X + 8 + c[2], -166)
        h:SetWidth(c[3])
        h:SetText(c[1]:upper())
        P.head[i] = h
    end
    P.title = M.Text(p, 13, "text")
    P.title:SetPoint("TOPLEFT", p, "TOPLEFT", RIGHT_X, -134)
    P.title:SetWidth(340)

    P.itemBox = M.Panel(p, "panel", "gold")
    P.itemBox:SetPoint("TOPLEFT", p, "TOPLEFT", RIGHT_X, -128)
    P.itemBox:SetSize(RIGHT_W, 34)
    P.itemBox.icon = M.IconBox(P.itemBox, 24, nil, "gold")
    P.itemBox.icon:SetPoint("LEFT", 6, 0)
    P.itemBox.name = M.Text(P.itemBox, 13, "text")
    P.itemBox.name:SetPoint("LEFT", P.itemBox.icon, "RIGHT", 8, 0); P.itemBox.name:SetWidth(210)
    P.itemBox.nav = M.Button(P.itemBox, "Navigate to closest", 160, 24, true)
    P.itemBox.nav:SetPoint("RIGHT", -34, 0)
    P.itemBox.nav:SetScript("OnClick", function()
        if P.rows then FG.Dir.NavigateClosest(P.rows) end
    end)
    P.itemBox.clear = M.Button(P.itemBox, "x", 22, 22)
    P.itemBox.clear:SetPoint("RIGHT", -6, 0)
    P.itemBox.clear.tip = "Back to the categories"
    P.itemBox.clear:SetScript("OnClick", function() P.item = nil; eb:SetText(""); P.Refresh() end)
    P.itemBox:Hide()

    P.npcList = M.List(p, RIGHT_W, 13 * ROW_H, ROW_H, function(list, i)
        local r = CreateFrame("Button", nil, list)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel")); r.bg:SetAlpha(i % 2 == 0 and 0.5 or 0.25)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints(); r.hl:SetColorTexture(M.RGB("gold")); r.hl:SetAlpha(0.08)
        r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 8, 0); r.name:SetWidth(186)
        r.role = M.Text(r, 11, "mute"); r.role:SetPoint("LEFT", 204, 0); r.role:SetWidth(166)
        r.zone = M.Text(r, 11, "mute"); r.zone:SetPoint("LEFT", 378, 0); r.zone:SetWidth(140)
        r:SetScript("OnClick", function(s, button)
            if button == "RightButton" and s.entry then NavMenu(s, s.entry) end
        end)
        r:SetScript("OnEnter", function(s)
            local e = s.entry
            if not e then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(e.name, 1, 1, 1)
            if e.sub and e.sub ~= "" then GameTooltip:AddLine(e.sub, 0.7, 0.7, 0.7) end
            local z = Zone(e)
            if z ~= "" then GameTooltip:AddLine(z, 0.9, 0.8, 0.4) end
            if e.fac == "A" then GameTooltip:AddLine("Alliance", 0.4, 0.6, 1) elseif e.fac == "H" then GameTooltip:AddLine("Horde", 1, 0.4, 0.4) end
            if e.ranks then
                GameTooltip:AddLine(" ")
                for _, rk in ipairs(e.ranks) do
                    GameTooltip:AddLine(("Rank %d: skill %d, level %d, %s"):format(rk.rank, rk.skill, rk.level, FG.FormatMoney(rk.cost or 0, true)), 0.8, 0.8, 0.8)
                end
            end
            local sold = FG.Dir.Sold(e.id, 12)
            if #sold > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Sells (some of it):", 1, 0.82, 0.25)
                for _, id in ipairs(sold) do
                    local nm = FG.Dir.itemSeen[id] and nil
                    GameTooltip:AddLine(FG:ColoredItemName(id) or ("item " .. id), 1, 1, 1)
                end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Right-click to navigate.", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, d)
        local e = d.e
        r.entry = e
        r.name:SetText(e.name)
        local usable = Dir.Usable(e)
        r.name:SetTextColor(M.RGB(usable and "text" or "dim"))
        r.role:SetText(d.note or e.sub or "")
        r.zone:SetText(Zone(e))
    end)
    P.npcList:SetPoint("TOPLEFT", p, "TOPLEFT", RIGHT_X, -182)
    P.empty = M.Text(p, 12, "mute", "CENTER")
    P.empty:SetPoint("TOP", p, "TOP", RIGHT_X + RIGHT_W / 2 - CW / 2 + 14, -300)
    P.empty:SetWidth(440); P.empty:SetWordWrap(true)

    -- the matches of the search: a list that opens under the box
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
            if not s.it then return end
            P.item = s.it
            P.cat = nil
            dd:Hide()
            eb:ClearFocus()
            eb:SetText(s.it.name)
            P.Refresh()
        end)
        r:SetScript("OnEnter", function(s) if s.it and ItemTip(s, s.it.id) then GameTooltip:Show() end end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
    end, function(r, it)
        r.it = it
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
            local text = eb:GetText()
            local res = FG.Dir.Search(text, 40)
            if #res == 0 then dd:Hide() return end
            dd.list.data = res
            dd.list.offset = 0
            dd.list:Update()
            dd:SetHeight(math.min(#res, 9) * 24 + 6)
            dd:Show()
        end)
    end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus(); dd:Hide() end)
    eb:SetScript("OnEditFocusGained", function() sbox:SetBackdropBorderColor(M.RGB("gold")) end)
    eb:SetScript("OnEditFocusLost", function() sbox:SetBackdropBorderColor(M.RGB("border")); C_Timer.After(0.15, function() if not (dd:IsMouseOver()) then dd:Hide() end end) end)
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local function CatRows()
    local Dir = FG.Dir
    local rows, lastGroup = {}, nil
    for _, c in ipairs(Dir.cats) do
        local n = 0
        for _, e in ipairs(c.entries) do if P.other or Dir.Usable(e) then n = n + 1 end end
        if n > 0 then
            if c.group ~= lastGroup then rows[#rows + 1] = { header = true, label = c.group }; lastGroup = c.group end
            rows[#rows + 1] = { cat = c, n = n }
        end
    end
    return rows
end

function P.Refresh()
    local Dir = FG.Dir
    if not P.root then return end
    -- reading the data: the trainers are there at once, the rest follows
    if not Dir.Ready() and not Dir.Loading() then
        Dir.Load(function() if P.root and P.root:IsVisible() then P.Refresh() end end)
    end
    if Dir.Loading() then
        P.status:SetText(("Loading vendors and items... %d%%"):format(math.floor(Dir.progress * 100)))
        if not P.polling then
            P.polling = true
            C_Timer.After(0.5, function() P.polling = false; if P.root and P.root:IsVisible() then P.Refresh() end end)
        end
    else
        P.status:SetText(Dir.HasQuestie() and "" or "The complete vendor list needs the QuestieDB addon: only the vendors of the crafting staples are known without it.")
        P.status:SetTextColor(M.RGB(Dir.HasQuestie() and "mute" or "gold"))
    end
    local rows = CatRows()
    if not P.cat and not P.item and rows[2] then P.cat = rows[2].cat end
    P.catList.data = rows
    P.catList:Update()
    if P.item then
        -- who provides the item
        P.itemBox:Show()
        P.title:Hide()
        P.itemBox.icon:SetIcon(FG:ItemIcon(P.item.id))
        P.itemBox.name:SetText(ItemLabel(P.item.id, P.item.name))
        local list = Dir.Providers(P.item.id)
        local shown, usable = {}, {}
        for _, r in ipairs(list) do
            if P.other or Dir.Usable(r.e) then shown[#shown + 1] = r end
            if Dir.Usable(r.e) then usable[#usable + 1] = r end
        end
        P.rows = usable
        local onlyTrainers = #usable > 0
        for _, r in ipairs(usable) do if r.kind ~= "trainer" then onlyTrainers = false break end end
        P.itemBox.nav:SetLabel(onlyTrainers and "Navigate to closest trainer" or "Navigate to closest")
        P.itemBox.nav:SetSize(onlyTrainers and 200 or 160, 24)
        P.itemBox.nav:SetEnabled(#usable > 0)
        P.npcList.data = shown
        P.npcList:Update()
        P.empty:SetShown(#shown == 0)
        P.empty:SetText(Dir.Loading() and "Still reading the databases..." or "No vendor or trainer is known for this item.")
    else
        P.itemBox:Hide()
        P.rows = nil
        P.title:Show()
        local c = P.cat
        local data = {}
        if c then
            for _, e in ipairs(c.entries) do
                if P.other or Dir.Usable(e) then data[#data + 1] = { e = e } end
            end
            P.title:SetText(("%s  |cff8890a0%d|r"):format(c.label, #data))
        else
            P.title:SetText("")
        end
        P.npcList.data = data
        P.npcList.offset = 0
        P.npcList:Update()
        P.empty:SetShown(#data == 0)
        P.empty:SetText(Dir.Loading() and "Loading..." or "Nothing in this category for your faction.")
    end
end

-- replaces the page the window held for Trainers (it keeps its place in the rail)
local page = M.pages.train
if page then
    page.label = "Trainers & Vendors"
    page.build = function(p)
        local ok, err = pcall(Build, p)
        if not ok then
            geterrorhandler()(err)
            local t = M.Text(p, 14, "mute", "CENTER")
            t:SetPoint("CENTER", 0, 20)
            t:SetText("The Trainers & Vendors page could not be built.")
            local b = M.Button(p, "Use the Classic window for this", 240, 30, true)
            b:SetPoint("CENTER", 0, -20)
            b:SetScript("OnClick", M.OpenClassic)
            return {}
        end
        return { Refresh = P.Refresh }
    end
end
