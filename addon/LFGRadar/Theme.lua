local _, ns = ...
local Theme = {}
ns.Theme = Theme

local C = {
    shadow = { 0, 0, 0, .55 }, frame = { .055, .051, .047, .94 }, border = { .60, .49, .302, 1 },
    bodyTop = { .086, .078, .071, .95 }, bodyBottom = { .047, .043, .039, .95 },
    titleTop = { .180, .145, .106, .98 }, titleBottom = { .106, .086, .067, .98 },
    bevel = { 1, .91, .702, .12 }, goldRule = { .549, .447, .271, .75 },
    activityRule = { .20, .173, .133, .90 }, partyRule = { .349, .29, .196, .85 },
    statusRule = { .169, .145, .114, .90 }, well = { .035, .031, .027, .65 },
    activity = { .090, .082, .075, .92 }, activityHover = { .149, .129, .098, .98 },
    barPress = { .071, .063, .051, .98 }, party = { .086, .078, .067, .92 },
    partyHover = { .141, .125, .094, .96 }, status = { .067, .059, .051, .96 },
    needLeft = { .169, .133, .090, .95 }, needRight = { .102, .090, .075, .85 },
    accent = { .878, .694, .271, 1 }, gold = { 1, .82, 0, 1 },
    pill = { .102, .082, .055, .95 }, pillEdge = { .541, .431, .220, .90 },
    pillText = { 1, .91, .639, 1 }, filled = { .078, .075, .071, .85 },
    filledText = { .522, .498, .459, 1 }, check = { .486, .639, .486, 1 },
    filledPill = { .055, .051, .047, .90 }, filledEdge = { .220, .204, .180, .90 },
    zebra = { 1, 1, 1, .025 }, hoverLeft = { .878, .694, .271, .22 },
    hoverRight = { .878, .694, .271, .06 }, rowPress = { 1, .82, 0, .12 },
    primary = { .941, .902, .824, 1 }, class = { .659, .627, .573, 1 },
    level = { .902, .871, .784, 1 }, muted = { .612, .576, .514, 1 },
    partyFilled = { .498, .651, .498, 1 }, white = { 1, 1, 1, 1 },
    ok = { .478, .851, .478, 1 }, searching = { .439, .722, 1, 1 },
    stale = { 1, .627, .239, 1 }, paused = { 1, .627, .239, 1 },
    failed = { 1, .420, .420, 1 }, never = { 1, .82, 0, 1 },
    track = { 0, 0, 0, .35 }, thumb = { .549, .447, .271, .85 },
}
Theme.Color = C

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CHEVRON = "Interface\\ChatFrame\\ChatFrameExpandArrow"
local READY = "Interface\\RaidFrame\\ReadyCheck-"
Theme.Refresh = "Interface\\Buttons\\UI-RefreshButton"
Theme.Check = READY .. "Ready"
Theme.Star = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
Theme.Alert = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
local STATUS = { ok = Theme.Check, searching = Theme.Refresh, stale = Theme.Alert,
    failed = READY .. "NotReady", never = READY .. "Waiting" }
local ROLES = { TANK = "tank", HEALER = "heal", DAMAGER = "dps" }

-- LFG Radar's own look: its font (Liberation Sans, SIL OFL) and icons (drawn for LFG Radar, MIT) from media\.
-- Settings can turn it off; another addon that changed the game's fonts keeps its fonts.
local MEDIA = "Interface\\AddOns\\LFGRadar\\media\\"
local FONT = MEDIA .. "LiberationSans-Regular.ttf"
local OWN_ICONS = {}
for _, key in ipairs({ "groupfinder-icon-role-large-tank", "groupfinder-icon-role-large-heal", "groupfinder-icon-role-large-dps",
    "groupfinder-icon-emptyslot", "GossipGossipIcon", "UI-Group-LeaderIcon", "OptionsIcon-Brown", "UI-RefreshButton",
    "ChatFrameExpandArrow", "ReadyCheck-Ready", "ReadyCheck-NotReady", "ReadyCheck-Waiting", "UI-ChatIcon-Chat-Up",
    "UI-Dialog-Icon-AlertNew", "UI-RaidTargetingIcon_1" }) do OWN_ICONS[key] = true end
-- Locales whose letters the font has: Latin (with accents) and Cyrillic.
local FONT_LOCALES = { enUS = true, enGB = true, deDE = true, frFR = true, esES = true, esMX = true, ptBR = true, itIT = true, ruRU = true }

