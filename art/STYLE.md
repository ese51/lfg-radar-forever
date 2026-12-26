# LFG Radar — Monitor Window UI Style Specification

Target: World of Warcraft Forever (Interface `16001`, modern FrameXML API, vanilla-style client).
Implementation constraints: plain Lua, no external libraries, no custom image files. Built exclusively with solid colour textures (`WHITE8X8`), `SetGradient` (using `CreateColor`), `SetVertexColor`, stock Blizzard textures and atlases, and stock `FontObject`s.

---

## 1. Design Direction & Accessibility Principles

- **WoW-native compact utility frame**: warm obsidian glass (`94%` opacity) framed by antique bronze-gold (`UI-Tooltip-Border`), subtly graduated dark-bronze title chrome, recessed dark list well, and crisp 1px metallic hairlines.
- **Readable over bright game worlds**: high-opacity dark surfaces (`0.94–0.98`), an external `2px` dark halo behind the frame border, and native `1, -1` black drop shadows on all stock font objects keep text legible over sunlit snow, sand, and sky.
- **No colour-only state**:
  - *Needed vs. Filled sections* combine a `2px` gold left accent bar + saturated role icon (Needed) against a muted flat bar + desaturated icon + explicit `✓ Filled` badge (Filled).
  - *Expanded vs. Collapsed sections* rotate a disclosure chevron (`▾` vs. `▸`).
  - *Status line states* each pair a unique icon shape (`✓`, spinning `↻`, `!`, `||`, `✕`, `?`) with explicit status text and colour.
  - *Party slots* show explicit `count/slot` fractions (`0/1`, `1/1`, `2/3`, `3/3`) and an alert icon for unknown roles. Party counts show `?` before party data is available.
  - *Disabled controls* flatten their plate, desaturate/mute icons, and suppress hover highlights.
- **Clean truncation at `190px`**: player rows use right-anchored Class and Level columns so the Name column absorbs width changes and truncates cleanly with native ellipsis (`...`). Below `236px` frame width, the Refresh button collapses from icon+label (`60×18`) to icon-only (`20×18`).

---

## 2. Colour Palette

All `SetGradient` calls use modern FrameXML syntax:
```lua
tex:SetGradient("VERTICAL",   CreateColor(br, bg, bb, ba), CreateColor(tr, tg, tb, ta)) -- bottom -> top
tex:SetGradient("HORIZONTAL", CreateColor(lr, lg, lb, la), CreateColor(rr, rg, rb, ra)) -- left   -> right
```

Textures that alternate between a gradient and a solid use `Theme.Solid` to reset their vertex colours before setting the solid fill.

### 2.1 Window Chrome & Surfaces

| Token | Usage | Hex | Alpha | 0–1 RGBA |
|---|---|---|---|---|
| `outerShadow` | 2px dark halo behind frame border | `#000000` | 0.55 | `0.000, 0.000, 0.000, 0.55` |
| `frameBg` | `BackdropTemplate` base fill | `#0E0D0C` | 0.94 | `0.055, 0.051, 0.047, 0.94` |
| `bodyGradTop` | Inner body gradient top | `#161412` | 0.95 | `0.086, 0.078, 0.071, 0.95` |
| `bodyGradBottom` | Inner body gradient bottom | `#0C0B0A` | 0.95 | `0.047, 0.043, 0.039, 0.95` |
| `frameBorder` | `UI-Tooltip-Border` tint (antique bronze) | `#997D4D` | 1.00 | `0.600, 0.490, 0.302, 1.00` |
| `titleGradTop` | Title bar gradient top | `#2E251B` | 0.98 | `0.180, 0.145, 0.106, 0.98` |
| `titleGradBottom` | Title bar gradient bottom | `#1B1611` | 0.98 | `0.106, 0.086, 0.067, 0.98` |
| `titleTopBevel` | 1px top inner highlight in title bar | `#FFE8B3` | 0.12 | `1.000, 0.910, 0.702, 0.12` |
| `dividerGold` | 1px rule below title bar (expanded only) | `#8C7245` | 0.75 | `0.549, 0.447, 0.271, 0.75` |
| `dividerSubtle` | 1px rule below activity picker | `#332C22` | 0.90 | `0.200, 0.173, 0.133, 0.90` |
| `dividerFooterTop` | 1px rule above party strip | `#594A32` | 0.85 | `0.349, 0.290, 0.196, 0.85` |
| `dividerStatusTop` | 1px rule between party & status strips | `#2B251D` | 0.90 | `0.169, 0.145, 0.114, 0.90` |
| `activityBg` | Activity picker resting fill | `#171513` | 0.92 | `0.090, 0.082, 0.075, 0.92` |
| `activityHoverBg` | Activity picker hover fill | `#262119` | 0.98 | `0.149, 0.129, 0.098, 0.98` |
| `activityPressBg` | Activity picker pressed fill | `#12100D` | 0.98 | `0.071, 0.063, 0.051, 0.98` |
| `listWellBg` | Recessed list backdrop | `#090807` | 0.65 | `0.035, 0.031, 0.027, 0.65` |
| `partyBg` | Party strip resting fill | `#161411` | 0.92 | `0.086, 0.078, 0.067, 0.92` |
| `partyHoverBg` | Party strip hover fill | `#242018` | 0.96 | `0.141, 0.125, 0.094, 0.96` |
| `statusBg` | Status strip fill | `#110F0D` | 0.96 | `0.067, 0.059, 0.051, 0.96` |

