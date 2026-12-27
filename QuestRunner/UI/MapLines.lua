-- World map route line and numbered pins. The redraw driver follows Questie's waypoint lines
-- (Modules/Map/Waypoints/WaypointMap.lua). When OpenMap's stitched map is showing, positions come
-- from OpenMapAPI and the layers are lifted above its art.
local _, ns = ...
local L = ns.L

local MapLines = {}
ns.MapLines = MapLines

local Common = ns.UICommon
local COLOR = Common.COLOR
local AREA_TEX = "Interface\\AddOns\\QuestRunner\\Media\\area.png"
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
local dirty = true
local shownMap, shownW, shownH, shownScale
local sincePlayer = 0
local drawnX, drawnY, drawnInst -- where the player stood at the last drawing
MapLines.stats = { lines = 0, pins = 0, skippedLegs = 0, draws = 0 }

local RIDE_PIN = { boat = L["Boat: %s"], zeppelin = L["Zeppelin: %s"], tram = L["Tram: %s"], portal = L["Portal: %s"] }
local RIDE_PIN_TO = { tram = L["Ride to %s, on the way to %s"], portal = L["Go through to %s, on the way to %s"] }
local RIDE_LETTER = { tram = "T", portal = "P" } -- else "B"

local function pinOnEnter(self)
    local leg = self.leg
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.step then
        local st = self.step
        if st.kind == "flight" then
            GameTooltip:AddLine(L["Flight: %s"]:format(st.from.name))
            GameTooltip:AddLine(L["Fly to %s, on the way to %s"]:format(st.to.name, leg.stop.name), 1, 1, 1)
            if st.from.fm then GameTooltip:AddLine(L["Flight master: %s"]:format(st.from.fm), 0.7, 0.7, 0.7) end
        else
            GameTooltip:AddLine(RIDE_PIN[st.kind]:format(st.from.name))
            GameTooltip:AddLine((RIDE_PIN_TO[st.kind] or L["Sail to %s, on the way to %s"]):format(st.to.name, leg.stop.name), 1, 1, 1)
        end
    elseif self.isHearth then
        GameTooltip:AddLine(L["Hearthstone"])
        GameTooltip:AddLine(GetBindLocation() or "", 1, 1, 1)
    else
        Common.LegTooltip(GameTooltip, leg, self.index, { clickable = true })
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

local function texturePool(layer, path)
    return Common.Pool(function()
        local tex = lineLayer:CreateTexture(nil, layer)
        tex:SetTexture(path)
        return tex
    end)
end
local dots, areas = texturePool("OVERLAY", Common.PIN_TEX), texturePool("ARTWORK", AREA_TEX)
local lines = Common.Pool(function()
    local line = lineLayer:CreateLine(nil, "OVERLAY")
    line:SetColorTexture(1, 1, 1, 1)
    return line
end)
local pins = Common.Pool(function()
    local pin = CreateFrame("Button", nil, pinLayer)
    pin:SetSize(PIN_SIZE, PIN_SIZE)
    Common.PinArt(pin, "ARTWORK")
    pin:SetScript("OnEnter", ns.Safe(pinOnEnter))
    pin:SetScript("OnLeave", GameTooltip_Hide)
    pin:SetScript("OnClick", ns.Safe(pinOnClick))
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return pin
end)

local function openMapStitched()
    local OM = OpenMapAPI
    return OM and OM.IsStitched and OM.IsStitched() and OM.CanvasFromWorldPos and true or false
end

local function toMap(mapID, p)
    if not p then return nil end
    return ns.HBD:GetZoneCoordinatesFromWorldInstance(p.x, p.y, p.inst, mapID, true)
end

-- OpenMap takes positions as UnitPosition returns them, which is HereBeDragons' (y, x).
local function toOpenMap(_, p)
    if not p then return nil end
    return OpenMapAPI.CanvasFromWorldPos(p.inst, p.y, p.x)
end

-- Blizzard's map needs the fixed levels; OpenMap's stitched art reaches higher.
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

-- The map being drawn on and how: set by readView for the drawing functions below.
-- { mapID, project, lo, hi (how far off the map still counts), w, h, scale, pinBase (frame level),
-- color, alpha, thick, highlight, dashed }
local view = {}

local function canvasScale()
    return WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer:GetCanvasScale() or 1
end

