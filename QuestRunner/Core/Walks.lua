-- Walking paths from Shortest Path Forever (SPF), when it is installed and the `walkingPaths`
-- setting is on: real running distances along SPF's walking maps (baked from the game's terrain),
-- so the planner stops pricing walks as straight lines through mountains, and the bends of each
-- walk, so the maps and the arrow follow the way round. Without SPF, or with the setting off,
-- nothing here answers and everything keeps straight lines times the ground path factor.
--
-- Only SPF's query functions are used (ShortestPathForever.API, version 1 or 2: EstimateWalks,
-- WalkPath, NavVersion). Its own guidance (NavigateRoute, Navigate) is never touched.
--
--   costs  after each route, one EstimateWalks search from each point the route walks from (the
--          start, the hearth, every stop) to the stops' spawns and the nearest flight points and
--          docks. Answers are kept for the session per CELL-yard square, dropped when SPF's walking
--          data changes. When they move a walk's price well off the straight-line guess, the route
--          is planned again (Route.Refine, at most every REPLAN_GAP seconds).
--   paths  WalkPath for the route's next walks, for the world map to draw with their bends.
--   live   WalkPath from where you stand to where the arrow points, asked again as you move on
--          (every LIVE_MOVE yards) or stray from it. The arrow and the minimap line head for its
--          next bend still ahead (Walks.Steer, Util.PathAhead).
--
-- SPF runs one search per owner at a time and answers later, under its own frame budget and never
-- in combat, so each kind of request waits in its own queue. Fires "WALKS_UPDATED" when paths
-- arrive or the bend to head for changes.
local _, ns = ...

local Walks = {}
ns.Walks = Walks

local OWNER_COSTS, OWNER_PATHS, OWNER_LIVE = "QuestRunner", "QuestRunner map", "QuestRunner arrow"
local CELL = 8             -- yd: points this close share answers
local MAX_TARGETS = 200    -- per search (SPF takes up to 256)
local REACH = 3000         -- yd: farther walks keep the straight-line guess (flying wins there anyway)
local PATH_LEGS = 4        -- the route's next legs drawn with their bends
local REPLAN_GAP = 20      -- s between re-plans caused by walking costs
local SURPRISE = 0.15      -- a walk this far off the guess (and at least SURPRISE_S) is worth a re-plan
local SURPRISE_S = 10
local OFF_PATH = 20        -- yd from the live path before asking for a new one
local LIVE_MOVE = 25       -- yd moved since the live path was asked for before asking again
local LIVE_GAP = 3         -- s between live path requests
local LIVE_FAILED_GAP = 15 -- s before asking again for a live path SPF could not find
local AHEAD = 12           -- yd: a bend this close counts as reached
local SHORT = 30           -- yd: a target this close needs no path
Walks.REFINE_REASON = "walking paths"

local sqrt, floor, huge = math.sqrt, math.floor, math.huge

local active = false     -- SPF is there and the setting is on (refresh())
local costs = {}         -- from key -> { to key -> yards or false }
local paths = {}         -- from key -> { to key -> { world points } or false }
local queue, pathQueue = {}, {}
local costJob, pathJob   -- the request under way
local navVersion
local live               -- { key, points, yards } or { key, failed = true }
local liveToken, liveAt = nil, -huge
local liveFor            -- the target key the live request under way is for
local liveFrom           -- where you stood when the live path was asked for
local steerIndex         -- the live path's bend the arrow heads for, to notice a change
local surprised, lastReplan = false, -huge
local keyCache = setmetatable({}, { __mode = "k" })

Walks.stats = { searches = 0, answers = 0, failed = 0, paths = 0, replans = 0, refused = nil }

local function S() return ns.Settings end

local function api()
    local spf = ShortestPathForever
    local A = type(spf) == "table" and spf.API
    if type(A) ~= "table" or (A.version ~= 1 and A.version ~= 2) then return nil end
    if type(A.EstimateWalks) ~= "function" then return nil end
    return A
end

-- Reads whether walking paths are in use into `active`, which the hot lookups check. Called on
-- each route, each live-path tick and each setting change, so SPF appearing or going is noticed.
local function refresh()
    active = (S():Get("walkingPaths") and api() ~= nil) and true or false
    return active
end

---Walking paths are in use: SPF is there and the setting is on.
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

-- A route point as SPF names places: a uiMapID and 0-1 position on it.
local function place(p)
    local map, x, y = ns.Flights.MapPosition(p)
    -- SPF refuses a whole search for one place off its map.
    if not map or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return { map = map, x = x, y = y }
