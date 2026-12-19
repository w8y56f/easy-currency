import SwiftUI
import Sparkle

final class CurrencyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class Windows: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate {
    let model = CurrencyModel(sharedStore: NSClassFromString("XCTestCase") == nil ? .shared : nil)
    private var status: NSStatusItem!
    private var panel: CurrencyPanel!
    private var preferences: NSWindow?
    private var updater: SPUStandardUpdaterController?
    private var timer: Timer?
    private var openedFromMenuBar = false
    private var backgroundLaunch = false
    @Published var showDockFromMenuBar = UserDefaults.standard.object(forKey: "showDockFromMenuBar") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showDockFromMenuBar, forKey: "showDockFromMenuBar")
            updateDock()
        }
    }
    @Published var arrowX: CGFloat = 180
    @Published var pinned = false
    @Published var floating = false
    @Published var about = false
    @Published var automatic = true
    @Published var theme = UserDefaults.standard.string(forKey: "theme") ?? "system" {
        didSet {
            UserDefaults.standard.set(theme, forKey: "theme")
            applyTheme()
        }
    }

    private var isBackgroundLaunch: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let source = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        return source == keyAELaunchedAsLogInItem || source == keyAELaunchedAsServiceItem
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        backgroundLaunch = isBackgroundLaunch
    }

    private func menuBarIcon() -> NSImage {
        #if DEBUG
        let color = NSColor.systemOrange
        #else
        let color = NSColor.black
        #endif
        let label = NSAttributedString(string: "¥⇄$", attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .bold),
            .foregroundColor: color
        ])
        let size = label.size()
        let image = NSImage(size: NSSize(width: ceil(size.width), height: 18), flipped: false) { rect in
            label.draw(at: NSPoint(x: 0, y: (rect.height - size.height) / 2))
            return true
        }
        #if !DEBUG
        image.isTemplate = true
        #endif
        image.accessibilityDescription = ProcessInfo.processInfo.processName
        return image
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "expandedCurrencyLimit") {
            if defaults.integer(forKey: "limit") == 10 { defaults.set(15, forKey: "limit") }
            defaults.set(true, forKey: "expandedCurrencyLimit")
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sharedChanged),
            name: Notification.Name(WidgetStore.notification), object: nil, suspensionBehavior: .deliverImmediately)
        NotificationCenter.default.addObserver(self, selector: #selector(preferencesChanged),
            name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
        applyTheme()
        #if !DEBUG
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        updater = controller
        automatic = controller.updater.automaticallyChecksForUpdates
        #endif
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = status.button!
        button.image = menuBarIcon()
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.target = self
        button.action = #selector(toggle)
        // The menu bar may finish laying out after a widget launches the app.
        if let anchor = button.window {
            NotificationCenter.default.addObserver(self, selector: #selector(anchorMoved),
                name: NSWindow.didMoveNotification, object: anchor)
        }
        panel = CurrencyPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let host = NSHostingView(rootView: LocalizedContent { Panel() }
            .environmentObject(self).environmentObject(model))
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh),
            name: NSWorkspace.didWakeNotification, object: nil)
        timer = Timer.scheduledTimer(timeInterval: 60, target: self, selector: #selector(refresh),
                                     userInfo: nil, repeats: true)
        let manualLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        if manualLaunch && !backgroundLaunch && !isBackgroundLaunch {
            DispatchQueue.main.async { self.showPanel() }
        } else {
            refresh()
        }
    }

    @objc private func sharedChanged() {
        model.receiveSharedChanges()
    }

    @objc private func preferencesChanged() {
        model.syncPreferences()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == WidgetStore.scheme && $0.host == "panel" }) else { return }
        DispatchQueue.main.async {
            self.showPanel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.anchorMoved() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func applyTheme() {
        switch theme {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: NSApp.appearance = nil
        }
        panel?.appearance = nil
        preferences?.appearance = nil
    }

    @objc func refresh() {
        model.receiveSharedChanges()
        Task { await model.refresh() }
    }

    @objc func toggle() {
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel(fromMenuBar: true)
        }
    }

    private func updateDock(showingPanel: Bool = false, showingSettings: Bool = false) {
        let panelNeedsDock = (showingPanel || panel.isVisible) && (!openedFromMenuBar || showDockFromMenuBar)
        let settingsNeedDock = showingSettings || preferences?.isVisible == true || preferences?.isMiniaturized == true
        let policy: NSApplication.ActivationPolicy = panelNeedsDock || settingsNeedDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    private func showPanel(fromMenuBar: Bool = false) {
        guard panel != nil else { return }
        openedFromMenuBar = fromMenuBar
        updateDock(showingPanel: true)
        refresh()
        position()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func hidePanel() {
        panel.orderOut(nil)
        updateDock()
    }

    @objc private func anchorMoved() {
        if panel?.isVisible == true && !floating { position() }
    }

    func position() {
        guard let anchor = status.button?.window, let screen = anchor.screen ?? NSScreen.main else { return }
        let area = (floating ? panel.screen : nil)?.visibleFrame ?? screen.visibleFrame
        let size = panel.contentView!.fittingSize
        let origin = floating ? panel.frame.origin :
            NSPoint(x: anchor.frame.midX - size.width / 2, y: area.maxY - size.height)
        let x = max(area.minX, min(origin.x, area.maxX - size.width))
        let y = max(area.minY, min(origin.y, area.maxY - size.height))
        if !floating { arrowX = anchor.frame.midX - x }
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }

    func resize() {
        DispatchQueue.main.async { self.position() }
    }

    func togglePin() {
        guard !floating else { return }
        pinned.toggle()
        panel.level = pinned ? .floating : .normal
    }

    func toggleFloating() {
        floating.toggle()
        panel.level = floating || pinned ? .floating : .normal
        panel.isMovableByWindowBackground = floating
        if floating { panel.setFrameUsingName("FloatingCurrency") }
        resize()
    }

    func windowDidMove(_ notification: Notification) {
        if notification.object as? NSWindow === panel && floating { panel.saveFrame(usingName: "FloatingCurrency") }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        DispatchQueue.main.async {
            if !self.floating && !self.pinned && !self.panel.isKeyWindow &&
                self.panel.childWindows?.isEmpty != false && !self.choosing {
                self.hidePanel()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { self.updateDock() }
    }

    var choosing = false

    func settings(about: Bool) {
        self.about = about
        if preferences == nil {
            let host = NSHostingController(rootView: LocalizedContent { Preferences() }
                .environmentObject(self).environmentObject(model))
            let window = NSWindow(contentViewController: host)
            window.delegate = self
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = ProcessInfo.processInfo.processName
            window.isReleasedWhenClosed = false
            window.setContentSize(host.view.fittingSize)
            window.center()
            preferences = window
        }
        updateDock(showingSettings: true)
        NSApp.activate(ignoringOtherApps: true)
        if let window = preferences, (pinned || floating), panel.isVisible,
           panel.frame.intersects(window.frame), let area = panel.screen?.visibleFrame {
            let left = panel.frame.minX - window.frame.width - 16
            let right = panel.frame.maxX + 16
            let x = left >= area.minX ? left : min(right, area.maxX - window.frame.width)
            window.setFrameOrigin(NSPoint(x: x, y: area.midY - window.frame.height / 2))
        }
        preferences?.makeKeyAndOrderFront(nil)
    }

    func showMore(locale: Locale) {
        let menu = NSMenu()
        let language = locale.language.languageCode?.identifier == "zh" ? "zh-Hans" : "en"
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        func add(_ title: String, key: String = "", action: Selector) {
            let item = menu.addItem(withTitle: bundle.localizedString(forKey: title, value: title, table: nil),
                                    action: action, keyEquivalent: key)
            item.target = self
        }
        add("About Easy Currency", action: #selector(showAbout))
        if updater != nil { add("Check for Updates…", action: #selector(check)) }
        menu.addItem(.separator())
        add("Settings…", key: ",", action: #selector(showGeneral))
        menu.addItem(.separator())
        add("Quit Easy Currency", key: "q", action: #selector(quit))
        let anchor = NSPoint(x: panel.frame.maxX - 65, y: panel.frame.minY + 4)
        menu.popUp(positioning: nil, at: anchor, in: nil)
    }

    @objc private func showGeneral() { settings(about: false) }
    @objc private func showAbout() { settings(about: true) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc func check() {
        NSApp.activate(ignoringOtherApps: true)
        updater?.checkForUpdates(nil)
    }

    func setAutomatic(_ enabled: Bool) {
        guard let updater else { return }
        updater.updater.automaticallyChecksForUpdates = enabled
        automatic = updater.updater.automaticallyChecksForUpdates
    }
}

struct LocalizedContent<Content: View>: View {
    @AppStorage("language") var language = "system"
    @ViewBuilder var content: () -> Content
    var body: some View {
        let chinese = language == "zh-Hans" || (language == "system" &&
            Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true)
        content().environment(\.locale, Locale(identifier: chinese ? "zh-Hans" : "en"))
    }
}
