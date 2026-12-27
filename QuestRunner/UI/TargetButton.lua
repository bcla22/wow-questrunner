-- "Target next turn-in" key (a hidden secure /targetexact button, so updates wait for combat to
-- end) and the optional Interact-key soft-targeting CVar.
local _, ns = ...
local L = ns.L

local TargetButton = {}
ns.TargetButton = TargetButton

BINDING_HEADER_QUESTRUNNER = "QuestRunner"
_G["BINDING_NAME_CLICK QuestRunnerTargetButton:LeftButton"] = L["Target next turn-in NPC (or objective mob)"]
BINDING_NAME_QUESTRUNNER_REPLAN = L["Re-plan route"]
BINDING_NAME_QUESTRUNNER_LIST = L["Show / hide turn-in tracker"]

local button = CreateFrame("Button", "QuestRunnerTargetButton", UIParent, "SecureActionButtonTemplate")
button:SetAttribute("type", "macro")
button:SetAttribute("macrotext", "")
button:RegisterForClicks("AnyUp", "AnyDown")
button:Hide()

local pending = false
local currentName, currentId

function TargetButton.Update()
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local leg = ns.Route.Next()
    local text = ""
    currentName, currentId = nil, nil
    if ns.Settings:On("targetButton") and leg then
        if leg.transit and leg.transit.kind == "flight" then
            -- fm and fmId are nil until the flight masters have been read from Questie
            currentName, currentId = leg.transit.from.fm, leg.transit.from.fmId
        elseif leg.transit then
            currentName = nil -- boats, zeppelins, the tram and portals: nobody to target
        elseif leg.stop.kind == "objective" then
            if not leg.cand.isObject then -- the mob most common in the area
                currentName, currentId = leg.cand.name, leg.cand.id
            end
        elseif leg.stop.kind == "entrance" then
            currentName = nil -- a dungeon's entrance: nobody to target
        elseif not leg.stop.isObject then
            -- The chosen spawn's NPC: a stop can merge several NPCs under the first one's name.
            local c = leg.cand and leg.cand.kind == "npc" and leg.cand or nil
            currentName, currentId = c and c.name or leg.stop.name, c and c.id or nil
        end
    end
    -- /targetexact needs the name the client shows, which may not be Questie's.
    currentName = ns.Units.AimAt(currentId, currentName)
    if currentName then text = "/targetexact " .. currentName end
    button:SetAttribute("macrotext", text)
end

local function targetIsCurrent()
    if not UnitExists("target") then return false end
    -- An id match settles it; otherwise compare names, since /targetexact picks any NPC of that name
    -- (an area's mobs often share a name across several NPC ids).
    local id = ns.UnitNpcId("target")
    if id and id == currentId then return true end
    local name = ns.Plain(UnitName("target"))
    return name ~= nil and name == currentName
end

button:SetScript("PostClick", ns.Safe(function(_, _, down)
    -- The button fires on key down or up depending on the ActionButtonUseKeyDown CVar; react once.
    if down ~= GetCVarBool("ActionButtonUseKeyDown") then return end
    if not ns.Settings:On("targetButton") then return end
    local leg = ns.Route.Next()
    if not leg then
        ns.Print(L["no route."])
        return
    end
    local t = leg.transit
    if t and t.kind ~= "flight" then
        local how = ns.Legs.HearthFirst(leg) and ns.UICommon.ActionText(leg) or ns.Util.RideText(t.kind, t.from.name, t.to.name)
        ns.Print(L["next: %s."]:format(ns.Util.LowerFirst(how)))
        return
    end
    if t and not currentName then
        ns.Print(L["next: the flight master at %s. (Their names are still being read from Questie; try again in a moment.)"]:format(t.from.name))
        return
    end
    if not t and leg.stop.kind == "entrance" then
        ns.Print(L["next: the entrance of %s, nobody to target there."]:format(leg.stop.name))
        return
    end
    if not t and leg.stop.kind == "objective" and not currentName then
        ns.Print(L["next: %s - nothing to target there, look for %s."]:format(leg.stop.name, leg.cand.name or L["it"]))
        return
    end
    if not t and leg.stop.isObject and leg.stop.kind ~= "objective" then
        ns.Print(L["next stop is an object (%s); it cannot be targeted, walk up and click it."]:format(leg.stop.name))
        return
    end
    if pending then
        ns.Print(L["target key updates after combat."])
        return
    end
    if not currentName then return end
    if targetIsCurrent() then
        if ns.Settings:Get("targetNotify") then ns.Print(L["targeted %s"]:format(currentName)) end
    elseif ns.Settings:Get("targetNotify") then
        ns.Print(L["%s is not in range yet."]:format(currentName))
    end
end))

-- Soft targeting ------------------------------------------------------------------------

local SOFT_CVAR = "SoftTargetInteract"
local SOFT_VALUE = "3" -- 3 = enabled for keyboard/mouse and gamepad

local function cvarExists()
    return GetCVar(SOFT_CVAR) ~= nil
end

local function applySoftInteract()
    if not cvarExists() then return end
    local want = ns.Settings:On("softInteract")
    if want then
        local current = GetCVar(SOFT_CVAR)
        if current ~= SOFT_VALUE then
            if QuestRunnerDB.softInteractPrevious == nil then QuestRunnerDB.softInteractPrevious = current end
            SetCVar(SOFT_CVAR, SOFT_VALUE)
            ns.Debug("SoftTargetInteract set to", SOFT_VALUE, "(was " .. tostring(current) .. ")")
        end
    elseif QuestRunnerDB.softInteractPrevious ~= nil then
        SetCVar(SOFT_CVAR, QuestRunnerDB.softInteractPrevious)
        ns.Debug("SoftTargetInteract restored to", QuestRunnerDB.softInteractPrevious)
        QuestRunnerDB.softInteractPrevious = nil
    end
end

ns.On("LOGIN", function()
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if pending then TargetButton.Update() end
    end)
    TargetButton.Update()
    applySoftInteract()
end)
ns.On("ROUTE_UPDATED", TargetButton.Update)
ns.On("FLIGHT_MASTERS_READY", TargetButton.Update) -- after Flights.lua has named the route's nodes
ns.On("SETTING_CHANGED", function(key)
    TargetButton.Update()
    if ns.Settings:Affects(key, "softInteract") and not InCombatLockdown() then applySoftInteract() end
end)

-- Key binding entry points (Bindings.xml).
function QuestRunner_Replan()
    ns.Route.Replan("key binding")
end

function QuestRunner_ToggleList()
    ns.Tracker.Toggle()
end
