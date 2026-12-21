// bot_teams.gsc - keeps the dll-spawned bots split 5 vs 5 across teams.
// Started from _tekno_entry.gsc right after bw_init().
//
// The bots themselves are NOT spawned here: d3d9.dll (BotPump in addtestclient.c) connects
// 10 test clients on its own, one per second, with no GSC involvement. Bot Warfare then
// joins them to a team through the stock menuresponse flow (bots_team = autoassign).
// This script is only the 5-vs-5 watchdog: every 2 s it counts bots per team and, if a
// side leads by more than 1 or a bot is stuck outside both teams, moves ONE bot through
// the same stock menu flow (menuresponse team_marinesopfor -> changeclass) that
// BotsSpawn.cs and Bot Warfare themselves use.

#include maps\mp\_utility;
#include maps\mp\bots\_bot_utility;

bot_teams_init()
{
	setdvar( "bots_manage_fill", 10 );

	level.bot_teams_announced = false;
	thread bot_teams_loop();
}

bot_teams_loop()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		wait 2;

		// FFA gametypes (dm): no teams to balance, autoassign already handled by the engine.
		if ( !isdefined( level.teambased ) || !level.teambased )
		{
			continue;
		}

		allies = bot_teams_count( "allies" );
		axis = bot_teams_count( "axis" );
		stray = bot_teams_stray();   // first bot outside both combat teams

		if ( allies - axis > 1 )
		{
			// allies lead by 2+: move one back
			bot_teams_move( bot_teams_pick( "allies" ), "axis" );
		}
		else if ( axis - allies > 1 )
		{
			// axis lead by 2+: move one back
			bot_teams_move( bot_teams_pick( "axis" ), "allies" );
		}
		else if ( isdefined( stray ) )
		{
			// unplaced bot: to the smaller team
			toTeam = "allies";

			if ( axis < allies )
			{
				toTeam = "axis";
			}

			bot_teams_move( stray, toTeam );
		}
		else if ( allies + axis >= 10 && !level.bot_teams_announced )
		{
			level.bot_teams_announced = true;
			iprintln( "bot_teams: allies=" + allies + " vs axis=" + axis );
		}
	}
}

bot_teams_count( team )
{
	num = 0;

	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player is_bot() && isdefined( player.team ) && player.team == team )
		{
			num++;
		}
	}
}

// first bot that is not on a combat team yet (spectator / undefined)
bot_teams_stray()
{
	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player is_bot() && ( !isdefined( player.team ) || ( player.team != "allies" && player.team != "axis" ) ) )
		{
			return player;
		}
	}

	return undefined;
}

// first bot on the given team (level.players is ordered by connect time)
bot_teams_pick( team )
{
	for ( i = 0; i < level.players.size; i++ )
	{
		player = level.players[ i ];

		if ( player is_bot() && isdefined( player.team ) && player.team == team )
		{
			return player;
		}
	}

	return undefined;
}

bot_teams_move( player, toTeam )
{
	if ( !isdefined( player ) )
	{
		return;
	}

	player thread bot_teams_do_move( toTeam );
}

// Team change through the same stock menu flow the game itself uses
// (game["menu_team"] is set by the stock _teams script; same call BotsSpawn.cs makes).
bot_teams_do_move( toTeam )
{
	self endon( "disconnect" );

	menu = game["menu_team"];

	if ( !isdefined( menu ) )
	{
		menu = "team_marinesopfor";
	}

	self notify( "menuresponse", menu, toTeam );
	wait 1;

	if ( !isdefined( self ) )
	{
		return;
	}

	self notify( "menuresponse", game["menu_changeclass"], self maps\mp\bots\_bot_script::chooserandomclass() );
}