function Theme.OwnLook()
    local core = ns.Core
    return not (core and core.db and core.db.ownLook == false)
end

local function ownIcon(path)
    local key = type(path) == "string" and path:match("[^\\/]+$")
    return key and OWN_ICONS[key] and Theme.OwnLook() and MEDIA .. key .. ".tga" or nil
end

-- Our icon in place of the game's, for the textures LFG Radar draws.
function Theme.OwnIcons(tex)
    local setTexture, setAtlas = tex.SetTexture, tex.SetAtlas
    tex.SetTexture = function(self, path, ...) return setTexture(self, ownIcon(path) or path, ...) end
    tex.SetAtlas = function(self, atlas, ...)
        local own = ownIcon(atlas)
        if not own then return setAtlas(self, atlas, ...) end
        setTexture(self, own)
        self:SetTexCoord(0, 1, 0, 1)
        return true
    end
    return tex
end

local function fromBlizzard(file)
    return type(file) == "string" and file:gsub("/", "\\"):lower():find("^fonts\\") ~= nil
end

-- A copy of a game font template in our font, or the template itself when we should not change it.
Theme.fonts = {}
function Theme.FontObject(template)
    if not Theme.OwnLook() then return template end
    local made = Theme.fonts[template]
    if made ~= nil then return made or template end
    Theme.fonts[template] = false
    local base = _G[template]
    if type(base) ~= "table" or not base.GetFont or not CreateFont then return template end
    local file, height, flags = base:GetFont()
    if not fromBlizzard(file) or not height then return template end -- another addon picked this font: it wins
    local name = "LFGRadarFont_" .. template
    local font
    if CreateFontFamily and base.GetFontObjectForAlphabet then
        -- Our font for Latin and Cyrillic letters, the game's own for the others (Korean, Chinese).
        local members = {}
        for _, alphabet in ipairs({ "roman", "korean", "simplifiedchinese", "traditionalchinese", "russian" }) do
            local own = base:GetFontObjectForAlphabet(alphabet)
            local f, h, fl = file, height, flags
            if own and own.GetFont then f, h, fl = own:GetFont() end
            if alphabet == "roman" or alphabet == "russian" then f = FONT end
            if f then members[#members + 1] = { alphabet = alphabet, file = f, height = h or height, flags = fl or flags or "" } end
        end
        local ok, family = pcall(CreateFontFamily, name, members)
        font = ok and family or nil
    end
    if not font then
        if not FONT_LOCALES[GetLocale and GetLocale() or "enUS"] then return template end
        font = CreateFont(name)
        if not font:SetFont(FONT, height, flags or "") then return template end
    end
    if base.GetShadowOffset then font:SetShadowOffset(base:GetShadowOffset()) end
    if base.GetShadowColor then font:SetShadowColor(base:GetShadowColor()) end
    if base.GetTextColor then font:SetTextColor(base:GetTextColor()) end
    Theme.fonts[template] = name
    return name
end

function Theme.Texture(parent, layer, paint, sublevel)
    local tex = parent:CreateTexture(nil, layer, nil, sublevel)
    if paint then tex:SetColorTexture(unpack(paint)) end
    return tex
end

-- A tick box in the style of Apple's: a small rounded square, outlined when off; filled gold with a dark
-- tick when on, or a dark dash when only some of what it covers is on. Not colour alone: the mark says it.
function Theme.CheckBox(parent, size)
    size = size or 12
    local box = { kind = "check" }
    local function layer(name, sub, layerName)
        local tex = parent:CreateTexture(nil, layerName or "ARTWORK", nil, sub)
        tex:SetTexture(MEDIA .. name)
        tex:SetSize(size, size)
        return tex
    end
    box.ring = layer("check-ring", 0); box.ring:SetVertexColor(unpack(C.border))
    box.fill = layer("check-fill", 1); box.fill:SetVertexColor(unpack(C.gold))
    box.mark = layer("check-mark", 2, "OVERLAY"); box.mark:SetVertexColor(.08, .06, .03, 1)
    box.dash = layer("check-dash", 2, "OVERLAY"); box.dash:SetVertexColor(.08, .06, .03, 1)
    for _, key in ipairs({ "fill", "mark", "dash" }) do box[key]:SetPoint("CENTER", box.ring, "CENTER") end
    function box:SetPoint(...) self.ring:ClearAllPoints(); self.ring:SetPoint(...) end
    function box:SetShown(on)
        self.shown = on
        self.ring:SetShown(on); if not on then self.fill:Hide(); self.mark:Hide(); self.dash:Hide() end
    end
    -- state: true, false or "some"
    function box:SetState(state)
        local on, some = state == true, state == "some"
        local tick = Theme.Look().tick
        local lit = on or some
        self.ring:SetShown(not lit or tick[1] ~= nil)
        self.ring:SetVertexColor(unpack(lit and tick[1] or C.border))
        self.fill:SetShown(lit and tick[2] ~= nil)
        if tick[2] then self.fill:SetVertexColor(unpack(tick[2])) end
        self.mark:SetShown(on); self.mark:SetVertexColor(unpack(tick[3]))
        self.dash:SetShown(some); self.dash:SetVertexColor(unpack(tick[3]))
    end
    box:SetState(false)
    return box
end

-- An on/off switch, as Apple uses for a setting that changes what you see rather than what you pick:
-- a gold track with the knob right when on, a dark track with the knob left when off.
function Theme.Switch(parent, width, height)
    width, height = width or 22, height or 12
    local sw = { kind = "switch" }
    sw.track = parent:CreateTexture(nil, "ARTWORK", nil, 0)
    sw.track:SetTexture(MEDIA .. "switch-track"); sw.track:SetSize(width, height)
    sw.knob = parent:CreateTexture(nil, "OVERLAY", nil, 1)
    sw.knob:SetTexture(MEDIA .. "switch-knob"); sw.knob:SetSize(height - 2, height - 2)
    function sw:SetPoint(...) self.track:ClearAllPoints(); self.track:SetPoint(...) end
    function sw:SetShown(on) self.track:SetShown(on); self.knob:SetShown(on) end
    function sw:SetState(on)
        self.on = on and true or false
        self.track:SetVertexColor(unpack(on and Theme.Look().track or { .33, .29, .24, 1 }))
        self.knob:SetVertexColor(unpack(on and { 1, .98, .92, 1 } or C.primary))
        self.knob:ClearAllPoints()
        self.knob:SetPoint(on and "RIGHT" or "LEFT", self.track, on and "RIGHT" or "LEFT", on and -1 or 1, 0)
    end
    sw:SetState(false)
    return sw
end

function Theme.Gradient(tex, direction, first, last)
    tex:SetTexture(WHITE)
    tex:SetGradient(direction, CreateColor(unpack(first)), CreateColor(unpack(last)))
end

function Theme.Solid(tex, ...)
    tex:SetVertexColor(1, 1, 1, 1)
    tex:SetColorTexture(...)
end

function Theme.Inset(region, parent, n)
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", n, -n)
    region:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -n, n)
