# TeknoGSC — GSC modding **and Bot Warfare bots** for TeknoMW3 dedicated servers

**Two things in one `d3d9.dll`:** a GSC loader (drop a `.gsc` file into `custom_scripts/`, start the server, the stock IW5 engine runs it) and a port of [ineedbots' **Bot Warfare**](https://github.com/ineedbots/iw5_bot_warfare) — 10 bots that join teams, take classes, patrol the map's own waypoints, fight bots *and* humans, play objectives (dom / sd / hq), throw grenades, use killstreaks (UAV, remote-controlled Predator, helicopters) and chat. Controlled entirely from `admin/Server.cfg`.

Until now the only way to mod a TeknoMW3 server was C# plugins through InfinityScript, and the only bots were dumb test clients. TeknoGSC closes both gaps: new scripts, cross-script calls, overrides of stock scripts (gametypes, killstreak handlers, ...), and the first real bots on TeknoMW3.

Works with the stock TeknoMW3 dedicated server (`iw5mp_server.exe` via `TeknoMW3_Server_Launcher.exe`). Scripts are compiled in-process by [xensik's gsc-tool](https://github.com/xensik/gsc-tool) (GPL-3.0), linked into the loader.

## What this is — and what it is not

**This is for TeknoMW3.** The loader, the examples and the engine notes target the TeknoMW3 dedicated server (IW5 engine, `iw5mp_server.exe`) only. It is not a general CoD modding tool and nothing here has been tested on any other client.

* **TeknoMW3 is the first (and only) target.** As far as we could find, no public GSC loader for TeknoMW3 existed before (Dec 2026).
* **GSC modding already exists on other IW5 clients.** Plutonium IW5 and AlterWare IW5-Mod load GSC natively. If you are on those clients you do not need this loader — the example scripts may still be useful, but they have not been tested there.
* **This is not "GSC for every closed CoD engine."** Other Call of Duty titles have different engines and different bytecode. Nothing in this project applies to them.
* **What is reusable is the method.** The IW5 engine is closed-source; the loader was built by reverse-engineering its script linker and teaching it to load gsc-tool output, plus restoring builtins Tekno had stubbed. That approach is documented in `docs/GSC_MODDING.md` and `loader/`, and could be repeated for another closed engine that gsc-tool can already compile for — but each engine is its own reverse-engineering effort.

## Quick start — bots (the usual reason to install this)

1. Grab `TeknoGSC_vX.Y.Z.zip` from [Releases](https://github.com/S3VDITO/TeknoGSC/releases) (the `release-bots` package).
2. Back up the game folder. Copy `d3d9.dll` next to `iw5mp_server.exe` (dedicated server only — never into the client), `custom_scripts/` and `main/*.dsr` into the game folder.
3. `admin/Server.cfg`: `seta sv_maxclients 14` and **`seta bots_add 10`** — bots are **off by default**, this line switches them on. Every other dvar is optional: `admin/Server.cfg.bots-snippet.txt` lists them all (team, balancing, skill, streaks, chat, grenades, debug).
4. Start with `Start-Dedicated-Server-Once.bat`. `gsc_hook.log` (next to the exe) shows the bots: `BOTS: waypoints mp_dome 209 nodes`, `BOTS: join bot1`, `BOTS: spawn`, `BOTS: fired`, `BOTS: ks bot6 missile steer`...

Gametypes: `war`, `dm`, `dom`, `sd`, `koth` (hq), `sab`, `ctf` — pick one in `main/default.dspl` (`mp_dome,dom_default,1`). Maps: every stock and DLC map has waypoints. Map rotation works; bots rejoin on the next map. Change `bots_add` at any time from the console: raise it to add bots (one per second), lower it to kick the surplus.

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

## Write your own script

1. Put `custom_scripts/maps/mp/yourmod/thing.gsc` next to the others. The folder layout mirrors the engine's script paths.
2. Start it from `custom_scripts/maps/mp/_tekno_entry.gsc`: add `thread maps\mp\yourmod\thing::thing_init();`
3. Restart the server (or change the map). The first time the engine asks for the script, the loader compiles it. Edit the file and restart - **every source is recompiled on every map load** (no script cache, nothing stale can ever be served).

```gsc
// custom_scripts/maps/mp/yourmod/thing.gsc
#include maps\mp\_utility;

thing_init()
{
    iprintln( "thing: loaded" );
}
```

Rules of thumb (details and the reasons behind them in `docs/GSC_MODDING.md`):

* **Rename entry points in your own scripts.** `init`, `main`, `added` and other stock names compile to engine token slots and resolve to the *stock* function. Use `thing_init`, `my_main`.
* **Qualify every cross-script call**: `maps\mp\killstreaks\_remotemissile::missileeyes( player, missile )`.
* **Your script is loaded when something references it** - a `::` call from another script. There is no preload.
* **Install killstreak overrides after `prematch_over`**: stock `_killstreaks::init` resets `level.killstreakfuncs` during `Callback_StartGameType`.
* **Keep the `custom_scripts/stock/` folder** as shipped: the compiler resolves `#include` against it.
* **An override of a stock script may not grow**: the engine gives it exactly its stock size. The loader refuses one that does not fit and says so. Prefer a new script started from `_tekno_entry`.

A compile error is printed to the server console and in `gsc_hook.log`, and the script is skipped:

```
[GSC] ERROR in maps/mp/yourmod/thing.gsc: [ERROR]: ... line 5: ...
```

### If you would rather compile by hand

`tools/gsc-tool.exe -m comp -g iw5 -s pc -w <dir>` plus `loader/pack_gsc.py` still work (`tools/compile_all.sh` compiles the whole bots tree). Their output is byte-identical to what the loader produces.

## Examples

| Example | What it does |
|---|---|
| **Entry point** (`examples/entry_point`) | `_tweakables.gsc` (stock + one line) and `_tekno_entry.gsc`: how every TeknoGSC script is started, with no overrides. Start your own scripts here. |
| **Spawn HUD** (`examples/spawn_hud`) | A welcome HUD on every spawn: glowing title, player name, fades in and out. |
| **Advanced Predator** (`examples/advanced_predator`) | Replaces the Predator killstreak: ride a drone with thermal view and an AC-130 overlay, `+attack` fires a guided Predator missile you control. 15 s timer. |
| **Advanced Pave Low** (`examples/advanced_pavelow`) | Hooks the Pave Low (`helicopter_flares`): a helicopter flies in, you control its minigun turret, fly it with **WASD**, toggle thermal with **R / E**. A stinger hit destroys it. |
| **Killstreaks on spawn** (in `_tekno_entry.gsc`) | Every player gets UAV, Predator, Pave Low and Precision Airstrike on spawn. |

The Pave Low and Predator are GSC ports of `PaveLow.cs` and `RemoteMissile.cs` from [InfectedServer](https://github.com/S3VDITO/InfectedServer).

## The bots — Bot Warfare for TeknoMW3

A port of **Bot Warfare for IW5** by [INeedGames / ineedbots](https://github.com/ineedbots) (used with credit — thank you for releasing it the way you did). Everything runs as GSC on the stock engine; the dll only supplies what the engine has no builtins for: connecting test clients, feeding their input (movement, buttons, **weapon select**), and writing the per-map waypoint selector.

**Demo video** ([youtube.com/watch?v=pbmk2TJUf2g](https://youtu.be/pbmk2TJUf2g)) — bots fighting on a live server. Recorded on an earlier build: the in-game lag/stutter visible in the video has been fixed since (v0.5.3 filters the log noise that caused it), so on a current build you will not see that behaviour.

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
| Bots vs humans | on by default (`bots_play_against_humans 1`) | `bots.gsc` |
| Killcam, waypoint editor | not ported | — |

Known limits (honest list, details and the full history in `docs/BOTS_BUGLOG.md`): ~1 in 5 server starts dies at "Starting Server" with `eip=00593D33` — an engine bug that happens with the stock `d3d9.dll` too, start again; a human joining during the first ~15 s (while the bots connect) may be kicked once — join again; the server browser may not count the bots; waypoint quality per map is upstream Bot Warfare data, verified in game on a handful of maps; the killstreak gunners / crates / deployables are ported but were not earned in a test run (set `bots_ks_streaks` to exercise them). No human-client play test was done by the author before release — feedback welcome.

Dvars (`admin/Server.cfg`, all changeable at run time): `bots_add`, `bots_team`, `bots_balance`, `bots_join_delay`, `bots_skill` (0 easy / 1 normal / 2 hard / 10 random / 11..17 Bot Warfare's own 1..7), `bots_play_against_humans`, `bots_ks_streaks`, `bots_ks_type`, `bots_main_chat`, `bots_play_nade`, `bots_grenade_flee`, `bots_play_obj`, `bots_play_camp`, `bots_debug` (0..3 — the log volume!). The full list with comments: `dist/release-bots/admin/Server.cfg.bots-snippet.txt`.

### How the bots were made to work on a stock engine

The IW5 engine was never meant to be driven this way. Every one of these cost a night and is documented with addresses in the sources: the usercmd button mask lives at `cmd+0x04` (not `+0x08`, which is the view), the stock `SV_BotUsercmd` generator (`testClients_do*`) injects random buttons unless switched off, the weapon select a human does with `+actionslot 4` is `usercmd+0x14`, GSC `switchtoweapon` *aborts the calling thread* on a test client, bot-to-bot visibility needs `sighttracepassed`, the engine fixes up every far call of a script at load (so the waypoint selector is one far call into a loader-written script), and a map change drops every script and re-primes the bot slots. `docs/BOTS_BUGLOG.md` is the diary; `tools/rizin_*.log` are the disassembly notes.

## Layout

* `dist/` — what you install: `d3d9.dll`, `custom_scripts/` (the entry point, the bots, 36 waypoint files, `stock/` includes), `main/*.dsr` rulesets; `dist/release-bots/` is the release package
* `examples/bots/` — the Bot Warfare port, one file per subsystem (`PORT_CONTRACT.md` is the rule book every line follows)
* `examples/bot_warfare/` — ineedbots' original IW5 sources, for reference
* `examples/` (others) — the GSC examples with a README each
* `loader/` — loader source (C) + the in-process compiler bridge (C++) + `build.bat`
* `third_party/gsc-tool/` — the parts of gsc-tool the loader builds against, and the patch on top of upstream
* `tools/` — `gsc-tool.exe`, `compile_all.sh` (compiles every bots script the way the loader does), `import_waypoints.py` (regenerates the waypoint files from upstream), `bots_smoke.ps1` (start → run → stop → KPI summary: the test rig behind every "works, live" above), `rizin_*.log` (reverse-engineering notes)
* `docs/` — `GSC_MODDING.md` (rules and engine notes), `STATUS.md`, `BOTS_BUGLOG.md` (every bug, its cause, its addresses)

## Build

Requirements: Visual Studio 2022 or 2026 with the *Desktop development with C++* workload (x86 tools), Windows SDK. `premake5` is downloaded on first run.

```
loader\build.bat
```

Builds gsc-tool as static libraries, then `dist\d3d9.dll`.

## Status

| Feature | State |
|---|---|
| Entry point with no overrides (`_tweakables` + `_tekno_entry`) | works on every map and gametype, tested in game |
| Drop-in `.gsc`, compiled by the loader | works |
| Brand-new scripts of any size | works |
| Killstreak overrides (Predator, Pave Low) | works, tested in game |
| **Bots — Bot Warfare ported** | see the table above: connect / navigate / aim / weapons / objectives / grenades / killstreaks / chat / map rotation all live, war / dm / dom / sd / koth / sab / ctf on 9 maps, 8-minute stress runs with 0 script errors |

Current release: **v0.5.2** — see [Releases](https://github.com/S3VDITO/TeknoGSC/releases). The diary of what broke and why is `docs/BOTS_BUGLOG.md`.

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
