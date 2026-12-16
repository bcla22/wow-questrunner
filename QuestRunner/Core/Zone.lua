-- The zone goal: pickups for one zone's quests in a level range, on top of the normal route.
-- Saved per character in QuestRunnerCharDB.zone = { map = uiMapId }; fires GOAL_CHANGED.
local _, ns = ...
local L = ns.L

local Zone = {}
ns.Zone = Zone

local GREY_RANGE = 5        -- levels below yours before a quest turns grey, when the client can't say
local TAGS_WAIT = 2         -- s: for the client to load quests whose tags it didn't have
Zone.LIST_MAX = 12          -- zones offered in the menu besides the one you're in

Zone.state = nil            -- the last plan's zone state (see Zone.Build), for the UI

local Goal

---The saved goal { map }, or nil.
function Zone.Get()
    local z = QuestRunnerCharDB and QuestRunnerCharDB.zone
    if type(z) == "table" and type(z.map) == "number" then return z end
    return nil
end

function Zone.Name(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or L["zone %d"]:format(map or 0)
end

---The zone you're in, as a uiMapId (a cave or a town's own map counts as the zone around it).
function Zone.Here()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    return map and ns.QuestData.ZoneMap(map)
end

---The zone you're in, or nil where the map is a whole continent's (at sea) and says nothing.
function Zone.Standing()
    local here = Zone.Here()
    local info = here and C_Map.GetMapInfo and C_Map.GetMapInfo(here)
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    if info and info.mapType and info.mapType < zoneType then return nil end
    return here
end

-- Levels -------------------------------------------------------------------------------------

local function greyRange()
    if C_QuestLog and C_QuestLog.GetTrivialRange then
        local ok, n = pcall(C_QuestLog.GetTrivialRange)
        if ok and type(n) == "number" then return n end
    end
    if UnitQuestTrivialLevelRange then
        local ok, n = pcall(UnitQuestTrivialLevelRange, "player")
        if ok and type(n) == "number" then return n end
    end
    return GREY_RANGE
end

---The quest levels the zone goal takes: low, high (low nil: any).
function Zone.Levels(level)
    local S = ns.Settings
    local below = S:Get("zoneBelow")
    local low
    if below == "green" then low = level - greyRange()
    elseif below ~= "all" then low = level - tonumber(below) end
    return low, level + S:Get("zoneAbove")
end

-- Evaluation ---------------------------------------------------------------------------------

local function levelOf(info)
    return info.questLevel and info.questLevel > 0 and info.questLevel or info.level
end

local function friendlyGiver(info)
    if #info.objectStarters > 0 then return true end
    for _, id in ipairs(info.npcStarters) do
        local npc = ns.Data.npcs[id]
        if npc and ns.Stops.Friendly(npc[2]) then return true end
    end
    return false
end

-- A kind of quest the zone goal leaves out.
local function excluded(kinds)
    return kinds.repeatable or kinds.dungeon or kinds.raid or kinds.pvp
        or (kinds.group and ns.Settings:Get("objectiveSkipGroup"))
end

-- Why a quest is left out, as a Goal reason, or nil if it can be taken now. A quest that isn't for
-- you (another race, an earlier quest to do, out of range) gives false: not worth listing.
local function whyNot(id, info, player, low, high)
    local ql = levelOf(info)
    if (low and ql < low) or ql > high or info.level > player.level then return false end
    if #info.npcStarters == 0 and #info.objectStarters == 0 then return false end
    if not (Goal.OpenTo(player, info) and friendlyGiver(info)) then return false end
    if excluded((ns.QuestData.QuestKinds(id))) then return false end
    if ns.QuestData.IsDoable(id) == false then return false end
    if ns.Route.userSkipped[id] then return Goal.Reason("skipped") end
    if ns.Route.notOffered[id] then return Goal.Reason("notoffered") end
    return nil
end

