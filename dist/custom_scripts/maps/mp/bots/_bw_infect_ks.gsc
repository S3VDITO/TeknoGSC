// _bw_infect_ks.gsc - the InfectedServer gameplay port (github.com/S3VDITO/InfectedServer),
// layered on top of _bw_infect (the level-field wrap of the stock infect gametype).
//
// The C# plugin delivered rewards through stock killstreak slots (SetPlayerData
// killstreaksState) - that mechanism is the 0x4DECA6 crash class on this build (rejected
// forever, verified twice). The GAMEPLAY is ported 1:1, the DELIVERY is native:
//   - kill ladder on OWN counters (kills without dying, reset on death/conversion), for
//     SURVIVORS only: 1 bomber crate run (marker-invoked for humans - the stock airdrop
//     marker UX with the activation re-routed to our jet craterun), 5 ammo crate, 9 vest
//     (200 hp), 18 jugg (500/2000), 30 ac130 (the C# cannons-on-foot style)
//   - the earned streaks ACCUMULATE in a FIFO queue per survivor: each rank pushes a
//     charge (1 bomber jet, 5 sniper crate, 9 vest, 18 juggernaut C130 crate, 30 the
//     STOCK AC130 ride), the player holds ONE airdrop marker for the queue HEAD and
//     throws it to call the next one in sequence
//   - an INFECTED grabbing any survivor crate detonates it (the stock trapcratethink /
//     detonatetrap: suitcase bomb, the lock beat, radiusdamage credited to the crate owner)
//   - the JUGGERNAUT crate = the C# Juggernaut case: 500/2000 armor + anticamp + the
//     random LMG kit + the ORIGINAL specialist bonus (all perks + PRO upgrades via the
//     perktable, the perk icons into the streak slots, hasStreak 4 + isSpecialist true =
//     the stock specialist HUD) + the jugg radar perk
//   - the human spawn grays the upcoming ladder tiers into the streak slots (the C#
//     HumanStartPack display)
//   - zombie spawn: move speed 1.35, 65 hp, a random tactical-knife pistol (the melee
//     prop, ammo zeroed), the throwing knife, the Tactical Insertion perk, one stinger
//     rocket (native engine lock hits the stock aircraft)
//   - human spawn: the C# start pack (random shotgun + FiveSeven xmags tactical)
//   - anticamp watcher on juggs (7.5s / 384 units / RadiusDamage 100 or 20 by hp)
// All stock reach-ins run through _bw_stock_local - zero far-calls. Builtins stay bare.
// Rollback: remove the infx_ks_init thread from _tekno_entry.gsc.

// ================================================================================================
// init - threaded from _tekno_entry::start() (the one-shot guard bots_init_calls lives there)
// ================================================================================================
infx_ks_init()
{
	// the MIG-29 is not in the stock airstrike precache list - precache it during the load
	// phase (the same phase the stock airstrike init precaches its own models in)
	precachemodel( "vehicle_mig29_desert" );

	setarchive( "printconsole", "INFECT KS: InfectedServer layer active (ladder 1/5/9/18/30)" );
	level thread infx_ks_override_streakfuncs();

	// register OUR crate types in the stock cratetypes/cratefuncs dispatch: the marker
	// throw -> doflyby -> dropthecrate -> physics_finished -> [[cratefuncs]] -> our applies
	while ( !isdefined( level.cratetypes ) || !isdefined( level.killstreakfuncs[ "helicopter" ] ) )
	{
		wait 0.05;
	}

	maps\mp\bots\_bw_stock_local::addcratetype( "infect_sniper", "sniper", 1, ::infx_sniper_cratethink );
	level.cratemaxval[ "infect_sniper" ] = 1;
	maps\mp\bots\_bw_stock_local::addcratetype( "infect_vest", "vest", 1, ::infx_vest_cratethink );
	level.cratemaxval[ "infect_vest" ] = 1;
	maps\mp\bots\_bw_stock_local::addcratetype( "infect_juggernaut", "jugg", 1, ::infx_jugg_cratethink );
	level.cratemaxval[ "infect_juggernaut" ] = 1;

	// THE FULL-STOCK AIRDROPS (the user directive): the stock killstreak system delivers
	// (the stock marker + the stock heli/C130 + the stock use machinery - no re-routes,
	// no custom watches), OUR crate is the content: the assault table WIPED and
	// re-registered with our unified think (the content dispatch by the earner's pending
	// earn), the juggernaut table wiped to our jugg kit think (the stock C130 delivers it)
	level.cratetypes[ "airdrop_assault" ] = [];
	maps\mp\bots\_bw_stock_local::addcratetype( "airdrop_assault", "supply", 1, ::infx_unified_cratethink );
	level.cratemaxval[ "airdrop_assault" ] = 1;
	level.cratetypes[ "airdrop_juggernaut" ] = [];
	maps\mp\bots\_bw_stock_local::addcratetype( "airdrop_juggernaut", "jugg", 1, ::infx_jugg_cratethink );
	level.cratemaxval[ "airdrop_juggernaut" ] = 1;

	// the custom streak HUD shaders (OUR OWN hud - the killstreaksState writes are the
	// VM-corruption class, so the queue is drawn with client hud elems instead)
	precacheshader( "dpad_killstreak_carepackage" );
	precacheshader( "dpad_killstreak_deployable_vest" );
	precacheshader( "dpad_killstreak_airdrop_juggernaut" );
	precacheshader( "dpad_killstreak_ac130" );
	precacheshader( "white" );
	precacheshader( "progress_bar_fill" );
	precacheshader( "progress_bar_bg" );

	// dvar-gated synthetic test of the bomber-marker activation glue (the mapedit_selftest
	// pattern): +set infx_selftest 1 -> a fake marker entity notifies "explode" into
	// infx_bomber_marker_activate - the new glue runs end-to-end (owner checks -> jet
	// craterun -> crate lands)
	if ( getdvarint( "infx_selftest" ) > 0 )
	{
		setarchive( "printconsole", "INFECT SELFTEST: armed (T+25 marker, T+30 trap)" );
		level thread infx_bomber_marker_selftest();
		level thread infx_streak_table_probe();
	}
}

// the stock killstreak dispatcher table: re-route the helicopter handler to OUR bomber run
// (the stock patrol gunship usehelicopter is NOT the InfectedServer gameplay and its
// localized closure carried the ghost surface - the whole 91-function pull is gone).
// Stock init threads async - wait for the table, then re-route.
infx_ks_override_streakfuncs()
{
	while ( !isdefined( level.killstreakfuncs ) || !isdefined( level.killstreakfuncs[ "helicopter" ] ) )
	{
		wait 0.05;
	}

	level.killstreakfuncs[ "helicopter" ] = ::infx_ks_cobra_use;

	setarchive( "printconsole", "INFECT KS: killstreakfuncs[helicopter] re-routed to the bomber crate run" );
}

// the stock dispatch shape: called ON the player with the weapon name
infx_ks_cobra_use( var_0 )
{
	self thread infx_jet_craterun( self.origin, "infect_ammo" );
}

