-- Optional walking distances and paths from Shortest Path Forever (SPF), so walks aren't priced or
-- drawn as straight lines through mountains. Only SPF's query API is used, never its guidance.
-- SPF runs one search per owner at a time and answers later, never in combat, so each kind of
-- request waits in its own queue. Fires "WALKS_UPDATED".
local _, ns = ...

local Walks = {}
ns.Walks = Walks

local OWNER_COSTS, OWNER_PATHS, OWNER_LIVE, OWNER_FIRST =
    "QuestRunner", "QuestRunner map", "QuestRunner arrow", "QuestRunner next stop"
local CELL = 8             -- yd: points this close share answers
local MAX_TARGETS = 200    -- per search (SPF takes up to 256)
local REACH = 6000         -- yd: farther stops keep the straight-line guess, and farther walks are drawn straight
local PATH_LEGS = 4        -- the route's next legs drawn with their bends
local REPLAN_GAP = 20      -- s between re-plans caused by walking costs
local URGENT_GAP = 3       -- s, when it is the walk you are on that turned out longer
local SURPRISE = 0.15      -- a walk this far off the guess (and at least SURPRISE_S) is worth a re-plan
local SURPRISE_S = 10      -- s: alone enough when it is the walk you are on that is longer
local NEARBY = 500         -- yd from where a walk was measured that it still says how long it is from here
local OFF_PATH = 20        -- yd from the live path before asking for a new one
local LIVE_MOVE = 25       -- yd moved since the live path was asked for before asking again
local LIVE_GAP = 3         -- s between live path requests
local LIVE_FAILED_GAP = 15 -- s before asking again for a live path SPF could not find
local AHEAD = 12           -- yd: a bend this close counts as reached
local AIM_REACH = 70       -- yd along the path the arrow looks ahead
local AIM_SLACK = 8        -- yd the straight line to the arrow's aim may leave the path by
local SHORT = 30           -- yd: a target this close needs no path

local sqrt, floor, huge = math.sqrt, math.floor, math.huge

local active = false     -- SPF is there and the setting is on (refresh())
local costs = {}         -- from key -> { to key -> yards or false }: one way, since a ledge only drops down
local stood = {}         -- to key -> { from = point, yards }: the last walk measured from where you stood
local paths = {}         -- from key -> { to key -> { world points } or false }
local queue, pathQueue = {}, {}
local costJob, pathJob   -- the request under way
local navVersion
local live               -- { key, points, yards } or { key, failed = true }
local liveToken, liveAt = nil, -huge
local liveFor            -- the target key the live request under way is for
local liveFrom           -- where you stood when the live path was asked for
local firstWalk          -- { key, done }: the walk Walks.Measure is finding out
local steerIndex         -- the live path's bend the arrow heads for, to notice a change
local surprised, lastReplan, lastUrgent = false, -huge, -huge
local urgent = false     -- the walk you are on is longer than planned: don't wait for the other searches
local networkStale = false -- a walk of the travel network was measured since it was built
local keyCache = setmetatable({}, { __mode = "k" })

Walks.stats = { searches = 0, answers = 0, failed = 0, paths = 0, replans = 0, refused = nil }

local S = ns.Settings

local function api()
    local spf = ShortestPathForever
    local A = type(spf) == "table" and spf.API
    if type(A) ~= "table" or (A.version ~= 1 and A.version ~= 2) then return nil end
    if type(A.EstimateWalks) ~= "function" then return nil end
    return A
end

-- Called on each route, live-path tick and setting change, so SPF appearing or going is noticed.
local function refresh()
    active = (S:Get("walkingPaths") and api() ~= nil) and true or false
    return active
end

function Walks.Active() return refresh() end

local function keyOf(p)
    local k = keyCache[p]
    if k then return k end
    k = p.inst .. ":" .. floor(p.x / CELL + 0.5) .. ":" .. floor(p.y / CELL + 0.5)
    keyCache[p] = k
    return k
end

local function straight(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy)
end

