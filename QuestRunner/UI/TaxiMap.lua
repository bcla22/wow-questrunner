-- Highlights the planned flight on the flight master's map: both the classic TaxiFrame and the
-- newer FlightMapFrame. Flight points are matched by taxi node id, by name only when the client
-- gives no ids.
local _, ns = ...

local TaxiMap = {}
ns.TaxiMap = TaxiMap
TaxiMap.stats = { segments = 0 }

local COLOR = { 0.45, 0.8, 1 }
local RING_TEX = "Interface\\AddOns\\QuestRunner\\Media\\ring.png"

local overlay
local lines, used = {}, 0
local ring, label

local function hideAll()
    for i = 1, #lines do lines[i]:Hide() end
    used = 0
    if ring then ring:Hide() end
    if label then label:Hide() end
    if overlay then overlay:Hide() end
end

local function ensureOverlay(parent, level)
    if not overlay then
        overlay = CreateFrame("Frame", nil, parent)
        ring = overlay:CreateTexture(nil, "OVERLAY")
        ring:SetTexture(RING_TEX)
        ring:SetVertexColor(COLOR[1], COLOR[2], COLOR[3], 0.9)
        label = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetTextColor(COLOR[1], COLOR[2], COLOR[3])
        label:SetShadowOffset(1, -1)
    end
    overlay:SetParent(parent)
    overlay:SetAllPoints(parent)
    overlay:SetFrameStrata(parent:GetFrameStrata())
    overlay:SetFrameLevel(level)
    overlay:Show()
    return overlay
end

local function acquireLine()
    used = used + 1
    local line = lines[used]
    if not line then
        line = overlay:CreateLine(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 1)
        lines[used] = line
    end
    line:Show()
    return line
end

local function link(a, b)
    TaxiMap.stats.segments = TaxiMap.stats.segments + 1
    local under = acquireLine()
    under:SetVertexColor(0, 0, 0, 0.75)
    under:SetThickness(7)
    under:SetStartPoint("CENTER", a)
    under:SetEndPoint("CENTER", b)
    local top = acquireLine()
    top:SetVertexColor(COLOR[1], COLOR[2], COLOR[3], 1)
    top:SetThickness(4)
    top:SetStartPoint("CENTER", a)
    top:SetEndPoint("CENTER", b)
    top:SetDrawLayer("OVERLAY")
end

local function collectNodes()
    local bySlot, byId, byName = {}, {}, {}
    if FlightMapFrame and FlightMapFrame:IsShown() and FlightMapFrame.EnumeratePinsByTemplate then
        for pin in FlightMapFrame:EnumeratePinsByTemplate("FlightMap_FlightPointPinTemplate") do
            local d = pin.taxiNodeData
            if d and d.slotIndex then
                bySlot[d.slotIndex] = pin
                if d.nodeID then byId[d.nodeID] = d.slotIndex end
                if d.name then byName[d.name] = d.slotIndex end
            end
        end
        local canvas = FlightMapFrame:GetCanvas()
        return bySlot, byId, byName, canvas, canvas:GetFrameLevel() + 1
    end
    if TaxiFrame and TaxiFrame:IsShown() then
        local ids = ns.Flights.TaxiNodeIds() or {}
        for i = 1, NumTaxiNodes() do
            local button = _G["TaxiButton" .. i]
            if button and button:IsShown() then
                bySlot[i] = button
                if ids[i] then byId[ids[i]] = i end
                byName[TaxiNodeName(i)] = i
            end
        end
        local parent = TaxiRouteMap or TaxiFrame
        return bySlot, byId, byName, parent, parent:GetFrameLevel() + 1
    end
end

local function currentSlot()
    for i = 1, NumTaxiNodes() do
        if TaxiNodeGetType(i) == "CURRENT" then return i end
    end
end

