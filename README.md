# TeknoGSC — GSC modding **and Bot Warfare bots** for TeknoMW3 dedicated servers

**Two things in one `d3d9.dll`:** a GSC loader (drop a `.gsc` file into `custom_scripts/`, start the server, the stock IW5 engine runs it) and a port of [ineedbots' **Bot Warfare**](https://github.com/ineedbots/iw5_bot_warfare) — 10 bots that join teams, take classes, patrol the map's own waypoints, fight bots *and* humans, play objectives (dom / sd / hq), throw grenades, use killstreaks (UAV, remote-controlled Predator, helicopters) and chat. Controlled entirely from `admin/Server.cfg`.

Until now the only way to mod a TeknoMW3 server was C# plugins through InfinityScript, and the only bots were dumb test clients. TeknoGSC closes both gaps: new scripts, cross-script calls, overrides of stock scripts (gametypes, killstreak handlers, ...), and the first real bots on TeknoMW3.

Works with the stock TeknoMW3 dedicated server (`iw5mp_server.exe` via `TeknoMW3_Server_Launcher.exe`). Scripts are compiled in-process by [xensik's gsc-tool](https://github.com/xensik/gsc-tool) (GPL-3.0), linked into the loader.

**Demo video** ([youtube.com/watch?v=pbmk2TJUf2g](https://youtu.be/pbmk2TJUf2g)) — bots fighting on a live server. Recorded on an earlier build: the in-game lag/stutter visible in the video has been fixed since (v0.5.3 filters the log noise that caused it), so on a current build you will not see that behaviour.

## What this is — and what it is not

**This is for TeknoMW3.** The loader, the examples and the engine notes target the TeknoMW3 dedicated server (IW5 engine, `iw5mp_server.exe`) only. It is not a general CoD modding tool and nothing here has been tested on any other client.

* **TeknoMW3 is the first (and only) target.** As far as we could find, no public GSC loader for TeknoMW3 existed before (Dec 2026).
* **GSC modding already exists on other IW5 clients.** Plutonium IW5 and AlterWare IW5-Mod load GSC natively. If you are on those clients you do not need this loader — the example scripts may still be useful, but they have not been tested there.
* **This is not "GSC for every closed CoD engine."** Other Call of Duty titles have different engines and different bytecode. Nothing in this project applies to them.
* **What is reusable is the method.** The IW5 engine is closed-source; the loader was built by reverse-engineering its script linker and teaching it to load gsc-tool output, plus restoring builtins Tekno had stubbed. That approach could be repeated for another closed engine that gsc-tool can already compile for — but each engine is its own reverse-engineering effort.

## Quick start — bots (the usual reason to install this)

1. Grab `TeknoGSC_vX.Y.Z.zip` from [Releases](https://github.com/S3VDITO/TeknoGSC/releases) (the `release-bots` package).
2. Back up the game folder. Copy `d3d9.dll` next to `iw5mp_server.exe` (dedicated server only — never into the client), `custom_scripts/` and `main/*.dsr` into the game folder.
3. `admin/Server.cfg`: `seta sv_maxclients 14` and **`seta bots_add 10`** — bots are **off by default**, this line switches them on. Every other dvar is optional: `admin/Server.cfg.bots-snippet.txt` lists them all (team, balancing, skill, streaks, chat, grenades, debug).
4. Start with `Start-Dedicated-Server-Once.bat`. `gsc_hook.log` (next to the exe) shows the bots: `BOTS: waypoints mp_dome 209 nodes`, `BOTS: join bot_Vasily`, `BOTS: spawn`, `BOTS: fired`, `BOTS: ks bot_Oleg missile steer`...

   Bots get **random unique nicknames** (`bot_Vasily`, `bot_Sputnik`, ...) - always containing the `bot` substring the script detector relies on, never duplicated among the live bots (a `custom_scripts/bot_names.txt` file, one name per line, overrides the built-in pool).

### Botfill - the server is always full

Set `seta bots_add 17` (or any number): the server keeps that many bots connected and **always leaves one seat open for humans**. When a real player joins, one bot is kicked (clean engine kick through `bots_manage`); when they leave, a fresh bot joins within a second (new random nickname). Implemented as a tiny watcher script (`maps/mp/botfill.gsc`, threaded from `_tekno_entry`) that translates the live human count into the `bots_add` dvar - both sides (the dll pump that connects and `bots_manage` that kicks the surplus) are the proven mechanisms, no new engine interaction.


Gametypes: `war`, `dm`, `dom`, `sd`, `koth` (hq), `sab`, `ctf` — pick one in `main/default.dspl` (`mp_dome,dom_default,1`). Maps: every stock and DLC map has waypoints. Map rotation works; bots rejoin on the next map. Change `bots_add` at any time from the console: raise it to add bots (one per second), lower it to kick the surplus.

**Bots are visible in the in-game server browser and count as players.** The Tekno client patch hides every browser row with ping `999` (the fake-client convention), so bots used to be subtracted from the player count. The loader hooks the engine's ping calculation (`SV_CalcPings`) and gives bots a real-looking ping (50), so the browser — and any LOOP0000 banner — counts them like humans. The in-game scoreboard (Tab) is a different code path and still shows 999.

## Quick start — GSC modding

1. Copy `d3d9.dll` into the game folder (next to `iw5mp_server.exe`).
2. Copy the `custom_scripts/` folder from `dist/` into the game folder.
3. Start the server as usual. The console shows every script as it loads:
   ```
   [GSC] compiled maps/mp/gametypes/_tweakables.gsc -> 2374 bytes bytecode
   [GSC] loaded maps/mp/gametypes/_tweakables (new script, 2374 bytes)
   [GSC] loaded maps/mp/_tekno_entry (new script, 120 bytes)
   ```
4. Join and use the killstreaks: they are given on every spawn.

**No overrides.** The entry point is `maps/mp/gametypes/_tweakables.gsc` (the stock script plus one line) - the engine loads it on every map and for every gametype, and it starts everything else. Your gametype setting, maps, `_load` and `_callbacksetup` are untouched.

### Write your own script

1. Put the **source** at `<game>\custom_scripts\<engine path>.gsc`, e.g. `custom_scripts/maps/mp/yourmod/thing.gsc`. The folder layout mirrors the engine's script paths. Only `.gsc` files live there.
2. Start it from `custom_scripts/maps/mp/_tekno_entry.gsc`: add `thread maps\mp\yourmod\thing::thing_init();`
3. Restart the server (or change the map). The first time the engine asks for the script, the loader compiles it. Edit the file and restart - it is recompiled immediately. The loader keeps a **content-hash compile cache**: a source (and its whole `#include` closure) compiles only when its digest changes, so map loads are fast and *nothing stale can ever be served* - an edited file or include always changes the hash. Kill switch: `GSC_COMPILE_CACHE=0` recompiles every source on every map load, the old way.

```gsc
// custom_scripts/maps/mp/yourmod/thing.gsc
#include maps\mp\_utility;

thing_init()
{
    iprintln( "thing: loaded" );
}
```

How loading works:

* `#include` is resolved against `custom_scripts\` (your scripts) and `custom_scripts\stock\` (pre-compiled stock scripts shipped with the loader — **keep that folder as it is**).
* A script is loaded on **first reference**: a `::` call from a script that is already loading. There is no preload. Every load prints `[GSC] loaded ...`; compile errors print `[GSC] ERROR in <file>: ...` (the script is skipped, the server keeps running).
* The engine asks for stock scripts **by token id** (`987` = `maps/mp/gametypes/_globallogic`). The loader translates ids to paths, so `custom_scripts\maps\mp\gametypes\_globallogic.gsc` is found when the engine asks for `987`.

### Rules the engine enforces (do not fight them)

* **Rename entry points in your own scripts.** gsc-tool encodes a function name that exists in its IW5 token table (`init`, `main`, `added`, ...) as a numeric slot, and the engine resolves that slot to the *stock* function — both when calling and when being called. Use `thing_init`, `my_main`. Inside a replaced stock script (like `_tweakables`) keep the stock names — the gametype calls `init` by its slot. `unknown function` at load = a name that resolved to a stock slot.
* **A stock script's slot equals its stock size.** An override may not add a single line. The loader refuses an override that does not fit and says so; it never loads a truncated stack. Only 7 gametypes (`dm dd gun infect jugg tjugg oic`) happen to have room; `gsc_slotdump 1` in `admin/Server.cfg` prints every gametype's slot.
* **Scripts the engine registers callbacks in cannot be replaced as new scripts**: `_callbacksetup`, the gametype script, the map script. The registrations (`main`, `codecallback_*`) go to the replacement's header copy and are lost — the server shuts down cleanly before the map starts (verified). `_tweakables` is a dependency, the engine registers nothing in its header, so the entry point can replace it wholesale.
* **Dependencies are replaced only if you keep all their functions** — other scripts call them by id (`codescripts/delete`, `codescripts/struct`, `_utility`...). `_globallogic` is replaceable but is 173 lines of core gametype setup; `_tweakables` is the smallest safe early dependency.
* **Qualify every cross-script call**: `maps\mp\killstreaks\_remotemissile::missileeyes( player, missile )`. Avoid circular includes between new scripts.

Killstreak overrides:

* Entry points live in `level.killstreakfuncs["<streak>"]`. Install your override **after `prematch_over`** (stock `_killstreaks::init` resets the table during `Callback_StartGameType`). Signature: `tryuse( lifeid ) -> 1` (consume) or `0` (keep).
* Keep the stock contract: `validateusestreak()`, `setusingremote("remotemissile")`, and on the remote-control path call the stock `missileeyes()` for a clean exit — and **`unlink()` the player from any drone/vehicle first**. There is no killstreak called `pavelow` — the Pave Low is `helicopter_flares`.

Known-good stock builtins: `magicbullet`, `bullettrace`, `spawnplane`, `spawnhelicopter`, `playerlinkweaponviewtodelta`, `cameralinkto`/`controlslinkto`, `thermalvisionon/off`, `visionsetmissilecamforplayer`, `attackbuttonpressed`, `notifyonplayercommand`, `newclienthudelem`, `spawnfx`/`triggerfx`, `linkto`, `vehicle_setspeed`. **Not** builtins: `setspeed`, `maketurretoperable`, `playsoundatpos`, `getranknum`; `setpoint`/`createfontstring`/`createicon` are GSC functions in `_hud_util` (call them as `elem maps\mp\gametypes\_hud_util::setpoint(...)`). `setrank` (364), `setarchive` (333), `addtestclient` (331) are stubbed by Tekno — the loader provides dispatchers.

Gotchas that bit real scripts: a spawned helicopter does not move until `vehicle_setspeed()`; do not `endon("death")` on a damage-enabled helicopter before it is meant to die (first damage kills the thread and leaves the player linked — VM crash); `playerlinkto` takes one argument, `playerlinkedsetusebaseangleforviewclamp` takes `0`/`1` not `true`/`false`; turrets need `setsentryowner` + `setmode("manual")`.

### Debugging

* The **server console** (and `gsc_hook.log` next to the exe) shows everything: `[GSC] compiled ...`, `[GSC] loaded ...`, `[GSC] ERROR in ...`, `[GSC] OVERRIDE REFUSED: ...`, far-call resolution, `Com_Error` buffers and crash dumps (`CRASH eip=... read @...`). A compile error means the script is skipped and the engine falls back to stock — check the console before assuming an override "did not work".
* `gsc_slotdump 1` in `admin/Server.cfg` prints every gametype's stock stack/code slot once the server is up.
* `games_mp.log` is not written on this Tekno build (`logfile 2`); KPIs come from `gsc_hook.log`. The log is append-only: slice from the last `Server started - map`.

## Custom gametypes — rewrite any gametype (Infected example)

You can **rewrite a stock gametype's behavior entirely** with your own GSC. The trick that makes it clean: a *tiny bridge* overrides the stock script (it must fit the stock slot — the engine registers callbacks in that header), and **all the real logic lives in a new script with no size limit**:

```
custom_scripts/maps/mp/gametypes/infect.gsc   <- 152-byte bridge: every stock entry point delegates
custom_scripts/maps/mp/infect_custom.gsc      <- the actual gametype, your rules, no limit
```

Our live server runs exactly this: **zombies with an empty pistol + throwing knife (they knife, never shoot) running 1.5x speed, 2 starting infected, 100 HP survivors, and the last survivor is armed with an AC-130 105 mm howitzer** — playable together with the bots (they join the mode natively). The stock decompiled sources this is built from: [S3VDITO/iw5-scripts](https://github.com/S3VDITO/iw5-scripts) (our fork of the full IW5 script dump — every gametype and system script, decompiled by gsc-tool).

Every rule is a dvar in `admin/Server.cfg` — no rebuild:

| dvar | what | default | stock |
|---|---|---|---|
| `scr_infect_custom_initial` | starting infected (the draft converts this many) | 2 | 1 |
| `scr_infect_custom_survivorhp` | survivor max health | 100 | 100 |
| `scr_infect_custom_zombiespeed` | infected speed multiplier | 1.5 | 1.0 |
| `scr_infect_custom_drafttime` | seconds before the first draft | 8 | 8 |
| `scr_infect_custom_zombiegun` | the zombie's pistol (secondary slot, emptied) | `iw5_p99` | `iw5_fmg9` |
| `scr_infect_custom_zombieattach` | its attachment | `none` | — |
| `scr_infect_custom_roguegun` | the last survivor's reward | `ac130_105mm_mp` | — |
| `scr_infect_custom_rogueammo` | rounds for it | 2 | — |

Set `scr_infect_custom_zombiegun` and `..._zombieattach` to `none` for bare-handed zombies, `scr_infect_custom_roguegun` to `none` to turn the reward off. Two bot-side rules are hard-wired because they are the mode's shape: the infected never fire (`bots_aim_can_fire`, the knife is their weapon) and bots are never moved between teams mid-round (`bots_balance` skips infect).

How to make your own:

1. Grab a stock gametype source from [S3VDITO/iw5-scripts](https://github.com/S3VDITO/iw5-scripts) (`maps/mp/gametypes/<gt>.gsc`).
2. Copy it to `custom_scripts/maps/mp/<gt>_custom.gsc` and prefix its functions (`inf_main` -> your `main` bridge calls it). Engine-token names (`init`, `main`, callbacks...) must be prefixed **in the logic file** — a token call resolves to the stock function, not your copy.
3. Make `custom_scripts/maps/mp/gametypes/<gt>.gsc` a bridge: one delegating stub per stock function, stock names kept.
4. Compile sizes: the bridge must be **smaller** than the stock script (the loader refuses overrides that grow; only `dm dd gun infect jugg tjugg oic` have spare room). The logic file has no limit.
5. Change the map — the loader compiles both and swaps the slot. Rotate to that gametype and play.

## The bots — Bot Warfare for TeknoMW3

A port of **Bot Warfare for IW5** by [INeedGames / ineedbots](https://github.com/ineedbots) (used with credit — thank you for releasing it the way you did). Everything runs as GSC on the stock engine; the dll only supplies what the engine has no builtins for: connecting test clients, feeding their input (movement, buttons, **weapon select**), and writing the per-map waypoint selector.

| Subsystem | State | Where |
|---|---|---|
| Connect / join / classes (`bots_add`, `bots_team`, 5v5 balancing) | works, live | `loader/addtestclient.c`, `bots.gsc` |
| Navigation: Bot Warfare's A* over per-map waypoints, 36 maps / 8338 nodes | works, live | `bots_nav.gsc`, `maps/mp/<map>/wps_*.gsc` |
| Aim + 7 skill presets, fire discipline, reload, ADS, knife, semi-auto taps | works, live | `bots_aim.gsc`, `bots_weapon.gsc` |
| Objectives: dom cap / defend, sd get bomb / escort / plant / defuse / guard, hq cap / defend, camp / follow | works, live | `bots_objective.gsc` |
| Grenades: cooked frag at the last seen position, grenade waypoints, throw-back, fleeing | works, live | `bots_grenade.gsc` |
| Killstreaks: earned like a player's; UAV, **remote-steered Predator**, helicopter; AC-130 / gunners / crates / deployables ported | works, live (uav / predator / helicopter verified) | `bots_killstreak.gsc` |
| Chat (quickmessages on kill / death / grenade / stuck) | works, live | `bots_chat.gsc` |
| Map rotation (the loader re-delivers scripts, the pump re-arms the slots) | works, live | `loader/hook_core.h`, `addtestclient.c` |
| Bots visible in the in-game server browser (ping fix) | works, live | `loader/addtestclient.c` (`SV_CalcPings` hook) |
| Bots vs humans | on by default (`bots_play_against_humans 1`) | `bots.gsc` |
| Killcam, waypoint editor | not ported | — |

Dvars (`admin/Server.cfg`, all changeable at run time): `bots_add`, `bots_team`, `bots_balance`, `bots_join_delay`, `bots_skill` (0 easy / 1 normal / 2 hard / 10 random / 11..17 Bot Warfare's own 1..7), `bots_play_against_humans`, `bots_ks_streaks`, `bots_ks_type`, `bots_main_chat`, `bots_play_nade`, `bots_grenade_flee`, `bots_play_obj`, `bots_play_camp`, `bots_debug` (0..3 — the log volume!). The full list with comments: `dist/release-bots/admin/Server.cfg.bots-snippet.txt`.

### How the bots were made to work on a stock engine

The IW5 engine was never meant to be driven this way. Every one of these cost a night and is documented with addresses in the sources: the usercmd button mask lives at `cmd+0x04` (not `+0x08`, which is the view), the stock `SV_BotUsercmd` generator (`testClients_do*`) injects random buttons unless switched off, the weapon select a human does with `+actionslot 4` is `usercmd+0x14`, GSC `switchtoweapon` *aborts the calling thread* on a test client, bot-to-bot visibility needs `sighttracepassed`, the engine fixes up every far call of a script at load (so the waypoint selector is one far call into a loader-written script), and a map change drops every script and re-primes the bot slots. The loader also hooks `SV_CalcPings` so the browser counts bots (see Quick start).

### Porting more Bot Warfare code — hard rules (each cost hours)

1. **Never name a function `init`, `main`, `target`, `aim`, `reload`, `connected`, `spawned`, `walk`, ...** — any stock engine/GSC token compiles to the engine's own function and the call silently goes elsewhere. Prefix everything: `bots_<name>`.
2. **Angles only through `self setplayerangles(...)`** — the stock player method. Writing angles into the usercmd is offset by `ps.delta_angles` per bot. `vectortoangles` pitch is `[0..360)`, `getplayerangles` is `[-90..90]` — normalise before turning.
3. **Movement / buttons through the dll dispatcher, FUNCTION slot with the slot number:**
   `setarchive( "botmovement", slot, forward, right )` (-127..127, forward>40 = W, <-40 = S), `setarchive( "botaction", slot, "+attack" | "+ads" | "+gostand" | "+melee" | "+reload" ... )`, `setarchive( "botweapon", slot, "weapon_name" )`, `setarchive( "botstop", slot )` — where `slot = self getentitynumber()`. Method calls never reach the dispatcher. **Never `self switchtoweapon(...)` on a bot** — the builtin aborts the calling thread when the name is not in the inventory.
4. **`is_bot()` does not exist** — use `self bots_is_bot()`.
5. **Do NOT touch `ps.pm_type` / `sess.sessionState` / spawn from the dll or script** — forcing "playing" makes bots invisible to clients.
6. **No `printconsole` in a loop faster than ~1 s.** `Log()` is a synchronous write on the game thread; 10 bots every 50 ms froze the server. Log events only.
7. Every per-bot thread: `self endon( "death" ); self endon( "disconnect" );` — release `+attack`/`W` on `"death"`.
8. BW's `self.bot.*` skill structs do not exist: keep state as `self.bots_<thing>`, init in `bots_<area>_init`, reset on spawn. Constants on `level.bots_*` — **`#define` does NOT work** (gsc-tool turns it into a lower-cased local variable).
9. GSC cannot index a string (`name[0]`) — use `getsubstr`. No short-circuit assumptions; guard arrays with `isdefined`. Fully qualify cross-script calls: `maps\mp\bots_nav::AStarSearch(...)`.
10. Button masks (verified in Pmove): attack `0x1`, melee `0x4`, use `0x8`, reload `0x10`, jump `0x400`, crouch `0x200` held, prone `0x100` held, ADS `0x800`, holdbreath `0x2000`.

### Known limits (honest list)

* ~1 in 5 server starts dies at "Starting Server" with `eip=00593D33` — an engine bug (null `ui_currentFeederMapIndex` read in `Com_Frame`) that happens with the stock `d3d9.dll` too. Start again.
* A human joining during the first ~15 s (while the bots connect) may be kicked once — join again (unproven collision in `SV_DirectConnect`'s dup check; the pump never takes the last 2 slots).
* Waypoint quality per map is upstream Bot Warfare data, verified in game on a handful of maps (dome / alpha exercised live).
* Killstreak gunners / crates / deployables are ported but were not earned in a test run (set `bots_ks_streaks` to exercise them; the bot streak triple is UAV / Predator / helicopter). Killcam and the waypoint editor are not ported.
* No human-client play test was done by the author before release — feedback welcome.

## Examples

All sources live in `examples/` and ship compiled-ready in `dist/custom_scripts/`. Copy `dist/custom_scripts/` into the game folder and start the server — the loader compiles them. Start your own from `_tekno_entry.gsc`.

| Example | What it does |
|---|---|
| **Entry point** (`examples/entry_point`) | `_tweakables.gsc` (stock + one line) and `_tekno_entry.gsc`: how every TeknoGSC script is started, with no overrides. `_tekno_entry` starts the Predator/Pave Low overrides, the spawn HUD, killstreaks on spawn and the bots — remove what you do not want. |
| **Spawn HUD** (`examples/spawn_hud`) | A welcome HUD on every spawn: glowing title, player name, fades in and out after 4 s. Edit strings/timings in `spawn_hud_init()`. |
| **Advanced Predator** (`examples/advanced_predator`) | Replaces the Predator killstreak: ride a drone with thermal view and an AC-130 overlay, `+attack` fires a guided Predator missile you control. 15 s timer. GSC port of `RemoteMissile.cs` from [InfectedServer](https://github.com/S3VDITO/InfectedServer). |
| **Advanced Pave Low** (`examples/advanced_pavelow`) | Hooks the Pave Low (`helicopter_flares`): a helicopter flies in, you control its minigun turret, fly it with **WASD**, toggle thermal with **R / E**. A stinger hit destroys it. GSC port of `PaveLow.cs`. |
| **Killstreaks on spawn** (in `_tekno_entry.gsc`) | Every player gets UAV, Predator, Pave Low and Precision Airstrike on spawn. |
| **Bots** (`examples/bots`) | The Bot Warfare port, one file per subsystem (`bots.gsc` join/spawn, `bots_nav.gsc` A*, aim/weapons/objectives/grenades/killstreaks/chat). |

## Layout

* `dist/` — what you install: `d3d9.dll`, `custom_scripts/` (the entry point, the bots, 36 waypoint files, `stock/` includes), `main/*.dsr` rulesets; `dist/release-bots/` is the release package
* `examples/bots/` — the Bot Warfare port (source of truth; `compile_all.sh` copies it into `dist/custom_scripts/`)
* `examples/bot_warfare/` — ineedbots' original IW5 sources, for reference
* `examples/` (others) — the GSC examples
* `loader/` — loader source (C) + the in-process compiler bridge (C++) + `build.bat`
* `third_party/gsc-tool/` — the parts of gsc-tool the loader builds against, and the patch on top of upstream
* `tools/` — `gsc-tool.exe`, `compile_all.sh` (compiles every bots script the way the loader does), `import_waypoints.py` (regenerates the waypoint files from upstream), `bots_smoke.ps1` (start → run → stop → KPI summary: the test rig behind every "works, live" above)

## Build

Requirements: Visual Studio 2022 or 2026 with the *Desktop development with C++* workload (x86 tools), Windows SDK. `premake5` is downloaded on first run.

```
loader\build.bat
```

Builds gsc-tool as static libraries, then `dist\d3d9.dll`. `loader\build.bat release` builds with `TEKNO_NO_BOTS` into `dist\release\` (plain GSC loader — no bot pump, no input dispatcher; for servers that want the loader without the bots). `tools/gsc-tool.exe -m comp -g iw5 -s pc -w <dir>` plus `loader/pack_gsc.py` compile by hand; `tools/compile_all.sh` compiles the whole bots tree. Their output is byte-identical to what the loader produces.

## Status

| Feature | State |
|---|---|
| Entry point with no overrides (`_tweakables` + `_tekno_entry`) | works on every map and gametype, tested in game |
| Drop-in `.gsc`, compiled by the loader (no cache, recompiled every map load) | works |
| Brand-new scripts of any size | works |
| Killstreak overrides (Predator, Pave Low) | works, tested in game |
| **Bots — Bot Warfare ported** | connect / navigate / aim / weapons / objectives / grenades / killstreaks / chat / map rotation / browser visibility all live; war / dm / dom / sd / koth / sab / ctf on every stock and DLC map, 8-minute stress runs with 0 script errors |

Current release: **v0.6.0** — see [Releases](https://github.com/S3VDITO/TeknoGSC/releases). Releases live on GitHub only; nothing versioned is stored in this repository.

Dedicated server only. Do not put `d3d9.dll` into the game client. Back up your game folder before installing.

Community contributions welcome — PRs with new examples (killstreaks, gametypes, HUD mods) are the best way to help.

## Credits

* **Bot Warfare** — the bots are a port of [ineedbots' Bot Warfare for IW5](https://github.com/ineedbots/iw5_bot_warfare) by **INeedGames / ineedbots** (ineedbots@outlook.com). Its README says it best: *"Feel free to use code, host on other sites, host on servers, mod it and merge mods with it, just give credit where credit is due!"* Thank you. The waypoint data (36 maps, 8338 nodes) is theirs; `tools/import_waypoints.py` regenerates it from their repository.
* **Bot Warfare's own lineage** (quoted from its README): tinkie101's 2012 alterIWnet bots, PeZBot (CoD4), apdonato's RSE bots, the CoD4x team.
* **gsc-tool** — [xensik's gsc-tool](https://github.com/xensik/gsc-tool) (GPL-3.0, © xensik) compiles the scripts in-process; it is linked statically into `d3d9.dll`.
* **AddTestClient know-how** — master131's Steam 1.9.461 AddTestClient (ItsMods) and NTAuthority's IW4M work, as noted in `loader/addtestclient.c`.
* **Pave Low / Predator examples** — GSC ports of `PaveLow.cs` and `RemoteMissile.cs` from [InfectedServer](https://github.com/S3VDITO/InfectedServer).
* **TeknoMW3** — by the TeknoGods team; this project needs their client/server and would not exist without it.

## License

This project is licensed under the **GNU General Public License v3.0** (see `LICENSE`).

`custom_scripts/stock/` contains pre-compiled stock game scripts, included only so the compiler can resolve `#include` directives; rights to those belong to their owners. Call of Duty: Modern Warfare 3 is Activision's / Infinity Ward's; this project is a fan modding tool and is not affiliated with them.
