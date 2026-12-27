import AppKit
import LurchCore
import SQLite3

/// Watches for tricks played on the person at the Mac: the pages Chrome opens, what is copied from them, and
/// Chrome's own settings. Addresses are compared here and forgotten; what is kept are marks that can't be read back.
final class Scout {
    private struct State: Codable { var allowed: Set<String> = []; var chrome: Scams.ChromeFacts? }

    var onFinding: ((Finding, Bool) -> Void)?       // and whether it is news
    var onGone: ((String) -> Void)?
    var onMeddling: (() -> Void)?

    static var isOn: Bool { UserDefaults.standard.bool(forKey: "scams") && (Switch.text("supportDir") == nil || Chrome.testFolder != nil) }
    private let queue = DispatchQueue(label: "scout", qos: .utility)
    private let file: KeptFile
    private var state: State
    private var timer: DispatchSourceTimer?
    private var clipTimer: Timer?
    private var ticks = 0
    private var stamps: [String: Date] = [:]
    private var told: [String: Date] = [:]
    private var shown: Set<String> = []
    private var changes = NSPasteboard.general.changeCount
    private var risky: [String: Int] = [:]      // main thread: which copy a finding is about
    /// Tests use a clipboard of their own.
    private let board = Switch.text("testClipboard").map { NSPasteboard(name: .init($0)) } ?? .general

