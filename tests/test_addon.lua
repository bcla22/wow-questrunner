-- End-to-end test: loads the addon in .toc order into a mock client (tests/wow_mock.lua) with a
-- fake Questie and invented data, then plays a session. It can't check real API behaviour,
-- textures or layout. Run with: python3 tools/run_tests.py

local Mock, files = ...
local G, H = Mock()
local ns = {}
local failures, checks = 0, 0

local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
    return cond
end

-- A fake Questie and QuestieDB (invented ids and places, in their API's shapes): areas 12 and 14
-- are Elwynn (map 1429) and Durotar (map 1411); spawns are { [areaId] = { {x, y}, ... } }.
local FQ = {
    quests = {
        [1] = { finishedBy = { { 100 } } }, [2] = { finishedBy = { { 100 } } }, [3] = { finishedBy = { { 101 } } },
        [4] = { name = "Murloc Trouble", finishedBy = { { 102 } }, objectives = { { { 200 } } }, nextQuestInChain = 80 },
        -- 4's follow-up, from the same NPC: only weighed by XP, from Questie's QuestXP.
        [80] = { name = "Murloc Chief", startedBy = { { 102 } }, finishedBy = { { 102 } }, requiredLevel = 20, objectives = { { { 200 } } } },
        [5] = { finishedBy = { { 103 } } },
        -- The dungeon goal: dungeon area 99 ("Test Depths"). 40 leads to 41; 42 can be taken now;
        -- 43 is above the player's level, 44 starts from an item, Questie says no to 46.
        [40] = { name = "Scout the Crypt", startedBy = { { 110 } }, finishedBy = { { 110 } }, requiredLevel = 20, zoneOrSort = 12,
            objectives = { { { 201 } } } },
        [41] = { name = "Into the Depths", startedBy = { { 111 } }, finishedBy = { { 111 } }, requiredLevel = 22, questLevel = 26,
            preQuestSingle = { 40 }, zoneOrSort = 99 },
        [42] = { name = "Depths Relic", startedBy = { { 112 } }, finishedBy = { { 112 } }, requiredLevel = 21, questLevel = 24, zoneOrSort = 99 },
        [43] = { name = "Depths Overlord", startedBy = { { 112 } }, finishedBy = { { 112 } }, requiredLevel = 40, questLevel = 45, zoneOrSort = 99 },
        [44] = { name = "Strange Map", startedBy = { nil, nil, { 9001 } }, requiredLevel = 20, zoneOrSort = 99 },
        [46] = { name = "Forbidden Tome", startedBy = { { 112 } }, requiredLevel = 20, zoneOrSort = 99 },
        -- A lower dungeon (area 98, "Lower Vault"), listed before Test Depths.
        [47] = { name = "Vault Key", startedBy = { { 112 } }, finishedBy = { { 112 } }, requiredLevel = 15, questLevel = 18, zoneOrSort = 98 },
        -- The zone goal, in Elwynn (the player is level 30, grey below 24): 60 and 61 from one NPC, 66
        -- after 60; 62 is too high, 63 grey, 64 repeatable, 65 elite, 67's giver won't offer it, 68 is
        -- the Horde's. Durotar's only quest, 70, is grey. 69's giver stands in a mine inside Elwynn.
        [60] = { name = "Gnoll Menace", startedBy = { { 120 } }, finishedBy = { { 120 } }, requiredLevel = 26, questLevel = 30,
            zoneOrSort = 12, objectives = { { { 202 } } } },
        [61] = { name = "Bandit Camp", startedBy = { { 120 } }, finishedBy = { { 121 } }, requiredLevel = 28, questLevel = 31, zoneOrSort = 40 },
        [62] = { name = "Ogre Chief", startedBy = { { 121 } }, finishedBy = { { 121 } }, requiredLevel = 30, questLevel = 34, zoneOrSort = 12 },
        [63] = { name = "Old Errand", startedBy = { { 121 } }, finishedBy = { { 121 } }, requiredLevel = 15, questLevel = 18, zoneOrSort = 12 },
        [64] = { name = "Daily Hides", startedBy = { { 121 } }, finishedBy = { { 121 } }, requiredLevel = 25, questLevel = 29, zoneOrSort = 12 },
        [65] = { name = "Gnoll Warlord", startedBy = { { 121 } }, finishedBy = { { 121 } }, requiredLevel = 28, questLevel = 30, zoneOrSort = 12 },
        [66] = { name = "Gnoll Menace II", startedBy = { { 120 } }, finishedBy = { { 120 } }, requiredLevel = 28, questLevel = 31,
            preQuestSingle = { 60 }, zoneOrSort = 12 },
        [67] = { name = "Missing Notice", startedBy = { { 122 } }, finishedBy = { { 122 } }, requiredLevel = 26, questLevel = 29, zoneOrSort = 12 },
        [68] = { name = "Horde Business", startedBy = { { 123 } }, finishedBy = { { 123 } }, requiredLevel = 26, questLevel = 29, zoneOrSort = 12 },
        [69] = { name = "Deep Ore", startedBy = { { 124 } }, finishedBy = { { 124 } }, requiredLevel = 26, questLevel = 30, zoneOrSort = 12 },
        -- Given in Elwynn (grey, so never a pickup), but its mobs live in Durotar.
        [74] = { name = "Far Errand", startedBy = { { 121 } }, finishedBy = { { 121 } }, requiredLevel = 15, questLevel = 18,
            zoneOrSort = 12, objectives = { { { 209 } } } },
        [72] = { name = "Elite Bounty", startedBy = { { 121 } }, finishedBy = { { 121 } }, requiredLevel = 28, questLevel = 40, zoneOrSort = 12 },
        [71] = { name = "Patrol Errand", startedBy = { { 125 } }, finishedBy = { { 125 } }, requiredLevel = 5, questLevel = 8, zoneOrSort = 14 },
        [70] = { name = "Durotar Errand", startedBy = { { 103 } }, finishedBy = { { 103 } }, requiredLevel = 5, questLevel = 8, zoneOrSort = 14 },
    },
    npcs = {
        [100] = { name = "Marshal Dughan", friendlyToFaction = "A", spawns = { [12] = { { 50, 50 } } } },
        [101] = { name = "Guard Thomas", friendlyToFaction = "A", spawns = { [12] = { { 88, 88 } } } },
        [102] = { name = "Farmer Ray", friendlyToFaction = "A", spawns = { [12] = { { 25, 25 } } } },
        [103] = { name = "Kalimdor Scout", friendlyToFaction = "AH", spawns = { [14] = { { 50, 50 } } } },
        [200] = { name = "Murloc Forager", minLevel = 28, maxLevel = 29, spawns = { [12] = { { 20, 20 }, { 21, 21 }, { 22, 20 }, { 20, 22 }, { 21, 19 }, { 21.1, 19.1 } } } },
        [300] = { name = "Gryphon Master Test", friendlyToFaction = "A", npcFlags = 8192 + 2, spawns = { [12] = { { 49.6, 50.4 } } } },
        [301] = { name = "Far Point Flier", friendlyToFaction = "A", npcFlags = 8192, spawns = { [12] = { { 88.1, 88.1 } } } },
        [110] = { name = "Crypt Warden", friendlyToFaction = "A", spawns = { [12] = { { 60, 40 } } } },
        [111] = { name = "Delver Ana", friendlyToFaction = "A", spawns = { [12] = { { 65, 45 } } } },
        [112] = { name = "Relic Seeker", friendlyToFaction = "A", spawns = { [12] = { { 30, 70 } } } },
        [201] = { name = "Crypt Rat", spawns = { [12] = { { 62, 42 }, { 63, 43 } } } },
        [120] = { name = "Sergeant Gnollbane", friendlyToFaction = "A", spawns = { [12] = { { 40, 60 } } } },
        [121] = { name = "Hunter Rowe", friendlyToFaction = "A", spawns = { [12] = { { 42, 61 } } } },
        [122] = { name = "Town Crier", friendlyToFaction = "A", spawns = { [12] = { { 45, 55 } } } },
        [123] = { name = "Horde Agent", friendlyToFaction = "H", spawns = { [12] = { { 46, 56 } } } },
        [124] = { name = "Foreman Pick", friendlyToFaction = "A", spawns = { [13] = { { 50, 50 } } } },
        [125] = { name = "Patroller", friendlyToFaction = "A", waypoints = { [14] = { { { 50, 50 }, { 51, 51 } } } } },
        [202] = { name = "Gnoll", minLevel = 30, maxLevel = 31, spawns = { [12] = { { 38, 62 }, { 39, 63 } } } },
        [209] = { name = "Durotar Boar", minLevel = 30, maxLevel = 31, spawns = { [14] = { { 30, 30 }, { 31, 31 } } } },
    },
    objects = {}, items = {},
}
local function entity(rows)
    local E = {}
    function E.Get(id, key) local r = rows[id]; return r and r[key] end
    function E.GetAllIds()
        local out = {}
        for id in pairs(rows) do out[#out + 1] = id end
        table.sort(out)
        return out
    end
    return E
end
local questieReady, onReady = false, {}
G.LibQuestieDB = {
    Quest = entity(FQ.quests), Npc = entity(FQ.npcs), Object = entity(FQ.objects), Item = entity(FQ.items),
    contractVersion = 6, ObjectiveFirst = {}, Enum = { npcFlags = { FLIGHT_MASTER = 8192 },
        iconTypes = { ICON_TYPE_SLAY = 1, ICON_TYPE_EVENT = 3, ICON_TYPE_TALK = 5, ICON_TYPE_INTERACT = 17 } },
    RequireContract = function(n) return n == 4, n ~= 4 and "contract mismatch" or nil end,
}
-- QuestieDB 1.1.12+: the library comes from GetLibQuestieDB, which records who asked for what.
local libAsks = {}
local function fakeGetLib(lib)
    return function(contract, addonName)
        libAsks[#libAsks + 1] = { contract = contract, addon = addonName }
        if contract < 1 or contract > lib.contractVersion then
            return nil, "this addon needs contract " .. contract
        end
        return lib
    end
end
local fakeLib = G.LibQuestieDB
G.GetLibQuestieDB = fakeGetLib(fakeLib)
G.Questie = { API = { RegisterOnReady = function(fn)
    if questieReady then fn() else onReady[#onReady + 1] = fn end
end } }
local function questieFinishesLoading()
    questieReady, G.Questie.API.isReady = true, true
    for _, fn in ipairs(onReady) do fn() end
    onReady = {}
end
local modules = {
    ZoneDB = {
        GetUiMapIdByAreaId = function(_, areaId) return ({ [12] = 1429, [14] = 1411, [13] = 1430 })[areaId] end,
        GetDungeonLocation = function(_, areaId) return ({ [99] = { { 12, 70, 70 } }, [98] = { { 12, 20, 80 } } })[areaId] end,
        GetDungeons = function()
            return { [99] = { "Test Depths", nil, nil, { { 12, 70, 70 } } }, [98] = { "Lower Vault", nil, nil, { { 12, 20, 80 } } } }
        end,
        instanceIdToAreaId = { [3001] = 98 },
        GetLocalizedDungeonName = function(_, areaId) return ({ [99] = "Test Depths", [98] = "Lower Vault" })[areaId] end,
        IsDungeonZone = function(areaId) return areaId == 99 or areaId == 98 end,
        GetParentZoneId = function() return nil end,
    },
    QuestieDB = { IsDoable = function(id) return id ~= 46 end,
        IsRepeatable = function(id) return id == 64 end, IsGroupQuest = function(id) return id == 65 end },
    QuestXP = { db = {}, xp = { [80] = 20000 },
        GetQuestLogRewardXP = function(self, id) return self.xp[id] or 0 end },
    AutoQuesting = { private = { disallowedNPCs = { [666] = true }, disallowedQuests = { accept = {}, turnIn = { [777] = true } } } },
}
G.QuestieLoader = { ImportModule = function(_, name) return modules[name] end }

local function fixture()
    local D = ns.Data
    D.flights = { nodes = { [1] = { "Goldshire, Elwynn", 0, 495, 505, 1, nil }, [2] = { "Far Point, Elwynn", 0, 880, 880, 1, nil } },
        edges = { 1, 2, 540, 2, 1, 540 } }
    D.transports = { { "boat", "Test Boat", 3, 0, 950, 950, 1, 500, 500 }, { "boat", "Test Boat", 3, 1, 500, 500, 0, 950, 950 } }
end

H.quests = {
    { questID = 1, title = "Report to Dughan", complete = true, objectives = {}, xp = 450, money = 1200,
        summary = "Report to Marshal Dughan in Goldshire.", desc = string.rep("The marshal wants a word with you about the wolves. ", 10) },
    { questID = 2, title = "Wolves of Elwynn", complete = true, objectives = { { text = "Wolf Pelt: 8/8", have = 8, need = 8 } }, xp = 300 },
    { questID = 3, title = "Thomas's Request", complete = true, objectives = {}, xp = 600, money = 500 },
    { questID = 4, title = "Murloc Trouble", complete = false, item = 9999, xp = 900,
        objectives = { { text = "Murloc Forager slain: 2/10", have = 2, need = 10 } } },
    { questID = 5, title = "Across the Sea", complete = true, objectives = {}, xp = 800 },
    -- Ready, but not in the quest data: can't be routed.
    { questID = 6, title = "Mystery Quest", complete = true, objectives = {}, summary = "Speak with the stranger." },
    -- Open and unticked: left out of the route on purpose.
    { questID = 9, title = "Boar Hunt", complete = false, tracked = false,
        objectives = { { text = "Boar Tusk: 0/5", have = 0, need = 5 } } },
}
-- Goldshire is known; OpenMap has recorded Far Point for this character, which is read at login.
G.QuestRunnerCharDB = { flightsKnown = { [1] = true } }
G.OpenMapCharDB = { worldmap = { flightsKnown = { ["Far Point, Elwynn"] = true, ["Nowhere Known"] = true } } }
local heard = {}
local function hear(msg) return heard[msg] or 0 end

-- Load -------------------------------------------------------------------------------------
for _, f in ipairs(files) do
    local path, src = f[1], f[2]
    if not (path:match("^Libs") or path:match("^Data")) then
        local chunk = assert(loadstring(src, "@QuestRunner/" .. path))
        setfenv(chunk, G)
        chunk("QuestRunner", ns)
        if path == "Core/Init.lua" then
            ns.HBD, ns.HBDPins = G.__HBD, G.__HBDPins
            fixture()
        end
    end
end

local S, Route = ns.Settings, ns.Route

local function noErrors(where)
    check(#H.errors == 0, where .. ": no Lua errors (" .. table.concat(H.errors, " | ") .. ")")
    H.errors = {}
end

-- An experiment to exercise the Experiments harness with, and one a player turned on in a version
-- that had it: its stored value must be dropped at load.
S.DefineExperiment({ key = "expTest", label = "Test experiment", tip = "Only in tests." })
G.QuestRunnerDB = { settings = { expRetired = true } }

for _, msg in ipairs({ "FLIGHT_STARTED", "FLIGHT_LANDED", "FLIGHTS_CHANGED", "HEARTH_USED" }) do
    ns.On(msg, function() heard[msg] = (heard[msg] or 0) + 1 end)
end
H.Fire("ADDON_LOADED", "QuestRunner")
H.Fire("PLAYER_LOGIN")
H.Fire("PLAYER_ENTERING_WORLD")
H.Advance(4)
noErrors("login")
check(not Route.current and Route.waitingForData, "no route while Questie is still loading")
check(ns.Data.quests[1] == nil, "no quest data before Questie is ready")
questieFinishesLoading()
H.Advance(2)
noErrors("Questie ready")
check(ns.QuestData.ready, "quest data is ready once Questie is")
check(G.QuestRunnerCharDB.flightsKnown[2], "flight points OpenMap recorded are known at login")
check(ns.Data.disallowedQuests[777] and ns.Data.disallowedNPCs[666], "Questie's auto turn-in blocklists are used")
do
    local m = ns.Data.mobs[200]
    check(m and m[1] == "Murloc Forager" and m[2][1429] and #m[2][1429] == 10, "mob spawns are read, near-duplicates merged")
    local q = ns.Data.quests[1]
    check(q and q[1][1] == 100 and q[2] == false, "a quest's finisher is read")
    check(ns.Data.quests[99] == nil and ns.Data.quests[99] == nil, "an unknown quest is nil")
    local fm = ns.Data.flightMasters[300]
    check(fm and fm[1] == "Gryphon Master Test" and not ns.Data.flightMasters[200], "flight masters are found by their flag")
    check(G.QuestRunnerDB.flightMasters and G.QuestRunnerDB.flightMasters.list[301], "flight masters are cached")
end

local r = Route.current
if not check(r and #r.legs >= 4, "a route is planned at login") then
    for _, p in ipairs(H.prints) do print("  chat: " .. p) end
    return failures
end

local function legIndex(pred)
    for i, leg in ipairs(Route.current.legs) do if pred(leg) then return i, leg end end
end
-- The route as "kind:name, ...", for messages.
local function kinds()
    local out = {}
    for i, leg in ipairs(Route.current.legs) do out[i] = (leg.stop.kind or "turnin") .. ":" .. leg.stop.name end
    return table.concat(out, ", ")
end
-- The leg whose stop lists the quest under `field` ("quests" or "pickups"): index, leg.
local function legWith(field, id)
    for i, leg in ipairs(Route.current.legs) do
        for _, q in ipairs(leg.stop[field] or {}) do if q.questID == id then return i, leg end end
    end
end
local function picksUp(id) return legWith("pickups", id) end
-- Puts a quest in the log (ready to turn in without objectives), or takes it out.
local function take(id, title, objectives)
    table.insert(H.quests, { questID = id, title = title, complete = objectives == nil, objectives = objectives or {} })
end
local function drop(id)
    for i = #H.quests, 1, -1 do if H.quests[i].questID == id then table.remove(H.quests, i) end end
end
local function isFlight(l) return l.transit and l.transit.kind == "flight" end
local function isBoat(l) return l.transit and l.transit.kind == "boat" end
local function flightLeg() return select(2, legIndex(isFlight)) end
-- Makes a flight leg the next one and stands at its flight master; returns that leg's transit.
local function atFlightMaster(leg)
    Route.SetNext(leg.stop.key)
    H.Advance(0.5)
    local t = Route.current.legs[1].transit
    if t and t.kind == "flight" then H.player.x, H.player.y = t.from.x + 3, t.from.y end
    return t
end
local function names()
    local out = {}
    for i, leg in ipairs(Route.current.legs) do out[i] = leg.stop.name end
    return table.concat(out, ", ")
end

check(legIndex(function(l) return l.stop.kind == "objective" end), "the open quest's objective is in the route: " .. names())
local _, dughan = legIndex(function(l) return l.stop.name == "Marshal Dughan" end)
check(dughan and #dughan.stop.quests == 2, "two quests at Marshal Dughan share one stop")
local firstFlight = flightLeg()
check(firstFlight ~= nil, "a leg goes by flight: " .. names())
check(firstFlight and firstFlight.travelSaves and firstFlight.travelSaves > 0, "the flight leg knows how much it saves")
local _, boatLeg = legIndex(isBoat)
check(boatLeg ~= nil, "the other continent is reached by boat")

-- Tracker ------------------------------------------------------------------------------------
local tracker = G.QuestRunnerTracker
check(tracker and tracker:IsShown(), "tracker is shown")

local function descendantOf(w, root)
    while w do
        if w == root then return true end
        w = w._parent
    end
    return false
end
-- The note row whose text matches pattern.
local function noteRow(pattern)
    for _, w in ipairs(H.frames) do
        if w._kind == "Button" and w.note and w.note.text:find(pattern) and w:IsVisible() and descendantOf(w, tracker) then return w end
    end
end

local function trackerTexts()
    local out = {}
    for _, w in ipairs(H.frames) do
        if w._kind == "FontString" and w._text and w._text ~= "" and w:IsVisible() and descendantOf(w, tracker) then
            out[#out + 1] = w._text
        end
    end
    return table.concat(out, "\n")
end
local function tooltip(leg, index)
    G.GameTooltip._lines = {}
    ns.UICommon.LegTooltip(G.GameTooltip, leg, index or 1)
    return table.concat(G.GameTooltip._lines, "\n")
end
local function stopRows()
    local n = 0
    for _, w in ipairs(H.frames) do
        if w._kind == "Button" and w.leg and w:IsVisible() and descendantOf(w, tracker) then n = n + 1 end
    end
    return n
end

local text = trackerTexts()
check(tracker.action:IsShown() and (tracker.action._text or "") ~= "", "the next-action line is shown")
check(text:find("xp"), "quest rows show XP")
check(text:find("12s"), "quest rows show money (1200 copper = 12s)")
check(text:find("%d+ min") or text:find("<1 min"), "stop rows show travel time")
check(text:find("|t Fly Goldshire to Far Point", 1, true), "a flight row has its icon and short names: " .. text)
check(text:find("Spyglass_02:12:12:0:0|t Boat: Far Point docks to", 1, true), "a boat row has an icon too")
if boatLeg then
    -- A leg with two rides letters them, in order.
    local steps = boatLeg.steps
    local fly = { kind = "flight", from = { name = "Goldshire, Elwynn" },
        to = { name = "Far Point, Elwynn" } }
    boatLeg.steps = { fly }
    for _, st in ipairs(steps) do boatLeg.steps[#boatLeg.steps + 1] = st end
    ns.Tracker.Refresh()
    local lettered = trackerTexts()
    local a = lettered:find("a. |T", 1, true)
    local b = lettered:find("b. |T", 1, true)
    check(a and b and a < b and lettered:find("a. |T[^\n]*Fly Goldshire to Far Point") and lettered:find("b. |T[^\n]*Boat:"),
        "a flight then a boat are lettered a. and b.: " .. lettered)
    boatLeg.steps = steps
    -- A long walk between rides gets a row, a short one doesn't.
    local function walked(yards)
        boatLeg.steps = { fly, { kind = "walk", from = { kind = "flight", name = "Far Point, Elwynn", x = 0, y = 0 },
            to = { kind = "dock", name = "Marsh docks", x = yards, y = 0 } } }
        for _, st in ipairs(steps) do boatLeg.steps[#boatLeg.steps + 1] = st end
        ns.Tracker.Refresh()
        return trackerTexts()
    end
    local long = walked(1100)
    check(long:find("b. Walk to Marsh docks", 1, true) and long:find("c. |T[^\n]*Boat:"), "a long walk to a dock has its own row: " .. long)
    check(not walked(200):find("Walk to", 1, true), "a short one has none")
    boatLeg.steps = steps
    ns.Tracker.Refresh()
end

S:Set("trackerMeasure", "distance")
check(trackerTexts():find("yd"), "distance mode shows yards")
S:Set("trackerMeasure", "both")
local both = trackerTexts()
check(both:find("yd") and (both:find("min")), "both mode shows time and yards")
S:Set("trackerMeasure", "time")

local full = stopRows()
-- An objective stop is listed under its quest's name, with the objective on the line below.
local function objectiveStopRow()
    for _, w in ipairs(H.frames) do
        if w._kind == "Button" and w.leg and w.leg.stop.kind == "objective" and w:IsVisible() and descendantOf(w, tracker) then return w end
    end
end
do
    local orow = objectiveStopRow()
    if check(orow, "a tracker row for the objective stop") then
        local t = orow.text._text or ""
        check(t:find("Murloc Trouble") and not t:find("Murloc Forager"), "objective stop line is the quest name: " .. t)
        local listed = trackerTexts()
        local qAt = listed:find("1. Murloc Trouble", 1, true)
        local oAt = qAt and listed:find("Murloc Forager slain 2/10", qAt, true)
        check(oAt, "the objective and its progress come under the quest name")
    end
    S:Set("trackerQuests", false)
    orow = objectiveStopRow()
    check(orow and (orow.text._text or ""):find("Murloc Trouble %- .*Murloc Forager slain 2/10"),
        "without quest lines the objective follows the quest name on the stop line")
    S:Set("trackerQuests", true)
end

-- A turn-in stop for one quest is listed under the quest, one for several under the NPC.
local function turnInStopRow(many)
    for _, w in ipairs(H.frames) do
        if w._kind == "Button" and w.leg and w.leg.stop.kind ~= "objective" and w:IsVisible() and descendantOf(w, tracker)
            and (#w.leg.stop.quests > 1) == many then return w end
    end
end
do
    local trow = turnInStopRow(false)
    if check(trow, "a tracker row for a one-quest turn-in stop") then
        local st, t = trow.leg.stop, trow.text._text or ""
        local title = st.quests[1].title
        check(t:find(title, 1, true) and not t:find(st.name, 1, true), "one-quest turn-in stop line is the quest name: " .. t)
        local listed = trackerTexts()
        local qAt = listed:find(("%d. %s"):format(trow.index, title), 1, true)
        check(qAt and listed:find("\n" .. st.name, qAt, true), "the NPC comes under the quest name: " .. listed:gsub("\n", " | "))
        local tt = G.GameTooltip
        tt:ClearLines()
        ns.UICommon.LegTooltip(tt, trow.leg, trow.index)
        check(tt._lines[1] and tt._lines[1]:find(title, 1, true) and tt._lines[2] and tt._lines[2]:find(st.name, 1, true),
            "the stop tooltip shows the quest, then the NPC: " .. table.concat(tt._lines, " | "))
        S:Set("trackerQuests", false)
        trow = turnInStopRow(false)
        check(trow and (trow.text._text or ""):find(title .. " - " .. st.name, 1, true),
            "without quest lines the NPC follows the quest name on the stop line")
        S:Set("trackerQuests", true)
    end
    local mrow = turnInStopRow(true)
    check(mrow and (mrow.text._text or ""):find("Marshal Dughan", 1, true), "a stop with several quests keeps the NPC as its line")
end

S:Set("trackerCompact", true)
check(stopRows() <= 3 and stopRows() < full, ("compact mode shows at most 3 stops (%d, was %d)"):format(stopRows(), full))
check(not trackerTexts():find("Wolves of Elwynn"), "compact mode hides quest names")
S:Set("trackerCompact", false)
noErrors("tracker modes")

-- The objectives switch under the title sets `objectives` and re-plans.
do
    local function modeButton(value)
        for _, b in ipairs(tracker.modeButtons) do if b.mode.value == value then return b end end
    end
    local function hasObjective()
        for _, leg in ipairs(Route.current.legs) do if leg.stop.kind == "objective" then return true end end
        return false
    end
    check(tracker.modeBar:IsVisible() and #tracker.modeButtons == 3, "the objectives switch is shown under the title")
    check(modeButton("along").active and not modeButton("off").active, "the switch marks the current setting (along)")
    check(trackerTexts():find("Along the way"), "the switch's buttons are labelled")
    local off = modeButton("off")
    off._scripts.OnEnter(off)
    check(table.concat(G.GameTooltip._lines, "\n"):find("Only quests ready to turn in"), "a switch button explains itself on hover")
    off._scripts.OnClick(off, "LeftButton")
    H.Advance(2)
    check(S:Get("objectives") == "off", "clicking Turn-ins sets objectives to off")
    check(off.active and not modeButton("along").active, "the switch follows the setting")
    check(Route.current and #Route.current.legs > 0 and not hasObjective(), "turn-ins only: no objective stops after the re-plan")
    S:Set("objectives", "all")
    check(modeButton("all").active, "changing the setting elsewhere updates the switch")
    local along = modeButton("along")
    along._scripts.OnClick(along, "LeftButton")
    H.Advance(2)
    check(S:Get("objectives") == "along" and hasObjective(), "back to along the way: the objective returns")
    S:Set("trackerModeBar", false)
    check(not tracker.modeBar:IsShown(), "the switch can be hidden")
    S:Set("trackerModeBar", true)
    H.banners = {} -- the re-plans above may announce a new next stop; later checks read the last banner
    noErrors("objectives switch")
end

-- An empty route with every open quest too far keeps the tracker up, offering All.
do
    local real = Route.current
    local st = real.legs[1].stop
    local q = st.quest or st.quests[1]
    local empty = setmetatable({ legs = {}, mode = "along", unknown = {}, skipped = {}, hidden = {}, userSkipped = {},
        objLeft = { { quest = q, text = q.title, reason = "too far (+16 min)", tooFar = true },
            { quest = q, text = "x", reason = "dungeon quest" } } }, { __index = real })
    local function showEmpty()
        Route.current = empty
        ns.Tracker.Refresh()
    end
    showEmpty()
    local shown = trackerTexts()
    check(tracker:IsShown() and shown:find("Nothing to turn in, and no open quest is close enough"),
        "an empty route with quests too far keeps the tracker up: " .. shown:gsub("\n", " | "))
    check(not shown:find("All quests turned in"), "and doesn't claim everything is turned in")
    S:Set("tracker", false)
    ns.Tracker.Toggle()
    check(H.Printed("tracker shown."), "/qr list says shown when there's something to show")
    showEmpty()
    local fix = noteRow("route 1 quest anyway")
    if check(fix, "a row offers to route the far quest (not the dungeon one)") then
        fix._scripts.OnEnter(fix)
        local tip = table.concat(G.GameTooltip._lines, "\n")
        check(tip:find("Too far for Along the way") and tip:find(q.title, 1, true) and tip:find("Click: route them all"),
            "its tooltip explains and lists the quest: " .. tip:gsub("\n", " | "))
        fix._scripts.OnClick(fix, "RightButton")
        check(S:Get("objectives") == "along", "a right-click doesn't switch modes")
    end
    S:Set("trackerStayOpen", false)
    showEmpty()
    check(not tracker:IsShown(), "with the setting off the empty tracker hides")
    S:Set("trackerStayOpen", true)
    showEmpty()
    if fix then
        fix._scripts.OnClick(fix, "LeftButton")
        H.Advance(2)
        check(S:Get("objectives") == "all" and Route.current ~= empty and #Route.current.legs > 0, "clicking it switches to All and re-plans")
    end
    S:Set("objectives", "along")
    H.Advance(2)
    check(Route.current and #Route.current.legs > 0, "back to along the way")
    noErrors("empty route stays open")
end

local function findItem(node, pattern)
    for _, it in ipairs(node.items) do
        if it.text and it.text:find(pattern) then return it end
        local sub = findItem(it, pattern)
        if sub then return sub end
    end
end

-- Quest rows: tooltip with objectives, text, finisher and rewards; click opens its zone on the map.
local function questRow(id)
    for _, w in ipairs(H.frames) do
        if w._kind == "Button" and w.quest and w.quest.questID == id and w:IsVisible() and descendantOf(w, tracker) then return w end
    end
end
do
    local qr = questRow(1)
    if check(qr, "a tracker row for the quest Report to Dughan") then
        qr._scripts.OnEnter(qr)
        local lines = table.concat(G.GameTooltip._lines, "\n")
        check(lines:find("Ready to turn in"), "quest tooltip: status")
        check(lines:find("Report to Marshal Dughan in Goldshire"), "quest tooltip: the quest log's summary")
        check(lines:find("%.%.%.") and not lines:find(string.rep("wolves%. The marshal ", 8)), "quest tooltip: long description is cut short")
        check(lines:find("Turn in to: Marshal Dughan, Elwynn Forest"), "quest tooltip: finisher and zone")
        check(lines:find("Rewards: .*450 xp"), "quest tooltip: rewards")
        check(lines:find("In the route at stop %d"), "quest tooltip: where it is in the route")
        qr._scripts.OnClick(qr, "LeftButton")
        check(H.worldMaps[#H.worldMaps] == 1429, "clicking a quest the client has no map for opens its stop's map")
        local playerMap = H.mapID -- the map the world map shows, too
        H.mapID = 1411
        H.waypointMaps[1] = 1430
        qr._scripts.OnClick(qr, "LeftButton")
        check(H.worldMaps[#H.worldMaps] == 1429, "its stop's map, not the player's or a waypoint's")
        local stopOf = ns.Route.StopOf
        ns.Route.StopOf = function() end
        qr._scripts.OnClick(qr, "LeftButton")
        check(H.worldMaps[#H.worldMaps] == 1430, "without a stop, the client's waypoint map")
        H.waypointMaps[1] = nil
        qr._scripts.OnClick(qr, "LeftButton")
        check(H.worldMaps[#H.worldMaps] == 1411, "with nothing known, the player's map")
        ns.Route.StopOf = stopOf
        H.mapID = playerMap
        H.waypointMaps[1] = 1430
        H.questMaps[1] = 1411
        qr._scripts.OnClick(qr, "LeftButton")
        check(H.worldMaps[#H.worldMaps] == 1411, "clicking a quest opens the map of its zone, not a waypoint's")
        H.waypointMaps[1] = nil
        local count = #H.worldMaps
        H.combat = true
        qr._scripts.OnClick(qr, "LeftButton")
        H.combat = false
        check(#H.worldMaps == count and H.Printed("can't be opened from here in combat"), "in combat it says why the map stays closed")
        H.questMaps[1] = nil
        local openWorldMap = G.C_Map.OpenWorldMap
        G.C_Map.OpenWorldMap = nil
        local opened
        G.QuestLog_OpenToQuest = function(i) opened = i end
        qr._scripts.OnClick(qr, "LeftButton")
        check(opened == 1, "classic quest log fallback opens the right entry")
        G.QuestLog_OpenToQuest = nil
        G.C_Map.OpenWorldMap = openWorldMap
    end
    local orow = questRow(4)
    if check(orow, "a tracker row for the objective's quest") then
        orow._scripts.OnEnter(orow)
        check(table.concat(G.GameTooltip._lines, "\n"):find("%- Murloc Forager slain: 2/10"), "quest tooltip lists objectives with progress")
    end
end

-- Notes: a quest that isn't in the data explains itself and offers to open it.
do
    local nr = noteRow("no known turn%-in NPC")
    if check(nr, "note for the quest that isn't in the data") then
        nr._scripts.OnEnter(nr)
        local lines = table.concat(G.GameTooltip._lines, "\n")
        check(lines:find("Turn them in yourself") and lines:find("Mystery Quest"), "the note says what to do and which quest")
        nr._scripts.OnClick(nr, "LeftButton")
        local m = H.menus[#H.menus]
        local mystery = findItem(m, "Mystery Quest")
        check(mystery and #mystery.items > 0, "the note's menu has the quest")
        local show = mystery and findItem(mystery, "Show the quest's zone on the world map")
        H.questMaps[6] = 1411
        if check(show, "and can open it") then show.a(); check(H.worldMaps[#H.worldMaps] == 1411, "opens the unknown quest's map") end
        H.questMaps[6] = nil
    end
    local q6 = questRow(6)
    check(not q6, "the unknown quest has no row of its own")
    G.GameTooltip:SetOwner(G.UIParent)
    ns.UICommon.QuestTooltip(G.GameTooltip, { questID = 6, title = "Mystery Quest" })
    check(table.concat(G.GameTooltip._lines, "\n"):find("doesn't say where this quest is turned in"), "its tooltip explains the missing data")
end
noErrors("quest rows and notes")

-- Tooltips with the planner's reasons.
local tt = G.GameTooltip
for i, leg in ipairs(Route.current.legs) do
    tt:SetOwner(G.UIParent)
    ns.UICommon.LegTooltip(tt, leg, i, { clickable = true })
    local lines = table.concat(tt._lines, "\n")
    check(lines:find("About"), "tooltip " .. i .. " has the time")
    check(lines:find("Right%-click"), "tooltip " .. i .. " has the menu hint")
    if leg.stop.kind == "objective" then check(lines:find("In the route because"), "objective tooltip says why") end
    if leg == flightLeg then check(lines:find("quicker than running"), "flight tooltip says what it saves") end
end
noErrors("tooltips")

-- Header tooltip and menus.
do
    local replan, plan, reason = tracker.replan, Route.Plan, nil
    replan._scripts.OnEnter(replan)
    check(table.concat(G.GameTooltip._lines, "\n"):find("Re-plan the route now", 1, true), "the refresh icon explains itself")
    Route.Plan = function(why) reason = why; return plan(why) end
    replan._scripts.OnClick(replan, "LeftButton")
    Route.Plan = plan
    H.Advance(2)
    check(reason == "tracker", "clicking the refresh icon re-plans")
    H.banners = {}
    noErrors("tracker refresh icon")
end

local header = tracker.header
header._scripts.OnEnter(header)
check(table.concat(tt._lines, "\n"):find("Rewards ready to collect"), "title tooltip shows the route's rewards")
header._scripts.OnClick(header, "RightButton")
local menu = H.menus[#H.menus]
check(menu and findItem(menu, "Re%-plan"), "title right-click opens the route menu")
check(menu and findItem(menu, "Along the way") and findItem(menu, "Along the way").kind == "radio", "objective modes are radio items")
check(menu and findItem(menu, "Compact tracker").kind == "checkbox", "compact is a checkbox")
findItem(menu, "Compact tracker").b() -- toggle on
check(S:Get("trackerCompact"), "menu toggles compact mode")
findItem(menu, "Compact tracker").b()

-- Row right-click: skip and restore.
local row
for _, w in ipairs(H.frames) do
    if w._kind == "Button" and w.leg and w.leg.stop.name == "Guard Thomas" and w:IsVisible() and descendantOf(w, tracker) then row = w end
end
check(row ~= nil, "a tracker row for Guard Thomas")
if row then
    row._scripts.OnEnter(row)
    row._scripts.OnClick(row, "RightButton")
    local m = H.menus[#H.menus]
    local skip = findItem(m, "Skip this stop")
    check(skip, "stop menu has Skip")
    check(findItem(m, "Show on the world map"), "stop menu has Show on map")
    findItem(m, "Show on the world map").a()
    check(H.worldMaps[#H.worldMaps] == 1429, "Show on map opens the stop's map")
    skip.a()
    H.Advance(1)
    check(not legIndex(function(l) return l.stop.name == "Guard Thomas" end), "skipped stop leaves the route")
    check(trackerTexts():find("skipped by you"), "tracker notes the skipped quest")
    header._scripts.OnClick(header, "RightButton")
    local restore = findItem(H.menus[#H.menus], "Restore")
    check(restore, "route menu offers to restore skipped quests")
    if restore then restore.a() end
    H.Advance(1)
    check(legIndex(function(l) return l.stop.name == "Guard Thomas" end), "restored stop is back")
end
noErrors("menus")

-- The older dropdown menu API.
do
    local added = {}
    G.MenuUtil = nil
    G.UIDropDownMenu_CreateInfo = function() return {} end
    G.UIDropDownMenu_AddButton = function(info, level) added[#added + 1] = info end
    local init
    G.UIDropDownMenu_Initialize = function(_, fn) init = fn end
    G.ToggleDropDownMenu = function(_, _, frame) init(frame, 1, nil) end
    ns.Menu.OpenRoute(header)
    check(#added >= 5, "dropdown menu fallback adds buttons")
    local sub
    for _, info in ipairs(added) do if info.hasArrow and not sub then sub = info end end
    check(sub and sub.menuList, "dropdown fallback has a submenu")
    if sub then
        added = {}
        init(nil, 2, sub.menuList)
        check(#added == 3 and added[1].checked ~= nil, "dropdown submenu has the three objective modes")
    end
    G.MenuUtil = H.MenuUtil
end
noErrors("dropdown menu")

-- Re-plan notice: choosing another stop first changes the next stop.
local other = Route.current.legs[3].stop
Route.SetNext(other.key)
H.Advance(0.5)
check(Route.current.legs[1].stop.key == other.key, "go here next works")
check(Route.current.change and Route.current.change.nextChanged, "the route knows its next stop changed")
check(trackerTexts():find("Route re%-planned"), "tracker shows the re-plan notice")
check(not (H.banners[#H.banners] or ""):find("New next stop"), "no next-stop alert for the player's own choice")
H.Advance(16)
check(not trackerTexts():find("Route re%-planned"), "the notice goes away")
noErrors("notice")
-- A re-plan the player didn't ask for (here: back to the best order) alerts about the new next stop.
H.banners = {}
Route.Plan("test")
H.Advance(0.5)
check(Route.current.legs[1].stop.key ~= other.key, "re-plan goes back to the best order")
check(table.concat(H.banners, "\n"):find("New next stop"), "re-plan alerts the new next stop: " .. table.concat(H.banners, " | "))

-- A re-plan looks places up instead of working them out again (objective areas, finishers), until
-- the quest data is read again.
do
    local function candsByKey()
        local out = {}
        for _, leg in ipairs(Route.current.legs) do out[leg.stop.key] = leg.stop.cands end
        return out
    end
    local function shared(a, b, kind)
        local n, same = 0, 0
        for _, leg in ipairs(Route.current.legs) do
            local k = leg.stop.key
            if a[k] and b[k] and (kind == nil or (leg.stop.kind == "objective") == (kind == "objective")) then
                n = n + 1
                if a[k] == b[k] then same = same + 1 end
            end
        end
        return n, same
    end
    local before = candsByKey()
    Route.Plan("test")
    H.Advance(0.5)
    local after = candsByKey()
    local n, same = shared(before, after, "objective")
    check(n > 0 and same == n, ("a re-plan reuses objective areas (%d of %d)"):format(same, n))
    n, same = shared(before, after, "place")
    check(n > 0 and same == n, ("a re-plan reuses turn-in places (%d of %d)"):format(same, n))
    ns.Fire("DATA_READY")
    H.Advance(0.5)
    n, same = shared(after, candsByKey())
    check(n > 0 and same == 0, ("quest data read again: places worked out afresh (%d of %d kept)"):format(same, n))
    noErrors("place caches")
end

-- Objective progress is read once per quest log change; a change shows after the game's event.
do
    local QL = ns.QuestLog
    local murloc = H.quests[4].objectives[1]
    check(QL.ObjectiveNow(4, 1).have == 2, "objective progress is read")
    murloc.have, murloc.text = 3, "Murloc Forager slain: 3/10"
    check(QL.ObjectiveNow(4, 1).have == 2, "progress is kept until the quest log changes")
    H.Fire("QUEST_LOG_UPDATE")
    check(QL.ObjectiveNow(4, 1).have == 3, "the quest log changing shows the new progress")
    murloc.have, murloc.text = 2, "Murloc Forager slain: 2/10"
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(QL.ObjectiveNow(4, 1).have == 2, "and back")
    check(QL.ObjectiveNow(999, 1) == nil, "a quest not in the log has no progress")
    murloc.have = 4
    H.Fire("UNIT_QUEST_LOG_CHANGED", "party1")
    check(QL.ObjectiveNow(4, 1).have == 2, "a party member's quest log changing doesn't read yours again")
    H.Fire("UNIT_QUEST_LOG_CHANGED", "player")
    check(QL.ObjectiveNow(4, 1).have == 4, "your quest log changing does")
    murloc.have = 5
    H.Fire("QUEST_ACCEPTED", 4321)
    check(QL.ObjectiveNow(4, 1).have == 5, "taking a quest reads the log again")
    murloc.have = 2
    H.Fire("QUEST_REMOVED", 4321)
    check(QL.ObjectiveNow(4, 1).have == 2, "dropping a quest reads the log again")
    H.Advance(1)
end

-- The log itself is read once per frame, however many ask for it, and again after any change.
do
    local QL = ns.QuestLog
    local reads, getInfo = 0, G.C_QuestLog.GetInfo
    G.C_QuestLog.GetInfo = function(...) reads = reads + 1; return getInfo(...) end
    H.Advance(0.1)
    reads = 0
    QL.GetReady()
    QL.GetOpen()
    local _, count = QL.InLogSet()
    check(reads == #H.quests, ("three readers in a frame read the log once (%d reads, %d entries)"):format(reads, #H.quests))
    H.quests[#H.quests + 1] = { questID = 4321, title = "New quest", objectives = {} }
    QL.Changed()
    check(select(2, QL.InLogSet()) == count + 1, "a change in the same frame is seen at once")
    H.quests[#H.quests] = nil
    H.Advance(0.1)
    check(select(2, QL.InLogSet()) == count, "and the next frame reads it again, event or not")
    G.C_QuestLog.GetInfo = getInfo
    QL.Changed()
end

-- Errors are reported from where they happened, so error addons can show the failing line's stack.
do
    local handler, stack, calls = G.geterrorhandler, nil, 0
    G.geterrorhandler = function() return function() calls = calls + 1; stack = debug.traceback() end end
    local function failingWidgetScript() error("stack test") end
    ns.Safe(function() failingWidgetScript() end)()
    check(stack and stack:find("failingWidgetScript"), "the error handler runs inside the failing call")
    local update = ns.SafeUpdate(function() error("update test") end, 0.5)
    calls = 0
    update(nil, 0.3)
    check(calls == 0, "an update with an interval waits for it")
    update(nil, 0.3)
    update(nil, 0.6)
    check(calls == 1, "and reports a repeated error once (" .. calls .. ")")
    G.geterrorhandler = handler
end

do
    local function hasMurlocs()
        return legIndex(function(l) return l.stop.kind == "objective" and l.stop.quest.questID == 4 end) ~= nil
    end
    check(hasMurlocs(), "the ticked quest's objective is in the route")
    H.QuestByID(4).tracked = false
    H.Fire("QUEST_WATCH_LIST_CHANGED")
    H.Advance(1)
    check(not hasMurlocs(), "unticking it takes it out: " .. names())
    H.QuestByID(4).tracked = nil
    H.Fire("QUEST_WATCH_LIST_CHANGED")
    H.Advance(1)
    check(hasMurlocs(), "ticking it brings it back: " .. names())
    noErrors("quest log events")
end

-- The next leg's time and the remaining time are kept while nothing they depend on changes:
-- worked out again after any message, or when you move.
do
    local real, calls = Route.costFn, 0
    Route.costFn = function(a, b) calls = calls + 1; return real(a, b) end
    ns.Fire("PROGRESS_UPDATED")
    local first = ns.Legs.RemainingTime()
    local n = calls
    H.Advance(1)
    check(n > 0 and ns.Legs.RemainingTime() == first and ns.Legs.LegTime(Route.current.legs[1], 1) and calls == n,
        ("standing still, the remaining time is kept (%d cost calls, then %d)"):format(n, calls - n))
    ns.Fire("PROGRESS_UPDATED")
    ns.Legs.RemainingTime()
    check(calls > n, "and again after progress changes")
    n = calls
    local x0 = H.player.x
    H.player.x = x0 + 5
    ns.Legs.RemainingTime()
    check(calls > n, "and after moving")
    H.player.x = x0
    Route.costFn = real
    noErrors("time memo")
end

-- World map and minimap ------------------------------------------------------------------------
local objKey
for _, leg in ipairs(Route.current.legs) do if leg.stop.kind == "objective" then objKey = leg.stop.key end end
Route.SetNext(objKey)
H.Advance(0.5)
ns.MapLines.Redraw()
H.Advance(0.5)
local st = ns.MapLines.stats
check(st.lines > #Route.current.legs, ("dashed flight and boat legs draw several pieces (%d lines, %d legs)"):format(st.lines, #Route.current.legs))
check((st.dots or 0) >= 5, "spawn dots for the next objective (" .. tostring(st.dots) .. ")")
check((st.areas or 0) >= 1, "objective area drawn")
S:Set("mapDashed", false)
H.Advance(0.3)
check(ns.MapLines.stats.lines < st.lines or ns.MapLines.stats.lines <= #Route.current.legs * 4, "solid lines when dashes are off")
S:Set("mapDashed", true)
-- Standing still, the map isn't drawn again; moving redraws it (the first leg starts at the player).
do
    H.Advance(0.5)
    local draws = ns.MapLines.stats.draws
    H.Advance(2)
    check(ns.MapLines.stats.draws == draws, ("standing still doesn't redraw the map (%d redraws)"):format(ns.MapLines.stats.draws - draws))
    local x0 = H.player.x
    H.player.x = x0 + 10
    H.Advance(0.5)
    check(ns.MapLines.stats.draws > draws, "moving redraws the map")
    H.player.x = x0
    H.Advance(0.5)
end
check(H.minimapIcons > #Route.current.legs, "minimap shows pins plus spawn dots")
-- The minimap line is drawn again only when something it depends on moved.
do
    H.Advance(0.2)
    local mm = ns.MinimapUI.stats
    local draws = mm.draws
    H.Advance(1)
    check(mm.draws == draws, ("standing still doesn't redraw the minimap line (%d redraws)"):format(mm.draws - draws))
    local x0 = H.player.x
    H.player.x = x0 + 5
    H.Advance(0.2)
    check(mm.draws > draws, ("moving redraws the minimap line (%d, %d lines)"):format(mm.draws - draws, mm.lines))
    H.player.x = x0
    draws = mm.draws
    S:Set("lineColor", S:Get("lineColor"))
    H.Advance(0.2)
    check(mm.draws > draws, "a setting change redraws it")
    S:Set("minimapLine", false)
    H.Advance(0.2)
    draws = mm.draws
    H.player.x = x0 + 5
    H.Advance(0.2)
    check(mm.draws == draws, "turned off, it does no work as you move")
    H.player.x = x0
    S:Set("minimapLine", true)
    H.Advance(0.2)
    check(mm.draws > draws, "and turning it on draws it again")
end
local pin
for _, w in ipairs(H.frames) do
    if w._kind == "Button" and w.isHearth == false and not w.step and w.leg and w:IsVisible() and w.index > 1 then pin = w end
end
check(pin ~= nil, "a map pin")
if pin then
    pin._scripts.OnEnter(pin)
    check(table.concat(tt._lines, "\n"):find("About"), "map pin tooltip is the shared one")
    pin._scripts.OnClick(pin, "RightButton")
    check(findItem(H.menus[#H.menus], "Skip"), "map pin right-click opens the stop menu")
end
noErrors("maps")

-- Quest item button ------------------------------------------------------------------------------
H.Advance(1)
local ib = G.QuestRunnerItemButton
check(ib and ib:IsShown() and ib._attrs.item == "item:9999", "quest item button for the next objective")
if ib then
    ib._scripts.OnEnter(ib)
    check(table.concat(tt._lines, "\n"):find("Murloc Trouble"), "item tooltip names the quest")
    ib._scripts.OnUpdate(ib, 1)
    H.bindings["CLICK QuestRunnerItemButton:LeftButton"] = "SHIFT-E"
    H.Fire("UPDATE_BINDINGS")
    H.Advance(0.6)
    check(ib.hotkey._text == "SHIFT-E", "the item button shows its key binding: " .. tostring(ib.hotkey._text))
    local q4item = H.QuestByID(4)
    q4item.item = nil
    H.Advance(0.6)
    check(ib:IsShown(), "the button waits for the bags to change")
    H.Fire("BAG_UPDATE_DELAYED")
    H.Advance(0.6)
    check(not ib:IsShown(), "and goes once the item is gone from them")
    q4item.item = 9999
    H.Fire("BAG_UPDATE_DELAYED")
    H.Advance(0.6)
    check(ib:IsShown(), "and comes back with the item")
    H.bindings = {}
    H.Fire("UPDATE_BINDINGS")
    H.Advance(0.6)
end
H.combat = true
for _, leg in ipairs(Route.current.legs) do
    if leg.stop.name == "Marshal Dughan" then Route.SetNext(leg.stop.key) end
end
H.Advance(1)
check(ib and ib:IsShown(), "item button does not change in combat")
H.combat = false
H.Fire("PLAYER_REGEN_ENABLED")
check(ib and not ib:IsShown(), "item button updates after combat")
noErrors("item button")

-- Units: tooltips and nameplates ----------------------------------------------------------------
check(ns.Units.Lines("Murloc Forager"), "objective mob has tooltip lines")
check(ns.Units.Lines("Marshal Dughan"), "turn-in NPC has tooltip lines")
check(not ns.Units.Lines("Random Boar"), "other units get nothing")
H.tooltipUnit = "Murloc Forager"
H.units.mouseover = "Murloc Forager"
tt:SetOwner(G.UIParent)
for _, fn in ipairs(H.tooltipHooks or {}) do fn(tt) end
check(table.concat(tt._lines, "\n"):find("kill for Murloc Trouble 2/10"), "mob tooltip shows the objective and progress")
H.units.mouseover = H.SECRET
H.tooltipUnit = H.SECRET
for _, fn in ipairs(H.tooltipHooks or {}) do fn(tt) end
H.tooltipUnit = nil
local plate = H.NewWidget("Frame", nil, G.UIParent)
H.plates.nameplate1 = plate
H.units.nameplate1 = "Murloc Forager"
H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
local marker
for _, w in ipairs(H.frames) do if w._parent == plate and w.text then marker = w end end
check(marker and marker:IsShown() and marker.text._text == "!", "objective mob's nameplate gets an icon")
S:Set("nameplateIcons", false)
check(marker and not marker:IsShown(), "nameplate icons switch off live")
S:Set("nameplateIcons", true)
check(marker and marker:IsShown(), "nameplate icons come back")
-- Health changes leave the icon alone until the mob dies.
H.Fire("UNIT_HEALTH", "nameplate1")
check(marker:IsShown(), "a health change keeps the icon")
G.UnitIsDead = function(u) return u == "nameplate1" end
H.Fire("UNIT_HEALTH", "nameplate1")
check(not marker:IsShown(), "the icon goes when the mob dies")
G.UnitIsDead = function() return false end
H.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
noErrors("units")

-- Other client languages ---------------------------------------------------------------------------
do
    local keepPrints = H.prints -- later checks read the chat from before this block
    local function tipFor(unit, name, guid)
        H.units[unit], H.guids[unit], H.tooltipUnit = name, guid, name
        tt:SetOwner(G.UIParent)
        for _, fn in ipairs(H.tooltipHooks or {}) do fn(tt) end
        H.tooltipUnit = nil
        return table.concat(tt._lines, "\n")
    end
    check(tipFor("mouseover", "Murlocsammler", "Creature-0-1-0-12-200-00AB"):find("kill for Murloc Trouble", 1, true),
        "a mob with a translated name is matched by the NPC id in its GUID")
    check(tipFor("mouseover", "Murloc Forager", H.SECRET):find("kill for Murloc Trouble", 1, true),
        "a secret GUID falls back to the name")
    check(not tipFor("mouseover", "Murlocsammler", H.SECRET):find("QuestRunner", 1, true),
        "a secret GUID and an unknown name: nothing")
    check(tipFor("mouseover", "Murloc Forager", "Creature-0-1-0-12-999-00AB"):find("kill for Murloc Trouble", 1, true),
        "an id the route doesn't know still falls back to the name")
    check(not tipFor("mouseover", "Ein Eber", "Creature-0-1-0-12-999-00AB"):find("QuestRunner", 1, true),
        "an id the route doesn't know with another name: nothing")
    local guide = tipFor("mouseover", "Marschall Dughan", "Creature-0-1-0-12-100-00AB")
    check(guide:find("turn in 2 quests", 1, true), "a turn-in NPC is matched by id: " .. guide)
    H.units.mouseover, H.guids.mouseover = nil, nil

    local p = H.NewWidget("Frame", nil, G.UIParent)
    H.plates.nameplate7, H.units.nameplate7, H.guids.nameplate7 = p, "Murlocsammler", "Creature-0-1-0-12-200-00AC"
    H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
    local m
    for _, w in ipairs(H.frames) do if w._parent == p and w.text then m = w end end
    check(m and m:IsShown() and m.text._text == "!", "a nameplate is matched by NPC id too")
    H.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
    H.plates.nameplate7, H.units.nameplate7, H.guids.nameplate7 = nil, nil, nil

    local learned = G.QuestRunnerDB.npcNames
    check(learned and learned.locale == "enUS" and learned.names[100] == "Marschall Dughan",
        "the client's name of a route NPC is learned")
    check(ns.Units.LearnedName(101) == nil, "other NPCs keep Questie's name")
    local dLeg
    for _, leg in ipairs(Route.current.legs) do if leg.stop.name == "Marshal Dughan" then dLeg = leg end end
    if check(dLeg, "Marshal Dughan is in the route") then
        Route.SetNext(dLeg.stop.key)
        H.Advance(0.5)
        local macro = G.QuestRunnerTargetButton:GetAttribute("macrotext")
        check(macro == "/targetexact Marschall Dughan", "the target key uses the learned name: " .. tostring(macro))
        H.units.target, H.guids.target = "Marschall Dughan", "Creature-0-1-0-12-100-00AB"
        S:Set("targetNotify", true)
        H.prints = {}
        G.QuestRunnerTargetButton._scripts.PostClick(G.QuestRunnerTargetButton, "LeftButton", false)
        check(H.Printed("targeted"), "the target key's hit is checked by NPC id")
        H.guids.target = "Creature-0-1-0-12-102-00AB"
        H.prints = {}
        G.QuestRunnerTargetButton._scripts.PostClick(G.QuestRunnerTargetButton, "LeftButton", false)
        check(H.Printed("targeted"), "another NPC id of the same name is a hit too")
        H.units.target, H.guids.target = nil, nil
        H.units.target, H.guids.target = G.UNKNOWNOBJECT, "Creature-0-1-0-12-100-00AB"
        H.Fire("PLAYER_TARGET_CHANGED")
        check(learned.names[100] == "Marschall Dughan", "an unloaded unit's \"Unknown\" isn't learned")
        H.units.target, H.guids.target = nil, nil
        H.units.target, H.guids.target = "Wache Thomas", "Creature-0-1-0-12-101-00AD"
        H.Fire("PLAYER_TARGET_CHANGED")
        check(learned.names[101] == "Wache Thomas", "targeting a route NPC learns its client name: "
            .. tostring(learned.names[101]))
        H.units.target, H.guids.target = nil, nil
        Route.SetNext(nil)
        H.Advance(0.5)
    end
    H.locale = "deDE"
    check(ns.Units.LearnedName(100) == nil, "learned names are kept per client language")
    H.locale = "enUS"
    G.QuestRunnerDB.npcNames = nil
    G.QuestRunnerTargetButton:SetAttribute("macrotext", "")
    ns.TargetButton.Update()

    local q4 = H.QuestByID(4)
    local oldText = q4.objectives[1].text
    q4.objectives[1].text = "魚人覓食者：2/10"
    ns.QuestLog.Changed()
    Route.Plan("test")
    H.Advance(1)
    local objName
    for _, leg in ipairs(Route.current.legs) do if leg.stop.kind == "objective" then objName = leg.stop.name end end
    check(objName == "魚人覓食者", "an objective's name is read past a full-width colon: " .. tostring(objName))
    q4.objectives[1].text = oldText
    ns.QuestLog.Changed()
    Route.Plan("test")
    H.Advance(1)

    local known = G.QuestRunnerCharDB.flightsKnown
    known[2] = nil
    local saved = { G.NumTaxiNodes, G.TaxiNodeGetType, G.TaxiNodeName, G.GetTaxiMapID, G.C_TaxiMap }
    G.NumTaxiNodes = function() return 1 end
    G.TaxiNodeGetType = function() return "REACHABLE" end
    G.TaxiNodeName = function() return "Fernpunkt, Elwynn" end
    G.GetTaxiMapID = function() return 1429 end
    G.C_TaxiMap = { GetAllTaxiNodes = function() return { { slotIndex = 1, nodeID = 2, name = "Fernpunkt, Elwynn" } } end }
    H.Fire("TAXIMAP_OPENED")
    check(known[2], "a flight point is learned by its taxi node id")
    known[2] = nil
    G.C_TaxiMap = nil
    G.TaxiNodeName = function() return "Far Point, Elwynn" end
    H.Fire("TAXIMAP_OPENED")
    check(known[2], "without ids a flight point is learned by name")
    G.NumTaxiNodes, G.TaxiNodeGetType, G.TaxiNodeName, G.GetTaxiMapID, G.C_TaxiMap =
        saved[1], saved[2], saved[3], saved[4], saved[5]
    H.Advance(1)

    local Goal = ns.Goal
    check(Goal.ReasonText({ code = "level", a = 40 }) == "you can take it at level 40", "a reason's text has its values")
    check(Goal.ReasonText({ code = "place", a = "continent" }) == "on another continent",
        "a quest giver's place reads as Stops' text for its code")
    local nested = { code = "needs", a = "Scout the Crypt", b = { code = "skipped" } }
    check(Goal.ReasonText(nested) == "needs \"Scout the Crypt\" first (skipped by you)", "a reason names the earlier quest")
    check(Goal.RootReason(nested).code == "skipped", "the reason under a chain of earlier quests")
    local gs = Goal.Evaluate(99)
    if check(not gs.loading, "the dungeon's quests are indexed") then
        local codes = {}
        for _, l in ipairs(gs.left) do codes[l.questID] = l.why and l.why.code end
        check(codes[43] == "level" and codes[44] == "item" and codes[46] == "unavailable",
            "quests left out carry reason codes")
    end
    S:Set("crossContinent", false)
    H.Advance(1)
    local advice
    for _, n in ipairs(ns.TrackerNotes.LeftOut(Route.current)) do
        if n.title == "Left out of the route" then advice = table.concat(n.tip, "\n") end
    end
    check(advice and advice:find("Include finishers on other continents", 1, true),
        "a finisher on another continent gets the advice for it: " .. tostring(advice))
    S:Set("crossContinent", true)
    H.Advance(1)
    H.prints = keepPrints
end
noErrors("other client languages")

-- Flight master alert: standing at the flight master of a flight leg.
do
    local fl = flightLeg()
    if check(fl, "a flight leg to test the flight master alert") then
        local t = atFlightMaster(fl)
        if check(t and t.kind == "flight", "the chosen stop is still reached by flight") then
            H.banners = {}
            H.Advance(1)
            check(table.concat(H.banners, "\n"):find("Fly to Far Point"), "flight master alert: " .. table.concat(H.banners, " | "))
        end
    end
end

-- The flight master of the next flight, on a login that scans Questie for the names and on one
-- that has them cached. Nothing may re-plan in between: the route's own legs must get the name.
do
    local function login()
        ns.Flights.Invalidate()
        Route.Clear()
        ns.Data.flightMasters, ns.QuestData.ready = {}, false
        ns.QuestData.Start()
    end
    local function nextFlight()
        local leg = flightLeg()
        if leg then Route.SetNext(leg.stop.key) end
        local t = Route.Next() and Route.Next().transit
        return t and t.kind == "flight" and t.from or nil
    end
    local function macro() return G.QuestRunnerTargetButton:GetAttribute("macrotext") end

    G.QuestRunnerDB.flightMasters = nil
    login()
    local from = nextFlight()
    if check(from, "a flight is next while the flight masters are read: " .. names()) then
        local route = Route.current
        check(from.fm == nil and macro() == "", "its flight master isn't known yet")
        H.Advance(2)
        check(G.QuestRunnerDB.flightMasters and Route.current == route, "the flight masters are read, without a new plan")
        check(from.fm and macro() == "/targetexact " .. from.fm, "the target key then gets the name: " .. macro())
    end

    login()
    from = nextFlight()
    if check(from, "a flight is next after a login with the names cached: " .. names()) then
        check(from.fm and macro() == "/targetexact " .. from.fm, "the target key has the cached name at once: " .. macro())
    end
    Route.SetNext(nil)
    H.Advance(2)
end
noErrors("flight master names")

-- A boat that sails a one-way loop (A -> B -> C -> A, like Menethil -> Southshore -> Auberdine):
-- each leg goes one way only, and a trip past a dock stays aboard there, with one wait.
do
    local Flights, saved = ns.Flights, ns.Data.transports
    ns.Data.transports = {
        -- out of sailing order: legs are linked by their docks, not by their rows
        { "boat", "Loop", 3, 0, 5000, 25000, 1, 5000, 5000 },
        { "boat", "Loop", 3, 1, 5000, 5000, 0, 5000, 5000 },
        { "boat", "Loop", 3, 0, 5000, 5000, 0, 5000, 25000 },
    }
    Flights.Invalidate()
    local cost, explain = Flights.MakeCost(99999)
    local A, B, C = { inst = 0, x = 5000, y = 5000 }, { inst = 0, x = 5000, y = 25000 }, { inst = 1, x = 5000, y = 5000 }
    local function at(p, q) return p and q and p.inst == q.inst and p.x == q.x and p.y == q.y end
    local function boat(from, to)
        local rides = {}
        for _, step in ipairs(explain(from, to) or {}) do
            if step.kind ~= "walk" then rides[#rides + 1] = step end
        end
        return #rides == 1 and rides[1].kind == "boat" and rides[1] or nil, #rides
    end
    local ride, n = boat(A, C)
    check(ride and at(ride.from, A) and at(ride.to, C) and at(ride.via, B), "A to C is one boat trip, aboard past B: " .. n .. " rides")
    check(math.abs(cost(A, C) - (Flights.WAIT + Flights.FERRY + Flights.CROSSING)) < 0.01,
        "with one wait for the boat: " .. cost(A, C))
    ride = boat(B, C)
    check(ride and at(ride.from, B) and at(ride.to, C) and not ride.via, "B to C is the boat's own leg")
    ride = boat(B, A)
    check(ride and at(ride.via, C), "B back to A sails on round the loop, past C (it never sails C's leg backwards)")
    check(math.abs(cost(C, A) - (Flights.WAIT + Flights.CROSSING)) < 0.01 and cost(A, C) > cost(C, A),
        "the loop's legs cost differently each way: " .. cost(A, C) .. " vs " .. cost(C, A))
    ns.Data.transports = saved
    Flights.Invalidate()
end
noErrors("one-way boat loop")

-- Runs fn with only these flight points (all known) and boats, then puts the real ones back.
local function withTravel(flights, transports, fn)
    local D, char = ns.Data, G.QuestRunnerCharDB
    local wasFlights, wasTransports, wasKnown = D.flights, D.transports, char.flightsKnown
    D.flights, D.transports, char.flightsKnown = flights, transports, {}
    for id in pairs(flights.nodes) do char.flightsKnown[id] = true end
    fn()
    D.flights, D.transports, char.flightsKnown = wasFlights, wasTransports, wasKnown
    S:Set("travelSpeed", "auto")
    ns.Flights.Invalidate()
    Route.Plan("test")
    H.Advance(2)
end

-- The rides of the quickest way, in order: "flight boat".
local function rides(from, goal)
    ns.Flights.Invalidate()
    local _, explain = ns.Flights.MakeCost(99999)
    local out = {}
    for _, step in ipairs(explain(from, goal) or {}) do
        if step.kind ~= "walk" then out[#out + 1] = step.kind end
    end
    return table.concat(out, " ")
end

-- Two flight points over a mountain from each other, a boat near the second: laid out like Ironforge,
-- Menethil Harbor and Theramore. The straight line is short, but it is no way to walk.
withTravel({ nodes = { [1] = { "Hill City, North", 0, -1155, -4822, 1, nil }, [2] = { "Marsh Harbor, Fens", 0, -783, -3792, 1, nil } },
    edges = { 1, 2, 3694, 2, 1, 2207 } },
{ { "boat", "Marsh Boat", 3, 0, -586, -3905, 1, -4741, -4016 } }, function()
    local goal = { inst = 1, x = -3395, y = -4032 }
    -- Not on an epic mount: there the two are about as quick.
    for _, speed in ipairs({ "run", "mount" }) do
        S:Set("travelSpeed", speed)
        for _, off in ipairs({ 0, 60, 200 }) do
            local got = rides({ inst = 0, x = -1155 + off, y = -4822 }, goal)
            check(got == "flight boat", ("%s, %d yd from the flight master: fly over the mountain, then the boat (%s)"):format(speed, off, got))
        end
    end
    -- Measured: a short way on foot is taken, a long one isn't, also from beside where it was measured.
    S:Set("travelSpeed", "mount")
    local walkTime, yards = ns.Walks.Time, 1100
    ns.Walks.Time = function(a, b)
        if a.kind and b.kind and a.y ~= b.y and (a.x == -1155 or b.x == -1155) then return ns.Flights.RunTime(yards) end
    end
    check(rides({ inst = 0, x = -1155, y = -4822 }, goal) == "boat", "a walk measured to be short is walked")
    yards = 2284
    for _, off in ipairs({ 0, 25, 100 }) do
        check(rides({ inst = 0, x = -1155 + off, y = -4822 }, goal) == "flight boat", "a walk measured to be long is flown, " .. off .. " yd on")
    end
    ns.Walks.Time = walkTime
end)
noErrors("flight points over a mountain")

-- A long run up the coast against three flights and a short run, about as quick on paper: laid out like
-- Nethergarde Keep, Darkshire, Lakeshire, Farholde Keep and the Rog'mar docks, with the yards measured there.
withTravel({ nodes = { [1] = { "South Keep, Wastes", 0, -3436, -11112, 1, nil }, [2] = { "Dark Town, Woods", 0, -1262, -10516, 1, nil },
    [3] = { "Lake Town, Hills", 0, -2231, -9429, 1, nil }, [4] = { "Island Keep, Rivers", 0, -4831, -9104, 1, nil } },
    edges = { 1, 2, 2700, 2, 3, 1767, 3, 4, 3929 } },
{ { "boat", "Coast Boat", 3, 0, -5801, -8232, 1, -4951, -6933 } }, function()
    S:Set("travelSpeed", "mount")
    local spots = { [-3436] = "south", [-2231] = "lake", [-4831] = "island", [-5801] = "dock" } -- by x
    local measured = { ["south dock"] = 5048, ["island dock"] = 1544, ["south island"] = 3864,
        ["south lake"] = 2963, ["lake island"] = 3629, ["lake dock"] = 4557 }
    local yardsOf = ns.Walks.Yards
    ns.Walks.Yards = function(a, b)
        local from, to = spots[a.x] or "?", spots[b.x] or "?"
        return measured[from .. " " .. to] or measured[to .. " " .. from]
    end
    local goal = { inst = 1, x = -5300, y = -7100 }
    for _, off in ipairs({ 0, 20, 100 }) do
        local got = rides({ inst = 0, x = -3436 + off, y = -11112 }, goal)
        check(got:find("^flight") and got:find("boat$"), ("a run no quicker than flying is flown, %d yd from the flight master (%s)"):format(off, got))
    end
    measured["south dock"] = 4000
    check(rides({ inst = 0, x = -3436, y = -11112 }, goal) == "boat", "a run clearly quicker than flying is still run")
    ns.Walks.Yards = yardsOf
end)
noErrors("flying over an equal run")

-- The Deeprun Tram: two cities laid out like Ironforge and Stormwind, a flight between them.
do
    local tram = { { "tram", "Deeprun Tram", 1, 0, -1330, -4840, 0, 514, -8346 }, { "tram", "Deeprun Tram", 1, 0, 514, -8346, 0, -1330, -4840 } }
    local cities = { nodes = { [1] = { "Hill City, North", 0, -1155, -4822, 1, nil }, [2] = { "Harbor City, South", 0, 479, -8833, 1, nil } },
        edges = { 1, 2, 6103, 2, 1, 7628 } }
    local hill, harbor = { inst = 0, x = -1330, y = -4800 }, { inst = 0, x = 500, y = -8380 }
    withTravel(cities, tram, function()
        S:Set("travelSpeed", "run")
        check(rides(hill, harbor) == "tram", "entrance to entrance goes by tram: " .. rides(hill, harbor))
        check(rides({ inst = 0, x = -1155, y = -4822 }, { inst = 0, x = 479, y = -8900 }) == "flight", "flight master to flight master flies")
        local cost = ns.Flights.MakeCost(99999)
        local F = ns.Flights
        check(math.abs(cost({ inst = 0, x = -1330, y = -4840 }, { inst = 0, x = 514, y = -8346 }) - F.TRAM_WAIT - F.TRAM) < 0.01,
            "a tram trip is its own wait and ride")
    end)
    withTravel({ nodes = {}, edges = {} }, tram, function()
        S:Set("travelSpeed", "run")
        check(rides({ inst = 0, x = -1155, y = -4822 }, { inst = 0, x = 479, y = -8900 }) == "tram", "without flight points the tram is taken")
    end)
    -- Flying on past the hill city, which the flight passes through anyway: the tram saves about 50 s of
    -- some 540, too little for a second flight master.
    local north = { nodes = { [1] = cities.nodes[1], [2] = cities.nodes[2], [3] = { "Marsh Harbor, Fens", 0, -783, -3792, 1, nil },
        [4] = { "Far Camp, Highlands", 0, -2515, -1240, 1, nil } }, edges = { 2, 1, 7628, 1, 2, 6103, 1, 3, 3694, 3, 4, 3371 } }
    local inHarbor, camp = { inst = 0, x = 426, y = -8934 }, { inst = 0, x = -2600, y = -1240 }
    withTravel(north, tram, function()
        S:Set("travelSpeed", "mount")
        local got = rides(inHarbor, camp)
        check(got:find("flight") and not got:find("tram"), "one flight beats the tram and a flight that saves under two minutes: " .. got)
        local saves = ns.Flights.TRAM_SAVES
        ns.Flights.TRAM_SAVES = 0
        got = rides(inHarbor, camp)
        check(got:find("^tram flight"), "though the tram is a little quicker: " .. got)
        local quicker = ns.Flights.MakeCost(99999)(inHarbor, camp)
        ns.Flights.TRAM_SAVES = saves
        local slower = ns.Flights.MakeCost(99999)(inHarbor, camp) - quicker
        check(slower > 0 and slower < saves, ("and the leg counts its own time (%d s more)"):format(slower))
        got = rides({ inst = 0, x = 514, y = -8346 }, camp)
        check(got:find("^tram flight"), "at the entrance the tram saves enough: " .. got)
        G.QuestRunnerCharDB.flightsKnown[2] = nil
        got = rides(inHarbor, camp)
        check(got:find("^tram flight"), "without the harbor city's flight point the tram is taken: " .. got)
    end)
    -- The same flight to the hill city either way, then the tram or a run: no flight for the tram to save on.
    withTravel({ nodes = { [1] = cities.nodes[1], [4] = north.nodes[4] }, edges = { 4, 1, 7065 } }, tram, function()
        S:Set("travelSpeed", "mount")
        local goal = { inst = 0, x = -1600, y = -9500 }
        local got = rides(camp, goal)
        check(got == "flight tram", "a flight both ways share doesn't count against the tram: " .. got)
    end)
end
noErrors("the tram")

-- The portal between Rut'theran Village (the beach) and Darnassus (the treetop), with the shipped rows.
do
    local rows, shipped = {}, {}
    for _, f in ipairs(files) do
        if f[1]:find("^Data.Transports%.lua$") then assert(loadstring(f[2]))("QuestRunner", shipped) end
    end
    for _, t in ipairs(shipped.Data.transports) do
        if t[1] == "portal" or t[2] == "Rut'theran - Auberdine" then rows[#rows + 1] = t end
    end
    check(#rows == 4, "the portal is shipped both ways: " .. #rows)
    local beachFM = { "Rut'theran Village, Teldrassil", 1, 841, 8643.6, 1, nil }
    local shoreFM = { "Auberdine, Darkshore", 1, 557.7, 6341.4, 1, nil }
    local beach, city = { inst = 1, x = 950, y = 8700 }, { inst = 1, x = 2400, y = 9900 }
    local village, shore = { inst = 1, x = 960, y = 9850 }, { inst = 1, x = 560, y = 6400 }
    for _, flights in ipairs({ { nodes = {}, edges = {} }, { nodes = { [27] = beachFM, [26] = shoreFM }, edges = { 27, 26, 2400, 26, 27, 2400 } } }) do
        local how = next(flights.nodes) and " (flights known)" or " (no flights known)"
        local over = next(flights.nodes) and "flight" or "boat"
        withTravel(flights, rows, function()
            for _, speed in ipairs({ "run", "epic" }) do
                S:Set("travelSpeed", speed)
                for name, top in pairs({ ["the city"] = city, ["a village on the treetop"] = village }) do
                    local up, down = rides(beach, top), rides(top, beach)
                    check(up == "portal", "beach to " .. name .. how .. ": " .. up)
                    check(down == "portal", name .. " to the beach" .. how .. ": " .. down)
                end
                check(rides(village, city) == "", "on the treetop you walk" .. how)
            end
            S:Set("travelSpeed", "run")
            check(rides(shore, village) == over .. " portal", "from the mainland" .. how .. ": " .. rides(shore, village))
            check(rides(village, shore) == "portal " .. over, "to the mainland" .. how .. ": " .. rides(village, shore))
            local cost, explain = ns.Flights.MakeCost(99999)
            local foot, top = { inst = 1, x = 970, y = 8799 }, { inst = 1, x = 2630, y = 9947 }
            check(math.abs(cost(foot, top) - ns.Flights.PORTAL) < 0.01, "end to end is the portal's own time" .. how .. ": " .. cost(foot, top))
            for _, step in ipairs(explain(beach, city)) do
                if step.kind == "portal" then
                    check(step.to.name == "Darnassus", "the top end is named after the city: " .. step.to.name)
                    if next(flights.nodes) then check(step.from.name == "Rut'theran Village", "and the beach after its flight point: " .. step.from.name) end
                end
            end
            check(ns.Flights.PlannedWalk(beach, village) == math.huge, "no walk up the tree" .. how)
        end)
    end
    withTravel({ nodes = {}, edges = {} }, {}, function()
        ns.Flights.Invalidate()
        check(ns.Flights.MakeCost(99999)(beach, city) == 99999, "with no portal there is no way up")
    end)
end
noErrors("the portal to Darnassus")

local function inNetwork(network, id)
    for _, n in ipairs(network.nodes) do if n.id == id then return true end end
    return false
end

-- In a plan the network is built over several frames. What changes meanwhile is in it.
do
    local Flights, known = ns.Flights, G.QuestRunnerCharDB.flightsKnown
    local was = known[2]
    known[2] = nil
    Flights.Invalidate()
    ns.Solver.Yield = coroutine.yield
    local co, pauses, network, ok = coroutine.create(Flights.Network), 0
    repeat
        ok, network = coroutine.resume(co)
        pauses = pauses + 1
        if pauses == 2 then
            known[2] = true
            Flights.Invalidate()
        end
    until not ok or coroutine.status(co) == "dead"
    ns.Solver.Yield = nil
    check(ok and pauses > 4, "building the network pauses for the frame budget: " .. pauses .. " times")
    check(ok and inNetwork(network, 2), "a flight point learned while it is built is in it")
    check(Flights.Network() == network, "and that network is the one kept")
    known[2] = was
    Flights.Invalidate()
end
noErrors("network built over frames")

-- Flight master map: opening it teaches the flight points it lists, and highlights the planned
-- flight from here (classic TaxiFrame, then the newer FlightMapFrame); closing it clears that.
do
    local Flights, TaxiMap = ns.Flights, ns.TaxiMap
    local known = G.QuestRunnerCharDB.flightsKnown
    known[1], known[2] = nil, nil
    check(Flights.UnknownContinent(0) == "Eastern Kingdoms" and Flights.UnknownContinent(1) == nil,
        "a continent with flight points, none of them known, is unknown")
    known[1] = true
    check(Flights.UnknownContinent(0) == nil, "one known flight point makes it known")
    local nodes = ns.Data.flights.nodes
    nodes[9] = { "Druid Grove, Elwynn", 0, 300, 300, 3, "DRUID" }
    known[9] = true
    Flights.Invalidate()
    check(not inNetwork(Flights.Network(), 9), "another class's flight point isn't in a warrior's network")
    nodes[9], known[9] = nil, nil
    Flights.Invalidate()
    Route.Plan("test")
    H.Advance(0.5)
    check(not flightLeg(), "with one flight point known no leg flies: " .. names())
    local changed = hear("FLIGHTS_CHANGED")
    H.taxi.nodes = { { name = "Goldshire, Elwynn", type = "CURRENT" }, { name = "Far Point, Elwynn", type = "REACHABLE" },
        { name = "Nowhere Known", type = "NONE" } }
    G.TaxiFrame:Show()
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    check(known[2] and hear("FLIGHTS_CHANGED") == changed + 1, "opening the flight map learns the flight points it can reach")
    check(Route.current.reason == "learned flight points" and flightLeg(), "and plans again with them: " .. names())
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    check(hear("FLIGHTS_CHANGED") == changed + 1, "opening it again learns nothing new")

    -- Standing at Goldshire's flight master with the flight leg next: its flight is highlighted.
    atFlightMaster(flightLeg())
    local function taxiShown()
        local n, label = 0, nil
        for _, w in ipairs(H.frames) do
            if w:IsVisible() and (descendantOf(w, G.TaxiFrame) or (G.FlightMapFrame and descendantOf(w, H.canvas))) then
                if w._kind == "Line" then n = n + 1 end
                if w._kind == "FontString" and (w._text or ""):find("^Fly here for") then label = w._text end
            end
        end
        return n, label
    end
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    local lines, label = taxiShown()
    check(TaxiMap.stats.dest == "Far Point, Elwynn" and TaxiMap.stats.segments == 1 and lines == 2,
        ("the planned flight is drawn on the flight map (%s, %d segments, %d lines)"):format(tostring(TaxiMap.stats.dest),
            TaxiMap.stats.segments, lines))
    check(label == "Fly here for " .. Route.current.legs[1].stop.name, "and its destination is labelled: " .. tostring(label))
    H.taxi.hops[2] = { 3, 2 }
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    check(TaxiMap.stats.segments == 2, "a flight through another flight point is drawn hop by hop (" .. TaxiMap.stats.segments .. ")")
    H.taxi.nodes[1].type, H.taxi.nodes[3].type = "REACHABLE", "CURRENT"
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    check(TaxiMap.stats.dest == "Far Point, Elwynn" and TaxiMap.stats.segments == 1,
        "at another flight master the planned destination is still highlighted: " .. tostring(TaxiMap.stats.dest) .. " " .. TaxiMap.stats.segments)
    H.taxi.nodes[1].type, H.taxi.nodes[3].type = "CURRENT", "NONE"
    -- Older clients give each hop's end position instead of its slot.
    local realSlot = G.TaxiGetNodeSlot
    local pos = { { 0.2, 0.2 }, { 0.8, 0.8 }, { 0.5, 0.3 } }
    G.TaxiGetNodeSlot = nil
    G.TaxiNodePosition = function(i) return pos[i][1], pos[i][2] end
    G.TaxiGetDestX = function(dest, hop) return pos[H.taxi.hops[dest][hop]][1] + 0.01 end
    G.TaxiGetDestY = function(dest, hop) return pos[H.taxi.hops[dest][hop]][2] - 0.01 end
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    check(TaxiMap.stats.segments == 2, "hops found by position on older clients (" .. TaxiMap.stats.segments .. ")")
    G.TaxiGetNodeSlot, G.TaxiNodePosition, G.TaxiGetDestX, G.TaxiGetDestY = realSlot, nil, nil, nil
    H.taxi.hops[2] = nil
    S:Set("taxiHighlight", false)
    check(taxiShown() == 0, "the highlight switches off live")
    S:Set("taxiHighlight", true)
    check(taxiShown() == 2, "and back on")
    G.TaxiFrame:Hide()
    H.Fire("TAXIMAP_CLOSED")
    G.TaxiFrame:Show()
    lines, label = taxiShown()
    check(lines == 0 and not label, "closing the flight map clears the highlight")
    G.TaxiFrame:Hide()

    -- The newer flight map: flight point pins on a map canvas.
    local pins = {}
    for i, n in ipairs(H.taxi.nodes) do
        local fp = H.NewWidget("Button", nil, H.canvas)
        fp.taxiNodeData = { slotIndex = i, name = n.name }
        pins[i] = fp
    end
    G.FlightMapFrame = H.NewWidget("Frame", "FlightMapFrame", G.UIParent)
    G.FlightMapFrame.EnumeratePinsByTemplate = function(_, template)
        local i = 0
        return function()
            i = i + 1
            if template == "FlightMap_FlightPointPinTemplate" then return pins[i] end
        end
    end
    H.Fire("TAXIMAP_OPENED")
    H.Advance(0.5)
    check(TaxiMap.stats.dest == "Far Point, Elwynn" and TaxiMap.stats.segments == 1,
        "the newer flight map's pins are highlighted too")
    G.FlightMapFrame:Hide()
    H.Fire("TAXIMAP_CLOSED")
    G.FlightMapFrame = nil
    noErrors("flight map")

    local started, landed = hear("FLIGHT_STARTED"), hear("FLIGHT_LANDED")
    local mapID, taxiMap = G.GetTaxiMapID, G.C_TaxiMap
    G.GetTaxiMapID = function() return 1429 end
    G.C_TaxiMap = { GetAllTaxiNodes = function() return { { slotIndex = 2, nodeID = 2 } } end }
    G.TakeTaxiNode(2)
    G.GetTaxiMapID, G.C_TaxiMap = mapID, taxiMap
    H.onTaxi = true
    H.Fire("PLAYER_CONTROL_LOST")
    H.Advance(0.5)
    check(hear("FLIGHT_STARTED") == started + 1 and Flights.OnTaxi(), "losing control on a flight starts it")
    local to = Flights.InFlightTo()
    check(to and to.name == "Far Point, Elwynn", "the flight goes where it was clicked: " .. tostring(to and to.name))
    check(Flights.InFlightTo() == to, "the landing is the same point each time, so travel costs stay cached")
    H.Advance(1)
    check(hear("FLIGHT_STARTED") == started + 1, "a flight starts once")
    Route.Plan("test")
    check(Route.waitingForLanding, "no planning in the air: it waits for the landing")
    H.player = { x = 879, y = 881, inst = 0 }
    H.onTaxi = false
    H.Fire("PLAYER_CONTROL_GAINED")
    H.Advance(1.5)
    check(hear("FLIGHT_LANDED") == landed + 1 and not Flights.OnTaxi() and Flights.InFlightTo() == nil,
        "getting control back after a flight lands it")
    check(not Route.waitingForLanding and Route.current.reason == "landed", "and plans from where it landed: "
        .. tostring(Route.current.reason))
    -- Losing control on the ground (a stun, a cinematic) is not a flight; nor is a flight clicked
    -- but never taken (not enough money).
    G.TakeTaxiNode(2)
    H.Fire("PLAYER_CONTROL_LOST")
    H.Advance(3.5)
    H.Fire("PLAYER_CONTROL_GAINED")
    H.Advance(1.5)
    check(hear("FLIGHT_STARTED") == started + 1 and hear("FLIGHT_LANDED") == landed + 1,
        "losing control without a flight starts and lands nothing")
    H.player = { x = 100, y = 100, inst = 0 }
    Route.Plan("test")
    H.Advance(0.5)
    -- A flight not clicked through the flight map (already in the air after a reload): it lands
    -- where the route planned to.
    local fly = flightLeg()
    if check(fly, "a flight leg in the route: " .. names()) then
        Route.SetNext(fly.stop.key)
        H.Advance(0.5)
        local planned = Route.Next().flight
        H.onTaxi = true
        to = Flights.InFlightTo()
        check(planned and to == planned.to, "on a flight it didn't see start, the route's planned landing is used")
        H.onTaxi = false
        Route.Plan("test")
        H.Advance(0.5)
    end
    noErrors("flights")
end

-- Hearthstone: where it goes is learned when you bind it, and when you arrive by it.
do
    local Hearth, DB = ns.Hearth, G.QuestRunnerCharDB
    local _, why = Hearth.GetUsable()
    check(not DB.hearth and why:find("not learned"), "the hearth is unknown until bound or used: " .. tostring(why))
    H.player = { x = 300, y = 320, inst = 0 }
    H.Fire("HEARTHSTONE_BOUND")
    H.Advance(0.6)
    local h = DB.hearth
    check(h and h.bind == "Goldshire" and h.x == 300 and h.y == 320 and h.inst == 0, "binding at an inn learns the place")
    check(Hearth.GetUsable() == h, "and the hearthstone can be used")
    local realBind = G.GetBindLocation
    G.GetBindLocation = function() return "Razor Hill" end
    _, why = Hearth.GetUsable()
    check(not Hearth.GetUsable() and why:find("bound somewhere new"), "bound elsewhere, the old place isn't trusted: " .. tostring(why))
    local used = hear("HEARTH_USED")
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-1", 8690)
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 133)
    H.Advance(3.5)
    check(hear("HEARTH_USED") == used, "another unit's hearth or another spell is not a hearth")
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 8690)
    H.player = { x = 600, y = 620, inst = 0 }
    H.Advance(3.5)
    h = DB.hearth
    check(hear("HEARTH_USED") == used + 1 and h.bind == "Razor Hill" and h.x == 600, "hearthing learns where it went")
    H.Advance(0.5)
    check(Route.current.reason == "hearth used", "and plans again from there: " .. tostring(Route.current.reason))
    -- A slow teleport: the place the player leaves from is never taken for home, even while riding.
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", 8690)
    for _ = 1, 10 do
        H.player = { x = H.player.x + 14, y = 620, inst = 0 }
        H.Advance(1)
    end
    check(hear("HEARTH_USED") == used + 1 and DB.hearth == h, "before the teleport, nothing is learned")
    H.player = { x = 5000, y = 620, inst = 0 }
    H.Advance(1)
    check(hear("HEARTH_USED") == used + 2 and DB.hearth.x == 5000, "after a slow teleport, the new place is learned")
    -- Hearthing from next to home: no jump to see, so the known place stays.
    h = DB.hearth
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-5", 8690)
    H.player = { x = 5020, y = 620, inst = 0 }
    H.Advance(61)
    check(hear("HEARTH_USED") == used + 3 and DB.hearth == h, "a hearth without a jump ends, and learns nothing")
    -- To another continent: a loading screen, and the place is read after it.
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-6", 8690)
    H.Advance(0.5)
    H.player = { x = 500, y = 500, inst = 1 }
    H.Fire("PLAYER_ENTERING_WORLD")
    H.Advance(4)
    check(hear("HEARTH_USED") == used + 4 and DB.hearth.inst == 1, "hearthing across a loading screen learns it once")
    check(Hearth.GetUsable() == DB.hearth, "usable where it was learned")
    -- Out of a dungeon, where there is no position.
    H.player = { inst = 36 }
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-7", 8690)
    H.Advance(5)
    check(hear("HEARTH_USED") == used + 4, "still inside, the hearth isn't over")
    H.player = { x = 700, y = 700, inst = 0 }
    H.Advance(1)
    check(hear("HEARTH_USED") == used + 5 and DB.hearth.x == 700, "hearthing out of a dungeon learns the place")
    H.itemCooldown = { H.now - 60, 3600 }
    _, why = Hearth.GetUsable()
    check(why == "on cooldown (59 min)", "on cooldown: " .. tostring(why))
    H.itemCooldown = { 0, 0 }
    H.itemCount = 0
    _, why = Hearth.GetUsable()
    check(why == "no hearthstone in bags", "not in the bags: " .. tostring(why))
    H.itemCount = 1
    S:Set("useHearth", false)
    _, why = Hearth.GetUsable()
    check(why == "off in settings", "switched off: " .. tostring(why))
    S:Set("useHearth", true)
    Hearth.DropOutdated()
    check(DB.hearth, "a place learned by the teleport is kept at login")
    DB.hearth = { bind = "Razor Hill", x = 1, y = 2, inst = 0 }
    Hearth.DropOutdated()
    check(not DB.hearth and H.Printed("Use your hearthstone once"), "a place an older version saved is dropped, and the player told")
    G.GetBindLocation = realBind
    H.player = { x = 100, y = 100, inst = 0 }
    Route.Plan("test")
    H.Advance(2.5)
    noErrors("hearthstone")
end

-- Zoning: inside an instance there is no position, so the route waits; it plans again on zoning out.
do
    H.player = { inst = 0 }
    Route.Plan("test")
    H.Advance(0.3)
    check(Route.waitingForPosition and Route.current, "without a position the route is kept and waits")
    H.Fire("ZONE_CHANGED_NEW_AREA")
    H.Advance(0.3)
    check(Route.waitingForPosition, "zoning still without a position keeps waiting")
    H.player = { x = 100, y = 100, inst = 0 }
    H.Fire("ZONE_CHANGED_NEW_AREA")
    H.Advance(0.5)
    check(not Route.waitingForPosition and Route.current.reason == "zoned", "zoning out plans again: " .. tostring(Route.current.reason))
    local at = Route.current.plannedAt
    H.Fire("ZONE_CHANGED_NEW_AREA")
    H.Advance(0.5)
    check(Route.current.plannedAt == at, "zoning with a route in hand doesn't plan again")
    noErrors("zoning")
    -- Goldshire's flight master stands next to Marshal Dughan, so the flight map checks above have
    -- already announced arriving there; the arrival checks below start afresh.
    ns.Alerts.Reset()
end

-- In the Deeprun Tram the route stays and shows the ride; coming out plans again. Both ways the client
-- may put it: a position on the tram's own map, or none.
do
    local Flights, transports, player = ns.Flights, ns.Data.transports, H.player
    local target
    for _, leg in ipairs(Route.current.legs) do if leg.cand.inst == 0 then target = leg end end
    local c = target.cand
    local from, to = { x = c.x + 20000, y = c.y }, { x = c.x + 10, y = c.y }
    ns.Data.transports = { { "tram", "Deeprun Tram", 1, 0, from.x, from.y, 0, to.x, to.y }, { "tram", "Deeprun Tram", 1, 0, to.x, to.y, 0, from.x, from.y } }
    S:Set("mapDashed", false) -- one line per step, to count them
    -- (The third: HereBeDragons takes the tram's instance for the city's.)
    for _, inside in ipairs({ { x = 68, y = 2491, inst = 369 }, {}, { x = 68, y = 2491, inst = 0 } }) do
        local how = inside.inst == 0 and " (a position taken for the city's)" or inside.x and " (a position on its map)" or " (no position)"
        H.player = { x = from.x + 100, y = from.y, inst = 0 }
        Flights.Invalidate()
        Route.Plan("test")
        H.Advance(2)
        Route.SetNext(target.stop.key)
        H.Advance(2)
        local leg = Route.Next()
        if check(leg.transit and leg.transit.kind == "tram", "the leg goes by tram" .. how) then
            check(trackerTexts():find("Tram: ", 1, true), "the tracker has a row for the tram" .. how)
            check(ns.UICommon.ActionText(leg):find("^Take the tram at "), "the action line sends you to it" .. how)
            local mapStats = ns.MapLines.stats
            local before = mapStats.lines + mapStats.skippedLegs
            check(leg.steps[1].kind == "walk", "the leg opens with the walk to the tram" .. how)
            H.player = inside
            G.GetInstanceInfo = function() return "Deeprun Tram", "none", 0, "", 0, 0, false, 369 end
            H.Fire("PLAYER_ENTERING_WORLD")
            H.Fire("ZONE_CHANGED_NEW_AREA")
            H.Advance(5)
            check(Route.Next() == leg, "the route stays as it is in the tram" .. how)
            check(tracker.action._text:find("Ride the tram to ", 1, true), "the action line shows the ride" .. how .. ": " .. tostring(tracker.action._text))
            check(not (G.QuestRunnerArrow and G.QuestRunnerArrow:IsShown()), "no arrow in the tram" .. how)
            check(not Flights.PlayerPosition(), "no position to plan from in the tram" .. how)
            local after = mapStats.lines + mapStats.skippedLegs
            check(after == before - 1, ("the map drops the walk to the tram, and only that%s: %d lines, %d before"):format(how, after, before))
            leg.cost = leg.cost + 5000 -- planned from far away
            check(ns.Legs.LegTime(leg, 1) < 5000, "the time left counts the ride, not the way to the tram" .. how)
            leg.cost = leg.cost - 5000
            local pick = Route.current.legs[2].stop.key
            Route.SetNext(pick)
            Route.Refine() -- must not undo the pick
            Route.Plan("in the tram")
            H.Advance(2)
            check(Route.Next() == leg and Route.waitingForPosition, "planning in the tram waits" .. how)
            H.player = { x = to.x + 5, y = to.y, inst = 0 }
            G.GetInstanceInfo = nil
            H.Advance(5)
            check(Route.current.reason == "left the tram" and not Route.waitingForPosition, "coming out plans again" .. how .. ": " .. Route.current.reason)
            check(not (Route.Next().transit and Route.Next().transit.kind == "tram"), "and not back through the tram" .. how)
            check(Route.current.fixedFirstKey == pick and Route.Next().stop.key == pick, "the stop picked during the ride comes first" .. how)
        end
    end
    G.GetInstanceInfo = nil
    S:Set("mapDashed", true)
    ns.Data.transports, H.player = transports, player
    Flights.Invalidate()
    Route.Plan("test")
    H.Advance(3)
    ns.Alerts.Reset()
    noErrors("riding the tram")
end

-- A hearth before a tram ride: every display says to hearth, none points at the tram far away.
do
    local transports, player, DB = ns.Data.transports, H.player, G.QuestRunnerCharDB
    local target
    for _, leg in ipairs(Route.current.legs) do if leg.cand.inst == 0 then target = leg end end
    local c = target.cand
    local from, to = { x = c.x + 20000, y = c.y }, { x = c.x + 10, y = c.y }
    ns.Data.transports = { { "tram", "Deeprun Tram", 1, 0, from.x, from.y, 0, to.x, to.y } }
    H.player = { x = c.x + 40000, y = c.y, inst = 0 }
    DB.hearth = { bind = "Goldshire", x = from.x + 600, y = from.y, inst = 0, version = 2 }
    local waypoints, onTarget = 0, nil
    G.TomTom = {
        AddWaypoint = function() waypoints = waypoints + 1; return {} end,
        RemoveWaypoint = function() waypoints = waypoints - 1 end,
        RegisterCallback = function(_, _, fn) onTarget = fn end,
    }
    ns.Flights.Invalidate()
    Route.Plan("test")
    H.Advance(2)
    Route.SetNext(target.stop.key)
    H.Advance(2)
    local leg = Route.Next()
    if check(leg.viaHearth and leg.transit and leg.transit.kind == "tram", "the leg goes by hearth, then tram") then
        local texts = trackerTexts()
        check(texts:find("a%. [^\n]*Hearth to Goldshire"), "the hearth is the first step: " .. texts)
        check(texts:find("b%. Walk to ") and texts:find("c%. [^\n]*Tram: "), "the walk and the tram follow it")
        local arrow = G.QuestRunnerArrow
        check(waypoints == 0, "no TomTom waypoint before the hearth")
        check(arrow and arrow:IsShown() and arrow.title._text:find("^Hearth to Goldshire"), "the built-in frame says to hearth")
        check(arrow.dist._text == "use your hearthstone" and arrow.arrow._texture == ns.UICommon.HEARTH_ICON, "with the hearthstone, not an arrow")
        local away = H.player
        H.player = { x = c.x, y = c.y, inst = 0 }
        H.Advance(0.5)
        check(Route.Next() == leg and arrow.dist._text ~= "use your hearthstone" and not arrow.title._text:find("Hearth to", 1, true),
            "at the stop without hearthing, the frame no longer says to hearth: " .. arrow.title._text)
        H.player = away
        H.Advance(0.5)
        check(arrow.dist._text == "use your hearthstone" and arrow.title._text:find("^Hearth to"), "and says it again away from it")
        S:Set("autoPlan", false)
        local pick = Route.current.fixedFirstKey
        check(pick == target.stop.key, "the stop was picked to go to first")
        onTarget("ArrowTargetChanged", { title = "the player's own" })
        H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-8", 8690)
        H.itemCooldown = { H.now, 3600 }
        H.player = { x = from.x + 600, y = from.y, inst = 0 }
        H.Advance(3)
        leg = Route.Next()
        check(not leg.viaHearth and leg.transit and leg.transit.kind == "tram", "after the hearth, the tram is next, even with autoPlan off")
        check(Route.current.fixedFirstKey == pick and leg.stop.key == pick, "and the stop picked to go to first is still first")
        check(waypoints == 0 and not arrow:IsShown(), "a waypoint the player set before hearthing keeps TomTom's arrow")
        onTarget("ArrowTargetChanged", nil)
        H.Advance(0.1)
        check(waypoints == 1 and not arrow:IsShown(), "and once it's gone, TomTom's arrow points at the tram")
        -- Hearthing before the route's hearth comes up: that later leg can't use it any more.
        Route.current.legs[#Route.current.legs].viaHearth = true
        local at = Route.current.plannedAt
        H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-9", 8690)
        H.Advance(1)
        H.player = { x = from.x + 300, y = from.y, inst = 0 }
        H.Advance(3)
        check(Route.current.plannedAt > at and Route.current.reason == "hearth used", "a hearth used early plans again, even with autoPlan off")
        S:Set("autoPlan", true)
        S:Set("arrowSource", "builtin")
        H.Advance(0.5)
        check(arrow:IsShown() and arrow.arrow._texture ~= ns.UICommon.HEARTH_ICON, "the built-in arrow is an arrow again")
        S:Set("arrowSource", "tomtom")
    end
    G.TomTom, DB.hearth, H.itemCooldown = nil, nil, { 0, 0 }
    ns.Data.transports, H.player = transports, player
    ns.Flights.Invalidate()
    Route.Plan("test")
    H.Advance(3)
    ns.Alerts.Reset()
    noErrors("a hearth before the tram")
end

-- Up through the Darnassus portal: shown on the way, planned again on the far side.
do
    local transports, player = ns.Data.transports, H.player
    local target
    for _, leg in ipairs(Route.current.legs) do if leg.cand.inst == 0 then target = leg end end
    local c = target.cand
    -- Only the treetop bars a walk, so the stop is reached by a portal from far off instead.
    local from, to = { x = c.x + 20000, y = c.y }, { x = c.x + 10, y = c.y }
    ns.Data.transports = { { "portal", "Portal", 3, 0, from.x, from.y, 0, to.x, to.y, nil, 1457 } }
    H.player = { x = from.x + 100, y = from.y, inst = 0 }
    ns.Flights.Invalidate()
    Route.Plan("test")
    H.Advance(2)
    Route.SetNext(target.stop.key)
    H.Advance(2)
    local leg = Route.Next()
    if check(leg.transit and leg.transit.kind == "portal", "the leg goes by portal") then
        check(trackerTexts():find("Portal: ", 1, true), "the tracker has a row for the portal")
        check(ns.UICommon.ActionText(leg):find("^Take the portal at .* to Darnassus"), "the action line sends you to it")
        check(ns.Legs.NavPoint(leg) == leg.transit.from, "the arrow points at it")
        H.player = { x = to.x + 5, y = to.y, inst = 0 }
        H.Advance(3)
        check(Route.current.reason == "crossed by portal", "coming out plans again: " .. Route.current.reason)
        check(not Route.Next().transit, "and walks on from there")
        check(Route.current.fixedFirstKey == target.stop.key and Route.Next().stop.key == target.stop.key,
            "the stop picked to go to first stays first")
    end
    ns.Data.transports, H.player = transports, player
    ns.Flights.Invalidate()
    Route.Plan("test")
    H.Advance(3)
    ns.Alerts.Reset()
    noErrors("the portal ride")
end

-- Arrival alert -------------------------------------------------------------------------------
local dKey
for _, leg in ipairs(Route.current.legs) do if leg.stop.name == "Marshal Dughan" then dKey = leg.stop.key end end
H.player.x, H.player.y = 100, 100
Route.SetNext(dKey)
H.Advance(0.5)
H.player.x, H.player.y = 500, 500
H.banners = {}
H.Advance(1)
check(table.concat(H.banners, "\n"):find("Talk to Marshal Dughan to turn in 2 quests"), "arrival alert: " .. table.concat(H.banners, " | "))
local n = #H.banners
H.Advance(2)
check(#H.banners == n, "arrival alerts once")
check(tracker.action._text and tracker.action._text:find("Talk to Marshal Dughan"), "action line says to talk to the NPC")
check(#H.sounds > 0, "alerts play a sound")
noErrors("arrival")

-- Auto turn-in: talking to a finisher, window by window. The mock's conversation (H.dialog) answers
-- the gossip, greeting and quest windows; what the addon picked is in H.dialogLog.
do
    local mark
    local function said()
        local out = {}
        for i, e in ipairs(H.dialogLog) do out[i] = e[1] .. ":" .. tostring(e[2]) end
        return table.concat(out, ",")
    end
    local function talk(event, dialog, frame)
        H.dialogLog, H.dialog = {}, dialog
        if frame then frame:Show() end
        H.Fire(event)
        return said()
    end
    -- Walking away: the windows close, and half a second later what was tried is forgotten.
    local function goodbye(event)
        G.GossipFrame:Hide()
        G.QuestFrame:Hide()
        H.dialog = nil
        H.Fire(event or "GOSSIP_CLOSED")
        H.Advance(0.6)
    end
    local set = Route.QuestSet()
    check(set[1] and set[2] and not set[55], "the route turns in quests 1 and 2")
    local gossip = { gossip = {
        { questID = 9, title = "Boar Hunt", isComplete = false },
        { questID = 777, title = "On Questie's list", isComplete = true },
        { questID = 55, title = "Not in the route", isComplete = true },
        { questID = 1, title = "Report to Dughan", isComplete = true },
        { questID = 2, title = "Wolves of Elwynn", isComplete = true } } }
    local got = talk("GOSSIP_SHOW", gossip, G.GossipFrame)
    check(got == "select:1", "gossip: the route's first ready quest is picked, not an unfinished one, one Questie "
        .. "blocks or one off the route: " .. got)
    -- The game closes the gossip window as it opens the quest window: that is not the end.
    G.GossipFrame:Hide()
    G.QuestFrame:Show()
    H.Fire("GOSSIP_CLOSED")
    H.Advance(0.6)
    got = talk("QUEST_PROGRESS", { quest = { questID = 1, completable = true } })
    check(got == "complete:1", "quest progress: the picked quest is completed: " .. got)
    got = talk("QUEST_COMPLETE", { quest = { questID = 1, choices = {} } })
    check(got == "reward:0", "quest complete: a quest with no reward to choose is handed in: " .. got)
    G.QuestFrame:Hide()
    G.GossipFrame:Show()
    H.Fire("QUEST_FINISHED")
    H.Advance(0.6)
    got = talk("GOSSIP_SHOW", gossip)
    check(got == "select:2", "the next quest is picked, not the one already handed in: " .. got)
    got = talk("QUEST_PROGRESS", { quest = { questID = 2, completable = false } }, G.QuestFrame)
    check(got == "", "a quest the game can't complete yet is left alone: " .. got)
    goodbye("QUEST_FINISHED")
    got = talk("GOSSIP_SHOW", gossip, G.GossipFrame)
    check(got == "select:1", "once every window is closed the next talk starts afresh: " .. got)
    goodbye()
    got = talk("GOSSIP_SHOW", { gossip = { gossip.gossip[1], gossip.gossip[3] } }, G.GossipFrame)
    check(got == "", "an NPC with nothing of yours ready gets no pick: " .. got)
    goodbye()

    mark = #H.prints + 1
    got = talk("QUEST_PROGRESS", { quest = { questID = 2, completable = true, money = 500 } }, G.QuestFrame)
    check(got == "" and H.Printed("costs money", mark), "a quest that costs money is left to you: " .. got)
    got = talk("QUEST_PROGRESS", { quest = { questID = 777, completable = true } }, G.QuestFrame)
    check(got == "", "a quest on Questie's blocklist is left to you: " .. got)
    got = talk("QUEST_PROGRESS", { quest = { questID = 55, completable = true } }, G.QuestFrame)
    check(got == "", "a quest off the route is left to you: " .. got)
    goodbye()
    -- NPCs that are never automated: on Questie's list, or not readable (a secret value).
    H.guid = "Creature-0-0-0-0-666-0"
    check(talk("GOSSIP_SHOW", gossip, G.GossipFrame) == "", "an NPC on Questie's blocklist is left to you")
    H.guid = H.SECRET
    check(talk("GOSSIP_SHOW", gossip) == "", "an NPC whose id is secret is left to you")
    H.guid = "Creature-0-0-0-0-100-0"
    goodbye()
    H.shift = true
    check(talk("GOSSIP_SHOW", gossip, G.GossipFrame) == "", "holding Shift skips the automation")
    H.shift = false
    check(talk("GOSSIP_SHOW", gossip) == "", "and it stays off until the windows close")
    goodbye()
    check(talk("GOSSIP_SHOW", gossip, G.GossipFrame) == "select:1", "the next talk is automated again")
    goodbye()
    S:Set("autoTurnIn", false)
    check(talk("GOSSIP_SHOW", gossip, G.GossipFrame) == "", "nothing happens with auto turn-in off")
    goodbye()
    S:Set("autoTurnIn", true)

    -- A quest greeting window (an NPC with only a list of quests).
    local greeting = { greeting = { { questID = 9, title = "Boar Hunt", isComplete = false },
        { questID = 55, title = "Not in the route", isComplete = true }, { questID = 2, title = "Wolves of Elwynn", isComplete = true } } }
    got = talk("QUEST_GREETING", greeting, G.QuestFrame)
    check(got == "selectIndex:3", "quest greeting: the route's ready quest is picked by its place in the list: " .. got)
    goodbye("QUEST_FINISHED")
    -- Turning in any finished quest, not only the route's.
    S:Set("autoTurnInScope", "any")
    got = talk("QUEST_GREETING", greeting, G.QuestFrame)
    check(got == "selectIndex:2", "with any quest, the first finished one is picked: " .. got)
    goodbye("QUEST_FINISHED")
    got = talk("GOSSIP_SHOW", gossip, G.GossipFrame)
    check(got == "select:55", "and in gossip too, still not one Questie blocks: " .. got)
    goodbye()
    -- Older clients: a greeting without quest ids, gossip without C_GossipInfo.
    local realActiveID, realGossip = G.GetActiveQuestID, G.C_GossipInfo
    G.GetActiveQuestID = nil
    got = talk("QUEST_GREETING", greeting, G.QuestFrame)
    check(got == "selectIndex:2", "a greeting without quest ids still finds the finished quest: " .. got)
    goodbye("QUEST_FINISHED")
    G.C_GossipInfo = nil
    G.GetGossipActiveQuests = function()
        return "Boar Hunt", 10, false, false, false, false, "Wolves of Elwynn", 10, false, true, false, false
    end
    G.SelectGossipActiveQuest = function(i) H.dialogLog[#H.dialogLog + 1] = { "selectIndex", i } end
    got = talk("GOSSIP_SHOW", {}, G.GossipFrame)
    check(got == "selectIndex:2", "the legacy gossip list picks the finished quest: " .. got)
    goodbye()
    S:Set("autoTurnInScope", "route")
    got = talk("GOSSIP_SHOW", {}, G.GossipFrame)
    check(got == "", "without quest ids only 'any quest' can pick from it: " .. got)
    goodbye()
    got = talk("QUEST_GREETING", greeting, G.QuestFrame)
    check(got == "", "nor from a greeting without ids: " .. got)
    goodbye("QUEST_FINISHED")
    G.GetActiveQuestID, G.C_GossipInfo = realActiveID, realGossip
    G.GetGossipActiveQuests, G.SelectGossipActiveQuest = nil, nil

    -- Choosing a reward (WoW Forever has only C_Item for item info): the one that sells for most,
    -- or the item-level upgrade with "upgrade".
    S:Set("autoTurnInScope", "any")
    local choices = {
        { link = "item:1", sell = 500, equip = "INVTYPE_CHEST", ilvl = 30 },
        { link = "item:2", sell = 900, equip = "INVTYPE_FINGER", ilvl = 20 },
        { link = "item:3", sell = 100, equip = "INVTYPE_HEAD", ilvl = 40 },
    }
    H.equipped = { [1] = "item:equipped-head" }
    mark = #H.prints + 1
    got = talk("QUEST_COMPLETE", { quest = { questID = 4242, choices = choices } }, G.QuestFrame)
    check(got == "reward:2" and H.Printed("reward: item:2 %(sells for 900c%)", mark), "reward: the one that sells for most: " .. got)
    S:Set("rewardRule", "upgrade")
    got = talk("QUEST_COMPLETE", { quest = { questID = 4242, choices = choices } })
    check(got == "reward:3" and H.Printed("upgrade, %+40 item level", mark), "reward: the item-level upgrade: " .. got)
    S:Set("rewardRule", "manual")
    got = talk("QUEST_COMPLETE", { quest = { questID = 4242, choices = choices } })
    check(got == "", "reward: left to you when set to choose yourself: " .. got)
    S:Set("rewardRule", "vendor")
    choices[2].loading = true
    got = talk("QUEST_COMPLETE", { quest = { questID = 4242, choices = choices } })
    check(got == "", "reward: waits while item info loads")
    choices[2].loading = nil
    H.Advance(0.4)
    got = said()
    check(got == "reward:2", "and picks once it has loaded: " .. got)
    choices[2].loading = true
    mark = #H.prints + 1
    talk("QUEST_COMPLETE", { quest = { questID = 4242, choices = choices } })
    H.Advance(2.5)
    check(said() == "" and H.Printed("could not read reward info", mark), "item info that never loads is left to you")
    choices[2].loading = nil
    goodbye("QUEST_FINISHED")
    S:Set("autoTurnInScope", "route")
    H.equipped = nil

    G.Questie.db = { profile = { autocomplete = true } }
    mark = #H.prints + 1
    S:Set("questieWarn", false)
    S:Set("questieWarn", true)
    check(H.Printed("Questie's auto%-complete is also on", mark), "Questie's auto-complete being on too is pointed out")
    G.Questie.db = nil
    noErrors("auto turn-in")
end

-- Broker and minimap button -----------------------------------------------------------------
local obj = H.ldb.objects.QuestRunner
check(obj and obj.text:find("%d+ quests?") and not obj.text:find("/"), "data broker text counts what's left: " .. tostring(obj and obj.text))
check(tracker.count._text:find("%d+ quests?") and not tracker.count._text:find("/"),
    "tracker title counts what's left: " .. tostring(tracker.count._text))
local mb = G.QuestRunnerMinimapButton
check(mb and mb:IsShown(), "minimap button shown")
mb._scripts.OnEnter(mb)
check(table.concat(tt._lines, "\n"):find("Next:"), "minimap button tooltip shows the next step")
mb._scripts.OnClick(mb, "LeftButton")
check(not tracker:IsShown(), "minimap button hides the tracker")
mb._scripts.OnClick(mb, "LeftButton")
check(tracker:IsShown(), "and shows it again")
mb._scripts.OnClick(mb, "RightButton")
check(findItem(H.menus[#H.menus], "Re%-plan"), "minimap right-click opens the route menu")
mb._scripts.OnDragStart(mb)
mb._scripts.OnUpdate(mb, 0.1)
mb._scripts.OnDragStop(mb)
check(G.QuestRunnerDB.ui.minimapAngle ~= nil, "dragging the minimap button saves its place")
S:Set("minimapButton", false)
check(not mb:IsShown(), "minimap button switches off")
S:Set("minimapButton", true)
noErrors("broker")

-- Announce -----------------------------------------------------------------------------------
H.group = "PARTY"
ns.Menu.Announce()
local msg = H.chat[#H.chat]
check(msg and msg.channel == "PARTY" and msg.text:find("^QuestRunner: %d+ stops") and #msg.text <= 255, "announce posts the route to party")
H.group = nil
noErrors("announce")

-- TomTom arrow follows objective progress -----------------------------------------------------
local q4 = H.QuestByID(4)
do
    -- A stand-in for TomTom: waypoints are tables, as TomTom's are; the crazy arrow shows one title.
    local wps, added, arrowTitle = {}, 0, nil
    G.TomTom = {
        AddWaypoint = function(_, map, x, y, opts)
            local uid = { title = opts.title }
            wps[uid], added = true, added + 1
            if opts.crazy then arrowTitle = opts.title end
            return uid
        end,
        RemoveWaypoint = function(_, uid) wps[uid] = nil end,
        SetCrazyArrow = function(_, uid, dist, title) arrowTitle = title end,
    }
    local function count()
        local c = 0
        for _ in pairs(wps) do c = c + 1 end
        return c
    end
    local function setKills(kills)
        q4.objectives[1].have, q4.objectives[1].text = kills, ("Murloc Forager slain: %d/10"):format(kills)
        H.Fire("QUEST_LOG_UPDATE")
        H.Advance(1)
    end
    local _, objLeg = legIndex(function(l) return l.stop.kind == "objective" and l.stop.quest.questID == 4 end)
    if check(objLeg, "an objective stop for the TomTom arrow") then
        Route.SetNext(objLeg.stop.key)
        H.Advance(0.5)
        check(count() == 1 and arrowTitle and arrowTitle:find("2/10"), "TomTom arrow shows the objective count: " .. tostring(arrowTitle))
        local before = added
        setKills(5)
        check(arrowTitle and arrowTitle:find("5/10"), "TomTom arrow follows the new count: " .. tostring(arrowTitle))
        check(added == before and count() == 1, "a new count retitles the waypoint instead of replacing it")
        G.TomTom.SetCrazyArrow = nil
        setKills(6)
        check(arrowTitle and arrowTitle:find("6/10") and count() == 1, "without SetCrazyArrow the waypoint is replaced: " .. tostring(arrowTitle))
        before = added
        local reach = S:Get("arrivalDistance")
        S:Set("arrivalDistance", reach + 5)
        -- An area target arrives by its own radius, so only a point target depends on the setting.
        local area = ns.Legs.NavTarget(Route.Next()).area
        check(added == (area and before or before + 1) and count() == 1,
            "the arrival distance setting replaces the waypoint only when it applies")
        S:Set("arrivalDistance", reach)
    end
    S:Set("arrowSource", "builtin")
    check(count() == 0, "switching to the built-in arrow removes the TomTom waypoint")
    G.TomTom = nil
    S:Set("arrowSource", "tomtom")
    Route.Plan("test")
    H.Advance(0.5)
end
noErrors("tomtom arrow")

-- Shortest Path Forever's walking paths ---------------------------------------------------------
do
    check(not ns.Walks.Active(), "no walking paths without Shortest Path Forever")
    -- Every SPF walk is three times the straight line and bends beside the middle; answers come late.
    -- The mock's maps are all 1000 yd across, so a place is world yards / 1000.
    local calls = { estimates = 0, paths = 0, live = 0 }
    local refuse
    local navVersion = "nav/test"
    G.ShortestPathForever = { API = { version = 2, minor = 16,
        NavVersion = function() return navVersion end,
        EstimateWalks = function(owner, from, targets, cb)
            if refuse then return nil, refuse end
            calls.estimates = calls.estimates + 1
            check(type(owner) == "string" and #targets >= 1 and #targets <= 256, "EstimateWalks gets an owner and 1-256 targets")
            G.C_Timer.After(0.2, function()
                local out = {}
                for i, t in ipairs(targets) do
                    out[i] = math.sqrt(((t.x - from.x) * 1000) ^ 2 + ((t.y - from.y) * 1000) ^ 2) * 3
                end
                cb(out)
            end)
            return function() end
        end,
        WalkPath = function(owner, from, to, cb)
            if refuse then return nil, refuse end
            if from == "player" then
                calls.live = calls.live + 1
                from = { map = 1415, x = H.player.x / 1000, y = H.player.y / 1000 }
            else
                calls.paths = calls.paths + 1
            end
            local mid = { map = from.map, x = (from.x + to.x) / 2 + 0.05, y = (from.y + to.y) / 2 }
            G.C_Timer.After(0.2, function()
                cb({ waypoints = { from, mid, to }, yards = 999, navVersion = navVersion })
            end)
            return function() end
        end,
    } }
    local wasAt = H.player
    H.player = { x = 150, y = 300, inst = 0 }
    S:Set("arrowSource", "builtin")
    Route.Plan("test")
    H.Advance(12)
    check(ns.Walks.Active() and calls.estimates > 0, "walks are measured once SPF is there (" .. calls.estimates .. " searches)")
    check(Route.current.refined and ns.Walks.stats.replans >= 1,
        "walks well off the guess re-plan the route (" .. tostring(Route.current.reason) .. ")")
    local a, b
    for _, leg in ipairs(Route.current.legs) do
        if leg.cand.inst == 0 then if a then b = b or leg.cand else a = leg.cand end end
    end
    local yards = a and b and ns.Walks.Yards(a, b)
    local line = a and b and math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
    check(yards and math.abs(yards - line * 3) < 30, ("a walk between two stops is SPF's (%s yd, straight %s)"):format(tostring(yards), tostring(line)))
    check(yards and math.abs(ns.Walks.Time(a, b) - yards / ns.Flights.GroundSpeed() * 1.1) < 0.01, "and timed at your ground speed, plus a tenth")
    -- Walks between a flight point and a dock are measured too, and the network is built from them.
    local network, fp, dock = ns.Flights.Network(), nil, nil
    for i, node in ipairs(network.nodes) do
        if node.id == 2 then fp = i elseif node.kind == "dock" and node.inst == 0 then dock = i end
    end
    local toDock = fp and dock and ns.Walks.Yards(network.nodes[fp], network.nodes[dock])
    check(toDock and math.abs(network.T[fp][dock] - toDock / ns.Flights.GroundSpeed() * 1.1) < 0.01,
        "the walk from a flight point to a dock is measured and used: " .. tostring(toDock))

    -- The arrow heads for the live path's bend, the map draws the bends.
    local target = ns.Legs.NavTarget(Route.Next())
    local bend, along = ns.Walks.Steer(target)
    check(calls.live > 0 and bend and along and along > 0, ("the arrow follows the live path (%d asked, bend %s)"):format(calls.live, tostring(bend)))
    check(calls.paths > 0, "the next legs' paths are asked for (" .. calls.paths .. ")")
    -- TomTom along the path: QuestRunner takes its arrow over, points it at the bend and puts the
    -- yards left along the path where TomTom shows its distance; the waypoint stays on the stop.
    do
        local wp, hijack, shown, dir, targetChanged
        G.TomTom = {
            AddWaypoint = function(_, map, x, y, opts)
                wp = { title = opts.title, map = map, x = x, y = y }
                if targetChanged then targetChanged("ArrowTargetChanged", wp) end
                return wp
            end,
            RemoveWaypoint = function(_, uid) if wp == uid then wp = nil end end,
            SetCrazyArrow = function(_, uid, dist, title)
                uid.title = title
                if targetChanged then targetChanged("ArrowTargetChanged", uid) end
            end,
            RegisterCallback = function(_, event, fn) if event == "ArrowTargetChanged" then targetChanged = fn end end,
            HijackCrazyArrow = function(_, fn) hijack = fn end,
            ReleaseCrazyArrow = function() hijack = nil end,
            CrazyArrowIsHijacked = function() return hijack ~= nil end,
            SetCrazyArrowDirection = function(_, angle) dir = angle end,
            SetCrazyArrowColor = function() end,
            SetCrazyArrowTitle = function(_, title, status, tta) shown = { title = title, status = status, tta = tta } end,
            GetFormattedDistance = function(_, yd) return ("%d yards away"):format(yd) end,
        }
        S:Set("arrowSource", "tomtom")
        H.Advance(0.5)
        local map, mx, my = ns.Flights.MapPosition(target)
        check(hijack and wp and wp.map == map and wp.x == mx and wp.y == my,
            "on a walking path QuestRunner holds TomTom's arrow, with the waypoint on the stop")
        if hijack then hijack(nil, 0.1) end
        local _, along1 = ns.Walks.Steer(target)
        check(shown and dir and shown.status == ("%d yards away"):format(along1) and shown.title == wp.title,
            ("TomTom's distance is the yards left along the path: %s (along %d)"):format(shown and shown.status or "nothing shown", along1))
        -- The arrow looks ahead along the path, or straight at the stop with that setting, and only its
        -- direction differs.
        local function bearingTo(x, y)
            local angle = G.__HBD:GetWorldVector(0, H.player.x, H.player.y, x, y)
            return (angle + math.pi) % (2 * math.pi) - math.pi
        end
        local function points(x, y) return dir and math.abs(dir - bearingTo(x, y)) < 0.01 end
        local ax, ay = ns.Walks.Aim(target)
        check(ax and points(ax, ay) and not points(target.x, target.y), "TomTom's arrow points ahead along the path")
        local status, path = shown.status, ns.Walks.LivePath(target)
        S:Set("arrowDirection", "stop")
        hijack(nil, 0.1)
        check(points(ax, ay), "a new direction doesn't jump")
        for _ = 1, 20 do
            H.Advance(0.1)
            if hijack then hijack(nil, 0.1) end
        end
        check(hijack and points(target.x, target.y), "set to the destination, it turns to point straight at the stop")
        check(shown.status == status and ns.Walks.LivePath(target) == path, "with the same yards left and the same path on the maps")
        S:Set("arrowDirection", "path")
        H.player = { x = H.player.x + 3, y = H.player.y + 5, inst = 0 }
        H.Advance(0.6)
        if hijack then hijack(nil, 0.1) end
        local _, along2 = ns.Walks.Steer(target)
        check(along2 and shown.status == ("%d yards away"):format(along2), "and keeps it current as you move: " .. tostring(shown.status))
        -- In combat or an instance the client can hide speed and facing as secret values.
        G.GetUnitSpeed = function() return H.SECRET end
        G.GetPlayerFacing = function() return H.SECRET end
        H.errors = {}
        H.player = { x = H.player.x + 3, y = H.player.y + 5, inst = 0 }
        H.Advance(0.6)
        if hijack then hijack(nil, 0.1) end
        H.Advance(0.3)
        noErrors("secret speed and facing")
        -- A speed that is barely above zero is standing still, not an ETA too big for %d.
        G.GetUnitSpeed = function() return 1e-10 end
        G.GetPlayerFacing = function() return 0 end
        H.player = { x = H.player.x + 3, y = H.player.y + 5, inst = 0 }
        H.Advance(0.6)
        if hijack then hijack(nil, 0.1) end
        local _, along3 = ns.Walks.Steer(target)
        local eta = along3 and math.floor(along3 / ns.Flights.GroundSpeed())
        check(eta and shown.tta == ("%d:%02d"):format(math.floor(eta / 60), eta % 60),
            "a near-zero speed times the arrow at your ground speed: " .. tostring(shown.tta))
        G.GetUnitSpeed, G.GetPlayerFacing = nil, function() return 0 end
        -- The player's own waypoint (/way) takes the arrow: QuestRunner lets go and leaves it be.
        local ours = wp
        if check(targetChanged, "QuestRunner listens for TomTom's arrow target") then
            targetChanged("ArrowTargetChanged", {})
            if hijack then hijack(nil, 0.1) end
            H.Advance(0.6)
            check(not hijack and wp == ours, "a waypoint of the player's own keeps TomTom's arrow")
            targetChanged("ArrowTargetChanged", ours)
            H.Advance(0.6)
            check(hijack, "and QuestRunner takes it again once its waypoint is the target")
        end
        -- Another addon holding the arrow, or a TomTom without the API: the waypoint goes on the
        -- bend, and the yards left are in its title.
        S:Set("arrowSource", "builtin")
        check(not hijack and not wp, "the built-in arrow hands TomTom's arrow back")
        G.TomTom.HijackCrazyArrow = nil
        S:Set("arrowSource", "tomtom")
        H.Advance(0.5)
        local left = wp and tonumber(wp.title:match("(%d+) yd to go$"))
        check(not hijack and left and math.abs(left - along2) <= 10,
            ("without the API TomTom's title gives the yards left: %s (along %d)"):format(wp and wp.title or "no waypoint", along2))
        check(wp and not (wp.x == mx and wp.y == my), "with its waypoint on the bend")
        S:Set("arrowDirection", "stop")
        H.Advance(0.6)
        check(wp and wp.x == mx and wp.y == my and wp.title:find("yd to go$"), "or on the stop, when set to the destination")
        S:Set("arrowDirection", "path")
        -- At the stop the path ends: the arrow goes back to TomTom, with the waypoint on the stop.
        G.TomTom.HijackCrazyArrow = function(_, fn) hijack = fn end
        H.Advance(0.6)
        local was = H.player
        if check(hijack, "with the API back, QuestRunner takes TomTom's arrow again") then
            H.player = { x = target.x, y = target.y, inst = target.inst }
            hijack(nil, 0.1)
            check(not hijack and wp and wp.map == map and wp.x == mx and wp.y == my,
                "at the stop TomTom's arrow is handed back, pointing at the stop")
        end
        -- Dead, the arrow is left to whatever guides you to your corpse, through any route refresh.
        H.player = was
        S:Set("arrowSource", "tomtom")
        H.Advance(0.6)
        check(wp and hijack, "back on the path, QuestRunner has TomTom's arrow")
        H.dead = true
        H.Fire("PLAYER_DEAD")
        check(not wp and not hijack, "dying gives TomTom's arrow up")
        local corpse = {}
        targetChanged("ArrowTargetChanged", corpse)
        ns.Fire("ROUTE_UPDATED", Route.current)
        H.Fire("PLAYER_ALIVE")
        H.Advance(1)
        check(not wp and not hijack, "and a ghost's route refreshes don't take it back")
        S:Set("arrowSource", "builtin")
        check(not (G.QuestRunnerArrow and G.QuestRunnerArrow:IsShown()), "the built-in arrow hides too")
        S:Set("arrowSource", "tomtom")
        H.dead = false
        H.Fire("PLAYER_UNGHOST")
        check(wp, "back alive, the arrow returns to the next stop")
        S:Set("arrowSource", "builtin")
        G.TomTom = nil
        H.player = { x = was.x - 3, y = was.y - 5, inst = 0 }
        H.Advance(4)
    end
    -- Running on along it: the live path is asked for again from where you are.
    local asked = calls.live
    H.Advance(4)
    check(calls.live == asked, "standing still keeps the live path")
    H.player = { x = H.player.x + 15, y = H.player.y + 25, inst = 0 }
    H.Advance(4)
    check(calls.live > asked, "moving on asks for the live path again")
    H.Advance(0.2)
    local mm = ns.MinimapUI.stats
    check(mm.path and mm.lines == 2 and not mm.edge, ("the minimap line follows the live path (%d pieces)"):format(mm.lines))
    -- Zoomed in, the stop is off the minimap: its pin moves to where the path leaves it.
    local view = G.__HBDPins.GetMinimapView
    G.__HBDPins.GetMinimapView = function() return 40, false end
    H.Advance(0.2)
    check(mm.edge and mm.lines >= 1, "zoomed in, the next stop's pin sits where the path leaves the minimap")
    G.__HBDPins.GetMinimapView = view
    H.Advance(0.2)
    check(not mm.edge, "zoomed out again, the pin is back on the stop")
    ns.MapLines.Redraw()
    H.Advance(0.5)
    local withPaths = ns.MapLines.stats.lines
    S:Set("walkingPaths", false)
    H.Advance(1)
    ns.MapLines.Redraw()
    H.Advance(0.5)
    check(ns.MapLines.stats.lines < withPaths, ("walks drawn with their bends (%d lines, %d straight)"):format(withPaths, ns.MapLines.stats.lines))
    check(not ns.Walks.Active() and ns.Walks.Steer(target) == nil and ns.Walks.Time(a, b) == nil,
        "turning walking paths off goes back to straight lines")
    check(not Route.current.refined, "and plans again")
    check(not ns.MinimapUI.stats.path and ns.MinimapUI.stats.lines <= 1, "and the minimap line is straight again (" .. ns.MinimapUI.stats.lines .. ")")

    -- Refused in combat: the searches wait for it to end.
    refuse, H.combat = "combat", true
    local before = calls.estimates
    S:Set("walkingPaths", true)
    H.Advance(2)
    check(calls.estimates == before and ns.Walks.stats.refused == "combat", "no searches in combat")
    refuse, H.combat = nil, false
    H.Fire("PLAYER_REGEN_ENABLED")
    H.Advance(4)
    check(calls.estimates > before, "searches go on after combat")
    -- New walking data: what was learnt is dropped and measured again.
    H.Advance(25)
    before = calls.estimates
    navVersion = "nav/test2"
    Route.Plan("test")
    H.Advance(4)
    check(calls.estimates > before, "new walking data is measured again")
    -- No walking map here: straight lines, no errors.
    refuse = "nodata"
    S:Set("walkingPaths", false)
    S:Set("walkingPaths", true)
    H.Advance(4)
    check(ns.Walks.stats.refused == "nodata" and Route.current, "a place without a walking map keeps straight lines")
    refuse = nil
    -- A flight point far away is measured too: left at its guess, it would beat a nearer, measured one.
    do
        local nodes = ns.Flights.Network().nodes
        local at, was
        for i, node in ipairs(nodes) do if node.inst == 0 and node.kind == "flight" then at, was = i, node end end
        if check(at, "a flight point to move far away") then
            local far = { kind = "flight", id = was.id, name = was.name, inst = 0, x = 9000, y = was.y }
            nodes[at] = far
            local toZone = G.__HBD.GetZoneCoordinatesFromWorldInstance
            G.__HBD.GetZoneCoordinatesFromWorldInstance = function(self, x, y, inst, map)
                if x == far.x then return 0.99, y / 1000 end -- the mock's maps are only 1000 yd across
                return toZone(self, x, y, inst, map)
            end
            Route.Plan("test")
            H.Advance(12)
            check(legIndex(function(l) return l.cand.inst == 0 and ns.Walks.Yards(l.cand, far) end),
                "the walk to a flight point 9000 yd away is measured")
            G.__HBD.GetZoneCoordinatesFromWorldInstance = toZone
            nodes[at] = was
        end
    end
    local printed = #H.prints
    G.SlashCmdList.QUESTRUNNER("debug")
    local said = table.concat(H.prints, "\n", printed + 1)
    check(said:find("walking paths: Shortest Path Forever API 2.16, on"), "/qr debug reports walking paths")
    G.ShortestPathForever = nil
    S:Set("arrowSource", "tomtom")
    Route.Plan("test")
    H.Advance(1)
    check(not ns.Walks.Active(), "walking paths stop when SPF is gone")
    H.player = wasAt
    Route.Plan("test")
    H.Advance(1)
end
noErrors("walking paths")

-- A walk with ledges you can drop off but not climb: 900 yd from the stop to the flight master, 3000 back.
-- Laid out like Morgan's Vigil and a quest in Searing Gorge, with a flight to near the stop.
do
    local wasAt, build = H.player, ns.Stops.Build
    local objectives = S:Get("objectives")
    S:Set("objectives", "off")
    H.player = { x = 100, y = 100, inst = 0 }
    Route.Plan("test")
    H.Advance(2)
    local i = legIndex(function(l) return l.stop.kind == "turnin" and l.cand.inst == 0 end)
    if check(i, "a turn-in to lay the ledges out round") then
        local stop = {}
        for k, v in pairs(Route.current.legs[i].stop) do stop[k] = v end
        stop.cands = { { inst = 0, x = 200, y = 200, map = 1415, mx = 0.2, my = 0.2, name = "Upstairs" } }
        ns.Stops.Build = function() return { stop }, {}, {} end
        withTravel({ nodes = { [1] = { "Low Watch, Steppes", 0, 800, 200, 1, nil }, [2] = { "High Point, Gorge", 0, 200, 800, 1, nil } },
            edges = { 1, 2, 2400, 2, 1, 2400 } }, {}, function()
            S:Set("travelSpeed", "mount")
            local function yards(from, to)
                local d = math.sqrt((from.x - to.x) ^ 2 + (from.y - to.y) ^ 2) * 1000
                return from.x - to.x > 0.3 and d * 5 or d * 1.5
            end
            local function later(cb, answer) G.C_Timer.After(0.2, function() cb(answer) end) return function() end end
            G.ShortestPathForever = { API = { version = 2, minor = 16, NavVersion = function() return "nav/ledges" end,
                EstimateWalks = function(_, from, targets, cb)
                    local out = {}
                    for k, t in ipairs(targets) do out[k] = yards(from, t) end
                    return later(cb, out)
                end,
                WalkPath = function(_, from, to, cb)
                    if from == "player" then from = { map = 1415, x = H.player.x / 1000, y = H.player.y / 1000 } end
                    return later(cb, { waypoints = { from, to }, yards = yards(from, to) })
                end } }
            local function flies() return Route.current.legs[1].flight ~= nil end
            -- Planned at the stop's end first, so the way back is measured before the way there.
            H.player = { x = 230, y = 200, inst = 0 }
            ns.Flights.Invalidate()
            Route.Replan("test")
            H.Advance(30)
            local low, up = { inst = 0, x = 800, y = 200, kind = "flight" }, stop.cands[1]
            local back, exact = ns.Walks.Yards(low, up)
            check(back and math.abs(back - 900) < 1 and not exact, "the way back stands in for a walk not measured yet: " .. tostring(back))
            check(not flies(), "close by, the stop is walked to")
            H.player = { x = 800, y = 200, inst = 0 }
            Route.Replan("test")
            H.Advance(30)
            check(flies(), "the long way up is flown, though the way down is short (" .. tostring(Route.current.legs[1].cost) .. " s)")
            -- Moving on between plans: what was measured where you stood still counts.
            local replans = ns.Walks.stats.replans
            for step = 1, 6 do
                H.player = { x = 800 - step * 12, y = 200, inst = 0 }
                Route.Refine()
                H.Advance(5)
                check(flies(), "and still is " .. step * 12 .. " yd on")
            end
            H.Advance(60)
            check(ns.Walks.stats.replans - replans <= 1, "without planning again and again: " .. ns.Walks.stats.replans - replans)
            -- Only the live path knows: walks from the start are left out of a refined route.
            S:Set("walkingPaths", false)
            S:Set("walkingPaths", true)
            G.ShortestPathForever.API.EstimateWalks = function() return nil, "nodata" end
            Route.Replan("test")
            H.Advance(0.1)
            H.Advance(30)
            check(flies(), "the path's length alone is enough to fly")
            -- The walk you are on is known first: the other searches, slow here, aren't waited for.
            S:Set("walkingPaths", false)
            S:Set("walkingPaths", true)
            local searches = 0
            G.ShortestPathForever.API.EstimateWalks = function(_, from, targets, cb)
                searches = searches + 1
                local out = {}
                for k, t in ipairs(targets) do out[k] = yards(from, t) end
                G.C_Timer.After(searches == 1 and 0.2 or 60, function() cb(out) end)
                return function() end
            end
            G.ShortestPathForever.API.WalkPath = function() return nil, "nodata" end
            H.Advance(30) -- past the gap since the last re-plan
            searches = 0
            S:Set("walkingPaths", false)
            S:Set("walkingPaths", true)
            Route.Replan("test")
            H.Advance(5)
            check(flies() and searches == 2, "the walk you are on being longer plans again at once, with searches still out (" .. searches .. ")")

            -- A new route isn't shown while its first walk is a guess.
            local API = G.ShortestPathForever.API
            local answerAfter, asked, refusal = 1.5, 0, nil
            API.EstimateWalks = function() return nil, "nodata" end
            API.WalkPath = function(_, from, to, cb)
                if refusal then return nil, refusal end
                if from == "player" then
                    asked = asked + 1
                    from = { map = 1415, x = H.player.x / 1000, y = H.player.y / 1000 }
                end
                G.C_Timer.After(answerAfter, function() cb({ waypoints = { from, to }, yards = yards(from, to) }) end)
                return function() end
            end
            local walked = false
            ns.On("ROUTE_UPDATED", function(new)
                if new and new.legs[1] and not new.legs[1].flight then walked = true end
            end)
            local function restart()
                S:Set("walkingPaths", false)
                H.Advance(8) -- the last case's answers are in
                Route.Clear()
                H.player = { x = 800, y = 200, inst = 0 } -- at the flight master
                walked, asked = false, 0
                S:Set("walkingPaths", true) -- forgets the walks and plans
            end
            local function noted(what) return trackerTexts():find(what, 1, true) ~= nil end
            restart()
            H.Advance(1)
            check(Route.measuring and not Route.current and noted("Measuring the way"), "the first route waits for its first walk, and the tracker says so")
            check(ns.Broker.Text() == "measuring", "so does the broker text")
            Route.Plan("again")
            H.Advance(1)
            check(Route.current and flies() and not walked and not Route.measuring, "then it says to fly, never having said to walk")
            check(asked == 1, "a plan made meanwhile waits for the same answer: " .. asked)
            check(not Route.current.guess and not noted("Still measuring"), "and is no guess")

            -- A slow answer: the guess is shown after MEASURE_LIMIT, with a note, and put right later.
            answerAfter = 6
            restart()
            H.Advance(2)
            Route.Plan("again")
            H.Advance(1.5)
            check(Route.current and not flies() and Route.current.guess and noted("Still measuring"), "after 3 s the guess is shown, and said to be one")
            H.Advance(6)
            check(flies() and not Route.current.guess and not noted("Still measuring"), "the late answer still puts it right")

            -- In combat nothing can be measured: the guess at once.
            answerAfter, refusal = 0.2, "combat"
            restart()
            H.Advance(0.2)
            check(Route.current and Route.current.guess, "in combat the guess is shown at once")
            refusal = nil
            H.Advance(8)
            check(flies() and not Route.current.guess, "and put right after it")
            refusal = "nodata"
            restart()
            H.Advance(0.2)
            check(Route.current and not Route.current.guess and not Route.measuring, "without a walking map nothing is waited for")
            refusal = nil

            -- Switched off while waiting.
            answerAfter = 1.5
            restart()
            H.Advance(0.2)
            S:Set("enabled", false)
            check(not Route.measuring, "turning QuestRunner off ends the wait")
            H.Advance(5)
            check(not Route.current, "and no route comes after it")
            S:Set("enabled", true)
            H.Advance(5)

            -- With a route on screen, that one stays until the new one is known.
            restart()
            H.Advance(3)
            S:Set("walkingPaths", false)
            H.Advance(1)
            check(Route.current and not flies(), "straight lines say to walk")
            S:Set("walkingPaths", true)
            Route.Clear()
            H.player = { x = 230, y = 200, inst = 0 }
            Route.Plan("test")
            H.Advance(4)
            local shown = Route.current
            local moved = {}
            for k, v in pairs(stop) do moved[k] = v end
            ns.Stops.Build = function() return { moved }, {}, {} end
            moved.key, moved.cands = stop.key .. ":other", { { inst = 0, x = 800, y = 230, map = 1415, mx = 0.8, my = 0.23, name = "Downstairs" } }
            Route.Plan("test")
            H.Advance(0.5)
            check(Route.current == shown and Route.measuring, "the route shown stays while the next one's first walk is measured")
            H.Advance(4)
            check(Route.current ~= shown and not Route.measuring and Route.current.legs[1].cand.x == 800, "then the new one takes its place")
            ns.Stops.Build = function() return { stop }, {}, {} end
            -- After a ride the route shown is behind you: the new one comes at once.
            restart()
            H.Advance(4)
            H.player = { x = 260, y = 780, inst = 0 }
            Route.Plan("landed", { travelled = true })
            H.Advance(0.1)
            check(not flies() and Route.current.guess and not Route.measuring, "after landing the next walk is shown at once")
            H.Advance(3)
            check(not Route.current.guess, "and is no guess once measured")
        end)
        -- For the cases below: yards between two places, a late answer, and a start with no walk known,
        -- past the gap since the last re-plan.
        local function dist(from, to) return math.sqrt((from.x - to.x) ^ 2 + (from.y - to.y) ^ 2) * 1000 end
        local function here() return { map = 1415, x = H.player.x / 1000, y = H.player.y / 1000 } end
        local function later(delay, cb, answer)
            G.C_Timer.After(delay, function() cb(answer) end)
            return function() end
        end
        local function estimates(from, targets, stretch)
            local out = {}
            for k, t in ipairs(targets) do out[k] = dist(from, t) * stretch end
            return out
        end
        local function planAt(x, y, opts)
            S:Set("walkingPaths", false)
            H.Advance(30)
            H.player = { x = x, y = y, inst = 0 }
            Route.Clear()
            S:Set("walkingPaths", true)
            Route.Plan("test", opts)
        end
        -- A run a little longer than its guess (104 s, really 118) against flying (109 s): laid out like
        -- Nethergarde Keep, the docks and Farholde Keep, where the run was 13% off and stayed on the route.
        withTravel({ nodes = { [1] = { "South Keep, Wastes", 0, 100, 100, 1, nil }, [2] = { "Island Keep, Rivers", 0, 800, 150, 1, nil } },
            edges = { 1, 2, 800, 2, 1, 800 } }, {}, function()
            S:Set("travelSpeed", "mount")
            stop.cands = { { inst = 0, x = 800, y = 660, map = 1415, mx = 0.8, my = 0.66, name = "Dockside" } }
            local API = G.ShortestPathForever.API
            API.EstimateWalks = function() return nil, "nodata" end
            API.WalkPath = function(_, from, to, cb)
                if from == "player" then from = here() end
                local d = dist(from, to)
                return later(0.2, cb, { waypoints = { from, to }, yards = d > 850 and 1200 or d * 1.18 })
            end
            for how, opts in pairs({ ["measured before it is shown"] = {}, ["measured on the way"] = { quiet = true } }) do
                planAt(100, 100, opts)
                H.Advance(10)
                check(Route.current.legs[1].flight, "a run that turns out just slower than flying is flown, " .. how)
                local replans = ns.Walks.stats.replans
                for step = 1, 6 do
                    H.player = { x = 100, y = 100 + step * 5, inst = 0 }
                    H.Advance(5)
                end
                check(Route.current.legs[1].flight and ns.Walks.stats.replans - replans <= 1, "and the route settles on it, " .. how)
            end
        end)
        -- 14% longer than guessed, measured in one search with the flight point by the stop, whose answer
        -- comes first: that one must not pass for what the route counted.
        withTravel({ nodes = { [2] = { "Island Keep, Rivers", 0, 800, 150, 1, nil } }, edges = {} }, {}, function()
            S:Set("travelSpeed", "mount")
            stop.cands = { { inst = 0, x = 800, y = 180, map = 1415, mx = 0.8, my = 0.18, name = "By the keep" } }
            local API = G.ShortestPathForever.API
            API.WalkPath = function() return function() end end -- no answer yet
            API.EstimateWalks = function(_, from, targets, cb) return later(0.2, cb, estimates(from, targets, 1.344)) end
            local replans = ns.Walks.stats.replans
            planAt(100, 100, { quiet = true })
            H.Advance(5)
            check(ns.Walks.stats.replans == replans + 1, "a longer run is noticed though the flight point by the stop was measured first")
        end)
        -- The same with a flight point beside you, measured from the stop while the way there from you isn't
        -- (indoors only the live path knows your floor).
        withTravel({ nodes = { [1] = { "South Keep, Wastes", 0, 100, 100, 1, nil } }, edges = {} }, {}, function()
            S:Set("travelSpeed", "mount")
            stop.cands = { { inst = 0, x = 800, y = 200, map = 1415, mx = 0.8, my = 0.2, name = "Up the road" } }
            local API = G.ShortestPathForever.API
            API.WalkPath = function(_, from, to, cb)
                if from == "player" then from = here() end
                return later(2, cb, { waypoints = { from, to }, yards = dist(from, to) * 1.344 })
            end
            API.EstimateWalks = function(_, from, targets, cb)
                if dist(from, here()) < 1 then return nil, "nodata" end
                return later(0.2, cb, estimates(from, targets, 1.344))
            end
            local replans = ns.Walks.stats.replans
            planAt(100, 130, { quiet = true })
            H.Advance(10)
            check(ns.Walks.stats.replans == replans + 1, "a longer run is noticed though the flight point beside you was measured first")
            H.Advance(30)
            check(ns.Walks.stats.replans == replans + 1, "and only once")
        end)
        G.ShortestPathForever = nil
    end
    ns.Stops.Build = build
    S:Set("objectives", objectives)
    H.player = wasAt
    Route.Plan("test")
    H.Advance(2)
end
noErrors("one-way walks")

-- Objective done, then turn everything in ----------------------------------------------------
q4.objectives[1].have, q4.objectives[1].text, q4.complete = 10, "Murloc Forager slain: 10/10", true
H.banners = {}
H.Fire("QUEST_LOG_UPDATE")
H.Advance(1)
check(table.concat(H.banners, "\n"):find("Done: Murloc Forager"), "objective done alert: " .. table.concat(H.banners, " | "))
check(legIndex(function(l) return l.stop.name == "Farmer Ray" end), "the finished quest's turn-in is in the route")
do
    local listed = trackerTexts()
    local qAt = listed:find("ReadyCheck-Ready:12:12:0:0|t Murloc Trouble", 1, true)
    check(qAt and listed:find("Murloc Forager slain", qAt, true), "a finished objective is listed under its quest's name: " .. listed:gsub("\n", " | "))
    S:Set("trackerQuests", false)
    check(trackerTexts():find("ReadyCheck-Ready:12:12:0:0|t Murloc Trouble - Murloc Forager slain", 1, true),
        "without quest lines a finished objective keeps its name after the quest's")
    S:Set("trackerQuests", true)
    H.Advance(ns.Tracker.DONE_SECONDS + 1)
    check(not trackerTexts():find("ReadyCheck-Ready", 1, true), "a finished stop drops off after a minute and a half: "
        .. trackerTexts():gsub("\n", " | "))
end
noErrors("objective done")

-- A quest handed in that the route didn't hold still counts towards the run.
H.Fire("QUEST_TURNED_IN", 999, 100, 0)
H.Advance(1)
check(ns.Run.progress.turnedIn == 1 and ns.Run.progress.xp == 100, "a turn-in off the route counts towards the run")

local guard = 0
while Route.current and #Route.current.legs > 0 and guard < 10 do
    guard = guard + 1
    local leg = Route.current.legs[1]
    for _, q in ipairs(leg.stop.quests) do
        local fq, idx = H.QuestByID(q.questID)
        if fq then
            table.remove(H.quests, idx)
            H.Fire("QUEST_TURNED_IN", q.questID, fq.xp or 0, fq.money or 0)
        end
    end
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
end
check(Route.current and #Route.current.legs == 0, "everything turned in")
check(H.Printed("run summary: 6 quests, 1 objective, 3,150 xp,"), "summary in chat")
check(table.concat(H.banners, "\n"):find("Route done"), "route done alert")
local done = trackerTexts()
-- The unknown Mystery Quest is still ready, so the tracker says nothing is left to route (not
-- "all turned in") and keeps its note.
check(done:find("Nothing left the route can take you to") and done:find("3,150 xp"), "tracker shows the summary")
check(done:find("no known turn%-in NPC"), "and the note about the quest it couldn't route")
check(G.QuestRunnerMinimapButton.count._text == "", "minimap button count clears")
check(H.ldb.objects.QuestRunner.text == "done", "broker says done")
G.QuestRunnerMinimapButton._scripts.OnEnter(G.QuestRunnerMinimapButton)
check(table.concat(tt._lines, "\n"):find("This run: 6 quests, 1 objective, 3,150 xp"),
    "minimap tooltip has the run's totals: " .. table.concat(tt._lines, " | "))
-- The run is over: a later turn-in doesn't change its totals.
H.Fire("QUEST_TURNED_IN", 998, 100, 0)
H.Advance(1)
check(ns.Run.progress.turnedIn == 6, "a turn-in after the run ended isn't counted: " .. ns.Run.progress.turnedIn)
noErrors("turn-ins")

-- Unticked open quest: the note offers to tick it, which brings it into the route.
do
    local nr = noteRow("open quest unticked")
    if check(nr, "note for the unticked open quest: " .. trackerTexts():gsub("\n", " | ")) then
        nr._scripts.OnEnter(nr)
        check(table.concat(G.GameTooltip._lines, "\n"):find("Boar Hunt"), "the note names the quest")
        H.watchFull = true
        nr._scripts.OnClick(nr, "LeftButton")
        local tick = findItem(H.menus[#H.menus], "Tick it")
        if check(tick, "the note's menu offers to tick it") then
            tick.a()
            check(H.Printed("could not tick Boar Hunt"), "a full watch list is explained")
            H.watchFull = false
            tick.a()
            H.Advance(1)
            check(H.QuestByID(9).tracked, "ticking tracks the quest")
            check(not noteRow("open quest unticked"), "the note goes away once ticked")
            local br = questRow(9)
            check(br and br.questReason == "not in the data", "the ticked quest now shows why it is left out")
        end
    end
end
-- Skipping one quest from its row, and bringing it back from the note.
do
    H.quests[#H.quests + 1] = { questID = 20, title = "Late Errand", complete = true, objectives = {}, xp = 10 }
    FQ.quests[20] = { finishedBy = { { 101 } } }
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    local lr = questRow(20)
    if check(lr, "a row for a new ready quest") then
        lr._scripts.OnClick(lr, "RightButton")
        local skip = findItem(H.menus[#H.menus], "Skip this quest")
        if check(skip, "quest menu offers to skip it") then
            skip.a()
            H.Advance(1)
            check(not Route.StopOf(20), "the quest leaves the route")
            local nr = noteRow("skipped by you")
            check(tracker:IsShown() and trackerTexts():find("Nothing left the route can take you to"), "tracker stays up to explain what is left out")
            if check(nr, "skipped note: " .. trackerTexts():gsub("\n", " | ")) then
                nr._scripts.OnClick(nr, "LeftButton")
                local back = findItem(H.menus[#H.menus], "Bring them all back")
                if check(back, "the note can restore everything") then back.a() end
                H.Advance(1)
                check(Route.StopOf(20), "the quest is back in the route")
            end
        end
    end
end
noErrors("ticking and skipping quests")

-- NPC credit that isn't a kill ------------------------------------------------------------------
do
    local wasQuests, wasMode = H.quests, S:Get("objectives")
    local at = { [12] = { { 40, 40 } } }
    FQ.npcs[104] = { name = "Watcher Test", friendlyToFaction = "A", spawns = { [12] = { { 40, 60 } } } }
    FQ.npcs[210] = { name = "Marker", spawns = at } -- invisible: no flags
    FQ.npcs[211] = { name = "Old Sage", friendlyToFaction = "A", npcFlags = 1, spawns = at }
    FQ.npcs[212] = { name = "Sleepy Worker", spawns = at }
    FQ.npcs[213] = { name = "Red Lizard", spawns = at }
    FQ.npcs[214] = { name = "Blue Lizard", spawns = at }
    local id = 80
    -- The next step, target macro, tracker text and unit tooltip line for one objective.
    local function try(objectives, goal, unit)
        id = id + 1
        FQ.quests[id] = { finishedBy = { { 104 } }, objectives = objectives }
        H.quests = { { questID = id, title = "Odd Job", complete = false, objectives = { { text = goal, have = 0, need = 1 } } } }
        S:Set("objectives", "all")
        Route.Clear()
        Route.Plan("test")
        H.Advance(1)
        Route.SetNext("o" .. id .. ".1")
        H.Advance(1)
        local leg = Route.Next()
        if not check(leg and leg.stop.kind == "objective", goal .. ": is routed") then return "", "", "", "" end
        tt:SetOwner(G.UIParent)
        ns.UICommon.LegTooltip(tt, leg, 1)
        local lines = ns.Units.Lines(unit)
        return ns.UICommon.ActionText({ stop = leg.stop, cand = leg.cand }),
            G.QuestRunnerTargetButton:GetAttribute("macrotext"), table.concat(tt._lines, "\n"), lines and lines[1][1] or ""
    end
    local function starts(got, want, what)
        check(got:sub(1, #want) == want and not got:find("Kill"), what .. ": " .. got)
    end

    local act, macro, tip = try({ { { 210, nil, 3 } } }, "Town Bank: 0/1", "Marker")
    starts(act, "Town Bank", "a place credited through an invisible NPC is named alone")
    check(macro == "", "an invisible marker is not targeted: " .. macro)
    check(not tip:find("Marker", 1, true), "nor named in the stop's tooltip: " .. tip)
    local line
    act, macro, _, line = try({ { { 211, nil, 5 } } }, "Hear the tale: 0/1", "Old Sage")
    starts(act, "Talk to Old Sage", "an NPC to talk to")
    check(macro == "/targetexact Old Sage", "an NPC to talk to can be targeted: " .. macro)
    check(line:find("talk for Odd Job", 1, true), "its tooltip says talk: " .. line)
    act, macro = try({ { { 211, nil, 3 } } }, "Tale heard: 0/1", "Old Sage")
    starts(act, "Tale heard", "an event at a real NPC")
    check(macro == "/targetexact Old Sage", "a real NPC of an event can be targeted: " .. macro)
    act, macro, _, line = try({ { { 212, nil, 17 } } }, "Workers woken: 0/1", "Sleepy Worker")
    starts(act, "Workers woken", "an NPC to use something on")
    check(macro == "/targetexact Sleepy Worker", "it can be targeted: " .. macro)
    check(line:find("needed for Odd Job", 1, true), "its tooltip doesn't say kill: " .. line)
    starts((try({ { { 212, "Workers freed" } } }, "Workers freed: 0/1", "Sleepy Worker")), "Workers freed",
        "a text of its own without an icon is not a plain kill")
    act, _, _, line = try({ { { 212, nil, 1 } } }, "Sleepy Worker slain: 0/1", "Sleepy Worker")
    check(act:find("^Kill Sleepy Worker") and not act:find("slain"), "a kill names the mob, not the log's phrase: " .. act)
    check(line:find("kill for Odd Job", 1, true), "its tooltip says kill: " .. line)
    act = try({ nil, nil, nil, nil, { { { 213, 214 }, 213 } } }, "Lizards slain: 0/1", "Red Lizard")
    starts(act, "Lizards slain", "a kill shared by several mobs keeps the log's phrase")
    starts((try({ nil, nil, nil, nil, { { { 213, 214 }, 213, nil, 17 } } }, "Lizards healed: 0/1", "Red Lizard")),
        "Lizards healed", "shared credit that isn't a kill")
    -- A QuestieDB without the icon names: Questie's own are used.
    local icons = fakeLib.Enum.iconTypes
    fakeLib.Enum.iconTypes, G.Questie.ICON_TYPE_TALK = nil, 5
    starts((try({ { { 211, nil, 5 } } }, "Hear the tale: 0/1", "Old Sage")), "Talk to Old Sage", "Questie's icon names")
    G.Questie.ICON_TYPE_TALK = nil
    starts((try({ { { 211, nil, 5 } } }, "Hear the tale: 0/1", "Old Sage")), "Hear the tale", "no icon names at all")
    fakeLib.Enum.iconTypes = icons
    H.quests = wasQuests
    S:Set("objectives", wasMode)
    Route.Clear()
    Route.Plan("test")
    H.Advance(2)
    noErrors("NPC credit that isn't a kill")
end

-- The objective area you're working in stays first ---------------------------------------------
do
    local wasQuests, wasPlayer = H.quests, H.player
    local hearth, flights, slack = S:Get("useHearth"), S:Get("useFlights"), Route.HOLD_SLACK
    -- Two overlapping areas 60 yd apart (world yards are map percent times ten), both south of the
    -- shared turn-in: the best order from between them starts at the north one.
    FQ.npcs[104] = { name = "Watcher Test", friendlyToFaction = "A", spawns = { [12] = { { 40, 60 } } } }
    FQ.npcs[202] = { name = "North Poacher", spawns = { [12] = { { 40, 40 }, { 34, 40 }, { 46, 40 } } } }
    FQ.npcs[203] = { name = "South Lion", spawns = { [12] = { { 40, 46 }, { 34, 46 }, { 46, 46 }, { 80, 46 } } } }
    FQ.quests[50] = { finishedBy = { { 104 } }, objectives = { { { 202 } } } }
    FQ.quests[51] = { finishedBy = { { 104 } }, objectives = { { { 203 } } } }
    local function quest(id, title, goal)
        return { questID = id, title = title, complete = false, xp = 100,
            objectives = { { text = goal .. ": 0/8", have = 0, need = 8 } } }
    end
    local north, south = quest(50, "Poachers", "North Poacher slain"), quest(51, "Lions", "South Lion slain")
    H.quests = { north, south }
    H.player = { x = 400, y = 430, inst = 0 }
    S:Set("useHearth", false)
    S:Set("useFlights", false)
    local function first()
        H.Advance(1)
        local leg = Route.Next()
        return leg and leg.stop.key
    end
    local function plan() Route.Plan("test"); return first() end
    local function fresh() Route.Clear(); return plan() end

    check(fresh() == "o50.1", "unstarted areas are taken in the best order: " .. tostring(first()))
    south.objectives[1].have = 5
    check(plan() == "o51.1", "the started area you're in goes first: " .. tostring(first()))
    local held = Route.Next()
    check(#held.stop.cands == 2 and held.cand.x < 500,
        "the held stop keeps all its areas: " .. #held.stop.cands)
    check(fresh() == "o51.1", "also with no route yet, as at login: " .. tostring(first()))
    local seedSlack = Route.SEED_SLACK
    Route.HOLD_SLACK, Route.SEED_SLACK = 0, 0
    check(plan() == "o50.1", "unless the other order saves more than the slack: " .. tostring(first()))
    Route.HOLD_SLACK, Route.SEED_SLACK = slack, seedSlack
    check(plan() == "o51.1", "started beats the current first stop: " .. tostring(first()))
    south.objectives[1].have = 0
    check(plan() == "o51.1", "the current first stop stays while you're in its area: " .. tostring(first()))
    Route.SetNext("o50.1")
    check(first() == "o50.1", "go here next wins over the held area: " .. tostring(first()))
    south.objectives[1].have = 5
    -- A "go here next" stop that is gone by the next re-plan for walking costs holds nothing back.
    Route.SetNext("o99.1")
    H.Advance(1)
    Route.Refine()
    check(first() == "o51.1", "a gone go-here-next stop doesn't turn holding off: " .. tostring(first()))
    H.player = { x = 400, y = 200, inst = 0 }
    check(fresh() == "o50.1", "outside the areas the best order is used: " .. tostring(first()))

    H.quests, H.player = wasQuests, wasPlayer
    S:Set("useHearth", hearth)
    S:Set("useFlights", flights)
    fresh()
end
noErrors("held objective area")

-- Tips ---------------------------------------------------------------------------------------
check(H.Printed("getting started"), "tips shown on first login")
check(H.Printed("Bind your hearthstone"), "tips mention the hearthstone when it isn't known")
check(not H.Printed("Open any flight master"), "no flight tip when flight points are known")
check(G.QuestRunnerCharDB.tipsShown, "tips are remembered")
G.SlashCmdList.QUESTRUNNER("tips")
G.SlashCmdList.QUESTRUNNER("unskip")
G.SlashCmdList.QUESTRUNNER("announce")
check(H.Printed("not in a group"), "/qr announce explains when not grouped")
noErrors("slash")

-- Settings pages ---------------------------------------------------------------------------------
do
    local P = ns.SettingsPanel
    check(#P.pages == #S.pages and #S.pages == 8, "a main options page plus seven sub-pages")
    local main = H.categories[1]
    check(main and main.name == "QuestRunner" and main.registered and not main.parent, "main category registered with the AddOns list")
    local subs = 0
    for _, c in ipairs(H.categories) do if c.parent == main then subs = subs + 1 end end
    check(subs == 7, "seven sub-categories nested under QuestRunner (" .. subs .. ")")
    check(next(P.widgets) == nil, "a page's widgets wait until it is first opened")
    P.pages[2].frame:Show()
    local built = P.widgets[P.pages[2].def.sections[1].defs[1].key]
    check(built ~= nil and next(P.widgets) ~= nil and not P.widgets[P.pages[3].def.sections[1].defs[1].key],
        "opening a page builds that page only")
    P.pages[2].frame:Hide()
    P.pages[2].frame:Show()
    check(P.widgets[P.pages[2].def.sections[1].defs[1].key] == built, "and only once")
    for _, page in ipairs(P.pages) do
        page.frame:Show()
        page.frame:Hide()
    end
    local missing = {}
    for _, d in ipairs(S.defs) do
        if not (P.widgets[d.key] and d.page and d.section) then missing[#missing + 1] = d.key end
        if d.parent then
            local pd = S.byKey[d.parent]
            if not pd then missing[#missing + 1] = d.key .. " (unknown parent)"
            elseif pd.page ~= d.page then missing[#missing + 1] = d.key .. " (parent on another page)" end
        end
    end
    check(#missing == 0, "every setting has a page, a section and a widget: " .. table.concat(missing, ", "))

    -- Greying out under a parent switch, recursively.
    check(P.widgets.trackerCompact.enabled, "tracker options are live while the tracker is on")
    S:Set("tracker", false)
    P.pages[3].frame:Show()
    S:Set("trackerLocked", true) -- any change refreshes a visible page
    check(P.widgets.trackerCompact.enabled == false and P.widgets.trackerCompact._enabled == false, "tracker options grey out when the tracker is off")
    check(P.widgets.trackerMeasure.enabled == false, "grandchildren grey out too")
    check(P.widgets.trackerScale.enabled, "settings without a parent stay live")
    S:Set("tracker", true)
    S:Set("objectives", "off")
    check(P.widgets.objectiveDetour.enabled == false, "objective options grey out when objectives are off")
    S:Set("objectives", "along")
    check(P.widgets.objectiveDetour.enabled, "and come back")

    -- Reset this page only touches that page.
    S:Set("trackerScale", 1.4)
    S:Set("lineThickness", 6)
    S:ResetPage("tracker")
    check(S:Get("trackerScale") == 1 and S:Get("trackerLocked") == false, "reset page restores its settings")
    check(S:Get("lineThickness") == 6, "reset page leaves other pages alone")
    S:Set("lineThickness", 3)

    -- Opening pages.
    G.SlashCmdList.QUESTRUNNER("config tracker")
    check(H.opened == "Tracker", "/qr config tracker opens the Tracker page (" .. tostring(H.opened) .. ")")
    G.SlashCmdList.QUESTRUNNER("config")
    check(H.opened == "QuestRunner", "/qr config opens the main page")
    G.SlashCmdList.QUESTRUNNER("config nonsense")
    check(H.Printed("no settings page"), "unknown page is explained")
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("get alerts")
    check(H.Printed("Alerts") and H.Printed("alertSound") and not H.Printed("lineColor"), "/qr get <page> lists that page")
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("get")
    check(H.Printed("Route planning") and H.Printed("Auto turn%-in"), "/qr get lists every page with headers")
end
noErrors("settings pages")

-- Experiments ------------------------------------------------------------------------------------
do
    local P = ns.SettingsPanel
    check(G.QuestRunnerDB.settings.expRetired == nil, "a removed experiment's stored value is dropped at load")
    local d = S.byKey.expTest
    check(d.page == "experiments" and d.parent == "experiments" and d.default == false,
        "an experiment is an off-by-default switch under the master switch, on the Experiments page")
    check(S.Page("experiments") == S.pages[#S.pages], "the Experiments page comes last")
    check(S:Get("experiments") and not S:Experiment("expTest"), "experiments start off")
    check(#S:ActiveExperiments() == 0, "no experiment is active by default")
    local changes, recording = {}, true
    ns.On("SETTING_CHANGED", function(key)
        if recording and S:Affects(key, "expTest") then changes[#changes + 1] = key end
    end)
    S:Set("expTest", true)
    check(S:Experiment("expTest") and S:ActiveExperiments()[1] == "expTest", "turning an experiment on")
    S:Set("experiments", false)
    check(not S:Experiment("expTest") and #S:ActiveExperiments() == 0, "the master switch turns every experiment off")
    check(S:Get("expTest"), "and keeps each one's own setting")
    P.Open("experiments")
    P.pages[#P.pages].frame:Show()
    check(P.widgets.expTest and P.widgets.expTest.enabled == false, "experiments grey out under the master switch")
    S:Set("experiments", true)
    check(P.widgets.expTest.enabled and S:Experiment("expTest"), "and come back with it")
    S:Set("enabled", false)
    check(not S:Experiment("expTest"), "experiments are off while QuestRunner is")
    S:Set("enabled", true)
    S:Set("trackerScale", 1.2)
    S:Set("trackerScale", 1)
    recording = false
    check(table.concat(changes, ",") == "expTest,experiments,experiments,enabled,enabled",
        "Affects picks out the changes that matter to an experiment (" .. table.concat(changes, ",") .. ")")
    check(not pcall(S.Experiment, S, "trackerScale") and not pcall(S.Experiment, S, "nonsense"),
        "only experiments are read as experiments")
    local mark = #H.prints + 1
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("experiments on: expTest", mark), "/qr debug lists the experiments that are on")
    G.SlashCmdList.QUESTRUNNER("config experiments")
    check(H.opened == "Experiments", "/qr config experiments opens the page")
    S:ResetPage("experiments")
    check(not S:Get("expTest") and S:Get("experiments"), "resetting the page turns experiments back off")
    mark = #H.prints + 1
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("experiments on: none", mark), "/qr debug says when none are on")
    P.pages[#P.pages].frame:Hide()
end
noErrors("experiments")

-- Every setting can be set ----------------------------------------------------------------------
for _, d in ipairs(S.defs) do
    if d.type == "bool" then
        S:Set(d.key, not S:Get(d.key)); S:Set(d.key, not S:Get(d.key))
    elseif d.type == "choice" then
        for _, c in ipairs(d.choices) do S:Set(d.key, c.value) end
        S:Set(d.key, d.default)
    end
end
H.Advance(1)
noErrors("settings")

-- Rewards on the classic API: read through the selection, which is restored afterwards.
do
    ns.QuestLog.ClearRewardCache()
    H.quests = { { questID = 7, title = "A", complete = true, objectives = {}, xp = 111 },
        { questID = 8, title = "B", complete = true, objectives = {}, xp = 222, money = 5 } }
    H.ClassicQuestLog(true)
    G.SelectQuestLogEntry(1)
    local x7 = ns.QuestLog.Rewards(7)
    local x8, m8 = ns.QuestLog.Rewards(8)
    check(x7 == 111 and x8 == 222 and m8 == 5, ("classic rewards read per quest (%s, %s)"):format(tostring(x7), tostring(x8)))
    check(G.GetQuestLogSelection() == 1, "the quest log selection is restored")
    G.QuestLogFrame = H.NewWidget("Frame", nil, G.UIParent)
    ns.QuestLog.ClearRewardCache()
    check(ns.QuestLog.Rewards(7) == 0, "no selection change while the quest log is open")
    G.QuestLogFrame:Hide()
    check(ns.QuestLog.Rewards(7) == 111, "and it is read once the quest log closes")
    G.QuestLogFrame = nil
    H.ClassicQuestLog(false)
    ns.QuestLog.ClearRewardCache()
end
noErrors("classic rewards")

-- The classic quest log API (no C_QuestLog): the same quests read the same way. Each pass uses its
-- own quest ids, since a quest's group tags are kept once read.
do
    local QL = ns.QuestLog
    local saved = H.quests
    local function ids(list)
        local out = {}
        for i, q in ipairs(list) do out[i] = q.questID end
        return table.concat(out, ",")
    end
    for pass, api in ipairs({ "C_QuestLog", "classic" }) do
        local b = 30 + pass * 10
        H.quests = {
            { header = true, title = "Elwynn Forest" },
            { questID = b, title = "Done Deal", complete = true, objectives = {} },
            { questID = b + 1, title = "Talk To Him", objectives = {}, summary = "Speak with him." },
            { questID = b + 2, title = "Lost Cause", failed = true, objectives = { { text = "Thing: 0/1", have = 0, need = 1 } } },
            { questID = b + 3, title = "Gnoll Paws", tag = 1, level = 12,
                objectives = { { text = "Gnoll Paw: 3/8", have = 3, need = 8 }, { text = "Gnoll Ear: 2/2", have = 2, need = 2 } } },
            { questID = b + 4, title = "Hidden Errand", complete = true, tracked = false, objectives = {} },
            { questID = b + 5, title = "Big Hunt", suggestedGroup = 3, tracked = false,
                objectives = { { text = "Ogre slain: 0/2", have = 0, need = 2 } } },
        }
        H.ClassicQuestLog(api == "classic")
        QL.Changed()
        local ready, set, hidden = QL.GetReady()
        check(ids(ready) == b .. "," .. (b + 1) and set[b] and ids(hidden) == tostring(b + 4),
            api .. ": ready quests, with a quest without objectives, not the failed or unticked one: " .. ids(ready))
        local open, openHidden = QL.GetOpen()
        local gnolls = open[1]
        check(#open == 1 and gnolls.questID == b + 3 and ids(openHidden) == tostring(b + 5),
            api .. ": open quests, not the failed one; the unticked one apart: " .. ids(open))
        local o = gnolls and gnolls.objectives or {}
        check(#o == 2 and o[1].have == 3 and o[1].need == 8 and not o[1].done and o[2].done and o[1].text == "Gnoll Paw: 3/8",
            api .. ": objectives with their progress")
        check(gnolls and ns.QuestLog.GroupText(gnolls.group) == "elite or group quest", api .. ": an elite quest is marked by its tag: " .. tostring(gnolls and gnolls.group))
        check(openHidden[1] and ns.QuestLog.GroupText(openHidden[1].group) == "group quest (3 players)", api .. ": a group quest by its suggested size")
        check(QL.ObjectiveNow(b + 3, 1).have == 3, api .. ": live progress")
        check(QL.Level(b + 3) == 12, api .. ": quest level")
        check(select(2, QL.Text(b + 1)) == "Speak with him.", api .. ": quest text")
        check(not QL.IsTracked(b + 4), api .. ": an unticked quest reads as unticked")
        H.watchFull = true
        check(QL.Track(b + 4) == false, api .. ": ticking fails when the watch list is full")
        H.watchFull = false
        check(QL.Track(b + 4) == true and QL.IsTracked(b + 4), api .. ": ticking a quest")
        H.ClassicQuestLog(false)
    end
    H.quests = saved
    QL.Changed()
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    noErrors("classic quest log")
end

-- Dungeon goal: pick a dungeon, its quests' pickups and earlier quests join the route, the
-- entrance last; ready once everything is picked up; done at the entrance.
do
    local Goal = ns.Goal
    local function leftReason(id)
        for _, l in ipairs(Route.current.goal and Route.current.goal.left or {}) do
            if l.questID == id then return l.reason end
        end
    end
    H.player = { x = 500, y = 500, inst = 0 }
    S:Set("objectives", "off")
    H.Advance(2)
    check(ns.QuestData.DungeonQuestsReady(), "dungeon quests are indexed in the background")
    check(G.QuestRunnerDB.questIndex and G.QuestRunnerDB.questIndex.dungeons[99], "and cached")
    local dq = ns.QuestData.DungeonQuests(99)
    check(dq and #dq == 5, "the dungeon's quests are found by zone (" .. tostring(dq and #dq) .. ")")
    local info = ns.Data.questInfo[41]
    check(info and info.preSingle[1] == 40 and info.npcStarters[1] == 111 and info.level == 22, "a quest's starter and earlier quests are read")

    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("dungeon")
    check(H.Printed("Test Depths %(24%-45%): 2 quests"), "/qr dungeon lists the dungeon with its levels and the quests you can take")
    local lines = table.concat(H.prints, "\n")
    local lower, depths = lines:find("Lower Vault (18): 1 quest", 1, true), lines:find("Test Depths (24-45)", 1, true)
    check(lower and depths and lower < depths, "dungeons are listed by level: " .. lines)
    G.SlashCmdList.QUESTRUNNER("dungeon nowhere")
    check(H.Printed("no dungeon called"), "an unknown dungeon name is explained")

    -- From the route menu.
    header._scripts.OnClick(header, "RightButton")
    local prep = findItem(H.menus[#H.menus], "Prepare for a dungeon")
    local item = prep and findItem(prep, "Test Depths %(24%-45%): 2 quests")
    local first = prep and prep.items[1]
    check(first and first.text == "Lower Vault (18): 1 quest", "the menu lists the lowest dungeon first: " .. tostring(first and first.text))
    check(item, "the route menu offers the dungeon")
    if item then item.b() end
    H.Advance(1)
    noErrors("dungeon goal from the menu")
    check(G.QuestRunnerCharDB.goal and G.QuestRunnerCharDB.goal.list[1] == 99, "the goal is saved for the character")
    local gr = Route.current
    check(gr.goal and gr.goal.name == "Test Depths" and gr.goal.total == 2 and gr.goal.have == 0, "the route carries the goal")
    check(picksUp(40) and picksUp(42), "pickups for the quest you can take and the first quest of the chain: " .. kinds())
    check(not picksUp(41) and not picksUp(43), "no pickup for a quest that waits on another, or above your level")
    check(gr.legs[#gr.legs].stop.kind == "entrance", "the entrance is the last stop: " .. kinds())
    check((leftReason(43) or ""):find("level 40") and (leftReason(44) or ""):find("item")
        and (leftReason(46) or ""):find("not available"), "quests left out say why")
    check(trackerTexts():find("Preparing: Test Depths, 0 of 2 quests", 1, true), "the tracker says what you prepare for")
    check(trackerTexts():find("Depths Relic", 1, true), "a pickup is listed under its quest")
    local _, pickLeg = picksUp(42)
    local actText = pickLeg and ns.UICommon.ActionText({ stop = pickLeg.stop, cand = pickLeg.cand }) or ""
    check(actText == "Pick up 1 quest from Relic Seeker", "the next-step text says to pick it up: " .. actText)
    if pickLeg then
        ns.UICommon.LegTooltip(G.GameTooltip, pickLeg, 1)
        local lt = table.concat(G.GameTooltip._lines, "\n")
        check(lt:find("Pick up: Depths Relic", 1, true) and lt:find("preparing for Test Depths", 1, true),
            "a pickup's tooltip names the quest and why it is there: " .. lt)
    end
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("dungeon goal: Test Depths") and H.Printed("goal quest left out: Depths Overlord"), "/qr debug shows the goal")
    G.SlashCmdList.QUESTRUNNER("dungeon off")
    H.Advance(1)
    check(not G.QuestRunnerCharDB.goal and not legIndex(function(l) return l.stop.kind == "entrance" or l.stop.pickups end),
        "/qr dungeon off takes the goal out of the route")
    noErrors("dungeon goal off")

    -- The whole run, from chat.
    G.SlashCmdList.QUESTRUNNER("dungeon depths")
    H.Advance(1)
    check(Route.current.goal and picksUp(40), "/qr dungeon <part of a name> starts the goal")
    table.insert(H.quests, { questID = 40, title = "Scout the Crypt", complete = false, tracked = false, suggestedGroup = 3,
        objectives = { { text = "Crypt Rat slain: 0/3", have = 0, need = 3 } } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    local _, objLeg = legIndex(function(l) return l.stop.kind == "objective" and l.stop.quest.questID == 40 end)
    check(objLeg and objLeg.stop.chosenBy == "goal",
        "a goal quest's objective is routed with objectives off, unticked and a group quest: " .. kinds())
    if objLeg then
        G.GameTooltip._lines = {}
        ns.UICommon.LegTooltip(G.GameTooltip, objLeg, 1)
        local gt = table.concat(G.GameTooltip._lines, "\n")
        check(gt:find("You may need help with this group quest (3 players)", 1, true), "its tooltip says it's a group quest: " .. gt)
    end
    check(legIndex(function(l) return l.stop.kind == "pending" and l.stop.quests[1].questID == 40 end), "and its turn-in after it")
    check(not picksUp(40), "a quest taken is no longer a pickup")
    local q40 = H.QuestByID(40)
    q40.objectives[1].have, q40.objectives[1].text, q40.complete = 3, "Crypt Rat slain: 3/3", true
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(legWith("quests", 40), "the finished goal quest is turned in on the route: " .. kinds())
    local updates, refreshes = 0, 0
    ns.On("ROUTE_UPDATED", function() updates = updates + 1 end)
    ns.On("PROGRESS_UPDATED", function() refreshes = refreshes + 1 end)
    Route.Prune(select(2, ns.QuestLog.GetReady(Goal.state.force)))
    check(legWith("quests", 40), "pruning keeps the turn-in of an unticked goal quest")
    check(updates == 0 and refreshes == 1, ("with nothing to drop, only the counts refresh (%d, %d)"):format(updates, refreshes))
    Route.Prune({})
    check(not legWith("quests", 40) and updates == 1, "a prune that drops a turn-in publishes the route")
    Route.Plan("test")
    H.Advance(1)
    for i, q in ipairs(H.quests) do if q.questID == 40 then table.remove(H.quests, i) break end end
    H.completed[40] = true
    H.Fire("QUEST_TURNED_IN", 40, 0, 0)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(picksUp(41), "handing in the earlier quest brings in the next pickup: " .. kinds())
    H.banners = {}
    table.insert(H.quests, { questID = 41, title = "Into the Depths", complete = false,
        objectives = { { text = "Depths Boss slain: 0/1", have = 0, need = 1 } } })
    table.insert(H.quests, { questID = 42, title = "Depths Relic", complete = false,
        objectives = { { text = "Relic: 0/1", have = 0, need = 1 } } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    noErrors("dungeon goal run")
    local legs = Route.current.legs
    check(#legs == 1 and legs[1].stop.kind == "entrance", "once ready only the entrance is left: " .. kinds())
    local banner = table.concat(H.banners, " | ")
    check(banner:find("Ready for Test Depths: 2 quests", 1, true), "the ready alert says so: " .. banner)
    check(trackerTexts():find("Ready for Test Depths", 1, true), "and so does the tracker")
    local entLeg = legs[1]
    local goNext = false
    for _, it in ipairs(ns.Menu.StopItems(entLeg, 2)) do if it.text == "Go here next" then goNext = true end end
    check(not goNext, "an entrance can't be made the next stop")
    -- Which entrance, and turn-ins inside a dungeon that may not need the trip.
    local function legLines(stop)
        stop.quests = stop.quests or { { questID = 1, title = "Far Bowl" } }
        return tooltip({ stop = stop, cand = stop.cands[1], cost = 60 }, 2)
    end
    local function door(kind, mx, dungeon)
        return { kind = kind, id = 1, name = "Bowl", map = 1429, mx = mx, my = 0.5, x = 0, y = 0, inst = 0, dungeon = dungeon }
    end
    local function turnIn(...) return { kind = "turnin", key = "x", name = "Bowl", cands = { ... } } end
    local ent = legLines(entLeg.stop)
    check(not ent:find("entrances", 1, true), "one entrance: nothing to choose from: " .. ent)
    ent = legLines({ kind = "entrance", key = "g1", name = "Two Doors", quests = {},
        cands = { door("entrance", 0.2), door("entrance", 0.7) } })
    check(ent:find("It has 2 entrances", 1, true), "an entrance stop says there were two: " .. ent)
    local HINT = "Check the quest text"
    ent = legLines(turnIn(door("object", 0.2, true), door("object", 0.7, true), door("object", 0.7, true)))
    check(ent:find("Inside a dungeon with 2 entrances", 1, true) and ent:find(HINT, 1, true),
        "an object in a dungeon: its entrances counted once each, and the hint: " .. ent)
    ent = legLines(turnIn(door("npc", 0.2, true)))
    check(ent:find("Inside a dungeon: the route", 1, true) and not ent:find(HINT, 1, true), "an NPC there gets no hint: " .. ent)
    ent = legLines(turnIn(door("object", 0.2, true), door("object", 0.7)))
    check(ent:find("Inside a dungeon: the route", 1, true) and not ent:find(HINT, 1, true),
        "nor does an object also found outside: " .. ent)
    ent = legLines(turnIn(door("object", 0.2)))
    check(not ent:find("dungeon", 1, true) and not ent:find(HINT, 1, true), "nor one outside: " .. ent)
    -- A battleground, or a dungeon you aren't preparing for, doesn't end the goal.
    G.IsInInstance = function() return true, "pvp" end
    G.GetInstanceInfo = function() return "Warsong Gulch", "pvp", 1, "", 10, 0, false, 489 end
    H.Advance(2)
    check(G.QuestRunnerCharDB.goal, "entering a battleground keeps the goal")
    G.IsInInstance = function() return true, "party" end
    G.GetInstanceInfo = function() return "Lower Vault", "party", 1, "", 5, 0, false, 3001 end
    H.Advance(2)
    check(G.QuestRunnerCharDB.goal, "entering another dungeon keeps the goal")
    G.IsInInstance, G.GetInstanceInfo = nil, nil
    H.player = { x = 705, y = 700, inst = 0 }
    H.Advance(2)
    check(not G.QuestRunnerCharDB.goal and H.Printed("at the entrance of Test Depths"), "reaching the entrance ends the goal")
    check(not legIndex(function(l) return l.stop.kind == "entrance" end), "and the entrance leaves the route")
    noErrors("dungeon goal done")

    -- The tracker's goal line stops preparing.
    for i = #H.quests, 1, -1 do if H.quests[i].questID == 41 or H.quests[i].questID == 42 then table.remove(H.quests, i) end end
    H.completed = {}
    G.SlashCmdList.QUESTRUNNER("dungeon Test Depths")
    H.Advance(1)
    local goalRow = noteRow("Preparing: Test Depths")
    check(goalRow, "the goal line is in the tracker")
    if goalRow then
        goalRow._scripts.OnEnter(goalRow)
        local tip = table.concat(G.GameTooltip._lines or {}, "\n")
        check(tip:find("Depths Overlord", 1, true) and tip:find("Click: stop preparing", 1, true),
            "its tooltip lists the quests left out and how to stop: " .. tip)
        goalRow._scripts.OnClick(goalRow, "LeftButton")
    end
    H.Advance(1)
    check(not G.QuestRunnerCharDB.goal, "clicking the goal line stops preparing")

    -- A full quest log: nothing can be picked up, so the goal ends with the reason.
    local saved = H.quests
    H.quests = {}
    for i = 1, ns.Goal.MAX_LOG do
        H.quests[i] = { questID = 600 + i, title = "Filler " .. i, complete = false, objectives = { { text = "x: 0/1", have = 0, need = 1 } } }
    end
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("dungeon depths")
    H.Advance(1)
    check(not G.QuestRunnerCharDB.goal and H.Printed("nothing to prepare for Test Depths") and H.Printed("quest log is full"),
        "a full quest log is explained")
    -- A bigger log (WoW Forever's holds 40): the same quests leave room to pick up.
    G.C_QuestLog.GetMaxNumQuestsCanAccept = function() return 40 end
    G.SlashCmdList.QUESTRUNNER("dungeon depths")
    H.Advance(1)
    check(G.QuestRunnerCharDB.goal and picksUp(42), "the client's quest log size is used: " .. kinds())
    G.SlashCmdList.QUESTRUNNER("dungeon off")
    H.Advance(1)
    G.C_QuestLog.GetMaxNumQuestsCanAccept = nil
    H.quests = saved

    -- Skipping every pickup holds them back for the session; the goal stays.
    H.player = { x = 500, y = 500, inst = 0 }
    G.SlashCmdList.QUESTRUNNER("dungeon depths")
    H.Advance(1)
    Route.SkipQuest(40, "Scout the Crypt")
    Route.SkipQuest(42, "Depths Relic")
    H.Advance(1)
    check(Goal.Has(99) and not picksUp(40) and not picksUp(42), "skipping the pickups keeps the goal")
    Route.Unskip()
    H.Advance(1)
    check(picksUp(40) and picksUp(42), "and restoring them brings the pickups back")
    -- A level gained unlocks a quest: plan again.
    check(not picksUp(43), "the level 40 quest waits")
    local realLevel = G.UnitLevel
    G.UnitLevel = function() return 40 end
    H.Fire("PLAYER_LEVEL_UP", 40)
    H.Advance(2)
    check(picksUp(43), "gaining the level adds its pickup: " .. kinds())
    G.UnitLevel = realLevel
    G.SlashCmdList.QUESTRUNNER("dungeon off")
    H.Advance(1)
    check(G.QuestRunnerDB.questIndex.key:find("|test$"), "the dungeon index is keyed by Questie's version too")

    -- Several dungeons: both dungeons' pickups, then the entrances, in the order picked.
    H.player = { x = 500, y = 500, inst = 0 }
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("dungeon depths")
    G.SlashCmdList.QUESTRUNNER("dungeon vault")
    H.Advance(1)
    noErrors("two dungeons")
    local gl = G.QuestRunnerCharDB.goal
    check(gl and #gl.list == 2 and gl.list[1] == 99 and gl.list[2] == 98, "a second dungeon is added after the first")
    check(H.Printed("also preparing for Lower Vault"), "adding one says so")
    check(picksUp(42) and picksUp(47), "pickups for both dungeons: " .. kinds())
    local function entranceLegs()
        local out = {}
        for _, leg in ipairs(Route.current.legs) do if leg.stop.kind == "entrance" then out[#out + 1] = leg end end
        return out
    end
    local ml = Route.current.legs
    check(#ml >= 2 and ml[#ml - 1].stop.areaId == 99 and ml[#ml].stop.areaId == 98,
        "the entrances come last, in the order picked: " .. kinds())
    local ents = entranceLegs()
    check(#ents == 2 and #ents[2].stop.after == #ents[1].stop.after + 1, "the second entrance waits for the first")
    check(Route.current.goal.name == "Test Depths, then Lower Vault", "the goal is named in order")
    check(trackerTexts():find("Preparing: Test Depths, then Lower Vault", 1, true), "and the tracker says so")
    G.SlashCmdList.QUESTRUNNER("dungeon vault")
    check(H.Printed("already preparing for Lower Vault"), "adding one twice is explained")
    G.SlashCmdList.QUESTRUNNER("dungeon")
    check(H.Printed("Lower Vault %(18%): 1 quest %(preparing%)"), "/qr dungeon marks the ones picked")
    S:Set("dungeonOrder", "fastest")
    H.Advance(1)
    ents = entranceLegs()
    check(#ents == 2 and #ents[1].stop.after == #ents[2].stop.after, "in the fastest order neither entrance waits for the other")
    check(Route.current.goal.name == "Test Depths and Lower Vault", "and the goal isn't named as an order")
    S:Set("dungeonOrder", "picked")
    H.Advance(1)

    -- The menu's dungeon list is worked out once, until something it depends on changes.
    local list = Goal.ListDungeons()
    check(Goal.ListDungeons() == list, "the dungeon list is kept while nothing changes")
    Route.userSkipped[987] = "Elsewhere"
    check(Goal.ListDungeons() ~= list, "skipping a quest makes it again")
    Route.userSkipped[987] = nil
    list = Goal.ListDungeons()
    H.Fire("QUEST_TURNED_IN", 987, 0, 0)
    check(Goal.ListDungeons() ~= list, "a turn-in makes it again before any plan")
    list = Goal.ListDungeons()
    Route.Plan("test")
    check(Goal.ListDungeons() ~= list, "and so does a plan")
    H.Advance(1)

    -- What players call a dungeon: its nickname is listed, and it is found by either and by aliases.
    Goal.NICKNAMES[98], Goal.ALIASES[98] = "Old Cellar", { "oc" }
    Route.Plan("test")
    H.Advance(1)
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("dungeon")
    check(H.Printed("Lower Vault %(Old Cellar%) %(18%): 1 quest"), "a nickname is listed beside the name")
    for _, word in ipairs({ "cellar", "OC", "vault" }) do
        local found = Goal.Find(word)
        check(#found == 1 and found[1].areaId == 98 and found[1].name == "Lower Vault", "found by " .. word)
    end
    Goal.NICKNAMES[98], Goal.ALIASES[98] = nil, nil
    Route.Plan("test")
    H.Advance(1)
    check(Goal.FullName(1477, "Temple") == "Temple (Sunken Temple)", "Sunken Temple is shown for the Temple of Atal'Hakkar")

    -- The menus: checkboxes, the order, stopping for one from its stop.
    header._scripts.OnClick(header, "RightButton")
    local prepM = findItem(H.menus[#H.menus], "Prepare for a dungeon")
    local vaultItem = prepM and findItem(prepM, "Lower Vault %(18%)")
    check(vaultItem and vaultItem.kind == "checkbox" and vaultItem.a(), "each dungeon is a ticked checkbox")
    check(prepM and findItem(prepM, "Order of the entrances") and findItem(prepM, "Stop preparing for all of them"),
        "with two picked, the menu offers the order and stopping for all")
    ents = entranceLegs()
    local stopMenu = ns.Menu.StopItems(ents[2], #Route.current.legs)
    local stopOne
    for _, it in ipairs(stopMenu) do if it.text == "Stop preparing for Lower Vault" then stopOne = it end end
    check(stopOne, "an entrance's menu stops preparing for that dungeon")
    if vaultItem then vaultItem.b() end
    H.Advance(1)
    check(#G.QuestRunnerCharDB.goal.list == 1 and not legIndex(function(l) return l.stop.areaId == 98 end),
        "unticking a dungeon takes it out")
    if vaultItem then vaultItem.b() end
    H.Advance(1)
    check(#G.QuestRunnerCharDB.goal.list == 2, "ticking it again adds it back")

    -- Only dungeon quests: other turn-ins and objectives leave the route, and come back.
    local function others()
        local count, goal = 0, Route.current.goal
        for _, leg in ipairs(Route.current.legs) do
            for _, q in ipairs(leg.stop.quest and { leg.stop.quest } or leg.stop.quests) do
                if not (goal.force[q.questID] or goal.dungeonSet[q.questID]) then count = count + 1 end
            end
        end
        return count
    end
    local errand = { questID = 1, title = "Report to Dughan", complete = true, objectives = {} }
    table.insert(H.quests, errand)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    local before = others()
    check(before > 0, "other quests are in the route beside the dungeon's: " .. kinds())
    local onlyItem = prepM and findItem(prepM, "Only dungeon quests")
    check(onlyItem and onlyItem.kind == "checkbox" and not onlyItem.a(), "the dungeon menu offers only dungeon quests")
    if onlyItem then onlyItem.b() end
    H.Advance(1)
    noErrors("only dungeon quests")
    check(S:Get("dungeonOnly") and others() == 0, "ticking it leaves the others out: " .. kinds())
    check(picksUp(42) and picksUp(47) and #entranceLegs() == 2, "the pickups and entrances stay: " .. kinds())
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(others() == 0, "a quest log update doesn't bring them back")
    if onlyItem then onlyItem.b() end
    H.Advance(1)
    check(others() == before, "unticking brings them back: " .. kinds())
    for i = #H.quests, 1, -1 do if H.quests[i] == errand then table.remove(H.quests, i) end end
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)

    -- Ready for both: only the entrances are left; each ends at its entrance or inside it.
    H.completed[40] = true
    H.banners = {}
    for _, q in ipairs({ { 41, "Into the Depths" }, { 42, "Depths Relic" }, { 47, "Vault Key" } }) do
        table.insert(H.quests, { questID = q[1], title = q[2], complete = false, objectives = { { text = "x: 0/1", have = 0, need = 1 } } })
    end
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    ents = entranceLegs()
    check(#ents == 2 and #Route.current.legs == 2, "once ready only the two entrances are left: " .. kinds())
    check(table.concat(H.banners, " | "):find("Ready for Test Depths, then Lower Vault: 3 quests. Head for the entrances.", 1, true),
        "the ready alert names both: " .. table.concat(H.banners, " | "))
    H.player = { x = 700, y = 702, inst = 0 }
    H.Advance(2)
    check(#G.QuestRunnerCharDB.goal.list == 1 and G.QuestRunnerCharDB.goal.list[1] == 98,
        "reaching the first entrance takes only that dungeon off")
    check(legIndex(function(l) return l.stop.areaId == 98 end) and not legIndex(function(l) return l.stop.areaId == 99 end),
        "the next entrance is left in the route: " .. kinds())
    G.IsInInstance = function() return true end
    G.GetInstanceInfo = function() return "Somewhere", "party", 1, "", 5, 0, false, 3001 end
    H.Advance(2)
    G.IsInInstance, G.GetInstanceInfo = nil, nil
    check(not G.QuestRunnerCharDB.goal and H.Printed("entered Lower Vault"), "entering the dungeon ends it (by its instance id)")

    -- A dungeon with nothing left to prepare is dropped, the others stay.
    H.player = { x = 500, y = 500, inst = 0 }
    for i = #H.quests, 1, -1 do
        local id = H.quests[i].questID
        if id == 41 or id == 42 or id == 47 then table.remove(H.quests, i) end
    end
    H.completed = { [47] = true }
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("dungeon depths")
    G.SlashCmdList.QUESTRUNNER("dungeon vault")
    H.Advance(1)
    check(H.Printed("nothing to prepare for Lower Vault right now") and Goal.Has(99) and not Goal.Has(98),
        "a dungeon with nothing to prepare is dropped")
    G.SlashCmdList.QUESTRUNNER("dungeon remove depths")
    H.Advance(1)
    check(not G.QuestRunnerCharDB.goal and H.Printed("stopped preparing for Test Depths"), "/qr dungeon remove takes one off")
    H.completed = {}

    -- A dungeon split into wings: each has its own quests, and they share the entrance and instance.
    local QD = ns.QuestData
    local dnames = QD.Dungeons()
    QD.WINGS[99] = { { id = "low", name = "Lower %s" }, { id = "high", name = "Upper %s", quests = { [42] = true } } }
    dnames[99], dnames.low, dnames.high = nil, "Lower Test Depths", "Upper Test Depths" -- names are read once
    check(#QD.DungeonQuests("low") == 4 and #QD.DungeonQuests("high") == 1 and QD.DungeonQuests("high")[1] == 42,
        "each wing has its own quests")
    check(#Goal.Find("test depths") == 2 and #Goal.Find("upper") == 1, "the wings are found by name")
    G.SlashCmdList.QUESTRUNNER("dungeon upper")
    H.Advance(1)
    check(picksUp(42) and not picksUp(40), "one wing's pickups leave the other's out: " .. kinds())
    check(legIndex(function(l) return l.stop.areaId == "high" end), "a wing's entrance is the dungeon's: " .. kinds())
    G.SlashCmdList.QUESTRUNNER("dungeon off")
    H.Advance(1)
    -- One wing's quest is the earlier quest of the other's: both have it to prepare, whichever is first.
    QD.WINGS[99][2].quests = { [41] = true }
    local indexed = G.QuestRunnerDB.questIndex.dungeons[99]
    indexed[#indexed + 1] = 40 -- the earlier quest is the dungeon's own too
    H.completed = { [42] = true }
    for _, order in ipairs({ { "low", "high" }, { "high", "low" } }) do
        G.QuestRunnerCharDB.goal = { list = { order[1], order[2] } }
        Route.Plan("test")
        H.Advance(1)
        check(picksUp(40) and Goal.Has("low") and Goal.Has("high"), "a pickup both wings need keeps both, " .. order[1] .. " first")
        take(40, "Scout the Crypt", { { text = "Scout: 0/1", have = 0, need = 1 } })
        H.Fire("QUEST_LOG_UPDATE")
        H.Advance(2)
        check(Goal.Has("low") and Goal.Has("high"), "and so does having it in the log, " .. order[1] .. " first")
        drop(40)
        H.Fire("QUEST_LOG_UPDATE")
        H.Advance(1)
        G.SlashCmdList.QUESTRUNNER("dungeon off")
        H.Advance(1)
    end
    H.completed = {}
    table.remove(indexed)
    QD.WINGS[99][2].quests = { [42] = true }
    G.QuestRunnerCharDB.goal = { list = { 98, 99 } }
    Goal.SplitWings()
    check(table.concat(G.QuestRunnerCharDB.goal.list, ",") == "98,low,high", "a goal saved before the split keeps every wing")
    -- Ready, inside the instance: matched by the dungeon the wing is part of.
    G.QuestRunnerCharDB.goal = { list = { "high" } }
    take(42, "Depths Relic", { { text = "Relic: 0/1", have = 0, need = 1 } })
    H.Fire("QUEST_LOG_UPDATE")
    Route.Plan("test")
    H.Advance(1)
    local instances = modules.ZoneDB.instanceIdToAreaId
    instances[3002] = 99
    G.IsInInstance = function() return true, "party" end
    G.GetInstanceInfo = function() return "Somewhere", "party", 1, "", 5, 0, false, 3002 end
    H.Advance(2)
    check(not Goal.Get() and H.Printed("entered Upper Test Depths"), "entering the dungeon ends its wing's goal")
    G.QuestRunnerCharDB.goal = { list = { "low", 98, "high" }, readyAnnounced = true }
    H.Advance(1)
    check(H.Printed("entered Lower Test Depths and Upper Test Depths") and Goal.Has(98) and not Goal.Has("low")
        and not Goal.Has("high"), "with both wings picked, entering takes both off in one message")
    G.IsInInstance, G.GetInstanceInfo, instances[3002] = nil, nil, nil
    -- The old route's entrance leg stays until the next plan is in: arriving there counts only once.
    local routeNext, routePlan, plans = Route.Next, Route.Plan, 0
    G.QuestRunnerCharDB.goal.readyAnnounced = true
    local here = { x = H.player.x, y = H.player.y, inst = H.player.inst }
    local stale = { stop = { kind = "entrance", key = "glow", areaId = "low", name = "Lower Test Depths", quests = {},
        cands = { here } }, cand = here }
    Route.Next = function() return stale end
    Route.Plan = function() plans = plans + 1 end
    H.Advance(3)
    Route.Next, Route.Plan = routeNext, routePlan
    check(plans == 0 and Goal.Has(98) and not H.Printed("at the entrance of a dungeon"),
        "a stale entrance leg of a dungeon already off the list does nothing")
    G.SlashCmdList.QUESTRUNNER("dungeon off")
    H.Advance(1)
    drop(42)
    H.Fire("QUEST_LOG_UPDATE")
    QD.WINGS[99], dnames[99], dnames.low, dnames.high = nil, "Test Depths", nil, nil
    noErrors("dungeon wings")
    S:Set("objectives", "along")
    H.Advance(1)
    noErrors("dungeon goal extras")
    check(Goal.Get() == nil, "no goal left behind")
end

-- Zone goal: pick a zone, its quests in your level range are picked up and done; one plan per
-- conversation; a quest the giver doesn't offer is left out; done when nothing is left.
do
    local Zone = ns.Zone
    local function leftReason(id)
        for _, l in ipairs(Zone.state and Zone.state.left or {}) do if l.questID == id then return l.reason end end
    end
    H.player = { x = 500, y = 500, inst = 0 }
    S:Set("objectives", "off")
    H.Advance(1)

    local zq = ns.QuestData.ZoneQuests(1429) or {}
    local inElwynn = {}
    for _, id in ipairs(zq) do inElwynn[id] = true end
    check(inElwynn[60] and inElwynn[61] and inElwynn[69] and not inElwynn[70] and not inElwynn[1],
        "quests are indexed by where their giver stands, a mine's by the zone around it")
    check(G.QuestRunnerDB.questIndex.zones[1411] and G.QuestRunnerDB.questIndex.levels[60] == 30,
        "the zone index is cached with each quest's level")
    check(ns.QuestData.ZoneMap(1430) == 1429, "a mine's map counts as its zone's")

    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("zone")
    check(H.Printed("Elwynn Forest %(%d+%-%d+%): %d quests %(here%)"), "/qr zone lists the zone you're in first, with its levels")
    G.SlashCmdList.QUESTRUNNER("zone nowhere")
    check(H.Printed("no zone called \"nowhere\""), "an unknown zone name is explained")

    -- From the route menu: the zone you're in, at the top.
    header._scripts.OnClick(header, "RightButton")
    local zm = findItem(H.menus[#H.menus], "Quest in a zone")
    local here = zm and zm.items[1]
    check(here and here.kind == "checkbox" and here.text:find("^Here: Elwynn Forest") and not here.a(),
        "the zone menu offers the zone you're in first: " .. tostring(here and here.text))
    check(zm and findItem(zm, "Only quests given in this zone") and findItem(zm, "Up to 2 above yours"), "and the level range")
    if here then here.b() end
    H.Advance(1)
    noErrors("zone goal from the menu")
    check(G.QuestRunnerCharDB.zone and G.QuestRunnerCharDB.zone.map == 1429, "the zone goal is saved for the character")
    check(Route.current.zone and Route.current.zone.name == "Elwynn Forest", "the route carries the zone goal")
    check(picksUp(60) and picksUp(61) and picksUp(67) and picksUp(69), "pickups for the quests in range: " .. kinds())
    check(not (picksUp(62) or picksUp(63) or picksUp(64) or picksUp(65) or picksUp(66) or picksUp(68)),
        "none too high, grey, repeatable, elite, waiting on another, or the other faction's: " .. kinds())
    check(select(1, picksUp(60)) == select(1, picksUp(61)), "two quests from one NPC are one stop")
    check(trackerTexts():find("Questing in Elwynn Forest: %d+ to pick up, 0 open"), "the tracker says where you quest")
    local _, pl = picksUp(60)
    if pl then
        G.GameTooltip._lines = {}
        ns.UICommon.LegTooltip(G.GameTooltip, pl, 1)
        local ptip = table.concat(G.GameTooltip._lines, "\n")
        check(ptip:find("Pick up: Gnoll Menace", 1, true) and ptip:find("questing in Elwynn Forest", 1, true)
            and not ptip:find("preparing for", 1, true), "a zone pickup's tooltip says why it is there: " .. ptip)
        local items = ns.Menu.StopItems(pl, 1)
        local stopItem
        for _, it in ipairs(items) do if it.text == "Stop questing in Elwynn Forest" then stopItem = it end end
        check(stopItem, "a zone pickup's menu can stop questing there")
    end
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("zone goal: Elwynn Forest %[map 1429%]"), "/qr debug shows the zone goal")

    -- Talking to Sergeant Gnollbane: taking a quest only drops its pickup; the plan waits for the
    -- window to close, then routes its objective (objectives are off: the goal's quests go anyway).
    local plannedAt = Route.current.plannedAt
    G.GossipFrame:Show()
    take(60, "Gnoll Menace", { { text = "Gnoll slain: 0/4", have = 0, need = 4 } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(Route.current.plannedAt == plannedAt and not picksUp(60) and picksUp(61),
        "while talking, a quest taken only drops its pickup: " .. kinds())
    take(61, "Bandit Camp", { { text = "Bandit slain: 0/2", have = 0, need = 2 } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(Route.current.plannedAt == plannedAt, "a second quest taken still doesn't plan")
    G.GossipFrame:Hide()
    H.Fire("GOSSIP_CLOSED")
    H.Advance(2)
    noErrors("zone goal talking")
    check(Route.current.plannedAt ~= plannedAt, "closing the window plans once")
    local _, ol = legWith("quests", 60)
    local _, objLeg = legIndex(function(l) return l.stop.kind == "objective" and l.stop.quest.questID == 60 end)
    check(objLeg and objLeg.stop.chosenBy == "goal" and objLeg.stop.zoneGoal == "Elwynn Forest" and ol,
        "a zone quest taken is routed, objective and turn-in, with objectives off: " .. kinds())
    if objLeg then
        G.GameTooltip._lines = {}
        ns.UICommon.LegTooltip(G.GameTooltip, objLeg, 1)
        check(table.concat(G.GameTooltip._lines, "\n"):find("questing in Elwynn Forest", 1, true), "its tooltip says why")
    end
    check(trackerTexts():find("Questing in Elwynn Forest: %d+ to pick up, 2 open"), "the tracker counts the quests taken")

    -- A zone quest whose objectives are in another zone isn't forced: the objectives switch decides.
    local function objOf(id)
        return select(2, legIndex(function(l) return l.stop.kind == "objective" and l.stop.quest.questID == id end))
    end
    take(74, "Far Errand", { { text = "Durotar Boar slain: 0/2", have = 0, need = 2 } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    check(objOf(60) and not objOf(74), "with objectives off, a zone quest done in another zone is left out: " .. kinds())
    S:Set("objectives", "all")
    H.Advance(1)
    local far = objOf(74)
    check(far and far.stop.chosenBy == "all" and not far.stop.zoneGoal, "with All it is routed, as any quest: " .. kinds())
    for _, b in ipairs(tracker.modeButtons) do
        if b.mode.value == "off" then
            G.GameTooltip._lines = {}
            b._scripts.OnEnter(b)
            local tip = table.concat(G.GameTooltip._lines, "\n")
            check(tip:find("Questing in Elwynn Forest: the quests you took there are routed on every tab", 1, true),
                "the objectives switch says the zone's quests go on every tab: " .. tip)
        end
    end
    S:Set("objectives", "off")
    drop(74)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    noErrors("zone quest in another zone")

    -- Done with 60: its turn-in and nothing else to pick up at that NPC yet; handed in, 66 follows.
    local q60 = H.QuestByID(60)
    q60.objectives[1].have, q60.objectives[1].text, q60.complete = 4, "Gnoll slain: 4/4", true
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    drop(60)
    H.completed[60] = true
    H.Fire("QUEST_TURNED_IN", 60, 0, 0)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    check(picksUp(66), "a follow-up quest joins once the one before it is handed in: " .. kinds())

    -- A pickup and a turn-in at the same NPC are one stop for the solver.
    local q61 = H.QuestByID(61)
    q61.objectives[1].have, q61.objectives[1].text, q61.complete = 2, "Bandit slain: 2/2", true
    ns.Data.quests[61][1][1] = 120 -- hand 61 in to Sergeant Gnollbane, who also gives 66
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    local turnIn, pick = legWith("quests", 61), picksUp(66)
    check(turnIn and turnIn == pick, "a turn-in and a pickup at one NPC are one stop: " .. kinds())
    ns.Data.quests[61][1][1] = 121
    drop(61)
    H.completed[61] = true
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)

    -- A quest giver that doesn't offer a planned pickup: left out until /reload. A list with a quest
    -- the client gave no id for, or a grey quest, proves nothing.
    H.prints = {}
    H.guid = "Creature-0-0-0-0-122-0"
    H.units.npc = "Town Crier"
    H.dialog = { available = { { questID = 67, title = "Missing Notice" } } }
    G.GossipFrame:Show()
    H.Fire("GOSSIP_SHOW")
    check(not Route.notOffered[67] and not H.Printed("doesn't offer"), "a quest offered is left alone")
    -- Taken and handed in within this conversation, before the route caught up.
    H.completed[67] = true
    H.dialog = { available = { { questID = 999, title = "Something Else" } } }
    H.Fire("GOSSIP_SHOW")
    check(picksUp(67) and not Route.notOffered[67], "a quest just done isn't called not offered")
    H.completed[67] = nil
    H.dialog = { available = { { questID = nil, title = "Something" } } }
    H.Fire("GOSSIP_SHOW")
    check(not Route.notOffered[67], "an offer list without ids proves nothing")
    H.dialog = { available = { { questID = 999, title = "Something Else" } } }
    H.Fire("QUEST_GREETING")
    check(Route.notOffered[67] and H.Printed("Town Crier doesn't offer Missing Notice right now"), "a pickup not offered is noticed")
    G.GossipFrame:Hide()
    H.dialog = nil
    H.Fire("GOSSIP_CLOSED")
    H.Advance(2)
    check(not picksUp(67) and (leftReason(67) or ""):find("didn't offer", 1, true),
        "and left out of the route, saying why: " .. kinds())
    H.guid, H.units.npc = nil, nil
    noErrors("zone goal not offered")

    -- The level range and only the zone's quests.
    S:Set("zoneAbove", 4)
    H.Advance(1)
    check(picksUp(62), "more levels above yours bring in a higher quest")
    S:Set("zoneBelow", "all")
    H.Advance(1)
    check(picksUp(63), "any level brings in a grey quest")
    S:Set("zoneAbove", 2)
    S:Set("zoneBelow", "green")
    H.Advance(1)
    check(not picksUp(62) and not picksUp(63), "and back")
    local function others()
        local count = 0
        for _, leg in ipairs(Route.current.legs) do
            if not leg.stop.zoneGoal and leg.stop.kind ~= "entrance" then count = count + 1 end
        end
        return count
    end
    local hadThomas = H.QuestByID(3) ~= nil
    if not hadThomas then take(3, "Thomas's Request") end
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    check(others() > 0, "other turn-ins are in the route beside the zone's: " .. kinds())
    S:Set("zoneOnly", true)
    H.Advance(1)
    check(others() == 0 and picksUp(66), "only the zone's quests leaves the others out: " .. kinds())
    S:Set("zoneOnly", false)
    if not hadThomas then drop(3) end
    H.Advance(1)

    -- The tracker's line stops it.
    local zoneRow = noteRow("Questing in Elwynn Forest")
    check(zoneRow, "the zone line is in the tracker")
    if zoneRow then
        zoneRow._scripts.OnEnter(zoneRow)
        local tip = table.concat(G.GameTooltip._lines or {}, "\n")
        check(tip:find("Quest levels 24 to 32.", 1, true) and tip:find("Missing Notice", 1, true)
            and tip:find("Click: stop questing in Elwynn Forest", 1, true), "its tooltip has the levels, what's left out and how to stop: " .. tip)
        zoneRow._scripts.OnClick(zoneRow, "LeftButton")
    end
    H.Advance(1)
    check(not G.QuestRunnerCharDB.zone and not picksUp(66), "clicking it stops questing there")
    noErrors("zone goal stopped")

    -- A zone with nothing for you: stopped at once, with the next zone suggested.
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("zone durotar")
    H.Advance(1)
    check(not G.QuestRunnerCharDB.zone and H.Printed("nothing left to do in Durotar in your level range")
        and H.Printed("Elwynn Forest has %d+ quests? for you"), "a zone with nothing left stops and suggests the next")
    H.mapID = 1430
    G.SlashCmdList.QUESTRUNNER("zone here")
    H.Advance(1)
    H.mapID = nil
    check(G.QuestRunnerCharDB.zone and G.QuestRunnerCharDB.zone.map == 1429, "/qr zone here in a mine quests in the zone around it")
    -- A full quest log: nothing to pick up, but the goal stays and says why.
    local filler = {}
    for i = 1, ns.Goal.MAX_LOG do
        filler[i] = 9000 + i
        take(9000 + i, "Filler " .. i, { { text = "x: 0/1", have = 0, need = 1 } })
        H.QuestByID(9000 + i).tracked = false
    end
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    check(G.QuestRunnerCharDB.zone and not picksUp(66) and Zone.state.logFull, "a full quest log leaves the pickups out, the goal stays")
    local fullRow = noteRow("Questing in Elwynn Forest")
    if fullRow then
        fullRow._scripts.OnEnter(fullRow)
        check(table.concat(G.GameTooltip._lines or {}, "\n"):find("quest log is full", 1, true), "and its line says the log is full")
    end
    for _, id in ipairs(filler) do drop(id) end
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    check(picksUp(66), "room in the log brings them back")
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("zone here")
    check(H.Printed("already questing in Elwynn Forest"), "twice says so")
    G.SlashCmdList.QUESTRUNNER("zone off")
    H.Advance(1)
    check(not G.QuestRunnerCharDB.zone and H.Printed("stopped questing in Elwynn Forest"), "/qr zone off stops")
    G.SlashCmdList.QUESTRUNNER("zone off")
    check(H.Printed("you are not questing in a zone"), "and says so when there's nothing to stop")

    -- The zone list follows your level with no plan in between.
    local function highest(map)
        for _, e in ipairs(Zone.List()) do if e.map == map then return e.levelHigh end end
    end
    local before, unitLevel = highest(1429), G.UnitLevel
    G.UnitLevel = function() return 32 end
    check(before == 31 and highest(1429) == 34, "a level gained updates the zone list: " .. tostring(before) .. ", " .. tostring(highest(1429)))
    G.UnitLevel = unitLevel
    check(ns.QuestData.ZoneQuests(1411)[1] == 70 and #ns.QuestData.ZoneQuests(1411) == 2,
        "a quest giver that only patrols is indexed too")

    -- Every pickup left in the zone is the dungeon goal's: the zone goal stays.
    H.player = { x = 500, y = 500, inst = 0 }
    G.QuestRunnerCharDB.zone = { map = 1429 }
    local taken = {}
    for _, id in ipairs(ns.QuestData.ZoneQuests(1429)) do taken[id] = true end
    local left = Route.notOffered[67]
    Route.notOffered[67] = nil
    local built = Zone.Build(500, 500, 0, ns.Goal.NewPlayer(), taken, 0)
    check(built.planned == 0 and built.have == 0 and not built.nothing, "pickups the dungeon goal has don't end the zone goal")
    Route.notOffered[67] = left

    -- A quest's tag can't be read until the client has loaded it: asked for, then planned again.
    do
        local QDB = G.QuestieLoader:ImportModule("QuestieDB")
        local wasGroup, loaded, asked = QDB.IsGroupQuest, false, 0
        G.UnitLevel = function() return 38 end -- the only level range 72 is in, so it hasn't been looked at yet
        G.HaveQuestData = function(id) return id ~= 72 or loaded end
        G.C_QuestLog.RequestLoadQuestByID = function(id) if id == 72 then asked = asked + 1; loaded = true end end
        QDB.IsGroupQuest = function(id) return wasGroup(id) or (id == 72 and loaded) end
        G.QuestRunnerCharDB.zone = nil
        Zone.Start(1429)
        check(picksUp(72), "a quest with an unknown tag is planned at first: " .. kinds())
        H.Advance(3)
        check(asked == 1 and not picksUp(72), "and left out once its tag says it's elite: " .. kinds())
        H.Advance(3)
        check(asked == 1, "asked for once")
        QDB.IsGroupQuest, G.HaveQuestData, G.C_QuestLog.RequestLoadQuestByID = wasGroup, nil, nil
        G.UnitLevel = unitLevel
    end

    -- Looking through a goal's quests over many frames: nothing half-read shows, and a quest taken
    -- meanwhile counts.
    do
        local clockNow, at = G.debugprofilestop, 0
        G.QuestRunnerCharDB.zone, Zone.state = nil, nil
        S:Set("objectives", "off")
        drop(66)
        Route.Plan("no goal")
        H.Advance(3)
        G.debugprofilestop = function() at = at + 10; return at end -- every look finds the frame's budget spent
        local old = Route.current
        Zone.Start(1429)
        check(Zone.state == nil and Route.current == old, "a goal being looked through changes nothing yet")
        take(66, "Gnoll Menace II", { { text = "Gnoll slain: 0/1", have = 0, need = 1 } })
        H.Fire("QUEST_LOG_UPDATE")
        H.Advance(10)
        check(Zone.state and Zone.state.force[66] and not picksUp(66), "a quest taken meanwhile is not picked up again: " .. kinds())

        -- Another goal picked: quest log events that change nothing don't start its plan again.
        local plan, plans = Route.Plan, 0
        Route.Plan = function(...) plans = plans + 1; return plan(...) end
        G.QuestRunnerCharDB.zone = nil
        Zone.Start(1429)
        H.Advance(0.2)
        H.Fire("QUEST_LOG_UPDATE")
        H.Advance(10)
        Route.Plan = plan
        check(plans == 1 and Zone.state, "a goal is looked through once: " .. plans .. " plans")

        -- Without a position there is no new route, but the tracker's line follows the goal.
        local player = H.player
        H.player = {}
        Zone.state = nil
        Route.Plan("in an instance")
        ns.Tracker.Refresh()
        local loading = trackerTexts():find("reading Questie", 1, true)
        H.Advance(10)
        check(loading and not trackerTexts():find("reading Questie", 1, true), "the goal's line is right in an instance too")
        H.player = player

        Zone.Start(1411)
        H.prints = {}
        H.Advance(10)
        check(not G.QuestRunnerCharDB.zone and H.Printed("Elwynn Forest has %d+ quests? for you"),
            "a zone with nothing left suggests the next, however long that takes")
        G.debugprofilestop = clockNow
    end

    -- Another zone picked in flight: the old one's state isn't shown for it.
    H.onTaxi = true
    Zone.Start(1411)
    check(trackerTexts():find("Questing in Durotar", 1, true), "a zone picked in flight is named at once")
    G.QuestRunnerCharDB.zone, Zone.state = nil, nil
    H.onTaxi = false
    H.Advance(3)
    for _, id in ipairs({ 61, 62, 63, 66, 67, 69 }) do drop(id) end
    H.completed = {}
    for id in pairs(Route.notOffered) do Route.notOffered[id] = nil end
    S:Set("objectives", "along")
    H.Advance(1)
    noErrors("zone goal done")
end

-- Only stops in the zone you're in: the rest is listed in a note, the route follows you once you have
-- settled in another zone, and goals keep their stops.
do
    local wasQuests, Zone = H.quests, ns.Zone
    H.quests = {}
    H.player, H.mapID = { x = 500, y = 500, inst = 0 }, nil
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    take(3, "Thomas's Request")
    take(5, "Across the Sea")
    S:Set("objectives", "all")
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(legWith("quests", 3) and legWith("quests", 5) and not noteRow("in other zones"), "every zone by default: " .. kinds())

    header._scripts.OnClick(header, "RightButton")
    local item = findItem(H.menus[#H.menus], "Only stops in the zone you're in")
    check(item and item.kind == "checkbox" and not item.a(), "the route menu has the switch, off")
    if item then item.b() end
    H.Advance(1)
    check(S:Get("currentZoneOnly") and legWith("quests", 3) and not legWith("quests", 5), "ticked: only this zone's stops: " .. kinds())
    local elseRow = noteRow("^1 quest with stops in other zones")
    check(elseRow, "a note counts the quests elsewhere: " .. trackerTexts())
    if elseRow then
        elseRow._scripts.OnEnter(elseRow)
        local tip = table.concat(G.GameTooltip._lines or {}, "\n")
        check(tip:find("Only stops in Elwynn Forest", 1, true) and tip:find("Across the Sea", 1, true) and tip:find("Durotar", 1, true),
            "its tooltip names them and their zone: " .. tip)
    end
    H.prints = {}
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("only stops in: Elwynn Forest") and H.Printed("in another zone: Across the Sea"), "/qr debug lists them")

    -- Crossing a border: nothing until you've stayed, even if something else plans meanwhile.
    H.mapID = 1411
    H.Advance(3)
    Route.Plan("test")
    check(legWith("quests", 3) and not legWith("quests", 5), "just over the border the route stays")
    check(Route.QuestSet()[5], "but a finisher there still gets his quest turned in automatically")
    H.mapID = nil
    H.Advance(3)
    H.mapID = 1411
    H.Advance(3)
    check(Route.current.reason ~= "changed zone", "going back starts the wait again")
    H.Advance(5)
    check(Route.current.reason == "changed zone" and legWith("quests", 5) and not legWith("quests", 3),
        "once settled the route is the new zone's: " .. kinds())
    H.mapID = 1430
    H.Advance(8)
    check(Route.current.onlyZone == "Elwynn Forest" and legWith("quests", 3), "a mine counts as the zone around it")
    local at = Route.current.plannedAt
    H.mapID = 1415
    H.Advance(8)
    check(Route.current.plannedAt == at, "a continent's map (at sea) changes nothing")
    Route.Replan("test")
    H.Advance(0.5)
    check(Route.current.onlyZone == "Elwynn Forest" and not legWith("quests", 5), "not even when you ask for a plan there: " .. kinds())
    H.mapID = 1411
    Route.Replan("test")
    H.Advance(0.5)
    check(Route.current.onlyZone == "Durotar", "asking for a plan takes the zone you're in at once")
    H.mapID = nil
    Route.Replan("test")

    -- Objectives: spawns in this zone only, also when another has far more; a turn-in elsewhere waits.
    local mobs, farmer = ns.Data.mobs[200], ns.Data.npcs[102]
    local wasSpawns, wasFarmer = mobs[2], farmer[3]
    local many = {}
    for i = 1, 60 do many[#many + 1] = 5 + (i % 10) * 9; many[#many + 1] = 5 + math.floor(i / 10) * 15 end
    mobs[2] = { [1429] = { 20, 20 }, [1411] = many }
    ns.Fire("DATA_READY")
    take(4, "Murloc Trouble", { { text = "Murloc Forager slain: 2/10", have = 2, need = 10 } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    local _, murlocs = legIndex(function(l) return l.stop.kind == "objective" end)
    local inside = murlocs ~= nil
    for _, c in ipairs(murlocs and murlocs.stop.cands or {}) do if c.map ~= 1429 then inside = false end end
    check(inside and legWith("quests", 4), "an objective in two zones is done in this one, however few its spawns: " .. kinds())
    farmer[3] = { [1411] = { 25, 25 } }
    ns.Fire("DATA_READY")
    H.Advance(1)
    check(legIndex(function(l) return l.stop.kind == "objective" end) and not legWith("quests", 4) and #Route.current.elsewhere == 2,
        "with its turn-in in another zone the objective still counts: " .. kinds())
    mobs[2] = { [1411] = many }
    ns.Fire("DATA_READY")
    H.Advance(1)
    check(not legIndex(function(l) return l.stop.kind == "objective" end) and #Route.current.elsewhere == 2
        and #Route.current.objLeft == 0, "an objective only in another zone is listed there, once: " .. kinds())
    mobs[2], farmer[3] = wasSpawns, wasFarmer
    ns.Fire("DATA_READY")
    drop(4)

    -- A goal's stops stay: Durotar's quest while you stand in Elwynn.
    S:Set("zoneBelow", "all")
    Zone.Start(1411)
    H.Advance(1)
    check(picksUp(70) and Route.current.onlyZone == "Elwynn Forest", "the zone you quest in keeps its stops: " .. kinds())
    Zone.Stop()
    S:Set("zoneBelow", "green")
    H.Advance(1)

    -- The zone done, others not: the tracker says so and the run isn't over.
    H.prints = {}
    drop(3)
    H.Fire("QUEST_TURNED_IN", 3, 100, 0)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    check(#Route.current.legs == 0 and trackerTexts():find("No stops in Elwynn Forest; see below.", 1, true)
        and not H.Printed("run summary"), "a zone with nothing left says so, and the run goes on: " .. trackerTexts())
    -- The same when the last turn-in only prunes the route.
    S:Set("replanOnTurnIn", false)
    take(3, "Thomas's Request")
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    local planned = Route.current.plannedAt
    drop(3)
    H.Fire("QUEST_TURNED_IN", 3, 100, 0)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(#Route.current.legs == 0 and Route.current.plannedAt == planned and not H.Printed("run summary"),
        "without a re-plan after each turn-in the run goes on too")
    S:Set("replanOnTurnIn", true)
    -- A turn-in waits elsewhere and the open quest here is too far: "nothing to turn in" would be wrong.
    S:Set("objectives", "along")
    H.player = { x = 500, y = 90000, inst = 0 }
    take(4, "Murloc Trouble", { { text = "Murloc Forager slain: 2/10", have = 2, need = 10 } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(noteRow("^Click to route 1 quest anyway") and noteRow("in other zones")
        and trackerTexts():find("No open quest is close enough", 1, true) and not trackerTexts():find("Nothing to turn in", 1, true),
        "too far here, with a turn-in elsewhere: " .. trackerTexts())
    drop(4)
    H.player = { x = 500, y = 500, inst = 0 }
    S:Set("objectives", "all")
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    S:Set("trackerCompact", true)
    check(noteRow("in other zones"), "the compact tracker keeps the note on an empty route")
    S:Set("trackerCompact", false)
    elseRow = noteRow("in other zones")
    if elseRow then elseRow._scripts.OnClick(elseRow, "LeftButton") end
    H.Advance(1)
    check(not S:Get("currentZoneOnly") and legWith("quests", 5), "clicking the note brings back every zone: " .. kinds())

    S:Set("objectives", "along")
    H.quests = wasQuests
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    noErrors("only stops in this zone")
end

-- A run goes on through a conversation that empties the route for a moment: handing in the last quest
-- and taking the next one, or finishing an objective by talking, loses nothing from its totals.
do
    local function handIn(id)
        drop(id)
        H.Fire("QUEST_TURNED_IN", id, 100, 0)
        H.Fire("QUEST_LOG_UPDATE")
        H.Advance(1)
    end
    local function closeTalk()
        G.GossipFrame:Hide()
        H.Fire("GOSSIP_CLOSED")
        H.Advance(2)
    end
    local wasQuests = H.quests
    H.quests = {}
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    take(61, "Bandit Camp")
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(legWith("quests", 61) and ns.Run.progress.turnedIn == 0, "a new run starts")
    H.prints = {}
    G.GossipFrame:Show()
    handIn(61)
    check(#Route.current.legs == 0 and not H.Printed("run summary"), "the run isn't over while the window is open")
    take(62, "Ogre Chief")
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    closeTalk()
    check(legWith("quests", 62) and ns.Run.progress.turnedIn == 1, "the next quest goes on with the same run: " .. ns.Run.progress.turnedIn)
    G.GossipFrame:Show()
    handIn(62)
    closeTalk()
    check(ns.Run.progress.turnedIn == 2 and H.Printed("run summary: 2 quests"), "closing the window on an empty route ends the run")

    S:Set("objectives", "all")
    take(60, "Gnoll Menace", { { text = "Gnoll slain: 0/1", have = 0, need = 1 } })
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(ns.Run.progress.objectives == 0 and #Route.current.legs == 2, "an objective and its turn-in: " .. #Route.current.legs)
    G.GossipFrame:Show()
    local q = H.QuestByID(60)
    q.objectives[1].have, q.objectives[1].text, q.complete = 1, "Gnoll slain: 1/1", true
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    check(ns.Run.progress.objectives == 1, "an objective finished while talking counts")
    handIn(60)
    closeTalk()
    S:Set("objectives", "along")
    H.quests = wasQuests
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(1)
    noErrors("a run through conversations")
end

-- Timers and per-frame handlers: an error inside one is reported, not raised, and a broken OnUpdate
-- reaches the error handler once instead of every frame.
do
    local ran = false
    ns.After(0.1, function() error("timer boom") end)
    ns.After(0.1, function() ran = true end)
    local ok = pcall(H.Advance, 0.2)
    check(ok and ran, "a failing ns.After callback does not stop the others")
    check(#H.errors == 1 and H.errors[1]:find("timer boom"), "the timer error is reported")
    H.errors = {}
    local f = G.CreateFrame("Frame")
    local calls = 0
    f:SetScript("OnUpdate", ns.SafeUpdate(function() calls = calls + 1; error("frame boom") end))
    ok = pcall(H.Advance, 0.5)
    f:SetScript("OnUpdate", nil)
    check(ok and calls >= 5, "a failing OnUpdate keeps running (" .. calls .. " calls)")
    check(#H.errors == 1, "and reaches the error handler once (" .. #H.errors .. ")")
    H.errors = {}
end
noErrors("guarded timers")

-- /qr report and /qr apidump
do
    local printed = #H.prints
    G.SlashCmdList.QUESTRUNNER("report")
    local f = G.QuestRunnerReportFrame
    local report = f and f.edit:GetText() or ""
    check(f and f:IsShown() and report:find("^QuestRunner [^\n]+ bug report\nclient: 1%.60%.1 %(build 12345%), interface 16001, enUS\n"),
        "/qr report opens a window that starts with the versions: " .. report:sub(1, 120))
    check(report:find("\nroute: ") and report:find("\ndata: ") and report:find("\nwalking paths: "), "and holds the whole /qr debug dump")
    check(not report:find("|c", 1, true) and not report:find("|r", 1, true), "without chat colour codes")
    check(#H.prints == printed + 1 and H.prints[#H.prints]:find("issues/new/choose", 1, true), "chat only says where to report it")
    check(G.UISpecialFrames[#G.UISpecialFrames] == "QuestRunnerReportFrame", "Escape closes the window")
    f.edit:SetText("typed over")
    f.edit._scripts.OnTextChanged(f.edit, true)
    check(f.edit:GetText() == f.text, "typing in the window puts the report back")
    G.SlashCmdList.QUESTRUNNER("report")
    check(G.QuestRunnerReportFrame == f, "a second report reuses the window")
    f:Hide()

    G.C_TestThings = { DoIt = function() end, notAFunction = 1 }
    G.SlashCmdList.QUESTRUNNER("apidump")
    local d = G.QuestRunnerDB.apiDump
    local saved = {}
    for name in (d and d.names or ""):gmatch("[^\n]+") do saved[name] = true end
    check(d and d.client == "1.60.1" and d.interface == 16001 and saved.GetBuildInfo and saved.C_TestThings
        and saved["C_TestThings.DoIt"] and not saved["C_TestThings.notAFunction"],
        "/qr apidump saves the globals and the functions in C_* namespaces")
    G.SlashCmdList.QUESTRUNNER("apidump clear")
    check(G.QuestRunnerDB.apiDump == nil, "/qr apidump clear removes them")
    G.C_TestThings = nil
end
noErrors("report and apidump")

-- Translations ------------------------------------------------------------------------------------
do
    local L = ns.L
    check(L["no route."] == "no route.", "an untranslated text is its key")
    check(L["%ds [silver]"]:format(5) == "5s", "a key's context is dropped from the English text")
    check(L["a text no file has"] == "a text no file has", "an unknown key is its own text")
    check(ns.NewLocale("frFR") == nil, "a locale file for another language changes nothing")
    local english = ns.NewLocale("enUS")
    english["no route."] = true
    check(L["no route."] == "no route.", "the English list keeps the keys as they are")
    local client = ns.locale
    ns.locale = "deDE"
    local de = ns.NewLocale("deDE")
    de["test text [test]"] = "Testtext"
    de["test %s and %d [test]"] = "Test %s und %d"
    ns.locale = client
    check(L["test text [test]"] == "Testtext", "a translation for the client's language is used")
    check(L["test %s and %d [test]"]:format("a", 2) == "Test a und 2", "a translated format string takes the values")
    check(not pcall(function() L["no route."] = "x" end), "ns.L can't be written to")
end
noErrors("translations")

-- The xpWeighting experiment, picking Along the way quests by XP: a quest's value is its reward, its
-- kills and its follow-ups for the travel and work it adds, and it joins unless it's under half the
-- average of the open quests in reach. Off (the default, or under the master switch), nothing changes.
do
    local wasQuests = H.quests
    local QL = ns.QuestLog
    local function objectiveLeg(id)
        for _, leg in ipairs(Route.current.legs) do
            if leg.stop.kind == "objective" and leg.stop.quest.questID == id then return leg end
        end
    end
    local function leftReason(id)
        for _, l in ipairs(Route.current.objLeft or {}) do if l.quest.questID == id then return l.reason end end
    end
    local function replan()
        QL.ClearRewardCache()
        Route.Replan("test")
        H.Advance(1)
    end
    -- Murloc Trouble: 900 XP and eight kills of level-28 murlocs. Gnoll Menace: 5,000 XP for one
    -- gnoll close by. Next to the gnolls, the murlocs are poor for their time.
    H.quests = {}
    H.player, H.mapID = { x = 500, y = 500, inst = 0 }, nil
    take(4, "Murloc Trouble", { { text = "Murloc Forager slain: 2/10", have = 2, need = 10 } })
    take(60, "Gnoll Menace", { { text = "Gnoll slain: 0/1", have = 0, need = 1 } })
    H.QuestByID(4).xp, H.QuestByID(60).xp = 900, 5000
    local questXP = modules.QuestXP.xp
    modules.QuestXP.xp = {} -- no follow-up XP yet
    S:Set("objectives", "along")
    H.Fire("QUEST_LOG_UPDATE")
    replan()
    local leg = objectiveLeg(4)
    check(not S:Experiment("xpWeighting") and leg and objectiveLeg(60) and leg.stop.xpPerMin == nil,
        "experiment off: the detour limit lets both quests in, as before")
    local mark = #H.prints
    G.SlashCmdList.QUESTRUNNER("debug")
    check(not H.Printed("xp: open quests average", mark), "experiment off: /qr debug has no XP line")

    S:Set("xpWeighting", true)
    H.Advance(1)
    -- 900 XP plus eight kills of 162 over the travel and four minutes of killing: 398 XP a minute.
    local reason = leftReason(4) or ""
    check(not objectiveLeg(4) and reason:find("little XP for the time: 398 XP/min", 1, true) and reason:find("average"),
        "turning the experiment on plans again, and the poor quest stays out: " .. reason)
    leg = objectiveLeg(60)
    check(leg and leg.stop.xpPerMin and Route.current.xpAverage and leg.stop.xpPerMin > Route.current.xpAverage,
        "the rich quest joins with its XP per minute: " .. tostring(leg and leg.stop.xpPerMin))
    check(leg and tooltip(leg):find("while your open quests average", 1, true), "its tooltip says why")
    mark = #H.prints
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("experiments on: xpWeighting", mark) and H.Printed("xp: open quests average [%d,]+ XP/min", mark),
        "/qr debug names the experiment and the average")
    check(H.Printed("objective 1 of Gnoll Menace %[60%].-, [%d,]+ XP/min", mark), "/qr debug gives a routed quest's XP per minute")
    replan()
    check(not objectiveLeg(4) and objectiveLeg(60), "the same log in the same place plans the same")

    S:Set("experiments", false)
    H.Advance(1)
    check(objectiveLeg(4) and not objectiveLeg(4).stop.xpPerMin, "the master switch turns it off and plans again")
    S:Set("experiments", true)
    H.Advance(1)

    -- A poor quest with a rich follow-up nearby joins for it.
    modules.QuestXP.xp = questXP
    replan()
    leg = objectiveLeg(4)
    check(leg and leg.stop.chainName == "Murloc Chief" and leg.stop.chainXp == 20000 + 4 * ns.Util.MobXP(28, 30),
        "a poor quest joins for its follow-up, its reward and kills: " .. tostring(leg and leg.stop.chainXp))
    check(leg and tooltip(leg):find("leads to Murloc Chief", 1, true), "its tooltip names the follow-up")
    mark = #H.prints
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("Murloc Trouble %[4%].-XP/min, for Murloc Chief %+[%d,]+ XP", mark), "/qr debug names the follow-up too")
    modules.QuestXP.xp = {}

    -- Beyond the detour limit a quest must beat the average, not half of it. At 2,600 XP it's about
    -- 700 XP a minute against an average near 1,270: in at 3 minutes' detour, out at 1.
    H.QuestByID(4).xp = 2600
    replan()
    check(objectiveLeg(4), "within the detour limit, half the average is enough")
    S:Set("objectiveDetour", 1)
    H.Advance(1)
    reason = leftReason(4) or ""
    check(not objectiveLeg(4) and reason:find("too far for its XP", 1, true), "beyond it, the average must be beaten: " .. reason)
    S:Set("objectiveDetour", 3)
    H.QuestByID(4).xp = 900

    -- A quest past the cap doesn't count toward the average: its long travel would drag it down.
    local nearAverage
    -- Across the sea (Durotar), with the crossing made slow for this check.
    local fallback, crossing, flights, hearth = Route.CONTINENT_COST, ns.Flights.CROSSING, S:Get("useFlights"), S:Get("useHearth")
    Route.CONTINENT_COST, ns.Flights.CROSSING = 1000, 1000
    S:Set("useFlights", false)
    S:Set("useHearth", false)
    replan()
    nearAverage = Route.current.xpAverage
    FQ.npcs[205] = { name = "Distant Raptor", minLevel = 30, maxLevel = 30, spawns = { [14] = { { 50, 50 } } } }
    FQ.quests[63] = { name = "Distant Hunt", finishedBy = { { 120 } }, objectives = { { { 205 } } } }
    take(63, "Distant Hunt", { { text = "Distant Raptor slain: 0/1", have = 0, need = 1 } })
    H.QuestByID(63).xp = 5000
    H.Fire("QUEST_LOG_UPDATE")
    replan()
    check(not objectiveLeg(63) and (leftReason(63) or ""):find("too far") and nearAverage
        and math.abs(Route.current.xpAverage - nearAverage) < 0.01,
        ("a quest past the cap leaves the average alone: %s, %s vs %s"):format(tostring((leftReason(63))),
            tostring(Route.current.xpAverage), tostring(nearAverage)))
    -- With every quest past the cap, the average is over all of them rather than none.
    H.player = { x = 500, y = 90000, inst = 0 }
    replan()
    check(Route.current.xpAverage and Route.current.xpAverage > 0 and not objectiveLeg(4) and not objectiveLeg(60),
        "every quest far: an average still, and all too far: " .. tostring(Route.current.xpAverage))
    H.player = { x = 500, y = 500, inst = 0 }
    drop(63)
    FQ.quests[63], FQ.npcs[205] = nil, nil
    Route.CONTINENT_COST, ns.Flights.CROSSING = fallback, crossing
    S:Set("useFlights", flights)
    S:Set("useHearth", hearth)
    H.Fire("QUEST_LOG_UPDATE")

    -- On its own, with nothing to compare, a quest follows the detour limit; far away, too far.
    drop(60)
    H.Fire("QUEST_LOG_UPDATE")
    replan()
    check(objectiveLeg(4) and not objectiveLeg(4).stop.xpPerMin and not Route.current.xpAverage,
        "with nothing to compare, the detour limit decides")
    H.player = { x = 500, y = 90000, inst = 0 }
    replan()
    check(not objectiveLeg(4) and (leftReason(4) or ""):find("too far"), "too far is still too far: " .. tostring(leftReason(4)))
    H.player = { x = 500, y = 500, inst = 0 }

    -- A zone goal's quests are always routed, and count toward the average: the poor quest next to
    -- them stays out even though it's the only one weighed.
    take(60, "Gnoll Menace", { { text = "Gnoll slain: 0/1", have = 0, need = 1 } })
    H.QuestByID(60).xp = 5000
    H.Fire("QUEST_LOG_UPDATE")
    ns.Zone.Start(1429)
    H.Advance(2)
    replan()
    reason = leftReason(4) or ""
    check(objectiveLeg(60) and not objectiveLeg(4) and reason:find("little XP for the time", 1, true) and Route.current.xpAverage,
        "goal quests count toward the average: " .. reason)
    G.QuestRunnerCharDB.zone, ns.Zone.state = nil, nil
    drop(60)
    H.Fire("QUEST_LOG_UPDATE")
    replan()

    -- At the level cap nothing gives XP: the detour limit decides.
    H.level, H.QuestByID(4).xp = 60, 0
    replan()
    check(objectiveLeg(4) and not objectiveLeg(4).stop.xpPerMin, "without XP, the detour limit decides")
    H.level = nil

    modules.QuestXP.xp = questXP
    S:Set("xpWeighting", false)
    H.quests = wasQuests
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(2)
    noErrors("weighing by XP")
end

-- Solves that take seconds: what happens meanwhile must neither starve them nor be lost.
do
    local solveNow, clockNow, quests, player = ns.Solver.Solve, G.debugprofilestop, H.quests, H.player
    local at = 0
    G.debugprofilestop = function() at = at + 10; return at end -- every look finds the frame's budget spent
    local function slowly(frames)
        ns.Solver.Solve = function(input)
            for _ = 1, frames do ns.Solver.Yield() end
            return solveNow(input)
        end
    end
    H.quests = {}
    H.player = { x = 100, y = 100, inst = 0 }
    take(1, "Report to Dughan")
    take(5, "Across the Sea")
    S:Set("objectives", "off")
    S:Set("useFlights", false)
    fixture()
    ns.Flights.Invalidate()
    H.Fire("QUEST_LOG_UPDATE")
    Route.Replan("slow solves")
    H.Advance(3)

    -- Off the boat and standing at its dock: one plan, which gets to finish.
    local _, leg = legIndex(isBoat)
    if check(leg, "a leg goes by boat: " .. names()) then
        Route.SetNext(leg.stop.key)
        H.Advance(3)
        leg = Route.Next()
        local to = leg.transit.to
        slowly(30)
        H.player = { x = to.x + 5, y = to.y, inst = to.inst }
        H.Advance(16)
        check(Route.Next() ~= leg and Route.Next().transit == nil,
            "the plan after a crossing finishes, however long it takes: " .. Route.current.reason)
    end

    -- Handed in while a plan is being solved, when a turn-in alone doesn't plan again.
    ns.Solver.Solve = solveNow
    S:Set("replanOnTurnIn", false)
    Route.Plan("back")
    H.Advance(3)
    slowly(30)
    Route.Plan("slow")
    H.Advance(0.5)
    drop(1)
    H.Fire("QUEST_TURNED_IN", 1, 100, 0)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(12)
    check(legWith("quests", 5) and not legWith("quests", 1), "a quest handed in meanwhile doesn't come back: " .. names())

    ns.Solver.Solve, G.debugprofilestop, H.quests, H.player = solveNow, clockNow, quests, player
    S:Set("replanOnTurnIn", true)
    S:Set("useFlights", true)
    S:Set("objectives", "along")
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(3)
end
noErrors("slow solves")

-- Questie missing or too new/old: one plain message, no route, no errors; then back to normal.
do
    local real, realGet = G.LibQuestieDB, G.GetLibQuestieDB
    check(#libAsks >= 1 and libAsks[1].contract == 6 and libAsks[1].addon == "QuestRunner",
        "QuestieDB is asked for contract 6 by name")
    H.prints = {}
    -- Questie and QuestieDB not installed at all.
    G.LibQuestieDB, G.GetLibQuestieDB = nil, nil
    ns.QuestData.Start()
    check(ns.QuestData.status == "missing" and H.Printed("Install or enable Questie"), "missing Questie is explained")
    Route.Plan("test")
    check(Route.waitingForData, "no planning without Questie")
    -- A QuestieDB that refuses our contract: incompatible, not missing, and the global is never read.
    local globalRead = false
    G.LibQuestieDB = setmetatable({}, { __index = function() globalRead = true end })
    G.GetLibQuestieDB = fakeGetLib(setmetatable({ contractVersion = 5 }, { __index = real }))
    H.prints = {}
    ns.QuestData.Start()
    check(ns.QuestData.status == "incompatible" and H.Printed("needs contract 6"), "a refused contract is explained")
    check(not H.Printed("Install or enable Questie"), "a refused contract is not called missing Questie")
    check(not globalRead, "the LibQuestieDB global is left alone when GetLibQuestieDB exists")
    -- A QuestieDB from before GetLibQuestieDB: the global, checked with RequireContract.
    G.GetLibQuestieDB = nil
    G.LibQuestieDB = setmetatable({ RequireContract = function() return false, "contract mismatch" end }, { __index = real })
    ns.QuestData.Start()
    check(ns.QuestData.status == "incompatible" and H.Printed("contract mismatch"), "a wrong QuestieDB version is explained")
    G.LibQuestieDB = real
    H.prints = {}
    ns.QuestData.Start()
    check(ns.QuestData.status == "waiting" or ns.QuestData.status == "ready", "an older QuestieDB still works through the global")
    G.GetLibQuestieDB = realGet
    H.prints = {}
    ns.QuestData.Start()
    H.Advance(4)
    check(ns.QuestData.ready and Route.current, "the route comes back once Questie is usable")
    check(ns.Data.flightMasters[300], "flight masters come from the cache")
    G.SlashCmdList.QUESTRUNNER("debug")
    check(H.Printed("data: QuestRunner [^,]+, Questie"), "/qr debug says the QuestRunner version and where the data comes from")
end
noErrors("Questie missing or incompatible")

-- A setting planning reads must be declared to plan again when it changes, and one the travel network
-- reads to build that again; a forgotten flag would leave the setting without effect until the next plan.
do
    local quests, get, fire = H.quests, S.Get, ns.Fire
    local NO_PLAN = { enabled = true, debug = true, autoPlan = true, experiments = true }
    -- The settings fn reads, not counting the listeners of the messages it fires.
    local function readBy(fn)
        local read, counting = {}, true
        S.Get = function(self, key) if counting then read[key] = true end return get(self, key) end
        ns.Fire = function(...) counting = false; fire(...); counting = true end
        fn()
        S.Get, ns.Fire = get, fire
        return read
    end
    local function without(read, flag)
        local out = {}
        for key in pairs(read) do if not (S.byKey[key][flag] or NO_PLAN[key]) then out[#out + 1] = key end end
        return table.concat(out, ", ")
    end
    H.quests = {}
    take(3, "Thomas's Request")
    take(4, "Murloc Trouble", { { text = "Murloc Forager slain: 2/10", have = 2, need = 10 } })
    S:Set("xpWeighting", true)
    ns.Goal.Add(99)
    ns.Goal.Add(98)
    ns.Zone.Start(1429)
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(3)
    ns.Flights.Invalidate()
    local read = readBy(function() Route.Plan("settings read") end)
    check(Route.current.reason == "settings read" and read.objectiveDetour and read.zoneAbove and read.dungeonOrder
        and read.xpWeighting, "the plan reads its settings")
    check(without(read, "replan") == "", "settings planning reads without replan = true: " .. without(read, "replan"))
    ns.Flights.Invalidate()
    read = readBy(ns.Flights.Network)
    check(read.travelSpeed and without(read, "network") == "", "settings the network reads without network = true: " .. without(read, "network"))

    S:Set("travelSpeed", "epic")
    check(Route.current.reason == "settings changed" and ns.Flights.Network().gs == ns.Flights.WalkSpeed(), "and changing one plans again")
    S:Set("travelSpeed", "auto")
    local route = Route.current
    S:Set("lineThickness", 5)
    check(Route.current == route, "a setting without the flag doesn't")
    S:Set("lineThickness", 3)
    ns.Goal.Clear()
    ns.Zone.Stop()
    S:Set("xpWeighting", false)
    H.quests = quests
    H.Fire("QUEST_LOG_UPDATE")
    H.Advance(3)
end
noErrors("settings that plan again")

-- Auto turn-in's reward choice once reached players broken because nothing fired its event.
do
    local never = {}
    for event in pairs(H.registered) do
        if not H.fired[event] then never[#never + 1] = event end
    end
    table.sort(never)
    check(H.registered.QUEST_COMPLETE and H.registered.TAXIMAP_OPENED, "the addon's event registrations are recorded")
    check(#never == 0, "every event the addon registers is fired by this test; never fired: " .. table.concat(never, ", "))
end

check(#H.taints == 0, "nothing the addon did taints Blizzard's frames: " .. table.concat(H.taints, ", "))

print(("addon: %d checks, %d failures"):format(checks, failures))
if failures > 0 then
    print("last chat lines:")
    for i = math.max(1, #H.prints - 15), #H.prints do print("  " .. H.prints[i]) end
end
return failures
