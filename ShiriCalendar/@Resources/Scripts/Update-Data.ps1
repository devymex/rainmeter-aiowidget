param(
    [ValidateRange(1970, 2099)][int]$Year = (Get-Date).Year,
    [switch]$ForceHoliday
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
try {
    Import-Module (Join-Path $PSScriptRoot 'Data.psm1') -Force
    $resources = Split-Path $PSScriptRoot -Parent
    $result = Invoke-CalendarSync -SettingsPath (Join-Path $resources 'Settings.inc') -CachePath (Join-Path $resources 'Cache') -Year $Year -ForceHoliday:$ForceHoliday
    $result | ConvertTo-Json -Compress
}
catch {
    # Do not echo exceptions: network exception messages can contain the private API key.
    Write-Output '{"error":"Unable to update local cache. Check file permissions and Settings.inc."}'
    exit 1
}
