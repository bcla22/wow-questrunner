-- Quest, NPC, object and objective data, read live from the player's own Questie install.
-- QuestRunner ships no quest data.
--
-- Table shapes, filled on first lookup and cached for the session:
--   ns.Data.quests[questId]      = { npcFinisherIds|false, objectFinisherIds|false }
--   ns.Data.npcs/objects[id]     = { name, friendlyToFaction|nil, spawns|nil, dungeonEntrances|nil }
--   ns.Data.objectives[questId]  = { { type, npcIds|false, objectIds|false, vendorNpcIds|false, spawns|false, action }, ... }
--     in quest-log order; type: m monster, o object, i item, k kill credit, e event/explore, r reputation, s spell;
--     action (m and k only): what the NPC is for: "slay", "talk", "interact" or "event"
--   ns.Data.mobs/mobObjects[id]  = { name, spawns|false, onlyInDungeon, hasFlags (mobs only: it talks, trades, ...),
--     level|false (mobs only: the lowest it spawns at) }
--   ns.Data.flightMasters[id]    = { name, friendlyToFaction|nil, spawns }
--   ns.Data.disallowedNPCs / disallowedQuests = { [id] = true } (Questie's auto turn-in blocklists)
--   ns.Data.questInfo[questId]   = { name, npcStarters = {ids}, objectStarters = {ids}, itemStarters = {ids},
--     level (required player level), questLevel|nil, races|nil, classes|nil (bitmasks), preSingle|nil, preGroup|nil,
--     exclusiveTo|nil (quest id lists), next|nil (the next quest in its chain) }
--   spawns/entrances = { [uiMapId] = { x1, y1, x2, y2, ... } } in 0-100 map percentages
-- Every lookup returns nil until the data is ready (DATA_READY).
local ADDON, ns = ...
local L = ns.L

local QuestData = {}
ns.QuestData = QuestData

-- QuestieDB contract versions. GetLibQuestieDB came with contract 6, so that is what we ask it for;
-- a QuestieDB from before it is checked against 4, the newest contract whose features we use.
QuestData.CONTRACT = 6
QuestData.LEGACY_CONTRACT = 4
local MAX_SOURCES = 40      -- an item dropped by more NPCs than this is a world drop; keep the first ones
local SPAWN_CELL = 0.6      -- map percent; spawns closer than this on one map are merged (about 20 yd)
local SCAN_BUDGET_MS = 4    -- per frame, for the background scans (flight masters, quest index)
local floor = math.floor

QuestData.ready = false
QuestData.status = "waiting" -- waiting | ready | missing | incompatible
QuestData.problem = nil      -- player-facing text when status is missing or incompatible

local DB, ZoneDB             -- LibQuestieDB, Questie's ZoneDB module (set when ready)
local QuestieDBModule        -- Questie's QuestieDB module, when it has IsDoable
local QuestXPModule          -- Questie's QuestXP module (reward XP of any quest), when found

-- Lookup tables ------------------------------------------------------------------------------

local caches = {}

-- A nil result is remembered too. An error in build is reported once and that id treated as
-- unknown, so bad data can't break a route.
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

local function addEntrances(out, areaId)
    for _, loc in ipairs(ZoneDB:GetDungeonLocation(areaId) or {}) do
        local m = uiMap(loc[1])
        if m then addPoint(out, m, loc[2], loc[3]) end
    end
end

-- A spawn at (-1, -1) is inside the dungeon with that area id: its entrances are used instead.
local function convertSpawns(spawns, waypoints)
    local sp, en = {}, {}
    for areaId, list in pairs(spawns or {}) do
        for _, c in ipairs(list) do
            if c[1] == -1 or c[2] == -1 then
                addEntrances(en, areaId)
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
    return { name, sp or false, (en and not sp) and true or false, (npcGet(id, "npcFlags") or 0) ~= 0,
        npcGet(id, "minLevel") or npcGet(id, "maxLevel") or false }
end)

ns.Data.mobObjects = lazy(function(id)
    local name = objGet(id, "name")
    if not name then return nil end
    local sp, en = convertSpawns(objGet(id, "spawns"), nil)
    sp = thin(sp)
    return { name, sp or false, (en and not sp) and true or false }
end)

local function idList(v)
    if type(v) ~= "table" or #v == 0 then return nil end
    return v
end

local function nextInChain(v)
    return type(v) == "number" and v > 0 and v or nil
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
        next = nextInChain(Q.Get(questId, "nextQuestInChain")),
    }
end)

