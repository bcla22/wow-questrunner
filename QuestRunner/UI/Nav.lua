-- Navigation arrow to the next stop: TomTom's arrow when installed (and chosen), otherwise a
-- small built-in arrow. With Shortest Path Forever's walking paths (Core/Walks.lua) either arrow
-- points at the next bend of the way round instead of straight at the stop, and gives the yards
-- left along the path to the stop. TomTom's arrow would count its own straight yards to wherever
-- its waypoint is, so while a path is followed QuestRunner takes the arrow over through TomTom's
-- public HijackCrazyArrow API: the waypoint stays on the stop, and the arrow points at the bend and
-- shows the yards left along the path in TomTom's units. When the path ends the arrow is handed
-- back. A waypoint of the player's own (/way, a map click), seen through TomTom's public
-- ArrowTargetChanged callback, keeps the arrow until the route moves on to another stop. A TomTom
-- without that API, or one whose arrow another addon holds, gets a waypoint on the bend instead,
-- with the yards left in its title, kept current by a short ticker.
local _, ns = ...

local Nav = {}
ns.Nav = Nav

local ARROW_TEX = "Interface\\AddOns\\QuestRunner\\Media\\arrow.png"

local tomtomUid, tomtomKey, tomtomTitle, tomtomStop
local hijackFn, hijackTarget -- the OnUpdate we gave TomTom's arrow while we hold it, and its stop
local arrowTarget            -- TomTom's arrow target, from its ArrowTargetChanged callback
local callbacksFor           -- the TomTom table that callback is registered with
local alongShown             -- the yards left in the fallback title, while it shows them
local arrowFrame

local function tomtomAvailable()
    return TomTom and TomTom.AddWaypoint and TomTom.RemoveWaypoint and true or false
end

local function useTomTom()
    return ns.Settings:Get("arrowSource") == "tomtom" and tomtomAvailable()
end

-- We still hold TomTom's arrow. Another addon that hijacks it after us replaces our OnUpdate on
-- TomTom's arrow frame (TomTomCrazyArrow, not part of TomTom's API, so only read when there), and
-- then it's theirs, not ours to release.
local function stillHeld()
    local f = TomTomCrazyArrow
    if hijackFn and type(f) == "table" and f.GetScript and f:GetScript("OnUpdate") ~= hijackFn then
        hijackFn, hijackTarget = nil, nil
    end
    return hijackFn ~= nil
end

-- TomTom's arrow can be taken over: its API is there, and no other addon holds it.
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

-- The player or another addon pointed TomTom's arrow at a waypoint of theirs.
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

-- The callback only notes the target: the arrow's own update lets go of it when another waypoint
-- has it, and our waypoint back as the target takes it again.
local function watchArrowTarget()
    if callbacksFor == TomTom or not TomTom.RegisterCallback then return end
    callbacksFor, arrowTarget = TomTom, nil
    pcall(TomTom.RegisterCallback, Nav, "ArrowTargetChanged", ns.Safe(function(_, uid)
        arrowTarget = uid
        if uid and uid == tomtomUid and not hijackFn then ns.After(0, Nav.Refresh) end
    end))
end

-- label: the second value of Route.NavTarget(leg), which the caller already has.
local function legTitle(leg, label)
    local landing = ns.Flights.InFlightTo()
    if landing then
        return ("QuestRunner: landing at %s (for %s)"):format(landing.name, leg.stop.name)
    end
    local t = leg.transit
    if t and t.kind == "flight" then
        return ("QuestRunner: fly %s to %s (for %s)"):format(t.from.name, t.to.name, leg.stop.name)
    elseif t then
        return ("QuestRunner: %s at %s to %s (for %s)"):format(t.kind, t.from.name, t.to.name, leg.stop.name)
    end
    if leg.stop.kind == "objective" then
        return ("QuestRunner: %s (%s)"):format(label, leg.stop.quest.title)
    end
    if leg.stop.kind == "entrance" then return ("QuestRunner: entrance of %s"):format(leg.stop.name) end
    local n = #leg.stop.quests
    local p = leg.stop.pickups and #leg.stop.pickups or 0
    if n == 0 and p > 0 then return ("QuestRunner: %s (pick up %d)"):format(leg.stop.name, p) end
    return ("QuestRunner: %s (%d quest%s)"):format(leg.stop.name, n, n == 1 and "" or "s")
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

