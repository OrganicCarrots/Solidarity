local _, ns = ...

local RUN_HOURS = 6
local RUN_KEEP = 24 * 3600
local PROMPT_WINDOW = 2 * 3600

local FIELDS = { "name", "guild", "class", "zone", "boss", "killAt", "note", "by", "region" }

function ns.LastRun()
    local run = ns.db.lastRun
    if type(run) ~= "table" or (time() - (run.at or 0)) > RUN_KEEP then return nil end
    return run
end

function ns.RecordKill(boss)
    if not IsInGroup() then return end
    local zone, kind = GetInstanceInfo()
    if kind ~= "party" and kind ~= "raid" then return end
    local now = time()
    local run = ns.LastRun()
    if not run or run.zone ~= zone or now - (run.at or 0) > RUN_HOURS * 3600 then
        run = { zone = zone, members = {} }
        ns.db.lastRun = run
    end
    run.boss, run.at, run.prompted = boss, now, nil
    for _, unit in ipairs(ns.GroupUnits()) do
        local key, display = ns.UnitKey(unit)
        if key and key ~= ns.playerKey then
            local guild = ns.UnitGuild(unit)
            if not ns.SameGuild(unit, guild) then
                local _, class = UnitClass(unit)
                run.members[key] = { name = display, guild = guild, class = class, boss = boss, at = now }
            end
        end
    end
    ns.Fire("RUN_CHANGED")
end

ns.On("ENCOUNTER_END", function(_, name, _, _, success)
    if success == 1 or success == true then ns.RecordKill(name) end
end)
ns.On("BOSS_KILL", function(_, name)
    local run = ns.LastRun()
    if run and run.boss == name and time() - (run.at or 0) < 30 then return end
    ns.RecordKill(name)
end)

function ns.Vouch(key, rec, quiet)
    if not key or key == ns.playerKey then return end
    rec = rec or {}
    rec.source = rec.source or "you"
    rec.by = rec.by or ns.playerKey
    rec.region = rec.region or ns.Region()
    local run = ns.LastRun()
    local member = run and run.members[key]
    if member then
        rec.name = rec.name or member.name
        rec.guild = rec.guild or member.guild
        rec.class = rec.class or member.class
        rec.zone, rec.boss, rec.killAt = run.zone, member.boss or run.boss, member.at or run.at
    end
    local old = ns.db.players[key]
    if old then
        old.times = (old.times or 1) + 1
        old.when = time()
        for _, f in ipairs(FIELDS) do
            if rec[f] ~= nil and rec[f] ~= "" then old[f] = rec[f] end
        end
    else
        rec.times, rec.when = 1, time()
        ns.db.players[key] = rec
        old = rec
    end
    ns.Fire("FLAGS_CHANGED")
    ns.Fire("FLAGS_CHANGED_OWN", key, old)
    if not quiet then
        ns.Print(("You vouched for %s%s."):format(old.name or key, old.killAt and (" (" .. (old.boss or old.zone or "boss kill") .. ")") or ""))
        if not old.killAt then ns.Print("You haven't killed a boss with them, so this one stays on your own list.") end
    end
    return old
end

function ns.Unvouch(key)
    local rec = key and ns.db.players[key]
    if not rec then return false end
    ns.db.players[key] = nil
    ns.Fire("FLAGS_CHANGED")
    ns.Fire("FLAGS_CHANGED_OWN", key, rec, true)
    return true
end

function ns.CanVouch(key, unit, guild)
    if not key then return false, "Usage: /sol vouch <name>, or target the player first." end
    if key == ns.playerKey then return false, "You can't vouch for yourself." end
    local run = ns.LastRun()
    local member = run and run.members[key]
    if ns.SameGuild(unit, guild or (member and member.guild)) then return false, "They're in your guild. Vouches are for strangers." end
    return true
end

local function unitFor(key)
    for _, unit in ipairs(ns.GroupUnits()) do
        if ns.UnitKey(unit) == key then return unit end
    end
    if UnitExists("target") and ns.UnitKey("target") == key then return "target" end
end

