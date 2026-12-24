# tools/bots_smoke.ps1 - start the TeknoMW3 dedicated server once, let the bots run, summarize the logs.
#
#   powershell -ExecutionPolicy Bypass -File tools\bots_smoke.ps1 -Tag p2 -Minutes 4 [-Gametype war] [-Map mp_dome]
#
# Phases pass only when: 0 Sys_Error, 0 "non-string msg", 0 "script error", and the bots killed each other.
# Evidence: <game>\smoke\<tag>\{gsc_hook.log, games_mp.log, Dedicated.log, console.txt, summary.txt}
param(
    [string]$Tag = "run",
    [int]$Minutes = 4,
    [string]$Gametype = "",
    [string]$Map = "",
    [string]$ServerCfg = "Server.cfg",
    [string]$Extra = "",     # extra +set pairs, e.g. -Extra "bots_play_reload 0 bots_debug 0"
    [string]$Dspl = "",       # a one-line playlist for this run, e.g. -Dspl "mp_alpha,TDM_default,1" (default.dspl is backed up and restored)
    [int]$Bots = 10,           # bots_add for this run (the shipped default is 0 = bots off)
    [switch]$NoDeploy
)

$ErrorActionPreference = "Continue"
$Game = "C:\Games\Call of Duty - Modern Warfare 3"
$Repo = Split-Path -Parent $PSScriptRoot
$Out = Join-Path $Game "smoke\$Tag"
New-Item -ItemType Directory -Force -Path $Out | Out-Null

function Say($m) { Write-Host ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m) }

# ---- 1. deploy (unless told not to) ---------------------------------------------------------------
if (-not $NoDeploy) {
    Say "deploy: dist/custom_scripts -> game"
    Copy-Item -Path (Join-Path $Repo "dist\custom_scripts\maps") -Destination (Join-Path $Game "custom_scripts") -Recurse -Force
    # stale compile cache = the loader serves DELETED/RENAMED scripts from it (a file named
    # bots (old flat layout) also blocks creating the bots/ cache DIRECTORY -> new-path scripts
    # silently never load). The loader rebuilds the whole cache from digests, purging is safe.
    $cache = Join-Path $Game "custom_scripts\.cache"
    if (Test-Path $cache) { Remove-Item $cache -Recurse -Force; Say "deploy: purged custom_scripts\.cache" }
    $dll = Join-Path $Repo "dist\d3d9.dll"
    if ((Test-Path $dll) -and ((Get-Item $dll).LastWriteTime -gt (Get-Item (Join-Path $Game "d3d9.dll")).LastWriteTime)) {
        Copy-Item (Join-Path $Game "d3d9.dll") (Join-Path $Game ("d3d9.dll.prev-" + $Tag)) -Force
        Copy-Item $dll (Join-Path $Game "d3d9.dll") -Force
        Say "deploy: new d3d9.dll (previous kept as .prev-$Tag)"
    }
}

# ---- 2. rotate the logs we are going to read -------------------------------------------------------
foreach ($f in @("gsc_hook.log", "scripts\games_mp.log", "logs\Dedicated.log", "server_console.txt")) {
    $p = Join-Path $Game $f
    if (Test-Path $p) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
}

# ---- 3. launch --------------------------------------------------------------------------------------
$dsplPath = Join-Path $Game "main\default.dspl"
$dsplBackup = $null
if ($Dspl -ne "") {
    $dsplBackup = [IO.File]::ReadAllBytes($dsplPath)
    [IO.File]::WriteAllText($dsplPath, $Dspl + "`r`n")
    Say "playlist: $Dspl"
}
$exe = Join-Path $Game "TeknoMW3_Server_Launcher.exe"
$args = @("-no_integrity", "+set", "dedicated", "2", "+set", "net_ip", "localhost", "+set", "net_port", "27017",
          "+set", "net_masterServerPort", "27018", "+set", "net_queryPort", "27019", "+set", "net_authPort", "8766",
          "+set", "sv_config", $ServerCfg)
if ($Gametype -ne "") { $args += @("+set", "g_gametype", $Gametype) }
if ($Map -ne "")       { $args += @("+set", "sv_mapname", $Map) }
$args += @("+set", "bots_add", "$Bots")
if ($Extra -ne "")     { $args += (@("+set") * 0); $toks = $Extra -split '\s+'; for ($i = 0; $i -lt $toks.Length; $i += 2) { if ($i + 1 -lt $toks.Length) { $args += @("+set", $toks[$i], $toks[$i + 1]) } } }
$args += "+start_map_rotate"

Say ("launch: " + ($args -join " "))
$proc = Start-Process -FilePath $exe -ArgumentList $args -WorkingDirectory $Game -PassThru -RedirectStandardOutput (Join-Path $Out "console.txt") -RedirectStandardError (Join-Path $Out "console.err.txt")

