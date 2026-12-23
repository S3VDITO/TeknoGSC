// bots.gsc - the ONE script for dll-spawned test clients on TeknoMW3.
//
// Division of labour:
//   d3d9.dll   spawns the bots. BotPump (loader/addtestclient.c) connects 10 test clients on
//              its own, one per second, with no GSC involvement, and the SV_BotUsercmd hook
//              (loader/botcmd.c) turns the botmovement/botangles calls below into a usercmd.
//   this file  does the two things the dll cannot: join each bot to a team + class through the
//              stock menu flow (menuresponse - the same two notifies BotsSpawn.cs sent), and
//              feed it the simplest possible input (walk forward, new heading every 2 s).
//
// It replaces both the InfinityScript plugin (scripts/BotsSpawn.auto.dll) and Bot Warfare.
//
// Log lines to look for (gsc_hook.log / server console), sliced from "Server started - map":
//   BOTS: join  botN            - the menuresponse pair was sent
//   BOTS: spawn botN team=...   - the ONLY proof the bot is in the match (self.team is set by
//                                 the stock _teams script when the join really happened)

#include maps\mp\_utility;
#include maps\mp\bots_nav;
#include maps\mp\bots_wp;
// (the 36 waypoint #includes live only in tools/compile_all.sh's temp copy: including them here made the
// loader build all 36 wps files at map start = 8338 spawnstructs = "exceeded maximum number of child1
// script variables", smoke p6-local-dome. The wps file of the running map is far-called on demand.)
#include maps\mp\bots_aim;
#include maps\mp\bots_weapon;
#include maps\mp\bots_objective;

bots_init()
{
	// _tweakables::init() can run more than once per map load; every extra run would add another
	// "connected" listener and replay the menuresponse join for every bot (and confuse real players'
	// team menus). One listener per map, ever.
	level.bots_init_calls = ( isdefined( level.bots_init_calls ) ? level.bots_init_calls + 1 : 1 );

	if ( level.bots_init_calls > 1 )
	{
		return;   // _tweakables::init() ran again: keep the single listener from the first call
	}

	setdvar( "bots_join_delay", "3" );

	// log gate: 0 = lifecycle events only (join/spawn/death/balance), 1 = + patrol (reached/replan),
	// 2 = + target changes. Per-frame output is never logged (port contract rule 6: a synchronous file
	// write from 10 bots every 50 ms froze the server).
	// ---- server config (admin\Server.cfg) -----------------------------------------------------------------
	// seta bots_add 10            how many bots to keep connected (0 = none: the dll pump adds nothing by
	//                             itself, raising it adds one bot per second, lowering it kicks the surplus)
	// seta bots_team auto         auto | allies | axis   (auto = the engine's team autoassign)
	// seta bots_balance 1         keep the two teams within one bot of each other (BW teamBots)
	// seta bots_join_delay 3      seconds a new bot waits before joining a team
	setdvarifuninitialized( "bots_add", "0" );
	setdvarifuninitialized( "bots_team", "auto" );
	setdvarifuninitialized( "bots_balance", "1" );
	setdvarifuninitialized( "bots_join_delay", "3" );
	level.bots_join_team = getdvar( "bots_team" );

	setdvarifuninitialized( "bots_debug", "0" );
	// a new map: tell the pump to drop the bot slots of the previous map so they reconnect (the README (bots: map-change rejoin))
	setarchive( "botreclaim" );
	setdvarifuninitialized( "bots_play_against_humans", "1" );   // Bot Warfare behaviour; 0 = the dev mode (bots never target a human)
	level.bots_vs_humans = getdvarint( "bots_play_against_humans" );
	level.bots_log_gate = 0;
	setarchive( "printconsole", "BOTS: init begin map=" + getdvar( "mapname" ) );

	// tuning constants (BW skill defaults) - gsc-tool turns #define into a local variable, so they live on level
	level.bots_aim_time = 0.35;
	level.bots_fire_dot = 0.985;
	level.bots_fire_range = 1500;
	level.bots_target_interval = 0.25;
	level.bots_fov = 0.5;
	level.bots_react_ms = 350;
	level.bots_remember_ms = 500;   // let the stock connect flow settle first (BotsSpawn used 3 s too)
	level.bots_target_giveup_ms = 3000;   // visible target that the bot cannot close on -> drop, re-path

	// waypoint graph for the current map (Bot Warfare format: level.waypoints[i].origin/.type/.children[]).
	// The dispatcher picks maps\mp\<map>\wps_<map>.gsc by getdvar( "mapname" ) and validates the graph
	// (tools/import_waypoints.py regenerates it from ineedbots' iw5_bot_warfare; 36 maps, 8338 nodes).
	// NOTE: clear the loader's compile cache (custom_scripts/.cache) when the include graph changes.
	bots_wp_load();
	setarchive( "printconsole", "BOTS: waypoints loaded n=" + ( isdefined( level.waypoints ) ? level.waypoints.size : -1 ) );

	// Bot Warfare: per-team waypoint usage, A* gives busy paths a penalty so bots spread out
	level.waypointusage = [];
	level.waypointusage[ "allies" ] = [];
	level.waypointusage[ "axis" ] = [];
	// (the "N waypoints loaded" line cannot be printed yet: the dispatcher is installed a frame later)

	level thread bots_on_connected();
	level thread bots_balance();
	level thread bots_hold_prematch();   // ALL gametypes: keep the player-wait window open until every bot is in
	if ( level.gametype == "infect" )
	{
		level thread bots_infect_init();
	}
	level thread bots_manage();

	// Bot Warfare subsystems (ported, one file each; wiring exactly as their header blocks specify)
	maps\mp\bots_aim::bots_aim_init();
	setarchive( "printconsole", "BOTS: aim init ok" );
	maps\mp\bots_weapon::bots_weapon_init();
	setarchive( "printconsole", "BOTS: weapon init ok" );
	maps\mp\bots_objective::bots_objective_init();
	setarchive( "printconsole", "BOTS: objective init ok" );
	maps\mp\bots_grenade::bots_grenade_init();
	setarchive( "printconsole", "BOTS: chat init ok" );
	maps\mp\bots_chat::bots_chat_init();
	maps\mp\bots_killstreak::bots_ks_init();
	setarchive( "printconsole", "BOTS: grenade init ok" );
}

// A bot = a client whose userinfo says so. The dll writes \bot\1 into every slot it claims and
// names it botN; accept either signal so a renamed slot still works.
bots_is_bot()
{
	return issubstr( self.name, "bot" ) || issubstr( self getguid() + "", "bot" );
}

