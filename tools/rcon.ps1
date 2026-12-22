# tools/rcon.ps1 - a minimal Call of Duty RCON client (the server must run with -enable_rcon and rcon_password set).
#   powershell -File tools\rcon.ps1 -Command "map_rotate" [-Password test123] [-Host 127.0.0.1] [-Port 27017]
param(
    [string]$Command = "status",
    [string]$Password = "test123",
    [string]$Host_ = "127.0.0.1",
    [int]$Port = 27017
)
$udp = New-Object System.Net.Sockets.UdpClient
$udp.Client.ReceiveTimeout = 2000
$udp.Connect($Host_, $Port)
function Send($s) { $b = [Text.Encoding]::ASCII.GetBytes($s); $null = $udp.Send($b, $b.Length) }
Send ("rcon " + $Password + " " + $Command + "`n")
$deadline = (Get-Date).AddSeconds(3)
$out = ""
while ((Get-Date) -lt $deadline) {
    try {
        $ep = New-Object System.Net.IPEndPoint([Net.IPAddress]::Any, 0)
        $async = $udp.BeginReceive($null, $null)
        if ($async.AsyncWaitHandle.WaitOne(500)) { $b = $udp.EndReceive($async, [ref]$ep); $out += [Text.Encoding]::ASCII.GetString($b) } else { $udp.Close(); break }
    } catch { break }
}
$udp.Close()
$out
