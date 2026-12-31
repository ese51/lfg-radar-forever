-- Offline FrameXML preview. Usage: luajit tests/render.lua out.html
local client = dofile("tests/client.lua")
local Regions = dofile("tests/regions.lua")
local output = assert(io.open(assert(arg[1], "Usage: luajit tests/render.lua out.html"), "w"))
local function write(...) output:write(...) end

local function escape(value)
    return (tostring(value):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function color(rgba, gray, opacity)
    local r, g, b = rgba[1], rgba[2], rgba[3]
    if gray then r = .2126 * r + .7152 * g + .0722 * b; g, b = r, r end
    return ("rgba(%d,%d,%d,%g)"):format(r * 255 + .5, g * 255 + .5, b * 255 + .5, (rgba[4] or 1) * (opacity or 1))
end

local WHITE = { 1, 1, 1, 1 }
local function tint(base, vertex, gray)
    return color({ base[1] * vertex[1], base[2] * vertex[2], base[3] * vertex[3],
        (base[4] or 1) * (vertex[4] or 1) }, gray)
end

local function rect(x, y, w, h, fill, extra)
    write(('<rect x="%.3f" y="%.3f" width="%.3f" height="%.3f" fill="%s"%s/>')
        :format(x, y, math.max(0, w), math.max(0, h), fill, extra or ""))
end

-- Only the shapes inside individual stock assets are drawn by hand.
-- Their bounds, position, rotation, tint and desaturation come from the mock Texture.
local assets = {
    ["groupfinder-icon-role-large-tank"] = { {.49, .74, .98}, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M8 1.7 13.5 3.7v4.1c0 3.4-2.5 5.6-5.5 6.7-3-1.1-5.5-3.3-5.5-6.7V3.7z"/> <path fill="#2680e6" d="M8 1.7 13.5 3.7v4.1c0 3.4-2.5 5.6-5.5 6.7-3-1.1-5.5-3.3-5.5-6.7V3.7z"/> <path fill="#66bfff" d="M8 1.7 2.5 3.7v4.1c0 3.4 2.5 5.6 5.5 6.7z"/> <path fill="#b8e4ff" d="M8 1.7 2.5 3.7v1.7L8 3.4z"/>]] },
    ["groupfinder-icon-role-large-heal"] = { {.48, .88, .53}, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M5.6 1.8h4.8v3.8h3.8v4.8h-3.8v3.8H5.6v-3.8H1.8V5.6h3.8z"/> <path fill="#30d96b" d="M5.6 1.8h4.8v3.8h3.8v4.8h-3.8v3.8H5.6v-3.8H1.8V5.6h3.8z"/> <path fill="#9cf7ba" d="M5.6 1.8h4.8v1.6H5.6zM1.8 5.6h3.8v1.5H1.8zm8.6 0h3.8v1.5h-3.8z"/> <path fill="#20ab50" d="M5.6 12.8h4.8v1.4H5.6zM1.8 9.1h3.8v1.3H1.8zm8.6 0h3.8v1.3h-3.8z"/>]] },
    ["groupfinder-icon-role-large-dps"] = { {.93, .44, .37}, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M14.1 1.9 12.7 6.3 8.1 10.9l1.3 1.3-1.3 1.3-2.2-2.2-2.4 2.4-1.2-1.2 2.4-2.4-2.2-2.2 1.3-1.3 1.3 1.3 4.6-4.6z"/> <path fill="#ff4d45" d="M14.1 1.9 12.7 6.3 7.5 11.5 4.5 8.5 9.7 3.3z"/> <path fill="#ffb0a8" d="M14.1 1.9 9.7 3.3 4.5 8.5 6 10z"/> <path fill="#ffd24c" d="M3.6 6.4 9.6 12.4 8.2 13.8 2.2 7.8z"/> <path fill="#d9322b" d="M5.2 9.5 2.4 12.3 3.7 13.6 6.5 10.8z"/> <circle cx="2.5" cy="13.5" r="1.25" fill="#ffd24c"/>]] },
    ["groupfinder-icon-emptyslot"] = { {.55, .5, .42}, [[<circle cx="8" cy="8" r="5.5" fill="none" stroke="currentColor" stroke-width="1.5" stroke-dasharray="2.5 2"/>]] },
    ["GossipGossipIcon"] = { {1, .95, .8}, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M2.6 2.4h10.8a1 1 0 0 1 1 1v6.2a1 1 0 0 1-1 1H6.6l-3.4 3.3v-3.3h-.6a1 1 0 0 1-1-1V3.4a1 1 0 0 1 1-1z"/> <path fill="#fff3d6" d="M2.6 2.4h10.8a1 1 0 0 1 1 1v6.2a1 1 0 0 1-1 1H6.6l-3.4 3.3v-3.3h-.6a1 1 0 0 1-1-1V3.4a1 1 0 0 1 1-1z"/> <path fill="#d6c29a" d="M1.6 8.3h12.8v1.3a1 1 0 0 1-1 1H6.6l-3.4 3.3v-3.3h-.6a1 1 0 0 1-1-1z"/> <circle cx="5.2" cy="6.2" r="1" fill="#4f3e24"/> <circle cx="8" cy="6.2" r="1" fill="#4f3e24"/> <circle cx="10.8" cy="6.2" r="1" fill="#4f3e24"/>]] },
    ["UI-Group-LeaderIcon"] = { {1, .8, .25}, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M2.2 13 1.7 4.6l3.7 3.2L8 2.6l2.6 5.2 3.7-3.2-.5 8.4z"/> <path fill="#ffd014" d="M2.2 13 1.7 4.6l3.7 3.2L8 2.6l2.6 5.2 3.7-3.2-.5 8.4z"/> <path fill="#fff39e" d="M2.2 13 1.7 4.6l3.7 3.2L8 2.6v10.4z"/> <rect x="2.4" y="10.7" width="11.2" height="2.3" fill="#d99409"/> <circle cx="8" cy="11.8" r="1" fill="#ff4d45"/>]] },
    ["play-learning"] = { WHITE, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M1.8 3.6c2.2-.7 4.4-.5 6.2.8 1.8-1.3 4-1.5 6.2-.8v8.9c-2.2-.7-4.4-.5-6.2.8-1.8-1.3-4-1.5-6.2-.8z"/> <path fill="#42ccff" d="M1.8 3.6c2.2-.7 4.4-.5 6.2.8v8.9c-1.8-1.3-4-1.5-6.2-.8z"/> <path fill="#b5ecff" d="M2.6 4.4c1.6-.4 3.4-.2 4.8.7v6.6c-1.4-.9-3.2-1.1-4.8-.7z"/> <path fill="#1e95d1" d="M14.2 3.6c-2.2-.7-4.4-.5-6.2.8v8.9c1.8-1.3 4-1.5 6.2-.8z"/> <path fill="#66d6ff" d="M13.4 4.4c-1.6-.4-3.4-.2-4.8.7v6.6c1.4-.9 3.2-1.1 4.8-.7z"/> <path fill="none" stroke="#156696" stroke-width=".9" d="M8 4.4v8.9M3.6 6.6l2.8.5M3.6 8.8l2.8.5M12.4 6.6l-2.8.5M12.4 8.8l-2.8.5"/>]] },
    ["play-relaxed"] = { WHITE, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M8 1.7c2.7 2.5 3.8 4.6 3.8 6.5 0 1.4-.6 2.5-1.6 3.1l3.6.9-.5 1.8L8 12.7 2.7 14l-.5-1.8 3.6-.9c-1-.6-1.6-1.7-1.6-3.1 0-1.9 1.1-4 3.8-6.5z"/> <path fill="#a66838" d="M2.3 12.2 13.2 9.8l.5 1.7-10.9 2.4z"/> <path fill="#cf8a51" d="M2.8 9.8 13.7 12.2l-.5 1.7-10.9-2.4z"/> <path fill="#ff8c24" d="M8 1.7c2.7 2.5 3.8 4.6 3.8 6.5a3.8 3.5 0 0 1-7.6 0c0-1.9 1.1-4 3.8-6.5z"/> <path fill="#ffe26e" d="M8 5.2c1.4 1.4 2 2.6 2 3.7a2 1.9 0 0 1-4 0c0-1.1.6-2.3 2-3.7z"/>]] },
    ["play-competitive"] = { WHITE, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M2.2 3.3h2.1V2.1h7.4v1.2h2.1v2.2c0 1.5-1 2.6-2.5 2.7-.5 1.2-1.4 2-2.5 2.2v1.8h2.4v1.8H4.8v-1.8h2.4v-1.8c-1.1-.2-2-1-2.5-2.2-1.5-.1-2.5-1.2-2.5-2.7z"/> <path fill="none" stroke="#e5a612" stroke-width="1.5" d="M4.6 4.1H2.8v1.4c0 1 .7 1.7 1.8 1.8m6.8-3.2h1.8v1.4c0 1-.7 1.7-1.8 1.8"/> <path fill="#ffd21f" d="M4.3 2.1h7.4v4.2c0 2.2-1.5 3.8-3.7 3.8S4.3 8.5 4.3 6.3z"/> <path fill="#fff3a1" d="M4.3 2.1H8v8c-2.2 0-3.7-1.6-3.7-3.8z"/> <path fill="#d4930d" d="M7.1 9.9h1.8v2.3h2.3v1.8H4.8v-1.8h2.3z"/>]] },
    ["play-carry"] = { WHITE, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M6.9 13.5 3.5 11.4l1.2-1-2.6-2.2 1.4-1L1.4 3.2c3 .8 4.8 2.9 5.5 6.2zm2.2 0 3.4-2.1-1.2-1 2.6-2.2-1.4-1 2.1-4c-3 .8-4.8 2.9-5.5 6.2zM8 2.1 9.6 4.2 8 5.9 6.4 4.2z"/> <path fill="#bf6bff" d="M6.9 13.5 3.5 11.4l1.2-1-2.6-2.2 1.4-1L1.4 3.2c3 .8 4.8 2.9 5.5 6.2z"/> <path fill="#e7bdff" d="M1.9 3.7c2.2.8 3.6 2.3 4.3 4.5-1.7-1.1-3.1-2.5-4.3-4.5z"/> <path fill="#9c42e8" d="M9.1 13.5l3.4-2.1-1.2-1 2.6-2.2-1.4-1 2.1-4c-3 .8-4.8 2.9-5.5 6.2z"/> <polygon fill="#fff0a6" points="8,2.1 9.6,4.2 8,5.9 6.4,4.2"/>]] },
    ["OptionsIcon-Brown"] = { {1, .9, .66}, [[<path fill="#080604" stroke="#080604" stroke-width="2.1" stroke-linejoin="round" d="M7.06 3.60L7.17 1.65L8.83 1.65L8.94 3.60L10.45 4.22L11.90 2.93L13.07 4.10L11.78 5.55L12.40 7.06L14.35 7.17L14.35 8.83L12.40 8.94L11.78 10.45L13.07 11.90L11.90 13.07L10.45 11.78L8.94 12.40L8.83 14.35L7.17 14.35L7.06 12.40L5.55 11.78L4.10 13.07L2.93 11.90L4.22 10.45L3.60 8.94L1.65 8.83L1.65 7.17L3.60 7.06L4.22 5.55L2.93 4.10L4.10 2.93L5.55 4.22Z"/> <path fill="#cfc7b8" d="M7.06 3.60L7.17 1.65L8.83 1.65L8.94 3.60L10.45 4.22L11.90 2.93L13.07 4.10L11.78 5.55L12.40 7.06L14.35 7.17L14.35 8.83L12.40 8.94L11.78 10.45L13.07 11.90L11.90 13.07L10.45 11.78L8.94 12.40L8.83 14.35L7.17 14.35L7.06 12.40L5.55 11.78L4.10 13.07L2.93 11.90L4.22 10.45L3.60 8.94L1.65 8.83L1.65 7.17L3.60 7.06L4.22 5.55L2.93 4.10L4.10 2.93L5.55 4.22Z"/> <circle cx="8" cy="8" r="4.3" fill="#f7f2e6"/> <path fill="#cfc7b8" d="M11 5a4.3 4.3 0 0 1-6 6z"/> <circle cx="8" cy="8" r="2.4" fill="#080604"/>]] },
    ["INV_Misc_Spyglass_03"] = { {1, 1, 1}, [[<rect width="16" height="16" fill="#382a26"/><path stroke="#b28448" stroke-width="4" d="M3 13 12 4"/><path stroke="#ecc480" stroke-width="4" d="m8 6 3 3m-1-7 4 4"/><path stroke="#a5cee4" stroke-width="2.5" d="m11 2 3 3"/>]] },
    ["UI-RefreshButton"] = { WHITE, [[<path fill="none" stroke="#080604" stroke-width="3.2" stroke-linecap="round" d="M13.2 9.4A5.4 5.4 0 1 1 11.3 3.8"/> <path fill="#080604" stroke="#080604" stroke-width="1.6" stroke-linejoin="round" d="M10.2 6.4h3.9V2.5z"/> <path fill="none" stroke="#ffd53d" stroke-width="1.7" stroke-linecap="round" d="M13.2 9.4A5.4 5.4 0 1 1 11.3 3.8"/> <path fill="#ffd53d" d="M10.2 6.4h3.9V2.5z"/>]] },
    ["ChatFrameExpandArrow"] = { WHITE, [[<path fill="currentColor" d="m5 3 6 5-6 5z"/>]] },
    ["ReadyCheck-Ready"] = { WHITE, [[<path fill="none" stroke="currentColor" stroke-width="2.8" d="m2 8 4 4 8-8"/>]] },
    ["ReadyCheck-NotReady"] = { WHITE, [[<path stroke="currentColor" stroke-width="2.5" d="m3 3 10 10m0-10L3 13"/>]] },
    ["UI-RaidTargetingIcon_1"] = { {1, .85, .2}, [[<path fill="currentColor" d="m8 1 2.1 4.6 5 .6-3.700 3.400 1 5L8 12.100 3.600 14.600l1-5L.900 6.200l5-.600z"/>]] },
    ["ReadyCheck-Waiting"] = { WHITE, [[<path fill="none" stroke="currentColor" stroke-width="2.2" d="M4 5a4 3 0 1 1 8 0c0 3-4 2-4 5"/><circle fill="currentColor" cx="8" cy="13" r="1.2"/>]] },
    ["UI-ChatIcon-Chat-Up"] = { {.85, .8, .7}, [[<path fill="#080604" stroke="#080604" stroke-width="2.2" stroke-linejoin="round" d="M2.6 2.4h10.8a1 1 0 0 1 1 1v6.2a1 1 0 0 1-1 1H6.6l-3.4 3.3v-3.3h-.6a1 1 0 0 1-1-1V3.4a1 1 0 0 1 1-1z"/> <path fill="#fff3d6" d="M2.6 2.4h10.8a1 1 0 0 1 1 1v6.2a1 1 0 0 1-1 1H6.6l-3.4 3.3v-3.3h-.6a1 1 0 0 1-1-1V3.4a1 1 0 0 1 1-1z"/> <path fill="#d6c29a" d="M1.6 8.3h12.8v1.3a1 1 0 0 1-1 1H6.6l-3.4 3.3v-3.3h-.6a1 1 0 0 1-1-1z"/> <circle cx="5.2" cy="6.2" r="1" fill="#4f3e24"/> <circle cx="8" cy="6.2" r="1" fill="#4f3e24"/> <circle cx="10.8" cy="6.2" r="1" fill="#4f3e24"/>]] },
    ["round-fill"] = { WHITE, [[<rect width="16" height="16" rx="4" fill="currentColor"/>]] },
    ["round-ring"] = { WHITE, [[<rect x=".25" y=".25" width="15.5" height="15.5" rx="3.75" fill="none" stroke="currentColor" stroke-width=".5"/>]] },
    ["check-fill"] = { WHITE, [[<rect x=".5" y=".5" width="15" height="15" rx="3.5" fill="currentColor"/>]] },
    ["check-ring"] = { WHITE, [[<rect x="1.25" y="1.25" width="13.5" height="13.5" rx="3" fill="none" stroke="currentColor" stroke-width="1.5"/>]] },
    ["check-mark"] = { WHITE, [[<path fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" d="m4 8.25 2.75 2.75L12 5"/>]] },
    ["check-dash"] = { WHITE, [[<path stroke="currentColor" stroke-width="2.6" stroke-linecap="round" d="M4.5 8h7"/>]] },
    ["switch-track"] = { WHITE, [[<rect x=".25" y=".5" width="15.5" height="15" rx="3.75" ry="7.5" fill="currentColor"/>]] }, -- 64 x 32 in the game: ends are the outer quarters
    ["pill-ring"] = { WHITE, [[<rect x="1" y="1.2" width="14" height="13.6" rx="3.4" ry="6.8" fill="none" stroke="currentColor" stroke-width="1.4"/>]] },
    ["switch-knob"] = { WHITE, [[<circle cx="8" cy="8" r="6.5" fill="currentColor"/>]] },
    ["UI-Dialog-Icon-AlertNew"] = { WHITE, [[<path d="m8 1 7 13H1z" fill="currentColor"/><path stroke="#25180b" stroke-width="1.5" d="M8 5v4m0 1.5v1.5"/>]] },
}
local grip = { WHITE, [[<path fill="none" stroke="currentColor" stroke-width="1" d="m3 14 11-11M7 14l7-7m-3 7 3-3"/>]] }

local function drawTexture(region, id, x, y, w, h)
    local key = region.atlas or (region.texture and region.texture:match("[^\\]+$"):gsub("%.tga$", ""))
    local base = region.color or (key == "WHITE8X8" and WHITE)
    if base and region.gradient then
        local g = region.gradient
        local direction = g[1] == "VERTICAL" and 'x1="0%" y1="100%" x2="0%" y2="0%"'
            or 'x1="0%" y1="0%" x2="100%" y2="0%"'
        write(('<defs><linearGradient id="%s" %s><stop stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>')
            :format(id, direction, tint(base, g[2]), tint(base, g[3])))
        rect(x, y, w, h, "url(#" .. id .. ")")
    elseif base then
        rect(x, y, w, h, tint(base, region.vertexColor or WHITE))
    elseif key then
        local asset = assets[key] or (key:match("^UI%-ChatIM%-SizeGrabber") and grip)
        assert(asset, "Missing stock texture stand-in: " .. key)
        local c = region.coords or { 0, 1, 0, 1 }
        local viewBox = { c[1] * 16, c[3] * 16, (c[2] - c[1]) * 16, (c[4] - c[3]) * 16 }
        -- WoW rotation uses a y-up coordinate system.
        local degrees = -(region.rotation or 0) * 180 / math.pi
        -- A full-colour icon given a vertex colour is multiplied by it in the game, as here.
        local v, body = region.vertexColor, asset[2]
        if v and not body:find("currentColor", 1, true) and (v[1] < 1 or v[2] < 1 or v[3] < 1) then
            write(('<defs><filter id="%sv"><feColorMatrix type="matrix" values="%.3f 0 0 0 0 0 %.3f 0 0 0 0 0 %.3f 0 0 0 0 0 %.3f 0"/></filter></defs>')
                :format(id, v[1], v[2], v[3], v[4] or 1))
            body = ('<g filter="url(#%sv)">%s</g>'):format(id, body)
        end
        write(('<g transform="rotate(%.3f %.3f %.3f)"><svg x="%.3f" y="%.3f" width="%.3f" height="%.3f" viewBox="%s" preserveAspectRatio="none" style="color:%s"><title>%s</title>%s</svg></g>')
            :format(degrees, x + w / 2, y + h / 2, x, y, w, h, table.concat(viewBox, " "),
                tint(asset[1], region.vertexColor or WHITE, region.desaturated), escape(key), body))
    end
end

local function drawText(region, id, x, y, w, h)
    if not region.text_ or w <= 0 then return end
    -- |cffRRGGBB...|r color codes: drawn as colored spans, measured without the codes.
    -- |T...|t inline icons: a small amber diamond stands in for the game's icon.
    -- Our own media (|T...media\\play-relaxed.tga...|t) is drawn as its icon in a gap of spaces.
    local inline, gap = {}, "   "
    local source = tostring(region.text_):gsub("|T[^|]-([%w%-_]+)%.tga[^|]*|t", function(key)
        if not assets[key] then return nil end
        inline[#inline + 1] = key
        return "\1" .. gap
    end)
    local segments, rest = {}, source:gsub("|T.-|t", "|cffd8a040\226\151\134|r")
    while #rest > 0 do
        local s, e, hex, inner = rest:find("|cff(%x%x%x%x%x%x)(.-)|r")
        if not s then segments[#segments + 1] = { text = rest }; break end
        if s > 1 then segments[#segments + 1] = { text = rest:sub(1, s - 1) } end
        segments[#segments + 1] = { text = inner, hex = hex }
        rest = rest:sub(e + 1)
    end
    local plainText = {}
    for i, seg in ipairs(segments) do plainText[i] = seg.text end
    local original = table.concat(plainText)
    local value, size = original, Regions.fontSize(region)
    local bounded = region.w or #region.points > 1
    if bounded and Regions.textWidth(value, size) > w then
        local prefix, used = {}, Regions.textWidth("…", size)
        for ch in value:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            used = used + Regions.textWidth(ch, size)
            if used > w then break end
            prefix[#prefix + 1] = ch
        end
        value = table.concat(prefix) .. "…"
    end
    local aligns = { LEFT = { "start", 0 }, CENTER = { "middle", .5 }, RIGHT = { "end", 1 } }
    local align = aligns[region.justify or "LEFT"]
    local clip = ""
    if bounded then
        write(('<defs><clipPath id="%s">'):format(id))
        rect(x, y, w, h, "white")
        write("</clipPath></defs>")
        clip = (' clip-path="url(#%s)"'):format(id)
    end
    write(('<text class="font" x="%.3f" y="%.3f" text-anchor="%s" font-size="%g" fill="%s"%s' .. (#inline > 0 and ' style="white-space:pre"' or "") .. '>')
        :format(x + w * align[2], y + h / 2 + size * .34, align[1], size, color(region.textColor or WHITE),
            clip .. (type(region.shadowOffset) == "table" and region.shadowOffset[1] == 0 and region.shadowOffset[2] == 0 and ' style="text-shadow:none"' or "")))
    if value ~= original then write("<title>", escape(original), "</title>") end
    local left = value ~= original and #value - #"…" or #value
    for _, seg in ipairs(segments) do
        local piece = seg.text:sub(1, math.max(0, left))
        left = left - #seg.text
        piece = piece:gsub("\1", "")
        if seg.hex then write(('<tspan fill="#%s">'):format(seg.hex), escape(piece), "</tspan>") else write(escape(piece)) end
    end
    if left < 0 then write(escape("…")) end
    write("</text>")
    -- The icons that stand in the gaps, sized like the text.
    local full = Regions.textWidth((value:gsub("\1", "")), size)
    local start = x + (w - full) * align[2]
    local n, from = 0, 1
    while true do
        local at = value:find("\1", from, true)
        if not at then break end
        n = n + 1
        local key, s = inline[n], size * 1.05
        local ix = start + Regions.textWidth((value:sub(1, at - 1):gsub("\1", "")), size)
        write(('<svg x="%.3f" y="%.3f" width="%.3f" height="%.3f" viewBox="0 0 16 16">%s</svg>')
            :format(ix, y + h / 2 - s / 2, s, s, assets[key][2]))
        from = at + 1
    end
end

local function drawBackdrop(region, edge, x, y, w, h)
    if edge then
        local border = region.backdropBorder or WHITE
        rect(x + 1.25, y + 1.25, w - 2.5, h - 2.5, "none",
            (' rx="6" stroke-width="2.5" stroke="%s"'):format(color(border)))
        local bevel = region.backdrop.edgeSize * .35
        rect(x + bevel, y + bevel, w - 2 * bevel, h - 2 * bevel, "none",
            (' rx="3" stroke-width="1" stroke="%s"'):format(color(border, false, .55)))
    else
        local inset = region.backdrop.insets
        rect(x + inset.left, y + inset.top, w - inset.left - inset.right,
            h - inset.top - inset.bottom, color(region.backdropColor))
    end
end

local layer = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
local function drawable(root, world)
    local list = {}
    for _, region in ipairs(world.objects) do
        if region.layer or region.backdrop or region.kind == "ScrollingMessageFrame" and region.messages or region.kind == "EditBox" and (region.template == "InputBoxTemplate" or region.multiLine) then
            local parent, alpha = region, 1
            while parent and parent.shown do
                alpha = alpha * (parent.alpha or 1)
                if parent == root then
                    if alpha > 0 and (region.kind == "ScrollingMessageFrame" or region.kind == "EditBox") then
                        list[#list + 1] = { region = region, frame = region, level = region:GetFrameLevel(), layer = 9, sub = 0, alpha = alpha }
                    elseif alpha > 0 and region.backdrop then
                        local level = region:GetFrameLevel()
                        if region.backdrop.bgFile then
                            list[#list + 1] = { region = region, frame = region, level = level, layer = 1, sub = -7, alpha = alpha }
                        end
                        if region.backdrop.edgeFile then
                            list[#list + 1] = { region = region, frame = region, level = level, layer = 2, sub = 0, alpha = alpha, edge = true }
                        end
                    elseif alpha > 0 then
                        list[#list + 1] = { region = region, frame = region.parent, level = region.parent:GetFrameLevel(),
                            layer = assert(layer[region.layer]), sub = region.sublevel or 0, alpha = alpha }
                    end
                    break
                end
                parent = parent.parent
            end
        end
    end
    table.sort(list, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        -- Use a repeatable order for ties the client leaves unspecified.
        if a.frame ~= b.frame then return a.frame.id > b.frame.id end
        if a.layer ~= b.layer then return a.layer < b.layer end
        if a.sub ~= b.sub then return a.sub < b.sub end
        return a.region.id > b.region.id
    end)
    return list
end

local function snapshot(index, title, root, world)
    local cache = {}
    local left, bottom, width, height = Regions.rect(root, cache)
    local pad = 4
    write(('<section><h2>%s <small>%g × %g</small></h2><div class="scene"><svg width="%g" height="%g" viewBox="%g %g %g %g">\n')
        :format(escape(title), width, height, (width + 2 * pad) * 2, (height + 2 * pad) * 2,
            -pad, -pad, width + 2 * pad, height + 2 * pad))
    for _, item in ipairs(drawable(root, world)) do
        local region = item.region
        local x, y, w, h = Regions.rect(region, cache)
        x, y = x - left, bottom + height - y - h
        write(('<g opacity="%g"%s>'):format(item.alpha, region.blend == "ADD" and ' style="mix-blend-mode:screen"' or ""))
        local id = ("s%dr%d"):format(index, region.id)
        if region.backdrop then drawBackdrop(region, item.edge, x, y, w, h)
        elseif region.kind == "FontString" and tostring(region.text_ or ""):find("\n") then
            local n = 0
            for line in (region.text_ .. "\n"):gmatch("(.-)\n") do
                local size = Regions.fontSize(region) + 4
                drawText(setmetatable({ text_ = line, w = w, points = { 1, 2 } }, { __index = region }), id .. "l" .. n, x, y + n * size, w, size)
                n = n + 1
            end
        elseif region.kind == "EditBox" and region.multiLine then -- our own field draws the frame
            local per, n, line = math.max(1, math.floor(w / 6.5)), 0, ""
            local function flush()
                drawText(setmetatable({ text_ = line, w = w, points = { 1, 2 }, justify = "LEFT" }, { __index = region }), id .. "t" .. n, x, y + n * 15, w, 15)
                n, line = n + 1, ""
            end
            for word in tostring(region.text_ or ""):gmatch("%S+") do
                if line ~= "" and #line + 1 + #word > per then flush() end
                line = line == "" and word or line .. " " .. word
            end
            if line ~= "" then flush() end
        elseif region.kind == "EditBox" then -- the template's frame, roughly
            rect(x - 4, y, w + 4, h, "#000", ' stroke="#6b6b6b" stroke-width="1" rx="2"')
            if region.text_ and region.text_ ~= "" then
                drawText(setmetatable({ text_ = region.text_, w = w - 4, points = { 1, 2 }, justify = "LEFT" }, { __index = region }), id .. "t", x + 2, y, w - 4, h)
            end
        elseif region.kind == "ScrollingMessageFrame" then -- newest at the bottom, like the game
            local size, lines = 14, region.messages or {}
            for i = #lines, 1, -1 do
                local top = y + h - (#lines - i + 1) * size
                if top >= y then
                    drawText(setmetatable({ text_ = lines[i], w = w, points = { 1, 2 }, justify = "LEFT" }, { __index = region }), id .. "m" .. i, x, top, w, size)
                end
            end
        elseif region.kind == "FontString" then drawText(region, id, x, y, w, h)
        else drawTexture(region, id, x, y, w, h) end
        write("</g>\n")
    end
    write("</svg></div></section>\n")
end

local classes = {
    WARRIOR = {"Warrior", .78, .61, .43}, PALADIN = {"Paladin", .96, .55, .73},
    PRIEST = {"Priest", 1, 1, 1}, ROGUE = {"Rogue", 1, .96, .41},
    MAGE = {"Mage", .25, .78, .92}, SHAMAN = {"Shaman", 0, .44, .87},
}
local twoActs = {}
local function player(name, class, level, role)
    client.post({ name = name, classFile = class, class = classes[class][1], level = level, [role] = true, acts = twoActs[name],
        zone = ({ Aurelia = "Orgrimmar", Grimjaw = "Stranglethorn Vale", Solara = "Blackrock Mountain", Vexx = "Orgrimmar" })[name],
        age = ({ Grimjaw = 1500, Aurelia = 240, Solara = 30, Vexx = 4000 })[name],
        style = ({ Grimjaw = 4, Solara = 2 })[name] })
end

local function populate(core, scenario, world)
    local narrow = scenario.narrow
    twoActs = scenario.two and { Grimjaw = { 2 }, Solara = { 1, 2 }, Vexx = { 2 }, Cinderfall = { 1 }, Stormcaller = { 2 } } or {}
    for file, class in pairs(classes) do
        RAID_CLASS_COLORS[file] = { r = class[2], g = class[3], b = class[4] }
    end
    if scenario.filled then
        client.party({ "Me", "DAMAGER" }, { "B", "DAMAGER" }, { "C", "DAMAGER" })
    elseif narrow then
        client.party({ "Me", "DAMAGER" }, { "Untyped", "NONE" })
    end
    player(narrow and "GrimjawtheUnstoppable-MoonGuard" or "Grimjaw", "WARRIOR", 60, "t")
    player(narrow and "AureliaLightbringer" or "Aurelia", "PALADIN", 59, "t")
    player(narrow and "SolaraDawnbringer" or "Solara", "PRIEST", 58, "h")
    player("Vexx", "ROGUE", 60, "d")
    player("Cinderfall", "MAGE", 59, "d")
    player("Stormcaller", "SHAMAN", 58, "d")
    if scenario.groups then
        client.post({ name = "A", n = 4, tanks = 1, dps = 3, age = 600 })
        client.post({ name = "B", n = 3, healers = 1, dps = 1 })
        client.post({ name = "C", n = 2, tanks = 1, healers = 1 })
    end
    core.char.activityID = 1
    if scenario.two then core.char.activityID = nil; world.entry = { 1, 2 }; client.fire("LFG_LIST_ACTIVE_ENTRY_UPDATE") end
    if scenario.filter then core.char.minLevel, core.char.hiddenClasses = 59, { MAGE = true } end
    if scenario.known then world.guildies.Aurelia = true; world.guildies.A = true; world.friends = { "Vexx", "Sparkle" } end
    client.search(core)
    if scenario.chat then
        world.channels = { "General", "Trade 48" }
        client.radio("Moonwhisper", "1L;1;60;PRIEST;H;1;0;0;0;S48")
        client.fire("CHAT_MSG_ADDON", "OpenGroup", "L1;Thalric;5;84;59;1;20;0;PALADIN;1;2;1;0;0;;", "WHISPER", "Thalric"); client.flush()
        client.say(narrow and "Longbeardthesturdy" or "Longbeard", "LFM Blackrock Depths need tank and healer", "2. Trade - English 48", "WARRIOR"); if not scenario.gallery then client.advance(130) end
        client.say("Sparkle", "LFG Blackrock Depths dps", nil, "MAGE")
    end
end

local scenarios = {
    { title = "Full window with players" },
    { title = "190 wide · long names and unknown party role", narrow = true },
    { title = "Other groups", groups = true, filled = true },
    { title = "Chat posts", chat = true, filled = true, stale = true },
    { title = "190 wide · chat posts", chat = true, narrow = true, filled = true, tall = true },
    { title = "DPS filled", filled = true },
    { title = "Listed for two dungeons", two = true, tall = true, groups = true, filled = true },
    { title = "My listing open", two = true, tall = true, groups = true, filled = true, drawer = true },
    { title = "Browsing", two = true, tall = true, groups = true, filled = true, browse = true },
    { title = "Browsing two dungeons", two = true, tall = true, groups = true, filled = true, browse = { 2, 1 } },
    { title = "Browsing two dungeons, the Activity list", two = true, tall = true, groups = true, filled = true, browse = { 2, 1 }, browseMenu = true },
    { title = "Settings window", settings = true },
    { title = "Whisper window", whispers = true },
    { title = "Who window", who = true },
    { title = "Activities picker", two = true, tall = true, drawer = true, padList = true },
    { title = "Activities picker, some ticked", two = true, tall = true, drawer = true, padList = true, someTicked = true },
    { title = "Type dropdown", two = true, tall = true, drawer = true, padList = "kind" },
    { title = "Filters, guild and friends", filter = true, known = true, groups = true },
    { title = "Chat with a friend", known = true, chat = true, filled = true },
    { title = "Wide", known = true, wide = true },
    { title = "Stale results", stale = true },
    { title = "Paused", paused = true },
    { title = "No data", empty = true },
    { title = "Full · no party data yet", noParty = true },
    { title = "Minimized", minimized = true },
    { title = "Mini · updated", mini = true },
    { title = "Mini · DPS filled", mini = true, filled = true },
    { title = "Mini · stale", mini = true, stale = true },
    { title = "Mini · searching", mini = true, searching = true },
    { title = "Mini · no party data yet", mini = true, noParty = true },
}

-- luajit tests/render.lua out.html looks: the three button looks side by side, in each state.
if arg[2] == "looks" then
    scenarios = {}
    for _, look in ipairs({ "tinted", "edged", "deep" }) do
        for _, s in ipairs({
            { title = look .. " · ready, reminder glow", glow = true },
            { title = look .. " · mouse over Refresh", hover = true },
            { title = look .. " · searching", searching = true },
            { title = look .. " · My listing", two = true, tall = true, drawer = true },
        }) do s.look = look; scenarios[#scenarios + 1] = s end
    end
end

-- luajit tests/render.lua out.html gallery: the few pictures for the CurseForge page, made-up players only.
if arg[2] == "gallery" then
    scenarios = {
        { title = "Main window", chat = true, groups = true, two = true, tall = true, wide = true, filled = true, gallery = true },
        { title = "My listing", chat = true, groups = true, two = true, tall = true, wide = true, filled = true, gallery = true, drawer = true },
        { title = "Invite note", invite = true },
        { title = "Invite note, not seen", invite = true, unknown = true },
        { title = "Whisper window", whispers = true, gallery = true },
        { title = "Settings window", settings = true, gallery = true },
        { title = "Mini strip", mini = true },
        { title = "Dungeon list", two = true, tall = true, drawer = true, padList = true, someTicked = true },
        { title = "Browsing two dungeons", two = true, tall = true, groups = true, filled = true, browse = { 2, 1 } },
    }
end

write([=[<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>LFG Radar · offline FrameXML render</title>
<style>
* { box-sizing: border-box }
body { margin: 24px; font: 14px system-ui, sans-serif; background: #1b1813; color: #f0e6d2 }
h1 { margin: 0 0 4px; font-size: 21px }
p { margin: 0 0 20px; color: #c7bba5 }
section { display: inline-block; vertical-align: top; margin: 0 14px 16px 0; background: #2b251d; border: 1px solid #554631; border-radius: 4px }
h2 { margin: 9px 10px; font-size: 13px; font-weight: 600 }
small { font-weight: 400; margin-left: 6px; color: #c7bba5 }
.scene { padding: 8px; background: #94a9b0 }
.scene > svg { display: block; margin: auto }
@font-face { font-family: "LFG Radar"; src: url("file://]=] .. os.getenv("PWD") .. [=[/addon/LFGRadar/media/LiberationSans-Regular.ttf") }
.font { font-family: "LFG Radar", Arial, sans-serif; text-shadow: .65px 1px #000 }
</style></head>
<body><h1>LFG Radar</h1><p>2× scale · Lua layout with approximated stock textures and font metrics</p><main>
]=])

for index, scenario in ipairs(scenarios) do
    local db = { width = scenario.narrow and 190 or scenario.wide and 340 or nil, height = scenario.gallery and 480 or (scenario.groups or scenario.chat) and 270 or scenario.tall and 330 or nil, flash = false, sound = false, realmNotice = true,
        minimized = scenario.minimized, mini = scenario.mini, buttonLook = scenario.look }
    local core, ui, world, ns = client.boot({ db = db }, { locked = scenario.noParty })
    local Peers = ns.Peers
    if not scenario.empty and not scenario.noParty then populate(core, scenario, world) end
    if scenario.stale then client.advance(121) end
    if scenario.searching then core:Refresh(); client.flush() end
    if scenario.hover then ui.refresh.hovered = true; ui.refresh:Paint() end
    if scenario.glow then ui:GlowRefresh() end
    if scenario.paused then
        world.locked = true
        client.fire("ADDON_RESTRICTION_STATE_CHANGED")
        client.flush()
    end
    if scenario.settings then
        if scenario.gallery then
            core.shardSeen = 48
            for i, name in ipairs({ "Moonwhisper", "Thalric", "Brightmane", "Duskfang", "Oreheart" }) do
                Peers:NoteShard(i <= 1 and 48 or 84, name)
                if i ~= 2 then Peers.radarAt[name] = GetTime() end -- Thalric: an OpenGroup user
            end
        end
        ui:OpenSettings()
    end
    if scenario.whispers then
        core.onRadar = { Aurelia = true, Grimjaw = true }
        client.fire("CHAT_MSG_WHISPER_INFORM", "Hi! Want to tank for Blackrock Depths?", "Aurelia")
        client.fire("CHAT_MSG_WHISPER", "sure, inv me", "Aurelia")
        client.fire("CHAT_MSG_WHISPER_INFORM", "lf tank brd?", "Grimjaw")
        ui:OpenWhispers("Aurelia", scenario.gallery and "Hi! Want to tank or heal for Blackrock Depths? We have 3/5, leaving as soon as we have a healer." or nil, scenario.gallery and { ids = { 1, 2 } } or nil)
    end
    if scenario.drawer then
        world.ownRoles = { tank = true, healer = false, dps = true }
        _G.Enum.LFGEntryVoiceMode = { None = 0, Discord = 1, Legacy = 2 }
        _G.LFGListingComment = client.frame("ScrollFrame", nil, UIParent); LFGListingComment.EditBox = client.frame("EditBox", nil, LFGListingComment, "InputBoxTemplate")
        LFGListingComment.EditBox:SetAllPoints(LFGListingComment); LFGListingComment.EditBox:SetText("Chill run, new players welcome, quick and easy")
        ui:ToggleDrawer(true)
        local d = core:Draft(); d.playstyle, d.voice, d.newPlayers = 2, 0, true
        ui:RenderDrawer()
        if scenario.someTicked then -- one of two: the All box shows a dash
            for i = #d.ids, 2, -1 do d.ids[i] = nil end
            if #d.ids == 0 then d.ids[1] = 2 end
            core.db.everyLevel = true
        end
        if scenario.padList then
            local b = ui.drawer[scenario.padList == true and "acts" or scenario.padList]
            b.scripts.OnClick(b)
        end
    end
    if scenario.browse then -- listed for both, looking at Stratholme alone
        ui:ToggleBrowse(true)
        if type(scenario.browse) == "table" then core.db.everyLevel = true end
        core:Browse(2, type(scenario.browse) == "table" and scenario.browse or 2)
        client.fire("LFG_LIST_SEARCH_RESULTS_RECEIVED"); client.flush()
        if scenario.browseMenu then local b = ui.browseStrip.acts; b.scripts.OnClick(b) end
    end
    if scenario.who then
        ui:OpenWho(); ui.who.box:SetText("52-60"); ui.who.waiting = true
        world.whoList = {}
        for i, p in ipairs({ { "Grimjaw", 60, "Warrior", "WARRIOR", "Stranglethorn Vale" }, { "Aurelia", 59, "Paladin", "PALADIN", "Orgrimmar" },
            { "Solara", 58, "Priest", "PRIEST", "Blackrock Mountain" }, { "Vexx", 60, "Rogue", "ROGUE", "Orgrimmar" },
            { "Cinderfall", 57, "Mage", "MAGE", "Tanaris" }, { "Stormcaller", 55, "Shaman", "SHAMAN", "Felwood" } }) do
            world.whoList[i] = { fullName = p[1], level = p[2], classStr = p[3], filename = p[4], area = p[5] }
        end
        for file, class in pairs(classes) do RAID_CLASS_COLORS[file] = { r = class[2], g = class[3], b = class[4] } end
        client.fire("WHO_LIST_UPDATE")
    end
    if scenario.invite then
        if scenario.unknown then ui:ShowInvite("Kaelthorn", nil, false) else
        ui:ShowInvite("Kaelthorn", { activityIDs = { 1 }, size = 4, slots = 5, counts = { TANK = 1, HEALER = 0, DAMAGER = 3 },
            from = "the LFG tool", age = 40, current = true }, true) end
    end
    snapshot(index, scenario.title, (scenario.padList or scenario.browseMenu) and ui.listMenu or scenario.who and ui.who or scenario.invite and ui.invite or scenario.settings and ui.settingsWindow or scenario.whispers and ui.whispers or scenario.mini and ui.miniFrame or ui.frame, world)
end
write("</main></body></html>\n")
output:close()
