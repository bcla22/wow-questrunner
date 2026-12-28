-- The movable on-screen tracker: the route's stops, what to do next, recently finished stops and
-- notes about quests left out. docs/tracker.md describes how it behaves.
local _, ns = ...
local L = ns.L

local Tracker = {}
ns.Tracker = Tracker

local WIDTH = 250          -- default width
local HEADER_H = 24
local MIN_W, MAX_W = 180, 700
local MIN_H, MAX_H = 60, 1400
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t "
-- Finished stops are a confirmation, not a log: each shows for DONE_SECONDS, at most MAX_DONE at once.
-- The trackerDone tip in Core/Settings.lua states both.
local MAX_DONE = 3
local DONE_SECONDS = 90
Tracker.DONE_SECONDS = DONE_SECONDS
local MAX_LEFT = 4
local COMPACT_STOPS = 3
local NOTICE_SECONDS = 15
local OBJ_ICON = {
    kill = "|TInterface\\TargetingFrame\\UI-TargetingFrame-Skull:12:12:0:0|t ",
    item = "|TInterface\\Icons\\INV_Misc_Bag_10:12:12:0:0|t ",
    object = "|TInterface\\Icons\\INV_Misc_Gear_01:12:12:0:0|t ",
    event = "|TInterface\\Icons\\INV_Misc_Map_01:12:12:0:0|t ",
    talk = "|TInterface\\GossipFrame\\GossipGossipIcon:12:12:0:0|t ",
}
OBJ_ICON.other = OBJ_ICON.object
local MODE_H = 16          -- height of the objectives switch under the title
-- The objectives switch: one button per value of the `objectives` setting.
local MODES = {
    { value = "off", label = L["Turn-ins"], tip = L["Only quests ready to turn in."] },
    { value = "along", label = L["Along the way"], tip = L["Turn-ins, plus open quests' objectives when they cost little extra travel."] },
    { value = "all", label = L["All"], tip = L["Every open quest's objectives and turn-in."] },
}

local S, C = ns.Settings, ns.UICommon
local COLOR = C.COLOR
local HEARTH_TAG = C.Colored("hearth", L["[H]"]) .. " "
local WHEN_DONE = "  " .. C.Colored("muted", L["(when done)"])
local summary -- the last finished run, shown until the next route starts

local function progressText(stop) return ns.Util.ProgressText(ns.QuestLog.Progress(stop)) end

-- The objective's own name is left out when it only repeats the quest's.
local function objectiveText(stop)
    local name = stop.name ~= stop.quest.title and stop.name or ""
    local text = name .. progressText(stop)
    if text == "" then text = stop.name or "" end
    return (OBJ_ICON[stop.otype] or "") .. (text:gsub("^ ", ""))
end

local frame

local function savePosition() C.SavePosition(frame, "tracker") end

-- Saved size: { w = width, h = most height } or nil for the defaults (fit everything).
local function savedSize()
    return QuestRunnerDB.ui.trackerSize
end

local function setResizeBounds(f)
    if f.SetResizeBounds then
        f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif f.SetMinResize then
        f:SetMinResize(MIN_W, MIN_H)
        if f.SetMaxResize then f:SetMaxResize(MAX_W, MAX_H) end
    end
end

-- Sizing from the bottom-right corner needs the top-left corner pinned.
local function anchorTopLeft(f)
    local l, t = f:GetLeft(), f:GetTop()
    if not (l and t) then return end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    savePosition()
end

