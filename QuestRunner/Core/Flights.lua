-- The travel network and the planner's cost function. All costs are seconds: the cheapest of
-- running straight there, or any mix of flights, boats/zeppelins, the Deeprun Tram, portals and running
-- through the network.
-- Changing continent always takes a boat or zeppelin of your faction.
local _, ns = ...
local L = ns.L

local Flights = {}
ns.Flights = Flights

Flights.FLIGHT_SPEED = 29.6 -- yd/s: a timed Stormwind -> Lakeshire flight, 3342 yd in 113 s
Flights.TAKEOFF = 20        -- s: reaching and talking to the flight master, take-off and landing
Flights.HOP = 3             -- s: each stop on a multi-hop flight
Flights.SPEEDS = { run = 7, mount = 11.2, epic = 14 } -- yd/s
Flights.WAIT = 120          -- s: average wait for a boat or zeppelin
Flights.CROSSING = 150      -- s: sailing between continents
Flights.FERRY = 60          -- s: a short crossing on the same continent (Rut'theran, Feathermoon)
Flights.TRAM_WAIT = 35       -- s: average wait for the Deeprun Tram, two trains half of a 143 s loop apart
Flights.TRAM = 95            -- s: the 59 s ride, ~175 yd on foot inside and two loading screens
Flights.TRAM_SAVES = 120     -- s the tram must save over flying: it swaps one flight for a run, a wait and a second flight master
Flights.PORTAL = 5           -- s: stepping through a portal and its loading screen
Flights.LINKED_WALK = 2      -- x the straight-line guess: an unmeasured walk where you can also fly
Flights.SLOWDOWN = 1.1       -- x a clear run, for measured walks: fights and detours, which a flight doesn't have
Flights.TRAM_MAP = 369       -- the tram's own map, an instance id
local ANCHOR = 500          -- yd: this close to a flight point, a walk is judged as one from there
local NEAREST = 6           -- network points (flight points, docks) considered at each end of a leg

-- Teldrassil's treetop: nobody walks between it and the beach at its foot (Rut'theran Village) or the
-- mainland. North of this on Kalimdor there is only the treetop (yd: the beach ends near 8810, the
-- treetop starts near 9070).
local TREETOP_INST, TREETOP_NORTH = 1, 8940

-- s, by kind of ride: the wait before it and each leg of it. Boats and zeppelins: WAIT, CROSSING, FERRY; the tram: TRAM_WAIT, TRAM.
local RIDE_WAIT = { portal = 0 }
local RIDE_TIME = { portal = Flights.PORTAL }

local LEARNED = { CURRENT = true, REACHABLE = true, UNREACHABLE = true } -- as OpenMap reads them
local WALK = { kind = "walk" } -- shared, read-only: how[i][j] for every walking pair in the network
local WEAK_KEYS = { __mode = "k" }
local huge, sqrt = math.huge, math.sqrt
local maybeYield = ns.Solver.MaybeYield

local net            -- built network, see Flights.Network
local netVersion = 0 -- counts Flights.Invalidate, to tell when a network is out of date before it is built
local nameToIds      -- flight point name -> { ids }
local continentMaps  -- instance -> continent uiMapID

local S = ns.Settings

local function nodesData() return ns.Data.flights and ns.Data.flights.nodes or {} end

local function playerFactionNumber()
    local f = ns.PlayerFactionCode()
    return f == "A" and 1 or (f == "H" and 2 or 0)
end

local function known()
    QuestRunnerCharDB.flightsKnown = QuestRunnerCharDB.flightsKnown or {}
    return QuestRunnerCharDB.flightsKnown
end

local function factionOk(n)
    local mine = playerFactionNumber()
    return n[5] == 3 or n[5] == mine
end

local playerClass -- a character's class never changes, so it is read once
local function classOk(n)
    if not n[6] then return true end
    if not playerClass then playerClass = select(2, UnitClass("player")) end
    return n[6] == playerClass
end

local function idsForName(name)
    if not nameToIds then
        nameToIds = {}
        for id, n in pairs(nodesData()) do
            nameToIds[n[1]] = nameToIds[n[1]] or {}
            table.insert(nameToIds[n[1]], id)
        end
    end
    return nameToIds[name] or {}
end

