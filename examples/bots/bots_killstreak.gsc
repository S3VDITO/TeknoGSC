// bots_killstreak.gsc - Bot Warfare's KILLSTREAKS for the TeknoMW3 port: earning (the class slots), using every
// kind of streak the stock engine has (plain calls, location calls, placement, airdrops, deployables, the
// predator missile, AC-130 / chopper / osprey gunner, mortar, tank, turret, remote UAV), the steering of the
// remote ones, and the care-package capture. One more file next to bots.gsc (join / spawn / walk), bots_nav.gsc
// (path), bots_aim.gsc (view + trigger), bots_weapon.gsc (reload / stance), bots_objective.gsc (goals),
// bots_grenade.gsc (grenades), bots_chat.gsc (chatter).
//
// Ported from ineedbots' Bot Warfare for IW5 - upstream github.com/ineedbots/iw5_bot_warfare @ 3d28b61 (2026-12-13),
// maps/mp/bots/_bot_script.gsc, _bot_internal.gsc, _bot_utility.gsc, _bot.gsc (Author: INeedGames / ineedbots).
// BW is permissive (credit only): keep this credit.
//
// THE ENGINE CONTRACT (read from the stock maps/mp/killstreaks/_killstreaks.gsc, decompiled, and the stock
// killstreak scripts of Plutonium's IW5 dump github.com/SkyN9ne/Plutonium-IW5-GSC @ 42f3db2 - not assumed):
//   * a streak is EARNED when the stock writes self.pers["killstreaks"][slot].available = 1 (slot 0 = a crate's
//     streak, 1..3 = the class slots) and gives its weapon (level.killstreakweapons table col 12) to the player;
//     it also notifies "received_earned_killstreak" on the player and "gave_killstreak" on level
//   * a streak is USED by SWITCHING to that weapon: the stock killstreakusewaiter() listens for the engine's
//     "weapon_change", calls killstreakusepressed() -> level.killstreakfuncs[streak]( lifeid ) and switches the
//     player back afterwards. That is exactly BW's changeToWeapon( ksWeap ) - there is no "use killstreak" key
//     on this engine, the key (actionslot 4) only selects the weapon
//   * streaks with a target (airstrikes, littlebird_flock, osprey_gunner) then do self waittill( "confirm_location",
//     location, directionYaw ) - BW notifies that on the bot, so does this file
//   * placement streaks (sentry / sam / ims / remote turret / remote uav / remote tank) wait in setcarryingsentry()
//     for the player notifies "place_<x>" / "cancel_<x>" (the client's +attack / actionslot 4 through
//     notifyonplayercommand) - BW notifies them on the bot, so does this file
//   * remote control: maps\mp\_utility::setusingremote( "<name>" ) sets self.usingremote (BW isusingremote()),
//     "remotemissile" / "ac130" / "helicopter_minigun" / "remote_mortar" / "remote_tank" / "mg_turret" / "remote_uav";
//     the stock links the player's VIEW to the thing steered (controlslinkto / playerlinkweaponviewtodelta) and
//     the thing follows the player's angles - so steering = self setplayerangles(), the same call the stock makes
//     itself (_ac130::attachplayer, _remotemortar::lookcenter) and the way dist/.../killstreaks/_adv_predator.gsc
//     reads its drone. There is no botremoteangles primitive in the dll (PORT_CONTRACT rule 2)
//
//   BW                                                                -> here
//   _bot.gsc bots_play_killstreak / bots_play_take_carepackages        -> the same two dvars (+ bots_play_remote, bots_ks_*: NOT BW)
//   setClasses(): chooseRandomKillstreaks( ksType ) + setplayerdata perks[5] = ksType, assaultStreaks 0..2
//                                                   -> bots_ks_setclasses / bots_ks_pick_streaks (ONE call from bots_join)
//   bot_killstreak_think / _loop: the 1-3 s poll of pers["killstreaks"][].available, the per-streak branches
//     (ride -> camp spot first, placement, predator, ac130 / mortar / osprey, deployable_vest, airdrops, the rest)
//                                                   -> bots_ks_think / bots_ks_think_loop / bots_ks_use_<kind>
//   getKillstreakTargetLocation()                   -> bots_ks_target_location
//   getWaypointForIndex / waypointsNear / nearAnyOfWaypoints( "camp" ) -> bots_ks_camps_within / bots_ks_near_camp
//   changeToWeapon( weap )                          -> bots_ks_change_weapon (hasweapon -> switchtoweapon -> wait weapon_change)
//   BotPressAttack / pressFire / fire_current_weapon -> bots_ks_press_fire / bots_ks_tap_fire / the pulse in bots_ks_gunner
//   BotPressUse                                     -> bots_ks_hold_use
//   BotStopMoving / BotFreezeControls               -> bots_ks_stop_moving (a stand-here goal through the objective layer)
//   SetScriptAimPos / ClearScriptAimPos             -> bots_ks_set_aim / bots_ks_clear_aim (a held turn, last write of each frame)
//   waittill_any_return / waittill_any_timeout      -> bots_ks_wait_any_return / bots_ks_wait_any_timeout
//   watchUsingRemote() + watchUsingPred / getRemoteAngleSpeed / getRemoteBoostTime
//                                                   -> bots_ks_watch_remote / bots_ks_pred / bots_ks_remote_angle_speed /
//                                                      bots_ks_remote_boost_time / bots_ks_steer (the 50 ms setplayerangles steps)
//   watchUsingMinigun / watchAc130Weapon / watchUsingAc130 / watchUsingMortar / watchUsingTank / useTankRocket /
//   watchUsingTurret / watchUsingUav                -> bots_ks_gunner (one generic user) / bots_ks_ac130_cycle / bots_ks_tank_rocket /
//                                                      bots_ks_remote_uav
//   bot_watch_use_remote_turret                     -> bots_ks_use_remote_turret_watch
//   bot_crate_think(_loop), bot_watch_stuck_on_crate(_loop), bot_inc_bots, _bot.gsc addNotifyOnAirdrops(_loop) /
//   doNotifyOnAirdrop                              -> bots_ks_crate_think / _loop, bots_ks_crate_stuck, bots_ks_crate_inc,
//                                                   bots_ks_crate_watch (level) / bots_ks_crate_notify
//   iskillstreakweapon                              -> bots_ks_is_ks_weapon (inline: no far call into a script the workdir lacks)
//
// ================================================================================================
//  WIRING INTO bots.gsc - NOT applied, bots.gsc is untouched. Exactly these three lines:
//
//   1. bots_init(), in the "Bot Warfare subsystems" block, after
//          maps\mp\bots_chat::bots_chat_init();
//      (working-tree line 86 at the time of writing; the anchor is what counts - the file is edited by others):
//          maps\mp\bots_killstreak::bots_ks_init();
//   2. bots_think(), right after   self thread maps\mp\bots_chat::bots_chat_spawn();   (working tree 653):
//          self thread maps\mp\bots_killstreak::bots_ks_spawn();
//   3. bots_join(), right after   self bots_setclasses();   (working tree 290) - BEFORE the "changeclass" menuresponse,
//      the stock reads the streak slots from the class when it builds the loadout (giveloadout -> setkillstreaks):
//          self maps\mp\bots_killstreak::bots_ks_setclasses();
//   No #include in bots.gsc is needed: all three are fully qualified far calls. Without line 1 everything still
//   runs: bots_ks_spawn() calls bots_ks_init() on the first spawn (the dvar defaults appear a few seconds in).
//   Without line 3 the bots spawn with the stock's class fallback streaks (the same uav / predator / helicopter
//   triple, see bots_ks_pick_streaks) - killstreaks work, the dvar bots_ks_streaks does nothing.
//
//   READ BY THIS FILE, WRITTEN BY OTHERS: self.bot_target (bots.gsc), self.bots_goal / bots_lock_goal / bots_goal_seq
//   (bots_objective.gsc), level.bots_campspots (bots_objective.gsc), level.bots_vs_humans (bots.gsc dev mode).
//   OPTIONAL EMITTERS for bots_chat.gsc (its "killstreak" lines are dropped there, nothing emits them yet):
//          self notify( "bots_event", "killstreak", "call", streakName, location );   in bots_ks_think_loop, after the slot is picked
//          self notify( "bots_event", "killstreak", "camp", streakName, campSpot );    in bots_ks_camp_first
//          self notify( "bots_event", "crate_cap", "go" | "unreachable" | "start" | "stop", crate );   in bots_ks_crate_think_loop
// ================================================================================================
//
// WHAT IS DIFFERENT FROM BW  (each one is marked NOT BW in the code)
//   * THE MISSILE. BW replaces level.killstreakfuncs["predator_missile"] with its own tryUsePredatorMissileFix so that
//     it can store the missile in player.rocket. This file overrides nothing: the missile is found in the stock's
//     own registry level.rockets[entnum] (_remotemissile::rocket_cleanupondeath) - the first entry that is not in the
//     snapshot taken when the use started (bots_ks_use_predator -> bots_ks_rocket_keys) and that no bot has claimed
//     (bots_ks_find_rocket). A human's predator launched inside that window can be claimed by a bot - two pilots on
//     one missile until it ends.
//   * THE STEERING UNITS. BW sends Plutonium remote-angle stick values (getRemoteAngleSpeed: 0..127 per tick, ramping
//     with the remaining angle); the engine has no such primitive here, so the 0..127 value is mapped to a per-tick
//     turn of BOTS_KS_REMOTE_MAX_DEG degrees at 127 and written with setplayerangles() (bots_ks_steer). The ramp itself
//     (furthest / max_speed per skill base) is BW verbatim.
//   * WHO WRITES THE VIEW LAST. bots_aim.gsc's 50 ms loop is not disabled while a bot is in a remote (BW's aim loop
//     is not either - it keeps aiming at enemies and pressing fire, which is BW's gunner fire). Every setplayerangles()
//     of this file is preceded by waittillframeend, so it is the LAST write of the frame and the one the engine acts on;
//     the aim layer's turn can do one step per tick and is overwritten. Its +attack on its own target stays (that is
//     BW: "if ( isdefined( self.bot.target ) ) pressFire()"); this file adds its own press when ITS view is on an enemy.
//   * THE GUNNER AIM POINT. BW's aim loop aims at the target from the bot's own eye (the soldier stands hidden on the
//     map while the view is linked to the plane). bots_ks_gunner_steer 1 (default) steers from the GUN's eye instead -
//     the tag the stock links the view to (level.ac130 "tag_player", level.chopper "tag_player", the mortar's) - with
//     the absolute angles the stock itself uses in _remotemortar::lookcenter; 0 = BW (no steering here, fire on any
//     target the aim layer has). The target pick is BW's watchUsingPred loop (no FOV, blindeye skipped, trace from
//     the vehicle), nearest first instead of best cone.
//   * Remote streaks are taken without the aim layer's FOV: bots.gsc's target loop needs an enemy inside the bot's
//     own cone, BW's remote mode has no cone (its target_loop drops it while usingremote).
//   * A streak weapon missing from the inventory (the stock keeps ONE streak weapon, the selected slot's - BW's
//     random( useableStreaks ) then fails its hasweapon check and the streak waits) is given the stock way
//     (maps\mp\_utility::_giveweapon + _setactionslot 4), so any available slot can be used.
//   * The earned list is the stock's: slots 0..3 of self.pers["killstreaks"], read from the stock struct; BW's
//     self.killstreakindexweapon write is kept (the stock reads it when it hands the streak weapon back).
//   * "Stop moving" is a stand-here goal through bots_objective's goal API (like bots_grenade_hold_begin); without the
//     objective wiring only the dll's movement is zeroed, and the patrol keeps steering - the use still goes out.
//   * Stance (BotRandomStance), BotFreezeControls, the javelin / threat / frozen gates: no equivalent, dropped.
//   * The crate walk goes to the full player_useRadius (BW trims 16 units): a bot stopped 32 units from the crate's
//     origin is regularly outside the stock's use check and would butt the crate for 30 s per attempt.
//   * Every press is held BOTS_KS_HOLD_S (3 frames), not BW's 50 ms: the dll latches the button and the engine samples
//     it once per frame (bots_aim_press_fire's finding).
//   * Dev mode (bots_play_against_humans 0): no streak is aimed / called at a human (bots_ks_target_location and the
//     remote target pick skip humans). BW has no such rule.
//   * Two extra log lines per event class (BOTS: ks ...): earned / call / remote start / missile steer, boost, end /
//     crate go, start, captured, unreachable, stop. bots_ks_debug 0 mutes them all.
//
// DROPPED FROM BW (and why)
//   tryUsePredatorMissileFix / _fireFix / MissileEyesFix (BW's override of the stock predator): an override is a
//     different file's job here (_adv_predator.gsc replaces it on this server when installed). The ride of THAT
//     override is handled: its +attack waiter is fed by bots_ks_adv_ride.
//   Specialist streak type (perk streaks, auto-use, all_perks_bonus): bots_ks_type support / assault only; the stock
//     uses specialist perks by itself when a class asks for it.
//   bot_box_think (ammo / vest deployable boxes dropped by other streaks), bot_target_vehicle / bot_attack_vehicle
//     (shooting at helicopters), bot_watch_riot / javelin / tube / equipment thinkers: other layers, dropped by the
//     existing files too.
//   currentactivevehiclecount / maxvehiclesallowed / exceededmaxlittlebirds as stock far calls: the first two are
//     inlined (level.helis / littlebirds / ugvs sizes vs 8); maps\mp\killstreaks\_helicopter::exceededmaxlittlebirds is
//     not in the local stock dump - the littlebird_support check keeps its level.littlebirdguard half.
//   BotNotifyBotEvent / bot_event: replaced by the printconsole lines (and the optional "bots_event" emitters above).
//   The 4th slot check of BW (killstreaks[3]) is kept; specialist handling of slot 0 is not.
//
// NOT VERIFIED (needs a live server; nothing here was run against the game)
//   * that a test client may own killstreaks at all: the stock giveloadout rejects a custom class streak the player has
//     not unlocked (isitemunlocked) and substitutes the default class triple - for a 0 XP bot that is the same
//     uav / predator / helicopter this file writes by default, so the visible result should not differ; whether the
//     engine counts a bot's kills towards adrenaline (checkstreakreward runs for every player) is the first thing to
//     look for: "BOTS: ks <bot> earned <streak>" after its 3rd kill.
//   * that "+attack" / "+use" from the dll are seen by the engine's own button readers: usebuttonpressed() (the crate
//     capture loop in stock _airdrop::useholdthinkloop, the remote turret entry), attackbuttonpressed() (the
//     _adv_predator drone ride). bots_objective.gsc assumes the same for its plants.
//   * the missile: that level.rockets gets an entry for the stock launch and for the _adv_predator one, that
//     setplayerangles() really steers it while controlslinkto is active, the turn rate (BOTS_KS_REMOTE_MAX_DEG), and
//     that a tap of +attack boosts (BW's pressFire once).
//   * the gunners: the view mapping of playerlinkweaponviewtodelta (absolute angles = view direction, as
//     _remotemortar::lookcenter assumes) - if the shots go wide, set bots_ks_gunner_steer 0 for BW's behaviour; the
//     stock's +/-35 deg clamp around the plane's tag; gettagorigin( "tag_player" ) on level.ac130 / level.chopper.
//   * that "weapon_change" is notified for a bot's switchtoweapon() (the stock killstreakusewaiter depends on it),
//     and that killstreakusepressed() passes its gates on a bot (isweaponenabled, isonground for ride / carry streaks -
//     a bot mid-air / mid-mantle fails it silently and the streak waits for the next poll).
//   * "confirm_location" with an arbitrary origin (BW's assumption too): the stock traces the ground under it.
//   * placement: that canbeplaced becomes true with the view held on the traced spot, and that "cancel_<x>" 50 ms
//     after "place_<x>" never cancels a placement that was about to succeed.
//   * crates: "physics_finished" on the crate entity, crate.targetname "care_package", crate.bots as a shared counter,
//     istouching is not used (the walk stops on the player_useRadius - 16 radius alone).
//   * the airdrop marker leaving on +attack (the stock expects "grenade_fire" from the throw) and landing where the
//     view was; the forward traces (1024 / 256 / 128 units) on each map.
//   * remote_uav / remote_tank / remote_mg_turret / sam_turret: support streaks, only reachable with
//     bots_ks_type support + a bots_ks_streaks list naming them - ported blind from BW.
//   * maps\mp\_utility::_giveweapon / _setactionslot / _hasperk / isemped / isnuked (stock functions, all guarded).
//   * the dvar names bots_ks_* (NOT BW), their defaults, and the 3-second and 1-3 second poll cadence.
//
// STATE OTHER FILES MAY READ
//   self bots_ks_is_remote()          1 while self.usingremote is set (BW isusingremote)
//   self bots_ks_busy()               1 while this file is in a use (stop moving + held aim) - the walk should stand by
//   self.bots_ks_kind                 the remote kind ("predator" / "ac130" / "chopper" / "mortar" / "tank" / "turret" / "uav"), else "none"
//   self.bots_ks_streak               the streak being used / steered, else undefined
//   self.bots_ks_stuck_crate          the crate the bot stands next to (BW bot_stuck_on_carepackage)
//   level.bots_ks_loadout             the last class list written ([3] streak names)
//   self notify( "bots_event", "killstreak", ... ) / ( ..., "crate_cap", ... )   only with the optional emitters above

