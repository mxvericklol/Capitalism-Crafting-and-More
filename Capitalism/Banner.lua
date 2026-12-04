-- Capitalism!: the route assistant. A banner at the top of the screen that follows a profession route from the Professions tab and
-- says what to do next - get a missing tool, learn the recipe (and go to the trainer), buy materials, craft - with buttons to
-- skip a task, step through the tasks, set a waypoint and follow it with a GPS arrow, open the planner, or stop the route.
--
-- It is built from the same plan the Professions tab shows, made again from your current skill whenever your skill, bags or recipes
-- change, so it never goes stale. Navigation maths is in Navigation.lua; map waypoints in Waypoints.lua.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local assistant
local view = { index = 1 }
local current = { tasks = {}, rank = nil, route = nil, step = nil }

local KIND_COLOR = {
    tool = { 0.35, 0.65, 1 }, learn = { 0.75, 0.45, 1 }, buy = { 1, 0.82, 0.25 }, craft = { 0.35, 0.9, 0.45 },
    gather = { 0.95, 0.6, 0.25 }, mail = { 0.55, 0.8, 1 },
}
local ICON = {
    tool = "Interface\\Icons\\INV_Hammer_20", learn = "Interface\\Icons\\INV_Misc_Book_09",
    buy = "Interface\\Icons\\INV_Misc_Coin_01", craft = "Interface\\Icons\\INV_Misc_Gear_01",
    gather = "Interface\\Icons\\INV_Pick_02", mail = "Interface\\Icons\\INV_Letter_15",
}

-- bags and bank, plus what was bought at the Auction House and waits in the mailbox (Purchases.lua)
local function ItemCount(id)
    if FG.OwnedCount then return FG:OwnedCount(id) end
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

local function ProfName(key)
    local gk = FG.GatherKinds and FG.GatherKinds[key]
    if gk then return gk.name end
    for _, p in ipairs(D.levelingProfs or {}) do if p[1] == key then return p[2] end end
    return key
end

local function Opt(name)
    local a = FG.db and FG.db.assistant
    if not a or a[name] == nil then return name ~= "collapsed" end       -- everything is on, except "collapsed"
    return a[name]
end

local function SetOpt(name, value)
    FG.db.assistant = FG.db.assistant or {}
    FG.db.assistant[name] = value
end

---------------------------------------------------------------------------
-- Trainer for a recipe
---------------------------------------------------------------------------
-- Can you use a trainer ({ id, name, zones, allianceReact, hordeReact, ... })? Not the other faction's (-1). Every character has a
-- faction (Skyborne too: it is picked on the character screen); nil only when the game cannot say yet, and then any trainer counts.
local function TrainerUsable(t, fac)
    if fac == 2 then return t[5] >= 0 end
    if fac == 1 then return t[4] >= 0 end
    return true
end

-- the nearest trainer (with known coordinates) that can teach a profession recipe learned at `learnedAt`
function FG:TrainerFor(profName, learnedAt, prefZone)
    local ranks = D.training and D.training[profName]
    if not ranks then return nil end
    local pick
    for _, rk in ipairs(ranks) do
        if rk[2] <= math.max(learnedAt or 1, 1) then pick = rk end
    end
    pick = pick or ranks[1]
    local fac = self.EffectiveFaction and self:EffectiveFaction() or self:PlayerFaction()
    local here = self.ContinentOf and self.ContinentOf(self.PlayerMapID and self.PlayerMapID())
    if prefZone and self.ContinentOf then                      -- a route from the start zone: trainers near that zone, not near where you stand
        local startMap = self:MapIDForZone(prefZone)
        local c = startMap and self.ContinentOf(startMap)
        if c then here = c end
    end
    local best, bestScore
    for _, t in ipairs(pick[6]) do
        if TrainerUsable(t, fac) then
            local sp = self:NPCSpots(t[1])[1]
            if sp then
                -- the zone where this race starts first, then the continent the player is on
                local score = (self.ContinentOf and self.ContinentOf(sp.mapID) == here) and 1 or 0
                if prefZone then
                    for _, z in ipairs(t[3] or {}) do if z == prefZone then score = score + 2 break end end
                end
                if not best or score > bestScore then best, bestScore = t, score end
            end
        end
    end
    return best and { id = best[1], name = best[2] } or nil
end

-- the destination of an NPC for the navigation: { map, x, y, name, zone }, or nil
local function NPCDest(npcId, name)
    local sp = FG:NPCSpots(npcId)[1]
    if not sp then return nil end
    return { map = sp.mapID, x = sp.x, y = sp.y, name = name, zone = sp.zone }
end

---------------------------------------------------------------------------
-- The trainer for a rank (Apprentice, Journeyman, Expert, Artisan): of those who teach that rank (Data_Training.lua) and serve your
-- faction, the one that takes the least time to reach from where you are now (the travel planner of Routes.lua: walking, boats,
-- flights). When the game does not say where you are, the one TrainerFor picks: the start zone of your race first, then your continent.
-- { id, name, zone, note (a cookbook or a quest instead of a trainer), dest, seconds }, or nil. Kept for 15 seconds (a travel plan for
-- every trainer of a rank is some work, and the banner asks often).
---------------------------------------------------------------------------
local nearestCache = {}
function FG:NearestTrainer(profName, rankIndex)
    local ranks = D.training and D.training[profName]
    local rk = ranks and ranks[rankIndex]
    if not rk then return nil end
    local fac = self.EffectiveFaction and self:EffectiveFaction() or self:PlayerFaction()
    local ck = profName .. ":" .. rankIndex .. ":" .. tostring(fac) .. ":" .. tostring(self:StartZone())
    local hit = nearestCache[ck]
    if hit and GetTime() - hit.t < 15 then return hit.v end
    local best, bestSecs, noSpot
    for _, t in ipairs(rk[6]) do
        if TrainerUsable(t, fac) then
            local dest = NPCDest(t[1], t[2])
            -- (no coordinates: a cookbook seller or a quest giver we only know the zone of; the last resort)
            if not dest and not noSpot then
                noSpot = { id = t[1], name = t[2], note = t[7], zones = t[3], zone = t[3] and t[3][1] and self:ZoneName(t[3][1]) or nil }
            end
            if dest then
                local ok, legs, total = pcall(self.PlanTravel, self, dest)
                local secs = (ok and legs and total) or nil
                if secs and (not best or secs < bestSecs) then
                    best, bestSecs = { id = t[1], name = t[2], note = t[7], zone = dest.zone, dest = dest }, secs
                end
            end
        end
    end
    if best then
        best.seconds = bestSecs
    else
        local t = self:TrainerFor(profName, rk[2], self:StartZone())
        if t then
            local dest = NPCDest(t.id, t.name)
            best = { id = t.id, name = t.name, zone = dest and dest.zone, dest = dest }
            for _, e in ipairs(rk[6]) do if e[1] == t.id then best.note = e[7] end end
        end
    end
    best = best or noSpot
    nearestCache[ck] = { t = GetTime(), v = best }
    return best
