Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Settings([string]$Path) {
    $result = @{}
    $section = ''
    foreach ($line in [IO.File]::ReadAllLines($Path, $script:Utf8)) {
        $text = $line.Trim()
        if ($text -match '^\[(.+)\]$') { $section = $Matches[1]; continue }
        if ($section -eq 'Variables' -and $text -notmatch '^;' -and $text -match '^([^=]+)=(.*)$') {
            $result[$Matches[1].Trim()] = $Matches[2].Trim()
        }
    }
    return $result
}

function Write-AtomicText([string]$Path, [string]$Text) {
    $temp = $Path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temp, $Text, $script:Utf8)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temp, $Path) }
    }
    finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Read-Json([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { return $null }
    try { return ([IO.File]::ReadAllText($Path, $script:Utf8) | ConvertFrom-Json) }
    catch { return $null }
}

function Get-Signature([string]$Value) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($script:Utf8.GetBytes($Value)))).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Test-Properties($Value, [string[]]$Names) {
    if ($null -eq $Value) { return $false }
    foreach ($name in $Names) { if (-not $Value.PSObject.Properties[$name]) { return $false } }
    return $true
}

function Test-WeatherState($State, [string]$Signature, [string]$Kind = 'daily') {
    if (-not (Test-Properties $State @('signature', 'attemptedAt', 'fetchedAt', 'data', 'error'))) { return $false }
    if ($State.signature -ne $Signature -or [string]$State.attemptedAt -notmatch '^\d+$' -or [string]$State.fetchedAt -notmatch '^\d+$') { return $false }
    if ($null -ne $State.data) {
        if ($Kind -eq 'daily' -and -not (Test-ForecastData $State.data)) { return $false }
        if ($Kind -eq 'hourly' -and -not (Test-HourlyData $State.data)) { return $false }
    }
    return $true
}

function Test-ForecastData($Data) {
    if (-not (Test-Properties $Data @('city', 'reporttime', 'casts'))) { return $false }
    if ([string]::IsNullOrWhiteSpace([string]$Data.city) -or [string]::IsNullOrWhiteSpace([string]$Data.reporttime)) { return $false }
    if (@($Data.casts).Count -lt 3) { return $false }
    $dates = @{}
    foreach ($cast in $Data.casts) {
        if (-not (Test-Properties $cast @('date', 'dayweather', 'nightweather', 'daytemp', 'nighttemp', 'daywind', 'nightwind', 'daypower', 'nightpower', 'icon', 'nighticon', 'sunrise', 'sunset'))) { return $false }
        $parsed = [datetime]::MinValue
        if (-not [datetime]::TryParseExact([string]$cast.date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsed)) { return $false }
        if ($dates.ContainsKey([string]$cast.date)) { return $false }
        $dates[[string]$cast.date] = $true
        if ([string]$cast.icon -notmatch '^\d{3,4}$' -or [string]$cast.nighticon -notmatch '^\d{3,4}$') { return $false }
        foreach ($field in @('dayweather', 'nightweather', 'daywind', 'nightwind', 'daypower', 'nightpower')) {
            if ([string]::IsNullOrWhiteSpace([string]$cast.$field)) { return $false }
        }
        foreach ($field in @('daytemp', 'nighttemp')) {
            if ([string]$cast.$field -notmatch '^-?\d+(\.\d+)?$') { return $false }
        }
    }
    return $true
}

