-- Offline behavior tests against a mock client. Usage: luajit tests/run.lua
local client = dofile("tests/client.lua")
local frame, fire, flush, advance = client.frame, client.fire, client.flush, client.advance
local post, search, party = client.post, client.search, client.party
local say, radio = client.say, client.radio
local W
local function iconKey(t) return t.atlas or (t.texture and t.texture:match("([^\\]+)%.tga$")) or t.texture end
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x(.-)|r", "%1")) end
local function Peers_heard() return W.ns.Peers.heard end
local function ns_LayerCake() return W.ns.LayerCake end
local function boot(saved, options)
    local core, ui, world, ns = client.boot(saved, options)
    W = world
    -- every dropdown is LFG Radar's own list; tests read its choices as a table, by label
    ui.onMenu = function(owner, populate) local root = client.menu(); populate(owner, root); W.menu = root end
    -- Most tests follow a click into the game's chat box; the whisper window has its own test.
    if not (options and options.whisperWindow) and core.db.whisperWindow == nil then core.db.whisperWindow = false end
    if not (options and options.sweep) and core.db.sweep == nil then core.db.sweep = false end
    return core, ui, world, ns
end

local function text(ui) local t = {}
    for _, l in ipairs(ui.lines) do t[#t + 1] = l.text or l.player and ("  " .. l.player.name) or l.post and ("  " .. l.post.kind .. " " .. l.post.name) or ("  <%d/%d>"):format(l.group.size, l.group.slots) end
    return table.concat(t, "|") end
local function eq(a, b) if a ~= b then error(("expected %s\n     got %s"):format(tostring(b), tostring(a)), 2) end end
local ME, D2, D3 = { "Me", "DAMAGER" }, { "B", "DAMAGER" }, { "C", "DAMAGER" }

local tests = {
{ "example from the spec: three DPS in party", function()
    local core, ui = boot(); party(ME, D2, D3)
    post{ name = "Thunderblade", t = true, level = 60 }; post{ name = "HolyLight", h = true, level = 60 }
    post{ name = "Wildroot", h = true }; post{ name = "Dee", d = true }; post{ name = "Eff", d = true }
    search(core)
    eq(text(ui), "- TANK (1)|  Thunderblade|- HEALER (2)|  HolyLight|  Wildroot|+ DPS (2)  filled")
end },
{ "filled role expands again when a member leaves; manual toggle is dropped", function()
    local core = boot(); party(ME, D2, D3); eq(core:IsExpanded("DAMAGER"), false)
    core:ToggleRole("DAMAGER"); eq(core:IsExpanded("DAMAGER"), true); core:ToggleRole("DAMAGER")
    party(ME, D2); eq(core:IsExpanded("DAMAGER"), true)
end },
{ "full party needs nothing even with unknown roles", function()
    local core = boot(); party(ME, D2, { "x", "NONE" }, { "y", "NONE" }, { "z", "NONE" })
    eq(core.unknown, 3); eq(core.needed.TANK, false); eq(core.needed.DAMAGER, false)
end },
{ "unknown role is not guessed; override works and is forgotten on leave", function()
    local core = boot(); party(ME, { "Tanky", "NONE" }); eq(core.unknown, 1); eq(core.needed.TANK, true)
    core:SetRole("Tanky", "TANK"); eq(core.unknown, 0); eq(core.needed.TANK, false)
    party(ME); eq(core.char.roles.Tanky, nil)
end },
{ "own role comes from the LFG tool only when exactly one is ticked", function()
    local core = boot(); W.ownRoles = { tank = true, healer = true, dps = false }; party({ "Me", "NONE" }); eq(core.unknown, 0) -- alone: no warning
    W.ownRoles = { tank = false, healer = true, dps = false }; fire("LFG_LIST_ROLE_UPDATE"); eq(core.needed.HEALER, false)
end },
{ "own listing, delisted and other dungeons are left out; groups are listed apart", function()
    local core, ui = boot(); core:Browse(2, 1)
    post{ name = "Group", t = true, n = 3 }; post{ name = "Me", t = true, me = true }
    post{ name = "Gone", t = true, gone = true }; post{ name = "Strat", t = true, acts = { 2 } }; post{ name = "Ok", t = true, acts = { 2, 1 } }
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    eq(text(ui), "- TANK (1)|  Ok|- HEALER (0)|- DPS (0)|- GROUPS (1)|  <3/5>")
end },
{ "multi-role player is under each role; same name twice is listed once", function()
    local core, ui = boot(); post{ name = "Flex", t = true, h = true }; post{ name = "Flex", t = true, h = true }; search(core)
    eq(text(ui), "- TANK (1)|  Flex|- HEALER (1)|  Flex|- DPS (0)")
end },
{ "one alert per new match, none for repeats or flicker, again after a long absence", function()
    local core = boot(); core.db.refreshReminder = false; local id = post{ name = "T", t = true }; search(core); eq(W.sounds, 1); eq(W.flashes, 1)
    search(core); eq(W.sounds, 1)
    post{ name = "H", h = true }; search(core); eq(W.sounds, 2)
    local t = W.results[id]; W.results[id] = nil; search(core); W.results[id] = t; search(core); eq(W.sounds, 2)
    W.results[id] = nil; search(core); advance(700); search(core); W.results[id] = t; search(core); eq(W.sounds, 3)
end },
{ "no alert for a filled role; alert settings respected", function()
    local core = boot(); party(ME, D2, D3); post{ name = "D", d = true }; search(core); eq(W.sounds, 0)
    core.db.sound, core.db.flash = false, false; post{ name = "T", t = true }; search(core); eq(W.sounds + W.flashes, 0)
end },
{ "never / empty / stale / failed / paused are all distinguishable", function()
    local core, ui = boot(); local seen = {}
    local function note() local s = ui.StatusText(core); assert(not seen[s], "repeated: " .. s); seen[s] = true end
    note(); eq(text(ui), "- TANK (?)|- HEALER (?)|- DPS (?)")
    search(core); note(); eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)")
    advance(121); note()
    core:Refresh(); flush(); note(); fire("LFG_LIST_SEARCH_FAILED"); note()
    W.locked = true; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); note()
end },
{ "search with no answer times out and can be retried", function()
    local core = boot(); core:Refresh(); core:Refresh(); eq(#W.searches, 1)
    advance(16); eq(core.status, "failed"); core:Refresh(); eq(#W.searches, 2)
end },
{ "blocked search is reported as failed", function()
    local core = boot(); core:Refresh(); fire("ADDON_ACTION_BLOCKED", "LFGRadar", "Search()"); eq(core.status, "failed")
end },
{ "no search is ever made without a user action", function()
    local core = boot(); search(core); local n = #W.searches
    party(ME, D2); advance(5000); fire("LFG_LIST_AVAILABILITY_UPDATE"); fire("PLAYER_ENTERING_WORLD"); advance(5000); eq(#W.searches, n)
end },
{ "native search that covers us is used; an unrelated one only marks data old", function()
    local core = boot(); core:Browse(2, 1); post{ name = "T", t = true }; fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    C_LFGList.Search(2, 0, 0, nil, false, nil, { 2 }); W.results = {}; fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush()
    eq(#core.groups.TANK, 1); eq(core.stale, true)
    post{ name = "N", t = true }; C_LFGList.Search(2, 0, 0, nil, false, nil, { 1, 2 }); fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    eq(core.groups.TANK[1].name, "N"); eq(core.stale, false)
end },
{ "delisted player disappears without a new search", function()
    local core = boot(); local id = post{ name = "T", t = true }; search(core); W.results[id].gone = true
    fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush(); eq(#core.groups.TANK, 0)
end },
{ "inside a dungeon: list and party are kept, no search, no whisper", function()
    local core, ui = boot(); party(ME, D2, D3); post{ name = "T", t = true }; search(core); local n = #W.searches
    W.locked = true; fire("ADDON_RESTRICTION_STATE_CHANGED"); fire("GROUP_ROSTER_UPDATE"); flush()
    core:Refresh(); eq(#W.searches, n); eq(#core.groups.TANK, 1); eq(core.counts.DAMAGER, 3)
    local row = ui.rows[2]; row.scripts.OnClick(row); eq(#W.tells, 0)
    W.locked = false; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); row.scripts.OnClick(row); eq(W.tells[1], "T")
end },
{ "window, activity and alert choices survive a reload", function()
    local core, ui = boot(); core:Browse(2, 2); core:StopBrowsing(); core.db.sound = false
    ui.frame.left, ui.frame.top, ui.frame.w, ui.frame.h = 42, 420, 300, 333; ui:StopAndSave()
    local core2, ui2 = boot({ db = LFGRadarDB, char = LFGRadarCharDB })
    eq(core2.char.activityID, 2); eq(core2.db.sound, false); eq(ui2.frame.h, 333); eq(ui2.frame.point[4], 42)
end },
{ "window shows only while listed or while the LFG window is open", function()
    local core, ui = boot(); local f = ui.frame
    eq(f.shown, true); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(f.shown, false)
    LFGParentFrame = frame(); fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle"); eq(f.shown, true)
    LFGParentFrame.shown = false; LFGParentFrame.hooks.OnHide(); eq(f.shown, false)
    LFGParentFrame.shown = true; LFGParentFrame.hooks.OnShow(); eq(f.shown, true)
    W.listed = true; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); LFGParentFrame.shown = false; LFGParentFrame.hooks.OnHide(); eq(f.shown, true)
end },
{ "manual hide or show lasts until LFG use changes; automatic showing can be turned off", function()
    local core, ui = boot(); local f = ui.frame
    LFGRadar_Toggle(); eq(f.shown, false); party(ME, D2); eq(f.shown, false)
    W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); W.listed = true; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(f.shown, true)
    W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); LFGRadar_Refresh(); eq(f.shown, true); eq(#W.searches, 1)
    core:ToggleAutoShow(); eq(f.shown, true); LFGRadar_Toggle(); eq(f.shown, false); eq(core.db.shown, false)
end },
{ "long lists scroll and small windows do not error", function()
    local core, ui = boot(); for i = 1, 40 do post{ name = "P" .. i, t = true } end; search(core)
    for _ = 1, 100 do ui.frame.scripts.OnMouseWheel(ui.frame, -1) end
    eq(ui.offset > 0, true); local last; for _, r in ipairs(ui.rows) do if r.shown then last = r end end
    eq(last.line.role, "DAMAGER"); ui.frame.h = 10; ui:Layout()
end },
{ "mini toggles from the title, settings and slash, and persists across reload", function()
    local core, ui = boot()
    eq(core.db.mini, false)
    ui.miniToggle:Trigger("OnClick", "LeftButton")
    eq(core.db.mini, true); eq(ui.miniFrame.shown, true); eq(ui.frame.shown, false)
    eq(ui.miniFrame:GetLeft(), UIParent:GetWidth() - ui.miniFrame:GetWidth())
    eq(ui.miniFrame:GetTop(), ui.frame:GetTop())

    local core2, ui2 = boot({ db = LFGRadarDB, char = LFGRadarCharDB })
    eq(core2.db.mini, true); eq(ui2.miniFrame.shown, true); eq(ui2.frame.shown, false)
    ui2.miniRows.TANK:Trigger("OnClick", "RightButton")
    local setting = ui2.controls["Minimalist view"] -- right-click on the strip opened the settings
    eq(setting.selected(), true); setting.select()
    eq(core2.db.mini, false); eq(ui2.frame.shown, true)
    SlashCmdList.LFGRADAR("  MiNi ")
    eq(core2.db.mini, true); eq(ui2.miniFrame.shown, true)
    ui2.miniRows.HEALER:Trigger("OnClick", "LeftButton")
    eq(core2.db.mini, false); eq(ui2.frame.shown, true)
end },
{ "full position, size and minimized state survive moving the mini strip", function()
    local core, ui = boot()
    ui.frame.left, ui.frame.top, ui.frame.w, ui.frame.h = 80, 510, 310, 380
    ui:StopAndSave()
    ui.minimize:Trigger("OnClick", "LeftButton")
    ui:ToggleMini()
    local row, mini = ui.miniRows.TANK, ui.miniFrame
    row:Trigger("OnDragStart")
    mini.left, mini.top = 75, 415
    row:Trigger("OnDragStop")
    eq(core.db.miniLeft, 75); eq(core.db.miniTop, 415)
    eq(core.db.left, 80); eq(core.db.top, 510)
    eq(core.db.width, 310); eq(core.db.height, 380); eq(core.db.minimized, true)
    ui.miniExpand:Trigger("OnClick", "LeftButton")
    eq(ui.frame:GetLeft(), 80); eq(ui.frame:GetTop(), 510)
    eq(ui.frame:GetWidth(), 310); eq(ui.frame:GetHeight(), 30)
    ui.minimize:Trigger("OnClick", "LeftButton")
    eq(ui.frame:GetHeight(), 380)
    ui:ToggleMini()
    local _, reloaded = boot({ db = LFGRadarDB, char = LFGRadarCharDB })
    eq(reloaded.miniFrame:GetLeft(), 75); eq(reloaded.miniFrame:GetTop(), 415)
end },
{ "mini snaps flush at both edges in UIParent units and stays put outside the snap range", function()
    local core, ui = boot()
    local mini = ui.miniFrame
    UIParent:SetScale(.8); mini:SetScale(1.25)
    ui:ToggleMini()
    local right = UIParent:GetWidth() - mini:GetWidth() * 1.25
    eq(core.db.miniLeft, right)
    local function drop(left, expected)
        mini:Trigger("OnMouseDown", "LeftButton")
        mini:Trigger("OnDragStart")
        mini.left, mini.top = left / 1.25, 400 / 1.25
        mini:Trigger("OnDragStop")
        eq(core.db.miniLeft, expected); eq(core.db.miniTop, 400)
        assert(math.abs(mini:GetLeft() * 1.25 - expected) < .001)
    end
    drop(16, 0); drop(right - 12, right); drop(17, 17)
end },
{ "mini obeys LFG visibility and manual overrides, and flashes for a new match", function()
    local core, ui = boot()
    W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    core.db.groupFinderKey = false -- with the game's window in use, not taken over
    SlashCmdList.LFGRADAR("mini")
    eq(ui.miniFrame.shown, false); eq(ui.frame.shown, false)
    LFGParentFrame = frame()
    fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
    eq(ui.miniFrame.shown, true); eq(ui.frame.shown, false)
    LFGRadar_Toggle()
    eq(ui.miniFrame.shown, false)
    LFGParentFrame:Hide(); LFGParentFrame:Show()
    eq(ui.miniFrame.shown, true)
    post{ name = "Tank", t = true }; search(core)
    eq(ui.miniFlash:IsPlaying(), true); eq(ui.flash:IsPlaying(), false)
    LFGParentFrame:Hide()
    eq(ui.miniFrame.shown, false); eq(ui.frame.shown, false)
end },
{ "strip refresh searches once per real click and dragging any control suppresses its click", function()
    local core, ui = boot()
    ui:ToggleMini()
    for _, control in ipairs({ui.miniFrame, ui.miniRefresh, ui.miniExpand, ui.miniRows.TANK}) do
        control:Trigger("OnMouseDown", "LeftButton")
        control:Trigger("OnDragStart")
        eq(ui.miniFrame.moving, true)
        control:Trigger("OnMouseUp", "LeftButton")
        control:Trigger("OnDragStop")
        eq(ui.miniFrame.moving, false)
        control:Trigger("OnClick", "LeftButton")
        eq(core.db.mini, true); eq(#W.searches, 0)
    end
    local refresh = ui.miniRefresh
    refresh:Trigger("OnMouseDown", "LeftButton")
    refresh:Trigger("OnMouseUp", "LeftButton")
    eq(#W.searches, 0)
    refresh:Trigger("OnClick", "LeftButton")
    eq(#W.searches, 1)
    flush()
    eq(refresh.inactive, true); eq(refresh.spin:IsPlaying(), true)
    refresh:Trigger("OnMouseDown", "LeftButton"); refresh:Trigger("OnDragStart")
    eq(ui.miniFrame.moving, true); refresh:Trigger("OnDragStop")
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    eq(refresh.spin:IsPlaying(), false)
end },
{ "mini tooltips show status, class colors and a capped list for a filled role", function()
    local core, ui = boot()
    ui:ToggleMini()
    eq(ui.miniRows.TANK.count.text_, "?")
    ui.miniRefresh:Trigger("OnEnter")
    eq(GameTooltip.lines_[1][1], ui.StatusText(core))
    party(ME, D2, D3)
    RAID_CLASS_COLORS.DRUID = { r = .9, g = .5, b = .1 }
    for i = 1, 12 do post{ name = "Player" .. i, d = true } end
    search(core)
    local dps = ui.miniRows.DAMAGER
    eq(dps.count.text_, 12); eq(dps.accent.shown, false); eq(dps.check.shown, true)
    dps:Trigger("OnEnter")
    eq(GameTooltip.text_, "DPS"); eq(GameTooltip.lines_[1][1], "Filled")
    eq(GameTooltip.lines_[2][2], .9); eq(#GameTooltip.lines_, 12)
    eq(GameTooltip.lines_[12][1], "and 2 more")
end },
{ "reset clears the mini mode and its independent saved position", function()
    local core, ui = boot()
    ui.frame.left, ui.frame.top = 50, 500
    ui:StopAndSave()
    ui:ToggleMini()
    ui.miniFrame:Trigger("OnDragStart")
    SlashCmdList.LFGRADAR("reset")
    eq(core.db.mini, false); eq(core.db.miniLeft, nil); eq(core.db.miniTop, nil)
    eq(ui.miniFrame.shown, false); eq(ui.miniFrame.moving, false); eq(ui.frame.shown, true)
    eq(core.db.left, nil); eq(core.db.top, nil); eq(core.db.width, nil); eq(core.db.height, nil)
    eq(ui.frame:GetWidth(), 240); eq(ui.frame:GetHeight(), 230)
end },
{ "a pooled row swaps its header and player regions when scrolling", function()
    local core, ui = boot()
    for i = 1, 12 do post{ name = "Tank" .. i, t = true } end
    search(core)
    local row = ui.rows[1]
    eq(row.header.shown, true); eq(row.player.shown, false)
    ui.frame:Trigger("OnMouseWheel", -1)
    eq(ui.rows[1], row); eq(row.header.shown, false); eq(row.player.shown, true)
    ui.frame:Trigger("OnMouseWheel", 1)
    eq(ui.rows[1], row); eq(row.header.shown, true); eq(row.player.shown, false)
end },
{ "/radar look picks a calm button look: text never dark on bright gold", function()
    local core, ui = boot(); local old = print; print = function() end
    for _, name in ipairs({ "tinted", "edged", "deep" }) do
        SlashCmdList.LFGRADAR("look " .. name); eq(core.db.buttonLook, name)
        local L = W.ns.Theme.Look(); local text, fill = L.normal[2], L.normal[1]
        -- a filled (opaque) button has light text; a see-through one has gold text on the dark window
        eq((text[1] + text[2] + text[3]) / 3 > .6, true)
        if fill[4] >= 1 then eq((fill[1] + fill[2] + fill[3]) / 3 < .4, true) end
    end
    SlashCmdList.LFGRADAR("look nonsense"); eq(core.db.buttonLook, "deep")
    print = old
end },
{ "buttons repaint as one capsule, faded while busy", function()
    local core, ui = boot()
    local C = W.ns.Theme.Color
    local function solid(texture, color)
        eq(texture.gradient, nil)
        for i = 1, 4 do eq(texture.vertexColor[i], 1); eq(texture.color[i], color[i]) end
    end
    -- buttons are capsules: one colour across their three pieces, changing with the state
    local function fill(button) return button.shape.pieces[1].vertexColor end
    local ready = fill(ui.refresh)[4]
    core:Refresh(); flush()
    for _, piece in ipairs(ui.refresh.shape.pieces) do eq(piece.vertexColor[4], fill(ui.refresh)[4]) end
    eq(ui.refresh.inactive, true); eq(ui.refresh.edge.pieces[1].shown == false or fill(ui.refresh)[4] < ready, true) -- busy: quieter
    local zebra = ui.rows[3]
    assert(zebra.bg.gradient)
    post{ name = "First", t = true }; post{ name = "Second", t = true }
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    solid(zebra.bg, C.zebra)

    local row = ui.rows[2]
    row:Trigger("OnEnter")
    assert(row.hover.gradient)
    row:Trigger("OnMouseDown", "LeftButton")
    solid(row.hover, C.rowPress)
    row:Trigger("OnMouseUp", "LeftButton")
    assert(row.hover.gradient)
    W.locked = true; core:Redraw()
    solid(row.hover, { 1, 1, 1, .04 })
    W.locked = false; core:Redraw()
    assert(row.hover.gradient)
    local header = ui.rows[1]
    assert(header.bg.gradient)
    row:Trigger("OnLeave"); party(ME, D2, D3, { "Tank", "TANK" }, { "Healer", "HEALER" }); row:Trigger("OnEnter")
    solid(header.bg, C.filled)
    eq(row.line.role, "HEALER")
    solid(row.hover, { 1, 1, 1, .07 })

    party(ME, D2)
    ui:ToggleMini()
    local mini = ui.miniRows.DAMAGER
    assert(mini.bg.gradient)
    core:Refresh(); flush()
    eq(fill(ui.miniRefresh)[4] < 1, true)
    party(ME, D2, D3)
    solid(mini.bg, C.filled)
end },
{ "flash stays hidden when either view hides or switches and never plays out of sight", function()
    local core, ui = boot()
    local function stopped(flash, overlay)
        eq(flash:IsPlaying(), false); eq(overlay:IsShown(), false)
    end
    core:SetVisible(false)
    ui:Flash(); eq(W.flashes, 0)
    stopped(ui.flash, ui.flashOverlay)
    core:SetVisible(true)
    ui:Flash()
    eq(ui.flash:IsPlaying(), true); eq(ui.flashOverlay:IsShown(), true)
    ui:ToggleMini()
    stopped(ui.flash, ui.flashOverlay)
    stopped(ui.miniFlash, ui.miniFlashOverlay)
    ui:Flash()
    eq(ui.miniFlash:IsPlaying(), true); eq(ui.miniFlashOverlay:IsShown(), true)
    UIParent:Hide()
    eq(ui.miniFrame:IsShown(), true); eq(ui.miniFrame:IsVisible(), false)
    stopped(ui.miniFlash, ui.miniFlashOverlay)
    ui:Flash(); eq(W.flashes, 2)
    UIParent:Show()
    stopped(ui.miniFlash, ui.miniFlashOverlay)
    ui:Flash()
    ui:ToggleMini()
    stopped(ui.miniFlash, ui.miniFlashOverlay)
    ui:Flash()
    core:SetVisible(false)
    stopped(ui.flash, ui.flashOverlay)
end },
{ "both views render and accept input before party data exists", function()
    local core, ui = boot({ db = { autoShow = false, shown = true } }, { locked = true })
    eq(core.groups, nil); eq(core.needed, nil); eq(core.members, nil)
    eq(ui.frame:IsShown(), true)
    eq(ui.status.text_, "Paused: hidden by the game in here")
    eq(ui.statusIcon.icon:IsShown(), false)
    eq(ui.statusIcon.pauseLeft:IsShown(), true); eq(ui.statusIcon.pauseRight:IsShown(), true)
    eq(ui.refresh.icon.point[1], "LEFT"); eq(ui.refresh.label:IsShown(), true)
    eq(ui.refresh.enabled, false)
    eq(text(ui), "TANK (?)|HEALER (?)|DPS (?)")
    for i, role in ipairs(W.ns.Logic.ROLES) do
        local row = ui.rows[i]
        eq(row.header.count.text_, "?"); eq(ui.partyCounts[role].text_, "?")
        eq(row.header.filled:IsShown(), false); eq(row.header.check:IsShown(), false)
        row:Trigger("OnEnter"); row:Trigger("OnClick", "LeftButton"); row:Trigger("OnLeave")
    end
    local partyButton = ui.partyCounts.TANK.parent.parent
    partyButton:Trigger("OnEnter"); partyButton:Trigger("OnClick", "LeftButton"); partyButton:Trigger("OnLeave")
    eq(W.menu, nil); eq(next(core.manual), nil)

    ui:ToggleMini()
    eq(ui.miniFrame:IsShown(), true)
    eq(ui.miniStatus.icon:IsShown(), false)
    eq(ui.miniStatus.pauseLeft:IsShown(), true); eq(ui.miniStatus.pauseRight:IsShown(), true)
    for role, row in pairs(ui.miniRows) do
        eq(row.count.text_, "?"); eq(row.accent:IsShown(), false); eq(row.check:IsShown(), false)
        assert(iconKey(row.icon) and row.bg.color)
        row:Trigger("OnEnter"); eq(GameTooltip.lines_[1][1], role == "GROUPS" and "Groups looking for players: 0" or "Party data unavailable")
        row:Trigger("OnLeave")
    end
    ui.miniRefresh:Trigger("OnEnter")
    eq(GameTooltip.lines_[1][1], "Paused: hidden by the game in here")
    ui.miniRefresh:Trigger("OnClick", "LeftButton"); eq(#W.searches, 0)
    ui.miniRows.TANK:Trigger("OnClick", "LeftButton")
    eq(ui.frame:IsShown(), true)

    W.locked = false
    ui:SetShown(true)
    eq(ui.status.text_, "No data yet. Click Refresh")
    eq(iconKey(ui.statusIcon.icon), "ReadyCheck-Waiting")
    eq(ui.statusIcon.pauseLeft:IsShown(), false); eq(ui.statusIcon.pauseRight:IsShown(), false)
    ui:ToggleMini()
    eq(ui.miniStatus.icon.texture, ui.statusIcon.icon.texture)
    eq(ui.miniStatus.pauseLeft:IsShown(), false); eq(ui.miniStatus.pauseRight:IsShown(), false)
    party(ME, D2, D3)
    eq(ui.miniRows.DAMAGER.check:IsShown(), true)
    ui:ToggleMini()
    eq(ui.partyCounts.DAMAGER.text_, "3/3")
end },
{ "the initial frame is laid out before the first queued redraw", function()
    local core, ui = boot(nil, { beforeRedraw = true })
    eq(core.groups, nil)
    eq(ui.status.text_, "No data yet. Click Refresh")
    eq(ui.statusIcon.icon:IsShown(), true)
    eq(ui.statusIcon.pauseLeft:IsShown(), false); eq(ui.statusIcon.pauseRight:IsShown(), false)
    eq(ui.refresh.icon.point[1], "LEFT")
    eq(ui.rows[1].header.count.text_, "?")
    flush()
    eq(text(ui), "- TANK (?)|- HEALER (?)|- DPS (?)")
end },
{ "dragging mini buttons releases their pressed paint without mouse up or leave", function()
    local _, ui = boot()
    ui:ToggleMini()
    for _, button in ipairs({ ui.miniRefresh, ui.miniExpand }) do
        button:Trigger("OnMouseDown", "LeftButton")
        eq(button.pressed, true)
        eq(button.content.points[1][4], 1); eq(button.content.points[1][5], -1)
        button:Trigger("OnDragStart"); button:Trigger("OnDragStop")
        eq(button.pressed, false)
        eq(button.content.points[1][4], 0); eq(button.content.points[1][5], 0)
    end
end },

{ "listed for one dungeon: only players for it are shown, and native searches for more are filtered", function()
    local core, ui = boot(); local enlist = function(...) W.entry = { ... }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush() end
    post{ name = "Brd", h = true, acts = { 1 } }; post{ name = "Strat", h = true, acts = { 2 } }; post{ name = "Both", d = true, acts = { 1, 2 } }
    search(core); eq(#core.groups.HEALER, 2)
    local searches, sounds = #W.searches, W.sounds
    enlist(1); eq(text(ui), "- TANK (0)|- HEALER (1)|  Brd|- DPS (1)|  Both")
    eq(plain(ui.activityText.text_), "Listed: Blackrock Depths"); eq(#W.searches, searches); eq(W.sounds, sounds)
    core:Refresh(); eq(W.searches[#W.searches].ids[1], 1); eq(#W.searches[#W.searches].ids, 1)
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    enlist(2, 1); eq(core.status, "never"); eq(plain(ui.activityText.text_), "Listed: Blackrock Depths +1") -- not covered by the last search
end },
{ "browsing while listed looks elsewhere until Back, which searches the listing again; the listing is kept", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    core:Browse(2, 2); eq(W.searches[#W.searches].ids[1], 2)
    fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(core.browse.activityID, 2); eq(core.listing.ids[1], 1)
    core:StopBrowsing(); eq(core.browse, nil); eq(W.searches[#W.searches].ids[1], 1); eq(core:FollowsListing(), true)
end },
{ "delisting does not alert for players who were already filtered out", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    post{ name = "Strat", h = true, acts = { 2 } }; C_LFGList.Search(2, 0, 0, nil, false, nil, { 1, 2 })
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush(); eq(W.sounds, 0)
    W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush(); eq(#core.groups.HEALER, 1); eq(W.sounds, 0)
end },
{ "time since the last refresh counts up while shown, stops while hidden, and restarts on refresh", function()
    local core, ui = boot(); search(core); eq(ui.status.text_, "Refreshed 0s ago")
    for _ = 1, 65 do advance(1) end; eq(ui.status.text_, "Refreshed 1m 05s ago")
    eq(#W.searches, 1)
    LFGRadar_Toggle(); advance(1); local timers = #W.timers; advance(1); eq(#W.timers, timers)
    LFGRadar_Toggle(); eq(ui.status.text_, "Refreshed 1m 07s ago"); advance(1); eq(ui.status.text_, "Refreshed 1m 08s ago")
    for _ = 1, 60 do advance(1) end; eq(ui.status.text_, "Refreshed 2m 08s ago. Click Refresh")
    search(core); eq(ui.status.text_, "Refreshed 0s ago")
end },
{ "a listing change during a search never shows an uncovered list as empty", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    post{ name = "A", t = true, acts = { 1 } }; search(core)
    C_LFGList.Search(2, 0, 0, nil, false, nil, { 2 }); W.entry = { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush()
    eq(core.status, "never"); W.results = {}; post{ name = "B", t = true, acts = { 2 } }
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); eq(core.status, "ok"); eq(core.groups.TANK[1].name, "B")
    core:Refresh(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush(); eq(core.status, "never")
    core:Refresh(); eq(core.status, "searching"); eq(W.searches[#W.searches].ids[1], 1)
end },
{ "an unreadable listing changes nothing, and is read again on refresh and after a dungeon", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    W.entry = nil; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(core.listing.ids[1], 1)
    W.entry = { 1, 2 }; core:Refresh(); eq(#W.searches[#W.searches].ids, 2)
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    W.locked = true; W.entry = { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#core.listing.ids, 2)
    W.locked = false; fire("ADDON_RESTRICTION_STATE_CHANGED"); eq(#core.listing.ids, 1)
end },
{ "a new match still alerts when the listing changes first, and nobody alerts twice", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    local id = post{ name = "Late", acts = { 1, 2 } }; C_LFGList.Search(2, 0, 0, nil, false, nil, { 1, 2 })
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); eq(W.sounds, 0)
    W.results[id].t = true; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); W.entry = { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush()
    eq(W.sounds, 1); W.results[id].acts = { 1, 2, 3 }; W.entry = { 3 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); search(core); eq(W.sounds, 1)
end },
{ "the count is right again as soon as the whole interface is shown", function()
    local core, ui = boot(); search(core); UIParent:Hide(); advance(1); advance(30); UIParent:Show()
    eq(ui.status.text_, "Refreshed 31s ago"); advance(1); eq(ui.status.text_, "Refreshed 32s ago")
end },
{ "results that arrive in a dungeon do not block the next refresh", function()
    local core = boot(); W.entry = { 1 }; core:Refresh(); W.locked = true; fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    W.locked = false; core:Refresh(); eq(#W.searches, 2)
end },
{ "the strip's refresh tooltip counts while hovered only", function()
    local core, ui = boot(); search(core); ui:ToggleMini(); local r = ui.miniRefresh; r:Trigger("OnEnter")
    eq(GameTooltip.lines_[1][1], "Refreshed 0s ago"); advance(1); advance(1); eq(GameTooltip.lines_[1][1], "Refreshed 2s ago")
    r:Trigger("OnLeave"); advance(1); local n = #W.timers; advance(1); eq(#W.timers, n)
end },
{ "other groups show role icons only, with the leader on mouseover", function()
    local core, ui = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    post{ name = "Lead", n = 3, tanks = 1, dps = 1, class = "Mage" }; post{ name = "Full", n = 4, healers = 1, dps = 3 }
    post{ name = "Else", n = 2, acts = { 2 } }; post{ name = "Mine", n = 2, me = true }
    search(core); eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)|- GROUPS (2)|  <4/5>|  <3/5>"); eq(W.sounds, 0)
    local row = ui.rows[6]; eq(row.group.shown, true); eq(row.player.shown, false); eq(row.header.shown, false)
    local seen = {}; for i, icon in ipairs(row.group.icons) do seen[i] = iconKey(icon) end
    eq(seen[1], "groupfinder-icon-role-large-tank"); eq(seen[2], "groupfinder-icon-role-large-dps")
    assert(seen[3]:find("Waiting"), seen[3]); eq(seen[4], "groupfinder-icon-emptyslot"); eq(seen[5], "groupfinder-icon-emptyslot")
    row:Trigger("OnEnter"); eq(GameTooltip.text_, "Lead"); eq(GameTooltip.lines_[1][1], "Leader, Mage 58")
    row.scripts.OnClick(row); eq(W.tells[1], "Lead")
    ui.rows[4].scripts.OnClick(ui.rows[4]); eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)|+ GROUPS (2)")
end },
{ "a solo player who forms a group moves to the groups, and a delisted group goes away", function()
    local core, ui = boot(); local id = post{ name = "T", t = true }; search(core)
    W.results[id].n = 2; W.results[id].tanks = 1; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush()
    eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)|- GROUPS (1)|  <2/5>")
    W.results[id].gone = true; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush(); eq(#ui.lines, 3)
end },
{ "a raid shows a count per role", function()
    local core, ui = boot(); W.entry = { 4 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    post{ name = "R", n = 17, tanks = 2, healers = 5, dps = 10, acts = { 4 } }; search(core)
    local g = ui.rows[5].group; eq(g.size.text_, "17/40"); eq(g.numbers[2].text_, 5); eq(g.icons[4].shown, false)
end },
{ "the tooltip follows the row under the mouse and only offers a whisper that can start", function()
    local core, ui = boot(); post{ name = "Alpha", n = 3 }; post{ name = "Beta", n = 2 }; search(core)
    local row = ui.rows[5]; row:Trigger("OnEnter"); eq(GameTooltip.text_, "Alpha")
    local function hint() return GameTooltip.lines_[#GameTooltip.lines_][1] == "Click to whisper, right-click for more" end; eq(hint(), true)
    W.results[1].gone = true; fire("LFG_LIST_SEARCH_RESULT_UPDATED", 1); flush(); eq(GameTooltip.text_, "Alpha") -- the row holds still
    row:Trigger("OnLeave"); advance(0); row:Trigger("OnEnter"); eq(GameTooltip.text_, "Beta")
    W.locked = true; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); eq(hint(), false)
    row:Trigger("OnLeave"); W.results[2].gone = true; W.locked = false; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); eq(#ui.lines, 3)
end },
{ "a listing that could not be read at first appears with its next update", function()
    local core, ui = boot(); local id = post{ name = "G", n = 2 }; local counts = C_LFGList.GetSearchResultMemberCounts
    C_LFGList.GetSearchResultMemberCounts = function() end; search(core); eq(#ui.lines, 3)
    C_LFGList.GetSearchResultMemberCounts = counts; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush(); eq(#ui.lines, 5)
end },
{ "chat posts are understood", function()
    local core = boot(); say("X", "LFG BRD"); local names, Chat = core.activityNames, W.ns.Chat
    local function check(text, expected)
        local p = Chat.Parse(text, names); local got = "-"
        if p then
            got = p.kind .. " "
            for _, role in ipairs(W.ns.Logic.ROLES) do if p.roles[role] then got = got .. role:sub(1, 1) end end
            got = got .. " " .. table.concat(p.activityIDs, ",")
        end
        if got ~= expected then error(("%s\n     expected %s\n     got      %s"):format(text, expected, got), 2) end
    end
    check("LFM BRD need tank and healer", "LFM TH 811"); check("LF1M dps Scholo", "LFM D 797")
    check("LF2M RFC tank/heals", "LFM TH 798"); check("LF3DPS strat live", "LFM D 816")
    check("healer LFG strat", "LFG H 816,1603"); check("LFG ZF 60 mage dps", "LFG D 808")
    check("LF tank BRD", "LFM T 811"); check("LF BRD tank here", "LFG T 811"); check("dps lf group ubrs", "LFG D 837")
    check("Tank LFM scholo", "LFM  797"); check("LFM scholo, have tank and healer, need dps", "LFM D 797")
    check("Need healer for Deadmines, last spot", "LFM H 3"); check("looking for more, sm gy", "LFM  805")
    check("LFM DM east", "LFM  813"); check("60 warrior tank LFG DM", "LFG T 813,814,815"); check("LFG DM lvl 22 healer", "LFG H 799"); check("LFM DM 18-24 need tank", "LFM T 799"); check("LFM DM 55+ need heal", "LFM H 813,814,815")
    check("LFG DM lvl58 dps", "LFG D 813,814,815"); check("LFG DM level 35", "LFG  799,813,814,815"); check("LFM DM need tank, start in 15 min", "LFM T 799,813,814,815"); check("LFM DM need healer, starting at 20:00 server time", "LFM H 799,813,814,815"); check("LFM DM need healer 10pm", "LFM H 799,813,814,815"); check("LF2M DM 4/5 need 1 dps 20g", "LFM D 799,813,814,815"); check("55 priest LF DM", "LFG  813,814,815"); check("lvl 18 LFG DM", "LFG  799"); check("LFG DM:N lvl 20", "LFG  815"); check("LFG VC 60", "LFG  799")
    check("LFG DM dps around 12 noon", "LFG D 799,813,814,815"); check("LFG DM lvl 58, 20 min wait", "LFG  813,814,815"); check("LFM DM 20-60 need tank", "LFM T 799,813,814,815")
    check("LFG DM or BRD 54 dps", "LFG D 811,813,814,815"); check("LFG VC or Dire Maul lvl 60", "LFG  799,813,814,815"); check("LFG DM 25", "LFG  799"); check("LFG DM 50", "LFG  813,814,815"); check("LFG DM 26", "LFG  799,813,814,815"); check("LFM DM 60 tank", "LFM T 813,814,815")
    check("LFG DM", "LFG  799,813,814,815"); check("LFG brd dm me", "LFG  811"); check("Healer LFG BRD, DM if interested", "LFG H 811"); check("Healer LFG BRD or DM East", "LFG H 811,813")
    check("LF any dungeon group, healer", "LFM H "); check("LF 2 more dps for ZF!!", "LFM D 808")
    check("LFG Blackrock Depths", "LFG  1"); check("LFG |cffffff00|Hquest:1|h[Stratholme]|h|r", "LFG  2,816,1603")
    check("WTS [Sword] LFG", "-"); check("LF enchanter", "-"); check("anyone need water?", "-"); check("hello all", "-")
    check("LF guild, any healer?", "-"); check("LFG LFG LFG", "LFG  "); check("need a tank please", "-")
    check("LF boost sm", "-"); check("", "-"); check("|||h|H lfm", "LFM  ")
end },
{ "chat posts show for the wanted dungeon only, newest first, one per player", function()
    local core, ui = boot(); core:Browse(2, 1); search(core); core.activityNames = nil
    say("Ann-Home", "LFG Blackrock Depths healer"); advance(1); say("Bob", "LFM Stratholme need tank"); say("Cat", "LFG any")
    say("Dan", "LFM Blackrock Depths need dps"); say("Me", "LFM Blackrock Depths")
    eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)|- CHAT (2)|  LFM Dan|  LFG Ann")
    say("Ann-Home", "LFM Stratholme"); eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)|- CHAT (1)|  LFM Dan")
    core:Browse(2, nil); flush(); eq(#core.posts, 4)
    eq(ui.lines[5].dungeon, true) -- posts for several dungeons are split, each under its dungeon's name
    local row = ui.rows[6]; row:Trigger("OnEnter"); row.scripts.OnClick(row); eq(W.tells[1], ui.lines[6].post.name)
    local label = ui.rows[5]; label.scripts.OnClick(label); eq(#W.tells, 1)
end },
{ "a chat post alerts for a needed role, once, and only while it is new and we are looking", function()
    local core = boot(); core:Browse(2, 1); say("A", "LFG Blackrock Depths healer"); eq(W.sounds, 1)
    say("A", "LFG Blackrock Depths healer"); eq(W.sounds, 1); say("B", "LFM Blackrock Depths need healer"); eq(W.sounds, 1)
    say("C", "LFG Blackrock Depths"); eq(W.sounds, 1); say("D", "tank LFG Stratholme"); advance(100); core:Browse(2, 2); flush(); eq(W.sounds, 1)
    core:SetVisible(false); say("E", "tank LFG Stratholme"); eq(W.sounds, 1); core:SetVisible(true); core:Redraw(); eq(W.sounds, 1)
end },
{ "chat posts age, go away, and can be turned off; someone listed already is not repeated", function()
    local core, ui = boot(); core:Browse(2, 1); say("A", "LFM Blackrock Depths"); advance(200)
    local shown = false; for _, row in ipairs(ui.rows) do if row.shown and row.line.post then eq(row.post.age.text_, "3m 20s"); shown = true end end; eq(shown, true)
    for _ = 1, 20 do advance(30) end; eq(#core.posts, 0); eq(next(core.heardPosts), nil)
    say("T", "tank LFG Blackrock Depths"); eq(#core.posts, 1); post{ name = "T", t = true }; search(core); eq(#core.posts, 0)
    say("Z", "LFM Blackrock Depths"); eq(#core.posts, 1); core:ToggleChat(); flush(); eq(#core.posts, 0); say("Y", "LFM Blackrock Depths"); eq(#core.posts, 0)
end },
{ "a chat post counts up every second, without a refresh, and starts over when the player posts again", function()
    local core, ui = boot(); core.char.activityID = 1; core.wanted = nil; say("A", "LFM Blackrock Depths", "2. Trade - Orgrimmar"); eq(core.refreshedAt, nil)
    local row = ui.rows[5]; eq(row.post.age.text_, "0s"); advance(1); advance(1); eq(row.post.age.text_, "2s"); row:Trigger("OnEnter"); advance(1); eq(GameTooltip.lines_[2][1], "Trade, 3s ago")
    for _ = 1, 62 do advance(1) end; eq(row.post.age.text_, "1m 05s"); row:Trigger("OnLeave"); say("A", "LFM Blackrock Depths", "2. Trade - Orgrimmar"); eq(row.post.age.text_, "0s"); eq(#core.posts, 1)
    core:SetVisible(false); advance(1); local n = #W.timers; advance(1); eq(#W.timers, n)
end },
{ "the LookingForGroup channel is joined once at login, after the game's own, and never when turned off", function()
    local core = boot({ db = { shareRealm = false } }); W.channels = {}; advance(10); eq(#W.joins, 0); W.channels = { "General" }; advance(10); eq(W.joins[1], "LookingForGroup"); advance(10); eq(core.joinedLFG, true)
    W.channels = { "General" }; fire("PLAYER_ENTERING_WORLD"); advance(10); advance(10); eq(#W.joins, 1); eq(#W.timers, 0)
    core:ToggleJoinLFG(); core = boot({ db = LFGRadarDB }); eq(core.db.joinLFG, false); advance(10); advance(10); eq(#W.joins, 0)
    core:ToggleJoinLFG(); advance(10); eq(#W.joins, 1)
end },
{ "joining the channel gives up when refused, uses the local name, and waits outside instances", function()
    boot({ db = { shareRealm = false } }); W.refuse = true; for _ = 1, 20 do advance(10) end; eq(#W.joins, 6); eq(#W.timers, 0)
    boot({ db = { shareRealm = false } }, { locale = "deDE", servers = { "Allgemein", "SucheNachGruppe" } }); advance(10); eq(W.joins[1], "SucheNachGruppe")
    boot({ db = { shareRealm = false } }, { locale = "deDE", servers = { "Allgemein" } }); advance(10); eq(#W.joins, 0)
    boot({ db = { shareRealm = false } }); W.locked = true; for _ = 1, 8 do advance(10) end; eq(#W.joins, 0); W.locked = false; fire("PLAYER_ENTERING_WORLD"); advance(10); eq(#W.joins, 1)
end },
{ "hidden chat inside a dungeon is left alone", function()
    local core = boot(); W.locked = true; fire("CHAT_MSG_CHANNEL", SECRET, SECRET, "", "1. General", "", "", 1, 1, "General", 0, 0, SECRET)
    fire("CHAT_MSG_ADDON", "LFGRadar", SECRET, "GUILD", SECRET)
    flush(); eq(next(core.heardPosts), nil); eq(next(W.ns.Peers.heard), nil)
end },
{ "our listing is shared while listed: at once, on change, now and then, and when it ends", function()
    local core = boot({ db = { shareRealm = false } }); W.ownRoles = { tank = false, healer = false, dps = true }; eq(#W.sent, 0)
    W.entry = { 1, 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 1); eq(W.sent[1].text, "1L;1,2;58;MAGE;D;1;0;0;1"); eq(W.sent[1].kind, "GUILD")
    fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 1); party(ME, { "B", "TANK" }); eq(#W.sent, 1); advance(5); eq(#W.sent, 2)
    eq(W.sent[2].text, "1L;1,2;58;MAGE;D;2;1;0;1"); core:SetRole("B", "HEALER"); advance(30); eq(#W.sent, 2); for _ = 1, 3 do advance(30) end; eq(#W.sent, 3)
    eq(W.sent[3].text, W.sent[2].text); W.follower = true; advance(5); party(ME, { "B", "TANK" }); eq(W.sent[4].text, "1X"); W.follower = false; advance(30); eq(#W.sent, 5)
    W.listed = false; advance(10); fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(W.sent[6].text, "1X"); for _ = 1, 9 do advance(30) end; eq(#W.sent, 6); eq(#W.timers, 0)
end },
{ "nothing is sent when sharing is off, in a dungeon, or without a guild", function()
    local core = boot({ db = { shareRealm = false } }); local Peers = W.ns.Peers; W.entry = { 1 }; W.locked = true; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 0)
    W.locked, W.guild = false, false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 0); W.guild = true; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 1)
    W.locked = true; Peers:SetOn(false); eq(#W.sent, 1); W.locked = false; Peers:SetOn(true); advance(5); eq(#W.sent, 2)
    Peers:SetOn(false); eq(W.sent[3].text, "1X"); for _ = 1, 9 do advance(30) end; eq(#W.sent, 3); radio("P", "1L;1;60;PRIEST;H;1;0;0;0"); eq(next(Peers.heard), nil)
end },
{ "a message the game refuses is tried again, but a goodbye not forever", function()
    local core = boot({ db = { shareRealm = false } }); W.sendResult = 3; W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 1)
    W.sendResult = 0; advance(30); eq(#W.sent, 2); eq(W.sent[2].text, W.sent[1].text); advance(30); eq(#W.sent, 2)
    W.sendResult = 3; W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(30); eq(W.sent[4].text, "1X"); for _ = 1, 12 do advance(30) end
    local n = #W.sent; assert(n < 14); eq(#W.timers, 0)
end },
{ "a listing the game says is gone takes the guild message with it; a later update wins", function()
    local core = boot(); core:Browse(2, 1); local id = post{ name = "P", h = true }; search(core); advance(1); radio("P", "1L;1;60;PRIEST;H;1;0;0;0"); advance(1)
    W.results[id].h, W.results[id].t = false, true; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush(); eq(#core.groups.HEALER, 0); eq(#core.groups.TANK, 1)
    advance(1); radio("P", "1L;1;60;PRIEST;H;1;0;0;0"); eq(#core.groups.HEALER, 1); W.results[id].gone = true; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush(); eq(#core.groups.HEALER, 0)
end },
{ "an outdated guild message does not come back, also after a dungeon", function()
    local core = boot(); core:Browse(2, 1); local id = post{ name = "P", t = true }; search(core); advance(1); radio("P", "1L;1;60;PRIEST;H;1;0;0;0")
    W.locked = true; fire("ADDON_RESTRICTION_STATE_CHANGED"); W.results[id].t, W.results[id].d = false, true; W.locked = false; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush()
    eq(#core.groups.HEALER, 0); eq(#core.groups.DAMAGER, 1); radio("P", "1L;1;60;PRIEST;H;1;0;0;0"); W.results[id].acts = { 2 }; fire("LFG_LIST_SEARCH_RESULT_UPDATED", id); flush()
    eq(#core.groups.HEALER, 0); core:Browse(2, 1); flush(); eq(#core.groups.HEALER, 0)
end },
{ "joining a guild while listed shares the listing", function()
    boot(); W.guild = false; W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 0); W.guild = true; fire("PLAYER_GUILD_UPDATE", "player"); eq(#W.sent, 1)
end },
{ "a recruiter who later looks for a group still alerts after a listing change", function()
    boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); say("P", "LFM Stratholme need healer"); W.entry = { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush(); eq(W.sounds, 0)
    say("P", "healer LFG Stratholme"); eq(W.sounds, 1)
end },
{ "changing our listing does not alert for people we already knew about", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); radio("P", "1L;2;60;PRIEST;H;1;0;0;0"); say("Q", "tank LFG Stratholme"); eq(W.sounds, 0)
    W.entry = { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush(); eq(#core.groups.HEALER, 1); eq(#core.posts, 1); eq(W.sounds, 0)
    radio("R", "1L;2;60;PRIEST;H;1;0;0;0"); eq(W.sounds, 1)
end },
{ "other users appear, change and leave without a refresh, and alert once", function()
    local core, ui = boot(); core:Browse(2, 1); radio("Pia-Home", "1L;1;60;PRIEST;H;1;0;0;0"); eq(W.sounds, 1)
    eq(text(ui), "- TANK (?)|- HEALER (1)|  Pia|- DPS (?)"); radio("Pia-Home", "1L;1;60;PRIEST;H;1;0;0;0"); eq(W.sounds, 1)
    radio("Else", "1L;2;60;PRIEST;H;1;0;0;0"); eq(#core.groups.HEALER, 1)
    radio("Pia-Home", "1L;1;60;PRIEST;H;3;1;1;1"); eq(text(ui), "- TANK (?)|- HEALER (?)|- DPS (?)|- GROUPS (1)|  <3/5>")
    radio("Pia-Home", "1X"); eq(#core.others, 0); radio("Q", "1L;1;60;PRIEST;H;1;0;0;0"); for _ = 1, 9 do advance(30) end; eq(#core.groups.HEALER, 0)
end },
{ "the newer of an LFG result and a message counts, and our own party is left out", function()
    local core = boot(); core:Browse(2, 1); radio("P", "1L;1;60;PRIEST;H;1;0;0;0"); advance(5); post{ name = "P", t = true }; search(core)
    eq(#core.groups.HEALER, 0); eq(#core.groups.TANK, 1); advance(5); radio("P", "1L;1;60;PRIEST;H;1;0;0;0"); eq(#core.groups.HEALER, 1); eq(#core.groups.TANK, 0)
    party(ME, { "P", "HEALER" }); eq(#core.groups.HEALER, 0)
end },
{ "malformed or foreign messages are ignored", function()
    local core = boot(); local Peers = W.ns.Peers
    for _, bad in ipairs({ "", "1L", "1L;;60;MAGE;D;1;0;0;0", "1L;1;0;MAGE;D;1;0;0;0", "1L;1;60;MAGE;D;0;0;0;0", "1L;1;60;MAGE;D;41;0;0;0", "1L;1;60;MAGE;D;2;2;2;2",
        "1L;1;60;|cff;D;1;0;0;0", "1L;999;60;MAGE;D;1;0;0;0", "1L;1;60;FAKE;D;1;0;0;0", "1L;,1;60;MAGE;D;1;0;0;0", "1L;1,;60;MAGE;D;1;0;0;0", "1L;1,,2;60;MAGE;D;1;0;0;0", "1L;,,;60;MAGE;D;1;0;0;0", "2L;1;60;MAGE;D;1;0;0;0", "1L;1;60;MAGE;D;1;0;0;0;x",
        "1L;" .. ("1,"):rep(60) .. ";60;MAGE;D;1;0;0;0" }) do radio("Bad", bad); eq(next(Peers.heard), nil) end
    radio("P", "1L;1;60;MAGE;D;1;0;0;0", "WHISPER"); radio("Me", "1L;1;60;MAGE;D;1;0;0;0"); eq(next(Peers.heard), nil)
    for i = 1, 400 do radio("P" .. i, "1L;1;60;MAGE;D;1;0;0;0") end; local n = 0; for _ in pairs(Peers.heard) do n = n + 1 end; eq(n, 300)
end },
{ "every language is searched unless turned off; turning it searches only from that click", function()
    local core, ui = boot(); search(core); local l = W.searches[1].languages; eq(l.enUS and l.deDE and l.frFR, true)
    ui:OpenSettings(); ui.controls["Search in every language"].select(); eq(#W.searches, 2); eq(W.searches[2].languages, nil)
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); C_LFGList.GetAvailableLanguageSearchFilter = nil
    ui.controls["Search in every language"].select(); eq(#W.searches, 3); eq(W.searches[3].languages, nil)
end },
{ "the zone is shown and marked when it is ours; without one the class is shown", function()
    local core, ui = boot(); post{ name = "Near", t = true, zone = "Orgrimmar", level = 60 }; post{ name = "Lost", t = true, level = 20 }; search(core)
    eq(ui.rows[2].player.class.text_, "Orgrimmar"); eq(ui.rows[3].player.class.text_, "Druid")
    local near = ui.rows[2].player.class.textColor[1]; W.zone = "Durotar"; fire("ZONE_CHANGED_NEW_AREA"); flush()
    eq(near ~= ui.rows[2].player.class.textColor[1], true)
end },
{ "hover shows zone, note, playstyle and new player tag", function()
    local core, ui = boot(); post{ name = "T", t = true, zone = "Orgrimmar", note = "be nice", style = "Relaxed", new = true }
    post{ name = "G", n = 2, dps = 2, zone = "Durotar", note = "need tank" }; search(core)
    local function tip(i) ui:ShowRowTip(ui.rows[i]); local all = {}
        for _, l in ipairs(GameTooltip.lines_) do all[#all + 1] = l[1] end; return table.concat(all, "|") end
    local text = tip(2); for _, part in ipairs({ "Orgrimmar (your zone)", "be nice", "Relaxed", "New player friendly" }) do assert(text:find(part, 1, true), text) end
    local group = tip(#ui.lines); assert(group:find("Durotar", 1, true) and group:find("need tank", 1, true), group)
end },
{ "level and class filters leave out players and LFG posts, never groups, recruiters or unknowns", function()
    local core, ui = boot(); core:Browse(2, 1); post{ name = "Low", t = true, level = 50 }; post{ name = "Mage", t = true, level = 60, classFile = "MAGE" }
    post{ name = "Ok", t = true, level = 60 }; post{ name = "Odd", t = true, level = 0, classFile = "NEW" }; post{ name = "G", n = 2, dps = 2, level = 10, classFile = "MAGE" }
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); say("Poster", "LFG Blackrock Depths dps"); say("Boss", "LFM Blackrock Depths need tank")
    core:SetLevels(55, nil); core:ToggleClass("MAGE")
    eq(text(ui), "Filters on: 3 hidden|- TANK (2)|  Ok|  Odd|- HEALER (0)|- DPS (0)|- GROUPS (1)|  <2/5>|- CHAT (1)|  LFM Boss")
    ui.rows[1].scripts.OnClick(ui.rows[1]); W.menu["Clear filters"](); eq(text(ui):match("^[^|]+"), "- TANK (4)")
end },
{ "changing or clearing a filter never alerts, a new player afterwards does", function()
    local core = boot(); core:SetLevels(55, 60); post{ name = "Low", t = true, level = 50 }; search(core); eq(W.sounds, 0)
    fire("LFG_LIST_SEARCH_FAILED"); core.status = "failed"; core:ClearFilters(); search(core); eq(W.sounds, 0)
    post{ name = "New", t = true }; search(core); eq(W.sounds, 1)
end },
{ "the level range never becomes empty and filters survive a reload", function()
    local core = boot(); core:SetLevels(30, 40); core:SetLevels(50, 40); eq(core.char.maxLevel, 50)
    core:SetLevels(50, 20); eq(core.char.minLevel, 20); core:ToggleClass("MAGE")
    local core2 = boot({ db = LFGRadarDB, char = LFGRadarCharDB }); eq(core2.char.minLevel, 20); eq(core2.char.hiddenClasses.MAGE, true)
    core2:ToggleClass("MAGE"); eq(next(core2.char.hiddenClasses), nil)
end },
{ "a click fills in an offer for a player and a request for a group, and sends nothing", function()
    local core, ui = boot(); W.ownRoles = { tank = false, healer = true, dps = true }; W.party = { { "Me", "NONE" } }; fire("GROUP_ROSTER_UPDATE"); core:Browse(2, 1)
    post{ name = "T", t = true, h = true, acts = { 1, 2 } }; post{ name = "G", n = 2, dps = 2 }; fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush()
    local function click(i) ui.rows[i].scripts.OnClick(ui.rows[i], "LeftButton"); return W.typed[#W.typed] end
    eq(click(2), "Hi! Want to tank for Blackrock Depths? We have 1/5."); eq(click(4), "Hi! Want to heal for Blackrock Depths? We have 1/5.")
    eq(click(#ui.lines), "Hi! Do you have room for Blackrock Depths? I'm a level 58 Mage (can heal or DPS).")
    W.ownRoles = {}; eq(click(#ui.lines), "Hi! Do you have room for Blackrock Depths? I'm a level 58 Mage.")
    core.db.fillWhisper = false; eq(click(2), ""); eq(#W.invites + #W.sent, 0)
end },
{ "a post without role or dungeon still gets a proper message", function()
    local core, ui = boot(); party(ME, D2); say("Any", "LFG any dungeon"); local row
    for _, r in ipairs(ui.rows) do if r.shown and r.line.post then row = r end end
    if row then row.scripts.OnClick(row); eq(W.typed[1], "Hi! Want to join for a dungeon? We have 2/5.") end
end },
{ "messages can be changed, and an empty one brings the standard back", function()
    local core, ui = boot(); ui:OpenSettings(); ui.controls["Message to players..."]()
    eq(W.dialog.box.text, "Hi! Want to {role} for {dungeon}? We have {size}."); W.dialog.box.text = " {Role} pls {foo} "
    StaticPopupDialogs.LFGRADAR_TEXT.OnAccept(W.dialog, W.dialog.data); eq(core.db.recruitText, "{Role} pls {foo}")
    eq(core:WhisperText({ player = { activityIDs = { 1 }, roles = {} }, offers = "TANK" }), "tank pls {foo}")
    W.dialog.box.text = " "; StaticPopupDialogs.LFGRADAR_TEXT.OnAccept(W.dialog, W.dialog.data); eq(core.db.recruitText, nil)
end },
{ "right-click menu: invite and who act only on their click, and invite only where it makes sense", function()
    local core, ui = boot(); post{ name = "T", t = true }; post{ name = "G", n = 2, dps = 2 }; search(core)
    local function open(i) W.menu = nil; ui.rows[i].scripts.OnClick(ui.rows[i], "RightButton"); return W.menu end
    local menu = open(2); eq(#W.invites + #W.whos + #W.tells, 0); menu["Invite to group"](); eq(W.invites[1], "T")
    menu["Look up with /who"](); eq(W.whos[1], 'n-"T"'); eq(open(#ui.lines)["Invite to group"], nil); eq(open(1), nil)
    party(ME, D2); W.follower = true; eq(open(2)["Invite to group"], nil)
    W.locked = true; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); eq(open(2), nil)
end },
{ "hidden players stay away everywhere, for the session or always, and can be brought back", function()
    local core, ui = boot(); post{ name = "T", t = true }; post{ name = "G", n = 2, dps = 2 }; search(core); say("T", "LFG Blackrock Depths tank")
    ui.rows[2].scripts.OnClick(ui.rows[2], "RightButton"); W.menu["Hide until I log out"](); core:Hide("G", true)
    eq(text(ui), "- TANK (0)|- HEALER (0)|- DPS (0)")
    local core2, ui2 = boot({ db = LFGRadarDB, char = LFGRadarCharDB }); post{ name = "T", t = true }; post{ name = "G", n = 2, dps = 2 }; search(core2)
    eq(text(ui2), "- TANK (1)|  T|- HEALER (0)|- DPS (0)"); local sounds = W.sounds
    ui2:OpenSettings(); ui2.controls["Hidden players"](); W.menu["Show G"](); eq(#core2.others, 1); eq(#core2:HiddenPlayers(), 0); eq(W.sounds, sounds)
end },
{ "guild members and friends come first and carry a star", function()
    local core, ui = boot(); W.guildies.Gil = true; W.friends = { "Fay" }; W.bnet = { { { characterName = "Bo", realmName = "" }, { characterName = "Zed", realmName = "Away" } } }
    post{ name = "High", t = true, level = 60 }; post{ name = "Gil", t = true, level = 50 }; post{ name = "Fay", t = true, level = 51 }
    post{ name = "Bo", t = true, level = 52 }; post{ name = "Zed", t = true, level = 40 }; search(core)
    eq(text(ui):match("^(.-)|%- HEALER"), "- TANK (5)|  Bo|  Fay|  Gil|  High|  Zed"); eq(ui.rows[2].player.star.shown, true); eq(ui.rows[5].player.star.shown, false)
    W.friends = {}; fire("FRIENDLIST_UPDATE"); flush(); eq(core.groups.TANK[2].name, "Gil")
end },
{ "the channel test reports acceptance and echo, sends once, and leaves its channel", function()
    local lines = {}; local old = print; local core = boot({ db = { realmNotice = true } }); W.sent = {}
    print = function(s) lines[#lines + 1] = s end
    SlashCmdList.LFGRADAR("nettest"); SlashCmdList.LFGRADAR("nettest"); eq(#W.joins, 1); advance(3); eq(#W.sent, 1); eq(W.sent[1].kind, "CHANNEL"); eq(W.sent[1].target, "2")
    fire("CHAT_MSG_ADDON", "LFGRadar", W.sent[1].text, "CHANNEL", "Me"); advance(5); eq(W.channels[2] ~= W.joins[1], true)
    eq(lines[2]:match("accepted") ~= nil and lines[3]:match("came back") ~= nil, true)
    W.sendResult, W.guild = 7, false; SlashCmdList.LFGRADAR("nettest"); advance(3); advance(5); eq(lines[5]:match("InvalidChannel"), "InvalidChannel"); eq(lines[6]:match("did not") , "did not")
    W.refuse = true; SlashCmdList.LFGRADAR("nettest"); advance(3); eq(lines[8]:match("Could not join"), "Could not join"); print = old
end },
{ "a poster's known level settles what DM means, also when it is learned later", function()
    local core = boot(); say("Low", "LFG DM dps"); eq(#core.heardPosts.Low.activityIDs, 4)
    post{ name = "Low", d = true, level = 20 }; search(core); eq(table.concat(core.heardPosts.Low.activityIDs, ","), "799")
    radio("High", "1L;1;60;MAGE;D;1;0;0;0"); say("High", "LFG DM dps"); eq(table.concat(core.heardPosts.High.activityIDs, ","), "813,814,815")
end },
{ "a filter change in a dungeon stays quiet afterwards, and one just after a post does not swallow its alert", function()
    local core = boot(); core:SetLevels(55, nil); post{ name = "Low", t = true, level = 20 }; search(core)
    W.locked = true; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); core:ClearFilters(); W.locked = false; fire("ADDON_RESTRICTION_STATE_CHANGED"); flush(); eq(W.sounds, 0)
    fire("CHAT_MSG_CHANNEL", "LFG Blackrock Depths tank", "Fresh", "", "1. General", "", "", 1, 1, "General", 0, 0, "MAGE"); core:SetLevels(1, nil); flush(); eq(W.sounds, 1)
end },
{ "a level in a post counts for the filter, and a filtered player's post does not bring them back", function()
    local core = boot(); core:Browse(2, 1); core:SetLevels(55, nil); post{ name = "Low", t = true, level = 20 }; fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    say("Kid", "LFG Blackrock Depths level 20 tank"); say("Low", "LFG Blackrock Depths tank"); say("Old", "58 tank LFG Blackrock Depths"); eq(#core.posts, 1); eq(core.posts[1].name, "Old"); eq(core.filteredOut, 2)
end },
{ "a note is not carried over to a different listing, and a language change during a search asks for another", function()
    local core = boot(); post{ name = "P", t = true, note = "brd run", zone = "Durotar" }; search(core); advance(1)
    radio("P", "1L;1;60;PRIEST;T;1;0;0;0"); eq(core.groups.TANK[1].note, "brd run"); radio("P", "1L;2;60;PRIEST;T;1;0;0;0"); eq(core.groups.TANK[1].note, nil); eq(core.groups.TANK[1].zone, "Durotar")
    core:Refresh(); core:ToggleLanguages(); core:ToggleLanguages(); fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); eq(core.stale, false); core:Refresh(); core:ToggleLanguages(); fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); eq(core.stale, true); search(core); eq(core.stale, false)
end },
{ "the guild roster's level settles DM, but a level in the post comes first", function()
    local core = boot(); W.roster = { { "Gil-Home", 58 } }; post{ name = "Gil", d = true, level = 0 }; search(core); say("Gil", "LFG DM dps"); eq(#core.heardPosts.Gil.activityIDs, 3)
    say("Gil", "LFG DM dps lvl 35"); eq(#core.heardPosts.Gil.activityIDs, 4); say("Gil", "LFG DM lvl 18 alt"); eq(core.heardPosts.Gil.activityIDs[1], 799)
end },
{ "LayerCake: listens on its channel, after a check-in on our realm rules; shows them without a shard; never sends", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); core.char.activityID = nil; core.wanted = nil
    _G.C_GameRules = { GetCurrentGameModeRecordID = function() return 15 end }
    local function lc(prefix, text, from) fire("CHAT_MSG_ADDON", prefix, text, "CHANNEL", from or "Cake-Other", "LCakebcn", 0, 4, "LCakebcn"); flush() end
    local sent = #W.sent
    lc("LayerCakeGrp", "GF~Tanky,2,1,0,0,0,57,WARRIOR,T,Searing Gorge;Grp,2,3,1,0,2,,,TD,")
    eq(next(ns_LayerCake().listings), nil) -- nothing before the sender's check-in
    lc("LayerCakeComms", "PNG~xx~60~MAGE~Stormwind~1~1.09~14", "Pvp") -- other rules
    lc("LayerCakeGrp", "GF~Evil,2,1,0,0,1,58,ROGUE,D,", "Pvp"); eq(ns_LayerCake().listings.Evil, nil)
    lc("LayerCakeComms", "PNG~yy~60~MAGE~Stormwind~1~1.09~15")
    lc("LayerCakeGrp", "GF~Tanky,2,1,0,0,0,57,WARRIOR,T,Searing Gorge;Grp,2,3,1,0,2,,,TD,;Bad,2,1;Junk,999,1,0,0,0,,,,")
    local l = ns_LayerCake().listings; eq(l.Tanky.size, 1); eq(l.Grp.size, 3); eq(l.Bad, nil); eq(l.Junk, nil)
    search(core); core:Redraw()
    local tank; for _, line in ipairs(ui.lines) do if line.player and line.player.name == "Tanky" then tank = line.player end end
    eq(tank ~= nil, true); eq(tank.layerCake, true); eq(tank.shard, nil); eq(tank.roles.TANK, true); eq(tank.zone, "Searing Gorge")
    lc("LayerCakeGrp", "GX~Tanky", "Someone"); eq(ns_LayerCake().listings.Tanky ~= nil, true) -- only its sender takes it back
    lc("LayerCakeGrp", "GX~Tanky"); eq(ns_LayerCake().listings.Tanky, nil)
    eq(#W.sent, sent) -- listening only
    core.db.layerCake = false; core:Redraw()
    for _, line in ipairs(ui.lines) do if line.group and line.group.leader == "Grp" then error("still shown") end end
    _G.C_GameRules = nil
end },
{ "realm sharing joins a hidden channel after LookingForGroup, sends there too, hears others, and can be turned off", function()
    local core = boot(); W.guild = false; W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); eq(#W.sent, 0)
    advance(10); eq(table.concat(W.joins, ","), "LookingForGroup,LFGRadarNet,LCakebcn"); eq(#W.sent, 1); eq(W.sent[1].kind, "CHANNEL"); eq(W.sent[1].target, "3")
    W.guild = true; advance(90); eq(#W.sent, 3); eq(W.sent[2].kind, "GUILD"); eq(W.sent[3].kind, "CHANNEL")
    fire("CHAT_MSG_ADDON", "LFGRadar", "1L;1;60;PRIEST;H;1;0;0;0", "CHANNEL", "Far", "LFGRadarNet", 0, 3, "LFGRadarNet"); flush(); eq(Peers_heard().Far.guildAt, nil)
    fire("CHAT_MSG_ADDON", "LFGRadar", "1L;1;60;PRIEST;H;1;0;0;0", "CHANNEL", "Other", "Mine", 0, 5, "Mine"); flush(); eq(Peers_heard().Other, nil)
    radio("Gil", "1L;1;60;PRIEST;H;1;0;0;0"); fire("CHAT_MSG_ADDON", "LFGRadar", "1L;1;60;PRIEST;H;1;0;0;0", "CHANNEL", "Gil", "", 0, 3, ""); flush(); eq(Peers_heard().Gil.guildAt ~= nil, true)
    local n = #W.sent; W.ns.Peers:SetRealm(false); eq(W.sent[n + 1].text, "1X"); eq(W.sent[n + 1].kind, "CHANNEL"); eq(#W.sent, n + 1); eq(W.channels[3], nil)
    eq(Peers_heard().Far, nil); eq(Peers_heard().Gil ~= nil, true)
    fire("CHAT_MSG_ADDON", "LFGRadar", "1L;1;60;PRIEST;H;1;0;0;0", "CHANNEL", "Far", "LFGRadarNet", 0, 3, "LFGRadarNet"); flush(); eq(Peers_heard().Far, nil)
    W.ns.Peers:SetRealm(true); advance(10); eq(W.channels[3], "LFGRadarNet"); eq(W.sent[#W.sent].kind, "CHANNEL")
    W.ns.Peers:SetOn(false); eq(W.channels[3], nil); W.ns.Peers:SetOn(true); advance(10); eq(W.channels[3], "LFGRadarNet")
    LeaveChannelByName("LFGRadarNet"); eq(GetChannelName("LFGRadarNet"), 0)
    fire("PLAYER_ENTERING_WORLD"); advance(10); eq(GetChannelName("LFGRadarNet") > 0, true)
end },
{ "a late join after sharing was turned off is left at once, and realm sharing works without other channels", function()
    local core = boot(); W.ns.Peers:SetRealm(false); W.channels[#W.channels + 1] = "LFGRadarNet"
    fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", "3. LFGRadarNet", "", "", 0, 3, "LFGRadarNet"); eq(W.channels[3], nil)
    core = boot({ db = { joinLFG = false } }); W.channels = {}; for _ = 1, 3 do advance(10) end; eq(W.channels[1], "LFGRadarNet")
end },
{ "the guild keeps its place when strangers fill the list", function()
    boot(); advance(10); for i = 1, 300 do fire("CHAT_MSG_ADDON", "LFGRadar", "1L;1;60;MAGE;D;1;0;0;0", "CHANNEL", "S" .. i, "LFGRadarNet", 0, 3, "LFGRadarNet") end
    fire("CHAT_MSG_ADDON", "LFGRadar", "1L;1;60;MAGE;D;1;0;0;0", "CHANNEL", "Late", "LFGRadarNet", 0, 3, "LFGRadarNet"); eq(Peers_heard().Late, nil)
    radio("Gil", "1L;1;60;PRIEST;H;1;0;0;0"); eq(Peers_heard().Gil ~= nil, true)
end },
{ "a guild member's channel goodbye keeps their guild listing; one who left the guild is dropped with realm sharing", function()
    boot(); advance(10); local function net(name, text) fire("CHAT_MSG_ADDON", "LFGRadar", text, "CHANNEL", name, "LFGRadarNet", 0, 3, "LFGRadarNet"); flush() end
    radio("Gil", "1L;1;60;PRIEST;H;1;0;0;0"); net("Gil", "1X"); eq(Peers_heard().Gil ~= nil, true); radio("Gil", "1X"); eq(Peers_heard().Gil, nil)
    radio("Ex", "1L;1;60;PRIEST;H;1;0;0;0"); for _ = 1, 9 do advance(30); net("Ex", "1L;1;60;PRIEST;H;1;0;0;0") end
    W.ns.Peers:SetRealm(false); eq(Peers_heard().Ex, nil)
end },
{ "a goodbye refused on one way is tried again, and joining the channel does not cancel a waiting goodbye", function()
    local core = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(10); advance(5); local n = #W.sent
    local real = C_ChatInfo.SendAddonMessage; C_ChatInfo.SendAddonMessage = function(p, text, kind, target) local r = real(p, text, kind, target); return kind == "CHANNEL" and 3 or r end
    W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(5); advance(5); C_ChatInfo.SendAddonMessage = real; advance(30)
    eq(W.sent[#W.sent].text, "1X"); eq(W.sent[#W.sent].kind, "CHANNEL"); local m = #W.sent; for _ = 1, 9 do advance(30) end; eq(#W.sent, m)
    W.listed = true; advance(5); fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); W.ns.Peers:Joined(); advance(5); eq(W.sent[#W.sent].text, "1X")
end },
{ "rows hold still under the mouse, and catch up when it leaves or on a click", function()
    local core, ui = boot(); post{ name = "Alpha", t = true }; search(core)
    local row = ui.rows[2]; eq(row.line.player.name, "Alpha"); row:Trigger("OnEnter")
    post{ name = "Aaron", t = true }; search(core); eq(row.line.player.name, "Alpha"); eq(ui.held, true)
    row:Trigger("OnLeave"); advance(0); eq(row.line.player.name, "Aaron"); eq(ui.held, false)
    row:Trigger("OnEnter"); W.results[2] = nil; post{ name = "Abe", t = true }; search(core); eq(row.line.player.name, "Aaron")
    row.scripts.OnClick(row, "LeftButton"); eq(row.line.player.name, "Abe")
    row:Trigger("OnEnter"); ui.rows[1]:Trigger("OnClick", "LeftButton"); flush(); eq(ui.rows[2].line.role, "HEALER")
    local other = ui.rows[3]; other:Trigger("OnEnter"); local before = other.line; post{ name = "Aardvark", h = true }; search(core); eq(other.line, before)
end },
{ "each LFG listing shows how long it has been up, when the window is wide enough", function()
    local core, ui = boot(); post{ name = "Old", t = true, age = 720 }; search(core)
    local row = ui.rows[2]; eq(row.player.age.text_, "12m"); advance(60); eq(row.player.age.text_, "13m")
    row:Trigger("OnEnter"); local found; for _, l in ipairs(GameTooltip.lines_) do if l[1] == "Listed 13m 00s ago" then found = true end end; eq(found, true)
    row:Trigger("OnLeave"); advance(0); ui.frame:SetWidth(190); core:Redraw(); eq(row.player.age:IsShown(), false)
    local L = W.ns.Logic; eq(L.ShortAge(5), "<1m"); eq(L.ShortAge(7300), "2h")
end },
{ "dungeons are red, green or grey for our level", function()
    local core, ui = boot(); local L = W.ns.Logic
    eq(L.LevelFit(18, 15, 25), "ok"); eq(L.LevelFit(12, 15, 25), "low"); eq(L.LevelFit(30, 15, 25), "high"); eq(L.LevelFit(30, 0, 0), nil); eq(L.LevelFit(0, 15, 25), nil)
    eq(ui.Fitted(3, "Deadmines"), "|cff999999Deadmines|r"); eq(ui.Fitted(4, "Molten Core"):sub(1, 10), "|cffff5151"); eq(ui.Fitted(1, "BRD"):sub(1, 10), "|cff59e559")
end },
{ "the minimap button shows and hides the window, moves around the edge, and can be turned off", function()
    local core, ui = boot(); local button = ui.minimapButton; eq(button:IsShown(), true)
    local shown = core:IsVisible(); button.scripts.OnClick(button, "LeftButton"); eq(core:IsVisible(), not shown)
    local x, y = Minimap:GetCenter(); W.cursor = { x, y + 100 }; button.scripts.OnDragStart(button); button.scripts.OnUpdate(button); button.scripts.OnDragStop(button)
    eq(math.floor(core.db.minimap.angle + .5), 90); eq(button.scripts.OnUpdate, nil)
    ui:OpenSettings(); ui.controls["Minimap button"].select(); eq(button:IsShown(), false)
    core = boot({ db = LFGRadarDB }); eq(W.ns.UI.minimapButton:IsShown(), false); eq(core.db.minimap.angle > 89, true)
end },
{ "the LFM button writes the party's open spots into chat and sends nothing", function()
    local core, ui = boot(); core.char.activityID = 3; party(ME, { "T", "TANK" }); flush()
    eq(core:LFMText(), "LFM Deadmines, need healer, 2 dps, 2/5"); eq(ui.lfm.inactive, false)
    local lines, old = {}, print; print = function(s) lines[#lines + 1] = s end
    ui.lfm.scripts.OnClick(ui.lfm); print = old; eq(W.chatBox, nil); eq(lines[1]:match("Join the LookingForGroup") ~= nil, true); eq(#W.sent, 0)
    W.channels = { "General", "Trade", "LookingForGroup" }; W.chatBox = nil; ui.lfm.scripts.OnClick(ui.lfm); eq(W.chatBox, "/3 LFM Deadmines, need healer, 2 dps, 2/5")
    party(ME, D2, D3, { "T", "TANK" }, { "H", "HEALER" }); flush(); eq(core:LFMText(), nil); eq(ui.lfm.inactive, true)
    W.chatBox = nil; ui.lfm.scripts.OnClick(ui.lfm); eq(W.chatBox, nil)
    eq(W.ns.Logic.LFMText(nil, { TANK = 0, HEALER = 0, DAMAGER = 1 }, 1), "LFM, need tank, healer, 2 dps, 1/5")
    eq(W.ns.Logic.LFMText("Deadmines", { TANK = 0, HEALER = 0, DAMAGER = 1 }, 4), "LFM Deadmines, need 1 more (tank, healer, dps), 4/5")
    party(ME, { "T", "TANK" }); flush(); W.locked = true; eq(core:LFMText(), nil)
    W.locked = false; core.char.activityID = 4; eq(core:LFMText(), "LFM Molten Core, 2/40")
end },
{ "the shard is read from the game's channel names, never from a player's channel", function()
    local core = boot(); local A = W.ns.Adapter
    eq(A.ShardOf("Trade 48"), 48); eq(A.ShardOf("2. Trade - City 48"), 48); eq(A.ShardOf("LookingForGroup 84"), 84); eq(A.ShardOf("MyGuild 48"), nil); eq(A.ShardOf("Trade - City"), nil)
    eq(A.Shard(), nil); W.channels = { "General - Orgrimmar", "Trade - City 48" }; eq(A.Shard(), 48)
    W.channels = { "General - Orgrimmar", "Trade - City" }; W.instances = { [2] = 55 }; eq(A.Shard(), 55); W.instances = nil
    eq(core.shardSeen, nil); fire("CHAT_MSG_CHANNEL", "hi", "A", "", "2. Trade 61", "", "", 0, 2, "Trade 61", 0, 0, "Player-1"); eq(core.shardSeen, 61)
    local lines, old = {}, print; print = function(s) lines[#lines + 1] = s end; SlashCmdList.LFGRADAR("shard"); print = old
    eq(lines[1], "|cffffd100LFG Radar:|r Your shard: 61 (from chat)"); eq(lines[#lines - 3]:match("Trade 61") ~= nil, true); eq(plain(lines[#lines - 2]), "LFG Radar: Game rules number: not available"); eq(plain(lines[#lines - 1]):match("^LFG Radar: Roles ticked in the LFG window: ") ~= nil, true); local report = W.ns.UI.report; eq(report:IsShown(), true); eq(report.text:match("^Your shard: 61 %(from chat%)\n") ~= nil, true)
end },
{ "our shard goes with our listing and in a hello now and then; others' shards are listed in settings", function()
    local core, ui = boot(); local Peers = W.ns.Peers; W.channels = { "General", "Trade 48" }; advance(10)
    W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(5)
    local texts = {}; for _, s in ipairs(W.sent) do texts[s.text] = true end
    eq(texts["1H;S48"], true); eq(W.sent[#W.sent].text:match(";S48$"), ";S48")
    local n = #W.sent; fire("CHAT_MSG_CHANNEL", "hi", "A", "", "2. Trade 48", "", "", 0, 2, "Trade 48", 0, 0, "Player-1"); flush()
    local hellos = 0; for i = n + 1, #W.sent do if W.sent[i].text == "1H;S48" then hellos = hellos + 1 end end; eq(hellos, 0)
    n = #W.sent; advance(300); fire("CHAT_MSG_CHANNEL", "hi", "A", "", "2. Trade 48", "", "", 0, 2, "Trade 48", 0, 0, "Player-1")
    hellos = 0; for i = n + 1, #W.sent do if W.sent[i].text == "1H;S48" then hellos = hellos + 1 end end; eq(hellos > 0 and hellos <= 4, true)
    radio("Far", "1H;S84"); radio("Near", "1L;1;60;PRIEST;H;1;0;0;0;S48"); radio("Old", "1L;1;60;MAGE;D;1;0;0;1"); radio("Bad", "1L;1;60;MAGE;D;1;0;0;1;S0"); flush()
    eq(Peers.heard.Far, nil); eq(Peers.heard.Near.shard, 48); eq(Peers.heard.Old ~= nil, true); eq(Peers.heard.Bad, nil)
    local lines = ui.ShardLines(core)
    eq(lines[1], "Your shard: 48")
    -- LFG Radar users counted on your shard, on others, and where not known (Old said no shard, Bad said 0)
    eq(lines[2], "LFG Radar users heard in the last 15 minutes: 4"); eq(lines[3], "1 on your shard, 1 on other shards, 2 on a shard not known yet")
    eq(lines[4]:match("^Shard 48 %(yours%): 1 LFG Radar user,"), "Shard 48 (yours): 1 LFG Radar user,"); eq(lines[5]:match("^Shard 84: 1 LFG Radar user,"), "Shard 84: 1 LFG Radar user,")
    eq(SlashCmdList.LFGRADAR ~= nil, true); local old = print; print = function() end; SlashCmdList.LFGRADAR("users"); print = old
    eq(ui.report.text:match("LFG Radar users heard in the last 15 minutes: 4") ~= nil, true)
    radio("Far", "1H;S48"); eq(#Peers:ShardList(), 1); advance(901); eq(#Peers:ShardList(), 0); eq(ui.ShardLines(core)[2], "No other LFG Radar users heard in the last 15 minutes")
    W.ns.Peers:SetOn(false); eq(ui.ShardLines(core)[2], "Turn on sharing to hear from other users")
end },
{ "OpenGroup users: hello and answer, their listings show once, ours goes to them", function()
    local core, ui = boot(); local Link = W.ns.Link; W.channels = { "General", "Trade 48" }; core:Browse(2, 1)
    local function og(name, text) fire("CHAT_MSG_ADDON", "OpenGroup", text, "WHISPER", name); flush() end
    local function whispers(to) local out = {} for _, s in ipairs(W.sent) do if s.prefix == "OpenGroup" and (not to or s.target == to) then out[#out + 1] = s.text end end return out end
    og("Far-Other", "H1;84;60;0.6.3-beta;0.6.3-beta"); advance(1)
    eq(whispers("Far-Other")[1], "A1;48;58;;LFGRadar-?"); eq(#whispers("Far-Other"), 1)
    og("Far-Other", "H1;84;60;0.6.3-beta"); advance(1); eq(#whispers("Far-Other"), 1) -- one answer per 30 seconds
    -- an OpenGroup user is counted apart from LFG Radar users
    eq(ui.ShardLines(core)[2], "No other LFG Radar users heard in the last 15 minutes")
    eq(ui.ShardLines(core)[3]:match("^Shard 84: 1 OpenGroup user,"), "Shard 84: 1 OpenGroup user,")
    eq(ui.ShardLines(core)[4], "Also heard: 1 OpenGroup user and 0 LayerCake users")
    og("Far-Other", "L1;Anyone;3;84;58;1;10;0;PRIEST;2;2;1;0;0;;"); eq(#core.groups.HEALER, 1)
    eq(Link:Heard()["Far-Other"].shard, 84); eq(Link:Heard()["Far-Other"].og, true)
    og("Far-Other", "U1;Far-Other;2"); eq(#core.groups.HEALER, 1); og("Far-Other", "U1;Far-Other;3"); eq(#core.groups.HEALER, 0)
    og("Far-Other", "L1;Far-Other;4;84;58;1;10;0;PRIEST;2;2;1;0;0;;"); eq(#core.groups.HEALER, 1)
    local id = post{ name = "Far-Other", h = true }; search(core); eq(#core.groups.HEALER, 1) -- the LFG tool shows them: one row
    -- passed on by someone else: shown as passed on, and never overrides the leader's own word
    og("Mid", "L1;Pal;1;70;60;1;5;1;PALADIN;1;2;1;0;0;;"); eq(Link.listings.Pal.passedOn, true)
    -- bad messages are dropped
    for _, bad in ipairs({ "L1;X;1;84;58;1;400;0;PRIEST;2;2;1;0;0;;", "L1;X;1;84;58;1;10;0;PRIEST;9;2;2;0;0;;", "L1;X;1;84;58;1;10;0;PR|IEST;2;2;;0;0;;", "H1;abc;60", "Z1;1" }) do
        og("Bad", bad)
    end
    eq(Link.listings.X, nil); eq(Link.peers.Bad, nil)
    W.ignored["Rude"] = true; og("Rude", "H1;84;60;;x"); eq(Link.peers.Rude, nil)
    -- ping and pong
    og("Far-Other", "P1;abc"); advance(1); local w = whispers("Far-Other"); eq(w[#w], "Q1;abc;48")
    -- our listing goes to live peers, and a delisting tells them
    W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(2); w = whispers("Far-Other"); eq(w[#w]:match("^L1;Me;%d+;48;58;1;0;0;MAGE;%d;%d+;1;0;0;;$") ~= nil, true)
    W.entry, W.listed = nil, false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(2); w = whispers("Far-Other"); eq(w[#w]:match("^U1;Me;%d+$") ~= nil, true)
    -- the offline notice is hidden only for names just whispered
    local filter = W.filters.CHAT_MSG_SYSTEM
    eq(filter(nil, "CHAT_MSG_SYSTEM", "No player named 'Stranger' is currently playing."), false)
    og("Gone", "H1;84;60;;x"); advance(1); eq(filter(nil, "CHAT_MSG_SYSTEM", "No player named 'Gone' is currently playing."), true)
    advance(30); eq(filter(nil, "CHAT_MSG_SYSTEM", "No player named 'Gone' is currently playing."), false)
    -- turned off: nothing more goes out, and what they told us is gone
    W.ns.Peers:SetRealm(false); local n = #whispers(); og("New", "H1;84;60;;x"); advance(100); eq(#whispers(), n); eq(next(Link:Heard()), nil)
end },
{ "the LFG tool's groups go to users on other shards like OpenGroup does, and players nearby get a hidden hello", function()
    local core = boot(); local Link = W.ns.Link; W.channels = { "General", "Trade 48" }; core:Browse(2, 1)
    local function og(name, text) fire("CHAT_MSG_ADDON", "OpenGroup", text, "WHISPER", name); flush() end
    local function whispers(to) local out = {} for _, s in ipairs(W.sent) do if s.prefix == "OpenGroup" and (not to or s.target == to) then out[#out + 1] = s.text end end return out end
    og("Far-Other", "H1;84;60;;x"); og("Zed", "H1;48;60;;x"); advance(3)
    post{ name = "Solo Healer", h = true }; post{ name = "Lead", n = 3, tanks = 1, dps = 2 }; search(core)
    eq(Link:Report(), true); advance(10)
    local digest; for _, w in ipairs(whispers("Far-Other")) do if w:sub(1, 3) == "F1;" then digest = w end end
    assert(digest and digest:find("^F1;48;1;1;1;") and digest:find("Solo Healer/1/1/2/", 1, true) and digest:find("Lead/1/3/6/", 1, true), tostring(digest))
    local claim; for _, w in ipairs(whispers("Zed")) do if w:sub(1, 3) == "R1;" then claim = w end end; eq(claim, "R1;2;f")
    og("Ana", "H1;48;60;;x"); og("Ana", "R1;5;f"); eq(Link:Report(), false) -- Ana sorts first and already does it
    -- a digest from another shard: what its next complete digest leaves out is gone
    og("Far-Other", "F1;84;7;1;1;Gone Away/1/1/2/5,Stay Here/1/1/2/5"); eq(Link.listings["Gone Away"] ~= nil, true)
    og("Far-Other", "F1;84;8;1;1;Stay Here/1/1/2/5"); eq(Link.listings["Gone Away"], nil); eq(Link.listings["Stay Here"].passedOn, true)
    og("Far-Other", "F1;84;9;2;2;Late One/1/1/2/5"); eq(Link.listings["Stay Here"] ~= nil, true) -- part 1 missing: nothing pruned
    og("Far-Other", "F1;84;10;1;1;More Acts/1/1/2/5;1:2"); eq(Link.listings["More Acts"].acts[2], 2) -- the other dungeons too
    -- players nearby: one hello every 2 seconds, not in combat, not ignored, not another faction
    local names = { mouseover = "Walker", nameplate1 = "Fighter", nameplate2 = "Rude Guy", nameplate3 = "Horde Guy" }
    local oldName = UnitName
    _G.UnitName = function(u) if names[u] then return names[u] end return oldName(u) end
    _G.UnitIsPlayer = function(u) return names[u] ~= nil end
    _G.UnitFactionGroup = function(u) return u == "nameplate3" and "Horde" or "Alliance" end
    W.ignored["Rude Guy"] = true
    advance(60); fire("UPDATE_MOUSEOVER_UNIT"); advance(3); advance(2); eq(whispers("Walker")[1]:sub(1, 3), "H1;")
    W.inCombat = true; fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); advance(5); eq(#whispers("Fighter"), 0)
    W.inCombat = false; advance(3); advance(2); eq(#whispers("Fighter"), 1)
    fire("NAME_PLATE_UNIT_ADDED", "nameplate2"); fire("NAME_PLATE_UNIT_ADDED", "nameplate3"); advance(6)
    eq(#whispers("Rude Guy"), 0); eq(#whispers("Horde Guy"), 0)
    fire("UPDATE_MOUSEOVER_UNIT"); advance(3); advance(2); eq(#whispers("Walker"), 1) -- once a session
    -- the sharing setting off: none of it
    W.ns.Peers:SetRealm(false); eq(Link:Report(), false); names.mouseover = "Later"; fire("UPDATE_MOUSEOVER_UNIT"); advance(3); eq(#whispers("Later"), 0)
    _G.UnitName = oldName
end },
{ "controller mode: dropdowns are LFG Radar's own list, never the game's menus", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    _G.InputUtil = { IsGamepadUIEnabled = function() return true end }
    ui.listingButton.scripts.OnClick(ui.listingButton); local d = ui.drawer
    W.menu = nil; d.acts.scripts.OnClick(d.acts); eq(W.menu, nil)
    local list = ui.listMenu; eq(list.shown, true)
    local row; for _, r in ipairs(list.rows) do if r.shown and r.item and r.item.text:find("Stratholme", 1, true) then row = r end end
    row.scripts.OnClick(row); eq(d.acts.label.text_:find("Stratholme", 1, true) ~= nil, true); eq(list.shown, true) -- ticks stay open
    eq(row.mark.shown, true); eq(row.check.mark.shown, true)
    d.style.scripts.OnClick(d.style); local pick; for _, r in ipairs(list.rows) do if r.item and r.item.text == "Competitive" then pick = r end end
    pick.scripts.OnClick(pick); eq(d.style.label.text_, "Competitive"); eq(list.shown, false) -- one choice: closes
    d.style.scripts.OnClick(d.style); eq(list.shown, true); d.style.scripts.OnClick(d.style); eq(list.shown, false) -- the button again closes it
    _G.InputUtil = nil
end },
{ "the X in the title bar closes LFG Radar and says how to open it again", function()
    local core, ui = boot(); core:SetVisible(true)
    local said, old = {}, print; print = function(s) said[#said + 1] = s end
    ui.closeButton.scripts.OnClick(ui.closeButton); print = old
    eq(core:IsVisible(), false); eq(#said > 0, true)
    local _, rel = ui.settings:GetPoint(1); eq(rel, ui.closeButton)
end },
{ "the listing button reads List Self, or List Group in a group", function()
    local core, ui = boot(); flush(); eq(ui.listingButton.label.text_, "List Self")
    W.party[#W.party + 1] = { name = "Friend", role = "HEALER" }; fire("GROUP_ROSTER_UPDATE"); flush(); core:Redraw()
    eq(ui.listingButton.label.text_, "List Group")
end },
{ "a new listing starts with nothing picked, whatever the window shows; the name opens it", function()
    local core, ui = boot({ char = { draft = { categoryID = 2, ids = { 1, 2 } } } }); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    ui.listingButton.scripts.OnClick(ui.listingButton)
    eq(#core:Draft().ids, 0); eq(ui.drawer.acts.label.text_:find("Pick one or more", 1, true) ~= nil, true); eq(ui.drawer.post.inactive, true)
    ui.listingButton.scripts.OnClick(ui.listingButton); eq(ui.drawer.shown, false)
    core.char.categoryID, core.char.activityID = 2, 2 -- looking at Stratholme, not listed
    local name = ui.activityButton; name.scripts.OnClick(name); flush()
    eq(not ui.browseShown, true); eq(ui.drawer.shown, true); eq(ui.listMenu.shown, true); eq(ui.listMenu.owner, ui.drawer.acts)
    eq(#core:Draft().ids, 0)
    ui.listMenu:Hide()
end },
{ "the activities list: every level apart at the top, then one All box with a dash for some, and it stays open", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    core.char.categoryID, core.char.activityID = 2, 2
    local name = ui.activityButton; name.scripts.OnClick(name); flush()
    local list = ui.listMenu; eq(list.shown, true)
    local function row(text) for _, r in ipairs(list.rows) do if r.shown and plain(r.label.text_) == text then return r end end end
    local function labels() local out = {} for _, r in ipairs(list.rows) do if r.shown then out[#out + 1] = plain(r.label.text_) end end return out end
    local l = labels(); eq(l[2], "Show activities for every level"); eq(l[4], "All")
    local sw = row("Show activities for every level"); eq(sw.switch.track.shown, true); eq(sw.check.ring.shown, false) -- a switch, not a tick
    eq(list.rows[3].rule.shown, true) -- a thin line between the switch and the ticks
    local all = row("All"); eq(all.mark.shown, false); eq(all.dash.shown, false)
    eq(row(l[5]).item.depth, 1) -- the activities sit under All
    local shown = #W.ns.Adapter.Activities(2, core.db.everyLevel)
    row(l[5]).scripts.OnClick(row(l[5])); all = row("All"); eq(all.dash.shown, shown > 1); eq(list.shown, true)
    all.scripts.OnClick(all); eq(#core:Draft().ids, shown); all = row("All"); eq(all.mark.shown, true); eq(all.dash.shown, false) -- dash: selects all
    all.scripts.OnClick(all); eq(#core:Draft().ids, 0); all = row("All"); eq(all.mark.shown, false); eq(list.shown, true) -- again: clears
    row("Show activities for every level").scripts.OnClick(row("Show activities for every level")); eq(core.db.everyLevel, true); eq(list.shown, true)
    eq(#labels() > #l, true) -- more activities now
    list:Hide()
end },
{ "classes: one All classes box in the filter list and in Settings; a dash for some, a click selects all, again clears", function()
    local core, ui = boot(); local n = #W.ns.Adapter.Classes()
    local function hidden() local c = 0 for _ in pairs(core.char.hiddenClasses) do c = c + 1 end return c end
    ui:OpenFilters(ui.frame); local all = W.menu.Classes["All classes"]; eq(all.selected(), true)
    all.select(); eq(hidden(), n); eq(all.selected(), false)
    core:ToggleClass("MAGE"); eq(all.selected(), "some"); all.select(); eq(hidden(), 0)
    ui:OpenSettings(); ui.controls["All classes"].select(); eq(hidden(), n); ui.controls["All classes"].select(); eq(hidden(), 0)
    eq(ui.controls["Clear filters"] ~= nil, true)
end },
{ "opened while not listed: empty, nothing from last time; listed or back after combat: as it was", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    core.char.categoryID, core.char.activityID = 2, 2; post{ name = "Old", t = true, acts = { 2 } }; search(core); flush()
    eq(#core.groups.TANK, 1)
    LFGRadar_Toggle(); flush(); LFGRadar_Toggle(); flush(); core:Redraw()
    eq(core.char.activityID, nil); eq(core.status, "never"); eq(next(core.players), nil)
    eq(plain(ui.activityText.text_):find("Blackrock", 1, true), nil)
    core:Browse(2, 2); eq(W.searches[#W.searches].ids[1], 2) -- Browse still fills it
    core:StopBrowsing(); search(core); flush()
    W.listed, W.entry = true, { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); search(core); flush()
    LFGRadar_Toggle(); LFGRadar_Toggle(); eq(core.status ~= "never", true) -- listed: kept
    W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); if not core:IsVisible() then LFGRadar_Toggle() end
    core.char.activityID = 2; search(core); flush(); eq(core:IsVisible(), true)
    fire("PLAYER_REGEN_DISABLED"); fire("PLAYER_REGEN_ENABLED"); eq(core.char.activityID, 2); eq(core.status ~= "never", true)
end },
{ "roles and playstyle stick from the last listing", function()
    local core, ui = boot({ char = { draft = { categoryID = 2, playstyle = 3, roles = { TANK = true, HEALER = false, DAMAGER = true } } } })
    W.listed = false; W.ownRoles = { tank = false, healer = false, dps = false }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    ui.listingButton.scripts.OnClick(ui.listingButton)
    local d = core:Draft(); eq(d.playstyle, 3); eq(d.roles.TANK, true); eq(d.roles.DAMAGER, true); eq(d.roles.HEALER, false)
    eq(ui.drawer.roles.TANK.mark.shown, true)
end },
{ "listed: the listed name and List Self both open the listing with its activities, also from Browse", function()
    local core, ui = boot(); W.listed, W.entry = true, { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); search(core); flush(); core:Redraw()
    ui:ToggleBrowse(true); core:Browse(2, 2); eq(ui.browseShown, true)
    local name = ui.activityButton; name.scripts.OnClick(name); flush()
    eq(ui.browseShown, false); eq(core.browse, nil); eq(ui.drawer.shown, true); eq(ui.listMenu.shown, true); eq(ui.listMenu.owner, ui.drawer.acts)
    ui.listMenu:Hide(); local b = ui.listingButton
    b.scripts.OnClick(b); flush(); eq(ui.drawer.shown, false) -- List Self opens and closes the listing
    b.scripts.OnClick(b); flush(); eq(ui.drawer.shown, true); eq(ui.listMenu.shown, false)
    b.scripts.OnClick(b); flush(); eq(ui.drawer.shown, false)
    ui:ToggleBrowse(true); core:Browse(2, 2); b.scripts.OnClick(b); flush(); eq(ui.drawer.shown, true); eq(core.browse, nil) -- from Browse too
end },
{ "listed: ticks for more activities survive the game's listing updates, and all go in Update Listing", function()
    local core, ui = boot(); W.listed, W.entry = true, { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); search(core); flush(); core:Redraw()
    local b = ui.activityButton; b.scripts.OnClick(b); flush()
    local function row(text) for _, r in ipairs(ui.listMenu.rows) do if r.shown and r.item and r.item.text:find(text, 1, true) then return r end end end
    local other; for _, r in ipairs(ui.listMenu.rows) do if r.shown and r.item and r.item.selected and not r.mark.shown and not r.item.text:find("every level", 1, true) then other = r; break end end
    other.scripts.OnClick(other); eq(#core:Draft().ids, 2)
    fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush(); eq(#core:Draft().ids, 2) -- the game's update does not undo the tick
    ui.listMenu:Hide(); ui.drawer.post.scripts.OnClick(ui.drawer.post); eq(W.posted.kind, "update"); eq(#W.posted.data.activityIDs, 2)
end },
{ "listed: the name opens the activities with the listing's ticked, at the Text size", function()
    local core, ui = boot(); W.listed, W.entry = true, { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); search(core); flush(); core:Redraw()
    local b = ui.activityButton; b.scripts.OnClick(b); flush(); eq(ui.drawerShown, true); eq(ui.drawer.shown, true)
    eq(ui.drawer.post.label.text_, "Update Listing")
    eq(ui.listMenu ~= nil and ui.listMenu.shown, true)
    local ticked = 0; for _, r in ipairs(ui.listMenu.rows) do if r.shown and r.mark.shown then ticked = ticked + 1 end end
    eq(ticked, 1)
    b.scripts.OnClick(b); flush(); eq(ui.drawer.shown, true); eq(ui.listMenu.shown, true) -- again: stays open, list too
    ui.listMenu:Hide(); core.db.scale = 1.3; b.scripts.OnClick(b); flush(); eq(ui.listMenu.scale, 1.3) -- the Text size
    ui.listMenu:Hide()
end },
{ "My listing: list, update and delist from the drawer, with the list still below it", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); W.ownRoles = { tank = false, healer = true, dps = false }
    _G.Enum.LFGEntryVoiceMode = { None = 0, Discord = 1, Legacy = 2 }
    ui.listingButton.scripts.OnClick(ui.listingButton); eq(ui.drawer.shown, true); eq(ui.drawerShown, true)
    local d = ui.drawer
    eq(d.post.label.text_, "List Me"); eq(d.delist.inactive, true); eq(d.post.inactive, true) -- nothing picked yet
    d.acts.scripts.OnClick(d.acts); local pick; for _, r in ipairs(ui.listMenu.rows) do if r.shown and r.item and r.item.text:find("Stratholme", 1, true) then pick = r end end
    pick.scripts.OnClick(pick); eq(ui.listMenu.shown, true); eq(pick.mark.shown, true) -- tick boxes: stays open for more
    ui.listMenu:Hide()
    eq(d.acts.label.text_:find("Stratholme", 1, true) ~= nil, true); eq(d.post.inactive, false)
    d.roles.TANK.scripts.OnClick(d.roles.TANK)
    d.style.scripts.OnClick(d.style); W.menu.Competitive.select(3); eq(d.style.label.text_, "Competitive")
    d.voice.scripts.OnClick(d.voice); W.menu.Discord.select(1)
    d.fresh.scripts.OnClick(d.fresh)
    d.post.scripts.OnClick(d.post)
    eq(W.posted.kind, "create"); eq(W.posted.data.activityIDs[1], 2); eq(W.posted.data.generalPlaystyle, 3); eq(W.posted.data.voiceMode, 1)
    eq(W.posted.data.newPlayerFriendly, true); eq(W.setRoles.tank, true); eq(W.setRoles.healer, true); eq(ui.drawer.shown, false)
    eq(ui.refreshGlow ~= nil and ui.refreshGlow.shown or true, true) -- Refresh glows after List me
    W.listed, W.entry = true, { 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    ui:ToggleDrawer(true); eq(d.post.label.text_, "Update Listing"); eq(d.delist.inactive, false)
    local before = #W.searches; d.post.scripts.OnClick(d.post); eq(W.posted.kind, "update")
    eq(#W.searches, before + 1); eq(core.status, "searching") -- Update Listing searches again, in the same click
    ui:ToggleDrawer(true); d.delist.scripts.OnClick(d.delist); eq(W.posted.kind, "remove")
    -- the game's own comment box comes into the drawer and goes back; Custom needs a comment
    local home = frame("Frame"); _G.LFGListingComment = frame("ScrollFrame", nil, home); LFGListingComment.EditBox = frame("EditBox", nil, LFGListingComment)
    LFGListingComment:SetPoint("BOTTOM", 0, 19)
    ui:ToggleDrawer(true); eq(LFGListingComment:GetParent(), d.commentSlot); eq(LFGListingComment.EditBox:IsEnabled(), true); eq(d.comment.shown, false)
    ui:ToggleDrawer(false); eq(LFGListingComment:GetParent(), home)
    ui:ToggleDrawer(true); ui.frame:Hide(); eq(LFGListingComment:GetParent(), home); eq(ui.drawerShown, false); ui.frame:Show()
    W.noAuth = true
    ui:ToggleDrawer(true); eq(LFGListingComment.EditBox:IsEnabled(), false); ui:ToggleDrawer(false)
    _G.LFGListingComment, W.noAuth = nil, nil
    -- in a group only the leader changes the listing
    ui:ToggleDrawer(true); W.follower = true; party(ME, { "B", "TANK" }); ui:RenderDrawer(); eq(d.post.inactive, true); eq(d.delist.inactive, true)
    W.follower = false; _G.Enum.LFGEntryVoiceMode = nil
end },
{ "dropdowns are LFG Radar's own list; groups of choices fold open on a click", function()
    local core, ui = boot(); ui:ToggleBrowse(true); local more = ui.browseStrip.more; more.scripts.OnClick(more)
    local list = ui.listMenu; eq(list.shown, true)
    local function row(text) for _, r in ipairs(list.rows) do if r.shown and r.item and r.item.text:find(text, 1, true) then return r end end end
    local group = row("Filter by level and class"); eq(group.item.text:sub(1, 2), "+ "); eq(row("Classes"), nil)
    group.scripts.OnClick(group); eq(list.shown, true); eq(row("Classes") ~= nil, true); eq(row("- Filter by level and class") ~= nil, true)
    local g2 = row("Filter by level and class"); g2.scripts.OnClick(g2); eq(row("Classes"), nil)
    more.scripts.OnClick(more); eq(list.shown, false)
end },
{ "Who: its own small window, searched from a click, results to whisper or invite", function()
    local core, ui = boot(nil, { whisperWindow = true })
    ui:ToggleBrowse(true); ui.browseStrip.more.scripts.OnClick(ui.browseStrip.more); W.menu["Who search..."]()
    eq(ui.who.shown, true)
    ui.who.box:SetText('z-"Tanaris" 45-50'); ui.who.go.scripts.OnClick(ui.who.go); eq(W.whos[#W.whos], 'z-"Tanaris" 45-50'); eq(W.whoToUi, true)
    W.whoList = { { fullName = "Kael", level = 48, classStr = "Mage", filename = "MAGE", area = "Tanaris" },
        { fullName = "Brom", level = 50, classStr = "Warrior", filename = "WARRIOR", area = "Tanaris", fullGuildName = "Iron" } }
    fire("WHO_LIST_UPDATE"); eq(ui.who.count.text_, "2 found"); eq(ui.who.rows[1].name.text_, "Kael"); eq(ui.who.rows[3].shown, false); eq(W.whoToUi, false)
    -- a /who that isn't ours leaves the window alone
    W.whoList = {}; fire("WHO_LIST_UPDATE"); eq(ui.who.rows[1].name.text_, "Kael")
    ui.who.rows[2].scripts.OnClick(ui.who.rows[2]); W.menu.Whisper(); eq(ui.whispers.shown, true)
    ui.who:Hide()
end },
{ "the I key and the game's LFG button open LFG Radar, with the game window's sounds; not in combat", function()
    local core, ui = boot(); eq(core.db.groupFinderKey, true); eq(W.overrides.I, "LFGRadarKeyButton")
    local key = core.keyButton
    core:SetVisible(false); local sounds = W.sounds
    key.scripts.OnClick(key, "LeftButton", true); eq(core:IsVisible(), true); eq(W.sounds, sounds + 1)
    key.scripts.OnClick(key, "LeftButton", false); eq(core:IsVisible(), true) -- key up does nothing
    key.scripts.OnClick(key, "LeftButton", true); eq(core:IsVisible(), false)
    -- the game's button opens its window: LFG Radar takes over
    _G.LFGParentFrame = frame("Frame"); LFGParentFrame:Hide(); fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
    LFGParentFrame:Show(); eq(LFGParentFrame.shown, false); eq(core:IsVisible(), true)
    -- opened from LFG Radar itself: the game's window stays
    _G.LFGVanilla_ShowFrame = function() LFGParentFrame:Show() end
    ui:ToggleBrowse(true); ui.browseStrip.more.scripts.OnClick(ui.browseStrip.more); W.menu["The game's LFG window"](); eq(LFGParentFrame.shown, true)
    LFGParentFrame:Hide()
    -- in combat the game's window opens as usual
    W.inCombat = true; LFGParentFrame:Show(); eq(LFGParentFrame.shown, true); W.inCombat = false; LFGParentFrame:Hide()
    -- in controller mode too: hiding the game's window from an addon is blocked there
    _G.InputUtil = { IsGamepadUIEnabled = function() return true end }
    core:SetVisible(false); LFGParentFrame:Show(); eq(LFGParentFrame.shown, true); eq(core:IsVisible(), false); LFGParentFrame:Hide()
    -- and menus don't close on their own (no mouse); a blocked action is named once in chat
    if ui.menuWatcher then ui.menuWatcher:SetScript("OnUpdate", nil) end
    ui.Menu(ui.frame, function() end); eq(ui.menuWatcher == nil or ui.menuWatcher.scripts.OnUpdate == nil, true)
    local said, old = {}, print; print = function(s) said[#said + 1] = s end
    fire("ADDON_ACTION_BLOCKED", "LFGRadar", "HideUIPanel()"); fire("ADDON_ACTION_FORBIDDEN", "LFGRadar", "HideUIPanel()"); print = old
    eq(#said, 1); eq(said[1]:find("HideUIPanel%(%) %(controller mode%)") ~= nil, true)
    _G.InputUtil = nil
    _G.LFGParentFrame, _G.LFGVanilla_ShowFrame = nil, nil
    -- turned off: no takeover
    core.db.groupFinderKey = false; core:ApplyGroupFinderKey(); eq(W.overrides.I, nil)
end },
{ "listed for several dungeons: each Refresh after the first looks at one in turn, and the results merge", function()
    local core, ui = boot(nil, { sweep = true }); W.entry = { 1, 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush()
    post{ name = "Brd", t = true, acts = { 1 } }; post{ name = "Strat", t = true, acts = { 2 } }; search(core)
    eq(#W.searches[#W.searches].ids, 2) -- first: everything at once
    W.results = {}; post{ name = "Brd", t = true, acts = { 1 } }; search(core) -- then BRD alone: Strat isn't in it
    eq(#W.searches[#W.searches].ids, 1); eq(W.searches[#W.searches].ids[1], 1)
    eq(text(ui):find("Strat", 1, true) ~= nil, true); eq(text(ui):find("Brd", 1, true) ~= nil, true) -- kept from before
    eq(ui.StatusText(core):find("1 of 2", 1, true) ~= nil, true)
    W.results = {}; search(core) -- Stratholme alone, nobody: Strat is gone, Brd stays
    eq(W.searches[#W.searches].ids[1], 2); eq(text(ui):find("Strat", 1, true), nil); eq(text(ui):find("Brd", 1, true) ~= nil, true)
end },
{ "Any for my level searches the dungeons for your level, at any level, and every level where none fit", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    local oldLevel = _G.UnitLevel
    for _, case in ipairs({ { 58, 2 }, { 5, 3 } }) do
        _G.UnitLevel = function() return case[1] end; fire("PLAYER_LEVEL_UP"); core.char.activityID = nil; core.wanted = nil
        local _, list = core:WantedActivities(); eq(#list, case[2])
        core.status = nil; core:Refresh(); local s = W.searches[#W.searches]; eq(#s.ids, case[2])
        eq(ui.ActivityText(core):find("Any for my level", 1, true) ~= nil, true)
        fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush()
    end
    _G.UnitLevel = oldLevel
end },
{ "browsing any type of activity without being listed; every level on request", function()
    local core, ui = boot(); W.raids = true; W.listed = false; eq(ui.ActivityText(core), "Dungeons: Any for my level")
    eq(#select(2, core:WantedActivities()), 2) -- Deadmines is too low
    local function find(menu, name) for k, v in pairs(menu) do if type(k) == "string" and k:find(name, 1, true) then return v end end end
    ui.browseButton.scripts.OnClick(ui.browseButton); local s = ui.browseStrip; eq(ui.browseShown, true)
    s.kind.scripts.OnClick(s.kind); W.menu.Raids.select(114); eq(ui.ActivityText(core), "Browsing: Raids, any for my level")
    s.acts.scripts.OnClick(s.acts); eq(find(W.menu, "Molten Core"), nil) -- level 60 only
    eq(W.menu.order[1], "Show activities for every level") -- at the top, quick to switch
    W.menu["Show activities for every level"].select(); eq(core.db.everyLevel, true)
    eq(#select(2, core:WantedActivities(true)), 3); eq(core:Category(true), 2) -- what we look for, without browsing
    s.acts.scripts.OnClick(s.acts); find(W.menu, "Molten Core").select(4)
    eq(ui.ActivityText(core), "Browsing: Molten Core"); eq(W.searches[#W.searches].cat, 114); eq(W.searches[#W.searches].ids[1], 4)
    ui.browseButton.scripts.OnClick(ui.browseButton); eq(plain(ui.ActivityText(core)), "Raids: Molten Core"); eq(W.searches[#W.searches].cat, 114) -- not listed: what we looked at stays
    W.raids = nil
end },
{ "Browse: tick several dungeons to look at them together; All picks everything or nothing", function()
    local core, ui = boot(); W.listed = false; core.db.everyLevel = true
    local function click(b) b.scripts.OnClick(b) end
    click(ui.browseButton); local s = ui.browseStrip
    click(s.kind); W.menu.Dungeons.select(2); eq(core.browse.ids, nil)
    click(s.acts); local m = W.menu
    local all, first, second = m.order[2], m.order[3], m.order[4]
    eq(all, "All"); eq(m[all].selected(), true) -- everything to start with
    m[first].select(); eq(#core.browse.ids, 1); eq(m[first].selected(), true); eq(m[second].selected(), false) -- from All: just that one
    m[second].select(); eq(#core.browse.ids, 2); eq(m[all].selected(), "some")
    local last = W.searches[#W.searches]; eq(#last.ids, 2) -- one search for both
    flush(); eq(ui.ActivityText(core), "Browsing: 2 activities"); eq(s.acts.label.text_:match("%+1$"), "+1")
    m[second].select(); eq(#core.browse.ids, 1) -- untick
    m[all].select(); eq(core.browse.ids, nil); eq(m[all].selected(), true) -- All: everything again
    local searches = #W.searches
    m[all].select(); eq(#core.browse.ids, 0); eq(#W.searches, searches) -- nothing ticked: no search
    eq(ui.ActivityText(core), "Browsing: nothing ticked")
    for i = 3, #m.order do m[m.order[i]].select() end; eq(core.browse.ids, nil) -- all ticked by hand: everything
end },
{ "Browse: another activity in a strip, alerts stay with the listing, Back restores everything, the listing is untouched", function()
    local core, ui = boot(); W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush()
    local function find(menu, name) for k, v in pairs(menu) do if type(k) == "string" and k:find(name, 1, true) then return v end end end
    local function click(b) b.scripts.OnClick(b) end
    post{ name = "Tanky", t = true, acts = { 1 } }; search(core); eq(W.sounds, 1)
    local before, char = ui.activityText.text_, { core.char.categoryID, core.char.activityID, core.char.pickedFor }
    eq(plain(before), "Listed: Blackrock Depths"); eq(ui.browseButton.label.text_, "Browse")
    local searches = #W.searches
    click(ui.browseButton); eq(ui.browseShown, true); eq(ui.browseButton.label.text_, "Back"); eq(#W.searches, searches) -- opening alone doesn't search
    local s = ui.browseStrip
    click(s.kind); W.menu.Dungeons.select(2)
    post{ name = "StratTank", t = true, acts = { 2 } }
    click(s.acts); find(W.menu, "Stratholme").select(2)
    eq(W.searches[#W.searches].ids[1], 2); eq(W.searches[#W.searches].ids[2], 1) -- the listing's dungeon too, for its alerts
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush()
    eq(ui.activityText.text_, "Browsing: Stratholme"); eq(text(ui), "- TANK (1)|  StratTank|- HEALER (0)|- DPS (0)")
    eq(W.sounds, 1) -- the browsed dungeon doesn't alert while listed
    post{ name = "NewTank", t = true, acts = { 1 } }; search(core)
    eq(W.sounds, 2); eq(text(ui), "- TANK (1)|  StratTank|- HEALER (0)|- DPS (0)") -- the listed one does
    -- My listing and Browse take turns; browsing goes on until Back
    ui:ToggleDrawer(true); eq(ui.browseShown, false); eq(ui.browseButton.label.text_, "Back")
    ui:ToggleBrowse(true); eq(ui.drawerShown, false)
    click(ui.browseButton); flush()
    eq(ui.activityText.text_, before); eq(core.browse, nil); eq(ui.browseShown, false); eq(ui.browseButton.label.text_, "Browse")
    eq(core.char.categoryID, char[1]); eq(core.char.activityID, char[2]); eq(core.char.pickedFor, char[3]); eq(core:FollowsListing(), true)
    eq(W.searches[#W.searches].cat, 2); eq(#W.searches[#W.searches].ids, 1); eq(W.searches[#W.searches].ids[1], 1)
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush()
    eq(text(ui), "- TANK (2)|  NewTank|  Tanky|- HEALER (0)|- DPS (0)"); eq(W.sounds, 2)
    eq(W.posted, nil)
    -- a short window grows for the strip and shrinks back; it closes in the minimized view
    ui.frame:SetHeight(150); ui:ToggleBrowse(true); eq(ui.frame.h, ui:DrawerNeeds(ui.BROWSE_H)); ui:ToggleBrowse(false); eq(ui.frame.h, 150)
    ui:ToggleBrowse(true); core.db.minimized = true; ui:ApplySize(); eq(ui.browseShown, false); core.db.minimized = false; ui:ApplySize()
end },
{ "a refresh's results go to LFG Radar users on other shards, also with OpenGroup installed", function()
    local core = boot(); local Peers = W.ns.Peers; W.channels = { "General", "Trade 48" }; advance(10)
    OpenGroup = { listings = {} }
    local function results() local out, seen = {}, {}; for _, s in ipairs(W.sent) do if s.text:sub(1, 3) == "1R;" and not seen[s.text] then seen[s.text] = true; out[#out + 1] = s.text end end; return out end
    post{ name = "T", t = true }; search(core); advance(1); eq(#results(), 0) -- nobody on another shard yet
    radio("Far", "1H;S84"); advance(31); search(core); advance(1)
    eq(#results(), 1); eq(results()[1]:match("^1R;48;%d+;1;1;1;T/1/1/1$") ~= nil, true)
    search(core); advance(1); eq(#results(), 1) -- too soon
    advance(31); search(core); advance(1); eq(#results(), 1) -- nothing changed
    for _, s in ipairs(W.sent) do eq(s.prefix == "OpenGroup", false) end -- OpenGroup users don't get it twice
    -- receiving: kept until that user's next refresh no longer shows it; our own refresh time stays ours
    local at = core.refreshedAt
    radio("Far", "1R;84;0;7;1;1;Zed/1/1/2"); flush(); eq(Peers.results.Zed.shard, 84); eq(core.refreshedAt, at); for k, v in pairs(W.ns.Link:Heard()) do print("HEARD", k, v.name) end; for r, list in pairs(core.groups) do for _, l in ipairs(list) do print("G", r, l.player and l.player.name, l.group and l.group.leader) end end
    local found = false; for _, p in ipairs(core.groups.HEALER) do if p.name == "Zed" then found = true end end; eq(found, true)
    radio("Far", "1R;48;0;8;1;1;Own/1/1/2"); eq(Peers.results.Own, nil) -- our own shard we search ourselves
    radio("Far", "1R;84;0;9;1;1;"); flush(); eq(Peers.results.Zed, nil)
    radio("Far", "1R;84;0;10;1;1;Zed/1/1/2"); radio("Far", "1R;84;0;9;1;1;"); eq(Peers.results.Zed ~= nil, true) -- a late older search changes nothing
    radio("Far", "1R;84;0;11;1;1;junk,more junk"); eq(Peers.results.Zed ~= nil, true) -- nor does a garbled one
    advance(301); flush(); eq(Peers.results.Zed, nil)
    OpenGroup = nil
end },
{ "OpenGroup: nothing goes out in an instance, and when OpenGroup is installed we only read its listings", function()
    local core = boot(); W.channels = { "General", "Trade 48" }; core:Browse(2, 1)
    OpenGroup = { listings = { Tank = { leader = "Tank", shard = 9, level = 60, size = 1, class = "WARRIOR", need = 1, acts = { 1 }, got = time() - 10, hops = 0 } } }
    fire("CHAT_MSG_ADDON", "OpenGroup", "H1;84;60;;x", "WHISPER", "Far"); advance(5)
    for _, s in ipairs(W.sent) do eq(s.prefix == "OpenGroup", false) end
    core:QueueRedraw(); flush(); eq(#core.groups.TANK, 1)
    -- closed: OpenGroup's changes wait; opening shows them
    W.ns.UI:SetShown(false); OpenGroup.listings.Heal = { leader = "Heal", shard = 9, level = 60, size = 1, class = "PRIEST", need = 2, acts = { 1 }, got = time(), hops = 0 }
    W.ns.UI:SetShown(true); flush(); eq(#core.groups.HEALER, 1)
    OpenGroup = nil
    W.locked = true; fire("CHAT_MSG_ADDON", "OpenGroup", "H1;84;60;;x", "WHISPER", "Far"); advance(5)
    for _, s in ipairs(W.sent) do eq(s.prefix == "OpenGroup", false) end
end },
{ "OpenGroup: delists, relays and digests can't undo the leader's word; ignored players get nothing", function()
    local core = boot(); local Link = W.ns.Link; W.channels = { "General", "Trade 48" }; core:Browse(2, 1)
    local function og(name, text) fire("CHAT_MSG_ADDON", "OpenGroup", text, "WHISPER", name); flush() end
    og("Sir Lance", "L1;Sir Lance;5;84;58;1;10;0;PRIEST;2;2;1;0;0;;"); eq(Link.listings["Sir Lance"] ~= nil, true)
    og("Mid", "F1;84;1;1;1;Sir Lance/1/1/2/5"); eq(Link.listings["Sir Lance"].classFile, "PRIEST")
    og("Mid", "U1;Sir Lance;9"); eq(Link.listings["Sir Lance"] ~= nil, true) -- only the leader takes it back
    og("Sir Lance", "U1;Sir Lance;6"); eq(Link.listings["Sir Lance"], nil)
    og("Mid", "L1;Sir Lance;5;84;58;1;10;1;PRIEST;2;2;1;0;0;;"); eq(Link.listings["Sir Lance"], nil) -- a late relay
    og("Sir Lance", "L1;Sir Lance;7;84;58;1;10;0;PRIEST;2;2;1;0;0;;"); eq(Link.listings["Sir Lance"] ~= nil, true)
    og("Odd", "L1;Odd;1;84;58;1;10;0;PRIEST;2;;1;0;0;;"); eq(Link.listings.Odd, nil)
    W.ignored["Sir Lance"] = true; local n = #W.sent; og("Sir Lance", "P1;x"); Link:Hello("Sir Lance", true); advance(3); eq(#W.sent, n)
end },
{ "listings from players under other game rules (PvP, RP) are left out", function()
    local core = boot(); local Peers = W.ns.Peers; W.channels = { "General", "Trade 48" }
    C_GameRules = { GetCurrentGameModeRecordID = function() return 15 end }
    W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(5)
    local found = false; for _, s in ipairs(W.sent) do if s.text:match(";S48;M15$") then found = true end end; eq(found, true)
    radio("Same", "1L;1;60;PRIEST;H;1;0;0;0;S48;M15"); radio("Pvp", "1L;1;60;PRIEST;H;1;0;0;0;S48;M14"); radio("Old", "1L;1;60;PRIEST;H;1;0;0;0;S48")
    eq(Peers.heard.Same ~= nil, true); eq(Peers.heard.Pvp, nil); eq(Peers.heard.Old, nil) -- no rules said while ours are known: left out
    radio("Rp", "1H;S50;M16"); eq(#Peers:ShardList(), 1)
    C_GameRules = nil
    radio("Old2", "1L;1;60;PRIEST;H;1;0;0;0;S48"); eq(Peers.heard.Old2 ~= nil, true) -- ours not known either: kept
end },
{ "a player the game can't reach is off the list for a while", function()
    local core, ui = boot(); post{ name = "Gone", t = true }; post{ name = "Here", t = true }; search(core)
    _G.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
    fire("CHAT_MSG_SYSTEM", "No player named 'Gone' is currently playing."); flush()
    eq(text(ui):find("Gone", 1, true), nil); eq(text(ui):find("Here", 1, true) ~= nil, true)
    advance(15 * 60 + 1); core:Redraw(); eq(text(ui):find("Gone", 1, true) ~= nil, true)
    _G.ERR_CHAT_PLAYER_NOT_FOUND_S = nil
end },
{ "two-part names: our own hello is never answered or saved, and an old saved self is dropped", function()
    local core = boot({ db = { ogPeers = { ["Aria Dawnfield"] = { seen = 1700000000, shard = 48 }, Other = { seen = 1700000000 } } } }, { surname = true })
    local Link = W.ns.Link
    eq(Link.saved["Aria Dawnfield"], nil); eq(Link.saved.Other ~= nil, true); eq(W.ns.Adapter.OwnName(), "Aria Dawnfield")
    local n = #W.sent
    fire("CHAT_MSG_ADDON", "OpenGroup", "H1;48;60;;x", "WHISPER", "Aria Dawnfield"); fire("CHAT_MSG_ADDON", "OpenGroup", "H1;48;60;;x", "WHISPER", "Aria Dawnfield-Home"); advance(3)
    eq(#W.sent, n); eq(Link.peers["Aria Dawnfield"], nil)
    Link:Hello("Aria Dawnfield", true); advance(2); eq(#W.sent, n)
end },
{ "every name shows its shard where we know it: chat by channel, say by being near, LFG tool never", function()
    local core, ui = boot(); W.channels = { "General", "Trade - English 48" }
    fire("CHAT_MSG_CHANNEL", "LFG BRD dps", "Far", "", "2. Trade - English 84", "", "", 0, 2, "Trade - English 84", 0, 0, "Player-1"); flush()
    fire("CHAT_MSG_SAY", "LFG BRD tank", "Near", "", "", "", "", 0, 0, "", 0, 0, "Player-2"); flush()
    eq(core.heardPosts.Far and core.heardPosts.Far.shard, 84); eq(core.heardPosts.Near and core.heardPosts.Near.shard, 48)
    eq(plain(ui:ShardTag(84)), " 84"); eq(ui:ShardTag(48):find("8c8c8c", 1, true) ~= nil, true); eq(ui:ShardTag(nil), "")
end },
{ "listed for two dungeons: each role's players are split by dungeon, someone in both shows once", function()
    local core, ui = boot(); W.entry = { 1, 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush()
    post{ name = "A", t = true, acts = { 2 } }; post{ name = "B", t = true, acts = { 1 } }; post{ name = "C", t = true, acts = { 1, 2 } }
    search(core)
    local seen = {}; for _, l in ipairs(ui.lines) do seen[#seen + 1] = l.dungeon and ("[" .. l.text .. "]") or l.player and l.player.name or nil end
    local s = table.concat(seen, ","); eq(s:match("%[[^%]]+%],A,C,%[[^%]]+%],B") ~= nil, true) -- highest level dungeon first
    post{ name = "D", t = true, acts = { 1 } }; W.results[1] = nil; W.results[3] = nil; search(core)
    local labels = 0; for _, l in ipairs(ui.lines) do if l.dungeon then labels = labels + 1 end end
    eq(labels, 1) -- still listed for two: the one dungeon left keeps its name
    W.entry = { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); flush()
    for _, l in ipairs(ui.lines) do eq(l.dungeon, nil) end -- listed for one: no labels
end },
{ "Settings > Shards has buttons for the shard check and the OpenGroup test", function()
    local core, ui = boot(); W.channels = { "General", "Trade - English 48" }
    ui:OpenSettings(); local old = print; print = function() end
    eq(ui.controls["Check my shard"].frame.shown, false); ui.controls.Testing(); eq(ui.controls["Check my shard"].frame.shown, true)
    ui.controls["Check my shard"](); eq(ui.report.text:match("^Your shard: 48") ~= nil, true)
    ui.controls["Test OpenGroup link"](); eq(ui.report.text:match("OpenGroup") ~= nil, true)
    eq(ui.report.backdropColor[4], 1); eq(ui.report.toplevel, true)
    print = old
end },
{ "Settings > Text size scales the windows and is kept", function()
    local core, ui = boot(); ui:OpenSettings(); eq(ui.settingsWindow.shown, true)
    ui.controls["Text size"].set(1.3)
    eq(core.db.scale, 1.3); eq(ui.frame.scale, 1.3); eq(ui.miniFrame.scale, 1.3)
    local saved = core.db; local _, ui2 = boot({ db = saved }); eq(ui2.frame.scale, 1.3)
end },
{ "solo with several roles ticked: no unknown warning", function()
    local L = W and W.ns.Logic or select(2, boot()) and W.ns.Logic
    local _, counts, unknown = L.PartyNeeds({ { name = "Me", isPlayer = true } }); eq(unknown, 0); eq(counts.DAMAGER, 0)
    _, _, unknown = L.PartyNeeds({ { name = "Me", isPlayer = true }, { name = "B" } }); eq(unknown, 2)
    local big = L.PartyNeeds({ { name = "Me", role = "DAMAGER" }, { name = "B", role = "DAMAGER" }, { name = "C", role = "DAMAGER" }, { name = "D", role = "TANK" }, { name = "E", role = "HEALER" } }, 10)
    eq(big.DAMAGER, true); eq(big.TANK, true) -- a 10-player dungeon: room left, every role open
end },
{ "chat posts in German, French and Spanish are read too", function()
    local core = boot(); say("X", "LFG BRD"); local Chat, names = W.ns.Chat, core.activityNames
    local p = Chat.Parse("suche heiler für brd", names); assert(p and p.roles.HEALER, "de")
    p = Chat.Parse("cherche tank pour strat", names); assert(p and p.roles.TANK, "fr")
    p = Chat.Parse("busco sanador brd", names); assert(p and p.roles.HEALER, "es")
    eq(Chat.Parse("ich suche den weg nach brd", names), nil); eq(Chat.Parse("busco un tanque para mi acuario", names), nil)
end },
{ "a playstyle icon labels players and groups and hides nobody", function()
    local core, ui = boot(); post{ name = "T", t = true, style = 2 }; post{ name = "U", t = true }; search(core)
    local found = 0
    for i, line in ipairs(ui.lines) do if line.player then
        local text = ui.rows[i].player.name.text_
        if line.player.name == "T" then assert(text:find("play-relaxed.tga", 1, true), text); found = found + 1
        elseif line.player.name == "U" then assert(not text:find("|T", 1, true), text); found = found + 1 end
    end end
    eq(found, 2)
end },
{ "whisper window: a click opens it with the message ready, Enter sends, replies are kept and marked", function()
    local core, ui = boot(nil, { whisperWindow = true }); post{ name = "T", t = true }; search(core)
    local sent = {}; C_ChatInfo.SendChatMessage = function(text, kind, _, target) sent[#sent + 1] = { text, kind, target } end
    local row = ui.rows[2]; row.scripts.OnClick(row)
    local f = ui.whispers; eq(f.shown, true); eq(f.key, "T"); eq(#W.tells, 0); eq(#sent, 0) -- nothing sent by the click
    assert(f.box.text_ and f.box.text_ ~= "", "message ready in the box")
    f.box.scripts.OnEnterPressed(f.box); eq(#sent, 1); eq(sent[1][2], "WHISPER"); eq(sent[1][3], "T")
    fire("CHAT_MSG_WHISPER_INFORM", sent[1][1], "T"); eq(#core.db.whispers.T.lines, 1); eq(core:ChatState("T"), "sent")
    fire("CHAT_MSG_WHISPER", "sure, inv", "T-Home"); eq(#core.db.whispers.T.lines, 2); eq(core:ChatState("T"), "replied")
    fire("CHAT_MSG_WHISPER", "hi", "Stranger"); eq(core.db.whispers.Stranger, nil) -- not from LFG Radar: left alone
    fire("CHAT_MSG_WHISPER", "hi", "T-Away"); eq(core.db.whispers["T-Away"], nil) -- same name on another realm: someone else
    flush(); assert(ui.rows[2].player.name.text_:find("UI-ChatIcon", 1, true), ui.rows[2].player.name.text_)
    f:Hide(); fire("CHAT_MSG_WHISPER", "?", "T"); eq(core.db.whispers.T.unread, true); eq(ui.talk.dot.shown, true)
    ui:OpenWhispers(); eq(core.db.whispers.T.unread, nil); eq(#f.log.messages, 3)
end },
{ "a ping answer from shard 0 is not proof of another shard, and 0 is never listed", function()
    boot(); W.ns.Peers:NoteShard(0, "Zed"); eq(W.ns.Peers.shards[0], nil)
end },
{ "settings stay open while things change, and the status line refreshes", function()
    local core, ui = boot(); search(core); ui:OpenSettings(); local f = ui.settingsWindow
    ui.controls["Alert sound"].select(); eq(core.db.sound, false); eq(f.shown, true)
    ui.controls["Alert sound choice"](); eq(f.shown, true); ui.controls["Lowest level"].set(55); eq(core.char.minLevel, 55); eq(f.shown, true)
    ui.controls["Lowest level"].set(0); eq(core.char.minLevel, nil)
    -- each sound has its own dropdown, showing what is set; picking plays it; sounds this client lacks aren't offered
    ui.controls["Reminder sound choice"](); eq(W.menu["Map ping"].selected("MAP_PING"), true); eq(W.menu["Coins"], nil)
    local played = W.sounds; W.menu["Raid warning"].select("RAID_WARNING"); eq(core.db.reminderKey, "RAID_WARNING"); eq(W.sounds, played + 1)
    eq(core.db.soundKey, "READY_CHECK")
    local labels = {}; for _, r in ipairs(f.regions or {}) do labels[#labels + 1] = r.text_ end
    ui:OpenSettings(); eq(f.shown, false) -- the gear again closes it
    local n = #W.searches; W.now = W.now + 60; ui.statusButton.scripts.OnClick(ui.statusButton); eq(#W.searches, n + 1)
end },
{ "controller: the scroll bar pages and drags, key bindings work, whisper history scrolls without a wheel", function()
    local core, ui = boot(); for i = 1, 30 do post{ name = "P" .. i, t = true } end; search(core)
    eq(ui.offset, 0); eq(ui.scrollBar.shown, true)
    ui.thumb.GetTop = function() return 500 end; ui.thumb.GetBottom = function() return 480 end
    W.cursor = { 0, 100 }; ui.scrollBar.scripts.OnMouseDown(ui.scrollBar, "LeftButton"); eq(ui.offset, ui.visible)
    LFGRadar_Binding("up"); eq(ui.offset, ui.visible - 3); LFGRadar_Binding("down"); eq(ui.offset, ui.visible)
    local n = #W.searches; W.now = W.now + 60; LFGRadar_Binding("refresh"); eq(#W.searches, n + 1)
    LFGRadar_Binding("settings"); eq(ui.settingsWindow.shown, true); LFGRadar_Binding("whispers"); eq(ui.whispers.shown, true)
    LFGRadar_Binding("toggle"); eq(core:IsVisible(), false)
end },
{ "whisper Send button works like Enter; ConsolePort is told about our windows when it is installed", function()
    _G.ConsolePort = { frames = {}, AddInterfaceCursorFrame = function(self, f) self.frames[#self.frames + 1] = f end }
    local core, ui = boot(nil, { whisperWindow = true }); post{ name = "T", t = true }; search(core)
    local sent = {}; C_ChatInfo.SendChatMessage = function(text, kind, _, target) sent[#sent + 1] = target end
    local row = ui.rows[2]; row.scripts.OnClick(row); ui.whispers.send.scripts.OnClick(ui.whispers.send); eq(sent[1], "T")
    eq(#ConsolePort.frames >= 2, true); _G.ConsolePort = nil
end },
{ "the whisper window's Invite button invites the person in the open conversation", function()
    local core, ui = boot(nil, { whisperWindow = true }); post{ name = "T", t = true }; search(core)
    local row = ui.rows[2]; row.scripts.OnClick(row); eq(ui.whispers.invite.shown, true)
    ui.whispers.invite.scripts.OnClick(ui.whispers.invite); eq(W.invites[#W.invites], "T")
end },
{ "Clear all in the whisper window empties every conversation after a second click", function()
    local core, ui = boot(nil, { whisperWindow = true }); post{ name = "T", t = true }; search(core)
    local row = ui.rows[2]; row.scripts.OnClick(row); ui.whispers.box:SetText("hi"); ui.whispers.send.scripts.OnClick(ui.whispers.send)
    eq(next(core:Chats()) ~= nil, true); eq(ui.whispers.clear.shown, true)
    local c = ui.whispers.clear; c.scripts.OnClick(c); eq(next(core:Chats()) ~= nil, true) -- first click only asks
    c.scripts.OnClick(c); eq(next(core:Chats()), nil); eq(ui.whispers.clear.shown, false); eq(ui.whispers.empty.shown, true)
end },
{ "a party invite says which dungeon the inviter is listed for, or plainly that we do not know", function()
    local core, ui = boot(); post{ name = "Lead", n = 3, tanks = 1, dps = 2 }; post{ name = "Solo", t = true }; search(core)
    local old = print; print = function() end
    fire("PARTY_INVITE_REQUEST", "Lead", false, false, false, true, true)
    local text = ui.invite.text.text_; assert(text:find("Listed for", 1, true) and text:find("3/5", 1, true) and text:find("needs 1 healer", 1, true)
        and text:find("From the LFG tool", 1, true) and text:find("Other shard", 1, true), text)
    eq(ui.invite.title.text_, "LFG Radar: Lead"); eq(ui.invite.look.shown, false); eq(ui.invite.text.maxLines, 0)
    fire("PARTY_INVITE_REQUEST", "Nobody", false, false, false, true, false)
    eq(ui.invite.text.text_, "Dungeon not known yet."); eq(ui.invite.look.shown, true)
    local searches = #W.searches; ui.invite.look.scripts.OnClick(ui.invite.look); eq(#W.searches, searches + 1)
    eq(W.searches[#W.searches].ids, nil) -- every dungeon
    fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush(); eq(ui.invite.text.text_, "Not listed in LFG.")
    fire("PARTY_INVITE_CANCEL"); eq(ui.invite.shown, false)
    -- under the game's dialog: gone when the dialog goes, whatever the event; and a close button
    _G.StaticPopup1 = frame("Frame"); StaticPopup1.which = "PARTY_INVITE"
    fire("PARTY_INVITE_REQUEST", "Lead", false, false, false, true, true); eq(ui.invite.shown, true)
    ui.invite.scripts.OnUpdate(ui.invite, 1); eq(ui.invite.shown, true)
    StaticPopup1:Hide(); ui.invite.scripts.OnUpdate(ui.invite, 1); eq(ui.invite.shown, false)
    StaticPopup1:Show(); fire("PARTY_INVITE_REQUEST", "Lead", false, false, false, true, true)
    ui.invite.close.scripts.OnClick(ui.invite.close); eq(ui.invite.shown, false)
    -- the dialog only shows after the event; Decline closes the note at once
    StaticPopup1:Hide(); fire("PARTY_INVITE_REQUEST", "Lead", false, false, false, true, true); ui.invite.scripts.OnUpdate(ui.invite, 1); eq(ui.invite.shown, true)
    StaticPopup1:Show(); ui.invite.scripts.OnUpdate(ui.invite, 1); StaticPopup1:Hide(); ui.invite.scripts.OnUpdate(ui.invite, 1); eq(ui.invite.shown, false)
    StaticPopup1:Show(); fire("PARTY_INVITE_REQUEST", "Lead", false, false, false, true, true); DeclineGroup(); eq(W.declined, true); eq(ui.invite.shown, false)
    _G.StaticPopup1 = nil
    print = old
end },
{ "no invite note when not looking for a group: not listed and no Refresh lately", function()
    local core, ui = boot(); W.listed = false; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    local lines, old = {}, print; print = function(s) lines[#lines + 1] = s end
    fire("PARTY_INVITE_REQUEST", "Friend", false, false, false, true, false)
    eq(ui.invite == nil or not ui.invite.shown, true); eq(#lines, 0)
    search(core); advance(11 * 60); fire("PARTY_INVITE_REQUEST", "Friend", false, false, false, true, false)
    eq(ui.invite == nil or not ui.invite.shown, true) -- searched, but a while ago
    search(core); fire("PARTY_INVITE_REQUEST", "Friend", false, false, false, true, false); eq(ui.invite.shown, true)
    fire("PARTY_INVITE_CANCEL"); W.listed, W.entry = true, { 1 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE"); advance(11 * 60)
    fire("PARTY_INVITE_REQUEST", "Friend", false, false, false, true, false); eq(ui.invite.shown, true) -- listed
    print = old
end },
{ "LFG Radar's font and icons are used, but a font another addon chose wins, and the setting turns both off", function()
    local made = {}
    _G.CreateFont = function(name) local f = { name = name }
        function f:SetFont(file, h, fl) self.file = file; return true end
        function f:SetShadowOffset() end; function f:SetShadowColor() end; function f:SetTextColor() end
        made[name] = f; _G[name] = f; return f end
    _G.GameFontNormal = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end }
    _G.GameFontHighlightSmall = { GetFont = function() return "Interface\\AddOns\\SomeFonts\\Fancy.ttf", 10, "" end }
    local core, ui, _, ns = boot(); local Theme = ns.Theme
    eq(Theme.FontObject("GameFontNormal"), "LFGRadarFont_GameFontNormal")
    assert(made.LFGRadarFont_GameFontNormal.file:find("LiberationSans", 1, true))
    eq(Theme.FontObject("GameFontHighlightSmall"), "GameFontHighlightSmall") -- another addon's font wins
    eq(iconKey(ui.settings.icon), "OptionsIcon-Brown"); assert(ui.settings.icon.texture:find("media", 1, true))
    core.db.ownLook = false; Theme.fonts = {}
    eq(Theme.FontObject("GameFontNormal"), "GameFontNormal")
    local tex = Theme.Icon(ui.frame, 10); tex:SetAtlas("groupfinder-icon-role-large-tank"); eq(tex.atlas, "groupfinder-icon-role-large-tank")
    _G.CreateFont, _G.GameFontNormal, _G.GameFontHighlightSmall = nil, nil, nil
end },
{ "LFG Radar hides in combat and comes back after, with a half-typed whisper; the setting turns it off", function()
    local core, ui = boot(nil, { whisperWindow = true }); post{ name = "T", t = true }; search(core)
    local row = ui.rows[2]; row.scripts.OnClick(row); ui.whispers.box:SetText("half typed")
    fire("PLAYER_REGEN_DISABLED"); eq(ui.frame.shown, false); eq(ui.whispers.shown, false)
    LFGRadar_Binding("toggle"); eq(ui.frame.shown, false) -- asked in combat: answered after
    fire("PLAYER_REGEN_ENABLED"); eq(ui.frame.shown, false); eq(ui.whispers.shown, true); eq(ui.whispers.box:GetText(), "half typed")
    LFGRadar_Binding("toggle"); eq(ui.frame.shown, true)
    core.db.hideInCombat = false; fire("PLAYER_REGEN_DISABLED"); eq(ui.frame.shown, true); fire("PLAYER_REGEN_ENABLED")
end },
{ "controller focus is off for now: nothing is handed to the game's controller code", function()
    local shown = {}
    _G.GamepadMode = { FrameControlsManager = { isUIFocused = true,
        FrameShown = function(self, f) shown[#shown + 1] = f end, FrameHidden = function() end } }
    _G.InputUtil = { IsGamepadUIEnabled = function() return true end }
    local core, ui = boot(nil, { whisperWindow = true })
    local said, old = {}, print; print = function(s) said[#said + 1] = s end
    LFGRadar_Binding("focus"); ui:OpenSettings(); ui:ToggleDrawer(true); print = old
    eq(#shown, 0); eq(ui.frame.SmartNavigationCloseHandler, nil); eq(said[1]:find("turned off for now", 1, true) ~= nil, true)
    eq(ui.commentBox, nil) -- the game's comment box stays with the game in controller mode
    _G.GamepadMode, _G.InputUtil = nil, nil
end },
{ "the controller goes into LFG Radar like the game's windows, B gives it back, and never in combat", function()
    _G.LFGRadarGamepadFocus = true
    local shown, hidden = {}, {}
    _G.GamepadMode = { FrameControlsManager = { isUIFocused = false,
        FrameShown = function(self, f) shown[#shown + 1] = f end, FrameHidden = function(self, f) hidden[#hidden + 1] = f end } }
    local core, ui = boot(nil, { whisperWindow = true }); for i = 1, 30 do post{ name = "P" .. i, t = true } end; search(core)
    LFGRadar_Binding("focus"); eq(shown[1], ui.frame)
    _G.SmartNavigation = { GetCurrentButton = function() return _G.SmartNavigation.current end,
        SetTargetButtonForFrame = function(self, f, b) self.target = b end, currentDirections = { "down" } }
    local last = ui.rows[ui.visible]; SmartNavigation.current = last; local before = ui.offset
    last:Trigger("OnEnter"); eq(ui.offset, before + 1); eq(SmartNavigation.target, ui.rows[ui.visible - 1])
    ui.frame.SmartNavigationCloseHandler(); eq(hidden[1], ui.frame); eq(ui.frame.shown, true)
    GamepadMode.FrameControlsManager.isUIFocused = true
    ui:OpenSettings(); eq(shown[#shown], ui.settingsWindow); ui.settingsWindow.SmartNavigationCloseHandler()
    eq(ui.settingsWindow.shown, false); eq(hidden[#hidden], ui.settingsWindow)
    W.inCombat = true; local count = #shown; LFGRadar_Binding("focus"); eq(#shown, count)
    _G.GamepadMode, _G.SmartNavigation, W.inCombat, _G.LFGRadarGamepadFocus = nil, nil, nil, nil
end },
{ "listed for several dungeons in common: the whisper window lets you pick which one the message names", function()
    local core, ui = boot(nil, { whisperWindow = true }); W.entry = { 1, 2 }; fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    post{ name = "Both", t = true, acts = { 1, 2 } }; post{ name = "One", t = true, acts = { 2 } }; search(core)
    local row; for _, r in ipairs(ui.rows) do if r.line and r.line.player and r.line.player.name == "Both" then row = r end end
    row.scripts.OnClick(row); local f = ui.whispers
    eq(f.pick.shown, true); assert(f.box:GetText():find("a dungeon", 1, true), f.box:GetText())
    local name1, name2 = C_LFGList.GetActivityInfoTable(1).fullName, C_LFGList.GetActivityInfoTable(2).fullName
    f.pick.scripts.OnClick(f.pick); assert(f.box:GetText():find(name1, 1, true), f.box:GetText()); eq(f.picked, 1)
    f.box:SetText("hey, " .. name1 .. " now? " .. name1 .. "!"); f.pick.scripts.OnClick(f.pick)
    eq(f.box:GetText(), "hey, " .. name2 .. " now? " .. name2 .. "!"); eq(f.picked, 2)
    f.pick.scripts.OnClick(f.pick); eq(f.picked, 1) -- round again
    for _, r in ipairs(ui.rows) do if r.line and r.line.player and r.line.player.name == "One" then row = r end end
    row.scripts.OnClick(row); eq(f.pick.shown, false)
end },
{ "hiding LFG Radar says how to bring it back, but not when it hides itself in combat", function()
    local core, ui = boot(); local said = {}; local old = print; print = function(s) said[#said + 1] = s end
    ui:OpenSettings(); ui.controls["Hide LFG Radar"](); assert(said[#said]:find("/radar", 1, true) and said[#said]:find("minimap", 1, true), said[#said])
    LFGRadar_Toggle(); local n = #said; fire("PLAYER_REGEN_DISABLED"); eq(#said, n); fire("PLAYER_REGEN_ENABLED")
    core.db.minimap.hide = true; LFGRadar_Toggle(); assert(not said[#said]:find("minimap", 1, true), said[#said])
    print = old
end },
{ "the ready-made message names every role ticked, and leaves out DPS for classes that can only deal damage", function()
    local core = boot(); core.members = { { name = "Me", isPlayer = true, role = "HEALER" } } -- alone, no role given by a group
    local oldRoles, oldClass = C_LFGListRoles.GetRoles, UnitClass
    C_LFGListRoles.GetRoles = function() return { healer = true, dps = true } end
    _G.UnitClass = function() return "Druid", "DRUID" end
    local text = core:WhisperText({ group = { kind = "LFM", activityIDs = { 1 }, roles = {} } })
    assert(text:find("(can heal or DPS)", 1, true), text)
    C_LFGListRoles.GetRoles = function() return { dps = true } end
    _G.UnitClass = function() return "Hunter", "HUNTER" end
    text = core:WhisperText({ group = { kind = "LFM", activityIDs = { 1 }, roles = {} } })
    assert(text:find("Hunter.", 1, true) and not text:find("DPS", 1, true), text)
    text = core:WhisperText({ player = { kind = "LFG", activityIDs = { 1 }, roles = { DAMAGER = true }, classFile = "MAGE" } })
    assert(text:find("Want to join", 1, true) and not text:find("DPS", 1, true), text)
    C_LFGListRoles.GetRoles, _G.UnitClass = oldRoles, oldClass
end },
{ "a conversation can be closed on its own and comes back, with its history, when they whisper or you open it", function()
    local core, ui = boot(); core.onRadar = { Aurelia = true, Grimjaw = true }
    fire("CHAT_MSG_WHISPER", "hi", "Aurelia"); fire("CHAT_MSG_WHISPER", "yo", "Grimjaw")
    ui:OpenWhispers("Aurelia"); local f = ui.whispers
    local function names() local s = {} for _, b in ipairs(f.names) do if b.shown then s[#s + 1] = b.key end end return table.concat(s, ",") end
    local row; for _, b in ipairs(f.names) do if b.key == "Aurelia" then row = b end end
    row.close.scripts.OnClick(row.close); eq(names(), "Grimjaw"); eq(f.key, "Grimjaw"); eq(f.shown, true)
    fire("CHAT_MSG_WHISPER", "back", "Aurelia"); ui:OpenWhispers("Grimjaw"); assert(names():find("Aurelia", 1, true), names())
    eq(#core:Chats().Aurelia.lines, 2)
    ui:CloseWhisper("Grimjaw"); ui:OpenWhispers("Grimjaw"); assert(names():find("Grimjaw", 1, true), names())
end },
{ "a soft refresh reminder two minutes after the last refresh, not in combat, and the setting turns it off", function()
    local core, ui = boot(); search(core); local played = 0
    local old = W.ns.Adapter.PlayReminderSound; W.ns.Adapter.PlayReminderSound = function() played = played + 1 end
    advance(100); eq(played, 0); advance(25); eq(played, 1)
    advance(60); eq(played, 1); core:Refresh(); fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); flush(); advance(100); eq(played, 1)
    W.inCombat = true; advance(30); eq(played, 1); W.inCombat = false; advance(5); eq(played, 2)
    core.db.refreshReminder = false; advance(300); eq(played, 2)
    W.ns.Adapter.PlayReminderSound = old
end },
{ "a group's tooltip lists its members and the roles still open; a passed-on group only what it says", function()
    local core, ui = boot(); post{ name = "Lead", n = 3, tanks = 1, dps = 2, role = "TANK", class = "Warrior", classFile = "WARRIOR", level = 57 }; search(core)
    local g; for _, x in pairs(core.listedGroups) do g = x end
    eq(#g.roster, 3); eq(g.roster[1].role, "TANK")
    GameTooltip:SetOwner(UIParent); ui:AddComposition(g)
    local lines = GameTooltip.lines_
    assert(lines[1][1]:find("Tank  Warrior | 57", 1, true), lines[1][1])
    eq(lines[#lines][1], "Open: Healer, DPS")
    GameTooltip:SetOwner(UIParent); ui:AddComposition({ og = true, need = 6, size = 3 })
    lines = GameTooltip.lines_; eq(lines[1][1], "3 in the group"); eq(lines[2][1], "Open: Healer, DPS")
end },
{ "a raid with room needs every role: tooltip, invite note, OpenGroup digest and own listing agree", function()
    local core, ui = boot(); local Logic = W.ns.Logic
    local counts = { TANK = 2, HEALER = 1, DAMAGER = 3 }
    local free, open = Logic.OpenRoles(counts, 6, 40); eq(free, 34); eq(open.TANK, 34); eq(open.HEALER, 34); eq(open.DAMAGER, 34)
    free, open = Logic.OpenRoles(counts, 40, 40); eq(free, 0); eq(next(open), nil)
    free, open = Logic.OpenRoles({ TANK = 1, HEALER = 0, DAMAGER = 2 }, 3); eq(free, 2); eq(open.TANK, nil); eq(open.HEALER, 1); eq(open.DAMAGER, 1)
    eq(Logic.LFMText("Molten Core", counts, 6, 40), "LFM Molten Core, 6/40")
    GameTooltip:SetOwner(UIParent); ui:AddComposition({ counts = counts, size = 6, slots = 40 })
    local lines = GameTooltip.lines_; eq(lines[#lines][1], "Open: 34 more, any role")
    local text = ui:InviteText({ activityIDs = { 4 }, size = 6, slots = 40, counts = counts, from = "the LFG tool", age = 5 })
    assert(text:find("6/40, needs 34 more, any role", 1, true), text)
    text = ui:InviteText({ activityIDs = { 1 }, size = 3, slots = 5, counts = { TANK = 1, DAMAGER = 2 }, from = "the LFG tool", age = 5 })
    assert(text:find("3/5, needs 1 healer, 1 dps", 1, true), text)
    core.refreshedAt = GetTime(); core.players = {}
    core.listedGroups = { { leader = "Raider", activityIDs = { 4 }, size = 6, slots = 40, counts = counts } }
    local items = W.ns.Link:DigestItems(); eq(#items, 1); eq(items[1].need, 7)
    core.listedGroups[1].size = 40; eq(W.ns.Link:DigestItems()[1].need, 0)
end },
{ "a new conversation when 25 are kept opens the window filled in, and the oldest is dropped", function()
    local chats = {}
    for i = 1, 25 do chats["Old" .. i] = { lines = {}, at = time() - 1000 + i, target = "Old" .. i, closed = i > 10 or nil } end
    local core, ui = boot({ db = { whispers = chats } }, { whisperWindow = true })
    post{ name = "Fresh", t = true }; search(core)
    ui:WhisperRow("Fresh", { player = core.groups.TANK[1] })
    local f = ui.whispers; eq(f.key, "Fresh"); eq(f.box:GetText() ~= "", true)
    eq(chats.Old1, nil); local n = 0; for _ in pairs(chats) do n = n + 1 end; eq(n, 25)
    eq(f.names[1].label.text_, "Fresh"); eq(f.names[11].shown, false)
end },
{ "a new user is told once that sharing now reaches the realm", function()
    local lines, old = {}, print; print = function(s) lines[#lines + 1] = s end
    boot({ db = { share = true } }); advance(15); boot({ db = LFGRadarDB }); advance(15); print = old; eq(#lines, 1)
end },
{ "the hidden channel's join and leave lines are kept out of chat", function()
    boot(); local filter = W.filters.CHAT_MSG_CHANNEL_NOTICE; eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", "4. LFGRadarNet", "", "", 0, 4, "LFGRadarNet"), true)
    eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", "2. Trade - City", "", "", 0, 2, "Trade - City"), false); eq(filter(nil, "CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", "5. MyLFGRadarNet", "", "", 0, 5, "MyLFGRadarNet"), false); eq(W.filters.CHAT_MSG_CHANNEL_LEAVE ~= nil, true)
end },
{ "settings from an older version are kept and completed", function()
    local core = boot({ db = { sound = false, mini = false }, char = { categoryID = 2, activityID = 2, roles = {} } })
    eq(core.db.sound, false); eq(core.char.activityID, 2); eq(core.db.everyLanguage, true); eq(next(core.char.hiddenClasses), nil)
end },
}
local failed = 0
local realPrint = print
for _, t in ipairs(tests) do
    local ok, err = xpcall(t[2], debug.traceback)
    print = realPrint
    print((ok and "ok    " or "FAIL  ") .. t[1]); if not ok then failed = failed + 1; print(err) end
end
print(("%d passed, %d failed"):format(#tests - failed, failed)); os.exit(failed == 0 and 0 or 1)
