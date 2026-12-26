import XCTest
@testable import EasyCurrency

final class CurrencyTests: XCTestCase {
    func testWidgetRateAge() throws {
        let synced = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let en = RateAgeFormat(synced: synced, chinese: false)
        let zh = RateAgeFormat(synced: synced, chinese: true)
        for (minutes, english, chinese) in [
            (-1, "0min", "0分钟"), (0, "0min", "0分钟"), (59, "59min", "59分钟"),
            (60, "1h", "1小时"), (219, "3h 39min", "3小时39分钟"),
            (1439, "23h 59min", "23小时59分钟"), (1440, "1d", "1天"),
            (1659, "1d 3h", "1天3小时")
        ] {
            let date = synced.addingTimeInterval(Double(minutes * 60))
            XCTAssertEqual(en.format(date), english)
            XCTAssertEqual(zh.format(date), chinese)
            let next = en.nextChange(after: date)
            XCTAssertGreaterThan(next, date)
            XCTAssertNotEqual(en.format(next), english)
            XCTAssertEqual(en.format(next.addingTimeInterval(-0.01)), english)
        }
    }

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

    func testCountrySearch() {
        let codes: Set<String> = ["USD", "EUR", "CNY", "SGD", "GBP"]
        for query in ["美国", "America", "ited Sta", "U.S.A.", "sd", "美元"] {
            XCTAssertTrue(CurrencyInfo.search(codes, for: query).contains("USD"), query)
        }
        for query in ["Germany", "法国", "德国", "rance"] {
            XCTAssertTrue(CurrencyInfo.search(codes, for: query).contains("EUR"), query)
        }
        XCTAssertEqual(CurrencyInfo.search(codes, for: "rmb"), ["CNY"])
        XCTAssertEqual(CurrencyInfo.search(codes, for: "加坡"), ["SGD"])
    }

    func testRelativeTime() {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date()).addingTimeInterval(36000)
        let locale = Locale(identifier: "zh-Hans")
        func relative(_ minutes: Int) -> String {
            SyncTime.relative(start, now: start.addingTimeInterval(Double(minutes * 60)), locale: locale)
        }
        XCTAssertEqual(relative(0), "今天,刚刚")
        XCTAssertEqual(relative(15), "今天,15分钟以前")
        XCTAssertEqual(relative(63), "今天,1小时3分钟以前")
        XCTAssertTrue(relative(1440).hasPrefix("昨天"))
    }

    @MainActor
    func testRestoreCurrencies() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let expected = ["USD", "CNY", "EUR", "JPY", "KRW", "TWD", "SGD", "HKD", "AUD", "GBP"]
        let fresh = CurrencyModel(defaults: defaults)
        XCTAssertEqual(fresh.selection.codes, expected)
        XCTAssertTrue(fresh.needsDefaultFocus)
        for limit in [5, 10, 15] {
            defaults.set(limit, forKey: "limit")
            fresh.selection = Selection(codes: ["JPY", "EUR"], source: "EUR", amount: 42)
            let model = CurrencyModel(defaults: defaults)
            XCTAssertEqual(model.selection.codes, ["JPY", "EUR"])
            XCTAssertFalse(model.needsDefaultFocus)
            model.restoreDefaultCurrencies()
            XCTAssertTrue(model.needsDefaultFocus)
            XCTAssertEqual(defaults.integer(forKey: "limit"), max(10, limit))
            let saved = CurrencyModel(defaults: defaults).selection
            XCTAssertEqual(saved.codes, expected)
            XCTAssertEqual(saved.source, "USD")
            XCTAssertEqual(saved.amount, 1)
        }
    }

    @MainActor
    func testRepeatedRestoreIgnoresLateEmptyEdits() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = CurrencyModel(defaults: defaults)
        for code in ["CNY", "USD", "USD"] {
            model.activate(code)
            let old = model.editorRevision
            model.applyAmount(nil, from: code, revision: old)
            XCTAssertNil(model.value("USD"))
            model.restoreDefaultCurrencies()
            model.applyAmount(nil, from: code, revision: old)
            XCTAssertEqual(model.selection.codes.first, "USD")
            XCTAssertEqual(model.selection.source, "USD")
            XCTAssertEqual(model.value("USD"), 1)
            XCTAssertEqual(CurrencyModel(defaults: defaults).value("USD"), 1)
        }
    }

    @MainActor
    func testSwitchingActiveCurrencyResetsOnlyOnChange() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = CurrencyModel(defaults: defaults)
        model.applyAmount(5, from: "USD", revision: model.editorRevision)
        model.activate("CNY")
        XCTAssertEqual(model.selection.source, "CNY")
        XCTAssertEqual(model.value("CNY"), 1)
        model.applyAmount(nil, from: "USD", revision: model.editorRevision)
        XCTAssertEqual(model.value("CNY"), 1)
        model.applyAmount(25, from: "CNY", revision: model.editorRevision)
        model.activate("CNY")
        XCTAssertEqual(model.value("CNY"), 25)
        model.activate("JPY")
        XCTAssertEqual(model.value("JPY"), 1)
        model.activate("USD")
        XCTAssertEqual(model.value("USD"), 1)
        model.remove("USD")
        XCTAssertEqual(model.value(model.selection.source), 1)
    }

    @MainActor
    func testWidgetSyncAndMigration() throws {
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        let folder = FileManager.default.temporaryDirectory.appending(path: id)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: folder)
        }
        let store = WidgetStore(root: folder)
        let old = Selection(codes: ["USD", "EUR", "JPY", "CNY", "SGD"], source: "SGD", amount: 25)
        defaults.set(try JSONEncoder().encode(old), forKey: "selection")
        let app = CurrencyModel(defaults: defaults, sharedStore: store)
        let state = try XCTUnwrap(store.read())
        XCTAssertEqual(state.selection.amount, 25)
        XCTAssertEqual(state.visibleCodes(source: "SGD", capacity: 4), ["USD","EUR","JPY","SGD"])
        try store.update { $0.activate("CNY", profile: "1-USD") }
        app.receiveSharedChanges()
        XCTAssertEqual(app.selection.amount, 25)
        XCTAssertEqual(store.read()?.source(profile: "1-USD", initial: "USD"), "CNY")
        XCTAssertEqual(store.read()?.source(profile: "2-USD", initial: "USD"), "USD")
        try store.update { $0.activate("JPY", profile: "") }
        app.receiveSharedChanges()
        XCTAssertEqual(app.selection.source, "JPY")
        XCTAssertEqual(app.selection.amount, 1)
        app.activate("EUR")
        XCTAssertEqual(store.read()?.selection.source, "EUR")
        app.remove("CNY")
        XCTAssertEqual(store.read()?.source(profile: "1-USD", initial: "USD"), "USD")
        try store.update { $0.activate("SGD", profile: "") }
        let restarted = CurrencyModel(defaults: defaults, sharedStore: store)
        XCTAssertEqual(restarted.selection.source, "SGD")
        XCTAssertEqual(restarted.selection.amount, 1)
    }
}
