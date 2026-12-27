-- LayerCake: another addon whose users pass on LFG listings between shards on a hidden channel.
-- LFG Radar only listens: it reads what LayerCake users pass on and never sends anything in LayerCake's format.
-- Our own code, written from a description of the messages: nothing is taken from LayerCake.
local _, ns = ...
local Adapter = ns.Adapter

local LayerCake = { listings = {}, modes = {}, heardFrom = {} }
ns.LayerCake = LayerCake

LayerCake.CHANNEL = "LCakebcn"
local GROUPS, CHECKIN = "LayerCakeGrp", "LayerCakeComms"
local KEEP = 15 * 60        -- a passed-on listing is dropped after this long, as LayerCake does
local MODE_KEEP = 10 * 60   -- a sender's realm rules, from its check-ins
local MAX_LISTINGS = 300

function LayerCake:Start(core)
    self.core = core
end

function LayerCake:On()
    local db = self.core and self.core.db
    return db and db.share and db.shareRealm and db.layerCake ~= false or false
end

-- LayerCake itself, when installed, is in the channel already and keeps its own data; we still only read.
function LayerCake.Installed() return type(_G.LayerCakeDB) == "table" end

function LayerCake.RegisterMessages()
    C_ChatInfo.RegisterAddonMessagePrefix(GROUPS)
    C_ChatInfo.RegisterAddonMessagePrefix(CHECKIN)
end

local function channelID()
    local id = GetChannelName(LayerCake.CHANNEL)
    return type(id) == "number" and id > 0 and id or nil
end

function LayerCake.InChannel() return channelID() ~= nil end

function LayerCake:Join()
    if not self:On() or channelID() or IsInInstance() or Adapter.IsRestricted() then return end
    JoinTemporaryChannel(LayerCake.CHANNEL)
end

function LayerCake:Leave()
    if LayerCake.Installed() then return end -- LayerCake's own channel: not ours to leave
    LeaveChannelByName(LayerCake.CHANNEL)
end

function LayerCake:SetOn(on)
    self.core.db.layerCake = on
    if on and self:On() then self:Join() else self.listings = {}; self:Leave() end
    self.core:QueueRedraw()
end

-- The channel's join and leave lines have no place in a chat window.
function LayerCake.IsNotice(channel, base)
    if Adapter.IsSecret(channel) or Adapter.IsSecret(base) then return false end
    local name = LayerCake.CHANNEL
    return base == name or channel == name or type(channel) == "string" and channel:match("^%d+%.%s*(.-)$") == name
end

local function short(name)
    return type(name) == "string" and Adapter.Short(name) or nil
end

local function number(text, low, high)
    local n = tonumber(text)
    if not n or n ~= math.floor(n) or n < low or n > high then return nil end
    return n
end

-- One listing: ten fields split by commas, empty when not known.
local function readListing(item)
    local f, i = {}, 0
    for field in (item .. ","):gmatch("([^,]*),") do i = i + 1; f[i] = field end
    if i ~= 10 then return nil end
    local leader = f[1]
    if leader == "" or #leader > 24 or leader:find("[%s|]") then return nil end
    local activity, size = number(f[2], 1, 999999), number(f[3], 1, 40)
    if not activity or not size then return nil end
    local l = { leader = leader, activity = activity, size = size,
        tanks = number(f[4], 0, 40) or 0, healers = number(f[5], 0, 40) or 0, dps = number(f[6], 0, 40) or 0,
        level = number(f[7], 1, 99), classFile = f[8]:match("^%u+$"), zone = f[10] ~= "" and #f[10] <= 60 and f[10] or nil }
    if size == 1 then
        local roles = f[9]
        l.roles = { TANK = roles:find("T", 1, true) ~= nil, HEALER = roles:find("H", 1, true) ~= nil, DAMAGER = roles:find("D", 1, true) ~= nil }
    end
    return l
end

-- An addon message: whether it is on LayerCake's prefixes, and whether what we show changed.
function LayerCake:Receive(prefix, text, distribution, sender)
    if prefix ~= GROUPS and prefix ~= CHECKIN then return false end
    return true, self:Read(prefix, text, distribution, sender)
end

function LayerCake:Read(prefix, text, distribution, sender)
    if not self:On() or Adapter.IsSecret(text) or Adapter.IsSecret(sender) or type(text) ~= "string" or #text > 255 then return false end
    if distribution ~= "CHANNEL" and distribution ~= "WHISPER" then return false end
    local from = short(sender)
    if not from or Adapter.IsMe(from) or Adapter.IsIgnored(from) then return false end
    local now = GetTime()
    if prefix == CHECKIN then
        local fields = {}
        for field in (text .. "~"):gmatch("([^~]*)~") do fields[#fields + 1] = field end
        if fields[1] == "PNG" then
            self.modes[from] = { mode = number(fields[8], 1, 99999), at = now }
            self.heardFrom[from] = now
        end
        return false
    end
    -- Listings only from senders whose realm rules we know are ours: on other rules nobody can group with us.
    local mine, theirs = Adapter.GameMode(), self.modes[from]
    if not theirs or now - theirs.at > MODE_KEEP then return false end
    if mine and theirs.mode ~= mine then return false end
    local kind, body = text:match("^(G[FX])~(.*)$")
    if not kind then return false end
    local changed = false
    if kind == "GX" then
        for leader in body:gmatch("[^;]+") do
            local held = self.listings[leader]
            if held and held.via == from then self.listings[leader] = nil; changed = true end
        end
        return changed
    end
    for item in body:gmatch("[^;]+") do
        local l = readListing(item)
        if l and not Adapter.IsMe(l.leader) and not Adapter.IsIgnored(l.leader) and C_LFGList.GetActivityInfoTable(l.activity) then
            local count = 0
            for _ in pairs(self.listings) do count = count + 1 end
            if self.listings[l.leader] or count < MAX_LISTINGS then
                l.got, l.via = now, from
                self.listings[l.leader] = l
                changed = true
            end
        end
    end
    self.heardFrom[from] = now
    return changed
end

function LayerCake:Prune(now)
    for leader, l in pairs(self.listings) do if now - l.got > KEEP then self.listings[leader] = nil end end
    for name, m in pairs(self.modes) do if now - m.at > MODE_KEEP then self.modes[name] = nil end end
    for name, at in pairs(self.heardFrom) do if now - at > KEEP then self.heardFrom[name] = nil end end
end

-- How many LayerCake users were heard lately.
function LayerCake:Users()
    local count, now = 0, GetTime()
    for _, at in pairs(self.heardFrom) do if now - at < KEEP then count = count + 1 end end
    return count
end
