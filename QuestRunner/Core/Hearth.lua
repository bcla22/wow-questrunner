-- Hearthstone availability and location. The location is learned, never guessed: when you bind
-- at an innkeeper, and when you arrive somewhere by hearthstone.
local _, ns = ...

local Hearth = {}
ns.Hearth = Hearth

local HEARTHSTONE_ITEM = 6948
local HEARTHSTONE_SPELL = 8690

local GetItemCooldown = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount

local function record(reason)
    local x, y, inst = ns.HBD:GetPlayerWorldPosition()
    if not x then return end
    QuestRunnerCharDB.hearth = { bind = GetBindLocation(), x = x, y = y, inst = inst }
    ns.Debug("hearth location learned (" .. reason .. "):", GetBindLocation())
end

---@return table? {x, y, inst} when the hearthstone can be used now
---@return string? why it cannot
function Hearth.GetUsable()
    if not ns.Settings:Get("useHearth") then return nil, "off in settings" end
    local h = QuestRunnerCharDB and QuestRunnerCharDB.hearth
    if not h then return nil, "location not learned yet (bind at an inn or hearth once)" end
    if h.bind ~= GetBindLocation() then return nil, "bound somewhere new; hearth once to learn it" end
    if (GetItemCount(HEARTHSTONE_ITEM) or 0) == 0 then return nil, "no hearthstone in bags" end
    local start, duration = GetItemCooldown(HEARTHSTONE_ITEM)
    if start and start > 0 and duration and duration > 1.5 and (start + duration - GetTime()) > 0 then
        return nil, ("on cooldown (%d min)"):format(math.ceil((start + duration - GetTime()) / 60))
    end
    return h
end

local pendingArrival = nil

ns.RegisterEvent("HEARTHSTONE_BOUND", function()
    ns.After(0.5, function() record("bound") end)
end)

ns.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
    if unit ~= "player" or spellID ~= HEARTHSTONE_SPELL then return end
    pendingArrival = GetTime()
    -- Same continent: no loading screen, position settles within a second or two.
    ns.After(3, function()
        if pendingArrival then
            pendingArrival = nil
            record("arrived")
            ns.Fire("HEARTH_USED")
        end
    end)
end)

ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    if pendingArrival and GetTime() - pendingArrival < 180 then
        pendingArrival = nil
        ns.After(2, function()
            record("arrived")
            ns.Fire("HEARTH_USED")
        end)
    end
end)
