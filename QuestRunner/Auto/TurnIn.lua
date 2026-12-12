-- Auto turn-in. You still open the NPC (a real key press or click is required by the game); from
-- there this selects the ready quests, completes them and picks a reward by the chosen rule.
-- Flow and safety lists follow Questie's AutoQuesting.
local _, ns = ...

local TurnIn = {}
ns.TurnIn = TurnIn

local S
local attempted = {}      -- questID -> true during one conversation, so a failing quest is not retried in a loop
local sessionActive = true

local MODIFIERS = {
    shift = IsShiftKeyDown, ctrl = IsControlKeyDown, alt = IsAltKeyDown,
    none = function() return false end,
}

local function enabled()
    if not S:On("autoTurnIn") then return false end
    if MODIFIERS[S:Get("skipModifier")]() then
        sessionActive = false
        return false
    end
    return sessionActive
end

local function npcAllowed(unit)
    local guid = UnitGUID(unit)
    if issecretvalue and issecretvalue(guid) then return false end
    if guid then
        local kind, _, _, _, _, id = strsplit("-", guid)
        if (kind == "Creature" or kind == "Vehicle") and ns.Data.disallowedNPCs[tonumber(id)] then return false end
    end
    return true
end

local function questAllowed(questID, isComplete)
    if not questID or questID <= 0 then return isComplete and S:Get("autoTurnInScope") == "any" end
    if ns.Data.disallowedQuests[questID] then return false end
    if attempted[questID] then return false end
    if S:Get("autoTurnInScope") == "route" then
        return ns.Route.QuestSet()[questID] and true or false
    end
    return isComplete and true or false
end

-- Gossip window (NPC with chat options).
local function onGossipShow()
    if not enabled() or not npcAllowed("npc") then return end
    if C_GossipInfo and C_GossipInfo.GetActiveQuests then
        for _, q in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
            if q.isComplete and questAllowed(q.questID, q.isComplete) then
                attempted[q.questID] = true
                C_GossipInfo.SelectActiveQuest(q.questID)
                return
            end
        end
    elseif GetGossipActiveQuests then
        -- Legacy API: title, level, isTrivial, isComplete, ... per quest; no IDs.
        local info = { GetGossipActiveQuests() }
        local stride = 6
        for i = 1, #info, stride do
            if info[i + 3] and S:Get("autoTurnInScope") == "any" then
                SelectGossipActiveQuest((i - 1) / stride + 1)
                return
            end
        end
    end
end

-- Quest greeting window (NPC with only a quest list).
local function onQuestGreeting()
    if not enabled() or not npcAllowed("npc") then return end
    for i = 1, GetNumActiveQuests() do
        local _, isComplete = GetActiveTitle(i)
        local questID = GetActiveQuestID and GetActiveQuestID(i) or 0
        if isComplete and questAllowed(questID, isComplete) then
            attempted[questID] = true
            SelectActiveQuest(i)
            return
        end
    end
end

local function onQuestProgress()
    if not enabled() or not npcAllowed("questnpc") then return end
    local questID = GetQuestID()
    if not IsQuestCompletable() then return end
    if not questAllowed(questID, true) and not attempted[questID] then return end
    if ns.Data.disallowedQuests[questID] then return end
    if (GetQuestMoneyToGet and GetQuestMoneyToGet() or 0) > 0 then
        ns.Print("not auto-completing a quest that costs money.")
        return
    end
    attempted[questID] = true
    CompleteQuest()
end

-- Reward choice -------------------------------------------------------------------------

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

-- Item info: the old globals where the client has them, else C_Item (WoW Forever has only C_Item).
local function getItemInfo(link)
    local fn = GetItemInfo or (C_Item and C_Item.GetItemInfo)
    if not fn then return nil end
    return fn(link)
end

local function itemLevel(link)
    local detailed = GetDetailedItemLevelInfo or (C_Item and C_Item.GetDetailedItemLevelInfo)
    if detailed then
        local l = detailed(link)
        if l then return l end
    end
    return (select(4, getItemInfo(link)))
