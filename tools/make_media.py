"""Draws LFG Radar's icons into media/*.tga from the SVG shapes in tests/render.lua, so the game and the previews match.
Usage: python3 tools/make_media.py  (needs Google Chrome and Pillow)"""
import os, re, subprocess, tempfile
from PIL import Image
ICONS = ["groupfinder-icon-role-large-tank", "groupfinder-icon-role-large-heal", "groupfinder-icon-role-large-dps",
    "groupfinder-icon-emptyslot", "GossipGossipIcon", "UI-Group-LeaderIcon", "OptionsIcon-Brown", "UI-RefreshButton",
    "ChatFrameExpandArrow", "ReadyCheck-Ready", "ReadyCheck-NotReady", "ReadyCheck-Waiting", "UI-ChatIcon-Chat-Up",
    "UI-Dialog-Icon-AlertNew", "UI-RaidTargetingIcon_1", "play-learning", "play-relaxed", "play-competitive", "play-carry"]
SIZE = 64
src = open("tests/render.lua").read()
out = "addon/LFGRadar/media"
chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
tmp = tempfile.mkdtemp()
for key in ICONS:
    m = re.search(r'\["%s"\] = \{ (\{[^}]*\}|WHITE), \[\[(.*?)\]\] \}' % re.escape(key), src)
    assert m, key
    rgb = [1, 1, 1] if m.group(1) == "WHITE" else [float(x) for x in m.group(1).strip("{}").split(",")]
    color = "#%02x%02x%02x" % tuple(round(c * 255) for c in rgb)
    page = os.path.join(tmp, key + ".html")
    open(page, "w").write('<body style="margin:0;background:transparent"><svg width="%d" height="%d" viewBox="0 0 16 16" style="color:%s">%s</svg></body>'
        % (SIZE, SIZE, color, m.group(2)))
    png = os.path.join(tmp, key + ".png")
    subprocess.run([chrome, "--headless", "--disable-gpu", "--hide-scrollbars", "--default-background-color=00000000",
        "--window-size=%d,%d" % (SIZE, SIZE), "--screenshot=" + png, "file://" + page], capture_output=True)
    Image.open(png).convert("RGBA").crop((0, 0, SIZE, SIZE)).save(os.path.join(out, key + ".tga"))
    print(key)
