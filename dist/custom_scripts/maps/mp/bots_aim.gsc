// bots_aim.gsc - Bot Warfare's AIM and SKILL/DIFFICULTY system, ported for the TeknoGSC bots.
//
// Source: ineedbots' Bot Warfare for IW5 (examples/bot_warfare/_bot_internal.gsc, _bot_script.gsc,
// _bot.gsc, _bot_utility.gsc). Everything here supersedes bots_aim() in bots.gsc.
//
// PORTED (Bot Warfare -> here)
//   _bot_script::difficulty() + set_diff(), _bot_internal::bw_added()/connected() presets
//        -> bots_aim_skill_preset(): the 7 skill presets (1 = easy ... 7 = hard) + behavior, verbatim,
//           level.bots_skill[1..7]; bots_aim_pick_skill() picks one per bot from the dvar
//   _bot::diffBots_loop() (dvar re-read every 5 s)     -> bots_aim_watch_skill()
//   _bot_internal::spawned() (spawn_time delay) + aim() (the 50 ms loop)
//        -> bots_aim_spawn()
//   aim_loop()                                        -> bots_aim_think() (one BW aim_loop pass, returns 1 if it
//                                                       fired), bots_aim_think_target(), bots_aim_think_after()
//   target_loop()'s per-target bookkeeping: createTargetObj, targetObjUpdateTraced, targetObjUpdateNoTrace,
//   updateAimOffset (the skill's aim offset that closes over aim_offset_time)
//        -> bots_aim_update_targets(), bots_aim_create_target(), bots_aim_update_offset()
//   bot_lookat(pos, time, vel, doAimPredict)          -> bots_aim_lookat() (smooth turn over aim_time, lead by the
//                                                       target's velocity, "bots_aim_overlap" cancels the previous turn)
//   _bot_utility::getConeDot()                        -> bots_aim_conedot()
//   updateBones() (random bone from skill.bones every bone_update_interval or on a new enemy)
//        -> bots_aim_update_bones() / bots_aim_bone_timer()
//   onNewEnemy() + watchToLook() (jump-shot half)     -> bots_aim_on_new_enemy() / bots_aim_watch_to_look()
//   jump()                                            -> bots_aim_jump()
//   start_bot_after_target() / clear_bot_after_target() (keep firing at the last position for shoot_after_time)
//        -> bots_aim_start_after() / bots_aim_clear_after()
//   canFire() / isInRange() / canAds()                -> bots_aim_can_fire() / bots_aim_in_range() / bots_aim_can_ads()
//   onWeaponChange() + WeaponIsFullAuto / SetWeaponDistMulti / IsWeapSniper (BW level.bots_fullautoguns)
//        -> bots_aim_weapon_state() (cached per weapon name)
//   botFire() / _bot_utility::pressFire() / doSemiTime()
//        -> bots_aim_fire() / bots_aim_press_fire() / bots_aim_semi_time()
//   knife() / do_knife_target()                       -> bots_aim_knife() / bots_aim_knife_target()
//   level.bots_maxknifedistance / bots_noadsdistance / bots_maxshotgundistance (already squared in BW)
//        -> #define BOTS_AIM_KNIFE_DIST2 / BOTS_AIM_NOADS_DIST2 / BOTS_AIM_MAXSHOTGUN_DIST2
//
// FIRING: this file presses +attack ITSELF (BW botFire / pressFire / doSemiTime ported below), exactly like
// bots.gsc did - bots_weapon.gsc does NOT have to exist for this file. A weapon layer can take the trigger
// over with the one switch BOTS_AIM_FIRE_VIA_WEAPON_LAYER below (then bots_aim_fire() calls
// maps\mp\bots_weapon::bots_weapon_bot_fire(), BW botFire as ported there). The fire DECISION is also
// returned by bots_aim_think() (1 = fired this tick). Reloading is NOT done here (BW check_reload()
// belongs to the weapon layer): without bots_weapon_spawn() a bot stops firing when its clip is empty.
//
// HOW IT HOOKS INTO bots.gsc (bots.gsc as of 2026-12-22 01:20, 837 lines - the file is being edited live, so
// the line numbers drift: the quoted text is the anchor)
//   1. bots_init(), line 46  "level thread bots_balance();"
//      add ONE line after it (inside the bots_init_calls guard):   maps\mp\bots_aim::bots_aim_init();
//   2. bots_think(), line 484  "self thread bots_aim();"
//      switch it to:                                                self thread maps\mp\bots_aim::bots_aim_spawn();
//      (this is THE line that switches the aim to this file; the old bots_aim() at lines 528-647 and its
//       #defines BOTS_AIM_TIME / BOTS_FIRE_DOT / BOTS_FIRE_RANGE at 524-526 become dead code - delete them)
//   3. line 485 "self thread bots_aim_release();" may stay (harmless: bots_aim_spawn() releases on death itself)
//   4. bots_movetowards(), line 268: the stop-to-fight test
//          "if ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) && self bots_can_engage() )"
//      This file sets EVERY tick the one flag that means exactly "the aim owns the view now": self.bots_engaged
//      (a target it can shoot at, its last seen position, an after-target burst, a knife). Use it instead of
//      bots_can_engage() and the two threads never fight over setplayerangles:   if ( self.bots_engaged ) { ...stop... }
//      A bot with no gun / an empty clip / a shotgun past its range never sets it - it keeps walking.
//   5. optional, so bots_target uses the selected skill instead of its #defines:
//        line 736 in bots_target_loop: "< BOTS_FOV" -> "< self.bots_skill.fov"   (BW target_loop: myFov = skill.fov, and
//                             myFov *= 1 - skill.ads_fov_multi * adsAmount while ads'ing)
//        line 672 BOTS_REMEMBER_MS -> self.bots_skill.remember_time   (BW: obj.no_trace_time > skill.remember_time)
//        line 671 BOTS_REACT_MS    -> self.bots_skill.init_react_time (BW: theTime - obj.time < skill.init_react_time);
//                             this file already applies init_react_time from the FIRST sighting (bot_seen), so
//                             with both in place the reaction is BOTS_REACT_MS + init_react_time
//   self.bots_skill   = the bot's preset struct (BW self.bot_pers.skill + .behavior): .base .aim_time
//                       .init_react_time .reaction_time .no_trace_ads_time .no_trace_look_time .remember_time
//                       .fov .dist_max .dist_start .spawn_time .help_dist .semi_time .shoot_after_time
//                       .aim_offset_time .aim_offset_amount .bone_update_interval .bones "a,b,c" .bones_list []
//                       .ads_fov_multi .ads_aimspeed_multi .behavior.{strafe,nade,sprint,camp,follow,crouch,
//                       switch_weapon,class,jump}
//   self.bots_engaged = set by bots_aim_think() every tick: true when this file takes the view this tick
//                       (= BW walk_loop's "has a target it can fight" + the last-seen look + after-target
//                       + knife). bots_movetowards() should yield the view on it (item 4 above).
//
// THE bots_skill DVAR (default 1)
//     0  = easy    (BW preset 1)
//     1  = normal  (BW preset 4, BW's own "medium")            <- default
//     2  = hard    (BW preset 7)
//     10 = random per bot, BW's default (set_diff case 0: normal distribution around 3.5 over 1..7,
//          rolled once per bot, kept across respawns)
//     11..17 = Bot Warfare's own presets 1..7 verbatim (11 = BW easy, 14 = BW medium, 17 = BW hard)
//   (BW numbers bots_skill 0 = random, 1..7 = presets, 8 = per-team hard/med counts, 9 = every field random;
//    only the presets are BW-compatible, the three named tiers are this port's - see the report)
//   Changed live: every bot re-reads it within 5 s (BW difficulty()).
//
// DROPPED (and why)
//   - javelin / remote killstreak control (jav_loc, remoteuav, isusingremote, AC-130 / chopper gunner
//     eye positions): bots do not use killstreak remotes here.  watchUsingPred / getRemoteAngleSpeed /
//     getRemoteBoostTime: remote missile steering.
//   - grenades: the cooked frag / smoke at the last seen position after no_trace_ads_time, and the
//     isfraggingafter / issmokingafter aim offset (needs the weapon layer; the aim-offset maths for a
//     grenade in hand IS ported: bots_aim_nade_offset()).
//   - watchToLook()'s drop-shot (prone 2.5 s): the dll dispatcher has no prone/crouch button (botcmd.c
//     ButtonBit: attack ads frag smoke reload use sprint melee holdbreath gostand forward/back/left/right).
//     The jump-shot half is ported.
//   - do_knife_target()'s BotBuiltinBotMeleeParams( ent, dist ): the dll's reachable function slot has no
//     "botmeleeparams" (it exists only on the unreachable method path), so a knife is a plain +melee press
//     while the aim snaps to j_spine4 - whether the engine's own melee lunge connects is NOT verified.
//   - strafe() (BW walk_loop strafes a target when rand <= behavior.strafe): movement, other file.
//     behavior.strafe is in the presets for it.
//   - third person camera offset (botGetThirdPersonOffset): 0 on a server.
//   - BW's own visibility traces (SmokeTrace, canSeePlayerBones, the engine visibility cache): the
//     "can I see him" input is bots.gsc's bots_watch_enemies() stamp self.bot_seen[entnum] (head trace every
//     100 ms) - see BOTS_AIM_SEEN_STALE_MS.
//   - BW aim()'s bot.isfrozen / prio_objective / script_aimpos / script_target (script hooks), stuns
//     (aimspeed = 1 when stunned / art-shocked), quickscope snipers, bw_inFinalStand.
//   - bot_lookat's "- anglestoforward( myAngle )": BW subtracts a UNIT vector from the eye->pos direction
//     (<= 1 unit off the aim point) - kept out, it is a no-op quirk.
//   - looking at the path when idle (second_next_wp / towards_goal): bots_movetowards() owns the heading.
//   - the "aim at a waypoint's angles" branch: BW has it disabled too ("&& false").
//
// ONE ORDER CHANGE (forced by this engine - bots_aim_think_target()): BW turns the view on the target FIRST
// and checks canFire / isInRange after; its walk_loop then walks the bot while the view stays on the enemy,
// which works on Plutonium because a bot's movement there is decoupled from its view. Here W follows
// setplayerangles(), so a bot that cannot shoot (no gun - the dll's test clients sometimes have none - an
// empty clip, a shotgun past its range) does NOT take the view: the check comes first, the turn is skipped,
// the bot keeps walking (BW's walk_loop walks in exactly these cases too). BW's knife-before-canFire order
// is kept: an empty clip can still knife. In the same vein a turn that is no longer wanted is cancelled
// ("bots_aim_overlap") the moment the aim yields the view instead of finishing its remaining steps against
// the walk.
//
// NOT VERIFIED LIVE (compiled with gsc-tool 1.6.2 for iw5, never run on the server)
//   - playerads() is NOT used (unproven on Tekno): "fully ADS" = BOTS_AIM_ADS_FULL_MS after +ads was
//     pressed (bots_aim_ads_amount()), not the engine's 0..1 blend - BW's gradual ADS slow-down of the
//     aim is a step here.
//   - getplayerviewheight() is NOT used: eye - origin z instead (bots_aim_viewheight()).
//   - maps\mp\_flashgrenades::isflashbanged() - the only stock far call no TeknoGSC script has made yet
//     (BW's own path). Both names are in the engine's token table (839 maps/mp/_flashgrenades, 4865
//     isflashbanged), so the stock function exists; if the server still shows a script error on it, delete
//     the one line in bots_aim_spawn().
//   - maps\mp\_utility::gameflag( "prematch_done" ) / _hasperk() / getweaponclass(): stock _utility
//     functions (verified to exist in the shipped stock dump, called here fully qualified).
//   - engine builtins that the shipped stock scripts do not use: angleclamp180 (NOT used - own
//     bots_aim_clamp180), isonground (NOT used). Used and shipped with the game: weaponclass, getstance,
//     strtok, weaponclipsize, getweaponammoclip, getcurrentweapon, gettagorigin, randomfloatrange.
//   - the whole feel: convergence speed, fire cone, ADS timing, knife, jump-shot.
//   - setplayerangles() with a pitch beyond +-89 is clamped by bots_aim_clamp_pitch() - unverified that the
//     engine would not have clamped it itself.
//
// Log lines (one per EVENT, never per tick):  BOTS: aim <bot> skill=<base> (bots_skill <dvar>)   BOTS: knife <bot> -> <target>

