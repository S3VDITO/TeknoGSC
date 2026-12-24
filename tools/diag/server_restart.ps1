# tools/diag/server_restart.ps1 - THE bulletproof TeknoGSC server restart.
# Kills EVERY Tekno process (server + stale clients - the client holds gsc_hook.log/hangdump
# open and runs its own loader/pump, which poisons logs and bot targets), VERIFIES zero,
# rotates logs, deploys dist\d3d9.dll, starts ONE dedicated server.
# Usage: powershell -ExecutionPolicy Bypass -File tools\diag\server_restart.ps1 [-Bots 13] [-Map mp_dome] [-Gametype war]
param(
    [int]$Bots = 13,
    [string]$Map = "mp_dome",
    [string]$Gametype = "war",
    [switch]$NoDeploy,
    [switch]$NoMono
)
$ErrorActionPreference = "Continue"
$Game = "C:\Games\Call of Duty - Modern Warfare 3"
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

function Say($m) { Write-Host ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m) }

# ---- 1. kill everything Tekno/iw5 (the launcher is a bootstrapper: the REAL server process
# is iw5mp_server.exe, which survives launcher-only kills and holds d3d9.dll + the logs),
# then verify zero (retry up to 5x) ---------------------------------------------------------------
for ($attempt = 1; $attempt -le 5; $attempt++) {
    Get-Process | Where-Object { $_.ProcessName -like "*Tekno*" -or $_.ProcessName -like "*iw5*" } | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    $left = @(Get-Process | Where-Object { $_.ProcessName -like "*Tekno*" -or $_.ProcessName -like "*iw5*" })
    if ($left.Count -eq 0) { Say "processes: 0 (attempt $attempt)"; break }
    Say "still alive: $($left.Count) - retrying ($($left.Id -join ','))"
    $left | Stop-Process -Force -ErrorAction SilentlyContinue
}
$left = @(Get-Process | Where-Object { $_.ProcessName -like "*Tekno*" -or $_.ProcessName -like "*iw5*" })
if ($left.Count -ne 0) { Say "FATAL: processes still alive: $($left.Id -join ',')"; exit 1 }

# ---- 2. rotate logs (only valid AFTER the holders are dead) --------------------------------------
foreach ($f in @("gsc_hook.log", "gsc_hook.hangdump.log", "scripts\games_mp.log")) {
    $p = Join-Path $Game $f
    if (Test-Path $p) {
        try { Remove-Item $p -Force -ErrorAction Stop; Say "rotated $f" }
        catch { Say "WARN: could not remove $f (still locked) - appends will mix" }
    }
}

# ---- 3. deploy the current loader build ----------------------------------------------------------
if (-not $NoDeploy) {
    $src = Join-Path $Repo "dist\d3d9.dll"
    $dst = Join-Path $Game "d3d9.dll"
    if ((Test-Path $src) -and ((Get-Item $src).Length -gt 100000)) {
        $copied = $false
        for ($c = 1; $c -le 4 -and -not $copied; $c++) {
            try { Copy-Item $src $dst -Force -ErrorAction Stop; $copied = $true }
            catch { Say "copy attempt $c failed ($($_.Exception.Message))"; Start-Sleep -Seconds 3 }
        }
        $s = Get-Item $src; $d = Get-Item $dst
        if ($copied -and $d.Length -eq $s.Length -and $d.LastWriteTime -eq $s.LastWriteTime) {
            Say "deployed d3d9.dll ($($d.Length) bytes, $($d.LastWriteTime))"
        } else { Say "FATAL: d3d9.dll deploy verification FAILED (src $($s.LastWriteTime) vs dst $($d.LastWriteTime))"; exit 1 }
    } else { Say "WARN: dist\d3d9.dll missing/stale - using the game's copy" }
}

# ---- 4. start ONE dedicated server ---------------------------------------------------------------
if ($NoMono) { $env:TEKNO_NOMONO = "1"; Say "TEKNO_NOMONO=1 (InfinityScript bridge disabled via IAT hooks)" }
$args = @("-no_integrity", "-enable_rcon", "-enable_b3", "+set", "rcon_password", "test123", "+set", "net_authPort", "8766", "+set", "dedicated", "2", "+set", "net_ip", "localhost",
          "+set", "net_port", "27017", "+set", "net_masterServerPort", "27018",
          "+set", "net_queryPort", "27019", "+set", "net_authPort", "8766",
          "+set", "sv_config", "server.cfg", "+set", "bots_add", "$Bots",
          "+set", "g_gametype", $Gametype, "+set", "sv_mapname", $Map, "+start_map_rotate")
Start-Process -FilePath (Join-Path $Game "TeknoMW3_Server_Launcher.exe") -ArgumentList $args -WorkingDirectory $Game -WindowStyle Minimized
Say "launched: bots_add=$Bots map=$Map gt=$Gametype"