local function rowOnEnter(self)
    if self.note then
        local n = self.note
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(n.title)
        for _, line in ipairs(n.tip) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        for k, q in ipairs(n.quests or {}) do
            if k > 8 then GameTooltip:AddLine(L["+ %d more"]:format(#n.quests - 8), 0.7, 0.7, 0.7); break end
            GameTooltip:AddLine("- " .. q.title .. (q.reason and ("  " .. C.Colored("muted", q.reason)) or ""), 0.9, 0.9, 0.9)
        end
        if n.click then GameTooltip:AddLine(n.click, 0.5, 1, 0.5)
        elseif n.quests and #n.quests > 0 then GameTooltip:AddLine(L["Click: options for these quests"], 0.5, 1, 0.5) end
        GameTooltip:Show()
        return
    end
    if self.quest then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        C.QuestTooltip(GameTooltip, self.quest, { reason = self.questReason, clickable = true })
        GameTooltip:Show()
        return
    end
    local leg = self.leg
    if not leg then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    C.LegTooltip(GameTooltip, leg, self.index or 1, { clickable = true })
    GameTooltip:Show()
end

local function rowOnClick(self, button)
    if self.note then
        if self.note.action then
            if button ~= "RightButton" then GameTooltip:Hide(); self.note.action() end
            return
        end
        if self.note.quests and #self.note.quests > 0 then ns.Menu.Open(self, ns.Menu.NoteItems(self.note)) end
        return
    end
    if self.quest then
        if button == "RightButton" then
            ns.Menu.Open(self, ns.Menu.QuestItems(self.quest))
        else
            C.OpenQuest(self.quest.questID)
        end
        return
    end
    if not self.leg then return end
    if button == "RightButton" then
        ns.Menu.OpenStop(self, self.leg, self.index or 1)
    elseif self.index and self.index > 1 then
        ns.Route.SetNext(self.leg.stop.key)
    end
end

local rows = C.Pool(function()
    local row = CreateFrame("Button", nil, frame.content)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.text:SetPoint("LEFT")
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.dist = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.dist:SetPoint("RIGHT")
    row:SetScript("OnEnter", ns.Safe(rowOnEnter))
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", ns.Safe(rowOnClick))
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return row
end)

local measureInset = 52
local rowsH = 0 -- height of the rows added so far

-- Adds a line under the last one. kind: "stop" (a heading with room for the distance), "quest"
-- (indented) or "note".
local function addRow(kind, text, r, g, b)
    local row = rows:Get()
    row.leg, row.index, row.point, row.quest, row.questReason, row.note = nil, nil, nil, nil, nil, nil
    row.dist:SetText("")
    row.text:SetFontObject(kind == "stop" and "GameFontNormal" or "GameFontHighlightSmall")
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", kind == "quest" and 14 or 0, 0)
    row.text:SetPoint("RIGHT", kind == "stop" and -measureInset or 0, 0)
    row.text:SetText(text)
    row.text:SetTextColor(r or 1, g or 1, b or 1)
    local h = kind == "stop" and 16 or 13
    row:SetHeight(h)
    row:SetWidth(frame:GetWidth() - 16)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 8, -rowsH)
    row:EnableMouse(kind == "stop")
    rowsH = rowsH + h
    return row
end

local function addNote(note)
    local row = addRow("note", note.text, unpack(note.color or COLOR.muted))
    row.note = note
    row:EnableMouse(true)
end

-- A line about a quest, with its tooltip and menu. reason: why it isn't in the route.
local function addQuestRow(q, text, shade, reason)
    local row = addRow("quest", text, shade, shade, shade)
    if not (q and q.questID) then return end
    row.quest, row.questReason = q, reason
    row:EnableMouse(true)
end

local function distanceText(c)
    local d = ns.Legs.DistanceTo(c)
    return d and ns.Util.Yards(d) or nil
end

-- Distance falls back to time on another continent, where a straight line means nothing.
local function measureText(row)
    local mode = S:Get("trackerMeasure")
    local time = row.leg and ns.Util.Duration(ns.Legs.LegTime(row.leg, row.index or 1)) or ""
    if mode == "time" then return time end
    local dist = distanceText(row.point)
    if mode == "distance" then return dist or time end
    return dist and (time .. "  " .. dist) or time
end

local function noticeText(route)
    local ch = route and route.change
    if not (ch and ch.significant and S:Get("replanNotice")) then return nil end
    local expires = (ch.at or 0) + NOTICE_SECONDS
    if GetTime() >= expires then return nil end
    local what = ch.nextChanged and L["new next stop"]
        or (ch.added > 0 and L["+%s"]:format(ns.Util.Plural(ch.added, "stop")) or L["new order"])
    local stops, time = ns.Util.Plural(#route.legs, "stop"), ns.Util.Duration(ch.newTime or 0)
    if ch.prevTime and ch.newTime and math.abs(ch.prevTime - ch.newTime) >= 30 then
        return L["Route re-planned, %s: %s, ~%s (was %s)"]:format(what, stops, time, ns.Util.Duration(ch.prevTime)), expires
    end
    return L["Route re-planned, %s: %s, ~%s"]:format(what, stops, time), expires
end

local function recentDone()
    local done, recent, now = ns.Run.progress.done, {}, GetTime()
    for i = #done, math.max(1, #done - MAX_DONE + 1), -1 do
        if now - done[i].at >= DONE_SECONDS then break end
        table.insert(recent, 1, done[i])
    end
    return recent, recent[1] and recent[1].at + DONE_SECONDS
end

local function showHeaderTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("QuestRunner")
    local route = ns.Route.current
    if route and #route.legs > 0 then
        GameTooltip:AddLine(L["%s left, about %s"]:format(ns.Util.Plural(#route.legs, "stop"),
            ns.Util.Duration(ns.Legs.RemainingTime())), 0.8, 0.8, 0.8)
        local quests = {}
        for _, leg in ipairs(route.legs) do
            for _, q in ipairs(leg.stop.quests) do if not q.objectives then quests[#quests + 1] = q end end
        end
        local text = C.RewardText(ns.QuestLog.RewardsOf(quests))
        if text ~= "" then GameTooltip:AddLine(L["Rewards ready to collect: %s"]:format(text), 0.8, 0.8, 0.8) end
    end
    local run = C.RunText()
    if run then GameTooltip:AddLine(run, 0.8, 0.8, 0.8, true) end
    GameTooltip:AddLine(L["Click: collapse / expand"], 1, 1, 1)
    GameTooltip:AddLine(L["Right-click: menu (re-plan, objectives, compact, skipped quests)"], 1, 1, 1)
    if not S:Get("trackerLocked") then
        GameTooltip:AddLine(L["Drag: move"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag the bottom-right corner: resize"], 1, 1, 1)
    end
    GameTooltip:Show()
end

local function createHeader(f)
    local header = CreateFrame("Button", nil, f)
    header:SetPoint("TOPLEFT", 6, -4)
    header:SetPoint("TOPRIGHT", -6, -4)
    header:SetHeight(18)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", ns.Safe(function()
        if not S:Get("trackerLocked") then f:StartMoving() end
    end))
    header:SetScript("OnDragStop", ns.Safe(function()
        f:StopMovingOrSizing()
        savePosition()
    end))
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:SetScript("OnClick", ns.Safe(function(self, button)
        if button == "RightButton" then
            ns.Menu.OpenRoute(self)
            return
        end
        QuestRunnerDB.ui.trackerCollapsed = not QuestRunnerDB.ui.trackerCollapsed
        Tracker.Refresh()
    end))
    header:SetScript("OnEnter", ns.Safe(showHeaderTip))
    header:SetScript("OnLeave", GameTooltip_Hide)
    f.title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT")
    local replan = CreateFrame("Button", nil, header)
    replan:SetSize(14, 14)
    replan:SetPoint("RIGHT")
    replan:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
    replan:SetHighlightTexture("Interface\\Buttons\\UI-RefreshButton", "ADD")
    replan:RegisterForClicks("LeftButtonUp")
    replan:SetScript("OnClick", ns.Safe(function() ns.Route.Replan("tracker") end))
    replan:SetScript("OnEnter", ns.Safe(function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(L["Re-plan the route now"])
        GameTooltip:Show()
    end))
    replan:SetScript("OnLeave", GameTooltip_Hide)
    f.replan = replan
    f.count = header:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.count:SetPoint("RIGHT", replan, "LEFT", -4, 0)
    f.header = header
end

local function showModeTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(L["Objectives of open quests: %s"]:format(self.mode.label))
    GameTooltip:AddLine(self.mode.tip, 1, 1, 1, true)
    local zone = ns.Zone.state
    if zone and zone.force and next(zone.force) then
        GameTooltip:AddLine(L["Questing in %s: the quests you took there are routed on every tab, unless they need you somewhere else."]
            :format(zone.name), 1, 0.82, 0, true)
    end
    if S:Get("objectives") ~= self.mode.value then
        GameTooltip:AddLine(L["Click: switch to this and re-plan"], 0.5, 1, 0.5)
    end
    GameTooltip:Show()
end

local function createModeBar(f)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 6, -HEADER_H + 2)
    bar:SetPoint("TOPRIGHT", -6, -HEADER_H + 2)
    bar:SetHeight(MODE_H - 2)
    f.modeBar, f.modeButtons, f.modeH = bar, {}, 0
    for i, mode in ipairs(MODES) do
        local b = CreateFrame("Button", nil, bar)
        b:SetHeight(MODE_H - 2)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        -- Kept inside the button and on one line, so a narrow tracker truncates the label
        -- instead of spilling it over the next button.
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", 2, 0)
        b.text:SetPoint("RIGHT", -2, 0)
        b.text:SetWordWrap(false)
        b.text:SetText(mode.label)
        b.mode = mode
        b:RegisterForClicks("LeftButtonUp")
        b:SetScript("OnClick", ns.Safe(function(self)
            if S:Get("objectives") ~= self.mode.value then S:Set("objectives", self.mode.value) end
            showModeTip(self) -- the mouse is still over it: drop the "Click: switch" hint
        end))
        b:SetScript("OnEnter", ns.Safe(showModeTip))
        b:SetScript("OnLeave", GameTooltip_Hide)
        f.modeButtons[i] = b
    end
end

local function createScroll(f)
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", 0, -HEADER_H)
    scroll:SetPoint("BOTTOMRIGHT", 0, 4)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH, 10)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", ns.Safe(function(self, delta)
        local maxScroll = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        local v = math.max(0, math.min(maxScroll, (self:GetVerticalScroll() or 0) - delta * 26))
        self:SetVerticalScroll(v)
        f.more:SetShown(maxScroll > 0 and v < maxScroll - 1)
    end))
    f.scroll, f.content = scroll, content

    f.more = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.more:SetPoint("BOTTOM", f, "BOTTOM", 0, 3)
    f.more:SetText(L["scroll for more"])
    f.more:Hide()
