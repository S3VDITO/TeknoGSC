# GSC modding on TeknoMW3 — what works and how

Verified on TeknoMW3 Server 2.8.1.0 (IW5 engine, patched `iw5mp_server.exe`) with gsc-tool 1.6.2.
Everything below was confirmed with Ghidra decompiles of the engine's script linker + live tests.

## How a script gets loaded
* Put the **source** at `<game>\custom_scripts\<engine path>.gsc`, e.g. `custom_scripts\maps\mp\killstreaks\_my_streak.gsc`.
* When the engine first asks for `<engine path>`, the loader compiles the source in memory (gsc-tool, linked into `d3d9.dll`) and caches the result as `<engine path>` (stack) + `<engine path>.code` (bytecode) next to it.
* On later starts the cache is reused. If the `.gsc` is newer than the cached `.code`, it is recompiled. Delete the two cache files to force it.
* `#include` is resolved against `custom_scripts\` (your other `.gsc` files) and `custom_scripts\stock\` (pre-compiled stock scripts, shipped with the loader). Keep `stock\` as it is.
* A script is loaded on **first reference**: a `::`-qualified call from a script that is already loading, or an override of a stock script by name. There is no explicit preload. Every load is printed to the server console as `[GSC] loaded ...`.
* Overriding a stock script by name (`maps/mp/gametypes/dm`) still uses a pre-compiled pair, because the override must fit the stock code slot. Build it with `gsc-tool.exe` + `tools\pack_gsc.py` (see README).
* The engine's linker walks each script's stack in bytecode order; gsc-tool's output is compatible **as is** (per-function blocks: `u32 codeLen | name entry | literals`). Do not post-process it.

## Names: the one rule that matters
gsc-tool encodes a function name that exists in its built-in IW5 token table (`init`, `main`, `added`, `inlaststand`, ...) as a **numeric slot** instead of an inline name. The engine resolves that slot to the STOCK function, not yours. So:
* Rename your entry points: `init()` -> `my_init()`, `main()` -> `my_main()`.
* In big mods, any function whose name collides with a stock token needs a prefix (`bw_init`, `adv_ride`...).
* Plain custom names (`do_foo`, `adv_predator_fire`) are emitted inline and always resolve.

This applies to **both sides of a call**. A caller (`maps\mp\bots\mb::init`) is compiled to a slot lookup for `init`; if the callee's `init` were emitted inline, the two would not connect and the call would silently go nowhere. We tried a compiler mode that emits inline names regardless — it broke exactly like that, so it is off. Rename the function instead.

## Cross-script calls
* Always fully qualify: `maps\mp\killstreaks\_remotemissile::missileeyes( player, missile )`.
* Stock script slots agree with the engine (`maps/mp/_utility` = 366), so calls into stock scripts just work.
* Avoid circular includes between new scripts; move shared helpers into a leaf script.

## Overriding stock scripts / killstreaks
* To override a stock script, deploy your version under the same engine name (e.g. `maps/mp/gametypes/dm`). It must fit the stock code slot (pack_gsc reports `code patched in place`).
* Killstreak entry points live in `level.killstreakfuncs["<streak>"]`. Install your override **after `prematch_over`** (stock `_killstreaks::init` does `level.killstreakfuncs = []` during `Callback_StartGameType`, which is after `main()`). Signature: `tryuse( lifeid ) -> 1` (consume) or `0` (keep).
* Keep the stock contract: `validateusestreak()`, `setusingremote("remotemissile")`, and on the remote-control path call the stock `missileeyes()` for a clean exit (it unlinks the camera, clears using-remote and re-enables controls). **`unlink()` the player from any drone/vehicle before `missileeyes`** — it does not do that itself.

## Known-good builtins (stock IW5)
`magicbullet`, `bullettrace`, `spawnplane`, `spawnhelicopter`, `playerlinkweaponviewtodelta`, `cameralinkto`/`controlslinkto`, `thermalvisionon/off`, `visionsetmissilecamforplayer`, `attackbuttonpressed`, `notifyonplayercommand`, `newclienthudelem`, `spawnfx`/`triggerfx`, `linkto`. `setrank` (364), `setarchive` (333), `addtestclient` (331) are stubbed by Tekno — the loader provides dispatchers.

## Debugging
* The **server console** shows every script: `[GSC] compiled ...`, `[GSC] loaded ...`, and compile errors as `[GSC] ERROR in <file>.gsc: ...`. The same lines go to `gsc_hook.log` in the game folder, together with far-call resolution, `Com_Error` buffers and crash dumps.
* A compile error means the script is skipped and the engine falls back to stock behaviour — check the console before assuming your override "did not work".
* `unknown function` at load = a slot pair the engine cannot resolve (rename, see above).
* If the server exits silently right after a streak: check you did not leave the player linked/frozen — use the stock end-ride paths.

## Things that bit us (killstreak scripts)
* A spawned helicopter does not move until `vehicle_setspeed()` is called; `setvehgoalpos()` alone does nothing.
* Do not put `endon("death")` on a damage-enabled helicopter before it is meant to die: the first damage kills the thread and leaves the player linked (VM crash at `0xDECA6`).
* `playerlinkto` takes one argument; `playerlinkedsetviewznear` / `playerlinkedsetusebaseangleforviewclamp` take `0`/`1`, not `true`/`false`.
* `setspeed` and `maketurretoperable` are not IW5 builtins. Use `vehicle_setspeed`, and `setsentryowner` + `setmode("manual")` to make a turret usable.
* `playsoundatpos` is not an IW5 builtin method; use `playlocalsound` / the sound entity calls the stock scripts use.
* Before handing the player to the stock `missileeyes()`, `unlink()` them from whatever they were attached to — it does not do that itself.
