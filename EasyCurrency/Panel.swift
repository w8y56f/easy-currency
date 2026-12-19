import SwiftUI

struct Panel: View {
    @EnvironmentObject var model: CurrencyModel
    @Environment(\.locale) var locale
    @EnvironmentObject var windows: Windows
    @State private var copied = false
    @State private var hovered: String?
    @AppStorage("limit") var limit = 10
    @AppStorage("digits") var digits = 3
    @AppStorage("grouping") var grouping = true
    @AppStorage("codeOnly") var codeOnly = false
    @FocusState private var editing: String?
    @State private var draft = ""
    @State private var adding = false
    @State private var search = ""
    @State private var dragging: String?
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
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.selection.codes, id: \.self) { code in
                        row(code)
                        if code != model.selection.codes.last { Divider().padding(.leading, 51) }
                    }
                }
            }
            .frame(height: min(CGFloat(model.selection.codes.count * 57),
                               (NSScreen.main?.visibleFrame.height ?? 780) - 178))
            Divider()
            toolbar
        }
        .frame(width: 360)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .onChange(of: model.selection.codes.count) { windows.resize() }
        .onChange(of: model.failed) { windows.resize() }
        .onChange(of: adding) { windows.choosing = adding }
        .onKeyPress(.escape) { windows.toggle(); return .handled }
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
                let lines = model.selection.codes.map { $0 + " " + formatted($0, edit: false) }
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
                icon(windows.pinned ? "pin.fill" : "pin", active: windows.pinned)
            }.help("Pin")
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
            } label: { icon("ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 69).tint(.secondary).help("More")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .frame(height: 44)
    }

    func icon(_ name: String, active: Bool = false) -> some View {
        Image(systemName: name).font(.system(size: 17))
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

    @ViewBuilder func flag(_ code: String) -> some View {
        // Some macOS installations render the TW emoji as a missing glyph.
        if code == "TWD" {
            Color.red
                .frame(width: 22, height: 15)
                .overlay(alignment: .topLeading) {
                    Color.indigo.frame(width: 11, height: 7.5)
                        .overlay {
                            Image(systemName: "sun.max.fill")
                                .font(.system(size: 6)).foregroundStyle(.white)
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
                .frame(width: 27)
        } else {
            Text(CurrencyInfo.flag(code)).font(.system(size: 24))
        }
    }

    func row(_ code: String) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                flag(code)
                VStack(alignment: .leading, spacing: 2) {
                    if !codeOnly {
                        Text(CurrencyInfo.name(code, locale)).fontWeight(.medium).lineLimit(1)
                    }
                    Text(code).font(codeOnly ? .headline : .caption).foregroundStyle(codeOnly ? .primary : .secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onDrag {
                dragging = code
                return NSItemProvider(object: code as NSString)
            }
            TextField("", text: amount(code))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 22).monospacedDigit())
                .frame(width: codeOnly ? 210 : 162)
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
        .dropDestination(for: String.self) { items, _ in
            guard let dragging, items.first == dragging,
                  let start = model.selection.codes.firstIndex(of: dragging),
                  let end = model.selection.codes.firstIndex(of: code) else { return false }
            model.selection.codes.move(fromOffsets: [start], toOffset: end > start ? end + 1 : end)
            self.dragging = nil
            return true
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
                        flag(code)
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
