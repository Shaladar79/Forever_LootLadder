-- Loot Ladder: named, ordered player lists.
local addonName, LL = ...
_G.LootLadder = LL
LL.version = "0.2.2-alpha"

local function clean(value)
    if type(value) ~= "string" then return nil end
    value = value:match("^%s*(.-)%s*$")
    if value == "" or value:find("[%c|]") then return nil end
    return value
end

function LL:GetLadder(id)
    return LootLadderDB.ladders[id or LootLadderDB.settings.selectedLadder]
end

function LL:CreateLadder(name)
    name = clean(name)
    if not name or #name > 60 then return false, "Enter a ladder name (1-60 bytes)." end
    for _, ladder in pairs(LootLadderDB.ladders) do
        if ladder.name:lower() == name:lower() then return false, "A ladder with that name already exists." end
    end
    local id = tostring(LootLadderDB.nextLadderID)
    LootLadderDB.nextLadderID = LootLadderDB.nextLadderID + 1
    LootLadderDB.ladders[id] = { name = name, players = {} }
    table.insert(LootLadderDB.ladderOrder, id)
    LootLadderDB.settings.selectedLadder = id
    return true, id
end

function LL:SelectLadder(id)
    if not self:GetLadder(id) then return false end
    LootLadderDB.settings.selectedLadder = id
    return true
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
    local ladder = self:GetLadder(id)
    if not ladder then return false, "Create or select a ladder first." end
    player = clean(player)
    if not player or #player > 80 or player:find("%s") then return false, "Enter a valid character name without spaces." end
    if self:FindPosition(id, player) then return false, "That player is already on this ladder." end
    table.insert(ladder.players, player)
    return true, player .. " added."
end

function LL:RemovePlayer(id, player)
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    if not ladder or not index then return false, "Player not found." end
    if ladder.frozen then ladder.frozen[ladder.players[index]:lower()] = nil end
    table.remove(ladder.players, index)
    return true, player .. " removed."
end

function LL:IsFrozen(id, player)
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    return ladder and index and ladder.frozen and ladder.frozen[ladder.players[index]:lower()] == true or false
end

function LL:ToggleFreeze(id, player)
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    if not ladder or not index then return false end
    ladder.frozen = ladder.frozen or {}
    local key = ladder.players[index]:lower()
    ladder.frozen[key] = not ladder.frozen[key] or nil
    return true
end

