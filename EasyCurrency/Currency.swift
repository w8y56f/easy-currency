import SwiftUI
import WidgetKit

@MainActor
final class CurrencyModel: ObservableObject {
    private let defaults: UserDefaults
    private let store: WidgetStore?
    private var lastActivation: UUID?
    private var receiving = false
    private var pendingReload: Task<Void, Never>?
    @Published var needsDefaultFocus: Bool
    @Published private(set) var editorRevision = 0
    @Published var selection: Selection {
        didSet {
            defaults.set(try? JSONEncoder().encode(selection), forKey: "selection")
            guard !receiving, let store else { return }
            let changedList = selection.codes != oldValue.codes
            let state = try? store.update { state in
                if changedList {
                    state.independent = state.independent.filter { selection.codes.contains($0.value) }
                }
                // A reorder must not undo a simultaneous widget selection.
                if changedList && selection.source == oldValue.source && selection.amount == oldValue.amount
                    && selection.codes.contains(state.selection.source) && !restoring {
                    state.selection.codes = selection.codes
                } else {
                    state.selection = selection
                }
            }
            if let state, state.selection.source != selection.source { receiveSharedChanges() }
            reloadWidgets(immediate: changedList || selection.source != oldValue.source)
        }
    }
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private var restoring = false
    private var retryAfter = Date.distantPast
    private let cache = URL.applicationSupportDirectory
        .appending(path: Bundle.main.bundleIdentifier!)
        .appending(path: "rates.json")

    init(defaults: UserDefaults = .standard, sharedStore: WidgetStore? = nil) {
        store = sharedStore
        self.defaults = defaults
        let data = defaults.data(forKey: "selection") ?? Data()
        let saved = try? JSONDecoder().decode(Selection.self, from: data)
        let initial = WidgetState(selection: saved ?? Selection(), preferences: Self.preferences(defaults))
        let shared = try? sharedStore?.update(initial: initial) { $0.preferences = initial.preferences }
        selection = shared?.selection ?? initial.selection
        lastActivation = shared?.activation
        needsDefaultFocus = saved == nil && (shared?.selection.source ?? "USD") == "USD"
        if let data = try? Data(contentsOf: cache) {
            snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        }
        if let store {
            if let snapshot { _ = try? store.save(snapshot) }
            snapshot = store.rates() ?? snapshot
            defaults.set(try? JSONEncoder().encode(selection), forKey: "selection")
            reloadWidgets(immediate: true)
        }
    }

    private static func preferences(_ defaults: UserDefaults) -> WidgetPreferences {
        WidgetPreferences(digits: defaults.object(forKey: "digits") as? Int ?? 3,
                          grouping: defaults.object(forKey: "grouping") as? Bool ?? true,
                          language: defaults.string(forKey: "language") ?? "system")
    }

    func syncPreferences() {
        guard let store else { return }
        let preferences = Self.preferences(defaults)
        guard store.read()?.preferences != preferences else { return }
        _ = try? store.update { $0.preferences = preferences }
        reloadWidgets(immediate: true)
    }

    func receiveSharedChanges() {
        guard let store else { return }
        if let rates = store.rates(), rates.synced > (snapshot?.synced ?? .distantPast) {
            snapshot = rates
            failed = false
        }
        guard let state = store.read(), lastActivation != state.activation else { return }
        lastActivation = state.activation
        editorRevision += 1
        receiving = true
        selection = state.selection
        receiving = false
        needsDefaultFocus = true
    }

    private func reloadWidgets(immediate: Bool) {
        guard store != nil else { return }
        pendingReload?.cancel()
        pendingReload = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetStore.kind)
        }
    }

    func restoreDefaultCurrencies() {
        if let limit = defaults.object(forKey: "limit") as? Int, limit < Selection.defaultCodes.count {
            defaults.set(Selection.defaultCodes.count, forKey: "limit")
        }
        // Invalidate pending field-editor callbacks before replacing the selection.
        editorRevision += 1
        restoring = true
        selection = Selection()
        restoring = false
        needsDefaultFocus = true
    }

    func activate(_ code: String) {
        guard code != selection.source, selection.codes.contains(code) else { return }
        selection = Selection(codes: selection.codes, source: code, amount: 1)
    }

    func applyAmount(_ amount: Decimal?, from code: String, revision: Int) {
        guard revision == editorRevision, selection.codes.contains(code) else { return }
        guard code == selection.source else { return }
        var next = selection
        next.amount = amount
        selection = next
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
            next.amount = 1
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
            let fetched = try await WidgetStore.fetch()
            let latest = try store?.save(fetched) ?? fetched
            snapshot = latest
            reloadWidgets(immediate: true)
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(latest).write(to: cache, options: .atomic)
            retryAfter = .distantPast
            failed = false
        } catch {
            failed = true
            retryAfter = .now.addingTimeInterval(900)
        }
    }
}
