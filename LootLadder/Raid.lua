-- Raid sessions are temporary projections of a named master ladder.
-- Only charged awards are replayed onto the master when a session is merged.
local addonName, LL = ...

local function validName(n) return LL:ValidCharacterName(n) end
local function bare(n) return n:lower():match("^[^-]+") or n:lower() end
local function sameCharacter(a,b) return LL:SameCharacterIdentity(a,b) end
local function safe(v) return not issecretvalue or not issecretvalue(v) end

function LL:ActiveRaidCount(masterID)
    local count=0
    for _,l in pairs(self.db.ladders) do
        if l.raid and l.raid.masterID==masterID then count=count+1 end
    end
    return count
end

function LL:CanOperateRaid(id,actor,override)
    local ladder=self:GetLadder(id)
    if not ladder or not ladder.raid then return false end
    if override==nil then override=self.context and (self.context.personal or self:Can("permissions")) end
    if actor==nil then actor=self:CharacterUnitName("player") end
    return override==true or sameCharacter(ladder.raid.owner,actor)
end

function LL:CheckLadderMutation(id,action,player)
    local ladder=self:GetLadder(id)
    if not ladder then return false,"Select a ladder first." end
    id=id or self.db.settings.selectedLadder
    if action=="delete" and ladder.permanent==true then
        return false,"The built-in Master Ladder cannot be deleted."
    end
    if not ladder.raid then
        if self:ActiveRaidCount(id)>0 then
            return false,"Master ladder locked while raid sessions are open. Merge them first."
        end
        return true
    end
    if action=="manage" or action=="delete" or action=="move" then
        return false,"Use Refresh Raid Roster to update attendance, or End Raid / Merge to close this session."
    end
    if action=="freeze" then
        local master=self.db.ladders[ladder.raid.masterID]
        local pos=self:FindPosition(id,player)
        if pos and ladder.raid.absent and ladder.raid.absent[ladder.players[pos]:lower()] then
            return false,"This player is absent and automatically frozen."
        end
        if master and pos and master.frozen and master.frozen[ladder.players[pos]:lower()] then
            return false,"This player is frozen on the master ladder."
        end
    end
    return true
end

-- Some clients return empty/unknown placeholders for unoccupied raid slots
-- and a group count which lags behind the roster. Never treat those slots as
-- characters. Keep actual names (including offline roster members).
local function rosterName(name)
    if not safe(name) or type(name)~="string" then return nil end
    name=LL:NormalizeCharacterName(name:match("^ *(.-) *$"):gsub("%-+$",""))
    if not name then return nil end
    local key=bare(name)
    if not key then return nil end
    local compact=key:gsub(" ","")
    local unknown=compact=="unknown" or compact=="unknownobject" or compact=="unknownentity" or compact=="unknownbeing" or compact=="unknownunit"
    if unknown then return nil end
    for _,constant in ipairs({"UNKNOWN","UNKNOWNOBJECT","UNKNOWNENTITY","UNKNOWNBEING","UNKNOWNUNIT"}) do
        local value=_G[constant]
        if safe(value) and type(value)=="string" and key==value:lower() then return nil end
    end
    return name
end

local function raidUnitName(slot)
    -- UnitExists prevents UnitName placeholders from being interpreted as
    -- actual characters. GetRaidRosterInfo remains preferred for offline
    -- members for whom an active unit token may not exist.
    if type(UnitExists)~="function" or type(UnitName)~="function" then return nil end
    local unit="raid"..slot
    local exists=UnitExists(unit)
    if not safe(exists) then return nil,true end
    if not exists or exists==0 then return nil end
    local name,blocked=LL:CharacterUnitName(unit)
    if blocked then return nil,true end
    return rosterName(name)
end

