$src = @"
using System;
using System.Runtime.InteropServices;
public class RPMPS {
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, int s, out int r);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
}
"@
Add-Type -TypeDefinition $src
$p = Get-Process iw5mp_server -ErrorAction Stop | Select-Object -First 1
$h = [RPMPS]::OpenProcess(0x10, $false, $p.Id)
$script:rok = $false
function ReadMem([IntPtr]$addr, [int]$n) { $b = New-Object byte[] $n; $r = 0; $script:rok = [RPMPS]::ReadProcessMemory($h, $addr, $b, $n, [ref]$r); return $b }
function U32([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt32($b, $o) }
function F32([byte[]]$b, [int]$o) { return [BitConverter]::ToSingle($b, $o) }
$ge = ReadMem ([IntPtr](0x018FBB28 + 0 * 0x274 + 0x158)) 4
$gc = U32 $ge 0
Write-Output ("bot0 gclient(ps) = 0x{0:X8}" -f $gc)
$dump = ReadMem ([IntPtr]$gc) 16384
if (-not $script:rok) { Write-Output "read failed"; exit 1 }
$out = "ps=0x{0:X8}`r`n" -f $gc
for ($i = 0; $i -lt 16384; $i += 4) {
  $f = [BitConverter]::ToSingle($dump, $i)
  if ($f -gt -180 -and $f -lt 180 -and $f -ne 0 -and ([Math]::Abs($f) -gt 0.0001)) {
    $out += ("{0:X4} {1}`r`n" -f $i, $f.ToString("F3"))
  }
}
[IO.File]::WriteAllText("$env:TEMP\ps_dump.txt", $out)
Write-Output "dumped $($out.Length) chars"
[RPMPS]::CloseHandle($h) | Out-Null
