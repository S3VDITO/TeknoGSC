// bots_weapon.gsc - Bot Warfare's WEAPON handling for the TeknoMW3 port: fire discipline, reload,
// weapon change, stance, sprint. One more file next to bots.gsc (join / spawn), bots_nav.gsc (path).
//
// Ported from ineedbots' Bot Warfare for IW5:
//   _bot_internal.gsc : onWeaponChange, reload_watch, sprint_watch, check_reload, reload_thread, reload,
//                       stance, stance_loop, setBotWantSprint, botFire, doSemiTime, canFire, canAds,
//                       isInRange, SetWeaponDistMulti, IsWeapSniper and the fire tail of aim_loop
//   _bot_script.gsc   : bot_weapon_think (its forced branch), fire_current_weapon
//   _bot_utility.gsc  : WeaponIsFullAuto, getConeDot, bwArrRemove, bw_waittill_any_timeout, pressFire / pressADS
//   _bot.gsc          : level.bots_fullautoguns and the level.bots_*distance values (as #defines)
//
// Primitives are the only thing that differs from BW (see the TeknoGSC README): every function is
// bots_weapon_* (rule 1), buttons go through setarchive( "botaction", slot, ... ) (rule 3), BW's
// self.bot.* struct is self.bots_* (rule 8). No angles are written from this file, no movement either:
// bots_movetowards owns botmovement, bots_aim owns setplayerangles.
//
// ================================================================================================
//  WIRING INTO bots.gsc - NOT applied, bots.gsc is untouched. Exactly these edits:
//
//   1. with the other includes at the top:     #include maps\mp\bots_weapon;
//   2. in bots_init(), after the waypointusage setup:
//          maps\mp\bots_weapon::bots_weapon_init();
//   3. in bots_think(), next to the aim thread line (`self thread bots_aim();` in f530ec7; it becomes
//      `self thread maps\mp\bots_aim::bots_aim_spawn();` once bots_aim.gsc is wired in):
//          self thread bots_weapon_spawn();
//   4. in bots_aim(), the fire block. THIS:
//
//          if ( dot >= BOTS_FIRE_DOT && dist < BOTS_FIRE_RANGE )
//          {
//              setarchive( "botaction", slot, "+attack" );
//              self.bot_firing = true;
//
//              if ( dist > BOTS_ADS_RANGE )
//              {
//                  setarchive( "botaction", slot, "+ads" );   // BW pressADS: "+ads"
//              }
//          }
//          else if ( isdefined( self.bot_firing ) )
//          {
//              setarchive( "botaction", slot, "-attack" );
//              setarchive( "botaction", slot, "-ads" );
//              self.bot_firing = undefined;
//          }
//
//      BECOMES THIS (the two setarchive lines are the change, the rest of the block goes):
//
//          if ( dot >= BOTS_FIRE_DOT && dist < BOTS_FIRE_RANGE )
//          {
//              self bots_weapon_fire( target );      // was: setarchive( "botaction", slot, "+attack" );
//          }
//          else
//          {
//              self bots_weapon_stopfire();          // was: setarchive( "botaction", slot, "-attack" );
//          }
//
//      bots_weapon_fire() re-checks the cone, the ranges and the ADS gate with BW's own numbers, so the
//      caller's test is only a pre-filter (BOTS_FIRE_DOT 0.985 is looser than BW's 0.99, so BW wins).
//      BOTS_ADS_RANGE and self.bot_firing are then unused. It has to be called at least every 150 ms
//      while firing (bots_aim: every 50 ms). The `continue` paths above the block (no target, target
//      dead) need no extra call: bots_weapon_watch() releases trigger and ADS 200 ms after the last
//      bots_weapon_fire(), and bots_weapon_release_on_death() does it on death.
//
//      bots.gsc was being edited while this file was written (uncommitted working tree, 01:17-01:25):
//      there the block is an aim probe with "// TEST: firing disabled" where +attack was, and the else
//      branch still sends -attack. The same two lines apply there: self bots_weapon_fire( target ) where
//      the +attack was (firing comes back through it, with the discipline), self bots_weapon_stopfire()
//      instead of the -attack.
//
//      KNOWN LIMITATION in the committed bots.gsc, not fixed here: bots_dowalk re-presses W (botmovement
//      127) and bots_movetowards rewrites the yaw every 50 ms while bots_aim zeroes the movement and
//      writes the target yaw every 50 ms. The dll makes a bot sprint whenever W is held, so the weapon
//      keeps dropping and the aim never settles: the discipline is right, but shots will mostly not
//      land until bots_movetowards yields to a live self.bot_target.entity (BW walk_loop returns when it
//      has a target it can fire at). The working tree already carries such a yield (bots_can_engage in
//      bots_movetowards) - unverified here.
// ================================================================================================
//
// WHAT IS DIFFERENT FROM BW, AND WHY  (each one is marked NOT BW in the code)
//   * +attack / +ads are re-sent on every call instead of BW's 50 ms taps: the dll keeps ONE button
//     state per bot per frame, a tap would leave the bit set anyway.
//   * Semi-auto: BW waits skill.semi_time between taps. Here a tap is press, BOTS_SEMI_TIME, release,
//     BOTS_SEMI_RELEASE, because the engine has to see a frame with the trigger released between two
//     presses (semi-auto weapons fire on the press edge). 5 taps a second at most. Slower than BW,
//     unverified.
//   * "fire only when playerads() >= 1.0": playerads() is not used by any stock script here, so the
//     ADS raise is timed (BOTS_ADS_FULL_MS). Approximation, unverified.
//   * Empty magazine in a fight: BW only has the safe top-up reload (clip < 50 %, no target, 2.5 s
//     after the last shot). Added: clip == 0 -> reload at once; no reserve either -> change to a
//     loaded primary (BW bot_weapon_think, forced branch), else a loaded pistol.
//   * check_reload: one thread stamps bots_last_fire on every engine "weapon_fired", one polls every
//     0.5 s. Same condition as BW's reload_thread without a thread per shot.
//   * Stance: +gocrouch / +goprone are NOT EFFECTIVE with the dll as of commit f530ec7 - its button
//     table (loader/botcmd.c ButtonBit) has no entry for either, so both are ignored. They are sent
//     anyway (only when the wanted stance changes), so the port works once the two bits are added.
//   * Sprint is implicit: the dll ORs the sprint bit whenever forward > 40, so a bot sprints every
//     time it walks. BW's sprint() tap is dropped, setBotWantSprint is kept as state only.
//
// WHAT OTHER FILES MAY CALL
//   self bots_weapon_fire( target [, aimpos ] )     every aim tick while the crosshair should be on the enemy
//                                                  (aimpos: the caller's own aim point, else j_head)
//   self bots_weapon_stopfire()                      every aim tick it should not (trigger only - see there)
//   self bots_weapon_bot_fire( curweap )            only the trigger, for an aim layer with its own fire
//                                                  decision (bots_aim.gsc: BOTS_AIM_FIRE_VIA_WEAPON_LAYER 1)
//   self thread bots_weapon_fire_current_weapon()    hold the trigger regardless of aim (BW fire_current_weapon)
//   self bots_weapon_stop_firing_weapon()            end that
//   self bots_weapon_can_sprint( curweap, node )     BW's sprint eligibility, for bots_movetowards
//   state for whoever ports the rest of BW (the BW names in brackets):
//     self.bots_sprinting [bot.issprinting]  bots_sprint_end [bot.sprintendtime]  bots_wantsprint [bot.wantsprint]
//     self.bots_reloading [bot.isreloading]  bots_stance  bots_climbing [bot.climbing]
//     self.bots_full_auto [bot.is_cur_full_auto]  bots_akimbo [bot.is_cur_akimbo]  bots_sniper [bot.is_cur_sniper]
//     self.bots_cur_weapon  bots_dist_multi [bot.cur_weap_dist_multi]  bots_last_fire [bot.last_fire_time]
//
// DROPPED FROM BW (and why)
//   onLastStand / bw_inLastStand, watchUsingRemote, javelin / UAV / remote-tank handling: no killstreaks
//     or remotes are driven for the bots here; the last-stand and remote branches of aim_loop are moot
//   knife(), the aim_loop knife test: bots_movetowards owns +melee (its stuck handling)
//   grenades (frag / smoke, botThrowGrenade, watchGrenadeFire): other area
//   doReloadCancel / bot_weapon_think's random and vehicle switches, changeToWeapon's wait loop: only the
//     forced no-ammo branch is ported
//   _hasperk( "specialty_bulletaccuracy" ) x1.4 on the ADS distance, c4 random ADS, the riot-shield stance
//     rule (hasriotshieldequipped is not a stock field), quickscope behavior, skill.aim_offset /
//   aim_offset_time (aim wobble), no_trace_* (shooting at a lost target's last position): they belong
//     to aiming / targeting, or need state this port does not keep
//   bw_waittill_any_timeout as a general helper: one notify is enough here (bots_weapon_wait)
//
// NOT VERIFIED (needs a live server; nothing here was run against the game)
//   * that "+reload" really reloads for a bot (the dll accepts the op; the engine effect is untested)
//   * that the engine notifies weapon_change / weapon_fired / reload_start / reload / sprint_begin /
//     sprint_end for dll-spawned bots (all six are in iw5mp_server.exe and the stock _weapons.gsc
//     waits for four of them on players) and that the spawn loadout is reported through weapon_change
//     (bots_weapon_on_change_poll covers it if not)
//   * switchtoweapon() from a bot, BOTS_ADS_FULL_MS, BOTS_SEMI_RELEASE, the server frame rate
//   * the iw5_ weapon-name prefix is confirmed only for "iw5_smaw_mp" (stock _weapons.gsc); the
//     full-auto test also accepts the unprefixed spelling
//   * the wiring was compiled against the COMMITTED bots.gsc (f530ec7). The uncommitted working tree
//     of 01:17-01:25 does not compile at all, with or without this file: bots_can_engage() uses
//     BOTS_FIRE_RANGE above its #define (gsc-tool's preprocessor is order-sensitive), so the loader
//     would skip bots.gsc entirely. The four #defines have to move above their first use.
// ================================================================================================

