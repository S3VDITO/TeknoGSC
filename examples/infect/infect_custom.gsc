// infect_custom.gsc - the custom Infected gametype (TeknoGSC).
//
// This is the stock maps/mp/gametypes/infect.gsc (gsc-tool decompile from
// github.com/S3VDITO/iw5-scripts) ported 1:1 into a NEW script - every function keeps its
// stock body, renamed with the infc_ prefix (gsc-tool encodes token-table names like "main"
// as numeric slots; a collision would call the stock function instead). The bridge
// maps/mp/gametypes/infect.gsc keeps the stock names/order and delegates here.
//
// Gameplay = STOCK infect, plus exactly ONE custom layer - the survivor progression, in
// three parts (all defined in this file's custom sections):
//   1. the survivor spawn kit: a random shotgun + the FiveSeven tactical + 2 flash
//      grenades (native offhand clip) + a bouncing betty, per player (dvar-gated);
//   2. three survivor killstreaks (2/6/10 kills): an airdrop marker in action slot 4 ->
//      a care-package crate -> the stock capture machinery applies the kit;
//   3. zombies: knife + throwing knife + a RANDOM EMPTY pistol (the AI melee prop) - the
//      only zombie deviation, always on, no dvar.
// Everything else (speed, HP, draft time, initial infected count, rogue) is STOCK.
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
// Crash infrastructure kept from the previous layers (do not remove):
//   - the draft picks a random SURVIVOR (alive + allies) - stock's level.players pick
//     double-converts bots that sit on axis after a late join / stale balance switch;
//   - our zombie loadout overrides the DSR defaultClasses - the DSR's axis class leaks a
//     throwingknife primary that falls back to iw5_usp45 and drives the bot weapon-select
//     into a garbage index (0x40007, live crash);
//   - the faux-spawn script_model is REUSED across conversions (IW5 never frees spawned
//     entities - a fresh model per conversion leaks entries every death);
//   - NO stock clearkillstreaks() anywhere: clearkillstreaks -> resetadrenaline ->
//     SetPlayerData on a player mid-death corrupted the VM (death on the third conversion,
//     every crash correlated with it).
//
// Ownership (do not blur): gametype rules (teams, score, conversions, win conditions,
// loadouts, HP) live HERE; bot behaviour (hunting, joining, aim, spawn polling) lives in
// bots.gsc and only READS flags this file sets (level.infect_custom_active,
// level.bots_infect_no_teamfix is set by bots.gsc itself).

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

	// CUSTOM (survivor progression): the marker weapon + the crate head icon - precacheitem
	// matches the stock initkillstreakdata precache of the killstreakTable weapon column
	// (_killstreaks.gsc:111-141); the shader is the crate head icon the previous layer
	// shipped live on this install (see its header, :65-67)
	precacheitem( "airdrop_marker_mp" );
	precacheshader( "specialty_carepackage_crate" );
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

	// CUSTOM (survivor progression): the spawn kit + the zombie pistol are PER-PLAYER clones
	// of the team table, built HERE in the gametype that owns the loadouts (the engine reads
	// pers["gamemodeLoadout"] natively, so the container must be built in THIS script's
	// variable tree, not in a helper script's). Before the engine applies the loadout.
	if ( isdefined( self.pers["team"] ) && self.pers["team"] == "allies" )
		infc_loadout_survivor();
	else if ( isdefined( self.pers["team"] ) && self.pers["team"] == "axis" )
	{
		infc_loadout_zombie();
		// covers the ENGINE-driven respawns too: a kill-converted victim respawns via
		// spawnclient/waitandspawnclient with NO conversion-path thread behind him
		self thread infc_empty_zombie_clip();
		// the tactical insertion marker: the stock TI is a PERK (specialty_tacticalinsertion
		// -> settacticalinsertion -> flare_mp offhand + monitortiuse) - grant it post-spawn,
		// unlock-proof (a loadout perk slot would hit the ranked isitemunlocked swap for test
		// clients). Respawn at the placed stick is stock _playerlogic (setspawnpoint).
		self thread infc_zombie_ti();
	}

	// CUSTOM: the class is "gamemode" on EVERY spawn, not just the first one (infc_getspawnpoint
	// only forces it on infect_firstspawn). A class picked in the in-game menu otherwise replaces
	// the gamemode loadout on the next spawn - the observed "spawned with no primary, pistol
	// only": a DSR defaultClasses entry (the knife/pistol axis class) leaked in through the menu.
	self.pers["class"] = "gamemode";
	self.pers["lastClass"] = "";
	self.class = self.pers["class"];
	self.lastclass = self.pers["lastClass"];

	setarchive( "printconsole", "INFECT: spawn " + self.name + " team=" + self.pers["team"] + " primary=" + self.pers["gamemodeLoadout"]["loadoutPrimary"] );

	// CUSTOM (survivor progression): the stock killstreak boxes carry our ladder icons, and a
	// death BEFORE the throw used to wedge the marker forever (the weapon got stripped by the
	// respawn's giveloadout, but nothing re-issued it) - the deferred refresh heals that.
	if ( isdefined( self.pers["team"] ) && self.pers["team"] == "allies" && infc_ks_enabled() )
	{
		self thread infc_ks_hud_setup();
		self thread infc_ks_refresh_deferred();
	}

	if ( self.infect_firstactualspawn )
	{
		self.infect_firstactualspawn = 0;
		level.infect_teamscores["allies"]++;
		infc_updateteamscores();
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
	level.infect_timerdisplay settimer( 8 );
	level.infect_timerdisplay.alpha = 1;
	maps\mp\gametypes\_hostmigration::waitlongdurationwithhostmigrationpause( 8.0 );
	level.infect_timerdisplay.alpha = 0;

	// crash infrastructure (kept): the draft picks a random SURVIVOR (alive + allies), not
	// any player - stock picked from level.players, which double-converts bots on axis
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

	infc_convert_player( var_0 );

	// CUSTOM: extra starting infected (the stock value is ONE - a lone zombie vs ten shotgun
	// survivors reads as "passive bots"; the shipped feel was "2 starting"). scr_infect_custom_initial
	// overrides, 1 restores stock, capped at 4. The converts are staggered 2 s apart - the
	// exact shape the old bots.gsc fallback ran live.
	var_1 = getdvarint( "scr_infect_custom_initial" );

	if ( var_1 < 1 || var_1 > 4 )
		var_1 = 2;

	var_1--;

	while ( var_1 > 0 )
	{
		wait 2.0;

		var_5 = [];

		foreach ( var_3 in level.players )
		{
			if ( isalive( var_3 ) && var_3.team == "allies" && !isdefined( var_3.isinitialinfected ) && !isdefined( var_3.infect_isbeingchosen ) )
				var_5[var_5.size] = var_3;
		}

		if ( var_5.size > 0 )
		{
			infc_convert_player( var_5[randomint( var_5.size )] );
			var_1--;
		}
	}
}

