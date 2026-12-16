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
    function e.GetGuildRosterInfo(i) return table.unpack(roster[i]) end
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
    for _,path in ipairs({"Access.lua","Core.lua","Sync.lua"}) do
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
            if c.online and not (c.dropDelta and msg[2]:match("^1~D~")) then c.ll.sync:receive(table.unpack(msg)) end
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
for _,q in ipairs(queued) do v.ll.sync:receive("LootLadder04",q.msg,"GUILD","Member") end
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
    v.ll.sync:receive("LootLadder04",oldSnapshot[i].msg,"GUILD","Master")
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
cached.ll.db.ladderOrder={"99"};cached.ll.db.ladders["99"]={name="Private",players={"Old"}}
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
