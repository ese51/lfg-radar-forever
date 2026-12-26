# LFG Radar --- MVP Build Specification

## Goal

Create a lightweight World of Warcraft Forever addon that monitors the native LFG queue and makes available players easy to find without constantly watching the full LFG interface.

## Core requirements

-   Compact, movable, resizable monitor that can remain visible during normal gameplay.
-   Display available players grouped by Tank, Healer and DPS.
-   Automatically detect current party composition and determine which roles are needed.
-   Expand needed roles to show available player names, class and level when exposed by the API.
-   Automatically collapse filled roles into a count, such as `DPS (2)`, meaning two matching DPS are available in LFG, not two DPS in the party.
-   Allow collapsed roles to be manually expanded for inspection.
-   Filter available players by selected dungeon or activity.
-   Provide a configurable audible and visual alert when a newly available player matches a needed role and selected activity.
-   Provide click-to-whisper functionality where supported; no automatic messages or invites.
-   Update when native LFG data changes and when party membership or roles change.

## Example interface

Assuming the party already has three DPS:

``` text
+--------------------------------+
| LFG Radar              [-] [*] |
| Blackrock Depths               |
| TANK (1)                       |
|   Thunderblade - Warrior 60    |
| HEALER (2)                     |
|   HolyLight - Priest 60       |
|   Wildroot - Druid 58          |
| > DPS (2)                      |
+--------------------------------+
```

## Proposed defaults

-   Five-player dungeon composition: 1 tank, 1 healer, 3 DPS, including the local player.
-   When party roles are unknown, do not assume them from class alone; allow manual role assignment or override.
-   Show zero counts for needed roles when a valid result set is empty.
-   Alert once per newly matching listing; suppress duplicate alerts during ordinary refreshes.
-   Persist window position, size, selected activity and alert preferences using SavedVariables.
-   Distinguish stale or unavailable data from a confirmed empty queue.

## Technical constraints

-   Use native Lua and the client-supported WoW addon API.
-   No external libraries or services unless a verified technical requirement makes them necessary.
-   Prefer event-driven updates; avoid continuous polling, excessive refreshes and unnecessary allocations.
-   Reuse UI rows where practical and update only changed data.
-   No chat scraping, addon-to-addon networking, automated invites, automated whispers or external data collection in the MVP.
-   Respect client restrictions; do not bypass protected actions or automate prohibited searches.

## Phase 0: Verify the target client before implementation

1.  Identify the exact WoW Forever client build, interface version and native LFG implementation. Do not assume Retail or Classic APIs are compatible.
2.  Inspect the actual native LFG UI source and relevant API functions/events. Determine whether individual queued players, their selected roles, activities, class and level are exposed.
3.  Determine whether results update with the native LFG window closed, and whether a manual search or refresh is required.
4.  Verify party role detection, supported whisper actions and sound APIs.
5.  Document findings and limitations. If individual queued players are not exposed, do not silently substitute group listings or invent availability. Report the limitation and propose the closest supported alternative.

## Implementation approach

Keep the architecture small: a TOC manifest, core/event handling, LFG data adapter and compact UI. Separate modules only where they improve maintainability. Keep client-specific API calls isolated in the adapter. Use a minimal settings interface.

## Acceptance criteria

-   [ ] Addon loads on the verified target client without Lua errors.
-   [ ] Available matching players are correctly grouped by role without duplicates.
-   [ ] Joining or leaving a party updates needed roles correctly.
-   [ ] With three DPS in the party, DPS automatically collapses to its available-player count; tank and healer remain expanded if needed.
-   [ ] A filled role expands again when a party member leaves and that role becomes needed.
-   [ ] Dungeon filtering excludes unrelated listings.
-   [ ] A newly matching needed-role listing triggers one alert; repeated unchanged results do not.
-   [ ] Click-to-whisper works through a supported client action.
-   [ ] Window position and preferences survive reload.
-   [ ] Background monitoring works if supported; otherwise the UI clearly indicates when a manual refresh or open native LFG window is required.
-   [ ] Empty, stale and unavailable results are distinguishable.
-   [ ] No unnecessary polling, chat traffic or protected-action errors.

## Future ideas (not MVP)

The first two were built in 0.1.3. Sharing uses guild addon messages only: the Forever realms refuse addon messages on custom channels (`InvalidChannel`), and the addon does not work around that.

-   Parse LFG, Trade, General, say and yell messages for dungeon and role advertisements.
-   Optional crowdsourced discovery between addon users through permitted addon communication channels, subject to verified client restrictions.
-   Additional filters and improved matching.

## Coding-agent handoff

Recommended model: Claude Opus (or the strongest available coding/reasoning model) for initial API investigation and implementation planning; Claude Sonnet or an equivalent coding model for routine implementation and tests.

Start with Phase 0. Inspect the existing project and target client sources before writing code. Record verified API evidence, assumptions and blockers. Then implement the smallest supported MVP, test against the acceptance criteria, and document installation and in-game testing. Do not claim live client verification unless it has actually been performed.
