// bots_chat.gsc - Bot Warfare's CHATTER for the TeknoMW3 port: the kill / death / game-start / game-end / nuke one-liners,
// the CoD4-style voice quickmessages and the "threw a grenade" line, said through the stock player methods sayall() /
// sayteam() with BW's chances and delays. One more file next to bots.gsc (join / spawn / walk), bots_nav.gsc (path),
// bots_aim.gsc (view + trigger), bots_weapon.gsc (reload / stance), bots_objective.gsc (goals), bots_grenade.gsc (grenades).
//
// Ported from ineedbots' Bot Warfare for IW5 - upstream github.com/ineedbots/iw5_bot_warfare @ 3d28b61 (2026-12-13),
// maps/mp/bots/_bot_chat.gsc (Author: INeedGames, Date: 05/09/2022). The older copy in examples/bot_warfare has no chat
// file, so the upstream tree is the source. BW is permissive (credit only): keep this credit and the hidden line in
// bots_chat_quickmessage, which is BW's own.
//
//   BW                                                                -> here
//   init(): dvar bots_main_chat (default 1.0); onBotConnected: "bot_connected" -> start_chat_threads() per bot
//                                                   -> bots_chat_init (the dvar), bots_chat_spawn (the threads, on the FIRST spawn)
//   BotDoChat( chance, string, isTeam ): bots_main_chat is a RATE (chance * mod; 0 = mute, >= 100 = every line),
//     sayteam() when isTeam, else sayall()
//                                                   -> bots_chat_say + bots_chat_out (plus the NOT BW limiter, the empty-line
//                                                      guard and the bots_chat_mode fallback)
//   start_killed_watch: the engine's "killed_enemy" (the stock _damage.gsc notifies it on the killer) -> one thread per
//     streak step since the last kill (bot_chat_streak) + bot_chat_killed_watch( self.lastkilledplayer ): 42 lines,
//     chance 5, said 1-3 s after the kill
//                                                   -> bots_chat_killed_watch, bots_chat_streak, bots_chat_killed
//   start_death_watch: "death" -> bot_chat_death_watch( self.lastattacker, last kill streak ): 68 lines, chance 8,
//     said 1-3 s after the death
//                                                   -> bots_chat_death_watch, bots_chat_death
//   start_startgame_watch: 0-8 s after the thread starts one line for the gametype (war / dom / sd / dd / sab / ctf /
//     dm / koth / gtnw), chance 7                   -> bots_chat_startgame
//   start_endgame_watch: level "game_ended" -> 0-10 s later one line, chance 20: team won (21 lines) / lost (21) / draw (8)
//     through the stock _gamescore::getwinningteam(), FFA (20) naming the best / worst player by score
//                                                   -> bots_chat_endgame, bots_chat_endgame_lines
//   start_onnukecall_watch + bot_onnukecall_watch: level.nukeincoming -> one line, chance 30, then the nuke timer + 5 s
//                                                   -> bots_chat_nuke_watch, bots_chat_nuke_lines
//   start_random_chat: every second a 1 % roll, then a 1 % roll while alive -> doQuickMessage
//                                                   -> bots_chat_random
//   doQuickMessage: 5 of 11 -> a CoD4-style voice quickmessage (mp_cmd_suppressfire "Suppressing fire!", mp_cmd_followme
//     "Follow Me!", mp_stm_enemyspotted "Enemy spotted!", mp_cmd_fallback "Fall back!", mp_stm_needreinforcements "Need
//     reinforcements!") through the STOCK maps\mp\gametypes\_quickmessages::doquickmessage with its saveheadicon /
//     restoreheadicon around it; else 1 % -> the hidden line BW spells letter by letter through keyCodeToString
//                                                   -> bots_chat_quickmessage
//   start_chat_watch: BW's own channel (BotNotifyBotEvent -> notify( "bot_event", msg, a..g )) -> bot_chat_nade_watch
//     (go / start, 10 %), bot_chat_throwback_watch (start / stop, 10 %), bot_chat_camp_watch (go / start / stop, 10 %),
//     bot_chat_follow_watch (start / stop, 10 %), bot_chat_stuck_watch (20 %), bot_chat_heard_target_watch (start / stop, 5 %)
//                                                   -> bots_chat_watch on the notify "bots_event" (same message names and
//                                                      argument order), the six handlers as bots_chat_<name>
//   _bot_utility getMapName( mapname ) (mp_dome -> "Dome", else the codename - a BW script function, not a builtin)
//                                                   -> bots_chat_mapname
//
// BW IW5 HAS NO CHAT TABLES AND NO "bots_play_chat" / "bots_chat_delay". The quickmessage categories (attack, confirm,
// negative, grenade, need_backup, sniper, funny ...) are the stock CoD4 quickmessage MENUS, not BW's: BW - IW3, IW4 and
// IW5 alike - keeps its lines inline in switches and has exactly one dvar, bots_main_chat. Ported the same way, so every
// BW probability (the randomint range of each switch, the empty slots included) is exact.
//
// TRIGGERS - BW's choice is notifies, no callback hook. BW IW5 hooks level.callbackPlayerKilled / callbackPlayerDamage
// nowhere: it waits for the engine's "death" on the bot, for "killed_enemy" (notified by the stock
// maps\mp\gametypes\_damage.gsc on the killer next to the kill score - the same code threads maps\mp\_events::killedplayer,
// which sets the killer's lastkilledplayer at once), for level "game_ended", for level.nukeincoming, and for its own
// bot_event. Ported exactly like that. BW IW5 has NO line for seeing an enemy, for being hit, or for a teammate dying:
// bots.gsc's "new_enemy" is therefore wired to nothing (the only enemy line is the "Enemy spotted!" quickmessage of the
// random roll). The grenade line hangs on the engine's "grenade_fire" ( grenade, weapon ) on the bot, the notify
// bots_grenade.gsc already watches.
//
// PRIMITIVES (the TeknoGSC README): self sayteam( text ) / self sayall( text ) - stock IW5 player methods, used by the stock
// maps\mp\gametypes\_quickmessages.gsc (doquickmessage: sayall when level.quickmessagetoall, else sayteam). Verified in the
// stock IW5 script source (Plutonium's dump of the retail scripts, github.com/SkyN9ne/Plutonium-IW5-GSC @ 42f3db2:
// _quickmessages.gsc lines 192 / 203, and the five sound aliases above in its quickcommands / quickstatements). The local
// stock dump (custom_scripts/stock, 9 gscbin files, no _globallogic) carries no sayall / sayteam string and the game's
// common_mp.ff is compressed, so it could not answer the question. gsc-tool 1.6.2 resolves EVERY call against its
// game-derived builtin list and stops on a name it does not know ("couldn't determine function call type" - that is how
// getMapName below was caught), so the clean compile is positive evidence that sayall / sayteam / iprintlnbold / isstring
// are registered IW5 builtins. Fallback (the task's "if it does not exist"): dvar bots_chat_mode 1 prints every line with
// the stock global iprintlnbold( name + ": " + text ) instead - one switch, no rebuild. No menus anywhere: the quickmessage
// is the stock server-side function, never a menu response. Logging: one printconsole per line SAID (bots_chat_debug), never
// per roll, never per tick (contract rule 6).
//
// COMPILED CLEAN with the task's exact command (gsc-tool 1.6.2.364, -g iw5 -s pc -i server, the local stock dump as -w):
// zero errors. The only include is maps\mp\_utility, so no sibling gscbin was needed in the workdir.
//
// ================================================================================================
//  WIRING INTO bots.gsc - NOT applied, bots.gsc is untouched. Exactly these two lines:
//
//   1. bots_init(), in the "Bot Warfare subsystems" block, after
//          maps\mp\bots_grenade::bots_grenade_init();
//      (examples/bots/bots.gsc working-tree line 79, HEAD 1ed9e21 line 78 - the file is being edited by others while this was
//      written, so the anchor line is what counts; optionally followed by its own
//          setarchive( "printconsole", "BOTS: chat init ok" );       like the four above it):
//          maps\mp\bots_chat::bots_chat_init();
//   2. bots_think(), right after   self thread maps\mp\bots_grenade::bots_grenade_spawn();   (working tree 626, HEAD 625):
//          self thread maps\mp\bots_chat::bots_chat_spawn();
//   No #include in bots.gsc is needed: both are fully qualified far calls (like the bots_aim / bots_objective lines).
//   Without line 1 everything still runs: bots_chat_spawn() calls bots_chat_init() on the first spawn, so the dvar defaults
//   appear a few seconds into the match (a server.cfg that sets bots_main_chat before that wins either way).
//
//   OPTIONAL EMITTERS for the other ported layers - one line each, NOT applied (nothing in the port emits "bots_event" yet,
//   so those BW lines never come up; kill / death / grenade / start / end / nuke / random chat need none of them). Each is
//   BW's own event, same message name and argument order, for the channel bots_chat_watch() listens to:
//     bots.gsc bots_movetowards, stuck branch, after   stucks++;   (working tree 436, HEAD 435):
//          self notify( "bots_event", "stuck" );
//     bots_grenade.gsc bots_grenade_throwback, before   self thread bots_grenade_throw( nade, time, aimpos );   (line 1554):
//          self notify( "bots_event", "throwback", "stop", frag );
//     bots_objective.gsc bots_camp_loop, after   self bots_obj_log( "camp go node " + spot );   (line 2245):
//          self notify( "bots_event", "camp", "go", wp, time );
//     between   self thread bots_camp_kill_after( time );   and   self bots_camp_hold( wp );   (lines 2264 / 2265 - BW's order):
//          self notify( "bots_event", "camp", "start", wp, time );
//     after the hold returned, before   self bots_clear_goal();   (line 2267):
//          self notify( "bots_event", "camp", "stop", wp, time );
//     bots_objective.gsc bots_follow_loop, after   self bots_obj_log( "follow go " + toFollow.name );   (line 2390):
//          self notify( "bots_event", "follow", "start", toFollow, time );
//     after   self bots_follow_player( toFollow );   (line 2393):
//          self notify( "bots_event", "follow", "stop", toFollow, time );
//   BW sends its events deferred (BotNotifyBotEvent: a thread + waittillframeend, so two in one frame are not missed); these
//   are seconds apart, a plain notify does. The grenade line needs no emitter: the engine's "grenade_fire" carries it.
// ================================================================================================
//
// WHAT IS DIFFERENT FROM BW  (each one is marked NOT BW in the code)
//   * The limiter: at most ONE line per bot per level.bots_chat_min_gap_ms (1500 ms) - bots_chat_allow(), checked in
//     bots_chat_say() after the roll and right before the stock quickmessage (which is a sayteam / sayall inside stock
//     code). BW IW5 has no limiter at all; its only spacing is the 1-3 s wait in front of the kill / death lines and
//     doQuickMessage's talking flag. A line that fails the limiter is dropped, never queued (BW has no queue either).
//   * The watchers start on the bot's FIRST spawn (bots_think) and live for the connection, once - BW threads them on
//     bot_connected. bots_think re-runs on every spawn, so a second set would say every line once per life lived.
//   * THE ONE DELIBERATE EXCEPTION TO CONTRACT RULE 7: bots_chat_killed_watch and bots_chat_death_watch do NOT endon
//     "death" - they are the threads that wait for it. They hold no button and write nothing to the dll. Every other
//     thread here has endon "disconnect" (BW) and the one-shot line threads keep BW's timing (a kill line is still said
//     when the killer dies during its 1-3 s wait).
//   * An empty line is not said: BW's conditional cases (killed 40, death 60) leave message "" and BW says "" anyway.
//   * The grenade line comes from the engine's "grenade_fire": every throw (blind, lost-target, throw back) gets its 10 %.
//     BW announces only its blind throw (its "nade" event) and the throw back.
//   * BW's bot_event -> "bots_event" (nothing else here uses that name; the old BW adapter files under
//     custom_scripts/maps/mp/bots/ still notify "bot_event").
//   * doQuickMessage's flag is cleared on death: in BW a bot that dies inside the 2 s wait keeps talking = true for the
//     rest of the connection and never quickmessages again.
//   * Guards where BW indexes stock state blindly: self.pers[ ... ], attackerdata[ guid ].weapon, level.players[ randomint( size ) ],
//     self.team, the endgame winner / loser, level.nukeinfo.*, getbaseweaponname( weap ) - "text" + undefined is undefined in
//     GSC, and a dead thread is a silent feature loss. BW's getMapName() is ported as bots_chat_mapname().
//   * talking / spamdelay are self.bots_chat_talking / self.bots_chat_spamdelay (contract rule 8).
//   * BW's one-of-one picks, switch ( randomint( 1 ) ) { case 0: ... } (nade, throwback, heard_target), are plain calls -
//     the same 100 %.
//   * Two NOT BW dvars: bots_chat_debug (1 = one printconsole line per line said), bots_chat_mode (1 = iprintlnbold fallback).
//
// DROPPED FROM BW (and why)
//   bot_event handlers for features this port does not have: killcam (the bot watching its killcam), tube, the killstreak
//     "call" lines (paves / emp / nuke / ac130 / chopper gunner), crate_cap (care packages), attack_vehicle, turret_attack,
//     attack_equ / equ (equipment), revive, revenge. bots_grenade.gsc / bots_objective.gsc dropped the same features.
//   Handlers that are EMPTY in BW IW5 too - nothing to port: follow_threat, jav, uav_target, the 15 gametype ones (dom, hq,
//     sab, sd, cap, dem, gtnw, oneflag, arena, vip, conf, grnd, tdef, box_cap), chat / connection; rage and tbag have lines
//     but no emitter anywhere in BW.
//   level.moabincoming: BW waits for it next to level.nukeincoming, but nothing in BW or stock sets it - the stock
//     maps\mp\killstreaks\_nuke.gsc sets level.nukeincoming for the MOAB too.
//   Per-team quickmessage "chat tables": none exist in BW (see above).
//
// NOT VERIFIED (needs a live server; nothing here was run against the game)
//   * that sayall / sayteam work on a Tekno test client (the stock scripts call them on players; never on a test client
//     here). bots_chat_mode 1 is the fallback if they do nothing.
//   * g_deadChat 0 (stock default): a death line is said 1-3 s after the death, mostly while the bot is dead - the engine
//     may deliver a dead player's chat to dead players only. Same in BW.
//   * sv_floodProtect against a bot's sayall (never tested; the limiter keeps it at one line per 1.5 s per bot).
//   * the stock quickmessage on a bot: getteamvoiceprefix( self.team ) (game["allies"] / game["axis"] from the gametype),
//     the voice alias playing from the bot, sayteam / sayall inside, level.quickmessagetoall in the FFA types.
//   * that "killed_enemy" is notified for a bot's kill and "grenade_fire" for its throw (bots_grenade.gsc assumes the same),
//     and that a bot carries the stock fields lastkilledplayer / lastattacker / pers[ "cur_kill_streak" ] /
//     cur_death_streak / lastEarnedStreak / attackerdata (all guarded).
//   * level.nukeincoming / nukeinfo / nuketimer on this server: only a human's nuke / MOAB sets them (the bots use no
//     killstreaks), so a bot never hears its own nuke line - the "Wow who got a nuke?" side is the one that will show.
//   * maps\mp\gametypes\_gamescore::getwinningteam() and maps\mp\gametypes\_quickmessages::saveheadicon / doquickmessage /
//     restoreheadicon as far calls from this file (stock functions; the path token maps/mp/gametypes/_quickmessages is in
//     the game's token dump).
//   * the 1.5 s gap, and bots_chat_mode 1 (iprintlnbold with the bot's name).
//
// STATE OTHER FILES MAY READ
//   self notify( "bots_event", msg, a, b, ... )   the event channel (BW bot_event). Messages with lines:
//                                                 "nade" ( "go" | "start", wp, weap ), "throwback" ( "start" | "stop", frag ),
//                                                 "camp" ( "go" | "start" | "stop", wp, time ), "follow" ( "start" | "stop", player, time ),
//                                                 "stuck", "heard_target" ( "start" | "stop", player )
//   self.bots_chat_last                          gettime() of the last line this bot said
//   level.bots_chat_min_gap_ms                   the limiter (1500)

