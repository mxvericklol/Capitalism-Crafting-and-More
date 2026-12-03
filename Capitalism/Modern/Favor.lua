-- Capitalism!: Modern GUI - Crates & Writs.
-- Two tabs, both laid out the same way:
--   Crates : the Waylaid Crates in your bags, what each still needs (the bundle you are closest to, or the cheapest to finish), a bar of how
--            far it has got and what finishing it costs, with a button that gets the missing items. Below, every crate ranked by what one
--            Merchant's Favor costs (crate + cheapest bundle), with buttons to buy the crate and its bundle.
--   Writs  : the Craftsman's Writs in your bags, the item each one asks for (have it or not), where to hand it in and what it pays. Below,
--            every writ ranked by the coins it nets (pouch - writ - item), with buttons to buy the writ and to get its item.
-- A button buys at the Auction House (it searches the item and types the amount; the last click is yours), goes to the nearest vendor
-- for vendor items, or queues the craft when crafting is cheaper. Away from the Auction House it navigates to the nearest one.
-- The numbers come from Favor.lua.
local ADDON, FG = ...
local LT = FG.L
local M = FG.M
local F = FG.Favor

local CW = 766
local ROW_H = 28
local BTN_W = 72
local OWN_ROWS = 4
local MARKET_ROWS = 7
local TIER_COLOR = { "mute", "green", "blue", { 0.75, 0.45, 1 } }
local WRIT_COLOR = { "green", "blue", { 0.75, 0.45, 1 } }

local function Money(c)
    if c == nil then return "|cff8890a0?|r" end
    return FG.FormatMoney(c)
end
local function Signed(c)
    if c == nil then return "|cff8890a0?|r" end
    if c == 0 then return Money(0) end
    return (c >= 0 and "|cff4dd08a+" or "|cffed5c54-") .. FG.FormatMoney(math.abs(c), true) .. "|r"
end
local function Hex(col)
    local r, g, b = M.RGB(col)
    return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end
local HOW = { ah = "AH", vendor = "vendor", craft = "craft" }

local Pair
local P = { tab = "crates", tier = 0, usable = true, mine = false }

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------
local function Tile(parent, x, y, w, h, label, tip)
    local b = M.Panel(parent, "panel", "border")
    b:SetSize(w, h)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b.label = M.Text(b, 10, "mute")
    b.label:SetPoint("TOPLEFT", 10, -8)
    b.value = M.Text(b, 15, "text")
    b.value:SetPoint("BOTTOMLEFT", 10, 8)
    b.note = M.Text(b, 10, "dim", "RIGHT")
    b.note:SetPoint("BOTTOMRIGHT", -10, 10)
    b.accent = b:CreateTexture(nil, "ARTWORK")
    b.accent:SetPoint("TOPLEFT", 1, -1); b.accent:SetPoint("TOPRIGHT", -1, -1); b.accent:SetHeight(2)
    b.accent:SetColorTexture(M.RGB("gold")); b.accent:SetAlpha(0.6)
    b:EnableMouse(true)
    b:SetScript("OnEnter", function(s)
        if not s.tip then return end
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM"); GameTooltip:AddLine(s.tip, 1, 1, 1, true); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:Set(label2, tip2, accent)
        self.label:SetText(label2:upper()); self.tip = tip2
        self.accent:SetColorTexture(M.RGB(accent or "gold"))
    end
    b:Set(label or "", tip)
    return b
end

-- a section box: title on the left, a summary or filters on the right, column headers, a list
local function Box(parent, y, h, title)
    local box = M.Panel(parent, "panel", "border")
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", 28, y)
    box:SetSize(CW, h)
    box.title = M.Text(box, 11, "gold")
    box.title:SetPoint("TOPLEFT", 12, -10)
    box.title:SetText(title)
    box.heads = {}
    return box
end

local function Heads(box, cols)
    for _, h in ipairs(box.heads) do h:Hide() end
    for i, c in ipairs(cols) do
        local h = box.heads[i]
        if not h then
            h = M.Text(box, 9, "dim")
            box.heads[i] = h
        end
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", box, "TOPLEFT", 6 + c[2], -32)
        h:SetWidth(c[3])
        h:SetJustifyH(c[4] or "LEFT")
        h:SetText(c[1]:upper())
        h:Show()
    end
end

-- an item tooltip (the game's), with our lines added after it
local function ItemTip(owner, id)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = false
    if id and GameTooltip.SetItemByID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, id) end
    if not ok and id then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) end
    if not ok then GameTooltip:AddLine(FG:ItemName(id), 1, 1, 1) end
