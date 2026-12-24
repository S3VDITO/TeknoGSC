$src = @"
using System;
using System.Runtime.InteropServices;
public class RPMPOOL {
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, int s, out int r);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
}
"@
Add-Type -TypeDefinition $src
$p = Get-Process iw5mp_server -ErrorAction Stop | Select-Object -First 1
$h = [RPMPOOL]::OpenProcess(0x10, $false, $p.Id)
$script:rok = $false
function ReadMem([IntPtr]$addr, [int]$n) { $b = New-Object byte[] $n; $r = 0; $script:rok = [RPMPOOL]::ReadProcessMemory($h, $addr, $b, $n, [ref]$r); return $b }
function U32([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt32($b, $o) }
$cntB = ReadMem ([IntPtr]0x1BF84D0) 4
$cnt = U32 $cntB 0
$bufB = ReadMem ([IntPtr]0x1BF84CC) 4
$buf = U32 $bufB 0
Write-Output ("pool=0x{0:X8} count={1}" -f $buf, $cnt)
$dump = ReadMem ([IntPtr]$buf) 65536
if (-not $script:rok) { Write-Output "read failed"; exit 1 }
$out = "pool=0x{0:X8} count={1}`r`n" -f $buf, $cnt
for ($i = 0; $i -lt 65536; $i += 4) { $out += ("{0:X4} {1:X8}`r`n" -f $i, (U32 $dump $i)) }
[IO.File]::WriteAllText("$env:TEMP\scriptpool.txt", $out)
Write-Output "dumped"
[RPMPOOL]::CloseHandle($h) | Out-Null