local function learnId(id)
    local n = nodesData()[id]
    local k = known()
    if n and factionOk(n) and classOk(n) and not k[id] then
        k[id] = true
        return true
    end
    return false
end

---A flight point's id in the data: the client's taxi node id, else by name (names are only shared
---between factions). Names are in the client's language, so the id is what works everywhere.
function Flights.NodeId(clientId, name)
    if clientId and nodesData()[clientId] then return clientId end
    for _, id in ipairs(idsForName(name)) do
        if factionOk(nodesData()[id]) then return id end
    end
end

local function learnNames(names)
    local added = 0
    for name in pairs(names) do
        for _, id in ipairs(idsForName(name)) do
            if learnId(id) then added = added + 1 end
        end
    end
    return added
end

---The open flight map's { [slot] = taxi node id }: the ids Data/Flights.lua uses, in every language.
function Flights.TaxiNodeIds()
    if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID) then return nil end
    local okMap, mapID = pcall(GetTaxiMapID)
    if not okMap or not mapID then return nil end
    local ok, list = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
    if not ok or type(list) ~= "table" then return nil end
    local out = {}
    for _, n in ipairs(list) do
        if type(n) == "table" and n.slotIndex and n.nodeID then out[n.slotIndex] = n.nodeID end
    end
    return next(out) and out or nil
end

function Flights.Invalidate()
    net = nil
    netVersion = netVersion + 1
end

function Flights.GroundSpeed()
    local mode = S:Get("travelSpeed")
    if mode == "auto" then
        mode = (UnitLevel("player") or 1) >= 40 and "mount" or "run"
    end
    return Flights.SPEEDS[mode] or Flights.SPEEDS.run
end

---Speed divided by the ground path factor, since real paths wind while we measure straight lines.
function Flights.WalkSpeed()
    return Flights.GroundSpeed() / (S:Get("walkFactor") or 1)
end

---Seconds to run yards measured along a path.
function Flights.RunTime(yards) return yards / Flights.GroundSpeed() * Flights.SLOWDOWN end

function Flights.KnownCount()
    local count = 0
    for id in pairs(known()) do if nodesData()[id] then count = count + 1 end end
    return count
end

local CONTINENT_NAMES = { [0] = L["Eastern Kingdoms"], [1] = L["Kalimdor"] }

-- The game only reports known flight points while a flight master's map is open, and only for that
-- continent, so a continent stays unknown until you've opened one there.
function Flights.UnknownContinent(inst)
    if not inst or not S:Get("useFlights") or S:Get("flightsAssumeAll") then return nil end
    local k, any = known(), false
    for id, n in pairs(nodesData()) do
        if n[2] == inst and factionOk(n) and classOk(n) then
            if k[id] then return nil end
            any = true
        end
    end
    return any and (CONTINENT_NAMES[inst] or L["continent %d"]:format(inst)) or nil
end

-- Flight master NPC names per flight point, read from Questie (nearest spawn within 120 yd).
local function linkFlightMasters(nodes)
    local fms = ns.Data.flightMasters
    if not fms or not next(fms) then return end
    for fmId, fm in pairs(fms) do
        maybeYield()
        if ns.Stops.Friendly(fm[2]) then
            for _, c in ipairs(ns.Stops.Candidates(fm[3], "npc", fmId, fm[1])) do
                for _, node in ipairs(nodes) do
                    if node.kind == "flight" and node.inst == c.inst then
                        local dx, dy = node.x - c.x, node.y - c.y
                        local d = sqrt(dx * dx + dy * dy)
                        if d < 120 and (not node.fmDist or d < node.fmDist) then
                            node.fm, node.fmId, node.fmDist = c.name, c.id, d
                        end
                    end
                end
            end
        end
    end
end

---"Auberdine, Darkshore" -> "Auberdine": flight point names carry their zone after a comma. For
---display only; the tooltips keep the full name.
function Flights.ShortName(name) return name:match("^([^,]+)") or name end

---True when there is no way on foot between two points on one continent, whatever a straight line says.
function Flights.NoWalk(a, b)
    return a.inst == TREETOP_INST and b.inst == TREETOP_INST and (a.y > TREETOP_NORTH) ~= (b.y > TREETOP_NORTH)
end

