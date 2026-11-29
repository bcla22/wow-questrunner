-- Options under Game Menu > Options > AddOns > QuestRunner: a main page and one sub-page per
-- settings page (Route planning, Tracker, ...), listed under QuestRunner in the AddOns tree the
-- way bigger addons do it. Pages, their sections and every widget are built from the definitions
-- in Core/Settings.lua, so a new setting appears here automatically. A setting with a parent is
-- indented under it and greyed out while the parent is off.
local _, ns = ...

local Panel = {}
ns.SettingsPanel = Panel

local INDENT = 22
local WIDGET_X = 280

local widgets = {}      -- every widget, for refreshing
Panel.widgets = {}      -- setting key -> widget, for tests and debugging
Panel.pages = {}        -- { key, def = page, frame, category }
local mainCategory

local function refreshAll()
    for _, w in ipairs(widgets) do w:Refresh() end
end

local function addTooltip(frame, d)
    if not d.tip then return end
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(d.label)
        GameTooltip:AddLine(d.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Greys a widget's label and controls out while its parent switch is off.
local function applyEnabled(holder, d, label, controls)
    local on = ns.Settings:ParentOn(d.key)
    holder.enabled = on
    if label then
        if on then label:SetTextColor(1, 1, 1) else label:SetTextColor(0.5, 0.5, 0.5) end
    end
    for _, c in ipairs(controls) do c:SetEnabled(on) end
end

local function checkbox(parent, d, x, y)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb:SetSize(24, 24)
    local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    label:SetText(d.label)
    cb:SetScript("OnClick", function(self) ns.Settings:Set(d.key, self:GetChecked() and true or false) end)
    addTooltip(cb, d)
    function cb:Refresh()
        self:SetChecked(ns.Settings:Get(d.key))
        applyEnabled(self, d, label, { self })
    end
    return cb, 26
end

local function choice(parent, d, x, y)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", x + 4, y - 5)
    label:SetText(d.label)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(230, 22)
    btn:SetPoint("TOPLEFT", WIDGET_X, y)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", function(_, mouse)
        local cur = ns.Settings:Get(d.key)
        local idx = 1
        for i, c in ipairs(d.choices) do if c.value == cur then idx = i end end
        idx = idx + (mouse == "RightButton" and -1 or 1)
        if idx > #d.choices then idx = 1 elseif idx < 1 then idx = #d.choices end
        ns.Settings:Set(d.key, d.choices[idx].value)
    end)
    addTooltip(btn, { label = d.label, tip = (d.tip and (d.tip .. "\n") or "") .. "Left-click: next option. Right-click: previous." })
    function btn:Refresh()
        local cur = ns.Settings:Get(d.key)
        for _, c in ipairs(d.choices) do if c.value == cur then self:SetText(c.label) end end
        applyEnabled(self, d, label, { self })
    end
    return btn, 28
end

local function number(parent, d, x, y)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", x + 4, y - 5)
    label:SetText(d.label)
    local minus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    minus:SetSize(26, 22)
    minus:SetPoint("TOPLEFT", WIDGET_X, y)
    minus:SetText("-")
    local value = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    value:SetPoint("LEFT", minus, "RIGHT", 6, 0)
    value:SetWidth(50)
    local plus = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    plus:SetSize(26, 22)
    plus:SetPoint("LEFT", value, "RIGHT", 6, 0)
    plus:SetText("+")
    minus:SetScript("OnClick", function() ns.Settings:Set(d.key, ns.Settings:Get(d.key) - d.step) end)
    plus:SetScript("OnClick", function() ns.Settings:Set(d.key, ns.Settings:Get(d.key) + d.step) end)
    addTooltip(minus, d)
    addTooltip(plus, d)
    local holder = {}
    function holder:Refresh()
        local v = ns.Settings:Get(d.key)
        value:SetText(d.step < 1 and ("%.1f"):format(v) or tostring(v))
        applyEnabled(self, d, label, { minus, plus })
    end
    return holder, 28
end

local BUILDERS = { bool = checkbox, choice = choice, number = number }

-- How deep a setting sits under its parents (0 = top level).
local function depth(d)
    local n, p = 0, d.parent
    while p do
        n = n + 1
        local pd = ns.Settings.byKey[p]
        p = pd and pd.parent
    end
    return n
end

