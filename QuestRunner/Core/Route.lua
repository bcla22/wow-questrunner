-- Owns the current route: decides when to plan, runs the solver in a coroutine spread over frames,
-- and announces "ROUTE_UPDATED" (route or nil) for the UI modules.
--
-- Also keeps the run's progress (stops finished, quests turned in, XP and money earned, when it
-- started), the quests the player skipped for this session, and fires "OBJECTIVE_DONE" (entry) and
-- "ROUTE_COMPLETE" (summary) for the alerts. A route that replaced another carries .change (how
-- it differs, see Util.RouteChange) so the UI can say so.
--
-- With a dungeon goal (Core/Goal.lua) the route also holds its pickup stops (kind "pickup", with
-- .pickups), the objectives and turn-ins of goal quests in the log whatever `objectives` says, and
-- the dungeons' entrances (kind "entrance"), which must come after every other stop (and, with
-- dungeonOrder "picked", after the entrance of the dungeon picked before). The route
-- carries the goal's state as .goal.
local _, ns = ...

local Route = { current = nil }
ns.Route = Route

-- Costs are seconds. Hearthstone: 10 s cast plus arrival. A boat or zeppelin trip including the wait
-- and getting to the dock: ~5 minutes. Ground and flight legs come from Flights.MakeCost.
Route.HEARTH_COST = 20
Route.CONTINENT_COST = 300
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

-- Progress of the current run. A run starts when a route appears and ends when it is empty, or at
-- a /reload. done: the last KEEP_DONE route stops finished, oldest first, each { key, name,
-- quests = {titles}, objective?, questID?, at = GetTime() of its last turn-in or of the objective }.
-- turnedIn, xp and money: every quest turned in during the run, on the route or not. objectives:
-- the route's objectives finished. startedAt: GetTime() when the run began; planned: seconds the
-- route was estimated to take then.
local KEEP_DONE = 10 -- more than the tracker shows (UI/Tracker.lua MAX_DONE)
Route.progress = { done = {}, doneKeys = {}, turnedIn = 0, objectives = 0, xp = 0, money = 0,
    startedAt = nil, planned = 0 }

-- Quests the player skipped (tracker or map menu) until /reload or "Restore skipped stops".
-- questID -> title.
Route.userSkipped = {}

local function legCount(r) return r and #r.legs or 0 end

local function stopKeys(r)
    local keys = {}
    for i, leg in ipairs(r and r.legs or {}) do keys[i] = leg.stop.key end
    return keys
end

local warnedContinent = {}
local function publish(route)
    for _, c in ipairs(route and route.flightsUnknownOn or {}) do
        if not warnedContinent[c] then
            warnedContinent[c] = true
            ns.Print(("no %s flight points known for this character yet. The game only shows an addon which ones you have while a flight master's map is open, so open any flight master on %s once and the route will use them."):format(c, c))
        end
    end
    local P = Route.progress
    local old = Route.current
    local starting = legCount(old) == 0 and legCount(route) > 0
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
    local finished = route and legCount(route) == 0 and legCount(old) > 0 and P.turnedIn + P.objectives > 0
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

---Adds a finished stop to progress.done, dropping the oldest past KEEP_DONE.
local function addDone(entry)
    local done = Route.progress.done
    done[#done + 1] = entry
    if #done > KEEP_DONE then table.remove(done, 1) end
end

---The route's stop that takes a quest, and the quest there, or nil.
local function stopFor(r, questID)
    for _, leg in ipairs(r.legs) do
        for _, q in ipairs(leg.stop.quests) do
            if q.questID == questID then return leg.stop, q end
        end
    end
end

---Counts a turned-in quest and its rewards towards the run, and ticks off the route's stop it
---belonged to. Quests the route didn't hold (left out, skipped, picked up and handed in between
---plans) count too; they just have no stop to tick. Outside a run (no route, or the route is done)
---nothing is counted, so a finished run's totals stay as its summary said.
local function recordTurnIn(questID, xp, money)
    local r = Route.current
    if not questID or legCount(r) == 0 then return end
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

