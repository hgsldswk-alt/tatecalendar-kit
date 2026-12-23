import Foundation

public struct ScanText: Codable, Sendable {
    public let t: String
    public let q: [Double]
    public let c: Double?

    public init(t: String, q: [Double], c: Double? = nil) {
        self.t = t
        self.q = q
        self.c = c
    }
}

public struct ScanPage: Codable, Sendable {
    public let w: Double
    public let h: Double
    public let obs: [ScanText]
    public let col: [ScanText]

    public init(w: Double, h: Double, obs: [ScanText], col: [ScanText] = []) {
        self.w = w
        self.h = h
        self.obs = obs
        self.col = col
    }
}

public struct ScanRow: Equatable, Sendable {
    public let day: Int
    public var text: String
    public var unsure: Bool
}

public struct ScanResult: Sendable {
    public let year: Int?
    public let month: Int?
    public var rows: [ScanRow]
}

public enum ScheduleParser {
    public static func parse(_ page: ScanPage, defaultYear: Int) -> ScanResult? {
        let w = page.w, h = page.h
        let texts = page.obs.filter { $0.q.count == 8 }
        let raw = texts.map { Box($0, w, h) }
        let long = raw.filter { $0.width > $0.h * 4 && abs($0.angle) < 0.3 }.map(\.angle)
        let ang = long.isEmpty ? 0 : median(long)
        let boxes = texts.map { Box($0, w, h, ang, w / 2, h / 2) }
        let column = page.col.filter { $0.q.count == 8 }.map { Box($0, w, h, ang, w / 2, h / 2) }
        let (year, month) = monthOf(boxes, h)
        var (seq, second) = anchors(boxes + column, month)
        if seq.count < 12, let month {
            let fitted = fitCalendar(boxes + column, year ?? defaultYear, month, h)
            if fitted.count > seq.count { seq = fitted }
        }
        guard seq.count >= 5 else { return nil }

        let last = Day.length(year: year ?? defaultYear, month: month ?? 12)
        let (centers, step) = rowCenters(seq, last)
        let tilt = fitAngle(boxes)
        let dateX = median(seq.map(\.box.x0))
        let medH = median(boxes.map(\.h))
        let top = centers[1]! - step * 0.55
        let bottom = centers[last]! + step * 0.55
        let weekdayRight = boxes.filter {
            lonelyWeekday.found($0.text) && top < $0.cy && $0.cy < bottom && dateX < $0.cx && $0.cx < dateX + step * 6
        }.map(\.x1)
        var left = weekdayRight.count >= 5 ? median(weekdayRight)
            : median(seq.map { $0.box.x0 + $0.box.h * ($0.isWeekday ? 1.1 : 2.6) })
        let header = boxes.filter { top - step * 4 < $0.cy && $0.cy < top + step * 0.2 && $0.x0 > dateX }
        let edge = left
        for b in header where leftSkip.atStart(noSpaces(b.text)) != nil && edge - medH < b.x0 && b.x0 < edge + medH * 3 {
            left = max(left, b.x1)
        }
        let titles = header.filter { headerWord.found(noSpaces($0.text)) && !otherHeader.found($0.text) }
        var right = w
        if let anchor = titles.max(by: { $0.cy < $1.cy }) {
            let nexts = header.filter { $0.x0 > anchor.x1 && otherHeader.found(noSpaces($0.text)) }.map(\.x0)
            if let next = nexts.min() { right = next - medH * 0.3 }
        }
        if let second { right = min(right, second - medH * 0.3) }

        let order = centers.keys.sorted()
        var bounds: [(day: Int, lo: Double, hi: Double)] = []
        for (i, d) in order.enumerated() {
            let lo = i > 0 ? (centers[order[i - 1]]! + centers[d]!) / 2 : top
            let hi = i + 1 < order.count ? (centers[d]! + centers[order[i + 1]]!) / 2 : bottom
            bounds.append((d, lo, hi))
        }
        var anchorOf: [ObjectIdentifier: Anchor] = [:]
        for a in seq { anchorOf[ObjectIdentifier(a.box)] = a }

        func stripWeekday(_ text: String, _ day: Int) -> String {
            let t = lstrip(text, " (（")
            if let year, let month, day <= last, t.first == week[Day(year, month, day).weekday] {
                return lstrip(String(t.dropFirst()), " )）曜日")
            }
            return weekdayPrefix.removing(text)
        }

        var parts: [Int: [(y: Double, x: Double, text: String, weak: Bool)]] = [:]
        for b in boxes {
            var text = b.text
            var x0 = b.x0
            if let a = anchorOf[ObjectIdentifier(b)] {
                text = a.isWeekday ? a.rest : stripWeekday(a.rest, a.day)
                x0 = max(left, b.x0 + b.h * 1.2)
            } else if b.x0 < left - b.h * 0.6 {
                if b.x1 < left + b.h * 2 { continue }
                if let m = dayPrefix.atStart(text) { text = rest(text, m) }
                if let d = bounds.first(where: { $0.lo <= b.cy && b.cy < $0.hi })?.day { text = stripWeekday(text, d) }
                x0 = left
            }
            text = trim(markRun.removing(weekdayPrefix.removing(text)))
            let head = b.cy < centers[1]! - step * 0.2 && (headerWord.found(text) || otherHeader.found(text))
            if text.isEmpty || head || noise.atStart(text) != nil { continue }
            if x0 >= right - b.h || b.x1 < left { continue }
            let y = b.cy - tan(tilt(b.cy)) * (max(b.x0, left) + min(b.width, step) / 2 - dateX)
            if let row = bounds.first(where: { $0.lo <= y && y < $0.hi }) {
                parts[row.day, default: []].append((b.cy, b.x0, text, b.confidence < 0.6))
            }
        }

        let found = Set(seq.map(\.day))
        let unit = max(1, medH * 0.8)
        let rows = (1...last).map { d -> ScanRow in
            let line = (parts[d] ?? []).sorted {
                let a = ($0.y / unit).rounded(.toNearestOrEven), b = ($1.y / unit).rounded(.toNearestOrEven)
                return a == b ? $0.x < $1.x : a < b
            }
            let text = line.map(\.text).joined(separator: " ")
            return ScanRow(day: d, text: text, unsure: !text.isEmpty && (!found.contains(d) || line.contains { $0.weak }))
        }
        return ScanResult(year: year, month: month, rows: rows)
    }


