-- Namespace, printing, internal messages and event dispatch, and wrappers that contain errors.
local ADDON, ns = ...
ns.name = ADDON
_G.QuestRunner = ns -- for /dump and debugging

ns.AddonMeta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata -- (addon, field)
ns.version = ns.AddonMeta(ADDON, "Version") or "?"
ns.website = ns.AddonMeta(ADDON, "X-Website") or "?"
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
function ns.ReportError(err) report(err) end

-- Handlers for xpcall, which runs them where the error happened, so error addons record its stack
-- and not ours. (The game's xpcall passes extra arguments on to the function.)
local onError = ns.ReportError
local function onErrorOnce(err) report(err, true) end

---nil for a secret value (unit data the client hides): comparing or doing sums with one errors.
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

function ns.UnitNpcId(unit)
    if not (unit and UnitGUID) then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    return ok and ns.Util.NpcIdFromGUID(ns.Plain(guid)) or nil
end

function ns.Safe(fn)
    return function(...) xpcall(fn, onError, ...) end
end

---For OnUpdate: reports each distinct error once and keeps running.
---@param every number? seconds between calls (every frame without it)
function ns.SafeUpdate(fn, every)
    if not every then
        return function(...) xpcall(fn, onErrorOnce, ...) end
    end
    local elapsed = 0
    return function(self, dt)
        elapsed = elapsed + dt
        if elapsed < every then return end
        elapsed = 0
        xpcall(fn, onErrorOnce, self)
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
    for i = 1, #list do xpcall(list[i], onError, ...) end
end

-- A frame passing its events to the functions added for them. method: how it registers one.
local function dispatcher(method, unit)
    local frame, handlers = CreateFrame("Frame"), {}
    frame:SetScript("OnEvent", function(_, event, ...)
        local list = handlers[event]
        for i = 1, #list do xpcall(list[i], onError, event, ...) end
    end)
    return function(event, fn)
        if not handlers[event] then
            -- Unknown events raise an error on modern clients; skip those quietly.
            if not pcall(frame[method], frame, event, unit) then return false end
            handlers[event] = {}
        end
        table.insert(handlers[event], fn)
        return true
    end
end

ns.RegisterEvent = dispatcher("RegisterEvent")
-- UNIT_* events of the player only: the client doesn't call us for every other unit's.
ns.RegisterPlayerEvent = dispatcher("RegisterUnitEvent", "player")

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