-- Requester's actual raid, not the GM's raid. Scan all 40 slots because the
-- client's roster can have holes. The reported count is a diagnostic, not
-- an admission requirement: small/underfilled raids use the same path.
function LL:CaptureRaidRoster()
    local inRaid=IsInRaid and IsInRaid()
    if not safe(inRaid) then return nil,"Raid roster is unavailable right now." end
    if not inRaid then return nil,"Join a raid before starting a raid ladder." end
    if type(GetRaidRosterInfo)~="function" and
        (type(UnitExists)~="function" or type(UnitName)~="function") then
        return nil,"Raid roster APIs are unavailable."
    end
    local roster,seen={},{}
    local leaderCandidates={}
    local restricted=false
    local function add(name)
        if not name then return end
        local key=name:lower()
        if not seen[key] then
            seen[key]=true;roster[#roster+1]=name
        end
    end
    for i=1,40 do
        local raw,rank
        if type(GetRaidRosterInfo)=="function" then
            local ok,value,memberRank=pcall(GetRaidRosterInfo,i)
            if ok then raw,rank=value,memberRank end
        end
        if not safe(raw) then
            -- Respect the game's secret-value restrictions. Do not try to
            -- recover a restricted roster identity from another API.
            restricted=true
        else
            local name=rosterName(raw)
            if not name or not name:find(" ",1,true) then
                local unitName,blocked=raidUnitName(i)
                if blocked then restricted=true end
                if not name then
                    name=unitName
                elseif unitName and unitName:find(" ",1,true) then
                    -- Prefer a full surname from the same occupied slot when
                    -- the roster only exposes its first name or old separator.
                    local base=bare(name)
                    if base==unitName:lower():match("^([^ ]+)") or
                        name:lower():gsub("-"," ")==unitName:lower() then
                        name=unitName
                    end
                end
            end
            add(name)
            if name and safe(rank) then
                local leader=rank==2
                -- Ordinary rank metadata is authoritative. If unavailable,
                -- the public unit-leader flag is an optional fallback.
                if rank==nil and type(UnitIsGroupLeader)=="function" then
                    local ok,v=pcall(UnitIsGroupLeader,"raid"..i)
                    leader=ok and safe(v) and (v==true or v==1)
                end
                if leader then leaderCandidates[name:lower()]=name end
            end
        end
    end
    local count
    if type(GetNumGroupMembers)=="function" then
        local reported=GetNumGroupMembers()
        if safe(reported) and type(reported)=="number" and reported>=0 and reported<=40 then count=reported end
    end
    -- A transient name may appear both qualified and unqualified. Retain
    -- the qualified name, but never collapse two distinct realm-qualified
    -- characters into one. Ambiguous bare aliases are omitted and flagged.
    local qualified={}
    for _,name in ipairs(roster) do
        if name:find("-",1,true) then
            local key=bare(name)
            qualified[key]=(qualified[key] or 0)+1
        end
    end
    local ambiguous=false
    for i=#roster,1,-1 do
        local name=roster[i]
        local aliases=not name:find("-",1,true) and qualified[bare(name)]
        if aliases then
            if aliases>1 then ambiguous=true end
            seen[name:lower()]=nil
            table.remove(roster,i)
        end
    end
    -- IsInRaid proves the current character belongs to this raid. If a small
    -- count mismatch remains after scanning, its own public name may be the
    -- missing member. Never invent other members or read hidden realm IDs.
    if not restricted and count and count>#roster and type(UnitName)=="function" and (#roster>0 or count==1) then
        local player=rosterName(self:CharacterUnitName("player"))
        local found=false
        if player then
            for _,name in ipairs(roster) do if sameCharacter(name,player) then found=true;break end end
            if not found then add(player) end
        end
    end
    if #roster==0 then
        return nil,restricted and "Raid names are restricted right now. Try again outside the encounter."
            or "No raid member names are available yet. Try again."
    end
    local warning
    if restricted then warning="Some raid names are restricted; review the detected names before confirming."
    elseif ambiguous then warning="Some raid names were ambiguous; review the detected names before confirming."
    elseif count and count~=#roster then
        warning="Game reports "..count.." raid members; detected "..#roster..". Review the detected names before confirming."
    end
    local leader
    local candidates=0
    for _,n in pairs(leaderCandidates) do
        candidates=candidates+1
        leader=self:ResolveRaidLeader(roster,n)
    end
    if candidates~=1 then leader=nil end
    return roster,warning,leader
end

-- The display identity belongs to the requester's captured raid roster;
-- it is cosmetic metadata, not proof of guild rank or session ownership.
function LL:ResolveRaidLeader(roster,leader)
    if not validName(leader) or type(roster)~="table" then return nil end
    local match,count=nil,0
    for _,n in ipairs(roster) do
        if validName(n) and sameCharacter(n,leader) then
            match=n;count=count+1
        end
    end
    if count==1 then return match end
end

local function truncateName(value,limit)
    if #value<=limit then return value end
    local stop=limit
    while stop>0 do
        local b=value:byte(stop+1)
        if not b or b<128 or b>191 then break end
        stop=stop-1
    end
    return value:sub(1,stop)
end

function LL:BuildRaidName(leader,id)
    if not leader then return "Raid #"..tostring(id) end
    local base=leader
    -- If a full regional name includes a transport realm suffix, show only
    -- the character's name. Keep legacy hyphenated names otherwise.
    if base:find(" ",1,true) then base=base:match("^[^-]+") or base end
    local used={}
    for _,l in pairs(self.db.ladders) do used[l.name:lower()]=true end
    local suffix="'s Raid"
    local name=truncateName(base,60-#suffix)..suffix
    local clash=0
    while used[name:lower()] do
        clash=clash+1
        suffix="'s Raid ("..id..(clash>1 and "-"..clash or "")..")"
        name=truncateName(base,60-#suffix)..suffix
    end
    return name
end

function LL:DebugRaidRoster()
    local roster,warning,leader=self:CaptureRaidRoster()
    if not roster then self:Print(warning);return end
    self:Print("Raid roster: "..#roster.." detected: "..table.concat(roster,", "))
    self:Print("Raid leader: "..(leader or "unavailable"))
    if warning then self:Print(warning) end
    local id=self.db.settings.selectedLadder
    local selected=self:GetLadder(id)
    if selected and selected.raid then
        id=selected.raid.masterID
        selected=self:GetLadder(id)
    end
    if selected then
        local projected,message=self:ProjectRaid(id,roster,true)
        if projected then
            self:Print(selected.name..": "..#projected.players.." matched: "..table.concat(projected.players,", "))
            if projected.unlisted>0 then
                self:Print("Unmatched (not on this master or name differs): "..table.concat(projected.unlistedNames,", "))
            end
        else
            self:Print(selected.name..": "..message)
        end
    end
end

function LL:ValidRaidRoster(roster)
    if type(roster)~="table" or #roster<1 or #roster>40 then return false end
    local seen,count={},0
    for k in pairs(roster) do
        if type(k)~="number" or k~=math.floor(k) or k<1 or k>#roster then return false end
        count=count+1
    end
    if count~=#roster then return false end
    for _,n in ipairs(roster) do
        if not validName(n) or seen[n:lower()] then return false end
        seen[n:lower()]=true
    end
    return true
end

-- Filter the master order, never the roster order. Exact full names win.
-- A unique legacy formatting match may omit the separating space or use a
-- hyphen instead. Never guess a surname from just a first name.
function LL:ProjectRaid(masterID,roster,diagnosticOnly,sessionID)
    local master=masterID and self.db.ladders[masterID]
    if not master or master.raid then return nil,"Select a master ladder." end
    if not self:ValidRaidRoster(roster) then return nil,"Invalid or incomplete raid roster." end
    local exact,byBare,rosterBare={}, {}, {}
    local masterFormat,rosterFormat={},{}
    local function formatKey(n)
        local base=bare(n)
        if base:find(" ",1,true) then return base:gsub(" ",""),true end
        -- A hyphen may be an old surname separator or a realm suffix; only
        -- permit this alternate key if compared to a full two-part name.
        return n:lower():gsub("-",""),false
    end
    local function indexFormat(index,n)
        local k=formatKey(n)
        if index[k]~=nil then index[k]=false else index[k]=n end
    end
    for _,n in ipairs(master.players) do
        indexFormat(masterFormat,n)
        exact[n:lower()]=n
        local k=bare(n)
        if byBare[k]~=nil then byBare[k]=false else byBare[k]=n end
    end
    for _,n in ipairs(roster) do
        local k=bare(n);rosterBare[k]=(rosterBare[k] or 0)+1
        indexFormat(rosterFormat,n)
    end
    local matched,unlisted={},{}
    for _,n in ipairs(roster) do
        local canonical=exact[n:lower()]
        if not canonical and rosterBare[bare(n)]==1 then
            local candidate=byBare[bare(n)]
            if candidate and sameCharacter(candidate,n) then canonical=candidate end
        end
        if not canonical then
            local k,full=formatKey(n)
            local candidate=masterFormat[k]
            if candidate and rosterFormat[k] and rosterFormat[k]==n then
                local _,candidateFull=formatKey(candidate)
                -- Do not equate two differently split full names. A first-
                -- name-only entry cannot match a two-part name by this key.
                if full~=candidateFull then canonical=candidate end
            end
        end
        if canonical then
            if matched[canonical:lower()] then return nil,"Ambiguous raid character names." end
            matched[canonical:lower()]=true
        else unlisted[#unlisted+1]=n end
    end
    -- Do not let the same character compete on two open sessions of this master.
    for id,l in pairs(self.db.ladders) do
        if id~=sessionID and not diagnosticOnly and l.raid and l.raid.masterID==masterID then
            for _,n in ipairs(l.players) do
                if matched[n:lower()] then return nil,n.." is already in an active raid of this master." end
            end
        end
    end
    local players,frozen={},{}
    for _,n in ipairs(master.players) do
        local key=n:lower()
        if matched[key] then
            players[#players+1]=n
            if master.frozen and master.frozen[key] then frozen[key]=true end
        end
    end
    if #players==0 and not sessionID and not diagnosticOnly then return nil,"No raid members were found on the selected master ladder." end
    return {players=players,frozen=frozen,unlisted=#unlisted,unlistedNames=unlisted}
end

-- The authoritative client classifies unmatched roster names using its
-- public guild roster. Missing/incomplete guild data is not proof of a PUG.
function LL:ClassifyRaidGuests(unlisted)
    local members,complete={},false
    if self.context and not self.context.personal and type(GetNumGuildMembers)=="function"
        and type(GetGuildRosterInfo)=="function" then
        local count=GetNumGuildMembers()
        if safe(count) and type(count)=="number" and count>=1 and count<=10000 and count==math.floor(count) then
            complete=true
            for i=1,count do
                local ok,n=pcall(GetGuildRosterInfo,i)
                n=ok and self:NormalizeCharacterName(n) or nil
                if n then members[#members+1]=n else complete=false end
            end
        end
    end
    local guests={}
    for _,name in ipairs(unlisted) do
        local exact,matches=false,0
        for _,n in ipairs(members) do
            if n:lower()==name:lower() then exact=true end
            if sameCharacter(n,name) then matches=matches+1 end
        end
        local status=(exact or matches==1) and "unranked" or (complete and matches==0 and "pug" or "unknown")
        guests[#guests+1]={name=name,status=status}
    end
    table.sort(guests,function(a,b) return a.name:lower()<b.name:lower() end)
    return guests
end

function LL:CanRefreshRaid(id,actor)
    local l=id and self:GetLadder(id)
    return l and l.raid and sameCharacter(l.raid.owner,actor or self:CharacterUnitName("player")) or false
end

function LL:IsRaidAbsent(id,player)
    local l=id and self:GetLadder(id)
    local pos=l and self:FindPosition(id,player)
    return pos and l.raid and l.raid.absent and l.raid.absent[l.players[pos]:lower()]==true or false
end

-- Preserve every prior participant and all prior order/award history. New
-- ranked arrivals enter according to the master with this raid's wins
-- replayed. Existing participants are never reordered by a roster refresh.
function LL:PreviewRaidRefresh(id,roster)
    local l=id and self:GetLadder(id)
    if not l or not l.raid then return nil,"Select an active raid ladder." end
    local r=l.raid
    local projected,msg=self:ProjectRaid(r.masterID,roster,false,id)
    if not projected then return nil,msg end
    local master=self.db.ladders[r.masterID]
    local present,known,players,absent,frozen={}, {}, {}, {}, {}
    for _,n in ipairs(projected.players) do present[n:lower()]=true end
    for _,n in ipairs(l.players) do
        local key=n:lower()
        known[key]=true
        players[#players+1]=n
        if not present[key] then absent[key]=true end
        if l.frozen and l.frozen[key] then frozen[key]=true end
    end
    local virtual={players={},frozen=master.frozen}
    for i,n in ipairs(master.players) do virtual.players[i]=n end
    for _,winner in ipairs(r.awards) do
        local ok,why=self:RotateList(virtual,winner)
        if not ok then return nil,"Could not calculate arrival priority: "..tostring(why) end
    end
    local rank={}
    for i,n in ipairs(virtual.players) do rank[n:lower()]=i end
    local arrivals=0
    for _,n in ipairs(virtual.players) do
        local key=n:lower()
        if present[key] and not known[key] then
            local slot=#players+1
            for i,old in ipairs(players) do
                if rank[old:lower()]>rank[key] then slot=i;break end
            end
            table.insert(players,slot,n)
            if master.frozen and master.frozen[key] then frozen[key]=true end
            arrivals=arrivals+1
        end
    end
    local guests=self:ClassifyRaidGuests(projected.unlistedNames)
    local oldAbsent,oldGuests=r.absent or {},r.guests or {}
    local changed=arrivals>0 or #guests~=#oldGuests or r.absent==nil or r.guests==nil
    for key in pairs(absent) do if not oldAbsent[key] then changed=true end end
    for key in pairs(oldAbsent) do if not absent[key] then changed=true end end
    for i,g in ipairs(guests) do
        if not oldGuests[i] or oldGuests[i].name~=g.name or oldGuests[i].status~=g.status then changed=true end
    end
    return {players=players,frozen=frozen,absent=absent,guests=guests,changed=changed}
end

function LL:RefreshRaidRoster(id,roster)
    if not self:Can("award") then return false,"Award permission is required to refresh a raid." end
    local data,message=self:PreviewRaidRefresh(id,roster)
    if not data then return false,message end
    if not data.changed then return true,"Raid roster already current.","unchanged" end
    local l=id and self:GetLadder(id)
    l.players,l.frozen=data.players,data.frozen
    l.raid.absent,l.raid.guests=data.absent,data.guests
    return true,"Raid roster refreshed."
end

-- Only the local owner can report attendance; never substitute the GM's
-- unrelated raid. Tracking is armed by Start Raid or an explicit refresh,
-- and is intentionally not persisted across reload/disconnect.
function LL:TrackLocalRaid(id)
    if id and self:CanRefreshRaid(id) then
        self.trackedRaid={id=id,scope=self:Scope()}
    end
end

function LL:QueueRaidRosterRefresh()
    local tracked=self.trackedRaid
    if tracked and self:SameScope(tracked.scope) then
        tracked.due=(GetTime and GetTime() or time())+2
    end
end

function LL:RaidRosterPending(id)
    local t=self.trackedRaid
    if not self:CanRefreshRaid(id) then return false end
    return not t or t.id~=id or not self:SameScope(t.scope) or t.due~=nil
end

function LL:TickRaidRoster()
    local t=self.trackedRaid
    if not t then return end
    if not self:SameScope(t.scope) or not self:CanRefreshRaid(t.id) or not self:Can("award") then
        self.trackedRaid=nil;return
    end
    local now=GetTime and GetTime() or time()
    if not t.due or now<t.due then return end
    if self.CanEditNow and not self:CanEditNow() then t.due=now+3;return end
    local roster,warning=self:CaptureRaidRoster()
    if not roster or warning then
        -- A partial/secret/stale roster must not auto-freeze valid members.
        -- An explicit refresh can confirm incomplete public data.
        t.due=now+5;return
    end
    local preview,message=self:PreviewRaidRefresh(t.id,roster)
    if not preview then
        t.due=now+10
        if t.problem~=message then self:Print(message);t.problem=message end
        return
    end
    t.problem=nil
    if not preview.changed then t.due=nil;self:RefreshUI();return end
    local ok,detail,pending=self:RefreshRaidRoster(t.id,roster)
    if not ok then t.due=now+5
    elseif pending then t.due=now+3
    else t.due=nil end
    if ok then self:RefreshUI() end
end

function LL:StartRaid(masterID,roster,owner,leader)
    if not self:Can("award") then return false,"Award permission is required to start a raid." end
    local projected,message=self:ProjectRaid(masterID,roster)
    if not projected then return false,message end
    owner=owner or self:CharacterUnitName("player")
    if not validName(owner) then return false,"Unable to identify raid session owner." end
    if #self.db.ladderOrder>=151 then return false,"Too many ladders. Merge old raid sessions first." end
    local id=tostring(self.db.nextLadderID)
    if self.db.ladders[id] then return false,"Invalid next ladder ID." end
    local reported=leader and leader~="" and self:ResolveRaidLeader(roster,leader) or nil
    if leader and leader~="" and not reported then return false,"Reported raid leader is not on the captured roster." end
    local name=self:BuildRaidName(reported or owner,id)
    local session={name=name,players=projected.players,frozen=projected.frozen,
        raid={masterID=masterID,owner=owner,awards={},awardCount=0,absent={},guests=self:ClassifyRaidGuests(projected.unlistedNames)}}
    self.db.nextLadderID=self.db.nextLadderID+1
    self.db.ladders[id]=session
    self.db.ladderOrder[#self.db.ladderOrder+1]=id
    self.db.settings.selectedLadder=id
    return true,id
end

-- Only last-win order is required to replay repeated wins with fixed frozen
-- slots. History still preserves every individual manual award.
function LL:TrackRaidAward(ladder,player)
    local r=ladder.raid
    if not r then return end
    for i=#r.awards,1,-1 do
        if r.awards[i]:lower()==player:lower() then table.remove(r.awards,i) end
    end
    r.awards[#r.awards+1]=player
    r.awardCount=r.awardCount+1
end

-- Used by both the authoritative commit and replica delta processing.
-- Work on a separate order first, so a bad merge cannot partially move names.
function LL:MergeRaidState(ladders,order,id)
    local session=ladders[id]
    local r=session and session.raid
    local master=r and ladders[r.masterID]
    if not master or master.raid then return false,"Raid session or master ladder not found." end
    local projected={players={},frozen=master.frozen}
    for i,n in ipairs(master.players) do projected.players[i]=n end
    for _,winner in ipairs(r.awards) do
        local ok,message=self:RotateList(projected,winner)
        if not ok then return false,"Cannot merge "..winner..": "..tostring(message) end
    end
    local index
    for i,v in ipairs(order) do if v==id then index=i;break end end
    if not index then return false,"Raid session is missing from the list order." end
    master.players=projected.players
    ladders[id]=nil
    table.remove(order,index)
    return true,r.masterID
end

function LL:EndRaid(id)
    if not self:Can("award") then return false,"Award permission is required to merge a raid." end
    local ok,result=self:MergeRaidState(self.db.ladders,self.db.ladderOrder,id)
    if ok and self.db.settings.selectedLadder==id then self.db.settings.selectedLadder=result end
    return ok,result
end