// isreallyalive() is a SCRIPT function of the stock _utility (not a builtin, whatever rule 9 says),
// called fully qualified below (rule 10)
#include maps\mp\_utility;

// ----------------------------------------------------------------------------------------------
//  Tunables. BW's values. Every *_SQ is a SQUARED distance: BW squares level.bots_*distance once in
//  its init and compares it with distancesquared() (self.bot.target.dist is distancesquared too).
// ----------------------------------------------------------------------------------------------
#define BOTS_SEMI_TIME 0.1               // NOT BW (BW: skill.semi_time 0.05): how long a semi-auto tap holds the trigger.
                                        // 0.1 s so the press always covers a server frame (the same reason bots.gsc holds
                                        // +melee / +gostand for 0.1-0.4 s); a 50 ms press can fall between two frames
#define BOTS_SEMI_RELEASE 0.1            // NOT BW: released frames between two taps (0.1 s = safe to 10 fps)
#define BOTS_RELOAD_HOLD 0.1             // NOT BW (BW: 0.05): +reload held long enough to cover a server frame
#define BOTS_ADS_FULL_MS 350             // NOT BW (BW: playerads() >= 1.0): ms after the first +ads until "aimed"
#define BOTS_FIRE_CONE 0.99              // BW aim_loop: conedot > 0.99 to fire at a seen target
#define BOTS_ADS_CONE 0.75               // BW: canADS = canAds( dist ) && conedot > 0.75
#define BOTS_ADS_MIN_DIST_SQ 40000       // level.bots_noadsdistance 200, squared: no ADS closer than this
#define BOTS_MAX_SHOTGUN_DIST_SQ 250000  // level.bots_maxshotgundistance 500, squared
#define BOTS_MAX_KNIFE_DIST_SQ 16384     // level.bots_maxknifedistance 128, squared: fire whatever the cone
#define BOTS_MIN_SPRINT_DIST_SQ 99225    // level.bots_minsprintdistance 315, squared
#define BOTS_SPRINT_PCT 50               // BW behavior.sprint
#define BOTS_CROUCH_PCT 10               // BW behavior.crouch
#define BOTS_SPRINT_SPAWN_MS 5000        // BW: twice the sprint chance for 5 s after spawn
#define BOTS_SPRINT_AGAIN_MS 2000        // BW: no new sprint within 2 s of the last sprint end
#define BOTS_WANT_SPRINT_S 10            // BW setBotWantSprint: the intent lasts 10 s or until kill_goal
#define BOTS_RELOAD_DELAY_MS 2500        // BW reload_thread: 2.5 s after the last shot before a safe reload
#define BOTS_RELOAD_WATCH_S 7.5          // BW reload_watch: give up on a reload after 7.5 s
#define BOTS_FIRE_WATCH_MS 200           // NOT BW: release the trigger this long after the last fire() call
#define BOTS_RELOAD_REQ_MS 500           // NOT BW: no second +reload within this time
#define BOTS_NOAMMO_RETRY_MS 2000        // NOT BW: re-think an empty gun at most every 2 s