    private final class Box {
        let text: String
        let x0, x1, cx, cy, h, angle, width, confidence: Double

        init(_ o: ScanText, _ w: Double, _ h: Double, _ ang: Double = 0, _ ox: Double = 0, _ oy: Double = 0) {
            var p = stride(from: 0, to: 8, by: 2).map { (x: o.q[$0] * w, y: o.q[$0 + 1] * h) }
            if ang != 0 {
                let c = cos(-ang), s = sin(-ang)
                p = p.map { (x: ox + ($0.x - ox) * c - ($0.y - oy) * s, y: oy + ($0.x - ox) * s + ($0.y - oy) * c) }
            }
            text = ScheduleParser.normalized(o.t)
            x0 = p.map(\.x).min()!
            x1 = p.map(\.x).max()!
            cx = p.map(\.x).reduce(0, +) / 4
            cy = p.map(\.y).reduce(0, +) / 4
            self.h = (hypot(p[0].x - p[3].x, p[0].y - p[3].y) + hypot(p[1].x - p[2].x, p[1].y - p[2].y)) / 2
            angle = atan2(p[1].y - p[0].y, p[1].x - p[0].x)
            width = hypot(p[0].x - p[1].x, p[0].y - p[1].y)
            confidence = o.c ?? 1
        }
    }

    private struct Anchor {
        let left, cy: Double
        let day: Int
        let box: Box
        let rest: String
        let isWeekday: Bool
    }

    private static func monthOf(_ boxes: [Box], _ h: Double) -> (Int?, Int?) {
        let upper = boxes.filter { $0.cy < h * 0.25 }.sorted { $0.cy == $1.cy ? $0.cx < $1.cx : $0.cy < $1.cy }
        let top = digitGap.removing(upper.map(\.text).joined(separator: " "))
        var year: Int?
        if let m = reiwa.first(top) { year = 2018 + Int(group(top, m, 1)!)! }
        var month: Int?
        let explicit = boxes.compactMap { b in slashDate.atStart(b.text).map { Int(group(b.text, $0, 1)!)! } }
        if let m = title.first(top) {
            month = Int(group(top, m, 1)!)
        } else if explicit.count >= 5 {
            month = mode(explicit)
        } else if let m = plainMonth.first(top) {
            month = Int(group(top, m, 1)!)
        }
        if let m = western.first(top) {
            year = Int(group(top, m, 1)!)
            month = Int(group(top, m, 2)!)
        } else if let y = year, top.contains("年度"), let m = month, m <= 3 {
            year = y + 1
        }
        return (year, month)
    }

