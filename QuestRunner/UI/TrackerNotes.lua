-- The tracker's notes: the goals' lines, and why quests are left out and what to do about it. Each is
-- a table the tracker (UI/Tracker.lua) draws as one line with a tooltip and a click.
local _, ns = ...
local L = ns.L

local Notes = {}
ns.TrackerNotes = Notes

local S, U = ns.Settings, ns.Util
local COLOR = ns.UICommon.COLOR

-- What each kind of "left out" quest means, and what the player can do about it.
local function routeAll() S:Set("objectives", "all") end
local function allZones() S:Set("currentZoneOnly", false) end

local SKIP_ADVICE = { -- by Stops' reason code
    continent = L["Turn on \"Include finishers on other continents\" (/qr config route) to route these."],
    dungeon = L["Turn on \"Include finishers inside dungeons\" (/qr config route) to route to the entrance."],
    nolocation = L["The data names the NPC but not where it stands; turn these in yourself."],
}

---@return table[] notes about quests left out, { text, title, tip = {lines}, quests = {}, all = menu item?, urgent = bool,
---  keepsOpen = bool (keeps the tracker up on an empty route), action = fn? and click = hint? (a
---  left click runs action instead of opening the menu), color = {r, g, b}?, far = bool }
function Notes.LeftOut(route)
    local notes = {}
    -- Offer All, so the tracker doesn't just vanish (`trackerStayOpen`).
    if route.mode == "along" and #route.legs == 0 and S:Get("trackerStayOpen") then
        local far = {}
        for _, l in ipairs(route.objLeft or {}) do
            if l.tooFar then far[#far + 1] = { questID = l.quest.questID, title = l.quest.title, reason = l.reason } end
        end
        if #far > 0 then
            notes[#notes + 1] = {
                text = L["Click to route %s anyway (All)"]:format(U.Plural(#far, "quest")),
                title = L["Too far for Along the way"],
                tip = {
                    L["Along the way only adds a quest's objectives when they cost at most %d extra minutes of travel. With nothing to turn in, the route starts where you stand, so every quest further than that is left out."]:format(S:Get("objectiveDetour")),
                    L["Click to switch to All, which routes every open quest. Switch back with the buttons under the title once you have quests to turn in, or allow a longer detour with /qr config route."],
                },
                quests = far, keepsOpen = true, urgent = true, far = true, color = COLOR.go,
                click = L["Click: route them all"], action = routeAll,
            }
        end
    end
    if #route.elsewhere > 0 then
        notes[#notes + 1] = {
            text = L["%s with stops in other zones (click for all zones)"]:format(U.Plural(#route.elsewhere, "quest")),
            title = L["Only stops in %s"]:format(route.onlyZone),
            tip = { L["The route keeps to the zone you're in, and follows you when you go to another. These quests have an objective or turn-in elsewhere:"] },
            quests = route.elsewhere, keepsOpen = true, urgent = #route.legs == 0,
            click = L["Click: route stops in every zone"], action = allZones,
        }
    end
    if #route.unknown > 0 then
        notes[#notes + 1] = {
            text = L["%s with no known turn-in NPC (hover)"]:format(U.Plural(#route.unknown, "ready quest")),
            title = L["Not in QuestRunner's quest data"],
            tip = {
                L["QuestRunner's quest data (built from Questie's) doesn't say who takes these quests, so they can't be routed."],
                L["Turn them in yourself: hover a quest in the menu or open it in the quest log; its text usually names the NPC and the place."],
                L["If you think the data is wrong, /qr debug prints the quest IDs to report."],
            },
            quests = route.unknown, keepsOpen = true,
        }
    end
    if #route.skipped > 0 then
        local quests, advice, seen = {}, {}, {}
        for _, sk in ipairs(route.skipped) do
            quests[#quests + 1] = { questID = sk.quest.questID, title = sk.quest.title, reason = sk.reason }
            local a = SKIP_ADVICE[sk.code]
            if a and not seen[a] then seen[a] = true; advice[#advice + 1] = a end
        end
        local tip = { L["Their finisher is known, but not somewhere the route can go."] }
        for _, a in ipairs(advice) do tip[#tip + 1] = a end
        notes[#notes + 1] = { text = L["%s can't be routed (hover)"]:format(U.Plural(#quests, "ready quest")),
            title = L["Left out of the route"], tip = tip, quests = quests, keepsOpen = true }
    end
    for _, c in ipairs(route.flightsUnknownOn or {}) do
        notes[#notes + 1] = {
            text = L["%s flights unknown: open a flight master"]:format(c), title = L["%s flight points unknown"]:format(c),
            tip = { L["The game only shows addons which flight points you have while a flight master's map is open. Talk to any flight master on %s once and the route will use your flights there."]:format(c) },
            urgent = true,
        }
    end
    local function unticked(list, what, keepsOpen)
        if not (list and #list > 0) then return end
        notes[#notes + 1] = {
            text = L["%s unticked, left out (click to tick)"]:format(U.Plural(#list, what)),
            title = L["Unticked in the quest log"],
            tip = {
                L["These quests are unticked (not tracked) in your quest log, and the route leaves unticked quests out on purpose."],
                L["Click to tick them again, or turn off \"Skip quests unticked in the map's quest log\" (/qr config route) to route every quest."],
            },
            quests = list, keepsOpen = keepsOpen,
            all = #list > 1 and { text = L["Tick all of them"], func = function()
                for _, q in ipairs(list) do ns.UICommon.TickQuest(q) end
            end } or nil,
        }
    end
    unticked(route.hidden, "ready quest", true)
    if route.mode ~= "off" then unticked(route.openHidden, "open quest") end
    if route.userSkipped and #route.userSkipped > 0 then
        notes[#notes + 1] = {
            text = L["%s skipped by you (click to restore)"]:format(U.Plural(#route.userSkipped, "quest")),
            title = L["Skipped by you"],
            tip = { L["You skipped these from a menu. They stay out of the route until you bring them back or /reload."] },
            quests = route.userSkipped, keepsOpen = true,
            all = { text = L["Bring them all back"], func = ns.Route.Unskip },
        }
    end
    return notes
end

local function stopPreparing() ns.Goal.Clear() end

function Notes.Goal()
    if not ns.Goal.Get() then return nil end
    local st = ns.Goal.state
    local name = st and st.name or L["a dungeon"]
    local many = st and st.dungeons and #st.dungeons > 1
    local text, tip
    if not st or st.loading then
        text = L["Preparing: %s (reading Questie's quests)"]:format(name)
        tip = { L["QuestRunner is looking through Questie's quests for each dungeon's. It takes a few seconds after login."] }
    elseif st.ready then
        text = L["Ready for %s: %s"]:format(name, U.Plural(st.have, "quest"))
        tip = { (many and L["You have every quest for these dungeons you can take now. The route ends at their entrances."]
            or L["You have every quest for %s you can take now. The route ends at its entrance."]):format(name) }
    else
        text = L["Preparing: %s, %d of %s"]:format(name, st.have, U.Plural(st.total, "quest"))
        tip = { (many and L["The route picks up the quests for these dungeons you can take, and does the quests that lead to them, on top of your other quests. Their entrances are the last stops."]
            or L["The route picks up the quests for %s you can take, and does the quests that lead to them, on top of your other quests. The entrance is the last stop."]):format(name) }
    end
    if st and not st.loading and not st.ready and S:Get("dungeonOnly") then
        tip = { L["The route does only dungeon quests: the pickups, the quests that lead to them and the entrances. Your other quests come back when you stop preparing."] }
    end
    if many then
        for _, d in ipairs(st.dungeons) do
            tip[#tip + 1] = L["%s: %d of %s"]:format(d.name, d.have, U.Plural(d.total, "quest"))
        end
        tip[#tip + 1] = S:Get("dungeonOrder") == "fastest" and L["Entrances: in whichever order is fastest."]
            or L["Entrances: in the order you picked the dungeons."]
    end
    local quests = {}
    for _, l in ipairs(st and st.left or {}) do
        quests[#quests + 1] = { questID = l.questID, title = l.title,
            reason = (many and l.dungeon) and L["%s: %s"]:format(l.dungeon, l.reason) or l.reason }
    end
    if #quests > 0 then tip[#tip + 1] = L["Left out (%d):"]:format(#quests) end
    return {
        text = text, title = L["Preparing for %s"]:format(name), tip = tip, quests = quests,
        color = COLOR.goal, click = many and L["Click: stop preparing for all of them"] or L["Click: stop preparing for %s"]:format(name),
        action = stopPreparing,
    }
end

local function stopQuesting() ns.Zone.Stop() end

function Notes.Zone()
    local Zone = ns.Zone
    local z = Zone.Get()
    if not z then return nil end
    local st = Zone.state
    local name = st and st.name or Zone.Name(z.map)
    local text, tip
    if not st or st.loading then
        text = L["Questing in %s (reading Questie's quests)"]:format(name)
        tip = { L["QuestRunner is looking through Questie's quests for each zone's. It takes a few seconds after login."] }
    else
        text = L["Questing in %s: %d to pick up, %d open"]:format(name, st.planned, st.have)
        tip = { S:Get("zoneOnly") and L["The route does only %s's quests: their pickups, objectives and turn-ins. Your other quests come back when you stop."]:format(name)
            or L["The route picks up %s's quests in your level range and does them, on top of your other quests. Follow-up quests join as you hand in the ones before them."]:format(name) }
        tip[#tip + 1] = st.low and L["Quest levels %d to %d."]:format(math.max(1, st.low), st.high)
            or L["Quest levels up to %d."]:format(st.high)
        if st.logFull then tip[#tip + 1] = L["Your quest log is full: make room and more pickups join the route."] end
    end
    local quests = st and st.left or {}
    if #quests > 0 then tip[#tip + 1] = L["Left out (%d):"]:format(#quests) end
    return {
        text = text, title = L["Questing in %s"]:format(name), tip = tip, quests = quests,
        color = COLOR.goal, click = L["Click: stop questing in %s"]:format(name), action = stopQuesting,
    }
end
