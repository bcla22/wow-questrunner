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
-- Seconds a new route may wait for its first walk to be measured, so what is shown isn't a guess.
Route.MEASURE_LIMIT = 3
local AREA_SLACK = 20 -- yd past an area's radius that still count as in it
local FRAME_BUDGET_MS = 4 -- a frame at 144 Hz lasts 6.9 ms, and the game needs most of it

local S, QL = ns.Settings, ns.QuestLog
local copyOf = ns.Util.Copy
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

-- Quests skipped until /reload or "Restore skipped stops": questID -> title.
Route.userSkipped = {}
-- Pickups their quest giver didn't offer when you talked to it, until /reload: questID -> true.
Route.notOffered = {}

local function stopKeys(r)
    local keys = {}
    for i, leg in ipairs(r and r.legs or {}) do keys[i] = leg.stop.key end
    return keys
end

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
    local old = Route.current
    if route and old and route ~= old and #old.legs > 0 and #route.legs > 0 then
        local ch = ns.Util.RouteChange(stopKeys(old), stopKeys(route))
        ch.prevTime = ns.Legs.RemainingTime()
        ch.at = GetTime()
        route.change = ch
    end
    Route.current = route
    if route and route.change then route.change.newTime = ns.Legs.RemainingTime() end
    local summary = ns.Run.Follow(route, unsettled)
    ns.Fire("ROUTE_UPDATED", route)
    if summary then ns.Fire("ROUTE_COMPLETE", summary) end
end

-- A plan waiting for its first walk to be measured, and when it is shown regardless. The time carries
-- over to the plans that replace it, so one after another can't keep the route away.
local waiting, waitUntil

local function dropWaiting()
    waiting, waitUntil, Route.measuring = nil, nil, false
end

function Route.Clear()
    cancelSolve()
    local wasMeasuring = Route.measuring
    dropWaiting()
    if Route.current then publish(nil) elseif wasMeasuring then ns.Fire("PROGRESS_UPDATED") end
end

-- The stop's area you're in, as a candidate index; areas can overlap, so the nearest middle.
local function areaAt(st, p)
    local best, near
    for k, c in ipairs(st.cands) do
        if ns.Legs.InsideArea(c, p.x, p.y, p.inst, AREA_SLACK) then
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
    if not (a and b) or a.inst ~= b.inst or ns.Flights.NoWalk(a, b) then return nil end
    return ns.Flights.WalkTime(a, b)
end

