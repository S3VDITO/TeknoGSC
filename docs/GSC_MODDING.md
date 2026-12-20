# GSC modding on TeknoMW3 - what works and how

Verified on TeknoMW3 Server 2.8.1.0 (IW5 engine) with gsc-tool 1.6.2. Every rule below was checked
with Ghidra decompiles of the engine's script loader and VM, and with control runs on a live server.

## How a script gets loaded
* Put the **source** at `<game>\custom_scripts\<engine path>.gsc`, e.g. `custom_scripts\maps\mp\killstreaks\_my_streak.gsc`. Only `.gsc` files live there.
* When the engine first asks for `<engine path>`, the loader compiles the source in memory (gsc-tool, linked into `d3d9.dll`) and caches the result under `custom_scripts\.cache\`. Delete that folder to force a full recompile.
* **`gsc_cache` dvar** (`admin\Server.cfg`, read at startup): `1` (default) recompiles a source only when it is newer than its cache; `0` recompiles every source on every map load.
* `#include` is resolved against `custom_scripts\` (your other `.gsc` files) and `custom_scripts\stock\` (pre-compiled stock scripts shipped with the loader). Keep `stock\` as it is.
* A script is loaded on **first reference**: a `::` call from a script that is already loading. There is no preload. Every load is printed to the server console as `[GSC] loaded ...`; compile errors as `[GSC] ERROR in <file>: ...` (the script is skipped, the server keeps running).
* The engine asks for stock scripts **by token id** (`987` = `maps/mp/gametypes/_globallogic`). The loader translates ids to paths, so `custom_scripts\maps\mp\gametypes\_globallogic.gsc` is found when the engine asks for `987`.

## The entry point: one file, no overrides
The engine runs scripts from a fixed set of roots (the gametype and the map script); a brand-new script is never started by the engine. TeknoGSC's entry point is:

* **`maps/mp/gametypes/_tweakables.gsc`** = the stock script + one line in `init()`: `thread maps\mp\_tekno_entry::start();`
* The engine loads `_tweakables` itself (id 29) on every map and for every gametype, because `_globallogic::init()` - the first call of every gametype's `main()` - calls `_tweakables::init()`.
* `_tweakables` is a **dependency**: the engine registers nothing in its header, so the loader replaces it **wholesale as a brand-new script** (same name, all stock functions kept, no stock slot). No gametype, map, `_load` or `_callbacksetup` is touched.
* **`maps/mp/_tekno_entry.gsc`** is where scripts are started. Add `thread maps\mp\yourmod\yourscript::your_init();` there.

## Rules learned from the engine (do not fight them)
* **A stock script's slot equals its size.** An override (a pair `<name>` + `.code` next to the source, or a source that keeps the stock slot) can never add a line - not even a 14-byte call. The loader refuses an override that does not fit and says so in the console; it never loads a truncated stack. Only 7 gametypes (`dm dd gun infect jugg tjugg oic`) happen to have room; use `gsc_slotdump 1` to see every gametype's slot.
* **Scripts the engine registers callbacks in cannot be replaced as new scripts**: `_callbacksetup`, the gametype script, the map script. The registrations (`main`, `codecallback_*`) go to the replacement's header copy and are lost - the server shuts down cleanly before the map starts (verified with a byte-for-byte stock replacement).
* **Dependencies are replaced only if you keep all their functions**, because other scripts call them by id (`codescripts/delete`, `codescripts/struct`, `_utility`...).
* `_globallogic` can be replaced (it is a dependency) but it is the core gametype setup; `_tweakables` is the smallest safe early dependency and is what the entry point uses.

## Names: the one rule that matters
gsc-tool encodes a function name that exists in its built-in IW5 token table (`init`, `main`, `added`, `inlaststand`, ...) as a **numeric slot** instead of an inline name, and the engine resolves that slot to the STOCK function. This applies to both sides of a call: a caller is compiled to a slot lookup, so a callee whose `init` were emitted inline would never be reached (tried and reverted). So rename entry points in **your own** scripts: `my_init()`, `adv_init()`. Plain custom names are emitted inline and always resolve. (Inside a replaced stock script like `_tweakables`, keep the stock function names - the gametype calls `init` by its slot.)

## Cross-script calls
Always fully qualify: `maps\mp\killstreaks\_remotemissile::missileeyes( player, missile )`. Stock script ids agree with the engine, so calls into stock scripts just work. Avoid circular includes between new scripts.

## Killstreak overrides
* Killstreak entry points live in `level.killstreakfuncs["<streak>"]`. Install your override **after `prematch_over`** (stock `_killstreaks::init` resets the table during `Callback_StartGameType`). Signature: `tryuse( lifeid ) -> 1` (consume) or `0` (keep).
* Keep the stock contract: `validateusestreak()`, `setusingremote("remotemissile")`, and on the remote-control path call the stock `missileeyes()` for a clean exit. **`unlink()` the player from any drone/vehicle before `missileeyes`** - it does not do that itself.
* There is no killstreak called `pavelow` - the Pave Low is `helicopter_flares`.

## Known-good builtins (stock IW5)
`magicbullet`, `bullettrace`, `spawnplane`, `spawnhelicopter`, `playerlinkweaponviewtodelta`, `cameralinkto`/`controlslinkto`, `thermalvisionon/off`, `visionsetmissilecamforplayer`, `attackbuttonpressed`, `notifyonplayercommand`, `newclienthudelem`, `spawnfx`/`triggerfx`, `linkto`, `vehicle_setspeed`. Not builtins: `setspeed`, `maketurretoperable`, `playsoundatpos`, `getranknum`. `setrank` (364), `setarchive` (333), `addtestclient` (331) are stubbed by Tekno - the loader provides dispatchers.

## Things that bit us (killstreak scripts)
* A spawned helicopter does not move until `vehicle_setspeed()` is called; `setvehgoalpos()` alone does nothing.
* Do not put `endon("death")` on a damage-enabled helicopter before it is meant to die: the first damage kills the thread and leaves the player linked (VM crash at `0xDECA6`).
* `playerlinkto` takes one argument; `playerlinkedsetviewznear` / `playerlinkedsetusebaseangleforviewclamp` take `0`/`1`, not `true`/`false`.
* `setpoint`, `createfontstring`, `createicon` are GSC functions in `_hud_util`, not builtins: call them as `elem maps\mp\gametypes\_hud_util::setpoint(...)`.
* Turrets: `setsentryowner` + `setmode("manual")` to make one usable.

## Debugging
* The **server console** shows every script: `[GSC] compiled ...`, `[GSC] loaded ...`, `[GSC] ERROR in ...`, `[GSC] OVERRIDE REFUSED: ...`. The same lines go to `gsc_hook.log`, together with far-call resolution, `Com_Error` buffers and crash dumps (`CRASH eip=... read @...`).
* A compile error means the script is skipped and the engine falls back to stock - check the console before assuming an override "did not work".
* `unknown function` at load = a slot pair the engine cannot resolve (see "Names").
* `gsc_slotdump 1` in `admin\Server.cfg`: prints every gametype's stock stack/code slot once the server is up.
