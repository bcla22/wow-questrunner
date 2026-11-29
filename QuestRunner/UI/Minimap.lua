-- Minimap: numbered stop pins (the next stop sticks to the edge when out of range), a line from
-- the player to the next stop, and the next objective's spawn points as small dots. Pins share the
-- tracker's tooltip (UI/Common.lua).
local _, ns = ...

local MinimapUI = {}
ns.MinimapUI = MinimapUI

local PIN_TEX = "Interface\\AddOns\\QuestRunner\\Media\\pin.png"
local REF = "QuestRunner"

local MAX_DOTS = 40
local pool, used = {}, 0
local dots, usedDots = {}, 0
local lineFrame, line
local nextPin

local function acquire()
    used = used + 1
    local pin = pool[used]
    if not pin then
        pin = CreateFrame("Frame", nil, Minimap)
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
    nextPin = nil
    if line then line:Hide() end

    local S = ns.Settings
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
                nextPin = pin
                -- With only the line enabled, keep the next-stop pin as an invisible anchor.
                pin:SetAlpha(showPins and 1 or 0)
            end
        end
    end
end

local function updateLine()
    if not line then return end
    if not (nextPin and nextPin:IsShown() and ns.Settings:On("minimapLine")) then
        line:Hide()
        return
    end
    local _, _, _, ox, oy = nextPin:GetPoint(1)
    if not ox then line:Hide(); return end
    local r, g, b = ns.Settings:Color()
    line:SetVertexColor(r, g, b, 0.8)
    line:SetStartPoint("CENTER", Minimap, 0, 0)
    line:SetEndPoint("CENTER", Minimap, ox, oy)
    line:Show()
end

ns.On("LOGIN", function()
    lineFrame = CreateFrame("Frame", nil, Minimap)
    lineFrame:SetAllPoints(Minimap)
    lineFrame:SetFrameLevel(Minimap:GetFrameLevel() + 2)
    line = lineFrame:CreateLine(nil, "ARTWORK")
    line:SetTexture("Interface\\Buttons\\WHITE8X8")
    line:SetThickness(2)
    line:Hide()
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
