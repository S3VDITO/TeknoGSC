$src = @"
using System;
using System.Runtime.InteropServices;
public class RPMA {
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, int s, out int r);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
}
"@
Add-Type -TypeDefinition $src
$p = Get-Process iw5mp_server -ErrorAction Stop | Select-Object -First 1
$h = [RPMA]::OpenProcess(0x10, $false, $p.Id)
$script:rok = $false
function ReadMem([IntPtr]$addr, [int]$n) { $b = New-Object byte[] $n; $r = 0; $script:rok = [RPMA]::ReadProcessMemory($h, $addr, $b, $n, [ref]$r); return $b }
function U32([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt32($b, $o) }
# builtin method table: A = 0x1BF84E4 + id*4 (methods share the table, id 0x82FC & 0xFFFF?)
$id = 0x82FC
$b = ReadMem ([IntPtr](0x1BF84E4 + ($id -band 0x7FFF) * 4)) 4
$addr = U32 $b 0
Write-Output ("getplayerangles (meth 0x82FC) = 0x{0:X8}" -f $addr)
[RPMA]::CloseHandle($h) | Out-Null