#include maps\mp\_utility;

// BW aim(): one think every 50 ms
#define BOTS_AIM_TICK 0.05
#define BOTS_AIM_TICK_MS 50
// BW aim_loop fire cone. This BW version has NO per-skill fire_angle: the live target needs conedot > 0.99
// (~8 deg), the after-target position > 0.95, ADS from 0.75, a knife from 0.9, a 1-step snap from 0.999995
#define BOTS_AIM_FIRE_DOT 0.99
#define BOTS_AIM_FIRE_DOT_AFTER 0.95
#define BOTS_AIM_ADS_DOT 0.75
#define BOTS_AIM_KNIFE_DOT 0.9
#define BOTS_AIM_SNAP_DOT 0.999995
// BW: adsAmount >= 1.0 (playerads()) before a bot that can ADS fires - here: ms after +ads
#define BOTS_AIM_ADS_FULL_MS 300
// BW level.bots_* distances, squared exactly like _bot.gsc does it
#define BOTS_AIM_KNIFE_DIST2 16384         // bots_maxknifedistance 128
#define BOTS_AIM_NOADS_DIST2 40000         // bots_noadsdistance 200
#define BOTS_AIM_MAXSHOTGUN_DIST2 250000   // bots_maxshotgundistance 500
// bots.gsc bots_watch_enemies() stamps self.bot_seen[entnum] every 100 ms while the head is visible:
// a stamp older than this = no line of sight (BW: the trace in target_loop)
#define BOTS_AIM_SEEN_STALE_MS 400
// BW difficulty(): the skill dvar is re-read every 5 s
#define BOTS_AIM_SKILL_POLL 5
// BW watchToLook(): at most one jump-shot per 5 s
#define BOTS_AIM_JUMP_COOLDOWN_MS 5000

// WHO PULLS THE TRIGGER
//   0 (default): this file - bots_aim_fire() is BW botFire with its own +attack pulse (bots_aim_press_fire)
//                and semi timer (bots_aim_semi_time). bots_weapon.gsc is not needed; if it is threaded
//                anyway its trigger functions are never called, so nothing is sent twice (its watchdog
//                only acts after ITS bots_weapon_press_fire, which nothing calls then).
//   1: bots_weapon.gsc - bots_aim_fire() calls maps\mp\bots_weapon::bots_weapon_bot_fire( curweap )
//      (BW botFire as ported there: full autos held, semi autos tapped with ITS timer). That file must
//      exist then (examples/bots/bots_weapon.gsc) and bots_weapon_spawn() should be threaded next to
//      bots_aim_spawn(). The release is still this file's: -attack on the first tick without a fire
//      decision (bots_aim_spawn), -attack / -ads / -melee on death (bots_aim_release).
//      NOT its bots_weapon_fire( target ): that re-checks the cone against j_head with its own numbers and
//      would reject every shot this file aims at a spine / ankle bone or through a skill's aim offset.
#define BOTS_AIM_FIRE_VIA_WEAPON_LAYER 0

// ================================================================================================
//  INIT - level table: dvars, BW's full-auto guns, the 7 skill presets, the named tiers.
//  ONE call from bots_init() (bots.gsc line 46):  maps\mp\bots_aim::bots_aim_init();
// ================================================================================================

bots_aim_init()
{
	setarchive( "printconsole", "BOTS: aim init entered" );
	// BW _bot.gsc: only set when unset, so a server config wins
	if ( getdvar( "bots_skill" ) == "" )
	{
		setdvar( "bots_skill", "1" );   // 1 = normal (see the header for the whole scale)
	}

	if ( getdvar( "bots_play_fire" ) == "" )
	{
		setdvar( "bots_play_fire", "1" );
	}

	if ( getdvar( "bots_play_ads" ) == "" )
	{
		setdvar( "bots_play_ads", "1" );
	}

	if ( getdvar( "bots_play_aim" ) == "" )
	{
		setdvar( "bots_play_aim", "1" );
	}

	if ( getdvar( "bots_play_knife" ) == "" )
	{
		setdvar( "bots_play_knife", "1" );
	}

	if ( getdvar( "bots_play_jumpdrop" ) == "" )
	{
		setdvar( "bots_play_jumpdrop", "1" );
	}

	// BW level.bots_fullautoguns, keyed by the weapon's second '_' token (WeaponIsFullAuto)
	level.bots_fullautoguns = [];
	level.bots_fullautoguns[ "fmg9" ] = true;
	level.bots_fullautoguns[ "skorpion" ] = true;
	level.bots_fullautoguns[ "mp9" ] = true;
	level.bots_fullautoguns[ "g18" ] = true;
	level.bots_fullautoguns[ "mp5" ] = true;
	level.bots_fullautoguns[ "m9" ] = true;
	level.bots_fullautoguns[ "p90" ] = true;
	level.bots_fullautoguns[ "pp90m1" ] = true;
	level.bots_fullautoguns[ "ump45" ] = true;
	level.bots_fullautoguns[ "mp7" ] = true;
	level.bots_fullautoguns[ "ak47" ] = true;
	level.bots_fullautoguns[ "m4" ] = true;
	level.bots_fullautoguns[ "fad" ] = true;
	level.bots_fullautoguns[ "acr" ] = true;
	level.bots_fullautoguns[ "scar" ] = true;
	level.bots_fullautoguns[ "g36c" ] = true;
	level.bots_fullautoguns[ "cm901" ] = true;
	level.bots_fullautoguns[ "aa12" ] = true;
	level.bots_fullautoguns[ "m60" ] = true;
	level.bots_fullautoguns[ "mk46" ] = true;
	level.bots_fullautoguns[ "pecheneg" ] = true;
	level.bots_fullautoguns[ "sa80" ] = true;
	level.bots_fullautoguns[ "mg36" ] = true;
	level.bots_fullautoguns[ "ak74u" ] = true;
	level.bots_fullautoguns[ "25mm" ] = true;
	level.bots_fullautoguns[ "40mm" ] = true;
	level.bots_fullautoguns[ "105mm" ] = true;
	level.bots_fullautoguns[ "remote" ] = true;

	// the presets, BW's numbering 1..7
	level.bots_skill = [];

	for ( i = 1; i <= 7; i++ )
	{
		level.bots_skill[ i ] = bots_aim_skill_preset( i );
	}

	// the three named tiers of the bots_skill dvar (BW's own easy / medium / hard of its team dvars)
	level.bots_skill_easy = 1;
	level.bots_skill_normal = 4;
	level.bots_skill_hard = 7;
	setarchive( "printconsole", "BOTS: aim init done" );
}

