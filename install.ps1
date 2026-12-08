# Installs ZeroSpace Access into the game: UE4SS next to the game executable,
# plus the mod's script, bridge DLL and NVDA client. Backs up anything it replaces.
param(
    [string] $GameDir = "C:\Program Files (x86)\Steam\steamapps\common\ZeroSpace",
    # Developer option: Ctrl+R reloads the Lua script in the running game. It froze the game once, so it is off by default.
    [switch] $DevReload
)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$game=Join-Path $GameDir 'Zerospace\Binaries\Win64'
if(-not (Test-Path -LiteralPath (Join-Path $game 'RTS.exe'))){throw "ZeroSpace executable not found under $GameDir"}
if(Get-Process -Name 'RTS' -ErrorAction SilentlyContinue){throw 'The game is running; close it first.'}
if(-not (Test-Path -LiteralPath (Join-Path $root 'build\ZeroSpaceAccess.dll'))){throw 'Run build.cmd first.'}

$payload=Join-Path $root 'build\payload'
if(Test-Path -LiteralPath $payload){Remove-Item -LiteralPath $payload -Recurse -Force}
$scripts=Join-Path $payload 'ue4ss\Mods\ZeroSpaceAccess\Scripts'
New-Item -ItemType Directory -Force -Path $scripts,(Join-Path $payload 'ue4ss\Mods\shared\UEHelpers') | Out-Null
Copy-Item (Join-Path $root 'loader\dwmapi.dll') (Join-Path $payload 'dwmapi.dll')
Copy-Item (Join-Path $root 'loader\ue4ss\UE4SS.dll') (Join-Path $payload 'ue4ss\UE4SS.dll')
Copy-Item (Join-Path $root 'loader\ue4ss\LICENSE') (Join-Path $payload 'ue4ss\LICENSE')
Copy-Item (Join-Path $root 'loader\ue4ss\Mods\shared\UEHelpers\UEHelpers.lua') (Join-Path $payload 'ue4ss\Mods\shared\UEHelpers\UEHelpers.lua')
# ZeroSpace is Unreal 4.27 in the Development configuration (its window title says so).
$settings=Get-Content (Join-Path $root 'loader\ue4ss\UE4SS-settings.ini') -Raw
$settings=$settings.Replace("MajorVersion = `r`n","MajorVersion = 4`r`n").Replace("MinorVersion = `r`n","MinorVersion = 27`r`n")
$settings=$settings.Replace("MajorVersion = `n","MajorVersion = 4`n").Replace("MinorVersion = `n","MinorVersion = 27`n")
$settings=$settings.Replace('DebugBuild =','DebugBuild = true')
if($DevReload){$settings=$settings.Replace('EnableHotReloadSystem = 0','EnableHotReloadSystem = 1')}
$settings=$settings.Replace('SecondsToScanBeforeGivingUp = 120','SecondsToScanBeforeGivingUp = 30')
# EngineTickResolveMethod stays Scan: VTable hangs this game's startup at its first frame.
# UE4SS cannot verify its pointer hash for this game's object hash tables ("detection inconclusive"),
# and FindAllOf through them hung the game thread; the plain object array is iterated instead.
$settings=$settings.Replace('bForceGUObjectArrayForIteration = false','bForceGUObjectArrayForIteration = true')
[IO.File]::WriteAllText((Join-Path $payload 'ue4ss\UE4SS-settings.ini'),$settings)
$modsPath=Join-Path $game 'ue4ss\Mods\mods.txt'
$mods=if(Test-Path -LiteralPath $modsPath){[IO.File]::ReadAllText($modsPath)}else{''}
if($mods -match '(?m)^\s*ZeroSpaceAccess\s*:'){$mods=[regex]::Replace($mods,'(?m)^\s*ZeroSpaceAccess\s*:[^\r\n]*','ZeroSpaceAccess : 1')}
else{$mods=($mods.TrimEnd()+"`r`nZeroSpaceAccess : 1`r`n").TrimStart()}
[IO.File]::WriteAllText((Join-Path $payload 'ue4ss\Mods\mods.txt'),$mods)
Copy-Item (Join-Path $root 'mod\main.lua') $scripts
Copy-Item (Join-Path $root 'build\ZeroSpaceAccess.dll') $scripts
Copy-Item (Join-Path $root 'nvda\nvdaControllerClient.dll') $scripts
Copy-Item (Join-Path $root 'nvda\license.txt') (Join-Path $scripts 'NVDA-controller-license.txt')

$backup=Join-Path $root ('backup\'+(Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $backup -Force | Out-Null
$manifest=@()
foreach($file in Get-ChildItem -LiteralPath $payload -Recurse -File){
    $relative=$file.FullName.Substring($payload.Length+1)
    $destination=Join-Path $game $relative
    $backupFile=Join-Path $backup $relative
    $hadOriginal=Test-Path -LiteralPath $destination
    if($hadOriginal){New-Item -ItemType Directory -Force -Path (Split-Path $backupFile -Parent) | Out-Null;Copy-Item -LiteralPath $destination -Destination $backupFile}
    New-Item -ItemType Directory -Force -Path (Split-Path $destination -Parent) | Out-Null
    # A game that has just closed can keep its DLLs mapped for a few seconds.
    $attempt=0
    while($true){
        try{Copy-Item -LiteralPath $file.FullName -Destination $destination -Force -ErrorAction Stop;break}
        catch{$attempt++;if($attempt -ge 5){throw};Start-Sleep -Seconds 3}
    }
    $expected=(Get-FileHash -LiteralPath $file.FullName).Hash
    if((Get-FileHash -LiteralPath $destination).Hash -ne $expected){throw "Verification failed for $relative"}
    $manifest+=@{file=$destination;sha256=$expected;hadOriginal=$hadOriginal;backup=$backupFile}
}
$manifest | ConvertTo-Json | Set-Content (Join-Path $root 'installed-files.json') -Encoding utf8
Write-Output ("Installed and verified "+$manifest.Count+" files into "+$game)
Write-Output ("Logs: "+(Join-Path $env:LOCALAPPDATA 'ZeroSpace Access')+" and "+(Join-Path $game 'ue4ss\UE4SS.log'))
