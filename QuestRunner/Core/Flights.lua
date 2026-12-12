-- Travel: which flight points you know, the travel network (flight paths from Data/Flights.lua and
-- boats/zeppelins from Data/Transports.lua, both copied from OpenMap), and the travel-time cost
-- function the route planner uses.
--
-- All costs are seconds. A leg costs the cheapest of running straight there, or running into the
-- network, any mix of flights, boats/zeppelins and running between them, and running out again.
-- Running is a straight line times the ground path factor, or the real way round where Shortest
-- Path Forever has measured it (Core/Walks.lua); runs between flight points and docks stay straight.
-- Crossing to another continent always goes through a boat or zeppelin your faction can take.
local _, ns = ...

local Flights = {}
ns.Flights = Flights

Flights.FLIGHT_SPEED = 29.6 -- yd/s: a timed Stormwind -> Lakeshire flight, 3342 yd in 113 s
Flights.TAKEOFF = 20        -- s: reaching and talking to the flight master, take-off and landing
Flights.HOP = 3             -- s: each stop on a multi-hop flight
Flights.SPEEDS = { run = 7, mount = 11.2, epic = 14 } -- yd/s
Flights.WAIT = 120          -- s: average wait for a boat or zeppelin
Flights.CROSSING = 150      -- s: sailing between continents
Flights.FERRY = 60          -- s: a short crossing on the same continent (Rut'theran, Feathermoon)
local NEAREST = 6           -- network points (flight points, docks) considered at each end of a leg

local LEARNED = { CURRENT = true, REACHABLE = true, UNREACHABLE = true } -- as OpenMap reads them
local WALK = { kind = "walk" } -- shared, read-only: how[i][j] for every walking pair in the network
local huge, sqrt = math.huge, math.sqrt

local net            -- built network, see Flights.Network
local nameToIds      -- flight point name -> { ids }
local continentMaps  -- instance -> continent uiMapID

local function S() return ns.Settings end

local function nodesData() return ns.Data.flights and ns.Data.flights.nodes or {} end

local function playerFactionNumber()
    local f = UnitFactionGroup("player")
    return f == "Alliance" and 1 or (f == "Horde" and 2 or 0)
end

local function known()
    QuestRunnerCharDB.flightsKnown = QuestRunnerCharDB.flightsKnown or {}
    return QuestRunnerCharDB.flightsKnown
end

local myFaction -- read once it is known: a character's faction doesn't change in a session
local function factionOk(n)
    local mine = myFaction or playerFactionNumber()
    if mine ~= 0 then myFaction = mine end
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

---Marks flight points as known by name; returns how many were new.
local function learnNames(names)
    local k, added = known(), 0
    for name in pairs(names) do
        for _, id in ipairs(idsForName(name)) do
            local n = nodesData()[id]
            if factionOk(n) and classOk(n) and not k[id] then
                k[id] = true
                added = added + 1
            end
        end
    end
    return added
end

function Flights.Invalidate()
    net = nil
end

function Flights.GroundSpeed()
    local mode = S():Get("travelSpeed")
    if mode == "auto" then
        mode = (UnitLevel("player") or 1) >= 40 and "mount" or "run"
    end
    return Flights.SPEEDS[mode] or Flights.SPEEDS.run
end

---Ground speed for planning: your speed divided by the ground path factor, since real paths wind
---around hills, rivers and walls while the planner measures straight lines.
function Flights.WalkSpeed()
    return Flights.GroundSpeed() / (S():Get("walkFactor") or 1)
end

function Flights.KnownCount()
    local count = 0
    for id in pairs(known()) do if nodesData()[id] then count = count + 1 end end
    return count
end

local CONTINENT_NAMES = { [0] = "Eastern Kingdoms", [1] = "Kalimdor" }

---Name of a continent on which this character knows no flight points yet, or nil. The game only
---tells an addon which flight points you have when a flight master's map is open, and then only the
---ones on that continent, so a continent stays unknown until you open a flight master there once.
function Flights.UnknownContinent(inst)
    if not inst or not S():Get("useFlights") or S():Get("flightsAssumeAll") then return nil end
    local k, any = known(), false
    for id, n in pairs(nodesData()) do
        if n[2] == inst and factionOk(n) and classOk(n) then
            if k[id] then return nil end
            any = true
        end
    end
    return any and (CONTINENT_NAMES[inst] or ("continent " .. inst)) or nil
end

-- Flight master NPC names per flight point, read from Questie (nearest spawn within 120 yd).
local function linkFlightMasters(nodes)
    local fms = ns.Data.flightMasters
    if not fms or not next(fms) then return end
    local mine = ns.PlayerFactionCode()
    for _, fm in pairs(fms) do
        if (not fm[2]) or fm[2] == "AH" or fm[2] == mine then
            for map, coords in pairs(fm[3] or {}) do
                for i = 1, #coords - 1, 2 do
                    local x, y, inst = ns.HBD:GetWorldCoordinatesFromZone(coords[i] / 100, coords[i + 1] / 100, map)
                    if x then
                        for _, node in ipairs(nodes) do
                            if node.kind == "flight" and node.inst == inst then
                                local dx, dy = node.x - x, node.y - y
                                local d = sqrt(dx * dx + dy * dy)
                                if d < 120 and (not node.fmDist or d < node.fmDist) then
                                    node.fm, node.fmDist = fm[1], d
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

---The travel network: known flight points (when flights are on) and the docks of the boats and
---zeppelins your faction can take, with the fastest time between every pair of them by any mix of
---walking, flying and sailing, and the next hop on that fastest way. Rebuilt when what you know,
---the settings or your ground speed change.
function Flights.Network()
    local gs = Flights.WalkSpeed()
    if net and net.gs == gs then return net end
    local useFlights = S():Get("useFlights")
    local assumeAll = S():Get("flightsAssumeAll")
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

    -- Docks, named after the nearest flight point's town ("Stormwind docks").
    local function dockName(kind, routeName, inst, x, y)
        local best, bestD
        for _, n in pairs(nodesData()) do
            if n[2] == inst then
                local d = (n[3] - x) ^ 2 + (n[4] - y) ^ 2
                if not bestD or d < bestD then best, bestD = n[1], d end
            end
        end
        -- No flight point nearby (within ~1200 yd): name it after the route instead.
        if not best or bestD > 1200 * 1200 then return routeName .. (kind == "zeppelin" and " zeppelin" or " boat") end
        return best:match("^([^,]+)") .. (kind == "zeppelin" and " zeppelin tower" or " docks")
    end
    local crossings = {}
    local mine = playerFactionNumber()
    for _, t in ipairs(ns.Data.transports or {}) do
        local kind, name, fac = t[1], t[2], t[3]
        if fac == 3 or fac == mine then
            local a = { kind = "dock", name = dockName(kind, name, t[4], t[5], t[6]), inst = t[4], x = t[5], y = t[6] }
            local b = { kind = "dock", name = dockName(kind, name, t[7], t[8], t[9]), inst = t[7], x = t[8], y = t[9] }
            nodes[#nodes + 1] = a
            nodes[#nodes + 1] = b
            local time = Flights.WAIT + (a.inst ~= b.inst and Flights.CROSSING or Flights.FERRY)
            crossings[#crossings + 1] = { #nodes - 1, #nodes, time, kind, name }
        end
    end

    local N = #nodes
    -- Fastest flight between flight points (multi-hop allowed), one take-off overhead per flight.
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

    -- Direct edges between network nodes: walk (same continent), flight, crossing.
    local T, nextHop, how = {}, {}, {}
    for i = 1, N do
        T[i], nextHop[i], how[i] = {}, {}, {}
        local a = nodes[i]
        for j = 1, N do
            local b = nodes[j]
            if i == j then
                T[i][j] = 0
            elseif a.inst == b.inst then
                local dx, dy = a.x - b.x, a.y - b.y
                T[i][j] = sqrt(dx * dx + dy * dy) / gs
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
    for _, c in ipairs(crossings) do
        local a, b, time, kind, name = c[1], c[2], c[3], c[4], c[5]
        for _, pair in ipairs({ { a, b }, { b, a } }) do
            local i, j = pair[1], pair[2]
            if time < T[i][j] then
                T[i][j] = time
                how[i][j] = { kind = kind, name = name }
            end
        end
    end
    -- All pairs, remembering the first hop of each fastest way.
    for m = 1, N do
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
    net = { nodes = nodes, T = T, nextHop = nextHop, how = how, gs = gs, nFlight = nFlight }
    return net
end

---A uiMapID and 0-1 position for a world point, for TomTom (the continent map it is on).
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

---Seconds to walk from a to b on one continent: the real way round where Shortest Path Forever has
---measured it (Core/Walks.lua, at ground speed `speed`, default GroundSpeed), else the straight
---line at walking speed (gs, default WalkSpeed).
function Flights.WalkTime(a, b, gs, speed)
    local t = ns.Walks.Time(a, b, speed)
    if t then return t end
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy) / (gs or Flights.WalkSpeed())
end

---The network nodes on p's continent nearest it in a straight line, at most NEAREST of them:
---{ { i = node index, d = squared yards }, ... }, nearest first. nodes: Network().nodes.
function Flights.NearestNodes(p, nodes)
    local list = {}
    for i, node in ipairs(nodes) do
        if node.inst == p.inst then
            local dx, dy = node.x - p.x, node.y - p.y
            list[#list + 1] = { i = i, d = dx * dx + dy * dy }
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    for k = #list, NEAREST + 1, -1 do list[k] = nil end
    return list
end

---Builds the planner's cost function (seconds) and an explainer for the legs it picked.
---@param continentCost number fallback for a leg between continents with no known way across
---@return function cost(a, b), function explain(a, b) -> steps|nil
---Steps: { { kind = "walk"|"flight"|"boat"|"zeppelin", from = point, to = point, name = string? }, ... }
function Flights.MakeCost(continentCost)
    local network = Flights.Network()
    local gs = network.gs
    local nodes, T = network.nodes, network.T
    local speed = Flights.GroundSpeed()
    local nearestCache = setmetatable({}, { __mode = "k" })
    local pairCache = setmetatable({}, { __mode = "k" })
    local function walk(a, b) return Flights.WalkTime(a, b, gs, speed) end

    -- The nearest network nodes, timed by the walk there (measured where Shortest Path Forever has).
    local function nearest(p)
        local list = nearestCache[p]
        if list then return list end
        list = Flights.NearestNodes(p, nodes)
        for _, e in ipairs(list) do e.t = walk(p, nodes[e.i]) end
        nearestCache[p] = list
        return list
    end

    local function best(a, b)
        local bestC = huge
        if a.inst == b.inst then bestC = walk(a, b) end
        local bi, bj
        local nb = nearest(b)
        for _, ea in ipairs(nearest(a)) do
            if ea.t < bestC then
                local Ti = T[ea.i]
                for _, eb in ipairs(nb) do
                    local c = ea.t + Ti[eb.i] + eb.t
                    if c < bestC - 1e-6 then bestC, bi, bj = c, ea.i, eb.i end
                end
            end
        end
        if bestC == huge then return continentCost end
        return bestC, bi, bj
    end

    local function cost(a, b)
        local row = pairCache[a]
        if not row then row = setmetatable({}, { __mode = "k" }); pairCache[a] = row end
        local c = row[b]
        if not c then c = best(a, b); row[b] = c end
        return c
    end

    -- The way a leg goes, as steps; nil when it is a plain walk (or no way across is known).
    local function explain(a, b)
        if not a or not b then return nil end
        local _, i, j = best(a, b)
        if not i then return nil end
        local steps = {}
        local function add(kind, from, to, name)
            local last = steps[#steps]
            if kind == "walk" and last and last.kind == "walk" then
                last.to = to
            elseif from ~= to then
                steps[#steps + 1] = { kind = kind, from = from, to = to, name = name }
            end
        end
        add("walk", a, nodes[i])
        local u = i
        local guard = 0
        while u ~= j and guard < 64 do
            guard = guard + 1
            local v = network.nextHop[u][j]
            local h = network.how[u][v] or WALK
            add(h.kind, nodes[u], nodes[v], h.name)
            u = v
        end
        add("walk", nodes[j], b)
        for _, st in ipairs(steps) do
            if st.kind ~= "walk" then return steps end
        end
        return nil
    end

    return cost, explain
end

-- Learning and flight state ------------------------------------------------------------------

local onTaxi = false
local flyingTo        -- flight point name picked at the flight master (TakeTaxiNode)
local nodePoints = {} -- name -> point, for where a flight lands

function Flights.OnTaxi()
    return onTaxi or (UnitOnTaxi and UnitOnTaxi("player")) or false
end

-- A flight point by name as a route point; the faction-usable one when the name is shared.
local function pointByName(name)
    if not name then return nil end
    local p = nodePoints[name]
    if p then return p end
    for _, id in ipairs(idsForName(name)) do
        local n = nodesData()[id]
        if factionOk(n) then
            p = { id = id, name = n[1], inst = n[2], x = n[3], y = n[4] }
            nodePoints[name] = p
            return p
        end
    end
end

---While flying: the flight point you are flying to (as picked at the flight master, else the
---route's planned landing). nil on the ground.
function Flights.InFlightTo()
    if not Flights.OnTaxi() then return nil end
    local p = pointByName(flyingTo)
    if p then return p end
    local leg = ns.Route.Next()
    return leg and leg.flight and leg.flight.to or nil
end

local function startFlight()
    if onTaxi then return end
    if UnitOnTaxi and UnitOnTaxi("player") then
        onTaxi = true
        ns.Debug("flying to", flyingTo or "?")
        ns.Fire("FLIGHT_STARTED")
    end
end

ns.On("LOGIN", function()
    -- What OpenMap has already recorded for this character (by flight point name).
    local om = OpenMapCharDB and OpenMapCharDB.worldmap and OpenMapCharDB.worldmap.flightsKnown
    if om then
        local added = learnNames(om)
        if added > 0 then ns.Debug("imported", added, "known flight points from OpenMap") end
    end

    ns.RegisterEvent("TAXIMAP_OPENED", function()
        local names = {}
        for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
            if LEARNED[TaxiNodeGetType(i)] then names[TaxiNodeName(i)] = true end
        end
        local added = learnNames(names)
        if added > 0 then
            ns.Debug("learned", added, "flight points")
            Flights.Invalidate()
            ns.Fire("FLIGHTS_CHANGED")
        end
    end)
    -- Which destination was clicked; the flight itself is confirmed by UnitOnTaxi.
    if TakeTaxiNode then
        hooksecurefunc("TakeTaxiNode", ns.Safe(function(index)
            flyingTo = TaxiNodeName and TaxiNodeName(index) or nil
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

ns.On("SETTING_CHANGED", function(key)
    if key == "flightsAssumeAll" or key == "useFlights" or key == "travelSpeed" or key == "walkFactor" or key == "*" then
        Flights.Invalidate()
    end
end)
