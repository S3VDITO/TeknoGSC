// _bw_stock_bridge.gsc - Tekno port: indirect stock-call bridge (see tools/bw_bridge.py).
// Refs are (scriptId, funcId) pairs: resolved per call, immune to the stock-call
// stale-displacement crash on loader-built scripts.

bw_bridge_init()
{
	level.bots_sr = [];
	level.bots_sr[ "maps/mp/gametypes/sd::onbeginuse" ] = maps\mp\gametypes\sd::onbeginuse;
	level.bots_sr[ "maps/mp/gametypes/sd::onenduse" ] = maps\mp\gametypes\sd::onenduse;
	level.bots_sr[ "maps/mp/gametypes/sd::onusedefuseobject" ] = maps\mp\gametypes\sd::onusedefuseobject;
}