end

-- a banner task for a trainer step ({ rank, rankName, prof, minLevel, cost }): "Train Artisan Leatherworking", with the nearest trainer of
-- that rank as where the arrow leads
function FG:TrainTask(tr)
    local t = self:NearestTrainer(tr.prof, tr.rank)
    local lvl = UnitLevel and UnitLevel("player")
    lvl = FG.Plain(lvl)
    local detail
    if t then
        detail = ("Nearest: %s%s - %s"):format(t.name, t.zone and (" in " .. t.zone) or "", self.FormatMoney(tr.cost or 0))
        if t.note then detail = detail .. "  (" .. t.note .. ")" end
    else
        detail = "No trainer with a known position for your faction"
    end
    if lvl and tr.minLevel and lvl < tr.minLevel then detail = ("Needs level %d  -  "):format(tr.minLevel) .. detail end
    local text = tr.learn and ("Learn " .. tr.prof) or ("Train " .. tr.rankName .. " " .. tr.prof)
    return { key = "train:" .. tr.prof .. ":" .. tr.rank, kind = "learn", title = tr.learn and L["Learn the profession"] or L["Train"],
             text = text, detail = detail, dest = t and t.dest or nil,
             go = (t and not t.dest) and function() FG:NavToTrainer(tr.prof, tr.rank) end or nil, goLabel = "Map" }
end

-- "Navigate to closest trainer": a waypoint on the map and the arrow to the nearest trainer of that rank
function FG:NavToTrainer(profName, rankIndex)
    local t = self:NearestTrainer(profName, rankIndex)
    if not t then
        self:Print((L["No %s trainer with a known position for your faction."]):format(profName))
        return false
    end
    local rankName = FG.RANK_NAMES and FG.RANK_NAMES[rankIndex] or ""
    if t.note then self:Print(("%s %s: %s"):format(rankName, profName, t.note)) end
    if t.dest and self:ShowNPC(t.id, t.name) then return true end
    -- no coordinates: the zone on the map at least
    if t.zones and #t.zones > 0 and self.ShowZonesOnMap then
        self:ShowZonesOnMap(t.zones, t.name)
        self:Print((L["%s is in %s (no exact position known)."]):format(t.name, t.zone or "?"))
        return true
    end
    self:Print((L["No position known for %s."]):format(t.name))
    return false
end

---------------------------------------------------------------------------
-- The tasks of the current step
---------------------------------------------------------------------------
local function Skipped(r, stepKey, taskKey)
    return r.skipped and r.skipped[stepKey] and r.skipped[stepKey][taskKey]
end

-- Gathering routes (Mining, Herbalism, Skinning): learn the profession, get the tool, gather until the skill the step ends at,
-- train at the caps (75, 150, 225). Stateless like the crafting tasks: it starts from the skill you have right now.
local GATHER_TOOLS = { mining = 2901, skinning = 7005 }          -- Mining Pick, Skinning Knife

