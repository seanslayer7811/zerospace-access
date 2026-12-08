# Starts an AI match and checks the scanner's Home key (camera and mouse), then waits for the`n# game to open the talent window by itself (the mod shuts it), then / and Escape.`n$sp = $PSScriptRoot
Get-Process CrashReportClient -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
& "$sp\rehost.ps1"
$logs = Join-Path $env:LOCALAPPDATA "ZeroSpace Access"
function Dev($cmd, $wait) { Remove-Item "$logs\devresult.txt" -ErrorAction SilentlyContinue; [IO.File]::WriteAllText("$logs\devcmd.txt", $cmd, (New-Object System.Text.UTF8Encoding $false)); $t = 0; while ($t -lt 150 -and -not (Test-Path "$logs\devresult.txt")) { Start-Sleep -Milliseconds 100; $t++ }; $r = if (Test-Path "$logs\devresult.txt") { (Get-Content "$logs\devresult.txt" -Encoding UTF8) -join "`n" } else { "no result" }; Start-Sleep -Milliseconds $wait; $r }
function Tail($mark) { Get-Content "$logs\access.log" -Encoding UTF8 | Select-Object -Skip $mark | Where-Object { $_ -notmatch "Alive:|Garbage|queue: [^0-9]" } | ForEach-Object { $_.Substring(0, [Math]::Min(200, $_.Length)) } }
Add-Type -Namespace W2 -Name C -MemberDefinition @'
[System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)] public struct P { public int X; public int Y; }
[System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)] public struct R { public int L; public int T; public int Rr; public int B; }
[DllImport("user32.dll")] public static extern bool GetCursorPos(out P p);
[DllImport("user32.dll")] public static extern bool GetClientRect(System.IntPtr h, out R r);
[DllImport("user32.dll")] public static extern bool ClientToScreen(System.IntPtr h, ref P p);
'@
Start-Sleep 3
"start: " + (Dev 'press Start Game' 1000)
Start-Sleep 25
& "$sp\holdkey.ps1" -Vk 0x0D -Ms 0 | Out-Null
Start-Sleep 4
$cam = 'lua local pc=FindFirstOf("RTSSamplePlayerController_C") local c=pc:GetCameraCenter() return string.format("%.0f,%.0f",c.X,c.Y)'
"--- Page Down, Page Down, Home"
"camera before: " + (Dev $cam 200)
$mark = (Get-Content "$logs\access.log").Count
& "$sp\holdkey.ps1" -Vk 0x22 -Ms 0 | Out-Null; Start-Sleep 1
& "$sp\holdkey.ps1" -Vk 0x22 -Ms 0 | Out-Null; Start-Sleep 1
& "$sp\holdkey.ps1" -Vk 0x24 -Ms 0 | Out-Null; Start-Sleep 2
Tail $mark
"camera after: " + (Dev $cam 200)
$p = Get-Process RTS | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
$c = New-Object W2.C+P; [W2.C]::GetCursorPos([ref]$c) | Out-Null
$r = New-Object W2.C+R; [W2.C]::GetClientRect($p.MainWindowHandle, [ref]$r) | Out-Null
$o = New-Object W2.C+P; [W2.C]::ClientToScreen($p.MainWindowHandle, [ref]$o) | Out-Null
"mouse at $($c.X),$($c.Y); client area $($r.Rr)x$($r.B) at $($o.X),$($o.Y); centre $($o.X + $r.Rr/2),$($o.Y + $r.B/2)"
"--- waiting for the game to open the talent window by itself"
$mark = (Get-Content "$logs\access.log").Count
for ($i = 0; $i -lt 45; $i++) { Start-Sleep 10; if ((Get-Content "$logs\access.log" | Select-Object -Skip $mark) -match "Talent window opened by the game") { break } }
Start-Sleep 3
Tail $mark
"--- slash opens, Escape closes"
$mark = (Get-Content "$logs\access.log").Count
& "$sp\holdkey.ps1" -Vk 0xBF -Ms 0 | Out-Null; Start-Sleep 4
& "$sp\holdkey.ps1" -Vk 0x1B -Ms 0 | Out-Null; Start-Sleep 3
Tail $mark
