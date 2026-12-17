-- The hearth location is learned (binding, or arriving by hearthstone), never guessed.
local _, ns = ...
local L = ns.L

local Hearth = {}
ns.Hearth = Hearth

local HEARTHSTONE_ITEM = 6948
local HEARTHSTONE_SPELL = 8690
-- Marks a place learned by seeing the teleport. Places saved without it may be where the player left from.
local RECORD_VERSION = 2
local ARRIVAL_YARDS = 100 -- further than anyone rides between two checks
local CHECK_EVERY = 0.5 -- seconds
local MAX_CHECKS = 60 / CHECK_EVERY -- give up after a minute

local GetItemCooldown = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount

local function record(reason)
    local x, y, inst = ns.HBD:GetPlayerWorldPosition()
    if not x then return end
    QuestRunnerCharDB.hearth = { bind = GetBindLocation(), x = x, y = y, inst = inst, version = RECORD_VERSION }
    ns.Debug("hearth location learned (" .. reason .. "):", GetBindLocation())
end

---@return table? {x, y, inst} when the hearthstone can be used now
---@return string? why it cannot
function Hearth.GetUsable()
    if not ns.Settings:Get("useHearth") then return nil, L["off in settings"] end
    local h = QuestRunnerCharDB and QuestRunnerCharDB.hearth
    if not h then return nil, L["location not learned yet (bind at an inn or hearth once)"] end
    if h.bind ~= GetBindLocation() then return nil, L["bound somewhere new; hearth once to learn it"] end
    if (GetItemCount(HEARTHSTONE_ITEM) or 0) == 0 then return nil, L["no hearthstone in bags"] end
    local start, duration = GetItemCooldown(HEARTHSTONE_ITEM)
    if start and start > 0 and duration and duration > 1.5 and (start + duration - GetTime()) > 0 then
        return nil, L["on cooldown (%d min)"]:format(math.ceil((start + duration - GetTime()) / 60))
    end
    return h
end

function Hearth.DropOutdated()
    local h = QuestRunnerCharDB.hearth
    if not h or h.version == RECORD_VERSION then return end
    QuestRunnerCharDB.hearth = nil
    ns.Print(L["the saved place of your hearthstone could be wrong, so it was cleared. Use your hearthstone once, or bind at an inn, so the route knows where it takes you."])
end
ns.On("LOGIN", Hearth.DropOutdated)

ns.RegisterEvent("HEARTHSTONE_BOUND", function()
    ns.After(0.5, function() record("bound") end)
end)

local arrival -- ticker waiting for the teleport

-- The cast succeeds before the teleport, by any amount of time when there is a loading screen, so
-- the place is only learned once the position has jumped.
ns.RegisterPlayerEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, _, _, spellID)
    if spellID ~= HEARTHSTONE_SPELL then return end
    if arrival then arrival:Cancel() end
    local lastX, lastY, lastInst = ns.HBD:GetPlayerWorldPosition()
    local checks = 0
    arrival = ns.NewTicker(CHECK_EVERY, function()
        checks = checks + 1
        local x, y, inst = ns.HBD:GetPlayerWorldPosition()
        -- No last position: the hearth was cast inside an instance.
        local jumped = x and (not lastX or inst ~= lastInst
            or (x - lastX) ^ 2 + (y - lastY) ^ 2 > ARRIVAL_YARDS ^ 2)
        if x then lastX, lastY, lastInst = x, y, inst end
        if not jumped and checks < MAX_CHECKS then return end
        arrival:Cancel()
        arrival = nil
        -- Never jumped: hearthed from close to home, where nothing new can be told.
        if jumped then record("arrived") end
        ns.Fire("HEARTH_USED")
    end)
end)
