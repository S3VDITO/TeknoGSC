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
	// class and feeds them input. No InfinityScript plugin, no Bot Warfare.
	thread maps\mp\bots::bots_init();
}
