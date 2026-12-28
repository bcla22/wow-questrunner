-- Tests for Core/Util.lua (pure Lua). Run with: python3 tools/run_tests.py
local Util = ...
local failures, checks = 0, 0

local function eq(got, want, msg)
    checks = checks + 1
    if got ~= want then
        failures = failures + 1
        print(("FAIL: %s: got %q, want %q"):format(msg, tostring(got), tostring(want)))
    end
end

eq(Util.Duration(10), "<1 min", "short duration")
eq(Util.Duration(100), "2 min", "minutes round")
eq(Util.Duration(3600 + 5 * 60), "1 h 05", "hours")
eq(Util.Clock(45), "45s", "clock seconds")
eq(Util.Clock(425), "7m 05s", "clock minutes")
eq(Util.Clock(3720), "1h 02m", "clock hours")
eq(Util.Yards(85.4), "85 yd", "yards")
eq(Util.Yards(1234), "1.2k yd", "kiloyards")
eq(Util.Number(12345), "12,345", "thousands")
eq(Util.Number(999), "999", "no separator")
eq(Util.Number(1000000), "1,000,000", "millions")
eq(Util.Number(-4500), "-4,500", "negative")
eq(Util.Money(0), "0c", "no money")
eq(Util.Money(35), "35c", "copper")
eq(Util.Money(1200), "12s", "silver")
eq(Util.Money(10004), "1g", "gold drops copper")
eq(Util.Money(12345), "1g 23s", "gold and silver")
eq(Util.Money(504), "5s 4c", "silver and copper")
eq(Util.Plural(1, "quest"), "1 quest", "singular")
eq(Util.Plural(3, "stop"), "3 stops", "plural")

eq(Util.ProgressText({ have = 3, need = 8 }), " 3/8", "progress")
eq(Util.ProgressText({ have = 0, need = 1 }), "", "a single step shows no count")
eq(Util.ProgressText(nil), "", "no progress known")

local A = Util.ActionText
eq(A({ kind = "turnin", name = "Marshal Dughan", quests = 2 }), "Turn in 2 quests at Marshal Dughan", "turn-in")
eq(A({ kind = "turnin", name = "Marshal Dughan", quests = 1, arrived = true }), "Talk to Marshal Dughan to turn in 1 quest", "arrived at NPC")
eq(A({ kind = "turnin", name = "Wanted Poster", quests = 1, arrived = true, isObject = true }), "Click Wanted Poster to turn in 1 quest", "arrived at object")
eq(A({ kind = "objective", otype = "kill", name = "Murloc slain", npcName = "Murloc", have = 4, need = 10, where = "Elwynn Forest" }),
    "Kill Murloc 4/10 in Elwynn Forest", "objective")
eq(A({ kind = "objective", otype = "item", name = "Gnoll Paw", have = 1, need = 8, where = "Elwynn Forest", arrived = true }),
    "Collect Gnoll Paw 1/8", "objective in the area")
eq(A({ kind = "objective", otype = "event", name = "Find the camp", need = 1 }), "Explore Find the camp", "explore")
eq(A({ kind = "objective", otype = "talk", name = "Hear the tale", npcName = "Old Sage", need = 1, where = "Westfall" }), "Talk to Old Sage in Westfall", "talk")
eq(A({ kind = "objective", otype = "other", name = "Town Bank", need = 1, where = "Westfall" }), "Town Bank in Westfall", "no verb")
eq(A({ kind = "objective", otype = "kill", name = "Lizards slain", have = 1, need = 4 }), "Lizards slain 1/4", "a kill without one mob's name")
eq(A({ kind = "objective", name = "Town Bank", need = 1, flyingTo = "Lakeshire" }),
    "Flying to Lakeshire, then Town Bank", "a name keeps its capital")
eq(A({ kind = "turnin", name = "Guard", quests = 1, transit = { kind = "flight", from = "Stormwind", to = "Lakeshire" } }),
    "Fly Stormwind to Lakeshire", "flight")
