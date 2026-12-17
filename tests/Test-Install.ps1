$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$sandbox = Join-Path $env:LOCALAPPDATA ('Temp\opencode\shiri-install-' + [Guid]::NewGuid().ToString('N'))
$skins = Join-Path $sandbox 'Skins'
$target = Join-Path $skins 'ShiriCalendar'
$installer = Join-Path $root 'Install.ps1'
$exe = 'C:\Program Files\Rainmeter\Rainmeter.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw 'Set $exe to a local Rainmeter executable before testing.' }
try {
    & $installer -SkinsPath $skins -RainmeterPath $exe -NoActivate
    if (-not (Test-Path (Join-Path $target 'Calendar.ini'))) { throw 'Main skin was not installed' }
    if (-not (Test-Path (Join-Path $target '@Resources\Scripts\CalendarUI.lua'))) { throw 'Supporting scripts were not installed' }
    if (Test-Path (Join-Path $target '@Resources\Cache')) { throw 'Private runtime caches must not be copied' }
    $settings = Join-Path $target '@Resources\Settings.inc'
    $localSettings = Join-Path $target '@Resources\Settings.local.inc'
    if (-not (Test-Path -LiteralPath $localSettings)) { throw 'Installer did not create local settings template' }
    if ([IO.File]::ReadAllText($localSettings) -match '(?m)^QWeatherKey=.+') { throw 'Installer copied a private API key' }
    $custom = "[Variables]`nCityCode=440300`nCityName=深圳`nScale=1.25`n"
    [IO.File]::WriteAllText($settings, $custom, [Text.Encoding]::Unicode)
    $cache = Join-Path $target '@Resources\Cache'
    [IO.Directory]::CreateDirectory($cache) | Out-Null
    [IO.File]::WriteAllText((Join-Path $cache 'keep.txt'), 'cached data')
    [IO.File]::WriteAllText((Join-Path $target 'user-notes.txt'), 'user notes')
    & $installer -SkinsPath $skins -RainmeterPath $exe -NoActivate
    $upgraded = [IO.File]::ReadAllText($settings)
    foreach ($line in @('CityCode=440300','CityName=深圳','Scale=1.25')) { if (-not $upgraded.Contains($line)) { throw 'Upgrade overwrote user settings' } }
    if (-not $upgraded.Contains('WeatherLatitude=22.55') -or -not $upgraded.Contains('WeatherLongitude=114.06')) { throw 'Upgrade failed to migrate legacy city coordinates' }
    if (-not $upgraded.Contains('QWeatherHost=')) { throw 'Upgrade failed to add weather credentials' }
    if (-not $upgraded.Contains('MonitorDrive=C:')) { throw 'Upgrade failed to add dashboard drive setting' }
    if (-not (Test-Path (Join-Path $target '@Resources\Scripts\Dashboard.lua')) -or -not (Test-Path (Join-Path $target '@Resources\Dashboard.inc'))) { throw 'Dashboard components missing from installation' }
    if (-not (Test-Path (Join-Path $target '@Resources\Fonts\qweather-icons.ttf'))) { throw 'Bundled icon font missing' }
    & $installer -SkinsPath $skins -RainmeterPath $exe -NoActivate
    if ([IO.File]::ReadAllText($settings) -ne $upgraded) { throw 'Repeated install should not modify migrated settings' }
    $legacySettings = $upgraded -replace '(?m)^QWeatherKey=.*$', 'QWeatherKey=legacy-key' -replace '(?m)^QWeatherCredentialId=.*$', 'QWeatherCredentialId=legacy-id'
    [IO.File]::WriteAllText($settings, $legacySettings, [Text.Encoding]::Unicode)
    [IO.File]::WriteAllText($localSettings, [IO.File]::ReadAllText((Join-Path $root 'ShiriCalendar\@Resources\Settings.local.inc.example')), [Text.Encoding]::Unicode)
    & $installer -SkinsPath $skins -RainmeterPath $exe -NoActivate
    if (-not [IO.File]::ReadAllText($localSettings).Contains('QWeatherKey=legacy-key')) { throw 'Upgrade failed to migrate a legacy API key' }
    $privateSettings = $upgraded -replace '(?m)^QWeatherKey=.*$', 'QWeatherKey=my-existing-key' -replace '(?m)^MonitorDrive=.*$', 'MonitorDrive=D:'
    [IO.File]::WriteAllText($settings, $privateSettings, [Text.Encoding]::Unicode)
    $privateLocal = "[Variables]`nQWeatherKey=local-existing-key`nQWeatherCredentialId=local-existing-id`n"
    [IO.File]::WriteAllText($localSettings, $privateLocal, [Text.Encoding]::Unicode)
    & $installer -SkinsPath $skins -RainmeterPath $exe -NoActivate
    if ([IO.File]::ReadAllText($settings) -ne $privateSettings) { throw 'Upgrade must preserve an existing QWeather key and monitor drive' }
    if ([IO.File]::ReadAllText($localSettings) -ne $privateLocal) { throw 'Upgrade must preserve local secret settings' }
    if ([IO.File]::ReadAllText((Join-Path $cache 'keep.txt')) -ne 'cached data') { throw 'Upgrade changed the local cache' }
    if ([IO.File]::ReadAllText((Join-Path $target 'user-notes.txt')) -ne 'user notes') { throw 'Upgrade changed unrelated user files' }
    Write-Output 'PASS: 14 installation/upgrade checks. No live Rainmeter profile was changed.'
}
finally {
    if (Test-Path -LiteralPath $sandbox) { Remove-Item -LiteralPath $sandbox -Recurse -Force }
}
