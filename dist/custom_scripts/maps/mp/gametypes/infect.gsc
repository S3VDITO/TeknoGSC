// infect.gsc - the OVERRIDE BRIDGE for the stock Infected gametype (TeknoGSC loader).
//
// The engine loads maps/mp/gametypes/infect by token and registers "main" in the script's
// header, so the override must keep every stock entry point with its stock name in the
// stock order - but the bodies are pure delegation. ALL the real gametype logic lives in
// maps/mp/infect_custom.gsc (a new script: no size limit, its own variable budget).
//
// Stock slot budget measured live (gsc_slotdump): infect stack 8040 / code 5394 bytes -
// this bridge compiles to a fraction of that, so the loader accepts the override.
//
// Rollback: delete this file (and infect_custom.gsc) -> the stock gametype returns and
// bots.gsc's own infect hooks take over again (they gate on level.infect_custom_active,
// which only this bridge's target sets).
//
// Source of the stock script this mirrors (entry points, order, signatures):
//   github.com/S3VDITO/iw5-scripts - maps/mp/gametypes/infect.gsc (gsc-tool decompile)

main()
{
	maps\mp\infect_custom::infc_main();
}

initializematchrules()
{
	maps\mp\infect_custom::infc_initializematchrules();
}

onprecachegametype()
{
	maps\mp\infect_custom::infc_onprecachegametype();
}

onstartgametype()
{
	maps\mp\infect_custom::infc_onstartgametype();
}

onplayerconnect()
{
	maps\mp\infect_custom::infc_onplayerconnect();
}

onspawnplayer()
{
	maps\mp\infect_custom::infc_onspawnplayer();
}

getspawnpoint()
{
	return maps\mp\infect_custom::infc_getspawnpoint();
}

choosefirstinfected()
{
	maps\mp\infect_custom::infc_choosefirstinfected();
}

setinitialtonormalinfected()
{
	maps\mp\infect_custom::infc_setinitialtonormalinfected();
}

onplayerkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 )
{
	maps\mp\infect_custom::infc_onplayerkilled( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9 );
}

onplayerdisconnect()
{
	maps\mp\infect_custom::infc_onplayerdisconnect();
}

onplayereliminated()
{
	maps\mp\infect_custom::infc_onplayereliminated();
}

ondeadevent( var_0 )
{
	maps\mp\infect_custom::infc_ondeadevent( var_0 );
}

ontimelimit()
{
	maps\mp\infect_custom::infc_ontimelimit();
}

updateteamscores()
{
	maps\mp\infect_custom::infc_updateteamscores();
}

setspecialloadouts()
{
	maps\mp\infect_custom::infc_setspecialloadouts();
}
