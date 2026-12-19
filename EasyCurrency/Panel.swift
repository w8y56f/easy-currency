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
    @State private var draft: (code: String, revision: Int, text: String)?
    @State private var adding = false
    @State private var search = ""
    @State private var dragging: String?
    @State private var cursor = CGPoint.zero
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @GestureState private var tracking = false
    @State private var cancelled = false
    @State private var escapeMonitor: Any?
    @Environment(\.colorScheme) private var scheme
    @State private var frames: [String: CGRect] = [:]
    private let rowHeight: CGFloat = 52
    private let gap: CGFloat = 8
    private var contentHeight: CGFloat {
        CGFloat(model.selection.codes.count) * (rowHeight + gap) + gap
    }
    private var cardColor: Color {
        scheme == .dark ? Color(white: 0.208) : Color(white: 0.941)
    }
    private var viewport: CGFloat {
        min(contentHeight,
            (NSScreen.main?.visibleFrame.height ?? 780) - 185)
    }
    private var outline: PanelOutline {
        PanelOutline(center: windows.floating ? nil : windows.arrowX)
    }
    private let accent = Color(red: 0.04, green: 0.57, blue: 0.51)
    private var versionLabel: String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        else { return nil }
        return "\(version)(\(build))"
    }

    var full: Bool { model.selection.codes.count >= limit }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Easy Currency").font(.system(size: 17, weight: .bold))
                    if let versionLabel {
                        Text(verbatim: versionLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Total: \(model.selection.codes.count)")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                HStack(spacing: 14) {
                    status
                    Spacer(minLength: 0)
                    Button { Task { await model.refresh(force: true) } } label: {
                        Image(systemName: "arrow.clockwise")
                    }.disabled(model.loading).help("Refresh rates")
                }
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
            if tracking {
                cancelDrag()
            } else if !windows.pinned && !windows.floating {
                windows.toggle()
            }
            return .handled
        }
        .tint(accent)
        .onAppear { Task { await model.refresh() } }
        .onChange(of: model.editorRevision) {
            draft = nil
            scroll.scrollTo(edge: .top)
            editing = nil
            if let panel = NSApp.keyWindow as? CurrencyPanel { focusDefault(in: panel) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { event in
            if let panel = event.object as? CurrencyPanel { focusDefault(in: panel) }
        }
        .defaultFocus($editing, model.selection.source)
        .onChange(of: editing) { _, code in
            draft = nil
            guard let code else { return }
            model.activate(code)
            DispatchQueue.main.async {
                guard editing == code, let panel = NSApp.keyWindow as? CurrencyPanel else { return }
                (panel.firstResponder as? NSTextView)?.selectAll(nil)
            }
        }
    }

    private func focusDefault(in panel: CurrencyPanel) {
        guard model.needsDefaultFocus else { return }
        DispatchQueue.main.async {
            guard panel.isKeyWindow, model.needsDefaultFocus else { return }
            model.needsDefaultFocus = false
            scroll.scrollTo(id: model.selection.source)
            editing = model.selection.source
            DispatchQueue.main.async {
                guard panel.isKeyWindow, editing == model.selection.source else { return }
                (panel.firstResponder as? NSTextView)?.selectAll(nil)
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
                    formatted(code, edit: false) + "\t" + CurrencyInfo.name(code, locale) + "(" + code + ")"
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
            Button { windows.showMore(locale: locale) } label: {
                icon("ellipsis.circle")
            }.help("More")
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
                TimelineView(.periodic(from: snapshot.synced, by: 60)) { context in
                    let relative = SyncTime.relative(snapshot.synced, now: context.date, locale: locale)
                    Text(verbatim: formatter.string(from: snapshot.synced) + " (" + relative + ")")
                }
            }.font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.82)
                .help(Text("Frankfurter · Rate dates ") + Text(verbatim: snapshot.dates))
        }
    }

    func formatted(_ code: String, edit: Bool) -> String {
        guard let value = model.value(code) else {
            return model.selection.amount == nil || edit ? "" : "—"
        }
        return Money.display(value, digits: edit && code == model.selection.source ? 30 : digits, grouping: !edit && grouping)
    }

    private func displayedAmount(_ code: String) -> String {
        if editing == code, let draft, draft.code == code, draft.revision == model.editorRevision {
            return draft.text
        }
        return formatted(code, edit: editing == code)
    }

    func amount(_ code: String) -> Binding<String> {
        let revision = model.editorRevision
        return Binding {
            displayedAmount(code)
        } set: { text in
            guard editing == code, revision == model.editorRevision else { return }
            let value = Money.parse(text)
            guard value != nil || ["", "-", Locale.current.decimalSeparator ?? "."].contains(text) else {
                NSSound.beep()
                return
            }
            draft = (code, revision, text)
            model.applyAmount(value, from: code, revision: revision)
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

    private func amountWidth(_ code: String) -> CGFloat {
        let text = displayedAmount(code)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 22, weight: .regular)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        return min(codeOnly ? 210 : 146, max(84, ceil(width) + 8))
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
                .frame(width: amountWidth(code))
                .focused($editing, equals: code)
                .id(model.editorRevision)
                .onSubmit { editing = nil }
                .accessibilityLabel(code)
                .help(formatted(code, edit: false))
        }
        .padding(.horizontal, 10).frame(height: rowHeight)
        .background(cardColor)
        .overlay {
            if model.selection.source == code { accent.opacity(0.12).allowsHitTesting(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .contextMenu {
            Button("Remove", role: .destructive) {
                editing = nil
                model.remove(code)
            }.disabled(model.selection.codes.count <= 2)
        }
    }

    private func destination(at point: CGPoint) -> (index: Int, y: CGFloat)? {
        let codes = model.selection.codes
        guard let dragging, let source = codes.firstIndex(of: dragging),
              (0...360).contains(point.x), (0...viewport).contains(point.y) else { return nil }
        let cards = codes.compactMap { frames[$0] }
        guard cards.count == codes.count, let last = cards.last else { return nil }
        let index = cards.firstIndex { point.y < $0.midY } ?? cards.count
        guard index != source && index != source + 1 else { return nil }
        let above = index == 0 ? cards[0].minY - gap : cards[index - 1].maxY
        let below = index == cards.count ? last.maxY + gap : cards[index].minY
        return (index, (above + below) / 2)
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
                guard let target = destination(at: value.location)?.index, let source = model.selection.codes.firstIndex(of: code) else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.selection.codes.move(fromOffsets: [source], toOffset: target)
                }
            }
    }

    private var previewOrigin: CGFloat {
        guard let line = destination(at: cursor)?.y else { return cursor.y - 24 }
        if line < 54 { return line + 5 }
        if line > viewport - 54 { return line - 53 }
        return cursor.y < line ? line - 53 : line + 5
    }

    private var currencyList: some View {
        ScrollView {
            VStack(spacing: gap) {
                ForEach(model.selection.codes, id: \.self) { code in
                    row(code)
                        .opacity(dragging == code ? 0.35 : 1)
                        .onGeometryChange(for: CGRect.self) { geometry in
                            geometry.frame(in: .named("currencyList"))
                        } action: { frame in
                            frames[code] = frame
                        }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 10)
            .padding(.vertical, gap)
        }
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = y }
        .frame(height: viewport)
        .coordinateSpace(name: "currencyList")
        .overlay(alignment: .top) {
            if let target = destination(at: cursor) {
                HStack(spacing: 0) {
                    Circle().frame(width: 5, height: 5)
                    Rectangle().frame(height: 2)
                    Circle().frame(width: 5, height: 5)
                }
                .foregroundStyle(accent).padding(.horizontal, 10)
                .offset(y: target.y - 2.5)
                .allowsHitTesting(false)
            }
        }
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
                .padding(.horizontal, 10)
                .offset(y: previewOrigin).allowsHitTesting(false)
            }
        }
        .clipped()
        .onChange(of: tracking) { if !tracking { finishDrag() } }
        .onDisappear { finishDrag() }
        .task(id: dragging) {
            while dragging != nil && !Task.isCancelled {
                if (0...360).contains(cursor.x), (0...viewport).contains(cursor.y),
                   cursor.y < 28 || cursor.y > viewport - 28 {
                    let end = contentHeight - viewport
                    scroll.scrollTo(y: max(0, min(end, offset + (cursor.y < 28 ? -6 : 6))))
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    var choices: [String] {
        let available = Set(model.snapshot?.quotes.keys.map { $0 } ?? []).union(["USD"])
        return CurrencyInfo.search(available, for: search)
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
