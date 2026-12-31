-- Records FrameXML layout calls. Rectangles use UIParent units with y increasing upwards.
local Regions = {}
local methods = {}
local POINT = {
    TOPLEFT = {0, 1}, TOP = {.5, 1}, TOPRIGHT = {1, 1},
    LEFT = {0, .5}, CENTER = {.5, .5}, RIGHT = {1, .5},
    BOTTOMLEFT = {0, 0}, BOTTOM = {.5, 0}, BOTTOMRIGHT = {1, 0},
}

function Regions.fontSize(region)
    return region.font == "GameFontNormal" and 12 or 10
end

-- Arial-compatible advances in thousandths of an em for the preview font.
local advances = {}
for width, letters in pairs({
    [191] = "'",
    [222] = "ijl",
    [260] = "|",
    [278] = " !,./:;Ift",
    [333] = "()-[]r",
    [355] = '"',
    [389] = "*",
    [469] = "^",
    [500] = "Jcksvxyz",
    [556] = "#$0123456789?Labdeghnopqu_",
    [584] = "+<=>~",
    [611] = "FTZ",
    [667] = "ABEKPSVXY",
    [722] = "CDHNRUw",
    [778] = "GOQ",
    [833] = "Mm",
    [889] = "%",
    [944] = "W",
    [1015] = "@",
}) do
    for ch in letters:gmatch(".") do advances[ch] = width end
end

