import Foundation

public struct Day: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(_ text: String) {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), (1...Day.length(year: p[0], month: p[1])).contains(p[2]) else { return nil }
        self.init(p[0], p[1], p[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let d = Day(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad day \(text)"))
        }
        self = d
    }

    public static func length(year: Int, month: Int) -> Int {
        switch month {
        case 2: return year % 400 == 0 || (year % 4 == 0 && year % 100 != 0) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    public var weekday: Int {
        let t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
        let y = month < 3 ? year - 1 : year
        let sunday0 = (y + y / 4 - y / 100 + y / 400 + t[month - 1] + day) % 7
        return (sunday0 + 6) % 7
    }

    public var next: Day {
        if day < Day.length(year: year, month: month) { return Day(year, month, day + 1) }
        return month < 12 ? Day(year, month + 1, 1) : Day(year + 1, 1, 1)
    }

    public var previous: Day {
        if day > 1 { return Day(year, month, day - 1) }
        let y = month > 1 ? year : year - 1, m = month > 1 ? month - 1 : 12
        return Day(y, m, Day.length(year: y, month: m))
    }

    public func adding(_ days: Int) -> Day {
        var d = self
        for _ in 0..<abs(days) { d = days > 0 ? d.next : d.previous }
        return d
    }

    public func startOfWeek(_ start: Int) -> Day { adding(-((weekday - start + 7) % 7)) }

    public func weekly(until end: Day) -> [Day] {
        var list: [Day] = [], d = self
        while d <= end {
            list.append(d)
            d = d.adding(7)
        }
        return list
    }

    public var schoolYearEnd: Day { Day(month >= 4 ? year + 1 : year, 3, 31) }

    public static func nth(_ n: Int, weekday: Int, year: Int, month: Int) -> Day? {
        let first = Day(year, month, 1).weekday
        let d = 1 + (weekday - first + 7) % 7 + (n - 1) * 7
        return d <= length(year: year, month: month) ? Day(year, month, d) : nil
    }
}

public enum Alignment: String, Codable, Sendable {
    case sameDate, sameWeekday

    public func lastYear(of day: Day) -> Day? {
        switch self {
        case .sameDate:
            return day.day <= Day.length(year: day.year - 1, month: day.month) ? Day(day.year - 1, day.month, day.day) : nil
        case .sameWeekday:
            return Day.nth((day.day - 1) / 7 + 1, weekday: day.weekday, year: day.year - 1, month: day.month)
        }
    }
}