    init(folder: URL) {
        file = KeptFile(folder.appendingPathComponent("scams.json"))
        state = file.read().flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        changes = board.changeCount
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
        clipTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.lookAtClipboard() }
        clipTimer?.tolerance = 0.2
    }

    func allow(_ f: Finding) {
        queue.async {
            self.state.allowed.insert(f.key)
            self.shown.remove(f.key)
            self.save()
        }
    }
    private func save() { if let d = try? JSONEncoder().encode(state) { file.write(d) } }

    private func tell(_ f: Finding) {
        let now = Date()
        guard !state.allowed.contains(f.key), told[f.key].map({ now.timeIntervalSince($0) > 600 }) ?? true else { return }
        told[f.key] = now
        DispatchQueue.main.async { self.onFinding?(f, true) }
        // A page is over soon; the warning needn't stay for ever.
        if f.kind != .takeover { queue.asyncAfter(deadline: .now() + 900) { DispatchQueue.main.async { self.onGone?(f.key) } } }
    }

    private func tick() {
        guard Self.isOn else { return }
        lookAtPages()
        if ticks % (Chrome.testFolder == nil ? 30 : 2) == 0 { lookAtSettings() }
        if ticks % 5 == 4, file.putBack() { DispatchQueue.main.async { self.onMeddling?() } }
        ticks += 1
    }

    static func profiles() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: Chrome.dataFolder.path)) ?? [])
            .filter { $0 == "Default" || $0.hasPrefix("Profile ") }.map(Chrome.dataFolder.appendingPathComponent)
    }

    // MARK: Pages

    private func lookAtPages() {
        for p in Self.profiles() {
            for a in justOpened(p) { if let f = Scams.page(a, title: "") { tell(f) } }
            let path = p.appendingPathComponent("History").path
            guard let at = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date, stamps[path] != at else { continue }
            stamps[path] = at
            for (address, title) in Self.lately(path) { if let f = Scams.page(address, title: title) { tell(f) } }
        }
    }

    private var read: [String: UInt64] = [:]
    /// Chrome notes its open tabs within a few seconds, and its history only after ten or more. Only what was added is read.
    private func justOpened(_ profile: URL) -> [String] {
        let folder = profile.appendingPathComponent("Sessions").path
        guard let newest = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter({ $0.hasPrefix("Session_") }).max(),
              let h = FileHandle(forReadingAtPath: folder + "/" + newest) else { return [] }
        defer { try? h.close() }
        let path = folder + "/" + newest, size = (try? h.seekToEnd()) ?? 0
        let isFirst = !read.keys.contains { $0.hasPrefix(folder) }
        let from = read[path] ?? (isFirst ? size : 0)
        read[path] = size
        guard size > from, (try? h.seek(toOffset: max(from, size > 2_000_000 ? size - 2_000_000 : 0))) != nil, let d = try? h.readToEnd() else { return [] }
        return Scams.addresses(d)
    }

    /// Pages opened in the last two minutes. The file is only read, and Chrome isn't kept from writing it.
    static func lately(_ path: String) -> [(String, String)] {
        var db: OpaquePointer?, q: OpaquePointer?
        guard let p = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return [] }
        defer { sqlite3_finalize(q); sqlite3_close(db) }
        guard sqlite3_open_v2("file:\(p)?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, "SELECT u.url, u.title, v.visit_time FROM visits v JOIN urls u ON u.id = v.url ORDER BY v.id DESC LIMIT 15", -1, &q, nil) == SQLITE_OK else { return [] }
        var out: [(String, String)] = []
        let since = Date().timeIntervalSince1970 - 120
        while sqlite3_step(q) == SQLITE_ROW {
            guard Double(sqlite3_column_int64(q, 2)) / 1e6 - 11_644_473_600 > since, let u = sqlite3_column_text(q, 0) else { continue }
            out.append((String(cString: u), sqlite3_column_text(q, 1).map { String(cString: $0) } ?? ""))
        }
        return out
    }

    // MARK: The clipboard (main thread)

    private static let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser", "company.thebrowser.dia", "com.operasoftware.Opera", "com.vivaldi.Vivaldi"]

    /// macOS may ask the user before an app reads the clipboard. He doesn't look if it would.
    private var mayRead: Bool {
        if #available(macOS 15.4, *) {
            if board.accessBehavior == .alwaysAllow { return true }
            return board.accessBehavior == .default && ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26
        }
        return true
    }

    private func lookAtClipboard() {
        guard Self.isOn, board.changeCount != changes else { return }
        changes = board.changeCount
        let hidden = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        guard Switch.text("testClipboard") != nil || Self.browsers.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""),
              mayRead, !(board.types ?? []).contains(where: { hidden.contains($0.rawValue) }),
              let text = board.string(forType: .string), text.count < 20_000 else { return }
        let count = changes
        queue.async {
            guard let f = Scams.paste(text, home: NSHomeDirectory()) else { return }
            DispatchQueue.main.async { self.risky[f.key] = count }
            self.told[f.key] = nil      // copied again: said again
            self.tell(f)
        }
    }

    /// Empties the clipboard, unless something else has been copied since.
    func clear(_ f: Finding) -> Bool {
        guard risky[f.key] == board.changeCount else { return false }
        board.clearContents()
        changes = board.changeCount
        return true
    }

    // MARK: Chrome's settings

    private func lookAtSettings() {
        guard let (now, names) = Self.facts() else { return }
        let found = Scams.chrome(now, known: state.chrome, names: names).filter { !state.allowed.contains($0.key) }
        for f in found where shown.insert(f.key).inserted { tell(f) }
        let keys = Set(found.map(\.key))
        for k in shown.subtracting(keys) { shown.remove(k); told[k] = nil; DispatchQueue.main.async { self.onGone?(k) } }
        // What is told stays news until the user allows it or puts it right.
        guard found.isEmpty, state.chrome != now else { return }
        state.chrome = now
        save()
    }

    static func facts(_ folders: [URL] = profiles()) -> (Scams.ChromeFacts, [String: String])? {
        var f = Scams.ChromeFacts(), names: [String: String] = [:], start: Set<String> = [], notifiers: Set<String> = []
        func host(_ s: Any?) -> String? { (s as? String).flatMap { URLComponents(string: $0.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host ?? ($0.contains("{google:baseURL}") ? "google.com" : nil) } }
        func read(_ u: URL) -> [String: Any]? { (try? Data(contentsOf: u)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
        var isThere = false
        for p in folders {
            guard let a = read(p.appendingPathComponent("Preferences")) else { continue }
            isThere = true
            let b = read(p.appendingPathComponent("Secure Preferences")) ?? [:]
            func get(_ keys: String...) -> Any? {
                func dig(_ j: [String: Any]) -> Any? { keys.dropLast().reduce(j as [String: Any]?) { ($0?[$1]) as? [String: Any] }?[keys.last!] }
                return dig(b) ?? dig(a)
            }
            let engine = (get("default_search_provider_data", "template_url_data") ?? get("default_search_provider_data", "mirrored_template_url_data")) as? [String: Any]
            // With several profiles, an odd engine in any of them is the one that counts.
            if let raw = engine?["url"] as? String {
                let h = raw.contains("{google:baseURL}") ? "google.com" : host(raw)
                if let h, f.search == nil || !Scams.isKnownEngine(h) { f.search = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }
            }
            if get("homepage_is_newtabpage") as? Bool == false, let h = host(get("homepage")) { start.insert(h) }
            if get("session", "restore_on_startup") as? Int == 4 { (get("session", "startup_urls") as? [String] ?? []).compactMap(host).forEach { start.insert($0) } }
            for (k, v) in get("profile", "content_settings", "exceptions", "notifications") as? [String: [String: Any]] ?? [:] where v["setting"] as? Int == 1 {
                let h = host(k.split(separator: ",").first.map(String.init)) ?? k, m = Scams.mark(h)
                names[m] = h
                notifiers.insert(m)
            }
            if get("safebrowsing", "enabled") as? Bool == false { f.isUnguarded = true }
        }
        guard isThere else { return nil }
        (f.start, f.notifiers) = (start.sorted(), notifiers.sorted())
        let base = Chrome.testFolder.map { $0 + "/managed" } ?? "/Library/Managed Preferences"
        for path in [base + "/com.google.Chrome.plist", base + "/" + NSUserName() + "/com.google.Chrome.plist"] {
            let keys = (NSDictionary(contentsOfFile: path) as? [String: Any] ?? [:]).keys
            if keys.contains(where: { $0.hasPrefix("DefaultSearchProvider") || ["ExtensionInstallForcelist", "ExtensionSettings", "HomepageLocation", "NewTabPageLocation", "RestoreOnStartupURLs"].contains($0) }) { f.forced = true }
        }
        return (f, names)
    }

    /// Opens a company's page for getting an account back.
    static func open(_ page: String) { if let u = URL(string: page) { NSWorkspace.shared.open(u) } }

    /// Opens Chrome in the profile it is about, and says what to do there. The way is shown in a window of its own:
    /// the panel closes as soon as Chrome comes forward, and isn't open at all when the answer was given on a notification.
    static func lead(_ f: Finding, in window: GuideWindow) {
        DispatchQueue.global(qos: .userInitiated).async {
            let all = profiles().map(\.lastPathComponent)
            let folder = all.first { p in facts([Chrome.dataFolder.appendingPathComponent(p)]).map { Scams.isAbout(f, $0.0) } ?? false }
            let guide = Scams.guide(f, profile: all.count > 1 ? folder.flatMap(Chrome.profileName) : nil)
            DispatchQueue.main.async { window.show(guide, for: f.key) }
            if let a = guide.address { Chrome.open(a, profile: folder) }
            else if let u = URL(string: "x-apple.systempreferences:com.apple.preferences.configurationprofiles") { NSWorkspace.shared.open(u) }
        }
    }
}
