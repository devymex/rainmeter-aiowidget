local Core, Dashboard, resources, cache, viewYear, viewMonth, selected, todayKey
local holidays, holidayMeta, weather, hourly, grid, icons = {}, {}, {}, {}, {}, {}
local busy, activeYear, lastSync, lastMinute, followingToday = false, nil, 0, '', true
local weekdays = {'周一', '周二', '周三', '周四', '周五', '周六', '周日'}

local function option(meter, name, value)
    SKIN:Bang('!SetOption', meter, name, tostring(value))
end

local function color(name)
    return SKIN:GetVariable(name)
end

local function readRows(path)
    local file = io.open(path, 'rb')
    if not file then return {} end
    local rows = {}
    for line in file:lines() do
        line = line:gsub('^\239\187\191', ''):gsub('\r$', '')
        local key, value = line:match('^([^\t]+)\t(.*)$')
        if key then rows[key] = value end
    end
    file:close()
    return rows
end

local function loadCaches()
    holidays, holidayMeta = {}, {}
    -- Read adjacent cached years for the leading/trailing dates, without extra HTTP requests.
    for year = viewYear - 1, viewYear + 1 do
        local rows = readRows(cache .. 'holiday-' .. year .. '.tsv')
        holidayMeta[year] = {
            fetchedAt = tonumber(rows['@fetchedAt']) or 0,
            attemptedAt = tonumber(rows['@attemptedAt']) or tonumber(rows['@fetchedAt']) or 0,
            error = rows['@error'] or ''
        }
        for key, value in pairs(rows) do
            local kind, name = value:match('^([HW])\t(.*)$')
            if kind and key:match('^%d%d%d%d%-%d%d%-%d%d$') then
                holidays[key] = {kind = kind, name = name}
            end
        end
    end
    weather = readRows(cache .. 'weather.tsv')
    if weather.format ~= 'qweather-v2' then
        -- Do not display the old live-weather schema as a forecast during upgrades.
        weather = {city = SKIN:GetVariable('CityName', '天气')}
    end
    hourly = readRows(cache .. 'hourly.tsv')
    if hourly.format ~= 'qweather-v2' then hourly = {} end
end

local function weatherNow()
    local offset = tonumber(weather.utcOffsetMinutes) or tonumber(hourly.utcOffsetMinutes) or 480
    return os.date('!*t', os.time() + offset * 60)
end

local function iconText(code)
    local n = icons[tostring(code)] or icons['999'] or 61766
    return string.char(224 + math.floor(n / 4096), 128 + math.floor(n / 64) % 64, 128 + n % 64)
end

local nightCodes = {['100'] = '150', ['101'] = '151', ['102'] = '152', ['103'] = '153',
    ['300'] = '350', ['301'] = '351', ['406'] = '456', ['407'] = '457'}

local function nightVariant(code)
    return nightCodes[tostring(code)] or code
end

local function windName(code)
    local names = {n='北', nne='北东北', ne='东北', ene='东东北', e='东', ese='东东南', se='东南',
        sse='南东南', s='南', ssw='南西南', sw='西南', wsw='西西南', w='西', wnw='西西北', nw='西北', nnw='北西北', none='无持续风向', vrb='风向不定'}
    return names[code] or code or '—'
end

local function windIcon(code)
    -- Only bundled filenames are allowed; never use raw API text as an image path.
    local directions = {n=0, nne=1, ne=2, ene=3, e=4, ese=5, se=6, sse=7,
        s=8, ssw=9, sw=10, wsw=11, w=12, wnw=13, nw=14, nnw=15}
    return directions[code] and code or 'unknown'
end

