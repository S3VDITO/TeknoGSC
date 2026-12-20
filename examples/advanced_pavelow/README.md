# Advanced Pave Low (killstreak override)

Hooks the stock `helicopter_flares` killstreak (the stock Pave Low). A Pave Low helicopter flies in
from afar to above the player; the player controls its minigun turret (`RemoteControlTurret` +
`PlayerLinkWeaponViewToDelta`, view from the turret) and flies the heli with **WASD**
(`SetVehGoalPos` / `SetGoalYaw`). **R / E** toggles thermal vision. A stinger hit destroys it.

Direct GSC port of InfectedServer's `PaveLow.cs` (one GSC function per C# method).
Deployed as `custom_scripts/maps/mp/killstreaks/_adv_pavelow` + `.code`. Entry: `adv_pavelow_init()`
is called from `maps/mp/bots/mb.gsc` (`init`), which the gametype script calls at the end of `main()`.
Override is installed on `prematch_over` (stock `_killstreaks::init` resets the funcs table before that).

Lesson learned: a spawned helicopter needs `vehicle_setspeed()` before `setvehgoalpos()` moves it;
do not put `endon("death")` on the heli before it is damage-enabled — the first damage kills the
thread and leaves the player linked (VM crash).