-- TomTom's own arrow colours: red facing away, yellow across, green facing it.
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

-- The held arrow: at the path's next bend, with the yards left along it. Once there is no bend to
-- head for (near the stop, off the path, path gone), or another waypoint has the arrow, it goes
-- back to TomTom.
local hijackElapsed, shownTitle, shownYards, shownEta = 0, nil, nil, nil
local function hijackUpdate(_, dt)
    hijackElapsed = hijackElapsed + dt
    if hijackElapsed < 0.04 then return end
    hijackElapsed = 0
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    local bend, along
    if px and hijackTarget and not othersTarget() then bend, along = ns.Walks.Steer(hijackTarget, px, py, pinst) end
    if not bend then
        release()
        Nav.Refresh()
        return
    end
    local angle = ns.HBD:GetWorldVector(pinst, px, py, bend.x, bend.y)
    local facing = ns.Plain(GetPlayerFacing())
    -- Without a facing (some instances) the direction stays, but the yards left still count down.
    if angle and facing then
        local rel = (angle - facing + PI) % PI2 - PI
        TomTom:SetCrazyArrowDirection(rel)
        if TomTom.SetCrazyArrowColor then TomTom:SetCrazyArrowColor(arrowColor(rel)) end
    end
    -- The time left at the speed you're moving, or your usual ground speed while standing still.
    local speed = GetUnitSpeed and ns.Plain(GetUnitSpeed("player"))
    if not speed or speed <= 0 then speed = ns.Flights.GroundSpeed() end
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
    local target, label = ns.Route.NavTarget(leg)
    local arrival = (target.area and target.radius) or ns.Settings:Get("arrivalDistance")
    local title = legTitle(leg, label)
    -- Along a walking path: take TomTom's arrow over and leave the waypoint on the stop. Without
    -- that, the waypoint sits on the next bend, and the yards left along the path go in the title.
    local bend, along = ns.Walks.Steer(target)
    local hijack = bend and canHijack()
    alongShown = nil
    if hijack then
        hijackTarget = target
    else
        release()
        if bend then
            target, arrival = bend, BEND_ARRIVAL
            if along then
                alongShown = max(1, floor(along / ALONG_STEP + 0.5)) * ALONG_STEP
                title = ("%s - %s to go"):format(title, ns.Util.Yards(alongShown))
            end
        end
    end
    local map, mx, my = ns.Flights.MapPosition(target)
    if not map then clearTomTom(); return end
    -- The key holds everything that places the waypoint; a change to it replaces the waypoint.
    local key = leg.stop.key .. "@" .. map .. ":" .. mx .. ":" .. my .. "|" .. arrival
    -- The title carries the objective's live count (0/10, 1/10, ...), so it changes while the
    -- key stays the same. Retitle the waypoint in place when TomTom lets us, so a kill doesn't
    -- reset the arrow; otherwise replace the waypoint.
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