// the stock conversion sequence (the draft tail), reusable for the extra starting infected
infc_convert_player( var_0 )
{
	var_0.infect_isbeingchosen = 1;
	var_0 endon( "disconnect" );

	// CUSTOM (survivor progression): a converted survivor must not carry the marker or the
	// ready queue into the zombie life (the documented foreign-weapon conversion corruption)
	var_0 thread infc_ks_reset();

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
	// crash infrastructure (kept): IW5 never frees spawned entities - reuse the existing
	// faux-spawn model and just move it instead of leaking one per conversion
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
	thread maps\mp\_utility::teamplayercardsplash( "callout_first_mercenary", var_0 );
	maps\mp\_utility::playsoundonplayers( "mp_enemy_obj_captured" );
}

// CUSTOM: the zombie's pistol is a MELEE prop - no rounds, ever (can_fire() == false makes
// the bot knife; a gun-less bot has no weapon entity and stands still). The loadout lands
// AFTER spawnplayer() returns (onspawnplayer runs too early - live-verified), so every path
// that respawns a player as infected threads this right after spawnplayer. Poll briefly for
// giveloadout to land, then zero the clip AND the reserve of every firearm; also strip an
// airdrop marker that slipped through the conversion (a foreign weapon in a zombie's
// inventory is the documented conversion-corruption surface - belt and suspenders on top
// of the killstreak-layer reset wired into every conversion path).
infc_empty_zombie_clip()
{
	self endon( "disconnect" );
	// NOTE: deliberately NO stock clearkillstreaks() here (see the header - SetPlayerData on
	// a player mid-death corrupted the VM; slot-table cosmetics are not worth the stability).

	for ( var_0 = 0; var_0 < 40; var_0++ )
	{
		wait 0.05;
		var_1 = self getweaponslistall();

		if ( !isdefined( var_1 ) || var_1.size == 0 )
			continue;

		foreach ( var_2 in var_1 )
		{
			if ( !isdefined( var_2 ) || var_2 == "" || var_2 == "none" )
				continue;

			// an airdrop marker must not survive the conversion even in the worst case
			if ( var_2 == "airdrop_marker_mp" )
			{
				self takeweapon( var_2 );
				continue;
			}

			// flare_mp is the tactical insertion marker (a PERK weapon) - zeroing its ammo
			// would make the TI unthrowable; it is not a firearm, leave it alone
			if ( var_2 == "flare_mp" )
				continue;

			if ( issubstr( var_2, "knife" ) || issubstr( var_2, "grenade" ) )
				continue;

			if ( self getweaponammoclip( var_2 ) > 0 )
				self setweaponammoclip( var_2, 0 );

			// the RESERVE too - a zeroed clip only makes the bot reload and keep firing
			// (stock uses this exact call: maps/mp/gametypes/oic.gsc:185)
			if ( self getweaponammostock( var_2 ) > 0 )
				self setweaponammostock( var_2, 0 );

			setarchive( "printconsole", "INFECT: zombie " + self.name + " gun=" + var_2 + " clip=" + ( self getweaponammoclip( var_2 ) ) + " stock=" + ( self getweaponammostock( var_2 ) ) );
		}

		return;
	}
}

infc_setinitialtonormalinfected()
{
	level endon( "game_ended" );
	self.isinitialinfected = undefined;

	// CUSTOM (survivor progression): strip the marker/queue on this conversion path too
	self thread infc_ks_reset();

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
	// crash infrastructure (kept): reuse the existing faux-spawn model - see the header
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
}

// the zombie tactical insertion + perk top-ups: grant the stock TI perk post-spawn. The perk
// hands out the flare_mp offhand (the marker) + monitortiuse (stock placement machinery: the
// stick plants where the player stood on valid ground, respawn uses it via setspawnpoint).
// Humans throw it with the offhand-secondary button; bots are planted by bots.gsc's
// bots_infect_ti thread. ALSO: Quickdraw PRO as a manual perk ("_specialty_quickdraw" - the
// underscore pro-naming, the shape "_specialty_blastshield" uses; there is no loadout slot for
// it, and a loadout perk would hit the ranked isitemunlocked swap for test clients).
infc_zombie_ti()
{
	self endon( "disconnect" );
	wait 0.5;

	if ( !maps\mp\_utility::isreallyalive( self ) || !isdefined( self.team ) || self.team != "axis" )
		return;

	if ( !self maps\mp\_utility::_hasperk( "specialty_tacticalinsertion" ) )
		maps\mp\_utility::giveperk( "specialty_tacticalinsertion", 0 );

	if ( !self maps\mp\_utility::_hasperk( "_specialty_quickdraw" ) )
		maps\mp\_utility::giveperk( "_specialty_quickdraw", 0 );
}

