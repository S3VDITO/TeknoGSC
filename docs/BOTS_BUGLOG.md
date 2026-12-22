# Bot work - bug log (2026-12-21/22 session)

Every entry was found live on TeknoMW3 2.8.1.0 dedicated (`war`, `mp_dome`) and is stated with the
evidence that proved it. "Fixed in" = the commit; "open" = known, not fixed.

Working baseline to come back to: **`4e66e04`** - 10 bots, 5/5, armed, patrol the waypoint graph,
pick targets, shoot and kill each other, a human on the server is never targeted.

## Fixed - input / movement

| # | Symptom | Root cause (how it was found) | Fixed in |
|---|---|---|---|
| 1 | Bots turn, hold their gun, never walk | The engine's usercmd does not live in `gclient+0x333C`. `SV_BotUsercmd` builds a zero cmd on the stack and calls `SV_ExecUsercmd(client,&cmd)`, which copies it to `client+0x20E94` and only then runs the think; `0x476460 -> 0x4E9030` refreshes `pers.cmd` FROM `client+0x20E94` every frame. Everything written into `gclient+0x333C` was overwritten before Pmove saw it. (rizin: `SV_ExecUsercmd` 0x4E7760, `0x476460`) | hook `SV_ExecUsercmd`, patch the engine's own stack cmd in place - `f317653` |
| 2 | Bots walk BACKWARDS | `0x800000` was read off a human cmd as "W"; the little-endian dword was misread. `0x800000` is BACK. | `24cc6bb` (superseded by #8) |
| 3 | Bots fly / climb into the sky | `gclient+0x60` is `viewangles` on IW5, not `delta_angles` (IW4x layout); "- delta" fed garbage into the heading. Also `+0x3368` is the previous frame's cmd copy. | `f317653` |
| 4 | Every bot a constant angle off its target (bot1 -75 deg, bot2 +119) | cmd angles are applied ON TOP OF `ps.delta_angles` per bot. | angles via the stock `setplayerangles()`, the dll only holds W - `f317653` |
| 5 | Bots stare into the sky | `vectortoangles` returns pitch in `[0..360)`, `getplayerangles` in `[-90..90]`; 356 vs 123 summed into +33/step. | normalise pitch before turning - `4e66e04` |
| 6 | Bots visible, but a human sees no minimap arrows / not rendered | `botunfreeze` forced `pm_type=5` + `sessionState=2` from the dll: the slot looks playing while `ClientSpawn` never ran for it. | removed - `f317653` |
| 7 | Micro-freezes while bots walk | `Log()` is a synchronous file write on the game thread; 3 lines per bot per 50 ms. | per-frame logs removed - `cc9da72` |
| 8 | `+attack` never fires (gun stays, no kills) | Buttons are READ from `cmd+0x08` (`test [cmd+8],0x800` in `ClientThink_player` 0x475D17); the stock's `or [cmd],1` at `+0x00` is the bot flag word. | buttons at `+0x08` - `4e66e04` |

## Fixed - weapons

| # | Symptom | Root cause | Fixed in |
|---|---|---|---|
| 9 | Gun appears at spawn, gone 1.25 s later | `buttons` written into the `serverTime` slot (`+0x04`): a cmd "from the future" every frame, the engine takes the weapon away. Proven by isolation: no cmd -> gun stays; memset + stock serverTime -> gun stays. | keep the stock serverTime, OR bits in - `4e66e04` |
| 10 | Bots spawn with empty hands | A test client has an empty playerdata blob: `class0` resolves to nothing, the stock class menu takes the gun. | `bots_setclasses()` writes 5 custom classes into the bot's playerdata (BW `setClasses`), join `custom1..5`; `main/TDM_default.dsr` also has 5 armed default classes - `4e66e04` |

## Fixed - scripts / logic

| # | Symptom | Root cause | Fixed in |
|---|---|---|---|
| 11 | A joining human gets thrown between teams | `bots_init` ran twice per map (`_tweakables::init()` runs more than once): every extra run added another `"connected"` listener and replayed the menuresponse join for every bot. | `bots_init_calls` guard - `3436922` |
| 12 | Split drifts to 4/6, then ping-pongs | `autoassign` at a 10-bot burst; a `menuresponse team` on a SPAWNED player is ignored by the stock menu; a `changeclass` on a spawned bot re-runs the class menu and freezes it. | 2 s watchdog with the gametype's own `[[level.axis]]()` / `[[level.allies]]()` - `f317653` |
| 13 | Patrol fights the aim thread over `setplayerangles` | `bots_movetowards` kept turning to the node while `bots_aim` turned to the enemy. | walk yields to a target the bot can engage (gun + range) - `f530ec7` |
| 14 | All bots stand still, staring at each other across the map | target memory 2 s + no range: every bot saw an enemy through open Dome and never walked. | memory 0.5 s, engage range 1500, humans never targeted - `f530ec7` |
| 15 | `compile error: local variable 'bots_fire_range' not found` | `#define` is NOT a preprocessor for gsc-tool iw5: it becomes a local variable with a lower-cased name. | constants on `level.bots_*` - `4e66e04` |
| 16 | `bots_init` dies silently, bots stay spectators, no log line at all | `name[0]` - GSC cannot index a string. (The same bug in `bots_is_bot` was misread as a "late join overflow".) | `getsubstr` - `1e9d497` |

## Fixed - humans on the server

| # | Symptom | Root cause | Fixed in |
|---|---|---|---|
| 17 | Human connecting into a slot the pump believes is "its bot" gets ClientBegin re-arms, keeper writes, a renamed name, a steered usercmd | `g_isBot[]` is indexed by slot number; `DoManualConnect` writes `bot%d` into `client+0x21428` and memsets the stats block. | a slot is "ours" only while flagged AND netchan still NA_BOT (`client+0x28 == 0`): `IS_OUR_BOT()` in the pump, keeper, `ClientBeginHook`, `SV_BotUsercmd`, `SV_ExecUsercmd`; the claim refuses a slot with a real netchan even at CS_FREE - `1e9d497` |
| 18 | "server does not start" for a user with the dev dll | `gsc_hook.log` filled with per-frame `botcmd: slots now` lines (hundreds of MB). | release build `TEKNO_NO_BOTS` (`v0.3.1`), per-frame logs removed, log rotates at 64 MB - `5c9b014`, `1e9d497` |

| 19 | Bots connect but sit in Spectators forever, no `BOTS:` line at all | `dist/custom_scripts/maps/mp/_tekno_entry.gsc` in git was the **release** entry (empty `start()`, `#include maps\mp\bots` gone) since v0.3.1; the working dev entry existed only in the game folder. `_tekno_entry` compiled to **3 bytes** instead of ~9. Any `git checkout <commit> -- dist/...` brings the empty one back. | dev entry committed; the release keeps its own copy under `dist/release/` - this commit |

## Open / known

| # | Symptom | What is known | Status |
|---|---|---|---|
| A | After a `map_restart` (or a map change) the 10 bots sit in **Spectators**, rank 1, and never rejoin | The pump's `re-arm` ("svs.time jumped backwards") has **never** fired in any log (`grep re-arming` = 0). The engine re-creates the client/gclient on restart; the bots keep `state 5`, so the pump leaves them alone, and no new `"connected"` event reaches `bots_on_connected`. The engine's own path for this is `SV_SendClientGameState`: `cmp [client],4; call SV_ClientEnterWorld` (0x4E7BF6 / 0x4E7DF0) - i.e. a restart puts a client back to CS_PRIMED and re-enters it; our bots never get that. | open. Two attempts did NOT work and were reverted: `bots_join_existing()` at `bots_init` (the overflow was really bug #16, so it deserves a retry now that `is_bot` is fixed); a unique netchan port per bot (hung the server at the first `SV_BotFrame`). Correct fix is most likely in the dll: on a restart, drop every bot slot back to `CS_CONFIGURING` + `g_botNeedsEnter=2` so the existing Begin/EnterWorld pump re-enters them, and let the engine deliver `"connected"` normally. |
| B | `Internal script stack overflow` (server hang) during start-up | Only ever seen with a `printconsole` built from an undefined string in a loop over `level.players` (`<non-string msg type 0>` repeated, then `Sys_Error`). | fixed by #16 and #17; not reproduced since on the `4e66e04` / `1e9d497` scripts. If it comes back: the last `gsc:` line before the `Sys_Error` names the loop. |
| C | "Connect due to ..." drop when a human joins during the bot burst | Not captured once: no `DROP:` line was ever shown from such a run (`DropReasonHook` logs every drop as `DROP: slot= name= reason=`). `SV_DirectConnect` (0x4E84B4, rizin) scans every slot with `NET_CompareAdr` + a qport compare and treats "same address" as "already connected"; all bots share the all-zero address, so a collision is possible in theory. | open, unproven. Next time it happens: `grep -a "DROP:" gsc_hook.log` from the last `Server started`. Mitigation in place: `sv_maxclients 14`, the pump never takes the last 2 free slots, claim requires `CS_FREE && netchan == 0`. |
| D | Browser shows the server as 0/14 (or `player count: 2` with 10 bots + 1 human) | `player count` is `TeknoMW3S.dll`'s: `0x1001D640` counts `state != CS_FREE` over 32 slots, stride 0x78688 - our bots with `state 5` SHOULD count. The count of 2 was taken from a run where 8 bots had already dropped (see A/C), not from a filter. | open. Re-measure on a healthy run first; if all 10 are `state 5` and it still says 2, the browser's A2S reply uses a different counter (candidate `0x1000F8E0` in TeknoMW3S.dll). |
| E | ~1 in 5 server starts dies at `Starting Server` with `eip=00593D33` | Engine: a null `ui_currentFeederMapIndex` dvar read in `Com_Frame` (0x593D33). Happens with the stock `d3d9.dll` too. | not ours; documented in the release README, start again. |
| F | Waypoints only for `mp_dome` | BW ships `wps_<map>.gsc` per map; only dome was copied. | open - copy the others from `examples/bot_warfare` when needed. |
| G | Ported BW modules not wired | `bots_aim.gsc` (skill presets, bone selection, prediction), `bots_weapon.gsc` (reload, stance, fire discipline), `bots_objective.gsc` (dom/sd/koth/hq) compile clean and are in the tree, but `bots.gsc` does not call them. `bots_grenade.gsc` was never finished (agent stopped). | open - wire one at a time, verify live, commit. |

## Rules that came out of this (also in PORT_CONTRACT.md)

* Never guess an offset: dump a HUMAN's live struct next to a bot's and diff them (`DUMP`, `SPAWNFLAG`, `HUMAN` probes). Three "impossible" bugs (#1, #8, #9) fell to that in one run each.
* Isolate before you patch: "no cmd at all -> gun stays" took one build and removed half the search space.
* `Log()` on the game thread is a freeze; keep the hot path silent.
* Every "it does not work" needs `spawns > 0` in the SAME log slice - an empty slice read as a failure three times this session.
* `gsc_hook.log` is append-only: slice from the last `Server started - map`.

## Session 2026-12-22 (autonomous, rizin + tools/bots_smoke.ps1)

### Fixed
20. **"Internal script stack overflow" at every map load (bug B).** `Scr_AddUndefined` was 0x4DE300 = `Scr_AddEntity(entNum)` called WITHOUT its argument: it read the return address as an entity id, bumped a refcount at garbage memory and pushed a type-1 value nothing released - 8 bytes leaked per printconsole. It is **0x4DE2B0** (0x4DE2D0 is the `call Sys_Error` INSIDE its overflow branch).
21. **Our +attack never fired - the button mask went into the view angles.** The ExecUsercmd hook wrote to cmd+0x08 (angles); buttons are **cmd+0x04** (SV_ExecUsercmd 0x4E7765, Pmove 0x421540 `and [ebx+8],0x1300` with cmd at pm+4). Every earlier "fired" line was the STOCK generator.
22. **The stock SV_BotUsercmd generator** (testClients_doAttack/doReload/doMove default 1, 0x4EC66E..) injected random attack/reload/crouch/move into every bot cmd: 367 reload_start in 3 min. Forced off via Dvar_SetBool 0x51E470, re-asserted every pump pass.
23. **bot->bot visibility**: `bullettracepassed(eye, head, false, TARGET)` never passed; BW uses `sighttracepassed(eye, head, false, undefined)` (1619). With it bots acquire targets.
24. **A 1-frame +attack tap raced the engine's 50 ms sample.** Held 3 frames now (bots_aim_press_fire).
25. **Map-reload detection fired every poll frame** (epoch bumped unconditionally in BotCmd_Reassert): the pump pushed its spawn clock 8 s ahead forever and never spawned a bot. Bumps only on a real slot re-assert now.
26. **Masks round 2** (rizin, tools/rizin_masks2.log): reload 0x10 (not 0x20 = usereload), jump 0x400 (not 0x100 = prone), melee 0x4 (not 0x400), use 0x8, crouch 0x200 held, prone 0x100 held, holdbreath 0x2000. With these: dom flags change hands, sd planting/defuse, hq capping.
27. **Waypoints for every map without building all 36 files.** The engine fixes up all far calls of a script at load and the loader fetches every target: a 36-way dispatcher = 36 wps scripts = 8338 spawnstructs = "exceeded maximum number of child1 script variables" / MT_AllocIndex (12 or 24 present worked). A far call into a dispatcher SCRIPT that far-called the wps file also died at the next far call. Now: the loader WRITES the virtual script maps/mp/bots_wp_cur.gsc for the running map (WriteWaypointSelector, hook_core.h; sources: "mapname" dvar_t, last maps/mp/mp_* fetched, the playlist main/default.dspl - the map script itself is fetched AFTER our scripts) and bots.gsc makes exactly one far call into it. **A stale custom_scripts/.cache made the loader build every wps file: clear it when the include graph changes.**

### Live now (tools/bots_smoke.ps1, 4-minute runs on mp_dome)
war: 51 fired / 21 deaths / bots with 3-4 kills, grenades thrown (BW frag at the last seen position, from grenade waypoints), chat lines.
dom: flag counts change all game (0-0 1-0 1-1 1-2 2-1 0-3 ...). sd: get bomb -> escort -> plant -> defuse -> guard. koth: hq cap / defend / guard.
mp_alpha (229 nodes) and mp_dome (209) through the same dispatcher; one wps file fetched per map.

28. **Bug A CLOSED - bots survive a map change.** Two causes. (1) loader (agent, a148c70): the engine drops every script at a map change and re-fetches by name; HookFindAsset answered from g_built with the bare previous header (no stack parked, ReadyHook not armed) -> an EMPTY script registered -> the game thread spun in DB_FindXAssetHeader's wait-for-pending loop (a HANG, not a crash). Now every built script is re-delivered with its pristine bytecode restored into the same block. (2) pump: after the map load the engine re-primes the NA_BOT slots itself (state 3 CS_PRIMED, sess 1) and nobody sends ClientBegin - "Spectators" forever. 3 s after the new map's scripts loaded every primed slot is re-armed (ClientBegin -> EnterWorld). Also: gclient sess.sessionState is +0x3338 (ClientThink_player 0x475DD5), the earlier 0x330C read garbage. Live: dome -> alpha -> dome, map 2 = 10 bots re-joined, 229 nodes, fighting (rot-verify5).
29. **Killstreaks LIVE (closed).** Two causes. (a) GSC switchtoweapon (0x47D3F0) looks the weapon up in the 15-slot inventory ps+0x274 and on a miss longjmps = ABORTS the calling thread - every killstreak use of a bot died right there (and so did the sidearm control; hasweapon 1 is not the same test). (b) the stock killstreakusewaiter only acts once the streak weapon is actually IN HAND, which for a human comes from the client's weapon select: usercmd+0x14 = weapon index (CL_CreateNewCommands 0x5B0245 writes cg.weaponSelect; PM_CheckWeaponSwitch 0x427FF0 commits ps.weapon = cmd.weapon 0x42756C; GSC gets weapon_change from the detector 0x489960). Now: setarchive("botweapon", slot, name) writes cmd+0x14 (name -> index via G_GetWeaponIndexForName 0x4AC730) every frame until ps.weapon matches; bots_ks_switch() wraps it, bots_ks_select_slot() runs the stock shufflekillstreaksup() so killstreakindexweapon is set. Live (ks-ws2/ks-ws3, dom on mp_dome): earned uav x13 / call x11 (one per bot, slot consumed), earned predator x4 -> camp first -> call -> remote predator -> missile steer -> missile boost -> missile ended -> remote predator ended, earned + call helicopter, 0 errors. bots_weapon.gsc weapon changes also use botweapon (getweaponslistprimaries/all are Plutonium builtins). Probes isitemunlocked() / common_scripts\utility::isweaponenabled() (a method called without self) took the process down - do not use them on a bot.
30. **A stale custom_scripts/.cache** makes the loader serve an old compile ("cache pair is up to date") - e.g. a bots.gsc without the newest far calls. tools/bots_smoke.ps1 clears it on deploy; do the same by hand after editing scripts. *(Obsolete since the compile cache was removed: every source is recompiled on every map load, a stale pair can no longer be served, and the `gsc_cache` dvar is gone.)*

31. **Endless kick/connect loop after a map change by score/time limit (fixed).** After the change the pump re-arms the 10 primed slots (join + spawn fine), but level.players kept the previous map's player entities of those slots (no name, no sessionstate) next to the new ones: bots_manage counted 20 bots for bots_add 10 and kicked 10 "surplus"; the pump saw 9/10 and connected new ones - forever. Also a claimed slot stuck in CS_PRIMED was not counted as a seat, so an 11th bot was connected. Now: bots_manage counts DISTINCT client slots with a real player entity, waits 20 s after a map load, kicks only a surplus that persists 3 passes; the pump counts every claimed non-free slot as a seat and reclaims one stuck in a non-active state for 15 s. Live: dome -> alpha -> dome -> alpha, 0 kicks.
32. **In-game stutter (reduced).** Log() writes synchronously on the calling (game) thread. The InfinityScript GameLogger dumps the status table every ~30 s = ~1100 of every 2000 log lines; filtered (conlog.c LogNoiseLine). Per-decision debug dvars defaulted to 1 -> 0. Log 3x smaller. An ASYNC writer (ring buffer + thread) was built: it hung the map load at fetch #285 (log frozen, minidump, process alive-but-dead) through an interaction with the exception handler / hang watchdog that was not resolved - opt-in only (GSC_LOGLINE_ASYNC=1). Two things learned on the way: CreateThread from DllMain with the static CRT kills the process (exit 0) - the writer starts from HookTeknoThread; a second writer in Log()'s busy branch raced the ring - that branch writes synchronously.

### Still open
C. "Connect due to ..." when a human joins during the bot burst: unproven, no code change (bots never pass SV_DirectConnect's dup check).
D. Server browser shows 0/14: TeknoMW3S.dll counter, untouched.
E. 1 in 5 starts dies at "Starting Server" eip=00593D33 (engine, stock too): the smoke script restarts once.
F. Waypoint QUALITY per map is upstream data, unverified in game on most maps (dome / alpha exercised live).
G. Humans: bots target them now (bots_play_against_humans 1); NOT verified live with a human client.
H. Killstreaks: UAV / predator (remote-steered) / helicopter verified live; AC130 / chopper gunner / osprey / airdrop crates / deployables are ported in bots_killstreak.gsc but were not earned in a test run (bot streak triple is uav, predator, helicopter; set bots_ks_streaks to exercise them). Killcam and the waypoint editor: not ported.
I. games_mp.log is not written on this Tekno build (logfile 2 set) - KPIs come from gsc_hook.log.
J. "init begin" on map 2 is sometimes missing in the log (the printconsole dispatcher is re-asserted by the 1 Hz keeper after the builtin table rebuild) - cosmetic, the bots join anyway.
