# Killstreaks on spawn

A `maps/mp/gametypes/dm` override (stock decompile + two additions): every player gets UAV,
Predator and Precision Airstrike on every spawn (`ks_give`), and `maps\mp\bots\mb::init()` is
threaded at the end of `main()` so other mods can hook in from one place.
Deployed as `custom_scripts/maps/mp/gametypes/dm` + `.code` (compiled with gsc-tool, deployed with pack_gsc.py).