#include maps\mp\_utility;

// ----------------------------------------------------------------------------------------------
//  INIT - the one BW dvar, the NOT BW limiter and fallback. ONE call from bots_init():
//  maps\mp\bots_chat::bots_chat_init();   (or none: bots_chat_spawn() calls it on the first spawn)
// ----------------------------------------------------------------------------------------------

bots_chat_init()
{
	if ( isdefined( level.bots_chat_inited ) )
	{
		return;
	}

	level.bots_chat_inited = 1;

	// BW _bot_chat::init: bots_main_chat is a RATE, not a switch - every line's chance is multiplied by it
	// (1.0 = BW's own chances, 0 = mute, >= 100 = every rolled line). BW sets it only when unset: a server config wins.
	setdvarifuninitialized( "bots_main_chat", "1" );
	setdvarifuninitialized( "bots_chat_debug", "0" );      // NOT BW: one printconsole line per line SAID (never per roll)
	setdvarifuninitialized( "bots_chat_mode", "0" );       // NOT BW: 1 = iprintlnbold instead of sayall / sayteam

	// NOT BW: BW IW5 has no limiter. At most one line (BotDoChat or a quickmessage) per bot per this many ms.
	level.bots_chat_min_gap_ms = 1500;

	// the printconsole dispatcher is installed a frame after bots_init runs (bots_grenade_init says the same)
	level thread bots_chat_init_log();
}

