# Windows PowerShell 5.1: UTF-8 BOM. Rainmeter INI/INC and Lua entry: UTF-16 LE.
# Native Lua dofile implementation files must remain UTF-8 WITHOUT BOM.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$utf8 = New-Object System.Text.UTF8Encoding($false)
$bom = New-Object System.Text.UTF8Encoding($true)
$unicode = [Text.Encoding]::Unicode
Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    ($_.Extension -in @('.ps1', '.psm1', '.ini', '.inc', '.txt') -or $_.Name -eq 'Calendar.lua') -and $_.FullName -notmatch '[\\/](Cache|dist)[\\/]'
} | ForEach-Object {
    $content = [IO.File]::ReadAllText($_.FullName, $utf8)
    $encoding = if ($_.Extension -in @('.ini', '.inc') -or $_.Name -eq 'Calendar.lua') { $unicode } else { $bom }
    [IO.File]::WriteAllText($_.FullName, $content, $encoding)
}
Write-Output 'Normalized PowerShell to UTF-8 BOM; Rainmeter INI/INC and Lua entry to UTF-16 LE.'
