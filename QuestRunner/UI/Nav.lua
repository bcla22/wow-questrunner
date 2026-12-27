-- Arrow to the next stop: TomTom's when installed and chosen, else a built-in one. Along a walking
-- path, TomTom's arrow is taken over through its HijackCrazyArrow API, since it would otherwise
-- count straight-line yards to its waypoint. Without that API, or when another addon holds the
-- arrow, the waypoint goes on the next bend (or stays on the stop, by the arrowDirection setting)
-- with the yards left in its title. A waypoint of the player's own keeps the arrow until the route
-- moves to another stop. While you're dead there is no arrow: the way back to your corpse belongs
-- to the addons that guide it. Before a hearth there is nowhere to head: the built-in frame says to
-- use it, in TomTom's place too, since a TomTom waypoint can only point somewhere.
local _, ns = ...
local L = ns.L

local Nav = {}
ns.Nav = Nav

local Common = ns.UICommon
local ARROW_TEX = "Interface\\AddOns\\QuestRunner\\Media\\arrow.png"

local tomtomUid, tomtomKey, tomtomTitle, tomtomStop
local hijackFn, hijackTarget -- the OnUpdate we gave TomTom's arrow while we hold it, and its stop
local arrowTarget            -- TomTom's arrow target, from its ArrowTargetChanged callback
local callbacksFor           -- the TomTom table that callback is registered with
local alongShown             -- the yards left in the fallback title, while it shows them
local heldStop, heldTarget   -- the stop we have no waypoint for because of a hearth, and TomTom's target as it began
local arrowFrame

local function tomtomAvailable()
    return TomTom and TomTom.AddWaypoint and TomTom.RemoveWaypoint and true or false
end

local function useTomTom()
    return ns.Settings:Get("arrowSource") == "tomtom" and tomtomAvailable()
end

-- Another addon that hijacks after us replaces our OnUpdate on TomTomCrazyArrow (not part of
-- TomTom's API, so only read when there), and then the arrow is theirs, not ours to release.
local function stillHeld()
    local f = TomTomCrazyArrow
    if hijackFn and type(f) == "table" and f.GetScript and f:GetScript("OnUpdate") ~= hijackFn then
        hijackFn, hijackTarget = nil, nil
    end
    return hijackFn ~= nil
end

local function canHijack()
    return TomTom.HijackCrazyArrow and TomTom.ReleaseCrazyArrow and TomTom.SetCrazyArrowDirection
        and TomTom.SetCrazyArrowTitle and TomTom.GetFormattedDistance
        and (stillHeld() or not (TomTom.CrazyArrowIsHijacked and TomTom:CrazyArrowIsHijacked()))
end

local function release()
    if not stillHeld() then return end
    hijackFn, hijackTarget = nil, nil
    if TomTom and TomTom.ReleaseCrazyArrow then pcall(TomTom.ReleaseCrazyArrow, TomTom) end
end

local function othersTarget()
    return arrowTarget ~= nil and tomtomUid ~= nil and arrowTarget ~= tomtomUid
end

local function clearTomTom()
    release()
    if tomtomUid and tomtomAvailable() then
        pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid)
    end
    tomtomUid, tomtomKey, tomtomTitle, tomtomStop, alongShown = nil, nil, nil, nil, nil
end

-- Only notes the target: the arrow's own update lets go or takes it back.
local function watchArrowTarget()
    if callbacksFor == TomTom or not TomTom.RegisterCallback then return end
    callbacksFor, arrowTarget = TomTom, nil
    pcall(TomTom.RegisterCallback, Nav, "ArrowTargetChanged", ns.Safe(function(_, uid)
        arrowTarget = uid
        if uid and uid == tomtomUid and not hijackFn or not uid and heldStop then ns.After(0, Nav.Refresh) end
    end))
end

-- No waypoint before a hearth. One the player sets meanwhile keeps the arrow after it, as at any stop.
local function holdTomTom(leg)
    watchArrowTarget()
    local key = leg.stop.key
    local theirs = othersTarget() and tomtomStop == key
    clearTomTom()
    if heldStop ~= key then heldStop, heldTarget = key, not theirs and arrowTarget or nil end
end

local RIDE_TITLE = { boat = L["QuestRunner: boat at %s to %s (for %s)"], zeppelin = L["QuestRunner: zeppelin at %s to %s (for %s)"],
    tram = L["QuestRunner: tram at %s to %s (for %s)"], portal = L["QuestRunner: portal at %s to %s (for %s)"] }
local RIDE_TO = { boat = L["boat to %s"], zeppelin = L["zeppelin to %s"], tram = L["tram to %s"],
    portal = L["portal to %s"] }