end

function Theme.Fill(parent, layer, color, sublevel)
    local tex = Theme.Texture(parent, layer, color, sublevel)
    tex:SetAllPoints()
    return tex
end

function Theme.Rule(parent, point, color, height)
    local tex = Theme.Texture(parent, "BORDER", color, 2)
    tex:SetHeight(height or 1)
    tex:SetPoint(point .. "LEFT")
    tex:SetPoint(point .. "RIGHT")
    return tex
end

function Theme.Bar(parent, point, color, width, height, x)
    local tex = Theme.Texture(parent, "ARTWORK", color, 2)
    tex:SetSize(width, height)
    tex:SetPoint(point, x, 0)
    return tex
end

function Theme.Font(parent, font, color, justify)
    local text = parent:CreateFontString(nil, "OVERLAY", Theme.FontObject(font or "GameFontHighlightSmall"))
    text:SetTextColor(unpack(color or C.primary))
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    text:SetMaxLines(1)
    return text
end

function Theme.Icon(parent, size, path, crop)
    local tex = Theme.OwnIcons(Theme.Texture(parent, "ARTWORK"))
    tex:SetSize(size, size)
    if path then tex:SetTexture(path) end
    if crop then tex:SetTexCoord(.08, .92, .08, .92) end
    return tex
end

function Theme.SetRole(icon, role, muted)
    if role == "GROUPS" then
        icon:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
        icon:SetTexCoord(0, 1, 0, 1)
    elseif role == "CHAT" then
        icon:SetTexture("Interface\\GossipFrame\\GossipGossipIcon")
        icon:SetTexCoord(0, 1, 0, 1)
    elseif role == "EMPTY" then
        icon:SetAtlas("groupfinder-icon-emptyslot")
    elseif role == "UNKNOWN" then
        icon:SetTexture(STATUS.never)
        icon:SetTexCoord(.08, .92, .08, .92)
    else
        icon:SetAtlas("groupfinder-icon-role-large-" .. ROLES[role])
    end
    icon:SetDesaturated(muted)
    icon:SetAlpha(muted and .55 or 1)
