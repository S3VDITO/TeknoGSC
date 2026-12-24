// bots_objective.gsc - objectives and team play for the TeknoMW3 bot port.
// Port of ineedbots' Bot Warfare for IW5 (_bot_script.gsc objective thinkers + the SetScriptGoal
// walking they use, from _bot_internal.gsc). Everything here follows the TeknoGSC README.
//
// GAMETYPES COVERED (level.gametype on Tekno = lowercased g_gametype):
//   war  (TDM) : no objective; camp + follow only (team play). bots_play_obj threads return at once.
//   dom        : bots_dom_cap (capture), bots_dom_def (defend a flashing flag), bots_dom_spawnkill
//   koth (HQ)  : bots_hq - capture / defend / wait for the live HQ.  ("hq" IS koth on IW5)
//   sd         : bots_sd_attackers (get bomb, escort, plant, guard), bots_sd_defenders (camp bomb,
//                protect a site, defuse)
//
// PORTED (BW name -> here)
//   start_bot_threads obj section          -> bots_play_obj
//   SetScriptGoal / ClearScriptGoal /
//   HasScriptGoal                          -> bots_set_goal / bots_clear_goal / bots_has_goal
//   doWalk + watchOnGoal + killWalkOnEvents
//   + doWalkScriptNotify + initAStar /
//   removeAStar / cleanUpAStar (the abort  -> bots_goal_walk (bots_dowalk in an abortable thread)
//   and notify parts; the A* itself is bots_nav.gsc, verbatim, not touched)
//   bw_waittill_any_return / waittill_string -> bots_wait_any_return / bots_wait_string
//   bot_inc_bots                           -> bots_inc_bots
//   bots_watch_touch_obj, bot_escort_obj,
//   bot_get_obj, bot_defend_site, bot_go_plant,
//   bot_go_defuse, bot_dom_watch_flags,
//   bot_dom_watch_for_flashing, bot_dom_go_cap_flag,
//   bot_hq_go_cap, bot_hq_watch_flashing   -> one generic watcher: bots_watch( event, condition )
//   bot_dom_cap_think(_loop)               -> bots_dom_cap / bots_dom_cap_loop
//   bot_dom_def_think(_loop)               -> bots_dom_def / bots_dom_def_loop
//   bot_dom_spawn_kill_think(_loop)        -> bots_dom_spawnkill / _loop
//   bot_hq(_loop)                          -> bots_hq / bots_hq_loop        (adapted, see below)
//   bot_sd_attackers(_loop)                -> bots_sd_attackers / _loop
//   bot_sd_defenders(_loop)                -> bots_sd_defenders / _loop
//   BotPressUse + bot_wait_stop_move       -> bots_hold_use + bots_wait_stop_move
//   bw_isBombCarrier / bw_inLastStand /
//   bw_isInUse                             -> bots_is_carrier / bots_in_laststand / bots_site_busy
//   bot_array_nearest_curorigin, bw_random -> bots_nearest_of, bots_random_pick
//   getWaypointsOfType("camp")             -> bots_campspots
//   bot_think_camp(_loop), CampAtSpot,
//   killCampAfterTime                      -> bots_camp / bots_camp_loop / bots_camp_hold / _kill_after
//   bot_think_follow(_loop), followPlayer,
//   killFollowAfterTime                    -> bots_follow / bots_follow_loop / bots_follow_player / _kill_after
//
// DROPPED, and why
//   bot_cap (ctf), bot_sab, bot_dem_* (dd), bot_gtnw, bot_oneflag, bot_arena, bot_vip, bot_conf,
//   bot_grnd, bot_tdef, bot_infect : not in the gametype list we run.
//   BotNotifyBotEvent                      : debug notify; replaced by ONE printconsole line per
//                                            decision (bots_obj_log, dvar bots_obj_debug).
//   BotRandomStance / BotSetStance         : no verified prone()/crouch() on this engine; planting
//                                            works standing.
//   SetScriptAimPos / ClearScriptAimPos    : bots_aim owns the view. Camp faces the spot's angles
//                                            itself, only while it has no target.
//   follow_target (follow the THREAT)      : needs BW's hasThreat()/getThreat(); bots_aim already
//                                            turns to the target. Only bot_think_follow is ported.
//   bot_do_random_action_for_objective     : needs BotUseRandomEquipment / stance. Bots just stand.
//   gettimepassed()/bw_isPlanting on self  : kept only where stock sets the same flag.
//
// ADAPTED TO STOCK TEKNO (verified in the decompiled stock gametype scripts, not assumed)
//   koth : BW reads level.radio / radio.gameobject. Tekno stock koth.gsc has NO level.radio; it has
//          level.radioobject (the live HQ's use object) and level.radios[]. This file uses
//          level.radioobject. "HQ revealed but not online yet" = allowuse not yet called, i.e.
//          interactteam == "none" (guarded) or onuse not yet assigned (stock sets onuse when it goes live).
//   sd   : BW reads level.defuseobject. Tekno stock sd.gsc never sets it (the defuse object is a
//          local). bots_sd_defuse_site() finds the planted site instead: the one whose
//          bombdefusetrig was moved to the bomb (the others sit 10000 units under the map). The
//          bomb itself is level.sdbombmodel. "somebody is planting/defusing" (BW bw_isInUse) is read
//          from the PLAYER flags isplanting / isdefusing that stock sd.gsc sets, with site.inuse as
//          a first choice.
//   usetime : stock stores SECONDS (planttime/defusetime dvars, clamped 0..20). BW does
//          usetime/1000 + 3, which would hold +use for ~3 s here. bots_hold_time normalises both.
//   dom  : getteamflagcount / getflagteam / level.flags / useobj.objpoints[team].isflashing exist
//          as BW uses them. (BW's "nearest flag" loop indexed level.flags instead of its own
//          flags[] array - fixed.)
//
// NOT VERIFIED (needs a live server; do not trust until seen in gsc_hook.log)
//   - istouching() on a bot player against flag / radiotrigger / bombzone triggers. Stock tdef.gsc
//     does pass a player to it (the victim), but no cap has been observed yet; bots_touching adds an
//     80-unit fallback so a false negative still caps.
//   - useobj.curprogress and objpoints[team].isflashing on Tekno (both guarded: undefined progress
//     never breaks the cap loop, undefined isflashing = "not under attack").
//   - +use through setarchive("botaction", slot, "+use"): the dll's table has "use" -> BTN_USE
//     (loader/botcmd.c), but no plant/defuse has been observed yet.
//   - the carrier / drop fields level.sdbomb.carrier, .curorigin, .visuals[0] (all guarded).
//   - bots_camp / bots_follow behaviour in game (ported blind from BW).
//
// LINES TO ADD TO bots.gsc (NOT applied here)
//   WITHOUT LINE 1 EVERYTHING HERE IS SILENTLY OFF: the bots_play_obj / bots_play_camp /
//   bots_obj_debug dvars only get their defaults inside bots_objective_init, and every thinker
//   reads its dvar (getdvarint of a missing dvar = 0).
//   1) in bots_init(), right after maps\mp\mp_dome\wps_dome::load_waypoints(); (needs the waypoints):
//          maps\mp\bots_objective::bots_objective_init();
//   2) in bots_think(), right after   self thread bots_aim_release();   (the per-bot thread):
//          self thread maps\mp\bots_objective::bots_objective_spawn();
//   3) THE ONE-LINE CHANGE in bots_think()'s loop - replace
//          reached = self bots_dowalk( level.waypoints[dest].origin, 64 );
//      with
//          reached = self maps\mp\bots_objective::bots_walk_patrol( level.waypoints[dest].origin, 64 );
//      bots_walk_patrol is a drop-in for bots_dowalk (same args, same true/false): while
//      bots_pick_goal() returns an objective origin it stands by (no movement writes, no logs) and
//      lets the objective walk own the bot; otherwise it walks the random node, in a child thread so
//      a new objective goal can abort that leg (kill_patrol) without killing the patrol loop.
//      Why not simply `dest = self bots_pick_goal()`?  bots_think is the bot's only walker and
//      bots_dowalk cannot be aborted: an objective set mid-leg would wait up to a minute (a 60-node
//      path) or stack a second bots_dowalk on the same botmovement slot (two headings every 50 ms),
//      and a bare yield loop around bots_random_node would spin the existing "BOTS: replan" log every
//      0.5 s. bots_pick_goal() is the public hook (returns the origin or undefined) and is what
//      bots_walk_patrol consults.
//   Side effect of 3): bots_walk_patrol endons "spawned_player", so the OLD patrol dies at respawn.
//      Today bots_think only endons death, so an sd round reset (respawn without a death) stacks a
//      second patrol loop under bots_input's new one. (bots_target / bots_aim still stack the same
//      way; adding self endon( "spawned_player" ) to those two in bots.gsc would fix it.)
//
// ENGINE NOTES honoured: no init/main/walk/cap/hq/target/stance/aim/reload names (all prefixed
// bots_), angles only via setplayerangles, input only via the FUNCTION-slot setarchive forms with
// self getentitynumber(), every per-bot thread endons "death" + "disconnect" (+ "spawned_player"),
// cross-script calls fully qualified, no printconsole faster than one line per decision.

