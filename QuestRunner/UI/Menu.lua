-- Right-click menus: one for a route stop (tracker rows, map pins), one for a quest (tracker quest
-- rows), one for each tracker note about quests left out (tick them, open them, restore them), and
-- one for the route itself (tracker title, minimap button), which also starts and stops preparing
-- for a dungeon (Core/Goal.lua). Uses the client's MenuUtil when it has one, else the older
-- UIDropDownMenu. Menus are described as plain item lists, so both back ends draw the same thing:
--   { text, func, title = bool, divider = bool, checked = fn|nil, radio = bool, disabled = bool, sub = {items} }
local _, ns = ...

local Menu = {}
ns.Menu = Menu

local dropdown

local function chatSend(text, channel)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then send(text, channel) end
end

local function groupChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

---Posts the route to party or raid chat: stop names in order and the time it takes.
function Menu.Announce()
    local r = ns.Route.current
    local channel = groupChannel()
    if not channel then ns.Print("you are not in a group."); return end
    if not r or #r.legs == 0 then ns.Print("no route to announce."); return end
    local text = ("QuestRunner: %d stops, ~%s:"):format(#r.legs, ns.Util.Duration(ns.Route.RemainingTime()))
    for i, leg in ipairs(r.legs) do
        local st = leg.stop
        local part = (" %d. %s"):format(i, st.name)
        if st.kind ~= "objective" and #st.quests > 1 then part = part .. (" (%d)"):format(#st.quests) end
        if #text + #part > 240 then text = text .. " ..."; break end
        text = text .. part
    end
    chatSend(text, channel)
end

---Opens the world map at a point.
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

---The "Prepare for a dungeon" submenu: dungeons near your level, lowest level range first, each
---with its level range and the quests you can take for it ("The Deadmines (17-22): 4 quests").
---Each is a checkbox, so several can be picked; with two or more, the order of their entrances
---(the dungeonOrder setting) and a way to stop for all of them.
function Menu.DungeonItems()
    local Goal, S = ns.Goal, ns.Settings
    local items = {}
    local g = Goal.Get()
    if not (ns.QuestData.ready and ns.QuestData.DungeonQuestsReady()) then
        items[#items + 1] = { text = "Reading Questie's quests; try again in a moment", disabled = true, func = function() end }
    else
        local list = Goal.ListDungeons()
        if #list == 0 then
            items[#items + 1] = { text = "No dungeon has quests you can take right now", disabled = true, func = function() end }
        end
        for _, e in ipairs(list) do
            local label = e.range and ("%s (%s)"):format(e.name, e.range) or e.name
            local areaId = e.areaId
            if e.total > 0 or Goal.Has(areaId) then
                items[#items + 1] = { text = ("%s: %s"):format(label, ns.Util.Plural(e.total, "quest")),
                    checked = function() return Goal.Has(areaId) end,
                    func = function() Goal.Toggle(areaId) end }
            else
                items[#items + 1] = { text = ("%s: %s"):format(label, e.reason), disabled = true, func = function() end }
            end
        end
    end
    if g then
        items[#items + 1] = { divider = true }
        if #g.list > 1 then
            items[#items + 1] = { text = "Order of the entrances", sub = {
                { text = "The order you picked them", radio = true,
                    checked = function() return S:Get("dungeonOrder") == "picked" end,
                    func = function() S:Set("dungeonOrder", "picked") end },
                { text = "Whichever is fastest", radio = true,
                    checked = function() return S:Get("dungeonOrder") == "fastest" end,
                    func = function() S:Set("dungeonOrder", "fastest") end },
            } }
            items[#items + 1] = { text = "Stop preparing for all of them", func = function() Goal.Clear() end }
        else
            items[#items + 1] = { text = "Stop preparing for " .. (Goal.Name(g.list[1]) or "the dungeon"),
                func = function() Goal.Clear() end }
        end
    end
    return items
end

function Menu.RouteItems()
    local S = ns.Settings
    local items = {
        { text = "QuestRunner", title = true },
        { text = "Re-plan the route now", func = function() ns.Route.Plan("menu") end },
        { text = "Open quest objectives", sub = {
            { text = "Off (turn-ins only)", radio = true, checked = function() return S:Get("objectives") == "off" end,
                func = function() S:Set("objectives", "off") end },
            { text = "Along the way", radio = true, checked = function() return S:Get("objectives") == "along" end,
                func = function() S:Set("objectives", "along") end },
            { text = "All open quests", radio = true, checked = function() return S:Get("objectives") == "all" end,
                func = function() S:Set("objectives", "all") end },
        } },
        { text = "Prepare for a dungeon", sub = Menu.DungeonItems() },
        { text = "Compact tracker", checked = function() return S:Get("trackerCompact") end,
            func = function() S:Set("trackerCompact", not S:Get("trackerCompact")) end },
        { text = "Lock tracker", checked = function() return S:Get("trackerLocked") end,
            func = function() S:Set("trackerLocked", not S:Get("trackerLocked")) end },
    }
    if ns.Route.HasSkipped() then
        local n = 0
        for _ in pairs(ns.Route.userSkipped) do n = n + 1 end
        items[#items + 1] = { text = ("Restore %s you skipped"):format(ns.Util.Plural(n, "quest")), func = ns.Route.Unskip }
    end
    if groupChannel() then items[#items + 1] = { text = "Announce the route to your group", func = Menu.Announce } end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = S:Get("tracker") and "Hide the tracker" or "Show the tracker", func = ns.Tracker.Toggle }
    items[#items + 1] = { text = "Settings", func = function() ns.SettingsPanel.Open() end }
    return items
end

function Menu.StopItems(leg, index)
    local st = leg.stop
    local items = { { text = ("%d. %s"):format(index, st.name), title = true } }
    -- Not a dungeon entrance: it always waits for every other stop, so it can't go next.
    if index > 1 and st.kind ~= "entrance" then
        items[#items + 1] = { text = "Go here next", func = function() ns.Route.SetNext(st.key) end }
    end
    local skipText
    if st.kind == "objective" then
        skipText = "Skip this quest for now: " .. st.quest.title
    elseif st.kind == "pickup" then
        skipText = ("Skip this pickup for now (%s)"):format(ns.Util.Plural(#st.pickups, "quest"))
    elseif st.kind ~= "entrance" then
        skipText = ("Skip this stop for now (%s)"):format(ns.Util.Plural(#st.quests + #(st.pickups or {}), "quest"))
    end
    if skipText then items[#items + 1] = { text = skipText, func = function() ns.Route.Skip(st) end } end
    for _, area in ipairs(st.goalAreas or {}) do
        local name = ns.Goal.Name(area)
        if name and ns.Goal.Has(area) then
            items[#items + 1] = { text = "Stop preparing for " .. name, func = function() ns.Goal.Remove(area) end }
        end
    end
    if leg.cand.map then
        items[#items + 1] = { text = "Show on the world map", func = function() Menu.ShowOnMap(leg.cand) end }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = "Route", sub = Menu.RouteItems() }
    return items
end

---Options for one quest: open it in the quest log, tick it, skip it or bring it back.
function Menu.QuestItems(q, withTitle)
    local items = {}
    if withTitle ~= false then items[1] = { text = q.title, title = true } end
    items[#items + 1] = { text = "Show in the quest log", func = function() ns.UICommon.OpenQuest(q.questID) end }
    local QL = ns.QuestLog
    if QL.InLog(q.questID) and not QL.IsTracked(q.questID) then
        items[#items + 1] = { text = "Tick it (bring it into the route)", func = function() ns.UICommon.TickQuest(q) end }
    end
    if ns.Route.userSkipped[q.questID] then
        items[#items + 1] = { text = "Bring it back into the route", func = function() ns.Route.UnskipQuest(q.questID) end }
    elseif ns.Route.StopOf(q.questID) then
        items[#items + 1] = { text = "Skip this quest for now", func = function() ns.Route.SkipQuest(q.questID, q.title) end }
    end
    return items
end

---Options for a tracker note: one submenu per quest it is about, plus an action for all of them.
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

---Opens a menu of items at the cursor.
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
    ns.Print("this client has no menus; use /qr commands instead.")
    return false
end

function Menu.OpenStop(owner, leg, index)
    return Menu.Open(owner, Menu.StopItems(leg, index))
end

function Menu.OpenRoute(owner)
    return Menu.Open(owner, Menu.RouteItems())
end
