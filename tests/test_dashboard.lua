-- Clock geometry, units, missing data and adapter changes without a Rainmeter host.
local vars = {Scale='1', Text='225,235,245,255', Accent='150,220,190,255', SecondHand='214,112,104,255', Muted='140,150,160,255', Dim='80,90,100,255', MonitorDrive='D:', MonitorDrives='C:|D:|E:'}
local clock = {hour=0, min=0, sec=0}
local values = {CPU=37, Memory=8*1024^3, MemoryTotal=32*1024^3, DiskFree=100*1024^3,
    DiskTotal=500*1024^3, DiskRead=2*1024^2, DiskWrite=1024, NetIn=512, NetOut=1536}
local strings = {IPAddress='192.168.1.20', NetworkName='Ethernet'}
local options, assertions = {}, 0
local realDate = os.date
SKIN = {}
function SKIN:GetVariable(name, default) return vars[name] or default end
function SKIN:GetMeasure(name)
    local key = name:gsub('^Measure', '')
    return {
        GetValue=function() return values[key] end,
        GetStringValue=function() return strings[key] or '' end
    }
end
function SKIN:Bang(bang, meter, name, value)
    if bang == '!SetOption' then
        options[meter] = options[meter] or {}
        options[meter][name] = value
    elseif bang == '!SetVariable' then
        vars[meter] = name
    end
end
function os.date(format) assert(format == '*t'); return clock end
local function check(condition, message)
    assert(condition, message)
    assertions = assertions + 1
end
local function near(actual, expected) return math.abs(tonumber(actual) - expected) < 0.02 end
local function endpoint(shape)
    local _, _, x, y = shape:match('Line ([%d.%-]+),([%d.%-]+),([%d.%-]+),([%d.%-]+)')
    return x, y
end
local dashboard = dofile('ShiriCalendar/@Resources/Scripts/Dashboard.lua')
dashboard.Initialize()
dashboard.Update()
check(options.ClockHour.Text == '00' and options.ClockMinute.Text == '00:00', 'Midnight keeps both leading zeros')
local x, y = endpoint(options.ClockHands.Shape3)
check(near(x,100) and near(y,38), 'Second hand points straight up at midnight')
x, y = endpoint(options.ClockHands.Shape)
check(near(x,100) and near(y,65), 'Hour hand points at twelve at midnight')
check(options.ClockHands.Shape:find('225,235,245,56',1,true) and options.ClockHands.Shape3:find('214,112,104,191',1,true), 'All hands use translucent theme colors over digital digits')
check(options.ClockTicks.Shape and options.ClockTicks.Shape60 and not options.ClockTicks.Shape61, 'Exactly sixty dial ticks are generated')
check(options.SystemCPUValue.Text == '37%', 'CPU usage is a bounded percent')
check(options.SystemMemoryValue.Text == '8.0 GiB / 32.0 GiB  ·  25%', 'Physical bytes are converted into capacity and percent')
check(options.SystemMemoryBar.Shape2:find('41.00',1,true), 'Memory bar represents one quarter of its width')
check(options.SystemDiskValue.Text == 'R 2.0 MiB/s   W 1.0 KiB/s  ·  80%', 'Disk row shows read/write rates with the used-space percent')
check(options.SystemDiskBar.Shape2:find('131.20',1,true), 'Disk bar represents four fifths of its width')
check(options.SystemDiskValue.ToolTipText:find('400.0 GiB / 500.0 GiB',1,true), 'Drive tooltip reports used and total capacities')
check(options.SystemDiskValue.ToolTipText:find('D:',1,true), 'Drive tooltip follows the configured disk')
check(options.SystemNetworkValue.Text == '↓ 512 B/s   ↑ 1.5 KiB/s', 'Network send and receive units are independent')
check(options.SystemIPValue.Text == '192.168.1.20', 'Local adapter address is displayed')
clock = {hour=23,min=59,sec=45}
dashboard.Update()
check(options.ClockHour.Text == '23' and options.ClockMinute.Text == '59:45', 'Evening clock uses minute and second display')
x,y = endpoint(options.ClockHands.Shape3)
check(near(x,30) and near(y,108), 'Forty-five seconds points straight left')
local before = options.ClockHands.Shape3
clock.sec = 46
dashboard.Update()
check(options.ClockHands.Shape3 ~= before, 'Second hand advances without waiting for the minute to change')
clock = {hour=3,min=0,sec=0}
dashboard.Update()
x,y = endpoint(options.ClockHands.Shape)
check(near(x,143) and near(y,108), 'Three oclock hour hand points right')
vars.Scale='1.25'
dashboard.Initialize()
dashboard.Update()
x,y = endpoint(options.ClockHands.Shape)
check(near(x,178.75) and near(y,135), 'Clock geometry scales with the rest of the app')
strings.IPAddress='10.0.0.25'
strings.NetworkName='Wi-Fi #test#[!Quit]'
dashboard.Update()
check(options.SystemIPValue.Text=='10.0.0.25', 'Adapter changes update the displayed address')
check(not options.SystemIPValue.ToolTipText:find('#test#',1,true) and not options.SystemIPValue.ToolTipText:find('[!Quit]',1,true), 'Adapter names cannot inject Rainmeter syntax')
strings.IPAddress='0.0.0.0'
dashboard.Update()
check(options.SystemIPValue.Text=='未连接' and options.SystemNetworkValue.Text=='未连接', 'Disconnected adapters have explicit placeholders')
values.MemoryTotal=0
values.DiskTotal=0
values.CPU=999
dashboard.Update()
check(options.SystemMemoryValue.Text=='—' and options.SystemDiskValue.Text:find('·  —',1,true), 'Unavailable capacity never divides by zero')
check(options.SystemCPUValue.Text=='100%', 'Unexpected CPU values cannot overflow the bar')
values.CPU=0/0
values.DiskRead=math.huge
dashboard.Update()
check(options.SystemCPUValue.Text=='—' and options.SystemDiskValue.Text:find('R —',1,true), 'Non-finite counters are unavailable instead of fake numbers')
vars.MonitorDrives='C:|D:|E:'
vars.MonitorDrive='C:'
dashboard.CycleDrive()
check(vars.MonitorDrive=='D:', 'Clicking the drive label advances to the next configured drive')
dashboard.CycleDrive()
check(vars.MonitorDrive=='E:', 'Repeated clicks continue through the configured list')
dashboard.CycleDrive()
check(vars.MonitorDrive=='C:', 'Cycling wraps back to the first configured drive')
vars.MonitorDrives='C:'
vars.MonitorDrive='C:'
dashboard.CycleDrive()
check(vars.MonitorDrive=='C:', 'A single configured drive stays put when clicked')
vars.MonitorDrives='c:, d:\\'
vars.MonitorDrive='X:'
dashboard.CycleDrive()
check(vars.MonitorDrive=='C:', 'Drive letters are normalized and an unlisted current drive starts from the list head')
os.date=realDate
print('PASS: ' .. assertions .. ' clock/system assertions.')
