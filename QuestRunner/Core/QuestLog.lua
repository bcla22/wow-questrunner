-- Reads the quest log, on both the classic API and C_QuestLog. Objective progress is cached until
-- the log changes; QL.version counts those changes.
local _, ns = ...
local L = ns.L

local QL = {}
ns.QuestLog = QL

QL.version = 0
local nowCache = {} -- questID -> objectives as QL.Objectives gives them, or false (not in the log)
local logIndexOf = {}
local snapshot, snapshotAt -- see questsNow

function QL.Changed()
    wipe(nowCache)
    snapshot = nil
    QL.version = QL.version + 1
end

local function numEntries()
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
        return C_QuestLog.GetNumQuestLogEntries() or 0
    end
    return (GetNumQuestLogEntries()) or 0
end

---@return string? title, boolean isHeader, number? isComplete (1 / -1 / nil), number? questID
local function entry(i)
    if GetQuestLogTitle then
        local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
        return title, isHeader and true or false, isComplete, questID
    end
    local info = C_QuestLog.GetInfo(i)
    if not info then return nil, false end
    if info.isHeader then return info.title, true end
    local complete
    if C_QuestLog.IsFailed and C_QuestLog.IsFailed(info.questID) then
        complete = -1
    elseif C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID) then
        complete = 1
    end
    return info.title, false, complete, info.questID
end

local function objectiveCount(i, questID)
    if GetNumQuestLeaderBoards then
        local n = GetNumQuestLeaderBoards(i)
        if n then return n end
    end
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local objs = C_QuestLog.GetQuestObjectives(questID)
        return objs and #objs or 0
    end
    return 0
end

local function isTracked(i, questID)
    if C_QuestLog and C_QuestLog.GetQuestWatchType then
        return C_QuestLog.GetQuestWatchType(questID) ~= nil
    end
    if IsQuestWatched then return IsQuestWatched(i) and true or false end
    return true
end