#include maps\mp\_utility;

// BW defaults: bots_play_obj, bots_play_camp (set in bots_objective_init), behavior.camp = 50,
// behavior.follow = 50, skill.help_dist = 10000. The 1024 "already near" radius is BW's literal.
#define BOTS_OBJ_CAMP_PCT 50
#define BOTS_OBJ_FOLLOW_PCT 50
#define BOTS_OBJ_HELP_DIST 10000
#define BOTS_OBJ_NEAR 1024
#define BOTS_OBJ_GOAL_STALE_MS 120000   // a goal nobody clears any more is dropped after this
#define BOTS_OBJ_USE_EXTRA 3.0          // BW: hold use for usetime + 3 s
#define BOTS_OBJ_ESCORT_RETARGET 384    // escort: re-target when the carrier moved this far

// ================================================================================================
//  INIT / SPAWN
// ================================================================================================

// Called from bots_init AFTER the waypoints are loaded. The stock objective entities (level.flags,
// level.bombzones, level.radioobject) are created later by the gametype's onstartgametype, so nothing
// is looked up here; each thinker looks its own up at run time and returns unless it is its gametype.
bots_objective_init()
{
	// BW: if ( getdvar( "bots_play_obj" ) == "" ) setdvar( "bots_play_obj", true );
	if ( getdvar( "bots_play_obj" ) == "" )
	{
		setdvar( "bots_play_obj", "1" );
	}

	if ( getdvar( "bots_play_camp" ) == "" )
	{
		setdvar( "bots_play_camp", "1" );
	}

	if ( getdvar( "bots_obj_debug" ) == "" )
	{
		setdvar( "bots_obj_debug", "0" );   // 0 = no objective lines (every decision wrote a line = ~1 per second in game); 1 = one line per decision
	}

	// BW getWaypointsOfType( "camp" ) = crouch nodes with exactly one child. Synchronous like the
	// dvars: it must exist before the first spawn.
	level.bots_campspots = bots_campspots();

	wpcount = 0;

	if ( isdefined( level.waypoints ) )
	{
		wpcount = level.waypoints.size;
	}

	// the printconsole dispatcher is installed a frame after bots_init runs (see bots_init): the
	// synchronous line would be dropped, so say it from a thread
	level thread bots_obj_init_log( wpcount );
	level thread bots_obj_score_log();
}

// Domination: one line per CHANGE of the flag counts (the proof that caps really happen). Polled every
// 0.5 s, logged only on a change - never per frame (port contract rule 6).
bots_obj_score_log()
{
	level endon( "game_ended" );
	last = "";

	for ( ;; )
	{
		wait 0.5;

		if ( level.gametype != "dom" )
		{
			continue;
		}

		cur = maps\mp\gametypes\dom::getteamflagcount( "allies" ) + "-" + maps\mp\gametypes\dom::getteamflagcount( "axis" );

		if ( cur != last )
		{
			last = cur;
			setarchive( "printconsole", "BOTS: dom flags allies-axis " + cur );
		}
	}
}

bots_obj_init_log( wpcount )
{
	wait 1;
	setarchive( "printconsole", "BOTS: objective init gametype=" + level.gametype + " waypoints=" + wpcount + " camps=" + level.bots_campspots.size );
}

// Per-bot thread (from bots_think, once per spawn). Resets the per-life state and starts the thinkers.
bots_objective_spawn()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	// BW resetBotVars. A goal left over from the last life would park the patrol for ever.
	self.bots_goal = undefined;
	self.bots_goal_seq = 0;
	self.bots_lock_goal = false;

	// a dead / respawned bot must not keep W or +use held (contract rule 7)
	self thread bots_goal_release();

	self thread bots_play_obj();

	if ( getdvarint( "bots_play_camp" ) )
	{
		self thread bots_camp();
		self thread bots_follow();
	}
}

// BW start_bot_threads() obj section. Every thinker returns at once unless it is its gametype.
bots_play_obj()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( !getdvarint( "bots_play_obj" ) )
	{
		return;
	}

	// BW start_bot_threads waits for it; stock koth / grnd / infect / jugg / vip wait for it too
	gameflagwait( "prematch_done" );

	self thread bots_dom_cap();
	self thread bots_dom_def();
	self thread bots_dom_spawnkill();
	self thread bots_hq();
	self thread bots_sd_attackers();
	self thread bots_sd_defenders();
}

// On death or respawn: drop the goal, release W and +use.
bots_goal_release()
{
	self endon( "disconnect" );

	// "death" is one of the events, so bots_wait_any_return adds no extra endon for it
	self bots_wait_any_return( "death", "spawned_player", undefined );

	self.bots_goal = undefined;
	self.bots_lock_goal = false;
	setarchive( "botmovement", self getentitynumber(), 0, 0 );
	setarchive( "botaction", self getentitynumber(), "-use" );
}

// ================================================================================================
//  GOAL API - BW SetScriptGoal / ClearScriptGoal / HasScriptGoal / doWalk
//  bots_set_goal is non-blocking: the bot walks there in its own thread and the caller waits on
//  "goal" / "bad_path" / "new_goal" (bots_wait_goal). Setting a goal pre-empts whatever walks now:
//  the previous goal walk (endon new_goal), the patrol's random leg (kill_patrol), a plant/defuse
//  that is holding +use (endon new_goal + the -use below).
// ================================================================================================

// keepid: re-target a goal the caller already owns (escort) so its waiter keeps waiting on it.
// Returns the goal (a struct: origin / radius / time, id = the decision, seq = this one walk) or undefined.
bots_set_goal( origin, radius, keepid )
{
	if ( !isdefined( origin ) )
	{
		return undefined;
	}

	self notify( "new_goal" );    // ends the previous goal walk; returns "new_goal" to whoever waited on it
	self notify( "kill_goal" );   // bots_cleanup_astar: frees the aborted walk's waypoint usage
	self notify( "kill_patrol" ); // ends the patrol's random leg (bots_patrol_leg)
	setarchive( "botaction", self getentitynumber(), "-use" );   // a pre-empted plant / defuse lets go

	if ( !isdefined( self.bots_goal_seq ) )
	{
		self.bots_goal_seq = 0;
	}

	// IW5 never frees a spawnstruct (see below): a fresh struct per goal leaked thousands of
	// entries per round. Reuse the per-bot struct - the old walk thread dies on the "new_goal"
	// endon before the fields are rewritten, and bots_goal_is compares seq, not identity.
	if ( !isdefined( self.bots_goal ) )
	{
		self.bots_goal = spawnstruct();
	}
	goal = self.bots_goal;
	goal.origin = origin;
	goal.radius = radius;
	goal.time = gettime();

	if ( isdefined( keepid ) )
	{
		goal.id = keepid;
	}
	else
	{
		self.bots_goal_seq++;
		goal.id = self.bots_goal_seq;
	}

	self.bots_goal_seq++;
	goal.seq = self.bots_goal_seq;   // unique per walk, never reused: two walkers can never both think they are current

	self.bots_goal = goal;
	self thread bots_goal_walk( goal );

	return goal;
}

// BW ClearScriptGoal
bots_clear_goal()
{
	self notify( "new_goal" );
	self notify( "kill_goal" );
	self.bots_goal = undefined;
	setarchive( "botmovement", self getentitynumber(), 0, 0 );   // nothing steers until the patrol resumes
}

// BW HasScriptGoal
bots_has_goal()
{
	return isdefined( self.bots_goal );
}

// Public hook for bots_think: the origin of the objective the bot is committed to, or undefined
// (-> the bot is free to walk a random node). bots_walk_patrol consults it.
bots_pick_goal()
{
	if ( isdefined( self.bots_goal ) )
	{
		return self.bots_goal.origin;
	}

	return undefined;
}

// is this exact walk (by seq) still the bot's current goal? For the walker itself: a re-target with
// the same id is a NEW walk, so the old walker must stop.
bots_goal_is( goal )
{
	return ( isdefined( self.bots_goal ) && isdefined( goal ) && isdefined( goal.seq ) && self.bots_goal.seq == goal.seq );
}

// is the bot's current goal still this DECISION's (by id)? For a waiter: its own re-target (escort,
// keepid) keeps it "mine"; another thinker's goal does not.
bots_goal_mine( goal )
{
	return ( isdefined( self.bots_goal ) && isdefined( goal ) && isdefined( goal.id ) && self.bots_goal.id == goal.id );
}

