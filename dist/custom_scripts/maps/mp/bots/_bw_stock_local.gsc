// _bw_stock_local.gsc - LOCAL copies of stock script functions used by the iw5bw split (transitive).
// Calls are rewritten to maps\mp\bots\_bw_stock_local::<func>; engine builtins resolve natively.

// --- maps/mp/gametypes/_gamelogic::pausetimer ---
pausetimer()
{
    level.timerstoppedforgamemode = 1;
    updatetimerpausedness();
}

// --- maps/mp/gametypes/_gamelogic::updatetimerpausedness ---
updatetimerpausedness()
{
    var_0 = level.timerstoppedforgamemode || isdefined( level.hostmigrationtimer );

    if ( !maps\mp\_utility::gameflag( "prematch_done" ) )
        var_0 = 0;

    if ( !level.timerstopped && var_0 )
    {
        level.timerstopped = 1;
        level.timerpausetime = gettime();
    }
    else if ( level.timerstopped && !var_0 )
    {
        level.timerstopped = 0;
        level.discardtime += gettime() - level.timerpausetime;
    }
}

// --- maps/mp/_utility::gameflag ---
gameflag( var_0 )
{
    return game["flags"][var_0];
}

// --- maps/mp/gametypes/_gameobjects::disableobject ---
disableobject()
{
    self notify( "disabled" );

    if ( self.type == "carryObject" )
    {
        if ( isdefined( self.carrier ) )
            self.carrier takeobject( self );

        for ( var_0 = 0; var_0 < self.visuals.size; var_0++ )
            self.visuals[var_0] hide();
    }

    self.trigger common_scripts\utility::trigger_off();
    setvisibleteam( "none" );
}

// --- maps/mp/gametypes/_gameobjects::takeobject ---
takeobject( var_0 )
{
    if ( isdefined( self.carryicon ) )
        self.carryicon maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( self ) )
        self.carryobject = undefined;

    self notify( "drop_object" );

    if ( var_0.triggertype == "proximity" )
        thread pickupobjectdelay( var_0.trigger.origin );

    if ( maps\mp\_utility::isreallyalive( self ) && !var_0.allowweapons )
        common_scripts\utility::_enableweapon();
}

// --- maps/mp/gametypes/_gameobjects::pickupobjectdelay ---
pickupobjectdelay( var_0 )
{
    level endon( "game_ended" );
    self endon( "death" );
    self endon( "disconnect" );
    self.canpickupobject = 0;

    for (;;)
    {
        if ( distancesquared( self.origin, var_0 ) > 4096 )
            break;

        wait 0.2;
    }

    self.canpickupobject = 1;
}

// --- maps/mp/_utility::isreallyalive ---
isreallyalive( var_0 )
{
    if ( isalive( var_0 ) && !isdefined( var_0.fauxdead ) )
        return 1;

    return 0;
}

// --- common_scripts/utility::_enableweapon ---
_enableweapon()
{
    self.disabledweapon--;

    if ( !self.disabledweapon )
        self enableweapons();
}

// --- maps/mp/gametypes/_gameobjects::setvisibleteam ---
setvisibleteam( var_0 )
{
    self.visibleteam = var_0;
    updatecompassicons();
    updateworldicons();
}

// --- maps/mp/gametypes/_gameobjects::updatecompassicons ---
updatecompassicons()
{
    if ( self.visibleteam == "any" )
    {
        updatecompassicon( "friendly", 1 );
        updatecompassicon( "enemy", 1 );
    }
    else if ( self.visibleteam == "friendly" )
    {
        updatecompassicon( "friendly", 1 );
        updatecompassicon( "enemy", 0 );
    }
    else if ( self.visibleteam == "enemy" )
    {
        updatecompassicon( "friendly", 0 );
        updatecompassicon( "enemy", 1 );
    }
    else
    {
        updatecompassicon( "friendly", 0 );
        updatecompassicon( "enemy", 0 );
    }
}

// --- maps/mp/gametypes/_gameobjects::updatecompassicon ---
updatecompassicon( var_0, var_1 )
{
    var_2 = getupdateteams( var_0 );

    for ( var_3 = 0; var_3 < var_2.size; var_3++ )
    {
        var_4 = var_1;

        if ( !var_4 && shouldshowcompassduetoradar( var_2[var_3] ) )
            var_4 = 1;

        var_5 = self.objidallies;

        if ( var_2[var_3] == "axis" )
            var_5 = self.objidaxis;

        if ( !isdefined( self.compassicons[var_0] ) || !var_4 )
        {
            objective_state( var_5, "invisible" );
            continue;
        }

        objective_icon( var_5, self.compassicons[var_0] );
        objective_state( var_5, "active" );

        if ( self.type == "carryObject" )
        {
            if ( maps\mp\_utility::isreallyalive( self.carrier ) && !shouldpingobject( var_0 ) )
            {
                objective_onentity( var_5, self.carrier );
                continue;
            }

            objective_position( var_5, self.curorigin );
        }
    }
}

// --- maps/mp/gametypes/_gameobjects::getupdateteams ---
getupdateteams( var_0 )
{
    var_1 = [];

    if ( var_0 == "friendly" )
    {
        if ( isfriendlyteam( "allies" ) )
            var_1[0] = "allies";
        else if ( isfriendlyteam( "axis" ) )
            var_1[0] = "axis";
    }
    else if ( var_0 == "enemy" )
    {
        if ( !isfriendlyteam( "allies" ) )
            var_1[var_1.size] = "allies";

        if ( !isfriendlyteam( "axis" ) )
            var_1[var_1.size] = "axis";
    }

    return var_1;
}

// --- maps/mp/gametypes/_gameobjects::isfriendlyteam ---
isfriendlyteam( var_0 )
{
    if ( self.ownerteam == "any" )
        return 1;

    if ( self.ownerteam == var_0 )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_gameobjects::shouldshowcompassduetoradar ---
shouldshowcompassduetoradar( var_0 )
{
    if ( !isdefined( self.carrier ) )
        return 0;

    if ( self.carrier maps\mp\_utility::_hasperk( "specialty_gpsjammer" ) )
        return 0;

    return getteamradar( var_0 );
}

// --- maps/mp/_utility::_hasperk ---
_hasperk( var_0 )
{
    if ( isdefined( self.perks[var_0] ) )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_gameobjects::shouldpingobject ---
shouldpingobject( var_0 )
{
    if ( var_0 == "friendly" && self.objidpingfriendly )
        return 1;
    else if ( var_0 == "enemy" && self.objidpingenemy )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_gameobjects::updateworldicons ---
updateworldicons()
{
    if ( self.visibleteam == "any" )
    {
        updateworldicon( "friendly", 1 );
        updateworldicon( "enemy", 1 );
    }
    else if ( self.visibleteam == "friendly" )
    {
        updateworldicon( "friendly", 1 );
        updateworldicon( "enemy", 0 );
    }
    else if ( self.visibleteam == "enemy" )
    {
        updateworldicon( "friendly", 0 );
        updateworldicon( "enemy", 1 );
    }
    else
    {
        updateworldicon( "friendly", 0 );
        updateworldicon( "enemy", 0 );
    }
}

// --- maps/mp/gametypes/_gameobjects::updateworldicon ---
updateworldicon( var_0, var_1 )
{
    if ( !isdefined( self.worldicons[var_0] ) )
        var_1 = 0;

    var_2 = getupdateteams( var_0 );

    for ( var_3 = 0; var_3 < var_2.size; var_3++ )
    {
        var_4 = "objpoint_" + var_2[var_3] + "_" + self.entnum;
        var_5 = maps\mp\gametypes\_objpoints::getobjpointbyname( var_4 );
        var_5 notify( "stop_flashing_thread" );
        var_5 thread maps\mp\gametypes\_objpoints::stopflashing();

        if ( var_1 )
        {
            var_5 setshader( self.worldicons[var_0], level.objpointsize, level.objpointsize );
            var_5 fadeovertime( 0.05 );
            var_5.alpha = var_5.basealpha;
            var_5.isshown = 1;

            if ( isdefined( self.compassicons[var_0] ) )
                var_5 setwaypoint( 1, 1 );
            else
                var_5 setwaypoint( 1, 0 );

            if ( self.type == "carryObject" )
            {
                if ( isdefined( self.carrier ) && !shouldpingobject( var_0 ) )
                    var_5 settargetent( self.carrier );
                else
                    var_5 cleartargetent();
            }
        }
        else
        {
            var_5 fadeovertime( 0.05 );
            var_5.alpha = 0;
            var_5.isshown = 0;
            var_5 cleartargetent();
        }

        var_5 thread hideworldiconongameend();
    }
}

// --- maps/mp/gametypes/_gameobjects::hideworldiconongameend ---
hideworldiconongameend()
{
    self notify( "hideWorldIconOnGameEnd" );
    self endon( "hideWorldIconOnGameEnd" );
    self endon( "death" );
    level waittill( "game_ended" );

    if ( isdefined( self ) )
        self.alpha = 0;
}

// --- maps/mp/gametypes/_objpoints::getobjpointbyname ---
getobjpointbyname( var_0 )
{
    if ( isdefined( level.objpoints[var_0] ) )
        return level.objpoints[var_0];
    else
        return undefined;
}

// --- maps/mp/gametypes/_objpoints::stopflashing ---
stopflashing()
{
    if ( !self.isflashing )
        return;

    self.isflashing = 0;
}

// --- common_scripts/utility::trigger_off ---
trigger_off( var_0, var_1 )
{
    if ( isdefined( var_0 ) && isdefined( var_1 ) )
    {
        var_2 = getentarray( var_0, var_1 );
        array_thread( var_2, ::trigger_off_proc );
    }
    else
        trigger_off_proc();
}

// --- common_scripts/utility::array_thread ---
array_thread( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9, var_10 )
{
    if ( !isdefined( var_2 ) )
    {
        foreach ( var_12 in var_0 )
            var_12 thread [[ var_1 ]]();
    }
    else
    {
        if ( !isdefined( var_3 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2 );

            return;
        }

        if ( !isdefined( var_4 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3 );

            return;
        }

        if ( !isdefined( var_5 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3, var_4 );

            return;
        }

        if ( !isdefined( var_6 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3, var_4, var_5 );

            return;
        }

        if ( !isdefined( var_7 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3, var_4, var_5, var_6 );

            return;
        }

        if ( !isdefined( var_8 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3, var_4, var_5, var_6, var_7 );

            return;
        }

        if ( !isdefined( var_9 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3, var_4, var_5, var_6, var_7, var_8 );

            return;
        }

        if ( !isdefined( var_10 ) )
        {
            foreach ( var_12 in var_0 )
                var_12 thread [[ var_1 ]]( var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 );

            return;
        }

        foreach ( var_12 in var_0 )
            var_12 thread [[ var_1 ]]( var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9, var_10 );
    }
}

// --- common_scripts/utility::trigger_off_proc ---
trigger_off_proc()
{
    if ( !isdefined( self.realorigin ) )
        self.realorigin = self.origin;

    if ( self.origin == self.realorigin )
        self.origin += ( 0.0, 0.0, -10000.0 );

    self.trigger_off = 1;
}

// --- maps/mp/gametypes/_class::table_getweaponreticle ---
table_getweaponreticle( var_0, var_1, var_2 )
{
    return "none";
}

// --- maps/mp/_utility::allowteamchoice ---
allowteamchoice()
{
    var_0 = int( tablelookup( "mp/gametypesTable.csv", 0, level.gametype, 4 ) );
    return var_0;
}

// --- maps/mp/gametypes/_class::_detachall ---
_detachall()
{
    if ( isdefined( self.hasriotshield ) && self.hasriotshield )
    {
        if ( self.hasriotshieldequipped && ( !isdefined( self.hasriotshieldhidden ) || self.hasriotshieldhidden == 0 ) )
        {
            self detachshieldmodel( "weapon_riot_shield_mp", "tag_weapon_left" );
            self.hasriotshieldequipped = 0;
        }
        else
            self detachshieldmodel( "weapon_riot_shield_mp", "tag_shield_back" );

        self.hasriotshield = 0;
    }

    self detachall();
}

// --- maps/mp/gametypes/_class::cac_getweaponcamo ---
cac_getweaponcamo( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "weaponSetups", var_1, "camo" );
}

// --- maps/mp/gametypes/_class::cac_getcustomclassloc ---
cac_getcustomclassloc()
{
    if ( getdvarint( "xblive_privatematch" ) )
        return "privateMatchCustomClasses";
    else
        return "customClasses";
}

// --- maps/mp/gametypes/_gamescore::getwinningteam ---
getwinningteam()
{
    if ( game["teamScores"]["allies"] > game["teamScores"]["axis"] )
        return "allies";
    else if ( game["teamScores"]["allies"] < game["teamScores"]["axis"] )
        return "axis";

    return "none";
}

// --- maps/mp/gametypes/_spawnlogic::getspawnpointarray ---
getspawnpointarray( var_0 )
{
    var_1 = getentarray( var_0, "classname" );

    if ( !isdefined( level.extraspawnpoints ) || !isdefined( level.extraspawnpoints[var_0] ) )
        return var_1;

    for ( var_2 = 0; var_2 < level.extraspawnpoints[var_0].size; var_2++ )
        var_1[var_1.size] = level.extraspawnpoints[var_0][var_2];

    return var_1;
}

// --- maps/mp/gametypes/sd::sd_endgame ---
sd_endgame( var_0, var_1 )
{
    level.finalkillcam_winner = var_0;

    if ( var_1 == game["strings"]["target_destroyed"] || var_1 == game["strings"]["bomb_defused"] )
    {
        var_2 = 1;

        foreach ( var_4 in level.bombzones )
        {
            if ( isdefined( level.finalkillcam_killcamentityindex[var_0] ) && level.finalkillcam_killcamentityindex[var_0] == var_4.killcamentnum )
            {
                var_2 = 0;
                break;
            }
        }

        if ( var_2 )
            maps\mp\gametypes\_damage::erasefinalkillcam();
    }

    thread maps\mp\gametypes\_gamelogic::endgame( var_0, var_1 );
}

// --- maps/mp/gametypes/_damage::erasefinalkillcam ---
erasefinalkillcam()
{
    level.finalkillcam_delay["axis"] = undefined;
    level.finalkillcam_victim["axis"] = undefined;
    level.finalkillcam_attacker["axis"] = undefined;
    level.finalkillcam_attackernum["axis"] = undefined;
    level.finalkillcam_killcamentityindex["axis"] = undefined;
    level.finalkillcam_killcamentitystarttime["axis"] = undefined;
    level.finalkillcam_sweapon["axis"] = undefined;
    level.finalkillcam_deathtimeoffset["axis"] = undefined;
    level.finalkillcam_psoffsettime["axis"] = undefined;
    level.finalkillcam_timerecorded["axis"] = undefined;
    level.finalkillcam_timegameended["axis"] = undefined;
    level.finalkillcam_delay["allies"] = undefined;
    level.finalkillcam_victim["allies"] = undefined;
    level.finalkillcam_attacker["allies"] = undefined;
    level.finalkillcam_attackernum["allies"] = undefined;
    level.finalkillcam_killcamentityindex["allies"] = undefined;
    level.finalkillcam_killcamentitystarttime["allies"] = undefined;
    level.finalkillcam_sweapon["allies"] = undefined;
    level.finalkillcam_deathtimeoffset["allies"] = undefined;
    level.finalkillcam_psoffsettime["allies"] = undefined;
    level.finalkillcam_timerecorded["allies"] = undefined;
    level.finalkillcam_timegameended["allies"] = undefined;
    level.finalkillcam_delay["none"] = undefined;
    level.finalkillcam_victim["none"] = undefined;
    level.finalkillcam_attacker["none"] = undefined;
    level.finalkillcam_attackernum["none"] = undefined;
    level.finalkillcam_killcamentityindex["none"] = undefined;
    level.finalkillcam_killcamentitystarttime["none"] = undefined;
    level.finalkillcam_sweapon["none"] = undefined;
    level.finalkillcam_deathtimeoffset["none"] = undefined;
    level.finalkillcam_psoffsettime["none"] = undefined;
    level.finalkillcam_timerecorded["none"] = undefined;
    level.finalkillcam_timegameended["none"] = undefined;
    level.finalkillcam_winner = undefined;
}

// --- maps/mp/gametypes/_gamelogic::endgame ---
endgame( var_0, var_1, var_2 )
{
    if ( !isdefined( var_2 ) )
        var_2 = 0;

    if ( game["state"] == "postgame" || level.gameended && ( !isdefined( level.gtnw ) || !level.gtnw ) )
        return;

    game["state"] = "postgame";
    level.gameendtime = gettime();
    level.gameended = 1;
    level.ingraceperiod = 0;
    level notify( "game_ended", var_0 );
    maps\mp\_utility::levelflagset( "game_over" );
    maps\mp\_utility::levelflagset( "block_notifies" );
    common_scripts\utility::waitframe();
    setgameendtime( 0 );
    var_3 = getmatchdata( "gameLength" );
    var_3 += int( maps\mp\_utility::getsecondspassed() );
    setmatchdata( "gameLength", var_3 );
    maps\mp\gametypes\_playerlogic::printpredictedspawnpointcorrectness();

    if ( isdefined( var_0 ) && isstring( var_0 ) && var_0 == "overtime" )
    {
        level.finalkillcam_winner = "none";
        endgameovertime( var_0, var_1 );
        return;
    }

    if ( isdefined( var_0 ) && isstring( var_0 ) && var_0 == "halftime" )
    {
        level.finalkillcam_winner = "none";
        endgamehalftime();
        return;
    }

    if ( isdefined( level.finalkillcam_winner ) )
        level.finalkillcam_timegameended[level.finalkillcam_winner] = maps\mp\_utility::getsecondspassed();

    game["roundsPlayed"]++;

    if ( level.teambased )
    {
        if ( var_0 == "axis" || var_0 == "allies" )
            game["roundsWon"][var_0]++;

        maps\mp\gametypes\_gamescore::updateteamscore( "axis" );
        maps\mp\gametypes\_gamescore::updateteamscore( "allies" );
    }
    else if ( isdefined( var_0 ) && isplayer( var_0 ) )
        game["roundsWon"][var_0.guid]++;

    maps\mp\gametypes\_gamescore::updateplacement();
    rankedmatchupdates( var_0 );

    foreach ( var_5 in level.players )
    {
        var_5 setclientdvar( "ui_opensummary", 1 );

        if ( maps\mp\_utility::wasonlyround() || maps\mp\_utility::waslastround() )
            var_5 maps\mp\killstreaks\_killstreaks::clearkillstreaks();
    }

    setdvar( "g_deadChat", 1 );
    setdvar( "ui_allow_teamchange", 0 );

    foreach ( var_5 in level.players )
    {
        var_5 thread freezeplayerforroundend( 1.0 );
        var_5 thread roundenddof( 4.0 );
        var_5 freegameplayhudelems();
        var_5 setclientdvars( "cg_everyoneHearsEveryone", 1 );
        var_5 setclientdvars( "cg_drawSpectatorMessages", 0, "g_compassShowEnemies", 0, "cg_fovScale", 1 );

        if ( var_5.pers["team"] == "spectator" )
            var_5 thread maps\mp\gametypes\_playerlogic::spawnintermission();
    }

    if ( !var_2 )
        visionsetnaked( "mpOutro", 0.5 );

    if ( !maps\mp\_utility::wasonlyround() && !var_2 )
    {
        setdvar( "scr_gameended", 2 );
        displayroundend( var_0, var_1 );

        if ( isdefined( level.finalkillcam_winner ) )
        {
            foreach ( var_5 in level.players )
                var_5 notify( "reset_outcome" );

            level notify( "game_cleanup" );
            waittillfinalkillcamdone();
        }

        if ( !maps\mp\_utility::waslastround() )
        {
            maps\mp\_utility::levelflagclear( "block_notifies" );

            if ( checkroundswitch() )
                displayroundswitch();

            foreach ( var_5 in level.players )
                var_5.pers["stats"] = var_5.stats;

            level notify( "restarting" );
            game["state"] = "playing";
            map_restart( 1 );
            return;
        }

        if ( !level.forcedend )
            var_1 = updateendreasontext( var_0 );
    }

    if ( var_1 == game["strings"]["time_limit_reached"] )
        setdvar( "scr_gameended", 3 );
    else
    {
        switch ( level.gametype )
        {
            case "koth":
            case "sab":
            case "sd":
            case "dom":
            case "ctf":
            case "conf":
                setdvar( "scr_gameended", 4 );
                break;
            default:
                setdvar( "scr_gameended", 1 );
                break;
        }
    }

    if ( !isdefined( game["clientMatchDataDef"] ) )
    {
        game["clientMatchDataDef"] = "mp/clientmatchdata.def";
        setclientmatchdatadef( game["clientMatchDataDef"] );
    }

    maps\mp\gametypes\_missions::roundend( var_0 );
    displaygameend( var_0, var_1 );

    if ( isdefined( level.finalkillcam_winner ) && maps\mp\_utility::wasonlyround() )
    {
        foreach ( var_5 in level.players )
            var_5 notify( "reset_outcome" );

        level notify( "game_cleanup" );
        waittillfinalkillcamdone();
    }

    maps\mp\_utility::levelflagclear( "block_notifies" );
    level.intermission = 1;
    level notify( "spawning_intermission" );

    foreach ( var_5 in level.players )
    {
        var_5 closepopupmenu();
        var_5 closeingamemenu();
        var_5 notify( "reset_outcome" );
        var_5 thread maps\mp\gametypes\_playerlogic::spawnintermission();
    }

    processlobbydata();
    wait 1.0;
    checkforpersonalbests();

    if ( level.teambased )
    {
        if ( var_0 == "axis" || var_0 == "allies" )
            setmatchdata( "victor", var_0 );
        else
            setmatchdata( "victor", "none" );

        setmatchdata( "alliesScore", getteamscore( "allies" ) );
        setmatchdata( "axisScore", getteamscore( "axis" ) );
    }
    else
        setmatchdata( "victor", "none" );

    setmatchdata( "host", level.sendmatchdata );
    sendmatchdata();

    foreach ( var_5 in level.players )
        var_5.pers["stats"] = var_5.stats;

    if ( !var_2 && !level.postgamenotifies )
    {
        if ( !maps\mp\_utility::wasonlyround() )
            wait 6.0;
        else
            wait 3.0;
    }
    else
        wait(min( 10.0, 4.0 + level.postgamenotifies ));

    level notify( "exitLevel_called" );
    exitlevel( 0 );
}

// --- maps/mp/gametypes/_gamelogic::endgameovertime ---
endgameovertime( var_0, var_1 )
{
    visionsetnaked( "mpOutro", 0.5 );
    setdvar( "scr_gameended", 3 );

    foreach ( var_3 in level.players )
    {
        var_3 thread freezeplayerforroundend( 0 );
        var_3 thread roundenddof( 4.0 );
        var_3 freegameplayhudelems();
        var_3 setclientdvars( "cg_everyoneHearsEveryone", 1 );
        var_3 setclientdvars( "cg_drawSpectatorMessages", 0, "g_compassShowEnemies", 0 );

        if ( var_3.pers["team"] == "spectator" )
            var_3 thread maps\mp\gametypes\_playerlogic::spawnintermission();
    }

    level notify( "round_switch", "overtime" );

    foreach ( var_3 in level.players )
    {
        if ( isdefined( var_3.connectedpostgame ) || var_3.pers["team"] == "spectator" )
            continue;

        if ( level.teambased )
        {
            var_3 thread maps\mp\gametypes\_hud_message::teamoutcomenotify( var_0, 0, var_1 );
            continue;
        }

        var_3 thread maps\mp\gametypes\_hud_message::outcomenotify( var_0, var_1 );
    }

    roundendwait( level.roundenddelay, 0 );

    if ( isdefined( level.finalkillcam_winner ) )
    {
        level.finalkillcam_timegameended[level.finalkillcam_winner] = maps\mp\_utility::getsecondspassed();

        foreach ( var_3 in level.players )
            var_3 notify( "reset_outcome" );

        level notify( "game_cleanup" );
        waittillfinalkillcamdone();
    }

    game["status"] = "overtime";
    level notify( "restarting" );
    game["state"] = "playing";
    map_restart( 1 );
}

// --- maps/mp/gametypes/_gamelogic::freezeplayerforroundend ---
freezeplayerforroundend( var_0 )
{
    self endon( "disconnect" );
    maps\mp\_utility::clearlowermessages();

    if ( !isdefined( var_0 ) )
        var_0 = 0.05;

    self closepopupmenu();
    self closeingamemenu();
    wait(var_0);
    maps\mp\_utility::freezecontrolswrapper( 1 );
}

// --- maps/mp/_utility::clearlowermessages ---
clearlowermessages()
{
    for ( var_0 = 0; var_0 < self.lowermessages.size; var_0++ )
        self.lowermessages[var_0] = undefined;

    if ( !isdefined( self.lowermessage ) )
        return;

    updatelowermessage();
}

// --- maps/mp/_utility::updatelowermessage ---
updatelowermessage()
{
    var_0 = getlowermessage();

    if ( !isdefined( var_0 ) )
    {
        self.lowermessage.alpha = 0;
        self.lowertimer.alpha = 0;
    }
    else
    {
        self.lowermessage settext( var_0.text );
        self.lowermessage.alpha = 0.85;
        self.lowertimer.alpha = 1;
        self.lowermessage.hidewhenindemo = var_0.hidewhenindemo;

        if ( var_0.shouldfade )
        {
            self.lowermessage fadeovertime( min( var_0.fadetoalphatime, 60 ) );
            self.lowermessage.alpha = var_0.fadetoalpha;
        }

        if ( var_0.time > 0 && var_0.showtimer )
            self.lowertimer settimer( max( var_0.time - ( gettime() - var_0.addtime ) / 1000, 0.1 ) );
        else
        {
            if ( var_0.time > 0 && !var_0.showtimer )
            {
                self.lowertimer settext( "" );
                self.lowermessage fadeovertime( min( var_0.time, 60 ) );
                self.lowermessage.alpha = 0;
                thread clearondeath( var_0 );
                thread clearafterfade( var_0 );
                return;
            }

            self.lowertimer settext( "" );
        }
    }
}

// --- maps/mp/_utility::getlowermessage ---
getlowermessage()
{
    return self.lowermessages[0];
}

// --- maps/mp/_utility::clearondeath ---
clearondeath( var_0 )
{
    self notify( "message_cleared" );
    self endon( "message_cleared" );
    self endon( "disconnect" );
    level endon( "game_ended" );
    self waittill( "death" );
    clearlowermessage( var_0.name );
}

// --- maps/mp/_utility::clearlowermessage ---
clearlowermessage( var_0 )
{
    removelowermessage( var_0 );
    updatelowermessage();
}

// --- maps/mp/_utility::removelowermessage ---
removelowermessage( var_0 )
{
    if ( isdefined( self.lowermessages ) )
    {
        for ( var_1 = self.lowermessages.size; var_1 > 0; var_1-- )
        {
            if ( self.lowermessages[var_1 - 1].name != var_0 )
                continue;

            var_2 = self.lowermessages[var_1 - 1];

            for ( var_3 = var_1; var_3 < self.lowermessages.size; var_3++ )
            {
                if ( isdefined( self.lowermessages[var_3] ) )
                    self.lowermessages[var_3 - 1] = self.lowermessages[var_3];
            }

            self.lowermessages[self.lowermessages.size - 1] = undefined;
        }

        sortlowermessages();
    }
}

// --- maps/mp/_utility::sortlowermessages ---
sortlowermessages()
{
    for ( var_0 = 1; var_0 < self.lowermessages.size; var_0++ )
    {
        var_1 = self.lowermessages[var_0];
        var_2 = var_1.priority;

        for ( var_3 = var_0 - 1; var_3 >= 0 && var_2 > self.lowermessages[var_3].priority; var_3-- )
            self.lowermessages[var_3 + 1] = self.lowermessages[var_3];

        self.lowermessages[var_3 + 1] = var_1;
    }
}

// --- maps/mp/_utility::clearafterfade ---
clearafterfade( var_0 )
{
    wait(var_0.time);
    clearlowermessage( var_0.name );
    self notify( "message_cleared" );
}

// --- maps/mp/_utility::freezecontrolswrapper ---
freezecontrolswrapper( var_0 )
{
    if ( isdefined( level.hostmigrationtimer ) )
    {
        self freezecontrols( 1 );
        return;
    }

    self freezecontrols( var_0 );
}

// --- maps/mp/gametypes/_gamelogic::roundenddof ---
roundenddof( var_0 )
{
    self setdepthoffield( 0, 128, 512, 4000, 6, 1.8 );
}

// --- maps/mp/gametypes/_gamelogic::freegameplayhudelems ---
freegameplayhudelems()
{
    if ( isdefined( self.perkicon ) )
    {
        if ( isdefined( self.perkicon[0] ) )
        {
            self.perkicon[0] maps\mp\gametypes\_hud_util::destroyelem();
            self.perkname[0] maps\mp\gametypes\_hud_util::destroyelem();
        }

        if ( isdefined( self.perkicon[1] ) )
        {
            self.perkicon[1] maps\mp\gametypes\_hud_util::destroyelem();
            self.perkname[1] maps\mp\gametypes\_hud_util::destroyelem();
        }

        if ( isdefined( self.perkicon[2] ) )
        {
            self.perkicon[2] maps\mp\gametypes\_hud_util::destroyelem();
            self.perkname[2] maps\mp\gametypes\_hud_util::destroyelem();
        }
    }

    self notify( "perks_hidden" );
    self.lowermessage maps\mp\gametypes\_hud_util::destroyelem();
    self.lowertimer maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( self.proxbar ) )
        self.proxbar maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( self.proxbartext ) )
        self.proxbartext maps\mp\gametypes\_hud_util::destroyelem();
}

// --- maps/mp/gametypes/_gamelogic::roundendwait ---
roundendwait( var_0, var_1 )
{
    var_2 = 0;

    while ( !var_2 )
    {
        var_3 = level.players;
        var_2 = 1;

        foreach ( var_5 in var_3 )
        {
            if ( !isdefined( var_5.doingsplash ) )
                continue;

            if ( !var_5 maps\mp\gametypes\_hud_message::isdoingsplash() )
                continue;

            var_2 = 0;
        }

        wait 0.5;
    }

    if ( !var_1 )
    {
        wait(var_0);
        level notify( "round_end_finished" );
        return;
    }

    wait(var_0 / 2);
    level notify( "give_match_bonus" );
    wait(var_0 / 2);
    var_2 = 0;

    while ( !var_2 )
    {
        var_3 = level.players;
        var_2 = 1;

        foreach ( var_5 in var_3 )
        {
            if ( !isdefined( var_5.doingsplash ) )
                continue;

            if ( !var_5 maps\mp\gametypes\_hud_message::isdoingsplash() )
                continue;

            var_2 = 0;
        }

        wait 0.5;
    }

    level notify( "round_end_finished" );
}

// --- maps/mp/gametypes/_hud_message::isdoingsplash ---
isdoingsplash()
{
    if ( isdefined( self.doingsplash[0] ) )
        return 1;

    if ( isdefined( self.doingsplash[1] ) )
        return 1;

    if ( isdefined( self.doingsplash[2] ) )
        return 1;

    if ( isdefined( self.doingsplash[3] ) )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_gamelogic::waittillfinalkillcamdone ---
waittillfinalkillcamdone()
{
    if ( !isdefined( level.finalkillcam_winner ) )
        return 0;

    level waittill( "final_killcam_done" );
    return 1;
}

// --- maps/mp/gametypes/_playerlogic::spawnintermission ---
spawnintermission()
{
    self endon( "disconnect" );
    self notify( "spawned" );
    self notify( "end_respawn" );
    setspawnvariables();
    self closepopupmenu();
    self closeingamemenu();
    maps\mp\_utility::clearlowermessages();
    maps\mp\_utility::freezecontrolswrapper( 1 );
    self setclientdvar( "cg_everyoneHearsEveryone", 1 );

    if ( level.rankedmatch && ( self.postgamepromotion || self.pers["postGameChallenges"] ) )
    {
        if ( self.postgamepromotion )
            self playlocalsound( "mp_level_up" );
        else
            self playlocalsound( "mp_challenge_complete" );

        if ( self.postgamepromotion > level.postgamenotifies )
            level.postgamenotifies = 1;

        if ( self.pers["postGameChallenges"] > level.postgamenotifies )
            level.postgamenotifies = self.pers["postGameChallenges"];

        self closepopupmenu();
        self closeingamemenu();
        self openmenu( game["menu_endgameupdate"] );
        var_0 = 4.0 + min( self.pers["postGameChallenges"], 3 );

        while ( var_0 )
        {
            wait 0.25;
            var_0 -= 0.25;
            self openmenu( game["menu_endgameupdate"] );
        }

        self closemenu( game["menu_endgameupdate"] );
    }

    self.sessionstate = "intermission";
    maps\mp\_utility::clearkillcamstate();
    self.friendlydamage = undefined;
    var_1 = getentarray( "mp_global_intermission", "classname" );
    var_2 = var_1[0];
    self spawn( var_2.origin, var_2.angles );
    checkpredictedspawnpointcorrectness( var_2.origin );
    self setdepthoffield( 0, 128, 512, 4000, 6, 1.8 );
}

// --- maps/mp/gametypes/_playerlogic::setspawnvariables ---
setspawnvariables()
{
    self stopshellshock();
    self stoprumble( "damage_heavy" );
}

// --- maps/mp/gametypes/_playerlogic::checkpredictedspawnpointcorrectness ---
checkpredictedspawnpointcorrectness( var_0 )
{
    self notify( "used_predicted_spawnpoint" );
    self.predictedspawnpoint = undefined;
}

// --- maps/mp/_utility::clearkillcamstate ---
clearkillcamstate()
{
    self.forcespectatorclient = -1;
    self.killcamentity = -1;
    self.archivetime = 0;
    self.psoffsettime = 0;
}

// --- maps/mp/gametypes/_hud_message::teamoutcomenotify ---
teamoutcomenotify( var_0, var_1, var_2 )
{
    self endon( "disconnect" );
    self notify( "reset_outcome" );
    wait 0.5;
    var_3 = self.pers["team"];

    if ( !isdefined( var_3 ) || var_3 != "allies" && var_3 != "axis" )
        var_3 = "allies";

    while ( isdoingsplash() )
        wait 0.05;

    self endon( "reset_outcome" );

    if ( level.splitscreen || self issplitscreenplayer() )
    {
        var_4 = 1;
        var_5 = -76;
        var_6 = 0.667;
        var_7 = 12;
        var_8 = 0.833;
        var_9 = 46;
        var_10 = 40;
        var_11 = 30;
        var_12 = 0;
        var_13 = 60;
        var_14 = "hudbig";
    }
    else
    {
        var_4 = 1.5;
        var_5 = -134;
        var_6 = 1.0;
        var_7 = 18;
        var_8 = 1.25;
        var_9 = 70;
        var_10 = 60;
        var_11 = 45;
        var_12 = 0;
        var_13 = 90;
        var_14 = "hudbig";
    }

    var_15 = 60000;
    var_16 = maps\mp\gametypes\_hud_util::createfontstring( var_14, var_4 );
    var_16 maps\mp\gametypes\_hud_util::setpoint( "CENTER", undefined, 0, var_5 );
    var_16.foreground = 1;
    var_16.glowalpha = 1;
    var_16.hidewheninmenu = 0;
    var_16.archived = 0;
    var_17 = maps\mp\gametypes\_hud_util::createfontstring( var_14, var_6 );
    var_17 maps\mp\gametypes\_hud_util::setparent( var_16 );
    var_17.foreground = 1;
    var_17 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_7 );
    var_17.glowalpha = 1;
    var_17.hidewheninmenu = 0;
    var_17.archived = 0;

    if ( var_0 == "halftime" )
    {
        var_16.glowcolor = ( 0.2, 0.3, 0.7 );
        var_16 settext( game["strings"]["halftime"] );
        var_16.color = ( 1.0, 1.0, 1.0 );
        var_0 = "allies";
    }
    else if ( var_0 == "intermission" )
    {
        var_16.glowcolor = ( 0.2, 0.3, 0.7 );
        var_16 settext( game["strings"]["intermission"] );
        var_16.color = ( 1.0, 1.0, 1.0 );
        var_0 = "allies";
    }
    else if ( var_0 == "roundend" )
    {
        var_16.glowcolor = ( 0.2, 0.3, 0.7 );
        var_16 settext( game["strings"]["roundend"] );
        var_16.color = ( 1.0, 1.0, 1.0 );
        var_0 = "allies";
    }
    else if ( var_0 == "overtime" )
    {
        var_16.glowcolor = ( 0.2, 0.3, 0.7 );
        var_16 settext( game["strings"]["overtime"] );
        var_16.color = ( 1.0, 1.0, 1.0 );
        var_0 = "allies";
    }
    else if ( var_0 == "tie" )
    {
        var_16.glowcolor = ( 0.2, 0.3, 0.7 );

        if ( var_1 )
            var_16 settext( game["strings"]["round_draw"] );
        else
            var_16 settext( game["strings"]["draw"] );

        var_16.color = ( 1.0, 1.0, 1.0 );
        var_0 = "allies";
    }
    else if ( isdefined( self.pers["team"] ) && var_0 == var_3 )
    {
        var_16.glowcolor = ( 0.0, 0.0, 0.0 );

        if ( var_1 )
            var_16 settext( game["strings"]["round_win"] );
        else
            var_16 settext( game["strings"]["victory"] );

        var_16.color = ( 0.6, 0.9, 0.6 );
    }
    else
    {
        var_16.glowcolor = ( 0.0, 0.0, 0.0 );

        if ( var_1 )
            var_16 settext( game["strings"]["round_loss"] );
        else
            var_16 settext( game["strings"]["defeat"] );

        var_16.color = ( 0.7, 0.3, 0.2 );
    }

    var_17.glowcolor = ( 0.2, 0.3, 0.7 );
    var_17 settext( var_2 );
    var_16 setpulsefx( 100, var_15, 1000 );
    var_17 setpulsefx( 100, var_15, 1000 );

    if ( maps\mp\_utility::getintproperty( "useRelativeTeamColors", 0 ) )
        var_18 = maps\mp\gametypes\_hud_util::createicon( game["icons"][var_3] + "_blue", var_9, var_9 );
    else
        var_18 = maps\mp\gametypes\_hud_util::createicon( game["icons"][var_3], var_9, var_9 );

    var_18 maps\mp\gametypes\_hud_util::setparent( var_17 );
    var_18 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", var_10 * -1, var_11 );
    var_18.foreground = 1;
    var_18.hidewheninmenu = 0;
    var_18.archived = 0;
    var_18.alpha = 0;
    var_18 fadeovertime( 0.5 );
    var_18.alpha = 1;

    if ( maps\mp\_utility::getintproperty( "useRelativeTeamColors", 0 ) )
        var_19 = maps\mp\gametypes\_hud_util::createicon( game["icons"][level.otherteam[var_3]] + "_red", var_9, var_9 );
    else
        var_19 = maps\mp\gametypes\_hud_util::createicon( game["icons"][level.otherteam[var_3]], var_9, var_9 );

    var_19 maps\mp\gametypes\_hud_util::setparent( var_17 );
    var_19 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", var_10, var_11 );
    var_19.foreground = 1;
    var_19.hidewheninmenu = 0;
    var_19.archived = 0;
    var_19.alpha = 0;
    var_19 fadeovertime( 0.5 );
    var_19.alpha = 1;
    var_20 = maps\mp\gametypes\_hud_util::createfontstring( var_14, var_8 );
    var_20 maps\mp\gametypes\_hud_util::setparent( var_18 );
    var_20 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_12 );

    if ( maps\mp\_utility::getintproperty( "useRelativeTeamColors", 0 ) )
        var_20.glowcolor = game["colors"]["blue"];
    else
        var_20.glowcolor = game["colors"][var_3];

    var_20.glowalpha = 1;

    if ( !maps\mp\_utility::isroundbased() || !maps\mp\_utility::isobjectivebased() )
        var_20 setvalue( maps\mp\gametypes\_gamescore::_getteamscore( var_3 ) );
    else
        var_20 setvalue( game["roundsWon"][var_3] );

    var_20.foreground = 1;
    var_20.hidewheninmenu = 0;
    var_20.archived = 0;
    var_20 setpulsefx( 100, var_15, 1000 );
    var_21 = maps\mp\gametypes\_hud_util::createfontstring( var_14, var_8 );
    var_21 maps\mp\gametypes\_hud_util::setparent( var_19 );
    var_21 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_12 );

    if ( maps\mp\_utility::getintproperty( "useRelativeTeamColors", 0 ) )
        var_21.glowcolor = game["colors"]["red"];
    else
        var_21.glowcolor = game["colors"][level.otherteam[var_3]];

    var_21.glowalpha = 1;

    if ( !maps\mp\_utility::isroundbased() || !maps\mp\_utility::isobjectivebased() )
        var_21 setvalue( maps\mp\gametypes\_gamescore::_getteamscore( level.otherteam[var_3] ) );
    else
        var_21 setvalue( game["roundsWon"][level.otherteam[var_3]] );

    var_21.foreground = 1;
    var_21.hidewheninmenu = 0;
    var_21.archived = 0;
    var_21 setpulsefx( 100, var_15, 1000 );
    var_22 = undefined;

    if ( isdefined( self.matchbonus ) )
    {
        var_22 = maps\mp\gametypes\_hud_util::createfontstring( var_14, var_6 );
        var_22 maps\mp\gametypes\_hud_util::setparent( var_17 );
        var_22 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_9 + var_13 + var_20.height );
        var_22.glowalpha = 1;
        var_22.foreground = 1;
        var_22.hidewheninmenu = 0;
        var_22.color = ( 1.0, 1.0, 0.5 );
        var_22.archived = 0;
        var_22.label = game["strings"]["match_bonus"];
        var_22 setvalue( self.matchbonus );
    }

    thread resetteamoutcomenotify( var_16, var_17, var_18, var_19, var_20, var_21, var_22 );
}

// --- maps/mp/gametypes/_hud_message::resetteamoutcomenotify ---
resetteamoutcomenotify( var_0, var_1, var_2, var_3, var_4, var_5, var_6 )
{
    self endon( "disconnect" );
    self waittill( "reset_outcome" );

    if ( isdefined( var_0 ) )
        var_0 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_1 ) )
        var_1 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_2 ) )
        var_2 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_3 ) )
        var_3 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_4 ) )
        var_4 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_5 ) )
        var_5 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_6 ) )
        var_6 maps\mp\gametypes\_hud_util::destroyelem();
}

// --- maps/mp/_utility::getintproperty ---
getintproperty( var_0, var_1 )
{
    var_2 = var_1;
    var_2 = getdvarint( var_0, var_1 );
    return var_2;
}

// --- maps/mp/_utility::isroundbased ---
isroundbased()
{
    if ( !level.teambased )
        return 0;

    if ( getwatcheddvar( "winlimit" ) != 1 && getwatcheddvar( "roundlimit" ) != 1 )
        return 1;

    return 0;
}

// --- maps/mp/_utility::getwatcheddvar ---
getwatcheddvar( var_0 )
{
    var_0 = "scr_" + level.gametype + "_" + var_0;

    if ( isdefined( level.overridewatchdvars ) && isdefined( level.overridewatchdvars[var_0] ) )
        return level.overridewatchdvars[var_0];

    return level.watchdvars[var_0].value;
}

// --- maps/mp/_utility::isobjectivebased ---
isobjectivebased()
{
    return level.objectivebased;
}

// --- maps/mp/gametypes/_gamescore::_getteamscore ---
_getteamscore( var_0 )
{
    return game["teamScores"][var_0];
}

// --- maps/mp/gametypes/_hud_message::outcomenotify ---
outcomenotify( var_0, var_1 )
{
    self endon( "disconnect" );
    self notify( "reset_outcome" );

    while ( isdoingsplash() )
        wait 0.05;

    self endon( "reset_outcome" );

    if ( level.splitscreen || self issplitscreenplayer() )
    {
        var_2 = 2.0;
        var_3 = 1.5;
        var_4 = 1.5;
        var_5 = 30;
        var_6 = 2;
        var_7 = "default";
    }
    else
    {
        var_2 = 3.0;
        var_3 = 2.0;
        var_4 = 1.5;
        var_5 = 30;
        var_6 = 20;
        var_7 = "objective";
    }

    var_8 = 60000;
    var_9 = level.placement["all"];
    var_10 = var_9[0];
    var_11 = var_9[1];
    var_12 = var_9[2];
    var_13 = maps\mp\gametypes\_hud_util::createfontstring( var_7, var_2 );
    var_13 maps\mp\gametypes\_hud_util::setpoint( "TOP", undefined, 0, var_6 );
    var_14 = 0;

    if ( isdefined( var_10 ) && self.score == var_10.score && self.deaths == var_10.deaths )
    {
        if ( self != var_10 )
            var_14 = 1;
        else if ( isdefined( var_11 ) && var_11.score == var_10.score && var_11.deaths == var_10.deaths )
            var_14 = 1;
    }

    if ( var_14 )
    {
        var_13 settext( game["strings"]["tie"] );
        var_13.glowcolor = ( 0.2, 0.3, 0.7 );
    }
    else if ( isdefined( var_10 ) && self == var_10 )
    {
        var_13 settext( game["strings"]["victory"] );
        var_13.glowcolor = ( 0.2, 0.3, 0.7 );
    }
    else
    {
        var_13 settext( game["strings"]["defeat"] );
        var_13.glowcolor = ( 0.7, 0.3, 0.2 );
    }

    var_13.glowalpha = 1;
    var_13.foreground = 1;
    var_13.hidewheninmenu = 0;
    var_13.archived = 0;
    var_13 setpulsefx( 100, var_8, 1000 );
    var_15 = maps\mp\gametypes\_hud_util::createfontstring( var_7, 2.0 );
    var_15 maps\mp\gametypes\_hud_util::setparent( var_13 );
    var_15 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, 0 );
    var_15.glowalpha = 1;
    var_15.foreground = 1;
    var_15.hidewheninmenu = 0;
    var_15.archived = 0;
    var_15.glowcolor = ( 0.2, 0.3, 0.7 );
    var_15 settext( var_1 );
    var_16 = maps\mp\gametypes\_hud_util::createfontstring( var_7, var_3 );
    var_16 maps\mp\gametypes\_hud_util::setparent( var_15 );
    var_16 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_6 );
    var_16.glowcolor = ( 0.3, 0.7, 0.2 );
    var_16.glowalpha = 1;
    var_16.foreground = 1;
    var_16.hidewheninmenu = 0;
    var_16.archived = 0;

    if ( isdefined( var_10 ) )
    {
        var_16.label = &"MP_FIRSTPLACE_NAME";
        var_16 setplayernamestring( var_10 );
        var_16 setpulsefx( 100, var_8, 1000 );
    }

    var_17 = maps\mp\gametypes\_hud_util::createfontstring( var_7, var_4 );
    var_17 maps\mp\gametypes\_hud_util::setparent( var_16 );
    var_17 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_6 );
    var_17.glowcolor = ( 0.2, 0.3, 0.7 );
    var_17.glowalpha = 1;
    var_17.foreground = 1;
    var_17.hidewheninmenu = 0;
    var_17.archived = 0;

    if ( isdefined( var_11 ) )
    {
        var_17.label = &"MP_SECONDPLACE_NAME";
        var_17 setplayernamestring( var_11 );
        var_17 setpulsefx( 100, var_8, 1000 );
    }

    var_18 = maps\mp\gametypes\_hud_util::createfontstring( var_7, var_4 );
    var_18 maps\mp\gametypes\_hud_util::setparent( var_17 );
    var_18 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_6 );
    var_18 maps\mp\gametypes\_hud_util::setparent( var_17 );
    var_18.glowcolor = ( 0.2, 0.3, 0.7 );
    var_18.glowalpha = 1;
    var_18.foreground = 1;
    var_18.hidewheninmenu = 0;
    var_18.archived = 0;

    if ( isdefined( var_12 ) )
    {
        var_18.label = &"MP_THIRDPLACE_NAME";
        var_18 setplayernamestring( var_12 );
        var_18 setpulsefx( 100, var_8, 1000 );
    }

    var_19 = maps\mp\gametypes\_hud_util::createfontstring( var_7, 2.0 );
    var_19 maps\mp\gametypes\_hud_util::setparent( var_18 );
    var_19 maps\mp\gametypes\_hud_util::setpoint( "TOP", "BOTTOM", 0, var_6 );
    var_19.glowalpha = 1;
    var_19.foreground = 1;
    var_19.hidewheninmenu = 0;
    var_19.archived = 0;

    if ( isdefined( self.matchbonus ) )
    {
        var_19.label = game["strings"]["match_bonus"];
        var_19 setvalue( self.matchbonus );
    }

    thread updateoutcome( var_16, var_17, var_18 );
    thread resetoutcomenotify( var_13, var_15, var_16, var_17, var_18, var_19 );
}

// --- maps/mp/gametypes/_hud_message::updateoutcome ---
updateoutcome( var_0, var_1, var_2 )
{
    self endon( "disconnect" );
    self endon( "reset_outcome" );

    for (;;)
    {
        self waittill( "update_outcome" );
        var_3 = level.placement["all"];
        var_4 = var_3[0];
        var_5 = var_3[1];
        var_6 = var_3[2];

        if ( isdefined( var_0 ) && isdefined( var_4 ) )
            var_0 setplayernamestring( var_4 );
        else if ( isdefined( var_0 ) )
            var_0.alpha = 0;

        if ( isdefined( var_1 ) && isdefined( var_5 ) )
            var_1 setplayernamestring( var_5 );
        else if ( isdefined( var_1 ) )
            var_1.alpha = 0;

        if ( isdefined( var_2 ) && isdefined( var_6 ) )
        {
            var_2 setplayernamestring( var_6 );
            continue;
        }

        if ( isdefined( var_2 ) )
            var_2.alpha = 0;
    }
}

// --- maps/mp/gametypes/_hud_message::resetoutcomenotify ---
resetoutcomenotify( var_0, var_1, var_2, var_3, var_4, var_5 )
{
    self endon( "disconnect" );
    self waittill( "reset_outcome" );

    if ( isdefined( var_0 ) )
        var_0 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_1 ) )
        var_1 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_2 ) )
        var_2 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_3 ) )
        var_3 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_4 ) )
        var_4 maps\mp\gametypes\_hud_util::destroyelem();

    if ( isdefined( var_5 ) )
        var_5 maps\mp\gametypes\_hud_util::destroyelem();
}

// --- maps/mp/_utility::getsecondspassed ---
getsecondspassed()
{
    return gettimepassed() / 1000;
}

// --- maps/mp/_utility::gettimepassed ---
gettimepassed()
{
    if ( !isdefined( level.starttime ) || !isdefined( level.discardtime ) )
        return 0;

    if ( level.timerstopped )
        return level.timerpausetime - level.starttime - level.discardtime;
    else
        return gettime() - level.starttime - level.discardtime;
}

// --- maps/mp/gametypes/_gamelogic::endgamehalftime ---
endgamehalftime()
{
    visionsetnaked( "mpOutro", 0.5 );
    setdvar( "scr_gameended", 2 );
    game["switchedsides"] = !game["switchedsides"];

    foreach ( var_1 in level.players )
    {
        var_1 thread freezeplayerforroundend( 0 );
        var_1 thread roundenddof( 4.0 );
        var_1 freegameplayhudelems();
        var_1 setclientdvars( "cg_everyoneHearsEveryone", 1 );
        var_1 setclientdvars( "cg_drawSpectatorMessages", 0, "g_compassShowEnemies", 0 );

        if ( var_1.pers["team"] == "spectator" )
            var_1 thread maps\mp\gametypes\_playerlogic::spawnintermission();
    }

    foreach ( var_1 in level.players )
        var_1.pers["stats"] = var_1.stats;

    level notify( "round_switch", "halftime" );

    foreach ( var_1 in level.players )
    {
        if ( isdefined( var_1.connectedpostgame ) || var_1.pers["team"] == "spectator" )
            continue;

        var_1 thread maps\mp\gametypes\_hud_message::teamoutcomenotify( "halftime", 1, level.halftimesubcaption );
    }

    roundendwait( level.roundenddelay, 0 );

    if ( isdefined( level.finalkillcam_winner ) )
    {
        level.finalkillcam_timegameended[level.finalkillcam_winner] = maps\mp\_utility::getsecondspassed();

        foreach ( var_1 in level.players )
            var_1 notify( "reset_outcome" );

        level notify( "game_cleanup" );
        waittillfinalkillcamdone();
    }

    game["status"] = "halftime";
    level notify( "restarting" );
    game["state"] = "playing";
    map_restart( 1 );
}

// --- maps/mp/gametypes/_gamelogic::rankedmatchupdates ---
rankedmatchupdates( var_0 )
{
    if ( maps\mp\_utility::matchmakinggame() )
    {
        setxenonranks();

        if ( hostidledout() )
        {
            level.hostforcedend = 1;
            logstring( "host idled out" );
            endlobby();
        }

        updatematchbonusscores( var_0 );
    }

    updatewinlossstats( var_0 );
}

// --- maps/mp/gametypes/_gamelogic::setxenonranks ---
setxenonranks( var_0 )
{
    var_1 = level.players;

    for ( var_2 = 0; var_2 < var_1.size; var_2++ )
    {
        var_3 = var_1[var_2];

        if ( !isdefined( var_3.score ) || !isdefined( var_3.pers["team"] ) )
            continue;
    }

    for ( var_2 = 0; var_2 < var_1.size; var_2++ )
    {
        var_3 = var_1[var_2];

        if ( !isdefined( var_3.score ) || !isdefined( var_3.pers["team"] ) )
            continue;

        setplayerteamrank( var_3, var_3.clientid, var_3.score - 5 * var_3.deaths );
    }
}

// --- maps/mp/gametypes/_gamelogic::hostidledout ---
hostidledout()
{
    var_0 = gethostplayer();

    if ( isdefined( var_0 ) && !var_0.hasspawned && !isdefined( var_0.selectedclass ) )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_gamelogic::gethostplayer ---
gethostplayer()
{
    var_0 = getentarray( "player", "classname" );

    for ( var_1 = 0; var_1 < var_0.size; var_1++ )
    {
        if ( var_0[var_1] ishost() )
            return var_0[var_1];
    }
}

// --- maps/mp/gametypes/_gamelogic::updatematchbonusscores ---
updatematchbonusscores( var_0 )
{
    if ( !game["timePassed"] )
        return;

    if ( !maps\mp\_utility::matchmakinggame() )
        return;

    if ( !maps\mp\_utility::gettimelimit() || level.forcedend )
    {
        var_1 = maps\mp\_utility::gettimepassed() / 1000;
        var_1 = min( var_1, 1200 );
    }
    else
        var_1 = maps\mp\_utility::gettimelimit() * 60;

    if ( level.teambased )
    {
        if ( var_0 == "allies" )
        {
            var_2 = "allies";
            var_3 = "axis";
        }
        else if ( var_0 == "axis" )
        {
            var_2 = "axis";
            var_3 = "allies";
        }
        else
        {
            var_2 = "tie";
            var_3 = "tie";
        }

        if ( var_2 != "tie" )
        {
            var_4 = maps\mp\gametypes\_rank::getscoreinfovalue( "win" );
            var_5 = maps\mp\gametypes\_rank::getscoreinfovalue( "loss" );
            setwinningteam( var_2 );
        }
        else
        {
            var_4 = maps\mp\gametypes\_rank::getscoreinfovalue( "tie" );
            var_5 = maps\mp\gametypes\_rank::getscoreinfovalue( "tie" );
        }

        foreach ( var_7 in level.players )
        {
            if ( isdefined( var_7.connectedpostgame ) )
                continue;

            if ( !var_7 maps\mp\_utility::rankingenabled() )
                continue;

            if ( var_7.timeplayed["total"] < 1 || var_7.pers["participation"] < 1 )
            {
                var_7 thread maps\mp\gametypes\_rank::endgameupdate();
                continue;
            }

            if ( level.hostforcedend && var_7 ishost() )
                continue;

            var_8 = var_7 maps\mp\gametypes\_rank::getspm();

            if ( var_2 == "tie" )
            {
                var_9 = int( var_4 * ( var_1 / 60 * var_8 ) * var_7.timeplayed["total"] / var_1 );
                var_7 thread givematchbonus( "tie", var_9 );
                var_7.matchbonus = var_9;
                continue;
            }

            if ( isdefined( var_7.pers["team"] ) && var_7.pers["team"] == var_2 )
            {
                var_9 = int( var_4 * ( var_1 / 60 * var_8 ) * var_7.timeplayed["total"] / var_1 );
                var_7 thread givematchbonus( "win", var_9 );
                var_7.matchbonus = var_9;
                continue;
            }

            if ( isdefined( var_7.pers["team"] ) && var_7.pers["team"] == var_3 )
            {
                var_9 = int( var_5 * ( var_1 / 60 * var_8 ) * var_7.timeplayed["total"] / var_1 );
                var_7 thread givematchbonus( "loss", var_9 );
                var_7.matchbonus = var_9;
            }
        }
    }
    else
    {
        if ( isdefined( var_0 ) )
        {
            var_4 = maps\mp\gametypes\_rank::getscoreinfovalue( "win" );
            var_5 = maps\mp\gametypes\_rank::getscoreinfovalue( "loss" );
        }
        else
        {
            var_4 = maps\mp\gametypes\_rank::getscoreinfovalue( "tie" );
            var_5 = maps\mp\gametypes\_rank::getscoreinfovalue( "tie" );
        }

        foreach ( var_7 in level.players )
        {
            if ( isdefined( var_7.connectedpostgame ) )
                continue;

            if ( var_7.timeplayed["total"] < 1 || var_7.pers["participation"] < 1 )
            {
                var_7 thread maps\mp\gametypes\_rank::endgameupdate();
                continue;
            }

            var_8 = var_7 maps\mp\gametypes\_rank::getspm();
            var_12 = 0;

            for ( var_13 = 0; var_13 < min( level.placement["all"].size, 3 ); var_13++ )
            {
                if ( level.placement["all"][var_13] != var_7 )
                    continue;

                var_12 = 1;
            }

            if ( var_12 )
            {
                var_9 = int( var_4 * ( var_1 / 60 * var_8 ) * var_7.timeplayed["total"] / var_1 );
                var_7 thread givematchbonus( "win", var_9 );
                var_7.matchbonus = var_9;
                continue;
            }

            var_9 = int( var_5 * ( var_1 / 60 * var_8 ) * var_7.timeplayed["total"] / var_1 );
            var_7 thread givematchbonus( "loss", var_9 );
            var_7.matchbonus = var_9;
        }
    }
}

// --- maps/mp/gametypes/_gamelogic::givematchbonus ---
givematchbonus( var_0, var_1 )
{
    self endon( "disconnect" );
    level waittill( "give_match_bonus" );
    maps\mp\gametypes\_rank::giverankxp( var_0, var_1 );
    maps\mp\gametypes\_rank::endgameupdate();
}

// --- maps/mp/gametypes/_rank::giverankxp ---
giverankxp( var_0, var_1, var_2, var_3, var_4 )
{
    self endon( "disconnect" );
    var_5 = "none";

    if ( !maps\mp\_utility::rankingenabled() )
    {
        if ( var_0 == "assist" )
        {
            if ( isdefined( self.taggedassist ) )
                self.taggedassist = undefined;
            else
            {
                var_6 = &"MP_ASSIST";

                if ( maps\mp\_utility::_hasperk( "specialty_assists" ) )
                {
                    if ( !( self.pers["assistsToKill"] % 2 ) )
                        var_6 = &"MP_ASSIST_TO_KILL";
                }

                thread xpeventpopup( var_6 );
            }
        }

        return;
    }

    if ( level.teambased && ( !level.teamcount["allies"] || !level.teamcount["axis"] ) )
        return;
    else if ( !level.teambased && level.teamcount["allies"] + level.teamcount["axis"] < 2 )
        return;

    if ( !isdefined( var_1 ) )
        var_1 = getscoreinfovalue( var_0 );

    if ( !isdefined( self.xpgains[var_0] ) )
        self.xpgains[var_0] = 0;

    var_7 = 0;
    var_8 = 0;

    switch ( var_0 )
    {
        case "kill":
        case "headshot":
        case "shield_damage":
            var_1 *= self.xpscaler;
        case "save":
        case "destroy":
        case "assist":
        case "suicide":
        case "teamkill":
        case "return":
        case "capture":
        case "defend":
        case "assault":
        case "pickup":
        case "plant":
        case "defuse":
        case "kill_confirmed":
        case "kill_denied":
        case "tags_retrieved":
        case "team_assist":
        case "kill_bonus":
        case "kill_carrier":
        case "draft_rogue":
        case "survivor":
        case "final_rogue":
        case "gained_gun_rank":
        case "dropped_enemy_gun_rank":
        case "got_juggernaut":
        case "kill_as_juggernaut":
        case "kill_juggernaut":
        case "jugg_on_jugg":
            if ( maps\mp\_utility::getgametypenumlives() > 0 )
            {
                var_9 = max( 1, int( 10 / maps\mp\_utility::getgametypenumlives() ) );
                var_1 = int( var_1 * var_9 );
            }

            var_10 = 0;
            var_11 = 0;

            if ( self.prestigedoublexp )
            {
                var_12 = self getplayerdata( "prestigeDoubleXpTimePlayed" );

                if ( var_12 >= self.bufferedstatsmax["prestigeDoubleXpMaxTimePlayed"] )
                {
                    self setplayerdata( "prestigeDoubleXp", 0 );
                    self setplayerdata( "prestigeDoubleXpTimePlayed", 0 );
                    self setplayerdata( "prestigeDoubleXpMaxTimePlayed", 0 );
                    self.prestigedoublexp = 0;
                }
                else
                    var_11 = 2;
            }

            if ( !self.prestigedoublexp )
            {
                for ( var_13 = 0; var_13 < 3; var_13++ )
                {
                    if ( self getplayerdata( "xpMultiplierTimePlayed", var_13 ) < self.bufferedchildstatsmax["xpMaxMultiplierTimePlayed"][var_13] )
                        var_10 += int( self getplayerdata( "xpMultiplier", var_13 ) );
                }
            }

            if ( var_11 > 0 )
                var_1 = int( var_1 * level.xpscale * var_11 );
            else if ( var_10 > 0 )
                var_1 = int( var_1 * level.xpscale * var_10 );
            else
                var_1 = int( var_1 * level.xpscale );

            if ( isdefined( level.nukedetonated ) && level.nukedetonated )
            {
                if ( level.teambased && level.nukeinfo.team == self.team )
                    var_1 *= level.nukeinfo._id_0036;
                else if ( !level.teambased && level.nukeinfo.player == self )
                    var_1 *= level.nukeinfo._id_0036;

                var_1 = int( var_1 );
            }

            var_14 = getrestxpaward( var_1 );
            var_1 += var_14;

            if ( var_14 > 0 )
            {
                if ( islastrestxpaward( var_1 ) )
                    thread maps\mp\gametypes\_hud_message::splashnotify( "rested_done" );

                var_8 = 1;
            }

            break;
        case "challenge":
            var_10 = 0;

            if ( self getplayerdata( "challengeXPMultiplierTimePlayed", 0 ) < self.bufferedchildstatsmax["challengeXPMaxMultiplierTimePlayed"][0] )
            {
                var_10 += int( self getplayerdata( "challengeXPMultiplier", 0 ) );

                if ( var_10 > 0 )
                    var_1 = int( var_1 * var_10 );
            }

            break;
    }

    if ( !var_8 )
    {
        if ( self getplayerdata( "restXPGoal" ) > getrankxp() )
            self setplayerdata( "restXPGoal", self getplayerdata( "restXPGoal" ) + var_1 );
    }

    var_15 = getrankxp();
    self.xpgains[var_0] += var_1;
    incrankxp( var_1 );

    if ( maps\mp\_utility::rankingenabled() && updaterank( var_15 ) )
        thread updaterankannouncehud();

    syncxpstat();
    var_16 = maps\mp\gametypes\_missions::isweaponchallenge( var_4 );

    if ( var_16 )
        var_2 = self getcurrentweapon();

    if ( var_0 == "shield_damage" )
    {
        var_2 = self getcurrentweapon();
        var_3 = "MOD_MELEE";
    }

    if ( weaponshouldgetxp( var_2, var_3 ) || var_16 )
    {
        var_17 = strtok( var_2, "_" );

        if ( var_17[0] == "iw5" )
            var_18 = var_17[0] + "_" + var_17[1];
        else if ( var_17[0] == "alt" )
            var_18 = var_17[1] + "_" + var_17[2];
        else
            var_18 = var_17[0];

        if ( var_17[0] == "gl" )
            var_18 = var_17[1];

        if ( self isitemunlocked( var_18 ) )
        {
            if ( self.primaryweapon == var_2 || self.secondaryweapon == var_2 || weaponaltweaponname( self.primaryweapon ) == var_2 || isdefined( self.tookweaponfrom ) && isdefined( self.tookweaponfrom[var_2] ) )
            {
                var_19 = getweaponrankxp( var_18 );

                switch ( var_0 )
                {
                    case "kill":
                        var_20 = 100;
                        break;
                    default:
                        var_20 = var_1;
                        break;
                }

                if ( self.prestigedoubleweaponxp )
                {
                    var_21 = self getplayerdata( "prestigeDoubleWeaponXpTimePlayed" );

                    if ( var_21 >= self.bufferedstatsmax["prestigeDoubleWeaponXpMaxTimePlayed"] )
                    {
                        self setplayerdata( "prestigeDoubleWeaponXp", 0 );
                        self setplayerdata( "prestigeDoubleWeaponXpTimePlayed", 0 );
                        self setplayerdata( "prestigeDoubleWeaponXpMaxTimePlayed", 0 );
                        self.prestigedoubleweaponxp = 0;
                    }
                    else
                        var_20 *= 2;
                }

                if ( self getplayerdata( "weaponXPMultiplierTimePlayed", 0 ) < self.bufferedchildstatsmax["weaponXPMaxMultiplierTimePlayed"][0] )
                {
                    var_22 = int( self getplayerdata( "weaponXPMultiplier", 0 ) );

                    if ( var_22 > 0 )
                        var_20 *= var_22;
                }

                var_23 = var_19 + var_20;

                if ( !isweaponmaxrank( var_18 ) )
                {
                    var_24 = getweaponmaxrankxp( var_18 );

                    if ( var_23 > var_24 )
                    {
                        var_23 = var_24;
                        var_20 = var_24 - var_19;
                    }

                    if ( !isdefined( self.weaponsused ) )
                    {
                        self.weaponsused = [];
                        self.weaponxpearned = [];
                    }

                    var_25 = 0;
                    var_26 = 999;

                    for ( var_13 = 0; var_13 < self.weaponsused.size; var_13++ )
                    {
                        if ( self.weaponsused[var_13] == var_18 )
                        {
                            var_25 = 1;
                            var_26 = var_13;
                        }
                    }

                    if ( var_25 )
                        self.weaponxpearned[var_26] += var_20;
                    else
                    {
                        self.weaponsused[self.weaponsused.size] = var_18;
                        self.weaponxpearned[self.weaponxpearned.size] = var_20;
                    }

                    self setplayerdata( "weaponXP", var_18, var_23 );
                    maps\mp\_matchdata::logweaponstat( var_18, "XP", var_20 );
                    maps\mp\_utility::incplayerstat( "weaponxpearned", var_20 );

                    if ( maps\mp\_utility::rankingenabled() && updateweaponrank( var_23, var_18 ) )
                        thread updateweaponrankannouncehud();
                }
            }
        }
    }

    if ( !level.hardcoremode )
    {
        if ( var_0 == "teamkill" )
            thread xppointspopup( 0 - getscoreinfovalue( "kill" ), 0, ( 1.0, 0.0, 0.0 ), 0 );
        else
        {
            var_27 = ( 1.0, 1.0, 0.5 );

            if ( var_8 )
                var_27 = ( 1.0, 0.65, 0.0 );

            thread xppointspopup( var_1, var_7, var_27, 0 );

            if ( var_0 == "assist" )
            {
                if ( isdefined( self.taggedassist ) )
                    self.taggedassist = undefined;
                else
                {
                    var_6 = &"MP_ASSIST";

                    if ( maps\mp\_utility::_hasperk( "specialty_assists" ) )
                    {
                        if ( !( self.pers["assistsToKill"] % 2 ) )
                            var_6 = &"MP_ASSIST_TO_KILL";
                    }

                    thread xpeventpopup( var_6 );
                }
            }
        }
    }

    switch ( var_0 )
    {
        case "kill":
        case "assist":
        case "suicide":
        case "teamkill":
        case "headshot":
        case "return":
        case "capture":
        case "defend":
        case "assault":
        case "pickup":
        case "plant":
        case "defuse":
        case "kill_confirmed":
        case "kill_denied":
        case "tags_retrieved":
        case "team_assist":
        case "kill_bonus":
        case "kill_carrier":
        case "draft_rogue":
        case "survivor":
        case "final_rogue":
        case "gained_gun_rank":
        case "dropped_enemy_gun_rank":
        case "got_juggernaut":
        case "kill_as_juggernaut":
        case "kill_juggernaut":
        case "jugg_on_jugg":
            self.pers["summary"]["score"] += var_1;
            self.pers["summary"]["xp"] += var_1;
            break;
        case "win":
        case "loss":
        case "tie":
            self.pers["summary"]["match"] += var_1;
            self.pers["summary"]["xp"] += var_1;
            break;
        case "challenge":
            self.pers["summary"]["challenge"] += var_1;
            self.pers["summary"]["xp"] += var_1;
            break;
        default:
            self.pers["summary"]["misc"] += var_1;
            self.pers["summary"]["match"] += var_1;
            self.pers["summary"]["xp"] += var_1;
            break;
    }
}

// --- maps/mp/gametypes/_rank::xpeventpopup ---
xpeventpopup( var_0, var_1, var_2 )
{
    thread xpeventpopupfinalize( var_0, var_1, var_2 );
    thread xpeventpopupterminate();
}

// --- maps/mp/gametypes/_rank::xpeventpopupfinalize ---
xpeventpopupfinalize( var_0, var_1, var_2 )
{
    self endon( "disconnect" );
    self endon( "joined_team" );
    self endon( "joined_spectators" );
    self notify( "xpEventPopup" );
    self endon( "xpEventPopup" );

    if ( level.hardcoremode )
        return;

    wait 0.05;

    if ( !isdefined( var_1 ) )
        var_1 = ( 1.0, 1.0, 0.5 );

    if ( !isdefined( var_2 ) )
        var_2 = 0;

    if ( !isdefined( self ) )
        return;

    self.hud_xpeventpopup.color = var_1;
    self.hud_xpeventpopup.glowcolor = var_1;
    self.hud_xpeventpopup.glowalpha = var_2;
    self.hud_xpeventpopup settext( var_0 );
    self.hud_xpeventpopup.alpha = 0.85;
    wait 1.0;

    if ( !isdefined( self ) )
        return;

    self.hud_xpeventpopup fadeovertime( 0.75 );
    self.hud_xpeventpopup.alpha = 0;
    self notify( "PopComplete" );
}

// --- maps/mp/gametypes/_rank::xpeventpopupterminate ---
xpeventpopupterminate()
{
    self endon( "PopComplete" );
    common_scripts\utility::waittill_any( "joined_team", "joined_spectators" );
    self.hud_xpeventpopup fadeovertime( 0.05 );
    self.hud_xpeventpopup.alpha = 0;
}

// --- common_scripts/utility::waittill_any ---
waittill_any( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7 )
{
    if ( isdefined( var_1 ) )
        self endon( var_1 );

    if ( isdefined( var_2 ) )
        self endon( var_2 );

    if ( isdefined( var_3 ) )
        self endon( var_3 );

    if ( isdefined( var_4 ) )
        self endon( var_4 );

    if ( isdefined( var_5 ) )
        self endon( var_5 );

    if ( isdefined( var_6 ) )
        self endon( var_6 );

    if ( isdefined( var_7 ) )
        self endon( var_7 );

    self waittill( var_0 );
}

// --- maps/mp/gametypes/_rank::getscoreinfovalue ---
getscoreinfovalue( var_0 )
{
    var_1 = "scr_" + level.gametype + "_score_" + var_0;

    if ( getdvar( var_1 ) != "" )
        return getdvarint( var_1 );
    else
        return level.scoreinfo[var_0]["value"];
}

// --- maps/mp/gametypes/_rank::getrestxpaward ---
getrestxpaward( var_0 )
{
    if ( !getdvarint( "scr_restxp_enable" ) )
        return 0;

    var_1 = getdvarfloat( "scr_restxp_restedAwardScale" );
    var_2 = int( var_0 * var_1 );
    var_3 = self getplayerdata( "restXPGoal" ) - getrankxp();

    if ( var_3 <= 0 )
        return 0;

    return var_2;
}

// --- maps/mp/gametypes/_rank::getrankxp ---
getrankxp()
{
    return self.pers["rankxp"];
}

// --- maps/mp/gametypes/_rank::islastrestxpaward ---
islastrestxpaward( var_0 )
{
    if ( !getdvarint( "scr_restxp_enable" ) )
        return 0;

    var_1 = getdvarfloat( "scr_restxp_restedAwardScale" );
    var_2 = int( var_0 * var_1 );
    var_3 = self getplayerdata( "restXPGoal" ) - getrankxp();

    if ( var_3 <= 0 )
        return 0;

    if ( var_2 >= var_3 )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_rank::incrankxp ---
incrankxp( var_0 )
{
    if ( !maps\mp\_utility::rankingenabled() )
        return;

    if ( isdefined( self.ischeater ) )
        return;

    var_1 = getrankxp();
    var_2 = int( min( var_1, getrankinfomaxxp( level.maxrank ) ) ) + var_0;

    if ( self.pers["rank"] == level.maxrank && var_2 >= getrankinfomaxxp( level.maxrank ) )
        var_2 = getrankinfomaxxp( level.maxrank );

    self.pers["rankxp"] = var_2;
}

// --- maps/mp/gametypes/_rank::getrankinfomaxxp ---
getrankinfomaxxp( var_0 )
{
    return int( level.ranktable[var_0][7] );
}

// --- maps/mp/_utility::rankingenabled ---
rankingenabled()
{
    return level.rankedmatch && !self.usingonlinedataoffline;
}

// --- maps/mp/gametypes/_rank::updaterank ---
updaterank( var_0 )
{
    var_1 = getrank();

    if ( var_1 == self.pers["rank"] )
        return 0;

    var_2 = self.pers["rank"];
    self.pers["rank"] = var_1;
    self setrank( var_1 );
    return 1;
}

// --- maps/mp/gametypes/_rank::getrank ---
getrank()
{
    var_0 = self.pers["rankxp"];
    var_1 = self.pers["rank"];

    if ( var_0 < getrankinfominxp( var_1 ) + getrankinfoxpamt( var_1 ) )
        return var_1;
    else
        return getrankforxp( var_0 );
}

// --- maps/mp/gametypes/_rank::getrankinfominxp ---
getrankinfominxp( var_0 )
{
    return int( level.ranktable[var_0][2] );
}

// --- maps/mp/gametypes/_rank::getrankinfoxpamt ---
getrankinfoxpamt( var_0 )
{
    return int( level.ranktable[var_0][3] );
}

// --- maps/mp/gametypes/_rank::getrankforxp ---
getrankforxp( var_0 )
{
    var_1 = 0;
    var_2 = level.ranktable[var_1][1];

    while ( isdefined( var_2 ) && var_2 != "" )
    {
        if ( var_0 < getrankinfominxp( var_1 ) + getrankinfoxpamt( var_1 ) )
            return var_1;

        var_1++;

        if ( isdefined( level.ranktable[var_1] ) )
        {
            var_2 = level.ranktable[var_1][1];
            continue;
        }

        var_2 = undefined;
    }

    var_1--;
    return var_1;
}

// --- maps/mp/gametypes/_rank::updaterankannouncehud ---
updaterankannouncehud()
{
    self endon( "disconnect" );
    self notify( "update_rank" );
    self endon( "update_rank" );
    var_0 = self.pers["team"];

    if ( !isdefined( var_0 ) )
        return;

    if ( !maps\mp\_utility::levelflag( "game_over" ) )
        level common_scripts\utility::waittill_notify_or_timeout( "game_over", 0.25 );

    var_1 = getrankinfofull( self.pers["rank"] );
    var_2 = level.ranktable[self.pers["rank"]][1];
    var_3 = int( var_2[var_2.size - 1] );
    thread maps\mp\gametypes\_hud_message::promotionsplashnotify();

    if ( var_3 > 1 )
        return;

    for ( var_4 = 0; var_4 < level.players.size; var_4++ )
    {
        var_5 = level.players[var_4];
        var_6 = var_5.pers["team"];

        if ( isdefined( var_6 ) && var_5 != self )
        {
            if ( var_6 == var_0 )
                var_5 iprintln( &"RANK_PLAYER_WAS_PROMOTED", self, var_1 );
        }
    }
}

// --- maps/mp/gametypes/_rank::getrankinfofull ---
getrankinfofull( var_0 )
{
    return tablelookupistring( "mp/ranktable.csv", 0, var_0, 16 );
}

// --- maps/mp/_utility::levelflag ---
levelflag( var_0 )
{
    return level.levelflags[var_0];
}

// --- maps/mp/gametypes/_hud_message::promotionsplashnotify ---
promotionsplashnotify()
{
    self endon( "disconnect" );
    var_0 = spawnstruct();
    var_0.name = "promotion";
    var_0.type = "rank";
    var_0.sound = "mp_level_up";
    var_0.slot = 0;
    thread actionnotify( var_0 );
}

// --- maps/mp/gametypes/_hud_message::actionnotify ---
actionnotify( var_0 )
{
    self endon( "death" );
    self endon( "disconnect" );
    var_1 = var_0.slot;

    if ( !isdefined( var_0.type ) )
        var_0.type = "";

    if ( !isdefined( self.doingsplash[var_1] ) )
    {
        thread actionnotifymessage( var_0 );
        return;
    }
    else if ( var_0.type == "killstreak" && self.doingsplash[var_1].type != "challenge" && self.doingsplash[var_1].type != "rank" )
    {
        self.notifytext.alpha = 0;
        self.notifytext2.alpha = 0;
        self.notifyicon.alpha = 0;
        thread actionnotifymessage( var_0 );
        return;
    }
    else if ( var_0.type == "challenge" && self.doingsplash[var_1].type != "killstreak" && self.doingsplash[var_1].type != "challenge" && self.doingsplash[var_1].type != "rank" )
    {
        self.notifytext.alpha = 0;
        self.notifytext2.alpha = 0;
        self.notifyicon.alpha = 0;
        thread actionnotifymessage( var_0 );
        return;
    }

    if ( var_0.type == "challenge" || var_0.type == "killstreak" )
    {
        if ( var_0.type == "killstreak" )
            removetypefromqueue( "killstreak", var_1 );

        for ( var_2 = self.splashqueue[var_1].size; var_2 > 0; var_2-- )
            self.splashqueue[var_1][var_2] = self.splashqueue[var_1][var_2 - 1];

        self.splashqueue[var_1][0] = var_0;
    }
    else
        self.splashqueue[var_1][self.splashqueue[var_1].size] = var_0;
}

// --- maps/mp/gametypes/_hud_message::actionnotifymessage ---
actionnotifymessage( var_0 )
{
    self endon( "disconnect" );
    var_1 = var_0.slot;

    if ( level.gameended )
    {
        wait 0;

        if ( isdefined( var_0.type ) && ( var_0.type == "rank" || var_0.type == "weaponRank" ) )
        {
            self setclientdvar( "ui_promotion", 1 );
            self.postgamepromotion = 1;
        }
        else if ( isdefined( var_0.type ) && var_0.type == "challenge" )
        {
            self.pers["postGameChallenges"]++;
            self setclientdvar( "ui_challenge_" + self.pers["postGameChallenges"] + "_ref", var_0.name );
        }

        if ( self.splashqueue[var_1].size )
            thread dispatchnotify( var_1 );

        return;
    }

    if ( tablelookup( "mp/splashTable.csv", 0, var_0.name, 0 ) != "" )
    {
        if ( isdefined( var_0.playercardplayer ) )
            self setcarddisplayslot( var_0.playercardplayer, 5 );

        if ( isdefined( var_0.optionalnumber ) )
            self showhudsplash( var_0.name, var_0.slot, var_0.optionalnumber );
        else
            self showhudsplash( var_0.name, var_0.slot );

        self.doingsplash[var_1] = var_0;
        var_2 = maps\mp\_utility::stringtofloat( tablelookup( "mp/splashTable.csv", 0, var_0.name, 4 ) );

        if ( isdefined( var_0.sound ) )
            self playlocalsound( var_0.sound );

        if ( isdefined( var_0.leadersound ) )
        {
            if ( isdefined( var_0.leadersoundgroup ) )
                maps\mp\_utility::leaderdialogonplayer( var_0.leadersound, var_0.leadersoundgroup, 1 );
            else
                maps\mp\_utility::leaderdialogonplayer( var_0.leadersound );
        }

        self notify( "actionNotifyMessage" + var_1 );
        self endon( "actionNotifyMessage" + var_1 );
        wait(var_2 - 0.05);
        self.doingsplash[var_1] = undefined;
    }

    if ( self.splashqueue[var_1].size )
        thread dispatchnotify( var_1 );
}

// --- maps/mp/gametypes/_hud_message::dispatchnotify ---
dispatchnotify( var_0 )
{
    var_1 = self.splashqueue[var_0][0];

    for ( var_2 = 1; var_2 < self.splashqueue[var_0].size; var_2++ )
        self.splashqueue[var_0][var_2 - 1] = self.splashqueue[var_0][var_2];

    self.splashqueue[var_0][var_2 - 1] = undefined;

    if ( isdefined( var_1.name ) )
        actionnotify( var_1 );
    else
        shownotifymessage( var_1 );
}

// --- maps/mp/gametypes/_hud_message::shownotifymessage ---
shownotifymessage( var_0 )
{
    self endon( "disconnect" );
    var_1 = var_0.slot;

    if ( level.gameended )
    {
        if ( isdefined( var_0.type ) && var_0.type == "rank" )
        {
            self setclientdvar( "ui_promotion", 1 );
            self.postgamepromotion = 1;
        }

        if ( self.splashqueue[var_1].size )
            thread dispatchnotify( var_1 );

        return;
    }

    self.doingsplash[var_1] = var_0;
    waitrequirevisibility( 0 );

    if ( isdefined( var_0.duration ) )
        var_2 = var_0.duration;
    else if ( level.gameended )
        var_2 = 2.0;
    else
        var_2 = 4.0;

    thread resetoncancel();

    if ( isdefined( var_0.sound ) )
        self playlocalsound( var_0.sound );

    if ( isdefined( var_0.leadersound ) )
        maps\mp\_utility::leaderdialogonplayer( var_0.leadersound );

    if ( isdefined( var_0.glowcolor ) )
        var_3 = var_0.glowcolor;
    else
        var_3 = ( 0.3, 0.6, 0.3 );

    var_4 = self.notifytitle;

    if ( isdefined( var_0.titletext ) )
    {
        if ( isdefined( var_0.titlelabel ) )
            self.notifytitle.label = var_0.titlelabel;
        else
            self.notifytitle.label = &"";

        if ( isdefined( var_0.titlelabel ) && !isdefined( var_0.titleisstring ) )
            self.notifytitle setvalue( var_0.titletext );
        else
            self.notifytitle settext( var_0.titletext );

        self.notifytitle setpulsefx( int( 25 * var_2 ), int( var_2 * 1000 ), 1000 );
        self.notifytitle.glowcolor = var_3;
        self.notifytitle.alpha = 1;
    }

    if ( isdefined( var_0.textglowcolor ) )
        var_3 = var_0.textglowcolor;

    if ( isdefined( var_0.notifytext ) )
    {
        if ( isdefined( var_0.textlabel ) )
            self.notifytext.label = var_0.textlabel;
        else
            self.notifytext.label = &"";

        if ( isdefined( var_0.textlabel ) && !isdefined( var_0._id_12F4 ) )
            self.notifytext setvalue( var_0.notifytext );
        else
            self.notifytext settext( var_0.notifytext );

        self.notifytext setpulsefx( 100, int( var_2 * 1000 ), 1000 );
        self.notifytext.glowcolor = var_3;
        self.notifytext.alpha = 1;
        var_4 = self.notifytext;
    }

    if ( isdefined( var_0.notifytext2 ) )
    {
        self.notifytext2 maps\mp\gametypes\_hud_util::setparent( var_4 );

        if ( isdefined( var_0.text2label ) )
            self.notifytext2.label = var_0.text2label;
        else
            self.notifytext2.label = &"";

        self.notifytext2 settext( var_0.notifytext2 );
        self.notifytext2 setpulsefx( 100, int( var_2 * 1000 ), 1000 );
        self.notifytext2.glowcolor = var_3;
        self.notifytext2.alpha = 1;
        var_4 = self.notifytext2;
    }

    if ( isdefined( var_0.iconname ) )
    {
        self.notifyicon maps\mp\gametypes\_hud_util::setparent( var_4 );

        if ( level.splitscreen || self issplitscreenplayer() )
            self.notifyicon setshader( var_0.iconname, 30, 30 );
        else
            self.notifyicon setshader( var_0.iconname, 60, 60 );

        self.notifyicon.alpha = 0;

        if ( isdefined( var_0.iconoverlay ) )
        {
            self.notifyicon fadeovertime( 0.15 );
            self.notifyicon.alpha = 1;
            var_0._id_36E9 = 0;
            self.notifyoverlay maps\mp\gametypes\_hud_util::setparent( self.notifyicon );
            self.notifyoverlay maps\mp\gametypes\_hud_util::setpoint( "CENTER", "CENTER", 0, var_0._id_36E9 );
            self.notifyoverlay setshader( var_0.iconoverlay, 512, 512 );
            self.notifyoverlay.alpha = 0;
            self.notifyoverlay.color = ( 1.0, 0.0, 0.0 );
            self.notifyoverlay fadeovertime( 0.4 );
            self.notifyoverlay.alpha = 0.85;
            self.notifyoverlay scaleovertime( 0.4, 32, 32 );
            waitrequirevisibility( var_2 );
            self.notifyicon fadeovertime( 0.75 );
            self.notifyicon.alpha = 0;
            self.notifyoverlay fadeovertime( 0.75 );
            self.notifyoverlay.alpha = 0;
        }
        else
        {
            self.notifyicon fadeovertime( 1.0 );
            self.notifyicon.alpha = 1;
            waitrequirevisibility( var_2 );
            self.notifyicon fadeovertime( 0.75 );
            self.notifyicon.alpha = 0;
        }
    }
    else
        waitrequirevisibility( var_2 );

    self notify( "notifyMessageDone" );
    self.doingsplash[var_1] = undefined;

    if ( self.splashqueue[var_1].size )
        thread dispatchnotify( var_1 );
}

// --- maps/mp/gametypes/_hud_message::waitrequirevisibility ---
waitrequirevisibility( var_0 )
{
    var_1 = 0.05;

    while ( !canreadtext() )
        wait(var_1);

    while ( var_0 > 0 )
    {
        wait(var_1);

        if ( canreadtext() )
            var_0 -= var_1;
    }
}

// --- maps/mp/gametypes/_hud_message::canreadtext ---
canreadtext()
{
    if ( maps\mp\_flashgrenades::isflashbanged() )
        return 0;

    return 1;
}

// --- maps/mp/_flashgrenades::isflashbanged ---
isflashbanged()
{
    return isdefined( self.flashendtime ) && gettime() < self.flashendtime;
}

// --- maps/mp/gametypes/_hud_message::resetoncancel ---
resetoncancel()
{
    self notify( "resetOnCancel" );
    self endon( "resetOnCancel" );
    self endon( "notifyMessageDone" );
    self endon( "disconnect" );
    level waittill( "cancel_notify" );
    resetnotify();
}

// --- maps/mp/gametypes/_hud_message::resetnotify ---
resetnotify()
{
    self.notifytitle.alpha = 0;
    self.notifytext.alpha = 0;
    self.notifyicon.alpha = 0;
    self.notifyoverlay.alpha = 0;
    self.doingsplash[0] = undefined;
    self.doingsplash[1] = undefined;
    self.doingsplash[2] = undefined;
    self.doingsplash[3] = undefined;
}

// --- maps/mp/_utility::leaderdialogonplayer ---
leaderdialogonplayer( var_0, var_1, var_2 )
{
    if ( !isdefined( var_2 ) )
        var_2 = 0;

    var_3 = self.pers["team"];

    if ( level.splitscreen )
        return;

    if ( !isdefined( var_3 ) )
        return;

    if ( var_3 != "allies" && var_3 != "axis" )
        return;

    if ( isdefined( var_1 ) )
    {
        if ( self.leaderdialoggroup == var_1 )
        {
            if ( var_2 )
            {
                self stoplocalsound( self.leaderdialogactive );
                thread playleaderdialogonplayer( var_0, var_3 );
            }

            return;
        }

        var_4 = isdefined( self.leaderdialoggroups[var_1] );
        self.leaderdialoggroups[var_1] = var_0;
        var_0 = var_1;

        if ( var_4 )
            return;
    }

    if ( self.leaderdialogactive == "" )
        thread playleaderdialogonplayer( var_0, var_3 );
    else
        self.leaderdialogqueue[self.leaderdialogqueue.size] = var_0;
}

// --- maps/mp/_utility::playleaderdialogonplayer ---
playleaderdialogonplayer( var_0, var_1 )
{
    self endon( "disconnect" );
    self notify( "playLeaderDialogOnPlayer" );
    self endon( "playLeaderDialogOnPlayer" );

    if ( isdefined( self.leaderdialoggroups[var_0] ) )
    {
        var_2 = var_0;
        var_0 = self.leaderdialoggroups[var_2];
        self.leaderdialoggroups[var_2] = undefined;
        self.leaderdialoggroup = var_2;
    }

    if ( issubstr( game["dialog"][var_0], "null" ) )
        return;

    self.leaderdialogactive = game["voice"][var_1] + game["dialog"][var_0];
    self playlocalsound( game["voice"][var_1] + game["dialog"][var_0] );
    wait 3.0;
    self.leaderdialoglocalsound = "";
    self.leaderdialogactive = "";
    self.leaderdialoggroup = "";

    if ( self.leaderdialogqueue.size > 0 )
    {
        var_3 = self.leaderdialogqueue[0];

        for ( var_4 = 1; var_4 < self.leaderdialogqueue.size; var_4++ )
            self.leaderdialogqueue[var_4 - 1] = self.leaderdialogqueue[var_4];

        self.leaderdialogqueue[var_4 - 1] = undefined;
        thread playleaderdialogonplayer( var_3, var_1 );
    }
}

// --- maps/mp/_utility::stringtofloat ---
stringtofloat( var_0 )
{
    var_1 = strtok( var_0, "." );
    var_2 = int( var_1[0] );

    if ( isdefined( var_1[1] ) )
    {
        var_3 = 1;

        for ( var_4 = 0; var_4 < var_1[1].size; var_4++ )
            var_3 *= 0.1;

        var_2 += int( var_1[1] ) * var_3;
    }

    return var_2;
}

// --- maps/mp/gametypes/_hud_message::removetypefromqueue ---
removetypefromqueue( var_0, var_1 )
{
    var_2 = [];

    for ( var_3 = 0; var_3 < self.splashqueue[var_1].size; var_3++ )
    {
        if ( self.splashqueue[var_1][var_3].type != "killstreak" )
            var_2[var_2.size] = self.splashqueue[var_1][var_3];
    }

    self.splashqueue[var_1] = var_2;
}

// --- common_scripts/utility::waittill_notify_or_timeout ---
waittill_notify_or_timeout( var_0, var_1 )
{
    self endon( var_0 );
    wait(var_1);
}

// --- maps/mp/gametypes/_rank::syncxpstat ---
syncxpstat()
{
    if ( level.xpscale > 4 || level.xpscale <= 0 )
        exitlevel( 0 );

    var_0 = getrankxp();
    maps\mp\gametypes\_persistence::statset( "experience", var_0 );
}

// --- maps/mp/gametypes/_persistence::statset ---
statset( var_0, var_1 )
{
    if ( !maps\mp\_utility::rankingenabled() )
        return;

    self setplayerdata( var_0, var_1 );
}

// --- maps/mp/gametypes/_rank::weaponshouldgetxp ---
weaponshouldgetxp( var_0, var_1 )
{
    if ( self isitemunlocked( "cac" ) && !maps\mp\_utility::isjuggernaut() && isdefined( var_0 ) && isdefined( var_1 ) && !maps\mp\_utility::iskillstreakweapon( var_0 ) )
    {
        if ( maps\mp\_utility::isbulletdamage( var_1 ) )
            return 1;

        if ( isexplosivedamagemod( var_1 ) || var_1 == "MOD_IMPACT" )
        {
            if ( maps\mp\_utility::getweaponclass( var_0 ) == "weapon_projectile" || maps\mp\_utility::getweaponclass( var_0 ) == "weapon_assault" )
                return 1;
        }

        if ( var_1 == "MOD_MELEE" )
        {
            if ( maps\mp\_utility::getweaponclass( var_0 ) == "weapon_riot" )
                return 1;
        }
    }

    return 0;
}

// --- maps/mp/_utility::isjuggernaut ---
isjuggernaut()
{
    if ( isdefined( self.isjuggernaut ) && self.isjuggernaut == 1 )
        return 1;

    if ( isdefined( self.isjuggernautdef ) && self.isjuggernautdef == 1 )
        return 1;

    if ( isdefined( self.isjuggernautgl ) && self.isjuggernautgl == 1 )
        return 1;

    if ( isdefined( self.isjuggernautrecon ) && self.isjuggernautrecon == 1 )
        return 1;

    return 0;
}

// --- maps/mp/_utility::iskillstreakweapon ---
iskillstreakweapon( var_0 )
{
    if ( !isdefined( var_0 ) )
        return 0;

    if ( var_0 == "none" )
        return 0;

    var_1 = strtok( var_0, "_" );
    var_2 = 0;

    if ( var_0 != "destructible_car" && var_0 != "barrel_mp" )
    {
        foreach ( var_4 in var_1 )
        {
            if ( var_4 == "mp" )
            {
                var_2 = 1;
                break;
            }
        }

        if ( !var_2 )
            var_0 += "_mp";
    }

    if ( issubstr( var_0, "destructible" ) )
        return 0;

    if ( issubstr( var_0, "killstreak" ) )
        return 1;

    if ( maps\mp\killstreaks\_airdrop::isairdropmarker( var_0 ) )
        return 1;

    if ( isdefined( level.killstreakweildweapons[var_0] ) )
        return 1;

    if ( isdefined( weaponinventorytype( var_0 ) ) && weaponinventorytype( var_0 ) == "exclusive" && ( var_0 != "destructible_car" && var_0 != "barrel_mp" ) )
        return 1;

    return 0;
}

// --- maps/mp/killstreaks/_airdrop::isairdropmarker ---
isairdropmarker( var_0 )
{
    switch ( var_0 )
    {
        case "airdrop_marker_mp":
        case "airdrop_mega_marker_mp":
        case "airdrop_sentry_marker_mp":
        case "airdrop_juggernaut_mp":
        case "airdrop_juggernaut_def_mp":
        case "airdrop_tank_marker_mp":
        case "airdrop_trap_marker_mp":
        case "airdrop_escort_marker_mp":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/_utility::isbulletdamage ---
isbulletdamage( var_0 )
{
    var_1 = "MOD_RIFLE_BULLET MOD_PISTOL_BULLET MOD_HEAD_SHOT";

    if ( issubstr( var_1, var_0 ) )
        return 1;

    return 0;
}

// --- maps/mp/_utility::getweaponclass ---
getweaponclass( var_0 )
{
    var_1 = strtok( var_0, "_" );

    if ( var_1[0] == "iw5" )
    {
        var_2 = var_1[0] + "_" + var_1[1];
        var_3 = tablelookup( "mp/statstable.csv", 4, var_2, 2 );
    }
    else if ( var_1[0] == "alt" )
    {
        var_2 = var_1[1] + "_" + var_1[2];
        var_3 = tablelookup( "mp/statstable.csv", 4, var_2, 2 );
    }
    else
        var_3 = tablelookup( "mp/statstable.csv", 4, var_1[0], 2 );

    if ( var_3 == "" )
    {
        var_4 = strip_suffix( var_0, "_mp" );
        var_3 = tablelookup( "mp/statstable.csv", 4, var_4, 2 );
    }

    if ( isenvironmentweapon( var_0 ) )
        var_3 = "weapon_mg";
    else if ( iskillstreakweapon( var_0 ) )
        var_3 = "killstreak";
    else if ( isdeathstreakweapon( var_0 ) )
        var_3 = "deathstreak";
    else if ( var_0 == "none" )
        var_3 = "other";
    else if ( var_3 == "" )
        var_3 = "other";

    return var_3;
}

// --- maps/mp/_utility::strip_suffix ---
strip_suffix( var_0, var_1 )
{
    if ( var_0.size <= var_1.size )
        return var_0;

    if ( getsubstr( var_0, var_0.size - var_1.size, var_0.size ) == var_1 )
        return getsubstr( var_0, 0, var_0.size - var_1.size );

    return var_0;
}

// --- maps/mp/_utility::isenvironmentweapon ---
isenvironmentweapon( var_0 )
{
    if ( !isdefined( var_0 ) )
        return 0;

    if ( var_0 == "turret_minigun_mp" )
        return 1;

    if ( issubstr( var_0, "_bipod_" ) )
        return 1;

    return 0;
}

// --- maps/mp/_utility::isdeathstreakweapon ---
isdeathstreakweapon( var_0 )
{
    if ( var_0 == "c4death_mp" || var_0 == "frag_grenade_short_mp" )
        return 1;
    else
        return 0;
}

// --- maps/mp/gametypes/_rank::getweaponrankxp ---
getweaponrankxp( var_0 )
{
    return self getplayerdata( "weaponXP", var_0 );
}

// --- maps/mp/gametypes/_rank::isweaponmaxrank ---
isweaponmaxrank( var_0 )
{
    var_1 = self getplayerdata( "weaponXP", var_0 );
    var_2 = getweaponmaxrankxp( var_0 );
    return var_1 >= var_2;
}

// --- maps/mp/gametypes/_rank::getweaponmaxrankxp ---
getweaponmaxrankxp( var_0 )
{
    var_1 = tablelookup( "mp/statstable.csv", 4, var_0, 2 );
    var_2 = int( tablelookup( "mp/weaponRankTable.csv", 0, var_1, 1 ) );
    var_3 = getweaponrankinfomaxxp( var_2 );
    return var_3;
}

// --- maps/mp/gametypes/_rank::getweaponrankinfomaxxp ---
getweaponrankinfomaxxp( var_0 )
{
    return int( level.weaponranktable[var_0][3] );
}

// --- maps/mp/gametypes/_rank::updateweaponrank ---
updateweaponrank( var_0, var_1 )
{
    var_2 = getweaponrank( var_1 );

    if ( var_2 == self.pers["weaponRank"] )
        return 0;

    var_3 = self.pers["weaponRank"];
    self.pers["weaponRank"] = var_2;
    self setplayerdata( "weaponRank", var_1, var_2 );
    thread maps\mp\gametypes\_missions::masterychallengeprocess( var_1 );
    return 1;
}

// --- maps/mp/gametypes/_rank::getweaponrank ---
getweaponrank( var_0 )
{
    var_1 = self getplayerdata( "weaponXP", var_0 );
    return getweaponrankforxp( var_1, var_0 );
}

// --- maps/mp/gametypes/_rank::getweaponrankforxp ---
getweaponrankforxp( var_0, var_1 )
{
    if ( !isdefined( var_0 ) )
        var_0 = 0;

    var_2 = tablelookup( "mp/statstable.csv", 4, var_1, 2 );
    var_3 = int( tablelookup( "mp/weaponRankTable.csv", 0, var_2, 1 ) );

    for ( var_4 = 0; var_4 < var_3 + 1; var_4++ )
    {
        if ( var_0 < getweaponrankinfominxp( var_4 ) + getweaponrankinfoxpamt( var_4 ) )
            return var_4;
    }

    return var_4 - 1;
}

// --- maps/mp/gametypes/_rank::getweaponrankinfominxp ---
getweaponrankinfominxp( var_0 )
{
    return int( level.weaponranktable[var_0][1] );
}

// --- maps/mp/gametypes/_rank::getweaponrankinfoxpamt ---
getweaponrankinfoxpamt( var_0 )
{
    return int( level.weaponranktable[var_0][2] );
}

// --- maps/mp/gametypes/_missions::masterychallengeprocess ---
masterychallengeprocess( var_0 )
{
    if ( tablelookup( "mp/allChallengesTable.csv", 0, "ch_" + var_0 + "_mastery", 1 ) == "" )
        return;

    var_1 = 0;

    for ( var_2 = 0; var_2 <= 10; var_2++ )
    {
        var_3 = getweaponattachment( var_0, var_2 );

        if ( var_3 == "" )
            continue;

        if ( maps\mp\gametypes\_class::isattachmentunlocked( var_0, var_3 ) )
            var_1++;
    }

    processchallenge( "ch_" + var_0 + "_mastery", var_1, 1 );
}

// --- maps/mp/gametypes/_missions::getweaponattachment ---
getweaponattachment( var_0, var_1 )
{
    return tablelookup( "mp/statsTable.csv", 4, var_0, 11 + var_1 );
}

// --- maps/mp/gametypes/_missions::processchallenge ---
processchallenge( var_0, var_1, var_2 )
{
    if ( !mayprocesschallenges() )
        return;

    if ( level.players.size < 2 )
        return;

    if ( !maps\mp\_utility::rankingenabled() )
        return;

    if ( !isdefined( var_1 ) )
        var_1 = 1;

    if ( !issubstr( var_0, "_daily" ) && !issubstr( var_0, "_weekly" ) && self isitemunlocked( "tier_90" ) )
    {
        thread processchallenge( var_0 + "_daily", var_1, var_2 );
        thread processchallenge( var_0 + "_weekly", var_1, var_2 );
    }

    var_3 = getchallengestatus( var_0 );

    if ( var_3 == 0 )
        return;

    if ( var_3 > level.challengeinfo[var_0]["targetval"].size )
        return;

    var_4 = maps\mp\gametypes\_hud_util::ch_getprogress( var_0 );

    if ( isdefined( var_2 ) && var_2 )
        var_5 = var_1;
    else
        var_5 = var_4 + var_1;

    var_6 = level.challengeinfo[var_0]["targetval"][var_3];

    if ( var_5 >= var_6 )
    {
        var_7 = 1;
        var_5 = var_6;
    }
    else
        var_7 = 0;

    if ( var_4 < var_5 )
        maps\mp\gametypes\_hud_util::ch_setprogress( var_0, var_5 );

    if ( var_7 )
    {
        thread giverankxpafterwait( var_0, var_3 );
        maps\mp\_matchdata::logchallenge( var_0, var_3 );

        if ( !isdefined( self.challengescompleted ) )
            self.challengescompleted = [];

        var_8 = 0;

        foreach ( var_10 in self.challengescompleted )
        {
            if ( var_10 == var_0 )
                var_8 = 1;
        }

        if ( !var_8 )
            self.challengescompleted[self.challengescompleted.size] = var_0;

        var_3++;
        maps\mp\gametypes\_hud_util::ch_setstate( var_0, var_3 );
        self.challengedata[var_0] = var_3;
        thread maps\mp\gametypes\_hud_message::challengesplashnotify( var_0 );
    }
}

// --- maps/mp/gametypes/_missions::mayprocesschallenges ---
mayprocesschallenges()
{
    return level.rankedmatch;
}

// --- maps/mp/gametypes/_missions::getchallengestatus ---
getchallengestatus( var_0 )
{
    if ( isdefined( self.challengedata[var_0] ) )
        return self.challengedata[var_0];
    else
        return 0;
}

// --- maps/mp/gametypes/_missions::giverankxpafterwait ---
giverankxpafterwait( var_0, var_1 )
{
    self endon( "disconnect" );
    wait 0.25;
    maps\mp\gametypes\_rank::giverankxp( "challenge", level.challengeinfo[var_0]["reward"][var_1], undefined, undefined, var_0 );
}

// --- maps/mp/_matchdata::logchallenge ---
logchallenge( var_0, var_1 )
{
    if ( !canlogclient( self ) )
        return;

    if ( issubstr( var_0, "_daily" ) || issubstr( var_0, "_weekly" ) )
        return;

    var_2 = getmatchdata( "players", self.clientid, "challengeCount" );

    if ( var_2 < level.maxnumchallengesperplayer )
    {
        setmatchdata( "players", self.clientid, "challenge", var_2, var_0 );
        setmatchdata( "players", self.clientid, "tier", var_2, var_1 );
        setmatchdata( "players", self.clientid, "challengeCount", var_2 + 1 );
    }
}

// --- maps/mp/_matchdata::canlogclient ---
canlogclient( var_0 )
{
    return var_0.clientid < level.maxlogclients;
}

// --- maps/mp/gametypes/_hud_message::challengesplashnotify ---
challengesplashnotify( var_0 )
{
    self endon( "disconnect" );
    waittillframeend;
    wait 0.05;
    var_1 = maps\mp\gametypes\_hud_util::ch_getstate( var_0 ) - 1;
    var_2 = maps\mp\gametypes\_hud_util::ch_gettarget( var_0, var_1 );

    if ( var_2 == 0 )
        var_2 = 1;

    if ( var_0 == "ch_longersprint_pro" )
        var_2 = int( var_2 / 5280 );

    var_3 = spawnstruct();
    var_3.type = "challenge";
    var_3.optionalnumber = var_2;
    var_3.name = var_0;
    var_3.sound = tablelookup( "mp/splashTable.csv", 0, var_3.name, 9 );
    var_3.slot = 0;
    thread actionnotify( var_3 );
}

// --- maps/mp/gametypes/_class::isattachmentunlocked ---
isattachmentunlocked( var_0, var_1 )
{
    var_2 = 0;
    var_3 = 2;
    var_4 = 4;
    var_5 = self getplayerdata( "weaponRank", var_0 );
    var_6 = int( tablelookup( "mp/weaponRankTable.csv", var_2, maps\mp\_utility::getweaponclass( var_0 ), var_3 ) );
    var_7 = int( tablelookup( "mp/weaponRankTable.csv", var_6, var_1, var_4 ) );

    if ( var_5 >= var_7 )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_rank::updateweaponrankannouncehud ---
updateweaponrankannouncehud()
{
    self endon( "disconnect" );
    self notify( "update_weapon_rank" );
    self endon( "update_weapon_rank" );
    var_0 = self.pers["team"];

    if ( !isdefined( var_0 ) )
        return;

    if ( !maps\mp\_utility::levelflag( "game_over" ) )
        level common_scripts\utility::waittill_notify_or_timeout( "game_over", 0.25 );

    thread maps\mp\gametypes\_hud_message::weaponpromotionsplashnotify();
}

// --- maps/mp/gametypes/_hud_message::weaponpromotionsplashnotify ---
weaponpromotionsplashnotify()
{
    self endon( "disconnect" );
    var_0 = spawnstruct();
    var_0.name = "promotion_weapon";
    var_0.type = "weaponRank";
    var_0.sound = "mp_level_up";
    var_0.slot = 0;
    thread actionnotify( var_0 );
}

// --- maps/mp/gametypes/_rank::xppointspopup ---
xppointspopup( var_0, var_1, var_2, var_3 )
{
    self endon( "disconnect" );
    self endon( "joined_team" );
    self endon( "joined_spectators" );

    if ( var_0 == 0 )
        return;

    self notify( "xpPointsPopup" );
    self endon( "xpPointsPopup" );
    self.xpupdatetotal += var_0;
    self.bonusupdatetotal += var_1;
    wait 0.05;

    if ( self.xpupdatetotal < 0 )
        self.hud_xppointspopup.label = &"";
    else
        self.hud_xppointspopup.label = &"MP_PLUS";

    self.hud_xppointspopup.color = var_2;
    self.hud_xppointspopup.glowcolor = var_2;
    self.hud_xppointspopup.glowalpha = var_3;
    self.hud_xppointspopup setvalue( self.xpupdatetotal );
    self.hud_xppointspopup.alpha = 0.85;
    self.hud_xppointspopup thread maps\mp\gametypes\_hud::fontpulse( self );
    var_4 = max( int( self.bonusupdatetotal / 20 ), 1 );

    if ( self.bonusupdatetotal )
    {
        while ( self.bonusupdatetotal > 0 )
        {
            self.xpupdatetotal += min( self.bonusupdatetotal, var_4 );
            self.bonusupdatetotal -= min( self.bonusupdatetotal, var_4 );
            self.hud_xppointspopup setvalue( self.xpupdatetotal );
            wait 0.05;
        }
    }
    else
        wait 1.0;

    self.hud_xppointspopup fadeovertime( 0.75 );
    self.hud_xppointspopup.alpha = 0;
    self.xpupdatetotal = 0;
}

// --- maps/mp/gametypes/_hud::fontpulse ---
fontpulse( var_0 )
{
    self notify( "fontPulse" );
    self endon( "fontPulse" );
    self endon( "death" );
    var_0 endon( "disconnect" );
    var_0 endon( "joined_team" );
    var_0 endon( "joined_spectators" );
    self changefontscaleovertime( self.inframes * 0.05 );
    self.fontscale = self.maxfontscale;
    wait(self.inframes * 0.05);
    self changefontscaleovertime( self.outframes * 0.05 );
    self.fontscale = self.basefontscale;
}

// --- maps/mp/_utility::getgametypenumlives ---
getgametypenumlives()
{
    return getwatcheddvar( "numlives" );
}

// --- maps/mp/gametypes/_hud_message::splashnotify ---
splashnotify( var_0, var_1 )
{
    self endon( "disconnect" );
    wait 0.05;
    var_2 = spawnstruct();
    var_2.name = var_0;
    var_2.optionalnumber = var_1;
    var_2.sound = tablelookup( "mp/splashTable.csv", 0, var_2.name, 9 );
    var_2.slot = 0;
    thread actionnotify( var_2 );
}

// --- maps/mp/gametypes/_missions::isweaponchallenge ---
isweaponchallenge( var_0 )
{
    if ( !isdefined( var_0 ) )
        return 0;

    var_1 = getchallengefilter( var_0 );

    if ( isdefined( var_1 ) && var_1 == "riotshield" )
        return 1;

    var_2 = strtok( var_0, "_" );

    for ( var_3 = 0; var_3 < var_2.size; var_3++ )
    {
        var_4 = var_2[var_3];

        if ( var_4 == "iw5" )
            var_4 = var_2[var_3] + "_" + var_2[var_3 + 1];

        if ( maps\mp\gametypes\_class::isvalidprimary( var_4, 0 ) || maps\mp\gametypes\_class::isvalidsecondary( var_4, "specialty_null", "specialty_null", 0 ) )
            return 1;
    }

    return 0;
}

// --- maps/mp/gametypes/_missions::getchallengefilter ---
getchallengefilter( var_0 )
{
    return tablelookup( "mp/allChallengesTable.csv", 0, var_0, 5 );
}

// --- maps/mp/gametypes/_class::isvalidprimary ---
isvalidprimary( var_0, var_1 )
{
    if ( !isdefined( var_1 ) )
        var_1 = 1;

    switch ( var_0 )
    {
        case "riotshield":
        case "xm25":
        case "iw5_m60jugg":
        case "iw5_riotshieldjugg":
        case "iw5_m4":
        case "iw5_ak47":
        case "iw5_m16":
        case "iw5_fad":
        case "iw5_acr":
        case "iw5_type95":
        case "iw5_mk14":
        case "iw5_scar":
        case "iw5_g36c":
        case "iw5_cm901":
        case "iw5_mp5":
        case "iw5_mp7":
        case "iw5_m9":
        case "iw5_p90":
        case "iw5_pp90m1":
        case "iw5_ump45":
        case "iw5_barrett":
        case "iw5_rsass":
        case "iw5_dragunov":
        case "iw5_msr":
        case "iw5_as50":
        case "iw5_ksg":
        case "iw5_1887":
        case "iw5_striker":
        case "iw5_aa12":
        case "iw5_usas12":
        case "iw5_spas12":
        case "iw5_m60":
        case "iw5_mk46":
        case "iw5_pecheneg":
        case "iw5_sa80":
        case "iw5_mg36":
        case "iw5_l96a1":
            return 1;
        default:
            if ( var_1 )
            {

            }

            return 0;
    }
}

// --- maps/mp/gametypes/_class::isvalidsecondary ---
isvalidsecondary( var_0, var_1, var_2, var_3 )
{
    if ( !isdefined( var_3 ) )
        var_3 = 1;

    switch ( var_0 )
    {
        case "rpg":
        case "stinger":
        case "javelin":
        case "xm25":
        case "m320":
        case "iw5_usp45":
        case "iw5_mp412jugg":
        case "iw5_usp45jugg":
        case "iw5_44magnum":
        case "iw5_deserteagle":
        case "iw5_mp412":
        case "iw5_g18":
        case "iw5_fmg9":
        case "iw5_mp9":
        case "iw5_skorpion":
        case "iw5_p99":
        case "iw5_fnfiveseven":
        case "iw5_smaw":
            return 1;
        case "riotshield":
        case "iw5_m4":
        case "iw5_ak47":
        case "iw5_m16":
        case "iw5_fad":
        case "iw5_acr":
        case "iw5_type95":
        case "iw5_mk14":
        case "iw5_scar":
        case "iw5_g36c":
        case "iw5_cm901":
        case "iw5_mp5":
        case "iw5_mp7":
        case "iw5_m9":
        case "iw5_p90":
        case "iw5_pp90m1":
        case "iw5_ump45":
        case "iw5_barrett":
        case "iw5_rsass":
        case "iw5_dragunov":
        case "iw5_msr":
        case "iw5_as50":
        case "iw5_ksg":
        case "iw5_1887":
        case "iw5_striker":
        case "iw5_aa12":
        case "iw5_usas12":
        case "iw5_spas12":
        case "iw5_m60":
        case "iw5_mk46":
        case "iw5_pecheneg":
        case "iw5_sa80":
        case "iw5_mg36":
        case "iw5_l96a1":
            if ( getdvarint( "scr_game_perks" ) == 1 && ( var_1 == "specialty_twoprimaries" || var_2 == "specialty_twoprimaries" ) )
                return 1;
            else
                return 0;
        default:
            if ( var_3 )
            {

            }

            return 0;
    }
}

// --- maps/mp/_matchdata::logweaponstat ---
logweaponstat( var_0, var_1, var_2 )
{
    if ( !canlogclient( self ) )
        return;

    if ( maps\mp\_utility::iskillstreakweapon( var_0 ) )
        return;

    var_3 = getmatchdata( "players", self.clientid, "weaponStats", var_0, var_1 );

    if ( var_1 == "kills" || var_1 == "deaths" || var_1 == "headShots" )
    {
        if ( var_3 + var_2 > 255 )
            setmatchdata( "players", self.clientid, "weaponStats", var_0, var_1, 255 );
        else
            setmatchdata( "players", self.clientid, "weaponStats", var_0, var_1, var_3 + var_2 );
    }

    setmatchdata( "players", self.clientid, "weaponStats", var_0, var_1, var_3 + var_2 );
}

// --- maps/mp/_utility::incplayerstat ---
incplayerstat( var_0, var_1 )
{
    var_2 = self.stats["stats_" + var_0];
    var_2.value += var_1;
}

// --- maps/mp/gametypes/_rank::endgameupdate ---
endgameupdate()
{
    var_0 = self;
}

// --- maps/mp/_utility::matchmakinggame ---
matchmakinggame()
{
    return level.onlinegame && !getdvarint( "xblive_privatematch" );
}

// --- maps/mp/_utility::gettimelimit ---
gettimelimit()
{
    if ( inovertime() && ( !isdefined( game["inNukeOvertime"] ) || !game["inNukeOvertime"] ) )
    {
        var_0 = int( getdvar( "overtimeTimeLimit" ) );

        if ( isdefined( var_0 ) )
        {
            return var_0;
            return;
        }

        return 1;
        return;
    }
    else if ( isdefined( level.dd ) && level.dd && isdefined( level.bombexploded ) && level.bombexploded > 0 )
        return getwatcheddvar( "timelimit" ) + level.bombexploded * level.ddtimetoadd;
    else
        return getwatcheddvar( "timelimit" );
}

// --- maps/mp/_utility::inovertime ---
inovertime()
{
    return isdefined( game["status"] ) && game["status"] == "overtime";
}

// --- maps/mp/gametypes/_rank::getspm ---
getspm()
{
    var_0 = getrank() + 1;
    return ( 3 + var_0 * 0.5 ) * 10;
}

// --- maps/mp/gametypes/_gamelogic::updatewinlossstats ---
updatewinlossstats( var_0 )
{
    if ( maps\mp\_utility::privatematch() )
        return;

    if ( !maps\mp\_utility::waslastround() )
        return;

    var_1 = level.players;

    if ( !isdefined( var_0 ) || isdefined( var_0 ) && isstring( var_0 ) && var_0 == "tie" )
    {
        foreach ( var_3 in level.players )
        {
            if ( isdefined( var_3.connectedpostgame ) )
                continue;

            if ( level.hostforcedend && var_3 ishost() )
            {
                var_3 maps\mp\gametypes\_persistence::statset( "currentWinStreak", 0 );
                continue;
            }

            updatetiestats( var_3 );
        }
    }
    else if ( isplayer( var_0 ) )
    {
        if ( level.hostforcedend && var_0 ishost() )
        {
            var_0 maps\mp\gametypes\_persistence::statset( "currentWinStreak", 0 );
            return;
        }

        updatewinstats( var_0 );
    }
    else if ( isstring( var_0 ) )
    {
        foreach ( var_3 in level.players )
        {
            if ( isdefined( var_3.connectedpostgame ) )
                continue;

            if ( level.hostforcedend && var_3 ishost() )
            {
                var_3 maps\mp\gametypes\_persistence::statset( "currentWinStreak", 0 );
                continue;
            }

            if ( var_0 == "tie" )
            {
                updatetiestats( var_3 );
                continue;
            }

            if ( var_3.pers["team"] == var_0 )
            {
                updatewinstats( var_3 );
                continue;
            }

            var_3 maps\mp\gametypes\_persistence::statset( "currentWinStreak", 0 );
        }
    }
}

// --- maps/mp/gametypes/_gamelogic::updatetiestats ---
updatetiestats( var_0 )
{
    if ( !var_0 maps\mp\_utility::rankingenabled() )
        return;

    var_0 maps\mp\gametypes\_persistence::statadd( "losses", -1 );
    var_0 maps\mp\gametypes\_persistence::statadd( "ties", 1 );
    var_0 maps\mp\_utility::updatepersratio( "winLossRatio", "wins", "losses" );
    var_0 maps\mp\gametypes\_persistence::statset( "currentWinStreak", 0 );
}

// --- maps/mp/gametypes/_persistence::statadd ---
statadd( var_0, var_1, var_2 )
{
    if ( !maps\mp\_utility::rankingenabled() )
        return;

    if ( isdefined( var_2 ) )
    {
        var_3 = self getplayerdata( var_0, var_2 );
        self setplayerdata( var_0, var_2, var_1 + var_3 );
    }
    else
    {
        var_3 = self getplayerdata( var_0 );
        self setplayerdata( var_0, var_1 + var_3 );
    }
}

// --- maps/mp/_utility::updatepersratio ---
updatepersratio( var_0, var_1, var_2 )
{
    var_3 = maps\mp\gametypes\_persistence::statget( var_1 );
    var_4 = maps\mp\gametypes\_persistence::statget( var_2 );

    if ( var_4 == 0 )
        var_4 = 1;

    maps\mp\gametypes\_persistence::statset( var_0, int( var_3 * 1000 / var_4 ) );
}

// --- maps/mp/gametypes/_persistence::statget ---
statget( var_0 )
{
    return self getplayerdata( var_0 );
}

// --- maps/mp/gametypes/_gamelogic::updatewinstats ---
updatewinstats( var_0 )
{
    if ( !var_0 maps\mp\_utility::rankingenabled() )
        return;

    var_0 maps\mp\gametypes\_persistence::statadd( "losses", -1 );
    var_0 maps\mp\gametypes\_persistence::statadd( "wins", 1 );
    var_0 maps\mp\_utility::updatepersratio( "winLossRatio", "wins", "losses" );
    var_0 maps\mp\gametypes\_persistence::statadd( "currentWinStreak", 1 );
    var_1 = var_0 maps\mp\gametypes\_persistence::statget( "currentWinStreak" );

    if ( var_1 > var_0 maps\mp\gametypes\_persistence::statget( "winStreak" ) )
        var_0 maps\mp\gametypes\_persistence::statset( "winStreak", var_1 );

    var_0 maps\mp\gametypes\_persistence::statsetchild( "round", "win", 1 );
    var_0 maps\mp\gametypes\_persistence::statsetchild( "round", "loss", 0 );
}

// --- maps/mp/gametypes/_persistence::statsetchild ---
statsetchild( var_0, var_1, var_2 )
{
    if ( !maps\mp\_utility::rankingenabled() )
        return;

    self setplayerdata( var_0, var_1, var_2 );
}

// --- maps/mp/_utility::privatematch ---
privatematch()
{
    return level.onlinegame && getdvarint( "xblive_privatematch" );
}

// --- maps/mp/_utility::waslastround ---
waslastround()
{
    if ( level.forcedend )
        return 1;

    if ( !level.teambased )
        return 1;

    if ( hitroundlimit() || hitwinlimit() )
        return 1;

    return 0;
}

// --- maps/mp/_utility::hitroundlimit ---
hitroundlimit()
{
    if ( getwatcheddvar( "roundlimit" ) <= 0 )
        return 0;

    return game["roundsPlayed"] >= getwatcheddvar( "roundlimit" );
}

// --- maps/mp/_utility::hitwinlimit ---
hitwinlimit()
{
    if ( getwatcheddvar( "winlimit" ) <= 0 )
        return 0;

    if ( !level.teambased )
        return 1;

    if ( getroundswon( "allies" ) >= getwatcheddvar( "winlimit" ) || getroundswon( "axis" ) >= getwatcheddvar( "winlimit" ) )
        return 1;

    return 0;
}

// --- maps/mp/_utility::getroundswon ---
getroundswon( var_0 )
{
    return game["roundsWon"][var_0];
}

// --- maps/mp/gametypes/_gamelogic::displayroundend ---
displayroundend( var_0, var_1 )
{
    foreach ( var_3 in level.players )
    {
        if ( isdefined( var_3.connectedpostgame ) || var_3.pers["team"] == "spectator" )
            continue;

        if ( level.teambased )
        {
            var_3 thread maps\mp\gametypes\_hud_message::teamoutcomenotify( var_0, 1, var_1 );
            continue;
        }

        var_3 thread maps\mp\gametypes\_hud_message::outcomenotify( var_0, var_1 );
    }

    if ( !maps\mp\_utility::waslastround() )
        level notify( "round_win", var_0 );

    if ( maps\mp\_utility::waslastround() )
        roundendwait( level.roundenddelay, 0 );
    else
        roundendwait( level.roundenddelay, 1 );
}

// --- maps/mp/gametypes/_gamelogic::checkroundswitch ---
checkroundswitch()
{
    if ( !level.teambased )
        return 0;

    if ( !isdefined( level.roundswitch ) || !level.roundswitch )
        return 0;

    if ( game["roundsPlayed"] % level.roundswitch == 0 )
    {
        onroundswitch();
        return 1;
    }

    return 0;
}

// --- maps/mp/gametypes/_gamelogic::onroundswitch ---
onroundswitch()
{
    if ( !isdefined( game["switchedsides"] ) )
        game["switchedsides"] = 0;

    if ( game["roundsWon"]["allies"] == maps\mp\_utility::getwatcheddvar( "winlimit" ) - 1 && game["roundsWon"]["axis"] == maps\mp\_utility::getwatcheddvar( "winlimit" ) - 1 )
    {
        var_0 = getbetterteam();

        if ( var_0 != game["defenders"] )
            game["switchedsides"] = !game["switchedsides"];
        else
            level.halftimesubcaption = "";

        level.halftimetype = "overtime";
    }
    else
    {
        level.halftimetype = "halftime";
        game["switchedsides"] = !game["switchedsides"];
    }
}

// --- maps/mp/gametypes/_gamelogic::getbetterteam ---
getbetterteam()
{
    var_0["allies"] = 0;
    var_0["axis"] = 0;
    var_1["allies"] = 0;
    var_1["axis"] = 0;

    foreach ( var_3 in level.players )
    {
        var_4 = var_3.pers["team"];

        if ( isdefined( var_4 ) && ( var_4 == "allies" || var_4 == "axis" ) )
        {
            var_0[var_4] += var_3.kills;
            var_1[var_4] += var_3.deaths;
        }
    }

    if ( var_0["allies"] > var_0["axis"] )
        return "allies";
    else if ( var_0["axis"] > var_0["allies"] )
        return "axis";

    if ( var_1["allies"] < var_1["axis"] )
        return "allies";
    else if ( var_1["axis"] < var_1["allies"] )
        return "axis";

    if ( randomint( 2 ) == 0 )
        return "allies";

    return "axis";
}

// --- maps/mp/gametypes/_gamelogic::displayroundswitch ---
displayroundswitch()
{
    var_0 = level.halftimetype;

    if ( var_0 == "halftime" )
    {
        if ( maps\mp\_utility::getwatcheddvar( "roundlimit" ) )
        {
            if ( game["roundsPlayed"] * 2 == maps\mp\_utility::getwatcheddvar( "roundlimit" ) )
                var_0 = "halftime";
            else
                var_0 = "intermission";
        }
        else if ( maps\mp\_utility::getwatcheddvar( "winlimit" ) )
        {
            if ( game["roundsPlayed"] == maps\mp\_utility::getwatcheddvar( "winlimit" ) - 1 )
                var_0 = "halftime";
            else
                var_0 = "intermission";
        }
        else
            var_0 = "intermission";
    }

    level notify( "round_switch", var_0 );

    foreach ( var_2 in level.players )
    {
        if ( isdefined( var_2.connectedpostgame ) || var_2.pers["team"] == "spectator" )
            continue;

        var_2 thread maps\mp\gametypes\_hud_message::teamoutcomenotify( var_0, 1, level.halftimesubcaption );
    }

    roundendwait( level.halftimeroundenddelay, 0 );
}

// --- maps/mp/gametypes/_gamelogic::updateendreasontext ---
updateendreasontext( var_0 )
{
    if ( !level.teambased )
        return 1;

    if ( maps\mp\_utility::hitroundlimit() )
        return &"MP_ROUND_LIMIT_REACHED";

    if ( maps\mp\_utility::hitwinlimit() )
        return &"MP_SCORE_LIMIT_REACHED";

    if ( var_0 == "axis" )
        return &"SPETSNAZ_WIN";
    else
        return &"SAS_WIN";
}

// --- maps/mp/gametypes/_gamelogic::displaygameend ---
displaygameend( var_0, var_1 )
{
    foreach ( var_3 in level.players )
    {
        if ( isdefined( var_3.connectedpostgame ) || var_3.pers["team"] == "spectator" )
            continue;

        if ( level.teambased )
        {
            var_3 thread maps\mp\gametypes\_hud_message::teamoutcomenotify( var_0, 0, var_1 );
            continue;
        }

        var_3 thread maps\mp\gametypes\_hud_message::outcomenotify( var_0, var_1 );
    }

    level notify( "game_win", var_0 );
    roundendwait( level.postroundtime, 1 );
}

// --- maps/mp/gametypes/_gamelogic::processlobbydata ---
processlobbydata()
{
    var_0 = 0;

    foreach ( var_2 in level.players )
    {
        if ( !isdefined( var_2 ) )
            continue;

        var_2.clientmatchdataid = var_0;
        var_0++;

        if ( level.ps3 && var_2.name.size > level.maxnamelength )
        {
            var_3 = "";

            for ( var_4 = 0; var_4 < level.maxnamelength - 3; var_4++ )
                var_3 += var_2.name[var_4];

            var_3 += "...";
        }
        else
            var_3 = var_2.name;

        setclientmatchdata( "players", var_2.clientmatchdataid, "xuid", var_3 );
    }

    maps\mp\_awards::assignawards();
    maps\mp\gametypes\_scoreboard::processlobbyscoreboards();
    sendclientmatchdata();
}

// --- maps/mp/_awards::assignawards ---
assignawards()
{
    foreach ( var_1 in level.players )
    {
        if ( !var_1 maps\mp\_utility::rankingenabled() )
            return;

        var_2 = var_1 maps\mp\_utility::getplayerstat( "kills" );
        var_3 = var_1 maps\mp\_utility::getplayerstat( "deaths" );

        if ( var_3 == 0 )
            var_3 = 1;

        var_1 maps\mp\_utility::setplayerstat( "kdratio", var_2 / var_3 );

        if ( isalive( var_1 ) )
        {
            var_4 = gettime() - var_1.spawntime;
            var_1 maps\mp\_utility::setplayerstatifgreater( "longestlife", var_4 );
        }
    }

    foreach ( var_11, var_7 in level.awards )
    {
        if ( !isdefined( level.awards[var_11].process ) )
            continue;

        var_8 = level.awards[var_11].process;
        var_9 = level.awards[var_11].var1;
        var_10 = level.awards[var_11].var2;

        if ( isdefined( var_9 ) && isdefined( var_10 ) )
        {
            [[ var_8 ]]( var_11, var_9, var_10 );
            continue;
        }

        if ( isdefined( var_9 ) )
        {
            [[ var_8 ]]( var_11, var_9 );
            continue;
        }

        [[ var_8 ]]( var_11 );
    }

    foreach ( var_11, var_7 in level.awards )
    {
        if ( !ismultiaward( var_11 ) )
            continue;

        var_13 = level.awards[var_11].award1_ref;
        var_14 = level.awards[var_11].award2_ref;
        var_15 = getawardwinners( var_13 );
        var_16 = getawardwinners( var_14 );

        if ( !isdefined( var_15 ) || !isdefined( var_16 ) )
            continue;

        foreach ( var_18 in var_15 )
        {
            foreach ( var_20 in var_16 )
            {
                if ( var_18 == var_20 )
                {
                    addawardwinner( var_11, var_18 );
                    var_1 = maps\mp\_utility::playerforclientid( var_18 );
                    var_21 = var_1 maps\mp\_utility::getplayerstat( var_13 );
                    var_22 = var_1 maps\mp\_utility::getplayerstat( var_14 );
                    var_1 maps\mp\_utility::setplayerstat( var_11, encoderatio( var_21, var_22 ) );
                }
            }
        }
    }

    foreach ( var_11, var_7 in level.awards )
    {
        if ( !isawardflag( var_11 ) )
            assignaward( var_11 );
    }

    foreach ( var_1 in level.players )
    {
        var_27 = var_1 getplayerdata( "round", "awardCount" );

        for ( var_28 = 0; var_28 < var_27 && var_28 < 3; var_28++ )
        {
            var_7 = var_1 getplayerdata( "round", "awards", var_28, "award" );
            var_29 = var_1 getplayerdata( "round", "awards", var_28, "value" );
        }
    }
}

// --- maps/mp/_awards::ismultiaward ---
ismultiaward( var_0 )
{
    return getawardtype( var_0 ) == "multi";
}

// --- maps/mp/_awards::getawardtype ---
getawardtype( var_0 )
{
    if ( isdefined( level.awards[var_0].type ) )
        return level.awards[var_0].type;
    else
        return "none";
}

// --- maps/mp/_awards::getawardwinners ---
getawardwinners( var_0 )
{
    return level.awards[var_0].winners;
}

// --- maps/mp/_awards::addawardwinner ---
addawardwinner( var_0, var_1 )
{
    foreach ( var_3 in level.awards[var_0].winners )
    {
        if ( var_3 == var_1 )
            return;
    }

    level.awards[var_0].winners[level.awards[var_0].winners.size] = var_1;
}

// --- maps/mp/_awards::encoderatio ---
encoderatio( var_0, var_1 )
{
    return var_0 + ( var_1 << 16 );
}

// --- maps/mp/_awards::isawardflag ---
isawardflag( var_0 )
{
    return getawardtype( var_0 ) == "flag";
}

// --- maps/mp/_awards::assignaward ---
assignaward( var_0 )
{
    var_1 = getawardwinners( var_0 );

    if ( !isdefined( var_1 ) )
        return;

    foreach ( var_3 in var_1 )
    {
        foreach ( var_5 in level.players )
        {
            if ( var_5.clientid == var_3 )
                var_5 giveaward( var_0 );
        }
    }
}

// --- maps/mp/_awards::giveaward ---
giveaward( var_0 )
{
    var_1 = self getplayerdata( "round", "awardCount" );
    incplayerrecord( var_0 );

    if ( hasdisplayvalue( var_0 ) )
    {
        if ( isstataward( var_0 ) )
        {

        }

        var_2 = maps\mp\_utility::getplayerstat( var_0 );
    }
    else
        var_2 = 1;

    var_2 = getformattedvalue( var_0, var_2 );

    if ( var_1 < 5 )
    {
        self setplayerdata( "round", "awards", var_1, "award", var_0 );
        self setplayerdata( "round", "awards", var_1, "value", var_2 );
    }

    var_1++;
    self setplayerdata( "round", "awardCount", var_1 );
    maps\mp\_matchdata::logaward( var_0 );

    if ( var_1 == 1 )
        maps\mp\_highlights::givehighlight( var_0, var_2 );
}

// --- maps/mp/_awards::incplayerrecord ---
incplayerrecord( var_0 )
{
    var_1 = self getplayerdata( "awards", var_0 );
    self setplayerdata( "awards", var_0, var_1 + 1 );
}

// --- maps/mp/_awards::hasdisplayvalue ---
hasdisplayvalue( var_0 )
{
    var_1 = getawardtype( var_0 );

    switch ( var_1 )
    {
        case "derived":
            var_2 = 0;
            break;
        case "multi":
        case "stat":
        default:
            var_2 = 1;
            break;
    }

    return var_2;
}

// --- maps/mp/_awards::isstataward ---
isstataward( var_0 )
{
    return getawardtype( var_0 ) == "stat";
}

// --- maps/mp/_awards::getformattedvalue ---
getformattedvalue( var_0, var_1 )
{
    var_2 = tablelookup( "mp/awardTable.csv", 1, var_0, 7 );

    switch ( var_2 )
    {
        case "float":
            var_1 = maps\mp\_utility::limitdecimalplaces( var_1, 2 );
            var_1 *= 100;
            break;
        case "distance":
        case "none":
        case "count":
        case "time":
        case "multi":
        case "ratio":
        default:
            break;
    }

    var_1 = int( var_1 );
    return var_1;
}

// --- maps/mp/_utility::limitdecimalplaces ---
limitdecimalplaces( var_0, var_1 )
{
    var_2 = 1;

    for ( var_3 = 0; var_3 < var_1; var_3++ )
        var_2 *= 10;

    var_4 = var_0 * var_2;
    var_4 = int( var_4 );
    var_4 /= var_2;
    return var_4;
}

// --- maps/mp/_utility::getplayerstat ---
getplayerstat( var_0 )
{
    return self.stats["stats_" + var_0].value;
}

// --- maps/mp/_matchdata::logaward ---
logaward( var_0 )
{
    if ( !canlogclient( self ) )
        return;

    var_1 = getmatchdata( "players", self.clientid, "awardCount" );

    if ( var_1 < level.maxnumawardsperplayer )
    {
        setmatchdata( "players", self.clientid, "awards", var_1, var_0 );
        setmatchdata( "players", self.clientid, "awardCount", var_1 + 1 );
    }
}

// --- maps/mp/_highlights::givehighlight ---
givehighlight( var_0, var_1 )
{
    var_2 = getclientmatchdata( "highlightCount" );

    if ( var_2 < 18 )
    {
        setclientmatchdata( "highlights", var_2, "award", var_0 );
        setclientmatchdata( "highlights", var_2, "clientId", self.clientmatchdataid );
        setclientmatchdata( "highlights", var_2, "value", var_1 );
        var_2++;
        setclientmatchdata( "highlightCount", var_2 );
    }
}

// --- maps/mp/_utility::setplayerstat ---
setplayerstat( var_0, var_1 )
{
    var_2 = self.stats["stats_" + var_0];
    var_2.value = var_1;
    var_2.time = gettime();
}

// --- maps/mp/_utility::setplayerstatifgreater ---
setplayerstatifgreater( var_0, var_1 )
{
    var_2 = getplayerstat( var_0 );

    if ( var_1 > var_2 )
        setplayerstat( var_0, var_1 );
}

// --- maps/mp/_utility::playerforclientid ---
playerforclientid( var_0 )
{
    foreach ( var_2 in level.players )
    {
        if ( var_2.clientid == var_0 )
            return var_2;
    }

    return undefined;
}

// --- maps/mp/_scoreboard::processlobbyscoreboards ---
processlobbyscoreboards()
{
    foreach ( var_1 in level.placement["all"] )
        var_1 setplayerscoreboardinfo();

    if ( level.teambased )
    {
        var_3 = getteamscore( "allies" );
        var_4 = getteamscore( "axis" );

        if ( var_3 == var_4 )
            var_5 = "tied";
        else if ( var_3 > var_4 )
            var_5 = "allies";
        else
            var_5 = "axis";

        if ( var_5 == "tied" )
        {
            buildscoreboardtype( "allies" );
            buildscoreboardtype( "axis" );

            foreach ( var_1 in level.players )
            {
                if ( var_1.pers["team"] == "spectator" )
                {
                    var_1 setplayerdata( "round", "scoreboardType", "allies" );
                    continue;
                }

                var_1 setplayerdata( "round", "scoreboardType", var_1.pers["team"] );
            }
        }
        else
        {
            buildscoreboardtype( var_5 );

            foreach ( var_1 in level.players )
                var_1 setplayerdata( "round", "scoreboardType", var_5 );
        }
    }
    else
    {
        buildscoreboardtype( "neutral" );

        foreach ( var_1 in level.players )
            var_1 setplayerdata( "round", "scoreboardType", "neutral" );
    }

    foreach ( var_1 in level.players )
        var_1 setclientdvars( "player_summary_xp", var_1.pers["summary"]["xp"], "player_summary_score", var_1.pers["summary"]["score"], "player_summary_challenge", var_1.pers["summary"]["challenge"], "player_summary_match", var_1.pers["summary"]["match"], "player_summary_misc", var_1.pers["summary"]["misc"] );
}

// --- maps/mp/_scoreboard::setplayerscoreboardinfo ---
setplayerscoreboardinfo()
{
    var_0 = getclientmatchdata( "scoreboardPlayerCount" );

    if ( var_0 <= 24 )
    {
        setclientmatchdata( "players", self.clientmatchdataid, "score", self.pers["score"] );
        var_1 = maps\mp\_utility::getplayerstat( "kills" );
        setclientmatchdata( "players", self.clientmatchdataid, "kills", var_1 );
        var_2 = maps\mp\_utility::getplayerstat( "assists" );
        setclientmatchdata( "players", self.clientmatchdataid, "assists", var_2 );
        var_3 = maps\mp\_utility::getplayerstat( "deaths" );
        setclientmatchdata( "players", self.clientmatchdataid, "deaths", var_3 );
        var_4 = game[self.pers["team"]];
        setclientmatchdata( "players", self.clientmatchdataid, "faction", var_4 );
        var_0++;
        setclientmatchdata( "scoreboardPlayerCount", var_0 );
    }
    else
    {

    }
}

// --- maps/mp/_scoreboard::buildscoreboardtype ---
buildscoreboardtype( var_0 )
{
    if ( var_0 == "neutral" )
    {
        var_1 = 0;

        foreach ( var_3 in level.placement["all"] )
        {
            setclientmatchdata( "scoreboards", var_0, var_1, var_3.clientmatchdataid );
            var_1++;
        }
    }
    else
    {
        var_5 = maps\mp\_utility::getotherteam( var_0 );
        var_1 = 0;

        foreach ( var_3 in level.placement[var_0] )
        {
            setclientmatchdata( "scoreboards", var_0, var_1, var_3.clientmatchdataid );
            var_1++;
        }

        foreach ( var_3 in level.placement[var_5] )
        {
            setclientmatchdata( "scoreboards", var_0, var_1, var_3.clientmatchdataid );
            var_1++;
        }
    }
}

// --- maps/mp/_utility::getotherteam ---
getotherteam( var_0 )
{
    if ( var_0 == "allies" )
        return "axis";
    else if ( var_0 == "axis" )
        return "allies";
}

// --- maps/mp/gametypes/_gamelogic::checkforpersonalbests ---
checkforpersonalbests()
{
    foreach ( var_1 in level.players )
    {
        if ( !isdefined( var_1 ) )
            continue;

        if ( var_1 maps\mp\_utility::rankingenabled() )
        {
            var_2 = var_1 getplayerdata( "round", "kills" );
            var_3 = var_1 getplayerdata( "round", "deaths" );
            var_4 = var_1.pers["summary"]["xp"];
            var_5 = var_1 getplayerdata( "bestKills" );
            var_6 = var_1 getplayerdata( "mostDeaths" );
            var_7 = var_1 getplayerdata( "mostXp" );

            if ( var_2 > var_5 )
                var_1 setplayerdata( "bestKills", var_2 );

            if ( var_4 > var_7 )
                var_1 setplayerdata( "mostXp", var_4 );

            if ( var_3 > var_6 )
                var_1 setplayerdata( "mostDeaths", var_3 );

            var_1 checkforbestweapon();
            var_1 maps\mp\_matchdata::logplayerxp( var_4, "totalXp" );
            var_1 maps\mp\_matchdata::logplayerxp( var_1.pers["summary"]["score"], "scoreXp" );
            var_1 maps\mp\_matchdata::logplayerxp( var_1.pers["summary"]["challenge"], "challengeXp" );
            var_1 maps\mp\_matchdata::logplayerxp( var_1.pers["summary"]["match"], "matchXp" );
            var_1 maps\mp\_matchdata::logplayerxp( var_1.pers["summary"]["misc"], "miscXp" );
        }

        if ( isdefined( var_1.pers["confirmed"] ) )
            var_1 maps\mp\_matchdata::logkillsconfirmed();

        if ( isdefined( var_1.pers["denied"] ) )
            var_1 maps\mp\_matchdata::logkillsdenied();
    }
}

// --- maps/mp/gametypes/_gamelogic::checkforbestweapon ---
checkforbestweapon()
{
    var_0 = maps\mp\_matchdata::buildbaseweaponlist();

    for ( var_1 = 0; var_1 < var_0.size; var_1++ )
    {
        var_2 = var_0[var_1];
        var_3 = strtok( var_2, "_" );

        if ( var_3[0] == "iw5" )
            var_2 = var_3[0] + "_" + var_3[1];

        if ( var_3[0] == "alt" )
            var_2 = var_3[1] + "_" + var_3[2];

        var_4 = maps\mp\_utility::getweaponclass( var_2 );

        if ( !maps\mp\_utility::iskillstreakweapon( var_2 ) && var_4 != "killstreak" && var_4 != "deathstreak" && var_4 != "other" )
        {
            var_5 = self getplayerdata( "bestWeapon", "kills" );
            var_6 = getmatchdata( "players", self.clientid, "weaponStats", var_2, "kills" );

            if ( var_6 > var_5 )
            {
                self setplayerdata( "bestWeapon", "kills", var_6 );
                var_7 = getmatchdata( "players", self.clientid, "weaponStats", var_2, "shots" );
                var_8 = getmatchdata( "players", self.clientid, "weaponStats", var_2, "headShots" );
                var_9 = getmatchdata( "players", self.clientid, "weaponStats", var_2, "hits" );
                var_10 = getmatchdata( "players", self.clientid, "weaponStats", var_2, "deaths" );
                var_11 = getmatchdata( "players", self.clientid, "weaponStats", var_2, "XP" );
                self setplayerdata( "bestWeapon", "shots", var_7 );
                self setplayerdata( "bestWeapon", "headShots", var_8 );
                self setplayerdata( "bestWeapon", "hits", var_9 );
                self setplayerdata( "bestWeapon", "deaths", var_10 );
                self setplayerdata( "bestWeaponXP", var_11 );
                self setplayerdata( "bestWeaponIndex", var_1 );
            }
        }
    }
}

// --- maps/mp/_matchdata::buildbaseweaponlist ---
buildbaseweaponlist()
{
    var_0 = [];
    var_1 = 149;

    for ( var_2 = 0; var_2 <= var_1; var_2++ )
    {
        var_3 = tablelookup( "mp/statstable.csv", 0, var_2, 4 );

        if ( var_3 == "" )
            continue;

        if ( !issubstr( tablelookup( "mp/statsTable.csv", 0, var_2, 2 ), "weapon_" ) )
            continue;

        if ( tablelookup( "mp/statsTable.csv", 0, var_2, 2 ) == "weapon_other" )
            continue;

        var_0[var_0.size] = var_3;
    }

    return var_0;
}

// --- maps/mp/_matchdata::logplayerxp ---
logplayerxp( var_0, var_1 )
{
    if ( !canlogclient( self ) )
        return;

    setmatchdata( "players", self.clientid, var_1, var_0 );
}

// --- maps/mp/_matchdata::logkillsconfirmed ---
logkillsconfirmed()
{
    if ( !canlogclient( self ) )
        return;

    setmatchdata( "players", self.clientid, "killsConfirmed", self.pers["confirmed"] );
}

// --- maps/mp/_matchdata::logkillsdenied ---
logkillsdenied()
{
    if ( !canlogclient( self ) )
        return;

    setmatchdata( "players", self.clientid, "killsDenied", self.pers["denied"] );
}

// --- maps/mp/_utility::levelflagset ---
levelflagset( var_0 )
{
    level.levelflags[var_0] = 1;
    level notify( var_0 );
}

// --- maps/mp/gametypes/_playerlogic::printpredictedspawnpointcorrectness ---
printpredictedspawnpointcorrectness()
{

}

// --- maps/mp/gametypes/_gamescore::updateteamscore ---
updateteamscore( var_0 )
{
    var_1 = 0;

    if ( !maps\mp\_utility::isroundbased() || !maps\mp\_utility::isobjectivebased() )
        var_1 = _getteamscore( var_0 );
    else
        var_1 = game["roundsWon"][var_0];

    setteamscore( var_0, var_1 );
}

// --- maps/mp/gametypes/_gamescore::updateplacement ---
updateplacement()
{
    var_0 = [];

    foreach ( var_2 in level.players )
    {
        if ( isdefined( var_2.connectedpostgame ) || var_2.pers["team"] != "allies" && var_2.pers["team"] != "axis" )
            continue;

        var_0[var_0.size] = var_2;
    }

    for ( var_4 = 1; var_4 < var_0.size; var_4++ )
    {
        var_2 = var_0[var_4];
        var_5 = var_2.score;

        for ( var_6 = var_4 - 1; var_6 >= 0 && getbetterplayer( var_2, var_0[var_6] ) == var_2; var_6-- )
            var_0[var_6 + 1] = var_0[var_6];

        var_0[var_6 + 1] = var_2;
    }

    level.placement["all"] = var_0;

    if ( level.teambased )
        updateteamplacement();
}

// --- maps/mp/gametypes/_gamescore::getbetterplayer ---
getbetterplayer( var_0, var_1 )
{
    if ( var_0.score > var_1.score )
        return var_0;

    if ( var_1.score > var_0.score )
        return var_1;

    if ( var_0.deaths < var_1.deaths )
        return var_0;

    if ( var_1.deaths < var_0.deaths )
        return var_1;

    if ( common_scripts\utility::cointoss() )
        return var_0;
    else
        return var_1;
}

// --- common_scripts/utility::cointoss ---
cointoss()
{
    return randomint( 100 ) >= 50;
}

// --- maps/mp/gametypes/_gamescore::updateteamplacement ---
updateteamplacement()
{
    var_0["allies"] = [];
    var_0["axis"] = [];
    var_0["spectator"] = [];
    var_1 = level.placement["all"];
    var_2 = var_1.size;

    for ( var_3 = 0; var_3 < var_2; var_3++ )
    {
        var_4 = var_1[var_3];
        var_5 = var_4.pers["team"];
        var_0[var_5][var_0[var_5].size] = var_4;
    }

    level.placement["allies"] = var_0["allies"];
    level.placement["axis"] = var_0["axis"];
}

// --- maps/mp/_utility::wasonlyround ---
wasonlyround()
{
    if ( !level.teambased )
        return 1;

    if ( isdefined( level.onlyroundoverride ) )
        return 0;

    if ( getwatcheddvar( "winlimit" ) == 1 && hitwinlimit() )
        return 1;

    if ( getwatcheddvar( "roundlimit" ) == 1 )
        return 1;

    return 0;
}

// --- maps/mp/killstreaks/_killstreaks::clearkillstreaks ---
clearkillstreaks()
{
    for ( var_0 = self.pers["killstreaks"].size - 1; var_0 > -1; var_0-- )
    {
        if ( isdefined( self.pers["killstreaks"][var_0] ) )
            self.pers["killstreaks"][var_0] = undefined;
    }

    initplayerkillstreaks();
    resetadrenaline();
    self.killstreakindexweapon = undefined;
    updatestreakslots();
}

// --- maps/mp/killstreaks/_killstreaks::initplayerkillstreaks ---
initplayerkillstreaks()
{
    if ( !isdefined( self.streaktype ) )
        return;

    if ( self.streaktype == "specialist" )
        self setplayerdata( "killstreaksState", "isSpecialist", 1 );
    else
        self setplayerdata( "killstreaksState", "isSpecialist", 0 );

    self.pers["killstreaks"][0] = spawnstruct();
    self.pers["killstreaks"][0].available = 0;
    self.pers["killstreaks"][0].streakname = undefined;
    self.pers["killstreaks"][0].earned = 0;
    self.pers["killstreaks"][0].awardxp = undefined;
    self.pers["killstreaks"][0].owner = undefined;
    self.pers["killstreaks"][0].kid = undefined;
    self.pers["killstreaks"][0].lifeid = undefined;
    self.pers["killstreaks"][0].isgimme = 1;
    self.pers["killstreaks"][0].isspecialist = 0;
    self.pers["killstreaks"][0].nextslot = undefined;

    for ( var_0 = 1; var_0 < 4; var_0++ )
    {
        self.pers["killstreaks"][var_0] = spawnstruct();
        self.pers["killstreaks"][var_0].available = 0;
        self.pers["killstreaks"][var_0].streakname = undefined;
        self.pers["killstreaks"][var_0].earned = 1;
        self.pers["killstreaks"][var_0].awardxp = 1;
        self.pers["killstreaks"][var_0].owner = undefined;
        self.pers["killstreaks"][var_0].kid = undefined;
        self.pers["killstreaks"][var_0].lifeid = -1;
        self.pers["killstreaks"][var_0].isgimme = 0;
        self.pers["killstreaks"][var_0].isspecialist = 0;
    }

    self.pers["killstreaks"][4] = spawnstruct();
    self.pers["killstreaks"][4].available = 0;
    self.pers["killstreaks"][4].streakname = "all_perks_bonus";
    self.pers["killstreaks"][4].earned = 1;
    self.pers["killstreaks"][4].awardxp = 0;
    self.pers["killstreaks"][4].owner = undefined;
    self.pers["killstreaks"][4].kid = undefined;
    self.pers["killstreaks"][4].lifeid = -1;
    self.pers["killstreaks"][4].isgimme = 0;
    self.pers["killstreaks"][4].isspecialist = 1;

    for ( var_0 = 0; var_0 < 4; var_0++ )
        self setplayerdata( "killstreaksState", "icons", var_0, 0 );

    self setplayerdata( "killstreaksState", "hasStreak", 0, 0 );
    var_1 = 1;

    foreach ( var_3 in self.killstreaks )
    {
        self.pers["killstreaks"][var_1].streakname = var_3;
        self.pers["killstreaks"][var_1].isspecialist = self.streaktype == "specialist";
        var_4 = self.pers["killstreaks"][var_1].streakname;

        if ( self.streaktype == "specialist" )
        {
            var_5 = strtok( self.pers["killstreaks"][var_1].streakname, "_" );

            if ( var_5[var_5.size - 1] == "ks" )
            {
                var_6 = undefined;

                foreach ( var_8 in var_5 )
                {
                    if ( var_8 != "ks" )
                    {
                        if ( !isdefined( var_6 ) )
                        {
                            var_6 = var_8;
                            continue;
                        }

                        var_6 += ( "_" + var_8 );
                    }
                }

                if ( maps\mp\_utility::isstrstart( self.pers["killstreaks"][var_1].streakname, "_" ) )
                    var_6 = "_" + var_6;

                if ( isdefined( var_6 ) && maps\mp\gametypes\_class::getperkupgrade( var_6 ) != "specialty_null" )
                    var_4 = self.pers["killstreaks"][var_1].streakname + "_pro";
            }
        }

        self setplayerdata( "killstreaksState", "icons", var_1, getkillstreakindex( var_4 ) );
        self setplayerdata( "killstreaksState", "hasStreak", var_1, 0 );
        var_1++;
    }

    self setplayerdata( "killstreaksState", "nextIndex", 1 );
    self setplayerdata( "killstreaksState", "selectedIndex", -1 );
    self setplayerdata( "killstreaksState", "numAvailable", 0 );
    self setplayerdata( "killstreaksState", "hasStreak", 4, 0 );
}

// --- maps/mp/killstreaks/_killstreaks::getkillstreakindex ---
getkillstreakindex( var_0 )
{
    return tablelookuprownum( "mp/killstreakTable.csv", 1, var_0 ) - 1;
}

// --- maps/mp/_utility::isstrstart ---
isstrstart( var_0, var_1 )
{
    return getsubstr( var_0, 0, var_1.size ) == var_1;
}

// --- maps/mp/gametypes/_class::getperkupgrade ---
getperkupgrade( var_0 )
{
    var_1 = tablelookup( "mp/perktable.csv", 1, var_0, 8 );

    if ( var_1 == "" || var_1 == "specialty_null" )
        return "specialty_null";

    if ( !self isitemunlocked( var_1 ) )
        return "specialty_null";

    return var_1;
}

// --- maps/mp/killstreaks/_killstreaks::resetadrenaline ---
resetadrenaline()
{
    self.earnedstreaklevel = 0;
    setadrenaline( 0 );
    resetstreakcount();

    if ( isdefined( self.pers["lastEarnedStreak"] ) )
        self.pers["lastEarnedStreak"] = undefined;
}

// --- maps/mp/killstreaks/_killstreaks::setadrenaline ---
setadrenaline( var_0 )
{
    if ( var_0 < 0 )
        var_0 = 0;

    if ( isdefined( self.adrenaline ) )
        self.previousadrenaline = self.adrenaline;
    else
        self.previousadrenaline = 0;

    self.adrenaline = var_0;
    self setclientdvar( "ui_adrenaline", self.adrenaline );
    updatestreakcount();
}

// --- maps/mp/killstreaks/_killstreaks::updatestreakcount ---
updatestreakcount()
{
    if ( !isdefined( self.pers["killstreaks"] ) )
        return;

    if ( self.adrenaline == self.previousadrenaline )
        return;

    var_0 = self.adrenaline;
    self setplayerdata( "killstreaksState", "count", self.adrenaline );

    if ( self.adrenaline >= self getplayerdata( "killstreaksState", "countToNext" ) )
        setstreakcounttonext();
}

// --- maps/mp/killstreaks/_killstreaks::setstreakcounttonext ---
setstreakcounttonext()
{
    if ( !isdefined( self.streaktype ) )
    {
        self setplayerdata( "killstreaksState", "countToNext", 0 );
        return;
    }

    if ( getmaxstreakcost() == 0 )
    {
        self setplayerdata( "killstreaksState", "countToNext", 0 );
        return;
    }

    if ( self.streaktype == "specialist" )
    {
        if ( self.adrenaline >= getmaxstreakcost() )
            return;
    }

    var_0 = getnextstreakname();

    if ( !isdefined( var_0 ) )
        return;

    var_1 = getstreakcost( var_0 );
    self setplayerdata( "killstreaksState", "countToNext", var_1 );
}

// --- maps/mp/killstreaks/_killstreaks::getmaxstreakcost ---
getmaxstreakcost()
{
    var_0 = 0;

    foreach ( var_2 in self.killstreaks )
    {
        var_3 = getstreakcost( var_2 );

        if ( var_3 > var_0 )
            var_0 = var_3;
    }

    return var_0;
}

// --- maps/mp/killstreaks/_killstreaks::getstreakcost ---
getstreakcost( var_0 )
{
    var_1 = int( tablelookup( "mp/killstreakTable.csv", 1, var_0, 4 ) );

    if ( isdefined( self ) && isplayer( self ) )
    {
        if ( isspecialistkillstreak( var_0 ) )
        {
            if ( isdefined( self.pers["gamemodeLoadout"] ) )
            {
                if ( isdefined( self.pers["gamemodeLoadout"]["loadoutKillstreak1"] ) && self.pers["gamemodeLoadout"]["loadoutKillstreak1"] == var_0 )
                    var_1 = 2;
                else if ( isdefined( self.pers["gamemodeLoadout"]["loadoutKillstreak2"] ) && self.pers["gamemodeLoadout"]["loadoutKillstreak2"] == var_0 )
                    var_1 = 4;
                else if ( isdefined( self.pers["gamemodeLoadout"]["loadoutKillstreak3"] ) && self.pers["gamemodeLoadout"]["loadoutKillstreak3"] == var_0 )
                    var_1 = 6;
                else
                {

                }
            }
            else if ( issubstr( self.curclass, "custom" ) )
            {
                var_2 = getcustomclassloc();

                for ( var_3 = 0; var_3 < 3; var_3++ )
                {
                    var_4 = self getplayerdata( var_2, self.class_num, "specialistStreaks", var_3 );

                    if ( var_4 == var_0 )
                        break;
                }

                var_1 = self getplayerdata( var_2, self.class_num, "specialistStreakKills", var_3 );
            }
            else if ( issubstr( self.curclass, "axis" ) || issubstr( self.curclass, "allies" ) )
            {
                var_3 = 0;
                var_5 = "none";

                if ( issubstr( self.curclass, "axis" ) )
                    var_5 = "axis";
                else if ( issubstr( self.curclass, "allies" ) )
                    var_5 = "allies";

                for ( var_6 = maps\mp\gametypes\_class::getclassindex( self.curclass ); var_3 < 3; var_3++ )
                {
                    var_4 = getmatchrulesdata( "defaultClasses", var_5, var_6, "class", "specialistStreaks", var_3 );

                    if ( var_4 == var_0 )
                        break;
                }

                var_1 = getmatchrulesdata( "defaultClasses", var_5, var_6, "class", "specialistStreakKills", var_3 );
            }
        }

        if ( maps\mp\_utility::_hasperk( "specialty_hardline" ) && var_1 > 0 )
            var_1--;
    }

    return var_1;
}

// --- maps/mp/killstreaks/_killstreaks::isspecialistkillstreak ---
isspecialistkillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "specialty_longersprint_ks":
        case "specialty_fastreload_ks":
        case "specialty_scavenger_ks":
        case "specialty_blindeye_ks":
        case "specialty_paint_ks":
        case "specialty_hardline_ks":
        case "specialty_coldblooded_ks":
        case "specialty_quickdraw_ks":
        case "specialty_assists_ks":
        case "_specialty_blastshield_ks":
        case "specialty_detectexplosive_ks":
        case "specialty_autospot_ks":
        case "specialty_bulletaccuracy_ks":
        case "specialty_quieter_ks":
        case "specialty_stalker_ks":
        case "all_perks_bonus":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/killstreaks/_killstreaks::getcustomclassloc ---
getcustomclassloc()
{
    if ( getdvarint( "xblive_privatematch" ) )
        return "privateMatchCustomClasses";
    else
        return "customClasses";
}

// --- maps/mp/gametypes/_class::getclassindex ---
getclassindex( var_0 )
{
    return level.classmap[var_0];
}

// --- maps/mp/killstreaks/_killstreaks::getnextstreakname ---
getnextstreakname()
{
    if ( self.adrenaline == getmaxstreakcost() && self.streaktype != "specialist" )
        var_0 = 0;
    else
        var_0 = self.adrenaline;

    foreach ( var_2 in self.killstreaks )
    {
        var_3 = getstreakcost( var_2 );

        if ( var_3 > var_0 )
            return var_2;
    }

    return undefined;
}

// --- maps/mp/killstreaks/_killstreaks::resetstreakcount ---
resetstreakcount()
{
    self setplayerdata( "killstreaksState", "count", 0 );
    setstreakcounttonext();
}

// --- maps/mp/killstreaks/_killstreaks::updatestreakslots ---
updatestreakslots()
{
    if ( !isdefined( self.streaktype ) )
        return;

    if ( !maps\mp\_utility::isreallyalive( self ) )
        return;

    var_0 = 0;

    for ( var_1 = 0; var_1 < 4; var_1++ )
    {
        if ( isdefined( self.pers["killstreaks"][var_1] ) && isdefined( self.pers["killstreaks"][var_1].streakname ) )
        {
            self setplayerdata( "killstreaksState", "hasStreak", var_1, self.pers["killstreaks"][var_1].available );

            if ( self.pers["killstreaks"][var_1].available == 1 )
                var_0++;
        }
    }

    if ( self.streaktype != "specialist" )
        self setplayerdata( "killstreaksState", "numAvailable", var_0 );

    var_2 = self.earnedstreaklevel;
    var_3 = getmaxstreakcost();

    if ( self.earnedstreaklevel == var_3 && self.streaktype != "specialist" )
        var_2 = 0;

    var_4 = 1;

    foreach ( var_6 in self.killstreaks )
    {
        var_7 = getstreakcost( var_6 );

        if ( var_7 > var_2 )
        {
            var_8 = var_6;
            break;
        }

        if ( self.streaktype == "specialist" )
        {
            if ( self.earnedstreaklevel == var_3 )
                break;
        }

        var_4++;
    }

    self setplayerdata( "killstreaksState", "nextIndex", var_4 );

    if ( isdefined( self.killstreakindexweapon ) && self.streaktype != "specialist" )
        self setplayerdata( "killstreaksState", "selectedIndex", self.killstreakindexweapon );
    else if ( self.streaktype == "specialist" && self.pers["killstreaks"][0].available )
        self setplayerdata( "killstreaksState", "selectedIndex", 0 );
    else
        self setplayerdata( "killstreaksState", "selectedIndex", -1 );
}

// --- maps/mp/_utility::levelflagclear ---
levelflagclear( var_0 )
{
    level.levelflags[var_0] = 0;
    level notify( var_0 );
}

// --- maps/mp/gametypes/_missions::roundend ---
roundend( var_0 )
{
    var_1 = spawnstruct();

    if ( level.teambased )
    {
        var_2 = "allies";

        for ( var_3 = 0; var_3 < level.placement[var_2].size; var_3++ )
        {
            var_1.player = level.placement[var_2][var_3];
            var_1.winner = var_2 == var_0;
            var_1.place = var_3;
            domissioncallback( "roundEnd", var_1 );
        }

        var_2 = "axis";

        for ( var_3 = 0; var_3 < level.placement[var_2].size; var_3++ )
        {
            var_1.player = level.placement[var_2][var_3];
            var_1.winner = var_2 == var_0;
            var_1.place = var_3;
            domissioncallback( "roundEnd", var_1 );
        }
    }
    else
    {
        for ( var_3 = 0; var_3 < level.placement["all"].size; var_3++ )
        {
            var_1.player = level.placement["all"][var_3];
            var_1.winner = isdefined( var_0 ) && isplayer( var_0 ) && var_1.player == var_0;
            var_1.place = var_3;
            domissioncallback( "roundEnd", var_1 );
        }
    }
}

// --- maps/mp/gametypes/_missions::domissioncallback ---
domissioncallback( var_0, var_1 )
{
    if ( !mayprocesschallenges() )
        return;

    if ( getdvarint( "disable_challenges" ) > 0 )
        return;

    if ( !isdefined( level.missioncallbacks[var_0] ) )
        return;

    if ( isdefined( var_1 ) )
    {
        for ( var_2 = 0; var_2 < level.missioncallbacks[var_0].size; var_2++ )
            thread [[ level.missioncallbacks[var_0][var_2] ]]( var_1 );
    }
    else
    {
        for ( var_2 = 0; var_2 < level.missioncallbacks[var_0].size; var_2++ )
            thread [[ level.missioncallbacks[var_0][var_2] ]]();
    }
}

// --- common_scripts/utility::waitframe ---
waitframe()
{
    wait 0.05;
}

// --- common_scripts/utility::waittill_any_return ---
waittill_any_return( var_0, var_1, var_2, var_3, var_4 )
{
    if ( ( !isdefined( var_0 ) || var_0 != "death" ) && ( !isdefined( var_1 ) || var_1 != "death" ) && ( !isdefined( var_2 ) || var_2 != "death" ) && ( !isdefined( var_3 ) || var_3 != "death" ) && ( !isdefined( var_4 ) || var_4 != "death" ) )
        self endon( "death" );

    var_5 = spawnstruct();

    if ( isdefined( var_0 ) )
        thread waittill_string( var_0, var_5 );

    if ( isdefined( var_1 ) )
        thread waittill_string( var_1, var_5 );

    if ( isdefined( var_2 ) )
        thread waittill_string( var_2, var_5 );

    if ( isdefined( var_3 ) )
        thread waittill_string( var_3, var_5 );

    if ( isdefined( var_4 ) )
        thread waittill_string( var_4, var_5 );

    var_5 waittill( "returned", var_6 );
    var_5 notify( "die" );
    return var_6;
}

// --- common_scripts/utility::waittill_string ---
waittill_string( var_0, var_1 )
{
    if ( var_0 != "death" )
        self endon( "death" );

    var_1 endon( "die" );
    self waittill( var_0 );
    var_1 notify( "returned", var_0 );
}

// --- maps/mp/gametypes/_class::table_getkillstreak ---
table_getkillstreak( var_0, var_1, var_2 )
{
    return tablelookup( var_0, 0, "loadoutStreak" + var_2, var_1 + 1 );
}

// --- maps/mp/_utility::giveperk ---
giveperk( var_0, var_1 )
{
    if ( issubstr( var_0, "_mp" ) )
    {
        switch ( var_0 )
        {
            case "frag_grenade_mp":
                self setoffhandprimaryclass( "frag" );
                break;
            case "throwingknife_mp":
                self setoffhandprimaryclass( "throwingknife" );
                break;
            case "trophy_mp":
                self setoffhandsecondaryclass( "flash" );
                break;
        }

        _giveweapon( var_0, 0 );
        self givestartammo( var_0 );
        _setperk( var_0, var_1 );
        return;
    }

    if ( issubstr( var_0, "specialty_weapon_" ) )
    {
        _setperk( var_0, var_1 );
        return;
    }

    _setperk( var_0, var_1 );
    _setextraperks( var_0 );
}

// --- maps/mp/_utility::_giveweapon ---
_giveweapon( var_0, var_1, var_2 )
{
    if ( !isdefined( var_1 ) )
        var_1 = -1;

    if ( issubstr( var_0, "_akimbo" ) || isdefined( var_2 ) && var_2 == 1 )
        self giveweapon( var_0, var_1, 1 );
    else
        self giveweapon( var_0, var_1, 0 );
}

// --- maps/mp/_utility::_setperk ---
_setperk( var_0, var_1 )
{
    self.perks[var_0] = 1;

    if ( isdefined( level.perksetfuncs[var_0] ) )
        self thread [[ level.perksetfuncs[var_0] ]]();

    self setperk( var_0, !isdefined( level.scriptperks[var_0] ), var_1 );
}

// --- maps/mp/_utility::_setextraperks ---
_setextraperks( var_0 )
{
    if ( var_0 == "specialty_coldblooded" )
        giveperk( "specialty_heartbreaker", 0 );

    if ( var_0 == "specialty_fasterlockon" )
        giveperk( "specialty_armorpiercing", 0 );

    if ( var_0 == "specialty_spygame" )
        giveperk( "specialty_empimmune", 0 );

    if ( var_0 == "specialty_rollover" )
        giveperk( "specialty_assists", 0 );
}

// --- maps/mp/killstreaks/_killstreaks::deadlykillstreak ---
deadlykillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "helicopter":
        case "ac130":
        case "precision_airstrike":
        case "predator_missile":
        case "helicopter_flares":
        case "littlebird_flock":
        case "stealth_airstrike":
        case "osprey_gunner":
        case "remote_mortar":
        case "remote_tank":
        case "littlebird_support":
        case "helicopter_minigun":
        case "harrier_airstrike":
            return 1;
    }

    return 0;
}

// --- maps/mp/gametypes/_gamelogic::playtickingsound ---
playtickingsound()
{
    self endon( "death" );
    self endon( "stop_ticking" );
    level endon( "game_ended" );
    var_0 = level.bombtimer;

    for (;;)
    {
        self playsound( "ui_mp_suitcasebomb_timer" );

        if ( var_0 > 10 )
        {
            var_0 -= 1;
            wait 1;
        }
        else if ( var_0 > 4 )
        {
            var_0 -= 0.5;
            wait 0.5;
        }
        else if ( var_0 > 1 )
        {
            var_0 -= 0.4;
            wait 0.4;
        }
        else
        {
            var_0 -= 0.3;
            wait 0.3;
        }

        maps\mp\gametypes\_hostmigration::waittillhostmigrationdone();
    }
}

// --- maps/mp/killstreaks/_killstreaks::isassaultkillstreak ---
isassaultkillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "helicopter":
        case "ac130":
        case "uav":
        case "precision_airstrike":
        case "predator_missile":
        case "airdrop_assault":
        case "airdrop_sentry_minigun":
        case "airdrop_juggernaut":
        case "helicopter_flares":
        case "littlebird_flock":
        case "osprey_gunner":
        case "ims":
        case "remote_mortar":
        case "airdrop_remote_tank":
        case "littlebird_support":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/_utility::getbaseweaponname ---
getbaseweaponname( var_0 )
{
    var_1 = strtok( var_0, "_" );

    if ( var_1[0] == "iw5" )
        var_1[0] = var_1[0] + "_" + var_1[1];
    else if ( var_1[0] == "alt" )
        var_1[0] = var_1[1] + "_" + var_1[2];

    return var_1[0];
}

// --- maps/mp/gametypes/_weapons::maydropweapon ---
maydropweapon( var_0 )
{
    if ( var_0 == "none" )
        return 0;

    if ( issubstr( var_0, "ac130" ) )
        return 0;

    if ( issubstr( var_0, "uav" ) )
        return 0;

    if ( issubstr( var_0, "killstreak" ) )
        return 0;

    var_1 = weaponinventorytype( var_0 );

    if ( var_1 != "primary" )
        return 0;

    return 1;
}

// --- maps/mp/_utility::incpersstat ---
incpersstat( var_0, var_1 )
{
    self.pers[var_0] += var_1;
    maps\mp\gametypes\_persistence::statadd( var_0, var_1 );
}

// --- maps/mp/gametypes/_class::cac_getweaponreticle ---
cac_getweaponreticle( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "weaponSetups", var_1, "reticle" );
}

// --- maps/mp/gametypes/_class::table_getweapon ---
table_getweapon( var_0, var_1, var_2 )
{
    if ( var_2 == 0 )
        return tablelookup( var_0, 0, "loadoutPrimary", var_1 + 1 );
    else
        return tablelookup( var_0, 0, "loadoutSecondary", var_1 + 1 );
}

// --- maps/mp/gametypes/_class::cac_getweaponbuff ---
cac_getweaponbuff( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "weaponSetups", var_1, "buff" );
}

// --- maps/mp/gametypes/_gameobjects::ishome ---
ishome()
{
    if ( isdefined( self.carrier ) )
        return 0;

    if ( self.curorigin != self.trigger.baseorigin )
        return 0;

    return 1;
}

// --- maps/mp/gametypes/_class::table_getweaponcamo ---
table_getweaponcamo( var_0, var_1, var_2 )
{
    if ( var_2 == 0 )
        return tablelookup( var_0, 0, "loadoutPrimaryCamo", var_1 + 1 );
    else
        return tablelookup( var_0, 0, "loadoutSecondaryCamo", var_1 + 1 );
}

// --- maps/mp/_utility::isvalidclass ---
isvalidclass( var_0 )
{
    return isdefined( var_0 ) && var_0 != "";
}

// --- maps/mp/gametypes/_class::setclass ---
setclass( var_0 )
{
    self.curclass = var_0;
}

// --- common_scripts/utility::array_combine ---
array_combine( var_0, var_1 )
{
    var_2 = [];

    foreach ( var_4 in var_0 )
        var_2[var_2.size] = var_4;

    foreach ( var_4 in var_1 )
        var_2[var_2.size] = var_4;

    return var_2;
}

// --- common_scripts/utility::exploder ---
exploder( var_0 )
{
    [[ level.exploderfunction ]]( var_0 );
}

// --- maps/mp/_utility::setthirdpersondof ---
setthirdpersondof( var_0 )
{
    if ( var_0 )
        self setdepthoffield( 0, 110, 512, 4096, 6, 1.8 );
    else
        self setdepthoffield( 0, 0, 512, 512, 4, 0 );
}

// --- maps/mp/killstreaks/_remotemissile::staticeffect ---
staticeffect( var_0 )
{
    self endon( "disconnect" );
    var_1 = newclienthudelem( self );
    var_1.horzalign = "fullscreen";
    var_1.vertalign = "fullscreen";
    var_1 setshader( "white", 640, 480 );
    var_1.archive = 1;
    var_1.sort = 10;
    var_2 = newclienthudelem( self );
    var_2.horzalign = "fullscreen";
    var_2.vertalign = "fullscreen";
    var_2 setshader( "ac130_overlay_grain", 640, 480 );
    var_2.archive = 1;
    var_2.sort = 20;
    wait(var_0);
    var_2 destroy();
    var_1 destroy();
}

// --- maps/mp/_utility::setusingremote ---
setusingremote( var_0 )
{
    if ( isdefined( self.carryicon ) )
        self.carryicon.alpha = 0;

    self.usingremote = var_0;
    common_scripts\utility::_disableoffhandweapons();
    self notify( "using_remote" );
}

// --- common_scripts/utility::_disableoffhandweapons ---
_disableoffhandweapons()
{
    self.disabledoffhandweapons++;
    self disableoffhandweapons();
}

// --- maps/mp/gametypes/dom::getteamflagcount ---
getteamflagcount( var_0 )
{
    var_1 = 0;

    for ( var_2 = 0; var_2 < level.flags.size; var_2++ )
    {
        if ( level.domflags[var_2] maps\mp\gametypes\_gameobjects::getownerteam() == var_0 )
            var_1++;
    }

    return var_1;
}

// --- maps/mp/gametypes/_gameobjects::getownerteam ---
getownerteam()
{
    return self.ownerteam;
}

// --- maps/mp/killstreaks/_killstreaks::iscarrykillstreak ---
iscarrykillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "sentry":
        case "minigun_turret":
        case "deployable_vest":
        case "ims":
        case "sentry_gl":
        case "gl_turret":
        case "deployable_exp_ammo":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_spawnlogic::getspawnpoint_random ---
getspawnpoint_random( var_0 )
{
    if ( !isdefined( var_0 ) )
        return undefined;

    for ( var_1 = 0; var_1 < var_0.size; var_1++ )
    {
        var_2 = randomint( var_0.size );
        var_3 = var_0[var_1];
        var_0[var_1] = var_0[var_2];
        var_0[var_2] = var_3;
    }

    if ( isdefined( self.predictedspawnpoint ) )
    {
        for ( var_1 = 1; var_1 < var_0.size; var_1++ )
        {
            if ( var_0[var_1] == self.predictedspawnpoint )
            {
                var_4 = var_0[0];
                var_0[0] = var_0[var_1];
                var_0[var_1] = var_4;
                break;
            }
        }
    }

    return getspawnpoint_final( var_0, 0 );
}

// --- maps/mp/gametypes/_spawnlogic::getspawnpoint_final ---
getspawnpoint_final( var_0, var_1 )
{
    var_2 = undefined;

    if ( !isdefined( var_0 ) || var_0.size == 0 )
        return undefined;

    if ( !isdefined( var_1 ) )
        var_1 = 1;

    if ( var_1 )
        var_2 = getbestweightedspawnpoint( var_0 );
    else
    {
        var_3 = getentarray( "care_package", "targetname" );

        for ( var_4 = 0; var_4 < var_0.size; var_4++ )
        {
            if ( isdefined( self.lastspawnpoint ) && self.lastspawnpoint == var_0[var_4] )
                continue;

            if ( positionwouldtelefrag( var_0[var_4].origin ) )
                continue;

            if ( var_3.size && !canspawn( var_0[var_4].origin ) )
                continue;

            var_2 = var_0[var_4];
            break;
        }

        if ( !isdefined( var_2 ) )
        {
            if ( isdefined( self.lastspawnpoint ) && !positionwouldtelefrag( self.lastspawnpoint.origin ) )
            {
                for ( var_4 = 0; var_4 < var_0.size; var_4++ )
                {
                    if ( var_0[var_4] == self.lastspawnpoint )
                    {
                        var_2 = var_0[var_4];
                        break;
                    }
                }
            }
        }
    }

    if ( !isdefined( var_2 ) )
    {
        if ( var_1 )
            var_2 = var_0[randomint( var_0.size )];
        else
            var_2 = var_0[0];
    }

    return var_2;
}

// --- maps/mp/gametypes/_spawnlogic::getbestweightedspawnpoint ---
getbestweightedspawnpoint( var_0 )
{
    var_1 = maps\mp\_utility::getotherteam( self.team );
    var_2 = 0;

    for (;;)
    {
        var_3 = [];
        var_3[0] = var_0[0];
        var_4 = var_0[0].weight;

        for ( var_5 = 1; var_5 < var_0.size; var_5++ )
        {
            var_6 = var_0[var_5];

            if ( var_6.weight > var_4 )
            {
                var_3 = [];
                var_3[0] = var_6;
                var_4 = var_6.weight;
                continue;
            }

            if ( var_6.weight == var_4 )
                var_3[var_3.size] = var_6;
        }

        var_7 = var_3[randomint( var_3.size )];

        if ( var_2 >= 3 )
            return var_7;

        var_8 = 0;

        if ( level.teambased )
            var_8 = var_7.sights[var_1];
        else
            var_8 = var_7.sights;

        if ( var_8 > 0 )
            return var_7;

        if ( isdefined( var_7.lastsighttracetime ) && var_7.lastsighttracetime == gettime() )
            return var_7;

        var_9 = lastminutesighttraces( var_7 );

        if ( var_9 == 0 )
            return var_7;

        var_9 = adjustsightvalue( var_9 );

        if ( level.teambased )
            var_7.sights[var_1] += var_9;
        else
            var_7.sights += var_9;

        var_10 = getlospenalty() * var_9;
        var_7.weight -= var_10;
        var_7.lastsighttracetime = gettime();
        var_2++;
    }
}

// --- maps/mp/gametypes/_spawnlogic::lastminutesighttraces ---
lastminutesighttraces( var_0 )
{
    var_1 = undefined;
    var_2 = 100000000.0;
    var_3 = undefined;
    var_4 = 100000000.0;

    foreach ( var_6 in level.players )
    {
        if ( var_6.team == self.team && level.teambased )
            continue;

        if ( var_6.sessionstate != "playing" )
            continue;

        if ( var_6 == self )
            continue;

        var_7 = distancesquared( var_0.origin, var_6.origin );

        if ( var_7 < var_2 )
        {
            var_3 = var_1;
            var_4 = var_2;
            var_1 = var_6;
            var_2 = var_7;
            continue;
        }

        if ( var_7 < var_4 )
        {
            var_3 = var_6;
            var_4 = var_7;
        }
    }

    if ( isdefined( var_1 ) )
    {
        var_9 = spawnsighttrace( var_0, var_0.sighttracepoint, var_1.origin + ( 0.0, 0.0, 50.0 ) );

        if ( var_9 > 0 )
        {
            var_9 = adjustsightvalue( var_9 );
            return var_9;
        }
    }

    if ( isdefined( var_3 ) )
    {
        var_9 = spawnsighttrace( var_0, var_0.sighttracepoint, var_3.origin + ( 0.0, 0.0, 50.0 ) );

        if ( var_9 > 0 )
        {
            var_9 = adjustsightvalue( var_9 );
            return var_9;
        }
    }

    return 0;
}

// --- maps/mp/gametypes/_spawnlogic::adjustsightvalue ---
adjustsightvalue( var_0 )
{
    if ( var_0 <= 0 )
        return 0;

    if ( var_0 >= 1 )
        return 1;

    return var_0 * 0.5 + 0.25;
}

// --- maps/mp/gametypes/_spawnlogic::getlospenalty ---
getlospenalty()
{
    if ( getdvar( "scr_spawnpointlospenalty" ) != "" && getdvar( "scr_spawnpointlospenalty" ) != "0" )
        return getdvarfloat( "scr_spawnpointlospenalty" );

    return 100000;
}

// --- maps/mp/gametypes/_class::table_getperk ---
table_getperk( var_0, var_1, var_2 )
{
    return tablelookup( var_0, 0, "loadoutPerk" + var_2, var_1 + 1 );
}

// --- maps/mp/_utility::playsoundinspace ---
playsoundinspace( var_0, var_1 )
{
    playsoundatpos( var_1, var_0 );
}

// --- maps/mp/gametypes/_gameobjects::setusetime ---
setusetime( var_0 )
{
    self.usetime = int( var_0 * 1000 );
}

// --- common_scripts/utility::waittill_either ---
waittill_either( var_0, var_1 )
{
    self endon( var_0 );
    self waittill( var_1 );
}

// --- maps/mp/gametypes/_class::isvalidreticle ---
isvalidreticle( var_0 )
{
    switch ( var_0 )
    {
        case "none":
        case "ret1":
        case "ret2":
        case "ret3":
        case "ret4":
        case "ret5":
        case "ret6":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/killstreaks/_killstreaks::isridekillstreak ---
isridekillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "ac130":
        case "predator_missile":
        case "osprey_gunner":
        case "remote_mortar":
        case "remote_uav":
        case "remote_tank":
        case "helicopter_minigun":
        case "helicopter_mk19":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/_matchdata::loggameevent ---
loggameevent( var_0, var_1 )
{
    if ( !canlogclient( self ) || !canlogevent() )
        return;

    var_2 = getmatchdata( "eventCount" );
    setmatchdata( "eventCount", var_2 + 1 );
    setmatchdata( "events", var_2, "eventType", var_0 );
    setmatchdata( "events", var_2, "player", self.clientid );
    setmatchdata( "events", var_2, "eventTime", gettime() );
    setmatchdata( "events", var_2, "eventPos", 0, int( var_1[0] ) );
    setmatchdata( "events", var_2, "eventPos", 1, int( var_1[1] ) );
    setmatchdata( "events", var_2, "eventPos", 2, int( var_1[2] ) );
}

// --- maps/mp/_matchdata::canlogevent ---
canlogevent()
{
    return getmatchdata( "eventCount" ) < level.maxevents;
}

// --- maps/mp/gametypes/_class::isvalidperk1 ---
isvalidperk1( var_0 )
{
    switch ( var_0 )
    {
        case "specialty_scavenger":
        case "specialty_blindeye":
        case "specialty_longersprint":
        case "specialty_fastreload":
        case "specialty_paint":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_class::table_getoffhand ---
table_getoffhand( var_0, var_1 )
{
    return tablelookup( var_0, 0, "loadoutOffhand", var_1 + 1 );
}

// --- maps/mp/gametypes/_gamelogic::stoptickingsound ---
stoptickingsound()
{
    self notify( "stop_ticking" );
}

// --- maps/mp/gametypes/_class::recipe_getkillstreak ---
recipe_getkillstreak( var_0, var_1, var_2, var_3 )
{
    var_4 = undefined;

    switch ( var_2 )
    {
        case "streaktype_support":
            var_4 = "defenseStreaks";
            break;
        case "streaktype_specialist":
            var_4 = "specialistStreaks";
            break;
        default:
            var_4 = "assaultStreaks";
            break;
    }

    return getmatchrulesdata( "defaultClasses", var_0, var_1, "class", var_4, var_3 );
}

// --- maps/mp/gametypes/_weapons::isprimaryweapon ---
isprimaryweapon( var_0 )
{
    if ( var_0 == "none" )
        return 0;

    if ( weaponinventorytype( var_0 ) != "primary" )
        return 0;

    switch ( weaponclass( var_0 ) )
    {
        case "rifle":
        case "smg":
        case "mg":
        case "spread":
        case "pistol":
        case "rocketlauncher":
        case "sniper":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_class::isvalidperk3 ---
isvalidperk3( var_0, var_1 )
{
    if ( !isdefined( var_1 ) || var_1 != "specialty_anytwo" )
    {
        switch ( var_0 )
        {
            case "specialty_bulletaccuracy":
            case "specialty_detectexplosive":
            case "specialty_autospot":
            case "specialty_quieter":
            case "specialty_stalker":
                return 1;
            default:
                return 0;
        }
    }

    return 1;
}

// --- maps/mp/gametypes/_class::isvalidattachment ---
isvalidattachment( var_0, var_1 )
{
    if ( !isdefined( var_1 ) )
        var_1 = 1;

    switch ( var_0 )
    {
        case "none":
        case "thermal":
        case "shotgun":
        case "gl":
        case "m320":
        case "akimbo":
        case "vzscope":
        case "tactical":
        case "reflex":
        case "reflexsmg":
        case "eotech":
        case "eotechsmg":
        case "acog":
        case "acogsmg":
        case "thermalsmg":
        case "reflexlmg":
        case "eotechlmg":
        case "silencer02":
        case "silencer03":
        case "silencer":
        case "gp25":
        case "zoomscope":
        case "grip":
        case "heartbeat":
        case "fmj":
        case "rof":
        case "xmags":
        case "hamrhybrid":
        case "hybrid":
            return 1;
        default:
            if ( var_1 )
            {

            }

            return 0;
    }
}

// --- maps/mp/_utility::maxvehiclesallowed ---
maxvehiclesallowed()
{
    return 8;
}

// --- maps/mp/gametypes/_gameobjects::setusehinttext ---
setusehinttext( var_0 )
{
    self.trigger sethintstring( var_0 );
}

// --- maps/mp/killstreaks/_killstreaks::getkillstreakweapon ---
getkillstreakweapon( var_0 )
{
    return tablelookup( "mp/killstreakTable.csv", 1, var_0, 12 );
}

// --- common_scripts/utility::array_removeundefined ---
array_removeundefined( var_0 )
{
    var_1 = [];

    foreach ( var_4, var_3 in var_0 )
    {
        if ( !isdefined( var_3 ) )
            continue;

        var_1[var_1.size] = var_3;
    }

    return var_1;
}

// --- maps/mp/gametypes/_class::buildweaponname ---
buildweaponname( var_0, var_1, var_2, var_3, var_4 )
{
    if ( !isdefined( level.lettertonumber ) )
        level.lettertonumber = makeletterstonumbers();

    if ( getdvarint( "scr_game_perks" ) == 0 )
        var_2 = "none";

    if ( isdefined( var_4 ) && var_4 != 0 && maps\mp\_utility::getattachmenttype( var_1 ) != "rail" && maps\mp\_utility::getattachmenttype( var_2 ) != "rail" )
        var_4 = undefined;

    if ( maps\mp\_utility::getattachmenttype( var_1 ) == "rail" )
        var_1 = maps\mp\_utility::attachmentmap( var_1, var_0 );
    else if ( maps\mp\_utility::getattachmenttype( var_2 ) == "rail" )
        var_2 = maps\mp\_utility::attachmentmap( var_2, var_0 );

    var_5 = "";

    if ( issubstr( var_0, "iw5_" ) )
    {
        var_6 = var_0 + "_mp";
        var_7 = var_0.size;
        var_5 = getsubstr( var_0, 4, var_7 );
    }
    else
        var_6 = var_0;

    var_8 = [];

    if ( var_1 != "none" && var_2 != "none" )
    {
        if ( level.lettertonumber[var_1[0]] < level.lettertonumber[var_2[0]] )
        {
            var_8[0] = var_1;
            var_8[1] = var_2;
        }
        else if ( level.lettertonumber[var_1[0]] == level.lettertonumber[var_2[0]] )
        {
            if ( level.lettertonumber[var_1[1]] < level.lettertonumber[var_2[1]] )
            {
                var_8[0] = var_1;
                var_8[1] = var_2;
            }
            else
            {
                var_8[0] = var_2;
                var_8[1] = var_1;
            }
        }
        else
        {
            var_8[0] = var_2;
            var_8[1] = var_1;
        }

        if ( maps\mp\_utility::getweaponclass( var_0 ) == "weapon_sniper" && maps\mp\_utility::getattachmenttype( var_1 ) != "rail" && maps\mp\_utility::getattachmenttype( var_2 ) != "rail" )
        {
            if ( var_1 != "zoomscope" && var_2 != "zoomscope" )
                var_8[2] = var_5 + "scope";
        }
    }
    else if ( var_1 != "none" )
    {
        var_8[0] = var_1;

        if ( maps\mp\_utility::getweaponclass( var_0 ) == "weapon_sniper" && maps\mp\_utility::getattachmenttype( var_1 ) != "rail" && var_1 != "zoomscope" )
            var_8[1] = var_5 + "scope";
    }
    else if ( var_2 != "none" )
    {
        var_8[0] = var_2;

        if ( maps\mp\_utility::getweaponclass( var_0 ) == "weapon_sniper" && maps\mp\_utility::getattachmenttype( var_2 ) != "rail" && var_2 != "zoomscope" )
            var_8[1] = var_5 + "scope";
    }
    else if ( maps\mp\_utility::getweaponclass( var_0 ) == "weapon_sniper" )
        var_8[0] = var_5 + "scope";

    if ( isdefined( var_8[0] ) && var_8[0] == "vzscope" )
        var_8[0] = var_5 + "scopevz";
    else if ( isdefined( var_8[1] ) && var_8[1] == "vzscope" )
        var_8[1] = var_5 + "scopevz";
    else if ( isdefined( var_8[2] ) && var_8[2] == "vzscope" )
        var_8[2] = var_5 + "scopevz";

    if ( isdefined( var_8.size ) && var_8.size )
    {
        var_9 = 0;

        while ( var_9 < var_8.size )
        {
            if ( isdefined( var_8[var_9 + 1] ) && common_scripts\utility::is_later_in_alphabet( var_8[var_9], var_8[var_9 + 1] ) )
            {
                var_10 = var_8[var_9];
                var_8[var_9] = var_8[var_9 + 1];
                var_8[var_9 + 1] = var_10;
                var_9 = 0;
                continue;
            }

            var_9++;
        }
    }

    foreach ( var_12 in var_8 )
        var_6 += ( "_" + var_12 );

    if ( issubstr( var_6, "iw5_" ) )
    {
        var_6 = buildweaponnamecamo( var_6, var_3 );
        var_6 = buildweaponnamereticle( var_6, var_4 );
        return var_6;
    }
    else if ( !isvalidweapon( var_6 + "_mp" ) )
        return var_0 + "_mp";
    else
    {
        var_6 = buildweaponnamecamo( var_6, var_3 );
        var_6 = buildweaponnamereticle( var_6, var_4 );
        return var_6 + "_mp";
    }
}

// --- maps/mp/gametypes/_class::makeletterstonumbers ---
makeletterstonumbers()
{
    var_0 = [];
    var_0["a"] = 0;
    var_0["b"] = 1;
    var_0["c"] = 2;
    var_0["d"] = 3;
    var_0["e"] = 4;
    var_0["f"] = 5;
    var_0["g"] = 6;
    var_0["h"] = 7;
    var_0["i"] = 8;
    var_0["j"] = 9;
    var_0["k"] = 10;
    var_0["l"] = 11;
    var_0["m"] = 12;
    var_0["n"] = 13;
    var_0["o"] = 14;
    var_0["p"] = 15;
    var_0["q"] = 16;
    var_0["r"] = 17;
    var_0["s"] = 18;
    var_0["t"] = 19;
    var_0["u"] = 20;
    var_0["v"] = 21;
    var_0["w"] = 22;
    var_0["x"] = 23;
    var_0["y"] = 24;
    var_0["z"] = 25;
    return var_0;
}

// --- maps/mp/gametypes/_class::buildweaponnamecamo ---
buildweaponnamecamo( var_0, var_1 )
{
    if ( !isdefined( var_1 ) )
        return var_0;

    if ( var_1 <= 0 )
        return var_0;

    if ( var_1 < 10 )
        var_0 += "_camo0";
    else
        var_0 += "_camo";

    var_0 += var_1;
    return var_0;
}

// --- maps/mp/gametypes/_class::buildweaponnamereticle ---
buildweaponnamereticle( var_0, var_1 )
{
    if ( !isdefined( var_1 ) )
        return var_0;

    if ( var_1 <= 0 )
        return var_0;

    var_0 += "_scope";
    var_0 += var_1;
    return var_0;
}

// --- maps/mp/gametypes/_class::isvalidweapon ---
isvalidweapon( var_0 )
{
    if ( !isdefined( level.weaponrefs ) )
    {
        level.weaponrefs = [];

        foreach ( var_2 in level.weaponlist )
            level.weaponrefs[var_2] = 1;
    }

    if ( isdefined( level.weaponrefs[var_0] ) )
        return 1;

    return 0;
}

// --- maps/mp/_utility::getattachmenttype ---
getattachmenttype( var_0 )
{
    var_1 = tablelookup( "mp/attachmentTable.csv", 4, var_0, 2 );
    return var_1;
}

// --- maps/mp/_utility::attachmentmap ---
attachmentmap( var_0, var_1 )
{
    var_2 = tablelookup( "mp/statstable.csv", 4, var_1, 2 );

    switch ( var_2 )
    {
        case "weapon_smg":
            if ( var_0 == "reflex" )
                return "reflexsmg";
            else if ( var_0 == "eotech" )
                return "eotechsmg";
            else if ( var_0 == "acog" )
                return "acogsmg";
            else if ( var_0 == "thermal" )
                return "thermalsmg";
        case "weapon_lmg":
            if ( var_0 == "reflex" )
                return "reflexlmg";
            else if ( var_0 == "eotech" )
                return "eotechlmg";
        case "weapon_machine_pistol":
            if ( var_0 == "reflex" )
                return "reflexsmg";
            else if ( var_0 == "eotech" )
                return "eotechsmg";
        default:
            return var_0;
    }
}

// --- common_scripts/utility::is_later_in_alphabet ---
is_later_in_alphabet( var_0, var_1 )
{
    return stricmp( var_0, var_1 ) > 0;
}

// --- maps/mp/killstreaks/_remotemissile::player_cleanuponteamchange ---
player_cleanuponteamchange( var_0 )
{
    var_0 endon( "death" );
    self endon( "disconnect" );
    common_scripts\utility::waittill_any( "joined_team", "joined_spectators" );

    if ( self.team != "spectator" )
    {
        self thermalvisionfofoverlayoff();
        self controlsunlink();
        self cameraunlink();

        if ( getdvarint( "camera_thirdPerson" ) )
            maps\mp\_utility::setthirdpersondof( 1 );
    }

    maps\mp\_utility::clearusingremote();
    level.remotemissileinprogress = undefined;
}

// --- maps/mp/_utility::clearusingremote ---
clearusingremote()
{
    if ( isdefined( self.carryicon ) )
        self.carryicon.alpha = 1;

    self.usingremote = undefined;
    common_scripts\utility::_enableoffhandweapons();
    var_0 = self getcurrentweapon();

    if ( var_0 == "none" || iskillstreakweapon( var_0 ) )
        self switchtoweapon( common_scripts\utility::getlastweapon() );

    freezecontrolswrapper( 0 );
    self notify( "stopped_using_remote" );
}

// --- common_scripts/utility::_enableoffhandweapons ---
_enableoffhandweapons()
{
    self.disabledoffhandweapons--;

    if ( !self.disabledoffhandweapons )
        self enableoffhandweapons();
}

// --- common_scripts/utility::getlastweapon ---
getlastweapon()
{
    return self.saved_lastweapon;
}

// --- maps/mp/gametypes/_gameobjects::setusetext ---
setusetext( var_0 )
{
    self.usetext = var_0;
}

// --- common_scripts/utility::waittill_any_timeout ---
waittill_any_timeout( var_0, var_1, var_2, var_3, var_4, var_5 )
{
    if ( ( !isdefined( var_1 ) || var_1 != "death" ) && ( !isdefined( var_2 ) || var_2 != "death" ) && ( !isdefined( var_3 ) || var_3 != "death" ) && ( !isdefined( var_4 ) || var_4 != "death" ) && ( !isdefined( var_5 ) || var_5 != "death" ) )
        self endon( "death" );

    var_6 = spawnstruct();

    if ( isdefined( var_1 ) )
        thread waittill_string( var_1, var_6 );

    if ( isdefined( var_2 ) )
        thread waittill_string( var_2, var_6 );

    if ( isdefined( var_3 ) )
        thread waittill_string( var_3, var_6 );

    if ( isdefined( var_4 ) )
        thread waittill_string( var_4, var_6 );

    if ( isdefined( var_5 ) )
        thread waittill_string( var_5, var_6 );

    var_6 thread _timeout( var_0 );
    var_6 waittill( "returned", var_7 );
    var_6 notify( "die" );
    return var_7;
}

// --- common_scripts/utility::_timeout ---
_timeout( var_0 )
{
    self endon( "die" );
    wait(var_0);
    self notify( "returned", "timeout" );
}

// --- maps/mp/gametypes/_class::cac_getperk ---
cac_getperk( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "perks", var_1 );
}

// --- maps/mp/gametypes/_gamelogic::gettimeremaining ---
gettimeremaining()
{
    return maps\mp\_utility::gettimelimit() * 60 * 1000 - maps\mp\_utility::gettimepassed();
}

// --- maps/mp/gametypes/_class::cac_getweaponattachmenttwo ---
cac_getweaponattachmenttwo( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "weaponSetups", var_1, "attachment", 1 );
}

// --- maps/mp/gametypes/_class::loadoutfakeperks ---
loadoutfakeperks( var_0, var_1 )
{
    switch ( var_0 )
    {
        case "streaktype_support":
            self.streaktype = "support";
            break;
        case "streaktype_specialist":
            self.streaktype = "specialist";
            break;
        default:
            self.streaktype = "assault";
    }
}

// --- maps/mp/gametypes/_class::setkillstreaks ---
setkillstreaks( var_0, var_1, var_2 )
{
    self.killstreaks = [];
    var_3 = [];

    if ( isdefined( var_0 ) && var_0 != "none" )
    {
        var_4 = maps\mp\killstreaks\_killstreaks::getstreakcost( var_0 );
        var_3[var_4] = var_0;
    }

    if ( isdefined( var_1 ) && var_1 != "none" )
    {
        var_4 = maps\mp\killstreaks\_killstreaks::getstreakcost( var_1 );
        var_3[var_4] = var_1;
    }

    if ( isdefined( var_2 ) && var_2 != "none" )
    {
        var_4 = maps\mp\killstreaks\_killstreaks::getstreakcost( var_2 );
        var_3[var_4] = var_2;
    }

    var_5 = 0;

    foreach ( var_4, var_7 in var_3 )
    {
        if ( var_4 > var_5 )
            var_5 = var_4;
    }

    for ( var_8 = 0; var_8 <= var_5; var_8++ )
    {
        if ( !isdefined( var_3[var_8] ) )
            continue;

        var_7 = var_3[var_8];
        self.killstreaks[var_8] = var_3[var_8];
    }
}

// --- maps/mp/killstreaks/_helicopter::exceededmaxlittlebirds ---
exceededmaxlittlebirds( var_0 )
{
    if ( level.littlebirds.size >= 4 || level.littlebirds.size >= 2 && var_0 == "littlebird_flock" )
        return 1;
    else
        return 0;
}

// --- maps/mp/_matchdata::logkillstreakevent ---
logkillstreakevent( var_0, var_1 )
{
    if ( !canlogclient( self ) || !canlogkillstreak() )
        return;

    var_2 = getmatchdata( "killstreakCount" );
    setmatchdata( "killstreakCount", var_2 + 1 );
    setmatchdata( "killstreaks", var_2, "eventType", var_0 );
    setmatchdata( "killstreaks", var_2, "player", self.clientid );
    setmatchdata( "killstreaks", var_2, "eventTime", gettime() );
    setmatchdata( "killstreaks", var_2, "eventPos", 0, int( var_1[0] ) );
    setmatchdata( "killstreaks", var_2, "eventPos", 1, int( var_1[1] ) );
    setmatchdata( "killstreaks", var_2, "eventPos", 2, int( var_1[2] ) );
}

// --- maps/mp/_matchdata::canlogkillstreak ---
canlogkillstreak()
{
    return getmatchdata( "killstreakCount" ) < level.maxkillstreaks;
}

// --- common_scripts/utility::random ---
random( var_0 )
{
    var_1 = [];

    foreach ( var_4, var_3 in var_0 )
        var_1[var_1.size] = var_3;

    if ( !var_1.size )
        return undefined;

    return var_1[randomint( var_1.size )];
}

// --- common_scripts/utility::array_remove ---
array_remove( var_0, var_1 )
{
    var_2 = [];

    foreach ( var_4 in var_0 )
    {
        if ( var_4 != var_1 )
            var_2[var_2.size] = var_4;
    }

    return var_2;
}

// --- maps/mp/gametypes/_gameobjects::setdropped ---
setdropped()
{
    self.isresetting = 1;
    self notify( "dropped" );

    if ( isdefined( self.carrier ) && self.carrier.team != "spectator" )
    {
        var_0 = playerphysicstrace( self.carrier.origin + ( 0.0, 0.0, 20.0 ), self.carrier.origin - ( 0.0, 0.0, 2000.0 ), 0, self.carrier.body );
        var_1 = bullettrace( self.carrier.origin + ( 0.0, 0.0, 20.0 ), self.carrier.origin - ( 0.0, 0.0, 2000.0 ), 0, self.carrier.body );
    }
    else
    {
        var_0 = playerphysicstrace( self.safeorigin + ( 0.0, 0.0, 20.0 ), self.safeorigin - ( 0.0, 0.0, 20.0 ), 0, undefined );
        var_1 = bullettrace( self.safeorigin + ( 0.0, 0.0, 20.0 ), self.safeorigin - ( 0.0, 0.0, 20.0 ), 0, undefined );
    }

    var_2 = self.carrier;
    var_3 = 0;

    if ( isdefined( var_0 ) )
    {
        var_4 = randomfloat( 360 );
        var_5 = var_0;

        if ( var_1["fraction"] < 1 && distance( var_1["position"], var_0 ) < 10.0 )
        {
            var_6 = ( cos( var_4 ), sin( var_4 ), 0 );
            var_6 = vectornormalize( var_6 - var_1["normal"] * vectordot( var_6, var_1["normal"] ) );
            var_7 = vectortoangles( var_6 );
        }
        else
            var_7 = ( 0, var_4, 0 );

        for ( var_8 = 0; var_8 < self.visuals.size; var_8++ )
        {
            self.visuals[var_8].origin = var_5;
            self.visuals[var_8].angles = var_7;
            self.visuals[var_8] show();
        }

        self.trigger.origin = var_5;
        self.curorigin = self.trigger.origin;
        thread pickuptimeout();
    }

    if ( !isdefined( var_0 ) )
    {
        for ( var_8 = 0; var_8 < self.visuals.size; var_8++ )
        {
            self.visuals[var_8].origin = self.visuals[var_8].baseorigin;
            self.visuals[var_8].angles = self.visuals[var_8].baseangles;
            self.visuals[var_8] show();
        }

        self.trigger.origin = self.trigger.baseorigin;
        self.curorigin = self.trigger.baseorigin;
    }

    if ( isdefined( self.ondrop ) )
        self [[ self.ondrop ]]( var_2 );

    clearcarrier();
    updatecompassicons();
    updateworldicons();
    self.isresetting = 0;
}

// --- maps/mp/gametypes/_gameobjects::pickuptimeout ---
pickuptimeout()
{
    self endon( "pickup_object" );
    self endon( "stop_pickup_timeout" );
    wait 0.05;
    var_0 = getentarray( "minefield", "targetname" );
    var_1 = getentarray( "trigger_hurt", "classname" );
    var_2 = getentarray( "radiation", "targetname" );

    for ( var_3 = 0; var_3 < var_2.size; var_3++ )
    {
        if ( !self.visuals[0] istouching( var_2[var_3] ) )
            continue;

        returnhome();
        return;
    }

    for ( var_3 = 0; var_3 < var_0.size; var_3++ )
    {
        if ( !self.visuals[0] istouching( var_0[var_3] ) )
            continue;

        returnhome();
        return;
    }

    for ( var_3 = 0; var_3 < var_1.size; var_3++ )
    {
        if ( !self.visuals[0] istouching( var_1[var_3] ) )
            continue;

        returnhome();
        return;
    }

    if ( isdefined( self.autoresettime ) )
    {
        wait(self.autoresettime);

        if ( !isdefined( self.carrier ) )
            returnhome();
    }
}

// --- maps/mp/gametypes/_gameobjects::returnhome ---
returnhome()
{
    self.isresetting = 1;
    self notify( "reset" );

    for ( var_0 = 0; var_0 < self.visuals.size; var_0++ )
    {
        self.visuals[var_0].origin = self.visuals[var_0].baseorigin;
        self.visuals[var_0].angles = self.visuals[var_0].baseangles;
        self.visuals[var_0] show();
    }

    self.trigger.origin = self.trigger.baseorigin;
    self.curorigin = self.trigger.origin;

    if ( isdefined( self.onreset ) )
        self [[ self.onreset ]]();

    clearcarrier();
    updateworldicons();
    updatecompassicons();
    self.isresetting = 0;
}

// --- maps/mp/gametypes/_gameobjects::clearcarrier ---
clearcarrier()
{
    if ( !isdefined( self.carrier ) )
        return;

    self.carrier takeobject( self );
    self.carrier = undefined;
    self notify( "carrier_cleared" );
}

// --- maps/mp/perks/_perks::validateperk ---
validateperk( var_0, var_1 )
{
    if ( getdvarint( "scr_game_perks" ) == 0 )
    {
        if ( tablelookup( "mp/perkTable.csv", 1, var_1, 5 ) != "equipment" )
            return "specialty_null";
    }

    return var_1;
}

// --- maps/mp/gametypes/_class::cac_getweaponattachment ---
cac_getweaponattachment( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "weaponSetups", var_1, "attachment", 0 );
}

// --- maps/mp/gametypes/_gamescore::giveplayerscore ---
giveplayerscore( var_0, var_1, var_2, var_3, var_4 )
{
    if ( !isdefined( var_3 ) )
        var_3 = 0;

    if ( !isdefined( var_4 ) )
        var_4 = 0;

    var_5 = var_1.pers["score"];
    onplayerscore( var_0, var_1, var_2 );

    if ( var_5 == var_1.pers["score"] )
        return;

    if ( !var_1 maps\mp\_utility::rankingenabled() && !level.hardcoremode && !var_4 )
        var_1 thread maps\mp\gametypes\_rank::xppointspopup( var_1.pers["score"] - var_5, 0, ( 0.85, 0.85, 0.85 ), 0 );

    var_1 maps\mp\gametypes\_persistence::statadd( "score", var_1.pers["score"] - var_5 );
    var_1.score = var_1.pers["score"];
    var_1 maps\mp\gametypes\_persistence::statsetchild( "round", "score", var_1.score );

    if ( !level.teambased )
        thread sendupdateddmscores();

    if ( !var_3 )
        var_1 maps\mp\gametypes\_gamelogic::checkplayerscorelimitsoon();

    var_6 = var_1 maps\mp\gametypes\_gamelogic::checkscorelimit();
}

// --- maps/mp/gametypes/_gamescore::onplayerscore ---
onplayerscore( var_0, var_1, var_2 )
{
    var_3 = maps\mp\gametypes\_rank::getscoreinfovalue( var_0 );
    var_1.pers["score"] += var_3 * level.objectivepointsmod;
}

// --- maps/mp/gametypes/_gamescore::sendupdateddmscores ---
sendupdateddmscores()
{
    level notify( "updating_dm_scores" );
    level endon( "updating_dm_scores" );
    wait 0.05;
    maps\mp\_utility::waittillslowprocessallowed();

    for ( var_0 = 0; var_0 < level.players.size; var_0++ )
    {
        level.players[var_0] updatedmscores();
        level.players[var_0].updateddmscores = 1;
    }
}

// --- maps/mp/_utility::waittillslowprocessallowed ---
waittillslowprocessallowed( var_0 )
{
    if ( level.lastslowprocessframe == gettime() )
    {
        if ( isdefined( var_0 ) && var_0 )
        {
            while ( level.lastslowprocessframe == gettime() )
                wait 0.05;
        }
        else
        {
            wait 0.05;

            if ( level.lastslowprocessframe == gettime() )
            {
                wait 0.05;

                if ( level.lastslowprocessframe == gettime() )
                {
                    wait 0.05;

                    if ( level.lastslowprocessframe == gettime() )
                        wait 0.05;
                }
            }
        }
    }

    level.lastslowprocessframe = gettime();
}

// --- maps/mp/gametypes/_gamelogic::checkplayerscorelimitsoon ---
checkplayerscorelimitsoon()
{
    if ( maps\mp\_utility::getwatcheddvar( "scorelimit" ) <= 0 || maps\mp\_utility::isobjectivebased() )
        return;

    if ( level.teambased )
        return;

    if ( maps\mp\_utility::gettimepassed() < 60000 )
        return;

    var_0 = estimatedtimetillscorelimit();

    if ( var_0 < 2 )
        level notify( "match_ending_soon", "score" );
}

// --- maps/mp/gametypes/_gamelogic::estimatedtimetillscorelimit ---
estimatedtimetillscorelimit( var_0 )
{
    var_1 = getscoreperminute( var_0 );
    var_2 = getscoreperremaining( var_0 );
    var_3 = 999999;

    if ( var_1 )
        var_3 = var_2 / var_1;

    return var_3;
}

// --- maps/mp/gametypes/_gamelogic::getscoreperminute ---
getscoreperminute( var_0 )
{
    var_1 = maps\mp\_utility::getwatcheddvar( "scorelimit" );
    var_2 = maps\mp\_utility::gettimelimit();
    var_3 = maps\mp\_utility::gettimepassed() / 60000 + 0.0001;

    if ( isplayer( self ) )
        var_4 = self.score / var_3;
    else
        var_4 = getteamscore( var_0 ) / var_3;

    return var_4;
}

// --- maps/mp/gametypes/_gamelogic::getscoreperremaining ---
getscoreperremaining( var_0 )
{
    var_1 = maps\mp\_utility::getwatcheddvar( "scorelimit" );

    if ( isplayer( self ) )
        var_2 = var_1 - self.score;
    else
        var_2 = var_1 - getteamscore( var_0 );

    return var_2;
}

// --- maps/mp/gametypes/_gamelogic::checkscorelimit ---
checkscorelimit()
{
    if ( maps\mp\_utility::isobjectivebased() )
        return 0;

    if ( isdefined( level.scorelimitoverride ) && level.scorelimitoverride )
        return 0;

    if ( game["state"] != "playing" )
        return 0;

    if ( maps\mp\_utility::getwatcheddvar( "scorelimit" ) <= 0 )
        return 0;

    if ( level.teambased )
    {
        if ( game["teamScores"]["allies"] < maps\mp\_utility::getwatcheddvar( "scorelimit" ) && game["teamScores"]["axis"] < maps\mp\_utility::getwatcheddvar( "scorelimit" ) )
            return 0;
    }
    else
    {
        if ( !isplayer( self ) )
            return 0;

        if ( self.score < maps\mp\_utility::getwatcheddvar( "scorelimit" ) )
            return 0;
    }

    return onscorelimit();
}

// --- maps/mp/gametypes/_gamelogic::onscorelimit ---
onscorelimit()
{
    var_0 = game["strings"]["score_limit_reached"];
    var_1 = undefined;
    level.finalkillcam_winner = "none";

    if ( level.teambased )
    {
        if ( game["teamScores"]["allies"] == game["teamScores"]["axis"] )
            var_1 = "tie";
        else if ( game["teamScores"]["axis"] > game["teamScores"]["allies"] )
        {
            var_1 = "axis";
            level.finalkillcam_winner = "axis";
        }
        else
        {
            var_1 = "allies";
            level.finalkillcam_winner = "allies";
        }

        logstring( "scorelimit, win: " + var_1 + ", allies: " + game["teamScores"]["allies"] + ", opfor: " + game["teamScores"]["axis"] );
    }
    else
    {
        var_1 = maps\mp\gametypes\_gamescore::gethighestscoringplayer();

        if ( isdefined( var_1 ) )
            logstring( "scorelimit, win: " + var_1.name );
        else
            logstring( "scorelimit, tie" );
    }

    thread endgame( var_1, var_0 );
    return 1;
}

// --- maps/mp/gametypes/_gamescore::gethighestscoringplayer ---
gethighestscoringplayer()
{
    updateplacement();

    if ( !level.placement["all"].size )
        return undefined;
    else
        return level.placement["all"][0];
}

// --- maps/mp/gametypes/_gameobjects::allowuse ---
allowuse( var_0 )
{
    self.interactteam = var_0;
    updatetrigger();
}

// --- maps/mp/gametypes/_gameobjects::updatetrigger ---
updatetrigger()
{
    if ( self.triggertype != "use" )
        return;

    if ( self.interactteam == "none" )
        self.trigger.origin -= ( 0.0, 0.0, 50000.0 );
    else if ( self.interactteam == "any" )
    {
        self.trigger.origin = self.curorigin;
        self.trigger setteamfortrigger( "none" );
    }
    else if ( self.interactteam == "friendly" )
    {
        self.trigger.origin = self.curorigin;

        if ( self.ownerteam == "allies" )
            self.trigger setteamfortrigger( "allies" );
        else if ( self.ownerteam == "axis" )
            self.trigger setteamfortrigger( "axis" );
        else
            self.trigger.origin -= ( 0.0, 0.0, 50000.0 );
    }
    else if ( self.interactteam == "enemy" )
    {
        self.trigger.origin = self.curorigin;

        if ( self.ownerteam == "allies" )
            self.trigger setteamfortrigger( "axis" );
        else if ( self.ownerteam == "axis" )
            self.trigger setteamfortrigger( "allies" );
        else
            self.trigger setteamfortrigger( "none" );
    }
}

// --- maps/mp/gametypes/_class::isvalidweaponbuff ---
isvalidweaponbuff( var_0 )
{
    switch ( var_0 )
    {
        case "specialty_armorpiercing":
        case "specialty_bulletpenetration":
        case "specialty_marksman":
        case "specialty_bling":
        case "specialty_sharp_focus":
        case "specialty_holdbreathwhileads":
        case "specialty_longerrange":
        case "specialty_fastermelee":
        case "specialty_reducedsway":
        case "specialty_lightweight":
        case "specialty_moredamage":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_class::isvalidequipment ---
isvalidequipment( var_0 )
{
    switch ( var_0 )
    {
        case "claymore_mp":
        case "frag_grenade_mp":
        case "throwingknife_mp":
        case "specialty_portable_radar":
        case "semtex_mp":
        case "c4_mp":
        case "bouncingbetty_mp":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/_utility::recipeclassapplyjuggernaut ---
recipeclassapplyjuggernaut()
{
    level endon( "game_ended" );
    self endon( "disconnect" );
    self waittill( "spawned_player" );

    if ( !isdefined( self.isjuiced ) )
    {
        self.movespeedscaler = 0.7;
        maps\mp\gametypes\_weapons::updatemovespeedscale();
    }

    self.juggmovespeedscaler = 0.7;
    self disableweaponpickup();

    if ( !getdvarint( "camera_thirdPerson" ) )
    {
        self.juggernautoverlay = newclienthudelem( self );
        self.juggernautoverlay.x = 0;
        self.juggernautoverlay.y = 0;
        self.juggernautoverlay.alignx = "left";
        self.juggernautoverlay.aligny = "top";
        self.juggernautoverlay.horzalign = "fullscreen";
        self.juggernautoverlay.vertalign = "fullscreen";
        self.juggernautoverlay setshader( level.juggsettings["juggernaut"].overlay, 640, 480 );
        self.juggernautoverlay.sort = -10;
        self.juggernautoverlay.archived = 1;
        self.juggernautoverlay.hidein3rdperson = 1;
    }

    thread maps\mp\killstreaks\_juggernaut::juggernautsounds();

    if ( level.gametype != "jugg" || isdefined( level.matchrules_showjuggradaricon ) && level.matchrules_showjuggradaricon )
        self setperk( "specialty_radarjuggernaut", 1, 0 );

    if ( isdefined( self.isjuggmodejuggernaut ) && self.isjuggmodejuggernaut )
    {
        var_0 = spawn( "script_model", self.origin );
        var_0.team = self.team;
        var_0 makeportableradar( self );
        self.personalradar = var_0;
        thread maps\mp\killstreaks\_juggernaut::radarmover( var_0 );
    }

    level notify( "juggernaut_equipped", self );
    thread maps\mp\killstreaks\_juggernaut::juggremover();
}

// --- maps/mp/gametypes/_weapons::updatemovespeedscale ---
updatemovespeedscale()
{
    self.weaponlist = self getweaponslistprimaries();

    if ( self.weaponlist.size )
    {
        var_0 = 1000;

        foreach ( var_2 in self.weaponlist )
        {
            var_3 = maps\mp\_utility::getbaseweaponname( var_2 );
            var_4 = int( tablelookup( "mp/statstable.csv", 4, var_3, 8 ) );

            if ( var_4 == 0 )
                continue;

            if ( var_4 < var_0 )
                var_0 = var_4;
        }

        if ( var_0 > 10 )
            var_0 = 10;
    }
    else
        var_0 = 8;

    var_6 = var_0 / 10;
    self.weaponspeed = var_6;
    self setmovespeedscale( var_6 * self.movespeedscaler );
}

// --- maps/mp/killstreaks/_juggernaut::juggernautsounds ---
juggernautsounds()
{
    level endon( "game_ended" );
    self endon( "death" );
    self endon( "disconnect" );
    self endon( "jugg_removed" );

    for (;;)
    {
        wait 3.0;
        self playsound( "juggernaut_breathing_sound" );
    }
}

// --- maps/mp/killstreaks/_juggernaut::radarmover ---
radarmover( var_0 )
{
    level endon( "game_ended" );
    self endon( "disconnect" );
    self endon( "jugg_removed" );
    self endon( "jugdar_removed" );

    for (;;)
    {
        var_0 moveto( self.origin, 0.05 );
        wait 0.05;
    }
}

// --- maps/mp/killstreaks/_juggernaut::juggremover ---
juggremover()
{
    level endon( "game_ended" );
    self endon( "disconnect" );
    self endon( "jugg_removed" );
    thread juggremoveongameended();
    thread juggremoveradarongameended();
    common_scripts\utility::waittill_any( "death", "joined_team", "joined_spectators", "lost_juggernaut" );
    self enableweaponpickup();
    self.isjuggernaut = 0;
    self.isjuggernautdef = 0;
    self.isjuggernautgl = 0;
    self.isjuggernautrecon = 0;

    if ( isdefined( self.juggernautoverlay ) )
        self.juggernautoverlay destroy();

    self unsetperk( "specialty_radarjuggernaut", 1 );

    if ( isdefined( self.personalradar ) )
    {
        self notify( "jugdar_removed" );
        level maps\mp\gametypes\_portable_radar::deleteportableradar( self.personalradar );
        self.personalradar = undefined;
    }

    self notify( "jugg_removed" );
}

// --- maps/mp/killstreaks/_juggernaut::juggremoveongameended ---
juggremoveongameended()
{
    self endon( "disconnect" );
    self endon( "jugg_removed" );
    level waittill( "game_ended" );

    if ( isdefined( self.juggernautoverlay ) )
        self.juggernautoverlay destroy();
}

// --- maps/mp/killstreaks/_juggernaut::juggremoveradarongameended ---
juggremoveradarongameended()
{
    self endon( "jugg_removed" );
    level endon( "game_ended" );
    var_0 = self.personalradar;
    self waittill( "disconnect" );

    if ( isdefined( var_0 ) )
        level maps\mp\gametypes\_portable_radar::deleteportableradar( var_0 );
}

// --- maps/mp/gametypes/_portable_radar::deleteportableradar ---
deleteportableradar( var_0 )
{
    if ( !isdefined( var_0 ) )
        return;

    foreach ( var_2 in level.players )
    {
        if ( isdefined( var_2 ) )
            var_2.inplayerportableradar = undefined;
    }

    var_0 notify( "death" );
    var_0 delete();
    self.deployedportableradar = undefined;
}

// --- maps/mp/_javelin::eyetraceforward ---
eyetraceforward()
{
    var_0 = self geteye();
    var_1 = self getplayerangles();
    var_2 = anglestoforward( var_1 );
    var_3 = var_0 + var_2 * 15000;
    var_4 = bullettrace( var_0, var_3, 0, undefined );

    if ( var_4["surfacetype"] == "none" )
        return undefined;

    if ( var_4["surfacetype"] == "default" )
        return undefined;

    var_5 = var_4["entity"];

    if ( isdefined( var_5 ) )
    {
        if ( var_5 == level.ac130.planemodel )
            return undefined;
    }

    var_6 = [];
    var_6[0] = var_4["position"];
    var_6[1] = var_4["normal"];
    return var_6;
}

// --- maps/mp/killstreaks/_killstreaks::initridekillstreak ---
initridekillstreak( var_0 )
{
    common_scripts\utility::_disableusability();
    var_1 = initridekillstreak_internal( var_0 );

    if ( isdefined( self ) )
        common_scripts\utility::_enableusability();

    return var_1;
}

// --- maps/mp/killstreaks/_killstreaks::initridekillstreak_internal ---
initridekillstreak_internal( var_0 )
{
    if ( isdefined( var_0 ) && ( var_0 == "osprey_gunner" || var_0 == "remote_uav" || var_0 == "remote_tank" ) )
        var_1 = "timeout";
    else
        var_1 = common_scripts\utility::waittill_any_timeout( 1.0, "disconnect", "death", "weapon_switch_started" );

    maps\mp\gametypes\_hostmigration::waittillhostmigrationdone();

    if ( var_1 == "weapon_switch_started" )
        return "fail";

    if ( !isalive( self ) )
        return "fail";

    if ( var_1 == "disconnect" || var_1 == "death" )
    {
        if ( var_1 == "disconnect" )
            return "disconnect";

        if ( self.team == "spectator" )
            return "fail";

        return "success";
    }

    if ( maps\mp\_utility::isemped() || maps\mp\_utility::isnuked() || maps\mp\_utility::isairdenied() )
        return "fail";

    self visionsetnakedforplayer( "black_bw", 0.75 );
    var_2 = common_scripts\utility::waittill_any_timeout( 0.8, "disconnect", "death" );
    maps\mp\gametypes\_hostmigration::waittillhostmigrationdone();

    if ( var_2 != "disconnect" )
    {
        thread clearrideintro( 1.0 );

        if ( self.team == "spectator" )
            return "fail";
    }

    if ( self isonladder() )
        return "fail";

    if ( !isalive( self ) )
        return "fail";

    if ( maps\mp\_utility::isemped() || maps\mp\_utility::isnuked() || maps\mp\_utility::isairdenied() )
        return "fail";

    if ( var_2 == "disconnect" )
        return "disconnect";
    else
        return "success";
}

// --- maps/mp/killstreaks/_killstreaks::clearrideintro ---
clearrideintro( var_0 )
{
    self endon( "disconnect" );

    if ( isdefined( var_0 ) )
        wait(var_0);

    if ( isdefined( level.nukedetonated ) )
        self visionsetnakedforplayer( level.nukevisionset, 0 );
    else
        self visionsetnakedforplayer( "", 0 );
}

// --- maps/mp/_utility::isemped ---
isemped()
{
    if ( self.team == "spectator" )
        return 0;

    if ( level.teambased )
        return level.teamemped[self.team] || isdefined( self.empgrenaded ) && self.empgrenaded || level.teamnukeemped[self.team];
    else
        return isdefined( level.empplayer ) && level.empplayer != self || isdefined( self.empgrenaded ) && self.empgrenaded || isdefined( level.nukeinfo.player ) && self != level.nukeinfo.player && level.teamnukeemped[self.team];
}

// --- maps/mp/_utility::isnuked ---
isnuked()
{
    if ( self.team == "spectator" )
        return 0;

    return isdefined( self.nuked );
}

// --- maps/mp/_utility::isairdenied ---
isairdenied()
{
    return 0;
}

// --- common_scripts/utility::_disableusability ---
_disableusability()
{
    self.disabledusability++;
    self disableusability();
}

// --- common_scripts/utility::_enableusability ---
_enableusability()
{
    self.disabledusability--;

    if ( !self.disabledusability )
        self enableusability();
}

// --- maps/mp/gametypes/_class::cac_getoffhand ---
cac_getoffhand( var_0 )
{
    var_1 = cac_getcustomclassloc();
    return self getplayerdata( var_1, var_0, "perks", 6 );
}

// --- maps/mp/_utility::gameflagwait ---
gameflagwait( var_0 )
{
    while ( !gameflag( var_0 ) )
        level waittill( var_0 );
}

// --- maps/mp/gametypes/_gameobjects::allowcarry ---
allowcarry( var_0 )
{
    self.interactteam = var_0;
}

// --- maps/mp/gametypes/_class::getloadoutstreaktypefromstreaktype ---
getloadoutstreaktypefromstreaktype( var_0 )
{
    if ( !isdefined( var_0 ) )
        return "streaktype_assault";

    switch ( var_0 )
    {
        case "support":
            return "streaktype_support";
        case "specialist":
            return "streaktype_specialist";
        case "assault":
            return "streaktype_assault";
        default:
            return "streaktype_assault";
    }
}

// --- maps/mp/_stinger::gettargetlist ---
gettargetlist()
{
    var_0 = [];

    if ( level.teambased )
    {
        if ( isdefined( level.chopper ) && ( level.chopper.team != self.team || level.chopper.owner == self ) )
            var_0[var_0.size] = level.chopper;

        if ( isdefined( level.ac130player ) && level.ac130player.team != self.team )
            var_0[var_0.size] = level.ac130.planemodel;

        if ( isdefined( level.harriers ) )
        {
            foreach ( var_2 in level.harriers )
            {
                if ( isdefined( var_2 ) && ( var_2.team != self.team || isdefined( var_2.owner ) && var_2.owner == self ) )
                    var_0[var_0.size] = var_2;
            }
        }

        if ( level.uavmodels[level.otherteam[self.team]].size )
        {
            foreach ( var_5 in level.uavmodels[level.otherteam[self.team]] )
                var_0[var_0.size] = var_5;
        }

        if ( isdefined( level.littlebirds ) )
        {
            foreach ( var_8 in level.littlebirds )
            {
                if ( !isdefined( var_8 ) )
                    continue;

                if ( self.team != var_8.owner.team || self == var_8.owner )
                    var_0[var_0.size] = var_8;
            }
        }

        if ( isdefined( level.ugvs ) )
        {
            foreach ( var_11 in level.ugvs )
            {
                if ( !isdefined( var_11 ) )
                    continue;

                if ( self.team != var_11.owner.team || self == var_11.owner )
                    var_0[var_0.size] = var_11;
            }
        }
    }
    else
    {
        if ( isdefined( level.chopper ) )
            var_0[var_0.size] = level.chopper;

        if ( isdefined( level.ac130player ) )
            var_0[var_0.size] = level.ac130.planemodel;

        if ( isdefined( level.harriers ) )
        {
            foreach ( var_2 in level.harriers )
            {
                if ( isdefined( var_2 ) )
                    var_0[var_0.size] = var_2;
            }
        }

        if ( level.uavmodels.size )
        {
            foreach ( var_16, var_5 in level.uavmodels )
            {
                if ( isdefined( var_5.owner ) && var_5.owner == self )
                    continue;

                var_0[var_0.size] = var_5;
            }
        }

        if ( isdefined( level.littlebirds ) )
        {
            foreach ( var_8 in level.littlebirds )
            {
                if ( !isdefined( var_8 ) )
                    continue;

                var_0[var_0.size] = var_8;
            }
        }

        if ( isdefined( level.ugvs ) )
        {
            foreach ( var_11 in level.ugvs )
            {
                if ( !isdefined( var_11 ) )
                    continue;

                var_0[var_0.size] = var_11;
            }
        }

        foreach ( var_22 in level.players )
        {
            if ( !isalive( var_22 ) )
                continue;

            if ( level.teambased && var_22.team == self.team )
                continue;

            if ( var_22 == self )
                continue;

            if ( var_22 maps\mp\_utility::isjuggernaut() )
                var_0[var_0.size] = var_22;
        }
    }

    return var_0;
}

// --- maps/mp/gametypes/_gameobjects::createuseobject ---
createuseobject( var_0, var_1, var_2, var_3 )
{
    var_4 = spawnstruct();
    var_4.type = "useObject";
    var_4.curorigin = var_1.origin;
    var_4.ownerteam = var_0;
    var_4.entnum = var_1 getentitynumber();
    var_4.keyobject = undefined;

    if ( issubstr( var_1.classname, "use" ) )
        var_4.triggertype = "use";
    else
        var_4.triggertype = "proximity";

    var_4.trigger = var_1;

    for ( var_5 = 0; var_5 < var_2.size; var_5++ )
    {
        var_2[var_5].baseorigin = var_2[var_5].origin;
        var_2[var_5].baseangles = var_2[var_5].angles;
    }

    var_4.visuals = var_2;

    if ( !isdefined( var_3 ) )
        var_3 = ( 0.0, 0.0, 0.0 );

    var_4.offset3d = var_3;
    var_4.compassicons = [];
    var_4.objidallies = getnextobjid();
    var_4.objidaxis = getnextobjid();
    objective_add( var_4.objidallies, "invisible", var_4.curorigin );
    objective_add( var_4.objidaxis, "invisible", var_4.curorigin );
    objective_team( var_4.objidallies, "allies" );
    objective_team( var_4.objidaxis, "axis" );
    var_4.objpoints["allies"] = maps\mp\gametypes\_objpoints::createteamobjpoint( "objpoint_allies_" + var_4.entnum, var_4.curorigin + var_3, "allies", undefined );
    var_4.objpoints["axis"] = maps\mp\gametypes\_objpoints::createteamobjpoint( "objpoint_axis_" + var_4.entnum, var_4.curorigin + var_3, "axis", undefined );
    var_4.objpoints["allies"].alpha = 0;
    var_4.objpoints["axis"].alpha = 0;
    var_4.interactteam = "none";
    var_4.worldicons = [];
    var_4.visibleteam = "none";
    var_4.onuse = undefined;
    var_4.oncantuse = undefined;
    var_4.usetext = "default";
    var_4.usetime = 10000;
    var_4.curprogress = 0;

    if ( var_4.triggertype == "proximity" )
    {
        var_4.teamusetimes = [];
        var_4.teamusetexts = [];
        var_4.numtouching["neutral"] = 0;
        var_4.numtouching["axis"] = 0;
        var_4.numtouching["allies"] = 0;
        var_4.numtouching["none"] = 0;
        var_4.touchlist["neutral"] = [];
        var_4.touchlist["axis"] = [];
        var_4.touchlist["allies"] = [];
        var_4.touchlist["none"] = [];
        var_4.userate = 0;
        var_4.claimteam = "none";
        var_4.claimplayer = undefined;
        var_4.lastclaimteam = "none";
        var_4.lastclaimtime = 0;
        var_4 thread useobjectproxthink();
    }
    else
    {
        var_4.userate = 1;
        var_4 thread useobjectusethink();
    }

    return var_4;
}

// --- maps/mp/gametypes/_gameobjects::getnextobjid ---
getnextobjid()
{
    if ( !isdefined( level.reclaimedreservedobjectives ) || level.reclaimedreservedobjectives.size < 1 )
    {
        var_0 = level.numgametypereservedobjectives;
        level.numgametypereservedobjectives++;
    }
    else
    {
        var_0 = level.reclaimedreservedobjectives[level.reclaimedreservedobjectives.size - 1];
        level.reclaimedreservedobjectives[level.reclaimedreservedobjectives.size - 1] = undefined;
    }

    if ( var_0 > 31 )
        var_0 = 31;

    return var_0;
}

// --- maps/mp/gametypes/_gameobjects::useobjectproxthink ---
useobjectproxthink()
{
    level endon( "game_ended" );
    self endon( "deleted" );
    thread proxtriggerthink();

    for (;;)
    {
        if ( self.usetime && self.curprogress >= self.usetime )
        {
            self.curprogress = 0;
            var_0 = getearliestclaimplayer();

            if ( isdefined( self.onenduse ) )
                self [[ self.onenduse ]]( getclaimteam(), var_0, isdefined( var_0 ) );

            if ( isdefined( var_0 ) && isdefined( self.onuse ) )
                self [[ self.onuse ]]( var_0 );

            setclaimteam( "none" );
            self.claimplayer = undefined;
        }

        if ( self.claimteam != "none" )
        {
            if ( self.usetime )
            {
                if ( !self.numtouching[self.claimteam] )
                {
                    if ( isdefined( self.onenduse ) )
                        self [[ self.onenduse ]]( getclaimteam(), self.claimplayer, 0 );

                    setclaimteam( "none" );
                    self.claimplayer = undefined;
                }
                else
                {
                    self.curprogress += 50 * self.userate;

                    if ( isdefined( self.onuseupdate ) )
                        self [[ self.onuseupdate ]]( getclaimteam(), self.curprogress / self.usetime, 50 * self.userate / self.usetime );
                }
            }
            else
            {
                if ( isdefined( self.onuse ) )
                    self [[ self.onuse ]]( self.claimplayer );

                setclaimteam( "none" );
                self.claimplayer = undefined;
            }
        }

        wait 0.05;
        maps\mp\gametypes\_hostmigration::waittillhostmigrationdone();
    }
}

// --- maps/mp/gametypes/_gameobjects::proxtriggerthink ---
proxtriggerthink()
{
    level endon( "game_ended" );
    self endon( "deleted" );
    var_0 = self.entnum;

    for (;;)
    {
        self.trigger waittill( "trigger", var_1 );

        if ( !maps\mp\_utility::isreallyalive( var_1 ) )
            continue;

        if ( isdefined( self.carrier ) )
            continue;

        if ( var_1 maps\mp\_utility::isusingremote() || isdefined( var_1.spawningafterremotedeath ) )
            continue;

        if ( isdefined( var_1.classname ) && var_1.classname == "script_vehicle" )
            continue;

        if ( level.gametype == "ctfpro" )
        {
            if ( isdefined( self.type ) && self.type == "carryObject" && isdefined( var_1.carryflag ) )
                continue;
        }

        if ( caninteractwith( var_1.pers["team"], var_1 ) && self.claimteam == "none" )
        {
            if ( !isdefined( self.keyobject ) || isdefined( var_1.carryobject ) && var_1.carryobject == self.keyobject )
            {
                if ( !proxtriggerlos( var_1 ) )
                    continue;

                setclaimteam( var_1.pers["team"] );
                self.claimplayer = var_1;
                var_2 = getrelativeteam( var_1.pers["team"] );

                if ( isdefined( self.teamusetimes[var_2] ) )
                    self.usetime = self.teamusetimes[var_2];

                if ( self.usetime && isdefined( self.onbeginuse ) )
                    self [[ self.onbeginuse ]]( self.claimplayer );
            }
            else if ( isdefined( self.oncantuse ) )
                self [[ self.oncantuse ]]( var_1 );
        }

        if ( self.usetime && maps\mp\_utility::isreallyalive( var_1 ) && !isdefined( var_1.touchtriggers[var_0] ) )
            var_1 thread triggertouchthink( self );
    }
}

// --- maps/mp/gametypes/_gameobjects::caninteractwith ---
caninteractwith( var_0, var_1 )
{
    switch ( self.interactteam )
    {
        case "none":
            return 0;
        case "any":
            return 1;
        case "friendly":
            if ( var_0 == self.ownerteam )
                return 1;
            else
                return 0;
        case "enemy":
            if ( var_0 != self.ownerteam )
                return 1;
            else
                return 0;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_gameobjects::proxtriggerlos ---
proxtriggerlos( var_0 )
{
    if ( !isdefined( self.requireslos ) )
        return 1;

    var_1 = var_0 geteye();
    var_2 = self.trigger.origin + ( 0.0, 0.0, 32.0 );
    var_3 = bullettrace( var_1, var_2, 0, undefined );
    return var_3["fraction"] == 1;
}

// --- maps/mp/gametypes/_gameobjects::setclaimteam ---
setclaimteam( var_0 )
{
    if ( self.claimteam == "none" && gettime() - self.lastclaimtime > 1000 )
        self.curprogress = 0;
    else if ( var_0 != "none" && var_0 != self.lastclaimteam )
        self.curprogress = 0;

    self.lastclaimteam = self.claimteam;
    self.lastclaimtime = gettime();
    self.claimteam = var_0;
    updateuserate();
}

// --- maps/mp/gametypes/_gameobjects::updateuserate ---
updateuserate()
{
    var_0 = self.numtouching[self.claimteam];
    var_1 = 0;
    var_2 = 0;

    if ( self.claimteam != "axis" )
        var_1 += self.numtouching["axis"];

    if ( self.claimteam != "allies" )
        var_1 += self.numtouching["allies"];

    foreach ( var_4 in self.touchlist[self.claimteam] )
    {
        if ( var_4.player.pers["team"] != self.claimteam )
            continue;

        if ( var_4.player.objectivescaler == 1 )
            continue;

        var_0 *= var_4.player.objectivescaler;
        var_2 = var_4.player.objectivescaler;
    }

    self.userate = 0;

    if ( var_0 && !var_1 )
        self.userate = min( var_0, 4 );

    if ( isdefined( self.isarena ) && self.isarena && var_2 != 0 )
        self.userate = 1 * var_2;
    else if ( isdefined( self.isarena ) && self.isarena )
        self.userate = 1;
}

// --- maps/mp/gametypes/_gameobjects::getrelativeteam ---
getrelativeteam( var_0 )
{
    if ( var_0 == self.ownerteam )
        return "friendly";
    else
        return "enemy";
}

// --- maps/mp/gametypes/_gameobjects::triggertouchthink ---
triggertouchthink( var_0 )
{
    var_1 = self.pers["team"];
    var_0.numtouching[var_1]++;
    var_2 = self.guid;
    var_3 = spawnstruct();
    var_3.player = self;
    var_3.starttime = gettime();
    var_0.touchlist[var_1][var_2] = var_3;

    if ( !isdefined( var_0.nousebar ) )
        var_0.nousebar = 0;

    self.touchtriggers[var_0.entnum] = var_0.trigger;
    var_0 updateuserate();

    while ( maps\mp\_utility::isreallyalive( self ) && isdefined( var_0.trigger ) && self istouching( var_0.trigger ) && !level.gameended && var_0.usetime )
    {
        updateproxbar( var_0, 0 );
        wait 0.05;
    }

    if ( isdefined( self ) )
    {
        updateproxbar( var_0, 1 );
        self.touchtriggers[var_0.entnum] = undefined;
    }

    if ( level.gameended )
        return;

    var_0.touchlist[var_1][var_2] = undefined;
    var_0.numtouching[var_1]--;
    var_0 updateuserate();
}

// --- maps/mp/gametypes/_gameobjects::updateproxbar ---
updateproxbar( var_0, var_1 )
{
    if ( var_1 || !var_0 caninteractwith( self.pers["team"] ) || self.pers["team"] != var_0.claimteam || var_0.nousebar )
    {
        if ( isdefined( self.proxbar ) )
            self.proxbar maps\mp\gametypes\_hud_util::hideelem();

        if ( isdefined( self.proxbartext ) )
            self.proxbartext maps\mp\gametypes\_hud_util::hideelem();

        return;
    }

    if ( !isdefined( self.proxbar ) )
    {
        self.proxbar = maps\mp\gametypes\_hud_util::createprimaryprogressbar();
        self.proxbar.lastuserate = -1;
        self.proxbar.lasthostmigrationstate = 0;
    }

    if ( self.proxbar.hidden )
    {
        self.proxbar maps\mp\gametypes\_hud_util::showelem();
        self.proxbar.lastuserate = -1;
        self.proxbar.lasthostmigrationstate = 0;
    }

    if ( !isdefined( self.proxbartext ) )
    {
        self.proxbartext = maps\mp\gametypes\_hud_util::createprimaryprogressbartext();
        var_2 = var_0 getrelativeteam( self.pers["team"] );

        if ( isdefined( var_0.teamusetexts[var_2] ) )
            self.proxbartext settext( var_0.teamusetexts[var_2] );
        else
            self.proxbartext settext( var_0.usetext );
    }

    if ( self.proxbartext.hidden )
    {
        self.proxbartext maps\mp\gametypes\_hud_util::showelem();
        var_2 = var_0 getrelativeteam( self.pers["team"] );

        if ( isdefined( var_0.teamusetexts[var_2] ) )
            self.proxbartext settext( var_0.teamusetexts[var_2] );
        else
            self.proxbartext settext( var_0.usetext );
    }

    if ( self.proxbar.lastuserate != var_0.userate || self.proxbar.lasthostmigrationstate != isdefined( level.hostmigrationtimer ) )
    {
        if ( var_0.curprogress > var_0.usetime )
            var_0.curprogress = var_0.usetime;

        var_3 = var_0.curprogress / var_0.usetime;
        var_4 = 1000 / var_0.usetime * var_0.userate;

        if ( isdefined( level.hostmigrationtimer ) )
            var_4 = 0;

        self.proxbar maps\mp\gametypes\_hud_util::updatebar( var_3, var_4 );
        self.proxbar.lastuserate = var_0.userate;
        self.proxbar.lasthostmigrationstate = isdefined( level.hostmigrationtimer );
    }
}

// --- maps/mp/_utility::isusingremote ---
isusingremote()
{
    return isdefined( self.usingremote );
}

// --- maps/mp/gametypes/_gameobjects::getearliestclaimplayer ---
getearliestclaimplayer()
{
    var_0 = self.claimteam;

    if ( maps\mp\_utility::isreallyalive( self.claimplayer ) )
        var_1 = self.claimplayer;
    else
        var_1 = undefined;

    if ( self.touchlist[var_0].size > 0 )
    {
        var_2 = undefined;
        var_3 = getarraykeys( self.touchlist[var_0] );

        for ( var_4 = 0; var_4 < var_3.size; var_4++ )
        {
            var_5 = self.touchlist[var_0][var_3[var_4]];

            if ( maps\mp\_utility::isreallyalive( var_5.player ) && ( !isdefined( var_2 ) || var_5.starttime < var_2 ) )
            {
                var_1 = var_5.player;
                var_2 = var_5.starttime;
            }
        }
    }

    return var_1;
}

// --- maps/mp/gametypes/_gameobjects::getclaimteam ---
getclaimteam()
{
    return self.claimteam;
}

// --- maps/mp/gametypes/_gameobjects::useobjectusethink ---
useobjectusethink()
{
    level endon( "game_ended" );
    self endon( "deleted" );

    for (;;)
    {
        self.trigger waittill( "trigger", var_0 );

        if ( !maps\mp\_utility::isreallyalive( var_0 ) )
            continue;

        if ( !caninteractwith( var_0.pers["team"] ) )
            continue;

        if ( !var_0 isonground() )
            continue;

        if ( !var_0 maps\mp\_utility::isjuggernaut() && maps\mp\_utility::iskillstreakweapon( var_0 getcurrentweapon() ) )
            continue;

        if ( isdefined( self.keyobject ) && ( !isdefined( var_0.carryobject ) || var_0.carryobject != self.keyobject ) )
        {
            if ( isdefined( self.oncantuse ) )
                self [[ self.oncantuse ]]( var_0 );

            continue;
        }

        if ( !var_0 common_scripts\utility::isweaponenabled() )
            continue;

        var_1 = 1;

        if ( self.usetime > 0 )
        {
            if ( isdefined( self.onbeginuse ) )
                self [[ self.onbeginuse ]]( var_0 );

            if ( !isdefined( self.keyobject ) )
                thread cantusehintthink();

            var_2 = var_0.pers["team"];
            var_1 = useholdthink( var_0 );
            self notify( "finished_use" );

            if ( isdefined( self.onenduse ) )
                self [[ self.onenduse ]]( var_2, var_0, var_1 );
        }

        if ( !var_1 )
            continue;

        if ( isdefined( self.onuse ) )
            self [[ self.onuse ]]( var_0 );
    }
}

// --- maps/mp/gametypes/_gameobjects::cantusehintthink ---
cantusehintthink()
{
    level endon( "game_ended" );
    self endon( "deleted" );
    self endon( "finished_use" );

    for (;;)
    {
        self.trigger waittill( "trigger", var_0 );

        if ( !maps\mp\_utility::isreallyalive( var_0 ) )
            continue;

        if ( !caninteractwith( var_0.pers["team"] ) )
            continue;

        if ( isdefined( self.oncantuse ) )
            self [[ self.oncantuse ]]( var_0 );
    }
}

// --- maps/mp/gametypes/_gameobjects::useholdthink ---
useholdthink( var_0 )
{
    var_0 notify( "use_hold" );
    var_0 playerlinkto( self.trigger );
    var_0 playerlinkedoffsetenable();
    var_0 clientclaimtrigger( self.trigger );
    var_0.claimtrigger = self.trigger;
    var_1 = self.useweapon;
    var_2 = var_0 getcurrentweapon();

    if ( isdefined( var_1 ) )
    {
        if ( var_2 == var_1 )
            var_2 = var_0.lastnonuseweapon;

        var_0.lastnonuseweapon = var_2;
        var_0 maps\mp\_utility::_giveweapon( var_1 );
        var_0 setweaponammostock( var_1, 0 );
        var_0 setweaponammoclip( var_1, 0 );
        var_0 switchtoweapon( var_1 );
        var_0 thread attachusemodel();
    }
    else
        var_0 common_scripts\utility::_disableweapon();

    self.curprogress = 0;
    self.inuse = 1;
    self.userate = 0;
    var_0 thread personalusebar( self );
    var_3 = useholdthinkloop( var_0, var_2 );

    if ( isdefined( var_0 ) )
    {
        var_0 detachusemodels();
        var_0 notify( "done_using" );
    }

    if ( isdefined( var_1 ) && isdefined( var_0 ) )
        var_0 thread takeuseweapon( var_1 );

    if ( isdefined( var_3 ) && var_3 )
        return 1;

    if ( isdefined( var_0 ) )
    {
        var_0.claimtrigger = undefined;

        if ( isdefined( var_1 ) )
        {
            if ( var_2 != "none" )
                var_0 switchtoweapon( var_2 );
            else
                var_0 takeweapon( var_1 );
        }
        else
            var_0 common_scripts\utility::_enableweapon();

        var_0 unlink();

        if ( !maps\mp\_utility::isreallyalive( var_0 ) )
            var_0.killedinuse = 1;
    }

    self.inuse = 0;
    self.trigger releaseclaimedtrigger();
    return 0;
}

// --- maps/mp/gametypes/_gameobjects::attachusemodel ---
attachusemodel()
{
    self endon( "death" );
    self endon( "disconnect" );
    self endon( "done_using" );
    wait 1.3;
    self attach( "prop_suitcase_bomb", "tag_inhand", 1 );
    self.attachedusemodel = "prop_suitcase_bomb";
}

// --- maps/mp/gametypes/_gameobjects::personalusebar ---
personalusebar( var_0 )
{
    self endon( "disconnect" );
    var_1 = maps\mp\gametypes\_hud_util::createprimaryprogressbar();
    var_2 = maps\mp\gametypes\_hud_util::createprimaryprogressbartext();
    var_2 settext( var_0.usetext );
    var_3 = -1;
    var_4 = isdefined( level.hostmigrationtimer );

    while ( maps\mp\_utility::isreallyalive( self ) && var_0.inuse && !level.gameended )
    {
        if ( var_3 != var_0.userate || var_4 != isdefined( level.hostmigrationtimer ) )
        {
            if ( var_0.curprogress > var_0.usetime )
                var_0.curprogress = var_0.usetime;

            var_5 = var_0.curprogress / var_0.usetime;
            var_6 = 1000 / var_0.usetime * var_0.userate;

            if ( isdefined( level.hostmigrationtimer ) )
                var_6 = 0;

            var_1 maps\mp\gametypes\_hud_util::updatebar( var_5, var_6 );

            if ( !var_0.userate )
            {
                var_1 maps\mp\gametypes\_hud_util::hideelem();
                var_2 maps\mp\gametypes\_hud_util::hideelem();
            }
            else
            {
                var_1 maps\mp\gametypes\_hud_util::showelem();
                var_2 maps\mp\gametypes\_hud_util::showelem();
            }
        }

        var_3 = var_0.userate;
        var_4 = isdefined( level.hostmigrationtimer );
        wait 0.05;
    }

    var_1 maps\mp\gametypes\_hud_util::destroyelem();
    var_2 maps\mp\gametypes\_hud_util::destroyelem();
}

// --- maps/mp/gametypes/_gameobjects::useholdthinkloop ---
useholdthinkloop( var_0, var_1 )
{
    level endon( "game_ended" );
    self endon( "disabled" );
    var_2 = self.useweapon;
    var_3 = 1;
    var_4 = 0;
    var_5 = 1.5;

    while ( maps\mp\_utility::isreallyalive( var_0 ) && var_0 istouching( self.trigger ) && var_0 usebuttonpressed() && !isdefined( var_0.throwinggrenade ) && !var_0 meleebuttonpressed() && self.curprogress < self.usetime && ( self.userate || var_3 ) && !( var_3 && var_4 > var_5 ) )
    {
        var_4 += 0.05;

        if ( !isdefined( var_2 ) || var_0 getcurrentweapon() == var_2 )
        {
            self.curprogress += 50 * self.userate;
            self.userate = 1 * var_0.objectivescaler;
            var_3 = 0;
        }
        else
            self.userate = 0;

        if ( self.curprogress >= self.usetime )
        {
            self.inuse = 0;
            var_0 clientreleasetrigger( self.trigger );
            var_0.claimtrigger = undefined;

            if ( isdefined( var_2 ) )
            {
                var_0 setweaponammostock( var_2, 1 );
                var_0 setweaponammoclip( var_2, 1 );

                if ( var_1 != "none" )
                    var_0 switchtoweapon( var_1 );
                else
                    var_0 takeweapon( var_2 );
            }
            else
                var_0 common_scripts\utility::_enableweapon();

            var_0 unlink();
            return maps\mp\_utility::isreallyalive( var_0 );
        }

        wait 0.05;
        maps\mp\gametypes\_hostmigration::waittillhostmigrationdone();
    }

    return 0;
}

// --- maps/mp/gametypes/_gameobjects::detachusemodels ---
detachusemodels()
{
    if ( isdefined( self.attachedusemodel ) )
    {
        self detach( self.attachedusemodel, "tag_inhand" );
        self.attachedusemodel = undefined;
    }
}

// --- maps/mp/gametypes/_gameobjects::takeuseweapon ---
takeuseweapon( var_0 )
{
    self endon( "use_hold" );
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    while ( self getcurrentweapon() == var_0 && !isdefined( self.throwinggrenade ) )
        wait 0.05;

    self takeweapon( var_0 );
}

// --- common_scripts/utility::_disableweapon ---
_disableweapon()
{
    self.disabledweapon++;
    self disableweapons();
}

// --- common_scripts/utility::isweaponenabled ---
isweaponenabled()
{
    return !self.disabledweapon;
}

// --- maps/mp/gametypes/_objpoints::createteamobjpoint ---
createteamobjpoint( var_0, var_1, var_2, var_3, var_4, var_5 )
{
    var_6 = getobjpointbyname( var_0 );

    if ( isdefined( var_6 ) )
        deleteobjpoint( var_6 );

    if ( !isdefined( var_3 ) )
        var_3 = "objpoint_default";

    if ( !isdefined( var_5 ) )
        var_5 = 1.0;

    if ( var_2 != "all" )
        var_6 = newteamhudelem( var_2 );
    else
        var_6 = newhudelem();

    var_6.name = var_0;
    var_6.x = var_1[0];
    var_6.y = var_1[1];
    var_6.z = var_1[2];
    var_6.team = var_2;
    var_6.isflashing = 0;
    var_6.isshown = 1;
    var_6 setshader( var_3, level.objpointsize, level.objpointsize );
    var_6 setwaypoint( 1, 0 );

    if ( isdefined( var_4 ) )
        var_6.alpha = var_4;
    else
        var_6.alpha = level.objpoint_alpha_default;

    var_6.basealpha = var_6.alpha;
    var_6.index = level.objpointnames.size;
    level.objpoints[var_0] = var_6;
    level.objpointnames[level.objpointnames.size] = var_0;
    return var_6;
}

// --- maps/mp/gametypes/_objpoints::deleteobjpoint ---
deleteobjpoint( var_0 )
{
    if ( level.objpoints.size == 1 )
    {
        level.objpoints = [];
        level.objpointnames = [];
        var_0 destroy();
        return;
    }

    var_1 = var_0.index;
    var_2 = level.objpointnames.size - 1;
    var_3 = getobjpointbyindex( var_2 );
    level.objpointnames[var_1] = var_3.name;
    var_3.index = var_1;
    level.objpointnames[var_2] = undefined;
    level.objpoints[var_0.name] = undefined;
    var_0 destroy();
}

// --- maps/mp/gametypes/_objpoints::getobjpointbyindex ---
getobjpointbyindex( var_0 )
{
    if ( isdefined( level.objpointnames[var_0] ) )
        return level.objpoints[level.objpointnames[var_0]];
    else
        return undefined;
}

// --- maps/mp/_utility::teamplayercardsplash ---
teamplayercardsplash( var_0, var_1, var_2 )
{
    if ( level.hardcoremode )
        return;

    foreach ( var_4 in level.players )
    {
        if ( isdefined( var_2 ) && var_4.team != var_2 )
            continue;

        var_4 thread maps\mp\gametypes\_hud_message::playercardsplashnotify( var_0, var_1 );
    }
}

// --- maps/mp/gametypes/_hud_message::playercardsplashnotify ---
playercardsplashnotify( var_0, var_1, var_2 )
{
    self endon( "disconnect" );
    waittillframeend;

    if ( level.gameended )
        return;

    var_3 = spawnstruct();
    var_3.name = var_0;
    var_3.optionalnumber = var_2;
    var_3.sound = tablelookup( "mp/splashTable.csv", 0, var_3.name, 9 );
    var_3.playercardplayer = var_1;
    var_3.slot = 1;
    thread actionnotify( var_3 );
}

// --- maps/mp/gametypes/dom::getflagteam ---
getflagteam()
{
    return self.useobj maps\mp\gametypes\_gameobjects::getownerteam();
}

// --- maps/mp/killstreaks/_killstreaks::issupportkillstreak ---
issupportkillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "emp":
        case "triple_uav":
        case "counter_uav":
        case "stealth_airstrike":
        case "airdrop_trap":
        case "escort_airdrop":
        case "deployable_vest":
        case "remote_mg_turret":
        case "airdrop_juggernaut_recon":
        case "uav_support":
        case "remote_uav":
        case "sam_turret":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/sd::removebombcarrierclass ---
removebombcarrierclass()
{
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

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

    self.pers["gamemodeLoadout"] = undefined;
    var_0 = spawn( "script_model", self.origin );
    var_0.angles = self.angles;
    var_0.playerspawnpos = self.origin;
    var_0.notti = 1;
    self.setspawnpoint = var_0;
    self notify( "faux_spawn" );
    self.faux_spawn_stance = self getstance();
    thread maps\mp\gametypes\_playerlogic::spawnplayer( 1 );
}

// --- maps/mp/gametypes/_playerlogic::spawnplayer ---
spawnplayer( var_0 )
{
    self endon( "disconnect" );
    self endon( "joined_spectators" );
    self notify( "spawned" );
    self notify( "end_respawn" );

    if ( !isdefined( var_0 ) )
        var_0 = 0;

    if ( isdefined( self.setspawnpoint ) && ( isdefined( self.setspawnpoint.notti ) || tivalidationcheck() ) )
    {
        var_1 = self.setspawnpoint;

        if ( !isdefined( self.setspawnpoint.notti ) )
        {
            self playlocalsound( "tactical_spawn" );

            if ( level.teambased )
                self playsoundtoteam( "tactical_spawn", level.otherteam[self.team] );
            else
                self playsound( "tactical_spawn" );
        }

        foreach ( var_3 in level.ugvs )
        {
            if ( distancesquared( var_3.origin, var_1.playerspawnpos ) < 1024 )
                var_3 notify( "damage", 5000, var_3.owner, ( 0.0, 0.0, 0.0 ), ( 0.0, 0.0, 0.0 ), "MOD_EXPLOSIVE", "", "", "", undefined, "killstreak_emp_mp" );
        }

        var_5 = self.setspawnpoint.playerspawnpos;
        var_6 = self.setspawnpoint.angles;

        if ( isdefined( self.setspawnpoint.enemytrigger ) )
            self.setspawnpoint.enemytrigger delete();

        self.setspawnpoint delete();
        var_1 = undefined;
    }
    else
    {
        var_1 = self [[ level.getspawnpoint ]]();
        var_5 = var_1.origin;
        var_6 = var_1.angles;
    }

    setspawnvariables();
    var_7 = self.hasspawned;
    self.fauxdead = undefined;

    if ( !var_0 )
    {
        self.killsthislife = [];
        updatesessionstate( "playing", "" );
        maps\mp\_utility::clearkillcamstate();
        self.cancelkillcam = 1;
        self openmenu( "killedby_card_hide" );
        self.maxhealth = maps\mp\gametypes\_tweakables::gettweakablevalue( "player", "maxhealth" );
        self.health = self.maxhealth;
        self.friendlydamage = undefined;
        self.hasspawned = 1;
        self.spawntime = gettime();
        self.wasti = !isdefined( var_1 );
        self.afk = 0;
        self.damagedplayers = [];
        self.killstreakscaler = 1;
        self.xpscaler = 1;
        self.objectivescaler = 1;
        self.clampedhealth = undefined;
        self.shielddamage = 0;
        self.shieldbullethits = 0;
        self.recentshieldxp = 0;
    }

    self.movespeedscaler = 1;
    self.inlaststand = 0;
    self.laststand = undefined;
    self.infinalstand = undefined;
    self.inc4death = undefined;
    self.disabledweapon = 0;
    self.disabledweaponswitch = 0;
    self.disabledoffhandweapons = 0;
    common_scripts\utility::resetusability();

    if ( !var_0 )
    {
        self.avoidkillstreakonspawntimer = 5.0;

        if ( self.pers["lives"] == maps\mp\_utility::getgametypenumlives() )
            addtolivescount();

        if ( self.pers["lives"] )
            self.pers["lives"]--;

        addtoalivecount();

        if ( !var_7 || maps\mp\_utility::gamehasstarted() || maps\mp\_utility::gamehasstarted() && level.ingraceperiod && self.hasdonecombat )
            removefromlivescount();

        if ( !self.wasaliveatmatchstart )
        {
            var_8 = 20;

            if ( maps\mp\_utility::gettimelimit() > 0 && var_8 < maps\mp\_utility::gettimelimit() * 60 / 4 )
                var_8 = maps\mp\_utility::gettimelimit() * 60 / 4;

            if ( level.ingraceperiod || maps\mp\_utility::gettimepassed() < var_8 * 1000 )
                self.wasaliveatmatchstart = 1;
        }
    }

    self setclientdvar( "cg_thirdPerson", "0" );
    self setdepthoffield( 0, 0, 512, 512, 4, 0 );
    self setclientdvar( "cg_fov", "65" );

    if ( isdefined( var_1 ) )
    {
        maps\mp\gametypes\_spawnlogic::finalizespawnpointchoice( var_1 );
        var_5 = getspawnorigin( var_1 );
        var_6 = var_1.angles;
    }
    else
        self.lastspawntime = gettime();

    self.spawnpos = var_5;
    self spawn( var_5, var_6 );

    if ( var_0 && isdefined( self.faux_spawn_stance ) )
    {
        self setstance( self.faux_spawn_stance );
        self.faux_spawn_stance = undefined;
    }

    [[ level.onspawnplayer ]]();

    if ( isdefined( var_1 ) )
        checkpredictedspawnpointcorrectness( var_1.origin );

    if ( !var_0 )
        maps\mp\gametypes\_missions::playerspawned();

    maps\mp\gametypes\_class::setclass( self.class );
    maps\mp\gametypes\_class::giveloadout( self.team, self.class );

    if ( getdvarint( "camera_thirdPerson" ) )
        maps\mp\_utility::setthirdpersondof( 1 );

    if ( !maps\mp\_utility::gameflag( "prematch_done" ) )
        maps\mp\_utility::freezecontrolswrapper( 1 );
    else
        maps\mp\_utility::freezecontrolswrapper( 0 );

    if ( !maps\mp\_utility::gameflag( "prematch_done" ) || !var_7 && game["state"] == "playing" )
    {
        self setclientdvar( "scr_objectiveText", maps\mp\_utility::getobjectivehinttext( self.pers["team"] ) );
        var_9 = self.pers["team"];

        if ( game["status"] == "overtime" )
            thread maps\mp\gametypes\_hud_message::oldnotifymessage( game["strings"]["overtime"], game["strings"]["overtime_hint"], undefined, ( 1.0, 0.0, 0.0 ), "mp_last_stand" );
        else if ( maps\mp\_utility::getintproperty( "useRelativeTeamColors", 0 ) )
            thread maps\mp\gametypes\_hud_message::oldnotifymessage( game["strings"][var_9 + "_name"], undefined, game["icons"][var_9] + "_blue", game["colors"]["blue"] );
        else
            thread maps\mp\gametypes\_hud_message::oldnotifymessage( game["strings"][var_9 + "_name"], undefined, game["icons"][var_9], game["colors"][var_9] );

        thread showspawnnotifies();
    }

    if ( maps\mp\_utility::getintproperty( "scr_showperksonspawn", 1 ) == 1 && game["state"] != "postgame" )
    {
        self openmenu( "perk_display" );
        thread hideperksaftertime( 4.0 );
        thread hideperksondeath();
    }

    waittillframeend;
    self.spawningafterremotedeath = undefined;
    self notify( "spawned_player" );
    level notify( "player_spawned", self );

    if ( game["state"] == "postgame" )
        maps\mp\gametypes\_gamelogic::freezeplayerforroundend();
}

// --- maps/mp/gametypes/_playerlogic::tivalidationcheck ---
tivalidationcheck()
{
    if ( !isdefined( self.setspawnpoint ) )
        return 0;

    var_0 = getentarray( "care_package", "targetname" );

    foreach ( var_2 in var_0 )
    {
        if ( distance( var_2.origin, self.setspawnpoint.playerspawnpos ) > 64 )
            continue;

        if ( isdefined( var_2.owner ) )
            maps\mp\gametypes\_hud_message::playercardsplashnotify( "destroyed_insertion", var_2.owner );

        maps\mp\perks\_perkfunctions::deleteti( self.setspawnpoint );
        return 0;
    }

    return 1;
}

// --- maps/mp/perks/_perkfunctions::deleteti ---
deleteti( var_0 )
{
    if ( isdefined( var_0.enemytrigger ) )
        var_0.enemytrigger delete();

    var_1 = var_0.origin;
    var_2 = var_0.angles;
    var_0 delete();
    var_3 = spawn( "script_model", var_1 );
    var_3.angles = var_2;
    var_3 setmodel( level.precachemodel["friendly"] );
    var_3 setcontents( 0 );
    thread dummyglowstickdelete( var_3 );
}

// --- maps/mp/perks/_perkfunctions::dummyglowstickdelete ---
dummyglowstickdelete( var_0 )
{
    wait 2.5;
    var_0 delete();
}

// --- maps/mp/gametypes/_playerlogic::updatesessionstate ---
updatesessionstate( var_0, var_1 )
{
    self.sessionstate = var_0;
    self.statusicon = var_1;
}

// --- maps/mp/gametypes/_playerlogic::addtolivescount ---
addtolivescount()
{
    level.livescount[self.team] += self.pers["lives"];
}

// --- maps/mp/gametypes/_playerlogic::addtoalivecount ---
addtoalivecount()
{
    level.alivecount[self.team]++;
    level.hasspawned[self.team]++;

    if ( level.alivecount["allies"] + level.alivecount["axis"] > level.maxplayercount )
        level.maxplayercount = level.alivecount["allies"] + level.alivecount["axis"];
}

// --- maps/mp/gametypes/_playerlogic::removefromlivescount ---
removefromlivescount()
{
    level.livescount[self.team]--;
    level.livescount[self.team] = int( max( 0, level.livescount[self.team] ) );
}

// --- maps/mp/gametypes/_playerlogic::getspawnorigin ---
getspawnorigin( var_0 )
{
    if ( !positionwouldtelefrag( var_0.origin ) )
        return var_0.origin;

    if ( !isdefined( var_0.alternates ) )
        return var_0.origin;

    foreach ( var_2 in var_0.alternates )
    {
        if ( !positionwouldtelefrag( var_2 ) )
            return var_2;
    }

    return var_0.origin;
}

// --- maps/mp/gametypes/_playerlogic::showspawnnotifies ---
showspawnnotifies()
{
    if ( isdefined( game["defcon"] ) )
        thread maps\mp\gametypes\_hud_message::defconsplashnotify( game["defcon"], 0 );

    if ( maps\mp\_utility::isrested() )
        thread maps\mp\gametypes\_hud_message::splashnotify( "rested" );
}

// --- maps/mp/gametypes/_hud_message::defconsplashnotify ---
defconsplashnotify( var_0, var_1 )
{

}

// --- maps/mp/_utility::isrested ---
isrested()
{
    if ( !rankingenabled() )
        return 0;

    return self getplayerdata( "restXPGoal" ) > self getplayerdata( "experience" );
}

// --- maps/mp/gametypes/_playerlogic::hideperksaftertime ---
hideperksaftertime( var_0 )
{
    self endon( "disconnect" );
    self endon( "perks_hidden" );
    wait(var_0);
    self openmenu( "perk_hide" );
    self notify( "perks_hidden" );
}

// --- maps/mp/gametypes/_playerlogic::hideperksondeath ---
hideperksondeath()
{
    self endon( "disconnect" );
    self endon( "perks_hidden" );
    self waittill( "death" );
    self openmenu( "perk_hide" );
    self notify( "perks_hidden" );
}

// --- maps/mp/gametypes/_tweakables::gettweakablevalue ---
gettweakablevalue( var_0, var_1 )
{
    switch ( var_0 )
    {
        case "rule":
            var_2 = level.rules[var_1].value;
            break;
        case "game":
            var_2 = level.gametweaks[var_1].value;
            break;
        case "team":
            var_2 = level.teamtweaks[var_1].value;
            break;
        case "player":
            var_2 = level.playertweaks[var_1].value;
            break;
        case "class":
            var_2 = level.classtweaks[var_1].value;
            break;
        case "weapon":
            var_2 = level.weapontweaks[var_1].value;
            break;
        case "hardpoint":
            var_2 = level.hardpointtweaks[var_1].value;
            break;
        case "hud":
            var_2 = level.hudtweaks[var_1].value;
            break;
        default:
            var_2 = undefined;
            break;
    }

    return var_2;
}

// --- maps/mp/_utility::gamehasstarted ---
gamehasstarted()
{
    if ( level.teambased )
        return level.hasspawned["axis"] && level.hasspawned["allies"];
    else
        return level.maxplayercount > 1;
}

// --- maps/mp/gametypes/_spawnlogic::finalizespawnpointchoice ---
finalizespawnpointchoice( var_0 )
{
    var_1 = gettime();
    self.lastspawnpoint = var_0;
    self.lastspawntime = var_1;
    var_0.lastspawnedplayer = self;
    var_0.lastspawntime = var_1;
}

// --- maps/mp/gametypes/_missions::playerspawned ---
playerspawned()
{
    self.brinkofdeathkillstreak = 0;
    self.healthregenerationstreak = 0;
    self.pers["MGStreak"] = 0;
}

// --- maps/mp/gametypes/_class::giveloadout ---
giveloadout( var_0, var_1, var_2, var_3 )
{
    self takeallweapons();
    self.changingweapon = undefined;
    var_4 = "none";

    if ( !isdefined( var_3 ) )
        var_3 = 1;

    var_5 = 0;
    self.specialty = [];

    if ( !isdefined( var_2 ) )
        var_2 = 1;

    var_6 = undefined;
    var_7 = 0;
    var_8 = undefined;
    var_9 = undefined;
    var_10 = undefined;

    if ( issubstr( var_1, "axis" ) )
        var_4 = "axis";
    else if ( issubstr( var_1, "allies" ) )
        var_4 = "allies";

    var_11 = [];

    if ( isdefined( self.pers["copyCatLoadout"] ) && self.pers["copyCatLoadout"]["inUse"] && var_2 )
    {
        setclass( "copycat" );
        self.class_num = getclassindex( "copycat" );
        var_11 = self.pers["copyCatLoadout"];
        var_12 = var_11["loadoutPrimary"];
        var_13 = var_11["loadoutPrimaryAttachment"];
        var_14 = var_11["loadoutPrimaryAttachment2"];
        var_15 = var_11["loadoutPrimaryBuff"];
        var_16 = var_11["loadoutPrimaryCamo"];
        var_17 = var_11["loadoutPrimaryReticle"];
        var_18 = var_11["loadoutSecondary"];
        var_19 = var_11["loadoutSecondaryAttachment"];
        var_20 = var_11["loadoutSecondaryAttachment2"];
        var_21 = var_11["loadoutSecondaryBuff"];
        var_22 = var_11["loadoutSecondaryCamo"];
        var_23 = var_11["loadoutSecondaryReticle"];
        var_24 = var_11["loadoutEquipment"];
        var_25 = var_11["loadoutPerk1"];
        var_26 = var_11["loadoutPerk2"];
        var_27 = var_11["loadoutPerk3"];
        var_28 = var_11["loadoutStreakType"];
        var_29 = var_11["loadoutOffhand"];
        var_30 = var_11["loadoutDeathstreak"];
        var_31 = var_11["loadoutAmmoType"];
    }
    else if ( var_4 != "none" )
    {
        var_32 = getclassindex( var_1 );
        var_14 = "none";
        var_20 = "none";
        var_12 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 0, "weapon" );
        var_13 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 0, "attachment", 0 );
        var_14 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 0, "attachment", 1 );
        var_15 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 0, "buff" );
        var_16 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 0, "camo" );
        var_17 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 0, "reticle" );
        var_18 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 1, "weapon" );
        var_19 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 1, "attachment", 0 );
        var_20 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 1, "attachment", 1 );
        var_21 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 1, "buff" );
        var_22 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 1, "camo" );
        var_23 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "weaponSetups", 1, "reticle" );

        if ( var_12 == "throwingknife" && var_18 != "none" )
        {
            var_12 = var_18;
            var_13 = var_19;
            var_14 = var_20;
            var_15 = var_21;
            var_16 = var_22;
            var_17 = var_23;
            var_18 = "none";
            var_19 = "none";
            var_20 = "none";
            var_21 = "specialty_null";
            var_22 = "none";
            var_23 = "none";
        }
        else if ( var_12 == "throwingknife" && var_18 == "none" )
        {
            var_7 = 1;
            var_12 = "iw5_usp45";
            var_13 = "tactical";
        }

        var_24 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "perks", 0 );
        var_25 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "perks", 1 );
        var_26 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "perks", 2 );
        var_27 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "perks", 3 );

        if ( var_18 != "none" && !isvalidsecondary( var_18, var_26, var_27, 0 ) )
            var_18 = table_getweapon( level.classtablename, 10, 1 );

        var_28 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "perks", 5 );
        var_8 = recipe_getkillstreak( var_4, var_32, var_28, 0 );
        var_9 = recipe_getkillstreak( var_4, var_32, var_28, 1 );
        var_10 = recipe_getkillstreak( var_4, var_32, var_28, 2 );
        var_29 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "perks", 6 );

        if ( var_29 == "specialty_null" )
            var_29 = "none";

        var_30 = getmatchrulesdata( "defaultClasses", var_4, var_32, "class", "deathstreak" );

        if ( getmatchrulesdata( "defaultClasses", var_4, var_32, "juggernaut" ) )
        {
            self.isjuggernaut = 1;
            thread maps\mp\_utility::recipeclassapplyjuggernaut();
        }
    }
    else if ( issubstr( var_1, "custom" ) )
    {
        var_33 = getclassindex( var_1 );
        self.class_num = var_33;
        var_12 = cac_getweapon( var_33, 0 );
        var_13 = cac_getweaponattachment( var_33, 0 );
        var_14 = cac_getweaponattachmenttwo( var_33, 0 );
        var_15 = cac_getweaponbuff( var_33, 0 );
        var_16 = cac_getweaponcamo( var_33, 0 );
        var_17 = cac_getweaponreticle( var_33, 0 );
        var_18 = cac_getweapon( var_33, 1 );
        var_19 = cac_getweaponattachment( var_33, 1 );
        var_20 = cac_getweaponattachmenttwo( var_33, 1 );
        var_21 = cac_getweaponbuff( var_33, 1 );
        var_22 = cac_getweaponcamo( var_33, 1 );
        var_23 = cac_getweaponreticle( var_33, 1 );
        var_24 = cac_getperk( var_33, 0 );
        var_25 = cac_getperk( var_33, 1 );
        var_26 = cac_getperk( var_33, 2 );
        var_27 = cac_getperk( var_33, 3 );
        var_28 = cac_getperk( var_33, 5 );
        var_29 = cac_getoffhand( var_33 );
        var_30 = cac_getdeathstreak( var_33 );
    }
    else if ( var_1 == "gamemode" )
    {
        var_34 = self.pers["gamemodeLoadout"];
        var_12 = var_34["loadoutPrimary"];
        var_13 = var_34["loadoutPrimaryAttachment"];
        var_14 = var_34["loadoutPrimaryAttachment2"];
        var_15 = var_34["loadoutPrimaryBuff"];
        var_16 = var_34["loadoutPrimaryCamo"];
        var_17 = var_34["loadoutPrimaryReticle"];
        var_18 = var_34["loadoutSecondary"];
        var_19 = var_34["loadoutSecondaryAttachment"];
        var_20 = var_34["loadoutSecondaryAttachment2"];
        var_21 = var_34["loadoutSecondaryBuff"];
        var_22 = var_34["loadoutSecondaryCamo"];
        var_23 = var_34["loadoutSecondaryReticle"];

        if ( var_12 == "throwingknife" && var_18 != "none" )
        {
            var_12 = var_18;
            var_13 = var_19;
            var_14 = var_20;
            var_15 = var_21;
            var_16 = var_22;
            var_17 = var_23;
            var_18 = "none";
            var_19 = "none";
            var_20 = "none";
            var_21 = "specialty_null";
            var_22 = "none";
            var_23 = "none";
        }
        else if ( var_12 == "throwingknife" && var_18 == "none" )
        {
            var_7 = 1;
            var_12 = "iw5_usp45";
            var_13 = "tactical";
        }

        var_24 = var_34["loadoutEquipment"];
        var_29 = var_34["loadoutOffhand"];

        if ( var_29 == "specialty_null" )
            var_29 = "none";

        var_25 = var_34["loadoutPerk1"];
        var_26 = var_34["loadoutPerk2"];
        var_27 = var_34["loadoutPerk3"];

        if ( var_18 != "none" && !isvalidsecondary( var_18, var_26, var_27, 0 ) )
            var_18 = table_getweapon( level.classtablename, 10, 1 );

        if ( level.killstreakrewards && isdefined( var_34["loadoutStreakType"] ) && var_34["loadoutStreakType"] != "specialty_null" )
        {
            var_28 = var_34["loadoutStreakType"];
            var_8 = var_34["loadoutKillstreak1"];
            var_9 = var_34["loadoutKillstreak2"];
            var_10 = var_34["loadoutKillstreak3"];
        }
        else if ( level.killstreakrewards && isdefined( self.streaktype ) )
            var_28 = getloadoutstreaktypefromstreaktype( self.streaktype );
        else
        {
            var_28 = "streaktype_assault";
            var_8 = "none";
            var_9 = "none";
            var_10 = "none";
        }

        var_30 = var_34["loadoutDeathstreak"];

        if ( !maps\mp\_utility::isjuggernaut() && var_34["loadoutJuggernaut"] )
        {
            self.isjuggernaut = 1;
            thread maps\mp\_utility::recipeclassapplyjuggernaut();
        }
    }
    else if ( var_1 == "juggernaut" )
    {
        var_12 = "iw5_m60jugg";
        var_13 = "none";
        var_14 = "none";
        var_15 = "specialty_null";
        var_16 = "none";
        var_17 = "none";
        var_18 = "iw5_mp412jugg";
        var_19 = "none";
        var_20 = "none";
        var_21 = "specialty_null";
        var_22 = "none";
        var_23 = "none";
        var_24 = "frag_grenade_mp";
        var_25 = "specialty_scavenger";
        var_26 = "specialty_quickdraw";
        var_27 = "specialty_detectexplosive";
        var_28 = getloadoutstreaktypefromstreaktype( self.streaktype );
        var_29 = "smoke_grenade_mp";
        var_30 = "specialty_null";
    }
    else if ( var_1 == "juggernaut_recon" )
    {
        var_12 = "iw5_riotshieldjugg";
        var_13 = "none";
        var_14 = "none";
        var_15 = "specialty_null";
        var_16 = "none";
        var_17 = "none";
        var_18 = "iw5_usp45jugg";
        var_19 = "none";
        var_20 = "none";
        var_21 = "specialty_null";
        var_22 = "none";
        var_23 = "none";
        var_24 = "specialty_portable_radar";
        var_25 = "specialty_scavenger";
        var_26 = "specialty_coldblooded";
        var_27 = "specialty_detectexplosive";
        var_28 = getloadoutstreaktypefromstreaktype( self.streaktype );
        var_29 = "smoke_grenade_mp";
        var_30 = "specialty_null";
    }
    else
    {
        var_33 = getclassindex( var_1 );
        self.class_num = var_33;
        var_12 = table_getweapon( level.classtablename, var_33, 0 );
        var_13 = table_getweaponattachment( level.classtablename, var_33, 0, 0 );
        var_14 = table_getweaponattachment( level.classtablename, var_33, 0, 1 );
        var_15 = table_getweaponbuff( level.classtablename, var_33, 0 );
        var_16 = table_getweaponcamo( level.classtablename, var_33, 0 );
        var_17 = table_getweaponreticle( level.classtablename, var_33, 0 );
        var_18 = table_getweapon( level.classtablename, var_33, 1 );
        var_19 = table_getweaponattachment( level.classtablename, var_33, 1, 0 );
        var_20 = table_getweaponattachment( level.classtablename, var_33, 1, 1 );
        var_21 = table_getweaponbuff( level.classtablename, var_33, 1 );
        var_22 = table_getweaponcamo( level.classtablename, var_33, 1 );
        var_23 = table_getweaponreticle( level.classtablename, var_33, 1 );
        var_24 = table_getequipment( level.classtablename, var_33, 0 );
        var_25 = table_getperk( level.classtablename, var_33, 1 );
        var_26 = table_getperk( level.classtablename, var_33, 2 );
        var_27 = table_getperk( level.classtablename, var_33, 3 );
        var_28 = table_getperk( level.classtablename, var_33, 5 );
        var_29 = table_getoffhand( level.classtablename, var_33 );
        var_30 = table_getdeathstreak( level.classtablename, var_33 );
    }

    loadoutfakeperks( var_28 );
    var_35 = issubstr( var_1, "custom" );
    var_36 = issubstr( var_1, "recipe" );
    var_37 = var_1 == "gamemode";

    if ( !var_37 && !var_36 && !( isdefined( self.pers["copyCatLoadout"] ) && self.pers["copyCatLoadout"]["inUse"] && var_2 ) )
    {
        if ( !isvalidprimary( var_12 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_12 ) )
            var_12 = table_getweapon( level.classtablename, 10, 0 );

        if ( !isvalidattachment( var_13 ) || level.rankedmatch && var_35 && !isattachmentunlocked( var_12, var_13 ) )
            var_13 = table_getweaponattachment( level.classtablename, 10, 0, 0 );

        if ( !isvalidattachment( var_14 ) || level.rankedmatch && var_35 && !isattachmentunlocked( var_12, var_14 ) )
            var_14 = table_getweaponattachment( level.classtablename, 10, 0, 1 );

        if ( !isvalidweaponbuff( var_15 ) || level.rankedmatch && var_35 && !isweaponbuffunlocked( var_12, var_15 ) )
            var_15 = table_getweaponbuff( level.classtablename, 10, 0 );

        if ( !isvalidcamo( var_16 ) || level.rankedmatch && var_35 && !iscamounlocked( var_12, var_16 ) )
            var_16 = table_getweaponcamo( level.classtablename, 10, 0 );

        if ( !isvalidreticle( var_17 ) )
            var_17 = table_getweaponreticle( level.classtablenum, 10, 0 );

        if ( !isvalidsecondary( var_18, var_26, var_27 ) || level.rankedmatch && level.rankedmatch && var_35 && !self isitemunlocked( var_18 ) )
            var_18 = table_getweapon( level.classtablename, 10, 1 );

        if ( !isvalidattachment( var_19 ) || level.rankedmatch && var_35 && !isattachmentunlocked( var_18, var_19 ) )
            var_19 = table_getweaponattachment( level.classtablename, 10, 1, 0 );

        if ( !isvalidattachment( var_20 ) || level.rankedmatch && var_35 && !isattachmentunlocked( var_18, var_20 ) )
            var_20 = table_getweaponattachment( level.classtablename, 10, 1, 1 );

        if ( var_26 == "specialty_twoprimaries" && !isvalidweaponbuff( var_21 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_18 + " " + var_21 ) )
            var_21 = table_getweaponbuff( level.classtablename, 10, 1 );

        if ( !isvalidcamo( var_22 ) || level.rankedmatch && var_35 && !iscamounlocked( var_18, var_22 ) )
            var_22 = table_getweaponcamo( level.classtablename, 10, 1 );

        if ( !isvalidreticle( var_23 ) )
            var_23 = table_getweaponreticle( level.classtablename, 10, 1 );

        if ( !isvalidequipment( var_24 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_24 ) )
            var_24 = table_getequipment( level.classtablename, 10, 0 );

        if ( !isvalidperk1( var_25 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_25 ) )
            var_25 = table_getperk( level.classtablename, 10, 1 );

        if ( !isvalidperk2( var_26, var_25 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_26 ) )
            var_26 = table_getperk( level.classtablename, 10, 2 );

        if ( !isvalidperk3( var_27, var_25 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_27 ) )
            var_27 = table_getperk( level.classtablename, 10, 3 );

        if ( !isvaliddeathstreak( var_30 ) || level.rankedmatch && var_35 && !self isitemunlocked( var_30 ) )
            var_30 = table_getdeathstreak( level.classtablename, 10 );

        if ( !isvalidoffhand( var_29 ) )
            var_29 = table_getoffhand( level.classtablename, 10 );
    }

    self.loadoutprimary = var_12;
    self.loadoutprimarycamo = int( tablelookup( "mp/camoTable.csv", 1, var_16, 0 ) );
    self.loadoutsecondary = var_18;
    self.loadoutsecondarycamo = int( tablelookup( "mp/camoTable.csv", 1, var_22, 0 ) );

    if ( !issubstr( var_12, "iw5" ) )
        self.loadoutprimarycamo = 0;

    if ( !issubstr( var_18, "iw5" ) )
        self.loadoutsecondarycamo = 0;

    self.loadoutprimaryreticle = int( tablelookup( "mp/reticleTable.csv", 1, var_17, 0 ) );
    self.loadoutsecondaryreticle = int( tablelookup( "mp/reticleTable.csv", 1, var_23, 0 ) );

    if ( !issubstr( var_12, "iw5" ) )
        self.loadoutprimaryreticle = 0;

    if ( !issubstr( var_18, "iw5" ) )
        self.loadoutsecondaryreticle = 0;

    if ( var_18 == "none" )
        var_38 = "none";
    else
    {
        var_38 = buildweaponname( var_18, var_19, var_20, self.loadoutsecondarycamo, self.loadoutsecondaryreticle );
        maps\mp\_utility::_giveweapon( var_38 );
        var_39 = strtok( var_38, "_" );

        if ( var_39[0] == "iw5" )
            var_39[0] = var_39[0] + "_" + var_39[1];
        else if ( var_39[0] == "alt" )
            var_39[0] = var_39[1] + "_" + var_39[2];

        var_40 = var_39[0];
        var_41 = maps\mp\gametypes\_rank::getweaponrank( var_40 );
        var_42 = self getplayerdata( "weaponRank", var_40 );

        if ( var_41 != var_42 )
            self setplayerdata( "weaponRank", var_40, var_41 );
    }

    self setoffhandprimaryclass( "other" );
    maps\mp\_utility::_setactionslot( 1, "" );
    maps\mp\_utility::_setactionslot( 3, "altMode" );
    maps\mp\_utility::_setactionslot( 4, "" );
    maps\mp\_utility::_clearperks();
    _detachall();

    if ( level.diehardmode )
        maps\mp\_utility::giveperk( "specialty_pistoldeath", 0 );

    loadoutallperks( var_24, var_25, var_26, var_27, var_15, var_21 );

    if ( maps\mp\_utility::_hasperk( "specialty_extraammo" ) && var_38 != "none" && maps\mp\_utility::getweaponclass( var_38 ) != "weapon_projectile" )
        self givemaxammo( var_38 );

    self.spawnperk = 0;

    if ( !maps\mp\_utility::_hasperk( "specialty_blindeye" ) && self.avoidkillstreakonspawntimer > 0 )
        thread maps\mp\perks\_perks::giveblindeyeafterspawn();

    if ( self.pers["cur_death_streak"] > 0 )
    {
        var_43 = [];

        if ( var_30 != "specialty_null" )
            var_43[var_30] = int( tablelookup( "mp/perkTable.csv", 1, var_30, 6 ) );

        if ( getperkupgrade( var_25 ) == "specialty_rollover" || getperkupgrade( var_26 ) == "specialty_rollover" || getperkupgrade( var_27 ) == "specialty_rollover" )
        {
            foreach ( var_46, var_45 in var_43 )
                var_43[var_46] -= 1;
        }

        foreach ( var_46, var_45 in var_43 )
        {
            if ( self.pers["cur_death_streak"] >= var_45 )
            {
                if ( var_46 == "specialty_carepackage" && self.pers["cur_death_streak"] > var_45 )
                    continue;

                if ( var_46 == "specialty_uav" && self.pers["cur_death_streak"] > var_45 )
                    continue;

                thread maps\mp\_utility::giveperk( var_46, 1 );
                thread maps\mp\gametypes\_hud_message::splashnotify( var_46 );
            }
        }
    }

    if ( level.killstreakrewards && !isdefined( var_8 ) && !isdefined( var_9 ) && !isdefined( var_10 ) )
    {
        if ( isdefined( self.pers["copyCatLoadout"] ) && self.pers["copyCatLoadout"]["inUse"] && var_2 )
        {
            var_8 = var_11["loadoutKillstreak1"];
            var_9 = var_11["loadoutKillstreak2"];
            var_10 = var_11["loadoutKillstreak3"];
        }
        else
        {
            var_48 = undefined;
            var_49 = undefined;
            var_50 = undefined;
            var_51 = undefined;

            switch ( self.streaktype )
            {
                case "support":
                    var_48 = table_getkillstreak( level.classtablename, 2, 1 );
                    var_49 = table_getkillstreak( level.classtablename, 2, 2 );
                    var_50 = table_getkillstreak( level.classtablename, 2, 3 );
                    var_51 = "defenseStreaks";
                    break;
                case "specialist":
                    var_48 = table_getkillstreak( level.classtablename, 1, 1 );
                    var_49 = table_getkillstreak( level.classtablename, 1, 2 );
                    var_50 = table_getkillstreak( level.classtablename, 1, 3 );
                    var_51 = "specialistStreaks";
                    break;
                default:
                    var_48 = table_getkillstreak( level.classtablename, 0, 1 );
                    var_49 = table_getkillstreak( level.classtablename, 0, 2 );
                    var_50 = table_getkillstreak( level.classtablename, 0, 3 );
                    var_51 = "assaultStreaks";
                    break;
            }

            var_8 = undefined;
            var_9 = undefined;
            var_10 = undefined;

            if ( issubstr( var_1, "custom" ) )
            {
                var_52 = cac_getcustomclassloc();
                var_8 = self getplayerdata( var_52, self.class_num, var_51, 0 );
                var_9 = self getplayerdata( var_52, self.class_num, var_51, 1 );
                var_10 = self getplayerdata( var_52, self.class_num, var_51, 2 );
            }

            if ( issubstr( var_1, "juggernaut" ) || var_37 )
            {
                foreach ( var_54 in self.killstreaks )
                {
                    if ( !isdefined( var_8 ) )
                    {
                        var_8 = var_54;
                        continue;
                    }

                    if ( !isdefined( var_9 ) )
                    {
                        var_9 = var_54;
                        continue;
                    }

                    if ( !isdefined( var_10 ) )
                        var_10 = var_54;
                }

                if ( var_37 && self.streaktype == "specialist" )
                {
                    self.pers["gamemodeLoadout"]["loadoutKillstreak1"] = var_8;
                    self.pers["gamemodeLoadout"]["loadoutKillstreak2"] = var_9;
                    self.pers["gamemodeLoadout"]["loadoutKillstreak3"] = var_10;
                }
            }

            if ( !issubstr( var_1, "custom" ) && !issubstr( var_1, "juggernaut" ) && !var_37 )
            {
                var_8 = var_48;
                var_9 = var_49;
                var_10 = var_50;
            }

            if ( !isdefined( var_8 ) )
                var_8 = "none";

            if ( !isdefined( var_9 ) )
                var_9 = "none";

            if ( !isdefined( var_10 ) )
                var_10 = "none";

            if ( !isvalidkillstreak( var_8 ) || var_35 && !self isitemunlocked( var_8 ) )
                var_8 = table_getkillstreak( level.classtablename, 0, 1 );

            if ( !isvalidkillstreak( var_9 ) || var_35 && !self isitemunlocked( var_9 ) )
                var_9 = table_getkillstreak( level.classtablename, 0, 2 );

            if ( !isvalidkillstreak( var_10 ) || var_35 && !self isitemunlocked( var_10 ) )
                var_10 = table_getkillstreak( level.classtablename, 0, 3 );
        }
    }
    else if ( !level.killstreakrewards )
    {
        var_8 = "none";
        var_9 = "none";
        var_10 = "none";
    }

    setkillstreaks( var_8, var_9, var_10 );

    if ( isdefined( self.lastclass ) && self.lastclass != self.class && !issubstr( self.class, "juggernaut" ) && !issubstr( self.lastclass, "juggernaut" ) && !issubstr( var_1, "juggernaut" ) )
    {
        if ( maps\mp\_utility::wasonlyround() || self.lastclass != "" )
        {
            var_56 = [];
            var_57 = 0;

            if ( self.pers["killstreaks"].size > 5 )
            {
                for ( var_58 = 5; var_58 < self.pers["killstreaks"].size; var_58++ )
                {
                    var_56[var_57] = self.pers["killstreaks"][var_58].streakname;
                    var_57++;
                }
            }

            if ( self.pers["killstreaks"].size )
            {
                for ( var_58 = 1; var_58 < 4; var_58++ )
                {
                    if ( isdefined( self.pers["killstreaks"][var_58] ) && isdefined( self.pers["killstreaks"][var_58].streakname ) && self.pers["killstreaks"][var_58].available && !self.pers["killstreaks"][var_58].isspecialist )
                    {
                        var_56[var_57] = self.pers["killstreaks"][var_58].streakname;
                        var_57++;
                    }
                }
            }

            maps\mp\killstreaks\_killstreaks::clearkillstreaks();

            for ( var_58 = 0; var_58 < var_56.size; var_58++ )
                maps\mp\killstreaks\_killstreaks::givekillstreak( var_56[var_58] );
        }
    }

    if ( !issubstr( var_1, "juggernaut" ) )
    {
        if ( isdefined( self.lastclass ) && self.lastclass != "" && self.lastclass != self.class )
            maps\mp\_utility::incplayerstat( "mostclasseschanged", 1 );

        self.pers["lastClass"] = self.class;
        self.lastclass = self.class;
    }

    if ( isdefined( self.gamemode_chosenclass ) )
    {
        self.pers["class"] = self.gamemode_chosenclass;
        self.pers["lastClass"] = self.gamemode_chosenclass;
        self.class = self.gamemode_chosenclass;
        self.lastclass = self.gamemode_chosenclass;
        self.gamemode_chosenclass = undefined;
    }

    var_59 = buildweaponname( var_12, var_13, var_14, self.loadoutprimarycamo, self.loadoutprimaryreticle );
    maps\mp\_utility::_giveweapon( var_59 );
    self switchtoweapon( var_59 );
    var_39 = strtok( var_59, "_" );

    if ( var_39[0] == "iw5" )
        var_40 = var_39[0] + "_" + var_39[1];
    else if ( var_39[0] == "alt" )
        var_40 = var_39[1] + "_" + var_39[2];
    else
        var_40 = var_39[0];

    var_41 = maps\mp\gametypes\_rank::getweaponrank( var_40 );
    var_42 = self getplayerdata( "weaponRank", var_40 );

    if ( var_41 != var_42 )
        self setplayerdata( "weaponRank", var_40, var_41 );

    if ( var_59 == "riotshield_mp" && level.ingraceperiod )
        self notify( "weapon_change", "riotshield_mp" );

    if ( maps\mp\_utility::_hasperk( "specialty_extraammo" ) )
        self givemaxammo( var_59 );

    if ( var_3 )
        self setspawnweapon( var_59 );

    self.pers["primaryWeapon"] = var_40;
    var_60 = strtok( var_59, "_" );
    var_61 = var_29;

    if ( var_29 == "none" )
        self setoffhandsecondaryclass( "none" );
    else if ( var_29 == "flash_grenade_mp" )
        self setoffhandsecondaryclass( "flash" );
    else if ( var_29 == "smoke_grenade_mp" || var_29 == "concussion_grenade_mp" )
        self setoffhandsecondaryclass( "smoke" );
    else
        self setoffhandsecondaryclass( "flash" );

    switch ( var_61 )
    {
        case "none":
            break;
        case "trophy_mp":
        case "specialty_portable_radar":
        case "specialty_scrambler":
        case "specialty_tacticalinsertion":
            maps\mp\_utility::giveperk( var_61, 0 );
            break;
        default:
            self giveweapon( var_61 );

            if ( var_29 == "flash_grenade_mp" )
                self setweaponammoclip( var_61, 2 );
            else if ( var_29 == "concussion_grenade_mp" )
                self setweaponammoclip( var_61, 2 );
            else
                self setweaponammoclip( var_61, 1 );

            break;
    }

    var_6 = var_59;
    self.primaryweapon = var_6;
    self.secondaryweapon = var_38;

    if ( var_7 )
    {
        self setweaponammoclip( self.primaryweapon, 0 );
        self setweaponammostock( self.primaryweapon, 0 );
    }

    maps\mp\gametypes\_teams::playermodelforweapon( self.pers["primaryWeapon"], maps\mp\_utility::getbaseweaponname( var_38 ) );
    self.issniper = weaponclass( self.primaryweapon ) == "sniper";
    maps\mp\gametypes\_weapons::updatemovespeedscale();
    maps\mp\perks\_perks::cac_selector();
    self notify( "changed_kit" );
    self notify( "giveLoadout" );
}

// --- maps/mp/gametypes/_class::cac_getweapon ---
cac_getweapon( var_0, var_1 )
{
    var_2 = cac_getcustomclassloc();
    return self getplayerdata( var_2, var_0, "weaponSetups", var_1, "weapon" );
}

// --- maps/mp/gametypes/_class::cac_getdeathstreak ---
cac_getdeathstreak( var_0 )
{
    var_1 = cac_getcustomclassloc();
    return self getplayerdata( var_1, var_0, "deathstreak" );
}

// --- maps/mp/gametypes/_class::table_getweaponattachment ---
table_getweaponattachment( var_0, var_1, var_2, var_3 )
{
    var_4 = "none";

    if ( var_2 == 0 )
    {
        if ( !isdefined( var_3 ) || var_3 == 0 )
            var_4 = tablelookup( var_0, 0, "loadoutPrimaryAttachment", var_1 + 1 );
        else
            var_4 = tablelookup( var_0, 0, "loadoutPrimaryAttachment2", var_1 + 1 );
    }
    else if ( !isdefined( var_3 ) || var_3 == 0 )
        var_4 = tablelookup( var_0, 0, "loadoutSecondaryAttachment", var_1 + 1 );
    else
        var_4 = tablelookup( var_0, 0, "loadoutSecondaryAttachment2", var_1 + 1 );

    if ( var_4 == "" || var_4 == "none" )
        return "none";
    else
        return var_4;
}

// --- maps/mp/gametypes/_class::table_getweaponbuff ---
table_getweaponbuff( var_0, var_1, var_2 )
{
    if ( var_2 == 0 )
        return tablelookup( var_0, 0, "loadoutPrimaryBuff", var_1 + 1 );
    else
        return tablelookup( var_0, 0, "loadoutSecondaryBuff", var_1 + 1 );
}

// --- maps/mp/gametypes/_class::table_getequipment ---
table_getequipment( var_0, var_1, var_2 )
{
    return tablelookup( var_0, 0, "loadoutEquipment", var_1 + 1 );
}

// --- maps/mp/gametypes/_class::table_getdeathstreak ---
table_getdeathstreak( var_0, var_1 )
{
    return tablelookup( var_0, 0, "loadoutDeathstreak", var_1 + 1 );
}

// --- maps/mp/gametypes/_class::isweaponbuffunlocked ---
isweaponbuffunlocked( var_0, var_1 )
{
    var_2 = 0;
    var_3 = 4;
    var_4 = 4;
    var_5 = self getplayerdata( "weaponRank", var_0 );
    var_6 = int( tablelookup( "mp/weaponRankTable.csv", var_2, maps\mp\_utility::getweaponclass( var_0 ), var_3 ) );
    var_7 = int( tablelookup( "mp/weaponRankTable.csv", var_6, var_1, var_4 ) );

    if ( var_5 >= var_7 )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_class::isvalidcamo ---
isvalidcamo( var_0 )
{
    switch ( var_0 )
    {
        case "none":
        case "red":
        case "blue":
        case "snow":
        case "gold":
        case "classic":
        case "multi":
        case "d_urban":
        case "hex":
        case "choco":
        case "marine":
        case "snake":
        case "winter":
        case "autumn":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_class::iscamounlocked ---
iscamounlocked( var_0, var_1 )
{
    var_2 = 0;
    var_3 = 3;
    var_4 = 4;
    var_5 = self getplayerdata( "weaponRank", var_0 );
    var_6 = int( tablelookup( "mp/weaponRankTable.csv", var_2, maps\mp\_utility::getweaponclass( var_0 ), var_3 ) );
    var_7 = int( tablelookup( "mp/weaponRankTable.csv", var_6, var_1, var_4 ) );

    if ( var_5 >= var_7 )
        return 1;

    return 0;
}

// --- maps/mp/gametypes/_class::isvalidperk2 ---
isvalidperk2( var_0, var_1 )
{
    if ( !isdefined( var_1 ) || var_1 != "specialty_anytwo" )
    {
        switch ( var_0 )
        {
            case "specialty_coldblooded":
            case "specialty_assists":
            case "specialty_quickdraw":
            case "specialty_twoprimaries":
            case "specialty_hardline":
            case "_specialty_blastshield":
                return 1;
            default:
                return 0;
        }
    }

    return 1;
}

// --- maps/mp/gametypes/_class::isvaliddeathstreak ---
isvaliddeathstreak( var_0 )
{
    switch ( var_0 )
    {
        case "specialty_null":
        case "specialty_finalstand":
        case "specialty_uav":
        case "specialty_juiced":
        case "specialty_grenadepulldeath":
        case "specialty_revenge":
        case "specialty_stopping_power":
        case "specialty_c4death":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_class::isvalidoffhand ---
isvalidoffhand( var_0 )
{
    switch ( var_0 )
    {
        case "concussion_grenade_mp":
        case "trophy_mp":
        case "smoke_grenade_mp":
        case "specialty_portable_radar":
        case "flash_grenade_mp":
        case "specialty_scrambler":
        case "specialty_tacticalinsertion":
        case "emp_grenade_mp":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/gametypes/_class::loadoutallperks ---
loadoutallperks( var_0, var_1, var_2, var_3, var_4, var_5 )
{
    var_0 = maps\mp\perks\_perks::validateperk( 1, var_0 );
    var_1 = maps\mp\perks\_perks::validateperk( 1, var_1 );
    var_2 = maps\mp\perks\_perks::validateperk( 2, var_2 );
    var_3 = maps\mp\perks\_perks::validateperk( 3, var_3 );
    var_4 = maps\mp\perks\_perks::validateperk( undefined, var_4 );

    if ( var_2 == "specialty_twoprimaries" )
        var_5 = maps\mp\perks\_perks::validateperk( undefined, var_5 );

    self.loadoutperk1 = var_1;
    self.loadoutperk2 = var_2;
    self.loadoutperk3 = var_3;
    self.loadoutperkequipment = var_0;
    self.loadoutprimarybuff = var_4;

    if ( var_2 == "specialty_twoprimaries" )
        self.loadoutsecondarybuff = var_5;

    if ( var_0 != "specialty_null" )
        maps\mp\_utility::giveperk( var_0, 1 );

    if ( var_1 != "specialty_null" )
        maps\mp\_utility::giveperk( var_1, 1 );

    if ( var_2 != "specialty_null" )
        maps\mp\_utility::giveperk( var_2, 1 );

    if ( var_3 != "specialty_null" )
        maps\mp\_utility::giveperk( var_3, 1 );

    if ( var_4 != "specialty_null" )
        maps\mp\_utility::giveperk( var_4, 1 );

    var_6[0] = tablelookup( "mp/perktable.csv", 1, var_1, 8 );
    var_6[1] = tablelookup( "mp/perktable.csv", 1, var_2, 8 );
    var_6[2] = tablelookup( "mp/perktable.csv", 1, var_3, 8 );

    foreach ( var_8 in var_6 )
    {
        if ( var_8 == "" || var_8 == "specialty_null" )
            continue;

        if ( self isitemunlocked( var_8 ) || !maps\mp\_utility::rankingenabled() )
            maps\mp\_utility::giveperk( var_8, 1 );
    }

    if ( !maps\mp\_utility::_hasperk( "specialty_assists" ) )
        self.pers["assistsToKill"] = 0;
}

// --- maps/mp/gametypes/_class::isvalidkillstreak ---
isvalidkillstreak( var_0 )
{
    switch ( var_0 )
    {
        case "helicopter":
        case "none":
        case "sentry":
        case "ac130":
        case "emp":
        case "uav":
        case "double_uav":
        case "triple_uav":
        case "precision_airstrike":
        case "predator_missile":
        case "counter_uav":
        case "airdrop_assault":
        case "airdrop_sentry_minigun":
        case "airdrop_juggernaut":
        case "helicopter_flares":
        case "littlebird_flock":
        case "stealth_airstrike":
        case "airdrop_trap":
        case "minigun_turret":
        case "escort_airdrop":
        case "osprey_gunner":
        case "deployable_vest":
        case "directional_uav":
        case "heli_sniper":
        case "ims":
        case "aastrike":
        case "remote_mortar":
        case "remote_mg_turret":
        case "airdrop_juggernaut_recon":
        case "uav_support":
        case "remote_uav":
        case "remote_tank":
        case "airdrop_remote_tank":
        case "sam_turret":
        case "littlebird_support":
        case "specialty_longersprint_ks":
        case "specialty_fastreload_ks":
        case "specialty_scavenger_ks":
        case "specialty_blindeye_ks":
        case "specialty_paint_ks":
        case "specialty_hardline_ks":
        case "specialty_coldblooded_ks":
        case "specialty_quickdraw_ks":
        case "specialty_assists_ks":
        case "_specialty_blastshield_ks":
        case "specialty_detectexplosive_ks":
        case "specialty_autospot_ks":
        case "specialty_bulletaccuracy_ks":
        case "specialty_quieter_ks":
        case "specialty_stalker_ks":
            return 1;
        default:
            return 0;
    }
}

// --- maps/mp/_utility::_setactionslot ---
_setactionslot( var_0, var_1, var_2 )
{
    self.saved_actionslotdata[var_0].type = var_1;
    self.saved_actionslotdata[var_0].item = var_2;
    self setactionslot( var_0, var_1, var_2 );
}

// --- maps/mp/_utility::_clearperks ---
_clearperks()
{
    foreach ( var_2, var_1 in self.perks )
    {
        if ( isdefined( level.perkunsetfuncs[var_2] ) )
            self [[ level.perkunsetfuncs[var_2] ]]();
    }

    self.perks = [];
    self clearperks();
}

// --- maps/mp/perks/_perks::giveblindeyeafterspawn ---
giveblindeyeafterspawn()
{
    self endon( "death" );
    self endon( "disconnect" );
    maps\mp\_utility::giveperk( "specialty_blindeye", 0 );
    self.spawnperk = 1;

    while ( self.avoidkillstreakonspawntimer > 0 )
    {
        self.avoidkillstreakonspawntimer -= 0.05;
        wait 0.05;
    }

    maps\mp\_utility::_unsetperk( "specialty_blindeye" );
    self.spawnperk = 0;
}

// --- maps/mp/_utility::_unsetperk ---
_unsetperk( var_0 )
{
    self.perks[var_0] = undefined;

    if ( isdefined( level.perkunsetfuncs[var_0] ) )
        self thread [[ level.perkunsetfuncs[var_0] ]]();

    self unsetperk( var_0, !isdefined( level.scriptperks[var_0] ) );
}

// --- maps/mp/killstreaks/_killstreaks::givekillstreak ---
givekillstreak( var_0, var_1, var_2, var_3, var_4 )
{
    if ( !isdefined( level.killstreakfuncs[var_0] ) || tablelookup( "mp/killstreakTable.csv", 1, var_0, 0 ) == "" )
        return;

    if ( !isdefined( self.pers["killstreaks"] ) )
        return;

    self endon( "disconnect" );

    if ( !isdefined( var_4 ) )
        var_4 = 0;

    var_5 = undefined;

    if ( !isdefined( var_1 ) || var_1 == 0 )
    {
        var_6 = self.pers["killstreaks"].size;

        if ( !isdefined( self.pers["killstreaks"][var_6] ) )
            self.pers["killstreaks"][var_6] = spawnstruct();

        self.pers["killstreaks"][var_6].available = 0;
        self.pers["killstreaks"][var_6].streakname = var_0;
        self.pers["killstreaks"][var_6].earned = 0;
        self.pers["killstreaks"][var_6].awardxp = isdefined( var_2 ) && var_2;
        self.pers["killstreaks"][var_6].owner = var_3;
        self.pers["killstreaks"][var_6].kid = self.pers["kID"];
        self.pers["killstreaks"][var_6].lifeid = -1;
        self.pers["killstreaks"][var_6].isgimme = 1;
        self.pers["killstreaks"][var_6].isspecialist = 0;
        self.pers["killstreaks"][0].nextslot = var_6;
        self.pers["killstreaks"][0].streakname = var_0;
        var_5 = 0;
        var_7 = getkillstreakindex( var_0 );
        self setplayerdata( "killstreaksState", "icons", 0, var_7 );

        if ( !var_4 )
            showselectedstreakhint( var_0 );
    }
    else
    {
        for ( var_8 = 1; var_8 < 4; var_8++ )
        {
            if ( isdefined( self.pers["killstreaks"][var_8] ) && isdefined( self.pers["killstreaks"][var_8].streakname ) && var_0 == self.pers["killstreaks"][var_8].streakname )
            {
                var_5 = var_8;
                break;
            }
        }

        if ( !isdefined( var_5 ) )
            return;
    }

    self.pers["killstreaks"][var_5].available = 1;
    self.pers["killstreaks"][var_5].earned = isdefined( var_1 ) && var_1;
    self.pers["killstreaks"][var_5].awardxp = isdefined( var_2 ) && var_2;
    self.pers["killstreaks"][var_5].owner = var_3;
    self.pers["killstreaks"][var_5].kid = self.pers["kID"];
    self.pers["kID"]++;

    if ( !self.pers["killstreaks"][var_5].earned )
        self.pers["killstreaks"][var_5].lifeid = -1;
    else
        self.pers["killstreaks"][var_5].lifeid = self.pers["deaths"];

    if ( self.streaktype == "specialist" && var_5 != 0 )
    {
        self.pers["killstreaks"][var_5].isspecialist = 1;

        if ( isdefined( level.killstreakfuncs[var_0] ) )
            self [[ level.killstreakfuncs[var_0] ]]();

        usedkillstreak( var_0, var_2 );
    }
    else
    {
        var_9 = getkillstreakweapon( var_0 );
        givekillstreakweapon( var_9 );

        if ( isdefined( self.killstreakindexweapon ) )
        {
            var_0 = self.pers["killstreaks"][self.killstreakindexweapon].streakname;
            var_10 = getkillstreakweapon( var_0 );

            if ( self getcurrentweapon() != var_10 )
                self.killstreakindexweapon = var_5;
        }
        else
            self.killstreakindexweapon = var_5;
    }

    updatestreakslots();

    if ( isdefined( level.killstreaksetupfuncs[var_0] ) )
        self [[ level.killstreaksetupfuncs[var_0] ]]();

    if ( isdefined( var_1 ) && var_1 && isdefined( var_2 ) && var_2 )
        self notify( "received_earned_killstreak" );
}

// --- maps/mp/killstreaks/_killstreaks::showselectedstreakhint ---
showselectedstreakhint( var_0 )
{
    var_1 = spawnstruct();
    var_1.name = "selected_" + var_0;
    var_1.type = "killstreak_minisplash";
    var_1.optionalnumber = getstreakcost( var_0 );
    var_1.leadersound = var_0;
    var_1.leadersoundgroup = "killstreak_earned";
    var_1.slot = 0;
    self.notifytext.alpha = 0;
    self.notifytext2.alpha = 0;
    self.notifyicon.alpha = 0;
    thread maps\mp\gametypes\_hud_message::actionnotifymessage( var_1 );
}

// --- maps/mp/killstreaks/_killstreaks::usedkillstreak ---
usedkillstreak( var_0, var_1 )
{
    self playlocalsound( "weap_c4detpack_trigger_plr" );

    if ( var_1 )
    {
        self thread [[ level.onxpevent ]]( "killstreak_" + var_0 );
        thread maps\mp\gametypes\_missions::usehardpoint( var_0 );
    }

    var_2 = maps\mp\_awards::getkillstreakawardref( var_0 );

    if ( isdefined( var_2 ) )
        thread maps\mp\_utility::incplayerstat( var_2, 1 );

    if ( isassaultkillstreak( var_0 ) )
        thread maps\mp\_utility::incplayerstat( "assaultkillstreaksused", 1 );
    else if ( issupportkillstreak( var_0 ) )
        thread maps\mp\_utility::incplayerstat( "supportkillstreaksused", 1 );
    else if ( isspecialistkillstreak( var_0 ) )
    {
        thread maps\mp\_utility::incplayerstat( "specialistkillstreaksearned", 1 );
        return;
    }

    var_3 = self.team;

    if ( level.teambased )
    {
        thread maps\mp\_utility::leaderdialog( var_3 + "_friendly_" + var_0 + "_inbound", var_3 );

        if ( getkillstreakinformenemy( var_0 ) )
            thread maps\mp\_utility::leaderdialog( var_3 + "_enemy_" + var_0 + "_inbound", level.otherteam[var_3] );
    }
    else
    {
        thread maps\mp\_utility::leaderdialogonplayer( var_3 + "_friendly_" + var_0 + "_inbound" );

        if ( getkillstreakinformenemy( var_0 ) )
        {
            var_4[0] = self;
            thread maps\mp\_utility::leaderdialog( var_3 + "_enemy_" + var_0 + "_inbound", undefined, undefined, var_4 );
        }
    }
}

// --- maps/mp/killstreaks/_killstreaks::getkillstreakinformenemy ---
getkillstreakinformenemy( var_0 )
{
    return int( tablelookup( "mp/killstreakTable.csv", 1, var_0, 11 ) );
}

// --- maps/mp/gametypes/_missions::usehardpoint ---
usehardpoint( var_0 )
{
    self endon( "disconnect" );
    wait 0.05;
    maps\mp\_utility::waittillslowprocessallowed();
    var_1 = spawnstruct();
    var_1.player = self;
    var_1.hardpointtype = var_0;
    domissioncallback( "playerHardpoint", var_1 );
}

// --- maps/mp/_awards::getkillstreakawardref ---
getkillstreakawardref( var_0 )
{
    switch ( var_0 )
    {
        case "uav":
        case "double_uav":
        case "triple_uav":
        case "counter_uav":
        case "uav_support":
            return "uavs";
        case "precision_airstrike":
        case "stealth_airstrike":
        case "harrier_airstrike":
        case "airstrike":
        case "super_airstrike":
            return "airstrikes";
        case "helicopter":
        case "helicopter_flares":
        case "littlebird_flock":
        case "littlebird_support":
        case "helicopter_minigun":
        case "helicopter_mk19":
        case "helicopter_blackbox":
            return "helicopters";
        default:
            return undefined;
    }
}

// --- maps/mp/_utility::leaderdialog ---
leaderdialog( var_0, var_1, var_2, var_3 )
{
    if ( level.splitscreen )
        return;

    if ( var_0 == "null" )
        return;

    if ( !isdefined( var_1 ) )
        leaderdialogbothteams( var_0, "allies", var_0, "axis", var_2, var_3 );
    else
    {
        if ( level.splitscreen )
        {
            if ( level.players.size )
                level.players[0] leaderdialogonplayer( var_0, var_2 );

            return;
        }

        if ( isdefined( var_3 ) )
        {
            for ( var_4 = 0; var_4 < level.players.size; var_4++ )
            {
                var_5 = level.players[var_4];

                if ( isdefined( var_5.pers["team"] ) && var_5.pers["team"] == var_1 && !isexcluded( var_5, var_3 ) )
                {
                    if ( var_5 issplitscreenplayer() && !var_5 issplitscreenplayerprimary() )
                        continue;

                    var_5 leaderdialogonplayer( var_0, var_2 );
                }
            }

            return;
        }

        for ( var_4 = 0; var_4 < level.players.size; var_4++ )
        {
            var_5 = level.players[var_4];

            if ( isdefined( var_5.pers["team"] ) && var_5.pers["team"] == var_1 )
            {
                if ( var_5 issplitscreenplayer() && !var_5 issplitscreenplayerprimary() )
                    continue;

                var_5 leaderdialogonplayer( var_0, var_2 );
            }
        }
    }
}

// --- maps/mp/_utility::leaderdialogbothteams ---
leaderdialogbothteams( var_0, var_1, var_2, var_3, var_4, var_5 )
{
    if ( level.splitscreen )
        return;

    if ( level.splitscreen )
    {
        if ( level.players.size )
            level.players[0] leaderdialogonplayer( var_0, var_4 );
    }
    else
    {
        if ( isdefined( var_5 ) )
        {
            for ( var_6 = 0; var_6 < level.players.size; var_6++ )
            {
                var_7 = level.players[var_6];
                var_8 = var_7.pers["team"];

                if ( !isdefined( var_8 ) )
                    continue;

                if ( isexcluded( var_7, var_5 ) )
                    continue;

                if ( var_7 issplitscreenplayer() && !var_7 issplitscreenplayerprimary() )
                    continue;

                if ( var_8 == var_1 )
                {
                    var_7 leaderdialogonplayer( var_0, var_4 );
                    continue;
                }

                if ( var_8 == var_3 )
                    var_7 leaderdialogonplayer( var_2, var_4 );
            }

            return;
        }

        for ( var_6 = 0; var_6 < level.players.size; var_6++ )
        {
            var_7 = level.players[var_6];
            var_8 = var_7.pers["team"];

            if ( !isdefined( var_8 ) )
                continue;

            if ( var_7 issplitscreenplayer() && !var_7 issplitscreenplayerprimary() )
                continue;

            if ( var_8 == var_1 )
            {
                var_7 leaderdialogonplayer( var_0, var_4 );
                continue;
            }

            if ( var_8 == var_3 )
                var_7 leaderdialogonplayer( var_2, var_4 );
        }
    }
}

// --- maps/mp/_utility::isexcluded ---
isexcluded( var_0, var_1 )
{
    for ( var_2 = 0; var_2 < var_1.size; var_2++ )
    {
        if ( var_0 == var_1[var_2] )
            return 1;
    }

    return 0;
}

// --- maps/mp/killstreaks/_killstreaks::givekillstreakweapon ---
givekillstreakweapon( var_0 )
{
    self endon( "disconnect" );
    var_1 = self getweaponslistitems();

    foreach ( var_3 in var_1 )
    {
        if ( !maps\mp\_utility::isstrstart( var_3, "killstreak_" ) && !maps\mp\_utility::isstrstart( var_3, "airdrop_" ) && !maps\mp\_utility::isstrstart( var_3, "deployable_" ) )
            continue;

        if ( self getcurrentweapon() == var_3 )
            continue;

        while ( maps\mp\_utility::ischangingweapon() )
            wait 0.05;

        self takeweapon( var_3 );
    }

    if ( isdefined( self.killstreakindexweapon ) )
    {
        var_5 = self.pers["killstreaks"][self.killstreakindexweapon].streakname;
        var_6 = getkillstreakweapon( var_5 );

        if ( self getcurrentweapon() != var_6 )
        {
            maps\mp\_utility::_giveweapon( var_0, 0 );
            maps\mp\_utility::_setactionslot( 4, "weapon", var_0 );
            return;
        }
    }
    else
    {
        maps\mp\_utility::_giveweapon( var_0, 0 );
        maps\mp\_utility::_setactionslot( 4, "weapon", var_0 );
    }
}

// --- maps/mp/_utility::ischangingweapon ---
ischangingweapon()
{
    return isdefined( self.changingweapon );
}

// --- maps/mp/gametypes/_teams::playermodelforweapon ---
playermodelforweapon( var_0, var_1 )
{
    var_2 = self.team;

    if ( isdefined( game[var_2 + "_model"][var_0] ) )
    {
        [[ game[var_2 + "_model"][var_0] ]]();
        return;
    }

    var_3 = tablelookup( "mp/statstable.csv", 4, var_0, 2 );

    switch ( var_3 )
    {
        case "weapon_smg":
            [[ game[var_2 + "_model"]["SMG"] ]]();
            break;
        case "weapon_assault":
            [[ game[var_2 + "_model"]["ASSAULT"] ]]();
            break;
        case "weapon_sniper":
            if ( level.environment != "" && self isitemunlocked( "ghillie_" + level.environment ) && game[var_2] != "opforce_africa" )
                [[ game[var_2 + "_model"]["GHILLIE"] ]]();
            else
                [[ game[var_2 + "_model"]["SNIPER"] ]]();

            break;
        case "weapon_lmg":
            [[ game[var_2 + "_model"]["LMG"] ]]();
            break;
        case "weapon_riot":
            [[ game[var_2 + "_model"]["RIOT"] ]]();
            break;
        case "weapon_shotgun":
            [[ game[var_2 + "_model"]["SHOTGUN"] ]]();
            break;
        default:
            [[ game[var_2 + "_model"]["ASSAULT"] ]]();
            break;
    }

    if ( maps\mp\_utility::isjuggernaut() )
        [[ game[var_2 + "_model"]["JUGGERNAUT"] ]]();
}

// --- maps/mp/perks/_perks::cac_selector ---
cac_selector()
{
    var_0 = self.specialty;
}

// --- maps/mp/_utility::getobjectivehinttext ---
getobjectivehinttext( var_0 )
{
    return game["strings"]["objective_hint_" + var_0];
}

// --- maps/mp/gametypes/_hud_message::oldnotifymessage ---
oldnotifymessage( var_0, var_1, var_2, var_3, var_4, var_5 )
{
    var_6 = spawnstruct();
    var_6.titletext = var_0;
    var_6.notifytext = var_1;
    var_6.iconname = var_2;
    var_6.glowcolor = var_3;
    var_6.sound = var_4;
    var_6.duration = var_5;
    notifymessage( var_6 );
}

// --- maps/mp/gametypes/_hud_message::notifymessage ---
notifymessage( var_0 )
{
    self endon( "death" );
    self endon( "disconnect" );

    if ( !isdefined( var_0.slot ) )
        var_0.slot = 0;

    var_1 = var_0.slot;

    if ( !isdefined( var_0.type ) )
        var_0.type = "";

    if ( !isdefined( self.doingsplash[var_1] ) )
    {
        thread shownotifymessage( var_0 );
        return;
    }

    self.splashqueue[var_1][self.splashqueue[var_1].size] = var_0;
}

// --- common_scripts/utility::resetusability ---
resetusability()
{
    self.disabledusability = 0;
    self enableusability();
}

// --- maps/mp/killstreaks/_remotemissile::player_cleanupongameended ---
player_cleanupongameended( var_0 )
{
    var_0 endon( "death" );
    self endon( "death" );
    level waittill( "game_ended" );
    self thermalvisionfofoverlayoff();
    self controlsunlink();
    self cameraunlink();

    if ( getdvarint( "camera_thirdPerson" ) )
        maps\mp\_utility::setthirdpersondof( 1 );
}

// --- maps/mp/_javelin::targetpointtooclose ---
targetpointtooclose( var_0 )
{
    var_1 = 1100;
    var_2 = distance( self.origin, var_0 );

    if ( var_2 < var_1 )
        return 1;

    return 0;
}

// --- maps/mp/_utility::allowclasschoice ---
allowclasschoice()
{
    var_0 = int( tablelookup( "mp/gametypesTable.csv", 0, level.gametype, 5 ) );
    return var_0;
}

// --- maps/mp/perks/_perkfunctions::ispainted ---
ispainted()
{
    return isdefined( self.painted ) && self.painted;
}

// --- maps/mp/gametypes/_gameobjects::set2dicon ---
set2dicon( var_0, var_1 )
{
    self.compassicons[var_0] = var_1;
    updatecompassicons();
}

// --- maps/mp/gametypes/_gameobjects::getlabel ---
getlabel()
{
    var_0 = self.trigger.script_label;

    if ( !isdefined( var_0 ) )
    {
        var_0 = "";
        return var_0;
    }

    if ( var_0[0] != "_" )
        return "_" + var_0;

    return var_0;
}

// --- maps/mp/killstreaks/_remotemissile::rocket_cleanupondeath ---
rocket_cleanupondeath()
{
    var_0 = self getentitynumber();
    level.rockets[var_0] = self;
    self waittill( "death" );
    level.rockets[var_0] = undefined;
}

// --- maps/mp/killstreaks/_remotemissile::delayedfofoverlay ---
delayedfofoverlay()
{
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );
    wait 0.15;
    self thermalvisionfofoverlayon();
}

// --- maps/mp/gametypes/_weapons::addmissiletosighttraces ---
addmissiletosighttraces( var_0 )
{
    self.team = var_0;
    level.missilesforsighttraces[level.missilesforsighttraces.size] = self;
    self waittill( "death" );
    var_1 = [];

    foreach ( var_3 in level.missilesforsighttraces )
    {
        if ( var_3 != self )
            var_1[var_1.size] = var_3;
    }

    level.missilesforsighttraces = var_1;
}

// --- maps/mp/_utility::currentactivevehiclecount ---
currentactivevehiclecount( var_0 )
{
    if ( !isdefined( var_0 ) )
        var_0 = 0;

    var_1 = var_0;

    if ( isdefined( level.helis ) )
        var_1 += level.helis.size;

    if ( isdefined( level.littlebirds ) )
        var_1 += level.littlebirds.size;

    if ( isdefined( level.ugvs ) )
        var_1 += level.ugvs.size;

    return var_1;
}

// --- maps/mp/gametypes/_weapons::isaltmodeweapon ---
isaltmodeweapon( var_0 )
{
    if ( var_0 == "none" )
        return 0;

    return weaponinventorytype( var_0 ) == "altmode";
}

// --- maps/mp/gametypes/sd::bombtimerwait ---
bombtimerwait()
{
    level endon( "game_ended" );
    level endon( "bomb_defused" );
    var_0 = level.bombtimer * 1000 + gettime();
    setdvar( "ui_bomb_timer_endtime", var_0 );
    level thread handlehostmigration( var_0 );
    maps\mp\gametypes\_hostmigration::waitlongdurationwithgameendtimeupdate( level.bombtimer );
}

// --- maps/mp/gametypes/sd::handlehostmigration ---
handlehostmigration( var_0 )
{
    level endon( "game_ended" );
    level endon( "bomb_defused" );
    level endon( "game_ended" );
    level endon( "disconnect" );
    level waittill( "host_migration_begin" );
    var_1 = maps\mp\gametypes\_hostmigration::waittillhostmigrationdone();

    if ( var_1 > 0 )
        setdvar( "ui_bomb_timer_endtime", var_0 + var_1 );
}

// --- maps/mp/killstreaks/_remotemissile::getbestspawnpoint ---
getbestspawnpoint( var_0 )
{
    var_1 = [];

    foreach ( var_3 in var_0 )
    {
        var_3.validplayers = [];
        var_3.spawnscore = 0;
    }

    foreach ( var_6 in level.players )
    {
        if ( !maps\mp\_utility::isreallyalive( var_6 ) )
            continue;

        if ( var_6.team == self.team )
            continue;

        if ( var_6.team == "spectator" )
            continue;

        var_7 = 999999999;
        var_8 = undefined;

        foreach ( var_3 in var_0 )
        {
            var_3.validplayers[var_3.validplayers.size] = var_6;
            var_10 = distance2d( var_3.targetent.origin, var_6.origin );

            if ( var_10 <= var_7 )
            {
                var_7 = var_10;
                var_8 = var_3;
            }
        }

        var_8.spawnscore += 2;
    }

    var_13 = var_0[0];

    foreach ( var_3 in var_0 )
    {
        foreach ( var_6 in var_3.validplayers )
        {
            var_3.spawnscore += 1;

            if ( bullettracepassed( var_6.origin + ( 0.0, 0.0, 32.0 ), var_3.origin, 0, var_6 ) )
                var_3.spawnscore += 3;

            if ( var_3.spawnscore > var_13.spawnscore )
            {
                var_13 = var_3;
                continue;
            }

            if ( var_3.spawnscore == var_13.spawnscore )
            {
                if ( common_scripts\utility::cointoss() )
                    var_13 = var_3;
            }
        }
    }

    return var_13;
}

// --- maps/mp/gametypes/_gameobjects::set3dicon ---
set3dicon( var_0, var_1 )
{
    self.worldicons[var_0] = var_1;
    updateworldicons();
}

