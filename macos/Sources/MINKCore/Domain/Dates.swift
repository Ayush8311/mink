import Foundation

/// Local calendar days as "YYYY-MM-DD" keys, exactly like the web app (`src/lib/dates.js`)
/// and Android (`core/Dates.kt`). A key is a calendar day, never a timestamp, so it can't
/// shift with the time zone. Keys compare correctly as plain strings.
///
/// Day arithmetic uses the proleptic Gregorian day number, so it never allocates a
/// formatter or a `Calendar` on hot paths (statistics walk thousands of days).
public enum Dates {
    // MARK: Day numbers

    /// Days since 1970-01-01 for a civil date (Howard Hinnant's algorithm).
    static func dayNumber(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let y2 = m <= 2 ? y - 1 : y
        let era = (y2 >= 0 ? y2 : y2 - 399) / 400
        let yoe = y2 - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func civil(_ n: Int) -> (Int, Int, Int) {
        let z = n + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    static func parts(_ key: String) -> (Int, Int, Int)? {
        let u = Array(key.utf8)
        guard u.count == 10, u[4] == 45, u[7] == 45 else { return nil }
        func num(_ r: Range<Int>) -> Int? {
            var v = 0
            for i in r {
                let c = Int(u[i]) - 48
                guard c >= 0, c <= 9 else { return nil }
                v = v * 10 + c
            }
            return v
        }
        guard let y = num(0..<4), let m = num(5..<7), let d = num(8..<10) else { return nil }
        return (y, m, d)
    }

    static func number(_ key: String) -> Int {
        guard let (y, m, d) = parts(key) else { return 0 }
        return dayNumber(y, m, d)
    }

    static func key(_ n: Int) -> String {
        let (y, m, d) = civil(n)
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    // MARK: Keys

    public static func toKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func todayKey(now: Date = Date()) -> String { toKey(now) }

    public static func isDateKey(_ value: String?) -> Bool {
        guard let value, let (y, m, d) = parts(value), m >= 1, m <= 12, d >= 1 else { return false }
        return key(dayNumber(y, m, d)) == value
    }

    public static func addDays(_ key: String, _ amount: Int) -> String { Self.key(number(key) + amount) }

    /// 0 = Sunday … 6 = Saturday, like JavaScript's `Date#getDay()`.
    public static func weekday(_ key: String) -> Int {
        // 1970-01-01 was a Thursday (4).
        let w = (number(key) + 4) % 7
        return w < 0 ? w + 7 : w
    }

    /// Weeks start on Monday.
    public static func weekStart(_ key: String) -> String {
        let shift = (weekday(key) + 6) % 7
        return addDays(key, -shift)
    }

    public static func weekDays(_ key: String) -> [String] {
        let start = number(weekStart(key))
        return (0..<7).map { Self.key(start + $0) }
    }

    public static func range(_ start: String, _ end: String) -> [String] {
        let a = number(start), b = number(end)
        guard a <= b else { return [] }
        return (a...b).map { key($0) }
    }

    /// The `count` days ending on `end`, oldest first.
    public static func recentDays(_ end: String, _ count: Int) -> [String] {
        let e = number(end)
        return (0..<count).reversed().map { key(e - $0) }
    }

    public static func daysInMonth(_ y: Int, _ m: Int) -> Int {
        let (ny, nm) = m == 12 ? (y + 1, 1) : (y, m + 1)
        return dayNumber(ny, nm, 1) - dayNumber(y, m, 1)
    }

    public static func monthDays(_ key: String) -> [String] {
        guard let (y, m, _) = parts(key) else { return [] }
        let first = dayNumber(y, m, 1)
        return (0..<daysInMonth(y, m)).map { Self.key(first + $0) }
    }

    public static func monthStart(_ key: String) -> String { String(key.prefix(7)) + "-01" }

    /// First day of the month `delta` months away from the month containing `key`.
    public static func shiftMonth(_ key: String, _ delta: Int) -> String {
        guard let (y, m, _) = parts(key) else { return key }
        let total = y * 12 + (m - 1) + delta
        let ny = total >= 0 ? total / 12 : (total - 11) / 12
        return String(format: "%04d-%02d-01", ny, total - ny * 12 + 1)
    }

    public static func sameMonth(_ a: String, _ b: String) -> Bool { a.prefix(7) == b.prefix(7) }

    public static func dayOfMonth(_ key: String) -> Int { parts(key)?.2 ?? 1 }

    public static func date(_ key: String, calendar: Calendar = .current) -> Date {
        let (y, m, d) = parts(key) ?? (1970, 1, 1)
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) ?? Date()
    }

    // MARK: Formatting (en-US, like both other apps)

    private static let en = Locale(identifier: "en_US")
    private static func format(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = en
        f.dateFormat = pattern
        return f
    }

    private static let monthYear = format("MMMM yyyy")
    private static let monthName = format("MMMM")
    private static let monthDay = format("MMM d")
    private static let fullDate = format("EEEE, MMMM d")
    private static let weekdayShort = format("EEE")
    private static let weekdayLong = format("EEEE")
    private static let weekdayMonthDay = format("EEE, MMM d")
    private static let monthDayYear = format("MMM d, yyyy")
    private static let weekdayLongMonthDay = format("EEEE, MMM d")

    public static func formatMonthYear(_ key: String) -> String { monthYear.string(from: date(key)) }
    public static func formatMonthName(_ key: String) -> String { monthName.string(from: date(key)) }
    public static func formatMonthDay(_ key: String) -> String { monthDay.string(from: date(key)) }
    public static func formatFullDate(_ key: String) -> String { fullDate.string(from: date(key)) }
    public static func formatWeekdayShort(_ key: String) -> String { weekdayShort.string(from: date(key)) }
    public static func formatWeekdayLong(_ key: String) -> String { weekdayLong.string(from: date(key)) }
    public static func formatPostpone(_ key: String) -> String { weekdayLongMonthDay.string(from: date(key)) }

    /// "Oct 12 – 18" or "Sep 28 – Oct 4".
    public static func formatWeekRange(_ start: String) -> String {
        let end = addDays(start, 6)
        let tail = sameMonth(start, end) ? String(dayOfMonth(end)) : formatMonthDay(end)
        return "\(formatMonthDay(start)) – \(tail)"
    }

    /// "Today", "Tomorrow", "Yesterday", "Wed, Oct 21", "Jan 4, 2027" (tasks.js `formatDueDate`).
    public static func formatDueDate(_ key: String, today: String) -> String {
        if key == today { return "Today" }
        if key == addDays(today, 1) { return "Tomorrow" }
        if key == addDays(today, -1) { return "Yesterday" }
        if key.prefix(4) != today.prefix(4) { return monthDayYear.string(from: date(key)) }
        let inWeek = key > today && key <= addDays(today, 6)
        return inWeek ? weekdayMonthDay.string(from: date(key)) : formatMonthDay(key)
    }
}