local CODES = { monster = "m", object = "o", item = "i", killcredit = "k", event = "e", rep = "r", spell = "s" }

-- The game counts many things as credit for an NPC, often an invisible one: talking to it, healing
-- it, reaching a place. Questie says which with an icon, or only with a text of its own; neither
-- means a plain kill.
local function creditAction(icon, text)
    local I = DB.Enum and DB.Enum.iconTypes or Questie -- not in QuestieDB's documented API
    if not icon or icon == 0 then return (text and text ~= "") and "interact" or "slay" end
    if icon == I.ICON_TYPE_SLAY then return "slay" end
    if icon == I.ICON_TYPE_TALK then return "talk" end
    if icon == I.ICON_TYPE_EVENT then return "event" end
    return "interact"
end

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
    local function put(kind, o)
        o.t = kind
        if first[kind] and first[kind][questId] then table.insert(list, 1, o) else list[#list + 1] = o end
    end
    if raw then
        for _, c in pairs(raw[1] or {}) do
            if c then put("monster", { n = ids({ c[1] }), action = creditAction(c[3], c[2]) }) end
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
                    put("killcredit", { n = all, action = creditAction(c[4], c[3]) })
                end
            end
        end
        for _, c in pairs(raw[6] or {}) do
            if c then put("spell", {}) end
        end
    end
    if trigger then put("event", { sp = areaPoints(trigger[2]) }) end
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
        out[i] = { CODES[o.t] or "s", idsOrFalse(o.n), idsOrFalse(o.o), idsOrFalse(o.v), thin(o.sp) or false, o.action }
    end
    return out
end)

ns.Data.flightMasters = {}
ns.Data.disallowedNPCs = {}
ns.Data.disallowedQuests = {}

-- Flight masters -----------------------------------------------------------------------------
-- Finding the flight masters means looking at every NPC, so it runs a few ms per frame after login.

local function hasFlag(flags, flag)
    if bit and bit.band then return bit.band(flags, flag) ~= 0 end
    return floor(flags / flag) % 2 == 1 -- flag is a single bit
end
QuestData.HasFlag = hasFlag

-- Calls visit(id) for every id, a few ms per frame, then done(). after: a scan to wait for.
local function scan(frame, list, visit, done, after)
    local i = 1
    frame:SetScript("OnUpdate", ns.SafeUpdate(function(self)
        if after and after:IsShown() then return end
        local stop = debugprofilestop() + SCAN_BUDGET_MS
        while i <= #list and debugprofilestop() < stop do
            local id = list[i]
            i = i + 1
            visit(id)
        end
        if i > #list then
            self:SetScript("OnUpdate", nil)
            self:Hide()
            done()
        end
    end))
    frame:Show()
end

local scanFrame = CreateFrame("Frame")
scanFrame:Hide()

local function cacheKey()
    return ("%s|%s|%s"):format(tostring(ns.AddonMeta("QuestieDB", "Version")), tostring(GetLocale and GetLocale()),
        tostring(DB.contractVersion))
end

local function finishScan(found, key)
    ns.Data.flightMasters = found
    QuestRunnerDB.flightMasters = { key = key, list = found }
    ns.Fire("FLIGHT_MASTERS_READY")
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
    local found = {}
    scan(scanFrame, DB.Npc.GetAllIds(), function(id)
        local flags = npcGet(id, "npcFlags")
        if flags and hasFlag(flags, flag) then
            local sp = convertSpawns(npcGet(id, "spawns"), nil)
            if sp then found[id] = { npcGet(id, "name"), npcGet(id, "friendlyToFaction"), sp } end
        end
    end, function() finishScan(found, key) end)
end

-- Dungeons and zones ------------------------------------------------------------------------------
-- Indexing quests by dungeon (their zone) and by where their quest givers stand looks at every
-- quest, so it runs after the flight master scan. A quest's own zone is not where it is given
-- often enough (about 6 in 10 quests) to index zones by it.

local dungeonQuests          -- { [dungeon areaId] = { questIds } } once scanned
local zoneQuests             -- { [uiMapId] = { questIds given there } } once scanned
local zoneLevels             -- { [questId] = quest level (else its required level) } for those
local indexFrame = CreateFrame("Frame")
indexFrame:Hide()

local function dungeonTable()
    local ok, t = pcall(function() return ZoneDB and ZoneDB.GetDungeons and ZoneDB:GetDungeons() end)
    return ok and type(t) == "table" and t or nil
end

