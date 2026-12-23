// infect_custom.gsc - the custom Infected gametype (TeknoGSC).
//
// This is the stock maps/mp/gametypes/infect.gsc (gsc-tool decompile from
// github.com/S3VDITO/iw5-scripts) ported 1:1 into a NEW script - every function keeps its
// stock body, renamed with the infc_ prefix (gsc-tool encodes token-table names like "main"
// as numeric slots; a collision would call the stock function instead). The bridge
// maps/mp/gametypes/infect.gsc keeps the stock names/order and delegates here.
//
// Customs (all behind dvars, set them in admin/Server.cfg, defaults = the proven live state):
//   scr_infect_custom_initial    starting infected count        (default 2, stock: 1)
//   scr_infect_custom_survivorhp survivor max health            (default 100)
//   scr_infect_custom_zombiespeed infected speed multiplier        (default 1.5, stock 1.0)
//   scr_infect_custom_drafttime  seconds before the first draft (default 8,  stock: 8)
// Zombie loadout is knife + throwing knife (stock: FMG9), set natively in
// infc_setspecialloadouts - no timing race with the draft anymore.
//
// Mode facts (why the logic looks like this):
//   - infect is a ONE-round mode: survivors win on time limit, zombies win when the last
//     survivor is converted. A death IS the conversion: onplayerkilled moves the victim to
//     axis and respawns them (faux_spawn + spawnplayer). "spawned_player" therefore fires
//     for the round-start spawn and for every conversion - ordinary players just sit in the
//     "connected" state. Bots that connect after the round start are pushed into the game
//     by bots.gsc's per-connect fixspawn (bots_infect_fixspawn_player) - kept there, it is
//     bot infrastructure.
//   - The variable budget: a SMALL new script overflowed its pool running this logic
//     ("exceeded maximum number of parent script variables", see bots.gsc history). This
//     file is a full-size script (like bots.gsc) declaring the same names the stock script
//     did - the stock script ran this exact allocation profile inside its own slot, so the
//     budget matches. If "exceeded maximum number of" ever appears in gsc_hook.log, the
//     fallback is variant B: this file becomes a thin config layer and the logic moves
//     back into bots.gsc.
//
// Ownership (do not blur): gametype rules (teams, score, conversions, win conditions,
// loadouts, HP) live HERE; bot behaviour (hunting, joining, aim, spawn polling) lives in
// bots.gsc and only READS flags this file sets (level.infect_custom_active,
// level.bots_infect_no_teamfix is set by bots.gsc itself).

// ================================================================================================
// config
// ================================================================================================

infc_cfg_initial()
{
	var_0 = getdvar( "scr_infect_custom_initial" );

	if ( var_0 == "" )
		return 2;

	var_1 = int( var_0 );

	if ( var_1 < 1 )
		return 2;

	return var_1;
}

infc_cfg_survivorhp()
{
	var_0 = getdvar( "scr_infect_custom_survivorhp" );

	if ( var_0 == "" )
		return 100;

	var_1 = int( var_0 );

	if ( var_1 < 1 )
		return 100;

	return var_1;
}

// CUSTOM: the infected run 1.5x. Applied through the stock's own path: self.movespeedscaler
// (what maps\mp\gametypes\_weapons::updatemovespeedscale multiplies into setmovespeedscale).
// The stock resets the scaler to 1 on connect, on spawn and at the end of a stagger
// (_playerlogic 467/996, _damage 1702), so it is set after every infected spawn and re-asserted
// by a 1 s loop (same shape as infc_hp_loop). scr_infect_custom_zombiespeed = the multiplier.
infc_cfg_zombiespeed()
{
	var_0 = getdvarfloat( "scr_infect_custom_zombiespeed" );

	if ( var_0 <= 0 )
		return 1.5;

	return var_0;
}

infc_zombie_speed()
{
	self endon( "disconnect" );

	for ( var_0 = 0; var_0 < 40; var_0++ )
	{
		wait 0.05;

		// let the engine finish its own spawn bookkeeping (it sets movespeedscaler = 1 there)
		if ( var_0 < 6 )
			continue;

		if ( !isdefined( self.team ) || self.team != "axis" )
			return;

		self.movespeedscaler = infc_cfg_zombiespeed();
		maps\mp\gametypes\_weapons::updatemovespeedscale();
		return;
	}
}

infc_cfg_drafttime()
{
	var_0 = getdvar( "scr_infect_custom_drafttime" );

	if ( var_0 == "" )
		return 8;

	var_1 = int( var_0 );

	if ( var_1 < 0 )
		return 8;

	return var_1 + 0.0;
}

