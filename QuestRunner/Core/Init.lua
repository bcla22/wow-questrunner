-- Namespace, printing, internal messages and event dispatch, and wrappers that contain errors.
local ADDON, ns = ...
ns.name = ADDON
_G.QuestRunner = ns -- for /dump and debugging

local getMeta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
ns.version = getMeta(ADDON, "Version") or "?"
ns.Data = ns.Data or {}

local PREFIX = "|cff33ccffQuestRunner|r: "
function ns.Print(...)
    print(PREFIX .. strjoin(" ", tostringall(...)))
end

function ns.Debug(...)
    if ns.Settings and ns.Settings.ready and ns.Settings:Get("debug") then
        print(PREFIX .. "|cff999999" .. strjoin(" ", tostringall(...)) .. "|r")
    end
end

-- Errors are caught so one module can't break the others, and printed to chat since most players
-- have Lua error popups off. `once` stops per-frame handlers flooding the error handler.
local reported = {}
local function report(err, once)
    local msg = tostring(err)
    if reported[msg] then
        if once then return end
    else
        reported[msg] = true
        print(PREFIX .. "|cffff4040error:|r " .. msg)
    end
    local handler = geterrorhandler()
    handler(err)
end
ns.ReportError = report

---nil for a secret value (unit data the client hides): comparing or doing sums with one errors.
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

---nil for players and objects, and when the GUID is missing or a secret value.
function ns.UnitNpcId(unit)
    if not (unit and UnitGUID) then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or (issecretvalue and issecretvalue(guid)) then return nil end
    return ns.Util.NpcIdFromGUID(guid)
end

function ns.Safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then report(err) end
    end
end

---For OnUpdate: reports each distinct error once and keeps running.
function ns.SafeUpdate(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then report(err, true) end
    end
end

function ns.After(delay, fn)
    C_Timer.After(delay, ns.Safe(fn))
end

function ns.NewTicker(interval, fn)
    return C_Timer.NewTicker(interval, ns.Safe(fn))
end

-- ns.generation counts fired messages, so a module can cache a result until anything happens.
local listeners = {}
ns.generation = 0
function ns.On(message, fn)
    listeners[message] = listeners[message] or {}
    table.insert(listeners[message], fn)
end

function ns.Fire(message, ...)
    ns.generation = ns.generation + 1
    local list = listeners[message]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then report(err) end
    end
end

local frame = CreateFrame("Frame")
local handlers = {}
function ns.RegisterEvent(event, fn)
    if not handlers[event] then
        -- Unknown events raise an error on modern clients; skip those quietly.
        if not pcall(frame.RegisterEvent, frame, event) then return false end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then report(err) end
    end
end)

ns.RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    ns.Settings:Init()
    ns.Fire("INIT")
end)

ns.RegisterEvent("PLAYER_LOGIN", function()
    ns.loggedIn = true
    ns.Fire("LOGIN")
end)

-- Calls within `delay` of the first are merged into one, made `delay` after it.
function ns.Throttle(delay, fn)
    local pending = false
    local run = ns.Safe(fn)
    return function()
        if pending then return end
        pending = true
        C_Timer.After(delay, function()
            pending = false
            run()
        end)
    end
end

local factionCode -- kept once known: a character's faction doesn't change in a session
function ns.PlayerFactionCode()
    if factionCode then return factionCode end
    local f = UnitFactionGroup("player")
    factionCode = f == "Alliance" and "A" or (f == "Horde" and "H" or nil)
    return factionCode
end
