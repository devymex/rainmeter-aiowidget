[CmdletBinding()]
param(
    [string]$RainmeterPath = 'C:\Program Files\Rainmeter\Rainmeter.exe',
    [string]$SnapshotPath,
    [int]$MonthOffset = 0,
    [ValidateRange(0.8, 2.0)][double]$Scale = 1,
    [switch]$FixtureHourly
)
# Optional integration smoke test. Runs ONLY our copied skin in a temporary profile.
# Never attaches to, exits, or changes an existing user Rainmeter process/profile.
$ErrorActionPreference = 'Stop'
# Rainmeter keys its instance mutex by the INI path. A unique explicit profile
# allows a separate test process without forwarding bangs to the user's instance.
if (-not (Test-Path -LiteralPath $RainmeterPath)) { throw 'Rainmeter executable not found.' }
$root = Split-Path $PSScriptRoot -Parent
$sandbox = Join-Path $env:LOCALAPPDATA ('Temp\opencode\shiri-host-' + [Guid]::NewGuid().ToString('N'))
$skins = Join-Path $sandbox 'Skins'
[IO.Directory]::CreateDirectory($skins) | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'ShiriCalendar') -Destination $skins -Recurse
$testLocalSettings = Join-Path $skins 'ShiriCalendar\@Resources\Settings.local.inc'
$testLocalExample = Join-Path $skins 'ShiriCalendar\@Resources\Settings.local.inc.example'
# Integration tests must work from a clean checkout without importing developer secrets.
if (Test-Path -LiteralPath $testLocalSettings) { Remove-Item -LiteralPath $testLocalSettings -Force }
Copy-Item -LiteralPath $testLocalExample -Destination $testLocalSettings
$testSettings = Join-Path $skins 'ShiriCalendar\@Resources\Settings.inc'
$settingText = [IO.File]::ReadAllText($testSettings) -replace '(?m)^Scale=.*$', ('Scale=' + $Scale.ToString([Globalization.CultureInfo]::InvariantCulture))
[IO.File]::WriteAllText($testSettings, $settingText, [Text.Encoding]::Unicode)
if ($FixtureHourly) {
    # Explicitly marked synthetic data, sandbox only; prevent any API request.
    $uiPath = Join-Path $skins 'ShiriCalendar\@Resources\Scripts\CalendarUI.lua'
    [IO.File]::AppendAllText($uiPath, "`nfunction Sync() end`n", (New-Object Text.UTF8Encoding($false)))
    $cache = Join-Path $skins 'ShiriCalendar\@Resources\Cache'
    [IO.Directory]::CreateDirectory($cache) | Out-Null
    $cityDate = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTimeOffset]::UtcNow, 'China Standard Time').ToString('yyyy-MM-dd')
    $stamp = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $rows = @("format`tqweather-v2", "utcOffsetMinutes`t480", "fetchedAt`t$stamp", "error`tLAYOUT TEST DATA", "hourCount`t24")
    for ($h = 0; $h -lt 24; $h++) {
        $temp = [int][math]::Round(-3 + 6 * [math]::Sin(($h - 6) * [math]::PI / 12))
        $fields = @{time=('{0}T{1:00}:00' -f $cityDate, $h); temp=$temp; icon='102'; text='示例多云'; wind='n'; power='2'; humidity='38'; pop='10'}
        foreach ($key in $fields.Keys) { $rows += "hour$($h + 1).$key`t$($fields[$key])" }
    }
    [IO.File]::WriteAllText((Join-Path $cache 'hourly.tsv'), ($rows -join "`n"), (New-Object Text.UTF8Encoding($false)))
}
$iniPath = Join-Path $sandbox 'Rainmeter.ini'
$ini = @"
[Rainmeter]
SkinPath=$skins\
Logging=1
Debug=1
DisableVersionCheck=1
TrayIcon=0

[ShiriCalendar]
Active=1
WindowX=50
WindowY=50
AlwaysOnTop=1
Draggable=0
ClickThrough=0
"@
[IO.File]::WriteAllText($iniPath, $ini, [Text.Encoding]::Unicode)

