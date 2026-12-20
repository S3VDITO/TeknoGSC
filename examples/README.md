# Examples

These are the scripts shipped in `dist/custom_scripts/`, as sources. Copy the whole `dist/custom_scripts/` folder into the game folder and start the server - the loader compiles them.

| Folder | Script | What it is |
|---|---|---|
| `entry_point` | `maps/mp/gametypes/_tweakables.gsc` | **The entry point.** The stock script plus one line that starts `_tekno_entry`. |
| `entry_point` | `maps/mp/_tekno_entry.gsc` | Where every TeknoGSC script is started from. Start your own scripts here. |
| `spawn_hud` | `maps/mp/_spawn_hud.gsc` | Welcome HUD on every spawn. |
| `advanced_predator` | `maps/mp/killstreaks/_adv_predator.gsc` | Predator killstreak override (drone ride + guided missile). |
| `advanced_pavelow` | `maps/mp/killstreaks/_adv_pavelow.gsc` | Pave Low killstreak override (flyable helicopter + remote minigun). |