// ================================================================================================
// the spawn team kit - called from _bw_infect::infx_onspawnplayer after the stock spawn body
// ================================================================================================
infx_spawn_team_kit()
{
	if ( !isdefined( self.pers["team"] ) )
	{
		return;
	}

	// the watch threads die on "game_ended" (the round end) - re-arm on the next spawn,
	// otherwise the held-marker throws do nothing after a round restart
	self.infx_watches_armed = undefined;

	if ( self.pers["team"] == "axis" )
	{
		// C# zombie: speed 1.35, 65 hp, one stinger rocket for AA counterplay, and the
		// viewbob-zero sprint dvar from the C# OnPlayerSpawned axis branch
		self setmovespeedscale( 1.35 );
		self.maxhealth = 65;
		self.health = 65;
		self setclientdvar( "bg_viewBobAmplitudeSprinting", "0 0" );

		// the stock GHILLIE model: setplayermodels() fills game[team_model]["GHILLIE"] with
		// the mptype main fn for the map's environment at init (setghilliemodels, dome =
		// desert). Applied DELAYED: the stock spawn assigns the default model by the loadout
		// primary right after onspawnplayer (playermodelforweapon from _class) - an inline
		// call here gets overwritten (the same order problem the loadout had)
		self thread infx_zombie_ghillie();

		// the zombie LOADOUT (v0.6.0 recipe): NO primary (a primary pistol is rejected by
		// giveloadout = weaponless bot, bb963e9), a random pistol with the TACTICAL KNIFE as
		// the secondary (the zombie melee), the throwing knife. Overwritten BEFORE the stock
		// giveloadout applies - it reads pers[gamemodeLoadout] right after onspawnplayer.
		pistols[ 0 ] = "iw5_p99";
		pistols[ 1 ] = "iw5_usp45";
		pistols[ 2 ] = "iw5_mp412";
		pistols[ 3 ] = "iw5_fnfiveseven";

		zload[ "loadoutPrimary" ] = "none";
		zload[ "loadoutPrimaryAttachment" ] = "none";
		zload[ "loadoutPrimaryAttachment2" ] = "none";
		zload[ "loadoutPrimaryBuff" ] = "specialty_null";
		zload[ "loadoutPrimaryCamo" ] = "none";
		zload[ "loadoutPrimaryReticle" ] = "none";
		zload[ "loadoutSecondary" ] = pistols[ randomint( pistols.size ) ];
		zload[ "loadoutSecondaryAttachment" ] = "none";
		zload[ "loadoutSecondaryAttachment2" ] = "tactical";
		zload[ "loadoutSecondaryBuff" ] = "specialty_null";
		zload[ "loadoutSecondaryCamo" ] = "none";
		zload[ "loadoutSecondaryReticle" ] = "none";
		zload[ "loadoutEquipment" ] = "throwingknife_mp";
		zload[ "loadoutOffhand" ] = "none";
		zload[ "loadoutPerk1" ] = "specialty_longersprint";
		zload[ "loadoutPerk2" ] = "specialty_quickdraw";
		zload[ "loadoutPerk3" ] = "specialty_null";
		zload[ "loadoutDeathstreak" ] = "specialty_null";
		zload[ "loadoutJuggernaut" ] = 0;
		zload[ "loadoutStreakType" ] = "assault";
		zload[ "loadoutKillstreak1" ] = "none";
		zload[ "loadoutKillstreak2" ] = "none";
		zload[ "loadoutKillstreak3" ] = "none";
		self.pers[ "gamemodeLoadout" ] = zload;

		self maps\mp\bots\_bw_stock_local::_giveweapon( "stinger_mp" );
		self setweaponammostock( "stinger_mp", 1 );
		self setweaponammoclip( "stinger_mp", 1 );

		// the tactical insertion marker + the quickdraw PRO (unlock-proof giveperk, the
		// loadout perk slot would hit the ranked isitemunlocked swap for test clients)
		self thread infx_zombie_ti();
	}
	else
	{
		// C# HumanStartPack: a random shotgun + FiveSeven xmags tactical. THE ZLOAD TRICK:
		// onspawnplayer runs BEFORE the stock giveloadout, so direct takeweapon/giveweapon
		// here gets WIPED by the loadout landing right after (the live bug: only the class
		// equipment survived). We rewrite pers[gamemodeLoadout] instead - the class perks
		// stay, the guns come from the loadout itself.
		shotguns[ 0 ] = "iw5_spas12";
		shotguns[ 1 ] = "iw5_striker";
		shotguns[ 2 ] = "iw5_1887";
		shotguns[ 3 ] = "iw5_ksg";
		shotgun = shotguns[ randomint( shotguns.size ) ];

		sload = self.pers[ "gamemodeLoadout" ];

		if ( !isdefined( sload ) )
		{
			sload = [];
		}

		sload[ "loadoutPrimary" ] = shotgun;
		sload[ "loadoutPrimaryAttachment" ] = "none";
		sload[ "loadoutPrimaryAttachment2" ] = "none";
		sload[ "loadoutPrimaryBuff" ] = "specialty_null";
		sload[ "loadoutPrimaryCamo" ] = "none";
		sload[ "loadoutPrimaryReticle" ] = "none";
		sload[ "loadoutSecondary" ] = "iw5_fnfiveseven";
		sload[ "loadoutSecondaryAttachment" ] = "xmags";
		sload[ "loadoutSecondaryAttachment2" ] = "tactical";
		sload[ "loadoutSecondaryBuff" ] = "specialty_null";
		sload[ "loadoutSecondaryCamo" ] = "none";
		sload[ "loadoutSecondaryReticle" ] = "none";
		// THE KILLSTREAK LOADOUT (the user directive): our ladder tiers ARE the player's
		// chosen killstreaks - the stock spawn init paints the HUD slots with them natively
		// and the ladder grants go through the stock EARNED path of givekillstreak
		sload[ "loadoutKillstreak1" ] = "airdrop_assault";
		sload[ "loadoutKillstreak2" ] = "deployable_vest";
		sload[ "loadoutKillstreak3" ] = "airdrop_juggernaut";
		sload[ "loadoutStreakType" ] = "assault";
		self.pers[ "gamemodeLoadout" ] = sload;

		// the custom streak HUD: created once per human (the queue repaints it on push/pop)
		// the C#-timing killstreaksState setup (0.25s post-spawn, humans only)
		// the stock pers init FIRST - the ladder grants need pers["killstreaks"] to exist
		self thread maps\mp\bots\_bw_infect_ks::infx_ensure_pers();
		self thread maps\mp\bots\_bw_infect_ks::infx_hud_startpack();

		// the equipment top-up runs AFTER the loadout lands (a direct give here would be
		// wiped with everything else); the betty only if the loadout did not provide it
		self thread infx_survivor_equipment();

		// the round-restart leak: a survivor carrying the juggernaut armor (500) or the
		// vest (200) or the jugg flag from the previous round gets normalized back at the
		// fresh spawn (the C# relies on a reconnect, which a round restart on Tekno does
		// not do - players stay connected and keep their entity fields)
		if ( isdefined( self.infx_jugg ) )
		{
			self.infx_jugg = undefined;
		}

		self.maxhealth = 100;

	}

	/* the killstreaksState HUD grays REMOVED: the direct setplayerdata("killstreaksState")
	   writes are the RE-CONFIRMED VM-corruption class on this build (v0.6.0 mid-death
	   corruption, the twice-verified 0x4DECA6 era, and the 12-25 MT_AllocIndex(-249)
	   SL-underflow freeze after a long session of HUD writes). The stock respawn flow
	   repaints the streak HUD natively; our queue lives in infx_slots only. */
}

// the zombie ghillie: UNIVERSAL per map. The stock model assignment (the loadout path)
// finishes right after onspawnplayer, so this re-applies delayed. The recipe: the C#
// jugg sequence (DetachAll + ShowAllParts drops the stock-spawn head/attachments that
// would otherwise stick out of the ghillie), then the stock mptype main from the game
// table (setplayermodels() fills game[axis_model]["GHILLIE"] per-map environment at
// init - dome=desert, urban maps=urban, ...), with the direct body-xmodel fallback
// (mp_body_opforce_ghillie_<env>_sniper - the FF-verified naming) if the table is empty
infx_zombie_ghillie()
{
	self endon( "disconnect" );

	wait 1.5;

	if ( !isalive( self ) )
	{
		return;
	}

	self detachall();
	self showallparts();

	if ( isdefined( game["axis_model"][ "GHILLIE" ] ) )
	{
		self [[ game["axis_model"][ "GHILLIE" ] ]]();
		return;
	}

	env = getmapcustom( "environment" );

	if ( isdefined( env ) && env != "" )
	{
		self setmodel( "mp_body_opforce_ghillie_" + env + "_sniper" );
	}
}

// the survivor equipment top-up: the loadout lands right after onspawnplayer returns, so
// the direct betty give here would be wiped - this runs AFTER it and only tops up what
// the class/loadout did not provide
infx_survivor_equipment()
{
	self endon( "disconnect" );

	// bots: no HUD, no betty AI surface - skip the whole top-up
	if ( self maps\mp\bots\_bot_utility::is_bot() )
	{
		return;
	}

	wait 1.5;

	if ( !isalive( self ) )
	{
		return;
	}

	if ( self hasweapon( "bouncingbetty_mp" ) )
	{
		return;
	}

	self setoffhandprimaryclass( "other" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "bouncingbetty_mp" );
}

// the tactical insertion marker + quickdraw PRO post-spawn (v0.6.0 recipe): the stock TI
// is a PERK (specialty_tacticalinsertion -> settacticalinsertion -> flare_mp offhand +
// monitortiuse), respawn at the placed stick is stock _playerlogic (setspawnpoint)
infx_zombie_ti()
{
	self endon( "disconnect" );

	wait 0.5;

	if ( !maps\mp\bots\_bw_stock_local::isreallyalive( self ) || !isdefined( self.team ) || self.team != "axis" )
	{
		return;
	}

	if ( !self maps\mp\bots\_bw_stock_local::_hasperk( "specialty_tacticalinsertion" ) )
	{
		maps\mp\bots\_bw_stock_local::giveperk( "specialty_tacticalinsertion", 0 );
	}

	if ( !self maps\mp\bots\_bw_stock_local::_hasperk( "_specialty_quickdraw" ) )
	{
		maps\mp\bots\_bw_stock_local::giveperk( "_specialty_quickdraw", 0 );
	}
}

