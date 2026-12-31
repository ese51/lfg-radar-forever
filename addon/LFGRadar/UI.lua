local _, ns = ...
local Logic, Adapter, Theme = ns.Logic, ns.Adapter, ns.Theme
local C = Theme.Color
local UI = { offset = 0, rows = {}, lines = {} }
ns.UI = UI

local ROW, TOP, BOTTOM = 18, 48, 38
local WIDTH, HEIGHT, MIN_W, MIN_H = 240, 230, 190, 130
local MINI_W, MINI_H, SNAP = 46, 107, 16
local LABEL = { TANK = "TANK", HEALER = "HEALER", DAMAGER = "DPS", GROUPS = "GROUPS", CHAT = "CHAT" }
local MENU_LABEL = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }
local FIT = { low = { 1, .32, .32 }, ok = { .35, .9, .35 }, high = { .6, .6, .6 } }

-- An activity's name in red (too hard yet), green (right for our level) or grey (too easy now).
local function fitted(activityID, name)
    local color = FIT[Adapter.LevelFit(activityID) or ""]
    if not color or not name then return name end
    return string.format("|cff%02x%02x%02x%s|r", color[1] * 255, color[2] * 255, color[3] * 255, name)
end
UI.Fitted = fitted

local REFRESH_TIP = "Search the LFG tool now. The game only allows a search on a click or key press; you can set a key under Options > Keybindings."

local function tooltip(button, formatTip)
    button.showTip = function()
        GameTooltip:SetOwner(button, "ANCHOR_TOP")
        formatTip()
        GameTooltip:Show()
    end
    button:HookScript("OnEnter", button.showTip)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function action(button, tip, onClick)
    tooltip(button, function() GameTooltip:SetText(tip, nil, nil, nil, nil, true) end)
    button:SetScript("OnClick", onClick)
end
UI.Tooltip, UI.Action = tooltip, action