// ================================================================================================
//  PREMATCH HOLD - every gametype, stock ones included.
//  Stock (_gamelogic::waitforplayers) keeps the round from starting while ONE side has nobody
//  spawned yet (level.hasspawned[team] == 0), for scr_game_playerwaittime (15 s) + matchstarttime (5 s).
//  A human who joins a FRESH server spawns at once and raises hasspawned for his side; the bots only
//  start connecting at svs.time 15 s, one per second, so the window closed on the FIRST bot that
//  landed on the other side while nine were still arriving - they spawned into a running round
//  ("join before the bots and it goes crazy; after them - fine"). On a map change nobody has spawned
//  yet, the window stays open for the bots and everything is fine, which is why only a fresh start
//  showed it. Fix: keep both counters at 0 until every bot the server wants (bots_add) is in the
//  world, then let go - the stock raises them again on the next spawn. hasspawned is read nowhere
//  else (the other "hasspawned" in the stock is the player's own field), so holding it is inert.
//  A round can still start without bots: bots_add 0 returns at once, and a cap (25 s) covers a bot
//  count that can never be met.
// ================================================================================================
bots_hold_prematch()
{
	level endon( "game_ended" );
	wanted = getdvarint( "bots_add" );

	if ( wanted <= 0 || !isdefined( level.hasspawned ) )
		return;

	waited = 0;

	for (;;)
	{
		live = 0;

		foreach ( player in level.players )
		{
			if ( isdefined( player ) && isdefined( player.bots_spawned ) && player.bots_spawned )
				live++;
		}

		if ( live >= wanted || waited >= 25 )
		{
			if ( waited >= 25 && live < wanted )
				setarchive( "printconsole", "BOTS: prematch held 25 s, " + live + "/" + wanted + " bots in - releasing" );

			return;
		}

		if ( isdefined( level.hasspawned["axis"] ) && level.hasspawned["axis"] > 0 )
			level.hasspawned["axis"] = 0;

		if ( isdefined( level.hasspawned["allies"] ) && level.hasspawned["allies"] > 0 )
			level.hasspawned["allies"] = 0;

		wait 0.25;
		waited += 0.25;
	}
}

bots_on_connected()
{
	for ( ;; )
	{
		level waittill( "connected", player );

		if ( player bots_is_bot() )
		{
			player thread bots_join();
		}
	}
}


// 5 vs 5: autoassign gets it wrong when 10 bots join in one burst (seen 4/6). Every 2 s move ONE bot
// from the bigger team to the smaller one through the stock menu, exactly like Bot Warfare's
// teamBots(), until the bot counts differ by at most one.
bots_balance()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		wait 2;

		if ( !isdefined( level.teambased ) || !level.teambased )
		{
			continue;
		}

		if ( !getdvarint( "bots_balance" ) || getdvar( "bots_team" ) == "allies" || getdvar( "bots_team" ) == "axis" )
		{
			continue;   // fixed teams or balancing switched off
		}

		// INFECT: the team IS the round state (allies = survivors, axis = infected). A balance switch
		// is a death + zombie respawn mid-round, and it undoes the gametype's own conversions
		// (seen live: "balance bot1 -> axis", seconds later "bot1 -> allies"). Never balance here.
		if ( level.gametype == "infect" )
		{
			continue;
		}

		allies = bots_count( "allies" );
		axis = bots_count( "axis" );

		if ( allies - axis > 1 )
		{
			bots_switch( bots_pick( "allies" ), "axis" );
		}
		else if ( axis - allies > 1 )
		{
			bots_switch( bots_pick( "axis" ), "allies" );
		}
	}
}

// Bot Warfare addBots_loop / manage: the dvar bots_add is the number of bots the server wants. The dll
// pump connects up to it; this side kicks the surplus (kick(entnum) is the engine's own), re-reads
// bots_team every pass and moves a bot that ended up on the wrong team (bots_team allies/axis only).
bots_manage()
{
	level endon( "game_ended" );
	wait 20;   // never right after a map load: the pump re-arms the slots, the engine re-creates the players
	over = 0;  // consecutive passes with more bots than wanted before anything is kicked

	for ( ;; )
	{
		wait 2;
		want = getdvarint( "bots_add" );
		team = getdvar( "bots_team" );
		level.bots_join_team = team;

		if ( want < 0 )
		{
			want = 0;
		}

		bots = [];

		for ( i = 0; i < level.players.size; i++ )
		{
			player = level.players[ i ];

			// only a bot that is really a player entity now: after a map change level.players can still hold
			// the previous map's player entities of the re-armed slots (no name, no sessionstate) next to the
			// new ones - counting them made every real bot "surplus" and the manager kicked all 10 (14:40)
			if ( !player bots_is_bot() || !isdefined( player.bots_spawned ) || !isdefined( player.sessionstate ) || !isdefined( player.name ) )
			{
				continue;
			}

			bots[ bots.size ] = player;
		}

		// the count the pump works with: DISTINCT client slots (entity numbers), not entities
		slots = [];

		for ( i = 0; i < bots.size; i++ )
		{
			n = bots[ i ] getentitynumber();

			if ( !isdefined( slots[ n ] ) )
			{
				slots[ n ] = bots[ i ];
			}
		}

		bots = [];

		for ( n = 0; n < 64; n++ )
		{
			if ( isdefined( slots[ n ] ) )
			{
				bots[ bots.size ] = slots[ n ];
			}
		}

		// surplus: only when it persists for 3 passes (6 s) - right after a map change the engine has both
		// the old and the new player entities of a slot in level.players for a moment, and kicking on that
		// made the pump reconnect, the script kick, ... forever (session 2026-12-22 14:2x)
		if ( bots.size > want )
		{
			over++;

			if ( over < 3 )
			{
				continue;
			}
		}
		else
		{
			over = 0;
		}

		// the newest bots go first (the last ones in level.players)
		for ( i = bots.size - 1; i >= want; i-- )
		{
			bot = bots[ i ];
			bots_log( 0, "kick " + bots_name( bot ) + " (bots_add " + want + ")" );
			kick( bot getentitynumber() );
		}

		over = 0;

		// a fixed team: move bots that autoassigned elsewhere (one per pass: a switch respawns them)
		// INFECT: converted bots live on axis by design - the gametype owns the teams there, never "fix" them
		if ( ( team == "allies" || team == "axis" ) && ( !isdefined( level.bots_infect_no_teamfix ) || !level.bots_infect_no_teamfix ) )
		{
			for ( i = 0; i < level.players.size; i++ )
			{
				player = level.players[ i ];

				if ( player bots_is_bot() && isdefined( player.bots_spawned ) && isdefined( player.team ) && player.team != team )
				{
					bots_switch( player, team );
					break;
				}
			}
		}
	}
}

bots_count( team )
{
	num = 0;

	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player bots_is_bot() && isdefined( player.team ) && player.team == team )
		{
			num++;
		}
	}

	return num;
}

bots_pick( team )
{
	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player bots_is_bot() && isdefined( player.team ) && player.team == team )
		{
			return player;
		}
	}

	return undefined;
}

