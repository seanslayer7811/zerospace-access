# Developer tool: launches the game with the mod, walks through the menu
# screens with the mod's devcmd channel, and prints a dump of each screen.
# The game must be installed with install.ps1 first. Closes the game at the end.
param(
    # Steps separated by semicolons: "press <label>" or "dump <file>".
    [string] $Steps = "press Continue; dump home.txt; press Campaign; dump campaign.txt; press Galactic War; dump galacticwar.txt; press Versus; dump versus.txt; press Vs. AI; dump vsai.txt; press Custom; dump custom.txt; press Find game; dump findgame.txt; press Replays; dump replays.txt; press Host game; dump hostgame.txt; press Survival (Beta); dump survival.txt; press Learn; dump learn.txt; press Settings; dump settings.txt",
    [int] $StartupSeconds = 95,
    [switch] $KeepOpen
)
$ErrorActionPreference='Stop'
$StepList = $Steps -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
$win64 = "C:\Program Files (x86)\Steam\steamapps\common\ZeroSpace\Zerospace\Binaries\Win64"
$logs = Join-Path $env:LOCALAPPDATA "ZeroSpace Access"
if (-not (Get-Process RTS -ErrorAction SilentlyContinue)) {
    # steam_appid.txt lets the executable start without Steam's launch prompt; the game deletes it on exit.
    Set-Content "$win64\steam_appid.txt" "1605850" -Encoding ascii -NoNewline
    Start-Process "$win64\RTS.exe" -WorkingDirectory $win64
    Start-Sleep -Seconds $StartupSeconds
}
if (-not (Get-Process RTS -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })) { throw "The game did not come up." }
function Dev($cmd, $wait) {
    Remove-Item "$logs\devresult.txt" -ErrorAction SilentlyContinue
    [IO.File]::WriteAllText("$logs\devcmd.txt", $cmd, (New-Object System.Text.UTF8Encoding $false))
    $t = 0
    while ($t -lt 40 -and -not (Test-Path "$logs\devresult.txt")) { Start-Sleep -Milliseconds 100; $t++ }
    $r = if (Test-Path "$logs\devresult.txt") { (Get-Content "$logs\devresult.txt" -Encoding UTF8) -join "; " } else { "no result" }
    Start-Sleep -Milliseconds $wait
    return $r
}
foreach ($step in $StepList) {
    if ($step -like "dump *") {
        $file = $step.Substring(5)
        $r = Dev $step 500
        "=== $file ($r)"
        if (Test-Path "$logs\$file") {
            Get-Content "$logs\$file" -Encoding UTF8 | Select-Object -First 80 | ForEach-Object { if ($_.Length -gt 160) { $_.Substring(0,160) + "..." } else { $_ } }
        }
    } else {
        "--- $step -> $(Dev $step 2500)"
    }
}
if (-not $KeepOpen) {
    Get-Process RTS -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { $_.CloseMainWindow() | Out-Null }
    Start-Sleep 8
    if (Get-Process RTS -ErrorAction SilentlyContinue) { Stop-Process -Name RTS -Force -Confirm:$false }
    Remove-Item "$win64\steam_appid.txt" -ErrorAction SilentlyContinue
}
