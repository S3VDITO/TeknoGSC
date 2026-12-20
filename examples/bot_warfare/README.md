# Bot Warfare (port of ineedbots' Bot Warfare for IW5)

The stock Bot Warfare GSC sources (`_bot`, `_bot_script`, `_bot_utility`, `_bot_internal`, `waypoints/_custom_map`)
plus the Tekno port layer, loaded through the TeknoGSC entry point. Bots are **real client slots**
(`addtestclient()`), so they appear on the scoreboard, get perks and killstreaks, and use Bot Warfare's
AI (waypoint pathing on `wps_dome`, targeting, killstreak use).

## Files
| File | Role |
|---|---|
| `mb.gsc` | entry: `bw_init()` sets the `bots_*` dvars and starts `_bot::init` |
| `_bw_adapter.gsc` | Tekno port layer: Bot Warfare's Plutonium builtins (`botaction`, `botmovement`, `botangles`, ...) are routed through the stock `setrank` builtin slot, whose handler is the native dispatcher in `d3d9.dll` |
| `_bot*.gsc`, `waypoints/_custom_map.gsc` | Bot Warfare itself; functions that collide with engine token names are prefixed `bw_` |

## Status
* All scripts compile and load through the entry point; `addtestclient()` claims real client slots and
  bots enter the world (`connected()`, `bw_added` run). **Verified in game with 1 bot.**
* **Known issue:** with more than one bot the engine VM hits a cursor crash (`0xDECA6`) on the second
  `add_bot`. `mb.gsc` therefore ships with `bots_manage_fill 1`. Do not raise it until that is fixed.
* Waypoints are shipped for `mp_dome` only (`maps/mp/mp_dome/wps_dome.gsc`). Other maps need a waypoint file.
* Requires the `addtestclient()` / `setrank` dispatcher in `d3d9.dll` (included).
