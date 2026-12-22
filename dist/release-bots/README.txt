TeknoGSC v0.5.3 - BOTS: Bot Warfare ported to TeknoMW3 dedicated
=====================================================================

WHAT THIS IS
  10 test clients that the dll connects itself (no InfinityScript plugin), joined 5 vs 5, with real
  classes (primary, pistol, perks, a frag and a smoke), driven by a port of ineedbots' Bot Warfare
  for IW5 (https://github.com/ineedbots/iw5_bot_warfare - INeedGames / ineedbots, used with credit):
    * aim + 7 skill presets          bots_skill 0 easy / 1 normal / 2 hard / 10 random / 11..17 BW 1..7
    * weapon handling                fire discipline, reload, ADS, knife, sprint, semi-auto taps
    * objectives                     dom (cap / defend), sd (get bomb, escort, plant, defuse, guard),
                                     hq / koth (cap / defend), camp / follow on every gametype
    * grenades                       cooked frag at the last seen position, blind throws from grenade
                                     waypoints, throw-back; bots_grenade_flee 1 = run from a live grenade
    * chat                           quickmessages on kill / death / grenade / stuck (bots_main_chat)
    * killstreaks                    earned like a player's (uav / predator / helicopter by default, bots_ks_streaks):
                                     UAVs flown, the predator missile remote-steered and detonated, helicopters called
    * waypoints for 36 stock + DLC maps (the loader writes a per-map selector script itself)
    * map rotation                   bots survive a map change: the loader re-delivers the scripts, the pump
                                     re-arms every bot slot for the next map (verified dome -> alpha -> dome)
  Bots fight bots AND humans (bots_play_against_humans 1).

INSTALL (dedicated server only - never put this d3d9.dll into the game client)
  1. Back up your game folder.
  2. Copy d3d9.dll               next to iw5mp_server.exe (overwrite)
  3. Copy custom_scripts\         into the game folder (keep custom_scripts\stock\ as it is)
  4. Copy main\*.dsr              into main\  (TDM / dom / sd / koth / sab / ctf rulesets with 5 armed
                                   default classes; a playlist entry "mp_dome,dom_default,1" picks one)
  5. In admin\Server.cfg:  seta sv_maxclients 14   (10 bots + room for people)
                                   seta bots_add 10       (bot count, 0..maxclients-2) - BOTS ARE OFF UNTIL YOU SET
                                                          THIS (the dll default is 0); admin\Server.cfg.bots-snippet.txt
                                                          has every dvar with a comment (team, balance, skill, streaks...)
  6. Start with Start-Dedicated-Server-Once.bat

SERVER CONFIG (admin\Server.cfg, re-readable at any time from the console / RCON)
  bots_add N                 how many bots to keep connected; 0 = none (default). Raise -> one connect per
                             second, lower -> the surplus is kicked. Never takes the last 2 slots.
  bots_team auto|allies|axis team menu response (auto = autoassign + balancing); bots_balance 1 = 5v5
DVARs (admin\Server.cfg, all optional)
  bots_add 10                 number of bots          bots_skill 1            0 easy / 1 normal / 2 hard / 10 random
  bots_play_against_humans 1  0 = bots never target a human
  bots_main_chat 1            chat                    bots_grenade_flee 1    run from live grenades
  bots_debug 0                0 lifecycle / 1 patrol / 2 targets / 3 diagnostics (gsc_hook.log volume!)

STATS: this Tekno build does not write scripts\games_mp.log even with logfile 2 - gsc_hook.log (next to the exe) is
the bot log; tools/bots_smoke.ps1 in the repo summarises it (kills / shots / errors per run).

LOG (gsc_hook.log):  BOTS: waypoints mp_dome 209 nodes ... BOTS: spawn bot1 ... BOTS: fired bot3 #1 ...
  BOTS: dom flags allies-axis 1-2 ... BOTS: obj bot4 sd planting _b ... BOTS: chat bot2 ...

VERIFIED LIVE (tools/bots_smoke.ps1, 3-8 minute runs, 0 GSC errors each)
  war  mp_dome / mp_alpha / mp_hardhat      dom  mp_dome / mp_seatown     dm  mp_village / mp_dome
  sd   mp_underground                        koth mp_carbon                sab mp_bootleg    ctf mp_lambeth
  rotation dome -> alpha -> dome (1-min timelimit): map 2 = 10 bots re-joined, 229 nodes, fighting
  8-minute stress run (dom, mp_dome): 97 spawns, 224 fired, 89 deaths, 36 flag changes, 68-82 KB log
  Bots kill each other (3-5 kills per bot per life), flags change hands all game, bombs get planted
  and defused, HQs get capped, grenades fly, UAVs are called, they talk.

CHANGES in v0.5.3
  * Map change by score / time limit: the endless kick/connect loop after the change is gone - the bots
    rejoin the next map and fight (verified: dome -> alpha -> dome -> alpha, 0 kicks). bots_manage counts
    distinct client slots, waits 20 s after a map load, kicks only a surplus that persists 6 s; the pump
    reclaims a slot stuck in a non-active state for 15 s.
  * Less stutter: the periodic status-table dump the InfinityScript GameLogger writes to the console is no
    longer mirrored into gsc_hook.log (~1100 of every 2000 lines were that), the per-decision debug lines
    (bots_obj_debug / bots_ks_debug / bots_grenade_debug / bots_chat_debug) default to 0, the log is 3x
    smaller. The log write is still synchronous (an async writer is in the code, opt-in with
    GSC_LOGLINE_ASYNC=1, it could hang a map load in tests - not understood yet).

KNOWN ISSUES (honest - the full list is in the repository README, "Known limits")
  * AC130 / chopper gunner / osprey / airdrop crates / deployables are ported but were not earned in a test
    run (the default streak triple is uav, predator, helicopter - set bots_ks_streaks to try them).
  * Killcam and the waypoint editor are not ported.
  * ~1 in 5 starts dies at "Starting Server" with eip=00593D33 - an engine bug (null UI dvar),
    happens with the stock d3d9.dll too. Start again.
  * A human joining during the first ~15 s (while the bots connect) may be kicked once - join again.
  * The server browser may not count the bots (0/14).
  * Waypoint quality per map is upstream Bot Warfare data, unverified in game on most maps.
  * If you edit the include graph of the scripts, delete custom_scripts\.cache\ (a stale cache made
    the loader build every waypoint file at once - "exceeded maximum number of child1 script variables").