local function hopSlots(here, dest)
    local slots = {}
    local hops = GetNumRoutes and GetNumRoutes(dest) or 1
    if TaxiGetNodeSlot then
        for hop = 1, hops do
            -- Each hop's source, so the first is here itself.
            local s = TaxiGetNodeSlot(dest, hop, true)
            if s and s > 0 and s ~= here then slots[#slots + 1] = s end
        end
    elseif TaxiGetDestX and TaxiNodePosition then
        -- Older API: match each hop's end position to the nearest node.
        for hop = 1, hops do
            local hx, hy = TaxiGetDestX(dest, hop), TaxiGetDestY(dest, hop)
            local best, bestD
            for i = 1, NumTaxiNodes() do
                local x, y = TaxiNodePosition(i)
                local d = (x - hx) ^ 2 + (y - hy) ^ 2
                if not bestD or d < bestD then best, bestD = i, d end
            end
            slots[#slots + 1] = best
        end
    end
    if slots[#slots] ~= dest then slots[#slots + 1] = dest end
    return slots
end

local function plannedFlight(hereId, hereName)
    local route = ns.Route.current
    if not route then return nil end
    for _, leg in ipairs(route.legs) do
        for _, st in ipairs(leg.steps or {}) do
            if st.kind == "flight" then
                if hereId and st.from.id == hereId or not hereId and st.from.name == hereName then return leg, st end
            end
        end
    end
    local first = route.legs[1]
    return first, first and first.flight
end

function TaxiMap.Refresh()
    hideAll()
    TaxiMap.stats.segments, TaxiMap.stats.dest = 0, nil
    if not ns.Settings:On("taxiHighlight") then return end
    local bySlot, byId, byName, parent, level = collectNodes()
    if not parent then return end
    local here = currentSlot()
    if not here then return end
    local hereId
    for id, slot in pairs(byId) do if slot == here then hereId = id end end
    local leg, flight = plannedFlight(hereId, TaxiNodeName(here))
    if not (leg and flight) then return end
    local dest = (flight.to.id and byId[flight.to.id]) or byName[flight.to.name]
    if not dest or dest == here then return end

    ensureOverlay(parent, level)
    local prev = bySlot[here]
    for _, slot in ipairs(hopSlots(here, dest)) do
        local node = bySlot[slot]
        if prev and node then link(prev, node) end
        prev = node or prev
    end

    TaxiMap.stats.dest = flight.to.name
    local destFrame = bySlot[dest]
    if destFrame then
        local size = math.max(destFrame:GetWidth(), 16) * 2.2
        ring:ClearAllPoints()
        ring:SetPoint("CENTER", destFrame)
        ring:SetSize(size, size)
        ring:SetAlpha(1)
        ring:Show()
        label:ClearAllPoints()
        label:SetPoint("BOTTOM", destFrame, "TOP", 0, 6)
        label:SetText(("Fly here for %s"):format(leg.stop.name))
        label:Show()
    end
    ns.Debug("flight map: highlighting", TaxiNodeName(here), "->", flight.to.name)
end

ns.On("LOGIN", function()
    ns.RegisterEvent("TAXIMAP_OPENED", function()
        -- The game shows its flight map from this same event, and the newer map adds its pins over
        -- the next frames: draw once it is up, then once more.
        ns.After(0, TaxiMap.Refresh)
        ns.After(0.3, TaxiMap.Refresh)
    end)
    ns.RegisterEvent("TAXIMAP_CLOSED", hideAll)
end)

local function taxiShown()
    return (TaxiFrame and TaxiFrame:IsShown()) or (FlightMapFrame and FlightMapFrame:IsShown())
end

ns.On("ROUTE_UPDATED", function()
    if taxiShown() then TaxiMap.Refresh() end
end)

ns.On("SETTING_CHANGED", function(key)
    if key == "taxiHighlight" or key == "enabled" or key == "*" then
        if taxiShown() then
            TaxiMap.Refresh()
        else
            hideAll()
        end
    end
end)