end

local function money(c)
    return GetCoinTextureString and GetCoinTextureString(c) or (tostring(c) .. "c")
end

---@return number? choice index, string? note; nil choice + "wait" means item info is still loading
local function pickReward(n, rule)
    local best, bestValue, bestUp, bestGain = nil, -1, nil, 0
    for i = 1, n do
        local link = GetQuestItemLink("choice", i)
        local _, _, count, _, isUsable = GetQuestItemInfo("choice", i)
        if not link then return nil, "wait" end
        local _, _, _, _, _, _, _, _, equipLoc, _, sellPrice = getItemInfo(link)
        if sellPrice == nil then return nil, "wait" end
        local value = sellPrice * math.max(count or 1, 1)
        if value > bestValue then best, bestValue = i, value end
        if rule == "upgrade" and isUsable ~= false and SLOTS[equipLoc] then
            local ilvl = itemLevel(link) or 0
            local worst
            for _, slot in ipairs(SLOTS[equipLoc]) do
                local eq = GetInventoryItemLink("player", slot)
                local l = eq and (itemLevel(eq) or 0) or 0
                if not worst or l < worst then worst = l end
            end
            local gain = ilvl - (worst or 0)
            if gain > bestGain then bestUp, bestGain = i, gain end
        end
    end
    if bestUp then return bestUp, ("upgrade, +%d item level"):format(bestGain) end
    return best, "sells for " .. money(bestValue)
end

local function onQuestComplete(retry)
    if not enabled() or not npcAllowed("questnpc") then return end
    local questID = GetQuestID()
    if ns.Data.disallowedQuests[questID] then return end
    if not attempted[questID] and not questAllowed(questID, true) then return end
    local n = GetNumQuestChoices()
    if n <= 1 then
        GetQuestReward(n)
        return
    end
    local rule = S:Get("rewardRule")
    if rule == "manual" then return end
    local choice, note = pickReward(n, rule)
    if not choice then
        retry = (retry or 0) + 1
        if note == "wait" and retry <= 6 then
            ns.After(0.3, function()
                if QuestFrameRewardPanel and QuestFrameRewardPanel:IsVisible() and GetQuestID() == questID then
                    onQuestComplete(retry)
                end
            end)
        else
            ns.Print("could not read reward info; choose the reward yourself.")
        end
        return
    end
    local link = GetQuestItemLink("choice", choice)
    ns.Print(("reward: %s (%s)"):format(link or ("#" .. choice), note))
    GetQuestReward(choice)
end

-- Conversation lifecycle ------------------------------------------------------------------

local function windowsClosed()
    local function open(f) return f and f:IsVisible() end
    return not (open(GossipFrame) or open(QuestFrame) or open(ImmersionFrame))
end

local function onClosed()
    ns.After(0.5, function()
        if windowsClosed() then
            wipe(attempted)
            sessionActive = true
        end
    end)
end

local warned = false
local function warnQuestie()
    if warned or not S:On("autoTurnIn") or not S:Get("questieWarn") then return end
    if Questie and Questie.db and Questie.db.profile and Questie.db.profile.autocomplete then
        warned = true
        ns.Print("Questie's auto-complete is also on; both will try to turn in. Turn one off (or disable this warning in /qr config).")
    end
end

ns.On("INIT", function() S = ns.Settings end)
ns.On("LOGIN", function()
    ns.RegisterEvent("GOSSIP_SHOW", onGossipShow)
    ns.RegisterEvent("QUEST_GREETING", onQuestGreeting)
    ns.RegisterEvent("QUEST_PROGRESS", onQuestProgress)
    ns.RegisterEvent("QUEST_COMPLETE", function() onQuestComplete() end)
    ns.RegisterEvent("GOSSIP_CLOSED", onClosed)
    ns.RegisterEvent("QUEST_FINISHED", onClosed)
    ns.After(6, warnQuestie)
end)
ns.On("SETTING_CHANGED", function(key)
    if key == "autoTurnIn" or key == "questieWarn" then warned = false; warnQuestie() end
end)