bots_chat_init_log()
{
	wait 1;
	setarchive( "printconsole", "BOTS: chat init rate=" + getdvarfloat( "bots_main_chat" ) + " gap=" + level.bots_chat_min_gap_ms + "ms" );
}

// one printconsole line per line SAID, never per roll (contract rule 6)
bots_chat_log( msg )
{
	if ( !getdvarint( "bots_chat_debug" ) )
	{
		return;
	}

	setarchive( "printconsole", "BOTS: chat " + bots_chat_name( self ) + " " + msg );
}

// ----------------------------------------------------------------------------------------------
//  SAYING A LINE - BW BotDoChat
// ----------------------------------------------------------------------------------------------

// BW BotDoChat: chance in percent (>= 100 = always), scaled by bots_main_chat; isTeam -> sayteam, else sayall
bots_chat_say( chance, string, isteamp )
{
	mod = getdvarfloat( "bots_main_chat" );

	if ( mod <= 0 )
	{
		return;
	}

	// NOT BW: "text" + undefined is undefined in GSC, and BW's conditional lines (killed 40, death 60) stay ""
	if ( !isdefined( string ) || string == "" )
	{
		return;
	}

	if ( chance >= 100 || mod >= 100 || ( randomint( 100 ) < chance * mod ) )
	{
		// NOT BW: the limiter - BW says every rolled line
		if ( !self bots_chat_allow() )
		{
			return;
		}

		self bots_chat_out( string, isteamp );
		self bots_chat_log( "said: " + string );
	}
}

// the line itself: BW's sayall / sayteam (stock player methods), or - bots_chat_mode 1, NOT BW - the console-style print
bots_chat_out( string, isteamp )
{
	if ( getdvarint( "bots_chat_mode" ) )
	{
		iprintlnbold( bots_chat_name( self ) + ": " + string );
		return;
	}

	if ( isdefined( isteamp ) && isteamp )
	{
		self sayteam( string );
	}
	else
	{
		self sayall( string );
	}
}

// NOT BW: one line per level.bots_chat_min_gap_ms per bot. The stamp is taken when a line is said, not when one is dropped.
bots_chat_allow()
{
	now = gettime();

	if ( !isdefined( level.bots_chat_min_gap_ms ) )
	{
		level.bots_chat_min_gap_ms = 1500;
	}

	if ( isdefined( self.bots_chat_last ) && ( now - self.bots_chat_last ) < level.bots_chat_min_gap_ms )
	{
		return 0;
	}

	self.bots_chat_last = now;
	return 1;
}

// ----------------------------------------------------------------------------------------------
//  HELPERS - NOT BW guards around the stock state BW indexes blindly
// ----------------------------------------------------------------------------------------------

bots_chat_name( e )
{
	if ( isdefined( e ) && isdefined( e.name ) )
	{
		return e.name;
	}

	return "";
}

// self.pers[ key ] or 0 (BW: self.pers[ "cur_kill_streak" ] and friends)
bots_chat_pers( player, key )
{
	if ( isdefined( player ) && isdefined( player.pers ) && isdefined( player.pers[ key ] ) )
	{
		return player.pers[ key ];
	}

	return 0;
}

// BW's "^" + ( randomint( 6 ) + 1 ) in front of most lines: one random chat colour per line
bots_chat_color()
{
	return ( "^" + ( randomint( 6 ) + 1 ) );
}

// BW _bot_utility::getMapName - a SCRIPT function in BW's utility file, which _bot_chat.gsc includes (not an engine
// builtin: gsc-tool rejects the bare name). "The friendly user name for a given map's codename" - BW knows one map.
bots_chat_mapname()
{
	switch ( getdvar( "mapname" ) )
	{
		case "mp_dome":
			return "Dome";

		default:
			return getdvar( "mapname" );
	}
}

// BW: getbaseweaponname( weap ) - a STOCK script function (maps\mp\_utility: strtok on "_", so "frag_grenade_mp" -> "frag")
bots_chat_weapname( weap )
{
	if ( !isdefined( weap ) || weap == "" )
	{
		return "grenade";
	}

	return maps\mp\_utility::getbaseweaponname( weap );
}

// BW's level.players[ randomint( level.players.size ) ].name - a random player, human or bot (chat only names them)
bots_chat_random_name()
{
	if ( !isdefined( level.players ) || !level.players.size )
	{
		return "someone";
	}

	player = level.players[ randomint( level.players.size ) ];

	if ( isdefined( player ) && isdefined( player.name ) )
	{
		return player.name;
	}

	return "someone";
}

// ----------------------------------------------------------------------------------------------
//  PER-BOT THREADS - ONE thread from bots_think() on every spawn (it returns at once on every spawn but the first: the
//  watchers live for the whole connection, BW start_chat_threads on bot_connected). BW's threads only endon "disconnect".
// ----------------------------------------------------------------------------------------------

bots_chat_spawn()
{
	self endon( "disconnect" );

	// nothing wired bots_chat_init(): build the table now instead of running mute on an unset dvar
	if ( !isdefined( level.bots_chat_inited ) )
	{
		bots_chat_init();
	}

	// the once-per-connection guard: bots_think runs on every spawn, a second set of watchers would say every line once
	// per life lived
	if ( isdefined( self.bots_chat_on ) )
	{
		return;
	}

	self.bots_chat_on = 1;
	self.bots_chat_lastks = 0;

	self thread bots_chat_killed_watch();     // BW start_killed_watch: "killed_enemy" -> the kill lines + the streak line
	self thread bots_chat_death_watch();      // BW start_death_watch: "death" -> the death lines
	self thread bots_chat_random();           // BW start_random_chat: the rare quickmessage
	self thread bots_chat_startgame();        // BW start_startgame_watch
	self thread bots_chat_endgame();          // BW start_endgame_watch
	self thread bots_chat_nuke_watch();       // BW start_onnukecall_watch
	self thread bots_chat_grenade_watch();    // NOT BW's source: the engine's "grenade_fire" carries BW's "nade" line
	self thread bots_chat_watch();            // BW start_chat_watch: the "bots_event" channel
}

// ----------------------------------------------------------------------------------------------
//  KILL - BW start_killed_watch / bot_chat_streak / bot_chat_killed_watch
// ----------------------------------------------------------------------------------------------