// The waypoint graph of the RUNNING map. One far call into the virtual script maps/mp/bots_wp_cur, which
// the loader writes per map (hook_core.h WriteWaypointSelector): a dispatcher with 36 far calls made the
// engine fix up - and the loader build - all 36 wps files at map start, and the script memory pool cannot
// hold that many ("exceeded maximum number of child1 script variables" / MT_AllocIndex, smoke p6/p7).
// Before that, a far call into a dispatcher SCRIPT that far-called the wps file crashed at the next far
// call (one nested far call too many while the loader builds the target); this is the proven depth.
bots_wp_load()
{
	maps\mp\bots_wp_cur::load();
	level thread bots_wp_validate_later();
}

bots_wp_validate_later()
{
	wait 2;
	maps\mp\bots_wp::bots_wp_validate();
}

bots_switch( player, toTeam )
{
	if ( !isdefined( player ) )
	{
		return;
	}

	// only move a bot that is not mid-join (its own join thread owns it until spawned)
	if ( !isdefined( player.bots_spawned ) )
	{
		return;
	}

	bots_log( 0, "balance " + bots_name( player ) + " -> " + toTeam );

	// the gametype's own join functions (what Bot Warfare's teamBots uses): a menuresponse "team"
	// on an already-spawned player is ignored by the stock menu, these always switch + respawn
	if ( toTeam == "axis" )
	{
		player thread [[ level.axis ]]();
	}
	else
	{
		player thread [[ level.allies ]]();
	}
}

// Bot Warfare setClasses(), simplified: a test client has an empty playerdata blob, so "class0"
// (the default/recipe classes) resolves to nothing and the stock class menu takes the gun away a
// couple of seconds after spawn. Write 5 real custom classes into the bot's own playerdata and
// join with "custom1".."custom5" - exactly what a human's classes look like to giveLoadout.
bots_setclasses()
{
	loadouts = [];
	loadouts[ loadouts.size ] = [ "iw5_m4",   "iw5_usp45",      "specialty_bulletaccuracy", "specialty_quickdraw",   "specialty_scavenger" ];
	loadouts[ loadouts.size ] = [ "iw5_ak47", "iw5_mp412",      "specialty_hardline",       "specialty_fastreload",  "specialty_stalker" ];
	loadouts[ loadouts.size ] = [ "iw5_scar", "iw5_p99",        "specialty_blindeye",       "specialty_quickdraw",   "specialty_twoprimaries" ];
	loadouts[ loadouts.size ] = [ "iw5_mp5",  "iw5_fnfiveseven","specialty_longersprint",   "specialty_fastreload",  "specialty_stalker" ];
	loadouts[ loadouts.size ] = [ "iw5_m16",  "iw5_44magnum",   "specialty_paint",          "specialty_hardline",    "specialty_bulletaccuracy" ];

	where = "customClasses";

	if ( getdvarint( "xblive_privatematch" ) )
	{
		where = "privateMatchCustomClasses";
	}

	for ( i = 0; i < loadouts.size; i++ )
	{
		l = loadouts[ i ];
		self setplayerdata( where, i, "name", "bot" + ( i + 1 ) );
		self setplayerdata( where, i, "weaponSetups", 0, "weapon", l[ 0 ] );
		self setplayerdata( where, i, "weaponSetups", 0, "attachment", 0, "none" );
		self setplayerdata( where, i, "weaponSetups", 0, "attachment", 1, "none" );
		self setplayerdata( where, i, "weaponSetups", 0, "camo", "none" );
		self setplayerdata( where, i, "weaponSetups", 0, "reticle", "none" );
		self setplayerdata( where, i, "weaponSetups", 0, "buff", "specialty_null" );
		self setplayerdata( where, i, "weaponSetups", 1, "weapon", l[ 1 ] );
		self setplayerdata( where, i, "weaponSetups", 1, "attachment", 0, "none" );
		self setplayerdata( where, i, "weaponSetups", 1, "attachment", 1, "none" );
		self setplayerdata( where, i, "weaponSetups", 1, "camo", "none" );
		self setplayerdata( where, i, "weaponSetups", 1, "reticle", "none" );
		self setplayerdata( where, i, "weaponSetups", 1, "buff", "specialty_null" );
		self setplayerdata( where, i, "perks", 0, "frag_grenade_mp" );      // equipment (BW chooseRandomGrenade): a frag - bots_grenade.gsc needs it
		self setplayerdata( where, i, "perks", 1, l[ 2 ] );
		self setplayerdata( where, i, "perks", 2, l[ 3 ] );
		self setplayerdata( where, i, "perks", 3, l[ 4 ] );
		self setplayerdata( where, i, "perks", 5, "specialty_hardline" );     // killstreak type slot (BW ksType)
		self setplayerdata( where, i, "perks", 6, "smoke_grenade_mp" );     // tactical (BW chooseRandomTactical)
		self setplayerdata( where, i, "deathstreak", "specialty_null" );
	}

	level.bots_loadouts = loadouts;
}

// Join: team first (autoassign - the engine balances the sides itself), then a class.
// Both are stock menu responses, delivered as notifies exactly like the menu buttons do.
bots_join()
{
	self endon( "disconnect" );

	// one join per bot: a replayed "connected" must not send the menu responses again
	if ( isdefined( self.bots_joined ) )
	{
		return;
	}

	self.bots_joined = true;
	wait getdvarfloat( "bots_join_delay" );

	// not on a combat team yet -> pick one (bots_team: auto = the engine's autoassign, or a fixed side)
	if ( !isdefined( self.team ) || ( self.team != "axis" && self.team != "allies" ) )
	{
		team = ( isdefined( level.bots_join_team ) ? level.bots_join_team : "auto" );

		// the stock team menu's response values: "autoassign" | "allies" | "axis" (NOT "auto")
		if ( team != "allies" && team != "axis" )
		{
			team = "autoassign";
		}

		level.bots_join_team = team;

		self notify( "menuresponse", "team_marinesopfor", team );
		setarchive( "printconsole", "BOTS: join " + bots_name( self ) + " (team " + team + ")" );
		wait 1;
	}

	// our own classes in the bot's playerdata (see bots_setclasses), then one of them
	self bots_setclasses();
	self maps\mp\bots_killstreak::bots_ks_setclasses();   // the streak list + type (BW setClasses), before the changeclass menu response

	// A class is needed to spawn - but ONLY ask for one when there is none. A changeclass on an
	// already-spawned player re-runs the stock class menu and freezes the bot.
	// INFECT: never change the class. The gametype hands every player the "gamemode" class
	// (pers["gamemodeLoadout"] = spas12 for survivors, the empty pistol for the infected). A
	// "changeclass custom1" on top of it swaps that loadout for the bot's own custom class, and a
	// test client's playerdata is empty - so the survivors spawned weaponless and spent the round
	// knifing (live: "I have a gun, the bots don't"; 38 shots against 315 knife swings).
	if ( level.gametype != "infect" && ( !isdefined( self.class ) || self.class == "" ) )
	{
		pick = "custom" + ( randomint( 5 ) + 1 );
		self notify( "menuresponse", "changeclass", pick );
		setarchive( "printconsole", "BOTS: join " + bots_name( self ) + " (" + pick + ")" );
	}

	self thread bots_input();
}

