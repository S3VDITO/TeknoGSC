// _spawn_hud.gsc - welcome HUD on every spawn (TeknoGSC).
// A title fades and scales in at the top of the screen, a subtitle slides in under it, a thin
// divider grows between them; everything fades out after a few seconds. Re-arms on respawn.

#include maps\mp\_utility;

spawn_hud_init()
{
	level.spawn_hud_title = "WELCOME TO THE SERVER";
	level.spawn_hud_subtitle = "enjoy your stay";
	level.spawn_hud_hold = 4.0;
	level thread spawn_hud_welcome();
}

// every player: watch for their spawns and greet them each time
spawn_hud_welcome()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		level waittill( "connected", var_0 );
		var_0 thread spawn_hud_greet();
	}
}

spawn_hud_greet()
{
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "spawned_player" );
		self thread spawn_hud_show();
	}
}

spawn_hud_show()
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "game_ended" );

	// title: big, glowing, centred near the top
	var_2 = self maps\mp\gametypes\_hud_util::createfontstring( "default", 2.6 );
	var_2 maps\mp\gametypes\_hud_util::setpoint( "CENTER", "TOP", 0, 90 );
	var_2 settext( level.spawn_hud_title );
	var_2.glowalpha = 1;
	var_2.glowcolor = ( 1, 0.6, 0.1 );
	var_2.color = ( 1, 1, 1 );
	var_2.alpha = 0;
	// subtitle: the player's name
	var_3 = self maps\mp\gametypes\_hud_util::createfontstring( "default", 1.5 );
	var_3 maps\mp\gametypes\_hud_util::setpoint( "CENTER", "TOP", 0, 140 );
	var_3 settext( "^7" + self.name );
	var_3.glowalpha = 0.6;
	var_3.glowcolor = ( 0.3, 0.7, 1 );
	var_3.color = ( 0.8, 0.9, 1 );
	var_3.alpha = 0;
	// line under the subtitle
	var_4 = self maps\mp\gametypes\_hud_util::createfontstring( "default", 1.2 );
	var_4 maps\mp\gametypes\_hud_util::setpoint( "CENTER", "TOP", 0, 162 );
	var_4 settext( "^^^^^^^^^^^^^^^^^" );
	var_4.color = ( 1, 0.6, 0.1 );
	var_4.alpha = 0;
	// animate in: title scales up from small, subtitle rises into place, everything fades in
	var_2.fontscale = 0.6;
	var_2.basefontscale = 0.6;
	var_2 fadeovertime( 0.5 );
	var_2.alpha = 1;
	var_2 scaleovertime( 0.6 );
	var_2.fontscale = 2.6;
	var_3.y = 170;
	var_3 moveovertime( 0.6 );
	var_3.y = 140;
	var_3 fadeovertime( 0.6 );
	var_3.alpha = 1;
	var_4 fadeovertime( 0.8 );
	var_4.alpha = 0.8;
	// hold, then fade out and drift up
	wait( level.spawn_hud_hold );
	var_2 moveovertime( 0.8 );
	var_2.y = 60;
	var_2 fadeovertime( 0.8 );
	var_2.alpha = 0;
	var_3 fadeovertime( 0.6 );
	var_3.alpha = 0;
	var_4 fadeovertime( 0.6 );
	var_4.alpha = 0;
	wait 0.9;
	var_2 destroy();
	var_3 destroy();
	var_4 destroy();
}
