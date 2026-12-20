# Advanced Pave Low (killstreak override)

Hooks the stock `helicopter_flares` killstreak (the stock Pave Low). A Pave Low helicopter flies in
from afar to above the player. The player controls its minigun turret (`remotecontrolturret` +
`playerlinkweaponviewtodelta`, view from the turret) and flies the helicopter with **WASD**
(`setvehgoalpos` / `setgoalyaw`). **R / E** toggles thermal vision. A stinger hit destroys it.

GSC port of `PaveLow.cs` from [InfectedServer](https://github.com/S3VDITO/InfectedServer).

## Install
Drop `_adv_pavelow.gsc` into `custom_scripts/maps/mp/killstreaks/`; `adv_pavelow_init()` is called from
`maps/mp/bots/mb.gsc`. The override of `level.killstreakfuncs["helicopter_flares"]` is installed on `prematch_over`.

## Notes
* There is no killstreak called `pavelow` in the stock table — the Pave Low is `helicopter_flares`.
* The helicopter needs `vehicle_setspeed()` or it will not move.