infc_onplayerkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 )
{
	// CUSTOM (survivor progression): the ALLIES attacker climbs the ladder (zombies never
	// earn - the gate is inside). Reads counters only in this frame; the rest defers.
	if ( isdefined( var_1 ) && isplayer( var_1 ) && var_1 != self )
		var_1 thread infc_ks_onkill();

	if ( isdefined( var_1 ) && isplayer( var_1 ) && var_1 != self && self.team == "allies" && self.team != var_1.team )
	{
		self.addtoteam = "axis";
		self thread infc_ks_reset();   // CUSTOM: the victim's marker/queue die with the survivor life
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
				if ( var_11.team == "allies" && var_11 != self )
				{
					var_11 thread maps\mp\gametypes\_rank::xpeventpopup( &"SPLASHES_FINAL_ROGUE" );
					maps\mp\gametypes\_gamescore::giveplayerscore( "final_rogue", var_11, undefined, 1 );
					var_11 thread maps\mp\gametypes\_rank::giverankxp( "final_rogue" );
					thread maps\mp\_utility::teamplayercardsplash( "callout_final_rogue", var_11 );
					break;
				}
			}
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
// loadouts - the stock setspecialloadouts shape, with OUR zombie tables (crash infrastructure:
// the DSR defaultClasses override) and the stock allies table. The per-player spawn kits
// (survivor kit / zombie pistol) are applied in infc_onspawnplayer as clones.
// ================================================================================================

// CUSTOM zombie base table: knife-invariant loadout - NO primary (a primary pistol is
// rejected by giveloadout and leaves the bot weaponless - recorded in bb963e9), a pistol
// PLACEHOLDER in the secondary slot (per-player randomized in infc_loadout_zombie), the
// throwing knife, no offhand. scr zombie dvars are gone: the pistol is always random.
infc_zombie_loadout( var_0 )
{
	level.infect_loadouts[var_0]["loadoutPrimary"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryAttachment"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryAttachment2"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryBuff"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutPrimaryCamo"] = "none";
	level.infect_loadouts[var_0]["loadoutPrimaryReticle"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondary"] = "iw5_p99";
	level.infect_loadouts[var_0]["loadoutSecondaryAttachment"] = "none";
	// tactical knife under the pistol (see infc_loadout_zombie - the per-player clone
	// randomizes the pistol and keeps this attachment)
	level.infect_loadouts[var_0]["loadoutSecondaryAttachment2"] = "tactical";
	level.infect_loadouts[var_0]["loadoutSecondaryBuff"] = "specialty_null";
	level.infect_loadouts[var_0]["loadoutSecondaryCamo"] = "none";
	level.infect_loadouts[var_0]["loadoutSecondaryReticle"] = "none";
	level.infect_loadouts[var_0]["loadoutEquipment"] = "throwingknife_mp";
	level.infect_loadouts[var_0]["loadoutOffhand"] = "none";
	level.infect_loadouts[var_0]["loadoutPerk1"] = "specialty_longersprint";
	// stock infect gives zombies quickdraw (its own loadoutPerk2) - we had null'ed it out;
	// the PRO variant is granted post-spawn in infc_zombie_ti (unlock-proof giveperk)
	level.infect_loadouts[var_0]["loadoutPerk2"] = "specialty_quickdraw";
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
		// crash infrastructure (kept): force OUR zombie loadout over the DSR class - the
		// DSR's own axis class leaks a throwingknife primary that falls back to iw5_usp45
		// and drives the bot weapon-select into a garbage index (0x40007, live crash)
		infc_zombie_loadout( "axis" );
	}
	else
	{
		infc_zombie_loadout( "axis" );
	}

	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "axis", 5, "class", "inUse" ) )
	{
		level.infect_loadouts["axis_initial"] = maps\mp\_utility::getmatchrulesspecialclass( "axis", 5 );
		level.infect_loadouts["axis_initial"]["loadoutStreakType"] = "assault";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak1"] = "none";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak2"] = "none";
		level.infect_loadouts["axis_initial"]["loadoutKillstreak3"] = "none";
		// crash infrastructure (kept): same override as above for the initial infected
		infc_zombie_loadout( "axis_initial" );
	}
	else
	{
		infc_zombie_loadout( "axis_initial" );
	}

	if ( isusingmatchrulesdata() && getmatchrulesdata( "defaultClasses", "allies", 0, "class", "inUse" ) )
	{
		// NOTE (stock shape): no loadoutKillstreak slots here or below - the stock ladder on
		// the infect gamemode loadout crashes the engine at the first bot spawn (verified
		// twice). The survivor ladder is the custom killstreak layer (manual markers).
		level.infect_loadouts["allies"] = maps\mp\_utility::getmatchrulesspecialclass( "allies", 0 );
	}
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

// ================================================================================================
// custom layer (1): per-player spawn kits
// ================================================================================================