end

function Theme.Chevron(parent, size, color)
    local tex = Theme.Icon(parent, size, CHEVRON)
    tex:SetVertexColor(unpack(color))
    return tex
end

-- A rounded rectangle of any size, from one texture cut in nine: the corners keep their curve, the
-- edges and middle stretch. radius in pixels; inset moves it in (or out, when negative) from parent's edges.
local SLICE = .25 -- the corner's share of the texture (16 of 64 pixels)
function Theme.Rounded(parent, layer, sublevel, file, radius, inset)
    local r = { pieces = {} }
    inset = inset or 0
    local a, b = SLICE, 1 - SLICE
    local function piece(l, rr, top, bottom)
        local tex = parent:CreateTexture(nil, layer, nil, sublevel)
        tex:SetTexture(MEDIA .. file)
        tex:SetTexCoord(l, rr, top, bottom)
        r.pieces[#r.pieces + 1] = tex
        return tex
    end
    local tl, tr = piece(0, a, 0, a), piece(b, 1, 0, a)
    local bl, br = piece(0, a, b, 1), piece(b, 1, b, 1)
    for _, c in ipairs({ tl, tr, bl, br }) do c:SetSize(radius, radius) end
    tl:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
    tr:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset)
    bl:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset)
    br:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
    local top = piece(a, b, 0, a); top:SetPoint("TOPLEFT", tl, "TOPRIGHT"); top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    local bottom = piece(a, b, b, 1); bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT"); bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    local left = piece(0, a, a, b); left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    local right = piece(b, 1, a, b); right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT"); right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    local middle = piece(a, b, a, b); middle:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT"); middle:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
    function r:SetColor(...) for _, p in ipairs(self.pieces) do p:SetVertexColor(...) end end
    function r:SetShown(on) for _, p in ipairs(self.pieces) do p:SetShown(on) end end
    return r
end

-- A capsule (fully rounded ends) of any width, from the switch track cut in three: Apple's button shape.
function Theme.Capsule(parent, layer, sublevel, file)
    local c = { pieces = {} }
    local cuts = { { 0, .25 }, { .25, .75 }, { .75, 1 } }
    for i = 1, 3 do
        local tex = parent:CreateTexture(nil, layer, nil, sublevel)
        tex:SetTexture(MEDIA .. (file or "switch-track"))
        tex:SetTexCoord(cuts[i][1], cuts[i][2], 0, 1)
        c.pieces[i] = tex
    end
    local left, mid, right = c.pieces[1], c.pieces[2], c.pieces[3]
    local function fit()
        local h = parent:GetHeight() or 0
        local cap = h / 2
        left:SetSize(cap, h); right:SetSize(cap, h)
    end
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT")
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT")
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT"); mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    fit()
    if parent.HookScript then parent:HookScript("OnSizeChanged", fit) end
    c.Fit = fit
    function c:SetColor(...) for _, p in ipairs(self.pieces) do p:SetVertexColor(...) end end
    function c:SetShown(on) for _, p in ipairs(self.pieces) do p:SetShown(on) end end
    return c
end

-- A window in Apple's manner: rounded corners, a dark panel, a soft shadow and a fine light edge.
local RADIUS = 10
function Theme.Window(frame)
    if frame.SetBackdrop then frame:SetBackdrop(nil) end
    local shadow = Theme.Rounded(frame, "BACKGROUND", -8, "round-fill", RADIUS + 3, -3)
    shadow:SetColor(0, 0, 0, .45)
    local panel = Theme.Rounded(frame, "BACKGROUND", -7, "round-fill", RADIUS, 0)
    panel:SetColor(unpack(C.frame))
    frame.panel = panel
    local edgeHolder = CreateFrame("Frame", nil, frame)
    edgeHolder:SetAllPoints()
    edgeHolder:SetFrameLevel(frame:GetFrameLevel() + 10)
    edgeHolder:EnableMouse(false)
    local edge = Theme.Rounded(edgeHolder, "OVERLAY", 7, "round-ring", RADIUS, 0)
    edge:SetColor(C.border[1], C.border[2], C.border[3], .55)
    -- callers that colour the window's backdrop colour the panel instead
    frame.SetBackdropColor = function(self, ...) self.backdropColor = { ... }; panel:SetColor(...) end
end