// ================================================================================================
// ladder - called from _bw_infect::infx_onplayerkilled (self = the victim)
// stock infect signature: (inflictor, attacker, damage, mod, weapon, dir, hitloc, o1, o2, o3)
// ================================================================================================
infx_ladder_onkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 )
{
	// reset the victim's streak: a death is a conversion here, both reset the ladder
	self.infx_streak = 0;

	// credit: allies attacker, non-allies victim, not suicide - SURVIVORS ONLY
	if ( !isdefined( var_1 ) || !isplayer( var_1 ) || var_1 == self )
	{
		return;
	}

	if ( !isdefined( var_1.team ) || var_1.team != "allies" || !isdefined( self.team ) || self.team == "allies" )
	{
		return;
	}

	if ( !isdefined( var_1.infx_streak ) )
	{
		var_1.infx_streak = 0;
	}

	var_1.infx_streak++;

	// the DETERMINISTIC check: the kill carries its OWN count - the old shape re-read the
	// CURRENT count after the 0.05s wait, so fast double-kills made two checks fire the
	// same threshold (the reward doubled / granted a kill early)
	var_1 thread infx_ladder_check( var_1.infx_streak );
}

infx_ladder_check( streak )
{
	self endon( "disconnect" );

	// leave the death notify frame before any reward logic touches the player
	wait 0.05;

	if ( streak == 1 )
	{
		self thread infx_reward_bomber();
	}
	else if ( streak == 5 )
	{
		self thread infx_reward_ammocrate();
	}
	else if ( streak == 9 )
	{
		self thread infx_reward_vest();
	}
	else if ( streak == 18 )
	{
		self thread infx_reward_jugg();
	}
	else if ( streak == 30 )
	{
		self thread infx_reward_ac130();
	}
}

// ================================================================================================
// reward 1: the bomber crate run - humans call it in VIA THE MARKER (the stock airdrop
// marker UX, same shape as rewards 5/9), bots instant (markers unthrowable for test
// clients). The marker throw re-routes to OUR jet craterun - the stock activation
// (airdropmarkeractivate -> doflyby) would fly the heli carrier instead.
// ================================================================================================
infx_reward_bomber()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " earned the bomber crate run (1)" );
	self iprintlnbold( &"MP_KILLSTREAK_HELICOPTER_INBOUND" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
	{
		self thread infx_jet_craterun( self.origin, "infect_ammo" );
		return;
	}

	// FULL STOCK: the stock earned grant (the weapon + the slot + the HUD + the splash),
	// the stock heli delivers OUR ammo crate (the assault table wiped to our think)
	self.infx_crate_content = "ammo";
	self thread maps\mp\bots\_bw_stock_local::givekillstreak( "airdrop_assault", 1, 1 );

	// the C# slot-0 light: the FIRST hud slot = the current earned streak (the stock
	// earned path lights the loadout slot 1; the C# wrote slot 0 directly)
	self setplayerdata( "killstreaksState", "hasStreak", 0, 1 );
	self setplayerdata( "killstreaksState", "icons", 0, maps\mp\bots\_bw_stock_local::getkillstreakindex( "airdrop_assault" ) );
}

// the stock callstrike path formulas (_airstrike.gsc 653-700), non-stealth numbers:
// legs 24000 at 7000 units/s, the flight duration = distance / speed, and the plane is
// EXACTLY over the target at duration * 0.5 (moveto interpolates linearly) - the crate
// drop rides that instant, so it lands on the earner, never short.
infx_jet_craterun( target, droptype )
{
	self endon( "disconnect" );

	yaw = randomfloat( 360 );
	heightent = getent( "airstrikeheight", "targetname" );

	if ( isdefined( heightent ) )
		airheight = heightent.origin[ 2 ];
	else
		airheight = 850;

	halfdist = 24000;
	speed = 7000;
	fwd = anglestoforward( ( 0, yaw, 0 ) );
	start = ( target[ 0 ] - fwd[ 0 ] * halfdist, target[ 1 ] - fwd[ 1 ] * halfdist, airheight );
	end = ( target[ 0 ] + fwd[ 0 ] * halfdist, target[ 1 ] + fwd[ 1 ] * halfdist, airheight );
	dist = length( start - end );
	duration = dist / speed;

	plane = spawnplane( self, "script_model", start, "compass_objpoint_b2_airstrike_friendly", "compass_objpoint_b2_airstrike_enemy" );

	if ( !isdefined( plane ) )
	{
		return;
	}

	plane setmodel( "vehicle_mig29_desert" );
	plane.angles = ( 0, yaw, 0 );
	plane playloopsound( "veh_b2_dist_loop" );
	plane thread infx_playplanefx();

	// the crate RIDES the plane (the stock dropthecrate: linkto + show), then the unlink +
	// physicslaunch at the exact-overhead instant is what wakes the engine physics - a
	// freestanding physicslaunch never falls (verified live)
	crate = maps\mp\bots\_bw_stock_local::createairdropcrate( self, "infect", droptype, start );
	crate linkto( plane, "", ( 32, 0, 5 ), ( 0, 0, 0 ) );
	crate.angles = ( 0, 0, 0 );
	crate show();

	plane moveto( end, duration, 0, 0 );

	// the exact-overhead instant: unlink + launch with the stock random tumble
	wait( duration * 0.5 );

	if ( isdefined( plane ) )
	{
		plane playsound( "veh_mig29_sonic_boom" );
	}

	if ( !isdefined( crate ) )
	{
		return;
	}

	if ( isdefined( crate ) )
	{
		crate unlink();
		// ZERO linear impulse + the minimum tumble: the crate falls STRAIGHT DOWN from the
		// unlink point - which is EXACTLY overhead the marker (the drop rides the midpoint
		// of the symmetric flight) - the old randomint(5) drift could push the crate off
		crate physicslaunchserver( ( 0, 0, 0 ), ( randomint( 2 ), randomint( 2 ), randomint( 2 ) ) );

		// the landing routes by the droptype: the bomber keeps the proven capturewait, the
		// crate tiers run their own thinks after the physics settles (the stock dropthecrate
		// shape: physics_finished -> the tier think - ours is the same without the heli)
		if ( droptype == "infect_ammo" )
		{
			level thread infx_crate_capturewait( crate, self );
		}
		else
		{
			crate thread infx_jet_cratelanding( droptype );
		}
	}

	// the stock leaves the plane at 65% of the path (dobomberstrike)
	wait( duration * 0.15 );

	if ( isdefined( plane ) )
	{
		plane stoploopsound();
		plane delete();
	}
}

// the stock physicswaiter + the usable setup + the capture thinks + the content apply
// (physics_finished -> cratesetupforuse -> the owner 500ms / others 3s capture -> our
// AmmoBox to the capturer -> deletecrate)
infx_crate_capturewait( crate, owner )
{
	crate endon( "death" );
	level thread maps\mp\bots\_bw_infect_ks::infx_register_crate( crate );

	crate waittill( "physics_finished" );

	if ( !isdefined( crate ) )
	{
		return;
	}

	setarchive( "printconsole", "INFECT KS: ammo crate LANDED at " + int( crate.origin[ 0 ] ) + "," + int( crate.origin[ 1 ] ) );

	crate thread maps\mp\bots\_bw_stock_local::cratesetupforuse( "Hold ^3USE^7 for Scavenger Pro Ammo", "all", "compass_objpoint_ammo_friendly" );
	crate thread maps\mp\bots\_bw_stock_local::crateownercapturethink( 500 );
	crate thread maps\mp\bots\_bw_stock_local::crateothercapturethink();

	// a 60s lifetime cap (bots cannot hold use - an uncapturable pile would grow)
	level thread infx_crate_timeout( crate );

	crate waittill( "captured", captor );

	// an infected grabbed the crate: the stock trap detonation, no content
	if ( isdefined( captor ) && isdefined( captor.team ) && captor.team == "axis" )
	{
		infx_crate_trap_explode( crate, captor );
		return;
	}

	if ( isdefined( captor ) )
	{
		captor playlocalsound( "ammo_crate_use" );
		captor thread maps\mp\bots\_bw_infect_ks::infx_ammo_box();
	}

	crate maps\mp\bots\_bw_infect_ks::infx_unregister_crate( crate );
	crate maps\mp\bots\_bw_stock_local::deletecrate();
}

// the stock playplanefx (_airstrike.gsc): afterburners on the engines, contrails on the
// wingtips - the level.fx_* fields are loaded by the stock killstreak init that runs here
infx_playplanefx()
{
	self endon( "death" );

	wait 0.5;
	playfxontag( level.fx_airstrike_afterburner, self, "tag_engine_right" );

	wait 0.5;
	playfxontag( level.fx_airstrike_afterburner, self, "tag_engine_left" );

	wait 0.5;
	playfxontag( level.fx_airstrike_contrail, self, "tag_right_wingtip" );
	playfxontag( level.fx_airstrike_contrail, self, "tag_left_wingtip" );
}

infx_air_height()
{
	mark = getent( "airstrikeheight", "targetname" );

	if ( isdefined( mark ) )
	{
		return mark.origin[ 2 ];
	}

	return 850;
}