// the survivor spawn kit: a RANDOM SHOTGUN with xmags in the primary, the FiveSeven tactical
// (xmags) in the secondary, TWO flash grenades natively (the engine gives a flash offhand a
// 2-round clip - _class.gsc:1090-1108) and a bouncing betty. Per-player clone of the team
// table (the container lives in THIS script's variable tree - see the header). Master switch
// scr_infect_custom_streaks (default on): "0" = the stock base table.
infc_loadout_survivor()
{
	if ( getdvar( "scr_infect_custom_streaks" ) == "0" )
		return;

	if ( !isdefined( self.pers["gamemodeLoadout"] ) )
		return;

	var_5 = [];
	var_5[var_5.size] = "iw5_spas12";
	var_5[var_5.size] = "iw5_striker";
	var_5[var_5.size] = "iw5_1887";
	var_5[var_5.size] = "iw5_ksg";

	var_0 = undefined;

	foreach ( var_2, var_1 in self.pers["gamemodeLoadout"] )
		var_0[var_2] = var_1;

	var_0["loadoutPrimary"] = var_5[randomint( var_5.size )];
	var_0["loadoutPrimaryAttachment"] = "xmags";
	var_0["loadoutPrimaryAttachment2"] = "none";
	var_0["loadoutSecondary"] = "iw5_fnfiveseven";
	var_0["loadoutSecondaryAttachment"] = "xmags";
	var_0["loadoutSecondaryAttachment2"] = "tactical";
	var_0["loadoutEquipment"] = "bouncingbetty_mp";
	var_0["loadoutOffhand"] = "flash_grenade_mp";

	self.pers["gamemodeLoadout"] = var_0;
}

// the zombie pistol prop: a RANDOM pistol in the secondary slot (the only slot giveloadout
// accepts a pistol in), attachments none. The clip AND the reserve are zeroed post-spawn by
// infc_empty_zombie_clip (a loadout table cannot express "0 rounds") - the AI melee
// invariant holds on every pistol of the pool (can_fire() == false -> the bot knives).
// Bots' non-firing is enforced upstream by bots_aim's unconditional axis gate
// (bots_aim_can_fire -> false for axis - bots.gsc untouched); the GSC zeroing is best-effort
// and the only defense for HUMAN zombies.
infc_loadout_zombie()
{
	if ( !isdefined( self.pers["gamemodeLoadout"] ) )
		return;

	var_5 = [];
	var_5[var_5.size] = "iw5_p99";
	var_5[var_5.size] = "iw5_usp45";
	var_5[var_5.size] = "iw5_mp412";
	var_5[var_5.size] = "iw5_fnfiveseven";

	var_0 = undefined;

	foreach ( var_2, var_1 in self.pers["gamemodeLoadout"] )
		var_0[var_2] = var_1;

	var_0["loadoutSecondary"] = var_5[randomint( var_5.size )];
	var_0["loadoutSecondaryAttachment"] = "none";
	// the TACTICAL KNIFE under the barrel - the classic infected look (melee swings the knife
	// even with the pistol out); the rounds stay zeroed by infc_empty_zombie_clip
	var_0["loadoutSecondaryAttachment2"] = "tactical";

	self.pers["gamemodeLoadout"] = var_0;
}

// ================================================================================================
// custom layer (2): the survivor killstreak ladder - 3 streaks on OWN kill counters
// (2/6/10, allies-gated), invoked MANUALLY: the marker weapon airdrop_marker_mp lands in
// action slot 4, the player throws it like a grenade, the crate falls where it blew, the
// stock capture machinery (cratesetupforuse + capture thinks) applies the kit. NO stock
// killstreak plumbing is touched: no loadoutKillstreak slots (crash at first bot spawn,
// verified twice), no pers["killstreaks"]/killstreaksState writes, no clearkillstreaks
// (SetPlayerData mid-death corrupts the VM). Bots cannot select slot-4 weapons from GSC
// (switchtoweapon longjmps - loader history 693c3b1), so a BOT gets its crate spawned
// right next to it the moment the streak is ready (the shape the previous layer ran live).
// Dvars (defaults = the shipped state, set them in admin/Server.cfg):
//   scr_infect_custom_streaks   master switch, "0" = the whole layer sleeps      (default 1)
//   scr_infect_custom_ladder    comma-separated kill thresholds                  (default "2,6,10")
// Rungs (ladder index): 0 = KS1 sniper crate (2 kills), 1 = KS2 armor crate (6 kills),
// 2 = KS3 juggernaut crate (10 kills). "0" as a threshold value = that rung is off.
// The crate entity carries a STRING cratetype (the stock capture machinery string-matches
// the field - cratesetupforuse / crateusejuggernautupdater - and the live-verified shape of
// the previous layer did the same); the rung INDEX stays player-side only.
// Crediting (infc_ks_onkill) and the conversion reset (infc_ks_reset) are wired into the
// gametype callbacks in the next phase of this plan - the functions here are complete.
// ================================================================================================

infc_ks_enabled()
{
	return getdvar( "scr_infect_custom_streaks" ) != "0";
}

// ================================================================================================
// CUSTOM: the STOCK killstreak boxes (the bottom-right HUD windows) driven by setplayerdata -
// the exact channel stock initplayerkillstreaks / updatestreakslots write (killstreaksState).
// The stock infect config is all-"none", so the boxes sat EMPTY; we own ONLY the per-slot
// icons and the hasStreak lights, never adrenaline/count/countToNext/numAvailable (the stock
// loop owns those and would fight back):
//   slot 1 = rung 0 (airdrop icon - the marksman crate), slot 2 = rung 1 (deployable_vest -
//   the blast-shield kit), slot 3 = rung 2 (juggernaut).
// The stock use-watcher stays asleep (killstreakindexweapon is never set), so a lit box is a
// pure indicator; the delivery is still our marker (humans) / crate-at-feet (bots).
// Crash discipline: setplayerdata NEVER runs in a kill/conversion frame (the documented VM
// corruption surface is clearkillstreaks -> SetPlayerData mid-death) - only on spawn, or in
// the deferred 0.3 s arms (infc_ks_streak_ready / the deferred resets).
// ================================================================================================