bots_chat_killed_watch()
{
	self endon( "disconnect" );

	self.bots_chat_lastks = 0;

	for ( ;; )
	{
		self waittill( "killed_enemy" );

		cur_kill_streak = self bots_chat_pers( self, "cur_kill_streak" );

		if ( self.bots_chat_lastks < cur_kill_streak )
		{
			for ( i = self.bots_chat_lastks + 1; i <= cur_kill_streak; i++ )
			{
				self thread bots_chat_streak( i );
			}
		}

		self.bots_chat_lastks = cur_kill_streak;

		self thread bots_chat_killed( self.lastkilledplayer );
	}
}

// BW bot_chat_streak: only the 25 streak says something, only when the streak earned was the nuke, and always
bots_chat_streak( streakcount )
{
	self endon( "disconnect" );

	if ( streakcount == 25 )
	{
		if ( ( self bots_chat_pers( self, "lastEarnedStreak" ) ) == "nuke" )
		{
			switch ( randomint( 5 ) )
			{
				case 0:
					self bots_chat_say( 100, "I GOT A NUKE!!" );
					break;

				case 1:
					self bots_chat_say( 100, "NUKEEEEEEEEEEEEEEEEE" );
					break;

				case 2:
					self bots_chat_say( 100, "25 killstreak!!!" );
					break;

				case 3:
					self bots_chat_say( 100, "NNNNNUUUUUUUUUUKKKKEEE!!! UWDHAWIDMIOGHE" );
					break;

				case 4:
					self bots_chat_say( 100, "You guys are getting nuuuuuuked~ x3" );
					break;
			}
		}
	}
}

// BW bot_chat_killed_watch: one of 42 lines (case 40 is conditional), said 1-3 s later with 5 %, times bots_main_chat
bots_chat_killed( victim )
{
	self endon( "disconnect" );

	if ( !isdefined( victim ) || !isdefined( victim.name ) )
	{
		return;
	}

	message = "";
	c = bots_chat_color();

	switch ( randomint( 42 ) )
	{
		case 0:
			message = ( c + "Haha take that " + victim.name );
			break;

		case 1:
			message = ( c + "Who's your daddy!" );
			break;

		case 2:
			message = ( c + "O i just kicked your ass " + victim.name + "!!" );
			break;

		case 3:
			message = ( c + "Better luck next time " + victim.name );
			break;

		case 4:
			message = ( c + victim.name + " Is that all you got?" );
			break;

		case 5:
			message = ( c + "LOL " + victim.name + ", l2play" );
			break;

		case 6:
			message = ( c + ":)" );
			break;

		case 7:
			message = ( c + "Im unstoppable!" );
			break;

		case 8:
			message = ( c + "Wow " + victim.name + " that was a close one!" );
			break;

		case 9:
			message = ( c + "Haha thank you, thank you very much." );
			break;

		case 10:
			message = ( c + "HAHAHAHA LOL" );
			break;

		case 11:
			message = ( c + "ROFL you suck " + victim.name + "!!" );
			break;

		case 12:
			message = ( c + "Wow that was a lucky shot!" );
			break;

		case 13:
			message = ( c + "Thats right, i totally pwnd your ass!" );
			break;

		case 14:
			message = ( c + "Don't even think that i am hacking cause that was pure skill!" );
			break;

		case 15:
			message = ( "LOL xD xDDDD " + victim.name + " sucks! HAHA ROFLMAO" );
			break;

		case 16:
			message = ( "Wow that was an easy kill." );
			break;

		case 17:
			message = ( "noob down" );
			break;

		case 18:
			message = ( "Lol u suck " + victim.name );
			break;

		case 19:
			message = ( "PWND!" );
			break;

		case 20:
			message = ( "sit down " + victim.name );
			break;

		case 21:
			message = ( "wow that was close, but i still got you ;)" );
			break;

		case 22:
			message = ( "oooooo! i got u good!" );
			break;

		case 23:
			message = ( "thanks for the streak lol" );
			break;

		case 24:
			message = ( "lol sweet got a kill" );
			break;

		case 25:
			message = ( "Just killed a newb, LOL" );
			break;

		case 26:
			message = ( "lolwtf that was a funny death" );
			break;

		case 27:
			message = ( "i bet " + victim.name + " is using the arrow keys to move." );
			break;

		case 28:
			message = ( "lol its noobs like " + victim.name + " that ruin teams" );
			break;

		case 29:
			message = ( "lolwat was that " + victim.name + "?" );
			break;

		case 30:
			message = ( "haha thanks " + victim.name + ", im at a " + ( self bots_chat_pers( self, "cur_kill_streak" ) ) + " streak." );
			break;

		case 31:
			message = ( "lol " + victim.name + " is at a " + ( self bots_chat_pers( victim, "cur_death_streak" ) ) + " deathstreak" );
			break;

		case 32:
			message = ( "KLAPPED" );
			break;

		case 33:
			message = ( "oooh get merked " + victim.name );
			break;

		case 34:
			message = ( "i love " + bots_chat_mapname() + "!" );
			break;

		case 35:
			message = ( bots_chat_mapname() + " is my favorite map!" );
			break;

		case 36:
			message = ( "get rekt" );
			break;

		case 37:
			message = ( "lol i rekt " + victim.name );
			break;

		case 38:
			message = ( "lol ur mum can play better than u!" );
			break;

		case 39:
			message = ( victim.name + " just got rekt" );
			break;

		case 40:
			// BW: the gun I killed this victim with most (stock _damage.gsc attackerdata, keyed by guid) - "" without it
			if ( isdefined( self.guid ) && isdefined( victim.attackerdata ) && isdefined( victim.attackerdata[ self.guid ] ) && isdefined( victim.attackerdata[ self.guid ].weapon ) )
			{
				message = ( "Man, I sure love my " + bots_chat_weapname( victim.attackerdata[ self.guid ].weapon ) + "!" );
			}

			break;

		case 41:
			message = ( "lol u got killed " + victim.name + ", kek" );
			break;
	}

	wait ( randomint( 3 ) + 1 );
	self bots_chat_say( 5, message );
}

// ----------------------------------------------------------------------------------------------
//  DEATH - BW start_death_watch / bot_chat_death_watch
// ----------------------------------------------------------------------------------------------

bots_chat_death_watch()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "death" );

		// NOT BW: a bot that died inside doQuickMessage's 2 s wait would keep its flag for the rest of the connection
		self.bots_chat_talking = 0;
		self.bots_chat_spamdelay = undefined;

		last_ks = 0;

		if ( isdefined( self.bots_chat_lastks ) )
		{
			last_ks = self.bots_chat_lastks;
		}

		self thread bots_chat_death( self.lastattacker, last_ks );

		self.bots_chat_lastks = 0;
	}
}

