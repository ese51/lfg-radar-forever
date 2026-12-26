# Phase 0 findings: WoW Forever client

Checked 2026-12-21. Evidence is the client's published UI source at the exact installed build
([Gethe/wow-ui-source, `forever` branch, commit d3c9f5a](https://github.com/Gethe/wow-ui-source/tree/d3c9f5a2632e742b0314bd01ac547abf30d4b8f5)).
**Nothing here has been run in the live game yet.**

| Question | Answer |
|---|---|
| Client | 1.60.1.71542 (`.build.info`), interface 16001, modern API |
| Native LFG tool | `Blizzard_GroupFinder_VanillaStyle`, built on `C_LFGList` |
| Are solo players exposed? | Yes: listings with `numMembers == 1`, giving name, class, level, ticked roles (`lfgRoles`) and activities |
| Live updates | Known listings send `LFG_LIST_SEARCH_RESULT_UPDATED` (e.g. delisted). New players only arrive through a new search |
| Can it search by itself? | **No.** `C_LFGList.Search` is marked `HasRestrictions`; the [wiki](https://warcraft.wiki.gg/wiki/API:C_LFGList.Search) says it needs a hardware event (click or key press) |
| Native window needed? | The API and events do not depend on it being open. To confirm in game |
| Inside dungeons and raids | **Hidden.** Result functions are `SecretInChatMessagingLockdown`, which covers dungeon and raid maps |
| Party roles | `UnitGroupRolesAssigned`; often `NONE` in hand-made groups, so manual roles are needed |
| Whisper | `ChatFrameUtil.SendTellWithMessage(name, text)`, which the native window's `SendTell` calls with an empty text. It only fills the chat box |
| Sound and flash | `PlaySound(SOUNDKIT.x, "Master")`, `FlashClientIcon` |

## Consequences

- There is no hands-off background monitoring. The window stays visible and is refreshed by a button or key.
  Alerts can therefore only fire after a refresh (ours or the native window's).
- We do not hook ordinary key presses to trigger searches. That would automate a restricted action.
- Inside a dungeon the window shows the last known list, dimmed and marked as paused.
- The client has one shared result list. Refreshing here also changes what the native browser shows, and an
  unrelated native search makes our list old. The addon detects this and says so.

## To confirm in game

Search from our button and from a keybinding, role values in a real party, whisper, sound, menus,
the pause inside a dungeon, and whether delisted players disappear on their own.

## Layers (checked 2026-12-21)

Addons cannot read the layer. Since the 1.60.1 hotfix of 2026-11-20, which Blizzard announced to stop targeted layering addons, creature GUIDs no longer carry it: nearby NPCs each give a different zoneUID (measured by GlassPanel on build 71037), and GetRealmName/GetRealmID are blanked. The layer number players mention in chat is their own convention. An attempt to read it from creature GUIDs was dropped.

## Shards from channel names (2026-12-23)

The creature GUID no longer carries the layer, but the game's own channel names may still end in the shard number ("Trade 48", "General - Elwynn 48"). OpenGroup reads it from GetChannelList, then GetChannelName(id) and its third result, then the channel name in chat events. LFG Radar does the same in Adapter.Shard, accepting only the game's channels (Trade, General, LookingForGroup, LFG, Local) so a player channel like "MyGuild 48" never counts. Confirmed in game on 2026-12-23: `/radar shard` read shard 48 from channel 2 (GetChannelName), and C_GameRules.GetCurrentGameModeRecordID() returned 16 on an RP realm.