local function dungeonOf(areaId, dungeons)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if dungeons[areaId] then return areaId end
    if ZoneDB.IsDungeonZone and ZoneDB.GetParentZoneId and ZoneDB.IsDungeonZone(areaId) then
        local parent = ZoneDB:GetParentZoneId(areaId)
        if parent and dungeons[parent] then return parent end
    end
    return nil
end

-- Dungeons players run as separate wings, which Questie files as one. A wing's id is a string and
-- stands in for the area id everywhere in the dungeon goal. Questie can't tell the wings' quests
-- apart (its spawns only say "inside Blackrock Spire"), so the later wings list theirs, breadcrumbs
-- and follow-ups included; the first wing has every other quest.
QuestData.WINGS = {
    [1583] = {
        { id = "lbrs", name = L["Lower %s"] },
        { id = "ubrs", name = L["Upper %s"], quests = {
            [4734] = true, [4735] = true, [4907] = true,                -- the Rookery's eggs
            [4764] = true, [4765] = true, [4766] = true,                -- Doomrigger's Clasp
            [4768] = true, [4769] = true,                               -- the Darkstone Tablet
            [4974] = true, [5047] = true, [5127] = true, [5160] = true, -- Rend, the Beast, Goraluk, Awbee
            [5102] = true, [6502] = true, [6602] = true, [7761] = true, -- General Drakkisath
            [6569] = true, [8995] = true,                               -- dragonspawn eyes, Lord Valthalak
        } },
    },
}

local function wingOf(id)
    for areaId, wings in pairs(QuestData.WINGS) do
        for _, w in ipairs(wings) do
            if w.id == id then return areaId, w end
        end
    end
end

local function wingOfQuest(wings, questId)
    for _, w in ipairs(wings) do
        if w.quests and w.quests[questId] then return w end
    end
    return wings[1]
end

---The area id of a dungeon, or of the dungeon a wing is part of.
function QuestData.DungeonArea(id)
    return wingOf(id) or id
end

---{ [areaId or wing id] = name }; empty before the data is ready or without a dungeon list.
local dungeonNames -- built once: names don't change within a session
function QuestData.Dungeons()
    if dungeonNames then return dungeonNames end
    local out = {}
    local dungeons = QuestData.ready and dungeonTable()
    for areaId, d in pairs(dungeons or {}) do
        local ok, name = pcall(ZoneDB.GetLocalizedDungeonName, ZoneDB, areaId)
        name = ok and name or (type(d) == "table" and d[1]) or nil
        if type(name) == "string" then
            local wings = QuestData.WINGS[areaId]
            if not wings then out[areaId] = name end
            for _, w in ipairs(wings or {}) do out[w.id] = w.name:format(name) end
        end
    end
    if next(out) then dungeonNames = out end
    return out
end

function QuestData.DungeonEntrances(areaId)
    if not QuestData.ready then return nil end
    local en = {}
    addEntrances(en, QuestData.DungeonArea(areaId))
    return next(en) and en or nil
end

function QuestData.DungeonOfInstance(instanceID)
    if not (QuestData.ready and instanceID) then return nil end
    local map = ZoneDB and ZoneDB.instanceIdToAreaId
    local area = type(map) == "table" and map[instanceID] or nil
    local dungeons = dungeonTable()
    return (type(area) == "number" and dungeons) and dungeonOf(area, dungeons) or nil
end

---nil while the background scan is still running.
function QuestData.DungeonQuests(areaId)
    if not dungeonQuests then return nil end
    local area, wing = wingOf(areaId)
    if not area then return dungeonQuests[areaId] or {} end
    local out = {}
    for _, id in ipairs(dungeonQuests[area] or {}) do
        if wingOfQuest(QuestData.WINGS[area], id) == wing then out[#out + 1] = id end
    end
    return out
end

function QuestData.DungeonQuestsReady()
    return dungeonQuests ~= nil
end

---Quests given in a zone (by an NPC or object standing there); nil while the scan runs.
function QuestData.ZoneQuests(uiMapId)
    if not zoneQuests then return nil end
    return zoneQuests[uiMapId] or {}
end

---{ [uiMapId] = { questIds } } of every zone with quests, or nil while the scan runs.
function QuestData.AllZoneQuests()
    return zoneQuests
end

---A zone quest's level from the index (cheap; the quest's own data needs no reading).
function QuestData.ZoneQuestLevel(questId)
    return zoneLevels and zoneLevels[questId]
end

