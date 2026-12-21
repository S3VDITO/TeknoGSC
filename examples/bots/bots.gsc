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
#include maps\mp\bots_nav;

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

	// Bot Warfare: per-team waypoint usage, A* gives busy paths a penalty so bots spread out
	level.waypointusage = [];
	level.waypointusage[ "allies" ] = [];
	level.waypointusage[ "axis" ] = [];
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

// Input: ONE steering thread per bot for its whole life; it re-plans after every spawn.
bots_input()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "spawned_player" );
		self thread bots_think();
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
		vec = goal - self getorigin();
		yaw = vectortoangles( ( vec[0], vec[1], 0 ) )[1];
		// angles through the ENGINE (stock player method - it handles delta_angles itself);
		// the dll only has to hold the move key
		self setplayerangles( ( 0, yaw, 0 ) );
		setarchive( "botmovement", slot, 127, 0 );

		if ( time > 3000 )
		{
			time = 0;

			if ( self.name == "bot1" || self.name == "bot2" )
			{
				ang = self getplayerangles();
				setarchive( "printconsole", "BOTS: ang " + self.name + " engine=" + ang[0] + "," + ang[1] + " want=" + yaw );
				o = self getorigin();
				setarchive( "printconsole", "BOTS: where " + self.name + " xy=" + int( o[0] ) + "," + int( o[1] ) + " z=" + int( o[2] ) + " alive=" + self.health + " sess=" + self.sessionstate );
				setarchive( "printconsole", "BOTS: leg " + self.name + " dist=" + int( distance( self getorigin(), goal ) ) + " vel=" + int( length( self getvelocity() ) ) + " z=" + int( self getorigin()[2] ) );
			}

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
				randomdir = self getRandomLargestStafe( stucks );
				setarchive( "printconsole", "BOTS: stuck " + self.name + " x" + stucks + " -> " + randomdir );

				// walk into the freest direction for `stucks` seconds
				end = gettime() + stucks * 1000;

				while ( gettime() < end )
				{
					setarchive( "botangles", slot, 0, randomdir, 0 );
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
	current = astar.size - 1;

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

				setarchive( "printconsole", "BOTS: walk " + self.name + " node " + self.bot_next + " (" + current + " left)" );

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

	for ( i = astar.size - 1; i >= 0; i-- )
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
	setarchive( "printconsole", "BOTS: spawn " + self.name + " team=" + self.team + " class=" + self.class );
	self thread bots_watch_death();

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

		setarchive( "printconsole", "BOTS: goal " + self.name + " -> node " + dest );
		reached = self bots_dowalk( level.waypoints[dest].origin, 64 );

		if ( reached )
		{
			setarchive( "printconsole", "BOTS: reached " + self.name + " node " + dest );
		}
		else
		{
			setarchive( "printconsole", "BOTS: replan " + self.name );
			self notify( "kill_goal" );
			wait 0.5;
		}
	}
}

bots_random_node()
{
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