-- The nearest flight point within ANCHOR of p: its node index and the seconds to walk there.
local function anchorOf(network, p)
    local a = network.anchors[p]
    if a == nil then
        local best, bestD = nil, ANCHOR * ANCHOR
        for i = 1, network.nFlight do
            local n = network.nodes[i]
            if n.inst == p.inst and not Flights.NoWalk(n, p) then
                local dx, dy = n.x - p.x, n.y - p.y
                local d = dx * dx + dy * dy
                if d <= bestD then best, bestD = i, d end
            end
        end
        a = best and { i = best, t = Flights.WalkTime(p, network.nodes[best], network.gs) } or false
        network.anchors[p] = a
    end
    return a
end

-- A walk's seconds: measured, else the straight-line guess. Flight points are often linked over
-- mountains (Ironforge - Menethil Harbor), where that guess is far too short. So an unmeasured walk
-- from near one flight point to near another takes at least the walk between those two, less the
-- ends (the triangle inequality). The same goes for a walk measured from the flight point near
-- either end, so what was measured where you landed still counts once you've moved off, and for the
-- last walk there measured from where you stood. A walk only measured the other way may be longer this
-- way round (ledges you can drop off but not climb), so these hold for it too.
-- math.huge where there is no way on foot.
local function walkTime(network, a, b)
    if Flights.NoWalk(a, b) then return huge end
    local t, exact = ns.Walks.Time(a, b)
    if exact then return t end
    local from, to = anchorOf(network, a), anchorOf(network, b)
    local nodes = network.nodes
    local linked = from and to and network.linked[from.i][to.i]
    if not t then
        t = Flights.WalkTime(a, b, network.gs)
        if linked then t = math.max(t, linked - from.t - to.t) end
    end
    local measured = from and ns.Walks.Time(nodes[from.i], b)
    if measured then t = math.max(t, measured - from.t) end
    measured = to and ns.Walks.Time(a, nodes[to.i])
    if measured then t = math.max(t, measured - to.t) end
    local stood, yards = ns.Walks.FromYou(b)
    if stood and stood.inst == a.inst then
        local dx, dy = stood.x - a.x, stood.y - a.y
        if dx * dx + dy * dy <= ANCHOR * ANCHOR then
            t = math.max(t, Flights.RunTime(yards) - Flights.WalkTime(stood, a, network.gs))
        end
    end
    return t
end

---What the planner counts for a walk between two points on one continent, in seconds (math.huge: no way on foot).
function Flights.PlannedWalk(a, b) return walkTime(Flights.Network(), a, b) end

