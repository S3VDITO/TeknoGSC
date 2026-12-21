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
#include maps\mp\mp_dome\wps_dome;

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

	// waypoint graph for the current map (Bot Warfare format: level.waypoints[i].origin/.type/.children[])
	maps\mp\mp_dome\wps_dome::load_waypoints();
	// (the "N waypoints loaded" line cannot be printed yet: the dispatcher is installed a frame later)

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
	// NO changeclass here: on a spawned player it re-runs the class menu and freezes the bot.
	// The stock team change respawns the bot with the class it already has.
	wait 1;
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

// Waypoint patrol, Bot Warfare style: stand on a node, pick one of its children (never the node we
// came from), walk to it in a straight line, repeat. The dll turns the two setarchive calls into the
// bot's usercmd (angles + the W button). Nodes other than "stand" are skipped: crouch/climb/grenade/
// claymore/javelin need moves this minimal patrol does not have.
bots_think()
{
	self endon( "death" );
	self endon( "disconnect" );

	self.bots_spawned = true;
	setarchive( "printconsole", "BOTS: spawn " + self.name + " team=" + self.team + " class=" + self.class );
	self thread bots_watch_death();

	wait 0.5;

	slot = self getentitynumber();
	cur = bots_nearest_node( self getorigin() );   // node we start from
	prev = -1;                                    // node we came from

	for ( ;; )
	{
		next = bots_next_node( cur, prev );

		if ( next < 0 )
		{
			setarchive( "botstop", slot );
			wait 1;
			cur = bots_nearest_node( self getorigin() );
			prev = -1;
			continue;
		}

		goal = level.waypoints[ next ].origin;
		setarchive( "printconsole", "BOTS: patrol " + self.name + " node " + cur + " -> " + next );

		// steer towards the node until close enough (re-aim every 0.2 s; the dll applies it per frame)
		for ( tries = 0; tries < 150; tries++ )   // 30 s cap per leg, then re-plan from the nearest node
		{
			vec = goal - self getorigin();
			vec = ( vec[ 0 ], vec[ 1 ], 0 );   // ignore height: nodes are at floor level, bots walk on it
			dist = length( vec );

			if ( dist < 48 )
			{
				break;
			}

			yaw = vectortoangles( vec )[ 1 ];
			setarchive( "botangles", slot, 0, yaw, 0 );
			setarchive( "botmovement", slot, 127, 0 );

			wait 0.2;
		}

		prev = cur;
		cur = next;
	}
}

// nearest "stand" node to a point
bots_nearest_node( origin )
{
	best = -1;
	bestd = 1e9;

	for ( i = 0; i < level.waypoints.size; i++ )
	{
		node = level.waypoints[ i ];

		if ( node.type != "stand" )
		{
			continue;
		}

		d = distancesquared( origin, node.origin );

		if ( d < bestd )
		{
			bestd = d;
			best = i;
		}
	}

	return best;
}

// a child of `cur` that is walkable and not `prev`; -1 if the node has none
bots_next_node( cur, prev )
{
	node = level.waypoints[ cur ];
	choices = [];

	if ( !isdefined( node.children ) )
	{
		return -1;
	}

	for ( i = 0; i < node.children.size; i++ )
	{
		c = node.children[ i ];

		if ( c == prev )
		{
			continue;
		}

		if ( !isdefined( level.waypoints[ c ] ) || level.waypoints[ c ].type != "stand" )
		{
			continue;
		}

		choices[ choices.size ] = c;
	}

	if ( !choices.size )
	{
		return ( prev >= 0 ) ? prev : -1;   // dead end: go back the way we came
	}

	return choices[ randomint( choices.size ) ];
}