// BW _bot_script::difficulty() (cases 1..7) on top of _bot_internal::bw_added() defaults - verbatim, in BW's
// field order. aim times in s, react / remember / look times in ms, distances in units, behavior in percent.
// No per-skill fire angle exists in this BW version (the cone is the BOTS_AIM_*_DOT constants above).
bots_aim_skill_preset( base )
{
	s = spawnstruct();
	s.base = base;

	// BW bw_added(): the defaults every preset below overwrites
	s.aim_time = 0.05;                  // how long it takes a bot to aim to a location
	s.init_react_time = 0;              // reaction time for initial targets
	s.reaction_time = 0;                // reaction time for re-occurring targets (visible time before firing)
	s.no_trace_ads_time = 2500;         // how long a bot ads's when they can't see the target
	s.no_trace_look_time = 10000;       // how long a bot will look at a target's last position
	s.remember_time = 25000;            // how long a target is remembered without a trace
	s.fov = -1;                         // -1 = 360 degrees, 1 = 0
	s.dist_max = 200000;                // the longest distance a bot will target
	s.dist_start = 100000;              // the distance where the bot's target abilities start to diminish
	s.spawn_time = 0;                   // how long a bot waits after spawning before aiming
	s.help_dist = 10000;
	s.semi_time = 0.05;                 // how fast a bot shoots semi auto
	s.shoot_after_time = 1;             // how long a bot shoots after the target dies / can't be seen
	s.aim_offset_time = 1;              // how long a bot corrects their aim after targeting
	s.aim_offset_amount = 1;            // how far the bot's incorrect aim is
	s.bone_update_interval = 0.05;      // how often a bot changes their bone target
	s.bones = "j_head";                 // comma separated bones the bot will aim at
	s.ads_fov_multi = 0.5;              // how much the fov shrinks when adsing
	s.ads_aimspeed_multi = 0.5;         // how much the aim slows down when adsing

	s.behavior = spawnstruct();
	s.behavior.strafe = 50;             // percent of how often the bot strafes a target
	s.behavior.nade = 50;
	s.behavior.sprint = 50;
	s.behavior.camp = 50;
	s.behavior.follow = 50;
	s.behavior.crouch = 10;
	s.behavior.switch_weapon = 1;
	s.behavior.class = 1;
	s.behavior.jump = 100;              // percent of how often the bot jump-shots / drop-shots

	switch ( base )
	{
		case 1:
			s.aim_time = 0.6;
			s.init_react_time = 1500;
			s.reaction_time = 1000;
			s.no_trace_ads_time = 500;
			s.no_trace_look_time = 600;
			s.remember_time = 750;
			s.fov = 0.7;
			s.dist_max = 2500;
			s.dist_start = 1000;
			s.spawn_time = 0.75;
			s.help_dist = 0;
			s.semi_time = 0.9;
			s.shoot_after_time = 1;
			s.aim_offset_time = 1.5;
			s.aim_offset_amount = 4;
			s.bone_update_interval = 2;
			s.bones = "j_spineupper,j_ankle_le,j_ankle_ri";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 0;
			s.behavior.nade = 10;
			s.behavior.sprint = 30;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 20;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 0;
			break;

		case 2:
			s.aim_time = 0.55;
			s.init_react_time = 1000;
			s.reaction_time = 800;
			s.no_trace_ads_time = 1000;
			s.no_trace_look_time = 1250;
			s.remember_time = 1500;
			s.fov = 0.65;
			s.dist_max = 3000;
			s.dist_start = 1500;
			s.spawn_time = 0.65;
			s.help_dist = 500;
			s.semi_time = 0.75;
			s.shoot_after_time = 0.75;
			s.aim_offset_time = 1;
			s.aim_offset_amount = 3;
			s.bone_update_interval = 1.5;
			s.bones = "j_spineupper,j_ankle_le,j_ankle_ri,j_head";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 10;
			s.behavior.nade = 15;
			s.behavior.sprint = 45;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 15;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 10;
			break;

		case 3:
			s.aim_time = 0.4;
			s.init_react_time = 750;
			s.reaction_time = 500;
			s.no_trace_ads_time = 1000;
			s.no_trace_look_time = 1500;
			s.remember_time = 2000;
			s.fov = 0.6;
			s.dist_max = 4000;
			s.dist_start = 2250;
			s.spawn_time = 0.5;
			s.help_dist = 750;
			s.semi_time = 0.65;
			s.shoot_after_time = 0.65;
			s.aim_offset_time = 0.75;
			s.aim_offset_amount = 2.5;
			s.bone_update_interval = 1;
			s.bones = "j_spineupper,j_spineupper,j_ankle_le,j_ankle_ri,j_head";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 20;
			s.behavior.nade = 20;
			s.behavior.sprint = 50;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 10;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 25;
			break;

		case 4:
			s.aim_time = 0.3;
			s.init_react_time = 600;
			s.reaction_time = 400;
			s.no_trace_ads_time = 1500;
			s.no_trace_look_time = 2000;
			s.remember_time = 3000;
			s.fov = 0.55;
			s.dist_max = 5000;
			s.dist_start = 3350;
			s.spawn_time = 0.35;
			s.help_dist = 1000;
			s.semi_time = 0.5;
			s.shoot_after_time = 0.5;
			s.aim_offset_time = 0.5;
			s.aim_offset_amount = 2;
			s.bone_update_interval = 0.75;
			s.bones = "j_spineupper,j_spineupper,j_ankle_le,j_ankle_ri,j_head,j_head";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 30;
			s.behavior.nade = 25;
			s.behavior.sprint = 55;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 10;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 35;
			break;

		case 5:
			s.aim_time = 0.25;
			s.init_react_time = 500;
			s.reaction_time = 300;
			s.no_trace_ads_time = 2500;
			s.no_trace_look_time = 3000;
			s.remember_time = 4000;
			s.fov = 0.5;
			s.dist_max = 7500;
			s.dist_start = 5000;
			s.spawn_time = 0.25;
			s.help_dist = 1500;
			s.semi_time = 0.4;
			s.shoot_after_time = 0.35;
			s.aim_offset_time = 0.35;
			s.aim_offset_amount = 1.5;
			s.bone_update_interval = 0.5;
			s.bones = "j_spineupper,j_head";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 40;
			s.behavior.nade = 35;
			s.behavior.sprint = 60;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 10;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 50;
			break;

		case 6:
			s.aim_time = 0.2;
			s.init_react_time = 250;
			s.reaction_time = 150;
			s.no_trace_ads_time = 2500;
			s.no_trace_look_time = 4000;
			s.remember_time = 5000;
			s.fov = 0.45;
			s.dist_max = 10000;
			s.dist_start = 7500;
			s.spawn_time = 0.2;
			s.help_dist = 2000;
			s.semi_time = 0.25;
			s.shoot_after_time = 0.25;
			s.aim_offset_time = 0.25;
			s.aim_offset_amount = 1;
			s.bone_update_interval = 0.25;
			s.bones = "j_spineupper,j_head,j_head";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 50;
			s.behavior.nade = 45;
			s.behavior.sprint = 65;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 10;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 75;
			break;

		case 7:
			s.aim_time = 0.1;
			s.init_react_time = 100;
			s.reaction_time = 50;
			s.no_trace_ads_time = 2500;
			s.no_trace_look_time = 4000;
			s.remember_time = 7500;
			s.fov = 0.4;
			s.dist_max = 15000;
			s.dist_start = 10000;
			s.spawn_time = 0.05;
			s.help_dist = 3000;
			s.semi_time = 0.1;
			s.shoot_after_time = 0;
			s.aim_offset_time = 0;
			s.aim_offset_amount = 0;
			s.bone_update_interval = 0.05;
			s.bones = "j_head";
			s.ads_fov_multi = 0.5;
			s.ads_aimspeed_multi = 0.5;

			s.behavior.strafe = 65;
			s.behavior.nade = 65;
			s.behavior.sprint = 70;
			s.behavior.camp = 5;
			s.behavior.follow = 5;
			s.behavior.crouch = 5;
			s.behavior.switch_weapon = 2;
			s.behavior.class = 2;
			s.behavior.jump = 90;
			break;
	}

	// BW strtok()s the bone string on every pick - done once here
	s.bones_list = strtok( s.bones, "," );

	return s;
}

