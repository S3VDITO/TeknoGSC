// bots_wp.gsc - waypoint graph validation + the one report line, for the LOCAL dispatcher bots_wp_load() in
// bots.gsc. Split out of tools/import_waypoints.py's bots_waypoints.gsc on purpose: that file #includes the
// 36 wps files, and a script with those includes makes the loader build all 36 at map start
// (8338 spawnstructs -> "exceeded maximum number of child1 script variables", smoke p6-*).
// Regenerate the data with tools/import_waypoints.py; if its validator changes, re-extract it from there.
#include maps\mp\_utility;

bots_wp_validate()
{
	if ( !isdefined( level.waypoints ) || !isdefined( level.waypoints.size ) )
	{
		level.waypoints = [];
		level thread bots_wp_report( 0, 0, 0, 1 );
		return 0;
	}

	count = level.waypoints.size;
	alive = [];       // alive[i] = 1: waypoint i survives step 1 (sparse by design, read with isdefined)
	linked = [];      // linked[i] = 1: some survivor lists i as a child
	dropped = 0;      // waypoints removed (steps 1 and 4)
	cut = 0;          // child links removed (step 3)

	// 1 + 2: structure
	for ( i = 0; i < count; i++ )
	{
		if ( !isdefined( level.waypoints[i] ) )
		{
			dropped++;
			continue;
		}

		wp = level.waypoints[i];

		if ( !bots_wp_isorigin( wp ) )
		{
			dropped++;
			continue;
		}

		if ( !isdefined( wp.children ) || !isdefined( wp.children.size ) )
		{
			wp.children = [];
		}

		alive[i] = 1;
	}

	// 3: links
	for ( i = 0; i < count; i++ )
	{
		if ( !isdefined( alive[i] ) )
		{
			continue;
		}

		wp = level.waypoints[i];

		if ( !wp.children.size )
		{
			continue;
		}

		clean = [];

		for ( j = 0; j < wp.children.size; j++ )
		{
			child = wp.children[j];

			if ( !isdefined( child ) || child < 0 || child >= count || !isdefined( alive[child] ) )
			{
				cut++;
				continue;
			}

			clean[clean.size] = child;
			linked[child] = 1;
		}

		wp.children = clean;
	}

	// 4: orphans - childless AND unlinked. Childless nodes that others link to (camp spots) stay.
	for ( i = 0; i < count; i++ )
	{
		if ( !isdefined( alive[i] ) || level.waypoints[i].children.size || isdefined( linked[i] ) )
		{
			continue;
		}

		alive[i] = undefined;
		dropped++;
	}

	if ( !dropped )
	{
		// nothing removed (links cut in place need no renumbering) - the normal case
		level thread bots_wp_report( count, dropped, cut, 1 );
		return count;
	}

	// 5: renumber into a dense array
	remap = [];
	kept = [];

	for ( i = 0; i < count; i++ )
	{
		if ( !isdefined( alive[i] ) )
		{
			continue;
		}

		remap[i] = kept.size;
		kept[kept.size] = level.waypoints[i];
	}

	for ( i = 0; i < kept.size; i++ )
	{
		wp = kept[i];

		for ( j = 0; j < wp.children.size; j++ )
		{
			wp.children[j] = remap[wp.children[j]];
		}
	}

	level.waypoints = kept;
	level thread bots_wp_report( kept.size, dropped, cut, 1 );

	return kept.size;
}

// origin must have three components. GSC cannot ask for a type, so only the three slots are checked.
bots_wp_isorigin( wp )
{
	if ( !isdefined( wp.origin ) )
	{
		return 0;
	}

	return ( isdefined( wp.origin[0] ) && isdefined( wp.origin[1] ) && isdefined( wp.origin[2] ) );
}

// ONE console line per map load. The printconsole dispatcher is installed a frame after bots_init
// runs (see bots_init), so it has to come from a thread - the idiom of bots_objective_init.
bots_wp_report( nodes, dropped, cut, known )
{
	wait 1;

	msg = "waypoints " + getdvar( "mapname" ) + " ";

	if ( !known )
	{
		msg = msg + "none: no waypoint file for this map";
	}
	else
	{
		msg = msg + nodes + " nodes";

		if ( dropped || cut )
		{
			msg = msg + " (dropped " + dropped + ", cut " + cut + " links)";
		}
	}

	setarchive( "printconsole", "BOTS: " + msg );
}