// ================================================================================================
// reward 5: the sniper crate - CALLED IN VIA THE MARKER (the stock airdrop flow): the
// marker throw -> airdropmarkeractivate -> doflyby -> dropthecrate with OUR droptype ->
// physics_finished -> cratefuncs dispatch -> our think applies the C# Sniper kit.
// Bots cannot throw markers: instant apply.
// ================================================================================================
infx_reward_ammocrate()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " earned the sniper crate (5)" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
	{
		self infx_crate_sniper();
		return;
	}

	self.infx_crate_content = "sniper";
	self thread maps\mp\bots\_bw_stock_local::givekillstreak( "airdrop_assault", 1, 1 );
	self setplayerdata( "killstreaksState", "hasStreak", 0, 1 );
	// the marksman icon: rank 5 shares the airdrop_assault streak with rank 1 - the ICON
	// differentiates them (the C# splash said "Marksman Pro")
	self setplayerdata( "killstreaksState", "icons", 0, maps\mp\bots\_bw_stock_local::getkillstreakindex( "specialty_autospot_ks_pro" ) );
}

// the C# GiveKillstreak/Updater-style killstreaksState writes - the STOCK killstreak HUD
// displays the held queue natively. THE TIMING DISCIPLINE (why the class crashed for us
// before): the original C# wrote playerdata ONLY from SpawnedPlayer+250ms or from live
// mid-game events - never inside the spawn transition, never mid-death (v0.6.0). Our
// calls: the push fires 0.05s+ after the death frame on a live earner, the pop on the
// live thrower, the kit writes wait 0.25s post-spawn. Humans only.
// the FULL-STOCK supply crate: the stock heli delivers OUR content (the assault droptype
// table wiped to this think). The content = the EARNER's pending earn (rank1 = the ammo
// box, rank5 = the sniper kit), deterministic via the crate owner. The zombie bomb-run:
// an infected capture detonates the stock trap.
infx_unified_cratethink( var_0 )
{
	self endon( "death" );
	self maps\mp\bots\_bw_stock_local::cratesetupforuse( "Hold ^3USE^7 for Supply Crate", "all", "compass_objpoint_ammo_friendly" );
	self thread maps\mp\bots\_bw_stock_local::crateothercapturethink();
	self thread maps\mp\bots\_bw_stock_local::crateownercapturethink( 500 );
	level thread maps\mp\bots\_bw_infect_ks::infx_register_crate( self );
	level thread maps\mp\bots\_bw_infect_ks::infx_crate_timeout( self );

	for ( ;; )
	{
		self waittill( "captured", captor );

		if ( isdefined( captor ) && isdefined( captor.team ) && captor.team == "axis" )
		{
			maps\mp\bots\_bw_infect_ks::infx_crate_trap_explode( self, captor );
			return;
		}

		if ( isdefined( captor ) )
		{
			captor playlocalsound( "ammo_crate_use" );
			content = "ammo";

			if ( isdefined( self.owner ) && isdefined( self.owner.infx_crate_content ) )
				content = self.owner.infx_crate_content;

			if ( content == "sniper" )
				captor thread maps\mp\bots\_bw_infect_ks::infx_crate_sniper();
			else
				captor thread maps\mp\bots\_bw_infect_ks::infx_ammo_box();
		}

		maps\mp\bots\_bw_infect_ks::infx_unregister_crate( self );
		self maps\mp\bots\_bw_stock_local::deletecrate();
		return;
	}
}

// the pers["killstreaks"] GUARANTOR: the stock initplayerkillstreaks creates the whole
// structure but its caller is lost in the decompile - if it has not run for this player
// our givekillstreak early-returns silently ("streak not given"). Pull the stock
// initializer (the battle-tested shape) behind a defined-guard, humans only.
infx_ensure_pers()
{
	self endon( "disconnect" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
		return;

	if ( isdefined( self.pers[ "killstreaks" ] ) )
		return;

	if ( !isdefined( self.streaktype ) )
		self.streaktype = "assault";

	maps\mp\bots\_bw_stock_local::initplayerkillstreaks();
	setarchive( "printconsole", "INFECT KS: pers killstreaks initialized for " + self.name );
}

// the tier -> the killstreakTable name for the icon index
infx_hud_icon( content )
{
	if ( content == "infect_vest" )
		return "deployable_vest";

	if ( content == "infect_juggernaut" )
		return "airdrop_juggernaut";

	if ( content == "ac130" )
		return "ac130";

	return "airdrop_assault";
}

// the C# HumanStartPack playerdata setup: the ladder tiers grayed into the streak slots
// (icons without hasStreak), the count running toward the first rank. The C#-exact safe
// timing: 0.25s AFTER the spawn settled (their SpawnedPlayer+AfterDelay(250)), humans only.
infx_hud_startpack()
{
	self endon( "disconnect" );

	wait 0.25;

	if ( !isalive( self ) )
		return;

	if ( self maps\mp\bots\_bot_utility::is_bot() )
		return;

	self setplayerdata( "killstreaksState", "countToNext", 5 );
	self setplayerdata( "killstreaksState", "nextIndex", 1 );
	self setplayerdata( "killstreaksState", "hasStreak", 0, 0 );
	self setplayerdata( "killstreaksState", "icons", 1, maps\mp\bots\_bw_stock_local::getkillstreakindex( "airdrop_assault" ) );
	self setplayerdata( "killstreaksState", "hasStreak", 1, 0 );
	self setplayerdata( "killstreaksState", "icons", 2, maps\mp\bots\_bw_stock_local::getkillstreakindex( "deployable_vest" ) );
	self setplayerdata( "killstreaksState", "hasStreak", 2, 0 );
	self setplayerdata( "killstreaksState", "icons", 3, maps\mp\bots\_bw_stock_local::getkillstreakindex( "airdrop_juggernaut" ) );
	self setplayerdata( "killstreaksState", "hasStreak", 3, 0 );
}

// the C# SLOT MODEL: every earned tier occupies its OWN action slot with its OWN marker
// weapon (the C# GiveKillstreak verbatim: slots 4/5/6/7, the ac130 reuses 4). The throw
// routes by the WEAPON NAME (each marker is a distinct item from the stock isairdropmarker
// set), so no queue is needed - the player calls any held streak from its own slot.
// infect_bomber      airdrop_marker_mp        action 4, ks slot 0
// infect_sniper      airdrop_sentry_marker_mp action 5, ks slot 1
// infect_vest        airdrop_trap_marker_mp   action 6, ks slot 2
// infect_juggernaut  airdrop_juggernaut_mp    action 7, ks slot 3
// ac130              killstreak_ac130_mp      action 4, ks slot 0 (the C# reuse)
infx_tier_weapon( content )
{
	if ( content == "infect_sniper" )
		return "airdrop_sentry_marker_mp";

	if ( content == "infect_vest" )
		return "airdrop_trap_marker_mp";

	if ( content == "infect_juggernaut" )
		return "airdrop_juggernaut_mp";

	if ( content == "ac130" )
		return "killstreak_ac130_mp";

	return "airdrop_marker_mp";
}

infx_tier_actionslot( content )
{
	if ( content == "infect_sniper" )
		return 5;

	if ( content == "infect_vest" )
		return 6;

	if ( content == "infect_juggernaut" )
		return 7;

	return 4;
}

infx_tier_ksindex( content )
{
	if ( content == "infect_sniper" )
		return 1;

	if ( content == "infect_vest" )
		return 2;

	if ( content == "infect_juggernaut" )
		return 3;

	return 0;
}

infx_content_of_weapon( gweap )
{
	if ( gweap == "airdrop_sentry_marker_mp" )
		return "infect_sniper";

	if ( gweap == "airdrop_trap_marker_mp" )
		return "infect_vest";

	if ( gweap == "airdrop_juggernaut_mp" )
		return "infect_juggernaut";

	if ( gweap == "airdrop_marker_mp" )
		return "infect_bomber";

	return undefined;
}

// the tier give: the marker weapon into the tier action slot + the killstreaksState slot
// lit (the C# GiveKillstreak field set). The ac130 tier arms its own weapon-select watch.
infx_held_push( content )
{
	self endon( "disconnect" );

	if ( !isdefined( self.infx_slots ) )
		self.infx_slots = [];

	weapon = infx_tier_weapon( content );
	aslot = infx_tier_actionslot( content );

	self maps\mp\bots\_bw_stock_local::_giveweapon( weapon );
	self maps\mp\bots\_bw_stock_local::_setactionslot( aslot, "weapon", weapon );

	if ( !isdefined( self.infx_slots[ content ] ) )
		self.infx_slots[ content ] = 1;

	setarchive( "printconsole", "INFECT KS: " + self.name + " holds " + content + " (action slot " + aslot + ")" );
	self iprintlnbold( "^2Streak ready!^7 - switch to slot ^2" + aslot + "^7, throw the MARKER" );

	if ( content == "ac130" )
		self thread maps\mp\bots\_bw_infect_ks::infx_watch_ac130weapon();

	self thread maps\mp\bots\_bw_infect_ks::infx_held_hud();
}

// the persistent watch: the throw routes by the WEAPON NAME. Our activations for the
// bomber/ac130, the bomber-architecture jet for the crate tiers; the thrown tier is
// consumed (the weapon taken, the slot HUD cleared).
infx_watch_heldmarker()
{
	level endon( "game_ended" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "grenade_fire", gent, gweap );

		// the diagnostics: every throw prints, so a silent route failure is visible
		setarchive( "printconsole", "INFECT KS WATCH: grenade fired: " + gweap );

		if ( !maps\mp\bots\_bw_stock_local::isairdropmarker( gweap ) )
		{
			setarchive( "printconsole", "INFECT KS WATCH: not a marker - ignored" );
			continue;
		}

		content = maps\mp\bots\_bw_infect_ks::infx_content_of_weapon( gweap );

		if ( !isdefined( content ) || !isdefined( self.infx_slots ) || !isdefined( self.infx_slots[ content ] ) )
		{
			setarchive( "printconsole", "INFECT KS WATCH: marker " + gweap + " but no held tier - ignored" );
			continue;
		}

		setarchive( "printconsole", "INFECT KS WATCH: routed " + content );

		self.threwairdropmarker = 1;
		gent thread maps\mp\bots\_bw_stock_local::airdropdetonateonstuck();
		gent.owner = self;
		gent.weaponname = gweap;

		if ( content == "infect_bomber" )
		{
			gent thread maps\mp\bots\_bw_infect_ks::infx_bomber_marker_activate();
		}
		else
		{
			// the sniper/vest/jugg crates: the bomber architecture (our jet, our landing)
			gent thread maps\mp\bots\_bw_infect_ks::infx_crate_marker_activate( content );
		}

		// the tier consumed
		wait 0.5;

		if ( !isalive( self ) )
			return;

		if ( self hasweapon( gweap ) )
			self takeweapon( gweap );

		self.infx_slots[ content ] = undefined;
		self thread maps\mp\bots\_bw_infect_ks::infx_held_hud();
	}
}

