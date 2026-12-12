-- The dungeon goal: "prepare for a dungeon". The player picks a dungeon (menu, /qr dungeon, see
-- UI/Menu.lua and Core/Slash.lua) and the route gets everything still to do before going in, on
-- top of the normal route: picking up each of its quests the player can take, the quests earlier
-- in each chain, and the dungeon's entrance as the last stop.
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
-- The goal is saved per character in QuestRunnerCharDB.goal = { kind = "dungeon", areaId,
-- readyAnnounced }. Changes fire GOAL_CHANGED (event, state): "set", "cleared" or "ready". When
-- nothing is left to pick up or finish, "ready" fires once and only the entrance stays in the
-- route; reaching it (or entering an instance) ends the goal.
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
---  left = { {questID, title, reason} } (dungeon quests left out), dungeonSet = { [questId] = true } }
function Goal.Evaluate(areaId)
    local state = { areaId = areaId, name = Goal.Name(areaId) or ("dungeon " .. tostring(areaId)),
        total = 0, have = 0, pickups = {}, force = {}, chainActive = 0, left = {}, dungeonSet = {} }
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
            elseif why ~= "skipped by you" and why ~= "not for your race or class" then
                state.left[#state.left + 1] = { questID = id, title = info.name, reason = why, level = info.level }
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

---The saved goal, or nil.
function Goal.Get()
    local g = QuestRunnerCharDB and QuestRunnerCharDB.goal
    if g and g.kind == "dungeon" and type(g.areaId) == "number" then return g end
    return nil
end

---The goal's stops for the planner: pickups (one per quest giver) and the entrance.
---@return table? state (nil without a goal), table[] pickups, table? entrance stop
function Goal.Build(playerInst)
    local g = Goal.Get()
    if not (g and ns.QuestData.ready) then
        Goal.state = nil
        return nil, {}, nil
    end
    local state = Goal.Evaluate(g.areaId)
    Goal.state = state
    if state.loading then return state, {}, nil end
    local Data, Stops = ns.Data, ns.Stops
    local cache, byKey, stops = {}, {}, {}
    local free = Goal.LogSize() - (state.logCount or 0)
    local function leave(id, info, reason)
        if state.dungeonSet[id] then
            state.left[#state.left + 1] = { questID = id, title = info.name, reason = reason, level = info.level }
        else
            -- An earlier quest in a chain: its dungeon quests wait on it.
            state.left[#state.left + 1] = { questID = id, title = info.name, reason = reason .. " (earlier quest of a dungeon quest)" }
        end
        state.total = math.max(state.have, state.total - (state.dungeonSet[id] and 1 or 0))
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
            local stop = byKey[place.key]
            if not stop then
                stop = { kind = "pickup", key = "k" .. place.key, fkey = place.key, name = place.name,
                    isObject = place.isObject, quests = {}, pickups = {}, cands = cands, goal = state.name }
                byKey[place.key] = stop
                stops[#stops + 1] = stop
            end
            stop.pickups[#stop.pickups + 1] = { questID = id, title = info.name, pickup = true }
        end
    end
    state.pickupStops = #stops
    state.ready = #stops == 0 and state.chainActive == 0 and state.have > 0
    state.nothing = #stops == 0 and state.chainActive == 0 and state.have == 0

    local entrance
    local points = ns.QuestData.DungeonEntrances(g.areaId)
    if points then
        local cands = Stops.Candidates(points, "entrance", g.areaId, state.name)
        if not ns.Settings:Get("crossContinent") and playerInst then
            local same = {}
            for _, c in ipairs(cands) do if c.inst == playerInst then same[#same + 1] = c end end
            cands = same
        end
        if #cands > 0 then
            entrance = { kind = "entrance", key = "g" .. g.areaId, name = state.name, quests = {}, cands = cands,
                goal = state.name }
        end
    end
    state.entrance = entrance ~= nil
    return state, stops, entrance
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

---Starts preparing for a dungeon.
function Goal.Set(areaId)
    local name = Goal.Name(areaId)
    if not name then return false end
    QuestRunnerCharDB.goal = { kind = "dungeon", areaId = areaId }
    ns.Print(("preparing for %s: its quests are added to the route."):format(name))
    ns.Fire("GOAL_CHANGED", "set")
    return true
end

---Stops preparing. why: shown in chat when given.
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

---Called by the planner after each plan: announces a ready goal once, and ends a goal that has
---nothing the player can do.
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

-- A ready goal ends at the entrance, or inside any instance.
local function checkArrival()
    local g = Goal.Get()
    if not (g and g.readyAnnounced) then return end
    if IsInInstance and IsInInstance() then
        Goal.Clear(("entered %s: good luck!"):format(Goal.state and Goal.state.name or "the dungeon"))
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
        Goal.Clear(("at the entrance of %s, with everything ready: good luck!"):format(leg.stop.name))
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
