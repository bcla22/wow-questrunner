-- World map: route polyline from the player through every stop, plus numbered pins. Legs on foot
-- are solid, flights and boats dashed; legs after the next one fade the further along they are.
-- With Shortest Path Forever's walking paths (Core/Walks.lua), walks follow its bends: the next
-- few legs, and the walk from where you stand.
-- The next objective's spawn points show as dots inside its area. Pins share the tracker's tooltip
-- (UI/Common.lua); click one to go there next, right-click for its menu (UI/Menu.lua).
--
-- Same approach as Questie's waypoint lines (Modules/Map/Waypoints/WaypointMap.lua): a driver
-- frame on the map canvas redraws while the map is open, whenever the map, the canvas size, the
-- zoom or the route changes, and when the player has moved (the first leg starts where they stand). Layers use absolute frame levels above the map's own art layers.
--
-- OpenMap: when its stitched (seamless) map is showing, positions come from
-- OpenMapAPI.CanvasFromWorldPos and the layers are lifted above OpenMapAPI.ArtTopLevel(), the way
-- OpenMap itself lifts Questie's icons. Its view moves redraw the route.
local _, ns = ...

local MapLines = {}
ns.MapLines = MapLines

local PIN_TEX = "Interface\\AddOns\\QuestRunner\\Media\\pin.png"
local AREA_TEX = "Interface\\AddOns\\QuestRunner\\Media\\area.png"
local OBJECTIVE_COLOR = { 1, 0.62, 0.25 }
local PIN_SIZE = 20
local LINE_LEVEL = 2012 -- Questie draws its patrol lines at 2015
local PIN_LEVEL = 2200
local PLAYER_REFRESH = 0.25 -- s: how often to look whether the player moved (the first leg starts there)
local PLAYER_MOVE = 2       -- yd moved since the last drawing before it is drawn again
local DASH, GAP = 9, 6      -- screen pixels
local MAX_DASHES = 80       -- per segment
local MAX_DOTS = 80         -- spawn dots for the next objective
local DOT_SIZE = 6          -- screen pixels

local driver, lineLayer, pinLayer
local linePool, pinPool, areaPool, dotPool = {}, {}, {}, {}
local usedLines, usedPins, usedAreas, usedDots = 0, 0, 0, 0
local dirty = true
local shownMap, shownW, shownH, shownScale
local sincePlayer = 0
local drawnX, drawnY, drawnInst -- where the player stood at the last drawing
MapLines.stats = { lines = 0, pins = 0, skippedLegs = 0, draws = 0 }

local function hideAll()
    for i = 1, #linePool do linePool[i]:Hide() end
    for i = 1, #pinPool do pinPool[i]:Hide() end
    for i = 1, #areaPool do areaPool[i]:Hide() end
    for i = 1, #dotPool do dotPool[i]:Hide() end
    usedLines, usedPins, usedAreas, usedDots = 0, 0, 0, 0
end

local function acquireDot()
    usedDots = usedDots + 1
    local tex = dotPool[usedDots]
    if not tex then
        tex = lineLayer:CreateTexture(nil, "OVERLAY")
        tex:SetTexture(PIN_TEX)
        dotPool[usedDots] = tex
    end
    tex:Show()
    return tex
end

local function acquireArea()
    usedAreas = usedAreas + 1
    local tex = areaPool[usedAreas]
    if not tex then
        tex = lineLayer:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(AREA_TEX)
        areaPool[usedAreas] = tex
    end
    tex:Show()
    return tex
end

local function acquireLine()
    usedLines = usedLines + 1
    local line = linePool[usedLines]
    if not line then
        line = lineLayer:CreateLine(nil, "OVERLAY")
        line:SetColorTexture(1, 1, 1, 1)
        linePool[usedLines] = line
    end
    line:Show()
    return line
end

