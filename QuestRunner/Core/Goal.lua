-- The dungeon goal: "prepare for a dungeon". The player picks one or more dungeons (menu,
-- /qr dungeon, see UI/Menu.lua and Core/Slash.lua) and the route gets everything still to do
-- before going in, on top of the normal route: picking up each of their quests the player can
-- take, the quests earlier in each chain, and the dungeons' entrances as the last stops, in the
-- order they were picked or in the fastest order (the `dungeonOrder` setting; Route sets that up).
--
-- Only the next step of each chain is planned. A quest that isn't in the log yet has no objective
-- progress to plan from, so the route takes the pickup now; once it is in the log its objectives
-- and turn-in are forced into the route (whatever the `objectives` setting says), and turning it
-- in makes the next quest of the chain a pickup. Each of those is a quest log change, which plans
-- the route again.
--
-- Which quests: those whose zone (Questie's zoneOrSort) is the dungeon, from QuestData's scan.
-- For each, earlier quests (preQuestGroup: all of them; preQuestSingle: one of them) are followed
-- back to the first one not done. A quest can be picked up when it is for the player's race and
-- class, its earlier quests are done, no exclusive version was taken, the player has its level,
-- and Questie's own check agrees (QuestData.IsDoable, when Questie has it). Quests started by an
-- item or inside the dungeon, above the player's level or past a full quest log are left out
-- with a reason the tracker shows. The log's size comes from the client (40 on WoW Forever).
--
-- The goal is saved per character in QuestRunnerCharDB.goal = { kind = "dungeons", list =
-- { areaIds in the order picked }, readyAnnounced }. Changes fire GOAL_CHANGED (event, state):
-- "changed" (a dungeon added or removed), "cleared" or "ready". When nothing is left to pick up
-- or finish for any of them, "ready" fires once and only the entrances stay in the route;
-- reaching one (or entering that dungeon) takes that dungeon off the list. A dungeon with nothing
-- to prepare is dropped with a message, but not one whose quests are only held back for now
-- (skipped this session, or on another continent with crossContinent off).
local _, ns = ...

local Goal = {}
ns.Goal = Goal

local MAX_LOG = 20          -- quests the quest log holds, when the client can't say (WoW Forever's holds 40)
local MAX_DEPTH = 12        -- earlier quests followed back from one dungeon quest
local CHECK_EVERY = 1       -- s: has a ready goal's player reached the entrance?
local ENTRANCE_REACH = 40   -- yd, at least: close enough to the entrance to count as there
local NEAR_LEVELS = 5       -- the dungeon list also shows dungeons this many levels away, greyed

Goal.MAX_LOG = MAX_LOG

---How many quests the quest log holds: the client's own number (as Questie's tracker shows it), else 20.
function Goal.LogSize()
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
        local ok, n = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
        if ok and type(n) == "number" and n > 0 then return n end
    end
    return MAX_LOG
end
Goal.state = nil            -- the last evaluation (see Goal.Evaluate), for the UI

-- Player and quests ---------------------------------------------------------------------------

local function hasBit(mask, n)
    if not mask or mask == 0 or not n then return true end
    local b = 2 ^ (n - 1)
    if bit and bit.band then return bit.band(mask, b) ~= 0 end
    return math.floor(mask / b) % 2 == 1
end

local function playerIds()
    local race = UnitRace and select(3, UnitRace("player")) or nil
    local class = UnitClass and select(3, UnitClass("player")) or nil
    return race, class
end

local function forPlayer(info, race, class)
    return hasBit(info.races, race) and hasBit(info.classes, class)
end