// BW bot_chat_death_watch: one of 68 lines (cases 4, 28-31, 40, 45, 51-54 and 60 are dynamic), said 1-3 s later with 8 %
bots_chat_death( killer, last_ks )
{
	self endon( "disconnect" );

	if ( !isdefined( killer ) || !isdefined( killer.name ) )
	{
		return;
	}

	message = "";
	c = bots_chat_color();

	switch ( randomint( 68 ) )
	{
		case 0:
			message = c + "Damm, i just got pwnd by " + killer.name;
			break;

		case 1:
			message = ( c + "Hax ! Hax ! Hax !" );
			break;

		case 2:
			message = ( c + "WOW n1 " + killer.name );
			break;

		case 3:
			message = ( c + "How the?? How did you do that " + killer.name + "?" );
			break;

		case 4:
			if ( last_ks > 0 )
			{
				message = ( c + "Nooooooooo my killstreaks!! :( I had a " + last_ks + " killstreak!!" );
			}
			else
			{
				message = ( "man im getting spawn killed, i have a " + ( self bots_chat_pers( self, "cur_death_streak" ) ) + " deathstreak!" );
			}

			break;

		case 5:
			message = ( c + "Stop spawn KILLING!!!" );
			break;

		case 6:
			message = ( c + "Haha Well done " + killer.name );
			break;

		case 7:
			message = ( c + "Agggghhhh " + killer.name + " you are such a noob!!!!" );
			break;

		case 8:
			message = ( c + "n1 " + killer.name );
			break;

		case 9:
			message = ( "Sigh at my lag, it's totally killing me.. ^2Just Look at my ^1Ping!" );
			break;

		case 10:
			message = ( "omg wow that was LEGENDARY, well done " + killer.name );
			break;

		case 11:
			message = ( "Today is defnitly not my day" );
			break;

		case 12:
			message = ( c + "Aaaaaaaagh!!!" );
			break;

		case 13:
			message = ( c + " Dude What the hell, " + killer.name + " is such a HACKER!! " );
			break;

		case 14:
			message = ( c + killer.name + " you Wallhacker!" );
			break;

		case 15:
			message = ( c + "This is so frustrating!" );
			break;

		case 16:
			message = ( " :O I can't believe that just happened" );
			break;

		case 17:
			message = ( killer.name + " you ^1Noooo^2ooooooooo^3ooooo^5b" );
			break;

		case 18:
			message = ( c + "LOL, " + killer.name + " how did you kill me?" );
			break;

		case 19:
			message = ( c + "laaaaaaaaaaaaaaaaaaaag" );
			break;

		case 20:
			message = ( c + "i hate this map!" );
			break;

		case 21:
			message = ( killer.name + " You tanker!!" );
			break;

		case 22:
			message = ( "Sigh at my isp" );
			break;

		case 23:
			message = ( "^1I'll ^2be ^6back" );
			break;

		case 24:
			message = ( "LoL that was random" );
			break;

		case 25:
			message = ( "ooohh that was so close " + killer.name + " and you know it !! " );
			break;

		case 26:
			message = ( c + "rofl" );
			break;

		case 27:
			message = ( "AAAAHHHHH! WTF! IM GOING TO KILL YOU " + killer.name );
			break;

		case 28:
			message = ( "AHH! IM DEAD BECAUSE " + bots_chat_random_name() + " is a noob!" );
			break;

		case 29:
			message = ( bots_chat_random_name() + ", please don't talk." );
			break;

		case 30:
			message = ( "Wow " + bots_chat_random_name() + " is a blocker noob!" );
			break;

		case 31:
			message = ( "Next time GET OUT OF MY WAY " + bots_chat_random_name() + "!!" );
			break;

		case 32:
			message = ( "Wow, I'm dead because " + killer.name + " is a tryhard..." );
			break;

		case 33:
			message = ( "Try harder " + killer.name + " please!" );
			break;

		case 34:
			message = ( "I bet " + killer.name + "'s fingers are about to break." );
			break;

		case 35:
			message = ( "WOW, USE A REAL GUN " + killer.name + "!" );
			break;

		case 36:
			message = ( "k wtf. " + killer.name + " is hacking" );
			break;

		case 37:
			message = ( "nice wallhacks " + killer.name );
			break;

		case 38:
			message = ( "wh " + killer.name );
			break;

		case 39:
			message = ( "cheetos!" );
			break;

		case 40:
			message = ( "wow " + bots_chat_mapname() + " is messed up" );
			break;

		case 41:
			message = ( "lolwtf was that " + killer.name + "?" );
			break;

		case 42:
			message = ( "admin pls ban " + killer.name );
			break;

		case 43:
			message = ( "WTF IS WITH THESE SPAWNS??" );
			break;

		case 44:
			message = ( "im getting owned lol..." );
			break;

		case 45:
			message = ( "someone kill " + killer.name + ", they are on a streak of " + ( self bots_chat_pers( killer, "cur_kill_streak" ) ) + "!" );
			break;

		case 46:
			message = ( "man i died" );
			break;

		case 47:
			message = ( "nice noob gun " + killer.name );
			break;

		case 48:
			message = ( "stop camping " + killer.name + "!" );
			break;

		case 49:
			message = ( "k THERE IS NOTHING I CAN DO ABOUT DYING!!" );
			break;

		case 50:
			message = ( "aw" );
			break;

		case 51:
			message = ( "lol " + bots_chat_mapname() + " sux" );
			break;

		case 52:
			message = ( "why are we even playing on " + bots_chat_mapname() + "?" );
			break;

		case 53:
			message = ( bots_chat_mapname() + " is such an unfair map!!" );
			break;

		case 54:
			message = ( "what were they thinking when making " + bots_chat_mapname() + "?!" );
			break;

		case 55:
			message = ( killer.name + " totally just destroyed me!" );
			break;

		case 56:
			message = ( "can i be admen plz? so i can ban " + killer.name );
			break;

		case 57:
			message = ( "wow " + killer.name + " is such a no life!!" );
			break;

		case 58:
			message = ( "man i got rekt by " + killer.name );
			break;

		case 59:
			message = ( "admen pls ben " + killer.name );
			break;

		case 60:
			// BW: the gun this killer got me with most (stock _damage.gsc attackerdata on ME, keyed by the killer's guid)
			if ( isdefined( killer.guid ) && isdefined( self.attackerdata ) && isdefined( self.attackerdata[ killer.guid ] ) && isdefined( self.attackerdata[ killer.guid ].weapon ) )
			{
				message = ( "Wow! Nice " + bots_chat_weapname( self.attackerdata[ killer.guid ].weapon ) + " you got there, " + killer.name + "!" );
			}

			break;

		case 61:
			message = ( "you are so banned " + killer.name );
			break;

		case 62:
			message = ( "recorded reported and deported! " + killer.name );
			break;

		case 63:
			message = ( "hack name " + killer.name + "?" );
			break;

		case 64:
			message = ( "dude can you send me that hack " + killer.name + "?" );
			break;

		case 65:
			message = ( "nice aimbot " + killer.name + "!!1" );
			break;

		case 66:
			message = ( "you are benned " + killer.name + "!!" );
			break;

		case 67:
			message = ( "that was topkek " + killer.name );
			break;
	}

	wait ( randomint( 3 ) + 1 );
	self bots_chat_say( 8, message );
}

// ----------------------------------------------------------------------------------------------
//  GAME START / END / NUKE
// ----------------------------------------------------------------------------------------------

// BW start_startgame_watch: 0-8 s after the thread starts, one line for the gametype, 7 %
bots_chat_startgame()
{
	self endon( "disconnect" );

	wait ( randomint( 5 ) + randomint( 5 ) );

	if ( !isdefined( level.gametype ) )
	{
		return;
	}

	switch ( level.gametype )
	{
		case "war":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "TEEEEEEEEAM, DEEEEAAAAAATHMAAAAATCH!!" );
					break;

				case 1:
					self bots_chat_say( 7, "Lets get em guys, wipe the floor with them." );
					break;

				case 2:
					self bots_chat_say( 7, "Yeeeesss master..." );
					break;
			}

			break;

		case "dom":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "Yaaayy!! I LOVE DOMINATION!!!!" );
					break;

				case 1:
					self bots_chat_say( 7, "Lets cap the flags and them." );
					break;

				case 2:
					self bots_chat_say( 7, "Yeeeesss master..." );
					break;
			}

			break;

		case "sd":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "Ahhhh! I'm scared! No respawning!" );
					break;

				case 1:
					self bots_chat_say( 7, "Lets get em guys, wipe the floor with them." );
					break;

				case 2:
					self bots_chat_say( 7, "Yeeeesss master..." );
					break;
			}

			break;

		case "dd":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "Try not to get spawn killed." );
					break;

				case 1:
					self bots_chat_say( 7, "OK we need a plan. Nah lets just kill." );
					break;

				case 2:
					self bots_chat_say( 7, "Yeeeesss master..." );
					break;
			}

			break;

		case "sab":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "Soccer/Football! Lets play it!" );
					break;

				case 1:
					self bots_chat_say( 7, "Who plays sab these days." );
					break;

				case 2:
					self bots_chat_say( 7, "I do not know what to say." );
					break;
			}

			break;

		case "ctf":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "Halo style" );
					break;

				case 1:
					self bots_chat_say( 7, "I'm going cap all the flags." );
					break;

				case 2:
					self bots_chat_say( 7, "NO IM CAPPING IT" );
					break;
			}

			break;

		case "dm":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 7, "DEEEEAAAAAATHMAAAAATCH!!" );
					break;

				case 1:
					self bots_chat_say( 7, "IM GOING TO KILL U ALL" );
					break;

				case 2:
					self bots_chat_say( 7, "lol sweet. time to camp." );
					break;
			}

			break;

		case "koth":
			self bots_chat_say( 7, "HQ TIME!" );
			break;

		case "gtnw":
			self bots_chat_say( 7, "global thermonuclear warfare!!!!!!!" );
			break;
	}
}