local function pinOnEnter(self)
    local leg = self.leg
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.step then
        local st = self.step
        if st.kind == "flight" then
            GameTooltip:AddLine("Flight: " .. st.from.name)
            GameTooltip:AddLine("Fly to " .. st.to.name .. ", on the way to " .. leg.stop.name, 1, 1, 1)
            if st.from.fm then GameTooltip:AddLine("Flight master: " .. st.from.fm, 0.7, 0.7, 0.7) end
        else
            GameTooltip:AddLine((st.kind == "zeppelin" and "Zeppelin: " or "Boat: ") .. st.from.name)
            GameTooltip:AddLine("Sail to " .. st.to.name .. ", on the way to " .. leg.stop.name, 1, 1, 1)
            if st.name then GameTooltip:AddLine(st.name, 0.7, 0.7, 0.7) end
        end
    elseif self.isHearth then
        GameTooltip:AddLine("Hearthstone")
        GameTooltip:AddLine(GetBindLocation() or "", 1, 1, 1)
    else
        ns.UICommon.LegTooltip(GameTooltip, leg, self.index, { clickable = true })
    end
    GameTooltip:Show()
end

local function pinOnClick(self, button)
    if self.isHearth or self.step then return end
    if button == "RightButton" then
        ns.Menu.OpenStop(self, self.leg, self.index)
    elseif self.index > 1 then
        ns.Route.SetNext(self.leg.stop.key)
    end
end

local function acquirePin()
    usedPins = usedPins + 1
    local pin = pinPool[usedPins]
    if not pin then
        pin = CreateFrame("Button", nil, pinLayer)
        pin:SetSize(PIN_SIZE, PIN_SIZE)
        pin.tex = pin:CreateTexture(nil, "ARTWORK")
        pin.tex:SetAllPoints()
        pin.tex:SetTexture(PIN_TEX)
        pin.text = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        pin.text:SetPoint("CENTER", 0, 0)
        pin.text:SetTextColor(0, 0, 0)
        pin:SetScript("OnEnter", pinOnEnter)
        pin:SetScript("OnLeave", GameTooltip_Hide)
        pin:SetScript("OnClick", pinOnClick)
        pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        pinPool[usedPins] = pin
    end
    pin:Show()
    return pin
end

local function openMapStitched()
    local OM = OpenMapAPI
    return OM and OM.IsStitched and OM.IsStitched() and OM.CanvasFromWorldPos and true or false
end

local function toMap(mapID, p)
    if not p then return nil end
    return ns.HBD:GetZoneCoordinatesFromWorldInstance(p.x, p.y, p.inst, mapID, true)
end

-- OpenMap takes positions in the game's own axis order (as UnitPosition returns them), which is
-- HereBeDragons' (y, x).
local function toOpenMap(_, p)
    if not p then return nil end
    return OpenMapAPI.CanvasFromWorldPos(p.inst, p.y, p.x)
end

-- Keeps the layers above the map art: Blizzard's map needs the fixed levels, OpenMap's stitched
-- art reaches higher.
local function applyLevels(stitched)
    local lineLevel, pinLevel = LINE_LEVEL, PIN_LEVEL
    local top = stitched and OpenMapAPI.ArtTopLevel and OpenMapAPI.ArtTopLevel()
    if top then
        lineLevel = math.max(lineLevel, top + 3)
        pinLevel = math.max(pinLevel, top + 10)
    end
    if lineLayer:GetFrameLevel() ~= lineLevel then lineLayer:SetFrameLevel(lineLevel) end
    if pinLayer:GetFrameLevel() ~= pinLevel then pinLayer:SetFrameLevel(pinLevel) end
    return pinLevel
end