// BW doWalk + watchOnGoal + killWalkOnEvents + doWalkScriptNotify: bots_dowalk in an abortable
// thread, then "goal" / "bad_path" to the waiter. Aborted by a new goal, and by a watcher that
// declares the goal reached (touching the trigger) or obsolete.
bots_goal_walk( goal )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "new_goal" );
	self endon( "goal" );       // a watcher declared it reached: stop walking
	self endon( "bad_path" );   // a watcher declared it obsolete / unreachable: stop walking

	waittillframeend;   // the walks killed by bots_set_goal are gone; their last movement write was last frame

	if ( !self bots_goal_is( goal ) )
	{
		return;
	}

	// BW watchOnGoal: already within the radius -> "goal" at once. Never A*-walk to our own feet:
	// bots_dowalk has no watchOnGoal and would drag a stand-here goal (cap / plant / camp) to the
	// next waypoint.
	if ( distancesquared( self getorigin(), goal.origin ) <= goal.radius * goal.radius )
	{
		goal.beat = -1;
		self notify( "goal" );
		return;
	}

	// BW watchOnGoal: bots_dowalk has no within-radius abort and would walk the whole path onto the
	// objective even for a 256 "hang around" or 1024 "spawnkill" goal. Stop the moment we are near enough.
	self thread bots_watch( "goal", ::bots_cond_within, goal, undefined );

	// heartbeat: goal.beat tells the brains whether this walk is ALIVE (steering the bot and
	// carrying the combat strafe inside movetowards) or DEAD (returned - arrived/bad_path/gave
	// up; bots_goal stays set but nothing writes movement any more). The walker stamps -1 on
	// exit; bots_goal_heartbeat ticks a live beat until then.
	self thread bots_goal_heartbeat( goal );

	reached = self maps\mp\bots::bots_dowalk( goal.origin, goal.radius );
	goal.beat = -1;   // the walk is over - any beat after this is stale
	self notify( "bots_goal_done" );   // stop the heartbeat NOW - it would otherwise stamp over the -1

	if ( !self bots_goal_is( goal ) )
	{
		return;   // superseded while walking: its waiter already left with "new_goal"
	}

	if ( reached )
	{
		self notify( "goal" );
	}
	else
	{
		self notify( "bad_path" );
	}
}

// the walk thread's pulse: stamps goal.beat every 0.25 s while the walk lives. The brains'
// walkalive test reads it (a walk that gave up mid-route leaves the beat stale, so the brain
// re-locks at once instead of holding a statue). Dies with the walk on new_goal/death.
bots_goal_heartbeat( goal )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "new_goal" );
	self endon( "bots_goal_done" );

	// THE STAMP COMES FIRST in the loop body: the goal struct is REUSED across walks and
	// carries beat = -1 from the previous walk - a check-first loop saw the stale -1 and
	// exited without ever stamping (walkalive stayed false forever - nobody walked).
	while ( isdefined( goal ) && self bots_goal_is( goal ) )
	{
		goal.beat = gettime();
		wait 0.25;
	}
}

// ================================================================================================
//  PATROL INTEGRATION - the one changed line in bots_think (see the header)
// ================================================================================================

// Drop-in for bots_dowalk( origin, radius ) -> true/false. While an objective owns the bot
// (bots_pick_goal() is defined) it stands by; then walks the random leg in a child thread so a new
// objective goal can abort it without killing the patrol loop that called this.
bots_walk_patrol( origin, radius )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );   // the old patrol dies at respawn instead of stacking under the new one

	for ( ;; )
	{
		// objective owns the bot -> stand by (no movement writes, no logs)
		while ( isdefined( self.bots_goal ) && gettime() - self.bots_goal.time < BOTS_OBJ_GOAL_STALE_MS )
		{
			wait 0.5;
		}

		if ( isdefined( self.bots_goal ) )
		{
			self bots_clear_goal();   // stale: every thinker that could clear it is gone
		}

		self.bots_patrol_reached = undefined;
		self thread bots_patrol_leg( origin, radius );

		// reached undefined = the leg never ran (a goal arrived in the frame it was born in)
		if ( self bots_wait_any_return( "patrol_leg_done", "kill_patrol", undefined ) == "patrol_leg_done" && isdefined( self.bots_patrol_reached ) )
		{
			return self.bots_patrol_reached;
		}

		// the leg was killed by a goal: stand by until the objective lets go, then walk again
	}
}

// The random leg itself, in its own thread so "kill_patrol" can end it.
bots_patrol_leg( origin, radius )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "kill_patrol" );

	// our endons only count once this thread runs: a kill_patrol notified in the frame we were born in
	// would be missed, so look at the goal directly before walking
	waittillframeend;

	if ( isdefined( self.bots_goal ) )
	{
		self notify( "patrol_leg_done" );   // bots_patrol_reached stays undefined = preempted
		return;
	}

	self.bots_patrol_reached = self maps\mp\bots::bots_dowalk( origin, radius );
	self notify( "patrol_leg_done" );
}

// ================================================================================================
//  WAIT HELPERS - BW bw_waittill_any_return / waittill_string
// ================================================================================================

// Returns the first of up to three events that fires on self. The calling thread dies on "death"
// unless "death" is one of the events.
bots_wait_any_return( ev1, ev2, ev3 )
{
	if ( ev1 != "death" && ( !isdefined( ev2 ) || ev2 != "death" ) && ( !isdefined( ev3 ) || ev3 != "death" ) )
	{
		self endon( "death" );
	}

	box = spawnstruct();
	self thread bots_wait_string( ev1, box );

	if ( isdefined( ev2 ) )
	{
		self thread bots_wait_string( ev2, box );
	}

	if ( isdefined( ev3 ) )
	{
		self thread bots_wait_string( ev3, box );
	}

	box waittill( "returned", which );
	box notify( "die" );
	return which;
}

bots_wait_string( ev, box )
{
	// an awaited event must not also be an endon here: the endon would kill this thread before its
	// waittill resumes it, the mailbox would never be told, and the caller would wait for ever
	if ( ev != "death" )
	{
		self endon( "death" );
	}

	if ( ev != "spawned_player" )
	{
		self endon( "spawned_player" );
	}

	self endon( "disconnect" );
	box endon( "die" );
	self waittill( ev );
	box notify( "returned", ev );
}

// Every objective thinker waits through this: goal / bad_path / new_goal. Then W is released (a walk
// killed by a watcher leaves the last botmovement standing) and the walk's waypoint usage is freed.
bots_wait_goal()
{
	ev = self bots_wait_any_return( "goal", "bad_path", "new_goal" );
	setarchive( "botmovement", self getentitynumber(), 0, 0 );
	self notify( "kill_goal" );
	return ev;
}

// Like bots_wait_goal, but a "new_goal" that is only the caller's own re-target (same id) is ignored.
bots_wait_goal_mine( goal )
{
	for ( ;; )
	{
		ev = self bots_wait_goal();

		if ( ev != "new_goal" || !self bots_goal_mine( goal ) )
		{
			return ev;
		}
	}
}

// ================================================================================================
//  WATCHERS - one generic loop with a condition function (BW had one function per condition)
//  Dies with the decision it belongs to (goal / bad_path / new_goal).
// ================================================================================================

bots_watch( event, cond, a, b )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "goal" );
	self endon( "bad_path" );
	self endon( "new_goal" );

	for ( ;; )
	{
		wait 0.5;

		if ( self [[cond]]( a, b ) )
		{
			self notify( event );
			return;
		}
	}
}

// --- conditions: return 1 when the event should fire ---------------------------------------------

bots_cond_touching( trig, fallback )
{
	return self bots_touching( trig, fallback );
}

// BW watchOnGoal: within the goal's radius
bots_cond_within( goal, b )
{
	if ( !isdefined( goal ) || !isdefined( goal.origin ) || !isdefined( goal.radius ) )
	{
		return 1;
	}

	return ( distancesquared( self getorigin(), goal.origin ) <= goal.radius * goal.radius );
}

// DOM: the flag became ours -> stop walking to it
bots_cond_flag_ours( flag, team )
{
	if ( !isdefined( flag ) || !isdefined( flag.useobj ) )
	{
		return 1;
	}

	return ( flag maps\mp\gametypes\dom::getflagteam() == team );
}

// DOM: our flag is no longer being captured -> stop defending it
bots_cond_flag_calm( flag, team )
{
	if ( !isdefined( flag ) || !isdefined( flag.useobj ) )
	{
		return 1;
	}

	if ( flag maps\mp\gametypes\dom::getflagteam() != team )
	{
		return 1;
	}

	return ( !self bots_isflashing( flag.useobj, team ) );
}

bots_cond_flagcount_changed( count, team )
{
	if ( !isdefined( level.flags ) )
	{
		return 1;
	}

	return ( maps\mp\gametypes\dom::getteamflagcount( team ) != count );
}

bots_cond_bombplanted( a, b )
{
	return self bots_bombplanted();
}

bots_cond_not_bombplanted( a, b )
{
	return ( !self bots_bombplanted() );
}

