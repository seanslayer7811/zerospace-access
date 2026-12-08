# Closes the game, installs the mod, relaunches (retrying the startup crash),
# and hosts a map (Total Annihilation by default) through the mod's dev commands.
# Usage: tools\rehost.ps1 [-NoInstall] [-Map 'Versus Tutorial']
# Total Annihilation opens the lobby; 'press Start Game' then starts an AI match.
param([switch]$NoInstall, [string]$Map = 'Total Annihilation')
$ErrorActionPreference='Continue'
$logs = Join-Path $env:LOCALAPPDATA "ZeroSpace Access"
function Dev($cmd, $wait) {
    Remove-Item "$logs\devresult.txt" -ErrorAction SilentlyContinue
    [IO.File]::WriteAllText("$logs\devcmd.txt", $cmd, (New-Object System.Text.UTF8Encoding $false))
    $t = 0; while ($t -lt 150 -and -not (Test-Path "$logs\devresult.txt")) { Start-Sleep -Milliseconds 100; $t++ }
    $r = if (Test-Path "$logs\devresult.txt") { (Get-Content "$logs\devresult.txt" -Encoding UTF8) -join "`n" } else { "no result" }
    Start-Sleep -Milliseconds $wait; $r
}
Get-Process RTS -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { $_.CloseMainWindow() | Out-Null }
Start-Sleep 12
if (Get-Process RTS -ErrorAction SilentlyContinue) { Stop-Process -Name RTS -Force -Confirm:$false; Start-Sleep 5 }
Get-Process CrashReportClient -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
if (-not $NoInstall) {
    $out = powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\..\install.ps1" 2>&1 | Out-String
    if ($out -notmatch 'Installed and verified') { "INSTALL FAILED: $out"; exit 1 }
    "install ok"
}
for ($try = 1; $try -le 3; $try++) {
    Get-Process CrashReportClient -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
    powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\tour.ps1" -KeepOpen -Steps "press Continue" 2>&1 | Out-Null
    if (Get-Process RTS -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }) { break }
    "launch $try crashed at startup, retrying"; Start-Sleep 3
}
Start-Sleep 3
"custom: " + (Dev 'press Custom' 2000)
"host tab: " + (Dev 'press HOST GAME' 4000)
for ($i = 0; $i -lt 10; $i++) { $r = Dev "select $Map" 500; if ($r -match '^selected') { break }; Start-Sleep 1 }
"map: $r"
Dev 'activate' 2000 | Out-Null
"host button: " + (Dev 'select Host Game' 600)
$st = Dev 'state' 300
if ($st -notmatch "^Host Game, starts $Map") { "not on the right button ($st)"; exit 1 }
Dev 'activate' 16000 | Out-Null
"lobby: " + (Dev 'map' 300)
Remove-Item "C:\Program Files (x86)\Steam\steamapps\common\ZeroSpace\Zerospace\Binaries\Win64\steam_appid.txt" -ErrorAction SilentlyContinue

