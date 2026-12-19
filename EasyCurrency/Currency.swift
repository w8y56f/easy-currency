import SwiftUI
import AppKit

struct Quote: Codable {
    let base: String
    let quote: String
    let date: String
    let rate: Decimal
}

struct Snapshot: Codable {
    let synced: Date
    let quotes: [String: Quote]

    init(rows: [Quote], now: Date = .now) throws {
        var valid = [String: Quote]()
        for row in rows where row.base == "USD" && row.rate > 0 && row.quote.count == 3 {
            valid[row.quote] = row
        }
        guard !valid.isEmpty else { throw URLError(.cannotParseResponse) }
        synced = now
        quotes = valid
    }

    func rate(_ code: String) -> Decimal? {
        code == "USD" ? 1 : quotes[code]?.rate
    }

    func convert(_ amount: Decimal, from: String, to: String) -> Decimal? {
        if from == to { return amount }
        guard let source = rate(from), let target = rate(to) else { return nil }
        let result = amount * target / source
        return result.isNaN ? nil : result
    }

    var hasFutureDate: Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: .now)
        return quotes.values.contains { $0.date > today }
    }

    var dates: String {
        let days = quotes.values.map(\.date)
        return Array(Set([days.min(), days.max()].compactMap { $0 })).sorted().joined(separator: " – ")
    }
}

struct Selection: Codable {
    var codes = ["USD","EUR","CNY","JPY","HKD","TWD","AUD","SGD","GBP"]
    var source = "USD"
    var amount: Decimal? = 1
}

@MainActor
final class CurrencyModel: ObservableObject {
    @Published var selection: Selection {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(selection), forKey: "selection") }
    }
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private var retryAfter = Date.distantPast
    private let cache = URL.applicationSupportDirectory
        .appending(path: "com.stone.easycurrency/rates.json")

    init() {
        let data = UserDefaults.standard.data(forKey: "selection") ?? Data()
        selection = (try? JSONDecoder().decode(Selection.self, from: data)) ?? Selection()
        if let data = try? Data(contentsOf: cache) {
            snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        }
    }

    func value(_ code: String) -> Decimal? {
        guard let amount = selection.amount else { return nil }
        if selection.source == code { return amount }
        return snapshot?.convert(amount, from: selection.source, to: code)
    }

    func remove(_ code: String) {
        guard selection.codes.count > 2 else { return }
        var next = selection
        next.codes.removeAll { $0 == code }
        if next.source == code {
            next.source = next.codes.first(where: { value($0) != nil }) ?? next.codes[0]
            next.amount = value(next.source)
        }
        selection = next
    }

    func refresh(force: Bool = false) async {
        guard !loading else { return }
        if !force {
            guard Date.now >= retryAfter else { return }
            if let snapshot, Date.now.timeIntervalSince(snapshot.synced) < 21600 { return }
        }
        loading = true
        defer { loading = false }
        do {
            let url = URL(string: "https://api.frankfurter.dev/v2/rates?base=USD")!
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let rows = try JSONDecoder().decode([Quote].self, from: data)
            let latest = try Snapshot(rows: rows)
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(latest).write(to: cache, options: .atomic)
            snapshot = latest
            retryAfter = .distantPast
            failed = false
        } catch {
            failed = true
            retryAfter = .now.addingTimeInterval(900)
        }
    }
}

enum Money {
    static func parse(_ text: String, locale: Locale = .current) -> Decimal? {
        let decimal = locale.decimalSeparator ?? "."
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: locale.groupingSeparator ?? ",", with: "")
            .replacingOccurrences(of: decimal, with: ".")
        guard clean.range(of: #"^-?(?:[0-9]+\.?[0-9]*|\.[0-9]+)$"#, options: .regularExpression) != nil,
              clean.filter(\.isNumber).count <= 30 else { return nil }
        return Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func display(_ value: Decimal, digits: Int, grouping: Bool) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = digits
        formatter.usesGroupingSeparator = grouping
        formatter.roundingMode = .halfUp
        return formatter.string(from: value as NSDecimalNumber) ?? "—"
    }
}

enum CurrencyInfo {
    static let regions: [String: String] = {
        var map = [String:String]()
        for region in Locale.Region.isoRegions where region.identifier.count == 2 {
            if let code = Locale(identifier: "en_\(region.identifier)").currency?.identifier {
                map[code] = region.identifier
            }
        }
        for pair in ["USD":"US","EUR":"EU","GBP":"GB","AUD":"AU","NZD":"NZ","CHF":"CH","CNY":"CN"] {
            map[pair.key] = pair.value
        }
        return map
    }()

    static func flag(_ code: String) -> String {
        guard let region = regions[code] else { return "🌐" }
        return String(String.UnicodeScalarView(region.unicodeScalars.compactMap { UnicodeScalar($0.value + 127397) }))
    }

    static func name(_ code: String, _ locale: Locale) -> String {
        locale.localizedString(forCurrencyCode: code) ?? code
    }
}