local function renderHourly()
    local now = weatherNow()
    local key = Core.Key(now.year, now.month, now.day)
    local scale = tonumber(SKIN:GetVariable('Scale', '1')) or 1
    local panelOffset = tonumber(SKIN:GetVariable('PanelOffset', '300')) or 300
    local byTime, temps, low, high = {}, {}, math.huge, -math.huge
    local sunrise, sunset
    for i = 1, tonumber(weather.castCount) or 0 do
        local prefix = 'cast' .. i .. '.'
        if weather[prefix .. 'date'] == key then
            local function minuteOfDay(text)
                local h, m = (text or ''):match('T(%d%d):(%d%d)')
                return h and tonumber(h) * 60 + tonumber(m) or nil
            end
            sunrise, sunset = minuteOfDay(weather[prefix .. 'sunrise']), minuteOfDay(weather[prefix .. 'sunset'])
        end
    end
    for i = 1, tonumber(hourly.hourCount) or 0 do
        local prefix = 'hour' .. i .. '.'
        local time = hourly[prefix .. 'time']
        if time then byTime[time] = prefix end
    end
    for i = 0, 11 do
        local prefix = byTime[string.format('%sT%02d:00', key, i * 2)]
        local temp = prefix and tonumber(hourly[prefix .. 'temp'])
        if temp then temps[i] = temp; low = math.min(low, temp); high = math.max(high, temp) end
    end
    local function curveY(temp)
        if high == low then return 425.5 end
        return 435 - (temp - low) / (high - low) * 19
    end
    local fetched = tonumber(hourly.fetchedAt) or 0
    local cached = fetched > 0 and (os.time() - fetched >= 3600 or (hourly.error or '') ~= '')
    local baseTip = '和风天气 · 今日逐小时预报（非历史实测）\n每两小时显示一个整点的温度、天气和风力\n'
        .. '过去时段保留之前获取的预报；无缓存显示 —，曲线留空\n'
        .. '天气来源：https://developer.qweather.com/attribution.html\n图标：QWeather Icons v1.8.0 (MIT)\n' .. (hourly.error or '')
    if cached then baseTip = baseTip .. '\n当前使用缓存预报' end
    for i = 0, 11 do
        local index, hour = i + 1, i * 2
        local prefix = byTime[string.format('%sT%02d:00', key, hour)]
        local temp = temps[i]
        local tip = string.format('%s %02d:00\n', key, hour)
        option('HourTemperature' .. index, 'Text', temp and tostring(temp) .. '°' or '—')
        option('HourTemperature' .. index, 'Y', (temp and curveY(temp) + 8 or 435) * scale)
        local code = prefix and hourly[prefix .. 'icon']
        if sunrise and sunset and (hour * 60 < sunrise or hour * 60 >= sunset) then
            code = nightVariant(code)
        end
        option('HourIcon' .. index, 'Text', temp and iconText(code) or '')
        option('HourWind' .. index, 'Text', temp and (hourly[prefix .. 'power'] or '—') .. '级' or '—')
        if temp then
            tip = tip .. (hourly[prefix .. 'text'] or '') .. ' ' .. temp .. '°C\n'
                .. windName(hourly[prefix .. 'wind']) .. '风 ' .. (hourly[prefix .. 'power'] or '—') .. '级\n'
                .. '湿度 ' .. (hourly[prefix .. 'humidity'] or '—') .. '% · 降水概率 ' .. (hourly[prefix .. 'pop'] or '—') .. '%\n'
        else
            tip = tip .. '该时段无预报缓存\n'
        end
        for _, name in ipairs({'HourTime', 'HourTemperature', 'HourIcon', 'HourWind'}) do option(name .. index, 'ToolTipText', tip .. baseTip) end
        if i < 11 then
            local nextTemp = temps[i + 1]
            local shape = 'Line 0,0,0,0 | StrokeWidth 0'
            if temp and nextTemp then
                shape = string.format('Line %.2f,%.2f,%.2f,%.2f | StrokeWidth %.2f | Stroke Color %s',
                    (panelOffset + 18 + i * 22) * scale, curveY(temp) * scale,
                    (panelOffset + 40 + i * 22) * scale, curveY(nextTemp) * scale, 2 * scale, color('Accent'))
            end
            option('HourCurve' .. index, 'Shape', shape)
        end
    end
    local hour = (now.hour or 0) + (now.min or 0) / 60
    local pointerX = (panelOffset + 18 + 264 * hour / 24) * scale
    option('HourPointer', 'Shape', string.format('Line %.2f,%.2f,%.2f,%.2f | StrokeWidth %.2f | Stroke Color %s', pointerX, 411 * scale, pointerX, 503 * scale, scale, color('Accent')))
    option('HourPointer', 'Shape2', string.format('Ellipse %.2f,%.2f,%.2f | Fill Color %s | StrokeWidth 0', pointerX, 411 * scale, 2.5 * scale, color('Accent')))
    option('HourPointer', 'ToolTipText', string.format('当前时间 %02d:%02d（天气城市时区）\n', now.hour or 0, now.min or 0) .. baseTip)
