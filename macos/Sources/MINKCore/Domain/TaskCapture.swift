import Foundation

/// Parses a task draft locally. An unrecognized fragment stays in the title, even
/// when it resembles an attribute. Ranges are UTF-16 offsets into the original input.
public enum TaskCapture {
    public enum Attribute: String, Sendable, Hashable {
        case date, time, timeRange, list, priority, estimate, reminder
    }

    public struct Match: Sendable, Equatable {
        public var attribute: Attribute
        public var range: NSRange
    }

    public struct Issue: Sendable, Equatable {
        public var range: NSRange
        public var message: String
    }

    public struct Result: Sendable, Equatable {
        public var title = ""
        public var day: String?
        public var time: String?
        public var endTime: String?
        public var listID: String?
        public var priority: Priority?
        public var effortMinutes: Int?
        public var effortMayBeSchedule = false
        public var scheduledMinutes: Int?
        public var reminder: Reminder.Kind?
        public var absoluteReminder: Int64?
        public var matches: [Match] = []
        public var issues: [Issue] = []

        public init() {}

        public func has(_ attribute: Attribute) -> Bool { matches.contains { $0.attribute == attribute } }
    }

    private static let clock = #"\d{1,2}(?::\d{2})?(?:\s*[ap]\.?m\.?)?"#
    private static let list = expression(#"(?<!\S)#(?:"([^"]+)"|([\p{L}\p{N}_-]+))(?![\p{L}\p{N}_-])"#)
    private static let priority = expression(#"(?<!\S)!([\p{L}]+)\b"#)
    private static let relativeReminder = expression(#"\bremind me\s+(\d{1,4})\s+(minutes?|mins?|hours?|hrs?|days?)\s+before\b"#)
    private static let absoluteReminder = expression(#"\bremind me\s+(today|tomorrow|\d{4}-\d{2}-\d{2})\s+at\s+("# + clock + #")(?![\p{L}\d:])"#)
    private static let remainingReminder = expression(#"\bremind me\b.*$"#)
    private static let timeRange = expression(#"\bfrom\s+("# + clock + #")\s+to\s+("# + clock + #")(?![\p{L}\d:])"#)
    private static let time = expression(#"\bat\s+("# + clock + #")(?![\p{L}\d:])"#)
    private static let estimate = expression(#"\b(estimated\s+|for\s+)(\d{1,4})\s+(minutes?|mins?|hours?|hrs?)\b"#)
    private static let relativeDate = expression(#"\b(?:next\s+)?(today|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#)
    private static let isoDate = expression(#"\b(?:on\s+)?(\d{4}-\d{2}-\d{2})\b"#)
    private static let numericDate = expression(#"\b(?:on\s+)?(\d{1,2})/(\d{1,2})(?:/(\d{4}))?\b"#)
    private static let namedDate = expression(#"\b(?:on\s+)?(\d{1,2})\s+([\p{L}.]+)(?:\s+(\d{4}))?\b"#)
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    public static func parse(
        _ source: String,
        lists: [TaskList] = [],
        now: Date = .now,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> Result {
        var calendar = calendar
        if calendar.identifier != .gregorian {
            let zone = calendar.timeZone
            calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
        }
        let currentDay = Dates.toKey(now, calendar: calendar)
        let text = source as NSString
        let entire = NSRange(location: 0, length: text.length)
        var draft = Result()

        func tokens(_ pattern: NSRegularExpression) -> [NSTextCheckingResult] {
            pattern.matches(in: source, range: entire).filter { token in
                !draft.matches.contains { NSIntersectionRange($0.range, token.range).length > 0 } &&
                !draft.issues.contains { NSIntersectionRange($0.range, token.range).length > 0 }
            }
        }
        func value(_ token: NSTextCheckingResult, _ index: Int) -> String {
            let range = token.range(at: index)
            return range.location == NSNotFound ? "" : text.substring(with: range)
        }
        func recognize(_ attribute: Attribute, _ token: NSTextCheckingResult) -> Bool {
            guard !draft.has(attribute) else { issue(token, "Only one \(attribute.rawValue) can be applied."); return false }
            draft.matches.append(Match(attribute: attribute, range: token.range))
            return true
        }
        func issue(_ token: NSTextCheckingResult, _ message: String) {
            draft.issues.append(Issue(range: token.range, message: message))
        }

        for token in tokens(list) {
            let quoted = value(token, 1)
            let name = quoted.isEmpty ? value(token, 2) : quoted
            let candidates = lists.filter { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == .orderedSame }
            if name.caseInsensitiveCompare("General") == .orderedSame {
                if recognize(.list, token) { draft.listID = nil }
            } else if candidates.count == 1, let match = candidates.first {
                if recognize(.list, token) { draft.listID = match.id }
            } else {
                issue(token, candidates.isEmpty ? "No list named “\(name)”." : "More than one list is named “\(name)”.")
            }
        }

        for token in tokens(priority) {
            let name = value(token, 1).lowercased()
            if let priority = Priority(rawValue: name == "med" ? "medium" : name) ?? Priority.allCases.first(where: { $0.label.lowercased() == name }) {
                if recognize(.priority, token) { draft.priority = priority }
            } else { issue(token, "Unknown task priority.") }
        }

        for token in tokens(relativeReminder) {
            let total = (Int(value(token, 1)) ?? 0) * unitMinutes(value(token, 2))
            let kinds: [Int: Reminder.Kind] = [0: .scheduled, 5: .fiveMinutes, 10: .tenMinutes, 15: .fifteenMinutes,
                                                30: .thirtyMinutes, 60: .hour, 1440: .day]
            guard let kind = kinds[total] else { issue(token, "Choose an available reminder offset in the editor."); continue }
            if recognize(.reminder, token) { draft.reminder = kind }
        }
        for token in tokens(absoluteReminder) {
            let dayWord = value(token, 1).lowercased()
            let day = dayWord == "today" ? currentDay : dayWord == "tomorrow" ? Dates.addDays(currentDay, 1) : dayWord
            guard let time = parseTime(value(token, 2)),
                  let moment = localDate(day: day, time: time, calendar: calendar), moment > now else {
                issue(token, "Choose a valid future reminder date and time.")
                continue
            }
            if recognize(.reminder, token) {
                draft.reminder = .absolute
                draft.absoluteReminder = Int64(moment.timeIntervalSince1970 * 1000)
            }
        }
        for token in tokens(remainingReminder) { issue(token, "Choose a reminder time or offset in the editor.") }

        for token in tokens(timeRange) {
            guard let start = parseTime(value(token, 1)), let end = parseTime(value(token, 2)), start != end else {
                issue(token, "Enter different, explicit start and end times.")
                continue
            }
            if recognize(.timeRange, token) {
                draft.time = start
                draft.endTime = end
                draft.scheduledMinutes = (TaskCalendar.minutes(end) - TaskCalendar.minutes(start) + 1440) % 1440
            }
        }
        for token in tokens(time) {
            guard let parsed = parseTime(value(token, 1)), draft.time == nil else {
                issue(token, "Enter one explicit task time.")
                continue
            }
            if recognize(.time, token) { draft.time = parsed }
        }

        for token in tokens(isoDate) {
            let day = value(token, 1)
            guard Dates.isDateKey(day) else { issue(token, "Enter a valid calendar date."); continue }
            if recognize(.date, token) { draft.day = day }
        }
        for token in tokens(numericDate) {
            guard let first = Int(value(token, 1)), let second = Int(value(token, 2)), max(first, second) > 12 || first == second else {
                issue(token, "This numeric date is ambiguous. Use YYYY-MM-DD or a named month.")
                continue
            }
            guard let day = dateKey(day: max(first, second), month: min(first, second), year: Int(value(token, 3)), currentDay: currentDay) else {
                issue(token, "Enter a valid calendar date.")
                continue
            }
            if recognize(.date, token) { draft.day = day }
        }
        let monthFormatter = DateFormatter()
        monthFormatter.locale = locale
        monthFormatter.calendar = calendar
        let names = [monthFormatter.monthSymbols, monthFormatter.shortMonthSymbols, monthFormatter.standaloneMonthSymbols]
        for token in tokens(namedDate) {
            let name = value(token, 2).trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let monthIndex = names.lazy.compactMap { months in
                months?.firstIndex { candidate in
                    let candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    return candidate.compare(name, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == .orderedSame
                }
            }.first
            guard let monthIndex, let number = Int(value(token, 1)) else { continue }
            guard let day = dateKey(day: number, month: monthIndex + 1, year: Int(value(token, 3)), currentDay: currentDay) else {
                issue(token, "Enter a valid calendar date.")
                continue
            }
            if recognize(.date, token) { draft.day = day }
        }
        for token in tokens(relativeDate) {
            let dayWord = value(token, 1).lowercased()
            let day: String
            switch dayWord {
            case "today", "tonight": day = currentDay
            case "tomorrow": day = Dates.addDays(currentDay, 1)
            default:
                guard let weekday = weekdays.firstIndex(of: dayWord) else { continue }
                let offset = (weekday + 1 - calendar.component(.weekday, from: now) + 7) % 7
                day = Dates.addDays(currentDay, offset == 0 ? 7 : offset)
            }
            if recognize(.date, token) {
                draft.day = day
                if dayWord == "tonight", draft.time == nil { draft.time = "20:00" }
            }
        }
        for token in tokens(estimate) {
            let total = (Int(value(token, 2)) ?? 0) * unitMinutes(value(token, 3))
            guard (1...1440).contains(total) else { issue(token, "Enter a duration from 1 minute to 24 hours."); continue }
            if recognize(.estimate, token) {
                draft.effortMinutes = total
                draft.effortMayBeSchedule = value(token, 1).lowercased().hasPrefix("for")
            }
        }

        let title = NSMutableString(string: source)
        for match in draft.matches.sorted(by: { $0.range.location > $1.range.location }) {
            title.replaceCharacters(in: match.range, with: " ")
        }
        draft.title = draft.matches.isEmpty ? source.trimmingCharacters(in: .whitespacesAndNewlines)
            : (title as String).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        draft.matches.sort { $0.range.location < $1.range.location }
        draft.issues.sort { $0.range.location < $1.range.location }
        return draft
    }

    private static func expression(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static func unitMinutes(_ value: String) -> Int {
        let value = value.lowercased()
        return value.hasPrefix("h") ? 60 : value.hasPrefix("d") ? 1440 : 1
    }

    private static func parseTime(_ raw: String) -> String? {
        var input = raw.lowercased().filter { !$0.isWhitespace && $0 != "." }
        let meridiem = input.hasSuffix("am") ? "am" : input.hasSuffix("pm") ? "pm" : nil
        if meridiem != nil { input = String(input.dropLast(2)) }
        let parts = input.split(separator: ":")
        guard let first = parts.first, var hour = Int(first), parts.count <= 2,
              meridiem != nil || parts.count == 2 else { return nil }
        let minute = parts.count == 2 ? Int(parts[1]) ?? -1 : 0
        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (meridiem == "pm" ? 12 : 0)
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    private static func dateKey(day: Int, month: Int, year: Int?, currentDay: String) -> String? {
        guard let currentYear = Int(currentDay.prefix(4)) else { return nil }
        let years = year.map { [$0] } ?? Array(currentYear...(currentYear + 8))
        for candidate in years {
            let key = String(format: "%04d-%02d-%02d", candidate, month, day)
            if Dates.isDateKey(key), year != nil || key >= currentDay { return key }
        }
        return nil
    }

    public static func isValidLocalTime(day: String, time: String, calendar: Calendar = .current) -> Bool {
        TaskRules.isTime(time) && localDate(day: day, time: time, calendar: calendar) != nil
    }

    private static func localDate(day: String, time: String, calendar: Calendar) -> Date? {
        guard Dates.isDateKey(day), let (year, month, day) = Dates.parts(day) else { return nil }
        let minutes = TaskCalendar.minutes(time)
        var parts = DateComponents()
        parts.year = year; parts.month = month; parts.day = day
        parts.hour = minutes / 60; parts.minute = minutes % 60
        guard let date = calendar.date(from: parts),
              calendar.component(.hour, from: date) == parts.hour,
              calendar.component(.minute, from: date) == parts.minute else { return nil }
        return date
    }
}
