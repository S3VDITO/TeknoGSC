// bots_grenade.gsc - Bot Warfare's GRENADE handling for the TeknoMW3 port: the cooked throw at a lost
// target's last position, the blind / "grenade" waypoint throw, and the reaction to an enemy frag that lands
// next to the bot. One more file next to bots.gsc (join / spawn / walk), bots_nav.gsc (path), bots_aim.gsc
// (view + trigger), bots_weapon.gsc (reload / stance), bots_objective.gsc (goals).
//
// Ported from ineedbots' Bot Warfare for IW5 (examples/bot_warfare, the same files as the upstream repo):
//
//   BW                                                                -> here
//   _bot_internal aim_loop, no-trace branch ("better room to nade?"): after no_trace_ads_time of staring at a
//     lost PLAYER target, and only while no_trace_time <= no_trace_look_time: with the target's fixed luck roll
//     rand <= behavior.nade, a grenade in stock, 75 units of room above me and 100 above its last position,
//     min < dist < max -> frag cooked 2 s, everything else 0.5 s. The lob: last_pos +
//     ( 0, 0, viewheight + dist / 3000 ), dist squared (BW's nadeAimOffset while isfraggingafter)
//     (BW's kill_goal notify there is dropped - see bots_grenade_think_target)
//                                                   -> bots_grenade_think_target, bots_grenade_can_throw_at, bots_grenade_lob_at
//   _bot_internal grenade_danager / _loop: every 1 s, an enemy frag AT REST (velocity below 10000, squared)
//     within 20000 (squared = 141 units) with line of sight -> frag() with a 0.05 s press = throw one back
//                                                   -> bots_grenade_danager, bots_grenade_find_danger, bots_grenade_throwback
//   _bot_internal watchGrenadeFire, pressfrag, the isfragging / isfraggingafter / issmoking / issmokingafter flags,
//   walk_loop's "return while isfraggingafter || issmokingafter"
//                                                   -> bots_grenade_watch_fire, bots_grenade_press, self.bots_grenade_fragging /
//                                                      _frag_after / _smoking / _smoke_after, self bots_grenade_busy()
//   _bot_utility frag() / smoke(): +frag / +smoke held `time`, then 1.25 s of the "after" flag; a new call
//   replaces the previous one
//                                                   -> bots_grenade_press
//   _bot_utility bw_getValidGrenade / isSecondaryGrenade / bwArrRemove
//                                                   -> bots_grenade_pick / bots_grenade_is_secondary / bots_grenade_remove
//   _bot_utility bot_lookat (the smooth turn)      -> bots_grenade_lookat / bots_grenade_face (steps over aim_time, no velocity lead)
//   _bot_script botThrowGrenade: press, then up to 5 s for the engine's "grenade_fire"
//                                                   -> bots_grenade_throw
//   _bot_script bot_use_grenade_think / _loop: every 4-7 s with min( behavior.nade / 2, 20 ) % chance and no
//     target: on a "grenade" waypoint throw where it looks (origin + forward * 2048); else walk to one within
//     1024; else 256..1024 units straight ahead under open sky, aim dist / 3000 above it. Stop moving, aim
//     there, wait 1 s, cook, throw
//                                                   -> bots_grenade_think, bots_grenade_spot_ahead, bots_grenade_nodes,
//                                                      bots_grenade_node_near / bots_grenade_nodes_within, bots_grenade_hold_begin / _end
//   _bot_script getWaypointsOfType / nearAnyOfWaypoints / waypointsNear / getWaypointForIndex, BotStopMoving,
//   SetScriptAimPos / ClearScriptAimPos          -> the node helpers above, bots_grenade_hold_begin / _end + bots_grenade_lookat
//   _bot.gsc onGrenadeFire / AddToFragList / thinkFrag (level.bots_fraglist: every player's "grenade_fire" with
//     a frag_* weapon -> origin + velocity at 20 Hz + owner + team)
//                                                   -> bots_grenade_on_connect / _on_fire / _list_add / _track, level.bots_grenade_frags
//   _bot.gsc level.bots_mingrenadedistance 256 / bots_maxgrenadedistance 1024 (squared there too), bots_play_nade
//                                                   -> level.bots_grenade_min_dist2 / _max_dist2, the dvar
//
// SKILL GATING. BW reads skill.behavior.nade (the chance), no_trace_ads_time / no_trace_look_time (when the
// lost-target throw is due) and aim_time (the turn). All four ARE in bots_aim.gsc's presets (level.bots_skill[1..7]:
// .behavior.nade, .no_trace_ads_time, .no_trace_look_time, .aim_time) and are read from self.bots_skill whenever
// it exists. bots_grenade_init() ALSO keeps a fallback copy of exactly these four columns from BW difficulty()
// (level.bots_grenade_nade_pct / _ads_ms / _look_ms / _aim_s; the preset is picked from bots_skill exactly like
// bots_aim_pick_skill, rolled once per bot) for the case that bots_aim.gsc is not wired.
//
// PRIMITIVES (the TeknoGSC README): +frag / +smoke / -frag / -smoke through setarchive( "botaction", slot, ... ) -
// the dll LATCHES a button until the opposite verb, which is exactly BW's "held = cook, release = throw".
// Angles only through setplayerangles(). No movement is written except by the NOT BW flee burst.
//
// ================================================================================================
//  WIRING INTO bots.gsc - NOT applied, bots.gsc is untouched. Exactly these two lines:
//
//   1. bots_init(), in the working tree's "Bot Warfare subsystems" block, after
//          maps\mp\bots_objective::bots_objective_init();
//      (committed bots.gsc d3245c3, which has no such block: right after   maps\mp\mp_dome\wps_dome::load_waypoints();
//      - the "grenade" nodes need the waypoints, and the call has to be inside the bots_init_calls guard):
//          maps\mp\bots_grenade::bots_grenade_init();
//   2. bots_think(), next to   self thread maps\mp\bots_objective::bots_objective_spawn();
//      (committed bots.gsc: next to   self thread bots_aim();  ):
//          self thread maps\mp\bots_grenade::bots_grenade_spawn();
//   No #include in bots.gsc is needed: both are fully qualified far calls (like the bots_aim / bots_objective lines).
//   Without line 1 everything still runs: bots_grenade_spawn() self-heals the constants, but the "connected"
//   listener starts late - bots then only react to grenades thrown after the first bot spawned.
//
//   PREREQUISITE (bots.gsc, not changed here): the bots must OWN grenades. BW setClasses writes
//   perks[0] = "frag_grenade_mp" and perks[6] = "smoke_grenade_mp" into the class; bots_setclasses() writes
//   perks[0] = "specialty_null" and no perks[6], so a spawned bot most likely has no offhand at all and
//   bots_grenade_pick() returns undefined - every thinker returns silently. Add to bots_setclasses():
//          self setplayerdata( where, i, "perks", 0, "frag_grenade_mp" );
//          self setplayerdata( where, i, "perks", 6, "smoke_grenade_mp" );
//
//   OPTIONAL HOOKS for the other ported layers (BW honours isfraggingafter / issmokingafter there):
//     bots_weapon_stance_loop (no sprint while throwing):  "toStance != "stand" || self.bots_reloading || self.bots_sprinting"
//                                                              -> append  || self maps\mp\bots_grenade::bots_grenade_busy()
//     bots_weapon_safe_reload (BW reload_thread):           "if ( isdefined( self.bot_target ) )" -> "|| self maps\mp\bots_grenade::bots_grenade_busy()"
//     The walk needs NO hook: bots_movetowards already stands while the bot has something to fight - bots_can_engage()
//     in the committed bots.gsc, self.bots_engaged in the working tree (bots_aim sets it for the lost-target look
//     too) - which covers the lost-target throw and the throw back; the blind throw and the flee park the patrol
//     through the objective layer (bots_grenade_hold_begin).
//
//   STAND STILL / FLEE NEED THE OBJECTIVE WIRING. bots_grenade_hold_begin() parks the bot with a stand-here goal
//   through bots_objective's goal API, which only stops the patrol when bots_think's loop calls
//   maps\mp\bots_objective::bots_walk_patrol (bots_objective.gsc header, item 3). Without it the bot throws
//   while it walks: the grenade still leaves, but the walker's heading (flat, towards its node) can win over the
//   lob, and bots_grenade_flee() does nothing - it measures whether the bot stands when W is let go and only
//   runs when nothing else moves the bot.
// ================================================================================================
//
// WHAT IS DIFFERENT FROM BW  (each one is marked NOT BW in the code)
//   * Every press is held at least BOTS_GRENADE_MIN_HOLD (0.1 s) instead of BW's 0.05 s: the dll latches the
//     button, the engine has to see one server frame with it down and a later one with it up.
//   * The throw direction does not depend on BW's aim loop being the only writer of the view: a frag (the only
//     cookable grenade on IW5) gets the view set on the lob point right before -frag; everything else leaves on
//     the press, so it gets the view set right before +smoke / +frag. Before that bots_grenade_lookat turns
//     smoothly over aim_time like BW bot_lookat (no velocity lead).
//   * The lost-target branch is its own 50 ms thinker instead of living inside aim_loop; the no-trace time is
//     now - self.bot_seen[entnum] (bots.gsc bots_watch_enemies stamps it, bots_aim.gsc reads the same stamp),
//     the last seen position is remembered by this file.
//   * The reaction to a landed frag can be a FLEE (bots_grenade_flee, dvar bots_grenade_flee, default 1).
//     BW IW5 HAS NO FLEE: its "grenade_danager" is the throw back ported here as bots_grenade_throwback.
//     With bots_grenade_flee 1 the bot runs first and throws back only when it could not run (planting /
//     defusing, or something else still walks it); with bots_grenade_flee 0 it is BW exactly.
//   * The throw back aims: at the current target's last seen position (what BW's aim loop happens to look at),
//     else at the thrower. Never at a human: a human's grenade is fled from, not answered (dev mode).
//   * Dev mode (bots never attack humans - bots.gsc): no lost-target or blind throw is meant for a spot within
//     512 units of a playing human (bots_grenade_human_near). BW has no such rule.
//   * The blind throw stops the bot through the objective goal API instead of BW BotStopMoving / kill_goal, and
//     only when no objective owns the bot (BW HasScriptGoal / bot_lock_goal). With an objective goal active BW
//     aborts that walk with kill_goal; here the bot throws ahead from where it stands and lets the walk go on.
//   * The flee (NOT BW): on an enemy frag at rest within 320 units, park the patrol, stand up, pick the freest
//     direction away from the grenade (16 traces over 256 units, BW getRandomLargestStafe's idea), run it for
//     up to 1 s or until 400 units from the grenade, relative to the current view (strafe / back when the aim
//     layer holds the view on a target). It pre-empts camp and follow (BW: any new goal ends them - here their
//     "kill_camp" / "kill_follow" notifies + bots_clear_goal), never a plant / defuse.
//   * level.bots_fraglist (BW's List() struct) is a plain array; an entry is a small struct per frag thrown.
//   * Frag list entries are dropped after 10 s whatever happened (BW loops on isdefined( self.grenade )).
//
// DROPPED FROM BW (and why)
//   watchC4Thrown / bot_use_equipment_think (claymore, C4, bouncing betty, tactical insertion): the loadouts
//     carry no equipment and C4 needs the alt_detonate path; the same node-walk + aim + tap sequence would be
//     a 30-line bots_grenade_place() once bots_setclasses gives them one.
//   bot_use_tube_think (grenade launcher / "tube" waypoints), bot_watch_think_mw2 (RPG / SMAW switching):
//     weapon layer (changeToWeapon), not grenades.
//   bot_watch_riot_weapons: BW's branch for a bot CARRYING a shield (hasriotshieldequipped is never set in
//     BW IW5 either - dead code there); our bots never have one.
//   onGrenadeFire's smoke list / SmokeTrace (vision layer, dropped by bots_aim.gsc too), bot_jav_loc_think
//     ("javelin" waypoints, killstreak), the killstreak grenade_fire waits, pressfrag() in useTankRocket.
//   BotNotifyBotEvent ("throwback", ...): BW's debug notify -> one printconsole line per event (bots_grenade_debug).
//   isusingremote(), bw_inFinalStand, bot.isfrozen, getplayerviewheight() (a builtin no shipped stock script
//     uses): no equivalent needed / eye - origin like bots_aim.gsc.
//   "+flash": not used. BW throws flash / concussion / emp through the SMOKE button (isSecondaryGrenade ->
//     smoke()); on IW5 that button throws whatever the offhand secondary is, which IS the tactical grenade.
//
// NOT VERIFIED (needs a live server; nothing here was run against the game)
//   * that "+frag" / "+smoke" reach the engine (another worker adds them to loader/botcmd.c's ButtonBit - today
//     it has frag 0x2 and smoke 0x4), that a bot's +frag pulls the pin, that -frag throws, and that "grenade_fire"
//     is notified on a bot (the stock _weapons.gsc waits for it on every player: begingrenadetracking).
//   * that the engine puts the grenade in hand / throws it the moment the button is pressed for everything
//     but the frag (assumed: that is why their view is set before the press).
//   * which frame processes the release: the view is re-asserted for 2 ticks after -frag, best effort.
//   * getammocount() / hasweapon() on a bot for "frag_grenade_mp" / "smoke_grenade_mp" / "flash_grenade_mp" /
//     "concussion_grenade_mp" / "semtex_mp" / "throwingknife_mp" / "emp_grenade_mp" (names from the shipped
//     stock _weapons.gsc, unprefixed - only guns carry iw5_ here).
//   * that a freed grenade entity turns every reference to it (entry.grenade) into undefined - BW's own
//     assumption (thinkFrag); the 10 s cap on an entry covers the other case.
//   * the objective goal API from this file (bots_set_goal / bots_wait_goal / bots_goal_is / bots_clear_goal
//     while bots_objective_spawn() has not run: guarded by isdefined( self.bots_goal_seq )), "kill_camp" /
//     "kill_follow" ending bots_camp_hold / bots_follow_player, and that a stand-here goal really parks
//     bots_walk_patrol within the 0.35 s probe.
//   * botmovement's RIGHT sign (never used by the port before: right > 40 assumed = strafe right), and that
//     cos / sin take degrees in (cos yaw, sin yaw) = forward of yaw (bots.gsc's getRandomLargestStafe assumes it).
//   * a throw while W is held (no objective wiring, or a throw back on a walking bot): with the dll's implicit
//     sprint the engine may not start the throw until the bot stops - the parked throws are not affected.
//   * -gocrouch / +gocrouch / -goprone / +goprone in the flee: not in the dll's table today, ignored until added.
//   * maps\mp\_utility::gameflag( "prematch_done" ) and _hasperk(): stock functions (bots_aim.gsc calls both).
//   * BOTS_GRENADE_MIN_HOLD 0.1, the flee distances (320 / 400 / 256 units), the probe (0.35 s, 48 units).
//
// STATE OTHER FILES MAY READ
//   self bots_grenade_busy()        1 while a throw is in its 1.25 s after-window (BW isfraggingafter || issmokingafter)
//   self bots_grenade_throwing()    1 while +frag / +smoke is down (BW isfragging || issmoking)
//   self.bots_grenade_fleeing       1 during a flee burst
//   level.bots_grenade_frags[]      the live enemy frags: { grenade, origin, velocity, owner, team, weap, time }