---Records objectives of the current route that the quest log now shows as done.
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

---Quests turned in this run and still to go, then objectives done and still to go.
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

-- Seconds to walk between two points on one continent (the real way round when Shortest Path
-- Forever has measured it, else a straight line), or nil.
local function walkTime(a, b)
    if not (a and b) or a.inst ~= b.inst then return nil end
    return ns.Flights.WalkTime(a, b)
end

-- What a turn-in, pending turn-in or pickup stop is from what it holds now (after a merge or a
-- prune): "turnin" when a ready quest is handed in there, "pending" when only quests still being
-- done are, "pickup" when it is only for picking up.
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
        -- Why the leg goes the way it does, for tooltips.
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

-- The open quests the route looks at: every one, or with objectives "off" only the dungeon
-- goal's (force), so progress in other quests doesn't plan again.
local function routedOpen(mode, force)
    if mode ~= "off" then return QL.GetOpen(force) end
    if not next(force) then return {}, {} end
    local out = {}
    for _, q in ipairs((QL.GetOpen(force))) do if force[q.questID] then out[#out + 1] = q end end
    return out, {}
end

---Plans from the player's current position.
---@param reason string for debug output
---@param fixedFirstKey string? stop key that must come first
function Route.Plan(reason, fixedFirstKey)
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

    -- The dungeon goal: its pickups and entrance, and its quests in the log (force), which are
    -- routed whatever the objectives setting says (and even when unticked).
    local goalState, goalStops, entrances = ns.Goal.Build(pinst)
    local force = goalState and goalState.force or {}
    lastGoalSig = ns.Goal.Signature(goalState and goalState.inLog)
    lastGoalActive = goalState ~= nil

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
    local open, openHidden = routedOpen(mode, force)
    lastOpenSig = QL.OpenSignature(open) .. "|" .. QL.Signature(openHidden)
    lastProgressSig = QL.ProgressSignature(open)

    -- Quests the player skipped stay out (the signatures above still see them, so skipping does
    -- not look like a quest log change).
    if next(Route.userSkipped) then
        local function keep(list)
            local out = {}
            for _, q in ipairs(list) do if not Route.userSkipped[q.questID] then out[#out + 1] = q end end
            return out
        end
        ready, open = keep(allReady), keep(open)
    end
    local stops, unknown, skipped = ns.Stops.Build(ready, pinst)
    for _, st in ipairs(goalStops) do stops[#stops + 1] = st end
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
    local input = {
        start = { x = px, y = py, inst = pinst }, stops = withEntrance(stops),
        hearth = hearth, hearthWhy = hearthWhy,
        hearthCost = Route.HEARTH_COST, continentCost = Route.CONTINENT_COST,
        cost = cost, explain = explain,
    }
    local function fixFirst(inp)
        inp.fixedFirst = nil
        if fixedFirstKey then
            for i, st in ipairs(inp.stops) do if st.key == fixedFirstKey then inp.fixedFirst = i end end
        end
    end
    fixFirst(input)

    cancelSolve()
    local function finish(inp, legs, total, method, objLeft)
        local result = buildResult(inp, legs, total, method, unknown, skipped, reason)
        result.hidden = hidden
        result.mode = mode
        result.objLeft = objLeft or {}
        result.openHidden = openHidden
        result.fixedFirstKey = fixedFirstKey
        result.goal = goalState
        ns.Debug(("planned (%s): %d stops, %ds, %s"):format(reason or "?", #legs, total, method))
        publish(result)
        ns.Goal.AfterPlan(goalState)
    end
    if #input.stops == 0 and #open == 0 then
        finish(input, {}, 0, "empty")
        return
    end

    local co = coroutine.create(function()
        local groups, objLeft = {}, {}
        if #open > 0 then groups, objLeft = ns.Objectives.Build(open, pinst, force) end
        local legs, total, method = {}, 0, "empty"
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
                    local area = goalState.questFor[c.group.quest.questID]
                    copy.goal = goalState.names[area] or goalState.name
                    copy.goalAreas = { area }
                end
                all[#all + 1] = copy
                if st.kind == "pending" then copy.after = objIdx else objIdx[#objIdx + 1] = #all end
            end
        end
        local input2 = {}
        for k, v in pairs(input) do input2[k] = v end
        input2.stops = withEntrance(all)
        fixFirst(input2)
        legs, total, method = ns.Solver.Solve(input2)
        return input2, legs, total, method, objLeft
    end)
    local frameStart
    local function yieldHook()
        if debugprofilestop() - frameStart > FRAME_BUDGET_MS then coroutine.yield() end
    end
    local function step()
        frameStart = debugprofilestop()
        ns.Solver.Yield = yieldHook
        local ok, inp, legs, total, method, objLeft = coroutine.resume(co)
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

---Plans again because Shortest Path Forever measured walks the route had guessed (Core/Walks.lua),
---keeping a stop the player chose to do first.
function Route.Refine()
    if not S:Get("enabled") or not Route.current then return end
    if solving then ns.After(2, Route.Refine); return end
    Route.Plan(ns.Walks.REFINE_REASON, Route.current.fixedFirstKey)
end

---Drops quests that are no longer ready and stops that have none left, keeping the order.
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
    publish(r)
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

---Where to head for a leg right now, without the label (Route.NavTarget's point): for callers that
---run often, such as the arrow's update.
function Route.NavPoint(leg)
    return (navPoint(leg))
end

---Where to head for a leg right now: the departure flight master on a flight leg, else the stop.
---@return table point, string label
function Route.NavTarget(leg)
    local p, landing = navPoint(leg)
    if landing then return p, "Landing at " .. p.name end
    local t = leg.transit
    if t then
        if t.kind == "flight" then return p, "Flight master, " .. t.from.name end
        return p, ("%s to %s, at %s"):format(t.kind == "zeppelin" and "Zeppelin" or "Boat", t.to.name, t.from.name)
    end
    if leg.stop.kind == "objective" then
        local now = QL.ObjectiveNow(leg.stop.quest.questID, leg.stop.objIndex)
        local prog = now and now.need and now.need > 1 and (" %d/%d"):format(now.have or 0, now.need) or ""
        return p, leg.stop.name .. prog
    end
    return p, leg.stop.name
end

---Seconds of work at an objective stop that are left (kills or items still needed).
function Route.WorkTime(leg)
    local st = leg.stop
    if st.kind ~= "objective" then return 0 end
    local now = QL.ObjectiveNow(st.quest.questID, st.objIndex)
    if now and now.need then return math.max(1, now.need - (now.have or 0)) * S:Get("objectiveSeconds") end
    return st.work or 0
end

-- The next leg's time and the route's remaining time are asked for by the tracker, broker, arrow
-- and menus, often while nothing changed. They are kept (memo: leg1, leg1Time, legs, remaining)
-- for as long as what they depend on stays the same: where you stand, where you are flying to,
-- your ground speed, the quest log (QL.version) and every internal message (ns.generation).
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
        local cand = leg.cand
        if cand.area and px and pinst == cand.inst then
            local dx, dy = cand.x - px, cand.y - py
            if dx * dx + dy * dy <= (cand.radius or 0) ^ 2 then travel = 0 end
        end
    end
    return travel + Route.WorkTime(leg)
end

---Estimated seconds of one leg: travel plus any objective work. The next leg (index 1) is priced
---live from where you stand; later legs use the planned cost from the stop before them.
function Route.LegTime(leg, index)
    if index ~= 1 then return legTime(leg, index) end
    memoFresh()
    if memo.leg1 ~= leg then memo.leg1, memo.leg1Time = leg, legTime(leg, 1) end
    return memo.leg1Time
end

---Seconds the remaining route is estimated to take.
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

---Leaves a stop's quests out of the route until restored (Route.Unskip) or /reload.
function Route.Skip(stop)
    if not stop then return end
    if stop.kind == "objective" and stop.quest then
        Route.userSkipped[stop.quest.questID] = stop.quest.title
    end
    for _, q in ipairs(stop.quests or {}) do Route.userSkipped[q.questID] = q.title end
    for _, q in ipairs(stop.pickups or {}) do Route.userSkipped[q.questID] = q.title end
    Route.Plan("skipped a stop")
end

---Leaves one quest out of the route (its objectives and turn-in) until restored or /reload.
function Route.SkipQuest(questID, title)
    Route.userSkipped[questID] = title or "?"
    Route.Plan("skipped a quest")
end

function Route.UnskipQuest(questID)
    Route.userSkipped[questID] = nil
    Route.Plan("restored a skipped quest")
end

---The stop index a quest is turned in at (or one of its objectives is done at), or nil.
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

---Quest IDs the current route will turn in.
function Route.QuestSet()
    local set = {}
    local r = Route.current
    if r then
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

local function onQuestsChanged()
    if not S:Get("enabled") then return end
    local force = ns.Goal.state and ns.Goal.state.force or {}
    local ready, set, hidden = QL.GetReady(force)
    local sig = QL.Signature(ready)
    local hiddenSig = QL.Signature(hidden)

    -- The dungeon goal: taking, finishing or handing in one of its quests plans again.
    if lastGoalActive then
        local goalSig = ns.Goal.Signature()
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
        local open, openHidden = routedOpen(S:Get("objectives"), force)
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

-- Settings that change what the route contains or how legs are priced.
local REPLAN_KEYS = {
    ["*"] = true, enabled = true, respectTracking = true, crossContinent = true, includeDungeons = true,
    useHearth = true, useFlights = true, flightsAssumeAll = true, travelSpeed = true, walkFactor = true,
    walkingPaths = true,
    objectives = true, objectiveDetour = true, objectiveSeconds = true, objectiveSkipGroup = true,
    dungeonOrder = true,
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
    -- A level gained can make a dungeon goal's quest available: plan again (UnitLevel catches up
    -- a moment after the event).
    ns.RegisterEvent("PLAYER_LEVEL_UP", function()
        ns.After(1, function()
            if S:Get("enabled") and ns.Goal.Get() then Route.Plan("level up") end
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
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        if Route.waitingForPosition and S:Get("enabled") then Route.Plan("zoned") end
    end)
    ns.After(3, function()
        if S:Get("enabled") and S:Get("autoPlan") then Route.Plan("login") end
    end)
end)

-- Re-plans from where you are when the situation moves on without a quest log change: arriving on
-- another continent, reaching the far end of a boat or zeppelin crossing, or leaving an objective
-- area you went into (so a half-done objective is weighed again from there).
local lastInst
local function checkProgress()
    if not S:Get("enabled") or ns.Flights.OnTaxi() then return end
    local px, py, inst = ns.HBD:GetPlayerWorldPosition()
    if not px then return end
    if lastInst and inst ~= lastInst and Route.current then
        lastInst = inst
        Route.Plan("changed continent")
        return
    end
    lastInst = inst
    local leg = Route.Next()
    if leg and leg.stop.kind == "objective" and leg.cand.inst == inst then
        local c = leg.cand
        local dx, dy = c.x - px, c.y - py
        local d = math.sqrt(dx * dx + dy * dy)
        local radius = c.radius or 0
        if d <= radius + 20 then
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
    if S:Get("enabled") and ns.Goal.Get() then Route.Plan("dungeon quests read") end
end)

ns.On("FLIGHT_LANDED", function()
    if S:Get("enabled") and (Route.waitingForLanding or Route.current) then Route.Plan("landed") end
end)

ns.On("FLIGHTS_CHANGED", function()
    if S:Get("enabled") and S:Get("useFlights") and Route.current then Route.Plan("learned flight points") end
end)

ns.On("HEARTH_USED", function()
    if S:Get("enabled") and S:Get("autoPlan") and Route.current then Route.Plan("hearth used") end
end)

ns.On("SETTING_CHANGED", function(key)
    if not REPLAN_KEYS[key] then return end
    if not S:Get("enabled") then Route.Clear(); return end
    if Route.current or S:Get("autoPlan") then Route.Plan("settings changed") end
end)