end

-- An SPF place back as a world point.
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
    local v = row and row[kb]
    if v == nil then
        row = costs[kb]
        v = row and row[ka]
    end
    return v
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
    wipe(paths)
    wipe(queue)
    wipe(pathQueue)
    costJob, pathJob, liveToken, liveFor = nil, nil, nil, nil
    live, steerIndex, liveFrom = nil, nil, nil
    surprised = false
end

-- Drops what was learnt when SPF's walking data changes (a new SPF version).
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

---Yards to walk from a to b along SPF's walking map, once known: a number, false when SPF found no
---way, nil when not known (or walking paths are off).
function Walks.Yards(a, b)
    if not active or a.inst ~= b.inst then return nil end
    return lookup(keyOf(a), keyOf(b))
end

---Seconds to walk from a to b along SPF's walking map at your ground speed (speed, when the caller
---has it already), or nil where it isn't known or SPF found no way (callers keep their
---straight-line guess: Flights.WalkTime).
function Walks.Time(a, b, speed)
    local y = Walks.Yards(a, b)
    if y then return y / (speed or ns.Flights.GroundSpeed()) end
    return nil
end

-- Requests ------------------------------------------------------------------------------------

-- Starts an SPF request: true, or false and why SPF refused it ("error" when it raised).
local function ask(fn, ...)
    local ok, cancel, why = pcall(fn, ...)
    if ok and cancel then return true end
    if not ok then ns.Debug("Shortest Path Forever:", cancel) end
    return false, ok and why or "error"
end

-- Puts a refused job back when SPF will take it later: after combat (PLAYER_REGEN_ENABLED pumps
-- the queues again) or a moment after it finishes loading. true when it did.
local function later(q, job, why, pump)
    if why ~= "combat" and why ~= "loading" then return false end
    table.insert(q, 1, job)
    if why == "loading" then ns.After(5, pump) end
    return true
end

-- Costs ---------------------------------------------------------------------------------------

local function tryReplan()
    if not surprised or #queue > 0 or costJob then return end
    local wait = lastReplan + REPLAN_GAP - GetTime()
    if wait > 0 then
        ns.After(wait + 0.1, tryReplan)
        return
    end
    surprised = false
    lastReplan = GetTime()
    Walks.stats.replans = Walks.stats.replans + 1
    ns.Route.Refine()
end

local function record(job, answer, reason)
    local kf = keyOf(job.from)
    local ok = type(answer) == "table" and not reason
    if not ok then Walks.stats.failed = Walks.stats.failed + 1 end
    local gs, speed = ns.Flights.WalkSpeed(), ns.Flights.GroundSpeed()
    for i, p in ipairs(job.points) do
        local y = ok and answer[i]
        if type(y) == "number" and y >= 0 then
            setCost(kf, keyOf(p), y)
            Walks.stats.answers = Walks.stats.answers + 1
            local guess, t = straight(job.from, p) / gs, y / speed
            local diff = math.abs(t - guess)
            if diff > SURPRISE_S and diff > SURPRISE * guess then surprised = true end
        else
            setCost(kf, keyOf(p), false)
        end
    end
end

-- Starts the next search, unless one is under way.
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
                table.insert(queue, 1, { from = job.from, targets = second })
                table.insert(queue, 1, { from = job.from, targets = first })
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