// KOTH: this HQ is over (destroyed / captured and gone)
bots_cond_radio_gone( gameobj, b )
{
	return ( !self bots_hq_is( gameobj ) );
}

// KOTH: our HQ is no longer under attack, or it is gone
bots_cond_hq_calm( gameobj, team )
{
	if ( !self bots_hq_is( gameobj ) )
	{
		return 1;
	}

	if ( gameobj maps\mp\gametypes\_gameobjects::getownerteam() != team )
	{
		return 1;
	}

	return ( !self bots_isflashing( gameobj, team ) );
}

// SD: the bomb on the ground was picked up -> stop going for it
bots_cond_carrier_set( bomb, b )
{
	return ( !isdefined( bomb ) || isdefined( bomb.carrier ) );
}

// SD: nobody is planting / defusing here any more -> stop hunting them
bots_cond_site_free( site, b )
{
	return ( !self bots_site_busy( site, 0 ) && !self bots_site_busy( site, 1 ) );
}

// ================================================================================================
//  SMALL HELPERS (BW _bot_utility + field access guarded for Tekno's stock scripts)
// ================================================================================================

bots_obj_log( msg )
{
	if ( getdvarint( "bots_obj_debug" ) )
	{
		setarchive( "printconsole", "BOTS: obj " + self.name + " " + msg );
	}
}

bots_bombplanted()
{
	return ( isdefined( level.bombplanted ) && level.bombplanted );
}

bots_timeleft()
{
	return ( maps\mp\gametypes\_gamelogic::gettimeremaining() / 1000 );
}

bots_is_carrier()
{
	return ( isdefined( self.isbombcarrier ) && self.isbombcarrier );
}

bots_in_laststand()
{
	return ( isdefined( self.laststand ) && self.laststand );
}

// BW hasThreat(): bots_aim's target (bots.gsc)
bots_has_threat()
{
	return ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) );
}

bots_random_pick( arr )
{
	if ( !isdefined( arr ) || !arr.size )
	{
		return undefined;
	}

	return arr[ randomint( arr.size ) ];
}

// BW bot_array_nearest_curorigin
bots_nearest_of( arr )
{
	best = undefined;
	bestd = 2147483647;

	for ( i = 0; i < arr.size; i++ )
	{
		o = self bots_obj_origin_of( arr[ i ] );

		if ( !isdefined( o ) )
		{
			continue;
		}

		d = distancesquared( self.origin, o );

		if ( d < bestd )
		{
			bestd = d;
			best = arr[ i ];
		}
	}

	return best;
}

// where a use object / trigger / entity "is": curorigin, else its trigger's origin, else its origin
bots_obj_origin_of( obj )
{
	if ( !isdefined( obj ) )
	{
		return undefined;
	}

	if ( isdefined( obj.curorigin ) )
	{
		return obj.curorigin;
	}

	if ( isdefined( obj.trigger ) )
	{
		return obj.trigger.origin;
	}

	if ( isdefined( obj.origin ) )
	{
		return obj.origin;
	}

	return undefined;
}

bots_obj_origin( obj, off )
{
	o = self bots_obj_origin_of( obj );

	if ( !isdefined( o ) )
	{
		return undefined;
	}

	if ( !isdefined( off ) )
	{
		off = ( 0, 0, 0 );
	}

	return ( o[ 0 ] + off[ 0 ], o[ 1 ] + off[ 1 ], o[ 2 ] + off[ 2 ] );
}

// BW: ( curorigin + 50, +50, +5 ) for a bomb site
bots_site_origin( site )
{
	return self bots_obj_origin( site, ( 50, 50, 5 ) );
}

// Is the bot touching `obj`? obj is a use object (-> its .trigger entity), or a trigger entity itself
// (identified by .classname - istouching needs an entity, never a struct); fallback is the entity to
// test instead when obj is a use object without .trigger. Being within 80 units of its origin also
// counts, so a trigger istouching() does not report still caps / plants.
bots_touching( obj, fallback )
{
	ent = undefined;

	if ( isdefined( obj ) && isdefined( obj.trigger ) )
	{
		ent = obj.trigger;
	}
	else if ( isdefined( fallback ) )
	{
		ent = fallback;
	}
	else if ( isdefined( obj ) && isdefined( obj.classname ) )
	{
		ent = obj;
	}

	if ( isdefined( ent ) && self istouching( ent ) )
	{
		return 1;
	}

	o = undefined;

	if ( isdefined( ent ) )
	{
		o = self bots_obj_origin_of( ent );
	}
	else if ( isdefined( obj ) )
	{
		o = self bots_obj_origin_of( obj );
	}

	if ( isdefined( o ) && distancesquared( self.origin, o ) <= 80 * 80 )
	{
		return 1;
	}

	return 0;
}

// Is an enemy standing on the object? Stock keeps the touching players per team in useobj.touchlist
// (dom: giveflagcapturexp( self.touchlist[team] )). The fallback when curprogress is not there.
bots_obj_contested( useobj, myTeam )
{
	if ( !isdefined( useobj ) || !isdefined( useobj.touchlist ) )
	{
		return 0;
	}

	other = getotherteam( myTeam );

	if ( !isdefined( useobj.touchlist[ other ] ) )
	{
		return 0;
	}

	return ( useobj.touchlist[ other ].size > 0 );
}

// BW: useobj.objpoints[ team ].isflashing (stock _objpoints::startflashing). undefined = not flashing.
bots_isflashing( useobj, team )
{
	if ( !isdefined( useobj ) || !isdefined( useobj.objpoints ) || !isdefined( useobj.objpoints[ team ] ) )
	{
		return 0;
	}

	if ( !isdefined( useobj.objpoints[ team ].isflashing ) )
	{
		return 0;
	}

	return ( useobj.objpoints[ team ].isflashing && 1 );
}

// BW: flag.useobj.curprogress - undefined on this engine means "cannot tell": never break a cap on it
bots_obj_progress( obj )
{
	if ( !isdefined( obj ) || !isdefined( obj.curprogress ) )
	{
		return undefined;
	}

	return obj.curprogress;
}

bots_obj_label( obj )
{
	if ( !isdefined( obj ) || !isdefined( obj.label ) )
	{
		return "?";
	}

	return obj.label;
}

// BW bw_isInUse on a site. kind 0 = planting, 1 = defusing. Stock sd.gsc sets isplanting / isdefusing
// on the PLAYER (onbeginuse / onenduse), so the players touching the site are the reliable signal.
bots_site_busy( site, kind )
{
	if ( isdefined( site ) && isdefined( site.inuse ) && site.inuse )
	{
		return 1;
	}

	if ( !isdefined( level.players ) )
	{
		return 0;
	}

	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];

		if ( !isdefined( p ) || p == self || !isreallyalive( p ) )
		{
			continue;
		}

		if ( kind )
		{
			if ( !isdefined( p.isdefusing ) || !p.isdefusing )
			{
				continue;
			}
		}
		else
		{
			if ( !isdefined( p.isplanting ) || !p.isplanting )
			{
				continue;
			}
		}

		if ( !isdefined( site ) || !isdefined( site.trigger ) || p istouching( site.trigger ) )
		{
			return 1;
		}
	}

	return 0;
}

// BW bot_inc_bots: how many bots are committed to this object (so only one or two go)
bots_inc_bots( obj )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	if ( !isdefined( obj ) )
	{
		return;
	}

	if ( !isdefined( obj.bots ) )
	{
		obj.bots = 0;
	}

	obj.bots++;

	self bots_wait_any_return( "goal", "bad_path", "new_goal" );

	if ( isdefined( obj ) )
	{
		obj.bots--;
	}
}

// BW BotPressUse: hold +use for the plant / defuse time. wantPlanted: 0 = planting (stop when the
// bomb is in), 1 = defusing (stop when it is out). Movement stays 0: forward > 40 is a sprint here.
bots_hold_use( trig, wantPlanted, hold )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "new_goal" );   // pre-empted: bots_set_goal already released the button

	slot = self getentitynumber();
	end = gettime() + int( hold * 1000 );
	setarchive( "botmovement", slot, 0, 0 );
	setarchive( "botaction", slot, "+use" );

	while ( gettime() < end && self bots_bombplanted() == wantPlanted && self bots_touching( trig, undefined ) )
	{
		wait 0.25;
		setarchive( "botmovement", slot, 0, 0 );
	}

	setarchive( "botaction", slot, "-use" );
	setarchive( "botmovement", slot, 0, 0 );
}

// Stock stores usetime in SECONDS (planttime / defusetime, 0..20); BW assumed ms. Accept either.
bots_hold_time( site )
{
	t = 5;

	if ( isdefined( site ) && isdefined( site.usetime ) )
	{
		t = site.usetime;
	}

	if ( t > 20 )
	{
		t = t / 1000;
	}

	return ( t + BOTS_OBJ_USE_EXTRA );
}

