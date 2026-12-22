-- Owns the current route: decides when to plan, runs the solver in a coroutine spread over frames,
-- and fires "ROUTE_UPDATED" (route or nil).
local _, ns = ...
local L = ns.L

local Route = { current = nil }
ns.Route = Route

-- Costs are seconds. A boat or zeppelin trip includes the wait and getting to the dock.
Route.HEARTH_COST = 20
Route.CONTINENT_COST = 300
-- The objective area you're working in stays first unless another order saves more than this.
Route.HOLD_SLACK = 45
-- A re-plan keeps the previous order unless another saves more than this, so the route doesn't
-- reshuffle over a few seconds.
Route.SEED_SLACK = 20
-- CPU milliseconds one solve may spend improving its order (spread over frames).
Route.SOLVE_LIMIT_MS = 1000
local AREA_SLACK = 20 -- yd past an area's radius that still count as in it
local FRAME_BUDGET_MS = 8

local S, QL = ns.Settings, ns.QuestLog
local solving = false
-- What the last plan (or quest log change) saw, to tell what changed since: signatures of the ready,
-- unticked (hidden) and open quests, of their progress and of the goals' quests. force: the quests
-- the goals always route, { [questId] = true }, their quests in the log.
local seen = { ready = nil, readySet = {}, hidden = nil, open = nil, progress = nil,
    goal = "", goalActive = false, force = {} }

local solveFrame = CreateFrame("Frame")

local function cancelSolve()
    if solving then
        solveFrame:SetScript("OnUpdate", nil)
        solving = false
    end
    ns.Solver.Yield = nil
end

-- Progress of the current run: from a route appearing until it is empty, or a /reload.
-- done: oldest first, { key, name, quests = {titles}, objective?, questID?, at }. Times are GetTime().
local KEEP_DONE = 10 -- more than the tracker shows (UI/Tracker.lua MAX_DONE)
Route.progress = { done = {}, doneKeys = {}, turnedIn = 0, objectives = 0, xp = 0, money = 0,
    startedAt = nil, planned = 0 }

-- Quests skipped until /reload or "Restore skipped stops": questID -> title.
Route.userSkipped = {}
-- Pickups their quest giver didn't offer when you talked to it, until /reload: questID -> true.
Route.notOffered = {}

local function legCount(r) return r and #r.legs or 0 end

local function stopKeys(r)
    local keys = {}
    for i, leg in ipairs(r and r.legs or {}) do keys[i] = leg.stop.key end
    return keys
end

local running = false -- a run is on: see Route.progress