#include maps\mp\_utility;

// ----------------------------------------------------------------------------------------------
//  INIT - level table: dvars, BW's distances and times, the skill fallback columns, the frag list.
//  ONE call from bots_init():  maps\mp\bots_grenade::bots_grenade_init();   (after the waypoint load)
// ----------------------------------------------------------------------------------------------

bots_grenade_init()
{
	if ( isdefined( level.bots_grenade_inited ) )
	{
		return;
	}

	level.bots_grenade_inited = true;

	// BW _bot.gsc: only set when unset, so a server config wins
	setdvarifuninitialized( "bots_play_nade", "1" );
	setdvarifuninitialized( "bots_grenade_flee", "1" );      // NOT BW: 0 = BW only (throw back, no flee)
	setdvarifuninitialized( "bots_grenade_debug", "0" );     // NOT BW: one printconsole line per grenade EVENT

	// BW _bot.gsc: bots_mingrenadedistance 256 / bots_maxgrenadedistance 1024, squared there too
	level.bots_grenade_min_dist2 = 256 * 256;
	level.bots_grenade_max_dist2 = 1024 * 1024;
	// BW grenade_danager_loop: "landed next to me" = at rest (velocity below 10000, squared) and within 20000 (squared)
	level.bots_grenade_danger_dist2 = 20000;
	level.bots_grenade_rest_vel2 = 10000;
	level.bots_grenade_poll_s = 1;                          // BW grenade_danager: once a second
	// BW: time = 0.5, a frag 2 (frag() / smoke() hold); 1.25 s of isfraggingafter / issmokingafter after it
	level.bots_grenade_cook_other = 0.5;
	level.bots_grenade_cook_frag = 2.0;
	level.bots_grenade_after_s = 1.25;
	level.bots_grenade_throw_timeout_s = 5;                 // BW botThrowGrenade: 5 s for grenade_fire
	// BW bot_use_grenade_think_loop
	level.bots_grenade_think_min_s = 4;
	level.bots_grenade_think_max_s = 7;
	level.bots_grenade_think_cap = 20;                      // chance = min( behavior.nade / 2, 20 )
	level.bots_grenade_node_near = 128;
	level.bots_grenade_node_seek = 1024;
	level.bots_grenade_node_lob = 2048;
	level.bots_grenade_ahead = 900;
	level.bots_grenade_aim_wait_s = 1;
	// NOT BW
	level.bots_grenade_min_hold_s = 0.1;                    // BW presses 0.05: hold every press at least one server frame
	level.bots_grenade_max_hold_ms = 4000;                  // watchdog: force-release a button held longer than this (cook 2 s + margin)
	level.bots_grenade_track_ms = 10000;                    // a frag list entry lives at most this long
	level.bots_grenade_flee_dist2 = 320 * 320;              // flee from an enemy frag at rest this close ...
	level.bots_grenade_flee_safe2 = 400 * 400;              // ... until this far from it ...
	level.bots_grenade_flee_time_s = 1.0;                   // ... for at most this long
	level.bots_grenade_flee_run = 256;                      // the free run the direction search traces for
	level.bots_grenade_probe_s = 0.35;                      // "does the bot stand when W is let go" probe ...
	level.bots_grenade_still2 = 48 * 48;                    // ... moved less than this = nothing else walks it
	level.bots_grenade_hold_radius = 48;                    // stand-here goal radius
	level.bots_grenade_human_dist2 = 512 * 512;            // NOT BW (dev mode): no grenade is meant for a spot this close to a human

	// BW difficulty(), presets 1..7: the four columns this file reads (only used without bots_aim.gsc)
	level.bots_grenade_nade_pct = [];
	level.bots_grenade_ads_ms = [];
	level.bots_grenade_look_ms = [];
	level.bots_grenade_aim_s = [];

	level.bots_grenade_nade_pct[ 1 ] = 10;
	level.bots_grenade_ads_ms[ 1 ] = 500;
	level.bots_grenade_look_ms[ 1 ] = 600;
	level.bots_grenade_aim_s[ 1 ] = 0.6;

	level.bots_grenade_nade_pct[ 2 ] = 15;
	level.bots_grenade_ads_ms[ 2 ] = 1000;
	level.bots_grenade_look_ms[ 2 ] = 1250;
	level.bots_grenade_aim_s[ 2 ] = 0.55;

	level.bots_grenade_nade_pct[ 3 ] = 20;
	level.bots_grenade_ads_ms[ 3 ] = 1000;
	level.bots_grenade_look_ms[ 3 ] = 1500;
	level.bots_grenade_aim_s[ 3 ] = 0.4;

	level.bots_grenade_nade_pct[ 4 ] = 25;
	level.bots_grenade_ads_ms[ 4 ] = 1500;
	level.bots_grenade_look_ms[ 4 ] = 2000;
	level.bots_grenade_aim_s[ 4 ] = 0.3;

	level.bots_grenade_nade_pct[ 5 ] = 35;
	level.bots_grenade_ads_ms[ 5 ] = 2500;
	level.bots_grenade_look_ms[ 5 ] = 3000;
	level.bots_grenade_aim_s[ 5 ] = 0.25;

	level.bots_grenade_nade_pct[ 6 ] = 45;
	level.bots_grenade_ads_ms[ 6 ] = 2500;
	level.bots_grenade_look_ms[ 6 ] = 4000;
	level.bots_grenade_aim_s[ 6 ] = 0.2;

	level.bots_grenade_nade_pct[ 7 ] = 65;
	level.bots_grenade_ads_ms[ 7 ] = 2500;
	level.bots_grenade_look_ms[ 7 ] = 4000;
	level.bots_grenade_aim_s[ 7 ] = 0.1;

	// BW level.bots_fraglist and getWaypointsOfType( "grenade" ) (mp_dome has 9 such nodes)
	level.bots_grenade_frags = [];
	level.bots_grenade_nodes = bots_grenade_nodes();

	// BW onPlayerConnect: every player (bots AND humans - bots flee from a human's frag too) gets a grenade_fire watcher
	level thread bots_grenade_on_connect();

	// the printconsole dispatcher is installed a frame after bots_init runs (bots_objective_init says the same)
	level thread bots_grenade_init_log();
}

