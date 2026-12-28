-- Pure Lua like the solver: no game API calls, so tests/test_util.lua can run it outside the client.
local _, ns = ...

local Util = {}
ns.Util = Util

local L = ns.L

local floor, sqrt, max, min = math.floor, math.sqrt, math.max, math.min

---A shallow copy.
function Util.Copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

---The first index of a value in a list (nil counts as empty), or nil.
function Util.IndexOf(list, value)
    for i, v in ipairs(list or {}) do if v == value then return i end end
    return nil
end

---Travel time for lists: "<1 min", "4 min", "1 h 05".
function Util.Duration(sec)
    sec = tonumber(sec) or 0
    if sec < 45 then return L["<1 min"] end
    local m = floor(sec / 60 + 0.5)
    if m < 60 then return L["%d min"]:format(m) end
    return L["%d h %02d"]:format(floor(m / 60), m % 60)
end

---Elapsed time for summaries: "45s", "7m 05s", "1h 02m".
function Util.Clock(sec)
    sec = floor((tonumber(sec) or 0) + 0.5)
    if sec < 60 then return L["%ds"]:format(sec) end
    if sec < 3600 then return L["%dm %02ds"]:format(floor(sec / 60), sec % 60) end
    return L["%dh %02dm"]:format(floor(sec / 3600), floor(sec / 60) % 60)
end

---Yards for lists: "85 yd", "1.2k yd".
function Util.Yards(d)
    d = tonumber(d) or 0
    if d >= 1000 then return L["%.1fk yd"]:format(d / 1000) end
    return L["%d yd"]:format(d)
end