bots_weapon_init()
{
	// BW's switches, read on every fire / ADS decision. bots_weapon_dvar_on() counts a missing dvar as on.
	// Registered before the early return: bots_aim.gsc's init may build the gun table first.
	setdvarifuninitialized( "bots_play_fire", "1" );
	setdvarifuninitialized( "bots_play_ads", "1" );
	setdvarifuninitialized( "bots_play_reload", "1" );
	level.bots_play_reload = getdvarint( "bots_play_reload" );

	// Bot Warfare _bot.gsc: the full-auto guns, keyed by the token after "iw5_" ("iw5_ak47_mp" -> "ak47").
	// Every gun that is not in this table is fired semi-auto (tapped). Killstreak guns last.
	if ( isdefined( level.bots_fullautoguns ) )
	{
		return;
	}

	level.bots_fullautoguns = [];
	level.bots_fullautoguns[ "fmg9" ] = 1;
	level.bots_fullautoguns[ "skorpion" ] = 1;
	level.bots_fullautoguns[ "mp9" ] = 1;
	level.bots_fullautoguns[ "g18" ] = 1;
	level.bots_fullautoguns[ "mp5" ] = 1;
	level.bots_fullautoguns[ "m9" ] = 1;
	level.bots_fullautoguns[ "p90" ] = 1;
	level.bots_fullautoguns[ "pp90m1" ] = 1;
	level.bots_fullautoguns[ "ump45" ] = 1;
	level.bots_fullautoguns[ "mp7" ] = 1;
	level.bots_fullautoguns[ "ak47" ] = 1;
	level.bots_fullautoguns[ "m4" ] = 1;
	level.bots_fullautoguns[ "fad" ] = 1;
	level.bots_fullautoguns[ "acr" ] = 1;
	level.bots_fullautoguns[ "scar" ] = 1;
	level.bots_fullautoguns[ "g36c" ] = 1;
	level.bots_fullautoguns[ "cm901" ] = 1;
	level.bots_fullautoguns[ "aa12" ] = 1;
	level.bots_fullautoguns[ "m60" ] = 1;
	level.bots_fullautoguns[ "mk46" ] = 1;
	level.bots_fullautoguns[ "pecheneg" ] = 1;
	level.bots_fullautoguns[ "sa80" ] = 1;
	level.bots_fullautoguns[ "mg36" ] = 1;
	level.bots_fullautoguns[ "ak74u" ] = 1;
	level.bots_fullautoguns[ "25mm" ] = 1;
	level.bots_fullautoguns[ "40mm" ] = 1;
	level.bots_fullautoguns[ "105mm" ] = 1;
	level.bots_fullautoguns[ "remote" ] = 1;
}

// ================================================================================================
//  PER-BOT THREADS - one thread from bots_think() per spawn (it dies with the bot, bots_input re-threads
//  bots_think on the next spawned_player). BW onPlayerSpawned + spawned(), weapon part.
// ================================================================================================

bots_weapon_spawn()
{
	self endon( "death" );
	self endon( "disconnect" );

	self bots_weapon_reset();

	self thread bots_weapon_on_change();        // BW onWeaponChange
	self thread bots_weapon_reload_watch();     // BW reload_watch
	self thread bots_weapon_sprint_watch();     // BW sprint_watch
	self thread bots_weapon_fired_watch();      // engine "weapon_fired" -> bots_last_fire (feeds check_reload)
	self thread bots_weapon_check_reload();     // BW check_reload + reload_thread
	self thread bots_weapon_stance();           // BW stance + stance_loop
	self thread bots_weapon_watch();            // NOT BW: trigger release for callers that forget stopfire
	self thread bots_weapon_release_on_death(); // contract rule 7: a dead bot must not hold fire
	self thread bots_weapon_recovery_watch();   // NOT BW: ladder/mantle weapon-loss recovery (holds "none")
}

// NOT BW: WEAPON-LOSS RECOVERY. After ladders/mantles the engine sometimes commits weapon 0
// ("emptiness in the hands", seen live on dome ladders with 17 bots) and never re-raises.
// Track the last real weapon; when an alive bot holds "none" for over a second, re-give it
// through the dll botweapon path (no GSC switchtoweapon thread-abort risk).
bots_weapon_recovery_watch()
{
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		wait 0.5;

		// NOTE: this gate deliberately has NO infect-zombie skip - the "emptiness in hands"
		// engine bug (ladders/mantles strip the held weapon) hits zombies too, and without
		// the recovery their pistol vanished for the rest of the life (the "zombies lose
		// their gun" report). The fiddle-prone paths (out_of_ammo / reload) stay gated.
		if ( !isdefined( self.sessionstate ) || self.sessionstate != "playing" )
		{
			continue;
		}

		cur = self getcurrentweapon();

		if ( isdefined( cur ) && cur != "none" && cur != "" )
		{
			self.bots_last_real_weap = cur;
			self.bots_none_since = -1;
			continue;
		}

		if ( !isdefined( self.bots_none_since ) || self.bots_none_since < 0 )
		{
			self.bots_none_since = gettime();   // arm: the engine gets a second to re-raise on its own
			continue;
		}

		if ( gettime() - self.bots_none_since < 1000 )
		{
			continue;
		}

		self.bots_none_since = -1;
		weap = undefined;

		if ( isdefined( self.bots_last_real_weap ) && self.bots_last_real_weap != "none" && self.bots_last_real_weap != "" )
		{
			weap = self.bots_last_real_weap;
		}

		if ( !isdefined( weap ) )
		{
			continue;   // never held a weapon this life (an unarmed spawn): not the ladder bug
		}

		slot = self getentitynumber();
		setarchive( "printconsole", "BOTS: weapon recovery " + maps\mp\bots::bots_name( self ) + " -> " + weap );
		self giveweapon( weap );
		setarchive( "botweapon", slot, weap );   // dll path: held until the engine commits it
	}
}