-- The look of the main button and of what is ticked or on. Three calm choices, none dark-on-bright:
--   tinted: a soft gold wash with gold text, as Apple's tinted buttons
--   edged:  a dark button with gold text and a thin gold edge (the default)
--   deep:   a deep amber fill with white text
-- Each state: { fill, text, edge or nil }. Tick: { ring, fill, mark } when on.
local GOLD_TEXT = { 1, .86, .42, 1 }
Theme.Looks = {
    tinted = {
        normal = { { 1, .82, .25, .20 }, GOLD_TEXT }, hover = { { 1, .82, .25, .30 }, { 1, .93, .66, 1 } },
        down = { { 1, .82, .25, .13 }, GOLD_TEXT }, glow = { 1, .82, .25, .35 },
        tick = { { 1, .82, .25, .9 }, { 1, .82, .25, .22 }, GOLD_TEXT }, track = { 1, .82, .25, .45 },
    },
    edged = {
        normal = { { 1, .82, .25, .05 }, GOLD_TEXT, { 1, .82, .25, .70 } }, hover = { { 1, .82, .25, .12 }, { 1, .93, .66, 1 }, { 1, .86, .4, 1 } },
        down = { { 1, .82, .25, .02 }, GOLD_TEXT, { 1, .82, .25, .5 } }, glow = { 1, .82, .25, .25 },
        tick = { { 1, .82, .25, .9 }, nil, GOLD_TEXT }, track = { 1, .82, .25, .30 },
    },
    deep = {
        normal = { { .56, .39, .09, 1 }, { 1, .97, .90, 1 } }, hover = { { .64, .45, .12, 1 }, C.white },
        down = { { .47, .32, .07, 1 }, { 1, .97, .90, 1 } }, glow = { .80, .58, .18, .45 },
        tick = { nil, { .56, .39, .09, 1 }, { 1, .97, .90, 1 } }, track = { .56, .39, .09, 1 },
    },
}
Theme.look = "edged"
-- /radar look tinted|edged|deep picks one (kept per account), to try them in the game
function Theme.Look()
    local core = ns.Core
    local name = core and core.db and core.db.buttonLook or Theme.look
    return Theme.Looks[name] or Theme.Looks.edged
end

-- Buttons as Apple draws them: a capsule. The main action is filled gold with dark text; others are a
-- quiet light tint with light text. { fill colour, icon and text colour } per state.
local primary = setmetatable({ disabled = { { 1, 1, 1, .06 }, { .50, .47, .42, 1 } } },
    { __index = function(_, state) return Theme.Look()[state] end })
local secondary = {
    normal = { { 1, 1, 1, .09 }, { .941, .902, .824, 1 } },
    hover = { { 1, 1, 1, .16 }, C.white },
    down = { { 1, 1, 1, .05 }, { .85, .80, .72, 1 } },
    disabled = { { 1, 1, 1, .04 }, { .45, .42, .38, 1 } },
}

function Theme.HitStates(button, update)
    button:SetScript("OnEnter", function() button.hovered = true; update(button) end)
    button:SetScript("OnLeave", function()
        button.hovered, button.pressed = false, false
        update(button)
    end)
    button:SetScript("OnMouseDown", function(_, mouse)
        if mouse == "LeftButton" then button.pressed = true; update(button) end
    end)
    button:SetScript("OnMouseUp", function() button.pressed = false; update(button) end)
    button:SetScript("OnHide", function()
        button.hovered, button.pressed = false, false
        update(button)
    end)
end

function Theme.PlaceContent(content, button, x, y)
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", button, "TOPLEFT", x, y)
    content:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", x, y)
end

function Theme.Chrome(parent, width, height, isPrimary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.shape = Theme.Capsule(button, "BACKGROUND")
    button.edge = Theme.Capsule(button, "BORDER", 0, "pill-ring")
    button.content = CreateFrame("Frame", nil, button)
    local styles = isPrimary and primary or secondary
    button.Paint = function(self)
        local down = self.pressed and not self.inactive
        local style = styles[self.inactive and "disabled" or down and "down" or self.hovered and "hover" or "normal"]
        self.shape:Fit(); self.shape:SetColor(unpack(style[1]))
        self.edge:Fit(); self.edge:SetShown(style[3] ~= nil)
        if style[3] then self.edge:SetColor(unpack(style[3])) end
        -- no dark shadow under text on a filled button: it blurs the letters
        if self.label and isPrimary then self.label:SetShadowOffset(0, 0) end
        Theme.PlaceContent(self.content, self, down and 1 or 0, down and -1 or 0)
        if self.icon then self.icon:SetVertexColor(unpack(self.iconTint or style[2])) end
        if self.label then self.label:SetTextColor(unpack(style[2])) end
        for _, piece in ipairs(self.glyph or {}) do piece:SetColorTexture(unpack(style[2])) end
    end
    Theme.HitStates(button, button.Paint)
    button:Paint()
    return button
end

function Theme.WindowGlyph(parent, width, height)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, height)
    local top = Theme.Rule(box, "TOP", nil, 2)
    local bottom = Theme.Rule(box, "BOTTOM")
    local left = Theme.Bar(box, "LEFT", nil, 1, height - 3, 0)
    local right = Theme.Bar(box, "RIGHT", nil, 1, height - 3, 0)
    left:SetPoint("LEFT", 0, -.5)
    right:SetPoint("RIGHT", 0, -.5)
    return box, { top, bottom, left, right }
