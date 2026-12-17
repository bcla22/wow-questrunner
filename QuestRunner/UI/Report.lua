-- A window holding a bug report (/qr report), selected and ready to copy.
local _, ns = ...
local L = ns.L

local Report = {}
ns.Report = Report

local frame

local function window()
    if frame then return frame end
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
    edit:SetScript("OnEscapePressed", ns.Safe(function() f:Hide() end))
    -- Typing doesn't change the report: put the text back.
    edit:SetScript("OnTextChanged", ns.Safe(function(self, user)
        if user then self:SetText(f.text); self:HighlightText() end
    end))
    scroll:SetScrollChild(edit)
    f.edit = edit
    if UISpecialFrames then table.insert(UISpecialFrames, "QuestRunnerReportFrame") end
    frame = f
    return f
end

function Report.Show(text)
    local f = window()
    f.text = text
    f:Show()
    f.edit:SetText(text)
    f.edit:SetFocus()
    f.edit:HighlightText()
end
