-- LFG Radar users tell each other about their own LFG listing, in addon messages nobody sees in chat: to the
-- guild, and with realm sharing on, on a hidden channel every user joins.
-- Only what the listing already shows in the LFG tool is sent, and only while listed.
local _, ns = ...
local Adapter = ns.Adapter
local Peers = { heard = {}, shards = {}, results = {}, partial = {}, resultSeq = 0, lastSeq = {}, radarAt = {} } -- heard: [name] = player or group, as Adapter reads them from the LFG tool
-- shards: [shard] = { [name] = time heard }, for the LFG Radar users on each shard
ns.Peers = Peers

local HEARTBEAT = 90          -- seconds between repeats of an unchanged listing
local FORGET_AFTER = 240      -- seconds without a word before a listing is dropped
local SEND_GAP = 5
local HELLO_EVERY = 300       -- seconds between "this is my shard" messages, also when not listed
local HELLO_GAP = 30          -- the soonest another one goes out after the shard changed
local SHARD_FORGET = 900      -- seconds after which a user no longer counts for a shard
local MAX_IDS, MAX_HEARD = 20, 300
local LETTER = { { "TANK", "T" }, { "HEALER", "H" }, { "DAMAGER", "D" } }
-- A refresh's results, to LFG Radar users on other shards: "1R;shard;mode;seq;part;parts;name/act.act/size/need,..."
local RESULTS_GAP, RESULTS_KEEP, RESULTS_MAX, RESULTS_LEN = 30, 300, 40, 250

