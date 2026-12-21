# Status & roadmap

## Works
* **Entry point with no overrides**: `maps/mp/gametypes/_tweakables.gsc` (stock + one line) is loaded by the
  engine on every map and gametype and starts `maps/mp/_tekno_entry.gsc`. Verified in game.
* Brand-new scripts of any size (killstreak overrides 0.9-1.5 KB, HUD, ...), compiled by the loader.
* `gsc_cache` dvar (`admin\Server.cfg`): `1` recompile only when a source is newer, `0` recompile every map load.
* `gsc_slotdump 1`: prints the stock stack/code slot of every gametype (overrides must fit).
* An override that does not fit its stock slot is refused with a console message, never loaded truncated.
* **10 test clients auto-connect from the dll, no GSC involved** (`loader/addtestclient.c`, ported 1:1 from
  `InfinityScript/native/gsc_hook`): `BotPump` runs every `SV_Frame` on the game thread, connects one bot per
  second from `svs.time` 15 s (`AUTO_BOTS 10`), deferred `SV_ClientBegin` then `SV_ClientEnterWorld` one
  frame apart. Verified live on TeknoMW3 2.8.1.0 dedicated, `war` on `mp_dome`, **0 GSC scripts**: all 10 reach
  `state 5`, 0 drops, 0 VM errors, server stable past the old reliable-overflow minute.
* `bot_teams.gsc` (GSC, optional, started from `_tekno_entry`): 5-vs-5 watchdog that moves one bot per tick
  through the stock `menuresponse team_marinesopfor -> changeclass` flow (the same call `BotsSpawn.cs` makes).
  **Not yet verified in game** - it is detached in `_tekno_entry.gsc` for the dll-only test.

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
* **Bot Warfare + dll auto-spawn do not compose yet.** BW's own `addBots()` is parked forever on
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
