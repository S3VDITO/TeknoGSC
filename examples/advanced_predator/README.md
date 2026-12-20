# Advanced Predator (killstreak override)

Replaces the stock `predator_missile` killstreak: the player rides a Predator drone above the map
(thermal view, ac130 overlay, free look) for 15 s; **+attack** launches a Predator missile from the
drone along the crosshair and the player takes control of it (stock missile control). Timers out
cleanly after 15 s. Based on InfectedServer's `RemoteMissile.cs` (C#/IS) ported to GSC.

Files: `_adv_predator.gsc` (source), `_adv_predator.gscbin` (compiled, gsc-tool 1.6.2),
deployed as `custom_scripts/maps/mp/killstreaks/_adv_predator` + `.code`. Entry: `adv_init()` is
called from `maps/mp/bots/mb.gsc` (`mb::init`), which the gametype script calls at the end of `main()`.
Override is installed on `prematch_over` (stock `_killstreaks::init` resets the funcs table before that).
