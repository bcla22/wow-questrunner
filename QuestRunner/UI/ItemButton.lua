-- Quest item button: when the next stop's quest has an item to use (the quest log's item button,
-- "use the torch on the hut"), a secure button for that item appears beside the tracker. It can be
-- bound to a key (Key Bindings > AddOns > QuestRunner) and dragged with Shift held.
--
-- Secure buttons can't change, show, hide or move in combat, so updates wait for combat to end.
-- Cooldown and range colouring are not protected and keep updating.
local _, ns = ...

local ItemButton = {}
ns.ItemButton = ItemButton

_G["BINDING_NAME_CLICK QuestRunnerItemButton:LeftButton"] = "Use the quest item for the next stop"

local SIZE = 36

local button
local pending = false
local current -- { link, icon, logIndex, itemID, questID, title }

local function S() return ns.Settings end

local function savePosition(self)
    local point, _, relPoint, x, y = self:GetPoint(1)
    QuestRunnerDB.ui.itemButton = { point, relPoint, x, y }
end

-- Default place: just left of the tracker's top, in absolute coordinates. Anchoring a secure
-- button to the tracker would make the tracker itself protected in combat.
local function placeDefault(f)
    f:ClearAllPoints()
    local tracker = _G.QuestRunnerTracker
    local l, t = tracker and tracker:GetLeft(), tracker and tracker:GetTop()
    if l and t then
        f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", l - 6, t)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", -300, 0)
    end
end

local function create()
    local f = CreateFrame("Button", "QuestRunnerItemButton", UIParent, "SecureActionButtonTemplate")
    f:SetSize(SIZE, SIZE)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForClicks("AnyUp", "AnyDown")
    f:RegisterForDrag("LeftButton")
    f:SetAttribute("type", "item")

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetAllPoints()
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.border = f:CreateTexture(nil, "BACKGROUND")
    f.border:SetPoint("TOPLEFT", -2, 2)
    f.border:SetPoint("BOTTOMRIGHT", 2, -2)
    f.border:SetColorTexture(0, 0, 0, 0.8)
    f:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    f:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    f.cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.cooldown:SetAllPoints()
    f.hotkey = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
    f.hotkey:SetPoint("TOPRIGHT", -2, -2)

    local pos = QuestRunnerDB.ui.itemButton
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else placeDefault(f) end

    f:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition(self)
    end)
    f:SetScript("OnEnter", function(self)
        if not current then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if current.link and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, current.link)
        end
        GameTooltip:AddLine("QuestRunner: for " .. current.title, 1, 0.62, 0.25, true)
        GameTooltip:AddLine("Shift-drag: move", 0.5, 1, 0.5)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)

    local elapsed = 0
    f:SetScript("OnUpdate", ns.SafeUpdate(function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.2 or not current then return end
        elapsed = 0
        local i = current.logIndex
        if GetQuestLogSpecialItemCooldown then
            local start, duration, enable = GetQuestLogSpecialItemCooldown(i)
            if start and duration then
                if CooldownFrame_Set then CooldownFrame_Set(self.cooldown, start, duration, enable)
                else self.cooldown:SetCooldown(start, duration) end
            end
        end
        if IsQuestLogSpecialItemInRange then
            local inRange = IsQuestLogSpecialItemInRange(i)
            if inRange == 0 then self.icon:SetVertexColor(1, 0.3, 0.3) else self.icon:SetVertexColor(1, 1, 1) end
        end
    end))
    f:Hide()
    return f
end

---The quest item the next stop needs, or nil.
function ItemButton.Find()
    local leg = ns.Route.Next()
    if not leg then return nil end
    local st = leg.stop
    local quests = {}
    if st.kind == "objective" then quests[1] = st.quest end
    for _, q in ipairs(st.quests) do quests[#quests + 1] = q end
    for _, q in ipairs(quests) do
        local item = ns.QuestLog.SpecialItem(q.questID)
        if item then
            item.questID, item.title = q.questID, q.title
            return item
        end
    end
    return nil
end

local function bindingText()
    local key = GetBindingKey and GetBindingKey("CLICK QuestRunnerItemButton:LeftButton")
    if not key then return "" end
    return GetBindingText and GetBindingText(key, "KEY_", true) or key
end

function ItemButton.Update()
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local item = S():On("itemButton") and ItemButton.Find() or nil
    current = item
    if not item then
        if button then
            button:SetAttribute("item", nil)
            button:Hide()
        end
        return
    end
    button = button or create()
    button:SetAttribute("item", item.itemID and ("item:" .. item.itemID) or item.link)
    button.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    button.hotkey:SetText(bindingText())
    button:Show()
end

local throttled = ns.Throttle(0.5, function() ItemButton.Update() end)

ns.On("LOGIN", function()
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if pending then ItemButton.Update() end
    end)
    ns.RegisterEvent("QUEST_LOG_UPDATE", throttled)
    ns.RegisterEvent("UPDATE_BINDINGS", throttled)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", throttled)
    ItemButton.Update()
end)
ns.On("ROUTE_UPDATED", throttled)
ns.On("SETTING_CHANGED", function(key)
    if key == "itemButton" or key == "enabled" or key == "*" then ItemButton.Update() end
end)