local function readView(mapID)
    local S, stats = ns.Settings, MapLines.stats
    local stitched = openMapStitched()
    view.mapID, view.project = mapID, stitched and toOpenMap or toMap
    view.pinBase = applyLevels(stitched)
    -- The stitched view shows well beyond its host map's rectangle, so cull pins far more loosely.
    view.lo, view.hi = -0.02, 1.02
    if stitched then view.lo, view.hi = -4, 5 end
    local canvas = WorldMapFrame:GetCanvas()
    view.w, view.h = canvas:GetWidth(), canvas:GetHeight()
    local scale = canvasScale()
    if not scale or scale <= 0 then scale = 1 end
    view.scale = scale
    local r, g, b, a = S:Color()
    view.color, view.alpha = { r, g, b }, a
    view.thick = S:Get("lineThickness") / scale
    view.highlight, view.dashed = S:Get("highlightNext"), S:Get("mapDashed")
    stats.mapID, stats.w, stats.h, stats.scale = mapID, view.w, view.h, scale
end

-- Where a point is on the map (0-1), or nil when it is off it.
local function onMap(p)
    local x, y = view.project(view.mapID, p)
    local lo, hi = view.lo, view.hi
    if not x or x < lo or x > hi or y < lo or y > hi then return nil end
    return x, y
end

---@param extra table? { step = a travel step } or { hearth = true }, for a pin that isn't the stop
local function pinAt(p, label, index, leg, color, extra)
    local x, y = onMap(p)
    if not x then return end
    local scale = view.scale
    local pin = pins:Get()
    pin:SetScale(1 / scale)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", pinLayer, "TOPLEFT", x * view.w * scale, -y * view.h * scale)
    pin.text:SetText(label)
    pin.tex:SetVertexColor(color[1], color[2], color[3])
    pin.index, pin.leg = index, leg
    pin.isHearth = extra ~= nil and extra.hearth == true
    pin.step = extra and extra.step or nil
    pin:SetFrameLevel(view.pinBase + (100 - math.min(index, 99)))
    MapLines.stats.pins = MapLines.stats.pins + 1
end

local function areaAt(p, i)
    local x, y = onMap(p)
    local x2 = view.project(view.mapID, { x = p.x + (p.radius or 60), y = p.y, inst = p.inst })
    if not (x and x2) then return end
    local size = math.max(6, math.abs(x2 - x) * view.w * 2)
    local tex, c = areas:Get(), COLOR.objective
    tex:ClearAllPoints()
    tex:SetSize(size, size)
    tex:SetPoint("CENTER", lineLayer, "TOPLEFT", x * view.w, -y * view.h)
    tex:SetVertexColor(c[1], c[2], c[3], (view.highlight and i ~= 1) and 0.5 or 0.8)
    MapLines.stats.areas = MapLines.stats.areas + 1
end

local function spawnDots(c)
    local size, color = DOT_SIZE / view.scale, COLOR.spawn
    for _, p in ipairs(ns.Util.Thin(c.spawns or {}, MAX_DOTS)) do
        local x, y = onMap(p)
        if x then
            local tex = dots:Get()
            tex:ClearAllPoints()
            tex:SetSize(size, size)
            tex:SetPoint("CENTER", lineLayer, "TOPLEFT", x * view.w, -y * view.h)
            tex:SetVertexColor(color[1], color[2], color[3], 0.95)
            MapLines.stats.dots = MapLines.stats.dots + 1
        end
    end
end

local function putLine(ax, ay, bx, by, color, alpha, thick)
    local line = lines:Get()
    line:SetVertexColor(color[1], color[2], color[3], alpha)
    line:SetThickness(thick)
    line:SetStartPoint("TOPLEFT", lineLayer, ax, -ay)
    line:SetEndPoint("TOPLEFT", lineLayer, bx, -by)
    MapLines.stats.lines = MapLines.stats.lines + 1
end

-- kind: "walk", "objective" (a walk to one), "flight", "boat", "zeppelin", "tram" or "portal".
local function segment(p1, p2, i, kind)
    local isFlight = kind == "flight"
    local isBoat = kind == "boat" or kind == "zeppelin" or kind == "tram" or kind == "portal"
    local x1, y1 = view.project(view.mapID, p1)
    local x2, y2 = view.project(view.mapID, p2)
    if not (x1 and x2) then
        MapLines.stats.skippedLegs = MapLines.stats.skippedLegs + 1
        return
    end
    local color, alpha, thick = view.color, view.alpha, view.thick
    if kind == "objective" then color = COLOR.objective end
    if isFlight then color, thick = COLOR.flight, thick * 0.8 end
    if isBoat then color, thick, alpha = COLOR.boat, thick * 0.8, alpha * 0.8 end
    if p1.inst ~= p2.inst and not isBoat then alpha = view.alpha * 0.35 end
    if view.highlight then
        if i == 1 then thick = thick * 1.7 else alpha = alpha * math.max(0.3, 0.8 ^ (i - 1)) end
    end
    local w, h, scale = view.w, view.h, view.scale
    if view.dashed and (isFlight or isBoat) then
        for _, d in ipairs(ns.Util.Dashes(x1 * w, y1 * h, x2 * w, y2 * h, DASH / scale, GAP / scale, MAX_DASHES)) do
            putLine(d[1], d[2], d[3], d[4], color, alpha, thick)
        end
    else
        putLine(x1 * w, y1 * h, x2 * w, y2 * h, color, alpha, thick)
    end
