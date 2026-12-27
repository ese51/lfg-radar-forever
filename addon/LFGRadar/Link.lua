-- Talks with OpenGroup, another addon that shares group listings between shards in hidden whispers.
-- Written for LFG Radar from OpenGroup's published message format (github.com/openmap-world/opengroup).
-- Only while "Also outside my guild" is on, it shares our name, level, class, shard, dungeons, roles and
-- group size, and, like OpenGroup, passes along what our LFG tool shows (leader, dungeons, group size,
-- open roles) to users on other shards: one sender per shard, every 90 seconds. It also says a hidden
-- hello to players we mouse over or see nearby, so the ones who run OpenGroup or LFG Radar find us.

local _, ns = ...
local Adapter = ns.Adapter
local Link = { peers = {}, listings = {}, queue = {}, helloAt = {}, answeredAt = {}, budget = {}, whispered = {}, delisted = {},
    listingSentAt = {}, claims = {}, partial = {}, digestSeq = 0, reportTurn = 0, nearQueue = {}, nearAsked = {} }
ns.Link = Link

local PEER_DAYS, MAX_PEERS = 7, 600
local LIVE = 1800              -- a peer heard within this many seconds gets our listing
local HELLO_AGAIN = 1800       -- seconds before the same name gets another hello
local ANSWER_GAP = 30
local REPEAT, PER_REPEAT, ON_DELIST = 90, 25, 40
local BURST, MAX_QUEUE = 8, 120
local SENDER_BURST = 20
local MAX_LISTINGS, MAX_AGE = 300, 300
local PER_X1 = 20
local STARTUP_HELLOS = 60
local NAME_LEN = 48
local ROLE_BIT = { TANK = 1, HEALER = 2, DAMAGER = 4 }
-- Passing along the LFG tool's groups (OpenGroup's F1 digest and R1 claim): its timings and limits.
local REPORT_EVERY, CLAIM_KEEP, REPORT_TARGETS, MAX_DIGEST, MAX_LEN, FINDER_KEEP = 90, 150, 8, 60, 250, 300
-- Hidden hellos to players nearby: one every 2 seconds, at most 30 waiting, each name once a session.
local NEAR_EVERY, NEAR_MAX = 2, 30

local function base(name) return type(name) == "string" and (name:match("^([^%-]+)") or name) or name end

local function has(bits, bit) return bits % (bit * 2) >= bit end

local function int(text, low, high)
    if type(text) ~= "string" or not text:match("^%d+$") or #text > 10 then return nil end
    local n = tonumber(text)
    return n and n >= low and n <= high and n or nil
end

