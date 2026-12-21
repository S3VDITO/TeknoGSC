// _tekno_entry.gsc - the TeknoGSC entry point. The gametype script (maps/mp/gametypes/dm and the
// others in maps/mp/gametypes/) is the stock script plus ONE line that calls start() here.
// Everything else lives in ordinary scripts with no size limit.
// START YOUR SCRIPTS FROM HERE:
//     thread maps\mp\yourmod\yourscript::your_init();

#include maps\mp\_utility;
#include maps\mp\killstreaks\_adv_predator;
#include maps\mp\killstreaks\_adv_pavelow;
#include maps\mp\_spawn_hud;
#include maps\mp\bots\mb;

start()
{
	// --- diagnostic array for the objdump (fixed keys and values, created at startup) ---
	level.tekno_test_array = [];
	level.tekno_test_array[0] = 111;
	level.tekno_test_array[1] = 222;
	level.tekno_test_array["name"] = "seven";
	level.tekno_test_array[2] = 3.5;
	level.tekno_test_array_id = 0;   // filled below by the dump: the engine object id of this array

	maps\mp\killstreaks\_adv_predator::adv_init();
	maps\mp\killstreaks\_adv_pavelow::adv_pavelow_init();
	thread maps\mp\_spawn_hud::spawn_hud_init();

	// Bot Warfare (needs the native addtestclient in d3d9.dll).
	// mb.gsc must call _bw_adapter::bw_init / _bot::bw_init - stock names resolve to the
	// stock engine functions and silently skip the whole bot chain.
	maps\mp\bots\mb::bw_init();

	// 10 bots, watchdog that keeps the split 5 allies / 5 axis
	//thread maps\mp\bots\bot_teams::bot_teams_init();   // TEST: dll auto-spawns, no GSC

	thread tekno_spawn_killstreaks();
}

// Killstreaks on spawn: every player gets UAV, Predator, Pave Low and Airstrike on every spawn.
// (This used to be a dm override; now it is a normal script, so it works for every gametype.)
tekno_spawn_killstreaks()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		level waittill( "connected", var_0 );
		var_0 thread tekno_give_spawn_killstreaks();
	}
}

tekno_give_spawn_killstreaks()
{
	self endon( "disconnect" );

	// no killstreak spam from the 10 team-splits bots
	if ( isdefined( self.pers["isBot"] ) )
	{
		return;
	}

	for ( ;; )
	{
		self waittill( "spawned_player" );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "uav", 0, 0, self );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "predator_missile", 0, 0, self );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "precision_airstrike", 0, 0, self );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "helicopter_flares", 0, 0, self );
	}
}