# Take two native probes three seconds apart, allowing rate counters to warm up.
# The second probe also checks that the second hand and system values keep updating.
$skinIni = Join-Path $skins 'ShiriCalendar\Calendar.ini'
$content = [IO.File]::ReadAllText($skinIni)
if ($FixtureHourly) { $content = $content.Replace('Text=CALENDAR', 'Text=LAYOUT DEMO') }
$navigate = if ($MonthOffset -eq 0) { '' } else { '[!CommandMeasure MeasureCalendar "MoveMonth(' + $MonthOffset + ')"]' }
$action = 'OnRefreshAction=' + $navigate + '[!Delay 1500][!CommandMeasure MeasureCalendar "HostProbe(1)"][!Delay 3000][!CommandMeasure MeasureCalendar "HostProbe(2)"][!Log "ShiriHostReady" "Notice"]'
$content = $content.Replace('[Rainmeter]', "[Rainmeter]`r`n$action")
[IO.File]::WriteAllText($skinIni, $content, [Text.Encoding]::Unicode)
$entry = Join-Path $skins 'ShiriCalendar\@Resources\Scripts\Calendar.lua'
[IO.File]::AppendAllText($entry, @'

function HostProbe(index)
    local rows = {}
    for _, name in ipairs({'CPU', 'Memory', 'MemoryTotal', 'MemoryPercent', 'DiskRead', 'DiskWrite', 'DiskTotal', 'NetIn', 'NetOut'}) do
        rows[#rows + 1] = name .. '\t' .. tostring(SKIN:GetMeasure('Measure' .. name):GetValue())
    end
    local cpuGraph, memoryGraph = SKIN:GetMeter('SystemCPUGraph'), SKIN:GetMeter('SystemMemoryGraph')
    local diskGraph, networkGraph = SKIN:GetMeter('SystemDiskGraph'), SKIN:GetMeter('SystemNetworkGraph')
    rows[#rows + 1] = 'GraphMeters\t' .. tostring(cpuGraph ~= nil and memoryGraph ~= nil
        and diskGraph ~= nil and networkGraph ~= nil
        and cpuGraph:GetOption('Meter') == 'Line' and memoryGraph:GetOption('Meter') == 'Line'
        and diskGraph:GetOption('Meter') == 'Line' and networkGraph:GetOption('Meter') == 'Line')
    rows[#rows + 1] = 'GraphUpdates\t' .. table.concat({
        cpuGraph and cpuGraph:GetOption('UpdateDivider') or '',
        memoryGraph and memoryGraph:GetOption('UpdateDivider') or '',
        diskGraph and diskGraph:GetOption('UpdateDivider') or '',
        networkGraph and networkGraph:GetOption('UpdateDivider') or ''}, ',')
    for _, name in ipairs({'ClockHour', 'ClockMinute', 'SystemMemoryValue', 'SystemDiskValue', 'SystemNetworkValue'}) do
        rows[#rows + 1] = name .. '\t' .. SKIN:GetMeter(name):GetOption('Text')
    end
    rows[#rows + 1] = 'SecondHand\t' .. SKIN:GetMeter('ClockHands'):GetOption('Shape3')
    rows[#rows + 1] = 'MonthX\t' .. tostring(SKIN:GetMeter('MonthTitle'):GetX())
    rows[#rows + 1] = 'ForecastX\t' .. tostring(SKIN:GetMeter('ForecastLabel1'):GetX())
    local file = assert(io.open(SKIN:GetVariable('@') .. 'host-probe-' .. index .. '.tsv', 'wb'))
    file:write(table.concat(rows, '\n'))
    file:close()
end
'@, [Text.Encoding]::Unicode)

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class ShiriWindow {
    public delegate bool EnumProc(IntPtr handle, IntPtr param);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc callback, IntPtr param);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr hwnd, StringBuilder text, int count);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr dc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    public struct RECT { public int Left, Top, Right, Bottom; }
    public static IntPtr FindSkin(uint pid) {
        IntPtr result = IntPtr.Zero;
        EnumWindows((hwnd, param) => {
            uint found;
            GetWindowThreadProcessId(hwnd, out found);
            var name = new StringBuilder(256);
            GetClassName(hwnd, name, name.Capacity);
            if (found == pid && name.ToString() == "RainmeterMeterWindow") { result = hwnd; return false; }
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
'@

$process = $null
try {
    $watcher = New-Object IO.FileSystemWatcher($sandbox, '*.log')
    $watcher.EnableRaisingEvents = $true
    $process = Start-Process -FilePath $RainmeterPath -ArgumentList ('"' + $iniPath + '"') -PassThru
    $null = $process.WaitForInputIdle(10000)
    $deadline = [datetime]::UtcNow.AddSeconds(20)
    $logPath = Join-Path $sandbox 'Rainmeter.log'
    do {
        $log = ''
        if (Test-Path -LiteralPath $logPath) {
            $stream = New-Object IO.FileStream($logPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            $reader = New-Object IO.StreamReader($stream)
            try { $log = $reader.ReadToEnd() } finally { $reader.Dispose() }
        }
        if ($log.Contains('ShiriHostReady')) { break }
        $remaining = [Math]::Max(1, [int]($deadline - [datetime]::UtcNow).TotalMilliseconds)
        $null = $watcher.WaitForChanged([IO.WatcherChangeTypes]::All, $remaining)
    } while ([datetime]::UtcNow -lt $deadline)
    if (-not $log.Contains('ShiriHostReady')) { throw "Skin did not finish loading. See $logPath" }
    $errors = @($log -split "`n" | Where-Object { $_ -match '^ERRO' })
    if ($errors.Count -gt 0) { throw ($errors -join "`n") }
    $handle = [ShiriWindow]::FindSkin([uint32]$process.Id)
    if ($handle -eq [IntPtr]::Zero) { throw 'No Rainmeter skin window was created.' }
    $rect = New-Object ShiriWindow+RECT
    $null = [ShiriWindow]::GetWindowRect($handle, [ref]$rect)
    $width, $height = ($rect.Right - $rect.Left), ($rect.Bottom - $rect.Top)
    if ([math]::Abs($width - 500 * $Scale) -gt 1 -or [math]::Abs($height - 522 * $Scale) -gt 1) { throw "Unexpected skin size: ${width}x${height}" }
    $probes = @()
    foreach ($index in @(1,2)) {
        $probe = @{}
    foreach ($row in [IO.File]::ReadAllLines((Join-Path $skins "ShiriCalendar\@Resources\host-probe-$index.tsv"))) {
            $fields = $row -split "`t", 2
            $probe[$fields[0]] = $fields[1]
        }
        $probes += $probe
    }
    if ($probes[0].SecondHand -eq $probes[1].SecondHand) { throw 'Second hand did not advance between host probes' }
    $probe = $probes[1]
    if ($probe.ClockHour -notmatch '^\d{2}$' -or $probe.ClockMinute -notmatch '^\d{2}:\d{2}$') { throw 'Digital time failed to render' }
    if ([double]$probe.CPU -lt 0 -or [double]$probe.CPU -gt 100 -or [double]$probe.MemoryTotal -le 0) { throw 'Native CPU or memory counters are invalid' }
    if ([double]$probe.MemoryPercent -lt 0 -or [double]$probe.MemoryPercent -gt 100 -or $probe.GraphMeters -ne 'true' -or $probe.GraphUpdates -ne '1,1,1,1') { throw 'System graph meters or update intervals are invalid' }
    if ($probe.SystemMemoryValue -notmatch 'GiB.+%') { throw 'Memory meter did not update formatted native values' }
    if ($probe.SystemDiskValue -notmatch '/s' -or $probe.SystemNetworkValue -notmatch '/s|未连接') { throw 'Disk/network meters did not update' }
    if ([math]::Abs([double]$probe.MonthX - 218*$Scale) -gt 1 -or [math]::Abs([double]$probe.ForecastX - 292*$Scale) -gt 1) { throw 'Right panel positions changed beyond the 200px translation' }
    if ($SnapshotPath) {
        $SnapshotPath = [IO.Path]::GetFullPath($SnapshotPath)
        [IO.Directory]::CreateDirectory((Split-Path $SnapshotPath -Parent)) | Out-Null
        $bitmap = New-Object Drawing.Bitmap($width, $height)
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        try {
            $graphics.Clear([Drawing.Color]::FromArgb(14, 21, 28))
            $dc = $graphics.GetHdc()
            try { $null = [ShiriWindow]::PrintWindow($handle, $dc, 2) }
            finally { $graphics.ReleaseHdc($dc) }
            $bitmap.Save($SnapshotPath, [Drawing.Imaging.ImageFormat]::Png)
        }
        finally { $graphics.Dispose(); $bitmap.Dispose() }
        Write-Output "Snapshot: $SnapshotPath"
    }
    Write-Output "PASS: Rainmeter loaded a ${width}x${height} Unicode skin with no error log entries."
    Write-Output 'PASS: Native system counters, advancing second hand, digital clock and right-panel positions.'
    Write-Output "Isolated test profile: $sandbox"
}
finally {
    if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id }
    if ($watcher) { $watcher.Dispose() }
}
