-- Reads "LFG" and "LFM" posts. Pure rules: no game API calls, so tests can run outside the client.
local _, ns = ...
local Chat = {}
ns.Chat = Chat

local SM, DIRE_MAUL = { 805, 827, 828, 829 }, { 813, 814, 815 }
local DM = { 799, 813, 814, 815 } -- Deadmines or Dire Maul
local STRAT, BRS = { 816, 1603 }, { 812, 837 }

-- What players call each activity, by the client's activity IDs (GroupFinderActivity, 1.60.1).
-- Full names come from the client, so they also work in other languages.
local SPECIFIC = {
    { { 796 }, "wc", "wailing" }, { { 797 }, "scholo" }, { { 798 }, "rfc", "ragefire" },
    { { 799 }, "vc", "deadmine" }, { { 800 }, "sfk", "shadowfang" }, { { 801, 1604 }, "bfd", "blackfathom" },
    { { 802 }, "stocks", "stockade", "stockades" }, { { 803, 1605 }, "gnomer" }, { { 804 }, "rfk", "kraul" },
    { { 805 }, "gy", "graveyard" }, { { 827 }, "arm", "armory" }, { { 828 }, "cath", "cathedral" }, { { 829 }, "lib", "library" },
    { { 806 }, "rfd", "downs" }, { { 807 }, "uld", "ulda" }, { { 808 }, "zf", "zulfarrak", "farrak" },
    { { 809 }, "mara" }, { { 810, 1606 }, "st", "sunken" }, { { 811 }, "brd" }, { { 812 }, "lbrs" }, { { 837 }, "ubrs" },
    { { 813 }, "dme", "dm e", "dm east", "dire maul east" }, { { 814 }, "dmw", "dm w", "dm west", "dire maul west" },
    { { 815 }, "dmn", "dm n", "dm north", "dire maul north" },
    { { 816 }, "strat live", "strat living", "strat main" }, { { 1603 }, "strat ud", "strat undead", "strat service" },
    { { 836 }, "zg" }, { { 838, 1612 }, "ony", "onyxia" }, { { 839, 1613 }, "mc" }, { { 840 }, "bwl" }, { { 841 }, "naxx" },
    { { 842, 1615 }, "aq20" }, { { 843, 1614 }, "aq40" }, { { 1607 }, "dfc" },
}
-- Names for several activities. Ignored when the post also names one of them exactly.
local GENERAL = {
    { SM, "sm", "scarlet monastery" }, { DIRE_MAUL, "dire maul" }, { DM, "dm" },
    { STRAT, "strat", "stratholme" }, { BRS, "brs", "blackrock spire" },
}
local CUSTOM = 1064 -- an activity that is just called "Custom"

local ROLE_WORDS = {}
for role, words in pairs({
    TANK = "tank tanks prot tanque",
    HEALER = "heal heals healer healers healz resto heiler soigneur sanador",
    DAMAGER = "dps dd dds damage rdps mdps",
}) do
    for word in words:gmatch("%a+") do ROLE_WORDS[word] = role end
end

local TRADE = {}
for word in ("wts wtb wtt enchant enchants enchanter enchanting boost boosts boosting recruiting recruitment"):gmatch("%a+") do
    TRADE[word] = true
end

-- "Looking for" in German, French, Spanish and Portuguese. Only used when the post also names a role or a group
-- and a dungeon, so "ich suche den Weg nach BRD" stays ordinary chat.
local FOREIGN = { " suche ", " suchen ", " cherche ", " busco ", " buscamos ", " procuro " }
local GROUP_WORDS = { gruppe = true, grp = true, group = true, groupe = true, grupo = true }

local PHRASES = {
    { " looking for ", " lf " }, { " lf a ", " lf " }, { " lf any ", " lf " }, { " lf %d+ more ", " lfm " }, { " lf %d+ m ", " lfm " }, { " lf more ", " lfm " },
    { " lf group ", " lfg " }, { " lf grp ", " lfg " }, { " lf party ", " lfg " }, { " dm me ", " " }, { " dm if ", " " }, { " dm to ", " " },
}