end

local function holidayKnown(year)
    return holidayMeta[year] and holidayMeta[year].fetchedAt > 0
end

local function dateDescription(cell)
    local entry = holidays[cell.key]
    local kind = Core.Kind(cell.year, cell.month, cell.day, entry)
    if entry then
        return entry.name .. (kind == 'holiday' and ' · 放假' or ' · 调休上班'), kind
    end
    if not holidayKnown(cell.year) then return '假期安排待更新 · 暂按普通周历显示', kind end
    return kind == 'weekend' and '周末休息' or '工作日', kind
end

local function renderWeather()
    local city = weather.city or SKIN:GetVariable('CityName', '天气')
    local errorText = weather.error or ''
    local fetchedAt = tonumber(weather.fetchedAt) or 0
    local cached = fetchedAt > 0 and (os.time() - fetchedAt >= 3600 or errorText ~= '')
    local tooltip = city .. '\n天气预报：和风天气 · 每小时更新\n今天、明天、后天，温度为最低 / 最高气温\n'
    if fetchedAt > 0 then
        tooltip = tooltip .. '最近同步：' .. (weather.reporttime or '--')
            .. '\n获取时间：' .. os.date('%Y-%m-%d %H:%M', fetchedAt)
            .. (cached and '\n当前显示上次成功的缓存数据' or '')
    end
    if errorText ~= '' then tooltip = tooltip .. '\n' .. errorText end
    option('WeatherCity', 'Text', city)
    local casts = {}
    for index = 1, tonumber(weather.castCount) or 0 do
        local prefix = 'cast' .. index .. '.'
        local date = weather[prefix .. 'date']
        if date then casts[date] = prefix end
    end
    local now, available = weatherNow(), 0
    for index = 1, 3 do
        local year, month, day = Core.AddDays(now.year, now.month, now.day, index - 1)
        local key = Core.Key(year, month, day)
        local prefix = casts[key]
        local label = ({'今天', '明天', '后天'})[index]
        option('ForecastLabel' .. index, 'Text', label)
        local dayTip = key .. ' ' .. weekdays[Core.Weekday(year, month, day)] .. '\n'
        if prefix and fetchedAt > 0 then
            available = available + 1
            local daytime, nighttime = weather[prefix .. 'dayweather'] or '—', weather[prefix .. 'nightweather'] or '—'
            local low, high = weather[prefix .. 'nighttemp'] or '—', weather[prefix .. 'daytemp'] or '—'
            local wind = windName(weather[prefix .. 'daywind']) .. '风 ' .. (weather[prefix .. 'daypower'] or '—') .. '级'
            local dayIcon = iconText(weather[prefix .. 'icon'])
            option('ForecastCondition' .. index, 'Text', daytime == nighttime and dayIcon
                or dayIcon .. ' ' .. iconText(nightVariant(weather[prefix .. 'nighticon'])))
            option('ForecastTemperature' .. index, 'Text', low .. '~' .. high .. '°')
            option('ForecastWindIcon' .. index, 'ImageName', resources .. 'Images\\Wind\\' .. windIcon(weather[prefix .. 'daywind']) .. '.png')
            option('ForecastWindIcon' .. index, 'Hidden', '0')
            option('ForecastWindScale' .. index, 'Text', weather[prefix .. 'daypower'] or '—')
            dayTip = dayTip .. '白天：' .. daytime .. '\n夜间：' .. nighttime .. '\n最低 / 最高：' .. low .. ' / ' .. high .. '°C\n'
                .. wind .. '\n夜间：' .. windName(weather[prefix .. 'nightwind']) .. '风 ' .. (weather[prefix .. 'nightpower'] or '—') .. '级\n'
                .. '日出：' .. (weather[prefix .. 'sunrise'] or '—') .. '\n日落：' .. (weather[prefix .. 'sunset'] or '—') .. '\n'
        else
            option('ForecastCondition' .. index, 'Text', '')
            option('ForecastTemperature' .. index, 'Text', '—')
            option('ForecastWindIcon' .. index, 'Hidden', '1')
            option('ForecastWindScale' .. index, 'Text', '—')
            dayTip = dayTip .. '缓存中没有该日预报，等待下次更新\n'
        end
        for _, name in ipairs({'ForecastLabel', 'ForecastWindIcon', 'ForecastWindScale', 'ForecastCondition', 'ForecastTemperature'}) do
            option(name .. index, 'ToolTipText', dayTip .. '圆圈内 ➤ 指向风吹向，右侧数字为白天风级\n' .. tooltip)
        end
    end
    local status = cached and '缓存' or '每小时更新'
    if available < 3 then status = fetchedAt > 0 and '预报待更新' or (errorText ~= '' and '更新失败' or '更新中…') end
    option('WeatherStatus', 'Text', status)
    for _, name in ipairs({'WeatherCity', 'WeatherCaption', 'WeatherStatus'}) do
        option(name, 'ToolTipText', tooltip)
    end
    renderHourly()