local function legTitle(leg, label)
    local landing = ns.Flights.InFlightTo()
    if landing then
        return L["QuestRunner: landing at %s (for %s)"]:format(landing.name, leg.stop.name)
    end
    local t = leg.transit
    if t and t.kind == "flight" then
        return L["QuestRunner: fly %s to %s (for %s)"]:format(t.from.name, t.to.name, leg.stop.name)
    elseif t then
        return RIDE_TITLE[t.kind]:format(t.from.name, t.to.name, leg.stop.name)
    end
    if leg.stop.kind == "objective" then
        return ("QuestRunner: %s (%s)"):format(label, leg.stop.quest.title)
    end
    if leg.stop.kind == "entrance" then return L["QuestRunner: entrance of %s"]:format(leg.stop.name) end
    local n = #leg.stop.quests
    if leg.stop.kind == "pickup" then return L["QuestRunner: %s (pick up %d)"]:format(leg.stop.name, #leg.stop.pickups) end
    return L["QuestRunner: %s (%s)"]:format(leg.stop.name, ns.Util.Plural(n, "quest"))
end

-- Where the arrow points while there is a walking path to target, and the yards left along it.
local function aimFor(target, px, py, pinst)
    local x, y, along = ns.Walks.Aim(target, px, py, pinst)
    if x and ns.Settings:Get("arrowDirection") == "stop" then x, y = target.x, target.y end
    return x, y, along
end

-- Turns the arrow to a new bearing over a moment. The bearing is the world's, not relative to you,
-- so the arrow still follows your own turning at once.
local TURN_RATE = 8
local TURN_GAP = 0.5 -- s without an update after which the arrow starts afresh
local bearing, bearingAt = nil, 0
local function easeBearing(angle)
    local now = GetTime()
    local dt = now - bearingAt
    if not bearing or dt > TURN_GAP then
        bearing = angle
    else
        bearing = ns.Util.EaseAngle(bearing, angle, dt, TURN_RATE)
    end
    bearingAt = now
    return bearing
end

local BEND_ARRIVAL = 10 -- yd: TomTom's arrival distance at a bend of the path (no hijack API)
local ALONG_STEP = 10   -- yd: the yards left in TomTom's title are rounded to this (no hijack API)
local PI, PI2 = math.pi, 2 * math.pi
local abs, floor, max = math.abs, math.floor, math.max

-- A colour from TomTom's profile (TomTom.db is not part of its API, so with defaults).
local function profileColor(a, name, r, g, b)
    local c = a and a[name]
    if type(c) == "table" and c[1] then return c[1], c[2], c[3] end
    return r, g, b
end

local function arrowColor(rel)
    local a = TomTom.db and TomTom.db.profile and TomTom.db.profile.arrow
    local perc = abs((PI - abs(rel)) / PI)
    if perc > 0.98 then return profileColor(a, "exactcolor", 0, 1, 0) end
    local r1, g1, b1, r2, g2, b2
    if perc < 0.5 then
        r1, g1, b1 = profileColor(a, "badcolor", 1, 0, 0)
        r2, g2, b2 = profileColor(a, "middlecolor", 1, 1, 0)
        perc = perc * 2
    else
        r1, g1, b1 = profileColor(a, "middlecolor", 1, 1, 0)
        r2, g2, b2 = profileColor(a, "goodcolor", 0, 1, 0)
        perc = (perc - 0.5) * 2
    end
    return r1 + (r2 - r1) * perc, g1 + (g2 - g1) * perc, b1 + (b2 - b1) * perc
end

local MIN_SPEED = 1 -- yd/s; walking is 2.5
-- The held arrow lets go when there is no path to follow or another waypoint has it.
local hijackElapsed, shownTitle, shownYards, shownEta = 0, nil, nil, nil
local function hijackUpdate(_, dt)
    hijackElapsed = hijackElapsed + dt
    if hijackElapsed < 0.04 then return end
    hijackElapsed = 0
    local px, py, pinst = ns.Flights.PlayerPosition()
    local ax, ay, along
    if px and hijackTarget and not othersTarget() then ax, ay, along = aimFor(hijackTarget, px, py, pinst) end
    if not ax then
        release()
        Nav.Refresh()
        return
    end
    local angle = ns.HBD:GetWorldVector(pinst, px, py, ax, ay)
    if angle then angle = easeBearing(angle) end
    local facing = ns.Plain(GetPlayerFacing())
    -- Without a facing (some instances) the direction stays, but the yards left still count down.
    if angle and facing then
        local rel = (angle - facing + PI) % PI2 - PI
        TomTom:SetCrazyArrowDirection(rel)
        if TomTom.SetCrazyArrowColor then TomTom:SetCrazyArrowColor(arrowColor(rel)) end
    end
    -- The time left at the speed you're moving, or your usual ground speed while standing still.
    local speed = GetUnitSpeed and ns.Plain(GetUnitSpeed("player"))
    -- The client can report a tiny non-zero speed, which makes an ETA too big for %d.
    if not speed or speed < MIN_SPEED then speed = ns.Flights.GroundSpeed() end
    local yards, eta = floor(along), floor(along / speed)
    if yards == shownYards and eta == shownEta and tomtomTitle == shownTitle then return end
    shownTitle, shownYards, shownEta = tomtomTitle, yards, eta
    -- m:ss, as TomTom shows its own time to arrival.
    TomTom:SetCrazyArrowTitle(tomtomTitle, TomTom:GetFormattedDistance(yards),
        ("%d:%02d"):format(floor(eta / 60), eta % 60))
end

local function setTomTom(leg)
    watchArrowTarget()
    if othersTarget() and leg.stop.key == tomtomStop then release(); return end
    if heldStop == leg.stop.key and arrowTarget and arrowTarget ~= heldTarget then return end
    heldStop = nil
    local target, label = ns.Legs.NavTarget(leg)
    local arrival = Common.Reach(target)
    local title = legTitle(leg, label)
    local hijack = ns.Walks.Aim(target) and canHijack()
    alongShown = nil
    if hijack then
        hijackTarget = target
    else
        release()
        local bend, along = ns.Walks.Steer(target)
        if bend then
            if ns.Settings:Get("arrowDirection") ~= "stop" then target, arrival = bend, BEND_ARRIVAL end
            if along then
                alongShown = max(1, floor(along / ALONG_STEP + 0.5)) * ALONG_STEP
                title = L["%s - %s to go"]:format(title, ns.Util.Yards(alongShown))
            end
        end
    end
    local map, mx, my = ns.Flights.MapPosition(target)
    if not map then clearTomTom(); return end
    -- The key holds everything that places the waypoint; a change to it replaces the waypoint.
    local key = leg.stop.key .. "@" .. map .. ":" .. mx .. ":" .. my .. "|" .. arrival
    -- The title carries the live objective count, so it changes while the key doesn't. Retitling in
    -- place, when TomTom allows it, keeps a kill from resetting the arrow.
    local placed = key == tomtomKey and title == tomtomTitle
    if key == tomtomKey and not placed and TomTom.SetCrazyArrow then
        if type(tomtomUid) == "table" then tomtomUid.title = title end
        if pcall(TomTom.SetCrazyArrow, TomTom, tomtomUid, arrival, title) then
            tomtomTitle, placed = title, true
        end
    end
    if not placed then
        -- Only the waypoint goes: a held arrow stays held, so it doesn't flicker.
        if tomtomUid then pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid) end
        local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, mx, my, {
            title = title, from = "QuestRunner", persistent = false,
            minimap = false, world = false, crazy = true, silent = true,
            cleardistance = 0, arrivaldistance = arrival,
        })
        if not ok then
            tomtomUid = nil
            clearTomTom()
            return
        end
        tomtomUid, tomtomKey, tomtomTitle, tomtomStop = uid, key, title, leg.stop.key
    end
    if hijack and not stillHeld() then
        local fn = ns.SafeUpdate(hijackUpdate)
        if pcall(TomTom.HijackCrazyArrow, TomTom, fn) then
            hijackFn, hijackElapsed, shownTitle = fn, 1, nil
        end
    end