// BW resetBotVars(), the weapon / stance / sprint part
bots_weapon_reset()
{

	self.bots_cur_weapon = "none";
	self.bots_full_auto = 0;
	self.bots_akimbo = 0;
	self.bots_sniper = 0;
	self.bots_dist_multi = 1;

	self.bots_reloading = 0;
	self.bots_reload_req = -1;
	self.bots_sprinting = 0;
	self.bots_sprint_end = -1;
	self.bots_wantsprint = 0;

	self.bots_semi_time = 0;
	self.bots_last_fire = gettime();
	self.bots_fire_tick = -1;
	self.bots_fire_count = 0;   // per life; logged for the first 3 shots and in the death line
	self.bots_ads_since = -1;
	self.bots_spawn_time = gettime();
	self.bots_stance = "stand";
	self.bots_climbing = 0;
	self.bots_noammo_time = -1;
}

// ----------------------------------------------------------------------------------------------
//  WEAPON CHANGE - BW onWeaponChange / WeaponIsFullAuto / SetWeaponDistMulti / IsWeapSniper
// ----------------------------------------------------------------------------------------------

// BW: the current weapon first, then every engine "weapon_change" (the new weapon is its one argument;
// the stock _weapons.gsc waits for the same notify).
bots_weapon_on_change()
{
	self endon( "disconnect" );
	self endon( "death" );

	self bots_weapon_set_flags( self getcurrentweapon() );
	self thread bots_weapon_on_change_poll();

	for ( ;; )
	{
		self waittill( "weapon_change", newWeapon );
		self bots_weapon_set_flags( newWeapon );
	}
}

// NOT BW: whether the engine reports the spawn loadout through weapon_change is unverified, so also
// refresh whenever getcurrentweapon() is not the weapon the flags were built for.
bots_weapon_on_change_poll()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		wait 1;
		cur = self getcurrentweapon();

		if ( cur != self.bots_cur_weapon )
		{
			self bots_weapon_set_flags( cur );
		}
	}
}

bots_weapon_set_flags( weap )
{
	self.bots_cur_weapon = weap;
	self.bots_full_auto = bots_weapon_is_full_auto( weap );
	self.bots_dist_multi = bots_weapon_dist_multi( weap );
	self.bots_sniper = bots_weapon_is_sniper( weap );
	self.bots_akimbo = issubstr( weap, "_akimbo" );
}

// BW WeaponIsFullAuto: the token after the first "_". IW5 guns are "iw5_<name>_mp" (the stock
// _weapons.gsc names "iw5_smaw_mp"), so that is the gun's name. An unprefixed "ak47_mp" would hand
// back "mp" - then try the token before "_mp", so both spellings work.
bots_weapon_is_full_auto( weap )
{
	toks = strtok( weap, "_" );

	if ( toks.size < 2 )
	{
		return 0;
	}

	if ( isdefined( level.bots_fullautoguns[ toks[ 1 ] ] ) )
	{
		return 1;
	}

	if ( isdefined( level.bots_fullautoguns[ toks[ toks.size - 2 ] ] ) )
	{
		return 1;
	}

	return 0;
}

// BW SetWeaponDistMulti: the factor the targeting code applies to skill.dist_start / dist_max
// (kept for whoever ports target_loop; not used in this file)
bots_weapon_dist_multi( weap )
{
	if ( weap == "none" )
	{
		return 1;
	}

	switch ( weaponclass( weap ) )
	{
		case "rifle":
			return 0.9;

		case "smg":
			return 0.7;

		case "pistol":
			return 0.5;

		default:
			return 1;
	}
}

// BW IsWeapSniper
bots_weapon_is_sniper( weap )
{
	if ( weap == "none" )
	{
		return 0;
	}

	return ( weaponclass( weap ) == "sniper" );
}

// ----------------------------------------------------------------------------------------------
//  RELOAD - BW reload_watch / check_reload / reload_thread / reload
// ----------------------------------------------------------------------------------------------

// BW reload_watch: the engine's "reload_start" begins it; "reload" (per shell on a shotgun) or a
// 7.5 s timeout ends it, a full clip ends it early.
bots_weapon_reload_watch()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		self waittill( "reload_start" );
		self.bots_reloading = 1;

		// one line per reload: the proof in gsc_hook.log that +reload reached the engine
		weap = self getcurrentweapon();
		clip = self getweaponammoclip( weap );
		endtime = gettime() + int( BOTS_RELOAD_WATCH_S * 1000 );
		setarchive( "printconsole", "BOTS: reload " + self.name + " " + weap + " clip=" + int( clip ) );

		for ( ;; )
		{
			// BW: wait for the engine's "reload" (per shell on a shotgun) or 7.5 s, done when the clip is full.
			// NOT BW: the clip is also looked at every 0.25 s (is "reload" really the end of it here? is
			// it notified for a bot at all?) and a weapon change ends it: switching cancels a reload.
			res = self bots_weapon_wait( "reload", 0.25 );

			cur = self getcurrentweapon();

			if ( cur != weap )
			{
				break;
			}

			if ( self getweaponammoclip( cur ) >= weaponclipsize( cur ) )
			{
				break;
			}

			if ( res == "timeout" && gettime() >= endtime )
			{
				break;
			}
		}

		self.bots_reloading = 0;
	}
}

