// bots_dodge.gsc - the damage-reaction layer this port was missing: a bot that takes
// damage dodges for a beat (strafe flips, a jump pulse, a crouch flick) instead of
// standing in the open getting shot. Pure script on top of the dll input dispatcher -
// +gostand, +crouch and botmovement flips are all in botcmd.c's verified button table.
//
// Cooperation:
//   - bots_movetowards() yields movement while self.bots_dodging is true (the burst
//     owns the movement keys for its duration)
//   - the aim layer keeps the view the whole time, so the bot jukes WHILE aiming at
//     its target (the human "strafe while shooting" pattern)
//   - BW-faithful tuning: the dodge chance scales with the skill preset's
//     behavior.strafe (the presets stay verbatim, this layer only reads them)

bots_dodge_spawn()
{
	self endon( "disconnect" );

	// a death can kill the burst thread with a stance bit still held in the dispatcher:
	// clear both so a respawned bot never starts crawling / holding a ghost jump
	slot = self getentitynumber();
	setarchive( "botaction", slot, "-crouch" );
	setarchive( "botaction", slot, "-gostand" );
	setarchive( "botmovement", slot, 0, 0 );   // a burst that died mid-dodge leaves fwd/right held: the respawned bot would auto-run into a wall

	self.bots_dodging = false;
	self thread bots_dodge_watch();
}

bots_dodge_watch()
{
	self endon( "death" );
	self endon( "disconnect" );

	lasthp = self.health;

	for ( ;; )
	{
		wait 0.2;

		if ( !isdefined( self.sessionstate ) || self.sessionstate != "playing" )
		{
			lasthp = self.health;
			continue;
		}

		hp = self.health;

		if ( isdefined( hp ) && isdefined( lasthp ) && hp < lasthp )
		{
			chance = 25;

			if ( isdefined( self.bots_skill ) && isdefined( self.bots_skill.behavior ) && isdefined( self.bots_skill.behavior.strafe ) )
			{
				chance = 25 + self.bots_skill.behavior.strafe;   // preset 1: ~25, preset 7: ~75
			}

			if ( randomint( 100 ) < chance )
			{
				self thread bots_dodge_burst();
				wait 1;   // at most one burst a second
			}
		}

		lasthp = hp;
	}
}

bots_dodge_burst()
{
	if ( isdefined( self.bots_dodging ) && self.bots_dodging )
	{
		return;
	}

	self endon( "death" );
	self endon( "disconnect" );

	self.bots_dodging = true;

	slot = self getentitynumber();
	end = gettime() + 600 + randomint( 600 );   // 0.6 .. 1.2 s
	dir = -127;

	if ( randomint( 2 ) )
	{
		dir = 127;
	}

	// INFECT-AWARE: an infected bot (axis in this config) keeps the rush while weaving -
	// a zombie that stops to juke is a zombie shot in the face. Survivors juke in place:
	// pure lateral strafe is the hardest shape to hit for a knifing zombie.
	rushing = isdefined( self.team ) && self.team == "axis";

	// jump out (gostand is edge-triggered: hold the bit for a frame, then release)
	if ( randomint( 100 ) < 40 )
	{
		setarchive( "botaction", slot, "+gostand" );
		wait 0.05;
		setarchive( "botaction", slot, "-gostand" );
	}

	while ( gettime() < end )
	{
		if ( !isdefined( self.sessionstate ) || self.sessionstate != "playing" )
		{
			break;
		}

		if ( rushing )
		{
			setarchive( "botmovement", slot, 127, dir );   // weave WHILE closing the distance
		}
		else
		{
			setarchive( "botmovement", slot, 0, dir );     // juke in place
		}

		wait 0.15 + randomint( 15 ) / 100.0;

		// the juke: flip the strafe most of the time
		if ( randomint( 100 ) < 60 )
		{
			dir = dir * -1;
		}

		// the crouch flick (a dodge is also a hard shot to land on)
		if ( !rushing && randomint( 100 ) < 20 )
		{
			// survivors only: a crouching zombie is a slow zombie
			setarchive( "botaction", slot, "+crouch" );
			wait 0.3;
			setarchive( "botaction", slot, "-crouch" );
		}
	}

	setarchive( "botmovement", slot, 0, 0 );
	setarchive( "botaction", slot, "-crouch" );
	self.bots_dodging = false;
}
