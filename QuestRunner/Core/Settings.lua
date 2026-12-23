-- Changes apply live: modules listen for "SETTING_CHANGED" (key, value), where key "*" means
-- everything may have changed. A setting with `parent` is greyed out while that switch is off.
-- replan: it changes what the route contains or how its legs are priced, so changing it plans again.
-- network: the travel network is built from it (Core/Flights.lua), so replan too.
-- The text here is English and is translated as it is defined (tools/build_docs.py reads it with
-- a stand-in L that keeps the English).
local _, ns = ...
local L = ns.L

local S = { defs = {}, byKey = {}, pages = {}, ready = false }
ns.Settings = S

local SETTINGS_VERSION = 1

local COLORS = {
    gold = { 1, 0.82, 0 }, cyan = { 0.2, 0.85, 1 }, green = { 0.3, 1, 0.3 },
    magenta = { 1, 0.35, 0.9 }, white = { 1, 1, 1 }, red = { 1, 0.3, 0.25 },
}
S.COLORS = COLORS

local currentPage, currentSection

local function page(key, name, desc)
    -- The main page's name is the addon's, which the sub-pages point to: never translated.
    currentPage = { key = key, name = key == "main" and name or L[name], desc = L[desc], sections = {} }
    table.insert(S.pages, currentPage)
    currentSection = nil
end

-- `empty` is shown in place of the settings while a section has none.
local function section(name, empty)
    currentSection = { page = currentPage.key, name = L[name], empty = empty and L[empty], defs = {} }
    table.insert(currentPage.sections, currentSection)
end

local function def(t, sec)
    sec = sec or currentSection
    if S.byKey[t.key] then error("duplicate setting " .. tostring(t.key), 2) end
    t.label, t.tip = L[t.label], t.tip and L[t.tip]
    t.page, t.section = sec.page, sec.name
    t.replan = t.replan or t.network
    table.insert(S.defs, t)
    table.insert(sec.defs, t)
    S.byKey[t.key] = t
end

-- An experiment is an on/off switch for a feature still being tried out, on the Experiments
-- page: off by default and under the "experiments" master switch. Read it with S:Experiment(key).
local experimentSection
local function experiment(t)
    t.type, t.default, t.parent = "bool", false, "experiments"
    def(t, experimentSection)
end
S.DefineExperiment = experiment -- for tests, which declare their own after load