#include maps\mp\_utility;

// BW: one think every 50 ms (aim() / watchUsingPred)
#define BOTS_KS_TICK 0.05
// NOT BW: the dll latches a button and the engine samples it once per server frame - hold 3 frames, release 1
#define BOTS_KS_HOLD_S 0.15
// BW watchUsingPred: a target must be inside this cone of the missile to count, and is "on it" above BOTS_KS_HIT_CONE
#define BOTS_KS_TARGET_CONE 0.75
#define BOTS_KS_HIT_CONE 0.999995
#define BOTS_KS_NEAR_DIST2 65536          // 256 * 256: no steering at a target closer than this
// NOT BW: Plutonium speed 127 (BW's max, skill 7) = this many degrees per 50 ms tick of view turn
#define BOTS_KS_REMOTE_MAX_DEG 6.0
// NOT BW: gunner guns fire when the view is this close to the target (BW: whenever a target exists)
#define BOTS_KS_GUN_FIRE_DOT 0.95
// NOT BW: how long the predator watcher looks for its missile after the remote began
#define BOTS_KS_ROCKET_WAIT_S 20
// BW: the crate walk stops player_useRadius from the crate (BW: - 16, see bots_ks_crate_think_loop); at most 3 bots
// walk for one crate; the use is held 3.75 s (1.25 s own)
#define BOTS_KS_MAX_BOTS_CRATE 3
#define BOTS_KS_USE_HOLD_S 3.75
#define BOTS_KS_USE_HOLD_OWN_S 1.25
#define BOTS_KS_STUCK_POLL_S 3
// NOT BW: radius of the stand-here goal that stands the bot still for a use (bots_grenade_hold_radius's value)
#define BOTS_KS_HOLD_RADIUS 48
// BW bot_killstreak_think_loop: the ride streaks go to a "camp" waypoint first when one is within 1024 and none within 128
#define BOTS_KS_CAMP_NEAR 128
#define BOTS_KS_CAMP_SEEK 1024
#define BOTS_KS_CAMP_GOAL_RADIUS 16
// BW: no airdrop / airstrike under a roof, no wall closer than 96 / 100 units for the markers, 2048 units of sky
#define BOTS_KS_SKY 2048
#define BOTS_KS_WALL_DIST2 9216            // 96 * 96
// BW bot_watch_use_remote_turret: every 5 s, +use for 3.5 s
#define BOTS_KS_TURRET_POLL_S 5
#define BOTS_KS_TURRET_USE_S 3.5
// BW getRemoteAngleSpeed: below `furthest` the speed ramps linearly with the remaining angle, above it is max_speed
#define BOTS_KS_SPEED_MAX 127

// ----------------------------------------------------------------------------------------------
//  INIT - the dvars, BW's per-streak tables, the level hooks. ONE call from bots_init():
//  maps\mp\bots_killstreak::bots_ks_init();   (or none: bots_ks_spawn() calls it on the first spawn)
// ----------------------------------------------------------------------------------------------

bots_ks_init()
{
	if ( isdefined( level.bots_ks_inited ) )
	{
		return;
	}

	level.bots_ks_inited = 1;

	// BW _bot.gsc: only set when unset, so a server config wins
	setdvarifuninitialized( "bots_play_killstreak", "1" );            // BW: bots use killstreaks
	setdvarifuninitialized( "bots_play_take_carepackages", "1" );     // BW: bots go for care packages
	// NOT BW
	setdvarifuninitialized( "bots_play_remote", "1" );               // 0 = the remote streaks are used but not steered / gunned
	setdvarifuninitialized( "bots_ks_debug", "1" );                  // one printconsole line per killstreak EVENT
	setdvarifuninitialized( "bots_ks_streaks", "uav,predator_missile,helicopter" );   // the 3 class slots, comma separated (BW's low-rank triple)
	setdvarifuninitialized( "bots_ks_type", "assault" );             // assault | support (specialist is written as assault)
	setdvarifuninitialized( "bots_ks_gunner_steer", "1" );           // 1 = steer the gunner view from the gun (NOT BW), 0 = BW

	// BW's tables, from the stock _killstreaks.gsc (isridekillstreak / iscarrykillstreak / deadlykillstreak)
	level.bots_ks_ride = [];
	level.bots_ks_ride[ "ac130" ] = 1;
	level.bots_ks_ride[ "predator_missile" ] = 1;
	level.bots_ks_ride[ "osprey_gunner" ] = 1;
	level.bots_ks_ride[ "remote_mortar" ] = 1;
	level.bots_ks_ride[ "remote_uav" ] = 1;
	level.bots_ks_ride[ "remote_tank" ] = 1;
	level.bots_ks_ride[ "helicopter_minigun" ] = 1;
	level.bots_ks_ride[ "helicopter_mk19" ] = 1;

	level.bots_ks_carry = [];
	level.bots_ks_carry[ "sentry" ] = 1;
	level.bots_ks_carry[ "sam_turret" ] = 1;
	level.bots_ks_carry[ "remote_mg_turret" ] = 1;
	level.bots_ks_carry[ "ims" ] = 1;
	level.bots_ks_carry[ "remote_uav" ] = 1;
	level.bots_ks_carry[ "remote_tank" ] = 1;

	level.bots_ks_deadly = [];
	level.bots_ks_deadly[ "helicopter" ] = 1;
	level.bots_ks_deadly[ "ac130" ] = 1;
	level.bots_ks_deadly[ "precision_airstrike" ] = 1;
	level.bots_ks_deadly[ "predator_missile" ] = 1;
	level.bots_ks_deadly[ "helicopter_flares" ] = 1;
	level.bots_ks_deadly[ "littlebird_flock" ] = 1;
	level.bots_ks_deadly[ "stealth_airstrike" ] = 1;
	level.bots_ks_deadly[ "osprey_gunner" ] = 1;
	level.bots_ks_deadly[ "remote_mortar" ] = 1;
	level.bots_ks_deadly[ "remote_tank" ] = 1;
	level.bots_ks_deadly[ "littlebird_support" ] = 1;
	level.bots_ks_deadly[ "harrier_airstrike" ] = 1;

	// BW bot_killstreak_think_loop, the placement branch: how far ahead the placement spot is traced, the "too close to
	// a wall" distance (squared), and the stock notifies that place / cancel it
	level.bots_ks_place = [];
	level.bots_ks_place[ "sentry" ] = spawnstruct();
	level.bots_ks_place[ "sentry" ].ahead = 1024;
	level.bots_ks_place[ "sentry" ].dist2 = 1000000;
	level.bots_ks_place[ "sentry" ].not = "place_sentry";
	level.bots_ks_place[ "sentry" ].cancel = "cancel_sentry";
	level.bots_ks_place[ "sentry" ].up = 0;
	level.bots_ks_place[ "sam_turret" ] = spawnstruct();
	level.bots_ks_place[ "sam_turret" ].ahead = 1024;
	level.bots_ks_place[ "sam_turret" ].dist2 = 1000000;
	level.bots_ks_place[ "sam_turret" ].not = "place_sentry";
	level.bots_ks_place[ "sam_turret" ].cancel = "cancel_sentry";
	level.bots_ks_place[ "sam_turret" ].up = 1;
	level.bots_ks_place[ "remote_mg_turret" ] = spawnstruct();
	level.bots_ks_place[ "remote_mg_turret" ].ahead = 1024;
	level.bots_ks_place[ "remote_mg_turret" ].dist2 = 1000000;
	level.bots_ks_place[ "remote_mg_turret" ].not = "place_turret";
	level.bots_ks_place[ "remote_mg_turret" ].cancel = "cancel_turret";
	level.bots_ks_place[ "remote_mg_turret" ].up = 0;
	level.bots_ks_place[ "ims" ] = spawnstruct();
	level.bots_ks_place[ "ims" ].ahead = 128;
	level.bots_ks_place[ "ims" ].dist2 = 10000;
	level.bots_ks_place[ "ims" ].not = "place_ims";
	level.bots_ks_place[ "ims" ].cancel = "cancel_ims";
	level.bots_ks_place[ "ims" ].up = 0;
	level.bots_ks_place[ "remote_uav" ] = spawnstruct();
	level.bots_ks_place[ "remote_uav" ].ahead = 128;
	level.bots_ks_place[ "remote_uav" ].dist2 = 10000;
	level.bots_ks_place[ "remote_uav" ].not = "place_carryRemoteUAV";
	level.bots_ks_place[ "remote_uav" ].cancel = "cancel_carryRemoteUAV";
	level.bots_ks_place[ "remote_uav" ].up = 0;
	level.bots_ks_place[ "remote_tank" ] = spawnstruct();
	level.bots_ks_place[ "remote_tank" ].ahead = 128;
	level.bots_ks_place[ "remote_tank" ].dist2 = 10000;
	level.bots_ks_place[ "remote_tank" ].not = "place_tank";
	level.bots_ks_place[ "remote_tank" ].cancel = "cancel_tank";
	level.bots_ks_place[ "remote_tank" ].up = 0;

	// BW: the airdrop markers (thrown like a grenade by +attack) and the streaks that need a location + a direction
	level.bots_ks_airdrop = [];
	level.bots_ks_airdrop[ "escort_airdrop" ] = 1;
	level.bots_ks_airdrop[ "airdrop_juggernaut_recon" ] = 1;
	level.bots_ks_airdrop[ "airdrop_trap" ] = 1;
	level.bots_ks_airdrop[ "airdrop_juggernaut" ] = 1;
	level.bots_ks_airdrop[ "airdrop_remote_tank" ] = 1;
	level.bots_ks_airdrop[ "airdrop_sentry_minigun" ] = 1;
	level.bots_ks_airdrop[ "airdrop_assault" ] = 1;

	level.bots_ks_location = [];
	level.bots_ks_location[ "littlebird_flock" ] = 1;
	level.bots_ks_location[ "stealth_airstrike" ] = 1;
	level.bots_ks_location[ "precision_airstrike" ] = 1;

	// BW watchUsingMinigun / watchAc130Weapon / watchUsingMortar / watchUsingTank / watchUsingTurret / watchUsingUav:
	// the weapon each remote keeps in hand. semi: a pulse per shot (the 105 / 40 mm and the mortar), else the trigger is held
	level.bots_ks_gun = [];
	level.bots_ks_gun[ "ac130" ] = spawnstruct();
	level.bots_ks_gun[ "ac130" ].weapon = "ac130_105mm_mp";
	level.bots_ks_gun[ "ac130" ].semi = 1;
	level.bots_ks_gun[ "chopper" ] = spawnstruct();
	level.bots_ks_gun[ "chopper" ].weapon = "heli_remote_mp";
	level.bots_ks_gun[ "chopper" ].semi = 0;
	level.bots_ks_gun[ "mortar" ] = spawnstruct();
	level.bots_ks_gun[ "mortar" ].weapon = "mortar_remote_mp";
	level.bots_ks_gun[ "mortar" ].semi = 1;
	level.bots_ks_gun[ "tank" ] = spawnstruct();
	level.bots_ks_gun[ "tank" ].weapon = "killstreak_remote_tank_remote_mp";
	level.bots_ks_gun[ "tank" ].semi = 0;
	level.bots_ks_gun[ "turret" ] = spawnstruct();
	level.bots_ks_gun[ "turret" ].weapon = "killstreak_remote_turret_remote_mp";
	level.bots_ks_gun[ "turret" ].semi = 0;
	level.bots_ks_gun[ "uav" ] = spawnstruct();
	level.bots_ks_gun[ "uav" ].weapon = "uav_remote_mp";
	level.bots_ks_gun[ "uav" ].semi = 1;

	// NOT BW: the stock notifies this file waits on carry their parameter count (weapon_change 1, grenade_fire 2)
	level.bots_ks_ev_args = [];
	level.bots_ks_ev_args[ "weapon_change" ] = 1;
	level.bots_ks_ev_args[ "grenade_fire" ] = 2;

	// BW _bot.gsc addNotifyOnAirdrops(): mark every new care package until it lands
	level thread bots_ks_crate_watch();

	// the printconsole dispatcher is installed a frame after bots_init runs (bots_grenade_init says the same)
	level thread bots_ks_init_log();
}

bots_ks_init_log()
{
	wait 1;
	setarchive( "printconsole", "BOTS: ks init streaks=" + getdvar( "bots_ks_streaks" ) + " type=" + getdvar( "bots_ks_type" ) + " remote=" + getdvarint( "bots_play_remote" ) );
}