-- The log's quests, { index, title, complete, questID, open } in log order: open ones still have
-- objectives to do. Several readers want them for the same event, so they are kept for that frame
-- only (GetTime doesn't move within one), and never outlive a change the client sent no event for.
local function questsNow()
    local now = GetTime()
    if snapshot and snapshotAt == now then return snapshot end
    local list = {}
    wipe(logIndexOf)
    for i = 1, numEntries() do
        local title, isHeader, complete, questID = entry(i)
        if title and not isHeader and questID and questID > 0 and not logIndexOf[questID] then
            logIndexOf[questID] = i
            list[#list + 1] = { index = i, title = title, complete = complete, questID = questID,
                open = complete ~= 1 and complete ~= -1 and objectiveCount(i, questID) > 0 }
        end
    end
    snapshot, snapshotAt = list, now
    return list
end

local function byQuestID(a, b) return a.questID < b.questID end

---@return table[] ready list of { questID, title } to route
---@return table<number, boolean> readySet
---@return table[] hidden ready quests left out because they are unticked in the quest log
---@param force table? { [questId] = true }: quests routed even when unticked
function QL.GetReady(force)
    local ready, set, hidden = {}, {}, {}
    local respect = ns.Settings:Get("respectTracking")
    for _, e in ipairs(questsNow()) do
        local questID = e.questID
        if not e.open and e.complete ~= -1 then
            local q = { questID = questID, title = e.title }
            if respect and not (force and force[questID]) and not isTracked(e.index, questID) then
                hidden[#hidden + 1] = q
            else
                set[questID] = true
                ready[#ready + 1] = q
            end
        end
    end
    table.sort(ready, byQuestID)
    table.sort(hidden, byQuestID)
    return ready, set, hidden
end

-- Open quests and their objectives ------------------------------------------------------

local GROUP_TAGS = { [1] = "elite", [41] = "pvp", [62] = "raid", [81] = "dungeon", [88] = "raid", [89] = "raid" }
local GROUP_TEXT = {
    elite = L["elite or group quest"],
    pvp = L["PvP quest"],
    raid = L["raid quest"],
    dungeon = L["dungeon quest"],
    size = L["group quest (%d players)"],
}

function QL.GroupText(group)
    local text = group and GROUP_TEXT[group.kind]
    return text and text:format(group.size or 0) or ""
end

local function readGroupReason(i, questID)
    local tag
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questID)
        if ok and type(info) == "table" then tag = info.tagID end
    end
    if not tag and GetQuestTagInfo then
        local ok, id = pcall(GetQuestTagInfo, questID)
        if ok then tag = id end
    end
    if tag and GROUP_TAGS[tag] then return { kind = GROUP_TAGS[tag] } end
    local suggested
    if GetQuestLogTitle then
        suggested = select(3, GetQuestLogTitle(i))
    elseif C_QuestLog and C_QuestLog.GetInfo then
        local info = C_QuestLog.GetInfo(i)
        suggested = info and info.suggestedGroup
    end
    if (tonumber(suggested) or 0) > 1 then return { kind = "size", size = tonumber(suggested) } end
    return nil
end

local groupCache = {} -- questID -> { kind, size } or false: a quest's tags and group size never change
local function groupReason(i, questID)
    local c = groupCache[questID]
    if c == nil then
        c = readGroupReason(i, questID) or false
        groupCache[questID] = c
    end
    return c or nil
end

---@return table[] { index, text, type, done, have, need }
function QL.Objectives(questID, logIndex)
    local out = {}
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local objs = C_QuestLog.GetQuestObjectives(questID)
        if objs and #objs > 0 then
            for j, o in ipairs(objs) do
                out[j] = { index = j, text = o.text or "", type = o.type, done = o.finished and true or false,
                    have = o.numFulfilled or 0, need = o.numRequired or 1 }
            end
            return out
        end
    end
    if GetQuestLogLeaderBoard and logIndex then
        for j = 1, (GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(logIndex) or 0) do
            local text, kind, finished = GetQuestLogLeaderBoard(j, logIndex)
            local have, need = ns.Util.ObjectiveCounts(text)
            out[j] = { index = j, text = text or "", type = kind, done = finished and true or false,
                have = have or (finished and 1 or 0), need = need or 1 }
        end
    end
    return out
end

---Quests in the log that are not ready yet and not failed, with their unfinished objectives.
---@return table[] open { questID, title, logIndex, group = { kind, size }|nil (see QL.GroupText), objectives = {...} }
---@return table[] hidden open quests left out because they are unticked
---@param force table? { [questId] = true }: quests routed even when unticked
function QL.GetOpen(force)
    local open, hidden = {}, {}
    local respect = ns.Settings:Get("respectTracking")
    for _, e in ipairs(questsNow()) do
        if e.open then
            local i, questID = e.index, e.questID
            local q = { questID = questID, title = e.title, logIndex = i, group = groupReason(i, questID),
                objectives = QL.Objectives(questID, i) }
            nowCache[questID] = q.objectives
            if respect and not (force and force[questID]) and not isTracked(i, questID) then
                hidden[#hidden + 1] = q
            else
                open[#open + 1] = q
            end
        end
    end
    table.sort(open, byQuestID)
    return open, hidden
end

function QL.LogIndex(questID)
    questsNow()
    return logIndexOf[questID]
end

function QL.InLog(questID) return QL.LogIndex(questID) ~= nil end

---@return table<number, boolean> set, number count
function QL.InLogSet()
    local set, list = {}, questsNow()
    for _, e in ipairs(list) do set[e.questID] = true end
    return set, #list
end

---The result is cached and shared, so callers must not change it.
function QL.ObjectiveNow(questID, index)
    local objs = nowCache[questID]
    if objs == nil then
        local i = QL.LogIndex(questID)
        objs = i and QL.Objectives(questID, i) or false
        nowCache[questID] = objs
    end
    return objs and objs[index] or nil
end

---Progress counts are left out, so a kill does not re-plan; finishing an objective does.
function QL.OpenSignature(open)
    local parts = {}
    for _, q in ipairs(open) do
        local o = {}
        for _, ob in ipairs(q.objectives) do if not ob.done then o[#o + 1] = ob.index end end
        parts[#parts + 1] = q.questID .. ":" .. table.concat(o, ".")
    end
    return table.concat(parts, ",")
end

function QL.ProgressSignature(open)
    local parts = {}
    for _, q in ipairs(open) do
        for _, ob in ipairs(q.objectives) do parts[#parts + 1] = q.questID .. "." .. ob.index .. "=" .. ob.have end
    end
    return table.concat(parts, ",")
end

function QL.Signature(ready)
    local ids = {}
    for i, q in ipairs(ready) do ids[i] = q.questID end
    return table.concat(ids, ",")
end

-- Rewards ---------------------------------------------------------------------------------

local rewardCache = {} -- questID -> { xp, money }; cleared on level-up (XP scales with level)

-- The classic reward functions read the selected quest (and may ignore a quest ID argument), so
-- select it briefly. Never while the quest log window is open, where that would visibly move.
local function selectionRewards(logIndex)
    if QuestLogFrame and QuestLogFrame.IsShown and QuestLogFrame:IsShown() then return nil end
    local prev = GetQuestLogSelection()
    SelectQuestLogEntry(logIndex)
    local xp = GetQuestLogRewardXP and GetQuestLogRewardXP() or 0
    local money = GetQuestLogRewardMoney and GetQuestLogRewardMoney() or 0
    if prev and prev > 0 then SelectQuestLogEntry(prev) end
    return xp, money
end

local function idRewards(questID)
    local xp, money = 0, 0
    if GetQuestLogRewardXP then
        local ok, v = pcall(GetQuestLogRewardXP, questID)
        if ok and type(v) == "number" then xp = v end
    end
    if GetQuestLogRewardMoney then
        local ok, v = pcall(GetQuestLogRewardMoney, questID)
        if ok and type(v) == "number" then money = v end
    end
    return xp, money
end

---@return number xp, number money (copper)
function QL.Rewards(questID)
    local r = rewardCache[questID]
    if r then return r[1], r[2] end
    local xp, money
    if SelectQuestLogEntry and GetQuestLogSelection then
        local i = QL.LogIndex(questID)
        if not i then return 0, 0 end
        local ok, x, m = pcall(selectionRewards, i)
        if not ok or x == nil then
            -- Unreadable while the quest log window is open. Weighing by XP takes Questie's
            -- number for now (not cached), so looking at the log doesn't change the route.
            local fallback = ns.Settings:Experiment("xpWeighting") and ns.QuestData.QuestXP(questID)
            return fallback or 0, 0
        end
        xp, money = x, m
    else
        xp, money = idRewards(questID)
    end
    xp, money = tonumber(xp) or 0, tonumber(money) or 0
    rewardCache[questID] = { xp, money }
    return xp, money
end

function QL.RewardsOf(quests)
    local xp, money = 0, 0
    for _, q in ipairs(quests or {}) do
        local x, m = QL.Rewards(q.questID)
        xp, money = xp + x, money + m
    end
    return xp, money
end

function QL.ClearRewardCache()
    wipe(rewardCache)
end

ns.RegisterEvent("PLAYER_LEVEL_UP", function() QL.ClearRewardCache() end)

-- Registered as the file loads, so these run before any module's own handler of the same event.
for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN",
    "QUEST_WATCH_LIST_CHANGED" }) do
    ns.RegisterEvent(event, QL.Changed)
end
ns.RegisterPlayerEvent("UNIT_QUEST_LOG_CHANGED", QL.Changed)

-- Quest items -----------------------------------------------------------------------------

---@return table? { link, icon, logIndex, itemID }
function QL.SpecialItem(questID)
    if not GetQuestLogSpecialItemInfo then return nil end
    local i = QL.LogIndex(questID)
    if not i then return nil end
    local ok, link, icon = pcall(GetQuestLogSpecialItemInfo, i)
    if not ok or not link then return nil end
    local id = tonumber(tostring(link):match("item:(%d+)"))
    return { link = link, icon = icon, logIndex = i, itemID = id }
end

-- Quest text, level and tracking ---------------------------------------------------------------

local textCache = {} -- questID -> { description, objectivesText }

---nil when it can't be read right now.
---@return string? description, string? objectivesText
function QL.Text(questID)
    local c = textCache[questID]
    if c then return c[1], c[2] end
    if not GetQuestLogQuestText then return nil end
    local i = QL.LogIndex(questID)
    if not i then return nil end
    local ok, desc, obj
    if SelectQuestLogEntry and GetQuestLogSelection then
        -- Classic: reads the selected quest; see selectionRewards.
        if QuestLogFrame and QuestLogFrame.IsShown and QuestLogFrame:IsShown() then return nil end
        ok, desc, obj = pcall(function()
            local prev = GetQuestLogSelection()
            SelectQuestLogEntry(i)
            local d, o = GetQuestLogQuestText()
            if prev and prev > 0 then SelectQuestLogEntry(prev) end
            return d, o
        end)
    else
        ok, desc, obj = pcall(GetQuestLogQuestText, i)
    end
    if not ok or (not desc and not obj) then return nil end
    textCache[questID] = { desc, obj }
    return desc, obj
end

function QL.Level(questID)
    local i = QL.LogIndex(questID)
    if not i then return nil end
    if GetQuestLogTitle then
        local _, level = GetQuestLogTitle(i)
        return tonumber(level)
    end
    local info = C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetInfo(i)
    return info and tonumber(info.level) or nil
end

function QL.IsTracked(questID)
    local i = QL.LogIndex(questID)
    if not i then return false end
    return isTracked(i, questID)
end

---False when the game refused, e.g. because its watch list is full.
function QL.Track(questID)
    local i = QL.LogIndex(questID)
    if not i then return false end
    if C_QuestLog and C_QuestLog.AddQuestWatch then
        pcall(C_QuestLog.AddQuestWatch, questID)
    elseif AddQuestWatch then
        pcall(AddQuestWatch, i)
    end
    return isTracked(i, questID)
end
