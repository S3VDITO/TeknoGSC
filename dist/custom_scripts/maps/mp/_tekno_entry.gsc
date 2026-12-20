// _tekno_entry.gsc - the TeknoGSC entry point. The gametype script (maps/mp/gametypes/dm and the
// others in maps/mp/gametypes/) is the stock script plus ONE line that calls start() here.
// Everything else lives in ordinary scripts with no size limit.
// START YOUR SCRIPTS FROM HERE:
//     thread maps\mp\yourmod\yourscript::your_init();

#include maps\mp\_utility;
#include maps\mp\killstreaks\_adv_predator;
#include maps\mp\killstreaks\_adv_pavelow;
#include maps\mp\_spawn_hud;

start()
{
	maps\mp\killstreaks\_adv_predator::adv_init();
	maps\mp\killstreaks\_adv_pavelow::adv_pavelow_init();
	thread maps\mp\_spawn_hud::spawn_hud_init();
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

	for ( ;; )
	{
		self waittill( "spawned_player" );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "uav", 0, 0, self );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "predator_missile", 0, 0, self );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "precision_airstrike", 0, 0, self );
		self maps\mp\killstreaks\_killstreaks::givekillstreak( "helicopter_flares", 0, 0, self );
	}
}