---Known flight points and your faction's docks, with the fastest time and next hop between every
---pair. Rebuilt when what you know, the settings or your ground speed change. In a plan, building it
---may take several frames.
function Flights.Network()
    local gs = Flights.WalkSpeed()
    if net and net.gs == gs then return net end
    local version = netVersion
    local useFlights = S:Get("useFlights")
    local assumeAll = S:Get("flightsAssumeAll")
    local k = known()
    local nodes, flightIndex = {}, {}

    if useFlights then
        for id, n in pairs(nodesData()) do
            if factionOk(n) and classOk(n) and (assumeAll or k[id]) then
                nodes[#nodes + 1] = { kind = "flight", id = id, name = n[1], inst = n[2], x = n[3], y = n[4] }
                flightIndex[id] = #nodes
            end
        end
    end
    local nFlight = #nodes

    local function dockName(kind, routeName, inst, x, y, map)
        if map then
            local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
            return info and info.name or routeName
        end
        local best, bestD
        for _, n in pairs(nodesData()) do
            if n[2] == inst then
                local d = (n[3] - x) ^ 2 + (n[4] - y) ^ 2
                if not bestD or d < bestD then best, bestD = n[1], d end
            end
        end
        if kind == "tram" then return L["%s tram station"]:format(best and Flights.ShortName(best) or routeName) end
        if kind == "portal" then return best and Flights.ShortName(best) or routeName end
        -- No flight point nearby (within ~1200 yd): name it after the route instead.
        if not best or bestD > 1200 * 1200 then
            return (kind == "zeppelin" and L["%s zeppelin"] or L["%s boat"]):format(routeName)
        end
        return (kind == "zeppelin" and L["%s zeppelin tower"] or L["%s docks"]):format(Flights.ShortName(best))
    end
    -- Docks are shared by position, so a route's legs meet at the same node.
    local docks = {}
    local function dock(kind, routeName, inst, x, y, map)
        local key = inst .. ":" .. x .. ":" .. y
        local i = docks[key]
        if not i then
            i = #nodes + 1
            nodes[i] = { kind = "dock", name = dockName(kind, routeName, inst, x, y, map), inst = inst, x = x, y = y }
            docks[key] = i
        end
        return i
    end
    -- Rows are one-way legs: routes[i] = { kind, starts = { dock, ... }, onward = { [dock] = next dock } }.
    -- The tram's rows are kept apart, out of T: MakeCost weighs it against the best way without it.
    local routes, byName, trams = {}, {}, {}
    local mine = playerFactionNumber()
    for _, t in ipairs(ns.Data.transports or {}) do
        local kind, name, fac = t[1], t[2], t[3]
        if fac == 3 or fac == mine then
            local a, b = dock(kind, name, t[4], t[5], t[6], t[10]), dock(kind, name, t[7], t[8], t[9], t[11])
            if kind == "tram" then
                trams[#trams + 1] = { from = a, to = b }
            else
                local r = byName[name]
                if not r then
                    r = { kind = kind, starts = {}, onward = {} }
                    byName[name], routes[#routes + 1] = r, r
                end
                if not r.onward[a] then
                    r.onward[a] = b
                    r.starts[#r.starts + 1] = a
                end
            end
        end
    end
    local N = #nodes
    local F = {}
    for i = 1, nFlight do
        F[i] = {}
        for j = 1, nFlight do F[i][j] = (i == j) and 0 or huge end
    end
    local edges = ns.Data.flights and ns.Data.flights.edges or {}
    for e = 1, #edges - 2, 3 do
        local a, b = flightIndex[edges[e]], flightIndex[edges[e + 1]]
        if a and b then
            local t = edges[e + 2] / Flights.FLIGHT_SPEED + Flights.HOP
            if t < F[a][b] then F[a][b] = t end
        end
    end
    for m = 1, nFlight do
        maybeYield()
        local Fm = F[m]
        for i = 1, nFlight do
            local Fi, im = F[i], F[i][m]
            if im < huge then
                for j = 1, nFlight do
                    local c = im + Fm[j]
                    if c < Fi[j] then Fi[j] = c end
                end
            end
        end
    end

    -- linked[i][j]: seconds to walk between two flight points you can also fly between.
    local linked = {}
    for i = 1, nFlight do
        maybeYield()
        linked[i] = {}
        for j = 1, nFlight do
            local a, b = nodes[i], nodes[j]
            if i ~= j and a.inst == b.inst and (F[i][j] < huge or F[j][i] < huge) then
                linked[i][j] = ns.Walks.Time(a, b) or Flights.WalkTime(a, b, gs) * Flights.LINKED_WALK
            end
        end
    end

    local T, nextHop, how = {}, {}, {}
    local built = { nodes = nodes, nFlight = nFlight, linked = linked, anchors = setmetatable({}, WEAK_KEYS),
        T = T, nextHop = nextHop, how = how, trams = trams, gs = gs }
    for i = 1, N do
        maybeYield()
        T[i], nextHop[i], how[i] = {}, {}, {}
        local a = nodes[i]
        for j = 1, N do
            local b = nodes[j]
            if i == j then
                T[i][j] = 0
            elseif a.inst == b.inst and not Flights.NoWalk(a, b) then
                T[i][j] = walkTime(built, a, b)
                how[i][j] = WALK
            else
                T[i][j] = huge
            end
            nextHop[i][j] = j
            if i <= nFlight and j <= nFlight and i ~= j and F[i][j] < huge then
                local c = Flights.TAKEOFF + F[i][j]
                if c < T[i][j] then
                    T[i][j] = c
                    how[i][j] = { kind = "flight" }
                end
            end
        end
    end
    -- From each dock, ride on along the route's legs: a trip past a dock stays aboard there with
    -- one wait for the boat (the Southshore loop sails Menethil -> Southshore -> Auberdine ->
    -- Menethil, so Menethil -> Auberdine goes by way of Southshore).
    for _, r in ipairs(routes) do
        for _, from in ipairs(r.starts) do
            local at, to, via, time = from, r.onward[from], nil, RIDE_WAIT[r.kind] or Flights.WAIT
            local seen = { [from] = true }
            while to and not seen[to] do
                time = time + (RIDE_TIME[r.kind]
                    or nodes[at].inst ~= nodes[to].inst and Flights.CROSSING or Flights.FERRY)
                if time < T[from][to] then
                    T[from][to] = time
                    how[from][to] = { kind = r.kind, via = via and nodes[via] }
                end
                seen[to] = true
                at, via, to = to, to, r.onward[to]
            end
        end
    end
    for m = 1, N do
        maybeYield()
        local Tm = T[m]
        for i = 1, N do
            local Ti, im = T[i], T[i][m]
            if im < huge then
                local nhi, nhim = nextHop[i], nextHop[i][m]
                for j = 1, N do
                    local c = im + Tm[j]
                    if c < Ti[j] then
                        Ti[j] = c
                        nhi[j] = nhim
                    end
                end
            end
        end
    end

    linkFlightMasters(nodes)
    if version ~= netVersion then return Flights.Network() end -- changed meanwhile: build it again
    net = built
    return net
end

function Flights.MapPosition(p)
    if p.map then return p.map, p.mx, p.my end
    if not continentMaps then
        continentMaps = {}
        local HBD = ns.HBD
        for _, id in ipairs(HBD:GetAllMapIDs()) do
            local d = HBD.mapData[id]
            if d and Enum and Enum.UIMapType and d.mapType == Enum.UIMapType.Continent and not continentMaps[d.instance] then
                continentMaps[d.instance] = id
            end
        end
    end
    local map = continentMaps[p.inst]
    if not map then return nil end
    local x, y = ns.HBD:GetZoneCoordinatesFromWorldInstance(p.x, p.y, p.inst, map)
    if not x then return nil end
    p.map, p.mx, p.my = map, x, y
    return map, x, y
end

function Flights.WalkTime(a, b, gs)
    local t = ns.Walks.Time(a, b)
    if t then return t end
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy) / (gs or Flights.WalkSpeed())
end

---At most NEAREST nodes on p's continent that can be walked to: { { i = node index, d = squared yards }, ... }, nearest first.
function Flights.NearestNodes(p, nodes)
    local list = {}
    for i, node in ipairs(nodes) do
        if node.inst == p.inst and not Flights.NoWalk(node, p) then
            local dx, dy = node.x - p.x, node.y - p.y
            list[#list + 1] = { i = i, d = dx * dx + dy * dy }
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    for k = #list, NEAREST + 1, -1 do list[k] = nil end
    return list
end

---@param continentCost number fallback for a leg between continents with no known way across
---@return function cost(a, b), function explain(a, b) -> steps|nil
---Steps: { { kind = "walk"|"flight"|"boat"|"zeppelin"|"tram"|"portal", from = point, to = point, via = point? }, ... }
---(via: the last dock a boat or zeppelin stops at on the way, where you stay aboard)
function Flights.MakeCost(continentCost)
    local network = Flights.Network()
    local nodes, T = network.nodes, network.T
    local nearestFrom, nearestTo = setmetatable({}, WEAK_KEYS), setmetatable({}, WEAK_KEYS)
    local pairCache = setmetatable({}, WEAK_KEYS)
    local function walk(a, b) return walkTime(network, a, b) end

    -- The network points near p, each with the walk from p to it, or (arriving) from it to p.
    local function nearest(p, arriving)
        local cache = arriving and nearestTo or nearestFrom
        local list = cache[p]
        if list then return list end
        list = Flights.NearestNodes(p, nodes)
        for _, e in ipairs(list) do
            local node = nodes[e.i]
            if arriving then e.t = walk(node, p) else e.t = walk(p, node) end
        end
        cache[p] = list
        return list
    end

    -- Calls fn(h, u, v, arg) for each hop u -> v on the network's way from node i to node j (h: its
    -- entry in how), until fn returns true. Returns whether it did. The callbacks are shared
    -- functions, not closures: best runs this for every pair of points.
    local function eachHop(i, j, fn, arg)
        local u, guard = i, 0
        while u ~= j and guard < 64 do -- the guard: an endless loop would freeze the client
            guard = guard + 1
            local v = network.nextHop[u][j]
            if fn(network.how[u][v] or WALK, u, v, arg) then return true end
            u = v
        end
        return false
    end

    local function isRide(h) return h ~= WALK end
    local function addFlight(h, _, _, set) if h.kind == "flight" then set[h] = true end end
    local function isOtherFlight(h, _, _, set) return h.kind == "flight" and not set[h] end

    -- Whether the way from node i to node j has a flight that the way by tram, from ti to tj, does without.
    local function tramSparesFlight(i, j, ti, tj, tram)
        local kept = {}
        eachHop(ti, tram.from, addFlight, kept)
        eachHop(tram.to, tj, addFlight, kept)
        return eachHop(i, j, isOtherFlight, kept)
    end

    -- The quickest way that takes the tram, if under limit seconds: its seconds, first and last
    -- network node, and the tram.
    local function bestByTram(a, b, limit)
        local ride = Flights.TRAM_WAIT + Flights.TRAM
        local bestC, bi, bj, by = limit, nil, nil, nil
        if ride >= limit then return limit end
        for _, tram in ipairs(network.trams) do
            local toTram, i = huge, nil
            for _, e in ipairs(nearest(a)) do
                local c = e.t + T[e.i][tram.from]
                if c < toTram then toTram, i = c, e.i end
            end
            if toTram + ride < bestC then
                for _, e in ipairs(nearest(b, true)) do
                    local c = toTram + ride + T[tram.to][e.i] + e.t
                    if c < bestC then bestC, bi, bj, by = c, i, e.i, tram end
                end
            end
        end
        return bestC, bi, bj, by
    end

    -- Seconds, then the first and last network node (nil: walk straight there) and the tram, if taken.
    local function best(a, b)
        local bestC = huge
        if a.inst == b.inst then bestC = walk(a, b) end
        local bi, bj
        local nb = nearest(b, true)
        for _, ea in ipairs(nearest(a)) do
            if ea.t < bestC then
                local Ti = T[ea.i]
                for _, eb in ipairs(nb) do
                    local c = ea.t + Ti[eb.i] + eb.t
                    -- Only walking, by way of a flight point, is no quicker than the walk itself: it can
                    -- only look so where one of them isn't measured yet.
                    if c < bestC - 1e-6 and eachHop(ea.i, eb.i, isRide) then bestC, bi, bj = c, ea.i, eb.i end
                end
            end
        end
        local tramC, ti, tj, tram = bestByTram(a, b, bestC)
        if tram then
            local saves = bi and tramSparesFlight(bi, bj, ti, tj, tram) and Flights.TRAM_SAVES or 1e-6
            if tramC < bestC - saves then return tramC, ti, tj, tram end
        end
        if bestC == huge then return continentCost end
        return bestC, bi, bj
    end

    local function cost(a, b)
        local row = pairCache[a]
        if not row then row = setmetatable({}, WEAK_KEYS); pairCache[a] = row end
        local c = row[b]
        if not c then c = best(a, b); row[b] = c end
        return c
    end

    local function explain(a, b)
        if not a or not b then return nil end
        local _, i, j, tram = best(a, b)
        if not i then return nil end
        local steps = {}
        local function add(kind, from, to, via)
            local last = steps[#steps]
            if kind == "walk" and last and last.kind == "walk" then
                last.to = to
            elseif from ~= to then
                steps[#steps + 1] = { kind = kind, from = from, to = to, via = via }
            end
        end
        local function addHop(h, u, v) add(h.kind, nodes[u], nodes[v], h.via) end
        add("walk", a, nodes[i])
        eachHop(i, tram and tram.from or j, addHop)
        if tram then
            add("tram", nodes[tram.from], nodes[tram.to])
            eachHop(tram.to, j, addHop)
        end
        add("walk", nodes[j], b)
        for _, st in ipairs(steps) do
            if st.kind ~= "walk" then return steps end
        end
        return nil
    end

    return cost, explain
end

-- The Deeprun Tram ---------------------------------------------------------------------------

---Your world position, or nil where there is none to plan from. The Deeprun Tram has a map of its own
---that joins no other, so a position in it counts as none, as inside an instance.
---@return number? x, number? y, number? inst (TRAM_MAP in the tram)
function Flights.PlayerPosition()
    local x, y, inst = ns.HBD:GetPlayerWorldPosition()
    -- HereBeDragons can take the tram's instance for the city's when the zone changes before the
    -- position does, so the instance's own id is asked too.
    if inst == Flights.TRAM_MAP
        or GetInstanceInfo and ns.Plain((select(8, GetInstanceInfo()))) == Flights.TRAM_MAP then
        return nil, nil, Flights.TRAM_MAP
    end
    return x, y, inst
end

function Flights.InTram()
    return select(3, Flights.PlayerPosition()) == Flights.TRAM_MAP
end

---The tram station you are riding to on this leg, or nil.
function Flights.TramTo(leg)
    local t = leg and leg.transit
    if t and t.kind == "tram" and not leg.viaHearth and Flights.InTram() then return t.to end
    return nil
end

-- Learning and flight state ------------------------------------------------------------------

local onTaxi = false
local flyingTo -- taxi node id picked at the flight master (TakeTaxiNode)

function Flights.OnTaxi()
    return onTaxi or (UnitOnTaxi and UnitOnTaxi("player")) or false
end

-- Cached: callers memoize on the point table, so it must stay the same table.
local idPoints = {}
local function pointById(id)
    if not id then return nil end
    local p = idPoints[id]
    if p then return p end
    local n = nodesData()[id]
    if not n then return nil end
    p = { id = id, name = n[1], inst = n[2], x = n[3], y = n[4] }
    idPoints[id] = p
    return p
end

---nil on the ground.
function Flights.InFlightTo()
    if not Flights.OnTaxi() then return nil end
    local p = pointById(flyingTo)
    if p then return p end
    local leg = ns.Route.Next()
    return leg and leg.flight and leg.flight.to or nil
end

local function startFlight()
    if onTaxi then return end
    if UnitOnTaxi and UnitOnTaxi("player") then
        onTaxi = true
        ns.Debug("flying to node", flyingTo or "?")
        ns.Fire("FLIGHT_STARTED")
    end
end

ns.On("LOGIN", function()
    local om = OpenMapCharDB and OpenMapCharDB.worldmap and OpenMapCharDB.worldmap.flightsKnown
    if om then
        local added = learnNames(om)
        if added > 0 then ns.Debug("imported", added, "known flight points from OpenMap") end
    end

    ns.RegisterEvent("TAXIMAP_OPENED", function()
        local added = 0
        local ids = Flights.TaxiNodeIds() or {}
        for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
            if LEARNED[TaxiNodeGetType(i)] and learnId(Flights.NodeId(ids[i], TaxiNodeName(i))) then
                added = added + 1
            end
        end
        if added > 0 then
            ns.Debug("learned", added, "flight points")
            Flights.Invalidate()
            ns.Fire("FLIGHTS_CHANGED")
        end
    end)
    -- TakeTaxiNode is only the click; UnitOnTaxi confirms the flight.
    if TakeTaxiNode then
        hooksecurefunc("TakeTaxiNode", ns.Safe(function(index)
            local ids = Flights.TaxiNodeIds() or {}
            flyingTo = Flights.NodeId(ids[index], TaxiNodeName and TaxiNodeName(index))
            ns.After(0.3, startFlight)
            ns.After(1, startFlight)
            ns.After(3, function()
                if not onTaxi then flyingTo = nil end -- never took off (no money, cancelled)
            end)
        end))
    end
    ns.RegisterEvent("PLAYER_CONTROL_LOST", function()
        ns.After(0.3, startFlight)
        ns.After(1, startFlight)
    end)
    ns.RegisterEvent("PLAYER_CONTROL_GAINED", function()
        if onTaxi then
            onTaxi = false
            flyingTo = nil
            ns.After(1, function() ns.Fire("FLIGHT_LANDED") end)
        end
    end)
end)

-- Names the nodes in place: the current route's legs share them, so it needs no new plan.
ns.On("FLIGHT_MASTERS_READY", function()
    if net then linkFlightMasters(net.nodes) end
end)

ns.On("SETTING_CHANGED", function(key)
    if S:AffectsAny(key, "network") then Flights.Invalidate() end
end)