// BW start_endgame_watch: the match is over -> endgame_chat
bots_chat_endgame()
{
	self endon( "disconnect" );

	level waittill( "game_ended" );

	self thread bots_chat_endgame_lines();
}

// BW endgame_chat: 0-10 s after game_ended one line with 20 % - team: won (21) / lost (21) / draw (8) by the stock
// getwinningteam(); FFA (20). winner / loser = best / worst player by score.
bots_chat_endgame_lines()
{
	self endon( "disconnect" );

	wait ( randomint( 6 ) + randomint( 6 ) );

	b = -1;
	w = 999999999;
	winner = undefined;
	loser = undefined;

	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		// NOT BW: the guard - an undefined slot or a player without a score is skipped
		if ( !isdefined( player ) || !isdefined( player.score ) )
		{
			continue;
		}

		if ( player.score > b )
		{
			winner = player;
			b = player.score;
		}

		if ( player.score < w )
		{
			loser = player;
			w = player.score;
		}
	}

	// NOT BW: nobody scored -> the lines that name winner / loser have nothing to name (BW would error on undefined.name)
	if ( !isdefined( winner ) || !isdefined( loser ) )
	{
		return;
	}

	wname = bots_chat_name( winner );
	lname = bots_chat_name( loser );
	c = bots_chat_color();

	if ( isdefined( level.teambased ) && level.teambased )
	{
		// BW: stock maps\mp\gametypes\_gamescore::getwinningteam() - "allies" / "axis" / "none" (a draw)
		winningteam = maps\mp\gametypes\_gamescore::getwinningteam();

		// NOT BW: a spectator / unassigned bot has no side (BW would say "My team spectator always loses!!")
		if ( !isdefined( self.team ) || ( self.team != "axis" && self.team != "allies" ) )
		{
			return;
		}

		if ( self.team == winningteam )
		{
			switch ( randomint( 21 ) )
			{
				case 0:
					self bots_chat_say( 20, c + "Haha what a game" );
					break;

				case 1:
					self bots_chat_say( 20, "xDDDDDDDDDD LOL HAHAHA FUN!" );
					break;

				case 3:
					self bots_chat_say( 20, c + "That was fun" );
					break;

				case 4:
					self bots_chat_say( 20, c + "Lol my team always wins!" );
					break;

				case 5:
					self bots_chat_say( 20, c + "Haha if i am on " + winningteam + " my team always wins!" );
					break;

				case 2:
					self bots_chat_say( 20, c + "gg" );
					break;

				case 6:
					self bots_chat_say( 20, c + "GGA, our team was awesome!" );
					break;

				case 7:
					self bots_chat_say( 20, c + "My team " + self.team + " always wins!!" );
					break;

				case 8:
					self bots_chat_say( 20, c + "WOW that was EPIC!" );
					break;

				case 9:
					self bots_chat_say( 20, c + "Hackers lost haha noobs" );
					break;

				case 10:
					self bots_chat_say( 20, c + "Nice game!! Good job team!" );
					break;

				case 11:
					self bots_chat_say( 20, c + "GGA, Well done team!" );
					break;

				case 12:
					self bots_chat_say( 20, c + "LOL! camper noobs lose" );
					break;

				case 13:
					self bots_chat_say( 20, c + "owned." );
					break;

				case 14:
					self bots_chat_say( 20, c + "lool we won!!" );
					break;

				case 16:
					self bots_chat_say( 20, c + "lol the sillys got pwnd :3" );
					break;

				case 15:
					self bots_chat_say( 20, c + "har har har :B  we WON!" );
					break;

				case 17:
					if ( self == winner )
					{
						self bots_chat_say( 20, "LOL we wouldn't of won without me!" );
					}
					else if ( self == loser )
					{
						self bots_chat_say( 20, "damn i sucked but i still won" );
					}
					else if ( randomint( 2 ) == 1 )
					{
						self bots_chat_say( 20, "lol " + lname + " sucked hard!" );
					}
					else
					{
						self bots_chat_say( 20, "wow " + wname + " did very well!" );
					}

					break;

				case 18:
					if ( self == winner )
					{
						self bots_chat_say( 20, "I'm the VERY BEST!" );
					}
					else if ( self == loser )
					{
						self bots_chat_say( 20, "lol my team is good, i suck doe" );
					}
					else if ( randomint( 2 ) == 1 )
					{
						self bots_chat_say( 20, "lol " + lname + " should be playing a noobier game" );
					}
					else
					{
						self bots_chat_say( 20, "i think " + wname + " is a hacker" );
					}

					break;

				case 19:
					self bots_chat_say( 20, "we won lol sweet" );
					break;

				case 20:
					self bots_chat_say( 20, ":v we won!" );
					break;
			}
		}
		else
		{
			if ( winningteam != "none" )
			{
				switch ( randomint( 21 ) )
				{
					case 0:
						self bots_chat_say( 20, c + "Hackers win" );
						break;

					case 1:
						self bots_chat_say( 20, "xDDDDDDDDDD LOL HAHAHA" );
						break;

					case 3:
						self bots_chat_say( 20, c + "That wasn't fun" );
						break;

					case 4:
						self bots_chat_say( 20, c + "Wow my team SUCKS!" );
						break;

					case 5:
						self bots_chat_say( 20, c + "My team " + self.team + " always loses!!" );
						break;

					case 2:
						self bots_chat_say( 20, c + "gg" );
						break;

					case 6:
						self bots_chat_say( 20, c + "bg" );
						break;

					case 7:
						self bots_chat_say( 20, c + "vbg" );
						break;

					case 8:
						self bots_chat_say( 20, c + "WOW that was EPIC!" );
						break;

					case 9:
						self bots_chat_say( 20, c + "Good game" );
						break;

					case 10:
						self bots_chat_say( 20, c + "Bad game" );
						break;

					case 11:
						self bots_chat_say( 20, c + "very bad game" );
						break;

					case 12:
						self bots_chat_say( 20, c + "campers win" );
						break;

					case 13:
						self bots_chat_say( 20, c + "CAMPER NOOBS!!" );
						break;

					case 14:
						if ( self == winner )
						{
							self bots_chat_say( 20, "LOL we lost even with my score." );
						}
						else if ( self == loser )
						{
							self bots_chat_say( 20, "damn im probally the reason we lost" );
						}
						else if ( randomint( 2 ) == 1 )
						{
							self bots_chat_say( 20, lname + " should just leave" );
						}
						else
						{
							self bots_chat_say( 20, "kwtf " + wname + " is a hacker" );
						}

						break;

					case 15:
						if ( self == winner )
						{
							self bots_chat_say( 20, "my teammates are garabge" );
						}
						else if ( self == loser )
						{
							self bots_chat_say( 20, "lol im garbage" );
						}
						else if ( randomint( 2 ) == 1 )
						{
							self bots_chat_say( 20, lname + " sux" );
						}
						else
						{
							self bots_chat_say( 20, wname + " is a noob!" );
						}

						break;

					case 16:
						self bots_chat_say( 20, "we lost but i still had fun" );
						break;

					case 17:
						self bots_chat_say( 20, ">.> damn try hards" );
						break;

					case 18:
						self bots_chat_say( 20, ">:(  that wasnt fair" );
						break;

					case 19:
						self bots_chat_say( 20, "lost did we?" );
						break;

					case 20:
						self bots_chat_say( 20, ">:V noobs win" );
						break;
				}
			}
			else
			{
				switch ( randomint( 8 ) )
				{
					case 0:
						self bots_chat_say( 20, c + "gg" );
						break;

					case 1:
						self bots_chat_say( 20, c + "bg" );
						break;

					case 2:
						self bots_chat_say( 20, c + "vbg" );
						break;

					case 3:
						self bots_chat_say( 20, c + "vgg" );
						break;

					case 4:
						self bots_chat_say( 20, c + "gg no rm" );
						break;

					case 5:
						self bots_chat_say( 20, c + "ggggggggg" );
						break;

					case 6:
						self bots_chat_say( 20, c + "good game" );
						break;

					case 7:
						self bots_chat_say( 20, c + "gee gee" );
						break;
				}
			}
		}
	}
	else
	{
		switch ( randomint( 20 ) )
		{
			case 0:
				if ( self == winner )
				{
					self bots_chat_say( 20, c + "Haha Suck it, you all just got pwnd!" );
				}
				else if ( self == loser )
				{
					self bots_chat_say( 20, c + "Lol i Sucked in this game, just look at my score!" );
				}
				else if ( randomint( 2 ) == 1 )
				{
					self bots_chat_say( 20, c + "gga, Bad luck " + lname );
				}
				else
				{
					self bots_chat_say( 20, "This game sucked, " + wname + " is such a hacker!!" );
				}

				break;

			case 1:
				if ( self == winner )
				{
					self bots_chat_say( 20, c + "LOL i just wasted you all!! Whoot whoot!" );
				}
				else if ( self == loser )
				{
					self bots_chat_say( 20, "GGA i suck, Nice score " + wname );
				}
				else if ( randomint( 2 ) == 1 )
				{
					self bots_chat_say( 20, c + "Rofl, " + lname + " dude, you suck!!" );
				}
				else
				{
					self bots_chat_say( 20, c + "Nice Score " + wname + ", how did you get to be so good?" );
				}

				break;

			case 2:
				if ( self == winner )
				{
					self bots_chat_say( 20, c + "LOL i just wasted you all!! Whoot whoot!" );
				}
				else if ( self == loser )
				{
					self bots_chat_say( 20, c + "nice wallhacks " + wname );
				}
				else if ( randomint( 2 ) == 1 )
				{
					self bots_chat_say( 20, c + "Lol atleast i did better then " + lname );
				}
				else
				{
					self bots_chat_say( 20, c + "lolwtf " + wname );
				}

				break;

			case 3:
				self bots_chat_say( 20, c + "gee gee" );
				break;

			case 4:
				self bots_chat_say( 20, c + "WOW that was EPIC!" );
				break;

			case 5:
				self bots_chat_say( 20, c + "Nice Game!" );
				break;

			case 6:
				self bots_chat_say( 20, c + "good game" );
				break;

			case 7:
				self bots_chat_say( 20, c + "gga  c  u  all later" );
				break;

			case 8:
				self bots_chat_say( 20, c + "bg" );
				break;

			case 9:
				self bots_chat_say( 20, c + "GG" );
				break;

			case 10:
				self bots_chat_say( 20, c + "gg" );
				break;

			case 11:
				self bots_chat_say( 20, c + "vbg" );
				break;

			case 12:
				self bots_chat_say( 20, c + "gga" );
				break;

			case 13:
				self bots_chat_say( 20, c + "BG" );
				break;

			case 14:
				self bots_chat_say( 20, c + "stupid map" );
				break;

			case 15:
				self bots_chat_say( 20, c + "ffa sux" );
				break;

			case 16:
				self bots_chat_say( 20, c + ":3 i had fun" );
				break;

			case 17:
				self bots_chat_say( 20, c + ":P nubs are playin" );
				break;

			case 18:
				self bots_chat_say( 20, c + "nub nub nub thx 4 the nubs" );
				break;

			case 19:
				self bots_chat_say( 20, c + "damn campers" );
				break;
		}
	}
}