end

-- The walk from where you stand follows the live path from the stretch you are on.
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

local function drawLegLines(leg, i, from, landing)
    local walkKind = leg.stop.kind == "objective" and "objective" or "walk"
    if landing then
        segment(from, landing, i, "flight")
        walkSegment(landing, leg.cand, i, walkKind)
    elseif leg.steps then
        -- In the tram the way to its entrance is behind you, and there is no position to draw it from.
        local riding = i == 1 and ns.Flights.TramTo(leg)
        for k, st in ipairs(leg.steps) do
            -- The first leg's opening walk starts where you are now, not where it was planned.
            local here = k == 1 and i == 1 and st.kind == "walk"
            local p1 = here and from or st.from
            if st.kind ~= "walk" then
                segment(p1, st.to, i, st.kind)
            elseif not (here and riding) then
                walkSegment(p1, st.to, i, walkKind, here)
            end
        end
    else
        walkSegment(from, leg.cand, i, walkKind, i == 1 and not leg.viaHearth)
    end
end

local function drawLegPins(leg, i, hearth, landing)
    if leg.viaHearth and hearth then pinAt(hearth, "H", i, leg, COLOR.hearth, { hearth = true }) end
    if not landing then
        for _, st in ipairs(leg.steps or {}) do
            if st.kind == "flight" then
                pinAt(st.from, "F", i, leg, COLOR.flight, { step = st })
            elseif st.kind ~= "walk" then
                pinAt(st.from, RIDE_LETTER[st.kind] or "B", i, leg, COLOR.boat, { step = st })
            end
        end
    end
    local color = leg.stop.kind == "objective" and COLOR.objective or view.color
    pinAt(leg.cand, tostring(i), i, leg, i == 1 and COLOR.go or color)
end

local function draw()
    local stats = MapLines.stats
    stats.lines, stats.pins, stats.skippedLegs, stats.areas, stats.dots = 0, 0, 0, 0, 0
    stats.draws = stats.draws + 1
    local S = ns.Settings
    local route = ns.Route.current
    local showLine, showPins = S:On("mapLine"), S:On("mapPins")
    if not route or #route.legs == 0 or not (showLine or showPins) then return end
    local mapID = WorldMapFrame:GetMapID()
    if not mapID then return end
    readView(mapID)

    local px, py, pinst = ns.Flights.PlayerPosition()
    drawnX, drawnY, drawnInst = px, py, pinst
    local prev = px and { x = px, y = py, inst = pinst } or route.start
    for i, leg in ipairs(route.legs) do
        local from = (leg.viaHearth and route.hearth) or prev
        local landing = (i == 1) and ns.Flights.InFlightTo() or nil
        if showLine and from then drawLegLines(leg, i, from, landing) end
        if leg.stop.kind == "objective" then
            areaAt(leg.cand, i)
            if i == 1 and S:Get("mapSpawns") then spawnDots(leg.cand) end
        end
        if showPins then drawLegPins(leg, i, route.hearth, landing) end
        prev = leg.cand
    end
end

-- The lines and dots still needed stay shown. The pins are hidden and shown again, so that one under
-- the mouse gets its new tooltip.
local function redraw()
    pins:Clear()
    local reused = { lines, areas, dots }
    for _, pool in ipairs(reused) do pool:Rewind() end
    if not xpcall(draw, ns.ReportError) then
        pins:Clear()
        for _, pool in ipairs(reused) do pool:Rewind() end
    end
    for _, pool in ipairs(reused) do pool:HideRest() end
end

local function playerMoved()
    local px, py, pinst = ns.Flights.PlayerPosition()
    if not px or not drawnX then return px ~= drawnX end
    if pinst ~= drawnInst then return true end
    local dx, dy = px - drawnX, py - drawnY
    return dx * dx + dy * dy >= PLAYER_MOVE * PLAYER_MOVE
end

local function update(_, elapsed)
    local canvas = WorldMapFrame:GetCanvas()
    local mapID = WorldMapFrame:GetMapID()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local scale = canvasScale()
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
        redraw()
    end
end

function MapLines.Redraw()
    dirty = true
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
    driver:SetScript("OnUpdate", ns.SafeUpdate(update))
    driver:SetScript("OnShow", MapLines.Redraw)

    -- OpenMap's stitched view moves without a map change; redraw when it does.
    local OM = OpenMapAPI
    if OM and OM.RegisterCallback then
        local function invalidate() dirty = true end
        pcall(OM.RegisterCallback, MapLines, "OpenMap_ViewChanged", invalidate)
        pcall(OM.RegisterCallback, MapLines, "OpenMap_StitchedChanged", invalidate)
    end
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