// BW _bot_script::set_diff() + _bot::diffBots_loop(): which preset this bot uses. self.bots_skill = the struct.
bots_aim_pick_skill()
{
	if ( !isdefined( level.bots_skill ) )
	{
		maps\mp\bots_aim::bots_aim_init();   // bots_init() did not call it: self-heal instead of an undefined error
	}

	v = getdvarint( "bots_skill" );
	base = level.bots_skill_normal;

	if ( v >= 11 && v <= 17 )
	{
		base = v - 10;   // Bot Warfare's own presets 1..7
	}
	else if ( v == 10 )
	{
		// BW set_diff case 0, rolled ONCE per bot (at connect there; bots_aim_watch_skill() re-runs this
		// every 5 s): a normal distribution around 3.5, clamped to 1..7. Not cleared by bots_aim_reset().
		if ( !isdefined( self.bots_aim_rand_base ) )
		{
			self.bots_aim_rand_base = int( bots_aim_rand_normal( 3.5, 1.75, 1, 7 ) + 0.5 );
		}

		base = self.bots_aim_rand_base;
	}
	else if ( v == 2 )
	{
		base = level.bots_skill_hard;
	}
	else if ( v == 0 )
	{
		base = level.bots_skill_easy;
	}

	if ( base < 1 )
	{
		base = 1;
	}
	else if ( base > 7 )
	{
		base = 7;
	}

	if ( !isdefined( self.bots_skill ) || self.bots_skill.base != base )
	{
		self.bots_skill = level.bots_skill[ base ];
		setarchive( "printconsole", "BOTS: aim " + self.name + " skill=" + base + " (bots_skill " + v + ")" );
	}
}

// BW _bot_script::difficulty(): the dvar is live - re-read every BOTS_AIM_SKILL_POLL seconds
bots_aim_watch_skill()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		wait BOTS_AIM_SKILL_POLL;
		self bots_aim_pick_skill();
	}
}

// BW _bot_utility::bw_random_normal_distribution (its Tekno port): sum of 6 uniforms - 3 ~ N(0,1), all float
bots_aim_rand_normal( mean, stddev, min, max )
{
	if ( !isdefined( stddev ) || stddev <= 0 )
	{
		return mean;
	}

	s = 0.0;
	s = s + randomfloat();
	s = s + randomfloat();
	s = s + randomfloat();
	s = s + randomfloat();
	s = s + randomfloat();
	s = s + randomfloat();

	v = mean + ( s - 3.0 ) * stddev;

	if ( v < min )
	{
		v = min;
	}

	if ( v > max )
	{
		v = max;
	}

	return v;
}

// ================================================================================================
//  PER-BOT THREAD - BW onPlayerSpawned()/spawned()/aim().
//  ONE line in bots_think() (bots.gsc line 484, replacing "self thread bots_aim();"):
//      self thread maps\mp\bots_aim::bots_aim_spawn();
//  Owns: the view (setplayerangles), the trigger (+attack), the sights (+ads), the knife (+melee),
//  the jump-shot (+gostand). Does NOT touch movement (bots_movetowards() stops on its own while
//  self.bot_target is set; self.bots_engaged is here for a finer check).
// ================================================================================================

bots_aim_spawn()
{
	self endon( "disconnect" );
	self endon( "death" );

	self bots_aim_reset();
	self bots_aim_pick_skill();

	self thread bots_aim_watch_skill();
	self thread bots_aim_release();
	self thread bots_aim_update_bones();
	self thread bots_aim_on_new_enemy();

	// BW spawned(): the bot waits its skill's spawn_time before it starts aiming
	wait self.bots_skill.spawn_time;

	// BW aim()
	for ( ;; )
	{
		wait BOTS_AIM_TICK;
		self.bots_aim_fired_this_tick = 0;   // read below when BOTS_AIM_FIRE_VIA_WEAPON_LAYER is 1

		if ( ( isdefined( level.gameended ) && level.gameended ) || !maps\mp\_utility::gameflag( "prematch_done" ) || self maps\mp\_flashgrenades::isflashbanged() )
		{
			self bots_aim_ads_hold( 0 );
			self notify( "bots_aim_overlap" );   // the view is not ours: drop a turn in progress
		}
		else
		{
			self bots_aim_think();

			// not owning the view this tick (no target, nothing to shoot with): cancel a turn still in progress.
			// BW lets it finish its steps - harmless there, a quarter-second fight with bots_movetowards() here.
			if ( !self.bots_engaged )
			{
				self notify( "bots_aim_overlap" );
			}
		}

#if BOTS_AIM_FIRE_VIA_WEAPON_LAYER
		// the weapon layer holds +attack until told: release it on the first tick without a fire decision
		if ( self.bots_aim_fired_prev && !self.bots_aim_fired_this_tick )
		{
			setarchive( "botaction", self getentitynumber(), "-attack" );
		}

		self.bots_aim_fired_prev = self.bots_aim_fired_this_tick;
#endif
	}
}

// BW resetBotVars(): the aim part of it
bots_aim_reset()
{
	self.bots_aim_targets = [];          // entnum -> per-target obj (BW self.bot.targets[]), no entity refs in it
	self.bots_aim_bone = undefined;      // BW self.bot.target.bone (lives on the target obj there)
	self.bots_aim_after_ent = undefined; // BW self.bot.after_target, as an entity number
	self.bots_aim_after_pos = undefined; // BW self.bot.after_target_pos
	self.bots_aim_lastweap = undefined;
	self.bots_aim_full_auto = false;
	self.bots_aim_akimbo = false;
	self.bots_aim_is_sniper = false;
	self.bots_aim_dist_multi = 1.0;
	self.bots_aim_semi = false;
	self.bots_aim_ads_held = false;
	self.bots_aim_ads_since = undefined;
	self.bots_aim_jump_time = undefined;
	self.bots_aim_last_fire = -1;
	self.bots_aim_knifing = false;
	self.bots_aim_knifing_after = false;
	self.bots_aim_knifing_target = undefined;
	self.bots_engaged = false;
	self.bots_aim_fired_this_tick = 0;   // only read with BOTS_AIM_FIRE_VIA_WEAPON_LAYER 1
	self.bots_aim_fired_prev = 0;
}

// A dead bot must not keep +attack / +ads / +melee held (contract rule 7)
bots_aim_release()
{
	self endon( "disconnect" );
	self waittill( "death" );

	slot = self getentitynumber();
	setarchive( "botaction", slot, "-attack" );
	setarchive( "botaction", slot, "-ads" );
	setarchive( "botaction", slot, "-melee" );
}

// ================================================================================================
//  ONE PASS OF BW aim_loop(). Reads self.bot_target (bots.gsc: { entity, origin, last_seen }).
//  Returns 1 if the fire decision was taken this tick (and +attack was pressed), else 0.
// ================================================================================================

bots_aim_think()
{
	skill = self.bots_skill;
	aimspeed = skill.aim_time;            // BW: 1 when stunned / art-shocked (no stuns here)
	curweap = self getcurrentweapon();

	if ( curweap == "" )
	{
		curweap = "none";
	}

	// BW onWeaponChange(): full auto / akimbo / sniper / the weapon's distance factor (cached per weapon)
	self bots_aim_weapon_state( curweap );
	eyePos = self geteye();
	angles = self getplayerangles();
	adsAmount = self bots_aim_ads_amount();   // BW: self playerads()
	aimspeed *= 1 + skill.ads_aimspeed_multi * adsAmount;

	// BW target_loop's per-enemy bookkeeping (traced / no-trace time, distance, last position, aim offset).
	// Fed by bots.gsc's self.bot_seen[] stamps (bots_watch_enemies) instead of BW's own traces.
	self bots_aim_update_targets( skill );

	self.bots_engaged = false;
	self.bots_aim_diag0 = 0;   // 0 = no target, 1 = no obj for it, 2 = init_react not over, 3 = think_target ran

	// --- BW aim_loop: the target (bots.gsc's bots_target picked it) --------------------------------
	if ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) && isreallyalive( self.bot_target.entity ) )
	{
		entnum = self.bot_target.entity getentitynumber();
		obj = self.bots_aim_targets[ entnum ];

		if ( !isdefined( obj ) )
		{
			self.bots_aim_diag0 = 1;
		}

		// BW target_loop: a target first seen less than init_react_time ago is not selected yet - the bot goes
		// on with what it did (its after-target), so this FALLS THROUGH to that block instead of returning
		if ( isdefined( obj ) && gettime() - obj.time < skill.init_react_time )
		{
			self.bots_aim_diag0 = 2;
		}

		if ( isdefined( obj ) && gettime() - obj.time >= skill.init_react_time )
		{
			self.bots_aim_diag0 = 3;
			// BW: no trace while we were already shooting at it -> keep firing at the after-target position
			afterthis = ( obj.no_trace_time && isdefined( self.bots_aim_after_ent ) && self.bots_aim_after_ent == entnum );

			// BW: after no_trace_look_time without a trace the bot stops looking at the last position
			if ( obj.no_trace_time <= skill.no_trace_look_time && !afterthis )
			{
				return self bots_aim_think_target( obj, aimspeed, curweap, eyePos, angles, adsAmount );
			}
		}
	}

	// --- BW aim_loop: the after target (keep firing where it was for shoot_after_time) ----------------
	// gated on canFire for the same reason as below: a bot that cannot shoot leaves the view to the walk
	if ( isdefined( self.bots_aim_after_pos ) && self bots_aim_can_fire( curweap ) )
	{
		self.bots_engaged = true;
		return self bots_aim_think_after( aimspeed, curweap, eyePos, angles, adsAmount );
	}

	// nothing to aim at, or nothing to shoot with: BW looks along its path - bots_movetowards() owns the
	// heading, release the sights
	self bots_aim_ads_hold( 0 );

	// one diagnostics line per bot per 2.5 s (bots_debug 3): the outer reason
	if ( isdefined( level.bots_log_gate ) && level.bots_log_gate >= 3 && ( !isdefined( self.bots_aim_diag0_time ) || gettime() - self.bots_aim_diag0_time > 2500 ) )
	{
		self.bots_aim_diag0_time = gettime();
		setarchive( "printconsole", "BOTS: adiag0 " + self.name + " why=" + self.bots_aim_diag0 + " tgt=" + ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) ? self.bot_target.entity.name : "-" ) + " ntargets=" + ( isdefined( self.bots_aim_targets ) ? self.bots_aim_targets.size : -1 ) + " cur=" + curweap + " clip=" + ( curweap != "none" ? self getweaponammoclip( curweap ) : -1 ) );
	}

	return 0;
}