// Why does a bot die right after spawn? Log every death with its means-of-death.
bots_watch_death()
{
	self endon( "disconnect" );
	self waittill( "death" );
	bots_log( 0, "DEATH " + bots_name( self ) + " health=" + bots_num( self.health ) + " state=" + bots_name2( self.sessionstate ) + " shots=" + bots_num( self.bots_fire_count ) + " kills=" + bots_num( self.kills ) );
}

// --- logging helpers (every printconsole in this port goes through these) -------------------------
// "text" + undefined is undefined in GSC: the dispatcher then gets a non-string and the line is lost.
// These build the string from safe parts. The dvar is re-read at most once a second.
bots_name( e )
{
	if ( !isdefined( e ) )
	{
		return "?";
	}

	if ( isdefined( e.name ) )
	{
		return e.name;
	}

	return "ent";
}

bots_name2( v )
{
	if ( isdefined( v ) )
	{
		return v;
	}

	return "?";
}

bots_num( v )
{
	if ( isdefined( v ) )
	{
		return "" + v;
	}

	return "?";
}

bots_log( level_, msg )
{
	if ( !isdefined( level.bots_log_gate ) || !isdefined( level.bots_log_last ) || ( gettime() - level.bots_log_last ) > 1000 )
	{
		level.bots_log_last = gettime();
		level.bots_log_gate = getdvarint( "bots_debug" );
	}

	if ( level_ > level.bots_log_gate )
	{
		return;
	}

	setarchive( "printconsole", "BOTS: " + msg );
}

// Input: ONE steering thread per bot for its whole life; it re-plans after every spawn.
bots_input()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		// round-start spawns (infect and the other round gametypes) happen WITHOUT the
		// spawned_player notify: the engine spawns the client directly, so a spawned_player
		// wait never fires and the bot stands forever. Poll: alive = in the world.
		while ( !isalive( self ) )
			wait 0.5;

		self thread bots_think();

		// one think per life; this thread ends the wait when this life ends
		self waittill( "death" );
	}
}

// ================================================================================================
//  Bot Warfare's walk logic, ported from _bot_internal.gsc (movetowards / doWalk / initAStar /
//  removeAStar / getRandomLargestStafe). Only the primitives differ: Bot Warfare's Plutonium
//  builtins (botSetMoveTo, botmovement, botangles, knife, doMantle, stand) are the dll ops here.
// ================================================================================================

// Bot Warfare movetowards: aim at the goal and hold W; every 50 ms re-aim and watch for being stuck.
// Stuck = barely moved for 3 s -> knife, strafe into the freest direction, wait it out, stand.
// Slow (velocity < ~31 u/s) -> try a mantle. Arrives within `arrive` units.
// BW: a bot only stops to fight when it actually has a weapon and the target is in range.
// A test client without a gun keeps walking (never freeze in place staring at an enemy).
bots_can_engage()
{
	if ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) )
	{
		return false;
	}

	weap = self getcurrentweapon();

	if ( !isdefined( weap ) || weap == "none" || weap == "" )
	{
		return false;
	}

	if ( distance( self getorigin(), self.bot_target.entity getorigin() ) > level.bots_fire_range )
	{
		return false;
	}

	return true;
}

bots_movetowards( goal, arrive )
{
	self endon( "death" );
	self endon( "disconnect" );

	if ( !isdefined( goal ) )
	{
		return false;
	}

	slot = self getentitynumber();
	lastori = self getorigin();
	stucks = 0;
	timeslow = 0;
	time = 0;
	arrive2 = arrive * arrive;

	while ( distancesquared( self getorigin(), goal ) > arrive2 )
	{
		// the dodge burst owns the movement keys while it runs (damage reaction, bots_dodge.gsc):
		// yield completely so the strafe flips are not overwritten back to stand-still
		if ( isdefined( self.bots_dodging ) && self.bots_dodging )
		{
			wait 0.05;
			continue;
		}

		// BW killWalkOnEvents: the aim layer owns the view whenever it is engaged (a target it can
		// shoot at, a last-seen look, an after-target burst, a knife) - never fight over setplayerangles.
		if ( isdefined( self.bots_engaged ) && self.bots_engaged )
		{
			// BW walk_loop strafe(), finally ported: when the fight is on, MOVE. Standing still
// is a coffin - an infect zombie needs one knife swing on a standing target. Lateral
// flips at the skill preset rate (behavior.strafe), and when the target is inside knife
// range, back off while firing (the human kiting pattern).
			pick = 0;
			strafe_rate = 30;   // fallback when the skill struct is not ready yet
			if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.behavior ) && isdefined( self.bots_skill.behavior.strafe ) )
			{
				strafe_rate = self.bots_skill.behavior.strafe;
			}
			if ( randomint( 100 ) < strafe_rate )
			{
				pick = randomint( 2 ) * 2 - 1;   // -1 or +1 lateral
			}
			back = 0;
			if ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) )
			{
				d2 = distancesquared( self getorigin(), self.bot_target.entity getorigin() );
				if ( isdefined( d2 ) && d2 < 10000 )
				{
					back = 1;   // knife range: back off while shooting
				}
			}
			if ( back )
			{
				setarchive( "botmovement", slot, -127, pick * 127 );
			}
			else if ( pick )
			{
				setarchive( "botmovement", slot, 0, pick * 127 );
			}
			else
			{
				setarchive( "botmovement", slot, 0, 0 );
			}
			wait 0.1;
			continue;
		}

		vec = goal - self getorigin();
		yaw = vectortoangles( ( vec[0], vec[1], 0 ) )[1];
		// angles through the ENGINE (stock player method - it handles delta_angles itself);
		// the dll only has to hold the move key
		self setplayerangles( ( 0, yaw, 0 ) );
		setarchive( "botmovement", slot, 127, 0 );

		if ( time > 3000 )
		{
			time = 0;

			if ( distancesquared( self getorigin(), lastori ) < 32 * 32 )
			{
				setarchive( "botaction", slot, "+melee" );
				wait 0.1;
				setarchive( "botaction", slot, "-melee" );
				// first try: jump straight at the goal (mantle up the ledge), then the strafe
				setarchive( "botaction", slot, "+gostand" );
				setarchive( "botmovement", slot, 127, 0 );
				wait 0.4;
				setarchive( "botaction", slot, "-gostand" );

				stucks++;
				self notify( "bots_event", "stuck" );
				randomdir = self getRandomLargestStafe( stucks );

				// walk into the freest direction for `stucks` seconds
				end = gettime() + stucks * 1000;

				while ( gettime() < end )
				{
					self setplayerangles( ( 0, randomdir, 0 ) );
					setarchive( "botmovement", slot, 127, 0 );
					wait 0.05;
				}

				setarchive( "botmovement", slot, 0, 0 );
				wait 0.1;
				self.bot_lastnode = -1;
				self.bot_lastsecond = -1;
			}

			lastori = self getorigin();
		}
		else if ( timeslow > 0 && ( timeslow % 1000 ) == 0 )
		{
			// Bot Warfare's doMantle: a ledge that is too high to walk (waypoint graphs link stand
			// nodes across a 60-unit drop: 179 z=-254 -> 187 z=-313 on dome) needs a jump WHILE
			// pushing forward. +gostand is the IW stand/jump button; keep W held through it.
			setarchive( "botaction", slot, "+gostand" );
			setarchive( "botmovement", slot, 127, 0 );
			wait 0.3;
			setarchive( "botaction", slot, "-gostand" );
		}

		wait 0.05;
		time += 50;

		if ( lengthsquared( self getvelocity() ) < 1000 )
		{
			timeslow += 50;
		}
		else
		{
			timeslow = 0;
		}

		if ( time > 30000 )
		{
			setarchive( "botstop", slot );
			return false;   // give this leg up, the caller re-plans
		}
	}

	setarchive( "botmovement", slot, 0, 0 );
	return true;
}