local function completed(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false
    end
    if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(id) and true or false end
    return false
end
Goal.Completed = completed

local function playerLevel()
    return (UnitLevel and UnitLevel("player")) or 1
end

-- Following chains ----------------------------------------------------------------------------

local function newContext()
    local inLog, count = ns.QuestLog.InLogSet()
    local race, class = playerIds()
    return { inLog = inLog, count = count, level = playerLevel(), race = race, class = class,
        memo = {}, pickups = {}, active = {} }
end

local function exclusiveTaken(ctx, info)
    for _, x in ipairs(info.exclusiveTo or {}) do
        if completed(x) or ctx.inLog[x] then return true end
    end
    return false
end

local function earlierDone(info)
    if info.preGroup then
        for _, p in ipairs(info.preGroup) do if not completed(p) then return false end end
        return true
    end
    if info.preSingle then
        for _, p in ipairs(info.preSingle) do if completed(p) then return true end end
        return false
    end
    return true
end

local walk

-- Why an earlier quest blocks this one: the innermost reason, named after its quest.
local function blockedBy(id, why)
    if why and why:find("^needs ") then return why end
    local info = ns.Data.questInfo[id]
    return ("needs \"%s\" first (%s)"):format(info and info.name or ("quest " .. id), why or "not available")
end

-- Status of a quest on the way to the goal: "done", "active" (in the log), "pickup" (can be taken
-- now), "chain" (an earlier quest is active or can be taken), or nil and why not.
local function resolve(ctx, id, depth)
    local info = ns.Data.questInfo[id]
    if not info then return nil, "not in the quest data" end
    if completed(id) then return "done" end
    if ctx.inLog[id] then
        ctx.active[#ctx.active + 1] = id
        return "active"
    end
    if not forPlayer(info, ctx.race, ctx.class) then return nil, "not for your race or class" end
    if exclusiveTaken(ctx, info) then return nil, "you took another version of it" end
    if earlierDone(info) then
        if ns.Route.userSkipped[id] then return nil, "skipped by you" end
        if info.level > ctx.level then return nil, ("you can take it at level %d"):format(info.level) end
        if ns.QuestData.IsDoable(id) == false then return nil, "not available to you yet" end
        if #info.npcStarters == 0 and #info.objectStarters == 0 then
            return nil, (#info.itemStarters > 0) and "starts from an item" or "no known quest giver"
        end
        ctx.pickups[#ctx.pickups + 1] = id
        return "pickup"
    end
    if depth >= MAX_DEPTH then return nil, "too long a chain of earlier quests" end
    if info.preGroup then
        for _, p in ipairs(info.preGroup) do
            if not completed(p) then
                local st, why = walk(ctx, p, depth + 1)
                if not st then return nil, blockedBy(p, why) end
            end
        end
        return "chain"
    end
    -- One of several earlier quests: the one in the log, else the first that leads somewhere.
    local firstWhy, firstId
    for _, p in ipairs(info.preSingle) do
        if ctx.inLog[p] then
            walk(ctx, p, depth + 1)
            return "chain"
        end
    end
    for _, p in ipairs(info.preSingle) do
        local st, why = walk(ctx, p, depth + 1)
        if st then return "chain" end
        if not firstId and why ~= "not for your race or class" then firstId, firstWhy = p, why end
    end
    if firstId then return nil, blockedBy(firstId, firstWhy) end
    return nil, "not for your race or class"
end

walk = function(ctx, id, depth)
    local m = ctx.memo[id]
    if m then return m.status, m.reason end
    ctx.memo[id] = { reason = "a loop of earlier quests" }
    local status, reason = resolve(ctx, id, depth)
    ctx.memo[id] = { status = status, reason = reason }
    return status, reason
end

-- Evaluation ----------------------------------------------------------------------------------

---A dungeon's name, or nil when Questie doesn't know it.
function Goal.Name(areaId)
    return ns.QuestData.Dungeons()[areaId]
end

---What preparing for a dungeon takes now.
---@return table state { areaId, name, loading, total, have, minLevel (lowest required level),
---  levelLow, levelHigh (the levels of its quests for your race and class), pickups = {questIds},
---  force = { [questId] = true } (goal quests in the log), chainActive (earlier quests in the log),
---  left = { {questID, title, reason} } (dungeon quests left out), dungeonSet = { [questId] = true },
---  held (quests held back only for this session: skipped by you, itself or an earlier quest) }
function Goal.Evaluate(areaId)
    local state = { areaId = areaId, name = Goal.Name(areaId) or ("dungeon " .. tostring(areaId)),
        total = 0, have = 0, held = 0, pickups = {}, force = {}, chainActive = 0, left = {}, dungeonSet = {} }
    local list = ns.QuestData.DungeonQuests(areaId)
    if not list then
        state.loading = true
        return state
    end
    local ctx = newContext()
    state.logCount = ctx.count
    for _, id in ipairs(list) do state.dungeonSet[id] = true end
    for _, id in ipairs(list) do
        local info = ns.Data.questInfo[id]
        -- The dungeon's level range: the levels of its quests (done or not) for this character.
        local ql = info and info.questLevel
        if ql and ql > 0 and forPlayer(info, ctx.race, ctx.class) then
            if not state.levelLow or ql < state.levelLow then state.levelLow = ql end
            if not state.levelHigh or ql > state.levelHigh then state.levelHigh = ql end
        end
        if info and forPlayer(info, ctx.race, ctx.class) and not completed(id) and not exclusiveTaken(ctx, info) then
            if info.level > 0 and (not state.minLevel or info.level < state.minLevel) then state.minLevel = info.level end
            local st, why = walk(ctx, id, 0)
            if st then
                state.total = state.total + 1
                if st == "active" then state.have = state.have + 1 end
            else
                -- Skipped for this session (itself or an earlier quest): held back, not gone.
                if why and why:find("skipped by you", 1, true) then state.held = state.held + 1 end
                if why ~= "skipped by you" and why ~= "not for your race or class" then
                    state.left[#state.left + 1] = { questID = id, title = info.name, reason = why, level = info.level }
                end
            end
        end
    end
    table.sort(ctx.pickups)
    state.pickups = ctx.pickups
    for _, id in ipairs(ctx.active) do
        state.force[id] = true
        if not state.dungeonSet[id] then state.chainActive = state.chainActive + 1 end
    end
    return state
end

---The saved goal, or nil: { list = { areaIds, in the order picked }, readyAnnounced }. A goal
---saved by an older version ({ kind = "dungeon", areaId }) is turned into a list of one.
function Goal.Get()
    local g = QuestRunnerCharDB and QuestRunnerCharDB.goal
    if type(g) ~= "table" then return nil end
    if g.kind == "dungeon" and type(g.areaId) == "number" then
        g.list, g.kind, g.areaId = { g.areaId }, "dungeons", nil
    end
    if g.kind == "dungeons" and type(g.list) == "table" and #g.list > 0 then return g end
    return nil
end

---True when the player is preparing for this dungeon.
function Goal.Has(areaId)
    local g = Goal.Get()
    if not g then return false end
    for _, id in ipairs(g.list) do if id == areaId then return true end end
    return false
end

local function joinNames(names, order)
    if #names <= 1 then return names[1] or "a dungeon" end
    if order == "picked" then return table.concat(names, ", then ") end
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end
Goal.JoinNames = joinNames

local function entranceStop(areaId, name, playerInst)
    local points = ns.QuestData.DungeonEntrances(areaId)
    if not points then return nil end
    local cands = ns.Stops.Candidates(points, "entrance", areaId, name)
    if not ns.Settings:Get("crossContinent") and playerInst then
        local same = {}
        for _, c in ipairs(cands) do if c.inst == playerInst then same[#same + 1] = c end end
        cands = same
    end
    if #cands == 0 then return nil end
    return { kind = "entrance", key = "g" .. areaId, areaId = areaId, name = name, quests = {}, cands = cands,
        goal = name, goalAreas = { areaId } }
end

---The goal's stops for the planner: pickups (one per quest giver) and the entrances, in the
---order the dungeons were picked. The state combines every dungeon's (see Goal.Evaluate) and adds
---dungeons = { per-dungeon states }, names = { [areaId] = name }, questFor = { [questId] = areaId }
---(the dungeon a pickup or goal quest in the log is for), name (all of them), ready, nothing.
---@return table? state (nil without a goal), table[] pickups, table[] entrance stops
function Goal.Build(playerInst)
    local g = Goal.Get()
    if not (g and ns.QuestData.ready) then
        Goal.state = nil
        return nil, {}, {}
    end
    local state = { list = {}, dungeons = {}, names = {}, questFor = {}, total = 0, have = 0, held = 0, pickups = {},
        force = {}, chainActive = 0, left = {}, dungeonSet = {}, order = ns.Settings:Get("dungeonOrder") }
    local nameList = {}
    for _, areaId in ipairs(g.list) do
        local st = Goal.Evaluate(areaId)
        state.list[#state.list + 1] = areaId
        state.dungeons[#state.dungeons + 1] = st
        state.names[areaId] = st.name
        nameList[#nameList + 1] = st.name
        if st.loading then state.loading = true end
        state.logCount = st.logCount or state.logCount
        state.total, state.have = state.total + st.total, state.have + st.have
        state.held = state.held + (st.held or 0)
        for id in pairs(st.dungeonSet) do state.dungeonSet[id] = true end
        for _, id in ipairs(st.pickups) do
            if not state.questFor[id] then
                state.questFor[id] = areaId
                state.pickups[#state.pickups + 1] = id
            end
        end
        for id in pairs(st.force) do
            state.force[id] = true
            state.questFor[id] = state.questFor[id] or areaId
        end
        for _, l in ipairs(st.left) do
            l.dungeon = st.name
            state.left[#state.left + 1] = l
        end
    end
    for id in pairs(state.force) do
        if not state.dungeonSet[id] then state.chainActive = state.chainActive + 1 end
    end
    state.name = joinNames(nameList, state.order)
    Goal.state = state
    if state.loading then return state, {}, {} end

    local Data, Stops = ns.Data, ns.Stops
    local cache, byKey, stops = {}, {}, {}
    local free = Goal.LogSize() - (state.logCount or 0)
    local perDungeon = {}
    for _, st in ipairs(state.dungeons) do perDungeon[st.areaId] = st end
    local function leave(id, info, reason)
        local st = perDungeon[state.questFor[id]]
        local entry = { questID = id, title = info.name, reason = reason, level = info.level, dungeon = st and st.name }
        if not state.dungeonSet[id] then entry.reason = reason .. " (earlier quest of a dungeon quest)" end
        state.left[#state.left + 1] = entry
        if state.dungeonSet[id] and st then
            st.total = math.max(st.have, st.total - 1)
            state.total = math.max(state.have, state.total - 1)
        end
        if st then st.leftOut = (st.leftOut or 0) + 1 end
        -- On another continent (with crossContinent off): back once the player is there.
        if reason == "on another continent" then
            state.held = state.held + 1
            if st then st.held = (st.held or 0) + 1 end
        end
    end
    for _, id in ipairs(state.pickups) do
        local info = Data.questInfo[id]
        local place, why = Stops.Entities(info.npcStarters, info.objectStarters, playerInst, cache)
        local cands = {}
        for _, c in ipairs(place and place.cands or {}) do
            if not c.dungeon then cands[#cands + 1] = c end
        end
        if #cands == 0 then
            leave(id, info, (place and "its quest giver is inside the dungeon") or why or "no known quest giver")
        elseif free <= 0 then
            leave(id, info, "quest log full")
            state.logFull = true
        else
            free = free - 1
            local area = state.questFor[id]
            local stop = byKey[place.key]
            if not stop then
                stop = { kind = "pickup", key = "k" .. place.key, fkey = place.key, name = place.name,
                    isObject = place.isObject, quests = {}, pickups = {}, cands = cands, goalAreas = {} }
                byKey[place.key] = stop
                stops[#stops + 1] = stop
            end
            stop.pickups[#stop.pickups + 1] = { questID = id, title = info.name, pickup = true }
            local known = false
            for _, a in ipairs(stop.goalAreas) do if a == area then known = true end end
            if not known then stop.goalAreas[#stop.goalAreas + 1] = area end
            perDungeon[area].pickupCount = (perDungeon[area].pickupCount or 0) + 1
        end
    end
    for _, stop in ipairs(stops) do
        local names = {}
        for _, a in ipairs(stop.goalAreas) do names[#names + 1] = state.names[a] end
        stop.goal = table.concat(names, " and ")
    end
    state.pickupStops = #stops
    state.ready = #stops == 0 and state.chainActive == 0 and state.have > 0
    -- Nothing at all, not even quests held back for now (skipped this session, on another continent).
    state.nothing = #stops == 0 and state.chainActive == 0 and state.have == 0 and state.held == 0
    -- A dungeon with nothing to pick up, nothing to finish and none of its quests: not worth a stop.
    for _, st in ipairs(state.dungeons) do
        local forced = 0
        for id, area in pairs(state.questFor) do
            if area == st.areaId and state.force[id] and not state.dungeonSet[id] then forced = forced + 1 end
        end
        st.empty = (st.pickupCount or 0) == 0 and forced == 0 and st.have == 0 and (st.held or 0) == 0
    end

    local entrances = {}
    for _, st in ipairs(state.dungeons) do
        if not (st.empty and #state.dungeons > 1) then
            local e = entranceStop(st.areaId, st.name, playerInst)
            if e then entrances[#entrances + 1] = e end
        end
    end
    state.entrance = #entrances > 0
    return state, stops, entrances
end

---Every dungeon worth listing, by level range (lowest first): { areaId, name, total, have, minLevel,
---levelLow, levelHigh, range ("17-22", or nil when its quests have no level), reason (why it is
---greyed out) }. Those with total > 0 can be prepared for.
function Goal.ListDungeons()
    local out = {}
    if not (ns.QuestData.ready and ns.QuestData.DungeonQuestsReady()) then return out end
    local level = playerLevel()
    for areaId, name in pairs(ns.QuestData.Dungeons()) do
        local st = Goal.Evaluate(areaId)
        local entry = { areaId = areaId, name = name, total = st.total, have = st.have, minLevel = st.minLevel or 0,
            levelLow = st.levelLow, levelHigh = st.levelHigh }
        if st.levelLow then
            entry.range = st.levelLow == st.levelHigh and tostring(st.levelLow) or ("%d-%d"):format(st.levelLow, st.levelHigh)
        end
        if st.total > 0 then
            out[#out + 1] = entry
        elseif st.minLevel and st.minLevel > level and st.minLevel <= level + NEAR_LEVELS then
            entry.reason = ("from level %d"):format(st.minLevel)
            out[#out + 1] = entry
        end
    end
    -- By level range; a dungeon whose quests have no level goes by the level they need.
    table.sort(out, function(a, b)
        local al, bl = a.levelLow or a.minLevel, b.levelLow or b.minLevel
        if al ~= bl then return al < bl end
        local ah, bh = a.levelHigh or al, b.levelHigh or bl
        if ah ~= bh then return ah < bh end
        return a.name < b.name
    end)
    return out
end

---Dungeons whose name contains the text (case ignored); an exact name wins.
function Goal.Find(text)
    local want = text:lower()
    local found = {}
    for areaId, name in pairs(ns.QuestData.Dungeons()) do
        local n = name:lower()
        if n == want then return { { areaId = areaId, name = name } } end
        if n:find(want, 1, true) then found[#found + 1] = { areaId = areaId, name = name } end
    end
    table.sort(found, function(a, b) return a.name < b.name end)
    return found
end

-- Starting and ending -----------------------------------------------------------------------

local function changed()
    ns.Fire("GOAL_CHANGED", "changed")
end

---Adds a dungeon to prepare for (after the ones already picked). False when unknown or already there.
function Goal.Add(areaId)
    local name = Goal.Name(areaId)
    if not name or Goal.Has(areaId) then return false end
    local g = Goal.Get()
    if g then
        g.list[#g.list + 1] = areaId
        g.readyAnnounced = nil
        ns.Print(("also preparing for %s: its quests are added to the route."):format(name))
    else
        QuestRunnerCharDB.goal = { kind = "dungeons", list = { areaId } }
        ns.Print(("preparing for %s: its quests are added to the route."):format(name))
    end
    changed()
    return true
end

---Stops preparing for one dungeon. why: shown in chat instead of the plain message.
function Goal.Remove(areaId, why)
    local g = Goal.Get()
    if not g then return false end
    for i, id in ipairs(g.list) do
        if id == areaId then
            table.remove(g.list, i)
            ns.Print(why or ("stopped preparing for %s."):format(Goal.Name(areaId) or "that dungeon"))
            if #g.list == 0 then
                QuestRunnerCharDB.goal = nil
                Goal.state = nil
                ns.Fire("GOAL_CHANGED", "cleared")
            else
                changed()
            end
            return true
        end
    end
    return false
end

---Adds the dungeon, or stops preparing for it when it's already picked (the menu's checkboxes).
function Goal.Toggle(areaId)
    if Goal.Has(areaId) then return Goal.Remove(areaId) end
    return Goal.Add(areaId)
end

---Starts preparing for this dungeon alone. Kept for callers that pick one.
function Goal.Set(areaId)
    if not Goal.Name(areaId) then return false end
    QuestRunnerCharDB.goal = nil
    Goal.state = nil
    return Goal.Add(areaId)
end

---Stops preparing for every dungeon. why: shown in chat when given.
function Goal.Clear(why)
    if not Goal.Get() then return end
    local name = Goal.state and Goal.state.name
    QuestRunnerCharDB.goal = nil
    Goal.state = nil
    if why then ns.Print(why) elseif name then ns.Print(("stopped preparing for %s."):format(name)) end
    ns.Fire("GOAL_CHANGED", "cleared")
end

local function questList(list)
    local names = {}
    for _, l in ipairs(list) do names[#names + 1] = l.title end
    return table.concat(names, ", ")
end

---Called by the planner after each plan: drops dungeons the player can do nothing for, ends a goal
---with nothing left, and announces a ready goal once.
function Goal.AfterPlan(state)
    local g = Goal.Get()
    if not (g and state) or state.loading then return end
    if state.nothing then
        local why = ("nothing to prepare for %s right now"):format(state.name)
        if state.logFull then
            why = why .. ": your quest log is full. Make room and prepare again"
        elseif #state.left > 0 then
            why = ("%s: %s, %s"):format(why, state.left[1].title, state.left[1].reason)
        end
        Goal.Clear(why .. ".")
        return
    end
    for _, st in ipairs(state.dungeons) do
        if st.empty and not state.logFull then
            Goal.Remove(st.areaId, ("nothing to prepare for %s right now, so it's left out."):format(st.name))
            return -- that plans again
        end
    end
    if state.ready and not g.readyAnnounced then
        g.readyAnnounced = true
        local full = {}
        for _, l in ipairs(state.left) do if l.reason:find("^quest log full") then full[#full + 1] = l end end
        state.fullLeft = #full > 0 and questList(full) or nil
        ns.Fire("GOAL_CHANGED", "ready", state)
    elseif not state.ready and g.readyAnnounced then
        g.readyAnnounced = nil -- something new to do (a quest dropped, a level gained)
    end
end

-- Which dungeon the player is in, from the game's instance id (Questie's ZoneDB maps it), else by
-- name. The second value is true when the instance is a known dungeon (one of the goal's or not).
local function dungeonHere()
    if not GetInstanceInfo then return nil, false end
    local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
    local area = ns.QuestData.DungeonOfInstance(instanceID)
    local g = Goal.Get()
    for _, id in ipairs(g and g.list or {}) do
        if id == area or (name and Goal.Name(id) == name) then return id, true end
    end
    return nil, area ~= nil
end

-- A ready goal ends dungeon by dungeon: at its entrance, or inside it.
local function checkArrival()
    local g = Goal.Get()
    if not (g and g.readyAnnounced) then return end
    local inInstance, instanceType = false, nil
    if IsInInstance then inInstance, instanceType = IsInInstance() end
    if inInstance then
        local id, known = dungeonHere()
        -- Can't tell which: one dungeon is enough, but not a battleground, an arena or another dungeon.
        if not id and not known and #g.list == 1 and (instanceType == nil or instanceType == "party" or instanceType == "raid") then
            id = g.list[1]
        end
        if id then
            Goal.Remove(id, ("entered %s: good luck!"):format(Goal.Name(id) or "the dungeon"))
        end
        return
    end
    local r = ns.Route.current
    local leg = r and r.legs[1]
    if not (leg and leg.stop.kind == "entrance") then return end
    local px, py, inst = ns.HBD:GetPlayerWorldPosition()
    local c = leg.cand
    if not px or c.inst ~= inst then return end
    local reach = math.max(ENTRANCE_REACH, ns.Settings:Get("arrivalDistance"))
    local dx, dy = c.x - px, c.y - py
    if dx * dx + dy * dy <= reach * reach then
        Goal.Remove(leg.stop.areaId, ("at the entrance of %s, with everything ready: good luck!"):format(leg.stop.name))
    end
end

---A signature of the goal's quests in the log or done, so taking or handing in one plans again.
function Goal.Signature()
    local st = Goal.state
    if not st then return "" end
    local parts = {}
    local inLog = ns.QuestLog.InLogSet()
    local seen = {}
    local function add(id)
        if seen[id] then return end
        seen[id] = true
        if inLog[id] then parts[#parts + 1] = "l" .. id elseif completed(id) then parts[#parts + 1] = "d" .. id end
    end
    for _, id in ipairs(st.pickups or {}) do add(id) end
    for id in pairs(st.force or {}) do add(id) end
    table.sort(parts)
    return table.concat(parts, ",")
end

ns.On("LOGIN", function()
    ns.NewTicker(CHECK_EVERY, checkArrival)
end)

return Goal