// The engine notifies "weapon_fired" once per shot (the stock _weapons.gsc reads the weapon from it).
// BW spawns a reload_thread per notify; this just stamps the time, bots_weapon_check_reload reads it.
bots_weapon_fired_watch()
{
	self endon( "disconnect" );
	self endon( "death" );

	self.bots_fire_count = 0;

	for ( ;; )
	{
		self waittill( "weapon_fired" );
		self.bots_last_fire = gettime();
		self.bots_fire_count++;

		// one line for the first 3 SHOTS of each life (an engine event, never per frame: full-auto would
		// otherwise log ~100 lines/s and the synchronous file write froze the server before)
		if ( self.bots_fire_count <= 3 )
		{
			setarchive( "printconsole", "BOTS: fired " + self.name + " #" + self.bots_fire_count + " " + self getcurrentweapon() );
		}
	}
}

// BW check_reload: BW runs it on every weapon_fired and every 5 s without one; polled every 0.5 s.
bots_weapon_check_reload()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		wait 0.5;

		// INFECT ZOMBIE: the empty pistol is BY DESIGN - no reload thinking, ever
		if ( maps\mp\bots_aim::bots_infect_zombie() )
			continue;

		self bots_weapon_safe_reload();
	}
}

// BW reload_thread: BOTS_RELOAD_DELAY_MS after the last shot, with no target and reserve ammo, top the
// magazine up when it is under half full.
bots_weapon_safe_reload()
{
	if ( self.bots_reloading )
	{
		return;
	}

	if ( gettime() - self.bots_last_fire < BOTS_RELOAD_DELAY_MS )
	{
		return;
	}

	if ( isdefined( level.gameended ) && level.gameended )
	{
		return;
	}

	// BW: isdefined( self.bot.target ) - bots_target_loop keeps a lost target for BOTS_REMEMBER_MS
	if ( isdefined( self.bot_target ) )
	{
		return;
	}

	cur = self getcurrentweapon();

	if ( cur == "" || cur == "none" )
	{
		return;
	}

	if ( !self getweaponammostock( cur ) )
	{
		return;
	}

	maxsize = weaponclipsize( cur );
	cursize = self getweaponammoclip( cur );

	// BW: cursize / maxsize < 0.5, in integers
	if ( maxsize > 0 && cursize * 2 < maxsize )
	{
		self bots_weapon_try_reload();
	}
}

// One request point for both reload reasons. reload_start follows +reload a frame or two later, so
// do not ask twice for the same magazine.
bots_weapon_try_reload()
{
	if ( self.bots_reloading )
	{
		return;
	}

	if ( self.bots_reload_req != -1 && gettime() - self.bots_reload_req < BOTS_RELOAD_REQ_MS )
	{
		return;
	}

	self thread bots_weapon_reload();
}

// BW reload(): a +reload tap. A newer request replaces this one.
bots_weapon_reload()
{
	self endon( "death" );
	self endon( "disconnect" );

	self notify( "bots_reload" );
	self endon( "bots_reload" );

	slot = self getentitynumber();
	self.bots_reload_req = gettime();

	// dvar gate (diagnostics / server admins): bots_play_reload 0 = the dll never gets +reload from us
	if ( isdefined( level.bots_play_reload ) && !level.bots_play_reload )
	{
		return;
	}

	setarchive( "botaction", slot, "+reload" );
	wait BOTS_RELOAD_HOLD;
	setarchive( "botaction", slot, "-reload" );
}

// ----------------------------------------------------------------------------------------------
//  SPRINT - BW sprint_watch / setBotWantSprint. On this engine sprint is implicit: loader/botcmd.c ORs
//  the sprint bit into every usercmd with forward > 40, so a bot sprints whenever it walks. BW's
//  sprint() ("+sprint" for 50 ms) is dropped - it would change nothing.
// ----------------------------------------------------------------------------------------------

// BW sprint_watch: the engine's sprint_begin / sprint_end tells what the game is really doing
bots_weapon_sprint_watch()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		self waittill( "sprint_begin" );
		self.bots_sprinting = 1;
		self waittill( "sprint_end" );
		self.bots_sprinting = 0;
		self.bots_sprint_end = gettime();
	}
}

// BW setBotWantSprint: the movement thread may run at full speed while the engine reports sprinting,
// for BOTS_WANT_SPRINT_S or until kill_goal (bots_think notifies it when it re-plans). State only
// here: bots_movetowards always pushes 127, so nothing reads it yet.
bots_weapon_want_sprint()
{
	self endon( "disconnect" );
	self endon( "death" );

	self notify( "bots_want_sprint" );
	self endon( "bots_want_sprint" );

	self.bots_wantsprint = 1;
	self bots_weapon_wait( "kill_goal", BOTS_WANT_SPRINT_S );
	self.bots_wantsprint = 0;
}

// ----------------------------------------------------------------------------------------------
//  STANCE - BW stance / stance_loop. BW re-runs it on "new_static_waypoint"; here bots_dowalk advances
//  self.bot_next, so it runs whenever that changes. NOT EFFECTIVE until the dll knows gocrouch / goprone.
// ----------------------------------------------------------------------------------------------

bots_weapon_stance()
{
	self endon( "disconnect" );
	self endon( "death" );

	lastnode = -2;

	for ( ;; )
	{
		wait 0.25;

		// INFECT ZOMBIE: never crouch/prone - a crawling zombie is a standing zombie's cousin
		if ( maps\mp\bots_aim::bots_infect_zombie() )
			continue;

		node = -1;

		if ( isdefined( self.bot_next ) )
		{
			node = self.bot_next;
		}

		if ( node == lastnode )
		{
			continue;
		}

		lastnode = node;
		self bots_weapon_stance_loop( node );
	}
}