// one printconsole line per killstreak EVENT, never per tick (contract rule 6)
bots_ks_log( msg )
{
	if ( !getdvarint( "bots_ks_debug" ) )
	{
		return;
	}

	setarchive( "printconsole", "BOTS: ks " + bots_ks_name( self ) + " " + msg );
}

bots_ks_name( e )
{
	if ( isdefined( e ) && isdefined( e.name ) )
	{
		return e.name;
	}

	return "?";
}

// ----------------------------------------------------------------------------------------------
//  CLASSES - BW setClasses(), the killstreak part. Called on the bot (self) from bots_join(), see the header.
// ----------------------------------------------------------------------------------------------

// BW setClasses(): self setplayerdata( whereToSave, i, "perks", 5, ksType ) and the three slots under
// assaultStreaks / defenseStreaks / specialistStreaks - the stock _class::giveloadout reads exactly those for a
// custom class (issubstr( class, "custom" )) and the stock loadoutfakeperks() maps perks[5] to self.streaktype.
bots_ks_setclasses()
{
	where = "customClasses";

	if ( getdvarint( "xblive_privatematch" ) )
	{
		where = "privateMatchCustomClasses";
	}

	type = "assault";
	slot = "streaktype_assault";
	key = "assaultStreaks";

	if ( getdvar( "bots_ks_type" ) == "support" )
	{
		type = "support";
		slot = "streaktype_support";
		key = "defenseStreaks";
	}

	streaks = bots_ks_pick_streaks( type );
	level.bots_ks_loadout = streaks;

	// the same 5 classes bots_setclasses() writes
	for ( i = 0; i < 5; i++ )
	{
		self setplayerdata( where, i, "perks", 5, slot );
		self setplayerdata( where, i, key, 0, streaks[ 0 ] );
		self setplayerdata( where, i, key, 1, streaks[ 1 ] );
		self setplayerdata( where, i, key, 2, streaks[ 2 ] );
	}
}

// BW chooseRandomKillstreaks( type ): with no unlocked slots (rank < 7, the case for a test client) BW writes its
// fallback triple - uav / predator_missile / helicopter, support: uav_support / sam_turret / triple_uav - which
// are also what the stock hands a player whose class streaks it rejects. NOT BW: the triple can be named by the
// dvar bots_ks_streaks (comma separated); a name the killstreak table has no weapon for, or two of one cost (the
// stock setkillstreaks keys the list by cost - BW isColidingKillstreak), fall back to BW's triple.
bots_ks_pick_streaks( type )
{
	answers = [];

	if ( type == "support" )
	{
		answers[ 0 ] = "uav_support";
		answers[ 1 ] = "sam_turret";
		answers[ 2 ] = "triple_uav";
	}
	else
	{
		answers[ 0 ] = "uav";
		answers[ 1 ] = "predator_missile";
		answers[ 2 ] = "helicopter";
	}

	names = strtok( getdvar( "bots_ks_streaks" ), "," );

	if ( names.size == 3 )
	{
		ok = 1;
		costs = [];

		for ( i = 0; i < 3; i++ )
		{
			cost = bots_ks_cost( names[ i ] );

			if ( names[ i ] == "" || bots_ks_weapon( names[ i ] ) == "" || cost <= 0 )
			{
				ok = 0;
			}

			costs[ i ] = cost;
		}

		if ( costs[ 0 ] == costs[ 1 ] || costs[ 0 ] == costs[ 2 ] || costs[ 1 ] == costs[ 2 ] )
		{
			ok = 0;
		}

		if ( ok )
		{
			// ascending cost, like the stock orders self.killstreaks
			for ( i = 0; i < 3; i++ )
			{
				for ( j = i + 1; j < 3; j++ )
				{
					if ( costs[ j ] < costs[ i ] )
					{
						t = names[ i ]; names[ i ] = names[ j ]; names[ j ] = t;
						c = costs[ i ]; costs[ i ] = costs[ j ]; costs[ j ] = c;
					}
				}
			}

			answers[ 0 ] = names[ 0 ];
			answers[ 1 ] = names[ 1 ];
			answers[ 2 ] = names[ 2 ];
		}
	}

	return answers;
}

// the stock _killstreaks::getkillstreakweapon(): killstreakTable.csv column 12
bots_ks_weapon( streak )
{
	if ( !isdefined( streak ) || streak == "" )
	{
		return "";
	}

	return tablelookup( "mp/killstreakTable.csv", 1, streak, 12 );
}

// the stock _killstreaks::getstreakcost(), without the specialist / hardline part: column 4
bots_ks_cost( streak )
{
	if ( !isdefined( streak ) || streak == "" )
	{
		return 0;
	}

	return int( tablelookup( "mp/killstreakTable.csv", 1, streak, 4 ) );
}

// ----------------------------------------------------------------------------------------------
//  PER-BOT THREADS - one set from bots_think() per spawn (they die with the bot; bots_input re-threads on the next
//  spawned_player). BW start_bot_threads() + start_airstrike_threads(), the killstreak part.
// ----------------------------------------------------------------------------------------------

bots_ks_spawn()
{
	self endon( "death" );
	self endon( "disconnect" );

	// nothing wired bots_ks_init(): build the table now instead of dying on undefined fields
	if ( !isdefined( level.bots_ks_inited ) )
	{
		bots_ks_init();
	}

	slot = self getentitynumber();

	// a +attack / +use latched from the last life would fire the first killstreak weapon of this one at once
	setarchive( "botaction", slot, "-attack" );
	setarchive( "botaction", slot, "-use" );

	self bots_ks_reset();

	// contract rule 7: a dead bot must not keep +attack / +use down - the press threads endon "death"
	self thread bots_ks_release_on_death();

	if ( !getdvarint( "bots_play_killstreak" ) )
	{
		return;
	}

	self thread bots_ks_think();                    // BW bot_killstreak_think: the use loop
	self thread bots_ks_watch_remote();             // BW watchUsingRemote: the steer / gun threads
	// TEMP ksdbg2: control - does switchtoweapon work for an ORDINARY weapon on a bot? (slot 3 only, once per life)
	if ( !isdefined( level.bots_ks_pistol_done ) && getdvarint( "bots_ks_debug" ) >= 2 && isdefined( level.bots_loadouts ) )
	{
		level.bots_ks_pistol_done = 1;
		self thread bots_ks_dbg_pistol();
	}
	self thread bots_ks_use_remote_turret_watch();  // BW bot_watch_use_remote_turret

	if ( getdvarint( "bots_play_take_carepackages" ) )
	{
		self thread bots_ks_crate_stuck();          // BW bot_watch_stuck_on_crate
		self thread bots_ks_crate_think();          // BW bot_crate_think
	}
}

// BW resetBotVars(), the killstreak part
bots_ks_reset()
{
	self.bots_ks_kind = "none";
	self.bots_ks_streak = undefined;
	self.bots_ks_rocket = undefined;
	self.bots_ks_rocket_before = undefined;
	self.bots_ks_stuck_crate = undefined;
	self.bots_ks_hold_goal = undefined;
	self.bots_ks_busy_flag = 0;
	self.bots_ks_firing = 0;
	self.bots_ks_pulse = 0;
	self.bots_ks_seen = [];

	// a stand-here goal left over from the last life would park the patrol until it goes stale (120 s)
	if ( isdefined( self.bots_goal_seq ) && isdefined( self.bots_goal ) && isdefined( self.bots_goal.kind ) && self.bots_goal.kind == "killstreak" )
	{
		self maps\mp\bots_objective::bots_clear_goal();
	}
}

bots_ks_release_on_death()
{
	self endon( "disconnect" );
	self waittill( "death" );

	slot = self getentitynumber();
	setarchive( "botaction", slot, "-attack" );
	setarchive( "botaction", slot, "-use" );
	setarchive( "botaction", slot, "-frag" );
	setarchive( "botmovement", slot, 0, 0 );
}

// BW isusingremote(): maps\mp\_utility::setusingremote() sets self.usingremote, clearusingremote() clears it
bots_ks_is_remote()
{
	return ( isdefined( self.usingremote ) );
}

// while this file is in a use (stopped, view held): the walk should stand by (BW bot.stop_move / the aim loop's aim pos)
bots_ks_busy()
{
	if ( !isdefined( self.bots_ks_busy_flag ) )
	{
		return 0;
	}

	return self.bots_ks_busy_flag;
}

// ----------------------------------------------------------------------------------------------
//  HELPERS - BW's, inlined where the stock far call would need a script the workdir lacks
// ----------------------------------------------------------------------------------------------

// the stock maps\mp\_utility::iskillstreakweapon(): killstreak_* / airdrop markers / the stock's wield list
bots_ks_is_ks_weapon( weap )
{
	if ( !isdefined( weap ) || weap == "" || weap == "none" )
	{
		return 0;
	}

	if ( issubstr( weap, "killstreak" ) || issubstr( weap, "airdrop_" ) || issubstr( weap, "deployable_" ) )
	{
		return 1;
	}

	if ( isdefined( level.killstreakweildweapons ) && isdefined( level.killstreakweildweapons[ weap ] ) )
	{
		return 1;
	}

	if ( isdefined( level.killstreakchainingweapons ) && isdefined( level.killstreakchainingweapons[ weap ] ) )
	{
		return 1;
	}

	return 0;
}

// common_scripts\utility::getlastweapon() is self.saved_lastweapon; the stock getfirstprimaryweapon() is the fallback
bots_ks_last_weapon()
{
	if ( isdefined( self.saved_lastweapon ) && self.saved_lastweapon != "" && self.saved_lastweapon != "none" )
	{
		if ( !self bots_ks_is_ks_weapon( self.saved_lastweapon ) && self hasweapon( self.saved_lastweapon ) )
		{
			return self.saved_lastweapon;
		}
	}

	primaries = self getweaponslistprimaries();

	if ( primaries.size && self hasweapon( primaries[ 0 ] ) )
	{
		return primaries[ 0 ];
	}

	return "none";
}

bots_ks_clamp180( a )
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

bots_ks_clamp_pitch( p )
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

// BW getplayerviewheight(): the eye's height over the origin
bots_ks_viewheight()
{
	v = self geteye() - self getorigin();
	return v[ 2 ];
}

// BW bw_inLastStand() (stock self.laststand)
bots_ks_in_laststand()
{
	return ( isdefined( self.laststand ) && self.laststand );
}

// NOT BW (dev mode, bots.gsc bots_is_bot without the far call into bots.gsc): a client whose name or guid says bot
bots_ks_is_bot( player )
{
	if ( !isdefined( player ) )
	{
		return 0;
	}

	return ( isdefined( player.name ) && issubstr( player.name, "bot" ) ) || ( isdefined( player.guid ) && issubstr( player.guid + "", "bot" ) );
}

// the objective layer's per-bot state exists (bots_objective_spawn ran): its goal API may be used on this bot
bots_ks_objective_active()
{
	return ( isdefined( self.bots_goal_seq ) && isdefined( level.bots_campspots ) );
}

// BW HasScriptGoal()
bots_ks_has_goal()
{
	if ( !isdefined( self.bots_goal_seq ) )
	{
		return 0;
	}

	return self maps\mp\bots_objective::bots_has_goal();
}

// BW _bot_utility::getConeDot(): cos of the angle between the view and to - from (bots_aim.gsc's public helper)
bots_ks_conedot( to, from, angles )
{
	return self maps\mp\bots_aim::bots_aim_conedot( to, from, angles );
}

// BW pressFire( time ): +attack for `time`, then released. The notify ends the previous press BEFORE its release,
// so back-to-back presses hold the trigger (full autos).
bots_ks_press_fire()
{
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "bots_ks_fire" );
	self endon( "bots_ks_fire" );

	slot = self getentitynumber();
	setarchive( "botaction", slot, "+attack" );
	wait BOTS_KS_HOLD_S;
	setarchive( "botaction", slot, "-attack" );
	wait BOTS_KS_TICK;
}

// BW pressFire() with no time: +fire / -fire at once (the predator boost). NOT BW: one tick down, a same-frame
// +attack / -attack pair is never sampled by the engine (bots_aim_press_fire)
bots_ks_tap_fire()
{
	self endon( "death" );
	self endon( "disconnect" );

	slot = self getentitynumber();
	setarchive( "botaction", slot, "+attack" );
	wait BOTS_KS_TICK;
	setarchive( "botaction", slot, "-attack" );
}

// BW BotPressUse( time )
bots_ks_hold_use( time )
{
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "bots_ks_use" );
	self endon( "bots_ks_use" );

	slot = self getentitynumber();
	setarchive( "botaction", slot, "+use" );
	wait time;
	setarchive( "botaction", slot, "-use" );
}

// BW BotStopMoving( what ): 1 = stand here (kill_goal + a stand-here goal through the objective layer, like
// bots_grenade_hold_begin), 0 = let the patrol resume. Without the objective wiring only the dll's movement is zeroed.
bots_ks_stop_moving( on )
{
	slot = self getentitynumber();

	if ( on )
	{
		self notify( "kill_goal" );
		self.bots_ks_busy_flag = 1;
		setarchive( "botmovement", slot, 0, 0 );

		if ( isdefined( self.bots_goal_seq ) )
		{
			self.bots_ks_hold_goal = self maps\mp\bots_objective::bots_set_goal( self getorigin(), BOTS_KS_HOLD_RADIUS );
		}

		return;
	}

	self.bots_ks_busy_flag = 0;
	goal = self.bots_ks_hold_goal;
	self.bots_ks_hold_goal = undefined;

	if ( isdefined( goal ) && self maps\mp\bots_objective::bots_goal_is( goal ) )
	{
		self maps\mp\bots_objective::bots_clear_goal();   // notifies new_goal: whatever owned the bot before re-decides
	}

	setarchive( "botmovement", slot, 0, 0 );
}

// BW SetScriptAimPos( pos ): the aim loop turns to pos over aim_time and keeps it there until ClearScriptAimPos.
// Here: a thread that turns in BW bot_lookat steps and then re-asserts the view every tick. Every setplayerangles()
// is the last write of its frame (waittillframeend), so the aim layer's own turn cannot win against it.
bots_ks_set_aim( pos )
{
	self notify( "bots_ks_aim" );

	if ( !isdefined( pos ) )
	{
		return;
	}

	self thread bots_ks_hold_aim( pos );
}

bots_ks_hold_aim( pos )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "bots_ks_aim" );

	time = self bots_ks_aim_time();
	want = vectortoangles( pos - self geteye() );
	cur = self getplayerangles();
	dp = bots_ks_clamp180( want[ 0 ] - cur[ 0 ] );
	dy = bots_ks_clamp180( want[ 1 ] - cur[ 1 ] );
	steps = int( time * 20 );

	if ( steps < 1 )
	{
		steps = 1;
	}

	for ( i = 1; i <= steps; i++ )
	{
		np = cur[ 0 ] + dp * i / steps;
		ny = cur[ 1 ] + dy * i / steps;
		waittillframeend;
		self setplayerangles( ( bots_ks_clamp_pitch( bots_ks_clamp180( np ) ), bots_ks_clamp180( ny ), 0 ) );
		wait BOTS_KS_TICK;
	}

	// hold it
	for ( ;; )
	{
		waittillframeend;
		self setplayerangles( ( bots_ks_clamp_pitch( bots_ks_clamp180( want[ 0 ] ) ), bots_ks_clamp180( want[ 1 ] ), 0 ) );
		wait BOTS_KS_TICK;
	}
}