local function draw()
    hideAll()
    local stats = MapLines.stats
    stats.lines, stats.pins, stats.skippedLegs = 0, 0, 0
    stats.draws = stats.draws + 1
    local S = ns.Settings
    local route = ns.Route.current
    local showLine, showPins = S:On("mapLine"), S:On("mapPins")
    if not route or #route.legs == 0 or not (showLine or showPins) then return end

    local mapID = WorldMapFrame:GetMapID()
    if not mapID then return end
    local stitched = openMapStitched()
    local project = stitched and toOpenMap or toMap
    local pinBase = applyLevels(stitched)
    -- The stitched view shows well beyond its host map's rectangle, so cull pins far more loosely.
    local lo, hi = -0.02, 1.02
    if stitched then lo, hi = -4, 5 end
    stats.stitched = stitched
    local canvas = WorldMapFrame:GetCanvas()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local scale = WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer:GetCanvasScale() or 1
    if not scale or scale <= 0 then scale = 1 end
    stats.mapID, stats.w, stats.h, stats.scale = mapID, w, h, scale

    local r, g, b, a = S:Color()
    local thick = S:Get("lineThickness") / scale
    local highlight = S:Get("highlightNext")
    local dashed = S:Get("mapDashed")
    local showSpawns = S:Get("mapSpawns")

    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    drawnX, drawnY, drawnInst = px, py, pinst
    local prev = px and { x = px, y = py, inst = pinst } or route.start

    -- extra: true for the hearth pin, or the flight/boat step a departure pin belongs to.
    local function pinAt(p, label, index, leg, extra, color)
        local x, y = project(mapID, p)
        if not x or x < lo or x > hi or y < lo or y > hi then return end
        local pin = acquirePin()
        pin:SetScale(1 / scale)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", pinLayer, "TOPLEFT", x * w * scale, -y * h * scale)
        pin.text:SetText(label)
        pin.tex:SetVertexColor(color[1], color[2], color[3])
        pin.index, pin.leg = index, leg
        pin.isHearth = extra == true
        pin.step = type(extra) == "table" and extra or nil
        pin:SetFrameLevel(pinBase + (100 - math.min(index, 99)))
        stats.pins = stats.pins + 1
    end

    local FLIGHT_COLOR = { 0.45, 0.8, 1 }
    local BOAT_COLOR = { 0.92, 0.92, 0.92 }
    local function areaAt(p, i)
        local x, y = project(mapID, p)
        local x2 = project(mapID, { x = p.x + (p.radius or 60), y = p.y, inst = p.inst })
        if not (x and x2) or x < lo or x > hi or y < lo or y > hi then return end
        local size = math.abs(x2 - x) * w * 2
        if size < 6 then size = 6 end
        local tex = acquireArea()
        tex:ClearAllPoints()
        tex:SetSize(size, size)
        tex:SetPoint("CENTER", lineLayer, "TOPLEFT", x * w, -y * h)
        tex:SetVertexColor(OBJECTIVE_COLOR[1], OBJECTIVE_COLOR[2], OBJECTIVE_COLOR[3], (highlight and i ~= 1) and 0.5 or 0.8)
        stats.areas = (stats.areas or 0) + 1
    end

    local function segment(p1, p2, i, kind)
        local isFlight = kind == "flight"
        local isBoat = kind == "boat" or kind == "zeppelin"
        local x1, y1 = project(mapID, p1)
        local x2, y2 = project(mapID, p2)
        if not (x1 and x2) then
            stats.skippedLegs = stats.skippedLegs + 1
            return
        end
        local la, t = a, thick
        local cr, cg, cb = r, g, b
        if kind == "objective" then cr, cg, cb = OBJECTIVE_COLOR[1], OBJECTIVE_COLOR[2], OBJECTIVE_COLOR[3] end
        if isFlight then cr, cg, cb = FLIGHT_COLOR[1], FLIGHT_COLOR[2], FLIGHT_COLOR[3]; t = thick * 0.8 end
        if isBoat then cr, cg, cb = BOAT_COLOR[1], BOAT_COLOR[2], BOAT_COLOR[3]; t = thick * 0.8; la = a * 0.8 end
        if p1.inst ~= p2.inst and not isBoat then la = a * 0.35 end
        if highlight then
            -- The next leg stands out; later ones fade the further along the route they are.
            if i == 1 then t = t * 1.7 else la = la * math.max(0.3, 0.8 ^ (i - 1)) end
        end
        local function draw1(ax, ay, bx, by)
            local line = acquireLine()
            line:SetVertexColor(cr, cg, cb, la)
            line:SetThickness(t)
            line:SetStartPoint("TOPLEFT", lineLayer, ax, -ay)
            line:SetEndPoint("TOPLEFT", lineLayer, bx, -by)
            stats.lines = stats.lines + 1
        end
        if dashed and (isFlight or isBoat) then
            for _, d in ipairs(ns.Util.Dashes(x1 * w, y1 * h, x2 * w, y2 * h, DASH / scale, GAP / scale, MAX_DASHES)) do
                draw1(d[1], d[2], d[3], d[4])
            end
        else
            draw1(x1 * w, y1 * h, x2 * w, y2 * h)
        end
    end

    -- A walk along its path's bends once Shortest Path Forever has found them, else straight. The
    -- walk from where you stand follows the live path from the stretch you are on.
    local function walkSegment(p1, p2, i, kind, fromHere)
        local pts, first
        if fromHere then
            pts = ns.Walks.LivePath(p2)
            if pts then first = ns.Util.PathAhead(pts, p1.x, p1.y) or #pts end
        else
            pts, first = ns.Walks.Path(p1, p2), 2
        end
        if not pts then
            segment(p1, p2, i, kind)
            return
        end
        local last = p1
        for k = first, #pts - 1 do
            segment(last, pts[k], i, kind)
            last = pts[k]
        end
        segment(last, p2, i, kind)
    end

    -- Spawn points of the next objective, as small dots.
    local function spawnDots(c)
        local size = DOT_SIZE / scale
        for _, p in ipairs(ns.Util.Thin(c.spawns or {}, MAX_DOTS)) do
            local x, y = project(mapID, p)
            if x and x >= lo and x <= hi and y >= lo and y <= hi then
                local tex = acquireDot()
                tex:ClearAllPoints()
                tex:SetSize(size, size)
                tex:SetPoint("CENTER", lineLayer, "TOPLEFT", x * w, -y * h)
                tex:SetVertexColor(1, 0.85, 0.55, 0.95)
                stats.dots = (stats.dots or 0) + 1
            end
        end
    end

    stats.areas, stats.dots = 0, 0
    for i, leg in ipairs(route.legs) do
        local from = (leg.viaHearth and route.hearth) or prev
        local isObj = leg.stop.kind == "objective"
        local walkKind = isObj and "objective" or "walk"
        if showLine and from then
            local landing = (i == 1) and ns.Flights.InFlightTo() or nil
            if landing then
                segment(from, landing, i, "flight")
                walkSegment(landing, leg.cand, i, walkKind)
            elseif leg.steps then
                for k, st in ipairs(leg.steps) do
                    -- The first leg's opening walk starts where you are now, not where it was planned.
                    local here = k == 1 and i == 1 and st.kind == "walk"
                    local p1 = here and from or st.from
                    if st.kind == "walk" then
                        walkSegment(p1, st.to, i, walkKind, here)
                    else
                        segment(p1, st.to, i, st.kind)
                    end
                end
            else
                walkSegment(from, leg.cand, i, walkKind, i == 1 and not leg.viaHearth)
            end
        end
        if isObj and (showLine or showPins) then areaAt(leg.cand, i) end
        if isObj and i == 1 and showSpawns then spawnDots(leg.cand) end
        if showPins then
            if leg.viaHearth and route.hearth then pinAt(route.hearth, "H", i, leg, true, { 0.4, 0.8, 1 }) end
            if leg.steps and not (i == 1 and ns.Flights.InFlightTo()) then
                for _, st in ipairs(leg.steps) do
                    if st.kind == "flight" then
                        pinAt(st.from, "F", i, leg, st, FLIGHT_COLOR)
                    elseif st.kind ~= "walk" then
                        pinAt(st.from, "B", i, leg, st, BOAT_COLOR)
                    end
                end
            end
            pinAt(leg.cand, tostring(i), i, leg, false, i == 1 and { 0.3, 1, 0.3 } or (isObj and OBJECTIVE_COLOR or { r, g, b }))
        end
        prev = leg.cand
    end
