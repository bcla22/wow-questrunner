-- Navigation arrow to the next stop: TomTom's arrow when installed (and chosen), otherwise a
-- small built-in arrow. With Shortest Path Forever's walking paths (Core/Walks.lua) either arrow
-- points at the next bend of the way round instead of straight at the stop; the built-in one still
-- counts the yards left along the path to the stop.
local _, ns = ...

local Nav = {}
ns.Nav = Nav

local ARROW_TEX = "Interface\\AddOns\\QuestRunner\\Media\\arrow.png"

local tomtomUid, tomtomKey, tomtomTitle
local arrowFrame

local function tomtomAvailable()
    return TomTom and TomTom.AddWaypoint and TomTom.RemoveWaypoint and true or false
end

local function useTomTom()
    return ns.Settings:Get("arrowSource") == "tomtom" and tomtomAvailable()
end

local function clearTomTom()
    if tomtomUid and tomtomAvailable() then
        pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid)
    end
    tomtomUid, tomtomKey, tomtomTitle = nil, nil, nil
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
    local n = #leg.stop.quests
    return ("QuestRunner: %s (%d quest%s)"):format(leg.stop.name, n, n == 1 and "" or "s")
end

local BEND_ARRIVAL = 10 -- yd: TomTom's arrival distance at a bend of the path

local function setTomTom(leg)
    local target, label = ns.Route.NavTarget(leg)
    local arrival = (target.area and target.radius) or ns.Settings:Get("arrivalDistance")
    -- Along a walking path the waypoint sits on its next bend.
    local bend = ns.Walks.Steer(target)
    if bend then target, arrival = bend, BEND_ARRIVAL end
    local map, mx, my = ns.Flights.MapPosition(target)
    if not map then clearTomTom(); return end
    -- The key holds everything that places the waypoint; a change to it replaces the waypoint.
    local key = leg.stop.key .. "@" .. map .. ":" .. mx .. ":" .. my .. "|" .. arrival
    -- The title carries the objective's live count (0/10, 1/10, ...), so it changes while the
    -- key stays the same. Retitle the waypoint in place when TomTom lets us, so a kill doesn't
    -- reset the arrow; otherwise replace the waypoint.
    local title = legTitle(leg, label)
    if key == tomtomKey then
        if title == tomtomTitle then return end
        if TomTom.SetCrazyArrow then
            if type(tomtomUid) == "table" then tomtomUid.title = title end
            if pcall(TomTom.SetCrazyArrow, TomTom, tomtomUid, arrival, title) then
                tomtomTitle = title
                return
            end
        end
    end
    clearTomTom()
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, mx, my, {
        title = title, from = "QuestRunner", persistent = false,
        minimap = false, world = false, crazy = true, silent = true,
        cleardistance = 0, arrivaldistance = arrival,
    })
    if ok then tomtomUid, tomtomKey, tomtomTitle = uid, key, title end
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
        local facing = GetPlayerFacing()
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
    else
        arrowFrame.title:SetText(("%s (%d)"):format(leg.stop.name, #leg.stop.quests))
    end
    arrowFrame:Show()
end

ns.On("LOGIN", Nav.Refresh)
ns.On("FLIGHT_STARTED", Nav.Refresh)
ns.On("FLIGHT_LANDED", Nav.Refresh)
ns.On("ROUTE_UPDATED", Nav.Refresh)
ns.On("PROGRESS_UPDATED", Nav.Refresh)
ns.On("SETTING_CHANGED", Nav.Refresh)
ns.On("WALKS_UPDATED", Nav.Refresh)