infc_cfg_zombiegun()
{
	// "none" by default. An empty pistol in the secondary slot BREAKS the knife: the engine holds
	// the pistol as the current weapon and "+melee" becomes a pistol-whip that does nothing -
	// live, "the zombie has a knife only when a gun is in his hands". With no firearm at all the
	// engine draws the knife and the stab kills (verified both ways).
	var_0 = getdvar( "scr_infect_custom_zombiegun" );

	if ( var_0 == "" )
		return "none";

	return var_0;
}

infc_cfg_zombieattach()
{
	var_0 = getdvar( "scr_infect_custom_zombieattach" );

	if ( var_0 == "" )
		return "none";

	return var_0;
}

// ================================================================================================
// stock port - entry points (the bridge calls these by name, in the stock order)
// ================================================================================================

infc_main()
{
	// the bots.gsc gate flag: set before anything else loads - bots_infect_init runs inside
	// this call stack (_tweakables is a _globallogic dependency) and its threads re-check it
	level.infect_custom_active = 1;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::setupcallbacks();
	maps\mp\gametypes\_globallogic::setupcallbacks();

	if ( isusingmatchrulesdata() )
	{
		level.initializematchrules = ::infc_initializematchrules;
		[[ level.initializematchrules ]]();
		level thread maps\mp\_utility::reinitializematchrulesonmigration();
	}
	else
	{
		maps\mp\_utility::registertimelimitdvar( level.gametype, 10 );
		maps\mp\_utility::setoverridewatchdvar( "scorelimit", 0 );
		maps\mp\_utility::registerroundlimitdvar( level.gametype, 1 );
		maps\mp\_utility::registerwinlimitdvar( level.gametype, 1 );
		maps\mp\_utility::registernumlivesdvar( level.gametype, 0 );
		maps\mp\_utility::registerhalftimedvar( level.gametype, 0 );
		level.matchrules_numinitialinfected = 1;
		level.matchrules_damagemultiplier = 0;
		level.matchrules_vampirism = 0;
	}

	infc_setspecialloadouts();
	level.teambased = 1;
	level.doprematch = 1;
	level.onprecachegametype = ::infc_onprecachegametype;
	level.onstartgametype = ::infc_onstartgametype;
	level.onspawnplayer = ::infc_onspawnplayer;
	level.getspawnpoint = ::infc_getspawnpoint;
	level.onplayerkilled = ::infc_onplayerkilled;
	level.ondeadevent = ::infc_ondeadevent;
	level.ontimelimit = ::infc_ontimelimit;

	if ( level.matchrules_damagemultiplier || level.matchrules_vampirism )
		level.modifyplayerdamage = maps\mp\gametypes\_damage::gamemodemodifyplayerdamage;
}

infc_initializematchrules()
{
	maps\mp\_utility::setcommonrulesfrommatchrulesdata();
	level.matchrules_numinitialinfected = getmatchrulesdata( "infectData", "numInitialInfected" );
	var_0 = maps\mp\_utility::getwatcheddvar( "numlives" );

	if ( var_0 )
	{
		setdynamicdvar( "scr_" + level.gametype + "_numLives", var_0 + 1 );
		maps\mp\_utility::registernumlivesdvar( level.gametype, var_0 + 1 );
	}

	maps\mp\_utility::setoverridewatchdvar( "scorelimit", 0 );
	setdynamicdvar( "scr_infect_roundswitch", 0 );
	maps\mp\_utility::registerroundswitchdvar( "infect", 0, 0, 9 );
	setdynamicdvar( "scr_infect_roundlimit", 1 );
	maps\mp\_utility::registerroundlimitdvar( "infect", 1 );
	setdynamicdvar( "scr_infect_winlimit", 1 );
	maps\mp\_utility::registerwinlimitdvar( "infect", 1 );
	setdynamicdvar( "scr_infect_halftime", 0 );
	maps\mp\_utility::registerhalftimedvar( "infect", 0 );
	setdynamicdvar( "scr_infect_promode", 0 );
}

infc_onprecachegametype()
{
	precachestring( &"MP_CONSCRIPTION_STARTS_IN" );
}

