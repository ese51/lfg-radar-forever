-- Shared mocked WoW client for regression tests and the offline renderer.
local DIR = "addon/LFGRadar/"
local Regions = dofile("tests/regions.lua")
local W
local function frame(...)
    return Regions.new(W, ...)
end

local function menu()
    return {
        CreateTitle = function() end,
        CreateCheckbox = function(self, label, selected, select)
            rawset(self, "order", rawget(self, "order") or {}); table.insert(self.order, label)
            self[label] = { selected = selected, select = select, SetEnabled = function(s, on) s.enabled = on end }; return self[label]
        end,
        CreateButton = function(self, label, click)
            self[label] = click or menu()
            return self[label]
        end,
        CreateDivider = function() end,
        CreateSwitch = function(self, label, isOn, setOn)
            rawset(self, "order", rawget(self, "order") or {}); table.insert(self.order, label)
            self[label] = { selected = isOn, select = setOn, switch = true }
        end,
        CreateAllCheckbox = function(self, label, selected, select)
            rawset(self, "order", rawget(self, "order") or {}); table.insert(self.order, label)
            self[label] = { selected = selected, select = select }; return self -- its items land beside it
        end,
        CreateRadio = function(self, label, selected, select, value)
            rawset(self, "order", rawget(self, "order") or {}); table.insert(self.order, label)
            self[label] = { selected = selected, select = select, value = value }
        end,
        SetScrollMode = function() end,
    }
end

local function fire(event, ...)
    local f = W.events[event]
    if f then f.scripts.OnEvent(f, event, ...) end
end
local function flush() local q = W.soon; W.soon = {}; for _, fn in ipairs(q) do fn() end end
local function advance(seconds)
    flush()
    W.now = W.now + seconds
    local due, rest = {}, {}
    for _, t in ipairs(W.timers) do table.insert(t.at <= W.now and due or rest, t) end
    W.timers = rest
    for _, t in ipairs(due) do t.fn() end
    for _, t in ipairs(W.tickers) do
        while not t.cancelled and t.next <= W.now do t.next = t.next + t.every; t.fn() end
    end
    flush()
end

