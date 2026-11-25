import re


def patch(path, sum_expr):
    s = open(path, encoding='utf8', newline='').read()
    nl = '\r\n' if '\r\n' in s else '\n'
    s = s.replace('\r\n', '\n')
    a = s.index('local LOOT_ROW, LOOT_MAX = 20, 14')
    end_marker = '    if state then lp.sum:SetText(%s) end\nend\n' % sum_expr
    b = s.index(end_marker, a) + len(end_marker)
    new = '''-- The list under the window is short: the items worth the most come first (then the ones you have the most of), LOOT_MAX of them, and what does
-- not fit is counted in one line at the bottom. A new item fades in; an item that moves up or down the list just changes row.
local LOOT_ROW, LOOT_MAX = 20, 8

ShowGain = function(e, isNew)
    if not hud then return end
    local lp = hud.loot
    local m = M()
    local list = {}
    for _, it in ipairs(state.itemList) do list[#list + 1] = it end
    table.sort(list, function(x, y)
        if x.gold ~= y.gold then return x.gold > y.gold end
        if x.n ~= y.n then return x.n > y.n end
        return x.id < y.id
    end)
    local shown = math.min(#list, LOOT_MAX)
    for i = 1, shown do
        local it = list[i]
        local row = lp.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, lp)
            row:SetSize(244, LOOT_ROW)
            row:SetPoint("TOPLEFT", lp, "TOPLEFT", 10, -22 - (i - 1) * LOOT_ROW)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 0, 0)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.name = m.Text(row, 11, "text")
            row.name:SetPoint("LEFT", 22, 0); row.name:SetWidth(112)
            row.qty = m.Text(row, 11, "gold", "RIGHT")
            row.qty:SetPoint("LEFT", 136, 0); row.qty:SetWidth(34)
            row.val = m.Text(row, 11, "text", "RIGHT")
            row.val:SetPoint("RIGHT", 0, 0); row.val:SetWidth(70)
            lp.rows[i] = row
        end
        if row.itemId ~= it.id then
            row.itemId = it.id
            row.icon:SetTexture(FG:ItemIcon(it.id))
            row.name:SetText(FG:ColoredItemName(it.id))
            if lp:IsShown() or isNew then                     -- an item that comes into the list fades in
                row:SetAlpha(0)
                local t = 0
                m.Animate(function(dt)
                    t = t + dt
                    row:SetAlpha(math.min(1, t / 0.35))
                    return t >= 0.35
                end)
            end
        end
        row.qty:SetText("x" .. it.n)
        row.val:SetText(Money(it.gold))
        row:Show()
    end
    for i = shown + 1, #lp.rows do
        lp.rows[i]:Hide()
        lp.rows[i].itemId = nil
    end
    -- what is not listed: how many items, and what they came to
    local rest, restGold = #list - shown, 0
    for i = shown + 1, #list do restGold = restGold + list[i].gold end
    if not lp.more then
        lp.more = m.Text(lp, 10, "mute")
        lp.more:SetPoint("BOTTOMLEFT", 10, 8)
    end
    if rest > 0 then
        lp.more:SetText(("+ %d more items  -  %s"):format(rest, Money(restGold)))
        lp.more:Show()
    else
        lp.more:Hide()
    end
    lp:SetHeight(30 + shown * LOOT_ROW + (rest > 0 and 14 or 0))
    lp:Show()
    if state then lp.sum:SetText(@@SUM@@) end
end
'''.replace('@@SUM@@', sum_expr)
    s = s[:a] + new + s[b:]
    open(path, 'w', encoding='utf8', newline='').write(s.replace('\n', nl))


patch('Capitalism/FarmRun.lua', 'Money(state.gold)')
patch('Capitalism/Tracker.lua', 'Money(state.itemsGold or 0)')
print('ok')
