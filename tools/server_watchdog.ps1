# server_watchdog.ps1 - keep the TeknoGSC server alive for hours: restarts it automatically
# when the script-variable pool exhausts ("exceeded maximum" -> the round drops), and/or on
# a schedule. Run it ONCE alongside the server; leave the window open.
#
#   powershell -ExecutionPolicy Bypass -File tools\server_watchdog.ps1 [-Bots 17] [-MaxHours 6]
#
# The engine wall being watched: the script VARIABLE pool (51200 entries) is allocated once
# at boot and its allocator never reuses freed slots, so with 17 bots the pool exhausts after
# ~1-2 rotations (the round drops with "exceeded maximum number of child0/child1 script
# variables"). A FULL PROCESS RESTART is the only clean reset - this watchdog does exactly
# that, and the map comes back up the same way within ~40 seconds.
param(
    [int]$Bots = 17,
    [int]$MaxHours = 0,          # optional: force a clean restart every N hours (0 = only on pool death)
    [string]$Gametype = "",
    [string]$Map = ""
)
$ErrorActionPreference = "Continue"
$Game = "C:\Games\Call of Duty - Modern Warfare 3"
$Repo = Split-Path -Parent $PSScriptRoot
$cfg = "$Game\admin\Server.cfg"
function Say($m) { Write-Host ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m) }

function Stop-Server {
    Get-Process -Name "iw5mp_server","TeknoMW3_Server_Launcher" -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep 4
}

function Start-Server {
    $args = @("-no_integrity","-enable_rcon","+set","dedicated","2","+set","net_ip","localhost","+set","net_port","27017",
              "+set","net_masterServerPort","27018","+set","net_queryPort","27019","+set","net_authPort","8766",
              "+set","sv_config","Server.cfg")
    if ($Gametype -ne "") { $args += @("+set","g_gametype",$Gametype) }
    if ($Map -ne "")       { $args += @("+set","sv_mapname",$Map) }
    $args += @("+set","bots_add","$Bots","+set","bots_join_ms","500","+start_map_rotate")
    Start-Process -FilePath "$Game\TeknoMW3_Server_Launcher.exe" -ArgumentList $args -WorkingDirectory $Game -WindowStyle Hidden
    Say "server launched (bots $Bots)"
}

Say "watchdog: monitoring the server (bots_add $Bots, restart-on-pool-death)"
# initial bring-up
Get-Process -Name "iw5mp_server","TeknoMW3_Server_Launcher" -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 3
Start-Server
$startAt = Get-Date

while ($true) {
    Start-Sleep 30
    $srv = Get-Process -Name "iw5mp_server" -ErrorAction SilentlyContinue
    if (-not $srv) { Say "server process gone - bringing it back"; Stop-Server; Start-Server; continue }
    if ($MaxHours -gt 0 -and ((Get-Date) - $startAt).TotalHours -ge $MaxHours) {
        Say "scheduled restart ($MaxHours h) - clean pool for the next session"
        Stop-Server; Start-Sleep 3; Start-Server; $startAt = Get-Date
        continue
    }
    # pool-death detection: the engine's Com_Error lands in the hook log
    $hook = "$Game\gsc_hook.log"
    if (Test-Path $hook) {
        $tail = Get-Content $hook -Tail 40 -ErrorAction SilentlyContinue
        if ($tail -match "exceeded maximum number of child") {
            Say "script-variable pool exhausted (the 51200 wall) - clean restart"
            Stop-Server; Start-Sleep 3; Start-Server
        }
    }
}
