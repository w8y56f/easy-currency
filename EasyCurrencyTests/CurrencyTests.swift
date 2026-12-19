import XCTest
@testable import EasyCurrency

final class CurrencyTests: XCTestCase {
    func testConversionAndCache() throws {
        let rows = [Quote(base: "USD", quote: "CNY", date: "2026-12-18", rate: 7),
                    Quote(base: "USD", quote: "SGD", date: "2026-12-17", rate: 1.25)]
        let data = try JSONEncoder().encode(Snapshot(rows: rows))
        let table = try JSONDecoder().decode(Snapshot.self, from: data)
        XCTAssertEqual(table.convert(100, from: "SGD", to: "CNY"), 560)
        XCTAssertEqual(table.convert(7, from: "CNY", to: "USD"), 1)
        XCTAssertNil(table.convert(1, from: "USD", to: "TWD"))
        XCTAssertThrowsError(try Snapshot(rows: []))
        XCTAssertEqual(table.dates, "2026-12-17 – 2026-12-18")
    }

    func testInput() {
        let en = Locale(identifier: "en_US")
        XCTAssertEqual(Money.parse("5.", locale: en), 5)
        XCTAssertEqual(Money.parse("1,235.25", locale: en), 1235.25)
        XCTAssertEqual(Money.parse("1.235,25", locale: Locale(identifier: "de_DE")), 1235.25)
        XCTAssertNil(Money.parse("1.2.3", locale: en))
        XCTAssertEqual(Money.display(5, digits: 3, grouping: true), "5")
    }
}
