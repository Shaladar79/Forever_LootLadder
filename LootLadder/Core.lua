-- Loot Ladder: named, ordered player lists.
local addonName, LL = ...
_G.LootLadder = LL
LL.version = "0.6.1-alpha"

local function clean(value)
    if type(value) ~= "string" then return nil end
    value = value:match("^%s*(.-)%s*$")
    if value == "" or value:find("[%c|]") then return nil end
    return value
end

function LL:GetLadder(id)
    return self.db.ladders[id or self.db.settings.selectedLadder]
end

function LL:CreateLadder(name)
    if not self:Can("create") then return false, "You do not have permission for this action." end
    name = clean(name)
    if not name or #name > 60 then return false, "Enter a ladder name (1-60 bytes)." end
    for _, ladder in pairs(self.db.ladders) do
        if ladder.name:lower() == name:lower() then return false, "A ladder with that name already exists." end
    end
    if #self.db.ladderOrder>=151 then return false,"Too many ladders. Remove an additional ladder first." end
    local id = tostring(self.db.nextLadderID)
    self.db.nextLadderID = self.db.nextLadderID + 1
    self.db.ladders[id] = { name = name, players = {} }
    table.insert(self.db.ladderOrder, id)
    self.db.settings.selectedLadder = id
    return true, id
end

function LL:SelectLadder(id)
    if not self:GetLadder(id) then return false end
    self.db.settings.selectedLadder = id
    return true
end

function LL:RemoveLadder(id)
    if not self:Can("delete") then return false,"You do not have permission to remove ladders." end
    if not id or not self.db.ladders[id] then return false,"Select a ladder first." end
    local allowed,message=self:CheckLadderMutation(id,"delete")
    if not allowed then return false,message end
    local name = self.db.ladders[id].name
    for i,key in ipairs(self.db.ladderOrder) do
        if key == id then
            table.remove(self.db.ladderOrder,i)
            if self.db.settings.selectedLadder == id then
                self.db.settings.selectedLadder = self.db.ladderOrder[i] or self.db.ladderOrder[i-1]
            end
            break
        end
    end
    self.db.ladders[id] = nil
    -- Award history intentionally remains available.
    return true,name .. " removed."
end

function LL:FindPosition(id, player)
    local ladder = self:GetLadder(id)
    player = clean(player)
    if not ladder or not player then return nil end
    for i, name in ipairs(ladder.players) do
        if name:lower() == player:lower() then return i end
    end
end

function LL:AddPlayer(id, player)
    if not self:Can("manage") then return false, "You do not have permission for this action." end
    local ladder = self:GetLadder(id)
    if not ladder then return false, "Create or select a ladder first." end
    local allowed,message=self:CheckLadderMutation(id,"manage")
    if not allowed then return false,message end
    player = self:NormalizeCharacterName(player)
    if not player then return false, "Enter a valid character name (first and surname)." end
    if self:FindPosition(id, player) then return false, "That player is already on this ladder." end
    table.insert(ladder.players, player)
    return true, player .. " added."
end

-- Guild import reads public roster data only. Unknown/restricted rows are
-- not treated as absent; a partial roster must never become a bulk edit.
local function public(v) return not issecretvalue or not issecretvalue(v) end
local function boundedInteger(v,low,high)
    return public(v) and type(v)=="number" and v>=low and v<=high and v==math.floor(v)
end

function LL:ValidGuildImportRange(low,high)
    return boundedInteger(low,45,60) and boundedInteger(high,45,60) and low<=high
end

local function guildNameKeys(name)
    local exact=name:lower()
    local bare=exact:match("^[^-]+") or exact
    local full=bare:find(" ",1,true)~=nil
    local compact=full and bare:gsub(" ","") or exact:gsub("-","")
    return exact,bare,compact,full
end
local function nameIndex()
    return {exact={},bare={},compact={}}