### 2.2 Title Bar Buttons

| Token | Usage | Hex | Alpha | 0–1 RGBA |
|---|---|---|---|---|
| `btnPriTop` | Refresh normal top | `#47361E` | 1.00 | `0.278, 0.212, 0.118, 1.00` |
| `btnPriBottom` | Refresh normal bottom | `#2B2012` | 1.00 | `0.169, 0.125, 0.071, 1.00` |
| `btnPriBorder` | Refresh normal 1px border | `#A68549` | 1.00 | `0.651, 0.522, 0.286, 1.00` |
| `btnPriIcon` | Refresh normal icon tint | `#FFD86B` | 1.00 | `1.000, 0.847, 0.420, 1.00` |
| `btnPriText` | Refresh normal label | `#FFE8A3` | 1.00 | `1.000, 0.910, 0.639, 1.00` |
| `btnPriHoverTop` | Refresh hover top | `#5C4626` | 1.00 | `0.361, 0.275, 0.149, 1.00` |
| `btnPriHoverBot` | Refresh hover bottom | `#382A16` | 1.00 | `0.220, 0.165, 0.086, 1.00` |
| `btnPriHoverBdr` | Refresh hover 1px border | `#E0BA63` | 1.00 | `0.878, 0.729, 0.388, 1.00` |
| `btnPriHoverFg` | Refresh hover icon & label | `#FFFFFF` | 1.00 | `1.000, 1.000, 1.000, 1.00` |
| `btnPriPressTop` | Refresh pressed top | `#241A0E` | 1.00 | `0.141, 0.102, 0.055, 1.00` |
| `btnPriPressBot` | Refresh pressed bottom | `#332615` | 1.00 | `0.200, 0.149, 0.082, 1.00` |
| `btnSecBg` | Minimize/Settings normal fill | `#14110E` | 0.75 | `0.078, 0.067, 0.055, 0.75` |
| `btnSecBorder` | Minimize/Settings normal 1px border | `#4D402D` | 0.90 | `0.302, 0.251, 0.176, 0.90` |
| `btnSecIcon` | Minimize/Settings normal glyph | `#C9B896` | 1.00 | `0.788, 0.722, 0.588, 1.00` |
| `btnSecHoverBg` | Minimize/Settings hover fill | `#2E261B` | 0.95 | `0.180, 0.149, 0.106, 0.95` |
| `btnSecHoverBdr` | Minimize/Settings hover 1px border | `#A68549` | 1.00 | `0.651, 0.522, 0.286, 1.00` |
| `btnSecHoverIcon` | Minimize/Settings hover glyph | `#FFF2CC` | 1.00 | `1.000, 0.949, 0.800, 1.00` |
| `btnSecPressBg` | Minimize/Settings pressed fill | `#0F0D0B` | 0.95 | `0.059, 0.051, 0.043, 0.95` |
| `btnDisBg` | Disabled Refresh fill | `#171512` | 0.85 | `0.090, 0.082, 0.071, 0.85` |
| `btnDisBorder` | Disabled Refresh border | `#383229` | 0.85 | `0.220, 0.196, 0.161, 0.85` |
| `btnDisFg` | Disabled Refresh icon & label | `#6B655B` | 1.00 | `0.420, 0.396, 0.357, 1.00` |

### 2.3 Sections, Rows, Scrollbar & Semantic States