bots_grenade_init_log()
{
	wait 1;
	setarchive( "printconsole", "BOTS: grenade init nodes=" + level.bots_grenade_nodes.size + " frags=" + level.bots_grenade_frags.size + " flee dvar=" + getdvarint( "bots_grenade_flee" ) );
}

// one printconsole line per grenade EVENT, never per tick (contract rule 6)
bots_grenade_log( msg )
{
	if ( getdvarint( "bots_grenade_debug" ) )
	{
		setarchive( "printconsole", "BOTS: nade " + msg );
	}
}

// ----------------------------------------------------------------------------------------------
//  SKILL - BW difficulty()'s columns. self.bots_skill comes from bots_aim.gsc; the fallback tables are only
//  read while it does not exist (bots_aim.gsc not wired, or before bots_aim_spawn picked a preset).
// ----------------------------------------------------------------------------------------------

// BW set_diff / diffBots_loop, bots_aim.gsc's dvar scale: 0 = preset 1, 1 = 4, 2 = 7, 10 = rolled once per bot
// (normal around 3.5), 11..17 = BW's presets 1..7
bots_grenade_base()
{
	if ( isdefined( self.bots_grenade_base ) )
	{
		return self.bots_grenade_base;
	}

	v = getdvarint( "bots_skill" );
	base = 4;

	if ( v >= 11 && v <= 17 )
	{
		base = v - 10;
	}
	else if ( v == 10 )
	{
		s = randomfloat() + randomfloat() + randomfloat() + randomfloat() + randomfloat() + randomfloat();
		base = int( 3.5 + ( s - 3.0 ) * 1.75 + 0.5 );
	}
	else if ( v == 2 )
	{
		base = 7;
	}
	else if ( v == 0 )
	{
		base = 1;
	}

	if ( base < 1 )
	{
		base = 1;
	}
	else if ( base > 7 )
	{
		base = 7;
	}

	self.bots_grenade_base = base;
	return base;
}

// BW behavior.nade: percent chance that a target gets a grenade at its last position
bots_grenade_nade_pct()
{
	if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.behavior ) && isdefined( self.bots_skill.behavior.nade ) )
	{
		return self.bots_skill.behavior.nade;
	}

	return level.bots_grenade_nade_pct[ self bots_grenade_base() ];
}

// BW no_trace_ads_time: how long the bot stares (sights up) at a lost target before the grenade comes
bots_grenade_ads_time()
{
	if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.no_trace_ads_time ) )
	{
		return self.bots_skill.no_trace_ads_time;
	}

	return level.bots_grenade_ads_ms[ self bots_grenade_base() ];
}

// BW no_trace_look_time: after this the bot gives up on the last position, no grenade either
bots_grenade_look_time()
{
	if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.no_trace_look_time ) )
	{
		return self.bots_skill.no_trace_look_time;
	}

	return level.bots_grenade_look_ms[ self bots_grenade_base() ];
}

// BW aim_time: how long a turn to a point takes
bots_grenade_aim_time()
{
	if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.aim_time ) )
	{
		return self.bots_skill.aim_time;
	}

	return level.bots_grenade_aim_s[ self bots_grenade_base() ];
}

// ----------------------------------------------------------------------------------------------
//  PER-BOT THREADS - one thread from bots_think() per spawn (it dies with the bot, bots_input re-threads
//  bots_think on the next spawned_player). BW onPlayerSpawned + spawned(), the grenade part.
// ----------------------------------------------------------------------------------------------

