local _, ns = ...
local L = ns.L

local HELP = {
    L["/qr - turn the addon on/off"],
    L["/qr plan - re-plan the route now"],
    L["/qr list - show/hide the turn-in tracker"],
    L["/qr objectives [off|along|all] - open quest objectives in the route"],
    L["/qr dungeon [name|remove name|off] - prepare for dungeons: list them, add one, take one off, or stop"],
    L["/qr config [page] - open the settings (pages: %s)"],
    L["/qr set <key> <value> - change a setting (/qr get lists keys)"],
    L["/qr get [key|page] - show settings, all or one page"],
    L["/qr reset - restore default settings"],
    L["/qr debug - print the current route and why quests were skipped"],
    L["/qr report - open a window with what a bug report needs, ready to copy"],
    L["/qr tips - how to get the most out of QuestRunner"],
    L["/qr unskip - bring back the quests you skipped from a menu"],
    L["/qr announce - post the route to party or raid chat"],
}

-- The settings pages /qr config opens, "main" aside.
local function pageKeys()
    local keys = {}
    for _, p in ipairs(ns.Settings.pages) do if p.key ~= "main" then keys[#keys + 1] = p.key end end
    return table.concat(keys, ", ")
end

local function findOne(text, message)
    local found = ns.Goal.Find(text)
    if #found == 1 then return found[1] end
    if #found == 0 then
        ns.Print(L["no dungeon called \"%s\". /qr dungeon lists the ones with quests for you."]:format(text))
    else
        local names = {}
        for i, f in ipairs(found) do
            if i > 8 then names[#names + 1] = "..."; break end
            names[#names + 1] = f.name
        end
        ns.Print(message:format(text, table.concat(names, L[", "])))
    end
    return nil
end

local function dungeonCommand(rest)
    local Goal = ns.Goal
    local arg = rest:lower()
    if arg == "off" or arg == "stop" or arg == "none" then
        if Goal.Get() then Goal.Clear() else ns.Print(L["you are not preparing for a dungeon."]) end
        return
    end
    if not ns.QuestData.ready then
        ns.Print(L["Questie's data isn't ready yet; try again in a moment."])
        return
    end
    local removeWhat = rest:match("^[Rr][Ee][Mm][Oo][Vv][Ee]%s+(.+)$")
    if removeWhat then
        local d = findOne(removeWhat, L["several dungeons match \"%s\": %s. Type more of the name to take it off."])
        if d and not Goal.Remove(d.areaId) then ns.Print(L["you are not preparing for %s."]:format(d.name)) end
        return
    end
    if arg == "" then
        local g = Goal.Get()
        if g then
            local names = {}
            for _, id in ipairs(g.list) do names[#names + 1] = Goal.Name(id) or "?" end
            ns.Print(L["preparing for %s (/qr dungeon remove <name> to take one off, /qr dungeon off to stop)."]:format(
                Goal.JoinNames(names, ns.Settings:Get("dungeonOrder"))))
        end
        if not ns.QuestData.DungeonQuestsReady() then
            ns.Print(L["still reading Questie's quests; try again in a moment."])
            return
        end
        local list = Goal.ListDungeons()
        if #list == 0 then ns.Print(L["no dungeon has quests you can take right now."]); return end
        ns.Print(L["dungeons with quests for you (/qr dungeon <name> to add one):"])
        for _, e in ipairs(list) do
            ns.Print((Goal.Has(e.areaId) and L["- %s: %s (preparing)"] or L["- %s: %s"]):format(e.label,
                e.total > 0 and ns.Util.Plural(e.total, "quest") or e.reason))
        end
        return
    end
    local d = findOne(rest, L["several dungeons match \"%s\": %s. Type more of the name to pick one."])
    if d and not Goal.Add(d.areaId) then ns.Print(L["already preparing for %s."]:format(d.name)) end
end

local function dumpRoute()
    local r = ns.Route.current
    if not r then
        ns.Print(ns.Route.waitingForPosition and L["no route. (waiting for a position outside instances)"] or L["no route."])
        ns.Print("data: " .. ns.QuestData.Describe())
        return
    end
    ns.Print(("route: %d stops, ~%d min, solver %s, planned for: %s"):format(#r.legs, (r.total or 0) / 60 + 0.5, r.method or "?", r.reason or "?"))
    ns.Print(("flights: %s, %d flight points known%s, ground speed %.1f yd/s, path factor %.1f"):format(
        ns.Settings:Get("useFlights") and "on" or "off", ns.Flights.KnownCount(),
        ns.Settings:Get("flightsAssumeAll") and " (assuming all)" or "", ns.Flights.GroundSpeed(), ns.Settings:Get("walkFactor")))
    ns.Print("hearth:", r.hearth and ("available (" .. (GetBindLocation() or "?") .. ")") or ("not used - " .. (r.hearthWhy or "?")))
    for i, leg in ipairs(r.legs) do
        local c = leg.cand
        local titles = {}
        local st = leg.stop
        if st.kind == "objective" then
            titles[1] = ("objective %d of %s [%d], %s area of %d spawns, r %d yd"):format(st.objIndex, st.quest.title,
                st.quest.questID, c.name or "?", c.count or 1, c.radius or 0)
        end
        for _, q in ipairs(st.quests) do
            titles[#titles + 1] = q.title .. " [" .. q.questID .. "]" .. (q.objectives and " (after its objectives)" or "")
        end
        for _, q in ipairs(st.pickups or {}) do titles[#titles + 1] = "pick up " .. q.title .. " [" .. q.questID .. "]" end
        if st.kind == "entrance" then titles[#titles + 1] = "dungeon entrance (goal)" end
        local way = {}
        for _, step in ipairs(leg.steps or {}) do
            if step.kind ~= "walk" then
                way[#way + 1] = ("%s %s -> %s%s"):format(step.kind, step.from.name, step.to.name,
                    step.from.fm and (" (flight master " .. step.from.fm .. ")") or "")
            end
        end
        local fly = #way > 0 and (" [" .. table.concat(way, ", then ") .. "]") or ""
        ns.Print(("%d. %s%s @ map %d (%.1f, %.1f)%s%s, leg ~%ds: %s"):format(i, leg.viaHearth and "[hearth] " or "",
            leg.stop.name, c.map, c.mx * 100, c.my * 100, c.dungeon and " dungeon entrance" or "", fly, leg.cost or 0,
            table.concat(titles, "; ")))
    end
    local g = r.goal
    if g then
        ns.Print(("dungeon goal: %s [%s], %d of %d quests%s%s, %d to pick up, %d earlier quests open, entrance %s, Questie check %s"):format(
            g.name, table.concat((ns.Goal.Get() or { list = {} }).list, ","), g.have, g.total, g.loading and " (reading quests)" or "", g.ready and " (ready)" or "",
            #g.pickups, g.chainActive, g.entrance and "known" or "unknown",
            ns.QuestData.HasDoableCheck() and "used" or "not available"))
        for _, l in ipairs(g.left) do
            ns.Print("goal quest left out:", l.title, "[" .. l.questID .. "]", l.dungeon and ("(" .. l.dungeon .. ")") or "", "-", l.reason)
        end
    end
    for _, q in ipairs(r.unknown or {}) do ns.Print("not in data:", q.title, "[" .. q.questID .. "]") end
    for _, q in ipairs(r.hidden or {}) do ns.Print("unticked in quest log (left out):", q.title, "[" .. q.questID .. "]") end
    for _, s in ipairs(r.skipped or {}) do ns.Print("skipped:", s.quest.title, "[" .. s.quest.questID .. "] -", s.reason) end
    ns.Print(("objectives: %s%s"):format(ns.Settings:Describe("objectives"),
        ns.Objectives.HasData() and "" or " - quest data not loaded yet"))
    for _, l in ipairs(r.objLeft or {}) do
        ns.Print("objective not in route:", l.quest.title, "[" .. l.quest.questID .. "]",
            l.text ~= l.quest.title and ("(" .. l.text .. ")") or "", "-", l.reason)
    end
    ns.Print("data: " .. ns.QuestData.Describe())
end

local ISSUES = "https://github.com/bcla22/wow-questrunner/issues/new/choose"

local function debugDump()
    dumpRoute()
    ns.MapLines.Diagnose()
    ns.Walks.Diagnose()
end

---The lines fn prints with ns.Print, instead of printing them (an error inside ends the list).
local function collect(fn)
    local lines = {}
    local print = ns.Print
    ns.Print = function(...) lines[#lines + 1] = strjoin(" ", tostringall(...)) end
    local ok, err = pcall(fn)
    ns.Print = print
    if not ok then lines[#lines + 1] = "error: " .. tostring(err) end
    return lines
end

local reportFrame

local function reportWindow()
    if reportFrame then return reportFrame end
    local f = CreateFrame("Frame", "QuestRunnerReportFrame", UIParent)
    f:SetSize(560, 380)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.85)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetPoint("TOPRIGHT", -32, -10)
    title:SetJustifyH("LEFT")
    title:SetText(L["Copy this into your bug report: Ctrl+A, then Ctrl+C."])
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", -30, 12)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(510)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    -- Typing doesn't change the report: put the text back.
    edit:SetScript("OnTextChanged", ns.Safe(function(self, user)
        if user and f.text then self:SetText(f.text); self:HighlightText() end
    end))
    scroll:SetScrollChild(edit)
    f.edit = edit
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestRunnerReportFrame") end -- Escape closes it
    reportFrame = f
    return f
end

---The text of a bug report: versions, then everything /qr debug prints.
function ns.ReportText()
    local version, build, _, interface = GetBuildInfo()
    local lines = {
        ("QuestRunner %s bug report"):format(ns.version),
        ("client: %s (build %s), interface %s, %s"):format(tostring(version), tostring(build), tostring(interface), ns.locale),
        "",
    }
    for _, l in ipairs(collect(debugDump)) do lines[#lines + 1] = (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    return table.concat(lines, "\n")
end

local function showReport()
    local f = reportWindow()
    f.text = ns.ReportText()
    f:Show()
    f.edit:SetText(f.text)
    f.edit:SetFocus()
    f.edit:HighlightText()
    ns.Print(L["copy the report from the window into a new issue at %s"]:format(ISSUES))
end

---/qr apidump: the name of every global, and of every function in a C_* namespace, saved for
---tools/build_api.py. /qr apidump clear forgets them (the list is large).
local function apiDump(arg)
    if arg == "clear" then
        QuestRunnerDB.apiDump = nil
        ns.Print(L["the saved list of the game's functions is removed."])
        return
    end
    local names = {}
    for k, v in pairs(_G) do
        if type(k) == "string" then
            names[#names + 1] = k
            if type(v) == "table" and k:match("^C_%u") then
                pcall(function()
                    for fk, fv in pairs(v) do
                        if type(fk) == "string" and type(fv) == "function" then names[#names + 1] = k .. "." .. fk end
                    end
                end)
            end
        end
    end
    table.sort(names)
    local version, build, _, interface = GetBuildInfo()
    QuestRunnerDB.apiDump = { client = version, build = build, interface = interface, names = table.concat(names, "\n") }
    ns.Print(L["saved %d names of the game's functions. /reload or log out to write them to disk, then run make api in the QuestRunner repository. /qr apidump clear removes them."]:format(#names))
end

---Tips for a new player, tailored to what this character still lacks.
local function showTips()
    ns.Print("|cffffd100" .. L["getting started"] .. "|r")
    ns.Print(L["- Completed quests are routed by themselves. Follow the arrow or the tracker, and talk to each NPC: quests are turned in for you."])
    if ns.Flights.KnownCount() == 0 and not ns.Settings:Get("flightsAssumeAll") then
        ns.Print(L["- Open any flight master once on each continent. The game only shows addons your flight points while that map is open, and after that the route can use flights."])
    end
    if not (QuestRunnerCharDB and QuestRunnerCharDB.hearth) then
        ns.Print(L["- Bind your hearthstone at an inn (or use it once) so the route knows where it takes you."])
    end
    ns.Print(L["- Right-click the tracker's title or a stop for options: skip a stop, change open objectives, compact mode, announce to your group."])
    ns.Print(L["- Bind keys under Key Bindings > AddOns > QuestRunner: target the next NPC, use the quest item, re-plan."])
    ns.Print(L["- Everything can be switched off in /qr config. /qr tips shows this again."])
end

local function listSettings(filter)
    local S = ns.Settings
    local onePage = filter and S.Page(filter)
    local lastPage
    for _, d in ipairs(S.defs) do
        if not filter or d.key == filter or (onePage and d.page == filter) then
            if not (filter and not onePage) and d.page ~= lastPage then
                lastPage = d.page
                ns.Print(("|cffffd100%s|r (/qr config %s)"):format(S.Page(d.page).name, d.page))
            end
            local extra = ""
            if d.type == "choice" then
                local vals = {}
                for _, c in ipairs(d.choices) do vals[#vals + 1] = c.value end
                extra = " [" .. table.concat(vals, "|") .. "]"
            elseif d.type == "number" then
                extra = (" [%s-%s]"):format(d.min, d.max)
            elseif d.type == "bool" then
                extra = " [on|off]"
            end
            ns.Print(("%s = %s%s  |cff888888%s|r"):format(d.key, ns.Settings:Describe(d.key), extra, d.label))
        end
    end
end

SLASH_QUESTRUNNER1 = "/qr"
SLASH_QUESTRUNNER2 = "/questrunner"
SlashCmdList.QUESTRUNNER = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    local S = ns.Settings
    if cmd == "" then
        S:Set("enabled", not S:Get("enabled"))
        ns.Print(S:Get("enabled") and L["enabled."] or L["disabled."])
    elseif cmd == "on" or cmd == "off" then
        S:Set("enabled", cmd == "on")
        ns.Print(cmd == "on" and L["enabled."] or L["disabled."])
    elseif cmd == "plan" then
        ns.Route.Plan("slash command")
    elseif cmd == "objectives" or cmd == "obj" then
        local v = rest:lower()
        if v == "" then
            local order = { off = "along", along = "all", all = "off" }
            v = order[S:Get("objectives")] or "along"
        end
        if S:Set("objectives", v) then ns.Print(L["objectives: %s"]:format(S:Describe("objectives")))
        else ns.Print(L["use /qr objectives off, along or all"]) end
    elseif cmd == "dungeon" or cmd == "dungeons" or cmd == "prepare" then
        dungeonCommand(rest)
    elseif cmd == "list" or cmd == "tracker" then
        ns.Tracker.Toggle()
    elseif cmd == "config" or cmd == "options" then
        local key = rest:lower()
        if not ns.SettingsPanel.Open(key ~= "" and key or nil) and key ~= "" then
            ns.Print(L["no settings page \"%s\"; the pages are %s."]:format(key, pageKeys()))
        end
    elseif cmd == "set" then
        local key, value = rest:match("^(%S+)%s+(.+)$")
        if not key then ns.Print(L["usage: /qr set <key> <value>"]); return end
        local parsed = S:ParseValue(key, value)
        local ok, err = S:Set(key, parsed)
        if ok then ns.Print(key, "=", S:Describe(key)) else ns.Print(L["cannot set %s: %s"]:format(key, err)) end
    elseif cmd == "get" then
        listSettings(rest ~= "" and rest or nil)
    elseif cmd == "reset" then
        S:Reset()
        ns.Print(L["settings reset to defaults."])
    elseif cmd == "tips" then
        showTips()
    elseif cmd == "unskip" then
        if ns.Route.HasSkipped() then
            ns.Route.Unskip()
            ns.Print(L["skipped quests are back in the route."])
        else
            ns.Print(L["no quests are skipped."])
        end
    elseif cmd == "announce" then
        ns.Menu.Announce()
    elseif cmd == "debug" then
        debugDump()
    elseif cmd == "report" then
        showReport()
    elseif cmd == "apidump" then
        apiDump(rest:lower())
    else
        for _, line in ipairs(HELP) do ns.Print(line:format(pageKeys())) end
    end
end

ns.On("LOGIN", function()
    if QuestRunnerCharDB.tipsShown then return end
    ns.After(10, function()
        if not ns.Settings:Get("enabled") then return end
        QuestRunnerCharDB.tipsShown = true
        showTips()
    end)
end)