infc_ks_hud_slots()
{
	return "airdrop,deployable_vest,juggernaut";
}

infc_ks_hud_setup()
{
	self endon( "disconnect" );

	var_0 = strtok( infc_ks_hud_slots(), "," );

	for ( var_1 = 0; var_1 < 3; var_1++ )
	{
		self setplayerdata( "killstreaksState", "icons", var_1 + 1, maps\mp\killstreaks\_killstreaks::getkillstreakindex( var_0[var_1] ) );
		self setplayerdata( "killstreaksState", "hasStreak", var_1 + 1, 0 );
	}

	self setplayerdata( "killstreaksState", "hasStreak", 4, 0 );
}

infc_ks_hud_light( var_0 )
{
	self endon( "disconnect" );

	if ( var_0 < 1 || var_0 > 3 )
		return;

	self setplayerdata( "killstreaksState", "hasStreak", var_0, 1 );
}

infc_ks_hud_dim( var_0 )
{
	self endon( "disconnect" );

	if ( var_0 < 1 || var_0 > 3 )
		return;

	self setplayerdata( "killstreaksState", "hasStreak", var_0, 0 );
}

// conversion/death frames must not write player data - 0.3 s out, then zero the lights
infc_ks_hud_reset_deferred()
{
	self endon( "disconnect" );
	wait 0.3;

	for ( var_0 = 1; var_0 < 4; var_0++ )
		self setplayerdata( "killstreaksState", "hasStreak", var_0, 0 );
}

infc_ks_cfg_ladder()
{
	var_0 = getdvar( "scr_infect_custom_ladder" );

	if ( var_0 == "" )
		var_0 = "2,6,10";

	var_1 = [];

	foreach ( var_3 in strtok( var_0, "," ) )
		var_1[var_1.size] = int( var_3 );

	return var_1;
}

// the crate id the stock machinery string-matches (player-side rung -> entity field)
infc_ks_kitname( var_0 )
{
	if ( var_0 == 0 )
		return "infc_marksman";

	if ( var_0 == 1 )
		return "infc_armor";

	if ( var_0 == 2 )
		return "infc_jugg";

	return "";
}

// the ALLIES attacker climbs the ladder (a zombie must never earn a streak). Runs in the
// kill-callback frame: reads counters only; everything else is deferred (0.3 s discipline).
infc_ks_onkill()
{
	self endon( "disconnect" );

	if ( !isdefined( self.team ) || self.team != "allies" || !infc_ks_enabled() )
		return;

	var_3 = infc_ks_cfg_ladder();

	for ( var_1 = 0; var_1 < var_3.size; var_1++ )
	{
		if ( var_3[var_1] <= 0 )
			continue;

		if ( isdefined( self.infc_ks_ready[var_1] ) || self.kills < var_3[var_1] )
			continue;

		self.infc_ks_ready[var_1] = 1;
		setarchive( "printconsole", "INFECT-KS: " + self.name + " rung " + var_1 + " ready at " + self.kills + " kills" );
		self thread infc_ks_streak_ready( var_1 );
	}
}

// the reward is issued OUT of the kill-callback frame (0.3 s): weapon/class work in the
// middle of the onplayerkilled notify corrupts the engine's single VM frame (0x4DECA6)
infc_ks_streak_ready( var_0 )
{
	self endon( "disconnect" );
	wait 0.3;

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	if ( !isdefined( self.infc_ks_ready[var_0] ) )
		return;   // a conversion reset wiped it while we slept

	// the stock box lights while the streak is held/queued (setplayerdata is spawn/deferred-
	// frame safe; this thread IS the deferred arm)
	self thread infc_ks_hud_light( var_0 + 1 );

	// bots cannot hold +use on a crate (infect has no objective thinker to teach the hold):
	// crates landed and starved - nobody ever captured one. Apply the kit DIRECTLY.
	if ( issubstr( self.name, "bot" ) )
	{
		self.infc_ks_ready[var_0] = undefined;
		self thread infc_ks_kit_deferred( var_0 );
		return;
	}

	// humans: one marker in the inventory at a time - further ready streaks wait in the
	// queue until the current crate resolves (infc_ks_refresh_marker re-issues)
	if ( isdefined( self.infc_ks_marker_streak ) )
		return;

	infc_ks_issue_marker( var_0 );
}

infc_ks_issue_marker( var_0 )
{
	self notify( "infc_ks_marker_done" );   // kill a stale watch from an earlier marker
	self.infc_ks_marker_streak = var_0;
	self.infc_ks_marker_thrown = undefined;

	maps\mp\_utility::_giveweapon( "airdrop_marker_mp" );
	maps\mp\_utility::_setactionslot( 4, "weapon", "airdrop_marker_mp" );
	setarchive( "printconsole", "INFECT-KS: " + self.name + " marker issued (rung " + var_0 + ")" );
	self iprintlnbold( "^2Airdrop ready^7 - throw the marker!" );
	self thread infc_ks_marker_watch( var_0 );
}

// the throw: the marker is a grenade-type weapon, "grenade_fire" carries (grenade, weapon)
// - the same notify the stock airdrop watcher rides (_airdrop.gsc watchairdropmarker)
infc_ks_marker_watch( var_0 )
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "infc_ks_marker_done" );

	for ( ;; )
	{
		self waittill( "grenade_fire", var_1, var_2 );

		if ( !isdefined( var_2 ) || var_2 != "airdrop_marker_mp" )
			continue;

		self.infc_ks_ready[var_0] = undefined;
		self.infc_ks_marker_thrown = 1;
		setarchive( "printconsole", "INFECT-KS: " + self.name + " marker thrown (rung " + var_0 + ")" );
		self thread infc_ks_hud_dim( var_0 + 1 );
		var_1.owner = self;
		// stock parity: a marker stuck on geometry detonates instead of vanishing
		// (_airdrop.gsc airdropdetonateonstuck) - otherwise "explode" never fires and the
		// pending-marker queue would wedge for the round
		var_1 thread maps\mp\killstreaks\_airdrop::airdropdetonateonstuck();
		var_1 thread infc_ks_marker_detonate( self, var_0 );
		return;
	}
}