// BW bot_wait_stop_move: let the bot come to rest before holding use (capped at 2 s)
bots_wait_stop_move()
{
	self endon( "death" );
	self endon( "disconnect" );

	end = gettime() + 2000;

	while ( gettime() < end && lengthsquared( self getvelocity() ) > 1 )
	{
		wait 0.25;
	}
}

// ================================================================================================
//  DOMINATION - BW bot_dom_cap_think / bot_dom_def_think / bot_dom_spawn_kill_think
//  Stock dom.gsc: level.flags[i] (trigger entity) with .useobj; getteamflagcount( team );
//  flag getflagteam() == useobj getownerteam(); capture progress = useobj.curprogress;
//  "being captured" = useobj.objpoints[ team ].isflashing.
// ================================================================================================

bots_dom_cap()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( level.gametype != "dom" )
	{
		return;
	}

	for ( ;; )
	{
		wait randomintrange( 3, 12 );

		if ( self.bots_lock_goal || !isdefined( self.team ) )
		{
			continue;
		}

		if ( !isdefined( level.flags ) || !level.flags.size )
		{
			continue;
		}

		self bots_dom_cap_loop();
	}
}

bots_dom_cap_loop()
{
	myTeam = self.team;
	otherTeam = getotherteam( myTeam );
	myFlagCount = maps\mp\gametypes\dom::getteamflagcount( myTeam );

	if ( myFlagCount == level.flags.size )
	{
		return;
	}

	otherFlagCount = maps\mp\gametypes\dom::getteamflagcount( otherTeam );

	// BW: the better we are doing, the less we bother
	if ( isdefined( game["teamScores"] ) && game["teamScores"][ myTeam ] >= game["teamScores"][ otherTeam ] )
	{
		if ( myFlagCount < otherFlagCount )
		{
			if ( randomint( 100 ) < 15 )
			{
				return;
			}
		}
		else if ( myFlagCount == otherFlagCount )
		{
			if ( randomint( 100 ) < 35 )
			{
				return;
			}
		}
		else if ( randomint( 100 ) < 95 )
		{
			return;
		}
	}

	flag = undefined;
	flags = [];

	for ( i = 0; i < level.flags.size; i++ )
	{
		if ( !isdefined( level.flags[ i ] ) || level.flags[ i ] maps\mp\gametypes\dom::getflagteam() == myTeam )
		{
			continue;
		}

		flags[ flags.size ] = level.flags[ i ];
	}

	if ( !flags.size )
	{
		return;
	}

	if ( randomint( 100 ) > 30 )
	{
		for ( i = 0; i < flags.size; i++ )
		{
			if ( !isdefined( flag ) || distancesquared( self.origin, flags[ i ].origin ) < distancesquared( self.origin, flag.origin ) )
			{
				flag = flags[ i ];
			}
		}
	}
	else
	{
		flag = self bots_random_pick( flags );
	}

	if ( !isdefined( flag ) )
	{
		return;
	}

	self bots_obj_log( "dom go cap " + self bots_obj_label( flag.useobj ) );

	self.bots_lock_goal = true;
	goal = self bots_set_goal( flag.origin, 64 );

	self thread bots_watch( "bad_path", ::bots_cond_flag_ours, flag, myTeam );
	self thread bots_watch( "goal", ::bots_cond_touching, flag.useobj, flag );

	ev = self bots_wait_goal();

	if ( ev != "new_goal" )
	{
		self bots_clear_goal();
	}

	if ( ev != "goal" )
	{
		self.bots_lock_goal = false;
		return;
	}

	// BW: stand on the flag until it is ours. A goal at our own feet keeps the patrol standing by.
	self bots_obj_log( "dom capping " + self bots_obj_label( flag.useobj ) );
	self bots_set_goal( self.origin, 64 );

	while ( isdefined( flag ) && flag maps\mp\gametypes\dom::getflagteam() != myTeam && self bots_touching( flag.useobj, flag ) )
	{
		cur = self bots_obj_progress( flag.useobj );
		wait 0.5;
		now = self bots_obj_progress( flag.useobj );

		// BW: no progress made -> an enemy is on the flag too, kill him. (curprogress undefined on this
		// engine: fall back to stock's per-team touchlist so a contested flag is never stood on for ever)
		if ( ( isdefined( cur ) && isdefined( now ) && now == cur ) || ( !isdefined( now ) && self bots_obj_contested( flag.useobj, myTeam ) ) )
		{
			break;
		}
	}

	self bots_clear_goal();
	self.bots_lock_goal = false;
}

bots_dom_def()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( level.gametype != "dom" )
	{
		return;
	}

	for ( ;; )
	{
		wait randomintrange( 1, 3 );

		if ( randomint( 100 ) < 35 )
		{
			continue;
		}

		if ( self bots_has_goal() || self.bots_lock_goal || !isdefined( self.team ) )
		{
			continue;
		}

		if ( !isdefined( level.flags ) || !level.flags.size )
		{
			continue;
		}

		self bots_dom_def_loop();
	}
}

bots_dom_def_loop()
{
	myTeam = self.team;
	flag = undefined;

	for ( i = 0; i < level.flags.size; i++ )
	{
		f = level.flags[ i ];

		if ( !isdefined( f ) || !isdefined( f.useobj ) || f maps\mp\gametypes\dom::getflagteam() != myTeam )
		{
			continue;
		}

		if ( !self bots_isflashing( f.useobj, myTeam ) )
		{
			continue;
		}

		if ( !isdefined( flag ) || distancesquared( self.origin, f.origin ) < distancesquared( self.origin, flag.origin ) )
		{
			flag = f;
		}
	}

	if ( !isdefined( flag ) )
	{
		return;
	}

	self bots_obj_log( "dom go defend " + self bots_obj_label( flag.useobj ) );

	goal = self bots_set_goal( flag.origin, 128 );

	self thread bots_watch( "bad_path", ::bots_cond_flag_calm, flag, myTeam );
	self thread bots_watch( "goal", ::bots_cond_touching, flag.useobj, flag );

	ev = self bots_wait_goal();

	if ( ev != "new_goal" )
	{
		self bots_clear_goal();
	}
}

bots_dom_spawnkill()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( level.gametype != "dom" )
	{
		return;
	}

	for ( ;; )
	{
		wait randomintrange( 10, 20 );

		if ( randomint( 100 ) < 20 )
		{
			continue;
		}

		if ( self bots_has_goal() || self.bots_lock_goal || !isdefined( self.team ) )
		{
			continue;
		}

		if ( !isdefined( level.flags ) || !level.flags.size )
		{
			continue;
		}

		self bots_dom_spawnkill_loop();
	}
}

// BW: we hold every flag but one, and more than them -> hang around their last flag's spawn
bots_dom_spawnkill_loop()
{
	myTeam = self.team;
	otherTeam = getotherteam( myTeam );
	myFlagCount = maps\mp\gametypes\dom::getteamflagcount( myTeam );

	if ( myFlagCount == level.flags.size )
	{
		return;
	}

	otherFlagCount = maps\mp\gametypes\dom::getteamflagcount( otherTeam );

	if ( myFlagCount <= otherFlagCount || otherFlagCount != 1 )
	{
		return;
	}

	flag = undefined;

	for ( i = 0; i < level.flags.size; i++ )
	{
		if ( !isdefined( level.flags[ i ] ) || level.flags[ i ] maps\mp\gametypes\dom::getflagteam() == myTeam )
		{
			continue;
		}

		flag = level.flags[ i ];
	}

	if ( !isdefined( flag ) )
	{
		return;
	}

	if ( distancesquared( self.origin, flag.origin ) < BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
	{
		return;
	}

	self bots_obj_log( "dom go spawnkill " + self bots_obj_label( flag.useobj ) );

	goal = self bots_set_goal( flag.origin, 1024 );

	self thread bots_watch( "bad_path", ::bots_cond_flagcount_changed, myFlagCount, myTeam );

	ev = self bots_wait_goal();

	if ( ev != "new_goal" )
	{
		self bots_clear_goal();
	}
}

// ================================================================================================
//  HEADQUARTERS (koth) - BW bot_hq_loop.  Stock koth.gsc: level.radios[] (hardpoint entities,
//  .trig / .gameobject when live), level.radioobject = the live HQ's use object
//  (gameobject.trigger = the radiotrigger, ownerteam via _gameobjects::getownerteam, onuse assigned
//  when it goes online, allowuse("none") when it is over).
// ================================================================================================

bots_hq()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( level.gametype != "koth" )
	{
		return;
	}

	for ( ;; )
	{
		wait randomintrange( 3, 5 );

		if ( self.bots_lock_goal || !isdefined( self.team ) )
		{
			continue;
		}

		if ( !isdefined( level.radioobject ) )
		{
			continue;   // no HQ right now
		}

		self bots_hq_loop();
	}
}