infc_onstartgametype()
{
	setclientnamemode( "auto_change" );
	maps\mp\_utility::setobjectivetext( "allies", &"OBJECTIVES_INFECT" );
	maps\mp\_utility::setobjectivetext( "axis", &"OBJECTIVES_INFECT" );

	if ( level.splitscreen )
	{
		maps\mp\_utility::setobjectivescoretext( "allies", &"OBJECTIVES_INFECT" );
		maps\mp\_utility::setobjectivescoretext( "axis", &"OBJECTIVES_INFECT" );
	}
	else
	{
		maps\mp\_utility::setobjectivescoretext( "allies", &"OBJECTIVES_INFECT_SCORE" );
		maps\mp\_utility::setobjectivescoretext( "axis", &"OBJECTIVES_INFECT_SCORE" );
	}

	maps\mp\_utility::setobjectivehinttext( "allies", &"OBJECTIVES_INFECT_HINT" );
	maps\mp\_utility::setobjectivehinttext( "axis", &"OBJECTIVES_INFECT_HINT" );
	level.spawnmins = ( 0.0, 0.0, 0.0 );
	level.spawnmaxs = ( 0.0, 0.0, 0.0 );
	maps\mp\gametypes\_spawnlogic::addspawnpoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addspawnpoints( "axis", "mp_tdm_spawn" );
	level.mapcenter = maps\mp\gametypes\_spawnlogic::findboxcenter( level.spawnmins, level.spawnmaxs );
	setmapcenter( level.mapcenter );
	var_0 = [];
	maps\mp\gametypes\_gameobjects::main( var_0 );
	maps\mp\gametypes\_rank::registerscoreinfo( "final_rogue", 200 );
	maps\mp\gametypes\_rank::registerscoreinfo( "draft_rogue", 100 );
	maps\mp\gametypes\_rank::registerscoreinfo( "survivor", 100 );
	level.quickmessagetoall = 1;
	level.blockweapondrops = 1;
	level.infect_timerdisplay = maps\mp\gametypes\_hud_util::createservertimer( "objective", 1.4 );
	level.infect_timerdisplay maps\mp\gametypes\_hud_util::setpoint( "TOPLEFT", "TOPLEFT", 115, 5 );
	level.infect_timerdisplay.label = &"MP_DRAFT_STARTS_IN";
	level.infect_timerdisplay.alpha = 0;
	level.infect_timerdisplay.archived = 0;
	level.infect_timerdisplay.hidewheninmenu = 1;
	level.infect_chosefirstinfected = 0;
	level.infect_choosingfirstinfected = 0;
	level.infect_teamscores["axis"] = 0;
	level.infect_teamscores["allies"] = 0;
	level thread infc_onplayerconnect();
	level thread infc_onplayereliminated();
	level thread infc_hp_loop();
	level thread infc_banner();
}

infc_onplayerconnect()
{
	for (;;)
	{
		level waittill( "connected", var_0 );
		var_0.infect_firstspawn = 1;
		var_0 thread infc_onplayerdisconnect();
	}
}

infc_onspawnplayer()
{
	infc_updateteamscores();

	if ( !level.infect_choosingfirstinfected )
	{
		level.infect_choosingfirstinfected = 1;
		level thread infc_choosefirstinfected();
	}

	if ( isdefined( self.isinitialinfected ) )
		self.pers["gamemodeLoadout"] = level.infect_loadouts["axis_initial"];
	else
		self.pers["gamemodeLoadout"] = level.infect_loadouts[self.pers["team"]];

	if ( self.infect_firstactualspawn )
	{
		self.infect_firstactualspawn = 0;
		level.infect_teamscores["allies"]++;
		infc_updateteamscores();
	}

	// CUSTOM: survivors spawn at full configured health (juggernaut light)
	if ( self.team == "allies" )
	{
		var_0 = infc_cfg_survivorhp();

		if ( self.maxhealth < var_0 )
		{
			self.maxhealth = var_0;
			self.health = var_0;
		}
	}

	level notify( "spawned_player" );
}

infc_getspawnpoint()
{
	if ( self.infect_firstspawn )
	{
		self.infect_firstspawn = 0;
		self.infect_firstactualspawn = 1;
		self.pers["class"] = "gamemode";
		self.pers["lastClass"] = "";
		self.class = self.pers["class"];
		self.lastclass = self.pers["lastClass"];
		maps\mp\gametypes\_menus::addtoteam( "allies", 1 );
	}

	if ( level.ingraceperiod )
	{
		var_0 = maps\mp\gametypes\_spawnlogic::getspawnpointarray( "mp_tdm_spawn" );
		var_1 = maps\mp\gametypes\_spawnlogic::getspawnpoint_random( var_0 );
	}
	else
	{
		var_0 = maps\mp\gametypes\_spawnlogic::getteamspawnpoints( self.pers["team"] );
		var_1 = maps\mp\gametypes\_spawnlogic::getspawnpoint_nearteam( var_0 );
	}

	return var_1;
}

