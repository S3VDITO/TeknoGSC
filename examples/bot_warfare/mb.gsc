#include maps\mp\_utility;
#include maps\mp\bots\_bot_utility;
#include maps\mp\bots\_bot;

bw_init()
{
	maps\mp\bots\_bw_adapter::init();

	setdvar( "bots_main", 1 );
	setdvar( "bots_manage_fill", 1 );   // the 2nd add_bot hit the VM cursor crash (0xDECA6); 1 bot was stable
	setdvar( "bots_manage_fill_spec", 0 );
	setdvar( "bots_manage_fill_kick", 0 );
	setdvar( "bots_team", "autoassign" );
	setdvar( "bots_skill", 1 );
	setdvar( "bots_main_debug", 1 );
	thread maps\mp\bots\_bot::init();
}
