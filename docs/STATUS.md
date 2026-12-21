# Status & roadmap

## Release build (no bots)

`loader\build.bat release` -> `dist\release\` (zipped as `dist\TeknoGSC-release.zip`): `d3d9.dll`
built with `TEKNO_NO_BOTS` (plain GSC loader - no test-client pump, no input dispatcher, no
per-frame slot re-assert, so `gsc_hook.log` no longer fills with `botcmd: slots now` lines), plus
`custom_scripts/` with the entry point and `stock/` only, `Start-Dedicated-Server-Once.bat` (the
stock bat's `goto SV` loop relaunches the server on every exit) and a README. Verified live: server
starts, `[GSC] loaded maps/mp/gametypes/_tweakables`, zero bot lines in the log.

Known engine issue, not the loader: about 1 in 5 starts dies at "Starting Server" with
`eip=00593D33` (null `ui_currentFeederMapIndex` dvar read in `Com_Frame`). Start again.

## Works
* **Entry point with no overrides**: `maps/mp/gametypes/_tweakables.gsc` (stock + one line) is loaded by the
  engine on every map and gametype and starts `maps/mp/_tekno_entry.gsc`. Verified in game.
* Brand-new scripts of any size (killstreak overrides 0.9-1.5 KB, HUD, ...), compiled by the loader.
* `gsc_cache` dvar (`admin\Server.cfg`): `1` recompile only when a source is newer, `0` recompile every map load.
* `gsc_slotdump 1`: prints the stock stack/code slot of every gametype (overrides must fit).
* An override that does not fit its stock slot is refused with a console message, never loaded truncated.
* **Bots work end to end: 10 bots, 5 vs 5, walking, killable - no InfinityScript plugin, no Bot
  Warfare, one GSC script.** Verified live on TeknoMW3 2.8.1.0 dedicated, `war` on `mp_dome`, with a
  human in the slot list: 0 GSC errors, 0 drops, names in `sv status`.
  * **dll connects them**: `BotPump` (`loader/addtestclient.c`) claims 10 client slots itself, one
    per second, deferred `ClientBegin` / `ClientEnterWorld` a frame apart on the game thread. The
    slot prep marks stats "already set" (`word +0x452B2 = 0x3FF` + two memsets, the step the Steam
    AddTestClient addon does) so `SV_ClientEnterWorld` does not park the slot on `requeststats`, and
    writes the name to `client+0x21428` (where the engine keeps it; the old `+0x41C94` is the netadr).
  * **dll feeds input** (`loader/botcmd.c`, `SV_ExecUsercmd` hook at 0x4E7760). The whole chain,
    read from rizin: `SV_BotUsercmd` builds a zero usercmd on the stack and calls
    `SV_ExecUsercmd(client, &cmd)`, which copies it to `client+0x20E94` and then runs the think;
    `0x476460` refreshes `pers.cmd` (`gclient+0x333C`) FROM `client+0x20E94` every frame. Writing into
    `gclient+0x333C` was therefore always overwritten (the bots ran on a zero cmd and "flew" once
    pm_type was forced). The hook patches the engine's own stack cmd in place, before the copy.
    Layout: `+0x00` serverTime, `+0x04` buttons (W `0x8000`, S `0x10000`, A `0x20000`, D `0x40000`,
    sprint `0x20`, jump `+gostand`), `+0x08/+0x0C/+0x10` angles (short), `+0x1C` forwardmove,
    `+0x1D` rightmove (PM_Move 0x421540 reads them from pmove+0x4C/0x4D = cmd+0x1C/0x1D).
  * **angles go through the stock `setplayerangles()`**, not the cmd: the cmd's yaw is applied on
    top of `ps.delta_angles` and every bot ended up a constant offset off its heading (bot1 -75,
    bot2 +119). The engine's player method handles that itself - `getplayerangles()` now equals the
    wanted yaw to 0.001 deg. The dll only holds the move key.
  * **Do NOT touch `ps.pm_type` / `sess.sessionState` from the dll.** Forcing them to the human
    values (PM_NORMAL / playing) makes the engine treat the slot as playing without ever having
    run `ClientSpawn` for it: the bots walk but the clients never see them (no minimap arrows, not
    rendered). Left alone, the engine's own path spawns them visibly and killable.
  * **GSC joins and patrols them** (`examples/bots/bots.gsc`, the only script): on `connected`,
    `menuresponse team_marinesopfor autoassign`, then `changeclass class0` only when unclassed.
    `bots_init` guards against `_tweakables::init()` running twice. The 5/5 watchdog switches a
    settled bot with the gametype's own join functions (`[[level.axis]]()` / `[[level.allies]]()`),
    never a `changeclass` and never a menuresponse on a spawned player (both are ignored / freeze).
    Input goes through the **function** slot (`setarchive("botmovement", slot, fwd, right)`) with the
    client slot passed explicitly: the engine never routes method calls (`self setrank`) to the
    dispatcher.
  * **Waypoint patrol, Bot Warfare ported** (`examples/bots/bots_nav.gsc`): BW's binary heap, A*
    over the graph with per-team path-usage penalties, `getNearestWaypoint[WithSight]`, and
    `_bot_internal`'s `movetowards` / `doWalk` (stuck = no progress for 3 s -> knife + jump at the
    goal + strafe into the freest of 8 traced directions; slow -> mantle jump). Graph:
    `maps/mp/mp_dome/wps_dome.gsc` (BW's 209 nodes, entry renamed `load_waypoints`).
  * Live (war, mp_dome, with a human on the server): 10 bots 5/5, visible, killable, walking
    node after node (32 nodes reached in a couple of minutes), 0 GSC errors. Known: brief
    micro-freezes while they walk (open).
* Removed: InfinityScript plugin `scripts/BotsSpawn.auto.dll` (kept as `.REMOVED` next to it).

## Rules learned the hard way (all verified by control runs)
* A stock script's slot equals its stock size: an override may not add a single line. Only 7 gametypes
  (`dm dd gun infect jugg tjugg oic`) happen to have room.
* A script the engine registers callbacks in (`_callbacksetup`, the gametype, the map script) cannot be
  replaced as a new script: registrations go to the copy and are lost -> "Server Shutdown" at map start.
* `codescripts/delete` and `codescripts/struct` are dependencies of other scripts: replacing them breaks
  the callers.
* `_globallogic` can be replaced (it is a dependency) but it is 173 lines of core gametype setup; `_tweakables`
  is the smallest safe early dependency and is what we ship.

## Not done
* Slot check for overrides of `_load`/`utility`-sized scripts is refusal-only (no slot growth).
* Loading without a restart (changed `.gsc` needs a map load).
* **Bot Warfare (`examples/bot_warfare`) is dead code** in this design - kept in git for reference, not shipped. BW's own `addBots()` is parked forever on
  `bot_wait_for_host()` (no human host on an empty dedicated), and a GSC `add_bot()` loop fights the dll pump
  for slot 0 (both claim the same slot -> only `bot1` ever appears). Spawn from the dll only; `mb.gsc` must
  call `_bw_adapter::bw_init` / `_bot::bw_init` (stock `::init` names resolve to the engine token and silently
  skip the whole chain).
* Bots connected != bots in the match: a state-5 slot still needs a team/class join. `BotsSpawn.cs`
  (InfinityScript) does that in the reference repo; moving it into the dll is the next step.
* Start the server with `Start-Dedicated-Server-Once.bat` (no restart loop). The stock bat's `goto SV` loop
  restarts the server on every exit and floods instances during debugging.
* `sv_maprotation` names a `.dspl` in `main/`; the recipe (`TDM_default.dsr` = `FFA_default.dsr` with
  `gameOpt gametype "war"`) must exist or the rotation fails to load.
