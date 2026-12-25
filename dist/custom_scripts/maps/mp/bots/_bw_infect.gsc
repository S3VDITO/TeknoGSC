// _bw_infect.gsc - the custom Infected layer for the iw5bw port (TeknoGSC).
//
// ARCHITECTURE - the damage-override pattern, adapted to the far-call doctrine:
// The STOCK maps/mp/gametypes/infect.gsc runs untouched (stock -> stock calls are safe by
// construction). This loader-built script re-points the level.onX entry field the stock
// main() set, so every stock caller of [[ level.onspawnplayer ]] lands on OUR version -
// that is the same "re-link all links to the override" the _damage.gsc file swap achieves.
// A literal infect.gsc file override is NOT possible on this build: its main() must call
// _globallogic::init() = a loader-built -> stock far-call = the ghost class (rotfix2
// doctrine: buildweaponname -> is_later_in_alphabet crashed after rotation, rot2/vestfix3m).
// Value-calls through level fields are the proven mechanism (level.bot_builtins dispatch
// runs live through exactly this path; do_knife_target -> setarchive proves the refs work).
//
// Gameplay (minimal InfectedServer port, phase 1):
//   - zombies (axis): the stock FMG9 loadout is stripped of ALL ammo right after the spawn
//     lands - knife + throwing knife only, can_fire() == false so the bot AI knives. The
//     knife decision in _bot_internal (bots_play_knife default ON, range 128) sits BEFORE
//     the fire gate, so an ammo-less zombie still stabs. A gun-less bot has no weapon
//     entity and stands still - hence zeroing ammo instead of takeweapon (v0.6.0 live rule).
//   - survivors (allies): stock (spas12 + claymore + flash).
// Isolation: everything gates on level.gametype == "infect"; the stock infect script only
// loads when g_gametype == infect, other modes never reach any code here (first line exit).
// Rollback: remove the thread line in _tekno_entry.gsc -> stock infect returns fully.

// ================================================================================================
// init - threaded from _tekno_entry::start() (one-shot guard bots_init_calls lives there)
// ================================================================================================
infx_init()
{
	// the thread is scheduled mid-_globallogic::init; never trust the first frame's fields
	while ( !isdefined( level.gametype ) )
		wait 0.05;

	if ( level.gametype != "infect" )
	{
		return;
	}

	// the stock infect::main() continues synchronously after _globallogic::init() returns
	// and assigns its level.onX fields (ontimelimit is the LAST one); wait for it to finish,
	// bounded, then one more frame of margin
	for ( i = 0; i < 200 && !isdefined( level.ontimelimit ); i++ )
	{
		wait 0.05;
	}

	if ( !isdefined( level.ontimelimit ) )
	{
		setarchive( "printconsole", "INFECT: stock main never finished, custom layer OFF" );
		return;
	}

	wait 0.05;

	// THE wrap point: onspawnplayer is the conversion funnel - the round-start spawn, the
	// first-infected draft, every kill-conversion and setinitialtonormalinfected all pass
	// through it (each ends in _playerlogic::spawnplayer -> [[ level.onspawnplayer ]]())
	// IDEMPOTENCE + RE-WRAP: a round restart (map_restart) re-runs the stock main() which
	// RE-ASSIGNS level.onspawnplayer/onplayerkilled to the stock functions - the old
	// isdefined guard then skipped the re-wrap and the whole custom layer died after the
	// first round restart ("the ladder disappears, the jugg/vest crates never come").
	// Skip ONLY if our wrappers are still in place; otherwise re-wrap keeping the TRUE
	// stock orig (the double-wrap self-call would still stack-overflow, so the equality
	// check is the protection).
	if ( !isdefined( level.onspawnplayer ) || level.onspawnplayer != ::infx_onspawnplayer )
	{
		level.infx_orig_onspawnplayer = level.onspawnplayer;
		level.onspawnplayer = ::infx_onspawnplayer;
	}

	if ( !isdefined( level.onplayerkilled ) || level.onplayerkilled != ::infx_onplayerkilled )
	{
		level.infx_orig_onplayerkilled = level.onplayerkilled;
		level.onplayerkilled = ::infx_onplayerkilled;
	}

	thread maps\mp\bots\_bw_infect_ks::infx_ks_init();

	setarchive( "printconsole", "INFECT: custom layer active (onspawnplayer + onplayerkilled wrapped)" );
}