-- "1L;ids;level;class;roles;size;tanks;healers;dps", or "1X" when no longer listed. The sender's name comes from the game.
-- shard: our shard, or nil, as ";S48"; then mode, the game's rules, as ";M15".
function Peers.Encode(own, shard, mode)
    local ids, roles = {}, ""
    for i = 1, math.min(#own.activityIDs, MAX_IDS) do ids[i] = own.activityIDs[i] end
    for _, pair in ipairs(LETTER) do
        if own.roles[pair[1]] then roles = roles .. pair[2] end
    end
    local counts = own.counts
    return ("1L;%s;%d;%s;%s;%d;%d;%d;%d"):format(table.concat(ids, ","), own.level, own.classFile, roles,
        own.size, counts.TANK, counts.HEALER, counts.DAMAGER) .. (shard and ";S" .. shard or "") .. (mode and ";M" .. mode or "")
end

local function shardNumber(text)
    local n = tonumber(text)
    return n and n >= 1 and n <= 99999 and n or nil
end

-- Another player wrote this, so anything unexpected is refused. Returns nil if it is not a valid listing.
function Peers.Decode(text)
    local rest, m = text:match("^(.*);M(%d+)$")
    local mode = m and shardNumber(m)
    if rest then
        if not mode then return nil end
        text = rest
    end
    local body, s = text:match("^(.*);S(%d+)$")
    local shard = s and shardNumber(s)
    if body then
        if not shard then return nil end
        text = body
    end
    local ids, level, classFile, letters, size, tanks, healers, dps =
        text:match("^1L;([%d,]+);(%d%d?);(%u+);(T?H?D?);(%d%d?);(%d%d?);(%d%d?);(%d%d?)$")
    if not ids or not ("," .. ids):find("^,%d") or ids:find(",,", 1, true) or ids:find(",$") then return nil end
    level, size = tonumber(level), tonumber(size)
    local counts = { TANK = tonumber(tanks), HEALER = tonumber(healers), DAMAGER = tonumber(dps) }
    if level < 1 or size < 1 or size > 40 or counts.TANK + counts.HEALER + counts.DAMAGER > size then return nil end
    local activityIDs = {}
    for id in ids:gmatch("%d+") do
        if #id > 6 or #activityIDs >= MAX_IDS then return nil end
        activityIDs[#activityIDs + 1] = tonumber(id)
    end
    local roles = {}
    for _, pair in ipairs(LETTER) do roles[pair[1]] = letters:find(pair[2], 1, true) ~= nil end
    return { activityIDs = activityIDs, level = level, classFile = classFile, roles = roles, size = size, counts = counts,
        shard = shard, mode = mode }
end

function Peers:Start(core)
    self.core = core
    Adapter.RegisterMessages()
end

function Peers:SetOn(on)
    self.core.db.share = on
    if on then
        self:Update()
    else
        if self.lastText and Adapter.CanSend(self.core.db.shareRealm) then Adapter.Send("1X", self.core.db.shareRealm) end
        self.lastText, self.heard = nil, {}
        Adapter.LeaveNet()
        ns.LayerCake.listings = {}; ns.LayerCake:Leave()
        ns.Link:Off()
    end
    self.core:QueueRedraw()
    self.core:JoinChannels()
end

-- Heard only over the hidden channel lately, not from the guild.
local function realmOnly(entry, now)
    return not entry.guildAt or now - entry.guildAt > FORGET_AFTER
end

function Peers:SetRealm(on)
    local db = self.core.db
    if not on and db.share and self.lastText and Adapter.CanSend(true) then Adapter.Send("1X", true, true) end
    db.shareRealm = on
    if on then
        self.core:JoinChannels()
        ns.Link:Greet()
        self:Update()
    else
        Adapter.LeaveNet()
        ns.LayerCake.listings = {}; ns.LayerCake:Leave()
        ns.Link:Off()
        local now = GetTime()
        for name, entry in pairs(self.heard) do
            if realmOnly(entry, now) then self.heard[name] = nil end
        end
        self.core:QueueRedraw()
    end
end

-- The channel was just joined: tell the realm now instead of at the next repeat.
function Peers:Joined()
    self.force = true
    self:Update()
end

-- Sends our listing when it is new, changed, gone, or due for a repeat. Call it as often as needed.
function Peers:Update()
    local db = self.core.db
    if db.share and not Adapter.IsRestricted() then -- OpenGroup users are whispered: no guild or channel needed
        local own, readable = Adapter.OwnListing(self.core.members)
        if readable then ns.Link:Update(own) end
    end
    if not db.share or not Adapter.CanSend(db.shareRealm) then return end
    local own, readable = Adapter.OwnListing(self.core.members)
    if not readable then return end
    self:Hello()
    local text, now = own and Peers.Encode(own, self.core:Shard(), Adapter.GameMode()), GetTime()
    if self.lastText and now - self.sentAt > FORGET_AFTER then self.lastText = nil end -- the others dropped it by now
    if text or self.lastText then self.core:StartTicking() end -- for the next repeat, or to try again
    if text == self.lastText and not self.force and not (text and now - self.sentAt >= HEARTBEAT) then return end
    local wait = self.triedAt and self.triedAt + SEND_GAP - now or 0
    if wait > 0 then
        if not self.waiting then
            self.waiting = true
            C_Timer.After(wait, function()
                self.waiting = false
                self:Update()
            end)
        end
        return
    end
    self.triedAt = now
    if not text and not self.lastText then self.force = false return end -- nothing to say, nothing to take back
    local some, all = Adapter.Send(text or "1X", db.shareRealm)
    if all or text and some then -- a goodbye must reach everyone, or it is tried again
        self.lastText, self.sentAt, self.force = text, now, false
    end
end

-- Tells other users our shard now and then, listed or not, so each knows which shards have users.
-- Called from frequent events; sends at most every HELLO_EVERY seconds, or HELLO_GAP after a change.
function Peers:Hello()
    local db, shard, now = self.core.db, self.core:Shard(), GetTime()
    if not db.share or not shard or not Adapter.CanSend(db.shareRealm) or Adapter.InInstance() then return end
    local last = self.helloAt
    if last and (shard == self.helloShard and now - last < HELLO_EVERY or now - last < HELLO_GAP) then return end
    local mode = Adapter.GameMode()
    if Adapter.Send("1H;S" .. shard .. (mode and ";M" .. mode or ""), db.shareRealm) then self.helloAt, self.helloShard = now, shard end
end

local function noteShard(self, shard, name)
    if self ~= Peers then self = Peers end
    if not shard or shard < 1 then return end -- 0: the user's own addon does not know its shard
    self.shards[shard] = self.shards[shard] or {}
    self.shards[shard][name] = GetTime()
    for other, names in pairs(self.shards) do -- a user is on one shard at a time
        if other ~= shard then names[name] = nil end
    end
end

-- An OpenGroup user (or anyone else) heard on a shard.
function Peers:NoteShard(shard, name)
    noteShard(self, shard, name)
end

-- An LFG Radar user (not OpenGroup) heard in the last 15 minutes.
function Peers:IsRadarUser(name, now)
    local at = self.radarAt[name]
    return at and (now or GetTime()) - at <= SHARD_FORGET or false
end

-- { shard, users, radar, og, lastAt } for each shard heard from lately, lowest shard first.
-- users: everyone; radar: LFG Radar users; og: the rest (OpenGroup users).
function Peers:ShardList()
    local list, now = {}, GetTime()
    for shard, names in pairs(self.shards) do
        local users, radar, lastAt = 0, 0, 0
        for name, at in pairs(names) do
            if now - at > SHARD_FORGET then names[name] = nil
            else
                users, lastAt = users + 1, math.max(lastAt, at)
                if self:IsRadarUser(name, now) then radar = radar + 1 end
            end
        end
        if users > 0 then list[#list + 1] = { shard = shard, users = users, radar = radar, og = users - radar, lastAt = lastAt }
        else self.shards[shard] = nil end
    end
    table.sort(list, function(a, b) return a.shard < b.shard end)
    return list
end

-- How many other users were heard in the last 15 minutes. You are not counted, and nobody who stayed quiet.
-- { radar, radarMine, radarOther, radarUnknown, og, layerCake }
function Peers:UserCounts(myShard)
    local now, c = GetTime(), { radar = 0, radarMine = 0, radarOther = 0, radarUnknown = 0, og = 0, layerCake = 0 }
    local shardOf = {}
    for _, entry in ipairs(self:ShardList()) do
        c.og = c.og + entry.og
        for name in pairs(self.shards[entry.shard] or {}) do shardOf[name] = entry.shard end
    end
    for name in pairs(self.radarAt) do
        if self:IsRadarUser(name, now) then
            c.radar = c.radar + 1
            local shard = shardOf[name]
            if not shard then c.radarUnknown = c.radarUnknown + 1
            elseif shard == myShard then c.radarMine = c.radarMine + 1
            else c.radarOther = c.radarOther + 1 end
        end
    end
    local lc = ns.LayerCake
    c.layerCake = lc and lc:On() and lc:Users() or 0
    return c
end

-- A message from another user. viaNet: it came over the hidden channel. Returns true if the list changed.
function Peers:Receive(text, name, viaNet)
    local db = self.core.db
    if not db.share or viaNet and not db.shareRealm then return false end
    local before, now = self.heard[name], GetTime()
    local hello, helloMode = text:match("^1H;S(%d+)$"), nil
    if not hello then hello, helloMode = text:match("^1H;S(%d+);M(%d+)$") end
    local listing = not hello and Peers.Decode(text)
    local mode = hello and helloMode and shardNumber(helloMode) or listing and listing.mode
    if hello and helloMode and not mode then return false end
    local mine = Adapter.GameMode()
    -- Other rules (PvP, PvE, RP), or none said while ours are known: every version since 0.2.16 says them,
    -- so a message without them may be from players we could not whisper or group with.
    if mine and mode ~= mine then
        for _, names in pairs(self.shards) do names[name] = nil end
        if self.heard[name] then self.heard[name] = nil; return true end
        return false
    end
    self.radarAt[name] = now
    if hello then
        noteShard(self, shardNumber(hello), name)
        return false
    end
    if text:sub(1, 3) == "1R;" then return self:ReceiveResults(text, name) end
    if text == "1X" then
        -- Over the channel it only takes back what the channel told us: a guild member may still share in the guild.
        if not before or viaNet and not realmOnly(before, now) then return false end
        self.heard[name] = nil
        return true
    end
    local entry = listing and Adapter.PeerEntry(name, listing)
    if not entry then return false end
    noteShard(self, listing.shard, name)
    if not self.heard[name] then
        local count, oldest = 0, nil
        for other, heard in pairs(self.heard) do
            count = count + 1
            if realmOnly(heard, now) and (not oldest or heard.heardAt < self.heard[oldest].heardAt) then oldest = other end
        end
        if count >= MAX_HEARD then
            if viaNet or not oldest then return false end
            self.heard[oldest] = nil -- the guild comes first
        end
    end
    entry.guildAt = viaNet and before and before.guildAt or not viaNet and now or nil
    entry.heardAt = now
    self.heard[name] = entry
    return true
end

function Peers:Prune(now)
    for name, entry in pairs(self.heard) do
        if now - entry.heardAt > FORGET_AFTER then self.heard[name] = nil end
    end
    for name, r in pairs(self.results) do
        if now - r.got > RESULTS_KEEP then self.results[name] = nil end
    end
    for name, at in pairs(self.radarAt) do if now - at > SHARD_FORGET then self.radarAt[name] = nil end end
    for name, pend in pairs(self.partial) do if now - pend.at > 60 then self.partial[name] = nil end end
    for name, last in pairs(self.lastSeq) do if now - last.at > RESULTS_KEEP then self.lastSeq[name] = nil end end
end

-- Our refresh's results, once they are in, to LFG Radar users on other shards, so their lists update too.
-- At most every RESULTS_GAP seconds, and only when something changed or a minute and a half went by.
function Peers:ShareResults()
    local db, mine = self.core.db, self.core:Shard()
    if not (db.share and db.shareRealm) or not mine or mine <= 0 or Adapter.InInstance() or not Adapter.CanSend(true) then return false end
    local elsewhere, now = false, GetTime()
    self:ShardList() -- forgets users gone quiet
    for shard, names in pairs(self.shards) do
        for name in pairs(names) do -- LFG Radar users only: OpenGroup can't read these
            if shard ~= mine and self.radarAt[name] and now - self.radarAt[name] < SHARD_FORGET then elsewhere = true end
        end
    end
    if not elsewhere then return false end
    if self.resultsAt and now - self.resultsAt < RESULTS_GAP then return false end
    local items = {}
    for _, it in ipairs(ns.Link:DigestItems()) do
        if not self.heard[it.leader] and #items < RESULTS_MAX then
            local acts = {}
            for i = 1, math.min(#(it.acts or {}), 4) do acts[i] = tostring(it.acts[i]) end
            if #acts > 0 then items[#items + 1] = ("%s/%s/%d/%d"):format(it.leader, table.concat(acts, "."), it.size, it.need) end
        end
    end
    local body = table.concat(items, ",")
    if body == self.resultsBody and self.resultsAt and now - self.resultsAt < HEARTBEAT then return false end
    self.resultSeq = self.resultSeq + 1
    local head = ("1R;%d;%d;%d;"):format(mine, Adapter.GameMode() or 0, self.resultSeq)
    local parts, part = {}, {}
    for _, item in ipairs(items) do
        if #part > 0 and #head + 8 + #table.concat(part, ",") + 1 + #item > RESULTS_LEN then parts[#parts + 1], part = part, {} end
        part[#part + 1] = item
    end
    parts[#parts + 1] = part -- an empty list says "nothing listed any more"
    for i, p in ipairs(parts) do
        local text = head .. i .. ";" .. #parts .. ";" .. table.concat(p, ",")
        C_Timer.After((i - 1) * .5, function()
            if not (db.share and db.shareRealm) or not Adapter.CanSend(true) then return end -- turned off meanwhile
            local some = Adapter.Send(text, true)
            if not some then self.resultsBody = nil end -- not all got out: the next refresh tries again
        end)
    end
    self.resultsAt, self.resultsBody = now, body
    return true
end

-- Another user's refresh results. Kept per name, newest first; never touches our own refresh time.
function Peers:ReceiveResults(text, name)
    local shard, mode, seq, part, parts, list = text:match("^1R;(%d+);(%d+);(%d+);(%d+);(%d+);(.*)$")
    shard, mode, seq, part, parts = shardNumber(shard), tonumber(mode), tonumber(seq), tonumber(part), tonumber(parts)
    if not (shard and mode and seq and part and parts) or part < 1 or part > parts or parts > 20 then return false end
    local mine = Adapter.GameMode()
    if Adapter.IsIgnored(Adapter.Short(name) or name) then return false end
    if shard == self.core:Shard() or mine and mode ~= mine then return false end
    local now = GetTime()
    local last = self.lastSeq[name]
    -- an older search arriving late is dropped; a much lower number means they reloaded
    if last and seq <= last.seq and now - last.at < 60 then return false end
    local pend = self.partial[name]
    if not pend or pend.seq ~= seq then pend = { seq = seq, seen = {}, parts = {}, count = 0, at = now }; self.partial[name] = pend end
    if pend.parts[part] then return false end -- each part once
    local valid, total = {}, 0
    for item in list:gmatch("[^,]+") do
        total = total + 1
        local leader, acts, size, need = item:match("^([^/]+)/([%d%.]+)/(%d+)/(%d)$")
        size, need = tonumber(size), tonumber(need)
        if leader and #leader <= 48 and size and size >= 1 and size <= 40 and need <= 7 then valid[#valid + 1] = item end
    end
    if total > 0 and #valid == 0 or total > RESULTS_MAX then return false end -- garbled: it says nothing
    pend.parts[part] = true
    local changed = false
    for _, item in ipairs(valid) do
        local leader, acts, size, need = item:match("^([^/]+)/([%d%.]+)/(%d+)/(%d)$")
        size, need = tonumber(size), tonumber(need)
        if leader and #leader <= 48 and size and size >= 1 and size <= 40 and need <= 7 and not Adapter.IsMe(leader)
            and not Adapter.IsIgnored(leader) then
            local ids = {}
            for id in acts:gmatch("%d+") do if #id <= 6 and #ids < 4 then ids[#ids + 1] = tonumber(id) end end
            local held = self.results[leader]
            if #ids > 0 and (not held or held.via == name or held.got <= now) then
                self.results[leader] = { leader = leader, acts = ids, size = size, need = need, shard = shard, got = now, via = name }
                changed = true
            end
            if not pend.seen[leader] and pend.count < RESULTS_MAX then pend.seen[leader] = true; pend.count = pend.count + 1 end
        end
    end
    local complete = true
    for i = 1, parts do complete = complete and pend.parts[i] == true end
    if complete then -- what this sender's search no longer shows is gone
        for leader, r in pairs(self.results) do
            if r.via == name and not pend.seen[leader] then self.results[leader] = nil; changed = true end
        end
        self.partial[name] = nil
        self.lastSeq[name] = { seq = seq, at = now }
    end
    return changed
end
