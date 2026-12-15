-- UI: draggable launcher, independent of minimap shape or replacement addon.
local addonName, LL = ...

local frame
local launcher
local summary

function LL:RefreshUI()
    if not summary or not LootLadderDB then return end
    local s = LootLadderDB.settings
    local main = self:GetLadder("main")
    local alt = self:GetLadder("alt")
    local lines = {
        "Tier: " .. s.tier,
        "Mode: " .. (s.pugMode and "PUG (manual /roll)" or "Guild (Suicide Kings)"),
        "Main ladder (" .. #main .. "):",
    }
    for i, name in ipairs(main) do
        lines[#lines + 1] = "  " .. i .. ". " .. name
    end
    lines[#lines + 1] = "Alt ladder (" .. #alt .. "):"
    for i, name in ipairs(alt) do
        lines[#lines + 1] = "  " .. i .. ". " .. name
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Use /lootladder help for commands."
    summary:SetText(table.concat(lines, "\n"))
end

function LL:ToggleUI()
    if not frame then return end
    if frame:IsShown() then frame:Hide()
    else self:RefreshUI(); frame:Show() end
end

function LL:UpdateLauncher()
    if not launcher then return end
    if LootLadderDB.settings.launcher.shown then launcher:Show()
    else launcher:Hide() end
end

function LL:InitializeUI()
    frame = CreateFrame("Frame", "LootLadderMainFrame", UIParent, "BackdropTemplate")
    frame:SetSize(410, 390)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    frame:Hide()

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -18)
    title:SetText("Loot Ladder")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)

    local mode = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    mode:SetSize(140, 25)
    mode:SetPoint("TOPLEFT", 18, -48)
    mode:SetText("Toggle PUG mode")
    mode:SetScript("OnClick", function()
        LootLadderDB.settings.pugMode = not LootLadderDB.settings.pugMode
        LL:RefreshUI()
    end)

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -84)
    scroll:SetPoint("BOTTOMRIGHT", -32, 18)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(350, 700)
    scroll:SetScrollChild(content)
    summary = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    summary:SetPoint("TOPLEFT", 4, -4)
    summary:SetWidth(335)
    summary:SetJustifyH("LEFT")
    summary:SetJustifyV("TOP")

    launcher = CreateFrame("Button", "LootLadderLauncher", UIParent, "BackdropTemplate")
    launcher:SetSize(34, 34)
    launcher:SetFrameStrata("MEDIUM")
    launcher:SetMovable(true)
    launcher:EnableMouse(true)
    launcher:RegisterForDrag("LeftButton")
    launcher:SetClampedToScreen(true)
    launcher:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
    launcher:SetBackdropColor(0.12, 0.12, 0.16, 0.9)
    local letters = launcher:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    letters:SetPoint("CENTER")
    letters:SetText("LL")
    launcher:SetScript("OnDragStart", launcher.StartMoving)
    launcher:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local ux, uy = UIParent:GetCenter()
        if x and ux then
            local scale = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
            local s = LootLadderDB.settings.launcher
            s.point, s.x, s.y = "CENTER", (x - ux) * scale, (y - uy) * scale
            self:ClearAllPoints()
            self:SetPoint("CENTER", UIParent, "CENTER", s.x, s.y)
        end
    end)
    launcher:SetScript("OnClick", function() LL:ToggleUI() end)
    launcher:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Loot Ladder")
        GameTooltip:AddLine("Click: Open  |  Drag: Move", 1, 1, 1)
        GameTooltip:Show()
    end)
    launcher:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local s = LootLadderDB.settings.launcher
    launcher:SetPoint(s.point or "CENTER", UIParent, "CENTER", s.x or 160, s.y or 90)
    self:UpdateLauncher()
    self:RefreshUI()
end
