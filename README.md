# TeknoGSC — custom GSC modding for TeknoMW3 dedicated servers

**GSC modding is now possible on TeknoMW3 (MW3) dedicated servers.** This project ships a loader (`d3d9.dll` proxy) that lets the stock IW5 engine load **custom compiled GSC scripts** from a `custom_scripts/` folder — including brand-new scripts that don't exist in the game, cross-script `::` calls, overrides of stock scripts (gametypes, killstreaks, ...) — plus a growing set of example mods and the tooling to build your own.

Works with **xensik's gsc-tool** (compile `.gsc` -> `.gscbin`) and the stock TeknoMW3 dedicated server (`iw5mp_server.exe` via `TeknoMW3_Server_Launcher.exe`).

## What this is — and what it is not

**This is for TeknoMW3.** The loader, the examples and the engine notes target the TeknoMW3 dedicated server (IW5 engine, `iw5mp_server.exe`) only. It is not a general CoD modding tool and nothing here has been tested on any other client.

* **TeknoMW3 is the first (and only) target.** Until now the only modding path on TeknoMW3 was C# plugins through InfinityScript; GSC scripts could not be loaded. TeknoGSC closes that gap. As far as we could find, no public GSC loader for TeknoMW3 existed before (Dec 2026).
* **GSC modding already exists on other IW5 clients.** Plutonium IW5 and AlterWare IW5-Mod load GSC natively. If you are on those clients you do not need this loader — the example scripts may still be useful, but they have not been tested there.
* **This is not "GSC for every closed CoD engine."** Other Call of Duty titles have different engines, different bytecode and (mostly) no compiler support in gsc-tool. Nothing in this project applies to them.
* **What is reusable is the method.** The IW5 engine is closed-source; the loader was built by reverse-engineering its script linker (per-function stack blocks, token slots, far-call tables, the VM fetch) and teaching it to load gsc-tool output, plus restoring builtins Tekno had stubbed. That approach is documented in `docs/GSC_MODDING.md` and `loader/`, and could be repeated for another closed engine that gsc-tool can already compile for — but each engine is its own reverse-engineering effort.

## Highlights
* **Custom scripts loader** — stock linker compatible: far calls, inline names, stock slot pairs, stack/code patched into the engine's script pipeline at load time.
* **Override stock scripts** — replace `maps/mp/gametypes/dm`, killstreak handlers (`level.killstreakfuncs[...]`), anything.
* **`addtestclient()` restored** — the engine builtin Tekno stubbed; real CS_ACTIVE bot slots (work in progress on Bot Warfare port, see `docs/STATUS.md`).
* **Examples**: Advanced Predator (drone ride + guided missile), Advanced Pave Low (flyable helicopter + remote minigun turret), Killstreaks on spawn.

## Quick start
1. Copy `dist/d3d9.dll` into the game folder (next to `iw5mp_server.exe`).
2. Copy the `custom_scripts/` folder from an example into the game folder.
3. Start the server (`TeknoMW3_Server_Launcher.exe` as usual). The loader logs to `gsc_hook.log`.

## Build your own script
```
tools\gsc-tool.exe -m comp -g iw5 -s pc -w <workdir> maps\mp\mymod.gsc
python tools\pack_gsc.py compiled\iw5\mymod.gscbin maps/mp/mymod <game>\custom_scripts
```
Rules of thumb (details in `docs/GSC_MODDING.md`): custom scripts are loaded on first reference; rename your entry points (`init` -> `my_init`) because gsc-tool encodes well-known stock names as engine slots; qualify every cross-script call with the full `path::func`; install overrides of stock killstreak handlers after `prematch_over`.

## Layout
* `dist/` — loader binaries (d3d9.dll) + `custom_scripts/` ready-to-copy examples
* `examples/` — GSC sources + `.gscbin` + build notes
* `tools/` — gsc-tool, `pack_gsc.py` (deploy), `build_d3d9.bat` (loader source)
* `loader/` — full loader source (C)
* `docs/` — modding guide, engine notes, status/roadmap

## Status
| Feature | State |
|---|---|
| Custom GSC scripts load & link | ✅ stable |
| Override stock scripts | ✅ |
| Killstreak override (predator) | ✅ (advanced predator example) |
| `addtestclient()` / bots | 🔄 Bot Warfare port links & runs; runtime stability in progress |
| IS (InfinityScript) alongside | ✅ |

Community contributions welcome — PRs with new examples (killstreaks, gametypes, HUD mods) are the best way to help.
