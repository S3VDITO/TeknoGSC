# tools/diag/varpool_probe.ps1 - live varpool (script variable) usage probe.
# Engine script-variable pool: VA 0x1D87B00, regions of 0xC800 entries x 16 bytes
# (region0 = [0..0xC800), region1 = [0xC800..0x19000)); type byte at +6 == 0x18 = free
# (see allocator 0x4d89b0, free filler 0x4d87b0). "exceeded maximum number of
# parent/child0/child1 script variables" = a region's free chain ran out.
# Also sanity-reads svs.time @0x049EB680 (the hangwatch2 probe address).
$src = @"
using System;
using System.Runtime.InteropServices;
public class RPMVP {
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, int s, out int r);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
}
"@
Add-Type -TypeDefinition $src
$proc = Get-Process TeknoMW3_Server_Launcher -ErrorAction Stop | Select-Object -First 1
$h = [RPMVP]::OpenProcess(0x438, $false, $proc.Id)   # QUERY_LIMITED|QUERY_INFORMATION|VM_READ
if ($h -eq [IntPtr]::Zero) { Write-Output "OpenProcess failed"; exit 1 }
function ReadMem([IntPtr]$addr, [int]$n) { $b = New-Object byte[] $n; $r = 0; $ok = [RPMVP]::ReadProcessMemory($h, $addr, $b, $n, [ref]$r); return @($ok, $b) }
$res = ReadMem ([IntPtr]0x049EB680) 4
if (-not $res[0]) { Write-Output "svs.time read failed"; exit 1 }
$svs = [BitConverter]::ToUInt32($res[1], 0)
Write-Output ("svs.time = {0} (probe OK)" -f $svs)
$res = ReadMem ([IntPtr]0x1D87B00) (0x19000 * 16)
if (-not $res[0]) { Write-Output "varpool read failed"; exit 1 }
$b = $res[1]
$u0 = 0; $u1 = 0
for ($i = 0; $i -lt 0xC800; $i++) { if ($b[$i*16 + 6] -ne 0x18) { $u0++ } }
for ($i = 0xC800; $i -lt 0x19000; $i++) { if ($b[$i*16 + 6] -ne 0x18) { $u1++ } }
Write-Output ("region0 (parent?) used: {0} / 51200 = {1:P1}" -f $u0, ($u0/51200))
Write-Output ("region1 (child)  used: {0} / 51200 = {1:P1}" -f $u1, ($u1/51200))
[RPMVP]::CloseHandle($h) | Out-Null
