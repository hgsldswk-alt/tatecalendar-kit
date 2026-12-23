import Foundation
import XCTest
@testable import TateKit

final class TateKitTests: XCTestCase {
    func testWeekdayAndNth() {
        XCTAssertEqual(Day(2026, 12, 23).weekday, 2)
        XCTAssertEqual(Day(2027, 1, 1).weekday, 4)
        XCTAssertEqual(Day.nth(2, weekday: 5, year: 2026, month: 10), Day(2026, 10, 10))
        XCTAssertNil(Day.nth(5, weekday: 0, year: 2026, month: 12))
        XCTAssertEqual(Day(2026, 12, 31).next, Day(2027, 1, 1))
        XCTAssertNil(Day("2026-02-29"))
        XCTAssertEqual(Day("2028-02-29")?.description, "2028-02-29")
    }

    func testAlignment() {
        XCTAssertEqual(Alignment.sameDate.lastYear(of: Day(2026, 10, 10)), Day(2025, 10, 10))
        XCTAssertEqual(Alignment.sameWeekday.lastYear(of: Day(2026, 10, 10)), Day(2025, 10, 11))
        XCTAssertNil(Alignment.sameDate.lastYear(of: Day(2028, 2, 29)))
    }

    func testHolidays2026() {
        let h = Holidays.japan(year: 2026)
        XCTAssertEqual(h[Day(2026, 1, 12)], "成人の日")
        XCTAssertEqual(h[Day(2026, 3, 20)], "春分の日")
        XCTAssertEqual(h[Day(2026, 5, 6)], "振替休日")
        XCTAssertEqual(h[Day(2026, 9, 21)], "敬老の日")
        XCTAssertEqual(h[Day(2026, 9, 22)], "国民の休日")
        XCTAssertEqual(h[Day(2026, 9, 23)], "秋分の日")
        XCTAssertEqual(h.count, 18)
    }

    func testHolidays2027() {
        let h = Holidays.japan(year: 2027)
        XCTAssertEqual(h[Day(2027, 3, 22)], "振替休日")
        XCTAssertEqual(h[Day(2027, 9, 23)], "秋分の日")
        XCTAssertNil(h[Day(2027, 9, 21)])
    }

