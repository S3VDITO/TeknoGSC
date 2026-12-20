# Status & roadmap

## Works
* Custom script loading/linking (per-function stack blocks, inline names, stock slot pairs).
* Overrides: gametype `dm` (killstreaks on spawn), killstreak handlers `predator_missile` (Advanced Predator) and `helicopter_flares` (Advanced Pave Low).
* `addtestclient()` restored (real client slots; CS_ACTIVE, gentity, ClientSpawn).
* Bot Warfare (ineedbots) links and starts; bots enter the world and `connected()` runs.

## In progress
* Bot Warfare runtime stability (VM cursor corruption after the 2nd bot's `add_bot`; see InfinityScript repo `native/bot_warfare/SESSION_STATE.md`).
* Advanced predator: polish the exit (re-enable weapons via the stock killstreak waiter).

## Ideas
* More examples: custom gametypes, HUD mods, new killstreaks (drone swarm, napalm), admin commands.
* GUI packer; gsc-tool fork with a "Tekno" mode (no stock token slots for custom files).
