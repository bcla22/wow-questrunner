-- Pieces the UI modules share: the tooltip for a route stop (with why the planner put it there),
-- the tooltip for a quest (objectives, text, where it is turned in, rewards), opening a quest in
-- the quest log and ticking it, the "what to do next" sentence, distances and travel times from
-- the player, reward text, what's left and what's done this run, and the on-screen message used by
-- alerts. Loaded before the other UI files.
local _, ns = ...

local Common = {}
ns.UICommon = Common

local OBJ_COLOR = { 1, 0.62, 0.25 }
-- Pickups and the entrance of the dungeon goal (Core/Goal.lua).
Common.PICKUP_ICON = "|TInterface\\GossipFrame\\AvailableQuestIcon:12:12:0:0|t "
Common.GOAL_COLOR = { 0.55, 0.85, 1 }
Common.OBJ_COLOR = OBJ_COLOR
local function byte(v) return math.floor(v * 255 + 0.5) end
Common.OBJ_HEX = ("|cff%02x%02x%02x"):format(byte(OBJ_COLOR[1]), byte(OBJ_COLOR[2]), byte(OBJ_COLOR[3]))
local GOAL = Common.GOAL_COLOR
Common.GOAL_HEX = ("|cff%02x%02x%02x"):format(byte(GOAL[1]), byte(GOAL[2]), byte(GOAL[3]))

---"Pick up: <quest>" with the pickup icon, for a quest picked up at a stop (colour it GOAL_COLOR).
function Common.PickupLine(q)
    return Common.PICKUP_ICON .. "Pick up: " .. q.title
end

function Common.ZoneName(c)
    local info = c and c.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(c.map)
    return info and info.name or nil
end

---Yards from the player to a point, or nil when it is on another continent or no position.
function Common.DistanceTo(p)
    if not p then return nil end
    local px, py, pinst = ns.HBD:GetPlayerWorldPosition()
    if not px or p.inst ~= pinst then return nil end
    local dx, dy = p.x - px, p.y - py
    return math.sqrt(dx * dx + dy * dy)
end

---True when the player stands at a leg's stop (inside an objective's area).
function Common.Arrived(leg)
    if not leg or ns.Flights.InFlightTo() then return false end
    local c = leg.cand
    local d = Common.DistanceTo(c)
    if not d then return false end
    local reach = (c.area and c.radius) or ns.Settings:Get("arrivalDistance")
    return d <= reach
end

---The quest a pickup stop gives when it's the only one and nothing is handed in there, else nil.
function Common.SinglePickup(stop)
    return stop.pickups and #stop.pickups == 1 and #stop.quests == 0 and stop.pickups[1] or nil
end

---The quest a turn-in stop hands in when it's the only one, else nil. Such a stop is named after
---the quest, with the NPC under it; a stop for several quests is named after its NPC.
function Common.SingleTurnIn(stop)
    return stop.kind ~= "objective" and #stop.quests == 1 and stop.quests[1] or nil
end

function Common.Progress(stop)
    if stop.kind ~= "objective" then return nil end
    return ns.QuestLog.ObjectiveNow(stop.quest.questID, stop.objIndex)
end

---The sentence for what to do next on a leg.
function Common.ActionText(leg)
    if not leg then return "" end
    local st = leg.stop
    local landing = ns.Flights.InFlightTo()
    local a = {
        name = st.name, isObject = st.isObject, viaHearth = leg.viaHearth,
        hearthName = GetBindLocation and GetBindLocation() or nil,
        flyingTo = landing and landing.name or nil,
        arrived = Common.Arrived(leg),
        quests = #st.quests, pickups = st.pickups and #st.pickups or 0,
    }
    if st.kind == "objective" then
        a.kind, a.otype = "objective", st.otype
        local now = Common.Progress(st)
        if now then a.have, a.need = now.have, now.need end
        a.where = Common.ZoneName(leg.cand)
    elseif st.kind == "pickup" or st.kind == "entrance" then
        a.kind = st.kind
    else
        a.kind = "turnin"
    end
    if leg.transit and not landing then
        a.transit = { kind = leg.transit.kind, from = leg.transit.from.name, to = leg.transit.to.name }
    end
    return ns.Util.ActionText(a)
end

