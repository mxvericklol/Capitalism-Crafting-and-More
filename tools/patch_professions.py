"""One-off patch: Professions side tab (leveling planner) wiring."""
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism")


def edit(name, pairs):
    path = os.path.join(ROOT, name)
    s = open(path, encoding="utf8").read()
    for a, b in pairs:
        assert a in s, (name, a)
        s = s.replace(a, b, 1)
    open(path, "w", encoding="utf8", newline="\n").write(s)


edit("LevelingUI.lua", [('''    U.modePath:SetEnabled(false) -- replaced below
    U.modePath:SetEnabled(true)
''', '')])

edit("Capitalism.toc", [
    ("Data_Writs.lua\n", "Data_Writs.lua\nData_Leveling.lua\n"),
    ("ProfitUI.lua\n", "ProfitUI.lua\nLeveling.lua\nLevelingUI.lua\n"),
])

edit("UI.lua", [
    ('''        { label = "Crafting", view = { key = "profit_craft", profitView = true, mode = "craft" } },
    } },
}''', '''        { label = "Crafting", view = { key = "profit_craft", profitView = true, mode = "craft" } },
    } },
    { name = "Professions", side = true, tip = "Leveling planner: the cheapest way to level every profession, with orange recipes preferred and yellow ones where needed, plus the craft queue.", subs = {} },
}
for _, p in ipairs(D.levelingProfs or {}) do
    table.insert(FG.Tabs[#FG.Tabs].subs, { label = p[2], view = { key = "level_" .. p[1], levelView = true, prof = p[1] } })
end'''),
    ('''    if self.listPanel then self.listPanel:SetShown(not (v.calc or v.settings or v.itemsView or v.profitView)) end
    self:ItemsHide()
    self:ProfitHide()''', '''    if self.listPanel then self.listPanel:SetShown(not (v.calc or v.settings or v.itemsView or v.profitView or v.levelView)) end
    self:ItemsHide()
    self:ProfitHide()
    self:LevelHide()
    if v.levelView then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcHide()
        self:SettingsHide()
        self:LevelShow(v)
        return
    end'''),
    ('''    if self.currentView.profitView then
        self:ProfitUpdate()''', '''    if self.currentView.levelView then
        self:LevelUpdate()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    if self.currentView.profitView then
        self:ProfitUpdate()'''),
    ('''    if v.profitView then self:ProfitUpdate(); return end''', '''    if v.levelView then self:LevelUpdate(); return end
    if v.profitView then self:ProfitUpdate(); return end'''),
    ('''        if self.currentView and self.currentView.profitView then
            text = "Profit tracker   |   Prices: " .. self:SourceDescription()
        end''', '''        if self.currentView and self.currentView.profitView then
            text = "Profit tracker   |   Prices: " .. self:SourceDescription()
        end
        if self.currentView and self.currentView.levelView then
            text = "Leveling planner   |   Prices: " .. self:SourceDescription()
        end'''),
    ('''    self:BuildProfitUI(f)''', '''    self:BuildProfitUI(f)
    self:BuildLevelUI(f)'''),
])
print("professions wired")