// BW aim_loop(), the "isdefined( self.bot.target ) && isdefined( entity )" block.
// Sets self.bots_engaged when this file takes the view this tick (bots_movetowards() must yield to it).
//
// ORDER CHANGE, forced by this engine: BW looks at the target FIRST and checks canFire / isInRange after
// (its walk_loop then walks the bot while the view stays on the enemy - on Plutonium a bot's movement is
// decoupled from its view). Here W follows the view: a bot that cannot shoot (no gun - the dll's test
// clients sometimes have none - an empty clip, a shotgun past its range) must NOT take the view or it
// drags itself off its path, so the canFire check comes first and the turn is skipped. BW's knife still
// comes before it (an empty clip can knife).
bots_aim_think_target( obj, aimspeed, curweap, eyePos, angles, adsAmount )
{
	skill = self.bots_skill;
	target = self.bot_target.entity;

	// diagnostics (bots_debug 3): why the trigger is not pulled - one line per bot per 2 s
	self.bots_aim_diag = 0;
	self.bots_aim_diag_cd = 0;
	self.bots_aim_diag_tt = obj.trace_time;
	self.bots_aim_diag_rt = skill.reaction_time;
	self.bots_aim_diag_ads = adsAmount;

	no_trace_time = obj.no_trace_time;
	last_pos = obj.last_seen_pos;
	aimoffset = ( isdefined( obj.aim_offset ) ? obj.aim_offset : ( 0, 0, 0 ) );
	dist = obj.dist;                     // squared, like BW
	bone = self.bots_aim_bone;

	if ( !isdefined( bone ) )
	{
		bone = "j_spineupper";
	}

	nadeAimOffset = self bots_aim_nade_offset( curweap, dist );

	// MELEE-ONLY BOTS (Infected zombies: no firearm, knife + throwing knife).
	// can_fire() is false for them by design, but they must still track the target and KNIFE it.
	// Until this block the function returned right at the gate, so a zombie never even looked at
	// its victim - it stood still and did nothing (live: 10 knife-only bots, 0 knife attempts).
	// Same decision as the stock one below (cone + distance + reaction time), just taken before
	// the fire gate. INFECT ZOMBIES ONLY: a SURVIVOR whose shotgun runs dry also has can_fire()
	// false, and he must reload, not knife - with this block open to everyone the survivors spent
	// the round knifing (live: 93 knife swings against 3 shots for one survivor).

	if ( !self bots_aim_can_fire( curweap ) && self bots_infect_zombie() )
	{
		if ( !self.bots_aim_knifing_after && obj.trace_time > skill.reaction_time && dist < BOTS_AIM_KNIFE_DIST2 && getdvarint( "bots_play_knife" ) )
		{
			// no line of sight at knife range: nothing to swing at
			if ( !no_trace_time )
			{
				face = bots_aim_tagpos( target, bone );
				face += aimoffset;
				cone = self bots_aim_conedot( face, eyePos, angles );

				if ( cone > BOTS_AIM_KNIFE_DOT )
				{
					self bots_aim_clear_after();
					self.bots_engaged = true;
					self thread bots_aim_knife( target );
					return 0;
				}

				// in range but not facing yet: turn towards it so the next tick can swing
				self.bots_engaged = true;
				self.bots_aim_diag = 4;   // melee-only: turning onto the target
				self thread bots_aim_lookat( face, aimspeed );
				return 0;
			}
		}

		self bots_aim_ads_hold( 0 );   // cannot shoot: BW walk_loop keeps walking - the view stays with the walk
		self.bots_aim_diag = 1;   // no gun / empty clip
		return 0;
	}

	// no line of sight: keep looking at where it was last seen, sights up while no_trace_ads_time lasts
	// (BW then cooks a frag / smoke at that spot - weapon layer, not ported)
	if ( no_trace_time )
	{
		if ( no_trace_time <= skill.no_trace_ads_time && self bots_aim_in_range( dist, curweap ) && self bots_aim_can_ads( dist, curweap ) )
		{
			self bots_aim_ads_hold( 1 );
		}
		else
		{
			self bots_aim_ads_hold( 0 );
		}

		self.bots_engaged = true;
		self.bots_aim_diag = 2;   // no LOS: looking at the last position
		self thread bots_aim_lookat( last_pos + ( 0, 0, self bots_aim_viewheight() + nadeAimOffset ), aimspeed );
		return 0;
	}

	if ( !obj.trace_time )
	{
		self.bots_aim_diag = 3;   // trace_time 0
		return 0;
	}

	// seen: the bone (+ the skill's aim offset, which closes over aim_offset_time)
	aimpos = bots_aim_tagpos( target, bone );
	aimpos += aimoffset;
	aimpos += ( 0, 0, nadeAimOffset );
	conedot = self bots_aim_conedot( aimpos, eyePos, angles );

	// BW: knife it when the view is on it, it is closer than the knife distance and we have reacted to it
	// INFECT: for a SURVIVOR this must not fire - the infected sprint (specialty_longersprint) and
	// are inside 128 units all the time, so the survivors spent the round knifing instead of
	// shooting (live: 8 survivors, 13 and 16 knife swings against 1 and 3 shots; "survivors have
	// no guns, knives only"). A shotgun point-blank beats a knife. Only the infected knife here
	// (their own gate is can_fire == false, see above); survivors keep shooting.
	if ( !self bots_infect_survivor() && !self.bots_aim_knifing_after && conedot > BOTS_AIM_KNIFE_DOT && dist < BOTS_AIM_KNIFE_DIST2 && obj.trace_time > skill.reaction_time && getdvarint( "bots_play_knife" ) )
	{
		self bots_aim_clear_after();
		self.bots_engaged = true;
		self thread bots_aim_knife( target );
		return 0;
	}

	if ( !self bots_aim_in_range( dist, curweap ) )
	{
		self.bots_aim_diag = 4;   // out of weapon range
		self bots_aim_ads_hold( 0 );   // e.g. a shotgun past 500 units: BW walks on - the view stays with the walk
		return 0;
	}

	self.bots_engaged = true;

	if ( isdefined( self.bots_aim_knifing_target ) && self.bots_aim_knifing_target == target )
	{
		face = bots_aim_tagpos( target, "j_spine4" );
		if ( isdefined( face ) )
		{
			self thread bots_aim_lookat( face, 0.05 );
		}
	}
	else if ( !nadeAimOffset && conedot > BOTS_AIM_SNAP_DOT && lengthsquared( aimoffset ) < 0.05 )
	{
		// already on it: a 1-step correction each tick keeps the crosshair locked (BW: time 0.05)
		self thread bots_aim_lookat( aimpos, 0.05 );
	}
	else
	{
		// the real turn: over aim_time, leading the target by its velocity
		self thread bots_aim_lookat( aimpos, aimspeed, target getvelocity(), 1 );
	}

	canADS = ( self bots_aim_can_ads( dist, curweap ) && conedot > BOTS_AIM_ADS_DOT );

	if ( canADS )
	{
		self bots_aim_ads_hold( 1 );

		if ( self.bots_aim_is_sniper )
		{
			self.bots_engaged = true;   // BW: a sniper notifies kill_goal - it stands still to scope (quickscope dropped)
		}
	}
	else
	{
		self bots_aim_ads_hold( 0 );
	}

	// BW reaction_time: visible time (trace_time) that must pass before the trigger is pulled
	if ( obj.trace_time <= skill.reaction_time )
	{
		self.bots_aim_diag = 5;   // still reacting
		return 0;
	}

	fired = 0;

	// the fire cone: no sights possible, or fully ADS'd (BW adsAmount >= 1.0), and the view is on it
	if ( ( !canADS || adsAmount >= 1.0 || self bots_aim_in_laststand() || self getstance() == "prone" ) && ( conedot > BOTS_AIM_FIRE_DOT || dist < BOTS_AIM_KNIFE_DIST2 ) && getdvarint( "bots_play_fire" ) )
	{
		self bots_aim_fire( curweap );
		fired = 1;
		self.bots_aim_fired_this_tick = 1;
	}
	else
	{
		self.bots_aim_diag_cd = conedot;
		self.bots_aim_diag = ( canADS && adsAmount < 1.0 ) ? 6 : 7;   // 6 = ADS not complete, 7 = not in the fire cone
	}

	// one diagnostics line per bot per 2 s (bots_debug 3): why no shot
	if ( isdefined( level.bots_log_gate ) && level.bots_log_gate >= 3 && ( !isdefined( self.bots_aim_diag_time ) || gettime() - self.bots_aim_diag_time > 2000 ) )
	{
		self.bots_aim_diag_time = gettime();
		setarchive( "printconsole", "BOTS: adiag " + self.name + " why=" + self.bots_aim_diag + " cone=" + self.bots_aim_diag_cd + " tt=" + self.bots_aim_diag_tt + " rt=" + self.bots_aim_diag_rt + " ads=" + self.bots_aim_diag_ads + " d=" + int( dist ) + " clip=" + self getweaponammoclip( curweap ) + " " + curweap );
	}

	self thread bots_aim_start_after( target );
	return fired;
}

