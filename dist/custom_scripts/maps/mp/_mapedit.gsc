// _mapedit.gsc - GSC port of the classic MW3/TeknoMW3 "MapEdit" (InfinityScript C# class
// MapEditz.cs, S3VDITO / iconnorm2 lineage; upstream repo: S3VDITO/iw5-scripts - our local
// stock scripts ARE that fork). Spawned crate solid bodies use the stock airdrop trick:
// getentarray("care_package") -> .target -> getent(...) -> clonebrushmodeltoscriptmodel(),
// exactly like maps/mp/killstreaks/_airdrop.gsc does it.
//
// TeknoGSC rules kept:
//  - ONLY engine builtins + functions of this file. Zero stock-script far calls (VM ghost class).
//  - HUD text (createFontString - stock _hud_util) replaced by iprintlnbold hints on +activate.
//  - objective_add (stock) skipped: elevator pads get flag models instead of compass icons.
//  - Bots USE the structures: builders queue synthetic waypoints (deck/ramp nodes) that are
//    appended into level.waypoints (bots_nav graph) once the bot mod loads them, plus the
//    teleport enter pads sit exactly on real bot waypoints - bots crossing the node teleport.
//
// Per-map builds: mp_dome (fort: wall + deck + ramp + roof teleport), mp_hardhat (wall + deck
// + ramp + street->upper-deck teleport). Coordinates derived from the wps_<map>.gsc waypoint
// origins (real on-map player origins from ineedbots/iw5_bot_warfare).
//
// Disable everything with: setdvar mapedit_disable 1

// ---------------------------------------------------------------- init

me_init()
{
	if ( getdvarint( "mapedit_disable" ) > 0 )
		return;

	precachemodel( "com_plasticcase_friendly" );
	precachemodel( "com_plasticcase_enemy" );
	precachemodel( "prop_flag_delta" );
	precachemodel( "prop_flag_speznas" );
	precachemodel( "prop_flag_neutral" );
	precachemodel( "weapon_scavenger_grenadebag" );
	precachemodel( "weapon_oma_pack" );
	precacheshader( "compass_waypoint_bomb" );
	precacheshader( "waypoint_targetneutral" );
	precacheshader( "compass_waypoint_target" );
	// objective ids count DOWN from 31 so they never clash with the gametype's own objectives
	level.me_objid = 31;

	level.me_collision = me_find_collision();
	level.me_usables = [];
	level.me_fx = [];
	me_destruct_init();   // stock destructible tables/precache - BEFORE any builds

	if ( isdefined( level.me_collision ) )
		setarchive( "printconsole", "MAPEDIT: airdrop collision resolved, building structures"  );
	else
		setarchive( "printconsole", "MAPEDIT: NO airdrop collision on this map, crates will be non-solid"  );

	switch ( getdvar( "mapname" ) )
	{
		case "mp_dome":
			me_build_dome();
			break;
		case "mp_hardhat":
			me_build_hardhat();
			break;
		default:
			break;
	}

	// DHAdmin-generated content (barrels/vehicles/collision/models/fx); the generated
	// dispatcher itself is a no-op on maps it has no content for
	maps\mp\_mapedit_maps::me_build_map();

	// doors: wire +activate on every player that joins/walks in (bots included)
	thread me_usable_watcher();

	// bots: materialize queued waypoint nodes once the bot mod has loaded its graph
	thread me_attach_bot_links();

	// deterministic destructible verification (smoke runs): set mapedit_selftest 1
	if ( getdvarint( "mapedit_selftest" ) > 0 )
		thread me_selftest();
}

me_find_collision()
{
	var_1 = getentarray( "care_package", "targetname" );

	if ( !isdefined( var_1 ) || var_1.size < 1 )
		var_1 = getentarray( "airdrop_crate", "targetname" );

	if ( !isdefined( var_1 ) || var_1.size < 1 )
		return undefined;

	return getent( var_1[ 0 ].target, "targetname" );
}

// ---------------------------------------------------------------- crate prims (1:1 with MapEditz.cs)