-- Every LFG Radar dropdown is a list of its own, in LFG Radar's look. Click a choice, or outside the list to close it.
-- (The game's own menus also run the game's controller code in the addon's name, which got LFG Radar blocked on
-- the Steam Deck.) Groups of choices fold: click a group's name to open or close it.
local LIST_ROW, LIST_W, LIST_MAX = 18, 220, 18
local function listMenu(owner, populate)
    local list = UI.listMenu
    if not list then
        list = CreateFrame("Frame", "LFGRadarListMenu", UIParent, "BackdropTemplate")
        Theme.Window(list)
        list:SetFrameStrata("FULLSCREEN_DIALOG"); list:SetClampedToScreen(true); list:EnableMouse(true)
        list:EnableMouseWheel(true); list.rows, list.offset = {}, 0
        list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, math.min(self.offset - delta * 3, #self.items - LIST_MAX)); self:Draw() end)
        list:RegisterEvent("GLOBAL_MOUSE_DOWN")
        list:SetScript("OnEvent", function(self)
            if self:IsShown() and not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then self:Hide() end
        end)
        function list:Draw()
            for i = 1, LIST_MAX do
                local row, item = self.rows[i], self.items[i + self.offset]
                if not row then
                    row = CreateFrame("Button", nil, self)
                    row:SetHeight(LIST_ROW)
                    row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * LIST_ROW); row:SetPoint("TOPRIGHT", -6, -6 - (i - 1) * LIST_ROW)
                    row.label = Theme.Font(row, "GameFontHighlightSmall", C.primary, "LEFT")
                    row.label:SetPoint("LEFT", 4, 0); row.label:SetPoint("RIGHT", -4, 0)
                    row.hover = Theme.Fill(row, "BACKGROUND", C.zebra); row.hover:Hide()
                    -- a tick box (rounded, filled with a tick or a dash when on), a gold dot for one choice of
                    -- several, an on/off switch for a setting, or a thin line between groups
                    row.check = Theme.CheckBox(row, 12)
                    row.box, row.mark, row.dash = row.check.ring, row.check.mark, row.check.dash
                    -- the picked one of several: a gold tick before it, as in Apple's menus
                    row.dot = row:CreateTexture(nil, "OVERLAY"); row.dot:SetTexture("Interface\\AddOns\\LFGRadar\\media\\check-mark")
                    row.dot:SetSize(12, 12); row.dot:SetVertexColor(unpack(C.gold))
                    row.switch = Theme.Switch(row, 22, 12)
                    row.rule = Theme.Texture(row, "ARTWORK", C.goldRule); row.rule:SetHeight(1)
                    row.rule:SetPoint("LEFT", 4, 0); row.rule:SetPoint("RIGHT", -4, 0)
                    row:SetScript("OnEnter", function(r) r.hover:SetShown(r.item and r.item.act ~= nil) end)
                    row:SetScript("OnLeave", function(r) r.hover:Hide() end)
                    row:SetScript("OnClick", function(r) if r.item and r.item.act then r.item.act() end end)
                    self.rows[i] = row
                end
                row.item = item
                row:SetShown(item ~= nil)
                if item then
                    local indent = item.depth * 14 -- what depends on what, by its leading edge
                    local box = item.selected ~= nil and not item.switch
                    local state = item.selected and item.selected()
                    row.check:SetShown(box and not item.radio)
                    if box and not item.radio then row.check:SetState(state); row.check:SetPoint("LEFT", 4 + indent, 0) end
                    row.dot:SetShown(item.radio and state == true or false)
                    row.dot:ClearAllPoints(); row.dot:SetPoint("LEFT", 4 + indent, 0)
                    row.switch:SetShown(item.switch == true)
                    if item.switch then row.switch:SetState(state); row.switch:SetPoint("RIGHT", -4, 0) end
                    row.rule:SetShown(item.divider == true)
                    row.label:ClearAllPoints(); row.label:SetPoint("LEFT", 4 + indent + (box and 18 or 0), 0)
                    row.label:SetPoint("RIGHT", item.switch and -30 or -4, 0)
                    row.label:SetText(item.divider and "" or item.title and "|cffffd100" .. item.text .. "|r" or item.text)
                end
            end
            self:SetSize(LIST_W, 12 + math.min(#self.items, LIST_MAX) * LIST_ROW)
        end
    end
    UI.listMenu = list
    local refresh = MenuResponse and MenuResponse.Refresh or "refresh"
    local function build()
        local items = {}
        local function node(depth, group)
            local n = {}
            local function add(item) item.depth, item.group = depth, group; items[#items + 1] = item; return item end
            function n:CreateTitle(text) add{ text = text or "", title = true } end
            function n:CreateDivider() add{ text = "", divider = true } end
            -- On or off, for a setting: a switch at the right end of the row.
            function n:CreateSwitch(text, isOn, setOn)
                add{ text = text, switch = true, selected = function() return isOn() and true or false end,
                    act = function() setOn(); list:Rebuild() end }
            end
            function n:SetScrollMode() end
            function n:CreateRadio(text, isSelected, setSelected, data)
                add{ text = text, radio = true, selected = function() return isSelected(data) end,
                    act = function() if setSelected(data) == refresh then list:Rebuild() else list:Hide() end end }
            end
            function n:CreateCheckbox(text, isSelected, setSelected, data)
                add{ text = text, selected = function() return isSelected(data) end, act = function() setSelected(data); list:Rebuild() end }
                return { SetEnabled = function() end }
            end
            -- "All": a tick box for the items after it, shown indented under it. isSelected returns true, false
            -- or "some" (a dash). Returns where those items go.
            function n:CreateAllCheckbox(text, isSelected, setSelected)
                add{ text = text, selected = isSelected, act = function() setSelected(); list:Rebuild() end }
                return node(depth + 1, group)
            end
            function n:CreateButton(text, callback, data)
                local item = add{ text = text }
                if callback then
                    item.act = function() if callback(data) == refresh then list:Rebuild() else list:Hide() end end
                    return node(depth + 1, group)
                end
                -- a group: its choices follow, indented, once opened by a click on its name
                local key = depth .. (text:gsub(" %(%d+%)$", ""))
                item.key, item.text = key, (list.opened[key] and "- " or "+ ") .. text
                item.act = function() list.opened[key] = not list.opened[key] or nil; list:Rebuild() end
                return node(depth + 1, item)
            end
            return n
        end
        populate(owner, node(0))
        local shown = {}
        for _, item in ipairs(items) do
            local g, open = item.group, true
            while g do if not list.opened[g.key] then open = false end; g = g.group end
            if open then shown[#shown + 1] = item end
        end
        return shown
    end
    function list:Rebuild() self.items = build(); self.offset = math.min(self.offset, math.max(0, #self.items - LIST_MAX)); self:Draw() end
    if list:IsShown() and list.owner == owner then list:Hide(); return nil end -- the button again: close
    list.owner, list.offset, list.opened = owner, 0, {}
    list:SetScale(UI.core and UI.core.db.scale or 1) -- the Text size setting, as for the windows
    list:ClearAllPoints(); list:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    list:Rebuild(); list:Show()
    return nil
end

-- A list of tick boxes that stays open while you tick: LFG Radar's own list, in every mode.
UI.CheckList = listMenu

function UI.Menu(owner, populate)
    if UI.onMenu then UI.onMenu(owner, populate) end -- tests read the choices
    return listMenu(owner, populate)
end

local function band(parent, point, y, height)
    local band = CreateFrame("Frame", nil, parent)
    band:SetHeight(height)
    band:SetPoint(point .. "LEFT", 3, y)
    band:SetPoint(point .. "RIGHT", -3, y)
    return band
end

local function refreshButton(parent, width, size)
    local button = Theme.Chrome(parent, width, 18, true)
    button.icon = Theme.Icon(button.content, size, Theme.Refresh)
    button.icon:SetPoint("CENTER")
    button.spin = Theme.Spin(button.icon)
    return button
end

function UI:CreateTitle()
    local titleBar = band(self.frame, "TOP", -3, 24)
    local bg = Theme.Fill(titleBar, "BACKGROUND")
    Theme.Gradient(bg, "VERTICAL", C.titleBottom, C.titleTop)
    Theme.Rule(titleBar, "TOP", C.bevel)

    local emblem = Theme.Icon(titleBar, 14, "Interface\\Icons\\INV_Misc_Spyglass_03", true)
    emblem:SetPoint("LEFT", 6, 0)

    -- X: close the window, as on the game's windows (it says how to open it again)
    local close = Theme.Chrome(titleBar, 18, 18)
    close:SetPoint("RIGHT", -4, 0)
    close.glyph = {}
    for i = -4, 4 do -- two diagonals of small squares, which every renderer draws the same
        for _, sign in ipairs({ 1, -1 }) do
            if not (i == 0 and sign == -1) then
                local dot = Theme.Texture(close.content, "ARTWORK", C.primary, 2)
                dot:SetSize(2, 2)
                dot:SetPoint("CENTER", i, i * sign)
                close.glyph[#close.glyph + 1] = dot
            end
        end
    end
    close:Paint()
    action(close, "Close LFG Radar", function() self.core:SetVisible(false); self.core:TellHowToReopen() end)
    self.closeButton = close

    local settings = Theme.Chrome(titleBar, 18, 18)
    settings:SetPoint("RIGHT", close, "LEFT", -3, 0)
    settings.icon = Theme.Icon(settings.content, 12)
    settings.icon:SetAtlas("OptionsIcon-Brown")
    settings.icon:SetPoint("CENTER")
    settings:Paint()
    action(settings, "Settings", function() self:OpenSettings() end)
    self.settings = settings

    local minimize = Theme.Chrome(titleBar, 18, 18)
    minimize:SetPoint("RIGHT", settings, "LEFT", -3, 0)
    minimize.dash = Theme.Bar(minimize.content, "CENTER", C.primary, 8, 2, 0)
    local box, outline = Theme.WindowGlyph(minimize.content, 8, 7)
    box:SetPoint("CENTER")
    minimize.box, minimize.glyph = box, { minimize.dash, unpack(outline) }
    minimize:Paint()
    action(minimize, "Minimize or restore", function()
        local db = self.core.db
        db.minimized = not db.minimized
        self:ApplySize()
        self:Render(self.core)
    end)
    self.minimize = minimize

    local mini = Theme.Chrome(titleBar, 18, 18)
    mini:SetPoint("RIGHT", minimize, "LEFT", -3, 0)
    mini.glyph = { Theme.Bar(mini.content, "CENTER", C.primary, 3, 9, 0) }
    mini:Paint()
    action(mini, "Minimalist view", function() self:ToggleMini() end)
    self.miniToggle = mini

    local refresh = refreshButton(titleBar, 60, 12)
    refresh:SetPoint("RIGHT", mini, "LEFT", -4, 0)
    refresh.label = Theme.Font(refresh.content, "GameFontNormalSmall", C.pillText)
    refresh.label:SetText("Refresh")
    refresh.label:SetPoint("LEFT", refresh.icon, "RIGHT", 3, 0)
    refresh:SetMotionScriptsWhileDisabled(true)
    action(refresh, REFRESH_TIP, function() self.core:Refresh() end)
    self.refresh = refresh

    local title = Theme.Font(titleBar, "GameFontNormal", C.gold)
    title:SetPoint("LEFT", emblem, "RIGHT", 5, 0)
    title:SetPoint("RIGHT", refresh, "LEFT", -4, 0)
    title:SetText("LFG Radar")
end

local function barButton(parent, point, y, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(height)
    button:SetPoint(point .. "LEFT", 3, y)
    button:SetPoint(point .. "RIGHT", -3, y)
    button.bg = Theme.Fill(button, "BACKGROUND")
    button.content = CreateFrame("Frame", nil, button)
    return button
end

function UI:CreateBody()
    local frame = self.frame
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints()
    self.body = body
    local bg = Theme.Texture(body, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 3, -27)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    Theme.Gradient(bg, "VERTICAL", C.bodyBottom, C.bodyTop)
    local well = Theme.Texture(body, "BORDER", C.well)
    well:SetPoint("TOPLEFT", 3, -47)
    well:SetPoint("BOTTOMRIGHT", -3, 37)

    local activity = barButton(body, "TOP", -27, 20)
    Theme.Rule(activity, "TOP", C.goldRule)
    Theme.Rule(activity, "BOTTOM", C.activityRule)
    local accent = Theme.Bar(activity, "LEFT", C.accent, 2, 18, 0)
    local label = Theme.Font(activity.content)
    label:SetPoint("LEFT", 8, 0)
    -- Whispers: a small speech bubble at the end of this bar, with a gold dot for an unread answer.
    local talk = Theme.Chrome(activity, 18, 16)
    talk:SetPoint("RIGHT", -4, 0)
    talk:SetFrameLevel(activity:GetFrameLevel() + 2)
    talk.icon = Theme.Icon(talk.content, 13, "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up")
    talk.icon:SetPoint("CENTER")
    talk.dot = Theme.Bar(talk.content, "TOPRIGHT", C.gold, 4, 4, 0)
    talk.dot:Hide()
    talk:Paint()
    action(talk, "Whispers: your conversations with people from LFG Radar", function() self:OpenWhispers() end)
    self.talk = talk
    -- My listing and Browse: each opens a strip above the list (Listing.lua). While browsing, Browse reads Back.
    local mine = Theme.Chrome(activity, 54, 16)
    mine:SetPoint("RIGHT", talk, "LEFT", -3, 0)
    mine:SetFrameLevel(activity:GetFrameLevel() + 2)
    mine.label = Theme.Font(mine.content, "GameFontNormalSmall", C.pillText)
    mine.label:SetPoint("CENTER")
    mine.label:SetText("List Self") -- "List Group" in a group (UI:Render)
    mine:Paint()
    action(mine, "List yourself or your group, change the listing or delist", function()
        -- opens and closes the listing; looking at another activity stops when it opens
        if not self.drawerShown and self.core.browse then self:BrowseBack() end
        self:ToggleDrawer()
    end)
    self.listingButton = mine
    local browse = Theme.Chrome(activity, 44, 16)
    browse:SetPoint("RIGHT", mine, "LEFT", -3, 0)
    browse:SetFrameLevel(activity:GetFrameLevel() + 2)
    browse.label = Theme.Font(browse.content, "GameFontNormalSmall", C.pillText)
    browse.label:SetPoint("CENTER")
    browse.label:SetText("Browse")
    browse:Paint()
    tooltip(browse, function()
        GameTooltip:SetText(browse.back and "Back to what you looked at before"
            or "Browse: look at any dungeon or activity, also ones you are not listed for. Your listing stays as it is.", nil, nil, nil, nil, true)
    end)
    browse:SetScript("OnClick", function() if browse.back then self:BrowseBack() else self:ToggleBrowse(true) end end)
    self.browseButton = browse
    label:SetPoint("RIGHT", browse, "LEFT", -4, 0)
    local function paintActivity(button)
        local down, hover = button.pressed, button.hovered
        button.bg:SetColorTexture(unpack(down and C.barPress or hover and C.activityHover or C.activity))
        accent:SetShown(hover)
        Theme.PlaceContent(button.content, button, 0, down and -1 or 0)
    end
    Theme.HitStates(activity, paintActivity)
    paintActivity(activity)
    tooltip(activity, function()
        GameTooltip:SetText(Adapter.CanEditListing() and "Your listing: tick what you want to be listed for"
            or "Browse dungeons and other activities, also ones you are not listed for", nil, nil, nil, nil, true)
    end)
    activity:SetScript("OnClick", function() if Adapter.CanEditListing() then self:OpenListing() else self:ToggleBrowse(true) end end)
    self.activityButton, self.activityText = activity, label

    local party = barButton(body, "BOTTOM", 19, 18)
    Theme.Rule(party, "TOP", C.partyRule)
    local cue = Theme.Chevron(party.content, 8, C.muted)
    cue:SetPoint("RIGHT", -6, -.5)
    local partyLabel = Theme.Font(party.content, "GameFontDisableSmall", C.muted)
    partyLabel:SetPoint("LEFT", 7, -.5)
    partyLabel:SetText("Party")
    self.partyLabel = partyLabel
    local previous = partyLabel
    self.partyCounts = {}
    for _, role in ipairs(Logic.ROLES) do
        local icon = Theme.Icon(party.content, 11)
        Theme.SetRole(icon, role, false)
        icon:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        local count = Theme.Font(party.content)
        count:SetPoint("LEFT", icon, "RIGHT", 2, 0)
        self.partyCounts[role] = count
        previous = count
    end
    self.unknownIcon = Theme.Icon(party.content, 10, Theme.Alert, true)
    self.unknownIcon:SetVertexColor(unpack(C.stale))
    self.unknownIcon:SetPoint("LEFT", previous, "RIGHT", 6, 0)
    self.unknownText = Theme.Font(party.content, nil, C.stale)
    self.unknownText:SetPoint("LEFT", self.unknownIcon, "RIGHT", 2, 0)
    local lfm = Theme.Chrome(party.content, 28, 14, true)
    lfm:SetPoint("RIGHT", cue, "LEFT", -5, 0)
    lfm.label = Theme.Font(lfm.content, "GameFontNormalSmall", C.pillText)
    lfm.label:SetText("LFM")
    lfm.label:SetPoint("CENTER")
    lfm:SetMotionScriptsWhileDisabled(true)
    lfm:Paint()
    tooltip(lfm, function()
        local text = self.core:LFMText()
        local why = Adapter.IsRestricted() and "Not available in here: the game hides your party from addons"
            or "Your party has no open spot"
        GameTooltip:SetText(text and "Write an LFM post in chat" or why, nil, nil, nil, nil, true)
        if text then
            GameTooltip:AddLine(text, 1, 1, 1, true)
            GameTooltip:AddLine("It is only typed in. Press Enter to send it.", unpack(C.muted, 1, 3))
        end
    end)
    lfm:SetScript("OnClick", function()
        local text = not lfm.inactive and self.core:LFMText()
        if text and not Adapter.FillChat(text) then
            local channel = Adapter.LFGChannelName() or "LookingForGroup"
            print(string.format("|cffffd100LFG Radar:|r Join the %s channel first: type /join %s, or turn on \"Join LookingForGroup channel at login\" in settings.", channel, channel))
        end
    end)
    self.lfm = lfm
    self.unknownText:SetPoint("RIGHT", lfm, "LEFT", -4, 0)
    local function paintParty(button)
        local down, hover = button.pressed, button.hovered
        button.bg:SetColorTexture(unpack(down and C.barPress or hover and C.partyHover or C.party))
        cue:SetVertexColor(unpack(hover and C.gold or C.muted))
        Theme.PlaceContent(button.content, button, 0, down and -1 or 0)
    end
    Theme.HitStates(party, paintParty)
    paintParty(party)
    tooltip(party, function()
        GameTooltip:SetText("Set roles for you and your party", nil, nil, nil, nil, true)
        local unknown = self.core.unknown or 0
        if unknown > 0 then GameTooltip:AddLine(string.format("%d without a role yet", unknown), unpack(C.stale, 1, 3)) end
    end)
    party:SetScript("OnClick", function(button) self:OpenRoles(button) end)

    local status = band(body, "BOTTOM", 3, 16)
    Theme.Fill(status, "BACKGROUND", C.status)
    Theme.Rule(status, "TOP", C.statusRule)
    self.statusIcon = Theme.StatusIcon(status, 10)
    self.statusIcon:SetPoint("LEFT", 7, 0)
    self.statusSpin = Theme.Spin(self.statusIcon.icon)
    self.status = Theme.Font(status)
    self.status:SetPoint("LEFT", 20, 0)
    self.status:SetPoint("RIGHT", -18, 0)
    -- The status line is a refresh button too; the corner stays free for resizing.
    local again = CreateFrame("Button", nil, status)
    again:SetPoint("TOPLEFT")
    again:SetPoint("BOTTOMRIGHT", -18, 0)
    local glow = Theme.Fill(again, "HIGHLIGHT", { 1, 1, 1, .06 })
    glow:SetAllPoints()
    action(again, REFRESH_TIP, function() if not self.refresh.inactive then self.core:Refresh() end end)
    self.statusButton = again

    self.track = Theme.Texture(body, "ARTWORK", C.track)
    self.track:SetWidth(3)
    self.track:SetPoint("TOPRIGHT", -4, -49)
    self.track:SetPoint("BOTTOMRIGHT", -4, 39)
    self.thumb = Theme.Texture(body, "ARTWORK", C.thumb, 1)
    self.thumb:SetWidth(3)
    -- The scroll bar can be clicked and dragged, for a controller's cursor that has no mouse wheel:
    -- above or below the thumb moves a page, on the thumb it follows the cursor.
    local bar = CreateFrame("Button", nil, body)
    bar:SetWidth(10)
    bar:SetPoint("TOPRIGHT", -1, -49)
    bar:SetPoint("BOTTOMRIGHT", -1, 39)
    bar:SetFrameLevel(body:GetFrameLevel() + 20)
    self.scrollHit = bar
    local function cursorY() return select(2, GetCursorPosition()) / bar:GetEffectiveScale() end
    local grab -- where the thumb was taken: { cursor y, offset }
    local function follow()
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") or not grab then bar:SetScript("OnUpdate", nil); return end
        local room = math.max(1, (bar:GetTop() or 0) - (bar:GetBottom() or 0) - (self.thumb:GetHeight() or 0))
        self.offset = math.floor(grab[2] + (grab[1] - cursorY()) / room * (self.maxOffset or 0) + .5)
        self:Layout()
    end
    bar:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" or not self.maxOffset or self.maxOffset == 0 then return end
        if self.held then self:Catch() end
        local y, top, bottom = cursorY(), self.thumb:GetTop() or 0, self.thumb:GetBottom() or 0
        if y > top then self:ScrollBy(-(self.visible or 1))
        elseif y < bottom then self:ScrollBy(self.visible or 1)
        else grab = { y, self.offset }; bar:SetScript("OnUpdate", follow) end
    end)
    bar:SetScript("OnMouseUp", function() bar:SetScript("OnUpdate", nil) end)
    bar:SetScript("OnHide", function() bar:SetScript("OnUpdate", nil) end)
    self.scrollBar = bar

    local grip = CreateFrame("Button", nil, body)
    grip:SetFrameLevel(status:GetFrameLevel() + 1)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    local grabber = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
    local icon = Theme.Icon(grip, 14)
    icon:SetAllPoints()
    local function paintGrip(button)
        icon:SetTexture(grabber .. (button.pressed and "Down" or button.hovered and "Highlight" or "Up"))
        icon:SetVertexColor(unpack(button.pressed and C.pillText or button.hovered and C.gold or C.border))
        icon:SetAlpha((button.pressed or button.hovered) and 1 or .75)
    end
    Theme.HitStates(grip, paintGrip)
    paintGrip(grip)
    grip:HookScript("OnMouseDown", function(_, mouse)
        if mouse == "LeftButton" then frame:StartSizing("BOTTOMRIGHT") end
    end)
    grip:HookScript("OnMouseUp", function(_, mouse)
        if mouse == "LeftButton" then self:StopAndSave() end
    end)
end

function UI:Create(core)
    self.core = core
    local frame = CreateFrame("Frame", "LFGRadarFrame", UIParent, "BackdropTemplate")
    self.frame = frame
    Theme.Window(frame)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function() self:StopAndSave() end)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        self:ScrollBy(-delta)
    end)
    self:CreateTitle()
    self:CreateBody()
    self:TellConsolePort(frame)
    self.body:SetScript("OnShow", function() self:ShowAge() end)
    self.flash, self.flashOverlay = Theme.Flash(frame)
    self:ApplyPosition()
    self:ApplySize()
    frame:SetScript("OnSizeChanged", function() self:Layout() end)
    frame:Hide()
    self:CreateMini()
    self:CreateMinimap()
    self:ApplyScale()
end

-- A round button on the minimap edge: click shows or hides the window, drag moves it around the edge.
function UI:CreateMinimap()
    if not Minimap then return end
    local db = self.core.db
    local button = CreateFrame("Button", "LFGRadarMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
    icon:SetPoint("TOPLEFT", 7, -6)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then self:OpenSettings(button) else LFGRadar_Toggle() end
    end)
    tooltip(button, function()
        GameTooltip:SetText("LFG Radar")
        GameTooltip:AddLine("Click to show or hide. Right-click for settings. Drag to move.", 1, 1, 1, true)
    end)
    button:SetScript("OnDragStart", function()
        GameTooltip:Hide()
        button:SetScript("OnUpdate", function()
            local x, y = Minimap:GetCenter()
            local cursorX, cursorY = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            db.minimap.angle = math.deg(math.atan2(cursorY / scale - y, cursorX / scale - x))
            self:PlaceMinimap()
        end)
    end)
    button:SetScript("OnDragStop", function() button:SetScript("OnUpdate", nil) end)
    self.minimapButton = button
    self:ApplyMinimap()
end

function UI:PlaceMinimap()
    local angle, radius = math.rad(self.core.db.minimap.angle), Minimap:GetWidth() / 2 + 10
    self.minimapButton:ClearAllPoints()
    self.minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

-- Text size: the whole window grows with its text, so rows keep their room.
function UI:ApplyScale()
    local db = self.core.db
    local scale, strip = db.scale or 1, self.miniFrame
    -- A strip snapped to the right edge stays there at its new width.
    local snapped = strip and db.miniLeft and math.abs(db.miniLeft - (UIParent:GetWidth() - strip:GetWidth() * (strip:GetEffectiveScale() / UIParent:GetEffectiveScale()))) < 1
    for _, key in ipairs({ "frame", "miniFrame", "report", "whispers", "settingsWindow", "invite", "who", "listMenu" }) do
        if self[key] then self[key]:SetScale(scale) end
    end
    -- Saved positions are in UIParent units, so placing again keeps each window where it was.
    if self.frame then self:ApplyPosition() end
    if strip then
        if snapped then db.miniLeft = UIParent:GetWidth() - strip:GetWidth() * (strip:GetEffectiveScale() / UIParent:GetEffectiveScale()) end
        if db.miniLeft and db.miniTop then self:ApplyMiniPosition() end
    end
end

function UI:SetTextSize(scale)
    self.core.db.scale = scale
    self:ApplyScale()
end

function UI:ApplyMinimap()
    if not self.minimapButton then return end
    self.minimapButton:SetShown(not self.core.db.minimap.hide)
    self:PlaceMinimap()
end

-- Anchor offsets are in the frame's units. Saved positions are in UIParent units.
local function parentScale(frame)
    return frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

local function place(frame, left, top)
    local scale = parentScale(frame)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
end

function UI:ApplyPosition()
    local db = self.core.db
    if db.left and db.top then
        place(self.frame, db.left, db.top)
    else
        self.frame:ClearAllPoints()
        self.frame:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    end
end

-- From List Self or the listed name: the listing opens (or stays open) with its activities ticked, to add or
-- remove some. Looking at another activity stops: this is about the listing.
function UI:OpenListing()
    if not self.drawerShown then -- just as List Self opens it
        if self.core.browse then self:BrowseBack() end
        self:ToggleDrawer(true)
    end
    local list = self.listMenu
    if not self.drawerShown or list and list:IsShown() and list.owner == self.drawer.acts then return end
    local ok, err = pcall(self.drawer.acts.open) -- just as a click on Activities opens it
    if not ok then print("|cffffd100LFG Radar:|r couldn't open the activities list. Please tell the author: " .. tostring(err)) end
end

function UI:ApplySize()
    local db = self.core.db
    local minimized = db.minimized
    if self.drawerShown then self.grownFrom = nil; self:ToggleDrawer(false) end -- My listing closes with any size change
    if self.browseShown then self.grownFrom = nil; self:ToggleBrowse(false) end -- so does Browse; browsing goes on
    self.body:SetShown(not minimized)
    self.minimize.dash:SetShown(not minimized)
    self.minimize.box:SetShown(minimized)
    self.frame:SetResizeBounds(MIN_W, minimized and 30 or MIN_H, 500, 700)
    self.frame:SetSize(db.width or WIDTH, minimized and 30 or db.height or HEIGHT)
end

function UI:StopAndSave()
    local frame, db = self.frame, self.core.db
    frame:StopMovingOrSizing()
    local scale = parentScale(frame)
    db.left, db.top = frame:GetLeft() * scale, frame:GetTop() * scale
    if not db.minimized then db.width, db.height = frame:GetWidth(), frame:GetHeight() end
    self:ApplyPosition()
end

function UI:ResetPosition()
    local db = self.core.db
    self:StopMiniDrag()
    db.left, db.top, db.width, db.height, db.minimized = nil, nil, nil, nil, false
    db.mini, db.miniLeft, db.miniTop = false, nil, nil
    self:ApplyPosition()
    self:ApplySize()
    self.core:SetVisible(true)
end

function UI:ToggleMini()
    local db = self.core.db
    db.mini = not db.mini
    GameTooltip:Hide()
    self:SetShown(self.core:IsVisible())
end

function UI:SetShown(shown)
    if self.combatHidden then return end -- shown again after combat, as asked meanwhile
    local mini = self.core.db.mini
    local was = self.frame:IsShown() or self.miniFrame:IsShown()
    if shown and not was and not self.restoring then self.core:StartFresh() end -- not queued: start clean
    if shown and not was then self.core:QueueRedraw() end -- OpenGroup's list isn't redrawn while we're closed
    if shown and mini and not self.miniFrame:IsShown() then self:ApplyMiniPosition() end
    self.frame:SetShown(shown and not mini)
    self.miniFrame:SetShown(shown and mini)
    if shown then self:Render(self.core) end
    self:UpdateSpinners()
end

-- The refresh reminder: a short glow on the Refresh button.
function UI:IsOpen()
    return self.frame and (self.frame:IsShown() or self.miniFrame:IsShown()) or false
end

function UI:GlowRefresh()
    local button = self.core.db.mini and self.miniRefresh or self.refresh
    if not button or not button:IsVisible() then return end
    if not button.glow then button.glow, button.glowOverlay = Theme.Flash(button, true) end
    button.glow:Stop()
    button.glowOverlay:Show()
    button.glow:Play()
end

function UI:Flash()
    local mini = self.core.db.mini
    local frame = mini and self.miniFrame or self.frame
    if not frame:IsVisible() then return end
    local flash = mini and self.miniFlash or self.flash
    local overlay = mini and self.miniFlashOverlay or self.flashOverlay
    flash:Stop()
    overlay:Show()
    flash:Play()
end

local function available(core, role)
    if not core.groups then return "?" end
    local count = #core.groups[role]
    return (count > 0 or core.status == "ok") and count or "?"
end

local function isPaused(core)
    -- Core skips redraws while party data is unavailable.
    return core.restricted or (not core.needed and Adapter.IsRestricted())
end

function UI:RegisterMiniInput(button, click)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:HookScript("OnMouseDown", function(self) self.wasDragged = false end)
    button:SetScript("OnDragStart", function(source)
        source.wasDragged = true
        source.pressed = false
        if source.Paint then source:Paint() end
        self.miniDragging = true
        GameTooltip:Hide()
        self.miniFrame:StartMoving()
    end)
    button:SetScript("OnDragStop", function() self:StopMiniDrag() end)
    button:SetScript("OnClick", function(owner, mouse)
        if owner.wasDragged then return end
        if mouse == "RightButton" then self:OpenSettings(owner)
        elseif click then click() end
    end)
end

function UI:ApplyMiniPosition()
    local db, strip = self.core.db, self.miniFrame
    if db.miniLeft and db.miniTop then
        place(strip, db.miniLeft, db.miniTop)
        return
    end
    local scale = parentScale(strip)
    local fullTop = self.frame:GetTop()
    local screenHeight = UIParent:GetHeight()
    local top = fullTop and fullTop * parentScale(self.frame)
        or db.top or (screenHeight + self.frame:GetHeight() * parentScale(self.frame)) / 2
    db.miniLeft = UIParent:GetWidth() - MINI_W * scale
    db.miniTop = math.max(MINI_H * scale, math.min(screenHeight, top))
    place(strip, db.miniLeft, db.miniTop)
end

function UI:StopMiniDrag()
    if not self.miniDragging then return end
    self.miniDragging = false
    local strip, db = self.miniFrame, self.core.db
    strip:StopMovingOrSizing()
    local scale = parentScale(strip)
    local left, top = strip:GetLeft() * scale, strip:GetTop() * scale
    local rightEdge = UIParent:GetWidth() - strip:GetWidth() * scale
    if left <= SNAP then left = 0
    elseif rightEdge - left <= SNAP then left = rightEdge end
    db.miniLeft, db.miniTop = left, top
    place(strip, left, top)
end

function UI:ShowRoleTip(role)
    local core = self.core
    GameTooltip:SetText(MENU_LABEL[role])
    if not core.needed or not core.groups then
        GameTooltip:AddLine("Party data unavailable")
        return
    end
    GameTooltip:AddLine(core.needed[role] and "Needed" or "Filled", unpack(core.needed[role] and C.gold or C.check, 1, 3))
    if Logic.IsFilterOn(core.char) then GameTooltip:AddLine("Filters are on", unpack(C.stale, 1, 3)) end
    local players = core.groups[role]
    for i = 1, math.min(10, #players) do
        local player = players[i]
        GameTooltip:AddLine(player.name, Adapter.ClassColor(player.classFile))
    end
    if #players > 10 then GameTooltip:AddLine("and " .. (#players - 10) .. " more") end
end

-- Keeps the time in the strip's refresh tooltip counting while the mouse rests on it.
function UI:TickMiniTip()
    if self.miniTipTicking then return end
    self.miniTipTicking = true
    C_Timer.After(1, function()
        self.miniTipTicking = false
        local refresh = self.miniRefresh
        if refresh.hovered and GameTooltip:IsOwned(refresh) then refresh.showTip() end
    end)
end

function UI:CreateMini()
    local strip = CreateFrame("Button", "LFGRadarMiniFrame", UIParent, "BackdropTemplate")
    self.miniFrame = strip
    self:TellGamepad(strip, false)
    strip:SetSize(MINI_W, MINI_H)
    strip:SetMovable(true)
    strip:SetClampedToScreen(true)
    Theme.Window(strip)
    local bg = Theme.Texture(strip, "BACKGROUND", nil, 1)
    Theme.Inset(bg, strip, 3)
    Theme.Gradient(bg, "VERTICAL", C.bodyBottom, C.bodyTop)
    self:RegisterMiniInput(strip)
    strip:HookScript("OnHide", function() self:StopMiniDrag() end)

    self.miniRows = {}
    for i, role in ipairs({ Logic.ROLES[1], Logic.ROLES[2], Logic.ROLES[3], "GROUPS" }) do
        local row = barButton(strip, "TOP", -3 - (i - 1) * 20, 20)
        row.accent = Theme.Bar(row, "LEFT", C.accent, 2, 16, 0)
        row.icon = Theme.Icon(row, 13)
        row.icon:SetPoint("LEFT", 5, 0)
        row.check = Theme.Icon(row, 8, Theme.Check, true)
        row.check:SetDrawLayer("ARTWORK", 2)
        row.check:SetPoint("BOTTOMLEFT", 13, 2)
        row.check:SetVertexColor(unpack(C.check))
        row.count = Theme.Font(row, nil, C.pillText, "RIGHT")
        row.count:SetPoint("RIGHT", -4, 0)
        row.hover = Theme.Fill(row, "BORDER", C.zebra)
        row.hover:Hide()
        Theme.HitStates(row, function(button) button.hover:SetShown(button.hovered) end)
        tooltip(row, function()
            if role == "GROUPS" then
                GameTooltip:SetText("Groups")
                GameTooltip:AddLine("Groups looking for players: " .. #(self.core.others or {}), 1, 1, 1)
                return
            end
            self:ShowRoleTip(role)
        end)
        self:RegisterMiniInput(row, function() self:ToggleMini() end)
        self.miniRows[role] = row
    end

    local footer = band(strip, "BOTTOM", 3, 21)
    Theme.Rule(footer, "TOP", C.goldRule)
    local refresh = refreshButton(footer, 18, 11)
    refresh:SetPoint("BOTTOMLEFT", 1, 1)
    refresh.icon:SetPoint("CENTER", -.5, .5)
    self.miniRefresh = refresh
    self.miniStatus = Theme.StatusIcon(refresh.content, 7)
    self.miniStatus:SetPoint("BOTTOMRIGHT", -1, 1)
    Theme.Fill(self.miniStatus, "BACKGROUND", C.status)
    tooltip(refresh, function()
        GameTooltip:SetText(REFRESH_TIP, nil, nil, nil, nil, true)
        local status, _, _, _, state = UI.StatusText(self.core)
        local r, g, b = unpack(C[state])
        GameTooltip:AddLine(status, r, g, b, true)
        self:TickMiniTip()
    end)
    -- Keep mouse input on the inactive button so it can still initiate a drag.
    self:RegisterMiniInput(refresh, function()
        if not refresh.inactive then self.core:Refresh() end
    end)
    local expand = Theme.Chrome(footer, 18, 18)
    expand:SetPoint("BOTTOMRIGHT", -1, 1)
    local box, outline = Theme.WindowGlyph(expand.content, 9, 7)
    box:SetPoint("CENTER")
    expand.glyph = outline
    expand:Paint()
    tooltip(expand, function() GameTooltip:SetText("Expand LFG Radar") end)
    self:RegisterMiniInput(expand, function() self:ToggleMini() end)
    self.miniExpand = expand
    self.miniFlash, self.miniFlashOverlay = Theme.Flash(strip)
    strip:Hide()
end

function UI:RenderMini(state)
    local core = self.core
    for role, row in pairs(self.miniRows) do
      if role == "GROUPS" then -- the same groups the full window lists
        local count = #(core.others or {})
        Theme.Solid(row.bg, unpack(C.filled))
        Theme.SetRole(row.icon, role, count == 0)
        row.accent:Hide(); row.check:Hide()
        row.count:SetText((count > 0 or core.status == "ok") and count or "?")
        row.count:SetTextColor(unpack(count > 0 and C.primary or C.filledText))
      else
        local needed = core.needed and core.needed[role]
        local filled = needed == false
        if needed then
            Theme.Gradient(row.bg, "HORIZONTAL", C.needLeft, C.needRight)
        else
            Theme.Solid(row.bg, unpack(C.filled))
        end
        Theme.SetRole(row.icon, role, filled)
        row.accent:SetShown(needed == true)
        row.check:SetShown(filled)
        row.count:SetText(available(core, role))
        row.count:SetTextColor(unpack(needed and C.pillText or filled and C.filledText or C.primary))
      end
    end
    self.miniRefresh.inactive = state == "paused" or state == "searching"
    self.miniRefresh.iconTint = state ~= "paused" and C[state] or nil
    self.miniRefresh:Paint()
    Theme.SetStatus(self.miniStatus, state)
    self.miniStatus:SetShown(state ~= "searching")
end

function UI:UpdateSpinners()
    local full, mini = self.frame:IsShown(), self.miniFrame:IsShown()
    local searching = not isPaused(self.core) and self.core.status == "searching"
    Theme.SetSpinning(self.refresh.spin, full and searching)
    Theme.SetSpinning(self.statusSpin, full and searching and not self.core.db.minimized)
    Theme.SetSpinning(self.miniRefresh.spin, mini and searching)
end

-- The filters as text, such as "Levels 55 to 60. Hidden: Mage, Rogue".
local function filterText(char)
    local parts = {}
    if char.minLevel or char.maxLevel then
        parts[1] = not char.maxLevel and "Level " .. char.minLevel .. " and up"
            or not char.minLevel and "Up to level " .. char.maxLevel
            or string.format("Levels %d to %d", char.minLevel, char.maxLevel)
    end
    local classes = {}
    for _, class in ipairs(Adapter.Classes()) do
        if char.hiddenClasses[class.file] then classes[#classes + 1] = class.name end
    end
    if #classes > 0 then parts[#parts + 1] = "Hidden: " .. table.concat(classes, ", ") end
    return table.concat(parts, ". ")
end

local function whisperTarget(line)
    if Adapter.IsRestricted() then return nil end
    local someone = line.player or line.post
    return someone and someone.name or line.group and line.group.leader
end

function UI:ShowRowTip(button)
    local p, g, post = button.line.player, button.line.group, button.line.post
    if button.line.filter then
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetText("Filters are on")
        GameTooltip:AddLine(filterText(self.core.char), 1, 1, 1, true)
        GameTooltip:AddLine("Click to change or clear them", 0.5, 0.8, 1)
        return GameTooltip:Show()
    end
    if not p and not g and not post then return GameTooltip:Hide() end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    if g then
        GameTooltip:SetText(g.leader or UNKNOWN, Adapter.ClassColor(g.classFile))
        GameTooltip:AddLine("Leader" .. (g.className and string.format(", %s %s", g.className, g.level or "?") or ""), unpack(C.muted, 1, 3))
        self:AddComposition(g)
    elseif post then
        GameTooltip:SetText(post.name, Adapter.ClassColor(post.classFile))
        GameTooltip:AddLine(post.text, 1, 1, 1, true)
        GameTooltip:AddLine(string.format("%s, %s ago", post.place, Logic.Duration(GetTime() - post.heardAt)), unpack(C.muted, 1, 3))
    else
        GameTooltip:SetText(p.name, Adapter.ClassColor(p.classFile))
        GameTooltip:AddLine(string.format("%s %s", p.className or "?", p.level or "?"), unpack(C.muted, 1, 3))
    end
    local entry = p or g or post
    if entry.zone then
        local near = entry.zone == self.core.zone
        GameTooltip:AddLine(near and entry.zone .. " (your zone)" or entry.zone, unpack(near and C.check or C.muted, 1, 3))
    end
    for _, id in ipairs(post and {} or (p or g).activityIDs) do
        GameTooltip:AddLine(fitted(id, Adapter.ActivityName(id)) or "", 1, 1, 1)
    end
    if entry.listedAt then
        GameTooltip:AddLine("Listed " .. Logic.Duration(GetTime() - entry.listedAt) .. " ago", unpack(C.muted, 1, 3))
    end
    if entry.note then GameTooltip:AddLine(entry.note, 1, 0.82, 0, true) end
    if entry.playstyle then GameTooltip:AddLine(entry.playstyle, unpack(C.muted, 1, 3)) end
    if entry.newPlayers then GameTooltip:AddLine("New player friendly", unpack(C.check, 1, 3)) end
    if entry.known and not entry.peer then
        GameTooltip:AddLine(entry.known == "guild" and "Guild member" or "Friend", unpack(C.gold, 1, 3))
    end
    if entry.peer then GameTooltip:AddLine("Uses LFG Radar", unpack(C.check, 1, 3)) end
    if entry.og then GameTooltip:AddLine(entry.passedOn and "Passed on by an OpenGroup user" or "Uses OpenGroup", unpack(C.check, 1, 3)) end
    if entry.layerCake then GameTooltip:AddLine("Passed on by a LayerCake user (shard not known)", unpack(C.check, 1, 3)) end
    if entry.shard then
        local same = entry.shard == self.core:Shard()
        GameTooltip:AddLine("Shard " .. entry.shard .. (same and " (your shard)" or ""), unpack(same and C.check or C.muted, 1, 3))
    end
    if whisperTarget(button.line) then GameTooltip:AddLine("Click to whisper, right-click for more", 0.5, 0.8, 1) end
    GameTooltip:Show()
end

function UI:Row(index)
    local row = self.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, self.body)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 7, -TOP - (index - 1) * ROW)
    row:SetPoint("TOPRIGHT", -7, -TOP - (index - 1) * ROW)
    row.bg = Theme.Fill(row, "BACKGROUND")
    row.hover = Theme.Fill(row, "BORDER")

    local header = CreateFrame("Frame", nil, row)
    row.header = header
    header.accent = Theme.Bar(header, "LEFT", C.accent, 2, 14, 1)
    header.arrow = Theme.Chevron(header, 10, C.muted)
    header.arrow:SetPoint("LEFT", 6, 0)
    header.icon = Theme.Icon(header, 13)
    header.icon:SetPoint("LEFT", 19, 0)
    header.label = Theme.Font(header, "GameFontNormalSmall", C.gold)
    header.label:SetPoint("LEFT", 36, 0)
    local pill = CreateFrame("Frame", nil, header)
    pill:SetSize(20, 13)
    pill:SetPoint("RIGHT", -4, 0)
    -- the count sits in a capsule, as Apple shows a badge
    header.pillShape = Theme.Capsule(pill, "BORDER")
    header.count = Theme.Font(pill, nil, C.pillText, "CENTER")
    header.count:SetPoint("CENTER")
    header.filled = Theme.Font(header, "GameFontDisableSmall", C.check)
    header.filled:SetPoint("RIGHT", pill, "LEFT", -5, 0)
    header.filled:SetText("Filled")
    header.check = Theme.Icon(header, 9, Theme.Check, true)
    header.check:SetPoint("RIGHT", header.filled, "LEFT", -2, 0)
    header.check:SetVertexColor(unpack(C.check))

    local player = CreateFrame("Frame", nil, row)
    row.player = player
    player.pip = Theme.Bar(player, "LEFT", C.white, 2, 10, 7)
    player.level = Theme.Font(player, nil, C.level, "RIGHT")
    player.level:SetWidth(16)
    player.level:SetPoint("RIGHT", -4, 0)
    player.class = Theme.Font(player, "GameFontDisableSmall", C.class, "RIGHT")
    player.class:SetWidth(48)
    player.class:SetPoint("RIGHT", player.level, "LEFT", -5, 0)
    player.age = Theme.Font(player, "GameFontDisableSmall", C.class, "RIGHT")
    player.age:SetWidth(24)
    player.age:SetPoint("RIGHT", player.class, "LEFT", -4, 0)
    player.name = Theme.Font(player)
    player.star = Theme.Icon(player, 9, Theme.Star, true)
    player.star:SetPoint("LEFT", 13, 0)

    -- Another group: one icon per slot, or an icon and a count per role when it is bigger than a party.
    local group = CreateFrame("Frame", nil, row)
    row.group = group
    group.icons, group.numbers = {}, {}
    for i = 1, Logic.PARTY_SIZE do
        group.icons[i] = Theme.Icon(group, 13)
        group.numbers[i] = Theme.Font(group)
        group.numbers[i]:SetPoint("LEFT", group.icons[i], "RIGHT", 2, 0)
    end
    group.size = Theme.Font(group, nil, C.level, "RIGHT")
    group.size:SetPoint("RIGHT", -4, 0)
    group.age = Theme.Font(group, "GameFontDisableSmall", C.class, "RIGHT")
    group.age:SetWidth(24)
    group.age:SetPoint("RIGHT", group.size, "LEFT", -4, 0)
    group.star = Theme.Icon(group, 9, Theme.Star, true)
    group.star:SetPoint("RIGHT", group.age, "LEFT", -2, 0)

    -- A chat post: who, what kind, the roles it names, and how long ago.
    local post = CreateFrame("Frame", nil, row)
    row.post = post
    post.pip = Theme.Bar(post, "LEFT", C.white, 2, 10, 7)
    post.age = Theme.Font(post, "GameFontDisableSmall", C.class, "RIGHT")
    post.age:SetWidth(38)
    post.age:SetPoint("RIGHT", -4, 0)
    post.icons = {}
    for i = 1, #Logic.ROLES do
        post.icons[i] = Theme.Icon(post, 12)
        post.icons[i]:SetPoint("RIGHT", post.age, "LEFT", -3 - (#Logic.ROLES - i) * 13, 0)
    end
    post.kind = Theme.Font(post, nil, C.gold, "RIGHT")
    post.kind:SetWidth(24)
    post.kind:SetPoint("RIGHT", post.icons[1], "LEFT", -3, 0)
    post.name = Theme.Font(post)
    post.star = Theme.Icon(post, 9, Theme.Star, true)
    post.star:SetPoint("LEFT", 13, 0)
    post.name:SetPoint("RIGHT", post.kind, "LEFT", -4, 0)

    -- Says that the filters are leaving people out.
    local filter = CreateFrame("Frame", nil, row)
    row.filter = filter
    filter.label = Theme.Font(filter, nil, C.stale)
    filter.label:SetPoint("LEFT", 7, 0)
    filter.label:SetPoint("RIGHT", -4, 0)

    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    Theme.HitStates(row, function(button) self:PaintRow(button) end)
    row:SetScript("OnClick", function(button, mouse)
        local line = button.line
        if line.dungeon then return end
        if line.filter then
            self:OpenFilters(button)
        elseif mouse == "RightButton" then
            self:OpenRow(button)
        elseif line.role then
            if self.core.needed and self.core.groups then self.core:ToggleRole(line.role) end
        else
            local name = whisperTarget(line)
            if name then self:WhisperRow(name, line) end
        end
        self:Catch() -- what the click changed, and news that waited, show at once
    end)
    row:HookScript("OnEnter", function(button) self:ShowRowTip(button); self:GamepadEdge(button) end)
    row:HookScript("OnLeave", function()
        GameTooltip:Hide()
        C_Timer.After(0, function() -- after the next row's OnEnter, when moving down the list
            if self.held and not self:Holding() then self:Render(self.core) end
        end)
    end)
    self.rows[index] = row
    return row
end

-- New data waits while the mouse is on a row, so the row does not move away just before a click.
function UI:Holding()
    if self.catching then return false end
    for _, row in ipairs(self.rows) do
        if row:IsShown() and row.hovered and not (row.line and row.line.dungeon) then return true end
    end
    return false
end

-- Draws now, even under the mouse.
function UI:Catch()
    self.catching = true
    self:Render(self.core)
    self.catching = false
end

function UI:PaintRow(row)
    local line = row.line
    local hover, down = row.hovered, row.pressed
    if line.dungeon then row.hover:Hide(); Theme.PlaceContent(row.filter, row, 0, 0); return end
    row.hover:SetShown(hover or down)
    if line.role then
        Theme.Solid(row.hover, unpack(down and { 0, 0, 0, .20 }
            or line.needed and { 1, .82, 0, .10 } or { 1, 1, 1, .07 }))
        row.header.arrow:SetVertexColor(unpack(hover and C.white or line.needed and C.muted or C.filledText))
        Theme.PlaceContent(row.header, row, 0, down and -1 or 0)
    else
        local blocked = self.core.restricted and not line.filter
        if blocked then Theme.Solid(row.hover, 1, 1, 1, .04)
        elseif down then Theme.Solid(row.hover, unpack(C.rowPress))
        else Theme.Gradient(row.hover, "HORIZONTAL", C.hoverLeft, C.hoverRight) end
        row.player.pip:SetAlpha(hover and not blocked and 1 or .85)
        Theme.PlaceContent(line.group and row.group or line.post and row.post or line.filter and row.filter or row.player, row, 0, down and not blocked and -1 or 0)
    end
end

function UI:PaintGroup(content, group)
    local big, filled = group.slots > Logic.PARTY_SIZE, {}
    for _, role in ipairs(Logic.ROLES) do
        if big then filled[#filled + 1] = role
        else for _ = 1, group.counts[role] do filled[#filled + 1] = role end end
    end
    for i, icon in ipairs(content.icons) do
        local role = filled[i] or i <= group.size and "UNKNOWN" or "EMPTY"
        icon:SetPoint("LEFT", 7 + (i - 1) * (big and 34 or 17), 0)
        icon:SetShown(filled[i] ~= nil or not big and i <= group.slots)
        Theme.SetRole(icon, role, false)
        content.numbers[i]:SetShown(big and filled[i] ~= nil)
        content.numbers[i]:SetText(big and group.counts[role] or "")
    end
    content.star:SetShown(group.known ~= nil)
    content.size:SetText(UI.PlaystyleIcon(group) .. group.size .. "/" .. group.slots .. self:ChatMark(group.leader))
    local showAge = group.listedAt ~= nil and self.frame:GetWidth() >= 236
    content.age:SetShown(showAge)
    content.age:SetText(showAge and Logic.ShortAge(GetTime() - group.listedAt) or "")
    content:SetAlpha((self.core.stale and not group.peer or self.core.restricted) and .62 or 1)
end

function UI:PaintPost(content, post)
    local r, g, b = Adapter.ClassColor(post.classFile)
    content.pip:SetColorTexture(r, g, b, 1)
    content.name:SetTextColor(r, g, b)
    content.name:SetText(UI.PlaystyleIcon(post) .. post.name .. self:ShardTag(post.shard) .. self:ChatMark(post.name))
    content.star:SetShown(post.known ~= nil)
    content.name:SetPoint("LEFT", post.known and 25 or 14, 0)
    content.kind:SetText(post.kind)
    content.kind:SetTextColor(unpack(post.kind == "LFM" and C.gold or C.searching))
    local named = {}
    for _, role in ipairs(Logic.ROLES) do
        if post.roles[role] then named[#named + 1] = role end
    end
    for i, icon in ipairs(content.icons) do
        local role = named[i - #content.icons + #named] -- against the right side
        icon:SetShown(role ~= nil)
        if role then Theme.SetRole(icon, role, false) end
    end
    content.age:SetText(Logic.Duration(GetTime() - post.heardAt))
    content:SetAlpha(self.core.restricted and .62 or 1)
end

function UI:PaintLine(row, line)
    local header, player = row.header, row.player
    header:SetShown(line.role ~= nil)
    player:SetShown(line.player ~= nil)
    row.group:SetShown(line.group ~= nil)
    row.post:SetShown(line.post ~= nil)
    row.filter:SetShown(line.filter ~= nil or line.dungeon ~= nil)
    if line.role then
        local needed = line.needed
        local filled = needed == false
        if needed then Theme.Gradient(row.bg, "HORIZONTAL", C.needLeft, C.needRight)
        else Theme.Solid(row.bg, unpack(C.filled)) end
        header.accent:SetShown(needed == true)
        header.arrow:SetShown(needed ~= nil or not Logic.SLOTS[line.role])
        header.arrow:SetRotation(line.expanded and -math.pi / 2 or 0)
        Theme.SetRole(header.icon, line.role, filled)
        header.label:SetText(LABEL[line.role])
        header.label:SetTextColor(unpack(needed and C.gold or filled and C.filledText or C.primary))
        header.filled:SetShown(filled)
        header.check:SetShown(filled)
        header.pillShape:SetColor(unpack(needed and { 1, .82, .25, .22 } or { 1, 1, 1, .06 }))
        header.count:SetText(line.count)
        header.count:SetTextColor(unpack(needed and C.pillText or filled and C.filledText or C.primary))
    elseif line.group then
        Theme.Solid(row.bg, unpack(line.even and C.zebra or { 0, 0, 0, 0 }))
        self:PaintGroup(row.group, line.group)
    elseif line.post then
        Theme.Solid(row.bg, unpack(line.even and C.zebra or { 0, 0, 0, 0 }))
        self:PaintPost(row.post, line.post)
    elseif line.filter then
        Theme.Solid(row.bg, unpack(C.filled))
        row.filter.label:SetTextColor(unpack(C.stale))
        row.filter.label:SetText(line.text)
    elseif line.dungeon then -- a small label above the people for one dungeon
        Theme.Solid(row.bg, 0, 0, 0, 0)
        row.filter.label:SetTextColor(unpack(C.muted))
        row.filter.label:SetText(line.text)
    else
        local p = line.player
        Theme.Solid(row.bg, unpack(line.even and C.zebra or { 0, 0, 0, 0 }))
        local r, g, b = Adapter.ClassColor(p.classFile)
        player.pip:SetColorTexture(r, g, b, 1)
        player.name:SetTextColor(r, g, b)
        player.name:SetText(UI.PlaystyleIcon(p) .. p.name .. self:ShardTag(p.shard) .. self:ChatMark(p.name))
        player.star:SetShown(p.known ~= nil)
        player.name:SetPoint("LEFT", p.known and 25 or 14, 0)
        -- The color already says the class, so the column shows the zone when the game tells us.
        player.class:SetWidth(math.max(48, math.min(110, math.floor(self.frame:GetWidth() * .3))))
        player.class:SetText(p.zone or p.className or "") -- blank when nobody told us (results passed on from another shard)
        player.class:SetTextColor(unpack(p.zone and p.zone == self.core.zone and C.check or C.class))
        player.level:SetText(p.level and p.level > 0 and p.level or "")
        -- How long the listing has been up, where there is room for it.
        local showAge = p.listedAt ~= nil and self.frame:GetWidth() >= 236
        player.age:SetShown(showAge)
        player.age:SetText(showAge and Logic.ShortAge(GetTime() - p.listedAt) or "")
        player.name:SetPoint("RIGHT", showAge and player.age or player.class, "LEFT", -6, 0)
        player:SetAlpha((self.core.stale and not p.peer or self.core.restricted) and .62 or 1)
    end
    row.line = line
    self:PaintRow(row)
    if row.hovered then self:ShowRowTip(row) end -- scrolling or new data put someone else under the mouse
end

function UI.StatusText(core)
    local refreshed = core.refreshedAt and "Refreshed " .. Logic.Duration(GetTime() - core.refreshedAt) .. " ago"
    if isPaused(core) then return "Paused: hidden by the game in here", 1, 0.6, 0.2, "paused" end
    if core.status == "searching" then return "Searching...", 0.6, 0.8, 1, "searching" end
    if core.status == "failed" then
        return refreshed and ("Search failed. " .. refreshed) or "Search failed. Try Refresh", 1, 0.4, 0.4, "failed"
    end
    if core.status == "never" then return "No data yet. Click Refresh", 1, 0.82, 0, "never" end
    if core.stale then return refreshed .. ". Click Refresh", 1, 0.6, 0.2, "stale" end
    local done = core.sweep and core.sweep.done
    if done and done.step > 0 then refreshed = refreshed .. " (" .. done.step .. " of " .. done.of .. ")" end
    return refreshed, 0.5, 0.9, 0.5, "ok"
end

function UI:ShowAge()
    self.status:SetText((UI.StatusText(self.core)))
    for _, row in ipairs(self.rows) do
        local line = row:IsShown() and row.line
        local listed = line and (line.player or line.group)
        if listed and listed.listedAt then
            local content = line.player and row.player or row.group
            if content.age:IsShown() then content.age:SetText(Logic.ShortAge(GetTime() - listed.listedAt)) end
            if row.hovered then self:ShowRowTip(row) end
        end
        local post = line and line.post
        if post then
            row.post.age:SetText(Logic.Duration(GetTime() - post.heardAt))
            if row.hovered then self:ShowRowTip(row) end
        end
    end
    self:TickAge()
end

-- Counts up the time since the last refresh and since each chat post. Runs only while the full window shows them.
function UI:TickAge()
    local posts = self.core.posts
    if self.ticking or not self.core.refreshedAt and not (posts and posts[1]) and not self.held or not self.body:IsVisible() then return end
    self.ticking = true
    C_Timer.After(1, function()
        self.ticking = false
        if not self.body:IsVisible() then return end
        self:ShowAge()
    end)
end

function UI.ActivityText(core)
    local b = core.browse
    if b then -- plain and neutral: only a look, not what we are listed for
        local name = b.activityID and Adapter.ActivityName(b.activityID)
        if b.ids and #b.ids > 1 then name = #b.ids .. " activities" end -- short, so it fits the top line
        if b.ids and #b.ids == 0 then name = "nothing ticked" end
        return "Browsing: " .. (name or (Adapter.CategoryName(b.categoryID) or "?") .. (core.db.everyLevel and ", any" or ", any for my level"))
    end
    if core:FollowsListing() then
        local ids = core.listing.ids
        return "Listed: " .. (fitted(ids[1], Adapter.ActivityName(ids[1])) or "?") .. (#ids > 1 and " +" .. #ids - 1 or "")
    end
    local id = core.char.activityID
    local kind = Adapter.CategoryName(core:Category())
    local what = id and fitted(id, Adapter.ActivityName(id)) or (core.db.everyLevel and "Any" or "Any for my level")
    return kind and kind .. ": " .. what or what
end

-- Rows for a section. When we look for more than one dungeon, entries are split by dungeon, each under a small label, in the order the dungeons are listed. Someone listed
-- for several of them shows once, under the first.
function UI.SplitByDungeon(core, list, field, extra)
    local _, wanted = core:WantedActivities()
    local order = {}
    for _, id in ipairs(wanted or {}) do order[#order + 1] = Adapter.ActivityLevels(id) end
    table.sort(order, Adapter.HighestFirst) -- highest level dungeon first, everywhere
    local rank = {}
    for i, a in ipairs(order) do rank[a.id] = rank[a.id] or i end
    local keyed, seen = {}, {}
    for i, item in ipairs(list) do
        local best
        for _, id in ipairs(item.activityIDs or {}) do
            if rank[id] and (not best or rank[id] < rank[best]) then best = id end
        end
        keyed[i] = { item = item, id = best, at = i }
        if best then seen[best] = true end
    end
    local count = 0
    for _ in pairs(seen) do count = count + 1 end
    -- Listed for several: always name the dungeon. Browsing a whole category: only when it is mixed.
    local split = #(order or {}) >= 2 and #list > 0 and (core:FollowsListing() and not core.browse or count >= 2)
    local lines = {}
    if not split then
        for i, item in ipairs(list) do
            local line = { [field] = item, even = i % 2 == 0 }
            for k, v in pairs(extra or {}) do line[k] = v end
            lines[#lines + 1] = line
        end
        return lines
    end
    table.sort(keyed, function(a, b)
        local ra, rb = a.id and rank[a.id] or math.huge, b.id and rank[b.id] or math.huge
        if ra ~= rb then return ra < rb end
        return a.at < b.at
    end)
    local current, n = false, 0
    for _, k in ipairs(keyed) do
        if k.id ~= current then
            current, n = k.id, 0
            lines[#lines + 1] = { dungeon = true, text = k.id and Adapter.ActivityName(k.id) or "Other" }
        end
        n = n + 1
        local line = { [field] = k.item, even = n % 2 == 0 }
        for key, v in pairs(extra or {}) do line[key] = v end
        lines[#lines + 1] = line
    end
    return lines
end

function UI:Render(core)
    if self.listingButton then self.listingButton.label:SetText(IsInGroup() and "List Group" or "List Self") end
    if self.RenderDrawer then self:RenderDrawer() end -- the party may have changed who can edit the listing
    if self.RenderBrowse then self:RenderBrowse() end
    local text, _, _, _, state = UI.StatusText(core)
    if self.miniFrame:IsShown() then
        self:RenderMini(state)
        self:UpdateSpinners()
        return
    end
    if not self.frame:IsShown() then return end

    local lines = {}
    if Logic.IsFilterOn(core.char) then
        lines[1] = { filter = true, text = string.format("Filters on: %d hidden", core.filteredOut) }
    end
    for _, role in ipairs(Logic.ROLES) do
        local needed = core.needed and core.needed[role]
        local expanded = core.groups and needed ~= nil and core:IsExpanded(role)
        local count = available(core, role)
        lines[#lines + 1] = {
            role = role, expanded = expanded, needed = needed, count = count,
            text = string.format("%s%s (%s)%s", needed == nil and "" or expanded and "- " or "+ ",
                LABEL[role], count, needed == false and "  filled" or ""),
        }
        if expanded then
            for _, line in ipairs(UI.SplitByDungeon(core, core.groups[role], "player", { offers = role })) do lines[#lines + 1] = line end
        end
    end
    for _, section in ipairs({ { "GROUPS", "group", core.others or {} }, { "CHAT", "post", core.posts or {} } }) do
        local role, field, list = unpack(section)
        if #list > 0 then
            local expanded = core:IsExpanded(role)
            lines[#lines + 1] = { role = role, expanded = expanded, count = #list,
                text = string.format("%s %s (%d)", expanded and "-" or "+", LABEL[role], #list) }
            for _, line in ipairs(UI.SplitByDungeon(core, expanded and list or {}, field)) do lines[#lines + 1] = line end
        end
    end
    local onRadar = {}
    for _, list in pairs(core.groups or {}) do for _, p in ipairs(list) do onRadar[core.ChatKey(p.name)] = true end end
    for _, g in ipairs(core.others or {}) do if g.leader then onRadar[core.ChatKey(g.leader)] = true end end
    for _, p in ipairs(core.posts or {}) do onRadar[core.ChatKey(p.name)] = true end
    core.onRadar = onRadar
    if self:Holding() then
        self.held = true -- drawn once the mouse leaves the list
    else
        self.held, self.lines = false, lines
    end
    self.activityText:SetText(UI.ActivityText(core))
    self.activityText:SetTextColor(unpack(core.browse and C.gold or C.primary))
    self:RefreshSettings() -- an open settings window follows changes made elsewhere
    for role, label in pairs(self.partyCounts) do
        local count, slots = core.counts and core.counts[role], Logic.SLOTS[role]
        if core.partySize then slots = nil end -- a bigger dungeon has no fixed split: just how many
        label:SetText(count and (slots and string.format("%d/%d", count, slots) or tostring(count)) or "?")
        label:SetTextColor(unpack(count and slots and count >= slots and C.partyFilled or C.primary))
    end
    self.lfm.inactive = core:LFMText() == nil
    self.lfm:Paint()
    local hasUnknown = (core.unknown or 0) > 0
    self.unknownIcon:SetShown(hasUnknown)
    self.unknownText:SetShown(hasUnknown)
    self.status:SetText(text)
    self:TickAge()
    self.status:SetTextColor(unpack(C[state]))
    Theme.SetStatus(self.statusIcon, state)
    local refresh = self.refresh
    refresh.inactive = state == "paused" or state == "searching"
    refresh.iconTint = state == "searching" and C.searching or nil
    refresh:SetEnabled(not refresh.inactive)
    refresh:Paint()
    self:Layout()
    self:UpdateSpinners()
end

function UI:Layout()
    local width = self.frame:GetWidth()
    local wide = width >= 236
    local refresh = self.refresh
    refresh:SetWidth(wide and 60 or 20)
    refresh.label:SetShown(wide)
    refresh.icon:ClearAllPoints()
    if wide then refresh.icon:SetPoint("LEFT", 5, 0)
    else refresh.icon:SetPoint("CENTER") end
    self.partyLabel:SetText(wide and "Party" or "") -- room for the LFM button
    local unknown = self.core.unknown or 0
    -- Narrow, the warning icon alone says it, and the party bar's tooltip gives the number.
    self.unknownText:SetText(width >= 245 and string.format("%d unknown", unknown) or width >= 236 and unknown .. "?" or "")
    if self.core.db.minimized then return end

    local height = self.frame:GetHeight()
    local strip = self.drawerShown and self.DRAWER_H or self.browseShown and self.BROWSE_H or nil
    if strip and height < self:DrawerNeeds(strip) and not (self.grownTo and self.grownTo >= self:DrawerNeeds(strip)) then -- made too short for it
        self.grownFrom = nil
        if self.drawerShown then self:ToggleDrawer(false) else self:ToggleBrowse(false) end
        return
    end
    local top = TOP + (strip or 0) -- the list starts below My listing or Browse while one is open
    local visible = math.max(1, math.floor((height - top - BOTTOM) / ROW))
    local maxOffset = math.max(0, #self.lines - visible)
    self.offset = math.max(0, math.min(self.offset, maxOffset))
    self.visible, self.maxOffset = visible, maxOffset
    self.scrollBar:SetShown(maxOffset > 0)
    local gutter = maxOffset > 0 and -12 or -7 -- rows stop short of the scroll bar, so both can be clicked
    for i = 1, math.max(visible, #self.rows) do
        local line = i <= visible and self.lines[i + self.offset] or nil
        if line then
            local row = self:Row(i)
            row:SetPoint("TOPLEFT", 7, -top - (i - 1) * ROW)
            row:SetPoint("TOPRIGHT", gutter, -top - (i - 1) * ROW)
            self:PaintLine(row, line)
            row:Show()
        elseif self.rows[i] then
            self.rows[i]:Hide()
        end
    end
    self.track:SetPoint("TOPRIGHT", -4, -(top + 1))
    self.scrollHit:SetPoint("TOPRIGHT", -1, -(top + 1))
    self.track:SetShown(maxOffset > 0)
    self.thumb:SetShown(maxOffset > 0)
    if maxOffset > 0 then
        local trackHeight = math.max(0, height - (top + 1) - 39)
        local thumbHeight = math.min(trackHeight, math.max(16, math.floor(trackHeight * visible / #self.lines)))
        self.thumb:SetHeight(thumbHeight)
        self.thumb:SetPoint("TOPRIGHT", self.track, "TOPRIGHT", 0,
            -math.floor((trackHeight - thumbHeight) * self.offset / maxOffset))
    end
end

-- Beside the game's invite: which dungeon the inviter is listed for, as far as LFG Radar knows, and how old that is.
-- The note's text, short: the title already names the inviter. lookedUp: an LFG search found nothing.
function UI:InviteText(info, crossShard, lookedUp)
    local shard = crossShard and " Other shard." or ""
    if not info then
        return (lookedUp and "Not listed in LFG." or "Dungeon not known yet.") .. shard
    end
    local names = {}
    for _, id in ipairs(info.activityIDs) do names[#names + 1] = Adapter.ActivityName(id) or "?" end
    local what = table.concat(names, ", ")
    local extra = ""
    if info.size and info.slots then extra = string.format(", %d/%d", info.size, info.slots) end
    if info.counts and info.slots then
        local free, missing, slots = Logic.OpenRoles(info.counts, info.size, info.slots)
        local open = {}
        if slots > Logic.PARTY_SIZE then
            if free > 0 then open[1] = free .. " more, any role" end
        else
            for _, role in ipairs(Logic.ROLES) do
                if missing[role] then open[#open + 1] = missing[role] .. " " .. LABEL[role]:lower() end
            end
        end
        if #open > 0 then extra = extra .. ", needs " .. table.concat(open, ", ") end
    end
    local age = info.age == math.huge and "" or ", " .. Logic.Duration(info.age) .. " ago"
    return string.format("%s %s%s\nFrom %s%s.%s", info.current and "Listed for" or "Last seen for", what, extra, info.from, age, shard)
end

-- The game's party invite dialog while it is up, or nil.
function UI.InvitePopup()
    if StaticPopup_Visible then
        local name = StaticPopup_Visible("PARTY_INVITE")
        if name and _G[name] then return _G[name] end
    end
    for i = 1, 4 do
        local popup = _G["StaticPopup" .. i]
        if popup and popup.IsShown and popup:IsShown() and popup.which == "PARTY_INVITE" then return popup end
    end
    return nil
end

function UI:ShowInvite(name, info, crossShard, lookedUp)
    local short = Adapter.Short(name) or name
    local text = self:InviteText(info, crossShard, lookedUp)
    print("|cffffd100LFG Radar:|r Invite from " .. short .. ": " .. text:gsub("\n", " "))
    if self.combatHidden then return end -- the chat line is enough in combat
    local f = self.invite
    if not f then
        f = CreateFrame("Frame", "LFGRadarInvite", UIParent, "BackdropTemplate")
        f:SetSize(260, 46)
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        Theme.Window(f)
        f:SetBackdropColor(C.frame[1], C.frame[2], C.frame[3], 1)
        f.title = Theme.Font(f, "GameFontNormalSmall", C.gold, "LEFT")
        f.title:SetPoint("TOPLEFT", 10, -8)
        f.title:SetWidth(150) -- room for Look up and the close button
        f.text = Theme.Font(f, "GameFontHighlightSmall", C.white, "LEFT")
        f.text:SetPoint("TOPLEFT", 10, -26)
        f.text:SetWidth(240)
        f.text:SetWordWrap(true)
        f.text:SetMaxLines(0) -- wrap as far as it needs, at any text size or font
        -- Look up: one LFG search over every dungeon, only when clicked (a search needs a click).
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", -1, -1)
        close:SetScript("OnClick", function() self:HideInvite() end)
        f.close = close
        local look = Theme.Chrome(f, 70, 18, true)
        look:SetPoint("TOPRIGHT", -26, -6)
        look.label = Theme.Font(look.content, "GameFontNormalSmall", C.pillText)
        look.label:SetPoint("CENTER")
        look.label:SetText("Look up")
        look:Paint()
        action(look, "Search the LFG tool for them", function() self:LookUpInviter() end)
        f.look = look
        self.invite = f
        self:ApplyScale()
    end
    f.name, f.crossShard = name, crossShard
    f.title:SetText("LFG Radar: " .. short)
    f.text:SetText(text)
    f.look:SetShown(not info and not lookedUp and not Adapter.IsRestricted())
    f:SetHeight(34 + math.max(14, f.text:GetStringHeight() or 14))
    f:ClearAllPoints()
    -- Under the game's invite dialog, whichever popup slot it is in; we only read where it is.
    local below = UI.InvitePopup()
    local bottom, centerX = below and below:GetBottom(), below and select(1, below:GetCenter())
    if bottom and centerX then
        local scale = below:GetEffectiveScale() / f:GetEffectiveScale()
        f:SetPoint("TOP", UIParent, "BOTTOMLEFT", centerX * scale, bottom * scale - 4)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -260)
    end
    -- Gone with the game's invite dialog: accepted, declined or timed out, whatever event the game sends.
    -- The dialog may only show a moment after the invite event, so it is looked for every time.
    f.seen = below ~= nil
    f.watch = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        f.watch = f.watch + elapsed
        if f.watch < .25 then return end
        f.watch = 0
        local popup = UI.InvitePopup()
        if popup then f.seen = true
        elseif f.seen and not f.lookingUp then self:HideInvite() end
    end)
    -- Accept and Decline on the game's dialog end the invite too; we only listen.
    if not UI.inviteHooked and hooksecurefunc then
        UI.inviteHooked = true
        for _, name in ipairs({ "AcceptGroup", "DeclineGroup" }) do
            if type(_G[name]) == "function" then hooksecurefunc(name, function() UI:HideInvite() end) end
        end
    end
    f:Show()
    f.token = (f.token or 0) + 1
    local token = f.token
    C_Timer.After(60, function() if f.token == token then f:Hide() end end)
end

function UI:LookUpInviter()
    local f = self.invite
    if not f or not f:IsShown() or Adapter.IsRestricted() then return end
    f.lookingUp = f.name
    f.look:Hide()
    f.text:SetText("Looking in LFG...")
    Adapter.Search(self.core:Category(), nil, self.core.db.everyLanguage)
end

-- A search finished (or failed): if we were looking up an inviter whose invite is still open, say what we found.
function UI:InviteLookupDone(ok)
    local f = self.invite
    local name = f and f.lookingUp
    if not name then return end
    f.lookingUp = nil
    if not f:IsShown() then return end
    if not ok then f.text:SetText("Look-up failed. Try again in a moment."); f.look:Show(); return end
    self:ShowInvite(name, self.core:InviteInfo(name), f.crossShard, true)
end

function UI:HideInvite()
    if self.invite then self.invite:SetScript("OnUpdate", nil); self.invite.lookingUp = nil; self.invite.token = (self.invite.token or 0) + 1; self.invite:Hide() end
end

-- The game's own controller focus (WoW Forever): a window it has been told about is reached with View, LT/RT switch
-- windows, the D-pad moves between buttons, A clicks and B goes back, as on Blizzard's windows.
-- Never in combat: the game blocks these calls there, and LFG Radar does not take the controller then.
-- Off for now: on the Steam Deck, handing our windows to the game's controller code made the game block
-- LFG Radar over and over ("blocked from an action only available to the Blizzard UI"), until it was disabled.
UI.GAMEPAD_FOCUS = _G.LFGRadarGamepadFocus == true -- a developer switch, set before the addon loads
local function gamepadManager()
    if not UI.GAMEPAD_FOCUS then return nil end
    local mode = _G.GamepadMode
    local manager = type(mode) == "table" and mode.FrameControlsManager
    if type(manager) ~= "table" or type(manager.FrameShown) ~= "function" then return nil end
    local input = _G.InputUtil
    if type(input) == "table" and input.IsGamepadUIEnabled and not input.IsGamepadUIEnabled() then return nil end
    local restricted = C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum and Enum.AddOnRestrictionType
        and C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat)
    if restricted or InCombatLockdown and InCombatLockdown() then return nil end
    return manager
end

UI.gamepadFrames = {}
-- Hands controller focus to one of our windows (the focus key binding, or opening a window while already in the UI).
function UI:GamepadFocus(frame)
    local manager = gamepadManager()
    if not manager or not frame or not frame:IsShown() then return false end
    if self.gamepadFrames[frame] then pcall(manager.FrameHidden, manager, frame) end -- registered already: register again to refocus
    local ok, shown = pcall(manager.FrameShown, manager, frame)
    self.gamepadFrames[frame] = ok and shown ~= false or nil
    return self.gamepadFrames[frame] == true
end

-- Gives controller focus back: the window closed, or B on the main window.
function UI:GamepadRelease(frame)
    if not self.gamepadFrames[frame] then return end
    local manager = gamepadManager()
    if not manager then self.releaseLater = true; return end -- in combat: after it
    self.gamepadFrames[frame] = nil
    pcall(manager.FrameHidden, manager, frame)
end

function UI:GamepadReleaseAll()
    for frame in pairs(self.gamepadFrames) do self:GamepadRelease(frame) end
end

function UI:GamepadReleaseLater()
    if not self.releaseLater then return end
    self.releaseLater = nil
    for frame in pairs(self.gamepadFrames) do
        if not frame:IsShown() then self:GamepadRelease(frame) end
    end
end

function UI:TellGamepad(frame, closes)
    frame:HookScript("OnShow", function()
        local manager = gamepadManager()
        if manager and manager.isUIFocused then self:GamepadFocus(frame) end -- opened from another window: go there
    end)
    frame:HookScript("OnHide", function() self:GamepadRelease(frame) end)
    if not UI.GAMEPAD_FOCUS then return end
    -- B: a dialog closes; the main window stays up and the controller goes back to the game.
    frame.SmartNavigationCloseHandler = function()
        if closes then frame:Hide() else self:GamepadRelease(frame) end
        return true
    end
end

-- With the controller in the list, moving onto the first or last row scrolls one row and keeps the highlight
-- on the same player, so the D-pad walks the whole list.
function UI:GamepadEdge(row)
    local nav = _G.SmartNavigation
    if self.edgeBusy or (self.visible or 0) < 3 then return end -- too few rows to keep one above and below
    if not self.gamepadFrames[self.frame] or type(nav) ~= "table" or not nav.GetCurrentButton then return end
    if nav:GetCurrentButton() ~= row or not gamepadManager() then return end
    if type(nav.currentDirections) ~= "table" or #nav.currentDirections == 0 then return end -- a D-pad move, not a click
    local index
    for i, other in ipairs(self.rows) do if other == row then index = i end end
    if not index then return end
    local target
    if index >= (self.visible or 0) and self.offset < (self.maxOffset or 0) then
        self:ScrollBy(1); target = self.rows[index - 1]
    elseif index <= 1 and self.offset > 0 then
        self:ScrollBy(-1); target = self.rows[2]
    end
    if target and nav.SetTargetButtonForFrame then
        self.edgeBusy = true
        pcall(nav.SetTargetButtonForFrame, nav, self.frame, target)
        self.edgeBusy = nil
    end
end

-- Combat: LFG Radar's windows step aside, and the ones that were open come back after, a half-typed whisper too.
function UI:HideForCombat()
    self:GamepadReleaseAll() -- give the controller back while the game still allows it
    if self.core.db.hideInCombat == false or self.combatHidden then return end
    self:HideInvite()
    local hidden = { main = self.core:IsVisible(), windows = {} }
    for _, key in ipairs({ "whispers", "settingsWindow", "report", "who" }) do
        local f = self[key]
        if f and f:IsShown() then hidden.windows[#hidden.windows + 1] = f end
    end
    self.combatHidden = hidden
    for _, f in ipairs(hidden.windows) do f:Hide() end
    self.frame:Hide()
    self.miniFrame:Hide()
    GameTooltip:Hide()
end

function UI:ShowAfterCombat()
    self:GamepadReleaseLater()
    local hidden = self.combatHidden
    if not hidden then return end
    self.combatHidden = nil
    self.restoring = true -- back after combat: as it was, not a fresh start
    self:SetShown(self.core:IsVisible())
    self.restoring = nil
    for _, f in ipairs(hidden.windows) do
        if f == self.whispers then self:OpenWhispers(f.key, nil, nil, true) -- with what arrived meanwhile; the draft stays
        else
            f:Show()
            if f == self.settingsWindow then self:RefreshSettings() end
        end
    end
    if hidden.report then self:ShowReport(unpack(hidden.report)) end
    if hidden.openWhispers then self:OpenWhispers(unpack(hidden.openWhispers, 1, 3)) end
end

-- ConsolePort, when installed, moves its own cursor over the frames it is told about. Without it nothing happens.
function UI:TellConsolePort(frame)
    self:TellGamepad(frame, frame ~= self.frame and frame ~= self.miniFrame)
    local CP = _G.ConsolePort
    if frame and type(CP) == "table" and type(CP.AddInterfaceCursorFrame) == "function" then
        pcall(CP.AddInterfaceCursorFrame, CP, frame)
    end
end

-- Moves the list by some rows: the mouse wheel, the scroll bar, or a key binding.
function UI:ScrollBy(rows)
    if not self.frame:IsShown() or self.core.db.minimized then return end -- nothing to scroll
    if self.held then self:Catch() end -- scrolling moves the rows anyway, so show what is new first
    self.offset = self.offset + rows
    self:Layout()
end

function UI:OpenRow(owner)
    local line, core = owner.line, self.core
    local name = whisperTarget(line)
    if not name then return end
    GameTooltip:Hide()
    UI.Menu(owner, function(_, root)
        root:CreateTitle(name)
        root:CreateButton("Whisper", function() self:WhisperRow(name, line) end)
        if (line.player or line.post and line.post.kind == "LFG") and Adapter.CanInvite() then
            root:CreateButton("Invite to group", function() Adapter.Invite(name) end)
        end
        root:CreateButton("Look up with /who", function() Adapter.Who(name) end)
        root:CreateDivider()
        root:CreateButton("Hide until I log out", function() core:Hide(name) end)
        root:CreateButton("Always hide", function() core:Hide(name, true) end)
    end)
end

function UI:AddFilters(menu)
    local core = self.core
    local char = core.char
    menu:CreateButton("Clear filters", function() core:ClearFilters() end)
    for _, limit in ipairs({ "minLevel", "maxLevel" }) do
        local lowest = limit == "minLevel"
        local sub = menu:CreateButton(lowest and "Lowest level" or "Highest level")
        sub:SetScrollMode(300)
        local function isSelected(level) return (char[limit] or 0) == level end
        local function select(level)
            level = level > 0 and level or nil
            if lowest then core:SetLevels(level, char.maxLevel) else core:SetLevels(char.minLevel, level) end
        end
        sub:CreateRadio("Any", isSelected, select, 0)
        for level = Adapter.MaxLevel(), 1, -1 do sub:CreateRadio(tostring(level), isSelected, select, level) end
    end
    local classes = menu:CreateButton("Classes")
    classes = classes:CreateAllCheckbox("All classes", function() return core:ClassesState() end, function() core:ToggleAllClasses() end)
    for _, class in ipairs(Adapter.Classes()) do
        classes:CreateCheckbox(class.name, function() return not char.hiddenClasses[class.file] end,
            function() core:ToggleClass(class.file) end)
    end
end

function UI:OpenFilters(owner)
    UI.Menu(owner, function(_, root)
        root:CreateTitle("Filters")
        self:AddFilters(root)
    end)
end

local PLACEHOLDERS = "You can use {dungeon} {role} {class} {level} {size}. Leave it empty for the standard message."

function UI:AddHidden(root, inline)
    local core, list = self.core, self.core:HiddenPlayers()
    if #list == 0 then return end
    local sub = inline and root or root:CreateButton(string.format("Hidden players (%d)", #list))
    if sub.SetScrollMode then sub:SetScrollMode(300) end
    sub:CreateButton("Show everyone again", function() core:UnhideAll() end)
    for _, entry in ipairs(list) do
        sub:CreateButton("Show " .. entry.name, function() core:Unhide(entry) end)
    end
end

function UI:OpenRoles(owner)
    local core = self.core
    if not core.members then return end
    UI.Menu(owner, function(_, root)
        root:CreateTitle("Party roles")
        for _, member in ipairs(core.members) do
            local name = member.name
            local sub = root:CreateButton(string.format("%s: %s", name, MENU_LABEL[member.role] or "unknown"))
            local function isSelected(role) return (core.char.roles[name] or "AUTO") == role end
            local function select(role) core:SetRole(name, role ~= "AUTO" and role or nil) end
            sub:CreateRadio(string.format("Automatic (%s)", MENU_LABEL[member.autoRole] or "unknown"), isSelected, select, "AUTO")
            for _, role in ipairs(Logic.ROLES) do sub:CreateRadio(MENU_LABEL[role], isSelected, select, role) end
        end
    end)
end

-- A small window with a command's output, already selected, so it can be copied with Cmd+C or Ctrl+C.
function UI:ShowReport(title, lines)
    if self.combatHidden then self.combatHidden.report = { title, { unpack(lines) } }; return end
    local f = self.report
    if not f then
        f = CreateFrame("Frame", "LFGRadarReport", UIParent, "BackdropTemplate")
        f:SetSize(440, 260)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        Theme.Window(f)
        f:SetBackdropColor(C.frame[1], C.frame[2], C.frame[3], 1) -- solid: nothing shows through
        f:SetToplevel(true)
        f.title = Theme.Font(f, "GameFontNormal", C.gold or C.white, "LEFT")
        f.title:SetPoint("TOPLEFT", 12, -10)
        f.hint = Theme.Font(f, "GameFontHighlightSmall", C.muted, "LEFT")
        f.hint:SetPoint("BOTTOMLEFT", 12, 9)
        f.hint:SetText("Selected: press " .. (IsMacClient and IsMacClient() and "Cmd+C" or "Ctrl+C") .. " to copy, Esc to close")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -30)
        scroll:SetPoint("BOTTOMRIGHT", -30, 28)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontNormal)
        box:SetWidth(390)
        box:SetHeight(200)
        box:SetScript("OnEscapePressed", function() f:Hide() end)
        box:SetScript("OnCursorChanged", function(_, x, y, w, h)
            if ScrollingEdit_OnCursorChanged then ScrollingEdit_OnCursorChanged(box, x, y, w, h) end
        end)
        if ScrollingEdit_OnUpdate then box:SetScript("OnUpdate", function(_, elapsed) ScrollingEdit_OnUpdate(box, elapsed, scroll) end) end
        if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LFGRadarReport") end -- Esc closes it
        box:SetScript("OnTextChanged", function(_, byUser) if byUser then box:SetText(f.text); box:HighlightText() end end) -- read only
        scroll:SetScrollChild(box)
        f.box = box
        self.report = f
        self:TellConsolePort(f)
        self:ApplyScale()
    end
    f.title:SetText("LFG Radar: " .. title)
    f.lines = { unpack(lines) }
    self:FillReport()
    -- Beside the settings window when that is open, never through it.
    local settings = self.settingsWindow
    if settings and settings:IsShown() then
        -- Compare in screen pixels: the two windows can have different scales.
        local s, r = settings:GetEffectiveScale(), f:GetEffectiveScale()
        local screen = (UIParent:GetRight() or 0) * UIParent:GetEffectiveScale()
        local need = (f:GetWidth() + 6) * r
        f:ClearAllPoints()
        if screen - (settings:GetRight() or 0) * s >= need then
            f:SetPoint("TOPLEFT", settings, "TOPRIGHT", 6, 0)
        elseif (settings:GetLeft() or 0) * s >= need then
            f:SetPoint("TOPRIGHT", settings, "TOPLEFT", -6, 0)
        else -- no room beside it: in front, solid
            f:SetPoint("CENTER")
        end
    end
    f:Show()
    f:Raise()
    f.box:SetFocus()
    f.box:HighlightText()
end

function UI:FillReport()
    local f = self.report
    f.text = table.concat(f.lines, "\n")
    f.box:SetText(f.text)
    if f.box:HasFocus() then f.box:HighlightText() end
end

-- Adds a line to the report window while it is open, such as a ping answer that came later.
function UI:AddReportLine(line)
    local waiting = self.combatHidden and self.combatHidden.report
    if waiting then waiting[2][#waiting[2] + 1] = line; return end -- shown with the report after combat
    local f = self.report
    if not f or not f:IsShown() then return end
    f.lines[#f.lines + 1] = line
    self:FillReport()
end

UI.REALM_HELP = "Shares your character name, level, class, shard, dungeons, roles and group size with LFG Radar users on "
    .. "your realm and with OpenGroup users, in hidden addon messages, and shows theirs. It also passes along the groups and "
    .. "players your LFG tool shows (their name, dungeons, group size and open roles), including players who don't use "
    .. "LFG Radar, to users on other shards, and says a hidden hello to players you pass or mouse over so other users "
    .. "find you. Turn this off to stop all of it. When one of them has gone offline, "
    .. "the game would say \"No player named...\"; LFG Radar hides that line, only for names it just messaged."

-- " 48" after a name, grey for our own shard and amber for another; nothing when the shard is not known.
function UI:ShardTag(shard)
    if not shard then return "" end
    local other = shard ~= self.core:Shard()
    return string.format(" |cff%s%d|r", other and "e0a040" or "8c8c8c", shard) -- the number alone; the tooltip says "Shard"
end

-- A group's members (role, class in its colour, level) and the roles still open; only what is known.
local ROLE_WORD = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }
function UI:AddComposition(g)
    for _, m in ipairs(g.roster or {}) do
        local r, gr, b = Adapter.ClassColor(m.classFile)
        GameTooltip:AddDoubleLine(string.format("%s  %s", ROLE_WORD[m.role] or "No role", m.className or "?"),
            (m.level and tostring(m.level) or "") .. (m.name and "  " .. Adapter.Short(m.name) or ""), r or 1, gr or 1, b or 1, 1, 1, 1)
    end
    local open = {}
    if g.og and g.need then -- an OpenGroup listing says which roles are wanted, not who is in
        for _, role in ipairs(Logic.ROLES) do
            local bit = role == "TANK" and 1 or role == "HEALER" and 2 or 4
            if g.need % (bit * 2) >= bit then open[#open + 1] = ROLE_WORD[role] end
        end
        GameTooltip:AddLine(string.format("%d in the group", g.size or 0), unpack(C.muted, 1, 3))
    elseif g.counts then
        local free, missing, slots = Logic.OpenRoles(g.counts, g.size, g.slots)
        if slots > Logic.PARTY_SIZE then
            if free > 0 then open[1] = free .. " more, any role" end
        else
            for _, role in ipairs(Logic.ROLES) do
                local miss = missing[role]
                if miss then open[#open + 1] = (miss > 1 and miss .. " " or "") .. ROLE_WORD[role] end
            end
        end
    end
    if #open > 0 then GameTooltip:AddLine("Open: " .. table.concat(open, ", "), unpack(C.check, 1, 3)) end
end

-- A small icon for the playstyle picked in the game's LFG window (Enum.LFGEntryGeneralPlaystyle 1-4):
-- Learning, Relaxed, Competitive, Carry Offered as Forever names them (FunRelaxed, FunSerious, Expert in code).
-- It only labels; nobody is hidden by it.
UI.PLAYSTYLE_ICONS = {
    "Interface\\Icons\\INV_Misc_Book_09",
    "Interface\\Icons\\Spell_Nature_Sleep",
    "Interface\\Icons\\Ability_Warrior_BattleShout",
    "Interface\\Icons\\INV_Misc_Head_Dragon_01",
}

UI.OWN_PLAYSTYLE = { "play-learning", "play-relaxed", "play-competitive", "play-carry" } -- our book, campfire, trophy, wings

function UI.PlaystyleIcon(entry)
    local own = entry and Theme.OwnLook() and UI.OWN_PLAYSTYLE[entry.playstyleID or 0]
    if own then return "|TInterface\\AddOns\\LFGRadar\\media\\" .. own .. ".tga:12:12:0:0:64:64:0:64:0:64|t " end
    local path = entry and UI.PLAYSTYLE_ICONS[entry.playstyleID or 0]
    return path and ("|T" .. path .. ":12:12:0:0:64:64:5:59:5:59|t ") or ""
end

-- After a name: a small speech bubble, grey once we whispered them, green once they answered.
function UI:ChatMark(name)
    local state = self.core:ChatState(name)
    if not state then return "" end
    local tint = state == "replied" and "120:220:120" or "150:150:150"
    if Theme.OwnLook() then return " |TInterface\\AddOns\\LFGRadar\\media\\UI-ChatIcon-Chat-Up.tga:12:12:0:0:64:64:0:64:0:64:" .. tint .. "|t" end
    return " |TInterface\\ChatFrame\\UI-ChatIcon-Chat-Up:12:12:0:0:32:32:4:28:4:28:" .. tint .. "|t"
end

-- A row was clicked: our whisper window with the ready-made message in its box, or the game's chat box.
-- Nothing is sent until the user presses Enter.
-- A whisper from a row, with the ready-made message; a choice of dungeon when both sides are listed for several.
function UI:WhisperRow(name, line)
    local text, shared = self.core:WhisperText(line)
    self:Whisper(name, text, shared and #shared > 1 and { line = line, ids = shared } or nil)
end

function UI:Whisper(name, text, choice)
    local core = self.core
    if core.db.whisperWindow == false then return Adapter.StartWhisper(name, text) end
    local key = core.ChatKey(name)
    local chats = core:Chats()
    if not chats[key] then chats[key] = { lines = {}, at = time() } end
    chats[key].target = chats[key].target or name
    self:OpenWhispers(key, text, choice)
end

local WHISPER_COLOR = { 1, .5, 1 }

function UI:CreateWhispers()
    local f = CreateFrame("Frame", "LFGRadarWhispers", UIParent, "BackdropTemplate")
    f:SetSize(520, 290)
    f:SetPoint("CENTER", 0, 120)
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
    f.title:SetText("LFG Radar: Whispers")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LFGRadarWhispers") end

    f.names = {}
    for i = 1, 12 do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(110, 16)
        b:SetPoint("TOPLEFT", 10, -30 - (i - 1) * 17)
        b.bg = Theme.Fill(b, "BACKGROUND", { 0, 0, 0, 0 })
        b.label = Theme.Font(b, "GameFontHighlightSmall", C.white, "LEFT")
        b.label:SetPoint("LEFT", 4, 0)
        b.label:SetPoint("RIGHT", -22, 0)
        b.dot = Theme.Bar(b, "RIGHT", C.gold, 4, 4, -18)
        b:SetScript("OnClick", function() self:OpenWhispers(b.key) end)
        -- Close one conversation: off the list, history kept, back when they whisper or you click them.
        local x = CreateFrame("Button", nil, b)
        x:SetSize(14, 14)
        x:SetPoint("RIGHT", -1, 0)
        x.label = Theme.Font(x, "GameFontNormalSmall", C.muted)
        x.label:SetPoint("CENTER")
        x.label:SetText("x")
        action(x, "Close this conversation", function() self:CloseWhisper(b.key) end)
        b.close = x
        b:Hide() -- shown once a conversation fills it
        f.names[i] = b
    end
    -- Clear all: every conversation and its history, after a second click to make sure.
    local clear = Theme.Chrome(f, 110, 20) -- not the main action: a quiet button
    clear:SetPoint("BOTTOMLEFT", 10, 10)
    clear.label = Theme.Font(clear.content, "GameFontNormalSmall", C.pillText)
    clear.label:SetPoint("CENTER")
    clear.label:SetText("Clear all")
    clear:Paint()
    action(clear, "Clear all conversations and their history (click twice)", function()
        if not clear.armed then
            clear.armed = true
            clear.label:SetText("Click to clear all")
            C_Timer.After(4, function() clear.armed = nil; clear.label:SetText("Clear all") end)
            return
        end
        clear.armed = nil
        clear.label:SetText("Clear all")
        self:ClearWhispers()
    end)
    f.clear = clear
    f.empty = Theme.Font(f, "GameFontDisableSmall", C.muted, "LEFT")
    f.empty:SetPoint("TOPLEFT", 14, -34)
    f.empty:SetWidth(108)
    f.empty:SetWordWrap(true) -- several lines in the narrow column, never cut off
    f.empty:SetMaxLines(4)
    f.empty:SetText("Click a player in LFG Radar to whisper them here.")

    local log = CreateFrame("ScrollingMessageFrame", nil, f)
    log:SetPoint("TOPLEFT", 128, -30)
    log:SetFontObject(ChatFontNormal)
    log:SetJustifyH("LEFT")
    log:SetFading(false)
    log:SetMaxLines(200)
    log:EnableMouseWheel(true)
    log:SetScript("OnMouseWheel", function(_, delta) if delta > 0 then log:ScrollUp() else log:ScrollDown() end end)
    f.log = log
    -- Older and newer, for a controller's cursor without a mouse wheel.
    for i, step in ipairs({ { "TOPRIGHT", -30, "Older", function() log:ScrollUp() end },
        { "TOPRIGHT", -52, "Newer", function() log:ScrollDown() end } }) do
        local b = Theme.Chrome(f, 16, 18)
        b:SetPoint(step[1], -10, step[2])
        b.icon = Theme.Chevron(b.content, 9, C.muted)
        b.icon:SetPoint("CENTER")
        b.icon:SetRotation(i == 1 and math.pi / 2 or -math.pi / 2)
        b:Paint()
        action(b, step[3], step[4])
    end

    -- The message box wraps and grows, so the whole message can be read before it is sent.
    local field = CreateFrame("Frame", nil, f, "BackdropTemplate")
    field:SetPoint("BOTTOMLEFT", 128, 10)
    -- a rounded field, as Apple draws a text box
    Theme.Rounded(field, "BACKGROUND", 0, "round-fill", 6):SetColor(1, 1, 1, .07)
    f.field = field
    local box = CreateFrame("EditBox", nil, field)
    box:SetPoint("TOPLEFT", 6, -4)
    box:SetPoint("TOPRIGHT", -6, -4)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetMaxLetters(255)
    box:SetScript("OnEscapePressed", function() box:ClearFocus() end)
    local function send()
        local text, chat = strtrim(box:GetText() or ""), f.key and self.core:Chats()[f.key]
        if text ~= "" and chat then
            Adapter.SendWhisper(chat.target or f.key, text) -- the user pressed Enter or Send: this is their message
            box:SetText("")
            f.choice = nil
            self:PaintDungeonPick()
        end
    end
    box:SetScript("OnEnterPressed", send)
    -- A whisper is one line: Enter sends (whichever way the game delivers it), and the box grows to fit.
    local measure = field:CreateFontString(nil, "ARTWORK")
    measure:SetFontObject(ChatFontNormal)
    measure:Hide()
    f.fitBox = function()
        local text = box:GetText() or ""
        measure:SetWidth(math.max(40, (field:GetWidth() or 0) - 12))
        measure:SetText(text ~= "" and text or "X")
        local font = box.GetFont and select(2, box:GetFont())
        local line = (font or 13) + 2
        local height = math.min(math.max(measure:GetStringHeight() or line, line), line * 6)
        box:SetHeight(height)
        field:SetHeight(height + 8)
    end
    box:SetScript("OnTextChanged", function(_, byUser)
        local text = box:GetText() or ""
        if text:find("\n", 1, true) then
            box:SetText((text:gsub("\n", "")))
            if byUser then send() end
            return
        end
        f.fitBox()
    end)
    field:SetScript("OnSizeChanged", function() f.fitBox() end)
    field:EnableMouse(true)
    field:SetScript("OnMouseDown", function() box:SetFocus() end)
    -- Send, for a controller: the same as Enter.
    local sendButton = Theme.Chrome(f, 52, 20, true)
    sendButton:SetPoint("BOTTOMRIGHT", -12, 10)
    sendButton.label = Theme.Font(sendButton.content, "GameFontNormalSmall", C.pillText)
    sendButton.label:SetPoint("CENTER")
    sendButton.label:SetText("Send")
    sendButton:Paint()
    action(sendButton, "Send this whisper", send)
    f.send = sendButton
    -- Invite the person in this conversation to your group (only on your click).
    local invite = Theme.Chrome(f, 52, 20)
    invite:SetPoint("RIGHT", sendButton, "LEFT", -6, 0)
    invite.label = Theme.Font(invite.content, "GameFontNormalSmall", C.pillText)
    invite.label:SetPoint("CENTER")
    invite.label:SetText("Invite")
    invite:Paint()
    action(invite, "Invite them to your group", function()
        local chat = f.key and self.core:Chats()[f.key]
        if not chat then return end
        if not Adapter.CanInvite() then
            print("|cffffd100LFG Radar:|r Only your group leader can invite.")
            return
        end
        Adapter.Invite(chat.target or f.key)
    end)
    f.invite = invite
    -- Which dungeon the message names, when both sides are listed for several: one quick pick.
    local pick = Theme.Chrome(f, 200, 18, true)
    pick:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 0) -- placed above the box once it exists
    pick.label = Theme.Font(pick.content, "GameFontNormalSmall", C.pillText)
    pick.label:SetPoint("LEFT", 6, 0)
    pick.label:SetPoint("RIGHT", -6, 0)
    pick:Paint()
    action(pick, "Which dungeon the message names: click for the next one", function() self:ChooseDungeon() end)
    pick:Hide()
    f.pick = pick
    field:SetPoint("BOTTOMRIGHT", invite, "BOTTOMLEFT", -8, 0) -- bottom only: the top grows
    pick:ClearAllPoints()
    pick:SetPoint("BOTTOMRIGHT", field, "TOPRIGHT", 0, 4)
    f.box = box
    log:SetPoint("BOTTOMRIGHT", field, "TOPRIGHT", 42, 28) -- clear of the hint and the dungeon pick
    f.hint = Theme.Font(f, "GameFontDisableSmall", C.muted, "LEFT")
    f.hint:SetPoint("BOTTOMLEFT", field, "TOPLEFT", 2, 3)
    self.whispers = f
    self:TellConsolePort(f)
    self:ApplyScale()
    return f
end

function UI:PaintDungeonPick()
    local f = self.whispers
    if not f then return end
    local choice = f.choice
    f.pick:SetShown(choice ~= nil and f.box:IsShown())
    if choice then
        f.pick.label:SetText("Dungeon: " .. (f.picked and Adapter.ActivityName(f.picked) or "click to pick") .. " \194\187")
    end
end

-- The next shared dungeon, in turn: one button, no menu, so a controller's A works the same.
local function replaceAll(text, old, new)
    local out, from = {}, 1
    while true do
        local s, e = text:find(old, from, true)
        if not s then break end
        out[#out + 1] = text:sub(from, s - 1) .. new
        from = e + 1
    end
    out[#out + 1] = text:sub(from)
    return table.concat(out)
end

function UI:ChooseDungeon()
    local f = self.whispers
    local choice = f and f.choice
    if not choice then return end
    local index = 0
    for i, id in ipairs(choice.ids) do if id == f.picked then index = i end end
    local id = choice.ids[index % #choice.ids + 1]
    local text = self.core:WhisperText(choice.line, id)
    local current = f.box:GetText() or ""
    if current == "" or current == f.generated then
        f.box:SetText(text)
    else -- the user changed the message: change only the dungeon in it
        local old = f.picked and Adapter.ActivityName(f.picked) or "a dungeon"
        f.box:SetText(replaceAll(current, old, Adapter.ActivityName(id) or ""))
    end
    f.generated, f.picked = text, id
    f.fitBox()
    self:PaintDungeonPick()
end

function UI:CloseWhisper(key)
    local chat = key and self.core:Chats()[key]
    if not chat then return end
    chat.closed = true
    local f = self.whispers
    if f and f.key == key then f.box:SetText(""); f.choice = nil end
    self:OpenWhispers(nil, nil, nil, true)
end

-- Forgets every conversation LFG Radar keeps. The game's own chat is not touched.
function UI:ClearWhispers()
    local chats = self.core:Chats()
    for key in pairs(chats) do chats[key] = nil end
    local f = self.whispers
    if f then f.key, f.choice = nil, nil; f.box:SetText("") end
    self:OpenWhispers(nil, nil, nil, true)
end

-- Opens the whisper window, on one conversation (the newest when none is named), with text ready to send.
-- Anything that goes wrong is said in chat, so it can be reported, instead of leaving a half-built window.
local whisperErrorSaid
function UI:OpenWhispers(key, text, choice, quiet)
    if self.combatHidden then self.combatHidden.openWhispers = { key, text, choice }; return end
    local ok, err = pcall(self.FillWhispers, self, key, text, choice, quiet)
    if not ok and not whisperErrorSaid then
        whisperErrorSaid = true
        print("|cffffd100LFG Radar:|r the whisper window hit an error. Please tell the author: " .. tostring(err))
    end
end

function UI:FillWhispers(key, text, choice, quiet)
    local f = self.whispers or self:CreateWhispers()
    local core = self.core
    local chats, list = core:Chats(), {}
    if key and chats[key] then chats[key].closed = nil end -- asked for by name: open again
    for _, k in ipairs(core:TrimChats()) do if not chats[k].closed then list[#list + 1] = k end end
    if f.key and chats[f.key] and chats[f.key].closed then f.key = nil end
    local asked = key
    key = key and chats[key] and key or f.key and chats[f.key] and f.key or list[1]
    if key ~= f.key then f.box:SetText(""); f.choice = nil end -- a draft stays with its own conversation
    if asked ~= key then text = nil end
    if text and text ~= "" then f.choice, f.generated, f.picked = choice, text, nil end
    f.key = key
    for i, b in ipairs(f.names) do
        local k = list[i]
        b.key = k
        b:SetShown(k ~= nil)
        if k then
            b.label:SetText(k)
            b.label:SetTextColor(unpack(k == key and C.gold or C.white))
            Theme.Solid(b.bg, unpack(k == key and { 1, 1, 1, .08 } or { 0, 0, 0, 0 }))
            b.dot:SetShown(chats[k].unread == true and k ~= key)
        end
    end
    f.empty:SetShown(list[1] == nil)
    f.clear:SetShown(next(chats) ~= nil)
    f.log:Clear()
    local chat = key and chats[key]
    if chat then
        chat.unread = nil
        for _, line in ipairs(chat.lines) do
            local who = line[2] == 1 and "You" or key
            f.log:AddMessage(string.format("|cff8c8c8c%s|r %s: %s", date("%H:%M", line[1]), who, line[3]), unpack(WHISPER_COLOR))
        end
        f.log:ScrollToBottom()
        f.hint:SetText(f.choice and "" or "Enter or Send whispers " .. key)
    else
        f.hint:SetText("")
    end
    f.box:SetShown(chat ~= nil)
    f.field:SetShown(chat ~= nil)
    f.send:SetShown(chat ~= nil)
    f.invite:SetShown(chat ~= nil)
    self:PaintDungeonPick()
    f:Show()
    if chat then
        if text and text ~= "" then f.box:SetText(text) end
        f.fitBox()
        if not quiet then f.box:SetFocus() end -- coming back after combat: Enter must not send an old draft
    end
    self:PaintTalk()
end

-- A whisper was recorded: show it if that conversation is open, otherwise mark it unread.
function UI:WhisperArrived(key, mine)
    local f, chat = self.whispers, self.core:Chats()[key]
    if not mine and chat and not (f and f:IsShown() and f.key == key) then chat.unread = true end
    if f and f:IsShown() then
        local typing = f.box:HasFocus() and f.box:GetText() or nil
        self:OpenWhispers(f.key)
        if typing and typing ~= "" then f.box:SetText(typing) end
    end
    self:PaintTalk()
    self.core:QueueRedraw()
end

function UI:PaintTalk()
    if not self.talk then return end
    local unread = false
    for _, chat in pairs(self.core.db.whispers or {}) do if chat.unread then unread = true end end
    self.talk.dot:SetShown(unread)
end

-- What the Shards panel says: our shard, then the shards LFG Radar users were heard on lately.
function UI.ShardLines(core)
    local mine = core:Shard()
    local lines = { mine and "Your shard: " .. mine or "Your shard: not known yet" }
    if not core.db.share then
        lines[#lines + 1] = "Turn on sharing to hear from other users"
        return lines
    end
    local function n(count, one, many) return string.format("%d %s", count, count == 1 and one or many) end
    local c = ns.Peers:UserCounts(mine)
    -- LFG Radar users first: on your shard, on others, and where the shard is not known
    if c.radar == 0 then
        lines[#lines + 1] = "No other LFG Radar users heard in the last 15 minutes"
    else
        local parts = { string.format("%d on your shard", c.radarMine) }
        if c.radarOther > 0 then parts[#parts + 1] = string.format("%d on other shards", c.radarOther) end
        if c.radarUnknown > 0 then parts[#parts + 1] = string.format("%d on a shard not known yet", c.radarUnknown) end
        lines[#lines + 1] = string.format("LFG Radar users heard in the last 15 minutes: %d", c.radar)
        lines[#lines + 1] = table.concat(parts, ", ")
    end
    for _, entry in ipairs(ns.Peers:ShardList()) do
        local who = {}
        if entry.radar > 0 then who[#who + 1] = n(entry.radar, "LFG Radar user", "LFG Radar users") end
        if entry.og > 0 then who[#who + 1] = n(entry.og, "OpenGroup user", "OpenGroup users") end
        lines[#lines + 1] = string.format("Shard %d%s: %s, %s ago", entry.shard, entry.shard == mine and " (yours)" or "",
            table.concat(who, ", "), Logic.Duration(GetTime() - entry.lastAt))
    end
    if c.og > 0 or c.layerCake > 0 then
        lines[#lines + 1] = string.format("Also heard: %s and %s", n(c.og, "OpenGroup user", "OpenGroup users"),
            n(c.layerCake, "LayerCake user", "LayerCake users"))
    end
    lines[#lines + 1] = "Only users who sent something are counted, not you."
    return lines
end

-- Settings: one window that stays open while things change. The gear opens and closes it.
function UI:OpenSettings()
    local hidden = self.combatHidden
    if hidden then -- asked in combat: open or close it after
        local f, at = self.settingsWindow, nil
        for i, w in ipairs(hidden.windows) do if f and w == f then at = i end end
        if at then table.remove(hidden.windows, at) else hidden.windows[#hidden.windows + 1] = self.settingsWindow or self:CreateSettings() end
        return
    end
    local f = self.settingsWindow or self:CreateSettings()
    if f:IsShown() then f:Hide(); return end
    f:Show()
    self:RefreshSettings()
end

local SET_W, COL_W = 560, 262

local function heading(parent, text, x, y)
    local label = Theme.Font(parent, "GameFontNormal", C.gold, "LEFT")
    label:SetPoint("TOPLEFT", x, y)
    label:SetText(text)
    local rule = Theme.Texture(parent, "ARTWORK", C.goldRule)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", x, y - 16)
    rule:SetWidth(COL_W - 12)
    return y - 22
end

function UI:CreateSettings()
    local core, db, char = self.core, self.core.db, self.core.char
    local f = CreateFrame("Frame", "LFGRadarSettings", UIParent, "BackdropTemplate")
    f:SetSize(SET_W, 470)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Theme.Window(f)
    local title = Theme.Font(f, "GameFontNormal", C.gold, "LEFT")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("LFG Radar settings")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LFGRadarSettings") end
    f:Hide()
    self.settingsWindow = f
    self:TellConsolePort(f)
    local controls = {}
    self.controls = controls
    local refreshers = {}
    local function changed() self:RefreshSettings() end

    -- A checkbox: get() says whether it is ticked, set() flips it.
    local function check(x, y, label, get, set, tip, enabled, width)
        local b = CreateFrame("Button", nil, f)
        b:SetSize(width or COL_W - 14, 18)
        b:SetPoint("TOPLEFT", x, y)
        local check = Theme.CheckBox(b, 12)
        check:SetPoint("LEFT", 0, 0)
        b.label = Theme.Font(b, "GameFontHighlightSmall", C.white, "LEFT")
        b.label:SetPoint("LEFT", check.ring, "RIGHT", 6, 0)
        b.label:SetPoint("RIGHT")
        b.label:SetText(label)
        local control = { selected = get }
        control.select = function() if not enabled or enabled() then set(); changed() end end
        b:SetScript("OnClick", control.select)
        if tip then tooltip(b, function() GameTooltip:SetText(label, nil, nil, nil, nil, true); GameTooltip:AddLine(tip, 1, 1, 1, true) end) end
        refreshers[#refreshers + 1] = function()
            local state, usable = get(), not enabled or enabled()
            check:SetState(state == "some" and "some" or state and true or false)
            b.label:SetTextColor(unpack(usable and C.white or C.muted))
        end
        controls[label] = control
        return y - 20
    end

    -- A slider made from plain textures, so it looks like the rest of LFG Radar: drag or click along the track.
    local function slider(x, y, label, low, high, step, get, set, show)
        local w = COL_W - 16
        local name = Theme.Font(f, "GameFontHighlightSmall", C.white, "LEFT")
        name:SetPoint("TOPLEFT", x, y)
        local value = Theme.Font(f, "GameFontHighlightSmall", C.gold, "RIGHT")
        value:SetPoint("TOPLEFT", x, y)
        value:SetWidth(w)
        local track = CreateFrame("Button", nil, f)
        track:SetSize(w, 14)
        track:SetPoint("TOPLEFT", x, y - 15)
        local line = Theme.Texture(track, "ARTWORK", C.border)
        line:SetHeight(3)
        line:SetPoint("LEFT")
        line:SetPoint("RIGHT")
        local thumb = Theme.Texture(track, "OVERLAY", C.gold)
        thumb:SetSize(8, 12)
        local control, dragging = {}, nil
        local function snap(v) return math.max(low, math.min(high, math.floor((v - low) / step + .5) * step + low)) end
        local function place()
            local v = dragging or get()
            value:SetText(show(v))
            thumb:ClearAllPoints()
            thumb:SetPoint("CENTER", track, "LEFT", (v - low) / (high - low) * (w - 8) + 4, 0)
        end
        control.set = function(v)
            v = snap(v)
            if v ~= get() then set(v) end
            place()
        end
        -- While dragging only the thumb moves; the value is applied once, on release.
        local function stop()
            track:SetScript("OnUpdate", nil)
            local v = dragging
            dragging = nil
            if v then control.set(v); changed() end
        end
        local function follow()
            if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then return stop() end
            local cursor = GetCursorPosition() / track:GetEffectiveScale()
            dragging = snap(low + (cursor - (track:GetLeft() or 0) - 4) / (w - 8) * (high - low))
            place()
        end
        track:SetScript("OnMouseDown", function(_, mouse)
            if mouse ~= "LeftButton" then return end
            follow(); track:SetScript("OnUpdate", follow)
        end)
        track:SetScript("OnMouseUp", function(_, mouse) if mouse == "LeftButton" then stop() end end)
        track:SetScript("OnHide", stop)
        track:EnableMouseWheel(true)
        track:SetScript("OnMouseWheel", function(_, delta) control.set(get() + delta * step); changed() end)
        name:SetText(label)
        refreshers[#refreshers + 1] = place
        controls[label] = control
        return y - 34
    end

    local function button(x, y, width, label, fn, tip)
        local b = Theme.Chrome(f, width, 20)
        b:SetPoint("TOPLEFT", x, y)
        b.label = Theme.Font(b.content, "GameFontNormalSmall", C.pillText)
        b.label:SetPoint("CENTER")
        b.label:SetText(label)
        b:Paint()
        local control = setmetatable({ frame = b }, { __call = function() fn(b) end })
        action(b, tip or label, function() fn(b); changed() end)
        controls[label] = control
        return b
    end

    -- Left column
    local x, y = 14, -34
    y = heading(f, "Window", x, y)
    y = check(x, y, "Only show while using LFG", function() return db.autoShow end, function() core:ToggleAutoShow() end)
    y = check(x, y, "Minimalist view", function() return db.mini end, function() self:ToggleMini() end)
    y = check(x, y, "Minimap button", function() return not db.minimap.hide end, function()
        db.minimap.hide = not db.minimap.hide
        self:ApplyMinimap()
    end)
    y = check(x, y, "I key and LFG button open LFG Radar", function() return db.groupFinderKey end, function()
        db.groupFinderKey = not db.groupFinderKey
        core:ApplyGroupFinderKey()
    end, "LFG Radar opens instead of the game's LFG window. Not in combat, and in the game's controller mode only the I key: there the LFG button still opens the game's window. The game's window is also under Browse > More.")
    y = check(x, y, "Hide in combat, back after", function() return db.hideInCombat ~= false end, function()
        db.hideInCombat = db.hideInCombat == false
    end)
    y = check(x, y, "LFG Radar's font and icons", function() return db.ownLook ~= false end, function()
        db.ownLook = db.ownLook == false
        print("|cffffd100LFG Radar:|r Type /reload to " .. (db.ownLook and "use LFG Radar's font and icons." or "go back to the game's font and icons."))
    end)
    y = slider(x, y - 2, "Text size", .8, 1.6, .05, function() return db.scale or 1 end, function(v) self:SetTextSize(v) end,
        function(v) return string.format("%d%%", v * 100 + .5) end)
    y = heading(f, "Search", x, y - 4)
    y = check(x, y, "Search in every language", function() return db.everyLanguage end, function() core:ToggleLanguages() end)
    y = check(x, y, "Show LFG and LFM posts from chat", function() return db.chat end, function() core:ToggleChat() end)
    y = check(x, y, "Join LookingForGroup channel at login", function() return db.joinLFG end, function() core:ToggleJoinLFG() end)
    y = heading(f, "Sharing", x, y - 4)
    y = check(x, y, "Share my listing with LFG Radar users", function() return db.share end, function() ns.Peers:SetOn(not db.share) end)
    y = check(x, y, "Also outside my guild, and with OpenGroup users", function() return db.shareRealm end,
        function() ns.Peers:SetRealm(not db.shareRealm) end, UI.REALM_HELP, function() return db.share end)
    y = check(x, y, "Show listings LayerCake users pass on", function() return db.layerCake ~= false end,
        function() ns.LayerCake:SetOn(db.layerCake == false) end,
        "LayerCake is another addon that passes LFG listings between shards. LFG Radar only reads them; it sends nothing to LayerCake users. They show without a shard number. /radar lc says how many there are.",
        function() return db.share and db.shareRealm end)
    y = heading(f, "Alerts", x, y - 4)
    -- A dropdown beside each sound: it shows the sound set now, and picking one plays it.
    local PICK_W = 112
    local function picker(rowY, title, field, play)
        local b = button(x + COL_W - 14 - PICK_W, rowY + 1, PICK_W, title, function(b)
            UI.Menu(b, function(_, root)
                root:CreateTitle(title:gsub(" choice$", ""))
                for _, s in ipairs(Adapter.Sounds()) do
                    root:CreateRadio(s.name, function(key) return db[field] == key end, function(key)
                        db[field] = key
                        play(key)
                        self:RefreshSettings()
                    end, s.key)
                end
            end)
        end, "Choose the sound; it plays so you can hear it")
        refreshers[#refreshers + 1] = function() b.label:SetText(Adapter.SoundName(db[field]) .. " »") end
        return b
    end
    local rowY = y
    y = check(x, y, "Alert sound", function() return db.sound end, function() db.sound = not db.sound end,
        "A sound when someone new shows up.", nil, COL_W - 22 - PICK_W)
    picker(rowY, "Alert sound choice", "soundKey", Adapter.PlayAlertSound)
    y = check(x, y, "Alert flash", function() return db.flash end, function() db.flash = not db.flash end)
    rowY = y
    y = check(x, y, "Refresh reminder", function() return db.refreshReminder ~= false end,
        function() db.refreshReminder = db.refreshReminder == false end, "A sound and a glow on Refresh, two minutes after the last refresh, while LFG Radar is open or you are listed. Never in combat or in a dungeon.",
        nil, COL_W - 22 - PICK_W)
    picker(rowY, "Reminder sound choice", "reminderKey", Adapter.PlayReminderSound)
    f.leftEnd = y

    -- Right column
    x, y = 14 + COL_W + 10, -34
    y = heading(f, "Filters", x, y)
    local max = Adapter.MaxLevel()
    local function levelText(v) return v == 0 and "Any" or tostring(v) end
    y = slider(x, y, "Lowest level", 0, max, 1, function() return char.minLevel or 0 end,
        function(v) core:SetLevels(v > 0 and v or nil, char.maxLevel) end, levelText)
    y = slider(x, y, "Highest level", 0, max, 1, function() return char.maxLevel or 0 end,
        function(v) core:SetLevels(char.minLevel, v > 0 and v or nil) end, levelText)
    local classes = Adapter.Classes()
    y = check(x, y, "All classes", function() return core:ClassesState() end, function() core:ToggleAllClasses() end)
    for i, class in ipairs(classes) do -- under "All classes", indented
        local cx = x + 16 + ((i - 1) % 3) * 82
        local cy = y - math.floor((i - 1) / 3) * 20
        check(cx, cy, class.name, function() return not char.hiddenClasses[class.file] end, function() core:ToggleClass(class.file) end, nil, nil, 80)
    end
    y = y - math.ceil(#classes / 3) * 20
    button(x, y - 2, 120, "Clear filters", function() core:ClearFilters() end)
    y = heading(f, "Whispers", x, y - 30)
    y = check(x, y, "Whisper in LFG Radar's own window", function() return db.whisperWindow ~= false end,
        function() db.whisperWindow = db.whisperWindow == false end)
    y = check(x, y, "Fill in a message", function() return db.fillWhisper end, function() db.fillWhisper = not db.fillWhisper end)
    for i, kind in ipairs({ { "recruitText", "Message to players...", Logic.RECRUIT_TEXT }, { "joinText", "Message to groups...", Logic.JOIN_TEXT } }) do
        local key, label, standard = unpack(kind)
        button(x + (i - 1) * 124, y - 2, 120, label, function()
            Adapter.AskText(label:gsub("%.%.%.$", "") .. "\n\n" .. PLACEHOLDERS, db[key] or standard, function(text)
                db[key] = text ~= "" and text ~= standard and text or nil
            end)
        end)
    end
    y = heading(f, "Shards", x, y - 30)
    f.shardLines = {}
    for i = 1, 4 do
        local line = Theme.Font(f, "GameFontHighlightSmall", C.white, "LEFT")
        line:SetPoint("TOPLEFT", x, y - (i - 1) * 14)
        line:SetWidth(COL_W - 14)
        f.shardLines[i] = line
    end
    -- More shards than fit: the last line opens the whole list.
    local more = CreateFrame("Button", nil, f)
    more:SetAllPoints(f.shardLines[#f.shardLines])
    more:SetScript("OnClick", function(b)
        UI.Menu(b, function(_, root)
            root:CreateTitle("Shards")
            for _, line in ipairs(UI.ShardLines(core)) do root:CreateTitle(line) end
            if root.SetScrollMode then root:SetScrollMode(300) end
        end)
    end)
    refreshers[#refreshers + 1] = function()
        local lines = UI.ShardLines(core)
        local over = #lines > #f.shardLines
        for i, line in ipairs(f.shardLines) do
            local text = lines[i]
            if i == #f.shardLines and over then text = string.format("|cffe0a040and %d more lines: click to see all|r", #lines - i + 1) end
            line:SetText(text or "")
        end
        more:SetShown(over)
    end
    y = y - 4 * 14 - 4
    -- Tests, for checking shards and the OpenGroup link: tucked away until asked for.
    local testing = CreateFrame("Button", nil, f)
    testing:SetSize(120, 16)
    testing:SetPoint("TOPLEFT", x, y + 2)
    testing.label = Theme.Font(testing, "GameFontHighlightSmall", C.muted, "LEFT")
    testing.label:SetPoint("LEFT")
    local tests = {
        button(x, y - 18, 120, "Check my shard", function() SlashCmdList.LFGRADAR("shard") end, "Opens a window you can copy from"),
        button(x + 124, y - 18, 120, "Test OpenGroup link", function() SlashCmdList.LFGRADAR("og") end, "Opens a window you can copy from"),
    }
    local function paintTesting()
        testing.label:SetText((f.testingOpen and "\226\150\190 " or "\194\187 ") .. "Testing")
        for _, b in ipairs(tests) do b:SetShown(f.testingOpen == true) end
    end
    action(testing, "Tests for shards and the OpenGroup link", function() f.testingOpen = not f.testingOpen; paintTesting() end)
    controls.Testing = setmetatable({ frame = testing }, { __call = function() f.testingOpen = not f.testingOpen; paintTesting() end })
    paintTesting()
    y = y - 18

    -- Bottom row, under the longer column
    local bottom = math.min(y - 30, f.leftEnd or y) - 8
    f:SetHeight(-bottom + 32)
    local hidden = button(14, bottom, 160, "Hidden players", function(b)
        if #core:HiddenPlayers() == 0 then return end
        UI.Menu(b, function(_, root)
            root:CreateTitle("Hidden players")
            self:AddHidden(root, true)
        end)
    end, "Show players you hid again")
    refreshers[#refreshers + 1] = function()
        local n = #core:HiddenPlayers()
        hidden.label:SetText(n > 0 and string.format("Hidden players (%d)", n) or "No hidden players")
        hidden.inactive = n == 0
        hidden:Paint()
    end
    button(SET_W - 14 - 120 - 124, bottom, 120, "Reset window", function() self:ResetPosition() end)
    button(SET_W - 14 - 120, bottom, 120, "Hide LFG Radar", function() f:Hide(); core:SetVisible(false); core:TellHowToReopen() end, "Type /radar to show it again")

    f.refreshers = refreshers
    self:ApplyScale()
    return f
end

function UI:RefreshSettings()
    local f = self.settingsWindow
    if not f or not f:IsShown() then return end
    for _, refresh in ipairs(f.refreshers) do refresh() end
end
