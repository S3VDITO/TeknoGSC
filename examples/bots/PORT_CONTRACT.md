# Bot port contract (read this first)

We are porting ineedbots' **Bot Warfare for IW5** (`examples/bot_warfare/*.gsc`, ~20k lines) onto
TeknoMW3 through the TeknoGSC loader. The engine is closed; the dll (`loader/botcmd.c`) provides the
movement primitives. Everything below is VERIFIED LIVE - do not deviate from it.

## Where the port lives
* `examples/bots/bots_*.gsc` - one file per concern. `dist/custom_scripts/maps/mp/bots_*.gsc` is the copy
  the game loads (same name). `maps/mp/bots.gsc` is the entry (`bots_init`) and the join/spawn logic.
* `maps/mp/bots_nav.gsc` - BW's heap + A* + nearest-node, already ported verbatim.
* Waypoints: `maps/mp/<map>/wps_<map>.gsc`, BW format `level.waypoints[i].origin/.type/.children[]`,
  entry `load_waypoints()`. The running map's file is loaded through ONE far call into
  `maps/mp/bots_wp_cur::load()` - the loader writes that script per map (hook_core.h
  WriteWaypointSelector); never put 36 far calls into one script, the engine fixes up all of them at
  load and the loader builds every target (script variable pool overflow). `bots_wp.gsc` = validate/report.
* Weapon switches: NEVER `self switchtoweapon(...)` on a bot - the builtin aborts the calling thread
  when the name is not in the ps+0x274 inventory. Use `setarchive( "botweapon", slot, "weapon_name" )`
  (bots_killstreak.gsc bots_ks_switch wraps it); the engine performs the switch and notifies weapon_change.

## HARD rules (each one cost hours to learn)
1. **Never name a function `init`, `main`, `target`, `aim`, `reload`, `connected`, `spawned`, `walk`,
   `stance`, `difficulty`, ...** - any stock engine/GSC token compiles to the engine's own function and
   the call silently goes elsewhere. Prefix everything you port: `bots_<name>`.
2. **Angles only through `self setplayerangles( ( pitch, yaw, roll ) )`** - the stock player method.
   Writing angles into the usercmd is offset by `ps.delta_angles` per bot (bot1 -75 deg, bot2 +119).
   NEVER call `setarchive("botangles", ...)`.
3. **Movement / buttons through the dll dispatcher, FUNCTION slot with the slot number:**
   `setarchive( "botmovement", slot, forward, right )` (-127..127, forward>40 = W, <-40 = S)
   `setarchive( "botaction", slot, "+attack" | "-attack" | "+ads" | "-ads" | "+gostand" | "-gostand" | "+melee" | "-melee" | "+reload" )`
   `setarchive( "botstop", slot )`
   where `slot = self getentitynumber()`. Method calls (`self setrank(...)`) never reach the dispatcher.
4. **`self is_bot()` is BW's - it does not exist here.** Use `self bots_is_bot()` (name/guid based), or
   `player bots_is_bot()`.
5. **Do NOT touch `ps.pm_type` / `sess.sessionState` / spawn from the dll or script** - the engine's own
   path spawns bots visibly and killable. Forcing "playing" makes them invisible to clients.
6. **No `printconsole` in a loop that runs faster than ~1 s.** `Log()` is a synchronous file write on the
   game thread; 10 bots x every 50 ms froze the server. Log EVENTS only (target change, death, reload,
   spawn) - one line per event.
7. Every per-bot thread: `self endon( "death" ); self endon( "disconnect" );`. A dead bot must not keep
   `+attack` / `W` held - release buttons on `"death"` (see `bots_aim_release` in bots.gsc).
8. BW's `self.bot.*` / `self.bot_pers.skill.*` state structs do not exist. Keep what you need as
   `self.bots_<thing>` fields, init them in your `bots_<area>_init` (called from `bots_init`), and reset
   on spawn. Use constants (`#define BOTS_...`) where BW reads `skill.*`.
9. BW helpers that are NOT engine builtins (`getConeDotForward`, `SmokeTrace`, `canSeePlayerBones`,
   `HeapInsert`, `isreallyalive` is a builtin, `bullettracepassed` is a builtin, `vectordot` is a builtin,
   `gettagorigin` is a builtin): check `examples/bot_warfare/_bot_utility.gsc` and inline the ones you
   need, or put shared ones in `bots_util.gsc` with a `bw_` prefix and fully-qualified calls.
10. Fully qualify cross-script calls: `maps\mp\bots_nav::AStarSearch(...)`, never a bare `AStarSearch(...)`.
11. GSC has no `&&`/`||` short-circuit issues but **no `true/false` literals in some spots** - use
    `1`/`0` or `isdefined`. **`#define` does NOT work**: gsc-tool turns it into a local variable with a
    lower-cased name and the call fails with "local variable not found". Put constants on `level.bots_*`
    (set them in `bots_init`), or use literals. No `continue` inside `for` over
    arrays with undefined entries - guard with `isdefined`.

## What already works (do not rewrite)
* `bots.gsc`: join (`menuresponse team autoassign` -> `changeclass class0` only when unclassed),
  5/5 watchdog (`[[level.axis]]()` / `[[level.allies]]()`), spawn threads, waypoint patrol
  (`bots_think` -> `bots_dowalk` -> `bots_movetowards` with BW stuck/mantle handling),
  `bots_target` (BW target_loop core: FOV cone, bullettrace to j_head, reaction, memory),
  `bots_aim` (BW bot_lookat: smooth turn over BOTS_AIM_TIME, `+attack` when dot >= BOTS_FIRE_DOT).
* `bots_nav.gsc`: BW heap + A* + nearest node, verbatim.
* Verified: 10 bots 5/5, visible, killable, 66+ waypoints reached, targets picked (`target bot3 -> S3VDIT0`).

## Your deliverable
A NEW file `examples/bots/bots_<area>.gsc` (+ the copy in `dist/custom_scripts/maps/mp/`) containing the
port of your area, a `bots_<area>_init()` that sets up `level`/constants, a `bots_<area>_spawn()`
to be threaded per bot on spawn if the area needs per-bot threads, and at the top of the file a comment
block: which BW functions you ported, what you dropped and why, what is NOT verified. Do NOT edit
`bots.gsc` beyond adding ONE line in `bots_init` (init) and ONE line in `bots_think` (per-bot thread) if
needed - state exactly what lines you added. Do not touch the dll. Do not run the server.
