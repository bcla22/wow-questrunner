-- Pieces the UI modules share. Loaded before the other UI files.
local _, ns = ...
local L = ns.L

local Common = {}
ns.UICommon = Common

-- What each colour means everywhere: lines, pins, text.
local COLOR = {
    objective = { 1, 0.62, 0.25 },
    go = { 0.3, 1, 0.3 },           -- the next stop, and anything done or active
    turnin = { 1, 0.82, 0 },
    flight = { 0.45, 0.8, 1 },      -- flights, and news about the route
    boat = { 0.92, 0.92, 0.92 },
    goal = { 0.55, 0.85, 1 },       -- pickups and the entrances (Core/Goal.lua, Core/Zone.lua)
    spawn = { 1, 0.85, 0.55 },
    hearth = { 0.4, 0.8, 1 },
    muted = { 0.6, 0.6, 0.6 },      -- side notes
}
Common.COLOR = COLOR
Common.PIN_TEX = "Interface\\AddOns\\QuestRunner\\Media\\pin.png"
Common.PICKUP_ICON = "|TInterface\\GossipFrame\\AvailableQuestIcon:12:12:0:0|t "
-- An atlas where the client has it, else a texture file (the atlases are OpenMap's choices).
local function atlasIcon(atlas, file)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        return ("|A:%s:12:12|a "):format(atlas)
    end
    return ("|T%s:12:12:0:0|t "):format(file)
end
Common.HEARTH_ICON = "Interface\\Icons\\INV_Misc_Rune_01"
Common.TRAVEL_ICON = {
    flight = "|TInterface\\TaxiFrame\\UI-Taxi-Icon-Green:12:12:0:0|t ",
    boat = atlasIcon("Ships_CargoShip-Map", "Interface\\Icons\\INV_Misc_Spyglass_02"),
    zeppelin = atlasIcon("vehicle-air-horde", "Interface\\Vehicles\\SeatIndicator\\Vehicle-HordeZeppelin"),
    tram = "|TInterface\\Icons\\INV_Misc_Gear_01:12:12:0:0|t ",
    portal = "|TInterface\\Icons\\Spell_Arcane_PortalDarnassus:12:12:0:0|t ",
    hearth = "|T" .. Common.HEARTH_ICON .. ":12:12:0:0|t ",
}

---The numbered dot of a stop, as frame.tex and frame.text.
---@param layer string the dot's draw layer
function Common.PinArt(frame, layer)
    frame.tex = frame:CreateTexture(nil, layer)
    frame.tex:SetAllPoints()
    frame.tex:SetTexture(Common.PIN_TEX)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.text:SetPoint("CENTER", 0, 0)
    frame.text:SetTextColor(0, 0, 0)
end

---Colours text; `color` is a COLOR name.
function Common.Colored(color, text)
    local c = COLOR[color]
    local function byte(v) return math.floor(v * 255 + 0.5) end
    return ("|cff%02x%02x%02x%s|r"):format(byte(c[1]), byte(c[2]), byte(c[3]), text)
end

---Widgets kept for reuse. Get() gives the next free one, made by create() when there is none, and
---Clear() takes them all back. Rewind() then HideRest() does the same around a redraw, without
---hiding the ones that are used again.
---@param hidden boolean? leave showing a widget to the caller
function Common.Pool(create, hidden)
    local pool = { used = 0 }
    function pool:Get()
        self.used = self.used + 1
        local w = self[self.used]
        if not w then
            w = create()
            self[self.used] = w
        end
        if not hidden then w:Show() end
        return w
    end
    function pool:Rewind() self.used = 0 end
    function pool:HideRest()
        for i = self.used + 1, #self do self[i]:Hide() end
    end
    function pool:Clear()
        self:Rewind()
        self:HideRest()
    end
    return pool
end

---Where the player dragged a window, kept as QuestRunnerDB.ui[key].
function Common.SavePosition(frame, key)
    local point, _, relPoint, x, y = frame:GetPoint(1)
    QuestRunnerDB.ui[key] = { point, relPoint, x, y }
end

---@return boolean restored false when the player never moved it
function Common.RestorePosition(frame, key)
    local pos = QuestRunnerDB.ui[key]
    if not pos then return false end
    frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    return true
end

function Common.PickupLine(q)
    return Common.PICKUP_ICON .. L["Pick up: %s"]:format(q.title)
end

function Common.ZoneName(c)
    local info = c and c.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(c.map)
    return info and info.name or nil
end

---How close counts as arrived at a candidate, in yards.
function Common.Reach(c)
    return (c.area and c.radius) or ns.Settings:Get("arrivalDistance")
end

function Common.Arrived(leg)
    if not leg or ns.Flights.InFlightTo() then return false end
    local d = ns.Legs.DistanceTo(leg.cand)
    return d ~= nil and d <= Common.Reach(leg.cand)
end

function Common.SinglePickup(stop)
    return stop.pickups and #stop.pickups == 1 and #stop.quests == 0 and stop.pickups[1] or nil
end

---A turn-in stop for one quest is named after the quest; one for several, after its NPC.
function Common.SingleTurnIn(stop)
    return stop.kind ~= "objective" and #stop.quests == 1 and stop.quests[1] or nil
end

local function hearthName()
    return GetBindLocation and GetBindLocation() or L["your inn"]
end

function Common.HearthText()
    return L["Hearth to %s"]:format(hearthName())
end

function Common.ActionText(leg)
    if not leg then return "" end
    local st = leg.stop
    local landing = ns.Flights.InFlightTo()
    local a = {
        name = st.name, isObject = st.isObject, viaHearth = leg.viaHearth,
        hearthName = hearthName(),
        flyingTo = landing and landing.name or nil,
        arrived = Common.Arrived(leg),
        quests = #st.quests, pickups = st.pickups and #st.pickups or 0,
    }
    if st.kind == "objective" then
        a.kind, a.otype = "objective", st.otype
        a.npcName = st.npc and ns.Units.ShownName(st.npc.id, st.npc.name)
        local now = ns.QuestLog.Progress(st)
        if now then a.have, a.need = now.have, now.need end
        a.where = Common.ZoneName(leg.cand)
    elseif st.kind == "pickup" or st.kind == "entrance" then
        a.kind = st.kind
    else
        a.kind = "turnin"
    end
    local station = ns.Flights.TramTo(leg)
    a.ridingTo = station and station.name or nil
    if leg.transit and not landing then
        a.transit = { kind = leg.transit.kind, from = leg.transit.from.name, to = leg.transit.to.name }
    end
    return ns.Util.ActionText(a)
end

function Common.RewardText(xp, money)
    local parts = {}
    if xp and xp > 0 then parts[#parts + 1] = L["%s xp"]:format(ns.Util.Number(xp)) end
    if money and money > 0 then parts[#parts + 1] = ns.Util.Money(money) end
    if #parts == 0 then return "" end
    return Common.Colored("muted", table.concat(parts, "  "))
end

---A stop's quest to turn in: its name with what it gives, or `pending` while its objectives aren't done.
function Common.QuestLine(stop, q, pending)
    local suffix = ""
    if q.objectives then
        suffix = pending
    elseif ns.Settings:Get("trackerRewards") then
        local reward = Common.RewardText(ns.QuestLog.Rewards(q.questID))
        if reward ~= "" then suffix = "  " .. reward end
    end
    return (Common.SingleTurnIn(stop) and stop.name or q.title) .. suffix
end

function Common.LeftText(colored)
    local _, leftQ, _, leftO = ns.Run.Counts()
    local parts = {}
    if leftQ > 0 then parts[#parts + 1] = ns.Util.Plural(leftQ, "quest") end
    if leftO > 0 then
        local obj = L["%d obj"]:format(leftO)
        parts[#parts + 1] = colored and Common.Colored("objective", obj) or obj
    end
    return table.concat(parts, "  ")
end

---@param sm table { quests, objectives, xp, money, elapsed?, planned? } (see ROUTE_COMPLETE)
function Common.SummaryText(sm)
    local parts = { ns.Util.Plural(sm.quests, "quest") }
    if sm.objectives > 0 then parts[#parts + 1] = ns.Util.Plural(sm.objectives, "objective") end
    if sm.xp > 0 then parts[#parts + 1] = L["%s xp"]:format(ns.Util.Number(sm.xp)) end
    if sm.money > 0 then parts[#parts + 1] = ns.Util.Money(sm.money) end
    local text = table.concat(parts, ", ")
    if sm.elapsed and sm.elapsed > 0 then
        if sm.planned and sm.planned > 0 then
            return L["%s in %s (planned %s)"]:format(text, ns.Util.Clock(sm.elapsed), ns.Util.Duration(sm.planned))
        end
        return L["%s in %s [time]"]:format(text, ns.Util.Clock(sm.elapsed))
    end
    return text
end

function Common.RunText()
    local P = ns.Run.progress
    if P.turnedIn + P.objectives == 0 then return nil end
    return L["This run: %s"]:format(Common.SummaryText({ quests = P.turnedIn, objectives = P.objectives, xp = P.xp, money = P.money }))
end

-- Tooltip ---------------------------------------------------------------------------------

local function add(tt, text, r, g, b) tt:AddLine(text, r or 1, g or 1, b or 1, true) end

-- Why something is in the route.
local function because(tt, text) add(tt, text, 0.6, 0.8, 0.6) end
local function becauseZone(tt, st) because(tt, L["In the route because you are questing in %s."]:format(st.zoneGoal)) end
local function becauseDungeon(tt, st)
    because(tt, L["In the route because you are preparing for %s."]:format(st.goal or L["a dungeon"]))
end

-- How many different places a stop's candidates are, and whether all of them are dungeon entrances.
local function countPlaces(cands)
    local seen, count, allDungeon = {}, 0, true
    for _, c in ipairs(cands or {}) do
        local key = ("%s:%s:%s"):format(c.map, c.mx, c.my)
        if not seen[key] then seen[key], count = true, count + 1 end
        if not c.dungeon then allDungeon = false end
    end
    return count, allDungeon
end

local function dungeonLines(tt, leg)
    if not leg.cand.dungeon then return end
    local count, allDungeon = countPlaces(leg.stop.cands)
    add(tt, (allDungeon and count > 1) and L["Inside a dungeon with %d entrances: the route goes to the quickest one to reach."]:format(count)
        or L["Inside a dungeon: the route goes to the entrance."], 0.7, 0.7, 0.7)
    -- Some of these objects are made by a quest item, wherever you use it (Talvash's Scrying Bowl).
    -- Questie doesn't say which, so this can only be a hint.
    if allDungeon and leg.cand.kind == "object" then
        add(tt, L["Check the quest text: you may be able to turn this in from anywhere, with a quest item."], unpack(COLOR.goal))
    end
end

---@param opts table? { clickable = bool (shows the click hints) }
function Common.LegTooltip(tt, leg, index, opts)
    local st = leg.stop
    local U = ns.Util
    local single = Common.SingleTurnIn(st)
    if st.kind == "objective" then
        local now = ns.QuestLog.Progress(st)
        tt:AddLine(("%d. %s"):format(index, st.quest.title), unpack(COLOR.objective))
        local progress = U.ProgressText(now)
        if st.name ~= st.quest.title or progress ~= "" then
            local text = ((st.name ~= st.quest.title and st.name or "") .. progress):gsub("^ ", "")
            add(tt, text)
        end
        local c = leg.cand
        local where = Common.ZoneName(c)
        local spawns = U.Plural(c.count or 1, "spawn")
        if where then spawns = L["%s in %s"]:format(spawns, where) end
        add(tt, c.name and L["%s, %s"]:format(c.name, spawns) or spawns, 0.8, 0.8, 0.8)
        if st.chosenBy == "goal" and st.zoneGoal then
            becauseZone(tt, st)
        elseif st.chosenBy == "goal" then
            becauseDungeon(tt, st)
            if st.quest.group then
                add(tt, L["You may need help with this %s. It's routed anyway because it leads to %s."]:format(
                    ns.QuestLog.GroupText(st.quest.group), st.goal or L["the dungeon"]), 1, 0.82, 0)
            end
        elseif st.chosenBy == "all" then
            because(tt, L["In the route because objectives are set to all open quests."])
        elseif st.xpPerMin then
            local xpm, avg = U.Number(st.xpPerMin), U.Number(ns.Route.current and ns.Route.current.xpAverage or 0)
            because(tt, st.chainName
                and L["In the route because it leads to %s: about %s XP per minute together (+%s XP), while your open quests average %s."]:format(
                    st.chainName, xpm, U.Number(st.chainXp), avg)
                or L["In the route because it gives about %s XP per minute of extra time, while your open quests average %s."]:format(xpm, avg))
        elseif st.detour then
            because(tt, L["In the route because it adds only about %s of travel."]:format(U.Duration(st.detour)))
        end
    elseif st.kind == "entrance" then
        tt:AddLine(L["%d. Entrance of %s"]:format(index, st.name))
        add(tt, L["The last stop while you prepare for this dungeon. Reach it once everything is picked up."], 0.8, 0.8, 0.8)
        -- They can lead to different parts of the dungeon (Uldaman's back door), so say there was a choice.
        if #st.cands > 1 then
            add(tt, L["It has %d entrances: the route goes to the quickest one to reach."]:format(#st.cands), 0.7, 0.7, 0.7)
        end
    else
        local pick = Common.SinglePickup(st)
        tt:AddLine(("%d. %s"):format(index, (single and single.title) or (pick and L["Pick up: %s"]:format(pick.title)) or st.name))
    end
    local pending = "  " .. Common.Colored("muted", L["(once its objectives are done)"])
    for _, q in ipairs(st.quests) do add(tt, Common.QuestLine(st, q, pending)) end
    if st.pickups and #st.pickups > 0 then
        if Common.SinglePickup(st) then
            add(tt, st.name)
        else
            for _, q in ipairs(st.pickups) do add(tt, Common.PickupLine(q), unpack(COLOR.goal)) end
        end
        if st.goal or not st.zoneGoal then becauseDungeon(tt, st) end
        if st.zoneGoal then becauseZone(tt, st) end
    end
    dungeonLines(tt, leg)
    if leg.viaHearth then
        add(tt, leg.hearthSaves and L["Use your hearthstone before this stop, it saves about %s."]:format(U.Duration(leg.hearthSaves))
            or L["Use your hearthstone before this stop."], unpack(COLOR.hearth))
    end
    local t = leg.transit
    if t then
        local how = U.RideText(t.kind, t.from.name, t.to.name)
        add(tt, leg.travelSaves and L["%s, about %s quicker than running."]:format(how, U.Duration(leg.travelSaves))
            or L["%s."]:format(how), unpack(COLOR.flight))
        if t.via then add(tt, L["Stay aboard at %s."]:format(t.via.name), unpack(COLOR.flight)) end
    end
    local secs = ns.Legs.LegTime(leg, index)
    add(tt, (index == 1 and L["About %s from here."] or L["About %s from the stop before."]):format(U.Duration(secs)), 0.7, 0.7, 0.7)
    if opts and opts.clickable then
        if index > 1 then add(tt, L["Click: go here next"], 0.5, 1, 0.5) end
        add(tt, L["Right-click: more options"], 0.5, 1, 0.5)
    end
end

-- Quests ----------------------------------------------------------------------------------

local DESC_MAX = 260 -- characters of the quest's description shown in tooltips

---Through the client, so Blizzard's own event handler opens the map: calling its map Lua from here
---taints the objective tracker. The rest is for clients without C_Map.OpenWorldMap.
function Common.OpenMap(map)
    if C_Map and C_Map.OpenWorldMap then
        if InCombatLockdown() then
            ns.Print(L["the map can't be opened from here in combat. Open it with its key."])
            return
        end
        C_Map.OpenWorldMap(map)
        return
    end
    if not WorldMapFrame then return end
    if not WorldMapFrame:IsShown() and ToggleWorldMap then ToggleWorldMap() end
    if map and WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(map) end
end

local function clientMap(questID, ignoreWaypoints)
    local map = GetQuestUiMapID and GetQuestUiMapID(questID, ignoreWaypoints)
    return map ~= 0 and map or nil
end

-- The client's plain answer can be a neighbouring zone on the way to the quest (its waypoint), so ask
-- for the quest's own map first, then the route's stop for it.
local function questMap(questID)
    local index = ns.Route.StopOf(questID)
    return clientMap(questID, true)
        or index and ns.Route.current.legs[index].cand.map
        or clientMap(questID)
        or ns.Zone.Here()
end

function Common.OpenQuest(questID)
    local QL = ns.QuestLog
    local i = QL.LogIndex(questID)
    if not i then ns.Print(L["that quest is no longer in your quest log."]); return false end
    -- Not its details page: only Blizzard's Lua opens that (see OpenMap). Nor is the quest selected,
    -- as the log's Abandon button acts on the selected quest, whichever one it shows.
    if C_Map and C_Map.OpenWorldMap then
        Common.OpenMap(questMap(questID))
        return true
    end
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

function Common.TickQuest(q)
    if ns.QuestLog.Track(q.questID) then
        if QuestWatch_Update then pcall(QuestWatch_Update) end
        ns.Print(L["ticked %s; it is back in the route."]:format(q.title))
        ns.Route.Plan("ticked a quest", { quiet = true })
        return true
    end
    ns.Print(L["could not tick %s. The game's quest tracker may be full: untick another quest, or turn off \"Skip quests unticked in the map's quest log\" (/qr config route)."]:format(q.title))
    return false
end

local function finisherLine(q)
    local f, code = ns.Stops.Finisher(q, nil)
    if not f then return nil, ns.Stops.REASON_TEXT[code] end
    local where = Common.ZoneName(f.cands[1])
    return where and L["%s, %s"]:format(f.name, where) or f.name
end

---@param q table { questID, title }
---@param opts table? { reason = why it is left out, clickable = bool }
function Common.QuestTooltip(tt, q, opts)
    local QL = ns.QuestLog
    local level = QL.Level(q.questID)
    tt:AddLine(q.title .. (level and ("  " .. Common.Colored("muted", L["level %d"]:format(level))) or ""))
    local objs = QL.InLog(q.questID) and QL.Objectives(q.questID, QL.LogIndex(q.questID)) or {}
    local ready = true
    for _, o in ipairs(objs) do
        if o.done then add(tt, "- " .. o.text, 0.5, 0.9, 0.5) else add(tt, "- " .. o.text); ready = false end
    end
    if not QL.InLog(q.questID) then
        add(tt, L["No longer in your quest log."], 0.7, 0.7, 0.7)
    elseif ready then
        add(tt, L["Ready to turn in."], unpack(COLOR.go))
    end
    local desc, summary = QL.Text(q.questID)
    if summary and summary ~= "" then add(tt, summary, 1, 0.82, 0) end
    if desc and desc ~= "" then
        if #desc > DESC_MAX then desc = desc:sub(1, DESC_MAX):gsub("%s+%S*$", "") .. " ..." end
        add(tt, desc, 0.75, 0.75, 0.75)
    end
    local fin, why = finisherLine(q)
    if fin then
        add(tt, L["Turn in to: %s"]:format(fin), 0.8, 0.8, 0.8)
    elseif why then
        add(tt, L["Its finisher can't be routed: %s."]:format(why), 1, 0.5, 0.3)
    else
        add(tt, L["QuestRunner's quest data doesn't say where this quest is turned in. The quest text above usually names the NPC."], 1, 0.5, 0.3)
    end
    local r = Common.RewardText(QL.Rewards(q.questID))
    if r ~= "" then add(tt, L["Rewards: %s"]:format(r)) end
    local stop = ns.Route.StopOf(q.questID)
    if ns.Route.userSkipped[q.questID] then
        add(tt, L["Skipped by you, so it is left out of the route."], unpack(COLOR.muted))
    elseif stop then
        because(tt, L["In the route at stop %d."]:format(stop))
    elseif QL.InLog(q.questID) and not QL.IsTracked(q.questID) and ns.Settings:Get("respectTracking") then
        add(tt, L["Unticked in the quest log, so it is left out of the route."], unpack(COLOR.muted))
    end
    if opts and opts.reason then add(tt, L["Not in the route: %s"]:format(opts.reason), 1, 0.5, 0.3) end
    if opts and opts.clickable then
        add(tt, L["Click: show its zone on the world map"], 0.5, 1, 0.5)
        add(tt, L["Right-click: more options"], 0.5, 1, 0.5)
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

-- Our own frame: RaidWarningFrame, where raid warnings show, belongs to Edit Mode, and a message
-- added from an addon taints it.
local banner
local function showBanner(text, r, g, b)
    if not banner then
        banner = CreateFrame("MessageFrame", nil, UIParent)
        banner:SetSize(800, 100)
        banner:SetPoint("TOP", 0, -182)
        banner:SetFrameStrata("HIGH")
        banner:SetFontObject("GameFontNormalHuge")
        banner:SetJustifyH("CENTER")
        banner:SetInsertMode("TOP")
        banner:SetTimeVisible(5)
        banner:SetFadeDuration(3)
        banner:EnableMouse(false)
    end
    banner:AddMessage(text, r, g, b)
end

---@param kind "arrival"|"objective"|"complete"|"change"
function Common.Alert(kind, text, r, g, b)
    local S = ns.Settings
    if S:Get("alertSound") then playSound(kind) end
    r, g, b = r or 1, g or 0.82, b or 0
    if S:Get("alertBanner") then
        showBanner(text, r, g, b)
    else
        ns.Print(text)
    end
end
