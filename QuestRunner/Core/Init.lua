-- Namespace, printing, internal messages and game-event dispatch, and the wrappers that keep an
-- error in one module's timer or per-frame handler from escaping (ns.Safe, ns.SafeUpdate, ns.After,
-- ns.NewTicker).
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

-- Errors inside our handlers are caught so one module cannot break the others. They also go to
-- chat (once per distinct message), since most players have Lua error popups turned off.
-- `once` also passes each distinct error to the error handler only once, for handlers that run
-- every frame and would otherwise flood it.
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

---The value, or nil when it is a secret value (the client hides some unit data, such as speed or
---facing, in combat or instances); comparing or doing sums with a secret value is an error.
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

---Wraps fn so an error inside it is reported instead of escaping (timers, hooks, widget scripts).
function ns.Safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then report(err) end
    end
end

---Like ns.Safe for OnUpdate scripts: a broken handler reports each distinct error once rather
---than every frame, and keeps running in case the state that broke it goes away.
function ns.SafeUpdate(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then report(err, true) end
    end
end

---C_Timer.After with the callback guarded by ns.Safe.
function ns.After(delay, fn)
    C_Timer.After(delay, ns.Safe(fn))
end

---C_Timer.NewTicker with the callback guarded by ns.Safe; returns the ticker.
function ns.NewTicker(interval, fn)
    return C_Timer.NewTicker(interval, ns.Safe(fn))
end

-- Internal messages between modules. ns.generation counts the messages fired, so a module can keep
-- a result until anything happens (Route's leg times).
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

-- Game events.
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

-- Throttle helper: calls within `delay` seconds of the first one are merged into one call of fn,
-- made `delay` seconds after that first call (so it sees the latest state).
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