local function leave(state, id, info, why)
    state.left[#state.left + 1] = { questID = id, title = info.name, reason = Goal.ReasonText(why) }
end

-- { map, loading, have, pickups = {questIds}, force = { [questId] = true }, left = { {questID, title,
-- reason} }, low, high (the level range), levelLow, levelHigh (of the pickups) }
local function evaluate(map, player)
    local state = { map = map, have = 0, pickups = {}, force = {}, left = {} }
    local low, high = Zone.Levels(player.level)
    state.low, state.high = low, high
    local list = ns.QuestData.ZoneQuests(map)
    if not list then
        state.loading = true
        return state
    end
    -- Out of range by the index alone: no need to read the quest.
    local lo2 = low and (low - 1) or -math.huge
    for _, id in ipairs(list) do
        if player.inLog[id] then
            state.force[id] = true
            state.have = state.have + 1
        else
            local ql = ns.QuestData.ZoneQuestLevel(id)
            if (not ql or (ql >= lo2 and ql <= high + 1)) and not Goal.Completed(id) then
                local info = ns.Data.questInfo[id]
                if info then
                    local why = whyNot(id, info, player, low, high)
                    if why == nil then
                        state.pickups[#state.pickups + 1] = id
                        local l = levelOf(info)
                        if not state.levelLow or l < state.levelLow then state.levelLow = l end
                        if not state.levelHigh or l > state.levelHigh then state.levelHigh = l end
                    elseif why then
                        leave(state, id, info, why)
                    end
                end
            end
        end
    end
    return state
end

local function dist2(c, px, py, pinst)
    if not px or c.inst ~= pinst then return math.huge end
    return (c.x - px) ^ 2 + (c.y - py) ^ 2
end

-- { [map] = { total, levelLow, levelHigh } }, until the next plan or a change in listKey (what else
-- it depends on: no plan has to follow a level gained or a quest taken).
local listCache, listKey

-- Pickups the client hasn't loaded may be elite, dungeon, ... quests: ask for them, and plan again
-- if one is.
local function checkUnloaded(pickups)
    local asked = {}
    for _, id in ipairs(pickups) do
        local _, known = ns.QuestData.QuestKinds(id)
        if not known and ns.QuestData.RequestQuest(id) then asked[#asked + 1] = id end
    end
    if #asked == 0 then return end
    ns.After(TAGS_WAIT, function()
        if not (Zone.Get() and ns.Settings:Get("enabled")) then return end
        for _, id in ipairs(asked) do
            if excluded((ns.QuestData.QuestKinds(id))) then ns.Route.PlanAfterTalk("quest tags read"); return end
        end
    end)
end

---The goal's state and pickup stops for the planner. `taken`: quests the dungeon goal already picks
---up; `used`: quest log slots its pickups take.
function Zone.Build(px, py, pinst, player, taken, used)
    listCache = nil
    local z = Zone.Get()
    if not (z and ns.QuestData.ready) then
        Zone.state = nil
        return nil, {}
    end
    local state = evaluate(z.map, player)
    state.name, state.inLog, state.planned = Zone.Name(z.map), player.inLog, 0
    Zone.state = state
    if state.loading then return state, {} end
    checkUnloaded(state.pickups)

    local places = {}
    for _, id in ipairs(state.pickups) do
        if not (taken and taken[id]) then
            local info = ns.Data.questInfo[id]
            local place, whyCode = ns.Stops.Entities(info.npcStarters, info.objectStarters, pinst)
            local cands, near = {}, math.huge
            for _, c in ipairs(place and place.cands or {}) do
                if ns.QuestData.ZoneMap(c.map) == z.map and not c.dungeon then
                    cands[#cands + 1] = c
                    near = math.min(near, dist2(c, px, py, pinst))
                end
            end
            if #cands > 0 then
                places[#places + 1] = { id = id, info = info, place = place, cands = cands, near = near }
            else
                leave(state, id, info, whyCode and Goal.Reason("place", whyCode) or Goal.Reason("nogiver"))
            end
        end
    end
    -- More quests than the quest log holds: the nearest first.
    table.sort(places, function(a, b)
        if a.near ~= b.near then return a.near < b.near end
        return a.id < b.id
    end)
    local free = Goal.LogSize() - player.count - (used or 0)
    local byKey, stops = {}, {}
    for _, p in ipairs(places) do
        if free <= 0 then
            state.logFull = true
            leave(state, p.id, p.info, Goal.Reason("logfull"))
        else
            free = free - 1
            state.planned = state.planned + 1
            local stop = byKey[p.place.key]
            if not stop then
                stop = { kind = "pickup", key = "z" .. p.place.key, fkey = p.place.key, name = p.place.name,
                    isObject = p.place.isObject, quests = {}, pickups = {}, cands = p.cands, zoneGoal = state.name }
                byKey[p.place.key] = stop
                stops[#stops + 1] = stop
            end
            stop.pickups[#stop.pickups + 1] = { questID = p.id, title = p.info.name, pickup = true }
        end
    end
    -- Nothing to take or finish: the zone is done. Quests only held back (skipped, not offered)
    -- keep the goal, so the tracker can list them, and so do those the dungeon goal picks up.
    state.nothing = #state.pickups == 0 and state.have == 0 and #state.left == 0
    return state, stops
end

---Zones with quests for you, the one you're in first, then by level. Each entry is { map, name,
---total, levelLow, levelHigh, here }.
function Zone.List()
    local all = ns.QuestData.AllZoneQuests()
    local out = {}
    if not (all and ns.QuestData.ready) then return out end
    local player = Goal.NewPlayer()
    local low, high = Zone.Levels(player.level)
    local ids = {}
    for id in pairs(player.inLog) do ids[#ids + 1] = id end
    table.sort(ids)
    local key = strjoin("|", tostringall(table.concat(ids, ","), player.level, low, high,
        ns.Settings:Get("objectiveSkipGroup")))
    if not listCache or listKey ~= key then
        listCache, listKey = {}, key
        for map in pairs(all) do
            local st = evaluate(map, player)
            listCache[map] = { total = #st.pickups, levelLow = st.levelLow, levelHigh = st.levelHigh }
        end
    end
    local here = Zone.Here()
    local current = Zone.Get()
    for map, e in pairs(listCache) do
        if e.total > 0 or map == here or (current and current.map == map) then
            out[#out + 1] = { map = map, name = Zone.Name(map), total = e.total, levelLow = e.levelLow,
                levelHigh = e.levelHigh, here = map == here }
        end
    end
    table.sort(out, function(a, b)
        if a.here ~= b.here then return a.here end
        local al, bl = a.levelLow or 999, b.levelLow or 999
        if al ~= bl then return al < bl end
        return a.name < b.name
    end)
    return out
end

function Zone.Label(e) return Goal.Label(e.name, e.levelLow, e.levelHigh) end

function Zone.Find(text)
    local list = {}
    for map in pairs(ns.QuestData.AllZoneQuests() or {}) do list[#list + 1] = { map = map, name = Zone.Name(map) } end
    return ns.Util.FindByName(list, text)
end

-- Starting and ending -----------------------------------------------------------------------

function Zone.Start(map)
    if not map then return false end
    local z = Zone.Get()
    if z and z.map == map then return false end
    QuestRunnerCharDB.zone = { map = map }
    Zone.state = nil -- another zone's, until the next plan (on a flight, not before landing)
    ns.Print(L["questing in %s: its quests in your level range are added to the route."]:format(Zone.Name(map)))
    ns.Fire("GOAL_CHANGED", "changed")
    return true
end

function Zone.Stop(why)
    local z = Zone.Get()
    if not z then return false end
    QuestRunnerCharDB.zone = nil
    Zone.state = nil
    ns.Print(why or L["stopped questing in %s."]:format(Zone.Name(z.map)))
    ns.Fire("GOAL_CHANGED", "cleared")
    return true
end

function Zone.Toggle(map)
    local z = Zone.Get()
    if z and z.map == map then return Zone.Stop() end
    return Zone.Start(map)
end

---The zone with the most quests for you, other than this one, on the same continent if any.
function Zone.Next(except)
    local _, _, pinst = ns.HBD:GetPlayerWorldPosition()
    local best, bestNear
    for _, e in ipairs(Zone.List()) do
        if e.map ~= except and e.total > 0 then
            local _, _, inst = ns.HBD:GetWorldCoordinatesFromZone(0.5, 0.5, e.map)
            local near = inst ~= nil and inst == pinst
            if not best or (near and not bestNear) or (near == bestNear and e.total > best.total) then
                best, bestNear = e, near
            end
        end
    end
    return best
end

function Zone.AfterPlan(state)
    local z = Zone.Get()
    if not (z and state) or z.map ~= state.map or state.loading or not state.nothing then return end
    local nextZone = Zone.Next(z.map)
    local why = L["nothing left to do in %s in your level range."]:format(state.name)
    if nextZone then
        why = why .. " " .. L["%s has %s for you: /qr zone %s, or pick it from the route menu."]:format(
            nextZone.name, ns.Util.Plural(nextZone.total, "quest"), nextZone.name)
    end
    Zone.Stop(why)
end

function Zone.Signature(inLog) return Goal.SignatureOf(Zone.state, inLog) end

-- Pickups the quest giver doesn't offer -------------------------------------------------------
-- Questie's data can list a quest an NPC doesn't give on this server. When you talk to a planned
-- quest giver and its full list of quests (by id) lacks one, that pickup is left out until /reload.

local function offeredByGossip()
    if not (C_GossipInfo and C_GossipInfo.GetAvailableQuests) then return nil end
    local set = {}
    for _, q in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
        if not (q.questID and q.questID > 0) then return nil end
        set[q.questID] = true
    end
    for _, q in ipairs(C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}) do
        if q.questID then set[q.questID] = true end
    end
    return set
end

local function offeredByGreeting()
    if not (GetNumAvailableQuests and GetAvailableQuestInfo) then return nil end
    local set = {}
    for i = 1, GetNumAvailableQuests() do
        local id = select(5, GetAvailableQuestInfo(i))
        if not (type(id) == "number" and id > 0) then return nil end
        set[id] = true
    end
    return set
end

local function hasId(list, id)
    for _, x in ipairs(list or {}) do if x == id then return true end end
    return false
end

local function checkOffers(offered)
    local npcId = ns.UnitNpcId("npc")
    local r = ns.Route.current
    if not (npcId and offered and r) then return end
    local player = Goal.NewPlayer()
    -- A grey quest may be hidden by the game's low-level filter, so its absence proves nothing.
    local grey = player.level - greyRange()
    local missing = {}
    for _, leg in ipairs(r.legs) do
        for _, q in ipairs(leg.stop.pickups or {}) do
            local info = ns.Data.questInfo[q.questID]
            if info and not offered[q.questID] and hasId(info.npcStarters, npcId)
                and not player.inLog[q.questID] and not ns.Route.notOffered[q.questID]
                -- Not one done, or closed by another quest taken, earlier in this conversation.
                and not Goal.Completed(q.questID) and Goal.OpenTo(player, info)
                and ns.QuestData.IsDoable(q.questID) ~= false and levelOf(info) >= grey then
                ns.Route.notOffered[q.questID] = true
                missing[#missing + 1] = q.title
            end
        end
    end
    if #missing > 0 then
        ns.Print(L["%s doesn't offer %s right now, so it's left out of the route until you /reload."]:format(
            ns.Plain(UnitName("npc")) or L["this quest giver"], table.concat(missing, L[", "])))
        ns.Route.PlanAfterTalk("not offered")
    end
end

ns.On("INIT", function() Goal = ns.Goal end)
ns.On("LOGIN", function()
    ns.RegisterEvent("GOSSIP_SHOW", function() checkOffers(offeredByGossip()) end)
    ns.RegisterEvent("QUEST_GREETING", function() checkOffers(offeredByGreeting()) end)
end)

return Zone
