import Foundation
import WidgetKit

struct RateAgeFormat {
    let synced: Date
    let chinese: Bool

    private func minutes(at date: Date) -> Int {
        Int(max(0, date.timeIntervalSince(synced)) / 60)
    }

    func format(_ value: Date) -> String {
        let minutes = minutes(at: value)
        let hours = minutes / 60
        if hours == 0 { return "\(minutes)" + (chinese ? "分钟" : "min") }

        let days = hours / 24
        let first = days > 0 ? days : hours
        let second = days > 0 ? hours % 24 : minutes % 60
        let units = chinese ? ["分钟", "小时", "天"] : ["min", "h", "d"]
        let index = days > 0 ? 2 : 1
        let leading = "\(first)" + units[index]
        guard second > 0 else { return leading }
        return leading + (chinese ? "" : " ") + "\(second)" + units[index - 1]
    }

    func nextChange(after input: Date) -> Date {
        let minutes = minutes(at: input)
        let step = minutes >= 1440 ? 60 : 1
        return synced.addingTimeInterval(TimeInterval((minutes / step + 1) * step * 60))
    }

}

struct WidgetPreferences: Codable, Equatable {
    var digits = 3
    var grouping = true
    var language = "system"

    var locale: Locale {
        let chinese = language == "zh-Hans" || (language == "system" &&
            Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true)
        return Locale(identifier: chinese ? "zh-Hans" : "en")
    }
}

struct WidgetState: Codable {
    var selection = Selection()
    var preferences = WidgetPreferences()
    var independent: [String: String] = [:]
    var activation = UUID()

    mutating func activate(_ code: String, profile: String) {
        guard selection.codes.contains(code) else { return }
        if profile.isEmpty {
            selection.source = code
            selection.amount = 1
            activation = UUID()
        } else {
            independent[profile] = code
        }
    }

    func source(profile: String, initial: String) -> String {
        let code = profile.isEmpty ? selection.source : independent[profile] ?? initial
        return selection.codes.contains(code) ? code : selection.codes.first ?? "USD"
    }

    func visibleCodes(source: String, capacity: Int) -> [String] {
        var result = Array(selection.codes.prefix(capacity))
        if !result.isEmpty && !result.contains(source) { result[result.count - 1] = source }
        return result
    }
}

struct WidgetStore {
    static let scheme = Bundle.main.object(forInfoDictionaryKey: "CurrencyScheme") as! String
    static let panelURL = URL(string: "\(scheme)://panel")!
    #if DEBUG
    static let kind = "EasyCurrencyDevWidget"
    static let notification = "com.stone.easycurrency.dev.widgetChanged"
    #else
    static let kind = "EasyCurrencyWidget"
    static let notification = "com.stone.easycurrency.widgetChanged"
    #endif
    static let shared: WidgetStore? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "CurrencyGroup") as? String,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return WidgetStore(root: root)
    }()

    let root: URL
    private var stateURL: URL { root.appending(path: "currency-state.json") }
    var ratesURL: URL { root.appending(path: "rates.json") }

    // Both processes replace whole files atomically. Serialize read-modify-write operations.
    private func locked<T>(_ action: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let descriptor = open(root.appending(path: "currency.lock").path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return try action()
    }

    func read() -> WidgetState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(WidgetState.self, from: data)
    }

    @discardableResult
    func update(initial: WidgetState = WidgetState(), _ change: (inout WidgetState) -> Void) throws -> WidgetState {
        try locked {
            var state = read() ?? initial
            change(&state)
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
            return state
        }
    }

    func rates() -> Snapshot? {
        guard let data = try? Data(contentsOf: ratesURL) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func save(_ latest: Snapshot) throws -> Snapshot {
        try locked {
            if let cached = rates(), cached.synced >= latest.synced { return cached }
            try JSONEncoder().encode(latest).write(to: ratesURL, options: .atomic)
            return latest
        }
    }

    static func fetch() async throws -> Snapshot {
        let url = URL(string: "https://api.frankfurter.dev/v2/rates?base=USD")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Snapshot(rows: JSONDecoder().decode([Quote].self, from: data))
    }

    static func signalChange() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(notification), object: nil, userInfo: nil, deliverImmediately: true)
    }

    static func notifyApp() {
        signalChange()
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}
