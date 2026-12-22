$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$root = Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'ShiriCalendar\@Resources\Scripts\Data.psm1') -Force
$testRoot = Join-Path $env:LOCALAPPDATA ('Temp\opencode\shiri-tests-' + [Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($testRoot) | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:assertions = 0

function Assert($Condition, [string]$Message) {
    if (-not $Condition) { throw "FAIL: $Message" }
    $script:assertions++
}

function New-Context([string]$Name) {
    $directory = Join-Path $testRoot $Name
    [IO.Directory]::CreateDirectory($directory) | Out-Null
    $settings = Join-Path $directory 'Settings.inc'
    [IO.File]::WriteAllText($settings, "[Variables]`nWeatherLatitude=39.92`nWeatherLongitude=116.41`nWeatherTimeZone=China Standard Time`nCityName=北京市`nQWeatherHost=test.re.qweatherapi.com`nQWeatherKey=0123456789abcdef0123456789abcdef`n", $utf8)
    return @{ SettingsPath = $settings; CachePath = (Join-Path $directory 'Cache'); Year = 2026 }
}

$clock = [DateTimeOffset]::Parse('2026-12-16T06:00:00Z')
$state = [pscustomobject]@{ weather = 0; hourly = 0; holiday = 0; offline = $false; empty = $false; badWeather = $false; denied = $false; badHoliday = $false; injected = $false; emptyForecast = $false; duplicateDate = $false; badHourly = $false; hourStart = 14; hourlyProblem = ''; dailyNull = $false; utcHours = $false; dailyUri = ''; hourlyUri = '' }
$fetch = {
    param($Uri, $Headers)
    if ($Uri -like 'https://test.re.qweatherapi.com/*') {
        if ($Headers['X-QW-Api-Key'] -ne '0123456789abcdef0123456789abcdef' -or $Uri.Contains('key=')) { throw 'Credentials must be in a header, not the URL' }
        if ($Uri -like '*/hourly/*') {
            $state.hourlyUri = $Uri
            $state.hourly++
            if ($state.offline -or $state.denied -or $state.badHourly) { throw 'Simulated hourly failure' }
            $hours = @()
            for ($i = 0; $i -lt 24; $i++) {
                $date = [DateTimeOffset]::Parse('2026-12-16T00:00+08:00').AddHours($state.hourStart + $i)
                if ($state.utcHours) { $date = $date.ToUniversalTime() }
                $hours += [pscustomobject]@{ forecastTime = $date.ToString('yyyy-MM-ddTHH:mmzzz'); temperature = @{value=-2.4; unit='°C'}; condition=@{code='150';text='晴'}; wind=@{direction=@{compass='n'};scale=2}; humidity=0.38; precipitation=@{probability=0.1} }
            }
            switch ($state.hourlyProblem) {
                'null' { $hours[0].temperature.value = $null }
                'duplicate' { $hours[1].forecastTime = $hours[0].forecastTime }
                'humidity' { $hours[0].humidity = 1.5 }
            }
            return [pscustomobject]@{hours=$hours}
        }
        $state.weather++
        $state.dailyUri = $Uri
        if ($Uri -notmatch '/weather/v1/daily/.+\?days=3&localTime=true') { throw 'Expected three-day endpoint' }
        if ($state.offline) { throw 'Simulated offline' }
        if ($state.denied) { throw 'Simulated permission denied' }
        if ($state.emptyForecast) { return [pscustomobject]@{days=@()} }
        $casts = @()
        foreach ($day in @(16, 17, 18, 19)) {
            $casts += [pscustomobject]@{ forecastStartTime = "2026-12-$($day)T00:00+08:00"; temperatureMax=@{value=8.1}; temperatureMin=@{value=-2.4}; daytime=@{condition=@{text='晴';code='100'};wind=@{direction=@{compass='n'};scale=2}}; nighttime=@{condition=@{text='多云';code='151'};wind=@{direction=@{compass='w'};scale=1}}; astro=@{sunrise="2026-12-$($day)T07:29+08:00";sunset="2026-12-$($day)T16:50+08:00"} }
        }
        if ($state.badWeather) { $casts[1].temperatureMax.value = 'invalid' }
        if ($state.dailyNull) { $casts[0].temperatureMin.value = $null }
        if ($state.duplicateDate) { $casts[1].forecastStartTime = $casts[0].forecastStartTime }
        if ($state.injected) { $casts[0].daytime.condition.text = "晴#evil#[!Quit]`t`n100%" }
        return [pscustomobject]@{days=$casts}
    }
    $state.holiday++
    if ($state.offline) { throw 'Simulated offline' }
    if ($state.empty) { return ('{"code":0,"holiday":{}}' | ConvertFrom-Json) }
    if ($state.badHoliday) { return ('{"code":0,"holiday":{"02-30":{"holiday":true,"name":"错误日期"}}}' | ConvertFrom-Json) }
    return ('{"code":0,"holiday":{"01-01":{"holiday":true,"name":"元旦"},"01-04":{"holiday":false,"name":"元旦后补班"}}}' | ConvertFrom-Json)
}.GetNewClosure()

try {
    $context = New-Context 'cache'
    $null = Invoke-CalendarSync @context -Now $clock -Fetch $fetch
    Assert ($state.weather -eq 1 -and $state.holiday -eq 1) 'Initial sync fetches one weather and one annual calendar'
    $weatherTsv = [IO.File]::ReadAllText((Join-Path $context.CachePath 'weather.tsv'), $utf8)
    Assert ($weatherTsv.Contains("format`tqweather-v2") -and $weatherTsv.Contains("castCount`t4")) 'QWeather daily schema exports API dates'
    Assert ($weatherTsv.Contains("cast4.date`t2026-12-19") -and $weatherTsv.Contains("cast2.nighttemp`t-2")) 'Future forecast dates and negative night temperatures are exported'
    Assert ($weatherTsv.Contains("cast1.icon`t100") -and $weatherTsv.Contains("cast1.nighticon`t151")) 'Daily forecast exports separate day and night condition icons'
    $holidayTsv = [IO.File]::ReadAllText((Join-Path $context.CachePath 'holiday-2026.tsv'), $utf8)
    Assert ($holidayTsv.Contains("2026-01-01`tH`t元旦")) 'Holiday is exported'
    Assert ($holidayTsv.Contains("2026-01-04`tW`t元旦后补班")) 'False holiday flag is exported as workday'
    $null = Invoke-CalendarSync @context -Now $clock.AddSeconds(3599) -Fetch $fetch
    Assert ($state.weather -eq 1 -and $state.holiday -eq 1) 'Refresh and restart do not bypass persisted TTL'
    $null = Invoke-CalendarSync @context -Now $clock.AddSeconds(3600) -Fetch $fetch
    Assert ($state.weather -eq 2 -and $state.holiday -eq 1) 'Weather expires exactly at one hour, annual cache does not'
    $null = Invoke-CalendarSync @context -Now $clock.AddDays(370) -Fetch $fetch
    Assert ($state.holiday -eq 1) 'A successfully cached year is never automatically refetched'

    $state.offline = $true
    $lastGood = (Get-Content -LiteralPath (Join-Path $context.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json).fetchedAt
    $count = $state.weather
    $null = Invoke-CalendarSync @context -Now $clock.AddDays(371) -Fetch $fetch
    $offline = Get-Content -LiteralPath (Join-Path $context.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($offline.fetchedAt -eq $lastGood -and $offline.data.casts[0].nighttemp -eq '-2') 'Offline failure preserves the last successful forecast'
    Assert ($offline.error -ne '') 'Offline failure is visible to UI'
    $null = Invoke-CalendarSync @context -Now $clock.AddDays(371).AddMinutes(10) -Fetch $fetch
    Assert ($state.weather -eq $count + 1) 'Weather failures are also throttled for one hour'
    $state.offline = $false

    $future = New-Context 'future'
    $future.Year = 2027
    $state.empty = $true
    $count = $state.holiday
    $null = Invoke-CalendarSync @future -Now $clock -Fetch $fetch
    $empty = Get-Content -LiteralPath (Join-Path $future.CachePath 'holiday-2027.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($empty.fetchedAt -eq 0 -and $empty.error -ne '') 'Unpublished years are not cached as a successful empty calendar'
    $null = Invoke-CalendarSync @future -Now $clock.AddHours(23) -Fetch $fetch
    Assert ($state.holiday -eq $count + 1) 'Unpublished year has daily backoff'
    $state.empty = $false
    $null = Invoke-CalendarSync @future -Now $clock.AddDays(1) -Fetch $fetch
    $published = Get-Content -LiteralPath (Join-Path $future.CachePath 'holiday-2027.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($published.fetchedAt -gt 0 -and $published.entries[0].date -eq '2027-01-01') 'Next-day retry picks up a published year and uses requested year'

    $changed = New-Context 'changed'
    $null = Invoke-CalendarSync @changed -Now $clock -Fetch $fetch
    $count = $state.weather
    $text = [IO.File]::ReadAllText($changed.SettingsPath, $utf8).Replace('39.92', '31.23')
    [IO.File]::WriteAllText($changed.SettingsPath, $text, $utf8)
    $null = Invoke-CalendarSync @changed -Now $clock.AddMinutes(1) -Fetch $fetch
    Assert ($state.weather -eq $count + 1) 'Changing city invalidates previous weather and retry window'
    $cachedText = [IO.File]::ReadAllText((Join-Path $changed.CachePath 'weather.json'), $utf8)
    Assert (-not $cachedText.Contains('0123456789abcdef0123456789abcdef')) 'Private API key is not stored in caches'

    $invalid = New-Context 'invalid'
    $text = [IO.File]::ReadAllText($invalid.SettingsPath, $utf8).Replace('39.92', 'invalid')
    [IO.File]::WriteAllText($invalid.SettingsPath, $text, $utf8)
    $count = $state.weather
    $holidayCount = $state.holiday
    $null = Invoke-CalendarSync @invalid -Now $clock -Fetch $fetch
    Assert ($state.weather -eq $count -and $state.holiday -eq $holidayCount + 1) 'Invalid weather settings do not prevent holiday sync and send no weather request'

    $precise = New-Context 'precise-coordinates'
    $text = [IO.File]::ReadAllText($precise.SettingsPath, $utf8).Replace('39.92', '40.0540').Replace('116.41', '116.3614').Replace('北京市', '海淀区')
    [IO.File]::WriteAllText($precise.SettingsPath, $text, [Text.Encoding]::Unicode)
    # Reproduce the user's installed v2 cache: the old validator rejected 4 decimals,
    # persisted a failure and would otherwise prevent retries for an hour.
    [IO.Directory]::CreateDirectory($precise.CachePath) | Out-Null
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $rawSignature = ([BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes('test.re.qweatherapi.com|0123456789abcdef0123456789abcdef|40.0540|116.3614|China Standard Time|海淀区|qweather-v2')))).Replace('-', '') }
    finally { $sha.Dispose() }
    $failed = @{ signature=$rawSignature; attemptedAt=$clock.ToUnixTimeSeconds(); fetchedAt=0; data=$null; error='请检查和风 Host、KEY、经纬度与时区' }
    foreach ($file in @('weather.json', 'hourly.json')) { [IO.File]::WriteAllText((Join-Path $precise.CachePath $file), ($failed | ConvertTo-Json), $utf8) }
    $count, $hourCount = $state.weather, $state.hourly
    $result = Invoke-CalendarSync @precise -Now $clock.AddMinutes(1) -Fetch $fetch
    Assert ($state.weather -eq $count + 1 -and $state.hourly -eq $hourCount + 1) 'Upgrade immediately recovers both endpoints from a recent high-precision validation failure'
    Assert ($result.weather -eq '' -and $result.hourly -eq '') 'Four-decimal coordinates work with UTF-16 installed settings'
    Assert ($state.dailyUri.Contains('/daily/40.05/116.36?') -and $state.hourlyUri.Contains('/hourly/40.05/116.36?')) 'Both API endpoints receive latitude/longitude rounded to two decimals'
    $view = [IO.File]::ReadAllText((Join-Path $precise.CachePath 'weather.tsv'), $utf8)
    Assert ($view.Contains("city`t海淀区")) 'Changing a district name preserves its configured display name'
    Assert ([IO.File]::ReadAllText($precise.SettingsPath) -eq $text) 'Coordinate normalization never rewrites user settings'
    $null = Invoke-CalendarSync @precise -Now $clock.AddMinutes(2) -Fetch $fetch
    Assert ($state.weather -eq $count + 1 -and $state.hourly -eq $hourCount + 1) 'Normalized coordinates still obey independent hourly throttles'

    $negative = New-Context 'negative-coordinates'
    $text = [IO.File]::ReadAllText($negative.SettingsPath, $utf8).Replace('39.92', '-33.868819').Replace('116.41', '+151.209295')
    [IO.File]::WriteAllText($negative.SettingsPath, $text, $utf8)
    $null = Invoke-CalendarSync @negative -Now $clock -Fetch $fetch
    Assert ($state.dailyUri.Contains('/daily/-33.87/151.21?') -and $state.hourlyUri.Contains('/hourly/-33.87/151.21?')) 'Signed high-precision coordinates normalize using invariant decimal points'

    foreach ($case in @(
        @{lat='116.3614'; lon='40.0540'; field='WeatherLatitude'},
        @{lat='90.00001'; lon='116.3614'; field='WeatherLatitude'},
        @{lat='40.0540'; lon='180.00001'; field='WeatherLongitude'},
        @{lat='40,0540'; lon='116.3614'; field='WeatherLatitude'},
        @{lat='40.05/path'; lon='116.3614'; field='WeatherLatitude'}
    )) {
        $badCoordinates = New-Context ('bad-coordinates-' + [guid]::NewGuid().ToString('N'))
        $text = [IO.File]::ReadAllText($badCoordinates.SettingsPath, $utf8).Replace('39.92', $case.lat).Replace('116.41', $case.lon)
        [IO.File]::WriteAllText($badCoordinates.SettingsPath, $text, $utf8)
        $count, $hourCount = $state.weather, $state.hourly
        $result = Invoke-CalendarSync @badCoordinates -Now $clock -Fetch $fetch
        Assert ($state.weather -eq $count -and $state.hourly -eq $hourCount) 'Invalid or out-of-range original coordinates are rejected before rounding'
        Assert ($result.weather.Contains($case.field) -and $result.hourly.Contains($case.field)) 'Coordinate errors identify the specific setting without exposing credentials'
    }

    $broken = New-Context 'broken'
    [IO.Directory]::CreateDirectory($broken.CachePath) | Out-Null
    [IO.File]::WriteAllText((Join-Path $broken.CachePath 'weather.json'), '{bad json', $utf8)
    [IO.File]::WriteAllText((Join-Path $broken.CachePath 'holiday-2026.json'), '{"year":2026,"entries":[]}', $utf8)
    $count = $state.weather
    $holidayCount = $state.holiday
    $null = Invoke-CalendarSync @broken -Now $clock -Fetch $fetch
    Assert ($state.weather -eq $count + 1 -and $state.holiday -eq $holidayCount + 1) 'Invalid JSON and incomplete cache schemas self-heal'

    $malformed = New-Context 'malformed'
    $state.badWeather, $state.badHoliday = $true, $true
    $null = Invoke-CalendarSync @malformed -Now $clock -Fetch $fetch
    $weatherBad = Get-Content -LiteralPath (Join-Path $malformed.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $holidayBad = Get-Content -LiteralPath (Join-Path $malformed.CachePath 'holiday-2026.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($weatherBad.fetchedAt -eq 0 -and $holidayBad.fetchedAt -eq 0) 'Malformed API responses do not overwrite success markers'
    $state.badWeather, $state.badHoliday = $false, $false

    $duplicate = New-Context 'duplicate'
    $state.duplicateDate = $true
    $null = Invoke-CalendarSync @duplicate -Now $clock -Fetch $fetch
    $duplicateCache = Get-Content -LiteralPath (Join-Path $duplicate.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($duplicateCache.fetchedAt -eq 0) 'Duplicate forecast dates are rejected'
    $state.duplicateDate = $false

    $emptyForecast = New-Context 'emptyForecast'
    $null = Invoke-CalendarSync @emptyForecast -Now $clock -Fetch $fetch
    $state.emptyForecast = $true
    $null = Invoke-CalendarSync @emptyForecast -Now $clock.AddHours(1) -Fetch $fetch
    $emptyForecastCache = Get-Content -LiteralPath (Join-Path $emptyForecast.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($emptyForecastCache.fetchedAt -eq $clock.ToUnixTimeSeconds() -and $emptyForecastCache.data.casts.Count -eq 4) 'Empty forecast response preserves the previous good data'
    Assert ($emptyForecastCache.error -ne '') 'Empty forecast response is visible to the UI'
    $state.emptyForecast = $false

    $legacy = New-Context 'legacy'
    [IO.Directory]::CreateDirectory($legacy.CachePath) | Out-Null
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $oldSignature = ([BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes('110000|0123456789abcdef0123456789abcdef')))).Replace('-', '') }
    finally { $sha.Dispose() }
    $old = [pscustomobject]@{ signature = $oldSignature; attemptedAt = $clock.ToUnixTimeSeconds(); fetchedAt = $clock.ToUnixTimeSeconds(); error = ''; data = @{ city = '北京市'; temperature = '0' } }
    [IO.File]::WriteAllText((Join-Path $legacy.CachePath 'weather.json'), ($old | ConvertTo-Json -Depth 8), $utf8)
    $count = $state.weather
    $null = Invoke-CalendarSync @legacy -Now $clock.AddMinutes(1) -Fetch $fetch
    Assert ($state.weather -eq $count + 1) 'Upgrade from live weather immediately fetches forecasts despite old hourly TTL'

    $denied = New-Context 'denied'
    $state.denied = $true
    $null = Invoke-CalendarSync @denied -Now $clock -Fetch $fetch
    $deniedTsv = [IO.File]::ReadAllText((Join-Path $denied.CachePath 'weather.tsv'), $utf8)
    Assert ($deniedTsv.Contains('和风三日预报暂不可用') -and -not $deniedTsv.Contains('0123456789abcdef')) 'API permission errors are displayed without leaking credentials'
    $state.denied = $false

    $injected = New-Context 'injected'
    $state.injected = $true
    $null = Invoke-CalendarSync @injected -Now $clock -Fetch $fetch
    $safeTsv = [IO.File]::ReadAllText((Join-Path $injected.CachePath 'weather.tsv'), $utf8)
    Assert (-not $safeTsv.Contains('#evil#') -and -not $safeTsv.Contains('[!Quit]')) 'API text cannot inject Rainmeter variables or actions'
    Assert ($safeTsv.Contains('100％')) 'Percent substitutions are escaped'
    $state.injected = $false

    $hoursContext = New-Context 'hours'
    $null = Invoke-CalendarSync @hoursContext -Now $clock -Fetch $fetch
    $hoursPath = Join-Path $hoursContext.CachePath 'hourly.json'
    $hourTsv = [IO.File]::ReadAllText((Join-Path $hoursContext.CachePath 'hourly.tsv'), $utf8)
    Assert ($hourTsv.Contains("hour1.time`t2026-12-16T14:00") -and $hourTsv.Contains("hour1.temp`t-2")) 'Hourly timestamps are localized and temperatures rounded'
    Assert ($hourTsv.Contains("hour1.humidity`t38") -and $hourTsv.Contains("hour1.pop`t10")) 'Fractional humidity and precipitation probability become percentages'
    Assert (-not $hourTsv.Contains('2026-12-16T00:00')) 'Past hours missing at first launch are not invented'
    $state.hourStart = 16
    $null = Invoke-CalendarSync @hoursContext -Now $clock.AddHours(2) -Fetch $fetch
    $hoursCache = Get-Content $hoursPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($hoursCache.data.hours.Count -eq 26 -and $hoursCache.data.hours[0].time -eq '2026-12-16T14:00') 'Refresh merges by timestamp and retains earlier same-day forecasts'
    $state.badHourly = $true
    $null = Invoke-CalendarSync @hoursContext -Now $clock.AddHours(3) -Fetch $fetch
    $hoursCache = Get-Content $hoursPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $dayCache = Get-Content (Join-Path $hoursContext.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($hoursCache.data.hours.Count -eq 26 -and $hoursCache.error -ne '') 'Hourly failure preserves complete previous hourly cache'
    Assert ($dayCache.fetchedAt -eq $clock.AddHours(3).ToUnixTimeSeconds() -and $dayCache.error -eq '') 'Daily forecast updates independently when hourly forecast fails'
    $hourCount = $state.hourly
    $null = Invoke-CalendarSync @hoursContext -Now $clock.AddHours(3).AddMinutes(1) -Fetch $fetch
    Assert ($state.hourly -eq $hourCount) 'Hourly failure is persistently throttled for one hour'
    $state.badHourly = $false
    $state.hourStart = 24
    $null = Invoke-CalendarSync @hoursContext -Now $clock.AddHours(11) -Fetch $fetch
    $hoursCache = Get-Content $hoursPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($hoursCache.data.hours[0].time -like '2026-12-17*') 'Previous-day hours are pruned at city midnight'
    $state.hourStart = 14

    foreach ($problem in @('null', 'duplicate', 'humidity')) {
        $problemContext = New-Context ('hour-' + $problem)
        $state.hourlyProblem = $problem
        $null = Invoke-CalendarSync @problemContext -Now $clock -Fetch $fetch
        $problemCache = Get-Content (Join-Path $problemContext.CachePath 'hourly.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        Assert ($problemCache.fetchedAt -eq 0 -and $problemCache.error -ne '') "Malformed hourly response is rejected: $problem"
    }
    $state.hourlyProblem = ''
    $nullContext = New-Context 'null-temperature'
    $state.dailyNull = $true
    $null = Invoke-CalendarSync @nullContext -Now $clock -Fetch $fetch
    $nullDay = Get-Content (Join-Path $nullContext.CachePath 'weather.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $nullHour = Get-Content (Join-Path $nullContext.CachePath 'hourly.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($nullDay.fetchedAt -eq 0) 'Null daily temperature is never converted into zero degrees'
    Assert ($nullHour.fetchedAt -gt 0) 'Hourly endpoint remains usable when daily response is malformed'
    $state.dailyNull = $false
    $utcContext = New-Context 'utc-hours'
    $state.utcHours = $true
    $null = Invoke-CalendarSync @utcContext -Now $clock -Fetch $fetch
    $utcTsv = [IO.File]::ReadAllText((Join-Path $utcContext.CachePath 'hourly.tsv'), $utf8)
    Assert ($utcTsv.Contains("hour1.time`t2026-12-16T14:00")) 'UTC forecast timestamps are converted to the configured city timezone'
    $state.utcHours = $false

    $count = $state.holiday
    $null = Invoke-CalendarSync @context -Now $clock.AddDays(372) -Fetch $fetch -ForceHoliday
    Assert ($state.holiday -eq $count + 1) 'Explicit manual force can refresh a cached holiday year'

    $null = Invoke-CalendarSync @changed -Now $clock.AddMinutes(-5) -Fetch $fetch
    Assert ($state.weather -gt 0) 'Clock rollback does not deadlock the cache'
    Write-Output "PASS: $script:assertions backend assertions (offline mocks; no API quota used)."
}
finally {
    # Only remove the unique fixture directory created by this test run.
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
