import AppIntents
import WidgetKit

struct CurrencyOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        WidgetStore.shared?.read()?.selection.codes ?? Selection.defaultCodes
    }
}

struct CurrencyConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Easy Currency"

    @Parameter(title: "Follow app currency", default: true)
    var follow: Bool

    @Parameter(title: "Starting currency", optionsProvider: CurrencyOptions())
    var initial: String?

    @Parameter(title: "Independent profile", default: 1, inclusiveRange: (1, 99))
    var slot: Int

    @Parameter(title: "Use amount from app", default: false)
    var useAmount: Bool

    @Parameter(title: "Decimal places", default: .app)
    var decimals: Precision

    @Parameter(title: "Show update time", default: true)
    var showTime: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$follow, .equalTo, true) {
            Summary {
                \.$follow
                \.$useAmount
                \.$decimals
                \.$showTime
            }
        } otherwise: {
            Summary {
                \.$follow
                \.$initial
                \.$slot
                \.$useAmount
                \.$decimals
                \.$showTime
            }
        }
    }

    var profile: String { follow ? "" : "\(slot)-\(initial ?? "USD")" }
}

enum Precision: String, AppEnum {
    case app, zero, one, two, three, four, five, six, seven, eight
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Decimal places"
    static let caseDisplayRepresentations: [Precision: DisplayRepresentation] = [
        .app: "Follow app", .zero: "0", .one: "1", .two: "2", .three: "3",
        .four: "4", .five: "5", .six: "6", .seven: "7", .eight: "8"
    ]

    var digits: Int? {
        guard self != .app, let index = Self.allCases.firstIndex(of: self) else { return nil }
        return index - 1
    }
}

struct SelectCurrency: AppIntent {
    static let title: LocalizedStringResource = "Select currency"
    @Parameter(title: "Currency") var code: String
    @Parameter(title: "Profile") var profile: String

    init() {}
    init(code: String, profile: String) {
        self.code = code
        self.profile = profile
    }

    func perform() async throws -> some IntentResult {
        guard let store = WidgetStore.shared else { throw CocoaError(.fileWriteNoPermission) }
        try store.update { $0.activate(code, profile: profile) }
        WidgetStore.notifyApp()
        return .result()
    }
}

struct NoOpIntent: AppIntent {
    static let title: LocalizedStringResource = "Easy Currency"
    static var isDiscoverable: Bool { false }
    static var openAppWhenRun: Bool { false }

    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct RefreshCurrency: AppIntent {
    static let title: LocalizedStringResource = "Refresh rates"
    func perform() async throws -> some IntentResult {
        guard let store = WidgetStore.shared else { throw CocoaError(.fileWriteNoPermission) }
        let latest = try await WidgetStore.fetch()
        _ = try store.save(latest)
        WidgetStore.notifyApp()
        return .result()
    }
}
