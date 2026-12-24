@echo off
cd /d "C:\Games\Call of Duty - Modern Warfare 3"
del /q gsc_hook.log 2>nul
start "" /b TeknoMW3_Server_Launcher.exe -no_integrity +set dedicated 2 +set net_ip localhost +set net_port 27017 +set net_masterServerPort 27018 +set net_queryPort 27019 +set net_authPort 8766 +set sv_config server.cfg +set g_gametype war +set sv_mapname mp_dome +set bots_add 10 +start_map_rotate %*
exit /b 0
