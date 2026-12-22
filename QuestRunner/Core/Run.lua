-- The current run: what you have finished and earned since the route appeared, for the tracker and the
-- summary at its end.
local _, ns = ...

local Run = {}
ns.Run = Run

local QL = ns.QuestLog

-- Progress of the current run: from a route appearing until it is empty, or a /reload.
-- done: oldest first, { key, name, quests = {titles}, objective?, questID?, at }. Times are GetTime().
local KEEP_DONE = 10 -- more than the tracker shows (UI/Tracker.lua MAX_DONE)
Run.progress = { done = {}, doneKeys = {}, turnedIn = 0, objectives = 0, xp = 0, money = 0,
    startedAt = nil, planned = 0 }

local running = false

---Starts or ends the run as the route changes; Route calls it with the new route in place.
---@param unsettled boolean? an empty route doesn't end the run yet
---@return table? summary for ROUTE_COMPLETE, when this ends a run in which something was done
function Run.Follow(route, unsettled)
    local P = Run.progress
    if route and #route.legs > 0 then
        if not running then
            running = true
            wipe(P.done)
            wipe(P.doneKeys)
            P.turnedIn, P.objectives, P.xp, P.money = 0, 0, 0, 0
            P.startedAt, P.planned = GetTime(), ns.Legs.RemainingTime()
        end
        return nil
    end
    if unsettled then return nil end
    local ended = running
    running = false
    if not (ended and route and P.turnedIn + P.objectives > 0) then return nil end
    return { quests = P.turnedIn, objectives = P.objectives, xp = P.xp, money = P.money,
        elapsed = GetTime() - P.startedAt, planned = P.planned }
end

local function addDone(entry)
    local done = Run.progress.done
    done[#done + 1] = entry
    if #done > KEEP_DONE then table.remove(done, 1) end
end

local function stopFor(r, questID)
    for _, leg in ipairs(r.legs) do
        for _, q in ipairs(leg.stop.quests) do
            if q.questID == questID then return leg.stop, q end
        end
    end
end

-- Quests the route didn't hold still count towards the run. Outside a run nothing is counted, so a
-- finished run's totals stay as its summary said.
function Run.RecordTurnIn(questID, xp, money)
    local r = ns.Route.current
    if not (questID and running) then return end
    local P = Run.progress
    local cx, cm = QL.Rewards(questID)
    P.turnedIn = P.turnedIn + 1
    P.xp = P.xp + ((tonumber(xp) or 0) > 0 and xp or cx)
    P.money = P.money + ((tonumber(money) or 0) > 0 and money or cm)
    local stop, q = stopFor(r, questID)
    if stop then
        local last = P.done[#P.done]
        if not (last and last.key == stop.key) then
            last = { key = stop.key, name = stop.name, quests = {} }
            addDone(last)
        end
        last.quests[#last.quests + 1] = q.title
        last.at = GetTime()
    end
    ns.Fire("PROGRESS_UPDATED")
end

---Counts the route's objectives finished since the last call.
function Run.RecordObjectives()
    local r = ns.Route.current
    if not r then return end
    local P = Run.progress
    for _, leg in ipairs(r.legs) do
        local st = leg.stop
        if st.kind == "objective" and not P.doneKeys[st.key] then
            local now = QL.ObjectiveNow(st.quest.questID, st.objIndex)
            if now and now.done then
                P.doneKeys[st.key] = true
                P.objectives = P.objectives + 1
                local entry = { key = st.key, name = st.name, quests = { st.quest.title }, objective = true,
                    questID = st.quest.questID, at = GetTime() }
                addDone(entry)
                ns.Fire("OBJECTIVE_DONE", entry)
            end
        end
    end
end

---@return number turnedIn, number questsLeft, number objectivesDone, number objectivesLeft
function Run.Counts()
    local leftQ, leftO = 0, 0
    local r = ns.Route.current
    if r then
        for _, leg in ipairs(r.legs) do
            if leg.stop.kind == "objective" then leftO = leftO + 1 else leftQ = leftQ + #leg.stop.quests end
        end
    end
    return Run.progress.turnedIn, leftQ, Run.progress.objectives, leftO
end