| Token | Usage | Hex | Alpha | 0–1 RGBA |
|---|---|---|---|---|
| `secNeedLeft` | Needed header gradient left | `#2B2217` | 0.95 | `0.169, 0.133, 0.090, 0.95` |
| `secNeedRight` | Needed header gradient right | `#1A1713` | 0.85 | `0.102, 0.090, 0.075, 0.85` |
| `secNeedAccent` | Needed 2px left bar & activity hover bar | `#E0B145` | 1.00 | `0.878, 0.694, 0.271, 1.00` |
| `secNeedText` | Needed role label | `#FFD100` | 1.00 | `1.000, 0.820, 0.000, 1.00` |
| `pillNeedBg` | Needed count pill fill | `#1A150E` | 0.95 | `0.102, 0.082, 0.055, 0.95` |
| `pillNeedBorder` | Needed count pill border | `#8A6E38` | 0.90 | `0.541, 0.431, 0.220, 0.90` |
| `pillNeedText` | Needed count pill number | `#FFE8A3` | 1.00 | `1.000, 0.910, 0.639, 1.00` |
| `secFillBg` | Filled header flat fill | `#141312` | 0.85 | `0.078, 0.075, 0.071, 0.85` |
| `secFillText` | Filled role label & muted count | `#857F75` | 1.00 | `0.522, 0.498, 0.459, 1.00` |
| `secFillTag` | `✓ Filled` check & text | `#7CA37C` | 1.00 | `0.486, 0.639, 0.486, 1.00` |
| `pillFillBg` | Filled count pill fill | `#0E0D0C` | 0.90 | `0.055, 0.051, 0.047, 0.90` |
| `pillFillBorder` | Filled count pill border | `#38342E` | 0.90 | `0.220, 0.204, 0.180, 0.90` |
| `rowEvenBg` | Alternating zebra tint (even player rows) | `#FFFFFF` | 0.025 | `1.000, 1.000, 1.000, 0.025` |
| `rowHoverLeft` | Player row hover gradient left | `#E0B145` | 0.22 | `0.878, 0.694, 0.271, 0.22` |
| `rowHoverRight` | Player row hover gradient right | `#E0B145` | 0.06 | `0.878, 0.694, 0.271, 0.06` |
| `rowPress` | Player row pressed overlay | `#FFD100` | 0.12 | `1.000, 0.820, 0.000, 0.12` |
| `textTitle` | Window title (`LFG Radar`) | `#FFD100` | 1.00 | `1.000, 0.820, 0.000, 1.00` |
| `textPrimary` | Activity text, needed party counts | `#F0E6D2` | 1.00 | `0.941, 0.902, 0.824, 1.00` |
| `textClass` | Player class column | `#A8A092` | 1.00 | `0.659, 0.627, 0.573, 1.00` |
| `textLevel` | Player level column | `#E6DEC8` | 1.00 | `0.902, 0.871, 0.784, 1.00` |
| `textMuted` | `Party` label, subtle chevrons | `#9C9383` | 1.00 | `0.612, 0.576, 0.514, 1.00` |
| `partyFilled` | Party count when `count >= slot` | `#7FA67F` | 1.00 | `0.498, 0.651, 0.498, 1.00` |
| `statusOk` | Status: fresh / updated | `#7AD97A` | 1.00 | `0.478, 0.851, 0.478, 1.00` |
| `statusSearch` | Status: searching | `#70B8FF` | 1.00 | `0.439, 0.722, 1.000, 1.00` |
| `statusStale` | Status: stale results | `#FFA03D` | 1.00 | `1.000, 0.627, 0.239, 1.00` |
| `statusPaused` | Status: paused / restricted | `#FFA03D` | 1.00 | `1.000, 0.627, 0.239, 1.00` |
| `statusFailed` | Status: search failed | `#FF6B6B` | 1.00 | `1.000, 0.420, 0.420, 1.00` |
| `statusNever` | Status: no data yet | `#FFD100` | 1.00 | `1.000, 0.820, 0.000, 1.00` |
| `alertGold` | Alert flash rim & wash base | `#FFD100` | 1.00 | `1.000, 0.820, 0.000, 1.00` |
| `scrollTrack` | Scroll indicator track | `#000000` | 0.35 | `0.000, 0.000, 0.000, 0.35` |
| `scrollThumb` | Scroll indicator thumb | `#8C7245` | 0.85 | `0.549, 0.447, 0.271, 0.85` |

> **Class Colours**: Player names and left pips continue to use `Adapter.ClassColor(p.classFile)` (`RAID_CLASS_COLORS`). Darker class colours (e.g. Shaman `#0070DD`) rely on the `0.94` background opacity, native `1, -1` font drop shadow, and the elevated `0.62` dim alpha (see §6.4) to remain readable over bright terrain.

---

## 3. Typography (Stock Font Objects)

Use only stock WoW font objects guaranteed in every client (all include native `1, -1` dark drop shadows):

