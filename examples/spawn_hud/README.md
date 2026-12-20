# Welcome HUD on spawn

On every spawn: a glowing title scales in at the top, the player's name slides in under it, a line
under that; everything drifts up and fades out after 4 seconds. Started from `maps/mp/_tekno_entry.gsc`.

Edit the strings and timings in `spawn_hud_init()` (`level.spawn_hud_title`, `level.spawn_hud_subtitle`,
`level.spawn_hud_hold`).
