# Killstreaks on spawn

A `maps/mp/gametypes/dm` override (stock script plus two additions): every player gets UAV, Predator,
Pave Low and Precision Airstrike on every spawn, and `maps\mp\bots\mb::init()` is threaded at the end
of `main()` so other mods can be started from one place.

## Install
This one overrides a **stock** script, so it ships as a pre-compiled pair (`dm` + `dm.code` in
`dist/custom_scripts/maps/mp/gametypes/`). Copy both. `dm.gsc` next to them is the source, for reading
and editing.

To change it, edit `dm.gsc`, compile with `gsc-tool.exe -m comp -g iw5 -s pc -w <dir> maps/mp/gametypes/dm.gsc`
and run `python tools/pack_gsc.py compiled/iw5/dm.gscbin maps/mp/gametypes/dm <game>/custom_scripts`.
The new bytecode must fit the stock code slot (`pack_gsc.py` reports `code patched in place`).
