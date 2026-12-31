local ADDON, ns = ...
local Logic, Chat, Adapter, Peers, UI = ns.Logic, ns.Chat, ns.Adapter, ns.Peers, ns.UI

local DUNGEONS = 2            -- native "Dungeons" category
local STALE_AFTER = 120       -- seconds before results are labelled old
local SEARCH_TIMEOUT = 15
local FORGET_AFTER = 600
local POST_KEPT = 600         -- seconds a chat post stays listed
local POST_NEWS = 60          -- an older post is not worth an alert
local MAX_POSTS = 200
local TICK = 30
local JOIN_WAIT, JOIN_TRIES = 10, 6

local Core = {
    players = {},             -- [resultID] = player
    listedGroups = {},        -- [resultID] = group
    heardPosts = {},          -- [name] = that player's latest LFG or LFM post in chat
    alerted = {},             -- [name] = last seen time
    hiddenNow = {},           -- [name] = true for players hidden until the next login or reload
    relations = {},           -- [name] = "guild", "friend" or false, as far as looked up
    filteredOut = 0,          -- how many people the level and class filters leave out
    manual = {},              -- [role] = true/false when the user toggled a section
    status = "never",         -- never | searching | ok | failed
    stale = false,
    live = false,             -- are our result IDs still the client's current results?
}
ns.Core = Core

local pendingSearch, searchSerial, redrawQueued = nil, 0, false