| Element | Stock `FontObject` | Nominal Size | Override Colour | Wrap / Truncation |
|---|---|---|---|---|
| Window title (`LFG Radar`) | `GameFontNormal` | 12 pt | Default (`#FFD100`) | Single line, `SetWordWrap(false)` |
| Refresh button label | `GameFontNormalSmall` | 10 pt | `btnPriText` / hover / `btnDisFg` | Single line, hidden when width `< 236px` |
| Activity picker text | `GameFontHighlightSmall` | 10 pt | `textPrimary` | `LEFT`..`RIGHT`, `SetWordWrap(false)`, `SetMaxLines(1)` |
| Role section label (Needed) | `GameFontNormalSmall` | 10 pt | `secNeedText` | Single line, uppercase (`TANK`, `HEALER`, `DPS`) |
| Role section label (Filled) | `GameFontDisableSmall` | 10 pt | `secFillText` | Single line, uppercase |
| `Filled` tag | `GameFontDisableSmall` | 10 pt | `secFillTag` | Single line, `"Filled"` |
| Section count pill number | `GameFontHighlightSmall` | 10 pt | `pillNeedText` / `secFillText` | Centered (`CENTER`) |
| Player name | `GameFontHighlightSmall` | 10 pt | `Adapter.ClassColor` | `LEFT`..`RIGHT`, `SetWordWrap(false)`, `SetMaxLines(1)` |
| Player class | `GameFontDisableSmall` | 10 pt | `textClass` | Right-aligned, `48px` wide, `SetMaxLines(1)` |
| Player level | `GameFontHighlightSmall` | 10 pt | `textLevel` | Right-aligned, `16px` wide, `SetWordWrap(false)` |
| Party strip (`Party` label) | `GameFontDisableSmall` | 10 pt | `textMuted` | Single line |
| Party role counts (`0/1`…) | `GameFontHighlightSmall` | 10 pt | `textPrimary` / `partyFilled` | Single line |
| Party unknown warning | `GameFontHighlightSmall` | 10 pt | `statusStale` | `"1 unknown"` (`>= 245px`) or `"1?"` (`< 245px`), bounded by the chevron |
| Status line | `GameFontHighlightSmall` | 10 pt | Per status state (§6.3) | `LEFT`..`RIGHT`, `SetWordWrap(false)`, `SetMaxLines(1)` |

---

## 4. Layout & Exact Pixel Measurements

### 4.1 Window Dimensions & Vertical Budget

- **Default size**: `240 × 230` px
- **Resize bounds (expanded)**: `190 × 130` px to `500 × 700` px
- **Minimized size**: `(db.width or 240) × 30` px (resize bounds `190 × 30` to `500 × 700` while minimized)
- **Constants in `UI.lua`**: `ROW = 18`, `TOP = 48`, `BOTTOM = 38`, `MIN_W = 190`, `MIN_H = 130`.
- Both windows draw the tooltip border on a mouse-disabled child frame at window level + 10. Chrome sits below it and the flash sits at window level + 12.

Exact vertical stack at default `230px` height (zero wasted pixels):

| Band | Vertical Span (from frame top) | Height | Notes |
|---|---|---|---|
| Top border inset | `0` to `-3` | `3 px` | `UI-Tooltip-Border` inset |
| Title bar | `-3` to `-27` | `24 px` | Always visible; `3 + 24 + 3 = 30px` minimized |
| Title divider (1px) | `-27` to `-28` | `1 px` | `dividerGold`, inside `self.body` (hidden when minimized) |
| Activity picker | `-27` to `-47` | `20 px` | Includes 1px top gold divider & 1px bottom `dividerSubtle` |
| List top cushion | `-47` to `-48` | `1 px` | Inside recessed `listWellBg` (`-47` to `+37`) |
| Scrollable list rows | `-48` to `-192` | `144 px` | `floor((230 - 48 - 38) / 18) = 8` full rows (`8 × 18 = 144`) |
| List bottom cushion | `-192` to `-193` | `1 px` | Above footer |
| Party strip | `+19` to `+37` (from bottom) | `18 px` | Includes 1px top `dividerFooterTop` at `+37` |
| Status strip | `+3` to `+19` (from bottom) | `16 px` | Includes 1px top `dividerStatusTop` at `+19` |
| Bottom border inset | `+0` to `+3` (from bottom) | `3 px` | `UI-Tooltip-Border` inset |

> At minimum height `130px`: `130 - 48 - 38 = 44px` -> `2` full rows visible, scrollable via mouse wheel.

### 4.2 Title Bar (`height: 24px`, `TOPLEFT 3, -3` to `TOPRIGHT -3, -27`)

- **Emblem icon**: `14 × 14 px`, anchored `LEFT, titleBar, LEFT, 6, 0`.
- **Title text (`LFG Radar`)**: anchored `LEFT, emblem, RIGHT, 5, 0` and `RIGHT, refresh, LEFT, -4, 0`.
- **Settings button**: `18 × 18 px`, anchored `RIGHT, titleBar, RIGHT, -4, 0`. Inner icon `12 × 12 px` centered.
- **Minimize / Restore button**: `18 × 18 px`, anchored `RIGHT, settings, LEFT, -3, 0`. Inner geometric glyph centered.
- **Minimalist view button**: `18 × 18 px`, anchored `RIGHT, minimize, LEFT, -3, 0`, with a centered `3 × 9 px` vertical bar.
- **Refresh button**:
  - At `236px` and wider, the button is `60 × 18 px`, anchored `RIGHT, minimalist, LEFT, -4, 0`. The `12 × 12 px` icon sits at `LEFT, 5, 0` and the `"Refresh"` label follows it by `3px`.
  - Below `236px`, the button is `20 × 18 px` with the same right anchor. The label is hidden and the icon is centered.
