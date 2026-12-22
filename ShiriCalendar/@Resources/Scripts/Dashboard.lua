-- Local clock and native Rainmeter system measures. No network requests or subprocesses.
local Dashboard = {}
local measures, scale

local function option(meter, name, value)
    SKIN:Bang('!SetOption', meter, name, tostring(value))
end

local function normalizeDrive(text)
    local letter = tostring(text or ''):match('%a')
    return letter and (letter:upper() .. ':') or nil
end

local function driveList()
    local raw = tostring(SKIN:GetVariable('MonitorDrives', '') or '')
    local list, seen = {}, {}
    for token in raw:gmatch('[^|,%s]+') do
        local drive = normalizeDrive(token)
        if drive and not seen[drive] then
            seen[drive] = true
            list[#list + 1] = drive
        end
    end
    return list
end

local function alpha(name, opacity)
    local fallback = name == 'SecondHand' and '214,112,104,255' or '180,200,210,64'
    local raw = SKIN:GetVariable(name, fallback)
    local rgb, a = tostring(raw or fallback):match('^(%d+,%d+,%d+),?(%d*)$')
    return rgb and rgb .. ',' .. math.floor((tonumber(a) or 255) * opacity) or fallback
end

local function value(name)
    local measure = measures[name]
    local number = measure and tonumber(measure:GetValue())
    if not number or number ~= number or number == math.huge or number == -math.huge then return nil end
    return math.max(0, number)
end

local function bytes(number)
    if number == nil then return '—' end
    local units, index = {'B', 'KiB', 'MiB', 'GiB', 'TiB'}, 1
    while number >= 1024 and index < #units do number, index = number / 1024, index + 1 end
    return string.format(index == 1 and '%.0f %s' or '%.1f %s', number, units[index])
end

local function rate(number)
    return number and bytes(number) .. '/s' or '—'
end

local function safeText(text)
    return tostring(text or ''):gsub('[%c]', ' '):gsub('#', '＃'):gsub('%%', '％'):gsub('%[', '［'):gsub('%]', '］')
end

local function bar(meter, percent)
    local shape = 'Rectangle 0,0,0,0 | StrokeWidth 0'
    if percent and percent > 0 then
        shape = string.format('Rectangle 0,0,%.2f,%.2f,%.2f | Fill Color %s | StrokeWidth 0',
            math.min(100, percent) / 100 * 164 * scale, 2 * scale, scale, SKIN:GetVariable('Accent'))
    end
    option(meter, 'Shape2', shape)
end

function Dashboard.Initialize()
    scale = tonumber(SKIN:GetVariable('Scale', '1')) or 1
    measures = {}
    for _, name in ipairs({'CPU', 'Memory', 'MemoryTotal', 'DiskRead', 'DiskWrite', 'DiskFree', 'DiskTotal', 'NetIn', 'NetOut', 'IPAddress', 'NetworkName'}) do
        measures[name] = SKIN:GetMeasure('Measure' .. name)
    end
    for tick = 0, 59 do
        local angle = tick * math.pi / 30 - math.pi / 2
        local inner = tick % 5 == 0 and 64 or 69
        option('ClockTicks', tick == 0 and 'Shape' or 'Shape' .. (tick + 1),
            string.format('Line %.2f,%.2f,%.2f,%.2f | StrokeWidth %.2f | Stroke Color %s',
                (100 + math.cos(angle) * inner) * scale, (108 + math.sin(angle) * inner) * scale,
                (100 + math.cos(angle) * 73) * scale, (108 + math.sin(angle) * 73) * scale,
                (tick % 5 == 0 and 1.5 or 0.75) * scale,
                SKIN:GetVariable(tick % 5 == 0 and 'Muted' or 'Dim')))
    end
    SKIN:Bang('!UpdateMeter', 'ClockTicks')
end

function Dashboard.Update()
    local now = os.date('*t')
    local hour, minute, second = now.hour or 0, now.min or 0, now.sec or 0
    option('ClockHour', 'Text', string.format('%02d', hour))
    option('ClockMinute', 'Text', string.format('%02d:%02d', minute, second))
    local function hand(fraction, length, back, width, color)
        local angle = fraction * math.pi * 2 - math.pi / 2
        local dx, dy = math.cos(angle), math.sin(angle)
        return string.format('Line %.2f,%.2f,%.2f,%.2f | StrokeWidth %.2f | Stroke Color %s | StrokeStartCap Round | StrokeEndCap Round',
            (100 - dx * back) * scale, (108 - dy * back) * scale,
            (100 + dx * length) * scale, (108 + dy * length) * scale, width * scale, color)
    end
    option('ClockHands', 'Shape', hand((hour % 12 + minute / 60 + second / 3600) / 12, 43, 4, 4, alpha('Text', 0.22)))
    option('ClockHands', 'Shape2', hand((minute + second / 60) / 60, 60, 6, 2.5, alpha('Text', 0.30)))
    option('ClockHands', 'Shape3', hand(second / 60, 70, 8, 1, alpha('SecondHand', 0.75)))
    local timeTip = string.format('Windows 本地时间 %02d:%02d:%02d\n上：小时（24 小时制） / 下：分钟:秒', hour, minute, second)
    for _, name in ipairs({'ClockHour', 'ClockMinute', 'ClockHands', 'ClockDigitalWindow'}) do option(name, 'ToolTipText', timeTip) end

    local cpu = value('CPU')
    cpu = cpu and math.min(cpu, 100)
    local used, total = value('Memory'), value('MemoryTotal')
    local memoryPercent = used and total and total > 0 and math.min(100, used / total * 100) or nil
    option('SystemCPUValue', 'Text', cpu and string.format('%.0f%%', cpu) or '—')
    option('SystemMemoryValue', 'Text', memoryPercent and string.format('%s / %s  ·  %.0f%%', bytes(used), bytes(total), memoryPercent) or '—')
    option('SystemMemoryValue', 'ToolTipText', '已用 / 总物理内存（含百分比），每秒采样')
    bar('SystemCPUBar', cpu)
    bar('SystemMemoryBar', memoryPercent)
    local drive = safeText(SKIN:GetVariable('MonitorDrive', 'C:'))
    option('SystemDiskValue', 'Text', '读 ' .. rate(value('DiskRead')) .. '   写 ' .. rate(value('DiskWrite')))
    option('SystemDiskValue', 'ToolTipText', '磁盘 ' .. drive .. ' 的实际读写吞吐（每秒字节数），不含纯内存缓存命中\n单击左下角盘符可切换监控磁盘')
    local free, diskTotal = value('DiskFree'), value('DiskTotal')
    local diskValid = free and diskTotal and diskTotal > 0
    local diskUsed = diskValid and math.max(0, diskTotal - free) or nil
    option('SystemDiskSpaceValue', 'Text', diskValid and (bytes(diskUsed) .. ' / ' .. bytes(diskTotal)) or '不可用')
    local diskTip = '已用 / 总空间 · ' .. drive
        .. (diskValid and string.format('\n已用 %.1f%% · 每分钟更新', diskUsed / diskTotal * 100) or '\n请检查 MonitorDrive 盘符')
        .. '\n单击盘符切换监控磁盘（列表见 MonitorDrives）'
    option('SystemDiskSpaceValue', 'ToolTipText', diskTip)
    option('SystemDiskSpace', 'ToolTipText', diskTip)
    local ipMeasure = measures.IPAddress
    local ip = ipMeasure and ipMeasure:GetStringValue() or ''
    local connected = ip ~= '' and ip ~= '0' and ip ~= '0.0.0.0' and ip ~= '::'
    option('SystemIPValue', 'Text', connected and safeText(ip) or '未连接')
    option('SystemNetworkValue', 'Text', connected and ('↓ ' .. rate(value('NetIn')) .. '   ↑ ' .. rate(value('NetOut'))) or '未连接')
    local network = measures.NetworkName
    local networkTip = '当前活动网卡（自动切换）\n' .. safeText(network and network:GetStringValue() or '')
        .. '\nIP 为本机局域网地址；↓ 接收 / ↑ 发送，单位为字节/秒\n包含局域网通信，不是累计流量'
    option('SystemIPValue', 'ToolTipText', networkTip)
    option('SystemNetworkValue', 'ToolTipText', networkTip)
    SKIN:Bang('!UpdateMeterGroup', 'DashboardDynamic')
end

function Dashboard.CycleDrive()
    local current = normalizeDrive(SKIN:GetVariable('MonitorDrive', 'C:')) or 'C:'
    local list = driveList()
    if #list == 0 then list = {current} end
    local index
    for i, drive in ipairs(list) do
        if drive == current then index = i break end
    end
    local nextDrive = index and list[index % #list + 1] or list[1]
    if nextDrive == current then return end
    SKIN:Bang('!SetVariable', 'MonitorDrive', nextDrive)
    for _, name in ipairs({'MeasureDiskRead', 'MeasureDiskWrite', 'MeasureDiskFree', 'MeasureDiskTotal'}) do
        SKIN:Bang('!UpdateMeasure', name)
    end
    SKIN:Bang('!UpdateMeter', 'SystemDiskSpace')
    SKIN:Bang('!Redraw')
end

return Dashboard