    private static func fitCalendar(_ boxes: [Box], _ year: Int, _ month: Int, _ h: Double) -> [Anchor] {
        let last = Day.length(year: year, month: month)
        let weekday = (0...last).map { $0 == 0 ? -1 : Day(year, month, $0).weekday }
        var events: [(box: Box, isWeekday: Bool, value: Int, rest: String)] = []
        for b in boxes {
            let t = Array(lstrip(b.text, " (（"))
            if let first = t.first, let index = week.firstIndex(of: first), t.count == 1 || " )）曜".contains(t[1]) {
                events.append((b, true, index, lstrip(String(t.dropFirst()), " )）曜日")))
            } else if let m = dayPrefix.atStart(b.text), let d = Int(group(b.text, m, 2)!), d >= 1, d <= last,
                      group(b.text, m, 1).map({ Int($0) == month }) ?? true {
                events.append((b, false, d, rest(b.text, m)))
            }
        }
        if events.count < 6 { return [] }
        let tol = median(events.map(\.box.h)) * 1.5
        let weekdays = events.filter(\.isWeekday)
        if weekdays.count < 6 { return [] }
        var cx = 0.0, most = -1
        for e in weekdays {
            let n = weekdays.filter { abs($0.box.x0 - e.box.x0) < tol }.count
            if n > most { (cx, most) = (e.box.x0, n) }
        }
        let col = stable(events.filter { -tol * 3 < $0.box.x0 - cx && $0.box.x0 - cx < tol }) { $0.box.cy < $1.box.cy }
        func fits(_ e: (box: Box, isWeekday: Bool, value: Int, rest: String), _ d: Int) -> Bool {
            e.isWeekday ? weekday[d] == e.value : d == e.value
        }
        var best: (score: (Int, Int, Double), hit: [Int: (box: Box, isWeekday: Bool, value: Int, rest: String)])?
        for (i, a) in col.enumerated() {
            for c in col.dropFirst(i + 1) {
                let dy = c.box.cy - a.box.cy
                if dy <= tol { continue }
                for di in 1...last where fits(a, di) {
                    if di >= last { continue }
                    for dj in (di + 1)...last where fits(c, dj) {
                        let step = dy / Double(dj - di)
                        if !(h / 80 < step && step < h / 24) { continue }
                        let base = a.box.cy - step * Double(di)
                        var hit: [Int: (box: Box, isWeekday: Bool, value: Int, rest: String)] = [:]
                        var err = 0.0
                        for e in col {
                            let n = ((e.box.cy - base) / step).rounded(.toNearestOrEven)
                            let off = abs(e.box.cy - base - step * n)
                            if n >= 1 && n <= Double(last) && fits(e, Int(n)) && off < 0.35 * step && hit[Int(n)] == nil {
                                hit[Int(n)] = e
                                err += off
                            }
                        }
                        let score = (hit.count, -(hit.keys.min() ?? 99), -err / Double(max(1, hit.count)))
                        if best == nil || score > best!.score { best = (score, hit) }
                    }
                }
            }
        }
        guard let best else { return [] }
        return best.hit.keys.sorted().map { d in
            let e = best.hit[d]!
            return Anchor(left: e.box.x0 + min(e.box.h, e.box.width) * 0.5, cy: e.box.cy, day: d, box: e.box, rest: e.rest,
                          isWeekday: e.isWeekday)
        }
    }

