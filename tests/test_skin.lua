-- Rainmeter host stub: verifies rendering and asynchronous command scheduling.
local scriptPath = 'ShiriCalendar/@Resources/Scripts/'
local actualDofile = dofile
local actualOpen = io.open
local actualDate = os.date
local actualTime = os.time
local clock = {year = 2026, month = 1, day = 4, hour = 14, min = 30, sec = 45}
local epoch = 1797393600
local fixtures = {
    ['holiday-2026.tsv'] = '@fetchedAt\t1797393600\n@error\t\n2026-01-01\tH\t元旦\n2026-01-04\tW\t元旦后补班\n',
}
local function forecastRows(dates, direction, power)
    local text = 'format\tqweather-v2\nfetchedAt\t1797393600\nerror\t\ncity\t北京市\nreporttime\t2026-12-16 14:00:00\ncastCount\t' .. #dates .. '\n'
    for index, date in ipairs(dates) do
        local fields = {date = date, dayweather = '晴', nightweather = '多云', daytemp = '8', nighttemp = '-2',
            daywind = direction or 'n', nightwind = 'w', daypower = power or '3', nightpower = '1', icon = '100', nighticon = '151'}
        for key, value in pairs(fields) do text = text .. 'cast' .. index .. '.' .. key .. '\t' .. value .. '\n' end
    end
    return text
end
-- Deliberately unordered: renderer must match dates, never rely on array positions.
fixtures['weather.tsv'] = forecastRows({'2026-01-06', '2026-01-04', '2026-01-05'})
fixtures['hourly.tsv'] = 'format\tqweather-v2\nfetchedAt\t1797393600\nerror\t\nhourCount\t24\n'
for i = 1, 24 do
    local fields = {time = string.format('2026-01-04T%02d:00', i - 1), temp = tostring(-3 + i % 4), icon = '100', text = '晴', wind = 'n', power = '2', humidity = '38', pop = '10'}
    for field, value in pairs(fields) do fixtures['hourly.tsv'] = fixtures['hourly.tsv'] .. 'hour' .. i .. '.' .. field .. '\t' .. value .. '\n' end
end
local vars = {['@'] = 'fixture\\', Scale = '1', PanelOffset = '200', CityName = '北京', Text = 'text', SecondHand = '214,112,104,255', Muted = 'muted',
    Dim = 'dim', Accent = 'accent', AccentText = 'accentText', Holiday = 'holiday', Workday = 'workday'}