local function place(p)
    local map, x, y = ns.Flights.MapPosition(p)
    -- SPF refuses a whole search for one place off its map.
    if not map or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return { map = map, x = x, y = y }
end

local function world(pl)
    if type(pl) ~= "table" or type(pl.map) ~= "number" then return nil end
    local x, y, inst = ns.HBD:GetWorldCoordinatesFromZone(pl.x, pl.y, pl.map)
    if not x then return nil end
    return { x = x, y = y, inst = inst }
end

local function worldPath(waypoints)
    if type(waypoints) ~= "table" or #waypoints < 2 then return nil end
    local out = {}
    for i, pl in ipairs(waypoints) do
        local p = world(pl)
        if not p then return nil end
        out[i] = p
    end
    return out
end

local function lookup(ka, kb)
    local row = costs[ka]
    return row and row[kb]
end

local function setCost(ka, kb, yards)
    local row = costs[ka]
    if not row then
        row = {}
        costs[ka] = row
    end
    row[kb] = yards
end

local function forget()
    wipe(costs)
    wipe(stood)
    wipe(paths)
    wipe(queue)
    wipe(pathQueue)
    costJob, pathJob, liveToken, liveFor = nil, nil, nil, nil
    live, steerIndex, liveFrom = nil, nil, nil
    surprised, urgent, networkStale = false, false, false
    ns.Flights.Invalidate()
end

local function checkVersion(A)
    local ok, v = false, nil
    if type(A.NavVersion) == "function" then ok, v = pcall(A.NavVersion) end
    if not ok or type(v) ~= "string" then v = "?" end
    if navVersion and v ~= navVersion then
        ns.Debug("walking data changed:", navVersion, "->", v)
        forget()
    end
    navVersion = v
end

---Yards along SPF's walking map: false when it found no way, nil when not known yet. The way back stands
---in for a walk not measured itself; the second value is true when this is the walk's own distance.
---@return number|false|nil yards, boolean? measured
function Walks.Yards(a, b)
    if not active or a.inst ~= b.inst then return nil end
    local ka, kb = keyOf(a), keyOf(b)
    local there = lookup(ka, kb)
    if there then return there, true end
    local back = lookup(kb, ka)
    if back then return back, false end
    if there == false or back == false then return false end
    return nil
end

---nil where unknown; callers then keep their straight-line guess (Flights.WalkTime).
---@return number? seconds, boolean? measured as in Walks.Yards
function Walks.Time(a, b)
    local y, measured = Walks.Yards(a, b)
    if y then return ns.Flights.RunTime(y), measured end
    return nil
end

---The last walk to b measured from where you stood: from there, and its yards.
---@return table? from, number? yards
function Walks.FromYou(b)
    local s = active and stood[keyOf(b)]
    if s then return s.from, s.yards end
    return nil
end

-- Requests ------------------------------------------------------------------------------------

-- Returns true, or false and why SPF refused ("error" when it raised).
local function ask(fn, ...)
    local ok, cancel, why = pcall(fn, ...)
    if ok and cancel then return true end
    if not ok then ns.Debug("Shortest Path Forever:", cancel) end
    return false, ok and why or "error"
end

-- Requeues a job SPF can take later: after combat, or once it has finished loading.
local function later(q, job, why, pump)
    if why ~= "combat" and why ~= "loading" then return false end
    table.insert(q, 1, job)
    if why == "loading" then ns.After(5, pump) end
    return true
end

-- Costs ---------------------------------------------------------------------------------------