-- Kinds of quest Questie can tell apart, for leaving them out of the zone goal.
local KIND_CHECKS = { repeatable = "IsRepeatable", group = "IsGroupQuest", dungeon = "IsDungeonQuest",
    raid = "IsRaidQuest", pvp = "IsPvPQuest" }
local kindCache = {}

---What Questie says the quest is: { repeatable, group, dungeon, raid, pvp = true }. Second value: false
---while the client hasn't loaded the quest, when its tag (all but repeatable) can't be read yet.
function QuestData.QuestKinds(questId)
    local kinds = kindCache[questId]
    if kinds then return kinds, true end
    kinds = {}
    if not (QuestData.ready and QuestieDBModule) then return kinds, true end
    for kind, fn in pairs(KIND_CHECKS) do
        local f = QuestieDBModule[fn]
        if type(f) == "function" then
            local ok, v = pcall(f, questId)
            if ok and v then kinds[kind] = true end
        end
    end
    if HaveQuestData and not HaveQuestData(questId) and not (kinds.group or kinds.dungeon or kinds.raid or kinds.pvp) then
        return kinds, false
    end
    kindCache[questId] = kinds
    return kinds, true
end

local requested = {}
---Asks the client to load a quest, once a session; true when it was asked now.
function QuestData.RequestQuest(questId)
    if requested[questId] or not (C_QuestLog and C_QuestLog.RequestLoadQuestByID) then return false end
    requested[questId] = true
    C_QuestLog.RequestLoadQuestByID(questId)
    return true
end

---Questie's check (race, class, chain, reputation, ...; not level), or nil when it has none.
function QuestData.IsDoable(questId)
    if not (QuestData.ready and QuestieDBModule) then return nil end
    local ok, v = pcall(QuestieDBModule.IsDoable, questId)
    if not ok then return nil end
    return v and true or false
end

---The XP a quest would give the player now (Questie's numbers, scaled for the player's level), or
---nil when unknown. Quests in the log read the client's number instead (QuestLog.Rewards).
function QuestData.QuestXP(questId)
    if not (QuestData.ready and QuestXPModule) then return nil end
    local ok, v = pcall(QuestXPModule.GetQuestLogRewardXP, QuestXPModule, questId)
    if ok and type(v) == "number" and v > 0 then return v end
    return nil
end

function QuestData.HasQuestXP()
    return QuestXPModule ~= nil
end

function QuestData.HasDoableCheck()
    return QuestieDBModule ~= nil
end

local function finishIndex(key, dungeons, zones, levels)
    dungeonQuests, zoneQuests, zoneLevels = dungeons, zones, levels
    QuestRunnerDB.questIndex = { key = key, dungeons = dungeons, zones = zones, levels = levels }
    QuestRunnerDB.dungeonQuests = nil -- the cache before the zone index joined it
    ns.Fire("DUNGEONS_READY")
end

QuestData.ZONE_TYPE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3 -- a map's mapType

-- A cave's, a building's or a dungeon's map counts as the zone it is in.
local zoneMapCache = {}
function QuestData.ZoneMap(map)
    local z = zoneMapCache[map]
    if z then return z end
    z = map
    for _ = 1, 5 do
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(z)
        local parent = info and info.parentMapID
        if not (info and info.mapType and info.mapType > QuestData.ZONE_TYPE and parent and parent ~= 0) then break end
        z = parent
    end
    zoneMapCache[map] = z
    return z
end

-- The zones (uiMapIds) a quest giver stands in (or patrols), outside dungeons.
local function giverMaps(get, id)
    local maps = {}
    local sp = convertSpawns(get(id, "spawns"), get == npcGet and npcGet(id, "waypoints") or nil)
    for m in pairs(sp or {}) do maps[QuestData.ZoneMap(m)] = true end
    return maps
end