// ================================================================================================
// wrapped onspawnplayer - stock body first, then the team kit
// ================================================================================================
infx_onspawnplayer()
{
	[[ level.infx_orig_onspawnplayer ]]();

	// MODEL-SWAP WINDOW: stock clears fauxdead inside spawnplayer right before the loadout
	// lands, so a just-respawned player is isalive()-true while its model can still be
	// mid-swap (the infect conversion = death -> respawn on the death spot, dozens per round
	// at 17 bots). Any engine tag sampling of such a player = AimTarget_GetTagPos fatal.
	// Keep them untargetable for our AI for a short window after every spawn.
	if ( !isdefined( self.fauxdead ) )
	{
		self.fauxdead = 1;
		self thread infx_fauxdead_clear();
	}

	// the InfectedServer spawn kits (zombie speed/hp/stinger OR the human start pack)
	self thread maps\mp\bots\_bw_infect_ks::infx_spawn_team_kit();

	if ( isdefined( self.pers["team"] ) && self.pers["team"] == "axis" )
	{
		self thread infx_zombie_noammo();
	}
}

// stock infect signature: self = the victim, 10 callback args passthrough
infx_onplayerkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 )
{
	[[ level.infx_orig_onplayerkilled ]]( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 );

	maps\mp\bots\_bw_infect_ks::infx_ladder_onkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 );
}

infx_fauxdead_clear()
{
	self endon( "disconnect" );

	wait 0.35;

	if ( isdefined( self ) && isdefined( self.fauxdead ) )
	{
		self.fauxdead = undefined;
	}
}

// The zombie's guns are MELEE props - no rounds, ever (can_fire() == false makes the bot
// knife). The real loadout lands AFTER spawnplayer() returns (onspawnplayer runs too early
// - live-verified on v0.6.0), so poll briefly for giveloadout to land, then zero the clip
// AND the reserve of every firearm. NOTE: deliberately no clearkillstreaks() anywhere -
// SetPlayerData on a player mid-death corrupted the VM (v0.6.0 crash record).
infx_zombie_noammo()
{
	self endon( "disconnect" );

	// conversions strip the held streak queue + the marker (a zombie with a jugg
	// charge is wrong; the stock respawn re-inits the killstreak HUD anyway)
	self.infx_held = undefined;

	if ( self hasweapon( "airdrop_marker_mp" ) )
	{
		self takeweapon( "airdrop_marker_mp" );
	}

	// 20 x 0.05 = 1s cap: the loadout lands right after spawnplayer returns (same/next frame
	// usually); the old 40-iteration cap just padded the per-conversion array-alloc burst
	// (getweaponslistall allocates per iteration - visible at 17-bot conversion storms)
	for ( i = 0; i < 20; i++ )
	{
		wait 0.05;
		weapons = self getweaponslistall();

		if ( !isdefined( weapons ) || weapons.size == 0 )
		{
			continue;
		}

		disarmed = 0;

		foreach ( weap in weapons )
		{
			if ( !isdefined( weap ) || weap == "" || weap == "none" )
			{
				continue;
			}

			// flare_mp is the tactical-insertion perk marker, zeroing its ammo makes the TI
			// unthrowable; knife/grenade are the zombie's actual weapons; stinger_mp is the
			// AA counterplay rocket - all of them keep their ammo
			if ( weap == "flare_mp" || issubstr( weap, "knife" ) || issubstr( weap, "grenade" ) || issubstr( weap, "stinger" ) )
			{
				continue;
			}

			if ( self getweaponammoclip( weap ) > 0 )
			{
				self setweaponammoclip( weap, 0 );
			}

			// the RESERVE too - a zeroed clip alone only makes the bot reload and keep firing
			// (stock zeroes both the same way: maps/mp/gametypes/oic.gsc:185)
			if ( self getweaponammostock( weap ) > 0 )
			{
				self setweaponammostock( weap, 0 );
			}

			disarmed++;
		}

		if ( disarmed > 0 )
		{
			setarchive( "printconsole", "INFECT: zombie " + self.name + " disarmed (" + disarmed + " guns)" );
		}

		return;
	}
}