end

-- The player has moved since the last drawing (or appeared, or changed continent).
local function playerMoved()
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    if not px or not drawnX then return px ~= drawnX end
    if pinst ~= drawnInst then return true end
    local dx, dy = px - drawnX, py - drawnY
    return dx * dx + dy * dy >= PLAYER_MOVE * PLAYER_MOVE
end

local function update(_, elapsed)
    local canvas = WorldMapFrame:GetCanvas()
    local mapID = WorldMapFrame:GetMapID()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local scale = WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer:GetCanvasScale() or 1
    sincePlayer = sincePlayer + (elapsed or 0)
    local moved = false
    if sincePlayer > PLAYER_REFRESH and ns.Route.current then
        sincePlayer = 0
        moved = playerMoved()
    end
    if dirty or mapID ~= shownMap or w ~= shownW or h ~= shownH or scale ~= shownScale or moved then
        dirty = false
        sincePlayer = 0
        shownMap, shownW, shownH, shownScale = mapID, w, h, scale
        local ok, err = pcall(draw)
        if not ok then
            ns.ReportError(err)
            hideAll()
        end
    end
end

local function setup()
    if driver or not WorldMapFrame or not WorldMapFrame.GetCanvas then return end
    local canvas = WorldMapFrame:GetCanvas()
    lineLayer = CreateFrame("Frame", nil, canvas)
    lineLayer:SetAllPoints(canvas)
    lineLayer:SetFrameLevel(LINE_LEVEL)
    pinLayer = CreateFrame("Frame", nil, canvas)
    pinLayer:SetAllPoints(canvas)
    pinLayer:SetFrameLevel(PIN_LEVEL)
    driver = CreateFrame("Frame", nil, canvas)
    driver:SetScript("OnUpdate", update)
    driver:SetScript("OnShow", function() dirty = true end)

    -- OpenMap's stitched view moves without a map change; redraw when it does.
    local OM = OpenMapAPI
    if OM and OM.RegisterCallback then
        local function invalidate() dirty = true end
        pcall(OM.RegisterCallback, MapLines, "OpenMap_ViewChanged", invalidate)
        pcall(OM.RegisterCallback, MapLines, "OpenMap_StitchedChanged", invalidate)
    end
