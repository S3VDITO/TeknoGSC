# Status & roadmap

## Works
* Drop-in `.gsc` sources: compiled by the loader on first use, cached, recompiled when the source changes.
* Overrides: gametype `dm` (killstreaks on spawn), killstreak handlers `predator_missile` (Advanced Predator) and `helicopter_flares` (Advanced Pave Low) — tested in game.
* `addtestclient()` restored (real client slots; CS_ACTIVE, gentity, ClientSpawn).

## In progress
* Bot Warfare runtime stability (VM cursor corruption after the 2nd bot's `add_bot`; see the InfinityScript repo, `native/bot_warfare/SESSION_STATE.md`). Bot scripts are not shipped here yet.

## Not done
* Compiling stock-script overrides (like `dm`) in-process. They still need `gsc-tool.exe` + `pack_gsc.py`, because the bytecode has to fit the stock code slot.
* Loading without a restart. Scripts are compiled at map load; a changed `.gsc` needs a restart (or a map change).

## Ideas
* More examples: custom gametypes, HUD mods, new killstreaks, admin commands.
* A gsc-tool mode that is safe for custom scripts without renaming (`init` etc.). A first attempt broke the caller/callee link — see `docs/GSC_MODDING.md`, "Names".