function FG:GatherRouteTasks(r)
    local k = FG.GatherKinds[r.prof]
    if k.lock and self.LockRouteTasks then return self:LockRouteTasks(r) end      -- Lockpicking (Lockpicking.lua)
    if k.fish and self.FishRouteTasks then return self:FishRouteTasks(r) end      -- Fishing (FishingGuide.lua)
    local rank = self:GatherRank(r.prof)
    local tasks = {}
    local function Add(t) t.stepKey = r.prof; tasks[#tasks + 1] = t end
    local plan = self:GatherPlan(r.prof, rank or 1, r.to, { fitLevel = true })
    if rank and rank >= r.to then return {}, r, rank, plan end
    local first
    for _, st in ipairs(plan.steps) do
        if not st.gap then first = st break end
    end
    if not rank then
        local rk = D.training and D.training[k.name] and D.training[k.name][1]
        local tt = self:TrainTask({ learn = true, rank = 1, rankName = "Apprentice", prof = k.name, cost = rk and rk[4] or 10, minLevel = rk and rk[3] })
        tt.key = "learn:" .. r.prof
        Add(tt)
    end
    local toolId = GATHER_TOOLS[r.prof]
    if toolId and ItemCount(toolId) == 0 then
        local name = self:ItemName(toolId)
        Add({ key = "tool:" .. toolId, kind = "tool", title = L["Get a tool"], text = L["Get a "] .. name, icon = self:ItemIcon(toolId),
              detail = "From a vendor or the Auction House",
              go = function()
                  if FG.ahOpen then FG:PurchaseItem(toolId, 1) else FG:Print(L["Open the Auction House to buy a "] .. name .. L[", or buy one from a trade vendor."]) end
              end, goLabel = "Buy" })
    end
    if first and first.train then
        if first.learn then return tasks, r, rank or 0, plan end             -- (learning it is the task above)
        local tt = self:TrainTask({ rank = first.rank, rankName = first.rankName, prof = k.name, cost = first.cost, minLevel = first.minLevel })
        tt.key = "train:" .. first.rank
        Add(tt)
    elseif first and first.node then
        local n = first.node
        -- a loop of hot spots (Data_Spawns.lua): walk to one, gather around it, then on to the next, and round again
        local loopZone, pts
        local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        for _, z in ipairs(first.zones or n.zones) do
            local sp = D.nodeSpawns and D.nodeSpawns[n.name] and D.nodeSpawns[n.name][z]
            local exact = self.Farm and self.Farm.HasPoints(n.name, z)
            if exact or (sp and #sp >= 5) then
                if not pts or (here and self:MapIDForZone(z) == here) then loopZone, pts = z, sp or { 0 } end
                if here and self:MapIDForZone(z) == here then break end
            end
        end
        local loopMap = loopZone and self:MapIDForZone(loopZone)
        if pts and loopMap then
            local loopKey = r.prof .. ":" .. n.name .. ":" .. loopZone
            if r.loopKey ~= loopKey then
                r.loopKey, r.loopIdx, r.loopPts = loopKey, 1, nil
                -- The loop comes from the exact spawn points, with the ground costs, the nodes on the way that still give skill-ups, and a
                -- start next to where you arrive (the same work as the gold routes). It is made once for a step and kept, so the spots
                -- keep their order while you walk. The hot spots of Data_Spawns.lua are the fallback.
                if self.Farm and self.Farm.HasPoints(n.name, loopZone) then
                    local ok, stops = pcall(self.Farm.LevelLoop, r.prof, loopZone, n.name, rank or 1)
                    if ok and stops and #stops >= 3 then
                        if self.FarmRun and self.FarmRun.RotateStops then stops = self.FarmRun.RotateStops(loopZone, stops) end
                        local flat = { #stops }
                        for _, st in ipairs(stops) do flat[#flat + 1] = st.px; flat[#flat + 1] = st.py end
                        r.loopPts = flat
                    end
                end
            end
            if type(r.loopPts) == "table" then pts = r.loopPts end
            if not pts or #pts < 5 then pts = nil end
        end
        if pts and loopMap then
            local spots = (#pts - 1) / 2
            local idx = math.min(math.max(r.loopIdx or 1, 1), spots)
            local zname = self:ZoneName(loopZone)
            local dest = { map = loopMap, x = pts[2 * idx], y = pts[2 * idx + 1], zone = zname,
                           name = ("%s, spot %d of %d"):format(n.name, idx, spots) }
            dest.loopNext = function()
                r.loopIdx = idx % spots + 1
                FG:NavClear()
                local again = FG:RouteTasks()
                for _, t in ipairs(again or {}) do
                    if t.dest and t.dest.loopNext and FG.db and FG.db.route then
                        FG:SetWaypoint(t.dest.map, t.dest.x, t.dest.y, t.dest.name)
                        FG:NavSet(t.dest)
                        break
                    end
                end
                FG:BannerRender(true)
            end
            local lvl = n.levels and ("  (level " .. n.levels .. ")") or ""
            Add({ key = "gather:" .. n.name .. ":" .. first.s0, kind = "gather", title = L["Gather"],
                  text = (L["%s %s until skill %d"]):format(r.prof == "skinning" and "Skin" or "Gather", n.name .. lvl, first.s1),
                  icon = self:ItemIcon(n.item), dest = dest,
                  detail = ("%s, spot %d of %d  -  about %d more %ss"):format(zname, idx, spots, first.count, k.noun) })
            return tasks, r, rank or 0, plan, first
        end
        local zones = n.generic and "any zone near you" or self:ZoneList(first.zones or n.zones, 3)
        local lvl = n.levels and ("  (level " .. n.levels .. ")") or ""
        Add({ key = "gather:" .. n.name .. ":" .. first.s0, kind = "gather", title = L["Gather"],
              text = (L["%s %s until skill %d"]):format(r.prof == "skinning" and "Skin" or "Gather", n.name .. lvl, first.s1),
              icon = self:ItemIcon(n.item),
              detail = ("About %d more %ss  -  %s"):format(first.count, k.noun, zones),
              go = (not n.generic) and function() FG:ShowZonesOnMap(first.zones or n.zones, n.name) end or nil, goLabel = "Map" })
    end
    return tasks, r, rank or 0, plan, (first and first.node) and first or nil
end

function FG:RouteTasks()
    local r = self.db and self.db.route
    if not r then return nil end
    if self.IsGatherKey and self.IsGatherKey(r.prof) then return self:GatherRouteTasks(r) end
    local rank = self:LevelProfessionRank(r.prof)
    if not rank then return nil, r end
    if rank >= r.to then return {}, r, rank end
    -- the cached plan (Leveling.lua): made again only when the prices, the bags or the skill change, so a refresh is cheap
    local plan = self:LevelPlanCached(r.prof, rank, r.to, { vendor = r.vendor, drops = r.drops, ah = r.ah })
    local step
    for _, st in ipairs(plan.steps) do
        if not st.gap then step = st break end
    end
    if not step then return {}, r, rank, plan end
    local rec = step.rec
    local stepKey = rec.sid .. ":" .. step.s0
    if r.skipped then                                           -- skips only last for the step they were made in
        for k in pairs(r.skipped) do if k ~= stepKey then r.skipped[k] = nil end end
    end
    local tasks = {}
    local function Add(t)
        if not Skipped(r, stepKey, t.key) then
            t.stepKey = stepKey
            tasks[#tasks + 1] = t
        end
    end
    -- the next rank: offered from 10 points before its cap (and from the skill it needs), and the first thing to do at the cap, where
    -- the skill stops until it is trained
    for _, tr in ipairs(plan.trains or {}) do
        if not tr.learn then
            if rank >= tr.minSkill and rank >= tr.at - 10 then
                local tt = self:TrainTask(tr)
                if tt then Add(tt) end
            end
            break
        end
    end
    for _, t in ipairs(step.tools or {}) do
        local name = (t.id and self:ItemName(t.id)) or t.name or "a tool"
        Add({ key = "tool:" .. (t.id or name), kind = "tool", title = L["Get a tool"], text = L["Get "] .. name, icon = t.id and self:ItemIcon(t.id) or nil,
            detail = t.crafted and ("Make it yourself: about " .. self.FormatMoney(t.price or 0)) or (t.price and ("About " .. self.FormatMoney(t.price) .. " on the Auction House") or "Needed for this recipe"),
            go = t.id and function()
                if FG.ahOpen then FG:PurchaseItem(t.id, 1) else FG:Print(L["Open the Auction House to buy "] .. name .. ".") end
            end or nil, goLabel = "Buy" })
    end
    -- a recipe you do not know: learned before you craft it, whatever teaches it (a trainer, a vendor's pattern, a pattern that drops)
    if step.needLearn then
        local prof = ProfName(r.prof)
        local trainer = rec.src == 1 and self:TrainerFor(prof, rec.L) or nil
        if trainer then
            local dest = NPCDest(trainer.id, trainer.name)
            Add({ key = "learn:" .. rec.sid, kind = "learn", title = L["Learn a recipe"], text = L["Learn "] .. rec.name,
                detail = ("From %s%s - %s"):format(trainer.name, dest and dest.zone and (" in " .. dest.zone) or "", self.FormatMoney(step.fee)),
                dest = dest })
        elseif rec.src == 1 then
            Add({ key = "learn:" .. rec.sid, kind = "learn", title = L["Learn a recipe"], text = L["Learn "] .. rec.name,
                detail = "Learn it from your profession trainer" })
        else
            -- a pattern: where it can be had (the Auction House only when it does not bind on pickup), and a Buy button for that
            local pat = self:LevelPattern(rec)
            local pname = pat and pat.name or ("the pattern of " .. rec.name)
            local av = self:PatternAvail(pat)
            local ways = {}
            if av.auction then ways[#ways + 1] = "Auction" .. (pat.price and (" (about " .. self.FormatMoney(pat.price) .. ")") or "") end
            if av.vendor then ways[#ways + 1] = "Vendor" end
            if av.quest then ways[#ways + 1] = "Quest" end
            if av.drop then ways[#ways + 1] = "Drop" end
            -- a quest-only pattern: the step navigates to the next quest of its chain
            local quest = (not av.auction) and av.quest and self:RecipeQuest(pat) or nil
            local nextQ = quest and self:QuestNext(quest.id)
            if nextQ then
                local sp = self:QuestSpots(nextQ)[1]
                local who = nextQ.starter and nextQ.starter[3]
                local first = nextQ.id ~= quest.id and "First: " or ""
                Add({ key = "learn:" .. rec.sid, kind = "learn", title = L["Learn a recipe"], text = L["Learn "] .. rec.name,
                    detail = ("%sQuest %s (level %d)%s%s"):format(first, nextQ.name, nextQ.level or 0,
                        who and (" - " .. who) or "", sp and sp.zone and (" in " .. sp.zone) or ""),
                    dest = sp and { map = sp.mapID, x = sp.x, y = sp.y, name = who or nextQ.name, zone = sp.zone } or nil })
            else
                Add({ key = "learn:" .. rec.sid, kind = "learn", title = L["Learn a recipe"], text = L["Learn "] .. rec.name,
                    detail = #ways > 0 and ("Available from " .. table.concat(ways, ", ")) or "Where to get it is not known",
                    go = (av.auction and pat and pat.item) and function()
                        if FG.ahOpen then FG:PurchaseItem(pat.item, 1) else FG:Print((L["Open the Auction House to buy %s."]):format(pname)) end
                    end or nil, goLabel = (av.auction and pat and pat.item) and "Buy" or nil })
            end
        end
    end
    -- one task per material, so it is a plain list to work through: "Buy 196 Thick Leather", then "Buy 56 Silken Thread"
    local short, inMail = {}, {}
    for _, m in ipairs(self:LevelMaterials(plan, step)) do
        local buy = math.max(m.qty - ItemCount(m.id), 0)
        if buy > 0 then
            local price = self:ReagentPrice(m.id)
            short[#short + 1] = { id = m.id, buy = buy, total = price and price * buy or 0, price = price }
        end
        -- bought, but still in the mailbox while the bags hold too few to craft: collect it before crafting
        local mail = self.OnWayCount and self:OnWayCount(m.id) or 0
        if mail > 0 and ItemCount(m.id) - mail < m.qty then inMail[#inMail + 1] = { id = m.id, n = mail } end
    end
    table.sort(short, function(a, b) return a.total > b.total end)
    for i, m in ipairs(short) do
        local name = self:ItemName(m.id) or "?"
        local mail = self.OnWayCount and self:OnWayCount(m.id) or 0
        local detail = m.price and ("About " .. self.FormatMoney(m.total) .. "  (" .. self.FormatMoney(m.price) .. " each)") or "At the Auction House or a vendor"
        if mail > 0 then detail = detail .. "  -  " .. (L["%d already bought (in the mailbox)"]):format(mail) end
        Add({ key = "buy:" .. m.id, kind = "buy", title = (L["Buy materials  %d of %d"]):format(i, #short),
            text = (L["Buy %d %s"]):format(m.buy, name), icon = self:ItemIcon(m.id),
            detail = detail,
            go = function()
                if FG.ahOpen then FG:PurchaseItem(m.id, m.buy) else FG:Print(L["Open the Auction House to buy "] .. name .. ".") end
            end, goLabel = "Buy" })
    end
    if #inMail > 0 then
        local parts = {}
        for _, m in ipairs(inMail) do parts[#parts + 1] = m.n .. " " .. (self:ItemName(m.id) or "?") end
        Add({ key = "mail", kind = "mail", title = L["Collect your purchases"], text = L["Take them from a mailbox"],
            icon = ICON.mail, detail = table.concat(parts, ", ") })
    end
    Add({ key = "craft", kind = "craft", title = L["Craft"],
        text = (L["Craft %d %s"]):format(step.crafts, rec.name), icon = (rec.product and rec.product > 0) and self:ItemIcon(rec.product) or nil,
        detail = ("Skill %d to %d%s"):format(step.s0, step.s1, step.seconds and ("  -  about " .. FG.FormatDuration(step.seconds)) or "") })
    return tasks, r, rank, plan, step
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local function Flat(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(w, h or 20)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    b:SetBackdropColor(0.13, 0.13, 0.2, 0.95)
    b:SetBackdropBorderColor(0.4, 0.33, 0.12, 1)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("CENTER")
    b.label:SetText(text)
    b:SetScript("OnEnter", function(s)
        if s:IsEnabled() then s:SetBackdropColor(0.22, 0.2, 0.32, 1) end
        if s.tip then
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(s.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(s) s:SetBackdropColor(0.13, 0.13, 0.2, 0.95); GameTooltip:Hide() end)
    local setEnabled = b.SetEnabled
    b.SetEnabled = function(s, on)
        setEnabled(s, on)
        s.label:SetTextColor(on and 1 or 0.45, on and 0.82 or 0.45, on and 0 or 0.45)
    end
    return b
end

local function Build()
    if assistant then return assistant end
    local f = CreateFrame("Frame", "CapitalismRouteAssistant", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(500, 92)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0.035, 0.04, 0.07, 0.93)
    f:SetBackdropBorderColor(0.45, 0.37, 0.12, 0.9)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, rp, x, y = s:GetPoint()
        if FG.db then FG.db.bannerPos = { p, rp, x, y } end
    end)

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetPoint("TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", 1, 4)
    f.accent:SetWidth(4)

    -- the icon sits in a square border in the colour of the task (no mask: a mask on an icon that is cropped distorts it)
    f.ring = f:CreateTexture(nil, "BACKGROUND")
    f.ring:SetSize(50, 50)
    f.ring:SetPoint("LEFT", 14, 3)
    f.ring:SetColorTexture(1, 1, 1, 1)
    f.iconBg = f:CreateTexture(nil, "BORDER")
    f.iconBg:SetPoint("TOPLEFT", f.ring, "TOPLEFT", 2, -2)
    f.iconBg:SetPoint("BOTTOMRIGHT", f.ring, "BOTTOMRIGHT", -2, 2)
    f.iconBg:SetColorTexture(0, 0, 0, 1)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", f.ring, "TOPLEFT", 3, -3)
    f.icon:SetPoint("BOTTOMRIGHT", f.ring, "BOTTOMRIGHT", -3, 3)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", f.ring, "TOPRIGHT", 12, -1)
    f.title:SetPoint("RIGHT", f, "RIGHT", -120, 0)
    f.title:SetJustifyH("LEFT")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.text:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(false)
    f.detail = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.detail:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -3)
    f.detail:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    f.detail:SetJustifyH("LEFT")
    f.detail:SetWordWrap(false)

    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 5, 1)
    f.bar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.bar:SetHeight(3)
    f.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    f.bar:SetMinMaxValues(0, 1)

    -- step counter and the arrows to look at the other tasks
    f.next = CreateFrame("Button", nil, f)
    f.next:SetSize(18, 18)
    f.next:SetPoint("TOPRIGHT", f, "TOPRIGHT", -30, -6)
    f.next:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    f.next:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    f.next:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    f.next:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    f.next:SetScript("OnClick", function() view.index = math.min(#current.tasks, view.index + 1); FG:BannerRender(true) end)
    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.count:SetPoint("RIGHT", f.next, "LEFT", -2, 0)
    f.count:SetWidth(34)
    f.count:SetJustifyH("CENTER")
    f.prev = CreateFrame("Button", nil, f)
    f.prev:SetSize(18, 18)
    f.prev:SetPoint("RIGHT", f.count, "LEFT", -2, 0)
    f.prev:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    f.prev:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
    f.prev:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Disabled")
    f.prev:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    f.prev:SetScript("OnClick", function() view.index = math.max(1, view.index - 1); FG:BannerRender(true) end)

    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetSize(22, 22)
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    f.close:SetScript("OnClick", function() FG:RouteStop() end)
    f.close:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Stop following this route"], 1, 0.82, 0)
        GameTooltip:Show()
    end)
    f.close:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- action buttons (bottom right)
    f.skip = Flat(f, "Skip", 48, 20)
    f.skip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 9)
    f.skip.tip = L["Skip this task for now. It comes back when you reach the next step of the route."]
    f.skip:SetScript("OnClick", function()
        local t = current.tasks[view.index]
        local r = FG.db and FG.db.route
        if not (t and r) then return end
        r.skipped = r.skipped or {}
        r.skipped[t.stepKey] = r.skipped[t.stepKey] or {}
        r.skipped[t.stepKey][t.key] = true
        FG:BannerRefresh(true)
    end)
    f.window = Flat(f, "Planner", 54, 20)
    f.window:SetPoint("RIGHT", f.skip, "LEFT", -6, 0)
    f.window.tip = L["Open this route in the Professions tab."]
    f.window:SetScript("OnClick", function()
        local r = FG.db and FG.db.route
        if r and FG.OpenProfessionPlanner then FG:OpenProfessionPlanner(r.prof) end
    end)
    f.go = Flat(f, "Navigate", 70, 20)
    f.go:SetPoint("RIGHT", f.window, "LEFT", -6, 0)
    f.go:SetScript("OnClick", function() FG:AssistantGo() end)

    -- clicking the title line folds the banner to a single line
    f.fold = CreateFrame("Button", nil, f)
    f.fold:SetPoint("TOPLEFT", f.title, "TOPLEFT")
    f.fold:SetPoint("BOTTOMRIGHT", f.title, "BOTTOMRIGHT")
    f.fold:SetScript("OnClick", function() SetOpt("collapsed", not Opt("collapsed")); FG:BannerRender(true) end)
    f.fold:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Click to fold or unfold the banner"], 1, 1, 1)
        GameTooltip:Show()
    end)
    f.fold:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f:SetScript("OnEnter", function(s)
        if #current.tasks == 0 then return end
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(ProfName(current.route and current.route.prof or ""), 1, 0.82, 0)
        for i, t in ipairs(current.tasks) do
            local c = KIND_COLOR[t.kind] or { 1, 1, 1 }
            GameTooltip:AddLine((i == view.index and "> " or "   ") .. t.text, c[1], c[2], c[3])
        end
        if current.plan then
            local shown = 0
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Coming up"], 0.7, 0.7, 0.7)
            for i = 2, #current.plan.steps do
                local st = current.plan.steps[i]
                if not st.gap and shown < 4 then
                    shown = shown + 1
                    if st.train then                               -- gathering routes: a trainer step or a node, not a recipe
                        GameTooltip:AddLine((L["   %d  Train %s"]):format(st.at or st.s0, st.rankName or ""), 0.8, 0.8, 0.8)
                    elseif st.node then
                        GameTooltip:AddLine(("   %d-%d  %s  %d"):format(st.s0, st.s1, st.node.name, st.count or 0), 0.8, 0.8, 0.8)
                    elseif st.rec then
                        -- crafting routes: a rank to train on the way comes in where its cap falls
                        for _, tr in ipairs(current.plan.trains or {}) do
                            if not tr.learn and tr.at > st.s0 - 1 and tr.at < st.s1 and shown < 4 then
                                GameTooltip:AddLine((L["   %d  Train %s"]):format(tr.at, tr.rankName), 0.75, 0.6, 1)
                                shown = shown + 1
                            end
                        end
                        GameTooltip:AddLine(("   %d-%d  %s  x%d"):format(st.s0, st.s1, st.rec.name, st.crafts), 0.8, 0.8, 0.8)
                    end
                end
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Drag to move. Right-click for options."], 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnMouseUp", function(s, button)
        if button == "RightButton" and MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(s, function(_, root)
                root:CreateCheckbox("Show the GPS arrow", function() return Opt("arrow") end, function() SetOpt("arrow", not Opt("arrow")); FG:NavChanged() end)
                root:CreateCheckbox("Fold the banner", function() return Opt("collapsed") end, function() SetOpt("collapsed", not Opt("collapsed")); FG:BannerRender(true) end)
                root:CreateButton("Reset position", function()
                    FG.db.bannerPos = nil
                    s:ClearAllPoints()
                    s:SetPoint("TOP", UIParent, "TOP", 0, -110)
                end)
                root:CreateButton("Stop the route", function() FG:RouteStop() end)
            end)
        end
    end)
    f:Hide()

    -- the GPS arrow panel, above the banner
    -- (its own frame: it also shows when you only look for an NPC with "Show Location", with no route running)
    local n = CreateFrame("Frame", "CapitalismNavPanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    n:SetSize(430, 66)
    n:SetFrameStrata("MEDIUM")
    n:SetPoint("TOP", UIParent, "TOP", 0, -110)
    n:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    n:SetBackdropColor(0.035, 0.04, 0.07, 0.93)
    n:SetBackdropBorderColor(0.45, 0.37, 0.12, 0.9)
    n.arrow = n:CreateTexture(nil, "ARTWORK")
    n.arrow:SetSize(36, 36)
    n.arrow:SetPoint("LEFT", 12, 0)
    n.arrow:SetVertexColor(FG.ARROW_COLOR[1], FG.ARROW_COLOR[2], FG.ARROW_COLOR[3])
    n.arrow:SetTexture("Interface\\AddOns\\Capitalism\\Modern\\arrow_v4.tga")       -- an emerald arrowhead with a thin light outline (colours are in the image)
    n.name = n:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    n.name:SetPoint("TOPLEFT", n, "TOPLEFT", 58, -13)       -- the three text lines sit centred on the same line as the arrow
    n.name:SetPoint("RIGHT", n, "RIGHT", -30, 0)
    n.name:SetJustifyH("LEFT")
    n.name:SetWordWrap(false)
    n.info = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    n.info:SetPoint("TOPLEFT", n.name, "BOTTOMLEFT", 0, -3)
    n.info:SetPoint("RIGHT", n, "RIGHT", -8, 0)
    n.info:SetJustifyH("LEFT")
    n.info:SetWordWrap(false)
    n.then_ = n:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    n.then_:SetPoint("TOPLEFT", n.info, "BOTTOMLEFT", 0, -2)
    n.then_:SetPoint("RIGHT", n, "RIGHT", -8, 0)
    n.then_:SetJustifyH("LEFT")
    n.then_:SetWordWrap(false)
    n.stop = CreateFrame("Button", nil, n, "UIPanelCloseButton")
    n.stop:SetSize(20, 20)
    n.stop:SetPoint("TOPRIGHT", n, "TOPRIGHT", 3, 3)
    n.stop:SetScript("OnClick", function() FG:NavUserStop() end)
    n:Hide()
    f.nav = n

    local acc = 0
    n:SetScript("OnUpdate", function(s, dt)
        local nv = FG.Nav
        if nv.ae then FG.ArrowStep(n.arrow, nv.ae, nv.as, dt) end             -- every frame, so the arrow turns smoothly
        acc = acc + dt
        if acc < 0.05 then return end
        acc = 0
        FG:NavUpdate()
    end)

    assistant = f
    return f
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
function FG:BannerRender(keepIndex)
    local f = Build()
    local tasks, r, rank, plan, step = self:RouteTasks()
    if not r then f:Hide() return end
    current = { tasks = tasks or {}, route = r, rank = rank, plan = plan, step = step }
    local prof = ProfName(r.prof)
    local folded = Opt("collapsed")
    f:SetHeight(folded and 34 or 92)
    f.icon:SetShown(not folded)
    f.ring:SetShown(not folded)
    f.iconBg:SetShown(not folded)
    f.detail:SetShown(not folded)
    f.bar:SetShown(not folded)
    f.go:SetShown(not folded); f.window:SetShown(not folded); f.skip:SetShown(not folded)

    local function Plain(color, title, text, icon)
        f.accent:SetColorTexture(color[1], color[2], color[3], 1)
        f.ring:SetVertexColor(color[1], color[2], color[3])
        f.title:SetText(title)
        f.text:SetText(text)
        f.detail:SetText("")
        if icon then f.icon:SetTexture(icon) end
        f.go:Hide(); f.skip:Hide(); f.prev:Hide(); f.next:Hide(); f.count:SetText("")
        f.bar:SetValue(0)
    end
    if not tasks then
        Plain({ 1, 0.5, 0.25 }, prof, "|cffff8040This character does not have " .. prof .. ".|r", ICON.craft)
        f:Show()
        return
    end
    if #tasks == 0 then
        local done = rank and rank >= r.to
        Plain({ 0.35, 0.9, 0.45 }, ("%s  %d / %d"):format(prof, rank or 0, r.to),
            done and "|cff40e040Route finished. Nice work!|r" or "|cffffd100Nothing left to do for this step.|r", ICON.craft)
        f.bar:SetValue(done and 1 or 0)
        f.bar:SetStatusBarColor(0.35, 0.9, 0.45)
        f:Show()
        return
    end
    if not keepIndex then view.index = 1 end
    view.index = math.min(math.max(view.index, 1), #tasks)
    local t = tasks[view.index]
    -- Starting the route, or coming to a new task, starts the navigation to it. The player can close the navigation (the X of the
    -- arrow panel, or "Stop"): then it stays closed for that task and the route goes on by hand.
    if t.dest and Opt("autoNav") and view.autoKey ~= t.key and r.navStopped ~= t.key then
        view.autoKey = t.key
        if not (self.Nav.dest and self.Nav.dest.name == t.dest.name) then
            self:SetWaypoint(t.dest.map, t.dest.x, t.dest.y, t.dest.name)
            self:NavSet(t.dest)
        end
    end
    local col = KIND_COLOR[t.kind] or { 1, 0.82, 0.25 }
    f.accent:SetColorTexture(col[1], col[2], col[3], 1)
    f.ring:SetVertexColor(col[1], col[2], col[3])
    f.icon:SetTexture(t.icon or ICON[t.kind] or ICON.craft)
    f.title:SetText((L["%s  %d to %d   |cff8a8a8a%s|r"]):format(prof, rank or 0, r.to, folded and "(folded)" or t.title))
    f.text:SetText(t.text)
    f.detail:SetText(t.detail or "")
    f.count:SetText(("%d/%d"):format(view.index, #tasks))
    f.prev:SetShown(#tasks > 1); f.next:SetShown(#tasks > 1)
    f.prev:SetEnabled(view.index > 1); f.next:SetEnabled(view.index < #tasks)
    f.skip:SetShown(not folded and #tasks > 0)
    -- the main action of the task
    local label
    if t.dest then label = (FG.Nav.dest and FG.Nav.dest.name == t.dest.name) and "Stop" or "Navigate"
    elseif t.go then label = t.goLabel or "Go" end
    f.go:SetShown(label ~= nil and not folded)
    if label then f.go.label:SetText(label); f.go:SetEnabled(true) end
    if step and step.s1 > step.s0 and rank then
        f.bar:SetValue(math.min(1, math.max(0, (rank - step.s0) / (step.s1 - step.s0))))
        f.bar:SetStatusBarColor(col[1], col[2], col[3])
    else
        f.bar:SetValue(0)
    end
    f:Show()
    if self.NavChanged then self:NavChanged() end
end

-- the player closes the navigation: it stays closed for the current task
function FG:NavUserStop()
    local t = current.tasks and current.tasks[view.index]
    if t and self.db and self.db.route then self.db.route.navStopped = t.key end
    self:NavClear()
    if self.db and self.db.route then self:BannerRender(true) end
end

-- the main button of the current task: navigate to an NPC, or run the task's own action
function FG:AssistantGo()
    local t = current.tasks[view.index]
    if not t then return end
    if t.dest then
        if self.Nav.dest and self.Nav.dest.name == t.dest.name then
            self:NavUserStop()
        else
            if self.db.route and self.db.route.navStopped == t.key then self.db.route.navStopped = nil end
            self:SetWaypoint(t.dest.map, t.dest.x, t.dest.y, t.dest.name)
            self:NavSet(t.dest)
            self:Print((L["Heading for %s%s."]):format(t.dest.name, t.dest.zone and (" in " .. t.dest.zone) or ""))
        end
        self:BannerRender(true)
    elseif t.go then
        t.go()
    end
end

-- the GPS panel: arrow, instruction, distance and time. The travel plan (Routes.lua) is made again every second from where you
-- are: walk, a boat or zeppelin between docks, or a flight; the arrow points at the start of the current leg.
local KIND_TEXT_COLOR = { walk = "|cffffffff", ship = "|cff66ccff", zeppelin = "|cff66ccff", ferry = "|cff66ccff", fly = "|cff66ccff" }

-- Flights. Taking a flight is the step "Fly from A to B": when the player takes it (the game says so through TakeTaxiNode, and
-- UnitOnTaxi turns true) the step counts as done, the panel says where the flight goes, and the plan is not made again while in the
-- air - from up there the nearest flight point is not where the route goes, and the old plan would point back at the start. When the
-- player lands, the plan is made from the new position and the route goes on with the next step.
local takenNode
if hooksecurefunc and TakeTaxiNode then
    pcall(hooksecurefunc, "TakeTaxiNode", function(index)
        local name = TaxiNodeName and TaxiNodeName(index)
        if (not name or name == "") and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then       -- the newer flight map: find the node by its slot
            local maps = { 1414, 1415 }
            local pm = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
            if pm then maps[#maps + 1] = pm end
            for _, m in ipairs(maps) do
                local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, m)
                for _, node in ipairs(ok and nodes or {}) do
                    if node.slotIndex == index and node.name then name = node.name end
                end
                if name then break end
            end
        end
        takenNode = name and name:gsub(",.*$", "") or nil
    end)
end

local function OnTaxi() return UnitOnTaxi and UnitOnTaxi("player") end

local boardEv = CreateFrame("Frame")
for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do pcall(boardEv.RegisterEvent, boardEv, name) end
boardEv:SetScript("OnEvent", function()
    local nav = FG.Nav
    if nav and nav.flying and nav.flying.boat then
        nav.flying, nav.planAt = nil, nil
        if FG.NavChanged then C_Timer.After(1, function() FG:NavChanged() end) end        -- the next step, planned from the new area
    end
end)

function FG:NavUpdate()
    local f = assistant
    if not (f and f.nav:IsShown()) then return end
    local n = f.nav
    local nav = self.Nav
    local dest = nav.dest
    if not dest then return end
    local now = GetTime()
    -- Riding: a flight (the game says so), or a boat, airship or ferry. Those take you through a loading screen into an area far away, so
    -- once the player is at the boat the step is done ("boarded"), and the route goes on when the game has loaded the new area (see the
    -- events below). A flight ends when the game says you are no longer on a taxi.
    local riding = OnTaxi()
    if not riding and nav.flying and nav.flying.boat then
        if now < nav.flying.boatUntil then riding = true else nav.flying = nil end
    end
    if riding then
        if not nav.flying then
            local leg = nav.legs and nav.legs[1]
            nav.flying = { kind = OnTaxi() and "fly" or ((leg and leg.kind ~= "walk") and leg.kind or "ride"), to = (OnTaxi() and takenNode) or (leg and leg.toLabel) or "the next stop",
                           next = nav.legs and nav.legs[2] }
        end
        local verb = ({ ship = "Sailing to ", ferry = "Crossing to ", zeppelin = "Riding the zeppelin to ", ride = "Travelling to " })[nav.flying.kind] or "Flying to "
        nav.ae = nil
        n.arrow:SetVertexColor(1, 1, 1)
        n.name:SetText("|cff66ccff" .. verb .. nav.flying.to .. "|r")
        n.info:SetText(L["Sit back: the route goes on when you arrive."])
        n.then_:SetText(nav.flying.next and (L["|cff8a8a8aThen: "] .. nav.flying.next.text .. "|r") or (L["|cff8a8a8aThen: "] .. dest.name .. "|r"))
        return
    elseif nav.flying then
        nav.flying, takenNode, nav.rideUntil = nil, nil, nil
        nav.planAt = nil                                    -- arrived: plan again from here
    end
    if nav.planDest ~= dest or not nav.planAt or now - nav.planAt > 1 then
        nav.planDest, nav.planAt = dest, now
        local ok, legs, total = pcall(self.PlanTravel, self, dest)
        nav.legs, nav.total = (ok and legs) or nil, (ok and total) or nil
    end
    local leg = nav.legs and nav.legs[1]
    local zone = dest.zone and ("  |cff9a9a9a" .. dest.zone .. "|r") or ""
    if not leg then
        -- no plan (a missing map in this client, or no way across): point straight at the destination, or say which way to travel
        local east, south = self:NavRelative(dest)
        n.then_:SetText("")
        if not east then
            nav.ae = nil
            n.arrow:SetVertexColor(0.6, 0.6, 0.6)
            n.arrow:SetRotation(0)
            n.name:SetText(dest.name .. zone)
            if south == "continent" then
                local cont, route = self:NavTravelHint(dest.map)
                n.info:SetText(L["|cffffd100Travel to "] .. (cont or L["that continent"]) .. L[" first.|r "] .. (route or ""))
            elseif south == "here" then
                n.info:SetText(L["No position here (an instance?)"])
            else
                n.info:SetText(L["The map position is not available."])
            end
            return
        end
        leg = { kind = "walk", target = { kind = "dest", label = dest.name }, text = L["Walk to "] .. dest.name, direct = { east, south } }
    end
    -- where the current leg starts, relative to you
    local east, south
    if leg.direct then
        east, south = leg.direct[1], leg.direct[2]
    else
        local pmap = C_Map.GetBestMapForUnit("player")
        local ppos = pmap and C_Map.GetPlayerMapPosition(pmap, "player")
        if ppos then
            local px, py = FG.Plain(ppos:GetXY())
            local pc, pex, psy
            if px and py then pc, pex, psy = self:NavPoint(pmap, px, py) end
            if pc == leg.target.cont then east, south = leg.target.ex - pex, leg.target.sy - psy end
        end
    end
    local color = KIND_TEXT_COLOR[leg.kind] or "|cffffffff"
    n.name:SetText(color .. leg.text .. "|r")
    local yards = east and math.sqrt(east * east + south * south)
    -- at the boat or airship: the step is done
    if (leg.kind == "ship" or leg.kind == "zeppelin" or leg.kind == "ferry") and yards and yards < 30 and not nav.flying then
        nav.flying = { kind = leg.kind, to = leg.toLabel or "the other side", next = nav.legs and nav.legs[2], boat = true, boatUntil = now + 420 }
        f.nav:Hide()                                         -- the step disappears; the next one comes with the new area
        return
    end
    -- a stop of a gathering loop: close enough, on to the next one
    if dest.loopNext and leg.kind == "walk" and leg.target.kind == "dest" and yards and yards < 30 then
        dest.loopNext()
        return
    end
    local total = nav.total and (" |cff9a9a9a(total about " .. self.NavDuration(nav.total) .. ")|r") or ""
    local where
    if leg.kind == "fly" then where = "the flight master " .. (leg.target.master or "")
    elseif leg.kind == "zeppelin" then where = "the tower"
    elseif leg.kind == "ship" or leg.kind == "ferry" then where = "the dock" end
    if leg.kind == "walk" then
        if leg.target.kind == "dest" and yards and yards < 10 then
            nav.ae = nil
            n.arrow:SetVertexColor(1, 1, 1)
            n.info:SetText(L["|cff40e040You have arrived.|r"])
            n.then_:SetText("")
            -- the route ends by itself a moment after you arrive (so the message can be read)
            nav.arrivedAt = nav.arrivedAt or now
            if now - nav.arrivedAt >= 3 then
                self:NavClear()
                if self.db and self.db.route then self:BannerRefresh() end
            end
            return
        end
        nav.arrivedAt = nil
        n.info:SetText(yards and (L["%d yards  -  about %s%s"]):format(math.floor(yards + 0.5), self.NavDuration(self.NavSeconds(yards)), total) or "")
    elseif yards and yards < 40 then
        n.info:SetText((L["|cff40e040You are at %s.|r  About %s%s"]):format(where, self.NavDuration(leg.secs), total))
    else
        n.info:SetText((L["To %s%s%s"]):format(where, yards and (("  -  %d yards"):format(math.floor(yards + 0.5))) or "", total))
    end
    local nextLeg = nav.legs and nav.legs[2]
    n.then_:SetText(nextLeg and (L["|cff8a8a8aThen: "] .. nextLeg.text .. "|r") or "")
    -- the arrow, and the game's waypoint on the start of this leg
    local facing = GetPlayerFacing and FG.Plain(GetPlayerFacing())
    local ae, as = east, south
    -- (the arrow points straight at the start of the leg: the player finds the way round the ground)
    if east and (not yards or yards >= 10) then
        nav.ae, nav.as = ae, as
        n.arrow:SetVertexColor(FG.ARROW_COLOR[1], FG.ARROW_COLOR[2], FG.ARROW_COLOR[3])
    else
        nav.ae = nil
    end
    local t = leg.target
    if t and t.map and t.x and nav.wpKey ~= (t.map .. ":" .. t.x .. ":" .. t.y) then
        nav.wpKey = t.map .. ":" .. t.x .. ":" .. t.y
        self:SetWaypoint(t.map, t.x, t.y, leg.text)
    end
end

-- the arrow panel is shown while there is a destination (and the option is on)
function FG:NavChanged()
    local boarded = self.Nav.flying and self.Nav.flying.boat
    local want = Opt("arrow") and self.Nav.dest ~= nil and not boarded     -- on a boat the step is gone until the next area has loaded
    local f = want and Build() or assistant
    if not f then return end
    local n = f.nav
    if want then
        n:ClearAllPoints()
        if f:IsShown() then n:SetPoint("BOTTOM", f, "TOP", 0, 6) else n:SetPoint("TOP", UIParent, "TOP", 0, -110) end
    end
    n:SetShown(want)
    if want then self:NavUpdate() end
end

local pending
function FG:BannerRefresh(now)
    if not (self.db and self.db.route) then return end
    if now then
        pending = false
        local ok, err = pcall(FG.BannerRender, FG, false)
        if not ok then FG.db.routeError = tostring(err) end
        return
    end
    if pending then return end
    pending = true
    C_Timer.After(0.8, function()
        pending = false
        if FG.db and FG.db.route then
            local ok, err = pcall(FG.BannerRender, FG, true)
            if not ok then FG.db.routeError = tostring(err) end
        end
    end)
end

---------------------------------------------------------------------------
-- Starting and stopping
---------------------------------------------------------------------------
function FG:RouteStart(prof, to, opts, silent)
    opts = opts or {}
    self.db.route = { prof = prof, to = math.min(300, to or 300), vendor = opts.vendor, drops = opts.drops, ah = opts.ah, skipped = opts.skipped }
    view.index = 1
    view.autoKey = nil
    local f = Build()
    f:ClearAllPoints()
    if self.db.bannerPos then
        local p = self.db.bannerPos
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -110)
    end
    self:BannerRender(false)
    if not silent then self:Print(L["Following the route: the banner at the top of the screen shows what to do next."]) end
end

function FG:RouteStop()
    if self.db then self.db.route = nil end
    self:NavClear()
    if assistant then assistant:Hide() end
end

function FG:RouteActive(prof)
    local r = self.db and self.db.route
    return r and (prof == nil or r.prof == prof) and true or false
end

-- (FG:OpenProfessionPlanner, which opens the planner on the profession of the route, is in Modern/Professions.lua)

local ev = CreateFrame("Frame")
for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_SHOW",
                        "AUCTION_HOUSE_CLOSED", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(ev.RegisterEvent, ev, name)
end
ev:SetScript("OnEvent", function(_, event)
    if not (FG.db and FG.db.route) then return end
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(3, function() if FG.db.route then FG:RouteStart(FG.db.route.prof, FG.db.route.to, FG.db.route, true) end end)
        return
    end
    FG:BannerRefresh()
end)