local warnedContinent = {}
-- `unsettled`: a plan follows (a conversation is open), so an empty route doesn't end the run yet.
local function publish(route, unsettled)
    unsettled = unsettled or (route ~= nil and #route.elsewhere > 0) -- the run goes on in the other zones
    for _, c in ipairs(route and route.flightsUnknownOn or {}) do
        if not warnedContinent[c] then
            warnedContinent[c] = true
            ns.Print(L["no %s flight points known for this character yet. The game only shows an addon which ones you have while a flight master's map is open, so open any flight master on %s once and the route will use them."]:format(c, c))
        end
    end
    local P = Route.progress
    local old = Route.current
    local starting = not running and legCount(route) > 0
    if starting then
        wipe(P.done)
        wipe(P.doneKeys)
        P.turnedIn, P.objectives, P.xp, P.money = 0, 0, 0, 0
        P.startedAt = GetTime()
    end
    if route and legCount(old) > 0 and legCount(route) > 0 and route ~= old then
        local ch = ns.Util.RouteChange(stopKeys(old), stopKeys(route))
        ch.prevTime = Route.RemainingTime()
        ch.prevStops = #old.legs
        ch.at = GetTime()
        route.change = ch
    end
    local finished = running and route and legCount(route) == 0 and not unsettled and P.turnedIn + P.objectives > 0
    if legCount(route) > 0 then running = true elseif not unsettled then running = false end
    Route.current = route
    if starting then P.planned = Route.RemainingTime() end
    if route and route.change then route.change.newTime = Route.RemainingTime() end
    ns.Fire("ROUTE_UPDATED", route)
    if finished then
        ns.Fire("ROUTE_COMPLETE", {
            quests = P.turnedIn, objectives = P.objectives, xp = P.xp, money = P.money,
            elapsed = P.startedAt and (GetTime() - P.startedAt) or 0, planned = P.planned,
        })
    end
end

local function addDone(entry)
    local done = Route.progress.done
    done[#done + 1] = entry
    if #done > KEEP_DONE then table.remove(done, 1) end
end

local function stopFor(r, questID)
    for _, leg in ipairs(r.legs) do
        for _, q in ipairs(leg.stop.quests) do
            if q.questID == questID then return leg.stop, q end
        end
    end
end

-- Quests the route didn't hold still count towards the run. Outside a run nothing is counted, so a
-- finished run's totals stay as its summary said.
local function recordTurnIn(questID, xp, money)
    local r = Route.current
    if not (questID and running) then return end
    local P = Route.progress
    local cx, cm = QL.Rewards(questID)
    P.turnedIn = P.turnedIn + 1
    P.xp = P.xp + ((tonumber(xp) or 0) > 0 and xp or cx)
    P.money = P.money + ((tonumber(money) or 0) > 0 and money or cm)
    local stop, q = stopFor(r, questID)
    if stop then
        local last = P.done[#P.done]
        if not (last and last.key == stop.key) then
            last = { key = stop.key, name = stop.name, quests = {} }
            addDone(last)
        end
        last.quests[#last.quests + 1] = q.title
        last.at = GetTime()
    end
    ns.Fire("PROGRESS_UPDATED")
end

local function recordObjectives()
    local r = Route.current
    if not r then return end
    local P = Route.progress
    for _, leg in ipairs(r.legs) do
        local st = leg.stop
        if st.kind == "objective" and not P.doneKeys[st.key] then
            local now = QL.ObjectiveNow(st.quest.questID, st.objIndex)
            if now and now.done then
                P.doneKeys[st.key] = true
                P.objectives = P.objectives + 1
                local entry = { key = st.key, name = st.name, quests = { st.quest.title }, objective = true,
                    questID = st.quest.questID, at = GetTime() }
                addDone(entry)
                ns.Fire("OBJECTIVE_DONE", entry)
            end
        end
    end
end

function Route.Counts()
    local leftQ, leftO = 0, 0
    local r = Route.current
    if r then
        for _, leg in ipairs(r.legs) do
            if leg.stop.kind == "objective" then leftO = leftO + 1 else leftQ = leftQ + #leg.stop.quests end
        end
    end
    return Route.progress.turnedIn, leftQ, Route.progress.objectives, leftO
end

function Route.Clear()
    cancelSolve()
    if Route.current then publish(nil) end
end

local function insideArea(cand, x, y, inst, slack)
    if not cand.area or cand.inst ~= inst then return false end
    local dx, dy = cand.x - x, cand.y - y
    return dx * dx + dy * dy <= ((cand.radius or 0) + slack) ^ 2
end

-- The stop's area you're in, as a candidate index; areas can overlap, so the nearest middle.
local function areaAt(st, p)
    local best, near
    for k, c in ipairs(st.cands) do
        if insideArea(c, p.x, p.y, p.inst, AREA_SLACK) then
            local d = (c.x - p.x) ^ 2 + (c.y - p.y) ^ 2
            if not near or d < near then best, near = k, d end
        end
    end
    return best
end

-- Overlapping areas score nearly the same, so a small change in costs would send you off half-done
-- work: the solver's `prefer` for the objective you're in, one you have started, else the route's
-- current first stop. Nil when you're in neither.
local function heldStop(input)
    local current = Route.Next()
    local held, heldRank
    for i, st in ipairs(input.stops) do
        local k = st.kind == "objective" and areaAt(st, input.start)
        if k then
            local first = current ~= nil and current.stop.key == st.key
            local done = (st.have or 0) / (st.need or 1)
            local rank
            if done > 0 then rank = first and 3 or 1 + done elseif first then rank = 0 end
            if rank and (not heldRank or rank > heldRank) then
                held, heldRank = { stop = i, cand = k, slack = Route.HOLD_SLACK }, rank
            end
        end
    end
    return held
end

local function walkTime(a, b)
    if not (a and b) or a.inst ~= b.inst then return nil end
    return ns.Flights.WalkTime(a, b)
end

local function copyOf(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

local function append(to, from)
    for _, v in ipairs(from or {}) do to[#to + 1] = v end
    return to
end

local function stopKind(st)
    if #st.quests == 0 then return "pickup" end
    for _, q in ipairs(st.quests) do if not q.objectives then return "turnin" end end
    return "pending"
end

-- One { questID, title, reason = zone name } per quest, for the tracker's note.
local function elsewhereQuests(list)
    local out, listed = {}, {}
    for _, e in ipairs(list) do
        local id = e.quest.questID
        if not listed[id] then
            listed[id] = true
            out[#out + 1] = { questID = id, title = e.quest.title, reason = ns.Zone.Name(ns.QuestData.ZoneMap(e.map)) }
        end
    end
    return out
end

-- The route to publish, from a plan (see Planning below) and its solved legs.
local function buildResult(plan, input, legs, total, method, objLeft)
    local out = {}
    local prev = input.start
    local stops = input.stops
    local D = ns.Solver.CostFn(input)
    for _, leg in ipairs(legs) do
        local stop = stops[leg.stop]
        local cand = stop.cands[leg.cand]
        local from = (leg.viaHearth and input.hearth) or prev
        local steps = input.explain and input.explain(from, cand) or nil
        local entry = { stop = stop, cand = cand, viaHearth = leg.viaHearth, cost = leg.cost, steps = steps }
        if steps then
            for _, st in ipairs(steps) do
                if st.kind ~= "walk" and not entry.transit then entry.transit = st end
                if st.kind == "flight" and not entry.flight then entry.flight = st end
            end
        end
        if leg.viaHearth and leg.cost then
            local direct = D(prev, cand)
            if direct and direct > leg.cost then entry.hearthSaves = direct - leg.cost end
        elseif entry.transit and leg.cost then
            local walk = walkTime(from, cand)
            if walk and walk > leg.cost then entry.travelSaves = walk - leg.cost end
        end
        -- An open quest's turn-in right after (or before) a stop at the same NPC: one stop.
        local last = out[#out]
        if last and stop.fkey and last.stop.fkey == stop.fkey and not leg.viaHearth then
            local merged = copyOf(last.stop)
            merged.quests = append(copyOf(last.stop.quests), stop.quests)
            -- Quests picked up there too (the dungeon goal): the stop is a turn-in that also picks up.
            if last.stop.pickups or stop.pickups then
                merged.pickups = append(copyOf(last.stop.pickups or {}), stop.pickups)
            end
            merged.goal = merged.goal or stop.goal
            merged.goalAreas = merged.goalAreas or stop.goalAreas
            merged.zoneGoal = merged.zoneGoal or stop.zoneGoal
            if last.stop.kind == "pickup" or (stop.kind ~= "pending" and stop.kind ~= "pickup") then
                merged.key = stop.key
            end
            merged.kind = stopKind(merged)
            last.stop = merged
            last.cost = (last.cost or 0) + (leg.cost or 0)
        else
            out[#out + 1] = entry
        end
        prev = cand
    end
    -- Continents on this route where no flight point is known yet (see Flights.UnknownContinent).
    local unseen, seenInst = {}, {}
    local function check(p)
        if p and p.inst and not seenInst[p.inst] then
            seenInst[p.inst] = true
            local name = ns.Flights.UnknownContinent(p.inst)
            if name then unseen[#unseen + 1] = name end
        end
    end
    check(input.start)
    for _, leg in ipairs(out) do check(leg.cand) end
    local userSkipped = {}
    for id, title in pairs(Route.userSkipped) do userSkipped[#userSkipped + 1] = { questID = id, title = title } end
    table.sort(userSkipped, function(a, b) return a.questID < b.questID end)
    return {
        flightsUnknownOn = unseen, userSkipped = userSkipped,
        legs = out, total = total, method = method, unknown = plan.unknown, skipped = plan.skipped,
        hearth = input.hearth, hearthWhy = input.hearthWhy, start = input.start,
        reason = plan.reason, quiet = plan.quiet, plannedAt = GetTime(), mode = plan.mode,
        hidden = plan.only and {} or plan.hidden, openHidden = plan.openHidden, objLeft = objLeft or {}, xpAverage = input.xpAverage,
        fixedFirstKey = plan.fixedFirstKey, goal = plan.goal, zone = plan.zone,
        onlyZone = plan.onlyZone and ns.Zone.Name(plan.onlyZone), elsewhere = elsewhereQuests(plan.elsewhere),
    }
end

-- The dungeonOnly or zoneOnly setting, once that goal's quests are known.
local function onlyGoal()
    local g, z = ns.Goal.state, ns.Zone.state
    return (S:Get("dungeonOnly") and g ~= nil and not g.loading) or (S:Get("zoneOnly") and z ~= nil and not z.loading) or false
end

-- The quests the goals always route (see seen.force), and those only the zone goal routes.
local function goalForce()
    local g, z = ns.Goal.state, ns.Zone.state
    local gf, zf = g and g.force or {}, z and z.force or {}
    if not next(zf) then return gf, {} end
    local both, zoneOnly = {}, {}
    for id in pairs(gf) do both[id] = true end
    for id in pairs(zf) do
        both[id] = true
        if not gf[id] then zoneOnly[id] = true end
    end
    return both, zoneOnly
end

-- With a goal, the quest log's size matters too: it decides how many pickups fit.
local function goalSignature(inLog, count)
    if not inLog then inLog, count = QL.InLogSet() end
    return ns.Goal.Signature(inLog) .. "|" .. ns.Zone.Signature(inLog) .. "|" .. count
end

local function onlyIn(list, set)
    local out = {}
    for _, q in ipairs(list) do if set[q.questID] then out[#out + 1] = q end end
    return out
end

-- The open quests the route looks at: every one, or with objectives "off" (or dungeonOnly) only
-- the dungeon goal's (force), so progress in other quests doesn't plan again.
local function routedOpen(mode, force, only)
    if mode ~= "off" and not only then return QL.GetOpen(force) end
    if not next(force) then return {}, {} end
    return onlyIn((QL.GetOpen(force)), force), {}
end

-- The previous route's order as stop indices of a new input, for the solver's seed.
local function seedFrom(old, stops)
    if not old or #old.legs == 0 then return nil end
    local index = {}
    for i, st in ipairs(stops) do index[st.key] = i end
    local seed = {}
    for _, leg in ipairs(old.legs) do
        local i = index[leg.stop.key]
        if i then seed[#seed + 1] = i end
    end
    return #seed > 0 and seed or nil
end

-- Pickups at an NPC you also turn quests in to (or pick others up from) are one stop for the
-- solver, not several.
local function mergePickups(stops, pickups)
    local byKey = {}
    for _, st in ipairs(stops) do if st.fkey then byKey[st.fkey] = st end end
    for _, p in ipairs(pickups) do
        local st = byKey[p.fkey]
        if st then
            st.pickups = append(st.pickups or {}, p.pickups)
            st.goal, st.goalAreas, st.zoneGoal = st.goal or p.goal, st.goalAreas or p.goalAreas, st.zoneGoal or p.zoneGoal
        else
            stops[#stops + 1] = p
            byKey[p.fkey] = p
        end
    end
end

-- The currentZoneOnly setting: the zone the route is kept to. It stays the same between plans until
-- you have settled in another (see zoneCrossed), so a walk along a border doesn't flip the route.
local ZONE_SETTLE = 5 -- s
local filterZone, enteredZone, enteredAt
local followZone -- the next plan takes the zone you're in (at sea: keeps the last one)

local function zoneFilter()
    if not S:Get("currentZoneOnly") then filterZone = nil
    elseif followZone or not filterZone then filterZone = ns.Zone.Standing() or filterZone end
    followZone = false
    return filterZone
end

local function zoneCrossed()
    local here = S:Get("currentZoneOnly") and Route.current and ns.Zone.Standing()
    if not here or here == filterZone then enteredZone = nil; return false end
    if here ~= enteredZone then enteredZone, enteredAt = here, GetTime() end
    return GetTime() - enteredAt >= ZONE_SETTLE
end

-- The stops in one zone, each with only its places there. A goal's stops stay wherever they are.
-- Quests left out are added to elsewhere ({ quest, map }).
local function keepZone(stops, zone, force, elsewhere)
    if not zone then return stops end
    local out = {}
    for _, st in ipairs(stops) do
        local goal = st.pickups ~= nil
        for _, q in ipairs(st.quests) do goal = goal or force[q.questID] end
        local cands = goal and st.cands or ns.Stops.InZone(st.cands, zone)
        if #cands > 0 then
            st.cands = cands
            out[#out + 1] = st
        else
            for _, q in ipairs(st.quests) do elsewhere[#elsewhere + 1] = { quest = q, map = st.cands[1].map } end
        end
    end
    return out
end

-- Planning --------------------------------------------------------------------------------
-- A plan is a table the steps below fill in: { reason, quiet, fixedFirstKey, old (the route to stay close
-- to), mode, only (just the goals' quests), x, y, inst (the player), goal, goalStops, entrances,
-- zone, zoneStops, force, zoneForce (the quests only the zone goal forces), ready, hidden, open,
-- openHidden, stops, unknown, skipped, onlyZone (the zone to keep to, or nil), elsewhere (the
-- quests that leaves out: { quest, map }) }.

local function sameLog(player)
    local inLog, count = QL.InLogSet()
    if count ~= player.count then return false end
    for id in pairs(inLog) do if not player.inLog[id] then return false end end
    return true
end

-- Looking through the goals' quests may take several frames. What others see (the goals' state, seen)
-- changes only after that, in one go with the rest of the plan's reading, so a quest log change in
-- between is compared with the last plan and not with half of this one.
local function readGoals(plan)
    local player, dungeons, zone
    seen.goalActive = false -- a new goal has no state yet to compare a quest log change with
    repeat
        player = ns.Goal.NewPlayer()
        dungeons, zone = ns.Goal.Read(player), ns.Zone.Read(player)
    until sameLog(player) -- a quest taken or handed in meanwhile: look again
    plan.goal, plan.goalStops, plan.entrances = ns.Goal.Build(plan.inst, player, dungeons)
    local used = 0
    for _, st in ipairs(plan.goalStops) do used = used + #st.pickups end
    plan.zone, plan.zoneStops = ns.Zone.Build(plan.x, plan.y, plan.inst, player, plan.goal and plan.goal.questFor, used, zone)
    plan.force, plan.zoneForce = goalForce()
    seen.force = plan.force
    seen.goal = goalSignature(player.inLog, player.count)
    seen.goalActive = plan.goal ~= nil or plan.zone ~= nil
end

local function readReady(force)
    local ready, set, hidden = QL.GetReady(force)
    seen.ready, seen.readySet, seen.hidden = QL.Signature(ready), set, QL.Signature(hidden)
    return ready, hidden
end

local function readOpen(plan)
    plan.open, plan.openHidden = routedOpen(plan.mode, plan.force, plan.only)
    seen.open = QL.OpenSignature(plan.open) .. "|" .. QL.Signature(plan.openHidden)
    seen.progress = QL.ProgressSignature(plan.open)
end

-- After the signatures are taken, so skipping does not look like a quest log change.
local function dropSkipped(plan)
    if next(Route.userSkipped) then
        local function keep(list)
            local out = {}
            for _, q in ipairs(list) do if not Route.userSkipped[q.questID] then out[#out + 1] = q end end
            return out
        end
        plan.ready, plan.open = keep(plan.ready), keep(plan.open)
    end
    if plan.only then plan.ready = onlyIn(plan.ready, plan.force) end
end

-- The entrances come after every other stop; in the order the dungeons were picked, unless the
-- dungeonOrder setting lets the solver choose.
local function withEntrances(list, entrances)
    if #entrances == 0 then return list end
    local picked = S:Get("dungeonOrder") ~= "fastest"
    local out = copyOf(list)
    for k, entrance in ipairs(entrances) do
        local e, after = copyOf(entrance), {}
        for i = 1, #list do after[i] = i end
        if picked and k > 1 then after[#after + 1] = #list + k - 1 end
        e.after = after
        out[#out + 1] = e
    end
    return out
end

-- Gives the input its stops, with what depends on their indices.
local function setStops(plan, input, stops)
    input.stops = withEntrances(stops, plan.entrances)
    input.fixedFirst = nil
    if plan.fixedFirstKey then
        for i, st in ipairs(input.stops) do if st.key == plan.fixedFirstKey then input.fixedFirst = i end end
    end
    input.seed = seedFrom(plan.old, input.stops)
end

-- Counts only the time spent in the solve itself, not the frames in between. (Never negative:
-- another addon can reset the profile timer.)
local function newClock()
    local clock = { spent = 0, frameStart = 0 }
    function clock.frame() return math.max(0, debugprofilestop() - clock.frameStart) end
    function clock.read() return clock.spent + clock.frame() end
    return clock
end

local function solverInput(plan, clock)
    local hearth, hearthWhy = ns.Hearth.GetUsable()
    local cost, explain = ns.Flights.MakeCost(Route.CONTINENT_COST)
    Route.costFn = cost
    local input = {
        start = { x = plan.x, y = plan.y, inst = plan.inst },
        hearth = hearth, hearthWhy = hearthWhy,
        hearthCost = Route.HEARTH_COST, continentCost = Route.CONTINENT_COST,
        cost = cost, explain = explain,
        clock = clock.read, timeLimit = Route.SOLVE_LIMIT_MS, seedSlack = Route.SEED_SLACK,
    }
    setStops(plan, input, plan.stops)
    return input
end

-- The plan's stops plus the chosen objectives; each turn-in waits for its quest's objectives.
local function withObjectives(plan, chosen)
    local all = copyOf(plan.stops)
    for _, c in ipairs(chosen) do
        local objIdx = {}
        for _, st in ipairs(c.stops) do
            local copy = copyOf(st)
            copy.detour = c.detour
            copy.xpPerMin, copy.chainXp, copy.chainName = c.xpPerMin, c.chainXp, c.chainName
            copy.chosenBy = c.forced and "goal" or plan.mode
            if c.forced then
                local area = plan.goal and plan.goal.questFor[c.group.quest.questID]
                if area then
                    copy.goal = plan.goal.names[area] or plan.goal.name
                    copy.goalAreas = { area }
                elseif plan.zone then
                    copy.zoneGoal = plan.zone.name
                end
            end
            all[#all + 1] = copy
            if st.kind == "pending" then copy.after = objIdx else objIdx[#objIdx + 1] = #all end
        end
    end
    return all
end

-- The turn-ins first, then again with the objectives worth adding to them.
---@return table input, table legs, number total, string method, table objLeft
local function solve(plan, input)
    local groups, objLeft = {}, {}
    if #plan.open > 0 then
        local zoneGoal = plan.zone and next(plan.zoneForce) and { map = plan.zone.map, quests = plan.zoneForce }
        groups, objLeft = ns.Objectives.Build(plan.open, plan.inst, plan.force, plan.onlyZone, plan.elsewhere, zoneGoal or nil)
    end
    local legs, total, method = {}, 0, "empty"
    -- The first solve only helps choose objectives: a quarter of the time.
    if #groups > 0 then input.timeLimit = Route.SOLVE_LIMIT_MS / 4 end
    if #input.stops > 0 then legs, total, method = ns.Solver.Solve(input) end
    if #groups == 0 then return input, legs, total, method, objLeft end

    local chosen, turnedDown, xpAverage = ns.Objectives.Select(input, legs, groups, plan.mode, S:Get("objectiveDetour") * 60)
    input.xpAverage = xpAverage
    for _, l in ipairs(turnedDown) do objLeft[#objLeft + 1] = l end
    if #chosen == 0 then return input, legs, total, method, objLeft end

    local full = copyOf(input)
    full.timeLimit = Route.SOLVE_LIMIT_MS
    setStops(plan, full, withObjectives(plan, chosen))
    if not full.fixedFirst then full.prefer = heldStop(full) end
    legs, total, method = ns.Solver.Solve(full)
    return full, legs, total, method, objLeft
end

local function finish(plan, input, legs, total, method, objLeft)
    local result = buildResult(plan, input, legs, total, method, objLeft)
    ns.Debug(("planned (%s): %d stops, %ds, %s"):format(plan.reason or "?", #legs, total, method))
    publish(result)
    ns.Goal.AfterPlan(plan.goal)
    ns.Zone.AfterPlan(plan.zone, plan.nextZone)
end

-- The whole plan, in a coroutine: solve's results, or nothing without a position to plan from.
local function makePlan(plan, clock)
    readGoals(plan)
    plan.ready, plan.hidden = readReady(plan.force)
    if not plan.x then return nil end
    plan.only = onlyGoal()
    readOpen(plan)
    dropSkipped(plan)

    plan.stops, plan.unknown, plan.skipped = ns.Stops.Build(plan.ready, plan.inst)
    mergePickups(plan.stops, plan.goalStops)
    mergePickups(plan.stops, plan.zoneStops)
    plan.onlyZone, plan.elsewhere = zoneFilter(), {}
    plan.stops = keepZone(plan.stops, plan.onlyZone, plan.force, plan.elsewhere)
    ns.Solver.MaybeYield()
    local input, legs, total, method, objLeft = solve(plan, solverInput(plan, clock))
    -- Looks through every zone, so here and not in Zone.AfterPlan.
    if plan.zone and plan.zone.nothing then plan.nextZone = ns.Zone.Next(plan.zone.map) end
    return input, legs, total, method, objLeft
end

-- Runs work() within the frame budget, over as many frames as it needs, then done(its results).
local function solveOverFrames(clock, work, done)
    local co = coroutine.create(work)
    local function yieldHook()
        if clock.frame() > FRAME_BUDGET_MS then coroutine.yield() end
    end
    local function step()
        clock.frameStart = debugprofilestop()
        ns.Solver.Yield = yieldHook
        local ok, input, legs, total, method, objLeft = coroutine.resume(co)
        clock.spent = clock.read()
        ns.Solver.Yield = nil
        if not ok then
            cancelSolve()
            ns.ReportError(input)
        elseif coroutine.status(co) == "dead" then
            cancelSolve()
            done(input, legs, total, method, objLeft)
        end
    end
    solving = true
    solveFrame:SetScript("OnUpdate", ns.SafeUpdate(step))
    step() -- small routes finish right away
end

---A plan the player asked for: the best order from scratch, not one kept close to the last.
function Route.Replan(reason)
    followZone = true
    Route.Plan(reason, { fresh = true })
end

---@param reason string for /qr debug only
---@param opts table? { fixedFirstKey = key of the stop to go to first, fresh = bool (from scratch, not
---  close to the last route), quiet = bool (the player changed a stop or quest, so a new next stop is
---  no news to them) }
function Route.Plan(reason, opts)
    opts = opts or {}
    if not S:Get("enabled") then Route.Clear(); return end
    -- Mid-flight positions are not useful; plan again on landing.
    Route.waitingForLanding = ns.Flights.OnTaxi() and true or false
    if Route.waitingForLanding then return end
    -- Questie is still loading (or missing); DATA_READY plans once it is there.
    Route.waitingForData = not ns.QuestData.ready
    if Route.waitingForData then return end

    local plan = { reason = reason, quiet = opts.quiet, fixedFirstKey = opts.fixedFirstKey, old = not opts.fresh and Route.current or nil,
        mode = S:Get("objectives") }
    plan.x, plan.y, plan.inst = ns.HBD:GetPlayerWorldPosition()
    -- Inside an instance the client gives no position; keep the old route and retry later.
    Route.waitingForPosition = not plan.x
    if Route.waitingForPosition then ns.Debug("cannot plan here (no player position); will retry after zoning") end
    cancelSolve()
    local clock = newClock()
    solveOverFrames(clock, function() return makePlan(plan, clock) end, function(input, ...)
        if input then
            finish(plan, input, ...)
        else
            ns.Fire("PROGRESS_UPDATED") -- no new route, but the goals' lines may have changed
        end
    end)
end

function Route.Refine()
    if not S:Get("enabled") or not Route.current then return end
    if solving then ns.After(2, Route.Refine); return end
    Route.Plan(ns.Walks.REFINE_REASON, { fixedFirstKey = Route.current.fixedFirstKey })
end

function Route.Prune(readySet)
    local r = Route.current
    if not r then return end
    local inLog = QL.InLogSet()
    local legs = {}
    for _, leg in ipairs(r.legs) do
        local qs = {}
        local st = leg.stop
        if st.kind == "objective" then
            local now = QL.ObjectiveNow(st.quest.questID, st.objIndex)
            if now and not now.done then legs[#legs + 1] = leg end
        elseif st.kind == "entrance" then
            legs[#legs + 1] = leg
        else
            for _, q in ipairs(st.quests) do
                -- A pending turn-in stays while its quest is still in the log.
                if readySet[q.questID] or (q.objectives and inLog[q.questID]) then qs[#qs + 1] = q end
            end
            -- A pickup stays until the quest is taken (or done).
            local pk = {}
            for _, q in ipairs(st.pickups or {}) do
                if not inLog[q.questID] and not ns.Goal.Completed(q.questID) then pk[#pk + 1] = q end
            end
            if #qs > 0 or #pk > 0 then
                leg.stop.quests = qs
                if st.pickups then leg.stop.pickups = pk end
                leg.stop.kind = stopKind(leg.stop)
                legs[#legs + 1] = leg
            end
        end
    end
    r.legs = legs
    r.elsewhere = onlyIn(r.elsewhere, inLog)
    publish(r, Route.Talking())
end

function Route.Next()
    local r = Route.current
    return r and r.legs[1] or nil
end

-- Where to head for a leg right now, and true when that is the flight point you are landing at.
local function navPoint(leg)
    local landing = ns.Flights.InFlightTo()
    if landing and leg == Route.Next() then return landing, true end
    local t = leg.transit
    if t then return t.from, false end
    return leg.cand, false
end

---NavTarget without the label, for callers that run often.
function Route.NavPoint(leg)
    return (navPoint(leg))
end

---Where to head right now: the departure flight master on a flight leg, else the stop.
---@return table point, string label
function Route.NavTarget(leg)
    local p, landing = navPoint(leg)
    if landing then return p, L["Landing at %s"]:format(p.name) end
    local t = leg.transit
    if t then
        if t.kind == "flight" then return p, L["Flight master, %s"]:format(t.from.name) end
        return p, (t.kind == "zeppelin" and L["Zeppelin to %s, at %s"] or L["Boat to %s, at %s"]):format(t.to.name, t.from.name)
    end
    if leg.stop.kind == "objective" then
        local now = QL.ObjectiveNow(leg.stop.quest.questID, leg.stop.objIndex)
        return p, leg.stop.name .. ns.Util.ProgressText(now)
    end
    return p, leg.stop.name
end

function Route.WorkTime(leg)
    local st = leg.stop
    if st.kind ~= "objective" then return 0 end
    local now = QL.ObjectiveNow(st.quest.questID, st.objIndex)
    if now and now.need then return math.max(1, now.need - (now.have or 0)) * S:Get("objectiveSeconds") end
    return st.work or 0
end

-- Leg times are asked for often while nothing changed, so they are kept until you move or take off,
-- your speed changes, or QL.version or ns.generation does.
local memo = {}
local function memoFresh()
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    local landing, speed = ns.Flights.InFlightTo(), ns.Flights.GroundSpeed()
    local v, gen = QL.version, ns.generation
    local m = memo
    if m.px ~= px or m.py ~= py or m.pinst ~= pinst or m.landing ~= landing or m.speed ~= speed
        or m.version ~= v or m.gen ~= gen then
        m.px, m.py, m.pinst, m.landing, m.speed, m.version, m.gen = px, py, pinst, landing, speed, v, gen
        m.leg1, m.leg1Time, m.legs, m.remaining = nil, nil, nil, nil
    end
end

local function legTime(leg, index)
    local travel = leg.cost or 0
    if index == 1 and Route.costFn and not leg.viaHearth then
        local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
        local landing = ns.Flights.InFlightTo()
        if landing then
            local rest = 0
            if px and pinst == landing.inst then
                local dx, dy = landing.x - px, landing.y - py
                rest = math.sqrt(dx * dx + dy * dy) / ns.Flights.FLIGHT_SPEED
            end
            local ok, c = pcall(Route.costFn, landing, leg.cand)
            if ok and c then travel = rest + c end
        elseif px then
            -- On foot along a measured path: what is left of it. Otherwise priced from here.
            local _, yards
            if not leg.transit then _, yards = ns.Walks.Steer(leg.cand, px, py, pinst) end
            if yards then
                travel = yards / ns.Flights.GroundSpeed()
            else
                local ok, c = pcall(Route.costFn, { x = px, y = py, inst = pinst }, leg.cand)
                if ok and c then travel = c end
            end
        end
        -- Inside an objective area there is nothing left to travel.
        if px and insideArea(leg.cand, px, py, pinst, 0) then travel = 0 end
    end
    return travel + Route.WorkTime(leg)
end

---Seconds for one leg, travel plus objective work. Only leg 1 is priced live from where you stand.
function Route.LegTime(leg, index)
    if index ~= 1 then return legTime(leg, index) end
    memoFresh()
    if memo.leg1 ~= leg then memo.leg1, memo.leg1Time = leg, legTime(leg, 1) end
    return memo.leg1Time
end

function Route.RemainingTime()
    local r = Route.current
    if not r then return 0 end
    memoFresh()
    if memo.legs ~= r.legs then
        local t = 0
        for i, leg in ipairs(r.legs) do t = t + Route.LegTime(leg, i) end
        memo.legs, memo.remaining = r.legs, t
    end
    return memo.remaining
end

function Route.Skip(stop)
    if not stop then return end
    if stop.kind == "objective" and stop.quest then
        Route.userSkipped[stop.quest.questID] = stop.quest.title
    end
    for _, q in ipairs(stop.quests or {}) do Route.userSkipped[q.questID] = q.title end
    for _, q in ipairs(stop.pickups or {}) do Route.userSkipped[q.questID] = q.title end
    Route.Plan("skipped a stop", { quiet = true })
end

function Route.SkipQuest(questID, title)
    Route.userSkipped[questID] = title or "?"
    Route.Plan("skipped a quest", { quiet = true })
end

function Route.UnskipQuest(questID)
    Route.userSkipped[questID] = nil
    Route.Plan("restored a skipped quest", { quiet = true })
end

function Route.StopOf(questID)
    local r = Route.current
    if not r then return nil end
    for i, leg in ipairs(r.legs) do
        local st = leg.stop
        if st.kind == "objective" and st.quest.questID == questID then return i end
        for _, q in ipairs(st.quests) do if q.questID == questID then return i end end
        for _, q in ipairs(st.pickups or {}) do if q.questID == questID then return i end end
    end
    return nil
end

function Route.Unskip()
    wipe(Route.userSkipped)
    Route.Plan("restored skipped stops", { quiet = true })
end

function Route.HasSkipped()
    return next(Route.userSkipped) ~= nil
end

-- The quests auto turn-in takes. Those waiting in other zones count: you can reach their finisher
-- before the route has followed you there.
function Route.QuestSet()
    local set = {}
    local r = Route.current
    if r then
        for _, q in ipairs(r.elsewhere) do set[q.questID] = true end
        for _, leg in ipairs(r.legs) do
            for _, q in ipairs(leg.stop.quests) do set[q.questID] = true end
        end
    end
    return set
end

function Route.SetNext(stopKey)
    Route.Plan("manual next stop", { quiet = true, fixedFirstKey = stopKey })
end

-- Change detection -----------------------------------------------------------------------

---True while a conversation window (gossip, quest, Immersion's) is open.
function Route.Talking()
    local function open(f) return f and f:IsVisible() end
    return open(GossipFrame) or open(QuestFrame) or open(ImmersionFrame) or false
end

-- Talking to an NPC, quests are taken and handed in in bursts: the route only drops what's done,
-- and plans once the window closes. `pending`: a reason to plan then, or true to look again.
local pending

local function onQuestsChanged()
    if not S:Get("enabled") then return end
    local force = seen.force
    local ready, set, hidden = QL.GetReady(force)
    if Route.Talking() then
        pending = pending or true
        recordObjectives() -- before the prune drops them
        Route.Prune(set)
        return
    end
    local sig = QL.Signature(ready)
    local hiddenSig = QL.Signature(hidden)

    -- The goals: taking, finishing or handing in one of their quests plans again.
    if seen.goalActive then
        local goalSig = goalSignature()
        if goalSig ~= seen.goal then
            seen.goal = goalSig
            recordObjectives()
            Route.Plan("goal quests changed")
            return
        end
    end

    -- Open quest objectives: finishing one (or adding, dropping, ticking a quest) re-plans; a kill
    -- that only moves a count refreshes the displays.
    if S:Get("objectives") ~= "off" or seen.goalActive then
        local open, openHidden = routedOpen(S:Get("objectives"), force, onlyGoal())
        local openSig = QL.OpenSignature(open) .. "|" .. QL.Signature(openHidden)
        local progressSig = QL.ProgressSignature(open)
        if openSig ~= seen.open then
            recordObjectives()
            seen.open = openSig
            if sig ~= seen.ready then seen.ready, seen.readySet = sig, set end
            seen.hidden = hiddenSig
            if S:Get("autoPlan") or Route.current then
                Route.Plan("objectives changed")
            else
                Route.Prune(set)
            end
            return
        elseif progressSig ~= seen.progress then
            seen.progress = progressSig
            ns.Fire("PROGRESS_UPDATED")
        end
    end
    if sig == seen.ready and hiddenSig == seen.hidden then return end

    -- Ticking or unticking a quest in the quest log: plan the route again with or without it.
    if hiddenSig ~= seen.hidden then
        seen.hidden = hiddenSig
        if S:Get("autoPlan") or Route.current then
            Route.Plan("quest log ticks changed")
            return
        end
    end

    local added, removed = false, false
    for id in pairs(set) do if not seen.readySet[id] then added = true end end
    for id in pairs(seen.readySet) do if not set[id] then removed = true end end
    seen.ready, seen.readySet = sig, set

    if not S:Get("autoPlan") then
        if removed then Route.Prune(set) end
        return
    end
    if added or not Route.current then
        Route.Plan("quests became ready")
    elseif removed then
        if S:Get("replanOnTurnIn") then Route.Plan("turn-in") else Route.Prune(set) end
    end
end
local throttledQuestsChanged = ns.Throttle(0.5, onQuestsChanged)

---Plans once the conversation window closes (now, if none is open).
function Route.PlanAfterTalk(reason)
    if Route.Talking() then pending = reason else Route.Plan(reason) end
end

local function onTalkClosed()
    ns.After(1, function()
        if Route.Talking() or not pending then return end
        local why = pending
        pending = nil
        if why == true then onQuestsChanged() else Route.Plan(why) end
    end)
end

-- Settings that change what the route contains or how legs are priced.
local REPLAN_KEYS = {
    ["*"] = true, enabled = true, respectTracking = true, crossContinent = true, includeDungeons = true,
    currentZoneOnly = true,
    useHearth = true, useFlights = true, flightsAssumeAll = true, travelSpeed = true, walkFactor = true,
    walkingPaths = true,
    objectives = true, objectiveDetour = true, objectiveSeconds = true, objectiveSkipGroup = true,
    dungeonOrder = true, dungeonOnly = true, zoneAbove = true, zoneBelow = true, zoneOnly = true,
}

ns.On("LOGIN", function()
    ns.RegisterEvent("QUEST_LOG_UPDATE", throttledQuestsChanged)
    ns.RegisterEvent("QUEST_WATCH_LIST_CHANGED", throttledQuestsChanged)
    ns.RegisterEvent("QUEST_TURNED_IN", function(_, questID, xp, money)
        recordTurnIn(questID, xp, money)
        throttledQuestsChanged()
    end)
    -- A level gained can make a goal's quest available: plan again (UnitLevel catches up
    -- a moment after the event).
    ns.RegisterEvent("PLAYER_LEVEL_UP", function()
        ns.After(1, function()
            if S:Get("enabled") and (ns.Goal.Get() or ns.Zone.Get()) then Route.Plan("level up") end
        end)
    end)
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        ns.After(2, function()
            if not S:Get("enabled") then return end
            if Route.waitingForPosition or (not Route.current and S:Get("autoPlan")) then
                Route.Plan("entered world")
            end
        end)
    end)
    ns.RegisterEvent("GOSSIP_CLOSED", onTalkClosed)
    ns.RegisterEvent("QUEST_FINISHED", onTalkClosed)
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        if Route.waitingForPosition and S:Get("enabled") then
            followZone = true
            Route.Plan("zoned")
        end
    end)
    ns.After(3, function()
        if S:Get("enabled") and S:Get("autoPlan") then Route.Plan("login") end
    end)
end)

-- Re-plans when things move on without a quest log change: a new continent or (with
-- currentZoneOnly) zone, the far end of a crossing, or leaving an objective area (so a half-done
-- objective is weighed again from there).
local lastInst
local function checkProgress()
    if not S:Get("enabled") or ns.Flights.OnTaxi() then return end
    local px, py, inst = ns.HBD:GetPlayerWorldPosition()
    if not px then return end
    if lastInst and inst ~= lastInst and Route.current then
        lastInst = inst
        followZone = true
        Route.Plan("changed continent")
        return
    end
    lastInst = inst
    if zoneCrossed() then
        followZone = true
        Route.PlanAfterTalk("changed zone")
        return
    end
    local leg = Route.Next()
    if leg and leg.stop.kind == "objective" and leg.cand.inst == inst then
        if insideArea(leg.cand, px, py, inst, AREA_SLACK) then
            leg.entered = true
        elseif leg.entered and not insideArea(leg.cand, px, py, inst, 250) then
            leg.entered = false
            Route.Plan("left objective area")
            return
        end
    end
    local t = leg and leg.transit
    if t and t.kind ~= "flight" and t.to.inst == inst then
        local dx, dy = t.to.x - px, t.to.y - py
        if dx * dx + dy * dy < 80 * 80 then Route.Plan("crossed by " .. t.kind) end
    end
end

ns.On("LOGIN", function()
    ns.NewTicker(2, checkProgress)
end)

ns.On("DATA_READY", function()
    if S:Get("enabled") and (Route.waitingForData or Route.current or S:Get("autoPlan")) then Route.Plan("quest data ready") end
end)

ns.On("GOAL_CHANGED", function(event)
    if event == "ready" or not S:Get("enabled") then return end
    Route.Plan("goal changed")
end)

ns.On("DUNGEONS_READY", function()
    if S:Get("enabled") and (ns.Goal.Get() or ns.Zone.Get()) then Route.Plan("quest index read") end
end)

ns.On("FLIGHT_LANDED", function()
    followZone = true
    if S:Get("enabled") and (Route.waitingForLanding or Route.current) then Route.Plan("landed") end
end)

ns.On("FLIGHTS_CHANGED", function()
    if S:Get("enabled") and S:Get("useFlights") and Route.current then Route.Plan("learned flight points") end
end)

ns.On("HEARTH_USED", function()
    followZone = true
    if S:Get("enabled") and S:Get("autoPlan") and Route.current then Route.Plan("hearth used") end
end)

ns.On("SETTING_CHANGED", function(key)
    if not (REPLAN_KEYS[key] or S:Affects(key, "xpWeighting")) then return end
    if not S:Get("enabled") then Route.Clear(); return end
    if Route.current or S:Get("autoPlan") then Route.Plan("settings changed") end
end)
