-- The dungeon goal: adds everything still to do before the picked dungeons to the normal route
-- (quest pickups, earlier quests in each chain, then the entrances). Only the next step of each
-- chain is planned: each pickup or turn-in changes the quest log, which plans again.
-- Saved per character in QuestRunnerCharDB.goal = { list = { areaIds or wing ids (QuestData.WINGS), in picked order },
-- readyAnnounced }. Fires GOAL_CHANGED ("changed"|"cleared"|"ready", state).
local _, ns = ...
local L = ns.L

local Goal = {}
ns.Goal = Goal

Goal.state = nil            -- the last plan's goal state (see Goal.Build), for the UI

local MAX_LOG = 20          -- quests the quest log holds, when the client can't say (WoW Forever's holds 40)
local MAX_DEPTH = 12        -- earlier quests followed back from one dungeon quest
local CHECK_EVERY = 1       -- s: has a ready goal's player reached the entrance?
local ENTRANCE_REACH = 40   -- yd, at least: close enough to the entrance to count as there
local NEAR_LEVELS = 5       -- the dungeon list also shows dungeons this many levels away, greyed

Goal.MAX_LOG = MAX_LOG

-- What players call dungeons, by area id (or wing id): the game and Questie only have the official names.
-- Nicknames are shown beside the name, for one players may not recognise.
Goal.NICKNAMES = { [1477] = L["Sunken Temple"] }
-- Aliases (lower case) are only searched for, and may be shared (Deadmines and Dire Maul are both "dm").
Goal.ALIASES = {
    [209] = { "sfk" },
    [491] = { "rfk" },
    [717] = { "stockades", "stocks" },
    [718] = { "wc" },
    [719] = { "bfd" },
    [722] = { "rfd" },
    [796] = { "sm" },
    [1176] = { "zf" },
    [1477] = { "sunken temple", "st" }, -- the English name, for when the nickname is translated
    [1581] = { "dm", "vc" },
    lbrs = { "brs", "lbrs" },
    ubrs = { "brs", "ubrs" },
    [1584] = { "brd" },
    [1977] = { "zg" },
    [2437] = { "rfc" },
    [2557] = { "dm", "dme", "dmw", "dmn" },
    [2597] = { "av" },
    [2677] = { "bwl" },
    [2717] = { "mc" },
    [3277] = { "wsg" },
    [3358] = { "ab" },
    [3428] = { "aq40" },
    [3429] = { "aq20" },
}

function Goal.LogSize()
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
        local ok, n = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
        if ok and type(n) == "number" and n > 0 then return n end
    end
    return MAX_LOG
end

-- Player and quests ---------------------------------------------------------------------------

local function hasBit(mask, n)
    if not mask or mask == 0 or not n then return true end
    return ns.QuestData.HasFlag(mask, 2 ^ (n - 1))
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

local function newPlayer()
    local inLog, count = ns.QuestLog.InLogSet()
    local race, class = playerIds()
    return { inLog = inLog, count = count, level = playerLevel(), race = race, class = class }
end
Goal.NewPlayer = newPlayer

