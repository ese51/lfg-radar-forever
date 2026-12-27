-- Pure rules: no game API calls, so tests can run outside the client.
local _, ns = ...
local Logic = {}
ns.Logic = Logic

Logic.ROLES = { "TANK", "HEALER", "DAMAGER" }
Logic.SLOTS = { TANK = 1, HEALER = 1, DAMAGER = 3 }
Logic.PARTY_SIZE = 5

-- members: array of { name, role }. A role that is not one of ROLES is unknown and never guessed.
-- size: how many the listed dungeon takes (5 unless it is bigger, like Upper Blackrock Spire's 10).
-- A bigger group has no fixed role split, so every role stays open while there is room.
function Logic.PartyNeeds(members, size)
    size = math.max(size or Logic.PARTY_SIZE, Logic.PARTY_SIZE)
    local counts, unknown = { TANK = 0, HEALER = 0, DAMAGER = 0 }, 0
    for _, member in ipairs(members) do
        if counts[member.role] then
            counts[member.role] = counts[member.role] + 1
        else
            unknown = unknown + 1
        end
    end
    -- Alone, a role we can't tell (several ticked in the LFG tool, or none) is not worth a warning:
    -- every role is still open around us.
    if #members == 1 and members[1].isPlayer then unknown = 0 end
    local hasRoom = #members < size
    local needed = {}
    for _, role in ipairs(Logic.ROLES) do
        needed[role] = hasRoom and (size > Logic.PARTY_SIZE or counts[role] < Logic.SLOTS[role])
    end
    return needed, counts, unknown
end

-- wanted: set of activity IDs.
function Logic.Matches(player, wanted)
    for _, id in ipairs(player.activityIDs) do
        if wanted[id] then return true end
    end
    return false
end

-- A player who offers several roles appears once under each of them. Guild members and friends (`known`) come first.
function Logic.GroupByRole(players, wanted)
    local groups = { TANK = {}, HEALER = {}, DAMAGER = {} }
    local used = { TANK = {}, HEALER = {}, DAMAGER = {} }
    for _, player in pairs(players) do
        if Logic.Matches(player, wanted) then
            for _, role in ipairs(Logic.ROLES) do
                if player.roles[role] and not used[role][player.name] then
                    used[role][player.name] = true
                    table.insert(groups[role], player)
                end
            end
        end
    end
    for _, role in ipairs(Logic.ROLES) do
        table.sort(groups[role], function(a, b)
            if (a.known ~= nil) ~= (b.known ~= nil) then return a.known ~= nil end
            local la, lb = a.level or 0, b.level or 0
            if la ~= lb then return la > lb end
            return a.name < b.name
        end)
    end
    return groups
end

-- Other listed groups for the wanted activities, guild and friends first, then fullest first.
function Logic.MatchingGroups(listed, wanted)
    local groups = {}
    for id, group in pairs(listed) do
        if Logic.Matches(group, wanted) then groups[#groups + 1] = { id = id, group = group } end
    end
    table.sort(groups, function(a, b)
        if (a.group.known ~= nil) ~= (b.group.known ~= nil) then return a.group.known ~= nil end
        if a.group.size ~= b.group.size then return a.group.size > b.group.size end
        return tostring(a.id) < tostring(b.id)
    end)
    for i, entry in ipairs(groups) do groups[i] = entry.group end
    return groups
end

local function sameListing(a, b)
    if #a.activityIDs ~= #b.activityIDs or (a.counts ~= nil) ~= (b.counts ~= nil) then return false end
    local ids = {}
    for _, id in ipairs(a.activityIDs) do ids[id] = true end
    for _, id in ipairs(b.activityIDs) do
        if not ids[id] then return false end
    end
    return true
end

-- Adds what other LFG Radar users told us to the LFG results. For someone in both, the newer one counts.
function Logic.Merge(players, groups, heard, refreshedAt, isOurs)
    local newer = {}
    for name, entry in pairs(heard) do
        if not isOurs[name] then newer[name] = entry end
    end
    local merged = { {}, {} }
    for i, results in ipairs({ players, groups }) do
        for id, result in pairs(results) do
            local name = result.name or result.leader
            local entry = name and newer[name]
            if entry and entry.heardAt < (refreshedAt or 0) then newer[name], entry = nil, nil end
            if not entry then
                merged[i][id] = result
            else -- the guild message does not carry these
                entry.zone = result.zone
                local same = sameListing(entry, result) -- or the note is about an earlier listing
                for _, field in ipairs({ "note", "playstyle", "playstyleID", "newPlayers", "listedAt" }) do entry[field] = same and result[field] or nil end
            end
        end
    end
    for name, entry in pairs(newer) do merged[entry.size > 1 and 2 or 1][name] = entry end
    return merged[1], merged[2]
end

-- Chat posts for the wanted activities, guild and friends first, then newest first. A post that names no activity only counts without a filter.
function Logic.MatchingPosts(posts, wanted, isFiltered, hidden)
    local list = {}
    for name, post in pairs(posts) do
        local fits = Logic.Matches(post, wanted) or not isFiltered and #post.activityIDs == 0
        if fits and not hidden[name] then list[#list + 1] = post end
    end
    table.sort(list, function(a, b)
        if (a.known ~= nil) ~= (b.known ~= nil) then return a.known ~= nil end
        if a.heardAt ~= b.heardAt then return a.heardAt > b.heardAt end
        return a.name < b.name
    end)
    return list
end

-- filter: { minLevel, maxLevel, hiddenClasses = set }. Someone whose level or class is unknown always passes.
function Logic.Passes(person, filter)
    if person.classFile and filter.hiddenClasses[person.classFile] then return false end
    local level = person.level or 0
    if level <= 0 then return true end
    return level >= (filter.minLevel or 0) and level <= (filter.maxLevel or math.huge)
end

function Logic.IsFilterOn(filter)
    return filter.minLevel ~= nil or filter.maxLevel ~= nil or next(filter.hiddenClasses) ~= nil
end

Logic.RECRUIT_TEXT = "Hi! Want to {role} for {dungeon}? We have {size}."
Logic.JOIN_TEXT = "Hi! Do you have room for {dungeon}? I'm a level {level} {class} ({role})."

-- Puts the values into a ready-made message, and tidies up where a value is unknown (an empty string).
function Logic.FillText(text, values)
    text = text:gsub("{(%a+)}", function(key) return values[key:lower()] end)
    text = text:gsub("%(%s*%)", ""):gsub("%s+", " "):gsub(" ([,.?!])", "%1")
    return (text:gsub("^ ", ""):gsub(" $", ""))
end

-- Returns names that match a needed role and were not alerted before, and records them in `alerted`.
function Logic.NewMatches(groups, needed, alerted, now)
    local fresh, inBatch = {}, {}
    for _, role in ipairs(Logic.ROLES) do
        if needed[role] then
            for _, player in ipairs(groups[role]) do
                if not alerted[player.name] and not inBatch[player.name] then
                    fresh[#fresh + 1] = player.name
                end
                inBatch[player.name] = true
                alerted[player.name] = now
            end
        end
    end
    return fresh
end

-- Forget players who have been gone for a while, so a real return alerts again but a flicker does not.
function Logic.ForgetGone(alerted, players, now, keepSeconds)
    local present = {}
    for _, player in pairs(players) do present[player.name] = true end
    for name, seenAt in pairs(alerted) do
        if present[name] then
            alerted[name] = now
        elseif now - seenAt > keepSeconds then
            alerted[name] = nil
        end
    end
end

-- "45s", "3m 05s", "1h 02m"
function Logic.Duration(seconds)
    seconds = math.floor(seconds)
    if seconds < 60 then return seconds .. "s" end
    if seconds < 3600 then return string.format("%dm %02ds", math.floor(seconds / 60), seconds % 60) end
    return string.format("%dh %02dm", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end

-- How long a listing has been up, short enough for a row: "<1m", "12m", "2h".
function Logic.ShortAge(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds < 60 then return "<1m" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "m" end
    return math.floor(seconds / 3600) .. "h"
end

-- How an activity's suggested levels fit a player: "low" (too hard yet), "ok", "high" (too easy now), or nil.
function Logic.LevelFit(level, low, high)
    low, high = low or 0, high or 0
    if not level or level <= 0 or low <= 0 and high <= 0 then return nil end
    if low > 0 and level < low then return "low" end
    if high > 0 and level > high then return "high" end
    return "ok"
end

local NEED_WORD = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" }

-- A chat post for the roles the party still misses: "LFM Deadmines, need tank, 2 dps, 3/5". nil if nothing is missing.
-- counts: members per role; size: party members.
-- Members without a known role may fill any of them: then it says how many are missing and which roles could be.
-- slots: how many the activity takes; a raid only says how full it is.
-- The one rule for which roles a group still needs. counts: members per role; size: members; slots: the
-- group's capacity (5 when not known). Returns how many places are open, and per role how many it lacks.
-- A five-player group lacks what 1 tank, 1 healer and 3 damage dealers would fill. A raid has no set
-- split, so while it has room every role counts as open, with all of its free places.
function Logic.OpenRoles(counts, size, slots)
    slots = slots and slots > 0 and slots or Logic.PARTY_SIZE
    size = size or 0
    local free, open = math.max(0, slots - size), {}
    if free == 0 then return 0, open, slots end
    for _, role in ipairs(Logic.ROLES) do
        local missing = slots > Logic.PARTY_SIZE and free or Logic.SLOTS[role] - (counts and counts[role] or 0)
        if missing > 0 then open[role] = missing end
    end
    return free, open, slots
end

function Logic.LFMText(activity, counts, size, slots)
    local name = activity and " " .. activity or ""
    local free, missing
    free, missing, slots = Logic.OpenRoles(counts, size, slots)
    if free == 0 then return nil end
    if slots > Logic.PARTY_SIZE then return string.format("LFM%s, %d/%d", name, size, slots) end
    local open = free
    local needs, roles, total = {}, {}, 0
    for _, role in ipairs(Logic.ROLES) do
        local miss = missing[role]
        if miss then
            total = total + miss
            needs[#needs + 1] = (miss > 1 and miss .. " " or "") .. NEED_WORD[role]
            roles[#roles + 1] = NEED_WORD[role]
        end
    end
    if total == 0 then return nil end
    local need = total == open and table.concat(needs, ", ")
        or string.format("%d more (%s)", open, table.concat(roles, ", "))
    return string.format("LFM%s, need %s, %d/%d", name, need, size, slots)
end

-- listing: { categoryID, ids = sorted array } or nil.
function Logic.ListingKey(listing)
    return listing and listing.categoryID .. ":" .. table.concat(listing.ids, ",")
end

-- searched: { categoryID, ids = set or nil }. True if that search would include every wanted activity.
function Logic.SearchCovers(searched, categoryID, wanted)
    if not searched or searched.categoryID ~= categoryID then return false end
    if not searched.ids then return true end
    for id in pairs(wanted) do
        if not searched.ids[id] then return false end
    end
    return true
end
