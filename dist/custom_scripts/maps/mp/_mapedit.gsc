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

// ---------------------------------------------------------------- DHAdmin-style prims
// Port of LambAdmin/DHAdmin MapEdit.cs (JelleBouma/DHAdmin, InfinityScript): decorative
// models, invisible/visible cloned-brush collision, engine-destructible barrels and
// vehicles (the engine explodes them by its destructible model defs - we only spawn
// them with the stock targetnames "explodable_barrel" / "destructible_vehicle"), fx.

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

me_spawn_vehicle( model, origin, angles )
{
	var_4 = me_spawn_model( model, origin, angles );
	var_4.targetname = "destructible_vehicle";
	return var_4;
}

me_spawn_barrel( origin, angles )
{
	var_4 = me_spawn_model( "com_barrel_benzin", origin, angles );
	var_4.targetname = "explodable_barrel";

	// DHAdmin: invisible cloned-brush collision above the barrel (the barrel model itself
	// is decorative), deleted when the engine explodes the barrel
	if ( isdefined( level.me_collision ) )
	{
		crate = me_spawn_collision( ( origin[ 0 ], origin[ 1 ], origin[ 2 ] + 30 ), ( 90, 0, 0 ), 0 );
		var_4 thread me_barrel_watch( crate );
	}

	// DHAdmin: engine destructibles ignore melee - redirect melee/impact hits as 40 bullet damage
	var_4 thread me_barrel_melee();
	return var_4;
}

me_barrel_watch( crate )
{
	self endon( "exploding" );
	self waittill( "exploding" );
	crate delete();
}

me_barrel_melee()
{
	while ( 1 )
	{
		self waittill( "damage", amount, attacker, direction_vec, P, type, modelname, partname, tagname, idflags, weapon );

		if ( type == "MOD_MELEE" || type == "MOD_IMPACT" )
		{
			wait 0.1;
			self notify( "damage", 40, attacker, direction_vec, P, "MOD_PISTOL_BULLET", modelname, partname, tagname, idflags, weapon );
		}
	}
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

	me_queue_bot_node( ( 665, -110, 288.125 ), [ 91 ] );  // ramp base <-> (624.1, -64.5)
	me_queue_bot_node( ( 510, -245, 318.125 ), [ -1 ] );  // deck <-> ramp base
	setarchive( "printconsole", "MAPEDIT: mp_hardhat build (wall/deck/ramp/teleport)"  );
}