// BW start_onnukecall_watch: poll until a nuke is inbound (BW also waits for level.moabincoming - a flag nothing sets:
// stock maps\mp\killstreaks\_nuke.gsc sets level.nukeincoming for the MOAB too), one line, then the nuke timer + 5 s
bots_chat_nuke_watch()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		while ( !isdefined( level.nukeincoming ) )
		{
			wait 0.05 + randomint( 4 );
		}

		self thread bots_chat_nuke_lines();

		// BW: wait level.nuketimer + 5 (stock scr_nukeTimer, default 10) - NOT BW: the fallback when the stock init never ran
		timer = 10;

		if ( isdefined( level.nuketimer ) )
		{
			timer = level.nuketimer;
		}

		wait ( timer + 5 );
	}
}

// BW bot_onnukecall_watch: one of 4, 30 %, around level.nukeinfo (stock donuke: .player = who called it, .team = their team)
bots_chat_nuke_lines()
{
	self endon( "disconnect" );

	player = undefined;
	pteam = undefined;

	if ( isdefined( level.nukeinfo ) )
	{
		if ( isdefined( level.nukeinfo.player ) )
		{
			player = level.nukeinfo.player;
		}

		if ( isdefined( level.nukeinfo.team ) )
		{
			pteam = level.nukeinfo.team;
		}
	}

	mine = ( isdefined( player ) && player == self );

	switch ( randomint( 4 ) )
	{
		case 0:
			if ( !mine )
			{
				self bots_chat_say( 30, "Wow who got a nuke?" );
			}
			else
			{
				self bots_chat_say( 30, "NUUUUUUKKKKKKEEEEEE!!!! :D" );
			}

			break;

		case 1:
			if ( !mine )
			{
				// NOT BW: no name known -> no line (BW would say "lol  is a hacker")
				pname = bots_chat_name( player );

				if ( pname != "" )
				{
					self bots_chat_say( 30, "lol " + pname + " is a hacker" );
				}
			}
			else
			{
				self bots_chat_say( 30, "im the best!" );
			}

			break;

		case 2:
			self bots_chat_say( 30, "woah, that nuke is like much wow" );
			break;

		case 3:
			// NOT BW: no side -> nothing (BW compares self.team blind)
			if ( !isdefined( self.team ) || ( self.team != "axis" && self.team != "allies" ) )
			{
				break;
			}

			if ( !isdefined( pteam ) || pteam != self.team )
			{
				self bots_chat_say( 30, "man my team sucks ):" );
			}
			else
			{
				self bots_chat_say( 30, "man my team is good lol" );
			}

			break;
	}
}

// ----------------------------------------------------------------------------------------------
//  RANDOM CHAT - BW start_random_chat / doQuickMessage
// ----------------------------------------------------------------------------------------------

// BW start_random_chat: every second a 1 % roll, then another 1 % roll (and alive) -> doQuickMessage. The roll is BW's;
// the LINE still goes through the limiter in bots_chat_quickmessage / bots_chat_say (contract: never a line per loop pass).
bots_chat_random()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		wait 1;

		if ( randomint( 100 ) < 1 )
		{
			if ( randomint( 100 ) < 1 && isreallyalive( self ) )
			{
				self thread bots_chat_quickmessage();
			}
		}
	}
}

