# Entry point (one file, no overrides)

`_tweakables.gsc` is the TeknoGSC entry point. It is the stock `maps/mp/gametypes/_tweakables`
plus exactly one line at the top of `init()`:

```gsc
thread maps\mp\_tekno_entry::start();
```

## Why this works everywhere

* The engine loads `_tweakables` **by itself**, by token id (29), on every map and for every gametype.
* `_globallogic::init()` - the first call in every gametype's `main()` - calls `_tweakables::init()`, so our
  line runs before anything else in the gametype.
* `_tweakables` is a **dependency**: the engine registers nothing in its header (unlike the gametype,
  the map script and `_callbacksetup`). So it can be **replaced wholesale as a brand-new script**:
  same name, all stock functions kept, no stock slot, no override. The loader sizes it like a new script.

No gametype, map, `_load` or `_callbacksetup` is touched. `g_gametype` stays whatever the server uses.

## What `_tekno_entry.gsc` starts today
`maps\mp\killstreaks\_adv_predator`, `_adv_pavelow`, `maps\mp\_spawn_hud`, killstreaks on spawn, and
`maps\mp\bots\mb::bw_init()` (Bot Warfare). Remove or comment out what you do not want.

## Start your own scripts

Edit `maps/mp/_tekno_entry.gsc`:

```gsc
thread maps\mp\yourmod\yourscript::your_init();
```

## What NOT to replace

Do not use this trick on `_callbacksetup`, the gametype script or the map script: the engine registers
`main()` / `codecallback_*` in their headers, and a replacement loses those (verified: clean
"Server Shutdown" before the map starts). Do not use it on scripts other scripts depend on by id
unless you keep all of their functions.