me_spawn_crate( origin, angles )
{
	var_3 = spawn( "script_model", origin );
	var_3 setmodel( "com_plasticcase_friendly" );
	var_3.angles = angles;

	if ( isdefined( level.me_collision ) )
		var_3 clonebrushmodeltoscriptmodel( level.me_collision );

	return var_3;
}

me_round( var_1 )
{
	return floor( var_1 + 0.5 );
}

me_create_ramp( top, bottom ) // note: (top, bottom) like the original
{
	var_3 = distance( top, bottom );
	blocks = max( 1, ceil( var_3 / 30 ) );
	a = ( ( top[ 0 ] - bottom[ 0 ] ) / blocks, ( top[ 1 ] - bottom[ 1 ] ) / blocks, ( top[ 2 ] - bottom[ 2 ] ) / blocks );
	temp = vectortoangles( top - bottom );
	ba = ( temp[ 2 ], temp[ 1 ] + 90, temp[ 0 ] );

	for ( b = 0; b <= blocks; b++ )
		me_spawn_crate( ( bottom[ 0 ] + a[ 0 ] * b, bottom[ 1 ] + a[ 1 ] * b, bottom[ 2 ] + a[ 2 ] * b ), ba );
}

me_create_wall( start, end )
{
	d = distance( ( start[ 0 ], start[ 1 ], 0 ), ( end[ 0 ], end[ 1 ], 0 ) );
	hgt = abs( start[ 2 ] - end[ 2 ] );
	blocks = max( 1, me_round( d / 55 ) );
	rows = max( 1, me_round( hgt / 30 ) );
	c = end - start;
	a = ( c[ 0 ] / blocks, c[ 1 ] / blocks, c[ 2 ] / rows );
	txa = a[ 0 ] / 4;
	tya = a[ 1 ] / 4;
	temp = vectortoangles( c );
	angle = ( 0, temp[ 1 ], 90 );
	center = spawn( "script_origin", ( ( start[ 0 ] + end[ 0 ] ) / 2, ( start[ 1 ] + end[ 1 ] ) / 2, ( start[ 2 ] + end[ 2 ] ) / 2 ) );

	for ( h = 0; h < rows; h++ )
	{
		me_link_crate( me_spawn_crate( ( start[ 0 ] + txa, start[ 1 ] + tya, start[ 2 ] + 10 + a[ 2 ] * h ), angle ), center );

		for ( i = 0; i < blocks; i++ )
			me_link_crate( me_spawn_crate( ( start[ 0 ] + a[ 0 ] * i, start[ 1 ] + a[ 1 ] * i, start[ 2 ] + 10 + a[ 2 ] * h ), angle ), center );

		me_link_crate( me_spawn_crate( ( end[ 0 ] - txa, end[ 1 ] - tya, start[ 2 ] + 10 + a[ 2 ] * h ), angle ), center );
	}
}

me_create_floor( corner1, corner2 )
{
	width = abs( corner1[ 0 ] - corner2[ 0 ] );
	length = abs( corner1[ 1 ] - corner2[ 1 ] );
	bwide = max( 1, me_round( width / 50 ) );
	blength = max( 1, me_round( length / 30 ) );
	c = corner2 - corner1;
	a = ( c[ 0 ] / bwide, c[ 1 ] / blength, 0 );
	center = spawn( "script_origin", ( ( corner1[ 0 ] + corner2[ 0 ] ) / 2, ( corner1[ 1 ] + corner2[ 1 ] ) / 2, corner1[ 2 ] ) );

	for ( i = 0; i < bwide; i++ )
	{
		for ( j = 0; j < blength; j++ )
			me_link_crate( me_spawn_crate( ( corner1[ 0 ] + a[ 0 ] * i, corner1[ 1 ] + a[ 1 ] * j, corner1[ 2 ] ), ( 0, 0, 0 ) ), center );
	}
}

me_link_crate( crate, center )
{
	crate enablelinkto();
	crate linkto( center );
}

// ---------------------------------------------------------------- doors (ported, 1:1 logic)

