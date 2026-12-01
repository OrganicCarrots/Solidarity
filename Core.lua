local ADDON, ns = ...

ns.ADDON = ADDON
ns.TITLE = "Solidarity"
local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (getMeta and getMeta(ADDON, "Version")) or "dev"
ns.SHARE_PREFIX = "SOLIDARITY"
ns.hub = { id = "solidarity", title = ns.TITLE, short = "Ally", order = 30, icon = "Interface\\Icons\\Spell_Holy_PrayerOfSpirit" }
UnionHub:Register(ns.hub)

ns.DEFAULTS = {
    schema = 1,
    players = {},
    shared = {},
    settings = {
        promptAfterRun = true,
        shareGuild = true,
        shareGroup = true,
        noteInGroup = true,
        useList = true,
        showMinimap = true,
        minimapAngle = 230,
    },
}

local function applyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            applyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end
ns.ApplyDefaults = applyDefaults

local listeners = {}
function ns.Listen(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end
function ns.Fire(name, ...)
    local list = listeners[name]
    if not list then return end
    for i = 1, #list do list[i](...) end
end

local eventFrame = CreateFrame("Frame")
local handlers = {}
function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        pcall(eventFrame.RegisterEvent, eventFrame, event)
    end
    table.insert(handlers[event], fn)
end

function ns.IsSecret(v) return issecretvalue ~= nil and v ~= nil and issecretvalue(v) or false end
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then geterrorhandler()(err) end
    end
end)

local readyFns = {}
function ns.OnReady(fn) table.insert(readyFns, fn) end

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    SolidarityDB = applyDefaults(SolidarityDB or {}, ns.DEFAULTS)
    ns.db = SolidarityDB
end)

ns.On("PLAYER_LOGIN", function()
    ns.playerKey, ns.playerName = ns.UnitKey("player")
    local _, class = UnitClass("player")
    ns.playerClass = class
    for i = 1, #readyFns do
        local ok, err = pcall(readyFns[i])
        if not ok then geterrorhandler()(err) end
    end
end)

function ns.Print(msg)
    local cf = DEFAULT_CHAT_FRAME
    if cf then cf:AddMessage("|cff5fd35fSolidarity|r: " .. tostring(msg)) end
end

function ns.Count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

function ns.Plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
function ns.Today() return math.floor(time() / 86400) end
function ns.DayText(day) return date("%Y-%m-%d", (tonumber(day) or 0) * 86400 + 43200) end
function ns.TimeText(t) return date("%Y-%m-%d", t or 0) end

function ns.ClassName(token)
    local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] or token
    return tostring(name or "?"):lower()
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
ns.Trim = trim

local function normRealm(realm)
    if not realm or realm == "" then
        realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or "Unknown"
    end
    return (realm:gsub("[%s%-']", ""))
end

function ns.HomeRealm() return normRealm(nil) end

function ns.PlayerKey(name, realm)
    name = trim(name)
    if name == "" then return nil end
    local n, r = name:match("^([^%-]+)%-(.*)$")
    if n then
        name, realm = n, r
    elseif (not realm or realm == "") and normRealm(nil) == "" then
        local first, last = name:match("^(%S+)%s+(.+)$")
        if first then name, realm = first, last end
    end
    name = name:gsub("^%l", string.upper)
    realm = normRealm(realm):gsub("^%l", string.upper)
    return (name .. "-" .. realm):lower(), realm == "" and name or (name .. "-" .. realm)
end

function ns.UnitKey(unit)
    if not unit or ns.IsSecret(unit) or not UnitExists(unit) or not UnitIsPlayer(unit) then return nil end
    local name, realm = UnitName(unit)
    if ns.IsSecret(name) or ns.IsSecret(realm) then return nil end
    if not name or name == "" or name == UNKNOWNOBJECT then return nil end
    return ns.PlayerKey(name, realm)
end

function ns.UnitGuild(unit)
    if not unit or ns.IsSecret(unit) or not UnitExists(unit) then return nil end
    local guild = GetGuildInfo(unit)
    if ns.IsSecret(guild) or not guild or guild == "" then return nil end
    return guild
end