end

local function BuyButton(row, w)
    local b = M.Button(row, LT["Buy"], w or 64, 22)
    b:SetScript("OnEnter", function(s)
        s.Paint("hover")
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        local _, tip = F.GetLabel(s.how)
        GameTooltip:AddLine(s.what or "", 1, 0.82, 0.25)
        GameTooltip:AddLine(tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnClick", function(s)
        if not s.id then return end
        F.Get(s.id, s.qty, s.how, s.recipe)
    end)
    -- what = the tooltip's first line; how = "ah" | "vendor" | "craft"
    function b:Arm(id, qty, how, recipe, what)
        self.id, self.qty, self.how, self.recipe, self.what = id, qty, how, recipe, what
        self:SetLabel((F.GetLabel(how)))
        self:SetEnabled(id ~= nil and qty ~= nil and qty > 0)
        self:SetShown(id ~= nil)
    end
    return b
end

-- a list row: an icon, text columns (cols = { { header, x, width, justify } }), and up to two buttons on the right
local function Row(list, i, cols, buttons, bar)
    local r = CreateFrame("Button", nil, list)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints(); r.bg:SetColorTexture(M.RGB("panel2")); r.bg:SetAlpha(i % 2 == 0 and 0.55 or 0.25)
    r.hl = r:CreateTexture(nil, "BORDER")
    r.hl:SetAllPoints(); r.hl:SetColorTexture(M.RGB("gold")); r.hl:SetAlpha(0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 4, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.count = M.Text(r, 10, "text", "RIGHT")
    r.count:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 1, -1)
    r.count:SetFont(M.FONT, 10, "OUTLINE")
    r.c = {}
    for k, c in ipairs(cols) do
        local fs = M.Text(r, 12, "text", c[4] or "LEFT")
        fs:SetPoint("LEFT", r, "LEFT", c[2], 0)
        fs:SetWidth(c[3])
        r.c[k] = fs
    end
    if bar then
        r.bar = M.Bar(r, bar[3], 8, "green")
        r.bar:SetPoint("LEFT", r, "LEFT", bar[2], 4)
        r.barText = M.Text(r, 9, "mute")
        r.barText:SetPoint("TOPLEFT", r.bar, "BOTTOMLEFT", 0, -2)
    end
    r.b = {}
    for k = 1, buttons or 0 do
        local b = BuyButton(r, BTN_W)
        b:SetPoint("RIGHT", r, "RIGHT", -6 - (k - 1) * (BTN_W + 4), 0)
        r.b[k] = b
    end
    r:SetScript("OnEnter", function(s) s.hl:SetAlpha(0.07); if s.Tip then s:Tip() end end)
    r:SetScript("OnLeave", function(s) s.hl:SetAlpha(0); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(s, btn) if s.Click then s:Click(btn) end end)
    return r
end

local function BundleText(b, withHave)
    if not b then return "|cff8890a0no bundle priced|r" end
    local t = ("%dx %s"):format(b.need, FG:ItemName(b.id))
    if withHave and b.have > 0 then t = t .. (" |cff8890a0(have %d)|r"):format(b.have) end
    return t
end

---------------------------------------------------------------------------
-- Crates
---------------------------------------------------------------------------
local OWN_CRATE = { { "Crate", 32, 196 }, { "Fill with", 232, 206 }, { "Progress", 444, 104 }, { "To complete", 556, 104, "RIGHT" } }
local MKT_CRATE = { { "Crate", 32, 166 }, { "Crate", 200, 62, "RIGHT" }, { "Cheapest bundle", 276, 146 }, { "Bundle", 424, 66, "RIGHT" },
                    { "Per favor", 494, 86, "RIGHT" } }

local function CrateTip(row)
    local e = row.e
    if not e then return end
    ItemTip(row, e.id)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine((LT["%s crate - level %d - %d Merchant's Favor%s"]):format(F.TIER_NAMES[e.tier] or "?", e.lvl, e.favor,
        e.sure and "" or " (estimate)"), 0.8, 0.8, 0.8)
    if e.owned > 0 then GameTooltip:AddLine((LT["You have %d."]):format(e.owned), 0.3, 0.82, 0.54) end
    GameTooltip:AddDoubleLine(LT["Crate on the Auction House:"], Money(e.crate))
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(LT["Fill it with ONE of these"] .. (e.owned > 1 and (LT[" (for all %d)"]):format(e.owned) or "") .. ":", 1, 0.82, 0)
    for _, b in ipairs(e.bundles) do
        local left = ("%dx %s"):format(b.need, FG:ItemName(b.id))
        if b.have > 0 then left = left .. (" (have %d)"):format(b.have) end
        local right = (e.owned > 0 and b.complete or b.full)
        local rt = right and (Money(right) .. " |cff8890a0" .. (HOW[e.owned > 0 and b.missHow or b.how] or "") .. "|r") or "|cff8890a0no price|r"
        local pick = (e.owned > 0 and b == e.fill) or (e.owned == 0 and b == e.best)
        GameTooltip:AddDoubleLine(pick and ("|cff40e040" .. left .. "|r") or left, rt)
    end
    if e.total then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(LT["Crate + cheapest bundle:"], Money(e.total))
        GameTooltip:AddDoubleLine(LT["Per Merchant's Favor:"], Money(math.floor(e.per)))
    end
    if not e.sure then GameTooltip:AddLine(LT["Expert and Artisan Favor follows the pattern of the lower tiers: not confirmed yet."], 0.6, 0.6, 0.6, true) end
    GameTooltip:Show()
end

-- the two buttons of a market row: the thing itself (a crate, a writ: always the Auction House) and what fills it (a bundle, an item: the
-- Auction House, a vendor or a craft). Away from the Auction House two "Go to AH" buttons would say the same thing twice, so the AH ones
-- merge into one wide button, and a vendor or craft button stays beside it.
Pair = function(r, mainId, mainWhat, mainLabel, subId, subQty, subHow, subRecipe, subWhat, subLabel)
    local wide = BTN_W * 2 + 4
    local b1, b2 = r.b[1], r.b[2]
    b1:SetWidth(BTN_W); b2:SetWidth(BTN_W)
    if FG.ahOpen then
        b2:Arm(mainId, 1, "ah", nil, mainWhat); b2:SetLabel(mainLabel)
        if subId then
            b1:Arm(subId, subQty, subHow, subRecipe, subWhat)
            if subHow == "ah" then b1:SetLabel(subLabel) end
        else b1:Arm(nil) end
        return
    end
    if subId and subHow ~= "ah" then                       -- a vendor / craft button, and one to go to the AH for the crate or writ
        b1:Arm(subId, subQty, subHow, subRecipe, subWhat)
        b2:Arm(mainId, 1, "ah", nil, mainWhat)
    else                                                    -- everything is at the AH: one wide button
        b2:Arm(nil)
        b1:SetWidth(wide)
        b1:Arm(mainId or subId, 1, "ah", nil, "The Auction House")
    end
end

local function FillOwnCrate(r, e)
    r.e, r.Tip = e, CrateTip
    r.icon:SetTexture(FG:ItemIcon(e.id))
    r.count:SetText(e.owned > 1 and e.owned or "")
    r.c[1]:SetText(FG:ColoredItemName(e.id, e.quality))
    local b = e.fill
    r.c[2]:SetText(BundleText(b, true))
    local done = b and b.missing == 0
    r.bar:SetColor(done and "green" or "gold")
    if P.fading then r.bar:SetProgress(0, true) end           -- the bars fill from empty only when the page opens
    r.bar:SetProgress(e.progress or 0)
    r.barText:SetText(b and (done and LT["|cff4dd08aready to hand in|r"] or ("%d / %d"):format(b.have, b.need)) or "")
    r.c[4]:SetText(done and LT["|cff4dd08adone|r"] or Money(e.toComplete))
    if b and not done then
        r.b[1]:Arm(b.id, b.missing, b.missHow, b.recipe, ("%dx %s"):format(b.missing, FG:ItemName(b.id)))
    else
        r.b[1]:Arm(nil)
    end
end

local function FillMarketCrate(r, e)
    r.e, r.Tip = e, CrateTip
    r.icon:SetTexture(FG:ItemIcon(e.id))
    r.count:SetText(e.owned > 0 and e.owned or "")
    r.c[1]:SetText(Hex(TIER_COLOR[e.tier]) .. e.name .. "|r" .. (e.usable and "" or LT[" |cffed5c54(lvl "] .. e.lvl .. ")|r"))
    r.c[2]:SetText(Money(e.crate))
    r.c[3]:SetText(e.best and ((LT["%dx %s |cff8890a0%s|r"]):format(e.best.qty, FG:ItemName(e.best.id), HOW[e.best.how] or "")) or LT["|cff8890a0?|r"])
    r.c[4]:SetText(Money(e.best and e.best.full))
    r.c[5]:SetText(e.per and ("|cffffd24d" .. FG.FormatMoney(math.floor(e.per), true) .. "|r") or LT["|cff8890a0?|r"])
    local b = e.best
    Pair(r, e.crate and e.id or nil, "1x " .. e.name, "Crate",
        b and b.id, b and b.qty, b and b.how, b and b.recipe, b and ("%dx %s"):format(b.qty, FG:ItemName(b.id)), "Bundle")
end

---------------------------------------------------------------------------
-- Writs
---------------------------------------------------------------------------
local OWN_WRIT = { { "Writ", 32, 186 }, { "Item to hand in", 222, 160 }, { "Hand in to", 386, 140 }, { "To complete", 528, 68, "RIGHT" },
                   { "Nets", 600, 62, "RIGHT" } }
local MKT_WRIT = { { "Writ", 32, 156 }, { "Profession", 192, 78 }, { "Writ", 274, 60, "RIGHT" }, { "Item", 338, 70, "RIGHT" },
                   { "Pouch", 412, 62, "RIGHT" }, { "Nets", 478, 102, "RIGHT" } }

local function WritTip(row)
    local e = row.e
    if not e then return end
    ItemTip(row, e.id)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine((LT["%s - %s writ%s"]):format(e.prof, F.WRIT_TIERS[e.tier] or "?", e.mine and "" or " |cffed5c54(not your profession)|r"), 0.8, 0.8, 0.8)
    if e.owned > 0 then GameTooltip:AddLine((LT["You have %d."]):format(e.owned), 0.3, 0.82, 0.54) end
    GameTooltip:AddDoubleLine(LT["Writ on the Auction House:"], Money(e.price))
    if e.craftId then
        local it = e.item or {}
        GameTooltip:AddDoubleLine(LT["Item: "] .. FG:ItemName(e.craftId), Money(e.itemCost) .. LT[" |cff8890a0"] .. (HOW[it.how] or "") .. "|r")
        if it.ah then GameTooltip:AddDoubleLine(LT["   bought at the Auction House"], Money(it.ah), 0.7, 0.7, 0.7) end
        if it.craft then GameTooltip:AddDoubleLine(LT["   crafted"] .. (it.known and "" or LT[" (recipe not known)"]), Money(it.craft), 0.7, 0.7, 0.7) end
        if (e.haveItem or 0) > 0 then GameTooltip:AddLine((LT["You have %d of the item."]):format(e.haveItem), 0.3, 0.82, 0.54) end
    else
        GameTooltip:AddLine(LT["The item this writ asks for is not known yet."], 0.7, 0.7, 0.7)
    end
    GameTooltip:AddDoubleLine(LT["Coin pouch (average):"], Money(e.pouch))
    GameTooltip:AddDoubleLine(LT["Reputation:"], "+" .. e.rep)
    if e.net then GameTooltip:AddDoubleLine(LT["Buy the writ and do it:"], Signed(e.net)) end
    if e.npc and e.npc ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(LT["Hand in to:"], e.npc .. " - " .. (e.zone ~= "" and e.zone or "?"))
        GameTooltip:AddLine(LT["Right-click: show the zone on the map"], 0.5, 1, 0.5)
    end
    GameTooltip:AddLine(LT["The item must stay tradeable to be handed in. Pouch values are estimates from player reports."], 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function WritClick(row, btn)
    local e = row.e
    if btn == "RightButton" and e and e.zone and e.zone ~= "" then FG:ShowZoneNameOnMap(e.zone, e.npc) end
end

local function ItemGet(r, e, qty)
    local it = e.item
    if e.craftId and it and it.unit and qty > 0 then
        r:Arm(e.craftId, qty, it.how, it.recipe, ("%dx %s"):format(qty, FG:ItemName(e.craftId)))
    else
        r:Arm(nil)
    end
end

local function FillOwnWrit(r, e)
    r.e, r.Tip, r.Click = e, WritTip, WritClick
    r.icon:SetTexture(FG:ItemIcon(e.id))
    r.count:SetText(e.owned > 1 and e.owned or "")
    r.c[1]:SetText(Hex(WRIT_COLOR[e.tier] or "text") .. e.name .. "|r")
    if e.craftId then
        local have, need = math.min(e.haveItem or 0, e.owned), e.owned
        r.c[2]:SetText(FG:ItemName(e.craftId) .. (have >= need and LT[" |cff4dd08a(have it)|r"] or (LT[" |cff8890a0(%d/%d)|r"]):format(have, need)))
    else
        r.c[2]:SetText(LT["|cff8890a0not known yet|r"])
    end
    r.c[3]:SetText(e.npc ~= "" and (e.npc .. LT[" |cff8890a0"] .. (e.zone or "") .. "|r") or LT["|cff8890a0?|r"])
    r.c[4]:SetText(e.toComplete == 0 and LT["|cff4dd08adone|r"] or Money(e.toComplete))
    r.c[5]:SetText(Signed(e.netOwned))
    ItemGet(r.b[1], e, e.missing or 0)
end

local function FillMarketWrit(r, e)
    r.e, r.Tip, r.Click = e, WritTip, WritClick
    r.icon:SetTexture(FG:ItemIcon(e.id))
    r.count:SetText(e.owned > 0 and e.owned or "")
    r.c[1]:SetText(Hex(WRIT_COLOR[e.tier] or "text") .. e.name .. "|r")
    r.c[2]:SetText((e.mine and "|cffe8e6dc" or "|cff8890a0") .. e.prof .. "|r")
    r.c[3]:SetText(Money(e.price))
    r.c[4]:SetText(e.itemCost and (Money(e.itemCost)) or LT["|cff8890a0?|r"])
    r.c[5]:SetText(Money(e.pouch))
    r.c[6]:SetText(Signed(e.net))
    local it = e.craftId and e.item and e.item.unit and e.item
    Pair(r, e.price and e.id or nil, "1x Writ: " .. e.name, "Writ",
        it and e.craftId, 1, it and it.how, it and it.recipe, it and ("1x " .. FG:ItemName(e.craftId)), "Item")
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local TIER_OPTS = {
    crates = { { 0, LT["All"] }, { 1, LT["Appr."] }, { 2, LT["Journ."] }, { 3, LT["Expert"] }, { 4, LT["Artisan"] } },
    writs = { { 0, LT["All"] }, { 1, LT["Journ."] }, { 2, LT["Expert"] }, { 3, LT["Artisan"] } },
}
FG.LocalizeLater(TIER_OPTS, { [2] = true })

local function Build(p)
    local root = p
    P.root = root
    M.Heading(p, LT["Crates & Writs"], LT["What you have, what it costs to finish, and the cheapest to buy."])
    local tabs = M.Segments(p, { { "crates", LT["Waylaid Crates"] }, { "writs", LT["Craftsman's Writs"] } },
        function() return P.tab end, function(k) P.tab = k; P.tier = 0; P.Refresh(true) end, 290)
    tabs:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -36)                 -- clear of the window's close button
    P.tabs = tabs

    P.tiles = {}
    local tw = (CW - 3 * 8) / 4
    for i = 1, 4 do P.tiles[i] = Tile(p, 28 + (i - 1) * (tw + 8), -82, tw, 52) end

    -- yours
    local OWN_H, MK_H = 44 + OWN_ROWS * ROW_H + 8, 44 + MARKET_ROWS * ROW_H + 8
    local own = Box(p, -144, OWN_H, "IN YOUR BAGS")
    own.sum = M.Text(own, 10, "mute", "RIGHT")
    own.sum:SetPoint("TOPRIGHT", -12, -11)
    own.empty = M.Text(own, 12, "dim", "CENTER")
    own.empty:SetPoint("TOP", own, "TOP", 0, -70)
    own.empty:SetWidth(640); own.empty:SetWordWrap(true)
    P.own = own

    -- the market
    local mkTop = -144 - OWN_H - 8
    local mk = Box(p, mkTop, MK_H, "CHEAPEST")
    P.mk = mk
    mk.filters = {}
    for _, key in ipairs({ "crates", "writs" }) do
        local opts = {}
        for i, o in ipairs(TIER_OPTS[key]) do opts[i] = { o[1], o[2] } end
        local seg = M.Segments(mk, opts, function() return P.tier end, function(k) P.tier = k; P.Refresh() end, 56 * #opts)
        seg:SetPoint("TOPRIGHT", mk, "TOPRIGHT", -150, -3)
        mk.filters[key] = seg
    end
    mk.switch = M.Switch(mk, function() if P.tab == "crates" then return P.usable end return P.mine end, function(v)
        if P.tab == "crates" then P.usable = v else P.mine = v end
        P.Refresh()
    end)
    mk.switch:SetPoint("TOPRIGHT", mk, "TOPRIGHT", -10, -7)
    mk.switchLabel = M.Text(mk, 11, "mute", "RIGHT")
    mk.switchLabel:SetPoint("RIGHT", mk.switch, "LEFT", -6, 0)

    -- the lists: one pair per tab (their columns differ), only one pair shown
    P.lists = {}
    local function Lists(key, ownCols, mkCols, ownFill, mkFill, bar)
        local ol = M.List(own, CW - 12, OWN_ROWS * ROW_H, ROW_H, function(l, i)
            return Row(l, i, ownCols, 1, bar)
        end, ownFill)
        ol:SetPoint("TOPLEFT", own, "TOPLEFT", 6, -44)
        local ml = M.List(mk, CW - 12, MARKET_ROWS * ROW_H, ROW_H, function(l, i) return Row(l, i, mkCols, 2) end, mkFill)
        ml:SetPoint("TOPLEFT", mk, "TOPLEFT", 6, -44)
        P.lists[key] = { own = ol, mk = ml, ownCols = ownCols, mkCols = mkCols }
    end
    Lists("crates", OWN_CRATE, MKT_CRATE, FillOwnCrate, FillMarketCrate, { "", 444, 100 })
    Lists("writs", OWN_WRIT, MKT_WRIT, FillOwnWrit, FillMarketWrit)

    -- keep it current: bags change what you own, the Auction House opening changes what the buttons do
    local ev = CreateFrame("Frame", nil, root)
    local pending
    local function Soon()
        if pending then return end
        pending = true
        C_Timer.After(0.4, function()
            pending = false
            if root:IsVisible() then P.Refresh(false, true) end
        end)
    end
    for _, e in ipairs({ "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_ITEM_LIST_UPDATE" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", Soon)
    return P
end

local function FadeRows(list)
    for i, r in ipairs(list.rows) do if r:IsShown() then M.FadeIn(r, (i - 1) * 0.035, 0.22) end end
end

-- quiet = a refresh from the bags or the Auction House: no fade, keep the scroll
function P.Refresh(fade, quiet)
    if not P.root then return end
    local key = P.tab
    P.tabs.Refresh()
    for k, l in pairs(P.lists) do l.own:SetShown(k == key); l.mk:SetShown(k == key) end
    for k, s in pairs(P.mk.filters) do s:SetShown(k == key); if k == key then s.Refresh() end end
    local L = P.lists[key]
    Heads(P.own, L.ownCols)
    Heads(P.mk, L.mkCols)
    P.mk.switch:Refresh(true)
    local t = P.tiles
    local owned, market
    if key == "crates" then
        owned = F.OwnedCrates()
        market = F.CheapestCrates({ tier = P.tier ~= 0 and P.tier or nil, usable = P.usable })
        P.mk.title:SetText(LT["CHEAPEST MERCHANT'S FAVOR"])
        P.mk.switchLabel:SetText(LT["Usable only"])
        P.own.empty:SetText(LT["No Waylaid Crates in your bags. Buy one from the list below, or pick them up as you play: this shows what each needs."])
        local n, cost, favor, unknown = 0, 0, 0, false
        for _, e in ipairs(owned) do
            n, favor = n + e.owned, favor + e.favor * e.owned
            if e.toComplete then cost = cost + e.toComplete else unknown = true end
        end
        t[1]:Set("Crates in your bags", "Waylaid Crates in your bags and bank (the bank counts once you have opened it).", "gold")
        t[1].value:SetText(n); t[1].note:SetText(#owned .. LT[" kind"] .. (#owned == 1 and "" or "s"))
        t[2]:Set("To complete them", "What the missing items cost, the cheapest way, counting what you already have.", "blue")
        M.CountMoney(t[2].value, cost); t[2].note:SetText(unknown and LT["some unpriced"] or "")
        t[3]:Set("Favor waiting", "The Merchant's Favor your crates give when you hand them in.", "green")
        t[3].value:SetText(favor); t[3].note:SetText(favor > 0 and LT["on hand-in"] or "")
        local best = market[1]
        t[4]:Set("Cheapest favor", "The crate (and its cheapest bundle) that gives Merchant's Favor for the least gold, with these filters.", { 0.75, 0.45, 1 })
        if best and best.per then
            M.CountMoney(t[4].value, math.floor(best.per)); t[4].note:SetText(best.name)
        else t[4].value:SetText(LT["|cff8890a0?|r"]); t[4].note:SetText(LT["scan for prices"]) end
        P.own.sum:SetText(n > 0 and (LT["%d crate%s, %s to complete"]):format(n, n == 1 and "" or "s", FG.FormatMoney(cost, true)) or "")
    else
        owned = F.OwnedWrits()
        market = F.BestWrits({ tier = P.tier ~= 0 and P.tier or nil, mine = P.mine })
        P.mk.title:SetText(LT["BEST WRITS TO BUY"])
        P.mk.switchLabel:SetText(LT["My professions"])
        P.own.empty:SetText(LT["No Craftsman's Writs in your bags. Buy one from the list below: this shows the item it asks for and where to hand it in."])
        local n, cost, pays, unknown = 0, 0, 0, false
        for _, e in ipairs(owned) do
            n, pays = n + e.owned, pays + e.pouch * e.owned
            if e.toComplete then cost = cost + e.toComplete else unknown = true end
        end
        t[1]:Set("Writs in your bags", "Craftsman's Writs in your bags and bank.", "gold")
        t[1].value:SetText(n); t[1].note:SetText(#owned .. LT[" kind"] .. (#owned == 1 and "" or "s"))
        t[2]:Set("To complete them", "What the items they ask for still cost (bought or crafted, whichever is cheaper), counting what you have.", "blue")
        M.CountMoney(t[2].value, cost); t[2].note:SetText(unknown and LT["some unknown"] or "")
        t[3]:Set("They pay", "The coin pouches of your writs (averages from player reports), before the cost of the items.", "green")
        M.CountMoney(t[3].value, pays); t[3].note:SetText(n > 0 and (LT["nets "] .. FG.FormatMoney(pays - cost, true)) or "")
        local best = market[1]
        t[4]:Set("Best writ to buy", "The writ that nets the most coin when you buy it and its item, with these filters.", { 0.75, 0.45, 1 })
        if best and best.net then
            M.CountMoney(t[4].value, best.net, nil, true); t[4].note:SetText(best.name)
        else t[4].value:SetText(LT["|cff8890a0?|r"]); t[4].note:SetText(LT["scan for prices"]) end
        P.own.sum:SetText(n > 0 and (LT["%d writ%s, %s to complete"]):format(n, n == 1 and "" or "s", FG.FormatMoney(cost, true)) or "")
    end
    P.own.empty:SetShown(#owned == 0)
    P.fading = not quiet
    L.own:SetData(owned, quiet)
    P.fading = false
    L.mk:SetData(market, quiet)
    if not quiet then
        FadeRows(L.own); FadeRows(L.mk)
        for i, tile in ipairs(t) do M.FadeIn(tile, (i - 1) * 0.05, 0.3) end
    end
end

-- a page of its own, just before Settings
local at
for i, k in ipairs(M.order) do if k == "settings" then at = i end end
M.AddPage("favor", LT["Crates & Writs"], "Interface\\Icons\\INV_Crate_03", function(p)
    local obj = Build(p)
    -- opening the page plays the fade; a redraw because item names came in (why = "names") is quiet
    return { Refresh = function(_, why) if why == "names" then P.Refresh(false, true) else P.Refresh(true) end end }
end, at)
