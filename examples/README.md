# Examples

These are the scripts shipped in `dist/custom_scripts/`, as sources. Copy them (or the whole `dist/custom_scripts/` folder) into the game folder and start the server — the loader compiles them.

| Folder | Script | Engine path |
|---|---|---|
| `advanced_predator` | `_adv_predator.gsc` | `maps/mp/killstreaks/_adv_predator` |
| `advanced_pavelow` | `_adv_pavelow.gsc` | `maps/mp/killstreaks/_adv_pavelow` |
| `killstreaks_on_spawn` | `dm.gsc` | `maps/mp/gametypes/dm` (override) |

`maps/mp/bots/mb.gsc` (in `dist/custom_scripts/maps/mp/bots/`) is the shared entry point: the `dm` override calls `maps\mp\bots\mb::init()`, which starts the killstreak scripts. Put your own `thread maps\mp\yourmod::your_init();` there.
