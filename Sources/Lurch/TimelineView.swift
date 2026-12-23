import AppKit
import LurchCore
import SwiftUI

/// Keeps the timeline. Used on the main thread.
final class Chronicle: ObservableObject {
    @Published private(set) var timeline = Timeline()
    private let file: KeptFile
    private var savedAt = Date.distantPast
    private var isSaved = true

    init(folder: URL) {
        file = KeptFile(folder.appendingPathComponent("timeline.json"))
        if let d = file.read(), let t = try? JSONDecoder().decode(Timeline.self, from: d) { timeline = t }
        timeline.tidy(now: Date())
    }

    func add(_ deeds: [Deed], _ reached: [(site: String, by: Deed)]) {
        var t = timeline
        deeds.forEach { t.add($0) }
        reached.forEach { t.reach($0.site, by: $0.by) }
        guard t != timeline else { return }
        t.tidy(now: Date())
        timeline = t
        isSaved = false
        if Date().timeIntervalSince(savedAt) > 15 { save() }
    }

    func save() {
        guard !isSaved, let d = try? JSONEncoder().encode(timeline) else { return }
        file.write(d)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.url.path)
        (savedAt, isSaved) = (Date(), true)
    }
    func clear() { timeline.clear(); isSaved = false; save() }
    func putBack() -> Bool { file.putBack() }
}

final class TimelineWindow {
    private var window: NSWindow?
    func show(_ c: Chronicle) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "What Your Agents Did"
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 460, height: 320)
            w.contentView = NSHostingView(rootView: TimelineView(chronicle: c))
            w.center()
            w.setFrameAutosaveName("Timeline")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct TimelineView: View {
    @ObservedObject var chronicle: Chronicle
    @State private var agent = ""
    @State private var onlyWhatMatters = false
    @State private var search = ""
    @State private var asksToClear = false

    private var shown: [Deed] {
        chronicle.timeline.deeds.reversed().filter { d in
            (agent.isEmpty || d.agent == agent) && (!onlyWhatMatters || d.matters)
                && (search.isEmpty || ([d.title, d.folder, d.agent, d.secret ?? "", d.alert ?? ""] + d.sites + (d.reached ?? [])).contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        let list = shown
        let days = Dictionary(grouping: list.indices) { Calendar.current.startOfDay(for: list[$0].last) }.sorted { $0.key > $1.key }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Agent", selection: $agent) {
                    Text("All agents").tag("")
                    ForEach(Array(Set(chronicle.timeline.deeds.map(\.agent))).sorted(), id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().fixedSize()
                Toggle("Only secrets, sites and alerts", isOn: $onlyWhatMatters)
                Spacer()
                TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 130)
                Button("Clear…") { asksToClear = true }.disabled(chronicle.timeline.deeds.isEmpty)
            }
            .padding(12)
            Rectangle().fill(Style.line).frame(height: 1)
            if list.isEmpty {
                Text(chronicle.timeline.deeds.isEmpty ? "Your agents have done nothing yet." : "Nothing like that.")
                    .foregroundStyle(Style.faint).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(days, id: \.key) { day, rows in
                            Text(day, format: .dateTime.weekday(.wide).day().month(.wide)).font(.headline).padding(EdgeInsets(top: 16, leading: 16, bottom: 6, trailing: 16))
                            ForEach(rows, id: \.self) { DeedRow(deed: list[$0]) }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            Rectangle().fill(Style.line).frame(height: 1)
            Text("Kept on this Mac for a week. Commands are left out, because they can hold passwords.")
                .font(.caption).foregroundStyle(Style.faint).padding(8)
        }
        .foregroundStyle(Style.text)
        .background(Style.soil)
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Clear the whole timeline?", isPresented: $asksToClear) {
            Button("Clear", role: .destructive) { chronicle.clear() }
        } message: { Text("This can't be undone.") }
    }
}

struct DeedRow: View {
    let deed: Deed

    private var icon: String {
        deed.secret != nil ? "key.fill" : deed.alert != nil ? "exclamationmark.triangle.fill" : !deed.matters && deed.reached == nil ? "terminal" : "network"
    }
    private var note: String? {
        let parts = [deed.secret.map { "Went near \($0)." }, deed.alert.map { "Lurch said: \($0)." },
                     deed.sites.isEmpty ? nil : "Pointed at \(deed.sites.joined(separator: ", ")).",
                     deed.reached.map { "Connected to \($0.prefix(4).joined(separator: ", "))\($0.count > 4 ? " and \($0.count - 4) more" : "")." }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(deed.last, format: .dateTime.hour().minute().second()).font(.caption).monospacedDigit().foregroundStyle(Style.faint).frame(width: 78, alignment: .trailing)
            Image(systemName: icon).frame(width: 18).foregroundStyle(deed.secret != nil || deed.alert != nil ? Style.blood : Style.faint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(deed.title).lineLimit(1).truncationMode(.middle)
                    if deed.count > 1 { Text("× \(deed.count)").foregroundStyle(Style.faint) }
                }
                if let n = note { Text(n).font(.callout).foregroundStyle(Style.faint).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            Text(deed.folder.isEmpty ? deed.agent : "\(deed.agent) in \(deed.folder)").font(.caption).foregroundStyle(Style.faint).lineLimit(1)
        }
        .padding(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .accessibilityElement(children: .combine)
    }
}