end

-- Built-in arrow --------------------------------------------------------------------------

local function arrivedText(c) return c.area and L["in the area"] or L["arrived"] end

-- Two lines: where the arrow points, and what for.
local function arrowTitle(leg)
    local function lines(where, color, what) return where .. "|n" .. Common.Colored(color, what) end
    local landing, t, st = ns.Flights.InFlightTo(), leg.transit, leg.stop
    if ns.Legs.HearthFirst(leg) then
        if not Common.Arrived(leg) then return lines(Common.HearthText(), "hearth", L["for %s"]:format(st.name)) end
        t = nil -- already there: no ride to take
    end
    if landing then return lines(L["Flying to %s"]:format(landing.name), "flight", L["for %s"]:format(st.name)) end
    if t and t.kind == "flight" then
        return lines(L["Flight master: %s"]:format(t.from.name), "flight", L["fly to %s"]:format(t.to.name))
    elseif t then
        return lines(t.from.name, "boat", RIDE_TO[t.kind]:format(t.to.name))
    elseif st.kind == "objective" then
        local _, label = ns.Legs.NavTarget(leg)
        return lines(label, "objective", st.quest.title)
    elseif st.kind == "entrance" then
        return lines(st.name, "goal", L["entrance"])
    elseif st.kind == "pickup" then
        return lines(st.name, "goal", L["pick up %d"]:format(#st.pickups))
    end
    return ("%s (%d)"):format(st.name, #st.quests)
end

local function createArrow()
    local f = CreateFrame("Frame", "QuestRunnerArrow", UIParent)
    f:SetSize(120, 92)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", ns.Safe(function(self)
        self:StopMovingOrSizing()
        Common.SavePosition(self, "arrow")
    end))
    if not Common.RestorePosition(f, "arrow") then f:SetPoint("TOP", UIParent, "TOP", 0, -140) end

    f.arrow = f:CreateTexture(nil, "ARTWORK")
    f.arrow:SetTexture(ARROW_TEX)
    f.hearth = false
    f.arrow:SetSize(48, 48)
    f.arrow:SetPoint("TOP")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOP", f.arrow, "BOTTOM", 0, -2)
    f.title:SetWidth(220)
    f.dist = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.dist:SetPoint("TOP", f.title, "BOTTOM", 0, -1)

    f:SetScript("OnUpdate", ns.SafeUpdate(function(self)
        local leg = ns.Route.Next()
        if not leg then self:Hide(); return end
        local hearth = ns.Legs.HearthFirst(leg)
        if hearth ~= self.hearth then
            self.hearth = hearth
            self.arrow:SetTexture(hearth and Common.HEARTH_ICON or ARROW_TEX)
        end
        if hearth then
            local arrived = Common.Arrived(leg) -- you can also get there without the hearthstone
            self.title:SetText(arrowTitle(leg))
            self.arrow:SetShown(not arrived)
            self.arrow:SetRotation(0)
            self.arrow:SetVertexColor(1, 1, 1)
            self.dist:SetText(arrived and arrivedText(leg.cand) or L["use your hearthstone"])
            return
        end
        local c = ns.Legs.NavPoint(leg)
        local px, py, pinst = ns.Flights.PlayerPosition()
        if not px then
            self.arrow:Hide()
            self.dist:SetText(L["position unavailable here"])
            return
        end
        if pinst ~= c.inst then
            self.arrow:Hide()
            self.dist:SetText(L["travel to the other continent"])
            return
        end
        local angle, distance = ns.HBD:GetWorldVector(pinst, px, py, c.x, c.y)
        local ax, ay, along = aimFor(c, px, py, pinst)
        if ax then angle = ns.HBD:GetWorldVector(pinst, px, py, ax, ay) end
        if angle then angle = easeBearing(angle) end
        local facing = ns.Plain(GetPlayerFacing())
        if not angle or not facing then
            self.arrow:Hide()
            self.dist:SetText(distance and L["%d yd"]:format(distance) or "")
            return
        end
        self.arrow:Show()
        self.arrow:SetRotation(angle - facing)
        if distance <= Common.Reach(c) then
            self.arrow:SetVertexColor(unpack(Common.COLOR.go))
            self.dist:SetText(arrivedText(c))
        else
            local t = math.min(distance / 400, 1)
            self.arrow:SetVertexColor(1, 1 - 0.5 * t, 0.2 + 0.1 * (1 - t))
            self.dist:SetText(L["%d yd"]:format(along or distance))
        end
    end, 0.04))
    return f
end

function Nav.Refresh()
    local S = ns.Settings
    local leg = ns.Route.Next()
    local wanted = leg and S:On("arrow") and not UnitIsDeadOrGhost("player")
        and not ns.Flights.InTram() -- nothing there to point at
    if not (wanted and useTomTom()) then
        clearTomTom()
    elseif ns.Legs.HearthFirst(leg) then
        holdTomTom(leg)
    else
        setTomTom(leg)
        wanted = false -- TomTom's arrow has it
    end
    if not wanted then
        if arrowFrame then arrowFrame:Hide() end
        return
    end
    arrowFrame = arrowFrame or createArrow()
    arrowFrame.title:SetText(arrowTitle(leg))
    arrowFrame:Show()
end

ns.On("LOGIN", function()
    Nav.Refresh()
    -- The yards left in the fallback title change as you move, with no event to say so. (The held
    -- arrow counts them itself, and WALKS_UPDATED says when a bend appears.)
    ns.NewTicker(0.5, function()
        if not alongShown or not useTomTom() then return end
        local leg = ns.Route.Next()
        if leg and ns.Settings:On("arrow") then setTomTom(leg) end
    end)
end)
ns.RegisterEvent("PLAYER_DEAD", Nav.Refresh)
ns.RegisterEvent("PLAYER_ALIVE", Nav.Refresh) -- also fires on releasing, still a ghost
ns.RegisterEvent("PLAYER_UNGHOST", Nav.Refresh)
ns.On("FLIGHT_STARTED", Nav.Refresh)
ns.On("FLIGHT_LANDED", Nav.Refresh)
ns.On("ROUTE_UPDATED", Nav.Refresh)
ns.On("PROGRESS_UPDATED", Nav.Refresh)
ns.On("SETTING_CHANGED", Nav.Refresh)
ns.On("WALKS_UPDATED", Nav.Refresh)