bots_grenade_spawn()
{
	self endon( "death" );
	self endon( "disconnect" );

	// nothing wired bots_grenade_init(): build the table now instead of dying on undefined fields
	if ( !isdefined( level.bots_grenade_inited ) )
	{
		bots_grenade_init();
	}

	slot = self getentitynumber();

	// a +frag / +smoke latched from the last life would cook the first grenade of this one the moment it spawns
	setarchive( "botaction", slot, "-frag" );
	setarchive( "botaction", slot, "-smoke" );
	setarchive( "botaction", slot, "-flash" );
	setarchive( "botmovement", slot, 0, 0 );   // a flee burst killed by a round reset (spawned_player, no death) leaves its strafe down

	self bots_grenade_reset();

	self thread bots_grenade_release_on_death();  // contract rule 7: a dead bot must not keep cooking
	self thread bots_grenade_watch_fire();        // BW watchGrenadeFire: the engine's "grenade_fire" (feeds bots_grenade_throw)
	self thread bots_grenade_watch();             // NOT BW: force-release a button a dead thread left down
	self thread bots_grenade_think();             // BW bot_use_grenade_think: the blind / waypoint throw
	self thread bots_grenade_think_target();      // BW aim_loop's no-trace branch: the cooked throw at a lost target
	self thread bots_grenade_danager();           // BW grenade_danager: the throw back (+ the NOT BW flee)
}

// BW resetBotVars(), the grenade part
bots_grenade_reset()
{
	self.bots_grenade_fragging = 0;
	self.bots_grenade_frag_after = 0;
	self.bots_grenade_smoking = 0;
	self.bots_grenade_smoke_after = 0;
	self.bots_grenade_press_since = [];
	self.bots_grenade_fired_time = -1;
	self.bots_grenade_lastpos = undefined;
	self.bots_grenade_lastpos_for = -1;
	self.bots_grenade_rand = [];
	self.bots_grenade_fleeing = 0;
	self.bots_grenade_hold_goal = undefined;

	// a stand-here goal left over from the last life would park the patrol until it goes stale (120 s)
	if ( isdefined( self.bots_goal_seq ) && isdefined( self.bots_goal ) && isdefined( self.bots_goal.kind ) && self.bots_goal.kind == "grenade" )
	{
		self maps\mp\bots_objective::bots_clear_goal();
	}
}

// contract rule 7: release the grenade buttons (and the flee's movement) on death - the press thread endons
// "death" and would otherwise die before its -frag
bots_grenade_release_on_death()
{
	self endon( "disconnect" );
	self waittill( "death" );

	slot = self getentitynumber();
	setarchive( "botaction", slot, "-frag" );
	setarchive( "botaction", slot, "-smoke" );
	setarchive( "botaction", slot, "-flash" );
	setarchive( "botmovement", slot, 0, 0 );
}

// BW IsBotFragging(): +frag / +smoke is down right now
bots_grenade_throwing()
{
	return ( self.bots_grenade_fragging || self.bots_grenade_smoking );
}

// BW IsBotFragging() || IsBotSmoking() as every BW consumer reads them (stance, reload, walk): the after-window
bots_grenade_busy()
{
	if ( !isdefined( self.bots_grenade_frag_after ) )
	{
		return 0;
	}

	return ( self.bots_grenade_frag_after || self.bots_grenade_smoke_after );
}

// ----------------------------------------------------------------------------------------------
//  THE THROW - BW botThrowGrenade / frag() / smoke(). No aim discipline in it: the caller says where.
// ----------------------------------------------------------------------------------------------

// BW botThrowGrenade: presses `time` long, returns 1 if the engine reported grenade_fire within 5 s (blocking).
// nade = a weapon name (ammo test, which button), aimpos = optional: the point the throw should leave towards.
bots_grenade_throw( nade, time, aimpos )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( !isdefined( nade ) )
	{
		return 0;
	}

	if ( !self getammocount( nade ) )
	{
		return 0;
	}

	if ( !isdefined( time ) )
	{
		time = self bots_grenade_cook_time( nade );
	}

	self thread bots_grenade_press( nade, time, aimpos );
	start = gettime();

	for ( i = 0; i < level.bots_grenade_throw_timeout_s * 20; i++ )
	{
		wait 0.05;

		if ( isdefined( self.bots_grenade_fired_time ) && self.bots_grenade_fired_time > start )
		{
			return 1;
		}
	}

	return 0;
}

// BW _bot_utility::frag() / smoke(): the button down for `time` (a frag cooks meanwhile), then 1.25 s of the
// after-flag. A new call for the same button replaces the previous one (the notify), as in BW.
bots_grenade_press( nade, time, aimpos )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	slot = self getentitynumber();
	button = "frag";
	cookable = ( nade == "frag_grenade_mp" );   // IW5: only the frag is held while the button is down

	if ( bots_grenade_is_secondary( nade ) )
	{
		button = "smoke";
		self notify( "bots_grenade_smoke" );
		self endon( "bots_grenade_smoke" );
	}
	else
	{
		self notify( "bots_grenade_frag" );
		self endon( "bots_grenade_frag" );
	}

	// NOT BW: BW presses 0.05 s; the engine has to see a frame with the button down and a later one with it up
	if ( time < level.bots_grenade_min_hold_s )
	{
		time = level.bots_grenade_min_hold_s;
	}

	// NOT BW: everything but the frag leaves on the PRESS - the view has to be on the spot before it
	if ( !cookable && isdefined( aimpos ) )
	{
		self bots_grenade_face( aimpos );
	}

	if ( button == "smoke" )
	{
		setarchive( "botaction", slot, "+smoke" );
		self.bots_grenade_smoking = 1;
		self.bots_grenade_smoke_after = 1;
	}
	else
	{
		setarchive( "botaction", slot, "+frag" );
		self.bots_grenade_fragging = 1;
		self.bots_grenade_frag_after = 1;
	}

	self.bots_grenade_press_since[ button ] = gettime();

	// the cook: turn onto the lob point over aim_time (BW's aim loop does the looking)
	if ( cookable && isdefined( aimpos ) )
	{
		turn = self bots_grenade_aim_time();

		if ( turn > time )
		{
			turn = time;
		}

		self thread bots_grenade_lookat( aimpos, turn );
	}

	wait time;

	// NOT BW: the frag leaves along the view at this moment - make sure it is the lob, whoever else writes the view
	if ( cookable && isdefined( aimpos ) )
	{
		self bots_grenade_face( aimpos );
	}

	if ( button == "smoke" )
	{
		setarchive( "botaction", slot, "-smoke" );
		self.bots_grenade_smoking = 0;
	}
	else
	{
		setarchive( "botaction", slot, "-frag" );
		self.bots_grenade_fragging = 0;
	}

	self.bots_grenade_press_since[ button ] = undefined;

	if ( isdefined( aimpos ) )
	{
		self thread bots_grenade_keep_face( aimpos );
	}

	wait level.bots_grenade_after_s;

	if ( button == "smoke" )
	{
		self.bots_grenade_smoke_after = 0;
	}
	else
	{
		self.bots_grenade_frag_after = 0;
	}
}

// NOT BW: re-assert the lob for two ticks after the release, in case the engine processes the release a
// frame later and a walker wrote the view in between. Only without a target: with one the aim layer owns the view.
bots_grenade_keep_face( pos )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( i = 0; i < 2; i++ )
	{
		if ( !self bots_grenade_has_target() )
		{
			self bots_grenade_face( pos );
		}

		wait 0.05;
	}
}

// BW watchGrenadeFire: the engine notifies "grenade_fire" ( grenade, weaponName ) on the player when it
// leaves the hand (the shipped stock _weapons.gsc: bombsquadwaiter / begingrenadetracking wait for the same)
bots_grenade_watch_fire()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( ;; )
	{
		self waittill( "grenade_fire", nade, weap );
		self.bots_grenade_fired_time = gettime();
	}
}

// NOT BW: a press thread killed between +frag and -frag (game_ended, an error) leaves the button latched,
// and a latched +frag cooks the next grenade to the explosion. Whatever is down longer than the longest cook
// gets released here.
bots_grenade_watch()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	slot = self getentitynumber();

	for ( ;; )
	{
		wait 0.5;
		now = gettime();

		if ( isdefined( self.bots_grenade_press_since[ "frag" ] ) && now - self.bots_grenade_press_since[ "frag" ] > level.bots_grenade_max_hold_ms )
		{
			self bots_grenade_log( self.name + " watchdog released +frag after " + ( now - self.bots_grenade_press_since[ "frag" ] ) + " ms" );
			setarchive( "botaction", slot, "-frag" );
			self.bots_grenade_press_since[ "frag" ] = undefined;
			self.bots_grenade_fragging = 0;
		}

		if ( isdefined( self.bots_grenade_press_since[ "smoke" ] ) && now - self.bots_grenade_press_since[ "smoke" ] > level.bots_grenade_max_hold_ms )
		{
			self bots_grenade_log( self.name + " watchdog released +smoke after " + ( now - self.bots_grenade_press_since[ "smoke" ] ) + " ms" );
			setarchive( "botaction", slot, "-smoke" );
			self.bots_grenade_press_since[ "smoke" ] = undefined;
			self.bots_grenade_smoking = 0;
		}
	}
}

