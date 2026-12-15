-- Loot Ladder: first playable foundation (WoW: Forever, Lua 5.1)
local addonName, LL = ...
_G.LootLadder = LL
LL.version = "0.1.0-alpha"

local function cleanName(name)
    if type(name) ~= "string" then return nil end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then return nil end
    return name
end

local function activeTier()
    return LootLadderDB.settings.tier
end

local function getTier(tier)
    tier = tier or activeTier()
    local tiers = LootLadderDB.tiers
    if not tiers[tier] then
        tiers[tier] = { main = {}, alt = {} }
    end
    return tiers[tier]
end

function LL:GetLadder(kind, tier)
    if kind ~= "main" and kind ~= "alt" then return nil end
    return getTier(tier)[kind]
end

function LL:FindPosition(kind, player, tier)
    local ladder = self:GetLadder(kind, tier)
    if not ladder then return nil end
    for index, name in ipairs(ladder) do
        if name == player then return index end
    end
    return nil
end

function LL:AddPlayer(kind, player, tier)
    player = cleanName(player)
    if not player then return false, "Enter a player name." end
    local ladder = self:GetLadder(kind, tier)
    if not ladder then return false, "Choose main or alt." end
    if self:FindPosition(kind, player, tier) then
        return false, "Player already exists on this ladder."
    end
    table.insert(ladder, player)
    return true, player .. " added to the bottom of " .. kind .. "."
end

function LL:MoveToBottom(kind, player, tier)
    local ladder = self:GetLadder(kind, tier)
    local position = self:FindPosition(kind, player, tier)
    if not position then return false, "Player not found on ladder." end
    table.remove(ladder, position)
    table.insert(ladder, player)
    return true
end

-- This routine records an *approved* loot decision. It never assigns loot in game.
-- PUG roll victories are intentionally not charged against guild ladders.
function LL:RecordAward(data)
    if type(data) ~= "table" then return false, "Missing award data." end
    local recipient = cleanName(data.recipient)
    if not recipient then return false, "Missing recipient." end
    local mode = data.mode or "guild"
    local kind = data.ladder or "main"
    local charge = data.charge
    if mode ~= "guild" and mode ~= "pug" then return false, "Invalid mode." end
    if kind ~= "main" and kind ~= "alt" and kind ~= "offspec" then
        return false, "Invalid ladder type."
    end
    if charge == nil then
        charge = (kind ~= "offspec") and (mode == "guild" or data.recipientIsGuild == true)
    end
    local tier = data.tier or activeTier()
    if charge and not self:FindPosition(kind, recipient, tier) then
        return false, "Recipient is not on the selected ladder."
    end
    local entry = {
        recipient = recipient,
        itemID = data.itemID,
        itemLink = data.itemLink,
        boss = data.boss or "Unknown",
        raid = data.raid or "Unknown",
        tier = tier,
        ladder = kind,
        mode = mode,
        charged = charge and true or false,
        timestamp = time(),
        note = data.note,
    }
    if entry.charged then self:MoveToBottom(kind, recipient, tier) end
    table.insert(LootLadderDB.history, entry)
    return true, entry
end

function LL:Print(message)
    print("|cffd4af37Loot Ladder|r: " .. tostring(message))
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(_, event, name)
    if event ~= "ADDON_LOADED" or name ~= addonName then return end
    LootLadderDB = LootLadderDB or {}
    LootLadderDB.settings = LootLadderDB.settings or {}
    LootLadderDB.settings.tier = LootLadderDB.settings.tier or "Tier 1"
    LootLadderDB.settings.pugMode = LootLadderDB.settings.pugMode or false
    LootLadderDB.settings.launcher = LootLadderDB.settings.launcher or { point = "CENTER", x = 160, y = 90, shown = true }
    LootLadderDB.tiers = LootLadderDB.tiers or {}
    LootLadderDB.history = LootLadderDB.history or {}
    getTier()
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
        LL:Print("PUG mode: " .. (LootLadderDB.settings.pugMode and "ON" or "OFF"))
        LL:RefreshUI()
    elseif cmd == "add" then
        local kind, name = rest:match("^(main|alt)%s+(.+)$")
        -- Lua patterns do not support alternatives; split explicitly.
        if not kind then
            local first, second = rest:match("^(%S+)%s+(.+)$")
            if first == "main" or first == "alt" then kind, name = first, second end
        end
        local ok, result = LL:AddPlayer(kind, name)
        LL:Print(result)
        if ok then LL:RefreshUI() end
    elseif cmd == "tier" then
        if rest == "" then LL:Print("Current tier: " .. activeTier()); return end
        LootLadderDB.settings.tier = rest
        getTier()
        LL:RefreshUI()
        LL:Print("Current tier: " .. rest)
    elseif cmd == "launcher" then
        local launcher = LootLadderDB.settings.launcher
        launcher.shown = not launcher.shown
        LL:UpdateLauncher()
    elseif cmd == "help" then
        LL:Print("/lootladder | add main NAME | add alt NAME | tier NAME | pug on|off | launcher")
    else
        LL:ToggleUI()
    end
end