end

function Theme.Spin(icon)
    local spin = icon:CreateAnimationGroup()
    spin:SetLooping("REPEAT")
    local rotation = spin:CreateAnimation("Rotation")
    rotation:SetDegrees(-360)
    rotation:SetDuration(1.4)
    return spin
end

function Theme.SetSpinning(spin, active)
    if active and not spin:IsPlaying() then spin:Play()
    elseif not active and spin:IsPlaying() then spin:Stop() end
end

function Theme.StatusIcon(parent, size)
    local badge = CreateFrame("Frame", nil, parent)
    badge:SetSize(size, size)
    badge.icon = Theme.Icon(badge, size)
    badge.icon:SetAllPoints()
    local bar = size * .2
    badge.pauseLeft = Theme.Bar(badge, "CENTER", C.paused, bar, size * .7, -bar)
    badge.pauseRight = Theme.Bar(badge, "CENTER", C.paused, bar, size * .7, bar)
    return badge
end

function Theme.SetStatus(badge, state)
    local paused = state == "paused"
    badge.icon:SetShown(not paused)
    badge.pauseLeft:SetShown(paused)
    badge.pauseRight:SetShown(paused)
    if not paused and state ~= badge.state then
        badge.icon:SetTexture(STATUS[state])
        if state == "searching" then
            badge.icon:SetTexCoord(0, 1, 0, 1)
        else
            badge.icon:SetTexCoord(.08, .92, .08, .92)
        end
        badge.icon:SetVertexColor(unpack(C[state]))
    end
    badge.state = state
end

function Theme.Flash(frame, pill)
    local overlay = CreateFrame("Frame", nil, frame)
    overlay:SetFrameLevel(frame:GetFrameLevel() + 12)
    if pill then
        -- on a button: a soft wash and a thin edge in the button's own pill shape, a little outside it
        Theme.Inset(overlay, frame, -2)
        Theme.Capsule(overlay, "BACKGROUND", 0):SetColor(unpack(Theme.Look().glow))
        Theme.Capsule(overlay, "BORDER", 0, "pill-ring"):SetColor(1, .86, .4, .85)
    else
        Theme.Inset(overlay, frame, 3)
    end
    local wash = Theme.Fill(overlay, "BACKGROUND")
    Theme.Gradient(wash, "VERTICAL", { 1, .82, 0, .06 }, { 1, .82, 0, .30 })
    wash:SetShown(not pill)
    for _, point in ipairs(pill and {} or { "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local rim
        if point == "TOP" or point == "BOTTOM" then
            rim = Theme.Rule(overlay, point, C.gold, 3)
        else
            rim = Theme.Texture(overlay, "BORDER", C.gold)
            rim:SetWidth(3)
            rim:SetPoint("TOP" .. point, 0, -3)
            rim:SetPoint("BOTTOM" .. point, 0, 3)
        end
        rim:SetBlendMode("ADD")
        rim:SetAlpha(.85)
    end
    overlay:Hide()
    local flash = overlay:CreateAnimationGroup()
    for i = 1, 6 do
        local up = i % 2 == 1
        local fade = flash:CreateAnimation("Alpha")
        fade:SetFromAlpha(up and 0 or 1)
        fade:SetToAlpha(up and 1 or 0)
        fade:SetDuration(up and .12 or .38)
        fade:SetSmoothing(up and "OUT" or "IN")
        fade:SetOrder(i)
    end
    flash:SetScript("OnStop", function() overlay:Hide() end)
    flash:SetScript("OnFinished", function() overlay:Hide() end)
    frame:HookScript("OnHide", function()
        flash:Stop()
        overlay:Hide()
    end)
    return flash, overlay
end