    private static func anchors(_ boxes: [Box], _ month: Int?) -> ([Anchor], Double?) {
        var cands: [Anchor] = []
        for b in boxes {
            guard let m = dayPrefix.atStart(b.text), let d = Int(group(b.text, m, 2)!), d >= 1, d <= 31 else { continue }
            if let explicit = group(b.text, m, 1), let month, Int(explicit) != month { continue }
            let left = b.x0 + min(b.h, b.width) * 0.5
            if !cands.contains(where: { $0.day == d && abs($0.cy - b.cy) < b.h && abs($0.left - left) < b.h * 3 }) {
                cands.append(Anchor(left: left, cy: b.cy, day: d, box: b, rest: rest(b.text, m), isWeekday: false))
            }
        }
        var runs: [[Anchor]] = []
        let tol = cands.isEmpty ? 12 : max(12, median(cands.map(\.box.h)) * 1.2)
        for (i, a) in cands.enumerated() {
            for c in cands.dropFirst(i + 1) {
                if c.day == a.day || abs(c.cy - a.cy) < tol * 3 { continue }
                let slope = (c.left - a.left) / (c.cy - a.cy)
                if abs(slope) > 0.15 { continue }
                let line = stable(cands.filter { abs($0.left - (a.left + slope * ($0.cy - a.cy))) < tol }) { $0.cy < $1.cy }
                let seq = longestIncreasing(line)
                if seq.count >= 5 { runs.append(seq) }
            }
        }
        guard let most = runs.map(\.count).max() else { return ([], nil) }
        func x(_ r: [Anchor]) -> Double { median(r.map(\.left)) }
        let best = runs.filter { Double($0.count) >= Double(most) * 0.8 }
            .min { (floor(x($0) / (tol * 2)), -$0.count) < (floor(x($1) / (tol * 2)), -$1.count) }!
        let used = Set(best.map { ObjectIdentifier($0.box) })
        let bx = x(best)
        let others = runs.filter { r in
            r.count >= 10 && x(r) > bx + tol * 6 && !r.contains { used.contains(ObjectIdentifier($0.box)) }
        }
        return (best, others.map(x).min())
    }

    private static func longestIncreasing(_ items: [Anchor]) -> [Anchor] {
        if items.isEmpty { return [] }
        var score = [Int](repeating: 1, count: items.count)
        var back = [Int](repeating: -1, count: items.count)
        for i in items.indices {
            for j in 0..<i where items[j].day < items[i].day && items[j].cy < items[i].cy && score[j] + 1 > score[i] {
                score[i] = score[j] + 1
                back[i] = j
            }
        }
        var i = score.firstIndex(of: score.max()!)!
        var out: [Anchor] = []
        while i >= 0 {
            out.append(items[i])
            i = back[i]
        }
        return out.reversed()
    }

    private static func rowCenters(_ seq: [Anchor], _ last: Int) -> ([Int: Double], Double) {
        var known: [Int: Double] = [:]
        for a in seq { known[a.day] = a.cy }
        let days = known.keys.sorted()
        let step = median(zip(days, days.dropFirst()).map { (known[$1]! - known[$0]!) / Double($1 - $0) })
        var out: [Int: Double] = [:]
        for d in 1...last {
            if let y = known[d] {
                out[d] = y
                continue
            }
            let lo = days.last { $0 < d }, hi = days.first { $0 > d }
            if let lo, let hi {
                out[d] = known[lo]! + (known[hi]! - known[lo]!) * Double(d - lo) / Double(hi - lo)
            } else if let lo {
                out[d] = known[lo]! + step * Double(d - lo)
            } else if let hi {
                out[d] = known[hi]! - step * Double(hi - d)
            }
        }
        return (out, step)
    }

    private static func fitAngle(_ boxes: [Box]) -> (Double) -> Double {
        let pts = boxes.filter { $0.width > $0.h * 4 && abs($0.angle) < 0.2 }.map { (y: $0.cy, a: $0.angle) }
        if pts.count < 4 { return { _ in 0 } }
        var pairs: [Double] = []
        for (i, p) in pts.enumerated() {
            for q in pts.dropFirst(i + 1) where abs(q.y - p.y) > 200 {
                pairs.append((q.a - p.a) / (q.y - p.y))
            }
        }
        let k = pairs.isEmpty ? 0 : median(pairs)
        let c = median(pts.map { $0.a - k * $0.y })
        return { y in c + k * y }
    }


