// bots_nav.gsc - Bot Warfare's navigation, ported verbatim from ineedbots' IW5 Bot Warfare
// (_bot_utility.gsc): binary heap, A* over the waypoint graph, nearest-node lookups, and the
// per-team waypoint usage counter that spreads bots over different paths.
// Only names were changed where they collide with engine tokens (Heap* -> bw_Heap*).

// --- binary heap (port of Bot Warfare's Heap*) -------------------------------------------------
bw_NewHeap( compare )
{
	heap_node = spawnstruct();
	heap_node.data = [];
	heap_node.compare = compare;

	return heap_node;
}

// --- node pool --------------------------------------------------------------------------------
// A* allocates a struct per visited waypoint; bots re-plan every couple of seconds and IW5
// never frees a spawnstruct, so pathfinding alone exhausted the 51200-entry script-variable
// pool within one round ("exceeded maximum number of child0 script variables" during the
// prematch countdown). Pool and recycle the node structs instead.
// the pool uses an explicit count: a GSC array never shrinks on "slot = undefined"
// (size stays at the high-water mark), so a size-based pop/push would grow the array
// by two entries per path search - a leak worse than the one it replaces.
bots_nav_getnode()
{
	if ( !isdefined( level.bots_nav_nodepool ) )
	{
		level.bots_nav_nodepool = [];
	}
	if ( !isdefined( level.bots_nav_nodecount ) )
	{
		level.bots_nav_nodecount = 0;
	}

	if ( level.bots_nav_nodecount > 0 )
	{
		level.bots_nav_nodecount--;
		node = level.bots_nav_nodepool[level.bots_nav_nodecount];
		level.bots_nav_nodepool[level.bots_nav_nodecount] = undefined;   // same index reused on push
		return node;
	}

	return spawnstruct();
}

bots_nav_freenode( node )
{
	if ( !isdefined( level.bots_nav_nodepool ) )
	{
		level.bots_nav_nodepool = [];
	}
	if ( !isdefined( level.bots_nav_nodecount ) )
	{
		level.bots_nav_nodecount = 0;
	}

	node.parent = undefined;
	level.bots_nav_nodepool[level.bots_nav_nodecount] = node;
	level.bots_nav_nodecount++;
}

ReverseHeapAStar( item, item2 )
{
	return item.f < item2.f;
}

HeapTraceFraction( item, item2 )
{
	return item["fraction"] > item2["fraction"];
}

HeapInsert( item )
{
	insert = self.data.size;
	self.data[insert] = item;

	current = insert + 1;

	while ( current > 1 )
	{
		last = current;
		current = int( current / 2 );

		if ( ![[self.compare]]( item, self.data[current - 1] ) )
		{
			break;
		}

		self.data[last - 1] = self.data[current - 1];
		self.data[current - 1] = item;
	}
}

HeapRemove()
{
	remove = self.data.size;

	if ( !remove )
	{
		return remove;
	}

	move = self.data[remove - 1];
	self.data[0] = move;
	self.data[remove - 1] = undefined;
	remove--;

	if ( !remove )
	{
		return remove;
	}

	last = 1;
	next = self _HeapNextChild( 1, remove );

	while ( next != -1 )
	{
		if ( [[self.compare]]( move, self.data[next - 1] ) )
		{
			break;
		}

		self.data[last - 1] = self.data[next - 1];
		self.data[next - 1] = move;

		last = next;
		next = self _HeapNextChild( next, remove );
	}

	return remove;
}

_HeapNextChild( node, hsize )
{
	left = node * 2;
	right = left + 1;

	if ( left > hsize )
	{
		return -1;
	}

	if ( right > hsize )
	{
		return left;
	}

	if ( [[self.compare]]( self.data[left - 1], self.data[right - 1] ) )
	{
		return left;
	}
	else
	{
		return right;
	}
}

// --- nearest node helpers ------------------------------------------------------------------------
getNearestWaypoint( pos )
{
	candidate = undefined;
	dist = 2147483647;

	for ( i = level.waypoints.size - 1; i >= 0; i-- )
	{
		curdis = distancesquared( level.waypoints[i].origin, pos );

		if ( curdis > dist )
		{
			continue;
		}

		dist = curdis;
		candidate = i;
	}

	return candidate;
}

GetNearestWaypointWithSight( pos )
{
	candidate = undefined;
	dist = 2147483647;

	for ( i = level.waypoints.size - 1; i >= 0; i-- )
	{
		curdis = distancesquared( level.waypoints[i].origin, pos );

		if ( curdis > dist )
		{
			continue;
		}

		if ( !bullettracepassed( pos + ( 0, 0, 15 ), level.waypoints[i].origin + ( 0, 0, 15 ), false, undefined ) )
		{
			continue;
		}

		dist = curdis;
		candidate = i;
	}

	return candidate;
}

// --- per-team waypoint usage: makes A* prefer paths other teammates are not already taking ---------
RemoveWaypointUsage( wp, team )
{
	if ( !isdefined( level.waypointusage ) )
	{
		return;
	}

	wpstr = wp + "";

	if ( !isdefined( level.waypointusage[team][wpstr] ) )
	{
		return;
	}

	level.waypointusage[team][wpstr]--;

	if ( level.waypointusage[team][wpstr] <= 0 )
	{
		level.waypointusage[team][wpstr] = undefined;
	}
}

