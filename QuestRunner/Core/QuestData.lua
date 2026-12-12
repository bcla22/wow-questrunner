-- Quest, NPC, object and objective data, read live from Questie's database on the player's machine.
--
-- QuestRunner ships no quest data. Questie (with its QuestieDB database addon) is a required
-- dependency, and this module reads it through QuestieDB's public API, asked for with
-- `GetLibQuestieDB(contract, addonName)` (or, on a QuestieDB older than 1.1.12, the `LibQuestieDB`
-- global checked with `RequireContract`) once Questie reports ready (`Questie.API.RegisterOnReady`),
-- so its corrections are part of what we read. Updating Questie updates the data; nothing is exported.
--
-- A few things come from Questie internals because no public API offers them: zone -> map ids,
-- dungeons and their entrances (Questie's ZoneDB module), the auto turn-in blocklists
-- (AutoQuesting) and whether the player can take a quest (QuestieDB.IsDoable, for the dungeon
-- goal). All are feature-detected: without ZoneDB nothing can be placed and the data reports
-- itself unusable; without the others auto turn-in loses the extra check, the dungeon list is
-- empty, or Core/Goal.lua checks quests itself.
--
-- The rest of the addon reads the same table shapes the bundled data used to have, filled on
-- first use and kept for the session:
--   ns.Data.quests[questId]      = { npcFinisherIds|false, objectFinisherIds|false }
--   ns.Data.npcs/objects[id]     = { name, friendlyToFaction|nil, spawns|nil, dungeonEntrances|nil }
--   ns.Data.objectives[questId]  = { { type, npcIds|false, objectIds|false, vendorNpcIds|false, spawns|false }, ... }
--     in quest-log order; type: m monster, o object, i item, k kill credit, e event/explore, r reputation, s spell
--   ns.Data.mobs/mobObjects[id]  = { name, spawns|false, onlyInDungeon }
--   ns.Data.flightMasters[id]    = { name, friendlyToFaction|nil, spawns } (scanned in the background,
--     cached in QuestRunnerDB per QuestieDB version and locale)
--   ns.Data.disallowedNPCs / disallowedQuests = { [id] = true } (Questie's auto turn-in blocklists)
--   ns.Data.questInfo[questId]   = { name, npcStarters = {ids}, objectStarters = {ids}, itemStarters = {ids},
--     level (required player level), questLevel|nil, races|nil, classes|nil (bitmasks), preSingle|nil, preGroup|nil,
--     exclusiveTo|nil (quest id lists) } for the dungeon goal (Core/Goal.lua)
-- Dungeons: QuestData.Dungeons() lists them, QuestData.DungeonEntrances(areaId) places them,
-- QuestData.DungeonOfInstance(instanceID) says which one the player is in, and
-- QuestData.DungeonQuests(areaId) gives the quests whose zone is that dungeon, from a background
-- scan of every quest (cached in QuestRunnerDB like the flight masters; fires DUNGEONS_READY).
--   spawns/entrances = { [uiMapId] = { x1, y1, x2, y2, ... } } in 0-100 map percentages
-- Before the data is ready every lookup returns nil. Fires DATA_READY when it becomes usable.
local ADDON, ns = ...

local QuestData = {}
ns.QuestData = QuestData

-- QuestieDB contract versions. GetLibQuestieDB came with contract 6, so that is what we ask it for;
-- a QuestieDB from before it is checked against 4, the newest contract whose features we use.
QuestData.CONTRACT = 6
QuestData.LEGACY_CONTRACT = 4
local MAX_SOURCES = 40      -- an item dropped by more NPCs than this is a world drop; keep the first ones
local SPAWN_CELL = 0.6      -- map percent; spawns closer than this on one map are merged (about 20 yd)
local SCAN_BUDGET_MS = 4    -- per frame, for the background flight master scan
local floor = math.floor

QuestData.ready = false
QuestData.status = "waiting" -- waiting | ready | missing | incompatible
QuestData.problem = nil      -- player-facing text when status is missing or incompatible

local DB, ZoneDB             -- LibQuestieDB, Questie's ZoneDB module (set when ready)
local QuestieDBModule        -- Questie's QuestieDB module, when it has IsDoable

-- Lookup tables ------------------------------------------------------------------------------

local caches = {}

-- A table filled on first lookup by build(id); a nil result is remembered too. An error inside
-- build is reported once and that id treated as unknown, so bad data can't break a route.
local function lazy(build)
    local missing = {}
    local t = setmetatable({}, { __index = function(self, id)
        if not QuestData.ready or type(id) ~= "number" or missing[id] then return nil end
        local ok, v = pcall(build, id)
        if not ok then
            ns.ReportError(v)
            v = nil
        end
        if v == nil then missing[id] = true else rawset(self, id, v) end
        return v
    end })
    caches[#caches + 1] = { t, missing }
    return t
end

local function resetCaches()
    for _, c in ipairs(caches) do wipe(c[1]); wipe(c[2]) end
end

-- Coordinates --------------------------------------------------------------------------------

local function round2(v) return floor(v * 100 + 0.5) / 100 end

local function addPoint(out, map, x, y)
    local list = out[map]
    if not list then list = {}; out[map] = list end
    list[#list + 1] = round2(x)
    list[#list + 1] = round2(y)
end

local uiMapCache = {}
local function uiMap(areaId)
    local m = uiMapCache[areaId]
    if m == nil then
        m = ZoneDB:GetUiMapIdByAreaId(areaId) or false
        if m == 0 then m = false end
        uiMapCache[areaId] = m
    end
    return m or nil
end

-- Questie spawns { [areaId] = { {x, y}, ... } } -> spawns and dungeon entrances by uiMapId.
-- A spawn at (-1, -1) is inside the dungeon with that area id: its entrances are used instead.
local function convertSpawns(spawns, waypoints)
    local sp, en = {}, {}
    for areaId, list in pairs(spawns or {}) do
        for _, c in ipairs(list) do
            if c[1] == -1 or c[2] == -1 then
                for _, loc in ipairs(ZoneDB:GetDungeonLocation(areaId) or {}) do
                    local m = uiMap(loc[1])
                    if m then addPoint(en, m, loc[2], loc[3]) end
                end
            elseif c[1] and c[2] then
                local m = uiMap(areaId)
                if m then addPoint(sp, m, c[1], c[2]) end
            end
        end
    end
    -- NPCs that only patrol: use the first point of each path.
    if not next(sp) and waypoints then
        for areaId, paths in pairs(waypoints) do
            local m = uiMap(areaId)
            if m then
                for _, path in ipairs(paths) do
                    local p = path[1]
                    if p and p[1] and p[1] ~= -1 then addPoint(sp, m, p[1], p[2]) end
                end
            end
        end
    end
    return (next(sp) and sp or nil), (next(en) and en or nil)
end

-- Merges spawns closer than SPAWN_CELL on one map and drops points off the map.
local function thin(points)
    if not points then return nil end
    local out = {}
    for m, c in pairs(points) do
        local seen, kept = {}, {}
        for i = 1, #c - 1, 2 do
            local x, y = c[i], c[i + 1]
            if x >= 0 and x <= 100 and y >= 0 and y <= 100 then
                local cell = floor(x / SPAWN_CELL) * 1000 + floor(y / SPAWN_CELL)
                if not seen[cell] then
                    seen[cell] = true
                    kept[#kept + 1] = x
                    kept[#kept + 1] = y
                end
            end
        end
        if #kept > 0 then out[m] = kept end
    end
    return next(out) and out or nil
end

-- { [areaId] = { {x, y}, ... } } (event and extra-objective spots) -> spawns by uiMapId.
local function areaPoints(coords)
    local sp = {}
    for areaId, list in pairs(coords or {}) do
        local m = uiMap(areaId)
        for _, c in ipairs(list) do
            if m and c[1] and c[1] ~= -1 then addPoint(sp, m, c[1], c[2]) end
        end
    end
    return next(sp) and sp or nil
end

local function ids(list)
    local out = {}
    for _, id in ipairs(list or {}) do
        if #out >= MAX_SOURCES then break end
        if type(id) == "number" then out[#out + 1] = id end
    end
    return out
end

-- Entities -----------------------------------------------------------------------------------

local function npcGet(id, key) return DB.Npc.Get(id, key) end
local function objGet(id, key) return DB.Object.Get(id, key) end

ns.Data.quests = lazy(function(questId)
    local f = DB.Quest.Get(questId, "finishedBy")
    local n, o = f and ids(f[1]), f and ids(f[2])
    if not ((n and #n > 0) or (o and #o > 0)) then return nil end
    return { (#n > 0) and n or false, (#o > 0) and o or false }
end)

ns.Data.npcs = lazy(function(id)
    local name = npcGet(id, "name")
    if not name then return nil end
    local sp, en = convertSpawns(npcGet(id, "spawns"), npcGet(id, "waypoints"))
    return { name, npcGet(id, "friendlyToFaction"), sp, en }
end)

ns.Data.objects = lazy(function(id)
    local name = objGet(id, "name")
    if not name then return nil end
    local sp, en = convertSpawns(objGet(id, "spawns"), nil)
    return { name, nil, sp, en }
end)

ns.Data.mobs = lazy(function(id)
    local name = npcGet(id, "name")
    if not name then return nil end
    local sp, en = convertSpawns(npcGet(id, "spawns"), npcGet(id, "waypoints"))
    sp = thin(sp)
    return { name, sp or false, (en and not sp) and true or false }
end)

ns.Data.mobObjects = lazy(function(id)
    local name = objGet(id, "name")
    if not name then return nil end
    local sp, en = convertSpawns(objGet(id, "spawns"), nil)
    sp = thin(sp)
    return { name, sp or false, (en and not sp) and true or false }
end)

-- What the dungeon goal needs to know about a quest it may route the player to pick up.
local function idList(v)
    if type(v) ~= "table" or #v == 0 then return nil end
    return v
end

ns.Data.questInfo = lazy(function(questId)
    local Q = DB.Quest
    local name = Q.Get(questId, "name")
    if not name then return nil end
    local s = Q.Get(questId, "startedBy") or {}
    return {
        name = name,
        npcStarters = ids(s[1]), objectStarters = ids(s[2]), itemStarters = ids(s[3]),
        level = Q.Get(questId, "requiredLevel") or 0, questLevel = Q.Get(questId, "questLevel"),
        races = Q.Get(questId, "requiredRaces"), classes = Q.Get(questId, "requiredClasses"),
        preSingle = idList(Q.Get(questId, "preQuestSingle")), preGroup = idList(Q.Get(questId, "preQuestGroup")),
        exclusiveTo = idList(Q.Get(questId, "exclusiveTo")),
    }
end)

-- Objectives in the order the quest log lists them: Questie's objective order, with its
-- "objective first" hints, each with what it needs and where.
local CODES = { monster = "m", object = "o", item = "i", killcredit = "k", event = "e", rep = "r", spell = "s" }

ns.Data.objectives = lazy(function(questId)
    local Q = DB.Quest
    local raw = Q.Get(questId, "objectives")
    local trigger = Q.Get(questId, "triggerEnd")
    local firsts = DB.ObjectiveFirst or {}
    local first = {
        object = firsts.objectObjectiveFirst, item = firsts.itemObjectiveFirst,
        killcredit = firsts.killCreditObjectiveFirst, spell = firsts.spellObjectiveFirst,
        event = firsts.eventObjectiveFirst,
    }
    local list = {}
    -- o = { npcIds, objectIds, vendorIds, spawns }
    local function put(kind, o)
        o.t = kind
        if first[kind] and first[kind][questId] then table.insert(list, 1, o) else list[#list + 1] = o end
    end
    if raw then
        for _, c in pairs(raw[1] or {}) do
            if c then put("monster", { n = ids({ c[1] }) }) end
        end
        for _, c in pairs(raw[2] or {}) do
            if c then put("object", { o = ids({ c[1] }) }) end
        end
        for _, c in pairs(raw[3] or {}) do
            if c then
                local I = DB.Item
                put("item", { n = ids(I.Get(c[1], "npcDrops")), o = ids(I.Get(c[1], "objectDrops")),
                    v = ids(I.Get(c[1], "vendors")) })
            end
        end
        if raw[4] then put("rep", {}) end
        if type(raw[5]) == "table" then
            for _, c in pairs(raw[5]) do
                if c then
                    local all = ids(c[1])
                    if #all == 0 and c[2] then all[1] = c[2] end -- the credit NPC, only if no real mobs are listed
                    put("killcredit", { n = all })
                end
            end
        end
        for _, c in pairs(raw[6] or {}) do
            if c then put("spell", {}) end
        end
    end
    if trigger then put("event", { sp = areaPoints(trigger[2]) }) end
    -- Questie's hand-made extra locations for objectives its data cannot place.
    for _, e in pairs(Q.Get(questId, "extraObjectives") or {}) do
        local o = e[4] and list[e[4]]
        if o then
            local sp = e[1] and areaPoints(e[1])
            if sp then
                o.sp = o.sp or {}
                for m, pts in pairs(sp) do
                    o.sp[m] = o.sp[m] or {}
                    for _, v in ipairs(pts) do table.insert(o.sp[m], v) end
                end
            end
            for _, ref in ipairs(e[5] or {}) do
                if ref[1] == "monster" then
                    o.n = o.n or {}; o.n[#o.n + 1] = ref[2]
                elseif ref[1] == "object" then
                    o.o = o.o or {}; o.o[#o.o + 1] = ref[2]
                end
            end
        end
    end
    if #list == 0 then return nil end
    local out = {}
    for i, o in ipairs(list) do
        local function idsOrFalse(v) return (v and #v > 0) and v or false end
        out[i] = { CODES[o.t] or "s", idsOrFalse(o.n), idsOrFalse(o.o), idsOrFalse(o.v), thin(o.sp) or false }
    end
    return out
end)

ns.Data.flightMasters = {}
ns.Data.disallowedNPCs = {}
ns.Data.disallowedQuests = {}

-- Flight masters -----------------------------------------------------------------------------
-- Every NPC with the flight master flag, so the "target next" key can target the one at a
-- flight point. That means looking at every NPC, so it runs a few milliseconds per frame after
-- login and is cached per QuestieDB version and locale.

local function hasFlag(flags, flag)
    if bit and bit.band then return bit.band(flags, flag) ~= 0 end
    return floor(flags / flag) % 2 == 1 -- flag is a single bit
end
QuestData.HasFlag = hasFlag

local scanFrame = CreateFrame("Frame")
scanFrame:Hide()

local function cacheKey()
    local getMeta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    return ("%s|%s|%s"):format(tostring(getMeta("QuestieDB", "Version")), tostring(GetLocale and GetLocale()),
        tostring(DB.contractVersion))
end

local function finishScan(found, key)
    ns.Data.flightMasters = found
    QuestRunnerDB.flightMasters = { key = key, list = found }
    if ns.Flights then ns.Flights.Invalidate() end
    local n = 0
    for _ in pairs(found) do n = n + 1 end
    ns.Debug("flight masters read from Questie:", n)
end

local function scanFlightMasters()
    local flag = DB.Enum and DB.Enum.npcFlags and DB.Enum.npcFlags.FLIGHT_MASTER
    if not flag or not DB.Npc.GetAllIds then return end
    local key = cacheKey()
    local saved = QuestRunnerDB and QuestRunnerDB.flightMasters
    if saved and saved.key == key and type(saved.list) == "table" then
        ns.Data.flightMasters = saved.list
        return
    end
    local all = DB.Npc.GetAllIds()
    local found, i = {}, 1
    scanFrame:SetScript("OnUpdate", ns.SafeUpdate(function(self)
        local stop = debugprofilestop() + SCAN_BUDGET_MS
        while i <= #all and debugprofilestop() < stop do
            local id = all[i]
            i = i + 1
            local flags = npcGet(id, "npcFlags")
            if flags and hasFlag(flags, flag) then
                local sp = convertSpawns(npcGet(id, "spawns"), nil)
                if sp then found[id] = { npcGet(id, "name"), npcGet(id, "friendlyToFaction"), sp } end
            end
        end
        if i > #all then
            self:SetScript("OnUpdate", nil)
            self:Hide()
            finishScan(found, key)
        end
    end))
    scanFrame:Show()
end

-- Dungeons ------------------------------------------------------------------------------------
-- Questie's ZoneDB knows every dungeon (and raid), its name and where its entrances are. Which
-- quests belong to one takes a look at every quest's zone, so that runs in the background after
-- the flight master scan and is cached the same way.

local dungeonQuests          -- { [dungeon areaId] = { questIds } } once scanned
local dungeonScanFrame = CreateFrame("Frame")
dungeonScanFrame:Hide()

local function dungeonTable()
    local ok, t = pcall(function() return ZoneDB and ZoneDB.GetDungeons and ZoneDB:GetDungeons() end)
    return ok and type(t) == "table" and t or nil
end

-- The dungeon an area id belongs to: itself, or the dungeon it is another part of.
local function dungeonOf(areaId, dungeons)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if dungeons[areaId] then return areaId end
    if ZoneDB.IsDungeonZone and ZoneDB.GetParentZoneId and ZoneDB.IsDungeonZone(areaId) then
        local parent = ZoneDB:GetParentZoneId(areaId)
        if parent and dungeons[parent] then return parent end
    end
    return nil
end

---Every dungeon Questie knows, as { [areaId] = name }; empty before the data is ready or when this
---Questie has no dungeon list.
local dungeonNames -- built once: names don't change within a session
function QuestData.Dungeons()
    if dungeonNames then return dungeonNames end
    local out = {}
    local dungeons = QuestData.ready and dungeonTable()
    for areaId, d in pairs(dungeons or {}) do
        local ok, name = pcall(ZoneDB.GetLocalizedDungeonName, ZoneDB, areaId)
        name = ok and name or (type(d) == "table" and d[1]) or nil
        if type(name) == "string" then out[areaId] = name end
    end
    if next(out) then dungeonNames = out end
    return out
end

---A dungeon's entrances as { [uiMapId] = { x1, y1, ... } } (0-100), or nil when unknown.
function QuestData.DungeonEntrances(areaId)
    if not QuestData.ready then return nil end
    local en = {}
    for _, loc in ipairs(ZoneDB:GetDungeonLocation(areaId) or {}) do
        local m = uiMap(loc[1])
        if m then addPoint(en, m, loc[2], loc[3]) end
    end
    return next(en) and en or nil
end

---The dungeon (area id) of a game instance id, from Questie's ZoneDB.instanceIdToAreaId, or nil.
function QuestData.DungeonOfInstance(instanceID)
    if not (QuestData.ready and instanceID) then return nil end
    local map = ZoneDB and ZoneDB.instanceIdToAreaId
    local area = type(map) == "table" and map[instanceID] or nil
    local dungeons = dungeonTable()
    return (type(area) == "number" and dungeons) and dungeonOf(area, dungeons) or nil
end

---The quests whose zone is this dungeon, or nil while the background scan is still running.
function QuestData.DungeonQuests(areaId)
    if not dungeonQuests then return nil end
    return dungeonQuests[areaId] or {}
end

---True once QuestData.DungeonQuests can answer.
function QuestData.DungeonQuestsReady()
    return dungeonQuests ~= nil
end

---Whether Questie thinks the player can take a quest now (race, class, earlier quests,
---reputation, professions, exclusive quests, quests Questie hides), or nil when this Questie has
---no such check. It doesn't look at the player's level.
function QuestData.IsDoable(questId)
    if not (QuestData.ready and QuestieDBModule) then return nil end
    local ok, v = pcall(QuestieDBModule.IsDoable, questId)
    if not ok then return nil end
    return v and true or false
end

---True when Questie's own "can the player take it" check is there to use.
function QuestData.HasDoableCheck()
    return QuestieDBModule ~= nil
end

local function finishDungeonScan(found, key)
    dungeonQuests = found
    QuestRunnerDB.dungeonQuests = { key = key, list = found }
    ns.Fire("DUNGEONS_READY")
end

local function scanDungeonQuests()
    local dungeons = dungeonTable()
    if not (dungeons and DB.Quest.GetAllIds) then
        dungeonQuests = {}
        return
    end
    -- Questie's own version too: its corrections (zoneOrSort) and ZoneDB (dungeons) decide the index.
    local getMeta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local key = cacheKey() .. "|" .. tostring(getMeta("Questie", "Version"))
    local saved = QuestRunnerDB and QuestRunnerDB.dungeonQuests
    if saved and saved.key == key and type(saved.list) == "table" then
        finishDungeonScan(saved.list, key)
        return
    end
    local all = DB.Quest.GetAllIds()
    local found, i = {}, 1
    dungeonScanFrame:SetScript("OnUpdate", ns.SafeUpdate(function(self)
        if scanFrame:IsShown() then return end -- after the flight masters
        local stop = debugprofilestop() + SCAN_BUDGET_MS
        while i <= #all and debugprofilestop() < stop do
            local id = all[i]
            i = i + 1
            local d = dungeonOf(DB.Quest.Get(id, "zoneOrSort"), dungeons)
            if d then
                found[d] = found[d] or {}
                table.insert(found[d], id)
            end
        end
        if i > #all then
            self:SetScript("OnUpdate", nil)
            self:Hide()
            finishDungeonScan(found, key)
        end
    end))
    dungeonScanFrame:Show()
end

-- Startup ------------------------------------------------------------------------------------

local function fail(status, text)
    QuestData.status, QuestData.problem, QuestData.ready = status, text, false
    ns.Print("|cffff8040" .. text .. "|r")
end

local function onQuestieReady()
    local loader = QuestieLoader
    local okZ, zones = pcall(function() return loader and loader:ImportModule("ZoneDB") end)
    if not (okZ and zones and zones.GetUiMapIdByAreaId and zones.GetDungeonLocation) then
        fail("incompatible", "this version of Questie works differently from what QuestRunner knows, so no route " ..
            "can be planned. Update QuestRunner, or tell us which Questie version you have.")
        return
    end
    ZoneDB = zones
    local okQ, qdb = pcall(function() return loader:ImportModule("QuestieDB") end)
    QuestieDBModule = (okQ and type(qdb) == "table" and type(qdb.IsDoable) == "function") and qdb or nil
    local okA, auto = pcall(function() return loader:ImportModule("AutoQuesting") end)
    local priv = okA and auto and auto.private
    if priv and type(priv.disallowedNPCs) == "table" then ns.Data.disallowedNPCs = priv.disallowedNPCs end
    if priv and type(priv.disallowedQuests) == "table" and type(priv.disallowedQuests.turnIn) == "table" then
        ns.Data.disallowedQuests = priv.disallowedQuests.turnIn
    else
        ns.Debug("Questie's auto turn-in blocklists were not found; auto turn-in goes without them")
    end
    wipe(uiMapCache)
    resetCaches()
    QuestData.status, QuestData.problem, QuestData.ready = "ready", nil, true
    dungeonQuests = nil
    ns.Fire("DATA_READY")
    scanFlightMasters()
    scanDungeonQuests()
end

local function incompatible(why)
    fail("incompatible", "QuestRunner can't read this Questie database version" ..
        (why and (": " .. tostring(why)) or ".") .. " Update Questie and QuestRunner.")
end

---Checks Questie and QuestieDB and waits for Questie to finish loading. Called once at login.
function QuestData.Start()
    local modern = GetLibQuestieDB ~= nil
    if modern then
        -- Never read the LibQuestieDB global when this exists: QuestieDB names addons that still do.
        local refused
        DB, refused = GetLibQuestieDB(QuestData.CONTRACT, ADDON)
        if not DB then return incompatible(refused) end -- QuestieDB has told the player too
    else
        DB = LibQuestieDB -- a QuestieDB from before 1.1.12
    end
    if not (DB and DB.Quest and DB.Npc and Questie and Questie.API and Questie.API.RegisterOnReady) then
        fail("missing", "Questie is not loaded, and QuestRunner reads its quest data from Questie. " ..
            "Install or enable Questie (it comes with its QuestieDB database), then /reload.")
        return
    end
    if not modern then
        local ok, msg = false, nil
        if DB.RequireContract then ok, msg = DB.RequireContract(QuestData.LEGACY_CONTRACT) end
        if not ok then return incompatible(msg) end
    end
    Questie.API.RegisterOnReady(ns.Safe(onQuestieReady))
end

---One line describing where the data comes from, for /qr status.
function QuestData.Describe()
    local getMeta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local base = ("Questie %s, QuestieDB %s"):format(tostring(getMeta("Questie", "Version")),
        tostring(getMeta("QuestieDB", "Version")))
    if QuestData.status == "ready" then return base end
    if QuestData.status == "waiting" then return base .. " (waiting for Questie to finish loading)" end
    return QuestData.problem or QuestData.status
end

ns.On("LOGIN", function() QuestData.Start() end)