- Title text has `67px` at `190px` frame width, `73px` when the wide button first appears at `236px`, and `77px` at the default `240px`.

### 4.3 Activity Picker Bar (`height: 20px`, `TOPLEFT 3, -27` to `TOPRIGHT -3, -47`)

- Full-width `Button` inside `self.body`.
- **Hover accent bar**: `2 × 18 px` `WHITE8X8` (`secNeedAccent`), anchored `LEFT, 0, 0`, shown only on hover.
- **Dropdown chevron**: `10 × 10 px`, anchored `RIGHT, -6, 0`, rotated `-90°` (`▾`).
- **Activity label**: anchored `LEFT, 8, 0` and `RIGHT, chevron, LEFT, -6, 0`, `SetJustifyH("LEFT")`, `SetWordWrap(false)`, `SetMaxLines(1)`.
- Usable text width: `154px` at `190px` frame width; `204px` at `240px` frame width.

### 4.4 Role Section Header Row (`height: 18px`, `LEFT 7` to `RIGHT -7`)

All rows (headers and players) share the same `Button` pool (`UI:Row(index)`), positioned at `TOPLEFT 7, -48 - (i - 1) * 18` and `RIGHT -7, 0` (width = `176px` at `190px` frame, `226px` at `240px` frame).

- **Left accent strip (Needed only)**: `2 × 14 px` `WHITE8X8` (`secNeedAccent`), anchored `LEFT, 1, 0`. Hidden when Filled.
- **Disclosure chevron**: `10 × 10 px`, anchored `LEFT, 6, 0`.
- **Role icon**: `13 × 13 px`, anchored `LEFT, 19, 0`.
- **Role label**: anchored `LEFT, 36, 0` (`"TANK"`, `"HEALER"`, `"DPS"`).
- **Count pill**: `20 × 13 px` container (`1px` border + dark fill), anchored `RIGHT, -4, 0`. Centered count string (`"2"`, `"0"`, `"?"`).
- **Filled badge (Filled only)**:
  - Text `"Filled"` anchored `RIGHT, countPill, LEFT, -5, 0`.
  - Checkmark icon `9 × 9 px` anchored `RIGHT, filledText, LEFT, -2, 0`.
- Before party data arrives, role headers show neutral labels, unmuted role icons and `?` count pills. Accents, disclosure chevrons and Filled badges are hidden.
- **Clearance check at `190px` (`176px` row width)** on `"HEALER"` (longest role): left `36 + 42 = 78px`; right (Filled) `4 + 20 + 5 + 28 + 2 + 9 = 68px`; gap = `30px`.

### 4.5 Player Row (`height: 18px`, `LEFT 7` to `RIGHT -7`)

- **Zebra background**: `WHITE8X8` (`rowEvenBg`), shown on even player indices within a section (hidden on headers).
- **Class pip**: `2 × 10 px` `WHITE8X8`, anchored `LEFT, 7, 0`, tinted with `Adapter.ClassColor(p.classFile)` at `0.85` alpha (`1.0` on hover).
- **Level column (right-anchored)**: `16 px` wide, anchored `RIGHT, -4, 0`, `SetJustifyH("RIGHT")`, `SetWordWrap(false)`.
- **Class column (right-anchored)**: `48 px` wide, anchored `RIGHT, level, LEFT, -5, 0`, `SetJustifyH("RIGHT")`, `SetWordWrap(false)`, `SetMaxLines(1)`.
- **Name column (flex-truncating)**: anchored `LEFT, 14, 0` and `RIGHT, classText, LEFT, -6, 0`, `SetJustifyH("LEFT")`, `SetWordWrap(false)`, `SetMaxLines(1)`.
- **Horizontal budget at `190px` (`176px` row width)**:
  - Left fixed: `14px`.
  - Right fixed: `6 (gap) + 48 (class) + 5 (gap) + 16 (level) + 4 (pad) = 79px`.
  - Name width: **`83px`** at `190px` wide (fits ~12–13 chars + `...`, keeping Class & Level 100% intact); **`133px`** at `240px` wide.

### 4.6 Scroll Indicator (Read-Only Gutter)

- Shown only when `#self.lines > visible`.
- **Track**: `3 px` wide, anchored `TOPRIGHT, frame, TOPRIGHT, -4, -49` to `BOTTOMRIGHT, frame, BOTTOMRIGHT, -4, 39` (sits inside the right margin without shifting rows).
- **Thumb**: `3 px` wide `WHITE8X8` (`scrollThumb`), height `max(16, floor(trackH * visible / #lines))`, top offset `floor((trackH - thumbH) * offset / (#lines - visible))`.

