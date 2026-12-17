[CmdletBinding()]
param(
    [string]$SkinsPath,
    [string]$RainmeterPath,
    [switch]$NoActivate
)
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'ShiriCalendar'
if (-not (Test-Path (Join-Path $source 'Calendar.ini'))) { throw 'Missing ShiriCalendar/Calendar.ini. Extract the full ZIP first.' }

if (-not $RainmeterPath) {
    $running = Get-Process Rainmeter -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($running) { $RainmeterPath = $running.Path }
    if (-not $RainmeterPath) {
        foreach ($candidate in @("$env:ProgramFiles\Rainmeter\Rainmeter.exe", "${env:ProgramFiles(x86)}\Rainmeter\Rainmeter.exe")) {
            if (Test-Path -LiteralPath $candidate) { $RainmeterPath = $candidate; break }
        }
    }
}
if (-not $RainmeterPath -or -not (Test-Path -LiteralPath $RainmeterPath)) {
    throw 'Rainmeter was not found. Install Rainmeter 4.5+ from https://www.rainmeter.net/ or use -RainmeterPath.'
}

if (-not $SkinsPath) {
    $candidates = @((Join-Path (Split-Path $RainmeterPath -Parent) 'Rainmeter.ini'), (Join-Path $env:APPDATA 'Rainmeter\Rainmeter.ini'))
    foreach ($ini in $candidates) {
        if (-not (Test-Path -LiteralPath $ini)) { continue }
        $section = ''
        foreach ($line in [IO.File]::ReadAllLines($ini)) {
            if ($line -match '^\s*\[(.+)\]\s*$') { $section = $Matches[1] }
            if ($section -eq 'Rainmeter' -and $line -match '^\s*SkinPath\s*=\s*(.+)$') {
                $SkinsPath = [Environment]::ExpandEnvironmentVariables($Matches[1].Trim().Trim('"'))
                break
            }
        }
        if ($SkinsPath) { break }
    }
    if (-not $SkinsPath) { $SkinsPath = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rainmeter\Skins' }
}

$destination = Join-Path $SkinsPath 'ShiriCalendar'

function Send-RainmeterBang([string]$Bang) {
    if (-not $RainmeterPath -or -not (Test-Path -LiteralPath $RainmeterPath)) { return }
    Start-Process -FilePath $RainmeterPath -ArgumentList $Bang -WindowStyle Hidden -Wait | Out-Null
}

function Copy-InstalledFile([string]$SourcePath, [string]$TargetPath) {
    for ($attempt = 1; $attempt -le 5; $attempt++) {
        try {
            Copy-Item -LiteralPath $SourcePath -Destination $TargetPath -Force
            return
        }
        catch {
            if ($attempt -eq 5) { throw }
            Start-Sleep -Milliseconds (200 * $attempt)
        }
    }
}

function Migrate-LegacySecrets([string]$InstalledSkin) {
    $legacyPath = Join-Path $InstalledSkin '@Resources\Settings.inc'
    $localPath = Join-Path $InstalledSkin '@Resources\Settings.local.inc'
    if (-not (Test-Path -LiteralPath $legacyPath)) { return }
    $legacy = [IO.File]::ReadAllText($legacyPath)
    $keyMatch = [regex]::Match($legacy, '(?m)^QWeatherKey=(.+?)\s*$')
    if (-not $keyMatch.Success -or [string]::IsNullOrWhiteSpace($keyMatch.Groups[1].Value)) { return }
    $localKeyExists = $false
    if (Test-Path -LiteralPath $localPath) {
        $local = [IO.File]::ReadAllText($localPath)
        $localKeyExists = [regex]::IsMatch($local, '(?m)^QWeatherKey=(.+?)\s*$')
    }
    if ($localKeyExists) { return }
    $credential = ''
    $credentialMatch = [regex]::Match($legacy, '(?m)^QWeatherCredentialId=(.*?)\s*$')
    if ($credentialMatch.Success) { $credential = $credentialMatch.Groups[1].Value }
    $content = '[Variables]' + [Environment]::NewLine
    $content += '; Migrated from the legacy Settings.inc during upgrade.' + [Environment]::NewLine
    $content += 'QWeatherKey=' + $keyMatch.Groups[1].Value + [Environment]::NewLine
    $content += 'QWeatherCredentialId=' + $credential + [Environment]::NewLine
    [IO.Directory]::CreateDirectory((Split-Path $localPath -Parent)) | Out-Null
    [IO.File]::WriteAllText($localPath, $content, [Text.Encoding]::Unicode)
    Write-Output 'Migrated legacy weather credentials to Settings.local.inc.'
}

if ([IO.Path]::GetFullPath($source).TrimEnd('\') -ne [IO.Path]::GetFullPath($destination).TrimEnd('\')) {
    $skinWasActive = $false
    if (-not $NoActivate -and (Get-Process Rainmeter -ErrorAction SilentlyContinue)) {
        Send-RainmeterBang '!DeactivateConfig "ShiriCalendar" "Calendar.ini"'
        $skinWasActive = $true
        Start-Sleep -Milliseconds 500
    }
    [IO.Directory]::CreateDirectory($destination) | Out-Null
    Migrate-LegacySecrets $destination
    try { foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File) {
        $relative = $file.FullName.Substring($source.Length).TrimStart('\')
        # Upgrades must preserve the user's city, key, theme, and cached data.
        if ($relative -like '@Resources\Cache\*') { continue }
        # Never copy the developer's ignored local secrets. On a new install,
        # create a blank local settings file from the tracked example instead.
        if ($relative -eq '@Resources\Settings.local.inc') { continue }
        if ($relative -eq '@Resources\Settings.local.inc.example') {
            $target = Join-Path $destination '@Resources\Settings.local.inc'
            if (-not (Test-Path -LiteralPath $target)) {
                [IO.Directory]::CreateDirectory((Split-Path $target -Parent)) | Out-Null
                Copy-InstalledFile $file.FullName $target
            }
            continue
        }
        $target = Join-Path $destination $relative
        if ($relative -eq '@Resources\Settings.inc' -and (Test-Path -LiteralPath $target)) {
            # Add missing provider/dashboard settings, preserving existing values/comments.
            $existing = [IO.File]::ReadAllText($target)
            $defaults = [IO.File]::ReadAllText($file.FullName)
            $additions = @()
            foreach ($line in $defaults -split "`r?`n") {
                if ($line -match '^((?:QWeather\w+|Weather\w+|MonitorDrive))=(.*)$') {
                    $name = $Matches[1]
                    if ($existing -notmatch ('(?m)^' + [regex]::Escape($name) + '\s*=')) { $additions += $line }
                }
            }
            if ($additions.Count -gt 0) {
                # Map known legacy Amap cities. Never silently use Beijing for an unknown old city.
                $cities = @{ '110000'='39.92,116.41'; '310000'='31.23,121.47'; '440100'='23.13,113.26'; '440300'='22.55,114.06'; '330100'='30.27,120.15'; '510100'='30.57,104.07'; '420100'='30.59,114.31'; '320100'='32.06,118.80'; '610100'='34.34,108.94' }
                if ($existing -match '(?m)^CityCode=(\d+)\s*$') {
                    $coords = $cities[$Matches[1]]
                    if ($coords) {
                        $lat, $lon = $coords.Split(',')
                        $additions = $additions | ForEach-Object { $_ -replace '^WeatherLatitude=.*', "WeatherLatitude=$lat" -replace '^WeatherLongitude=.*', "WeatherLongitude=$lon" }
                    } else {
                        $additions = $additions | ForEach-Object { $_ -replace '^WeatherLatitude=.*', 'WeatherLatitude=' -replace '^WeatherLongitude=.*', 'WeatherLongitude=' }
                        Write-Warning 'Set WeatherLatitude/WeatherLongitude in Settings.inc for your old city.'
                    }
                }
                $insert = "`r`n; Missing weather/dashboard settings added on upgrade.`r`n" + ($additions -join "`r`n")
                $existing = [regex]::Replace($existing, '(?m)^\[Variables\]\s*$', { param($m) $m.Value.TrimEnd() + $insert }, 1)
                [IO.File]::WriteAllText($target, $existing, [Text.Encoding]::Unicode)
            }
            continue
        }
        [IO.Directory]::CreateDirectory((Split-Path $target -Parent)) | Out-Null
        Copy-InstalledFile $file.FullName $target
    } }
    catch {
        if ($skinWasActive) { Send-RainmeterBang '!ActivateConfig "ShiriCalendar" "Calendar.ini"' }
        throw
    }
}
Write-Output "Installed: $destination"
if (-not $NoActivate) {
    if (-not (Get-Process Rainmeter -ErrorAction SilentlyContinue)) {
        $started = Start-Process -FilePath $RainmeterPath -PassThru
        $null = $started.WaitForInputIdle(10000)
        # A second invocation forwards bangs after the first instance has initialized.
        Write-Output 'Rainmeter is starting. If the widget does not appear, load ShiriCalendar/Calendar.ini in Manage.'
    }
    Start-Process -FilePath $RainmeterPath -ArgumentList '!RefreshApp' -Wait
    Start-Process -FilePath $RainmeterPath -ArgumentList '!ActivateConfig "ShiriCalendar" "Calendar.ini"' -Wait
    Start-Process -FilePath $RainmeterPath -ArgumentList '!Refresh "ShiriCalendar"' -Wait
}
Write-Output 'Weather provider: QWeather. Default: Beijing (39.92,116.41). Edit Settings.inc to change coordinates.'
