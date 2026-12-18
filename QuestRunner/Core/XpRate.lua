-- The player's recent XP per second, measured while playing, for weighing quests by XP
-- (Objectives.Select, the xpWeighting experiment). Saved per character in QuestRunnerCharDB.xpRate = { xp, sec, level }.
local _, ns = ...

local XpRate = {}
ns.XpRate = XpRate

XpRate.IDLE_CAP = 300     -- s: most time counted between two XP gains (time away isn't a rate)
XpRate.HALF_LIFE = 3600   -- s counted: older XP fades, so the rate follows the current level band
XpRate.MIN_SECONDS = 900  -- s counted before the rate is trusted
XpRate.LEVEL_JUMP = 3     -- levels: a bigger jump since the rate was measured starts it again

local last -- { xp, max, level, at }: the previous reading

local function saved()
    local db = QuestRunnerCharDB
    db.xpRate = db.xpRate or { xp = 0, sec = 0 }
    return db.xpRate
end

local function read()
    local xp = ns.Plain(UnitXP("player"))
    local max = ns.Plain(UnitXPMax("player"))
    local level = ns.Plain(UnitLevel("player"))
    if type(xp) ~= "number" or type(max) ~= "number" or type(level) ~= "number" then return nil end
    return { xp = xp, max = max, level = level, at = GetTime() }
end

-- Measured only while the experiment is on; a reading after a gap starts afresh.
local function sample()
    if not ns.Settings:Experiment("xpWeighting") then last = nil; return end
    local now = read()
    if not now then return end
    local r = saved()
    if r.level and math.abs(now.level - r.level) > XpRate.LEVEL_JUMP then r.xp, r.sec = 0, 0 end
    r.level = now.level
    if last then
        -- PLAYER_XP_UPDATE can come before UnitLevel says the new level: XP that fell is a level-up.
        if now.level == last.level and now.xp < last.xp then now.level = last.level + 1 end
        local gained
        if now.level == last.level then
            gained = now.xp - last.xp
        elseif now.level == last.level + 1 then
            gained = (last.max - last.xp) + now.xp
        end
        if gained then ns.Util.RateAdd(r, gained, now.at - last.at, XpRate.IDLE_CAP, XpRate.HALF_LIFE) end
    end
    last = now
end

local function atMaxLevel()
    local level = ns.Plain(UnitLevel("player"))
    return GetMaxPlayerLevel and type(level) == "number" and level >= GetMaxPlayerLevel()
end

---XP per second, or nil when it isn't known yet (or the player can't earn XP).
function XpRate.PerSecond()
    if atMaxLevel() then return nil end
    return ns.Util.RatePerSecond(QuestRunnerCharDB and QuestRunnerCharDB.xpRate, XpRate.MIN_SECONDS)
end

---For /qr debug.
function XpRate.Describe()
    local sec = (QuestRunnerCharDB and QuestRunnerCharDB.xpRate or {}).sec or 0
    local ps = XpRate.PerSecond()
    return ("xp rate: %s (%d min counted, %d needed)%s"):format(ps and ("%d XP/min"):format(ps * 60 + 0.5) or "not known yet",
        sec / 60, XpRate.MIN_SECONDS / 60, atMaxLevel() and ", max level" or "")
end

ns.On("LOGIN", function()
    last = nil
    sample()
    ns.RegisterPlayerEvent("PLAYER_XP_UPDATE", sample)
end)

return XpRate
