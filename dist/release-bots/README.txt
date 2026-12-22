TeknoGSC v0.6.0 - BOTS + a custom INFECTED gametype for TeknoMW3 dedicated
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
  4. Copy main\*.dsr              into main\  (TDM / dom / sd / koth / sab / ctf / FFA rulesets with 5 armed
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

CUSTOM INFECTED (new in v0.6.0) - the stock Infected rewritten as a GSC gametype
  The stock gametype script (maps/mp/gametypes/infect) is replaced by a 152-byte bridge that delegates
  every stock entry point to maps/mp/infect_custom.gsc - the real gametype, no size limit. To run it:
    * main\infect_default.dsr is shipped; pick the mode in main\default.dspl, e.g. "mp_dome,infect_default,1"
    * every rule is a dvar in admin\Server.cfg (defaults in brackets):
        scr_infect_custom_initial      starting infected, converted by the draft      (2; stock 1)
        scr_infect_custom_survivorhp   survivor max health                           (100)
        scr_infect_custom_zombiespeed  infected speed multiplier                     (1.5; stock 1.0)
        scr_infect_custom_drafttime    seconds before the first draft               (8)
        scr_infect_custom_zombiegun    a gun for the infected - DO NOT: it breaks the knife (none)
        scr_infect_custom_zombieattach its attachment                                ("none")
        scr_infect_custom_roguegun     the last survivor is armed with this           (ac130_105mm_mp; "none" = off)
        scr_infect_custom_rogueammo    rounds for it                                 (2)
  What the bots do in this mode (hard-wired, it is the mode's shape):
    * the infected never shoot - the knife is their weapon, and it KILLS (the victim goes into the
      command: usercmd+0x20); survivors shoot (they do not knife point-blank)
    * bots are never moved between teams mid-round (no balancing in infect)
    * zombies run 1.5x, carry nothing but the knife and a throwing knife - bare-handed IS the point:
      with any firearm in the loadout the engine holds it and '+melee' is a pistol-whip that does
      nothing; with none it draws the knife and the stab kills
  Verified live (mp_dome, 10 bots): chain conversions - an infected knifes a survivor, the converted
  bot knifes the next one; 0 script errors over 6+ minute runs.

CHANGES in v0.6.0
  * The custom Infected gametype (see above): bridge override + infect_custom.gsc, 8 dvars.
  * Joining WHILE the bots connect no longer drops you ("disconnect: transmission error" =
    EXE_ERR_CLIENT_CMD_OVERFLOW): the pump claimed any CS_FREE slot, and a connecting human keeps
    state 0 for a few frames - two clients ended up in one slot. A slot is now taken only when it
    has no state, no userinfo, no address and is not ours (live: slot 8 skipped - it was his).
  * Bot numbering starts over on a map reload (before: bot11..bot20 after a restart).
  * Joining a FRESH server before the bots no longer breaks the round (all gametypes): the stock player-wait
    window used to close on the first bot while nine more were still connecting, and they spawned into a
    running round. The window now stays open until every bot is in.
  * Bots in Infected: the knife kills (before: 205 swings, 0 kills - the victim was only shoved back;
    IW5 takes the knife target from usercmd+0x20 and the stock bot path zeroes it). Survivors shoot
    instead of knifing point-blank (before: 13 knife swings against 3 shots per survivor).
  * The infected never fire and carry no firearm - the knife is their weapon and it is the one
    melee that works for a bot (56dbf79 gave them an empty pistol; it disabled their knife, fixed).
  * No team balancing in infect - a switch there is a death + zombie respawn mid-round.
  * In-game lag: play-time logging cut from ~34 to ~5 lines/s. Every Log() is a synchronous disk write
    on the game thread, and the loader logged every script fetch, every far call and every bot command.
    Diagnostics are now opt-in: set TEKNO_GSC_TRACE=1 (or TEKNO_BOT_TRACE=1) in the server's environment.
  * Survivors reload an empty clip instead of knifing (the melee path is the infected's only), and
    the bots keep the gametype's class in infect (a 'changeclass' used to swap it for an empty one).
  * Bot dispatcher: every string argument is type-checked before it is read (a non-string raised a VM
    type error and left the interpreter cursor corrupt - the 0xc0000005 at iw5mp_server+0xDECA6 that
    the Windows Application log shows for the "silent" server deaths).
  * Infected speed 1.5x through the stock's movespeedscaler path (re-asserted: the stock resets it).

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
  * Infected: the infected do not throw their throwing knife (the grenade brain only throws with no
    target in view; a zombie always has one). They knife.
  * The "silent" server death (0xc0000005 at +0xDECA6) is fixed on a hypothesis: the type-checked
    dispatcher reads match the crash site, and runs went from 2-4 minutes to 6+ minutes - but it has
    not been reproduced and eliminated on purpose. If a server dies with nothing in gsc_hook.log,
    check the Windows Application log for that offset.
  * The FINAL killcam stutters in its last seconds. It is the engine, not a script: the final
    killcam rewinds the killer's archive ring by a hard-coded 5 s (_damage.gsc: recordfinalkillcam
    (5.0, ...)) and then holds for scr_killcam_posttime (2 s, hard-coded) - and on Tekno the archive
    is shorter than on Steam/Plutonium, where the client keeps it. Not fixable in GSC: the missing
    frames are not there to show. Mitigation (stock dvars the scripts read, nobody registers them):
        seta scr_killcam_posttime "0.3"
        seta scr_killcam_time "3.0"
    and do NOT launch with -enable_slow_motion (it stretches the tail and makes it worse).
  * The AC-130 105 mm given to the last survivor was verified being fired by a bot; how it handles in
    a human's hands (it is the gunship gun, no AC-130 camera) has not been play-tested.
  * AC130 / chopper gunner / osprey / airdrop crates / deployables are ported but were not earned in a test
    run (the default streak triple is uav, predator, helicopter - set bots_ks_streaks to try them).
  * Killcam and the waypoint editor are not ported.
  * ~1 in 5 starts dies at "Starting Server" with eip=00593D33 - an engine bug (null UI dvar),
    happens with the stock d3d9.dll too. Start again.
  * The server browser may not count the bots (0/14).
  * Waypoint quality per map is upstream Bot Warfare data, unverified in game on most maps.
  * If you edit the include graph of the scripts, delete custom_scripts\.cache\ (a stale cache made
    the loader build every waypoint file at once - "exceeded maximum number of child1 script variables").
