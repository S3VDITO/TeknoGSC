// botfill.gsc - keep the server full of bots; humans take the open seat.
//
// 18 slots, 17 bots while nobody else is around: when a real player takes the open
// seat, one bot leaves (the engine's own kick(), through bots_manage()'s surplus
// logic); when the seat frees, the dll pump connects a fresh bot within a second.
//
// How: this watcher only TRANSLATES the human count into the bots_add dvar. The d3d9.dll
// pump connects up to bots_add (one per second) and bots_manage() kicks the surplus
// when the dvar drops - both are proven mechanisms, this script adds zero new engine
// interaction.
//
// base = the bots_add value while no human is connected (read once at start). A manual
// change from the console / RCON while humans are on re-bases automatically, so the
// admin can still tune the bot count at runtime.
//
// Note: a human whose name contains "bot" is counted as a bot (the same substring the
// bot detector uses) - the engine has no other marker.

botfill_init()
{
	level endon( "game_ended" );

	base = getdvarint( "bots_add" );

	if ( base < 1 )
	{
		return;   // bots are off (bots_add 0): the watcher stays out of the way
	}

	last = base;

	for ( ;; )
	{
		wait 1;

		humans = 0;

		for ( i = 0; i < level.players.size; i++ )
		{
			player = level.players[ i ];

			if ( isdefined( player ) && isdefined( player.name ) && !issubstr( player.name, "bot" ) )
			{
				humans++;
			}
		}

		cur = getdvarint( "bots_add" );

		// an outside change (console / RCON) is adopted as the new base,
		// so the admin keeps control while humans are on
		if ( cur != last )
		{
			base = cur + humans;
		}

		want = base - humans;

		if ( want < 0 )
		{
			want = 0;
		}

		if ( want != cur )
		{
			setarchive( "printconsole", "botfill: humans " + humans + " -> bots_add " + want );
			setdvar( "bots_add", want );
			last = want;
		}
		else if ( humans > 0 )
		{
			// heartbeat while a human is on: proves the watcher is alive
			setarchive( "printconsole", "botfill: humans " + humans + ", bots_add " + cur + " (watching)" );
		}
		else
		{
			last = cur;
		}
	}
}
