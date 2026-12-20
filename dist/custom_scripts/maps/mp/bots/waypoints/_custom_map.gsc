// _custom_map - Tekno port: per-map waypoint hook. The original doTheCheck_ calls
// _bot_utility::keyCodeToString (a cycle with _bot_utility); kept empty here.
main( mapname )
{
	if ( mapname == "mp_dome" )
	{
		maps\mp\mp_dome\wps_dome::main();
	}
}

doTheCheck_()
{
}
