-- A stand-in for the WoW client. Deliberately strict about widgets (an unknown method raises), while
-- missing globals stay nil, since the addon feature-detects them.
-- Returns a constructor: local G, H = Mock() -- G is the addon's global table, H drives the game.

return function()
    local H = {
        now = 1000, timers = {}, frames = {}, prints = {}, errors = {}, banners = {}, sounds = {},
        chat = {}, combat = false, group = nil, units = {}, plates = {}, tooltipUnit = nil,
        menus = {}, minimapIcons = 0, worldMaps = {}, questMaps = {}, waypointMaps = {}, SECRET = setmetatable({}, { __tostring = function() return "<secret>" end }),
        player = { x = 100, y = 100, inst = 0 },
        quests = {}, -- list of { questID, title, complete, objectives = {...}, tracked, xp, money, item }
        shift = false,
        registered = {}, fired = {}, -- event -> true: registered by any frame, fired by H.Fire
        onTaxi = false, bindings = {}, itemCount = 1, itemCooldown = { 0, 0 },
        guid = "Creature-0-0-0-0-100-0",
    }
    local G = setmetatable({}, { __index = _G })
    G._G = G

    -- Widgets ---------------------------------------------------------------------------------
    local W = {}
    local MT = {
        __index = function(t, k)
            local m = W[k]
            if m then return m end
            if type(k) == "string" and k:match("^%u") then
                error("mock: unknown widget method " .. k .. " on " .. tostring(rawget(t, "_kind")), 2)
            end
            return nil
        end,
    }

    local function new(kind, name, parent)
        local w = setmetatable({ _kind = kind, _name = name, _parent = parent, _shown = true, _scripts = {},
            _attrs = {}, _w = 0, _h = 0, _scale = 1, _alpha = 1, _level = 1, _lines = {}, _points = {} }, MT)
        H.frames[#H.frames + 1] = w
        if name then G[name] = w end
        return w
    end
    H.NewWidget = new

    local function noop() end
    for _, m in ipairs({ "SetAllPoints", "SetTextColor", "SetFontObject", "SetJustifyH", "SetWordWrap",
        "SetShadowOffset", "SetColorTexture", "SetTexCoord", "SetRotation", "SetDrawLayer", "SetThickness",
        "SetStartPoint", "SetEndPoint", "SetMovable", "SetResizable", "SetResizeBounds", "SetMinResize",
        "SetMaxResize", "SetClampedToScreen", "EnableMouse", "EnableMouseWheel", "RegisterForClicks",
        "RegisterForDrag", "StartMoving", "StopMovingOrSizing", "StartSizing", "SetScrollChild",
        "SetNormalTexture", "SetHighlightTexture", "SetPushedTexture", "UnregisterEvent",
        "SetFrameStrata", "SetMapID", "ClearLines",
        "SetInsertMode", "SetTimeVisible", "SetFadeDuration",
        "SetMultiLine", "SetAutoFocus", "SetFocus", "ClearFocus", "HighlightText" }) do
        W[m] = noop
    end

    function W:SetPoint(point, a, b, c, d)
        local rel, relPoint, x, y
        if type(a) == "number" or a == nil then rel, relPoint, x, y = self._parent, point, a, b
        elseif type(b) == "string" then rel, relPoint, x, y = a, b, c, d
        else rel, relPoint, x, y = a, point, b, c end
        self._points[1] = { point, rel, relPoint, x or 0, y or 0 }
    end
    function W:ClearAllPoints() self._points = {} end
    function W:GetPoint(i)
        local p = self._points[i or 1]
        if not p then return nil end
        return p[1], p[2], p[3], p[4], p[5]
    end
    function W:SetSize(w, h) self._w, self._h = w, h end
    function W:SetWidth(w) self._w = w end
    function W:SetHeight(h) self._h = h end
    function W:GetWidth() return self._w end
    function W:GetHeight() return self._h end
    function W:GetLeft() return 400 end
    function W:GetTop() return 600 end
    function W:GetCenter() return 500, 500 end
    function W:GetEffectiveScale() return 1 end
    function W:SetScale(s) self._scale = s end
    function W:SetAlpha(a) self._alpha = a end
    function W:Show()
        if self._shown then return end
        self._shown = true
        if self._scripts.OnShow then self._scripts.OnShow(self) end
    end
    function W:Hide() self._shown = false end
    function W:SetShown(v) if v then self:Show() else self:Hide() end end
    function W:IsShown() return self._shown end
    function W:IsVisible()
        local f = self
        while f do
            if not f._shown then return false end
            f = f._parent
        end
        return true
    end
    function W:IsForbidden() return false end
    function W:GetName() return self._name end
    function W:GetParent() return self._parent end
    function W:SetParent(p) self._parent = p end
    function W:SetFrameLevel(l) self._level = l end
    function W:GetFrameLevel() return self._level end
    function W:GetFrameStrata() return "MEDIUM" end
    function W:SetScript(k, fn) self._scripts[k] = fn end
    function W:GetScript(k) return self._scripts[k] end
    function W:HasScript() return true end
    function W:HookScript(k, fn)
        local old = self._scripts[k]
        self._scripts[k] = function(...) if old then old(...) end fn(...) end
    end
    function W:RegisterEvent(event)
        if event == "MOCK_UNKNOWN_EVENT" then error("unknown event " .. event) end
        self._events = self._events or {}
        self._events[event] = true
        H.registered[event] = true
    end
    function W:RegisterUnitEvent(event, unit)
        self:RegisterEvent(event)
        self._events[event] = unit
    end
    function W:SetAttribute(k, v) self._attrs[k] = v end
    function W:GetAttribute(k) return self._attrs[k] end
    function W:CreateFontString() return new("FontString", nil, self) end
    function W:CreateTexture() return new("Texture", nil, self) end
    function W:CreateLine() return new("Line", nil, self) end
    function W:SetText(t) self._text = t end
    function W:GetText() return self._text end
    function W:GetStringHeight() return 14 end
    function W:SetTexture(t) self._texture = t end
    function W:SetVertexColor(r, g, b, a) self._color = { r, g, b, a } end
    function W:SetVerticalScroll(v) self._scroll = v end
    function W:GetVerticalScroll() return self._scroll or 0 end
    function W:SetChecked(v) self._checked = v end
    function W:GetChecked() return self._checked end
    function W:SetCooldown(s, d) self._cooldown = { s, d } end
    function W:SetEnabled(v) self._enabled = v and true or false end
    function W:IsEnabled() return self._enabled ~= false end
    -- Tooltip methods (GameTooltip is a widget too).
    function W:SetOwner() self._lines = {} end
    function W:AddLine(text) self._lines[#self._lines + 1] = tostring(text) end
    function W:AddDoubleLine(a, b) self._lines[#self._lines + 1] = tostring(a) .. " " .. tostring(b) end
    function W:GetUnit() return H.tooltipUnit, H.tooltipUnit and "mouseover" or nil end
    function W:SetHyperlink(link) self._lines[#self._lines + 1] = tostring(link) end
    function W:AddMessage(text) H.banners[#H.banners + 1] = text end
    function W:GetCanvas() return H.canvas end
    function W:GetMapID() return H.mapID end

    G.CreateFrame = function(kind, name, parent) return new(kind, name, parent or G.UIParent) end
    G.UIParent = new("Frame", "UIParent")
    G.UIParent._parent = nil
    G.Minimap = new("Frame", "Minimap", G.UIParent)
    G.Minimap:SetSize(140, 140)
    G.GameTooltip = new("GameTooltip", "GameTooltip", G.UIParent)
    G.RaidWarningFrame = new("Frame", "RaidWarningFrame", G.UIParent)
    G.GameTooltip_Hide = function() G.GameTooltip:Hide() end
    G.WorldMapFrame = new("Frame", "WorldMapFrame", G.UIParent)
    H.canvas = new("Frame", nil, G.WorldMapFrame)
    H.canvas:SetSize(1000, 1000)
    H.mapID = 1429
    G.WorldMapFrame.ScrollContainer = { GetCanvasScale = function() return 1 end }

    -- Time, timers, events, updates --------------------------------------------------------------
    G.GetTime = function() return H.now end
    -- Stands still within a frame, so on a slow machine too a plan finishes in the frame it starts in.
    G.debugprofilestop = function() return H.now * 1000 end
    G.C_Timer = {
        After = function(d, fn) H.timers[#H.timers + 1] = { at = H.now + d, fn = fn } end,
        NewTicker = function(d, fn)
            local t = { at = H.now + d, fn = fn, every = d }
            t.Cancel = function() t.cancelled = true end
            H.timers[#H.timers + 1] = t
            return t
        end,
    }

    function H.Fire(event, ...)
        H.fired[event] = true
        for _, f in ipairs(H.frames) do
            local want = f._events and f._events[event]
            if want and (want == true or want == (...)) and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
        end
    end

    function H.Tick(dt)
        for _, f in ipairs(H.frames) do
            local fn = f._scripts.OnUpdate
            if fn and f:IsVisible() then fn(f, dt) end
        end
    end

    ---Moves time on: runs due timers and frame updates every 0.1 s.
    function H.Advance(sec)
        local stop = H.now + sec
        while H.now < stop - 1e-9 do
            H.now = math.min(stop, H.now + 0.1)
            local due = {}
            local keep = {}
            for _, t in ipairs(H.timers) do
                if not t.cancelled and t.at <= H.now + 1e-9 then due[#due + 1] = t else keep[#keep + 1] = t end
            end
            H.timers = keep
            for _, t in ipairs(due) do
                t.fn(t)
                if t.every and not t.cancelled then
                    t.at = H.now + t.every
                    H.timers[#H.timers + 1] = t
                end
            end
            H.Tick(0.1)
        end
    end

    -- Game API --------------------------------------------------------------------------------
    G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        H.prints[#H.prints + 1] = table.concat(parts, " ")
    end
    G.geterrorhandler = function() return function(err) H.errors[#H.errors + 1] = tostring(err) end end
    -- The game's xpcall passes extra arguments on, which Lua 5.1's doesn't.
    G.xpcall = function(fn, handler, ...)
        local args, n = { ... }, select("#", ...)
        return xpcall(function() return fn(unpack(args, 1, n)) end, handler)
    end
    G.strjoin = function(sep, ...) return table.concat({ ... }, sep) end
    G.tostringall = function(...)
        local out = {}
        for i = 1, select("#", ...) do out[i] = tostring((select(i, ...))) end
        return unpack(out, 1, select("#", ...))
    end
    G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    G.strsplit = function(sep, s)
        local out = {}
        for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
        return unpack(out)
    end
    G.hooksecurefunc = function(name, fn)
        local old = G[name]
        if old then G[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end end
    end
    G.issecretvalue = function(v) return v == H.SECRET end
    G.InCombatLockdown = function() return H.combat end
    G.IsShiftKeyDown = function() return H.shift end
    G.IsControlKeyDown = function() return false end
    G.IsAltKeyDown = function() return false end
    G.GetCVar = function() return "0" end
    G.GetCVarBool = function() return false end
    G.SetCVar = function() end
    G.GetCursorPosition = function() return 600, 500 end
    G.GetBindingKey = function(command) return H.bindings[command] end
    G.PlaySound = function(id) H.sounds[#H.sounds + 1] = id; return true end
    G.SOUNDKIT = { MAP_PING = 3175, READY_CHECK = 8960, IG_QUEST_LIST_COMPLETE = 618, IG_MAINMENU_OPTION_CHECKBOX_ON = 856 }
    G.C_AddOns = { GetAddOnMetadata = function() return "test" end }
    G.Enum = { UIMapType = { Continent = 2 }, TooltipDataType = { Unit = 2 } }
    -- H.mapID is the map the player is on (Elwynn, 1429, unless set); map 1430 is a cave inside it.
    G.C_Map = {
        GetMapInfo = function(id)
            if id == 1430 then return { name = "Jasperlode Mine", parentMapID = 1429, mapType = 5 } end
            if id == 1415 then return { name = "Eastern Kingdoms", parentMapID = 947, mapType = 2 } end
            if id == 1457 then return { name = "Darnassus", parentMapID = 1414, mapType = 3 } end
            return { name = id == 1411 and "Durotar" or "Elwynn Forest", parentMapID = 1415, mapType = 3 }
        end,
        GetBestMapForUnit = function() return H.mapID or 1429 end,
    }
    G.UnitFactionGroup = function() return "Alliance" end
    G.UnitLevel = function() return H.level or 30 end
    G.GetMaxPlayerLevel = function() return 60 end
    G.UnitClass = function() return "Warrior", "WARRIOR" end
    G.UnitOnTaxi = function() return H.onTaxi end
    G.UnitExists = function(u) return H.units[u] ~= nil end
    G.UnitName = function(u) return H.units[u] end
    G.UnitIsPlayer = function() return false end
    G.UnitIsDead = function() return false end
    G.UnitIsDeadOrGhost = function() return H.dead end
    G.GetBindLocation = function() return "Goldshire" end
    G.GetBuildInfo = function() return "1.60.1", "12345", "Dec 1 2026", 16001 end
    G.ChatFontNormal = {}
    G.UISpecialFrames = {}
    G.GetPlayerFacing = function() return 0 end
    G.C_Container = { GetItemCooldown = function() return H.itemCooldown[1], H.itemCooldown[2] end }
    G.GetItemCount = function() return H.itemCount end
    G.IsInGroup = function() return H.group ~= nil end
    G.IsInRaid = function() return H.group == "RAID" end
    G.SendChatMessage = function(text, channel) H.chat[#H.chat + 1] = { text = text, channel = channel } end
    -- Calls that taint Blizzard's frames in game (see AGENTS.md). They are recorded too, as a pcall
    -- would hide the error.
    H.taints = {}
    local function taints(owner, key, name)
        owner[key] = function()
            H.taints[#H.taints + 1] = name
            error(name .. " taints Blizzard's frames")
        end
    end
    for _, name in ipairs({ "OpenWorldMap", "OpenQuestLog", "QuestMapFrame_OpenToQuestDetails", "RaidNotice_AddMessage" }) do
        taints(G, name, name)
    end
    taints(G.WorldMapFrame, "SetMapID", "WorldMapFrame:SetMapID")
    taints(G.RaidWarningFrame, "AddMessage", "RaidWarningFrame:AddMessage")
    G.C_Map.OpenWorldMap = function(map)
        if H.combat then error("C_Map.OpenWorldMap in combat") end
        H.worldMaps[#H.worldMaps + 1] = map
    end
    -- Without ignoreWaypoints, a map on the way to the quest wins over the quest's own.
    G.GetQuestUiMapID = function(id, ignoreWaypoints)
        return not ignoreWaypoints and H.waypointMaps[id] or H.questMaps[id] or 0
    end
    -- Options categories: records the tree the addon registers and which one it opens.
    H.categories, H.opened = {}, nil
    local function category(name, parent)
        local c = { name = name, parent = parent }
        c.GetID = function() return name end
        H.categories[#H.categories + 1] = c
        return c
    end
    G.Settings = {
        RegisterCanvasLayoutCategory = function(_, name) return category(name) end,
        RegisterCanvasLayoutSubcategory = function(parent, _, name) return category(name, parent) end,
        RegisterAddOnCategory = function(c) c.registered = true end,
        OpenToCategory = function(id) H.opened = id end,
    }
    G.TooltipDataProcessor = {
        AddTooltipPostCall = function(kind, fn) H.tooltipHooks = H.tooltipHooks or {}; H.tooltipHooks[#H.tooltipHooks + 1] = fn end,
    }
    G.C_NamePlate = { GetNamePlateForUnit = function(u) return H.plates[u] end }
    G.SlashCmdList = {}

    -- Menus: MenuUtil records the tree it is given; the dropdown path is swapped in by tests.
    local function recorder()
        local node = { items = {} }
        local function add(kind, text, a, b)
            local child = recorder()
            child.kind, child.text, child.a, child.b = kind, text, a, b
            node.items[#node.items + 1] = child
            return child
        end
        function node:CreateTitle(t) return add("title", t) end
        function node:CreateDivider() return add("divider") end
        function node:CreateButton(t, fn) return add("button", t, fn) end
        function node:CreateRadio(t, isSel, set) return add("radio", t, isSel, set) end
        function node:CreateCheckbox(t, isSel, set) return add("checkbox", t, isSel, set) end
        function node:SetEnabled() end
        return node
    end
    G.MenuUtil = {
        CreateContextMenu = function(owner, gen)
            local root = recorder()
            gen(owner, root)
            H.menus[#H.menus + 1] = root
            return root
        end,
    }
    H.MenuUtil = G.MenuUtil

    -- Quest log (C_QuestLog flavour) ----------------------------------------------------------------
    local function byIndex(i) return H.quests[i] end
    local function byID(id)
        for i, q in ipairs(H.quests) do if q.questID == id then return q, i end end
    end
    H.QuestByID = byID
    G.C_QuestLog = {
        GetNumQuestLogEntries = function() return #H.quests end,
        GetInfo = function(i)
            local q = byIndex(i)
            if not q then return nil end
            return { title = q.title, questID = q.questID, isHeader = q.header or false, suggestedGroup = q.suggestedGroup,
                level = q.level }
        end,
        IsComplete = function(id) local q = byID(id); return q and q.complete or false end,
        IsFailed = function(id) local q = byID(id); return q and q.failed or false end,
        GetQuestTagInfo = function(id) local q = byID(id); return q and q.tag and { tagID = q.tag } or nil end,
        GetQuestObjectives = function(id)
            local q = byID(id)
            local out = {}
            for j, o in ipairs(q and q.objectives or {}) do
                out[j] = { text = o.text, type = o.type or "monster", finished = o.have >= o.need,
                    numFulfilled = o.have, numRequired = o.need }
            end
            return out
        end,
        GetQuestWatchType = function(id) local q = byID(id); return (q and q.tracked ~= false) and 0 or nil end,
        IsQuestFlaggedCompleted = function(id) return H.completed[id] and true or false end,
        GetTrivialRange = function() return 6 end,
    }
    H.completed = {}
    G.C_QuestLog.AddQuestWatch = function(id)
        local q = byID(id)
        if q and not H.watchFull then q.tracked = true end
    end
    G.GetQuestLogQuestText = function(i) local q = byIndex(i); return q and q.desc, q and q.summary end
    G.GetQuestLogRewardXP = function(id) local q = byID(id); return q and q.xp or 0 end
    G.GetQuestLogRewardMoney = function(id) local q = byID(id); return q and q.money or 0 end
    G.GetQuestLogSpecialItemInfo = function(i)
        local q = byIndex(i)
        if q and q.item then return "|Hitem:" .. q.item .. "::|h[Quest Item]|h", "Interface\\Icons\\torch" end
        return nil
    end

    -- The classic quest log API instead of C_QuestLog, read from the same H.quests (quest fields as
    -- above, plus failed, level, tag, suggestedGroup). H.ClassicQuestLog(false) switches back.
    local CLASSIC = { "GetNumQuestLogEntries", "GetQuestLogTitle", "GetNumQuestLeaderBoards", "GetQuestLogLeaderBoard",
        "IsQuestWatched", "AddQuestWatch", "GetQuestTagInfo", "SelectQuestLogEntry", "GetQuestLogSelection",
        "GetQuestLogQuestText", "GetQuestLogRewardXP", "GetQuestLogRewardMoney" }
    local before
    function H.ClassicQuestLog(on)
        if not on then
            if before then
                for _, k in ipairs(CLASSIC) do G[k] = before[k] end
                G.C_QuestLog, before = before.C_QuestLog, nil
            end
            return
        end
        before = { C_QuestLog = G.C_QuestLog }
        for _, k in ipairs(CLASSIC) do before[k] = G[k] end
        local selected = 0
        G.C_QuestLog = nil
        G.GetNumQuestLogEntries = function() return #H.quests end
        G.GetQuestLogTitle = function(i)
            local q = byIndex(i)
            if not q then return nil end
            local done = q.failed and -1 or (q.complete and 1 or nil)
            return q.title, q.level or 10, q.suggestedGroup or 0, q.header or false, false, done, 0, q.questID or 0
        end
        G.GetNumQuestLeaderBoards = function(i) local q = byIndex(i); return q and #(q.objectives or {}) or 0 end
        G.GetQuestLogLeaderBoard = function(j, i)
            local o = byIndex(i).objectives[j]
            return o.text, o.type or "monster", o.have >= o.need
        end
        G.IsQuestWatched = function(i) local q = byIndex(i); return q and q.tracked ~= false end
        G.AddQuestWatch = function(i) local q = byIndex(i); if q and not H.watchFull then q.tracked = true end end
        G.GetQuestTagInfo = function(id) local q = byID(id); return q and q.tag end
        G.SelectQuestLogEntry = function(i) selected = i end
        G.GetQuestLogSelection = function() return selected end
        G.GetQuestLogQuestText = function() local q = byIndex(selected); return q and q.desc, q and q.summary end
        -- These read the selected quest and ignore any argument.
        G.GetQuestLogRewardXP = function() local q = byIndex(selected); return q and q.xp or 0 end
        G.GetQuestLogRewardMoney = function() local q = byIndex(selected); return q and q.money or 0 end
    end
    G.GetQuestLogSpecialItemCooldown = function() return 0, 0, 1 end
    G.IsQuestLogSpecialItemInRange = function() return 1 end

    -- Talking to an NPC ------------------------------------------------------------------------------
    -- H.dialog is the open conversation: gossip = { { questID, title, isComplete } } (a gossip window's
    -- quests), greeting = the same for a quest greeting window, quest = the quest window's quest
    -- { questID, completable, money, choices = { { link, sell, equip, ilvl } } }. What the
    -- addon does is logged in H.dialogLog: { "select", questID } (gossip), { "selectIndex", i }
    -- (greeting), { "complete", questID }, { "reward", index }.
    H.dialog, H.dialogLog = nil, {}
    local function dlog(what, v) H.dialogLog[#H.dialogLog + 1] = { what, v } end
    local function dq() return H.dialog and H.dialog.quest end
    G.GossipFrame = new("Frame", "GossipFrame", G.UIParent)
    G.QuestFrame = new("Frame", "QuestFrame", G.UIParent)
    G.QuestFrameRewardPanel = new("Frame", "QuestFrameRewardPanel", G.QuestFrame)
    G.GossipFrame:Hide()
    G.QuestFrame:Hide()
    G.C_GossipInfo = {
        GetActiveQuests = function()
            local out = {}
            for i, q in ipairs(H.dialog and H.dialog.gossip or {}) do
                out[i] = { questID = q.questID, title = q.title, isComplete = q.isComplete }
            end
            return out
        end,
        SelectActiveQuest = function(id) dlog("select", id) end,
        -- available: the quests the NPC offers, { questID, title } (questID nil: one the client gave no id)
        GetAvailableQuests = function()
            local out = {}
            for i, q in ipairs(H.dialog and H.dialog.available or {}) do out[i] = { questID = q.questID, title = q.title } end
            return out
        end,
    }
    G.GetNumAvailableQuests = function() return #(H.dialog and H.dialog.available or {}) end
    G.GetAvailableQuestInfo = function(i)
        local q = H.dialog.available[i]
        return false, 0, false, false, q.questID
    end
    G.GetNumActiveQuests = function() return #(H.dialog and H.dialog.greeting or {}) end
    G.GetActiveTitle = function(i) local q = H.dialog.greeting[i]; return q.title, q.isComplete end
    G.GetActiveQuestID = function(i) return H.dialog.greeting[i].questID end
    G.SelectActiveQuest = function(i) dlog("selectIndex", i) end
    G.GetQuestID = function() return dq() and dq().questID or 0 end
    G.IsQuestCompletable = function() return dq() and dq().completable or false end
    G.GetQuestMoneyToGet = function() return dq() and dq().money or 0 end
    G.CompleteQuest = function() dlog("complete", G.GetQuestID()) end
    G.GetNumQuestChoices = function() return #(dq() and dq().choices or {}) end
    G.GetQuestItemLink = function(_, i) local c = dq() and dq().choices[i]; return c and c.link end
    G.GetQuestItemInfo = function(_, i)
        if not (dq() and dq().choices[i]) then return nil end
        return "Reward", nil, 1, 0, true
    end
    G.GetQuestReward = function(i) dlog("reward", i) end
    -- Item info for the rewards (WoW Forever has only C_Item, no GetItemInfo global).
    local function choiceByLink(link)
        for _, c in ipairs(dq() and dq().choices or {}) do if c.link == link then return c end end
    end
    G.C_Item = {
        GetItemInfo = function(link)
            local c = choiceByLink(link)
            if not c or c.loading then return nil end
            return "Reward", link, 2, c.ilvl, 1, "Armor", "Cloth", 1, c.equip, 0, c.sell
        end,
        GetDetailedItemLevelInfo = function(link) local c = choiceByLink(link); return c and c.ilvl end,
    }
    G.GetInventoryItemLink = function(_, slot) return H.equipped and H.equipped[slot] end

    -- Flight master map ---------------------------------------------------------------------------
    -- H.taxi = { nodes = { { name, type = "CURRENT"|"REACHABLE"|"NONE" } }, hops = { [dest] = { slots } } }:
    -- hops lists where each hop of the flight to dest lands, dest last (just { dest } when unset).
    -- TaxiGetNodeSlot(dest, hop, true) is the hop's source, as in the game; false its destination.
    H.taxi = { nodes = {}, hops = {} }
    G.NumTaxiNodes = function() return #H.taxi.nodes end
    G.TaxiNodeName = function(i) return H.taxi.nodes[i] and H.taxi.nodes[i].name end
    G.TaxiNodeGetType = function(i) return H.taxi.nodes[i] and H.taxi.nodes[i].type or "NONE" end
    G.GetNumRoutes = function(dest) return #(H.taxi.hops[dest] or { dest }) end
    G.TaxiGetNodeSlot = function(dest, hop, source)
        local hops = H.taxi.hops[dest] or { dest }
        if not source then return hops[hop] end
        if hop > 1 then return hops[hop - 1] end
        for i, n in ipairs(H.taxi.nodes) do if n.type == "CURRENT" then return i end end
    end
    G.TakeTaxiNode = function() end
    G.TaxiFrame = new("Frame", "TaxiFrame", G.UIParent)
    G.TaxiFrame:Hide()
    for i = 1, 4 do
        local b = new("Button", "TaxiButton" .. i, G.TaxiFrame)
        b:SetSize(16, 16)
    end

    -- HereBeDragons stand-in: map percentages -> world yards, 1000 yd per map. Maps 1411 and 1414
    -- (its continent) are on continent 1, everything else on continent 0 (1415 is its continent).
    local function mapInst(map) return (map == 1411 or map == 1414) and 1 or 0 end
    G.__HBD = {
        mapData = { [1415] = { mapType = 2, instance = 0 }, [1414] = { mapType = 2, instance = 1 } },
        GetAllMapIDs = function() return { 1415, 1414 } end,
        GetPlayerWorldPosition = function() local p = H.player; return p.x, p.y, p.inst end,
        GetWorldCoordinatesFromZone = function(_, mx, my, map) return mx * 1000, my * 1000, mapInst(map) end,
        GetZoneCoordinatesFromWorldInstance = function(_, x, y, inst, map)
            if mapInst(map) ~= inst then return nil end
            return x / 1000, y / 1000
        end,
        GetWorldVector = function(_, _, px, py, x, y)
            local dx, dy = x - px, y - py
            return math.atan2(dy, dx), math.sqrt(dx * dx + dy * dy)
        end,
    }
    G.__HBDPins = {
        AddMinimapIconWorld = function() H.minimapIcons = H.minimapIcons + 1 end,
        RemoveAllMinimapIcons = function() H.minimapIcons = 0 end,
        GetMinimapView = function() return 1000, false end, -- yards to the edge, not rotating
    }

    -- LibDataBroker, as another addon would provide it.
    local ldb = { objects = {} }
    function ldb:NewDataObject(name, t) self.objects[name] = t; return t end
    H.ldb = ldb
    G.LibStub = function(name) if name == "LibDataBroker-1.1" then return ldb end end

    -- Client language and unit GUIDs ----------------------------------------------------------
    -- H.locale is what GetLocale says. H.guids[unit] is a unit's GUID (H.SECRET for a secret one);
    -- units without one have none, except the NPC you talk to (auto turn-in): H.guid when set, else NPC 100.
    H.locale = "enUS"
    G.UNKNOWNOBJECT = "Unknown"
    G.GetLocale = function() return H.locale end
    H.guids = {}
    G.UnitGUID = function(u)
        local g = H.guids[u]
        if g ~= nil then return g end
        if u == "npc" or u == "questnpc" then return H.guid ~= nil and H.guid or "Creature-0-0-0-0-100-0" end
        return nil
    end

    function H.Printed(pattern, from)
        for i = from or 1, #H.prints do
            if H.prints[i]:find(pattern) then return H.prints[i] end
        end
        return nil
    end

    return G, H
end
