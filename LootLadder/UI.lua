-- Named ladder manager and draggable launcher.
local addonName, LL = ...
local frame, launcher, tabContent, listContent, listScroll, heading, addButton
local tabs, rows = {}, {}
local dialog, edit, prompt, errorText, submitButton
local submitAction
local lastSelected, lastScope
local newButton, removeButton, permissionButton, status
local permissionsFrame, permissionsContent, permissionRows, permissionHint
local permissionDone, permissionTitle, refreshButton
local setupOfferedScope, setupScope, ranksReady
local openTime = 0
local inputScope, inputRevision
local syncButton, syncStatus
local raidButton, raidInfo, raidRefreshButton, guestHeading
local guestRows={}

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
    inputScope = LL:Scope()
    inputRevision = LL.CurrentRevision and LL:CurrentRevision()
    submitAction = action
    prompt:SetText(title)
    edit:SetText("")
    errorText:SetText(hint or "")
    dialog:Show()
    edit:SetFocus()
end

local function submitInput()
    if not submitAction then return end
    if not LL:SameScope(inputScope) then dialog:Hide(); LL:Print("Guild context changed. Try again."); return end
    if LL.SameRevision and not LL:SameRevision(inputRevision) then
        dialog:Hide(); LL:Print("Ladder changed; reopen and retry.");return
    end
    local ok, message, pending = submitAction(edit:GetText())
    if ok then
        dialog:Hide()
        if pending then LL:Print(message) end
        LL:RefreshUI()
    else
        errorText:SetText(message or "Invalid input.")
    end
end

local function showControl(control, allowed)
    if allowed then control:Show() else control:Hide() end
end

local permissionColumns = {
    {key="create",title="Create",center=202},
    {key="manage",title="Players",center=269},
    {key="award",title="Award",center=336},
    {key="freeze",title="Freeze",center=403},
    {key="delete",title="Delete",center=470},
}

