# Checks mod\main.lua without starting the game: it must parse, and it must
# not touch a global the mod doesn't mean to (a misspelt or undeclared local
# shows up here as a global).
$luac = Join-Path $PSScriptRoot "luac\luac.exe"
$main = Join-Path $PSScriptRoot "..\mod\main.lua"
& $luac -p $main
if (-not $?) { "main.lua does not parse"; exit 1 }
$allowed = '^"(_G|assert|debug|error|next|ExecuteInGameThread|FindAllOf|FindFirstOf|FName|io|ipairs|load|LoopAsync|LoopInGameThreadWithDelay|math|os|package|pairs|pcall|print|RegisterLoadMapPostHook|RegisterLoadMapPreHook|setmetatable|StaticConstructObject|StaticFindObject|string|table|tonumber|tostring|type|utf8)"$'
$globals = & $luac -l -p $main | Select-String '[GS]ETTABUP.*_ENV "' | ForEach-Object { ($_ -split '_ENV ')[1] } | Sort-Object -Unique | Where-Object { $_ -notmatch $allowed }
if ($globals) { "Unexpected globals:"; $globals; exit 1 }
"main.lua parses; no unexpected globals"