// BW stance_loop: the stance the next waypoint asks for, then the sprint decision
bots_weapon_stance_loop( node )
{
	self.bots_climbing = 0;

	toStance = "stand";

	// BW: level.waypoints[next_wp].type, "crouch" when it has none
	if ( node != -1 && isdefined( level.waypoints[ node ] ) )
	{
		if ( isdefined( level.waypoints[ node ].type ) )
		{
			toStance = level.waypoints[ node ].type;
		}
		else
		{
			toStance = "crouch";
		}
	}

	if ( toStance == "stand" && randomint( 100 ) <= BOTS_CROUCH_PCT )
	{
		toStance = "crouch";
	}

	// BW also crouches behind a riot shield aimed at a player: self.hasriotshieldequipped is not a
	// stock field here and BW never sets it, so that rule is dropped.

	if ( toStance == "climb" )
	{
		self.bots_climbing = 1;
		toStance = "stand";
	}

	if ( toStance != "stand" && toStance != "crouch" && toStance != "prone" )
	{
		toStance = "crouch";   // grenade / claymore / javelin / ... nodes
	}

	// BW stand() / crouch() / prone(), sent on a change only. The dll ignores gocrouch / goprone today.
	if ( toStance != self.bots_stance )
	{
		self.bots_stance = toStance;
		slot = self getentitynumber();

		if ( toStance == "stand" )
		{
			setarchive( "botaction", slot, "-gocrouch" );
			setarchive( "botaction", slot, "-goprone" );
		}
		else if ( toStance == "crouch" )
		{
			setarchive( "botaction", slot, "+gocrouch" );
			setarchive( "botaction", slot, "-goprone" );
		}
		else
		{
			setarchive( "botaction", slot, "-gocrouch" );
			setarchive( "botaction", slot, "+goprone" );
		}
	}

	// --- the sprint decision (BW stance_loop tail). It only sets state here - see the note above. ---
	curweap = self getcurrentweapon();
	time = gettime();
	chance = BOTS_SPRINT_PCT;

	if ( time - self.bots_spawn_time < BOTS_SPRINT_SPAWN_MS )
	{
		chance *= 2;
	}

	if ( toStance != "stand" || self.bots_reloading || self.bots_sprinting )
	{
		return;
	}

	if ( randomint( 100 ) > chance )
	{
		return;
	}

	if ( !self bots_weapon_can_sprint( curweap, node ) )
	{
		return;
	}

	self thread bots_weapon_want_sprint();
}

// BW stance_loop tail, as a predicate for bots_movetowards (which pushes 127 regardless today): no
// target the gun could shoot, the last sprint ended over 2 s ago, the goal lies within a 0.75 cone
// ahead and the way ahead is open for 315 units.
bots_weapon_can_sprint( curweap, node )
{
	if ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) && self bots_weapon_can_fire( curweap ) && self bots_weapon_is_in_range( distancesquared( self getorigin(), self.bot_target.entity getorigin() ), curweap ) )
	{
		return 0;
	}

	if ( self.bots_sprint_end != -1 && gettime() - self.bots_sprint_end < BOTS_SPRINT_AGAIN_MS )
	{
		return 0;
	}

	if ( node == -1 || !isdefined( level.waypoints[ node ] ) )
	{
		return 0;
	}

	goal = level.waypoints[ node ].origin;
	eye = self geteye();
	angles = self getplayerangles();
	ahead = bullettrace( eye, eye + anglestoforward( angles ) * 1024, false, self );

	if ( distancesquared( self getorigin(), ahead[ "position" ] ) < BOTS_MIN_SPRINT_DIST_SQ )
	{
		return 0;
	}

	return ( self bots_weapon_cone_dot( goal, self getorigin(), angles ) >= 0.75 );
}

// ----------------------------------------------------------------------------------------------
//  FIRE DISCIPLINE - the tail of BW aim_loop, plus canFire / canAds / isInRange / botFire / doSemiTime
//  and _bot_utility getConeDot / pressFire / pressADS
// ----------------------------------------------------------------------------------------------

// BW canFire: a weapon, not the shield, rounds in the clip
bots_weapon_can_fire( weap )
{
	if ( weap == "none" )
	{
		return 0;
	}

	if ( issubstr( weap, "riotshield" ) )
	{
		return 0;
	}

	return ( self getweaponammoclip( weap ) > 0 );
}

// BW canAds: ADS only past BOTS_ADS_MIN_DIST_SQ, never shotguns / grenades / the shield / akimbo
bots_weapon_can_ads( dist, weap )
{
	if ( weap == "none" || weap == "" )
	{
		return 0;
	}

	if ( !self bots_weapon_dvar_on( "bots_play_ads" ) )
	{
		return 0;
	}

	if ( dist < BOTS_ADS_MIN_DIST_SQ )
	{
		return 0;
	}

	weapclass = weaponclass( weap );

	if ( weapclass == "spread" || weapclass == "grenade" )
	{
		return 0;
	}

	if ( issubstr( weap, "riotshield" ) )
	{
		return 0;
	}

	if ( issubstr( weap, "_akimbo" ) )
	{
		return 0;
	}

	return 1;
}

// BW isInRange: shotguns and akimbo only close in, the shield only at knife range
bots_weapon_is_in_range( dist, weap )
{
	if ( weap == "none" )
	{
		return 0;
	}

	weapclass = weaponclass( weap );

	if ( ( weapclass == "spread" || issubstr( weap, "_akimbo" ) ) && dist > BOTS_MAX_SHOTGUN_DIST_SQ )
	{
		return 0;
	}

	if ( issubstr( weap, "riotshield" ) && dist > BOTS_MAX_KNIFE_DIST_SQ )
	{
		return 0;
	}

	return 1;
}

// BW getConeDot: 1 = dead centre of the view
bots_weapon_cone_dot( to, from, angles )
{
	return vectordot( vectornormalize( to - from ), anglestoforward( angles ) );
}