// BW aim_loop(), the "isdefined( self.bot.after_target )" block. canFire / isInRange first (see the order
// note on bots_aim_think_target).
bots_aim_think_after( aimspeed, curweap, eyePos, angles, adsAmount )
{
	last_pos = self.bots_aim_after_pos;
	dist = distancesquared( self.origin, last_pos );   // squared (BW uses distancesquared here, dist elsewhere)

	if ( !self bots_aim_in_range( dist, curweap ) )
	{
		self bots_aim_ads_hold( 0 );
		return 0;
	}

	nadeAimOffset = self bots_aim_nade_offset( curweap, dist );
	aimpos = last_pos + ( 0, 0, self bots_aim_viewheight() + nadeAimOffset );
	conedot = self bots_aim_conedot( aimpos, eyePos, angles );

	self thread bots_aim_lookat( aimpos, aimspeed );

	canADS = ( self bots_aim_can_ads( dist, curweap ) && conedot > BOTS_AIM_ADS_DOT );

	if ( canADS )
	{
		self bots_aim_ads_hold( 1 );
	}
	else
	{
		self bots_aim_ads_hold( 0 );
	}

	if ( ( !canADS || adsAmount >= 1.0 || self bots_aim_in_laststand() || self getstance() == "prone" ) && ( conedot > BOTS_AIM_FIRE_DOT_AFTER || dist < BOTS_AIM_KNIFE_DIST2 ) && getdvarint( "bots_play_fire" ) )
	{
		self bots_aim_fire( curweap );
		self.bots_aim_fired_this_tick = 1;
		return 1;
	}

	return 0;
}

// BW aim_loop's nadeAimOffset: with a grenade (or throwing knife) in hand aim higher (dist is squared in BW,
// kept as is: a frag at 500 units gets +83 units, a grenade launcher round +15)
bots_aim_nade_offset( curweap, dist )
{
	if ( curweap == "none" )
	{
		return 0;
	}

	weapclass = weaponclass( curweap );

	if ( weapclass != "grenade" && curweap != "throwingknife_mp" )
	{
		return 0;
	}

	if ( maps\mp\_utility::getweaponclass( curweap ) == "weapon_projectile" )
	{
		return dist / 16000;
	}

	return dist / 3000;
}

// ================================================================================================
//  TARGET BOOKKEEPING - BW target_loop()'s per-enemy updates (the traces themselves stay in bots.gsc).
//  self.bots_aim_targets[entnum] = { time, trace_time, trace_time_f, no_trace_time, trace_time_time, dist,
//                                    last_seen_pos, rand, didlook, aim_offset, aim_offset_base }
// ================================================================================================

// BW createTargetObj()
bots_aim_create_target( theTime )
{
	obj = spawnstruct();
	obj.time = theTime;              // first sighting - BW target_loop skips targets younger than init_react_time
	obj.trace_time = 0;              // visible time (ms), weighted by distance - the reaction_time clock
	obj.trace_time_f = 0.0;
	obj.no_trace_time = 0;           // time since the last trace
	obj.trace_time_time = 0;
	obj.dist = 0;                    // squared
	obj.last_seen_pos = ( 0, 0, 0 );
	obj.rand = randomint( 100 );     // BW: the target's "luck" (strafe/jump/nade rolls)
	obj.didlook = false;
	obj.aim_offset = undefined;
	obj.aim_offset_base = undefined;

	return obj;
}

// BW updateAimOffset(): where the bot's aim is off by (aim_offset_amount units), closing over aim_offset_time
bots_aim_update_offset( obj, skill )
{
	if ( !isdefined( obj.aim_offset_base ) )
	{
		offsetAmount = skill.aim_offset_amount;

		if ( offsetAmount > 0 )
		{
			obj.aim_offset_base = ( randomfloatrange( 0 - offsetAmount, offsetAmount ), randomfloatrange( 0 - offsetAmount, offsetAmount ), randomfloatrange( 0 - offsetAmount, offsetAmount ) );
		}
		else
		{
			obj.aim_offset_base = ( 0, 0, 0 );
		}
	}

	aimDiffTime = skill.aim_offset_time * 1000.0;
	objCreatedFor = obj.trace_time;

	if ( objCreatedFor >= aimDiffTime )
	{
		offsetScalar = 0;
	}
	else
	{
		offsetScalar = 1 - objCreatedFor / aimDiffTime;
	}

	obj.aim_offset = obj.aim_offset_base * offsetScalar;
}

// BW target_loop(): every enemy's obj gets targetObjUpdateTraced (seen this tick) or targetObjUpdateNoTrace.
// "Seen" = bots.gsc's bots_watch_enemies() stamped self.bot_seen[entnum] within BOTS_AIM_SEEN_STALE_MS.
// Runs every aim tick (BW: every level.bots_target_update_interval, 50..800 ms).
bots_aim_update_targets( skill )
{
	if ( !isdefined( self.bot_seen ) )
	{
		return;   // bots_watch_enemies() has not run yet
	}

	now = gettime();

	// BW targetObjUpdateTraced: beyond dist_start the reaction clock runs slower, beyond dist_max not at all,
	// both scaled by the weapon's distance factor
	distClose = skill.dist_start * self.bots_aim_dist_multi;
	distClose = distClose * distClose;
	distMax = skill.dist_max * self.bots_aim_dist_multi;
	distMax = distMax * distMax;

	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];
		key = player getentitynumber();

		if ( player == self || ( level.teambased && player.team == self.team ) || player.sessionstate != "playing" || !isreallyalive( player ) )
		{
			// BW: dead / switched team -> forget it
			if ( isdefined( self.bots_aim_targets[ key ] ) )
			{
				self.bots_aim_targets[ key ] = undefined;
			}

			continue;
		}

		obj = self.bots_aim_targets[ key ];
		seen = self.bot_seen[ key ];
		visible = ( isdefined( seen ) && ( now - seen ) < BOTS_AIM_SEEN_STALE_MS );

		// bots_target_loop() stamps its own struct when it re-confirms the current target - accept that too
		if ( !visible && isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) && self.bot_target.entity == player && ( now - self.bot_target.last_seen ) < BOTS_AIM_SEEN_STALE_MS )
		{
			visible = true;
		}

		if ( visible )
		{
			if ( !isdefined( obj ) )
			{
				obj = self bots_aim_create_target( now );
				self.bots_aim_targets[ key ] = obj;
			}

			// targetObjUpdateTraced
			daDist = distancesquared( self.origin, player.origin );
			timeMulti = 1.0;

			if ( daDist > distMax )
			{
				timeMulti = 0;
			}
			else if ( daDist > distClose )
			{
				timeMulti = 1.0 - ( ( daDist - distClose ) / ( distMax - distClose ) );
			}

			obj.no_trace_time = 0;
			// BW: trace_time += int( deltaTime * timeMulti ) - accumulated in float here (a 50 ms tick would
			// truncate small timeMulti to nothing)
			obj.trace_time_f += BOTS_AIM_TICK_MS * timeMulti;
			obj.trace_time = int( obj.trace_time_f );
			obj.dist = daDist;
			obj.last_seen_pos = player.origin;
			obj.trace_time_time = now;

			self bots_aim_update_offset( obj, skill );
		}
		else if ( isdefined( obj ) )
		{
			// targetObjUpdateNoTrace
			obj.no_trace_time += BOTS_AIM_TICK_MS;
			obj.trace_time = 0;
			obj.trace_time_f = 0.0;
			obj.didlook = false;

			if ( obj.no_trace_time > skill.remember_time )
			{
				self.bots_aim_targets[ key ] = undefined;
			}
		}
	}
}

// the obj of the current target (BW: self.bot.target itself)
bots_aim_cur_obj()
{
	if ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) || !isdefined( self.bots_aim_targets ) )
	{
		return undefined;
	}

	return self.bots_aim_targets[ self.bot_target.entity getentitynumber() ];
}

// ================================================================================================
//  THE TURN - BW bot_lookat(). Angles only through setplayerangles() (contract rule 2).
//  Every call cancels the previous turn ("bots_aim_overlap"), so with a think every 50 ms the bot moves
//  1/steps of the remaining angle per tick, steps = aim_time * 20 - BW's exponential swing onto a target.
// ================================================================================================

bots_aim_lookat( pos, time, vel, doAimPredict )
{
	self notify( "bots_aim_overlap" );
	self endon( "bots_aim_overlap" );
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "spawned_player" );

	if ( ( isdefined( level.gameended ) && level.gameended ) || !maps\mp\_utility::gameflag( "prematch_done" ) || !getdvarint( "bots_play_aim" ) )
	{
		return;
	}

	if ( !isdefined( pos ) )
	{
		return;
	}

	if ( !isdefined( doAimPredict ) )
	{
		doAimPredict = 0;
	}

	if ( !isdefined( time ) )
	{
		time = 0.05;
	}

	if ( !isdefined( vel ) )
	{
		vel = ( 0, 0, 0 );
	}

	steps = int( time * 20 );

	if ( steps < 1 )
	{
		steps = 1;
	}

	myAngle = self getplayerangles();
	myEye = self geteye();

	if ( doAimPredict )
	{
		// account for our velocity, lead the target by where it will be when the turn ends
		myEye += ( self getvelocity() * 0.05 ) * ( steps - 1 );
		pos += ( vel * 0.05 ) * ( steps - 1 );
	}

	angles = vectortoangles( pos - myEye );
	x = bots_aim_clamp180( angles[ 0 ] - myAngle[ 0 ] ) / steps;
	y = bots_aim_clamp180( angles[ 1 ] - myAngle[ 1 ] ) / steps;

	for ( i = 0; i < steps; i++ )
	{
		pitch = bots_aim_clamp_pitch( bots_aim_clamp180( myAngle[ 0 ] + x ) );
		yaw = bots_aim_clamp180( myAngle[ 1 ] + y );
		myAngle = ( pitch, yaw, 0 );
		self setplayerangles( myAngle );   // BW: BotBuiltinBotAngles - the stock player method handles delta_angles itself
		wait 0.05;
	}
}