bots_hq_is( gameobj )
{
	return ( isdefined( level.radioobject ) && level.radioobject == gameobj );
}

// revealed but not online yet (koth_spawntime)?  Stock: allowuse("any") + onuse when it goes live.
bots_hq_active( gameobj )
{
	if ( !isdefined( gameobj.onuse ) )
	{
		return 0;
	}

	if ( isdefined( gameobj.interactteam ) && gameobj.interactteam == "none" )
	{
		return 0;
	}

	return 1;
}

bots_hq_loop()
{
	myTeam = self.team;
	gameobj = level.radioobject;
	origin = self bots_obj_origin( gameobj, ( 0, 0, 5 ) );

	if ( !isdefined( origin ) )
	{
		return;
	}

	if ( gameobj maps\mp\gametypes\_gameobjects::getownerteam() != myTeam )   // neutral or enemy
	{
		if ( !self bots_hq_active( gameobj ) )   // wait for it to become active: go stand near it
		{
			if ( self bots_has_goal() )
			{
				return;
			}

			if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
			{
				return;
			}

			self bots_obj_log( "hq go wait" );
			goal = self bots_set_goal( origin, 256 );

			ev = self bots_wait_goal();

			if ( ev != "new_goal" )
			{
				self bots_clear_goal();
			}

			return;
		}

		// capture it
		self bots_obj_log( "hq go cap" );

		self.bots_lock_goal = true;
		goal = self bots_set_goal( origin, 64 );

		self thread bots_watch( "bad_path", ::bots_cond_radio_gone, gameobj, undefined );
		self thread bots_watch( "goal", ::bots_cond_touching, gameobj.trigger, undefined );

		ev = self bots_wait_goal();

		if ( ev != "new_goal" )
		{
			self bots_clear_goal();
		}

		if ( ev != "goal" )
		{
			self.bots_lock_goal = false;
			return;
		}

		if ( !self bots_touching( gameobj.trigger, undefined ) || !self bots_hq_is( gameobj ) )
		{
			self.bots_lock_goal = false;
			return;
		}

		self bots_obj_log( "hq capping" );
		self bots_set_goal( self.origin, 64 );

		while ( self bots_touching( gameobj.trigger, undefined ) && gameobj maps\mp\gametypes\_gameobjects::getownerteam() != myTeam && self bots_hq_is( gameobj ) )
		{
			cur = self bots_obj_progress( gameobj );
			wait 0.5;
			now = self bots_obj_progress( gameobj );

			if ( ( isdefined( cur ) && isdefined( now ) && now == cur ) || ( !isdefined( now ) && self bots_obj_contested( gameobj, myTeam ) ) )
			{
				break;   // no progress made, enemy must be capturing
			}
		}

		self bots_clear_goal();
		self.bots_lock_goal = false;
	}
	else   // we own it
	{
		if ( self bots_isflashing( gameobj, myTeam ) )   // under attack
		{
			self bots_obj_log( "hq go defend" );

			self.bots_lock_goal = true;
			goal = self bots_set_goal( origin, 64 );

			self thread bots_watch( "bad_path", ::bots_cond_hq_calm, gameobj, myTeam );

			ev = self bots_wait_goal();

			if ( ev != "new_goal" )
			{
				self bots_clear_goal();
			}

			self.bots_lock_goal = false;
			return;
		}

		// else hang around it
		if ( self bots_has_goal() )
		{
			return;
		}

		if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
		{
			return;
		}

		self bots_obj_log( "hq go guard" );
		goal = self bots_set_goal( origin, 256 );

		ev = self bots_wait_goal();

		if ( ev != "new_goal" )
		{
			self bots_clear_goal();
		}
	}
}

// ================================================================================================
//  SEARCH & DESTROY - BW bot_sd_attackers / bot_sd_defenders.  Stock sd.gsc: game["attackers"],
//  level.bombplanted, level.multibomb, level.sdbomb (carry object: .carrier / .curorigin /
//  .visuals[0]), level.bombzones[] (use objects: .trigger / .label / .usetime / .curorigin /
//  .bombdefusetrig / .visibleteam), level.sdbombmodel (after the plant), player.isbombcarrier /
//  .isplanting / .isdefusing.
// ================================================================================================

bots_sd_attackers()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( level.gametype != "sd" )
	{
		return;
	}

	if ( !isdefined( game["attackers"] ) || self.team != game["attackers"] )
	{
		return;
	}

	data = spawnstruct();
	data.rand = randomint( 100 );
	data.first = 1;

	for ( ;; )
	{
		self bots_sd_attackers_loop( data );
		wait 0.5;   // BW re-enters its loop at once when it returns early; keep decisions apart
	}
}

bots_sd_attackers_loop( data )
{
	if ( data.first )
	{
		data.first = 0;   // BW: act at once at round start
	}
	else
	{
		wait randomintrange( 3, 5 );
	}

	if ( self.bots_lock_goal || !isdefined( self.team ) )
	{
		return;
	}

	myTeam = self.team;
	otherTeam = getotherteam( myTeam );

	// bomb planted: guard it (kill the defuser), or hang around it
	if ( self bots_bombplanted() )
	{
		site = self bots_sd_defuse_site();

		if ( !isdefined( site ) )
		{
			return;
		}

		origin = self bots_sd_bomb_origin( site );

		if ( !isdefined( origin ) )
		{
			return;
		}

		if ( self bots_site_busy( site, 1 ) )   // somebody is defusing
		{
			self bots_obj_log( "sd go kill defuser " + self bots_obj_label( site ) );

			self.bots_lock_goal = true;
			goal = self bots_set_goal( origin, 64 );

			self thread bots_watch( "bad_path", ::bots_cond_site_free, site, undefined );

			ev = self bots_wait_goal();

			if ( ev != "new_goal" )
			{
				self bots_clear_goal();
			}

			self.bots_lock_goal = false;
			return;
		}

		if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
		{
			return;
		}

		self bots_obj_log( "sd go guard bomb " + self bots_obj_label( site ) );

		self.bots_lock_goal = true;
		goal = self bots_set_goal( origin, 256 );

		ev = self bots_wait_goal();

		if ( ev != "new_goal" )
		{
			self bots_clear_goal();
		}

		self.bots_lock_goal = false;
		return;
	}

	timeleft = self bots_timeleft();
	timepassed = gettimepassed() / 1000;

	// no bomb on us (and not multibomb): escort the carrier, or go get it
	if ( !self bots_is_carrier() && ( !isdefined( level.multibomb ) || !level.multibomb ) )
	{
		if ( !isdefined( level.sdbomb ) )
		{
			return;
		}

		bomb = level.sdbomb;

		if ( isdefined( bomb.carrier ) && isreallyalive( bomb.carrier ) )
		{
			if ( self bots_has_goal() )
			{
				return;
			}

			carrier = bomb.carrier;

			if ( distancesquared( carrier.origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
			{
				return;
			}

			self bots_obj_log( "sd go escort carrier" );

			goal = self bots_set_goal( carrier.origin, 256 );
			self thread bots_sd_escort( bomb, carrier, goal );

			ev = self bots_wait_goal_mine( goal );

			if ( ev != "new_goal" && self bots_goal_mine( goal ) )
			{
				self bots_clear_goal();
			}

			return;
		}

		if ( !isdefined( bomb.bots ) )
		{
			bomb.bots = 0;
		}

		origin = self bots_carry_origin( bomb );

		if ( !isdefined( origin ) )
		{
			return;
		}

		if ( bomb.bots > 1 )   // someone else is going for it: hang around
		{
			if ( self bots_has_goal() )
			{
				return;
			}

			if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
			{
				return;
			}

			goal = self bots_set_goal( origin, 256 );

			self thread bots_watch( "goal", ::bots_cond_carrier_set, bomb, undefined );

			ev = self bots_wait_goal();

			if ( ev != "new_goal" )
			{
				self bots_clear_goal();
			}

			return;
		}

		// go get the bomb
		self bots_obj_log( "sd go get bomb" );

		self.bots_lock_goal = true;
		goal = self bots_set_goal( origin, 64 );

		self thread bots_inc_bots( bomb );
		self thread bots_watch( "goal", ::bots_cond_carrier_set, bomb, undefined );

		ev = self bots_wait_goal();

		if ( ev != "new_goal" )
		{
			self bots_clear_goal();
		}

		self.bots_lock_goal = false;
		return;
	}

	// we carry it (or multibomb): BW does not rush the plant while there is lots of time
	if ( timepassed < 120 && timeleft >= 90 && randomint( 100 ) < 98 )
	{
		return;
	}

	if ( !isdefined( level.bombzones ) || !level.bombzones.size )
	{
		return;
	}

	sites = [];

	for ( i = 0; i < level.bombzones.size; i++ )
	{
		if ( isdefined( level.bombzones[ i ] ) )
		{
			sites[ sites.size ] = level.bombzones[ i ];
		}
	}

	if ( !sites.size )
	{
		return;
	}

	if ( data.rand > 50 )
	{
		plant = self bots_nearest_of( sites );
	}
	else
	{
		plant = self bots_random_pick( sites );
	}

	if ( !isdefined( plant ) )
	{
		return;
	}

	origin = self bots_site_origin( plant );

	if ( !isdefined( origin ) )
	{
		return;
	}

	self bots_obj_log( "sd go plant " + self bots_obj_label( plant ) );

	self.bots_lock_goal = true;
	goal = self bots_set_goal( origin, 32 );   // BW: radius 1 - the touching watcher ends the walk

	self thread bots_watch( "bad_path", ::bots_cond_bombplanted, undefined, undefined );
	self thread bots_watch( "goal", ::bots_cond_touching, plant.trigger, undefined );

	ev = self bots_wait_goal();

	if ( ev != "new_goal" )
	{
		self bots_clear_goal();
	}

	if ( ev != "goal" || self bots_bombplanted() || ( isdefined( plant.visibleteam ) && plant.visibleteam == "none" ) || !self bots_touching( plant.trigger, undefined ) || self bots_site_busy( plant, 0 ) || self bots_in_laststand() || self bots_has_threat() )
	{
		self.bots_lock_goal = false;
		return;
	}

	self bots_obj_log( "sd planting " + self bots_obj_label( plant ) );

	// BW: SetScriptGoal( self.origin, 64 ) - a goal at our own feet keeps the patrol standing by while we hold use
	self bots_set_goal( self.origin, 64 );
	self bots_wait_stop_move();
	self bots_hold_use( plant.trigger, 0, self bots_hold_time( plant ) );

	self bots_clear_goal();
	self.bots_lock_goal = false;
}

// BW bot_escort_obj: keep the goal on the carrier while he lives and carries; "goal" when that ends.
bots_sd_escort( bomb, carrier, goal )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "goal" );
	self endon( "bad_path" );

	for ( ;; )
	{
		wait 2;

		if ( !self bots_goal_mine( goal ) )
		{
			return;   // someone else owns the goal now
		}

		if ( !isdefined( bomb ) || !isdefined( bomb.carrier ) || !isreallyalive( carrier ) )
		{
			break;
		}

		if ( distancesquared( carrier.origin, self.bots_goal.origin ) > BOTS_OBJ_ESCORT_RETARGET * BOTS_OBJ_ESCORT_RETARGET )
		{
			self bots_set_goal( carrier.origin, 256, goal.id );   // our own re-target: same id, the waiter keeps waiting
		}
	}

	self notify( "goal" );
}

