# Status & roadmap

## Release builds

* `v0.5.3` - the map-change kick/connect loop fixed (bots rejoin the next map and fight; verified dome ->
  alpha -> dome -> alpha with 0 kicks), stutter reduced (status-table noise filtered, per-decision debug
  lines off by default, log 3x smaller). `dist\release-bots\`, zip on the GitHub release.

* `v0.5.2` **BOTS - Bot Warfare ported, server-config controlled** - `dist\release-bots\` (zip `dist\TeknoGSC_v0.5.2.zip`,
  attached to the GitHub release): the dll, the port (aim / weapons / objectives / grenades / killstreaks /
  chat), 36 waypoint files, `main\*.dsr` for dom / sd / koth / sab / ctf / tdm / ffa, the once-launcher,
  `admin\Server.cfg.bots-snippet.txt`. Bots are **off by default** (`bots_add 0`); `seta bots_add N` in
  `admin\Server.cfg` switches them on, changeable at run time (raise = add, lower = kick). Killstreaks live:
  UAV consumed, Predator remote-steered, helicopter called (the dll feeds the client's weapon-select
  field `usercmd+0x14`; GSC `switchtoweapon` aborts a bot's thread). Map rotation verified with bots.
  Everything below is history.

* `v0.5.0` **BOTS - Bot Warfare ported** - `dist\release-bots\` (zip `dist\TeknoGSC_v0.5.0.zip`): the dev dll +
  the Bot Warfare port (aim/skill, weapons, objectives, grenades, chat) + waypoints for 36 maps through
  the loader-written selector + `main\<gt>_default.dsr` for dom / sd / koth / sab / ctf + the once-launcher.
  Live on mp_dome / mp_alpha / mp_hardhat / mp_seatown / mp_village / mp_underground / mp_carbon in
  war / dm / dom / sd / koth: bots join 5v5, pick classes with a frag and a smoke, patrol the map's own
  waypoints, acquire targets (BW sight trace), fire with BW's skill presets, reload, knife, throw frags at
  the last seen position, capture / defend flags (dom flag counts change all game), get the bomb, escort,
  plant, defuse, cap HQs, and chat. Map rotation works (dome -> alpha -> dome verified: the loader re-delivers the scripts, the pump re-arms the slots). Killstreaks live: UAVs consumed, predator remote-steered and detonated, helicopter called (the dll feeds the client's weapon-select field, usercmd+0x14). Killcam and the waypoint editor are not ported; humans are targeted (bots_play_against_humans 1) but no human client test yet.

* `v0.4.0` **BOTS preview** - `dist\release-bots\` (zip `dist\TeknoGSC_v0.4.0.zip`): the dev dll +
  `bots.gsc` / `bots_nav.gsc` / `mp_dome\wps_dome.gsc` + `main\TDM_default.dsr` (5 armed default
  classes) + the once-launcher + a README with the honest known-issues list. Everything the bot
  work proved live is in it; everything open is listed in `docs\BOTS_BUGLOG.md`.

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
    `SV_ExecUsercmd(client, &cmd)`, which copies it to `client+0x20E94` and only THEN runs the think;
    `0x476460` refreshes `pers.cmd` (`gclient+0x333C`) FROM `client+0x20E94` every frame. Writing into
    `gclient+0x333C` was therefore always overwritten. The hook patches the engine's own stack cmd
    in place, BEFORE the copy. STACK-CMD LAYOUT (stock `SV_BotUsercmd` 0x4EC5F0 with `cmd=[esp+8]`
    after `add esp,0x14`, and `ClientThink_player` 0x475C70): `+0x04` serverTime (0x4EC500),
    `+0x08` **buttons** (`test [cmd+8],0x800` at 0x475D17), `+0x0C/0x10/0x14` view (float, stored to
    `gentity+0x138..0x140`), `+0x1C` forwardmove, `+0x1D` rightmove, `+0x24` `[botstate+0x370]`.
    Rules that cost a night each: keep the stock `serverTime` (a cmd with `buttons` in the
    serverTime slot reads as "from the future" and the engine TAKES THE WEAPON AWAY 1.25 s after
    spawn); buttons are at `+0x08`, not `+0x00` (the stock's `or [cmd],1` at `+0x00` is the bot
    flag word); W/S/A/D are the `+0x1C/+0x1D` move bytes, `attack` `0x1` is a button.
  * **angles go through the stock `setplayerangles()`**, not the cmd: the cmd's yaw is applied on
    top of `ps.delta_angles` and every bot ended up a constant offset off its heading. Pitch from
    `vectortoangles` is `[0..360)` and playerangles is `[-90..90]`: normalise before turning or the
    bots stare into the sky.
  * **Do NOT touch `ps.pm_type` / `sess.sessionState` from the dll** (makes bots invisible).
  * **Bots need real classes**: a test client has an empty playerdata blob, `class0` resolves to
    nothing and the stock class menu takes the gun. `bots_setclasses()` writes 5 custom classes into
    the bot's playerdata (BW `setClasses`), join with `custom1..5`; `main/TDM_default.dsr` also has 5
    armed default classes.
  * **They fight**: `bots_target` (BW target_loop: FOV cone, bullettrace to j_head, reaction,
    memory) + `bots_aim` (BW bot_lookat: turn over aim_time with a minimum step so it converges,
    `+attack` when dot >= fire_dot). The patrol stops for an enemy only when the bot can engage
    (has a gun, in range); a human on the server is never targeted (dev mode). Live: bots kill
    each other, 5/5, visible, killable.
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