local options, calls, pending, runs = {}, {}, {}, 0
SKIN = {}
function SKIN:GetVariable(key, default) return vars[key] or default end
function SKIN:GetMeasure() return nil end
function SKIN:Bang(bang, a, b, c)
    calls[#calls + 1] = {bang, a, b, c}
    if bang == '!SetOption' then
        options[a] = options[a] or {}
        options[a][b] = c
    elseif bang == '!SetVariable' then
        pending[#pending + 1] = {a, b}
    elseif bang == '!CommandMeasure' and a == 'MeasureFetch' and b == 'Run' then
        runs = runs + 1
    end
end
local function flush()
    for _, item in ipairs(pending) do vars[item[1]] = item[2] end
    pending = {}
end
function dofile(path)
    if path:find('CalendarCore.lua', 1, true) then return actualDofile(scriptPath .. 'CalendarCore.lua') end
    if path:find('IconMap.lua', 1, true) then return actualDofile(scriptPath .. 'IconMap.lua') end
    if path:find('Dashboard.lua', 1, true) then return actualDofile(scriptPath .. 'Dashboard.lua') end
    return actualDofile(path)
end
function io.open(path, mode)
    local name = path:match('([^\\/]+)$')
    local content = fixtures[name]
    if not content then return nil end
    return {
        lines = function()
            return content:gmatch('([^\n]+)')
        end,
        close = function() end
    }
end
function os.date(format, time)
    if format == '*t' or format == '!*t' then return clock end
    if format == '%Y%m%d%H%M' then return tostring(epoch) end
    return actualDate(format, time)
end
function os.time() return epoch end

actualDofile(scriptPath .. 'CalendarUI.lua')
Initialize, Update = InitializeUI, UpdateUI
local assertions = 0
local function check(value, message)
    assert(value, message)
    assertions = assertions + 1
end
Initialize()
Update()
flush()
check(runs == 1, 'Initial background request')
check(vars.RequestYear == '2026', 'Requested year passed without interpolation of API text')
check(options.MonthTitle.Text == '2026 / 01', 'Month rendered')
check(options.ClockHour.Text == '14' and options.ClockMinute.Text == '30:45', 'Digital clock renders hour and minute:second time')
check(options.ClockHands.Shape:find('StrokeWidth 4.00', 1, true) and options.ClockHands.Shape2:find('StrokeWidth 2.50', 1, true)
    and options.ClockHands.Shape3:find('StrokeWidth 1.00', 1, true), 'Clock has distinct hour, minute and second hands')
check(options.SelectedDate == nil and options.SelectedDetail == nil, 'Standalone date details panel has been removed')
check(options.Day7.ToolTipText:find('元旦后补班 · 调休上班', 1, true), 'Makeup workday details remain available on hover')
check(options.Mark7.Text == '班', 'Workday badge')
check(options.Day7.FontColor == 'accentText', 'Today contrast color')
check(options.WeatherCity.Text == '北京市', 'City stays separate at the left of the forecast row')
check(options.ForecastTemperature1.Text == '-2~8°', 'Forecast night and day temperature range supports negative values')
check(options.ForecastLabel1.Text == '今天' and options.ForecastLabel2.Text == '明天' and options.ForecastLabel3.Text == '后天', 'Day headings stay separate from image icons and numeric wind scales')
check(options.ForecastWindIcon1.ImageName == 'fixture\\Images\\Wind\\n.png' and options.ForecastWindIcon1.Hidden == '0' and options.ForecastWindScale1.Text == '3', 'Daily wind uses the bundled circled arrow image plus a separate numeric scale')
check(options.ForecastDate1 == nil and options.ForecastWind1 == nil and options.ForecastDate3 == nil and options.ForecastWind3 == nil, 'Standalone forecast dates and wind rows are removed')
check(options.ForecastLabel1.ToolTipText:find('2026-01-04', 1, true) and options.ForecastLabel3.ToolTipText:find('2026-01-06', 1, true), 'Forecast dates are selected by actual city date and retained on hover')
local iconmap = actualDofile(scriptPath .. 'IconMap.lua')
local function glyph(code)
    local n = iconmap[code]
    return string.char(224 + math.floor(n / 4096), 128 + math.floor(n / 64) % 64, 128 + n % 64)
end
check(options.ForecastCondition1.Text == glyph('100') .. ' ' .. glyph('151'), 'Day-to-night weather transition is shown as paired day and night icons')
check(options.ForecastCondition1.ToolTipText:find('14:00', 1, true), 'Weather report time is available on hover')
Sync()
check(runs == 1, 'Repeated sync while busy is coalesced')
MoveMonth(12)
flush()
check(options.MonthTitle.Text == '2027 / 01', 'Year navigation while fetching is responsive')
check(options.ForecastLabel1.ToolTipText:find('2026-01-04', 1, true), 'Browsing another calendar year does not change the weather forecast dates')
check(runs == 1, 'No concurrent subprocesses')
OnDataReady()
flush()
check(runs == 2 and vars.RequestYear == '2027', 'Latest viewed year queued after previous fetch completes')
OnDataReady()
flush()
check(runs == 2, 'Queue does not endlessly repeat')
check(options.Day7.ToolTipText:find('待更新', 1, true), 'Unknown year never silently claims regular workday')
GoToday()
flush()
OnDataReady()
flush()
local beforeDue = runs
epoch = epoch + 60
Update()
flush()
check(runs == beforeDue, 'Fresh persisted caches do not spawn PowerShell every minute')
PickDay(4)
check(options.Day4.ToolTipText:find('元旦 · 放假', 1, true), 'Statutory holiday details remain on hover')
check(options.Mark4.Text == '休', 'Holiday badge')
check(options.Cell4.Shape:find('Stroke Color accent', 1, true), 'Selected date has an outline')
epoch = epoch + 7200
Update()
check(options.WeatherStatus.Text == '缓存', 'Stale weather is labeled as cache')
flush()
OnDataReady()
flush()
GoToday()
flush()
OnDataReady()
clock = {year = 2026, month = 1, day = 5}
epoch = epoch + 86400
Update()
flush()
check(options.Day8.ToolTipText:find('今天', 1, true), 'Follows today across midnight')
check(options.Day8.ToolTipText:find('工作日', 1, true), 'Midnight re-evaluates date type')
check(options.ForecastLabel1.ToolTipText:find('2026-01-05', 1, true), 'Forecast advances across midnight even without a network response')
check(options.ForecastCondition3.Text == '' and options.ForecastTemperature3.Text == '—', 'Expired dates are not relabeled as a forecast for a different day')
OnDataReady()
MoveMonth(-1)
flush()
OnDataReady()
clock = {year = 2026, month = 1, day = 6}
epoch = epoch + 86400
Update()
flush()
check(options.MonthTitle.Text == '2025 / 12', 'Manual month browsing is preserved across midnight')
fixtures['weather.tsv'] = 'format\tqweather-v2\nfetchedAt\t0\nerror\t和风接口错误：HTTP 401\ncity\t北京\n'
OnDataReady()
check(options.ForecastTemperature1.Text == '—' and options.ForecastCondition3.Text == '', 'Missing forecasts have placeholders, not fabricated data')
check(options.WeatherStatus.Text == '更新失败' and options.WeatherStatus.ToolTipText:find('HTTP 401', 1, true), 'Weather API errors are visible')
fixtures['weather.tsv'] = 'fetchedAt\t1797393600\ncity\t北京市\ntemperature\t2\n'
OnDataReady()
check(options.WeatherStatus.Text == '更新中…' and options.ForecastTemperature1.Text == '—', 'Legacy live weather is not misrepresented as a forecast')
clock = {year = 2026, month = 12, day = 31}
fixtures['weather.tsv'] = forecastRows({'2026-12-31', '2027-01-01', '2027-01-02', '2027-01-03'})
OnDataReady()
check(options.ForecastLabel1.ToolTipText:find('2026-12-31', 1, true) and options.ForecastLabel3.ToolTipText:find('2027-01-02', 1, true), 'Three-day forecast crosses year boundaries')
check(options.ForecastTemperature3.Text == '-2~8°', 'New-year forecast data is matched correctly')

clock = {year = 2026, month = 1, day = 4, hour = 14, min = 30}
OnDataReady()
check(options.HourTemperature1.Text == '-2°', 'Hourly row starts at 00:00, not the current hour')
check(options.HourTemperature12.Text == '0°', 'Twelfth cell selects 22:00, not tomorrow')
check(options.HourIcon1.Text ~= '' and #options.HourIcon1.Text == 3, 'QWeather icon is mapped to the bundled Unicode font')
check(options.HourWind1.Text == '2级', 'Hourly wind scale is displayed')
check(options.HourPointer.Shape:find('377.50', 1, true), 'Right-side weather pointer keeps its original relative position')
check(options.HourlyNow == nil and options.HourlyNote == nil and options.WeatherSource == nil, 'Hourly header and footer text are removed')
check(options.HourPointer.ToolTipText:find('14:30', 1, true), 'Current time remains available on the pointer tooltip')
check(tonumber(options.HourTemperature1.Y) >= 424 and tonumber(options.HourTemperature1.Y) <= 443, 'Temperature labels fit the compressed chart after the daily rows collapse')
check(options.HourCurve1.Shape:find('StrokeWidth 2.00', 1, true), 'Temperature curve joins adjacent known samples')
fixtures['hourly.tsv'] = fixtures['hourly.tsv']:gsub('hour1.temp\t%-2', 'hour1.temp\t')
OnDataReady()
check(options.HourTemperature1.Text == '—' and options.HourIcon1.Text == '', 'Missing hour never fabricates temperature or condition')
check(options.HourCurve1.Shape:find('StrokeWidth 0', 1, true), 'Curve never bridges a missing forecast sample')
clock = {year = 2026, month = 1, day = 5, hour = 0, min = 0}
OnDataReady()
check(options.HourTemperature12.Text == '—', 'Yesterday hourly cache is not reused as today data')
check(options.HourPointer.Shape:find('218.00', 1, true), 'Pointer resets to right panel midnight tick')

clock = {year = 2026, month = 1, day = 4, hour = 14, min = 30}
for _, case in ipairs({{'n','n'}, {'nne','nne'}, {'ne','ne'}, {'ene','ene'}, {'e','e'}, {'ese','ese'}, {'se','se'}, {'sse','sse'}, {'s','s'}, {'ssw','ssw'}, {'sw','sw'}, {'wsw','wsw'}, {'w','w'}, {'wnw','wnw'}, {'nw','nw'}, {'nnw','nnw'}, {'none','unknown'}, {'vrb','unknown'}, {'unknown','unknown'}, {'../bad','unknown'}}) do
    fixtures['weather.tsv'] = forecastRows({'2026-01-04', '2026-01-05', '2026-01-06'}, case[1], '2')
    OnDataReady()
    check(options.ForecastLabel1.Text == '今天' and options.ForecastWindIcon1.ImageName == 'fixture\\Images\\Wind\\' .. case[2] .. '.png' and options.ForecastWindScale1.Text == '2', 'Circled wind image and right-hand scale: ' .. case[1])
end
fixtures['weather.tsv'] = 'format\tqweather-v2\nfetchedAt\t0\ncity\t北京\n'
OnDataReady()
check(options.ForecastLabel1.Text == '今天' and options.ForecastWindIcon1.Hidden == '1' and options.ForecastWindScale1.Text == '—', 'Missing weather hides the wind icon and has no fabricated scale')

io.open, os.date, os.time, dofile = actualOpen, actualDate, actualTime, actualDofile
print('PASS: ' .. assertions .. ' Rainmeter host-stub assertions.')
