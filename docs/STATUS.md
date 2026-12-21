# Status & roadmap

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
  * **dll feeds input** (`loader/botcmd.c`, `SV_BotUsercmd` hook): the mover reads the client's
    **stored** usercmd - `gclient+0x3368` (`pers.oldcmd`), shifted to `+0x333C` every think - not the
    block `SV_ExecUsercmd` copies. Injecting a hand-built cmd through `SV_ExecUsercmd` never moved
    the bots (they turned, held their gun, stood). The hook now edits `pers.oldcmd` in place and
    lets the stock trampoline run the think path. Layout (read from a human's live cmd): `+0x00`
    serverTime, `+0x04` buttons (`0x800000` W, `0x1000000` S, `0x2000000` A, `0x4000000` D),
    `+0x08/0x0C/0x10` pitch/yaw/roll as `ANGLE2SHORT(wanted - ps.delta_angles)`.
  * **GSC joins them** (`examples/bots/bots.gsc`, the only script): on `connected`, `menuresponse
    team_marinesopfor autoassign`, then `changeclass class0` only when unclassed - a changeclass on
    a spawned player re-runs the class menu and freezes the bot. `bots_init` guards against
    `_tweakables::init()` running twice (a second listener replayed the join for every bot and
    scrambled a joining human's team). A 2 s watchdog moves one bot to the smaller team if the
    split drifts past 5/5. Input calls go through the **function** slot (`setarchive("botmovement",
    slot, fwd, right)` / `"botangles"`) with the client slot passed explicitly: the engine never
    routes method calls (`self setrank`) to our dispatcher.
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