-- The text as a person would read it, without colours, links, icons or anything the game would format.
function Chat.Clean(text)
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", ""):gsub("{%w+}", "")
    return (text:gsub("|", ""):gsub("%c", " "))
end

-- Lower case words with single spaces, and a space at each end. Bytes above 127 are kept for other languages.
function Chat.Normalize(text)
    return " " .. text:lower():gsub("[%z\1-\47\58-\96\123-\127]+", " "):gsub("^ ", ""):gsub(" $", "") .. " "
end

-- activities: array of { id, name } from the client. Returns the list that Parse needs.
function Chat.Names(activities)
    local names = {}
    for _, activity in ipairs(activities) do
        local phrase = Chat.Normalize(activity.name)
        if activity.id ~= CUSTOM and #phrase > 4 then names[#names + 1] = { { activity.id }, phrase } end
    end
    return names
end

local function eachPhrase(entry, visit)
    for i = 2, #entry do
        local phrase = entry[i]
        if visit(phrase:sub(1, 1) == " " and phrase or " " .. phrase .. " ") then return true end
    end
    return false
end

local function activitiesIn(text, names)
    local ids, unsure = {}, nil
    local function scan(list, general)
        for _, entry in ipairs(list) do
            if eachPhrase(entry, function(phrase) return text:find(phrase, 1, true) ~= nil end) then
                local known = false
                for _, id in ipairs(entry[1]) do known = known or ids[id] end
                if not (general and known) then
                    if entry[1] == DM then unsure = true end
                    for _, id in ipairs(entry[1]) do ids[id] = true end
                end
            end
        end
    end
    scan(names)
    scan(SPECIFIC)
    scan(GENERAL, true)
    local sorted = {}
    for id in pairs(ids) do sorted[#sorted + 1] = id end
    table.sort(sorted)
    return sorted, unsure
end

-- A post that says "DM" means Deadmines at levels 10 to 25 and Dire Maul from 50. Any other level leaves both.
function Chat.Settle(post, level)
    if not post.unsure or not level then return end
    local low, high = level >= 10 and level <= 25, level >= 50
    if not low and not high then return end
    local kept = {}
    for _, id in ipairs(post.activityIDs) do
        local isDireMaul = id == DM[2] or id == DM[3] or id == DM[4]
        if low and not isDireMaul or high and id ~= DM[1] then kept[#kept + 1] = id end
    end
    post.activityIDs, post.unsure = kept, nil
end

local LEVEL_WORDS = { level = true, levels = true, lvl = true, lvls = true, lv = true, lev = true }
local AFTER_COUNT = {} -- "10 man" and "15 min" are not levels
for word in ("man men min mins minute minutes sec secs m g gold s silver runs run more x times player players ppl people noon oclock server st"):gmatch("%a+") do
    AFTER_COUNT[word] = true
end
local BEFORE_COUNT = { aq = true, ["in"] = true, at = true, around = true, til = true, till = true, ["until"] = true }

-- The levels a post mentions, as { lowest, highest }; nil if none. "lvl 20" counts before a bare "20".
local function levelsIn(text)
    text = text:gsub("%d+[:.]%d%d", " "):gsub("%d+%s*[ap]m%f[%A]", " "):gsub("%d+/%d+", " ") -- times and group sizes
    local words = {}
    for word in Chat.Normalize(text):gmatch("%S+") do words[#words + 1] = word end
    local said, bare = {}, {}
    local afterLevel = false
    for i, word in ipairs(words) do
        local glued = word:match("^le?ve?l?(%d+)$") or word:match("^level(%d+)$") or word:match("^(%d+)lvl$")
        local number = tonumber(glued or word:match("^%d+$"))
        if number and number >= 10 and number <= 60 then
            local counts = not glued and (AFTER_COUNT[words[i + 1]] or BEFORE_COUNT[words[i - 1]])
            if glued or afterLevel and not counts then said[#said + 1] = number
            elseif not counts then bare[#bare + 1] = number end
        end
        afterLevel = LEVEL_WORDS[word] or afterLevel and number ~= nil
    end
    local levels = #said > 0 and said or bare
    if #levels == 0 then return nil end
    return { math.min(unpack(levels)), math.max(unpack(levels)) }
end

local function startsWithActivity(text, names)
    local function at(phrase) return text:sub(1, #phrase) == phrase end
    for _, list in ipairs({ names, SPECIFIC, GENERAL }) do
        for _, entry in ipairs(list) do
            if eachPhrase(entry, at) then return true end
        end
    end
    return false
end

local function roleOf(word)
    return ROLE_WORDS[word] or ROLE_WORDS[word:match("^%d+x?(%a+)$") or ""] or ROLE_WORDS[word:match("^lf%d+(%a+)$") or ""]
end

-- Roles named in words[first..last], leaving out the ones the post says it has already.
local function rolesIn(words, first, last)
    local roles, any, has = {}, false, false
    for i = first, last do
        local word = words[i]
        if word == "have" or word == "got" or word == "has" then has = true
        elseif word == "need" or word == "needs" or word == "lf" or word == "lfm" then has = false end
        local role = roleOf(word)
        if role and not has then roles[role], any = true, true end
    end
    return roles, any
end

-- Returns { kind = "LFG" or "LFM", roles = set, activityIDs = sorted array }, or nil if the text is not such a post.
-- unsure: it says "DM" and no level; see Chat.Settle. level: the one an LFG post mentions.
-- For LFG the roles are what the player offers, for LFM what the group needs. No roles means the post did not say.
function Chat.Parse(text, names)
    local original = Chat.Clean(text):lower()
    text = Chat.Normalize(original)
    local foreign = false
    for _, verb in ipairs(FOREIGN) do
        if text:find(verb, 1, true) then
            local asks = false
            for word in text:gmatch("%a+") do if ROLE_WORDS[word] or GROUP_WORDS[word] then asks = true end end
            if asks then text, foreign = text:gsub(verb, " lf "), true end
        end
    end
    for _, change in ipairs(PHRASES) do text = text:gsub(change[1], change[2]) end
    if not (text:find("lf", 1, true) or text:find(" need", 1, true)) then return nil end
    local words = {}
    for word in text:gmatch("%S+") do
        if TRADE[word] then return nil end
        words[#words + 1] = word
    end
    local kind, at, need
    for i, word in ipairs(words) do
        if not kind then
            if word == "lfm" or word:match("^lf%d+m?$") or word:match("^lf%d") and roleOf(word) then kind, at = "LFM", i
            elseif word == "lfg" then kind, at = "LFG", i
            elseif word == "lf" then kind, at = "LF", i end
        end
        if word == "need" or word == "needs" then need = need or i end
    end
    local activityIDs, unsure = activitiesIn(text, names)
    if foreign and #activityIDs == 0 then return nil end -- another language and no dungeon: not sure it is a post
    local _, needsRole = rolesIn(words, need or #words + 1, #words)
    if not kind then
        if not needsRole or #activityIDs == 0 then return nil end
        kind, at = "LFM", need
    elseif kind == "LF" then
        local _, wantsRole = rolesIn(words, at, #words)
        local rest = " " .. table.concat(words, " ", at + 1) .. " "
        if wantsRole and not startsWithActivity(rest, names) then kind = "LFM"
        elseif #activityIDs > 0 then kind = "LFG"
        else return nil end
    end
    if kind == "LFG" and needsRole then kind, at = "LFM", need end
    if #activityIDs == 0 and text:find(" guild ", 1, true) then return nil end
    local roles
    if kind == "LFG" then
        roles = rolesIn(words, 1, #words)
    else
        local found
        roles, found = rolesIn(words, at, #words)
        if not found and need then roles = rolesIn(words, need, #words) end
    end
    local post = { kind = kind, roles = roles, activityIDs = activityIDs, unsure = unsure }
    local levels = levelsIn(original)
    if levels then
        if levels[2] <= 25 or levels[1] >= 50 then Chat.Settle(post, levels[1]) end
        post.unsure = nil -- the post's own level counts before what we know about the poster
        if kind == "LFG" and levels[1] == levels[2] then post.level = levels[1] end
    end
    return post
end