local function choices(...)
    local list = {}
    for i = 1, select("#", ...), 2 do
        list[#list + 1] = { value = select(i, ...), label = L[select(i + 1, ...)] }
    end
    return list
end

page("main", "QuestRunner", "Plans the fastest route to turn in your quests. Pick a page on the left, or below, for the details.")
section("General")
def({ key = "enabled", type = "bool", default = true, label = "Enable QuestRunner",
    tip = "Master switch. Off hides and stops everything." })
def({ key = "perCharacter", type = "bool", default = false, label = "Use character-specific settings",
    tip = "This character gets its own copy of every setting on every page." })
section("Troubleshooting")
def({ key = "debug", type = "bool", default = false, label = "Debug output in chat" })

page("route", "Route planning", "Which quests go into the route, and how travel between them is priced.")
section("When to plan")
def({ key = "autoPlan", type = "bool", default = true, label = "Plan automatically when quests become ready",
    tip = "Off: plan only with /qr plan or the Re-plan key." })
def({ key = "replanOnTurnIn", type = "bool", default = true, label = "Re-optimise after each turn-in",
    tip = "On: the whole remaining route is re-planned from where you stand. Off: finished stops are dropped and the order is kept." })
section("What to include")
def({ key = "respectTracking", replan = true, type = "bool", default = true, label = "Skip quests unticked in the map's quest log",
    tip = "Untick a quest in the world map's quest list to leave it out of the route for now; tick it again to bring it back." })
def({ key = "crossContinent", replan = true, type = "bool", default = true, label = "Include finishers on other continents" })
def({ key = "includeDungeons", replan = true, type = "bool", default = true, label = "Include finishers inside dungeons (routes to the entrance)" })
def({ key = "currentZoneOnly", replan = true, type = "bool", default = false, label = "Only stops in the zone you're in",
    tip = "Leaves turn-ins and objectives in other zones out of the route, and follows you when you change zone. Stops for a dungeon you prepare for or a zone you quest in always stay." })
section("Open quest objectives")
def({ key = "objectives", replan = true, type = "choice", default = "along", label = "Objectives of open quests",
    choices = choices("off", "Off (turn-ins only)", "along", "Along the way", "all", "All open quests"),
    tip = "Along the way: adds objectives of quests you have open when they cost little extra travel. All: routes every open quest's objectives and turn-in. Off: only quests ready to turn in." })
def({ key = "objectiveDetour", replan = true, type = "number", default = 3, min = 1, max = 15, step = 1, parent = "objectives",
    label = "Most detour per quest (minutes)",
    tip = "Along the way only: a quest's objectives join the route when they add at most this much travel." })
def({ key = "objectiveSeconds", replan = true, type = "number", default = 30, min = 5, max = 120, step = 5, parent = "objectives",
    label = "Seconds per kill or item",
    tip = "Used to estimate how long objectives take." })
def({ key = "objectiveSkipGroup", replan = true, type = "bool", default = true, parent = "objectives", label = "Skip elite and group quests" })
section("Dungeon prep")
def({ key = "dungeonOnly", replan = true, type = "bool", default = false, label = "Only dungeon quests while preparing",
    tip = "While you prepare for a dungeon, the route leaves out your other turn-ins and objectives. They come back when you stop preparing or the dungeon is off the list." })
def({ key = "dungeonOrder", replan = true, type = "choice", default = "picked", label = "Order of the dungeons you prepare for",
    choices = choices("picked", "The order you picked them", "fastest", "Whichever is fastest"),
    tip = "When you prepare for several dungeons: the route goes to their entrances in the order you picked them, or in the order with the least travel." })
section("Questing in a zone")
def({ key = "zoneAbove", replan = true, type = "number", default = 2, min = 0, max = 10, step = 1, label = "Quest levels above yours",
    tip = "While you quest in a zone, the route picks up its quests up to this many levels above yours." })
def({ key = "zoneBelow", replan = true, type = "choice", default = "green", label = "Quest levels below yours",
    choices = choices("green", "Down to grey quests (the game's own line)", "3", "Up to 3 levels below", "5", "Up to 5 levels below",
        "10", "Up to 10 levels below", "all", "Any level, grey quests too"),
    tip = "While you quest in a zone, the lowest quests the route still picks up. Grey quests give little experience." })
def({ key = "zoneOnly", replan = true, type = "bool", default = false, label = "Only quests given in that zone while questing in a zone",
    tip = "While you quest in a zone, the route leaves out quests given anywhere else. They come back when you stop." })
section("Travel")
def({ key = "useHearth", replan = true, type = "bool", default = true, label = "Use hearthstone when it saves time",
    tip = "Needs your hearth location: it is learned when you bind at an innkeeper or arrive by hearthstone." })
def({ key = "useFlights", network = true, type = "bool", default = true, label = "Use flight paths when faster",
    tip = "Legs where running to a flight master, flying and running on is quicker than running straight there go by air." })
def({ key = "flightsAssumeAll", network = true, type = "bool", default = false, parent = "useFlights", label = "Assume all flight points are known",
    tip = "Off: only flight points this character has learned (seen at a flight master, or recorded by OpenMap)." })
def({ key = "travelSpeed", network = true, type = "choice", default = "auto", label = "Ground travel speed",
    choices = choices("auto", "Auto (mount from level 40)", "run", "Running", "mount", "Mount (60%)", "epic", "Epic mount (100%)"),
    tip = "How fast you cover ground; the faster you are, the less often flying pays off." })
def({ key = "walkFactor", network = true, type = "number", default = 1.3, min = 1, max = 2, step = 0.1,
    label = "Ground path factor",
    tip = "Without walking paths, distances are measured in straight lines, but real paths wind around mountains and walls. Walking is counted as this many times the straight line. Raise it if routes run when flying would be quicker; 1 = straight lines." })
def({ key = "walkingPaths", network = true, type = "bool", default = true, label = "Use Shortest Path Forever's walking paths",
    tip = "Needs the Shortest Path Forever addon. Walks are timed along its walking maps, around mountains, walls and water, and the map lines and arrow follow the way round. Off, or without it: straight lines times the ground path factor." })

page("tracker", "Tracker", "The movable list of stops. Right-click its title in game for quick options.")
section("Contents")
def({ key = "tracker", type = "bool", default = true, label = "Show the turn-in tracker",
    tip = "A movable list of the stops in order, with progress. Drag it by its title." })
def({ key = "trackerCompact", type = "bool", default = false, parent = "tracker", label = "Compact tracker",
    tip = "Only the next three stops, what to do next and the objectives switch, without quest names or finished stops." })
def({ key = "trackerModeBar", type = "bool", default = true, parent = "tracker", label = "Show the objectives switch",
    tip = "Three small buttons under the title (Turn-ins, Along the way, All) that set \"Objectives of open quests\" in one click." })
def({ key = "trackerAction", type = "bool", default = true, parent = "tracker", label = "Show what to do next",
    tip = "A line under the title saying what the next step is, such as \"Fly Stormwind to Lakeshire\" or \"Kill Murloc 4/10\"." })
def({ key = "trackerDistance", type = "bool", default = true, parent = "tracker", label = "Show travel time or distance for each stop" })
def({ key = "trackerMeasure", type = "choice", default = "time", parent = "trackerDistance", label = "Each stop shows",
    choices = choices("time", "Travel time", "distance", "Distance", "both", "Time and distance"),
    tip = "Travel time counts flights, boats and objective work; distance is a straight line." })
def({ key = "trackerQuests", type = "bool", default = true, parent = "tracker", label = "List quest names under each stop" })
def({ key = "trackerRewards", type = "bool", default = true, parent = "tracker", label = "Show XP and money for each quest",
    tip = "Next to each quest, and the route's total in the title's tooltip." })
def({ key = "trackerDone", type = "bool", default = true, parent = "tracker", label = "Show stops just finished (ticked off)",
    tip = "Each finished stop stays ticked off at the top for a minute and a half, three at most." })
def({ key = "objectiveFooter", type = "bool", default = true, parent = "tracker", label = "List objectives left out (and why)" })
def({ key = "trackerStayOpen", type = "bool", default = true, parent = "tracker", label = "Stay open when no objective is on the way",
    tip = "With nothing to turn in, Along the way can leave every open quest out as too far, and the route is empty. The tracker then stays up to say so, lists what was left out, and offers a click to route them all (switching to All). Off: it hides until there is a route." })
def({ key = "replanNotice", type = "bool", default = true, parent = "tracker", label = "Say when the route changes",
    tip = "After a re-plan that changes the order or adds stops, the tracker shows the new stop count and time for a few seconds." })
def({ key = "trackerMaxStops", type = "number", default = 10, min = 3, max = 20, step = 1, parent = "tracker", label = "Stops shown" })
section("Look and position")
def({ key = "trackerScale", type = "number", default = 1, min = 0.6, max = 1.6, step = 0.1, label = "Tracker scale" })
def({ key = "trackerBackground", type = "number", default = 0.4, min = 0, max = 1, step = 0.1, label = "Tracker background opacity" })
def({ key = "trackerLocked", type = "bool", default = false, label = "Lock tracker position" })

page("map", "Map and minimap", "How the route is drawn on the world map, the minimap and the flight master's map.")
section("World map")
def({ key = "mapLine", type = "bool", default = true, label = "Draw the route line" })
def({ key = "lineColor", type = "choice", default = "gold", parent = "mapLine", label = "Line colour",
    choices = choices("gold", "Gold", "cyan", "Cyan", "green", "Green", "magenta", "Magenta", "white", "White", "red", "Red") })
def({ key = "lineThickness", type = "number", default = 3, min = 1, max = 8, step = 1, parent = "mapLine", label = "Line thickness" })
def({ key = "lineAlpha", type = "number", default = 0.9, min = 0.2, max = 1, step = 0.1, parent = "mapLine", label = "Line opacity" })
def({ key = "mapDashed", type = "bool", default = true, parent = "mapLine", label = "Dashed lines for flights, boats and zeppelins",
    tip = "Shows how each leg is travelled: solid lines are on foot, dashed ones by air or sea." })
def({ key = "highlightNext", type = "bool", default = true, label = "Highlight the next leg",
    tip = "The next leg is drawn thicker and later ones fade the further along the route they are." })
def({ key = "mapPins", type = "bool", default = true, label = "Numbered stop pins" })
def({ key = "mapSpawns", type = "bool", default = true, label = "Spawn points of the next objective",
    tip = "Small dots where the mobs or objects of the next objective appear, on the world map and the minimap." })
section("Minimap")
def({ key = "minimapPins", type = "bool", default = true, label = "Stop pins on the minimap" })
def({ key = "minimapLine", type = "bool", default = true, label = "Line to the next stop" })
def({ key = "minimapButton", type = "bool", default = true, label = "Minimap button",
    tip = "Shows progress and the time left. Left-click: tracker. Right-click: menu. Shift-click: re-plan. Drag to move it around the minimap. A data broker (Titan, Bazooka, ChocolateBar) gets the same entry when one is installed." })
section("Flight master map")
def({ key = "taxiHighlight", type = "bool", default = true, label = "Highlight the planned flight on the flight master's map" })

page("guidance", "Guidance", "The arrow, key bindings and buttons, and route info on units in the world.")
section("Arrow")
def({ key = "arrow", type = "bool", default = true, label = "Arrow to the next stop" })
def({ key = "arrowSource", type = "choice", default = "tomtom", parent = "arrow", label = "Arrow source",
    choices = choices("tomtom", "TomTom when installed", "builtin", "Always built-in") })
def({ key = "arrowDirection", type = "choice", default = "path", parent = "arrow", label = "Arrow direction",
    choices = choices("path", "Along the path (smoothed)", "stop", "Straight at the destination"),
    tip = "Only matters with Shortest Path Forever's walking paths. Along the path: looks ahead and leads you round mountains and walls, without turning for small kinks. Straight at the destination: ignores what's in the way, so follow the line on the map. The distance counts the way round either way." })
def({ key = "arrivalDistance", type = "number", default = 10, min = 3, max = 50, step = 1, label = "Arrival distance (yards)",
    tip = "How close counts as being at a stop, for the arrow, the tracker's next step and the arrival alert." })
section("Keys and buttons")
def({ key = "targetButton", type = "bool", default = true, label = "\"Target next turn-in\" key",
    tip = "Bind it under Key Bindings > AddOns > QuestRunner." })
def({ key = "targetNotify", type = "bool", default = false, parent = "targetButton", label = "Chat message when the target key is used" })
def({ key = "itemButton", type = "bool", default = true, label = "Quest item button",
    tip = "When the next stop needs an item from your quest log (\"use the torch on the hut\"), a button for it appears next to the tracker. You can also bind a key to it under Key Bindings > AddOns > QuestRunner." })
def({ key = "softInteract", type = "bool", default = false, label = "Enable Interact-key soft targeting",
    tip = "Sets the SoftTargetInteract CVar so your Interact key talks to the nearest NPC. Turning this off restores your previous value." })
section("In the world")
def({ key = "unitTooltip", type = "bool", default = true, label = "Route info in unit tooltips",
    tip = "Hovering a turn-in NPC or a mob you need shows which stop it is and what it is needed for." })
def({ key = "nameplateIcons", type = "bool", default = true, label = "Icons on nameplates",
    tip = "A small icon over the nameplates of mobs the route's objectives need and of the next turn-in NPC. Needs nameplates turned on." })

page("alerts", "Alerts", "Messages and sounds as you go, and a summary at the end.")
section("Alert me when")
def({ key = "alertArrival", type = "bool", default = true, label = "I reach a stop or its flight master",
    tip = "A message on screen, such as \"Turn in 3 quests to Marshal Dughan\"." })
def({ key = "alertObjective", type = "bool", default = true, label = "An objective is done" })
def({ key = "alertNext", type = "bool", default = true, label = "A re-plan changes the next stop" })
def({ key = "alertComplete", type = "bool", default = true, label = "The route is done" })
section("How alerts look")
def({ key = "alertBanner", type = "bool", default = true, label = "Show alerts in the middle of the screen",
    tip = "Off: alerts go to chat only." })
def({ key = "alertSound", type = "bool", default = true, label = "Play a sound with alerts" })
section("When the route is done")
def({ key = "summary", type = "bool", default = true, label = "Summary in chat",
    tip = "Quests turned in, XP and money earned, and how long it took compared with the plan." })

page("turnin", "Auto turn-in", "What happens when you talk to a quest finisher.")
section("Turning in")
def({ key = "autoTurnIn", type = "bool", default = true, label = "Auto turn-in when you talk to a finisher" })
def({ key = "autoTurnInScope", type = "choice", default = "route", parent = "autoTurnIn", label = "Which quests",
    choices = choices("route", "Only quests in the route", "any", "Any completed quest") })
def({ key = "skipModifier", type = "choice", default = "shift", parent = "autoTurnIn", label = "Hold to skip automation",
    choices = choices("shift", "Shift", "ctrl", "Ctrl", "alt", "Alt", "none", "None") })
def({ key = "questieWarn", type = "bool", default = true, parent = "autoTurnIn", label = "Warn if Questie's auto-complete is also on" })
section("Rewards")
def({ key = "rewardRule", type = "choice", default = "vendor", parent = "autoTurnIn", label = "Reward choice",
    choices = choices("vendor", "Highest sell price", "upgrade", "Item-level upgrade, else sell price", "manual", "I choose (stop at rewards)") })

page("experiments", "Experiments", "New features still being tried out. Each is off until you turn it on, and may change, misbehave or go away in a later version.")
section("All experiments")
def({ key = "experiments", type = "bool", default = true, label = "Allow experiments",
    tip = "Off switches every experiment below off at once, whatever its own setting says." })
section("Turn experiments on or off", "No experiments to try in this version.")
experimentSection = currentSection
-- Declare experiments here: experiment({ key = "...", label = "...", tip = "..." }).
-- See docs/architecture.md#experiments for adding, graduating and removing one.
experiment({ key = "xpWeighting", replan = true, label = "Pick Along the way quests by XP",
    tip = "Along the way only: open quests are compared by the XP they give for their time. Within your detour limit a quest joins unless it gives under half the average of your open quests; beyond it, up to 15 minutes, only if it beats the average. XP counts the reward, the kills and the quests it leads to; time counts the travel it adds and doing its objectives. The route's order is still the fastest way round, and turn-ins and goal quests are always included. With nothing to compare, or no XP, the detour limit decides as usual." })

currentPage, currentSection = nil, nil

function S.Page(key)
    for _, p in ipairs(S.pages) do if p.key == key then return p end end
    return nil
end


-- Storage --------------------------------------------------------------------------------

local function store()
    if QuestRunnerCharDB.useChar then return QuestRunnerCharDB.settings end
    return QuestRunnerDB.settings
end

function S:Init()
    QuestRunnerDB = QuestRunnerDB or {}
    QuestRunnerCharDB = QuestRunnerCharDB or {}
    QuestRunnerDB.version = QuestRunnerDB.version or SETTINGS_VERSION
    QuestRunnerDB.settings = QuestRunnerDB.settings or {}
    QuestRunnerDB.ui = QuestRunnerDB.ui or {}
    QuestRunnerCharDB.settings = QuestRunnerCharDB.settings or {}
    -- Drop stored values that no longer validate (renamed choices, removed keys).
    for _, tbl in ipairs({ QuestRunnerDB.settings, QuestRunnerCharDB.settings }) do
        for k, v in pairs(tbl) do
            local d = S.byKey[k]
            if not d or S:Validate(d, v) == nil then tbl[k] = nil end
        end
    end
    self.ready = true
end

function S:Validate(d, v)
    if d.type == "bool" then
        if type(v) == "boolean" then return v end
        return nil
    elseif d.type == "number" then
        v = tonumber(v)
        if not v then return nil end
        v = math.max(d.min, math.min(d.max, v))
        local steps = math.floor((v - d.min) / d.step + 0.5)
        return tonumber(("%.4f"):format(d.min + steps * d.step))
    elseif d.type == "choice" then
        for _, c in ipairs(d.choices) do if c.value == v then return v end end
        return nil
    end
end

function S:Get(key)
    if key == "perCharacter" then return QuestRunnerCharDB and QuestRunnerCharDB.useChar or false end
    local d = S.byKey[key]
    if not d then error("QuestRunner: unknown setting " .. tostring(key), 2) end
    if not self.ready then return d.default end
    local v = store()[key]
    if v == nil then return d.default end
    return v
end

function S:On(key)
    return self:Get("enabled") and self:Get(key) and true or false
end

function S:Set(key, value)
    local d = S.byKey[key]
    if not d then return false, ns.L["unknown setting"] end
    local v = S:Validate(d, value)
    if v == nil then return false, ns.L["invalid value"] end
    if key == "perCharacter" then
        if v and not next(QuestRunnerCharDB.settings) then
            for k, val in pairs(QuestRunnerDB.settings) do QuestRunnerCharDB.settings[k] = val end
        end
        QuestRunnerCharDB.useChar = v
        ns.Fire("SETTING_CHANGED", "*")
        return true
    end
    store()[key] = v
    ns.Fire("SETTING_CHANGED", key, v)
    return true
end

function S:Reset()
    wipe(store())
    ns.Fire("SETTING_CHANGED", "*")
end

function S:ResetPage(key)
    local p = S.Page(key)
    if not p then return end
    local st = store()
    for _, sec in ipairs(p.sections) do
        for _, d in ipairs(sec.defs) do
            if d.key ~= "perCharacter" then st[d.key] = nil end
        end
    end
    ns.Fire("SETTING_CHANGED", "*")
end

-- True when the experiment is on and so are its master switch and the addon.
function S:Experiment(key)
    local d = S.byKey[key]
    if not (d and d.parent == "experiments") then error("QuestRunner: not an experiment: " .. tostring(key), 2) end
    return self:On(key) and self:ParentOn(key)
end

-- The keys of the experiments that are on, in the order they are declared.
function S:ActiveExperiments()
    local on = {}
    for _, d in ipairs(experimentSection.defs) do
        if self:Experiment(d.key) then on[#on + 1] = d.key end
    end
    return on
end

function S:ParentOn(key)
    local d = S.byKey[key]
    if not (d and d.parent) then return true end
    local v = self:Get(d.parent)
    return v ~= false and v ~= "off" and self:ParentOn(d.parent)
end

-- Whether a SETTING_CHANGED for `changed` can change what `key` means: the key itself, a switch
-- it sits under (at any depth), "enabled" or "*".
function S:Affects(changed, key)
    if changed == "*" or changed == "enabled" then return true end
    local d = S.byKey[key]
    while d do
        if d.key == changed then return true end
        d = d.parent and S.byKey[d.parent]
    end
    return false
end

-- Whether a SETTING_CHANGED for `changed` can change what any setting declared with `flag` (replan,
-- network) means.
function S:AffectsAny(changed, flag)
    for _, d in ipairs(S.defs) do
        if d[flag] and S:Affects(changed, d.key) then return true end
    end
    return false
end

function S:Color()
    local c = COLORS[self:Get("lineColor")] or COLORS.gold
    return c[1], c[2], c[3], self:Get("lineAlpha")
end

function S:ParseValue(key, text)
    local d = S.byKey[key]
    if not d then return nil end
    if d.type == "bool" then
        text = text:lower()
        if text == "on" or text == "true" or text == "1" or text == "yes" then return true end
        if text == "off" or text == "false" or text == "0" or text == "no" then return false end
        return nil
    elseif d.type == "number" then
        return tonumber(text)
    end
    return text
end

function S:Describe(key)
    local d = S.byKey[key]
    local v = self:Get(key)
    if d.type == "bool" then return v and "on" or "off" end
    if d.type == "choice" then
        for _, c in ipairs(d.choices) do if c.value == v then return ("%s (%s)"):format(c.value, c.label) end end
    end
    return tostring(v)
end