local function boot(saved, options)
    options = options or {}
    local ns = {}
    W = { events = {}, soon = {}, timers = {}, now = 0, sounds = 0, flashes = 0, searches = {}, results = {},
        party = { { "Me", "DAMAGER" } }, locked = options.locked or false, tells = {}, nextID = 1, ns = ns, objects = {} }
    local G = _G
    G.LFGParentFrame = nil; W.listed = true
    G.LFGRadarDB, G.LFGRadarCharDB = saved and saved.db, saved and saved.char
    G.CreateFrame = frame
    G.UIParent = frame("Frame", "UIParent"); G.UIParent:SetSize(1280, 720)
    G.GameTooltip = frame("GameTooltip")
    G.MenuUtil = { CreateContextMenu = function(owner, populate)
        local root = menu()
        populate(owner, root)
        W.menu = root
        local open = frame("Frame"); open:Show(); open.Close = function(self) self:Hide() end
        W.menuFrame = open
        return open
    end }
    G.CreateColor = function(...) return { ... } end
    G.SlashCmdList = {}; G.UNKNOWN = "Unknown"; G.SOUNDKIT = { READY_CHECK = 1, MAP_PING = 2, RAID_WARNING = 3 }; G.RAID_CLASS_COLORS = {}
    G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    G.date = function() return "12:34" end; G.GetTime = function() return W.now end
    G.PlaySound = function() W.sounds = W.sounds + 1 end; G.FlashClientIcon = function() end
    G.C_Timer = { After = function(s, fn)
        if s == 0 then table.insert(W.soon, fn) else table.insert(W.timers, { at = W.now + s, fn = fn }) end end,
        NewTicker = function(s, fn)
            local t = { every = s, next = W.now + s, fn = fn }
            t.Cancel = function() t.cancelled = true end
            table.insert(W.tickers, t)
            return t
        end }
    W.tickers = {}; G.time = function() return 1700000000 + math.floor(W.now) end
    W.ignored = {}; G.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
    W.sent, W.sendResult, W.guild = {}, 0, true
    G.C_ChatInfo = { InChatMessagingLockdown = function() return W.locked end,
        RegisterAddonMessagePrefix = function(prefix) W.prefix = prefix end,
        SendAddonMessage = function(prefix, text, kind, target) table.insert(W.sent, { text = text, kind = kind, target = target, prefix = prefix }); return W.sendResult end }
    G.IsInGuild = function() return W.guild end
    G.InCombatLockdown = function() return W.inCombat end
    W.channels, W.joins, W.servers = { "General" }, {}, options.servers or { "General", "Trade", "LookingForGroup" }
    G.GetLocale = function() return options.locale or "enUS" end
    G.EnumerateServerChannels = function() return unpack(W.servers) end
    G.GetChannelList = function() local list = {}
        for i, name in ipairs(W.channels) do list[#list + 1] = i; list[#list + 1] = name; list[#list + 1] = false end; return unpack(list) end
    G.GetChannelName = function(name)
        if type(name) == "number" then local n = W.channels[name]; if not n then return 0 end return name, n, (W.instances or {})[name] or 0 end
        for i, n in ipairs(W.channels) do if n == name then return i end end return 0 end
    G.JoinPermanentChannel = function(name) W.joins[#W.joins + 1] = name; if not W.refuse then W.channels[#W.channels + 1] = name end end
    G.IsInInstance = function() return W.locked end
    G.Ambiguate = function(name) return (name:gsub("%-Home$", "")) end
    G.UnitName = function() if options.surname then return "Aria", "Dawnfield" end return "Me" end; G.UnitClass = function() return "Mage", "MAGE" end
    G.UnitIsGroupLeader = function() return not W.follower end
    G.LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage", PRIEST = "Priest", DRUID = "Druid", PALADIN = "Paladin" }
    G.GetPlayerInfoByGUID = function(guid) return guid, guid end
    G.SECRET = {}; G.issecretvalue = function(v) return v == SECRET end
    G.GetCVarBool = function() return false end; G.UnitLevel = function() return 58 end
    local acts = { [1] = { "Blackrock Depths", 52, 60 }, [2] = { "Stratholme", 55, 60 }, [3] = { "Deadmines", 15, 25 }, [4] = { "Molten Core", 60, 60, 40 } }
    G.C_LFGListRoles = { GetRoles = function() return W.ownRoles end,
        SetRoles = function(r) W.setRoles = r; W.ownRoles = r; return true end }
    G.C_LFGList = {
        HasActiveEntryInfo = function() return W.listed end,
        CreateListing = function(d) W.posted = { kind = "create", data = d }; return true end,
        UpdateListing = function(d) W.posted = { kind = "update", data = d }; return true end,
        RemoveListing = function() W.posted = { kind = "remove" } end,
        IsPlayerAuthenticatedForLFG = function() return not W.noAuth end,
        GetAvailableCategories = function() return W.raids and { 2, 114 } or { 2 } end,
        GetLfgCategoryInfo = function(id) return { name = id == 114 and "Raids" or "Dungeons" } end,
        GetAvailableActivities = function(cat) if cat == 114 then return { 4 } end return { 1, 2, 3 } end,
        GetActivityInfoTable = function(id) local a = acts[id]
            return a and { shortName = "", fullName = a[1], minLevelSuggestion = a[2], maxLevelSuggestion = a[3], categoryID = 2, maxNumPlayers = a[4] or 5 } end,
        GetActiveEntryInfo = function() if W.locked then return SECRET end return W.listed and W.entry and { activityIDs = W.entry } or nil end,
        Search = function(cat, _, _, languages, _, _, ids) table.insert(W.searches, { cat = cat, ids = ids, languages = languages }) end,
        GetAvailableLanguageSearchFilter = function() return { "enUS", "deDE", "frFR" } end,
        GetFilteredSearchResults = function() local ids = {}
            for id in pairs(W.results) do ids[#ids + 1] = id end; return #ids, ids end,
        GetSearchResultInfo = function(id) local r = W.results[id]
            if W.locked then return SECRET end
            return r and { leaderName = r.name, numMembers = r.n or 1, isDelisted = r.gone, hasSelf = r.me, activityIDs = r.acts or { 1 },
                comment = r.note or "", generalPlaystyle = r.style, newPlayerFriendly = r.new, age = r.age or 0 } end,
        GetSearchResultMemberCounts = function(id) local r = W.results[id]
            if W.locked then return SECRET end
            return { TANK = r.tanks or 0, HEALER = r.healers or 0, DAMAGER = r.dps or 0, NOROLE = 0 } end,
        GetSearchResultLeaderInfo = function(id) local r = W.results[id]
            if W.locked then return SECRET end
            return r.name and { name = r.name, areaName = r.zone, level = r.level or 58, className = r.class or "Druid", classFilename = r.classFile or "DRUID" } end,
        GetSearchResultPlayerInfo = function(id) local r = W.results[id]
            return { name = r.name, areaName = r.zone, level = r.level or 58, className = r.class or "Druid", classFilename = r.classFile or "DRUID",
                lfgRoles = { tank = r.t or false, healer = r.h or false, dps = r.d or false }, assignedRole = r.role } end,
    }
    G.hooksecurefunc = function(t, k, fn) if type(t) == "string" then t, k, fn = G, t, k end local o = t[k]; t[k] = function(...) o(...); fn(...) end end
    G.DeclineGroup = function() W.declined = true end; G.AcceptGroup = function() end
    W.overrides = {}
    G.ClearOverrideBindings = function() W.overrides = {} end
    G.SetOverrideBindingClick = function(_, _, key, button) W.overrides[key] = button end
    G.GetBindingKey = function(name) if name == "TOGGLEGROUPFINDER" then return "I" end end
    G.HideUIPanel = function(f) f:Hide() end
    G.IsInRaid = function() return false end; G.IsInGroup = function() return #W.party > 1 end
    G.GetNumGroupMembers = function() return #W.party end
    local function member(u) return W.party[u == "player" and 1 or tonumber(u:match("%d+")) + 1] end
    G.UnitExists = function(u) return member(u) ~= nil end
    G.UnitIsUnit = function(a, b) return a == b end
    G.GetUnitName = function(u) if W.locked then return SECRET end return member(u)[1] end
    G.UnitGroupRolesAssigned = function(u) if W.locked then return SECRET end return member(u)[2] end
    W.typed, W.invites, W.whos, W.friends, W.guildies, W.zone, W.printed = {}, {}, {}, {}, {}, "Orgrimmar", {}
    G.ChatFrameUtil = { SendTellWithMessage = function(n, text) table.insert(W.tells, n); table.insert(W.typed, text) end,
        OpenChat = function(text) W.chatBox = text end }
    G.Minimap = frame("Frame", "Minimap", G.UIParent); G.Minimap:SetSize(140, 140); G.Minimap:SetPoint("TOPRIGHT", G.UIParent, "TOPRIGHT", -20, -20)
    W.cursor = { 0, 0 }; G.GetCursorPosition = function() return W.cursor[1], W.cursor[2] end
    G.C_PartyInfo = { InviteUnit = function(n) table.insert(W.invites, n) end }
    G.UnitIsGroupAssistant = function() return false end
    G.C_FriendList = { SendWho = function(text) table.insert(W.whos, text) end,
        SetWhoToUi = function(on) W.whoToUi = on end, GetNumWhoResults = function() return #(W.whoList or {}), W.whoTotal or #(W.whoList or {}) end,
        GetWhoInfo = function(i) return W.whoList[i] end, GetNumFriends = function() return #W.friends end,
        GetFriendInfoByIndex = function(i) return { name = W.friends[i] } end, IsIgnored = function(n) return W.ignored[n] or false end }
    W.bnet = {}
    G.BNGetNumFriends = function() return #W.bnet end
    G.C_BattleNet = { GetFriendNumGameAccounts = function(i) return #W.bnet[i] end,
        GetFriendGameAccountInfo = function(i, j) return W.bnet[i][j] end }
    G.C_GuildInfo = { MemberExistsByName = function(n) return W.guildies[n] or false end }
    W.roster = {}; G.GetNumGuildMembers = function() return #W.roster end
    G.GetGuildRosterInfo = function(i) return W.roster[i][1], "", 1, W.roster[i][2] end
    G.GetRealmName = function() return "Home" end; G.GetRealZoneText = function() return W.zone end
    G.GetGeneralPlaystyleString = function(style) return style end
    G.StaticPopupDialogs = {}; G.ACCEPT, G.CANCEL = "Accept", "Cancel"
    G.StaticPopup_Show = function(which, title, _, data)
        local box = { SetText = function(b, s) b.text = s end, GetText = function(b) return b.text end, SetFocus = function() end }
        W.dialog = { GetEditBox = function() return box end, box = box, data = data, title = title }
        G.StaticPopupDialogs[which].OnShow(W.dialog, data)
    end
    G.JoinTemporaryChannel = function(name) W.joins[#W.joins + 1] = name
        if W.refuse then return end
        W.channels[#W.channels + 1] = name
        local n = #W.channels; table.insert(W.soon, function() fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", n .. ". " .. name, "", "", 0, n, name) end)
    end
    G.LeaveChannelByName = function(name) for i, n in ipairs(W.channels) do if n == name then table.remove(W.channels, i) end end end
    W.filters = {}; G.ChatFrameUtil.AddMessageEventFilter = function(event, fn) W.filters[event] = fn end
    G.Enum = { SendAddonMessageResult = { Success = 0, InvalidChannel = 7 } }
    for _, file in ipairs({ "Logic", "Chat", "Adapter", "Peers", "Link", "LayerCake", "Theme", "UI", "Listing", "Core" }) do assert(loadfile(DIR .. file .. ".lua"))("LFGRadar", ns) end
    fire("ADDON_LOADED", "LFGRadar"); fire("PLAYER_ENTERING_WORLD")
    if not options.beforeRedraw then flush() end
    return ns.Core, ns.UI, W, ns
end

local function post(r) local id = W.nextID; W.nextID = id + 1; W.results[id] = r; return id end
local function search(core) core:Refresh(); fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush() end
local function party(...) W.party = { ... }; fire("GROUP_ROSTER_UPDATE"); flush() end
-- A line in a chat channel, and a message from another LFG Radar user.
local function say(name, text, channel, classFile)
    fire("CHAT_MSG_CHANNEL", text, name, "", channel or "1. General - Orgrimmar", "", "", 1, 1, "General", 0, 0, classFile or "MAGE"); flush() end
local function radio(name, text, distribution)
    fire("CHAT_MSG_ADDON", "LFGRadar", text, distribution or "GUILD", name); flush() end
return { menu = menu, say = say, radio = radio, boot = boot, frame = frame, fire = fire, flush = flush, advance = advance,
    post = post, search = search, party = party }