// --- A* over the waypoint graph (verbatim) -----------------------------------------------------
AStarSearch( start, goal, team, greedy_path )
{
	open = bw_NewHeap( ::ReverseHeapAStar ); // heap
	openset = []; // set for quick lookup
	closed = []; // set for quick lookup

	startWp = getNearestWaypoint( start );

	if ( !isdefined( startWp ) )
	{
		return [];
	}

	_startwp = undefined;

	if ( !bullettracepassed( start + ( 0, 0, 15 ), level.waypoints[startWp].origin + ( 0, 0, 15 ), false, undefined ) )
	{
		_startwp = GetNearestWaypointWithSight( start );
	}

	if ( isdefined( _startwp ) )
	{
		startWp = _startwp;
	}

	goalWp = getNearestWaypoint( goal );

	if ( !isdefined( goalWp ) )
	{
		return [];
	}

	_goalwp = undefined;

	if ( !bullettracepassed( goal + ( 0, 0, 15 ), level.waypoints[goalWp].origin + ( 0, 0, 15 ), false, undefined ) )
	{
		_goalwp = GetNearestWaypointWithSight( goal );
	}

	if ( isdefined( _goalwp ) )
	{
		goalWp = _goalwp;
	}

	created = [];   // every struct this search allocated - freed before every return
	node = bots_nav_getnode();
	created[created.size] = node;
	node.g = 0; // path dist so far
	node.h = distancesquared( level.waypoints[startWp].origin, level.waypoints[goalWp].origin ); // herustic, distance to goal for path finding
	node.f = node.h + node.g; // combine path dist and heru, use reverse heap to sort the priority queue by this attru
	node.index = startWp;
	node.parent = undefined; // we are start, so we have no parent

	// push node onto queue
	openset[node.index + ""] = node;
	open HeapInsert( node );

	// while the queue is not empty
	while ( open.data.size )
	{
		// pop bestnode from queue
		bestNode = open.data[0];
		open HeapRemove();
		bestNodeStr = bestNode.index + "";
		openset[bestNodeStr] = undefined;
		wp = level.waypoints[bestNode.index];

		// check if we made it to the goal
		if ( bestNode.index == goalWp )
		{
			path = [];

			while ( isdefined( bestNode ) )
			{
				bestNodeStr = bestNode.index + "";

				if ( isdefined( team ) && isdefined( level.waypointusage ) )
				{
					if ( !isdefined( level.waypointusage[team][bestNodeStr] ) )
					{
						level.waypointusage[team][bestNodeStr] = 0;
					}

					level.waypointusage[team][bestNodeStr]++;
				}

				// construct path
				path[path.size] = bestNode.index;

				bestNode = bestNode.parent;
			}

			for ( ci = 0; ci < created.size; ci++ )
			{
				bots_nav_freenode( created[ci] );
			}

			return path;
		}

		// for each child of bestnode
		for ( i = wp.children.size - 1; i >= 0; i-- )
		{
			child = wp.children[i];
			childStr = child + "";
			childWp = level.waypoints[child];

			penalty = 1;

			if ( !greedy_path && isdefined( team ) && isdefined( level.waypointusage ) )
			{
				temppen = 1;

				if ( isdefined( level.waypointusage[team][childStr] ) )
				{
					temppen = level.waypointusage[team][childStr]; // consider how many bots are taking this path
				}

				if ( temppen > 1 )
				{
					penalty = temppen;
				}
			}

			// have certain types of nodes more expensive
			if ( childWp.type == "climb" || childWp.type == "prone" )
			{
				penalty += 4;
			}

			// calc the total path we have took
			newg = bestNode.g + distancesquared( wp.origin, childWp.origin ) * penalty; // bots on same team's path are more expensive

			// check if this child is in open or close with a g value less than newg
			inopen = isdefined( openset[childStr] );

			if ( inopen && openset[childStr].g <= newg )
			{
				continue;
			}

			inclosed = isdefined( closed[childStr] );

			if ( inclosed && closed[childStr].g <= newg )
			{
				continue;
			}

			node = undefined;

			if ( inopen )
			{
				node = openset[childStr];
			}
			else if ( inclosed )
			{
				node = closed[childStr];
			}
			else
			{
				node = bots_nav_getnode();
			created[created.size] = node;
			}

			node.parent = bestNode;
			node.g = newg;
			node.h = distancesquared( childWp.origin, level.waypoints[goalWp].origin );
			node.f = node.g + node.h;
			node.index = child;

			// check if in closed, remove it
			if ( inclosed )
			{
				closed[childStr] = undefined;
			}

			// check if not in open, add it
			if ( !inopen )
			{
				open HeapInsert( node );
				openset[childStr] = node;
			}
		}

		// done with children, push onto closed
		closed[bestNodeStr] = bestNode;
	}

	for ( ci = 0; ci < created.size; ci++ )
	{
		bots_nav_freenode( created[ci] );
	}

	return [];
}
