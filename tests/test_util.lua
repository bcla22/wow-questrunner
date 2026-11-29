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

local A = Util.ActionText
eq(A({ kind = "turnin", name = "Marshal Dughan", quests = 2 }), "Turn in 2 quests at Marshal Dughan", "turn-in")
eq(A({ kind = "turnin", name = "Marshal Dughan", quests = 1, arrived = true }), "Talk to Marshal Dughan to turn in 1 quest", "arrived at NPC")
eq(A({ kind = "turnin", name = "Wanted Poster", quests = 1, arrived = true, isObject = true }), "Click Wanted Poster to turn in 1 quest", "arrived at object")
eq(A({ kind = "objective", otype = "kill", name = "Murloc", have = 4, need = 10, where = "Elwynn Forest" }),
    "Kill Murloc 4/10 in Elwynn Forest", "objective")
eq(A({ kind = "objective", otype = "item", name = "Gnoll Paw", have = 1, need = 8, where = "Elwynn Forest", arrived = true }),
    "Collect Gnoll Paw 1/8", "objective in the area")
eq(A({ kind = "objective", otype = "event", name = "Find the camp", need = 1 }), "Explore Find the camp", "explore")
eq(A({ kind = "turnin", name = "Guard", quests = 1, transit = { kind = "flight", from = "Stormwind", to = "Lakeshire" } }),
    "Fly Stormwind to Lakeshire", "flight")
eq(A({ kind = "turnin", name = "Guard", quests = 1, transit = { kind = "zeppelin", from = "Orgrimmar", to = "Grom'gol" } }),
    "Take the zeppelin at Orgrimmar to Grom'gol", "zeppelin")
eq(A({ kind = "turnin", name = "Guard", quests = 1, viaHearth = true, hearthName = "Goldshire" }),
    "Hearth to Goldshire, then turn in 1 quest at Guard", "hearth")
eq(A({ kind = "turnin", name = "Guard", quests = 1, viaHearth = true, hearthName = "Goldshire",
    transit = { kind = "flight", from = "Stormwind", to = "Lakeshire" } }),
    "Hearth to Goldshire, fly Stormwind to Lakeshire", "hearth then flight")
eq(A({ kind = "turnin", name = "Guard", quests = 1, flyingTo = "Lakeshire" }),
    "Flying to Lakeshire, then turn in 1 quest at Guard", "in flight")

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
local t = Util.Thin(list, 10)
eq(#t, 10, "thin count")
eq(t[1], 1, "thin keeps the first")
eq(#Util.Thin({ 1, 2 }, 10), 2, "thin short list")

print(("util: %d checks, %d failures"):format(checks, failures))
return failures