infc_choosefirstinfected()
{
	level endon( "game_ended" );
	maps\mp\_utility::gameflagwait( "prematch_done" );
	level.infect_timerdisplay.label = &"MP_DRAFT_STARTS_IN";
	level.infect_timerdisplay settimer( infc_cfg_drafttime() );
	level.infect_timerdisplay.alpha = 1;
	maps\mp\gametypes\_hostmigration::waitlongdurationwithhostmigrationpause( infc_cfg_drafttime() );
	level.infect_timerdisplay.alpha = 0;

	// CUSTOM: the draft picks a random SURVIVOR (alive + allies), not any player. Stock picked
	// from level.players - safe only while everyone is still allies; with bots on axis (late
	// joins, a stale balance switch) it could pick a zombie and double-convert it.
	var_2 = [];

	foreach ( var_3 in level.players )
	{
		if ( isalive( var_3 ) && var_3.team == "allies" && !isdefined( var_3.isinitialinfected ) )
			var_2[var_2.size] = var_3;
	}

	if ( var_2.size > 0 )
		var_0 = var_2[randomint( var_2.size )];
	else
		var_0 = level.players[randomint( level.players.size )];

	var_0.infect_isbeingchosen = 1;
	var_0 endon( "disconnect" );

	while ( !maps\mp\_utility::isreallyalive( var_0 ) || var_0 maps\mp\_utility::isusingremote() )
		wait 0.05;

	if ( isdefined( var_0.iscarrying ) && var_0.iscarrying == 1 )
	{
		var_0 notify( "force_cancel_placement" );
		wait 0.05;
	}

	if ( var_0 maps\mp\_utility::isjuggernaut() )
	{
		var_0 notify( "lost_juggernaut" );
		wait 0.05;
	}

	var_0 maps\mp\gametypes\_playerlogic::removefromalivecount();
	var_0 maps\mp\gametypes\_menus::addtoteam( "axis" );
	level.infect_chosefirstinfected = 1;
	var_0.infect_isbeingchosen = undefined;
	var_0.isinitialinfected = 1;
	level.infect_teamscores["allies"]--;
	level.infect_teamscores["axis"]++;
	infc_updateteamscores();
	var_1 = maps\mp\_utility::getwatcheddvar( "numlives" );

	if ( var_1 && var_0.pers["lives"] )
		var_0.pers["lives"]--;

	var_0 maps\mp\gametypes\_playerlogic::addtoalivecount();
	var_0.pers["gamemodeLoadout"] = level.infect_loadouts["axis_initial"];
	// IW5 never frees spawned entities: a fresh script_model per respawn leaks entries every
	// conversion. Reuse the existing faux-spawn model and just move it.
	if ( isdefined( var_0.setspawnpoint ) )
	{
		var_2 = var_0.setspawnpoint;
	}
	else
	{
		var_2 = spawn( "script_model", var_0.origin );
	}
	var_2.origin = var_0.origin;
	var_2.angles = var_0.angles;
	var_2.playerspawnpos = var_0.origin;
	var_2.notti = 1;
	var_0.setspawnpoint = var_2;
	var_0 notify( "faux_spawn" );
	var_0.faux_spawn_stance = var_0 getstance();
	var_0 thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
	var_0 thread infc_empty_zombie_clip();
	var_0 thread infc_zombie_speed();
	thread maps\mp\_utility::teamplayercardsplash( "callout_first_mercenary", var_0 );
	maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured" );

	// CUSTOM: extra starting infected - the same conversion sequence as the stock draft,
	// minus the timer/splash theatrics (mirrors bots.gsc's proven bots_infect_convert)
	var_3 = infc_cfg_initial() - 1;

	while ( var_3 > 0 )
	{
		var_4 = [];

		foreach ( var_5 in level.players )
		{
			if ( isalive( var_5 ) && var_5.team == "allies" && !isdefined( var_5.isinitialinfected ) )
				var_4[var_4.size] = var_5;
		}

		if ( var_4.size > 0 )
		{
			infc_convert( var_4[randomint( var_4.size )] );
			var_3--;
			wait 1.0;
		}
		else
			wait 1.0;
	}
}

// CUSTOM: the zombie's pistol is a MELEE prop - no rounds, ever. The loadout is handed by the
// engine AFTER spawnplayer() returns (onspawnplayer runs too early: a live test showed zombies
// firing iw5_p99 and the clip block placed there never printing), so every path that respawns a
// player as infected threads this right after spawnplayer. Poll briefly for giveloadout to land,
// then zero the clip of whatever gun it is.
infc_empty_zombie_clip()
{
	self endon( "disconnect" );

	// the loadout lands within a frame or two of spawnplayer(): poll for the first gun to appear
	for ( var_0 = 0; var_0 < 40; var_0++ )
	{
		wait 0.05;
		var_1 = self getweaponslistall();   // stock builtin (_class.gsc:1598): EVERY weapon the player holds

		if ( !isdefined( var_1 ) || var_1.size == 0 )
			continue;

		// not getcurrentweapon(): the pistol is the SECONDARY and the bot may be holding something
		// else when this runs (live: 2 of 3 zombies kept firing - the current gun was zeroed, the
		// pistol in the other slot was not). Zero every firearm; knives carry no clip anyway.
		foreach ( var_2 in var_1 )
		{
			if ( !isdefined( var_2 ) || var_2 == "" || var_2 == "none" )
				continue;

			if ( issubstr( var_2, "knife" ) || issubstr( var_2, "grenade" ) )
				continue;

			if ( self getweaponammoclip( var_2 ) > 0 )
				self setweaponammoclip( var_2, 0 );

			// the RESERVE too - a zeroed clip only makes the bot reload and keep firing (live:
			// "reload bot10 iw5_p99_mp clip=0" then "fired bot10 #1"). Stock uses this exact call:
			// maps/mp/gametypes/oic.gsc:185 "self setweaponammostock( var_0, 0 )"
			if ( self getweaponammostock( var_2 ) > 0 )
				self setweaponammostock( var_2, 0 );

			setarchive( "printconsole", "INFECT: zombie " + self.name + " gun=" + var_2 + " clip=" + ( self getweaponammoclip( var_2 ) ) + " stock=" + ( self getweaponammostock( var_2 ) ) );
		}

		return;
	}
}