// Bot Warfare getRandomLargestStafe: 8 bullet traces, the direction with the most free space
getRandomLargestStafe( dist )
{
	org = self getorigin() + ( 0, 0, 16 );
	best = 0;
	bestfrac = -1;

	for ( i = 0; i < 8; i++ )
	{
		yaw = i * 45;
		dir = ( cos( yaw ), sin( yaw ), 0 );
		tr = bullettrace( org, org + dir * ( 100 * dist ), false, self );

		if ( tr["fraction"] > bestfrac )
		{
			bestfrac = tr["fraction"];
			best = yaw;
		}
	}

	return best;
}

// Bot Warfare doWalk: A* to the goal, then walk the path node by node (skipping nodes already
// reached so the bot does not rubber-band), then the final straight leg to the goal itself.
// Returns true if the goal was reached.
bots_dowalk( goal, dist )
{
	self endon( "death" );
	self endon( "disconnect" );

	team = undefined;

	if ( isdefined( level.teambased ) && level.teambased && isdefined( self.team ) )
	{
		team = self.team;
	}

	// initAStar
	astar = maps\mp\bots_nav::AStarSearch( self getorigin(), goal, team, false );
	// the path lives in a reused per-bot buffer: the count is delivered separately (a GSC
	// array size never shrinks, so size would include stale high-water slots)
	if ( !isdefined( self.bots_astar_count ) )
	{
		self.bots_astar_count = 0;
	}
	current = self.bots_astar_count - 1;

	if ( current >= 0 && team != undefined )
	{
		self thread bots_cleanup_astar( astar, team );
	}

	// skip waypoints we already completed to prevent rubber banding (doWalk)
	if ( current > 0 && astar[current] == self.bot_lastnode && astar[current - 1] == self.bot_lastsecond )
	{
		astar[current] = undefined;
		current--;
	}

	if ( current >= 0 )
	{
		// check if a waypoint is closer than the goal (doWalk)
		if ( distancesquared( self getorigin(), level.waypoints[astar[current]].origin ) < distancesquared( self getorigin(), goal ) || distancesquared( level.waypoints[astar[current]].origin, playerphysicstrace( self getorigin() + ( 0, 0, 32 ), level.waypoints[astar[current]].origin, false, self ) ) > 1.0 )
		{
			while ( current >= 0 )
			{
				self.bot_next = astar[current];
				self.bot_second = -1;

				if ( current > 0 )
				{
					self.bot_second = astar[current - 1];
				}


				if ( !self bots_movetowards( level.waypoints[self.bot_next].origin, 48 ) )
				{
					return false;
				}

				self.bot_lastnode = self.bot_next;
				self.bot_lastsecond = self.bot_second;

				if ( team != undefined )
				{
					maps\mp\bots_nav::RemoveWaypointUsage( astar[current], team );
				}

				astar[current] = undefined;
				current--;
			}
		}
	}

	self.bot_next = -1;
	self.bot_lastnode = -1;
	self.bot_lastsecond = -1;

	// final leg to the goal itself
	if ( distancesquared( self getorigin(), goal ) > dist * dist )
	{
		self bots_movetowards( goal, dist );
	}

	return ( distancesquared( self getorigin(), goal ) <= dist * dist );
}

// cleanUpAStar: free the usage counters if we die / re-plan mid-path
bots_cleanup_astar( astar, team )
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "spawned_player" );
	self waittill( "kill_goal" );

	for ( i = self.bots_astar_count - 1; i >= 0; i-- )
	{
		if ( isdefined( astar[i] ) )
		{
			maps\mp\bots_nav::RemoveWaypointUsage( astar[i], team );
		}
	}
}

// The patrol: pick a random stand node as destination, Bot Warfare doWalk to it, pick again.
bots_think()
{
	self endon( "death" );
	self endon( "disconnect" );

	self.bots_spawned = true;
	self.bot_lastnode = -1;
	self.bot_lastsecond = -1;
	bots_log( 0, "spawn " + bots_name( self ) + " team=" + bots_name2( self.team ) + " class=" + bots_name2( self.class ) );
	self thread bots_watch_death();
	self thread bots_watch_enemies();
	self thread bots_target();
	self thread maps\mp\bots_aim::bots_aim_spawn();   // Bot Warfare aim + skill (supersedes the old bots_aim())
	self thread bots_weapon_spawn();          // Bot Warfare weapon handling (reload / stance / fire discipline)
	self thread maps\mp\bots_objective::bots_objective_spawn();   // Bot Warfare objectives (dom / koth / sd / camp / follow)
	self thread maps\mp\bots_grenade::bots_grenade_spawn();    // Bot Warfare grenades (frag / smoke, throw-back, flee)
	self thread maps\mp\bots_dodge::bots_dodge_spawn();   // damage reaction: dodge burst on taking hits (bots_dodge.gsc)
	self thread maps\mp\bots_chat::bots_chat_spawn();    // Bot Warfare chat (quickmessages on kill / death / grenade ...)
	self thread maps\mp\bots_killstreak::bots_ks_spawn();    // Bot Warfare killstreaks (use earned streaks, steer predator / gunners, crates)
	self thread bots_aim_release();

	wait 0.5;

	slot = self getentitynumber();

	for ( ;; )
	{
		dest = self bots_random_node();

		if ( dest < 0 )
		{
			setarchive( "botstop", slot );
			wait 1;
			continue;
		}

		reached = self maps\mp\bots_objective::bots_walk_patrol( level.waypoints[dest].origin, 64 );

		if ( reached )
		{
			bots_log( 1, "reached " + bots_name( self ) + " node " + dest );
		}
		else
		{
			bots_log( 1, "replan " + bots_name( self ) );
			self notify( "kill_goal" );
			wait 0.5;
		}
	}
}

// ================================================================================================
//  AIM + FIRE - port of Bot Warfare _bot_internal::aim_loop / bot_lookat / botFire (the core)
//  While the bot has a target it turns towards it smoothly (BW: aim_time, not a snap) and fires
//  when the crosshair is on the enemy (BW: conedot >= skill.fire_angle). Patrol gives way.
//  Angles through setplayerangles() (the cmd angles are offset by ps.delta_angles on this engine).
// ================================================================================================


