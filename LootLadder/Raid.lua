-- Raid sessions are temporary projections of a named master ladder.
-- Only charged awards are replayed onto the master when a session is merged.
local addonName, LL = ...

local function validName(n)
    return type(n)=="string" and #n>0 and #n<=80 and not n:find("[%s%c|]")
end
local function bare(n) return n:lower():match("^[^-]+") end
local function sameCharacter(a,b)
    if not validName(a) or not validName(b) then return false end
    if a:lower()==b:lower() then return true end
    if a:find("-",1,true) and b:find("-",1,true) then return false end
    return bare(a)==bare(b)
end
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
    if actor==nil then actor=UnitName and UnitName("player") end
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
        return false,"Raid roster is fixed. Use End Raid / Merge to close this session."
    end
    if action=="freeze" then
        local master=self.db.ladders[ladder.raid.masterID]
        local pos=self:FindPosition(id,player)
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
    name=name:match("^%s*(.-)%s*$"):gsub("%-+$","")
    if not validName(name) then return nil end
    local key=bare(name)
    if not key then return nil end
    local unknown=key=="unknown" or key=="unknownobject" or key=="unknownentity" or key=="unknownbeing"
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
    local name,realm=UnitName(unit)
    if not safe(name) then return nil,true end
    name=rosterName(name)
    if name and not name:find("-",1,true) and safe(realm) and type(realm)=="string" and realm~="" then
        -- Use a realm suffix only if exposed through the ordinary game API.
        local qualified=rosterName(name.."-"..realm)
        if qualified then name=qualified end
    end
    return name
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
    local restricted=false
    local function add(name)
        if not name then return end
        local key=name:lower()
        if not seen[key] then
            seen[key]=true;roster[#roster+1]=name
        end
    end
    for i=1,40 do
        local raw
        if type(GetRaidRosterInfo)=="function" then
            local ok,value=pcall(GetRaidRosterInfo,i)
            if ok then raw=value end
        end
        if not safe(raw) then
            -- Respect the game's secret-value restrictions. Do not try to
            -- recover a restricted roster identity from another API.
            restricted=true
        else
            local name=rosterName(raw)
            if not name then
                local blocked
                name,blocked=raidUnitName(i)
                if blocked then restricted=true end
            end
            add(name)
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
        local player=rosterName(UnitName("player"))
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
    return roster,warning
end

function LL:DebugRaidRoster()
    local roster,warning=self:CaptureRaidRoster()
    if not roster then self:Print(warning);return end
    self:Print("Raid roster: "..#roster.." detected: "..table.concat(roster,", "))
    if warning then self:Print(warning) end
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

-- Filter the master order, never the roster order. Only use a bare-name
-- fallback when it is unambiguous in both lists and one side lacks a suffix.
function LL:ProjectRaid(masterID,roster)
    local master=masterID and self.db.ladders[masterID]
    if not master or master.raid then return nil,"Select a master ladder." end
    if not self:ValidRaidRoster(roster) then return nil,"Invalid or incomplete raid roster." end
    local exact,byBare,rosterBare={}, {}, {}
    for _,n in ipairs(master.players) do
        exact[n:lower()]=n
        local k=bare(n)
        if byBare[k]~=nil then byBare[k]=false else byBare[k]=n end
    end
    for _,n in ipairs(roster) do
        local k=bare(n);rosterBare[k]=(rosterBare[k] or 0)+1
    end
    local matched,unlisted={},{}
    for _,n in ipairs(roster) do
        local canonical=exact[n:lower()]
        if not canonical and rosterBare[bare(n)]==1 then
            local candidate=byBare[bare(n)]
            if candidate and sameCharacter(candidate,n) then canonical=candidate end
        end
        if canonical then
            if matched[canonical:lower()] then return nil,"Ambiguous raid character names." end
            matched[canonical:lower()]=true
        else unlisted[#unlisted+1]=n end
    end
    -- Do not let the same character compete on two open sessions of this master.
    for _,l in pairs(self.db.ladders) do
        if l.raid and l.raid.masterID==masterID then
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
    if #players==0 then return nil,"No raid members were found on the selected master ladder." end
    return {players=players,frozen=frozen,unlisted=#unlisted,unlistedNames=unlisted}
end

function LL:StartRaid(masterID,roster,owner)
    if not self:Can("award") then return false,"Award permission is required to start a raid." end
    local projected,message=self:ProjectRaid(masterID,roster)
    if not projected then return false,message end
    owner=owner or (UnitName and UnitName("player"))
    if not validName(owner) then return false,"Unable to identify raid session owner." end
    if #self.db.ladderOrder>=151 then return false,"Too many ladders. Merge old raid sessions first." end
    local id=tostring(self.db.nextLadderID)
    if self.db.ladders[id] then return false,"Invalid next ladder ID." end
    local name="Raid #"..id
    local used={}
    for _,l in pairs(self.db.ladders) do used[l.name:lower()]=true end
    while used[name:lower()] do name=name.."*" end
    if #name>60 then return false,"Unable to name the raid session." end
    local session={name=name,players=projected.players,frozen=projected.frozen,
        raid={masterID=masterID,owner=owner,awards={},awardCount=0}}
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
