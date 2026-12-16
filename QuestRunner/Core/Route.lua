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

local S, QL = nil, nil
local solving -- { co = coroutine, frame = Frame }
local lastSig, lastSet, lastHiddenSig = nil, {}, nil
local lastOpenSig, lastProgressSig = nil, nil
local lastGoalSig = ""
local lastGoalActive = false

local solveFrame = CreateFrame("Frame")

local function cancelSolve()
    if solving then
        solveFrame:SetScript("OnUpdate", nil)
        solving = nil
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
-- `unsettled`: more is to come (a conversation is open, or quests wait in other zones), so an empty
-- route doesn't end the run yet.
local function publish(route, unsettled)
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

local function stopKind(st)
    if #st.quests == 0 then return "pickup" end
    for _, q in ipairs(st.quests) do if not q.objectives then return "turnin" end end
    return "pending"
end

local function buildResult(input, legs, total, method, unknown, skipped, reason)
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
            local merged = {}
            for k, v in pairs(last.stop) do merged[k] = v end
            merged.quests = {}
            for _, q in ipairs(last.stop.quests) do merged.quests[#merged.quests + 1] = q end
            for _, q in ipairs(stop.quests) do merged.quests[#merged.quests + 1] = q end
            -- Quests picked up there too (the dungeon goal): the stop is a turn-in that also picks up.
            if last.stop.pickups or stop.pickups then
                merged.pickups = {}
                for _, q in ipairs(last.stop.pickups or {}) do merged.pickups[#merged.pickups + 1] = q end
                for _, q in ipairs(stop.pickups or {}) do merged.pickups[#merged.pickups + 1] = q end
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
        legs = out, total = total, method = method, unknown = unknown, skipped = skipped,
        hearth = input.hearth, hearthWhy = input.hearthWhy, start = input.start,
        reason = reason, plannedAt = GetTime(),
    }
end

-- The dungeonOnly or zoneOnly setting, once that goal's quests are known.
local function onlyGoal()
    local g, z = ns.Goal.state, ns.Zone.state
    return (S:Get("dungeonOnly") and g ~= nil and not g.loading) or (S:Get("zoneOnly") and z ~= nil and not z.loading) or false
end

-- The quests the goals always route: { [questId] = true }, their quests in the log. Set by each plan.
local lastForce = {}
local function goalForce()
    local g, z = ns.Goal.state, ns.Zone.state
    local gf, zf = g and g.force, z and z.force
    if not (zf and next(zf)) then return gf or {} end
    if not (gf and next(gf)) then return zf end
    local both = {}
    for id in pairs(gf) do both[id] = true end
    for id in pairs(zf) do both[id] = true end
    return both
end

-- With a goal, the quest log's size matters too: it decides how many pickups fit.
local function goalSignature(inLog, count)
    if not inLog then inLog, count = QL.InLogSet() end
    return ns.Goal.Signature(inLog) .. "|" .. ns.Zone.Signature(inLog) .. "|" .. count
end

local function goalOnly(list, force)
    local out = {}
    for _, q in ipairs(list) do if force[q.questID] then out[#out + 1] = q end end
    return out
end

-- The open quests the route looks at: every one, or with objectives "off" (or dungeonOnly) only
-- the dungeon goal's (force), so progress in other quests doesn't plan again.
local function routedOpen(mode, force, only)
    if mode ~= "off" and not only then return QL.GetOpen(force) end
    if not next(force) then return {}, {} end
    return goalOnly((QL.GetOpen(force)), force), {}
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
            st.pickups = st.pickups or {}
            for _, q in ipairs(p.pickups) do st.pickups[#st.pickups + 1] = q end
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
local followZone = true -- the next plan takes the zone you're in (at sea: keeps the last one)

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

-- One { questID, title, reason = zone name } per quest, for the tracker's note.
local function elsewhereQuests(list)
    local out, seen = {}, {}
    for _, e in ipairs(list) do
        local id = e.quest.questID
        if not seen[id] then
            seen[id] = true
            out[#out + 1] = { questID = id, title = e.quest.title, reason = ns.Zone.Name(ns.QuestData.ZoneMap(e.map)) }
        end
    end
    return out
end

---A plan the player asked for: the best order from scratch, not one kept close to the last.
function Route.Replan(reason)
    followZone = true
    Route.Plan(reason, nil, true)
end

function Route.Plan(reason, fixedFirstKey, fresh)
    if not S:Get("enabled") then Route.Clear(); return end
    if ns.Flights.OnTaxi() then
        -- Mid-flight positions are not useful; plan again on landing.
        Route.waitingForLanding = true
        return
    end
    Route.waitingForLanding = false
    if not ns.QuestData.ready then
        -- Questie is still loading (or missing); DATA_READY plans once it is there.
        Route.waitingForData = true
        return
    end
    Route.waitingForData = false

    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()

    local player = ns.Goal.NewPlayer()
    local goalState, goalStops, entrances = ns.Goal.Build(pinst, player)
    local used = 0
    for _, st in ipairs(goalStops) do used = used + #st.pickups end
    local zoneState, zoneStops = ns.Zone.Build(px, py, pinst, player, goalState and goalState.questFor, used)
    local force = goalForce()
    lastForce = force
    lastGoalSig = goalSignature(player.inLog, player.count)
    lastGoalActive = goalState ~= nil or zoneState ~= nil

    local ready, _, hidden = QL.GetReady(force)
    local allReady = ready
    lastSig = QL.Signature(ready)
    lastHiddenSig = QL.Signature(hidden)
    lastSet = {}
    for _, q in ipairs(ready) do lastSet[q.questID] = true end

    if not px then
        -- Inside an instance the client gives no position; keep the old route and retry later.
        Route.waitingForPosition = true
        ns.Debug("cannot plan here (no player position); will retry after zoning")
        return
    end
    Route.waitingForPosition = false

    local mode = S:Get("objectives")
    local only = onlyGoal()
    local open, openHidden = routedOpen(mode, force, only)
    lastOpenSig = QL.OpenSignature(open) .. "|" .. QL.Signature(openHidden)
    lastProgressSig = QL.ProgressSignature(open)

    -- Filtered after the signatures, so skipping does not look like a quest log change.
    if next(Route.userSkipped) then
        local function keep(list)
            local out = {}
            for _, q in ipairs(list) do if not Route.userSkipped[q.questID] then out[#out + 1] = q end end
            return out
        end
        ready, open = keep(allReady), keep(open)
    end
    if only then ready = goalOnly(ready, force) end
    local stops, unknown, skipped = ns.Stops.Build(ready, pinst)
    mergePickups(stops, goalStops)
    mergePickups(stops, zoneStops)
    local zone, elsewhere = zoneFilter(), {}
    stops = keepZone(stops, zone, force, elsewhere)
    -- The entrances come after every other stop; in the order the dungeons were picked, unless
    -- the dungeonOrder setting lets the solver choose.
    local picked = S:Get("dungeonOrder") ~= "fastest"
    local function withEntrance(list)
        if #entrances == 0 then return list end
        local out, base = {}, {}
        for i, st in ipairs(list) do out[i] = st; base[i] = i end
        for k, entrance in ipairs(entrances) do
            local e = {}
            for key, v in pairs(entrance) do e[key] = v end
            local after = {}
            for i = 1, #base do after[i] = base[i] end
            if picked and k > 1 then after[#after + 1] = #list + k - 1 end
            e.after = after
            out[#out + 1] = e
        end
        return out
    end

    local hearth, hearthWhy = ns.Hearth.GetUsable()
    local cost, explain = ns.Flights.MakeCost(Route.CONTINENT_COST)
    Route.costFn = cost
    -- The solver's clock: only the time spent in the solve itself, not the frames in between.
    -- (Never negative: another addon can reset the profile timer.)
    local spent, frameStart = 0, nil
    local function solveClock() return spent + math.max(0, debugprofilestop() - frameStart) end
    local input = {
        start = { x = px, y = py, inst = pinst }, stops = withEntrance(stops),
        hearth = hearth, hearthWhy = hearthWhy,
        hearthCost = Route.HEARTH_COST, continentCost = Route.CONTINENT_COST,
        cost = cost, explain = explain,
        clock = solveClock, timeLimit = Route.SOLVE_LIMIT_MS, seedSlack = Route.SEED_SLACK,
    }
    local old = not fresh and Route.current or nil
    local function fixFirst(inp)
        inp.fixedFirst = nil
        if fixedFirstKey then
            for i, st in ipairs(inp.stops) do if st.key == fixedFirstKey then inp.fixedFirst = i end end
        end
        inp.seed = seedFrom(old, inp.stops)
    end
    fixFirst(input)

    cancelSolve()
    local function finish(inp, legs, total, method, objLeft)
        local result = buildResult(inp, legs, total, method, unknown, skipped, reason)
        result.hidden = only and {} or hidden
        result.mode = mode
        result.objLeft = objLeft or {}
        result.openHidden = openHidden
        result.fixedFirstKey = fixedFirstKey
        result.goal = goalState
        result.zone = zoneState
        result.onlyZone = zone and ns.Zone.Name(zone)
        result.elsewhere = elsewhereQuests(elsewhere)
        ns.Debug(("planned (%s): %d stops, %ds, %s"):format(reason or "?", #legs, total, method))
        publish(result, #result.elsewhere > 0) -- the run goes on in the other zones
        ns.Goal.AfterPlan(goalState)
        ns.Zone.AfterPlan(zoneState)
    end
    if #input.stops == 0 and #open == 0 then
        finish(input, {}, 0, "empty")
        return
    end

    local co = coroutine.create(function()
        local groups, objLeft = {}, {}
        if #open > 0 then
            local others
            groups, objLeft, others = ns.Objectives.Build(open, pinst, force, zone)
            for _, e in ipairs(others) do elsewhere[#elsewhere + 1] = e end
        end
        local legs, total, method = {}, 0, "empty"
        -- The first solve only helps choose objectives: a quarter of the time.
        if #groups > 0 then input.timeLimit = Route.SOLVE_LIMIT_MS / 4 end
        if #input.stops > 0 then legs, total, method = ns.Solver.Solve(input) end
        if #groups == 0 then return input, legs, total, method, objLeft end

        local chosen, turnedDown = ns.Objectives.Select(input, legs, groups, mode, S:Get("objectiveDetour") * 60, force)
        for _, l in ipairs(turnedDown) do objLeft[#objLeft + 1] = l end
        if #chosen == 0 then return input, legs, total, method, objLeft end

        -- Solve again with the chosen objectives; each turn-in waits for its quest's objectives.
        local all = {}
        for i, st in ipairs(stops) do all[i] = st end
        for _, c in ipairs(chosen) do
            local objIdx = {}
            for _, st in ipairs(c.stops) do
                local copy = {}
                for k, v in pairs(st) do copy[k] = v end
                copy.detour = c.detour
                copy.chosenBy = c.forced and "goal" or mode
                if c.forced then
                    local area = goalState and goalState.questFor[c.group.quest.questID]
                    if area then
                        copy.goal = goalState.names[area] or goalState.name
                        copy.goalAreas = { area }
                    elseif zoneState then
                        copy.zoneGoal = zoneState.name
                    end
                end
                all[#all + 1] = copy
                if st.kind == "pending" then copy.after = objIdx else objIdx[#objIdx + 1] = #all end
            end
        end
        local input2 = {}
        for k, v in pairs(input) do input2[k] = v end
        input2.stops = withEntrance(all)
        input2.timeLimit = Route.SOLVE_LIMIT_MS
        fixFirst(input2)
        if not input2.fixedFirst then input2.prefer = heldStop(input2) end
        legs, total, method = ns.Solver.Solve(input2)
        return input2, legs, total, method, objLeft
    end)
    local function yieldHook()
        if debugprofilestop() - frameStart > FRAME_BUDGET_MS then coroutine.yield() end
    end
    local function step()
        frameStart = debugprofilestop()
        ns.Solver.Yield = yieldHook
        local ok, inp, legs, total, method, objLeft = coroutine.resume(co)
        spent = solveClock()
        ns.Solver.Yield = nil
        if not ok then
            cancelSolve()
            ns.ReportError(inp)
            return
        end
        if coroutine.status(co) == "dead" then
            cancelSolve()
            finish(inp, legs, total, method, objLeft)
        end
    end
    solving = { co = co }
    solveFrame:SetScript("OnUpdate", step)
    step() -- small routes finish right away
end

function Route.Refine()
    if not S:Get("enabled") or not Route.current then return end
    if solving then ns.After(2, Route.Refine); return end
    Route.Plan(ns.Walks.REFINE_REASON, Route.current.fixedFirstKey)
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
    local elsewhere = {}
    for _, q in ipairs(r.elsewhere or {}) do if inLog[q.questID] then elsewhere[#elsewhere + 1] = q end end
    r.elsewhere = elsewhere
    publish(r, Route.Talking() or #elsewhere > 0)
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
        local prog = now and now.need and now.need > 1 and (" %d/%d"):format(now.have or 0, now.need) or ""
        return p, leg.stop.name .. prog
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
    local v, gen = QL and QL.version, ns.generation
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
    Route.Plan("skipped a stop")
end

function Route.SkipQuest(questID, title)
    Route.userSkipped[questID] = title or "?"
    Route.Plan("skipped a quest")
end

function Route.UnskipQuest(questID)
    Route.userSkipped[questID] = nil
    Route.Plan("restored a skipped quest")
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
    Route.Plan("restored skipped stops")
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
        for _, q in ipairs(r.elsewhere or {}) do set[q.questID] = true end
        for _, leg in ipairs(r.legs) do
            for _, q in ipairs(leg.stop.quests) do set[q.questID] = true end
        end
    end
    return set
end

function Route.SetNext(stopKey)
    Route.Plan("manual next stop", stopKey)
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
    local force = lastForce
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
    if lastGoalActive then
        local goalSig = goalSignature()
        if goalSig ~= lastGoalSig then
            lastGoalSig = goalSig
            recordObjectives()
            Route.Plan("goal quests changed")
            return
        end
    end

    -- Open quest objectives: finishing one (or adding, dropping, ticking a quest) re-plans; a kill
    -- that only moves a count refreshes the displays.
    if S:Get("objectives") ~= "off" or lastGoalActive then
        local open, openHidden = routedOpen(S:Get("objectives"), force, onlyGoal())
        local openSig = QL.OpenSignature(open) .. "|" .. QL.Signature(openHidden)
        local progressSig = QL.ProgressSignature(open)
        if openSig ~= lastOpenSig then
            recordObjectives()
            lastOpenSig = openSig
            if sig ~= lastSig then lastSig, lastSet = sig, set end
            lastHiddenSig = hiddenSig
            if S:Get("autoPlan") or Route.current then
                Route.Plan("objectives changed")
            else
                Route.Prune(set)
            end
            return
        elseif progressSig ~= lastProgressSig then
            lastProgressSig = progressSig
            ns.Fire("PROGRESS_UPDATED")
        end
    end
    if sig == lastSig and hiddenSig == lastHiddenSig then return end

    -- Ticking or unticking a quest in the quest log: plan the route again with or without it.
    if hiddenSig ~= lastHiddenSig then
        lastHiddenSig = hiddenSig
        if S:Get("autoPlan") or Route.current then
            Route.Plan("quest log ticks changed")
            return
        end
    end

    local added, removed = false, false
    for id in pairs(set) do if not lastSet[id] then added = true end end
    for id in pairs(lastSet) do if not set[id] then removed = true end end
    lastSig, lastSet = sig, set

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

ns.On("INIT", function()
    S, QL = ns.Settings, ns.QuestLog
end)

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
        local c = leg.cand
        local dx, dy = c.x - px, c.y - py
        local d = math.sqrt(dx * dx + dy * dy)
        local radius = c.radius or 0
        if d <= radius + AREA_SLACK then
            leg.entered = true
        elseif leg.entered and d > radius + 250 then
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
    if not REPLAN_KEYS[key] then return end
    if not S:Get("enabled") then Route.Clear(); return end
    if Route.current or S:Get("autoPlan") then Route.Plan("settings changed") end
end)
