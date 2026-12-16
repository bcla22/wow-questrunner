-- Route info in unit tooltips and on nameplates, matched by NPC id (the same in every client
-- language), else by name. Seeing a route NPC learns the name the client shows, for the target key.
local _, ns = ...
local L = ns.L

local Units = {}
ns.Units = Units

local PIN_TEX = "Interface\\AddOns\\QuestRunner\\Media\\pin.png"
local ICON_SIZE = 18
local OBJ_COLOR = { 1, 0.62, 0.25 }
local NEXT_COLOR = { 0.3, 1, 0.3 }
local TURNIN_COLOR = { 1, 0.82, 0 }
local MOB_CODES = { m = true, k = true, i = true }
local UNIT_TEXT = { -- by stop.otype; other objectives have no units
    kill = L["QuestRunner stop %d: kill for %s"], item = L["QuestRunner stop %d: loot for %s"],
    talk = L["QuestRunner stop %d: talk for %s"], other = L["QuestRunner stop %d: needed for %s"],
}

local byName = {}  -- unit name -> { { leg, i }, ... }
local byId = {}    -- NPC id -> { { leg, i }, ... }
local plates = {}  -- unit token -> nameplate frame
local plateIds = {} -- unit token -> NPC id or false; a token's unit can't change until it's removed
local aimed = {}    -- the target key's NPC: id -> Questie's name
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

function Units.Rebuild()
    wipe(byName)
    wipe(byId)
    local route = ns.Route.current
    if route then
        for i, leg in ipairs(route.legs) do
            local st = leg.stop
            if st.kind == "objective" then
                if UNIT_TEXT[st.otype] then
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

---The name the client shows for an NPC, when it has been seen, else Questie's.
function Units.ShownName(npcId, dataName)
    return dataName and (Units.LearnedName(npcId) or dataName)
end

---Records the NPC the target key aims at and returns the name to target it by.
function Units.AimAt(npcId, dataName)
    wipe(aimed)
    if npcId and dataName then aimed[npcId] = dataName end
    return Units.ShownName(npcId, dataName)
end

local function learn(id, name, dataName)
    local names = learnedNames()
    if not names then return end
    local want = name ~= dataName and name or nil
    if names[id] == want then return end
    names[id] = want
    ns.Debug("learned the client's name for NPC", id, ":", name)
    if aimed[id] then ns.TargetButton.Update() end
end

-- Learns the client's name of a route NPC or the target key's NPC; returns the unit's NPC id.
local function observe(unit)
    local id = ns.UnitNpcId(unit)
    if not (id and (byId[id] or aimed[id])) then return id end
    local name = ns.Plain(UnitName(unit))
    -- A unit the client hasn't loaded yet is named UNKNOWNOBJECT ("Unknown"): never learn that.
    if not name or name == "" or name == UNKNOWNOBJECT or name == UNKNOWN then return id end
    local e = (ns.Data.npcs and ns.Data.npcs[id]) or (ns.Data.mobs and ns.Data.mobs[id])
    local dataName = aimed[id] or (e and e[1])
    if dataName then learn(id, name, dataName) end
    return id
end

local function usableUnit(unit)
    return unit and not (issecretvalue and issecretvalue(unit)) and UnitExists(unit)
        and not (UnitIsPlayer and UnitIsPlayer(unit))
end

local function entriesFor(unit, id)
    if id and byId[id] then return byId[id] end
    local name = ns.Plain(UnitName(unit))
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
                out[#out + 1] = { UNIT_TEXT[st.otype]:format(e.i, st.quest.title .. prog),
                    OBJ_COLOR[1], OBJ_COLOR[2], OBJ_COLOR[3] }
            end
        else
            local ready, pending = 0, 0
            for _, q in ipairs(st.quests) do if q.objectives then pending = pending + 1 else ready = ready + 1 end end
            local picks = st.pickups and #st.pickups or 0
            local text = L["QuestRunner stop %d: turn in %s"]:format(e.i, ns.Util.Plural(ready, "quest"))
            if ready == 0 and pending > 0 then text = L["QuestRunner stop %d: turn in once its objectives are done"]:format(e.i) end
            if picks > 0 then
                text = ready == 0 and pending == 0 and L["QuestRunner stop %d: pick up %s"]:format(e.i, ns.Util.Plural(picks, "quest"))
                    or L["%s, pick up %d"]:format(text, picks)
            end
            local c = e.i == 1 and NEXT_COLOR or TURNIN_COLOR
            out[#out + 1] = { text, c[1], c[2], c[3] }
        end
    end
    return #out > 0 and out or nil
end

---Lines for a unit name: { text, r, g, b } each, or nil when the route doesn't need it.
function Units.Lines(name)
    return linesOf(name and byName[name])
end

-- Tooltips --------------------------------------------------------------------------------

local function onTooltipUnit(tt)
    if tt ~= GameTooltip or not S():On("unitTooltip") then return end
    local _, unit = tt:GetUnit()
    unit = unit or "mouseover"
    if not usableUnit(unit) then return end
    local lines = linesOf(entriesFor(unit, observe(unit)))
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
        glyph, color = iconFor(entriesFor(unit, plateIds[unit] or nil))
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
    plateIds[unit] = usableUnit(unit) and observe(unit) or false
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
    plates[unit], plateIds[unit] = nil, nil
    if plate and markers[plate] then markers[plate]:Hide() end
end

ns.On("LOGIN", function()
    hookTooltips()
    ns.RegisterEvent("NAME_PLATE_UNIT_ADDED", onPlateAdded)
    ns.RegisterEvent("NAME_PLATE_UNIT_REMOVED", onPlateRemoved)
    ns.RegisterEvent("UNIT_HEALTH", onHealth)
    ns.RegisterEvent("PLAYER_TARGET_CHANGED", function() if usableUnit("target") then observe("target") end end)
    Units.Rebuild()
end)
ns.On("ROUTE_UPDATED", Units.Rebuild)
ns.On("PROGRESS_UPDATED", Units.RefreshPlates)
ns.On("SETTING_CHANGED", function(key)
    if key == "nameplateIcons" or key == "enabled" or key == "*" then Units.RefreshPlates() end
end)