// BW _bot_utility::bw_getValidGrenade: a random grenade (or knife) the bot has ammo for
bots_grenade_pick()
{
	types = [];
	types[ types.size ] = "frag_grenade_mp";
	types[ types.size ] = "smoke_grenade_mp";
	types[ types.size ] = "flash_grenade_mp";
	types[ types.size ] = "concussion_grenade_mp";
	types[ types.size ] = "semtex_mp";
	types[ types.size ] = "throwingknife_mp";
	types[ types.size ] = "emp_grenade_mp";
	possibles = [];

	for ( i = 0; i < types.size; i++ )
	{
		w = types[ i ];

		if ( !self hasweapon( w ) )
		{
			continue;
		}

		if ( !self getammocount( w ) )
		{
			continue;
		}

		possibles[ possibles.size ] = w;
	}

	if ( !possibles.size )
	{
		return undefined;
	}

	return possibles[ randomint( possibles.size ) ];
}

// what the FRAG button throws for this bot (BW grenade_danager presses it blind): first primary offhand with ammo
bots_grenade_primary_offhand()
{
	types = [];
	types[ types.size ] = "frag_grenade_mp";
	types[ types.size ] = "semtex_mp";
	types[ types.size ] = "throwingknife_mp";

	for ( i = 0; i < types.size; i++ )
	{
		w = types[ i ];

		if ( self hasweapon( w ) && self getammocount( w ) )
		{
			return w;
		}
	}

	return undefined;
}

// BW isSecondaryGrenade: thrown through the smoke button (IW5's offhand secondary = the tactical grenade)
bots_grenade_is_secondary( nade )
{
	return ( nade == "concussion_grenade_mp" || nade == "flash_grenade_mp" || nade == "smoke_grenade_mp" || nade == "trophy_mp" || nade == "emp_grenade_mp" || nade == "flare_mp" || nade == "scrambler_mp" || nade == "portable_radar_mp" );
}

// BW: time = 0.5, a frag 2
bots_grenade_cook_time( nade )
{
	if ( nade == "frag_grenade_mp" )
	{
		return level.bots_grenade_cook_frag;
	}

	return level.bots_grenade_cook_other;
}

// ----------------------------------------------------------------------------------------------
//  THE TURN - BW bot_lookat(), reduced to what a throw needs. Angles only through setplayerangles() (rule 2).
//  vectortoangles hands back pitch in [0..360) and getplayerangles in [-90..90] (bug log #5): normalised here.
// ----------------------------------------------------------------------------------------------

// turn to `pos` over `time` in 50 ms steps; a new call cancels the turn in progress
bots_grenade_lookat( pos, time )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self notify( "bots_grenade_look" );
	self endon( "bots_grenade_look" );

	if ( !isdefined( pos ) )
	{
		return;
	}

	if ( !isdefined( time ) || time <= 0 )
	{
		time = 0.05;
	}

	steps = int( time * 20 );

	if ( steps < 1 )
	{
		steps = 1;
	}

	want = vectortoangles( pos - self geteye() );

	for ( i = 0; i < steps; i++ )
	{
		cur = self getplayerangles();
		left = steps - i;
		dp = bots_grenade_clamp_pitch( bots_grenade_clamp180( want[ 0 ] - cur[ 0 ] ) ) / left;
		dy = bots_grenade_clamp180( want[ 1 ] - cur[ 1 ] ) / left;
		self setplayerangles( ( bots_grenade_clamp_pitch( bots_grenade_clamp180( cur[ 0 ] + dp ) ), bots_grenade_clamp180( cur[ 1 ] + dy ), 0 ) );
		wait 0.05;
	}
}

// the view straight onto `pos` (NOT BW: used right before the button that makes the grenade leave)
bots_grenade_face( pos )
{
	want = vectortoangles( pos - self geteye() );
	self setplayerangles( ( bots_grenade_clamp_pitch( bots_grenade_clamp180( want[ 0 ] ) ), bots_grenade_clamp180( want[ 1 ] ), 0 ) );
}

// BW aim_loop, the isfraggingafter branch: the lob point over a last seen position. dist is squared, as in BW
// (a frag for a target 500 units away gets +83 units, one for 1000 units +333)
bots_grenade_lob_at( pos )
{
	dist = distancesquared( self.origin, pos );
	return ( pos[ 0 ], pos[ 1 ], pos[ 2 ] + ( self bots_grenade_viewheight() ) + dist / 3000 );
}

// BW getplayerviewheight() (a builtin no shipped stock script uses): the eye's height over the origin
bots_grenade_viewheight()
{
	v = self geteye() - self getorigin();
	return v[ 2 ];
}

bots_grenade_clamp180( a )
{
	while ( a > 180 )
	{
		a -= 360;
	}

	while ( a < -180 )
	{
		a += 360;
	}

	return a;
}

bots_grenade_clamp_pitch( p )
{
	if ( p > 89 )
	{
		return 89;
	}

	if ( p < -89 )
	{
		return -89;
	}

	return p;
}

// ----------------------------------------------------------------------------------------------
//  GATES
// ----------------------------------------------------------------------------------------------

// BW getThreat() && the entity is alive: bots.gsc's bots_target_loop keeps self.bot_target = { entity, origin, last_seen }
bots_grenade_has_target()
{
	if ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) )
	{
		return 0;
	}

	return maps\mp\_utility::isreallyalive( self.bot_target.entity );
}

// BW bw_inLastStand()
bots_grenade_in_laststand()
{
	return ( isdefined( self.laststand ) && self.laststand );
}

// BW bw_isDefusing() / bw_isPlanting(): the flags the stock sd.gsc sets on the player
bots_grenade_free_to_move()
{
	if ( isdefined( self.isdefusing ) && self.isdefusing )
	{
		return 0;
	}

	if ( isdefined( self.isplanting ) && self.isplanting )
	{
		return 0;
	}

	return 1;
}

// BW grenade_danager's gates, without the remote / frozen ones: the match runs, not in last stand without the
// off-hand perk, not planting / defusing, bots_play_nade on
bots_grenade_can_act()
{
	if ( isdefined( level.gameended ) && level.gameended )
	{
		return 0;
	}

	if ( !maps\mp\_utility::gameflag( "prematch_done" ) )
	{
		return 0;
	}

	if ( self bots_grenade_in_laststand() && !self maps\mp\_utility::_hasperk( "specialty_laststandoffhand" ) )
	{
		return 0;
	}

	if ( !self bots_grenade_free_to_move() )
	{
		return 0;
	}

	if ( !getdvarint( "bots_play_nade" ) )
	{
		return 0;
	}

	return 1;
}

// the objective layer's per-bot state exists (bots_objective_spawn ran): its goal API may be used on this bot
bots_grenade_objective_active()
{
	return isdefined( self.bots_goal_seq );
}

// ----------------------------------------------------------------------------------------------
//  OFFENCE 1 - BW aim_loop's no-trace branch: the cooked grenade at a lost target's last seen position.
//  BW: target is a player, no_trace_time > no_trace_ads_time (and <= no_trace_look_time), no after-target burst
//  on it, rand <= behavior.nade, room above me and above it, min < dist < max.
//  self.bot_seen[entnum] is bots.gsc bots_watch_enemies's visibility stamp (bots_aim.gsc reads the same one).
// ----------------------------------------------------------------------------------------------