eq(A({ kind = "turnin", name = "Guard", quests = 1, transit = { kind = "zeppelin", from = "Orgrimmar", to = "Grom'gol" } }),
    "Take the zeppelin at Orgrimmar to Grom'gol", "zeppelin")
eq(A({ kind = "turnin", name = "Guard", quests = 1, ridingTo = "Stormwind", transit = { kind = "tram", from = "Ironforge", to = "Stormwind" } }),
    "Ride the tram to Stormwind", "in the tram")
eq(A({ kind = "turnin", name = "Guard", quests = 1, viaHearth = true, hearthName = "Goldshire" }),
    "Hearth to Goldshire, then turn in 1 quest at Guard", "hearth")
eq(A({ kind = "turnin", name = "Guard", quests = 1, viaHearth = true, hearthName = "Goldshire",
    transit = { kind = "flight", from = "Stormwind", to = "Lakeshire" } }),
    "Hearth to Goldshire, fly Stormwind to Lakeshire", "hearth then flight")
eq(A({ kind = "turnin", name = "Guard", quests = 1, flyingTo = "Lakeshire" }),
    "Flying to Lakeshire, then turn in 1 quest at Guard", "in flight")

eq(A({ kind = "pickup", name = "Gryan", quests = 0, pickups = 2 }), "Pick up 2 quests from Gryan", "pickup")
eq(A({ kind = "pickup", name = "Gryan", quests = 0, pickups = 1, arrived = true }), "Talk to Gryan to pick up 1 quest", "arrived at a quest giver")
eq(A({ kind = "pickup", name = "Wanted Poster", quests = 0, pickups = 1, arrived = true, isObject = true }),
    "Click Wanted Poster to pick up 1 quest", "arrived at a quest-giving object")
eq(A({ kind = "turnin", name = "Gryan", quests = 1, pickups = 1 }), "Turn in 1 quest and pick up 1 at Gryan", "turn in and pick up")
eq(A({ kind = "turnin", name = "Gryan", quests = 2, pickups = 1, arrived = true }),
    "Talk to Gryan to turn in 2 quests and pick up 1", "arrived to turn in and pick up")
eq(A({ kind = "entrance", name = "The Deadmines", quests = 0 }), "Go to the entrance of The Deadmines", "entrance")
eq(A({ kind = "entrance", name = "The Deadmines", quests = 0, arrived = true }), "Enter The Deadmines", "at the entrance")
eq(A({ kind = "entrance", name = "The Deadmines", quests = 0, viaHearth = true, hearthName = "Sentinel Hill" }),
    "Hearth to Sentinel Hill, then go to the entrance of The Deadmines", "hearth to the entrance")
local C = Util.RouteChange
local ch = C({ "a", "b", "c" }, { "b", "c" })
eq(ch.significant, false, "finishing the first stop is not a change")
ch = C({ "a", "b", "c" }, { "a", "c", "b" })
eq(ch.reordered, true, "reorder detected")
eq(ch.nextChanged, false, "same next stop")
ch = C({ "a", "b" }, { "b", "a" })
eq(ch.nextChanged, true, "next stop changed")
ch = C({ "a", "b" }, { "a", "x", "b" })
eq(ch.added, 1, "added stop counted")
eq(ch.significant, true, "added stop is significant")
ch = C({ "a" }, { "x" })
eq(ch.nextChanged, true, "all-new route changes the next stop")

