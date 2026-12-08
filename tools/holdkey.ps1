# Holds a key in the game window through window messages (keydown with
# auto-repeat, then keyup), as the keyboard would, so it passes the mod's
# window hook first. Optionally brings the window to the front.
param([int]$Vk = 0x26, [int]$Ms = 1500, [switch]$Front)
Add-Type -Namespace W -Name U -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool PostMessage(System.IntPtr h, uint m, System.IntPtr w, System.IntPtr l);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr h);
[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint MapVirtualKey(uint c, uint t);
'@
$p = Get-Process RTS -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { "no game window"; exit 1 }
$h = $p.MainWindowHandle
if ($Front) { [W.U]::SetForegroundWindow($h) | Out-Null; Start-Sleep -Milliseconds 300 }
"foreground is game: " + ([W.U]::GetForegroundWindow() -eq $h)
$scan = [W.U]::MapVirtualKey([uint32]$Vk, 0)
$ext = if ($Vk -ge 0x21 -and $Vk -le 0x28) { 1 -shl 24 } else { 0 }
$down = [IntPtr](1 -bor ($scan -shl 16) -bor $ext)
$rep = [IntPtr](1 -bor ($scan -shl 16) -bor $ext -bor (1 -shl 30))
$up = [IntPtr]([long]1 -bor ($scan -shl 16) -bor $ext -bor (1 -shl 30) -bor ([long]1 -shl 31))
[W.U]::PostMessage($h, 0x100, [IntPtr]$Vk, $down) | Out-Null
$t = 0; while ($t -lt $Ms) { Start-Sleep -Milliseconds 50; $t += 50; [W.U]::PostMessage($h, 0x100, [IntPtr]$Vk, $rep) | Out-Null }
[W.U]::PostMessage($h, 0x101, [IntPtr]$Vk, $up) | Out-Null
"held $Vk for $Ms ms"