bots_grenade_think_target()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( ;; )
	{
		wait 0.05;   // BW aim(): the window between no_trace_ads_time and no_trace_look_time is 100 ms wide for the easiest preset

		if ( self bots_grenade_busy() || self.bots_grenade_fleeing || !self bots_grenade_can_act() )
		{
			continue;
		}

		if ( !self bots_grenade_has_target() )
		{
			self.bots_grenade_lastpos = undefined;
			continue;
		}

		target = self.bot_target.entity;

		if ( !isplayer( target ) )
		{
			continue;
		}

		key = target getentitynumber();

		// BW: not while the after-target burst is on this target (bots_aim.gsc's start_bot_after_target)
		if ( isdefined( self.bots_aim_after_ent ) && isdefined( self.bots_aim_after_pos ) && self.bots_aim_after_ent == key )
		{
			continue;
		}

		if ( !isdefined( self.bot_seen ) || !isdefined( self.bot_seen[ key ] ) )
		{
			continue;
		}

		no_trace_time = gettime() - self.bot_seen[ key ];

		// seen within the last 400 ms (bots_aim.gsc's BOTS_AIM_SEEN_STALE_MS): remember where
		if ( no_trace_time < 400 )
		{
			self.bots_grenade_lastpos = target getorigin();
			self.bots_grenade_lastpos_for = key;
			continue;
		}

		if ( self.bots_grenade_lastpos_for != key || !isdefined( self.bots_grenade_lastpos ) )
		{
			continue;
		}

		// BW aim_loop: the outer no_trace_time <= no_trace_look_time, and the branch's own no_trace_time > no_trace_ads_time
		if ( no_trace_time > self bots_grenade_look_time() || no_trace_time <= self bots_grenade_ads_time() )
		{
			continue;
		}

		nade = self bots_grenade_can_throw_at( self.bots_grenade_lastpos, target );

		if ( !isdefined( nade ) )
		{
			continue;
		}

		self bots_grenade_log( self.name + " " + nade + " at " + target.name + " lastpos lost " + no_trace_time + "ms" );
		self thread bots_grenade_throw( nade, self bots_grenade_cook_time( nade ), self bots_grenade_lob_at( self.bots_grenade_lastpos ) );
		// BW also notifies kill_goal here (its walk_loop stops). Dropped: in this port kill_goal only makes
		// bots_cleanup_astar free the path's waypoint usage mid-walk, and bots_movetowards already stands
		// while there is a target it can engage.
	}
}

// BW's condition list, returning the grenade to throw or undefined. The chance is rolled against the target's
// fixed luck: bots_aim.gsc's per-target obj.rand when it has one (BW self.bot.target.rand), else this file's
// own per-target roll for the life.
bots_grenade_can_throw_at( last_pos, target )
{
	nade = self bots_grenade_pick();

	if ( !isdefined( nade ) )
	{
		return undefined;
	}

	key = target getentitynumber();
	rand = self bots_grenade_target_rand( key );

	if ( rand > self bots_grenade_nade_pct() )
	{
		return undefined;
	}

	eye = self geteye();

	// BW: 75 units of room above me to throw, 100 above the target's last position for it to come down
	if ( !bullettracepassed( eye, eye + ( 0, 0, 75 ), false, self ) )
	{
		return undefined;
	}

	if ( !bullettracepassed( last_pos, last_pos + ( 0, 0, 100 ), false, target ) )
	{
		return undefined;
	}

	// BW: dist > level.bots_mingrenadedistance && dist < level.bots_maxgrenadedistance - never at a target that is close
	dist = distancesquared( self.origin, last_pos );

	if ( dist <= level.bots_grenade_min_dist2 || dist >= level.bots_grenade_max_dist2 )
	{
		return undefined;
	}

	// NOT BW (dev mode): off with bots_play_against_humans 1
	if ( !level.bots_vs_humans && bots_grenade_human_near( last_pos, level.bots_grenade_human_dist2 ) )
	{
		return undefined;
	}

	return nade;
}

// NOT BW, dev mode: bots.gsc never targets a human ("do not touch the player"), so no grenade may be meant for a
// spot a human stands on or next to. dist2 is squared.
bots_grenade_human_near( pos, dist2 )
{
	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( !isdefined( player ) || player maps\mp\bots::bots_is_bot() )
		{
			continue;
		}

		if ( !isdefined( player.sessionstate ) || player.sessionstate != "playing" || !maps\mp\_utility::isreallyalive( player ) )
		{
			continue;
		}

		if ( distancesquared( player.origin, pos ) <= dist2 )
		{
			return 1;
		}
	}

	return 0;
}

bots_grenade_target_rand( key )
{
	if ( isdefined( self.bots_aim_targets ) && isdefined( self.bots_aim_targets[ key ] ) && isdefined( self.bots_aim_targets[ key ].rand ) )
	{
		return self.bots_aim_targets[ key ].rand;
	}

	if ( !isdefined( self.bots_grenade_rand[ key ] ) )
	{
		self.bots_grenade_rand[ key ] = randomint( 100 );
	}

	return self.bots_grenade_rand[ key ];
}

// ----------------------------------------------------------------------------------------------
//  OFFENCE 2 - BW bot_use_grenade_think / bot_use_grenade_think_loop: the blind throw every 4-7 s.
// ----------------------------------------------------------------------------------------------

bots_grenade_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	fast = 0;   // BW data.dofastcontinue: arrived at a grenade waypoint - throw on the next pass, no wait, no roll

	for ( ;; )
	{
		if ( !fast )
		{
			wait randomintrange( level.bots_grenade_think_min_s, level.bots_grenade_think_max_s );

			// BW: chance = behavior.nade / 2, at most 20
			chance = self bots_grenade_nade_pct() / 2;

			if ( chance > level.bots_grenade_think_cap )
			{
				chance = level.bots_grenade_think_cap;
			}

			if ( randomint( 100 ) > chance )
			{
				continue;
			}
		}

		fast = 0;
		nade = self bots_grenade_pick();

		if ( !isdefined( nade ) )
		{
			continue;
		}

		// BW: no target (hasThreat), not already throwing, not frozen / defusing / planting / last stand
		if ( self bots_grenade_has_target() || self bots_grenade_busy() || self.bots_grenade_fleeing || !self bots_grenade_can_act() )
		{
			continue;
		}

		nodes = bots_grenade_nodes();
		loc = undefined;
		node = self bots_grenade_node_near( nodes, level.bots_grenade_node_near );

		if ( isdefined( node ) )
		{
			// BW: standing on a grenade waypoint - throw where it looks
			wp = level.waypoints[ node ];

			if ( isdefined( wp ) && isdefined( wp.angles ) )
			{
				loc = wp.origin + anglestoforward( wp.angles ) * level.bots_grenade_node_lob;
			}
		}
		else
		{
			near = self bots_grenade_nodes_within( nodes, level.bots_grenade_node_seek );

			// BW: a grenade waypoint within 1024 and nobody owns the bot -> go there first. Only through the objective
			// layer: without its patrol integration a second bots_dowalk would fight the patrol for the whole way.
			if ( near.size && self bots_grenade_objective_active() && !isdefined( self.bots_goal ) && !( isdefined( self.bots_lock_goal ) && self.bots_lock_goal ) )
			{
				node = near[ randomint( near.size ) ];
				goal = self maps\mp\bots_objective::bots_set_goal( level.waypoints[ node ].origin, 16 );

				if ( isdefined( goal ) )
				{
					ev = self maps\mp\bots_objective::bots_wait_goal();

					if ( ev != "new_goal" )
					{
						self maps\mp\bots_objective::bots_clear_goal();
					}

					if ( ev == "goal" )
					{
						fast = 1;
					}
				}

				continue;
			}

			// BW: nothing to walk to, or a goal / lock owns the bot - throw straight ahead from here
			node = -1;
			loc = self bots_grenade_spot_ahead();
		}

		if ( !isdefined( loc ) )
		{
			continue;
		}

		if ( !level.bots_vs_humans && bots_grenade_human_near( loc, level.bots_grenade_human_dist2 ) )
		{
			continue;   // NOT BW (dev mode)
		}

		// BW SetScriptAimPos( loc ) + BotStopMoving( true ) + wait 1
		held = self bots_grenade_hold_begin( 0 );

		if ( held && !self bots_grenade_stands_still() )
		{
			self bots_grenade_hold_end();
			held = 0;
		}

		self thread bots_grenade_lookat( loc, self bots_grenade_aim_time() );
		wait level.bots_grenade_aim_wait_s;
		where = " ahead";

		if ( node >= 0 )
		{
			where = " from node " + node;
		}

		self bots_grenade_log( self.name + " " + nade + where );
		self bots_grenade_throw( nade, self bots_grenade_cook_time( nade ), loc );   // BW: back on grenade_fire, at most 5 s later

		if ( held )
		{
			self bots_grenade_hold_end();   // BW ClearScriptAimPos() + BotStopMoving( false )
		}
	}
}

