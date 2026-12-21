TeknoGSC - release build (GSC modding for TeknoMW3 dedicated servers, NO bots)
================================================================================

Install
-------
1. Back up your game folder.
2. Copy d3d9.dll            -> next to iw5mp_server.exe  (overwrite)
3. Copy custom_scripts\     -> into the game folder        (so it sits next to iw5mp_server.exe)
4. Start the server with Start-Dedicated-Server-Once.bat (NOT the stock bat: its restart loop
   relaunches the server on every exit and floods instances).

Check the server console / gsc_hook.log: every script shows up as
    [GSC] compiled maps/mp/gametypes/_tweakables.gsc -> NNNN bytes bytecode
    [GSC] loaded maps/mp/_tekno_entry (new script, NNN bytes)

Write your own script
---------------------
Drop a .gsc into custom_scripts\maps\mp\yourmod\ and start it from
custom_scripts\maps\mp\_tekno_entry.gsc::start(). Rules and examples: README.md, docs\GSC_MODDING.md.

Known startup crash (engine, not this loader)
---------------------------------------------
About 1 in 5 starts dies at "Starting Server" with eip=00593D33 (a null UI dvar read during
Com_Frame). Just start again - the second start always works. Not caused by TeknoGSC: it also
happens with the stock d3d9.dll.

Bots
----
The bot work (10 test clients, waypoint patrol) is experimental and NOT in this release.
See examples/bots/ and docs/STATUS.md if you want to try it.