// BW ClearScriptAimPos()
bots_ks_clear_aim()
{
	self notify( "bots_ks_aim" );
}

// BW aim_time: how long a turn to a point takes (self.bots_skill from bots_aim.gsc, else the medium preset)
bots_ks_aim_time()
{
	if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.aim_time ) )
	{
		return self.bots_skill.aim_time;
	}

	return 0.3;
}

// Weapon switch for a bot. NOT the GSC switchtoweapon: that builtin (0x47D3F0) looks the name up in the
// 15-slot inventory ps+0x274 and on a miss longjmps = ABORTS THE CALLING THREAD (rizin, see
// loader/botcmd.c "WEAPON SELECT") - every killstreak use of a bot died right there, and so did the
// sidearm control. The dll primitive writes the request into usercmd+0x14 the way +actionslot 4 /
// the client's weapon select does, and the engine performs the switch (weapon_change notified).
bots_ks_switch( weap )
{
	if ( !isdefined( weap ) || weap == "" || weap == "none" )
	{
		return 0;
	}

	setarchive( "botweapon", self getentitynumber(), weap );

	for ( i = 0; i < 20; i++ )
	{
		wait 0.05;

		if ( self getcurrentweapon() == weap )
		{
			return 1;
		}
	}

	return ( self getcurrentweapon() == weap );
}

// BW changeToWeapon( weap ): switch, then up to 1 s for the engine's "weapon_change"
bots_ks_change_weapon( weap )
{
	self endon( "death" );
	self endon( "disconnect" );

	if ( !isdefined( weap ) || weap == "" || weap == "none" )
	{
		return 0;
	}

	if ( !self hasweapon( weap ) )
	{
		// NOT BW: the stock keeps ONE streak weapon in the inventory (givekillstreakweapon), the selected slot's.
		// Give a streak weapon the way the stock does; anything else is not ours to give.
		if ( !self bots_ks_is_ks_weapon( weap ) )
		{
			return 0;
		}

		self maps\mp\_utility::_giveweapon( weap, 0 );
		self maps\mp\_utility::_setactionslot( 4, "weapon", weap );
	}

	return self bots_ks_switch( weap );
}

// BW bw_waittill_any_return: the first of up to three events on self. The caller dies on "death" unless it is one of them.
bots_ks_wait_any_return( ev1, ev2, ev3 )
{
	if ( ev1 != "death" && ( !isdefined( ev2 ) || ev2 != "death" ) && ( !isdefined( ev3 ) || ev3 != "death" ) )
	{
		self endon( "death" );
	}

	box = spawnstruct();
	self thread bots_ks_wait_string( ev1, box );

	if ( isdefined( ev2 ) )
	{
		self thread bots_ks_wait_string( ev2, box );
	}

	if ( isdefined( ev3 ) )
	{
		self thread bots_ks_wait_string( ev3, box );
	}

	box waittill( "returned", which );
	box notify( "die" );
	return which;
}

// BW bw_waittill_any_timeout: like the above, or "timeout" after `timeout` seconds
bots_ks_wait_any_timeout( timeout, ev1, ev2, ev3 )
{
	box = spawnstruct();
	self thread bots_ks_wait_string( ev1, box );

	if ( isdefined( ev2 ) )
	{
		self thread bots_ks_wait_string( ev2, box );
	}

	if ( isdefined( ev3 ) )
	{
		self thread bots_ks_wait_string( ev3, box );
	}

	box thread bots_ks_wait_timer( timeout );
	box waittill( "returned", which );
	box notify( "die" );
	return which;
}

bots_ks_wait_timer( timeout )
{
	self endon( "die" );
	wait timeout;
	self notify( "returned", "timeout" );
}

bots_ks_wait_string( ev, box )
{
	// an awaited event must not also be an endon here (bots_objective.gsc bots_wait_string)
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

	// NOT BW: the stock notifies weapon_change with one parameter and grenade_fire with two
	nargs = 0;

	if ( isdefined( level.bots_ks_ev_args ) && isdefined( level.bots_ks_ev_args[ ev ] ) )
	{
		nargs = level.bots_ks_ev_args[ ev ];
	}

	if ( nargs == 1 )
	{
		self waittill( ev, a );
	}
	else if ( nargs == 2 )
	{
		self waittill( ev, a, b );
	}
	else
	{
		self waittill( ev );
	}

	box notify( "returned", ev );
}

// BW getKillstreakTargetLocation(): a random enemy (not blindeye; skill > 3: only under open sky) with a skill
// spread around its feet; skill <= 3 without one: a random point within 512 of the bot
bots_ks_target_location()
{
	location = undefined;
	players = [];
	base = self bots_ks_base();

	for ( i = level.players.size - 1; i >= 0; i-- )
	{
		player = level.players[ i ];

		if ( !isdefined( player ) || player == self || !isdefined( player.team ) )
		{
			continue;
		}

		if ( level.teambased && self.team == player.team )
		{
			continue;
		}

		if ( player.sessionstate != "playing" || !isreallyalive( player ) )
		{
			continue;
		}

		// NOT BW (dev mode): never call a streak on a human
		if ( !level.bots_vs_humans && !self bots_ks_is_bot( player ) )
		{
			continue;
		}

		if ( player maps\mp\_utility::_hasperk( "specialty_blindeye" ) )
		{
			continue;
		}

		if ( !bullettracepassed( player.origin, player.origin + ( 0, 0, BOTS_KS_SKY ), false, player ) && base > 3 )
		{
			continue;
		}

		players[ players.size ] = player;
	}

	if ( players.size )
	{
		target = players[ randomint( players.size ) ];
		spread = ( 8 - base ) * 75;
		location = target.origin + ( randomintrange( -spread, spread ), randomintrange( -spread, spread ), 0 );
	}
	else if ( base <= 3 )
	{
		location = self.origin + ( randomintrange( -512, 512 ), randomintrange( -512, 512 ), 0 );
	}

	return location;
}

// BW set_diff / diffBots_loop, bots_aim.gsc's dvar scale: 0 = preset 1, 1 = 4, 2 = 7, 10 = rolled once per bot,
// 11..17 = BW's presets 1..7. self.bots_skill.base comes from bots_aim.gsc whenever it exists.
bots_ks_base()
{
	if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.base ) )
	{
		return self.bots_skill.base;
	}

	if ( isdefined( self.bots_ks_base ) )
	{
		return self.bots_ks_base;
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

	self.bots_ks_base = base;
	return base;
}

// BW currentactivevehiclecount() (level.helis + littlebirds + ugvs) vs maxvehiclesallowed() (8)
bots_ks_air_full( extra )
{
	n = extra;

	if ( isdefined( level.helis ) )
	{
		n += level.helis.size;
	}

	if ( isdefined( level.littlebirds ) )
	{
		n += level.littlebirds.size;
	}

	if ( isdefined( level.ugvs ) )
	{
		n += level.ugvs.size;
	}

	faux = 0;

	if ( isdefined( level.fauxvehiclecount ) )
	{
		faux = level.fauxvehiclecount;
	}

	return ( n >= 8 || faux + extra >= 8 );
}

bots_ks_littlebirds()
{
	if ( !isdefined( level.littlebirds ) )
	{
		return 0;
	}

	return level.littlebirds.size;
}

// BW nearAnyOfWaypoints( dist, getWaypointsOfType( "camp" ) ): level.bots_campspots is bots_objective.gsc's list
bots_ks_near_camp( dist )
{
	if ( !isdefined( level.bots_campspots ) || !isdefined( level.waypoints ) )
	{
		return 0;
	}

	d2 = dist * dist;

	for ( i = 0; i < level.bots_campspots.size; i++ )
	{
		if ( isdefined( level.waypoints[ level.bots_campspots[ i ] ] ) && distancesquared( self.origin, level.waypoints[ level.bots_campspots[ i ] ].origin ) <= d2 )
		{
			return 1;
		}
	}

	return 0;
}

// BW waypointsNear( getWaypointsOfType( "camp" ), dist )
bots_ks_camps_within( dist )
{
	near = [];

	if ( !isdefined( level.bots_campspots ) || !isdefined( level.waypoints ) )
	{
		return near;
	}

	d2 = dist * dist;

	for ( i = 0; i < level.bots_campspots.size; i++ )
	{
		if ( isdefined( level.waypoints[ level.bots_campspots[ i ] ] ) && distancesquared( self.origin, level.waypoints[ level.bots_campspots[ i ] ].origin ) <= d2 )
		{
			near[ near.size ] = level.bots_campspots[ i ];
		}
	}

	return near;
}

// BW getWaypointForIndex / getWaypointForIndex( random( wps ) )
bots_ks_pick( arr )
{
	if ( !isdefined( arr ) || !arr.size )
	{
		return undefined;
	}

	return arr[ randomint( arr.size ) ];
}

// ----------------------------------------------------------------------------------------------
//  THE USE LOOP - BW bot_killstreak_think / bot_killstreak_think_loop
// ----------------------------------------------------------------------------------------------

bots_ks_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );   // NOT BW: a round reset re-spawns without a death - do not stack a second loop
	level endon( "game_ended" );

	data = spawnstruct();
	data.dofastcontinue = undefined;
	data.campfails = 0;

	for ( ;; )
	{
		self bots_ks_think_loop( data );
	}
}

// the gates of BW bot_killstreak_think_loop: alive, the match runs, not in last stand, not planting / defusing,
// not in a remote, not emped / nuked
bots_ks_can_use()
{
	if ( !isreallyalive( self ) )
	{
		return 0;
	}

	// NOT BW: on this stock engine switchtoweapon(<streak weapon>) does not switch for a test client
	// (smoke ksdbg3: has=1, cur stays the primary, weapon_change never notified, the slot is not consumed),
	// so a use that did not take would repeat every think tick. One attempt per streak per 10 s.
	if ( isdefined( self.bots_ks_last_try ) && gettime() - self.bots_ks_last_try < 10000 )
	{
		return 0;
	}

	if ( isdefined( level.gameended ) && level.gameended )
	{
		return 0;
	}

	if ( !maps\mp\_utility::gameflag( "prematch_done" ) )
	{
		return 0;
	}

	if ( self bots_ks_in_laststand() )
	{
		return 0;
	}

	if ( ( isdefined( self.isdefusing ) && self.isdefusing ) || ( isdefined( self.isplanting ) && self.isplanting ) )
	{
		return 0;
	}

	if ( self bots_ks_is_remote() )
	{
		return 0;
	}

	if ( self maps\mp\_utility::isemped() || self maps\mp\_utility::isnuked() )
	{
		return 0;
	}

	return 1;
}

// BW: the available slots (0 = a crate's streak, 1..3 = the class slots)
bots_ks_usable_slots()
{
	useable = [];

	if ( !isdefined( self.pers ) || !isdefined( self.pers[ "killstreaks" ] ) )
	{
		return useable;
	}

	streaks = self.pers[ "killstreaks" ];

	for ( i = 0; i < 4; i++ )
	{
		if ( !isdefined( streaks[ i ] ) || !isdefined( streaks[ i ].available ) || !isdefined( streaks[ i ].streakname ) )
		{
			continue;
		}

		if ( i > 0 && isdefined( self.streaktype ) && self.streaktype == "specialist" )
		{
			continue;
		}

		if ( streaks[ i ].available )
		{
			useable[ useable.size ] = i;
		}
	}

	return useable;
}

bots_ks_think_loop( data )
{
	if ( !isdefined( data.dofastcontinue ) )
	{
		wait randomintrange( 1, 3 );
	}

	// NOT BW: the fast slot is consumed HERE - BW clears it only after its gates, so a gate failing on the way back from
	// the camp walk returned with the flag still set and the for( ;; ) of bots_ks_think spun without a yield
	fastslot = data.dofastcontinue;
	data.dofastcontinue = undefined;

	if ( !self bots_ks_can_use() )
	{
		return;
	}

	// BW: a crate / deployable marker still in hand -> throw it; a streak weapon in hand -> back to the last weapon
	curweap = self getcurrentweapon();

	if ( curweap == "" )
	{
		curweap = "none";
	}

	if ( issubstr( curweap, "airdrop_" ) || issubstr( curweap, "deployable_" ) )
	{
		self thread bots_ks_press_fire();
	}

	if ( self bots_ks_is_ks_weapon( curweap ) )
	{
		self bots_ks_change_weapon( self bots_ks_last_weapon() );
		return;
	}

	useable = self bots_ks_usable_slots();

	if ( isdefined( fastslot ) )
	{
		useable = [];
		useable[ 0 ] = fastslot;
	}

	if ( !useable.size )
	{
		return;
	}

	slot = useable[ randomint( useable.size ) ];
	streak = self.pers[ "killstreaks" ][ slot ].streakname;

	// BW (and the stock's own field): the slot the stock reads when it hands the streak weapon back
	self.killstreakindexweapon = slot;

	if ( !isdefined( self.bots_ks_seen[ streak ] ) )
	{
		self.bots_ks_seen[ streak ] = 1;
		self bots_ks_log( "earned " + streak );
	}

	// BW: level.ingraceperiod && deadlykillstreak( streakName ) -> not now
	if ( isdefined( level.ingraceperiod ) && level.ingraceperiod && isdefined( level.bots_ks_deadly[ streak ] ) )
	{
		return;
	}

	ksweap = bots_ks_weapon( streak );

	if ( ksweap == "" )
	{
		self bots_ks_log( "no weapon for " + streak );
		return;
	}

	lifeid = self.pers[ "killstreaks" ][ slot ].lifeid;

	if ( !isdefined( lifeid ) )
	{
		lifeid = -1;
	}

	if ( isdefined( level.bots_ks_ride[ streak ] ) || isdefined( level.bots_ks_carry[ streak ] ) )
	{
		if ( self bots_ks_in_laststand() )
		{
			return;
		}

		// BW: a ride streak earned this life, nothing else owning the bot, no camp spot within 128 -> walk to one
		// within 1024 first, then come straight back (dofastcontinue). BW compares with self.deaths; the stock writes
		// pers["deaths"] into lifeid when the streak is earned, so that is the number compared here
		deaths = -2;

		if ( isdefined( self.pers ) && isdefined( self.pers[ "deaths" ] ) )
		{
			deaths = self.pers[ "deaths" ];
		}

		if ( lifeid == deaths && isdefined( level.bots_ks_ride[ streak ] ) && data.campfails < 2 && !self bots_ks_has_goal() && !( isdefined( self.bots_lock_goal ) && self.bots_lock_goal ) && !self bots_ks_near_camp( BOTS_KS_CAMP_NEAR ) )
		{
			if ( self bots_ks_camp_first( data, slot, streak ) )
			{
				return;
			}
		}

		self.bots_ks_streak = streak;

		if ( isdefined( level.bots_ks_place[ streak ] ) )
		{
			self bots_ks_use_place( streak, ksweap );
		}
		else if ( streak == "predator_missile" )
		{
			self bots_ks_use_predator( streak, ksweap );
		}
		else if ( streak == "ac130" || streak == "remote_mortar" || streak == "osprey_gunner" )
		{
			self bots_ks_use_ride( streak, ksweap );
		}
		else if ( streak == "deployable_vest" )
		{
			self bots_ks_use_deployable( streak, ksweap );
		}
	}
	else
	{
		self.bots_ks_streak = streak;

		if ( isdefined( level.bots_ks_airdrop[ streak ] ) )
		{
			self bots_ks_use_airdrop( streak, ksweap );
		}
		else
		{
			self bots_ks_use_simple( streak, ksweap );
		}
	}

	self.bots_ks_streak = undefined;
}

