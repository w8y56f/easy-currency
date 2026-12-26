import SwiftUI
import WidgetKit

struct RateEntry: TimelineEntry {
    var date = Date()
    let state: WidgetState
    let rates: Snapshot?
    let config: CurrencyConfiguration
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RateEntry {
        let rows = zip(Selection.defaultCodes, [1.0,6.7,0.93,161,1450,33,1.3,7.8,1.55,0.78])
            .map { Quote(base: "USD", quote: $0, date: "", rate: Decimal($1)) }
        return RateEntry(state: WidgetState(), rates: try? Snapshot(rows: rows), config: CurrencyConfiguration())
    }

    func snapshot(for configuration: CurrencyConfiguration, in context: Context) async -> RateEntry {
        let store = WidgetStore.shared
        return RateEntry(state: store?.read() ?? WidgetState(),
                         rates: store?.rates() ?? (context.isPreview ? placeholder(in: context).rates : nil),
                         config: configuration)
    }

    func timeline(for configuration: CurrencyConfiguration, in context: Context) async -> Timeline<RateEntry> {
        let store = WidgetStore.shared
        var rates = store?.rates()
        if let store, Date.now.timeIntervalSince(rates?.synced ?? .distantPast) >= 21600,
           let latest = try? await WidgetStore.fetch(), let saved = try? store.save(latest) {
            rates = saved
            WidgetStore.signalChange()
        }
        let entry = RateEntry(state: store?.read() ?? WidgetState(), rates: rates, config: configuration)
        let next = max(Date.now.addingTimeInterval(900), rates?.synced.addingTimeInterval(21600) ?? .distantPast)
        guard configuration.showTime, let synced = rates?.synced else {
            return Timeline(entries: [entry], policy: .after(next))
        }
        // Widget hosts cannot decode app-defined format styles. Archive plain text
        // and schedule changes in bounded batches, independent of network fetches.
        let age = RateAgeFormat(synced: synced, chinese: false)
        var entries = [entry]
        var change = age.nextChange(after: entry.date)
        while change < next && entries.count < 60 {
            var updated = entry
            updated.date = change
            entries.append(updated)
            change = age.nextChange(after: change)
        }
        return Timeline(entries: entries, policy: .after(min(next, change)))
    }
}

struct RateView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetContentMargins) private var margins
    let entry: RateEntry
    private var small: Bool { family == .systemSmall }
    private var large: Bool { family == .systemLarge }
    private var config: CurrencyConfiguration { entry.config }
    private var source: String { entry.state.source(profile: config.profile, initial: config.initial ?? "USD") }
    private var preferences: WidgetPreferences { entry.state.preferences }
    private let accent = Color(red: 0.04, green: 0.55, blue: 0.50)

    private func amount(_ code: String) -> String {
        let input = config.useAmount ? entry.state.selection.amount ?? 1 : 1
        let value = code == source ? input : entry.rates?.convert(input, from: source, to: code)
        guard let value else { return "—" }
        return Money.display(value, digits: config.decimals.digits ?? preferences.digits, grouping: preferences.grouping)
    }

    private func row(_ code: String) -> some View {
        let active = code == source
        let value = amount(code)
        return rowContent(code, value: value, active: active)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay {
                Button(intent: SelectCurrency(code: code, profile: config.profile)) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.01))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(code) \(CurrencyInfo.name(code, preferences.locale))"))
                .accessibilityValue(Text(verbatim: value))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
    }

    private func rowContent(_ code: String, value: String, active: Bool) -> some View {
        HStack(spacing: large ? 7 : 4) {
            if let region = CurrencyInfo.regions[code], let flag = NSImage(named: "flag-" + region.lowercased()) {
                Image(nsImage: flag).resizable().frame(width: large ? 21 : 16, height: large ? 15 : 12)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            } else {
                Image(systemName: "globe")
            }
            Text(code).bold().fixedSize().widgetAccentable()
            if large {
                Text(CurrencyInfo.name(code, preferences.locale)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 1)
            Text(value).monospacedDigit().bold().layoutPriority(1)
        }
        .font(.system(size: large ? 14 : 12))
        .foregroundStyle(active ? accent : Color.primary)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 5)
                .fill(active ? accent.opacity(0.15) : Color(nsColor: .windowBackgroundColor))
        }
        .padding(.vertical, 0.5)
    }

    private func column(_ codes: ArraySlice<String>, count: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(codes, id: \.self) { row($0) }
            ForEach(0..<(count - codes.count), id: \.self) { _ in Color.clear }
        }
    }

    var body: some View {
        ZStack {
            // Catch clicks in the margins and gaps before WidgetKit launches the app.
            Button(intent: NoOpIntent()) {
                Rectangle()
                    .fill(Color.primary.opacity(0.01))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            content.padding(margins)
        }
        .environment(\.locale, preferences.locale)
        .containerBackground(.background, for: .widget)
    }

    private var content: some View {
        let codes = entry.state.visibleCodes(source: source, capacity: small ? 4 : 10)
        return VStack(spacing: 3) {
            if family == .systemMedium {
                let split = min(5, codes.count)
                HStack(spacing: 12) {
                    column(codes.prefix(split), count: 5)
                    column(codes.dropFirst(split), count: 5)
                }
            } else {
                column(codes[...], count: large ? 10 : 4)
            }
            if small, config.showTime, let date = entry.rates?.synced {
                refreshTime(date).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: small ? 3 : 4) {
                Button(intent: RefreshCurrency()) {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(.blue)
                        .frame(width: small ? 16 : 22, height: 18)
                }.buttonStyle(.plain).accessibilityLabel("Refresh rates")
                if !small, config.showTime, let date = entry.rates?.synced {
                    refreshTime(date)
                }
                Spacer(minLength: 0)
                Text("Total: \(entry.state.selection.codes.count)")
                    .monospacedDigit().fixedSize(horizontal: small, vertical: false).layoutPriority(1)
                if small { Spacer(minLength: 0) }
                Link(destination: WidgetStore.panelURL) {
                    Image(systemName: "arrow.up.right")
                        .foregroundStyle(.blue)
                        .frame(width: small ? 16 : 20, height: 18)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Easy Currency")
            }.font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
    }

    private func refreshTime(_ date: Date) -> Text {
        let time = date.formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .current))
        let chinese = preferences.locale.language.languageCode?.identifier == "zh"
        let age = RateAgeFormat(synced: date, chinese: chinese).format(entry.date)
        if chinese {
            return Text("\(time) · \(age)前刷新汇率")
        }
        return Text("\(time) · Rates updated \(age) ago")
    }
}

@main
struct EasyCurrencyWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetStore.kind, intent: CurrencyConfiguration.self, provider: Provider()) {
            RateView(entry: $0)
        }
        #if DEBUG
        .configurationDisplayName("Easy Currency Dev")
        #else
        .configurationDisplayName("Easy Currency")
        #endif
        .description("Tap a currency to convert one unit.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
