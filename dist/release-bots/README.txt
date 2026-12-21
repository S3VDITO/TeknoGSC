TeknoGSC v0.4.0 - BOTS preview (10 Bot Warfare-style bots on TeknoMW3 dedicated)
==============================================================================

WHAT THIS IS
  10 test clients that the dll connects itself (no InfinityScript plugin, no Bot Warfare files),
  joined 5 vs 5 by one GSC script, armed, walking the mp_dome waypoint graph (Bot Warfare's A*),
  picking targets, aiming and shooting each other. A human on the server is NOT targeted (dev mode).
  This is a PREVIEW: see KNOWN ISSUES before you run it anywhere serious.

INSTALL (dedicated server only - never put this d3d9.dll into the game client)
  1. Back up your game folder.
  2. Copy d3d9.dll              next to iw5mp_server.exe (overwrite)
  3. Copy custom_scripts\        into the game folder (keep custom_scripts\stock\ as it is)
  4. Copy main\TDM_default.dsr   into main\   (5 armed default classes; without it the bots
                                              spawn with empty hands)
  5. In admin\Server.cfg:  seta sv_maxclients 14   (10 bots + room for people)
  6. Start with Start-Dedicated-Server-Once.bat  (the stock bat's "goto SV" loop relaunches the
     server on every exit and floods instances)

  The console / gsc_hook.log shows, per bot:  [GSC] loaded maps/mp/bots ...  then
     BOTS: join bot1 (team autoassign) / (custom2) ...  BOTS: spawn bot1 team=allies class=custom2
     BOTS: target bot3 -> bot7 ...  BOTS: DEATH bot7 ...

WHAT WORKS (verified live, war on mp_dome, with a human on the server)
  * 10 bots connect, join 5/5, get real classes (m4 / ak47 / scar / mp5 / m16 + pistol + perks)
  * patrol node by node (Bot Warfare graph, A*, stuck + mantle handling)
  * target selection (FOV cone, line of sight, reaction time, memory), smooth aim, fire -> bots die
  * killable, visible on the minimap; 0 GSC errors; gsc_hook.log rotates at 64 MB

KNOWN ISSUES (honest list - details in docs/BOTS_BUGLOG.md in the repo)
  * After a map_restart / map change the bots sit in Spectators and do not rejoin. Restart the
    server for now.
  * Only mp_dome has waypoints (Bot Warfare ships wps_<map>.gsc per map - copy the ones you need
    into custom_scripts\maps\mp\<map>\ and add a load line in bots.gsc).
  * A human joining during the first ~15 s (while the bots connect) may be kicked once with a
    "connect" error - join again. Under investigation (no drop was captured yet).
  * The server browser may not count the bots (0/14). Under investigation.
  * ~1 in 5 starts dies at "Starting Server" with eip=00593D33 - an engine bug (null UI dvar),
    happens with the stock d3d9.dll too. Start again.
  * Bots do not shoot at a human on purpose (dev mode), do not use grenades, killstreaks or
    objectives. The ported Bot Warfare modules for those exist in the repo but are not wired in.

License: GPL-3.0 (in-process compiler: xensik's gsc-tool, GPL-3.0).