end

local function render()
    grid = Core.BuildGrid(viewYear, viewMonth)
    option('MonthTitle', 'Text', string.format('%04d / %02d', viewYear, viewMonth))
    local scale = tonumber(SKIN:GetVariable('Scale', '1')) or 1
    for index, cell in ipairs(grid) do
        local description, kind = dateDescription(cell)
        local isToday, isSelected = cell.key == todayKey, cell.key == selected.key
        local textColor = color('Text')
        if kind == 'holiday' or kind == 'weekend' then textColor = color('Holiday') end
        if kind == 'workday' then textColor = color('Workday') end
        if not cell.current then textColor = color('Dim') end
        if isToday then textColor = color('AccentText') end
        option('Day' .. index, 'Text', cell.day)
        option('Day' .. index, 'FontColor', textColor)
        option('Day' .. index, 'ToolTipText', cell.key .. ' ' .. weekdays[Core.Weekday(cell.year, cell.month, cell.day)]
            .. '\n' .. description .. (isToday and '\n今天' or ''))
        local entry = holidays[cell.key]
        option('Mark' .. index, 'Text', entry and (entry.kind == 'H' and '休' or '班') or '')
        option('Mark' .. index, 'FontColor', isToday and color('AccentText')
            or (not cell.current and color('Dim') or (kind == 'workday' and color('Workday') or color('Holiday'))))
        local fill = isToday and color('Accent') or '0,0,0,0'
        local stroke = isSelected and not isToday and color('Accent') or '0,0,0,0'
        local shape = string.format('Rectangle %.2f,%.2f,%.2f,%.2f,%.2f | Fill Color %s | StrokeWidth %.2f | Stroke Color %s',
            2 * scale, scale, 34 * scale, 28 * scale, 7 * scale, fill, scale, stroke)
        option('Cell' .. index, 'Shape', shape)
    end
    local meta = holidayMeta[viewYear] or {fetchedAt = 0, error = ''}
    local tip = '节假日：timor.tech · 含放假及补班\n'
    if meta.fetchedAt > 0 then
        tip = tip .. '年度缓存：' .. os.date('%Y-%m-%d', meta.fetchedAt)
    else
        tip = tip .. (meta.error ~= '' and meta.error or '正在获取年度安排…')
    end
    option('MonthTitle', 'ToolTipText', '回到今天\n' .. tip)
    renderWeather()
    SKIN:Bang('!UpdateMeter', '*')
    SKIN:Bang('!Redraw')
