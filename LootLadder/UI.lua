-- Named ladder manager and draggable launcher.
local addonName, LL = ...
local frame, launcher, tabContent, listContent, listScroll, heading, addButton, guildImportButton
local guildImport={rows={},low=45,high=60,page=1}
local tabs, rows = {}, {}
local dialog, edit, prompt, errorText, submitButton
local submitAction
local lastSelected, lastScope
local newButton, removeButton, permissionButton, status
local permissionsFrame, permissionsContent, permissionRows, permissionHint
local permissionDone, permissionTitle, refreshButton
local setupOfferedScope, setupScope, ranksReady
local openTime, themeTime = 0, 0
local inputScope, inputRevision
local syncButton, syncStatus, hostButton
local raidButton, raidInfo, raidRefreshButton, guestHeading
local guestRows={}
local awardFrame, awardEdit, awardCharge, awardDetails, awardPreview, awardError, awardConfirm
local awardData
local historyFrame, historyButton, historyContent, historyFilter, historyPageText, historyNewer, historyOlder, historyUndo, historyHint, historyEmpty, historyClear
local historyRows,historyIndices={},{}
local historyPage,historySelectedOnly=1,false
local HISTORY_PAGE=7
local helpFrame,helpButton,helpScroll,helpContent,helpTitle,helpBody
local helpTabs={}
local helpPage=1
local helpPages={
    {title="Getting Started",body=[[Open Loot Ladder using the movable ladder icon or /lootladder.

Guild masters: open Settings, assign rank permissions and save. Guild members may view synchronized ladders without editing.

Press Sync to request the latest data. Wait for the sync host and current revision before making changes. The active guild and your access appear at the top of the window.

Guild Theme uses your own guild's tabard colors and emblem as a subtle background. Change opacity or turn it off at any rank; no preferences are synchronized.]]},
    {title="Master Ladders",body=[[The permanent Master Ladder holds your guild's overall loot priority. It cannot be deleted.

Use + New Ladder for additional lists, such as Main Ladder T1 or Alt Ladder T1. Select a tab to work with that ladder.

+ Add Player adds a character to the bottom. Enter their full name including surname. Edit corrects a name across ladders and loot recipients without moving its slot; merge affected raids first. X removes a character. Remove Ladder deletes an additional list, not its history.

Guild Import fills the selected master ladder from your guild roster. Choose a minimum and maximum level (45–60, inclusive), review the eligible names, then Add Players. Online and offline guildmates not already on the list are appended in a single randomized batch by the sync host. Existing positions and freezes stay unchanged. Merge any active raids on that master first.

Freeze keeps a player's slot fixed. Players below them move past the frozen slot when another player wins loot. A locked master cannot be edited until its raid sessions are merged.]]},
    {title="Raid Sessions",body=[[Join a raid, select the appropriate master ladder and click Start Raid. Review the matched and unranked names, then confirm.

The new tab uses the in-game group leader's name, such as Lyte Blight's Raid. If the leader cannot be detected, the session owner's name is used. Names stay fixed until the session ends.

Awards change the raid ladder, not the master. Several separate raid groups may use the same master; a player cannot be in two of its sessions.

At the end, click End Raid / Merge. Only charged loot winners move down the master in their last-win order; everyone else retains relative priority, with master freezes respected.]]},
    {title="Roster & Freeze",body=[[After starting a raid, live roster changes refresh the owner's session automatically. Use Refresh Raid Roster manually when needed, especially after a reload.

Departed ranked players remain in the list and are frozen in place. Returning players regain eligibility unless manually or master-frozen.

Late arrivals on the master are inserted according to current priority and prior raid awards. Adding arrivals may shift numerical slots, but does not reorder existing entries.

Unranked guild members and PUGs appear separately. They do not receive ladder priority. An incomplete roster read requires review before freezing missing players.]]},
    {title="Awarding Loot",body=[[Click Award Loot beside an eligible character. Shift-click an item into the focused field or paste its hyperlink. Leave it blank for a manual priority-only award.

The rotation checkbox starts checked. Record Award moves the recipient to the lowest unfrozen position. Uncheck the box for recipes or other exceptions that should not cost priority.

Frozen and absent players cannot receive ladder awards. An exception does not enter the master merge's charged-winner order.

Loot Ladder records your decision; the lootmaster still delivers the item in-game. Automatic item eligibility, armor priority and PUG rolling are not implemented yet.]]},
    {title="Loot History",body=[[Open Loot History to review items, recipients, dates, recording characters and before/after positions. Use All ladders / Selected ladder and Newer / Older to browse. Hover over linked items for their tooltips.

Undo Award restores the latest award only if no other committed change has occurred. The awarding officer or GM can undo eligible awards; the record stays marked Undone. It cannot recover the actual item.

For testing, the GM can use Clear Loot History after merging all open raid sessions. It permanently clears every record in this guild or personal scope, not positions or freezes. It also synchronizes to guild members.]]},
    {title="Guild Sync",body=[[Settings controls permissions by guild rank. Ordinary members can browse ladders, raid sessions and history. Officers may perform actions granted to their rank.

The GM is the default writer. To raid without the GM, have an authorized officer press Sync, then the GM uses Sync Host to assign that character. After assignment, type /reload on the GM to save the handoff. Stay online until the officer shows Sync host and the GM shows Synced. Only the assigned host writes; other officers send requests. Never retry a pending award.

The GM can request return using Sync Host; the host must be online and /reload to return its latest copy. Permissions and history reset require authority back on the GM. If you missed a handoff, enter the GM-designated host using Sync Host. No automatic takeover if both are offline.

Only the session owner can refresh attendance from their group; the GM can award or merge a session. Use the same addon version when testing guild synchronization. /lootladder debug and /lootladder raiddebug help diagnose problems.]]},
}

local function button(parent, label, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height)
    b:SetText(label)
    return b
end

local function text(parent, font)
    return parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
end

local IMPORT_PAGE=8
local function closeGuildImport()
    if guildImport.frame then guildImport.frame:Hide() end
end

local function refreshImportPage()
    local ui=guildImport
    local p=ui.preview
    local count=p and p.count or 0
    local pages=math.max(1,math.ceil(count/IMPORT_PAGE))
    ui.page=math.max(1,math.min(ui.page,pages))
    local start=(ui.page-1)*IMPORT_PAGE
    for i,row in ipairs(ui.rows) do
        local entry=p and p.candidates[start+i]
        if entry then
            row.name:SetText(entry.name)
            row.level:SetText(tostring(entry.level))
            row.name:Show();row.level:Show()
        else row.name:Hide();row.level:Hide() end
    end
    ui.pageText:SetText(count>0 and ((start+1).."–"..math.min(start+IMPORT_PAGE,count).." of "..count) or "No eligible additions")
    ui.prev:SetEnabled(ui.page>1)
    ui.next:SetEnabled(ui.page<pages)
    local ready=LL:CanEditNow()==true and LL:Can("manage")
    ui.add:SetText(count==1 and "Add 1 Player" or (count>1 and ("Add "..count.." Players") or "Add Players"))
    ui.add:SetEnabled(ready and p~=nil and count>0 and count<=p.capacity)
    local status
    if not p then status=ui.error or "Waiting for the guild roster..."
    else
        status=count.." new | "..p.already.." already listed | "..p.total.." guild members"
        if count>p.capacity then status=status.."\nOnly "..p.capacity.." slots remain; narrow the level range."
        elseif not ready then status=status.."\nWait for current sync data before importing."
        elseif count==0 then status=status.."\nNo new characters in this level range." end
    end
    ui.status:SetText(ui.notice or status)
end

local function refreshGuildImport(force)
    local ui=guildImport
    if not ui.frame or not ui.frame:IsShown() then return end
    if not LL:SameScope(ui.scope) or LL.db.settings.selectedLadder~=ui.id
        or not LL:Can("manage") then closeGuildImport();return end
    local now=GetTime()
    local rev=LL:CurrentRevision()
    if force or rev~=ui.revision or ui.rosterVersion~=LL.guildRosterVersion or (not ui.preview and (not ui.checked or now-ui.checked>=2)) then
        ui.checked=now;ui.revision=rev;ui.rosterVersion=LL.guildRosterVersion;ui.notice=nil
        local ladder=LL:GetLadder(ui.id)
        if ladder then ui.target:SetText("Add to: "..ladder.name.."  ("..#ladder.players.." players)") end
        ui.preview,ui.error=LL:PreviewGuildImport(ui.id,ui.low,ui.high)
        ui.page=1
    end
    refreshImportPage()
end

local function initializeGuildImport()
    local ui=guildImport
    ui.frame=CreateFrame("Frame","LootLadderGuildImportFrame",frame,"BackdropTemplate")
    ui.frame:SetSize(480,425);ui.frame:SetPoint("CENTER");ui.frame:SetFrameStrata("FULLSCREEN_DIALOG")
    ui.frame:EnableMouse(true);ui.frame:SetClampedToScreen(true)
    ui.frame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    ui.frame:Hide()
    local title=text(ui.frame,"GameFontNormalLarge");title:SetPoint("TOP",0,-16);title:SetText("Import Guild Roster")
    local close=CreateFrame("Button",nil,ui.frame,"UIPanelCloseButton");close:SetPoint("TOPRIGHT",-3,-3)
    ui.target=text(ui.frame,"GameFontHighlight")
    ui.target:SetPoint("TOPLEFT",24,-43);ui.target:SetWidth(432);ui.target:SetJustifyH("LEFT");ui.target:SetWordWrap(false)

    local function slider(name,x,label)
        local valueText=text(ui.frame,"GameFontHighlight")
        valueText:SetPoint("TOPLEFT",x,-73)
        local control=CreateFrame("Slider",name,ui.frame,"OptionsSliderTemplate")
        control:SetSize(190,17);control:SetPoint("TOPLEFT",x,-94)
        control:SetMinMaxValues(45,60);control:SetValueStep(1)
        if control.SetObeyStepOnDrag then control:SetObeyStepOnDrag(true) end
        if _G[name.."Low"] then _G[name.."Low"]:SetText("45") end
        if _G[name.."High"] then _G[name.."High"]:SetText("60") end
        if _G[name.."Text"] then _G[name.."Text"]:SetText("") end
        valueText:SetText(label)
        return control,valueText
    end
    ui.minSlider,ui.minLabel=slider("LootLadderGuildImportMin",26,"Minimum level: 45")
    ui.maxSlider,ui.maxLabel=slider("LootLadderGuildImportMax",264,"Maximum level: 60")
    local function updateRange(which,value)
        if ui.updating or type(value)~="number" then return end
        value=math.max(45,math.min(60,math.floor(value+0.5)))
        ui.updating=true
        if which=="low" then
            ui.low=math.min(value,ui.high)
            if value~=ui.low then ui.minSlider:SetValue(ui.low) end
        else
            ui.high=math.max(value,ui.low)
            if value~=ui.high then ui.maxSlider:SetValue(ui.high) end
        end
        ui.minLabel:SetText("Minimum level: "..ui.low)
        ui.maxLabel:SetText("Maximum level: "..ui.high)
        ui.updating=false
        refreshGuildImport(true)
    end
    ui.minSlider:SetScript("OnValueChanged",function(_,v) updateRange("low",v) end)
    ui.maxSlider:SetScript("OnValueChanged",function(_,v) updateRange("high",v) end)
    ui.minSlider:SetValue(45);ui.maxSlider:SetValue(60)

    ui.status=text(ui.frame,"GameFontHighlightSmall")
    ui.status:SetPoint("TOPLEFT",24,-134);ui.status:SetWidth(432);ui.status:SetJustifyH("LEFT")
    local previewLabel=text(ui.frame,"GameFontNormal")
    previewLabel:SetPoint("TOPLEFT",24,-176);previewLabel:SetText("Eligible guildmates (randomized when added)")
    local levelLabel=text(ui.frame,"GameFontNormalSmall")
    levelLabel:SetPoint("TOPRIGHT",-26,-176);levelLabel:SetText("Level")
    for i=1,IMPORT_PAGE do
        local name=text(ui.frame,"GameFontHighlight")
        name:SetPoint("TOPLEFT",28,-196-(i-1)*17);name:SetWidth(370);name:SetJustifyH("LEFT");name:SetWordWrap(false)
        local level=text(ui.frame,"GameFontHighlight")
        level:SetPoint("TOPRIGHT",-32,-196-(i-1)*17)
        ui.rows[i]={name=name,level=level}
    end
    ui.prev=button(ui.frame,"Previous",82,23);ui.prev:SetPoint("BOTTOMLEFT",24,65)
    ui.next=button(ui.frame,"Next",82,23);ui.next:SetPoint("BOTTOMRIGHT",-24,65)
    ui.pageText=text(ui.frame,"GameFontHighlightSmall");ui.pageText:SetPoint("BOTTOM",0,71)
    ui.prev:SetScript("OnClick",function() ui.page=ui.page-1;refreshImportPage() end)
    ui.next:SetScript("OnClick",function() ui.page=ui.page+1;refreshImportPage() end)
    local refresh=button(ui.frame,"Refresh Roster",125,26);refresh:SetPoint("BOTTOMLEFT",24,20)
    refresh:SetScript("OnClick",function() LL:RequestGuildData();refreshGuildImport(true) end)
    ui.add=button(ui.frame,"Add Players",150,26);ui.add:SetPoint("BOTTOM",0,20)
    local cancel=button(ui.frame,"Cancel",90,26);cancel:SetPoint("BOTTOMRIGHT",-24,20)
    cancel:SetScript("OnClick",closeGuildImport)
    ui.add:SetScript("OnClick",function()
        local p=ui.preview
        if not p or p.count<1 or p.count>p.capacity then return end
        if not LL:SameScope(ui.scope) or LL.db.settings.selectedLadder~=ui.id then closeGuildImport();return end
        if not LL:SameRevision(ui.revision) then refreshGuildImport(true);ui.notice="Ladder changed; review the refreshed preview.";refreshImportPage();return end
        if LL:CanEditNow()~=true or not LL:Can("manage") then refreshGuildImport(true);return end
        local ok,result,pending=LL:ImportGuildRoster(ui.id,ui.low,ui.high,p.count,p.fingerprint)
        if ok then
            closeGuildImport()
            LL:Print(pending and result or ("Added "..#result.." guild members in random order."))
            LL:RefreshUI()
        else
            refreshGuildImport(true);ui.notice=result or "Import failed. Refresh and try again.";refreshImportPage()
        end
    end)
    ui.frame:SetScript("OnHide",function()
        ui.id=nil;ui.scope=nil;ui.preview=nil;ui.error=nil;ui.notice=nil;ui.checked=nil
    end)
    LL:RegisterThemePanel(ui.frame,480,425)
end

local function openGuildImport()
    local ui=guildImport
    if ui.frame:IsShown() then closeGuildImport();return end
    local id=LL.db.settings.selectedLadder
    local ladder=LL:GetLadder(id)
    if not LL.context or LL.context.personal or not LL:Can("manage") or LL:CanEditNow()~=true
        or not ladder or ladder.raid or LL:ActiveRaidCount(id)>0 then return end
    LL:CloseThemeSettings()
    if dialog:IsShown() or permissionsFrame:IsShown() or awardFrame:IsShown() then return end
    historyFrame:Hide();helpFrame:Hide()
    ui.id=id;ui.scope=LL:Scope();ui.page=1;ui.preview=nil;ui.notice=nil
    ui.low,ui.high=45,60
    ui.updating=true
    ui.minSlider:SetValue(45);ui.maxSlider:SetValue(60)
    ui.minLabel:SetText("Minimum level: 45");ui.maxLabel:SetText("Maximum level: 60")
    ui.updating=false
    ui.target:SetText("Add to: "..ladder.name.."  ("..#ladder.players.." players)")
    ui.frame:Show()
    LL:RequestGuildData()
    refreshGuildImport(true)
end

local function openInput(title, hint, action, initial)
    closeGuildImport()
    LL:CloseThemeSettings()
    inputScope = LL:Scope()
    inputRevision = LL.CurrentRevision and LL:CurrentRevision()
    submitAction = action
    prompt:SetText(title)
    edit:SetText(initial or "")
    errorText:SetText(hint or "")
    dialog:Show()
    edit:SetFocus()
    if initial then edit:HighlightText() end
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

local function lootItemLabel(h)
    local valid,link=LL:ParseLootLink(h.itemLink)
    return (valid and link) or (h.itemLink and "Item link unavailable" or "Item not specified")
end

local function formatTime(stamp)
    if type(stamp)=="number" and date then
        local ok,result=pcall(date,"%m/%d %H:%M",stamp)
        if ok and type(result)=="string" then return result end
    end
    return "Unknown date"
end

local function updateAwardPreview()
    if not awardData then return end
    local ok,link=LL:ParseLootLink(awardEdit:GetText())
    awardPreview:SetText(ok and (link or "Manual award (no item linked)") or "|cffff7777Invalid item link|r")
    awardConfirm:SetEnabled(ok and LL:CanEditNow()==true and LL:Can("award"))
end

local function openAward(id,name)
    local ladder=LL:GetLadder(id)
    if not ladder or not LL:Can("award") or LL:IsFrozen(id,name) or LL:RaidRosterPending(id)
        or LL:CanEditNow()~=true then return end
    if ladder.raid and not LL:CanOperateRaid(id) then return end
    local allowed=LL:CheckLadderMutation(id,"award")
    if not allowed then return end
    closeGuildImport()
    LL:CloseThemeSettings()
    awardData={id=id,name=name,scope=LL:Scope(),rev=LL:CurrentRevision()}
    awardDetails:SetText(name.."  |  "..ladder.name.."  |  Position "..tostring(LL:FindPosition(id,name)))
    awardEdit:SetText("")
    awardCharge:SetChecked(true)
    awardError:SetText("")
    awardFrame:Show()
    awardEdit:SetFocus()
    updateAwardPreview()
end

local function submitAward()
    local d=awardData
    if not d or not LL:SameScope(d.scope) then awardFrame:Hide();return end
    if not LL:SameRevision(d.rev) or LL:RaidRosterPending(d.id) then
        awardFrame:Hide();LL:Print("Ladder or raid roster changed; reopen Award Loot.");return
    end
    local ok,msg,pending=LL:AwardPlayer(d.id,d.name,awardEdit:GetText(),not not awardCharge:GetChecked())
    if not ok then awardError:SetText(msg or "Award could not be recorded.");return end
    LL:Print(pending and msg or (awardCharge:GetChecked() and d.name.." — award recorded; rotated." or d.name.." — award recorded; priority unchanged."))
    awardFrame:Hide()
    LL:RefreshUI()
end

function LL:RefreshLootHistory()
    if not historyFrame or not historyFrame:IsShown() then return end
    if not self:Scope() then historyFrame:Hide();return end
    local history=self.db.history
    local selected=self.db.settings.selectedLadder
    local ladder=self:GetLadder(selected)
    historyIndices={}
    for i=#history,1,-1 do
        local h=history[i]
        if not historySelectedOnly or h.ladderID==selected or h.masterLadderID==selected then
            historyIndices[#historyIndices+1]=i
        end
    end
    local pageCount=math.max(1,math.ceil(#historyIndices/HISTORY_PAGE))
    historyPage=math.max(1,math.min(historyPage,pageCount))
    historyFilter:SetText(historySelectedOnly and "Selected ladder" or "All ladders")
    historyPageText:SetText("Page "..historyPage.." / "..pageCount.."  |  "..#historyIndices.." awards")
    historyNewer:SetEnabled(historyPage>1)
    historyOlder:SetEnabled(historyPage<pageCount)
    historyEmpty:SetText(historySelectedOnly and "No recorded awards for this ladder." or "No loot awards recorded yet.")
    showControl(historyEmpty,#historyIndices==0)
    local latestVisible=false
    for rowIndex=1,HISTORY_PAGE do
        local i=historyIndices[(historyPage-1)*HISTORY_PAGE+rowIndex]
        local row=historyRows[rowIndex]
        if i then
            local h=history[i]
            local label=lootItemLabel(h)
            row.item:SetText(label)
            row.item:SetTextColor(h.undone and .65 or 1,h.undone and .65 or .92,h.undone and .65 or .75)
            local state=h.undone and "|cffff7777UNDONE|r" or (h.charged==true and "|cffefcf75CHARGED|r" or (h.charged==false and "|cff89d5a0NO ROTATION|r" or "LEGACY"))
            row.detail:SetText(h.recipient.."  |  "..(h.ladderName or h.raid or "Unknown ladder").."  |  "..formatTime(h.timestamp))
            local change=h.positionBefore and h.positionAfter and ("Position "..h.positionBefore.." > "..h.positionAfter) or "Position unavailable"
            row.audit:SetText(state.."  |  "..change.."  |  "..(h.undone and ("Undone by "..(h.undoneBy or "?").." "..formatTime(h.undoneAt)) or ("By "..(h.actor or "Unknown"))))
            local valid,link=self:ParseLootLink(h.itemLink)
            row.link=valid and link or nil
            row:Show()
            if i==#history then latestVisible=true end
        else row.link=nil;row:Hide() end
    end
    showControl(historyClear,self:CanManageLootHistory())
    local canClear=self:CanClearLootHistory()
    historyClear:SetEnabled(canClear and self:CanEditNow()==true and self:CanChangeSharedSettings())
    showControl(historyUndo,self:Can("award"))
    local can,why=self:CanUndoAward(#history)
    historyUndo:SetEnabled(latestVisible and can and self:CanEditNow()==true)
    local hint=historySelectedOnly and ("Showing "..(ladder and ladder.name or "selected ladder")) or "Showing all recorded awards"
    if self:Can("award") then
        if can and latestVisible then hint="Undo available for the latest award."
        elseif not latestVisible then hint="Show the newest award to undo it."
        else hint=why or "Undo unavailable." end
    end
    if self:CanManageLootHistory() and not canClear then
        for _,l in pairs(self.db.ladders) do
            if l.raid then hint="End and merge all active raids before clearing history.";break end
        end
    end
    historyHint:SetText(hint)
end

local function initializeLootWindows()
    awardFrame=CreateFrame("Frame","LootLadderAwardFrame",frame,"BackdropTemplate")
    awardFrame:SetSize(480,278);awardFrame:SetPoint("CENTER");awardFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    awardFrame:EnableMouse(true)
    awardFrame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    awardFrame:Hide()
    local title=text(awardFrame,"GameFontNormalLarge");title:SetPoint("TOP",0,-18);title:SetText("Award Loot")
    local close=CreateFrame("Button",nil,awardFrame,"UIPanelCloseButton");close:SetPoint("TOPRIGHT",-3,-3)
    awardDetails=text(awardFrame,"GameFontHighlight");awardDetails:SetPoint("TOP",0,-47);awardDetails:SetWidth(435)
    local linkLabel=text(awardFrame,"GameFontNormalSmall");linkLabel:SetPoint("TOPLEFT",24,-82);linkLabel:SetText("Item link (optional) — Shift-click or paste")
    awardEdit=CreateFrame("EditBox","LootLadderAwardItemEdit",awardFrame,"InputBoxTemplate")
    awardEdit:SetSize(428,28);awardEdit:SetPoint("TOP",0,-102);awardEdit:SetAutoFocus(false);awardEdit:SetMaxLetters(1024)
    awardPreview=text(awardFrame,"GameFontHighlightSmall");awardPreview:SetPoint("TOP",0,-135);awardPreview:SetWidth(430)
    awardCharge=CreateFrame("CheckButton","LootLadderAwardCharge",awardFrame,"UICheckButtonTemplate")
    awardCharge:SetSize(26,26);awardCharge:SetPoint("TOPLEFT",20,-166)
    local chargeLabel=text(awardFrame,"GameFontHighlight");chargeLabel:SetPoint("LEFT",awardCharge,"RIGHT",3,0);chargeLabel:SetText("Move recipient to bottom of ladder")
    local note=text(awardFrame,"GameFontHighlightSmall");note:SetPoint("TOPLEFT",25,-196);note:SetWidth(430);note:SetJustifyH("LEFT")
    note:SetText("Uncheck for recipes and other exceptions. Records only; does not deliver loot.")
    awardError=text(awardFrame,"GameFontHighlightSmall");awardError:SetPoint("TOP",0,-219);awardError:SetWidth(430);awardError:SetTextColor(1,.35,.35)
    awardConfirm=button(awardFrame,"Record Award",140,26);awardConfirm:SetPoint("BOTTOMRIGHT",-24,14)
    awardConfirm:SetScript("OnClick",submitAward)
    local cancel=button(awardFrame,"Cancel Award",125,26);cancel:SetPoint("BOTTOMLEFT",24,14)
    cancel:SetScript("OnClick",function() awardFrame:Hide() end)
    awardEdit:SetScript("OnTextChanged",updateAwardPreview)
    awardEdit:SetScript("OnEnterPressed",submitAward)
    awardEdit:SetScript("OnEscapePressed",function() awardFrame:Hide() end)
    awardFrame:SetScript("OnHide",function() awardEdit:ClearFocus();awardData=nil end)
    if type(hooksecurefunc)=="function" then
        local function insert(link)
            if not awardFrame:IsShown() or not awardData or not awardEdit:HasFocus() then return end
            local ok,itemLink=LL:ParseLootLink(link)
            if ok and itemLink then awardEdit:SetText(itemLink) end
        end
        if type(ChatEdit_InsertLink)=="function" then pcall(hooksecurefunc,"ChatEdit_InsertLink",insert) end
        if type(HandleModifiedItemClick)=="function" then
            pcall(hooksecurefunc,"HandleModifiedItemClick",function(link)
                if IsModifiedClick and IsModifiedClick("CHATLINK") then insert(link) end
            end)
        end
    end

    historyFrame=CreateFrame("Frame","LootLadderHistoryFrame",frame,"BackdropTemplate")
    historyFrame:SetSize(550,535);historyFrame:SetPoint("CENTER");historyFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    historyFrame:EnableMouse(true)
    historyFrame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    historyFrame:Hide()
    local ht=text(historyFrame,"GameFontNormalLarge");ht:SetPoint("TOP",0,-18);ht:SetText("Loot History")
    local hc=CreateFrame("Button",nil,historyFrame,"UIPanelCloseButton");hc:SetPoint("TOPRIGHT",-3,-3)
    historyFilter=button(historyFrame,"All ladders",145,25);historyFilter:SetPoint("TOPLEFT",20,-45)
    historyFilter:SetScript("OnClick",function() historySelectedOnly=not historySelectedOnly;historyPage=1;LL:RefreshLootHistory() end)
    historyPageText=text(historyFrame,"GameFontHighlightSmall");historyPageText:SetPoint("TOPRIGHT",-22,-51)
    historyContent=CreateFrame("Frame",nil,historyFrame);historyContent:SetPoint("TOPLEFT",18,-79);historyContent:SetSize(514,378)
    historyEmpty=text(historyContent,"GameFontHighlight")
    historyEmpty:SetPoint("TOP",0,-55);historyEmpty:Hide()
    for i=1,HISTORY_PAGE do
        local row=CreateFrame("Frame",nil,historyContent);row:SetSize(514,54);row:SetPoint("TOPLEFT",0,-(i-1)*54)
        if i%2==1 then local bg=row:CreateTexture(nil,"BACKGROUND");bg:SetAllPoints();bg:SetColorTexture(.14,.11,.07,.5) end
        row.item=text(row,"GameFontNormal");row.item:SetPoint("TOPLEFT",8,-3);row.item:SetWidth(498);row.item:SetJustifyH("LEFT")
        row.detail=text(row,"GameFontHighlightSmall");row.detail:SetPoint("TOPLEFT",8,-20);row.detail:SetWidth(498);row.detail:SetJustifyH("LEFT")
        row.audit=text(row,"GameFontHighlightSmall");row.audit:SetPoint("TOPLEFT",8,-35);row.audit:SetWidth(498);row.audit:SetJustifyH("LEFT")
        for _,label in ipairs({row.item,row.detail,row.audit}) do
            if label.SetWordWrap then label:SetWordWrap(false) end
        end
        row:EnableMouse(true)
        row:SetScript("OnEnter",function(self)
            if self.link and GameTooltip and GameTooltip.SetHyperlink then
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT");pcall(GameTooltip.SetHyperlink,GameTooltip,self.link);GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        row:Hide();historyRows[i]=row
    end
    historyHint=text(historyFrame,"GameFontHighlightSmall");historyHint:SetPoint("BOTTOM",0,48);historyHint:SetWidth(510)
    historyNewer=button(historyFrame,"Newer",90,25);historyNewer:SetPoint("BOTTOMLEFT",20,14)
    historyOlder=button(historyFrame,"Older",90,25);historyOlder:SetPoint("LEFT",historyNewer,"RIGHT",6,0)
    historyNewer:SetScript("OnClick",function() historyPage=historyPage-1;LL:RefreshLootHistory() end)
    historyOlder:SetScript("OnClick",function() historyPage=historyPage+1;LL:RefreshLootHistory() end)
    historyClear=button(historyFrame,"Clear Loot History",145,25)
    historyClear:SetPoint("LEFT",historyOlder,"RIGHT",6,0)
    historyClear:SetScript("OnClick",function()
        local ok,message=LL:CanClearLootHistory()
        if not ok or not LL:CanEditNow() then LL:Print(message or "Wait for sync.");return end
        StaticPopup_Show("LOOTLADDER_CLEAR_HISTORY",tostring(#LL.db.history),nil,{scope=LL:Scope(),rev=LL:CurrentRevision()})
    end)
    historyClear:SetScript("OnEnter",function(self)
        if GameTooltip then
            local ok,why=LL:CanClearLootHistory()
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:SetText(ok and "Permanently clear all loot history for testing. Ladder positions are unchanged." or (why or "Clear loot history."),1,1,1,true)
            GameTooltip:Show()
        end
    end)
    historyClear:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
    historyUndo=button(historyFrame,"Undo Award",135,25);historyUndo:SetPoint("BOTTOMRIGHT",-20,14)
    historyUndo:SetScript("OnClick",function()
        local i=#LL.db.history;local can=LL:CanUndoAward(i)
        if not can or not LL:CanEditNow() then return end
        local h=LL.db.history[i]
        StaticPopup_Show("LOOTLADDER_UNDO_AWARD",h.recipient,lootItemLabel(h),{index=i,scope=LL:Scope(),rev=LL:CurrentRevision()})
    end)
    historyFrame:SetScript("OnHide",function() if GameTooltip then GameTooltip:Hide() end end)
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
    if not self:CanChangeSharedSettings() then permissionHint:SetText("Return sync authority to the GM before changing permissions.") end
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
            check:SetEnabled(index ~= 0 and self:CanChangeSharedSettings())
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
    note:SetText("Players = add/edit/remove. GM access is always enabled.")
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
    closeGuildImport()
    LL:CloseThemeSettings()
    if not LL:Can("permissions") then return end
    if helpFrame and helpFrame:IsShown() then helpFrame:Hide() end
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
    self:RefreshTheme()
    local ctx = self.context
    local scope = self:Scope()
    if lastScope ~= scope then
        closeGuildImport()
        self:CloseThemeSettings()
        if dialog and dialog:IsShown() then dialog:Hide() end
        if permissionsFrame and permissionsFrame:IsShown() then permissionsFrame:Hide() end
        if awardFrame and awardFrame:IsShown() then awardFrame:Hide() end
        if historyFrame and historyFrame:IsShown() then historyFrame:Hide() end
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
    showControl(hostButton,ctx and not ctx.personal)
    local editable = not self.CanEditNow or self:CanEditNow()==true
    newButton:SetEnabled(editable and self:Can("create"))
    showControl(refreshButton,not ctx)
    showControl(newButton,self:Can("create"))
    showControl(removeButton,self:Can("delete"))
    showControl(permissionButton,self:Can("permissions"))
    showControl(historyButton,ctx~=nil)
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
        raidInfo:SetText("Master: "..(master and master.name or "Unknown").."\nOwner: "..session.owner.."  |  Charged: "..session.awardCount.."  |  Winners: "..#session.awards
            .."\nPresent: "..(#ladder.players-absent).." ranked  |  Absent: "..absent.."  |  Guests: "..#(session.guests or {})..(rosterPending and "  |  Refresh needed" or ""))
    elseif ladder then
        local label=permanent and "Permanent Master Ladder" or "Master ladder"
        raidInfo:SetText(masterLocked and (label.." locked: "..active.." active raid session(s).")
            or (permanent and "Permanent Master Ladder (cannot be deleted)" or (self:Can("award") and "Master ladder  |  Start Raid pulls your raid roster." or "Master ladder")))
    else raidInfo:SetText("") end
    removeButton:SetEnabled(listEditable and ladder~=nil and not session and not permanent)
    showControl(addButton,self:Can("manage") and not session)
    showControl(guildImportButton,ctx and not ctx.personal and ladder and not session and self:Can("manage"))
    for i, id in ipairs(db.ladderOrder) do
        local item = db.ladders[id]
        local tab = tabs[i]
        if not tab then
            tab = button(tabContent, "", 244, 27)
            tabs[i] = tab
        end
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", tabContent, "TOPLEFT", ((i-1)%2)*250, -math.floor((i-1)/2)*29)
        tab:SetText(item.name)
        local fs = tab:GetFontString()
        if fs then
            fs:SetWidth(230)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
        end
        tab:SetEnabled(id ~= selected)
        tab:SetScript("OnClick", function()
            LL:SelectLadder(id)
            LL:RefreshUI()
        end)
        tab:SetScript("OnEnter",function(self)
            if GameTooltip then GameTooltip:SetOwner(self,"ANCHOR_TOP");GameTooltip:SetText(item.name);GameTooltip:Show() end
        end)
        tab:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        tab:Show()
    end
    for i = #db.ladderOrder + 1, #tabs do tabs[i]:Hide() end
    tabContent:SetHeight(math.max(30, math.ceil(#db.ladderOrder/2)*29))
    heading:SetWidth(ctx and not ctx.personal and ladder and not session and self:Can("manage") and 250 or 375)
    heading:SetText(ladder and (ladder.name .. " (" .. #ladder.players .. " players)") or
        (not ctx and "Waiting for guild data. Click Refresh Guild Data to retry."
        or (self:Can("create") and "Create a new ladder to get started." or "No ladders yet. Use Sync to request the guild lists.")))
    addButton:SetEnabled(listEditable and ladder~=nil and not session)
    guildImportButton:SetEnabled(listEditable and ladder~=nil and not session and ctx~=nil and not ctx.personal and self:Can("manage"))
    refreshGuildImport(false)
    local players = ladder and ladder.players or {}
    local wins={}
    if session then
        for _,entry in ipairs(db.history) do
            if entry.raidSessionID==selected and not entry.undone and type(entry.recipient)=="string" then
                local key=entry.recipient:lower()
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
            row.label:SetWidth(206)
            row.label:SetWordWrap(false)
            row.label:SetJustifyH("LEFT")
            row.remove = button(row, "X", 28, 24)
            row.remove:SetPoint("RIGHT", -8, 0)
            row.award = button(row, "Award Loot", 95, 24)
            row.freeze = button(row, "Freeze", 76, 24)
            row.edit = button(row, "Edit", 50, 24)
            row.freeze:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
            row.award:SetPoint("RIGHT", row.freeze, "LEFT", -5, 0)
            row.edit:SetPoint("RIGHT", row.award, "LEFT", -5, 0)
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
        showControl(row.edit,self:Can("manage") and not session)
        row.edit:SetEnabled(listEditable and not session and self:Can("manage"))
        row.edit:SetScript("OnClick",function()
            if LL:SameScope(scope) then
                openInput("Edit Character Name","Updates matching names on all ladders; keeps priority.",function(value)
                    return LL:RenamePlayer(selected,name,value)
                end,name)
            end
        end)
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
            if LL:SameScope(scope) then openAward(selected,name) end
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
    self:RefreshLootHistory()
    if awardFrame and awardFrame:IsShown() then updateAwardPreview() end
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
        self:RefreshTheme(true)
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

local function showHelpPage(index)
    helpPage=index
    local page=helpPages[index]
    helpTitle:SetText(page.title)
    helpBody:SetText(page.body)
    for i,tab in ipairs(helpTabs) do tab:SetEnabled(i~=index) end
    local height=helpBody.GetStringHeight and helpBody:GetStringHeight() or 0
    if type(height)~="number" then height=0 end
    helpContent:SetHeight(math.max(400,height+50))
    helpScroll:SetVerticalScroll(0)
end

local function initializeHelp()
    helpFrame=CreateFrame("Frame","LootLadderHelpFrame",frame,"BackdropTemplate")
    helpFrame:SetSize(550,535);helpFrame:SetPoint("CENTER");helpFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    helpFrame:EnableMouse(true)
    helpFrame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    helpFrame:Hide()
    local title=text(helpFrame,"GameFontNormalLarge")
    title:SetPoint("TOP",0,-18);title:SetText("How It Works")
    local close=CreateFrame("Button",nil,helpFrame,"UIPanelCloseButton");close:SetPoint("TOPRIGHT",-3,-3)
    for i,page in ipairs(helpPages) do
        local index=i
        local b=button(helpFrame,page.title,148,30)
        b:SetPoint("TOPLEFT",16,-55-(i-1)*35)
        b:SetScript("OnClick",function() showHelpPage(index) end)
        helpTabs[i]=b
    end
    helpScroll=CreateFrame("ScrollFrame",nil,helpFrame,"UIPanelScrollFrameTemplate")
    helpScroll:SetPoint("TOPLEFT",182,-55)
    helpScroll:SetPoint("BOTTOMRIGHT",-35,56)
    helpContent=CreateFrame("Frame",nil,helpScroll);helpContent:SetSize(329,400);helpScroll:SetScrollChild(helpContent)
    helpTitle=text(helpContent,"GameFontNormalLarge")
    helpTitle:SetPoint("TOPLEFT",3,-2);helpTitle:SetWidth(320);helpTitle:SetJustifyH("LEFT")
    helpBody=text(helpContent,"GameFontHighlight")
    helpBody:SetPoint("TOPLEFT",3,-32);helpBody:SetWidth(320);helpBody:SetJustifyH("LEFT")
    helpBody:SetJustifyV("TOP")
    if helpBody.SetSpacing then helpBody:SetSpacing(3) end
    local done=button(helpFrame,"Close Help",115,26);done:SetPoint("BOTTOMRIGHT",-20,14)
    done:SetScript("OnClick",function() helpFrame:Hide() end)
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
    hostButton=button(frame,"Sync Host",108,24)
    hostButton:SetPoint("TOPRIGHT",-40,-12)
    hostButton:SetScript("OnClick",function()
        if not LL.context or LL.context.personal then return end
        if LL:Can("permissions") and LL:SyncHostName()=="" then
            openInput("Assign Sync Host","Have the officer press Sync first. Enter full name; then /reload.",function(value)
                local ok,msg=LL:AssignSyncHost(value);if ok then LL:Print(msg) end;return ok,msg
            end)
        elseif LL:Can("permissions") or LL:IsSyncHost() then
            openInput("Return Sync to GM","Type RETURN to request or prepare handoff; departing host must /reload.",function(value)
                if value:upper()~="RETURN" then return false,"Type RETURN to confirm." end
                local ok,msg=LL:ReturnSyncHost();if ok then LL:Print(msg) end;return ok,msg
            end)
        else
            openInput("Connect to Sync Host","If you missed the handoff, enter the GM's designated host.",function(value)
                local ok,msg=LL:TrustSyncHost(value);if ok then LL:Print(msg) end;return ok,msg
            end)
        end
    end)

    newButton = button(frame, "+ New Ladder", 105, 26)
    newButton:SetPoint("TOPLEFT", 20, -46)
    newButton:SetScript("OnClick", function()
        if not LL:Can("create") then return end
        openInput("Create New Ladder", "Example: Main Ladder T1", function(value)
            return LL:CreateLadder(value)
        end)
    end)

    removeButton = button(frame,"Remove Ladder",110,26)
    removeButton:SetPoint("LEFT",newButton,"RIGHT",5,0)
    removeButton:SetScript("OnClick",function()
        if not LL:Can("delete") then return end
        local id = LL.db.settings.selectedLadder
        local ladder = LL:GetLadder(id)
        if ladder and not ladder.permanent then StaticPopup_Show("LOOTLADDER_REMOVE_LADDER",ladder.name,nil,{id=id,scope=LL:Scope(),rev=LL.CurrentRevision and LL:CurrentRevision()}) end
    end)

    permissionButton = button(frame,"Settings",78,26)
    permissionButton:SetPoint("LEFT",removeButton,"RIGHT",5,0)
    permissionButton:SetScript("OnClick",function()
        openPermissions()
        LL:RequestGuildData()
    end)

    refreshButton = button(frame,"Refresh Guild Data",165,26)
    refreshButton:SetPoint("TOPLEFT",20,-46)
    refreshButton:SetScript("OnClick",function() LL:RetryGuildData() end)

    historyButton=button(frame,"Loot History",105,26)
    historyButton:SetPoint("LEFT",permissionButton,"RIGHT",5,0)
    historyButton:SetScript("OnClick",function()
        closeGuildImport()
        LL:CloseThemeSettings()
        if not LL:Scope() then return end
        if historyFrame:IsShown() then historyFrame:Hide() else
            if helpFrame:IsShown() then helpFrame:Hide() end
            historyPage=1;historySelectedOnly=false;historyFrame:Show();LL:RefreshLootHistory()
        end
    end)

    helpButton=button(frame,"How It Works",112,26)
    helpButton:SetPoint("TOPRIGHT",-20,-46)
    helpButton:SetScript("OnClick",function()
        closeGuildImport()
        LL:CloseThemeSettings()
        if helpFrame:IsShown() then helpFrame:Hide();return end
        if awardFrame:IsShown() or permissionsFrame:IsShown() then return end
        if historyFrame:IsShown() then historyFrame:Hide() end
        helpFrame:Show()
        showHelpPage(helpPage)
    end)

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
            local roster,message,leader=LL:CaptureRaidRoster()
            if not roster then LL:Print(message);return end
            local projected,errorMessage=LL:ProjectRaid(id,roster)
            if not projected then LL:Print(errorMessage);return end
            data.roster=roster;data.leader=leader
            if message then
                LL:Print(message)
                LL:Print("Detected raid: "..table.concat(roster,", "))
            end
            if projected.unlisted>0 then
                LL:Print("Unmatched (not on this master or name differs): "..table.concat(projected.unlistedNames,", "))
            end
            local tabName=LL:BuildRaidName(leader or LL:CharacterUnitName("player"),tostring(LL.db.nextLadderID))
            local summary="Raid tab: "..tabName.."\n"..#roster.." detected: "..#projected.players.." matched, "..projected.unlisted.." unranked."
            if not leader then summary=summary.."\nLeader unavailable; using session owner." end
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
    heading:SetWidth(250)
    heading:SetWordWrap(false)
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

    guildImportButton=button(frame,"Guild Import",120,26)
    guildImportButton:SetPoint("RIGHT",addButton,"LEFT",-6,0)
    guildImportButton:SetScript("OnClick",openGuildImport)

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
    initializeLootWindows()
    initializeHelp()
    initializeGuildImport()
    self:RegisterThemePanel(frame,570,587)
    self:RegisterThemePanel(permissionsFrame,550,415)
    self:RegisterThemePanel(historyFrame,550,535)
    self:RegisterThemePanel(awardFrame,480,278)
    self:RegisterThemePanel(helpFrame,550,535)
    self:RegisterThemePanel(dialog,360,160)
    self:InitializeThemeControls(frame,function()
        return not (dialog:IsShown() or awardFrame:IsShown() or permissionsFrame:IsShown()
            or historyFrame:IsShown() or helpFrame:IsShown() or guildImport.frame:IsShown())
    end)
    frame:SetScript("OnHide",function()
        closeGuildImport()
        LL:CloseThemeSettings()
        dialog:Hide()
        permissionsFrame:Hide()
        awardFrame:Hide()
        historyFrame:Hide()
        helpFrame:Hide()
        setupOfferedScope = nil
    end)
    frame:SetScript("OnUpdate",function(_,elapsed)
        themeTime=themeTime+elapsed
        if themeTime>=5 then themeTime=0;LL:RefreshTheme();refreshGuildImport(false) end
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
            local roster,message,leader=LL:CaptureRaidRoster()
            if not roster then LL:Print(message);return end
            if leader~=data.leader then LL:Print("Raid leader changed; reopen Start Raid.");return end
            local confirmed={}
            for _,name in ipairs(data.roster) do confirmed[name:lower()]=true end
            if #roster~=#data.roster then LL:Print("Raid roster changed; reopen Start Raid.");return end
            for _,name in ipairs(roster) do
                if not confirmed[name:lower()] then LL:Print("Raid roster changed; reopen Start Raid.");return end
            end
            local ok,result,pending=LL:StartRaid(data.id,roster,nil,leader)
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

    StaticPopupDialogs["LOOTLADDER_CLEAR_HISTORY"]={
        text="Permanently clear all %s loot history records for this guild or personal scope?\n\nThis affects every ladder, including hidden history filters. Ladder positions and freezes stay unchanged. This cannot be undone.",
        button1="Clear History",button2="Cancel",
        OnAccept=function(self,data)
            data=data or self.data
            if not data or not LL:SameScope(data.scope) or not LL:SameRevision(data.rev) then
                LL:Print("History changed; reopen Clear Loot History.");return
            end
            local ok,message=LL:ClearLootHistory()
            LL:Print(message or (ok and "History cleared." or "Clear failed."))
            LL:RefreshUI()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,preferredIndex=3,
    }

    StaticPopupDialogs["LOOTLADDER_UNDO_AWARD"]={
        text="Undo the recorded award to %s?\n%s\nRestores ladder priority, but cannot take back items. History remains.",
        button1="Undo",button2="Cancel",
        OnAccept=function(self,data)
            data=data or self.data
            if not data or not LL:SameScope(data.scope) or not LL:SameRevision(data.rev) then
                LL:Print("Ladder changed; undo refused.");return
            end
            local ok,message=LL:UndoAward(data.index)
            LL:Print(message or (ok and "Award undone." or "Undo unavailable."))
            LL:RefreshUI()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,preferredIndex=3,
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