bots_aim()
{
	self endon( "disconnect" );
	self endon( "death" );

	for ( ;; )
	{
		wait 0.05;

		if ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) )
		{
			continue;
		}

		target = self.bot_target.entity;

		if ( !isreallyalive( target ) )
		{
			continue;
		}

		if ( target.sessionstate != "playing" || !maps\mp\_utility::isreallyalive( target ) )
		{
			continue;   // no skeleton yet: gettagorigin would spam AimTarget_GetTagPos
		}
		slot = self getentitynumber();
		eye = self geteye();
		aimpos = target gettagorigin( "j_head" );
		dist = distance( self getorigin(), target getorigin() );

		// BW bot_lookat: turn in steps over aim_time so it looks like aiming, not a snap
		want = vectortoangles( aimpos - eye );
		cur = self getplayerangles();
		// BW bot_lookat: steps = aim_time * 20 computed from the REMAINING angle, and a minimum
		// turn per step so the swing converges instead of creeping (Zeno): at least 3 deg per step.
		dyaw = want[ 1 ] - cur[ 1 ];

		while ( dyaw > 180 )
		{
			dyaw -= 360;
		}

		while ( dyaw < -180 )
		{
			dyaw += 360;
		}

		// pitch: vectortoangles returns [0..360) but playerangles pitch is [-90..90] - "356" is -4 deg.
		// Without this the pitch summed into the sky (want 356 vs engine 123 -> +33/step -> "looking up").
		dpitch = want[ 0 ] - cur[ 0 ];

		while ( dpitch > 180 )
		{
			dpitch -= 360;
		}

		while ( dpitch < -180 )
		{
			dpitch += 360;
		}

		steps = int( level.bots_aim_time * 20 );

		if ( steps < 1 )
		{
			steps = 1;
		}

		turny = dyaw / steps;
		turnp = dpitch / steps;

		if ( abs( turny ) < 3 && abs( dyaw ) >= 3 )
		{
			turny = ( dyaw > 0 ) ? 3 : -3;
		}

		if ( abs( turnp ) < 2 && abs( dpitch ) >= 2 )
		{
			turnp = ( dpitch > 0 ) ? 2 : -2;
		}

		newpitch = cur[ 0 ] + turnp;

		while ( newpitch > 180 )
		{
			newpitch -= 360;
		}

		while ( newpitch < -180 )
		{
			newpitch += 360;
		}

		self setplayerangles( ( newpitch, cur[ 1 ] + turny, 0 ) );

		// stand still while aiming (BW stops to shoot); keep facing the target
		setarchive( "botmovement", slot, 0, 0 );

		// fire when the view is on the enemy: dot(forward, toEnemy) >= fire_dot
		fwd = anglestoforward( self getplayerangles() );
		to = vectornormalize( aimpos - eye );
		dot = vectordot( fwd, to );


		if ( dot >= level.bots_fire_dot && dist < level.bots_fire_range )
		{
			setarchive( "botaction", slot, "+attack" );
			self.bot_firing = true;

		}
		else if ( isdefined( self.bot_firing ) )
		{
			setarchive( "botaction", slot, "-attack" );
			self.bot_firing = undefined;
		}
	}
}

// release the trigger when the target is gone / we died (a dead bot must not hold fire)
bots_aim_release()
{
	self endon( "disconnect" );
	self endon( "death" );
	self waittill( "death" );
	setarchive( "botaction", self getentitynumber(), "-attack" );
	setarchive( "botaction", self getentitynumber(), "-speed" );
}

// ================================================================================================
//  TARGETING - port of Bot Warfare _bot_internal::target / target_loop (the core, no cache layer)
//  Every level.bots_target_interval: scan level.players for the best visible enemy.
//    * same team / not "playing" / dead        -> never a target
//    * FOV cone: getConeDotForward(enemy, me, myForward) >= level.bots_fov (BW: skill.fov)
//    * visible: bullettracepassed eye -> enemy (BW also uses a smoke trace + bone checks)
//    * reaction: an enemy must be seen for level.bots_react_ms before it counts (BW: init_react_time)
//    * memory: a lost target is kept for level.bots_remember_ms (BW: remember_time)
//    * pick: the enemy seen most recently (BW: smallest time since its last trace)
//  self.bot_target = { entity, origin, last_seen, first_seen }  or undefined.
// ================================================================================================


bots_target()
{
	self endon( "disconnect" );
	self endon( "death" );

	self.bot_target = undefined;
	self.bot_target_ticks = 0;
	bots_log( 3, "target thread start " + bots_name( self ) );

	for ( ;; )
	{
		wait level.bots_target_interval;
		self.bot_target_ticks++;

		if ( level.bots_log_gate >= 3 && ( self.bot_target_ticks % 8 ) == 0 )
		{
			bots_log( 3, "target tick " + bots_name( self ) + " #" + self.bot_target_ticks );
		}

		self bots_target_loop();
	}
}

