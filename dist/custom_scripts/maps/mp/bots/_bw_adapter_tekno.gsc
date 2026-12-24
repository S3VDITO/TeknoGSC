// _bw_adapter_tekno.gsc - Tekno port of iw5_bot_warfare's platform layer
// (replaces upstream scripts/mp/bots_adapter_piw5.gsc, key for key).
//
// gsc-tool only knows stock IW5 builtin names, so Plutonium's bot builtins cannot be called.
// Every op is routed through the stock builtin "setarchive" (function slot 333, emptied by
// Tekno) whose handler is the loader's dispatcher (loader/botcmd.c):
//
//     setarchive( "botmovement", slot, forward, right )
//     setarchive( "botangles",   slot, pitch, yaw, roll )
//     setarchive( "botaction",   slot, "+attack" / "+melee" / "+frag" / ... )
//     setarchive( "botstop",     slot )
//     setarchive( "botweapon",   slot, "iw5_m4_mp" )   (extension: weapon select via cmd+0x14)
//     setarchive( "printconsole", msg )
//
// IMPORTANT: the client slot is passed EXPLICITLY. The dispatcher also sits in the method slot
// ("self setrank(...)"), but the engine never reaches it for method calls - the GSC function
// form with the slot number is the only proven path (loader/botcmd.c comment).
//
// The wrapper functions in _bot_utility.gsc invoke these as methods
// (`self [[ level.bot_builtins[ "botaction" ] ]]( ... )`), so `self` inside each do_* is the bot.

bw_adapter_init()
{
	// TEKNO glue: the team/class join is a stock menuresponse. Plutonium's stock _teams/_menus set
	// the game[] menu names; if this Tekno stock build has not, fall back to the literals the
	// previous Tekno port proved working ("team_marinesopfor" + "changeclass").
	// TEKNO: stock IW5 seeds these as EMPTY strings early; an empty menu name makes the
	// menuresponse notify a no-op and bots never leave spectator.
	if ( !isdefined( game[ "menu_team" ] ) || game[ "menu_team" ] == "" )
	{
		game[ "menu_team" ] = "team_marinesopfor";
	}

	if ( !isdefined( game[ "menu_changeclass" ] ) || game[ "menu_changeclass" ] == "" )
	{
		game[ "menu_changeclass" ] = "changeclass";
	}

	// TEKNO: normalize the old-port bots_team values to the stock team menu's responses
	// (autoassign | allies | axis). Server.cfg may carry "auto" from the previous port.
	bt = getdvar( "bots_team" );

	if ( bt == "" || bt == "auto" )
	{
		setdvar( "bots_team", "autoassign" );
	}

	level.bot_builtins[ "printconsole" ]    = ::do_printconsole;
	level.bot_builtins[ "filewrite" ]       = ::do_filewrite;
	level.bot_builtins[ "fileread" ]        = ::do_fileread;
	level.bot_builtins[ "fileexists" ]      = ::do_fileexists;
	level.bot_builtins[ "botaction" ]       = ::do_botaction;
	level.bot_builtins[ "botstop" ]         = ::do_botstop;
	level.bot_builtins[ "botmovement" ]     = ::do_botmovement;
	level.bot_builtins[ "botmeleeparams" ]  = ::do_botmeleeparams;
	level.bot_builtins[ "botremoteangles" ] = ::do_botremoteangles;
	level.bot_builtins[ "botangles" ]       = ::do_botangles;
	level.bot_builtins[ "botweapon" ]       = ::do_botweapon;   // TEKNO extension (switchtoweapon reroute)
}

do_printconsole( s )
{
	setarchive( "printconsole", s );
}

do_filewrite( file, contents, mode )
{
	// no filesystem builtins on Tekno; the mod only writes the waypoint-editor CSV and reads
	// scriptdata CSVs - both degrade to no-ops and the GSC waypoint path (_custom_map) is used.
}

do_fileread( file )
{
	return undefined;
}

do_fileexists( file )
{
	return false;
}

do_botaction( action )
{
	// Plutonium names the fire verb "+fire"; the Tekno dispatcher's confirmed engine mask is
	// "attack" (loader botcmd.c ButtonBit). "+remote" (javelin/rocket lock) has no confirmed
	// mask on IW5 and is ignored by the dispatcher (capped log line).
	a = action;

	if ( a == "+fire" )
	{
		a = "+attack";
	}
	else if ( a == "-fire" )
	{
		a = "-attack";
	}

	setarchive( "botaction", self getentitynumber(), a );
}

do_botstop()
{
	setarchive( "botstop", self getentitynumber() );
}

do_botmovement( forward, right )
{
	setarchive( "botmovement", self getentitynumber(), forward, right );
}

do_botmeleeparams( entNum, dist )
{
	setarchive( "botmeleeparams", self getentitynumber(), entNum, dist );
}

do_botremoteangles( pitch, yaw )
{
	// KNOWN GAP: the Tekno dispatcher handles botremoteangles only in the (dead) method branch,
	// so remote killstreak steering (predator missile / AC-130 / mortar view) cannot turn yet.
	// Tracked as the first dll follow-up: add the op to the function branch + rebuild.
}

do_botangles( angles )
{
	// hang7: the user's route - the engine's NATIVE setplayerangles method writes ps.view_angles
	// directly; the setarchive path alone never turned the bots (ucmd angles were never applied).
	self setplayerangles( angles );
	setarchive( "botangles", self getentitynumber(), angles[ 0 ], angles[ 1 ], angles[ 2 ] );
}

do_botweapon( weap )
{
	setarchive( "botweapon", self getentitynumber(), weap );
}