// the ac130 tier: the weapon SELECT is the call (the C# weapon_change pattern); a stock
// refusal (airspace/emp) refunds the weapon back into its slot
infx_watch_ac130weapon()
{
	level endon( "game_ended" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "weapon_change" );

		if ( !isdefined( self.infx_slots[ "ac130" ] ) )
			return;

		if ( self getcurrentweapon() != "killstreak_ac130_mp" )
			continue;

		wait 0.3;
		self thread maps\mp\bots\_bw_infect_ks::infx_use_stock_ac130();
		return;
	}
}

// the held tiers painted into the killstreaksState slots (the stock HUD renders them
// natively; humans only, live holders only - the timing discipline)
infx_held_hud()
{
	self endon( "disconnect" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
		return;

	tiers[ 0 ] = "infect_bomber";
	tiers[ 1 ] = "infect_sniper";
	tiers[ 2 ] = "infect_vest";
	tiers[ 3 ] = "infect_juggernaut";
	tiers[ 4 ] = "ac130";

	count = 0;

	for ( i = 0; i < tiers.size; i++ )
	{
		ks = maps\mp\bots\_bw_infect_ks::infx_tier_ksindex( tiers[ i ] );
		held = isdefined( self.infx_slots ) && isdefined( self.infx_slots[ tiers[ i ] ] );

		if ( held )
		{
			self setplayerdata( "killstreaksState", "hasStreak", ks, 1 );
			self setplayerdata( "killstreaksState", "icons", ks, maps\mp\bots\_bw_stock_local::getkillstreakindex( infx_hud_icon( tiers[ i ] ) ) );
			count++;
		}
		else
		{
			self setplayerdata( "killstreaksState", "hasStreak", ks, 0 );
		}
	}

	self setplayerdata( "killstreaksState", "numAvailable", count );
	self setplayerdata( "killstreaksState", "nextIndex", 1 );

	// the C# GiveKillstreak verbatim tail: the granted tier also refreshes the count toward
	// the NEXT tier (the helicopter grant wrote countToNext = the airdrop_assault cost)
	if ( isdefined( self.infx_streak ) )
	{
		tiers[ 0 ] = 1;
		tiers[ 1 ] = 5;
		tiers[ 2 ] = 9;
		tiers[ 3 ] = 18;
		tiers[ 4 ] = 30;

		for ( i = 0; i < tiers.size; i++ )
		{
			if ( tiers[ i ] > self.infx_streak )
			{
				self setplayerdata( "killstreaksState", "countToNext", tiers[ i ] );
				break;
			}
		}
	}
}
// the C# RemoveKillstreak: strip the held queue + the marker
infx_held_clear( p )
{
	p.infx_slots = undefined;

	weapons[ 0 ] = "airdrop_marker_mp";
	weapons[ 1 ] = "airdrop_sentry_marker_mp";
	weapons[ 2 ] = "airdrop_trap_marker_mp";
	weapons[ 3 ] = "airdrop_juggernaut_mp";
	weapons[ 4 ] = "killstreak_ac130_mp";

	for ( i = 0; i < weapons.size; i++ )
	{
		if ( p hasweapon( weapons[ i ] ) )
			p takeweapon( weapons[ i ] );
	}
}

// the stock dropthecrate shape, minus the heli: the crate lands from OUR jet, then the
// tier think runs (setup + capture + trap + content) - the same functions the stock
// cratefuncs dispatch would call, on the proven bomber delivery
infx_jet_cratelanding( droptype )
{
	self endon( "death" );
	self waittill( "physics_finished" );

	if ( !isdefined( self ) )
	{
		return;
	}

	setarchive( "printconsole", "INFECT KS: crate LANDED (" + droptype + ")" );

	if ( droptype == "infect_sniper" )
	{
		self thread maps\mp\bots\_bw_infect_ks::infx_sniper_cratethink( droptype );
	}
	else if ( droptype == "infect_vest" )
	{
		self thread maps\mp\bots\_bw_infect_ks::infx_vest_cratethink( droptype );
	}
	else if ( droptype == "infect_juggernaut" )
	{
		self thread maps\mp\bots\_bw_infect_ks::infx_jugg_cratethink( droptype );
	}
}

// the crate-tier marker activation: THE BOMBER ARCHITECTURE 1:1 - the stock
// airdropmarkeractivate -> doflyby -> the heli carrier is the ghost surface and is gone,
// the crates now ride the same jet the rank-1 bomber uses
infx_crate_marker_activate( content )
{
	level endon( "game_ended" );

	self waittill( "explode", pos );
	owner = self.owner;

	if ( !isdefined( owner ) )
	{
		return;
	}

	if ( owner maps\mp\bots\_bw_stock_local::isemped() || owner maps\mp\bots\_bw_stock_local::isairdenied() )
	{
		return;
	}

	wait 0.05;
	setarchive( "printconsole", "INFECT KS: crate marker landed (" + content + ") - jet craterun" );
	owner thread infx_jet_craterun( pos, content );
}

// the stock airdropmarkeractivate shape: the marker lands ("explode"), the owner checks
// (emp/airdenied), then OUR jet craterun at the marker position - the stock path would
// hand the position to the heli doflyby
infx_bomber_marker_activate()
{
	level endon( "game_ended" );

	self waittill( "explode", pos );
	owner = self.owner;

	if ( !isdefined( owner ) )
	{
		return;
	}

	if ( owner maps\mp\bots\_bw_stock_local::isemped() || owner maps\mp\bots\_bw_stock_local::isairdenied() )
	{
		return;
	}

	wait 0.05;

	setarchive( "printconsole", "INFECT KS: bomber marker landed, jet craterun called" );
	owner thread infx_jet_craterun( pos, "infect_ammo" );
}

// the killstreak HUD for HUMANS: the C# killstreaksState scalars - hasStreak lights the
// the crate registry for the bot COVER duty: survivor bots guard teammates who are
// taking a package. Dead entries (captured/trapped/timed-out crates) read isdefined-false
// in the scan, no explicit deregistration needed
infx_register_crate( crate )
{
	if ( !isdefined( level.infx_crates ) )
		level.infx_crates = [];

	level.infx_crates[ level.infx_crates.size ] = crate;
}

// explicit deregistration - a deleted entity's reference stays isdefined-true in GSC, so
// the bot scans (the bomb run / the cover duty) would camp the dead crate position
// forever without it
infx_unregister_crate( crate )
{
	if ( !isdefined( level.infx_crates ) )
		return;

	for ( i = 0; i < level.infx_crates.size; i++ )
	{
		if ( level.infx_crates[ i ] == crate )
		{
			level.infx_crates[ i ] = undefined;
			return;
		}
	}
}

// our crate type thinks (the stock killstreakcratethink shape, our apply): self = the
// crate, var_0 = the droptype. The stock capture thinks notify "captured" with the capturer.
infx_sniper_cratethink( var_0 )
{
	self endon( "death" );
	level thread maps\mp\bots\_bw_infect_ks::infx_register_crate( self );
	self maps\mp\bots\_bw_stock_local::cratesetupforuse( "Hold ^3USE^7 for Marksman Pro", "all", "compass_objpoint_ammo_friendly" );
	self thread maps\mp\bots\_bw_stock_local::crateothercapturethink();
	self thread maps\mp\bots\_bw_stock_local::crateownercapturethink( 500 );
	level thread infx_crate_timeout( self );

	for ( ;; )
	{
		self waittill( "captured", captor );

		// an infected grabbed the crate: the stock trap detonation, no content (detonatetrap
		// owns the crate lifecycle from here - no outer delete)
		if ( isdefined( captor ) && isdefined( captor.team ) && captor.team == "axis" )
		{
			infx_crate_trap_explode( self, captor );
			return;
		}

		if ( isdefined( captor ) )
		{
			captor playlocalsound( "ammo_crate_use" );
			captor thread maps\mp\bots\_bw_infect_ks::infx_crate_sniper();
		}

		self maps\mp\bots\_bw_infect_ks::infx_unregister_crate( self );
		self maps\mp\bots\_bw_stock_local::deletecrate();
		return;
	}
}

infx_vest_cratethink( var_0 )
{
	self endon( "death" );
	level thread maps\mp\bots\_bw_infect_ks::infx_register_crate( self );
	self maps\mp\bots\_bw_stock_local::cratesetupforuse( "Hold ^3USE^7 for Deployable Vest", "all", "compass_objpoint_ammo_friendly" );
	self thread maps\mp\bots\_bw_stock_local::crateothercapturethink();
	self thread maps\mp\bots\_bw_stock_local::crateownercapturethink( 500 );
	level thread infx_crate_timeout( self );

	for ( ;; )
	{
		self waittill( "captured", captor );

		// an infected grabbed the crate: the stock trap detonation, no content
		if ( isdefined( captor ) && isdefined( captor.team ) && captor.team == "axis" )
		{
			infx_crate_trap_explode( self, captor );
			return;
		}

		if ( isdefined( captor ) )
		{
			captor playlocalsound( "ammo_crate_use" );
			captor infx_apply_vest_armor();
		}

		self maps\mp\bots\_bw_infect_ks::infx_unregister_crate( self );
		self maps\mp\bots\_bw_stock_local::deletecrate();
		return;
	}
}

// the delayed weapon switch: the stock capture/restore flows switch weapons too - this
// lands 0.5s later and wins (the C# never raced the stock because their capture flow
// was their own)
infx_delayed_switch( weapon )
{
	self endon( "disconnect" );

	wait 0.5;

	if ( !isalive( self ) )
		return;

	if ( !self hasweapon( weapon ) )
		return;

	self switchtoweapon( weapon );
}

// the crate contents: the C# Sniper 1:1 (CarePackage.cs Sniper) - TakeAllWeapons, a
// random sniper + a random assault secondary, the Marksman Pro perks, claymore + smoke.
infx_crate_sniper()
{
	self endon( "disconnect" );

	// the base/attach/loadout triplets: the full name for the direct give, the raw base +
	// the CAC attachment slots for the gamemodeLoadout mirror (the class system composes
	// _mp itself; the sniper default scope attaches automatically)
	sniperbase[ 0 ] = "iw5_msr";
	sniperbase[ 1 ] = "iw5_l96a1";
	sniperbase[ 2 ] = "iw5_dragunov";
	sniperbase[ 3 ] = "iw5_mk14";
	snipers[ 0 ] = "iw5_msr_mp_xmags_msrscope";
	snipers[ 1 ] = "iw5_l96a1_mp_xmags_l96a1scope";
	snipers[ 2 ] = "iw5_dragunov_mp_xmags_dragunovscope";
	snipers[ 3 ] = "iw5_mk14_mp_acog_xmags";
	idx = randomint( snipers.size );
	rifle = snipers[ idx ];
	riflebase = sniperbase[ idx ];

	assaultbase[ 0 ] = "iw5_ak47";
	assaultbase[ 1 ] = "iw5_m4";
	assaultbase[ 2 ] = "iw5_cm901";
	assaultbase[ 3 ] = "iw5_g36c";
	assaultbase[ 4 ] = "iw5_scar";
	assaultbase[ 5 ] = "iw5_fad";
	assaultbase[ 6 ] = "iw5_acr";
	assaults[ 0 ] = "iw5_ak47_mp_reflex_xmags";
	assaults[ 1 ] = "iw5_m4_mp_reflex_xmags";
	assaults[ 2 ] = "iw5_cm901_mp_reflex_xmags";
	assaults[ 3 ] = "iw5_g36c_mp_reflex_xmags";
	assaults[ 4 ] = "iw5_scar_mp_reflex_xmags";
	assaults[ 5 ] = "iw5_fad_mp_reflex_xmags";
	assaults[ 6 ] = "iw5_acr_mp_reflex_xmags";
	idx = randomint( assaults.size );
	assault = assaults[ idx ];
	assaultbase_name = assaultbase[ idx ];

	weapons = self getweaponslistall();

	if ( isdefined( weapons ) )
	{
		for ( i = 0; i < weapons.size; i++ )
		{
			weap = weapons[ i ];

			if ( !isdefined( weap ) || weap == "" || weap == "none" || weap == "flare_mp" )
			{
				continue;
			}

			self takeweapon( weap );
		}
	}

	self.health = 100;
	self maps\mp\bots\_bw_stock_local::_giveweapon( assault );
	self maps\mp\bots\_bw_stock_local::_giveweapon( rifle );
	self givemaxammo();
	// the stock useholdthink restore-switch (back to the pre-capture weapon) lands right
	// after the capture completes and BEATS ours - the C# never raced this (their own
	// capture flow), so the rifle re-switch runs delayed, after the stock settles
	self thread maps\mp\bots\_bw_infect_ks::infx_delayed_switch( rifle );

	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_autospot", 0 );
	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_holdbreath", 0 );
	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_longerrange", 0 );
	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_overkillpro", 0 );

	// the LOADOUT MIRROR (the zload trick): the kit persists across respawns - the class
	// perks stay, the guns come from the loadout. The direct gives above handle THIS life;
	// this block handles the next one.
	lo = self.pers[ "gamemodeLoadout" ];

	if ( isdefined( lo ) )
	{
		lo[ "loadoutPrimary" ] = riflebase;
		lo[ "loadoutPrimaryAttachment" ] = "xmags";
		lo[ "loadoutPrimaryAttachment2" ] = "none";
		lo[ "loadoutPrimaryBuff" ] = "specialty_null";
		lo[ "loadoutSecondary" ] = assaultbase_name;
		lo[ "loadoutSecondaryAttachment" ] = "reflex";
		lo[ "loadoutSecondaryAttachment2" ] = "xmags";
		lo[ "loadoutSecondaryBuff" ] = "specialty_null";
		self.pers[ "gamemodeLoadout" ] = lo;
	}

	self setoffhandprimaryclass( "other" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "claymore_mp" );
	self setoffhandsecondaryclass( "smoke" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "concussion_grenade_mp" );

	self iprintlnbold( "^2Marksman Pro: sniper kit" );

	wait 0.75;

	self playlocalsound( "new_weapon_unlocks" );
}

// ================================================================================================
// reward 9: the ballistic vest (C# VestArmor: 200 hp)
// ================================================================================================
infx_reward_vest()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " earned vest (9)" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
	{
		self infx_apply_vest_armor();
		return;
	}

	// FULL STOCK: the stock deployable-vest marker -> the stock armor box flow
	self thread maps\mp\bots\_bw_stock_local::givekillstreak( "deployable_vest", 1, 1 );
	self setplayerdata( "killstreaksState", "hasStreak", 0, 1 );
	self setplayerdata( "killstreaksState", "icons", 0, maps\mp\bots\_bw_stock_local::getkillstreakindex( "deployable_vest" ) );
}