// BW's straight-ahead spot: the wall / ground up to 900 units along the view, 256..1024 away, open sky above
// both ends, aimed dist / 3000 (squared) higher
bots_grenade_spot_ahead()
{
	myEye = self geteye();
	traceForward = bullettrace( myEye, myEye + anglestoforward( self getplayerangles() ) * level.bots_grenade_ahead, false, self );
	loc = traceForward[ "position" ];
	dist = distancesquared( self.origin, loc );

	if ( dist <= level.bots_grenade_min_dist2 || dist >= level.bots_grenade_max_dist2 )
	{
		return undefined;
	}

	if ( !bullettracepassed( self.origin + ( 0, 0, 5 ), self.origin + ( 0, 0, 2048 ), false, self ) )
	{
		return undefined;
	}

	if ( !bullettracepassed( loc + ( 0, 0, 5 ), loc + ( 0, 0, 2048 ), false, self ) )
	{
		return undefined;
	}

	return ( loc[ 0 ], loc[ 1 ], loc[ 2 ] + dist / 3000 );
}

// BW getWaypointsOfType( "grenade" ), built once the waypoints exist
bots_grenade_nodes()
{
	if ( isdefined( level.bots_grenade_nodes ) && level.bots_grenade_nodes.size )
	{
		return level.bots_grenade_nodes;
	}

	if ( isdefined( level.bots_grenade_nodes ) && ( !isdefined( level.waypoints ) || !level.waypoints.size ) )
	{
		return level.bots_grenade_nodes;   // built before the waypoints were loaded: try again on the next call
	}

	list = [];

	if ( isdefined( level.waypoints ) )
	{
		for ( i = level.waypoints.size - 1; i >= 0; i-- )
		{
			wp = level.waypoints[ i ];

			if ( !isdefined( wp ) || !isdefined( wp.type ) || wp.type != "grenade" )
			{
				continue;
			}

			list[ list.size ] = i;
		}
	}

	level.bots_grenade_nodes = list;
	return list;
}

// BW nearAnyOfWaypoints( dist, waypoints ), as the index of the first one within dist (or undefined)
bots_grenade_node_near( nodes, dist )
{
	dist2 = dist * dist;

	for ( i = 0; i < nodes.size; i++ )
	{
		wp = level.waypoints[ nodes[ i ] ];

		if ( !isdefined( wp ) || distancesquared( wp.origin, self.origin ) > dist2 )
		{
			continue;
		}

		return nodes[ i ];
	}

	return undefined;
}

// BW waypointsNear( waypoints, dist )
bots_grenade_nodes_within( nodes, dist )
{
	dist2 = dist * dist;
	answer = [];

	for ( i = 0; i < nodes.size; i++ )
	{
		wp = level.waypoints[ nodes[ i ] ];

		if ( !isdefined( wp ) || distancesquared( wp.origin, self.origin ) > dist2 )
		{
			continue;
		}

		answer[ answer.size ] = nodes[ i ];
	}

	return answer;
}

// ----------------------------------------------------------------------------------------------
//  STAND STILL - BW BotStopMoving( true / false ) + SetScriptAimPos, through the objective layer's goal API
//  (a stand-here goal kills the patrol leg and parks bots_walk_patrol; bots_camp uses the same trick).
//  Returns 1 if the bot was parked. Without the objective layer's spawn (no self.bots_goal_seq) nothing is
//  parked and the caller throws / flees while walking.
// ----------------------------------------------------------------------------------------------

// force 0: only a free bot is parked (BW: HasScriptGoal() || bot_lock_goal -> the walk goes on)
// force 1: camp and follow are ended first (BW: any new goal ends them), an objective goal is pre-empted
bots_grenade_hold_begin( force )
{
	if ( !self bots_grenade_objective_active() )
	{
		return 0;
	}

	blocked = ( isdefined( self.bots_goal ) || ( isdefined( self.bots_lock_goal ) && self.bots_lock_goal ) );

	if ( blocked && !force )
	{
		return 0;
	}

	if ( blocked )
	{
		// bots_objective.gsc: bots_camp_hold and bots_camp_kill_after end on "kill_camp", bots_follow_player and
		// bots_follow_kill_after on "kill_follow"; their own clear never runs then - this one replaces it
		self notify( "kill_camp" );
		self notify( "kill_follow" );
		waittillframeend;
		self maps\mp\bots_objective::bots_clear_goal();
		self.bots_lock_goal = false;
	}

	goal = self maps\mp\bots_objective::bots_set_goal( self getorigin(), level.bots_grenade_hold_radius );

	if ( !isdefined( goal ) )
	{
		return 0;
	}

	goal.kind = "grenade";   // bots_grenade_reset() clears a leftover one on the next spawn
	self.bots_grenade_hold_goal = goal;
	setarchive( "botmovement", self getentitynumber(), 0, 0 );   // the dll keeps the last W: the killed leg cannot let go
	return 1;
}

bots_grenade_hold_end()
{
	goal = self.bots_grenade_hold_goal;
	self.bots_grenade_hold_goal = undefined;

	if ( isdefined( goal ) && self maps\mp\bots_objective::bots_goal_is( goal ) )
	{
		self maps\mp\bots_objective::bots_clear_goal();   // notifies new_goal: whatever owned the bot before re-decides
	}
}

// NOT BW: does the bot stay put for a moment once W is let go? With the objective wiring the stand-here goal parks
// the patrol; without it only a live target makes bots_movetowards yield. Lets the callers degrade instead of
// fighting a walker for the view (blind throw) or running nowhere (flee).
bots_grenade_stands_still()
{
	start = self getorigin();
	setarchive( "botmovement", self getentitynumber(), 0, 0 );
	wait level.bots_grenade_probe_s;
	return ( distancesquared( start, self getorigin() ) <= level.bots_grenade_still2 );
}

// ----------------------------------------------------------------------------------------------
//  DEFENCE - BW grenade_danager / grenade_danager_loop: an enemy frag at rest next to the bot -> throw one
//  back. NOT BW: with bots_grenade_flee 1 the bot runs first (bots_grenade_flee), the throw back is what is
//  left when it could not.
// ----------------------------------------------------------------------------------------------

bots_grenade_danager()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( ;; )
	{
		wait level.bots_grenade_poll_s;

		if ( !self bots_grenade_can_act() || self bots_grenade_busy() || self.bots_grenade_fleeing )
		{
			continue;
		}

		danger = undefined;

		// NOT BW, and first: run out of it. Its own radius (320 units) - BW's throw back below only looks 141 units.
		if ( getdvarint( "bots_grenade_flee" ) )
		{
			danger = self bots_grenade_find_danger( level.bots_grenade_flee_dist2 );

			if ( isdefined( danger ) && self bots_grenade_flee( danger ) )
			{
				continue;
			}
		}

		// BW grenade_danager_loop: the throw back, within its own 20000 (squared)
		danger = self bots_grenade_find_danger( level.bots_grenade_danger_dist2 );

		if ( isdefined( danger ) )
		{
			self bots_grenade_throwback( danger );
		}
	}
}

// BW grenade_danager_loop, as a search: the newest enemy frag that rests within dist2 (squared) of the bot, in
// sight. BW's own call is with level.bots_grenade_danger_dist2 (20000); the NOT BW flee calls it wider.
bots_grenade_find_danger( dist2 )
{
	list = level.bots_grenade_frags;

	if ( !isdefined( list ) )
	{
		return undefined;
	}

	myEye = self geteye();

	for ( i = list.size - 1; i >= 0; i-- )
	{
		frag = list[ i ];

		if ( !isdefined( frag ) || !isdefined( frag.grenade ) )
		{
			continue;
		}

		// NOT BW: an entry older than the tracker's cap is a ghost (its grenade is gone, its reference did not clear)
		if ( gettime() - frag.time > level.bots_grenade_track_ms )
		{
			continue;
		}

		if ( isdefined( level.teambased ) && level.teambased && isdefined( frag.team ) && frag.team == self.team )
		{
			continue;
		}

		if ( isdefined( frag.owner ) && frag.owner == self )
		{
			continue;   // NOT BW (FFA): my own
		}

		if ( lengthsquared( frag.velocity ) > level.bots_grenade_rest_vel2 )
		{
			continue;   // still flying / bouncing
		}

		if ( distancesquared( self.origin, frag.origin ) > dist2 )
		{
			continue;
		}

		if ( !bullettracepassed( myEye, frag.origin, false, self ) )
		{
			continue;
		}

		return frag;
	}

	return undefined;
}