bots_target_loop()
{
	myeye = self geteye();
	myforward = anglestoforward( self getplayerangles() );
	now = gettime();

	// drop the current target when it is no longer targetable
	if ( isdefined( self.bot_target ) )
	{
		t = self.bot_target.entity;

		if ( !isdefined( t ) || !isreallyalive( t ) || t.sessionstate != "playing" || ( level.teambased && t.team == self.team ) )
		{
			self.bot_target = undefined;
		}
		else if ( now - self.bot_target.last_seen > level.bots_remember_ms )
		{
			self.bot_target = undefined;
		}
		else
		{
			// stuck-target guard: the target stayed visible but the bot closed no distance for
			// BOTS_TARGET_GIVEUP_MS (it stands still to aim, the enemy is out of fire range -> the old
			// "target bot3 -> bot5 dist=1397" x thousands hang). Drop it so the patrol re-paths towards it.
			d = distance( self.origin, t.origin );

			if ( !isdefined( self.bot_target.best_dist ) || d < self.bot_target.best_dist - 64 )
			{
				self.bot_target.best_dist = d;
				self.bot_target.best_time = now;
			}
			else if ( now - self.bot_target.best_time > level.bots_target_giveup_ms )
			{
				bots_log( 2, "giveup " + bots_name( self ) + " -> " + bots_name( t ) + " dist=" + int( d ) );
				self.bot_target = undefined;
			}
		}
	}

	best = undefined;
	besttime = 2147483647;
	// diagnostics (bots_debug 3 only): why no target - one line per bot per 2 s, never per frame
	diag_foe = 0; diag_fov = 0; diag_vis = 0; diag_react = 0; diag_ok = 0; diag_headz = 0; diag_dist = 0;

	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player == self )
		{
			continue;
		}

		// Bot Warfare: humans are enemies like bots are. bots_play_against_humans 0 = the old dev mode
		// (never target a human), for servers that only want bot-vs-bot in the background.
		if ( !level.bots_vs_humans && !player bots_is_bot() )
		{
			continue;
		}

		if ( ( level.teambased && self.team == player.team ) || player.sessionstate != "playing" || !isreallyalive( player ) )
		{
			continue;
		}

		diag_foe++;
		diag_dist += distance( self.origin, player.origin );

		// FOV (unless already our target: BW lets the current target bypass the cone)
		keep = ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) && self.bot_target.entity == player );

		// BW getConeDotForward: vectordot( vectornormalize( to - from ), forward )
		if ( !keep && vectordot( vectornormalize( player.origin - self.origin ), myforward ) < level.bots_fov )
		{
			diag_fov++;
			continue;
		}

		// BW (1619-1621): sighttracepassed( myEye, bone, false, undefined ) then bullettrace - ignore NOTHING
		// (not the target): the trace has to reach the bone, not pass through it
		if ( player.sessionstate != "playing" || !maps\mp\_utility::isreallyalive( player ) )
		{
			continue;   // no skeleton: skip the sight trace to the head
		}
		head = player gettagorigin( "j_head" );
		visible = sighttracepassed( myeye, head, false, undefined );
		diag_headz += head[ 2 ];

		if ( !visible )
		{
			diag_vis++;
			continue;
		}

		// reaction time: a NEW enemy has to be seen this frame and still be fresh
		if ( !keep && !isdefined( self.bot_seen[ player getentitynumber() ] ) )
		{
			diag_react++;
			continue;
		}

		diag_ok++;

		// pick the enemy whose last sighting is the most recent
		seen = now;

		if ( keep )
		{
			seen = self.bot_target.last_seen;
		}

		timeDiff = now - seen;

		if ( timeDiff < besttime )
		{
			besttime = timeDiff;
			best = player;
		}
	}

	if ( level.bots_log_gate >= 3 && ( !isdefined( self.bot_diag_time ) || gettime() - self.bot_diag_time > 2000 ) )
	{
		self.bot_diag_time = gettime();
		bots_log( 3, "diag " + bots_name( self ) + " foes=" + diag_foe + " fov-out=" + diag_fov + " invisible=" + diag_vis + " unreacted=" + diag_react + " ok=" + diag_ok + " seen=" + ( isdefined( self.bot_seen ) ? self.bot_seen.size : -1 ) + " dist=" + ( diag_foe ? int( diag_dist / diag_foe ) : -1 ) + " headz=" + int( diag_headz ) + " eye=" + int( myeye[ 2 ] ) + " ang=" + int( self getplayerangles()[ 1 ] ) );
	}

	if ( isdefined( best ) )
	{
		// BW: a newly seen enemy gets a createTargetObj + a "new_enemy" notify
		newenemy = ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) || self.bot_target.entity != best );

		// IW5 NEVER frees a spawnstruct (see bots_objective.gsc "no structs, no threads"): one struct
		// per target update leaked thousands of entries per round and exhausted the 51200-entry
		// script-variable pool ("exceeded maximum number of child0 script variables"). Create once,
		// update the fields in place instead.
		if ( !isdefined( self.bot_target ) )
		{
			self.bot_target = spawnstruct();
		}
		self.bot_target.entity = best;
		self.bot_target.origin = best.origin;
		self.bot_target.last_seen = now;
		self.bot_seen[ best getentitynumber() ] = now;

		if ( newenemy )
		{
			bots_log( 2, "target " + bots_name( self ) + " -> " + bots_name( best ) + " dist=" + int( distance( self.origin, best.origin ) ) );
			self notify( "new_enemy" );
		}
	}
}

// every visible enemy gets stamped here; bots_target_loop only targets a player that has a stamp
// older than level.bots_react_ms (BW: init_react_time) - the bot does not snap onto a fresh sighting
bots_watch_enemies()
{
	self endon( "disconnect" );
	self endon( "death" );

	if ( !isdefined( self.bot_seen ) )
	{
		self.bot_seen = [];
	}

	for ( ;; )
	{
		wait 0.1;
		myeye = self geteye();

		for ( i = 0; i < level.players.size; i++ )
		{
			player = level.players[ i ];

			if ( player == self || ( !level.bots_vs_humans && !player bots_is_bot() ) || ( level.teambased && player.team == self.team ) || player.sessionstate != "playing" || !isreallyalive( player ) )
			{
				continue;
			}

			if ( sighttracepassed( myeye, player gettagorigin( "j_head" ), false, undefined ) )
			{
				self.bot_seen[ player getentitynumber() ] = gettime();
			}
		}
	}
}

bots_random_node()
{
	// a map without a waypoint file legitimately has none (the dispatcher returns 0): no randomint( 0 )
	if ( !isdefined( level.waypoints ) || !level.waypoints.size )
	{
		return -1;
	}

	for ( tries = 0; tries < 30; tries++ )
	{
		i = randomint( level.waypoints.size );

		if ( level.waypoints[i].type == "stand" )
		{
			return i;
		}
	}

	return -1;
}


// ================================================================================================
//  INFECT. The GAMETYPE lives in maps/mp/infect_custom.gsc (the bridge override
//  custom_scripts/maps/mp/gametypes/infect.gsc -> a new script, no size limit): loadouts,
//  starting infected, survivor HP, the final-rogue howitzer. This file keeps the BOT side only:
//    - bots_infect_brain: infected bots chase the nearest survivor
//    - bots_infect_extra / bots_infect_hp: STOCK-GAMETYPE FALLBACK, they run only when the
//      bridge is not live (level.infect_custom_active unset) - otherwise two owners would
//      double-convert
//    - bots_aim_can_fire: the infected never shoot (the knife is their weapon)
//    - bots_balance: never moves a bot between teams in infect (the team IS the round state)
//  Started from bots_init when g_gametype is infect.
//  (The old "a small custom script overflowed its variable pool" note is history: the full-size
//  infect_custom.gsc ran clean for minutes live; the real crashes of that time were bots.gsc
//  edits - see git 7682fd2..7142e91.)
// ================================================================================================
bots_infect_init()
{
	if ( !isdefined( level.infect_teamscores ) )
	{
		level.infect_teamscores = [];
		level.infect_teamscores["axis"] = 0;
		level.infect_teamscores["allies"] = 0;
	}

	// bots.gsc: never drag converted bots back to allies - the gametype owns the teams
	level.bots_infect_no_teamfix = 1;
	level.infect_extra_initial = 1;

	level thread bots_infect_brain();

	// GAMETYPE-OWNED while the bridge override is live: infect_custom (maps/mp/infect_custom.gsc)
	// does the extra starting infected in its own draft and keeps survivor HP. These two are the
	// stock-gametype fallback only - running both owners double-converted and double-counted.
	if ( !isdefined( level.infect_custom_active ) )
	{
		level thread bots_infect_extra();
		level thread bots_infect_hp();
	}

	iprintlnbold( "^1CUSTOM INFECT^7: knife+throwing knife zombies | 2 starting | 150 HP survivors" );
}