local function tryReplan()
    if not surprised or not urgent and (#queue > 0 or costJob) then return end
    local wait = (urgent and lastUrgent + URGENT_GAP or lastReplan + REPLAN_GAP) - GetTime()
    if wait > 0 then
        ns.After(wait + 0.1, tryReplan)
        return
    end
    -- An urgent one doesn't put off the plan with everything measured.
    if urgent then lastUrgent = GetTime() else lastReplan = GetTime() end
    surprised, urgent = false, false
    if networkStale then
        networkStale = false
        ns.Flights.Invalidate()
    end
    Walks.stats.replans = Walks.stats.replans + 1
    ns.Route.Refine()
end

local function isNode(p) return p.kind == "flight" or p.kind == "dock" end

-- Whether a measured walk is well off what the planner counted, either way.
local function offGuess(from, to, yards)
    local guess = ns.Flights.PlannedWalk(from, to)
    return math.abs(ns.Flights.RunTime(yards) - guess) > math.max(SURPRISE_S, SURPRISE * guess)
end

-- Whether a walk to the place with key k was measured from where you stood, near from.
local function measuredNear(from, k)
    local s = stood[k]
    return s ~= nil and straight(s.from, from) <= NEARBY
end

-- The same as offGuess for the walk you are on, which is acted on now: on a long run, SURPRISE would let a minute
-- pass, enough for a flight to be quicker. Other walks measured since the route was made may have raised
-- what the planner counts now, so the first answer from where you stand is held against what it counted then.
local function longerThanPlanned(from, to, yards)
    local planned, k = ns.Flights.PlannedWalk(from, to), keyOf(to)
    local leg = ns.Route.Next()
    local walk = leg and leg.walk
    if walk and keyOf(walk.to) == k and not measuredNear(from, k) then
        planned = math.min(planned, walk.t + ns.Flights.WalkTime(walk.from, from))
    end
    return ns.Flights.RunTime(yards) - planned > SURPRISE_S
end

local function learn(from, to, yards)
    if offGuess(from, to, yards) then surprised = true end
    setCost(keyOf(from), keyOf(to), yards)
    if isNode(from) and isNode(to) then networkStale = true end
end

local function liveTarget()
    local leg = ns.Route.Next()
    if not leg or ns.Flights.OnTaxi() then return nil end
    return ns.Legs.NavPoint(leg)
end

-- Call before learn, which changes what the planner counts.
local function checkUrgent(from, to, yards)
    local target = liveTarget()
    if target and keyOf(target) == keyOf(to) and longerThanPlanned(from, to, yards) then surprised, urgent = true, true end
end

local function learnFromYou(from, to, yards)
    stood[keyOf(to)] = { from = from, yards = yards }
    if isNode(to) then networkStale = true end -- walks there from flight points close to you count it too
end

local function record(job, answer, reason)
    local kf = keyOf(job.from)
    local ok = type(answer) == "table" and not reason
    if not ok then Walks.stats.failed = Walks.stats.failed + 1 end
    for i, p in ipairs(job.points) do
        local y = ok and answer[i]
        if type(y) == "number" and y >= 0 then
            if job.fromYou then checkUrgent(job.from, p, y) end
            learn(job.from, p, y)
            if job.fromYou then learnFromYou(job.from, p, y) end
            Walks.stats.answers = Walks.stats.answers + 1
        else
            setCost(kf, keyOf(p), false)
        end
    end
end

local function pumpCosts()
    if costJob then return end
    local A = active and api()
    if not A then
        wipe(queue)
        return
    end
    while #queue > 0 do
        local job = table.remove(queue, 1)
        local from = place(job.from)
        local places, points = {}, {}
        for _, p in ipairs(job.targets) do
            local pl = place(p)
            if pl then
                places[#places + 1] = pl
                points[#points + 1] = p
            end
        end
        job.points = points
        if from and #places > 0 then
            costJob = job
            local started, why = ask(A.EstimateWalks, OWNER_COSTS, from, places, ns.Safe(function(answer, reason)
                if costJob ~= job then return end
                costJob = nil
                record(job, answer, reason)
                pumpCosts()
                tryReplan()
            end))
            if started then
                Walks.stats.searches = Walks.stats.searches + 1
                return
            end
            if costJob == job then costJob = nil end
            Walks.stats.refused = why
            if later(queue, job, why, pumpCosts) then return end
            if why == "invalid" and #points > 1 then
                -- SPF names no culprit: split the search so one bad place doesn't sink the rest.
                -- Refusals come back at once, so this costs no searches.
                local half = floor(#points / 2)
                local first, second = {}, {}
                for i, p in ipairs(points) do
                    if i <= half then first[#first + 1] = p else second[#second + 1] = p end
                end
                table.insert(queue, 1, { from = job.from, targets = second, fromYou = job.fromYou })
                table.insert(queue, 1, { from = job.from, targets = first, fromYou = job.fromYou })
            else
                -- No walking map here, or SPF can't take these places: keep the straight-line guess.
                record(job, nil, why)
            end
        elseif #places > 0 then
            record(job, nil, "invalid") -- no map position for the start
        end
    end
    tryReplan()
end

-- Queues searches from each point the route walks from to the places it may walk to.
local function collect(route)
    if not route or #route.legs == 0 then return end
    local A = active and api()
    if not A then return end
    checkVersion(A)

    local spots, seen = {}, {}
    local function addSpot(p)
        if not (p and p.inst and p.x) then return end
        local k = keyOf(p)
        if not seen[k] then
            seen[k] = true
            spots[#spots + 1] = p
        end
    end
    for _, leg in ipairs(route.legs) do
        for _, c in ipairs(leg.stop.cands or {}) do addSpot(c) end
        addSpot(leg.cand)
        for _, st in ipairs(leg.steps or {}) do
            if isNode(st.from) then addSpot(st.from) end
            if isNode(st.to) then addSpot(st.to) end
        end
    end

    local origins = {}
    -- A re-plan for walking costs starts wherever you stand by then: searching from there again
    -- would only re-plan again, so it walks from the stops it knows.
    if not route.refined then origins[1] = route.start end
    local usesHearth = false
    for _, leg in ipairs(route.legs) do
        origins[#origins + 1] = leg.cand
        if leg.viaHearth then usesHearth = true end
        -- Walks between flight points and docks, also where the route flies: the walk may be quicker.
        for _, st in ipairs(leg.steps or {}) do
            if (st.kind == "walk" or st.kind == "flight") and isNode(st.from) then origins[#origins + 1] = st.from end
        end
    end
    if usesHearth and route.hearth then origins[#origins + 1] = route.hearth end

    local queued = {}
    for _, job in ipairs(queue) do queued[keyOf(job.from)] = true end
    if costJob then queued[keyOf(costJob.from)] = true end
    local nodes = ns.Flights.Network().nodes
    for _, o in ipairs(origins) do
        local ko = o and o.inst and keyOf(o)
        if ko and not queued[ko] then
            queued[ko] = true
            local near, list, listed = {}, {}, {}
            for _, p in ipairs(spots) do
                local d = p.inst == o.inst and not ns.Flights.NoWalk(o, p) and straight(o, p)
                if d and d <= REACH then near[#near + 1] = { p = p, d = d } end
            end
            table.sort(near, function(a, b) return a.d < b.d end)
            local function add(p)
                local kp = keyOf(p)
                if #list >= MAX_TARGETS or kp == ko or listed[kp] or lookup(ko, kp) ~= nil then return end
                listed[kp] = true
                list[#list + 1] = p
            end
            -- Flight points and docks first, however far: these compete to be the way there, and a far one
            -- left at its guess would beat a nearer one measured round the mountains.
            for _, e in ipairs(ns.Flights.NearestNodes(o, nodes)) do add(nodes[e.i]) end
            for _, e in ipairs(near) do add(e.p) end
            if #list > 0 then queue[#queue + 1] = { from = o, targets = list, fromYou = o == route.start } end
        end
    end
    pumpCosts()
end

-- Map paths ---------------------------------------------------------------------------------

local function knownPath(a, b)
    local row = paths[keyOf(a)]
    return row and row[keyOf(b)]
end

local function setPath(a, b, pts)
    local ka = keyOf(a)
    paths[ka] = paths[ka] or {}
    paths[ka][keyOf(b)] = pts
end

function Walks.Path(a, b)
    if not active or not (a and b) or a.inst ~= b.inst then return nil end
    return knownPath(a, b) or nil
end

local function pumpPaths()
    if pathJob then return end
    local A = active and api()
    if not A or type(A.WalkPath) ~= "function" then
        wipe(pathQueue)
        return
    end
    while #pathQueue > 0 do
        local job = table.remove(pathQueue, 1)
        local from, to = place(job.a), place(job.b)
        if knownPath(job.a, job.b) == nil and from and to then
            pathJob = job
            local started, why = ask(A.WalkPath, OWNER_PATHS, from, to, ns.Safe(function(path, reason)
                if pathJob ~= job then return end
                pathJob = nil
                local pts = not reason and type(path) == "table" and worldPath(path.waypoints)
                setPath(job.a, job.b, pts or false)
                if pts then
                    Walks.stats.paths = Walks.stats.paths + 1
                    if type(path.yards) == "number" then learn(job.a, job.b, path.yards) end
                    ns.Fire("WALKS_UPDATED")
                    tryReplan()
                end
                pumpPaths()
            end))
            if started then return end
            if pathJob == job then pathJob = nil end
            if later(pathQueue, job, why, pumpPaths) then return end
            setPath(job.a, job.b, false)
        end
    end
end

-- The walk from where you stand is left to the live path.
local function collectPaths(route)
    if not route or #route.legs == 0 or not S:On("mapLine") then return end
    wipe(pathQueue)
    local function want(a, b)
        if not (a and b) or a.inst ~= b.inst or knownPath(a, b) ~= nil then return end
        local d = straight(a, b)
        if d > SHORT and d <= REACH then pathQueue[#pathQueue + 1] = { a = a, b = b } end
    end
    local prev = route.start
    for i, leg in ipairs(route.legs) do
        if i > PATH_LEGS then break end
        if leg.steps then
            for _, st in ipairs(leg.steps) do
                if st.kind == "walk" and not (i == 1 and st.from == route.start) then want(st.from, st.to) end
            end
        elseif i > 1 or leg.viaHearth then
            want((leg.viaHearth and route.hearth) or prev, leg.cand)
        end
        prev = leg.cand
    end
    pumpPaths()
end

-- Live path and steering ----------------------------------------------------------------------

-- Asks for the path from where you stand. From "player" SPF knows which floor you are on (needs API
-- minor 13); a fixed place otherwise.
local function askFromYou(A, owner, me, to, answer)
    local started, why = false, nil
    if A.version > 2 or (A.minor or 0) >= 13 then started, why = ask(A.WalkPath, owner, "player", to, answer) end
    if not started and why ~= "combat" and why ~= "loading" then
        local here = place(me)
        if here then started, why = ask(A.WalkPath, owner, here, to, answer) end
    end
    return started, why
end

-- The walk you are on is known, or can't be: the route shown no longer rests on a guess for it.
local function settled()
    local r = ns.Route.current
    if r and r.guess then
        r.guess = nil
        ns.Fire("PROGRESS_UPDATED")
    end
end

-- Close by, or inside an objective's area, head straight for it: there is nothing to steer round.
local function isNear(me, target)
    return straight(me, target) <= math.max(SHORT, target.area and target.radius or 0)
end

---Whether the walk from where you stand to target is still a guess that SPF could replace.
function Walks.Guessed(from, target)
    local A = refresh() and api()
    if not A or type(A.WalkPath) ~= "function" or from.inst ~= target.inst or ns.Flights.NoWalk(from, target)
        or isNear(from, target) or lookup(keyOf(from), keyOf(target)) ~= nil then
        return false
    end
    return not measuredNear(from, keyOf(target))
end

---Measures that walk. done("longer"): longer than the planner counted, which it now knows.
---done("measured"), done("failed"): SPF has no answer; done("combat"): it can't look now. done returns
---whether it used the answer; if not, the route is planned again when it needs to be.
function Walks.Measure(from, target, done)
    local k = keyOf(target)
    if firstWalk and firstWalk.key == k then firstWalk.done = done; return end -- already on its way
    local job = { key = k, done = done }
    firstWalk = job
    local function start()
        if firstWalk ~= job then return end
        local A, to = active and api(), place(target)
        local started, why
        if A and to then
            started, why = askFromYou(A, OWNER_FIRST, from, to, ns.Safe(function(path, reason)
                if firstWalk ~= job then return end
                firstWalk = nil
                local yards = not reason and type(path) == "table" and path.yards
                if type(yards) ~= "number" then
                    setCost(keyOf(from), k, false)
                    settled()
                    job.done("failed")
                    return
                end
                local longer = longerThanPlanned(from, target, yards)
                learnFromYou(from, target, yards)
                local pts = worldPath(path.waypoints)
                if pts then -- the arrow and maps can follow it at once
                    live, liveToken, steerIndex = { key = k, points = pts, yards = yards }, nil, nil
                    liveAt, liveFrom = GetTime(), from
                end
                settled()
                if not job.done(longer and "longer" or "measured") and longer then
                    surprised, urgent = true, true
                    tryReplan()
                end
            end))
        end
        if started then return end
        if why == "loading" then ns.After(0.5, start); return end
        firstWalk = nil
        if why ~= "combat" then setCost(keyOf(from), k, false) end
        job.done(why == "combat" and why or "failed")
    end
    start()
end

local function requestLive(A, target, me)
    local k = keyOf(target)
    local to = place(target)
    if not to then return end
    local token = {}
    liveToken, liveAt, liveFrom, liveFor = token, GetTime(), me, k
    local answer = ns.Safe(function(path, reason)
        if liveToken ~= token then return end
        liveToken = nil
        local pts = not reason and type(path) == "table" and worldPath(path.waypoints)
        live = pts and { key = k, points = pts, yards = path.yards } or { key = k, failed = true }
        steerIndex = nil
        ns.Fire("WALKS_UPDATED")
        settled()
        if pts and type(path.yards) == "number" then
            -- Longer than planned, another way there may be quicker. Not when shorter: what is learned
            -- here only ever raises a guess, so that would plan again and again.
            checkUrgent(me, target, path.yards)
            learnFromYou(me, target, path.yards)
            tryReplan()
        end
    end)
    local started, why = askFromYou(A, OWNER_LIVE, me, to, answer)
    if not started then
        if liveToken == token then liveToken = nil end
        if why ~= "combat" and why ~= "loading" then
            live = { key = k, failed = true }
            settled()
        end
    end
end

local function updateLive()
    local A = refresh() and api()
    local target = A and type(A.WalkPath) == "function" and liveTarget()
    local px, py, pinst = ns.Flights.PlayerPosition()
    local me = target and px and { x = px, y = py, inst = pinst }
    if not me or target.inst ~= me.inst or isNear(me, target) then
        if me then settled() end
        if live or liveToken then
            live, liveToken, steerIndex = nil, nil, nil
            ns.Fire("WALKS_UPDATED")
        end
        return
    end
    local changed = false
    local k = keyOf(target)
    if live and live.key ~= k then
        live, steerIndex, changed = nil, nil, true
    end
    -- A request still out for the old target: drop it (a new one cancels it in SPF) and ask now.
    if liveToken and liveFor ~= k then liveToken, liveAt = nil, -huge end
    local need = not live
    if live and live.failed then
        need = GetTime() - liveAt >= LIVE_FAILED_GAP
    elseif live then
        -- Asked again as you go, so the path starts where you are, not at bends you ran past.
        local off = ns.Util.PathProgress(live.points, px, py)
        need = not off or off > OFF_PATH or (liveFrom ~= nil and straight(me, liveFrom) >= LIVE_MOVE)
    end
    local coming = firstWalk and firstWalk.key == k -- Walks.Measure's answer serves as the live path too
    if need and not coming and not liveToken and GetTime() - liveAt >= LIVE_GAP and not InCombatLockdown() then
        requestLive(A, target, me)
    end
    local _, _, idx = Walks.Steer(target, px, py, pinst)
    if idx ~= steerIndex then steerIndex, changed = idx, true end
    if changed then ns.Fire("WALKS_UPDATED") end
end

---The live path's points toward target, when there is one.
function Walks.LivePath(target)
    if not (active and target and live and live.points) or keyOf(target) ~= live.key then return nil end
    return live.points
end

-- The live path toward target and PathProgress's answer for where you are, unless you're far off it.
local function whereOnPath(target, px, py, pinst)
    local pts = Walks.LivePath(target)
    if not pts then return nil end
    if not px then px, py, pinst = ns.Flights.PlayerPosition() end
    if not px or pinst ~= target.inst then return nil end
    local off, idx, sx, sy, remaining = ns.Util.PathProgress(pts, px, py)
    if not off or off > OFF_PATH * 2 then return nil end
    return pts, px, py, idx, sx, sy, remaining
end

---Where the arrow points on the way to target, and the yards left along the path. Unlike Steer's
---bends this moves along smoothly. nil means head straight for target.
---@return number? x, number? y, number? yards
function Walks.Aim(target, px, py, pinst)
    local pts, _, _, idx, sx, sy, remaining = whereOnPath(target, px, py, pinst)
    if not pts or remaining <= AHEAD then return nil end
    local x, y, atEnd = ns.Util.PathAim(pts, idx, sx, sy, AIM_REACH, AIM_SLACK, AHEAD)
    -- The path can end a little beside the stop, at the nearest ground SPF knows.
    if atEnd then x, y = target.x, target.y end
    return x, y, remaining
end

---The live path's next bend ahead, the yards left along the path and the bend's index. A nil bend
---means head straight for target. px, py, pinst: your position, when the caller has it.
---@return table? bend, number? yards, integer? index
function Walks.Steer(target, px, py, pinst)
    local pts, idx, remaining, _
    pts, px, py, idx, _, _, remaining = whereOnPath(target, px, py, pinst)
    if not pts then return nil end
    for j = ns.Util.PathAhead(pts, px, py, idx), #pts - 1 do
        local b = pts[j]
        local dx, dy = b.x - px, b.y - py
        if dx * dx + dy * dy > AHEAD * AHEAD then return b, remaining, j end
    end
    return nil, remaining
end

function Walks.Diagnose()
    local A = api()
    if not A then
        ns.Print("walking paths: Shortest Path Forever not installed (straight lines x ground path factor)")
        return
    end
    local st = Walks.stats
    local queued = #queue + (costJob and 1 or 0)
    ns.Print(("walking paths: Shortest Path Forever API %s.%s, %s; %d searches (%d failed), %d walks known, %d queued, %d paths, %d re-plans%s"):format(
        tostring(A.version), tostring(A.minor or 0), S:Get("walkingPaths") and "on" or "OFF in settings",
        st.searches, st.failed, st.answers, queued, st.paths, st.replans,
        st.refused and (", last refusal: " .. tostring(st.refused)) or ""))
    if live then
        ns.Print(live.failed and "live path: none found to the current target"
            or ("live path: %d points, %d yd"):format(#live.points, live.yards or 0))
    end
end

-- Wiring ----------------------------------------------------------------------------------

ns.On("ROUTE_UPDATED", function(route)
    if not refresh() then return end
    collect(route)
    collectPaths(route)
end)

ns.On("LOGIN", function()
    ns.NewTicker(0.5, updateLive)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        ns.After(1, function()
            pumpCosts()
            pumpPaths()
        end)
    end)
end)

ns.On("SETTING_CHANGED", function(key)
    refresh()
    if key == "walkingPaths" or key == "*" then
        forget()
        ns.Fire("WALKS_UPDATED")
    elseif key == "mapLine" then
        if active then collectPaths(ns.Route.current) end -- the world map's walks, now wanted
    elseif key == "travelSpeed" then
        surprised, urgent = false, false -- the guesses change with the speed; the re-plan the setting starts covers it
    end
end)
