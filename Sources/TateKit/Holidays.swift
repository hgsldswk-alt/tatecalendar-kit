import Foundation

public enum Holidays {
    public static func japan(year: Int) -> [Day: String] {
        var out: [Day: String] = [
            Day(year, 1, 1): "元日",
            Day(year, 2, 11): "建国記念の日",
            Day(year, 2, 23): "天皇誕生日",
            Day(year, 4, 29): "昭和の日",
            Day(year, 5, 3): "憲法記念日",
            Day(year, 5, 4): "みどりの日",
            Day(year, 5, 5): "こどもの日",
            Day(year, 8, 11): "山の日",
            Day(year, 11, 3): "文化の日",
            Day(year, 11, 23): "勤労感謝の日",
        ]
        out[Day.nth(2, weekday: 0, year: year, month: 1)!] = "成人の日"
        out[Day.nth(3, weekday: 0, year: year, month: 7)!] = "海の日"
        out[Day.nth(3, weekday: 0, year: year, month: 9)!] = "敬老の日"
        out[Day.nth(2, weekday: 0, year: year, month: 10)!] = "スポーツの日"
        out[Day(year, 3, equinox(20.8431, year))] = "春分の日"
        out[Day(year, 9, equinox(23.2488, year))] = "秋分の日"

        let base = out
        for day in base.keys.sorted() where day.weekday == 6 {
            var next = day.next
            while out[next] != nil { next = next.next }
            out[next] = "振替休日"
        }
        for day in base.keys.sorted() {
            let middle = day.next
            if base[middle.next] != nil && out[middle] == nil && middle.weekday != 6 {
                out[middle] = "国民の休日"
            }
        }
        return out
    }

    private static func equinox(_ base: Double, _ year: Int) -> Int {
        Int(base + 0.242194 * Double(year - 1980)) - (year - 1980) / 4
    }
}
