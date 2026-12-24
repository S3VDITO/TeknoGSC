// _tekno_entry.gsc - the TeknoGSC entry point. The gametype script (maps/mp/gametypes/dm and the
// others in maps/mp/gametypes/) is the stock script plus ONE line that calls start() here.
// Everything else lives in ordinary scripts with no size limit.
// START YOUR SCRIPTS FROM HERE:
//     thread maps\mp\yourmod\yourscript::your_init();

#include maps\mp\_utility;

start()
{
	// _tweakables::init() can run more than once per map load; every extra run would start a
	// second copy of every bot thread (double "connected" listeners, replayed menu responses).
	// One shot per map, ever.
	level.bots_init_calls = ( isdefined( level.bots_init_calls ) ? level.bots_init_calls + 1 : 1 );

	if ( level.bots_init_calls > 1 )
	{
		return;   // _tweakables::init() ran again: keep the single bot chain from the first call
	}

	// DIAG hang7: skip the whole mod init when the dvar is set (root-cause bisect)
	if ( getdvarint( "bots_diag_noinit" ) > 0 )
	{
		return;
	}

	// On a NEW map tell the pump to drop the previous map's bot slots so they reconnect
	// (loader/addtestclient.c reclaim sweep; epoch 1 = first map of this process, no-op there).
	setarchive( "botreclaim" );

	// iw5_bot_warfare 2.3.0 (https://github.com/ineedbots/iw5_bot_warfare), ported 1:1 onto the
	// TeknoMW3 dedicated server. Upstream start-up is the set of scripts/mp/*.gsc entry shims
	// (bots.gsc -> _bot::init, bots_chat.gsc -> _bot_chat::init, bots_menu.gsc -> _menu::init,
	// bots_wp_editor.gsc -> _wp_editor::init) plus the adapter (bots_adapter_piw5.gsc); on
	// Plutonium each shim's init() runs at gametype start. Here the shims' bodies are these
	// threads, and the Plutonium adapter is replaced by maps\mp\bots\_bw_adapter_tekno.gsc
	// (setarchive ops instead of Plutonium builtins). The entry functions were renamed
	// (init/main are engine tokens on TeknoMW3) - tools/port_iw5bw.py did the mechanical pass.
	thread maps\mp\bots\_bw_stock_bridge::bw_bridge_init();
	thread maps\mp\bots\_bw_adapter_tekno::bw_adapter_init();
	if ( getdvarint( "bots_diag_skip_bwinit" ) == 0 ) thread maps\mp\bots\_bot::bw_init();
	// hang7: chat+menu call stock helpers MISSING from _bw_stock_local (saveheadicon/doquickmessage/
	// restoreheadicon/createfontstring/setpoint/setparent) = broken far-calls = the VM-ghost class.
	// Cosmetic on a dedicated server: OFF by default, opt-in via the dvars.
	if ( getdvarint( "bots_chat" ) > 0 ) thread maps\mp\bots\_bot_chat::bw_chat_init();
	if ( getdvarint( "bots_menu" ) > 0 ) thread maps\mp\bots\_menu::bw_menu_init();
	if ( getdvarint( "bots_wp_editor" ) > 0 ) thread maps\mp\bots\_wp_editor::bw_wp_editor_init();

	// MapEdit (port of the InfinityScript MapEditz.cs): structures + bot waypoint links +
	// teleports on mapped maps. Builtins only. Disable: setdvar mapedit_disable 1.
	thread maps\mp\_mapedit::me_init();

	// Infected gametype layer: re-links the stock level.onspawnplayer (damage-override
	// pattern via level fields, no file override - see _bw_infect.gsc header) and gives
	// zombies the knife-only kit. Returns on the first frame for every non-infect mode.
	thread maps\mp\bots\_bw_infect::infx_init();
}