    private func tempStore() -> Store {
        Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    func testSaveKeepsSnapshotsAndRestoresDamagedFile() throws {
        var store = tempStore()
        store.keep = 3
        XCTAssertEqual(try store.load().0, Book())
        var book = Book(entries: [Entry(day: Day(2026, 12, 1), text: "遠足")])
        for d in 1...5 { try store.save(book, today: Day(2026, 12, d)) }
        XCTAssertEqual(store.snapshotNames(), ["2026-12-03.json", "2026-12-04.json", "2026-12-05.json"])
        try Data("garbage".utf8).write(to: store.folder.appendingPathComponent("book.json"))
        let (loaded, from) = try store.load()
        XCTAssertEqual(loaded, book)
        XCTAssertEqual(from, "2026-12-05.json")
        XCTAssertNil(try store.load().restoredFrom)
        book.entries = []
        try store.save(book, today: Day(2026, 12, 6))
        XCTAssertEqual(try store.restore("2026-12-04.json", today: Day(2026, 12, 6)).entries.count, 1)
    }

    func testRestoreKeepsWhatWasThere() throws {
        let store = tempStore()
        let old = Book(entries: [Entry(day: Day(2026, 12, 1), text: "遠足")])
        try store.save(old, today: Day(2026, 12, 1))
        var new = old
        new.entries.append(Entry(day: Day(2026, 12, 2), text: "終業式"))
        try store.save(new, today: Day(2026, 12, 2))
        XCTAssertEqual(try store.restore("2026-12-01.json", today: Day(2026, 12, 2)), old)
        XCTAssertEqual(try store.restore(Store.beforeRestore, today: Day(2026, 12, 2)), new)
    }

    func testUnreadableEverythingIsNotReplacedByEmptyBook() throws {
        let store = tempStore()
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: store.folder.appendingPathComponent("book.json"))
        XCTAssertThrowsError(try store.load()) { XCTAssertEqual($0 as? Store.Problem, .unreadable) }
        try Data(#"{"version":9,"entries":[]}"#.utf8).write(to: store.folder.appendingPathComponent("book.json"))
        XCTAssertThrowsError(try store.load()) { XCTAssertEqual($0 as? Store.Problem, .newer(9)) }
    }

    func testMergeSkipsDuplicates() {
        var book = Book()
        let day = Day(2026, 12, 4)
        XCTAssertEqual(book.merge([Entry(day: day, text: "運動会"), Entry(day: day, text: "運動会"), Entry(day: day, text: "")]), 1)
        XCTAssertEqual(book.merge([Entry(day: day, text: "運動会"), Entry(day: day, text: "給食終了")]), 1)
        XCTAssertEqual(book.entries(on: day).count, 2)
    }

    func testShareCode() {
        let mark = Tag(id: "m1", name: "給食当番", color: "F9D6CD", symbol: "fork.knife")
        let entries = [Entry(day: Day(2026, 12, 24), text: "終業式", tag: "school"),
                       Entry(day: Day(2026, 12, 4), text: "遠足+?/", tag: "m1", note: "弁当・水筒")]
        let code = ShareCode.make(entries, tags: [mark, Tag(id: "unused", name: "x", color: "000000", symbol: "star")])
        XCTAssertFalse(code.contains("+") || code.contains("/") || code.contains("="))
        let read = ShareCode.read("行事を送ります " + code + " よろしく")
        XCTAssertEqual(read?.entries.map(\.text), ["遠足+?/", "終業式"])
        XCTAssertEqual(read?.entries.first?.note, "弁当・水筒")
        XCTAssertNil(read?.entries.last?.note)
        XCTAssertEqual(read?.entries.last?.tag, "school")
        XCTAssertEqual(read?.tags, [mark])
        XCTAssertNil(ShareCode.read("TATE1:!!!"))
        XCTAssertNil(ShareCode.read("hello"))
        let long = String(repeating: "長", count: 300)
        let cut = ShareCode.read(ShareCode.make([Entry(day: Day(2026, 12, 24), text: long, tag: "school", note: long)]))
        XCTAssertEqual(cut?.entries.first?.text.count, 200)
        XCTAssertEqual(cut?.entries.first?.note?.count, 200)
    }

    func testAddingDaysAndWeeklyRepeat() {
        XCTAssertEqual(Day(2026, 3, 1).previous, Day(2026, 2, 28))
        XCTAssertEqual(Day(2027, 1, 1).previous, Day(2026, 12, 31))
        XCTAssertEqual(Day(2026, 12, 29).adding(7), Day(2027, 1, 5))
        XCTAssertEqual(Day(2027, 1, 2).startOfWeek(6), Day(2026, 12, 27))
        XCTAssertEqual(Day(2027, 1, 2).startOfWeek(0), Day(2026, 12, 28))
        XCTAssertEqual(Day(2026, 5, 10).schoolYearEnd, Day(2027, 3, 31))
        XCTAssertEqual(Day(2027, 3, 1).schoolYearEnd, Day(2027, 3, 31))
        XCTAssertEqual(Day(2027, 3, 17).weekly(until: Day(2027, 3, 31)), [Day(2027, 3, 17), Day(2027, 3, 24), Day(2027, 3, 31)])
    }

    func testReadsBookWithoutNewFields() throws {
        let json = #"{"version":1,"entries":[{"id":"00000000-0000-0000-0000-000000000001","day":"2026-04-08","text":"始業式"}]}"#
        let book = try JSONDecoder().decode(Book.self, from: Data(json.utf8))
        XCTAssertEqual(book.entries.first?.text, "始業式")
        XCTAssertNil(book.entries.first?.note)
        XCTAssertNil(book.kits)
    }
}