// CUSTOM: "last rogue" reward - the last survivor is handed the AC-130 105 mm howitzer for the
// rest of the round. Deliberately NOT the stock killstreak flow (_ac130.gsc links the player to
// the plane, thermal vision, a timer menu and four threads) - just the gun in hand. It is
// precached on every map by _killstreaks::init -> _ac130::init, so handing it out is safe.
// scr_infect_custom_roguegun   weapon name (default ac130_105mm_mp, "none" = off)
// scr_infect_custom_rogueammo rounds (default 2 - a last stand, not unlimited; stock gives 9999)
// The gun is taken away in infc_onplayerkilled when the holder is converted: a zombie must not
// walk around with a howitzer.
infc_cfg_roguegun()
{
	var_0 = getdvar( "scr_infect_custom_roguegun" );

	if ( var_0 == "" )
		return "ac130_105mm_mp";

	return var_0;
}

infc_cfg_rogueammo()
{
	var_0 = getdvarint( "scr_infect_custom_rogueammo" );

	if ( var_0 <= 0 )
		return 2;

	return var_0;
}

infc_cfg_roguestock()
{
	var_0 = getdvarint( "scr_infect_custom_roguestock" );

	if ( var_0 <= 0 )
		return 9999;   // stock parity: the howitzer is a GUN, not a single firework

	return var_0;
}

infc_last_rogue_reward()
{
	self endon( "disconnect" );
	self endon( "death" );

	var_0 = infc_cfg_roguegun();

	if ( var_0 == "none" )
		return;

	if ( isdefined( self.infc_rogue_gun ) )
		return;   // already armed (a reconnecting last survivor)

	self.infc_rogue_gun = var_0;
	self maps\mp\_utility::_giveweapon( var_0 );
	self setweaponammoclip( var_0, infc_cfg_rogueammo() );
	self setweaponammostock( var_0, infc_cfg_roguestock() );   // scr_infect_custom_roguestock (default 9999 = stock parity; a one-shell howitzer is a firework, not a gun)
	self switchtoweapon( var_0 );
	iprintlnbold( "^1" + self.name + " ^7is the FINAL ROGUE - armed with the 105 mm!" );
	setarchive( "printconsole", "INFECT: final rogue " + self.name + " gun=" + var_0 + " clip=" + ( self getweaponammoclip( var_0 ) ) );
}

infc_take_rogue_gun()
{
	if ( !isdefined( self.infc_rogue_gun ) )
		return;

	var_0 = self.infc_rogue_gun;
	self.infc_rogue_gun = undefined;
	self takeweapon( var_0 );
	setarchive( "printconsole", "INFECT: final rogue gun taken from " + self.name );
}

infc_convert( var_0 )
{
	var_0 maps\mp\gametypes\_playerlogic::removefromalivecount();
	var_0 maps\mp\gametypes\_menus::addtoteam( "axis" );
	var_0.infect_isbeingchosen = undefined;
	var_0.isinitialinfected = 1;
	level.infect_teamscores["allies"]--;
	level.infect_teamscores["axis"]++;
	infc_updateteamscores();
	var_0 maps\mp\gametypes\_playerlogic::addtoalivecount();
	var_0.pers["gamemodeLoadout"] = level.infect_loadouts["axis_initial"];
	// IW5 never frees spawned entities: a fresh script_model per respawn leaks entries every
	// conversion. Reuse the existing faux-spawn model and just move it.
	if ( isdefined( var_0.setspawnpoint ) )
	{
		var_1 = var_0.setspawnpoint;
	}
	else
	{
		var_1 = spawn( "script_model", var_0.origin );
	}
	var_1.origin = var_0.origin;
	var_1.angles = var_0.angles;
	var_1.playerspawnpos = var_0.origin;
	var_1.notti = 1;
	var_0.setspawnpoint = var_1;
	var_0 notify( "faux_spawn" );
	var_0.faux_spawn_stance = var_0 getstance();
	var_0 thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
	var_0 thread infc_empty_zombie_clip();
	var_0 thread infc_zombie_speed();
	maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured" );
	iprintlnbold( "^1" + var_0.name + "^7 is infected!" );

	// CUSTOM: the stock only arms the final rogue in onplayerkilled, so a draft that leaves ONE
	// survivor (scr_infect_custom_initial = players - 1) never armed him. Check here too.
	infc_arm_final_rogue();
}

