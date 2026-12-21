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
	self thread bots_watch_enemies();
	self thread bots_target();
	self thread bots_aim();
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

// ================================================================================================
//  AIM + FIRE - port of Bot Warfare _bot_internal::aim_loop / bot_lookat / botFire (the core)
//  While the bot has a target it turns towards it smoothly (BW: aim_time, not a snap) and fires
//  when the crosshair is on the enemy (BW: conedot >= skill.fire_angle). Patrol gives way.
//  Angles through setplayerangles() (the cmd angles are offset by ps.delta_angles on this engine).
// ================================================================================================

#define BOTS_AIM_TIME 0.35          // BW skill.aim_time: seconds to swing onto a new target
#define BOTS_FIRE_DOT 0.985         // ~10 deg: fire when facing the enemy this closely
#define BOTS_FIRE_RANGE 3000
#define BOTS_ADS_RANGE 1500         // hold ADS beyond this distance (BW pressADS)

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

		slot = self getentitynumber();
		eye = self geteye();
		aimpos = target gettagorigin( "j_head" );
		dist = distance( self getorigin(), target getorigin() );

		// BW bot_lookat: turn in steps over aim_time so it looks like aiming, not a snap
		want = vectortoangles( aimpos - eye );
		cur = self getplayerangles();
		steps = int( BOTS_AIM_TIME * 20 );

		if ( steps < 1 )
		{
			steps = 1;
		}

		dyaw = want[ 1 ] - cur[ 1 ];

		while ( dyaw > 180 )
		{
			dyaw -= 360;
		}

		while ( dyaw < -180 )
		{
			dyaw += 360;
		}

		dpitch = want[ 0 ] - cur[ 0 ];
		newyaw = cur[ 1 ] + dyaw / steps;
		newpitch = cur[ 0 ] + dpitch / steps;
		self setplayerangles( ( newpitch, newyaw, 0 ) );

		// stand still while aiming (BW stops to shoot); keep facing the target
		setarchive( "botmovement", slot, 0, 0 );

		// fire when the view is on the enemy: dot(forward, toEnemy) >= fire_dot
		fwd = anglestoforward( self getplayerangles() );
		to = vectornormalize( aimpos - eye );
		dot = vectordot( fwd, to );

		if ( dot >= BOTS_FIRE_DOT && dist < BOTS_FIRE_RANGE )
		{
			setarchive( "botaction", slot, "+attack" );
			self.bot_firing = true;

			if ( dist > BOTS_ADS_RANGE )
			{
				setarchive( "botaction", slot, "+ads" );   // BW pressADS: "+ads"
			}
		}
		else if ( isdefined( self.bot_firing ) )
		{
			setarchive( "botaction", slot, "-attack" );
			setarchive( "botaction", slot, "-ads" );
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
//  Every BOTS_TARGET_INTERVAL: scan level.players for the best visible enemy.
//    * same team / not "playing" / dead        -> never a target
//    * FOV cone: getConeDotForward(enemy, me, myForward) >= BOTS_FOV (BW: skill.fov)
//    * visible: bullettracepassed eye -> enemy (BW also uses a smoke trace + bone checks)
//    * reaction: an enemy must be seen for BOTS_REACT_MS before it counts (BW: init_react_time)
//    * memory: a lost target is kept for BOTS_REMEMBER_MS (BW: remember_time)
//    * pick: the enemy seen most recently (BW: smallest time since its last trace)
//  self.bot_target = { entity, origin, last_seen, first_seen }  or undefined.
// ================================================================================================

#define BOTS_TARGET_INTERVAL 0.25
#define BOTS_FOV 0.5               // ~60 deg half-angle; BW skill.fov
#define BOTS_REACT_MS 350          // BW skill.init_react_time
#define BOTS_REMEMBER_MS 2000      // BW skill.remember_time

bots_target()
{
	self endon( "disconnect" );
	self endon( "death" );

	self.bot_target = undefined;

	for ( ;; )
	{
		wait BOTS_TARGET_INTERVAL;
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
		else if ( now - self.bot_target.last_seen > BOTS_REMEMBER_MS )
		{
			self.bot_target = undefined;
		}
	}

	best = undefined;
	besttime = 2147483647;

	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player == self )
		{
			continue;
		}

		if ( ( level.teambased && self.team == player.team ) || player.sessionstate != "playing" || !isreallyalive( player ) )
		{
			continue;
		}

		// FOV (unless already our target: BW lets the current target bypass the cone)
		keep = ( isdefined( self.bot_target ) && isdefined( self.bot_target.entity ) && self.bot_target.entity == player );

		// BW getConeDotForward: vectordot( vectornormalize( to - from ), forward )
		if ( !keep && vectordot( vectornormalize( player.origin - self.origin ), myforward ) < BOTS_FOV )
		{
			continue;
		}

		visible = bullettracepassed( myeye, player gettagorigin( "j_head" ), false, player );

		if ( !visible )
		{
			continue;
		}

		// reaction time: a NEW enemy has to be seen this frame and still be fresh
		if ( !keep && !isdefined( self.bot_seen[ player getentitynumber() ] ) )
		{
			continue;
		}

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

	if ( isdefined( best ) )
	{
		// BW: a newly seen enemy gets a createTargetObj + a "new_enemy" notify
		newenemy = ( !isdefined( self.bot_target ) || !isdefined( self.bot_target.entity ) || self.bot_target.entity != best );

		self.bot_target = spawnstruct();
		self.bot_target.entity = best;
		self.bot_target.origin = best.origin;
		self.bot_target.last_seen = now;
		self.bot_seen[ best getentitynumber() ] = now;

		if ( newenemy )
		{
			setarchive( "printconsole", "BOTS: target " + self.name + " -> " + best.name + " dist=" + int( distance( self.origin, best.origin ) ) );
			self notify( "new_enemy" );
		}
	}
}

// every visible enemy gets stamped here; bots_target_loop only targets a player that has a stamp
// older than BOTS_REACT_MS (BW: init_react_time) - the bot does not snap onto a fresh sighting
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

			if ( player == self || ( level.teambased && player.team == self.team ) || player.sessionstate != "playing" || !isreallyalive( player ) )
			{
				continue;
			}

			if ( bullettracepassed( myeye, player gettagorigin( "j_head" ), false, player ) )
			{
				self.bot_seen[ player getentitynumber() ] = gettime();
			}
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
