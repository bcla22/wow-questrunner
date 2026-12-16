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
local FLY = "|TInterface\\TaxiFrame\\UI-Taxi-Icon-Green:12:12:0:0|t "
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
}
local OBJ_COLOR = { 1, 0.62, 0.25 }
local HEARTH_TAG = "|cff66ccff" .. L["[H]"] .. "|r "
local WHEN_DONE = "  |cff999999" .. L["(when done)"] .. "|r"
local NOTE_COLOR = { 0.6, 0.6, 0.6 }
local GO_COLOR = { 0.3, 1, 0.3 }
local MODE_H = 16          -- height of the objectives switch under the title
-- The objectives switch: one button per value of the `objectives` setting.
local MODES = {
    { value = "off", label = L["Turn-ins"], tip = L["Only quests ready to turn in."] },
    { value = "along", label = L["Along the way"], tip = L["Turn-ins, plus open quests' objectives when they cost little extra travel."] },
    { value = "all", label = L["All"], tip = L["Every open quest's objectives and turn-in."] },
}

local function C() return ns.UICommon end
local function zoneName(c) return C().ZoneName(c) end
local summary -- the last finished run, shown until the next route starts

local function progressText(stop)
    local now = ns.QuestLog.ObjectiveNow(stop.quest.questID, stop.objIndex)
    if now and now.need and now.need > 1 then return (" %d/%d"):format(now.have or 0, now.need) end
    return ""
end

-- The objective's own name is left out when it only repeats the quest's.
local function objectiveText(stop)
    local name = stop.name ~= stop.quest.title and stop.name or ""
    local text = name .. progressText(stop)
    if text == "" then text = stop.name or "" end
    return (OBJ_ICON[stop.otype] or "") .. (text:gsub("^ ", ""))
end

local frame
local rows, used = {}, 0

local function S() return ns.Settings end

local function savePosition(self)
    local point, _, relPoint, x, y = self:GetPoint(1)
    QuestRunnerDB.ui.tracker = { point, relPoint, x, y }
end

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
    savePosition(f)
end