local function createArrow()
    local f = CreateFrame("Frame", "QuestRunnerArrow", UIParent)
    f:SetSize(120, 92)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        QuestRunnerDB.ui.arrow = { point, relPoint, x, y }
    end)
    local pos = QuestRunnerDB.ui.arrow
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end

    f.arrow = f:CreateTexture(nil, "ARTWORK")
    f.arrow:SetTexture(ARROW_TEX)
    f.arrow:SetSize(48, 48)
    f.arrow:SetPoint("TOP")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOP", f.arrow, "BOTTOM", 0, -2)
    f.title:SetWidth(220)
    f.dist = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.dist:SetPoint("TOP", f.title, "BOTTOM", 0, -1)

    local elapsed = 0
    f:SetScript("OnUpdate", ns.SafeUpdate(function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.04 then return end
        elapsed = 0
        local leg = ns.Route.Next()
        if not leg then self:Hide(); return end
        local c = ns.Route.NavTarget(leg)
        local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
        if not px then
            self.arrow:Hide()
            self.dist:SetText("position unavailable here")
            return
        end
        if pinst ~= c.inst then
            self.arrow:Hide()
            self.dist:SetText(leg.viaHearth and "use your hearthstone" or "travel to the other continent")
            return
        end
        local angle, distance = ns.HBD:GetWorldVector(pinst, px, py, c.x, c.y)
        -- Along a walking path: point at its next bend, and count the yards left along it.
        local bend, along = ns.Walks.Steer(c, px, py, pinst)
        if bend then angle = ns.HBD:GetWorldVector(pinst, px, py, bend.x, bend.y) end
        local facing = ns.Plain(GetPlayerFacing())
        if not angle or not facing then
            self.arrow:Hide()
            self.dist:SetText(distance and ("%d yd"):format(distance) or "")
            return
        end
        self.arrow:Show()
        self.arrow:SetRotation(angle - facing)
        if distance <= ((c.area and c.radius) or ns.Settings:Get("arrivalDistance")) then
            self.arrow:SetVertexColor(0.3, 1, 0.3)
            self.dist:SetText(c.area and "in the area" or "arrived")
        else
            local t = math.min(distance / 400, 1)
            self.arrow:SetVertexColor(1, 1 - 0.5 * t, 0.2 + 0.1 * (1 - t))
            self.dist:SetText(("%d yd%s"):format(along or distance, leg.viaHearth and "  (hearth first)" or ""))
        end
    end))
    return f
end

function Nav.Refresh()
    local S = ns.Settings
    local leg = ns.Route.Next()
    local wanted = leg and S:On("arrow")
    if wanted and useTomTom() then
        if arrowFrame then arrowFrame:Hide() end
        setTomTom(leg)
        return
    end
    clearTomTom()
    if not wanted then
        if arrowFrame then arrowFrame:Hide() end
        return
    end
    arrowFrame = arrowFrame or createArrow()
    local landing = ns.Flights.InFlightTo()
    if landing then
        arrowFrame.title:SetText(("Flying to %s|n|cff73ccfffor %s|r"):format(landing.name, leg.stop.name))
    elseif leg.transit and leg.transit.kind == "flight" then
        arrowFrame.title:SetText(("Flight master: %s|n|cff73ccfffly to %s|r"):format(leg.transit.from.name, leg.transit.to.name))
    elseif leg.transit then
        arrowFrame.title:SetText(("%s|n|cffebebeb%s to %s|r"):format(leg.transit.from.name,
            leg.transit.kind == "zeppelin" and "zeppelin" or "boat", leg.transit.to.name))
    elseif leg.stop.kind == "objective" then
        local _, label = ns.Route.NavTarget(leg)
        arrowFrame.title:SetText(("%s|n|cffff9e40%s|r"):format(label, leg.stop.quest.title))
    elseif leg.stop.kind == "entrance" then
        arrowFrame.title:SetText(("%s|n|cff8cd9ffentrance|r"):format(leg.stop.name))
    elseif #leg.stop.quests == 0 and leg.stop.pickups then
        arrowFrame.title:SetText(("%s|n|cff8cd9ffpick up %d|r"):format(leg.stop.name, #leg.stop.pickups))
    else
        arrowFrame.title:SetText(("%s (%d)"):format(leg.stop.name, #leg.stop.quests))
    end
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
ns.On("FLIGHT_STARTED", Nav.Refresh)
ns.On("FLIGHT_LANDED", Nav.Refresh)
ns.On("ROUTE_UPDATED", Nav.Refresh)
ns.On("PROGRESS_UPDATED", Nav.Refresh)
ns.On("SETTING_CHANGED", Nav.Refresh)
ns.On("WALKS_UPDATED", Nav.Refresh)