end

-- Corner grip, like Questie's tracker: drag to resize, right-click to go back to the defaults.
local function createGrip(f)
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel(f:GetFrameLevel() + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnMouseDown", ns.Safe(function(_, button)
        if button ~= "LeftButton" or S:Get("trackerLocked") then return end
        anchorTopLeft(f)
        f.isSizing = true
        f:StartSizing("BOTTOMRIGHT")
    end))
    grip:SetScript("OnMouseUp", ns.Safe(function(_, button)
        if button ~= "LeftButton" or not f.isSizing then return end
        f:StopMovingOrSizing()
        f.isSizing = false
        QuestRunnerDB.ui.trackerSize = { w = math.floor(f:GetWidth() + 0.5), h = math.floor(f:GetHeight() + 0.5) }
        anchorTopLeft(f)
        Tracker.Refresh()
    end))
    grip:SetScript("OnClick", ns.Safe(function()
        QuestRunnerDB.ui.trackerSize = nil
        f:SetWidth(WIDTH)
        Tracker.Refresh()
    end))
    grip:SetScript("OnEnter", ns.Safe(function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Resize"])
        GameTooltip:AddLine(L["Drag: width, and the most height it grows to"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: default size"], 1, 1, 1)
        GameTooltip:Show()
    end))
    grip:SetScript("OnLeave", GameTooltip_Hide)
    f.grip = grip
end

-- Once a second: the distances, and a new layout when something in it changed on its own.
local function tick(self)
    -- The notice or a finished stop expires, or the action line's height changes: lay out again.
    if self.expiresAt and GetTime() >= self.expiresAt then Tracker.Refresh(); return end
    if self.action:IsShown() and C.ActionText(ns.Route.Next()) ~= self.actionText then Tracker.Refresh(); return end
    if not S:Get("trackerDistance") then return end
    for i = 1, rows.used do
        local row = rows[i]
        if row.leg then row.dist:SetText(measureText(row)) end
    end
end

local function create()
    local f = CreateFrame("Frame", "QuestRunnerTracker", UIParent)
    local size = savedSize()
    f:SetSize(size and size.w or WIDTH, 40)
    f:SetResizable(true)
    setResizeBounds(f)
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    if not C.RestorePosition(f, "tracker") then f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -90, -280) end

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 1)

    createHeader(f)
    createModeBar(f)

    f.action = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.action:SetPoint("TOPLEFT", 8, -HEADER_H)
    f.action:SetPoint("TOPRIGHT", -8, -HEADER_H)
    f.action:SetJustifyH("LEFT")
    f.action:SetTextColor(0.6, 1, 0.6)
    f.action:SetWordWrap(true)
    f.actionH = 0

    createScroll(f)
    createGrip(f)
    f:SetScript("OnSizeChanged", ns.Safe(function(self)
        if self.isSizing then Tracker.Refresh() end
    end))
    f:SetScript("OnUpdate", ns.SafeUpdate(tick, 1))
    return f
