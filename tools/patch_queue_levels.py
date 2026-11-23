"""One-off patch: the craft queue also accepts leveling-planner recipes (entries with a spell id)."""
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Capitalism")
p = os.path.join(ROOT, "Queue.lua")
s = open(p, encoding="utf8").read()


def rep(a, b):
    global s
    assert a in s, a
    s = s.replace(a, b, 1)


rep('''function FG:QueueCompute()
    local index = RecipeIndex()''', '''-- recipes from the leveling planner are queued by spell id
function FG:QueueAddLevel(sid, qty)
    qty = math.max(1, math.floor(tonumber(qty) or 1))
    self:LevelEnsureIndex()
    local rec = self.levelIndex[sid]
    local q = self:QueueList()
    for _, e in ipairs(q) do
        if e.sid == sid then
            e.qty = e.qty + qty
            self:CalcQueueUpdate()
            return
        end
    end
    q[#q + 1] = { sid = sid, qty = qty }
    self:CalcQueueUpdate()
end

function FG:LevelEnsureIndex()
    if self.levelIndexReady then return end
    for _, p in ipairs(D.levelingProfs or {}) do self:LevelRecipes(p[1]) end
    self.levelIndexReady = true
end

function FG:QueueCompute()
    local index = RecipeIndex()
    self:LevelEnsureIndex()''')

rep('''    for _, e in ipairs(self:QueueList()) do
        local r = index[e.rid]
        if r then''', '''    for _, e in ipairs(self:QueueList()) do
        local r = index[e.rid]
        local lvl = e.sid and self.levelIndex[e.sid]
        if lvl then
            -- same shape as a D.recipes row: [4] product, [5] yield, [10] quality, [11] reagents
            r = { lvl.sid, lvl.key, lvl.L, lvl.product, lvl.yield, 0, 0, 0, 0, 1, lvl.reagents, levelName = lvl.name }
        end
        if r then''')

rep('''            local row = { e = e, r = r, crafts = crafts, made = crafts * yield }''', '''            local row = { e = e, r = r, crafts = crafts, made = crafts * yield }
            if r.levelName then
                if r[4] and r[4] > 0 then
                    row.nameText, row.icon = self:ColoredItemName(r[4], 1), self:ItemIcon(r[4])
                else
                    row.nameText = "|cffffffff" .. r.levelName .. "|r"
                    row.icon = self:ItemIcon(r[11][1] and r[11][1][1] or 0)
                end
            else
                row.nameText, row.icon = self:ColoredItemName(r[4], r[10]), self:ItemIcon(r[4])
            end''')

rep('''            row.icon:SetTexture(self:ItemIcon(e.r[4]))
            row.name:SetText(self:ColoredItemName(e.r[4], e.r[10]))
            row.qty:SetText("x" .. e.e.qty)''', '''            row.icon:SetTexture(e.icon)
            row.name:SetText(e.nameText)
            row.qty:SetText("x" .. e.e.qty)''')

rep('''            if s.entry then
                ItemTooltip(s, s.entry.r[4])
                GameTooltip:Show()
            end''', '''            if s.entry then
                if s.entry.r[4] and s.entry.r[4] > 0 then
                    ItemTooltip(s, s.entry.r[4])
                else
                    GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(s.entry.r.levelName or "Craft", 1, 1, 1)
                end
                GameTooltip:Show()
            end''')
open(p, "w", encoding="utf8", newline="\n").write(s)
print("queue patched")