// BW bot_killstreak_think_loop, the camp-first walk (SetScriptGoal( campSpot.origin, 16 ) + waittill_any_return)
bots_ks_camp_first( data, slot, streak )
{
	if ( !self bots_ks_objective_active() )
	{
		return 0;
	}

	near = self bots_ks_camps_within( BOTS_KS_CAMP_SEEK );
	wp = self bots_ks_pick( near );

	if ( !isdefined( wp ) )
	{
		return 0;
	}

	self bots_ks_log( "camp first " + streak + " node " + wp );
	goal = self maps\mp\bots_objective::bots_set_goal( level.waypoints[ wp ].origin, BOTS_KS_CAMP_GOAL_RADIUS );

	if ( !isdefined( goal ) )
	{
		return 0;
	}

	goal.kind = "killstreak";
	self.bots_ks_hold_goal = goal;
	ev = self bots_ks_wait_any_return( "new_goal", "goal", "bad_path" );

	if ( ev != "new_goal" )
	{
		self bots_ks_stop_moving( 0 );
	}

	// NOT BW: two unreachable camp spots in a row are enough - the streak is used from where the bot stands
	if ( ev == "bad_path" )
	{
		data.campfails++;
	}

	data.dofastcontinue = slot;
	return 1;
}

// BW bot_killstreak_think_loop, the placement branch: trace the spot ahead (sam_turret: straight up), stop, aim
// there, switch to the streak weapon (the stock gives the carried thing), 1 s, "place_<x>", 50 ms, "cancel_<x>", 0.5 s
bots_ks_use_place( streak, ksweap )
{
	if ( ( streak == "remote_uav" || streak == "remote_tank" ) && self bots_ks_air_full( 1 ) )
	{
		return;
	}

	if ( streak == "remote_uav" && ( ( isdefined( level.remote_uav ) && isdefined( level.remote_uav[ self.team ] ) ) || self bots_ks_littlebirds() >= 4 ) )
	{
		return;
	}

	info = level.bots_ks_place[ streak ];
	myeye = self geteye();
	angles = self getplayerangles();

	if ( info.up )
	{
		forwardtrace = bullettrace( myeye, myeye + ( 0, 0, info.ahead ), false, self );
	}
	else
	{
		forwardtrace = bullettrace( myeye, myeye + anglestoforward( angles ) * info.ahead, false, self );
	}

	pos = forwardtrace[ "position" ];

	// BW: a wall closer than the placement distance (skill > 3) -> not here
	if ( distancesquared( self.origin, pos ) < info.dist2 && self bots_ks_base() > 3 )
	{
		return;
	}

	self.bots_ks_last_try = gettime();
	self bots_ks_log( "call " + streak );
	self bots_ks_select_slot( streak );
	self bots_ks_stop_moving( 1 );
	self bots_ks_set_aim( pos );

	if ( !self bots_ks_change_weapon( ksweap ) )
	{
		self bots_ks_stop_moving( 0 );
		self bots_ks_clear_aim();
		return;
	}

	wait 1;
	self notify( info.not );
	wait 0.05;
	self notify( info.cancel );
	wait 0.5;

	self bots_ks_stop_moving( 0 );
	self bots_ks_clear_aim();
}

// BW: location = getKillstreakTargetLocation() (unused by the stock predator, BW keeps it for its event), stop,
// changeToWeapon, 3 s, go. The stock tryusepredatormissile launches at once and setusingremote( "remotemissile" ) -
// bots_ks_watch_remote() picks that up and steers (bots_ks_pred).
bots_ks_use_predator( streak, ksweap )
{
	location = self bots_ks_target_location();

	if ( !isdefined( location ) )
	{
		return;
	}

	self.bots_ks_last_try = gettime();
	self bots_ks_log( "call " + streak );
	self bots_ks_select_slot( streak );
	self bots_ks_stop_moving( 1 );
	self.bots_ks_rocket_before = bots_ks_rocket_keys();   // NOT BW: the missile registry before the launch (bots_ks_find_rocket)

	ok = self bots_ks_change_weapon( ksweap );

	if ( !ok )
	{
		self.bots_ks_rocket_before = undefined;
		self bots_ks_stop_moving( 0 );
		return;
	}

	wait 3;
	self bots_ks_stop_moving( 0 );
}

// BW bot_killstreak_think_loop: ac130 / remote_mortar / osprey_gunner - busy checks, the osprey needs a location
// and a direction, stop, changeToWeapon, 1 s, "confirm_location", 2 s
bots_ks_use_ride( streak, ksweap )
{
	if ( streak == "ac130" && ( isdefined( level.ac130player ) || ( isdefined( level.ac130inuse ) && level.ac130inuse ) ) )
	{
		return;
	}

	if ( streak == "remote_mortar" && isdefined( level.remote_mortar ) )
	{
		return;
	}

	location = undefined;
	directionyaw = undefined;

	if ( streak == "osprey_gunner" )
	{
		if ( isdefined( level.chopper ) || self bots_ks_air_full( 1 ) )
		{
			return;
		}

		location = self bots_ks_target_location();

		if ( !isdefined( location ) )
		{
			return;
		}

		directionyaw = randomint( 360 );
	}

	self.bots_ks_last_try = gettime();
	self bots_ks_log( "call " + streak );
	self bots_ks_select_slot( streak );
	self bots_ks_stop_moving( 1 );

	if ( self bots_ks_change_weapon( ksweap ) )
	{
		wait 1;

		// the stock _escortairdrop::selectdroplocation waits for it (airstrike.gsc-style location selection)
		if ( isdefined( location ) )
		{
			self notify( "confirm_location", location, directionyaw );
		}
	}

	wait 2;
	self bots_ks_stop_moving( 0 );
}

// BW: deployable_vest - a marker thrown like a grenade at the ground ahead (128), fire until "grenade_fire"
// (5 s), 2.5 s, "bot_check_box_think"
bots_ks_use_deployable( streak, ksweap )
{
	myeye = self geteye();
	angles = self getplayerangles();
	forwardtrace = bullettrace( myeye, myeye + anglestoforward( angles ) * 128, false, self );
	pos = forwardtrace[ "position" ];

	if ( distancesquared( self.origin, pos ) < BOTS_KS_WALL_DIST2 && self bots_ks_base() > 3 )
	{
		return;
	}

	self.bots_ks_last_try = gettime();
	self bots_ks_log( "call " + streak );
	self bots_ks_select_slot( streak );
	self bots_ks_stop_moving( 1 );
	self bots_ks_set_aim( pos );

	if ( !self bots_ks_change_weapon( ksweap ) )
	{
		self bots_ks_stop_moving( 0 );
		self bots_ks_clear_aim();
		return;
	}

	ret = self bots_ks_fire_until_thrown();
	self bots_ks_stop_moving( 0 );
	self bots_ks_clear_aim();

	if ( ret != "grenade_fire" )
	{
		return;
	}

	wait 2.5;
	self notify( "bot_check_box_think" );
}

// BW fire_current_weapon() + waittill_any_timeout( 5, "grenade_fire" ) + notify( "stop_firing_weapon" ):
// +attack pulsed every 0.1 s until the marker leaves the hand (or 5 s). Returns "grenade_fire" or "timeout".
bots_ks_fire_until_thrown()
{
	self thread bots_ks_fire_marker();
	ret = self bots_ks_wait_any_timeout( 5, "grenade_fire", undefined, undefined );
	self notify( "bots_ks_stop_firing" );
	setarchive( "botaction", self getentitynumber(), "-attack" );
	return ret;
}

// BW fire_current_weapon(): pulses until "stop_firing_weapon" (or the weapon changed)
bots_ks_fire_marker()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "weapon_change" );
	self endon( "bots_ks_stop_firing" );

	for ( ;; )
	{
		self thread bots_ks_press_fire();
		wait 0.1;
	}
}

// BW: the airdrop markers - open sky above me and above the spot ahead (256), the spot not on a wall closer than
// 96, stop, aim, throw the marker, 80 %: wait up to 15 s for the crate to land / a new goal
bots_ks_use_airdrop( streak, ksweap )
{
	if ( ( self bots_ks_littlebirds() >= 4 || ( isdefined( level.fauxvehiclecount ) && level.fauxvehiclecount >= 4 ) ) && !issubstr( tolower( streak ), "juggernaut" ) )
	{
		return;
	}

	if ( self bots_ks_air_full( 1 ) )
	{
		return;
	}

	if ( issubstr( tolower( streak ), "escort_airdrop" ) && isdefined( level.chopper ) )
	{
		return;
	}

	if ( !bullettracepassed( self.origin, self.origin + ( 0, 0, BOTS_KS_SKY ), false, self ) && self bots_ks_base() > 3 )
	{
		return;
	}

	myeye = self geteye();
	angles = self getplayerangles();
	forwardtrace = bullettrace( myeye, myeye + anglestoforward( angles ) * 256, false, self );
	pos = forwardtrace[ "position" ];

	if ( distancesquared( self.origin, pos ) < BOTS_KS_WALL_DIST2 && self bots_ks_base() > 3 )
	{
		return;
	}

	if ( !bullettracepassed( pos, pos + ( 0, 0, BOTS_KS_SKY ), false, self ) && self bots_ks_base() > 3 )
	{
		return;
	}

	self.bots_ks_last_try = gettime();
	self bots_ks_log( "call " + streak );
	self bots_ks_select_slot( streak );
	self bots_ks_stop_moving( 1 );
	self bots_ks_set_aim( pos );

	if ( !self bots_ks_change_weapon( ksweap ) )
	{
		self bots_ks_stop_moving( 0 );
		self bots_ks_clear_aim();
		return;
	}

	ret = self bots_ks_fire_until_thrown();

	if ( ret == "timeout" )
	{
		self bots_ks_stop_moving( 0 );
		self bots_ks_clear_aim();
		return;
	}

	// BW: stand by for the crate so bots_ks_crate_think can take it (its "crate_physics_done")
	if ( randomint( 100 ) < 80 && !self bots_ks_has_goal() && !( isdefined( self.bots_lock_goal ) && self.bots_lock_goal ) )
	{
		self bots_ks_wait_any_timeout( 15, "crate_physics_done", "new_goal", undefined );
	}

	self bots_ks_stop_moving( 0 );
	self bots_ks_clear_aim();
}

// BW: everything else - the stock's own busy rules (nuke inbound, a uav / counter uav / emp already running for the
// team, the airspace for the helicopters), a location + direction for littlebird_flock / stealth_airstrike /
// precision_airstrike, stop, changeToWeapon, 1 s, "confirm_location" (1 s frozen), stop
// Select the streak slot through the stock code path. A human selects with the action-slot keys
// (shufflekillstreaksup/down -> giveselectedkillstreakitem) or gets the highest-cost available one at
// spawn (giveownedkillstreakitem); both set self.killstreakindexweapon and give the streak weapon.
// A bot never presses those keys, so killstreakindexweapon stayed undefined and the stock
// killstreakusewaiter skipped every weapon_change ("if (!isdefined(self.killstreakindexweapon)) continue").
bots_ks_select_slot( streak )
{
	if ( !isdefined( self.pers ) || !isdefined( self.pers[ "killstreaks" ] ) )
	{
		return;
	}

	// the slot that holds this streak
	slot = -1;
	for ( i = 0; i < 4 && i < self.pers[ "killstreaks" ].size; i++ )
	{
		if ( isdefined( self.pers[ "killstreaks" ][ i ] ) && isdefined( self.pers[ "killstreaks" ][ i ].streakname ) && self.pers[ "killstreaks" ][ i ].streakname == streak )
		{
			slot = i;
		}
	}

	self bots_ks_log( "select-want " + streak + " slot=" + slot + " idx=" + ( isdefined( self.killstreakindexweapon ) ? self.killstreakindexweapon : "?" ) + " names=" + ( isdefined( self.pers[ "killstreaks" ][ 0 ] ) && isdefined( self.pers[ "killstreaks" ][ 0 ].streakname ) ? self.pers[ "killstreaks" ][ 0 ].streakname : "-" ) + "," + ( isdefined( self.pers[ "killstreaks" ][ 1 ] ) && isdefined( self.pers[ "killstreaks" ][ 1 ].streakname ) ? self.pers[ "killstreaks" ][ 1 ].streakname : "-" ) + "," + ( isdefined( self.pers[ "killstreaks" ][ 2 ] ) && isdefined( self.pers[ "killstreaks" ][ 2 ].streakname ) ? self.pers[ "killstreaks" ][ 2 ].streakname : "-" ) + " avail0=" + ( isdefined( self.pers[ "killstreaks" ][ 0 ] ) && isdefined( self.pers[ "killstreaks" ][ 0 ].available ) ? self.pers[ "killstreaks" ][ 0 ].available : "?" ) );

	if ( slot < 0 )
	{
		return;
	}

	if ( isdefined( self.killstreakindexweapon ) && self.killstreakindexweapon == slot )
	{
		return;   // already selected
	}

	// shuffle (stock shufflekillstreaksup) until the wanted slot is selected; it gives the item each step
	tries = 0;
	while ( ( !isdefined( self.killstreakindexweapon ) || self.killstreakindexweapon != slot ) && tries < 6 )
	{
		tries++;
		self maps\mp\killstreaks\_killstreaks::shufflekillstreaksup();
	}

	self bots_ks_log( "select " + streak + " slot=" + slot + " idx=" + ( isdefined( self.killstreakindexweapon ) ? self.killstreakindexweapon : "?" ) + " tries=" + tries );
}

