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

bots_init()
{
	// _tweakables::init() can run more than once per map load; every extra run would add another
	// "connected" listener and replay the menuresponse join for every bot (and confuse real players'
	// team menus). One listener per map, ever.
	level.bots_init_calls = ( isdefined( level.bots_init_calls ) ? level.bots_init_calls + 1 : 1 );
	setarchive( "printconsole", "BOTS: bots_init call #" + level.bots_init_calls );

	if ( level.bots_init_calls > 1 )
	{
		return;   // _tweakables::init() ran again: keep the single listener from the first call
	}

	setdvar( "bots_join_delay", "3" );   // let the stock connect flow settle first (BotsSpawn used 3 s too)

	level thread bots_on_connected();
	level thread bots_balance();
}

// A bot = a client whose userinfo says so. The dll writes \bot\1 into every slot it claims and
// names it botN; accept either signal so a renamed slot still works.
bots_is_bot()
{
	return issubstr( self.name, "bot" ) || issubstr( self getguid() + "", "bot" );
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

	setarchive( "printconsole", "BOTS: balance " + player.name + " -> " + toTeam );
	player notify( "menuresponse", "team_marinesopfor", toTeam );
	wait 1;
	player notify( "menuresponse", "changeclass", "class0" );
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

	// not on a combat team yet -> pick one
	if ( !isdefined( self.team ) || ( self.team != "axis" && self.team != "allies" ) )
	{
		self notify( "menuresponse", "team_marinesopfor", "autoassign" );
		setarchive( "printconsole", "BOTS: join " + self.name + " (team autoassign)" );
		wait 1;
	}

	// A class is needed to spawn - but ONLY ask for one when there is none. A changeclass on an
	// already-spawned player re-runs the stock class menu: userinfo change -> ClientUserinfoChanged
	// -> the engine resets sess.sessionState to 0 and the bot freezes (it walked 1-2 s, then stood).
	if ( !isdefined( self.class ) || self.class == "" )
	{
		self notify( "menuresponse", "changeclass", "class0" );
		setarchive( "printconsole", "BOTS: join " + self.name + " (class0)" );
	}

	self thread bots_input();
}

// Why does a bot die right after spawn? Log every death with its means-of-death.
bots_watch_death()
{
	self endon( "disconnect" );
	self waittill( "death" );
	setarchive( "printconsole", "BOTS: DEATH " + self.name + " at health=" + self.health + " state=" + self.sessionstate );
}

// Input: one thread per spawn, started only after the join so the first usercmd is not lost.
bots_input()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "spawned_player" );
		self thread bots_think();
	}
}

// The simplest input there is: walk forward, turn to a fresh heading every 2 s.
// The dll dispatcher turns these into the bot's usercmd. Input goes through the FUNCTION slot
// (setarchive, the one channel the engine actually routes to our dispatcher) with the client slot
// passed explicitly - method calls (self setrank) never reach it:
//   setarchive( "botmovement", slot, forward, right )     forward/right: -127..127
//   setarchive( "botangles",   slot, pitch, yaw, roll )   degrees
bots_think()
{
	self endon( "death" );
	self endon( "disconnect" );

	// self.team / self.class exist only if the stock join really ran: this line is the proof.
	self.bots_spawned = true;
	setarchive( "printconsole", "BOTS: spawn " + self.name + " team=" + self.team + " class=" + self.class + " health=" + self.health + " sess=" + self.sessionstate );
	self thread bots_watch_death();

	// WATCH: log the engine sessionState every 0.1 s for the first second after spawn, to catch
	// the exact moment (and the script that) flips it from "playing" back to something else.

	wait 1;

	for ( ;; )
	{
		setarchive( "botangles", self getentitynumber(), 0, randomint( 360 ), 0 );
		setarchive( "botmovement", self getentitynumber(), 127, 0 );
		wait 2;

		// movement proof, but only for ONE bot and every 5th cycle (Log() is a synchronous file write)
		if ( self.name == "bot1" )
		{
			self.bots_posn = ( isdefined( self.bots_posn ) ? self.bots_posn + 1 : 1 );

				if ( self.bots_posn % 5 == 1 )
				{
					setarchive( "printconsole", "BOTS: pos " + self.name + " " + self getorigin() );
				}
		}
	}
}
