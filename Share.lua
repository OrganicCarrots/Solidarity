local _, ns = ...

local SEP = "~"
local PROTO = "1"
local MAX_LEN = 250
local REPLY_COOLDOWN = 600
local QUERY_COOLDOWN = 300
local SEND_INTERVAL = 1.2
local MAX_QUEUE = 100
local MAX_REPLY = 40
local MAX_PER_SENDER = 200
local KEEP_DAYS = 180
local FLOOD_PER_MINUTE = 60

local prefix = ns.SHARE_PREFIX
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(prefix) end

local function clean(s, n) return (tostring(s or ""):gsub("[~|\r\n]", " ")):sub(1, n or 48) end
local function dayOf(t) return math.floor((t or time()) / 86400) end

local function split(s)
    local out = {}
    for v in (s .. SEP):gmatch("(.-)" .. SEP) do out[#out + 1] = v end
    return out
end

local function display(key, rec)
    local name = rec and rec.name
    if name and name:find("-", 1, true) then return clean(name, 64) end
    return clean(key, 64)
end

function ns.EncodeShare(key, rec)
    return table.concat({ PROTO, "F", display(key, rec), tostring(dayOf(rec.when)), clean(ns.ShareDetail(rec), 80) }, SEP)
end

function ns.EncodeRetract(key, rec)
    return table.concat({ PROTO, "X", display(key, rec) }, SEP)
end

function ns.EncodeQuery(since) return table.concat({ PROTO, "Q", tostring(since or 0) }, SEP) end

function ns.DecodeShare(text)
    text = tostring(text or "")
    if text:sub(1, #PROTO + 1) ~= PROTO .. SEP then return nil end
    local f = split(text:sub(#PROTO + 2))
    local t = f[1]
    if t == "Q" then return { type = "Q", since = math.floor(tonumber(f[2]) or 0) } end
    if t ~= "F" and t ~= "X" then return nil end
    local id = f[2] or ""
    if not id:find("^[^%-]+%-[^%-]*$") then return nil end
    local key, name = ns.PlayerKey(id)
    if not key then return nil end
    local m = { type = t, key = key, name = name }
    if t == "F" then
        local today = ns.Today()
        m.day = math.floor(tonumber(f[3]) or today)
        if m.day > today + 1 or m.day < today - KEEP_DAYS then return nil end
        m.detail = (f[4] and f[4] ~= "") and f[4] or nil
    end
    return m
end

local queue, ticker = {}, nil
local function pump()
    local item = table.remove(queue, 1)
    if not item then
        if ticker then ticker:Cancel() end
        ticker = nil
        return
    end
    pcall(C_ChatInfo.SendAddonMessage, prefix, item.text, item.chatType, item.target)
end

local function send(text, chatType, target)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage or #text > MAX_LEN then return end
    if #queue >= MAX_QUEUE then return end
    queue[#queue + 1] = { text = text, chatType = chatType, target = target }
    if not ticker then
        pump()
        ticker = C_Timer.NewTicker(SEND_INTERVAL, pump)
    end
end

local function groupChannel()
    if IsInRaid() then return "RAID" end
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInGroup() then return "PARTY" end
end

local function channels()
    local out = {}
    local s = ns.db.settings
    if s.shareGuild and IsInGuild() then out[#out + 1] = "GUILD" end
    local g = s.shareGroup and groupChannel()
    if g then out[#out + 1] = g end
    return out
end

function ns.Broadcast(text)
    for _, ch in ipairs(channels()) do send(text, ch) end
end

local shared = function()
    ns.db.shared = ns.db.shared or {}
    return ns.db.shared
end

local function store(m, from, source)
    local all = shared()
    if m.type == "X" then
        local rec = all[m.key]
        if rec and rec[from] then
            rec[from] = nil
            if not next(rec) then all[m.key] = nil end
            ns.Fire("FLAGS_CHANGED")
        end
        return
    end
    local n = 0
    for _, by in pairs(all) do if by[from] then n = n + 1 end end
    local rec = all[m.key]
    if n >= MAX_PER_SENDER and not (rec and rec[from]) then return end
    all[m.key] = rec or {}
    local old = all[m.key][from]
    if old and old.source == "guild" and source == "group" then source = "guild" end
    all[m.key][from] = { day = m.day, detail = m.detail, source = source, name = m.name }
    ns.Fire("FLAGS_CHANGED")
end

local replied, asked, pending, rate, ignored = {}, {}, {}, {}, {}

local function sharingOn(chatType)
    local s = ns.db.settings
    if chatType == "GUILD" then return s.shareGuild and IsInGuild() end
    return s.shareGroup and groupChannel() == chatType
end

local function reply(chatType, since)
    if pending[chatType] then return end
    if replied[chatType] and time() - replied[chatType] < REPLY_COOLDOWN then return end
    local request = {}
    pending[chatType] = request
    C_Timer.After(3 + math.random() * 12, function()
        if pending[chatType] ~= request then return end
        pending[chatType] = nil
        if not sharingOn(chatType) then return end
        replied[chatType] = time()
        local list = {}
        for key, rec in pairs(ns.db.players) do
            if rec.source == "you" and ns.Shareable(rec) and dayOf(rec.when) >= (since or 0) then list[#list + 1] = { key = key, rec = rec } end
        end
        table.sort(list, function(a, b) return (a.rec.when or 0) > (b.rec.when or 0) end)
        for i = 1, math.min(#list, MAX_REPLY) do send(ns.EncodeShare(list[i].key, list[i].rec), chatType) end
    end)
end

local function tooMany(from)
    local now = time()
    local r = rate[from]
    if not r or now - r.start >= 60 then
        r = { start = now, n = 0 }
        rate[from] = r
    end
    r.n = r.n + 1
    return r.n > FLOOD_PER_MINUTE
end

function ns.ResetShare()
    if ticker then ticker:Cancel() end
    queue, ticker, replied, asked, pending, rate, ignored = {}, nil, {}, {}, {}, {}, {}
end

function ns.AskFor(chatType)
    local now = time()
    if asked[chatType] and now - asked[chatType] < QUERY_COOLDOWN then return end
    asked[chatType] = now
    send(ns.EncodeQuery(ns.Today() - KEEP_DAYS), chatType)
end

ns.On("CHAT_MSG_ADDON", function(p, text, chatType, sender)
    if p ~= prefix or ns.IsSecret(text) or ns.IsSecret(sender) or not sender then return end
    local from, who = ns.PlayerKey(sender)
    if not from or from == ns.playerKey or ignored[from] then return end
    if tooMany(from) then
        ignored[from] = true
        ns.Print(("Ignoring %s: they sent more than %d messages in a minute."):format(who, FLOOD_PER_MINUTE))
        return
    end
    local s = ns.db.settings
    local source
    if chatType == "GUILD" then
        if not s.shareGuild then return end
        source = "guild"
    elseif chatType == "PARTY" or chatType == "RAID" or chatType == "INSTANCE_CHAT" then
        if not s.shareGroup then return end
        source = "group"
    else
        return
    end
    local m = ns.DecodeShare(text)
    if not m then return end
    if m.type == "Q" then
        reply(chatType, m.since)
        return
    end
    if m.type == "F" then pending[chatType] = nil end
    if m.key == ns.playerKey then return end
    store(m, from, source)
end)

ns.Listen("FLAGS_CHANGED_OWN", function(key, rec, removed)
    if not rec or rec.source ~= "you" or not ns.Shareable(rec) then return end
    ns.Broadcast(removed and ns.EncodeRetract(key, rec) or ns.EncodeShare(key, rec))
end)

ns.On("GROUP_JOINED", function()
    if not ns.db.settings.shareGroup then return end
    local g = groupChannel()
    if g then ns.AskFor(g) end
end)

ns.OnReady(function()
    local all = shared()
    local cutoff = ns.Today() - KEEP_DAYS
    for key, by in pairs(all) do
        for from, r in pairs(by) do if (r.day or 0) < cutoff then by[from] = nil end end
        if not next(by) then all[key] = nil end
    end
    if ns.db.settings.shareGuild and IsInGuild() then C_Timer.After(15, function() ns.AskFor("GUILD") end) end
end)

function ns.SharedFor(key)
    local by = key and ns.db.shared and ns.db.shared[key]
    if not by then return nil end
    local out = { guild = 0, group = 0, list = {} }
    for from, r in pairs(by) do
        out[r.source] = (out[r.source] or 0) + 1
        out.list[#out.list + 1] = { from = from, day = r.day, detail = r.detail, source = r.source }
    end
    table.sort(out.list, function(a, b) return (a.day or 0) > (b.day or 0) end)
    return out
end

function ns.SharedText(sh, word)
    local parts = {}
    if sh.guild > 0 then parts[#parts + 1] = ("%s by %s in your guild"):format(word, ns.Plural(sh.guild, "player")) end
    if sh.group > 0 then parts[#parts + 1] = ("%s by %s you grouped with"):format(word, ns.Plural(sh.group, "player")) end
    return table.concat(parts, ", ")
end