local function scanQuestIndex()
    if not DB.Quest.GetAllIds then
        dungeonQuests, zoneQuests, zoneLevels = {}, {}, {}
        return
    end
    local dungeons = dungeonTable() or {}
    -- Questie's own version too: its corrections (zoneOrSort) and ZoneDB (dungeons) decide the index.
    local key = cacheKey() .. "|" .. tostring(ns.AddonMeta("Questie", "Version"))
    local saved = QuestRunnerDB and QuestRunnerDB.questIndex
    if saved and saved.key == key and type(saved.dungeons) == "table" and type(saved.zones) == "table"
        and type(saved.levels) == "table" then
        finishIndex(key, saved.dungeons, saved.zones, saved.levels)
        return
    end
    local found, zones, levels = {}, {}, {}
    local npcMaps, objMaps = {}, {}
    local function addGivers(into, givers, cache, get)
        for _, gid in ipairs(givers or {}) do
            if type(gid) == "number" then
                local maps = cache[gid]
                if not maps then maps = giverMaps(get, gid); cache[gid] = maps end
                for m in pairs(maps) do into[m] = true end
            end
        end
    end
    scan(indexFrame, DB.Quest.GetAllIds(), function(id)
        local d = dungeonOf(DB.Quest.Get(id, "zoneOrSort"), dungeons)
        if d then
            found[d] = found[d] or {}
            table.insert(found[d], id)
        end
        local s = DB.Quest.Get(id, "startedBy")
        if not s then return end
        local maps = {}
        addGivers(maps, s[1], npcMaps, npcGet)
        addGivers(maps, s[2], objMaps, objGet)
        if not next(maps) then return end
        local ql = DB.Quest.Get(id, "questLevel")
        if not ql or ql <= 0 then ql = DB.Quest.Get(id, "requiredLevel") or 0 end
        levels[id] = ql
        for m in pairs(maps) do
            zones[m] = zones[m] or {}
            table.insert(zones[m], id)
        end
    end, function() finishIndex(key, found, zones, levels) end, scanFrame)
end

-- Startup ------------------------------------------------------------------------------------

local function fail(status, text)
    QuestData.status, QuestData.problem, QuestData.ready = status, text, false
    ns.Print("|cffff8040" .. text .. "|r")
end

local function questieModule(name)
    local ok, m = pcall(function() return QuestieLoader:ImportModule(name) end)
    return ok and type(m) == "table" and m or nil
end

local function onQuestieReady()
    local zones = questieModule("ZoneDB")
    if not (zones and zones.GetUiMapIdByAreaId and zones.GetDungeonLocation) then
        fail("incompatible", L["this version of Questie works differently from what QuestRunner knows, so no route can be planned. Update QuestRunner, or tell us which Questie version you have."])
        return
    end
    ZoneDB = zones
    local qdb = questieModule("QuestieDB")
    QuestieDBModule = qdb and type(qdb.IsDoable) == "function" and qdb or nil
    local qxp = questieModule("QuestXP")
    QuestXPModule = qxp and type(qxp.GetQuestLogRewardXP) == "function" and type(qxp.db) == "table" and qxp or nil
    local auto = questieModule("AutoQuesting")
    local priv = auto and auto.private
    if priv and type(priv.disallowedNPCs) == "table" then ns.Data.disallowedNPCs = priv.disallowedNPCs end
    if priv and type(priv.disallowedQuests) == "table" and type(priv.disallowedQuests.turnIn) == "table" then
        ns.Data.disallowedQuests = priv.disallowedQuests.turnIn
    else
        ns.Debug("Questie's auto turn-in blocklists were not found; auto turn-in goes without them")
    end
    wipe(uiMapCache)
    resetCaches()
    QuestData.status, QuestData.problem, QuestData.ready = "ready", nil, true
    dungeonQuests, zoneQuests, zoneLevels = nil, nil, nil
    wipe(kindCache)
    scanFlightMasters() -- first: DATA_READY plans at once, and the flight legs need the cached names
    ns.Fire("DATA_READY")
    scanQuestIndex()
end

local function incompatible(why)
    fail("incompatible", why and L["QuestRunner can't read this Questie database version: %s Update Questie and QuestRunner."]:format(tostring(why))
        or L["QuestRunner can't read this Questie database version. Update Questie and QuestRunner."])
end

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
        fail("missing", L["Questie is not loaded, and QuestRunner reads its quest data from Questie. Install or enable Questie (it comes with its QuestieDB database), then /reload."])
        return
    end
    if not modern then
        local ok, msg = false, nil
        if DB.RequireContract then ok, msg = DB.RequireContract(QuestData.LEGACY_CONTRACT) end
        if not ok then return incompatible(msg) end
    end
    Questie.API.RegisterOnReady(ns.Safe(onQuestieReady))
end

function QuestData.Describe()
    local base = ("Questie %s, QuestieDB %s"):format(tostring(ns.AddonMeta("Questie", "Version")),
        tostring(ns.AddonMeta("QuestieDB", "Version")))
    if QuestData.status == "ready" then return base end
    if QuestData.status == "waiting" then return base .. " (waiting for Questie to finish loading)" end
    return QuestData.problem or QuestData.status
end

ns.On("LOGIN", function() QuestData.Start() end)