local function newContext(player)
    return { inLog = player.inLog, level = player.level, race = player.race, class = player.class,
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

---For this player once its earlier quests are done: race and class, no exclusive quest taken.
function Goal.ForPlayer(player, info)
    return forPlayer(info, player.race, player.class) and not exclusiveTaken(player, info)
end

---Open to this player now, levels aside: race and class, no exclusive quest taken, earlier quests done.
function Goal.OpenTo(player, info)
    return Goal.ForPlayer(player, info) and earlierDone(info)
end

-- Reasons -------------------------------------------------------------------------------------
-- A reason is { code, a, b }: the logic reads the code, never the text made from it, which is in
-- the player's language.

local function reason(code, a, b) return { code = code, a = a, b = b } end
Goal.Reason = reason

local REASON_TEXT = {
    nodata = L["not in the quest data"],
    race = L["not for your race or class"],
    exclusive = L["you took another version of it"],
    skipped = L["skipped by you"],
    level = L["you can take it at level %d"],       -- a: the level
    unavailable = L["not available to you yet"],
    item = L["starts from an item"],
    nogiver = L["no known quest giver"],
    chain = L["too long a chain of earlier quests"],
    loop = L["a loop of earlier quests"],
    notavailable = L["not available"],
    giverinside = L["its quest giver is inside the dungeon"],
    logfull = L["quest log full"],
    notoffered = L["its quest giver didn't offer it"],
    -- needs: a = the earlier quest's name, b = its reason ("needs "%s" first (%s)")
    -- place: a = Stops' code for where its quest giver is (Stops.REASON_TEXT)
}

function Goal.ReasonText(r)
    if not r then return "" end
    if r.code == "needs" then return L["needs \"%s\" first (%s)"]:format(r.a, Goal.ReasonText(r.b)) end
    if r.code == "place" then return ns.Stops.REASON_TEXT[r.a] or r.a end
    return (REASON_TEXT[r.code] or r.code):format(r.a)
end

---The reason at the bottom of a chain of "needs ... first": what actually holds the quest back.
function Goal.RootReason(r)
    while r and r.code == "needs" do r = r.b end
    return r
end

local walk

local function blockedBy(id, why)
    if why and why.code == "needs" then return why end
    local info = ns.Data.questInfo[id]
    return reason("needs", info and info.name or L["quest %d"]:format(id), why or reason("notavailable"))
end

-- Returns "done", "active" (in the log), "pickup" (can be taken now), "chain" (an earlier quest is
-- active or can be taken), or nil and why not.
local function resolve(ctx, id, depth)
    local info = ns.Data.questInfo[id]
    if not info then return nil, reason("nodata") end
    if completed(id) then return "done" end
    if ctx.inLog[id] then
        ctx.active[#ctx.active + 1] = id
        return "active"
    end
    if not forPlayer(info, ctx.race, ctx.class) then return nil, reason("race") end
    if exclusiveTaken(ctx, info) then return nil, reason("exclusive") end
    if earlierDone(info) then
        if ns.Route.userSkipped[id] then return nil, reason("skipped") end
        if ns.Route.notOffered[id] then return nil, reason("notoffered") end
        if info.level > ctx.level then return nil, reason("level", info.level) end
        if ns.QuestData.IsDoable(id) == false then return nil, reason("unavailable") end
        if #info.npcStarters == 0 and #info.objectStarters == 0 then
            return nil, reason((#info.itemStarters > 0) and "item" or "nogiver")
        end
        ctx.pickups[#ctx.pickups + 1] = id
        return "pickup"
    end
    if depth >= MAX_DEPTH then return nil, reason("chain") end
    if info.preGroup then
        for _, p in ipairs(info.preGroup) do
            if not completed(p) then
                local st, why = walk(ctx, p, depth + 1)
                if not st then return nil, blockedBy(p, why) end
            end
        end
        return "chain"
    end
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
        if not firstId and not (why and why.code == "race") then firstId, firstWhy = p, why end
    end
    if firstId then return nil, blockedBy(firstId, firstWhy) end
    return nil, reason("race")
end

walk = function(ctx, id, depth)
    local m = ctx.memo[id]
    if m then return m.status, m.reason end
    ctx.memo[id] = { reason = reason("loop") }
    local status, why = resolve(ctx, id, depth)
    ctx.memo[id] = { status = status, reason = why }
    return status, why
end

-- Evaluation ----------------------------------------------------------------------------------

function Goal.Name(areaId)
    return ns.QuestData.Dungeons()[areaId]
end

---@return table state { areaId, name, loading, total, have, minLevel (lowest required level),
---  levelLow, levelHigh (quest levels for your race and class), pickups = {questIds},
---  force = { [questId] = true } (goal quests in the log), left = { {questID, title, reason} },
---  dungeonSet = { [questId] = true }, held (quests skipped for this session) }
function Goal.Evaluate(areaId, player, name)
    local state = { areaId = areaId, name = name or Goal.Name(areaId) or L["dungeon %s"]:format(tostring(areaId)),
        total = 0, have = 0, held = 0, pickups = {}, force = {}, left = {}, dungeonSet = {} }
    local list = ns.QuestData.DungeonQuests(areaId)
    if not list then
        state.loading = true
        return state
    end
    local ctx = newContext(player or newPlayer())
    for _, id in ipairs(list) do state.dungeonSet[id] = true end
    for _, id in ipairs(list) do
        ns.Solver.MaybeYield()
        local info = ns.Data.questInfo[id]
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
                local code, root = why and why.code, Goal.RootReason(why)
                if root and root.code == "skipped" then state.held = state.held + 1 end
                if code ~= "skipped" and code ~= "race" then
                    state.left[#state.left + 1] = { questID = id, title = info.name, reason = Goal.ReasonText(why),
                        why = why, level = info.level }
                end
            end
        end
    end
    table.sort(ctx.pickups)
    state.pickups = ctx.pickups
    for _, id in ipairs(ctx.active) do state.force[id] = true end
    return state
end

---The saved goal: { list, readyAnnounced }, or nil.
function Goal.Get()
    local g = QuestRunnerCharDB and QuestRunnerCharDB.goal
    if type(g) == "table" and type(g.list) == "table" and #g.list > 0 then return g end
    return nil
end

function Goal.Has(areaId)
    local g = Goal.Get()
    return g ~= nil and ns.Util.IndexOf(g.list, areaId) ~= nil
end

local function joinNames(names, order)
    if #names <= 1 then return names[1] or L["a dungeon"] end
    if order == "picked" then return table.concat(names, L[", then "]) end
    return L["%s and %s"]:format(table.concat(names, L[", "], 1, #names - 1), names[#names])
end
Goal.JoinNames = joinNames

local function entranceStop(areaId, name, playerInst)
    local points = ns.QuestData.DungeonEntrances(areaId)
    if not points then return nil end
    local cands = ns.Stops.SameContinent(ns.Stops.Candidates(points, "entrance", areaId, name), playerInst)
    if #cands == 0 then return nil end
    return { kind = "entrance", key = "g" .. areaId, areaId = areaId, name = name, quests = {}, cands = cands,
        goal = name, goalAreas = { areaId } }
end

local function idList(set)
    local ids = {}
    for id in pairs(set) do ids[#ids + 1] = id end
    table.sort(ids)
    return table.concat(ids, ",")
end

---What the dungeon and zone lists depend on that can change without a plan.
function Goal.PlayerKey(player)
    return strjoin("|", tostring(player.level), tostring(ns.QuestLog.version), idList(ns.Route.userSkipped),
        idList(ns.Route.notOffered))
end

local listCache, listKey -- Goal.ListDungeons' answer, until the next plan or another Goal.PlayerKey

---Goal.Evaluate for every dungeon on the goal's list, for Goal.Build. This is the slow part, and may
---take several frames: it changes nothing others can see.
---@return table<number, table> evaluated { [areaId] = state }
function Goal.Read(player)
    local evaluated = {}
    local g = ns.QuestData.ready and Goal.Get()
    for _, areaId in ipairs(g and g.list or {}) do evaluated[areaId] = Goal.Evaluate(areaId, player) end
    return evaluated
end

---The goal's stops for the planner. The state merges every dungeon's Goal.Evaluate and adds
---dungeons, names = { [areaId] = name }, questFor = { [questId] = areaId }, chainActive (earlier
---quests in the log), inLog, ready and nothing.
---@param evaluated table from Goal.Read for the same player
---@return table? state (nil without a goal), table[] pickups, table[] entrance stops
function Goal.Build(playerInst, player, evaluated)
    listCache = nil
    local g = Goal.Get()
    if not (g and ns.QuestData.ready) then
        Goal.state = nil
        return nil, {}, {}
    end
    local state = { dungeons = {}, names = {}, questFor = {}, total = 0, have = 0, held = 0, pickups = {},
        force = {}, chainActive = 0, left = {}, dungeonSet = {}, inLog = player.inLog }
    local nameList = {}
    for _, areaId in ipairs(g.list) do
        -- Added to the list while the others were read (a plan goes on during a flight): read now.
        local st = evaluated[areaId] or Goal.Evaluate(areaId, player)
        state.dungeons[#state.dungeons + 1] = st
        state.names[areaId] = st.name
        nameList[#nameList + 1] = st.name
        if st.loading then state.loading = true end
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
    -- Earlier quests in the log.
    for id in pairs(state.force) do
        if not state.dungeonSet[id] then state.chainActive = state.chainActive + 1 end
    end
    state.name = joinNames(nameList, ns.Settings:Get("dungeonOrder"))
    Goal.state = state
    if state.loading then return state, {}, {} end

    local Data, Stops = ns.Data, ns.Stops
    local byKey, stops = {}, {}
    local free = Goal.LogSize() - player.count
    local function leave(id, info, why)
        local text = Goal.ReasonText(why)
        local entry = { questID = id, title = info.name, reason = text, why = why, level = info.level,
            dungeon = state.names[state.questFor[id]] }
        if not state.dungeonSet[id] then
            entry.reason = L["%s (earlier quest of a dungeon quest)"]:format(text)
        end
        state.left[#state.left + 1] = entry
        if state.dungeonSet[id] then state.total = math.max(state.have, state.total - 1) end
        -- On another continent (with crossContinent off): back once the player is there.
        local held = why.code == "place" and why.a == "continent"
        if held then state.held = state.held + 1 end
        for _, d in ipairs(state.dungeons) do
            if ns.Util.IndexOf(d.pickups, id) then
                if d.dungeonSet[id] then d.total = math.max(d.have, d.total - 1) end
                if held then d.held = d.held + 1 end
            end
        end
    end
    local placed = {}
    for _, id in ipairs(state.pickups) do
        local info = Data.questInfo[id]
        local place, whyCode = Stops.Entities(info.npcStarters, info.objectStarters, playerInst)
        local cands = {}
        for _, c in ipairs(place and place.cands or {}) do
            if not c.dungeon then cands[#cands + 1] = c end
        end
        if #cands == 0 then
            leave(id, info, (place and reason("giverinside")) or (whyCode and reason("place", whyCode))
                or reason("nogiver"))
        elseif free <= 0 then
            leave(id, info, reason("logfull"))
            state.logFull = true
        else
            free = free - 1
            local area = state.questFor[id]
            local stop = Stops.AddPickup(stops, byKey, "k", place, cands, id, info.name)
            stop.goalAreas = stop.goalAreas or {}
            if not ns.Util.IndexOf(stop.goalAreas, area) then stop.goalAreas[#stop.goalAreas + 1] = area end
            placed[id] = true
        end
    end
    for _, stop in ipairs(stops) do
        local names = {}
        for _, a in ipairs(stop.goalAreas) do names[#names + 1] = state.names[a] end
        stop.goal = joinNames(names)
    end
    state.ready = #stops == 0 and state.chainActive == 0 and state.have > 0
    -- Quests only held back for now (skipped, or another continent) don't count as nothing.
    state.nothing = #stops == 0 and state.chainActive == 0 and state.have == 0 and state.held == 0
    -- Each dungeon by its own quests: a quest may be needed by several (Warlord's Command, of Lower
    -- Blackrock Spire, comes before For The Horde! in Upper), though questFor names only the first.
    for _, st in ipairs(state.dungeons) do
        st.empty = st.have == 0 and st.held == 0 and next(st.force) == nil
        for _, id in ipairs(st.pickups) do
            if placed[id] then st.empty = false end
        end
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

---Every dungeon worth listing, lowest level first. Those with total > 0 can be prepared for.
---`reason` says why one is greyed out. The list is cached and shared, so callers must not change it.
function Goal.ListDungeons()
    local out = {}
    if not (ns.QuestData.ready and ns.QuestData.DungeonQuestsReady()) then return out end
    local player = newPlayer()
    local key = Goal.PlayerKey(player)
    if listCache and listKey == key then return listCache end
    local level = player.level
    for areaId, name in pairs(ns.QuestData.Dungeons()) do
        local st = Goal.Evaluate(areaId, player, name)
        local entry = { areaId = areaId, name = name, total = st.total, have = st.have, minLevel = st.minLevel or 0,
            levelLow = st.levelLow, levelHigh = st.levelHigh }
        entry.label = Goal.Label(Goal.FullName(areaId, name), st.levelLow, st.levelHigh)
        if st.total > 0 then
            out[#out + 1] = entry
        elseif st.minLevel and st.minLevel > level and st.minLevel <= level + NEAR_LEVELS then
            entry.reason = L["from level %d"]:format(st.minLevel)
            out[#out + 1] = entry
        end
    end
    -- A dungeon whose quests have no level sorts by the level they require.
    table.sort(out, function(a, b)
        local al, bl = a.levelLow or a.minLevel, b.levelLow or b.minLevel
        if al ~= bl then return al < bl end
        local ah, bh = a.levelHigh or al, b.levelHigh or bl
        if ah ~= bh then return ah < bh end
        return a.name < b.name
    end)
    listCache, listKey = out, key
    return out
end

---The dungeon's name with its nickname, if it has one: "The Temple of Atal'Hakkar (Sunken Temple)".
function Goal.FullName(areaId, name)
    local nickname = Goal.NICKNAMES[areaId]
    return nickname and L["%s (%s)"]:format(name, nickname) or name
end

---"Westfall (10-15)", or the name alone without levels.
function Goal.Label(name, low, high)
    if not low then return name end
    return L["%s (%s)"]:format(name, low == high and tostring(low) or ("%d-%d"):format(low, high))
end

function Goal.Find(text)
    local list = {}
    for areaId, name in pairs(ns.QuestData.Dungeons()) do
        list[#list + 1] = { areaId = areaId, name = name, nickname = Goal.NICKNAMES[areaId],
            aliases = Goal.ALIASES[areaId] }
    end
    return ns.Util.FindByName(list, text)
end

-- Starting and ending -----------------------------------------------------------------------

local function changed()
    ns.Fire("GOAL_CHANGED", "changed")
end

function Goal.Add(areaId)
    local name = Goal.Name(areaId)
    if not name or Goal.Has(areaId) then return false end
    local g = Goal.Get()
    if g then
        g.list[#g.list + 1] = areaId
        g.readyAnnounced = nil
        ns.Print(L["also preparing for %s: its quests are added to the route."]:format(name))
    else
        QuestRunnerCharDB.goal = { list = { areaId } }
        ns.Print(L["preparing for %s: its quests are added to the route."]:format(name))
    end
    changed()
    return true
end

-- After dungeons were taken off the list: ends the goal with the last one.
local function listShrunk(g, why)
    if #g.list == 0 then
        Goal.Clear(why)
    else
        ns.Print(why)
        changed()
    end
end

function Goal.Remove(areaId)
    local g = Goal.Get()
    if not g then return false end
    local i = ns.Util.IndexOf(g.list, areaId)
    if not i then return false end
    table.remove(g.list, i)
    listShrunk(g, L["stopped preparing for %s."]:format(Goal.Name(areaId) or L["that dungeon"]))
    return true
end

function Goal.Toggle(areaId)
    if Goal.Has(areaId) then return Goal.Remove(areaId) end
    return Goal.Add(areaId)
end

function Goal.Clear(why)
    if not (QuestRunnerCharDB and QuestRunnerCharDB.goal) then return end
    local name = Goal.state and Goal.state.name
    QuestRunnerCharDB.goal = nil
    Goal.state = nil
    if why then ns.Print(why) elseif name then ns.Print(L["stopped preparing for %s."]:format(name)) end
    ns.Fire("GOAL_CHANGED", "cleared")
end

local function questList(list)
    local names = {}
    for _, l in ipairs(list) do names[#names + 1] = l.title end
    return table.concat(names, L[", "])
end

function Goal.AfterPlan(state)
    local g = Goal.Get()
    if not (g and state) or state.loading then return end
    if state.nothing then
        local why
        if state.logFull then
            why = L["nothing to prepare for %s right now: your quest log is full. Make room and prepare again."]:format(state.name)
        elseif #state.left > 0 then
            why = L["nothing to prepare for %s right now: %s, %s."]:format(state.name, state.left[1].title, state.left[1].reason)
        else
            why = L["nothing to prepare for %s right now."]:format(state.name)
        end
        Goal.Clear(why)
        return
    end
    -- Dungeons with nothing to prepare go, all at once (one GOAL_CHANGED, so one plan).
    if not state.logFull then
        local dropped = false
        for _, st in ipairs(state.dungeons) do
            if st.empty then
                local i = ns.Util.IndexOf(g.list, st.areaId)
                if i then table.remove(g.list, i) end
                ns.Print(L["nothing to prepare for %s right now, so it's left out."]:format(st.name))
                dropped = true
            end
        end
        if dropped then changed(); return end -- that plans again
    end
    if state.ready and not g.readyAnnounced then
        g.readyAnnounced = true
        local full = {}
        for _, l in ipairs(state.left) do if l.why and l.why.code == "logfull" then full[#full + 1] = l end end
        state.fullLeft = #full > 0 and questList(full) or nil
        ns.Fire("GOAL_CHANGED", "ready", state)
    elseif not state.ready and g.readyAnnounced then
        g.readyAnnounced = nil -- something new to do (a quest dropped, a level gained)
    end
end

-- The second value is true when the instance is a known dungeon, on the goal's list or not.
local function dungeonHere()
    if not GetInstanceInfo then return nil, false end
    local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
    local area = ns.QuestData.DungeonOfInstance(instanceID)
    local g = Goal.Get()
    for _, id in ipairs(g and g.list or {}) do
        if (area and ns.QuestData.DungeonArea(id) == area) or (name and Goal.Name(id) == name) then return id, true end
    end
    return nil, area ~= nil
end

-- Takes the dungeon off the list, with every wing of it: they share the entrance and the instance, so
-- which one the player came for can't be told.
local function arrived(id, message)
    local g = Goal.Get()
    local area = ns.QuestData.DungeonArea(id)
    local names, rest = {}, {}
    for _, other in ipairs(g.list) do
        if ns.QuestData.DungeonArea(other) == area then
            names[#names + 1] = Goal.Name(other) or L["the dungeon"]
        else
            rest[#rest + 1] = other
        end
    end
    if #names == 0 then return end -- already off the list: the route still shows it until the next plan is in
    g.list = rest
    listShrunk(g, message:format(joinNames(names)))
end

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
        if id then arrived(id, L["entered %s: good luck!"]) end
        return
    end
    local leg = ns.Route.Next()
    if not (leg and leg.stop.kind == "entrance") then return end
    local d = ns.Legs.DistanceTo(leg.cand)
    if d and d <= math.max(ENTRANCE_REACH, ns.Settings:Get("arrivalDistance")) then
        arrived(leg.stop.areaId, L["at the entrance of %s, with everything ready: good luck!"])
    end
end

---What a goal state's quests are doing: a change means taken, finished or handed in. Shared with Zone.
function Goal.SignatureOf(st, inLog)
    if not st then return "" end
    local parts = {}
    inLog = inLog or ns.QuestLog.InLogSet()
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

function Goal.Signature(inLog) return Goal.SignatureOf(Goal.state, inLog) end

-- A dungeon picked before it was split into wings becomes all of its wings.
function Goal.SplitWings()
    local g = Goal.Get()
    if not g then return end
    local list = {}
    for _, id in ipairs(g.list) do
        for _, w in ipairs(ns.QuestData.WINGS[id] or { { id = id } }) do
            if not ns.Util.IndexOf(list, w.id) then list[#list + 1] = w.id end
        end
    end
    g.list = list
end

ns.On("LOGIN", function()
    Goal.SplitWings()
    ns.NewTicker(CHECK_EVERY, checkArrival)
end)

return Goal