me_create_door( open, close, angle, size, height, hp, range )
{
	offset = ( ( size / 2 ) - 0.5 ) * -1;
	center = spawn( "script_model", open );

	for ( j = 0; j < size; j++ )
	{
		var_9 = me_spawn_crate( ( open[ 0 ], open[ 1 ] + 30 * offset, open[ 2 ] ), ( 0, 0, 0 ) );
		var_9 setmodel( "com_plasticcase_enemy" );
		me_link_crate( var_9, center );

		for ( h = 1; h < height; h++ )
		{
			var_9 = me_spawn_crate( ( open[ 0 ], open[ 1 ] + 30 * offset, open[ 2 ] - 70 * h ), ( 0, 0, 0 ) );
			var_9 setmodel( "com_plasticcase_enemy" );
			me_link_crate( var_9, center );
		}

		offset += 1;
	}

	center.angles = angle;
	center.me_state = "open";
	center.me_hp = hp;
	center.me_maxhp = hp;
	center.me_open = open;
	center.me_close = close;
	level.me_usables[ level.me_usables.size ] = center;
	center.me_range = range;
}

me_usable_watcher()
{
	while ( 1 )
	{
		players = getentarray( "player", "classname" );

		if ( isdefined( players ) )
		{
			for ( i = 0; i < players.size; i++ )
			{
				p = players[ i ];

				if ( isdefined( p.me_usable_wired ) )
					continue;

				p.me_usable_wired = 1;
				p notifyonplayercommand( "mapedit_use", "+activate" );
				p thread me_usable_listener();
			}
		}

		wait 1;
	}
}

me_usable_listener()
{
	while ( 1 )
	{
		self waittill( "mapedit_use" );

		if ( !isalive( self ) || !isdefined( level.me_usables ) )
			continue;

		for ( i = 0; i < level.me_usables.size; i++ )
		{
			door = level.me_usables[ i ];

			if ( distance( self.origin, door.origin ) < door.me_range )
				me_used_door( door, self );
		}
	}
}

me_used_door( door, player )
{
	if ( !isalive( player ) )
		return;

	if ( door.me_hp <= 0 )
	{
		if ( door.me_state != "broken" )
		{
			door moveto( door.me_open, 200 );
			door.me_state = "broken";
		}
		else if ( player.sessionteam != "axis" )
		{
			door.me_hp = door.me_maxhp;
			door moveto( door.me_close, 200 );
			player iprintlnbold( "Door repaired!" );
			wait 0.3;
			door.me_state = "close";
		}

		return;
	}

	if ( player.sessionteam == "axis" )
	{
		if ( door.me_state == "close" && !isdefined( player.me_atkcd ) )
		{
			player.me_atkcd = 1;
			player thread me_clear_atkcd();
			hit = 90;

			if ( player getstance() == "prone" )
				hit = 20;
			else if ( player getstance() == "crouch" )
				hit = 45;

			if ( randomint( 100 ) < hit )
			{
				door.me_hp -= 1;
				player iprintlnbold( "HIT: " + door.me_hp + "/" + door.me_maxhp );
			}
			else
				player iprintlnbold( "^1MISS" );
		}

		return;
	}

	if ( door.me_state == "open" )
	{
		door moveto( door.me_close, 200 );
		wait 0.3;
		door.me_state = "close";
	}
	else
	{
		door moveto( door.me_open, 200 );
		wait 0.3;
		door.me_state = "open";
	}
}

me_clear_atkcd()
{
	wait 1;
	self.me_atkcd = undefined;
}

// ---------------------------------------------------------------- elevators (teleport pads)

me_create_elevator( enter, exit )
{
	flag = spawn( "script_model", enter );
	flag setmodel( "prop_flag_delta" );
	flag2 = spawn( "script_model", exit );
	flag2 setmodel( "prop_flag_speznas" );
	me_add_objective( enter, "compass_waypoint_bomb" );
	me_add_objective( exit, "waypoint_targetneutral" );
	thread me_elevator_think( enter, exit );
}

me_elevator_think( enter, exit )
{
	while ( 1 )
	{
		wait 0.1;
		players = getentarray( "player", "classname" );

		if ( !isdefined( players ) )
			continue;

		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];

			if ( !isalive( p ) )
				continue;

			if ( distance( p.origin, enter ) <= 50 && distance( p.origin, exit ) > 50 )
				p setorigin( exit );
		}
	}
}

// ---------------------------------------------------------------- bot waypoint links