// The last living survivor gets the 105 mm (see infc_last_rogue_reward). Called from every
// path that lowers the survivor count; safe to call when the count is not 1 yet.
infc_arm_final_rogue( var_9 )
{
	// optional delay: onplayerkilled runs while the victim is still being moved to axis
	if ( isdefined( var_9 ) && var_9 > 0 )
		wait var_9;

	if ( level.infect_teamscores["allies"] != 1 )
		return;

	foreach ( var_0 in level.players )
	{
		if ( isdefined( var_0 ) && var_0.team == "allies" && isalive( var_0 ) )
		{
			var_0 thread infc_last_rogue_reward();
			return;
		}
	}
}

infc_setinitialtonormalinfected()
{
	level endon( "game_ended" );
	self.isinitialinfected = undefined;

	if ( isdefined( self.iscarrying ) && self.iscarrying == 1 )
	{
		self notify( "force_cancel_placement" );
		wait 0.05;
	}

	if ( maps\mp\_utility::isjuggernaut() )
	{
		self notify( "lost_juggernaut" );
		wait 0.05;
	}

	while ( !maps\mp\_utility::isreallyalive( self ) )
		wait 0.05;

	self.pers["gamemodeLoadout"] = level.infect_loadouts["axis"];
	// IW5 never frees spawned entities: a fresh script_model per respawn leaks entries every
	// conversion. Reuse the existing faux-spawn model and just move it.
	if ( isdefined( self.setspawnpoint ) )
	{
		var_0 = self.setspawnpoint;
	}
	else
	{
		var_0 = spawn( "script_model", self.origin );
	}
	var_0.origin = self.origin;
	var_0.angles = self.angles;
	var_0.playerspawnpos = self.origin;
	var_0.notti = 1;
	self.setspawnpoint = var_0;
	self notify( "faux_spawn" );
	self.faux_spawn_stance = self getstance();
	thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
	self thread infc_empty_zombie_clip();
	self thread infc_zombie_speed();
}

infc_onplayerkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 )
{
	if ( isdefined( var_1 ) && isplayer( var_1 ) && var_1 != self && self.team == "allies" && self.team != var_1.team )
	{
		self.addtoteam = "axis";
		self infc_take_rogue_gun();   // CUSTOM: the howitzer dies with the survivor's life, not with the round
		level.infect_teamscores["allies"]--;
		level.infect_teamscores["axis"]++;
		infc_updateteamscores();

		if ( isdefined( var_1.isinitialinfected ) )
			var_1 thread infc_setinitialtonormalinfected();

		var_1 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_DRAFTED" );
		maps\mp\gametypes\_gamescore::giveplayerscore( "draft_rogue", var_1, self, 1 );
		var_1 thread maps\mp\gametypes\_rank::giverankxp( "draft_rogue" );

		if ( level.infect_teamscores["allies"] > 1 )
		{
			maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured", "allies" );
			maps\mp\_utility::playsoundonplayers( "mp_war_objective_taken", "axis" );
			thread maps\mp\_utility::teamplayercardsplash( "callout_got_drafted", self, "allies" );
			thread maps\mp\_utility::teamplayercardsplash( "callout_drafted_rogue", var_1, "axis" );

			foreach ( var_11 in level.players )
			{
				if ( var_11.team == "allies" && var_11 != self )
				{
					var_11 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_SURVIVOR" );
					maps\mp\gametypes\_gamescore::giveplayerscore( "survivor", var_11, undefined, 1 );
					var_11 thread maps\mp\gametypes\_rank::giverankxp( "survivor" );
				}
			}
		}

		if ( level.infect_teamscores["allies"] == 1 )
		{
			maps\mp\_utility::playsoundonplayers( "mp_obj_captured" );

			foreach ( var_11 in level.players )
			{
				// isalive: a dead-but-not-respawned ally must not receive the reward
				if ( var_11.team == "allies" && var_11 != self && isalive( var_11 ) )
				{
					var_11 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_FINAL_ROGUE" );
					maps\mp\gametypes\_gamescore::giveplayerscore( "final_rogue", var_11, undefined, 1 );
					var_11 thread maps\mp\gametypes\_rank::giverankxp( "final_rogue" );
					thread maps\mp\_utility::teamplayercardsplash( "callout_final_rogue", var_11 );
					break;
				}
			}

			thread infc_arm_final_rogue( 0.2 );   // CUSTOM: the 105 mm for the last one standing (next frame: the killer's gun is still hot here)
		}
		else if ( level.infect_teamscores["allies"] == 0 )
		{
			level.finalkillcam_winner = "axis";
			level thread maps\mp\gametypes\_gamelogic::endgame( "axis", game["strings"]["allies_eliminated"] );
		}
	}
}

