-- Small helpers shared by the UI: time, money and number text, the "what to do next" sentence, how
-- a re-plan changed the route, and dashed-line geometry.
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
---@param a table { stop = name, kind = "turnin"|"objective"|"pending", otype?, have?, need?,
---  where? (zone), quests? (count), arrived? (bool), isObject? (bool), viaHearth? (bool),
---  hearthName?, flyingTo?, transit? { kind, from, to }, target? (name the target key aims at) }
---@return string
function Util.ActionText(a)
    local goal
    if a.kind == "objective" then
        local verb = VERB[a.otype or "kill"] or "Do"
        local prog = (a.need and a.need > 1) and (" %d/%d"):format(a.have or 0, a.need) or ""
        goal = ("%s %s%s"):format(verb, a.name or "?", prog)
        if a.where and not a.arrived then goal = goal .. " in " .. a.where end
    else
        local n = a.quests or 1
        if a.arrived then
            if a.isObject then return ("Click %s to turn in %s"):format(a.name or "it", Util.Plural(n, "quest")) end
            return ("Talk to %s to turn in %s"):format(a.name or "the NPC", Util.Plural(n, "quest"))
        end
        goal = ("Turn in %s at %s"):format(Util.Plural(n, "quest"), a.name or "?")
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

---Picks evenly spread items, at most n of them (spawn dots on the map).
function Util.Thin(list, n)
    if #list <= n then return list end
    local out = {}
    local step = #list / n
    for i = 1, n do out[i] = list[floor((i - 1) * step) + 1] end
    return out
end

return Util
