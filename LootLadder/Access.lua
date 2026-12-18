-- Guild identity, scoped storage and local rank permissions.
local addonName, LL = ...
local permissions = {"create", "manage", "award", "freeze", "delete"}
LL.permissionKeys = permissions

-- Forever character names have two parts. Do not treat UnitName's second
-- result as a realm; it is the surname on this client. Keep stored spelling
-- and case, and use the full name for guild authorization.
function LL:NormalizeCharacterName(value)
    if (issecretvalue and issecretvalue(value)) or type(value)~="string" or value:find("[%c|]") then return nil end
    value=value:match("^ *(.-) *$"):gsub(" +"," ")
    if #value==0 or #value>80 then return nil end
    return value
end

function LL:ValidCharacterName(value)
    local normalized=self:NormalizeCharacterName(value)
    return normalized~=nil and value==normalized
end

function LL:CharacterUnitName(unit)
    if type(UnitName)~="function" then return nil end
    local first,surname=UnitName(unit)
    if issecretvalue and (issecretvalue(first) or issecretvalue(surname)) then return nil,true end
    first=self:NormalizeCharacterName(first)
    if not first then return nil end
    if not first:find("[ %-]") and type(surname)=="string" and surname~="" then
        return self:NormalizeCharacterName(first.." "..surname)
    end
    return first
end

function LL:SameCharacterIdentity(a,b)
    a,b=self:NormalizeCharacterName(a),self:NormalizeCharacterName(b)
    if not a or not b then return false end
    a,b=a:lower(),b:lower()
    if a==b then return true end
    if a:find("-",1,true) and b:find("-",1,true) then return false end
    return a:match("^[^-]+")==b:match("^[^-]+")
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k,v in pairs(value) do result[k] = copy(v) end
    return result
end

local function empty()
    return {settings={pugMode=false}, ladders={}, ladderOrder={}, nextLadderID=1,
        history={}, permissions={}}
end

local function scopeKey(kind, realm, faction, name)
    return kind .. ":" .. realm:lower() .. ":" .. faction:lower() .. ":" .. name:lower()
end

local function identity()
    if not LL.loggedIn or type(IsInGuild) ~= "function" or type(GetGuildInfo) ~= "function" then return nil end
    local realm = GetRealmName and GetRealmName()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    -- Forever 1.60.1 deliberately hides realm names/IDs. Respect that restriction:
    -- use a fixed local namespace when the name is unavailable; never recover the ID.
    if type(realm) ~= "string" or realm == "" then realm = "realm-hidden" end
    if type(faction) ~= "string" or faction == "" then return nil end
    local name, rank, index, guildRealm = GetGuildInfo("player")
    local guilded = IsInGuild()
    if type(name) == "string" and name ~= "" then
        if not guilded then return nil end
        -- A verified guild leader can enter setup even if their rank record lags.
        -- Never infer leadership from the display name of a rank.
        if type(index) ~= "number" or index < 0 then
            if type(IsGuildLeader) ~= "function" or not IsGuildLeader() then return nil end
            index, rank = 0, nil
        end
        if type(rank) ~= "string" or rank == "" then
            if index ~= 0 then return nil end
            rank = (GuildControlGetRankName and GuildControlGetRankName(1)) or "Guild Master"
            if type(rank) ~= "string" or rank == "" then rank = "Guild Master" end
        end
        if type(guildRealm) == "string" and guildRealm ~= "" then realm = guildRealm end
        return {key=scopeKey("guild",realm,faction,name), guild=name, rank=rank,index=index}
    end
    if guilded then return nil end
    -- A guild API may be unavailable immediately after login. Never expose a guild
    -- scope in this case; a solo sandbox uses a distinct character-specific key.
    local character = UnitName and UnitName("player")
    if type(character) ~= "string" or character == "" then return nil end
    return {key=scopeKey("personal",realm,faction,character), personal=true, rank="Personal"}
end

