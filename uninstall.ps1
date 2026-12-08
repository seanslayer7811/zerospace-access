# Removes every file install.ps1 placed, restoring any it replaced.
$ErrorActionPreference='Stop'
$manifestPath=Join-Path $PSScriptRoot 'installed-files.json'
if(-not (Test-Path -LiteralPath $manifestPath)){throw 'Nothing recorded as installed (installed-files.json missing).'}
if(Get-Process -Name 'RTS' -ErrorAction SilentlyContinue){throw 'The game is running; close it first.'}
$manifest=Get-Content $manifestPath -Raw | ConvertFrom-Json
$removed=0
foreach($entry in $manifest){
    if(Test-Path -LiteralPath $entry.file){
        if($entry.hadOriginal -and (Test-Path -LiteralPath $entry.backup)){Copy-Item -LiteralPath $entry.backup -Destination $entry.file -Force}
        else{Remove-Item -LiteralPath $entry.file -Force}
        $removed++
    }
}
$game=Split-Path ($manifest[0].file) -Parent
while($game -and (Split-Path $game -Leaf) -ne 'Win64'){$game=Split-Path $game -Parent}
if($game){
    foreach($dir in @('ue4ss\Mods\ZeroSpaceAccess\Scripts','ue4ss\Mods\ZeroSpaceAccess','ue4ss\Mods\shared\UEHelpers','ue4ss\Mods\shared','ue4ss\Mods','ue4ss')){
        $full=Join-Path $game $dir
        if((Test-Path -LiteralPath $full) -and -not (Get-ChildItem -LiteralPath $full -Force | Select-Object -First 1)){Remove-Item -LiteralPath $full}
    }
}
Remove-Item -LiteralPath $manifestPath
Write-Output "Removed or restored $removed files."
