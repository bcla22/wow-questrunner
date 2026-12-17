-- Right-click menus. Uses the client's MenuUtil, else the older UIDropDownMenu; both draw the same
-- plain item lists:
--   { text, func, title = bool, divider = bool, checked = fn|nil, radio = bool, disabled = bool, sub = {items} }
local _, ns = ...
local L = ns.L

local Menu = {}
ns.Menu = Menu

local dropdown
local function noop() end

local function chatSend(text, channel)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then send(text, channel) end
end

local function groupChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

function Menu.Announce()
    local r = ns.Route.current
    local channel = groupChannel()
    if not channel then ns.Print(L["you are not in a group."]); return end
    if not r or #r.legs == 0 then ns.Print(L["no route to announce."]); return end
    local text = L["QuestRunner: %s, ~%s:"]:format(ns.Util.Plural(#r.legs, "stop"), ns.Util.Duration(ns.Route.RemainingTime()))
    for i, leg in ipairs(r.legs) do
        local st = leg.stop
        local part = (" %d. %s"):format(i, st.name)
        if st.kind ~= "objective" and #st.quests > 1 then part = part .. (" (%d)"):format(#st.quests) end
        if #text + #part > 240 then text = text .. " ..."; break end
        text = text .. part
    end
    chatSend(text, channel)
end

function Menu.ShowOnMap(c)
    if not (c and c.map) then return end
    if OpenWorldMap then
        OpenWorldMap(c.map)
    elseif WorldMapFrame then
        if not WorldMapFrame:IsShown() and ToggleWorldMap then ToggleWorldMap() end
        if WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(c.map) end
    end
end

-- Menu contents ---------------------------------------------------------------------------

-- Radio items for a setting's values ({ value, label }).
local function settingRadios(key, values)
    local S = ns.Settings
    local items = {}
    for _, v in ipairs(values) do
        items[#items + 1] = { text = v.label, radio = true,
            checked = function() return S:Get(key) == v.value end, func = function() S:Set(key, v.value) end }
    end
    return items
end

function Menu.DungeonItems()
    local Goal, S = ns.Goal, ns.Settings
    local items = {}
    local g = Goal.Get()
    if not (ns.QuestData.ready and ns.QuestData.DungeonQuestsReady()) then
        items[#items + 1] = { text = L["Reading Questie's quests; try again in a moment"], disabled = true, func = noop }
    else
        local list = Goal.ListDungeons()
        if #list == 0 then
            items[#items + 1] = { text = L["No dungeon has quests you can take right now"], disabled = true, func = noop }
        end
        for _, e in ipairs(list) do
            local label = e.label
            local areaId = e.areaId
            if e.total > 0 or Goal.Has(areaId) then
                items[#items + 1] = { text = ("%s: %s"):format(label, ns.Util.Plural(e.total, "quest")),
                    checked = function() return Goal.Has(areaId) end,
                    func = function() Goal.Toggle(areaId) end }
            else
                items[#items + 1] = { text = ("%s: %s"):format(label, e.reason), disabled = true, func = noop }
            end
        end
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = L["Only dungeon quests"],
        checked = function() return S:Get("dungeonOnly") end,
        func = function() S:Set("dungeonOnly", not S:Get("dungeonOnly")) end }
    if g then
        if #g.list > 1 then
            items[#items + 1] = { text = L["Order of the entrances"],
                sub = settingRadios("dungeonOrder", S.byKey.dungeonOrder.choices) }
        end
        items[#items + 1] = { func = function() Goal.Clear() end, text = #g.list > 1 and L["Stop preparing for all of them"]
            or L["Stop preparing for %s"]:format(Goal.Name(g.list[1]) or L["the dungeon"]) }
    end
    return items
end

function Menu.ZoneItems()
    local Zone, S = ns.Zone, ns.Settings
    local items = {}
    local z = Zone.Get()
    if not (ns.QuestData.ready and ns.QuestData.AllZoneQuests()) then
        items[#items + 1] = { text = L["Reading Questie's quests; try again in a moment"], disabled = true, func = noop }
    else
        local shown = 0
        for _, e in ipairs(Zone.List()) do
            local map = e.map
            local current = z and z.map == map
            if e.here or current or shown < Zone.LIST_MAX then
                if not (e.here or current) then shown = shown + 1 end
                local text = ("%s: %s"):format(Zone.Label(e), ns.Util.Plural(e.total, "quest"))
                if e.here then text = L["Here: %s"]:format(text) end
                if e.total > 0 or current then
                    items[#items + 1] = { text = text, func = function() Zone.Toggle(map) end,
                        checked = function() local g = Zone.Get(); return g ~= nil and g.map == map end }
                else
                    items[#items + 1] = { text = text, disabled = true, func = noop }
                end
            end
        end
        if #items == 0 then
            items[#items + 1] = { text = L["No zone has quests in your level range"], disabled = true, func = noop }
        end
    end
    items[#items + 1] = { divider = true }
    local above = {}
    local def = S.byKey.zoneAbove
    for n = def.min, def.max do above[#above + 1] = { value = n, label = n == 0 and L["Up to your level"] or L["Up to %d above yours"]:format(n) } end
    items[#items + 1] = { text = L["Quest levels above yours"], sub = settingRadios("zoneAbove", above) }
    items[#items + 1] = { text = L["Quest levels below yours"], sub = settingRadios("zoneBelow", S.byKey.zoneBelow.choices) }
    items[#items + 1] = { text = L["Only quests given in this zone"],
        checked = function() return S:Get("zoneOnly") end,
        func = function() S:Set("zoneOnly", not S:Get("zoneOnly")) end }
    if z then
        items[#items + 1] = { text = L["Stop questing in %s"]:format(Zone.Name(z.map)), func = function() Zone.Stop() end }
    end
    return items
end

function Menu.RouteItems()
    local S = ns.Settings
    local items = {
        { text = "QuestRunner", title = true },
        { text = L["Re-plan the route now"], func = function() ns.Route.Replan("menu") end },
        { text = L["Open quest objectives"], sub = settingRadios("objectives", S.byKey.objectives.choices) },
        { text = L["Only stops in the zone you're in"], checked = function() return S:Get("currentZoneOnly") end,
            func = function() S:Set("currentZoneOnly", not S:Get("currentZoneOnly")) end },
        { text = L["Quest in a zone"], sub = Menu.ZoneItems() },
        { text = L["Prepare for a dungeon"], sub = Menu.DungeonItems() },
        { text = L["Compact tracker"], checked = function() return S:Get("trackerCompact") end,
            func = function() S:Set("trackerCompact", not S:Get("trackerCompact")) end },
        { text = L["Lock tracker"], checked = function() return S:Get("trackerLocked") end,
            func = function() S:Set("trackerLocked", not S:Get("trackerLocked")) end },
    }
    if ns.Route.HasSkipped() then
        local n = 0
        for _ in pairs(ns.Route.userSkipped) do n = n + 1 end
        items[#items + 1] = { text = L["Restore %s you skipped"]:format(ns.Util.Plural(n, "quest")), func = ns.Route.Unskip }
    end
    if groupChannel() then items[#items + 1] = { text = L["Announce the route to your group"], func = Menu.Announce } end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = S:Get("tracker") and L["Hide the tracker"] or L["Show the tracker"], func = ns.Tracker.Toggle }
    items[#items + 1] = { text = L["Settings"], func = function() ns.SettingsPanel.Open() end }
    return items
end

function Menu.StopItems(leg, index)
    local st = leg.stop
    local items = { { text = ("%d. %s"):format(index, st.name), title = true } }
    -- Not a dungeon entrance: it always waits for every other stop, so it can't go next.
    if index > 1 and st.kind ~= "entrance" then
        items[#items + 1] = { text = L["Go here next"], func = function() ns.Route.SetNext(st.key) end }
    end
    local skipText
    if st.kind == "objective" then
        skipText = L["Skip this quest for now: %s"]:format(st.quest.title)
    elseif st.kind == "pickup" then
        skipText = L["Skip this pickup for now (%s)"]:format(ns.Util.Plural(#st.pickups, "quest"))
    elseif st.kind ~= "entrance" then
        skipText = L["Skip this stop for now (%s)"]:format(ns.Util.Plural(#st.quests + #(st.pickups or {}), "quest"))
    end
    if skipText then items[#items + 1] = { text = skipText, func = function() ns.Route.Skip(st) end } end
    for _, area in ipairs(st.goalAreas or {}) do
        local name = ns.Goal.Name(area)
        if name and ns.Goal.Has(area) then
            items[#items + 1] = { text = L["Stop preparing for %s"]:format(name), func = function() ns.Goal.Remove(area) end }
        end
    end
    if st.zoneGoal and ns.Zone.Get() then
        items[#items + 1] = { text = L["Stop questing in %s"]:format(st.zoneGoal), func = function() ns.Zone.Stop() end }
    end
    if leg.cand.map then
        items[#items + 1] = { text = L["Show on the world map"], func = function() Menu.ShowOnMap(leg.cand) end }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = L["Route"], sub = Menu.RouteItems() }
    return items
end

function Menu.QuestItems(q, withTitle)
    local items = {}
    if withTitle ~= false then items[1] = { text = q.title, title = true } end
    items[#items + 1] = { text = L["Show in the quest log"], func = function() ns.UICommon.OpenQuest(q.questID) end }
    local QL = ns.QuestLog
    if QL.InLog(q.questID) and not QL.IsTracked(q.questID) then
        items[#items + 1] = { text = L["Tick it (bring it into the route)"], func = function() ns.UICommon.TickQuest(q) end }
    end
    if ns.Route.userSkipped[q.questID] then
        items[#items + 1] = { text = L["Bring it back into the route"], func = function() ns.Route.UnskipQuest(q.questID) end }
    elseif ns.Route.StopOf(q.questID) then
        items[#items + 1] = { text = L["Skip this quest for now"], func = function() ns.Route.SkipQuest(q.questID, q.title) end }
    end
    return items
end

---@param note table { title, quests = { {questID, title} }, all = { text, func }? }
function Menu.NoteItems(note)
    local items = { { text = note.title, title = true } }
    if note.all then items[#items + 1] = note.all end
    for _, q in ipairs(note.quests or {}) do
        items[#items + 1] = { text = q.title, sub = Menu.QuestItems(q, false) }
    end
    return items
end

-- Back ends -------------------------------------------------------------------------------

local function isChecked(item)
    return item.checked and item.checked() and true or false
end

local function buildModern(root, items)
    for _, item in ipairs(items) do
        if item.divider then
            root:CreateDivider()
        elseif item.title then
            root:CreateTitle(item.text)
        elseif item.sub then
            local sub = root:CreateButton(item.text)
            buildModern(sub, item.sub)
        elseif item.radio then
            root:CreateRadio(item.text, function() return isChecked(item) end, function() item.func() end)
        elseif item.checked then
            root:CreateCheckbox(item.text, function() return isChecked(item) end, function() item.func() end)
        else
            local b = root:CreateButton(item.text, function() item.func() end)
            if item.disabled and b.SetEnabled then b:SetEnabled(false) end
        end
    end
end

local function addLegacy(items, level)
    for _, item in ipairs(items) do
        local info = UIDropDownMenu_CreateInfo()
        if item.divider then
            info.text, info.disabled, info.notCheckable = "", true, true
            info.isTitle = true
        elseif item.title then
            info.text, info.isTitle, info.notCheckable = item.text, true, true
        elseif item.sub then
            info.text, info.hasArrow, info.notCheckable, info.menuList = item.text, true, true, item.sub
        else
            info.text = item.text
            info.func = function() item.func(); if CloseDropDownMenus then CloseDropDownMenus() end end
            if item.checked then
                info.checked = isChecked(item)
                info.isNotRadio = not item.radio
            else
                info.notCheckable = true
            end
            info.disabled = item.disabled
        end
        UIDropDownMenu_AddButton(info, level)
    end
end

function Menu.Open(owner, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root) buildModern(root, items) end)
        return true
    end
    if UIDropDownMenu_Initialize and ToggleDropDownMenu then
        dropdown = dropdown or CreateFrame("Frame", "QuestRunnerMenu", UIParent, "UIDropDownMenuTemplate")
        UIDropDownMenu_Initialize(dropdown, function(_, level, menuList)
            addLegacy(menuList or items, level)
        end, "MENU")
        ToggleDropDownMenu(1, nil, dropdown, "cursor", 0, 0)
        return true
    end
    ns.Print(L["this client has no menus; use /qr commands instead."])
    return false
end

function Menu.OpenStop(owner, leg, index)
    return Menu.Open(owner, Menu.StopItems(leg, index))
end

function Menu.OpenRoute(owner)
    return Menu.Open(owner, Menu.RouteItems())
end
