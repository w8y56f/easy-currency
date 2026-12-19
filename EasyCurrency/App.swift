import SwiftUI
import ServiceManagement

@main
struct EasyCurrencyApp: App {
    @NSApplicationDelegateAdaptor(Windows.self) var windows
    var body: some Scene {
        Settings { EmptyView() }
    }
}

struct Preferences: View {
    @EnvironmentObject var windows: Windows
    var body: some View {
        TabView(selection: $windows.about) {
            General()
                .tabItem { Label("General", systemImage: "gearshape") }.tag(false)
            About()
                .tabItem { Label("About", systemImage: "info.circle") }.tag(true)
        }.frame(width: 454, height: 520)
    }
}

struct About: View {
    @EnvironmentObject var windows: Windows
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    let revision = Bundle.main.url(forResource: "revision", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)

    var body: some View {
        VStack(spacing: 12) {
            Text(verbatim: "\(ProcessInfo.processInfo.processName) \(version) (\(build))")
                .font(.system(size: 28, weight: .light))
            if let revision { Text("(\(revision))").foregroundStyle(.secondary).font(.caption) }
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 116, height: 116)
            Text(verbatim: "Powered by Stone Wang").font(.headline)
            Link("View on GitHub", destination: URL(string: "https://github.com/w8y56f/easy-currency")!)
            #if !DEBUG
            Button("Check Now", action: windows.check).padding(.top, 8)
            Toggle("Automatically Check for Updates",
                   isOn: Binding(get: { windows.automatic }, set: windows.setAutomatic))
            #endif
        }
    }
}

struct General: View {
    @Environment(\.locale) private var locale
    @State private var confirmingRestore = false

    private var restoreMessage: String {
        let chinese = locale.language.languageCode?.identifier == "zh"
        let names = Selection.defaultCodes.map { CurrencyInfo.name($0, locale) }
        let list = names.joined(separator: chinese ? "、" : ", ")
        var paragraphs = chinese
            ? ["当前的币种列表及排序将被替换为以下 10 种常用币种：", list + "。", "换算金额将重置为 1 美元。"]
            : ["Your current currency list and order will be replaced with the following 10 currencies:",
               list + ".", "The conversion amount will be reset to 1 USD."]
        if limit < names.count {
            paragraphs.append(chinese ? "币种数量上限将自动调整为 10。" : "The currency limit will be raised to 10.")
        }
        return paragraphs.joined(separator: "\n\n")
    }

    @EnvironmentObject var windows: Windows
    @EnvironmentObject var model: CurrencyModel
    @AppStorage("language") var language = "system"
    @AppStorage("digits") var digits = 3
    @AppStorage("grouping") var grouping = true
    @AppStorage("codeOnly") var codeOnly = false
    @AppStorage("limit") var limit = 15
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    var body: some View {
        Form {
            Section {
                Picker("Language", selection: $language) {
                    Text("System").tag("system")
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "简体中文").tag("zh-Hans")
                }.pickerStyle(.segmented)
                Picker("Appearance", selection: $windows.theme) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }.pickerStyle(.segmented)
                Toggle("Open at login", isOn: Binding(get: { login }, set: setLogin))
                if !loginError.isEmpty { Text(loginError).foregroundStyle(.secondary) }
                Toggle("Show in Dock when clicking the menu bar icon", isOn: $windows.showDockFromMenuBar)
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
                    ForEach(2...15, id: \.self) { count in
                        Text(String(count)).disabled(count < model.selection.codes.count)
                    }
                }
                if model.selection.codes.count > 2 {
                    Text("Remove currencies before choosing a lower limit.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Restore Default Currencies…") { confirmingRestore = true }
                    .alert("Restore Default Currencies?", isPresented: $confirmingRestore) {
                        Button("Cancel", role: .cancel) {}
                        Button("Restore", role: .destructive) { model.restoreDefaultCurrencies() }
                    } message: {
                        Text(verbatim: restoreMessage)
                    }
            }
        }
        .formStyle(.grouped)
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