# ---- 4. the known 1-in-5 start crash (bug E): eip=00593D33 in the first 20 s -> restart once -----------
Start-Sleep -Seconds 20
$hook = Join-Path $Game "gsc_hook.log"
if ($proc.HasExited -or ((Test-Path $hook) -and (Select-String -Path $hook -Pattern "00593D33" -Quiet))) {
    Say "start crash (bug E, eip=00593D33) - restarting once"
    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
    Start-Sleep -Seconds 3
    Remove-Item $hook -Force -ErrorAction SilentlyContinue
    $proc = Start-Process -FilePath $exe -ArgumentList $args -WorkingDirectory $Game -PassThru -RedirectStandardOutput (Join-Path $Out "console.txt") -RedirectStandardError (Join-Path $Out "console.err.txt")
    Start-Sleep -Seconds 20
}

# ---- 5. run for N minutes, watching for a hang (log not growing for 30 s) -------------------------
Say "running $Minutes min"
$deadline = (Get-Date).AddMinutes($Minutes)
$lastSize = -1; $lastGrow = Get-Date
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 10
    if ($proc.HasExited) { Say "server EXITED early (code $($proc.ExitCode))"; break }
    $size = 0
    foreach ($f in @("gsc_hook.log", "scripts\games_mp.log", "logs\Dedicated.log")) {
        $p = Join-Path $Game $f; if (Test-Path $p) { $size += (Get-Item $p).Length }
    }
    if ($size -ne $lastSize) { $lastSize = $size; $lastGrow = Get-Date }
    elseif (((Get-Date) - $lastGrow).TotalSeconds -gt 30) { Say ("WARN: no log growth for {0:N0} s (server hang?)" -f ((Get-Date) - $lastGrow).TotalSeconds) }
}

# ---- 6. stop ----------------------------------------------------------------------------------------
Say "stopping"
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name "iw5mp_server" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
if ($dsplBackup) { [IO.File]::WriteAllBytes($dsplPath, $dsplBackup); Say "playlist restored" }

# ---- 7. archive + summarize ------------------------------------------------------------------------
foreach ($f in @("gsc_hook.log", "scripts\games_mp.log", "logs\Dedicated.log", "server_console.txt")) {
    $p = Join-Path $Game $f; if (Test-Path $p) { Copy-Item $p (Join-Path $Out (Split-Path $f -Leaf)) -Force }
}
$hookA = Join-Path $Out "gsc_hook.log"; $gmp = Join-Path $Out "games_mp.log"
$S = @()
$S += "smoke $Tag  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  gametype=$Gametype map=$Map minutes=$Minutes"
function Count($file, $pat) { if (Test-Path $file) { (Select-String -Path $file -Pattern $pat -AllMatches | Measure-Object).Count } else { 0 } }
$S += ("Sys_Error            : {0}" -f (Count $hookA "Sys_Error"))
$S += ("stack overflow       : {0}" -f (Count $hookA "Internal script stack overflow"))
$S += ("non-string msg       : {0}" -f (Count $hookA "non-string msg"))
$S += ("script error         : {0}" -f (Count $hookA "script error|Script Error|ERR\] |WARNING\]"))
$S += ("crash eip=           : {0}" -f (Count $hookA "eip=00"))
$S += ("BOTS: stuck          : {0}" -f (Count $hookA "BOTS: stuck"))
$S += ("BOTS: giveup         : {0}" -f (Count $hookA "BOTS: giveup"))
$S += ("BOTS: spawn          : {0}" -f (Count $hookA "BOTS: spawn"))
$S += ("BOTS: join           : {0}" -f (Count $hookA "BOTS: join"))
$S += ("botcmd BAD TYPE      : {0}" -f (Count $hookA "BAD TYPE"))
$S += ("BOTS: fired         : {0}" -f (Count $hookA "BOTS: fired"))
$S += ("BOTS: reload         : {0}" -f (Count $hookA "BOTS: reload"))
$S += ("BOTS: DEATH          : {0}" -f (Count $hookA "BOTS: DEATH"))
$S += ("BOTS: knife          : {0}" -f (Count $hookA "BOTS: knife"))
$S += ("hook log size        : {0:N0} bytes" -f $(if (Test-Path $hookA) { (Get-Item $hookA).Length } else { 0 }))
if (Test-Path $gmp) {
    $k = (Select-String -Path $gmp -Pattern "^K;" | Measure-Object).Count
    $d = (Select-String -Path $gmp -Pattern "^D;" | Measure-Object).Count
    $killers = (Select-String -Path $gmp -Pattern "^K;([^;]*);([^;]*);" | ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique)
    $S += ("games_mp K / D lines: {0} / {1}" -f $k, $d)
    $S += ("distinct killers     : {0}  [{1}]" -f $killers.Count, ($killers -join ", "))
    $init = Select-String -Path $gmp -Pattern "^InitGame" | Select-Object -First 1
    if ($init) { $S += ("InitGame             : " + $init.Line.Substring(0, [Math]::Min(200, $init.Line.Length))) }
}
$S += "--- last 25 hook lines ---"
if (Test-Path $hookA) { $S += (Get-Content $hookA -Tail 25 | ForEach-Object { "  " + $_.Substring(0, [Math]::Min(160, $_.Length)) }) }
$S | Set-Content (Join-Path $Out "summary.txt")
$S | ForEach-Object { Write-Host $_ }
Say "evidence in $Out"