// Call every aim tick while the crosshair should be on the enemy, bots_weapon_stopfire() when not.
// Returns 1 if the trigger was pulled this tick. aimpos is optional: the point the caller is aiming
// at (bots_aim.gsc picks a bone and adds a skill offset) - without it, BW's j_head.
//
// BW, for a target that is being seen: canFire && isInRange; ADS when canAds(dist) && conedot > 0.75;
// fire when ( !canADS || fully aimed || prone ) && ( conedot > 0.99 || closer than a knife thrust ).
bots_weapon_fire( target, aimpos )
{
	if ( !isdefined( target ) || !maps\mp\_utility::isreallyalive( target ) )
	{
		return 0;
	}

	if ( !self bots_weapon_dvar_on( "bots_play_fire" ) )
	{
		return 0;
	}

	curweap = self getcurrentweapon();

	// nothing wired bots_weapon_spawn() yet: do not die on an undefined field, start from defaults
	if ( !isdefined( self.bots_full_auto ) )
	{
		self bots_weapon_reset();
		self bots_weapon_set_flags( curweap );
	}

	// NOT BW: an empty magazine in a fight. BW's canFire is false here and nothing happens until
	// check_reload (up to 7.5 s - the 5 s check plus the 2.5 s wait - and only without a target).
	if ( !self bots_weapon_can_fire( curweap ) )
	{
		if ( curweap != "none" && self getweaponammoclip( curweap ) <= 0 )
		{
			self bots_weapon_out_of_ammo( curweap );
		}

		return 0;
	}

	eye = self geteye();
	angles = self getplayerangles();

	if ( !isdefined( aimpos ) )
	{
		aimpos = target gettagorigin( "j_head" );

		if ( target.sessionstate != "playing" || !maps\mp\_utility::isreallyalive( target ) )
		{
			aimpos = target getorigin();   // no skeleton: aim at the body, skip the tag spam
		}
	}

	dist = distancesquared( self getorigin(), target getorigin() );   // BW self.bot.target.dist: squared
	conedot = self bots_weapon_cone_dot( aimpos, eye, angles );

	if ( !self bots_weapon_is_in_range( dist, curweap ) )
	{
		return 0;
	}

	canads = ( self bots_weapon_can_ads( dist, curweap ) && conedot > BOTS_ADS_CONE );

	if ( canads )
	{
		// BW: a sniper that can ADS also notifies kill_goal (stops walking). Not ported: kill_goal makes
		// bots_cleanup_astar free the path and bots_think re-plan - in the middle of a fight here.
		self bots_weapon_press_ads();
		aimed = ( gettime() - self.bots_ads_since >= BOTS_ADS_FULL_MS );   // BW: playerads() >= 1.0
	}
	else
	{
		self bots_weapon_release_ads();
		aimed = 1;
	}

	if ( !aimed && self getstance() != "prone" )
	{
		return 0;
	}

	if ( !( conedot > BOTS_FIRE_CONE || dist < BOTS_MAX_KNIFE_DIST_SQ ) )
	{
		return 0;
	}

	self bots_weapon_bot_fire( curweap );
	return 1;
}

// Release the trigger now. ADS is deliberately NOT released here: bots_aim alternates fire() and
// stopfire() every tick while the crosshair wobbles around its dot threshold, and BW keeps the scope
// up through that (it presses ADS for a 0.75 cone, far looser than its 0.99 fire cone). ADS is let go
// by bots_weapon_watch() 200 ms after the last fire() instead.
bots_weapon_stopfire()
{
	setarchive( "botaction", self getentitynumber(), "-attack" );
}

// NOT BW: BW's pressFire() is a 50 ms tap renewed on every aim tick, so a caller that simply stops
// aiming stops firing. Here +attack / +ads stay set until cleared: release them BOTS_FIRE_WATCH_MS after
// the last fire request (a trigger press, an ADS press while the aim settles, or the end of a
// semi-auto tap) unless told earlier.
bots_weapon_watch()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		wait 0.1;

		if ( self.bots_fire_tick != -1 && gettime() - self.bots_fire_tick > BOTS_FIRE_WATCH_MS )
		{
			self bots_weapon_release_all();
		}
	}
}

// trigger, scope, and the timers that go with them
bots_weapon_release_all()
{
	slot = self getentitynumber();
	setarchive( "botaction", slot, "-attack" );
	setarchive( "botaction", slot, "-ads" );
	self.bots_ads_since = -1;
	self.bots_fire_tick = -1;
}

// contract rule 7: a dead bot must not keep +attack / +ads / a half-pressed +reload into its next spawn
bots_weapon_release_on_death()
{
	self endon( "disconnect" );
	self waittill( "death" );
	self bots_weapon_release_all();
	setarchive( "botaction", self getentitynumber(), "-reload" );
}

// BW botFire: full auto holds the trigger, semi-auto taps it no faster than skill.semi_time.
// BW presses ADS with the trigger for akimbo weapons, kept.
// bots_aim.gsc can pull the trigger through this one (its BOTS_AIM_FIRE_VIA_WEAPON_LAYER 1) with its
// own fire decision, so it must not depend on bots_weapon_spawn() having run.
bots_weapon_bot_fire( weap )
{
	if ( !isdefined( self.bots_full_auto ) )
	{
		self bots_weapon_reset();
		self bots_weapon_set_flags( self getcurrentweapon() );
	}

	if ( self.bots_full_auto )
	{
		self bots_weapon_press_fire();

		if ( self.bots_akimbo )
		{
			self bots_weapon_press_ads();
		}

		return;
	}

	if ( self.bots_semi_time )
	{
		return;
	}

	self bots_weapon_press_fire();   // the press is now, the thread below does the release
	self.bots_semi_time = 1;         // set here, before the thread: one tap at a time, always

	if ( self.bots_akimbo )
	{
		self bots_weapon_press_ads();
	}

	self thread bots_weapon_do_semi_time();
}

// BW doSemiTime (self.bot.semi_time for skill.semi_time). Here the thread also ends the tap: hold
// BOTS_SEMI_TIME, release, keep it released BOTS_SEMI_RELEASE so the engine gets a frame without the
// trigger between two presses (semi-auto weapons fire on the press edge). The thread owns the flag
// for the whole tap (a weapon change does not cut it short: an interrupted tap would leave +attack
// set for a caller without the watchdog), and its end counts as a fire request for bots_weapon_watch().
bots_weapon_do_semi_time()
{
	self endon( "death" );
	self endon( "disconnect" );

	slot = self getentitynumber();
	wait BOTS_SEMI_TIME;
	setarchive( "botaction", slot, "-attack" );
	wait BOTS_SEMI_RELEASE;
	self.bots_semi_time = 0;
	self.bots_fire_tick = gettime();
}

// BW pressFire / pressADS, without the auto-release: +attack / +ads is re-sent on every call.
bots_weapon_press_fire()
{
	setarchive( "botaction", self getentitynumber(), "+attack" );
	self.bots_fire_tick = gettime();
}