// BW uses angleclamp180() (a builtin here, not used by any shipped stock script): same thing inline
bots_aim_clamp180( a )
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

bots_aim_clamp_pitch( p )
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

// BW _bot_utility::getConeDot(): cos of the angle between the view and to - from
bots_aim_conedot( to, from, angles )
{
	return vectordot( vectornormalize( to - from ), anglestoforward( angles ) );
}

// BW getplayerviewheight() (a builtin no shipped stock script uses): the eye's height over the origin
bots_aim_viewheight()
{
	v = self geteye() - self getorigin();
	return v[ 2 ];
}

// ================================================================================================
//  WEAPON + FIRE - BW onWeaponChange / canFire / isInRange / canAds / botFire / pressFire / doSemiTime
// ================================================================================================

// BW onWeaponChange(): recompute the weapon facts only when the weapon changed
bots_aim_weapon_state( curweap )
{
	if ( isdefined( self.bots_aim_lastweap ) && self.bots_aim_lastweap == curweap )
	{
		return;
	}

	self.bots_aim_lastweap = curweap;
	self.bots_aim_full_auto = self bots_aim_is_full_auto( curweap );
	self.bots_aim_dist_multi = self bots_aim_dist_multi( curweap );
	self.bots_aim_is_sniper = self bots_aim_is_sniper( curweap );
	self.bots_aim_akimbo = issubstr( curweap, "_akimbo" );
}

// BW _bot_utility::WeaponIsFullAuto(): the weapon's second '_' token is in level.bots_fullautoguns
bots_aim_is_full_auto( weap )
{
	weaptoks = strtok( weap, "_" );

	if ( weaptoks.size < 2 )
	{
		return false;
	}

	return isdefined( level.bots_fullautoguns[ weaptoks[ 1 ] ] );
}

// BW SetWeaponDistMulti(): how far a weapon "reaches" for the reaction clock (always a float: the
// distance maths below divides)
bots_aim_dist_multi( weap )
{
	if ( weap == "none" )
	{
		return 1.0;
	}

	weapclass = weaponclass( weap );

	if ( weapclass == "rifle" )
	{
		return 0.9;
	}

	if ( weapclass == "smg" )
	{
		return 0.7;
	}

	if ( weapclass == "pistol" )
	{
		return 0.5;
	}

	return 1.0;
}

// BW IsWeapSniper()
bots_aim_is_sniper( weap )
{
	if ( weap == "none" )
	{
		return false;
	}

	return ( weaponclass( weap ) == "sniper" );
}

// BW canFire()
// INFECT roles. One place answers "who is this bot in the mode": a survivor (allies) or one of
// the infected (axis). Outside infect nobody is either, so every infect rule below is inert.
bots_infect_survivor()
{
	return ( level.gametype == "infect" && isdefined( self.team ) && self.team == "allies" );
}

bots_infect_zombie()
{
	return ( level.gametype == "infect" && isdefined( self.team ) && self.team == "axis" );
}

bots_aim_can_fire( curweap )
{
	if ( curweap == "none" )
	{
		return false;
	}

	if ( curweap == "riotshield_mp" )
	{
		return false;
	}

	// INFECT: the infected NEVER shoot - the knife is their weapon. Whatever the loadout puts in
	// their hands (a pistol with no ammo by default), a zeroed clip is not enough on its own:
	// the engine refills a secondary's reserve and the bot reloaded and fired anyway (live:
	// "clip=0 stock=0" then "reload" then "fired"). With this gate false the melee branch in
	// bots_aim_think_target() knifes the victim instead.
	if ( self bots_infect_zombie() )
	{
		return false;
	}

	return ( self getweaponammoclip( curweap ) > 0 );
}

// BW isInRange(). dist is squared.
bots_aim_in_range( dist, curweap )
{
	if ( curweap == "none" )
	{
		return false;
	}

	weapclass = weaponclass( curweap );

	if ( ( weapclass == "spread" || self.bots_aim_akimbo || curweap == "c4death_mp" ) && dist > BOTS_AIM_MAXSHOTGUN_DIST2 )
	{
		return false;
	}

	if ( curweap == "riotshield_mp" && dist > BOTS_AIM_KNIFE_DIST2 )
	{
		return false;
	}

	return true;
}

// BW canAds(). dist is squared. (No remote weapons here; BW's quickscope behavior is not ported.)
bots_aim_can_ads( dist, curweap )
{
	if ( curweap == "none" || curweap == "c4death_mp" )
	{
		return false;
	}

	if ( curweap == "c4_mp" )
	{
		return randomint( 2 );
	}

	if ( !getdvarint( "bots_play_ads" ) )
	{
		return false;
	}

	far = BOTS_AIM_NOADS_DIST2;

	if ( self maps\mp\_utility::_hasperk( "specialty_bulletaccuracy" ) )
	{
		far *= 1.4;
	}

	if ( dist < far )
	{
		return false;
	}

	weapclass = weaponclass( curweap );

	if ( weapclass == "spread" || weapclass == "grenade" )
	{
		return false;
	}

	if ( curweap == "riotshield_mp" )
	{
		return false;
	}

	if ( self.bots_aim_akimbo )
	{
		return false;
	}

	return true;
}

// BW _bot_utility::bw_inLastStand()
bots_aim_in_laststand()
{
	return ( isdefined( self.laststand ) && self.laststand );
}

// BW botFire(): full autos press every tick (the press cancels the previous release -> held), semi autos
// once per skill.semi_time. With BOTS_AIM_FIRE_VIA_WEAPON_LAYER 1 the trigger is bots_weapon.gsc's.
bots_aim_fire( curweap )
{
	self.bots_aim_last_fire = gettime();
	self.bots_aim_fire_calls = ( isdefined( self.bots_aim_fire_calls ) ? self.bots_aim_fire_calls + 1 : 1 );

	// diagnostics (bots_debug 3): the fire DECISION happened - one line per bot per 2 s
	if ( isdefined( level.bots_log_gate ) && level.bots_log_gate >= 3 && ( !isdefined( self.bots_aim_fire_diag_time ) || gettime() - self.bots_aim_fire_diag_time > 2000 ) )
	{
		self.bots_aim_fire_diag_time = gettime();
		setarchive( "printconsole", "BOTS: fire " + self.name + " calls=" + self.bots_aim_fire_calls + " fired=" + ( isdefined( self.bots_fire_count ) ? self.bots_fire_count : -1 ) + " auto=" + self.bots_aim_full_auto + " semi=" + self.bots_aim_semi + " clip=" + self getweaponammoclip( curweap ) + " stock=" + self getweaponammostock( curweap ) + " stance=" + self getstance() + " reload=" + ( isdefined( self.bots_reloading ) ? self.bots_reloading : -1 ) + " sprint=" + ( isdefined( self.bots_sprinting ) ? self.bots_sprinting : -1 ) );
	}

#if BOTS_AIM_FIRE_VIA_WEAPON_LAYER
	// the weapon layer's BW botFire: holds +attack for full autos, taps semi autos with its own timer
	self maps\mp\bots_weapon::bots_weapon_bot_fire( curweap );
#else
	if ( self.bots_aim_full_auto )
	{
		self thread bots_aim_press_fire();

		if ( self.bots_aim_akimbo )
		{
			self bots_aim_ads_hold( 1 );   // BW: akimbo needs the sights raised
		}

		return;
	}

	if ( self.bots_aim_semi )
	{
		return;
	}

	self thread bots_aim_press_fire();

	if ( self.bots_aim_akimbo )
	{
		self bots_aim_ads_hold( 1 );
	}

	self thread bots_aim_semi_time();
#endif
}

// BW _bot_utility::pressFire(): +attack for one tick, then -attack. The notify kills the previous press
// BEFORE it releases, so back-to-back presses hold the trigger for full autos.
bots_aim_press_fire()
{
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "bots_aim_fire" );
	self endon( "bots_aim_fire" );

	setarchive( "botaction", self getentitynumber(), "+attack" );
	// NOT BW (BW: one 50 ms tap): the dll keeps ONE button state per bot that the engine samples once per
	// server frame (50 ms). A tap of exactly one frame races that sample (seen live: +attack and -attack
	// landed inside the same frame -> no shot ever). Hold for 3 frames, release for 1 (semi-auto needs the edge).
	wait ( BOTS_AIM_TICK * 3 );
	setarchive( "botaction", self getentitynumber(), "-attack" );
	wait BOTS_AIM_TICK;
}

