-- Guild-only synchronization, protocol 9. Exactly one designated writer.
-- Durable explicit handoffs, never automatic timeout-based promotion.
local addonName, LL = ...
local PREFIX, VERSION = "LootLadder061", "9"
local CHUNK, MAX_BYTES, MAX_PARTS = 180, 240000, 1400
local MAX_QUEUE, MAX_INCOMING = 2400, 32
local unpack = unpack or table.unpack
local function clock() return GetTime and GetTime() or time() end
local function integer(v, low, high)
    return type(v)=="number" and v==math.floor(v) and v>=low and v<=high
end
local function copy(v)
    if type(v)~="table" then return v end
    local t={} for k,x in pairs(v) do t[k]=copy(x) end return t
end
local function safe(v) return not issecretvalue or not issecretvalue(v) end
local function stringOK(v,n)
    return type(v)=="string" and #v>0 and #v<=n and not v:find("[%c|]")
end
local function keyName(s) return type(s)=="string" and s:lower() or "" end
local function sameName(a,b) return LL:SameCharacterIdentity(a,b) end

-- Deterministic length-prefixed, printable wire format. No Lua evaluation,
-- deserializing functions or arbitrary keys into SavedVariables.
local function encode(value)
    local out={}
    local function add(v,d)
        assert(d<=10,"Depth")
        local typ=type(v)
        if typ=="string" then
            local s=v:gsub("[^%w ._%-]",function(c) return string.format("%%%02X",c:byte()) end)
            out[#out+1]="s"..#s..":"..s
        elseif typ=="number" then
            assert(v==v and math.abs(v)<1e15,"Number")
            out[#out+1]="n"..tostring(v)..";"
        elseif typ=="boolean" then out[#out+1]=v and "t" or "f"
        elseif typ=="table" then
            local keys={}
            for k in pairs(v) do
                assert(type(k)=="number" or type(k)=="string","Key")
                keys[#keys+1]=k
            end
            table.sort(keys,function(a,b)
                if type(a)==type(b) then return a<b end
                return type(a)<type(b)
            end)
            out[#out+1]="m"..#keys..":"
            for _,k in ipairs(keys) do add(k,d+1); add(v[k],d+1) end
        else error("Unsupported value") end
    end
    add(value,0)
    return table.concat(out)
end
local function decode(s)
    if type(s)~="string" or #s>MAX_BYTES then return nil end
    local pos, nodes=1,0
    local function read(d)
        nodes=nodes+1
        assert(d<=10 and nodes<=100000 and pos<=#s,"Bounds")
        local tag=s:sub(pos,pos);pos=pos+1
        if tag=="t" then return true elseif tag=="f" then return false end
        if tag=="n" then
            local stop=assert(s:find(";",pos,true)); assert(stop-pos<=24)
            local x=assert(tonumber(s:sub(pos,stop-1)));assert(x==x and math.abs(x)<1e15)
            pos=stop+1;return x
        end
        assert(tag=="s" or tag=="m")
        local stop=assert(s:find(":",pos,true)); assert(stop-pos<=7)
        local count=assert(tonumber(s:sub(pos,stop-1)))
        assert(integer(count,0,MAX_BYTES));pos=stop+1
        if tag=="s" then
            assert(pos+count-1<=#s)
            local x=s:sub(pos,pos+count-1);pos=pos+count
            return (x:gsub("%%(%x%x)",function(h) return string.char(tonumber(h,16)) end))
        end
        assert(count<=50000)
        local t={}
        for i=1,count do
            local k=read(d+1);assert(type(k)=="string" or type(k)=="number")
            assert(t[k]==nil);t[k]=read(d+1)
        end
        return t
    end
    local ok,value=pcall(read,0)
    if ok and pos==#s+1 then return value end
end
local function digest(s)
    local a,b=1,0
    for i=1,#s do a=(a+s:byte(i))%65521; b=(b+a)%65521 end
    return tostring(b*65536+a)
end

local function revision(db) return integer(db.syncRevision,0,2147483646) and db.syncRevision or 0 end
local function state(db)
    return {ladders=db.ladders,order=db.ladderOrder,nextID=db.nextLadderID,
        history=db.history,permissions=db.permissions}
end
local function dense(t,max)
    if type(t)~="table" or #t>max then return false end
    local count=0
    for k in pairs(t) do if not integer(k,1,#t) then return false end;count=count+1 end
    return count==#t
end
local function validLadder(l)
    if type(l)~="table" or not stringOK(l.name,60) or not dense(l.players,1000) then return false end
    local names={}
    for _,n in ipairs(l.players) do
        if not LL:ValidCharacterName(n) or names[n:lower()] then return false end
        names[n:lower()]=true
    end
    if l.frozen~=nil then
        if type(l.frozen)~="table" then return false end
        for k,v in pairs(l.frozen) do if not names[k] or v~=true then return false end end
    end
    if l.permanent~=nil and (l.permanent~=true or l.name~="Master Ladder" or l.raid~=nil) then return false end
    if l.raid~=nil then
        local r=l.raid
        if type(r)~="table" or #l.players<1 or not stringOK(r.masterID,20)
            or not r.masterID:match("^%d+$") or not LL:ValidCharacterName(r.owner)
            or not dense(r.awards,1000) or not integer(r.awardCount,#r.awards,2147483646)
            or (r.awardCount>0 and #r.awards==0) then return false end
        local seen={}
        for _,n in ipairs(r.awards) do
            if not stringOK(n,80) or not names[n:lower()] or seen[n:lower()] then return false end
            seen[n:lower()]=true
        end
        local present=#l.players
        if r.absent~=nil then
            if type(r.absent)~="table" then return false end
            for k,v in pairs(r.absent) do
                if not names[k] or v~=true then return false end
                present=present-1
            end
        end
        if r.guests~=nil then
            if not dense(r.guests,40) then return false end
            local guestNames={}
            for _,g in ipairs(r.guests) do
                if type(g)~="table" or not LL:ValidCharacterName(g.name)
                    or (g.status~="pug" and g.status~="unranked" and g.status~="unknown")
                    or names[g.name:lower()] or guestNames[g.name:lower()] then return false end
                for k in pairs(g) do if k~="name" and k~="status" then return false end end
                guestNames[g.name:lower()]=true
            end
            present=present+#r.guests
        end
        if present>40 then return false end
        for k in pairs(r) do
            if k~="masterID" and k~="owner" and k~="awards" and k~="awardCount" and k~="absent" and k~="guests" then return false end
        end
    end
    for k in pairs(l) do if k~="name" and k~="players" and k~="frozen" and k~="raid" and k~="permanent" then return false end end
    return true
end
local allowedHistory={recipient=true,itemID=true,itemLink=true,boss=true,raid=true,ladderID=true,
    ladderName=true,mode=true,charged=true,chargedPlayer=true,timestamp=true,note=true,manual=true,
    positionBefore=true,positionAfter=true,actor=true,masterLadderID=true,raidSessionID=true,
    awardRevision=true,priorRaidWin=true,undone=true,undoneBy=true,undoneAt=true}
local function validHistory(h)
    if type(h)~="table" or not stringOK(h.recipient,80) then return false end
    if h.awardRevision~=nil and not integer(h.awardRevision,1,2147483646) then return false end
    if h.priorRaidWin~=nil and not integer(h.priorRaidWin,0,1000) then return false end
    if h.undone~=nil then
        if h.undone~=true or h.awardRevision==nil or not LL:ValidCharacterName(h.undoneBy)
            or not integer(h.undoneAt,0,99999999999) then return false end
    elseif h.undoneAt~=nil or h.undoneBy~=nil then return false end
    for k,v in pairs(h) do
        if not allowedHistory[k] then return false end
        if type(v)=="string" then
            -- Item links contain | delimiters by design, but no control bytes.
            if #v>2048 or v:find("%c") or (k~="itemLink" and v:find("|",1,true)) then return false end
        elseif type(v)~="number" and type(v)~="boolean" then return false end
    end
    return true
end
local function validPermissions(p)
    if type(p)~="table" then return false end
    local count=0
    for k,v in pairs(p) do
        count=count+1
        if count>100 or not stringOK(k,120) or not k:match("^%d+:") or type(v)~="table" then return false end
        for a,b in pairs(v) do
            if not ({create=true,manage=true,award=true,freeze=true,delete=true})[a] or type(b)~="boolean" then return false end
        end
    end
    return true
end
local function validState(s)
    if type(s)~="table" or type(s.ladders)~="table" or not dense(s.order,151)
        or not integer(s.nextID,1,2147483647) or not dense(s.history,20000)
        or not validPermissions(s.permissions) then return false end
    local seen,names,permanent={}, {}, 0
    for i,id in ipairs(s.order) do
        if type(id)~="string" or not id:match("^%d+$") or not integer(tonumber(id),0,s.nextID-1)
            or seen[id] or not validLadder(s.ladders[id]) then return false end
        local l=s.ladders[id]
        if l.permanent then
            permanent=permanent+1
            if i~=1 then return false end
        elseif id=="0" then return false end
        local name=l.name:lower()
        if names[name] then return false end
        seen[id],names[name]=true,true
    end
    if permanent~=1 then return false end
    for id in pairs(s.ladders) do if not seen[id] then return false end end
    local occupancy={}
    for _,l in pairs(s.ladders) do
        if l.raid then
            local r=l.raid
            local master=s.ladders[r.masterID]
            if not master or master.raid then return false end
            local members,occupied={},occupancy[r.masterID] or {}
            occupancy[r.masterID]=occupied
            for _,n in ipairs(master.players) do members[n:lower()]=n end
            for _,n in ipairs(l.players) do
                local key=n:lower()
                if members[key]~=n or occupied[key] then return false end
                if master.frozen and master.frozen[key] and (not l.frozen or not l.frozen[key]) then return false end
                occupied[key]=true
            end
            for _,winner in ipairs(r.awards) do
                if members[winner:lower()]~=winner or (master.frozen and master.frozen[winner:lower()]) then return false end
            end
        end
    end
    for _,h in ipairs(s.history) do if not validHistory(h) then return false end end
    return true
end

local S={queue={},incoming={},seen={},requests={},counter=0,transport=false,preparedScopes={}}
LL.sync=S
function LL:CurrentRevision() return self.db and revision(self.db) or 0 end
function LL:SameRevision(rev)
    return rev==nil or rev==self:CurrentRevision()
end
local realCan=LL.Can
function S:gm()
    return LL.context and not LL.context.personal and realCan(LL,"permissions")
end
local function epoch() return LL.db.syncEpoch or 0 end
local function host() return LL.db.syncHost or "" end
local function eligible(member,permissions)
    if not member or member.index==0 then return false end
    local p=LL:GetRankPermissions(member.index,member.rank,permissions)
    return p.create==true and p.manage==true and p.award==true
end
function S:master()
    if not LL.context or LL.context.personal then return false end
    if host()=="" then return self:gm() end
    if not LL.db.syncGrant or not sameName(host(),LL:CharacterUnitName("player")) then return false end
    return realCan(LL,"create") and realCan(LL,"manage") and realCan(LL,"award")
end
local function authority(member)
    if host()=="" then return member.index==0 end
    return sameName(member.name,host())
end
local function currentPacket(p)
    return p.epoch==epoch() and p.host==host()
end
function S:active()
    return LL.context and not LL.context.personal and LL:SameScope(LL:Scope())
end
function S:roster(sender)
    if not stringOK(sender,120) or not GetNumGuildMembers or not GetGuildRosterInfo then return nil end
    local count=GetNumGuildMembers()
    if not integer(count,1,10000) then return nil end
    local exact,match,ambiguous
    for i=1,count do
        local name,rank,index=GetGuildRosterInfo(i)
        if safe(name) and safe(rank) and safe(index) and type(name)=="string" and type(rank)=="string" and integer(index,0,99) then
            if keyName(name)==keyName(sender) then
                if exact then return nil end
                exact={name=name,rank=rank,index=index}
            elseif sameName(name,sender) then
                if match then ambiguous=true end
                match={name=name,rank=rank,index=index}
            end
        end
    end
    if exact then
        if not sender:find("-",1,true) and match then return nil end
        return exact
    end
    if not ambiguous then return match end
end
function S:reset()
    self.queue={};self.incoming={};self.seen={};self.requests={}
    self.pending=nil;self.live=nil;self.remoteRev=nil;self.lastQuery=nil;self.needsSnapshot=nil
    self.lastBeat=nil;self.snapshotWanted=nil;self.problem=nil;self.lastSend=nil;self.sendError=nil
    self.scope=LL:Scope();self.wasGM=self:gm() and true or false
    self.peerQueries={};self.lastGMQuery=nil;self.manualTrust=nil;self.returnWanted=nil;self.returnRequested=nil;self.transferWanted=nil
    if LL.db and LL.db.syncTransfer and not LL.db.syncTransferConfirmed and not self.preparedScopes[self.scope] then self.transferWanted=true end
    if self:master() then
        LL.db.syncRevision=revision(LL.db)
        LL.db.syncUpdated=LL.db.syncUpdated or time()
    end
end
function S:context()
    local gm=self:gm() and true or false
    if self.scope~=LL:Scope() or self.wasGM~=gm then self:reset() end
end
function S:enqueue(kind,p)
    if not self.transport or not self:active() then return false end
    self:context()
    p.scope=LL:Scope()
    if p.epoch==nil then p.epoch=epoch();p.host=host() end
    local ok,body=pcall(encode,p)
    if not ok or #body>MAX_BYTES then self.problem="Sync data exceeds supported size"; return false end
    local total=math.max(1,math.ceil(#body/CHUNK))
    if #self.queue+total>MAX_QUEUE then self.problem="Sync queue full"; return false end
    self.counter=self.counter+1
    local id=tostring(time()).."."..tostring(math.floor(clock()*1000)).."."..tostring(self.counter)
    local check=digest(body)
    for i=1,total do
        local msg=VERSION.."~"..kind.."~"..id.."~"..i.."~"..total.."~"..check.."~"..body:sub((i-1)*CHUNK+1,i*CHUNK)
        if #msg>255 then return false end
        self.queue[#self.queue+1]={msg=msg,kind=kind,created=clock(),request=p.req}
    end
    return true
end
function S:sendSnapshot()
    if not self:master() then return false end
    local data=state(LL.db)
    if not validState(data) then self.problem="Master data needs repair";return false end
    local ok=self:enqueue("S",{rev=revision(LL.db),data=data,updated=LL.db.syncUpdated or time()})
    if ok then self.problem=nil end
    return ok
end
function S:beat()
    local ok,serialized=pcall(encode,state(LL.db))
    if not ok then self.problem="Master data needs repair";return false end
    return self:enqueue("H",{rev=revision(LL.db),hash=digest(serialized)})
end
function S:query(force)
    if not self:active() or not self.transport then return end
    if self:master() then if force then self.snapshotWanted=true end; return end
    for _,b in pairs(self.incoming) do if b.kind=="S" then return end end
    if self.lastQuery and clock()-self.lastQuery<8 then return end
    if self:enqueue("Q",{rev=LL.db.syncRevision or -1,force=force==true,requestHost=self.manualTrust,returnHost=self.returnWanted==true}) then self.lastQuery=clock() end
end
function S:connected()
    return self.transport and self.live~=nil and clock()-self.live<75 and
        LL.db.syncRevision~=nil and self.remoteRev==revision(LL.db) and not self.problem and not self.needsSnapshot
end
function S:ready()
    return self:master() or (self:connected() and not self.pending)
end
function LL:CanEditNow()
    return self.context and (self.context.personal or S:ready())
end
function LL:SyncStatus()
    if not self.context then return "Waiting for guild data" end
    if self.context.personal then return "Personal only" end
    if not S.transport then return "Sync unavailable (addon messaging)" end
    if S.preparedScopes[self:Scope()] then return "Handoff prepared | Type /reload to finish" end
    if S.problem then return S.problem end
    if S.sendError then return "Game chat delayed; retrying ("..S.sendError..")" end
    if S:master() then
        return (S:gm() and "Master" or "Sync host").." | Rev "..revision(self.db)..(#S.queue>0 and " | Sending" or " | Ready")
    end
    if S.pending then return "Awaiting host confirmation | Rev "..revision(self.db) end
    if S:connected() then return "Synced | Rev "..revision(self.db)..(host()~="" and " | Host: "..host() or "") end
    if S.live and clock()-S.live<75 then return "Receiving guild data..." end
    return self.db.syncRevision~=nil and ("Cached | Rev "..revision(self.db).." | Waiting for "..(host()~="" and host() or "GM")) or "Waiting for sync host"
end
function LL:SyncNow()
    S:context()
    self:RequestGuildData()
    if not S.transport then self:Print("Sync unavailable: addon messaging registration failed.");return end
    if not S:master() then S.needsSnapshot=true end
    S:query(true)
    self:RefreshUI()
end

-- Transfer authority, not just a permission. No client takes over on a
-- timeout. The departing writer stores the immutable transfer and stops
-- committing immediately; the successor must install that exact snapshot.
function S:handoff(newHost)
    if self.preparedScopes[LL:Scope()] then return false,"Type /reload to finish the prepared handoff first." end
    if not self:active() or not self.transport then return false,"Sync unavailable." end
    local returning=newHost==""
    if returning then
        -- A demoted designated host may still relinquish its copy to the GM.
        if host()=="" or not LL.db.syncGrant or not sameName(host(),LL:CharacterUnitName("player")) then
            return false,"Only the designated host can return authority."
        end
    elseif not self:gm() or not self:master() then return false,"Return authority to the GM first." end
    if #self.queue>0 or self.pending or self.snapshotWanted then return false,"Wait until the sync queue is empty." end
    if returning and (not self.lastGMQuery or clock()-self.lastGMQuery>90) then return false,"Have the GM press Sync or request Return first." end
    local target
    if not returning then
        target=self:roster(newHost)
        if not eligible(target) then return false,"Choose a guild member with Create, Players and Award permissions." end
        if not self.peerQueries[keyName(target.name)] or clock()-self.peerQueries[keyName(target.name)]>90 then
            return false,"Ask the new host to press Sync, then try again within 90 seconds."
        end
        newHost=target.name
        if not LL:ValidCharacterName(newHost) then return false,"Host name is not available." end
    end
    local data=copy(state(LL.db))
    if not validState(data) then return false,"Repair ladder data before transferring." end
    local transfer={epoch=epoch()+1,host=newHost,previousHost=host(),rev=revision(LL.db)+1,
        updated=time(),data=data}
    transfer.scope=LL:Scope()
    local encoded,body=pcall(encode,transfer)
    if not encoded or #body>MAX_BYTES then return false,"Transfer exceeds sync size limit." end
    -- WoW saves SavedVariables on reload/logout. Do not transmit the grant
    -- from this Lua session; the next session proves the relinquishment was
    -- saved normally before the successor can become the writer.
    self.preparedScopes[LL:Scope()]=true
    LL.db.syncEpoch,LL.db.syncHost,LL.db.syncGrant=transfer.epoch,newHost,false
    LL.db.syncRevision,LL.db.syncUpdated=transfer.rev,transfer.updated
    LL.db.syncTransfer=copy(transfer);LL.db.syncTransferConfirmed=nil
    self.live=nil;self.remoteRev=nil;self.needsSnapshot=true;self.problem=nil
    self.lastQuery=nil;self.returnWanted=nil
    LL:RefreshUI()
    return true,"Handoff prepared. Type /reload, then stay online until the new host is Synced."
end
function LL:SyncHostName() return host() end
function LL:CanChangeSharedSettings()
    return self.context and (self.context.personal or (S:gm() and S:master()))
end
function LL:IsSyncHost() return host()~="" and LL.db.syncGrant==true and sameName(host(),LL:CharacterUnitName("player")) end
function LL:AssignSyncHost(name)
    name=self:NormalizeCharacterName(name)
    if not name then return false,"Enter the character's full name." end
    return S:handoff(name)
end
function LL:ReturnSyncHost()
    if S.preparedScopes[self:Scope()] then return false,"Type /reload to finish the prepared handoff first." end
    if S:gm() and host()~="" then
        S.returnWanted=true;S.lastQuery=nil;S:query(true)
        return true,"Return requested. Wait for the host to transfer its current copy."
    end
    return S:handoff("")
end
function LL:TrustSyncHost(name)
    if S:gm() or S:master() or S:connected() then return false,"Use regular Sync while connected." end
    name=self:NormalizeCharacterName(name)
    local member=name and S:roster(name)
    if not member or member.index==0 or sameName(member.name,self:CharacterUnitName("player")) then
        return false,"Enter the designated host's full guild character name (not yourself)."
    end
    S.manualTrust=member.name;S.lastQuery=nil;S:query(true)
    return true,"Requested the named host's copy. Verify the host with your GM."
end

-- Changes are atomic in revision order; only the designated writer may publish
-- changes. Use compact deltas (explicit edits, history append, permission map)
-- and a full snapshot for initial sync/recovery.
local raw={}
local actions={CreateLadder="create",RemoveLadder="delete",AddPlayer="manage",ImportGuildRoster="manage",
    RemovePlayer="manage",RenamePlayer="manage",ToggleFreeze="freeze",AwardPlayer="award",
    MoveToBottom="award",RecordAward="award",SetRankPermission="permissions",StartRaid="award",EndRaid="award",RefreshRaidRoster="award",UndoAward="award",ClearLootHistory="award"}
local public={CreateLadder=true,RemoveLadder=true,AddPlayer=true,ImportGuildRoster=true,RemovePlayer=true,RenamePlayer=true,
    ToggleFreeze=true,AwardPlayer=true,StartRaid=true,EndRaid=true,RefreshRaidRoster=true,UndoAward=true}
local nesting=0
local function makePatch(op,args,result,beforeHistory)
    local p={rev=revision(LL.db),updated=LL.db.syncUpdated,op=op}
    if op=="SetRankPermission" then
        p.permissions=LL.db.permissions
    elseif op=="StartRaid" then
        p.id=result;p.session=LL.db.ladders[result];p.nextID=LL.db.nextLadderID
    elseif op=="RefreshRaidRoster" then
        p.id=args[1];p.session=LL.db.ladders[p.id]
    elseif op=="EndRaid" then
        p.id=args[1];p.masterID=result
    elseif op=="CreateLadder" then
        p.id=result;p.name=LL.db.ladders[result].name;p.nextID=LL.db.nextLadderID
    elseif op=="RemoveLadder" then
        p.id=args[1]
    elseif op=="AddPlayer" then
        p.id=args[1];p.player=LL.db.ladders[p.id].players[#LL.db.ladders[p.id].players]
    elseif op=="ImportGuildRoster" then
        p.id=args[1];p.names=result
    elseif op=="RenamePlayer" then
        p.id=args[1];p.player=args[2];p.newName=args[3]
    elseif op=="RemovePlayer" then
        p.id=args[1];p.player=type(args[2])=="string" and args[2]:match("^%s*(.-)%s*$") or args[2]
    elseif op=="ToggleFreeze" then
        p.id=args[1];p.player=type(args[2])=="string" and args[2]:match("^%s*(.-)%s*$") or args[2];p.frozen=LL:IsFrozen(p.id,p.player)
    elseif op=="MoveToBottom" then
        p.id=args[1];p.player=type(args[2])=="string" and args[2]:match("^%s*(.-)%s*$") or args[2]
    elseif op=="UndoAward" then
        p.historyIndex=args[1]
        local h=LL.db.history[p.historyIndex]
        p.undoneBy=h.undoneBy;p.undoneAt=h.undoneAt
    elseif op=="RecordAward" or op=="AwardPlayer" then
        p.id=result.ladderID
        p.player=result.charged and result.chargedPlayer or nil
    end
    if #LL.db.history>beforeHistory then
        p.history=LL.db.history[#LL.db.history];p.historyIndex=#LL.db.history
    end
    return p
end

-- Apply only explicit operations to a temporary copy. No local rank bypass,
-- script evaluation, or caller-selected database key. The GM's result is
-- authoritative; a missing prerequisite triggers full snapshot recovery.
local function applyPatch(data,p)
    local op,id,player=p.op,p.id,p.player
    if not actions[op] then return false end
    if op=="UndoAward" then
        if not integer(p.historyIndex,1,#data.history) or not LL:ValidCharacterName(p.undoneBy)
            or not integer(p.undoneAt,0,99999999999) or p.history~=nil then return false end
        return LL:UndoAwardState(data.ladders,data.history,p.historyIndex,p.rev-1,p.undoneBy,p.undoneAt)
    elseif op=="ImportGuildRoster" then
        if p.history~=nil then return false end
        return LL:AppendGuildImportState(data.ladders,id,p.names)
    elseif op=="RenamePlayer" then
        if type(id)~="string" or not LL:ValidCharacterName(player) or not LL:ValidCharacterName(p.newName) then return false end
        return LL:RenamePlayerState(data.ladders,data.history,id,player,p.newName)
    elseif op=="SetRankPermission" then
        if not validPermissions(p.permissions) then return false end
        data.permissions=p.permissions;return true
    end
    if op=="StartRaid" then
        if id~=tostring(data.nextID) or p.nextID~=data.nextID+1 or data.ladders[id]
            or not validLadder(p.session) or not p.session.raid then return false end
        data.ladders[id]=p.session;data.order[#data.order+1]=id;data.nextID=p.nextID
    elseif op=="RefreshRaidRoster" then
        local old=type(id)=="string" and data.ladders[id]
        local new=p.session
        if not old or not old.raid or not validLadder(new) or not new.raid
            or old.name~=new.name or old.raid.masterID~=new.raid.masterID or old.raid.owner~=new.raid.owner
            or old.raid.awardCount~=new.raid.awardCount or encode(old.raid.awards)~=encode(new.raid.awards)
            or new.raid.absent==nil or new.raid.guests==nil then return false end
        -- Refresh only inserts new names; existing order and manual freezes
        -- (and especially award history) must not change.
        local index=1
        for _,n in ipairs(new.players) do
            if old.players[index]==n then index=index+1 end
        end
        if index~=#old.players+1 then return false end
        for _,n in ipairs(old.players) do
            local key=n:lower()
            if not not (old.frozen and old.frozen[key])~=not not (new.frozen and new.frozen[key]) then return false end
        end
        data.ladders[id]=new
    elseif op=="EndRaid" then
        if type(id)~="string" or not data.ladders[id] or not data.ladders[id].raid
            or data.ladders[id].raid.masterID~=p.masterID then return false end
        if not LL:MergeRaidState(data.ladders,data.order,id) then return false end
    elseif op=="CreateLadder" then
        if not stringOK(p.name,60) or id~=tostring(data.nextID) or p.nextID~=data.nextID+1 or data.ladders[id] then return false end
        data.ladders[id]={name=p.name,players={}}
        data.order[#data.order+1]=id;data.nextID=p.nextID
    elseif op=="RemoveLadder" then
        if type(id)~="string" or not data.ladders[id] or data.ladders[id].permanent then return false end
        data.ladders[id]=nil
        for i,v in ipairs(data.order) do if v==id then table.remove(data.order,i);break end end
    else
        local l=type(id)=="string" and data.ladders[id]
        local position
        if player~=nil then
            if not l or not stringOK(player,80) then return false end
            for i,n in ipairs(l.players) do if n:lower()==player:lower() then position=i;break end end
        end
        if op=="AddPlayer" then
            if not l or not player or position then return false end
            l.players[#l.players+1]=player
        elseif op=="RemovePlayer" then
            if not position then return false end
            if l.frozen then l.frozen[l.players[position]:lower()]=nil end
            table.remove(l.players,position)
        elseif op=="ToggleFreeze" then
            if not position or type(p.frozen)~="boolean" then return false end
            l.frozen=l.frozen or {};l.frozen[l.players[position]:lower()]=p.frozen and true or nil
        elseif op=="MoveToBottom" or op=="AwardPlayer" or op=="RecordAward" then
            if player then
                if not position or (l.frozen and l.frozen[l.players[position]:lower()]) then return false end
                local ok,canonical=LL:RotateList(l,player)
                if not ok then return false end
                if l.raid then
                    if op=="MoveToBottom" then return false end
                    LL:TrackRaidAward(l,canonical)
                end
            elseif op~="RecordAward" and op~="AwardPlayer" then return false end
        end
    end
    if op=="RecordAward" or op=="AwardPlayer" then
        if not validHistory(p.history) or p.historyIndex~=#data.history+1 then return false end
        if op=="AwardPlayer" then
            local h=p.history
            if h.awardRevision~=p.rev or h.ladderID~=id or h.charged~=(player~=nil)
                or (player and h.chargedPlayer~=player) or h.undone~=nil then return false end
        end
        data.history[#data.history+1]=p.history
    elseif p.history~=nil then return false end
    return true
end
local function sessionTarget(op,args)
    if op=="UndoAward" then local h=LL.db.history[args[1]];return h and h.ladderID end
    if op=="RecordAward" then return type(args[1])=="table" and (args[1].ladderID or LL.db.settings.selectedLadder) end
    if op=="AwardPlayer" or op=="ToggleFreeze" or op=="EndRaid" or op=="MoveToBottom"
        or op=="AddPlayer" or op=="ImportGuildRoster" or op=="RemovePlayer" or op=="RenamePlayer" or op=="RemoveLadder" or op=="RefreshRaidRoster" then return args[1] end
end
local function mayOperate(op,args,actor,override)
    if op=="UndoAward" then return LL:CanUndoAward(args[1],actor,override) end
    local id=sessionTarget(op,args)
    local l=id and LL.db.ladders[id]
    if op=="RefreshRaidRoster" and (not l or not LL:CanRefreshRaid(id,actor)) then
        return false,"Only the raid session owner can report its live roster."
    end
    if l and l.raid and not LL:CanOperateRaid(id,actor,override) then
        return false,"Only the raid session owner or guild master can control this raid."
    end
    return true
end
local function commit(op,args,actor,remote,actorGM)
    if not LL:Can(actions[op]) then return false,"Permission denied." end
    local allowed,message=mayOperate(op,args,actor,actorGM==true or (not remote and (LL.context.personal or S:gm())))
    if not allowed then return false,message end
    local before=#LL.db.history
    -- Core methods call one another. Do not emit a second revision for nested
    -- RecordAward/MoveToBottom inside a single click.
    nesting=nesting+1
    local called,ok,result,flag
    if op=="StartRaid" then
        called,ok,result=pcall(raw[op],LL,args[1],args[2],actor,args[3])
    elseif op=="UndoAward" then
        called,ok,result=pcall(raw[op],LL,args[1],actor,time())
    else
        called,ok,result,flag=pcall(raw[op],LL,unpack(args,1,args.n or #args))
    end
    nesting=nesting-1
    if not called then LL:Print("Action failed: "..tostring(ok));return false,"Action failed." end
    if not ok then return false,result end
    if flag=="unchanged" then return true,result end
    LL.db.syncRevision=revision(LL.db)+1
    LL.db.syncUpdated=time()
    if #LL.db.history>before then
        local h=LL.db.history[#LL.db.history]
        h.actor=actor
        if op=="AwardPlayer" then h.awardRevision=revision(LL.db) end
    end
    if LL.context and not LL.context.personal then
        if op=="ClearLootHistory" then
            -- Publish a full snapshot for this GM-only reset.
            S.snapshotWanted=true
        else
            local patch=makePatch(op,args,result,before)
            if not S:enqueue("D",patch) then S.snapshotWanted=true end
        end
    end
    return true,result
end
function S:request(op,args)
    if not public[op] then return false,"This operation must be performed by the GM." end
    if not self:connected() then return false,"Wait for the sync host and current ladder data before editing." end
    if self.pending then return false,"Another change is awaiting host confirmation." end
    local id=tostring(time()).."."..tostring(math.floor(clock()*1000)).."."..tostring(self.counter+1)
    local packet={op=op,args=args,rev=revision(LL.db),req=id}
    if not self:enqueue("R",packet) then return false,"Unable to send request." end
    self.pending={id=id,when=clock(),op=op,targetID=args[1],
        timeout=op=="ImportGuildRoster" and math.min(1800,90+args[4]*3) or 90}
    return true,"Request sent to sync host; waiting for confirmation.","pending"
end
for op,action in pairs(actions) do
    local name,required=op,action
    raw[name]=LL[name]
    LL[name]=function(self,...)
        if nesting>0 then return raw[name](self,...) end
        S:context()
        if not self:Can(required) then return false,"You do not have permission for this action." end
        if name=="ClearLootHistory" then
            local allowed,message=self:CanClearLootHistory()
            if not allowed then return false,message end
        end
        if (name=="SetRankPermission" or name=="ClearLootHistory") and not self.context.personal and not S:master() then
            return false,"Return sync authority to the GM before changing permissions or clearing history."
        end
        local args={n=select("#",...),...}
        -- Resolve selected list locally; the GM may have a different tab open.
        if name=="AddPlayer" or name=="ImportGuildRoster" or name=="RemovePlayer" or name=="RenamePlayer" or name=="ToggleFreeze" or name=="MoveToBottom" then
            args[1]=args[1] or self.db.settings.selectedLadder
        end
        if name=="AddPlayer" then
            args[2]=self:NormalizeCharacterName(args[2])
            if not args[2] then return false,"Enter a valid character name (first and surname)." end
        end
        if name=="ImportGuildRoster" then
            if self.context.personal or not self:ValidGuildImportRange(args[2],args[3])
                or not integer(args[4],1,1000) or type(args[5])~="string" or #args[5]>24
                or not args[5]:match("^%d+%.%d+$") then return false,"Review a valid guild import preview first." end
            args.n=5
        end
        if name=="RenamePlayer" then
            args[2]=self:NormalizeCharacterName(args[2]);args[3]=self:NormalizeCharacterName(args[3]);args.n=3
            if not args[2] or not args[3] then return false,"Enter a valid character name." end
        end
        if name=="StartRaid" then
            -- The third caller argument remains ignored (legacy ownership).
            -- The fourth carries the detected raid leader for display only.
            local leader=args[4]
            if leader~=nil and leader~="" and not self:ResolveRaidLeader(args[2],leader) then
                return false,"Reported raid leader is not on the captured roster."
            end
            args={n=3,[1]=args[1],[2]=args[2],[3]=leader or ""}
        end
        if name=="AwardPlayer" then
            local valid,link=self:ParseLootLink(args[3])
            if not valid then return false,link end
            if args[4]~=nil and type(args[4])~="boolean" then return false,"Invalid award type." end
            args[3]=link or "";args[4]=args[4]~=false;args.n=4
        elseif name=="UndoAward" then
            args={n=1,[1]=args[1]}
        end
        if name=="RefreshRaidRoster" then
            local allowed,message=mayOperate(name,args,LL:CharacterUnitName("player"),false)
            if not allowed then return false,message end
            local preview,why=self:PreviewRaidRefresh(args[1],args[2])
            if not preview then return false,why end
            if not preview.changed then return true,"Raid roster already current." end
        end
        if self.context.personal or S:master() then
            local ok,result=commit(name,args,LL:CharacterUnitName("player"))
            if ok and name=="StartRaid" then self:TrackLocalRaid(result) end
            return ok,result
        end
        local allowed,message=mayOperate(name,args,LL:CharacterUnitName("player"),self:Can("permissions"))
        if not allowed then return false,message end
        return S:request(name,args)
    end
end

local function validRequest(p)
    if type(p.op)~="string" or not public[p.op] or type(p.args)~="table"
        or not stringOK(p.req,80) or not integer(p.rev,0,2147483646) then return false end
    local a=p.args
    local count=p.op=="CreateLadder" or p.op=="RemoveLadder" or p.op=="EndRaid" or p.op=="UndoAward"
    count=count and 1 or (p.op=="ImportGuildRoster" and 5 or (p.op=="AwardPlayer" and 4 or ((p.op=="StartRaid" or p.op=="RenamePlayer") and 3 or 2)))
    if a.n~=count then return false end
    for k in pairs(a) do if k~="n" and not integer(k,1,count) then return false end end
    if p.op=="UndoAward" then return integer(a[1],1,20000) end
    if p.op=="CreateLadder" then return stringOK(a[1],60) end
    if not stringOK(a[1],20) or not a[1]:match("^%d+$") then return false end
    if p.op=="StartRaid" then
        return LL:ValidRaidRoster(a[2]) and type(a[3])=="string"
            and (a[3]=="" or LL:ResolveRaidLeader(a[2],a[3])~=nil)
    end
    if p.op=="RefreshRaidRoster" then return LL:ValidRaidRoster(a[2]) end
    if p.op=="ImportGuildRoster" then
        return LL:ValidGuildImportRange(a[2],a[3]) and integer(a[4],1,1000)
            and type(a[5])=="string" and #a[5]<=24 and a[5]:match("^%d+%.%d+$")~=nil
    end
    if count>=2 and (not LL:ValidCharacterName(a[2])) then return false end
    if p.op=="RenamePlayer" then return LL:ValidCharacterName(a[3]) end
    if p.op=="AwardPlayer" then
        if type(a[3])~="string" or type(a[4])~="boolean" or not LL:ParseLootLink(a[3]) then return false end
    end
    return true
end
function S:handleRequest(p,sender,member)
    if not self:master() or not validRequest(p) then return end
    local key=keyName(member.name)..":"..p.req
    if self.requests[key] then return end
    self.requests[key]=clock()
    local allowed=LL:GetRankPermissions(member.index,member.rank)[actions[p.op]]==true
    local ok,msg
    if not allowed then ok,msg=false,"Your guild rank cannot perform that action."
    elseif p.rev~=revision(LL.db) then
        ok,msg=false,"Ladder changed; sync and retry the action.";self.snapshotWanted=true
    else
        local selected=LL.db.settings.selectedLadder
        local previousCan=LL.Can
        local permissions=LL:GetRankPermissions(member.index,member.rank)
        -- Only during a validated synchronous request. Restore even on error.
        LL.Can=function(_,action) return action=="permissions" and member.index==0 or permissions[action]==true end
        local called,a,b=pcall(commit,p.op,p.args,member.name,true,member.index==0)
        LL.Can=previousCan
        ok,msg=called and a,called and b or "Action failed."
        if selected and LL.db.ladders[selected] then LL.db.settings.selectedLadder=selected end
    end
    local created=ok and (p.op=="CreateLadder" or p.op=="StartRaid" or p.op=="EndRaid") and msg or nil
    if ok then
        msg=p.op=="ImportGuildRoster" and ("Added "..#msg.." guild members in random order.") or "Change committed by sync host."
    end
    self:enqueue("A",{req=p.req,target=sender,ok=ok==true,rev=revision(LL.db),created=created,message=type(msg)=="string" and msg or "Action failed."})
    LL:RefreshUI()
end
local function install(s,rev,updated,initial)
    local db=LL.db
    local first=db.ladders[db.ladderOrder[1]]
    local hasLocalData=#db.ladderOrder>1 or (#db.ladderOrder==1 and (not first or not first.permanent or #first.players>0))
        or #db.history>0 or next(db.permissions)
    if initial and db.syncRevision==nil and not db.preSyncBackup and hasLocalData then
        db.preSyncBackup=copy(state(db))
    end
    db.ladders,db.ladderOrder,db.nextLadderID,db.history,db.permissions=s.ladders,s.order,s.nextID,s.history,s.permissions
    if not db.ladders[db.settings.selectedLadder] then db.settings.selectedLadder=db.ladderOrder[1] end
    db.syncRevision,db.syncUpdated=rev,updated
    db.masterUpgradePending=nil
    LL:RefreshUI()
end
function S:handleTransfer(p,member)
    if not authority(member) or p.previousHost~=host() or p.epoch~=epoch()+1
        or not integer(p.rev,revision(LL.db)+1,2147483646) or not integer(p.updated,0,99999999999)
        or not validState(p.data) or type(p.host)~="string" then return end
    if p.host~="" then
        if member.index~=0 or not LL:ValidCharacterName(p.host)
            or not eligible(self:roster(p.host),p.data.permissions) then return end
    elseif host()=="" then return end
    if self.pending then LL:Print("Sync host changed. Check the latest ladder/history before retrying your request.") end
    self.queue={};self.pending=nil;self.incoming={};self.live=nil;self.remoteRev=nil
    self.problem=nil;self.needsSnapshot=nil;self.lastQuery=nil;self.lastBeat=nil
    self.snapshotWanted=nil;self.manualTrust=nil;self.returnWanted=nil
    LL.db.syncEpoch,LL.db.syncHost,LL.db.syncGrant=p.epoch,p.host,true
    LL.db.syncTransfer=nil;LL.db.syncTransferConfirmed=nil
    install(p.data,p.rev,p.updated,true)
    if self:master() then self.snapshotWanted=true else self:query(true) end
end
function S:bootstrapHost(p,member)
    -- A player who missed the GM's handoff can explicitly trust a named
    -- guild officer's snapshot. This never grants writer rights to the viewer.
    if self:gm() or not self.manualTrust or not sameName(member.name,self.manualTrust)
        or p.host=="" or not sameName(member.name,p.host)
        or not integer(p.epoch,epoch()+1,2147483646) or not integer(p.rev,LL.db.syncRevision and revision(LL.db)+1 or 0,2147483646)
        or not integer(p.updated,0,99999999999) or not validState(p.data) or not eligible(member,p.data.permissions) then return false end
    LL.db.syncEpoch,LL.db.syncHost,LL.db.syncGrant=p.epoch,p.host,false
    LL.db.syncTransfer=nil;LL.db.syncTransferConfirmed=nil;self.manualTrust=nil;self.pending=nil;self.live=clock();self.remoteRev=p.rev
    self.problem=nil;self.needsSnapshot=nil
    install(p.data,p.rev,p.updated,true)
    return true
end
function S:handleMaster(kind,p)
    if self:master() or not integer(p.rev,0,2147483646) then return end
    self.live=clock()
    if LL.db.syncTransfer then LL.db.syncTransferConfirmed=true end
    self.remoteRev=math.max(self.remoteRev or 0,p.rev)
    local rev=revision(LL.db)
    if kind~="A" and LL.db.syncRevision~=nil and p.rev<rev then
        -- Delayed snapshots/deltas are harmless. A lower live heartbeat,
        -- however, indicates a potentially stale/restored master.
        if kind=="H" then self.problem="Host copy is older; sync paused";self.needsSnapshot=true;LL:RefreshUI() end
        return
    end
    if kind=="H" then
        if LL.db.syncRevision~=nil and p.rev==rev then
            local ok,serialized=pcall(encode,state(LL.db))
            if not ok or p.hash~=digest(serialized) then
                self.needsSnapshot=true;self.problem="Master checksum differs; resync required"
            end
        end
        if LL.db.syncRevision==nil or p.rev~=rev or self.needsSnapshot then self:query(self.needsSnapshot==true) end
    elseif kind=="S" then
        if not validState(p.data) or not integer(p.updated,0,99999999999) then return end
        if LL.db.syncRevision~=nil and p.rev==rev and encode(state(LL.db))~=encode(p.data) then
            self.problem="Conflicting master copy; sync paused";self.needsSnapshot=true;return
        end
        self.problem=nil;self.needsSnapshot=nil
        install(p.data,p.rev,p.updated,true)
    elseif kind=="D" then
        if LL.db.syncRevision~=nil and p.rev<=rev then return end
        if LL.db.syncRevision==nil or p.rev~=rev+1 then self.needsSnapshot=true;self:query(true);return end
        if not integer(p.updated,0,99999999999) then return end
        if self.needsSnapshot then self:query(true);return end
        local data=copy(state(LL.db))
        if not applyPatch(data,p) or not validState(data) then
            self.needsSnapshot=true;self:query(true);return
        end
        self.problem=nil
        if p.op=="EndRaid" and LL.db.settings.selectedLadder==p.id then
            LL.db.settings.selectedLadder=p.masterID
        end
        install(data,p.rev,p.updated,false)
    elseif kind=="A" and self.pending and p.req==self.pending.id and sameName(p.target,LL:CharacterUnitName("player")) then
        if type(p.ok)~="boolean" or not stringOK(p.message,200) then return end
        local request=self.pending
        self.pending=nil
        if p.ok and type(p.created)=="string" and LL.db.ladders[p.created] then
            LL:SelectLadder(p.created)
            if request.op=="StartRaid" then LL:TrackLocalRaid(p.created);LL:QueueRaidRosterRefresh() end
        end
        if not p.ok and request.op=="RefreshRaidRoster" and LL.trackedRaid and LL.trackedRaid.id==request.targetID then
            LL:QueueRaidRosterRefresh()
        end
        LL:Print(p.message)
        if p.rev~=revision(LL.db) then self:query(false) end
    end
    LL:RefreshUI()
end
function S:receive(prefix,msg,channel,sender)
    -- Ignore whispers, public/raid chat, secret payloads and other addons.
    if not safe(prefix) or not safe(msg) or not safe(channel) or not safe(sender) then return end
    if prefix~=PREFIX or channel~="GUILD" or type(msg)~="string" or #msg>255 or not self:active() then return end
    self:context()
    local v,kind,id,i,total,check,part=msg:match("^([^~]+)~([HSDQRAT])~([%d%.]+)~(%d+)~(%d+)~(%d+)~(.*)$")
    i,total=tonumber(i),tonumber(total)
    if v~=VERSION or not id or #id>45 or not integer(i,1,MAX_PARTS) or not integer(total,i,MAX_PARTS) then return end
    local fromMaster=kind=="H" or kind=="S" or kind=="D" or kind=="A"
    local member=self:roster(sender)
    if not member then LL:RequestGuildData();return end
    if fromMaster and not authority(member) and not (kind=="S" and (member.index==0 or (self.manualTrust and sameName(member.name,self.manualTrust)))) then return end
    if kind=="T" and not authority(member) then return end
    if kind=="R" and not self:master() then return end
    if fromMaster and (self:master() or self.preparedScopes[LL:Scope()]) then return end
    local key=keyName(member.name)..":"..kind..":"..id
    if self.seen[key] then return end
    local b=self.incoming[key]
    if not b then
        local count=0 for _ in pairs(self.incoming) do count=count+1 end
        if count>=MAX_INCOMING then return end
        b={total=total,check=check,parts={},count=0,updated=clock(),kind=kind}
        self.incoming[key]=b
    end
    if b.total~=total or b.check~=check or #part>CHUNK then self.incoming[key]=nil;return end
    if not b.parts[i] then b.parts[i]=part;b.count=b.count+1 end
    b.updated=clock()
    if b.count~=total then return end
    self.incoming[key]=nil
    local body=table.concat(b.parts)
    if digest(body)~=check then return end
    local p=decode(body)
    if type(p)~="table" or p.scope~=LL:Scope() then return end
    self.seen[key]=clock()
    if not integer(p.epoch,0,2147483646) or type(p.host)~="string" then return end
    if kind=="T" then self:handleTransfer(p,member)
    elseif fromMaster then
        if not currentPacket(p) then
            if kind=="S" and member.index==0 and p.host=="" and p.epoch>epoch()
                and integer(p.rev,LL.db.syncRevision and revision(LL.db)+1 or 0,2147483646) and integer(p.updated,0,99999999999) and validState(p.data) then
                LL.db.syncEpoch,LL.db.syncHost,LL.db.syncGrant=p.epoch,"",false
                LL.db.syncTransfer=nil;LL.db.syncTransferConfirmed=nil;self.pending=nil;self.manualTrust=nil
                self.problem=nil;self.needsSnapshot=nil;self.live=clock();self.remoteRev=p.rev
                install(p.data,p.rev,p.updated,true)
            elseif kind=="S" then self:bootstrapHost(p,member) end
            return
        end
        if not authority(member) or (host()~="" and not eligible(member)) then return end
        self:handleMaster(kind,p)
    elseif kind=="R" then
        if currentPacket(p) then self:handleRequest(p,sender,member) end
    elseif kind=="Q" then
        self.peerQueries[keyName(member.name)]=clock()
        local t=LL.db.syncTransfer
        if t and t.epoch==epoch() and p.epoch==t.epoch-1 and p.host==t.previousHost
            and not self:master() and not self.preparedScopes[LL:Scope()] then
            self.transferWanted=true
        end
        if member.index==0 then
            self.lastGMQuery=clock()
            if p.returnHost==true and currentPacket(p) and LL:IsSyncHost() then
                self.returnRequested=true
                return
            end
        end
        if not self:master() then return end
        if p.requestHost and not sameName(p.requestHost,LL:CharacterUnitName("player")) then return end
        if p.force==true or p.rev~=revision(LL.db) or not currentPacket(p) then self.snapshotWanted=true
        elseif #self.queue==0 then self:beat() end
    end
end
function S:tick()
    self:context()
    if not self.transport or not self:active() then return end
    local now=clock()
    for k,b in pairs(self.incoming) do if now-b.updated>45 then self.incoming[k]=nil end end
    for k,t in pairs(self.seen) do if now-t>300 then self.seen[k]=nil end end
    for k,t in pairs(self.requests) do if now-t>300 then self.requests[k]=nil end end
    if self.pending and now-self.pending.when>(self.pending.timeout or 90) then
        local id=self.pending.id
        if self.pending.op=="RefreshRaidRoster" and LL.trackedRaid and LL.trackedRaid.id==self.pending.targetID then
            LL:QueueRaidRosterRefresh()
        end
        self.pending=nil;self.needsSnapshot=true;self.problem="Unconfirmed change; resync required"
        for i=#self.queue,1,-1 do if self.queue[i].request==id then table.remove(self.queue,i) end end
        LL:Print("No sync host confirmation. Sync before retrying; the request may have committed.")
        self:query(true);LL:RefreshUI()
    end
    if #self.queue==0 then
        if not self:master() then self.snapshotWanted=nil end
        if self.returnRequested and not self.snapshotWanted then
            self.returnRequested=nil
            local ok,message=self:handoff("")
            LL:Print(message)
        end
        if self.transferWanted and LL.db.syncTransfer and not self.preparedScopes[LL:Scope()] then
            self.transferWanted=nil
            self:enqueue("T",copy(LL.db.syncTransfer))
        end
        if #self.queue==0 and self:master() then
            if self.snapshotWanted then
                self.snapshotWanted=nil
                self:sendSnapshot()
            elseif not self.lastBeat or now-self.lastBeat>=15 then
                self:beat();self.lastBeat=now
            end
        elseif (not self:connected() or self.returnWanted) and (not self.lastQuery or now-self.lastQuery>=25) then
            self:query(self.needsSnapshot==true);LL:RefreshUI()
        end
    end
    if #self.queue==0 or self.lastSend and now-self.lastSend<1.05 then return end
    local item=self.queue[1]
    if not self:master() and (item.kind=="D" or item.kind=="S" or item.kind=="A" or item.kind=="H") then table.remove(self.queue,1);return end
    if not self:master() and item.kind~="T" and now-item.created>85 then table.remove(self.queue,1);return end
    self.lastSend=now
    local ok,result=pcall(self.send,PREFIX,item.msg,"GUILD")
    if ok and (result==nil or result==0 or result==true) then
        local hadError=self.sendError
        self.sendError=nil;table.remove(self.queue,1)
        if #self.queue==0 or hadError then LL:RefreshUI() end
    else
        local err=type(result)=="number" and tostring(result) or "unavailable"
        if self.sendError~=err then self.sendError=err;LL:RefreshUI() end
        -- Client throttles / combat lockdown can delay messaging. Don't send
        -- repeatedly at full speed and never claim acknowledgement.
        self.lastSend=now+3
        if now-item.created>1800 then
            self.queue={};self.snapshotWanted=self:master()
            LL:Print("Sync transport timed out; retry when communication is available.")
        end
    end
end
function LL:InitializeSync()
    if S.initialized then return end
    S.initialized=true
    local register=C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    S.send=C_ChatInfo and (C_ChatInfo.SendAddonMessageLogged or C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if register and S.send then
        local ok,result=pcall(register,PREFIX)
        -- Modern enum registration returns 0 (success), old clients boolean.
        S.transport=ok and (result==true or result==0 or result==nil)
        if not S.transport and C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered then
            S.transport=C_ChatInfo.IsAddonMessagePrefixRegistered(PREFIX)
        end
    end
    local f=CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_ADDON")
    pcall(f.RegisterEvent,f,"CHAT_MSG_ADDON_LOGGED")
    f:SetScript("OnEvent",function(_,_,...) S:receive(...) end)
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed>=0.25 then elapsed=0;S:tick();LL:TickRaidRoster() end
    end)
    S:context()
end
