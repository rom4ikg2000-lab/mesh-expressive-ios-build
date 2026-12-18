import Foundation

struct WeekRequest: Hashable {
    let student: Int64
    let monday: String
}

struct SchoolWeek {
    let days: [Date]
    let calendar: Calendar

    init(containing date: Date, timeZone: TimeZone = .autoupdatingCurrent) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        self.calendar = calendar
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -offset, to: day)!
        days = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: monday)! }
    }

    static func key(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let parts = c.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    var startKey: String { Self.key(days[0], timeZone: calendar.timeZone) }
    var endKey: String { Self.key(days[6], timeZone: calendar.timeZone) }
    func move(_ date: Date, weeks: Int) -> Date {
        calendar.date(byAdding: .day, value: 7 * weeks, to: date) ?? date
    }

    static func date(fromKey key: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .autoupdatingCurrent
        return f.date(from: key)
    }
}

extension Homework {
    var dueDay: String? {
        [lesson_date_time, date].compactMap { $0 }.map { String($0.prefix(10)) }
            .first { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }
    }
}
