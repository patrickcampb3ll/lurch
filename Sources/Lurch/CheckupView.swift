import AppKit
import LurchCore
import SwiftUI

/// Looks once, when the user opens the Checkup. What it finds is kept only while Lurch runs.
final class Inspector: ObservableObject {
    @Published private(set) var report: Checkup.Report?
    @Published private(set) var isLooking = false
    @Published private(set) var wasOpened = UserDefaults.standard.bool(forKey: "checkupOpened")

    private var mayLookThere = Switch.text("supportDir") == nil && UserDefaults.standard.bool(forKey: "checkupEverywhere")
    private let baiter: Baiter
    private let queue = DispatchQueue(label: "checkup", qos: .userInitiated)
    init(baiter: Baiter) { self.baiter = baiter }

    func opened() {
        wasOpened = true
        // A test shares its settings with the user's own Lurch, so it saves nothing there.
        if Switch.text("supportDir") == nil { UserDefaults.standard.set(true, forKey: "checkupOpened") }
    }

    /// `alsoGuarded`: the user pressed the button for Documents and Desktop. Remembered, since macOS asks only once.
    func look(alsoGuarded: Bool = false) {
        guard !isLooking, Gatekeeper.mayTouchAgents else { return }
        if alsoGuarded {
            mayLookThere = true
            if Switch.text("supportDir") == nil { UserDefaults.standard.set(true, forKey: "checkupEverywhere") }
        }
        let everywhere = mayLookThere
        isLooking = true
        queue.async { [self] in
            let managed = Gatekeeper.testFolder == nil ? "/Library/Application Support/ClaudeCode/managed-settings.json" : nil
            let r = Checkup.look(home: Gatekeeper.home, eyes: Self.eyes, bait: baiter.places, ownHook: Sentry.ownHook, managed: managed, alsoGuarded: everywhere)
            DispatchQueue.main.async { self.report = r; self.isLooking = false }
        }
    }

    private static let eyes = Checkup.Eyes(list: { isBehindALink($0) ? .refused : list($0) }, settings: { path in
        if isBehindALink(path) { return .refused }
        if let d = FileManager.default.contents(atPath: path) { return .data(d) }
        return access(path, F_OK) == 0 || errno != ENOENT ? .refused : .missing
    }, clock: { ProcessInfo.processInfo.systemUptime })

    /// Settings kept in Documents, with a link to them where the agent looks: opening those would make macOS ask.
    private static func isBehindALink(_ path: String) -> Bool {
        func real(_ p: String) -> String { URL(fileURLWithPath: p).resolvingSymlinksInPath().path }
        return Guarded.isBehindALink(path, real: real(path), home: Gatekeeper.home, realHome: real(Gatekeeper.home))
    }

    /// Names only. A link counts as the file it leads to, and one to a folder isn't followed.
    private static func list(_ path: String) -> Checkup.Listing {
        guard let d = opendir(path) else { return [ENOENT, ENOTDIR].contains(errno) ? .missing : .refused }
        defer { closedir(d) }
        var all: [Checkup.Entry] = []
        while let e = readdir(d) {
            let name = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) } }
            guard name != ".", name != ".." else { continue }
            switch Int32(e.pointee.d_type) {
            case Int32(DT_DIR): all.append(.init(name, isFolder: true))
            case Int32(DT_REG): all.append(.init(name))
            case Int32(DT_LNK), Int32(DT_UNKNOWN):
                var s = stat()
                if fstatat(dirfd(d), name, &s, 0) == 0, s.st_mode & S_IFMT == S_IFREG { all.append(.init(name)) }
                else if Int32(e.pointee.d_type) == Int32(DT_UNKNOWN), s.st_mode & S_IFMT == S_IFDIR { all.append(.init(name, isFolder: true)) }
            default: break
            }
        }
        return .entries(all)
    }
}

final class CheckupWindow {
    private var window: NSWindow?
    func show(_ i: Inspector) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Checkup"
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 440, height: 320)
            w.contentView = NSHostingView(rootView: CheckupView(inspector: i))
            w.center()
            if Switch.text("supportDir") == nil { w.setFrameAutosaveName("Checkup") }
            window = w
        }
        if window?.isVisible != true { i.look() }
        i.opened()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct CheckupView: View {
    @ObservedObject var inspector: Inspector
    var scrolls = true      // not in a picture

    var body: some View {
        VStack(spacing: 0) {
            bar
            Rectangle().fill(Style.line).frame(height: 1)
            if let r = inspector.report {
                if scrolls { ScrollView { found(r) }.frame(maxHeight: .infinity) } else { found(r) }
            } else {
                Text(inspector.isLooking ? "Looking…" : "Nothing looked at yet.")
                    .foregroundStyle(Style.faint).multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Rectangle().fill(Style.line).frame(height: 1)
            Text(Checkup.Report.limit).font(.caption).foregroundStyle(Style.faint).multilineTextAlignment(.center).padding(8)
        }
        .foregroundStyle(Style.text)
        .background(Style.soil)
        .environment(\.colorScheme, .dark)
    }

    /// Always in sight. In two rows, since they don't fit in one.
    var bar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("What an AI agent on this Mac could reach").font(.headline)
                Spacer(minLength: 0)
                if inspector.isLooking { ProgressView().controlSize(.small) }
            }
            .frame(height: 18)      // the same with and without the spinner
            HStack(spacing: 8) {
                Button("Look Again") { inspector.look() }.disabled(inspector.isLooking)
                Button("Copy Summary") { copy() }.disabled(!Checkup.canCopy(inspector.report, isLooking: inspector.isLooking)).help("Counts only, without any names")
                Spacer(minLength: 0)
                if let left = inspector.report?.leftOut, !left.isEmpty {
                    Button("Also Look in \(left.joined(separator: " and "))") { inspector.look(alsoGuarded: true) }.disabled(inspector.isLooking).help("macOS asks you first")
                }
            }
            .controlSize(.small)
        }
        .padding(12)
    }

    private func found(_ r: Checkup.Report) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            part("Secrets within reach", "key", r.secrets, r.noSecrets, r.searched)
            part("Tools and hooks", "wrench.and.screwdriver", r.tools, r.noTools, nil)
            part("Permission questions", "hand.raised", r.questions, r.noQuestions, Checkup.Report.unseen)
            if !r.gaps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not looked at").font(.headline)
                    ForEach(r.gaps, id: \.self) { Text($0).font(.callout).foregroundStyle(Style.faint) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func part(_ title: String, _ icon: String, _ lines: [Checkup.Line], _ none: String, _ more: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if lines.isEmpty { Text(none).font(.callout).foregroundStyle(Style.faint) }
            ForEach(lines) { l in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: icon).frame(width: 18).foregroundStyle(Style.faint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.title)
                        if let n = l.note { Text(n).font(.callout).foregroundStyle(Style.faint) }
                        if !l.names.isEmpty {
                            Text(l.names.prefix(12).joined(separator: ", ") + (l.names.count > 12 ? " and \(l.names.count - 12) more" : "")).font(.callout).foregroundStyle(Style.faint)
                        }
                        Text(l.advice).font(.callout)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let more { Text(more).font(.caption).foregroundStyle(Style.faint) }
        }
    }

    private func copy() {
        guard Checkup.canCopy(inspector.report, isLooking: inspector.isLooking), let s = inspector.report?.summary else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