me_queue_bot_node( origin, anchor_indices )
{
	if ( !isdefined( level.me_bot_nodes ) )
		level.me_bot_nodes = [];

	var_3 = spawnstruct();
	var_3.origin = origin;
	var_3.anchors = anchor_indices; // >= 0: real wp index; < 0: previously queued node ( -1 = the one right before )
	var_3.idx = -1;
	level.me_bot_nodes[ level.me_bot_nodes.size ] = var_3;
}

me_attach_bot_links()
{
	// the bot mod loads its graph a bit later than the gametype init; wait up to 60 s
	for ( t = 0; t < 120; t++ )
	{
		if ( isdefined( level.waypoints ) && level.waypoints.size > 0 )
			break;

		wait 0.5;
	}

	if ( !isdefined( level.waypoints ) || !isdefined( level.me_bot_nodes ) )
		return;

	for ( n = 0; n < level.me_bot_nodes.size; n++ )
		level.me_bot_nodes[ n ].idx = me_add_bot_waypoint( level.me_bot_nodes[ n ].origin );

	for ( n = 0; n < level.me_bot_nodes.size; n++ )
	{
		for ( a = 0; a < level.me_bot_nodes[ n ].anchors.size; a++ )
		{
			anchor = level.me_bot_nodes[ n ].anchors[ a ];

			if ( anchor >= 0 )
				me_link_to_real( level.me_bot_nodes[ n ].idx, anchor );
			else
				me_link_both( level.me_bot_nodes[ n ].idx, level.me_bot_nodes[ level.me_bot_nodes.size + anchor ].idx );
		}
	}

	setarchive( "printconsole", "MAPEDIT: bot waypoint links attached (" + level.me_bot_nodes.size + " nodes, graph " + level.waypoints.size + " wps)"  );
}

me_add_bot_waypoint( origin )
{
	idx = level.waypoints.size;
	wp = spawnstruct();
	wp.origin = origin;
	wp.type = "stand";
	wp.children = [];
	level.waypoints[ idx ] = wp;
	return idx;
}

me_link_both( a, b )
{
	level.waypoints[ a ].children[ level.waypoints[ a ].children.size ] = b;
	level.waypoints[ b ].children[ level.waypoints[ b ].children.size ] = a;
}

me_link_to_real( node_idx, real_idx )
{
	if ( !isdefined( level.waypoints[ real_idx ].children ) )
		level.waypoints[ real_idx ].children = [];

	level.waypoints[ real_idx ].children[ level.waypoints[ real_idx ].children.size ] = node_idx;
	level.waypoints[ node_idx ].children[ level.waypoints[ node_idx ].children.size ] = real_idx;
}

// ---------------------------------------------------------------- stock destructibles (ported 1:1)
// Port of maps/mp/_explosive_barrels.gsc (DECOMPILED from the map FFs with
// tools/ff_scripts.py + gsc-tool -m decomp; identical script ships in mp_dome.ff AND
// mp_hardhat.ff). Barrels only: per-map FFs carry no vehicle models, and stock MP cars
// are bullet-damage-only script_models - barrels are the stock prop that matters here.
// TeknoGSC rule kept: engine builtins + local functions only (no stock far calls).
//
// Stock behavior ported verbatim: health 150, burn phase (ignite fx + fire loop fx,
// +10..15 dmg/s, skipped on MOD_GRENADE/MOD_GRENADE_SPLASH hits), then explode:
// notify exploding/death, sound explo_metal_rand, fx props/barrelExp, radiusdamage
// (origin+30z, 250, 250, 1, owner, MOD_EXPLOSIVE, "barrel_mp"), physicsexplosionsphere,
// rumble + earthquake 0.4/0.5s/512, model -> com_barrel_piece/piece2 (random),
// setcandamage(0), tilt drop, chain reactions staggered via me_barrelexplodingthisframe.
// MOD_MELEE/MOD_IMPACT are IGNORED (stock behavior). Solidity: stock maps clip barrels
// with targeted script_brushmodel brushes - we clone the stock barrel clip when present
// (dome/hardhat both stock-clipped), else the airdrop crate box; clip deleted on boom,
// exactly like the stock breakable_clip() flow.

