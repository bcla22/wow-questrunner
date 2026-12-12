-- Small helpers shared by the UI: time, money and number text, the "what to do next" sentence, how
-- a re-plan changed the route, dashed-line geometry and where a point stands along a walking path.
--
-- Pure Lua like the solver: no game API calls, so tests/test_util.lua can run it outside the client.
-- Callers gather the game state and pass it in.
local _, ns = ...
ns = ns or {}

local Util = {}
ns.Util = Util

local floor, sqrt, max, min = math.floor, math.sqrt, math.max, math.min

---Travel time for lists: "<1 min", "4 min", "1 h 05".
function Util.Duration(sec)
    sec = tonumber(sec) or 0
    if sec < 45 then return "<1 min" end
    local m = floor(sec / 60 + 0.5)
    if m < 60 then return m .. " min" end
    return ("%d h %02d"):format(floor(m / 60), m % 60)
end

---Elapsed time for summaries: "45s", "7m 05s", "1h 02m".
function Util.Clock(sec)
    sec = floor((tonumber(sec) or 0) + 0.5)
    if sec < 60 then return sec .. "s" end
    if sec < 3600 then return ("%dm %02ds"):format(floor(sec / 60), sec % 60) end
    return ("%dh %02dm"):format(floor(sec / 3600), floor(sec / 60) % 60)
end

---Yards for lists: "85 yd", "1.2k yd".
function Util.Yards(d)
    d = tonumber(d) or 0
    if d >= 1000 then return ("%.1fk yd"):format(d / 1000) end
    return ("%d yd"):format(d)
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
    if copper <= 0 then return "0c" end
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 and g == 0 then parts[#parts + 1] = c .. "c" end
    if #parts == 0 then parts[1] = s .. "s" end
    return table.concat(parts, " ")
end

---"3 quests", "1 quest".
function Util.Plural(n, word)
    return ("%d %s%s"):format(n, word, n == 1 and "" or "s")
end

local VERB = { kill = "Kill", item = "Collect", object = "Use", event = "Explore" }

---The one sentence the tracker shows for the next stop.
---@param a table { stop = name, kind = "turnin"|"objective"|"pending"|"pickup"|"entrance", otype?,
---  have?, need?, where? (zone), quests? (count), pickups? (count of quests to pick up there),
---  arrived? (bool), isObject? (bool), viaHearth? (bool), hearthName?, flyingTo?,
---  transit? { kind, from, to }, target? (name the target key aims at) }
---@return string
function Util.ActionText(a)
    local goal
    local p = a.pickups or 0
    if a.kind == "objective" then
        local verb = VERB[a.otype or "kill"] or "Do"
        local prog = (a.need and a.need > 1) and (" %d/%d"):format(a.have or 0, a.need) or ""
        goal = ("%s %s%s"):format(verb, a.name or "?", prog)
        if a.where and not a.arrived then goal = goal .. " in " .. a.where end
    elseif a.kind == "entrance" then
        if a.arrived then return ("Enter %s"):format(a.name or "the dungeon") end
        goal = ("Go to the entrance of %s"):format(a.name or "the dungeon")
    elseif a.kind == "pickup" or (a.quests == 0 and p > 0) then
        if a.arrived then
            if a.isObject then return ("Click %s to pick up %s"):format(a.name or "it", Util.Plural(p, "quest")) end
            return ("Talk to %s to pick up %s"):format(a.name or "the NPC", Util.Plural(p, "quest"))
        end
        goal = ("Pick up %s from %s"):format(Util.Plural(p, "quest"), a.name or "?")
    else
        local n = a.quests or 1
        local also = p > 0 and (" and pick up %d"):format(p) or ""
        if a.arrived then
            if a.isObject then return ("Click %s to turn in %s%s"):format(a.name or "it", Util.Plural(n, "quest"), also) end
            return ("Talk to %s to turn in %s%s"):format(a.name or "the NPC", Util.Plural(n, "quest"), also)
        end
        goal = ("Turn in %s%s at %s"):format(Util.Plural(n, "quest"), also, a.name or "?")
    end
    if a.arrived then return goal end
    if a.flyingTo then return ("Flying to %s, then %s"):format(a.flyingTo, goal:sub(1, 1):lower() .. goal:sub(2)) end
    local t = a.transit
    if t then
        local how
        if t.kind == "flight" then
            how = ("Fly %s to %s"):format(t.from or "?", t.to or "?")
        else
            how = ("Take the %s at %s to %s"):format(t.kind == "zeppelin" and "zeppelin" or "boat", t.from or "?", t.to or "?")
        end
        if a.viaHearth then how = ("Hearth to %s, %s"):format(a.hearthName or "your inn", how:sub(1, 1):lower() .. how:sub(2)) end
        return how
    end
    if a.viaHearth then
        return ("Hearth to %s, then %s"):format(a.hearthName or "your inn", goal:sub(1, 1):lower() .. goal:sub(2))
    end
    return goal
end

---How a new route differs from the previous one, by stop keys in visiting order.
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

---Where a point stands along a path (a list of {x, y} points): how far it is from the path, the
---segment it is nearest (the index of that segment's first point), the nearest spot on it, and how
---long the path is from that spot to its end. nil for a path of fewer than two points.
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

---The first point of a path still ahead of someone at (px, py): after the stretch they are nearest,
---skipping any bend they are already past, i.e. beyond it both along the way into it and along
---the way out (a corner they cut). nil for a path of fewer than two points.
---idx: PathProgress's segment index, when the caller has it already.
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

---The part of a segment inside a circle of radius r round (0, 0), or inside the square from -r to
---r when `square` (the minimap's view). nil when none of it is.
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

---Picks evenly spread items, at most n of them (spawn dots on the map).
function Util.Thin(list, n)
    if #list <= n then return list end
    local out = {}
    local step = #list / n
    for i = 1, n do out[i] = list[floor((i - 1) * step) + 1] end
    return out
end

return Util
