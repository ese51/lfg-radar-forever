-- My listing: a drawer that opens above the list, so the list stays in view. It lists us, changes the
-- listing or delists, with the game's own calls, from a click. The comment is typed in the game's window.
local _, ns = ...
local Logic, Adapter, Theme, UI = ns.Logic, ns.Adapter, ns.Theme, ns.UI
local C = Theme.Color

local LINE, PAD = 22, 6
local LABEL_W = 62
local COMMENT_H = 46
UI.DRAWER_H = PAD + LINE * 6 + COMMENT_H + 4 + 24 + PAD

local ROLE_TIP = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }

local function core() return UI.core end

-- A tick box like the settings window's: rounded, filled gold with a tick when on.
local function checkBox(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    local check = Theme.CheckBox(b, 12)
    check:SetPoint("LEFT", 0, 0)
    b.check = check
    -- b.mark:SetShown(on) ticks or clears the box
    b.mark = { shown = false, SetShown = function(self, on) self.shown = on and true or false; check:SetState(self.shown) end }
    return b
end

-- A label on the left and a chrome button filling the rest, which opens a menu.
local function choice(drawer, y, label, tip, open)
    local text = Theme.Font(drawer, "GameFontHighlightSmall", C.muted)
    text:SetPoint("TOPLEFT", 8, y - 4)
    text:SetText(label)
    local button = Theme.Chrome(drawer, 10, 18)
    button:SetPoint("TOPLEFT", 8 + LABEL_W, y)
    button:SetPoint("TOPRIGHT", -8, y)
    button.label = Theme.Font(button.content, "GameFontHighlightSmall", C.pillText)
    button.label:SetPoint("LEFT", 6, 0)
    button.label:SetPoint("RIGHT", -16, 0)
    local arrow = Theme.Chevron(button.content, 8, C.muted)
    arrow:SetPoint("RIGHT", -5, 0)
    arrow:SetRotation(-math.pi / 2)
    button:Paint()
    UI.Action(button, tip, function() open(button) end)
    button.open = function() open(button) end
    return button
end

local function refreshMenu() return MenuResponse and MenuResponse.Refresh or "refresh" end -- keeps the list open

function UI:CreateDrawer()
    local drawer = CreateFrame("Frame", nil, self.body)
    drawer:SetPoint("TOPLEFT", 3, -47)
    drawer:SetPoint("TOPRIGHT", -3, -47)
    drawer:SetHeight(self.DRAWER_H)
    drawer:SetFrameLevel(self.body:GetFrameLevel() + 30)
    Theme.Fill(drawer, "BACKGROUND", C.activity)
    Theme.Rule(drawer, "BOTTOM", C.goldRule)
    drawer:EnableMouse(true)
    drawer:Hide()
    -- the window hid or went small: the game gets its comment box back
    drawer:SetScript("OnHide", function() if self.drawerShown then self:ToggleDrawer(false) end end)
    self.drawer = drawer
    local y = -PAD

    drawer.kind = choice(drawer, y, "Type", "Dungeons, raids, quests and zones, battlegrounds or custom", function(owner)
        local d = core():Draft()
        UI.Menu(owner, function(_, root)
            root:CreateTitle("Type")
            for _, category in ipairs(Adapter.Categories()) do
                root:CreateRadio(category.name, function(id) return d.categoryID == id end, function(id)
                    if d.categoryID ~= id then d.categoryID, d.ids = id, {} end
                    if Adapter.AutoChoose(id) then
                        d.ids = {} -- Custom: everything in it, described by the comment
                        for _, activity in ipairs(Adapter.Activities(id, true)) do d.ids[#d.ids + 1] = activity.id end
                    end
                    self:RenderDrawer()
                end, category.id)
            end
        end)
    end)
    y = y - LINE

    drawer.acts = choice(drawer, y, "Activities", "What you are listed for: tick one or more", function(owner)
        local d = core():Draft()
        if Adapter.AutoChoose(d.categoryID) then return end
        UI.CheckList(owner, function(_, root)
            root:CreateTitle("Tick one or more")
            if root.SetScrollMode then root:SetScrollMode(400) end
            local db = core().db
            local shown = Adapter.Activities(d.categoryID, db.everyLevel)
            -- What is listed: kept apart from the ticks below it.
            root:CreateSwitch("Show activities for every level", function() return db.everyLevel end, function()
                db.everyLevel = not db.everyLevel
            end)
            root:CreateDivider()
            -- "All": ticks every activity shown, or clears them all; a dash when only some are ticked.
            local function state()
                local have, count = {}, 0
                for _, id in ipairs(d.ids) do have[id] = true end
                for _, activity in ipairs(shown) do if have[activity.id] then count = count + 1 end end
                return #shown > 0 and count == #shown or count > 0 and "some"
            end
            local items = root:CreateAllCheckbox("All", state, function()
                if state() == true then
                    for i = #d.ids, 1, -1 do d.ids[i] = nil end
                else
                    local have = {}
                    for _, id in ipairs(d.ids) do have[id] = true end
                    for _, activity in ipairs(shown) do if not have[activity.id] then d.ids[#d.ids + 1] = activity.id end end
                end
                self:RenderDrawer()
            end)
            for _, activity in ipairs(shown) do
                local id = activity.id
                items:CreateCheckbox(UI.Fitted(id, activity.name), function()
                    for _, picked in ipairs(d.ids) do if picked == id then return true end end
                    return false
                end, function()
                    for i, picked in ipairs(d.ids) do
                        if picked == id then table.remove(d.ids, i); self:RenderDrawer(); return refreshMenu() end
                    end
                    d.ids[#d.ids + 1] = id
                    self:RenderDrawer()
                    return refreshMenu()
                end)
            end
        end)
    end)
    y = y - LINE

    local rolesLabel = Theme.Font(drawer, "GameFontHighlightSmall", C.muted)
    rolesLabel:SetPoint("TOPLEFT", 8, y - 4)
    rolesLabel:SetText("Roles")
    drawer.roles = {}
    local x = 8 + LABEL_W
    for _, role in ipairs(Logic.ROLES) do
        local box = checkBox(drawer)
        box:SetPoint("TOPLEFT", x, y - 1)
        local icon = Theme.Icon(box, 14)
        Theme.SetRole(icon, role, false)
        icon:SetPoint("LEFT", 16, 0)
        box:SetWidth(34)
        UI.Tooltip(box, function()
            GameTooltip:SetText(ROLE_TIP[role])
            if IsInGroup() then GameTooltip:AddLine("In a group, roles come from the party.", 1, 1, 1, true) end
        end)
        box:SetScript("OnClick", function()
            if IsInGroup() then return end
            local d = core():Draft()
            d.roles[role] = not d.roles[role]
            self:RenderDrawer()
        end)
        drawer.roles[role] = box
        x = x + 44
    end
    y = y - LINE

    drawer.style = choice(drawer, y, "Playstyle", "How you like to play", function(owner)
        local d = core():Draft()
        UI.Menu(owner, function(_, root)
            root:CreateTitle("Playstyle")
            for _, p in ipairs(Adapter.PLAYSTYLES) do
                root:CreateRadio(p[2], function(id) return d.playstyle == id end, function(id) d.playstyle = id; self:RenderDrawer() end, p[1])
            end
        end)
    end)
    y = y - LINE

    drawer.voice = choice(drawer, y, "Voice chat", "Whether your group talks: none, Discord or the game's voice chat", function(owner)
        local d = core():Draft()
        UI.Menu(owner, function(_, root)
            root:CreateTitle("Voice chat")
            for _, v in ipairs(Adapter.VoiceModes()) do
                root:CreateRadio(v[2], function(id) return d.voice == id end, function(id) d.voice = id; self:RenderDrawer() end, v[1])
            end
        end)
    end)
    y = y - LINE

    local fresh = checkBox(drawer)
    fresh:SetPoint("TOPLEFT", 8, y - 1)
    fresh:SetWidth(160)
    local freshText = Theme.Font(fresh, "GameFontHighlightSmall", C.white)
    freshText:SetPoint("LEFT", 18, 0)
    freshText:SetText("New players welcome")
    fresh:SetScript("OnClick", function()
        local d = core():Draft()
        d.newPlayers = not d.newPlayers
        self:RenderDrawer()
    end)
    drawer.fresh = fresh
    y = y - LINE

    -- The comment: the game's own box sits here while the drawer is open (see UI:BorrowComment).
    drawer.commentSlot = CreateFrame("Frame", nil, drawer)
    drawer.commentSlot:SetPoint("TOPLEFT", 12, y - 2)
    drawer.commentSlot:SetPoint("TOPRIGHT", -12, y - 2)
    drawer.commentSlot:SetHeight(COMMENT_H - 4)
    drawer.noComment = Theme.Font(drawer, "GameFontDisableSmall", C.muted, "LEFT")
    drawer.noComment:SetPoint("TOPLEFT", 8, y - 4)
    drawer.noComment:SetPoint("TOPRIGHT", -8, y - 4)
    y = y - COMMENT_H - 4

    local function footButton(label, width, primary, tip, fn)
        local b = Theme.Chrome(drawer, width, 20, primary)
        b.label = Theme.Font(b.content, "GameFontNormalSmall", C.pillText)
        b.label:SetPoint("CENTER")
        b.label:SetText(label)
        b:Paint()
        UI.Action(b, tip, function() if not b.inactive then fn() end end)
        return b
    end
    -- Only when the game's comment box can't be borrowed: its window, where the box is.
    drawer.comment = footButton("Game window", 80, false, "Opens the game's LFG window, to write the comment there",
        function() self:ToggleDrawer(false); Adapter.OpenGameListing() end)
    drawer.comment:SetPoint("TOPLEFT", 8, y - 2)
    drawer.comment.label:SetPoint("LEFT", 4, 0); drawer.comment.label:SetPoint("RIGHT", -4, 0)
    drawer.post = footButton("List Me", 84, true, "List yourself or your group, or update the listing, in the LFG tool", function()
        if core():PostDraft() then self:ToggleDrawer(false) end
    end)
    drawer.post:SetPoint("TOPRIGHT", -8, y - 2)
    drawer.delist = footButton("Delist", 50, false, "Take your listing down", function()
        if core():Delist() then self:ToggleDrawer(false) end
    end)
    drawer.delist:SetPoint("RIGHT", drawer.post, "LEFT", -4, 0)
    drawer.comment:SetPoint("RIGHT", drawer.delist, "LEFT", -4, 0) -- narrower in a narrow window
end

-- The game's comment box comes into the drawer while it is open, then goes back where it was.
function UI:BorrowComment()
    local drawer = self.drawer
    -- not in controller mode, where the game's controller code also looks after this box
    local box = not Adapter.GamepadUI() and Adapter.CommentBox()
    if not box then return false end
    do -- where the game has it right now, to put it back there
        local points = {}
        for i = 1, box:GetNumPoints() do points[i] = { box:GetPoint(i) } end
        self.commentHome = { parent = box:GetParent(), points = points, width = box:GetWidth(), height = box:GetHeight(), strata = box:GetFrameStrata() }
    end
    local slot = drawer.commentSlot
    box:SetParent(slot)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
    box:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -18, 0) -- room for its scroll bar
    box:SetFrameStrata(self.frame:GetFrameStrata())
    box:SetFrameLevel(drawer:GetFrameLevel() + 5)
    local width = slot:GetWidth() - 18
    if width and width > 0 then box.EditBox:SetWidth(width) end
    -- listed: the game fills in the comment we have now
    if C_LFGList.HasActiveEntryInfo() and C_LFGList.CopyActiveEntryInfoToCreationFields then C_LFGList.CopyActiveEntryInfoToCreationFields() end
    box:Show()
    self.commentBox = box
    return true
end

function UI:ReturnComment()
    local box, home = self.commentBox, self.commentHome
    if not box or not home then return end
    box.EditBox:ClearFocus()
    box:SetParent(home.parent)
    box:ClearAllPoints()
    for _, p in ipairs(home.points) do box:SetPoint(unpack(p)) end
    box:SetSize(home.width, home.height)
    box:SetFrameStrata(home.strata)
    box.EditBox:SetWidth(home.width - 18)
    self.commentBox, self.commentHome = nil, nil
end

function UI.CommentText()
    local box = UI.commentBox
    return box and box.EditBox:GetText() or ""
end

local function idsText(d)
    if Adapter.AutoChoose(d.categoryID) then return "|cff9c917eEverything: say what in the comment|r" end
    if #d.ids == 0 then return "|cff9c917ePick one or more|r" end
    local name = Adapter.ActivityName(d.ids[1]) or "?"
    return #d.ids > 1 and name .. " +" .. (#d.ids - 1) or name
end

function UI:RenderDrawer()
    local drawer = self.drawer
    if not drawer or not drawer:IsShown() then return end
    local d = core():Draft()
    drawer.kind.label:SetText(Adapter.CategoryName(d.categoryID) or "Choose")
    drawer.acts.label:SetText(idsText(d))
    local grouped = IsInGroup()
    for role, box in pairs(drawer.roles) do
        box.mark:SetShown(d.roles[role] and true or false)
        box:SetAlpha(grouped and .5 or 1)
    end
    drawer.style.label:SetText(Adapter.PlaystyleName(d.playstyle))
    local voices = Adapter.VoiceModes()
    drawer.voice.label:SetText(#voices > 0 and Adapter.VoiceName(d.voice) or "Not available")
    drawer.voice.inactive = #voices == 0
    drawer.voice:Paint()
    drawer.fresh.mark:SetShown(d.newPlayers and true or false)
    local box = self.commentBox
    local canComment = Adapter.CanComment(d.categoryID)
    if box then
        box.EditBox:SetEnabled(canComment)
        if box.EditBox.Instructions then
            box.EditBox.Instructions:SetText(canComment and (Adapter.AutoChoose(d.categoryID) and "Comment (needed for this type)" or "Comment (optional)")
                or "The game needs the Battle.net Authenticator for comments")
        end
    end
    drawer.noComment:SetText(box and "" or "Comments are written in the game's LFG window here.")
    drawer.comment:SetShown(not box)
    local listed, canEdit = C_LFGList.HasActiveEntryInfo(), Adapter.CanEditListing()
    drawer.post.label:SetText(listed and "Update Listing" or IsInGroup() and "List Group" or "List Me")
    drawer.post.inactive = not canEdit or #d.ids == 0
    drawer.post:Paint()
    drawer.delist.inactive = not canEdit or not listed
    drawer.delist:Paint()
end

function UI:DrawerNeeds(height) return 48 + (height or self.DRAWER_H) + 38 + 18 * 3 end

-- A strip opens above the list: a short window grows to fit, and goes back to its size when it closes,
-- unless it was resized meanwhile.
function UI:FitStrip(shown, height)
    local frame = self.frame
    if shown then
        local need = self:DrawerNeeds(height)
        if frame:GetHeight() < need then self.grownFrom, self.grownTo = frame:GetHeight(), need; frame:SetHeight(need) end
    elseif self.grownFrom then
        if math.abs(frame:GetHeight() - (self.grownTo or 0)) < 1 then frame:SetHeight(self.grownFrom) end
        self.grownFrom, self.grownTo = nil, nil
    end
end

-- Opens or closes My listing. While open the list moves down below it. Only one strip at a time: it closes Browse.
function UI:ToggleDrawer(shown)
    if shown == nil then shown = not self.drawerShown end
    if shown == self.drawerShown and not (shown and self.drawer and not self.drawer:IsShown()) then return end
    if not self.drawer then self:CreateDrawer() end
    if shown and self.browseShown then -- one strip for the other: the window keeps its size meanwhile
        local from = self.grownFrom
        self.browseShown = false; self.browseStrip:Hide(); self.grownFrom = from; self:RenderBrowse()
    end
    self.drawerShown = shown
    if shown then
        core():ForgetDraft()
        local from = self.grownFrom
        self:FitStrip(true, self.DRAWER_H)
        if from then self.grownFrom = from end -- goes back to its size from before either strip
        self.drawer:Show()
        self:BorrowComment()
    else
        self:ReturnComment()
        self.drawer:Hide()
        self:FitStrip(false)
    end
    self:RenderDrawer()
    self:Layout()
end

-- Browse: a strip like My listing's, to look at any type and activity, listed for or not. Only a look: the
-- listing and its alerts stay as they are, and Back returns to what the window showed before.
UI.BROWSE_H = PAD + LINE * 2 + 18 + PAD

function UI:CreateBrowse()
    local strip = CreateFrame("Frame", nil, self.body)
    strip:SetPoint("TOPLEFT", 3, -47)
    strip:SetPoint("TOPRIGHT", -3, -47)
    strip:SetHeight(self.BROWSE_H)
    strip:SetFrameLevel(self.body:GetFrameLevel() + 30)
    Theme.Fill(strip, "BACKGROUND", C.activity)
    Theme.Rule(strip, "BOTTOM", C.goldRule)
    strip:EnableMouse(true)
    strip:Hide()
    strip:SetScript("OnHide", function() if self.browseShown then self:ToggleBrowse(false) end end) -- the window hid or went small
    self.browseStrip = strip
    local y = -PAD

    strip.kind = choice(strip, y, "Type", "Dungeons, raids, quests and zones, battlegrounds or custom", function(owner)
        local c = core()
        UI.Menu(owner, function(_, root)
            root:CreateTitle("Type")
            for _, category in ipairs(Adapter.Categories()) do
                root:CreateRadio(category.name, function(id) return c:Category() == id end, function(id) c:Browse(id, nil) end, category.id)
            end
        end)
    end)
    y = y - LINE

    strip.acts = choice(strip, y, "Activity", "Tick one or more to see who is looking for them", function(owner)
        local c = core()
        local categoryID = c:Category()
        UI.Menu(owner, function(_, root)
            root:CreateTitle("Activity")
            if root.SetScrollMode then root:SetScrollMode(400) end
            -- At the top, so it is quick to switch on and off however long the list is.
            root:CreateSwitch("Show activities for every level", function() return c.db.everyLevel end, function()
                c.db.everyLevel = not c.db.everyLevel
                if c.browse then c:Browse(c.browse.categoryID, c.browse.ids) else c:ChangeActivity(c.char.pickedFor) end
            end)
            root:CreateDivider()
            -- Tick several to look at them together. "All" (nothing narrowed) is everything shown.
            local shown = Adapter.Activities(categoryID, c.db.everyLevel)
            local function ticked(id)
                local b = c.browse
                if not b then return false end
                if not b.ids then return true end
                for _, picked in ipairs(b.ids) do if picked == id then return true end end
                return false
            end
            local function state()
                local b = c.browse
                if not b then return false end
                if not b.ids then return true end
                local count = 0
                for _, activity in ipairs(shown) do if ticked(activity.id) then count = count + 1 end end
                return #shown > 0 and count == #shown or count > 0 and "some"
            end
            local items = root:CreateAllCheckbox(c.db.everyLevel and "All" or "All for my level", state, function()
                c:Browse(categoryID, state() == true and {} or nil)
            end)
            for _, activity in ipairs(shown) do
                local id = activity.id
                items:CreateCheckbox(UI.Fitted(id, activity.name), function() return ticked(id) end, function()
                    -- From everything (nothing narrowed yet), a click picks just that one; more ticks add to it.
                    if c.browse and not c.browse.ids then return c:Browse(categoryID, { id }) end
                    local ids = {}
                    for _, other in ipairs(shown) do
                        local on = ticked(other.id)
                        if other.id == id then on = not on end
                        if on then ids[#ids + 1] = other.id end
                    end
                    if #ids == #shown then ids = nil end -- every one ticked: everything
                    c:Browse(categoryID, ids)
                end, id)
            end
        end)
    end)
    y = y - LINE

    strip.more = choice(strip, y, "More", "A Who search, level and class filters, or the game's LFG window", function(owner)
        UI.Menu(owner, function(_, root)
            root:CreateTitle("More")
            root:CreateButton("Who search...", function() self:OpenWho() end)
            self:AddFilters(root:CreateButton("Filter by level and class"))
            root:CreateButton("The game's LFG window", function() Adapter.OpenGameListing() end)
        end)
    end)
    strip.more.label:SetText("Who, filters, game window")
end

function UI:RenderBrowse()
    local button, c = self.browseButton, core()
    button.back = c.browse ~= nil or self.browseShown or false
    button.label:SetText(button.back and "Back" or "Browse")
    button.label:SetTextColor(unpack(button.back and C.gold or C.pillText))
    local strip = self.browseStrip
    if not strip or not strip:IsShown() then return end
    strip.kind.label:SetText(Adapter.CategoryName(c:Category()) or "Choose")
    local b = c.browse
    local name = b and b.activityID and UI.Fitted(b.activityID, Adapter.ActivityName(b.activityID))
    if b and b.ids and #b.ids > 1 then name = (UI.Fitted(b.ids[1], Adapter.ActivityName(b.ids[1])) or "?") .. " +" .. (#b.ids - 1) end
    if b and b.ids and #b.ids == 0 then name = "|cff9c917eTick one or more|r" end
    strip.acts.label:SetText(not b and "|cff9c917ePick one or more to look at|r" or name or (c.db.everyLevel and "Any" or "Any for my level"))
end

-- Opens or closes the Browse strip. Browsing itself goes on until Back (UI:BrowseBack).
function UI:ToggleBrowse(shown)
    if shown == nil then shown = not self.browseShown end
    if shown == (self.browseShown or false) then return end
    if not self.browseStrip then self:CreateBrowse() end
    if shown and self.drawerShown then self:ToggleDrawer(false) end
    self.browseShown = shown
    self:FitStrip(shown, self.BROWSE_H)
    self.browseStrip:SetShown(shown)
    self:RenderBrowse()
    self:Layout()
end

-- Back: closes Browse and shows what the window showed before, from this click.
function UI:BrowseBack()
    self:ToggleBrowse(false)
    core():StopBrowsing()
    self:RenderBrowse()
end

-- Who: a small window of its own, for the rare search by name, zone, level or class ---------------------------

local WHO_ROWS = 12

local function whoSuggestion(core)
    local d = core.listing and core.listing.ids or { core.char.activityID }
    local info = d[1] and C_LFGList.GetActivityInfoTable(d[1])
    local low, high = info and info.minLevelSuggestion or 0, info and info.maxLevelSuggestion or 0
    if low > 0 and high > 0 then return low .. "-" .. high end
    return ""
end

function UI:CreateWho()
    local f = CreateFrame("Frame", "LFGRadarWho", UIParent, "BackdropTemplate")
    f:SetSize(300, 290)
    f:SetPoint("CENTER", 200, 80)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Theme.Window(f)
    f.title = Theme.Font(f, "GameFontNormal", C.gold, "LEFT")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText("LFG Radar: Who")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LFGRadarWho") end
    -- Only our own search fills this window: a /who typed in chat or the game's Who tab stay theirs.
    f:SetScript("OnHide", function()
        if f.waiting then f.waiting = nil; Adapter.WhoToWindow(false); f.count:SetText("") end
    end)

    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetSize(200, 20)
    box:SetPoint("TOPLEFT", 18, -32)
    box:SetMaxLetters(100)
    -- a rounded field, as Apple draws a text box, in place of the game's bevelled one
    for _, key in ipairs({ "Left", "Middle", "Right" }) do if box[key] then box[key]:Hide() end end
    Theme.Rounded(box, "BACKGROUND", 0, "round-fill", 6, -4):SetColor(1, 1, 1, .07)
    f.box = box
    local go = Theme.Chrome(f, 50, 20, true)
    go:SetPoint("LEFT", box, "RIGHT", 8, 0)
    go.label = Theme.Font(go.content, "GameFontNormalSmall", C.pillText)
    go.label:SetPoint("CENTER")
    go.label:SetText("Who")
    go:Paint()
    local function search()
        local text = box:GetText()
        box:ClearFocus()
        f.count:SetText("Searching...")
        f.waiting, f.offset = true, 0
        Adapter.WhoToWindow(true)
        Adapter.SendWho(text)
    end
    UI.Action(go, 'Search: a name, a zone in quotes like z-"Tanaris", a level range like 55-60, or a class like c-"Mage"', search)
    box:SetScript("OnEnterPressed", search)
    box:SetScript("OnEscapePressed", function() box:ClearFocus() end)
    f.go = go

    f.count = Theme.Font(f, "GameFontDisableSmall", C.muted, "LEFT")
    f.count:SetPoint("TOPLEFT", 14, -58)
    f.count:SetText("Type what you're looking for and press Who.")
    f.rows = {}
    for i = 1, WHO_ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(16)
        r:SetPoint("TOPLEFT", 10, -74 - (i - 1) * 17)
        r:SetPoint("TOPRIGHT", -10, -74 - (i - 1) * 17)
        r.bg = Theme.Fill(r, "BACKGROUND", i % 2 == 0 and C.activity or { 0, 0, 0, 0 })
        r.name = Theme.Font(r, "GameFontHighlightSmall", C.white, "LEFT")
        r.name:SetPoint("LEFT", 4, 0)
        r.name:SetWidth(110)
        r.info = Theme.Font(r, "GameFontHighlightSmall", C.muted, "RIGHT")
        r.info:SetPoint("RIGHT", -4, 0)
        r.info:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
        r:SetScript("OnClick", function()
            local who = r.who
            if not who then return end
            UI.Menu(r, function(_, root)
                root:CreateTitle(who.name)
                root:CreateButton("Whisper", function() self:Whisper(who.name, "") end)
                if Adapter.CanInvite() then root:CreateButton("Invite to group", function() Adapter.Invite(who.name) end) end
            end)
        end)
        r:Hide()
        f.rows[i] = r
    end
    -- more than fit: the mouse wheel scrolls
    f.offset = 0
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local most = math.max(0, #(f.list or {}) - WHO_ROWS)
        f.offset = math.min(most, math.max(0, f.offset - delta * 3))
        self:DrawWho()
    end)
    f:Hide()
    self.who = f
end

function UI:OpenWho()
    if not self.who then self:CreateWho() end
    local f = self.who
    if f.box:GetText() == "" then f.box:SetText(whoSuggestion(self.core)) end
    f:Show()
end

-- WHO_LIST_UPDATE: show what came back for our own search.
function UI:ShowWhoResults()
    local f = self.who
    if not f or not f.waiting then return end
    f.waiting = nil
    Adapter.WhoToWindow(false)
    local list, total = Adapter.WhoResults()
    f.list, f.offset = list, 0
    f.count:SetText(total > #list and string.format("%d found, the game shows %d", total, #list) or string.format("%d found", #list))
    self:DrawWho()
end

function UI:DrawWho()
    local f = self.who
    local list = f.list or {}
    for i, r in ipairs(f.rows) do
        local who = list[i + f.offset]
        r.who = who
        if who then
            local color = RAID_CLASS_COLORS and who.classFile and RAID_CLASS_COLORS[who.classFile]
            r.name:SetText(who.name)
            if color then r.name:SetTextColor(color.r, color.g, color.b) else r.name:SetTextColor(unpack(C.white)) end
            r.info:SetText(string.format("%s %s · %s", who.class or "", who.level or "", who.zone or ""))
        end
        r:SetShown(who ~= nil)
    end
end