local function defaults(ctx,index,rank)
    local result = {}
    if index == 0 or ctx.personal then
        for _,p in ipairs(permissions) do result[p] = true end
    elseif ctx.guild and ctx.guild:lower() == "latch key kids" then
        local r = rank:lower()
        if r == "raid leader" or r == "raid leaders" or r == "lootmaster" then
            result.create, result.manage, result.award, result.freeze = true,true,true,true
        elseif r == "raid marshal" or r == "raid marshals" or r == "loot marshal" or r == "loot marshals" then
            result.award, result.freeze = true,true
        end
    end
    return result
end

local function rankKey(index, rank)
    return tostring(index) .. ":" .. rank
end

function LL:GetRankPermissions(index, rank, permissionMap)
    if not self.context or type(index) ~= "number" or type(rank) ~= "string" then return {} end
    if index == 0 then return defaults(self.context,index,rank) end
    return (permissionMap or self.db.permissions)[rankKey(index,rank)] or defaults(self.context,index,rank)
end

function LL:Can(action)
    -- Recheck live identity on every mutating entry point, not just when drawing.
    local now = identity()
    if not now or not self.context or now.key ~= self.context.key then return false end
    if action == "permissions" then return not now.personal and now.index == 0 end
    if now.personal or now.index == 0 then return true end
    return self:GetRankPermissions(now.index,now.rank)[action] == true
end

function LL:HasEditAccess()
    for _,p in ipairs(permissions) do if self:Can(p) then return true end end
    return false
end

