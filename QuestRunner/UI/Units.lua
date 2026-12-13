-- Route info in unit tooltips and on nameplates. NPCs and mobs are matched by the NPC id in the
-- unit's GUID, the same in every client language; by name when the GUID is secret or unknown, and
-- for objects. Seeing a route NPC learns the name the client shows, for the target key.
local _, ns = ...

local Units = {}
ns.Units = Units

local PIN_TEX = "Interface\\AddOns\\QuestRunner\\Media\\pin.png"
local ICON_SIZE = 18
local OBJ_COLOR = { 1, 0.62, 0.25 }
local NEXT_COLOR = { 0.3, 1, 0.3 }
local TURNIN_COLOR = { 1, 0.82, 0 }
local MOB_CODES = { m = true, k = true, i = true }

local byName = {}  -- unit name -> { { leg, i }, ... }
local byId = {}    -- NPC id -> { { leg, i }, ... }
local plates = {}  -- unit token -> nameplate frame
local markers = {} -- nameplate frame -> our icon frame

local function S() return ns.Settings end

local function add(index, key, leg, i)
    if key == nil or key == "" then return end
    local list = index[key]
    if not list then list = {}; index[key] = list end
    for _, e in ipairs(list) do if e.leg == leg then return end end -- one line per stop
    list[#list + 1] = { leg = leg, i = i }
end

function Units.Mobs(stop)
    local names, ids = {}, {}
    local data = ns.Data.objectives and ns.Data.objectives[stop.quest.questID]
    local od = data and data[stop.objIndex]
    if od and MOB_CODES[od[1]] then
        for _, id in ipairs(od[2] or {}) do
            local e = ns.Data.mobs and ns.Data.mobs[id]
            if e and e[1] then
                names[#names + 1] = e[1]
                ids[#ids + 1] = id
            end
        end
    end
    if #names == 0 then
        for _, c in ipairs(stop.cands or {}) do
            if c.name and not c.isObject then
                names[#names + 1] = c.name
                if c.id then ids[#ids + 1] = c.id end
            end
        end
    end
    return names, ids
end

---Names of the mobs one objective stop needs (see Units.Mobs).
function Units.MobNames(stop)
    return (Units.Mobs(stop))
end

function Units.Rebuild()
    wipe(byName)
    wipe(byId)
    local route = ns.Route.current
    if route then
        for i, leg in ipairs(route.legs) do
            local st = leg.stop
            if st.kind == "objective" then
                if st.otype == "kill" or st.otype == "item" then
                    local names, ids = Units.Mobs(st)
                    for _, name in ipairs(names) do add(byName, name, leg, i) end
                    for _, id in ipairs(ids) do add(byId, id, leg, i) end
                end
            elseif not st.isObject and st.kind ~= "entrance" then
                add(byName, st.name, leg, i)
                for _, c in ipairs(st.cands or {}) do
                    if c.kind == "npc" and c.id then add(byId, c.id, leg, i) end
                end
            end
        end
    end
    Units.RefreshPlates()
end

local function learnedNames()
    local db = QuestRunnerDB
    if not db then return nil end
    local locale = GetLocale and GetLocale() or "?"
    if type(db.npcNames) ~= "table" or db.npcNames.locale ~= locale then
        db.npcNames = { locale = locale, names = {} }
    end
    return db.npcNames.names
end

function Units.LearnedName(npcId)
    local names = npcId and learnedNames()
    return names and names[npcId] or nil
end

function Units.TargetName(npcId, dataName)
    return Units.LearnedName(npcId) or dataName
end

local function learn(id, name, dataName)
    if not (id and name) then return end
    local names = learnedNames()
    if not names then return end
    local want = name ~= dataName and name or nil
    if names[id] == want then return end
    names[id] = want
    ns.Debug("learned the client's name for NPC", id, ":", name)
    if ns.TargetButton then ns.TargetButton.Update() end
end

Units.targetIds = {}

local function dataNameOf(id)
    if Units.targetIds[id] then return Units.targetIds[id] end
    local e = (ns.Data.npcs and ns.Data.npcs[id]) or (ns.Data.mobs and ns.Data.mobs[id])
    return e and e[1] or nil
end

local function safeName(unit)
    local name = UnitName(unit)
    if issecretvalue and issecretvalue(name) then return nil end
    return name
end

-- A unit the client hasn't loaded yet is named UNKNOWNOBJECT ("Unknown"): never learn that.
local function learnableName(unit)
    local name = safeName(unit)
    if not name or name == "" or name == UNKNOWNOBJECT or name == UNKNOWN then return nil end
    return name
end

local function entriesFor(unit)
    if not unit or (issecretvalue and issecretvalue(unit)) or not UnitExists(unit) then return nil end
    if UnitIsPlayer and UnitIsPlayer(unit) then return nil end
    local id = ns.UnitNpcId(unit)
    local list = id and byId[id]
    if list or (id and Units.targetIds[id]) then
        local name, dataName = learnableName(unit), dataNameOf(id)
        if name and dataName then learn(id, name, dataName) end
    end
    if list then return list end
    local name = safeName(unit)
    return name and byName[name] or nil
end

local function linesOf(list)
    if not list then return nil end
    local out = {}
    for _, e in ipairs(list) do
        local st = e.leg.stop
        if st.kind == "objective" then
            local now = ns.UICommon.Progress(st)
            if not (now and now.done) then
                local prog = now and now.need and now.need > 1 and (" %d/%d"):format(now.have or 0, now.need) or ""
                local verb = st.otype == "item" and "loot for" or "kill for"
                out[#out + 1] = { ("QuestRunner stop %d: %s %s%s"):format(e.i, verb, st.quest.title, prog),
                    OBJ_COLOR[1], OBJ_COLOR[2], OBJ_COLOR[3] }
            end
        else
            local ready, pending = 0, 0
            for _, q in ipairs(st.quests) do if q.objectives then pending = pending + 1 else ready = ready + 1 end end
            local picks = st.pickups and #st.pickups or 0
            local text = ("QuestRunner stop %d: turn in %s"):format(e.i, ns.Util.Plural(ready, "quest"))
            if ready == 0 and pending > 0 then text = ("QuestRunner stop %d: turn in once its objectives are done"):format(e.i) end
            if picks > 0 then
                text = ready == 0 and pending == 0 and ("QuestRunner stop %d: pick up %s"):format(e.i, ns.Util.Plural(picks, "quest"))
                    or (text .. (", pick up %d"):format(picks))
            end
            local c = e.i == 1 and NEXT_COLOR or TURNIN_COLOR
            out[#out + 1] = { text, c[1], c[2], c[3] }
        end
    end
    return #out > 0 and out or nil
end

---Lines for a unit: { text, r, g, b } each, or nil when the route doesn't need it. Looked up by NPC
---id when one is given and the route knows it, else by name.
function Units.Lines(name, npcId)
    return linesOf((npcId and byId[npcId]) or (name and byName[name]) or nil)
end

-- Tooltips --------------------------------------------------------------------------------

local function onTooltipUnit(tt)
    if tt ~= GameTooltip or not S():On("unitTooltip") then return end
    local _, unit = tt:GetUnit()
    if issecretvalue and issecretvalue(unit) then return end
    local lines = linesOf(entriesFor(unit or "mouseover"))
    if not lines then return end
    for _, l in ipairs(lines) do tt:AddLine(l[1], l[2], l[3], l[4], true) end
    tt:Show()
end

local function hookTooltips()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt)
            local ok, err = pcall(onTooltipUnit, tt)
            if not ok then ns.ReportError(err) end
        end)
    elseif GameTooltip and GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetUnit") then
        GameTooltip:HookScript("OnTooltipSetUnit", function(tt)
            local ok, err = pcall(onTooltipUnit, tt)
            if not ok then ns.ReportError(err) end
        end)
    end
end

-- Nameplates ------------------------------------------------------------------------------

local function marker(plate)
    local m = markers[plate]
    if m then return m end
    m = CreateFrame("Frame", nil, plate)
    m:SetSize(ICON_SIZE, ICON_SIZE)
    m:SetPoint("BOTTOM", plate, "TOP", 0, -4)
    m.tex = m:CreateTexture(nil, "OVERLAY")
    m.tex:SetAllPoints()
    m.tex:SetTexture(PIN_TEX)
    m.text = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.text:SetPoint("CENTER", 0, 0)
    m.text:SetTextColor(0, 0, 0)
    markers[plate] = m
    return m
end

local function iconFor(list)
    if not list then return nil end
    for _, e in ipairs(list) do
        local st = e.leg.stop
        if st.kind == "objective" then
            local now = ns.UICommon.Progress(st)
            if not (now and now.done) then return "!", OBJ_COLOR end
        elseif e.i == 1 then
            return st.kind == "pickup" and "!" or "?", NEXT_COLOR
        end
    end
    return nil
end

local function updatePlate(unit)
    local plate = plates[unit]
    if not plate then return end
    local glyph, color
    if S():On("nameplateIcons") and not (UnitIsDead and UnitIsDead(unit)) then
        glyph, color = iconFor(entriesFor(unit))
    end
    if not glyph then
        if markers[plate] then markers[plate]:Hide() end
        return
    end
    local m = marker(plate)
    m.tex:SetVertexColor(color[1], color[2], color[3])
    m.text:SetText(glyph)
    m:Show()
end

function Units.RefreshPlates()
    for unit in pairs(plates) do updatePlate(unit) end
end

local function onPlateAdded(_, unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    plates[unit] = plate
    updatePlate(unit)
end

-- UNIT_HEALTH fires for every nameplate unit many times a second in combat. Health only matters
-- when it hides an icon (the mob died), so plates without one showing are left alone.
local function onHealth(_, unit)
    local plate = plates[unit]
    local m = plate and markers[plate]
    if m and m:IsShown() and UnitIsDead and UnitIsDead(unit) then m:Hide() end
end

local function onPlateRemoved(_, unit)
    local plate = plates[unit]
    plates[unit] = nil
    if plate and markers[plate] then markers[plate]:Hide() end
end

ns.On("LOGIN", function()
    hookTooltips()
    ns.RegisterEvent("NAME_PLATE_UNIT_ADDED", onPlateAdded)
    ns.RegisterEvent("NAME_PLATE_UNIT_REMOVED", onPlateRemoved)
    ns.RegisterEvent("UNIT_HEALTH", onHealth)
    -- Targeting a route NPC learns its name too (for the target key).
    ns.RegisterEvent("PLAYER_TARGET_CHANGED", function() entriesFor("target") end)
    Units.Rebuild()
end)
ns.On("ROUTE_UPDATED", Units.Rebuild)
ns.On("PROGRESS_UPDATED", Units.RefreshPlates)
ns.On("SETTING_CHANGED", function(key)
    if key == "nameplateIcons" or key == "enabled" or key == "*" then Units.RefreshPlates() end
end)
