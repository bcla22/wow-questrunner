-- Alerts: a message in the middle of the screen (or in chat), with a sound, when you reach a stop or
-- its flight master, finish an objective, the next stop changes after a re-plan, the route is
-- done, or everything for a dungeon you prepare for is picked up (with the "route is done"
-- switch); and the run's summary in chat at the end. Each one has its own switch (group "Alerts").
local _, ns = ...

local Alerts = {}
ns.Alerts = Alerts

local CHECK_EVERY = 0.5
local FLIGHT_MASTER_REACH = 15 -- yd
-- Re-plans the player asked for themselves; no "new next stop" alert for those.
local SILENT_REASONS = { ["manual next stop"] = true, ["skipped a stop"] = true, ["restored skipped stops"] = true,
    ["skipped a quest"] = true, ["restored a skipped quest"] = true, ["ticked a quest"] = true }

local announced = {} -- keys alerted during this run

local function S() return ns.Settings end
local function C() return ns.UICommon end

local function check()
    local s = S()
    if not s:Get("enabled") or not s:Get("alertArrival") then return end
    local leg = ns.Route.Next()
    if not leg or ns.Flights.InFlightTo() then return end
    -- At the stop itself (also when you walked instead of taking the planned flight).
    local key = "at:" .. leg.stop.key
    if C().Arrived(leg) then
        if not announced[key] then
            announced[key] = true
            C().Alert("arrival", C().ActionText(leg))
        end
        return
    end
    -- At the flight master the leg starts from.
    local t = leg.transit
    if t and t.kind == "flight" and not leg.viaHearth then
        local fmKey = "fm:" .. leg.stop.key .. ":" .. (t.from.name or "")
        local d = C().DistanceTo(t.from)
        if d and d <= FLIGHT_MASTER_REACH and not announced[fmKey] then
            announced[fmKey] = true
            C().Alert("arrival", ("Fly to %s"):format(t.to.name), 0.45, 0.8, 1)
        end
    end
end

function Alerts.Reset()
    wipe(announced)
end

ns.On("LOGIN", function()
    ns.NewTicker(CHECK_EVERY, check)
end)

ns.On("OBJECTIVE_DONE", function(entry)
    if not S():On("alertObjective") then return end
    C().Alert("objective", ("Done: %s (%s)"):format(entry.name, entry.quests[1] or "?"), 0.3, 1, 0.3)
end)

local lastLegs = 0
ns.On("ROUTE_UPDATED", function(route)
    local n = route and #route.legs or 0
    if lastLegs == 0 and n > 0 then Alerts.Reset() end
    lastLegs = n
    local ch = route and route.change
    if not (ch and ch.nextChanged and n > 0) or SILENT_REASONS[route.reason or ""] then return end
    if not S():On("alertNext") then return end
    C().Alert("change", ("New next stop: %s"):format(route.legs[1].stop.name), 0.45, 0.8, 1)
end)

ns.On("ROUTE_COMPLETE", function(sm)
    local s = S()
    if not s:Get("enabled") then return end
    if s:Get("alertComplete") then C().Alert("complete", "Route done.", 0.3, 1, 0.3) end
    if s:Get("summary") then ns.Print("run summary: " .. ns.UICommon.SummaryText(sm) .. ".") end
end)

ns.On("GOAL_CHANGED", function(event, state)
    if event ~= "ready" or not state then return end
    local s = S()
    if not s:Get("enabled") then return end
    if s:Get("alertComplete") then
        local many = state.dungeons and #state.dungeons > 1
        C().Alert("complete", ("Ready for %s: %s. Head for the %s."):format(state.name,
            ns.Util.Plural(state.have, "quest"), many and "entrances" or "entrance"), 0.3, 1, 0.3)
    end
    if state.fullLeft then
        ns.Print(("your quest log is full, so these were left out: %s. Make room and they join the route."):format(state.fullLeft))
    end
end)