me_destruct_init()
{
	if ( !isdefined( level.me_barrelhealth ) )
		level.me_barrelhealth = 150;
	if ( !isdefined( level.me_barrelexpsound ) )
		level.me_barrelexpsound = "explo_metal_rand";
	if ( !isdefined( level.me_barrelexplodingthisframe ) )
		level.me_barrelexplodingthisframe = 0;

	precacheitem( "barrel_mp" );
	precachemodel( "com_barrel_piece" );
	precachemodel( "com_barrel_piece2" );
	me_fx_cache( "props/barrelExp" );
	me_fx_cache( "props/barrel_ignite" );
	me_fx_cache( "props/barrel_fire_top" );

	level.me_barrel_clip = me_find_stock_clip( "explodable_barrel" );
	level.me_barrels = [];
}

me_fx_cache( fxname )
{
	if ( !isdefined( level.me_fx[ fxname ] ) )
		level.me_fx[ fxname ] = loadfx( fxname );

	return level.me_fx[ fxname ];
}

me_find_stock_clip( targetname )
{
	ents = getentarray( targetname, "targetname" );

	if ( !isdefined( ents ) || ents.size < 1 )
		return undefined;

	if ( !isdefined( ents[ 0 ].target ) )
		return undefined;

	clip = getent( ents[ 0 ].target, "targetname" );

	if ( !isdefined( clip ) || clip.classname != "script_brushmodel" )
		return undefined;

	return clip;
}

me_spawn_barrel( origin, angles )
{
	ent = me_spawn_model( "com_barrel_benzin", origin, angles );
	ent.targetname = "me_explodable_barrel";
	ent.damagetaken = 0;
	ent.me_clip = me_clone_clip( ent );
	level.me_barrels[ level.me_barrels.size ] = ent;
	ent thread me_barrel_think();
	return ent;
}

me_clone_clip( ent )
{
	src = undefined;

	if ( isdefined( level.me_barrel_clip ) )
		src = level.me_barrel_clip;
	else if ( isdefined( level.me_collision ) )
		src = level.me_collision;

	if ( !isdefined( src ) )
		return undefined;

	c = spawn( "script_model", ent.origin );
	c.angles = ( 0, ent.angles[ 1 ], 0 );
	c clonebrushmodeltoscriptmodel( src );
	c setcontents( 1 );
	c enablelinkto();
	c linkto( ent );
	return c;
}

me_barrel_think()
{
	self endon( "exploding" );
	self setcandamage( 1 );

	for (;;)
	{
		self waittill( "damage", amount, attacker, dir, point, mod );

		if ( mod == "MOD_MELEE" || mod == "MOD_IMPACT" )
			continue;

		self.damagetype = mod;

		if ( isdefined( attacker ) && isplayer( attacker ) )
			self.damageowner = attacker;
		else if ( isdefined( attacker ) && isdefined( attacker.gunner ) && isplayer( attacker.gunner ) )
			self.damageowner = attacker.gunner;

		if ( level.me_barrelexplodingthisframe )
			wait( randomfloat( 1 ) );

		if ( !isdefined( self ) )
			return;

		self.damagetaken = self.damagetaken + amount;

		if ( self.damagetaken == amount )
			self thread me_barrel_burn();
	}
}

me_barrel_burn()
{
	if ( self.damagetype != "MOD_GRENADE_SPLASH" && self.damagetype != "MOD_GRENADE" )
	{
		up = anglestoup( self.angles );
		up2 = anglestoup( ( 0, 90, 0 ) );
		dot = vectordot( up, up2 );
		p0 = ( 0, 0, 0 );
		p1 = up * 44;

		if ( dot < 0.5 )
		{
			p0 = up * 22 - ( 0, 0, 30 );
			p1 = up * 22 + ( 0, 0, 14 );
		}

		fx0 = me_fx_cache( "props/barrel_ignite" );
		fx1 = me_fx_cache( "props/barrel_fire_top" );
		tick = 0;
		started = 0;

		while ( self.damagetaken < level.me_barrelhealth )
		{
			if ( !started )
			{
				playfx( fx0, self.origin + p0 );
				started = 1;
			}

			if ( tick > 20 )
				tick = 0;

			playfx( fx1, self.origin + p1 );

			if ( tick == 0 )
				self.damagetaken = self.damagetaken + ( 10 + randomfloat( 10 ) );

			tick++;
			wait 0.05;

			if ( !isdefined( self ) )
				return;
		}
	}

	self thread me_barrel_explode();
}

