-- One stop per quest finisher (quests can share it), with a candidate position per spawn. Places
-- are cached for the session and shared between routes, so nothing may change them.
local _, ns = ...
local L = ns.L

local Stops = {}
ns.Stops = Stops

-- "npc and object ids|continent|crossContinent|includeDungeons" -> place, or { code = why not }.
local placeCache = {}

local function friendly(fac, mine)
    return (not fac) or fac == "AH" or fac == mine
end

---Whether an NPC of this faction code ("A", "H", "AH" or nil) deals with the player.
function Stops.Friendly(fac) return friendly(fac, ns.PlayerFactionCode()) end

local function addCandidates(out, points, kind, id, name, dungeon)
    local HBD = ns.HBD
    for map, coords in pairs(points or {}) do
        for i = 1, #coords - 1, 2 do
            local mx, my = coords[i] / 100, coords[i + 1] / 100
            local x, y, inst = HBD:GetWorldCoordinatesFromZone(mx, my, map)
            if x then
                out[#out + 1] = { x = x, y = y, inst = inst, map = map, mx = mx, my = my,
                    kind = kind, id = id, name = name, dungeon = dungeon or nil }
            end
        end
    end
end

---A merge key and candidate points for some NPCs or objects, friendly NPCs preferred.
---@return table? place { key, name, isObject, cands }, string? code why there's none (both nil = none known)
function Stops.Entities(npcIds, objectIds, playerInst)
    local Data = ns.Data
    local S = ns.Settings
    local mine = ns.PlayerFactionCode()
    local ents = {}
    for _, id in ipairs(npcIds or {}) do
        local e = Data.npcs[id]
        if e then ents[#ents + 1] = { kind = "npc", id = id, e = e } end
    end
    for _, id in ipairs(objectIds or {}) do
        local e = Data.objects[id]
        if e then ents[#ents + 1] = { kind = "object", id = id, e = e } end
    end
    local friendlyEnts = {}
    for _, x in ipairs(ents) do
        if x.kind == "object" or friendly(x.e[2], mine) then friendlyEnts[#friendlyEnts + 1] = x end
    end
    if #friendlyEnts > 0 then ents = friendlyEnts end
    if #ents == 0 then return nil, nil end

    local ids = {}
    for i, x in ipairs(ents) do ids[i] = x.kind:sub(1, 1) .. x.id end
    table.sort(ids)
    local key = table.concat(ids, "+")
    local includeDungeons = S:Get("includeDungeons")
    local cacheKey = ("%s|%s|%s|%s"):format(key, tostring(playerInst), tostring(S:Get("crossContinent")),
        tostring(includeDungeons))
    local cached = placeCache[cacheKey]
    if cached then return cached.cands and cached or nil, cached.code end
    local cands, code = {}, nil
    local hasEntrance = false
    for _, x in ipairs(ents) do
        addCandidates(cands, x.e[3], x.kind, x.id, x.e[1], false)
        if x.e[4] then hasEntrance = true end
        if includeDungeons then addCandidates(cands, x.e[4], x.kind, x.id, x.e[1], true) end
    end
    if #cands > 0 then
        cands = Stops.SameContinent(cands, playerInst)
        if #cands == 0 then code = "continent" end
    end
    local f
    if #cands == 0 then
        code = code or ((hasEntrance and not includeDungeons) and "dungeon" or "nolocation")
        f = { code = code }
    else
        f = { key = key, name = ents[1].e[1], isObject = ents[1].kind == "object", cands = cands }
    end
    placeCache[cacheKey] = f
    return f.cands and f or nil, f.code
end

-- What the player is told for each code Stops.Entities gives.
Stops.REASON_TEXT = {
    continent = L["on another continent"],
    dungeon = L["inside a dungeon"],
    nolocation = L["no known location"],
}

---@return table? finisher, string? code (as Stops.Entities; both nil = not in data)
function Stops.Finisher(q, playerInst)
    local d = ns.Data.quests and ns.Data.quests[q.questID]
    if not d then return nil, nil end
    return Stops.Entities(d[1], d[2], playerInst)
end

function Stops.SameContinent(cands, playerInst)
    if ns.Settings:Get("crossContinent") or not playerInst then return cands end
    local same = {}
    for _, c in ipairs(cands) do if c.inst == playerInst then same[#same + 1] = c end end
    return same
end

---The candidates in one zone (a uiMapId; nil: all of them).
function Stops.InZone(cands, zone)
    if not zone then return cands end
    local inside = {}
    for _, c in ipairs(cands) do if ns.QuestData.ZoneMap(c.map) == zone then inside[#inside + 1] = c end end
    return inside
end

function Stops.Candidates(points, kind, id, name)
    local out = {}
    addCandidates(out, points, kind, id, name, false)
    return out
end

---@param ready table[] from QuestLog.GetReady
---@param playerInst number? continent the player is on
---@return table[] stops, table[] unknown (quests without data), table[] skipped ({quest, reason, code})
function Stops.Build(ready, playerInst)
    local byKey, stops, unknown, skipped = {}, {}, {}, {}
    for _, q in ipairs(ready) do
        local f, code = Stops.Finisher(q, playerInst)
        if f then
            local stop = byKey[f.key]
            if not stop then
                stop = { kind = "turnin", key = f.key, fkey = f.key, name = f.name, isObject = f.isObject, quests = {}, cands = f.cands }
                byKey[f.key] = stop
                stops[#stops + 1] = stop
            end
            stop.quests[#stop.quests + 1] = q
        elseif code then
            skipped[#skipped + 1] = { quest = q, reason = Stops.REASON_TEXT[code], code = code }
        else
            unknown[#unknown + 1] = q
        end
    end
    return stops, unknown, skipped
end

---Adds a quest to pick up at a place (Stops.Entities) to its stop, which is made on first use.
---@param stops table[] the stops made so far, also by place key in byKey
---@param prefix string tells the stop's key apart from other kinds of stop there
function Stops.AddPickup(stops, byKey, prefix, place, cands, questID, title)
    local stop = byKey[place.key]
    if not stop then
        stop = { kind = "pickup", key = prefix .. place.key, fkey = place.key, name = place.name,
            isObject = place.isObject, quests = {}, pickups = {}, cands = cands }
        byKey[place.key] = stop
        stops[#stops + 1] = stop
    end
    stop.pickups[#stop.pickups + 1] = { questID = questID, title = title, pickup = true }
    return stop
end

-- Quest data read again (Questie reloaded it): places may have moved.
ns.On("DATA_READY", function() wipe(placeCache) end)
