-- ns.L[text]: the text in the client's language, keyed by its English. A " [context]" at the end
-- of a key tells apart texts that are the same in English; it is dropped from the English text.
-- How to write and translate texts: docs/development.md#translating.
local _, ns = ...

local strings = {} -- the client's language: key -> text
local seen = {}    -- key -> its text, worked out once (locale files load before any lookup)

ns.L = setmetatable({}, {
    __index = function(_, key)
        local v = seen[key]
        if v then return v end
        v = strings[key] or (key:gsub(" %[[^%]]*%]$", ""))
        seen[key] = v
        return v
    end,
    __newindex = function() error("ns.L is read-only: locale files fill it through ns.NewLocale", 2) end,
})

ns.locale = GetLocale and GetLocale() or "enUS"

local ignore = setmetatable({}, { __newindex = function() end })

-- The table a locale file fills in: nil for another language than the client's, and one that keeps
-- nothing for enUS, whose texts are the keys.
function ns.NewLocale(locale)
    if locale == "enUS" then return ignore end
    if locale ~= ns.locale then return nil end
    return setmetatable({}, {
        __newindex = function(_, key, text)
            if type(key) == "string" and type(text) == "string" and text ~= "" then strings[key] = text end
        end,
    })
end