me_barrel_explode()
{
	if ( isdefined( self.exploded ) )
		return;

	self.exploded = 1;
	self notify( "exploding" );
	self notify( "death" );

	up = anglestoup( self.angles );
	up2 = anglestoup( ( 0, 90, 0 ) );
	dot = vectordot( up, up2 );
	off = ( 0, 0, 0 );

	if ( dot < 0.5 )
	{
		tr = physicstrace( self.origin + up * 22, self.origin + up * 22 + ( 0, 0, -64 ) );
		off = tr - self.origin;
	}

	off = off + ( 0, 0, 4 );
	self playsound( level.me_barrelexpsound );
	playfx( me_fx_cache( "props/barrelExp" ), self.origin + off );
	level.me_barrelexplodingthisframe = 1;

	if ( isdefined( self.me_clip ) )
		self.me_clip delete();

	if ( !isdefined( self.damageowner ) )
		self radiusdamage( self.origin + ( 0, 0, 30 ), 250, 250, 1, undefined, "MOD_EXPLOSIVE", "barrel_mp" );
	else
		self radiusdamage( self.origin + ( 0, 0, 30 ), 250, 250, 1, self.damageowner, "MOD_EXPLOSIVE", "barrel_mp" );

	physicsexplosionsphere( self.origin + ( 0, 0, 30 ), 250, 125, 2 );
	playrumbleonposition( "grenade_rumble", self.origin );
	earthquake( 0.4, 0.5, self.origin, 512 );

	if ( randomint( 2 ) == 0 )
		self setmodel( "com_barrel_piece" );
	else
		self setmodel( "com_barrel_piece2" );

	self setcandamage( 0 );

	if ( dot < 0.5 )
	{
		tr2 = physicstrace( self.origin + up * 22, self.origin + up * 22 + ( 0, 0, -64 ) );
		self.origin = tr2;
		self.angles = self.angles + ( 0, 0, 90 );
	}

	setarchive( "printconsole", "MAPEDIT: barrel exploded" );
	wait 0.05;
	level.me_barrelexplodingthisframe = 0;
}

me_selftest()
{
	wait 20;

	if ( isdefined( level.me_barrels ) && level.me_barrels.size > 0 && level.players.size > 0 )
	{
		setarchive( "printconsole", "MAPEDIT: selftest -> barrel grenade damage 200" );
		level.me_barrels[ 0 ] notify( "damage", 200, level.players[ 0 ], ( 0, 0, 0 ), ( 0, 0, 0 ), "MOD_GRENADE", "", "" );
	}
}

// ---------------------------------------------------------------- DHAdmin-style prims

me_spawn_model( model, origin, angles )
{
	var_4 = spawn( "script_model", origin );
	var_4 setmodel( model );
	var_4.angles = angles;
	return var_4;
}

me_spawn_collision( origin, angles, visible )
{
	var_4 = spawn( "script_model", origin );

	if ( visible )
		var_4 setmodel( "com_plasticcase_friendly" );

	var_4.angles = angles;

	if ( isdefined( level.me_collision ) )
	{
		var_4 clonebrushmodeltoscriptmodel( level.me_collision );
		var_4 setcontents( 1 );
	}

	return var_4;
}

me_spawn_fx( fxname, origin, angles )
{
	if ( !isdefined( level.me_fx[ fxname ] ) )
		level.me_fx[ fxname ] = loadfx( fxname );

	playfx( level.me_fx[ fxname ], origin );
}

me_add_objective( origin, icon )
{
	objid = level.me_objid;
	level.me_objid -= 1;
	objective_add( objid, "active", origin );
	objective_icon( objid, icon );
	objective_position( objid, origin );
	return objid;
}