bots_sd_defenders()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( level.gametype != "sd" )
	{
		return;
	}

	if ( !isdefined( game["attackers"] ) || self.team == game["attackers"] )
	{
		return;
	}

	data = spawnstruct();
	data.rand = randomint( 100 );

	for ( ;; )
	{
		self bots_sd_defenders_loop( data );
		wait 0.5;
	}
}

bots_sd_defenders_loop( data )
{
	if ( !isdefined( self.team ) )
	{
		return;
	}

	myTeam = self.team;

	// bomb not planted: protect a site (BW: only once time is running short - hold first)
	if ( !self bots_bombplanted() )
	{
		timeleft = self bots_timeleft();

		if ( timeleft >= 90 )
		{
			return;
		}

		// the bomb lies on the ground: camp it
		if ( ( !isdefined( level.multibomb ) || !level.multibomb ) && isdefined( level.sdbomb ) )
		{
			bomb = level.sdbomb;

			if ( !isdefined( bomb.carrier ) )
			{
				origin = self bots_carry_origin( bomb );

				if ( self bots_has_goal() || !isdefined( origin ) )
				{
					return;
				}

				if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
				{
					return;
				}

				self bots_obj_log( "sd go camp bomb" );

				goal = self bots_set_goal( origin, 256 );

				self thread bots_watch( "goal", ::bots_cond_carrier_set, bomb, undefined );

				ev = self bots_wait_goal();

				if ( ev != "new_goal" )
				{
					self bots_clear_goal();
				}

				return;
			}
		}

		// pick a site to protect
		if ( !isdefined( level.bombzones ) || !level.bombzones.size )
		{
			return;
		}

		sites = [];

		for ( i = 0; i < level.bombzones.size; i++ )
		{
			if ( isdefined( level.bombzones[ i ] ) )
			{
				sites[ sites.size ] = level.bombzones[ i ];
			}
		}

		if ( !sites.size )
		{
			return;
		}

		if ( data.rand > 50 )
		{
			site = self bots_nearest_of( sites );
		}
		else
		{
			site = self bots_random_pick( sites );
		}

		if ( !isdefined( site ) )
		{
			return;
		}

		origin = self bots_site_origin( site );

		if ( !isdefined( origin ) )
		{
			return;
		}

		if ( self bots_site_busy( site, 0 ) )   // somebody is planting
		{
			self bots_obj_log( "sd go kill planter " + self bots_obj_label( site ) );

			self.bots_lock_goal = true;
			goal = self bots_set_goal( origin, 64 );

			self thread bots_watch( "bad_path", ::bots_cond_site_free, site, undefined );

			ev = self bots_wait_goal();

			if ( ev != "new_goal" )
			{
				self bots_clear_goal();
			}

			self.bots_lock_goal = false;
			return;
		}

		// else hang around the site
		if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
		{
			return;
		}

		self bots_obj_log( "sd go guard site " + self bots_obj_label( site ) );

		self.bots_lock_goal = true;
		goal = self bots_set_goal( origin, 256 );

		ev = self bots_wait_goal();

		if ( ev != "new_goal" )
		{
			self bots_clear_goal();
		}

		self.bots_lock_goal = false;
		return;
	}

	// bomb is planted: defuse
	defuse = self bots_sd_defuse_site();

	if ( !isdefined( defuse ) || !isdefined( defuse.bombdefusetrig ) )
	{
		return;
	}

	if ( !isdefined( defuse.bots ) )
	{
		defuse.bots = 0;
	}

	origin = self bots_sd_bomb_origin( defuse );

	if ( !isdefined( origin ) )
	{
		return;
	}

	// someone else is going to defuse, lets just hang around
	if ( defuse.bots > 1 )
	{
		if ( self bots_has_goal() )
		{
			return;
		}

		if ( distancesquared( origin, self.origin ) <= BOTS_OBJ_NEAR * BOTS_OBJ_NEAR )
		{
			return;
		}

		goal = self bots_set_goal( origin, 256 );

		self thread bots_watch( "bad_path", ::bots_cond_not_bombplanted, undefined, undefined );

		ev = self bots_wait_goal();

		if ( ev != "new_goal" )
		{
			self bots_clear_goal();
		}

		return;
	}

	// lets defuse
	self bots_obj_log( "sd go defuse" );

	self.bots_lock_goal = true;
	goal = self bots_set_goal( origin, 32 );   // BW: radius 1 - the touching watcher ends the walk

	self thread bots_inc_bots( defuse );
	self thread bots_watch( "bad_path", ::bots_cond_not_bombplanted, undefined, undefined );
	self thread bots_watch( "goal", ::bots_cond_touching, defuse.bombdefusetrig, undefined );

	ev = self bots_wait_goal();

	if ( ev != "new_goal" )
	{
		self bots_clear_goal();
	}

	if ( ev != "goal" || !self bots_bombplanted() || self bots_site_busy( defuse, 1 ) || !self bots_touching( defuse.bombdefusetrig, undefined ) || self bots_in_laststand() || self bots_has_threat() )
	{
		self.bots_lock_goal = false;
		return;
	}

	self bots_obj_log( "sd defusing" );

	// BW: SetScriptGoal( self.origin, 64 ) - keep the patrol standing by while we hold use
	self bots_set_goal( self.origin, 64 );
	self bots_wait_stop_move();
	// the defuse time is level.defusetime (stock sd.gsc); the planted site's own usetime is the PLANT time
	hold = 5;

	if ( isdefined( level.defusetime ) )
	{
		hold = level.defusetime;
	}

	if ( hold > 20 )
	{
		hold = hold / 1000;
	}

	self bots_hold_use( defuse.bombdefusetrig, 1, hold + BOTS_OBJ_USE_EXTRA );

	self bots_clear_goal();
	self.bots_lock_goal = false;
}

// Tekno stock sd.gsc never sets level.defuseobject. The planted site is the one whose defuse trigger
// was moved up to the bomb; every other site's sits 10000 units below the map (stock bombs()).
bots_sd_defuse_site()
{
	if ( isdefined( level.defuseobject ) )
	{
		return level.defuseobject;   // BW's handle, in case a script ever sets it
	}

	if ( !isdefined( level.bombzones ) )
	{
		return undefined;
	}

	for ( i = 0; i < level.bombzones.size; i++ )
	{
		site = level.bombzones[ i ];

		if ( !isdefined( site ) || !isdefined( site.bombdefusetrig ) || !isdefined( site.bombdefusetrig.origin ) )
		{
			continue;
		}

		if ( site.bombdefusetrig.origin[ 2 ] > -9000 )
		{
			return site;
		}
	}

	return undefined;
}

