-- Reads the quest log: quests ready to turn in, open quests and their objectives, quest rewards
-- (XP and money), quest text and level, and quest items; ticks (tracks) quests. Works on both the
-- classic quest-log API and C_QuestLog.
--
-- Live objective progress (QL.ObjectiveNow) is asked for by the arrow, tracker, tooltips and
-- nameplates many times a second, so it is read once and kept until the quest log changes:
-- QL.version counts those changes, for callers that keep results of their own.
local _, ns = ...

local QL = {}
ns.QuestLog = QL

QL.version = 0
local nowCache = {} -- questID -> objectives as QL.Objectives gives them, or false (not in the log)

---Forgets what was read from the quest log; called when the game says it changed.
function QL.Changed()
    wipe(nowCache)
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

-- Whether the quest is ticked (tracked) in the quest log, e.g. the world map's quest sidebar.
local function isTracked(i, questID)
    if C_QuestLog and C_QuestLog.GetQuestWatchType then
        return C_QuestLog.GetQuestWatchType(questID) ~= nil
    end
    if IsQuestWatched then return IsQuestWatched(i) and true or false end
    return true
end

---@return table[] ready list of { questID, title } to route
---@return table<number, boolean> readySet
---@return table[] hidden ready quests left out because they are unticked in the quest log
---@param force table? { [questId] = true }: quests routed even when unticked (the dungeon goal's)
function QL.GetReady(force)
    local ready, set, hidden = {}, {}, {}
    local respect = ns.Settings:Get("respectTracking")
    local seen = {}
    for i = 1, numEntries() do
        local title, isHeader, isComplete, questID = entry(i)
        if title and not isHeader and questID and questID > 0 and not seen[questID] then
            seen[questID] = true
            local isReady = (isComplete == 1) or (isComplete ~= -1 and objectiveCount(i, questID) == 0)
            if isReady then
                local q = { questID = questID, title = title }
                if respect and not (force and force[questID]) and not isTracked(i, questID) then
                    hidden[#hidden + 1] = q
                else
                    set[questID] = true
                    ready[#ready + 1] = q
                end
            end
        end
    end
    table.sort(ready, function(a, b) return a.questID < b.questID end)
    table.sort(hidden, function(a, b) return a.questID < b.questID end)
    return ready, set, hidden
end

-- Open quests and their objectives ------------------------------------------------------

-- Quest tags (as the game reports them): elite/group, PvP, raid, dungeon, raid (10/25).
local GROUP_TAGS = { [1] = "elite or group quest", [41] = "PvP quest", [62] = "raid quest", [81] = "dungeon quest",
    [88] = "raid quest", [89] = "raid quest" }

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
    if tag and GROUP_TAGS[tag] then return GROUP_TAGS[tag] end
    local suggested
    if GetQuestLogTitle then
        suggested = select(3, GetQuestLogTitle(i))
    elseif C_QuestLog and C_QuestLog.GetInfo then
        local info = C_QuestLog.GetInfo(i)
        suggested = info and info.suggestedGroup
    end
    if (tonumber(suggested) or 0) > 1 then return "group quest (" .. suggested .. " players)" end
    return nil
end

local groupCache = {} -- questID -> reason or false: a quest's tags and group size never change
local function groupReason(i, questID)
    local c = groupCache[questID]
    if c == nil then
        c = readGroupReason(i, questID) or false
        groupCache[questID] = c
    end
    return c or nil
end

---Objectives of a quest as the quest log shows them right now.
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
            local have, need = (text or ""):match("(%d+)%s*/%s*(%d+)")
            out[j] = { index = j, text = text or "", type = kind, done = finished and true or false,
                have = tonumber(have) or (finished and 1 or 0), need = tonumber(need) or 1 }
        end
    end
    return out
end

---Short name of an objective for lists: "Gnoll Paw" from "Gnoll Paw: 3/8".
function QL.ObjectiveName(text)
    local name = (text or ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
    name = name:gsub("^%d+%s*/%s*%d+%s*", "")
    if name == "" then name = text or "?" end
    return name
end

local logIndexOf = {}

---Quests in the log that are not ready yet and not failed, with their unfinished objectives.
---@return table[] open { questID, title, logIndex, group = reason|nil, objectives = {...} }
---@return table[] hidden open quests left out because they are unticked
---@param force table? { [questId] = true }: quests routed even when unticked (the dungeon goal's)
function QL.GetOpen(force)
    local open, hidden = {}, {}
    local respect = ns.Settings:Get("respectTracking")
    local seen = {}
    wipe(logIndexOf)
    for i = 1, numEntries() do
        local title, isHeader, isComplete, questID = entry(i)
        if title and not isHeader and questID and questID > 0 and not seen[questID] then
            seen[questID] = true
            logIndexOf[questID] = i
            if isComplete ~= 1 and isComplete ~= -1 and objectiveCount(i, questID) > 0 then
                local q = { questID = questID, title = title, logIndex = i, group = groupReason(i, questID),
                    objectives = QL.Objectives(questID, i) }
                if respect and not (force and force[questID]) and not isTracked(i, questID) then
                    hidden[#hidden + 1] = q
                else
                    open[#open + 1] = q
                end
            end
        end
    end
    table.sort(open, function(a, b) return a.questID < b.questID end)
    return open, hidden
end

local function findLogIndex(questID)
    for i = 1, numEntries() do
        local title, isHeader, _, id = entry(i)
        if title and not isHeader and id == questID then
            logIndexOf[questID] = i
            return i
        end
    end
    return nil
end

---Quest log index of a quest, or nil when it is not in the log.
function QL.LogIndex(questID)
    if QL.InLog(questID) then return logIndexOf[questID] end
    return nil
end

---True when the quest is in the quest log.
function QL.InLog(questID)
    local i = logIndexOf[questID]
    if i then
        local _, isHeader, _, id = entry(i)
        if id == questID and not isHeader then return true end
    end
    return findLogIndex(questID) ~= nil
end

---Every quest in the log (ready, open or failed) as a set, and how many there are.
---@return table<number, boolean> set, number count
function QL.InLogSet()
    local set, n = {}, 0
    for i = 1, numEntries() do
        local title, isHeader, _, questID = entry(i)
        if title and not isHeader and questID and questID > 0 and not set[questID] then
            set[questID] = true
            n = n + 1
        end
    end
    return set, n
end

---Live progress of one objective (for the tracker), or nil when the quest is gone. Read once per
---quest log change; the result is shared, so callers must not change it.
function QL.ObjectiveNow(questID, index)
    local objs = nowCache[questID]
    if objs == nil then
        objs = QL.InLog(questID) and QL.Objectives(questID, logIndexOf[questID]) or false
        nowCache[questID] = objs
    end
    return objs and objs[index] or nil
end

---Signature of what the route depends on in open quests: which objectives are still unfinished.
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

---Signature including progress counts, to refresh displays when a kill counts.
function QL.ProgressSignature(open)
    local parts = {}
    for _, q in ipairs(open) do
        for _, ob in ipairs(q.objectives) do parts[#parts + 1] = q.questID .. "." .. ob.index .. "=" .. ob.have end
    end
    return table.concat(parts, ",")
end

---Stable signature of a ready list, to detect changes cheaply.
function QL.Signature(ready)
    local ids = {}
    for i, q in ipairs(ready) do ids[i] = q.questID end
    return table.concat(ids, ",")
end

-- Rewards ---------------------------------------------------------------------------------

local rewardCache = {} -- questID -> { xp, money }; cleared on level-up (XP scales with level)

-- Classic API: the reward functions read the selected quest (and may ignore a quest ID argument),
-- so select it briefly and restore the player's selection. Never while the quest log window is
-- open, where that would visibly move the selection. Called without arguments, the newer API also
-- reads the selected quest, so this is right with either.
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

---XP and money a quest in the log gives when turned in (0 when unknown).
---@return number xp, number money (copper)
function QL.Rewards(questID)
    local r = rewardCache[questID]
    if r then return r[1], r[2] end
    local xp, money
    if SelectQuestLogEntry and GetQuestLogSelection then
        local i = QL.LogIndex(questID)
        if not i then return 0, 0 end
        local ok, x, m = pcall(selectionRewards, i)
        if not ok or x == nil then return 0, 0 end -- try again later; don't cache
        xp, money = x, m
    else
        xp, money = idRewards(questID)
    end
    xp, money = tonumber(xp) or 0, tonumber(money) or 0
    rewardCache[questID] = { xp, money }
    return xp, money
end

---Sum of rewards over a list of quests ({ questID } tables).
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
-- Also fires for every party member's log: only yours matters.
ns.RegisterEvent("UNIT_QUEST_LOG_CHANGED", function(_, unit) if unit == "player" then QL.Changed() end end)

-- Quest items -----------------------------------------------------------------------------

---The usable item a quest gives you (the quest log's item button), or nil.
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

---The quest's text as the quest log shows it: its description and the short objectives summary
---("Bring 8 Wolf Pelts to Marshal Dughan in Goldshire."). nil when it can't be read right now.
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

---The quest's level, or nil.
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

---True when the quest is ticked (tracked) in the quest log.
function QL.IsTracked(questID)
    local i = QL.LogIndex(questID)
    if not i then return false end
    return isTracked(i, questID)
end

---Ticks (tracks) a quest. Returns true when it is tracked afterwards; false when the game refused,
---for example because its watch list is full.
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
