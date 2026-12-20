# Advanced Predator (killstreak override)

Replaces the stock `predator_missile` killstreak. The player rides a Predator drone above the map
(thermal view, AC-130 overlay, free look) for 15 s. **+attack** launches a Predator missile from the
drone along the crosshair and the player takes control of it (stock missile control). Times out
cleanly after 15 s.

GSC port of `RemoteMissile.cs` from [InfectedServer](https://github.com/S3VDITO/InfectedServer).

## Install
Drop `_adv_predator.gsc` into `custom_scripts/maps/mp/killstreaks/` and make sure it is started:
`adv_init()` is called from `maps/mp/bots/mb.gsc`, which the `dm` override calls at the end of `main()`.
The override of `level.killstreakfuncs["predator_missile"]` is installed on `prematch_over` (stock
`_killstreaks::init` resets the table before that).

## Notes
* The entry point is `adv_init`, not `init` — see `docs/GSC_MODDING.md`, "Names".
* The ride is `playerlinkweaponviewtodelta` + thermal; the handover is the stock `missileeyes()`, and the player is `unlink()`ed from the drone first.