local function append(to, from)
    for _, v in ipairs(from or {}) do to[#to + 1] = v end
    return to
end

-- Adds the pickups of another stop at the same NPC, and the goals they are for.
local function takePickups(into, from)
    if from.pickups then into.pickups = append(copyOf(into.pickups or {}), from.pickups) end
    into.goal = into.goal or from.goal
    into.goalAreas = into.goalAreas or from.goalAreas
    into.zoneGoal = into.zoneGoal or from.zoneGoal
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

-- The route to publish, from a solved plan (see Planning below).
local function buildResult(plan)
    local input = plan.input
    local out = {}
    local prev = input.start
    local stops = input.stops
    local D = ns.Solver.CostFn(input)
    for _, leg in ipairs(plan.legs) do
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
        -- The walk to the leg's first ride, or to the stop, as counted now: walks measured later change
        -- what the planner would count.
        local to = entry.transit and entry.transit.from or cand
        if from.inst == to.inst then
            entry.walk = { from = from, to = to, t = ns.Flights.PlannedWalk(from, to) }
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
            takePickups(merged, stop)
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
        legs = out, total = plan.total, method = plan.method, unknown = plan.unknown, skipped = plan.skipped,
        hearth = input.hearth, hearthWhy = input.hearthWhy, start = input.start,
        reason = plan.reason, refined = plan.refine, quiet = plan.quiet, plannedAt = GetTime(), mode = plan.mode,
        hidden = plan.only and {} or plan.hidden, openHidden = plan.openHidden, objLeft = plan.objLeft, xpAverage = input.xpAverage,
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
            takePickups(st, p)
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
-- A plan is a table the steps below fill in: { reason, quiet, refine, fixedFirstKey, old (the route to stay close
-- to), mode, only (just the goals' quests), x, y, inst (the player), goal, goalStops, entrances,
-- zone, zoneStops, force, zoneForce (the quests only the zone goal forces), ready, hidden, open,
-- openHidden, stops, unknown, skipped, onlyZone (the zone to keep to, or nil), elsewhere (the
-- quests that leaves out: { quest, map }), input (the solver's last), legs, total, method, objLeft
-- (objectives left out), nextZone }. Without a position to plan from there is no input.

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

local function openSignature(open, hidden)
    return QL.OpenSignature(open) .. "|" .. QL.Signature(hidden)
end

local function readOpen(plan)
    plan.open, plan.openHidden = routedOpen(plan.mode, plan.force, plan.only)
    seen.open = openSignature(plan.open, plan.openHidden)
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
local function solve(plan, input)
    local groups, objLeft = {}, {}
    if #plan.open > 0 then
        local zoneGoal = plan.zone and next(plan.zoneForce) and { map = plan.zone.map, quests = plan.zoneForce }
        groups, objLeft = ns.Objectives.Build(plan.open, plan.inst, plan.force, plan.onlyZone, plan.elsewhere, zoneGoal or nil)
    end
    plan.input, plan.legs, plan.total, plan.method, plan.objLeft = input, {}, 0, "empty", objLeft
    -- The first solve only helps choose objectives: a quarter of the time.
    if #groups > 0 then input.timeLimit = Route.SOLVE_LIMIT_MS / 4 end
    if #input.stops > 0 then plan.legs, plan.total, plan.method = ns.Solver.Solve(input) end
    if #groups == 0 then return end

    local chosen, turnedDown, xpAverage = ns.Objectives.Select(input, plan.legs, groups, plan.mode, S:Get("objectiveDetour") * 60)
    input.xpAverage = xpAverage
    for _, l in ipairs(turnedDown) do objLeft[#objLeft + 1] = l end
    if #chosen == 0 then return end

    local full = copyOf(input)
    full.timeLimit = Route.SOLVE_LIMIT_MS
    setStops(plan, full, withObjectives(plan, chosen))
    if not full.fixedFirst then full.prefer = heldStop(full) end
    plan.input = full
    plan.legs, plan.total, plan.method = ns.Solver.Solve(full)
end

-- Takes what's done out of a route, by the quest log now. Returns whether anything was.
local function dropDone(r, readySet)
    local dropped = false
    local inLog = QL.InLogSet()
    local legs = {}
    for _, leg in ipairs(r.legs) do
        local qs = {}
        local st = leg.stop
        if st.kind == "objective" then
            local now = QL.Progress(st)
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
                dropped = dropped or #qs < #st.quests or #pk < #(st.pickups or {})
                leg.stop.quests = qs
                if st.pickups then leg.stop.pickups = pk end
                leg.stop.kind = stopKind(leg.stop)
                legs[#legs + 1] = leg
            end
        end
    end
    local elsewhere = onlyIn(r.elsewhere, inLog)
    dropped = dropped or #legs < #r.legs or #elsewhere < #r.elsewhere
    r.legs, r.elsewhere = legs, elsewhere
    return dropped
end

-- Whether a new route starts with what the one shown already says to do next.
local function sameNext(old, new)
    local leg, there = new.legs[1], {}
    for _, l in ipairs(new.legs) do there[l.stop.key] = true end
    for _, l in ipairs(old.legs) do
        if there[l.stop.key] then
            local a, b = l.transit, leg.transit
            return l.stop.key == leg.stop.key and (l.viaHearth or false) == (leg.viaHearth or false)
                and (a and a.kind .. a.from.name) == (b and b.kind .. b.from.name)
        end
    end
    return false
end

-- Where a route's first walk goes, when its length is only a guess.
local function guessedWalk(result)
    local leg = result.legs[1]
    if not leg or leg.viaHearth then return nil end
    local to = leg.transit and leg.transit.from or leg.cand
    return ns.Walks.Guessed(result.start, to) and to or nil
end

local function deliver(plan, result)
    dropWaiting()
    -- Handed in, taken or finished while this was solved: gone, not back on the route.
    local planned = #result.legs
    local _, readySet = QL.GetReady(plan.force)
    dropDone(result, readySet)
    publish(result, #result.legs < planned and Route.Talking())
    ns.Goal.AfterPlan(plan.goal)
    ns.Zone.AfterPlan(plan.zone, plan.nextZone)
end

-- Keeps a route back until its first walk is measured, and plans again if that is much longer than
-- guessed: a straight line over a mountain would first say to walk, then to fly. What the player asked
-- for by hand is shown at once. So is a route after a ride: the one shown is behind them.
local function finish(plan)
    local result = buildResult(plan)
    ns.Debug(("planned (%s): %d stops, %ds, %s"):format(plan.reason or "?", #plan.legs, plan.total, plan.method))
    local old = Route.current
    local shown = old and #old.legs > 0
    local to = not (plan.refine or plan.quiet or plan.fixedFirstKey) and not (shown and sameNext(old, result))
        and guessedWalk(result)
    if not to then deliver(plan, result); return end
    waitUntil = waitUntil or GetTime() + Route.MEASURE_LIMIT
    if shown and plan.travelled or GetTime() >= waitUntil then
        result.guess = true
        deliver(plan, result)
        return
    end

    local this = {}
    waiting = this
    Route.measuring = true
    local _, readySet = QL.GetReady(plan.force)
    if old and dropDone(old, readySet) then
        old.change = nil -- told already
        publish(old, true)
    else
        ns.Fire("PROGRESS_UPDATED")
    end
    if waiting ~= this then return end
    ns.Walks.Measure(result.start, to, function(answer)
        if waiting ~= this then return false end
        if answer == "longer" then
            waiting = nil
            Route.Plan(plan.reason, plan.opts)
        else
            result.guess = answer == "combat" or nil
            deliver(plan, result)
        end
        return true
    end)
    if waiting == this then
        ns.After(waitUntil - GetTime(), function()
            if waiting ~= this then return end
            result.guess = true
            deliver(plan, result)
        end)
    end
end

-- The whole plan, in a coroutine.
local function makePlan(plan, clock)
    readGoals(plan)
    plan.ready, plan.hidden = readReady(plan.force)
    if not plan.x then return end
    plan.only = onlyGoal()
    readOpen(plan)
    dropSkipped(plan)

    plan.stops, plan.unknown, plan.skipped = ns.Stops.Build(plan.ready, plan.inst)
    mergePickups(plan.stops, plan.goalStops)
    mergePickups(plan.stops, plan.zoneStops)
    plan.onlyZone, plan.elsewhere = zoneFilter(), {}
    plan.stops = keepZone(plan.stops, plan.onlyZone, plan.force, plan.elsewhere)
    ns.Solver.MaybeYield()
    solve(plan, solverInput(plan, clock))
    -- Looks through every zone, so here and not in Zone.AfterPlan.
    if plan.zone and plan.zone.nothing then plan.nextZone = ns.Zone.Next(plan.zone.map) end
end

-- Runs work() within the frame budget, over as many frames as it needs, then done().
local function solveOverFrames(clock, work, done)
    local co = coroutine.create(work)
    local function yieldHook()
        if clock.frame() > FRAME_BUDGET_MS then coroutine.yield() end
    end
    local function step()
        clock.frameStart = debugprofilestop()
        ns.Solver.Yield = yieldHook
        local ok, err = coroutine.resume(co)
        clock.spent = clock.read()
        ns.Solver.Yield = nil
        if not ok then
            cancelSolve()
            dropWaiting()
            ns.ReportError(err)
        elseif coroutine.status(co) == "dead" then
            cancelSolve()
            done()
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

-- The stop picked to go to first while in the tram. Kept until checkProgress sees you out of it, since
-- its plan may cut short one made on zoning out.
local tramFirstKey

---@param reason string for /qr debug only
---@param opts table? { fixedFirstKey = key of the stop to go to first, fresh = bool (from scratch, not
---  close to the last route), quiet = bool (the player changed a stop or quest, so a new next stop is
---  no news to them), refine = bool (only the measured walks changed, see Walks.lua), travelled = bool
---  (a ride or an instance is behind you, and so is the route shown) }
function Route.Plan(reason, opts)
    opts = opts or {}
    if not S:Get("enabled") then Route.Clear(); return end
    -- Mid-flight positions are not useful; plan again on landing.
    Route.waitingForLanding = ns.Flights.OnTaxi() and true or false
    if Route.waitingForLanding then dropWaiting(); return end
    -- Questie is still loading (or missing); DATA_READY plans once it is there.
    Route.waitingForData = not ns.QuestData.ready
    if Route.waitingForData then dropWaiting(); return end

    waiting = nil -- this plan takes its place
    local plan = { reason = reason, opts = opts, travelled = opts.travelled, quiet = opts.quiet, refine = opts.refine, fixedFirstKey = opts.fixedFirstKey,
        old = not opts.fresh and Route.current or nil, mode = S:Get("objectives") }
    plan.x, plan.y, plan.inst = ns.Flights.PlayerPosition()
    if tramFirstKey or ns.Flights.InTram() then
        -- A refining plan only repeats the route's own first stop: that is no new pick.
        if not plan.refine then tramFirstKey = plan.fixedFirstKey or tramFirstKey end
        plan.fixedFirstKey = tramFirstKey or plan.fixedFirstKey
    end
    -- No position inside an instance or the tram: keep the old route and retry later.
    Route.waitingForPosition = not plan.x
    if Route.waitingForPosition then ns.Debug("cannot plan here (no player position); will retry after zoning") end
    cancelSolve()
    local clock = newClock()
    solveOverFrames(clock, function() makePlan(plan, clock) end, function()
        if plan.input then
            finish(plan)
        else
            dropWaiting()
            ns.Fire("PROGRESS_UPDATED") -- no new route, but the goals' lines may have changed
        end
    end)
end

function Route.Refine()
    if not S:Get("enabled") or not Route.current then return end
    if solving or waiting then ns.After(2, Route.Refine); return end
    Route.Plan("walking paths", { refine = true, fixedFirstKey = Route.current.fixedFirstKey })
end

function Route.Prune(readySet)
    local r = Route.current
    if not r then return end
    if dropDone(r, readySet) or #r.legs == 0 then
        publish(r, Route.Talking())
    else
        ns.Fire("PROGRESS_UPDATED") -- the same route: only its counts may have moved
    end
end

function Route.Next()
    local r = Route.current
    return r and r.legs[1] or nil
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
        ns.Run.RecordObjectives() -- before the prune drops them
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
            ns.Run.RecordObjectives()
            Route.Plan("goal quests changed")
            return
        end
    end

    -- Open quest objectives: finishing one (or adding, dropping, ticking a quest) re-plans; a kill
    -- that only moves a count refreshes the displays.
    if S:Get("objectives") ~= "off" or seen.goalActive then
        local open, openHidden = routedOpen(S:Get("objectives"), force, onlyGoal())
        local openSig = openSignature(open, openHidden)
        local progressSig = QL.ProgressSignature(open)
        if openSig ~= seen.open then
            ns.Run.RecordObjectives()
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

ns.On("LOGIN", function()
    ns.RegisterEvent("QUEST_LOG_UPDATE", throttledQuestsChanged)
    ns.RegisterEvent("QUEST_WATCH_LIST_CHANGED", throttledQuestsChanged)
    ns.RegisterEvent("QUEST_TURNED_IN", function(_, questID, xp, money)
        ns.Run.RecordTurnIn(questID, xp, money)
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
            Route.Plan("zoned", { travelled = true })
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
    local px, py, inst = ns.Flights.PlayerPosition()
    local wasInTram = lastInst == ns.Flights.TRAM_MAP
    if inst == ns.Flights.TRAM_MAP then
        lastInst = inst
        if not wasInTram then ns.Fire("PROGRESS_UPDATED") end -- the same route, now showing the ride
        return
    end
    if not px then return end
    local picked = tramFirstKey
    tramFirstKey = nil
    if wasInTram then
        lastInst = inst
        if Route.current or Route.waitingForPosition then
            followZone = true
            -- At either end. The stop picked to go to first, in the tram or before it, stays first.
            Route.Plan("left the tram", { travelled = true, fixedFirstKey = picked or Route.current and Route.current.fixedFirstKey })
            return
        end
    end
    if lastInst and inst ~= lastInst and Route.current then
        lastInst = inst
        followZone = true
        Route.Plan("changed continent", { travelled = true })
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
        if ns.Legs.InsideArea(leg.cand, px, py, inst, AREA_SLACK) then
            leg.entered = true
        elseif leg.entered and not ns.Legs.InsideArea(leg.cand, px, py, inst, 250) then
            leg.entered = false
            Route.Plan("left objective area")
            return
        end
    end
    local t = leg and leg.transit
    -- Not while solving: starting over every tick, a plan that takes longer would never finish.
    if t and t.kind ~= "flight" and not solving then
        local d = ns.Legs.DistanceTo(t.to)
        -- A stop picked to go to first stays first: you are still on the way to it.
        if d and d < 80 then Route.Plan("crossed by " .. t.kind, { travelled = true, fixedFirstKey = Route.current.fixedFirstKey }) end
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
    if S:Get("enabled") and (Route.waitingForLanding or Route.current) then Route.Plan("landed", { travelled = true }) end
end)

ns.On("FLIGHTS_CHANGED", function()
    if S:Get("enabled") and S:Get("useFlights") and Route.current then Route.Plan("learned flight points") end
end)

ns.On("HEARTH_USED", function()
    followZone = true
    local r = Route.current
    if not S:Get("enabled") or not r then return end
    -- A route that counted on the hearth, now or later, is planned again even with autoPlan off: with the
    -- hearthstone on cooldown it can't be followed.
    local replan = S:Get("autoPlan")
    for _, leg in ipairs(r.legs) do replan = replan or leg.viaHearth end
    if not replan then return end
    -- A stop picked to go to first stays first when the hearth was the way to it.
    local leg = Route.Next()
    Route.Plan("hearth used", { travelled = true, fixedFirstKey = leg and leg.viaHearth and r.fixedFirstKey or nil })
end)

ns.On("SETTING_CHANGED", function(key)
    if not S:AffectsAny(key, "replan") then return end
    if not S:Get("enabled") then Route.Clear(); return end
    if Route.current or S:Get("autoPlan") then Route.Plan("settings changed") end
end)
