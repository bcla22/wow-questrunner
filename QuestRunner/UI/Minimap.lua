-- Minimap: numbered stop pins (the next stop sticks to the edge when out of range), a line from
-- the player to the next stop, and the next objective's spawn points as small dots. Pins share the
-- tracker's tooltip (UI/Common.lua).
--
-- With Shortest Path Forever's walking paths (Core/Walks.lua) the line follows the live path's
-- bends instead, cut off at the minimap's edge. Its points are placed the way HereBeDragons places
-- pins (HBDPins:GetMinimapView: the view radius, and whether the minimap turns with you), so the
-- line meets the next stop's pin. When the stop is off the minimap, its pin sits on the edge where
-- the path leaves, not in the stop's straight-line direction, so the line still ends on it.
--
-- The line is looked at 20 times a second but drawn again only when what it depends on changed
-- (where you stand, the view, the next pin's place, the live path), and not at all without a route.
local _, ns = ...

local MinimapUI = {}
ns.MinimapUI = MinimapUI

local PIN_TEX = "Interface\\AddOns\\QuestRunner\\Media\\pin.png"
local REF = "QuestRunner"

local MAX_DOTS = 40
local pool, used = {}, 0
local dots, usedDots = {}, 0
local WHITE = "Interface\\Buttons\\WHITE8X8"
local EDGE = 0.9 -- of the minimap's half-width: where HereBeDragons floats a pin on the edge
local lineFrame
local lines, usedLines = {}, 0
local nextPin, nextTarget, nextAlpha
local edgePin -- the next stop's pin where the walking path leaves the minimap
local lineDirty = true -- the line must be drawn again whatever changed
MinimapUI.stats = { lines = 0, path = false, edge = false, draws = 0 }

local function newPin()
    local pin = CreateFrame("Frame", nil, Minimap)
    pin:SetSize(14, 14)
    pin.tex = pin:CreateTexture(nil, "ARTWORK")
    pin.tex:SetAllPoints()
    pin.tex:SetTexture(PIN_TEX)
    pin.text = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pin.text:SetPoint("CENTER")
    pin.text:SetTextColor(0, 0, 0)
    pin.text:SetScale(0.8)
    pin:EnableMouse(true)
    pin:SetScript("OnEnter", function(self)
        local leg = self.leg
        if not leg then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        ns.UICommon.LegTooltip(GameTooltip, leg, self.index)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", GameTooltip_Hide)
    return pin
end

local function acquire()
    used = used + 1
    local pin = pool[used]
    if not pin then
        pin = newPin()
        pool[used] = pin
    end
    return pin
end

local function acquireDot()
    usedDots = usedDots + 1
    local d = dots[usedDots]
    if not d then
        d = CreateFrame("Frame", nil, Minimap)
        d:SetSize(5, 5)
        d.tex = d:CreateTexture(nil, "ARTWORK")
        d.tex:SetAllPoints()
        d.tex:SetTexture(PIN_TEX)
        d.tex:SetVertexColor(1, 0.85, 0.55, 0.9)
        dots[usedDots] = d
    end
    return d
end

function MinimapUI.Refresh()
    local Pins = ns.HBDPins
    Pins:RemoveAllMinimapIcons(REF)
    for i = 1, used do pool[i]:Hide() end
    for i = 1, usedDots do dots[i]:Hide() end
    used, usedDots = 0, 0
    nextPin, nextTarget = nil, nil
    if edgePin then edgePin:Hide() end
    lineDirty = true

    local S = ns.Settings
    -- Nothing to draw: the line frame hides, which also stops its OnUpdate.
    if lineFrame then lineFrame:Hide() end
    local route = ns.Route.current
    if not route or #route.legs == 0 then return end
    local showPins, showLine = S:On("minimapPins"), S:On("minimapLine")
    if not (showPins or showLine) then return end

    local r, g, b = S:Color()
    local first = route.legs[1]
    if S:On("mapSpawns") and first.stop.kind == "objective" then
        for _, p in ipairs(ns.Util.Thin(first.cand.spawns or {}, MAX_DOTS)) do
            Pins:AddMinimapIconWorld(REF, acquireDot(), p.inst, p.x, p.y, false)
        end
    end
    for i, leg in ipairs(route.legs) do
        if i == 1 or showPins then
            local pin = acquire()
            pin.index, pin.leg = i, leg
            pin.text:SetText(i)
            if i == 1 then pin.tex:SetVertexColor(0.3, 1, 0.3)
            elseif leg.stop.kind == "objective" then pin.tex:SetVertexColor(1, 0.62, 0.25)
            else pin.tex:SetVertexColor(r, g, b) end
            -- The next stop's pin sits where to head now: the flight master on a flight leg.
            local c = (i == 1) and ns.Route.NavTarget(leg) or leg.cand
            Pins:AddMinimapIconWorld(REF, pin, c.inst, c.x, c.y, i == 1)
            if i == 1 then
                nextPin, nextTarget = pin, c
                -- With only the line enabled, keep the next-stop pin as an invisible anchor.
                nextAlpha = showPins and 1 or 0
                pin:SetAlpha(nextAlpha)
            end
        end
    end
    if lineFrame and nextPin then lineFrame:Show() end
end

local function putLine(x1, y1, x2, y2, r, g, b)
    usedLines = usedLines + 1
    local l = lines[usedLines]
    if not l then
        l = lineFrame:CreateLine(nil, "ARTWORK")
        l:SetTexture(WHITE)
        l:SetThickness(2)
        lines[usedLines] = l
    end
    l:SetVertexColor(r, g, b, 0.8)
    l:SetStartPoint("CENTER", Minimap, x1, y1)
    l:SetEndPoint("CENTER", Minimap, x2, y2)
    l:Show()
end

-- The minimap's view for this tick, as HereBeDragons-Pins' drawMinimapPin uses it: where you
-- stand, the view radius, the turn when the minimap rotates, and its shape.
local viewX, viewY, viewR, viewSin, viewCos, viewSquare

-- A world point as offsets from the minimap's centre, in view radii.
local function project(p)
    local dx, dy = viewX - p.x, viewY - p.y
    if viewSin then dx, dy = dx * viewCos - dy * viewSin, dx * viewSin + dy * viewCos end
    return dx / viewR, dy / viewR
end

local function inside(x, y)
    if viewSquare then return math.max(math.abs(x), math.abs(y)) <= EDGE end
    return x * x + y * y <= EDGE * EDGE
end

-- The live walking path from where you stand to the next stop, clipped to the minimap. false when
-- there is no path to draw (the caller draws the straight line instead); else true, and when the
-- stop is off the minimap, the minimap offsets where the path first leaves it.
local function drawPath(r, g, b)
    local pts = nextTarget and ns.Walks.LivePath(nextTarget)
    if not pts or not ns.HBDPins.GetMinimapView then return false end
    -- Round and square minimaps only: other shapes (corners, sides) keep the straight line.
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape ~= "ROUND" and shape ~= "SQUARE" then return false end
    local radius, rotating = ns.HBDPins:GetMinimapView()
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    if not (radius and radius > 0 and px) or pinst ~= nextTarget.inst then return false end
    viewSin, viewCos = nil, nil
    if rotating then
        local facing = ns.Plain(GetPlayerFacing())
        if not facing then return false end
        viewSin, viewCos = math.sin(facing), math.cos(facing)
    end
    viewX, viewY, viewR, viewSquare = px, py, radius, shape == "SQUARE"
    local w, h = Minimap:GetWidth() / 2, Minimap:GetHeight() / 2
    local ax, ay = 0, 0
    local exitX, exitY
    for k = ns.Util.PathAhead(pts, px, py) or #pts, #pts do
        -- The path ends where SPF snapped the stop; the line ends at the stop's pin.
        local bx, by = project(k == #pts and nextTarget or pts[k])
        local x1, y1, x2, y2 = ns.Util.ClipSegment(ax, ay, bx, by, EDGE, viewSquare)
        if x1 then
            putLine(x1 * w, -y1 * h, x2 * w, -y2 * h, r, g, b)
            if not exitX and not inside(bx, by) then exitX, exitY = x2 * w, -y2 * h end
        end
        ax, ay = bx, by
    end
    if inside(ax, ay) then return true end -- the stop is on the minimap: its own pin is right
    return true, exitX, exitY
end

-- Puts the next stop's pin where the walking path leaves the minimap, or back where
-- HereBeDragons places it (ox nil). Widgets are only touched when something changed.
local edgeLeg, edgeX, edgeY
local function placeEdgePin(ox, oy)
    if not ox then
        if edgePin and edgePin:IsShown() then
            edgePin:Hide()
            nextPin:SetAlpha(nextAlpha or 1)
        end
        return false
    end
    if not edgePin then
        edgePin = newPin()
        edgePin.tex:SetVertexColor(0.3, 1, 0.3)
        edgePin:SetFrameLevel(lineFrame:GetFrameLevel() + 1)
    end
    if edgeLeg ~= nextPin.leg then
        edgeLeg = nextPin.leg
        edgePin.index, edgePin.leg = nextPin.index, nextPin.leg
        edgePin.text:SetText(nextPin.index or 1)
    end
    if ox ~= edgeX or oy ~= edgeY or not edgePin:IsShown() then
        edgeX, edgeY = ox, oy
        edgePin:ClearAllPoints()
        edgePin:SetPoint("CENTER", Minimap, "CENTER", ox, oy)
    end
    if not edgePin:IsShown() then
        edgePin:SetAlpha(nextAlpha or 1)
        edgePin:Show()
        nextPin:SetAlpha(0)
    end
    return true
end

-- What the line was last drawn for (lineDirty, at the top, forces the next look to draw).
local seen = {}
local function sameView()
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    local radius, rotating
    if ns.HBDPins.GetMinimapView then radius, rotating = ns.HBDPins:GetMinimapView() end
    local facing = rotating and ns.Plain(GetPlayerFacing()) or nil
    local ox, oy
    if nextPin then
        local _
        _, _, _, ox, oy = nextPin:GetPoint(1)
    end
    local pts = nextTarget and ns.Walks.LivePath(nextTarget) or nil
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local w, h = Minimap:GetWidth(), Minimap:GetHeight()
    local v = seen
    if not lineDirty and v.px == px and v.py == py and v.pinst == pinst and v.radius == radius
        and v.facing == facing and v.ox == ox and v.oy == oy and v.pts == pts and v.shape == shape
        and v.w == w and v.h == h and v.shown == (nextPin and nextPin:IsShown()) then
        return true
    end
    v.px, v.py, v.pinst, v.radius, v.facing, v.ox, v.oy, v.pts, v.shape, v.w, v.h =
        px, py, pinst, radius, facing, ox, oy, pts, shape, w, h
    v.shown = nextPin and nextPin:IsShown()
    lineDirty = false
    return false
end

local function updateLine()
    if not lineFrame then return end
    if sameView() then return end
    MinimapUI.stats.draws = MinimapUI.stats.draws + 1
    usedLines = 0
    local onPath, edge = false, false
    if nextPin and ns.Settings:On("minimapLine") then
        local r, g, b = ns.Settings:Color()
        local ex, ey
        onPath, ex, ey = drawPath(r, g, b)
        edge = placeEdgePin(ex, ey)
        if not onPath and nextPin:IsShown() then
            local _, _, _, ox, oy = nextPin:GetPoint(1)
            if ox then putLine(0, 0, ox, oy, r, g, b) end
        end
    elseif nextPin then
        placeEdgePin(nil)
    end
    for i = usedLines + 1, #lines do lines[i]:Hide() end
    MinimapUI.stats.lines, MinimapUI.stats.path, MinimapUI.stats.edge = usedLines, onPath, edge
end

ns.On("LOGIN", function()
    lineFrame = CreateFrame("Frame", nil, Minimap)
    lineFrame:SetAllPoints(Minimap)
    lineFrame:SetFrameLevel(Minimap:GetFrameLevel() + 2)
    local elapsed = 0
    lineFrame:SetScript("OnUpdate", ns.SafeUpdate(function(_, dt)
        elapsed = elapsed + dt
        if elapsed > 0.05 then
            elapsed = 0
            updateLine()
        end
    end))
    MinimapUI.Refresh()
end)

ns.On("ROUTE_UPDATED", function() MinimapUI.Refresh() end)
ns.On("FLIGHT_STARTED", function() MinimapUI.Refresh() end)
ns.On("FLIGHT_LANDED", function() MinimapUI.Refresh() end)
ns.On("SETTING_CHANGED", function() MinimapUI.Refresh() end)
-- The pins stay where they are; only the line (and the edge pin) follow the new path.
ns.On("WALKS_UPDATED", function()
    lineDirty = true
    updateLine()
end)
