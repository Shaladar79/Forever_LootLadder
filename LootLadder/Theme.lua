-- Local cosmetic preferences. No guild data or consent is written to sync.
local _, LL = ...
local DEFAULT_OPACITY, MAX_OPACITY = 30, 60
local panels, cache = {}, {}
local settingsFrame, enabledBox, opacitySlider, opacityText, sourceText
local updatingControls

local function public(value)
    return not (issecretvalue and issecretvalue(value))
end

local function finiteNumber(value)
    return public(value) and type(value)=="number" and value==value and
        value~=math.huge and value~=-math.huge
end

local function color(value)
    if not public(value) or type(value)~="table" then return nil end
    local r,g,b = value.r,value.g,value.b
    if not finiteNumber(r) or not finiteNumber(g) or not finiteNumber(b) then return nil end
    if r<0 or r>1 or g<0 or g>1 or b<0 or b>1 then return nil end
    return {r=r,g=g,b=b}
end

-- C_GuildInfo.GetGuildTabardInfo returns the actual emblem FileDataID
-- and its three ColorMixins. Don't try to recover hidden/restricted fields,
-- guess file paths, or require the player to equip a tabard.
local function readStyle()
    if not C_GuildInfo or type(C_GuildInfo.GetGuildTabardInfo)~="function" then return nil end
    local ok,style=pcall(function()
        local info=C_GuildInfo.GetGuildTabardInfo("player")
        if not public(info) or type(info)~="table" then return nil end
        local file=info.emblemFileID
        if not finiteNumber(file) or file<=0 or file%1~=0 then return nil end
        local bg,border,emblem=color(info.backgroundColor),color(info.borderColor),color(info.emblemColor)
        if not bg or not border or not emblem then return nil end
        return {file=file,bg=bg,border=border,emblem=emblem}
    end)
    if ok then return style end
end

function LL:GetThemeSettings()
    local root=LootLadderDB.settings
    if type(root.guildTheme)~="table" then root.guildTheme={} end
    local s=root.guildTheme
    if type(s.enabled)~="boolean" then s.enabled=true end
    if not finiteNumber(s.opacity) then s.opacity=DEFAULT_OPACITY end
    s.opacity=math.floor(math.max(0,math.min(MAX_OPACITY,s.opacity))+0.5)
    return s
end

