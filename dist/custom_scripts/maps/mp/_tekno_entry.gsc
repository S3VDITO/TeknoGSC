// _tekno_entry.gsc - the TeknoGSC entry point. The gametype script (maps/mp/gametypes/dm and the
// others in maps/mp/gametypes/) is the stock script plus ONE line that calls start() here.
// Everything else lives in ordinary scripts with no size limit.
// START YOUR SCRIPTS FROM HERE:
//     thread maps\mp\yourmod\yourscript::your_init();

#include maps\mp\_utility;
#include maps\mp\bots;

start()
{
	// Bots: d3d9.dll connects 10 test clients on its own; bots.gsc joins them to a team +
	// class and drives them (patrol, targeting, aim/fire). No InfinityScript plugin.
	// (The release build is compiled with TEKNO_NO_BOTS and ships an EMPTY start().)
	thread maps\mp\bots::bots_init();
	thread maps\mp\botfill::botfill_init();   // 17 bots + humans take the open seat (botfill.gsc)
}