// BW doSemiTime(): no rapid fire on semi autos - skill.semi_time between shots
bots_aim_semi_time()
{
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "bots_aim_semi" );
	self endon( "bots_aim_semi" );

	self.bots_aim_semi = true;
	wait self.bots_skill.semi_time;
	self.bots_aim_semi = false;
}

// BW pulses +ads for 50 ms every tick (pressADS). Here the sights are held while wanted; the time since
// +ads was pressed stands in for playerads() (bots_aim_ads_amount()).
bots_aim_ads_hold( on )
{
	if ( on )
	{
		if ( !self.bots_aim_ads_held )
		{
			self.bots_aim_ads_held = true;
			self.bots_aim_ads_since = gettime();
			setarchive( "botaction", self getentitynumber(), "+ads" );
		}

		return;
	}

	if ( self.bots_aim_ads_held )
	{
		self.bots_aim_ads_held = false;
		self.bots_aim_ads_since = undefined;
		setarchive( "botaction", self getentitynumber(), "-ads" );
	}
}

// BW: self playerads() (0..1, unverified on Tekno) - 0 until BOTS_AIM_ADS_FULL_MS after +ads, then 1
bots_aim_ads_amount()
{
	if ( !self.bots_aim_ads_held )
	{
		return 0;
	}

	if ( gettime() - self.bots_aim_ads_since < BOTS_AIM_ADS_FULL_MS )
	{
		return 0;
	}

	return 1;
}

// BW start_bot_after_target(): keep firing at where the target was for skill.shoot_after_time
bots_aim_start_after( who )
{
	self endon( "death" );
	self endon( "disconnect" );

	self.bots_aim_after_ent = who getentitynumber();
	self.bots_aim_after_pos = who.origin;

	self notify( "bots_aim_after_stop" );
	self endon( "bots_aim_after_stop" );

	wait self.bots_skill.shoot_after_time;

	self.bots_aim_after_ent = undefined;
	self.bots_aim_after_pos = undefined;
}

// BW clear_bot_after_target()
bots_aim_clear_after()
{
	self.bots_aim_after_ent = undefined;
	self.bots_aim_after_pos = undefined;
	self notify( "bots_aim_after_stop" );
}

// ================================================================================================
//  BONE SELECTION - BW updateBones(): every bone_update_interval (or on a new enemy) a random bone from
//  the skill's list. Easy bots aim at the spine upper / ankles, hard ones at the head (BW's presets).
// ================================================================================================

bots_aim_update_bones()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		// BW bw_waittill_any_timeout( bone_update_interval, "new_enemy" ): the timer dies on "new_enemy",
		// bots_aim_on_new_enemy() raises the same "bots_aim_bone_pick" for that case
		self thread bots_aim_bone_timer( self.bots_skill.bone_update_interval );
		self waittill( "bots_aim_bone_pick" );

		if ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) )
		{
			continue;
		}

		bones = self.bots_skill.bones_list;

		if ( !isdefined( bones ) || !bones.size )
		{
			self.bots_aim_bone = undefined;
			continue;
		}

		self.bots_aim_bone = bones[ randomint( bones.size ) ];
	}
}

bots_aim_bone_timer( interval )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "new_enemy" );   // a new enemy re-rolls the bone itself (bots_aim_on_new_enemy) - this timer is dropped

	wait interval;
	self notify( "bots_aim_bone_pick" );
}

// ================================================================================================
//  ON A NEW ENEMY - BW onNewEnemy(): thread watchToLook() once per target, plus the bone re-roll.
//  "new_enemy" is notified by bots_target_loop() in bots.gsc when the target changes.
// ================================================================================================

bots_aim_on_new_enemy()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		self waittill( "new_enemy" );

		self notify( "bots_aim_bone_pick" );   // updateBones: a new enemy gets a new bone right away

		obj = self bots_aim_cur_obj();

		if ( !isdefined( obj ) || obj.didlook )
		{
			continue;
		}

		self thread bots_aim_watch_to_look();
	}
}

// BW watchToLook(): once the bot has really seen its new enemy (a trace, and it has not reacted to it yet)
// it jump-shots with behavior.jump percent chance (BW's drop-shot half needs prone - dropped, dll has no button)
bots_aim_watch_to_look()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "new_enemy" );

	for ( ;; )
	{
		obj = self bots_aim_cur_obj();

		if ( !isdefined( obj ) )
		{
			break;
		}

		if ( obj.didlook )
		{
			wait 0.05;
			continue;
		}

		if ( obj.no_trace_time )
		{
			wait 0.05;
			continue;   // not seen yet
		}

		obj.didlook = true;
		curweap = self getcurrentweapon();

		if ( curweap == "" )
		{
			curweap = "none";
		}

		if ( obj.dist > BOTS_AIM_MAXSHOTGUN_DIST2 * 2 )
		{
			continue;
		}

		if ( obj.dist <= BOTS_AIM_KNIFE_DIST2 )
		{
			continue;
		}

		if ( !self bots_aim_can_fire( curweap ) )
		{
			continue;
		}

		if ( !self bots_aim_in_range( obj.dist, curweap ) )
		{
			continue;
		}

		self bots_aim_weapon_state( curweap );

		if ( self.bots_aim_is_sniper )
		{
			continue;
		}

		if ( randomint( 100 ) > self.bots_skill.behavior.jump )
		{
			continue;
		}

		if ( !getdvarint( "bots_play_jumpdrop" ) )
		{
			continue;
		}

		if ( isdefined( self.bots_aim_jump_time ) && gettime() - self.bots_aim_jump_time <= BOTS_AIM_JUMP_COOLDOWN_MS )
		{
			continue;
		}

		if ( obj.rand <= self.bots_skill.behavior.strafe )
		{
			if ( self getstance() != "stand" )
			{
				continue;
			}

			self.bots_aim_jump_time = gettime();
			self thread bots_aim_jump();
		}
	}
}

// BW jump(): stand up first if needed, then +gostand for one tick (the dll's only stand / jump button)
bots_aim_jump()
{
	self endon( "death" );
	self endon( "disconnect" );
	slot = self getentitynumber();

	if ( self getstance() != "stand" )
	{
		setarchive( "botaction", slot, "+gostand" );
		wait 0.05;
		setarchive( "botaction", slot, "-gostand" );
		wait 1;
	}

	setarchive( "botaction", slot, "+gostand" );
	wait 0.05;
	setarchive( "botaction", slot, "-gostand" );
}

// ================================================================================================
//  KNIFE - BW knife() / do_knife_target(). +melee is a plain press (the dll's reachable function slot has
//  no "botmeleeparams"); while it lasts the aim snaps to j_spine4 (bots_aim_think_target).
// ================================================================================================

bots_aim_knife( target )
{
	self endon( "death" );
	self endon( "disconnect" );
	self notify( "bots_aim_knife" );
	self endon( "bots_aim_knife" );
	slot = self getentitynumber();

	self thread bots_aim_knife_target( target );

	self.bots_aim_knifing = true;
	self.bots_aim_knifing_after = true;
	setarchive( "printconsole", "BOTS: knife " + self.name + " -> " + target.name );

	// THE VICTIM GOES INTO THE COMMAND. IW5 takes the knife's target from usercmd+0x20 (11-bit
	// entnum, read only while the melee button is down); a "+melee" without it is a shove, not a
	// stab - live: 205 zombie swings, 0 kills, the victim merely knocked back. The dll writes the
	// target only while +melee is held, so name it one frame BEFORE the press. Function slot
	// (setarchive), like every other bot op: the method path never reaches the dispatcher.
	setarchive( "botmeleeparams", slot, target getentitynumber(), int( distance( target.origin, self.origin ) ) );
	setarchive( "botaction", slot, "+melee" );
	wait 0.05;
	setarchive( "botaction", slot, "-melee" );

	self.bots_aim_knifing = false;

	wait 1;

	self.bots_aim_knifing_after = false;
}

// BW do_knife_target(): the aim-at-the-bone check uses this to snap to the spine; the engine's own melee
// decides whether the lunge connects (BotBuiltinBotMeleeParams dropped - see the header)
bots_aim_knife_target( target )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "bots_aim_knife" );

	self.bots_aim_knifing_target = undefined;

	if ( self getstance() == "prone" || self bots_aim_in_laststand() )
	{
		return;
	}

	if ( !isdefined( target ) || !isplayer( target ) || !isreallyalive( target ) )
	{
		return;
	}

	if ( distance( target.origin, self.origin ) > 128.0 )   // iw5 hardcodes this ._.
	{
		return;
	}

	self.bots_aim_knifing_target = target;

	wait 1;

	self.bots_aim_knifing_target = undefined;
}

// The bone query needs a skeleton: a dead / connecting / freshly-kicked entity has none -
// gettagorigin then prints "AimTarget_GetTagPos cannot find tag" spam and returns a garbage
// point (bots stare at nothing). Falls back to the entity origin: slightly lower aim, no spam.
bots_aim_tagpos( target, bone )
{
	if ( !isdefined( target ) || !isdefined( target.sessionstate ) || target.sessionstate != "playing" || !maps\mp\_utility::isreallyalive( target ) )
	{
		return target getorigin();
	}

	pos = target gettagorigin( bone );

	if ( !isdefined( pos ) || ( pos[ 0 ] == 0 && pos[ 1 ] == 0 && pos[ 2 ] == 0 ) )
	{
		return target getorigin();
	}

	return pos;
}