---12345 -> "12,345".
function Util.Number(n)
    n = floor((tonumber(n) or 0) + 0.5)
    local s = tostring(math.abs(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return (n < 0 and "-" or "") .. out
end

---Copper as plain text: "1g 20s", "35s 4c", "0c".
function Util.Money(copper)
    copper = floor(tonumber(copper) or 0)
    if copper <= 0 then return L["%dc"]:format(0) end
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = L["%dg"]:format(g) end
    if s > 0 then parts[#parts + 1] = L["%ds [silver]"]:format(s) end
    if c > 0 and g == 0 then parts[#parts + 1] = L["%dc"]:format(c) end
    if #parts == 0 then parts[1] = L["%ds [silver]"]:format(s) end
    return table.concat(parts, " ")
end

-- One form for 1 and one for any other number: a language with more plural forms than English
-- picks the wording that reads best for both.
local PLURALS = {
    quest = { L["%d quest"], L["%d quests"] },
    stop = { L["%d stop"], L["%d stops"] },
    objective = { L["%d objective"], L["%d objectives"] },
    spawn = { L["%d spawn"], L["%d spawns"] },
    ["ready quest"] = { L["%d ready quest"], L["%d ready quests"] },
    ["open quest"] = { L["%d open quest"], L["%d open quests"] },
}

---"3 quests", "1 quest".
function Util.Plural(n, word)
    local forms = assert(PLURALS[word], word)
    return forms[n == 1 and 1 or 2]:format(n)
end

local VERB = { item = L["Collect %s"], object = L["Use %s"], event = L["Explore %s"] }
-- These need the NPC's name: the quest log's text is often a phrase already ("Murloc slain").
local NPC_VERB = { kill = L["Kill %s"], talk = L["Talk to %s"] }

-- For the middle of a sentence ("Flying to X, then turn in ..."). ASCII only: other scripts pass through.
function Util.LowerFirst(text)
    return (text:gsub("^%u", string.lower))
end

---Progress as text to put after a name: " 3/8", or "" for a single step or none.
---@param p table? { have, need }
function Util.ProgressText(p)
    if not (p and p.need and p.need > 1) then return "" end
    return (" %d/%d"):format(p.have or 0, p.need)
end

local RIDE = { flight = L["Fly %s to %s"], boat = L["Take the boat at %s to %s"],
    zeppelin = L["Take the zeppelin at %s to %s"], tram = L["Take the tram at %s to %s"],
    portal = L["Take the portal at %s to %s"] }

---"Fly A to B" and the like, for a ride of one kind ("flight", "boat", "zeppelin", "tram" or "portal").
function Util.RideText(kind, from, to)
    return RIDE[kind]:format(from or "?", to or "?")
end

---@param a table { stop = name, kind = "turnin"|"objective"|"pending"|"pickup"|"entrance", otype? (without a verb
---  for it, the name stands alone), npcName? (the one NPC an objective is about),
---  have?, need?, where? (zone), quests? (count), pickups? (count of quests to pick up there),
---  arrived? (bool), isObject? (bool), viaHearth? (bool), hearthName?, flyingTo?,
---  ridingTo? (the tram station ahead, while in the tram),
---  transit? { kind, from, to }, target? (name the target key aims at) }
---@return string
function Util.ActionText(a)
    local goal
    local bare = false -- starts with a name, which keeps its capital
    local p = a.pickups or 0
    if a.kind == "objective" then
        local verb, name = VERB[a.otype], a.name
        if a.npcName and NPC_VERB[a.otype] then verb, name = NPC_VERB[a.otype], a.npcName end
        bare = not verb
        goal = (verb or "%s"):format((name or "?") .. Util.ProgressText(a))
        if a.where and not a.arrived then goal = L["%s in %s"]:format(goal, a.where) end
    elseif a.kind == "entrance" then
        if a.arrived then return L["Enter %s"]:format(a.name or L["the dungeon"]) end
        goal = L["Go to the entrance of %s"]:format(a.name or L["the dungeon"])
    elseif a.kind == "pickup" then
        if a.arrived then
            if a.isObject then return L["Click %s to pick up %s"]:format(a.name or L["it"], Util.Plural(p, "quest")) end
            return L["Talk to %s to pick up %s"]:format(a.name or L["the NPC"], Util.Plural(p, "quest"))
        end
        goal = L["Pick up %s from %s"]:format(Util.Plural(p, "quest"), a.name or "?")
    else
        local n = a.quests or 1
        local quests = Util.Plural(n, "quest")
        if p > 0 then quests = L["%s and pick up %d"]:format(quests, p) end
        if a.arrived then
            if a.isObject then return L["Click %s to turn in %s"]:format(a.name or L["it"], quests) end
            return L["Talk to %s to turn in %s"]:format(a.name or L["the NPC"], quests)
        end
        goal = L["Turn in %s at %s"]:format(quests, a.name or "?")
    end
    if a.arrived then return goal end
    local after = bare and goal or Util.LowerFirst(goal)
    if a.flyingTo then return L["Flying to %s, then %s"]:format(a.flyingTo, after) end
    if a.ridingTo then return L["Ride the tram to %s"]:format(a.ridingTo) end
    local t = a.transit
    if t then
        local how = Util.RideText(t.kind, t.from, t.to)
        if a.viaHearth then how = L["Hearth to %s, %s"]:format(a.hearthName or L["your inn"], Util.LowerFirst(how)) end
        return how
    end
    if a.viaHearth then
        return L["Hearth to %s, then %s"]:format(a.hearthName or L["your inn"], after)
    end
    return goal
end

---@return table { added = n, removed = n, nextChanged = bool, reordered = bool, significant = bool }
function Util.RouteChange(prevKeys, newKeys)
    local inNew, inPrev = {}, {}
    for i, k in ipairs(newKeys) do inNew[k] = i end
    for i, k in ipairs(prevKeys) do inPrev[k] = i end
    local added, removed = 0, 0
    for _, k in ipairs(newKeys) do if not inPrev[k] then added = added + 1 end end
    for _, k in ipairs(prevKeys) do if not inNew[k] then removed = removed + 1 end end
    -- Order of the stops both routes share.
    local a, b = {}, {}
    for _, k in ipairs(prevKeys) do if inNew[k] then a[#a + 1] = k end end
    for _, k in ipairs(newKeys) do if inPrev[k] then b[#b + 1] = k end end
    local reordered = false
    for i = 1, #a do if a[i] ~= b[i] then reordered = true; break end end
    -- The next stop changed when the old next stop is still there but no longer first.
    local nextChanged = false
    local oldNext = a[1]
    if oldNext and newKeys[1] ~= oldNext then nextChanged = true end
    if not oldNext and #newKeys > 0 and #prevKeys > 0 and added > 0 then nextChanged = true end
    return {
        added = added, removed = removed, nextChanged = nextChanged, reordered = reordered,
        significant = added > 0 or reordered or nextChanged,
    }
end

---Splits a line into dashes. Lengths are in the same unit as the coordinates.
---@return table[] { x1, y1, x2, y2 } pieces, at most maxDashes (dashes get longer to fit)
function Util.Dashes(x1, y1, x2, y2, dash, gap, maxDashes)
    local dx, dy = x2 - x1, y2 - y1
    local len = sqrt(dx * dx + dy * dy)
    local out = {}
    if len <= 0 then return out end
    dash, gap, maxDashes = max(dash or 6, 0.5), max(gap or 4, 0), maxDashes or 60
    local period = dash + gap
    if len / period > maxDashes then
        local scale = (len / maxDashes) / period
        dash, period = dash * scale, period * scale
    end
    local ux, uy = dx / len, dy / len
    local t = 0
    while t < len do
        local e = min(t + dash, len)
        out[#out + 1] = { x1 + ux * t, y1 + uy * t, x1 + ux * e, y1 + uy * e }
        t = t + period
    end
    return out
end

---Distance from the path, nearest segment's first index, the nearest spot and the path length left
---from there. nil for a path of fewer than two points.
---@return number? off, integer? index, number? sx, number? sy, number? remaining
function Util.PathProgress(points, px, py)
    local n = points and #points or 0
    if n < 2 then return nil end
    local bestD, bestI, bestX, bestY = math.huge, 1, points[1].x, points[1].y
    for i = 1, n - 1 do
        local a, b = points[i], points[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local len2 = dx * dx + dy * dy
        local t = 0
        if len2 > 0 then t = max(0, min(1, ((px - a.x) * dx + (py - a.y) * dy) / len2)) end
        local sx, sy = a.x + dx * t, a.y + dy * t
        local ex, ey = px - sx, py - sy
        local d = ex * ex + ey * ey
        if d < bestD then bestD, bestI, bestX, bestY = d, i, sx, sy end
    end
    local nx, ny = points[bestI + 1].x - bestX, points[bestI + 1].y - bestY
    local remaining = sqrt(nx * nx + ny * ny)
    for i = bestI + 1, n - 1 do
        local a, b = points[i], points[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        remaining = remaining + sqrt(dx * dx + dy * dy)
    end
    return sqrt(bestD), bestI, bestX, bestY, remaining
end

---The first path point still ahead of (px, py), skipping a bend you cut past.
---idx: PathProgress's segment index, if the caller already has it.
---@return integer? index
function Util.PathAhead(points, px, py, idx)
    if not idx then idx = select(2, Util.PathProgress(points, px, py)) end
    if not idx then return nil end
    local k = idx + 1
    while k < #points do
        local a, b, c = points[k - 1], points[k], points[k + 1]
        local ex, ey = px - b.x, py - b.y
        local into = ex * (b.x - a.x) + ey * (b.y - a.y)
        local out = ex * (c.x - b.x) + ey * (c.y - b.y)
        if into <= 0 or out <= 0 then break end
        k = k + 1
    end
    return k
end

-- Whether points[first..last] all lie within slack of the segment from (ax, ay) to (bx, by).
local function nearLine(points, first, last, ax, ay, bx, by, slack)
    local dx, dy = bx - ax, by - ay
    local len2 = dx * dx + dy * dy
    for i = first, last do
        local p = points[i]
        local t = 0
        if len2 > 0 then t = max(0, min(1, ((p.x - ax) * dx + (p.y - ay) * dy) / len2)) end
        local ex, ey = p.x - ax - dx * t, p.y - ay - dy * t
        if ex * ex + ey * ey > slack * slack then return false end
    end
    return true
end

local AIM_STEP = 2 -- yd between the spots PathAim tries

---Where to head along a path: the farthest spot, up to `reach` yards on, that a straight line gets
---to while staying within `slack` of the path, so small kinks don't turn you and real corners do.
---Never nearer than `least` yards on. A path that is straight to its end gives the end, however far.
---idx, sx, sy: PathProgress's nearest segment and spot. Lines are measured from that spot rather
---than from the player, so walking beside a straight path still looks ahead along it.
---@return number x, number y, boolean atEnd
function Util.PathAim(points, idx, sx, sy, reach, slack, least)
    local n = #points
    local goal = points[n]
    if nearLine(points, idx + 1, n - 1, sx, sy, goal.x, goal.y, slack) then return goal.x, goal.y, true end
    local bestX, bestY
    local x, y, k, gone, nextTry = sx, sy, idx + 1, 0, least
    while k <= n do
        local p = points[k]
        local dx, dy = p.x - x, p.y - y
        local len = sqrt(dx * dx + dy * dy)
        while nextTry <= gone + len and nextTry <= reach do
            local t = len > 0 and (nextTry - gone) / len or 0
            local tx, ty = x + dx * t, y + dy * t
            if not bestX or nearLine(points, idx + 1, k - 1, sx, sy, tx, ty, slack) then bestX, bestY = tx, ty end
            nextTry = nextTry + AIM_STEP
        end
        if nextTry > reach then break end
        x, y, k, gone = p.x, p.y, k + 1, gone + len
    end
    if not bestX then return goal.x, goal.y, true end
    return bestX, bestY, false
end

---An angle (radians) turned from `from` toward `to` the short way round, over dt seconds.
---rate: how fast it closes in; about 3 / rate seconds for 95% of the turn.
function Util.EaseAngle(from, to, dt, rate)
    local diff = (to - from + math.pi) % (2 * math.pi) - math.pi
    return from + diff * (1 - math.exp(-dt * rate))
end

-- One edge of the Liang-Barsky clip: narrows [t0, t1], or nil when the segment misses.
local function clipEdge(p, q, t0, t1)
    if p == 0 then
        if q < 0 then return nil end
        return t0, t1
    end
    local t = q / p
    if p < 0 then
        if t > t1 then return nil end
        if t > t0 then t0 = t end
    else
        if t < t0 then return nil end
        if t < t1 then t1 = t end
    end
    return t0, t1
end

---The part of a segment inside radius r of (0, 0), or inside the -r..r square when `square`.
---@return number? x1, number? y1, number? x2, number? y2
function Util.ClipSegment(x1, y1, x2, y2, r, square)
    local dx, dy = x2 - x1, y2 - y1
    local t0, t1 = 0, 1
    if square then
        t0, t1 = clipEdge(-dx, x1 + r, t0, t1)
        if t0 then t0, t1 = clipEdge(dx, r - x1, t0, t1) end
        if t0 then t0, t1 = clipEdge(-dy, y1 + r, t0, t1) end
        if t0 then t0, t1 = clipEdge(dy, r - y1, t0, t1) end
        if not t0 then return nil end
    else
        local a = dx * dx + dy * dy
        local c = x1 * x1 + y1 * y1 - r * r
        if a == 0 then
            if c > 0 then return nil end
            return x1, y1, x2, y2
        end
        local b = 2 * (x1 * dx + y1 * dy)
        local disc = b * b - 4 * a * c
        if disc < 0 then return nil end
        local s = sqrt(disc)
        t0 = max(t0, (-b - s) / (2 * a))
        t1 = min(t1, (-b + s) / (2 * a))
    end
    if t0 > t1 then return nil end
    return x1 + dx * t0, y1 + dy * t0, x1 + dx * t1, y1 + dy * t1
end

local FULLWIDTH_COLON = "\239\188\154" -- "：" (U+FF1A), used by zhCN and zhTW
local FULLWIDTH_SLASH = "\239\188\143" -- "／" (U+FF0F)

local function plainSeparators(text)
    return (text:gsub(FULLWIDTH_COLON, ":"):gsub(FULLWIDTH_SLASH, "/"))
end

-- The game's text differs by client language, so these read only digits, separators and the GUID
-- layout, never words.
function Util.NpcIdFromGUID(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
    return nil
end

function Util.ObjectiveCounts(text)
    if type(text) ~= "string" then return nil end
    local have, need = plainSeparators(text):match("(%d+)%s*/%s*(%d+)")
    return tonumber(have), tonumber(need)
end

---"Gnoll Paw" from "Gnoll Paw: 3/8" (or "3/8 Gnoll Paw").
function Util.ObjectiveName(text)
    if type(text) ~= "string" or text == "" then return text or "?" end
    local s = plainSeparators(text)
    local name, n = s:gsub("%s*%d+%s*/%s*%d+%s*$", "")
    if n > 0 then
        name = name:gsub("%s*:%s*$", "")
    else
        name, n = s:gsub("^%s*%d+%s*/%s*%d+%s*", "")
        if n > 0 then name = name:gsub("^:%s*", "") end
    end
    if n == 0 or name == "" then return text end
    return name
end

---Entries of `list` ({ name, nickname|nil, aliases|nil }) whose name or nickname contains `text`,
---ignoring case, sorted by name. An exact name wins alone, then the entries with that exact nickname
---or alias (aliases are lower case and never matched in part, as "st" is in many names).
function Util.FindByName(list, text)
    local want = text:lower()
    local found, exact = {}, {}
    for _, e in ipairs(list) do
        local n, nick = e.name:lower(), e.nickname and e.nickname:lower()
        if n == want then return { e } end
        if nick == want or Util.IndexOf(e.aliases, want) then exact[#exact + 1] = e end
        if n:find(want, 1, true) or (nick and nick:find(want, 1, true)) then found[#found + 1] = e end
    end
    if #exact > 0 then found = exact end
    table.sort(found, function(a, b) return a.name < b.name end)
    return found
end

-- The level a mob turns grey at, and the levels below the player that take its XP to nothing
-- (the Classic tables, which Forever's content follows).
local function greyLevel(pl)
    if pl <= 5 then return 0 end
    if pl <= 39 then return pl - floor(pl / 10) - 5 end
    if pl <= 59 then return pl - floor(pl / 5) - 1 end
    return pl - 9
end

local ZERO_DIFF = { { 7, 5 }, { 9, 6 }, { 11, 7 }, { 15, 8 }, { 19, 9 }, { 29, 11 }, { 39, 12 }, { 44, 13 },
    { 49, 14 }, { 54, 15 }, { 59, 16 } }

---XP for killing a normal mob of mobLevel at playerLevel, rested XP aside.
function Util.MobXP(mobLevel, playerLevel)
    local pl, ml = playerLevel, mobLevel
    local base = pl * 5 + 45
    if ml >= pl then return floor(base * (1 + 0.05 * min(ml - pl, 4))) end
    if ml <= greyLevel(pl) then return 0 end
    local zd = 17
    for _, row in ipairs(ZERO_DIFF) do
        if pl <= row[1] then zd = row[2]; break end
    end
    return max(0, floor(base * (1 - (pl - ml) / zd)))
end

function Util.Thin(list, n)
    if #list <= n then return list end
    local out = {}
    local step = #list / n
    for i = 1, n do out[i] = list[floor((i - 1) * step) + 1] end
    return out
end

return Util
