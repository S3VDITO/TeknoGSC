param([int]$TargetPid = 0)
$src = @"
using System;
using System.Runtime.InteropServices;
public class RPM2 {
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int size, out int read);
  [DllImport("kernel32.dll")]
  public static extern bool CloseHandle(IntPtr h);
}
"@
Add-Type -TypeDefinition $src
if ($TargetPid -eq 0) { $p = Get-Process iw5mp_server -ErrorAction Stop | Select-Object -First 1; $TargetPid = $p.Id }
$h = [RPM2]::OpenProcess(0x10, $false, $TargetPid)
if ($h -eq [IntPtr]::Zero) { Write-Output "OpenProcess failed"; exit 1 }
$script:rok = $false
function ReadMem([IntPtr]$addr, [int]$n) { $b = New-Object byte[] $n; $r = 0; $script:rok = [RPM2]::ReadProcessMemory($h, $addr, $b, $n, [ref]$r); return $b }
function U32([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt32($b, $o) }
$b3 = ReadMem ([IntPtr]0x1F17B14) 4; $sid = U32 $b3 0
$b5 = ReadMem ([IntPtr]0x1F3E3DC) 4; $cur = U32 $b5 0
Write-Output ("VM: scriptId=0x{0:X} codecur=0x{1:X8}" -f $sid, $cur)
$lo = $cur - 640; if ($lo -lt 0) { $lo = 0 }
$bb = ReadMem ([IntPtr]$lo) 1280
if ($script:rok) {
  $out = "codecur=$cur base=$lo scriptId=$sid`r`n"
  for ($i = 0; $i -lt 1280; $i += 16) {
    $line = ""
    for ($j = 0; $j -lt 16; $j++) { $line += $bb[$i+$j].ToString("X2") + " " }
    $out += ("{0:X8}: {1}`r`n" -f ($lo + $i), $line.TrimEnd())
  }
  [IO.File]::WriteAllText("$env:TEMP\codecur_dump.txt", $out)
  Write-Output "dumped to $env:TEMP\codecur_dump.txt"
} else { Write-Output "read failed" }
[RPM2]::CloseHandle($h) | Out-Null
