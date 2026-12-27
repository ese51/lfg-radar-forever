# LFG Radar

A small World of Warcraft Forever addon (interface 16001) that lists solo players from the native LFG tool
under the roles your party still needs, the other groups looking for members, LFG and LFM posts from chat, and
guild members who use the addon. It can also list you or your group, for several dungeons at once.

Download it from CurseForge: https://www.curseforge.com/wow/addons/lfg-radar-forever (current version 0.2.62).

- Spec: [docs/MVP_SPEC.md](docs/MVP_SPEC.md)
- Client research and limits: [docs/PHASE0_FINDINGS.md](docs/PHASE0_FINDINGS.md)

## Install

Install it with the CurseForge app, or copy `addon/LFGRadar` into `/Applications/World of Warcraft/_forever_/Interface/AddOns/`, then quit and
restart the game.

## Use

- Press I or click the game's LFG button and LFG Radar opens in place of the game's LFG window (a setting turns this off; in combat and in the game's controller mode the LFG button opens the game's window). The X in the title bar closes it.
- **List Self** (List Group in a group) opens your listing: type, dungeons as tick boxes, roles, playstyle, voice chat, new players and a comment. Clicking the dungeon name at the top opens it with the dungeon list ready. List Me and Update Listing also refresh the search. **Browse** looks at any activity without changing your listing.
- **Refresh** searches the LFG tool. A key can be set under Options > Keybindings > LFG Radar.
- While you are listed in LFG, only players and groups for the same dungeons are shown.
- **Groups** lists other groups below the players, fullest first: one icon per filled role, a dashed circle for an open slot and a question mark for a member without a role. Hover for the leader; click to start a whisper to them.
- **Chat** lists "LFG" and "LFM" posts from say, yell and the channels you are in (General, Trade, LookingForGroup), newest first, for 10 minutes, each with a counter since that player last posted. It shows the roles a post names; hover for the full text. While a dungeon is chosen, only posts that name it are shown. A solo post alerts like an LFG result if it names a role you need. The addon joins the LookingForGroup channel at login, without adding it to a chat window; a setting turns that off.
- **Sharing:** while you are listed, the addon tells other LFG Radar users what your listing shows (dungeons, level, class, roles, group size): your guild, and with "Also outside my guild" everyone on the realm, through a hidden channel called LFGRadarNet that the addon joins after LookingForGroup and keeps out of your chat. Theirs appear without a refresh. Users who upgrade see a one-time chat note that realm sharing is on. Both kinds of sharing and chat posts can be turned off in settings. Anyone can send such a message under their own name, so a shared listing is only as trustworthy as its sender.
- **Shards:** the game splits players into shards, and the LFG tool only shows your own. LFG Radar reads your shard number from the game's channel names ("Trade 48") and sends it with your listing. Settings > Shards shows your shard and the shards LFG Radar and OpenGroup users were heard on in the last 15 minutes, with how many users and how long ago. Every name shows its shard where it is known ("shard 48" in grey for yours, amber for another): from LFG Radar and OpenGroup users, from the channel a chat post came in on, and your own shard for say and yell. Players and groups only from the game's LFG tool show none, since the game does not say. `/radar shard` prints everything the game says about your channels. Players under other realm rules (PvP, PvE, RP) can hear the hidden channel but cannot whisper or group with you, so each message carries the game's rules number and theirs are left out; `/radar shard` prints yours.
- **OpenGroup:** with "Also outside my guild" on, LFG Radar also talks with players who use the OpenGroup addon, in hidden whispers: it says hello to saved OpenGroup users, your guild, friends, party and people you whisper with, sends your listing to them and shows theirs. It shares your name, level, class, shard, dungeons, roles and group size, never anyone else's listing, and sends nothing in a dungeon. When one of them has gone offline, the game's "No player named..." line is hidden, only for names just messaged. If the OpenGroup addon itself is installed, LFG Radar only reads its listings. `/radar og` shows who was heard and pings a few of them to prove whispers cross shards.
- **LayerCake:** with "Also outside my guild" on, LFG Radar also reads the listings that users of the LayerCake addon pass on from other shards, from players under your own realm rules. It only listens and never sends anything to LayerCake users. These show without a shard number, since LayerCake does not share one. Settings > Sharing turns it off, and `/radar lc` counts how many of them your own LFG window did not show.
- **Split by dungeon:** when a section has people for more than one of your dungeons (you are listed for several, or no dungeon is chosen), they are grouped under a small dungeon name, in your listing's order. Someone listed for several shows once, under the first.
- Click the party line to set roles the game does not know.
- Click a role to fold or unfold it.
- **Every language:** a search covers listings in all languages. A setting goes back to the game's default languages.
- **Zone:** the column next to the level shows where a player is, in green when it is your zone. When the game does not say, it shows the class. Hover for class, zone, the listing's note, its playstyle and the "new player friendly" tag.
- **Filters** by lowest and highest level and by class are in the activity menu and the settings. While one is on, the first row says how many people it hides; click that row to change or clear it. Filters apply to players and to LFG posts, never to groups or LFM posts, and someone whose level or class is unknown always stays. Chat does not carry a level, so an LFG post is filtered by level only if it mentions one.
- **Whispers:** click a player, group or post to open the chat box with a message filled in, an offer for a player or a request for a group. Nothing is sent until you press Enter. Settings > Whispers changes both messages (`{dungeon} {role} {class} {level} {size}`) or turns them off.
- **Right-click** a player, group or post to whisper, invite (solo players, when you can invite), look them up with /who, or hide them until you log out or for good. Settings > Hidden players brings them back.
- **Guild members and friends** come first in each section, with a star.
- **Rows hold still** while your mouse is on one, so new results cannot move a row away just before you click. They catch up when the mouse leaves, on a click or on a scroll.
- **Listing age:** each player and group from the LFG tool shows how long its listing has been up (when the window is at least 236 wide), and hover says it exactly.
- **Level colors:** dungeons in the activity menu, the header and tooltips are green when the game suggests them for your level, red when you are below that range and grey when you are above it.
- **Minimap button:** click shows or hides the window, right-click opens settings, drag moves it around the minimap. Settings > Minimap button turns it off.
- **LFM button** in the party bar types a post such as "LFM Deadmines, need healer, 2 dps, 2/5" into the LookingForGroup channel's chat box. It only types it in; you press Enter to send. When party members have no role yet it says "need 1 more (tank, healer, dps)". It needs you in the LookingForGroup channel and says so otherwise.
- **"DM" in chat** means Deadmines if the post mentions a level from 10 to 25, and Dire Maul from 50. Without a level in the post it uses the poster's level if the LFG tool or the guild roster knows it. Otherwise the post counts for both.
- `/radar shard` and `/radar og` (also buttons in Settings > Shards) open a small window with their output already selected: press Cmd+C (Ctrl+C on Windows) to copy it, Esc to close.
- `/radar nettest` checks if the realm carries hidden addon messages on chat channels. It joins an empty channel, sends one message there, says what happened and leaves.
- **Whispers:** clicking a player opens LFG Radar's whisper window with the ready-made message in the box. Nothing is sent until you press Enter. Conversations with people from LFG Radar are kept for a week; the speech bubble in the dungeon bar (or `/radar w`) brings them back, and rows show a grey bubble once you whispered and a green one once they answered. Settings > Whispers can switch back to the game's chat box.
- **Playstyle:** a small icon after the name shows the playstyle picked in the LFG window (book: Learning, campfire: Relaxed, trophy: Competitive, wings: Carry Offered). Nobody is hidden by it.
- **Controller:** works with the game's own controller support: the scroll bar can be clicked and dragged, the whisper window has a Send button, and Key Bindings > LFG Radar has show or hide, refresh, whispers, settings and scrolling. With ConsolePort installed, its cursor reaches LFG Radar's windows.
- **Invites:** when someone invites you, a small note under the invite says which dungeon they are listed for, their group size and missing roles, where LFG Radar saw it and how long ago. If LFG Radar has not seen them, it says the dungeon is not known.
- **Text size:** Settings > Text size scales LFG Radar's windows from 80% to 160%, text and rows together, and keeps them where they were.
- The cog opens the settings window, which stays open while you change things. Click the "Refreshed" line at the bottom to refresh. `/radar` or `/radar toggle` shows or hides the window. `/radar reset` restores the default full window and clears the strip's saved position.
- Switch to the **Minimalist view** with the title-bar button to the left of Minimize, the settings checkbox, or `/radar mini`. The strip shows the available count for each role. Hover over a count for names or over Refresh for the full status. Click a role or Expand to return to the full window, and right-click anywhere on the strip for settings.
- Drag the strip by any part of it. It starts at the right edge and snaps flush within 16 pixels of either side. The strip and full window save their positions independently.

