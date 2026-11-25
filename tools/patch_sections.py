p = 'Capitalism/Modern/Profit.lua'
s = open(p, encoding='utf8', newline='').read()
nl = '\r\n' if '\r\n' in s else '\n'
s = s.replace('\r\n', '\n')


def rep(a, b):
    global s
    assert a in s, a[:70]
    s = s.replace(a, b, 1)


# colours of the three sections
rep('''local SEC = {
    { key = "unsold", title = "Unsold", cols''', '''-- each section has its own colour: a tinted background and an outline of the same colour
local SEC_COLOR = {
    unsold = { fill = { 0.135, 0.115, 0.07 }, line = { 0.80, 0.63, 0.25 }, text = { 1, 0.82, 0.30 } },
    auctioned = { fill = { 0.07, 0.10, 0.17 }, line = { 0.30, 0.52, 0.85 }, text = { 0.44, 0.66, 1 } },
    sold = { fill = { 0.07, 0.135, 0.10 }, line = { 0.25, 0.65, 0.45 }, text = { 0.30, 0.82, 0.54 } },
}
local SEC = {
    { key = "unsold", title = "Unsold", cols''')

# the loop: a panel per section; everything of the section sits on it
a = s.index('local function BuildCrafts(v)')
b = s.index('---------------------------------------------------------------------------\n-- Manual Profit Tracker')
new = '''local function BuildCrafts(v)
    P.sec = {}
    local top = 0
    local panelH = 30 + SECTION_ROWS * ROW_H + 10
    for si, sec in ipairs(SEC) do
        local col = SEC_COLOR[sec.key]
        local box = M.Panel(v, col.fill, col.line)
        box:SetPoint("TOPLEFT", v, "TOPLEFT", 22, top + 6)
        box:SetSize(CW + 12, panelH - 2)
        local accent = box:CreateTexture(nil, "ARTWORK")                 -- a strip of the colour down the left edge
        accent:SetColorTexture(col.line[1], col.line[2], col.line[3], 1)
        accent:SetPoint("TOPLEFT", 0, 0); accent:SetPoint("BOTTOMLEFT", 0, 0); accent:SetWidth(4)
        local hd = M.Text(box, 11, col.text)
        hd:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -8)
        hd:SetText(sec.title:upper())
        local sum = M.Text(box, 10, "mute", "RIGHT")
        sum:SetPoint("TOPRIGHT", box, "TOPRIGHT", -16, -8)
        for _, c in ipairs(sec.cols) do
            local h = M.Text(box, 9, "dim", "RIGHT")
            h:SetPoint("TOPLEFT", box, "TOPLEFT", c[2] - 22, -22)
            h:SetWidth(c[3])
            h:SetText(c[1]:upper())
        end
        local list = M.List(box, CW, SECTION_ROWS * ROW_H, ROW_H, function(l, i)
            local r = CreateFrame("Button", nil, l)
            r.bg = r:CreateTexture(nil, "BACKGROUND")
            r.bg:SetAllPoints(); r.bg:SetColorTexture(col.line[1] * 0.5, col.line[2] * 0.5, col.line[3] * 0.5); r.bg:SetAlpha(i % 2 == 0 and 0.30 or 0.14)
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 6, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.name = M.Text(r, 12, "text"); r.name:SetPoint("LEFT", 30, 0); r.name:SetWidth(270)
            r.c = {}
            for k, c in ipairs(sec.cols) do
                r.c[k] = M.Text(r, 12, "text", "RIGHT")
                r.c[k]:SetPoint("LEFT", r, "LEFT", c[2] - 28, 0)
                r.c[k]:SetWidth(c[3])
            end
            r:SetScript("OnEnter", function(s)
                if not s.id then return end
                if ItemTip(s, s.id) then
                    local ls = FG:LedgerListings(s.id)
                    if #ls > 0 then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("Auctioned:", 1, 0.82, 0.25)
                        for _, a in ipairs(ls) do
                            GameTooltip:AddLine(("%dx at %s each, listed %s"):format(a.qty, FG.FormatMoney(a.unit, true), date("%d %b %H:%M", a.t)), 0.8, 0.8, 0.8)
                        end
                    end
                    GameTooltip:Show()
                end
            end)
            r:SetScript("OnLeave", function() GameTooltip:Hide() end)
            return r
        end, function(r, d)
            r.id = d.id
            r.icon:SetTexture(FG:ItemIcon(d.id))
            r.name:SetText(FG:ColoredItemName(d.id))
            if sec.key == "unsold" then
                r.c[1]:SetText("|cffffd24d" .. d.unsold .. "|r")
                r.c[2]:SetText(Money(math.floor(d.cost * d.unsold / math.max(1, d.made))))
                local w = FG.ProfitUnitValue and FG:ProfitUnitValue(d.id) or 0
                r.c[3]:SetText(w > 0 and Money(math.floor(w * d.unsold)) or "|cff8890a0no price|r")
            elseif sec.key == "auctioned" then
                r.c[1]:SetText("|cff6fa8ff" .. d.listed .. "|r")
                local unit, when = 0, 0
                for _, a in ipairs(FG:LedgerListings(d.id)) do unit, when = math.max(unit, a.unit), math.max(when, a.t) end
                r.c[2]:SetText(unit > 0 and Money(unit) or "|cff8890a0?|r")
                r.c[3]:SetText(when > 0 and date("%d %b %H:%M", when) or "")
            else
                r.c[1]:SetText(d.sold)
                r.c[2]:SetText(Money(math.floor(d.cost * d.sold / math.max(1, d.made))))
                r.c[3]:SetText(Signed(math.floor(d.profit)))
            end
        end)
        list:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -36)
        local empty = M.Text(box, 11, "dim", "CENTER")
        empty:SetPoint("TOP", box, "TOP", 0, -62)
        empty:SetWidth(560)
        empty:SetText(EMPTY[sec.key])
        P.sec[si] = { key = sec.key, list = list, empty = empty, sum = sum }
        top = top - panelH - 4
    end
end

'''
s = s[:a] + new + s[b:]
open(p, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))
print('ok')
