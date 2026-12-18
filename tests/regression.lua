-- Standalone regression suite: mock WoW API; run from repo root with lua.
local guild, rank, rankIndex = "Latch Key Kids","GM",0
local guilded = true
local realm = "" -- Forever live hotfix returns an empty realm name
local rosterReady = false
local guildLeader = true
local rosterRequests = 0
local clock = 1
local ranks = {"GM","Raid Leaders","Raid Marshals","Lootmaster","Loot Marshals","Officers","Class Mentors","Honored Members","Veterans","Members"}
local frames, popup = {},nil
local methods = {}
local function noop() end
function methods:SetText(v) self.value=v end
function methods:GetText() return self.value or "" end
function methods:SetScript(event,callback) self.scripts[event]=callback end
function methods:SetEnabled(v) self.enabled=v end
function methods:Enable() self.enabled=true end
function methods:Disable() self.enabled=false end
function methods:SetTexture(v) self.texture=v;return v~=999999 end
function methods:SetColorTexture(...) self.tint={...} end
function methods:SetVertexColor(...) self.vertex={...} end
function methods:SetAlpha(v) self.alpha=v end
function methods:SetBackdropBorderColor(...) self.border={...} end
function methods:GetBackdropBorderColor() return 1,1,1,1 end
function methods:SetValue(v)
    self.sliderValue=v
    if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,v) end
end
function methods:SetChecked(v) self.checked=v end
function methods:GetChecked() return self.checked end
function methods:Show() self.shown=true end
function methods:Hide()
    self.shown=false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:IsShown() return self.shown end
function methods:GetFontString() return self.font end
function methods:SetFocus() self.focused=true end
function methods:ClearFocus() self.focused=false end
function methods:HasFocus() return self.focused end
function methods:CreateFontString() return CreateFrame("FontString") end
function methods:CreateTexture(_,layer,_,sublevel)
    local texture=CreateFrame("Texture",nil,self);texture.layer=layer;texture.sublevel=sublevel;return texture