function LL:GetGuildRanks()
    local result = {}
    if not self:Can("permissions") then return result end
    if type(GuildControlGetNumRanks) ~= "function" or type(GuildControlGetRankName) ~= "function" then return result end
    local count = GuildControlGetNumRanks()
    if type(count) ~= "number" then return result end
    for i=1,count do
        local name = GuildControlGetRankName(i)
        if type(name) == "string" and name ~= "" then result[#result+1] = {index=i-1,name=name} end
    end
    return result, count > 0 and #result == count
end

function LL:CompletePermissionsSetup(scope)
    if not self:Can("permissions") or scope ~= self:Scope() then return false,"Guild master only." end
    local _,ready = self:GetGuildRanks()
    if not ready then return false,"Wait for all guild ranks to load." end
    self.db.settings.permissionsSetupComplete = true
    return true
end

function LL:SetRankPermission(scope,index,rank,action,enabled)
    if not self:Can("permissions") or scope ~= self.context.key then return false,"Guild master only." end
    if index == 0 then return false,"Guild master access cannot be changed." end
    local valid = false
    for _,p in ipairs(permissions) do if p == action then valid = true end end
    if not valid then return false,"Invalid permission." end
    local found = false
    for _,r in ipairs(self:GetGuildRanks()) do if r.index == index and r.name == rank then found = true end end
    if not found then return false,"Guild ranks changed; reopen permissions." end
    local current = copy(self:GetRankPermissions(index,rank))
    current[action] = enabled == true
    self.db.permissions[rankKey(index,rank)] = current
    return true
end

function LL:SameScope(key)
    local now = identity()
    return now ~= nil and self.context ~= nil and key == self.context.key and key == now.key
end

function LL:Scope()
    return self.context and self.context.key
end

-- Preserve v0.2.x data verbatim at the root. Only the first confirmed GM
-- guild can adopt a copy of the old data; never show old lists in other guilds.
local function importLegacy(root,db)
    if type(root.ladders) == "table" and type(root.ladderOrder) == "table" then
        db.ladders = copy(root.ladders)
        db.ladderOrder = copy(root.ladderOrder)
        db.nextLadderID = math.max(1,tonumber(root.nextLadderID) or 1)
        for id in pairs(db.ladders) do
            db.nextLadderID = math.max(db.nextLadderID,(tonumber(id) or 0)+1)
        end
        db.settings.selectedLadder = root.settings and root.settings.selectedLadder
    elseif type(root.tiers) == "table" then
        local keys = {}
        for tier in pairs(root.tiers) do keys[#keys+1] = tier end
        table.sort(keys)
        for _,tier in ipairs(keys) do
            for _,kind in ipairs({"main","alt"}) do
                local players = root.tiers[tier][kind] or {}
                if #players > 0 then
                    local id = tostring(db.nextLadderID)
                    db.nextLadderID = db.nextLadderID + 1
                    local name = (kind == "main" and "Main Ladder " or "Alt Ladder ") .. tier:gsub("^Tier%s+(%d+)$","T%1")
                    db.ladders[id] = {name=name,players=copy(players)}
                    db.ladderOrder[#db.ladderOrder+1] = id
                end
            end
        end
    end
    db.history = copy(root.history or {})
    db.settings.pugMode = root.settings and root.settings.pugMode == true or false
    if not db.ladders[db.settings.selectedLadder] then db.settings.selectedLadder = db.ladderOrder[1] end
end

-- A built-in master is part of every resolved scope, not a user-created
-- ladder. Reserve ID "0" for new built-ins so existing positive IDs and
-- active raid references never need to move. Adopt an existing explicitly
-- named master in place when upgrading.
local function ensureMaster(db)
    local id
    for _,key in ipairs(db.ladderOrder) do
        local l=db.ladders[key]
        if l and not l.raid and (l.permanent==true or
            (type(l.name)=="string" and l.name:lower()=="master ladder")) then
            id=key;break
        end
    end
    local changed=false
    if not id then
        id="0"
        if db.ladders[id] then
            id=tostring(db.nextLadderID)
            while db.ladders[id] do db.nextLadderID=db.nextLadderID+1;id=tostring(db.nextLadderID) end
            db.nextLadderID=db.nextLadderID+1
        end
        db.ladders[id]={name="Master Ladder",players={},permanent=true}
        changed=true
    end
    local l=db.ladders[id]
    if l.permanent~=true or l.name~="Master Ladder" then
        l.permanent=true;l.name="Master Ladder";changed=true
    end
    if db.ladderOrder[1]~=id then
        for i=#db.ladderOrder,1,-1 do
            if db.ladderOrder[i]==id then table.remove(db.ladderOrder,i) end
        end
        table.insert(db.ladderOrder,1,id)
        changed=true
    end
    if not db.ladders[db.settings.selectedLadder] then db.settings.selectedLadder=id end
    return changed
end

local function emptyBeforeLegacy(db)
    if #db.ladderOrder==0 then return true end
    local first=db.ladders[db.ladderOrder[1]]
    return #db.ladderOrder==1 and first and first.permanent==true and #first.players==0
end

function LL:InitializeDB()
    LootLadderDB = LootLadderDB or {}
    local root = LootLadderDB
    root.settings = root.settings or {}
    root.settings.launcher = root.settings.launcher or {point="CENTER",x=160,y=90,shown=true}
    root.scopes = root.scopes or {}
    self.db = empty()
end

function LL:RefreshGuildContext()
    local ctx = identity()
    self.context = ctx
    if not ctx then
        self.db = empty()
        if self.sync then self.sync:context() end
        return
    end
    local root = LootLadderDB
    local db = root.scopes[ctx.key]
    if not db then
        db = empty()
        root.scopes[ctx.key] = db
    end
    db.permissions = db.permissions or {}
    self.db = db
    if ctx.index == 0 and not root.legacyImportedTo and db.syncRevision==nil and emptyBeforeLegacy(db) and #db.history == 0
        and (root.ladders or root.tiers or root.history) then
        importLegacy(root,db)
        root.legacyImportedTo = ctx.key
        self:Print("Previous local ladders copied into " .. ctx.guild .. ". Original backup retained.")
    end
    local upgraded=ensureMaster(db)
    -- A cached non-GM must not invent a revision. Mark the local upgrade so
    -- the same SavedVariables on a later GM login publish exactly one new
    -- master revision. A verified full snapshot clears this marker.
    if upgraded and db.syncRevision~=nil then db.masterUpgradePending=true end
    if ctx.index==0 and db.masterUpgradePending then
        db.syncRevision=(tonumber(db.syncRevision) or 0)+1
        db.syncUpdated=time()
        db.masterUpgradePending=nil
    end
    if self.sync then self.sync:context() end
end

function LL:SetPugMode(enabled)
    if not self:Can("award") then return false,"You do not have permission to change PUG mode." end
    self.db.settings.pugMode = enabled == true
    return true
end