// original MapEditz.cs CreateHiddenTP: grenade bag / oma pack props + teleport loop.
// We add compass markers too (the stock mod kept these hidden; ours are marked, as requested).
me_create_hidden_tp( enter, exit )
{
	flag = spawn( "script_model", enter );
	flag setmodel( "weapon_scavenger_grenadebag" );
	flag2 = spawn( "script_model", exit );
	flag2 setmodel( "weapon_oma_pack" );
	me_add_objective( enter, "compass_waypoint_bomb" );
	me_add_objective( exit, "waypoint_targetneutral" );
	thread me_elevator_think( enter, exit );
}

// ---------------------------------------------------------------- map builds

// mp_dome: elevated NE street (waypoint z -254.875 => ground/feet -290.875).
me_build_dome()
{
	// cover wall parallel to the bot street (no waypoint edge is crossed)
	me_create_wall( ( 380, 2155, -310.875 ), ( 380, 2320, -250.875 ) );

	// fort deck 200x150, top is +30 above the street (jump-on for players)
	me_create_floor( ( 720, 2250, -276 ), ( 920, 2400, -276 ) );

	// stair ramp onto the deck from the west (top first, like the original)
	me_create_ramp( ( 715, 2325, -245.875 ), ( 640, 2325, -275.875 ) );

	// teleport: elevated street node -> map high point (both are real bot waypoints)
	me_create_elevator( ( 690.655, 2171.94, -254.875 ), ( 468.042, 105.494, -179.875 ) );

	// hidden teleport: NW courtyard (mid wp0-wp1, right on the bot line) -> fort deck
	me_create_hidden_tp( ( 0, 2097, -254.875 ), ( 820, 2325, -224.875 ) );

	// stock destructibles: barrel pair as cover bait (cars are not in scope)
	me_spawn_barrel( ( 300, 2050, -271 ), ( 0, 15, 0 ) );
	me_spawn_barrel( ( 330, 2050, -271 ), ( 0, 75, 0 ) );

	// bot links: ramp base anchored to the street graph, deck node chained to the ramp
	me_queue_bot_node( ( 640, 2325, -254.875 ), [ 168, 174 ] ); // ramp base <-> (558.6, 2373.8) / (752.5, 2280.9)
	me_queue_bot_node( ( 820, 2325, -224.875 ), [ -1 ] );       // deck <-> ramp base
	setarchive( "printconsole", "MAPEDIT: mp_dome fort built (wall/deck/ramp/teleport)"  );
}

// mp_hardhat: street level (waypoint z 288.125 => ground/feet 252.125).
me_build_hardhat()
{
	// cover wall along the street, clear of the wp89-wp91 edge
	me_create_wall( ( 382, -71, 222.125 ), ( 596, 10, 312.125 ) );

	// deck 180x150 on the street south of the wall, top +30
	me_create_floor( ( 400, -320, 267.125 ), ( 580, -170, 267.125 ) );

	// stair ramp onto the deck NE corner (6 per-crate rise - bots walk it as stairs)
	me_create_ramp( ( 575, -200, 297.125 ), ( 665, -110, 267.125 ) );

	// teleport: street node wp92 -> upper deck wp8 (both real bot waypoints)
	me_create_elevator( ( 632.658, -213.863, 288.125 ), ( 503.557, 1377.1, 368.125 ) );

	// stock destructibles: hardhat FF has NO vehicle models (verified in the zone) -
	// barrels only, grenade bait by the cover wall
	me_spawn_barrel( ( 345, -20, 272 ), ( 0, 40, 0 ) );
	me_spawn_barrel( ( 345, 30, 272 ), ( 0, 110, 0 ) );
	me_spawn_barrel( ( 360, 5, 272 ), ( 0, 0, 0 ) );
	me_spawn_barrel( ( 410, -120, 272 ), ( 0, 55, 0 ) );
	me_spawn_barrel( ( 450, -120, 272 ), ( 0, 20, 0 ) );

	me_queue_bot_node( ( 665, -110, 288.125 ), [ 91 ] );  // ramp base <-> (624.1, -64.5)
	me_queue_bot_node( ( 510, -245, 318.125 ), [ -1 ] );  // deck <-> ramp base
	setarchive( "printconsole", "MAPEDIT: mp_hardhat build (wall/deck/ramp/teleport)"  );
}