// infected carry nothing but the knife and a throwing knife (overrides the stock loadouts,
// which the gametype script sets before we run - write order: stock first, these last)
bots_infect_zombie_loadout( key )
{
	level.infect_loadouts[key]["loadoutPrimary"] = "none";
	level.infect_loadouts[key]["loadoutPrimaryAttachment"] = "none";
	level.infect_loadouts[key]["loadoutPrimaryAttachment2"] = "none";
	level.infect_loadouts[key]["loadoutPrimaryBuff"] = "specialty_null";
	level.infect_loadouts[key]["loadoutPrimaryCamo"] = "none";
	level.infect_loadouts[key]["loadoutPrimaryReticle"] = "none";
	level.infect_loadouts[key]["loadoutSecondary"] = "none";
	level.infect_loadouts[key]["loadoutSecondaryAttachment"] = "none";
	level.infect_loadouts[key]["loadoutSecondaryAttachment2"] = "none";
	level.infect_loadouts[key]["loadoutSecondaryBuff"] = "specialty_null";
	level.infect_loadouts[key]["loadoutSecondaryCamo"] = "none";
	level.infect_loadouts[key]["loadoutSecondaryReticle"] = "none";
	level.infect_loadouts[key]["loadoutEquipment"] = "throwingknife_mp";
	level.infect_loadouts[key]["loadoutOffhand"] = "none";
	level.infect_loadouts[key]["loadoutPerk1"] = "specialty_longersprint";
	level.infect_loadouts[key]["loadoutPerk2"] = "specialty_null";
	level.infect_loadouts[key]["loadoutPerk3"] = "specialty_null";
	level.infect_loadouts[key]["loadoutDeathstreak"] = "specialty_null";
	level.infect_loadouts[key]["loadoutJuggernaut"] = 0;
	level.infect_loadouts[key]["loadoutStreakType"] = "assault";
	level.infect_loadouts[key]["loadoutKillstreak1"] = "none";
	level.infect_loadouts[key]["loadoutKillstreak2"] = "none";
	level.infect_loadouts[key]["loadoutKillstreak3"] = "none";
}

// INFECT brain: every infected BOT hunts the nearest living survivor. bots_objective has no
// infect thinker (not a ported gametype), so zombies would otherwise wander the patrol randomly.
// BW goal API: bots_set_goal pre-empts the patrol leg and bots_walk_patrol walks to it, re-pathing
// every pass as the survivor moves. Aim/knife attack is handled by bots_target/bots_aim.
bots_infect_brain()
{
	level endon( "game_ended" );

	for (;;)
	{
		wait 2.0;

		players = level.players;
		survivors = [];
		zombies = [];

		for ( i = 0; i < players.size; i++ )
		{
			p = players[i];
			if ( isdefined( p ) && isalive( p ) && isdefined( p.team ) )
			{
				if ( p.team == "allies" )
					survivors[survivors.size] = p;
				else if ( p.team == "axis" && p bots_is_bot() )
					zombies[zombies.size] = p;
			}
		}

		if ( survivors.size == 0 || zombies.size == 0 )
			continue;

		for ( i = 0; i < zombies.size; i++ )
		{
			z = zombies[i];

			if ( !isdefined( z.bots_spawned ) )
				continue;

			best = undefined;
			bestd = 999999;
			for ( k = 0; k < survivors.size; k++ )
			{
				d = distance( z.origin, survivors[k].origin );
				if ( d < bestd )
				{
					bestd = d;
					best = survivors[k];
				}
			}

			if ( !isdefined( best ) )
				continue;

			// keep chasing the same target while it stays close; re-goal on target change or drift
			if ( isdefined( z.inf_chase ) && z.inf_chase == best && distance( z.origin, best.origin ) < 400 )
				continue;

			z.inf_chase = best;
			z maps\mp\bots_objective::bots_set_goal( best.origin, 96 );
			bots_log( 1, "zombie " + bots_name( z ) + " hunts " + bots_name( best ) );
		}
	}
}

// first-spawn fix, per player on connect: spawns during prematch/grace do not raise
// spawned_player on the player entity, so the per-bot think loop never starts (bots stand).
// Every connect gets one full spawnplayer respawn after prematch - the same mechanics as the
// infection conversion - which raises spawned_player and starts everything (walk, aim, fight).

// stock picks exactly ONE initial infected; convert more after the draft, the exact stock
// conversion sequence (mirrors the tail of choosefirstinfected)
bots_infect_extra()
{
	level endon( "game_ended" );
	maps\mp\_utility::gameflagwait( "prematch_done" );
	while ( !isdefined( level.infect_chosefirstinfected ) || !level.infect_chosefirstinfected )
		wait 0.5;
	wait 2.0;

	extra = level.infect_extra_initial;
	while ( extra > 0 )
	{
		pool = [];
		players = level.players;
		for ( i = 0; i < players.size; i++ )
		{
			p = players[i];
			if ( isdefined( p ) && isalive( p ) && p.team == "allies" && !isdefined( p.isinitialinfected ) )
				pool[pool.size] = p;
		}
		if ( pool.size > 0 )
		{
			victim = pool[randomint( pool.size )];
			bots_infect_convert( victim );
			extra--;
			wait 2.0;
		}
		else
			wait 1.0;
	}
}

bots_infect_convert( p )
{
	p maps\mp\gametypes\_playerlogic::removefromalivecount();
	p maps\mp\gametypes\_menus::addtoteam( "axis" );
	p.infect_isbeingchosen = undefined;
	p.isinitialinfected = 1;
	level.infect_teamscores["allies"]--;
	level.infect_teamscores["axis"]++;
	bots_infect_updateteamscores();
	p maps\mp\gametypes\_playerlogic::addtoalivecount();
	p.pers["gamemodeLoadout"] = level.infect_loadouts["axis_initial"];
	spot = spawn( "script_model", p.origin );
	spot.angles = p.angles;
	spot.playerspawnpos = p.origin;
	spot.notti = 1;
	p.setspawnpoint = spot;
	p notify( "faux_spawn" );
	p.faux_spawn_stance = p getstance();
	p thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
	maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured" );
	iprintlnbold( "^1" + p.name + "^7 is infected!" );
}

bots_infect_updateteamscores()
{
	game["teamScores"]["axis"] = level.infect_teamscores["axis"];
	setteamscore( "axis", level.infect_teamscores["axis"] );
	game["teamScores"]["allies"] = level.infect_teamscores["allies"];
	setteamscore( "allies", level.infect_teamscores["allies"] );
}

// survivors: juggernaut light - 150 HP
bots_infect_hp()
{
	level endon( "game_ended" );
	for (;;)
	{
		wait 1;
		players = level.players;
		for ( i = 0; i < players.size; i++ )
		{
			p = players[i];
			if ( isdefined( p ) && isalive( p ) && p.team == "allies" && p.maxhealth < 150 )
			{
				p.maxhealth = 150;
				p.health = 150;
			}
		}
	}
}
