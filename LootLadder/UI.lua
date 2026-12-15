-- Named ladder manager and draggable launcher.
local addonName, LL = ...
local frame, launcher, tabContent, listContent, listScroll, heading, addButton, mode
local tabs, rows = {}, {}
local dialog, edit, prompt, errorText, submitButton
local submitAction
local lastSelected

local function button(parent, label, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height)
    b:SetText(label)
    return b
end

local function text(parent, font)
    return parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
end

local function openInput(title, hint, action)
    submitAction = action
    prompt:SetText(title)
    edit:SetText("")
    errorText:SetText(hint or "")
    dialog:Show()
    edit:SetFocus()
end

local function submitInput()
    if not submitAction then return end
    local ok, message = submitAction(edit:GetText())
    if ok then
        dialog:Hide()
        LL:RefreshUI()
    else
        errorText:SetText(message or "Invalid input.")
    end
end

function LL:RefreshUI()
    if not frame or not LootLadderDB then return end
    local db = LootLadderDB
    local selected = db.settings.selectedLadder
    local ladder = self:GetLadder(selected)
    mode:SetText(db.settings.pugMode and "PUG Mode: ON" or "PUG Mode: OFF")
    for i, id in ipairs(db.ladderOrder) do
        local item = db.ladders[id]
        local tab = tabs[i]
        if not tab then
            tab = button(tabContent, "", 160, 26)
            tabs[i] = tab
        end
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", tabContent, "TOPLEFT", ((i-1)%3)*166, -math.floor((i-1)/3)*28)
        tab:SetText(item.name)
        local fs = tab:GetFontString()
        if fs then
            fs:SetWidth(148)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
        end
        tab:SetEnabled(id ~= selected)
        tab:SetScript("OnClick", function()
            LL:SelectLadder(id)
            LL:RefreshUI()
        end)
        tab:Show()
    end
    for i = #db.ladderOrder + 1, #tabs do tabs[i]:Hide() end
    tabContent:SetHeight(math.max(30, math.ceil(#db.ladderOrder/3)*28))
    heading:SetText(ladder and (ladder.name .. " (" .. #ladder.players .. " players)") or "Create a new ladder to get started.")
    addButton:SetEnabled(ladder ~= nil)
    local players = ladder and ladder.players or {}
    for i, name in ipairs(players) do
        local row = rows[i]
        if not row then
            row = CreateFrame("Frame", nil, listContent)
            row:SetSize(495, 28)
            row.label = text(row)
            row.label:SetPoint("LEFT", 8, 0)
            row.label:SetWidth(225)
            row.label:SetJustifyH("LEFT")
            row.remove = button(row, "X", 28, 24)
            row.remove:SetPoint("RIGHT", -8, 0)
            row.award = button(row, "Award Loot", 108, 24)
            row.freeze = button(row, "Freeze", 90, 24)
            row.freeze:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
            row.award:SetPoint("RIGHT", row.freeze, "LEFT", -6, 0)
            rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, -(i-1)*28)
        row.label:SetText(i .. ".  " .. name)
        local frozen = self:IsFrozen(selected, name)
        row.freeze:SetText(frozen and "Unfreeze" or "Freeze")
        row.label:SetTextColor(frozen and 0.45 or 1, frozen and 0.8 or 1, 1)
        row.award:SetEnabled(not frozen)
        row.freeze:SetScript("OnClick", function()
            LL:ToggleFreeze(selected, name)
            LL:RefreshUI()
        end)
        row.award:SetScript("OnClick", function()
            StaticPopup_Show("LOOTLADDER_AWARD_PLAYER", name, ladder.name, {id=selected, name=name})
        end)
        row.remove:SetScript("OnClick", function()
            local targetID, targetName = selected, name
            StaticPopup_Show("LOOTLADDER_REMOVE_PLAYER", targetName, ladder.name, {id=targetID, name=targetName})
        end)
        row:Show()
    end
    for i = #players + 1, #rows do rows[i]:Hide() end
    listContent:SetHeight(math.max(30, #players*28))
    if lastSelected ~= selected then listScroll:SetVerticalScroll(0) end
    lastSelected = selected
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
    frame:SetSize(570, 510)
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

    local title = text(frame, "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -18)
    title:SetText("Loot Ladder")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)

    local newButton = button(frame, "+ New Ladder", 135, 26)
    newButton:SetPoint("TOPLEFT", 20, -46)
    newButton:SetScript("OnClick", function()
        openInput("Create New Ladder", "Example: Main Ladder T1", function(value)
            return LL:CreateLadder(value)
        end)
    end)

    mode = button(frame, "PUG Mode: OFF", 140, 26)
    mode:SetPoint("TOPRIGHT", -20, -46)
    mode:SetScript("OnClick", function()
        LootLadderDB.settings.pugMode = not LootLadderDB.settings.pugMode
        LL:RefreshUI()
    end)

    local tabScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    tabScroll:SetPoint("TOPLEFT", 20, -82)
    tabScroll:SetSize(500, 86)
    tabContent = CreateFrame("Frame", nil, tabScroll)
    tabContent:SetSize(500, 86)
    tabScroll:SetScrollChild(tabContent)

    heading = text(frame, "GameFontNormal")
    heading:SetPoint("TOPLEFT", 20, -184)
    heading:SetWidth(375)
    heading:SetJustifyH("LEFT")

    addButton = button(frame, "+ Add Player", 130, 26)
    addButton:SetPoint("TOPRIGHT", -20, -177)
    addButton:SetScript("OnClick", function()
        local id = LootLadderDB.settings.selectedLadder
        if not id then return end
        openInput("Add Player", "Enter the character name.", function(value)
            return LL:AddPlayer(id, value)
        end)
    end)

    listScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 20, -218)
    listScroll:SetPoint("BOTTOMRIGHT", -48, 22)
    listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(495, 30)
    listScroll:SetScrollChild(listContent)

    dialog = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    dialog:SetSize(360, 160)
    dialog:SetPoint("CENTER")
    dialog:SetFrameStrata("FULLSCREEN_DIALOG")
    dialog:EnableMouse(true)
    dialog:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", edgeSize=16, insets={left=4,right=4,top=4,bottom=4}})
    dialog:Hide()
    prompt = text(dialog, "GameFontNormalLarge")
    prompt:SetPoint("TOP", 0, -18)
    edit = CreateFrame("EditBox", nil, dialog, "InputBoxTemplate")
    edit:SetSize(290, 28)
    edit:SetPoint("TOP", 0, -48)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(80)
    edit:SetScript("OnEnterPressed", submitInput)
    edit:SetScript("OnEscapePressed", function() dialog:Hide() end)
    errorText = text(dialog, "GameFontHighlightSmall")
    errorText:SetPoint("TOP", 0, -82)
    errorText:SetWidth(315)
    submitButton = button(dialog, "Confirm", 110, 25)
    submitButton:SetPoint("BOTTOMLEFT", 55, 16)
    submitButton:SetScript("OnClick", submitInput)
    local cancel = button(dialog, "Cancel", 110, 25)
    cancel:SetPoint("BOTTOMRIGHT", -55, 16)
    cancel:SetScript("OnClick", function() dialog:Hide() end)
    dialog:SetScript("OnHide", function() edit:ClearFocus(); submitAction = nil end)

    StaticPopupDialogs["LOOTLADDER_AWARD_PLAYER"] = {
        text = "Award loot to %s and move them to the lowest unfrozen position in %s?",
        button1 = "Award Loot",
        button2 = "Cancel",
        OnAccept = function(self, data)
            data = data or self.data
            if not data or not data.id then return end
            local ok, message = LL:AwardPlayer(data.id, data.name)
            LL:Print(ok and (data.name .. " moved to the lowest unfrozen position.") or message)
            LL:RefreshUI()
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }

    StaticPopupDialogs["LOOTLADDER_REMOVE_PLAYER"] = {
        text = "Remove %s from %s?",
        button1 = "Remove",
        button2 = "Cancel",
        OnAccept = function(self, data)
            data = data or self.data
            if data then
                local ok, message = LL:RemovePlayer(data.id, data.name)
                if not ok then LL:Print(message) end
                LL:RefreshUI()
            end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }

    launcher = CreateFrame("Button", "LootLadderLauncher", UIParent)
    launcher:SetSize(34, 34)
    launcher:SetFrameStrata("MEDIUM")
    launcher:SetMovable(true)
    launcher:EnableMouse(true)
    launcher:RegisterForDrag("LeftButton")
    launcher:SetClampedToScreen(true)
    local art = launcher:CreateTexture(nil, "ARTWORK")
    art:SetAllPoints()
    art:SetTexture("Interface\\AddOns\\LootLadder\\media\\launcher.tga")
    launcher:SetScript("OnMouseDown", function() art:SetVertexColor(0.8, 0.8, 0.8) end)
    launcher:SetScript("OnMouseUp", function() art:SetVertexColor(1, 1, 1) end)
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