    private struct Pattern {
        let re: NSRegularExpression
        init(_ p: String) { re = try! NSRegularExpression(pattern: p) }
        private func all(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }
        func first(_ s: String) -> NSTextCheckingResult? { re.firstMatch(in: s, range: all(s)) }
        func found(_ s: String) -> Bool { first(s) != nil }
        func atStart(_ s: String) -> NSTextCheckingResult? { re.firstMatch(in: s, options: .anchored, range: all(s)) }
        func removing(_ s: String) -> String { re.stringByReplacingMatches(in: s, range: all(s), withTemplate: "") }
    }

    private static let week = Array("月火水木金土日")
    private static let headerWord = Pattern(#"行事|学校行事|校内行事|主な|予定(?!表)"#)
    private static let otherHeader = Pattern(#"朝|帰り|下校|給食|時程|日課|ALT|校外|出張|清掃|部活|放課後|バス|授業|備考|図書|SC|^\d年?$|^[1-7]$|時刻"#)
    private static let dayPrefix = Pattern(#"^(?:(\d{1,2})\s*[/月]\s*)?(\d{1,2})\s*日?(?=$|[\s(（]|[月火水木金土])"#)
    private static let weekdayPrefix = Pattern(#"^\s*(?:[(（][月火水木金土日][)）]|[月火水木金土日](?:曜日?)?(?=$|\s))\s*"#)
    private static let lonelyWeekday = Pattern(#"^[(（]?[月火水木金土日][)）]?$"#)
    private static let markRun = Pattern(#"^[#〇○OQ0◎△×□▶\s]{3,}"#)
    private static let leftSkip = Pattern(#"朝|日課|日程|時程|学年|帰り|下校"#)
    private static let noise = Pattern(#"^(?:\d{1,2}\s*[:：时時]\s*\d{2}分?.{0,2}|[\d①-⑨]|[月火水木金][1-7]|[○〇×✕◎△□－\-—―~～・…=|｜/\\]+|特|曜|曜日|日)$"#)
    private static let digitGap = Pattern(#"(?<=\d)\s+(?=\d)"#)
    private static let reiwa = Pattern(#"令和\s*(\d{1,2})\s*年"#)
    private static let title = Pattern(#"(?<!\d)(1[0-2]|[1-9])\s*月\s*(?:の)?\s*(?:行\s*事|予\s*定|下\s*校)"#)
    private static let slashDate = Pattern(#"(1[0-2]|[1-9])\s*[/月]\s*\d{1,2}"#)
    private static let plainMonth = Pattern(#"(?<!\d)(1[0-2]|[1-9])\s*月(?!\s*\d)"#)
    private static let western = Pattern(#"(20\d\d)\s*年\s*(1[0-2]|[1-9])\s*月(?!\s*\d)"#)

    private static func group(_ s: String, _ m: NSTextCheckingResult, _ i: Int) -> String? {
        Range(m.range(at: i), in: s).map { String(s[$0]) }
    }

    private static func rest(_ s: String, _ m: NSTextCheckingResult) -> String {
        guard let r = Range(m.range, in: s) else { return s }
        return trim(String(s[r.upperBound...]))
    }

    private static func normalized(_ s: String) -> String {
        var out = "", run = ""
        for c in s {
            if let v = c.unicodeScalars.first?.value, (0x2460...0x2473).contains(v) || (0x2776...0x2793).contains(v) || (0x3251...0x325F).contains(v) {
                out += run.precomposedStringWithCompatibilityMapping + String(c)
                run = ""
            } else {
                run.append(c)
            }
        }
        return trim(out + run.precomposedStringWithCompatibilityMapping)
    }

    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func lstrip(_ s: String, _ set: String) -> String { String(s.drop { set.contains($0) }) }

    private static func noSpaces(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }

    private static func median(_ v: [Double]) -> Double {
        let s = v.sorted()
        let n = s.count
        if n == 0 { return 0 }
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    private static func mode(_ v: [Int]) -> Int {
        var count: [Int: Int] = [:]
        for x in v { count[x, default: 0] += 1 }
        let best = count.values.max()!
        return v.first { count[$0] == best }!
    }

    private static func stable<T>(_ v: [T], _ less: (T, T) -> Bool) -> [T] {
        v.enumerated().sorted { less($0.element, $1.element) || (!less($1.element, $0.element) && $0.offset < $1.offset) }
            .map(\.element)
    }
}