local function fill(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then target[key] = value end
    end
    return target
end

-- While we are listed, look for players for the same activities, unless the user picked something else since.
function Core:FollowsListing()
    return self.listing ~= nil and self.char.pickedFor ~= Logic.ListingKey(self.listing)
end

-- What the window shows. While browsing (self.browse), the browsed type and activity; own: what we look for
-- without browsing (the listing, or the activity picked before), which browsing never changes.
function Core:Category(own)
    if self.browse and not own then return self.browse.categoryID end
    return self:FollowsListing() and self.listing.categoryID or self.char.categoryID
end

local function activityList(categoryID, activityID, everyLevel)
    local wanted, list = {}, {}
    if type(activityID) == "table" then -- several picked in Browse
        for i, id in ipairs(activityID) do list[i] = id end
    elseif activityID then
        list[1] = activityID
    else
        for _, activity in ipairs(Adapter.Activities(categoryID, everyLevel)) do list[#list + 1] = activity.id end
        -- a level with no dungeon suggested for it (under 13, or between ranges): every level rather than nothing
        if #list == 0 and not everyLevel then
            for _, activity in ipairs(Adapter.Activities(categoryID, true)) do list[#list + 1] = activity.id end
        end
    end
    for _, id in ipairs(list) do wanted[id] = true end
    return wanted, list
end

function Core:WantedActivities(own)
    local b = not own and self.browse
    if b then
        if not b.wanted then b.wanted, b.list = activityList(b.categoryID, b.ids, self.db.everyLevel) end
        return b.wanted, b.list
    end
    if self.wanted then return self.wanted, self.wantedList end
    local wanted, list
    if self:FollowsListing() then
        wanted, list = {}, self.listing.ids
        for _, id in ipairs(list) do wanted[id] = true end
    else
        wanted, list = activityList(self.char.categoryID, self.char.activityID, self.db.everyLevel)
    end
    if #list > 0 then self.wanted, self.wantedList = wanted, list end
    return wanted, list
end

-- What alerts are for. Browsing while listed: still the listing. Not listed: what is on screen, as when an
-- activity was picked by hand before.
function Core:AlertActivities()
    return (self:WantedActivities(self.browse ~= nil and self:FollowsListing()))
end

function Core:ForgetResults()
    self.sweep = nil
    self.players, self.listedGroups, self.live = {}, {}, false
    self.status, self.stale = "never", false
    self.searched, self.refreshedAt = nil, nil
end

local function dropSearch()
    searchSerial = searchSerial + 1 -- drop timers of the previous search
    pendingSearch = nil
end

-- pickedFor: the listing that a choice made by hand overrides, or nil to follow the listing.
function Core:ChangeActivity(pickedFor)
    self.char.pickedFor = pickedFor
    self.wanted, self.alerted = nil, {}
    dropSearch()
    self:ForgetResults()
    self:Refresh() -- the menu click is a real click, so searching is allowed here
    self:QueueRedraw()
end

-- Browse: look at any type and activities from a click. ids: nil for everything (for our level), one
-- activity, or a list of them; an empty list waits for one to be ticked. The listing, what we look for and
-- the alerts for the listing stay as they are; StopBrowsing goes back to them with a new search.
function Core:Browse(categoryID, ids)
    if not self.browse then
        self.browse = {}
    end
    local b = self.browse
    if type(ids) == "number" then ids = { ids } end
    if ids then local copy = {}; for i, id in ipairs(ids) do copy[i] = id end; ids = copy end
    b.categoryID, b.ids, b.wanted, b.list = categoryID, ids, nil, nil
    b.activityID = ids and #ids == 1 and ids[1] or nil -- just one: shown by name
    self.wanted = nil -- "every level" may have changed
    dropSearch()
    self:ForgetResults()
    if ids and #ids == 0 then self:QueueRedraw(); return end -- nothing ticked yet: nothing to search
    self:Refresh() -- a click, so searching is allowed here
    self:QueueRedraw()
end

-- Back from browsing: the results from before, marked old, and a new search for them from this click.
function Core:StopBrowsing()
    local b = self.browse
    if not b then return end
    self.browse = nil
    -- Not listed: what was looked at last stays, as picking an activity did before. Listed: back to the listing.
    if not self.listing and b.categoryID then -- several ticked: back to everything for our level
        self.char.categoryID, self.char.activityID, self.char.pickedFor = b.categoryID, b.activityID, nil
    end
    self.wanted = nil
    dropSearch()
    self:ForgetResults()
    self:Refresh() -- from the Back click: fresh results for what the window shows now
    self:QueueRedraw()
end

-- My listing: what the drawer shows. From the live listing when listed, else from the last one we posted.
function Core:Draft()
    if self.draft then return self.draft end
    local live = Adapter.EntryDetails()
    local saved = self.char.draft or {}
    local d = live or { categoryID = saved.categoryID or self:Category(true), ids = {}, newPlayers = saved.newPlayers or false,
        playstyle = saved.playstyle or 2, voice = saved.voice }
    -- a new listing starts with nothing ticked
    d.categoryID = d.categoryID or self:Category(true)
    -- roles and playstyle stick from the last listing (this character); the game keeps the roles too
    d.roles = Adapter.SoloRoles()
    if not live and not (d.roles.TANK or d.roles.HEALER or d.roles.DAMAGER) and saved.roles then
        d.roles = { TANK = saved.roles.TANK or false, HEALER = saved.roles.HEALER or false, DAMAGER = saved.roles.DAMAGER or false }
    end
    self.draft = d
    return d
end

function Core:ForgetDraft() self.draft = nil end

local function say(text) print("|cffffd100LFG Radar:|r " .. text) end

-- From the drawer's button: list us, or update the listing. Returns true if the game took it.
function Core:PostDraft()
    local d = self:Draft()
    if not Adapter.CanEditListing() then say("Only your group leader can change the listing."); return false end
    if #d.ids == 0 then say("Pick at least one activity first."); return false end
    if Adapter.AutoChoose(d.categoryID) and UI.CommentText() == "" then say("This type needs a comment saying what the group is for."); return false end
    if not IsInGroup() then Adapter.SetSoloRoles(d.roles) end
    local listed = C_LFGList.HasActiveEntryInfo()
    local ok = Adapter.PostListing(d, listed)
    self.char.draft = { categoryID = d.categoryID, newPlayers = d.newPlayers, playstyle = d.playstyle, voice = d.voice,
        roles = { TANK = d.roles.TANK, HEALER = d.roles.HEALER, DAMAGER = d.roles.DAMAGER } }
    if ok == false then say(listed and "The game didn't take the update." or "The game didn't take the listing.") end
    if ok ~= false then
        if self.browse then self.browse = nil; dropSearch(); self:ForgetResults() end -- just listed: show the listing
        self:SearchFor(d)
    end
    return ok ~= false
end

-- Right after List me or Update, in the same click: a search for what was just listed. The game reports the
-- new listing a moment later, so we search for what we posted. If the game turns the search down, Refresh glows.
function Core:SearchFor(d)
    if not d or #d.ids == 0 or Adapter.IsRestricted() then UI:GlowRefresh(); return end
    local ids = {}
    for i, id in ipairs(d.ids) do ids[i] = id end
    table.sort(ids)
    self.listing, self.wanted, self.char.pickedFor = { categoryID = d.categoryID, ids = ids }, nil, nil
    dropSearch(); self:ForgetResults(); self.status = nil
    self.readListing = false -- the game may still report the old listing in this click
    local ok = pcall(self.Refresh, self)
    self.readListing = nil
    if not ok or self.status ~= "searching" then UI:GlowRefresh() end
end

function Core:Delist()
    if not Adapter.CanEditListing() then say("Only your group leader can change the listing."); return false end
    if not C_LFGList.HasActiveEntryInfo() then return false end
    if not Adapter.Delist() then say("Delisting isn't available here: use the game's LFG window."); return false end
    self.draft = nil
    return true
end

-- Records the people a filter change brings into view as alerted.
function Core:MarkKnown(people, before, wanted)
    local exposed = {}
    for id, person in pairs(people) do
        if person.roles and person.kind ~= "LFM" and not Logic.Matches(person, before) then exposed[id] = person end
    end
    if self.needed then
        Logic.NewMatches(Logic.GroupByRole(exposed, wanted), self.needed, self.alerted, GetTime())
    end
end

function Core:UpdateListing()
    if Adapter.IsRestricted() then return end -- hidden inside instances: keep what we knew
    local listing, readable = Adapter.Listing()
    local key = Logic.ListingKey(listing)
    if not readable or key == Logic.ListingKey(self.listing) then return end
    local before = self:AlertActivities()
    -- A choice made by hand ends with the listing it was made for, but survives a reload.
    if self.listing or key ~= self.char.pickedFor then self.char.pickedFor = nil end
    self.listing, self.wanted = listing, nil
    local wanted, category, alerts = self:WantedActivities(), self:Category(), self:AlertActivities()
    local coming = Logic.SearchCovers(pendingSearch, category, wanted)
    self:MarkKnown(Peers.heard, before, alerts)
    self:MarkKnown(self.heardPosts, before, alerts)
    if Logic.SearchCovers(self.searched, category, wanted) then
        if self.status == "searching" and not coming then self.status, self.stale = "ok", true end
        -- Players who only appear because the filter changed are not news.
        self:MarkKnown(self.players, before, alerts)
    else
        local searching = coming and self.status == "searching"
        if not coming then dropSearch() end
        self:ForgetResults()
        if searching then self.status = "searching" end
    end
    self:QueueRedraw()
end

function Core:Refresh()
    if not self:IsVisible() then self:SetVisible(true) end -- the refresh key was pressed while hidden
    if Adapter.IsRestricted() then return end
    if self.readListing ~= false then self:UpdateListing() end
    if self.status == "searching" then return end
    local wanted, list = self:WantedActivities()
    if #list == 0 then
        self.status = "failed"
        self:Redraw()
        return
    end
    local category = self:Category()
    if self.browse and self:FollowsListing() and self.listing.categoryID == category then
        -- browsing the listing's type: search its activities too, so their alerts keep coming
        list = { unpack(list) }
        for _, id in ipairs(self.listing.ids) do
            if not wanted[id] then list[#list + 1] = id end
        end
    end
    -- The game shows one page of results, so a search for many dungeons can miss people. With several, each
    -- Refresh after the first looks at one dungeon in turn ("2 of 5"); results stay merged for a few minutes.
    local s = self.sweep
    local key = category .. ":" .. table.concat(list, ".")
    if not s or s.key ~= key then s = { key = key, next = 0, kept = {} }; self.sweep = s end
    s.pending = nil
    local own = select(2, self:WantedActivities())
    if #own >= 2 and self.db.sweep ~= false then
        local step = s.next % (#own + 1)
        s.next = step + 1
        s.pending = { step = step, of = #own }
        if step > 0 then list = { own[step] } end
    end
    self.searchedEveryLanguage = self.db.everyLanguage
    Adapter.Search(category, list, self.db.everyLanguage)
end

-- Two minutes after the last refresh: a soft sound and a glow on Refresh, while LFG Radar is open or
-- we are listed, never in combat or an instance. Settings > "Refresh reminder" turns it off.
local REMIND_EVERY = 120
function Core:RemindRefresh()
    if self.db.refreshReminder == false or self.status == "searching" then return false end
    if InCombatLockdown() or Adapter.InInstance() or not (self:IsVisible() or Adapter.IsUsingLFG()) then return false end
    local since = math.max(self.refreshedAt or 0, self.remindedAt or 0, self.reminderFrom or 0)
    if GetTime() - since < REMIND_EVERY then return false end
    self.remindedAt = GetTime()
    Adapter.PlayReminderSound(self.db.reminderKey)
    UI:GlowRefresh()
    return true
end

function Core:IsVisible()
    if self.override ~= nil then return self.override end
    if self.db.autoShow then return self.usingLFG end
    return self.db.shown
end

-- A manual show or hide. With automatic showing on, it lasts until LFG use next starts or stops.
function Core:SetVisible(visible)
    if self.db.autoShow then self.override = visible else self.db.shown = visible end
    UI:SetShown(visible)
end

-- Opened while not listed: a clean slate, nothing from last time. Browse or Refresh fills it.
function Core:StartFresh()
    if C_LFGList.HasActiveEntryInfo() or self.browse then return end
    self.char.activityID, self.char.pickedFor = nil, nil
    self.wanted, self.alerted = nil, {}
    dropSearch()
    self:ForgetResults()
end

function Core:ToggleAutoShow()
    self.db.autoShow = not self.db.autoShow
    self.override = nil
    if not self.db.autoShow then self.db.shown = true end
    UI:SetShown(self:IsVisible())
end

function Core:UpdateUsingLFG()
    local using = Adapter.IsUsingLFG()
    if using == self.usingLFG then return end
    self.usingLFG, self.override = using, nil
    UI:SetShown(self:IsVisible())
end

-- One dungeon of a sweep (see Core:Refresh): ours, though it covers only part of what we look for.
local function sweepCovers(searched)
    local s = Core.sweep
    if not (s and s.pending and searched and searched.ids and searched.categoryID == Core:Category()) then return false end
    local wanted = Core:WantedActivities()
    for id in pairs(searched.ids) do if not wanted[id] then return false end end
    return true
end
local function covers(searched) return Logic.SearchCovers(searched, Core:Category(), (Core:WantedActivities())) or sweepCovers(searched) end

-- Results of each search in a sweep, kept a few minutes and merged: the newest word on each name wins.
local SWEEP_KEEP = 300
local function mergeSweep(players, groups, searched)
    local s, now = Core.sweep, GetTime()
    -- someone kept from an earlier search but listed for what this one looked at, and not in it, is gone
    local function lookedAt(e)
        if not searched.ids then return true end
        for _, id in ipairs(e.activityIDs or {}) do if searched.ids[id] then return true end end
        return false
    end
    s.kept[s.pending.step] = { players = players, groups = groups, at = now }
    local seen = {}
    local function nameOf(e) return e.name or e.leader end
    for _, e in pairs(players) do seen[nameOf(e) or ""] = true end
    for _, e in pairs(groups) do seen[nameOf(e) or ""] = true end
    local steps = {}
    for step, kept in pairs(s.kept) do
        if now - kept.at > SWEEP_KEEP then s.kept[step] = nil elseif step ~= s.pending.step then steps[#steps + 1] = kept end
    end
    table.sort(steps, function(a, b) return a.at > b.at end)
    for _, kept in ipairs(steps) do
        for _, pair in ipairs({ { kept.players, players }, { kept.groups, groups } }) do
            for _, e in pairs(pair[1]) do
                local name = nameOf(e)
                if name and not seen[name] and not lookedAt(e) then seen[name] = true; pair[2]["kept:" .. name] = e end
            end
        end
    end
    return players, groups
end

local function searchStarted(searched)
    pendingSearch = searched
    searchSerial = searchSerial + 1
    local serial = searchSerial
    Core.live = false
    if not covers(searched) then
        Core.stale = true -- the native window searched for something else and replaced our results
        if Core.status == "searching" then Core.status = "failed" end
        Core:QueueRedraw()
        return
    end
    Core.status = "searching"
    C_Timer.After(SEARCH_TIMEOUT, function()
        if serial == searchSerial and Core.status == "searching" then
            Core.status, Core.stale = "failed", true
            Core:Redraw()
        end
    end)
    Core:QueueRedraw()
end

local function searchFinished()
    local searched = pendingSearch
    pendingSearch = nil
    if not searched then return end
    if Adapter.IsRestricted() then
        if Core.status == "searching" then Core.status, Core.stale = "failed", true end
        UI:InviteLookupDone(false)
        return
    end
    if not covers(searched) then UI:InviteLookupDone(false); return end
    Core.players, Core.listedGroups = Adapter.ReadResults()
    if Core.sweep and Core.sweep.pending then
        Core.players, Core.listedGroups = mergeSweep(Core.players, Core.listedGroups, searched)
        Core.sweep.done, Core.sweep.pending = Core.sweep.pending, nil
    end
    Core.searched = searched
    Core.live, Core.status, Core.stale = true, "ok", false
    -- The setting changed while this search ran: ask for another refresh.
    if Core.searchedEveryLanguage ~= nil and Core.searchedEveryLanguage ~= Core.db.everyLanguage then Core.stale = true end
    Core.refreshedAt = GetTime()
    local serial = searchSerial
    C_Timer.After(STALE_AFTER, function()
        if serial == searchSerial then
            Core.stale = true
            Core:Redraw()
        end
    end)
    Core:Redraw()
    Peers:ShareResults()
    UI:InviteLookupDone(true)
end

local function searchFailed()
    UI:InviteLookupDone(false)
    pendingSearch = nil
    if Core.status == "searching" then
        Core.status, Core.stale = "failed", true
        Core:Redraw()
    end
end

function Core:UpdateParty()
    local members = Adapter.Party()
    if not members then return end -- hidden inside instances: keep what we knew
    local present = {}
    for _, member in ipairs(members) do
        present[member.name] = true
        member.autoRole = member.role
        member.role = self.char.roles[member.name] or member.role
    end
    for name in pairs(self.char.roles) do
        if not present[name] then self.char.roles[name] = nil end
    end
    local before = self.needed
    self.members = members
    local size = self:FollowsListing() and self.listing and Adapter.Slots(self.listing.ids or {}) or 0
    self.partySize = size > Logic.PARTY_SIZE and size or nil
    self.needed, self.counts, self.unknown = Logic.PartyNeeds(members, self.partySize)
    for _, role in ipairs(Logic.ROLES) do
        if before and before[role] ~= self.needed[role] then self.manual[role] = nil end
    end
end

function Core:SetRole(name, role)
    self.char.roles[name] = role
    self:UpdateParty()
    self:Redraw()
end

function Core:IsExpanded(role)
    if self.manual[role] ~= nil then return self.manual[role] end
    return not Logic.SLOTS[role] or self.needed[role]
end

function Core:ToggleRole(role)
    self.manual[role] = not self:IsExpanded(role)
    self:Redraw()
end

-- "guild", "friend" or nil
function Core:Relation(name)
    local relation = self.relations[name]
    if relation == nil and not self.restricted then
        self.friends = self.friends or Adapter.Friends()
        relation = self.friends[name] and "friend" or Adapter.IsGuildMember(name) and "guild" or false
        self.relations[name] = relation
    end
    return relation or nil
end

local UNREACHABLE_FOR = 15 * 60 -- the game said it can't reach them: off the list for a while
function Core:IsHidden(name)
    local gone = self.unreachable and (self.unreachable[name] or self.unreachable[Adapter.Short(name) or ""])
    if gone and GetTime() - gone < UNREACHABLE_FOR then return true end
    return self.hiddenNow[name] or self.db.hidden[Adapter.NameKey(name)] or false
end


-- Someone's level, if the LFG tool, another LFG Radar user or the guild roster tells us.
function Core:KnownLevel(name)
    local peer = Peers.heard[name]
    if peer and (peer.level or 0) > 0 then return peer.level end
    for _, results in ipairs({ self.players, self.listedGroups }) do
        for _, entry in pairs(results) do
            if (entry.name or entry.leader) == name and (entry.level or 0) > 0 then return entry.level end
        end
    end
    return Adapter.GuildLevel(name)
end

-- Leaves out players the user hid and those the filters exclude. Filters apply to people, not to groups that recruit.
-- left: set that collects the names the filters leave out.
function Core:Sift(list, wanted, left)
    local kept, isFiltered = {}, self:IsFiltered()
    for id, entry in pairs(list) do
        local name = entry.name or entry.leader
        local isListed = entry.kind == "LFG" and left[name] -- a filter already left this person out
        if not isListed and (not name or not self:IsHidden(name)) then
            if entry.roles and entry.kind ~= "LFM" and not Logic.Passes(entry, self.char) then
                if name and (Logic.Matches(entry, wanted) or not isFiltered and #entry.activityIDs == 0) then left[name] = true end
            else
                entry.known = name and self:Relation(name)
                kept[id] = entry
            end
        end
    end
    return kept
end

-- quiet: the user changed what is shown, so nobody who appears now is news.
function Core:Redraw(quiet)
    if not self.needed then return end
    self.restricted = Adapter.IsRestricted()
    if not self.restricted then self.zone = Adapter.OwnZone() end
    local wanted = self:WantedActivities()
    local hidden, party = {}, {} -- people who need no row of their own: our party, and for chat also anyone listed already
    for _, member in ipairs(self.members) do hidden[member.name], party[member.name] = true, true end
    local heard = Peers.heard
    local og = ns.Link:Heard()
    if next(og) then -- OpenGroup players, unless the LFG tool or LFG Radar already shows them
        heard = {}
        for name, entry in pairs(Peers.heard) do heard[name] = entry end
        local shown = {}
        for _, results in ipairs({ self.players, self.listedGroups }) do
            for _, result in pairs(results) do shown[result.name or result.leader or ""] = true end
        end
        for name, entry in pairs(og) do
            if not heard[name] and not shown[name] then heard[name] = entry end
        end
    end
    local players, listed = Logic.Merge(self.players, self.listedGroups, heard, self.refreshedAt, hidden)
    for name, post in pairs(self.heardPosts) do
        if post.unsure then Chat.Settle(post, self:KnownLevel(name)) end
    end
    local left = {}
    players, listed = self:Sift(players, wanted, left), self:Sift(listed, wanted, left)
    local posts = self:Sift(self.heardPosts, wanted, left)
    self.filteredOut = 0
    for name in pairs(left) do
        if not hidden[name] then self.filteredOut = self.filteredOut + 1 end
    end
    self.groups = Logic.GroupByRole(players, wanted)
    self.others = Logic.MatchingGroups(listed, wanted)
    for _, role in ipairs(Logic.ROLES) do
        for _, player in ipairs(self.groups[role]) do hidden[player.name] = true end
    end
    for _, group in ipairs(self.others) do
        if group.leader then hidden[group.leader] = true end
    end
    self.posts = Logic.MatchingPosts(posts, wanted, self:IsFiltered(), hidden)
    if quiet or not self.restricted then
        -- browsing while listed: alerts stay with the listing
        local alertWanted, alertPosts = self:AlertActivities(), self.posts
        if alertWanted ~= wanted then alertPosts = Logic.MatchingPosts(posts, alertWanted, true, party) end
        local now = GetTime()
        local news, present = {}, {}
        for id, player in pairs(players) do
            if quiet or player.peer or self.live and self.status == "ok" then news[id] = player end
            present[#present + 1] = player
        end
        for _, post in pairs(self.heardPosts) do present[#present + 1] = post end
        for _, post in ipairs(alertPosts) do
            if post.kind == "LFG" and (quiet or now - post.heardAt < POST_NEWS) then news[#news + 1] = post end
        end
        Logic.ForgetGone(self.alerted, present, now, FORGET_AFTER)
        local fresh = Logic.NewMatches(Logic.GroupByRole(news, alertWanted), self.needed, self.alerted, now)
        if #fresh > 0 and not quiet and self:IsVisible() then
            if self.db.sound then Adapter.PlayAlertSound(self.db.soundKey) end
            if self.db.flash then
                UI:Flash()
                Adapter.FlashIcon()
            end
        end
    end
    UI:Render(self)
end

-- Call before changing what is shown: news that waits to be drawn still gets its alert.
local function drawNews()
    if redrawQueued then Core:Redraw() end
end

-- Filters: a level or nil for no limit. The other end moves along so that the range is never empty.
function Core:SetLevels(low, high)
    if low and high and low > high then
        if low ~= self.char.minLevel then high = low else low = high end
    end
    drawNews()
    self.char.minLevel, self.char.maxLevel = low, high
    self:Redraw(true)
end

function Core:ToggleClass(classFile)
    drawNews()
    self.char.hiddenClasses[classFile] = not self.char.hiddenClasses[classFile] or nil
    self:Redraw(true)
end

-- The class filter's "All" box: true when every class shows, false when none does, "some" between.
function Core:ClassesState()
    local shown, total = 0, 0
    for _, class in ipairs(Adapter.Classes()) do
        total = total + 1
        if not self.char.hiddenClasses[class.file] then shown = shown + 1 end
    end
    return shown == total or shown > 0 and "some"
end

-- Ticking "All": every class when not all show (a dash selects all), none when all do.
function Core:ToggleAllClasses()
    drawNews()
    local hidden = {}
    if self:ClassesState() == true then for _, class in ipairs(Adapter.Classes()) do hidden[class.file] = true end end
    self.char.hiddenClasses = hidden
    self:Redraw(true)
end

function Core:ClearFilters()
    drawNews()
    self.char.minLevel, self.char.maxLevel, self.char.hiddenClasses = nil, nil, {}
    self:Redraw(true)
end

function Core:Hide(name, always)
    drawNews()
    if always then self.db.hidden[Adapter.NameKey(name)] = name else self.hiddenNow[name] = true end
    self:Redraw(true)
end

-- Everyone the user hid: sorted array of { name, key }, where key is nil for this session only.
function Core:HiddenPlayers()
    local list = {}
    for name in pairs(self.hiddenNow) do list[#list + 1] = { name = name } end
    for key, name in pairs(self.db.hidden) do list[#list + 1] = { name = name, key = key } end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return (a.key or "") < (b.key or "")
    end)
    return list
end

function Core:Unhide(entry)
    drawNews()
    if entry.key then self.db.hidden[entry.key] = nil else self.hiddenNow[entry.name] = nil end
    self:Redraw(true)
end

function Core:UnhideAll()
    drawNews()
    self.hiddenNow, self.db.hidden = {}, {}
    self:Redraw(true)
end

function Core:ToggleLanguages()
    self.db.everyLanguage = not self.db.everyLanguage
    self:Refresh() -- the menu click is a real click, so searching is allowed here
end

local VERB = { TANK = "tank", HEALER = "heal", DAMAGER = "DPS" }
local NOUN = { TANK = "tank", HEALER = "healer", DAMAGER = "DPS" }

-- Classes that can only deal damage: "DPS" says nothing a class name does not.
local DPS_ONLY = { HUNTER = true, MAGE = true, WARLOCK = true, ROGUE = true }

local function roleWords(roles, words, only)
    local list = {}
    for _, role in ipairs(Logic.ROLES) do
        if roles[role] and (not only or only[role]) then list[#list + 1] = words[role] end
    end
    if #list < 2 then return list[1] or "" end
    return table.concat(list, ", ", 1, #list - 1) .. " or " .. list[#list] -- "tank, heal or DPS"
end

-- The ready-made message for a row: an offer to a player, or a request to join a group.
-- Also the dungeons both sides are listed for; pick names one of them when there are several.
function Core:WhisperText(line, pick)
    if not self.db.fillWhisper then return "", {} end
    local entry = line.player or line.post or line.group
    local joining = line.group ~= nil or entry.kind == "LFM"
    local wanted, shared = self:WantedActivities(), {}
    for _, id in ipairs(entry.activityIDs) do
        if wanted[id] then shared[#shared + 1] = id end
    end
    local role
    if joining then
        local roles = Adapter.OwnRoles()
        for _, member in ipairs(self.members) do
            if member.isPlayer and member.assigned then roles = { [member.assigned] = true } end
        end
        role = roleWords(roles, NOUN)
        local several = 0
        for _, on in pairs(roles) do if on then several = several + 1 end end
        if several > 1 then role = "can " .. roleWords(roles, VERB) end -- willing to do any of them
        if role == NOUN.DAMAGER and DPS_ONLY[select(2, UnitClass("player"))] then role = "" end
    else
        role = line.offers and VERB[line.offers] or roleWords(entry.roles, VERB, self.needed)
        if role == "" then role = roleWords(entry.roles, VERB) end
        if role == "" or role == VERB.DAMAGER and DPS_ONLY[entry.classFile] then role = "join" end
    end
    local class, level = Adapter.Self()
    local one = pick or #shared == 1 and shared[1] or nil
    local slots = one and Adapter.Slots({ one }) or 0
    return Logic.FillText(joining and (self.db.joinText or Logic.JOIN_TEXT) or self.db.recruitText or Logic.RECRUIT_TEXT, {
        dungeon = one and Adapter.ActivityName(one) or "a dungeon",
        role = role,
        class = class or "",
        level = tostring(level or ""),
        size = #self.members .. "/" .. (slots > 0 and slots or Logic.PARTY_SIZE),
    }), shared
end

-- True while only certain activities are wanted, not everything for our level.
function Core:IsFiltered()
    if self.browse then return self.browse.ids ~= nil end
    return self:FollowsListing() or self.char.activityID ~= nil
end

-- shard: the shard the post was heard on, when the channel name or say/yell tells us.
function Core:HearPost(place, text, sender, guid, shard)
    if not self.db.chat or not place then return end
    local line = Adapter.ReadChat(text, sender, guid)
    if not line then return end
    if not self.activityNames then
        local names = Chat.Names(Adapter.AllActivities())
        if #names == 0 then return end -- the client has not loaded them yet
        self.activityNames = names
    end
    local post = Chat.Parse(line.text, self.activityNames)
    if not post then return end
    if not self.heardPosts[line.name] then
        local count, oldest = 0, nil
        for name, other in pairs(self.heardPosts) do
            count = count + 1
            if not oldest or other.heardAt < self.heardPosts[oldest].heardAt then oldest = name end
        end
        if count >= MAX_POSTS then self.heardPosts[oldest] = nil end
    end
    post.name, post.classFile, post.text = line.name, line.classFile, strtrim(Chat.Clean(line.text))
    post.place, post.heardAt, post.shard = place, GetTime(), shard
    self.heardPosts[line.name] = post
    self:StartTicking()
    self:QueueRedraw()
end

function Core:ToggleChat()
    self.db.chat = not self.db.chat
    if not self.db.chat then self.heardPosts = {} end
    self:QueueRedraw()
end

-- Chat posts only arrive from channels we are in, and realm sharing needs its hidden channel.
-- Joins once a session, after the game's own channels, so leaving by hand lasts until the next login.
function Core:JoinChannels()
    if self.joining then return end
    local tries = 0
    local function wanted()
        return self.db.joinLFG and not self.joinedLFG,
            self.db.share and self.db.shareRealm and (not Adapter.InNet() or ns.LayerCake:On() and not ns.LayerCake.InChannel())
    end
    local function try()
        self.joining = false
        local lfg, net = wanted()
        if lfg then self.joinedLFG = Adapter.JoinLFGChannel() end
        if net then Adapter.JoinNet(tries >= 2) end -- asked after LookingForGroup, so that one gets the lower number
        if net and Adapter.InNet() then ns.LayerCake:Join() end -- LayerCake's channel last: ours keeps its number
        tries = tries + 1
        lfg, net = wanted()
        if not (lfg or net) or tries >= JOIN_TRIES then return end
        self.joining = true
        C_Timer.After(JOIN_WAIT, try)
    end
    if not (wanted()) and not select(2, wanted()) then return end
    self.joining = true
    C_Timer.After(JOIN_WAIT, try)
end

function Core:ToggleJoinLFG()
    self.db.joinLFG = not self.db.joinLFG
    self.joinedLFG = nil
    self:JoinChannels()
end

-- While there is something that ages or needs repeating, look at it now and then. Never searches.
function Core:StartTicking()
    if self.ticking then return end
    self.ticking = true
    C_Timer.After(TICK, function()
        self.ticking = false
        local now = GetTime()
        for name, post in pairs(self.heardPosts) do
            if now - post.heardAt > POST_KEPT then self.heardPosts[name] = nil end
        end
        Peers:Prune(now)
        ns.LayerCake:Prune(now)
        Peers:Update() -- keeps ticking while we are listed
        if next(self.heardPosts) or next(Peers.heard) or next(Peers.results) or next(ns.LayerCake.listings) then self:StartTicking() end
        self:QueueRedraw()
    end)
end

-- Several events can arrive in one frame; draw once.
function Core:QueueRedraw()
    if redrawQueued then return end
    redrawQueued = true
    C_Timer.After(0, function()
        redrawQueued = false
        Core:Redraw()
    end)
end

local frame = CreateFrame("Frame")
local handlers = {}

-- The game said it can't reach this player: off the list for a while, back if they turn up again later.
function handlers.CHAT_MSG_SYSTEM(message)
    local name = Adapter.UnreachableName(message)
    if not name then return end
    Core.unreachable = Core.unreachable or {}
    Core.unreachable[name] = GetTime()
    local short = Adapter.Short(name)
    if short then Core.unreachable[short] = GetTime() end
    Core:QueueRedraw()
end

function handlers.ADDON_LOADED(name)
    if Core.db and not Core.watching then
        Core.watching = Adapter.WatchNativeWindow(function() if not Core:TakeOverGameWindow() then Core:UpdateUsingLFG() end end)
        if Core.watching then Core:UpdateUsingLFG() end
    end
    if name ~= ADDON then return end
    LFGRadarDB = fill(LFGRadarDB or {}, { sound = true, flash = true, soundKey = "READY_CHECK", reminderKey = "MAP_PING", shown = true, autoShow = true, mini = false,
        groupFinderKey = true, chat = true, share = true, shareRealm = true, joinLFG = true, everyLanguage = true, fillWhisper = true, hidden = {},
        minimap = { angle = 200 } })
    LFGRadarCharDB = fill(LFGRadarCharDB or {}, { categoryID = DUNGEONS, roles = {}, hiddenClasses = {} })
    Core.db, Core.char = LFGRadarDB, LFGRadarCharDB
    UI:Create(Core)
    ns.LayerCake:Start(Core)
    Peers:Start(Core)
    Core.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
    ns.Link:Init(Core)
    C_Timer.After(5, function() if Adapter.OpenGroupLoaded() then ns.Link:StartTicking() end end)
    C_Timer.After(20, function() ns.Link:Greet() end)
    Core.reminderFrom = GetTime()
    C_Timer.NewTicker(5, function() Core:RemindRefresh() end)
    Adapter.OnAnySearch(searchStarted)
    if Core.db.groupFinderKey then Core:ApplyGroupFinderKey() end
    Core.watching = Adapter.WatchNativeWindow(function() if not Core:TakeOverGameWindow() then Core:UpdateUsingLFG() end end)
    if Core.db.share and Core.db.shareRealm and not Core.db.realmNotice then -- new in 0.2.0, on unless turned off
        C_Timer.After(15, function()
            Core.db.realmNotice = true -- only once it was shown
            print("|cffffd100LFG Radar:|r While you are listed in LFG, your listing is now shared with LFG Radar users on the whole realm, not only your guild. Turn it off under Settings > Also outside my guild.")
        end)
    end
    for event in pairs(handlers) do
        if event ~= "ADDON_LOADED" then frame:RegisterEvent(event) end
    end
end

-- The game just told us about this listing, so what the guild said earlier is out of date.
local function forgetHeard(result)
    local name = result and (result.name or result.leader)
    if name then Peers.heard[name] = nil end
end

local function partyChanged()
    Core:UpdateParty()
    Peers:Update()
    Core:QueueRedraw()
end
function handlers.PLAYER_ENTERING_WORLD()
    Core:UpdateListing()
    partyChanged()
    Core:UpdateUsingLFG()
    Core:JoinChannels()
end
function handlers.WHO_LIST_UPDATE() UI:ShowWhoResults() end
function handlers.LFG_LIST_ACTIVE_ENTRY_UPDATE()
    -- the drawer shows the listing as the game has it now, but not while you are changing it there: the game
    -- sends this often while listed, and your ticks would be lost
    if not UI.drawerShown then Core:ForgetDraft() end
    UI:RenderDrawer()
    Core:UpdateListing()
    Core:UpdateUsingLFG()
    Peers:Update()
end
handlers.GROUP_ROSTER_UPDATE = partyChanged
handlers.PLAYER_ROLES_ASSIGNED = partyChanged
handlers.ROLE_CHANGED_INFORM = partyChanged
handlers.LFG_LIST_ROLE_UPDATE = partyChanged
function handlers.ADDON_RESTRICTION_STATE_CHANGED(kind, state)
    -- Combat is about to be restricted: hand the controller back and step aside while that is still allowed.
    local combat = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Combat
    local states = Enum and Enum.AddOnRestrictionState
    if combat and kind == combat and states then
        if state == states.Activating then UI:HideForCombat()
        elseif state == states.Inactive then UI:ShowAfterCombat() end
    end
    Core:UpdateListing()
    if Core.live and not Adapter.IsRestricted() then -- changes were hidden from us in there
        Core.players, Core.listedGroups = Adapter.ReadResults()
        for _, results in ipairs({ Core.players, Core.listedGroups }) do
            for _, result in pairs(results) do forgetHeard(result) end
        end
    end
    partyChanged()
end

local function activitiesChanged()
    Core.wanted, Core.activityNames = nil, nil
    if Core.browse then Core.browse.wanted = nil end
    Core:QueueRedraw()
end
handlers.LFG_LIST_AVAILABILITY_UPDATE = activitiesChanged
handlers.PLAYER_LEVEL_UP = activitiesChanged

handlers.LFG_LIST_SEARCH_RESULTS_RECEIVED = searchFinished
handlers.LFG_LIST_SEARCH_FAILED = searchFailed

local function relationsChanged()
    Core.relations, Core.friends = {}, nil
    if Core:IsVisible() then Core:QueueRedraw() end
end
handlers.FRIENDLIST_UPDATE = relationsChanged
handlers.BN_FRIEND_INFO_CHANGED = relationsChanged
handlers.GUILD_ROSTER_UPDATE = relationsChanged
function handlers.PLAYER_GUILD_UPDATE()
    Peers:Update()
    relationsChanged()
end
function handlers.ZONE_CHANGED_NEW_AREA()
    Core.shardSeen = nil -- a new zone may be another shard; the channel names say again
    Core:QueueRedraw() -- marks players in the same zone
end

function handlers.LFG_LIST_SEARCH_RESULT_UPDATED(resultID)
    if not Core.live or Adapter.IsRestricted() then return end
    local old = Core.players[resultID] or Core.listedGroups[resultID]
    local player, group = Adapter.ReadPlayer(resultID), Adapter.ReadGroup(resultID)
    Core.players[resultID], Core.listedGroups[resultID] = player, group -- a solo player can become a group, and back
    forgetHeard(old)
    forgetHeard(player or group)
    Core:QueueRedraw()
end

function handlers.CHAT_MSG_CHANNEL(text, sender, _, channelName, _, _, _, _, base, _, _, guid)
    local shard = Adapter.NoteChatChannel(channelName, base)
    if shard then Core.shardSeen = shard end
    Peers:Hello()
    Core:HearPost(Adapter.ChannelLabel(channelName), text, sender, guid, shard)
end
-- A party invite: what LFG Radar knows the inviter is looking for, shown beside the game's invite.
-- Looking for a group: listed, or searched with LFG Radar in the last few minutes.
local LOOKING_FOR = 10 * 60
function Core:LookingForGroup()
    if C_LFGList.HasActiveEntryInfo() then return true end
    return self.refreshedAt ~= nil and GetTime() - self.refreshedAt < LOOKING_FOR
end

function handlers.PARTY_INVITE_REQUEST(name, _, _, _, _, isCrossShard)
    if Adapter.IsSecret(name) or type(name) ~= "string" then return end
    if not Core:LookingForGroup() then return end -- an invite out of the blue: no dungeon note about it
    UI:ShowInvite(name, Core:InviteInfo(name), not Adapter.IsSecret(isCrossShard) and isCrossShard == true)
end
function handlers.PLAYER_REGEN_DISABLED() UI:HideForCombat() end
function handlers.PLAYER_REGEN_ENABLED()
    UI:ShowAfterCombat()
    if Core.keyPending then Core:ApplyGroupFinderKey() end
end
function handlers.PARTY_INVITE_CANCEL() UI:HideInvite() end
function handlers.GROUP_JOINED() UI:HideInvite() end

function handlers.CHAT_MSG_WHISPER(text, sender)
    if not Adapter.IsSecret(sender) then ns.Link:Contact(sender); Core:NoteWhisper(sender, text, false) end
end
function handlers.CHAT_MSG_WHISPER_INFORM(text, target)
    if not Adapter.IsSecret(target) then ns.Link:Contact(target); Core:NoteWhisper(target, text, true) end
end

-- Whisper conversations with people LFG Radar showed, kept for a week so they can be brought back.
local CHAT_DAYS, CHAT_MAX, CHAT_LINES = 7, 25, 60

-- The name as the game shows it: plain for our realm, with "-Realm" for another, both parts of a two-part name.
local function chatKey(name)
    return Adapter.Short(name) or name
end
Core.ChatKey = chatKey

-- Names LFG Radar shows right now, filled while drawing.
Core.onRadar = {}

function Core:Chats()
    local chats = self.db.whispers
    if not chats then chats = {}; self.db.whispers = chats end
    return chats
end

-- Records one whisper when it is with someone LFG Radar showed, or a conversation we already keep.
function Core:NoteWhisper(name, text, mine)
    if type(name) ~= "string" or Adapter.IsSecret(text) or type(text) ~= "string" then return end
    local key, chats = chatKey(name), self:Chats()
    self:TrimChats() -- an expired conversation starts over
    local chat = chats[key]
    if not chat then
        if not self.onRadar[key] then return end
        chat = { lines = {} }
        chats[key] = chat
    end
    chat.target, chat.at, chat.closed = name, time(), nil -- a new line brings a closed conversation back
    if not mine then chat.replied = true end
    chat.lines[#chat.lines + 1] = { time(), mine and 1 or 0, text }
    while #chat.lines > CHAT_LINES do table.remove(chat.lines, 1) end
    self:TrimChats()
    UI:WhisperArrived(key, mine)
end

function Core:TrimChats()
    local chats, list = self:Chats(), {}
    for key, chat in pairs(chats) do
        if not chat.at or time() - chat.at > CHAT_DAYS * 86400 then chats[key] = nil else list[#list + 1] = key end
    end
    table.sort(list, function(a, b) return chats[a].at > chats[b].at end)
    for i = #list, CHAT_MAX + 1, -1 do chats[list[i]] = nil; list[i] = nil end -- the oldest go, from the list too
    return list
end

-- Everything LFG Radar knows about what someone is listed for: { activityIDs, size, slots, counts, kind, from, age }.
-- nil when we have nothing on them; we never guess.
function Core:InviteInfo(name)
    local key = chatKey(name) -- plain for our realm, "Name-Realm" for another: a different realm is a different person
    local function same(other) return type(other) == "string" and chatKey(other) == key end
    local now, best = GetTime(), nil
    local function offer(info)
        if info and info.activityIDs and info.activityIDs[1] and (not best or info.age < best.age) then best = info end
    end
    local searched = self.refreshedAt and now - self.refreshedAt or math.huge
    for _, group in pairs(self.listedGroups or {}) do
        local match = same(group.leader)
        for _, member in ipairs(group.members or {}) do match = match or same(member) end
        if match then
            offer({ activityIDs = group.activityIDs, size = group.size, slots = group.slots, counts = group.counts,
                kind = "group", from = "the LFG tool", age = searched, current = searched < STALE_AFTER })
        end
    end
    for _, player in pairs(self.players or {}) do
        if same(player.name) then
            offer({ activityIDs = player.activityIDs, kind = "player", from = "the LFG tool", age = searched, current = searched < STALE_AFTER })
        end
    end
    for other, entry in pairs(Peers.heard or {}) do
        if same(other) then
            offer({ activityIDs = entry.activityIDs, size = entry.size, kind = (entry.size or 1) > 1 and "group" or "player",
                from = "LFG Radar", age = now - (entry.heardAt or now), current = true })
        end
    end
    for other, entry in pairs(ns.Link:Heard()) do
        if same(other) then
            offer({ activityIDs = entry.activityIDs, size = entry.size, kind = (entry.size or 1) > 1 and "group" or "player",
                from = "OpenGroup", age = now - (entry.heardAt or now), current = not entry.passedOn })
        end
    end
    for other, post in pairs(self.heardPosts or {}) do
        if same(other) then offer({ activityIDs = post.activityIDs, kind = post.kind, from = "chat", age = now - post.heardAt }) end
    end
    -- What they told us in a whisper, read the same way as a chat post.
    local chat = self.db.whispers and self.db.whispers[key]
    if chat and not self.activityNames then
        local names = Chat.Names(Adapter.AllActivities())
        if #names > 0 then self.activityNames = names end
    end
    if chat and self.activityNames then
        for i = #chat.lines, math.max(1, #chat.lines - 5), -1 do
            local line = chat.lines[i]
            local post = line[2] == 0 and Chat.Parse(line[3], self.activityNames)
            if post and post.activityIDs[1] then
                offer({ activityIDs = post.activityIDs, kind = post.kind, from = "their whisper", age = time() - line[1] })
                break
            end
        end
    end
    return best
end

-- What a row says about our whispers with that name: nil, "sent" or "replied".
function Core:ChatState(name)
    local chat = name and self.db.whispers and self.db.whispers[chatKey(name)]
    if not chat or #chat.lines == 0 then return nil end -- opened but nothing sent yet
    return chat.replied and "replied" or "sent"
end
function handlers.CHAT_MSG_SAY(text, sender, _, _, _, _, _, _, _, _, _, guid)
    Core:HearPost("Say", text, sender, guid, Core:Shard()) -- close enough to hear: our shard
end
function handlers.CHAT_MSG_YELL(text, sender, _, _, _, _, _, _, _, _, _, guid)
    Core:HearPost("Yell", text, sender, guid, Core:Shard())
end
function handlers.UPDATE_MOUSEOVER_UNIT() ns.Link:NoteNearby("mouseover") end
function handlers.NAME_PLATE_UNIT_ADDED(unit) ns.Link:NoteNearby(unit) end

function handlers.CHAT_MSG_ADDON(prefix, text, distribution, sender, target, _, localID, channelName)
    local lc, changed = ns.LayerCake:Receive(prefix, text, distribution, sender)
    if lc then
        if changed then Core:StartTicking(); Core:QueueRedraw() end
        return
    end
    local og, from = Adapter.ReadOGMessage(prefix, text, distribution, sender)
    if og then
        if ns.Link:Receive(og, from) then Core:StartTicking(); Core:QueueRedraw() end
        return
    end
    Adapter.NoteEcho(prefix, text, distribution)
    local message, name, viaNet = Adapter.ReadPeerMessage(prefix, text, distribution, sender, target, localID, channelName)
    if message and Peers:Receive(message, name, viaNet) then
        Core:StartTicking()
        Core:QueueRedraw()
    end
end
-- The hidden channel: tell the realm as soon as we are in, and leave again if sharing was turned off meanwhile.
function handlers.CHAT_MSG_CHANNEL_NOTICE(kind, _, _, channel, _, _, _, _, base)
    if not Adapter.IsNetNotice(kind, channel, base) or kind ~= "YOU_JOINED" and kind ~= "YOU_CHANGED" then return end
    if Core.db.share and Core.db.shareRealm then Peers:Joined() else Adapter.LeaveNet() end
end
-- The game stopped something in LFG Radar's name: say what, once each, so it can be reported and fixed.
local blockedSaid = {}
local function blocked(addon, action)
    if addon ~= ADDON then return end
    searchFailed()
    action = tostring(action or "?")
    if blockedSaid[action] then return end
    blockedSaid[action] = true
    say("the game blocked " .. action .. (Adapter.GamepadUI() and " (controller mode)" or "") .. ". Please tell the author what you were doing.")
end
handlers.ADDON_ACTION_BLOCKED, handlers.ADDON_ACTION_FORBIDDEN = blocked, blocked

frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)

function LFGRadar_Refresh() Core:Refresh() end
-- A post asking for the roles the party misses, for the activity we look for; nil if nothing is missing.
function Core:LFMText()
    if not self.counts or not self.members or Adapter.IsRestricted() then return nil end -- the party may have changed unseen
    local id = self:FollowsListing() and self.listing.ids[1] or self.char.activityID
    return Logic.LFMText(id and Adapter.ActivityName(id), self.counts, #self.members, id and Adapter.Slots({ id }))
end

-- Our shard: from the channel list, or from the last chat line that carried it; nil if neither says.
function Core:Shard()
    return Adapter.Shard() or self.shardSeen
end

-- After the player hides LFG Radar: how to get it back, in their own chat frame only.
function Core:TellHowToReopen()
    local ways = "Type /radar to show it again" .. (self.db.minimap and not self.db.minimap.hide and ", or click its minimap button" or "") .. "."
    if self.db.autoShow then ways = ways .. " It also comes back the next time you open the Group Finder." end
    print("|cffffd100LFG Radar:|r Hidden. " .. ways)
end

-- Settings > "Group Finder key opens LFG Radar": the game's own key (I) then opens LFG Radar. An override
-- binding, so the game's key setting is untouched and comes back when this is off. Bindings can't change in
-- combat, so a change made then waits until combat ends.
local keyOwner
function Core:ApplyGroupFinderKey()
    if InCombatLockdown() then self.keyPending = true; return end
    self.keyPending = nil
    if not keyOwner then
        keyOwner = CreateFrame("Frame")
        local button = CreateFrame("Button", "LFGRadarKeyButton", UIParent)
        button:RegisterForClicks("AnyDown", "AnyUp")
        Core.keyButton = button
        button:SetScript("OnClick", function(_, _, down)
            if down == false then return end -- once per key press
            Core:GroupFinderKey()
        end)
    end
    ClearOverrideBindings(keyOwner)
    if not self.db.groupFinderKey then return end
    for _, key in ipairs({ GetBindingKey("TOGGLEGROUPFINDER") }) do
        SetOverrideBindingClick(keyOwner, false, key, "LFGRadarKeyButton")
    end
end

-- The I key: LFG Radar opens or closes with the game window's own sounds. In combat LFG Radar stays hidden,
-- so the game's window opens as usual.
function Core:GroupFinderKey()
    if InCombatLockdown() or UI.combatHidden then Adapter.OpenGameListing(true); return end
    local show = not self:IsVisible()
    if SOUNDKIT then PlaySound(show and SOUNDKIT.IG_CHARACTER_INFO_OPEN or SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end
    self:SetVisible(show)
end

-- The game's LFG button and any other way in: its window gives way to LFG Radar, out of combat, unless we
-- opened it ourselves (the Comment fallback, "The game's LFG window"). Its own sounds have played already.
function Core:TakeOverGameWindow()
    if not (self.db.groupFinderKey and Adapter.GameWindowShown() and not Adapter.letGameWindow) then return false end
    -- In controller mode the game's own focus code follows its window, and hiding it from here is blocked.
    if Adapter.GamepadUI() then return false end
    if InCombatLockdown() or UI.combatHidden then return false end
    local was = self:IsVisible()
    Adapter.HideGameWindow()
    self:UpdateUsingLFG()
    self:SetVisible(not was)
    return true
end

function handlers.UPDATE_BINDINGS() if Core.db and Core.db.groupFinderKey then Core:ApplyGroupFinderKey() end end

function LFGRadar_Toggle()
    local show = not Core:IsVisible()
    Core:SetVisible(show)
    if not show and not UI.combatHidden then Core:TellHowToReopen() end
end

-- Key bindings (Key Bindings > AddOns > LFG Radar), which a controller can use too.
BINDING_HEADER_LFGRADAR = "LFG Radar"
BINDING_NAME_LFGRADAR_TOGGLE = "Show or hide LFG Radar"
BINDING_NAME_LFGRADAR_FOCUS = "Controller: go into LFG Radar"
BINDING_NAME_LFGRADAR_REFRESH = "Refresh"
BINDING_NAME_LFGRADAR_WHISPERS = "Open whispers"
BINDING_NAME_LFGRADAR_SETTINGS = "Open settings"
BINDING_NAME_LFGRADAR_UP = "Scroll the list up"
BINDING_NAME_LFGRADAR_DOWN = "Scroll the list down"

function LFGRadar_Binding(what)
    if what == "toggle" then LFGRadar_Toggle()
    elseif what == "focus" then -- show the window if needed, then hand it the game's controller focus
        if UI.combatHidden then return end
        if not Core:IsVisible() then Core:SetVisible(true) end
        if not UI:GamepadFocus(Core.db.mini and UI.miniFrame or UI.frame) then
            print("|cffffd100LFG Radar:|r " .. (UI.GAMEPAD_FOCUS and "The controller can go into LFG Radar when the game's controller mode is on and you are out of combat."
                or "Controller focus is turned off for now while a problem with the game's controller mode is fixed. Use the trackpad or mouse."))
        end
    elseif what == "refresh" then Core:Refresh()
    elseif what == "whispers" then UI:OpenWhispers()
    elseif what == "settings" then UI:OpenSettings()
    elseif what == "up" then UI:ScrollBy(-3)
    elseif what == "down" then UI:ScrollBy(3) end
end

SLASH_LFGRADAR1 = "/lfgradar"
SLASH_LFGRADAR2 = "/radar"
SlashCmdList.LFGRADAR = function(text)
    local command = strtrim(text or ""):lower()
    if command == "reset" then
        UI:ResetPosition()
    elseif command == "mini" then
        UI:ToggleMini()
    elseif command:match("^look") then
        local name = command:match("^look%s+(%a+)")
        if name and ns.Theme.Looks[name] then
            Core.db.buttonLook = name
            print("|cffffd100LFG Radar:|r Buttons will use the " .. name .. " look. Type /reload to see it.")
        else
            print("|cffffd100LFG Radar:|r /radar look tinted, /radar look edged or /radar look deep (now: "
                .. (Core.db.buttonLook or ns.Theme.look) .. ")")
        end
    elseif command == "shard" then
        local lines = {}
        local shard, from = Adapter.Shard()
        lines[1] = shard and string.format("Your shard: %d (from the %s)", shard, from)
            or Core.shardSeen and string.format("Your shard: %d (from chat)", Core.shardSeen) or "Your shard: not found"
        for _, line in ipairs(Adapter.ShardReport()) do lines[#lines + 1] = line end
        lines[#lines + 1] = "Game rules number: " .. tostring(Adapter.GameMode() or "not available")
        lines[#lines + 1] = "Roles ticked in the LFG window: " .. Adapter.LfgRolesText()
        lines[#lines + 1] = "LFG Radar " .. tostring(Core.version)
        for _, line in ipairs(lines) do print("|cffffd100LFG Radar:|r " .. line) end
        UI:ShowReport("/radar shard", lines)
    elseif command == "users" then
        local lines = UI.ShardLines(Core)
        for _, line in ipairs(lines) do print("|cffffd100LFG Radar:|r " .. line) end
        UI:ShowReport("/radar users", lines)
    elseif command == "w" or command == "whispers" then
        UI:OpenWhispers()
    elseif command == "lc" or command == "layercake" then
        local lc, lines = ns.LayerCake, {}
        local function say(line) print("|cffffd100LFG Radar:|r " .. line); lines[#lines + 1] = line end
        if not lc:On() then say("Reading LayerCake listings is off (Settings > Sharing).") end
        say(string.format("LayerCake channel: %s. LayerCake users heard in the last 15 minutes: %d.",
            lc.InChannel() and "joined" or "not joined", lc:Users()))
        local shown, wanted, total, missing, all = {}, Core:WantedActivities(), 0, 0, 0
        for _, results in ipairs({ Core.players or {}, Core.listedGroups or {} }) do
            for _, result in pairs(results) do shown[Core.ChatKey(result.name or result.leader or "")] = true end
        end
        for leader, l in pairs(lc.listings) do
            all = all + 1
            if wanted[l.activity] then
                total = total + 1
                if not shown[Core.ChatKey(leader)] then missing = missing + 1 end
            end
        end
        say(string.format("Listings passed on: %d. For the dungeons you searched: %d, of them %d not in your LFG tool's results.", all, total, missing))
        UI:ShowReport("/radar lc", lines)
    elseif command == "og" or command == "opengroup" then
        local lines = {}
        local function say(line)
            print("|cffffd100LFG Radar:|r " .. line)
            lines[#lines + 1] = line
        end
        local Link = ns.Link
        if Adapter.OpenGroupLoaded() then
            say("OpenGroup is installed, so LFG Radar shows its listings and leaves the talking to it.")
        elseif not Link:On() then
            say("Turn on Settings > Also outside my guild to reach OpenGroup users.")
        else
            local peers, shards = 0, {}
            for _, peer in pairs(Link.peers) do
                peers = peers + 1
                if peer.shard then shards[peer.shard] = (shards[peer.shard] or 0) + 1 end
            end
            local listings, saved = 0, 0
            for _ in pairs(Link.listings) do listings = listings + 1 end
            for _ in pairs(Link.saved or {}) do saved = saved + 1 end
            say(string.format("OpenGroup users heard this session: %d (saved: %d). Listings from them: %d. Your shard: %s.", peers, saved,
                listings, tostring(Core:Shard() or "not known")))
            local unknown = peers
            for shard, count in pairs(shards) do say(string.format("  Shard %d: %d", shard, count)); unknown = unknown - count end
            if unknown > 0 then say(string.format("  Shard not said yet: %d (heard only passing on others' listings)", unknown)) end
            -- Which shards the listings themselves come from, including ones passed on by others.
            local byShard, passed, list = {}, 0, {}
            for _, l in pairs(Link.listings) do
                local key = l.shard and l.shard > 0 and l.shard or 0
                byShard[key] = (byShard[key] or 0) + 1
                if l.passedOn then passed = passed + 1 end
            end
            for shard, count in pairs(byShard) do list[#list + 1] = (shard == 0 and "unknown" or "shard " .. shard) .. ": " .. count end
            table.sort(list)
            if #list > 0 then say("Listings by shard: " .. table.concat(list, ", ") .. string.format(" (%d passed on by others)", passed)) end
            -- Does OpenGroup add anyone? Its listings for the dungeons we searched, against what the LFG tool found.
            local shown, wanted, total, missing, byShardNew, details = {}, Core:WantedActivities(), 0, 0, {}, {}
            for _, results in ipairs({ Core.players or {}, Core.listedGroups or {} }) do
                for _, result in pairs(results) do shown[Core.ChatKey(result.name or result.leader or "")] = true end
            end
            for name, entry in pairs(Link:Heard()) do
                local match = false
                for _, id in ipairs(entry.activityIDs or {}) do if wanted[id] then match = true end end
                if match then
                    total = total + 1
                    if not shown[Core.ChatKey(name)] then
                        missing = missing + 1
                        local raw = Link.listings[(name:match("^[^-]+"))] or {}
                        details[#details + 1] = string.format("  %s, %s, listed %s ago%s", name,
                            entry.shard and "shard " .. entry.shard or "shard not known", Logic.Duration(GetTime() - (entry.listedAt or GetTime())),
                            raw.via and raw.passedOn and ", passed on by " .. raw.via or entry.passedOn and ", passed on" or ", from them")
                        local key = entry.shard and "shard " .. entry.shard or "unknown shard"
                        byShardNew[key] = (byShardNew[key] or 0) + 1
                    end
                end
            end
            local parts = {}
            for key, count in pairs(byShardNew) do parts[#parts + 1] = key .. ": " .. count end
            table.sort(parts)
            say(string.format("For the dungeons you searched: %d OpenGroup listings, %d of them not in your LFG tool's results%s",
                total, missing, #parts > 0 and " (" .. table.concat(parts, ", ") .. ")" or ""))
            if #details > 0 then
                say("Your last Refresh: " .. (Core.refreshedAt and Logic.Duration(GetTime() - Core.refreshedAt) .. " ago" or "none yet"))
                for _, line in ipairs(details) do say(line) end
            end
            local sent = Link:Ping(function(name, shard, seconds)
                local known, mine = shard and shard > 0, Core:Shard()
                local line = string.format("Ping answered by %s on %s in %.1fs%s", name,
                    known and "shard " .. shard or "a shard it doesn't know yet", seconds,
                    known and mine and shard ~= mine and ": whispers reach other shards" or "")
                print("|cffffd100LFG Radar:|r " .. line)
                UI:AddReportLine(line)
            end)
            say(sent > 0 and string.format("Pinged %d of them; answers show here.", sent)
                or saved > 0 and "Nobody to ping yet: saved users got a hello at login and count once they answer."
                or "Nobody to ping yet: no OpenGroup user has said hello so far.")
        end
        say("LFG Radar " .. tostring(Core.version))
        UI:ShowReport("/radar og", lines)
    elseif command == "nettest" then
        Adapter.TestChannel(function(line) print("|cffffd100LFG Radar:|r " .. line) end)
    else
        LFGRadar_Toggle()
    end
end