### 4.7 Footer: Party Strip, Status Line & Resize Grip

- **Party Strip (`height: 18px`, `BOTTOMLEFT 3, 19` to `BOTTOMRIGHT -3, 37`)**:
  - Clickable `Button` opening `UI:OpenRoles(button)`.
  - Left-to-right flex sequence (vertically centered, `y = -0.5` below top 1px divider):
    1. `"Party"` label: `LEFT, 7, 0`.
    2. Tank chip: `11 × 11` Tank icon (`LEFT, label, RIGHT, 6, 0`) + `2px` gap + `"%d/1"`.
    3. Healer chip: `11 × 11` Healer icon (`LEFT, tankText, RIGHT, 6, 0`) + `2px` gap + `"%d/1"`.
    4. DPS chip: `11 × 11` DPS icon (`LEFT, healText, RIGHT, 6, 0`) + `2px` gap + `"%d/3"`.
    5. Unknown badge (only when `core.unknown > 0`). A `10 × 10` alert icon (`LEFT, dpsText, RIGHT, 6, 0`) precedes `"%d unknown"` at `245px` and wider or `"%d?"` below that width. The text starts `2px` after the icon and ends `4px` before the edit cue.
    6. Right edit cue: `8 × 8` chevron (`RIGHT, -6, 0`), tinted `textMuted` (`#FFD100` on hover).
  - Each chip shows `?` until party data arrives. The strip opens the roles menu once members are available.
- **Status Line (`height: 16px`, `BOTTOMLEFT 3, 3` to `BOTTOMRIGHT -3, 19`)**:
  - Status icon: `10 × 10 px`, anchored `LEFT, 7, 0`.
  - Status text: anchored `LEFT, 20, 0` and `RIGHT, -18, 0` (clears resize grip), `SetJustifyH("LEFT")`, `SetWordWrap(false)`, `SetMaxLines(1)`.
- **Resize Grip (`14 × 14 px`, inside `self.body`)**:
  - Anchored `BOTTOMRIGHT, frame, BOTTOMRIGHT, -3, 3`. Drawn one frame level above the status strip and hidden when minimized.

---

## 5. Stock Textures and Atlases

| Element | Texture path, atlas, or shape | Size | Treatment |
|---|---|---|---|
| Frame border | `Interface\Tooltips\UI-Tooltip-Border` | 12px backdrop edge size | Bronze tint |
| Solid fills and hairlines | `SetColorTexture` | Varies | Palette in §2 |
| Gradients | `Interface\Buttons\WHITE8X8` | Varies | `SetGradient` with `CreateColor` |
| Title emblem | `Interface\Icons\INV_Misc_Spyglass_03` | 14×14 | Crop each axis to `0.08–0.92` |
| Refresh arrow | `Interface\Buttons\UI-RefreshButton` | 12×12 full, 11×11 mini | Gold or status tint. Spins while searching |
| Minimize, restore, minimalist and expand | Drawn with solid textures | 8×2 dash, 8×7 restore box, 3×9 bar, 9×7 expand box | Secondary control tint |
| Settings cog | `OptionsIcon-Brown` atlas | 12×12 | Secondary control tint |
| Chevrons | `Interface\ChatFrame\ChatFrameExpandArrow` | 10×10 or 8×8 in the party strip | Rotate by `-math.pi/2` to point down |
| Tank | `groupfinder-icon-role-large-tank` atlas | 13×13, 11×11 in the party strip | Desaturated at 55% alpha for filled rows |
| Healer | `groupfinder-icon-role-large-heal` atlas | 13×13, 11×11 in the party strip | Desaturated at 55% alpha for filled rows |
| DPS | `groupfinder-icon-role-large-dps` atlas | 13×13, 11×11 in the party strip | Desaturated at 55% alpha for filled rows |
| Updated / filled check | `Interface\RaidFrame\ReadyCheck-Ready` | 10×10 status, 9×9 full row, 8×8 mini row | Crop each axis to `0.08–0.92` |
| Searching | `Interface\Buttons\UI-RefreshButton` | 10×10 full status | Rotation animation, `-360°` over `1.4s` |
| Stale / unknown party role | `Interface\DialogFrame\UI-Dialog-Icon-AlertNew` | 10×10 | Crop each axis to `0.08–0.92` |
| Paused | Two solid bars | 2×7 each in full status | Paused tint |
| Failed | `Interface\RaidFrame\ReadyCheck-NotReady` | 10×10 full status | Crop each axis to `0.08–0.92` |
| No data | `Interface\RaidFrame\ReadyCheck-Waiting` | 10×10 full status | Crop each axis to `0.08–0.92` |
| Resize grip | `Interface\ChatFrame\UI-ChatIM-SizeGrabber-Up`, `-Highlight`, `-Down` | 14×14 | Bronze at rest, gold on hover, pale gold while pressed |