// BW: the loop's tail, frag() with the default 0.05 s press. Where BW's aim loop happens to look (the current
// target's last seen position, dist / 3000 up) is kept; with no target the throw turns on the thrower instead.
// Never at a human: a human's frag is fled from, not answered (dev mode - bots do not attack humans).
bots_grenade_throwback( frag )
{
	nade = self bots_grenade_primary_offhand();

	if ( !isdefined( nade ) )
	{
		return;   // NOT BW: BW presses anyway and its isfraggingafter blocks for 1.3 s for nothing
	}

	aimpos = undefined;
	label = "nowhere";

	if ( self bots_grenade_has_target() && isdefined( self.bots_grenade_lastpos ) && self.bots_grenade_lastpos_for == self.bot_target.entity getentitynumber() )
	{
		aimpos = self bots_grenade_lob_at( self.bots_grenade_lastpos );
		label = self.bot_target.entity.name + " lastpos";
	}
	else if ( isdefined( frag.owner ) && frag.owner maps\mp\bots::bots_is_bot() && maps\mp\_utility::isreallyalive( frag.owner ) )
	{
		aimpos = self bots_grenade_lob_at( frag.owner getorigin() );
		label = frag.owner.name;
	}
	else if ( isdefined( frag.owner ) && !frag.owner maps\mp\bots::bots_is_bot() )
	{
		return;
	}

	// BW frag(): 0.05 s, no cooking. NOT BW: with no target nothing else turns us - hold while the turn runs
	time = level.bots_grenade_min_hold_s;

	if ( isdefined( aimpos ) && !self bots_grenade_has_target() )
	{
		time = self bots_grenade_aim_time();
	}

	self bots_grenade_log( self.name + " throwback " + nade + " -> " + label );
	self thread bots_grenade_throw( nade, time, aimpos );
}

// NOT BW - BW IW5 has no flee (its "grenade_danager" is the throw back above). Run out of an enemy frag at rest
// within 320 units: park the patrol, stand up, take the freest direction away from the grenade (16 traces over
// 256 units), run up to 1 s or until 400 units from it. The movement is relative to the CURRENT view each tick
// (forward / strafe / back), so the aim layer may keep the view on a target and the bot still runs away.
// Returns 1 if it ran. Runs only when nothing else moves the bot (bots_grenade_stands_still).
bots_grenade_flee( frag )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	if ( self.bots_grenade_fleeing )
	{
		return 0;
	}

	self.bots_grenade_fleeing = 1;
	slot = self getentitynumber();

	self bots_grenade_hold_begin( 1 );
	setarchive( "botmovement", slot, 0, 0 );

	// stand up to run (bots_weapon_stance's own state is restored below; ignored until the dll knows the verbs)
	crouched = ( isdefined( self.bots_stance ) && self.bots_stance != "stand" );

	if ( crouched )
	{
		setarchive( "botaction", slot, "-gocrouch" );
		setarchive( "botaction", slot, "-goprone" );
	}

	fled = 0;

	if ( self bots_grenade_stands_still() && isdefined( frag.grenade ) )
	{
		yaw = self bots_grenade_flee_yaw( frag.origin );
		label = "unknown";

		if ( isdefined( frag.owner ) && isdefined( frag.owner.name ) )
		{
			label = frag.owner.name;
		}

		self bots_grenade_log( self.name + " flees from " + label + " " + int( distance( self.origin, frag.origin ) ) + "u" );
		endtime = gettime() + int( level.bots_grenade_flee_time_s * 1000 );

		while ( gettime() < endtime && isdefined( frag.grenade ) && distancesquared( self.origin, frag.origin ) < level.bots_grenade_flee_safe2 )
		{
			if ( !self bots_grenade_has_target() )
			{
				self setplayerangles( ( 0, yaw, 0 ) );   // look where we run; with a target the aim layer keeps the view
			}

			// world direction `yaw` in the view's frame: forward = cos( yaw - view ), right = -sin( yaw - view )
			view = self getplayerangles();
			a = bots_grenade_clamp180( yaw - view[ 1 ] );
			setarchive( "botmovement", slot, int( cos( a ) * 127 ), int( 0 - sin( a ) * 127 ) );
			wait 0.05;
		}

		fled = 1;
	}

	setarchive( "botmovement", slot, 0, 0 );

	if ( crouched )
	{
		if ( self.bots_stance == "prone" )
		{
			setarchive( "botaction", slot, "+goprone" );
		}
		else
		{
			setarchive( "botaction", slot, "+gocrouch" );
		}
	}

	self bots_grenade_hold_end();
	self.bots_grenade_fleeing = 0;
	return fled;
}

// the direction to run: the freest of 16 over 256 units, preferring the one straight away from the grenade
// (BW getRandomLargestStafe's 8 traces, weighted)
bots_grenade_flee_yaw( from )
{
	org = self getorigin();
	view = self getplayerangles();
	away = ( org[ 0 ] - from[ 0 ], org[ 1 ] - from[ 1], 0 );

	if ( lengthsquared( away ) < 1 )
	{
		away = anglestoforward( ( 0, view[ 1 ], 0 ) );   // standing on it: any way is away
	}

	away = vectornormalize( away );
	eye = self geteye();
	best = view[ 1 ];
	bestscore = -1;

	for ( i = 0; i < 16; i++ )
	{
		yaw = i * 22.5;
		dir = ( cos( yaw ), sin( yaw ), 0 );
		tr = bullettrace( eye, eye + dir * level.bots_grenade_flee_run, false, self );
		score = tr[ "fraction" ] * ( 1 + vectordot( dir, away ) );

		if ( score > bestscore )
		{
			bestscore = score;
			best = yaw;
		}
	}

	return best;
}

// ----------------------------------------------------------------------------------------------
//  THE FRAG LIST - BW _bot.gsc onGrenadeFire / AddToFragList / thinkFrag (level.bots_fraglist).
//  One "connected" listener for the whole level; one "grenade_fire" watcher per player.
// ----------------------------------------------------------------------------------------------

bots_grenade_on_connect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread bots_grenade_on_fire();
	}
}

// BW onGrenadeFire (threaded for every player, bots and humans): the engine's "grenade_fire" with a frag_*
// weapon puts the grenade on the list. BW's smoke list is not ported (vision layer).
bots_grenade_on_fire()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "grenade_fire", nade, weap );

		if ( !isdefined( nade ) || !isdefined( weap ) )
		{
			continue;
		}

		if ( issubstr( weap, "frag_" ) )
		{
			bots_grenade_list_add( nade, weap, self );
		}
	}
}

// BW AddToFragList: origin and velocity (20 Hz), the grenade, who threw it and their team
bots_grenade_list_add( nade, weap, who )
{
	if ( !isdefined( level.bots_grenade_frags ) )
	{
		level.bots_grenade_frags = [];
	}

	entry = spawnstruct();
	entry.origin = nade getorigin();
	entry.velocity = ( 0, 0, 0 );
	entry.grenade = nade;
	entry.owner = who;

	if ( isdefined( who.team ) )
	{
		entry.team = who.team;
	}

	entry.weap = weap;
	entry.time = gettime();
	level.bots_grenade_frags[ level.bots_grenade_frags.size ] = entry;

	level thread bots_grenade_track( entry );
}

// BW thinkFrag: follow the grenade while it exists (the reference turns undefined when it explodes), then
// leave the list. NOT BW: at most 10 s whatever happened.
bots_grenade_track( entry )
{
	level endon( "game_ended" );
	endtime = entry.time + level.bots_grenade_track_ms;

	while ( isdefined( entry.grenade ) && gettime() < endtime )
	{
		nowOrigin = entry.grenade getorigin();
		entry.velocity = ( nowOrigin - entry.origin ) * 20;
		entry.origin = nowOrigin;
		wait 0.05;
	}

	entry.grenade = undefined;
	level.bots_grenade_frags = bots_grenade_remove( level.bots_grenade_frags, entry );
}

// BW bwArrRemove
bots_grenade_remove( arr, val )
{
	out = [];

	for ( i = 0; i < arr.size; i++ )
	{
		if ( isdefined( arr[ i ] ) && arr[ i ] != val )
		{
			out[ out.size ] = arr[ i ];
		}
	}

	return out;
}
