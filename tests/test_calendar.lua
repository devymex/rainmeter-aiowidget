local C = dofile('ShiriCalendar/@Resources/Scripts/CalendarCore.lua')
local assertions = 0
local function check(value, message)
    assert(value, message)
    assertions = assertions + 1
end

check(C.IsLeap(2000), '400-year leap rule')
check(not C.IsLeap(1900), 'Century non-leap rule')
check(C.DaysInMonth(2024, 2) == 29, 'Leap February')
check(C.DaysInMonth(2026, 2) == 28, 'Normal February')
check(C.Weekday(2026, 12, 16) == 3, 'Known Wednesday')
check(C.Weekday(1970, 1, 1) == 4, 'Epoch Thursday')
check(C.Weekday(2000, 1, 1) == 6, 'Millennium Saturday')
local y, m = C.ShiftMonth(2026, 1, -1)
check(y == 2025 and m == 12, 'Previous year navigation')
y, m = C.ShiftMonth(2026, 12, 1)
check(y == 2027 and m == 1, 'Next year navigation')
local d
y, m, d = C.AddDays(2024, 3, 1, -1)
check(C.Key(y, m, d) == '2024-02-29', 'Leap-day subtraction')
y, m, d = C.AddDays(2026, 12, 31, 1)
check(C.Key(y, m, d) == '2027-01-01', 'New-year addition')
check(C.Kind(2026, 1, 4, {kind = 'W'}) == 'workday', 'Sunday makeup workday overrides weekend')
check(C.Kind(2026, 1, 1, {kind = 'H'}) == 'holiday', 'Weekday holiday overrides normal workday')
check(C.Kind(2026, 1, 3) == 'weekend', 'Normal Saturday')
check(C.Kind(2026, 1, 5) == 'normal', 'Normal Monday')

-- Exhaustive 130-year check: all month layouts contain each day exactly once,
-- begin Monday, end Sunday, and remain consecutive at month/year boundaries.
for year = 1970, 2099 do
    for month = 1, 12 do
        local grid = C.BuildGrid(year, month)
        check(#grid == 42, 'Exactly six weeks')
        check(C.Weekday(grid[1].year, grid[1].month, grid[1].day) == 1, 'Monday-first grid')
        local count = 0
        for index, cell in ipairs(grid) do
            if cell.current then count = count + 1 end
            check(cell.day >= 1 and cell.day <= C.DaysInMonth(cell.year, cell.month), 'Valid date')
            check(C.Weekday(cell.year, cell.month, cell.day) == (index - 1) % 7 + 1, 'Weekday alignment')
            if index > 1 then
                local previous = grid[index - 1]
                y, m, d = C.AddDays(previous.year, previous.month, previous.day, 1)
                check(C.Key(y, m, d) == cell.key, 'Consecutive dates')
            end
        end
        check(count == C.DaysInMonth(year, month), 'Every current-month date appears once')
    end
end
print('PASS: ' .. assertions .. ' calendar assertions (Lua ' .. _VERSION .. ').')
