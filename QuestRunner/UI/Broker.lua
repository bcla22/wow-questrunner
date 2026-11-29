-- Minimap button and data broker entry: progress and time left at a glance. Left-click shows or
-- hides the tracker, right-click opens the route menu, Shift-click re-plans. The button can be
-- dragged around the minimap's edge. When a LibDataBroker display (Titan Panel, Bazooka,
-- ChocolateBar, ...) is installed, the same entry appears there; LibDataBroker is optional and only
-- used when another addon has loaded it.
local _, ns = ...

local Broker = {}
ns.Broker = Broker

local ICON = "Interface\\Icons\\INV_Misc_Map_01"
local DEFAULT_ANGLE = 200 -- degrees, counter-clockwise from the right

local button, ldbObject

local function S() return ns.Settings end

---Short status: "3/7 · 12 min", "done", or "no route".
function Broker.Text()
    local route = ns.Route.current
    local doneQ, leftQ, doneO, leftO = ns.Route.Counts()
    if not route or #route.legs == 0 then
        return (doneQ + doneO > 0) and "done" or "no route"
    end
    local text = ("%d/%d"):format(doneQ, doneQ + leftQ)
    if doneO + leftO > 0 then text = text .. (" +%d obj"):format(leftO) end
    return text .. "  " .. ns.Util.Duration(ns.Route.RemainingTime())
end

function Broker.Tooltip(tt)
    tt:AddLine("QuestRunner")
    local route = ns.Route.current
    if route and #route.legs > 0 then
        tt:AddLine(("%s left, about %s"):format(ns.Util.Plural(#route.legs, "stop"),
            ns.Util.Duration(ns.Route.RemainingTime())), 1, 1, 1)
        tt:AddLine("Next: " .. ns.UICommon.ActionText(route.legs[1]), 0.6, 1, 0.6, true)
    else
        tt:AddLine("Nothing to turn in right now.", 1, 1, 1)
    end
    local P = ns.Route.progress
    if P.xp > 0 or P.money > 0 then tt:AddLine("Earned this run: " .. ns.UICommon.RewardText(P.xp, P.money)) end
    tt:AddLine("Left-click: show / hide the tracker", 0.5, 1, 0.5)
    tt:AddLine("Right-click: menu", 0.5, 1, 0.5)
    tt:AddLine("Shift-click: re-plan", 0.5, 1, 0.5)
end

function Broker.Click(owner, mouse)
    if mouse == "RightButton" then
        ns.Menu.OpenRoute(owner)
    elseif IsShiftKeyDown() then
        ns.Route.Plan("minimap button")
    else
        ns.Tracker.Toggle()
    end
end

-- Minimap button --------------------------------------------------------------------------

local function place(angle)
    local rad = math.rad(angle)
    local r = (Minimap:GetWidth() or 140) / 2 + 10
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

local function dragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (mx and cx) then return end
    local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    QuestRunnerDB.ui.minimapAngle = angle
    place(angle)
end

local function createButton()
    local b = CreateFrame("Button", "QuestRunnerMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(ICON)
    b.icon:SetSize(17, 17)
    b.icon:SetPoint("TOPLEFT", 7, -6)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", -4, 4)

    b:SetScript("OnClick", function(self, mouse) Broker.Click(self, mouse) end)
    b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", dragUpdate) end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        Broker.Tooltip(GameTooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

function Broker.Refresh()
    local s = S()
    if ldbObject then
        ldbObject.text = s:Get("enabled") and Broker.Text() or "off"
    end
    if not s:On("minimapButton") then
        if button then button:Hide() end
        return
    end
    if not button then
        button = createButton()
        place(QuestRunnerDB.ui.minimapAngle or DEFAULT_ANGLE)
    end
    local route = ns.Route.current
    button.count:SetText(route and #route.legs > 0 and tostring(#route.legs) or "")
    button:Show()
end

local function setupBroker()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    if not LDB or ldbObject then return end
    ldbObject = LDB:NewDataObject("QuestRunner", {
        type = "data source", label = "QuestRunner", text = "", icon = ICON,
        OnClick = function(frame, mouse) Broker.Click(frame, mouse) end,
        OnTooltipShow = function(tt) Broker.Tooltip(tt) end,
    })
end

ns.On("LOGIN", function()
    setupBroker()
    Broker.Refresh()
    ns.NewTicker(5, Broker.Refresh) -- the time left moves as you travel
end)
ns.On("ROUTE_UPDATED", Broker.Refresh)
ns.On("PROGRESS_UPDATED", Broker.Refresh)
ns.On("SETTING_CHANGED", Broker.Refresh)
