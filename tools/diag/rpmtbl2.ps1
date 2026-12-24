$src = @"
using System;
using System.Runtime.InteropServices;
public class RPMT2 {
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, int s, out int r);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
}
"@
Add-Type -TypeDefinition $src
$p = Get-Process iw5mp_server -ErrorAction Stop | Select-Object -First 1
$h = [RPMT2]::OpenProcess(0x10, $false, $p.Id)
$script:rok = $false
function ReadMem([IntPtr]$addr, [int]$n) { $b = New-Object byte[] $n; $r = 0; $script:rok = [RPMT2]::ReadProcessMemory($h, $addr, $b, $n, [ref]$r); return $b }
function U32([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt32($b, $o) }
# scan the table region for nonzero slots and their values; also probe setrank (364) as sanity
foreach ($id in 333, 364, 764, 765, 766, 767) {
  $b = ReadMem ([IntPtr](0x1BF84E4 + $id * 4)) 4
  Write-Output ("A[{0}] = 0x{1:X8} ok={2}" -f $id, (U32 $b 0), $script:rok)
}
[RPMT2]::CloseHandle($h) | Out-Null