// the crate falls where the marker blew (the C# original - not near the killer). Runs on
// the grenade entity, so the spawn is threaded onto level (the grenade is deleted right
// after it blows).
infc_ks_marker_detonate( var_1, var_0 )
{
	self endon( "death" );
	self waittill( "explode", var_2 );
	setarchive( "printconsole", "INFECT-KS: marker exploded - crate inbound" );

	if ( !isdefined( var_1 ) || !isplayer( var_1 ) )
		return;

	level thread infc_ks_spawn_crate( var_2, var_1, var_0 );
}

// guarded takeweapon: scans the inventory first (a takeweapon on a weapon the player does
// not hold is the same longjmp class as the documented switchtoweapon inventory miss)
infc_ks_take_weapon( var_0 )
{
	var_1 = self getweaponslistall();

	if ( !isdefined( var_1 ) )
		return;

	foreach ( var_3 in var_1 )
	{
		if ( var_3 == var_0 )
		{
			self takeweapon( var_0 );
			return;
		}
	}
}

// guarded has-weapon scan (the file carries no includes; same shape as infc_ks_take_weapon)
infc_ks_has_weapon( var_0 )
{
	var_1 = self getweaponslistall();

	if ( !isdefined( var_1 ) )
		return 0;

	foreach ( var_3 in var_1 )
	{
		if ( var_3 == var_0 )
			return 1;
	}

	return 0;
}

// conversion reset (wired into every conversion path in the next phase): strip the whole
// progression - the marker weapon, the slot, the ready queue, the pending crate index
infc_ks_reset()
{
	self notify( "infc_ks_marker_done" );
	self.infc_ks_ready = undefined;
	self.infc_ks_marker_streak = undefined;
	self.infc_ks_marker_thrown = undefined;
	self thread infc_ks_take_weapon( "airdrop_marker_mp" );
	maps\mp\_utility::_setactionslot( 4, "" );
	self thread infc_ks_hud_reset_deferred();   // NEVER setplayerdata in this frame - deferred
}

// re-issues the marker after a crate resolved (and after any giveloadout - the class
// applier clears action slot 4 and takes non-loadout weapons on every application)
infc_ks_refresh_marker()
{
	self endon( "disconnect" );

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	if ( isdefined( self.infc_ks_marker_streak ) )
	{
		// self-heal: a kit applied concurrently (giveloadout) may have stripped the marker
		// weapon and slot 4 AFTER this marker was issued but BEFORE it was thrown - re-arm.
		// A thrown marker (crate airborne) is NOT re-armed: the throw already consumed it.
		if ( !isdefined( self.infc_ks_marker_thrown ) && !infc_ks_has_weapon( "airdrop_marker_mp" ) )
		{
			maps\mp\_utility::_giveweapon( "airdrop_marker_mp" );
			maps\mp\_utility::_setactionslot( 4, "weapon", "airdrop_marker_mp" );
		}

		return;   // a crate is still out for the current marker
	}

	var_1 = infc_ks_cfg_ladder();

	for ( var_0 = 0; var_0 < var_1.size; var_0++ )
	{
		if ( isdefined( self.infc_ks_ready[var_0] ) )
		{
			infc_ks_issue_marker( var_0 );
			return;
		}
	}

	// nothing ready: make sure no marker/slot 4 residue remains
	self thread infc_ks_take_weapon( "airdrop_marker_mp" );
	maps\mp\_utility::_setactionslot( 4, "" );
}

// deferred refresh for resolve paths that run inside a notify frame (the crate "captured"
// waittill): marker weapon work must land 0.3 s out of the frame, re-checked
infc_ks_refresh_deferred()
{
	self endon( "disconnect" );
	wait 0.3;

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	self thread infc_ks_refresh_marker();
}

// air height: the map's airstrikeheight entity (what the stock getflyheightoffset reads),
// fallback = 850 (the stock no-entity fallback)
infc_ks_airheight()
{
	if ( !isdefined( level.infc_ks_airheight ) )
	{
		var_0 = getent( "airstrikeheight", "targetname" );
		level.infc_ks_airheight = 850;

		if ( isdefined( var_0 ) )
			level.infc_ks_airheight = var_0.origin[2];
	}

	return level.infc_ks_airheight;
}

