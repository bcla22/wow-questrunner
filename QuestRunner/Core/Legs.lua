-- The route's legs as you follow them: where to head right now, and how long each still takes.
local _, ns = ...
local L = ns.L

local Legs = {}
ns.Legs = Legs

local S, QL = ns.Settings, ns.QuestLog

---Yards from the player to a point, or nil when that can't be known (no position, another continent).
function Legs.DistanceTo(p)
    if not p then return nil end
    local px, py, pinst = ns.Flights.PlayerPosition()
    if not px or p.inst ~= pinst then return nil end
    local dx, dy = p.x - px, p.y - py
    return math.sqrt(dx * dx + dy * dy)
end

---Whether a point is in a candidate's area, or at most slack yards outside it.
function Legs.InsideArea(cand, x, y, inst, slack)
    if not cand.area or cand.inst ~= inst then return false end
    local dx, dy = cand.x - x, cand.y - y
    return dx * dx + dy * dy <= ((cand.radius or 0) + slack) ^ 2
end

---Whether the thing to do now is to use the hearthstone: until then, no place on this leg is worth heading to.
function Legs.HearthFirst(leg)
    return leg ~= nil and leg.viaHearth and leg == ns.Route.Next() and not ns.Flights.InFlightTo() or false
end

-- Where to head for a leg right now, and true when that is the flight point you are landing at.
local function navPoint(leg)
    local landing = ns.Flights.InFlightTo()
    if landing and leg == ns.Route.Next() then return landing, true end
    local t = leg.transit
    if t then return t.from, false end
    return leg.cand, false
end

---NavTarget without the label, for callers that run often; nil before a hearth.
function Legs.NavPoint(leg)
    if Legs.HearthFirst(leg) then return nil end
    return (navPoint(leg))
end

local RIDE_LABEL = { boat = L["Boat to %s, at %s"], zeppelin = L["Zeppelin to %s, at %s"], tram = L["Tram to %s, at %s"],
    portal = L["Portal to %s, at %s"] }

---Where to head right now: the departure flight master on a flight leg, else the stop.
---@return table point, string label
function Legs.NavTarget(leg)
    local p, landing = navPoint(leg)
    if landing then return p, L["Landing at %s"]:format(p.name) end
    local t = leg.transit
    if t then
        if t.kind == "flight" then return p, L["Flight master, %s"]:format(t.from.name) end
        return p, RIDE_LABEL[t.kind]:format(t.to.name, t.from.name)
    end
    if leg.stop.kind == "objective" then
        return p, leg.stop.name .. ns.Util.ProgressText(QL.Progress(leg.stop))
    end
    return p, leg.stop.name
end

local function workTime(leg)
    local st = leg.stop
    if st.kind ~= "objective" then return 0 end
    local now = QL.Progress(st)
    if now and now.need then return math.max(1, now.need - (now.have or 0)) * S:Get("objectiveSeconds") end
    return st.work or 0
end

-- Leg times are asked for often while nothing changed, so they are kept until you move or take off,
-- your speed changes, or QL.version or ns.generation does.
local memo = {}
local function memoFresh()
    local px, py, pinst = ns.Flights.PlayerPosition()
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
    if index == 1 and ns.Route.costFn and not leg.viaHearth then
        local px, py, pinst = ns.Flights.PlayerPosition()
        local station = ns.Flights.TramTo(leg)
        local ahead = station or ns.Flights.InFlightTo()
        if ahead then
            -- What is left of the ride (all of it in the tram, which gives no position), then on from its end.
            local rest = station and ns.Flights.TRAM_WAIT + ns.Flights.TRAM
                or (Legs.DistanceTo(ahead) or 0) / ns.Flights.FLIGHT_SPEED
            local ok, c = pcall(ns.Route.costFn, ahead, leg.cand)
            if ok and c then travel = rest + c end
        elseif px then
            -- On foot along a measured path: what is left of it. Otherwise priced from here.
            local _, yards
            if not leg.transit then _, yards = ns.Walks.Steer(leg.cand, px, py, pinst) end
            if yards then
                travel = ns.Flights.RunTime(yards)
            else
                local ok, c = pcall(ns.Route.costFn, { x = px, y = py, inst = pinst }, leg.cand)
                if ok and c then travel = c end
            end
        end
        -- Inside an objective area there is nothing left to travel.
        if px and Legs.InsideArea(leg.cand, px, py, pinst, 0) then travel = 0 end
    end
    return travel + workTime(leg)
end

---Seconds for one leg, travel plus objective work. Only leg 1 is priced live from where you stand.
function Legs.LegTime(leg, index)
    if index ~= 1 then return legTime(leg, index) end
    memoFresh()
    if memo.leg1 ~= leg then memo.leg1, memo.leg1Time = leg, legTime(leg, 1) end
    return memo.leg1Time
end

function Legs.RemainingTime()
    local r = ns.Route.current
    if not r then return 0 end
    memoFresh()
    if memo.legs ~= r.legs then
        local t = 0
        for i, leg in ipairs(r.legs) do t = t + Legs.LegTime(leg, i) end
        memo.legs, memo.remaining = r.legs, t
    end
    return memo.remaining
end
