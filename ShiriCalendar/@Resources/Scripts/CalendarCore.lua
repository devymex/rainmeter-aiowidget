-- Pure Gregorian calendar helpers, compatible with Rainmeter's Lua 5.1.
local C = {}

function C.IsLeap(year)
    return year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
end

function C.DaysInMonth(year, month)
    local days = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
    if month == 2 and C.IsLeap(year) then return 29 end
    return days[month]
end

function C.ShiftMonth(year, month, delta)
    local index = year * 12 + month - 1 + delta
    return math.floor(index / 12), index % 12 + 1
end

function C.Key(year, month, day)
    return string.format('%04d-%02d-%02d', year, month, day)
end

-- Monday = 1, Sunday = 7. No timestamps: unaffected by DST or UTC offsets.
function C.Weekday(year, month, day)
    local offsets = {0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4}
    if month < 3 then year = year - 1 end
    local sundayZero = (year + math.floor(year / 4) - math.floor(year / 100)
        + math.floor(year / 400) + offsets[month] + day) % 7
    return (sundayZero + 6) % 7 + 1
end

function C.AddDays(year, month, day, delta)
    day = day + delta
    while day < 1 do
        year, month = C.ShiftMonth(year, month, -1)
        day = day + C.DaysInMonth(year, month)
    end
    while day > C.DaysInMonth(year, month) do
        day = day - C.DaysInMonth(year, month)
        year, month = C.ShiftMonth(year, month, 1)
    end
    return year, month, day
end

function C.BuildGrid(year, month)
    local result = {}
    local offset = C.Weekday(year, month, 1) - 1
    for i = 1, 42 do
        local y, m, d = C.AddDays(year, month, 1, i - 1 - offset)
        result[i] = {year = y, month = m, day = d, key = C.Key(y, m, d), current = m == month and y == year}
    end
    return result
end

function C.Kind(year, month, day, holiday)
    if holiday then return holiday.kind == 'H' and 'holiday' or 'workday' end
    return C.Weekday(year, month, day) >= 6 and 'weekend' or 'normal'
end

return C