function ns.SlashVouch(rest)
    local key, display, guild = ns.ResolvePlayer(rest)
    local can, why = ns.CanVouch(key, unitFor(key), guild)
    if not can then
        ns.Print(why)
        return
    end
    local note = ns.Trim(rest):match("^%S+%s+(.+)$")
    ns.Vouch(key, { name = display, guild = guild, note = note })
end

function ns.ListPlayers()
    local list = ns.db.settings.useList and SummonersUnionList
    if type(list) ~= "table" then return nil end
    if type(list.regions) == "table" then
        local here = ns.Region()
        local r = here and list.regions[here]
        return type(r) == "table" and type(r.players) == "table" and r.players or nil
    end
    return type(list.players) == "table" and list.players or nil
end

function ns.ListEntry(key)
    local players = key and ns.ListPlayers()
    local e = players and players[key]
    if type(e) ~= "table" or (tonumber(e.allies) or 0) < 1 then return nil end
    return e
end

function ns.ListText(e)
    return ("vouched for by %s on the union list"):format(ns.Plural(tonumber(e.allies) or 0, "player"))
end

function ns.Status(key)
    local s = { vouch = key and ns.db.players[key] }
    s.list = ns.ListEntry(key)
    s.listShown = s.list and s.list.alliesListed and true or nil
    s.shared = ns.SharedFor(key)
    s.good = (s.vouch or s.listShown or (s.shared and s.shared.guild > 0)) and true or false
    return s
end

function ns.Describe(s)
    local parts = {}
    local v = s.vouch
    if v then
        parts[#parts + 1] = ("you vouched for them on %s%s"):format(ns.TimeText(v.when), v.zone and (" (" .. v.zone .. ")") or "")
    end
    if s.shared then parts[#parts + 1] = ns.SharedText(s.shared, "vouched for") end
    if s.listShown then parts[#parts + 1] = ns.ListText(s.list) end
    return table.concat(parts, "; ")
end

local noted = {}
local function scanGroup()
    if not IsInGroup() then
        noted = {}
        local run = ns.LastRun()
        if run and not run.prompted and ns.db.settings.promptAfterRun and time() - (run.at or 0) < PROMPT_WINDOW
            and next(run.members) then
            run.prompted = true
            ns.Print(("Good group in %s? /sol run lists who you killed %s with, so you can vouch for them."):format(run.zone or "there", run.boss or "the boss"))
        end
        return
    end
    if not ns.db.settings.noteInGroup then return end
    for _, unit in ipairs(ns.GroupUnits()) do
        local key, display = ns.UnitKey(unit)
        if key and key ~= ns.playerKey and not noted[key] then
            local s = ns.Status(key)
            if s.good then
                noted[key] = true
                ns.Print(("|cff5fd35f%s|r is in your group: %s."):format(display, ns.Describe(s)))
            end
        end
    end
end
ns.On("GROUP_ROSTER_UPDATE", scanGroup)
ns.OnReady(scanGroup)

function ns.SlashCheck(rest)
    local key, display = ns.ResolvePlayer(rest)
    if not key then
        ns.Print("Usage: /sol check <name>, or target the player first.")
        return
    end
    local s = ns.Status(key)
    if s.good then
        ns.Print(display .. ": " .. ns.Describe(s) .. ".")
        if s.vouch and s.vouch.note then ns.Print("  Your note: " .. s.vouch.note) end
    elseif s.list or s.shared then
        ns.Print(("%s: %s, not enough to show yet."):format(display, s.list and ns.ListText(s.list) or ns.SharedText(s.shared, "vouched for")))
    else
        ns.Print("Nobody has vouched for " .. display .. " yet.")
    end
end

function ns.ApplyRemovals()
    local list = SummonersUnionList
    local removals = type(list) == "table" and type(list.unflag) == "table" and type(list.unflag.allies) == "table" and list.unflag.allies
    if not removals then return end
    local n = 0
    for key, at in pairs(removals) do
        local rec = ns.db.players[key]
        if rec and (rec.when or 0) <= (tonumber(at) or 0) and ns.Unvouch(key) then n = n + 1 end
    end
    if n > 0 then ns.Print(("Took back %d %s you removed in Union Hall."):format(n, n == 1 and "vouch" or "vouches")) end
end
ns.OnReady(function() ns.ApplyRemovals() end)