function Regions.textWidth(value, size)
    local width = 0
    for ch in tostring(value or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        width = width + (advances[ch] or (ch == "…" and 1000 or 600))
    end
    return width * size / 1000
end

local function axis(points, size)
    local first = points[1]
    if not first then return 0, size end
    for i = 2, #points do
        local other = points[i]
        if first.factor ~= other.factor then
            size = (other.value - first.value) / (other.factor - first.factor)
            break
        end
    end
    return first.value - first.factor * size, size
end

function methods:SetToplevel(on) self.toplevel = on end
function methods:GetBottom() local _, b = Regions.rect(self, {}); return b end
function methods:GetRight() local l, _, w = Regions.rect(self, {}); return l + w end
function methods:Raise() self.raised = (self.raised or 0) + 1 end
function methods:GetEffectiveScale()
    return (self.scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1)
end

function Regions.rect(region, cache)
    cache = cache or {}
    if cache[region] then return unpack(cache[region]) end
    local scale = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local width, height = region.w, region.h
    if region.kind == "FontString" then
        width = width or Regions.textWidth(region.text_, Regions.fontSize(region))
        height = height or Regions.fontSize(region) + 2
    end
    width, height = (width or 0) * scale, (height or 0) * scale
    local xs, ys = {}, {}
    for _, point in ipairs(region.points) do
        local relative = point[2]
        local x, y, w, h = Regions.rect(relative, cache)
        local target, source = POINT[point[3]], POINT[point[1]]
        xs[#xs + 1] = { factor = source[1], value = x + w * target[1] + point[4] * scale }
        ys[#ys + 1] = { factor = source[2], value = y + h * target[2] + point[5] * scale }
    end
    local x, w = axis(xs, width)
    local y, h = axis(ys, height)
    x, y = region.left and region.left * scale or x, region.top and region.top * scale - h or y
    cache[region] = { x, y, w, h }
    return x, y, w, h
end

function methods:GetLeft()
    local x = Regions.rect(self)
    return x / (self:GetEffectiveScale() / UIParent:GetEffectiveScale())
end

function methods:GetTop()
    local _, y, _, h = Regions.rect(self)
    return (y + h) / (self:GetEffectiveScale() / UIParent:GetEffectiveScale())
end

function methods:GetWidth()
    local _, _, w = Regions.rect(self)
    return w / (self:GetEffectiveScale() / UIParent:GetEffectiveScale())
end

function methods:GetHeight()
    local _, _, _, h = Regions.rect(self)
    return h / (self:GetEffectiveScale() / UIParent:GetEffectiveScale())
end

function methods:SetPoint(point, relative, target, x, y)
    if type(relative) == "number" then
        x, y, relative, target = relative, target, self.parent, point
    end
    local anchor = { point, relative or self.parent, target or point, x or 0, y or 0 }
    self.point = anchor
    for i, previous in ipairs(self.points) do
        if previous[1] == point then self.points[i] = anchor; return end
    end
    self.points[#self.points + 1] = anchor
end

function methods:IsMouseOver() return self.mouseOver and true or false end
function methods:GetNumPoints() return #self.points end
function methods:GetPoint(i)
    local p = self.points[i or 1]
    if p then return p[1], p[2], p[3], p[4], p[5] end
end
function methods:GetParent() return self.parent end
function methods:SetParent(parent)
    local old = self.parent
    if old then for i, c in ipairs(old.children) do if c == self then table.remove(old.children, i); break end end end
    self.parent = parent
    if parent then parent.children[#parent.children + 1] = self end
end
function methods:GetFrameStrata() return self.strata or "MEDIUM" end
function methods:IsEnabled() return self.enabled ~= false end

function methods:ClearAllPoints()
    self.left, self.top, self.point, self.points = nil, nil, nil, {}
end

function methods:SetAllPoints(relative)
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", relative)
    self:SetPoint("BOTTOMRIGHT", relative)
end

function methods:SetSize(w, h)
    local changed = self.w ~= w or self.h ~= h
    self.w, self.h = w, h
    if changed then self:Trigger("OnSizeChanged", w, h) end
end

function methods:SetWidth(w) self:SetSize(w, self.h) end
function methods:SetHeight(h) self:SetSize(self.w, h) end

function methods:SetScript(event, callback) self.scripts[event] = callback end

function methods:HookScript(event, callback)
    local previous = self.hooks[event]
    self.hooks[event] = previous and function(...)
        previous(...)
        callback(...)
    end or callback
end

function methods:Trigger(event, ...)
    if self.scripts[event] then self.scripts[event](self, ...) end
    if self.hooks[event] then self.hooks[event](self, ...) end
end

function methods:IsVisible()
    return self.shown and (not self.parent or self.parent:IsVisible())
end

local function visibilityChanged(region, event)
    region:Trigger(event)
    for _, child in ipairs(region.children) do
        if child.shown then visibilityChanged(child, event) end
    end
end

function methods:SetShown(v)
    local wasVisible = self:IsVisible()
    self.shown = not not v
    local visible = self:IsVisible()
    if wasVisible ~= visible then visibilityChanged(self, visible and "OnShow" or "OnHide") end
end

function methods:Show() self:SetShown(true) end
function methods:Hide() self:SetShown(false) end
function methods:IsShown() return self.shown end
function methods:GetFrameLevel() return self.frameLevel or (self.parent and self.parent:GetFrameLevel() + 1 or 0) end

function methods:SetColorTexture(...)
    self.color, self.texture, self.atlas = { ... }, nil, nil
end

function methods:SetTexture(path)
    self.color, self.texture, self.atlas = nil, path, nil
end

function methods:SetAtlas(atlas)
    self.color, self.texture, self.atlas = nil, nil, atlas
end

function methods:SetGradient(direction, first, last)
    self.gradient = { direction, first, last }
    self.vertexColor = nil
end

function methods:SetVertexColor(...)
    self.vertexColor = { ... }
    self.gradient = nil
end

function methods:SetDrawLayer(layer, sublevel)
    self.layer, self.sublevel = layer, sublevel
end

function methods:CreateFontString(name, layer, font)
    local region = Regions.new(self.world, "FontString", name, self)
    region.layer, region.font = layer, font
    return region
end

function methods:CreateTexture(name, layer, _, sublevel)
    local region = Regions.new(self.world, "Texture", name, self)
    region.layer, region.sublevel = layer, sublevel
    return region
end

function methods:CreateAnimationGroup()
    return Regions.new(self.world, "AnimationGroup", nil, self)
end

function methods:CreateAnimation(kind)
    local animation = Regions.new(self.world, "Animation", nil, self)
    if kind == "Alpha" then self.isFlash = true end
    return animation
end

function methods:Play()
    self.playing = true
    if self.isFlash then self.world.flashes = self.world.flashes + 1 end
    self:Trigger("OnPlay")
end

function methods:Stop()
    if self.playing then
        self.playing = false
        self:Trigger("OnStop")
    end
end

function methods:IsPlaying() return self.playing == true end
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving = false end
function methods:SetOwner(owner) self.owner, self.lines_ = owner, {} end
function methods:IsOwned(owner) return self.shown and self.owner == owner end
function methods:AddLine(...) self.lines_[#self.lines_ + 1] = {...} end
function methods:AddDoubleLine(left, right, ...) self.lines_[#self.lines_ + 1] = { left .. " | " .. right, ... } end
function methods:RegisterEvent(event) self.world.events[event] = self end
function methods:UnregisterEvent(event) self.world.events[event] = nil end

local properties = {
    SetAlpha = "alpha", SetBackdrop = "backdrop", SetBackdropColor = "backdropColor",
    SetBackdropBorderColor = "backdropBorder", SetBlendMode = "blend", SetDesaturated = "desaturated",
    SetEnabled = "enabled", SetMultiLine = "multiLine", SetFrameLevel = "frameLevel", SetJustifyH = "justify", SetMaxLines = "maxLines",
    SetRotation = "rotation", SetScale = "scale", SetTexCoord = "coords", SetText = "text_",
    SetTextColor = "textColor", SetShadowOffset = "shadowOffset", SetWordWrap = "wordWrap", EnableMouse = "mouseEnabled",
    RegisterForClicks = "clicks", RegisterForDrag = "drags", SetResizable = "resizable",
}
for method, field in pairs(properties) do
    methods[method] = function(self, ...)
        self[field] = select("#", ...) > 1 and { ... } or (...)
        if method == "SetText" then self[field] = (...) end
    end
end

local noop = function() end
for _, name in ipairs({
    "EnableMouseWheel", "SetClampedToScreen", "SetDegrees", "SetDuration",
    "SetFromAlpha", "SetLooping", "SetMotionScriptsWhileDisabled", "SetMovable", "SetOrder",
    "SetResizeBounds", "SetSmoothing", "SetToAlpha", "StartSizing", "SetFrameStrata", "SetFrameLevel", "SetHighlightTexture", "SetAutoFocus", "SetFontObject", "HighlightText", "SetFocus", "SetScrollChild", "HasFocus",
    "SetFading", "ScrollUp", "ScrollDown", "ScrollToBottom", "SetMaxLetters", "ClearFocus",
}) do methods[name] = noop end

function methods:Clear() self.messages = {} end
function methods:AddMessage(text) self.messages = self.messages or {}; self.messages[#self.messages + 1] = text end
function methods:GetText() return self.text_ end
function methods:GetStringHeight()
    local lines, width = 0, self.w or self.width
    for line in (tostring(self.text_ or "") .. "\n"):gmatch("([^\n]*)\n") do
        lines = lines + ((width and width > 0) and math.max(1, math.ceil(#line * 6.5 / width)) or 1) -- about 6.5 pixels a letter
    end
    return 14 * lines
end

function methods:GetCenter()
    return self:GetLeft() + self:GetWidth() / 2, self:GetTop() - self:GetHeight() / 2
end

function Regions.new(world, kind, name, parent, template)
    local obj = setmetatable({
        kind = kind or "Frame", name = name, parent = parent, world = world, template = template,
        shown = true, scripts = {}, hooks = {}, points = {}, children = {}, id = #world.objects + 1,
    }, { __index = methods })
    world.objects[obj.id] = obj
    if parent then parent.children[#parent.children + 1] = obj end
    return obj
end

return Regions