bots_weapon_press_ads()
{
	setarchive( "botaction", self getentitynumber(), "+ads" );
	self.bots_fire_tick = gettime();   // an ADS press is a fire request: keeps bots_weapon_watch() off while the aim settles

	// the start of this ADS, for the timed "fully aimed" test
	if ( !isdefined( self.bots_ads_since ) || self.bots_ads_since == -1 )
	{
		self.bots_ads_since = gettime();
	}
}

bots_weapon_release_ads()
{
	setarchive( "botaction", self getentitynumber(), "-ads" );
	self.bots_ads_since = -1;
}

// ----------------------------------------------------------------------------------------------
//  OUT OF AMMO - NOT BW (the trigger), BW bot_weapon_think's forced branch (the switch)
// ----------------------------------------------------------------------------------------------

// Reserve left -> reload at once. Nothing left at all -> change weapon. Thought at most every 2 s.
bots_weapon_out_of_ammo( curweap )
{
	// INFECT ZOMBIE: the empty pistol is the melee prop, not an emergency - weapon-switching
	// here made the zombie stop and fiddle with guns mid-chase (the "bots stand" report)
	if ( maps\mp\bots_aim::bots_infect_zombie() )
		return;

	now = gettime();

	if ( self.bots_noammo_time != -1 && now - self.bots_noammo_time < BOTS_NOAMMO_RETRY_MS )
	{
		return;
	}

	self.bots_noammo_time = now;

	if ( self getweaponammostock( curweap ) > 0 )
	{
		self bots_weapon_try_reload();
		return;
	}

	self thread bots_weapon_change_to_loaded( curweap );
}

// BW bot_weapon_think_loop, forced branch (the current gun has no ammo at all): a random loaded
// primary, never the current one / none / the lock-on launchers. BW stops there; NOT BW: with no
// loaded primary, fall back to a loaded pistol-class secondary, otherwise the bot stands with an
// empty gun until it dies.
bots_weapon_change_to_loaded( curweap )
{
	self endon( "death" );
	self endon( "disconnect" );

	// NOT BW: getweaponslistprimaries / getweaponslistall are Plutonium builtins (not on this engine), and the
	// GSC switchtoweapon aborts the calling thread when the weapon is not in ps+0x274 (rizin, botcmd.c
	// "WEAPON SELECT"). Pick from the class loadout we wrote, switch through the dll primitive.
	lo = level.bots_loadouts[ self getentitynumber() % level.bots_loadouts.size ];
	weap = self bots_weapon_pick_loaded( [ lo[ 0 ] + "_mp" ], curweap, 0 );

	if ( weap == "" )
	{
		weap = self bots_weapon_pick_loaded( [ lo[ 1 ] + "_mp" ], curweap, 1 );
	}

	if ( weap == "" )
	{
		return;
	}

	setarchive( "botweapon", self getentitynumber(), weap );
	setarchive( "printconsole", "BOTS: switch " + self.name + " " + curweap + " -> " + weap );
}

// one random loaded gun from list; pistolsOnly restricts getweaponslistall() to sidearms
bots_weapon_pick_loaded( list, curweap, pistolsOnly )
{
	while ( isdefined( list ) && list.size )
	{
		weapon = list[ randomint( list.size ) ];
		list = bots_weapon_remove( list, weapon );

		if ( !isdefined( weapon ) || weapon == "none" || weapon == "" || weapon == curweap )
		{
			continue;
		}

		// BW: never the lock-on launchers (the guns carry an iw5_ prefix here, so match the stem)
		if ( issubstr( weapon, "javelin" ) || issubstr( weapon, "stinger" ) || issubstr( weapon, "riotshield" ) )
		{
			continue;
		}

		if ( pistolsOnly )
		{
			weapclass = weaponclass( weapon );

			if ( weapclass != "pistol" && weapclass != "smg" )
			{
				continue;
			}
		}

		if ( !self hasweapon( weapon ) )
		{
			continue;
		}

		if ( self getweaponammoclip( weapon ) + self getweaponammostock( weapon ) <= 0 )
		{
			continue;
		}

		return weapon;
	}

	return "";
}

// BW bwArrRemove
bots_weapon_remove( arr, val )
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

// ----------------------------------------------------------------------------------------------
//  KEEP FIRING - BW _bot_script::fire_current_weapon: the trigger stays on until told to stop, the
//  weapon changes or the bot dies. No aim discipline in it (BW has none) - the caller points the gun.
//  Semi-auto guns are tapped by bots_weapon_bot_fire.
// ----------------------------------------------------------------------------------------------

bots_weapon_fire_current_weapon()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "weapon_change" );
	self endon( "bots_stop_firing_weapon" );

	for ( ;; )
	{
		curweap = self getcurrentweapon();

		if ( self bots_weapon_can_fire( curweap ) )
		{
			self bots_weapon_bot_fire( curweap );
		}

		wait 0.1;
	}
}

// BW "stop_firing_weapon": ends bots_weapon_fire_current_weapon() and clears trigger and scope
bots_weapon_stop_firing_weapon()
{
	self notify( "bots_stop_firing_weapon" );
	self bots_weapon_release_all();
}

// ----------------------------------------------------------------------------------------------
//  HELPERS
// ----------------------------------------------------------------------------------------------

// BW dvar switch (bots_play_fire / bots_play_ads): a dvar that was never registered counts as on,
// so the file also works without bots_weapon_init()
bots_weapon_dvar_on( dvar )
{
	val = getdvar( dvar );

	if ( val == "" )
	{
		return 1;
	}

	return ( getdvarint( dvar ) != 0 );
}

// BW bw_waittill_any_timeout with one notify: waits for the notify `msg` on self or `timeout` seconds,
// returns "notify" or "timeout". Same idiom as common_scripts\utility: two short threads, one struct.
bots_weapon_wait( msg, timeout )
{
	sig = spawnstruct();
	self thread bots_weapon_wait_forward( sig, msg );
	sig thread bots_weapon_wait_timer( timeout );
	sig waittill( "result", res );
	return res;
}

bots_weapon_wait_forward( sig, msg )
{
	self endon( "death" );
	self endon( "disconnect" );
	sig endon( "result" );

	self waittill( msg );
	sig notify( "result", "notify" );
}

bots_weapon_wait_timer( timeout )
{
	self endon( "result" );

	wait timeout;
	self notify( "result", "timeout" );
}
