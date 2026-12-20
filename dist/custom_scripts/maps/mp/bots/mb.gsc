#include maps\mp\_utility;
#include maps\mp\killstreaks\_adv_predator;

init()
{
	// killstreaks: install the advanced predator; bots off for now
	setdvar( "bots_main", 0 );
	maps\mp\killstreaks\_adv_predator::adv_init();
}