function LL:MoveToBottom(id, player)
    local ladder = self:GetLadder(id)
    local index = self:FindPosition(id, player)
    if not ladder or not index then return false, "Player not found." end
    if self:IsFrozen(id, player) then return false, "Unfreeze this player before awarding loot." end
    local slots, movable = {}, {}
    local winner = ladder.players[index]
    for i, name in ipairs(ladder.players) do
        if not self:IsFrozen(id, name) then
            slots[#slots+1] = i
            if i ~= index then movable[#movable+1] = name end
        end
    end
    movable[#movable+1] = winner
    for i, slot in ipairs(slots) do ladder.players[slot] = movable[i] end
    return true
end

-- Internal API for recording an explicitly approved award; no automatic awarding.
function LL:RecordAward(data)
    if type(data) ~= "table" then return false, "Missing award data." end
    local recipient = clean(data.recipient)
    if not recipient then return false, "Missing recipient." end
    local mode = data.mode or "guild"
    if mode ~= "guild" and mode ~= "pug" then return false, "Invalid mode." end
    local id = data.ladderID or LootLadderDB.settings.selectedLadder
    local ladder = self:GetLadder(id)
    local charge = data.charge == true
    if mode == "pug" and data.recipientIsGuild ~= true then charge = false end
    local chargedPlayer = clean(data.chargedPlayer) or recipient
    if charge and (not ladder or not self:FindPosition(id, chargedPlayer)) then
        return false, "Charged player is not on the selected ladder."
    end
    if charge then
        local ok, message = self:MoveToBottom(id, chargedPlayer)
        if not ok then return false, message end
    end
    table.insert(LootLadderDB.history, {
        recipient = recipient, itemID = data.itemID, itemLink = data.itemLink,
        boss = data.boss or "Unknown", raid = data.raid or "Unknown",
        ladderID = id, ladderName = ladder and ladder.name, mode = mode,
        charged = charge, chargedPlayer = charge and chargedPlayer or nil,
        timestamp = time(), note = data.note,
    })
    return true, LootLadderDB.history[#LootLadderDB.history]
end

-- Manual award: logs a priority change without claiming an item was transferred.
function LL:AwardPlayer(id, player)
    local ladder = id and self:GetLadder(id)
    local position = ladder and self:FindPosition(id, player)
    if not position then return false, "Player not found on this ladder." end
    local recipient = ladder.players[position]
    local ok, entry = self:RecordAward({
        recipient = recipient, ladderID = id, charge = true,
        mode = LootLadderDB.settings.pugMode and "pug" or "guild",
        recipientIsGuild = true,
        note = "Manual ladder award; item not specified.",
    })
    if ok then
        entry.manual = true
        entry.positionBefore = position
        entry.positionAfter = self:FindPosition(id, recipient)
    end
    return ok, entry
end

function LL:Print(message)
    print("|cffd4af37Loot Ladder|r: " .. tostring(message))
end

function LL:InitializeDB()
    LootLadderDB = LootLadderDB or {}
    local db = LootLadderDB
    db.settings = db.settings or {}
    db.settings.pugMode = db.settings.pugMode or false
    db.settings.launcher = db.settings.launcher or { point = "CENTER", x = 160, y = 90, shown = true }
    db.history = db.history or {}
    db.ladders = db.ladders or {}
    db.ladderOrder = db.ladderOrder or {}
    db.nextLadderID = db.nextLadderID or 1
    if not db.namedLaddersMigrated then
        local keys = {}
        for tier in pairs(db.tiers or {}) do table.insert(keys, tier) end
        table.sort(keys)
        for _, tier in ipairs(keys) do
            for _, kind in ipairs({"main", "alt"}) do
                local players = db.tiers[tier][kind] or {}
                if #players > 0 then
                    local label = tier:gsub("^Tier%s+(%d+)$", "T%1")
                    local name = (kind == "main" and "Main Ladder " or "Alt Ladder ") .. label
                    local ok, id = self:CreateLadder(name)
                    if not ok then
                        -- Preserve even unusually long or colliding legacy labels.
                        local n = db.nextLadderID
                        repeat
                            ok, id = self:CreateLadder("Imported " .. kind .. " Ladder " .. n)
                            n = n + 1
                        until ok
                    end
                    for _, player in ipairs(players) do
                        table.insert(db.ladders[id].players, player)
                    end
                end
            end
        end
        db.namedLaddersMigrated = true
        -- Legacy tables remain intact as a backup, never used for new lists.
    end
    if not self:GetLadder(db.settings.selectedLadder) then
        db.settings.selectedLadder = db.ladderOrder[1]
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(_, event, name)
    if event ~= "ADDON_LOADED" or name ~= addonName then return end
    LL:InitializeDB()
    LL:InitializeUI()
    LL:Print("Loaded. Type /lootladder to open the window.")
    boot:UnregisterEvent("ADDON_LOADED")
end)

SLASH_LOOTLADDER1 = "/lootladder"
SlashCmdList.LOOTLADDER = function(message)
    message = (message or ""):match("^%s*(.-)%s*$")
    local cmd, rest = message:match("^(%S+)%s*(.*)$")
    if cmd == "pug" then
        if rest == "on" then LootLadderDB.settings.pugMode = true
        elseif rest == "off" then LootLadderDB.settings.pugMode = false
        else LL:Print("Usage: /lootladder pug on|off"); return end
        LL:RefreshUI()
    elseif cmd == "new" then
        local ok, result = LL:CreateLadder(rest)
        if not ok then LL:Print(result) end
        LL:RefreshUI()
    elseif cmd == "add" then
        local ok, result = LL:AddPlayer(nil, rest)
        LL:Print(result)
        LL:RefreshUI()
    elseif cmd == "launcher" then
        local launcher = LootLadderDB.settings.launcher
        launcher.shown = not launcher.shown
        LL:UpdateLauncher()
    elseif cmd == "help" then
        LL:Print("/lootladder | new NAME | add CHARACTER | pug on|off | launcher")
    else
        LL:ToggleUI()
    end
end