bots_ks_use_simple( streak, ksweap )
{
	base = self bots_ks_base();

	if ( streak == "nuke" && isdefined( level.nukeincoming ) )
	{
		return;
	}

	otherteam = undefined;

	if ( isdefined( level.otherteam ) && isdefined( self.team ) )
	{
		otherteam = level.otherteam[ self.team ];
	}

	if ( streak == "counter_uav" && base > 3 )
	{
		if ( ( level.teambased && isdefined( level.activecounteruavs ) && isdefined( level.activecounteruavs[ self.team ] ) && level.activecounteruavs[ self.team ] ) || ( !level.teambased && isdefined( level.activecounteruavs ) && isdefined( level.activecounteruavs[ self getguid() ] ) && level.activecounteruavs[ self getguid() ] ) )
		{
			return;
		}
	}

	if ( ( streak == "uav" || streak == "uav_support" || streak == "triple_uav" ) && base > 3 )
	{
		if ( level.teambased )
		{
			if ( isdefined( level.activeuavs ) && isdefined( level.activeuavs[ self.team ] ) && level.activeuavs[ self.team ] )
			{
				return;
			}

			if ( isdefined( otherteam ) && isdefined( level.activecounteruavs ) && isdefined( level.activecounteruavs[ otherteam ] ) && level.activecounteruavs[ otherteam ] )
			{
				return;
			}
		}
		else if ( ( isdefined( level.activeuavs ) && isdefined( level.activeuavs[ self getguid() ] ) && level.activeuavs[ self getguid() ] ) || ( isdefined( self.isradarblocked ) && self.isradarblocked ) )
		{
			return;
		}
	}

	if ( streak == "emp" && base > 3 )
	{
		if ( ( level.teambased && isdefined( level.teamemped ) && isdefined( otherteam ) && isdefined( level.teamemped[ otherteam ] ) && level.teamemped[ otherteam ] ) || ( !level.teambased && isdefined( level.empplayer ) ) )
		{
			return;
		}
	}

	if ( streak == "littlebird_flock" || streak == "helicopter" || streak == "helicopter_flares" || streak == "littlebird_support" )
	{
		num = 1;

		if ( streak == "littlebird_flock" )
		{
			num = 5;
		}

		if ( self bots_ks_air_full( num ) )
		{
			return;
		}

		if ( streak == "helicopter" && isdefined( level.chopper ) )
		{
			return;
		}

		if ( streak == "littlebird_support" && isdefined( level.littlebirdguard ) )
		{
			return;
		}
	}

	location = undefined;
	directionyaw = undefined;

	if ( isdefined( level.bots_ks_location[ streak ] ) )
	{
		location = self bots_ks_target_location();

		if ( !isdefined( location ) )
		{
			return;
		}

		directionyaw = randomint( 360 );
	}

	self.bots_ks_last_try = gettime();
	self bots_ks_log( "call " + streak );
	self bots_ks_select_slot( streak );
	self bots_ks_stop_moving( 1 );

	// TEMP ksdbg: the uav is the control (a plain streak, no ride gates) - its first 3 calls only
	if ( streak == "uav" )
	{
		if ( !isdefined( level.bots_ks_dbg_n_uav ) )
		{
			level.bots_ks_dbg_n_uav = 0;
		}

		if ( level.bots_ks_dbg_n_uav < 3 )
		{
			level.bots_ks_dbg_n_uav++;
			self bots_ks_dbg( streak, ksweap, self.killstreakindexweapon );
		}
	}

	if ( self bots_ks_change_weapon( ksweap ) )
	{
		wait 1;

		if ( isdefined( location ) )
		{
			// BW BotFreezeControls( true ): the stand-here goal above already parks the patrol
			self notify( "confirm_location", location, directionyaw );
			wait 1;
		}
	}

	self bots_ks_stop_moving( 0 );
}

// ----------------------------------------------------------------------------------------------
//  TEMPORARY ksdbg PROBE (diagnostics for the predator use; deleted or shrunk once the cause is known).
//  One synchronous dbg0 line BEFORE the weapon switch, then threads: the engine notifies weapon_change /
//  weapon_switch_started and the stock's using_remote / stopped_using_remote with their ms offset from the
//  switch; the gates of the stock killstreakusepressed() one frame after weapon_change( ksweap ) (the moment
//  the stock killstreakusewaiter runs it); usingremote transitions (50 ms poll, a line per CHANGE only);
//  fixed samples at +0.2 / 1 / 2 / 4 / 6 s.
// ----------------------------------------------------------------------------------------------

bots_ks_dbg( streak, ksweap, slot )
{
	avail = "?";

	if ( isdefined( self.pers ) && isdefined( self.pers[ "killstreaks" ] ) && isdefined( self.pers[ "killstreaks" ][ slot ] ) && isdefined( self.pers[ "killstreaks" ][ slot ].available ) )
	{
		avail = self.pers[ "killstreaks" ][ slot ].available;
	}

	// isitemunlocked / common_scripts\utility::isweaponenabled() (a method, called without self here) took the
	// process down right after 'call uav' (smoke ksdbg2: EXIT TerminateProcess(self) code=1) - left out.
	self bots_ks_log( "dbg0 " + streak + " w=" + ksweap + " cur=" + self getcurrentweapon() + " has=" + self hasweapon( ksweap ) + " ground=" + ( self isonground() ) + " idx=" + self.killstreakindexweapon + " avail=" + avail );
	self thread bots_ks_dbg_probe( streak, ksweap, slot, gettime() );
}

bots_ks_dbg_probe( streak, ksweap, slot, t0 )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	box = spawnstruct();
	self thread bots_ks_dbg_ev( box, "weapon_change", t0, ksweap );
	self thread bots_ks_dbg_ev( box, "weapon_switch_started", t0, ksweap );
	self thread bots_ks_dbg_ev( box, "using_remote", t0, ksweap );
	self thread bots_ks_dbg_ev( box, "stopped_using_remote", t0, ksweap );
	self thread bots_ks_dbg_remote( box, t0 );

	wait 0.2;
	self bots_ks_log( "dbg +200ms cur=" + self getcurrentweapon() + " ground=" + ( self isonground() ) );
	wait 0.8;
	self bots_ks_log( "dbg +1s cur=" + self getcurrentweapon() + " remote=" + isdefined( self.usingremote ) + " avail=" + self bots_ks_dbg_avail( slot ) + " rockets=" + bots_ks_dbg_rockets() );
	wait 1;
	self bots_ks_log( "dbg +2s cur=" + self getcurrentweapon() + " remote=" + isdefined( self.usingremote ) + " avail=" + self bots_ks_dbg_avail( slot ) + " rockets=" + bots_ks_dbg_rockets() );
	wait 2;
	self bots_ks_log( "dbg +4s cur=" + self getcurrentweapon() + " remote=" + isdefined( self.usingremote ) + " avail=" + self bots_ks_dbg_avail( slot ) + " rockets=" + bots_ks_dbg_rockets() );
	wait 2;
	self bots_ks_log( "dbg +6s cur=" + self getcurrentweapon() + " remote=" + isdefined( self.usingremote ) + " avail=" + self bots_ks_dbg_avail( slot ) + " rockets=" + bots_ks_dbg_rockets() );
	box notify( "die" );
}

bots_ks_dbg_ev( box, ev, t0, ksweap )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	box endon( "die" );

	for ( ;; )
	{
		self waittill( ev, w );

		if ( !isdefined( w ) )
		{
			w = "-";
		}

		self bots_ks_log( "dbg ev +" + ( gettime() - t0 ) + "ms " + ev + " " + w );

		if ( ev == "weapon_change" && w == ksweap )
		{
			// the stock killstreakusewaiter: waittillframeend, then killstreakusepressed() reads its gates
			waittillframeend;
			self bots_ks_dbg_gates( t0 );
		}
	}
}

bots_ks_dbg_gates( t0 )
{
	emp = 0;

	if ( level.teambased && isdefined( level.teamemped ) && isdefined( self.team ) && isdefined( level.teamemped[ self.team ] ) )
	{
		emp = level.teamemped[ self.team ];
	}

	last = 0;

	if ( isdefined( self.laststand ) && self.laststand )
	{
		last = 1;
	}

	nuked = 0;

	if ( isdefined( self.nuked ) && self.nuked )
	{
		nuked = 1;
	}

	self bots_ks_log( "dbg gates +" + ( gettime() - t0 ) + "ms alive=" + isalive( self ) + " ground=" + ( self isonground() ) + " turret=" + ( self isusingturret() ) + " remote=" + isdefined( self.usingremote ) + " sel=" + isdefined( self.selectinglocation ) + " last=" + last + " emp=" + emp + " nuked=" + nuked + " civ=" + isdefined( level.civilianjetflyby ) + " ladder=" + ( self isonladder() ) + " mantle=" + ( self ismantling() ) + " changing=" + isdefined( self.changingweapon ) + " cur=" + self getcurrentweapon() + " idx=" + self.killstreakindexweapon );
}

bots_ks_dbg_remote( box, t0 )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	box endon( "die" );

	last = -1;

	for ( ;; )
	{
		cur = isdefined( self.usingremote );

		if ( cur != last )
		{
			last = cur;
			name = "";

			if ( cur )
			{
				name = " " + self.usingremote;
			}

			self bots_ks_log( "dbg remote +" + ( gettime() - t0 ) + "ms " + cur + name );
		}

		wait 0.05;
	}
}

bots_ks_dbg_avail( slot )
{
	if ( isdefined( self.pers ) && isdefined( self.pers[ "killstreaks" ] ) && isdefined( self.pers[ "killstreaks" ][ slot ] ) && isdefined( self.pers[ "killstreaks" ][ slot ].available ) )
	{
		return self.pers[ "killstreaks" ][ slot ].available;
	}

	return "?";
}

bots_ks_dbg_rockets()
{
	if ( !isdefined( level.rockets ) )
	{
		return "undef";
	}

	keys = getarraykeys( level.rockets );
	n = 0;

	for ( i = 0; i < keys.size; i++ )
	{
		if ( isdefined( level.rockets[ keys[ i ] ] ) )
		{
			n++;
		}
	}

	return "" + n + "/" + keys.size;
}

// ----------------------------------------------------------------------------------------------
//  REMOTE CONTROL - BW watchUsingRemote() and the per-remote users
// ----------------------------------------------------------------------------------------------

// BW watchUsingRemote(): every second, if the bot is in a remote, run the matching user until the stock ends it
bots_ks_watch_remote()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( ;; )
	{
		wait 1;

		if ( !isreallyalive( self ) )
		{
			return;
		}

		if ( !self bots_ks_is_remote() )
		{
			continue;
		}

		kind = self bots_ks_remote_kind();
		self.bots_ks_kind = kind;

		if ( kind == "none" )
		{
			continue;
		}

		if ( !getdvarint( "bots_play_remote" ) )
		{
			continue;
		}

		self.bots_ks_streak = kind;
		self bots_ks_log( "remote " + kind );

		if ( kind == "predator" )
		{
			self bots_ks_pred();
		}
		else if ( kind == "ac130" )
		{
			self thread bots_ks_ac130_cycle();
			self bots_ks_gunner( "ac130" );
		}
		else if ( kind == "chopper" )
		{
			self bots_ks_gunner( "chopper" );
		}
		else if ( kind == "mortar" )
		{
			self bots_ks_gunner( "mortar" );
		}
		else if ( kind == "tank" )
		{
			self thread bots_ks_tank_rocket();
			self bots_ks_gunner( "tank" );
		}
		else if ( kind == "uav" )
		{
			self bots_ks_remote_uav();
		}
		else if ( kind == "turret" )
		{
			self bots_ks_gunner( "turret" );
		}

		self.bots_ks_kind = "none";
		self.bots_ks_streak = undefined;
		self notify( "kill_goal" );   // BW: the walk re-plans
		self bots_ks_log( "remote " + kind + " ended" );
	}
}

// BW watchUsingRemote's conditions, in its order: chopper gunner (heli_remote_mp, also the osprey: the stock sets
// level.chopper.gunner for both), ac130, mortar, tank, remote uav, remote turret; the predator by self.usingremote.
// NOT BW: self.usingremote's own names as a fallback where the stock's entity fields are not what BW expected
bots_ks_remote_kind()
{
	if ( isdefined( level.chopper ) && isdefined( level.chopper.gunner ) && level.chopper.gunner == self )
	{
		return "chopper";
	}

	if ( self bots_ks_using( "helicopter_minigun" ) || self bots_ks_using( "helicopter_mk19" ) || self bots_ks_using( "osprey_gunner" ) )
	{
		return "chopper";
	}

	if ( isdefined( level.ac130player ) && level.ac130player == self )
	{
		return "ac130";
	}

	if ( ( isdefined( level.remote_mortar ) && isdefined( level.remote_mortar.owner ) && level.remote_mortar.owner == self ) || self bots_ks_using( "remote_mortar" ) )
	{
		return "mortar";
	}

	if ( ( isdefined( self.using_remote_tank ) && self.using_remote_tank ) || self bots_ks_using( "remote_tank" ) )
	{
		return "tank";
	}

	if ( isdefined( self.remoteuav ) || self bots_ks_using( "remote_uav" ) )
	{
		return "uav";
	}

	if ( ( isdefined( self.using_remote_turret ) && self.using_remote_turret ) || self bots_ks_using( "mg_turret" ) )
	{
		return "turret";
	}

	if ( self bots_ks_using( "remotemissile" ) )
	{
		return "predator";
	}

	return "none";
}

// NOT BW: maps\mp\_utility::getremotename() - the stock's self.usingremote
bots_ks_using( name )
{
	return ( isdefined( self.usingremote ) && self.usingremote == name );
}

bots_ks_gunner_active( kind )
{
	if ( kind == "chopper" )
	{
		return ( isdefined( level.chopper ) && isdefined( level.chopper.gunner ) && level.chopper.gunner == self );
	}

	if ( kind == "ac130" )
	{
		return ( isdefined( level.ac130player ) && level.ac130player == self );
	}

	if ( kind == "mortar" )
	{
		return ( isdefined( level.remote_mortar ) && isdefined( level.remote_mortar.owner ) && level.remote_mortar.owner == self );
	}

	if ( kind == "tank" )
	{
		return ( isdefined( self.using_remote_tank ) && self.using_remote_tank );
	}

	if ( kind == "turret" )
	{
		return ( isdefined( self.using_remote_turret ) && self.using_remote_turret );
	}

	if ( kind == "uav" )
	{
		return isdefined( self.remoteuav );
	}

	return 0;
}

// the gun the stock links the view to (BW aims from the bot's own eye; bots_ks_gunner_steer 1 = NOT BW, from here):
// the stock's playerlinkweaponviewtodelta tag - _ac130::attachplayer (level.ac130), _helicopter::heliride and
// _escortairdrop::ridegunner (the chopper), _remotemortar::remoteride - else the thing's origin, else the bot's eye
bots_ks_gunner_eye( kind )
{
	ent = undefined;

	if ( kind == "ac130" && isdefined( level.ac130 ) )
	{
		ent = level.ac130;
	}
	else if ( kind == "chopper" && isdefined( level.chopper ) )
	{
		ent = level.chopper;
	}
	else if ( kind == "mortar" && isdefined( level.remote_mortar ) )
	{
		ent = level.remote_mortar;
	}
	else
	{
		ent = self bots_ks_gunner_veh( kind );
	}

	if ( !isdefined( ent ) )
	{
		return self geteye();
	}

	if ( kind == "tank" || kind == "turret" )
	{
		return ent.origin;
	}

	return ent gettagorigin( "tag_player" );
}