infx_apply_vest_armor()
{
	self.maxhealth = 200;
	self.health = 200;
	self iprintlnbold( "^2Deployable Vest: 200 HP" );
}

// ================================================================================================
// reward 18: the juggernaut - the C# Juggernaut case: 500/2000 armor + anticamp + the LMG
// kit + the ORIGINAL specialist bonus (all perks + PRO, the perk icons in the streak
// slots, isSpecialist HUD). Humans hold it as a marker charge -> the stock juggernaut
// marker path (doc130flyby C130) -> the crate; bots get the kit instantly.
// ================================================================================================
infx_reward_jugg()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " earned the juggernaut (18)" );
	self iprintlnbold( "^2Juggernaut incoming" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
	{
		self thread infx_apply_jugg_kit();
		return;
	}

	// FULL STOCK: the stock jugg marker -> the stock C130 flyby -> OUR jugg kit crate
	// (the juggernaut table wiped to our think)
	self thread maps\mp\bots\_bw_stock_local::givekillstreak( "airdrop_juggernaut", 1, 1 );
	self setplayerdata( "killstreaksState", "hasStreak", 0, 1 );
	self setplayerdata( "killstreaksState", "icons", 0, maps\mp\bots\_bw_stock_local::getkillstreakindex( "airdrop_juggernaut" ) );
}

