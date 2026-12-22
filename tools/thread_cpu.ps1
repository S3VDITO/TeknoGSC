# per-thread CPU of iw5mp_server over a sample window: who burns KERNEL time (syscalls) vs user
param([int]$Seconds = 6)
$p = Get-Process iw5mp_server -ErrorAction Stop
$t0 = @{}
foreach ($t in $p.Threads) { $t0[$t.Id] = @($t.PrivilegedProcessorTime.TotalMilliseconds, $t.UserProcessorTime.TotalMilliseconds) }
Start-Sleep -Seconds $Seconds
$p.Refresh()
$rows = foreach ($t in $p.Threads) {
    $o = $t0[$t.Id]; if (-not $o) { continue }
    $k = ($t.PrivilegedProcessorTime.TotalMilliseconds - $o[0]) / ($Seconds * 10)
    $u = ($t.UserProcessorTime.TotalMilliseconds - $o[1]) / ($Seconds * 10)
    [pscustomobject]@{
        TID   = $t.Id
        kernPct = [math]::Round($k, 1)
        userPct = [math]::Round($u, 1)
        totalPct = [math]::Round($k + $u, 1)
        state = "$($t.ThreadState)"
        wait  = "$($t.WaitReason)"
        start = ('0x{0:X}' -f $t.StartAddress.ToInt64())
    }
}
"threads: $($rows.Count)   (kern% = share of ONE core over $Seconds s)"
$rows | Sort-Object totalPct -Descending | Select-Object -First 10 | Format-Table -AutoSize
$tk = ($rows | Measure-Object kernPct -Sum).Sum; $tu = ($rows | Measure-Object userPct -Sum).Sum
"sum: kernel {0:N1}%  user {1:N1}%  -> kernel/user = {2:N1}" -f $tk, $tu, ($tk / [math]::Max($tu, 0.1))
