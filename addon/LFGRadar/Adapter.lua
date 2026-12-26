-- Every client-specific call lives here. Verified against the 1.60.1.71542 UI source (docs/PHASE0_FINDINGS.md).
local _, ns = ...
local Adapter = {}
ns.Adapter = Adapter
local Logic = ns.Logic

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end

-- Inside dungeons, raids and PvP matches the client hides LFG data from addons.
function Adapter.IsRestricted()
    return C_ChatInfo.InChatMessagingLockdown() and true or false
end

function Adapter.CategoryName(id)
    local info = id and C_LFGList.GetLfgCategoryInfo(id)
    return info and info.name or nil
end

function Adapter.Categories()
    local list = {}
    for _, id in ipairs(C_LFGList.GetAvailableCategories() or {}) do
        local info = C_LFGList.GetLfgCategoryInfo(id)
        if info and info.name then list[#list + 1] = { id = id, name = info.name } end
    end
    return list
end

-- "low", "ok" or "high" for our level against the activity's suggested levels; nil if unknown.
function Adapter.LevelFit(activityID)
    local info = activityID and C_LFGList.GetActivityInfoTable(activityID)
    if not info then return nil end
    return Logic.LevelFit(UnitLevel("player"), info.minLevelSuggestion, info.maxLevelSuggestion)
end

function Adapter.ActivityName(activityID)
    local info = C_LFGList.GetActivityInfoTable(activityID)
    if not info then return nil end
    return info.shortName ~= "" and info.shortName or info.fullName
end

-- Every activity in every category, whatever the player's level: array of { id, name }.
function Adapter.AllActivities()
    local list = {}
    for _, category in ipairs(C_LFGList.GetAvailableCategories() or {}) do
        for _, id in ipairs(C_LFGList.GetAvailableActivities(category) or {}) do
            local info = C_LFGList.GetActivityInfoTable(id)
            if info and info.fullName then list[#list + 1] = { id = id, name = info.fullName } end
        end
    end
    return list
end

-- Same level rule as the native window: hide activities outside the player's suggested range, unless every level is asked for.
function Adapter.Activities(categoryID, everyLevel)
    local list, level = {}, UnitLevel("player")
    local showAll = everyLevel or GetCVarBool("disableSuggestedLevelActivityFilter")
    for _, id in ipairs(C_LFGList.GetAvailableActivities(categoryID) or {}) do
        local info = C_LFGList.GetActivityInfoTable(id)
        if info then
            local low, high = info.minLevelSuggestion or 0, info.maxLevelSuggestion or 0
            if showAll or not ((low > 0 and low > level) or (high > 0 and high < level)) then
                list[#list + 1] = {
                    id = id,
                    name = info.shortName ~= "" and info.shortName or info.fullName,
                    level = low,
                    top = high > 0 and high or low, -- no upper level: sorts by where it starts
                }
            end
        end
    end
    table.sort(list, Adapter.HighestFirst)
    return list
end

-- Highest level first: UBRS at the top, Sunken Temple at the bottom. By the game's level data.
function Adapter.HighestFirst(a, b)
    if a.top ~= b.top then return a.top > b.top end
    if a.level ~= b.level then return a.level > b.level end
    return a.name < b.name
end

-- { id, name, level, top } for one activity, for sorting.
function Adapter.ActivityLevels(id)
    local info = id and C_LFGList.GetActivityInfoTable(id)
    return { id = id, name = info and (info.shortName ~= "" and info.shortName or info.fullName) or "", level = info and info.minLevelSuggestion or 0,
        top = info and ((info.maxLevelSuggestion or 0) > 0 and info.maxLevelSuggestion or info.minLevelSuggestion) or 0 }
end

-- Every language the client can search, as Blizzard's own search panel passes them: { enUS = true, ... }.
-- nil searches the game's default languages.
local function allLanguages()
    local languages = {}
    for _, language in ipairs(C_LFGList.GetAvailableLanguageSearchFilter and C_LFGList.GetAvailableLanguageSearchFilter() or {}) do
        languages[language] = true
    end
    return next(languages) and languages or nil
end

-- The client only accepts this from a real click or key press. Never call it from a timer or event.
function Adapter.Search(categoryID, activityIDs, everyLanguage)
    C_LFGList.Search(categoryID, 0, 0, everyLanguage and allLanguages() or nil, false, nil, activityIDs)
end

-- Tells us about every search, including ones made in the native window, so results are never misread.
function Adapter.OnAnySearch(callback)
    hooksecurefunc(C_LFGList, "Search", function(categoryID, _, _, _, _, _, activityIDs)
        local ids
        if type(activityIDs) == "table" and #activityIDs > 0 then
            ids = {}
            for _, id in ipairs(activityIDs) do ids[id] = true end
        end
        callback({ categoryID = categoryID, ids = ids })
    end)
end

local function known(value)
    if value == nil or isSecret(value) or value == "" then return nil end
    return value
end

-- What a listing says about itself. The note is protected text: only ever hand it to the tooltip.
local function describe(entry, info, member)
    entry.zone = member and known(member.areaName)
    local age = known(info.age)
    entry.listedAt = type(age) == "number" and age >= 0 and GetTime() - age or nil
    entry.note = known(info.comment)
    local playstyle = known(info.generalPlaystyle)
    entry.playstyle = playstyle and GetGeneralPlaystyleString and known(GetGeneralPlaystyleString(playstyle)) or nil
    entry.playstyleID = type(playstyle) == "number" and playstyle >= 1 and playstyle <= 4 and playstyle or nil
    entry.newPlayers = known(info.newPlayerFriendly) or nil
    return entry
end

-- One solo player as a plain table; nil if the listing is gone, is a group, is ours, or is hidden.
function Adapter.ReadPlayer(resultID)
    local info = C_LFGList.GetSearchResultInfo(resultID)
    if not info or isSecret(info) or isSecret(info.numMembers) or isSecret(info.leaderName) then return nil end
    if info.isDelisted or info.hasSelf or info.numMembers ~= 1 then return nil end
    local member = C_LFGList.GetSearchResultPlayerInfo(resultID, 1)
    if not member or isSecret(member) or isSecret(member.lfgRoles) then return nil end
    local name = info.leaderName or member.name
    if not name or isSecret(name) then return nil end
    local activityIDs = {}
    for i, id in ipairs(info.activityIDs) do activityIDs[i] = id end
    return describe({
        name = name,
        level = member.level,
        className = member.className,
        classFile = member.classFilename,
        activityIDs = activityIDs,
        roles = {
            TANK = member.lfgRoles.tank,
            HEALER = member.lfgRoles.healer,
            DAMAGER = member.lfgRoles.dps,
        },
    }, info, member)
end

local function slotsFor(activityIDs)
    local slots = 0
    for _, id in ipairs(activityIDs) do
        local activity = C_LFGList.GetActivityInfoTable(id)
        slots = math.max(slots, activity and activity.maxNumPlayers or 0)
    end
    return slots
end

-- One listed group that is not ours; nil if the listing is gone, is a solo player, or is hidden.
function Adapter.ReadGroup(resultID)
    local info = C_LFGList.GetSearchResultInfo(resultID)
    if not info or isSecret(info) or isSecret(info.numMembers) or isSecret(info.leaderName) then return nil end
    if info.isDelisted or info.hasSelf or info.numMembers < 2 then return nil end
    local counts = C_LFGList.GetSearchResultMemberCounts(resultID)
    if not counts or isSecret(counts) or isSecret(counts.TANK) then return nil end
    local leader = C_LFGList.GetSearchResultLeaderInfo(resultID)
    if isSecret(leader) or leader and isSecret(leader.name) then return nil end
    local activityIDs = {}
    for i, id in ipairs(info.activityIDs) do activityIDs[i] = id end
    -- Everyone in the group, so an invite from any of them can be matched to this listing.
    -- and who they are, for the tooltip: role, class and level as the game gives them.
    local members, roster = {}, {}
    if C_LFGList.GetSearchResultPlayerInfo then
        for i = 1, math.min(info.numMembers, 40) do
            local ok, member = pcall(C_LFGList.GetSearchResultPlayerInfo, resultID, i)
            if ok and type(member) == "table" and not isSecret(member) then
                local name = known(member.name)
                if type(name) == "string" then members[#members + 1] = name end
                roster[#roster + 1] = { name = type(name) == "string" and name or nil, role = known(member.assignedRole),
                    classFile = known(member.classFilename), className = known(member.className), level = known(member.level) }
            end
        end
    end
    return describe({
        members = members,
        roster = roster,
        leader = leader and leader.name or info.leaderName,
        level = leader and leader.level,
        className = leader and leader.className,
        classFile = leader and leader.classFilename,
        activityIDs = activityIDs,
        size = info.numMembers,
        slots = math.max(slotsFor(activityIDs), info.numMembers),
        counts = { TANK = counts.TANK, HEALER = counts.HEALER, DAMAGER = counts.DAMAGER },
    }, info, leader)
end

-- Solo players and groups, each keyed by result ID.
function Adapter.ReadResults()
    local players, groups = {}, {}
    local _, results = C_LFGList.GetFilteredSearchResults()
    for _, resultID in ipairs(results or {}) do
        players[resultID] = Adapter.ReadPlayer(resultID)
        groups[resultID] = Adapter.ReadGroup(resultID)
    end
    return players, groups
end

-- The most players any of these activities takes; 0 if unknown.
Adapter.Slots = slotsFor

function Adapter.OwnZone()
    return known(GetRealZoneText())
end

function Adapter.Self()
    return UnitClass("player"), UnitLevel("player")
end

-- The roles ticked in the LFG tool: { TANK = bool, HEALER = bool, DAMAGER = bool }.
function Adapter.OwnRoles()
    local roles = C_LFGListRoles.GetRoles() or {}
    return { TANK = roles.tank, HEALER = roles.healer, DAMAGER = roles.dps }
end

-- Character friends and the characters Battle.net friends are playing, as a set of names.
function Adapter.Friends()
    local names = {}
    for i = 1, C_FriendList.GetNumFriends() or 0 do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        local name = info and not isSecret(info) and known(info.name)
        if name then names[Ambiguate(name, "none")] = true end
    end
    local realm = GetRealmName()
    for i = 1, BNGetNumFriends() or 0 do
        for j = 1, C_BattleNet.GetFriendNumGameAccounts(i) or 0 do
            local account = C_BattleNet.GetFriendGameAccountInfo(i, j)
            local name = account and not isSecret(account) and known(account.characterName)
            local home = name and known(account.realmName) or realm -- often left empty on this client
            local game = account and known(account.clientProgram)
            if name and (not game or game == (BNET_CLIENT_WOW or "WoW")) then
                names[home == realm and name or name .. "-" .. home] = true
            end
        end
    end
    return names
end

function Adapter.IsGuildMember(name)
    return IsInGuild() and C_GuildInfo.MemberExistsByName(name) == true
end

-- A guild member's level from the roster, or nil.
function Adapter.GuildLevel(name)
    if not IsInGuild() or not GetGuildRosterInfo then return nil end
    for i = 1, GetNumGuildMembers() or 0 do
        local member, _, _, level = GetGuildRosterInfo(i)
        if known(member) and Ambiguate(member, "none") == name then return known(level) end
    end
end

-- Tells characters with the same name on different realms apart.
function Adapter.NameKey(name)
    return name .. "@" .. (GetRealmName() or "")
end

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
function Adapter.Classes()
    local list = {}
    for _, classFile in ipairs(CLASSES) do
        local name = LOCALIZED_CLASS_NAMES_MALE[classFile]
        if name then list[#list + 1] = { file = classFile, name = name } end
    end
    return list
end

function Adapter.MaxLevel()
    return GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion() or 60
end

local function lfgRoles()
    local ok, roles = pcall(C_LFGListRoles.GetRoles)
    if not ok or type(roles) ~= "table" or isSecret(roles) then
        ok, roles = pcall(C_LFGListRoles.GetSavedRoles or function() end)
    end
    if ok and type(roles) == "table" and not isSecret(roles) then return roles end
end

-- The roles ticked in the game's LFG window, for the check report: "Healer, DPS".
function Adapter.LfgRolesText()
    local roles = lfgRoles()
    if not roles then return "not available" end
    local names = {}
    for _, pair in ipairs({ { "tank", "Tank" }, { "healer", "Healer" }, { "dps", "DPS" } }) do
        if roles[pair[1]] then names[#names + 1] = pair[2] end
    end
    return #names > 0 and table.concat(names, ", ") or "none ticked"
end

local function ownLfgRole()
    local roles = lfgRoles()
    if not roles then return nil end
    local found
    for field, role in pairs({ tank = "TANK", healer = "HEALER", dps = "DAMAGER" }) do
        if roles[field] then
            if found then return nil end -- more than one ticked: genuinely unknown
            found = role
        end
    end
    return found
end

-- Array of { name, role, isPlayer }, or nil while the client hides party identity.
function Adapter.Party()
    local units = { "player" }
    if IsInRaid() then
        units = {}
        for i = 1, GetNumGroupMembers() do units[i] = "raid" .. i end
    elseif IsInGroup() then
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    local members = {}
    for _, unit in ipairs(units) do
        if UnitExists(unit) then
            local name, role = GetUnitName(unit, true), UnitGroupRolesAssigned(unit)
            if isSecret(name) or isSecret(role) then return nil end
            local isPlayer = UnitIsUnit(unit, "player")
            if isSecret(isPlayer) then return nil end
            local assigned = role ~= "NONE" and role or nil -- a role the group gave, not one guessed from the LFG ticks
            if role == "NONE" then role = isPlayer and ownLfgRole() or nil end
            members[#members + 1] = { name = name or UNKNOWN, role = role, isPlayer = isPlayer, assigned = assigned }
        end
    end
    return members
end

-- What our own listing is for: { categoryID, ids = sorted array }, or nil when we are not listed.
-- Second result: false if we are listed but the client cannot tell us for what right now.
function Adapter.Listing()
    if not C_LFGList.HasActiveEntryInfo() then return nil, true end
    local info = C_LFGList.GetActiveEntryInfo()
    if not info or isSecret(info) or not info.activityIDs[1] then return nil, false end
    local activity = C_LFGList.GetActivityInfoTable(info.activityIDs[1])
    if not activity then return nil, false end
    local ids = {}
    for i, id in ipairs(info.activityIDs) do ids[i] = id end
    table.sort(ids)
    return { categoryID = activity.categoryID, ids = ids }, true
end

-- Our listing as the drawer edits it: activities, new players, playstyle, voice. nil when not listed or unreadable.
function Adapter.EntryDetails()
    if Adapter.IsRestricted() or not C_LFGList.HasActiveEntryInfo() then return nil end
    local info = C_LFGList.GetActiveEntryInfo()
    if not info or isSecret(info) or type(info.activityIDs) ~= "table" then return nil end
    local ids = {}
    for i, id in ipairs(info.activityIDs) do ids[i] = id end
    local first = ids[1] and C_LFGList.GetActivityInfoTable(ids[1])
    return { categoryID = first and first.categoryID, ids = ids, newPlayers = info.newPlayerFriendly and true or false,
        playstyle = info.generalPlaystyle, voice = info.voiceMode }
end

-- In a group only the leader lists, as in the game's window.
function Adapter.CanEditListing()
    return not IsInGroup(LE_PARTY_CATEGORY_HOME) or UnitIsGroupLeader("player", LE_PARTY_CATEGORY_HOME) and true or false
end

-- Creates or updates our listing, from a click. The comment comes from the game's own box.
function Adapter.PostListing(d, update)
    local data = { activityIDs = d.ids, newPlayerFriendly = d.newPlayers and true or false, voiceMode = d.voice,
        generalPlaystyle = d.playstyle }
    if update then return C_LFGList.UpdateListing(data) end
    return C_LFGList.CreateListing(data)
end

function Adapter.Delist()
    if not C_LFGList.RemoveListing then return false end
    C_LFGList.RemoveListing()
    return true
end

function Adapter.SoloRoles()
    local r = C_LFGListRoles.GetRoles() or {}
    return { TANK = r.tank and true or false, HEALER = r.healer and true or false, DAMAGER = r.dps and true or false }
end

function Adapter.SetSoloRoles(roles)
    return C_LFGListRoles.SetRoles({ tank = roles.TANK and true or false, healer = roles.HEALER and true or false, dps = roles.DAMAGER and true or false })
end

-- The game lets only accounts with the Battle.net Authenticator write a listing comment.
function Adapter.CanComment(categoryID)
    if not (C_LFGList.IsPlayerAuthenticatedForLFG and categoryID) then return true end
    return C_LFGList.IsPlayerAuthenticatedForLFG(categoryID) and true or false
end

-- The game's own comment box. The game reads the comment only from it, so the drawer borrows the box itself
-- (a plain frame, not a protected one) and gives it back on close. nil if this client has none.
function Adapter.CommentBox()
    if not LFGListingComment and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_GroupFinder_VanillaStyle") end
    local box = LFGListingComment
    if type(box) ~= "table" or not box.EditBox or (box.IsProtected and box:IsProtected()) then return nil end
    return box
end

-- Custom and similar categories: every activity at once, and the comment is required.
function Adapter.AutoChoose(categoryID)
    local info = categoryID and C_LFGList.GetLfgCategoryInfo and C_LFGList.GetLfgCategoryInfo(categoryID)
    return info and info.autoChooseActivity and true or false
end

-- The game's own LFG window at its listing, where the comment is typed.
function Adapter.OpenGameListing(toggle)
    if not LFGVanilla_ShowFrame and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_GroupFinder_VanillaStyle") end
    if not LFGVanilla_ShowFrame then return false end
    Adapter.letGameWindow = true -- LFG Radar doesn't take this one over
    if toggle and LFGVanilla_ToggleFrame then LFGVanilla_ToggleFrame(1) else LFGVanilla_ShowFrame(1) end
    Adapter.letGameWindow = false
    return true
end

-- The game's controller mode (WoW Forever), where its focus code moves between windows and menus.
function Adapter.GamepadUI()
    local input = _G.InputUtil
    return type(input) == "table" and type(input.IsGamepadUIEnabled) == "function" and input.IsGamepadUIEnabled() and true or false
end

function Adapter.GameWindowShown() return LFGParentFrame ~= nil and LFGParentFrame:IsShown() end
function Adapter.HideGameWindow() HideUIPanel(LFGParentFrame) end

Adapter.PLAYSTYLES = { { 1, "Learning" }, { 2, "Relaxed" }, { 3, "Competitive" }, { 4, "Carry Offered" } }

-- None, Discord and the game's own voice chat, where this client has them.
function Adapter.VoiceModes()
    local modes = Enum and Enum.LFGEntryVoiceMode
    if not modes then return {} end
    local list = {}
    for _, pair in ipairs({ { "None", "None" }, { "Discord", "Discord" }, { "Legacy", "In-game voice" } }) do
        if modes[pair[1]] then list[#list + 1] = { modes[pair[1]], pair[2] } end
    end
    return list
end

function Adapter.PlaystyleName(id)
    for _, p in ipairs(Adapter.PLAYSTYLES) do if p[1] == id then return p[2] end end
    return "Choose"
end

function Adapter.VoiceName(id)
    for _, v in ipairs(Adapter.VoiceModes()) do if v[1] == id then return v[2] end end
    return "None"
end

-- Our listing with what the LFG tool shows about us, or nil when not listed or when the party leader speaks for us.
-- Second result: false if the client cannot tell right now.
function Adapter.OwnListing(members)
    if not C_LFGList.HasActiveEntryInfo() then return nil, true end
    if IsInGroup() and not UnitIsGroupLeader("player") then return nil, true end
    local listing, readable = Adapter.Listing()
    if not listing or not members then return nil, readable and members ~= nil end
    local roles, _, classFile = C_LFGListRoles.GetRoles() or {}, UnitClass("player")
    local counts = { TANK = 0, HEALER = 0, DAMAGER = 0 }
    for _, member in ipairs(members) do -- the game's roles, not the ones set by hand in our window
        if counts[member.autoRole] then counts[member.autoRole] = counts[member.autoRole] + 1 end
    end
    return {
        activityIDs = listing.ids,
        level = UnitLevel("player"),
        classFile = classFile,
        roles = { TANK = roles.tank, HEALER = roles.healer, DAMAGER = roles.dps },
        size = #members,
        counts = counts,
    }, true
end

-- A listing from another LFG Radar user in the shape of ReadPlayer or ReadGroup; nil if we do not know its class or activities.
function Adapter.PeerEntry(name, listing)
    local className = LOCALIZED_CLASS_NAMES_MALE[listing.classFile]
    local activityIDs = {}
    for _, id in ipairs(listing.activityIDs) do
        if C_LFGList.GetActivityInfoTable(id) then activityIDs[#activityIDs + 1] = id end
    end
    if #activityIDs == 0 or not className and not listing.classless then return nil end
    local entry = {
        peer = true,
        level = listing.level,
        className = className,
        classFile = listing.classFile,
        activityIDs = activityIDs,
        size = listing.size,
        shard = listing.shard,
        og = listing.og,
        passedOn = listing.passedOn,
        need = listing.need, -- open roles as bits (1 tank, 2 healer, 4 damage), when an OpenGroup listing says
    }
    if listing.og then entry.peer = nil end
    if listing.size == 1 then
        entry.name, entry.roles = name, listing.roles
    else
        entry.leader, entry.counts = name, listing.counts
        entry.slots = math.max(slotsFor(activityIDs), listing.size)
    end
    return entry
end

-- Names as the LFG tool writes them: with a realm only when it is not ours.
local function plainName(name)
    if not name or isSecret(name) or name == "" then return nil end
    return Ambiguate(name, "none")
end

-- A unit's whole name. Forever names have two parts ("Aria Dawnfield") and UnitName gives the second
-- one as its second result, where other clients put the realm.
local function unitName(unit)
    local ok, first, second = pcall(UnitName, unit)
    if not ok or isSecret(first) or isSecret(second) or type(first) ~= "string" or first == "" or first == UNKNOWN
        or first == UNKNOWNOBJECT then return nil end
    if not first:find(" ", 1, true) and type(second) == "string" and second ~= "" then return first .. " " .. second end
    return first
end

local ownName
local function isMe(name)
    if not ownName then ownName = unitName("player") end
    if type(name) ~= "string" or not ownName then return false end
    return (name:match("^([^%-]+)") or name) == ownName
end
Adapter.IsMe = isMe

-- A chat line from someone else as { name, text, classFile }, or nil if the client hides it or it is ours.
function Adapter.ReadChat(text, sender, guid)
    if isSecret(text) or isSecret(sender) or type(text) ~= "string" then return nil end
    local name = plainName(sender)
    if not name or isMe(name) then return nil end
    local classFile
    if guid and not isSecret(guid) and guid ~= "" then
        local _, found = GetPlayerInfoByGUID(guid)
        if found and not isSecret(found) then classFile = found end
    end
    return { name = name, text = text, classFile = classFile }
end

-- "Trade" from "2. Trade - Stormwind City"
function Adapter.ChannelLabel(channelName)
    if isSecret(channelName) or type(channelName) ~= "string" then return nil end
    local label = channelName:gsub("^%d+%.%s*", ""):gsub("%s+%-.*$", "")
    return label ~= "" and label or nil
end

-- The game's own LookingForGroup channel, as each language names it.
local LFG_CHANNELS = {}
for _, name in ipairs({ "LookingForGroup", "SucheNachGruppe", "RechercheDeGroupe", "BuscarGrupo", "BuscandoGrupo",
    "ProcurandoGrupo", "CercaGruppo", "ПоискСпутников", "파티찾기", "寻求组队", "尋求組隊" }) do
    LFG_CHANNELS[name:lower()] = true
end

local function lfgChannelName()
    for _, name in ipairs({ EnumerateServerChannels() }) do
        if not isSecret(name) and LFG_CHANNELS[name:lower()] then return name end
    end
    local locale = GetLocale() -- elsewhere the English name would make a player channel
    return (locale == "enUS" or locale == "enGB") and "LookingForGroup" or nil
end

-- The shard: the number the game may put after the name of its own channels ("Trade 48").
-- Only the game's channels count, never one a player made.
local SHARD_CHANNELS = { "trade", "lookingforgroup", "lfg", "general", "local" }
local chatChannels = {} -- channel names as chat events gave them, for the report

local function shardOf(name)
    if isSecret(name) or type(name) ~= "string" then return nil end
    name = name:gsub("^%d+%.%s*", "")
    local lower, lfg, ours = name:lower(), lfgChannelName(), false
    local word = lower:match("^(%a+)%s") -- "Trade 48", "General - Elwynn 48"; not "Trade2 48"
    for _, base in ipairs(SHARD_CHANNELS) do
        if word == base then ours = true end
    end
    if lfg and word == lfg:lower() then ours = true end
    local n = ours and tonumber(name:match("%s(%d+)%s*$"))
    return n and n >= 1 and n <= 99999 and n or nil
end
Adapter.ShardOf = shardOf

-- Remembers a channel name from chat; returns the shard in it, if any.
function Adapter.NoteChatChannel(channelName, base)
    for _, name in ipairs({ channelName, base }) do
        if not isSecret(name) and type(name) == "string" and name ~= "" then chatChannels[name:gsub("^%d+%.%s*", "")] = true end
    end
    return shardOf(base) or shardOf(channelName)
end

-- From the channel list, then GetChannelName and its third result; nil if no channel carries one.
function Adapter.Shard()
    local list = { GetChannelList() }
    for i = 1, #list, 3 do
        local n = shardOf(list[i + 1])
        if n then return n, "channel list" end
    end
    for id = 1, 10 do
        local _, name, instanceID = GetChannelName(id)
        local n = shardOf(name)
        if not n and not isSecret(name) and type(name) == "string" and not isSecret(instanceID) and type(instanceID) == "number"
            and instanceID > 0 and shardOf(name .. " " .. instanceID) then
            n = instanceID
        end
        if n then return n, "channel " .. id end
    end
    return nil
end

-- The realm's rules (PvE, PvP, RP...) as the game numbers them, or nil. Players under different rules
-- can hear each other's hidden messages but cannot whisper or group, so their listings are of no use.
function Adapter.GameMode()
    local rules = C_GameRules
    if type(rules) ~= "table" or type(rules.GetCurrentGameModeRecordID) ~= "function" then return nil end
    local ok, mode = pcall(rules.GetCurrentGameModeRecordID)
    if not ok or isSecret(mode) or type(mode) ~= "number" or mode < 1 or mode > 99999 then return nil end
    return math.floor(mode)
end

-- Everything the game says about our channels, for /radar shard.
function Adapter.ShardReport()
    local lines, list = {}, { GetChannelList() }
    for i = 1, #list, 3 do
        local name = list[i + 1]
        lines[#lines + 1] = string.format("List %s: %s", tostring(list[i]), isSecret(name) and "(hidden)" or tostring(name))
    end
    for id = 1, 10 do
        local number, name, instanceID = GetChannelName(id)
        if not isSecret(number) and type(number) == "number" and number > 0 then
            lines[#lines + 1] = string.format("Channel %d: %s, %s", id, isSecret(name) and "(hidden)" or tostring(name),
                isSecret(instanceID) and "(hidden)" or tostring(instanceID))
        end
    end
    local heard = {}
    for name in pairs(chatChannels) do heard[#heard + 1] = name end
    table.sort(heard)
    lines[#lines + 1] = "Heard in chat: " .. (#heard > 0 and table.concat(heard, ", ") or "nothing yet")
    return lines
end

function Adapter.LFGChannelName()
    return lfgChannelName()
end

-- Opens the chat box with text for the LookingForGroup channel. Nothing is sent: the player reads it and presses Enter.
-- Returns false, and opens nothing, when we are not in that channel: the text could go to a whisper otherwise.
function Adapter.FillChat(text)
    local name = lfgChannelName()
    local id = name and GetChannelName(name)
    if type(id) ~= "number" or id <= 0 then return false end
    ChatFrameUtil.OpenChat("/" .. id .. " " .. text)
    return true
end

-- Joins the LookingForGroup channel, without adding it to a chat window. Returns true once we are in it.
-- Waits for the game's other channels at login, so that they get their usual numbers first.
function Adapter.JoinLFGChannel()
    if IsInInstance() or Adapter.IsRestricted() or select("#", GetChannelList()) == 0 then return false end
    local name = lfgChannelName()
    if not name then return false end
    if (GetChannelName(name) or 0) > 0 then return true end
    JoinPermanentChannel(name)
    return false
end

-- LFG Radar users reach each other through the guild, and the whole realm through a hidden chat channel that
-- every user joins. Chat channels refused addon messages at launch; /radar nettest showed they carry them now.
local PREFIX = "LFGRadar"
local NET = "LFGRadarNet"

local function netID()
    local id = GetChannelName(NET)
    return type(id) == "number" and id > 0 and id or nil
end

local function isNet(channel, base)
    if isSecret(channel) or isSecret(base) then return false end
    return base == NET or channel == NET or type(channel) == "string" and channel:match("^%d+%.%s*(.-)$") == NET
end

-- The channel's join and leave lines have no place in a chat window.
local function isNetNotice(_, _, _, _, _, channel, _, _, _, _, base)
    return isNet(channel, base)
end

-- kind and channel names of a CHAT_MSG_CHANNEL_NOTICE: "YOU_JOINED", "YOU_LEFT" and others; true if it is about our channel.
Adapter.IsNetNotice = function(kind, channel, base)
    return not isSecret(kind) and isNet(channel, base), kind
end

function Adapter.InNet()
    return netID() ~= nil
end

local OG_PREFIX = "OpenGroup"

function Adapter.RegisterMessages()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    if not Adapter.OpenGroupLoaded() then C_ChatInfo.RegisterAddonMessagePrefix(OG_PREFIX) end
    local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    if not add then return end
    for _, event in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
        add(event, isNetNotice)
    end
end

-- Joins the hidden channel, like JoinLFGChannel. Returns true once we are in it.
-- early: join even if the game's own channels are not there yet (some players leave them all).
function Adapter.JoinNet(early)
    if IsInInstance() or Adapter.IsRestricted() then return false end
    if not early and select("#", GetChannelList()) == 0 then return false end
    if netID() then return true end
    JoinTemporaryChannel(NET)
    return false
end

function Adapter.LeaveNet()
    LeaveChannelByName(NET) -- also when the join is still on its way
end

-- realm: also use the hidden channel.
function Adapter.CanSend(realm)
    return not Adapter.IsRestricted() and (IsInGuild() or realm and netID() ~= nil)
end

-- Sends to the guild unless onlyRealm, and on the hidden channel if realm.
-- Returns whether the client accepted it anywhere, and whether it accepted it everywhere.
function Adapter.Send(text, realm, onlyRealm)
    local function sent(result) return result == true or result == 0 end
    local some, all = false, true
    local function try(...)
        local ok = sent(C_ChatInfo.SendAddonMessage(PREFIX, text, ...))
        some, all = some or ok, all and ok
    end
    if IsInGuild() and not onlyRealm then try("GUILD") end
    local id = realm and netID()
    if id then try("CHANNEL", tostring(id)) end
    return some, all and some
end

-- The text and sender of a message from another LFG Radar user, or nil.
-- OpenGroup is another addon that shares listings between shards, in whispers. When it is installed
-- it answers its players itself, so we only read what it holds and never speak for it.
function Adapter.OpenGroupLoaded()
    return type(OpenGroup) == "table" and type(OpenGroup.listings) == "table"
end

function Adapter.OpenGroupListings()
    return Adapter.OpenGroupLoaded() and OpenGroup.listings or {}
end

-- Returns true if the client accepted it.
function Adapter.WhisperOG(name, text)
    local result = C_ChatInfo.SendAddonMessage(OG_PREFIX, text, "WHISPER", name)
    return result == true or result == 0
end

function Adapter.GuildOG(text)
    if not IsInGuild() then return false end
    local result = C_ChatInfo.SendAddonMessage(OG_PREFIX, text, "GUILD")
    return result == true or result == 0
end

-- An OpenGroup message: text, the sender exactly as the game gave it (to whisper back), and how it came.
function Adapter.ReadOGMessage(prefix, text, distribution, sender)
    if isSecret(prefix) or prefix ~= OG_PREFIX or isSecret(text) or isSecret(distribution) or isSecret(sender) then return nil end
    if distribution ~= "WHISPER" and distribution ~= "GUILD" then return nil end
    if type(text) ~= "string" or type(sender) ~= "string" or sender == "" or isMe(plainName(sender)) then return nil end
    return text, sender, distribution
end

Adapter.IsSecret = isSecret

function Adapter.InInstance()
    return IsInInstance() and true or false
end

-- A real player of our faction we can see (mouseover, nameplate): their name, or nil.
function Adapter.NearbyPlayer(unit)
    local ok, player = pcall(UnitIsPlayer, unit)
    if not ok or isSecret(player) or not player then return nil end
    local okMe, me = pcall(UnitIsUnit, unit, "player")
    if not okMe or isSecret(me) or me then return nil end
    local okF, theirs = pcall(UnitFactionGroup, unit)
    local ours = UnitFactionGroup("player")
    if not okF or isSecret(theirs) or theirs ~= ours then return nil end
    return unitName(unit)
end

function Adapter.OwnName()
    return unitName("player")
end

-- "No player named X is currently playing." for one of the names, or nil.
function Adapter.OfflineName(message)
    if isSecret(message) or type(message) ~= "string" or not ERR_CHAT_PLAYER_NOT_FOUND_S then return nil end
    local pattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
    return message:match(pattern)
end

function Adapter.FilterSystem(filter)
    local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    add("CHAT_MSG_SYSTEM", filter)
end

function Adapter.IsIgnored(name)
    return C_FriendList.IsIgnored and C_FriendList.IsIgnored(name) or false
end

function Adapter.Short(name)
    return plainName(name)
end

function Adapter.ActivityCategory(activityID)
    local info = C_LFGList.GetActivityInfoTable(activityID)
    return info and info.categoryID or 0
end

-- Online people we know: guild, friends, party. For OpenGroup hellos.
function Adapter.OnlineContacts()
    local names = {}
    if IsInGuild() and GetNumGuildMembers then
        for i = 1, GetNumGuildMembers() or 0 do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            if online and not isSecret(name) and type(name) == "string" and not isMe(name) then names[#names + 1] = name end
        end
    end
    for i = 1, C_FriendList.GetNumFriends() or 0 do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and not isSecret(info) and info.connected and type(info.name) == "string" then names[#names + 1] = info.name end
    end
    for i = 1, 4 do
        local name = UnitExists("party" .. i) and unitName("party" .. i)
        if name then names[#names + 1] = name end
    end
    return names
end

-- Third result: true if it came over the hidden channel rather than from the guild.
function Adapter.ReadPeerMessage(prefix, text, distribution, sender, target, localID, channelName)
    if isSecret(prefix) or prefix ~= PREFIX or isSecret(text) or isSecret(distribution) or isSecret(sender) then return nil end
    local viaNet = distribution == "CHANNEL"
    if viaNet then -- only our channel, not another one where someone uses the same prefix
        local id = netID()
        if not (id and not isSecret(localID) and localID == id or isNet(target, channelName)) then return nil end
    elseif distribution ~= "GUILD" then
        return nil
    end
    local name = plainName(sender)
    if not name or isMe(name) then return nil end
    return text, name, viaNet
end

-- Using LFG means: listed in it (alone or with the party), or the native LFG window is open.
function Adapter.IsUsingLFG()
    return C_LFGList.HasActiveEntryInfo() or (LFGParentFrame ~= nil and LFGParentFrame:IsShown()) or false
end

-- The native window is loaded on demand. Returns true once it exists and is being watched.
function Adapter.WatchNativeWindow(callback)
    if not LFGParentFrame then return false end
    LFGParentFrame:HookScript("OnShow", callback)
    LFGParentFrame:HookScript("OnHide", callback)
    return true
end

-- Opens the chat box addressed to the player, with the text filled in. Despite the client's name for it,
-- nothing is sent until the user presses Enter.
function Adapter.StartWhisper(name, text)
    ChatFrameUtil.SendTellWithMessage(name, text or "")
end

-- Sends a whisper the user typed and sent with Enter in LFG Radar's own whisper box. When the game does
-- not let an addon send it, the normal chat box opens with the text instead, for the user to press Enter there.
function Adapter.SendWhisper(name, text)
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    if Adapter.IsRestricted() or not send or not pcall(send, text, "WHISPER", nil, name) then
        Adapter.StartWhisper(name, text)
        return false
    end
    return true
end

-- Same rule as the native window's menu.
function Adapter.CanInvite()
    if Adapter.IsRestricted() then return false end
    return not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end

-- Only ever call these two from the user's own click.
function Adapter.Invite(name)
    Adapter.lastInvite = { name = name, at = GetTime() }
    C_PartyInfo.InviteUnit(name)
end

local function namePattern(format)
    return "^" .. format:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end

-- The game says it can't reach this player: offline, not found, or (right after our invite) of the other
-- faction or rules. Returns the name, or nil.
function Adapter.UnreachableName(message)
    if isSecret(message) or type(message) ~= "string" then return nil end
    for _, format in ipairs({ ERR_CHAT_PLAYER_NOT_FOUND_S, ERR_BAD_PLAYER_NAME_S }) do
        local name = type(format) == "string" and message:match(namePattern(format))
        if name then return name end
    end
    local last = Adapter.lastInvite
    if last and GetTime() - last.at < 3 then
        for _, text in ipairs({ ERR_PLAYER_WRONG_FACTION, ERR_INVITE_RESTRICTED, ERR_TARGET_NOT_IN_GROUP_S }) do
            if type(text) == "string" and message == text then return last.name end
        end
    end
    return nil
end

-- A Who search from the Who window, from a click or Enter. Results arrive with WHO_LIST_UPDATE.
function Adapter.SendWho(text)
    local origin = Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social
    C_FriendList.SendWho(text, origin)
end

-- Our search's results come to a window instead of chat. Afterwards the setting goes back to what the
-- game's own Who tab wants: on while that tab is open, off otherwise.
function Adapter.WhoToWindow(on)
    if not C_FriendList.SetWhoToUi then return end
    if not on and LFGWhoListFrame and LFGWhoListFrame.IsShown and LFGWhoListFrame:IsShown() then on = true end
    C_FriendList.SetWhoToUi(on and true or false)
end

-- The last Who search: array of { name, level, class, classFile, zone, guild }, and the total found.
function Adapter.WhoResults()
    local list = {}
    local shown, total = C_FriendList.GetNumWhoResults()
    for i = 1, shown or 0 do
        local info = C_FriendList.GetWhoInfo(i)
        if info and not isSecret(info) and info.fullName then
            list[#list + 1] = { name = info.fullName, level = info.level, class = info.classStr, classFile = info.filename,
                zone = info.area, guild = info.fullGuildName }
        end
    end
    return list, total or #list
end

function Adapter.Who(name)
    local filter = 'n-"' .. name .. '"'
    if WHO_TAG_EXACT and C_NameUtil and C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator then
        filter = WHO_TAG_EXACT .. C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator(name)
    end
    C_FriendList.SendWho(filter)
end

-- Asks for a line of text. save(text) runs when the user accepts.
function Adapter.AskText(title, current, save)
    local function accept(dialog, data) data.save(strtrim(dialog:GetEditBox():GetText())) end
    StaticPopupDialogs.LFGRADAR_TEXT = StaticPopupDialogs.LFGRADAR_TEXT or {
        text = "%s",
        button1 = ACCEPT,
        button2 = CANCEL,
        hasEditBox = 1,
        editBoxWidth = 350,
        maxLetters = 200,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        OnShow = function(dialog, data)
            dialog:GetEditBox():SetText(data.current)
            dialog:GetEditBox():SetFocus()
        end,
        OnAccept = accept,
        EditBoxOnEnterPressed = function(editBox, data)
            accept(editBox:GetParent(), data)
            editBox:GetParent():Hide()
        end,
        EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
    }
    StaticPopup_Show("LFGRADAR_TEXT", title, nil, { current = current, save = save })
end

-- Finds out whether the realm carries hidden addon messages on chat channels. Joins an empty channel of our own,
-- sends one message there, waits for it to come back, and leaves. report(text) gets each line of the outcome.
function Adapter.TestChannel(report)
    if Adapter.testing then return end
    if IsInInstance() or Adapter.IsRestricted() then return report("Try this again outside the dungeon.") end
    local channel = "LFGRadarTest" .. math.random(1000, 9999) -- not the shared channel: only we are in this one
    local test = { text = "T;" .. channel }
    Adapter.testing = test
    report("Testing. This takes about 8 seconds.")
    JoinTemporaryChannel(channel)
    C_Timer.After(3, function()
        local id = GetChannelName(channel) or 0
        if id == 0 then
            Adapter.testing = nil
            LeaveChannelByName(channel) -- in case the join is only late
            return report("Could not join a test channel, so nothing was sent. You may be in too many channels.")
        end
        local result = C_ChatInfo.SendAddonMessage(PREFIX, test.text, "CHANNEL", tostring(id))
        local accepted = result == true or result == 0
        C_Timer.After(5, function()
            Adapter.testing = nil
            LeaveChannelByName(channel)
            local reason = tostring(result)
            for name, value in pairs(Enum.SendAddonMessageResult or {}) do
                if value == result then reason = name end
            end
            report(accepted and "The game accepted the message." or "The game refused the message (" .. reason .. ").")
            report(test.echoed and "It came back, so the game carries addon messages on chat channels."
                or "It did not come back, so sharing outside your guild may not reach anyone.")
        end)
    end)
end

function Adapter.NoteEcho(prefix, text, distribution)
    local test = Adapter.testing
    if not test or isSecret(prefix) or isSecret(text) or isSecret(distribution) then return end
    if prefix == PREFIX and distribution == "CHANNEL" and text == test.text then test.echoed = true end
end

-- The game's own sounds, so nothing new to load. Only the ones this client has are offered.
Adapter.SOUNDS = {
    { key = "READY_CHECK", name = "Ready check" },
    { key = "RAID_WARNING", name = "Raid warning" },
    { key = "TELL_MESSAGE", name = "Whisper" },
    { key = "MAP_PING", name = "Map ping" },
    { key = "IG_PLAYER_INVITE", name = "Group invite" },
    { key = "PVP_THROUGH_QUEUE", name = "Battleground ready" },
    { key = "ALARM_CLOCK_WARNING_3", name = "Alarm clock" },
    { key = "AUCTION_WINDOW_OPEN", name = "Auction bell" },
    { key = "IG_QUEST_LIST_COMPLETE", name = "Quest complete" },
    { key = "LOOT_WINDOW_COIN_SOUND", name = "Coins" },
    { key = "UI_BNET_TOAST", name = "Friend online" },
    { key = "IG_MAINMENU_OPTION_CHECKBOX_ON", name = "Soft click" },
}

function Adapter.Sounds()
    local out = {}
    for _, s in ipairs(Adapter.SOUNDS) do
        if SOUNDKIT and SOUNDKIT[s.key] then out[#out + 1] = s end
    end
    return out
end

function Adapter.SoundName(key)
    for _, s in ipairs(Adapter.SOUNDS) do if s.key == key then return s.name end end
    return tostring(key)
end

function Adapter.PlayAlertSound(key)
    local kit = SOUNDKIT[key]
    if kit then PlaySound(kit, "Master") end
end

-- Softer than the alert, and a different sound: "time to refresh", not "someone new".
function Adapter.PlayReminderSound(key)
    local kit = SOUNDKIT and (SOUNDKIT[key or "MAP_PING"] or SOUNDKIT.MAP_PING or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    if kit then PlaySound(kit, "SFX") end
end

function Adapter.FlashIcon()
    if FlashClientIcon then FlashClientIcon() end
end

function Adapter.ClassColor(classFile)
    local color = classFile and RAID_CLASS_COLORS[classFile]
    if color then return color.r, color.g, color.b end
    return 1, 1, 1
end