local function button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- One scrolling page: title, description, then each section with its settings.
local function buildPage(p, isMain)
    local frame = CreateFrame("Frame", isMain and "QuestRunnerSettingsPanel" or nil)
    frame.name = p.name

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -28, 4)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(600, 100)
    scroll:SetScrollChild(content)
    frame:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(400, w - 40)) end)

    local title = content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText(isMain and ("QuestRunner |cff888888" .. ns.version .. "|r") or ("QuestRunner: " .. p.name))
    local sub = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetPoint("RIGHT", content, "RIGHT", -16, 0)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(true)
    sub:SetText(p.desc .. (isMain and "" or "  Changes apply immediately."))

    local y = -56
    local function header(text)
        y = y - 10
        local h = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h:SetPoint("TOPLEFT", 12, y)
        h:SetText(text)
        local rule = content:CreateTexture(nil, "ARTWORK")
        rule:SetColorTexture(1, 0.82, 0, 0.25)
        rule:SetHeight(1)
        rule:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -3)
        rule:SetPoint("RIGHT", content, "RIGHT", -16, 0)
        y = y - 22
    end

    for si, sec in ipairs(p.sections) do
        header(sec.name)
        for _, d in ipairs(sec.defs) do
            local w, h = BUILDERS[d.type](content, d, 16 + depth(d) * INDENT, y)
            widgets[#widgets + 1] = w
            Panel.widgets[d.key] = w
            y = y - h
        end
        -- The main page lists the other pages after its first section.
        if isMain and si == 1 then
            header("Pages")
            for _, other in ipairs(ns.Settings.pages) do
                if other.key ~= "main" then
                    local b = button(content, other.name, 170, function() Panel.Open(other.key) end)
                    b:SetPoint("TOPLEFT", 16, y)
                    local desc = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    desc:SetPoint("LEFT", b, "RIGHT", 10, 0)
                    desc:SetPoint("RIGHT", content, "RIGHT", -16, 0)
                    desc:SetJustifyH("LEFT")
                    desc:SetText(other.desc)
                    y = y - 28
                end
            end
        end
    end

    y = y - 14
    if isMain then
        local plan = button(content, "Re-plan route now", 160, function() ns.Route.Plan("settings panel") end)
        plan:SetPoint("TOPLEFT", 16, y)
        local tips = button(content, "Show tips in chat", 160, function() SlashCmdList.QUESTRUNNER("tips") end)
        tips:SetPoint("LEFT", plan, "RIGHT", 10, 0)
        local reset = button(content, "Reset everything", 160, function() ns.Settings:Reset() end)
        reset:SetPoint("LEFT", tips, "RIGHT", 10, 0)
    else
        local reset = button(content, "Reset this page", 160, function() ns.Settings:ResetPage(p.key) end)
        reset:SetPoint("TOPLEFT", 16, y)
    end
    content:SetHeight(-y + 40)

    frame:SetScript("OnShow", refreshAll)
    return frame
end

local function build()
    local modern = Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
    for _, p in ipairs(ns.Settings.pages) do
        local isMain = p.key == "main"
        local frame = buildPage(p, isMain)
        local entry = { key = p.key, def = p, frame = frame }
        if modern then
            if isMain then
                mainCategory = Settings.RegisterCanvasLayoutCategory(frame, p.name)
                entry.category = mainCategory
            elseif Settings.RegisterCanvasLayoutSubcategory then
                entry.category = Settings.RegisterCanvasLayoutSubcategory(mainCategory, frame, p.name)
            end
        elseif InterfaceOptions_AddCategory then
            if not isMain then frame.parent = "QuestRunner" end
            InterfaceOptions_AddCategory(frame)
        end
        Panel.pages[#Panel.pages + 1] = entry
    end
    if modern and mainCategory then Settings.RegisterAddOnCategory(mainCategory) end
    refreshAll()
end

---Opens the options at a page ("route", "tracker", ...; the main page when nil or unknown).
---@return boolean found the page was known
function Panel.Open(key)
    local target
    for _, e in ipairs(Panel.pages) do
        if e.key == (key or "main") then target = e end
    end
    local found = target ~= nil
    target = target or Panel.pages[1]
    if not target then return false end
    if Settings and Settings.OpenToCategory and (target.category or mainCategory) then
        Settings.OpenToCategory((target.category or mainCategory):GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- Called twice: the first call only opens the frame on older clients.
        InterfaceOptionsFrame_OpenToCategory(target.frame)
        InterfaceOptionsFrame_OpenToCategory(target.frame)
    end
    return found
end

ns.On("INIT", build)
ns.On("SETTING_CHANGED", function()
    for _, e in ipairs(Panel.pages) do
        if e.frame:IsVisible() then refreshAll(); return end
    end
end)