end
function methods:SetPoint(...) self.point={...} end
function methods:SetWidth(v) self.width=v end
function methods:SetTextColor(...) self.color={...} end
function CreateFrame(kind,name,parent,template)
    local o=setmetatable({kind=kind,name=name,parent=parent,scripts={},shown=true,enabled=true},
        {__index=function(t,k) return methods[k] or noop end})
    -- Explicit nil GetFontString result in tests, no mock font layout.
    if kind=="Button" then o.font=false end
    frames[#frames+1]=o
    if name then _G[name]=o end
    return o
end
UIParent=CreateFrame("Frame")
SlashCmdList={}
StaticPopupDialogs={}
local linkHooks={}
function hooksecurefunc(name,fn) linkHooks[name]=fn end
function ChatEdit_InsertLink() end
function HandleModifiedItemClick() end
function IsModifiedClick(key) return key=="CHATLINK" end
function StaticPopup_Show(key,one,two,data) popup={key=key,data=data,one=one,two=two} end
function IsLoggedIn() return true end
function IsInGuild() return guilded end
function GetGuildInfo() return guild,rank,rankIndex end
function GetRealmName() return realm end
function IsGuildLeader() return guildLeader end
function GetTime() return clock end
C_GuildInfo={GuildRoster=function() rosterRequests=rosterRequests+1 end}
function UnitFactionGroup() return "Horde" end
function UnitName() return "Lyteblight" end
function GuildControlGetNumRanks() return rosterReady and #ranks or 0 end
function GuildControlGetRankName(i) return ranks[i] end
function time() return 12345 end
local LL={}
assert(loadfile("LootLadder/Access.lua"))("LootLadder",LL)
assert(loadfile("LootLadder/Core.lua"))("LootLadder",LL)
assert(loadfile("LootLadder/Raid.lua"))("LootLadder",LL)
assert(loadfile("LootLadder/Sync.lua"))("LootLadder",LL)
assert(loadfile("LootLadder/Theme.lua"))("LootLadder",LL)
assert(loadfile("LootLadder/UI.lua"))("LootLadder",LL)
LootLadderDB={settings={selectedLadder="1",launcher={shown=true,point="CENTER",x=10,y=20}},
    ladders={["1"]={name="Main Ladder T1",players={"A","B","C","D","E"},frozen={c=true}}},
    ladderOrder={"1"},nextLadderID=2,history={{recipient="OldWinner"}}}
LL.loggedIn=true
LL:InitializeDB()
-- Start with missing data: the window must not grant access to anyone yet.
guild,rank,rankIndex=nil,nil,nil
LL:RefreshGuildContext()
LL:InitializeUI()
LL:InitializeSync()
local firstScope
local function seq(id,expected)
    assert(table.concat(LL:GetLadder(id).players,",")==expected, "Unexpected ladder order")
end
local function identity(g,r,i)
    guild,rank,rankIndex=g,r,i
    LL:RefreshGuildContext()
    LL:RefreshUI()
end
local function findButton(label)
    for _,f in ipairs(frames) do
        if f.kind=="Button" and f.value==label and f.shown then return f end
    end
end
local function click(label)
    local b=assert(findButton(label),"Missing button: "..label)
    assert(b.enabled,"Disabled button: "..label)
    b.scripts.OnClick(b)
end
local function accept()
    local p=assert(popup)
    popup=nil
    StaticPopupDialogs[p.key].OnAccept({},p.data)
end
-- First opening before guild data has arrived; retry without reloading.
LL:ToggleUI()
assert(not LL:Can("permissions") and not LootLadderPermissionsFrame:IsShown())
assert(findButton("Refresh Guild Data") and rosterRequests==1)
assert(not LL:CreateLadder("Denied"))
guild,rank,rankIndex="Latch Key Kids","GM",0
clock=7
-- Test the automatic retry, then the manual button while data is absent.
local main = assert(LootLadderMainFrame)
guild,rank,rankIndex=nil,nil,nil
main.scripts.OnUpdate(main,2)
assert(rosterRequests==2 and not LootLadderPermissionsFrame:IsShown())
guild,rank,rankIndex="Latch Key Kids","GM",0
clock=13
click("Refresh Guild Data")
assert(rosterRequests==3)
firstScope=LL:Scope()
assert(firstScope=="guild:realm-hidden:horde:latch key kids")
assert(LL:Can("permissions") and LL:Can("delete"))
assert(LootLadderPermissionsFrame:IsShown())
assert(not findButton("Save & Continue").enabled)
assert(not LL:CompletePermissionsSetup(firstScope))
rosterReady=true
LL:RetryGuildData()
assert(findButton("Save & Continue").enabled)
-- Closing before completing setup should offer it again on the next opening.
LL:ToggleUI()
LL:ToggleUI()
assert(LootLadderPermissionsFrame:IsShown())
click("Save & Continue")
assert(LL.db.settings.permissionsSetupComplete and not LootLadderPermissionsFrame:IsShown())
LL:ToggleUI()
LL:ToggleUI()
assert(not LootLadderPermissionsFrame:IsShown())
-- GM proof fallback: missing rank metadata still permits setup only for a
-- verified guild master; do not use a rank name to infer rank index.
rank,rankIndex=nil,nil
LL:RefreshGuildContext()
assert(LL:Can("permissions") and LL.context.index==0)
guildLeader=false
LL:RefreshGuildContext()
assert(not LL:Can("permissions"))
guildLeader=true
identity("Latch Key Kids","GM",0)
assert(LL:IsFrozen("1","C"))
seq("1","A,B,C,D,E")
click("Award Loot")
assert(LootLadderAwardFrame:IsShown())
click("Record Award")
seq("1","B,D,C,E,A")
assert(LL.db.history[2].positionBefore==1 and LL.db.history[2].positionAfter==5)
assert(LootLadderDB.ladders["1"].players[1]=="A","Legacy backup mutated")
assert(not LL:AwardPlayer("1","C"))
assert(LL:ToggleFreeze("1","E"))
assert(LL:AwardPlayer("1","B"))
seq("1","D,A,C,E,B")
-- Freeze the final slot; winner lands in the lowest free slot.
assert(LL:ToggleFreeze("1","B"))
assert(LL:AwardPlayer("1","D"))
seq("1","A,D,C,E,B")
local ok,second=LL:CreateLadder("Alt Ladder T1")
assert(ok and LL:AddPlayer(second,"Alt"))
assert(LL:SelectLadder(second))
LL:RefreshUI()
click("Remove Ladder")
assert(LL:GetLadder(second))
accept()
assert(not LL:GetLadder(second) and LL.db.settings.selectedLadder=="1")
assert(#LL.db.history==4)
-- Rank permissions and UI: default member is read only.
identity("Latch Key Kids","Members",9)
assert(not LL:Can("create") and not LL:Can("award") and not LL:Can("delete"))
assert(not LL:CreateLadder("Denied"))
assert(not LL:AddPlayer("1","Denied"))
assert(not LL:RemovePlayer("1","A"))
assert(not LL:AwardPlayer("1","A"))
assert(not LL:MoveToBottom("1","A"))
assert(not LL:ToggleFreeze("1","C"))
assert(not LL:RemoveLadder("1"))
assert(not LL:SetPugMode(true))
SlashCmdList.LOOTLADDER("new Denied")
SlashCmdList.LOOTLADDER("add Denied")
SlashCmdList.LOOTLADDER("pug on")
assert(#LL.db.ladderOrder==2 and #LL:GetLadder("1").players==5 and not LL.db.settings.pugMode)
assert(not findButton("+ New Ladder") and not findButton("Award Loot") and not findButton("Remove Ladder"))
-- Default roles and GM-only edit controls.
identity("Latch Key Kids","Raid Leaders",1)
assert(LL:Can("create") and LL:Can("manage") and LL:Can("award") and not LL:Can("delete"))
identity("Latch Key Kids","Lootmaster",3)
assert(LL:Can("create") and not LL:Can("permissions"))
identity("Latch Key Kids","Raid Marshals",2)
assert(LL:Can("award") and LL:Can("freeze") and not LL:Can("manage"))
identity("Latch Key Kids","Loot Marshals",4)
assert(LL:Can("award") and not LL:Can("create"))
identity("Latch Key Kids","GM",0)
click("Settings")
assert(LootLadderPermissionsFrame:IsShown())
assert(LL:SetRankPermission(firstScope,9,"Members","freeze",true))
assert(not LL:SetRankPermission(firstScope,0,"GM","delete",false))
assert(not LL:SetRankPermission(firstScope,9,"WRONG","award",true))
identity("Latch Key Kids","Members",9)
assert(LL:Can("freeze") and not LL:Can("award"))
assert(not LootLadderPermissionsFrame:IsShown())
assert(not LL:SetRankPermission(firstScope,9,"Members","award",true))
-- Revocation between popup click and confirmation must deny mutation.
identity("Latch Key Kids","GM",0)
LL:RefreshUI()
click("Remove Ladder")
rank,rankIndex="Members",9
accept()
assert(LL:GetLadder("1"))
-- Guild switch: a pending prior-scope popup cannot affect the new guild.
identity("Latch Key Kids","GM",0)
click("Remove Ladder")
identity("Another Guild","GM",0)
assert(#LL.db.ladderOrder==1 and LootLadderPermissionsFrame:IsShown())
local ok,other=LL:CreateLadder("Other")
assert(ok and other=="1")
accept()
assert(LL:GetLadder(other))
identity("Another Guild","Officer",1)
assert(not LL:Can("award") and not LootLadderPermissionsFrame:IsShown())
identity("Latch Key Kids","GM",0)
assert(LL:Scope()==firstScope and LL:GetLadder("1").name=="Main Ladder T1")
assert(LL:IsFrozen("1","C"))
-- Missing guild info fails closed instead of holding stale rank.
guild,rank,rankIndex=nil,nil,nil
LL:RefreshGuildContext()
LL:RefreshUI()
assert(not LL:Can("create") and #LL.db.ladderOrder==0)
guilded=false
LL:RefreshGuildContext()
assert(LL:Can("create") and not LL:Can("permissions"))
assert(#LL.db.ladderOrder==1 and LL:GetLadder("0").permanent)
assert(LL:CreateLadder("Personal"))
guilded=true
identity("Latch Key Kids","GM",0)
assert(#LL.db.ladderOrder==2 and #LootLadderDB.ladderOrder==1)
print("PASS: hidden realm, delayed guild/rank data, GM setup, rank fallback, migration, freeze rotation, awards, deletion, rank access, slash guards, permission overrides, stale popup, scope isolation.")


-- Actual UI start/merge buttons with a sparse raid roster and unknown PUG.
local raidroster={[1]="D",[4]="B",[9]="F",[20]="C",[40]="Guest"}
function IsInRaid() return true end
function GetRaidRosterInfo(i) return raidroster[i] end
function GetNumGroupMembers() return 5 end
local ok,master=LL:CreateLadder("Master raid test")
assert(ok)
for _,name in ipairs({"A","B","C","D","E","F","G","H"}) do assert(LL:AddPlayer(master,name)) end
assert(LL:ToggleFreeze(master,"C"))
LL:RefreshUI()
click("Start Raid")
assert(popup.key=="LOOTLADDER_START_RAID")
raidroster[40]="ChangedGuest"
accept()
assert(LL:ActiveRaidCount(master)==0,"Roster change must cancel start")
raidroster[40]="Guest"
click("Start Raid")
accept()
local session=LL.db.settings.selectedLadder
assert(LL:GetLadder(session).raid.masterID==master)
seq(master,"A,B,C,D,E,F,G,H")
seq(session,"B,C,D,F")
assert(not LL:AwardPlayer(master,"A"))
assert(not LL:RemoveLadder(master))
assert(not LL:AddPlayer(master,"New"))
assert(not LL:AddPlayer(session,"Guest"))
assert(not LL:RemoveLadder(session))
assert(not LL:ToggleFreeze(session,"C"))
assert(not LL:AwardPlayer(session,"C"))
assert(LL:IsFrozen(session,"C"))
assert(LL:AwardPlayer(session,"B"))
assert(LL:AwardPlayer(session,"D"))
assert(LL:AwardPlayer(session,"B"))
seq(session,"F,C,D,B")
seq(master,"A,B,C,D,E,F,G,H")
assert(LL:GetLadder(session).raid.awardCount==3)
assert(table.concat(LL:GetLadder(session).raid.awards,",")=="D,B")
assert(LL.db.history[#LL.db.history].masterLadderID==master)
assert(LL.db.history[#LL.db.history].raidSessionID==session)
assert(LL:ToggleFreeze(session,"F"))
local historyCount=#LL.db.history
assert(not LL:StartRaid(master,{"D","G"}),"Overlapping session must fail")
local ok,other=LL:StartRaid(master,{"H","G","A"})
assert(ok)
seq(other,"A,G,H")
assert(LL:AwardPlayer(other,"G"))
LL:SelectLadder(session)
LL:RefreshUI()
click("End Raid / Merge")
assert(popup.key=="LOOTLADDER_END_RAID")
accept()
seq(master,"A,E,C,F,G,H,D,B")
assert(not LL:GetLadder(session) and LL.db.settings.selectedLadder==master)
assert(#LL.db.history==historyCount+1,"Merge must not double-record awards")
assert(not LL:EndRaid(session),"Already merged")
assert(LL:IsFrozen(master,"C") and not LL:IsFrozen(master,"F"))
assert(not LL:AddPlayer(master,"Blocked"),"Other session still active")
assert(LL:EndRaid(other))
seq(master,"A,E,C,F,H,D,B,G")
assert(LL:ActiveRaidCount(master)==0)
local ok,empty=LL:StartRaid(master,{"A","Guest"})
assert(ok and LL:EndRaid(empty))
seq(master,"A,E,C,F,H,D,B,G")
assert(LL:AddPlayer(master,"New"))
-- Qualified vs unqualified names, ambiguity and unmatched roster.
local ok,names=LL:CreateLadder("Name match test")
assert(ok)
for _,name in ipairs({"Alpha-Realm","Beta","Alpha-Other"}) do assert(LL:AddPlayer(names,name)) end
local result=assert(LL:ProjectRaid(names,{"Beta-Realm","Alpha","Alpha-Other"}))
assert(table.concat(result.players,",")=="Beta,Alpha-Other")
assert(result.unlisted==1)
assert(not LL:ProjectRaid(names,{"Unlisted"}))
assert(not LL:ProjectRaid(names,{"Beta","beta"}))
print("PASS: start/merge UI, roster change, master order, repeated wins, frozen slots, separate raid sessions, overlap rejection, locks, no duplicate history, realm-safe matching.")

-- The built-in tab is always first, is selectable and editable, but cannot
-- be removed even by a GM. Existing custom ladders remain separate.
assert(LL.db.ladderOrder[1]=="0")
assert(LL:GetLadder("0").permanent and LL:GetLadder("0").name=="Master Ladder")
assert(LL:SelectLadder("0"))
LL:RefreshUI()
assert(not findButton("Remove Ladder").enabled)
local rev=LL:CurrentRevision()
assert(not LL:RemoveLadder("0"))
assert(LL:CurrentRevision()==rev)
assert(not LL:CreateLadder("Master Ladder"))
assert(LL:AddPlayer("0","PermanentRaider"))
assert(LL:AwardPlayer("0","PermanentRaider"))
assert(LL:RemovePlayer("0","PermanentRaider"))
LL:RefreshGuildContext()
assert(LL.db.ladderOrder[1]=="0" and not LL:RemoveLadder("0"))
print("PASS: built-in first tab and selection, GM deletion blocked, duplicate name rejected, normal player operations retained.")

-- Forever small raids: empty slots may report nil, "", Unknown, numbers,
-- or duplicate names. Count is only advisory, and actual unit names recover
-- missing roster entries. All sizes from one to forty use the same path.
local reported,occupied,primary,secret = 0,{}, {}, {}
local nativeUnitName=UnitName
function UnitExists(unit) return occupied[unit]~=nil end
function UnitName(unit)
    if unit=="player" then return occupied.raid1 or "A" end
    return occupied[unit] or "Unknown"
end
function GetRaidRosterInfo(i) return primary[i] end
function GetNumGroupMembers() return reported end
function issecretvalue(v) return v==secret end
for n=1,40 do
    primary,occupied={},{}
    reported=n
    for i=1,40 do
        if i<=n then
            occupied["raid"..i]="Raider"..i
            if i%2==1 then primary[i]="Raider"..i.."-" end
        elseif i%3==0 then primary[i]="Unknown"
        elseif i%3==1 then primary[i]=0
        else primary[i]="" end
    end
    local found,warning=LL:CaptureRaidRoster()
    assert(found and #found==n and not warning,"Failed raid size "..n)
    assert(LL:ValidRaidRoster(found))
end
-- Four-member sparse roster; mismatch previously rejected the entire raid.
primary={[1]="A-",[3]="Unknown",[7]="C",[28]="D",[35]="a",[39]=0}
occupied={raid1="A",raid3="B",raid7="C",raid28="D"}
reported=40
local captured,warning=LL:CaptureRaidRoster()
assert(#captured==4 and warning and table.concat(captured,",")=="A,B,C,D")
reported=0
captured,warning=LL:CaptureRaidRoster()
assert(#captured==4 and warning)
-- Nonsecret known names remain available; secret roster identity itself is
-- not recovered through fallback. Confirming a partial capture is explicit.
primary[3]=secret
reported=4
captured,warning=LL:CaptureRaidRoster()
assert(#captured==3 and warning and not table.concat(captured,","):find("B",1,true))
primary[3]="Unknown"
-- Actual Start Raid popup works with only four people despite stale count.
reported=40
assert(LL:SelectLadder("0"))
for _,name in ipairs({"A","B","C","D","E"}) do assert(LL:AddPlayer("0",name)) end
LL:RefreshUI()
click("Start Raid")
assert(popup and popup.key=="LOOTLADDER_START_RAID")
assert(#popup.data.roster==4)
accept()
local four=LL.db.settings.selectedLadder
assert(four~="0" and LL:GetLadder(four).raid.masterID=="0")
seq(four,"A,B,C,D")
assert(LL:EndRaid(four))
seq("0","A,B,C,D,E")
-- A one-member raid can still be captured when the only roster API entry
-- is not ready; IsInRaid and the count verify the player's participation.
primary,occupied={},{}
reported=1
captured=assert(LL:CaptureRaidRoster())
assert(#captured==1 and captured[1]=="A")
-- Not in a raid and zero usable names still fail safely.
function IsInRaid() return false end
assert(not LL:CaptureRaidRoster())
function IsInRaid() return true end
reported=4
assert(not LL:CaptureRaidRoster())
UnitName=nativeUnitName
issecretvalue=nil
print("PASS: roster sizes 1-40, sparse 4-member raid with stale counts, placeholder/duplicate filtering, fallback, secret restrictions, real start/merge UI.")

-- Forever character identities consist of first name and surname. A legacy
-- compact or hyphenated master entry is reusable without losing its place.
local ok,fullMaster=LL:CreateLadder("Forever full names")
assert(ok)
for _,name in ipairs({"Dawn Stone","Brambleleaf","Lyte-Blight","Frost Moon","Frost"}) do
    assert(LL:AddPlayer(fullMaster,name))
end
assert(not LL:AddPlayer(fullMaster,"Bad|Name"))
assert(not LL:AddPlayer(fullMaster,"Bad\tName"))
assert(not LL:AddPlayer(fullMaster,"Dawn Stone"))
primary={[1]="Lyte Blight-Realm",[2]="Bramble",[3]="Dawn Stone",[4]=nil}
occupied={raid1="Lyte Blight",raid2="Bramble Leaf",raid3="Dawn Stone",raid4="Frost Moon"}
reported=4
function UnitName(unit)
    local value=unit=="player" and "Lyte Blight" or occupied[unit]
    if not value then return "Unknown" end
    return value:match("^(%S+) (.+)$")
end
captured,warning=LL:CaptureRaidRoster()
assert(captured and #captured==4 and not warning)
assert(table.concat(captured,",")=="Lyte Blight-Realm,Bramble Leaf,Dawn Stone,Frost Moon")
local projected=assert(LL:ProjectRaid(fullMaster,captured))
assert(table.concat(projected.players,",")=="Dawn Stone,Brambleleaf,Lyte-Blight,Frost Moon")
assert(projected.unlisted==0)
local ok,fullSession=LL:StartRaid(fullMaster,captured)
assert(ok and LL:GetLadder(fullSession).raid.owner=="Lyte Blight")
assert(LL:AwardPlayer(fullSession,"Dawn Stone"))
assert(LL:EndRaid(fullSession))
seq(fullMaster,"Brambleleaf,Lyte-Blight,Frost Moon,Frost,Dawn Stone")
assert(not LL:ProjectRaid(fullMaster,{"Frost Rock"}),"A different surname cannot inherit first-name priority")
local ok,ambiguousMaster=LL:CreateLadder("Ambiguous formatting")
assert(ok)
assert(LL:AddPlayer(ambiguousMaster,"Frostmoon"))
assert(LL:AddPlayer(ambiguousMaster,"Frost Moon"))
assert(LL:AddPlayer(ambiguousMaster,"Dawn Stone"))
projected=assert(LL:ProjectRaid(ambiguousMaster,{"Frost Moon","Dawn Stone","Frostm Oon"}))
assert(table.concat(projected.players,",")=="Frost Moon,Dawn Stone")
assert(projected.unlisted==1)
UnitName=nativeUnitName
print("PASS: Forever first/surname capture, full names, legacy formatting, ambiguous names and four-of-four master projection.")

-- Dynamic attendance: event-driven refresh keeps departed slots frozen,
-- never conflates absence and manual freeze, and inserts late arrivals.
local ok,dynamic=LL:CreateLadder("Roster refresh test")
assert(ok)
for _,name in ipairs({"A","B","C","D","E","F"}) do assert(LL:AddPlayer(dynamic,name)) end
assert(LL:ToggleFreeze(dynamic,"E")) -- master-frozen newcomer
function GetNumGuildMembers() return 4 end
local guildNames={"A","B","C","Guildfriend"}
function GetGuildRosterInfo(i) return guildNames[i],"Members",9 end
primary={[1]="B",[2]="C",[3]="D",[4]="Guildfriend",[5]="Puggy"}
occupied={}
reported=5
local ok,activeID=LL:StartRaid(dynamic,assert(LL:CaptureRaidRoster()))
assert(ok)
local session=LL:GetLadder(activeID)
assert(session.raid.guests[1].name=="Guildfriend" and session.raid.guests[1].status=="unranked")
assert(session.raid.guests[2].name=="Puggy" and session.raid.guests[2].status=="pug")
LL:RefreshUI()
assert(findButton("Refresh Raid Roster") and not findButton("PUG Mode: OFF") and not findButton("PUG Mode: ON"))
seq(activeID,"B,C,D")
assert(LL:AwardPlayer(activeID,"B"))
seq(activeID,"C,D,B")
assert(LL:ToggleFreeze(activeID,"C"))
-- Leave C and B; late arrivals A and E enter at projected priority.
primary={[1]="D",[2]="A",[3]="E",[4]="Puggy"};reported=4
LL:QueueRaidRosterRefresh()
assert(LL:RaidRosterPending(activeID))
clock=clock+3
LL:TickRaidRoster()
assert(not LL:RaidRosterPending(activeID))
assert(LL:IsRaidAbsent(activeID,"B") and LL:IsRaidAbsent(activeID,"C"))
assert(LL:IsFrozen(activeID,"B") and LL:IsFrozen(activeID,"C") and LL:IsFrozen(activeID,"E"))
assert(not LL:ToggleFreeze(activeID,"B"))
assert(not LL:AwardPlayer(activeID,"B"))
assert(not LL:AwardPlayer(activeID,"Puggy"))
seq(activeID,"A,C,D,E,B")
assert(LL:AwardPlayer(activeID,"A"))
seq(activeID,"D,C,A,E,B") -- absent and master-frozen slots stay fixed
-- All return; B is eligible again, C remains manually frozen.
primary={[1]="A",[2]="B",[3]="C",[4]="D",[5]="E"};reported=5
LL:RefreshUI()
click("Refresh Raid Roster")
assert(not LL:IsRaidAbsent(activeID,"B") and not LL:IsFrozen(activeID,"B"))
assert(not LL:IsRaidAbsent(activeID,"C") and LL:IsFrozen(activeID,"C"))
assert(#LL:GetLadder(activeID).raid.guests==0)
seq(activeID,"D,C,A,E,B")
-- An incomplete capture must never auto-freeze anyone.
primary={[1]="D"};reported=5
LL:QueueRaidRosterRefresh();clock=clock+3;LL:TickRaidRoster()
assert(LL:RaidRosterPending(activeID) and not LL:IsRaidAbsent(activeID,"A"))
LL:RefreshUI()
click("Refresh Raid Roster")
assert(popup and popup.key=="LOOTLADDER_REFRESH_RAID")
accept()
assert(LL:IsRaidAbsent(activeID,"A") and LL:IsRaidAbsent(activeID,"B"))
assert(not LL:RaidRosterPending(activeID))
-- Merge charged winners even if they subsequently left; no other reorder.
assert(LL:EndRaid(activeID))
seq(dynamic,"C,D,F,B,E,A")
assert(LL:IsFrozen(dynamic,"E") and not LL:IsFrozen(dynamic,"C"))
print("PASS: automatic attendance, manual refresh, uncertain capture confirmation, separate guests, late arrivals, independent freezes, and departure-safe merge.")

-- Item-linked award modal, history panel, non-charged exceptions and undo.
local item="|cffa335ee|Hitem:19019:0:0:0|h[Test Sword]|h|r"
local recipe="|cff0070dd|Hitem:12345:0:0|h[Test Recipe]|h|r"
assert(LL:ParseLootLink(item))
assert(LL:ParseLootLink("|cnIQ4:|Hitem:19019:0:0|h[Test]|h|r"))
assert(not LL:ParseLootLink("|Hspell:1|h[Spell]|h"))
assert(not LL:ParseLootLink("|Hitem:10-5|h[Malformed]|h"))
assert(not LL:ParseLootLink("|Hitem:10|h[Bad|Tbad]|h"))
local ok,audit=LL:CreateLadder("Audit test")
assert(ok)
for _,n in ipairs({"A","B","C","D","E"}) do assert(LL:AddPlayer(audit,n)) end
assert(LL:ToggleFreeze(audit,"C"))
LL:SelectLadder(audit);LL:RefreshUI()
click("Award Loot")
assert(LootLadderAwardFrame:IsShown())
assert(linkHooks.ChatEdit_InsertLink)
linkHooks.ChatEdit_InsertLink(item)
assert(LootLadderAwardItemEdit:GetText()==item)
click("Record Award")
assert(not LootLadderAwardFrame:IsShown())
seq(audit,"B,D,C,E,A")
local index=#LL.db.history
local h=LL.db.history[index]
assert(h.recipient=="A" and h.itemLink==item and h.itemID==19019 and h.charged)
assert(h.positionBefore==1 and h.positionAfter==5 and h.awardRevision==LL:CurrentRevision())
click("Loot History")
assert(LootLadderHistoryFrame:IsShown())
assert(findButton("Undo Award").enabled)
click("Undo Award")
assert(popup.key=="LOOTLADDER_UNDO_AWARD")
accept()
seq(audit,"A,B,C,D,E")
assert(#LL.db.history==index and h.undone and h.undoneBy=="Lyteblight" and h.undoneAt)
assert(not LL:UndoAward(index))
assert(not findButton("Undo Award").enabled)
click("Loot History")
click("Award Loot")
LootLadderAwardItemEdit:SetText(recipe);LootLadderAwardCharge:SetChecked(false)
click("Record Award")
seq(audit,"A,B,C,D,E")
index=#LL.db.history
h=LL.db.history[index]
assert(h.itemLink==recipe and h.itemID==12345 and not h.charged and h.positionBefore==1 and h.positionAfter==1)
assert(LL:UndoAward(index))
seq(audit,"A,B,C,D,E")
assert(h.undone)
local rev=LL:CurrentRevision()
assert(not LL:AwardPlayer(audit,"A","not a link",true))
assert(LL:CurrentRevision()==rev)
assert(LL:AwardPlayer(audit,"A",item,true))
index=#LL.db.history
assert(LL:ToggleFreeze(audit,"D"))
assert(not LL:UndoAward(index),"Intervening mutation must invalidate undo")
assert(not LL:UndoAward(index-1))
assert(LL:ToggleFreeze(audit,"D"))

-- Repeated wins: undo restores both exact slots and prior raid-winning order.
local ok,raidAudit=LL:StartRaid(audit,{"A","B","C","D","E"})
assert(ok)
assert(LL:AwardPlayer(raidAudit,"B",item,true))
assert(LL:AwardPlayer(raidAudit,"D",item,true))
local priorOrder=table.concat(LL:GetLadder(raidAudit).players,",")
assert(LL:AwardPlayer(raidAudit,"B",item,true))
index=#LL.db.history
assert(LL:GetLadder(raidAudit).raid.awardCount==3)
assert(LL:UndoAward(index))
seq(raidAudit,priorOrder)
assert(table.concat(LL:GetLadder(raidAudit).raid.awards,",")=="B,D")
assert(LL:GetLadder(raidAudit).raid.awardCount==2)
assert(LL:AwardPlayer(raidAudit,"E",recipe,false))
assert(LL:GetLadder(raidAudit).raid.awardCount==2)
index=#LL.db.history
assert(LL:EndRaid(raidAudit))
assert(not LL:UndoAward(index),"Merged session cannot be undone")
assert(LL:IsFrozen(audit,"C"))
identity("Latch Key Kids","Members",9)
assert(not LL:UndoAward(index))
LL:RefreshUI()
click("Loot History")
assert(LootLadderHistoryFrame:IsShown() and not findButton("Undo Award"))
print("PASS: item link validation, award form, audit history, exception awards, safe undo, repeated raid wins, stale/merged and permission rejection.")

-- Personal sandbox uses a local mutation revision as well, so undo cannot
-- accidentally reverse a later edit while disconnected from guild sync.
guilded=false;guild,rank,rankIndex=nil,nil,nil
LL:RefreshGuildContext();LL:RefreshUI()
assert(LL.context.personal)
local ok,personal=LL:CreateLadder("Personal audit")
assert(ok)
assert(LL:AddPlayer(personal,"One") and LL:AddPlayer(personal,"Two"))
local oldRevision=LL:CurrentRevision()
assert(LL:AwardPlayer(personal,"One",item,true))
assert(LL:CurrentRevision()==oldRevision+1)
assert(LL:UndoAward(#LL.db.history))
seq(personal,"One,Two")
assert(LL:AwardPlayer(personal,"One",item,true))
local i=#LL.db.history
assert(LL:ToggleFreeze(personal,"Two"))
assert(not LL:UndoAward(i))
print("PASS: personal scope undo and stale mutation safety.")

-- Clear testing history is scoped, requires confirmation and must not move
-- a single player or remove freezes. Old undo metadata is discarded.
local personalOrder=table.concat(LL:GetLadder(personal).players,",")
local personalHistory=#LL.db.history
assert(personalHistory>0)
LL:RefreshUI()
click("Loot History")
assert(LootLadderHistoryFrame:IsShown())
click("Clear Loot History")
assert(popup.key=="LOOTLADDER_CLEAR_HISTORY")
assert(#LL.db.history==personalHistory)
accept()
assert(#LL.db.history==0)
seq(personal,personalOrder)
assert(LL:IsFrozen(personal,"Two"))
assert(not findButton("Clear Loot History").enabled)
assert(not LL:ClearLootHistory())
-- Switch back to guild: personal clear must not have touched this scope.
guilded=true
identity("Latch Key Kids","Members",9)
assert(#LL.db.history>0 and not LL:CanClearLootHistory() and not LL:ClearLootHistory())
LL:RefreshUI()
click("Loot History")
assert(not findButton("Clear Loot History"))
identity("Latch Key Kids","GM",0)
local count=#LL.db.history
local ok,open=LL:StartRaid(audit,{"A","B","D"})
assert(ok)
assert(not LL:ClearLootHistory() and #LL.db.history==count)
assert(LL:EndRaid(open))
LL:RefreshUI();click("Loot History");click("Clear Loot History")
assert(LL:ToggleFreeze(audit,"A"))
accept() -- stale confirmation
assert(#LL.db.history==count)
LL:RefreshUI();click("Clear Loot History")
local orderBefore=table.concat(LL:GetLadder(audit).players,",")
local countLadders=#LL.db.ladderOrder
local freezeBefore=LL:IsFrozen(audit,"A")
accept()
assert(#LL.db.history==0 and #LL.db.ladderOrder==countLadders)
seq(audit,orderBefore)
assert(LL:IsFrozen(audit,"A")==freezeBefore and LL:IsFrozen(audit,"C"))
assert(not LL:UndoAward(count))
print("PASS: personal and GM clear confirmation, per-scope isolation, member/active-raid refusal, stale confirmation, preserved priority/freeze.")

-- The Start Raid confirmation names the actual leader, not the officer who
-- presses the button. A leader change between preview and confirmation
-- requires reopening the popup.
local ok,nameMaster=LL:CreateLadder("Named raid test")
assert(ok)
for _,n in ipairs({"A","B","C","D"}) do assert(LL:AddPlayer(nameMaster,n)) end
local namedRoster={[1]={"A",1},[4]={"Leader Moon",2},[7]={"B",0}}
occupied={}
function GetRaidRosterInfo(i)
    local member=namedRoster[i]
    if member then return member[1],member[2] end
end
function GetNumGroupMembers() return 3 end
function IsInRaid() return true end
local captured,warning,leader=LL:CaptureRaidRoster()
assert(captured and #captured==3 and not warning and leader=="Leader Moon")
LL:SelectLadder(nameMaster);LL:RefreshUI()
click("Start Raid")
assert(popup.data.leader=="Leader Moon" and popup.two:find("Leader Moon's Raid",1,true))
namedRoster[1][2]=2;namedRoster[4][2]=1
accept()
assert(LL:ActiveRaidCount(nameMaster)==0)
namedRoster[1][2]=1;namedRoster[4][2]=2
click("Start Raid");accept()
local namedID=LL.db.settings.selectedLadder
assert(LL:GetLadder(namedID).name=="Leader Moon's Raid")
assert(LL:GetLadder(namedID).raid.owner=="Lyteblight")
-- A collision is resolved by a stable unique ID suffix, preserving the name.
local ok,namedSecond=LL:StartRaid(nameMaster,{"C","D","Leader Moon"},nil,"Leader Moon")
assert(ok)
assert(LL:GetLadder(namedSecond).name=="Leader Moon's Raid ("..namedSecond..")")
assert(not LL:StartRaid(nameMaster,{"C","D"},nil,"Not In Raid"))
assert(LL:EndRaid(namedID) and LL:EndRaid(namedSecond))
-- Ordinary public unit-leader fallback when roster rank data is missing.
namedRoster[1][2]=nil;namedRoster[4][2]=nil;namedRoster[7][2]=nil
function UnitIsGroupLeader(unit) return unit=="raid4" end
captured,warning,leader=LL:CaptureRaidRoster()
assert(leader=="Leader Moon")
function UnitIsGroupLeader() return false end
captured,warning,leader=LL:CaptureRaidRoster()
assert(leader==nil)
local ok,fallbackID=LL:StartRaid(nameMaster,{"A","B"})
assert(ok and LL:GetLadder(fallbackID).name=="Lyteblight's Raid")
assert(LL:EndRaid(fallbackID))
assert(#LL:BuildRaidName(string.rep("é",35),"123")<=60)
-- Help is available to read-only guild members and its topics are selectable.
identity("Latch Key Kids","Members",9)
LL:RefreshUI()
click("How It Works")
assert(LootLadderHelpFrame:IsShown())
click("Raid Sessions")
assert(not findButton("Raid Sessions").enabled)
click("Loot History") -- existing top navigation can close help
assert(LootLadderHistoryFrame:IsShown() and not LootLadderHelpFrame:IsShown())
click("Loot History")
click("How It Works");click("Guild Sync");click("Close Help")
assert(not LootLadderHelpFrame:IsShown())
print("PASS: actual raid leader capture, leader change confirmation, unique tab names, owner fallback, read-only help navigation.")


-- Guild artwork is purely cosmetic: read-only users get the same appearance
-- controls, no mutation to the scope's ladders/revision, and safe defaults.
local countReads=0
local secret={}
local tabard
local function data(file)
    return {emblemFileID=file,backgroundColor={r=.20,g=.05,b=.04},
        borderColor={r=.8,g=.6,b=.2},emblemColor={r=.95,g=.8,b=.4}}
end
C_GuildInfo.GetGuildTabardInfo=function(unit)
    assert(unit=="player")
    countReads=countReads+1
    return tabard
end
local function checkPanels(active,file,alpha)
    local count=0
    for _,f in ipairs(frames) do
        if f.kind=="Texture" and f.layer=="BACKGROUND" and f.sublevel==2 then
            count=count+1
            assert(f.shown==active,"Unexpected emblem visibility")
            if active then assert(f.texture==file and f.alpha==alpha) end
        elseif f.kind=="Texture" and f.layer=="BACKGROUND" and f.sublevel==1 then
            assert(f.shown==active,"Unexpected background tint visibility")
            if active then assert(f.tint[1]==.20 and f.tint[4]==alpha*.65) end
        end
    end
    assert(count==8,"Every addon panel must be themed")
end
local rev=LL:CurrentRevision()
local config=LL:GetThemeSettings()
assert(config.enabled and config.opacity==30)
checkPanels(false)
tabard=data(414862)
LL:RefreshTheme(true)
checkPanels(true,414862,.3)
local reads=countReads
LL:RefreshTheme();LL:RefreshTheme()
assert(countReads==reads,"Theme refresh should cache native API calls")
click("Guild Theme")
assert(LootLadderThemeFrame:IsShown() and LootLadderThemeEnabled:GetChecked())
LootLadderThemeOpacity:SetValue(55)
assert(config.opacity==55 and LootLadderThemeOpacity.sliderValue==55)
checkPanels(true,414862,.55)
LootLadderThemeEnabled:SetChecked(false)
LootLadderThemeEnabled.scripts.OnClick(LootLadderThemeEnabled)
assert(not config.enabled and not LootLadderThemeOpacity.enabled)
checkPanels(false)
assert(LL:CurrentRevision()==rev and LL.db.settings.guildTheme==nil)
click("Reset Theme")
assert(config.enabled and config.opacity==30 and LootLadderThemeOpacity.enabled)
checkPanels(true,414862,.3)
LootLadderThemeOpacity:SetValue(0);checkPanels(false)
LootLadderThemeOpacity:SetValue(30);checkPanels(true,414862,.3)
click("Done")
assert(not LootLadderThemeFrame:IsShown())
-- Later native data refresh and guild change replace, not layer, the old art.
tabard=data(12345);clock=clock+21;LL:RefreshTheme()
checkPanels(true,12345,.3)
tabard=nil
identity("Other Guild","Member",5);checkPanels(false)
tabard=data(87654);clock=clock+5;LL:RefreshTheme();checkPanels(true,87654,.3)
-- Guard returned secrets, invalid file/color values, and native API failures.
function issecretvalue(v) return v==secret end
tabard=data(98765);tabard.emblemColor=secret
LL:RefreshTheme(true);checkPanels(false)
tabard=data(secret);LL:RefreshTheme(true);checkPanels(false)
tabard=secret;LL:RefreshTheme(true);checkPanels(false)
issecretvalue=nil
tabard=data(999999);LL:RefreshTheme(true);checkPanels(false)
tabard=data(12345);tabard.borderColor.r=2;LL:RefreshTheme(true);checkPanels(false)
C_GuildInfo.GetGuildTabardInfo=function() error("unavailable") end
LL:RefreshTheme(true);checkPanels(false)
C_GuildInfo.GetGuildTabardInfo=nil
LL:RefreshTheme(true);checkPanels(false)
guilded=false;identity(nil,nil,nil);checkPanels(false)
assert(LL.context.personal and config.enabled and config.opacity==30)
-- Restoring the standard background also restores the original border.
assert(LootLadderMainFrame.border[1]==1 and LootLadderMainFrame.border[2]==1)
assert(LootLadderDB.settings.guildTheme==config)
print("PASS: guild theme for all ranks/panels, local settings, opacity/toggle/reset, guild and personal fallback, cache and restricted/missing API handling.")

-- In-place Edit button is available to an editor, not to read-only members,
-- and opens an input prefilled with the original spelling.
local ok,renameID=LL:CreateLadder("Rename UI")
assert(ok and LL:AddPlayer(renameID,"Bad Spelling") and LL:AddPlayer(renameID,"Second Name"))
assert(LL:ToggleFreeze(renameID,"Bad Spelling"))
LL:RefreshUI()
click("Edit")
local renameInput
for _,f in ipairs(frames) do
    if f.kind=="EditBox" and f.value=="Bad Spelling" and f.focused then renameInput=f end
end
assert(renameInput,"Edit did not prefill the character name")
renameInput:SetText("Good Spelling")
renameInput.scripts.OnEnterPressed()
seq(renameID,"Good Spelling,Second Name")
assert(LL:IsFrozen(renameID,"Good Spelling"))
assert(LL:RenamePlayer(renameID,"Good Spelling","good spelling"))
assert(LL:IsFrozen(renameID,"good spelling"))
seq(renameID,"good spelling,Second Name")
assert(not LL:RenamePlayer(renameID,"good spelling","Second Name"))
local ok,activeRename=LL:StartRaid(renameID,{"good spelling","Second Name"})
assert(ok)
assert(not LL:RenamePlayer(renameID,"good spelling","New Name"))
assert(LL:EndRaid(activeRename))
assert(LL:RenamePlayer(renameID,"good spelling","New Name"))
print("PASS: Edit name button, prefilled input, case-only correction, duplicate refusal, open-raid lock and freeze preservation.")

-- Guild-import UI and atomic local writer. Offline rows and both endpoints
-- qualify, while preexisting case/realm/legacy aliases do not get new slots.
assert(not findButton("Guild Import")) -- personal mode
guilded=true;guildLeader=true
identity("Latch Key Kids","GM",0)
local ok,importID=LL:CreateLadder("Guild Import Test");assert(ok)
assert(LL:AddPlayer(importID,"Frozen Name") and LL:ToggleFreeze(importID,"Frozen Name"))
assert(LL:AddPlayer(importID,"Already Listed") and LL:AddPlayer(importID,"LegacyName"))
local importRoster={
    {"Frozen Name-Realm",58,false},{"already listed",60,true},{"Legacy Name",56,false},
    {"Alpha One",45,false},{"Gamma Three",55,true},{"Zeta Last",60,false},
    {"Too Low",44,true},{"Too High",61,true}
}
function GetNumGuildMembers() return #importRoster end
function GetGuildRosterInfo(i)
    local r=importRoster[i]
    if r then return r[1],"Members",9,r[2],nil,nil,nil,nil,r[3] end
end
LL:SelectLadder(importID);LL:RefreshUI()
click("Guild Import")
assert(LootLadderGuildImportFrame:IsShown())
assert(LootLadderGuildImportMin.sliderValue==45 and LootLadderGuildImportMax.sliderValue==60)
assert(findButton("Add 3 Players").enabled)
LootLadderGuildImportMax:SetValue(55)
assert(findButton("Add 2 Players").enabled)
LootLadderGuildImportMin:SetValue(50)
assert(findButton("Add 1 Player").enabled)
LootLadderGuildImportMin:SetValue(60)
assert(LootLadderGuildImportMin.sliderValue==55) -- never cross the upper end
LootLadderGuildImportMax:SetValue(45)
assert(LootLadderGuildImportMax.sliderValue==55)
LootLadderGuildImportMin:SetValue(45);LootLadderGuildImportMax:SetValue(60)
local beforeImport=LL:CurrentRevision()
-- Roster changed after preview: never silently import a different cohort.
importRoster[6][2]=44
click("Add 3 Players")
assert(LL:CurrentRevision()==beforeImport and LootLadderGuildImportFrame:IsShown())
assert(findButton("Add 2 Players").enabled)
importRoster[6][2]=60
click("Refresh Roster")
assert(findButton("Add 3 Players").enabled)
local originalRandom=math.random
math.random=function(n) assert(n>=2);return 1 end
click("Add 3 Players")
math.random=originalRandom
assert(not LootLadderGuildImportFrame:IsShown())
seq(importID,"Frozen Name,Already Listed,LegacyName,Gamma Three,Zeta Last,Alpha One")
assert(LL:CurrentRevision()==beforeImport+1 and LL:IsFrozen(importID,"Frozen Name"))
local emptyPreview=assert(LL:PreviewGuildImport(importID,45,60))
assert(emptyPreview.count==0 and emptyPreview.already==6)
click("Guild Import")
assert(not findButton("Add Players").enabled)
-- A missing level or restricted name blocks the entire capture.
importRoster[8][2]=nil
click("Refresh Roster")
assert(not findButton("Add Players").enabled and not LL:PreviewGuildImport(importID,45,60))
importRoster[8][2]=61
local restricted={}
function issecretvalue(v) return v==restricted end
importRoster[8][1]=restricted
assert(not LL:PreviewGuildImport(importID,45,60))
issecretvalue=nil;importRoster[8][1]="Too High"
click("Refresh Roster")
local valid=assert(LL:PreviewGuildImport(importID,45,60))
assert(valid.count==0)
-- Changing selection closes a stale preview. Locked masters cannot import.
LL:SelectLadder("0");LL:RefreshUI();assert(not LootLadderGuildImportFrame:IsShown())
LL:SelectLadder(importID)
local ok,lockRaid=LL:StartRaid(importID,{"Alpha One","Gamma Three"});assert(ok)
LL:SelectLadder(importID);LL:RefreshUI()
assert(not findButton("Guild Import").enabled and not LL:PreviewGuildImport(importID,45,60))
assert(not LL:AppendGuildImportState(LL.db.ladders,importID,{"New Name"}))
assert(LL:EndRaid(lockRaid))
-- Pure replica append validates the complete batch before mutating.
local prior=table.concat(LL:GetLadder(importID).players,",")
assert(not LL:AppendGuildImportState(LL.db.ladders,importID,{"Brand New","Frozen Name"}))
seq(importID,prior)
local full={x={name="Full",players={}}}
for i=1,1000 do full.x.players[i]="P"..i end
assert(not LL:AppendGuildImportState(full,"x",{"Another"}) and #full.x.players==1000)
assert(not LL:ValidGuildImportRange(44,60) and not LL:ValidGuildImportRange(58,50))
identity("Latch Key Kids","Members",9)
assert(not findButton("Guild Import") and not LL:PreviewGuildImport(importID,45,60))
print("PASS: guild import slider limits, level endpoints, offline roster, case/realm/legacy duplicate filtering, preview drift, deterministic append, single revision, incomplete/secret roster, capacity, master lock and permissions.")