// the crate: the shape the previous layer ran live (script_model + the map's crate
// collision + a physics fall; landing = origin stability <= 30 s), then the STOCK capture
// contract. Runs on the level thread (called with "level thread" - no self usage inside).
infc_ks_spawn_crate( var_0, var_1, var_2 )
{
	var_4 = "?";

	if ( isdefined( var_1 ) && isplayer( var_1 ) )
		var_4 = var_1.name;

	setarchive( "printconsole", "INFECT-KS: crate spawn requested (rung " + var_2 + ", owner " + var_4 + ")" );

	// stock _airdrop::init() sets this from the map's care_package brush - but it only runs
	// when a STOCK airdrop streak is used, which never happens in this gamemode. Same lookup
	// (getentarray care_package -> its target brush), done lazily on our first crate.
	if ( !isdefined( level.airdropcratecollision ) )
	{
		var_5 = getentarray( "care_package", "targetname" );

		if ( isdefined( var_5 ) && var_5.size > 0 && isdefined( var_5[0].target ) )
			level.airdropcratecollision = getent( var_5[0].target, "targetname" );
	}

	if ( !isdefined( level.airdropcratecollision ) )
	{
		setarchive( "printconsole", "INFECT-KS: no airdropcratecollision on this map - crate skipped" );

		// do not wedge the owner's pending-marker queue on a map without the collision brush
		if ( isdefined( var_1 ) && isplayer( var_1 ) && isdefined( var_1.infc_ks_marker_streak ) && var_1.infc_ks_marker_streak == var_2 )
		{
			var_1.infc_ks_marker_streak = undefined;
			var_1.infc_ks_marker_thrown = undefined;
			var_1 thread infc_ks_refresh_deferred();
		}

		return;
	}

	// the owner can disconnect during the marker flight or the crate fall (stock
	// dropthecrate guards the same surface with owner endon("disconnect"))
	if ( !isdefined( var_1 ) || !isplayer( var_1 ) )
		return;

	var_3 = spawn( "script_model", ( var_0[0], var_0[1], infc_ks_airheight() ) );
	var_3 setmodel( "com_plasticcase_friendly" );
	var_3.targetname = "care_package";
	var_3.team = var_1.team;
	var_3.owner = var_1;
	var_3.cratetype = infc_ks_kitname( var_2 );   // STRING - the stock capture machinery string-matches it
	var_3 clonebrushmodeltoscriptmodel( level.airdropcratecollision );
	var_3 physicslaunchserver( ( 0.0, 0.0, 0.0 ), ( 0.0, 0.0, 0.0 ) );

	// landing: the origin stops moving
	var_4 = var_3.origin;

	for ( var_5 = 0; var_5 < 60; var_5++ )
	{
		wait 0.5;

		if ( !isdefined( var_3 ) )
			return;

		if ( distance( var_3.origin, var_4 ) < 5 )
			break;

		var_4 = var_3.origin;
	}

	if ( !isdefined( var_3 ) )
		return;

	setarchive( "printconsole", "INFECT-KS: crate landed - hold USE to capture" );
	var_3 thread infc_ks_crate_waitcapture( var_2, var_1 );
}

// the stock capture contract on our crate: hint + use holds; owner 0.5 s, others 3 s.
// var_0 = the ladder rung; var_1 = the crate OWNER (NOT the capturer - the capturer
// arrives as the "captured" payload var_3 below). A zombie looting the crate wastes it
// (denial) - kits are survivors-only.
infc_ks_crate_waitcapture( var_0, var_1 )
{
	self endon( "death" );

	var_2 = game["strings"]["ammo_hint"];

	if ( var_0 == 0 )
		var_2 = game["strings"]["heli_sniper_hint"];
	else if ( var_0 == 1 )
		var_2 = game["strings"]["light_armor_hint"];
	else if ( var_0 == 2 )
		var_2 = game["strings"]["juggernaut_hint"];

	self maps\mp\killstreaks\_airdrop::cratesetupforuse( var_2, "all", "specialty_carepackage_crate" );
	self thread maps\mp\killstreaks\_airdrop::crateothercapturethink();
	self thread maps\mp\killstreaks\_airdrop::crateownercapturethink();
	self thread infc_ks_crate_timeout();

	for ( ;; )
	{
		self waittill( "captured", var_3 );

		if ( isdefined( var_3 ) && isplayer( var_3 ) )
		{
			var_3 playlocalsound( "ammo_crate_use" );
			setarchive( "printconsole", "INFECT-KS: crate captured by " + var_3.name );

			if ( isdefined( var_3.team ) && var_3.team == "allies" )
				var_3 thread infc_ks_kit_deferred( var_0 );

			// the OWNER's queued marker resolved (whether he captured it himself or not) -
			// deferred: the refresh hands out a weapon, which must not run in this frame
			if ( isdefined( var_1 ) && isplayer( var_1 ) && isdefined( var_1.infc_ks_marker_streak ) && var_1.infc_ks_marker_streak == var_0 )
			{
				var_1.infc_ks_marker_streak = undefined;
				var_1.infc_ks_marker_thrown = undefined;
				var_1 thread infc_ks_refresh_deferred();
			}
		}

		self maps\mp\killstreaks\_airdrop::deletecrate();
		return;
	}
}

// safety: an uncaptured crate goes away after a minute - the owner's queued slot frees up
infc_ks_crate_timeout()
{
	self endon( "death" );
	wait 60;

	if ( !isdefined( self ) )
		return;

	if ( isdefined( self.owner ) && isplayer( self.owner ) && isdefined( self.owner.infc_ks_marker_streak ) && infc_ks_kitname( self.owner.infc_ks_marker_streak ) == self.cratetype )
	{
		self.owner.infc_ks_marker_streak = undefined;
		self.owner.infc_ks_marker_thrown = undefined;
		self.owner thread infc_ks_refresh_deferred();
	}

	self maps\mp\killstreaks\_airdrop::deletecrate();
}

// the kit is applied OUT of the capture notify (0.3 s), re-checking life/team - the same
// discipline as every reward in this gamemode
infc_ks_kit_deferred( var_0 )
{
	self endon( "disconnect" );
	wait 0.3;

	if ( !infc_ks_enabled() || !maps\mp\_utility::isreallyalive( self ) || self.team != "allies" )
		return;

	// called synchronously so the tail refresh below always runs AFTER the kit's
	// giveloadout (the kit functions carry their own endon(death) guards)
	if ( var_0 == 0 )
		infc_ks_kit_sniper();
	else if ( var_0 == 1 )
		infc_ks_kit_armor();
	else if ( var_0 == 2 )
		infc_ks_kit_jugg();

	self thread infc_ks_refresh_marker();
}

