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
| `bot_teams.gsc` | fills the server with 10 bots (`bots_manage_fill 10`) and splits them 5 allies / 5 axis, one `[[ level.allies ]]/[[ level.axis ]]` move per tick |
| `_bot*.gsc`, `waypoints/_custom_map.gsc` | Bot Warfare itself; functions that collide with engine token names are prefixed `bw_` |

## Status
* All scripts compile and load through the entry point; `addtestclient()` claims real client slots and
  bots enter the world (`connected()`, `bw_added` run).
* The old 2-bot VM cursor crash (`0xDECA6`) is fixed by the VM-depth guard in `addtestclient.c`
  (commit `1e8d7ea`), and the reliable-ACK keeper keeps bots from being overflow-kicked after a minute.
* `bot_teams.gsc` ships `bots_manage_fill 10` and a 5-vs-5 team split loop (a joined human counts
  toward the 10).
* Waypoints are shipped for `mp_dome` only (`maps/mp/mp_dome/wps_dome.gsc`). Other maps need a waypoint file.
* Requires the `addtestclient()` / `setrank` dispatcher in `d3d9.dll` (included).