local function clean(text, len)
    if type(text) ~= "string" then return "" end
    text = text:gsub("[;|\r\n]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return #text > len and text:sub(1, len) or text
end

local function fields(text)
    local out = {}
    for field in (text .. ";"):gmatch("([^;]*);") do out[#out + 1] = field end
    return out
end

local function acts(text)
    local out = {}
    for id in (text or ""):gmatch("[^,]+") do
        local n = int(id, 1, 999999)
        if not n then return nil end
        if #out < 20 then out[#out + 1] = n end
    end
    return out
end

-- Our shared settings: both "Share my listing" and "Also outside my guild".
function Link:On()
    local db = self.core and self.core.db
    return db and db.share and db.shareRealm and not Adapter.OpenGroupLoaded()
end

local function canSend()
    return not Adapter.IsRestricted() and not Adapter.InInstance()
end

function Link:Init(core)
    self.core = core
    core.db.ogPeers = core.db.ogPeers or {}
    self.saved = core.db.ogPeers
    local now = time()
    for name, peer in pairs(self.saved) do -- older versions could save our own name
        if type(peer) ~= "table" or not peer.seen or now - peer.seen > PEER_DAYS * 86400 or Adapter.IsMe(name) then self.saved[name] = nil end
    end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(REPORT_EVERY, function() self:Report() end) end
    Adapter.FilterSystem(function(_, _, message)
        local name = Adapter.OfflineName(message)
        local at = name and (self.whispered[name] or self.whispered[Adapter.Short(name) or ""])
        return at and GetTime() - at < 5 or false
    end)
end

-- Sending -----------------------------------------------------------------------------------

-- Hellos give way first when the queue is full; delists and answers go ahead of them.
function Link:Send(name, text)
    if Adapter.IsIgnored(Adapter.Short(name) or name) then return end
    local urgent = text:sub(1, 2) ~= "H1"
    if #self.queue >= MAX_QUEUE then
        local dropped = false
        for i = #self.queue, 1, -1 do
            if self.queue[i].text:sub(1, 2) == "H1" then table.remove(self.queue, i); dropped = true; break end
        end
        if not dropped and urgent then -- then an older listing, which the next repeat sends again anyway
            for i = #self.queue, 1, -1 do
                if self.queue[i].text:sub(1, 3) == "L1;" then table.remove(self.queue, i); dropped = true; break end
            end
        end
        if not dropped then return end
    end
    if urgent then
        local at = 1
        while self.queue[at] and self.queue[at].text:sub(1, 2) ~= "H1" do at = at + 1 end
        table.insert(self.queue, at, { name = name, text = text })
    else
        self.queue[#self.queue + 1] = { name = name, text = text }
    end
    self:StartTicking()
end

-- Our listing to one peer, at most once per REPEAT seconds each.
function Link:SendListing(name, force)
    local text = self:ListingText()
    if not text then return end
    local at = self.listingSentAt[name]
    if not force and at and GetTime() - at < REPEAT then return end
    self.listingSentAt[name] = GetTime()
    self:Send(name, text)
end

function Link:StartTicking()
    if self.ticker then return end
    self.tokens = self.tokens or BURST
    self.ticker = C_Timer.NewTicker(1, function() self:Tick() end)
end

function Link:Drain()
    while self.queue[1] and self.tokens >= 1 do
        if not self:On() or not canSend() then self.queue = {}; return end
        local item = table.remove(self.queue, 1)
        if item.nearby and InCombatLockdown() then item = nil end -- a nearby hello waits for no fight: dropped
        self.tokens = self.tokens - (item and 1 or 0)
        if not item then return self:Drain() end
        if not Adapter.IsIgnored(Adapter.Short(item.name) or item.name) and Adapter.WhisperOG(item.name, item.text) then
            self.whispered[item.name] = GetTime()
            local short = Adapter.Short(item.name)
            if short then self.whispered[short] = GetTime() end
        end
    end
end

function Link:Tick()
    self.tokens = math.min(BURST, (self.tokens or BURST) + 1)
    self:Drain()
    if self:On() and canSend() then self:Repeat() end
    local now = GetTime()
    for name, at in pairs(self.whispered) do
        if now - at > 10 then self.whispered[name] = nil end
    end
    for leader, l in pairs(self.listings) do
        if now - l.got > MAX_AGE then self.listings[leader] = nil; self.changed = true end
    end
    if self.changed then
        self.changed = false
        self.core:QueueRedraw()
    end
    for name, at in pairs(self.delisted) do
        if now - at.at > MAX_AGE then self.delisted[name] = nil end
    end
    for name, b in pairs(self.budget) do
        if now - b.at > 60 then self.budget[name] = nil end
    end
    for name, at in pairs(self.answeredAt) do
        if now - at > ANSWER_GAP then self.answeredAt[name] = nil end
    end
    for token, at in pairs(self.pings or {}) do
        if now - at > 60 then self.pings[token] = nil end
    end
    if Adapter.OpenGroupLoaded() and now - (self.readAt or 0) >= 10 and ns.UI:IsOpen() then -- OpenGroup's list may have changed
        self.readAt = now
        self.core:QueueRedraw()
    end
    local db = self.core.db
    local busy = self.own and self:On() or next(self.listings) or next(self.queue) or Adapter.OpenGroupLoaded() and db.share and db.shareRealm
    if not busy then self.ticker:Cancel(); self.ticker = nil end
end

local function shardText(self) return self.core:Shard() or 0 end

function Link:Hello(name, force)
    if not self:On() or not name or name == "" or Adapter.IsMe(name) or Adapter.IsIgnored(Adapter.Short(name) or name) then return end
    local now = GetTime()
    if not force and self.helloAt[name] and now - self.helloAt[name] < HELLO_AGAIN then return end
    self.helloAt[name] = now
    self:Send(name, string.format("H1;%d;%d;;LFGRadar-%s", shardText(self), UnitLevel("player") or 0, self.core.version or "?"))
end

-- Says hello to saved peers and to the people we know who are online.
function Link:Greet()
    if Adapter.OpenGroupLoaded() then self:StartTicking() end
    for name in pairs(self.saved) do -- our name may not have been known at login
        if Adapter.IsMe(name) then self.saved[name] = nil end
    end
    if not self:On() then return end
    local list = {}
    for name, peer in pairs(self.saved) do list[#list + 1] = { name = name, seen = peer.seen } end
    table.sort(list, function(a, b) return a.seen > b.seen end)
    for i = 1, math.min(#list, STARTUP_HELLOS) do self:Hello(list[i].name) end
    for _, name in ipairs(Adapter.OnlineContacts()) do self:Hello(name) end
end

-- Someone we whispered with, or who whispered us.
function Link:Contact(name)
    if self:On() and name and not self.peers[name] then self:Hello(name) end
end

local function needOf(own)
    local need = 0
    if own.size == 1 then
        for role, bit in pairs(ROLE_BIT) do if own.roles[role] then need = need + bit end end
    else
        local _, open = ns.Logic.OpenRoles(own.counts, own.size, own.slots or Adapter.Slots(own.activityIDs))
        for role, bit in pairs(ROLE_BIT) do
            if open[role] then need = need + bit end
        end
    end
    return need
end

function Link:ListingText()
    local own = self.own
    local me = Adapter.OwnName()
    if not own or not me then return nil end
    local ids = {}
    for i = 1, math.min(#own.activityIDs, 20) do ids[i] = tostring(own.activityIDs[i]) end
    return string.format("L1;%s;%d;%d;%d;%d;0;0;%s;%d;%d;%s;0;0;;", clean(me, NAME_LEN), self.core.db.ogSeq or 0,
        shardText(self), own.level or 0, own.size or 1, own.classFile or "", needOf(own), Adapter.ActivityCategory(own.activityIDs[1]),
        table.concat(ids, ","))
end

local function livePeers(self)
    local list, now = {}, GetTime()
    for name, peer in pairs(self.peers) do
        if now - peer.heardAt < LIVE then list[#list + 1] = { name = name, heardAt = peer.heardAt } end
    end
    table.sort(list, function(a, b) return a.heardAt > b.heardAt end)
    return list
end

-- Our listing changed (own: as Adapter.OwnListing gives it, nil when not listed).
function Link:Update(own)
    if not self:On() then self.own, self.ownKey = nil, nil; return end
    local key = own and table.concat(own.activityIDs, ",") .. "/" .. own.size .. "/" .. needOf(own)
    if key == self.ownKey then return end
    local db = self.core.db
    db.ogSeq = (db.ogSeq or 0) + 1
    local was = self.ownKey
    self.own, self.ownKey, self.repeatAt, self.next, self.listingSentAt = own, key, nil, 1, {}
    for i = #self.queue, 1, -1 do -- an older listing still waiting is out of date
        if self.queue[i].text:sub(1, 3) == "L1;" then table.remove(self.queue, i) end
    end
    if not self:On() then return end
    if not own and was then
        local text = string.format("U1;%s;%d", clean(Adapter.OwnName() or "", NAME_LEN), db.ogSeq)
        for i, peer in ipairs(livePeers(self)) do
            if i > ON_DELIST then break end
            self:Send(peer.name, text)
        end
    end
    self:StartTicking()
end

-- While listed: our listing to the next PER_REPEAT live peers every REPEAT seconds, in turn.
function Link:Repeat()
    local text = self:ListingText()
    if not text or self.repeatAt and GetTime() - self.repeatAt < REPEAT then return end
    self.repeatAt = GetTime()
    local live = livePeers(self)
    if #live == 0 then return end
    local start = self.next or 1
    if start > #live then start = 1 end
    for i = start, math.min(#live, start + PER_REPEAT - 1) do self:SendListing(live[i].name, true) end
    self.next = start + PER_REPEAT
end

-- Receiving ---------------------------------------------------------------------------------

local function spend(self, sender)
    local now, b = GetTime(), self.budget[sender]
    if not b then b = { tokens = SENDER_BURST, at = now }; self.budget[sender] = b end
    b.tokens = math.min(SENDER_BURST, b.tokens + (now - b.at)); b.at = now
    if b.tokens < 1 then return false end
    b.tokens = b.tokens - 1
    return true
end

function Link:NotePeer(sender, shard)
    local peer = self.peers[sender] or {}
    peer.heardAt, peer.shard = GetTime(), shard and shard > 0 and shard or peer.shard
    self.peers[sender] = peer
    local new = self.saved[sender] == nil
    self.saved[sender] = { seen = time(), shard = peer.shard }
    if new then
        local count, oldest = 0, nil
        for name, p in pairs(self.saved) do
            count = count + 1
            if not oldest or p.seen < self.saved[oldest].seen then oldest = name end
        end
        if count > MAX_PEERS then self.saved[oldest] = nil end
    end
    -- Only a shard they said just now counts as hearing them there; an old one is not refreshed.
    if shard and shard > 0 then ns.Peers:NoteShard(shard, sender, "og") end
end

local function store(self, l)
    l.key = base(l.leader) -- one row per player, however the name was written
    local held, gone = self.listings[l.key], self.delisted[l.key]
    if gone and GetTime() - gone.at < MAX_AGE and l.seq <= gone.seq and not l.fromFinder then return end
    -- the leader's own word beats a passed-on one, and any listing beats a Group Finder digest line
    if held and not held.passedOn and l.passedOn and GetTime() - held.got < MAX_AGE then return end
    if held and l.fromFinder and not held.fromFinder and GetTime() - held.got < MAX_AGE then return end
    if held and not l.passedOn and not held.passedOn and l.seq < held.seq then return end
    if not held then
        local count, oldest = 0, nil
        for name, x in pairs(self.listings) do
            count = count + 1
            if not oldest or x.got < self.listings[oldest].got then oldest = name end
        end
        if count >= MAX_LISTINGS then self.listings[oldest] = nil end
    end
    self.listings[l.key] = l
    self.changed = true
    self:StartTicking()
end

local function readListing(f)
    local l = {
        leader = clean(f[2], NAME_LEN), seq = int(f[3], 0, 2 ^ 31), shard = int(f[4], 0, 99999), level = int(f[5], 0, 200),
        size = int(f[6], 1, 40), age = int(f[7], 0, 86400), hops = int(f[8], 0, 10), classFile = clean(f[9], 12):upper(),
        need = int(f[10], 0, 7), acts = acts(f[12]),
    }
    if not int(f[11], 0, 99999) or not int(f[13], 0, 2 ^ 31) or not int(f[14], 0, 10000000) then return nil end
    if l.leader == "" or l.leader:find("[,:/]") or not (l.seq and l.shard and l.level and l.size and l.age and l.hops and l.need and l.acts) then return nil end
    if #l.acts == 0 or l.age > MAX_AGE or not l.classFile:match("^%u+$") then return nil end
    return l
end

-- An addon message on the OpenGroup prefix. Returns true if the list changed.
function Link:Receive(text, sender)
    if not self:On() or #text > 255 or Adapter.IsIgnored(sender) then return false end
    if not spend(self, sender) then return false end
    local f = fields(text)
    local kind = f[1]
    if kind == "H1" or kind == "A1" then
        local shard, level = int(f[2], 0, 99999), int(f[3], 0, 200)
        if not shard or not level then return false end
        self:NotePeer(sender, shard)
        self.helloAt[sender] = self.helloAt[sender] or GetTime()
        if kind == "H1" then
            if self.answeredAt[sender] and GetTime() - self.answeredAt[sender] < ANSWER_GAP then return false end
            self.answeredAt[sender] = GetTime()
            self:Send(sender, string.format("A1;%d;%d;;LFGRadar-%s", shardText(self), UnitLevel("player") or 0, self.core.version or "?"))
        end
        self:SendListing(sender)
    elseif kind == "P1" then
        local token = clean(f[2], 16)
        if token == "" then return false end
        self:Send(sender, string.format("Q1;%s;%d", token, shardText(self)))
    elseif kind == "Q1" then
        local token, shard = clean(f[2], 16), int(f[3], 0, 99999)
        if not shard then return false end
        self:NotePeer(sender, shard)
        local ping = self.pings and self.pings[token]
        if ping then
            self.pings[token] = nil
            if self.onPong then self.onPong(Adapter.Short(sender) or sender, shard, GetTime() - ping) end
        end
    elseif kind == "X1" then
        if self.peers[sender] then self.peers[sender].heardAt = GetTime() end
        local sent = 0
        for entry in (f[2] or ""):gmatch("[^,]+") do
            if sent >= PER_X1 then break end
            local name = entry:match("^([^:]+):%d+$")
            name = name and clean(name, NAME_LEN)
            if name and name ~= "" and not self.peers[name] and not Adapter.IsMe(name) then
                self:Hello(name); sent = sent + 1
            end
        end
    elseif kind == "L1" then
        local l = readListing(f)
        if not l then return false end
        self:NotePeer(sender, l.hops == 0 and l.shard or nil)
        if l.hops == 0 then l.leader = sender end
        if Adapter.IsMe(l.leader) or Adapter.IsIgnored(l.leader) then return false end
        l.passedOn, l.got, l.via = l.hops > 0, GetTime() - l.age, Adapter.Short(sender) or sender
        store(self, l)
        return true
    elseif kind == "U1" then
        local leader, seq = clean(f[2], NAME_LEN), int(f[3], 0, 2 ^ 31)
        if leader == "" or not seq then return false end
        -- only the leader takes back their own listing; a passed-on delist only clears passed-on rows
        local key = base(leader)
        local held = self.listings[key]
        local direct = key == base(sender)
        if direct then
            local gone = self.delisted[key]
            if not gone or seq > gone.seq then self.delisted[key] = { seq = seq, at = GetTime() } end
        end
        if held and (direct or held.passedOn) and seq >= held.seq then
            self.listings[key] = nil
            return true
        end
    elseif kind == "F1" then
        local shard, digest, part, parts = int(f[2], 0, 99999), int(f[3], 0, 2 ^ 31), int(f[4], 1, 99), int(f[5], 1, 99)
        if not (shard and digest and part and parts and part <= parts) then return false end
        if self.peers[sender] then self.peers[sender].heardAt = GetTime() end
        if shard == (self.core:Shard() or -1) then return false end -- our own shard's groups we see ourselves
        local via = Adapter.Short(sender) or sender
        local pend = self.partial[via]
        if not pend or pend.digest ~= digest then pend = { digest = digest, seen = {}, parts = {} }; self.partial[via] = pend end
        pend.parts[part] = true
        -- OpenGroup 0.6.3: the other activities, "index:act.act" after the items
        local more = {}
        for entry in (f[7] or ""):gmatch("[^,]+") do
            local k, list = entry:match("^(%d+):([%d%.]+)$")
            if k then
                more[tonumber(k)] = {}
                for id in list:gmatch("%d+") do
                    local n = int(id, 1, 999999)
                    if n and #more[tonumber(k)] < 3 then table.insert(more[tonumber(k)], n) end
                end
            end
        end
        local index = 0
        local any = false
        for item in (f[6] or ""):gmatch("[^,]+") do
            index = index + 1
            local name, act, size, need, age = item:match("^([^/]+)/(%d+)/(%d+)/(%d+)/(%d+)$")
            name = name and clean(name, NAME_LEN)
            act, size, need, age = int(act, 1, 999999), int(size, 1, 40), int(need, 0, 7), int(age, 0, 86400)
            if name and name ~= "" and act and size and need and age and age <= MAX_AGE and not Adapter.IsIgnored(name)
                and not Adapter.IsMe(name) then
                local ids = { act }
                for _, id in ipairs(more[index] or {}) do ids[#ids + 1] = id end
                store(self, { leader = name, seq = 0, shard = shard, level = 0, size = size, classFile = "", need = need, acts = ids,
                    passedOn = true, fromFinder = true, got = GetTime() - age, via = via, digest = digest })
                pend.seen[base(name)] = true
                any = true
            end
        end
        local complete = true
        for i = 1, parts do complete = complete and pend.parts[i] == true end
        if complete then -- the whole digest is in: what this sender no longer lists is gone
            for key, l in pairs(self.listings) do
                if l.fromFinder and l.via == via and not pend.seen[key] then self.listings[key] = nil; any = true end
            end
            self.partial[via] = nil
        end
        return any
    elseif kind == "R1" then -- someone on our shard passes along its groups: whoever sorts first does it
        local peer = self.peers[sender]
        if peer and peer.shard and peer.shard == self.core:Shard() and (f[3] or "fc"):find("f", 1, true) then
            self.claims[Adapter.Short(sender) or sender] = GetTime()
        end
    end
    return false
end

-- Passing along the LFG tool's groups -------------------------------------------------------

local function needBits(roles)
    local need = 0
    for role, bit in pairs(ROLE_BIT) do if roles[role] then need = need + bit end end
    return need
end

-- What our last search showed, fresh, without OpenGroup or LFG Radar users (their own listings travel).
function Link:DigestItems()
    local core = self.core
    if not core.refreshedAt or GetTime() - core.refreshedAt > FINDER_KEEP then return {} end
    local age, items = math.floor(GetTime() - core.refreshedAt), {}
    local function add(name, ids, size, need)
        name = clean(name, NAME_LEN):gsub("[,/]", "")
        if name == "" or Adapter.IsMe(name) or self.peers[name] or #items >= MAX_DIGEST then return end
        local held = self.listings[base(name)]
        if held and not held.fromFinder then return end
        items[#items + 1] = { leader = name, acts = ids, size = size, need = need }
    end
    for _, p in pairs(core.players or {}) do add(p.name, p.activityIDs, 1, needBits(p.roles or {})) end
    for _, g in pairs(core.listedGroups or {}) do
        local open = {}
        for role, missing in pairs(select(2, ns.Logic.OpenRoles(g.counts, g.size or 2, g.slots))) do open[role] = missing > 0 end
        add(g.leader or "", g.activityIDs, g.size or 2, needBits(open))
    end
    table.sort(items, function(a, b) return a.leader < b.leader end)
    for _, it in ipairs(items) do it.age = age end
    return items
end

-- OpenGroup's F1 digest: "leader/activity/size/need/age" items, the other activities (up to 3) after them.
function Link.DigestMessages(shard, digest, items)
    local head = string.format("F1;%d;%d;", shard, digest)
    local room, parts, part, len = MAX_LEN - #head - 10, {}, {}, 0
    for _, it in ipairs(items) do
        local acts = it.acts or {}
        local entry = string.format("%s/%d/%d/%d/%d", it.leader, acts[1] or 0, it.size, it.need, it.age)
        local more = {}
        for i = 2, math.min(#acts, 4) do more[#more + 1] = tostring(acts[i]) end
        local cost = #entry + 1 + (#more > 0 and #table.concat(more, ".") + 4 or 0)
        if #part > 0 and len + cost > room then parts[#parts + 1], part, len = part, {}, 0 end
        part[#part + 1] = { entry = entry, more = table.concat(more, ".") }
        len = len + cost
    end
    if #part > 0 or #parts == 0 then parts[#parts + 1] = part end
    local out = {}
    for i, p in ipairs(parts) do
        local entries, mores = {}, {}
        for k, e in ipairs(p) do
            entries[k] = e.entry
            if e.more ~= "" then mores[#mores + 1] = k .. ":" .. e.more end
        end
        out[i] = head .. i .. ";" .. #parts .. ";" .. table.concat(entries, ",") .. (#mores > 0 and ";" .. table.concat(mores, ",") or "")
    end
    return out
end

-- Every 90 seconds: our shard's groups to up to 8 users on other shards, unless someone on our shard
-- whose name sorts first already does it. Users on our shard hear that we do (R1), so they stand by.
function Link:Report()
    if not self:On() or not canSend() then return false end
    local mine = self.core:Shard()
    local me = Adapter.Short(Adapter.OwnName() or "")
    if not mine or mine <= 0 or not me then return false end
    local now = GetTime()
    if self.reportShard ~= mine then self.reportShard, self.claims = mine, {} end -- claims were for another shard
    for name, at in pairs(self.claims) do
        if now - at > CLAIM_KEEP then self.claims[name] = nil elseif name < me then return false end
    end
    local items = self:DigestItems()
    if #items == 0 then return false end
    local far, near = {}, {}
    for _, peer in ipairs(livePeers(self)) do
        local shard = self.peers[peer.name].shard
        if shard and shard > 0 then
            if shard ~= mine then far[#far + 1] = peer.name else near[#near + 1] = peer.name end
        end
    end
    if #far == 0 then return false end
    self.digestSeq = self.digestSeq + 1
    local messages = Link.DigestMessages(mine, self.digestSeq, items)
    table.sort(near) -- the claim first, so it is never crowded out
    for i = 1, math.min(10, #near) do self:Send(near[i], string.format("R1;%d;f", #items)) end
    -- whole digests only, and at most half the queue, so nothing else is pushed out
    local room = math.max(1, math.floor((MAX_QUEUE / 2 - #self.queue) / #messages))
    table.sort(far)
    for _ = 1, math.min(REPORT_TARGETS, #far, room) do
        self.reportTurn = self.reportTurn % #far + 1
        for _, text in ipairs(messages) do self:Send(far[self.reportTurn], text) end
    end
    return true
end

-- Players nearby ------------------------------------------------------------------------------

-- Someone we moused over or whose nameplate showed: a hidden hello, in turn, never in combat or instances.
function Link:NoteNearby(unit)
    if not self:On() or Adapter.InInstance() then return false end
    local name = Adapter.NearbyPlayer(unit)
    if not name or self.peers[name] or self.nearAsked[name] or Adapter.IsIgnored(Adapter.Short(name) or name) then return false end
    for _, queued in ipairs(self.nearQueue) do if queued == name then return false end end
    self.nearQueue[#self.nearQueue + 1] = name
    while #self.nearQueue > NEAR_MAX do table.remove(self.nearQueue, 1) end
    if not self.nearTicker and C_Timer and C_Timer.NewTicker then
        self.nearTicker = C_Timer.NewTicker(NEAR_EVERY, function() self:NearTick() end)
    end
    return true
end

function Link:NearTick()
    if InCombatLockdown() or not canSend() or not self:On() then return false end
    while self.nearQueue[1] do
        local name = table.remove(self.nearQueue, 1)
        if not self.peers[name] and not self.nearAsked[name] then
            self.nearAsked[name] = true
            self:Hello(name)
            local last = self.queue[#self.queue]
            if last and last.name == name then last.nearby = true end
            return true
        end
    end
    return false
end

-- Sends a ping to a few live peers; onPong(name, shard, seconds) hears each answer. Returns how many went.
function Link:Ping(onPong)
    if not self:On() or not canSend() then return 0 end
    self.pings, self.onPong = self.pings or {}, onPong
    local sent = 0
    for _, peer in ipairs(livePeers(self)) do
        if sent >= 5 then break end
        local token = tostring(math.random(100000, 999999))
        self.pings[token] = GetTime()
        self:Send(peer.name, "P1;" .. token)
        sent = sent + 1
    end
    return sent
end

-- Turned off: forget what OpenGroup players told us.
function Link:Off()
    self.queue, self.listings, self.ownKey, self.own = {}, {}, nil, nil
    self.core:QueueRedraw()
end

-- Listings in the shape Peers.heard holds, by leader name (as the LFG tool writes it).
-- From OpenGroup itself when it is installed, otherwise from what its players whispered us.
function Link:Heard()
    local out = {}
    if not (self.core and self.core.db.share and self.core.db.shareRealm) then return out end
    local source, now = self.listings, GetTime()
    if Adapter.OpenGroupLoaded() then
        source = {}
        for leader, l in pairs(Adapter.OpenGroupListings()) do -- OpenGroup keeps time() there, not GetTime()
            local age = type(l) == "table" and type(l.got) == "number" and time() - l.got
            if age and age >= 0 and age < MAX_AGE and type(l.acts) == "table" and type(leader) == "string" then
                source[leader] = { leader = leader, shard = l.shard, level = l.level, size = l.size, classFile = l.class,
                    need = l.need or 0, acts = l.acts, got = now - age, passedOn = (l.hops or 0) > 0 }
            end
        end
    end
    -- What LFG Radar users on other shards found when they refreshed, where we hold nothing newer.
    if source == self.listings then
        source = {}
        for leader, l in pairs(self.listings) do source[leader] = l end
    end
    for leader, r in pairs(ns.Peers and ns.Peers.results or {}) do
        if not source[leader] and r.shard ~= self.core:Shard() then -- what the leader or OpenGroup says comes first
            source[leader] = { leader = leader, shard = r.shard, level = 0, size = r.size, classFile = "", need = r.need, acts = r.acts,
                got = r.got, passedOn = true }
        end
    end
    -- What LayerCake users passed on, where nobody nearer told us: no shard number, but who is in and their roles.
    for leader, l in pairs(ns.LayerCake and ns.LayerCake:On() and ns.LayerCake.listings or {}) do
        if not source[leader] then
            source[leader] = { leader = leader, level = l.level or 0, size = l.size, classFile = l.classFile or "", need = 0,
                acts = { l.activity }, got = l.got, passedOn = true, layerCake = true, roles = l.roles, zone = l.zone,
                counts = l.size > 1 and { TANK = l.tanks, HEALER = l.healers, DAMAGER = l.dps } or nil }
        end
    end
    for leader, l in pairs(source) do
        local name = Adapter.Short(l.leader or leader)
        local need, size = l.need or 0, l.size or 1
        local listing = { activityIDs = l.acts, level = l.level or 0, classFile = l.classFile ~= "" and l.classFile or nil, size = size,
            shard = l.shard ~= 0 and l.shard or nil, og = true, passedOn = l.passedOn, classless = true, need = need }
        if l.layerCake then
            listing.og, listing.layerCake, listing.roles, listing.counts, listing.need = nil, true, l.roles, l.counts, nil
        elseif size == 1 then
            listing.roles = { TANK = has(need, 1), HEALER = has(need, 2), DAMAGER = has(need, 4) }
        else -- OpenGroup says which roles are wanted, not who is in: a guess from that
            local tank = has(need, 1) and 0 or 1
            local healer = has(need, 2) and 0 or 1
            listing.counts = { TANK = tank, HEALER = healer, DAMAGER = math.max(0, math.min(has(need, 4) and 2 or 3, size - tank - healer)) }
        end
        local entry = name and not Adapter.IsIgnored(name) and Adapter.PeerEntry(name, listing)
        if entry then
            entry.heardAt, entry.listedAt = l.got, l.got
            if l.layerCake then entry.peer, entry.layerCake, entry.zone = nil, true, l.zone end
            out[name] = entry
        end
    end
    return out
end

