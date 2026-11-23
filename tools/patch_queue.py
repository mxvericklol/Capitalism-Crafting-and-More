"""One-off patch: wire the craft queue (Queue.lua) into Calc.lua, UI.lua and the TOC."""
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism")


def edit(name, pairs):
    path = os.path.join(ROOT, name)
    s = open(path, encoding="utf8").read()
    for a, b in pairs:
        assert a in s, (name, a)
        s = s.replace(a, b, 1)
    open(path, "w", encoding="utf8", newline="\n").write(s)


edit("Calc.lua", [
    ('''function FG.CalcView(profCode)
    return {
        key = "calc_" .. (profCode or "ALL"),
        calc = true,
        calcProf = profCode,''', '''function FG.CalcView(profCode, queue)
    return {
        key = "calc_" .. (queue and "QUEUE" or (profCode or "ALL")),
        calc = true,
        calcQueue = queue and true or false,
        calcProf = profCode,'''),
    ('''function FG:CalcUpdatePanel(typing)
    local P = self.calcUI
    if not P then return end
    local c = self:CalcCompute()''', '''function FG:CalcUpdatePanel(typing)
    local P = self.calcUI
    if not P then return end
    if self.currentView and self.currentView.calcQueue then
        self:CalcQueueUpdate()
        return
    end
    local c = self:CalcCompute()'''),
    ('''function FG:CalcLayout(v)
    self.db.calc = self.db.calc or { qty = 1 }
    self.calcProf = v.calcProf
    self.calcFrame:Show()
    self:CalcBuildList()
end''', '''function FG:CalcLayout(v)
    self.db.calc = self.db.calc or { qty = 1 }
    self.calcProf = v.calcProf
    self.calcFrame:Show()
    if self.calcUI and self.calcUI.queue then self.calcUI.queue:SetShown(v.calcQueue and true or false) end
    if v.calcQueue then
        self.calcUI.detail:Hide()
        self.calcUI.empty:Hide()
    end
    self:CalcBuildList()
end'''),
    ('''    P.crafts:SetWidth(PANEL_W)
    P.crafts:SetJustifyH("LEFT")
    P.crafts:SetWordWrap(false)
''', '''    P.crafts:SetWidth(PANEL_W - 126)
    P.crafts:SetJustifyH("LEFT")
    P.crafts:SetWordWrap(false)
    local addQ = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    addQ:SetSize(120, 20)
    addQ:SetPoint("TOPLEFT", d, "TOPLEFT", PANEL_X + PANEL_W - 120, -141)
    addQ:SetText("Add to queue")
    addQ:SetScript("OnClick", function()
        local r = FG:CalcSelected()
        if r then FG:QueueAdd(r, tonumber(FG.db.calc.qty) or 1) end
    end)
    addQ:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("Add this craft (and the quantity above) to the craft queue.", 1, 1, 1, true)
        GameTooltip:AddLine("The Queue sub tab shows the combined shopping list.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    addQ:SetScript("OnLeave", function() GameTooltip:Hide() end)
'''),
    ('''    -- keep the "Have" column current
    local ev = CreateFrame("Frame")''', '''    self:BuildCalcQueueUI(calc, P)

    -- keep the "Have" column current
    local ev = CreateFrame("Frame")'''),
    ('''            { text = "Go to Calculator", func = function() FG:GoToCalculator(r) end },''', '''            { text = "Go to Calculator", func = function() FG:GoToCalculator(r) end },
            { text = "Add to craft queue", func = function() FG:QueueAdd(r, 1) end },'''),
])

edit("UI.lua", [
    ('''    table.insert(FG.Tabs[7].subs, { label = FG.PROF[code].name, view = FG.CalcView(code) })
end''', '''    table.insert(FG.Tabs[7].subs, { label = FG.PROF[code].name, view = FG.CalcView(code) })
end
table.insert(FG.Tabs[7].subs, { label = "Queue", view = FG.CalcView(nil, true) })'''),
    ("if count > 7 then", "if count > 8 then"),
])

edit("Capitalism.toc", [("Calc.lua\n", "Calc.lua\nQueue.lua\n")])
print("queue wired")
