-- Standalone multi-client simulation (Lua 5.4). Each client has isolated
-- SavedVariables and WoW globals; the bus delivers real protocol chunks.
local now=1
local bus,clients,roster={}, {}, {
    {"Master","GM",0}, {"Leader","Raid Leaders",1},
    {"Marshal","Loot Marshals",4}, {"Member","Members",9}, {"Other","Members",9},
}
local function clone(t)
    if type(t)~="table" then return t end
    local r={} for k,v in pairs(t) do r[k]=clone(v) end return r
end
local function client(name,initial)
    local e=setmetatable({}, {__index=_G})
    e._G=e; e.SlashCmdList={};e.LootLadderDB=initial or {}
    function e.CreateFrame()
        return {RegisterEvent=function() end,UnregisterEvent=function() end,SetScript=function() end}
    end
    local function row()
        for _,r in ipairs(roster) do if r[1]==name then return r end end
    end
    function e.GetGuildInfo() local r=row();return "Latch Key Kids",r[2],r[3] end
    function e.IsInGuild() return true end
    function e.IsLoggedIn() return true end
    function e.IsGuildLeader() return row()[3]==0 end
    function e.UnitName() return name end
    function e.GetRealmName() return "" end
    function e.UnitFactionGroup() return "Horde" end
    function e.GetNumGuildMembers() return #roster end
    function e.GetGuildRosterInfo(i)
        local r=roster[i];if r then return r[1],r[2],r[3],r[4],nil,nil,nil,nil,r[9] end
    end
    function e.GetTime() return now end
    function e.time() return 1700000000+math.floor(now) end
    function e.GuildControlGetNumRanks() return 10 end
    function e.GuildControlGetRankName(i)
        return ({"GM","Raid Leaders","Raid Marshals","Lootmaster","Loot Marshals","Officers","Class Mentors","Honored Members","Veterans","Members"})[i]
    end
    e.C_GuildInfo={GuildRoster=function() end}
    e.C_ChatInfo={
        RegisterAddonMessagePrefix=function(prefix) assert(#prefix<=16);return 0 end,
        SendAddonMessageLogged=function(prefix,msg,channel)
            assert(#msg<=255 and channel=="GUILD" and not msg:find("[%c|]"))
            if e.blocked then return 11 end
            bus[#bus+1]={prefix,msg,channel,name}
            return 0
        end,
    }
    e.print=function(msg) e.lastPrint=msg end
    local ll={}
    for _,path in ipairs({"Access.lua","Core.lua","Raid.lua","Sync.lua"}) do
        assert(loadfile("LootLadder/"..path,"t",e))("LootLadder",ll)
    end
    ll.RefreshUI=function() end
    ll.loggedIn=true
    ll:InitializeDB();ll:RefreshGuildContext();ll:InitializeSync()
    local c={e=e,ll=ll,name=name,online=true}
    clients[#clients+1]=c
    return c
end
local function deliver()
    local incoming=bus;bus={}
    for _,msg in ipairs(incoming) do
        for _,c in ipairs(clients) do
            if c.online and not (c.dropDelta and msg[2]:match("^9~D~")) then c.ll.sync:receive(table.unpack(msg)) end
        end
    end
end
local function advance(seconds)
    for _=1,seconds do
        now=now+1
        for _,c in ipairs(clients) do if c.online then c.ll.sync:tick() end end
        deliver()
    end
end
local function waitFor(f,limit)
    for _=1,limit or 300 do if f() then return end;advance(1) end
    error("Timed out waiting for replicated state")
end
local function connected(c) return c.ll.sync:connected() end
local function same(a,b) return a.ll:CurrentRevision()==b.ll:CurrentRevision()
    and table.concat(a.ll:GetLadder("1").players,",")==table.concat(b.ll:GetLadder("1").players,",") end

local gm=client("Master")
assert(gm.ll:CompletePermissionsSetup(gm.ll:Scope()))
assert(gm.ll:CreateLadder("Main Ladder T1"))
for _,p in ipairs({"A","B","C","D","E"}) do assert(gm.ll:AddPlayer("1",p)) end
assert(gm.ll:ToggleFreeze("1","C"))
-- Make initial snapshot several chunks to test assembly and state integrity.
for i=1,42 do assert(gm.ll:AddPlayer("1","Raider"..i)) end
local l=client("Leader")
local m=client("Marshal")
local v=client("Member")
assert(not v.ll:CreateLadder("No"))
assert(not l.ll:AwardPlayer("1","A"),"No authority connection yet")
waitFor(function() return connected(l) and connected(m) and connected(v) end,1600)
assert(same(gm,l) and same(gm,m) and same(gm,v))
assert(v.ll:IsFrozen("1","C") and not v.ll:Can("award"))
assert(not v.ll:AwardPlayer("1","A"))
-- Officer sends a request (not a local mutation).
local rev=gm.ll:CurrentRevision()
local order=table.concat(l.ll:GetLadder("1").players,",")
local ok,msg,pending=l.ll:AwardPlayer("1","A")
assert(ok and pending=="pending" and l.ll.sync.pending)
assert(table.concat(l.ll:GetLadder("1").players,",")==order)
waitFor(function() return not l.ll.sync.pending and connected(l) and connected(v) end,500)
assert(gm.ll:CurrentRevision()==rev+1 and #gm.ll.db.history==1)
assert(gm.ll.db.history[1].actor=="Leader")
assert(gm.ll:GetLadder("1").players[47]=="A")
assert(gm.ll:GetLadder("1").players[3]=="C" and same(gm,l) and same(gm,v))
-- Two raid teams submit the same base revision. Exactly one is committed.
rev=gm.ll:CurrentRevision()
waitFor(function() return connected(m) and connected(l) end)
assert(l.ll:AwardPlayer("1","B"))
assert(m.ll:AwardPlayer("1","D"))
waitFor(function() return not l.ll.sync.pending and not m.ll.sync.pending and connected(l) and connected(m) end,500)
assert(gm.ll:CurrentRevision()==rev+1 and #gm.ll.db.history==2)
assert(same(gm,m) and same(gm,l))
-- Non-admin spoofed master message is rejected even with captured valid data.
assert(gm.ll:ToggleFreeze("1","E"))
local queued=clone(gm.ll.sync.queue)
local prev=v.ll:CurrentRevision()
for _,q in ipairs(queued) do v.ll.sync:receive("LootLadder061",q.msg,"GUILD","Member") end
assert(v.ll:CurrentRevision()==prev)
waitFor(function() return connected(v) and same(gm,v) and connected(m) end,500)
assert(v.ll:IsFrozen("1","E"))
-- GM settings propagate, and the GM rechecks permissions independently of
-- the sender's cached UI/rank. The marshal is revoked before their request.
assert(gm.ll:SetRankPermission(gm.ll:Scope(),4,"Loot Marshals","award",false))
rev=gm.ll:CurrentRevision()
assert(m.ll:AwardPlayer("1","D"))
waitFor(function() return not m.ll.sync.pending and connected(m) end,500)
assert(gm.ll:CurrentRevision()==rev and not m.ll:Can("award"))
assert(not m.ll:AwardPlayer("1","D"))
-- Create & remove through synced API; other clients preserve selected tab.
waitFor(function() return connected(l) end)
assert(l.ll:CreateLadder("Alt Ladder T1"))
waitFor(function() return not l.ll.sync.pending and connected(v) and v.ll:GetLadder("2") end,500)
assert(not l.ll:RemoveLadder("2"))
assert(gm.ll:RemoveLadder("2"))
waitFor(function() return connected(v) and not v.ll:GetLadder("2") end,500)
assert(v.ll:GetLadder("1") and #v.ll.db.history==2)
-- Offline client misses a change; reconnect requests an atomic snapshot.
v.online=false
assert(gm.ll:AddPlayer("1","Newbie"))
advance(30)
assert(not same(gm,v))
v.online=true
v.ll:SyncNow()
waitFor(function() return connected(v) and same(gm,v) end,600)
-- Lose a committed delta while still connected, then receive the next one.
-- Revision gap forces a snapshot; the receiver never applies the latter on
-- top of a stale ladder.
v.dropDelta=true
assert(gm.ll:AddPlayer("1","Dropped"))
advance(12)
assert(not same(gm,v))
v.dropDelta=false
assert(gm.ll:AddPlayer("1","Next"))
waitFor(function() return connected(v) and same(gm,v) end,600)
-- Replayed, arbitrarily reordered old master chunks must not roll back data.
assert(gm.ll.sync:sendSnapshot())
local oldSnapshot=clone(gm.ll.sync.queue)
advance(60)
assert(gm.ll:AddPlayer("1","Latest"))
waitFor(function() return connected(v) and same(gm,v) end,600)
local latest=v.ll:CurrentRevision()
for i=#oldSnapshot,1,-1 do
    v.ll.sync:receive("LootLadder061",oldSnapshot[i].msg,"GUILD","Master")
end
assert(v.ll:CurrentRevision()==latest and same(gm,v))
-- No peer takeover or offline officer mutation.
gm.online=false
advance(100)
assert(not connected(l))
local before=l.ll:CurrentRevision()
assert(not l.ll:AwardPlayer("1","A"))
assert(l.ll:CurrentRevision()==before)
gm.online=true
waitFor(function() return connected(l) end,500)
-- Newly installed client with old private data preserves it before adopting
-- the master (no silent merging).
local cached=client("Other")
cached.ll.db.ladderOrder={"0","99"};cached.ll.db.ladders["99"]={name="Private",players={"Old"}}
cached.ll.db.nextLadderID=100
waitFor(function() return connected(cached) and same(gm,cached) end,500)
assert(cached.ll.db.preSyncBackup.ladders["99"].name=="Private")
-- Transport lockdown must not optimistically change remote state, retry later.
l.e.blocked=true
rev=gm.ll:CurrentRevision()
assert(l.ll:AddPlayer("1","Delayed"))
advance(10)
assert(gm.ll:CurrentRevision()==rev and l.ll.sync.pending)
l.e.blocked=false
waitFor(function() return not l.ll.sync.pending and connected(l) end,500)
assert(gm.ll:CurrentRevision()==rev+1 and same(gm,l))
-- Stale/demoted sender denied by current GM roster despite cached edit rights.
roster[2][2],roster[2][3]="Members",9
-- The sender detects demotion live on every entry point.
assert(not l.ll:AddPlayer("1","Denied"))
print("PASS: five-client guild sync, chunking, freeze/history, two-team conflict, spoof rejection, revoked rank, permissions, deletion, offline catchup, missed delta recovery, replay protection, GM offline safety, backup, transport retry.")

-- Two independent raid sessions of the same master, operated from officers'
-- own distinct raid rosters. The GM need not be in either raid.
roster[2][2],roster[2][3]="Raid Leaders",1
l.ll:RefreshGuildContext()
assert(gm.ll:SetRankPermission(gm.ll:Scope(),4,"Loot Marshals","award",true))
local ok,master=gm.ll:CreateLadder("Master Raid T1")
assert(ok)
for _,name in ipairs({"A","B","C","D","E","F","G","H"}) do assert(gm.ll:AddPlayer(master,name)) end
assert(gm.ll:ToggleFreeze(master,"C"))
waitFor(function() return connected(l) and connected(m) and connected(v) and v.ll:GetLadder(master) and v.ll:CurrentRevision()==gm.ll:CurrentRevision() end,800)
local function ready(c)
    return connected(c) and not c.ll.sync.pending and c.ll:CurrentRevision()==gm.ll:CurrentRevision()
end
local function allReady() return ready(l) and ready(m) and ready(v) end
local function order(c,id) return table.concat(c.ll:GetLadder(id).players,",") end
local function equalOrder(id,expected)
    for _,c in ipairs({gm,l,m,v}) do assert(order(c,id)==expected,c.name.." wrong order for "..id..": "..order(c,id)) end
end
local firstID=tostring(gm.ll.db.nextLadderID)
local ok,_,pending=l.ll:StartRaid(master,{"D","B","Pug","C","F"},"ForgedOwner")
assert(ok and pending=="pending")
waitFor(allReady,600)
assert(gm.ll:GetLadder(firstID).raid.owner=="Leader","Owner must come from verified guild sender")
assert(l.ll.db.settings.selectedLadder==firstID)
equalOrder(firstID,"B,C,D,F")
equalOrder(master,"A,B,C,D,E,F,G,H")
assert(not v.ll:StartRaid(master,{"A"}))
assert(not m.ll:AwardPlayer(firstID,"D"),"Wrong session owner")
assert(not m.ll:EndRaid(firstID))
local frozenRev=gm.ll:CurrentRevision()
local accepted=l.ll:AwardPlayer(firstID,"C")
if accepted then waitFor(allReady,600) end
assert(gm.ll:CurrentRevision()==frozenRev,"Frozen award must not commit")
-- GM rejects overlap, no side effects even when submitted by a valid marshal.
local rev=gm.ll:CurrentRevision()
assert(m.ll:StartRaid(master,{"D","A"}))
waitFor(allReady,600)
assert(gm.ll:CurrentRevision()==rev)
local secondID=tostring(gm.ll.db.nextLadderID)
assert(m.ll:StartRaid(master,{"H","G","A"}))
waitFor(allReady,600)
equalOrder(secondID,"A,G,H")
assert(not gm.ll:RemoveLadder(master))
assert(l.ll:AwardPlayer(firstID,"D"))
waitFor(allReady,600)
equalOrder(firstID,"B,C,F,D")
assert(m.ll:AwardPlayer(secondID,"G"))
waitFor(allReady,600)
equalOrder(secondID,"A,H,G")
assert(l.ll:AwardPlayer(firstID,"B"))
waitFor(allReady,600)
equalOrder(firstID,"F,C,D,B")
equalOrder(master,"A,B,C,D,E,F,G,H")
-- Miss updates, request full snapshot while two sessions are still open.
v.online=false
assert(gm.ll:ToggleFreeze(firstID,"F"))
waitFor(function() return ready(l) and ready(m) end,600)
v.online=true
v.ll:SyncNow()
waitFor(allReady,600)
assert(v.ll:IsFrozen(firstID,"F"))
assert(v.ll:GetLadder(firstID).raid.awardCount==2)
local historyCount=#gm.ll.db.history
assert(l.ll:EndRaid(firstID))
waitFor(allReady,600)
equalOrder(master,"A,E,C,F,G,H,D,B")
assert(not v.ll:GetLadder(firstID) and not l.ll:GetLadder(firstID))
assert(#gm.ll.db.history==historyCount)
assert(m.ll:EndRaid(secondID))
waitFor(allReady,600)
equalOrder(master,"A,E,C,F,H,D,B,G")
assert(not l.ll:GetLadder(secondID))
assert(not gm.ll:IsFrozen(master,"F") and gm.ll:IsFrozen(master,"C"))
assert(#v.ll.db.history==historyCount)
assert(gm.ll:ActiveRaidCount(master)==0)
print("PASS: synchronized raid creation, sender ownership, disjoint raid teams, deferred awards, overlap and owner rejection, snapshot of active raids, atomic master merge and preserved history.")

-- The fresh built-in is present on all clients, accepts ordinary awards and
-- supports raid sessions just like additional named ladders.
assert(gm.ll.db.ladderOrder[1]=="0" and v.ll.db.ladderOrder[1]=="0")
assert(gm.ll:GetLadder("0").permanent and v.ll:GetLadder("0").permanent)
assert(gm.ll:AddPlayer("0","A"))
assert(gm.ll:AddPlayer("0","B"))
assert(gm.ll:AddPlayer("0","C"))
assert(gm.ll:SetRankPermission(gm.ll:Scope(),1,"Raid Leaders","delete",true))
waitFor(allReady,600)
local rev=gm.ll:CurrentRevision()
assert(not gm.ll:RemoveLadder("0"))
-- Even a remote officer with Delete permission cannot remove the built-in.
assert(l.ll:RemoveLadder("0"))
waitFor(allReady,600)
assert(gm.ll:CurrentRevision()==rev and gm.ll:GetLadder("0").permanent)
local sessionID=tostring(gm.ll.db.nextLadderID)
assert(l.ll:StartRaid("0",{"A","C"}))
waitFor(allReady,600)
assert(l.ll:AwardPlayer(sessionID,"A"))
waitFor(allReady,600)
equalOrder("0","A,B,C")
assert(l.ll:EndRaid(sessionID))
waitFor(allReady,600)
equalOrder("0","B,C,A")
assert(not gm.ll:RemoveLadder("0"))
-- Upgrade an actual saved scope from 0.5.0: a manually named Master Ladder
-- is adopted in place, including active sessions, history and numeric IDs.
for _,c in ipairs(clients) do c.online=false end
local scope="guild:realm-hidden:horde:latch key kids"
local old={scopes={[scope]={
    settings={selectedLadder="8",pugMode=false,permissionsSetupComplete=true},
    ladders={["1"]={name="Alt Ladder T1",players={"Alt"}},
        ["7"]={name="master ladder",players={"A","B","C"}},
        ["8"]={name="Raid #8",players={"C","A"},frozen={},raid={masterID="7",owner="Leader",awards={"A"},awardCount=1}}},
    ladderOrder={"1","7","8"},nextLadderID=9,history={{recipient="A",charged=true,chargedPlayer="A",raidSessionID="8",masterLadderID="7"}},
    permissions={},syncRevision=20,syncUpdated=1700000000}}}
local oldMember=client("Member",clone(old))
assert(oldMember.ll:CurrentRevision()==20 and oldMember.ll.db.masterUpgradePending)
assert(oldMember.ll.db.ladderOrder[1]=="7" and oldMember.ll:GetLadder("7").permanent)
local newGM=client("Master",clone(old))
assert(newGM.ll:CurrentRevision()==21 and newGM.ll.db.ladderOrder[1]=="7")
assert(not newGM.ll:GetLadder("0") and newGM.ll:GetLadder("8").raid.masterID=="7")
assert(newGM.ll.db.history[1].masterLadderID=="7")
newGM.ll:RefreshGuildContext()
assert(newGM.ll:CurrentRevision()==21,"Migration must only increment once")
waitFor(function() return connected(oldMember) and oldMember.ll:CurrentRevision()==21 end,600)
assert(not oldMember.ll.db.masterUpgradePending)
assert(oldMember.ll:GetLadder("7").name=="Master Ladder")
assert(newGM.ll:EndRaid("8"))
waitFor(function() return connected(oldMember) and oldMember.ll:CurrentRevision()==newGM.ll:CurrentRevision() end,600)
assert(order(oldMember,"7")=="B,C,A" and not oldMember.ll:GetLadder("8"))
assert(newGM.ll:GetLadder("1").players[1]=="Alt")
assert(not newGM.ll:RemoveLadder("7"))
print("PASS: protected built-in synchronized, authorized delete rejected, raid merge into ID 0, old named master adopted without rekeying, active raid and history retained.")

-- Test genuine Forever surname APIs and full-name addon senders.
for _,c in ipairs(clients) do c.online=false end
roster={{"Master Stone","GM",0},{"Leader Moon","Raid Leaders",1},{"Viewer Lake","Members",9}}
local g=client("Master Stone")
local o=client("Leader Moon")
local w=client("Viewer Lake")
for _,c in ipairs({g,o,w}) do
    c.e.UnitName=function() return c.name:match("^(%S+) (.+)$") end
end
assert(g.ll:CompletePermissionsSetup(g.ll:Scope()))
for _,name in ipairs({"Dawn Stone","Kite Leaf","Leader Moon","Other Lake"}) do
    assert(g.ll:AddPlayer("0",name))
end
local function newReady()
    return connected(o) and connected(w) and not o.ll.sync.pending
        and o.ll:CurrentRevision()==g.ll:CurrentRevision() and w.ll:CurrentRevision()==g.ll:CurrentRevision()
end
waitFor(newReady,600)
assert(o.ll:AddPlayer("0","Frost Moon"))
waitFor(newReady,600)
assert(order(w,"0")=="Dawn Stone,Kite Leaf,Leader Moon,Other Lake,Frost Moon")
local fullRaid=tostring(g.ll.db.nextLadderID)
assert(o.ll:StartRaid("0",{"Leader Moon","Frost Moon","Kite Leaf","Dawn Stone"}))
waitFor(newReady,600)
assert(g.ll:GetLadder(fullRaid).raid.owner=="Leader Moon")
assert(order(w,fullRaid)=="Dawn Stone,Kite Leaf,Leader Moon,Frost Moon")
assert(o.ll:CanOperateRaid(fullRaid))
assert(o.ll:AwardPlayer(fullRaid,"Dawn Stone"))
waitFor(newReady,600)
assert(o.ll:EndRaid(fullRaid))
waitFor(newReady,600)
assert(order(w,"0")=="Kite Leaf,Leader Moon,Other Lake,Frost Moon,Dawn Stone")
print("PASS: full names through guild sync, remote add, owner authorization, award, merge and acknowledgement.")

-- Dynamic remote officer's refresh is committed by the GM, including absent
-- and guest fields, but the GM cannot report an unrelated raid for the owner.
local ok,newMaster=g.ll:CreateLadder("Dynamic session")
assert(ok)
for _,n in ipairs({"A","B","C","D","E","F"}) do assert(g.ll:AddPlayer(newMaster,n)) end
waitFor(newReady,600)
local dynamicID=tostring(g.ll.db.nextLadderID)
assert(o.ll:StartRaid(newMaster,{"B","C","D","Viewer Lake","Outside Guest"}))
waitFor(newReady,600)
assert(order(w,dynamicID)=="B,C,D")
local guests=w.ll:GetLadder(dynamicID).raid.guests
assert(guests[1].name=="Outside Guest" and guests[1].status=="pug")
assert(guests[2].name=="Viewer Lake" and guests[2].status=="unranked")
assert(not g.ll:RefreshRaidRoster(dynamicID,{"A","B"}))
assert(not w.ll:RefreshRaidRoster(dynamicID,{"A","B"}))
assert(o.ll:AwardPlayer(dynamicID,"B"))
waitFor(newReady,600)
assert(o.ll:ToggleFreeze(dynamicID,"C"))
waitFor(newReady,600)
-- Owner's GROUP_ROSTER_UPDATE schedules the same authoritative request.
local actual={"D","A","Outside Guest"}
function o.e.IsInRaid() return true end
function o.e.GetRaidRosterInfo(i) return actual[i] end
function o.e.GetNumGroupMembers() return #actual end
o.ll:QueueRaidRosterRefresh()
advance(3)
o.ll:TickRaidRoster()
assert(o.ll.sync.pending and o.ll.sync.pending.op=="RefreshRaidRoster")
waitFor(newReady,600)
assert(order(w,dynamicID)=="A,C,D,B")
assert(w.ll:IsRaidAbsent(dynamicID,"B") and w.ll:IsRaidAbsent(dynamicID,"C"))
assert(w.ll:IsFrozen(dynamicID,"B") and w.ll:IsFrozen(dynamicID,"C"))
assert(o.ll:AwardPlayer(dynamicID,"A"))
waitFor(newReady,600)
assert(order(g,dynamicID)=="D,C,A,B" and order(w,dynamicID)=="D,C,A,B")
-- GM rejects attempted charge of an absent player; no revision changes.
local prior=g.ll:CurrentRevision()
assert(o.ll:AwardPlayer(dynamicID,"B"))
waitFor(newReady,600)
assert(g.ll:CurrentRevision()==prior)
actual={"A","B","C","D","E"}
o.ll:QueueRaidRosterRefresh()
advance(3);o.ll:TickRaidRoster()
waitFor(newReady,600)
assert(order(w,dynamicID)=="D,C,E,A,B")
assert(not w.ll:IsFrozen(dynamicID,"B") and w.ll:IsFrozen(dynamicID,"C"))
assert(#w.ll:GetLadder(dynamicID).raid.guests==0)
-- Reloaded viewer receives a full snapshot containing current attendance.
w.online=false
local late=client("Viewer Lake")
waitFor(function() return connected(late) and late.ll:CurrentRevision()==g.ll:CurrentRevision() end,600)
assert(order(late,dynamicID)=="D,C,E,A,B" and late.ll:IsFrozen(dynamicID,"C"))
w=late
assert(o.ll:EndRaid(dynamicID))
waitFor(newReady,600)
assert(order(w,newMaster)=="C,D,E,F,B,A")
assert(not w.ll:GetLadder(dynamicID))
print("PASS: synchronized attendance, guests, late arrivals, remote owner-only refresh, absent award rejection, snapshot and merge.")

-- The new item/audit schema must survive real wire encoding (including links)
-- and a remote undo must restore the same positions and history on every client.
roster[#roster+1]={"Other Officer","Raid Leaders",1}
local other=client("Other Officer")
waitFor(function() return connected(other) and other.ll:CurrentRevision()==g.ll:CurrentRevision() end,800)
local ok,audit=g.ll:CreateLadder("Audit sync")
assert(ok)
for _,n in ipairs({"A","B","C","D","E"}) do assert(g.ll:AddPlayer(audit,n)) end
assert(g.ll:ToggleFreeze(audit,"C"))
waitFor(function() return newReady() and connected(other) and other.ll:CurrentRevision()==g.ll:CurrentRevision() end,800)
local item="|cffa335ee|Hitem:19019:0:0:0|h[Test Sword]|h|r"
local recipe="|cff0070dd|Hitem:12345:0:0|h[Test Recipe]|h|r"
assert(o.ll:AwardPlayer(audit,"A",item,true))
waitFor(function() return newReady() and connected(other) and other.ll:CurrentRevision()==g.ll:CurrentRevision() end,800)
assert(order(w,audit)=="B,D,C,E,A")
local index=#g.ll.db.history
local h=w.ll.db.history[index]
assert(h.itemLink==item and h.itemID==19019 and h.actor=="Leader Moon")
assert(h.positionBefore==1 and h.positionAfter==5 and h.awardRevision==g.ll:CurrentRevision())
assert(not w.ll:UndoAward(index))
assert(not other.ll:UndoAward(index),"Non-awarding officer must not undo")
assert(o.ll:UndoAward(index))
waitFor(newReady,800)
assert(order(w,audit)=="A,B,C,D,E" and order(g,audit)=="A,B,C,D,E")
assert(w.ll.db.history[index].undone and w.ll.db.history[index].undoneBy=="Leader Moon")
assert(not o.ll:UndoAward(index))
assert(o.ll:AwardPlayer(audit,"B",recipe,false))
waitFor(newReady,800)
assert(order(w,audit)=="A,B,C,D,E")
local noCharge=#g.ll.db.history
assert(w.ll.db.history[noCharge].itemLink==recipe and w.ll.db.history[noCharge].charged==false)
assert(g.ll:UndoAward(noCharge),"GM can undo officer award")
waitFor(newReady,800)
assert(w.ll.db.history[noCharge].undone and w.ll.db.history[noCharge].undoneBy=="Master Stone")
assert(order(w,audit)=="A,B,C,D,E")
-- A synchronized raid undo must also reverse last-win state, not just order.
local raidUndo=tostring(g.ll.db.nextLadderID)
assert(o.ll:StartRaid(audit,{"A","B","D","E"}))
waitFor(newReady,800)
assert(o.ll:AwardPlayer(raidUndo,"B",item,true));waitFor(newReady,800)
assert(o.ll:AwardPlayer(raidUndo,"D",item,true));waitFor(newReady,800)
local prior=order(w,raidUndo)
assert(o.ll:AwardPlayer(raidUndo,"B",item,true));waitFor(newReady,800)
assert(o.ll:UndoAward(#o.ll.db.history));waitFor(newReady,800)
assert(order(w,raidUndo)==prior and w.ll:GetLadder(raidUndo).raid.awardCount==2)
assert(table.concat(w.ll:GetLadder(raidUndo).raid.awards,",")=="B,D")
assert(o.ll:EndRaid(raidUndo));waitFor(newReady,800)
assert(order(w,audit)=="A,E,C,B,D")
-- Fresh snapshot includes undone audit entries and live master order.
w.online=false
local auditViewer=client("Viewer Lake")
waitFor(function() return connected(auditViewer) and auditViewer.ll:CurrentRevision()==g.ll:CurrentRevision() end,1200)
assert(auditViewer.ll.db.history[index].undone and auditViewer.ll.db.history[noCharge].undone)
assert(order(auditViewer,audit)=="A,E,C,B,D")
print("PASS: item-linked guild requests, non-charge delta, remote and GM undo, unauthorized rejection, repeated raid winner rollback, fresh audit snapshot.")

-- A clear is GM-only and uses the existing full snapshot format, including
-- for offline clients who reconnect and for the previous protocol build.
local function clearReady(c) return connected(c) and c.ll:CurrentRevision()==g.ll:CurrentRevision() end
waitFor(function() return clearReady(o) and clearReady(other) and clearReady(auditViewer) end,1000)
assert(not o.ll:ClearLootHistory() and not auditViewer.ll:ClearLootHistory())
local count=#g.ll.db.history
assert(count>0)
local ok,open=g.ll:StartRaid(audit,{"A","B"})
assert(ok)
assert(not g.ll:ClearLootHistory() and #g.ll.db.history==count)
assert(g.ll:EndRaid(open))
waitFor(function() return clearReady(o) and clearReady(other) and clearReady(auditViewer) end,1000)
other.online=false
local orderBefore=order(g,audit)
local rev=g.ll:CurrentRevision()
assert(g.ll:ClearLootHistory())
assert(#g.ll.db.history==0 and g.ll:CurrentRevision()==rev+1)
assert(g.ll.sync.snapshotWanted)
waitFor(function() return clearReady(o) and clearReady(auditViewer) end,1800)
assert(#o.ll.db.history==0 and #auditViewer.ll.db.history==0)
assert(order(o,audit)==orderBefore and order(auditViewer,audit)==orderBefore)
assert(auditViewer.ll:IsFrozen(audit,"C"))
other.online=true
waitFor(function() return clearReady(other) end,1800)
assert(#other.ll.db.history==0 and order(other,audit)==orderBefore)
assert(o.ll:AwardPlayer(audit,"A",item,false))
waitFor(function() return clearReady(o) and clearReady(auditViewer) and not o.ll.sync.pending and #g.ll.db.history==1 end,1200)
assert(#auditViewer.ll.db.history==1 and auditViewer.ll.db.history[1].itemID==19019)
assert(order(auditViewer,audit)==orderBefore)
print("PASS: GM-only clear snapshot, active-raid refusal, offline catchup, preserved ladder state, new awards after reset.")

-- Different requesting officers may each be in a raid led by somebody else.
-- The GM must use the supplied public leader name for display, but never
-- grant ownership to that name or read the GM's unrelated group.
local function namedReady(c)
    return clearReady(c) and not c.ll.sync.pending
end
local function setGroup(c,group,leader)
    c.e.IsInRaid=function() return true end
    c.e.GetNumGroupMembers=function() return #group end
    c.e.GetRaidRosterInfo=function(i)
        local n=group[i]
        if n then return n,n==leader and 2 or 0 end
    end
end
setGroup(g,{"Wrong GM Leader"},"Wrong GM Leader")
setGroup(o,{"A","Raid Captain","B"},"Raid Captain")
setGroup(other,{"D","Second Lead","E"},"Second Lead")
local r1,_,lead1=o.ll:CaptureRaidRoster()
assert(lead1=="Raid Captain")
local first=tostring(g.ll.db.nextLadderID)
assert(o.ll:StartRaid(audit,r1,nil,lead1))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1000)
assert(g.ll:GetLadder(first).name=="Raid Captain's Raid" and g.ll:GetLadder(first).raid.owner=="Leader Moon")
local r2,_,lead2=other.ll:CaptureRaidRoster()
assert(lead2=="Second Lead")
local second=tostring(g.ll.db.nextLadderID)
assert(other.ll:StartRaid(audit,r2,nil,lead2))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1000)
for _,c in ipairs({g,o,other,auditViewer}) do
    assert(c.ll:GetLadder(first).name=="Raid Captain's Raid")
    assert(c.ll:GetLadder(second).name=="Second Lead's Raid")
    assert(c.ll:GetLadder(first).raid.owner=="Leader Moon")
    assert(c.ll:GetLadder(second).raid.owner=="Other Officer")
end
assert(not o.ll:EndRaid(second))
assert(not other.ll:EndRaid(first))
assert(o.ll:EndRaid(first))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1000)
assert(other.ll:EndRaid(second))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1000)
print("PASS: distinct raid-leader tabs replicated across two independent officer sessions; verified owner permissions preserved.")

-- Correct a name through a remote officer; update every matching master and
-- historical recipient while preserving the slot and freeze, and reject a
-- duplicate across another list before touching any data.
local ok,renames=g.ll:CreateLadder("Rename copies")
assert(ok and g.ll:AddPlayer(renames,"C") and g.ll:ToggleFreeze(renames,"C"))
assert(g.ll:AddPlayer(renames,"Taken"))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1200)
local oldOrder=order(g,audit)
local oldRev=g.ll:CurrentRevision()
assert(o.ll:RenamePlayer(audit,"C","Taken"))
waitFor(function() return namedReady(o) and namedReady(other) end,1200)
assert(g.ll:CurrentRevision()==oldRev and order(g,audit)==oldOrder)
assert(o.ll:RenamePlayer(audit,"C","Correct Name"))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1200)
assert(order(g,audit)==oldOrder:gsub("C","Correct Name"))
assert(order(g,renames)=="Correct Name,Taken" and g.ll:IsFrozen(renames,"Correct Name"))
assert(auditViewer.ll:IsFrozen(audit,"Correct Name"))
assert(not auditViewer.ll:RenamePlayer(audit,"Correct Name","No"))
assert(o.ll:RenamePlayer(audit,"A","A Corrected"))
waitFor(function() return namedReady(o) and namedReady(other) and namedReady(auditViewer) end,1200)
assert(g.ll.db.history[1].recipient=="A Corrected" and auditViewer.ll.db.history[1].recipient=="A Corrected")
print("PASS: replicated cross-ladder name editing, collisions, preserved freeze/priority, history, rank checks.")

-- Explicit transfer to one officer. A non-authorized member cannot be the
-- host, and the GM relinquishes before the delegate starts writing.
assert(not g.ll:AssignSyncHost("Viewer Lake"))
assert(not other.ll:AssignSyncHost("Leader Moon"))
advance(10);o.ll:SyncNow()
waitFor(function() return namedReady(o) and #g.ll.sync.queue==0 and not g.ll.sync.snapshotWanted and
    g.ll.sync.peerQueries["leader moon"] and now-g.ll.sync.peerQueries["leader moon"]<90 end,1200)
local afterRename=g.ll:CurrentRevision()
local ok,why=g.ll:AssignSyncHost("Leader Moon")
assert(ok,why)
assert(not g.ll.sync:master() and not o.ll.sync:master())
assert(not g.ll:AddPlayer(audit,"Unsafe"))
-- A client which has not received the transfer can still queue a request to
-- the old writer, but it cannot locally commit it.
local beforeTransfer=order(o,audit)
o.ll:AddPlayer(audit,"Not yet");assert(order(o,audit)==beforeTransfer)
advance(30);assert(not o.ll.sync:master())
-- Simulate normal /reload saving the relinquished authority before T.
g.online=false;g=client("Master Stone",clone(g.e.LootLadderDB))
waitFor(function() return o.ll.sync:master() and connected(g) and connected(other) and connected(auditViewer) end,1500)
assert(g.ll:CurrentRevision()==afterRename+1 and o.ll:CurrentRevision()==afterRename+1)
assert(g.ll:SyncHostName()=="Leader Moon" and o.ll:IsSyncHost())
assert(not g.ll:SetRankPermission(g.ll:Scope(),1,"Raid Leaders","award",false))
g.online=false
-- A remote officer imports from the guild roster through the delegated
-- writer, with GM offline. The request contains a range/count/fingerprint;
-- the writer independently recomputes candidates, checks, and shuffles.
for _,r in ipairs(roster) do r[4]=r[1]=="Leader Moon" and 60 or 20 end
roster[#roster+1]={"Roster A","Members",9,45}
roster[#roster+1]={"Roster B","Members",9,55}
roster[#roster+1]={"Roster C","Members",9,60}
roster[#roster+1]={"Roster Low","Members",9,44}
roster[#roster+1]={"Roster High","Members",9,61}
local ok,guildImport=o.ll:CreateLadder("Guild Import Sync")
assert(ok and o.ll:AddPlayer(guildImport,"Leader Moon") and o.ll:ToggleFreeze(guildImport,"Leader Moon"))
waitFor(function() return connected(other) and connected(auditViewer) and
    other.ll:CurrentRevision()==o.ll:CurrentRevision() and auditViewer.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
local preview=assert(other.ll:PreviewGuildImport(guildImport,45,60))
assert(preview.count==3 and preview.already==1)
assert(not auditViewer.ll:PreviewGuildImport(guildImport,45,60))
local importRev=o.ll:CurrentRevision()
assert(other.ll:ImportGuildRoster(guildImport,45,60,preview.count,preview.fingerprint))
-- Level changes between requester preview and authoritative validation.
roster[#roster-2][4]=43
waitFor(function() return not other.ll.sync.pending and connected(other) end,1200)
assert(o.ll:CurrentRevision()==importRev and order(o,guildImport)=="Leader Moon")
roster[#roster-2][4]=60
preview=assert(other.ll:PreviewGuildImport(guildImport,45,60))
assert(preview.count==3)
o.e.math=setmetatable({random=function(n) assert(n>=2);return 1 end},{__index=math})
other.e.math=setmetatable({random=function() error("Replica must not shuffle") end},{__index=math})
assert(other.ll:ImportGuildRoster(guildImport,45,60,preview.count,preview.fingerprint))
waitFor(function() return not other.ll.sync.pending and connected(other) and connected(auditViewer)
    and other.ll:CurrentRevision()==o.ll:CurrentRevision() and auditViewer.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
assert(o.ll:CurrentRevision()==importRev+1)
assert(order(o,guildImport)=="Leader Moon,Roster B,Roster C,Roster A")
assert(order(other,guildImport)==order(o,guildImport) and order(auditViewer,guildImport)==order(o,guildImport))
assert(auditViewer.ll:IsFrozen(guildImport,"Leader Moon"))
assert(assert(other.ll:PreviewGuildImport(guildImport,45,60)).count==0)
assert(not other.ll:ImportGuildRoster(guildImport,45,60,0,"0.0"))
assert(not auditViewer.ll:ImportGuildRoster(guildImport,45,60,3,preview.fingerprint))
print("PASS: offline-GM bulk guild import through delegated writer, changed roster refusal, writer-only random order, single revision, exact replica append and read-only protection.")
-- Delegate's local awards are committed; remote requests are serialized.
assert(o.ll:AddPlayer(audit,"Host Added"))
waitFor(function() return connected(other) and other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
local hostRevision=o.ll:CurrentRevision()
assert(other.ll:AwardPlayer(audit,"E",item,true))
assert(o.ll:AwardPlayer(audit,"D",item,true)) -- stale remote request rejected
waitFor(function() return not other.ll.sync.pending and connected(other) and
    other.ll:CurrentRevision()==o.ll:CurrentRevision() and connected(auditViewer) end,1200)
assert(o.ll:CurrentRevision()==hostRevision+1)
assert(not auditViewer.ll:AwardPlayer(audit,"E"))
local ok,hostRaid=o.ll:StartRaid(audit,{"A Corrected","B"})
assert(ok)
waitFor(function() return connected(other) and other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
local officerRaid=tostring(o.ll.db.nextLadderID)
assert(other.ll:StartRaid(audit,{"D","E"}))
waitFor(function() return not other.ll.sync.pending and connected(other) and
    other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
assert(o.ll:GetLadder(officerRaid).raid.owner=="Other Officer")
assert(not o.ll:AwardPlayer(officerRaid,"D"))
assert(other.ll:AwardPlayer(officerRaid,"D",item,true))
waitFor(function() return not other.ll.sync.pending and connected(other) and
    other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
assert(o.ll:AwardPlayer(hostRaid,"B",item,true))
waitFor(function() return connected(other) and other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
assert(other.ll:EndRaid(officerRaid))
waitFor(function() return not other.ll.sync.pending and connected(other) and
    other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
assert(o.ll:EndRaid(hostRaid))
waitFor(function() return connected(other) and other.ll:CurrentRevision()==o.ll:CurrentRevision() end,1200)
-- A fresh member who missed the verified transfer must explicitly identify
-- the designated host; no automatic trust of any officer's snapshot.
roster[#roster+1]={"Fresh Member","Members",9}
local fresh=client("Fresh Member")
advance(60)
assert(not connected(fresh) and not fresh.ll.sync:master())
assert(not fresh.ll:TrustSyncHost("Fresh Member"))
assert(fresh.ll:TrustSyncHost("Leader Moon"))
waitFor(function() return connected(fresh) and fresh.ll:CurrentRevision()==o.ll:CurrentRevision() end,1500)
assert(not fresh.ll.sync:master() and not fresh.ll.db.syncGrant)
assert(order(fresh,audit)==order(o,audit))
-- Missed/unauthenticated host packets or GM-offline timeouts cannot promote.
o.online=false;advance(100)
assert(not other.ll:AwardPlayer(audit,"E") and not other.ll.sync:master())
o.online=true
waitFor(function() return connected(other) and connected(fresh) end,1200)
-- GM comes back as a viewer/requester, catching up before return.
g.online=true
waitFor(function() return connected(g) and g.ll:CurrentRevision()==o.ll:CurrentRevision() end,1500)
assert(not g.ll.sync:master())
assert(g.ll:ReturnSyncHost())
waitFor(function() return o.ll.sync.preparedScopes[o.ll:Scope()]==true end,1500)
assert(not g.ll.sync:master() and not o.ll.sync:master())
o.online=false;o=client("Leader Moon",clone(o.e.LootLadderDB))
waitFor(function() return g.ll.sync:master() and not o.ll.sync:master() and
    connected(o) and connected(other) and connected(fresh) end,1500)
assert(g.ll:SyncHostName()=="" and o.ll:SyncHostName()=="")
assert(order(g,audit)==order(o,audit) and order(g,audit)==order(fresh,audit))
assert(order(g,guildImport)==order(o,guildImport) and order(fresh,guildImport)==order(g,guildImport))
assert(g.ll:AwardPlayer(audit,"E",item,true))
waitFor(function() return connected(o) and connected(fresh) and o.ll:CurrentRevision()==g.ll:CurrentRevision() end,1200)
print("PASS: explicit GM handoff, single host, offline GM awards and stale-request rejection, fresh member trust, no timeout takeover, GM catch-up and return.")