// BW doQuickMessage: 5 of 11 a CoD4-style voice quickmessage through the STOCK quickmessage script (BW wraps it in the
// stock saveheadicon / restoreheadicon itself); else 1 % the hidden line, spelled there letter by letter with
// _bot_utility::keyCodeToString (0-25 a-z, 26 ".", 27 " "): "credit to ineedgames for bots."
bots_chat_quickmessage()
{
	self endon( "disconnect" );
	self endon( "death" );

	if ( !isdefined( self.bots_chat_talking ) || !self.bots_chat_talking )
	{
		self.bots_chat_talking = 1;
		soundalias = "";
		saytext = "";
		wait 2;
		self.bots_chat_spamdelay = 1;

		switch ( randomint( 11 ) )
		{
			case 4:
				soundalias = "mp_cmd_suppressfire";
				saytext = "Suppressing fire!";
				break;

			case 5:
				soundalias = "mp_cmd_followme";
				saytext = "Follow Me!";
				break;

			case 6:
				soundalias = "mp_stm_enemyspotted";
				saytext = "Enemy spotted!";
				break;

			case 7:
				soundalias = "mp_cmd_fallback";
				saytext = "Fall back!";
				break;

			case 8:
				soundalias = "mp_stm_needreinforcements";
				saytext = "Need reinforcements!";
				break;
		}

		if ( soundalias != "" && saytext != "" )
		{
			// NOT BW: the quickmessage is a sayteam / sayall inside the stock function, so it goes through the limiter too
			if ( self bots_chat_allow() )
			{
				self bots_chat_log( "quickmessage: " + saytext );

				if ( getdvarint( "bots_chat_mode" ) )
				{
					iprintlnbold( bots_chat_name( self ) + ": " + saytext );   // NOT BW fallback: no voice, no head icon
				}
				else
				{
					self maps\mp\gametypes\_quickmessages::saveheadicon();
					self maps\mp\gametypes\_quickmessages::doquickmessage( soundalias, saytext );
				}

				wait 2;

				if ( !getdvarint( "bots_chat_mode" ) )
				{
					self maps\mp\gametypes\_quickmessages::restoreheadicon();
				}
			}
		}
		else
		{
			if ( randomint( 100 ) < 1 )
			{
				self bots_chat_say( 1, "credit to ineedgames for bots." );
			}
		}

		self.bots_chat_spamdelay = undefined;
		wait randomint( 5 );
		self.bots_chat_talking = 0;
	}
}

// ----------------------------------------------------------------------------------------------
//  GRENADE - NOT BW's source, BW's line. The engine notifies "grenade_fire" ( grenade, weapon ) on the player when a
//  grenade leaves the hand (bots_grenade.gsc watches the same notify). BW announces its blind throw only (bot_event "nade").
// ----------------------------------------------------------------------------------------------

bots_chat_grenade_watch()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "grenade_fire", nade, weap );

		self thread bots_chat_nade( "start", undefined, weap );
	}
}

// ----------------------------------------------------------------------------------------------
//  EVENT CHANNEL - BW start_chat_watch on "bots_event" (BW: "bot_event"). Same message names, same argument order; the
//  handlers with lines are ported below, the others are dropped (header). BW ends this one with the match.
// ----------------------------------------------------------------------------------------------

bots_chat_watch()
{
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "bots_event", msg, a, b, c, d, e, f, g );

		switch ( msg )
		{
			case "nade":
				self thread bots_chat_nade( a, b, c, d, e, f, g );
				break;

			case "throwback":
				self thread bots_chat_throwback( a, b, c, d, e, f, g );
				break;

			case "camp":
				self thread bots_chat_camp( a, b, c, d, e, f, g );
				break;

			case "follow":
				self thread bots_chat_follow( a, b, c, d, e, f, g );
				break;

			case "stuck":
				self thread bots_chat_stuck( a, b, c, d, e, f, g );
				break;

			case "heard_target":
				self thread bots_chat_heard_target( a, b, c, d, e, f, g );
				break;
		}
	}
}

// BW bot_chat_nade_watch: "going to throw a X" / "threw a X", 10 % each
bots_chat_nade( state, wp, weap, d, e, f, g )
{
	self endon( "disconnect" );

	switch ( state )
	{
		case "go":
			self bots_chat_say( 10, "going to throw a " + bots_chat_weapname( weap ) );
			break;

		case "start":
			self bots_chat_say( 10, "threw a " + bots_chat_weapname( weap ) );
			break;
	}
}

// BW bot_chat_throwback_watch: "i am going to throw back the grenade!" / "i threw back the grenade!", 10 % each
bots_chat_throwback( state, nade, c, d, e, f, g )
{
	self endon( "disconnect" );

	switch ( state )
	{
		case "start":
			self bots_chat_say( 10, "i am going to throw back the grenade!" );
			break;

		case "stop":
			self bots_chat_say( 10, "i threw back the grenade!" );
			break;
	}
}

// BW bot_chat_camp_watch: go / start / stop, one of 3 each, 10 %
bots_chat_camp( state, wp, time, d, e, f, g )
{
	self endon( "disconnect" );

	if ( !isdefined( time ) )
	{
		time = 0;
	}

	switch ( state )
	{
		case "go":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 10, "going to camp for " + time + " seconds" );
					break;

				case 1:
					self bots_chat_say( 10, "time to go camp!" );
					break;

				case 2:
					self bots_chat_say( 10, "rofl im going to camp" );
					break;
			}

			break;

		case "start":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 10, "well im camping... this is fun!" );
					break;

				case 1:
					self bots_chat_say( 10, "lol im camping, hope i kill someone" );
					break;

				case 2:
					self bots_chat_say( 10, "im camping! i guess ill wait " + time + " before moving again" );
					break;
			}

			break;

		case "stop":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 10, "finished camping.." );
					break;

				case 1:
					self bots_chat_say( 10, "wow that was a load of camping!" );
					break;

				case 2:
					self bots_chat_say( 10, "well its been over " + time + " seconds, i guess ill stop camping" );
					break;
			}

			break;
	}
}

// BW bot_chat_follow_watch: start (one of 3) / stop (one of 2), 10 %
bots_chat_follow( state, player, time, d, e, f, g )
{
	self endon( "disconnect" );

	if ( !isdefined( player ) || !isdefined( player.name ) )
	{
		return;
	}

	if ( !isdefined( time ) )
	{
		time = 0;
	}

	switch ( state )
	{
		case "start":
			switch ( randomint( 3 ) )
			{
				case 0:
					self bots_chat_say( 10, "well im going to follow " + player.name + " for " + time + " seconds" );
					break;

				case 1:
					self bots_chat_say( 10, "Lets go together " + player.name + " <3 :)" );
					break;

				case 2:
					self bots_chat_say( 10, "lets be butt buddies " + player.name + " and ill follow you!" );
					break;
			}

			break;

		case "stop":
			switch ( randomint( 2 ) )
			{
				case 0:
					self bots_chat_say( 10, "well that was fun following " + player.name + " for " + time + " seconds" );
					break;

				case 1:
					self bots_chat_say( 10, "im done following that guy" );
					break;
			}

			break;
	}
}

// BW bot_chat_stuck_watch: 5-30 keys of wasd mash, 20 %
bots_chat_stuck( a, b, c, d, e, f, g )
{
	self endon( "disconnect" );

	msg = "";
	saylength = randomintrange( 5, 30 );

	for ( i = 0; i < saylength; i++ )
	{
		switch ( randomint( 9 ) )
		{
			case 0:
				msg = msg + "w";
				break;

			case 1:
				msg = msg + "s";
				break;

			case 2:
				msg = msg + "d";
				break;

			case 3:
				msg = msg + "a";
				break;

			case 4:
				msg = msg + " ";
				break;

			case 5:
				msg = msg + "W";
				break;

			case 6:
				msg = msg + "S";
				break;

			case 7:
				msg = msg + "D";
				break;

			case 8:
				msg = msg + "A";
				break;
		}
	}

	self bots_chat_say( 20, msg );
}

// BW bot_chat_heard_target_watch: "I think I hear X..." / "Well i checked out X's location...", 5 % each. BW's source is
// its own hearing logic (_bot_script.gsc); nothing in this port emits "heard_target" yet.
bots_chat_heard_target( state, heard, c, d, e, f, g )
{
	self endon( "disconnect" );

	if ( !isdefined( heard ) || !isdefined( heard.name ) )
	{
		return;
	}

	switch ( state )
	{
		case "start":
			self bots_chat_say( 5, "I think I hear " + heard.name + "..." );
			break;

		case "stop":
			self bots_chat_say( 5, "Well i checked out " + heard.name + "'s location..." );
			break;
	}
}