local function rowOnEnter(self)
    if self.note then
        local n = self.note
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(n.title)
        for _, line in ipairs(n.tip) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        for k, q in ipairs(n.quests or {}) do
            if k > 8 then GameTooltip:AddLine(L["+ %d more"]:format(#n.quests - 8), 0.7, 0.7, 0.7); break end
            GameTooltip:AddLine("- " .. q.title .. (q.reason and ("  |cff999999" .. q.reason .. "|r") or ""), 0.9, 0.9, 0.9)
        end
        if n.click then GameTooltip:AddLine(n.click, 0.5, 1, 0.5)
        elseif n.quests and #n.quests > 0 then GameTooltip:AddLine(L["Click: options for these quests"], 0.5, 1, 0.5) end
        GameTooltip:Show()
        return
    end
    if self.quest then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        C().QuestTooltip(GameTooltip, self.quest, { reason = self.questReason, clickable = true })
        GameTooltip:Show()
        return
    end
    local leg = self.leg
    if not leg then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    C().LegTooltip(GameTooltip, leg, self.index or 1, { clickable = true })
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
            C().OpenQuest(self.quest.questID)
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

local function acquireRow()
    used = used + 1
    local row = rows[used]
    if not row then
        row = CreateFrame("Button", nil, frame.content)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.text:SetPoint("LEFT")
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.dist = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.dist:SetPoint("RIGHT")
        row:SetScript("OnEnter", rowOnEnter)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row:SetScript("OnClick", rowOnClick)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        rows[used] = row
    end
    row.leg, row.index, row.point, row.quest, row.questReason, row.note = nil, nil, nil, nil, nil, nil
    row.dist:SetText("")
    row:Show()
    return row
end

local measureInset = 52

local function addRow(y, kind, text, r, g, b)
    local row = acquireRow()
    local font = kind == "stop" and "GameFontNormal" or "GameFontHighlightSmall"
    row.text:SetFontObject(font)
    local indent = kind == "quest" and 14 or 0
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", indent, 0)
    row.text:SetPoint("RIGHT", kind == "stop" and -measureInset or 0, 0)
    row.text:SetText(text)
    row.text:SetTextColor(r or 1, g or 1, b or 1)
    local h = kind == "stop" and 16 or 13
    row:SetHeight(h)
    row:SetWidth(frame:GetWidth() - 16)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 8, y + HEADER_H)
    row:EnableMouse(kind == "stop")
    return row, y - h
end

local function distanceText(c)
    local d = C().DistanceTo(c)
    return d and ns.Util.Yards(d) or nil
end

-- Distance falls back to time on another continent, where a straight line means nothing.
local function measureText(row)
    local mode = S():Get("trackerMeasure")
    local time = row.leg and ns.Util.Duration(ns.Route.LegTime(row.leg, row.index or 1)) or ""
    if mode == "time" then return time end
    local dist = distanceText(row.point)
    if mode == "distance" then return dist or time end
    return dist and (time .. "  " .. dist) or time
end

local function noticeText(route)
    local ch = route and route.change
    if not (ch and ch.significant and S():Get("replanNotice")) then return nil end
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
    local done, recent, now = ns.Route.progress.done, {}, GetTime()
    for i = #done, math.max(1, #done - MAX_DONE + 1), -1 do
        if now - done[i].at >= DONE_SECONDS then break end
        table.insert(recent, 1, done[i])
    end
    return recent, recent[1] and recent[1].at + DONE_SECONDS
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
    local pos = QuestRunnerDB.ui.tracker
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -90, -280) end

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 1)

    local header = CreateFrame("Button", nil, f)
    header:SetPoint("TOPLEFT", 6, -4)
    header:SetPoint("TOPRIGHT", -6, -4)
    header:SetHeight(18)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        if not S():Get("trackerLocked") then f:StartMoving() end
    end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        savePosition(f)
    end)
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ns.Menu.OpenRoute(self)
            return
        end
        QuestRunnerDB.ui.trackerCollapsed = not QuestRunnerDB.ui.trackerCollapsed
        Tracker.Refresh()
    end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("QuestRunner")
        local route = ns.Route.current
        if route and #route.legs > 0 then
            GameTooltip:AddLine(L["%s left, about %s"]:format(ns.Util.Plural(#route.legs, "stop"),
                ns.Util.Duration(ns.Route.RemainingTime())), 0.8, 0.8, 0.8)
            local quests = {}
            for _, leg in ipairs(route.legs) do
                for _, q in ipairs(leg.stop.quests) do if not q.objectives then quests[#quests + 1] = q end end
            end
            local text = C().RewardText(ns.QuestLog.RewardsOf(quests))
            if text ~= "" then GameTooltip:AddLine(L["Rewards ready to collect: %s"]:format(text), 0.8, 0.8, 0.8) end
        end
        local run = C().RunText()
        if run then GameTooltip:AddLine(run, 0.8, 0.8, 0.8, true) end
        GameTooltip:AddLine(L["Click: collapse / expand"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: menu (re-plan, objectives, compact, skipped quests)"], 1, 1, 1)
        if not S():Get("trackerLocked") then
            GameTooltip:AddLine(L["Drag: move"], 1, 1, 1)
            GameTooltip:AddLine(L["Drag the bottom-right corner: resize"], 1, 1, 1)
        end
        GameTooltip:Show()
    end)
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

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 6, -HEADER_H + 2)
    bar:SetPoint("TOPRIGHT", -6, -HEADER_H + 2)
    bar:SetHeight(MODE_H - 2)
    f.modeBar, f.modeButtons, f.modeH = bar, {}, 0
    local function showModeTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(L["Objectives of open quests: %s"]:format(self.mode.label))
        GameTooltip:AddLine(self.mode.tip, 1, 1, 1, true)
        if S():Get("objectives") ~= self.mode.value then
            GameTooltip:AddLine(L["Click: switch to this and re-plan"], 0.5, 1, 0.5)
        end
        GameTooltip:Show()
    end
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
            if S():Get("objectives") ~= self.mode.value then S():Set("objectives", self.mode.value) end
            showModeTip(self) -- the mouse is still over it: drop the "Click: switch" hint
        end))
        b:SetScript("OnEnter", ns.Safe(showModeTip))
        b:SetScript("OnLeave", GameTooltip_Hide)
        f.modeButtons[i] = b
    end

    f.action = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.action:SetPoint("TOPLEFT", 8, -HEADER_H)
    f.action:SetPoint("TOPRIGHT", -8, -HEADER_H)
    f.action:SetJustifyH("LEFT")
    f.action:SetTextColor(0.6, 1, 0.6)
    f.action:SetWordWrap(true)
    f.actionH = 0

    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", 0, -HEADER_H)
    scroll:SetPoint("BOTTOMRIGHT", 0, 4)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH, 10)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        local v = math.max(0, math.min(maxScroll, (self:GetVerticalScroll() or 0) - delta * 26))
        self:SetVerticalScroll(v)
        f.more:SetShown(maxScroll > 0 and v < maxScroll - 1)
    end)
    f.scroll, f.content = scroll, content

    f.more = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.more:SetPoint("BOTTOM", f, "BOTTOM", 0, 3)
    f.more:SetText(L["scroll for more"])
    f.more:Hide()

    -- Corner grip, like Questie's tracker: drag to resize, right-click to go back to the defaults.
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel(f:GetFrameLevel() + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or S():Get("trackerLocked") then return end
        anchorTopLeft(f)
        f.isSizing = true
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" or not f.isSizing then return end
        f:StopMovingOrSizing()
        f.isSizing = false
        QuestRunnerDB.ui.trackerSize = { w = math.floor(f:GetWidth() + 0.5), h = math.floor(f:GetHeight() + 0.5) }
        anchorTopLeft(f)
        Tracker.Refresh()
    end)
    grip:SetScript("OnClick", function()
        QuestRunnerDB.ui.trackerSize = nil
        f:SetWidth(WIDTH)
        Tracker.Refresh()
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Resize"])
        GameTooltip:AddLine(L["Drag: width, and the most height it grows to"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: default size"], 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", GameTooltip_Hide)
    f.grip = grip
    f:SetScript("OnSizeChanged", function(self)
        if self.isSizing then Tracker.Refresh() end
    end)

    local elapsed = 0
    f:SetScript("OnUpdate", ns.SafeUpdate(function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 1 then return end
        elapsed = 0
        -- The notice or a finished stop expires, or the action line's height changes: lay out again.
        if self.expiresAt and GetTime() >= self.expiresAt then Tracker.Refresh(); return end
        if self.action:IsShown() then
            local text = C().ActionText(ns.Route.Next())
            if text ~= self.actionText then Tracker.Refresh(); return end
        end
        if not S():Get("trackerDistance") then return end
        for i = 1, used do
            local row = rows[i]
            if row.leg then row.dist:SetText(measureText(row)) end
        end
    end))
    return f
end

local function shouldShow()
    local s = S()
    if not s:On("tracker") then return false end
    local route = ns.Route.current
    if (route and #route.legs > 0) or summary then return true end
    if ns.Goal.Get() or ns.Zone.Get() then return true end -- the goal lines, with their way to stop
    if s:Get("trackerDone") and not s:Get("trackerCompact") and #recentDone() > 0 then return true end
    -- Ready quests the route had to leave out (or the player skipped) keep the tracker up, so its
    -- notes explaining them stay reachable.
    if route then
        for _, n in ipairs(Tracker.Notes(route)) do if n.keepsOpen then return true end end
    end
    return false
end

function Tracker.Refresh()
    if not shouldShow() then
        if frame then frame:Hide() end
        return
    end
    frame = frame or create()
    local s = S()
    for i = 1, used do rows[i]:Hide() end
    used = 0

    frame:SetScale(s:Get("trackerScale"))
    frame.bg:SetAlpha(s:Get("trackerBackground"))

    local route = ns.Route.current
    local legs = route and route.legs or {}
    local compact = s:Get("trackerCompact")
    measureInset = s:Get("trackerMeasure") == "both" and 100 or 52
    frame.title:SetText(L["Turn-ins"])
    local count = C().LeftText(true)
    local eta = ns.Route.RemainingTime()
    if eta > 0 then count = count .. ("  |cffaaaaaa%s|r"):format(L["~%d min"]:format(math.max(1, math.floor(eta / 60 + 0.5)))) end
    frame.count:SetText(count)

    local collapsedNow = QuestRunnerDB.ui.trackerCollapsed

    local showBar = s:Get("trackerModeBar") and not collapsedNow
    frame.modeBar:SetShown(showBar)
    frame.modeH = showBar and MODE_H or 0
    if showBar then
        local current = s:Get("objectives")
        local bw = (frame:GetWidth() - 12 - 2 * (#MODES - 1)) / #MODES
        for i, b in ipairs(frame.modeButtons) do
            b:SetWidth(bw)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", frame.modeBar, "TOPLEFT", (i - 1) * (bw + 2), 0)
            local active = b.mode.value == current
            b.active = active
            if active then
                b.bg:SetColorTexture(0.3, 1, 0.3, 0.25)
                b.text:SetTextColor(0.3, 1, 0.3)
            else
                b.bg:SetColorTexture(1, 1, 1, 0.08)
                b.text:SetTextColor(0.7, 0.7, 0.7)
            end
        end
    end
    frame.action:ClearAllPoints()
    frame.action:SetPoint("TOPLEFT", 8, -(HEADER_H + frame.modeH))
    frame.action:SetPoint("TOPRIGHT", -8, -(HEADER_H + frame.modeH))

    local actionText = (#legs > 0 and s:Get("trackerAction") and not collapsedNow) and C().ActionText(legs[1]) or nil
    frame.actionText = actionText
    if actionText and actionText ~= "" then
        frame.action:SetText(actionText)
        frame.action:Show()
        frame.actionH = math.ceil(math.min(frame.action:GetStringHeight() or 14, 30)) + 4
    else
        frame.action:SetText("")
        frame.action:Hide()
        frame.actionH = 0
    end

    local y = -24
    frame.expiresAt = nil
    local function expiring(t)
        if t and (not frame.expiresAt or t < frame.expiresAt) then frame.expiresAt = t end
    end
    if not collapsedNow then
        local showQuests = s:Get("trackerQuests") and not compact
        local showRewards = s:Get("trackerRewards")

        local goalNotes = {}
        goalNotes[#goalNotes + 1] = Tracker.GoalNote()
        goalNotes[#goalNotes + 1] = Tracker.ZoneNote()
        for _, goalNote in ipairs(goalNotes) do
            local nrow
            local c = goalNote.color
            nrow, y = addRow(y, "note", goalNote.text, c[1], c[2], c[3])
            nrow.note = goalNote
            nrow:EnableMouse(true)
        end

        local notice, noticeEnds = noticeText(route)
        if notice then
            local _
            _, y = addRow(y, "note", notice, 0.45, 0.8, 1)
            expiring(noticeEnds)
        end

        if s:Get("trackerDone") and not compact then
            local recent, doneEnds = recentDone()
            expiring(doneEnds)
            for _, d in ipairs(recent) do
                local _
                if d.objective or #d.quests == 1 then
                    local title = d.quests[1]
                    local other = title and d.name ~= title
                    local label = title or d.name
                    if other and not showQuests then label = label .. " - " .. d.name end
                    _, y = addRow(y, "stop", CHECK .. label, 0.5, 0.5, 0.5)
                    if showQuests and other then
                        _, y = addRow(y, "quest", d.name, 0.45, 0.45, 0.45)
                    end
                else
                    _, y = addRow(y, "stop", CHECK .. d.name, 0.5, 0.5, 0.5)
                    if showQuests then
                        for _, title in ipairs(d.quests) do
                            _, y = addRow(y, "quest", title, 0.45, 0.45, 0.45)
                        end
                    end
                end
            end
        end

        local maxStops = compact and math.min(COMPACT_STOPS, s:Get("trackerMaxStops")) or s:Get("trackerMaxStops")
        for i, leg in ipairs(legs) do
            if i > maxStops then
                local _
                _, y = addRow(y, "note", L["+ %s more"]:format(ns.Util.Plural(#legs - maxStops, "stop")), 0.7, 0.7, 0.7)
                break
            end
            local tag = leg.viaHearth and HEARTH_TAG or ""
            local st = leg.stop
            local isObj = st.kind == "objective"
            local r, g, b = 1, 0.82, 0
            if isObj then r, g, b = OBJ_COLOR[1], OBJ_COLOR[2], OBJ_COLOR[3] end
            if i == 1 then r, g, b = 0.3, 1, 0.3 end
            local single = C().SingleTurnIn(st)
            local pick = C().SinglePickup(st)
            local quest = isObj and st.quest or single
            local label = quest and quest.title or st.name
            if pick then label = C().PICKUP_ICON .. pick.title end
            if st.kind == "entrance" then label = L["Entrance: %s"]:format(st.name) end
            if st.pickups and i ~= 1 and not single then
                local G = C().GOAL_COLOR
                r, g, b = G[1], G[2], G[3]
            end
            if quest and not showQuests then
                if isObj and (st.name ~= quest.title or progressText(st) ~= "") then
                    label = label .. " - " .. objectiveText(st)
                elseif single and st.name ~= quest.title then
                    label = label .. " - " .. st.name
                end
            elseif pick and not showQuests then
                label = label .. " - " .. st.name
            end
            local row
            row, y = addRow(y, "stop", ("%d. %s%s"):format(i, tag, label), r, g, b)
            row.leg, row.index = leg, i
            row.point = (i == 1) and ns.Route.NavPoint(leg) or leg.cand
            if s:Get("trackerDistance") then row.dist:SetText(measureText(row)) end
            local landing = (i == 1) and ns.Flights.InFlightTo() or nil
            if landing then
                local _
                _, y = addRow(y, "quest", FLY .. L["Flying to %s"]:format(landing.name), 0.45, 0.8, 1)
            elseif leg.steps then
                for _, step in ipairs(leg.steps) do
                    local _
                    if step.kind == "flight" then
                        _, y = addRow(y, "quest", FLY .. L["Fly %s to %s"]:format(step.from.name, step.to.name), 0.45, 0.8, 1)
                    elseif step.kind ~= "walk" then
                        _, y = addRow(y, "quest", (step.kind == "zeppelin" and L["Zeppelin: %s to %s"] or L["Boat: %s to %s"]):format(
                            step.from.name, step.to.name), 0.92, 0.92, 0.92)
                    end
                end
            end
            if showQuests then
                if isObj then
                    local where = zoneName(leg.cand)
                    local qrow
                    qrow, y = addRow(y, "quest", objectiveText(st) .. (where and ("  |cff999999" .. where .. "|r") or ""), 0.85, 0.85, 0.85)
                    Tracker.QuestRow(qrow, st.quest)
                end
                for _, q in ipairs(st.quests) do
                    local suffix = q.objectives and WHEN_DONE or ""
                    if showRewards and not q.objectives then
                        local reward = C().RewardText(ns.QuestLog.Rewards(q.questID))
                        if reward ~= "" then suffix = "  " .. reward end
                    end
                    local qrow
                    qrow, y = addRow(y, "quest", (single and st.name or q.title) .. suffix, 0.85, 0.85, 0.85)
                    Tracker.QuestRow(qrow, q)
                end
                if pick then
                    local _
                    _, y = addRow(y, "quest", st.name, 0.85, 0.85, 0.85)
                else
                    local G = C().GOAL_COLOR
                    for _, q in ipairs(st.pickups or {}) do
                        local _
                        _, y = addRow(y, "quest", C().PickupLine(q), G[1], G[2], G[3])
                    end
                end
            end
        end

        local notes = route and Tracker.Notes(route) or {}
        if #legs == 0 then
            local _
            local far, leftOver, elsewhere = false, false, false
            for _, n in ipairs(notes) do
                if n.far then far = true elseif n.elsewhere then elsewhere = true elseif n.keepsOpen then leftOver = true end
            end
            if far then
                _, y = addRow(y, "note", ((leftOver or elsewhere) and L["No open quest is close enough for Along the way; see below."]
                    or L["Nothing to turn in, and no open quest is close enough for Along the way; see below."]), 1, 0.82, 0)
            elseif elsewhere then
                _, y = addRow(y, "note", L["No stops in %s; see below."]:format(route.onlyZone), 0.8, 0.8, 0.8)
            elseif leftOver then
                _, y = addRow(y, "note", L["Nothing left the route can take you to; see below."], 0.8, 0.8, 0.8)
            else
                _, y = addRow(y, "note", L["All quests turned in."], 0.3, 1, 0.3)
            end
            if summary then
                _, y = addRow(y, "quest", C().SummaryText(summary), 0.8, 0.8, 0.8)
            end
        end
        if route and not compact and s:Get("objectiveFooter") and route.mode ~= "off" and route.objLeft and #route.objLeft > 0 then
            local _
            _, y = addRow(y, "note", L["Objectives not in route:"], 0.8, 0.8, 0.8)
            for k, l in ipairs(route.objLeft) do
                if k > MAX_LEFT then
                    _, y = addRow(y, "quest", L["+ %d more (/qr debug)"]:format(#route.objLeft - MAX_LEFT), 0.55, 0.55, 0.55)
                    break
                end
                local text = l.text == l.quest.title and l.text or (l.quest.title .. " - " .. l.text)
                local qrow
                qrow, y = addRow(y, "quest", ("%s |cff999999%s|r"):format(text, l.reason), 0.7, 0.7, 0.7)
                Tracker.QuestRow(qrow, l.quest, l.reason)
            end
        end
        if route then
            if compact then
                -- Compact keeps only the notes that ask the player to do something.
                local keep = {}
                for _, n in ipairs(notes) do if n.urgent then keep[#keep + 1] = n end end
                notes = keep
            end
            for _, n in ipairs(notes) do
                local nrow
                local c = n.color or NOTE_COLOR
                nrow, y = addRow(y, "note", n.text, c[1], c[2], c[3])
                nrow.note = n
                nrow:EnableMouse(true)
            end
        end
    end
    -- Width from the saved size; height fits the rows, up to the saved most height.
    local size = savedSize()
    if not frame.isSizing then frame:SetWidth(size and size.w or WIDTH) end
    local contentH = math.max(1, -y - HEADER_H + 4)
    frame.content:SetSize(frame:GetWidth(), contentH)
    local collapsed = QuestRunnerDB.ui.trackerCollapsed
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
    frame.grip:SetShown(not collapsed and not s:Get("trackerLocked"))
    frame:Show()
end

function Tracker.QuestRow(row, q, reason)
    if not (q and q.questID) then return end
    row.quest, row.questReason = q, reason
    row:EnableMouse(true)
end

-- What each kind of "left out" quest means, and what the player can do about it.
local function routeAll() S():Set("objectives", "all") end
local function allZones() S():Set("currentZoneOnly", false) end

local SKIP_ADVICE = { -- by Stops' reason code
    continent = L["Turn on \"Include finishers on other continents\" (/qr config route) to route these."],
    dungeon = L["Turn on \"Include finishers inside dungeons\" (/qr config route) to route to the entrance."],
    nolocation = L["The data names the NPC but not where it stands; turn these in yourself."],
}

---@return table[] { text, title, tip = {lines}, quests = {}, all = menu item?, urgent = bool,
---  keepsOpen = bool (keeps the tracker up on an empty route), action = fn? and click = hint? (a
---  left click runs action instead of opening the menu), color = {r, g, b}?, far = bool,
---  elsewhere = bool }
function Tracker.Notes(route)
    local U = ns.Util
    local notes = {}
    -- Offer All, so the tracker doesn't just vanish (`trackerStayOpen`).
    if route.mode == "along" and #route.legs == 0 and S():Get("trackerStayOpen") then
        local far = {}
        for _, l in ipairs(route.objLeft or {}) do
            if l.tooFar then far[#far + 1] = { questID = l.quest.questID, title = l.quest.title, reason = l.reason } end
        end
        if #far > 0 then
            notes[#notes + 1] = {
                text = L["Click to route %s anyway (All)"]:format(U.Plural(#far, "quest")),
                title = L["Too far for Along the way"],
                tip = {
                    L["Along the way only adds a quest's objectives when they cost at most %d extra minutes of travel. With nothing to turn in, the route starts where you stand, so every quest further than that is left out."]:format(S():Get("objectiveDetour")),
                    L["Click to switch to All, which routes every open quest. Switch back with the buttons under the title once you have quests to turn in, or allow a longer detour with /qr config route."],
                },
                quests = far, keepsOpen = true, urgent = true, far = true, color = GO_COLOR,
                click = L["Click: route them all"], action = routeAll,
            }
        end
    end
    if route.onlyZone and #route.elsewhere > 0 then
        notes[#notes + 1] = {
            text = L["%s with stops in other zones (click for all zones)"]:format(U.Plural(#route.elsewhere, "quest")),
            title = L["Only stops in %s"]:format(route.onlyZone),
            tip = { L["The route keeps to the zone you're in, and follows you when you go to another. These quests have an objective or turn-in elsewhere:"] },
            quests = route.elsewhere, keepsOpen = true, elsewhere = true, urgent = #route.legs == 0,
            click = L["Click: route stops in every zone"], action = allZones,
        }
    end
    if #route.unknown > 0 then
        notes[#notes + 1] = {
            text = L["%s with no known turn-in NPC (hover)"]:format(U.Plural(#route.unknown, "ready quest")),
            title = L["Not in QuestRunner's quest data"],
            tip = {
                L["QuestRunner's quest data (built from Questie's) doesn't say who takes these quests, so they can't be routed."],
                L["Turn them in yourself: hover a quest in the menu or open it in the quest log; its text usually names the NPC and the place."],
                L["If you think the data is wrong, /qr debug prints the quest IDs to report."],
            },
            quests = route.unknown, keepsOpen = true,
        }
    end
    if #route.skipped > 0 then
        local quests, advice, seen = {}, {}, {}
        for _, sk in ipairs(route.skipped) do
            quests[#quests + 1] = { questID = sk.quest.questID, title = sk.quest.title, reason = sk.reason }
            local a = SKIP_ADVICE[sk.code]
            if a and not seen[a] then seen[a] = true; advice[#advice + 1] = a end
        end
        local tip = { L["Their finisher is known, but not somewhere the route can go."] }
        for _, a in ipairs(advice) do tip[#tip + 1] = a end
        notes[#notes + 1] = { text = L["%s can't be routed (hover)"]:format(U.Plural(#quests, "ready quest")),
            title = L["Left out of the route"], tip = tip, quests = quests, keepsOpen = true }
    end
    for _, c in ipairs(route.flightsUnknownOn or {}) do
        notes[#notes + 1] = {
            text = L["%s flights unknown: open a flight master"]:format(c), title = L["%s flight points unknown"]:format(c),
            tip = { L["The game only shows addons which flight points you have while a flight master's map is open. Talk to any flight master on %s once and the route will use your flights there."]:format(c) },
            urgent = true,
        }
    end
    local function unticked(list, what, keepsOpen)
        if not (list and #list > 0) then return end
        notes[#notes + 1] = {
            text = L["%s unticked, left out (click to tick)"]:format(U.Plural(#list, what)),
            title = L["Unticked in the quest log"],
            tip = {
                L["These quests are unticked (not tracked) in your quest log, and the route leaves unticked quests out on purpose."],
                L["Click to tick them again, or turn off \"Skip quests unticked in the map's quest log\" (/qr config route) to route every quest."],
            },
            quests = list, keepsOpen = keepsOpen,
            all = #list > 1 and { text = L["Tick all of them"], func = function()
                for _, q in ipairs(list) do ns.UICommon.TickQuest(q) end
            end } or nil,
        }
    end
    unticked(route.hidden, "ready quest", true)
    if route.mode ~= "off" then unticked(route.openHidden, "open quest") end
    if route.userSkipped and #route.userSkipped > 0 then
        notes[#notes + 1] = {
            text = L["%s skipped by you (click to restore)"]:format(U.Plural(#route.userSkipped, "quest")),
            title = L["Skipped by you"],
            tip = { L["You skipped these from a menu. They stay out of the route until you bring them back or /reload."] },
            quests = route.userSkipped, keepsOpen = true,
            all = { text = L["Bring them all back"], func = ns.Route.Unskip },
        }
    end
    return notes
end

local function stopPreparing() ns.Goal.Clear() end

function Tracker.GoalNote()
    if not ns.Goal.Get() then return nil end
    local st = ns.Goal.state
    local U = ns.Util
    local name = st and st.name or L["a dungeon"]
    local many = st and st.dungeons and #st.dungeons > 1
    local text, tip
    if not st or st.loading then
        text = L["Preparing: %s (reading Questie's quests)"]:format(name)
        tip = { L["QuestRunner is looking through Questie's quests for each dungeon's. It takes a few seconds after login."] }
    elseif st.ready then
        text = L["Ready for %s: %s"]:format(name, U.Plural(st.have, "quest"))
        tip = { (many and L["You have every quest for these dungeons you can take now. The route ends at their entrances."]
            or L["You have every quest for %s you can take now. The route ends at its entrance."]):format(name) }
    else
        text = L["Preparing: %s, %d of %s"]:format(name, st.have, U.Plural(st.total, "quest"))
        tip = { (many and L["The route picks up the quests for these dungeons you can take, and does the quests that lead to them, on top of your other quests. Their entrances are the last stops."]
            or L["The route picks up the quests for %s you can take, and does the quests that lead to them, on top of your other quests. The entrance is the last stop."]):format(name) }
    end
    if st and not st.loading and not st.ready and S():Get("dungeonOnly") then
        tip = { L["The route does only dungeon quests: the pickups, the quests that lead to them and the entrances. Your other quests come back when you stop preparing."] }
    end
    if many then
        for _, d in ipairs(st.dungeons) do
            tip[#tip + 1] = L["%s: %d of %s"]:format(d.name, d.have, U.Plural(d.total, "quest"))
        end
        tip[#tip + 1] = S():Get("dungeonOrder") == "fastest" and L["Entrances: in whichever order is fastest."]
            or L["Entrances: in the order you picked the dungeons."]
    end
    local quests = {}
    for _, l in ipairs(st and st.left or {}) do
        quests[#quests + 1] = { questID = l.questID, title = l.title,
            reason = (many and l.dungeon) and L["%s: %s"]:format(l.dungeon, l.reason) or l.reason }
    end
    if #quests > 0 then tip[#tip + 1] = L["Left out (%d):"]:format(#quests) end
    return {
        text = text, title = L["Preparing for %s"]:format(name), tip = tip, quests = quests,
        color = C().GOAL_COLOR, click = many and L["Click: stop preparing for all of them"] or L["Click: stop preparing for %s"]:format(name),
        action = stopPreparing,
    }
end

local function stopQuesting() ns.Zone.Stop() end

function Tracker.ZoneNote()
    local Zone = ns.Zone
    local z = Zone.Get()
    if not z then return nil end
    local st = Zone.state
    local name = st and st.name or Zone.Name(z.map)
    local text, tip
    if not st or st.loading then
        text = L["Questing in %s (reading Questie's quests)"]:format(name)
        tip = { L["QuestRunner is looking through Questie's quests for each zone's. It takes a few seconds after login."] }
    else
        text = L["Questing in %s: %d to pick up, %d open"]:format(name, st.planned, st.have)
        tip = { S():Get("zoneOnly") and L["The route does only %s's quests: their pickups, objectives and turn-ins. Your other quests come back when you stop."]:format(name)
            or L["The route picks up %s's quests in your level range and does them, on top of your other quests. Follow-up quests join as you hand in the ones before them."]:format(name) }
        tip[#tip + 1] = st.low and L["Quest levels %d to %d."]:format(math.max(1, st.low), st.high)
            or L["Quest levels up to %d."]:format(st.high)
        if st.logFull then tip[#tip + 1] = L["Your quest log is full: make room and more pickups join the route."] end
    end
    local quests = st and st.left or {}
    if #quests > 0 then tip[#tip + 1] = L["Left out (%d):"]:format(#quests) end
    return {
        text = text, title = L["Questing in %s"]:format(name), tip = tip, quests = quests,
        color = C().GOAL_COLOR, click = L["Click: stop questing in %s"]:format(name), action = stopQuesting,
    }
end

function Tracker.Toggle()
    local on = not S():Get("tracker")
    S():Set("tracker", on)
    if not on then
        ns.Print(L["tracker hidden."])
    elseif shouldShow() then
        ns.Print(L["tracker shown."])
    else
        -- On, but nothing to list: say so instead of "shown" with nothing on screen.
        ns.Print(L["tracker on. It appears once there is something to route; /qr debug says why there isn't."])
    end
end

ns.On("ROUTE_UPDATED", Tracker.Refresh)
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
ns.On("ROUTE_UPDATED", function(route)
    if route and #route.legs > 0 then summary = nil end
end)