infc_onplayerdisconnect()
{
	level endon( "game_ended" );
	self endon( "eliminated" );
	self waittill( "disconnect" );

	if ( self.team == "spectator" )
		return;

	level.infect_teamscores[self.team]--;
	infc_updateteamscores();

	if ( isdefined( self.infect_isbeingchosen ) || level.infect_chosefirstinfected )
	{
		if ( level.infect_teamscores["allies"] == 0 )
		{
			level.finalkillcam_winner = "axis";
			level thread maps\mp\gametypes\_gamelogic::endgame( "axis", game["strings"]["allies_eliminated"] );
		}
		else if ( level.infect_teamscores["axis"] == 0 )
		{
			if ( level.infect_teamscores["allies"] > 1 )
			{
				level.infect_chosefirstinfected = 0;
				level thread infc_choosefirstinfected();
			}
			else
			{
				level.finalkillcam_winner = "allies";
				level thread maps\mp\gametypes\_gamelogic::endgame( "allies", game["strings"]["allies_eliminated"] );
			}
		}
	}
}

infc_onplayereliminated()
{
	level endon( "game_ended" );

	for (;;)
	{
		level waittill( "player_eliminated", var_0 );
		var_0 notify( "eliminated" );
		level.infect_teamscores[var_0.team]--;
		infc_updateteamscores();

		if ( level.infect_teamscores["allies"] == 0 )
		{
			level.finalkillcam_winner = "axis";
			level thread maps\mp\gametypes\_gamelogic::endgame( "axis", game["strings"]["allies_eliminated"] );
			continue;
		}

		if ( level.infect_teamscores["axis"] == 0 )
		{
			level.finalkillcam_winner = "allies";
			level thread maps\mp\gametypes\_gamelogic::endgame( "allies", game["strings"]["axis_eliminated"] );
		}
	}
}

infc_ondeadevent( var_0 )
{
	return;
}

infc_ontimelimit()
{
	level.finalkillcam_winner = "allies";
	level thread maps\mp\gametypes\_gamelogic::endgame( "allies", game["strings"]["time_limit_reached"] );
}

infc_updateteamscores()
{
	game["teamScores"]["axis"] = level.infect_teamscores["axis"];
	setteamscore( "axis", level.infect_teamscores["axis"] );
	game["teamScores"]["allies"] = level.infect_teamscores["allies"];
	setteamscore( "allies", level.infect_teamscores["allies"] );
}

// ================================================================================================
// custom layer
// ================================================================================================

// survivors: the configured HP (default 100 = stock), belt-and-suspenders: set at spawn and
// spawn (infc_onspawnplayer) and kept topped by this 1 s loop, because the engine's spawn
// internals may run after the callback (the same reason bots.gsc's loop existed)
infc_hp_loop()
{
	level endon( "game_ended" );

	for (;;)
	{
		wait 1;
		var_0 = infc_cfg_survivorhp();

		if ( var_0 < 1 )
			continue;

		foreach ( var_1 in level.players )
		{
			if ( isdefined( var_1 ) && isalive( var_1 ) && var_1.team == "allies" && var_1.maxhealth < var_0 )
			{
				var_1.maxhealth = var_0;
				var_1.health = var_0;
			}

			// the infected's speed, re-asserted: the stock resets movespeedscaler to 1 on spawn,
			// connect and at the end of a stagger
			if ( isdefined( var_1 ) && isalive( var_1 ) && isdefined( var_1.team ) && var_1.team == "axis" )
			{
				var_2 = infc_cfg_zombiespeed();

				if ( var_1.movespeedscaler != var_2 )
				{
					var_1.movespeedscaler = var_2;
					var_1 maps\mp\gametypes\_weapons::updatemovespeedscale();
				}
			}
		}
	}
}

infc_banner()
{
	level endon( "game_ended" );
	maps\mp\_utility::gameflagwait( "prematch_done" );
	iprintlnbold( "^1CUSTOM INFECT^7: knife+throwing knife zombies | " + ( "" + infc_cfg_initial() ) + " starting | " + ( "" + infc_cfg_survivorhp() ) + " HP survivors" );
}

// ================================================================================================
// loadouts - stock setspecialloadouts, with the zombie tables replaced by the proven
// knife + throwing knife loadout (was bots.gsc's bots_infect_zombie_loadout timing hack;
// natively here there is no +3 s race with the draft). Match-rules branches stay stock.
// ================================================================================================