---XP and money as a short grey suffix, or "" when the quest gives neither (or they are unknown).
function Common.RewardText(xp, money)
    local parts = {}
    if xp and xp > 0 then parts[#parts + 1] = ns.Util.Number(xp) .. " xp" end
    if money and money > 0 then parts[#parts + 1] = ns.Util.Money(money) end
    if #parts == 0 then return "" end
    return "|cff999999" .. table.concat(parts, "  ") .. "|r"
end

---What the route has left, for the tracker's title and the minimap button: "2 quests  5 obj", with
---the objectives in orange when colored. "" when nothing is left.
function Common.LeftText(colored)
    local _, leftQ, _, leftO = ns.Route.Counts()
    local parts = {}
    if leftQ > 0 then parts[#parts + 1] = ns.Util.Plural(leftQ, "quest") end
    if leftO > 0 then
        local obj = leftO .. " obj"
        parts[#parts + 1] = colored and (Common.OBJ_HEX .. obj .. "|r") or obj
    end
    return table.concat(parts, "  ")
end

---A run's summary: "14 quests, 3 objectives, 12,400 xp, 1g 20s in 9m 05s (planned 10 min)".
---@param sm table { quests, objectives, xp, money, elapsed?, planned? } (see ROUTE_COMPLETE)
function Common.SummaryText(sm)
    local parts = { ns.Util.Plural(sm.quests, "quest") }
    if sm.objectives > 0 then parts[#parts + 1] = ns.Util.Plural(sm.objectives, "objective") end
    if sm.xp > 0 then parts[#parts + 1] = ns.Util.Number(sm.xp) .. " xp" end
    if sm.money > 0 then parts[#parts + 1] = ns.Util.Money(sm.money) end
    local text = table.concat(parts, ", ")
    if sm.elapsed and sm.elapsed > 0 then
        text = text .. " in " .. ns.Util.Clock(sm.elapsed)
        if sm.planned and sm.planned > 0 then text = text .. (" (planned %s)"):format(ns.Util.Duration(sm.planned)) end
    end
    return text
end

---"This run: 3 quests, 1 objective, 1,200 xp, 5s" for tooltips, or nil before anything is done.
function Common.RunText()
    local P = ns.Route.progress
    if P.turnedIn + P.objectives == 0 then return nil end
    return "This run: " .. Common.SummaryText({ quests = P.turnedIn, objectives = P.objectives, xp = P.xp, money = P.money })
end

-- Tooltip ---------------------------------------------------------------------------------

local function add(tt, text, r, g, b) tt:AddLine(text, r or 1, g or 1, b or 1, true) end

---Fills a tooltip for a route leg.
---@param opts table? { clickable = bool (shows the click hints) }
function Common.LegTooltip(tt, leg, index, opts)
    local st = leg.stop
    local U = ns.Util
    -- One quest to hand in: its name first, then the NPC, as the tracker lists it.
    local single = Common.SingleTurnIn(st)
    if st.kind == "objective" then
        local now = Common.Progress(st)
        -- Quest name first, then the objective, as the tracker lists it.
        tt:AddLine(("%d. %s"):format(index, st.quest.title), OBJ_COLOR[1], OBJ_COLOR[2], OBJ_COLOR[3])
        local progress = now and now.need and now.need > 1 and (" %d/%d"):format(now.have or 0, now.need) or ""
        if st.name ~= st.quest.title or progress ~= "" then
            local text = ((st.name ~= st.quest.title and st.name or "") .. progress):gsub("^ ", "")
            add(tt, text)
        end
        local c = leg.cand
        local where = Common.ZoneName(c)
        add(tt, ("%s%s%s"):format(c.name and (c.name .. ", ") or "", U.Plural(c.count or 1, "spawn"),
            where and (" in " .. where) or ""), 0.8, 0.8, 0.8)
        if st.chosenBy == "goal" then
            add(tt, ("In the route because you are preparing for %s."):format(st.goal or "a dungeon"), 0.6, 0.8, 0.6)
            if st.quest.group then
                local what = st.quest.group:sub(1, 1):upper() .. st.quest.group:sub(2)
                add(tt, ("%s: you may need help. It's routed anyway because it leads to %s."):format(what,
                    st.goal or "the dungeon"), 1, 0.82, 0)
            end
        elseif st.chosenBy == "all" then
            add(tt, "In the route because objectives are set to all open quests.", 0.6, 0.8, 0.6)
        elseif st.detour then
            add(tt, ("In the route because it adds only about %s of travel."):format(U.Duration(st.detour)), 0.6, 0.8, 0.6)
        end
    elseif st.kind == "entrance" then
        tt:AddLine(("%d. Entrance of %s"):format(index, st.name))
        add(tt, "The last stop while you prepare for this dungeon. Reach it once everything is picked up.", 0.8, 0.8, 0.8)
    else
        local pick = Common.SinglePickup(st)
        tt:AddLine(("%d. %s"):format(index, (single and single.title) or (pick and ("Pick up: " .. pick.title)) or st.name))
    end
    local showRewards = ns.Settings:Get("trackerRewards")
    for _, q in ipairs(st.quests) do
        local suffix = q.objectives and "  |cff999999(once its objectives are done)|r" or ""
        if showRewards and not q.objectives then
            local r = Common.RewardText(ns.QuestLog.Rewards(q.questID))
            if r ~= "" then suffix = suffix .. "  " .. r end
        end
        add(tt, (single and st.name or q.title) .. suffix)
    end
    if st.pickups and #st.pickups > 0 then
        local G = Common.GOAL_COLOR
        if Common.SinglePickup(st) then
            add(tt, st.name)
        else
            for _, q in ipairs(st.pickups) do add(tt, Common.PickupLine(q), G[1], G[2], G[3]) end
        end
        add(tt, ("In the route because you are preparing for %s."):format(st.goal or "a dungeon"), 0.6, 0.8, 0.6)
    end
    if leg.cand.dungeon then add(tt, "Inside a dungeon: the route goes to the entrance.", 0.7, 0.7, 0.7) end
    if leg.viaHearth then
        add(tt, "Use your hearthstone before this stop" ..
            (leg.hearthSaves and (", it saves about " .. U.Duration(leg.hearthSaves)) or "") .. ".", 0.4, 0.8, 1)
    end
    local t = leg.transit
    if t then
        local how = t.kind == "flight" and ("Fly %s to %s"):format(t.from.name, t.to.name)
            or ("Take the %s at %s to %s"):format(t.kind, t.from.name, t.to.name)
        add(tt, how .. (leg.travelSaves and (", about %s quicker than running."):format(U.Duration(leg.travelSaves)) or "."), 0.45, 0.8, 1)
    end
    local secs = ns.Route.LegTime(leg, index)
    add(tt, (index == 1 and "About %s from here." or "About %s from the stop before."):format(U.Duration(secs)), 0.7, 0.7, 0.7)
    if opts and opts.clickable then
        if index > 1 then add(tt, "Click: go here next", 0.5, 1, 0.5) end
        add(tt, "Right-click: more options", 0.5, 1, 0.5)
    end
end

-- Quests ----------------------------------------------------------------------------------

local DESC_MAX = 260 -- characters of the quest's description shown in tooltips

---Opens the quest log at a quest. Uses whichever quest log the client has.
function Common.OpenQuest(questID)
    local QL = ns.QuestLog
    if QuestMapFrame_OpenToQuestDetails then
        if pcall(QuestMapFrame_OpenToQuestDetails, questID) then return true end
    end
    local i = QL.LogIndex(questID)
    if not i then ns.Print("that quest is no longer in your quest log."); return false end
    if QuestLog_OpenToQuest then
        if pcall(QuestLog_OpenToQuest, i) then return true end
    end
    if QuestLogFrame and ShowUIPanel then
        pcall(ShowUIPanel, QuestLogFrame)
        if SelectQuestLogEntry then SelectQuestLogEntry(i) end
        if QuestLog_SetSelection then pcall(QuestLog_SetSelection, i) end
        if QuestLog_Update then pcall(QuestLog_Update) end
        return true
    end
    if ToggleQuestLog then
        pcall(ToggleQuestLog)
        return true
    end
    return false
end

---Ticks a quest so the route includes it again, and says so when the game refuses.
function Common.TickQuest(q)
    if ns.QuestLog.Track(q.questID) then
        if QuestWatch_Update then pcall(QuestWatch_Update) end
        ns.Print(("ticked %s; it is back in the route."):format(q.title))
        ns.Route.Plan("ticked a quest")
        return true
    end
    ns.Print(("could not tick %s. The game's quest tracker may be full: untick another quest, or turn off \"Skip quests unticked in the map's quest log\" (/qr config route)."):format(q.title))
    return false
end

-- "Marshal Dughan, Elwynn Forest"; or nil and why the route can't use the finisher it knows.
local function finisherLine(q)
    local f, reason = ns.Stops.Finisher(q, nil)
    if not f then return nil, reason end
    local where = Common.ZoneName(f.cands[1])
    return ("%s%s"):format(f.name, where and (", " .. where) or "")
end

---Fills a tooltip for a quest in the log.
---@param q table { questID, title }
---@param opts table? { reason = why it is left out, clickable = bool }
function Common.QuestTooltip(tt, q, opts)
    local QL = ns.QuestLog
    local level = QL.Level(q.questID)
    tt:AddLine(q.title .. (level and ("  |cff999999level " .. level .. "|r") or ""))
    local objs = QL.InLog(q.questID) and QL.Objectives(q.questID, QL.LogIndex(q.questID)) or {}
    local ready = true
    for _, o in ipairs(objs) do
        if o.done then add(tt, "- " .. o.text, 0.5, 0.9, 0.5) else add(tt, "- " .. o.text); ready = false end
    end
    if not QL.InLog(q.questID) then
        add(tt, "No longer in your quest log.", 0.7, 0.7, 0.7)
    elseif ready then
        add(tt, "Ready to turn in.", 0.3, 1, 0.3)
    end
    local desc, summary = QL.Text(q.questID)
    if summary and summary ~= "" then add(tt, summary, 1, 0.82, 0) end
    if desc and desc ~= "" then
        if #desc > DESC_MAX then desc = desc:sub(1, DESC_MAX):gsub("%s+%S*$", "") .. " ..." end
        add(tt, desc, 0.75, 0.75, 0.75)
    end
    local fin, why = finisherLine(q)
    if fin then
        add(tt, "Turn in to: " .. fin, 0.8, 0.8, 0.8)
    elseif why then
        add(tt, "Its finisher can't be routed: " .. why .. ".", 1, 0.5, 0.3)
    else
        add(tt, "QuestRunner's quest data doesn't say where this quest is turned in. The quest text above usually names the NPC.", 1, 0.5, 0.3)
    end
    local r = Common.RewardText(QL.Rewards(q.questID))
    if r ~= "" then add(tt, "Rewards: " .. r) end
    local stop = ns.Route.StopOf(q.questID)
    if ns.Route.userSkipped[q.questID] then
        add(tt, "Skipped by you, so it is left out of the route.", 0.6, 0.6, 0.6)
    elseif stop then
        add(tt, ("In the route at stop %d."):format(stop), 0.6, 0.8, 0.6)
    elseif QL.InLog(q.questID) and not QL.IsTracked(q.questID) and ns.Settings:Get("respectTracking") then
        add(tt, "Unticked in the quest log, so it is left out of the route.", 0.6, 0.6, 0.6)
    end
    if opts and opts.reason then add(tt, "Not in the route: " .. opts.reason, 1, 0.5, 0.3) end
    if opts and opts.clickable then
        add(tt, "Click: open it in the quest log", 0.5, 1, 0.5)
        add(tt, "Right-click: more options", 0.5, 1, 0.5)
    end
end

-- On-screen messages ----------------------------------------------------------------------

local SOUNDS = {
    arrival = { "MAP_PING", 3175 },
    objective = { "UI_QUEST_OBJECTIVE_COMPLETE", "IG_QUEST_LIST_COMPLETE", 618 },
    complete = { "READY_CHECK", 8960 },
    change = { "IG_MAINMENU_OPTION_CHECKBOX_ON", 856 },
}

local function playSound(kind)
    if not PlaySound then return end
    for _, s in ipairs(SOUNDS[kind] or {}) do
        local id = type(s) == "number" and s or (SOUNDKIT and SOUNDKIT[s])
        if id and pcall(PlaySound, id, "Master") then return end
    end
end

---Shows an alert: in the middle of the screen (or chat when banners are off), with a sound.
---@param kind "arrival"|"objective"|"complete"|"change"
function Common.Alert(kind, text, r, g, b)
    local S = ns.Settings
    if S:Get("alertSound") then playSound(kind) end
    r, g, b = r or 1, g or 0.82, b or 0
    if S:Get("alertBanner") then
        if RaidNotice_AddMessage and RaidWarningFrame then
            RaidNotice_AddMessage(RaidWarningFrame, text, { r = r, g = g, b = b })
            return
        elseif UIErrorsFrame and UIErrorsFrame.AddMessage then
            UIErrorsFrame:AddMessage(text, r, g, b)
            return
        end
    end
    ns.Print(text)
end