// ---- the kits: loadout tables through the stock class applier (never raw giveweapon) ----

infc_ks_clone_loadout()
{
	var_0 = undefined;

	if ( isdefined( self.pers["gamemodeLoadout"] ) )
	{
		foreach ( var_2, var_1 in self.pers["gamemodeLoadout"] )
			var_0[var_2] = var_1;
	}

	return var_0;
}

infc_ks_apply_kit( var_0 )
{
	self.pers["gamemodeLoadout"] = var_0;
	self maps\mp\gametypes\_class::giveloadout( self.team, "gamemode" );
}

infc_ks_pick( var_0 )
{
	if ( !isdefined( var_0 ) || var_0.size == 0 )
		return "";

	return var_0[randomint( var_0.size )];
}

infc_ks_splash( var_0 )
{
	self playlocalsound( "earn_perk" );
	iprintlnbold( "^8" + self.name + "^7 " + var_0 + "^7!" );
}

// KS1 (2 kills): a random sniper + claymore + flash; the FiveSeven stays in the secondary
infc_ks_kit_sniper()
{
	self endon( "disconnect" );
	self endon( "death" );

	var_4 = [];
	var_4[var_4.size] = "iw5_msr";
	var_4[var_4.size] = "iw5_l96a1";
	var_4[var_4.size] = "iw5_dragunov";
	var_4[var_4.size] = "iw5_mk14";

	var_0 = infc_ks_clone_loadout();

	var_0["loadoutPrimary"] = infc_ks_pick( var_4 );
	var_0["loadoutPrimaryAttachment"] = "vzscope";   // buildweaponname -> <weapon>scopevz
	var_0["loadoutPrimaryAttachment2"] = "none";
	var_0["loadoutPrimaryReticle"] = "none";
	var_0["loadoutSecondary"] = "iw5_fnfiveseven";
	var_0["loadoutSecondaryAttachment"] = "xmags";
	var_0["loadoutSecondaryAttachment2"] = "tactical";
	var_0["loadoutEquipment"] = "claymore_mp";
	var_0["loadoutOffhand"] = "flash_grenade_mp";
	var_0["loadoutPerk1"] = "specialty_autospot";
	var_0["loadoutPerk2"] = "specialty_holdbreath";
	var_0["loadoutPerk3"] = "specialty_longerrange";

	infc_ks_apply_kit( var_0 );
	infc_ks_splash( "got the Marksman kit" );
}

// KS2 (6 kills): the stock light armor + trophy (offhand = the perk slot, _class.gsc
// isvalidoffhand) + semtex (equipment = the only slot that accepts it, isvalidequipment);
// the current primary is kept (the clone's weapon slots stay untouched)
infc_ks_kit_armor()
{
	self endon( "disconnect" );
	self endon( "death" );

	var_0 = infc_ks_clone_loadout();

	var_0["loadoutEquipment"] = "semtex_mp";
	var_0["loadoutOffhand"] = "trophy_mp";
	var_0["loadoutPerk1"] = "_specialty_blastshield";
	var_0["loadoutPerk2"] = "specialty_stun_resistance";
	var_0["loadoutPerk3"] = "specialty_marksman";

	infc_ks_apply_kit( var_0 );
	maps\mp\perks\_perkfunctions::givelightarmor();
	infc_ks_splash( "got the Blast Shield kit" );
}

// KS3 (10 kills): the stock juggernaut (model/HP/overlay/juggremover) + a random LMG
// (NOT the stock iw5_m60jugg) + the recon portable radar
infc_ks_kit_jugg()
{
	self endon( "disconnect" );
	self endon( "death" );

	if ( self maps\mp\_utility::isjuggernaut() )
		return;

	self maps\mp\killstreaks\_juggernaut::givejuggernaut( "juggernaut" );
	self thread infc_ks_jugg_loadout();
	infc_ks_splash( "became the Juggernaut" );
}

// the post-swap: the jugg class gun -> a random LMG with grip+reflex, plus the recon radar
// (the physical radar entity of the recon branch + the portable radar perk). Deferred past
// givejuggernaut's own 0.05 wait so we never fight the class application mid-flight.
infc_ks_jugg_loadout()
{
	self endon( "disconnect" );
	self endon( "death" );
	wait 0.3;

	if ( !maps\mp\_utility::isreallyalive( self ) || !self maps\mp\_utility::isjuggernaut() )
		return;

	var_4 = [];
	var_4[var_4.size] = "iw5_m60";
	var_4[var_4.size] = "iw5_mk46";
	var_4[var_4.size] = "iw5_pecheneg";
	var_4[var_4.size] = "iw5_sa80";
	var_4[var_4.size] = "iw5_mg36";

	var_0 = infc_ks_pick( var_4 );
	var_1 = maps\mp\gametypes\_class::buildweaponname( var_0, "grip", "reflex", "none", "none" );
	self thread infc_ks_take_weapon( "iw5_m60jugg_mp" );
	maps\mp\_utility::_giveweapon( var_1 );
	self switchtoweapon( var_1 );

	// the recon radar: the physical blip source (juggremover deletes it via personalradar
	// on lost_juggernaut/death) + the perk the recon class carries in its equipment slot
	var_2 = spawn( "script_model", self.origin );
	var_2.team = self.team;
	var_2 makeportableradar( self );
	self.personalradar = var_2;
	self thread maps\mp\killstreaks\_juggernaut::radarmover( var_2 );
	maps\mp\_utility::giveperk( "specialty_portable_radar", 0 );   // 2-arg stock call shape
}
