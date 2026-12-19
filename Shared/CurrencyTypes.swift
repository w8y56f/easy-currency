import Foundation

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
    static let defaultCodes = ["USD", "CNY", "EUR", "JPY", "KRW", "TWD", "SGD", "HKD", "AUD", "GBP"]
    var codes = Selection.defaultCodes
    var source = "USD"
    var amount: Decimal? = 1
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
        for pair in ["USD":"US","EUR":"EU","GBP":"GB","AUD":"AU","NZD":"NZ","CHF":"CH","CNY":"CN","TWD":"TW","HKD":"HK","SGD":"SG","JPY":"JP"] {
            map[pair.key] = pair.value
        }
        return map
    }()

    private static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
        return folded.filter { $0.isLetter || $0.isNumber }
    }

    private static let searchIndex: [String: Set<String>] = {
        let languages = [Locale(identifier: "en"), Locale(identifier: "zh-Hans")]
        var terms: [String: Set<String>] = [
            "USD": ["America", "United States", "United States of America", "USA", "美国", "美利坚合众国"],
            "GBP": ["UK", "Britain", "Great Britain", "England", "英国", "英格兰"],
            "CNY": ["China", "中国", "中华人民共和国", "RMB", "人民币"],
            "EUR": ["European Union", "欧盟", "欧元区"],
            "AUD": ["澳洲"], "NZD": ["纽西兰"], "KRW": ["South Korea", "韩国"]
        ]
        for code in Locale.commonISOCurrencyCodes {
            terms[code, default: []].insert(code)
            for language in languages {
                terms[code, default: []].insert(name(code, language))
            }
        }
        // Shared currencies must match every country that uses them.
        for region in Locale.Region.isoRegions where region.identifier.count == 2 {
            let id = region.identifier
            guard let code = Locale(identifier: "en_\(id)").currency?.identifier else { continue }
            terms[code, default: []].insert(id)
            for language in languages {
                if let country = language.localizedString(forRegionCode: id) {
                    terms[code, default: []].insert(country)
                }
            }
        }
        return terms.mapValues { Set($0.map(normalized)) }
    }()

    static func search(_ codes: Set<String>, for query: String) -> [String] {
        let needle = normalized(query)
        let available = codes.intersection(Locale.commonISOCurrencyCodes).sorted()
        guard !needle.isEmpty else { return available }
        var exact = [String]()
        var partial = [String]()
        for code in available {
            guard let terms = searchIndex[code] else { continue }
            if terms.contains(needle) { exact.append(code) }
            else if terms.contains(where: { $0.contains(needle) }) { partial.append(code) }
        }
        return exact + partial
    }

    static func name(_ code: String, _ locale: Locale) -> String {
        locale.localizedString(forCurrencyCode: code) ?? code
    }
}

enum SyncTime {
    static func relative(_ date: Date, now: Date, locale: Locale, calendar: Calendar = .current) -> String {
        let chinese = locale.language.languageCode?.identifier == "zh"
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        let days = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                                  to: calendar.startOfDay(for: now)).day ?? 0)
        if days > 1 { return chinese ? "\(days)天以前" : "\(days) days ago" }
        let day = chinese ? (days == 0 ? "今天" : "昨天") : (days == 0 ? "Today" : "Yesterday")
        if minutes == 0 { return day + (chinese ? ",刚刚" : ", just now") }
        let hours = minutes / 60
        let remainder = minutes % 60
        var parts = [String]()
        if hours > 0 { parts.append(chinese ? "\(hours)小时" : "\(hours)h") }
        if remainder > 0 { parts.append(chinese ? "\(remainder)分钟" : "\(remainder)m") }
        return chinese ? day + "," + parts.joined() + "以前" : day + ", " + parts.joined(separator: " ") + " ago"
    }
}
