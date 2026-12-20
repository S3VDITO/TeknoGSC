# TeknoGSC — custom GSC modding for TeknoMW3 dedicated servers

**GSC modding for TeknoMW3 (MW3) dedicated servers.** Drop a `.gsc` file into `custom_scripts/`, start the server — the loader compiles it and the stock IW5 engine runs it. No compiler to install, no manual packing.

Until now the only way to mod a TeknoMW3 server was C# plugins through InfinityScript. Custom GSC scripts could not be loaded. TeknoGSC closes that gap: new scripts, cross-script calls, and overrides of stock scripts (gametypes, killstreak handlers, ...).

Works with the stock TeknoMW3 dedicated server (`iw5mp_server.exe` via `TeknoMW3_Server_Launcher.exe`). Scripts are compiled in-process by [xensik's gsc-tool](https://github.com/xensik/gsc-tool) (GPL-3.0), linked into the loader.

## What this is — and what it is not

**This is for TeknoMW3.** The loader, the examples and the engine notes target the TeknoMW3 dedicated server (IW5 engine, `iw5mp_server.exe`) only. It is not a general CoD modding tool and nothing here has been tested on any other client.

* **TeknoMW3 is the first (and only) target.** As far as we could find, no public GSC loader for TeknoMW3 existed before (Dec 2026).
* **GSC modding already exists on other IW5 clients.** Plutonium IW5 and AlterWare IW5-Mod load GSC natively. If you are on those clients you do not need this loader — the example scripts may still be useful, but they have not been tested there.
* **This is not "GSC for every closed CoD engine."** Other Call of Duty titles have different engines and different bytecode. Nothing in this project applies to them.
* **What is reusable is the method.** The IW5 engine is closed-source; the loader was built by reverse-engineering its script linker and teaching it to load gsc-tool output, plus restoring builtins Tekno had stubbed. That approach is documented in `docs/GSC_MODDING.md` and `loader/`, and could be repeated for another closed engine that gsc-tool can already compile for — but each engine is its own reverse-engineering effort.

## Quick start

1. Copy `d3d9.dll` into the game folder (next to `iw5mp_server.exe`).
2. Copy the `custom_scripts/` folder from `dist/` into the game folder.
3. Start the server as usual. The console shows every script as it loads:
   ```
   [GSC] compiled maps/mp/killstreaks/_adv_predator.gsc -> 894 bytes bytecode
   [GSC] loaded maps/mp/killstreaks/_adv_predator (new script, 894 bytes)
   ```
4. Join and use the killstreaks: they are given on every spawn (see *Killstreaks on spawn*).

## Write your own script

1. Put `custom_scripts/maps/mp/yourmod/thing.gsc` next to the others. The folder layout mirrors the engine's script paths.
2. Start the server. The first time the engine asks for `maps/mp/yourmod/thing`, the loader compiles it.
3. Edit the file and restart the server — a source newer than its compiled copy is recompiled automatically.

```gsc
// custom_scripts/maps/mp/yourmod/thing.gsc
#include maps\mp\_utility;

thing_init()
{
    iprintln( "thing: loaded" );
}
```

Rules of thumb (details and the reasons behind them in `docs/GSC_MODDING.md`):

* **Rename entry points.** `init`, `main`, `added` and other well-known stock names are compiled as engine token slots and resolve to the *stock* function, not yours. Use `thing_init`, `my_main`.
* **Qualify every cross-script call**: `maps\mp\killstreaks\_remotemissile::missileeyes( player, missile )`.
* **Your script is loaded when something references it** — a `::` call from another script. There is no explicit preload.
* **Install killstreak overrides after `prematch_over`**: stock `_killstreaks::init` resets `level.killstreakfuncs` during `Callback_StartGameType`.
* **`#include` needs the stock includes.** Keep the `custom_scripts/stock/` folder as shipped; it holds the pre-compiled stock scripts the compiler resolves against.

A compile error is printed to the server console and in `gsc_hook.log`, and the script is skipped:

```
[GSC] ERROR in maps/mp/yourmod/thing.gsc: [ERROR]: ... line 5: ...
```

### If you would rather compile by hand

`gsc-tool.exe -m comp -g iw5 -s pc -w <dir>` plus `loader/pack_gsc.py` still work. Their output is byte-identical to what the loader produces.

## Examples

| Example | What it does |
|---|---|
| **Advanced Predator** (`examples/advanced_predator`) | Replaces the Predator killstreak: ride a drone with thermal view and an AC-130 overlay, `+attack` fires a guided Predator missile you control. 15 s timer. |
| **Advanced Pave Low** (`examples/advanced_pavelow`) | Hooks the Pave Low (`helicopter_flares`): a helicopter flies in, you control its minigun turret, fly it with **WASD**, toggle thermal with **R / E**. A stinger hit destroys it. |
| **Killstreaks on spawn** (`examples/killstreaks_on_spawn`) | A `maps/mp/gametypes/dm` override: every player gets UAV, Predator, Pave Low and Precision Airstrike on spawn. Also the place where other scripts are started from (`maps/mp/bots/mb`). |

The Pave Low and Predator are GSC ports of `PaveLow.cs` and `RemoteMissile.cs` from [InfectedServer](https://github.com/S3VDITO/InfectedServer).

## Layout

* `dist/` — what you install: `d3d9.dll` + `custom_scripts/` (examples as sources, `stock/` includes)
* `examples/` — the same scripts with a README each
* `loader/` — loader source (C) + the in-process compiler bridge (C++) + `build.bat`
* `third_party/gsc-tool/` — the parts of gsc-tool the loader builds against, and the patch on top of upstream
* `tools/` — `gsc-tool.exe`, `pack_gsc.py` (manual compile path)
* `docs/` — `GSC_MODDING.md` (rules and engine notes), `STATUS.md`

## Build

Requirements: Visual Studio 2022 or 2026 with the *Desktop development with C++* workload (x86 tools), Windows SDK. `premake5` is downloaded on first run.

```
loader\build.bat
```

Builds gsc-tool as static libraries, then `dist\d3d9.dll`.

## Status

| Feature | State |
|---|---|
| Drop-in `.gsc`, compiled by the loader | works |
| Override stock scripts (`dm`) | works |
| Killstreak overrides (Predator, Pave Low) | works, tested in game |
| `addtestclient()` restored | experimental — bot work is in progress, not stable |

Dedicated server only. Do not put `d3d9.dll` into the game client. Back up your game folder before installing.

Community contributions welcome — PRs with new examples (killstreaks, gametypes, HUD mods) are the best way to help.

## License

This project is licensed under the **GNU General Public License v3.0** (see `LICENSE`). The in-process compiler is [xensik's gsc-tool](https://github.com/xensik/gsc-tool) (GPL-3.0, © xensik), linked statically into `d3d9.dll`.

`custom_scripts/stock/` contains pre-compiled stock game scripts, included only so the compiler can resolve `#include` directives; rights to those belong to their owners.