// the crate content: the C# Juggernaut case (CarePackage.cs Juggernaut + Perks.AllPerksBonus):
// RemoveKillstreak (the held queue), the jugg armor + anticamp, the random LMG + FMG9
// akimbo + smoke, the jugg radar perk, then the specialist bonus
infx_apply_jugg_kit()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " got the JUGGERNAUT kit" );
	infx_held_clear( self );

	// the C# Juggernaut visual (safe NOW: the aim went origin-based, zero tag samplers
	// left to fatal on the model swap) - the jugg body includes its own helmet geometry
	self detachall();
	self showallparts();
	self setmodel( "mp_fullbody_opforce_juggernaut" );

	self.maxhealth = 500;
	self.health = 2000;
	self.infx_jugg = 1;
	self thread infx_anticamp_watch();

	lmgs = [];
	lmgs[ 0 ] = "iw5_sa80_mp_thermal_heartbeat_xmags";
	lmgs[ 1 ] = "iw5_mg36_mp_thermal_heartbeat_xmags";
	lmgs[ 2 ] = "iw5_pecheneg_mp_thermal_heartbeat_xmags";
	lmgs[ 3 ] = "iw5_mk46_mp_thermal_heartbeat_xmags";
	lmg = lmgs[ randomint( lmgs.size ) ];

	weapons = self getweaponslistall();

	if ( isdefined( weapons ) )
	{
		for ( i = 0; i < weapons.size; i++ )
		{
			weap = weapons[ i ];

			if ( !isdefined( weap ) || weap == "" || weap == "none" || weap == "flare_mp" )
				continue;

			self takeweapon( weap );
		}
	}

	self maps\mp\bots\_bw_stock_local::_giveweapon( "iw5_fmg9_mp_akimbo_xmags_silencer" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( lmg );
	self givemaxammo();
	self thread maps\mp\bots\_bw_infect_ks::infx_delayed_switch( lmg );
	self setoffhandsecondaryclass( "smoke" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "smoke_grenade_mp" );

	maps\mp\bots\_bw_stock_local::giveperk( "specialty_radarjuggernaut", 0 );
	self thread infx_all_perks_bonus();
	self iprintlnbold( "^2Juggernaut: 500 HP + All Specialist Perks" );
}

// the C# Perks.AllPerksBonus verbatim: every perk + its PRO upgrade (perktable.csv col 8),
// then the specialist HUD - the perk icons into the streak slots + hasStreak 4 +
// isSpecialist true = the stock specialist layout
infx_all_perks_bonus()
{
	self endon( "disconnect" );

	perks = [];
	perks[ 0 ] = "specialty_longersprint";
	perks[ 1 ] = "specialty_fastreload";
	perks[ 2 ] = "specialty_scavenger";
	perks[ 3 ] = "specialty_blindeye";
	perks[ 4 ] = "specialty_paint";
	perks[ 5 ] = "specialty_hardline";
	perks[ 6 ] = "specialty_coldblooded";
	perks[ 7 ] = "specialty_quickdraw";
	perks[ 8 ] = "specialty_detectexplosive";
	perks[ 9 ] = "specialty_autospot";
	perks[ 10 ] = "specialty_bulletaccuracy";
	perks[ 11 ] = "specialty_quieter";
	perks[ 12 ] = "specialty_stalker";
	perks[ 13 ] = "specialty_bulletpenetration";
	perks[ 14 ] = "specialty_marksman";
	perks[ 15 ] = "specialty_holdbreathwhileads";
	perks[ 16 ] = "specialty_longerrange";
	perks[ 17 ] = "specialty_fastermelee";
	perks[ 18 ] = "specialty_reducedsway";
	perks[ 19 ] = "specialty_lightweight";
	perks[ 20 ] = "specialty_sharp_focus";

	foreach ( p in perks )
	{
		maps\mp\bots\_bw_stock_local::giveperk( p, 0 );

		pro = tablelookup( "mp/perktable.csv", 1, p, 8 );

		if ( isdefined( pro ) && pro != "" && pro != "specialty_null" )
			maps\mp\bots\_bw_stock_local::giveperk( pro, 0 );
	}

	// the C# AllPerksBonus specialist HUD verbatim - fires on the crate CAPTURE (a live
	// capturer mid-game = the safe timing discipline); the perk icons into the streak
	// slots + hasStreak 4 + isSpecialist = the stock specialist layout
	self setplayerdata( "killstreaksState", "hasStreak", 1, 1 );
	self setplayerdata( "killstreaksState", "icons", 1, maps\mp\bots\_bw_stock_local::getkillstreakindex( "specialty_autospot_ks_pro" ) );
	self setplayerdata( "killstreaksState", "hasStreak", 2, 1 );
	self setplayerdata( "killstreaksState", "icons", 2, maps\mp\bots\_bw_stock_local::getkillstreakindex( "_specialty_blastshield_ks_pro" ) );
	self setplayerdata( "killstreaksState", "hasStreak", 3, 1 );
	self setplayerdata( "killstreaksState", "icons", 3, maps\mp\bots\_bw_stock_local::getkillstreakindex( "specialty_scavenger_ks_pro" ) );
	self setplayerdata( "killstreaksState", "hasStreak", 4, 1 );
	self setplayerdata( "killstreaksState", "isSpecialist", 1 );
}

// the juggernaut crate (the infect_juggernaut droptype: the stock airdropmarkeractivate
// juggernaut branch -> doc130flyby C130 -> dropthecrate -> this think)
infx_jugg_cratethink( var_0 )
{
	self endon( "death" );
	level thread maps\mp\bots\_bw_infect_ks::infx_register_crate( self );
	self maps\mp\bots\_bw_stock_local::cratesetupforuse( "Hold ^3USE^7 for Juggernaut", "all", "compass_objpoint_ammo_friendly" );
	self thread maps\mp\bots\_bw_stock_local::crateothercapturethink();
	self thread maps\mp\bots\_bw_stock_local::crateownercapturethink( 500 );
	level thread infx_crate_timeout( self );

	for ( ;; )
	{
		self waittill( "captured", captor );

		// an infected grabbed the crate: the stock trap detonation, no content
		if ( isdefined( captor ) && isdefined( captor.team ) && captor.team == "axis" )
		{
			infx_crate_trap_explode( self, captor );
			return;
		}

		if ( isdefined( captor ) )
		{
			captor playlocalsound( "ammo_crate_use" );
			captor thread maps\mp\bots\_bw_infect_ks::infx_apply_jugg_kit();
		}

		self maps\mp\bots\_bw_infect_ks::infx_unregister_crate( self );
		self maps\mp\bots\_bw_stock_local::deletecrate();
		return;
	}
}

// C# AntiCampClass: juggs get hunted if they camp - 7.5s interval, 384 units, RadiusDamage
// 100 (hp > 200) or 20, allies-only, ac130 holders are exempt
infx_anticamp_watch()
{
	self endon( "death" );
	self endon( "disconnect" );

	wait 0.25;

	if ( !maps\mp\bots\_bw_stock_local::isreallyalive( self ) || !isdefined( self.team ) || self.team != "allies" )
	{
		return;
	}

	oldpos = self.origin;
	self iprintlnbold( "^1Ruuuuuuuuuuuuuun!" );

	for ( ;; )
	{
		wait 7.5;

		if ( !maps\mp\bots\_bw_stock_local::isreallyalive( self ) || !isdefined( self.team ) || self.team != "allies" )
		{
			return;
		}

		if ( issubstr( self getcurrentweapon(), "ac130" ) )
		{
			oldpos = self.origin;
			continue;
		}

		if ( distancesquared( oldpos, self.origin ) < 147456 )
		{
			self iprintlnbold( "^1Run or die!" );

			if ( self.health > 200 )
			{
				radiusdamage( self.origin, 10, 100, 100, self );
			}
			else
			{
				radiusdamage( self.origin, 10, 20, 20, self );
			}
		}

		oldpos = self.origin;
	}
}

// ================================================================================================
// reward 30: the STOCK AC130 (the original ride: the camera, three cannons, thermal -
// tryuseac130 via the level-field value-call, the same proven mechanism as onspawnplayer).
// Humans hold it as a marker charge; bots cannot ride (no client camera) - they keep the
// C# cannons-on-foot, their aim/fire usercmds drive the guns.
// ================================================================================================
infx_reward_ac130()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " earned ac130 (30)" );
	self iprintlnbold( "^2AC130 inbound" );

	if ( self maps\mp\bots\_bot_utility::is_bot() )
	{
		self thread infx_grant_ac130();
		return;
	}

	// FULL STOCK: the stock earned grant -> the stock weapon -> the stock AC130 ride
	self thread maps\mp\bots\_bw_stock_local::givekillstreak( "ac130", 0, 0 );
}

