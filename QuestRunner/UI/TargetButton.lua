-- "Target next turn-in" key (a hidden secure /targetexact button, so updates wait for combat to
-- end) and the optional Interact-key soft-targeting CVar. /targetexact needs the name the client
-- shows: the one learned when the NPC was seen (UI/Units.lua), else Questie's.
local _, ns = ...

local TargetButton = {}
ns.TargetButton = TargetButton

BINDING_HEADER_QUESTRUNNER = "QuestRunner"
_G["BINDING_NAME_CLICK QuestRunnerTargetButton:LeftButton"] = "Target next turn-in NPC (or objective mob)"
BINDING_NAME_QUESTRUNNER_REPLAN = "Re-plan route"
BINDING_NAME_QUESTRUNNER_LIST = "Show / hide turn-in tracker"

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
            currentName = nil -- boats and zeppelins: nobody to target
        elseif leg.stop.kind == "objective" then
            if not leg.cand.isObject then -- the mob most common in the area
                currentName, currentId = leg.cand.name, leg.cand.id
            end
        elseif leg.stop.kind == "entrance" then
            currentName = nil -- a dungeon's entrance: nobody to target
        elseif not leg.stop.isObject then
            currentName = leg.stop.name
            currentId = leg.cand and leg.cand.kind == "npc" and leg.cand.id or nil
        end
    end
    local Units = ns.Units
    if Units then
        wipe(Units.targetIds)
        if currentId and currentName then Units.targetIds[currentId] = currentName end
        currentName = currentName and Units.TargetName(currentId, currentName)
    end
    if currentName then text = "/targetexact " .. currentName end
    button:SetAttribute("macrotext", text)
end

-- Whether the target is the unit the key aims at: by NPC id when the GUID can be read, else by name.
local function targetIsCurrent()
    if not UnitExists("target") then return false end
    -- An id match settles it; otherwise compare names, since /targetexact picks any NPC of that name
    -- (an area's mobs often share a name across several NPC ids).
    local id = ns.UnitNpcId("target")
    if id and currentId and id == currentId then return true end
    local name = UnitName("target")
    if issecretvalue and issecretvalue(name) then return false end
    return name == currentName
end

button:SetScript("PostClick", function(_, _, down)
    -- The button fires on key down or up depending on the ActionButtonUseKeyDown CVar; react once.
    if down ~= GetCVarBool("ActionButtonUseKeyDown") then return end
    if not ns.Settings:On("targetButton") then return end
    local leg = ns.Route.Next()
    if not leg then
        ns.Print("no route.")
        return
    end
    local t = leg.transit
    if t and t.kind ~= "flight" then
        ns.Print(("next: take the %s at %s to %s."):format(t.kind, t.from.name, t.to.name))
        return
    end
    if t and not currentName then
        ns.Print(("next: the flight master at %s. (Their names are still being read from Questie; try again in a moment.)"):format(t.from.name))
        return
    end
    if not t and leg.stop.kind == "entrance" then
        ns.Print(("next: the entrance of %s, nobody to target there."):format(leg.stop.name))
        return
    end
    if not t and leg.stop.kind == "objective" and not currentName then
        ns.Print(("next: %s - nothing to target there, look for %s."):format(leg.stop.name, leg.cand.name or "it"))
        return
    end
    if not t and leg.stop.isObject and leg.stop.kind ~= "objective" then
        ns.Print(("next stop is an object (%s); it cannot be targeted, walk up and click it."):format(leg.stop.name))
        return
    end
    if pending then
        ns.Print("target key updates after combat.")
        return
    end
    if targetIsCurrent() then
        if ns.Settings:Get("targetNotify") then ns.Print("targeted", currentName) end
    elseif ns.Settings:Get("targetNotify") then
        ns.Print(currentName, "is not in range yet.")
    end
end)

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
ns.On("SETTING_CHANGED", function(key)
    TargetButton.Update()
    if key == "softInteract" or key == "enabled" or key == "*" then
        if not InCombatLockdown() then applySoftInteract() end
    end
end)

-- Key binding entry points (Bindings.xml).
function QuestRunner_Replan()
    ns.Route.Plan("key binding")
end

function QuestRunner_ToggleList()
    ns.Tracker.Toggle()
end