function LL:RegisterThemePanel(frame,width,height)
    local tint=frame:CreateTexture(nil,"BACKGROUND",nil,1)
    tint:SetPoint("TOPLEFT",5,-5)
    tint:SetPoint("BOTTOMRIGHT",-5,5)
    tint:Hide()
    local emblem=frame:CreateTexture(nil,"BACKGROUND",nil,2)
    local size=math.min(width-44,height-44,350)
    emblem:SetSize(size,size)
    emblem:SetPoint("CENTER")
    emblem:Hide()
    local r,g,b,a=frame:GetBackdropBorderColor()
    if not finiteNumber(r) then r,g,b,a=1,1,1,1 end
    panels[#panels+1]={frame=frame,tint=tint,emblem=emblem,border={r,g,b,a or 1}}
end

local function apply(panel,style,opacity)
    if panel.style==style and panel.opacity==opacity then return panel.active end
    panel.style,panel.opacity=style,opacity
    local f,t,e=panel.frame,panel.tint,panel.emblem
    local r,g,b,a=panel.border[1],panel.border[2],panel.border[3],panel.border[4]
    panel.active=false
    if style and opacity>0 then
        -- A missing file should be harmless even if the API provides stale IDs.
        local ok,loaded=pcall(e.SetTexture,e,style.file)
        if ok and loaded~=false then
            local bg,edge,icon=style.bg,style.border,style.emblem
            -- Keep the default dialog surface underneath and blend moderately.
            t:SetColorTexture(bg.r,bg.g,bg.b,opacity*0.65)
            e:SetVertexColor(icon.r,icon.g,icon.b)
            e:SetAlpha(opacity)
            local mix=opacity*0.85
            f:SetBackdropBorderColor(r*(1-mix)+edge.r*mix,g*(1-mix)+edge.g*mix,b*(1-mix)+edge.b*mix,a)
            t:Show();e:Show()
            panel.active=true
            return true
        end
    end
    t:Hide();e:Hide();e:SetTexture(nil)
    f:SetBackdropBorderColor(r,g,b,a)
    return false
end

local function sameColor(a,b)
    return a.r==b.r and a.g==b.g and a.b==b.b
end

local function sameStyle(a,b)
    if not a or not b then return a==b end
    return a.file==b.file and sameColor(a.bg,b.bg) and sameColor(a.border,b.border) and sameColor(a.emblem,b.emblem)
end

function LL:RefreshTheme(forceRead)
    if not LootLadderDB or not LootLadderDB.settings then return end
    local s=self:GetThemeSettings()
    local ctx=self.context
    local scope=ctx and not ctx.personal and ctx.key or nil
    -- A guild change must never leave the previous guild's artwork visible.
    if cache.scope~=scope then cache={scope=scope} end
    if not s.enabled or not scope then
        cache.style=nil;cache.checked=nil
    else
        local now=GetTime()
        if forceRead or not cache.checked or now-cache.checked>=(cache.style and 20 or 5) then
            local style=readStyle()
            if not sameStyle(cache.style,style) then cache.style=style end
            cache.checked=now
        end
    end
    local active=false
    for _,panel in ipairs(panels) do
        if apply(panel,cache.style,s.opacity/100) then active=true end
    end
    if sourceText then
        if not s.enabled then sourceText:SetText("Guild theme is off.")
        elseif not scope then sourceText:SetText("No guild tabard available. Using the standard background.")
        elseif s.opacity==0 then sourceText:SetText("Opacity is 0%. Using the standard background.")
        elseif active then sourceText:SetText("Using "..ctx.guild.."'s guild tabard.")
        else sourceText:SetText("Guild tabard unavailable. Using the standard background.") end
    end
end

local function syncControls()
    local s=LL:GetThemeSettings()
    updatingControls=true
    enabledBox:SetChecked(s.enabled)
    opacitySlider:SetValue(s.opacity)
    if s.enabled then opacitySlider:Enable() else opacitySlider:Disable() end
    opacityText:SetText("Background opacity: "..s.opacity.."%")
    updatingControls=false
end

function LL:CloseThemeSettings()
    if settingsFrame then settingsFrame:Hide() end
end

function LL:InitializeThemeControls(parent,canOpen)
    local button=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    button:SetSize(112,24);button:SetPoint("TOPLEFT",20,-12)
    button:SetText("Guild Theme")

    settingsFrame=CreateFrame("Frame","LootLadderThemeFrame",parent,"BackdropTemplate")
    settingsFrame:SetSize(390,250);settingsFrame:SetPoint("CENTER")
    settingsFrame:SetFrameStrata("FULLSCREEN_DIALOG");settingsFrame:EnableMouse(true)
    settingsFrame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=16,insets={left=4,right=4,top=4,bottom=4}})
    settingsFrame:Hide()
    local title=settingsFrame:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    title:SetPoint("TOP",0,-18);title:SetText("Guild Theme")
    enabledBox=CreateFrame("CheckButton","LootLadderThemeEnabled",settingsFrame,"UICheckButtonTemplate")
    enabledBox:SetSize(26,26);enabledBox:SetPoint("TOPLEFT",24,-48)
    local label=settingsFrame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    label:SetPoint("LEFT",enabledBox,"RIGHT",5,0);label:SetText("Use guild tabard theme")
    opacityText=settingsFrame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    opacityText:SetPoint("TOPLEFT",29,-90)
    opacitySlider=CreateFrame("Slider","LootLadderThemeOpacity",settingsFrame,"OptionsSliderTemplate")
    opacitySlider:SetSize(325,17);opacitySlider:SetPoint("TOPLEFT",32,-118)
    opacitySlider:SetMinMaxValues(0,MAX_OPACITY)
    opacitySlider:SetValueStep(1)
    if opacitySlider.SetObeyStepOnDrag then opacitySlider:SetObeyStepOnDrag(true) end
    if _G.LootLadderThemeOpacityLow then _G.LootLadderThemeOpacityLow:SetText("0%") end
    if _G.LootLadderThemeOpacityHigh then _G.LootLadderThemeOpacityHigh:SetText(MAX_OPACITY.."%") end
    if _G.LootLadderThemeOpacityText then _G.LootLadderThemeOpacityText:SetText("") end
    sourceText=settingsFrame:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    sourceText:SetPoint("TOPLEFT",29,-160);sourceText:SetWidth(332);sourceText:SetJustifyH("LEFT")
    local reset=CreateFrame("Button",nil,settingsFrame,"UIPanelButtonTemplate")
    reset:SetSize(102,26);reset:SetPoint("BOTTOMLEFT",24,17);reset:SetText("Reset Theme")
    local done=CreateFrame("Button",nil,settingsFrame,"UIPanelButtonTemplate")
    done:SetSize(102,26);done:SetPoint("BOTTOMRIGHT",-24,17);done:SetText("Done")
    done:SetScript("OnClick",function() settingsFrame:Hide() end)
    enabledBox:SetScript("OnClick",function(self)
        LL:GetThemeSettings().enabled=not not self:GetChecked()
        syncControls();LL:RefreshTheme(true)
    end)
    opacitySlider:SetScript("OnValueChanged",function(_,value)
        if updatingControls or not finiteNumber(value) then return end
        local s=LL:GetThemeSettings()
        s.opacity=math.floor(math.max(0,math.min(MAX_OPACITY,value))+0.5)
        opacityText:SetText("Background opacity: "..s.opacity.."%")
        LL:RefreshTheme()
    end)
    reset:SetScript("OnClick",function()
        local s=LL:GetThemeSettings()
        s.enabled,s.opacity=true,DEFAULT_OPACITY
        syncControls();LL:RefreshTheme(true)
    end)
    button:SetScript("OnClick",function()
        if settingsFrame:IsShown() then settingsFrame:Hide();return end
        if canOpen and not canOpen() then return end
        syncControls();LL:RefreshTheme(true);settingsFrame:Show()
    end)
    self:RegisterThemePanel(settingsFrame,390,250)
end