// BW watchUsingPred / the aim loop's vehEnt: the entity the stock links the view to, to ignore in the traces
bots_ks_gunner_veh( kind )
{
	if ( kind == "ac130" )
	{
		if ( isdefined( level.ac130 ) && isdefined( level.ac130.planemodel ) )
		{
			return level.ac130.planemodel;
		}

		if ( isdefined( level.ac130 ) )
		{
			return level.ac130;
		}

		return undefined;
	}

	if ( kind == "chopper" )
	{
		if ( isdefined( level.chopper ) )
		{
			return level.chopper;
		}

		return undefined;
	}

	if ( kind == "mortar" )
	{
		if ( isdefined( level.remote_mortar ) )
		{
			return level.remote_mortar;
		}

		return undefined;
	}

	if ( kind == "turret" )
	{
		if ( isdefined( self.remoteturretlist ) && isdefined( self.remoteturretlist[ 0 ] ) )
		{
			return self.remoteturretlist[ 0 ];
		}

		return undefined;
	}

	if ( kind == "tank" )
	{
		return self bots_ks_my_tank();
	}

	return undefined;
}

// BW watchUsingTank: level.ugvs[...] with .owner == self
bots_ks_my_tank()
{
	if ( isdefined( self.bots_ks_tank ) && isdefined( self.bots_ks_tank.owner ) && self.bots_ks_tank.owner == self )
	{
		return self.bots_ks_tank;
	}

	if ( !isdefined( level.ugvs ) )
	{
		return undefined;
	}

	keys = getarraykeys( level.ugvs );

	for ( i = keys.size - 1; i >= 0; i-- )
	{
		tank = level.ugvs[ keys[ i ] ];

		if ( isdefined( tank ) && isdefined( tank.owner ) && tank.owner == self )
		{
			self.bots_ks_tank = tank;
			return tank;
		}
	}

	return undefined;
}

// BW getRemoteAngleSpeed( len ): the per-tick turn value 0..127 for a remaining angle `len`, by skill base
bots_ks_remote_angle_speed( len )
{
	furthest = 10.0;
	max_speed = BOTS_KS_SPEED_MAX;

	switch ( self bots_ks_base() )
	{
		case 1:
			furthest = 5.0;
			max_speed = 20;
			break;

		case 2:
			furthest = 6.0;
			max_speed = 35;
			break;

		case 3:
			furthest = 7.0;
			max_speed = 55;
			break;

		case 4:
			furthest = 8.0;
			max_speed = 65;
			break;

		case 5:
			furthest = 9.0;
			max_speed = 75;
			break;

		case 6:
			furthest = 10.0;
			max_speed = 100;
			break;

		case 7:
			furthest = 15.0;
			max_speed = 127;
			break;
	}

	if ( len >= furthest )
	{
		return max_speed;
	}

	if ( len <= 0.0 )
	{
		return 0;
	}

	return int( ( len / furthest ) * max_speed + 0.5 );
}

// BW getRemoteBoostTime(): ms after the launch before the missile's boost (+attack once)
bots_ks_remote_boost_time()
{
	switch ( self bots_ks_base() )
	{
		case 1:
			return 99999;

		case 2:
			return 15000;

		case 3:
			return 10000;

		case 4:
			return 5000;

		case 5:
			return 2500;

		case 6:
			return 1000;

		case 7:
			return 500;
	}

	return 500;
}

// ONE 50 ms step of BW watchUsingPred's steering, in view angles: turn the view from where it points toward
// `to`, seen from `eye`, by getRemoteAngleSpeed (0..127 -> BOTS_KS_REMOTE_MAX_DEG degrees at 127). Returns 1 when
// the view reached the direction this step. NOT BW: setplayerangles() after waittillframeend = the frame's last write.
bots_ks_steer( eye, to, maxdeg )
{
	want = vectortoangles( to - eye );
	cur = self getplayerangles();
	dp = bots_ks_clamp180( want[ 0 ] - cur[ 0 ] );
	dy = bots_ks_clamp180( want[ 1 ] - cur[ 1 ] );
	len = sqrt( dp * dp + dy * dy );

	if ( len < 0.5 )
	{
		return 1;
	}

	speed = self bots_ks_remote_angle_speed( len );
	step = ( speed / 127.0 ) * maxdeg;

	if ( step > len )
	{
		step = len;
	}

	np = cur[ 0 ] + dp / len * step;
	ny = cur[ 1 ] + dy / len * step;
	waittillframeend;
	self setplayerangles( ( bots_ks_clamp_pitch( bots_ks_clamp180( np ) ), bots_ks_clamp180( ny ), 0 ) );
	return ( len <= step );
}

// BW watchUsingPred's target loop: every enemy that is alive, not blindeye, in the `mincone` cone of `angles` seen
// from `eye` (trace ignoring `ignore`); best cone, or the nearest one (wantNearest)
bots_ks_pick_target( eye, angles, mincone, ignore, wantnearest )
{
	best = undefined;
	bestv = 2147483647;

	if ( !wantnearest )
	{
		bestv = -1;
	}

	for ( i = level.players.size - 1; i >= 0; i-- )
	{
		player = level.players[ i ];

		if ( !isdefined( player ) || !isdefined( player.team ) )
		{
			continue;
		}

		if ( player == self || ( level.teambased && self.team == player.team ) )
		{
			continue;
		}

		if ( player.sessionstate != "playing" || !isreallyalive( player ) )
		{
			continue;
		}

		// NOT BW (dev mode): never steer at a human
		if ( !level.bots_vs_humans && !self bots_ks_is_bot( player ) )
		{
			continue;
		}

		if ( player maps\mp\_utility::_hasperk( "specialty_blindeye" ) )
		{
			continue;
		}

		if ( !bullettracepassed( eye, player.origin + ( 0, 0, 25 ), false, ignore ) )
		{
			continue;
		}

		if ( wantnearest )
		{
			v = distancesquared( eye, player.origin );

			if ( v < bestv )
			{
				bestv = v;
				best = player;
			}
		}
		else
		{
			v = self bots_ks_conedot( player.origin, eye, angles );

			if ( v < mincone )
			{
				continue;
			}

			if ( isdefined( best ) && v < bestv )
			{
				continue;
			}

			best = player;
			bestv = v;
		}
	}

	return best;
}

// NOT BW: the bot's missile = the first level.rockets entry that is NOT in the snapshot taken when the predator use
// started (bots_ks_use_predator -> bots_ks_rocket_keys, self.bots_ks_rocket_before) and that no bot has claimed
// (the stock _remotemissile::rocket_cleanupondeath registers it). Without a snapshot (a predator from a crate) one
// is taken here - the watcher polls every second, so that one may already contain the bot's own missile.
bots_ks_rocket_keys()
{
	keys = [];

	if ( isdefined( level.rockets ) )
	{
		all = getarraykeys( level.rockets );

		for ( i = 0; i < all.size; i++ )
		{
			if ( isdefined( level.rockets[ all[ i ] ] ) )
			{
				keys[ all[ i ] ] = 1;
			}
		}
	}

	return keys;
}

bots_ks_find_rocket()
{
	before = self.bots_ks_rocket_before;
	self.bots_ks_rocket_before = undefined;

	if ( !isdefined( before ) )
	{
		before = bots_ks_rocket_keys();
	}

	end = gettime() + BOTS_KS_ROCKET_WAIT_S * 1000;

	while ( gettime() < end && isdefined( self.usingremote ) && self.usingremote == "remotemissile" )
	{
		if ( isdefined( level.rockets ) )
		{
			keys = getarraykeys( level.rockets );

			for ( i = keys.size - 1; i >= 0; i-- )
			{
				r = level.rockets[ keys[ i ] ];

				if ( !isdefined( r ) || isdefined( r.bots_ks_owner ) || isdefined( before[ keys[ i ] ] ) )
				{
					continue;
				}

				r.bots_ks_owner = self;
				return r;
			}
		}

		wait BOTS_KS_TICK;
	}

	return undefined;
}

// The drone ride of dist/custom_scripts/maps/mp/killstreaks/_adv_predator.gsc (the predator override on this
// server when installed): the stock waits for attackbuttonpressed() to launch the missile - feed it +attack until
// the ride ends. NOT BW.
bots_ks_adv_ride()
{
	self endon( "death" );
	self endon( "disconnect" );

	limit = 15;

	if ( isdefined( level.adv_predator_duration ) )
	{
		limit = level.adv_predator_duration;
	}

	end = gettime() + int( ( limit + 2 ) * 1000 );
	slot = self getentitynumber();
	self bots_ks_log( "drone ride" );

	while ( isdefined( level.adv_predator_owner ) && level.adv_predator_owner == self && gettime() < end )
	{
		setarchive( "botaction", slot, "+attack" );
		wait BOTS_KS_TICK;
		setarchive( "botaction", slot, "-attack" );
		wait BOTS_KS_TICK;
	}

	setarchive( "botaction", slot, "-attack" );
}

// BW watchUsingPred(): while the missile lives - pick the target (cone 0.75 of the missile's own angles, trace from
// the missile), boost it once after getRemoteBoostTime, steer at the target unless it is on it or closer than 256
bots_ks_pred()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	if ( isdefined( level.adv_predator_owner ) && level.adv_predator_owner == self )
	{
		self bots_ks_adv_ride();
	}

	rocket = self bots_ks_find_rocket();

	if ( !isdefined( rocket ) )
	{
		self bots_ks_log( "missile not found" );
		return;
	}

	self.bots_ks_rocket = rocket;
	self bots_ks_log( "missile steer" );

	// the loop in its own thread: the missile's "death" ends it (BW: self.rocket endon "death"), this one waits the same
	// notify so the end gets its log line (a thread killed by an endon cannot log)
	self thread bots_ks_pred_loop( rocket, gettime() );
	rocket waittill( "death" );

	self.bots_ks_rocket = undefined;
	setarchive( "botaction", self getentitynumber(), "-attack" );
	self bots_ks_log( "missile ended" );
}

// BW watchUsingPred(): while the missile lives - pick the target (cone 0.75 of the missile's own angles, trace from
// the missile), boost it once after getRemoteBoostTime, steer at the target unless it is on it or closer than 256
bots_ks_pred_loop( rocket, start )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	rocket endon( "death" );

	pressed = false;

	while ( isdefined( rocket ) )
	{
		myeye = rocket.origin;
		myangles = rocket.angles;
		target = self bots_ks_pick_target( myeye, myangles, BOTS_KS_TARGET_CONE, rocket, 0 );

		if ( isdefined( target ) )
		{
			if ( !pressed && gettime() - start > self bots_ks_remote_boost_time() )
			{
				pressed = true;
				self thread bots_ks_tap_fire();   // BW: pressFire() once = the boost
				self bots_ks_log( "missile boost" );
			}

			if ( self bots_ks_conedot( target.origin, myeye, myangles ) < BOTS_KS_HIT_CONE && distancesquared( target.origin, myeye ) > BOTS_KS_NEAR_DIST2 )
			{
				self bots_ks_steer( myeye, target.origin, BOTS_KS_REMOTE_MAX_DEG );
			}
		}

		wait BOTS_KS_TICK;
	}
}

// BW watchUsingMinigun / watchAc130Weapon / watchUsingMortar / watchUsingTank / watchUsingTurret: while the stock
// keeps the bot in that remote - the stock weapon in hand (the ac130 cycle thread owns the ac130's), a target in
// sight -> fire. NOT BW (bots_ks_gunner_steer 1): steer the view at the target from the gun's eye and fire when it
// is on it; 0 = BW, fire whenever a target exists (the aim layer's turn then owns the view).
bots_ks_gunner( kind )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	info = level.bots_ks_gun[ kind ];
	slot = self getentitynumber();
	steer = getdvarint( "bots_ks_gunner_steer" );

	while ( self bots_ks_gunner_active( kind ) )
	{
		curweap = self getcurrentweapon();

		if ( kind == "ac130" )
		{
			if ( curweap != "ac130_105mm_mp" && curweap != "ac130_40mm_mp" && curweap != "ac130_25mm_mp" )
			{
				self bots_ks_switch( info.weapon );
			}
		}
		else if ( curweap != info.weapon )
		{
			self bots_ks_switch( info.weapon );
		}

		eye = self bots_ks_gunner_eye( kind );
		target = self bots_ks_pick_target( eye, self getplayerangles(), 0, self bots_ks_gunner_veh( kind ), 1 );
		fire = 0;

		if ( isdefined( target ) )
		{
			if ( steer )
			{
				self bots_ks_steer( eye, target.origin + ( 0, 0, 20 ), BOTS_KS_REMOTE_MAX_DEG );

				if ( self bots_ks_conedot( target.origin + ( 0, 0, 20 ), eye, self getplayerangles() ) >= BOTS_KS_GUN_FIRE_DOT )
				{
					fire = 1;
				}
			}
			else
			{
				fire = 1;
			}
		}

		// semi guns need the edge: a pulse per tick; autos hold the trigger
		if ( fire && info.semi )
		{
			self.bots_ks_pulse = 1 - self.bots_ks_pulse;

			if ( self.bots_ks_pulse )
			{
				setarchive( "botaction", slot, "+attack" );
			}
			else
			{
				setarchive( "botaction", slot, "-attack" );
			}
		}
		else if ( fire )
		{
			if ( !self.bots_ks_firing )
			{
				self.bots_ks_firing = 1;
				setarchive( "botaction", slot, "+attack" );
			}
		}
		else if ( self.bots_ks_firing || self.bots_ks_pulse )
		{
			self.bots_ks_firing = 0;
			self.bots_ks_pulse = 0;
			setarchive( "botaction", slot, "-attack" );
		}

		wait BOTS_KS_TICK;
	}

	self.bots_ks_firing = 0;
	self.bots_ks_pulse = 0;
	setarchive( "botaction", slot, "-attack" );
}

// BW watchUsingAc130(): 105 mm 1-2 s, 40 mm 2-3 s, 25 mm 3-4 s, again
bots_ks_ac130_cycle()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self endon( "ac130player_removed" );

	while ( isdefined( level.ac130player ) && level.ac130player == self )
	{
		self bots_ks_switch( "ac130_105mm_mp" );
		wait 1 + randomint( 2 );
		self bots_ks_switch( "ac130_40mm_mp" );
		wait 2 + randomint( 2 );
		self bots_ks_switch( "ac130_25mm_mp" );
		wait 3 + randomint( 2 );
	}
}