local d = Util.Dashes(0, 0, 100, 0, 6, 4, 60)
eq(#d, 10, "dash count")
eq(d[1][3], 6, "first dash length")
eq(d[10][3], 96, "last dash end")
d = Util.Dashes(0, 0, 10000, 0, 6, 4, 50)
eq(#d, 50, "dashes are capped")
eq(#Util.Dashes(5, 5, 5, 5, 6, 4, 60), 0, "zero-length line")
d = Util.Dashes(0, 0, 3, 4, 2, 1, 60) -- length 5
eq(#d, 2, "short diagonal")
eq(d[2][3] <= 3 and d[2][4] <= 4, true, "dash clipped at the end")

local list = {}
for i = 1, 100 do list[i] = i end
local towns = { { name = "Westfall" }, { name = "Duskwood" }, { name = "West" }, { name = "Wetlands" } }
eq(#Util.FindByName(towns, "west"), 1, "an exact name match alone")
local wfound = Util.FindByName(towns, "W")
eq(#wfound, 4, "every name containing the text, any case")
eq(wfound[1].name, "Duskwood", "sorted by name")
eq(#Util.FindByName(towns, "ridge"), 0, "nothing matches")
local halls = { { name = "Stone Hall", aliases = { "dh" } }, { name = "Old Shrine", nickname = "Lost Keep", aliases = { "st" } },
    { name = "Deep Hall", aliases = { "dh" } } }
local hfound = Util.FindByName(halls, "ST")
eq(#hfound == 1 and hfound[1].name, "Old Shrine", "an exact alias beats part of a name")
hfound = Util.FindByName(halls, "lost")
eq(#hfound == 1 and hfound[1].name, "Old Shrine", "part of a nickname")
hfound = Util.FindByName(halls, "dh")
eq(#hfound == 2 and hfound[1].name, "Deep Hall", "a shared alias finds each, sorted by name")
eq(#Util.FindByName(halls, "d"), 2, "aliases aren't matched in part")
local t = Util.Thin(list, 10)
eq(#t, 10, "thin count")
eq(t[1], 1, "thin keeps the first")
eq(#Util.Thin({ 1, 2 }, 10), 2, "thin short list")

-- Along a path: an L from (0,0) to (10,0) to (10,10).
local path = { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 10, y = 10 } }
local off, idx, sx, sy, rest = Util.PathProgress(path, 4, 3)
eq(off, 3, "distance from the path")
eq(idx, 1, "nearest segment")
eq(sx == 4 and sy == 0, true, "nearest spot on the path")
eq(rest, 16, "path left from there")
off, idx, sx, sy, rest = Util.PathProgress(path, 12, 7)
eq(off, 2, "beside the second segment")
eq(idx, 2, "second segment")
eq(rest, 3, "path left near the end")
eq(sx == 10 and sy == 7, true, "nearest spot on the second segment")
_, idx, _, _, rest = Util.PathProgress(path, 20, 20)
eq(idx == 2 and rest == 0, true, "past the end: at the last point")
eq(Util.PathProgress({ { x = 1, y = 1 } }, 0, 0), nil, "a path of one point")
eq(Util.PathProgress({ { x = 1, y = 1 }, { x = 1, y = 1 } }, 1, 4), 3, "a path of two equal points")

-- What is still ahead: an L from (0,0) to (10,0) to (10,10), then on to (20,10).
local walk = { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 10, y = 10 }, { x = 20, y = 10 } }
eq(Util.PathAhead(walk, 3, 1), 2, "on the first stretch: its end is next")
eq(Util.PathAhead(walk, 9, 0.5), 2, "before the corner: the corner is next")
eq(Util.PathAhead(walk, 11, 3), 3, "past the corner, beside the next stretch: the next bend")
local zig = { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 20, y = 10 } }
eq(Util.PathAhead(zig, 12, -1), 3, "beyond a corner both ways, nearer the way in: the corner is skipped")
eq(Util.PathAhead(zig, 8, 1), 2, "short of the corner: the corner is next")
eq(Util.PathAhead(walk, 12, 11), 4, "cut two corners: the end")
eq(Util.PathAhead({ { x = 0, y = 0 } }, 0, 0), nil, "no path to follow")

-- Where the arrow aims: kinks within the slack are looked past, real corners are not.
local function aim(points, px, py)
    local _, i, nx, ny = Util.PathProgress(points, px, py)
    local x, y, atEnd = Util.PathAim(points, i, nx, ny, 70, 8, 12)
    return ("%.0f %.0f"):format(x, y) .. (atEnd and " end" or "")
end
eq(aim({ { x = 0, y = 0 }, { x = 300, y = 0 } }, 0, 0), "300 0 end", "a straight path: its end, however far")
local kinks = { { x = 0, y = 0 }, { x = 15, y = 6 }, { x = 30, y = -1 }, { x = 45, y = 5 }, { x = 200, y = 0 } }
eq(aim(kinks, 0, 0), "200 0 end", "small kinks: still the end")
eq(aim(kinks, 14, 15), "200 0 end", "beside a kink: not back at it")
local corner = { { x = 0, y = 0 }, { x = 100, y = 0 }, { x = 100, y = 200 } }
eq(aim(corner, 0, 0), "70 0", "a far corner: as far as it looks ahead")
eq(aim(corner, 30, 20), "100 0", "beside the path: on along it, not back to it")
local nx, ny = aim(corner, 60, 0):match("^(%S+) (%S+)$")
eq(nx == "100" and tonumber(ny) > 0 and tonumber(ny) <= 9, true, "near a corner: only just round it")
eq(aim(corner, 110, 4), "100 200 end", "overrun a corner: on, not back to it")
local back = { { x = 0, y = 0 }, { x = 100, y = 0 }, { x = 100, y = 30 }, { x = -200, y = 30 } }
eq(aim(back, 40, 0):match("^(%S+)"), "100", "a path that doubles back is followed to its turn")
local x, y, atEnd = Util.PathAim({ { x = 0, y = 0 }, { x = 1, y = 5 }, { x = 2, y = 0 } }, 1, 0, 0, 70, 1, 12)
eq(x == 2 and y == 0 and atEnd, true, "a path shorter than the least look ahead: its end")

local function turned(from, to, dt) return ("%.2f"):format(Util.EaseAngle(from, to, dt, 8)) end
eq(turned(1, 2, 0), "1.00", "no time, no turn")
eq(turned(1, 2, 10), "2.00", "settles on the new angle")
eq(Util.EaseAngle(0.1, 2 * math.pi - 0.1, 0.05, 8) < 0.1, true, "turns the short way round")

-- Clipping to the minimap's view.
local function clip(...)
    local x1, y1, x2, y2 = Util.ClipSegment(...)
    if not x1 then return "none" end
    return ("%.3f %.3f %.3f %.3f"):format(x1, y1, x2, y2)
end
eq(clip(0, 0, 2, 0, 1, false), "0.000 0.000 1.000 0.000", "a segment leaving the circle stops at its edge")
eq(clip(2, 2, 3, 3, 1, false), "none", "a segment outside the circle")
eq(clip(-2, 0.5, 2, 0.5, 1, false), "-0.866 0.500 0.866 0.500", "a segment crossing the circle is cut at both ends")
eq(clip(0, 0, 2, 2, 1, true), "0.000 0.000 1.000 1.000", "a segment leaving the square stops at its corner")
eq(clip(-3, 2, 3, 2, 1, true), "none", "a segment above the square")
eq(clip(-0.5, -0.5, 0.5, 0.5, 1, true), "-0.500 -0.500 0.500 0.500", "a segment inside the square is whole")
eq(clip(0.2, 0.2, 0.2, 0.2, 1, false), "0.200 0.200 0.200 0.200", "a point inside the circle")

-- Language-neutral parsing: NPC ids from GUIDs, objective counts in any client language.
do
    eq(Util.NpcIdFromGUID("Creature-0-4170-0-12-1234-0000ABCDEF"), 1234, "NPC id from a creature GUID")
    eq(Util.NpcIdFromGUID("Vehicle-0-4170-0-12-555-0000ABCDEF"), 555, "NPC id from a vehicle GUID")
    eq(Util.NpcIdFromGUID("Player-4170-0ABCDEF1"), nil, "a player has no NPC id")
    eq(Util.NpcIdFromGUID("GameObject-0-4170-0-12-777-0000ABCDEF"), nil, "an object is not an NPC")
    eq(Util.NpcIdFromGUID(nil), nil, "no GUID")
    eq(Util.NpcIdFromGUID({}), nil, "not a string (a secret value)")

    local function counts(text)
        local have, need = Util.ObjectiveCounts(text)
        return tostring(have) .. "/" .. tostring(need)
    end
    eq(counts("Wolf Pelt: 3/8"), "3/8", "counts after the name")
    eq(counts("Peau de loup : 3/8"), "3/8", "counts after a spaced colon (frFR)")
    eq(counts("狼皮：3/8"), "3/8", "counts after a full-width colon (zhCN)")
    eq(counts("3/8 Wolf Pelt"), "3/8", "counts before the name")
    eq(counts("늑대 가죽 3 / 8"), "3/8", "spaced counts")
    eq(counts("狼皮：3／8"), "3/8", "a full-width slash")
    eq(counts("Explore the cave"), "nil/nil", "no counts")

    eq(Util.ObjectiveName("Gnoll Paw: 3/8"), "Gnoll Paw", "name before the counts")
    eq(Util.ObjectiveName("Murloc Forager slain: 2/10"), "Murloc Forager slain", "English kill objective")
    eq(Util.ObjectiveName("Peau de loup : 3/8"), "Peau de loup", "spaced colon (frFR)")
    eq(Util.ObjectiveName("Шкура волка: 3/8"), "Шкура волка", "Cyrillic name (ruRU)")
    eq(Util.ObjectiveName("늑대 가죽: 3/8"), "늑대 가죽", "Hangul name (koKR)")
    eq(Util.ObjectiveName("狼皮：3/8"), "狼皮", "full-width colon (zhCN)")
    eq(Util.ObjectiveName("3/8 Wolf Pelt"), "Wolf Pelt", "counts first")
    eq(Util.ObjectiveName("3/8: Wolf Pelt"), "Wolf Pelt", "counts first, then a colon")
    eq(Util.ObjectiveName("Explore the cave"), "Explore the cave", "no counts: unchanged")
    eq(Util.ObjectiveName("3/8"), "3/8", "only counts: unchanged")
    eq(Util.ObjectiveName(""), "", "empty text")
    eq(Util.ObjectiveName(nil), "?", "no text")
end

eq(Util.IndexOf({ 4, 7, 7 }, 7), 2, "the first index of a value")
eq(Util.IndexOf({ 4 }, 7), nil, "not in the list")
eq(Util.IndexOf(nil, 7), nil, "no list")
do
    local from = { 1, 2, name = "x" }
    local copy = Util.Copy(from)
    eq(copy[2] == 2 and copy.name == "x" and #copy == 2, true, "a copy holds the same")
    copy.name = "y"
    eq(from.name, "x", "and changing it leaves the original")
end
eq(Util.RideText("flight", "A", "B"), "Fly A to B", "a flight")
eq(Util.RideText("zeppelin", "A", "B"), "Take the zeppelin at A to B", "a zeppelin")
eq(Util.RideText("tram", "A", "B"), "Take the tram at A to B", "the tram")
eq(Util.RideText("portal", "A", "B"), "Take the portal at A to B", "a portal")
eq(Util.RideText("boat", "A", nil), "Take the boat at A to ?", "a boat to nowhere known")

eq(Util.MobXP(30, 30), 195, "same level: level x 5 + 45")
eq(Util.MobXP(32, 30), 214, "higher: +5% a level")
eq(Util.MobXP(40, 30), 234, "higher counts at most four levels")
eq(Util.MobXP(25, 30), 113, "lower: less, by the zero-difference table")
eq(Util.MobXP(22, 30), 0, "grey: nothing")
eq(Util.MobXP(3, 5), 42, "low levels have no grey mobs")
eq(Util.MobXP(51, 60), 0, "at 60, nine levels below is grey")

print(("util: %d checks, %d failures"):format(checks, failures))
return failures