end

function MapLines.Redraw()
    dirty = true
end

function MapLines.Diagnose()
    local st = MapLines.stats
    ns.Print(("OpenMap: %s"):format(OpenMapAPI and (("installed, stitched map %s, art top level %s"):format(
        openMapStitched() and "ON" or "off", tostring(OpenMapAPI.ArtTopLevel and OpenMapAPI.ArtTopLevel()))) or "not installed"))
    ns.Print(("map layer: %s, lines drawn %d, pins %d, legs not on this map %d, map %s, canvas %sx%s, scale %s"):format(
        driver and "ready" or "NOT SET UP", st.lines or 0, st.pins or 0, st.skippedLegs or 0, tostring(st.mapID),
        st.w and ("%.0f"):format(st.w) or "?", st.h and ("%.0f"):format(st.h) or "?", st.scale and ("%.2f"):format(st.scale) or "?"))
    if lineLayer then
        ns.Print(("frame levels: lines %d, pins %d, canvas %d"):format(lineLayer:GetFrameLevel(), pinLayer:GetFrameLevel(),
            WorldMapFrame:GetCanvas():GetFrameLevel()))
    end
end

ns.On("LOGIN", function()
    if WorldMapFrame then
        setup()
    else
        ns.RegisterEvent("ADDON_LOADED", function(_, name)
            if name == "Blizzard_WorldMap" then setup() end
        end)
    end
end)

ns.On("ROUTE_UPDATED", MapLines.Redraw)
ns.On("FLIGHT_STARTED", MapLines.Redraw)
ns.On("FLIGHT_LANDED", MapLines.Redraw)
ns.On("SETTING_CHANGED", MapLines.Redraw)
ns.On("WALKS_UPDATED", MapLines.Redraw)