end

local function shouldShow()
    if not S:On("tracker") then return false end
    local route = ns.Route.current
    if (route and #route.legs > 0) or summary or ns.Route.measuring then return true end
    if ns.Goal.Get() or ns.Zone.Get() then return true end -- the goal lines, with their way to stop
    if S:Get("trackerDone") and not S:Get("trackerCompact") and #recentDone() > 0 then return true end
    -- Ready quests the route had to leave out (or the player skipped) keep the tracker up, so its
    -- notes explaining them stay reachable.
    if route then
        for _, n in ipairs(ns.TrackerNotes.LeftOut(route)) do if n.keepsOpen then return true end end
    end
    return false
end

-- Refresh, piece by piece. view: what the pieces share (see Tracker.Refresh).

local function layoutTitle()
    frame.title:SetText(L["Turn-ins"])
    local count = C.LeftText(true)
    local eta = ns.Legs.RemainingTime()
    if eta > 0 then count = count .. ("  |cffaaaaaa%s|r"):format(L["~%d min"]:format(math.max(1, math.floor(eta / 60 + 0.5)))) end
    frame.count:SetText(count)
end

local function layoutModeBar(shown)
    frame.modeBar:SetShown(shown)
    frame.modeH = shown and MODE_H or 0
    if not shown then return end
    local current = S:Get("objectives")
    local bw = (frame:GetWidth() - 12 - 2 * (#MODES - 1)) / #MODES
    local go = COLOR.go
    for i, b in ipairs(frame.modeButtons) do
        b:SetWidth(bw)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", frame.modeBar, "TOPLEFT", (i - 1) * (bw + 2), 0)
        b.active = b.mode.value == current
        if b.active then
            b.bg:SetColorTexture(go[1], go[2], go[3], 0.25)
            b.text:SetTextColor(unpack(go))
        else
            b.bg:SetColorTexture(1, 1, 1, 0.08)
            b.text:SetTextColor(0.7, 0.7, 0.7)
        end
    end
end

---@param text string? what to do next, or nil to leave the line out
local function layoutAction(text)
    frame.action:ClearAllPoints()
    frame.action:SetPoint("TOPLEFT", 8, -(HEADER_H + frame.modeH))
    frame.action:SetPoint("TOPRIGHT", -8, -(HEADER_H + frame.modeH))
    frame.actionText = text
    local shown = text ~= nil and text ~= ""
    frame.action:SetText(shown and text or "")
    frame.action:SetShown(shown)
    frame.actionH = shown and math.ceil(math.min(frame.action:GetStringHeight() or 14, 30)) + 4 or 0
end

-- Lays out again at t (GetTime), when a line runs out.
local function expiring(t)
    if t and (not frame.expiresAt or t < frame.expiresAt) then frame.expiresAt = t end
end

local function addFinished(view)
    local recent, ends = recentDone()
    expiring(ends)
    for _, d in ipairs(recent) do
        local under = d.quests
        local label = d.name
        if d.objective or #d.quests == 1 then
            local title = d.quests[1]
            local other = title and d.name ~= title
            label = title or d.name
            if other and not view.showQuests then label = label .. " - " .. d.name end
            under = other and { d.name } or {}
        end
        addRow("stop", CHECK .. label, 0.5, 0.5, 0.5)
        if view.showQuests then
            for _, text in ipairs(under) do addRow("quest", text, 0.45, 0.45, 0.45) end
        end
    end
end

local function stopLabel(st, view)
    local single, pick = C.SingleTurnIn(st), C.SinglePickup(st)
    local quest = st.kind == "objective" and st.quest or single
    local label = quest and quest.title or st.name
    if pick then label = C.PICKUP_ICON .. pick.title end
    if st.kind == "entrance" then label = L["Entrance: %s"]:format(st.name) end
    if view.showQuests then return label end
    -- Without quest lines the rest goes on the stop's own.
    if st.kind == "objective" then
        if st.name ~= quest.title or progressText(st) ~= "" then return label .. " - " .. objectiveText(st) end
    elseif quest then
        if st.name ~= quest.title then return label .. " - " .. st.name end
    elseif pick then
        return label .. " - " .. st.name
    end
    return label
end

local function stopColor(st, i)
    if i == 1 then return COLOR.go end
    if st.pickups and not C.SingleTurnIn(st) then return COLOR.goal end
    return st.kind == "objective" and COLOR.objective or COLOR.turnin
end

local RIDE_TEXT = { flight = L["Fly %s to %s"], boat = L["Boat: %s to %s"], zeppelin = L["Zeppelin: %s to %s"],
    tram = L["Tram: %s to %s"], portal = L["Portal: %s to %s"] }
local LONG_WALK = 500 -- yd: a walk to a flight point or dock this long gets its own travel row
local function place(node) return ns.Flights.ShortName(node.name) end

-- The walk to the stop itself needs no row: the stop's own line says where it is.
local function hasRow(step)
    if step.kind ~= "walk" then return true end
    if not step.to.name or not (step.to.kind == "flight" or step.to.kind == "dock") then return false end
    local dx, dy = step.to.x - step.from.x, step.to.y - step.from.y
    return dx * dx + dy * dy >= LONG_WALK * LONG_WALK
end

-- Travel rows share the flight colour and an icon per kind. With more than one they are
-- lettered, so the order reads as steps rather than as alternatives.
local function addTravel(leg, i)
    local landing = (i == 1) and ns.Flights.InFlightTo() or nil
    if landing then
        addRow("quest", C.TRAVEL_ICON.flight .. L["Flying to %s"]:format(place(landing)), unpack(COLOR.flight))
        return
    end
    local steps = leg.steps or {}
    local count = leg.viaHearth and 1 or 0
    for _, step in ipairs(steps) do
        if hasRow(step) then count = count + 1 end
    end
    local n = 0
    local function letter()
        n = n + 1
        return count > 1 and (string.char(96 + n) .. ". ") or ""
    end
    if leg.viaHearth then
        addRow("quest", letter() .. C.TRAVEL_ICON.hearth .. C.HearthText(), unpack(COLOR.hearth))
    end
    for _, step in ipairs(steps) do
        local k = step.kind
        if hasRow(step) then
            local text = k == "walk" and L["Walk to %s"]:format(place(step.to))
                or C.TRAVEL_ICON[k] .. RIDE_TEXT[k]:format(place(step.from), place(step.to))
            addRow("quest", letter() .. text, unpack(COLOR.flight))
            if step.via then addRow("quest", L["Stay aboard at %s."]:format(place(step.via)), unpack(COLOR.flight)) end
        end
    end
end

local function addStopQuests(leg)
    local st = leg.stop
    if st.kind == "objective" then
        local where = C.ZoneName(leg.cand)
        addQuestRow(st.quest, objectiveText(st) .. (where and ("  " .. C.Colored("muted", where)) or ""), 0.85)
    end
    for _, q in ipairs(st.quests) do addQuestRow(q, C.QuestLine(st, q, WHEN_DONE), 0.85) end
    if C.SinglePickup(st) then
        addRow("quest", st.name, 0.85, 0.85, 0.85)
    else
        for _, q in ipairs(st.pickups or {}) do addRow("quest", C.PickupLine(q), unpack(COLOR.goal)) end
    end
end

local function addStops(view)
    local legs = view.legs
    local most = S:Get("trackerMaxStops")
    if view.compact then most = math.min(COMPACT_STOPS, most) end
    for i, leg in ipairs(legs) do
        if i > most then
            addRow("note", L["+ %s more"]:format(ns.Util.Plural(#legs - most, "stop")), 0.7, 0.7, 0.7)
            break
        end
        local row = addRow("stop", ("%d. %s%s"):format(i, leg.viaHearth and HEARTH_TAG or "", stopLabel(leg.stop, view)),
            unpack(stopColor(leg.stop, i)))
        row.leg, row.index = leg, i
        row.point = leg.cand
        if i == 1 then row.point = ns.Legs.NavPoint(leg) end -- nil before a hearth: the time is shown
        if S:Get("trackerDistance") then row.dist:SetText(measureText(row)) end
        addTravel(leg, i)
        if view.showQuests then addStopQuests(leg) end
    end
end

-- An empty route: whether that means done, and the finished run's totals.
local function addEmpty(route, notes)
    local far, leftOver = false, false
    for _, n in ipairs(notes) do
        if n.far then far = true elseif n.keepsOpen then leftOver = true end
    end
    if ns.Route.measuring then
        addRow("note", L["Measuring the way to your next stop..."], 0.8, 0.8, 0.8)
        return
    elseif far then
        addRow("note", leftOver and L["No open quest is close enough for Along the way; see below."]
            or L["Nothing to turn in, and no open quest is close enough for Along the way; see below."], unpack(COLOR.turnin))
    elseif route and #route.elsewhere > 0 then
        addRow("note", L["No stops in %s; see below."]:format(route.onlyZone), 0.8, 0.8, 0.8)
    elseif leftOver then
        addRow("note", L["Nothing left the route can take you to; see below."], 0.8, 0.8, 0.8)
    else
        addRow("note", L["All quests turned in."], unpack(COLOR.go))
    end
    if summary then addRow("quest", C.SummaryText(summary), 0.8, 0.8, 0.8) end
end

local function addObjectivesLeft(list)
    addRow("note", L["Objectives not in route:"], 0.8, 0.8, 0.8)
    for k, l in ipairs(list) do
        if k > MAX_LEFT then
            addRow("quest", L["+ %d more (/qr debug)"]:format(#list - MAX_LEFT), 0.55, 0.55, 0.55)
            break
        end
        local text = l.text == l.quest.title and l.text or (l.quest.title .. " - " .. l.text)
        addQuestRow(l.quest, text .. " " .. C.Colored("muted", l.reason), 0.7, l.reason)
    end
end

local function addRows(view)
    local route = view.route
    local goal, zone = ns.TrackerNotes.Goal(), ns.TrackerNotes.Zone()
    if goal then addNote(goal) end
    if zone then addNote(zone) end
    local notice, noticeEnds = noticeText(route)
    if notice then
        addRow("note", notice, unpack(COLOR.flight))
        expiring(noticeEnds)
    end
    if route and route.guess then
        addRow("note", L["Still measuring the way: this may change."], 0.8, 0.8, 0.8)
    end
    if S:Get("trackerDone") and not view.compact then addFinished(view) end
    addStops(view)

    local notes = route and ns.TrackerNotes.LeftOut(route) or {}
    if #view.legs == 0 then addEmpty(route, notes) end
    if route and not view.compact and S:Get("objectiveFooter") and route.mode ~= "off" and route.objLeft and #route.objLeft > 0 then
        addObjectivesLeft(route.objLeft)
    end
    for _, n in ipairs(notes) do
        -- Compact keeps only the notes that ask the player to do something.
        if n.urgent or not view.compact then addNote(n) end
    end
end

-- Width from the saved size; height fits the rows, up to the saved most height.
local function fitSize(collapsed)
    local size = savedSize()
    if not frame.isSizing then frame:SetWidth(size and size.w or WIDTH) end
    local contentH = rowsH + 4
    frame.content:SetSize(frame:GetWidth(), contentH)
    local top = HEADER_H + frame.modeH + frame.actionH
    frame.scroll:SetPoint("TOPLEFT", 0, -top)
    local fullH = top + contentH + 4
    local h = fullH
    if size and size.h and not collapsed then h = math.max(MIN_H, math.min(fullH, size.h)) end
    if collapsed then h = HEADER_H + 2 end
    if not frame.isSizing then frame:SetHeight(h) end
    local frameH = frame.isSizing and frame:GetHeight() or h
    local clipped = not collapsed and fullH > frameH + 0.5
    local pad = clipped and 15 or 4 -- room for the "scroll for more" hint
    frame.scroll:SetPoint("BOTTOMRIGHT", 0, pad)
    local visible = frameH - top - pad
    local maxScroll = math.max(0, contentH - visible)
    local cur = math.min(frame.scroll:GetVerticalScroll() or 0, maxScroll)
    frame.scroll:SetVerticalScroll(cur)
    frame.more:SetShown(clipped and cur < maxScroll - 1)
    frame.grip:SetShown(not collapsed and not S:Get("trackerLocked"))
end

function Tracker.Refresh()
    if not shouldShow() then
        if frame then frame:Hide() end
        return
    end
    frame = frame or create()
    rows:Clear()
    rowsH = 0
    frame.expiresAt = nil
    frame:SetScale(S:Get("trackerScale"))
    frame.bg:SetAlpha(S:Get("trackerBackground"))
    measureInset = S:Get("trackerMeasure") == "both" and 100 or 52

    local route = ns.Route.current
    local collapsed = QuestRunnerDB.ui.trackerCollapsed
    local compact = S:Get("trackerCompact")
    local view = { route = route, legs = route and route.legs or {}, compact = compact,
        showQuests = S:Get("trackerQuests") and not compact }
    layoutTitle()
    layoutModeBar(S:Get("trackerModeBar") and not collapsed)
    layoutAction(#view.legs > 0 and S:Get("trackerAction") and not collapsed and C.ActionText(view.legs[1]) or nil)
    if not collapsed then addRows(view) end
    fitSize(collapsed)
    frame:Show()
end

function Tracker.Toggle()
    local on = not S:Get("tracker")
    S:Set("tracker", on)
    if not on then
        ns.Print(L["tracker hidden."])
    elseif shouldShow() then
        ns.Print(L["tracker shown."])
    else
        -- On, but nothing to list: say so instead of "shown" with nothing on screen.
        ns.Print(L["tracker on. It appears once there is something to route; /qr debug says why there isn't."])
    end
end

ns.On("ROUTE_UPDATED", function(route)
    if route and #route.legs > 0 then summary = nil end
    Tracker.Refresh()
end)
ns.On("GOAL_CHANGED", Tracker.Refresh)
ns.On("FLIGHT_STARTED", Tracker.Refresh)
ns.On("FLIGHT_LANDED", Tracker.Refresh)
ns.On("PROGRESS_UPDATED", Tracker.Refresh)
ns.On("SETTING_CHANGED", Tracker.Refresh)
ns.On("LOGIN", Tracker.Refresh)
ns.On("ROUTE_COMPLETE", function(sm)
    summary = sm
    Tracker.Refresh()
end)