// the C# fallback for BOTS: the three cannons as weapons on foot
infx_grant_ac130()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " takes the cannons (bot)" );
	self iprintlnbold( "^2AC130: 105mm / 40mm / 25mm" );

	self maps\mp\bots\_bw_stock_local::_giveweapon( "ac130_105mm_mp" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "ac130_40mm_mp" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "ac130_25mm_mp" );
	self switchtoweapon( "ac130_105mm_mp" );
	self thermalvisionfofoverlayon();

	self thread infx_ac130_timer( 45 );

	// cleanup on whichever comes first: the timer or the death/conversion
	self maps\mp\bots\_bw_stock_local::waittill_any_return( "death", "infx_ac130_over" );
	self thermalvisionfofoverlayoff();
	self takeweapon( "ac130_105mm_mp" );
	self takeweapon( "ac130_40mm_mp" );
	self takeweapon( "ac130_25mm_mp" );
}

// the marker activation for the ac130 charge: the marker lands, the owner checks, then
// THE STOCK RIDE - tryuseac130 through the level killstreakfuncs value-call (the
// stock->stock-safe path); a refusal (airspace/emp) refunds the charge to the queue head
infx_ac130_marker_activate()
{
	level endon( "game_ended" );

	self waittill( "explode", pos );
	owner = self.owner;

	if ( !isdefined( owner ) )
	{
		return;
	}

	if ( owner maps\mp\bots\_bw_stock_local::isemped() || owner maps\mp\bots\_bw_stock_local::isairdenied() )
	{
		return;
	}

	wait 0.05;
	owner thread infx_use_stock_ac130();
}

infx_use_stock_ac130()
{
	self endon( "disconnect" );

	setarchive( "printconsole", "INFECT KS: " + self.name + " calls the STOCK AC130" );
	ok = self [[ level.killstreakfuncs[ "ac130" ] ]]( "ac130" );

	if ( !isdefined( ok ) || !ok )
	{
		// the refund: the weapon back into its action slot, the watch re-armed
		setarchive( "printconsole", "INFECT KS: stock AC130 refused - refunding the charge" );
		self maps\mp\bots\_bw_stock_local::_giveweapon( "killstreak_ac130_mp" );
		self maps\mp\bots\_bw_stock_local::_setactionslot( 4, "weapon", "killstreak_ac130_mp" );
		self thread maps\mp\bots\_bw_infect_ks::infx_watch_ac130weapon();
	}
}

infx_ac130_timer( t )
{
	self endon( "death" );
	self endon( "disconnect" );

	wait t;

	self notify( "infx_ac130_over" );
}

// C# AmmoBox 1:1: base health, the clip-empty reload beat, Scavenger Pro perks, 300
// reserve + max ammo, betty + flash in the offhands, the unlock sound. self = the player.
infx_ammo_box()
{
	self endon( "disconnect" );

	self.health = 100;

	wait 0.5;

	self setweaponammoclip( self getcurrentweapon(), 0 );

	wait 0.25;

	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_scavenger", 0 );
	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_extraammo", 0 );
	self maps\mp\bots\_bw_stock_local::giveperk( "specialty_moredamage", 0 );
	self iprintlnbold( "^2Scavenger Pro: 300 reserve" );

	wait 0.7;

	w = self getcurrentweapon();
	self setweaponammostock( w, 300 );
	self givemaxammo();
	self takeweapon( "claymore_mp" );
	self takeweapon( "semtex_mp" );
	self takeweapon( "concussion_grenade_mp" );
	self takeweapon( "trophy_mp" );
	self setoffhandprimaryclass( "other" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "bouncingbetty_mp" );
	self givemaxammo();
	self setoffhandsecondaryclass( "flash" );
	self maps\mp\bots\_bw_stock_local::_giveweapon( "flash_grenade_mp" );

	wait 3;

	self playlocalsound( "new_weapon_unlocks" );
}

// an INFECTED grabbed a survivor crate: the stock trap detonation - the suitcase bomb
// (the trapcratethink bomb shape verbatim: bomb + killcament at the bullettraced floor
// point), then the localized detonatetrap: rotate + swap model, the lock sound, the 1s
// beat, the cobra explosion fx, radiusdamage 400/200/50 credited to the crate owner,
// deletecrate. detonatetrap owns the crate lifecycle from here.
infx_crate_trap_explode( crate, captor )
{
	bomb = spawn( "script_model", crate.origin );
	trace = bullettrace( bomb.origin, bomb.origin + ( 100, 100, 128 ), 0, bomb );
	bomb.killcament = spawn( "script_model", trace[ "position" ] );
	bomb setscriptmoverkillcam( "explosive" );
	setarchive( "printconsole", "INFECT KS: an infected grabbed the crate - trap detonation" );
	captor thread maps\mp\bots\_bw_stock_local::detonatetrap( bomb, crate, crate.owner );
}

// the 60s lifetime cap: an uncaptured crate (bots cannot hold use) gets cleaned up
infx_crate_timeout( crate )
{
	for ( i = 0; i < 240; i++ )
	{
		wait 0.25;

		if ( !isdefined( crate ) )
		{
			return;
		}
	}

	if ( isdefined( crate ) )
	{
		crate maps\mp\bots\_bw_stock_local::deletecrate();
	}
}

// TEMP table probe (infx_selftest): the stock killstreakTable rows for our tiers
infx_streak_table_probe()
{
	names = [];
	names[ 0 ] = "helicopter";
	names[ 1 ] = "airdrop_assault";
	names[ 2 ] = "airdrop_mega";
	names[ 3 ] = "airdrop_sentry";
	names[ 4 ] = "deployable_vest";
	names[ 5 ] = "airdrop_juggernaut";
	names[ 6 ] = "ac130";
	names[ 7 ] = "all_perks_bonus";
	names[ 8 ] = "specialty_autospot_ks_pro";
	names[ 9 ] = "_specialty_blastshield_ks_pro";
	names[ 10 ] = "specialty_scavenger_ks_pro";

	setarchive( "printconsole", "INFECT TBL: env=" + getmapcustom( "environment" ) + " ghillie_axis=" + isdefined( game["axis_model"][ "GHILLIE" ] ) + " ghillie_allies=" + isdefined( game["allies_model"][ "GHILLIE" ] ) );
	setarchive( "printconsole", "INFECT TBL: sniper_axis=" + isdefined( game["axis_model"][ "SNIPER" ] ) + " assault_axis=" + isdefined( game["axis_model"][ "ASSAULT" ] ) );

	wait 2;

	foreach ( n in names )
	{
		setarchive( "printconsole", "INFECT TBL: " + n + " row=" + tablelookup( "mp/killstreakTable.csv", 1, n, 0 ) + " weap=" + tablelookup( "mp/killstreakTable.csv", 1, n, 12 ) + " cost=" + tablelookup( "mp/killstreakTable.csv", 1, n, 4 ) + " idx=" + maps\mp\bots\_bw_stock_local::getkillstreakindex( n ) );
	}
}

// the bomber-marker selftest (dvar infx_selftest): T+25s (post-prematch) a fake marker
// entity notifies "explode" into infx_bomber_marker_activate - the owner is the first bot
// (the only untested surface is isemped/isairdenied on a bot; the human path is the same
// stock call chain live-verified on ranks 5/9)
infx_bomber_marker_selftest()
{
	level endon( "game_ended" );

	wait 25;

	bot = undefined;

	foreach ( p in level.players )
	{
		if ( p maps\mp\bots\_bot_utility::is_bot() )
		{
			bot = p;
			break;
		}
	}

	if ( !isdefined( bot ) )
	{
		return;
	}

	dummy = spawn( "script_model", bot.origin + ( 256, 0, 64 ) );
	dummy.owner = bot;
	dummy thread infx_bomber_marker_activate();
	wait 0.5;
	setarchive( "printconsole", "INFECT SELFTEST: fake marker explode at " + int( dummy.origin[ 0 ] ) + "," + int( dummy.origin[ 1 ] ) );
	dummy notify( "explode", dummy.origin );
	wait 1;
	dummy delete();

	// phase 2: the trap-detonation glue (a zombie pickup lands here) - the fake crate is a
	// plain script_model (deletecrate skips the undefined objectives/bomb), the bot takes
	// the 200 radius damage as the would-be captor
	wait 5;

	if ( !isalive( bot ) )
	{
		return;
	}

	setarchive( "printconsole", "INFECT SELFTEST: trap detonation" );
	fakecrate = spawn( "script_model", bot.origin + ( 0, 0, 24 ) );
	infx_crate_trap_explode( fakecrate, bot );

	// phase 3: the FIFO held-queue push (the killstreaksState scalars + the watch arm)
	wait 5;

	if ( !isalive( bot ) )
	{
		return;
	}

	setarchive( "printconsole", "INFECT SELFTEST: held-push" );
	bot infx_held_push( "infect_bomber" );
}
