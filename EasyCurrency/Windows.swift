import SwiftUI
import Sparkle

final class CurrencyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class Windows: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate {
    let model = CurrencyModel()
    private var status: NSStatusItem!
    private var panel: CurrencyPanel!
    private var preferences: NSWindow?
    private var updater: SPUStandardUpdaterController!
    private var timer: Timer?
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "expandedCurrencyLimit") {
            if defaults.integer(forKey: "limit") == 10 { defaults.set(15, forKey: "limit") }
            defaults.set(true, forKey: "expandedCurrencyLimit")
        }
        applyTheme()
        updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        automatic = updater.updater.automaticallyChecksForUpdates
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = status.button!
        button.image = NSImage(systemSymbolName: "dollarsign.arrow.trianglehead.counterclockwise.rotate.90",
                               accessibilityDescription: "Easy Currency")
        button.target = self
        button.action = #selector(toggle)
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
        refresh()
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
        Task { await model.refresh() }
    }

    @objc func toggle() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            position()
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            refresh()
        }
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
        if floating { panel.saveFrame(usingName: "FloatingCurrency") }
    }

    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async {
            if !self.floating && !self.pinned && !self.panel.isKeyWindow &&
                self.panel.childWindows?.isEmpty != false && !self.choosing {
                self.panel.orderOut(nil)
            }
        }
    }

    var choosing = false

    func settings(about: Bool) {
        self.about = about
        if preferences == nil {
            let host = NSHostingController(rootView: LocalizedContent { Preferences() }
                .environmentObject(self).environmentObject(model))
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = "Easy Currency"
            window.isReleasedWhenClosed = false
            window.setContentSize(host.view.fittingSize)
            window.center()
            preferences = window
        }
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

    func check() {
        NSApp.activate(ignoringOtherApps: true)
        updater.checkForUpdates(nil)
    }

    func setAutomatic(_ enabled: Bool) {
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