## Tests

Run both commands from the project root.

```sh
luajit tests/run.lua
luajit tests/render.lua art/render.html
```

Open [art/render.html](art/render.html) for the 2× layout preview. It uses real addon layout code with stock texture stand-ins and approximate font metrics. The Lua tests use a mock client.

## In-game checklist

- [ ] Loads without Lua errors
- [ ] Both views appear when the LFG window opens or you are listed, and hide otherwise
- [ ] Refresh lists the same solo players as the native Group Browser
- [ ] Groups shows the same groups as the native browser, with matching roles, and the leader on mouseover
- [ ] Refresh works with the native window closed, and from a keybinding
- [ ] Choosing a dungeon leaves out other listings
- [ ] Needed roles change when someone joins, leaves or changes role
- [ ] With three DPS, DPS folds to a count, and unfolds when one leaves
- [ ] A new match alerts once in either view. Refreshing again keeps the alert quiet
- [ ] Clicking a player, a group and a post opens a whisper with a fitting message, and sends nothing
- [ ] Refresh with "Search in every language" on works and lists at least as many players as with it off
- [ ] Zones match the native window's tooltip, and your own zone is green
- [ ] Level and class filters hide the right players, show how many, and clear
- [ ] Right-click: invite sends one invite, /who shows the player, hide and "Show" work
- [ ] Guild members and friends come first with a star
- [ ] Hover shows a listing's note
- [ ] A changed whisper message is used and survives `/reload`
- [ ] `/radar nettest` reports a result in chat after about 8 seconds
- [ ] At 190px, the title controls, party counts and unknown role warning fit, and long player names truncate
- [ ] The title button, settings checkbox and `/radar mini` switch views. Mini tooltips show matching names and the full refresh status
- [ ] Dragging the strip from a row or button snaps at both edges without clicking. Right-click opens settings
- [ ] Refresh from the strip makes one search. Expand and row clicks return to the full window
- [ ] Both positions, the full window's size and minimize state, and the chosen view survive `/reload`. `/radar reset` restores defaults
- [ ] LFG and LFM posts from General and Trade appear under Chat for the right dungeon, with the right roles
- [ ] Shortly after login `/chatlist` shows LookingForGroup, and General and Trade keep their numbers
- [ ] `/radar shard` prints your shard (the number after Trade)
- [ ] Settings > Shards lists your shard, and other users' shards once heard
- [ ] `/radar og` pings an OpenGroup user and the answer names their shard
- [ ] An OpenGroup user's listing shows as a row with their shard, and goes away when they delist
- [ ] Two guild members with the addon see each other's listing without a refresh, and it goes away when they delist
- [ ] Two players in different guilds with the addon see each other's listing, and `/chatlist` shows LFGRadarNet without join lines in chat
- [ ] Turning off "Also outside my guild" leaves LFGRadarNet
- [ ] Inside a dungeon it says it is paused, without errors