end
local function indexName(index,name)
    local exact,bare,compact=guildNameKeys(name)
    index.exact[exact]=name
    index.bare[bare]=index.bare[bare] or {}
    index.compact[compact]=index.compact[compact] or {}
    index.bare[bare][#index.bare[bare]+1]=name
    index.compact[compact][#index.compact[compact]+1]=name
end
local function matchGuildName(index,name,legacy)
    local exact,bare,compact,full=guildNameKeys(name)
    if index.exact[exact] then return index.exact[exact] end
    local result
    for _,existing in ipairs(index.bare[bare] or {}) do
        if LL:SameCharacterIdentity(existing,name) then
            if result and result~=existing then return nil,true end
            result=existing
        end
    end
    if result or not legacy then return result end
    for _,existing in ipairs(index.compact[compact] or {}) do
        local _,_,_,existingFull=guildNameKeys(existing)
        -- Match only a full two-part name to legacy compact/hyphen spelling.
        if full~=existingFull then
            if result and result~=existing then return nil,true end
            result=existing
        end
    end
    return result
end
local function validGuildRosterName(raw)
    if not public(raw) or type(raw)~="string" then return nil end
    local name=LL:NormalizeCharacterName(raw:gsub("%-+$",""))
    if not name then return nil end
    local _,bare=guildNameKeys(name)
    local compact=bare:gsub(" ","")
    if ({unknown=true,unknownobject=true,unknownentity=true,unknownbeing=true,unknownunit=true})[compact] then return nil end
    for _,key in ipairs({"UNKNOWN","UNKNOWNOBJECT","UNKNOWNENTITY","UNKNOWNBEING","UNKNOWNUNIT"}) do
        local v=_G[key]
        if public(v) and type(v)=="string" and bare==v:lower() then return nil end
    end
    return name
end
-- A stable fingerprint of the sorted eligible names lets a small request
-- require the same preview on the writer, even for a 1000-character ladder.
-- It is a freshness check, not authentication or an authorization token.
local function guildImportFingerprint(candidates)
    local a,b=7919,1543
    for _,entry in ipairs(candidates) do
        local name=entry.name.."\0"
        for j=1,#name do
            local byte=name:byte(j)
            a=(a*131+byte)%2147483647
            b=(b*137+byte)%2147483629
        end
    end
    return string.format("%d.%d",a,b)
end

function LL:PreviewGuildImport(id,low,high)
    if not self.context or self.context.personal or not self:SameScope(self:Scope()) then
        return nil,"Guild roster import requires your current guild."
    end
    if not self:Can("manage") then return nil,"Player-management permission required." end
    if not self:ValidGuildImportRange(low,high) then return nil,"Choose levels 45–60." end
    local ladder=id and self:GetLadder(id)
    if not ladder or ladder.raid then return nil,"Select a master ladder first." end
    local allowed,why=self:CheckLadderMutation(id,"manage")
    if not allowed then return nil,why end
    if type(GetNumGuildMembers)~="function" or type(GetGuildRosterInfo)~="function" then
        return nil,"Guild roster API unavailable."
    end
    local ok,count=pcall(GetNumGuildMembers)
    if not ok or not boundedInteger(count,1,10000) then return nil,"Waiting for the complete guild roster. Refresh and try again." end
    local scope=self:Scope()
    local existing,roster,matched=nameIndex(),nameIndex(),{}
    for _,name in ipairs(ladder.players) do indexName(existing,name) end
    local entries={}
    for i=1,count do
        local read,raw,_,_,level=pcall(GetGuildRosterInfo,i)
        local name=read and validGuildRosterName(raw)
        if not name or not boundedInteger(level,1,1000) then
            return nil,"Guild roster is incomplete or restricted. Refresh and try again."
        end
        local duplicate,ambiguous=matchGuildName(roster,name,false)
        if duplicate or ambiguous then return nil,"Ambiguous or duplicate guild roster names. Refresh and try again." end
        indexName(roster,name)
        entries[#entries+1]={name=name,level=level}
    end
    local candidates,already,inRange={},0,0
    for _,entry in ipairs(entries) do
        local name,level=entry.name,entry.level
        if level>=low and level<=high then
            local _,_,compact=guildNameKeys(name)
            -- A compact alias is only safe when the roster itself has a
            -- unique spelling for it. Exact and realm matches take priority.
            local prior,multiple=matchGuildName(existing,name,#roster.compact[compact]==1)
            if multiple or (prior and matched[prior:lower()]) then
                return nil,"Ambiguous ladder names. Correct the existing entries before importing."
            end
            if prior then matched[prior:lower()]=true end
            inRange=inRange+1
            if prior then already=already+1
            else candidates[#candidates+1]=entry end
        end
    end
    local checked,again=pcall(GetNumGuildMembers)
    if not checked or not public(again) or again~=count or not self:SameScope(scope) then
        return nil,"Guild roster changed during capture. Refresh and try again."
    end
    table.sort(candidates,function(a,b) return a.name:lower()<b.name:lower() end)
    return {candidates=candidates,count=#candidates,already=already,inRange=inRange,
        total=count,capacity=math.max(0,1000-#ladder.players),fingerprint=guildImportFingerprint(candidates)}
end

-- Pure append used by both the writer and replicas. Validate the full batch
-- before mutating; every existing slot, freeze, and history entry is retained.
function LL:AppendGuildImportState(ladders,id,names)
    local ladder=type(id)=="string" and ladders[id]
    if not ladder or ladder.raid or type(names)~="table" or #names<1 or #names>1000
        or #ladder.players+#names>1000 then return false,"Invalid import or ladder capacity exceeded." end
    for _,l in pairs(ladders) do
        if l.raid and l.raid.masterID==id then return false,"Merge active raids before importing." end
    end
    local count=0
    for k in pairs(names) do
        if not boundedInteger(k,1,#names) then return false,"Invalid import list." end
        count=count+1
    end
    if count~=#names then return false,"Invalid import list." end
    local seen=nameIndex()
    for _,n in ipairs(ladder.players) do indexName(seen,n) end
    for _,name in ipairs(names) do
        if not self:ValidCharacterName(name) then return false,"Invalid import name." end
        local prior,ambiguous=matchGuildName(seen,name,false)
        if prior or ambiguous then return false,"Duplicate or ambiguous import name." end
        indexName(seen,name)
    end
    for _,name in ipairs(names) do ladder.players[#ladder.players+1]=name end
    return true
end

function LL:ImportGuildRoster(id,low,high,expectedCount,fingerprint)
    if not boundedInteger(expectedCount,1,1000) or type(fingerprint)~="string" or
        #fingerprint>24 or not fingerprint:match("^%d+%.%d+$") then return false,"Review the guild import preview first." end
    local preview,why=self:PreviewGuildImport(id,low,high)
    if not preview then self:RequestGuildData();return false,why end
    if preview.count~=expectedCount or preview.fingerprint~=fingerprint then
        self:RequestGuildData()
        return false,"Eligible guild roster changed; refresh the preview and try again."
    end
    if preview.count>preview.capacity then return false,"The 1000-player ladder limit would be exceeded." end
    local names={}
    for _,entry in ipairs(preview.candidates) do names[#names+1]=entry.name end
    -- Fisher-Yates on the authoritative writer, not independently on viewers.
    for i=#names,2,-1 do
        local j=math.random(i)
        names[i],names[j]=names[j],names[i]
    end
    local ok,msg=self:AppendGuildImportState(self.db.ladders,id,names)
    if not ok then return false,msg end
    return true,names
end

function LL:RemovePlayer(id, player)
    if not self:Can("manage") then return false, "You do not have permission for this action." end
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    if not ladder or not index then return false, "Player not found." end
    local allowed,message=self:CheckLadderMutation(id,"manage")
    if not allowed then return false,message end
    if ladder.frozen then ladder.frozen[ladder.players[index]:lower()] = nil end
    table.remove(ladder.players, index)
    return true, player .. " removed."
end

-- Correct one exact character identity guild-wide, without moving positions.
-- Open raids lock their source master; historical award actors are kept as
-- originally recorded. Validate all collisions before mutating anything.
function LL:RenamePlayerState(ladders,history,id,old,new)
    if not self:ValidCharacterName(old) or not self:ValidCharacterName(new) then
        return false,"Enter a valid character name (first and surname)."
    end
    local selected=ladders[id]
    if not selected or selected.raid then return false,"Select a master ladder to edit names." end
    local key,nextKey=old:lower(),new:lower()
    local found=false
    for _,n in ipairs(selected.players) do if n:lower()==key then found=true end end
    if not found then return false,"Player not found." end
    if old==new then return true,"Name unchanged.","unchanged" end
    local affected={}
    for lid,l in pairs(ladders) do
        if not l.raid then
            local pos,collision
            for i,n in ipairs(l.players) do
                if n:lower()==key then pos=i
                elseif n:lower()==nextKey then collision=true end
            end
            if pos then
                if collision then return false,"That name already exists on "..l.name.."." end
                affected[lid]=pos
            end
        end
    end
    for _,l in pairs(ladders) do
        if l.raid and affected[l.raid.masterID] then
            return false,"Merge raids on the affected ladders before editing this name."
        end
    end
    for lid,pos in pairs(affected) do
        local l=ladders[lid]
        l.players[pos]=new
        if l.frozen and l.frozen[key] then
            l.frozen[key]=nil;l.frozen[nextKey]=true
        end
    end
    for _,h in ipairs(history) do
        if type(h.recipient)=="string" and h.recipient:lower()==key then h.recipient=new end
        if type(h.chargedPlayer)=="string" and h.chargedPlayer:lower()==key then h.chargedPlayer=new end
    end
    return true,old.." renamed to "..new.."."
end

function LL:RenamePlayer(id,old,new)
    if not self:Can("manage") then return false,"You do not have permission to edit names." end
    id=id or self.db.settings.selectedLadder
    old=self:NormalizeCharacterName(old);new=self:NormalizeCharacterName(new)
    return self:RenamePlayerState(self.db.ladders,self.db.history,id,old,new)
end

function LL:IsFrozen(id, player)
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    return ladder and index and ((ladder.frozen and ladder.frozen[ladder.players[index]:lower()]==true)
        or (ladder.raid and ladder.raid.absent and ladder.raid.absent[ladder.players[index]:lower()]==true)) or false
end

function LL:ToggleFreeze(id, player)
    if not self:Can("freeze") then return false, "You do not have permission for this action." end
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    if not ladder or not index then return false,"Player not found." end
    local allowed,message=self:CheckLadderMutation(id,"freeze",player)
    if not allowed then return false,message end
    ladder.frozen = ladder.frozen or {}
    local key = ladder.players[index]:lower()
    ladder.frozen[key] = not ladder.frozen[key] or nil
    return true
end

-- Pure rotation shared by ordinary awards, raid merge, and synced replay.
function LL:RotateList(ladder,player)
    player=clean(player)
    if not ladder or not player then return false,"Player not found." end
    local index
    for i,n in ipairs(ladder.players) do if n:lower()==player:lower() then index=i;break end end
    if not index then return false,"Player not found." end
    local function frozen(key)
        return (ladder.frozen and ladder.frozen[key]) or (ladder.raid and ladder.raid.absent and ladder.raid.absent[key])
    end
    local winner=ladder.players[index]
    if frozen(winner:lower()) then return false,"Player is frozen or absent and cannot receive ladder loot." end
    local slots,movable={},{}
    for i,name in ipairs(ladder.players) do
        if not frozen(name:lower()) then
            slots[#slots+1]=i
            if i~=index then movable[#movable+1]=name end
        end
    end
    movable[#movable+1]=winner
    for i,slot in ipairs(slots) do ladder.players[slot]=movable[i] end
    return true,winner
end

function LL:MoveToBottom(id,player)
    if not self:Can("award") then return false,"You do not have permission for this action." end
    local allowed,message=self:CheckLadderMutation(id,"move")
    if not allowed then return false,message end
    return self:RotateList(self:GetLadder(id),player)
end

-- Internal API for recording an explicitly approved award; no automatic awarding.
function LL:RecordAward(data)
    if not self:Can("award") then return false, "You do not have permission for this action." end
    if type(data) ~= "table" then return false, "Missing award data." end
    local recipient = clean(data.recipient)
    if not recipient then return false, "Missing recipient." end
    local mode = data.mode or "guild"
    if mode ~= "guild" and mode ~= "pug" then return false, "Invalid mode." end
    local id = data.ladderID or self.db.settings.selectedLadder
    local ladder = self:GetLadder(id)
    local charge = data.charge == true
    if mode == "pug" and data.recipientIsGuild ~= true then charge = false end
    local chargedPlayer = clean(data.chargedPlayer) or recipient
    if charge and (not ladder or not self:FindPosition(id, chargedPlayer)) then
        return false, "Charged player is not on the selected ladder."
    end
    if ladder then
        local allowed,message=self:CheckLadderMutation(id,"award")
        if not allowed then return false,message end
    end
    if charge then
        local ok, canonical = self:RotateList(ladder,chargedPlayer)
        if not ok then return false, canonical end
        chargedPlayer=canonical
        if ladder.raid then self:TrackRaidAward(ladder,canonical) end
    end
    table.insert(self.db.history, {
        recipient = recipient, itemID = data.itemID, itemLink = data.itemLink,
        boss = data.boss or "Unknown", raid = (ladder and ladder.raid and ladder.name) or data.raid or "Unknown",
        masterLadderID=ladder and ladder.raid and ladder.raid.masterID or nil,
        raidSessionID=ladder and ladder.raid and id or nil,
        ladderID = id, ladderName = ladder and ladder.name, mode = mode,
        charged = charge, chargedPlayer = charge and chargedPlayer or nil,
        timestamp = time(), note = data.note,
    })
    return true, self.db.history[#self.db.history]
end

-- Accept only ordinary item hyperlinks, not arbitrary WoW escape sequences.
-- A blank field keeps manual priority-only awards available.
function LL:ParseLootLink(value)
    if issecretvalue and issecretvalue(value) then return false,"Item link is unavailable." end
    if value==nil or value=="" then return true,nil,nil end
    if type(value)~="string" or #value>1024 or value:find("%c") then
        return false,"Paste or Shift-click a valid item link."
    end
    local raw=value:match("^ *(.-) *$")
    if raw=="" then return true,nil,nil end
    local color,payload,label=raw:match("^(|c%x%x%x%x%x%x%x%x)|H(item:[%d:%-]+)|h%[([^|%[%]]+)%]|h|r$")
    if not payload then color,payload,label=raw:match("^(|cnIQ%d:)|H(item:[%d:%-]+)|h%[([^|%[%]]+)%]|h|r$") end
    if not payload then payload,label=raw:match("^|H(item:[%d:%-]+)|h%[([^|%[%]]+)%]|h$") end
    local idText,tail
    if payload then idText,tail=payload:match("^item:(%d+)(.*)$") end
    local id=tonumber(idText)
    if not id or id<1 or id>2147483647 or (tail~="" and not tail:match("^:")) or #label>160 then return false,"Paste or Shift-click a valid item link." end
    local link=(color or "").."|H"..payload.."|h["..label.."]|h"..(color and "|r" or "")
    return true,link,id,label
end

-- Manual award: records the decision, not a physical item transfer.
function LL:AwardPlayer(id, player, itemLink, charge)
    if not self:Can("award") then return false, "You do not have permission for this action." end
    local ladder = id and self:GetLadder(id)
    local position = ladder and self:FindPosition(id, player)
    if not position then return false, "Player not found on this ladder." end
    local recipient = ladder.players[position]
    if self:IsFrozen(id,recipient) then return false,"Player is frozen or absent and cannot receive ladder loot." end
    local valid,link,itemID=self:ParseLootLink(itemLink)
    if not valid then return false,link end
    if charge~=nil and type(charge)~="boolean" then return false,"Invalid award type." end
    charge=charge~=false
    if #self.db.history>=20000 then return false,"Loot history is full; export/recovery is required before further awards." end
    local priorWin=0
    if charge and ladder.raid then
        for i,n in ipairs(ladder.raid.awards) do if n==recipient then priorWin=i;break end end
    end
    local ok, entry = self:RecordAward({
        recipient = recipient, ladderID = id, charge = charge,
        itemLink=link,itemID=itemID,mode = "guild",
        recipientIsGuild = true,
        note = link and (charge and "Manual loot award." or "Manual exception; priority unchanged.") or "Manual award; item not specified.",
    })
    if ok then
        entry.manual = true
        entry.positionBefore = position
        entry.positionAfter = self:FindPosition(id, recipient)
        if charge and ladder.raid then entry.priorRaidWin=priorWin end
    end
    return ok, entry
end

-- Undo is intentionally single-step and revision-bound. The exact rotation
-- can be inverted when no roster, freeze, award or other mutation intervened.
function LL:UndoAwardState(ladders,history,index,rev,actor,stamp)
    if type(index)~="number" or index~=#history or index<1 then return false,"Only the latest award can be undone." end
    local h=history[index]
    if not h or h.undone or h.awardRevision~=rev then
        return false,"Undo is no longer safe; the award is old or the ladder has changed."
    end
    local l=ladders[h.ladderID]
    if not l or type(h.positionBefore)~="number" or type(h.positionAfter)~="number" then
        return false,"The original ladder or positions are unavailable."
    end
    if h.raidSessionID and (not l.raid or h.raidSessionID~=h.ladderID or l.raid.masterID~=h.masterLadderID) then
        return false,"The raid has already been merged."
    end
    local result,restoredWins
    if h.charged then
        local slots,movable={},{}
        local before,after
        for i,n in ipairs(l.players) do
            local k=n:lower()
            if not ((l.frozen and l.frozen[k]) or (l.raid and l.raid.absent and l.raid.absent[k])) then
                slots[#slots+1]=i;movable[#movable+1]=n
                if i==h.positionBefore then before=#slots end
                if i==h.positionAfter then after=#slots end
            end
        end
        if not before or not after or after~=#slots or before>after or movable[after]~=h.chargedPlayer then
            return false,"The saved rotation cannot be reversed safely."
        end
        local winner=table.remove(movable,after)
        table.insert(movable,before,winner)
        result={}
        for i,n in ipairs(l.players) do result[i]=n end
        for i,k in ipairs(slots) do result[k]=movable[i] end
        if l.raid then
            local r=l.raid
            local prior=h.priorRaidWin
            if type(prior)~="number" or prior~=math.floor(prior) or prior<0 or prior>#r.awards
                or r.awardCount<1 or r.awards[#r.awards]~=winner then
                return false,"Raid award history cannot be reversed safely."
            end
            restoredWins={}
            for i=1,#r.awards-1 do restoredWins[i]=r.awards[i] end
            if prior>0 then table.insert(restoredWins,prior,winner) end
        end
    elseif h.positionBefore~=h.positionAfter or l.players[h.positionBefore]~=h.recipient then
        return false,"The recorded recipient position changed."
    end
    if result then l.players=result end
    if restoredWins then
        l.raid.awards=restoredWins;l.raid.awardCount=l.raid.awardCount-1
    end
    h.undone=true;h.undoneBy=actor;h.undoneAt=stamp
    return true,"Award undone; history retained."
end

function LL:CanUndoAward(index,actor,override)
    if not self:Can("award") then return false,"Award permission required." end
    local h=self.db.history[index]
    if not h or index~=#self.db.history or h.undone or h.awardRevision~=self:CurrentRevision() then
        return false,"Only the latest unchanged award can be undone."
    end
    if not self.db.ladders[h.ladderID] then return false,"The original ladder is closed." end
    actor=actor or self:CharacterUnitName("player")
    if not self:ValidCharacterName(actor) then return false,"Unable to identify the undoing character." end
    if override==nil then override=self.context and (self.context.personal or self:Can("permissions")) end
    if not override and not self:SameCharacterIdentity(h.actor,actor) then
        return false,"Only the awarding officer or guild master can undo this award."
    end
    if h.raidSessionID and not self:CanOperateRaid(h.ladderID,actor,override) then
        return false,"Only the session owner or guild master can undo this award."
    end
    return true
end

function LL:UndoAward(index,actor,stamp)
    if not self:Can("award") then return false,"Award permission required." end
    return self:UndoAwardState(self.db.ladders,self.db.history,index,self:CurrentRevision(),actor,stamp)
end

-- Testing-only reset: delete the current scope's audit entries, never the
-- ladder order, freezes, or charged-winner state of an open raid.
function LL:CanManageLootHistory()
    return self:Can("permissions") or (self.context and self.context.personal and self:Can("award")) or false
end

function LL:CanClearLootHistory()
    if not self:CanManageLootHistory() then return false,"Only the guild master or personal-mode owner can clear history." end
    for _,ladder in pairs(self.db.ladders) do
        if ladder.raid then return false,"End and merge all active raids before clearing loot history." end
    end
    if #self.db.history==0 then return false,"Loot history is already empty." end
    return true
end

function LL:ClearLootHistory()
    local ok,message=self:CanClearLootHistory()
    if not ok then return false,message end
    local count=#self.db.history
    self.db.history={}
    return true,"Cleared "..count.." loot history records. Ladder positions are unchanged."
end

function LL:Print(message)
    print("|cffd4af37Loot Ladder|r: " .. tostring(message))
end

-- Request the roster on login, first opening, and while data is pending.
-- Throttle requests so opening or repeated events cannot spam the server.
function LL:RequestGuildData()
    if not self.loggedIn or not IsInGuild or not IsInGuild() then return end
    local now = GetTime and GetTime() or time()
    if self.lastRosterRequest and now - self.lastRosterRequest < 5 then return end
    self.lastRosterRequest = now
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster()
    elseif GuildRoster then GuildRoster() end
end

function LL:RetryGuildData()
    if IsLoggedIn and IsLoggedIn() then self.loggedIn = true end
    self:RequestGuildData()
    self:RefreshGuildContext()
    self:RefreshUI()
end

function LL:DebugGuildData()
    local name,rank,index
    if GetGuildInfo then name,rank,index = GetGuildInfo("player") end
    local realm = GetRealmName and GetRealmName()
    self:Print("v" .. self.version .. " | loggedIn=" .. tostring(self.loggedIn)
        .. " | inGuild=" .. tostring(IsInGuild and IsInGuild())
        .. " | guild=" .. tostring(name) .. " | rank=" .. tostring(rank)
        .. " | index=" .. tostring(index) .. " | leader=" .. tostring(IsGuildLeader and IsGuildLeader())
        .. " | realm=" .. ((realm and realm ~= "") and "available" or "hidden")
        .. " | faction=" .. tostring(UnitFactionGroup and UnitFactionGroup("player")))
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:RegisterEvent("PLAYER_GUILD_UPDATE")
boot:RegisterEvent("GUILD_ROSTER_UPDATE")
-- Older clients may not expose every event.
pcall(boot.RegisterEvent,boot,"GUILD_RANKS_UPDATE")
pcall(boot.RegisterEvent,boot,"GROUP_ROSTER_UPDATE")
boot:SetScript("OnEvent",function(_,event,name)
    if event == "ADDON_LOADED" then
        if name ~= addonName then return end
        LL:InitializeDB()
        LL.loggedIn = type(IsLoggedIn) == "function" and IsLoggedIn() or false
        LL:RefreshGuildContext()
        LL:InitializeUI()
        if LL.InitializeSync then LL:InitializeSync();LL:RefreshUI() end
        LL:Print("Loaded. Type /lootladder to open the window.")
        boot:UnregisterEvent("ADDON_LOADED")
    elseif event=="GROUP_ROSTER_UPDATE" then
        if LL.QueueRaidRosterRefresh then LL:QueueRaidRosterRefresh();LL:RefreshUI() end
    elseif LootLadderDB and LL.db then
        if event=="GUILD_ROSTER_UPDATE" then LL.guildRosterVersion=(LL.guildRosterVersion or 0)+1 end
        if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then LL.loggedIn = true end
        if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_GUILD_UPDATE" then
            LL:RequestGuildData()
        end
        LL:RefreshGuildContext()
        LL:RefreshUI()
    end
end)

SLASH_LOOTLADDER1 = "/lootladder"
SlashCmdList.LOOTLADDER = function(message)
    message = (message or ""):match("^%s*(.-)%s*$")
    local cmd, rest = message:match("^(%S+)%s*(.*)$")
    if cmd == "pug" then
        LL:Print("PUG mode is temporarily disabled.")
    elseif cmd == "new" then
        local ok, result, pending = LL:CreateLadder(rest)
        if not ok or pending then LL:Print(result) end
        LL:RefreshUI()
    elseif cmd == "add" then
        local ok, result = LL:AddPlayer(nil, rest)
        LL:Print(result)
        LL:RefreshUI()
    elseif cmd == "launcher" then
        local launcher = LootLadderDB.settings.launcher
        launcher.shown = not launcher.shown
        LL:UpdateLauncher()
    elseif cmd == "sync" and LL.SyncNow then
        LL:SyncNow()
    elseif cmd == "raiddebug" then
        LL:DebugRaidRoster()
    elseif cmd == "debug" then
        LL:RetryGuildData()
        LL:DebugGuildData()
        if LL.SyncStatus then LL:Print(LL:SyncStatus()) end
    elseif cmd == "help" then
        LL:Print("/lootladder | new NAME | add CHARACTER | launcher | sync | debug | raiddebug")
    else
        LL:ToggleUI()
    end
end