infc_zombie_loadout( var_0 )
{
	// CUSTOM: zombies carry a PISTOL WITH NO AMMO + a throwing knife. A gun-less bot ("none") has
	// no weapon for the AI to reason about and stands still; an empty pistol gives it a real
	// weapon entity (curweap != "none") while can_fire() stays false (clip 0), and the melee
	// branch in bots_aim_think_target() makes it knife its victim. The clip is emptied in
	// infc_onspawnplayer (loadout tables have no "0 rounds" field). scr_infect_custom_zombiegun
	// names the pistol (default iw5_p99), scr_infect_custom_zombieattach an attachment ("none").
	level.infect_loadouts[var_0]["loadoutPrimary"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryAttachment"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryAttachment2"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryBuff"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutPrimaryCamo"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryReticle"] = "none";
	// the pistol goes in the SECONDARY slot: the only slot the stock class menu ever puts a
	// pistol in. In the primary slot giveloadout rejects it and the bot is weaponless (the
	// "stands still, loses weapon" failure recorded in bb963e9)
	level.infect_loadouts[var_0]["loadoutSecondary"] = infc_cfg_zombiegun();
	level.infect_loadouts[var_0]["loadoutSecondaryAttachment"] = infc_cfg_zombieattach();
	level.infect_loadouts[var_0]["loadoutSecondaryAttachment2"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondaryBuff"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutSecondaryCamo"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondaryReticle"] = "none";
	level.infect_loadouts[var_0]["loadoutEquipment"] = "throwingknife_mp";
	level.infect_loadouts[var_0]["loadoutOffhand"] = "none";
	level.infect_loadouts[var_0]["loadoutPerk1"] = "specialty_longersprint";
	level.infect_loadouts[var_0]["loadoutPerk2"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutPerk3"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutDeathstreak"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutJuggernaut"] = 0;
	level.infect_loadouts[var_0]["loadoutStreakType"] = "assault";
	level.infect_loadouts[var_0]["loadoutKillstreak1"] = "none";
	level.infect_loadouts[var_0]["loadoutKillstreak2"] = "none";
	level.infect_loadouts[var_0]["loadoutKillstreak3"] = "none";
}

infc_setspecialloadouts()
{
	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "axis", 0, "class", "inUse" ) )
	{
		level.infect_loadouts["axis"] = maps\mp\_utility::getmatchrulesspecialclass( "axis", 0 );
		level.infect_loadouts["axis"]["loadoutStreakType"] = "assault";
		level.infect_loadouts["axis"]["loadoutKillstreak1"] = "none";
		level.infect_loadouts["axis"]["loadoutKillstreak2"] = "none";
		level.infect_loadouts["axis"]["loadoutKillstreak3"] = "none";
	}
	else
	{
		// CUSTOM: zombies - knife + throwing knife (stock: iw5_fmg9)
		infc_zombie_loadout( "axis" );
	}

	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "axis", 5, "class", "inUse" ) )
	{
		level.infect_loadouts["axis_initial"] = maps\mp\_utility::getmatchrulesspecialclass( "axis", 5 );
		level.infect_loadouts["axis_initial"]["loadoutStreakType"] = "assault";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak1"] = "none";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak2"] = "none";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak3"] = "none";
	}
	else
	{
		// CUSTOM: initial infected use the same zombie loadout (stock: iw5_scar class)
		infc_zombie_loadout( "axis_initial" );
	}

	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "allies", 0, "class", "inUse" ) )
		level.infect_loadouts["allies"] = maps\mp\_utility::getmatchrulesspecialclass( "allies", 0 );
	else
	{
		level.infect_loadouts["allies"]["loadoutPrimary"] = "iw5_spas12";
		level.infect_loadouts["allies"]["loadoutPrimaryAttachment"] = "silencer03";
		level.infect_loadouts["allies"]["loadoutPrimaryAttachment2"] = "none";
		level.infect_loadouts["allies"]["loadoutPrimaryBuff"] = "specialty_longerrange";
		level.infect_loadouts["allies"]["loadoutPrimaryCamo"] = "none";
		level.infect_loadouts["allies"]["loadoutPrimaryReticle"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondary"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryAttachment"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryAttachment2"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryBuff"] = "specialty_null";
		level.infect_loadouts["allies"]["loadoutSecondaryCamo"] = "none";
		level.infect_loadouts["allies"]["loadoutSecondaryReticle"] = "none";
		level.infect_loadouts["allies"]["loadoutEquipment"] = "claymore_mp";
		level.infect_loadouts["allies"]["loadoutOffhand"] = "flash_grenade_mp";
		level.infect_loadouts["allies"]["loadoutPerk1"] = "specialty_scavenger";
		level.infect_loadouts["allies"]["loadoutPerk2"] = "specialty_quickdraw";
		level.infect_loadouts["allies"]["loadoutPerk3"] = "specialty_quieter";
		level.infect_loadouts["allies"]["loadoutDeathstreak"] = "specialty_null";
		level.infect_loadouts["allies"]["loadoutJuggernaut"] = 0;
	}
}
