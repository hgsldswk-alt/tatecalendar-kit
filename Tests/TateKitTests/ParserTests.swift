import XCTest
@testable import TateKit

final class ParserTests: XCTestCase {
    private struct Named: Decodable {
        let name: String
        let w: Double
        let h: Double
        let obs: [ScanText]
        let col: [ScanText]
    }

    private struct Expected: Decodable {
        let month: Int?
        let year: Int?
        let rows: [String: String]
    }

    private func load<T: Decodable>(_ name: String) throws -> T {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    func testMatchesPrototype() throws {
        let pages: [Named] = try load("pages")
        let expected: [String: Expected] = try load("expected")
        XCTAssertGreaterThan(pages.count, 30)
        var checked = 0, different = 0
        for p in pages {
            let want = try XCTUnwrap(expected[p.name])
            let got = ScheduleParser.parse(ScanPage(w: p.w, h: p.h, obs: p.obs, col: p.col), defaultYear: 2026)
            if want.rows.isEmpty {
                XCTAssertNil(got, p.name)
                continue
            }
            let result = try XCTUnwrap(got, p.name)
            XCTAssertEqual(result.month, want.month, p.name)
            XCTAssertEqual(result.year, want.year, p.name)
            XCTAssertEqual(result.rows.count, want.rows.count, p.name)
            for row in result.rows {
                checked += 1
                if row.text != want.rows[String(row.day)] {
                    different += 1
                    if different <= 15 { print(p.name, row.day, "swift=", row.text, "python=", want.rows[String(row.day)] ?? "-") }
                }
            }
        }
        print("rows checked", checked, "different", different)
        XCTAssertEqual(different, 0)
    }

    func testEmptyAndBrokenInput() {
        XCTAssertNil(ScheduleParser.parse(ScanPage(w: 100, h: 100, obs: []), defaultYear: 2026))
        XCTAssertNil(ScheduleParser.parse(ScanPage(w: 100, h: 100, obs: [ScanText(t: "1", q: [0, 0])]), defaultYear: 2026))
    }
}
