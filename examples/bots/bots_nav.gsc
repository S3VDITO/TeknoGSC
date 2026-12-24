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
// A* metric: PLAIN euclidean distance. Upstream Bot Warfare accumulates DISTANCE SQUARED for both
// the path cost and the heuristic - the classic "avoid the square root" anti-pattern (Red Blob
// Games: a squared heuristic overestimates and A* degrades into greedy best-first search, so the
// chosen paths get noticeably worse the farther the goal is). With h <= true remaining cost the
// search is admissible and consistent, and the paths come out straighter. One sqrt per edge
// relaxation is noise against a 200-400 node graph.
bots_nav_dist( a, b )
{
	return sqrt( distancesquared( a, b ) );
}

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
	// generation marker: per-waypoint _nav_* fields replace the old openset/closed string
	// arrays (up to ~400 fresh array entries per search x every replan was the biggest leak).
	level.bots_nav_gen = ( isdefined( level.bots_nav_gen ) ? level.bots_nav_gen + 1 : 1 );
	gen = level.bots_nav_gen;
	created = [];
	cc = 0;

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
	created[cc] = node;
	cc++;
	node.g = 0; // path dist so far
	node.h = bots_nav_dist( level.waypoints[startWp].origin, level.waypoints[goalWp].origin ); // heuristic, straight-line distance to goal (euclidean - see bots_nav_dist)
	node.f = node.h + node.g; // combine path dist and heru, use reverse heap to sort the priority queue by this attru
	node.index = startWp;
	node.parent = undefined; // we are start, so we have no parent
	besth = undefined;      // partial-path tracking: the closest-to-goal node ever popped
	bestseen = undefined;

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

		// best-effort tracking: the closest-to-goal node ever popped. If the heap empties
		// without reaching the goal (the prune made some targets unreachable), the PARTIAL
		// path lands here - the bot walks the graph toward it instead of beelining into walls.
		if ( !isdefined( besth ) || bestNode.h < besth )
		{
			besth = bestNode.h;
			bestseen = bestNode;
		}

		// check if we made it to the goal
		if ( bestNode.index == goalWp )
		{
			// per-bot reusable buffer: a fresh array per search leaked a full path every replan
			if ( !isdefined( self.bots_astar_buf ) )
			{
				self.bots_astar_buf = [];
			}
			path = self.bots_astar_buf;
			pc = 0;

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
				path[pc] = bestNode.index;
				pc++;

				bestNode = bestNode.parent;
			}

			for ( ci = 0; ci < cc; ci++ )
			{
				bots_nav_freenode( created[ci] );
			}

			self.bots_astar_count = pc;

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
			newg = bestNode.g + bots_nav_dist( wp.origin, childWp.origin ) * penalty; // bots on same team's path are more expensive

			// check if this child is in open or close with a g value less than newg
			inopen = ( childWp._nav_gen == gen && childWp._nav_open == 1 );

			if ( inopen && childWp._nav_node.g <= newg )
			{
				continue;
			}

			inclosed = ( childWp._nav_gen == gen && childWp._nav_closed == 1 );

			if ( inclosed && childWp._nav_node.g <= newg )
			{
				continue;
			}

			node = undefined;

			if ( inopen )
			{
				node = childWp._nav_node;
			}
			else if ( inclosed )
			{
				node = childWp._nav_node;
			}
			else
			{
				node = bots_nav_getnode();
				created[cc] = node;
				cc++;
			}

			node.parent = bestNode;
			node.g = newg;
			node.h = bots_nav_dist( childWp.origin, level.waypoints[goalWp].origin );
			node.f = node.g + node.h;
			node.index = child;

			// check if in closed, remove it
			if ( inclosed )
			{
				childWp._nav_closed = 0;
			}

			// check if not in open, add it
			if ( !inopen )
			{
				open HeapInsert( node );
				childWp._nav_gen = gen;
				childWp._nav_node = node;
				childWp._nav_open = 1;
			}
		}

		// done with children, push onto closed
		wp._nav_gen = gen;
		wp._nav_node = bestNode;
		wp._nav_open = 0;
		wp._nav_closed = 1;
	}

	for ( ci = 0; ci < cc; ci++ )
	{
		bots_nav_freenode( created[ci] );
	}

	// PARTIAL PATH: the graph cannot reach the goal (unreachable target) - walk to the
	// closest reachable node instead of returning empty (an empty path made bots_dowalk
	// beeline straight at the goal - the classic wall-hump). Usage is counted like a full path.
	if ( isdefined( bestseen ) )
	{
		if ( !isdefined( self.bots_astar_buf ) )
			self.bots_astar_buf = [];

		path = self.bots_astar_buf;
		pc = 0;
		node = bestseen;

		while ( isdefined( node ) )
		{
			if ( isdefined( team ) && isdefined( level.waypointusage ) )
			{
				idxstr = node.index + "";

				if ( !isdefined( level.waypointusage[team][idxstr] ) )
					level.waypointusage[team][idxstr] = 0;

				level.waypointusage[team][idxstr]++;
			}

			path[pc] = node.index;
			pc++;
			node = node.parent;
		}

		self.bots_astar_count = pc;
		return path;
	}

	return [];
}
