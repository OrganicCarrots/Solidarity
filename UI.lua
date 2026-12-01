local _, ns = ...

local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t "

local function newestFirst(out)
    table.sort(out, function(a, b)
        if a.when ~= b.when then return a.when > b.when end
        return a.key < b.key
    end)
    return out
end

local function yourRows()
    local out = {}
    for key, r in pairs(ns.db.players) do out[#out + 1] = { key = key, rec = r, when = r.when or 0 } end
    return newestFirst(out)
end

local function runRows()
    local out = {}
    local run = ns.LastRun()
    if not run then return out end
    for key, m in pairs(run.members) do out[#out + 1] = { key = key, member = m, run = run, when = 0 } end
    return newestFirst(out)
end

local function listRows()
    local out = {}
    for key, e in pairs(ns.ListPlayers() or {}) do
        if type(e) == "table" and (tonumber(e.allies) or 0) > 0 then
            out[#out + 1] = { key = key, entry = e, when = (tonumber(e.day) or 0) * 86400 }
        end
    end
    return newestFirst(out)
end

local function nameOf(name, guild)
    return guild and (name .. " |cffaaaaaa<" .. guild .. ">|r") or name
end

ns.hub.tabs = {
    {
        id = "allies", label = "Your allies", group = "ally", collect = yourRows,
        text = function(it)
            local r = it.rec
            local what = r.killAt and ("killed " .. (r.boss or "a boss") .. " together" .. (r.zone and (" in " .. r.zone) or ""))
                or "vouched by hand, stays on your list"
            if (r.times or 1) > 1 then what = what .. ", x" .. r.times end
            return CHECK .. nameOf(r.name or it.key, r.guild), what, ns.TimeText(r.when)
        end,
        removable = function() return true end,
        remove = function(it) ns.Unvouch(it.key) end,
        hover = function(it) return it.rec.note and (it.rec.note:gsub("|", "||")) end,
    },
    {
        id = "lastrun", label = "Last run", collect = runRows,
        text = function(it)
            local m, run = it.member, it.run
            local done = ns.db.players[it.key] and "|cff5fd35fvouched|r, " or ""
            return nameOf(m.name or it.key, m.guild), done .. "killed " .. (m.boss or run.boss or "a boss") .. " in " .. (run.zone or "?"),
                ns.TimeText(m.at or run.at)
        end,
        button = "Vouch",
        removable = function(it) return not ns.db.players[it.key] end,
        remove = function(it) ns.Vouch(it.key, { name = it.member.name, guild = it.member.guild, class = it.member.class }) end,
    },
    {
        id = "allylist", label = "Ally list", group = "ally", collect = listRows,
        text = function(it)
            local e = it.entry
            local state = e.alliesListed and "|cff5fd35fshown|r" or "|cff999999below threshold|r"
            return nameOf(tostring(e.name or it.key), e.guild),
                ("%s, %s"):format(ns.Plural(tonumber(e.allies) or 0, "vouch"):gsub("vouchs", "vouches"), state),
                ns.DayText(tonumber(e.day))
        end,
    },
}

ns.hub.options = function() ns.OpenOptions() end

ns.hub.summary = function()
    local listed = 0
    for _, e in pairs(ns.ListPlayers() or {}) do
        if type(e) == "table" and e.alliesListed then listed = listed + 1 end
    end
    return ("Allies you vouched for: %d   Allies on the list: %d"):format(ns.Count(ns.db.players), listed)
end

ns.hub.tooltip = function(tt)
    tt:AddLine(ns.hub.summary(), 1, 1, 1)
end

ns.hub.minimap = {
    shown = function() return ns.db and ns.db.settings.showMinimap end,
    angle = function() return ns.db.settings.minimapAngle end,
    setAngle = function(a) ns.db.settings.minimapAngle = a end,
}

ns.hub.unitLines = function(unit)
    if not ns.db then return end
    local key = ns.UnitKey(unit)
    if not key or key == ns.playerKey then return end
    local s = ns.Status(key)
    if s.good then return { { CHECK .. "Solidarity: " .. ns.Describe(s), 0.4, 0.9, 0.4 } } end
    if s.list or s.shared then
        return { { "Solidarity: " .. (s.list and ns.ListText(s.list) or ns.SharedText(s.shared, "vouched for")), 0.7, 0.7, 0.7 } }
    end
end

local function who(context)
    local unit = context and context.unit
    if unit and not ns.IsSecret(unit) and UnitExists(unit) then
        if not UnitIsPlayer(unit) then return end
        local key, display = ns.UnitKey(unit)
        return key, display, unit, ns.UnitGuild(unit)
    end
    local name = context and context.name
    if not name or ns.IsSecret(name) or ns.IsSecret(context.server) then return end
    local key, display = ns.PlayerKey(name, context.server)
    return key, display
end

ns.hub.menu = function(context)
    if not ns.db then return end
    local key, display, unit, guild = who(context)
    if not key or key == ns.playerKey then return end
    if ns.db.players[key] then
        return { { "Take back your vouch for " .. display, function()
            if ns.Unvouch(key) then ns.Print("Took back your vouch for " .. display .. ".") end
        end } }
    end
    if not ns.CanVouch(key, unit, guild) then return end
    return { { "Vouch for " .. display, function() ns.Vouch(key, { name = display, guild = guild }) end } }
end

function ns.ToggleWindow() UnionHub:Toggle("allies") end
function ns.ListWindow() return UnionHub:Window() end
ns.Listen("FLAGS_CHANGED", function() UnionHub:Refresh() end)
ns.Listen("RUN_CHANGED", function() UnionHub:Refresh() end)

ns.OnReady(function() UnionHub:UpdateMinimap() end)
ns.Listen("SETTING_CHANGED", function(field)
    if field == "showMinimap" then UnionHub:UpdateMinimap() end
    UnionHub:Refresh()
end)

function Solidarity_OnAddonCompartmentClick(_, mouseButton)
    if type(mouseButton) == "table" then mouseButton = mouseButton.buttonName end
    if mouseButton == "RightButton" then ns.OpenOptions() else ns.ToggleWindow() end
end

function Solidarity_OnAddonCompartmentEnter(_, menuButton)
    local owner = (type(menuButton) == "table" and menuButton.GetObjectType) and menuButton or AddonCompartmentFrame or UIParent
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    UnionHub:FillTooltip(GameTooltip, false)
    GameTooltip:Show()
end

function Solidarity_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end
