# Builds LFG Radar's checkbox and switch textures: white shapes with soft (anti-aliased) edges,
# tinted in game with SetVertexColor. Run: python3 art/src/make_controls.py
import math, os, struct
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "addon", "LFGRadar", "media")
SS = 4  # supersampling

def tga(name, w, h, alpha):
    data = bytearray()
    for y in range(h - 1, -1, -1):  # bottom-up rows
        for x in range(w):
            a = max(0, min(255, int(round(alpha[y][x] * 255))))
            data += bytes((255, 255, 255, a))
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    with open(os.path.join(OUT, name + ".tga"), "wb") as f:
        f.write(head + data)

def render(w, h, inside):
    rows = []
    for y in range(h):
        row = []
        for x in range(w):
            hit = 0
            for sy in range(SS):
                for sx in range(SS):
                    if inside(x + (sx + .5) / SS, y + (sy + .5) / SS): hit += 1
            row.append(hit / (SS * SS))
        rows.append(row)
    return rows

def rrect(px, py, x0, y0, x1, y1, r):
    cx, cy = min(max(px, x0 + r), x1 - r), min(max(py, y0 + r), y1 - r)
    return x0 <= px <= x1 and y0 <= py <= y1 and (px - cx) ** 2 + (py - cy) ** 2 <= r * r

def segdist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)

S = 32
tga("check-fill", S, S, render(S, S, lambda x, y: rrect(x, y, 1, 1, 31, 31, 7)))
tga("check-ring", S, S, render(S, S, lambda x, y: rrect(x, y, 1, 1, 31, 31, 7) and not rrect(x, y, 4.5, 4.5, 27.5, 27.5, 4)))
tga("check-mark", S, S, render(S, S, lambda x, y: min(segdist(x, y, 8, 16.5, 13.5, 22), segdist(x, y, 13.5, 22, 24, 10)) <= 2.6))
tga("check-dash", S, S, render(S, S, lambda x, y: segdist(x, y, 9, 16, 23, 16) <= 2.6))
tga("switch-track", 64, 32, render(64, 32, lambda x, y: rrect(x, y, 1, 1, 63, 31, 15)))
tga("switch-knob", S, S, render(S, S, lambda x, y: (x - 16) ** 2 + (y - 16) ** 2 <= 13 ** 2))
print("ok")

# Rounded panels and capsule buttons, cut into nine (or three) pieces in game so they stretch to any size.
tga("round-fill", 64, 64, render(64, 64, lambda x, y: rrect(x, y, 0, 0, 64, 64, 16)))
tga("round-ring", 64, 64, render(64, 64, lambda x, y: rrect(x, y, 0, 0, 64, 64, 16) and not rrect(x, y, 2, 2, 62, 62, 14)))
print("ok2")
tga("pill-ring", 64, 32, render(64, 32, lambda x, y: rrect(x, y, 1, 1, 63, 31, 15) and not rrect(x, y, 4, 4, 60, 28, 12)))
print("ok3")
