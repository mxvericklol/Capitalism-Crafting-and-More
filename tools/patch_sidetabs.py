"""One-off patch: several side tabs (Items, Profit) on the right edge, plus the Profit view hooks."""
import os

p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism", "UI.lua")
s = open(p, encoding="utf8").read()


def rep(a, b):
    global s
    assert a in s, a
    s = s.replace(a, b, 1)


a = s.index("    -- side tab on the right edge of the window: Items")
b = s.index("    self:BuildCalcUI(f)", a)
new = r'''    -- side tabs on the right edge of the window (Items, Profit)
    self.sideTabs = {}
    local sideN = 0
    for idx, t in ipairs(FG.Tabs) do
        if t.side then
            sideN = sideN + 1
            -- styled like the bottom tabs: dark panel, gold text, brighter gold border when selected
            local sb = CreateFrame("Button", "CapitalismSideTab" .. sideN, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
            sb:SetSize(74, 34)
            sb:SetPoint("TOPLEFT", f, "TOPRIGHT", -6, -50 - (sideN - 1) * 38)
            sb:SetFrameLevel(f:GetFrameLevel() + 6)
            sb:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = false, edgeSize = 14,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            sb.text = sb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            sb.text:SetPoint("CENTER", sb, "CENTER", 2, 0)
            sb.text:SetText(t.name)
            sb.tip = t.tip
            function sb:SetActive(on)
                self.active = on
                if on then
                    self:SetBackdropColor(0.22, 0.15, 0.05, 1)
                    self:SetBackdropBorderColor(1, 0.82, 0, 1)
                    self.text:SetTextColor(1, 1, 1)
                else
                    self:SetBackdropColor(0.08, 0.05, 0.03, 0.97)
                    self:SetBackdropBorderColor(0.6, 0.45, 0.15, 1)
                    self.text:SetTextColor(1, 0.82, 0)
                end
            end
            sb:SetActive(false)
            sb:SetID(idx)
            sb:SetScript("OnEnter", function(s2)
                if not s2.active then s2:SetBackdropColor(0.16, 0.1, 0.04, 1) end
                GameTooltip:SetOwner(s2, "ANCHOR_RIGHT")
                GameTooltip:AddLine(FG.Tabs[s2:GetID()].name, 1, 0.82, 0)
                if s2.tip then GameTooltip:AddLine(s2.tip, 1, 1, 1, true) end
                GameTooltip:Show()
            end)
            sb:SetScript("OnLeave", function(s2)
                if not s2.active then s2:SetBackdropColor(0.08, 0.05, 0.03, 0.97) end
                GameTooltip:Hide()
            end)
            sb:SetScript("OnClick", function(s2) FG:SelectTab(s2:GetID()) end)
            self.sideTabs[idx] = sb
        end
    end

'''
s = s[:a] + new + s[b:]

rep('''    if self.sideTab then
        self:SideTabActive''' if False else '''    if self.sideTab then
        self.sideTab:SetActive(tab.side and true or false)
    end''', '''    for idx, sb in pairs(self.sideTabs or {}) do sb:SetActive(idx == self.db.ui.tab) end''')

rep('''    { name = "Items", side = true, subs = {''', '''    { name = "Items", side = true, tip = "Every item with a saved Auction House price: description, price and sales per day.", subs = {''')
rep('''        { label = "Recipes",  view = { key = "items_recipes", itemsView = true, filter = "recipes" } },
    } },
}''', '''        { label = "Recipes",  view = { key = "items_recipes", itemsView = true, filter = "recipes" } },
    } },
    { name = "Profit", side = true, tip = "Track the gold you earn: farming sessions, crafted items and auction sales, with lifetime stats.", subs = {
        { label = "Farming",  view = { key = "profit_farm",  profitView = true, mode = "farm" } },
        { label = "Crafting", view = { key = "profit_craft", profitView = true, mode = "craft" } },
    } },
}''')

# views
rep('''    if self.listPanel then self.listPanel:SetShown(not (v.calc or v.settings or v.itemsView)) end
    self:ItemsHide()''', '''    if self.listPanel then self.listPanel:SetShown(not (v.calc or v.settings or v.itemsView or v.profitView)) end
    self:ItemsHide()
    self:ProfitHide()
    if v.profitView then
        self.search:Hide()
        self.scroll:Hide()
        for _, cb in ipairs(self.checks) do cb:Hide() end
        for _, h in ipairs(self.headers) do h:Hide() end
        for _, row in ipairs(self.rows) do row:Hide() end
        if self.emptyText then self.emptyText:Hide() end
        self:CalcHide()
        self:SettingsHide()
        self:ProfitShow(v)
        return
    end''')
rep('''    if self.currentView.itemsView then
        self:ItemsUpdate()''', '''    if self.currentView.profitView then
        self:ProfitUpdate()
        self:UpdateStatus()
        self.sourceBtn:SetText("Prices: " .. self:SourceLabel())
        return
    end
    if self.currentView.itemsView then
        self:ItemsUpdate()''')
rep('''    if v.itemsView then self:ItemsUpdate(); return end''', '''    if v.profitView then self:ProfitUpdate(); return end
    if v.itemsView then self:ItemsUpdate(); return end''')
rep('''        if self.currentView and self.currentView.itemsView then''', '''        if self.currentView and self.currentView.profitView then
            text = "Profit tracker   |   Prices: " .. self:SourceDescription()
        end
        if self.currentView and self.currentView.itemsView then''')
rep('''    self:BuildItemsUI(f)''', '''    self:BuildItemsUI(f)
    self:BuildProfitUI(f)''')
open(p, "w", encoding="utf8", newline="\n").write(s)
print("ok")