// BW watchUsingUav(): the remote UAV (uav_remote_mp), tag the locked target through the stock's notify; NOT BW:
// steered at the nearest enemy like the missile, seen from the UAV's own tag (BW's aim loop does that with eyePos)
bots_ks_remote_uav()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	uav = self.remoteuav;
	uav endon( "end_remote" );

	while ( isdefined( self.remoteuav ) )
	{
		if ( self getcurrentweapon() != "uav_remote_mp" )
		{
			self bots_ks_switch( "uav_remote_mp" );
		}

		if ( isdefined( self.lockedtarget ) )
		{
			self notify( "remoteUAV_tag" );
		}

		eye = uav gettagorigin( "tag_origin" );
		target = self bots_ks_pick_target( eye, self getplayerangles(), 0, uav, 1 );

		if ( isdefined( target ) )
		{
			self bots_ks_steer( eye, target.origin + ( 0, 0, 20 ), BOTS_KS_REMOTE_MAX_DEG );
		}

		wait BOTS_KS_TICK;
	}
}

// BW useTankRocket( tank ): every 3.5 s with a target -> pressfrag() (the tank's missiles)
bots_ks_tank_rocket()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	slot = self getentitynumber();

	while ( isdefined( self.using_remote_tank ) && self.using_remote_tank )
	{
		wait 3.5;

		if ( self bots_ks_has_target() )
		{
			setarchive( "botaction", slot, "+frag" );
			wait BOTS_KS_HOLD_S;
			setarchive( "botaction", slot, "-frag" );
		}
	}
}

// bots.gsc's target (BW self.bot.target): { entity, origin, last_seen }
bots_ks_has_target()
{
	if ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) )
	{
		return 0;
	}

	return isreallyalive( self.bot_target.entity );
}

// BW bot_watch_use_remote_turret(): every 5 s, with a placed remote turret of ours and nothing else to do, +use for 3.5 s
// (the stock _remoteturret waits 0.75 s of usebuttonpressed to hand over the laptop)
bots_ks_use_remote_turret_watch()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( ;; )
	{
		wait BOTS_KS_TURRET_POLL_S;

		if ( !self bots_ks_can_use() )
		{
			continue;
		}

		if ( !isdefined( self.remoteturretlist ) || !isdefined( self.remoteturretlist[ 0 ] ) )
		{
			continue;
		}

		self thread bots_ks_hold_use( BOTS_KS_TURRET_USE_S );
		wait BOTS_KS_TURRET_USE_S;
	}
}

// ----------------------------------------------------------------------------------------------
//  CARE PACKAGES - BW bot_crate_think(_loop), bot_watch_stuck_on_crate(_loop), bot_inc_bots, addNotifyOnAirdrops
//  The crate: targetname "care_package", .owner, .cratetype, the stock makeusable() + "captured" on use
// ----------------------------------------------------------------------------------------------

// BW _bot.gsc addNotifyOnAirdrops_loop(): every new crate gets its landing notify (bots_ks_crate_notify)
bots_ks_crate_watch()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		wait 1;

		if ( !getdvarint( "bots_play_take_carepackages" ) )
		{
			continue;
		}

		crates = getentarray( "care_package", "targetname" );

		for ( i = crates.size - 1; i >= 0; i-- )
		{
			crate = crates[ i ];

			if ( isdefined( crate.bots_ks_doingphysics ) )
			{
				continue;
			}

			crate.bots_ks_doingphysics = true;
			crate thread bots_ks_crate_notify();
		}
	}
}

// BW _bot.gsc doNotifyOnAirdrop(): physics_finished -> the crate is grabbable, its bot owner (if any) hears of it
bots_ks_crate_notify()
{
	self endon( "death" );

	self waittill( "physics_finished" );
	self.bots_ks_doingphysics = false;

	if ( isdefined( self.owner ) && isdefined( self.owner.name ) && issubstr( self.owner.name, "bot" ) )
	{
		self.owner notify( "crate_physics_done" );
	}
}

// BW bot_crate_think()
bots_ks_crate_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "game_ended" );

	data = spawnstruct();
	data.first = 1;

	for ( ;; )
	{
		self bots_ks_crate_think_loop( data );
	}
}

// BW bot_crate_think_loop(): a crate we already stand next to, else (20 % skip, no goal / lock, not busy) the best
// crate around -> walk to it (lock, goal, max 3 bots), hold +use 3.75 s (1.25 s own)
bots_ks_crate_think_loop( data )
{
	ret = "crate_physics_done";

	if ( data.first )
	{
		data.first = 0;
	}
	else
	{
		ret = self bots_ks_wait_any_timeout( randomintrange( 3, 5 ), "crate_physics_done", undefined, undefined );
	}

	crate = self.bots_ks_stuck_crate;
	self.bots_ks_stuck_crate = undefined;

	if ( !isdefined( crate ) )
	{
		if ( randomint( 100 ) < 20 && ret != "crate_physics_done" )
		{
			return;
		}

		if ( self bots_ks_has_goal() || ( isdefined( self.bots_lock_goal ) && self.bots_lock_goal ) )
		{
			return;
		}

		if ( ( isdefined( self.isdefusing ) && self.isdefusing ) || ( isdefined( self.isplanting ) && self.isplanting ) )
		{
			return;
		}

		if ( self bots_ks_is_remote() || !isreallyalive( self ) )
		{
			return;
		}

		if ( self bots_ks_in_laststand() )
		{
			return;
		}

		crates = getentarray( "care_package", "targetname" );

		if ( !crates.size )
		{
			return;
		}

		crate = self bots_ks_crate_pick( crates, randomint( 2 ) );

		if ( !isdefined( crate ) )
		{
			return;
		}

		self bots_ks_log( "crate go " + bots_ks_crate_type( crate ) );
		self.bots_lock_goal = true;
		// NOT BW: BW trims 16 units off (player_useRadius - 16); a bot that stops 32 units from the crate's origin is
		// still outside the stock use check more often than not - walk to the full radius instead
		radius = getdvarfloat( "player_useRadius" );
		walk = self bots_ks_crate_walk( crate, radius );

		if ( walk == "failed" )
		{
			self.bots_lock_goal = false;
			return;
		}

		if ( walk == "goal" )
		{
			// BW: waittill_any_return( "bad_path", "goal", "new_goal" ); only a goal that is still ours is cleared
			if ( self bots_ks_wait_any_return( "bad_path", "goal", "new_goal" ) == "new_goal" )
			{
				self.bots_lock_goal = false;
				return;   // something more important came up: it owns the bot now
			}

			self bots_ks_stop_moving( 0 );   // BW ClearScriptGoal: the crate goal is done
		}

		self.bots_lock_goal = false;

		if ( !isdefined( crate ) || distancesquared( self.origin, crate.origin ) > radius * radius )
		{
			self bots_ks_log( "crate unreachable" );
			return;
		}
	}

	self bots_ks_log( "crate start" );
	self thread bots_ks_crate_cap_log( crate );

	// BW BotStopMoving + bot_wait_stop_move: stand, let the engine come to rest, then hold use
	self bots_ks_stop_moving( 1 );
	self bots_ks_wait_stop_move();

	waittime = BOTS_KS_USE_HOLD_S;

	if ( isdefined( crate.owner ) && crate.owner == self )
	{
		waittime = BOTS_KS_USE_HOLD_OWN_S;
	}

	self thread bots_ks_hold_use( waittime );
	wait waittime;
	self bots_ks_stop_moving( 0 );
	self bots_ks_log( "crate stop" );
}

// NOT BW: the crate's name for the log
bots_ks_crate_type( crate )
{
	if ( isdefined( crate ) && isdefined( crate.cratetype ) )
	{
		return crate.cratetype;
	}

	return "crate";
}

// NOT BW: the stock's "captured" on the crate -> one log line when this bot took it
bots_ks_crate_cap_log( crate )
{
	self endon( "death" );
	self endon( "disconnect" );
	crate endon( "death" );
	crate waittill( "captured", who );

	if ( who == self )
	{
		self bots_ks_log( "crate captured" );
	}
}

// BW: the crate walk - SetScriptGoal( crate.origin, player_useRadius ) + bot_inc_bots. Through the objective
// layer when it is wired (returns "goal": the caller waits for the walk); else a straight walk (the patrol fights it
// - best effort) returning "arrived" / "failed"
bots_ks_crate_walk( crate, radius )
{
	self thread bots_ks_crate_inc( crate );

	if ( isdefined( self.bots_goal_seq ) )
	{
		goal = self maps\mp\bots_objective::bots_set_goal( crate.origin, radius );

		if ( !isdefined( goal ) )
		{
			return "failed";
		}

		goal.kind = "killstreak";
		self.bots_ks_hold_goal = goal;
		return "goal";
	}

	// no objective layer: walk straight at it for at most 20 s
	slot = self getentitynumber();
	end = gettime() + 20000;

	while ( isdefined( crate ) && distancesquared( self.origin, crate.origin ) > radius * radius && gettime() < end )
	{
		vec = crate.origin - self getorigin();
		waittillframeend;
		self setplayerangles( ( 0, vectortoangles( ( vec[ 0 ], vec[ 1 ], 0 ) )[ 1 ], 0 ) );
		setarchive( "botmovement", slot, 127, 0 );
		wait BOTS_KS_TICK;
	}

	setarchive( "botmovement", slot, 0, 0 );

	if ( isdefined( crate ) && distancesquared( self.origin, crate.origin ) <= radius * radius )
	{
		self notify( "goal" );   // ends bots_ks_crate_inc's wait, as the goal walk would
		return "arrived";
	}

	self notify( "bad_path" );
	return "failed";
}

// BW bot_inc_bots( crate, true ): at most 3 bots for one crate; the count drops when this bot's walk to it ends
bots_ks_crate_inc( crate )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	if ( !isdefined( crate.bots ) )
	{
		crate.bots = 0;
	}

	crate.bots++;
	self bots_ks_wait_any_return( "goal", "bad_path", "new_goal" );

	if ( isdefined( crate ) )
	{
		crate.bots--;
	}
}

// BW: a trap of ours / of a teammate is skipped, a crate still in the air is skipped, at most 3 bots, the nearest
// (wantsClosest) or the cheapest (by streak cost) crate wins
bots_ks_crate_pick( crates, wantsclosest )
{
	crate = undefined;

	for ( i = crates.size - 1; i >= 0; i-- )
	{
		tempcrate = crates[ i ];

		if ( !isdefined( tempcrate ) )
		{
			continue;
		}

		if ( isdefined( tempcrate.owner ) && isdefined( tempcrate.bomb ) )
		{
			if ( tempcrate.owner == self )
			{
				continue;
			}

			if ( level.teambased && tempcrate.owner.team == self.team )
			{
				continue;
			}

			if ( self maps\mp\_utility::_hasperk( "specialty_detectexplosive" ) )
			{
				continue;
			}
		}

		if ( !isdefined( tempcrate.bots_ks_doingphysics ) || tempcrate.bots_ks_doingphysics )
		{
			continue;
		}

		if ( !isdefined( tempcrate.bots ) )
		{
			tempcrate.bots = 0;
		}

		if ( tempcrate.bots >= BOTS_KS_MAX_BOTS_CRATE )
		{
			continue;
		}

		if ( isdefined( crate ) )
		{
			if ( wantsclosest )
			{
				if ( distancesquared( crate.origin, self.origin ) < distancesquared( tempcrate.origin, self.origin ) )
				{
					continue;
				}
			}
			else if ( bots_ks_cost( crate.cratetype ) > bots_ks_cost( tempcrate.cratetype ) )
			{
				continue;
			}
		}

		crate = tempcrate;
	}

	return crate;
}

// BW bot_watch_stuck_on_crate(): every 3 s, a landed crate within player_useRadius -> "crate_physics_done"
bots_ks_crate_stuck()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );

	for ( ;; )
	{
		wait BOTS_KS_STUCK_POLL_S;

		if ( !isreallyalive( self ) )
		{
			continue;
		}

		crates = getentarray( "care_package", "targetname" );

		if ( !crates.size )
		{
			continue;
		}

		crate = self bots_ks_crate_pick( crates, 1 );
		radius = getdvarfloat( "player_useRadius" );

		if ( !isdefined( crate ) || distancesquared( crate.origin, self.origin ) > radius * radius )
		{
			continue;
		}

		self.bots_ks_stuck_crate = crate;
		self notify( "crate_physics_done" );
	}
}

// BW bot_wait_stop_move (bots_objective.gsc has the same as bots_wait_stop_move): let the bot come to rest
bots_ks_wait_stop_move()
{
	end = gettime() + 2000;

	while ( gettime() < end && lengthsquared( self getvelocity() ) > 1 )
	{
		wait 0.25;
	}
}

// TEMP ksdbg2: switch to the sidearm (a normal inventory weapon) and report what the engine did
bots_ks_dbg_pistol()
{
	self endon( "death" );
	self endon( "disconnect" );
	wait 6;
	box = spawnstruct();
	self thread bots_ks_dbg_ev( box, "weapon_change", gettime(), "pistol" );
	self thread bots_ks_dbg_ev( box, "weapon_switch_started", gettime(), "pistol" );
	// what the engine thinks the bot's streaks are (one read at a time, every value guarded)
	self bots_ks_log( "dbg pd cls0 a0=" + self getplayerdata( "customClasses", 0, "assaultStreaks", 0 ) + " a1=" + self getplayerdata( "customClasses", 0, "assaultStreaks", 1 ) + " a2=" + self getplayerdata( "customClasses", 0, "assaultStreaks", 2 ) + " perks5=" + self getplayerdata( "customClasses", 0, "perks", 5 ) );
	ks = "pers:";
	if ( isdefined( self.pers ) )
	{
		ks = ks + "ks=" + ( isdefined( self.pers[ "killstreaks" ] ) ? self.pers[ "killstreaks" ].size : "undef" ) + " ";
	}
	self bots_ks_log( "dbg " + ks + "curclass=" + ( isdefined( self.class ) ? self.class : "?" ) + " idx=" + ( isdefined( self.killstreakindexweapon ) ? self.killstreakindexweapon : "?" ) );
	before = self getcurrentweapon();
	pistol = "";
	for ( i = 0; i < level.bots_loadouts.size; i++ )
	{
		w = level.bots_loadouts[ i ][ 1 ] + "_mp";
		if ( w != before && self hasweapon( w ) )
		{
			pistol = w;
		}
	}
	self bots_ks_log( "dbg pistol before=" + before + " pick=" + pistol + " has=" + ( pistol != "" ? self hasweapon( pistol ) : 0 ) );
	self bots_ks_switch( pistol );
	wait 0.2;
	self bots_ks_log( "dbg pistol before=" + before + " want=" + pistol + " cur=" + self getcurrentweapon() + " has=" + self hasweapon( pistol ) );
	wait 1;
	self bots_ks_log( "dbg pistol +1s cur=" + self getcurrentweapon() );
	box notify( "die" );
}