end

function Sync()
    if busy then return end
    busy, activeYear, lastSync = true, viewYear, os.time()
    SKIN:Bang('!SetVariable', 'RequestYear', tostring(viewYear))
    SKIN:Bang('!UpdateMeasure', 'MeasureFetch')
    SKIN:Bang('!CommandMeasure', 'MeasureFetch', 'Run')
end

function OnDataReady()
    busy = false
    loadCaches()
    render()
    -- Fast navigation while PowerShell is running queues only the latest viewed year.
    if activeYear ~= viewYear then Sync() end
end

function MoveMonth(delta)
    local year, month = Core.ShiftMonth(viewYear, viewMonth, tonumber(delta) or 0)
    if year < 1970 or year > 2099 then return end
    viewYear, viewMonth = year, month
    selected = {year = year, month = month, day = 1, key = Core.Key(year, month, 1)}
    followingToday = false
    loadCaches()
    render()
    Sync()
end

function GoToday()
    local now = os.date('*t')
    viewYear, viewMonth = now.year, now.month
    todayKey = Core.Key(now.year, now.month, now.day)
    selected = {year = now.year, month = now.month, day = now.day, key = todayKey}
    followingToday = true
    loadCaches()
    render()
    Sync()
end

function PickDay(index)
    local cell = grid[tonumber(index)]
    if not cell or cell.year < 1970 or cell.year > 2099 then return end
    selected = cell
    followingToday = cell.key == todayKey
    if not cell.current then
        viewYear, viewMonth = cell.year, cell.month
        loadCaches()
        Sync()
    end
    render()
end

function CycleDrive()
    Dashboard.CycleDrive()
end

function InitializeUI()
    resources = SKIN:GetVariable('@')
    cache = resources .. 'Cache\\'
    Core = dofile(resources .. 'Scripts\\CalendarCore.lua')
    icons = dofile(resources .. 'Scripts\\IconMap.lua')
    Dashboard = dofile(resources .. 'Scripts\\Dashboard.lua')
    Dashboard.Initialize()
    local now = os.date('*t')
    viewYear, viewMonth = now.year, now.month
    todayKey = Core.Key(now.year, now.month, now.day)
    selected = {year = now.year, month = now.month, day = now.day, key = todayKey}
    busy, followingToday, lastSync, lastMinute = false, true, 0, ''
    loadCaches()
end

function UpdateUI()
    Dashboard.Update()
    local now = os.date('*t')
    local key = Core.Key(now.year, now.month, now.day)
    if key ~= todayKey then
        todayKey = key
        if followingToday then GoToday() end
    end
    local minute = os.date('%Y%m%d%H%M')
    if minute ~= lastMinute then
        lastMinute = minute
        render()
    end
    local time = os.time()
    local weatherAttempt = tonumber(weather.attemptedAt) or tonumber(weather.fetchedAt) or 0
    local meta = holidayMeta[viewYear] or {fetchedAt = 0, attemptedAt = 0}
    local weatherDue = weatherAttempt == 0 or time < weatherAttempt or time - weatherAttempt >= 3600
    local hourlyAttempt = tonumber(hourly.attemptedAt) or tonumber(hourly.fetchedAt) or 0
    weatherDue = weatherDue or hourlyAttempt == 0 or time < hourlyAttempt or time - hourlyAttempt >= 3600
    local holidayDue = meta.fetchedAt == 0 and (meta.attemptedAt == 0
        or time < meta.attemptedAt or time - meta.attemptedAt >= 86400)
    local retryReady = time < lastSync or time - lastSync >= 60
    if not busy and (lastSync == 0 or (retryReady and (weatherDue or holidayDue))) then Sync() end
    return viewYear * 100 + viewMonth
end