The mini refresh plate uses a 7×7 status mark on a dark backing. While searching, the mark hides and the refresh arrow spins. While paused, the muted arrow leaves the two pause bars as the status mark.

---

## 6. Interactive & Visual States

### 6.1 Buttons (Hover / Pressed / Disabled)

| Control | Normal | Hover (`OnEnter`) | Pressed (`OnMouseDown`) | Disabled (`not IsEnabled()`) |
|---|---|---|---|---|
| **Refresh** | `btnPriTop`→`btnPriBottom`, border `btnPriBorder`, icon `btnPriIcon`, text `btnPriText` | `btnPriHoverTop`→`btnPriHoverBot`, border `btnPriHoverBdr`, fg `btnPriHoverFg` | `btnPriPressTop`→`btnPriPressBot`, border `dividerGold`, content offset `(+1, -1)` | Flat `btnDisBg`, border `btnDisBorder`, fg `btnDisFg`, no hover. While `searching`, icon spins in `statusSearch` tint |
| **Minimize / Settings** | `btnSecBg`, border `btnSecBorder`, glyph `btnSecIcon` | `btnSecHoverBg`, border `btnSecHoverBdr`, glyph `btnSecHoverIcon` | `btnSecPressBg`, glyph offset `(+1, -1)` | Never disabled |
| **Activity bar** | `activityBg`, chevron `#C9A459` | `activityHoverBg`, show `2px` left `secNeedAccent` bar, chevron `#FFD100` | `activityPressBg`, label offset `(0, -1)` | Never disabled |
| **Party strip** | `partyBg`, right chevron `textMuted` | `partyHoverBg`, right chevron `#FFD100` | `activityPressBg`, content offset `(0, -1)` | Never disabled |
| **Resize grip** | `SizeGrabber-Up` (`frameBorder` @ `0.75` α) | `SizeGrabber-Highlight` (`#FFD100` @ `1.0` α) | `SizeGrabber-Down` (`#FFE8A3` @ `1.0` α) | Hidden when minimized |

> All `OnMouseDown` content nudges reset to `(0, 0)` on `OnMouseUp` and `OnLeave`. The mini Refresh and Expand buttons also reset their pressed paint when a drag starts.

### 6.2 List Rows (Section Headers & Players)

- **Section header**:
  - *Hover*: additive overlay `WHITE8X8` (`#FFD100` @ `0.10` α for Needed, `#FFFFFF` @ `0.07` α for Filled); chevron brightens to `#FFFFFF`.
  - *Pressed*: `#000000` @ `0.20` α overlay; label/icon nudge `(0, -1)`.
- **Player row**:
  - *Hover (normal/stale)*: horizontal gradient `rowHoverLeft` → `rowHoverRight`; left class pip alpha rises `0.85 → 1.0`. Tooltip anchored `ANCHOR_RIGHT` (unchanged from `UI.lua`).
  - *Hover (restricted/paused)*: clicking is blocked by `Adapter.IsRestricted()`, so suppress the gold hover gradient and show only a faint neutral tint (`#FFFFFF` @ `0.04` α) so the row does not invite whispering.
  - *Pressed (unrestricted)*: `rowPress` overlay; text nudges `(0, -1)`.

### 6.3 Status Line States (All Branches of `UI.StatusText`)

| State | Condition in `Core` | Icon Shape | Colour Token | Exact Text | Refresh Button |
|---|---|---|---|---|---|
| **Fresh / OK** | `status == "ok"` and not `stale`/`restricted` | `✓` (`ReadyCheck-Ready`) | `statusOk` | `"Refreshed 1m 05s ago"` | Enabled |
| **Searching** | `status == "searching"` | Spinning `↻` (`UI-RefreshButton`) | `statusSearch` | `"Searching..."` | Disabled (icon spins) |
| **Stale** | `stale == true` (and `ok`) | `!` (`UI-Dialog-Icon-AlertNew`) | `statusStale` | `"Refreshed 3m 05s ago. Click Refresh"` | Enabled |
| **Paused** | `restricted == true` | `||` (two `2×7` `WHITE8X8` bars) | `statusPaused` | `"Paused: hidden by the game in here"` | Disabled |
| **Failed** | `status == "failed"` | `✕` (`ReadyCheck-NotReady`) | `statusFailed` | `"Search failed. Refreshed 3m 05s ago"` or `"Search failed. Try Refresh"` | Enabled |
| **No data** | `status == "never"` | `?` (`ReadyCheck-Waiting`) | `statusNever` | `"No data yet. Click Refresh"` | Enabled |

### 6.4 Stale & Paused Row Dimming