function LL:RefreshPermissions()
    if not permissionsFrame or not permissionsFrame:IsShown() then return end
    if not self:Can("permissions") then permissionsFrame:Hide(); return end
    local ranks,ready = self:GetGuildRanks()
    ranksReady = ready == true
    local firstSetup = not self.db.settings.permissionsSetupComplete
    permissionTitle:SetText(firstSetup and "First-time Guild Setup" or "Guild Rank Permissions")
    permissionHint:SetText(ranksReady and (firstSetup and
        "Choose rank permissions, then Save & Continue. Changes sync automatically."
        or "Guild rank permissions sync from the guild master.")
        or "Waiting for guild ranks. Use Refresh Ranks or open your guild roster.")
    permissionDone:SetText(firstSetup and "Save & Continue" or "Done")
    permissionDone:SetEnabled(ranksReady or not firstSetup)
    for i,r in ipairs(ranks) do
        local row = permissionRows[i]
        if not row then
            row = CreateFrame("Frame",nil,permissionsContent)
            row:SetSize(510,30)
            row.label = text(row)
            row.label:SetPoint("LEFT",5,0)
            row.label:SetWidth(160)
            row.label:SetJustifyH("LEFT")
            row.checks = {}
            for _,col in ipairs(permissionColumns) do
                local check = CreateFrame("CheckButton",nil,row,"UICheckButtonTemplate")
                check:SetSize(26,26)
                check:SetPoint("LEFT",row,"LEFT",col.center-13,0)
                row.checks[col.key] = check
            end
            permissionRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",permissionsContent,"TOPLEFT",0,-(i-1)*30)
        row.label:SetText((r.index+1) .. ". " .. r.name)
        local allowed = self:GetRankPermissions(r.index,r.name)
        local index,name,scope = r.index,r.name,self:Scope()
        for _,col in ipairs(permissionColumns) do
            local key = col.key
            local check = row.checks[key]
            check:SetChecked(allowed[key] == true)
            check:SetEnabled(index ~= 0)
            check:SetScript("OnClick",function(b)
                local ok, message = LL:SetRankPermission(scope,index,name,key,not not b:GetChecked())
                if not ok then LL:Print(message) end
                LL:RefreshPermissions()
            end)
        end
        row:Show()
    end
    for i=#ranks+1,#permissionRows do permissionRows[i]:Hide() end
    permissionsContent:SetHeight(math.max(30,#ranks*30))
end

local function initializePermissions()
    permissionsFrame = CreateFrame("Frame","LootLadderPermissionsFrame",frame,"BackdropTemplate")
    permissionsFrame:SetSize(550,415)
    permissionsFrame:SetPoint("CENTER")
    permissionsFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    permissionsFrame:EnableMouse(true)
    permissionsFrame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    permissionsFrame:Hide()
    permissionTitle = text(permissionsFrame,"GameFontNormalLarge")
    permissionTitle:SetPoint("TOP",0,-16)
    permissionTitle:SetText("Guild Rank Permissions")
    local close = CreateFrame("Button",nil,permissionsFrame,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-3,-3)
    permissionHint = text(permissionsFrame,"GameFontHighlightSmall")
    permissionHint:SetPoint("TOP",0,-42)
    permissionHint:SetWidth(500)
    permissionHint:SetText("Guild permissions.")
    local rankLabel = text(permissionsFrame,"GameFontNormalSmall")
    rankLabel:SetPoint("TOPLEFT",20,-85)
    rankLabel:SetText("Guild rank")
    for _,col in ipairs(permissionColumns) do
        local label = text(permissionsFrame,"GameFontNormalSmall")
        label:SetPoint("TOPLEFT",permissionsFrame,"TOPLEFT",15+col.center-32,-85)
        label:SetWidth(64)
        label:SetJustifyH("CENTER")
        label:SetText(col.title)
    end
    local scroll = CreateFrame("ScrollFrame",nil,permissionsFrame,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",15,-105)
    scroll:SetPoint("BOTTOMRIGHT",-30,68)
    permissionsContent = CreateFrame("Frame",nil,scroll)
    permissionsContent:SetSize(505,30)
    scroll:SetScrollChild(permissionsContent)
    permissionRows = {}
    local note = text(permissionsFrame,"GameFontHighlightSmall")
    note:SetPoint("BOTTOM",0,45)
    note:SetText("Players = add/remove. GM access is always enabled.")
    local refresh = button(permissionsFrame,"Refresh Ranks",140,26)
    refresh:SetPoint("BOTTOMLEFT",20,12)
    refresh:SetScript("OnClick",function() LL:RetryGuildData() end)
    permissionDone = button(permissionsFrame,"Save & Continue",150,26)
    permissionDone:SetPoint("BOTTOMRIGHT",-20,12)
    permissionDone:SetScript("OnClick",function()
        if not LL:Can("permissions") or not LL:SameScope(setupScope) then
            permissionsFrame:Hide()
            LL:RetryGuildData()
            return
        end
        if not LL.db.settings.permissionsSetupComplete then
            local ok,message = LL:CompletePermissionsSetup(setupScope)
            if not ok then LL:Print(message); return end
        end
        permissionsFrame:Hide()
        LL:RefreshUI()
    end)
end

local function openPermissions()
    if not LL:Can("permissions") then return end
    setupScope = LL:Scope()
    setupOfferedScope = setupScope
    permissionsFrame:Show()
    LL:RefreshPermissions()
end

function LL:MaybeOpenGuildSetup()
    local scope = self:Scope()
    if frame:IsShown() and scope and setupOfferedScope ~= scope and self:Can("permissions")
        and not self.db.settings.permissionsSetupComplete then
        openPermissions()
    end
end

function LL:RefreshUI()
    if not frame or not LootLadderDB then return end
    local db = self.db
    if not db then return end
    local ctx = self.context
    local scope = self:Scope()
    if lastScope ~= scope then
        if dialog and dialog:IsShown() then dialog:Hide() end
        if permissionsFrame and permissionsFrame:IsShown() then permissionsFrame:Hide() end
        lastSelected = nil
        setupOfferedScope = nil
    end
    lastScope = scope
    local access = self:HasEditAccess() and "Editor" or "Read only"
    status:SetText(ctx and ((ctx.personal and "Personal mode" or (ctx.guild .. " | " .. ctx.rank)) .. " | " .. access) or "Waiting for guild/rank data...")
    local syncLabel = self.SyncStatus and self:SyncStatus() or "Local only"
    if db.syncUpdated and date then syncLabel=syncLabel.." | Updated "..date("%m/%d %H:%M",db.syncUpdated) end
    syncStatus:SetText(syncLabel)
    showControl(syncButton,ctx and not ctx.personal and self.SyncNow~=nil)
    local editable = not self.CanEditNow or self:CanEditNow()==true
    newButton:SetEnabled(editable and self:Can("create"))
    showControl(refreshButton,not ctx)
    showControl(newButton,self:Can("create"))
    showControl(removeButton,self:Can("delete"))
    showControl(permissionButton,self:Can("permissions"))
    local selected = db.settings.selectedLadder
    local ladder = self:GetLadder(selected)
    local session=ladder and ladder.raid
    local permanent=ladder and ladder.permanent==true
    local active=ladder and not session and self:ActiveRaidCount(selected) or 0
    local masterLocked=active>0
    local sessionOwner=not session or self:CanOperateRaid(selected)
    local listEditable=editable and sessionOwner and not masterLocked
    showControl(raidButton,ladder and self:Can("award"))
    raidButton:SetText(session and "End Raid / Merge" or "Start Raid")
    raidButton:SetEnabled(editable and sessionOwner and ladder~=nil and self:Can("award"))
    local rosterPending=session and self:RaidRosterPending(selected)
    local canRefresh=session and self:Can("award") and self:CanRefreshRaid(selected)
    showControl(raidRefreshButton,canRefresh)
    raidRefreshButton:SetEnabled(editable and canRefresh==true)
    if session then
        local master=db.ladders[session.masterID]
        local absent=0
        for _ in pairs(session.absent or {}) do absent=absent+1 end
        raidInfo:SetText("Master: "..(master and master.name or "Unknown").."\nOwner: "..session.owner.."  |  Awards: "..session.awardCount.."  |  Winners: "..#session.awards
            .."\nPresent: "..(#ladder.players-absent).." ranked  |  Absent: "..absent.."  |  Guests: "..#(session.guests or {})..(rosterPending and "  |  Refresh needed" or ""))
    elseif ladder then
        local label=permanent and "Permanent Master Ladder" or "Master ladder"
        raidInfo:SetText(masterLocked and (label.." locked: "..active.." active raid session(s).")
            or (permanent and "Permanent Master Ladder (cannot be deleted)" or (self:Can("award") and "Master ladder  |  Start Raid pulls your raid roster." or "Master ladder")))
    else raidInfo:SetText("") end
    removeButton:SetEnabled(listEditable and ladder~=nil and not session and not permanent)
    showControl(addButton,self:Can("manage") and not session)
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
    heading:SetText(ladder and (ladder.name .. " (" .. #ladder.players .. " players)") or
        (not ctx and "Waiting for guild data. Click Refresh Guild Data to retry."
        or (self:Can("create") and "Create a new ladder to get started." or "No ladders yet. Use Sync to request the guild lists.")))
    addButton:SetEnabled(listEditable and ladder~=nil and not session)
    local players = ladder and ladder.players or {}
    local wins={}
    if session then
        for _,entry in ipairs(db.history) do
            if entry.raidSessionID==selected and entry.charged and type(entry.chargedPlayer)=="string" then
                local key=entry.chargedPlayer:lower()
                wins[key]=(wins[key] or 0)+1
            end
        end
    end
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
        local frozen = self:IsFrozen(selected, name)
        local count=wins[name:lower()]
        local absent=session and self:IsRaidAbsent(selected,name)
        row.label:SetText(i .. ".  " .. name .. (count and (" (Loot: "..count..")") or "") .. (absent and " (Absent)" or (frozen and " (Frozen)" or "")))
        showControl(row.award,self:Can("award"))
        showControl(row.freeze,self:Can("freeze"))
        showControl(row.remove,self:Can("manage") and not session)
        row.freeze:SetText(absent and "Absent" or (frozen and "Unfreeze" or "Freeze"))
        row.label:SetTextColor(absent and 1 or (frozen and 0.45 or 1), absent and 0.65 or (frozen and 0.8 or 1), absent and 0.3 or 1)
        row.award:SetEnabled(listEditable and not frozen and not rosterPending and self:Can("award"))
        row.remove:SetEnabled(listEditable and not session and self:Can("manage"))
        local canFreeze=self:CheckLadderMutation(selected,"freeze",name)
        row.freeze:SetEnabled(listEditable and canFreeze==true and self:Can("freeze"))
        row.freeze:SetScript("OnClick", function()
            if not LL:SameScope(scope) then return end
            local ok,message,pending = LL:ToggleFreeze(selected, name)
            if not ok or pending then LL:Print(message or "Unable to change freeze.") end
            LL:RefreshUI()
        end)
        row.award:SetScript("OnClick", function()
            StaticPopup_Show("LOOTLADDER_AWARD_PLAYER", name, ladder.name, {id=selected, name=name, scope=scope, rev=LL.CurrentRevision and LL:CurrentRevision()})
        end)
        row.remove:SetScript("OnClick", function()
            local targetID, targetName = selected, name
            StaticPopup_Show("LOOTLADDER_REMOVE_PLAYER", targetName, ladder.name, {id=targetID, name=targetName, scope=scope, rev=LL.CurrentRevision and LL:CurrentRevision()})
        end)
        row:Show()
    end
    for i = #players + 1, #rows do rows[i]:Hide() end
    local guests=session and session.guests or {}
    local height=#players*28
    if #guests>0 then
        guestHeading:ClearAllPoints()
        guestHeading:SetPoint("TOPLEFT",listContent,"TOPLEFT",8,-height-8)
        guestHeading:Show()
        height=height+28
        local labels={pug="PUG",unranked="Guild member - not ranked",unknown="Guest - guild unknown"}
        for i,g in ipairs(guests) do
            local label=guestRows[i]
            if not label then
                label=text(listContent,"GameFontHighlightSmall")
                label:SetWidth(475);label:SetJustifyH("LEFT")
                guestRows[i]=label
            end
            label:ClearAllPoints()
            label:SetPoint("TOPLEFT",listContent,"TOPLEFT",8,-height-4)
            label:SetText(g.name.."  -  "..(labels[g.status] or "Guest"))
            label:Show()
            height=height+24
        end
    else guestHeading:Hide() end
    for i=#guests+1,#guestRows do guestRows[i]:Hide() end
    listContent:SetHeight(math.max(30,height))
    if lastSelected ~= selected then listScroll:SetVerticalScroll(0) end
    lastSelected = selected
    self:RefreshPermissions()
    self:MaybeOpenGuildSetup()
end

function LL:ToggleUI()
    if not frame then return end
    if frame:IsShown() then frame:Hide()
    else
        setupOfferedScope = nil
        openTime = 0
        frame:Show()
        self:RetryGuildData()
        if self.sync then self.sync:query(false) end
    end
end

function LL:UpdateLauncher()
    if not launcher then return end
    if LootLadderDB.settings.launcher.shown then launcher:Show()
    else launcher:Hide() end
end

local function submitRaidRefresh(id,roster)
    local ok,message=LL:RefreshRaidRoster(id,roster)
    if ok then LL:TrackLocalRaid(id) end
    LL:Print(message or (ok and "Raid roster refreshed." or "Unable to refresh raid roster."))
    LL:RefreshUI()
end

function LL:InitializeUI()
    frame = CreateFrame("Frame", "LootLadderMainFrame", UIParent, "BackdropTemplate")
    frame:SetSize(570, 587)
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

    newButton = button(frame, "+ New Ladder", 120, 26)
    newButton:SetPoint("TOPLEFT", 20, -46)
    newButton:SetScript("OnClick", function()
        if not LL:Can("create") then return end
        openInput("Create New Ladder", "Example: Main Ladder T1", function(value)
            return LL:CreateLadder(value)
        end)
    end)

    removeButton = button(frame,"Remove Ladder",125,26)
    removeButton:SetPoint("LEFT",newButton,"RIGHT",5,0)
    removeButton:SetScript("OnClick",function()
        if not LL:Can("delete") then return end
        local id = LL.db.settings.selectedLadder
        local ladder = LL:GetLadder(id)
        if ladder and not ladder.permanent then StaticPopup_Show("LOOTLADDER_REMOVE_LADDER",ladder.name,nil,{id=id,scope=LL:Scope(),rev=LL.CurrentRevision and LL:CurrentRevision()}) end
    end)

    permissionButton = button(frame,"Settings",110,26)
    permissionButton:SetPoint("LEFT",removeButton,"RIGHT",5,0)
    permissionButton:SetScript("OnClick",function()
        openPermissions()
        LL:RequestGuildData()
    end)

    refreshButton = button(frame,"Refresh Guild Data",165,26)
    refreshButton:SetPoint("TOPLEFT",20,-46)
    refreshButton:SetScript("OnClick",function() LL:RetryGuildData() end)

    status = text(frame,"GameFontHighlightSmall")
    status:SetPoint("TOPLEFT",20,-78)
    status:SetWidth(420)
    status:SetJustifyH("LEFT")
    syncButton = button(frame,"Sync",85,24)
    syncButton:SetPoint("TOPRIGHT",-20,-76)
    syncButton:SetScript("OnClick",function() if LL.SyncNow then LL:SyncNow() end end)
    syncStatus = text(frame,"GameFontHighlightSmall")
    syncStatus:SetPoint("TOPLEFT",20,-100)
    syncStatus:SetWidth(530)
    syncStatus:SetJustifyH("LEFT")
    local tabScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    tabScroll:SetPoint("TOPLEFT", 20, -126)
    tabScroll:SetSize(500, 86)
    tabContent = CreateFrame("Frame", nil, tabScroll)
    tabContent:SetSize(500, 86)
    tabScroll:SetScrollChild(tabContent)

    raidInfo=text(frame,"GameFontHighlightSmall")
    raidInfo:SetPoint("TOPLEFT",20,-220)
    raidInfo:SetWidth(365)
    raidInfo:SetJustifyH("LEFT")
    raidButton=button(frame,"Start Raid",145,26)
    raidButton:SetPoint("TOPRIGHT",-20,-219)
    raidButton:SetScript("OnClick",function()
        local id=LL.db.settings.selectedLadder
        local l=LL:GetLadder(id)
        if not l or not LL:Can("award") or LL:CanEditNow()~=true then return end
        local data={id=id,scope=LL:Scope(),rev=LL:CurrentRevision()}
        if l.raid then
            if not LL:CanOperateRaid(id) then return end
            local master=LL:GetLadder(l.raid.masterID)
            if master then
                StaticPopup_Show("LOOTLADDER_END_RAID",l.name,master.name,data)
            end
        else
            local roster,message=LL:CaptureRaidRoster()
            if not roster then LL:Print(message);return end
            local projected,errorMessage=LL:ProjectRaid(id,roster)
            if not projected then LL:Print(errorMessage);return end
            data.roster=roster
            if message then
                LL:Print(message)
                LL:Print("Detected raid: "..table.concat(roster,", "))
            end
            if projected.unlisted>0 then
                LL:Print("Unmatched (not on this master or name differs): "..table.concat(projected.unlistedNames,", "))
            end
            local summary=#roster.." detected: "..#projected.players.." matched, "..projected.unlisted.." unranked."
            if message then summary=summary.."\nReview the detected names in chat." end
            StaticPopup_Show("LOOTLADDER_START_RAID",l.name,summary,data)
        end
    end)

    raidRefreshButton=button(frame,"Refresh Raid Roster",145,25)
    raidRefreshButton:SetPoint("TOPRIGHT",-20,-246)
    raidRefreshButton:SetScript("OnClick",function()
        local id=LL.db.settings.selectedLadder
        if not LL:Can("award") or not LL:CanRefreshRaid(id) or LL:CanEditNow()~=true then return end
        local roster,warning=LL:CaptureRaidRoster()
        if not roster then LL:Print(warning);return end
        if warning then
            LL:Print(warning)
            LL:Print("Detected raid: "..table.concat(roster,", "))
            StaticPopup_Show("LOOTLADDER_REFRESH_RAID",warning,#roster,{id=id,scope=LL:Scope(),rev=LL:CurrentRevision(),roster=roster})
        else submitRaidRefresh(id,roster) end
    end)
    raidRefreshButton:Hide()

    heading = text(frame, "GameFontNormal")
    heading:SetPoint("TOPLEFT", 20, -277)
    heading:SetWidth(375)
    heading:SetJustifyH("LEFT")

    addButton = button(frame, "+ Add Player", 130, 26)
    addButton:SetPoint("TOPRIGHT", -20, -271)
    addButton:SetScript("OnClick", function()
        if not LL:Can("manage") then return end
        local id = LL.db.settings.selectedLadder
        if not id then return end
        openInput("Add Player", "Enter the full character name (first and surname).", function(value)
            return LL:AddPlayer(id, value)
        end)
    end)

    listScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 20, -311)
    listScroll:SetPoint("BOTTOMRIGHT", -48, 22)
    listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(495, 30)
    listScroll:SetScrollChild(listContent)
    guestHeading=text(listContent,"GameFontNormal")
    guestHeading:SetText("Unranked raid members (not on ladder)")
    guestHeading:Hide()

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

    initializePermissions()
    frame:SetScript("OnHide",function()
        dialog:Hide()
        permissionsFrame:Hide()
        setupOfferedScope = nil
    end)
    frame:SetScript("OnUpdate",function(_,elapsed)
        -- Retry automatically if the client loaded the window before guild data.
        if LL.context and (not permissionsFrame:IsShown() or ranksReady) then openTime=0; return end
        openTime = openTime + elapsed
        if openTime >= 2 then
            openTime = 0
            LL:RetryGuildData()
        end
    end)

    StaticPopupDialogs["LOOTLADDER_START_RAID"]={
        text="Start a raid session from %s?\n%s",
        button1="Start Raid",button2="Cancel",
        OnAccept=function(self,data)
            data=data or self.data
            if not data or not LL:SameScope(data.scope) or not LL:SameRevision(data.rev) then
                LL:Print("Ladder changed; reopen Start Raid.");return
            end
            local roster,message=LL:CaptureRaidRoster()
            if not roster then LL:Print(message);return end
            local confirmed={}
            for _,name in ipairs(data.roster) do confirmed[name:lower()]=true end
            if #roster~=#data.roster then LL:Print("Raid roster changed; reopen Start Raid.");return end
            for _,name in ipairs(roster) do
                if not confirmed[name:lower()] then LL:Print("Raid roster changed; reopen Start Raid.");return end
            end
            local ok,result,pending=LL:StartRaid(data.id,roster)
            LL:Print(ok and not pending and "Raid session created." or result)
            LL:RefreshUI()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,preferredIndex=3,
    }
    StaticPopupDialogs["LOOTLADDER_REFRESH_RAID"]={
        text="%s\n\nApply the %s detected names? Missing players will be frozen until seen again.",
        button1="Refresh Roster",button2="Cancel",
        OnAccept=function(self,data)
            data=data or self.data
            if not data or not LL:SameScope(data.scope) or not LL:SameRevision(data.rev) or not LL:CanRefreshRaid(data.id) then return end
            local roster,message=LL:CaptureRaidRoster()
            if not roster then LL:Print(message);return end
            local keys={}
            for _,name in ipairs(data.roster) do keys[name:lower()]=true end
            if #roster~=#data.roster then LL:Print("Roster changed; refresh again.");return end
            for _,n in ipairs(roster) do if not keys[n:lower()] then LL:Print("Roster changed; refresh again.");return end end
            submitRaidRefresh(data.id,roster)
        end,
        timeout=0,whileDead=true,hideOnEscape=true,preferredIndex=3,
    }
    StaticPopupDialogs["LOOTLADDER_END_RAID"]={
        text="Merge %s into %s? Only loot winners rotate to the bottom. This closes the raid session.",
        button1="Merge Raid",button2="Cancel",
        OnAccept=function(self,data)
            data=data or self.data
            if not data or not LL:SameScope(data.scope) or not LL:SameRevision(data.rev) then
                LL:Print("Ladder changed; reopen End Raid.");return
            end
            local ok,result,pending=LL:EndRaid(data.id)
            LL:Print(ok and not pending and "Raid merged into master ladder." or result)
            LL:RefreshUI()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,preferredIndex=3,
    }

    StaticPopupDialogs["LOOTLADDER_REMOVE_LADDER"] = {
        text = "Permanently remove %s and its player list? Previous award history will be kept.",
        button1 = "Remove Ladder", button2 = "Cancel",
        OnAccept = function(self,data)
            data = data or self.data
            if not data or not LL:SameScope(data.scope) then return end
            if LL.SameRevision and not LL:SameRevision(data.rev) then LL:Print("Ladder changed; retry.");return end
            local ok,message = LL:RemoveLadder(data.id)
            LL:Print(message)
            LL:RefreshUI()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,preferredIndex=3,
    }

    StaticPopupDialogs["LOOTLADDER_AWARD_PLAYER"] = {
        text = "Award loot to %s and move them to the lowest unfrozen position in %s?",
        button1 = "Award Loot",
        button2 = "Cancel",
        OnAccept = function(self, data)
            data = data or self.data
            if not data or not data.id or not LL:SameScope(data.scope) then return end
            if LL.SameRevision and not LL:SameRevision(data.rev) then LL:Print("Ladder changed; retry.");return end
            if LL:RaidRosterPending(data.id) then LL:Print("Wait for the raid roster update or click Refresh Raid Roster.");return end
            local ok, message, pending = LL:AwardPlayer(data.id, data.name)
            LL:Print(ok and not pending and (data.name .. " moved to the lowest unfrozen position.") or message)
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
            if data and LL:SameScope(data.scope) then
                if LL.SameRevision and not LL:SameRevision(data.rev) then LL:Print("Ladder changed; retry.");return end
                local ok, message, pending = LL:RemovePlayer(data.id, data.name)
                if not ok or pending then LL:Print(message) end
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