-- Queues a search from each point the route walks from to the places it may walk to: the stops'
-- spawns, and the flight points and docks the planner would walk to from there.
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
    end

    local origins = {}
    -- A re-plan for walking costs starts wherever you stand by then: searching from there again
    -- would only re-plan again, so it walks from the stops it knows.
    if route.reason ~= Walks.REFINE_REASON then origins[1] = route.start end
    local usesHearth = false
    for _, leg in ipairs(route.legs) do
        origins[#origins + 1] = leg.cand
        if leg.viaHearth then usesHearth = true end
    end
    if usesHearth and route.hearth then origins[#origins + 1] = route.hearth end

    local queued = {}
    for _, job in ipairs(queue) do queued[keyOf(job.from)] = true end
    if costJob then queued[keyOf(costJob.from)] = true end
    local nodes = ns.Flights.Network().nodes
    local reach2 = REACH * REACH
    for _, o in ipairs(origins) do
        local ko = o and o.inst and keyOf(o)
        if ko and not queued[ko] then
            queued[ko] = true
            local targets, tseen = {}, {}
            local function consider(p)
                if p.inst ~= o.inst then return end
                local dx, dy = p.x - o.x, p.y - o.y
                local d2 = dx * dx + dy * dy
                if d2 > reach2 then return end
                local kp = keyOf(p)
                if kp == ko or tseen[kp] or lookup(ko, kp) ~= nil then return end
                tseen[kp] = true
                targets[#targets + 1] = { p = p, d = d2 }
            end
            for _, p in ipairs(spots) do consider(p) end
            for _, e in ipairs(ns.Flights.NearestNodes(o, nodes)) do consider(nodes[e.i]) end
            if #targets > 0 then
                table.sort(targets, function(a, b) return a.d < b.d end)
                local list = {}
                for i = 1, math.min(MAX_TARGETS, #targets) do list[i] = targets[i].p end
                queue[#queue + 1] = { from = o, targets = list }
            end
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

---The bends of the walk from a to b, as world points from a's end to b's, once SPF has found them;
---nil otherwise.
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
                    if type(path.yards) == "number" then setCost(keyOf(job.a), keyOf(job.b), path.yards) end
                    ns.Fire("WALKS_UPDATED")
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

-- Queues paths for the walks of the route's next few legs. The walk from where you stand is the
-- live path's.
local function collectPaths(route)
    if not route or #route.legs == 0 or not S():On("mapLine") then return end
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

-- Where the arrow points now (the stop, or the flight master or dock on the way), when it is a walk
-- from here on this continent.
local function liveTarget()
    local leg = ns.Route.Next()
    if not leg or leg.viaHearth or ns.Flights.OnTaxi() then return nil end
    return ns.Route.NavPoint(leg)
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
    end)
    -- From "player" SPF knows which floor you are on (needs API minor 13); a fixed place otherwise.
    local started, why = false, nil
    if A.version > 2 or (A.minor or 0) >= 13 then started, why = ask(A.WalkPath, OWNER_LIVE, "player", to, answer) end
    if not started and why ~= "combat" and why ~= "loading" then
        local here = place(me)
        if here then started, why = ask(A.WalkPath, OWNER_LIVE, here, to, answer) end
    end
    if not started then
        if liveToken == token then liveToken = nil end
        if why ~= "combat" and why ~= "loading" then live = { key = k, failed = true } end
    end
end

-- Keeps the live path current; fires WALKS_UPDATED (once) when it or the bend to head for changes.
local function updateLive()
    local A = refresh() and api()
    local target = A and type(A.WalkPath) == "function" and liveTarget()
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    local me = target and px and { x = px, y = py, inst = pinst }
    -- Close by, or inside an objective's area, head straight for it: there is nothing to steer round.
    local near = SHORT
    if target and target.area and target.radius and target.radius > near then near = target.radius end
    if not me or target.inst ~= me.inst or straight(me, target) <= near then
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
    if need and not liveToken and GetTime() - liveAt >= LIVE_GAP and not InCombatLockdown() then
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

---Where to head for now on the way to target: the live path's next bend still ahead, the yards
---left along the path, and the bend's index. nil (and maybe the yards) when you should head
---straight for target: no path yet, you left it, or only the target itself is left. px, py, pinst:
---where you stand, when the caller has it already.
---@return table? bend, number? yards, integer? index
function Walks.Steer(target, px, py, pinst)
    local pts = Walks.LivePath(target)
    if not pts then return nil end
    if not px then px, py, pinst = ns.HBD:GetPlayerWorldPosition() end
    if not px or pinst ~= target.inst then return nil end
    local off, idx, _, _, remaining = ns.Util.PathProgress(pts, px, py)
    if not off or off > OFF_PATH * 2 then return nil end
    for j = ns.Util.PathAhead(pts, px, py, idx), #pts - 1 do
        local b = pts[j]
        local dx, dy = b.x - px, b.y - py
        if dx * dx + dy * dy > AHEAD * AHEAD then return b, remaining, j end
    end
    return nil, remaining
end

---Prints what walking paths are doing, for /qr debug.
function Walks.Diagnose()
    local A = api()
    if not A then
        ns.Print("walking paths: Shortest Path Forever not installed (straight lines x ground path factor)")
        return
    end
    local st = Walks.stats
    local queued = #queue + (costJob and 1 or 0)
    ns.Print(("walking paths: Shortest Path Forever API %s.%s, %s; %d searches (%d failed), %d walks known, %d queued, %d paths, %d re-plans%s"):format(
        tostring(A.version), tostring(A.minor or 0), S():Get("walkingPaths") and "on" or "OFF in settings",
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
        surprised = false -- the guesses change with the speed; the re-plan the setting starts covers it
    end
end)
