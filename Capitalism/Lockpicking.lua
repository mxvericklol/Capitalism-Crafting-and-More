-- Capitalism!: Lockpicking (Rogues): a leveling route like the gathering ones, on the Professions page under GATHERING, with the same
-- route banner and arrow. Built from two Forever guides (wow-professions.com, mobalytics.gg Rogue's Diary) and Wowhead's Forever object
-- data: where each kind of lock spawns (Data_Lockpicking.lua) and the skill its lock needed before Forever.
--
-- How it works: Pick Lock is learned from a Rogue trainer at level 16 and needs Thieves' Tools. A pick can raise the skill by a point;
-- the skill can never be more than 5 x your level (level 20: 100, level 60: 300). Forever changed the locks ("requires skill 1"), but the
-- guides agree that the skill-ups still follow the old lock skill: every pick gives a point for a while above it, then fewer, then none.
-- The numbers below (full, gray) are those guides' findings, not Blizzard's formula.
local ADDON, FG = ...
local L = FG.L
local D = FG.Data

local KIND = { name = "Lockpicking", noun = "lock", lock = true, icon = "Interface\\Icons\\Spell_Nature_MoonKey", skill = "Lockpicking" }
FG.GatherKinds.lockpicking = KIND
FG.LOCK_TOOL = 5060                 -- Thieves' Tools
FG.LOCK_LEARN_LEVEL = 16

-- the kinds of lock, by the skill they need
--   req: from this skill on, a pick can give a point; full: below it every pick gives one; gray: from it on, none
--   level: a comfortable character level for the place; faction: whose place it is (only a preference: either can go, except into the
--   other faction's home zones); zones: in order of preference; where: the place, as the guides call it
local LOCKS = {
    { name = "Practice Lockbox", req = 1, full = 70, gray = 110, level = 16, faction = "A", zones = { 44 }, icon = "INV_Box_02",
      where = "Alther's Mill, Redridge Mountains",
      note = L["Alliance: the level 16 Rogue quest Redridge Rendezvous leads to Alther's Mill, which gives Thieves' Tools. Lucius's Lockbox for that quest needs skill 25. The boxes respawn in seconds."] },
    { name = "Buccaneer's Strongbox", req = 1, full = 70, gray = 110, level = 16, faction = "H", zones = { 17 }, icon = "INV_Box_01",
      where = "the pirate ship south of Ratchet, below deck",
      note = L["Horde: the level 16 Rogue quest Wrenix of Ratchet. Do not open the chest at the bottom of the ship at a low level: it spawns a mob that kills low characters."] },
    { name = "Waterlogged Footlocker (lock 70)", req = 70, full = 110, gray = 155, level = 20, zones = { 331, 44 }, icon = "INV_Box_03",
      where = "Zoram Strand, Ashenvale (on the shore); Lake Everstill, Redridge",
      note = L["On land along the coast. Busy with other Rogues at times: Lake Everstill (Redridge) has the same boxes."] },
    { name = "Battered Footlocker (lock 70)", req = 70, full = 110, gray = 155, level = 22, zones = { 11, 406, 267 }, icon = "INV_Box_01",
      where = "Bluegill Marsh, Wetlands; Windshear Crag, Stonetalon; Hillsbrad",
      note = L["Around the murloc camps and in the water."] },
    { name = "Waterlogged Footlocker (lock 110)", req = 110, full = 150, gray = 195, level = 22, zones = { 331 }, icon = "INV_Box_03",
      where = "Zoram Strand, Ashenvale (in the water)",
      note = L["The ones in the water off the shore."] },
    { name = "Battered Footlocker (lock 110)", req = 110, full = 150, gray = 195, level = 24, zones = { 11, 406, 267 }, icon = "INV_Box_01",
      where = "Bluegill Marsh, Wetlands; Windshear Crag, Stonetalon; Hillsbrad",
      note = L["Around the murloc camps of Bluegill Marsh, and around the mine of Windshear Crag."] },
    { name = "Battered Footlocker (lock 150)", req = 150, full = 190, gray = 235, level = 35, zones = { 3 }, icon = "INV_Box_01",
      where = "Angor Fortress, Badlands (upstairs)",
      note = L["Picking the pockets here is not worth it: their boxes are too low for skill-ups."] },
    { name = "Dented Footlocker (lock 175)", req = 175, full = 215, gray = 255, level = 37, zones = { 3 }, icon = "INV_Box_04",
      where = "Angor Fortress, Badlands (downstairs)",
      note = L["A point with every pick to 215."] },
    { name = "Dented Footlocker (lock 200)", req = 200, full = 220, gray = 250, level = 45, zones = { 51 }, icon = "INV_Box_04",
      where = "The Slag Pit, Searing Gorge (the lower part)",
      note = L["Pick these until they stop giving points, then stay in the upper part."] },
    { name = "Dented Footlocker (lock 225)", req = 225, full = 290, gray = 335, level = 45, zones = { 51, 440 }, icon = "INV_Box_04",
      where = "The Slag Pit, Searing Gorge (the upper part); Lost Rigger Cove, Tanaris",
      note = L["These go all the way to 300; from 290 they turn green and the last points come slower. Crowded? Lost Rigger Cove in Tanaris has the same boxes."] },
    { name = "Scarlet Footlocker (lock 250)", req = 250, full = 300, gray = 345, level = 56, zones = { 139 }, icon = "INV_Box_02", alt = true,
      where = "Tyr's Hand, Eastern Plaguelands",
      note = L["Around the camps and inside the buildings: a dangerous place, for level 56 and up."] },
}
FG.LocalizeLater(LOCKS, { note = true })
FG.LOCKS = LOCKS
local BY_NAME = {}
for _, l in ipairs(LOCKS) do
    BY_NAME[l.name] = l
    l.iconPath = "Interface\\Icons\\" .. l.icon
    l.levels = tostring(l.level) .. "+"
end
-- the spots: kept with the gathering hot spots so the route banner and the map find them the same way. The gathering ones arrive later
-- with the route data (Capitalism_Routes replaces D.nodeSpawns): the spots go in again then.
local function KeepSpots()
    for _, l in ipairs(LOCKS) do
        local spots = D.lockSpots and D.lockSpots[l.name]
        if spots then
            D.nodeSpawns = D.nodeSpawns or {}
            D.nodeSpawns[l.name] = spots
        end
    end
end
KeepSpots()
FG.OnRouteData(KeepSpots)

-- the chance that a pick at skill s gives a point
function FG.LockChance(l, s)
    if s < l.req or s >= l.gray then return 0 end
    if s < l.full then return 1 end
    return (l.gray - s) / (l.gray - l.full)
end

function FG.LockColor(l, s)
    local ch = FG.LockChance(l, s)
    if ch >= 1 then return "orange" elseif ch >= 0.5 then return "yellow" elseif ch > 0 then return "green" end
    return "gray"
end

function FG:IsRogue()
    if self.testClass then return self.testClass == "ROGUE" end
    if not UnitClass then return false end
    local _, class = UnitClass("player")
    return class == "ROGUE"
end

-- the skill and its cap (5 x level), from the skill lines; nil when Pick Lock is not learned (or the skill list hides it in a closed group)
function FG:LockRank()
    if not (GetNumSkillLines and GetSkillLineInfo) then return nil end
    local ok, n = pcall(GetNumSkillLines)
    if not ok or not n then return nil end
    for i = 1, n do
        local ok2, name, header, _, rank, _, _, maxRank = pcall(GetSkillLineInfo, i)
        if ok2 and not header and name == KIND.skill then return rank or 0, maxRank or 0 end
    end
    return nil
end

-- the highest skill your level allows
function FG.LockCap(level) return (level or 1) * 5 end

---------------------------------------------------------------------------
-- The plan: skill `from` to `to`, in the shape of FG:GatherPlan (Leveling.lua), so the Professions page and the banner draw it the same way
---------------------------------------------------------------------------
local MIN_SPAN = 12          -- a shorter step is not worth the trip: the step before or after takes its points

function FG:LockPlan(from, to, opts)
    opts = opts or {}
    from = math.max(1, math.floor(from or 1))
    to = math.min(300, math.floor(to or 300))
    local rank = self:LockRank()
    local f = self:EffectiveFaction()
    local mine = f and ((f == 1) and "A" or "H") or nil
    local owner = FG.ZoneFactionTable or {}
    local usable = {}
    for _, l in ipairs(LOCKS) do
        local zs = FG.GatherUsableZones and FG.GatherUsableZones(self, l.zones) or l.zones
        if #zs > 0 then usable[l] = zs end
    end

    local steps = {}
    if (not rank or opts.scratch) and from <= 1 then
        steps[1] = { train = true, learn = true, rank = 1, rankName = "Pick Lock", cost = 0, minSkill = 1, minLevel = FG.LOCK_LEARN_LEVEL,
                     at = 1, s0 = 1, s1 = 1, lock = true }
    end

    local function Has(l, z)
        for _, z2 in ipairs(usable[l] or {}) do if z2 == z then return true end end
        return false
    end
    -- lower is better: the higher lock (it lasts longer), your faction's place, where you already are, the alternatives last
    local function Score(l, here)
        local sc = -l.req
        if mine and l.faction and l.faction ~= mine then sc = sc + 1000 end
        if l.alt then sc = sc + 500 end
        if here and Has(l, here) then sc = sc - 100 end
        if mine then
            for _, z in ipairs(usable[l]) do if owner[z] == mine then sc = sc - 10 break end end
        end
        return sc
    end
    -- the zones of a step: where the step before was first, then your faction's zones, then the lock's own order
    local function Zones(l, here)
        local out, seen = {}, {}
        if here and Has(l, here) then out[1] = here; seen[here] = true end
        for pass = 1, 2 do
            for _, z in ipairs(usable[l]) do
                local own = mine and owner[z] == mine
                if not seen[z] and ((pass == 1) == (own and true or false)) then out[#out + 1] = z; seen[z] = true end
            end
        end
        return out
    end

    local cur
    for s = from, to - 1 do
        local here = cur and cur.zones[1]
        local pick
        if cur and FG.LockChance(cur.node, s) >= 1 then
            pick = cur.node
            -- a better lock in the same place (downstairs in Angor Fortress, the upper Slag Pit): go on to it
            for _, l in ipairs(LOCKS) do
                if usable[l] and l.req > pick.req and FG.LockChance(l, s) >= 1 and Has(l, here) and not l.alt then pick = l end
            end
        else
            local best, bestKey
            for _, l in ipairs(LOCKS) do
                local ch = usable[l] and FG.LockChance(l, s) or 0
                if ch > 0 then
                    local key = (ch >= 1 and 0 or 10000 * (1 - ch)) + Score(l, here)
                    if not best or key < bestKey then best, bestKey = l, key end
                end
            end
            pick = best
        end
        if pick then
            if cur and cur.node == pick then
                cur.s1 = s + 1
            else
                cur = { node = pick, s0 = s, s1 = s + 1, zones = Zones(pick, here), lock = true }
                steps[#steps + 1] = cur
            end
        else
            cur = nil
            local last = steps[#steps]
            if last and last.gap then last.s1 = s + 1 else steps[#steps + 1] = { gap = true, s0 = s, s1 = s + 1 } end
        end
    end

    -- short steps go to a neighbour that can still give points on those skills
    local function Covers(l, s0, s1)
        for s = s0, s1 - 1 do if FG.LockChance(l, s) <= 0 then return false end end
        return true
    end
    local merged = true
    while merged do
        merged = false
        for i, st in ipairs(steps) do
            if st.node and #steps > 1 and (st.s1 - st.s0) < MIN_SPAN then
                local prev, nxt = steps[i - 1], steps[i + 1]
                if prev and prev.node and Covers(prev.node, st.s0, st.s1) then
                    prev.s1 = st.s1; table.remove(steps, i); merged = true; break
                elseif nxt and nxt.node and Covers(nxt.node, st.s0, st.s1) then
                    nxt.s0 = st.s0; table.remove(steps, i); merged = true; break
                end
            end
        end
    end

    local total = 0
    for _, st in ipairs(steps) do
        if st.node then
            local exp = 0
            for s = st.s0, st.s1 - 1 do exp = exp + 1 / math.max(FG.LockChance(st.node, s), 0.01) end
            st.expected = exp
            st.count = math.ceil(exp - 1e-9)
            st.color0, st.color1 = FG.LockColor(st.node, st.s0), FG.LockColor(st.node, st.s1 - 1)
            st.chance0, st.chance1 = FG.LockChance(st.node, st.s0), FG.LockChance(st.node, st.s1 - 1)
            st.ore = 0
            -- the character level the step needs: the place's, and the one whose cap (5 x level) lets the skill reach the end of the step
            st.needLevel = math.max(st.node.level, math.ceil(st.s1 / 5))
            total = total + st.count
        end
    end
    return { steps = steps, from = from, to = to, nodes = total, value = 0, fees = 0, kind = "lockpicking", lock = true,
             needLevel = math.ceil(to / 5) }
end

---------------------------------------------------------------------------
-- The route banner (Banner.lua): learn Pick Lock, get Thieves' Tools, then the spots of the step's boxes one after another with the
-- arrow (the next spot once you are there), and "reach level N" when the skill is at the cap of your level
---------------------------------------------------------------------------
local function ItemCount(id)
    if FG.OwnedCount then return FG:OwnedCount(id) end          -- (bags, bank and Auction House purchases still in the mailbox)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, id, true)
        if ok and n then return n end
    end
    return 0
end

function FG:LockRouteTasks(r)
    local rank = self:LockRank()
    local tasks = {}
    local function Add(t) t.stepKey = r.prof; tasks[#tasks + 1] = t end
    local plan = self:LockPlan(rank or 1, r.to)
    if rank and rank >= r.to then return {}, r, rank, plan end
    local level = UnitLevel and UnitLevel("player") or 1
    if not rank then
        Add({ key = "learn:lockpicking", kind = "learn", title = L["Learn Pick Lock"],
              text = self:IsRogue() and L["Learn Pick Lock at a Rogue trainer"] or L["Only Rogues can pick locks"],
              detail = level < FG.LOCK_LEARN_LEVEL and ("Needs level %d"):format(FG.LOCK_LEARN_LEVEL)
                  or "Your class trainer; the level 16 Rogue quest gives free skill-ups and Thieves' Tools" })
        return tasks, r, 0, plan
    end
    if ItemCount(FG.LOCK_TOOL) == 0 then
        local name = self:ItemName(FG.LOCK_TOOL)
        if not name or name:find("^Item #") then name = "Thieves' Tools" end           -- (before the game has loaded the item)
        Add({ key = "tool:" .. FG.LOCK_TOOL, kind = "tool", title = L["Get a tool"], text = L["Get "] .. name, icon = self:ItemIcon(FG.LOCK_TOOL),
              detail = "From a poison vendor or the Auction House",
              go = function()
                  if FG.ahOpen then FG:PurchaseItem(FG.LOCK_TOOL, 1) else FG:Print(L["Buy "] .. name .. L[" from a poison vendor or the Auction House."]) end
              end, goLabel = "Buy" })
    end
    if rank >= FG.LockCap(level) then
        Add({ key = "cap:" .. rank, kind = "tool", title = L["Level up"], icon = KIND.icon,
              text = (L["Reach level %d to pick past %d"]):format(level + 1, rank),
              detail = ("The skill can be at most 5 x your level: %d at level %d"):format(FG.LockCap(level), level) })
        return tasks, r, rank, plan
    end
    local first
    for _, st in ipairs(plan.steps) do
        if st.node then first = st break end
    end
    if not first then return tasks, r, rank, plan end
    local n = first.node
    -- the zone of the loop: the one you are in if the step has it, else the step's first
    local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local loopZone
    for _, z in ipairs(first.zones) do
        if not loopZone then loopZone = z end
        if here and self:MapIDForZone(z) == here then loopZone = z break end
    end
    local pts = loopZone and D.nodeSpawns[n.name] and D.nodeSpawns[n.name][loopZone]
    local loopMap = loopZone and self:MapIDForZone(loopZone)
    local text = ("Pick %s until skill %d"):format(n.name, math.min(first.s1, FG.LockCap(level)))
    if pts and #pts >= 3 and loopMap then
        local loopKey = n.name .. ":" .. loopZone
        if r.loopKey ~= loopKey then r.loopKey, r.loopIdx = loopKey, 1 end
        local spots = (#pts - 1) / 2
        local idx = math.min(math.max(r.loopIdx or 1, 1), spots)
        local zname = self:ZoneName(loopZone)
        local dest = { map = loopMap, x = pts[2 * idx], y = pts[2 * idx + 1], zone = zname,
                       name = spots > 1 and ("%s, spot %d of %d"):format(n.name, idx, spots) or n.name }
        if spots > 1 then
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
        end
        Add({ key = "gather:" .. n.name .. ":" .. first.s0, kind = "gather", title = L["Pick locks"], text = text, icon = n.iconPath, dest = dest,
              detail = ("%s%s  -  about %d more picks"):format(zname, spots > 1 and (", spot %d of %d"):format(idx, spots) or "", first.count) })
        return tasks, r, rank, plan, first
    end
    Add({ key = "gather:" .. n.name .. ":" .. first.s0, kind = "gather", title = L["Pick locks"], text = text, icon = n.iconPath,
          detail = ("About %d more picks  -  %s"):format(first.count, n.where),
          go = function()
              local z = first.zones and first.zones[1]
              local sp = z and D.nodeSpawns[n.name] and D.nodeSpawns[n.name][z]
              if sp then FG:ShowAreaOnMap(z, sp, n.name) else FG:ShowZonesOnMap(first.zones, n.name) end
          end, goLabel = "Map" })
    return tasks, r, rank, plan, first
end