// where the planted bomb is: the model stock spawns / moves at the plant
bots_sd_bomb_origin( site )
{
	if ( isdefined( level.sdbombmodel ) && isdefined( level.sdbombmodel.origin ) )
	{
		return ( level.sdbombmodel.origin[ 0 ], level.sdbombmodel.origin[ 1 ], level.sdbombmodel.origin[ 2 ] + 5 );
	}

	return self bots_obj_origin( site.bombdefusetrig, ( 0, 0, 5 ) );
}

// where a carry object is: on its carrier, else where it was dropped
bots_carry_origin( bomb )
{
	if ( isdefined( bomb.carrier ) )
	{
		return bomb.carrier.origin;
	}

	if ( isdefined( bomb.curorigin ) )
	{
		return ( bomb.curorigin[ 0 ], bomb.curorigin[ 1 ], bomb.curorigin[ 2 ] + 5 );
	}

	if ( isdefined( bomb.visuals ) && isdefined( bomb.visuals[ 0 ] ) && isdefined( bomb.visuals[ 0 ].origin ) )
	{
		return ( bomb.visuals[ 0 ].origin[ 0 ], bomb.visuals[ 0 ].origin[ 1 ], bomb.visuals[ 0 ].origin[ 2 ] + 5 );
	}

	return undefined;
}

// ================================================================================================
//  CAMP + FOLLOW - BW bot_think_camp / bot_think_follow (team play; the only "objective" in war)
// ================================================================================================

// BW getWaypointsOfType( "camp" ): crouch nodes with exactly one child (a dead end you crouch into)
bots_campspots()
{
	list = [];

	if ( !isdefined( level.waypoints ) )
	{
		return list;
	}

	for ( i = 0; i < level.waypoints.size; i++ )
	{
		wp = level.waypoints[ i ];

		if ( !isdefined( wp ) || !isdefined( wp.type ) || wp.type != "crouch" )
		{
			continue;
		}

		if ( !isdefined( wp.children ) || wp.children.size != 1 )
		{
			continue;
		}

		list[ list.size ] = i;
	}

	return list;
}

bots_camp()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	if ( !isdefined( level.bots_campspots ) || !level.bots_campspots.size )
	{
		return;
	}

	for ( ;; )
	{
		wait randomintrange( 4, 7 );

		if ( self bots_has_goal() || self.bots_lock_goal || !isdefined( self.team ) )
		{
			continue;
		}

		if ( randomint( 100 ) > BOTS_OBJ_CAMP_PCT )
		{
			continue;
		}

		self bots_camp_loop();
	}
}

bots_camp_loop()
{
	near = [];
	dist2 = BOTS_OBJ_NEAR * BOTS_OBJ_NEAR;

	for ( i = 0; i < level.bots_campspots.size; i++ )
	{
		idx = level.bots_campspots[ i ];

		if ( !isdefined( level.waypoints[ idx ] ) || distancesquared( level.waypoints[ idx ].origin, self.origin ) > dist2 )
		{
			continue;
		}

		near[ near.size ] = idx;
	}

	spot = self bots_random_pick( near );

	if ( !isdefined( spot ) )
	{
		return;
	}

	wp = level.waypoints[ spot ];
	time = randomintrange( 30, 90 );

	self bots_obj_log( "camp go node " + spot );

	goal = self bots_set_goal( wp.origin, 24 );

	ev = self bots_wait_goal();

	if ( ev != "new_goal" )
	{
		self bots_clear_goal();
	}

	if ( ev != "goal" )
	{
		return;
	}

	// hold it: a goal at our own feet keeps the patrol standing by (BW CampAtSpot: SetScriptGoal here, 64)
	goal = self bots_set_goal( self.origin, 64 );
	goal.kind = "camp";   // bots_camp_kill_after clears it on its way out (the endon below skips the clear at the end)
	self thread bots_camp_kill_after( time );
	self bots_camp_hold( wp );

	self bots_clear_goal();
}

// stand still, look where the spot looks while no enemy is in view (BW: SetScriptAimPos on the
// spot's forward; here setplayerangles, only when bots_aim has nothing to aim at)
bots_camp_hold( wp )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "kill_camp" );

	for ( ;; )
	{
		wait 0.5;

		if ( self bots_has_threat() || !isdefined( wp.angles ) )
		{
			continue;
		}

		self setplayerangles( ( wp.angles[ 0 ], wp.angles[ 1 ], 0 ) );
	}
}

// BW killCampAfterTime: stop camping when the time is up, or when the match is nearly over
bots_camp_kill_after( time )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "kill_camp" );

	timeleft = self bots_timeleft();

	while ( time > 0 && timeleft >= 60 )
	{
		wait 1;
		timeleft = self bots_timeleft();
		time--;
	}

	wait 0.05;
	// the hold dies on "kill_camp" (endon), so its own clear never runs: do it here, if it is still ours
	if ( isdefined( self.bots_goal ) && isdefined( self.bots_goal.kind ) && self.bots_goal.kind == "camp" )
	{
		self bots_clear_goal();
	}

	self notify( "kill_camp" );
}

bots_follow()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	for ( ;; )
	{
		wait randomintrange( 3, 5 );

		if ( self bots_has_goal() || self.bots_lock_goal || !isdefined( self.team ) )
		{
			continue;
		}

		if ( randomint( 100 ) > BOTS_OBJ_FOLLOW_PCT )
		{
			continue;
		}

		if ( !isdefined( level.teambased ) || !level.teambased )
		{
			continue;
		}

		self bots_follow_loop();
	}
}

bots_follow_loop()
{
	follows = [];
	distSq = BOTS_OBJ_HELP_DIST * BOTS_OBJ_HELP_DIST;

	for ( i = level.players.size - 1; i >= 0; i-- )
	{
		player = level.players[ i ];

		if ( !isdefined( player ) || player == self || !isreallyalive( player ) )
		{
			continue;
		}

		if ( !isdefined( player.team ) || player.team != self.team )
		{
			continue;
		}

		if ( player.sessionstate != "playing" )
		{
			continue;
		}

		if ( distancesquared( player.origin, self.origin ) > distSq )
		{
			continue;
		}

		follows[ follows.size ] = player;
	}

	toFollow = self bots_random_pick( follows );

	if ( !isdefined( toFollow ) )
	{
		return;
	}

	time = randomintrange( 10, 20 );

	self bots_obj_log( "follow go " + toFollow.name );

	self thread bots_follow_kill_after( time );
	self bots_follow_player( toFollow );
}

// BW followPlayer: keep a goal on the teammate (he moves -> the next goal), until he dies, the time
// is up (kill_follow), or another thinker takes the goal (new_goal that is not ours).
bots_follow_player( who )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "kill_follow" );

	goal = undefined;

	for ( ;; )
	{
		if ( !self bots_follow_ok( who ) )
		{
			break;
		}

		goal = self bots_set_goal( who.origin, 48 );
		goal.kind = "follow";   // bots_follow_kill_after clears it on its way out (the endon above skips the clear below)

		ev = self bots_wait_goal();

		if ( ev == "new_goal" )
		{
			goal = undefined;   // an objective took the goal: it is theirs now
			break;
		}

		if ( ev == "bad_path" )
		{
			wait 1;   // gave up on that leg: try again (the kill_follow timer bounds this)
			continue;
		}

		// arrived: park next to him until he moves on, or someone else takes the goal. A plain poll -
		// no structs, no threads: IW5 never frees a spawnstruct, so a set_goal per second would leak
		while ( self bots_follow_ok( who ) && distancesquared( who.origin, goal.origin ) <= 96 * 96 && self bots_goal_mine( goal ) )
		{
			wait 0.5;
		}

		if ( !self bots_goal_mine( goal ) )
		{
			goal = undefined;   // an objective took the goal while we parked
			break;
		}
	}

	if ( isdefined( goal ) && self bots_goal_mine( goal ) )
	{
		self bots_clear_goal();
	}
}

bots_follow_ok( who )
{
	if ( !isdefined( who ) || !isreallyalive( who ) || !isdefined( who.team ) || who.team != self.team )
	{
		return 0;
	}

	return ( who.sessionstate == "playing" );
}

bots_follow_kill_after( time )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "kill_follow" );

	wait time;

	// the follower dies on "kill_follow" (endon), so its own clear never runs: do it here, if it is still ours
	if ( isdefined( self.bots_goal ) && isdefined( self.bots_goal.kind ) && self.bots_goal.kind == "follow" )
	{
		self bots_clear_goal();
	}

	self notify( "kill_follow" );
}
