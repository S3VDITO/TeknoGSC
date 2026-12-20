# GSC modding on TeknoMW3 — what works and how

Verified on TeknoMW3 Server 2.8.1.0 (IW5 engine, patched `iw5mp_server.exe`) with gsc-tool 1.6.2.
Everything below was confirmed with Ghidra decompiles of the engine's script linker + live tests.

## Loading
* Custom scripts live in `<game>\custom_scripts\<engine path>` (stack) + `.code` (bytecode), produced by `tools\pack_gsc.py` from a gsc-tool `.gscbin`.
* A script is loaded on **first reference**: a `::`-qualified call or `#include` from an already loading script, or an override of a stock script by name. There is no explicit preload.
* The engine's linker walks each script's stack in bytecode order; gsc-tool's output is compatible **as is** (per-function blocks: `u32 codeLen | name entry | literals`). Do not post-process it.

## Names: the one rule that matters
gsc-tool encodes a function/script name that exists in its built-in IW5 token table (e.g. `init`, `main`, `added`, `inlaststand`) as a **numeric slot** instead of an inline name. The engine resolves that slot to the STOCK function, not yours. So:
* Rename your entry points: `init()` -> `my_init()`, `main()` -> `my_main()`.
* In big mods, any function whose name collides with a stock token needs a prefix (`bw_init`, `adv_ride`...).
* Plain custom names (`do_foo`, `adv_predator_fire`) are emitted inline and always resolve.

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
* `gsc_hook.log` in the game folder: script loads, far-call resolution, `Com_Error` buffers, crash dumps.
* "unknown function" at load = a slot pair the engine cannot resolve (rename, see above).
* If the server exits silently right after a streak: check you did not leave the player linked/frozen — use the stock end-ride paths.