function Test-HourlyData($Data) {
    if (-not (Test-Properties $Data @('hours')) -or @($Data.hours).Count -eq 0) { return $false }
    $times = @{}
    foreach ($hour in $Data.hours) {
        if (-not (Test-Properties $hour @('time', 'temp', 'icon', 'text', 'wind', 'power', 'humidity', 'pop'))) { return $false }
        $parsed = [datetime]::MinValue
        if (-not [datetime]::TryParseExact([string]$hour.time, 'yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsed)) { return $false }
        if ($parsed.Minute -ne 0 -or $times.ContainsKey([string]$hour.time)) { return $false }
        $times[[string]$hour.time] = $true
        if ([string]$hour.temp -notmatch '^-?\d+(\.\d+)?$' -or [string]$hour.icon -notmatch '^\d{3,4}$') { return $false }
        if ([string]::IsNullOrWhiteSpace([string]$hour.text) -or [string]$hour.power -notmatch '^\d+$') { return $false }
        foreach ($field in @('humidity', 'pop')) {
            if ([string]$hour.$field -notmatch '^\d+(\.\d+)?$' -or [double]$hour.$field -gt 100) { return $false }
        }
    }
    return $true
}

function Invoke-JsonRequest($Uri, $Headers) {
    # PowerShell 5.1 guesses ANSI when JSON lacks a charset. Decode UTF-8 explicitly.
    $request = [Net.HttpWebRequest]::Create($Uri)
    $request.Timeout = 20000
    $request.ReadWriteTimeout = 20000
    $request.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
    $request.UserAgent = 'ShiriCalendar/2.0 (Rainmeter personal desktop)'
    foreach ($key in $Headers.Keys) { $request.Headers[$key] = $Headers[$key] }
    $response = $request.GetResponse()
    try {
        $reader = New-Object IO.StreamReader($response.GetResponseStream(), $script:Utf8)
        try { return ($reader.ReadToEnd() | ConvertFrom-Json) } finally { $reader.Dispose() }
    }
    finally { $response.Dispose() }
}

function Convert-Temperature($Value) {
    if ($null -eq $Value -or [string]$Value -notmatch '^-?\d+(\.\d+)?$') { throw 'Invalid temperature' }
    return [math]::Round([double]$Value).ToString([Globalization.CultureInfo]::InvariantCulture)
}

function Convert-WeatherCoordinate([string]$Value, [string]$Name, [decimal]$Limit) {
    # Map services commonly provide 4-6 decimal places; QWeather v1 takes at most two.
    # Validate the original value before rounding, and never accept separators or URL text.
    $number = [decimal]0
    $style = [Globalization.NumberStyles]::AllowLeadingSign -bor [Globalization.NumberStyles]::AllowDecimalPoint
    if ($Value -notmatch '^[+-]?\d+(\.\d+)?$' -or -not [decimal]::TryParse($Value, $style, [Globalization.CultureInfo]::InvariantCulture, [ref]$number)) {
        throw "$Name 必须填写十进制数字（小数点用英文句点）"
    }
    if ([math]::Abs($number) -gt $Limit) { throw "$Name 超出范围（-$Limit 至 $Limit），请检查经纬度是否填反" }
    return [math]::Round($number, 2, [MidpointRounding]::AwayFromZero).ToString('0.##', [Globalization.CultureInfo]::InvariantCulture)
}

function Convert-QWeatherDaily($Response) {
    if (@($Response.days).Count -lt 3) { throw 'Incomplete daily forecast' }
    $casts = foreach ($day in $Response.days) {
        [pscustomobject]@{
            date = ([DateTimeOffset]::Parse($day.forecastStartTime)).ToString('yyyy-MM-dd')
            dayweather = $day.daytime.condition.text; nightweather = $day.nighttime.condition.text
            daytemp = Convert-Temperature $day.temperatureMax.value
            nighttemp = Convert-Temperature $day.temperatureMin.value
            daywind = $day.daytime.wind.direction.compass; nightwind = $day.nighttime.wind.direction.compass
            daypower = [string]$day.daytime.wind.scale; nightpower = [string]$day.nighttime.wind.scale
            icon = [string]$day.daytime.condition.code; nighticon = [string]$day.nighttime.condition.code
            sunrise = [string]$day.astro.sunrise; sunset = [string]$day.astro.sunset
        }
    }
    return [pscustomobject]@{city = ''; reporttime = ''; casts = @($casts)}
}

function Convert-QWeatherHourly($Response, $Zone) {
    if (@($Response.hours).Count -eq 0) { throw 'Empty hourly forecast' }
    $hours = foreach ($hour in $Response.hours) {
        foreach ($fraction in @($hour.humidity, $hour.precipitation.probability)) {
            if ($null -eq $fraction -or [string]$fraction -notmatch '^\d+(\.\d+)?$' -or [double]$fraction -gt 1) { throw 'Invalid humidity or precipitation probability' }
        }
        [pscustomobject]@{
            time = [TimeZoneInfo]::ConvertTime([DateTimeOffset]::Parse($hour.forecastTime), $Zone).ToString('yyyy-MM-ddTHH:mm')
            temp = Convert-Temperature $hour.temperature.value
            icon = [string]$hour.condition.code; text = [string]$hour.condition.text
            wind = [string]$hour.wind.direction.compass; power = [string]$hour.wind.scale
            humidity = [math]::Round([double]$hour.humidity * 100)
            pop = [math]::Round([double]$hour.precipitation.probability * 100)
        }
    }
    return [pscustomobject]@{hours = @($hours)}
}

function Test-HolidayState($State, [int]$Year) {
    if (-not (Test-Properties $State @('year', 'attemptedAt', 'fetchedAt', 'entries', 'error'))) { return $false }
    if ($State.year -ne $Year -or [string]$State.attemptedAt -notmatch '^\d+$' -or [string]$State.fetchedAt -notmatch '^\d+$') { return $false }
    foreach ($entry in $State.entries) {
        if (-not (Test-Properties $entry @('date', 'holiday', 'name'))) { return $false }
        if ([string]$entry.date -notmatch "^$Year-\d{2}-\d{2}$" -or $entry.holiday -isnot [bool]) { return $false }
    }
    return $true
}

function ConvertTo-SafeText($Value) {
    # Never interpolate API text into Rainmeter actions, variables, or Lua code.
    $text = ([string]$Value) -replace '[\x00-\x1f\x7f]', ' '
    return $text.Replace('#', '＃').Replace('[', '［').Replace(']', '］').Replace('%', '％').Trim()
}

function Write-WeatherView([string]$Path, $State, [string]$CityName, [int]$Offset) {
    $rows = New-Object 'System.Collections.Generic.List[string]'
    $rows.Add("format`tqweather-v2")
    $rows.Add("utcOffsetMinutes`t$Offset")
    $rows.Add("fetchedAt`t$($State.fetchedAt)")
    $rows.Add("attemptedAt`t$($State.attemptedAt)")
    $rows.Add("error`t$(ConvertTo-SafeText $State.error)")
    $displayCity = if ($null -ne $State.data) { $State.data.city } else { $CityName }
    $rows.Add("city`t$(ConvertTo-SafeText $displayCity)")
    if ($null -ne $State.data) {
        $rows.Add("reporttime`t$(ConvertTo-SafeText $State.data.reporttime)")
        $casts = @($State.data.casts | Sort-Object date)
        $rows.Add("castCount`t$($casts.Count)")
        for ($index = 0; $index -lt $casts.Count; $index++) {
            foreach ($field in @('date', 'dayweather', 'nightweather', 'daytemp', 'nighttemp', 'daywind', 'nightwind', 'daypower', 'nightpower', 'icon', 'nighticon', 'sunrise', 'sunset')) {
                $rows.Add("cast$($index + 1).$field`t$(ConvertTo-SafeText $casts[$index].$field)")
            }
        }
    }
    Write-AtomicText $Path (($rows -join "`n") + "`n")
}

function Write-HourlyView([string]$Path, $State, [int]$Offset) {
    $rows = New-Object 'System.Collections.Generic.List[string]'
    $rows.Add("format`tqweather-v2")
    $rows.Add("utcOffsetMinutes`t$Offset")
    $rows.Add("fetchedAt`t$($State.fetchedAt)")
    $rows.Add("attemptedAt`t$($State.attemptedAt)")
    $rows.Add("error`t$(ConvertTo-SafeText $State.error)")
    if ($null -ne $State.data) {
        $hours = @($State.data.hours | Sort-Object time)
        $rows.Add("hourCount`t$($hours.Count)")
        for ($i = 0; $i -lt $hours.Count; $i++) {
            foreach ($field in @('time', 'temp', 'icon', 'text', 'wind', 'power', 'humidity', 'pop')) {
                $rows.Add("hour$($i + 1).$field`t$(ConvertTo-SafeText $hours[$i].$field)")
            }
        }
    }
    Write-AtomicText $Path (($rows -join "`n") + "`n")
}

function Write-HolidayView([string]$Path, $State) {
    $rows = New-Object 'System.Collections.Generic.List[string]'
    $rows.Add("@fetchedAt`t$($State.fetchedAt)")
    $rows.Add("@attemptedAt`t$($State.attemptedAt)")
    $rows.Add("@error`t$(ConvertTo-SafeText $State.error)")
    foreach ($entry in $State.entries) {
        $kind = if ($entry.holiday) { 'H' } else { 'W' }
        $rows.Add("$($entry.date)`t$kind`t$(ConvertTo-SafeText $entry.name)")
    }
    Write-AtomicText $Path (($rows -join "`n") + "`n")
}

function Invoke-CalendarSync {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SettingsPath,
        [Parameter(Mandatory = $true)][string]$CachePath,
        [ValidateRange(1970, 2099)][int]$Year = (Get-Date).Year,
        [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow,
        [scriptblock]$Fetch = { param($Uri, $Headers) Invoke-JsonRequest $Uri $Headers },
        [switch]$ForceHoliday
    )
    [IO.Directory]::CreateDirectory($CachePath) | Out-Null
    $mutexName = 'Local\ShiriCalendar-' + (Get-Signature ([IO.Path]::GetFullPath($CachePath).ToLowerInvariant()))
    $mutex = New-Object Threading.Mutex($false, $mutexName)
    $locked = $false
    try {
        try { $locked = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { return @{ busy = $true } }
        $settings = Read-Settings $SettingsPath
        $epoch = $Now.ToUnixTimeSeconds()
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('China Standard Time')
        $validSettings = $false
        $settingsError = ''
        $lat = $settings['WeatherLatitude']
        $lon = $settings['WeatherLongitude']
        try {
            $lat = Convert-WeatherCoordinate $lat 'WeatherLatitude（纬度）' 90
            $lon = Convert-WeatherCoordinate $lon 'WeatherLongitude（经度）' 180
        } catch { $settingsError = $_.Exception.Message }
        if ($settingsError -eq '') {
            if ($settings['QWeatherHost'] -notmatch '^[a-z0-9-]+(?:\.[a-z0-9-]+)*\.qweatherapi\.com$') { $settingsError = '请检查 QWeatherHost，只填写控制台域名，不带 https:// 或路径' }
            elseif ($settings['QWeatherKey'] -notmatch '^[a-zA-Z0-9]{16,128}$') { $settingsError = '请检查 QWeatherKey，应填写 API KEY 而非凭据 ID' }
            else {
                try {
                    if ($settings['WeatherTimeZone']) { $zone = [TimeZoneInfo]::FindSystemTimeZoneById($settings['WeatherTimeZone']) }
                    $validSettings = $true
                } catch { $settingsError = '请检查 WeatherTimeZone，中国城市使用 China Standard Time' }
            }
        }
        # Canonical coordinates also invalidate the old failed high-precision configuration
        # immediately on upgrade, without bypassing the normal per-hour request limit.
        $signature = Get-Signature ("$($settings['QWeatherHost'])|$($settings['QWeatherKey'])|$lat|$lon|$($settings['WeatherTimeZone'])|$($settings['CityName'])|qweather-v2")
        $offset = [int]$zone.GetUtcOffset($Now).TotalMinutes
        $cityNow = [TimeZoneInfo]::ConvertTime($Now, $zone)
        $headers = @{'X-QW-Api-Key' = $settings['QWeatherKey']}
        $baseUri = 'https://{0}/weather/v1' -f $settings['QWeatherHost']
        $coords = '{0}/{1}' -f $lat, $lon
        $weatherPath = Join-Path $CachePath 'weather.json'
        $weather = Read-Json $weatherPath
        if (-not (Test-WeatherState $weather $signature)) {
            $weather = [pscustomobject]@{ signature = $signature; attemptedAt = 0L; fetchedAt = 0L; data = $null; error = '' }
        }
        # The persisted attempt time also throttles failures and survives Rainmeter restarts.
        if ($weather.attemptedAt -eq 0 -or $epoch -lt $weather.attemptedAt -or ($epoch - $weather.attemptedAt) -ge 3600) {
            $weather.attemptedAt = $epoch
            if (-not $validSettings) {
                $weather.error = $settingsError
            }
            else {
                try {
                    $response = & $Fetch "$baseUri/daily/$($coords)?days=3&localTime=true&lang=zh" $headers
                    $forecast = Convert-QWeatherDaily $response
                    $forecast.city = $settings['CityName']
                    $forecast.reporttime = $cityNow.ToString('yyyy-MM-dd HH:mm')
                    if (-not (Test-ForecastData $forecast)) { throw 'Invalid forecast response' }
                    $weather.data = $forecast
                    $weather.fetchedAt = $epoch
                    $weather.error = ''
                }
                catch {
                    $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { ' HTTP ' + [int]$_.Exception.Response.StatusCode } else { '' }
                    $weather.error = '和风三日预报暂不可用，请检查网络或权限' + $status
                }
            }
            Write-AtomicText $weatherPath ($weather | ConvertTo-Json -Depth 12)
        }
        Write-WeatherView (Join-Path $CachePath 'weather.tsv') $weather $settings['CityName'] $offset

        # Independent hourly state: one endpoint failing never discards the other.
        $hourlyPath = Join-Path $CachePath 'hourly.json'
        $hourly = Read-Json $hourlyPath
        if (-not (Test-WeatherState $hourly $signature 'hourly')) {
            $hourly = [pscustomobject]@{ signature = $signature; attemptedAt = 0L; fetchedAt = 0L; data = $null; error = '' }
        }
        if ($hourly.attemptedAt -eq 0 -or $epoch -lt $hourly.attemptedAt -or ($epoch - $hourly.attemptedAt) -ge 3600) {
            $hourly.attemptedAt = $epoch
            if (-not $validSettings) { $hourly.error = $settingsError }
            else {
                try {
                    $response = & $Fetch "$baseUri/hourly/$($coords)?hours=24&localTime=true&lang=zh" $headers
                    $data = Convert-QWeatherHourly $response $zone
                    if (-not (Test-HourlyData $data)) { throw 'Invalid hourly response' }
                    $merged = @{}
                    if ($null -ne $hourly.data) { foreach ($hour in $hourly.data.hours) { $merged[$hour.time] = $hour } }
                    foreach ($hour in $data.hours) { $merged[$hour.time] = $hour }
                    $start = $cityNow.ToString('yyyy-MM-dd')
                    $end = $cityNow.AddDays(3).ToString('yyyy-MM-dd')
                    $data.hours = @($merged.Values | Where-Object { $_.time -ge $start -and $_.time -lt $end } | Sort-Object time)
                    if (-not (Test-HourlyData $data)) { throw 'Empty current hourly data' }
                    $hourly.data = $data
                    $hourly.fetchedAt = $epoch
                    $hourly.error = ''
                }
                catch {
                    $status = if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { ' HTTP ' + [int]$_.Exception.Response.StatusCode } else { '' }
                    $hourly.error = '和风小时预报暂不可用，请检查网络或权限' + $status
                }
            }
            Write-AtomicText $hourlyPath ($hourly | ConvertTo-Json -Depth 12)
        }
        Write-HourlyView (Join-Path $CachePath 'hourly.tsv') $hourly $offset

        $holidayPath = Join-Path $CachePath "holiday-$Year.json"
        $holiday = Read-Json $holidayPath
        if (-not (Test-HolidayState $holiday $Year)) {
            $holiday = [pscustomobject]@{ year = $Year; attemptedAt = 0L; fetchedAt = 0L; error = ''; entries = @() }
        }
        $holidayDue = $holiday.fetchedAt -eq 0 -and ($holiday.attemptedAt -eq 0 -or $epoch -lt $holiday.attemptedAt -or ($epoch - $holiday.attemptedAt) -ge 86400)
        if ($ForceHoliday -or $holidayDue) {
            $holiday.attemptedAt = $epoch
            try {
                $response = & $Fetch "https://timor.tech/api/holiday/year/$Year/" @{}
                if ($response.code -ne 0 -or $null -eq $response.holiday) { throw 'Invalid holiday response' }
                $entries = @()
                foreach ($property in $response.holiday.PSObject.Properties) {
                    if ($property.Name -notmatch '^\d{2}-\d{2}$') { continue }
                    $date = '{0}-{1}' -f $Year, $property.Name
                    $parsed = [datetime]::MinValue
                    if (-not [datetime]::TryParseExact($date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsed)) { throw 'Invalid holiday date' }
                    $item = $property.Value
                    if ($item.holiday -isnot [bool] -or [string]::IsNullOrWhiteSpace([string]$item.name)) { throw 'Invalid holiday entry' }
                    $entries += [pscustomobject]@{ date = $date; holiday = $item.holiday; name = ConvertTo-SafeText $item.name }
                }
                # Future years may return an empty object. Do not mark it as a successful annual cache.
                if ($entries.Count -eq 0) { $holiday.error = "$Year 年节假日尚未公布或暂无数据" }
                else {
                    $holiday.entries = @($entries | Sort-Object date)
                    $holiday.fetchedAt = $epoch
                    $holiday.error = ''
                }
            }
            catch { $holiday.error = '节假日暂不可用，将于次日重试' }
            Write-AtomicText $holidayPath ($holiday | ConvertTo-Json -Depth 12)
        }
        Write-HolidayView (Join-Path $CachePath "holiday-$Year.tsv") $holiday
        return @{ busy = $false; weather = $weather.error; hourly = $hourly.error; holiday = $holiday.error }
    }
    finally {
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

Export-ModuleMember -Function Invoke-CalendarSync
