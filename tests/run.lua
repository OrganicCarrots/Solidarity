package.path = "./tests/?.lua;" .. package.path
local M = require("wowmock")
local ADDON = "Solidarity"

local ns = {}
for line in io.lines(ADDON .. ".toc") do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then assert(loadfile(file))(ADDON, ns) end
end
M.Fire("ADDON_LOADED", ADDON)
M.Fire("PLAYER_LOGIN")

local passed, failed = 0, 0
local function test(name, fn)
    M.Advance(3600)
    M.Reset()
    ns.ResetShare()
    SolidarityDB = ns.ApplyDefaults({}, ns.DEFAULTS)
    ns.db = SolidarityDB
    SummonersUnionList = nil
    M.Fire("GROUP_ROSTER_UPDATE")
    M.sent, M.chat = {}, {}
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS  " .. name)
    else failed = failed + 1; print("FAIL  " .. name .. "\n      " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end
end
local function ok(v, what) if not v then error((what or "condition") .. " was false", 2) end end
local function chatHas(s)
    for _, m in ipairs(M.chat) do if m:find(s, 1, true) then return true end end
    return false
end

local function dungeonGroup()
    M.SetGroup({ { name = "Tanky", class = "WARRIOR", leader = true }, { name = "Healy", class = "PRIEST", guild = "Good Folk" },
        { name = "Buddy", class = "MAGE", guild = "The Union" } })
    M.Fire("GROUP_JOINED")
    M.Fire("GROUP_ROSTER_UPDATE")
    M.instanceName, M.instanceType = "Shadowfang Keep", "party"
end

local function killBoss(name) M.Fire("ENCOUNTER_END", 1, name or "Arugal", 1, 5, 1) end

test("a boss kill remembers the group minus you and your guildmates", function()
    dungeonGroup()
    killBoss()
    local run = ns.LastRun()
    ok(run, "run recorded")
    eq(run.zone, "Shadowfang Keep", "zone")
    eq(run.boss, "Arugal", "boss")
    ok(run.members["tanky-whitemane"], "stranger kept")
    ok(run.members["healy-whitemane"], "other guild kept")
    eq(run.members["buddy-whitemane"], nil, "guildmate left out")
    eq(run.members["mylock-whitemane"], nil, "self left out")
end)

test("a wipe or a kill outside an instance doesn't count", function()
    dungeonGroup()
    M.Fire("ENCOUNTER_END", 1, "Arugal", 1, 5, 0)
    eq(ns.LastRun(), nil, "wipe ignored")
    M.instanceType = "none"
    killBoss()
    eq(ns.LastRun(), nil, "open world ignored")
end)

test("later bosses in the same instance add to the run", function()
    dungeonGroup()
    killBoss("Rethilgore")
    M.Advance(600)
    M.SetGroup({ { name = "Tanky", class = "WARRIOR" }, { name = "Newbie", class = "ROGUE" } })
    killBoss("Arugal")
    local run = ns.LastRun()
    eq(run.boss, "Arugal", "latest boss")
    ok(run.members["healy-whitemane"] and run.members["newbie-whitemane"], "both kept")
end)

test("vouches use the boss each player was there for", function()
    dungeonGroup()
    killBoss("Rethilgore")
    local first = ns.LastRun().at
    M.Advance(600)
    M.SetGroup({ { name = "Tanky", class = "WARRIOR" }, { name = "Newbie", class = "ROGUE" } })
    killBoss("Arugal")
    local healy = ns.Vouch("healy-whitemane", { name = "Healy" }, true)
    eq(healy.boss, "Rethilgore", "healy boss")
    eq(healy.killAt, first, "healy time")
    local tanky = ns.Vouch("tanky-whitemane", { name = "Tanky" }, true)
    eq(tanky.boss, "Arugal", "tanky boss")
    eq(tanky.killAt, first + 600, "tanky time")
end)

test("vouching for someone from the run carries the kill and gets shared", function()
    dungeonGroup()
    killBoss()
    local rec = ns.Vouch("tanky-whitemane", { name = "Tanky" })
    eq(rec.boss, "Arugal", "boss")
    eq(rec.zone, "Shadowfang Keep", "zone")
    ok(rec.killAt, "kill time")
    eq(rec.region, "us", "region")
    M.Advance(5)
    local guild, party = 0, 0
    for _, m in ipairs(M.sent) do
        if m.prefix == "SOLIDARITY" and m.text:lower():find("~f~tanky-whitemane", 1, true) then
            if m.chatType == "GUILD" then guild = guild + 1 elseif m.chatType == "PARTY" then party = party + 1 end
        end
    end
    eq(guild, 1, "sent to guild")
    eq(party, 1, "sent to party")
end)

test("a hand vouch stays local", function()
    M.units.target = { name = "Randy", class = "DRUID" }
    ns.Slash("vouch Randy great healer")
    local rec = ns.db.players["randy-whitemane"]
    ok(rec, "vouched")
    eq(rec.killAt, nil, "no kill")
    eq(rec.note, "great healer", "note")
    eq(#M.sent, 0, "nothing sent")
    ok(chatHas("stays on your own list"), "told it stays local")
end)

test("guildmates and yourself can't be vouched for", function()
    dungeonGroup()
    ns.Slash("vouch Buddy")
    eq(ns.db.players["buddy-whitemane"], nil, "guildmate refused")
    ok(chatHas("Vouches are for strangers"), "explained")
    ns.Slash("vouch Mylock")
    eq(ns.db.players["mylock-whitemane"], nil, "self refused")
end)

test("taking a vouch back retracts it", function()
    dungeonGroup()
    killBoss()
    ns.Vouch("tanky-whitemane", { name = "Tanky" })
    M.sent = {}
    ok(ns.Unvouch("tanky-whitemane"), "removed")
    M.Advance(5)
    local retracts = 0
    for _, m in ipairs(M.sent) do if m.text:lower():find("~x~tanky-whitemane", 1, true) then retracts = retracts + 1 end end
    eq(retracts, 2, "retracted in guild and party")
end)

test("the last run tab vouches with one click and hides the button after", function()
    dungeonGroup()
    killBoss()
    local tab
    for _, t in ipairs(ns.hub.tabs) do if t.id == "lastrun" then tab = t end end
    local rows = tab.collect()
    eq(#rows, 2, "two strangers")
    eq(tab.button, "Vouch", "button label")
    local row = rows[1]
    ok(tab.removable(row), "button shown")
    tab.remove(row)
    ok(ns.db.players[row.key], "vouched")
    ok(not tab.removable(row), "button hidden")
end)

test("guild shares make a green check, group shares only a gray line", function()
    local text = "1~F~Tanky-Whitemane~" .. ns.Today() .. "~Shadowfang Keep"
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", text, "PARTY", "Stranger")
    local s = ns.Status("tanky-whitemane")
    ok(not s.good, "group share alone isn't a check")
    ok(s.shared and s.shared.group == 1, "group share kept")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", text, "GUILD", "Buddy")
    s = ns.Status("tanky-whitemane")
    ok(s.good, "guild share is a check")
    ok(ns.Describe(s):find("in your guild", 1, true), "described")
    M.units.target = { name = "Tanky" }
    local lines = ns.hub.unitLines("target")
    ok(lines and lines[1][1]:find("Solidarity", 1, true), "tooltip line")
end)

test("a retract only removes that sender's share", function()
    local text = "1~F~Tanky-Whitemane~" .. ns.Today() .. "~Shadowfang Keep"
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", text, "GUILD", "Buddy")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", text, "GUILD", "Pal")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~X~Tanky-Whitemane", "GUILD", "Pal")
    eq(ns.SharedFor("tanky-whitemane").guild, 1, "one left")
end)

test("sharing can be turned off", function()
    ns.SetSetting("shareGuild", false)
    ns.SetSetting("shareGroup", false)
    dungeonGroup()
    killBoss()
    M.sent = {}
    ns.Vouch("tanky-whitemane", { name = "Tanky" })
    eq(#M.sent, 0, "nothing sent")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Tanky-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Buddy")
    eq(ns.SharedFor("tanky-whitemane"), nil, "nothing stored")
end)

test("a query gets your boss-kill vouches back, once per cooldown", function()
    dungeonGroup()
    killBoss()
    ns.Vouch("tanky-whitemane", { name = "Tanky" })
    ns.Vouch("randy-whitemane", { name = "Randy" })
    M.Advance(10)
    M.sent = {}
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~Q~0", "GUILD", "Buddy")
    M.Advance(20)
    local n = 0
    for _, m in ipairs(M.sent) do if m.text:find("~F~", 1, true) then n = n + 1 end end
    eq(n, 1, "only the shareable vouch")
    M.sent = {}
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~Q~0", "GUILD", "Pal")
    M.Advance(20)
    eq(#M.sent, 0, "cooldown")
end)

test("bad messages are ignored", function()
    for _, text in ipairs({ "2~F~Tanky-Whitemane~1~x", "1~F~nodash~1~x", "1~Z~Tanky-Whitemane", "1~F~Tanky-Whitemane~99999999~x", "" }) do
        M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", text, "GUILD", "Buddy")
    end
    eq(next(ns.db.shared), nil, "nothing stored")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Tanky-Whitemane~" .. ns.Today() .. "~x", "WHISPER", "Buddy")
    eq(next(ns.db.shared), nil, "whispers ignored")
end)

test("leaving after a boss kill reminds you once", function()
    ns.SetSetting("shareGuild", false)
    dungeonGroup()
    killBoss()
    M.SetGroup(nil)
    M.Fire("GROUP_ROSTER_UPDATE")
    ok(chatHas("/sol run"), "reminded")
    M.chat = {}
    M.Fire("GROUP_ROSTER_UPDATE")
    ok(not chatHas("/sol run"), "only once")
end)

test("allies in your group get a note", function()
    ns.db.players["tanky-whitemane"] = { name = "Tanky", source = "you", when = time() }
    dungeonGroup()
    ok(chatHas("Tanky"), "noted")
end)

test("the union list counts only listed allies", function()
    SummonersUnionList = { regions = { us = { players = {
        ["tanky-whitemane"] = { name = "Tanky", allies = 1 },
        ["healy-whitemane"] = { name = "Healy", allies = 3, alliesListed = true },
    } } } }
    ok(not ns.Status("tanky-whitemane").good, "below threshold")
    ok(ns.Status("healy-whitemane").good, "listed")
    SummonersUnionList.regions = { eu = SummonersUnionList.regions.us }
    ok(not ns.Status("healy-whitemane").good, "other region ignored")
end)

test("Union Hall removals take vouches back", function()
    ns.db.players["tanky-whitemane"] = { name = "Tanky", source = "you", when = time() - 100 }
    ns.db.players["randy-whitemane"] = { name = "Randy", source = "you", when = time() + 100 }
    SummonersUnionList = { unflag = { allies = { ["tanky-whitemane"] = time(), ["randy-whitemane"] = time() } } }
    ns.ApplyRemovals()
    eq(ns.db.players["tanky-whitemane"], nil, "removed")
    ok(ns.db.players["randy-whitemane"], "newer vouch kept")
end)

test("menu offers vouch, then take back", function()
    dungeonGroup()
    local items = ns.hub.menu({ unit = "party1" })
    ok(items and items[1][1]:find("Vouch for", 1, true), "vouch offered")
    items[1][2]()
    items = ns.hub.menu({ unit = "party1" })
    ok(items[1][1]:find("Take back", 1, true), "take back offered")
    eq(ns.hub.menu({ unit = "party3" }), nil, "no vouch for guildmate")
end)

test("hub shows three tabs and the window opens", function()
    eq(#ns.hub.tabs, 3, "tabs")
    ns.Slash("")
    ok(UnionHubFrame and UnionHubFrame:IsShown(), "window shown")
    ns.Slash("run")
end)

test("old run is forgotten after a day", function()
    dungeonGroup()
    killBoss()
    M.Advance(25 * 3600)
    eq(ns.LastRun(), nil, "forgotten")
    local rec = ns.Vouch("tanky-whitemane", { name = "Tanky" }, true)
    eq(rec.killAt, nil, "no kill attached")
end)


local function ownRecords(n)
    for i = 1, n do
        ns.db.players["player" .. i .. "-whitemane"] = { name = "Player" .. i .. "-Whitemane", source = "you", when = time() - i, killAt = time() - i, itemName = "Shadowfang" }
    end
end
local function sentData()
    local n = 0
    for _, m in ipairs(M.sent) do if m.text:find("~F~", 1, true) then n = n + 1 end end
    return n
end

local function query(chatType, from, roll)
    local old = math.random
    math.random = function() return roll or 0 end
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~Q~0", chatType, from)
    math.random = old
end

test("catch-up replies go out one at a time", function()
    ownRecords(40)
    M.sent = {}
    query("GUILD", "Newbie", 0)
    M.Advance(2)
    eq(sentData(), 0, "waits a few seconds first")
    M.Advance(1)
    eq(sentData(), 1, "then the first one")
    M.Advance(1.2)
    eq(sentData(), 2, "then one per tick")
    M.Advance(12.1)
    eq(sentData(), 12, "steady pace")
    M.Advance(60)
    eq(sentData(), 40, "all of them get there")
    local seen = {}
    for _, m in ipairs(M.sent) do seen[m.text:match("~F~([^~]+)")] = true end
    eq(ns.Count(seen), 40, "each record once")
end)

test("guildmates wait a bit and only one of them answers a catch-up", function()
    ownRecords(3)
    M.sent = {}
    query("GUILD", "Newbie", 1)
    M.Advance(5)
    eq(sentData(), 0, "nobody answers right away")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Sneaky-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    M.Advance(30)
    eq(sentData(), 0, "someone else answered first, so we don't")
    ok(ns.SharedFor("sneaky-whitemane"), "their answer still counts")
    query("GUILD", "Another", 1)
    M.Advance(20)
    eq(sentData(), 3, "nobody beat us this time")
    M.sent = {}
    query("GUILD", "Third", 0)
    M.Advance(30)
    eq(#M.sent, 0, "one answer per channel every ten minutes")
    M.Advance(600)
    query("GUILD", "Fourth", 0)
    M.Advance(30)
    eq(sentData(), 3, "after the cooldown we answer again")
end)

test("a lot of guildmates hearing one query send one answer between them", function()
    ownRecords(2)
    local answered = 0
    for i = 1, 25 do
        ns.ResetShare()
        M.sent = {}
        query("GUILD", "Newbie", (i - 1) / 25)
        M.Advance(3 + 12 * (i - 1) / 25 - 0.5)
        if answered > 0 then M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Sneaky-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal") end
        M.Advance(60)
        if sentData() > 0 then answered = answered + 1 end
    end
    eq(answered, 1, "only the first one answers")
end)

test("someone flooding messages gets ignored for the session", function()
    for i = 1, 60 do
        M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Player" .. i .. "-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Spammer")
    end
    ok(ns.SharedFor("player60-whitemane"), "sixty in a minute is fine")
    eq(#M.chat, 0, "nothing said yet")
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Player61-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Spammer")
    eq(ns.SharedFor("player61-whitemane"), nil, "over the limit is dropped")
    eq(#M.chat, 1, "one line")
    ok(M.chat[1]:find("Ignoring Spammer-Whitemane: they sent more than 60 messages in a minute.", 1, true), "wording")
    M.Advance(120)
    M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Player62-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Spammer")
    eq(ns.SharedFor("player62-whitemane"), nil, "still ignored later")
    eq(#M.chat, 1, "said only once")
    eq(#M.sent, 0, "nobody gets messaged")
    for i = 1, 50 do
        M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Busy" .. i .. "-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    end
    M.Advance(60)
    for i = 51, 100 do
        M.Fire("CHAT_MSG_ADDON", "SOLIDARITY", "1~F~Busy" .. i .. "-Whitemane~" .. ns.Today() .. "~x", "GUILD", "Pal")
    end
    ok(ns.SharedFor("busy100-whitemane"), "a busy but normal sender is fine")
    eq(#M.chat, 1, "and not called out")
end)

test("protected units from the game are left alone instead of erroring", function()
    local secret = setmetatable({}, { __tostring = function() return "<secret>" end })
    local oldSecret, oldIsPlayer, oldExists = issecretvalue, UnitIsPlayer, UnitExists
    issecretvalue = function(v) return v == secret end
    UnitIsPlayer = function(u) if u == secret then error("Secret values are only allowed during untainted execution") end return oldIsPlayer(u) end
    UnitExists = function(u) if u == secret then error("Secret values are only allowed during untainted execution") end return oldExists(u) end
    local okKey, key = pcall(ns.UnitKey, secret)
    issecretvalue, UnitIsPlayer, UnitExists = oldSecret, oldIsPlayer, oldExists
    ok(okKey, "UnitKey didn't error")
    eq(key, nil, "no key for a protected unit")
end)

test("other addons get side tabs, an All view and a search box", function()
    local function fake(id, title, short, order, specs, summary)
        local list = {}
        for i, spec in ipairs(specs) do
            local t = { id = id .. i, label = spec[1], group = spec[2], items = { { name = spec[1] .. " Guy" } } }
            t.collect = function() return t.items end
            t.text = function(r) return r.name, "did a thing", "today" end
            t.remove = function(r)
                t.removed = r.name
                t.items = {}
            end
            list[i] = t
        end
        return { id = id, title = title, short = short, order = order, tabs = list, summary = function() return summary end }
    end
    local a, b = fake("sutest", "The Summoners Union", "SU", 10, { { "All" }, { "Players", "warn" }, { "Guilds", "warn" }, { "Community", "warn" }, { "Union list", "warn" } }, "Your flags: 1"), fake("scabtest", "The Scab List", "Scab", 20, { { "Your scabs", "warn" }, { "Scab list", "warn" } }, "Scabs: 3")
    UnionHub:Register(a)
    UnionHub:Register(b)
    if not UnionHub.frame then UnionHub:Toggle() end
    local frame, rows, tabs = UnionHub:Window()
    if not frame:IsShown() then frame:Show() end
    frame.search:SetText("")
    local sides = UnionHub.sideTabs
    local function click(btn) btn.scripts.OnClick(btn) end
    local function shown(set, axis)
        local out = {}
        for _, btn in pairs(set) do if btn.shown then out[#out + 1] = btn end end
        table.sort(out, function(x, y) return x.point[axis] < y.point[axis] end)
        return out
    end
    local function labels()
        local out = {}
        for i, btn in ipairs(shown(tabs, 2)) do out[i] = btn.text end
        return table.concat(out, ",")
    end
    local function names(m)
        local out = {}
        for i, t in ipairs(m.tabs) do out[i] = t.label end
        return table.concat(out, ",")
    end
    local function visible()
        local out = {}
        for _, row in ipairs(rows) do if row.shown then out[#out + 1] = row end end
        return out
    end
    local function find(name)
        for _, row in ipairs(visible()) do if row.name.text == name then return row end end
    end
    local function fits()
        for _, btn in ipairs(shown(tabs, 2)) do
            ok(btn.w >= btn:GetStringWidth() + 20, btn.text .. " fits its text")
            ok(btn.point[2] >= 0 and btn.point[2] + btn.w <= frame:GetWidth() - 18 - frame.search.w, btn.text .. " stays left of the search box")
            eq(btn.point[3], -30, btn.text .. " on the top row")
        end
        local left = frame:GetWidth()
        for _, btn in ipairs({ frame.options, unpack(frame.extra) }) do
            if btn.shown ~= false then left = math.min(left, frame:GetWidth() + btn.point[2] - btn.w) end
        end
        ok(16 + frame.summary.w <= left, "summary stops before the buttons")
        eq(frame:GetHeight(), 440, "same height as before")
        eq(rows[1].point[3], -60, "list where it was")
    end
    local warn
    for _, m in ipairs({ a, b }) do
        for _, t in ipairs(m.tabs) do if t.group == "warn" and not warn then warn = t end end
    end

    local side = shown(sides, 5)
    eq(#side, 4, "All plus one per addon")
    local tips = {}
    for i, btn in ipairs(side) do
        tips[5 - i] = btn.tip
        eq(btn.point[2], frame, "anchored to the window")
        eq(btn.point[3], "TOPRIGHT", "on the right side")
        eq(btn.point[4], 0, "flush with the window")
        eq(btn.point[5], -36 - (#side - i) * 46, "evenly spaced")
        ok(btn.w == 40 and btn.h == 40, "big icons")
        ok(btn.h - btn.point[5] <= frame:GetHeight(), "fits beside the window")
    end
    local want = { "All" }
    for _, m in ipairs(UnionHub.modules) do want[#want + 1] = m.title end
    eq(table.concat(tips, ","), table.concat(want, ","), "side tabs in order")

    for _, m in ipairs({ ns.hub, a, b }) do
        click(sides[m.id])
        eq(labels(), names(m), m.title .. " filters")
        eq(frame.summary.text, m.summary(), m.title .. " summary only")
        ok(sides[m.id].checked and not sides["@all"].checked, m.title .. " side tab checked")
        ok(tabs[UnionHub.tab].highlit and UnionHub:CurrentTab().module == m, m.title .. " filter highlighted")
        fits()
    end
    eq(find(b.tabs[1].label .. " Guy").what.text, "did a thing", "no tag outside All")

    click(sides["@all"])
    eq(labels(), "Everything,Warnings,Allies", "All filters")
    ok(sides["@all"].checked, "All checked")
    fits()
    local row = find(warn.label .. " Guy")
    ok(row, "own warnings in Everything")
    eq(row.what.text, "[" .. warn.module.short .. "] did a thing", "tagged with its addon")
    local function inAll(name)
        for _, e in ipairs(UnionHub:Entries(UnionHub:CurrentTab())) do
            if (e.def.text(e.item)) == name then return e end
        end
    end
    for _, m in ipairs({ a, b }) do
        for _, t in ipairs(m.tabs) do
            if t.group then
                ok(inAll(t.label .. " Guy"), t.label .. " shows in All")
            else
                ok(not inAll(t.label .. " Guy"), t.label .. " stays out of All")
            end
        end
    end
    click(tabs["@allies"])
    for _, r in ipairs(visible()) do ok(r.tabDef.group == "ally", "only allies") end
    click(tabs["@warnings"])
    for _, r in ipairs(visible()) do ok(r.tabDef.group == "warn", "only warnings") end
    row = find(warn.label .. " Guy")
    click(row.remove)
    eq(warn.removed, warn.label .. " Guy", "remove goes to the addon that owns the row")
    ok(not find(warn.label .. " Guy"), "gone from All")
    warn.items = { { name = "Sneaky Pete" }, { name = "Honest Abe" } }

    frame.search:SetText("PETE")
    frame.search.scripts.OnTextChanged(frame.search)
    eq(#visible(), 1, "search narrows All")
    eq(visible()[1].name.text, "Sneaky Pete", "case doesn't matter")
    click(sides[warn.module.id])
    click(tabs[warn.id])
    eq(#visible(), 1, "search applies to addon tabs too")
    frame.search:SetText("")
    frame.search.scripts.OnTextChanged(frame.search)
    eq(#visible(), 2, "clearing the search shows everything")

    click(tabs[b.tabs[2].id])
    click(sides["@all"])
    ok(tabs["@warnings"].highlit, "All remembers its filter")
    click(sides[b.id])
    ok(tabs[b.tabs[2].id].highlit and sides[b.id].checked, "addon remembers its filter")
    eq(visible()[1].name.text, b.tabs[2].label .. " Guy", "and shows it")

    UnionHub:Unregister(a.id)
    UnionHub:Unregister(b.id)
    eq(#shown(sides, 5), 0, "no side tabs alone")
    eq(labels(), names(ns.hub), "own filters again")
    fits()
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