local REGION_IDS = { "us", "kr", "eu", "tw", "cn" }
function ns.Region()
    if GetCurrentRegionName then
        local r = GetCurrentRegionName()
        if type(r) == "string" and r ~= "" then return r:lower() end
    end
    if GetCurrentRegion then return REGION_IDS[GetCurrentRegion()] end
end

function ns.GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    elseif IsInGroup() then
        units[1] = "player"
        for i = 1, GetNumGroupMembers() - 1 do units[#units + 1] = "party" .. i end
    end
    return units
end

function ns.ResolvePlayer(rest)
    local name = trim(rest):match("^(%S+)")
    if name then
        local key, display = ns.PlayerKey(name)
        for _, unit in ipairs(ns.GroupUnits()) do
            if ns.UnitKey(unit) == key then return key, display, ns.UnitGuild(unit) end
        end
        if UnitExists("target") and ns.UnitKey("target") == key then return key, display, ns.UnitGuild("target") end
        return key, display
    end
    if UnitExists("target") and UnitIsPlayer("target") then
        local key, display = ns.UnitKey("target")
        return key, display, ns.UnitGuild("target")
    end
end

function ns.SameGuild(unit, guild)
    if unit and not ns.IsSecret(unit) and UnitExists(unit) and UnitIsInMyGuild and UnitIsInMyGuild(unit) then return true end
    local mine = ns.UnitGuild("player")
    return mine ~= nil and guild ~= nil and mine == guild
end

local SETTINGS = {
    prompt = "promptAfterRun",
    note = "noteInGroup",
    guild = "shareGuild",
    group = "shareGroup",
    list = "useList",
    minimap = "showMinimap",
}

function ns.SetSetting(field, value)
    ns.db.settings[field] = value
    ns.Fire("SETTING_CHANGED", field, value)
end

function ns.ResetSettings()
    for field, value in pairs(ns.DEFAULTS.settings) do ns.SetSetting(field, value) end
end

local HELP = {
    "/sol - open the list",
    "/sol options - open the options panel",
    "/sol run - show the players from your last boss kill",
    "/sol vouch [name] [note] - vouch for someone you'd group with again",
    "/sol remove <name> - take back a vouch",
    "/sol check [name] - look a player up",
    "/sol set prompt|note|guild|group|list|minimap on|off",
}

local function onoff(v)
    v = (v or ""):lower()
    if v == "on" or v == "1" or v == "true" or v == "yes" then return true end
    if v == "off" or v == "0" or v == "false" or v == "no" then return false end
end

function ns.Slash(msg)
    local cmd, rest = ns.Trim(msg):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" or cmd == "show" then
        ns.ToggleWindow()
    elseif cmd == "help" then
        for _, line in ipairs(HELP) do ns.Print(line) end
    elseif cmd == "options" or cmd == "config" then
        ns.OpenOptions()
    elseif cmd == "run" then
        UnionHub:Toggle("lastrun")
    elseif cmd == "vouch" then
        ns.SlashVouch(rest)
    elseif cmd == "remove" then
        local key, display = ns.ResolvePlayer(rest)
        if key and ns.Unvouch(key) then ns.Print("Took back your vouch for " .. display .. ".") else ns.Print("You haven't vouched for them.") end
    elseif cmd == "check" then
        ns.SlashCheck(rest)
    elseif cmd == "set" then
        local opt, val = rest:lower():match("^(%S+)%s*(%S*)$")
        local field, v = opt and SETTINGS[opt], onoff(val)
        if not field or v == nil then
            ns.Print("Usage: /sol set prompt|note|guild|group|list|minimap on|off")
            return
        end
        ns.SetSetting(field, v)
        ns.Print(("%s is now %s."):format(opt, v and "on" or "off"))
    else
        for _, line in ipairs(HELP) do ns.Print(line) end
    end
end

SLASH_SOLIDARITY1 = "/sol"
SLASH_SOLIDARITY2 = "/solidarity"
SlashCmdList.SOLIDARITY = function(msg) ns.Slash(msg) end

function ns.Shareable(rec) return rec.killAt ~= nil end
function ns.ShareDetail(rec) return rec.zone or "" end
