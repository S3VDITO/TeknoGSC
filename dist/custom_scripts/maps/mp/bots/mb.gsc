#include maps\mp\_utility;
#include maps\mp\bots\_bot_utility;
#include maps\mp\bots\_bot;

bw_init()
{
	// NOTE: both cross-script calls MUST use bw_init: the compiler maps stock names
	// (init/main/...) to engine token slots, which resolve to the stock function and
	// silently skip the whole bot chain (mb.gsc once called _bot::init - no bots spawned).
	maps\mp\bots\_bw_adapter::bw_init();
	setarchive( "printconsole", "BW_INIT_MB_RAN" );

	setdvar( "bots_main", 1 );
	setdvar( "bots_manage_fill", 10 );   // 10 bots (VM-depth guard in d3d9.dll lifted the old 2-bot limit)
	setdvar( "bots_manage_fill_spec", 0 );
	setdvar( "bots_manage_fill_kick", 0 );
	setdvar( "bots_team", "autoassign" ); // bots join themselves at spawn (_bot_script menuresponse)
	setdvar( "bots_skill", 1 );
	setdvar( "bots_main_debug", 1 );
	thread maps\mp\bots\_bot::bw_init();
}
