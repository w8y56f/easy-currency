import SwiftUI
import ServiceManagement

@main
struct EasyCurrencyApp: App {
    @StateObject private var model = CurrencyModel()
    @AppStorage("language") private var language = "system"
    @AppStorage("theme") private var theme = "system"

    var locale: Locale {
        let chinese = language == "zh-Hans" || (language == "system" &&
            Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true)
        return Locale(identifier: chinese ? "zh-Hans" : "en")
    }

    var appearance: ColorScheme? {
        switch theme {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel()
                .environmentObject(model)
                .environment(\.locale, locale)
                .preferredColorScheme(appearance)
        } label: {
            Image(systemName: "dollarsign.arrow.trianglehead.counterclockwise.rotate.90")
                .accessibilityLabel("Easy Currency")
                .task {
                    guard NSClassFromString("XCTestCase") == nil else { return }
                    while !Task.isCancelled {
                        await model.refresh()
                        try? await Task.sleep(for: .seconds(60))
                    }
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                    Task { await model.refresh() }
                }
        }
        .menuBarExtraStyle(.window)
        Window("Easy Currency", id: "preferences") {
            Preferences()
                .environmentObject(model)
                .environment(\.locale, locale)
                .preferredColorScheme(appearance)
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .windowResizability(.contentSize)
    }
}

struct Preferences: View {
    @EnvironmentObject var model: CurrencyModel
    @AppStorage("language") var language = "system"
    @AppStorage("theme") var theme = "system"
    @AppStorage("digits") var digits = 3
    @AppStorage("grouping") var grouping = true
    @AppStorage("codeOnly") var codeOnly = false
    @AppStorage("limit") var limit = 10
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    var body: some View {
        Form {
            Section {
                Picker("Language", selection: $language) {
                    Text("System").tag("system")
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "简体中文").tag("zh-Hans")
                }
                Picker("Appearance", selection: $theme) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }.pickerStyle(.segmented)
                Toggle("Open at login", isOn: Binding(get: { login }, set: setLogin))
                if !loginError.isEmpty { Text(loginError).foregroundStyle(.secondary) }
            }
            Section {
                Picker("Maximum decimal places", selection: $digits) {
                    ForEach(0...8, id: \.self) { Text(String($0)) }
                }
                Toggle("Thousands separator", isOn: $grouping)
                Picker("Currency labels", selection: $codeOnly) {
                    Text("Name and code").tag(false)
                    Text("Code only").tag(true)
                }
                Picker("Currency limit", selection: $limit) {
                    ForEach(2...10, id: \.self) { count in
                        Text(String(count)).disabled(count < model.selection.codes.count)
                    }
                }
                if model.selection.codes.count > 2 {
                    Text("Remove currencies before choosing a lower limit.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text(verbatim: "Easy Currency 1.0.0")
                Spacer()
                Link("Frankfurter", destination: URL(string: "https://frankfurter.dev")!)
                Link("GitHub", destination: URL(string: "https://github.com/w8y56f/easy-currency")!)
            }.font(.caption)
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 456)
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = ""
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { loginError = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}
