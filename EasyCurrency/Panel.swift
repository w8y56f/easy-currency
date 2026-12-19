import SwiftUI

struct Panel: View {
    @EnvironmentObject var model: CurrencyModel
    @Environment(\.locale) var locale
    @EnvironmentObject var windows: Windows
    @State private var copied = false
    @State private var hovered: String?
    @AppStorage("limit") var limit = 15
    @AppStorage("digits") var digits = 3
    @AppStorage("grouping") var grouping = true
    @AppStorage("codeOnly") var codeOnly = false
    @FocusState private var editing: String?
    @State private var draft = ""
    @State private var adding = false
    @State private var search = ""
    @State private var dragging: String?
    @State private var cursor = CGPoint.zero
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @GestureState private var tracking = false
    @State private var cancelled = false
    @State private var escapeMonitor: Any?
    private let rowHeight: CGFloat = 57
    private var viewport: CGFloat {
        min(CGFloat(model.selection.codes.count) * rowHeight,
            (NSScreen.main?.visibleFrame.height ?? 780) - 185)
    }
    private var outline: PanelOutline {
        PanelOutline(center: windows.floating ? nil : windows.arrowX)
    }
    private let accent = Color(red: 0.04, green: 0.57, blue: 0.51)

    var full: Bool { model.selection.codes.count >= limit }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Easy Currency").font(.headline)
                    status
                }
                Spacer()
                Button { Task { await model.refresh(force: true) } } label: {
                    Image(systemName: "arrow.clockwise")
                }.disabled(model.loading).help("Refresh")
            }
            .buttonStyle(.plain)
            .padding(14)
            if model.failed {
                Text(model.snapshot == nil ? "Cannot load rates. Click refresh to retry." : "Refresh failed. Using saved rates." as LocalizedStringKey)
                    .font(.caption).foregroundStyle(.orange).padding(.bottom, 8)
            }
            Divider()
            currencyList
            Divider()
            toolbar
        }
        .frame(width: 360)
        .padding(.top, windows.floating ? 0 : 7)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(outline)
        .overlay(outline.stroke(Color.primary.opacity(0.17), lineWidth: 1).allowsHitTesting(false))
        .onChange(of: model.selection.codes.count) { windows.resize() }
        .onChange(of: model.failed) { windows.resize() }
        .onChange(of: adding) { windows.choosing = adding }
        .onKeyPress(.escape) {
            if tracking { cancelDrag() } else { windows.toggle() }
            return .handled
        }
        .tint(accent)
        .onAppear { Task { await model.refresh() } }
        .onChange(of: editing) { _, code in
            guard let code else { return }
            draft = formatted(code, edit: true)
            DispatchQueue.main.async {
                (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
            }
        }
    }

    var toolbar: some View {
        HStack(spacing: 0) {
            Button {
                search = ""
                adding = true
            } label: { icon("plus") }
                .disabled(full || model.snapshot == nil)
                .help(full ? Text("Currency limit reached") : Text("Add currency"))
                .popover(isPresented: $adding) { chooser }
            Button {
                let lines = model.selection.codes.map { code in
                    CurrencyInfo.name(code, locale) + "(" + code + ") " + formatted(code, edit: false)
                }
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
            } label: {
                icon(copied ? "checkmark" : "doc.on.doc", active: copied)
            }.help("Copy all")
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            Button(action: windows.togglePin) {
                icon(windows.pinned || windows.floating ? "pin.fill" : "pin",
                     active: windows.pinned && !windows.floating)
            }.disabled(windows.floating)
                .help(windows.floating ? Text("Always on top in floating mode") : Text("Pin"))
            Button(action: windows.toggleFloating) {
                icon("macwindow.on.rectangle", active: windows.floating)
            }.help("Floating Mode")
            Menu {
                Button("About Easy Currency") { windows.settings(about: true) }
                Button("Check for Updates…", action: windows.check)
                Divider()
                Button("Settings…") { windows.settings(about: false) }.keyboardShortcut(",")
                Divider()
                Button("Quit Easy Currency") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Color.clear.frame(width: 69, height: 36).contentShape(Rectangle())
            }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 69)
                .overlay(icon("ellipsis.circle").allowsHitTesting(false))
                .onHover { hovered = $0 ? "ellipsis.circle" : nil }
                .help("More")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .frame(height: 44)
    }

    func icon(_ name: String, active: Bool = false) -> some View {
        Image(systemName: name).font(.system(size: name == "ellipsis.circle" ? 18 : 17))
            .foregroundStyle(active ? accent : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(hovered == name ? Color.primary.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .onHover { inside in hovered = inside ? name : nil }
    }

    @ViewBuilder var status: some View {
        if model.loading {
            Text("Updating…").font(.caption).foregroundStyle(.secondary)
        } else if let snapshot = model.snapshot {
            let formatter = DateFormatter()
            let _ = formatter.locale = Locale(identifier: "en_US_POSIX")
            let _ = formatter.dateFormat = "yyyy-MM-dd HH:mm"
            HStack(spacing: 3) {
                if snapshot.hasFutureDate {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("Provider date is ahead of the local date")
                }
                Text("Rates updated")
                Text(verbatim: formatter.string(from: snapshot.synced))
            }.font(.caption).foregroundStyle(.secondary)
                .help(Text("Frankfurter · Rate dates ") + Text(verbatim: snapshot.dates))
        }
    }

    func formatted(_ code: String, edit: Bool) -> String {
        guard let value = model.value(code) else {
            return model.selection.amount == nil || edit ? "" : "—"
        }
        return Money.display(value, digits: edit && code == model.selection.source ? 30 : digits, grouping: !edit && grouping)
    }

    func amount(_ code: String) -> Binding<String> {
        Binding {
            editing == code ? draft : formatted(code, edit: false)
        } set: { text in
            guard editing == code else { return }
            let value = Money.parse(text)
            guard value != nil || ["", "-", Locale.current.decimalSeparator ?? "."].contains(text) else {
                NSSound.beep()
                return
            }
            draft = text
            model.selection.source = code
            model.selection.amount = value
        }
    }

    @ViewBuilder func flag(_ code: String, small: Bool = false) -> some View {
        if let region = CurrencyInfo.regions[code],
           let image = NSImage(named: "flag-" + region.lowercased()) {
            let shape = RoundedRectangle(cornerRadius: 3)
            Image(nsImage: image).resizable().scaledToFill()
                .frame(width: small ? 26 : 36, height: small ? 19 : 26)
                .clipShape(shape)
                .overlay(shape.stroke(.primary.opacity(0.10), lineWidth: 0.6))
        } else {
            Image(systemName: "globe").frame(width: small ? 26 : 36)
        }
    }

    func row(_ code: String) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                flag(code)
                VStack(alignment: .leading, spacing: 2) {
                    if !codeOnly {
                        Text(CurrencyInfo.name(code, locale)).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.82)
                    }
                    Text(code).font(codeOnly ? .headline : .caption).foregroundStyle(codeOnly ? .primary : .secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(reorder(code))
            TextField("", text: amount(code))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 22).monospacedDigit())
                .frame(width: codeOnly ? 210 : 146)
                .focused($editing, equals: code)
                .onSubmit { editing = nil }
                .accessibilityLabel(code)
                .help(formatted(code, edit: false))
        }
        .padding(.horizontal, 14).frame(height: 56)
        .background(editing == code ? accent.opacity(0.12) : .clear)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Remove", role: .destructive) {
                editing = nil
                model.remove(code)
            }.disabled(model.selection.codes.count <= 2)
        }
    }

    private var insertion: Int? {
        guard dragging != nil, (0...360).contains(cursor.x), (0...viewport).contains(cursor.y) else { return nil }
        return max(0, min(model.selection.codes.count, Int(((cursor.y + offset) / rowHeight).rounded())))
    }

    private func cancelDrag() {
        cancelled = true
        dragging = nil
    }

    private func finishDrag() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        dragging = nil
        cancelled = false
    }

    private func reorder(_ code: String) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("currencyList"))
            .updating($tracking) { _, state, _ in state = true }
            .onChanged { value in
                guard !cancelled else { return }
                if dragging == nil {
                    editing = nil
                    escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                        guard event.keyCode == 53 else { return event }
                        cancelDrag()
                        return nil
                    }
                }
                dragging = code
                cursor = value.location
            }
            .onEnded { value in
                cursor = value.location
                defer { finishDrag() }
                guard let target = insertion, let source = model.selection.codes.firstIndex(of: code) else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.selection.codes.move(fromOffsets: [source], toOffset: target)
                }
            }
    }

    private var currencyList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(model.selection.codes, id: \.self) { code in
                    row(code)
                        .opacity(dragging == code ? 0.35 : 1)
                        .frame(height: rowHeight)
                        .overlay(alignment: .bottom) { Divider().padding(.leading, 60) }
                }
            }
        }
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = y }
        .frame(height: viewport)
        .coordinateSpace(name: "currencyList")
        .overlay(alignment: .top) {
            if let code = dragging {
                HStack {
                    flag(code)
                    Text(codeOnly ? code : CurrencyInfo.name(code, locale))
                    Spacer()
                    Text(formatted(code, edit: false)).font(.title3)
                }
                .padding(.horizontal, 14).frame(height: 48)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                .shadow(radius: 5).opacity(0.9)
                .offset(y: cursor.y - 24).allowsHitTesting(false)
            }
            if let insertion {
                HStack(spacing: 0) {
                    Circle().frame(width: 6, height: 6)
                    Rectangle().frame(height: 2)
                    Circle().frame(width: 6, height: 6)
                }
                .foregroundStyle(accent).padding(.horizontal, 6)
                .offset(y: min(viewport - 6, max(0, CGFloat(insertion) * rowHeight - offset - 3)))
                .allowsHitTesting(false)
            }
        }
        .clipped()
        .onChange(of: tracking) { if !tracking { finishDrag() } }
        .onDisappear { finishDrag() }
        .task(id: dragging) {
            while dragging != nil && !Task.isCancelled {
                if insertion != nil && (cursor.y < 28 || cursor.y > viewport - 28) {
                    let end = CGFloat(model.selection.codes.count) * rowHeight - viewport
                    scroll.scrollTo(y: max(0, min(end, offset + (cursor.y < 28 ? -6 : 6))))
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    var choices: [String] {
        let available = Set(model.snapshot?.quotes.keys.map { $0 } ?? []).union(["USD"])
        return available.intersection(Locale.commonISOCurrencyCodes).sorted().filter { code in
            search.isEmpty || [code, CurrencyInfo.name(code, Locale(identifier: "zh-Hans")),
                              CurrencyInfo.name(code, Locale(identifier: "en"))]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var chooser: some View {
        VStack {
            TextField("Search currencies", text: $search).textFieldStyle(.roundedBorder)
            List(choices, id: \.self) { code in
                let selected = model.selection.codes.contains(code)
                Button {
                    guard !full, !selected else { return }
                    model.selection.codes.append(code)
                    adding = false
                } label: {
                    HStack {
                        flag(code, small: true)
                        Text(code).bold()
                        Text(CurrencyInfo.name(code, locale))
                        Spacer()
                        if selected { Image(systemName: "checkmark") }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(selected || full)
            }.listStyle(.plain)
        }.padding().frame(width: 315, height: 340)
    }
}

private struct PanelOutline: Shape {
    let center: CGFloat?

    func path(in rect: CGRect) -> Path {
        let top: CGFloat = center == nil ? 0 : 7
        let radius: CGFloat = 12
        let right = rect.maxX
        let bottom = rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: radius, y: top))
        if let center {
            let x = min(right - radius - 7, max(radius + 7, center))
            path.addLine(to: CGPoint(x: x - 7, y: top))
            path.addLine(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x + 7, y: top))
        }
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: bottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: 0, y: bottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: 0, y: bottom), tangent2End: CGPoint(x: 0, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: 0, y: top), tangent2End: CGPoint(x: right, y: top), radius: radius)
        path.closeSubpath()
        return path
    }
}