- When `core.stale or core.restricted`:
  - Player row content (`name`, `classText`, `level`, `pip`) sets alpha to **`0.62`** (instead of `0.50`, preserving legibility of darker class colours over bright backgrounds).
  - Section headers remain at `1.0` alpha so counts and needed/filled badges stay instantly scannable.

---

## 7. Alert Flash (`UI:Flash()`)

Replaces the full-background yellow block (which reduced text contrast) with a **dual-layer gold rim & soft wash** that works identically in expanded and minimized states:

1. **Inner Gold Rim** (`BORDER` on the flash overlay, `SetBlendMode("ADD")`):
   - Four `WHITE8X8` strips tinted `alertGold` (`1.0, 0.82, 0.0, 1.0`), `3px` thick along the inner frame edge (`TOPLEFT 3, -3` to `BOTTOMRIGHT -3, 3`).
   - Animated inside an `AnimationGroup` on a parent `Frame` (so all 4 strips pulse together): 3 cycles (`order 1..6`), each cycle `0.12s` fade-in (`0.0 → 0.85`, `"OUT"` smoothing) + `0.38s` fade-out (`0.85 → 0.0`, `"IN"` smoothing). Total duration: `1.50s`.
2. **Soft Top-Down Wash** (`BACKGROUND` on the same flash overlay):
   - Single `WHITE8X8` anchored `TOPLEFT 3, -3` to `BOTTOMRIGHT -3, 3`, vertical gradient from bottom `alertGold` @ `0.06` α to top `alertGold` @ `0.30` α.
   - Synced 3-cycle `Alpha` animation (`0.0 → 1.0 → 0.0` over `0.12s + 0.38s` per cycle).
3. The flash starts only when the active window is visible. Stopping or finishing the animation hides its overlay. Hiding the window, including when switching views, stops the animation and hides the overlay.

---

## 8. Minimized State

When `core.db.minimized == true`:
- `self.body:Hide()` hides the title bottom divider, activity bar, list well, rows, scroll indicator, party strip, status line, and resize grip.
- Frame height locks to **`30px`** (`3px` top border + `24px` title bar + `3px` bottom border); width preserves `db.width or 240`.
- The Minimize button swaps its glyph from the `8×2` horizontal dash (`—`) to the `8×7` hollow window restore box (`□`).
- Title emblem, `"LFG Radar"`, Refresh button (responsive `60×18` or `20×18`), Restore, Minimalist view, and Settings buttons remain fully interactive, and `UI:Flash()` still illuminates the `30px` bar.


---

## 9. Minimalist view

- The fixed 46×87 strip has three 20px rows for Tank, Healer and DPS. Rows show the available count or `?`. Needed rows have a gold accent and bright count. Filled rows have a desaturated role icon and a check on artwork sublevel 2 above the role icon. Before party data arrives, all three rows show neutral backgrounds, unmuted icons and `?` with no accents or checks.
- A divider leads to refresh and expand buttons. Refresh pairs a status tint with a distinct shape or the spinning arrow, with the full status in its tooltip. Role tooltips show Needed or Filled and up to 10 matching names in class colours. Before party data arrives, they show `Party data unavailable`. Clicking a role or expand restores the full window. Right-click anywhere for settings.
- Toggle with the title-bar button, the **Minimalist view** setting, or `/radar mini`. Drag anywhere on the strip. It starts flush with the right edge at the full window's height and snaps flush within 16px of either side.
- The strip saves its own position. The regular window keeps its position, size and minimized state. Both views follow the same visibility rules and use the same alert flash. `/radar reset` restores the default full window and clears the strip position.

## Other groups

- Header row like a role section, neutral text colour, `Interface\GroupFrame\UI-Group-LeaderIcon`, shown only when there are groups.
- Group row: 13×13 icons every 17px from x = 7, filled roles first, then `ReadyCheck-Waiting` for members without a role, then `groupfinder-icon-emptyslot`. Size as `3/5` on the right. No names; the leader is in the tooltip.
- Groups larger than a party: one icon and a count per role, every 34px.

## Chat posts

- Header row like Groups, `Interface\GossipFrame\GossipGossipIcon`, shown only when there are posts.
- Post row: class pip and name, `LFG` in searching blue or `LFM` in gold, up to three 12×12 role icons against the age on the right (`45s`, `4m 05s`, counting every second). The text is in the tooltip.
- Guild members with LFG Radar use normal player and group rows, and stay bright while LFG results are old.

### 0.2.0 rows

- The class column shows the player's zone when known, in `check` green when it is the user's zone, otherwise in `textClass`. It falls back to the class, which the name colour already tells. Its width is 30% of the window, from `48px` to `110px`.
- Guild members and friends: 9×9 star, `Interface\TargetingFrame\UI-RaidTargetingIcon_1`, before the name (name starts at x = 25 instead of 14) or left of a group's size.
- Filter row: first row while a filter is on, `stale` amber text on the `filled` background, "Filters on: 3 hidden".
