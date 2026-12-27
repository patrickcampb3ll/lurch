import Foundation
import LurchCore
import Security
import SystemConfiguration

/// Looks at how the Mac is connected, what is in Chrome, and what needs updating. It only reports.
final class Auditor: NSObject, URLSessionDelegate {
    struct Summary: Equatable {
        var network = "Checking…"
        var extensions: String?
        var updates = "Checking…"
    }
    private struct State: Codable {
        var allowed: Set<String> = []
        var told: Set<String> = []
        var normal: NetworkFacts?                   // nil until the first look
        var extensions: [String: ExtensionFacts]?
        var bulletin = Bulletin()
    }

    var onFinding: ((Finding, Bool) -> Void)?       // and whether it is news
    var onGone: ((String) -> Void)?
    var onSummary: ((Summary) -> Void)?
    var onMeddling: (() -> Void)?

    /// Tests give made-up facts, or "live" to read the real ones.
    static let test = Switch.text("auditFacts")
    static var isOn: Bool { Switch.text("supportDir") == nil || test != nil }
    private var online: Bool { UserDefaults.standard.bool(forKey: "online") }

    private let queue = DispatchQueue(label: "audit", qos: .utility)
    private let file: KeptFile
    private var state: State
    private var timer: DispatchSourceTimer?
    private var ticks = 0
    private var last: NetworkFacts.Router?
    private var probed: NetworkFacts.Router?
    private var asked: [Bulletin.List: TimeInterval] = [:]
    private var interceptor: String?
    private var current: [String: [Finding]] = [:]      // by part
    private var shown: Set<String> = []
    private var summary = Summary()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "Lurch"]
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    init(folder: URL) {
        file = KeptFile(folder.appendingPathComponent("audit.json"))
        state = file.read().flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    func start() {
        guard Self.isOn else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: Self.test == nil ? 15 : 3, leeway: .seconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    func allow(_ f: Finding) {
        queue.async {
            self.state.allowed.insert(f.key)
            if f.kind == .router { self.last = nil }
            self.shown.remove(f.key)
            self.save()
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(state) { file.write(d) }
    }

    // MARK: Looking (on `queue`)

    private func tick() {
        if file.putBack() { DispatchQueue.main.async { self.onMeddling?() } }
        lookAtNetwork()
        if ticks % (Self.test == nil ? 20 : 1) == 0 {
            lookAtExtensions()
            lookAtSystem()
        }
        ticks += 1
        publish()
    }

    private func lookAtNetwork() {
        let now = Self.network()
        if state.normal == nil { state.normal = now; save() }
        // Another address means another network: nothing to compare with.
        if now.router == nil || last == nil || last?.address != now.router?.address || last?.own != now.router?.own { last = now.router }
        var found = Audit.network(now, normal: state.normal ?? now, last: last)
        if now.router == nil { interceptor = nil; probed = nil }
        if online, let r = now.router, r != probed {
            probed = r
            interceptor = nil
            get(Self.chromeList) { _ in }       // the smallest of the lists, to see who signs the connection
        }
        if let i = interceptor { found.append(Audit.intercepted(by: i)) }
        current["network"] = found
        summary.network = now.router == nil ? "Not connected" : "Nothing odd"

        let time = Date().timeIntervalSince1970
        if online, now.router != nil { download(state.bulletin.due(now: time, asked: asked)) }
    }

    private func lookAtExtensions() {
        guard let (on, off) = Self.extensions() else { summary.extensions = nil; current["extensions"] = []; return }
        let found = Audit.extensions(on, known: state.extensions)
        var known = (state.extensions ?? [:]).filter { k in off.contains(k.key) || on.contains { $0.id == k.key } }
        for e in on where !found.contains(where: { $0.key.contains(e.id) && !state.allowed.contains($0.key) }) { known[e.id] = e }
        if known != state.extensions { state.extensions = known; save() }
        current["extensions"] = found
        let all = on.filter(\.readsEverything).count
        summary.extensions = "\(on.count), \(all) can read every page"
    }

    private func lookAtSystem() {
        let s = Self.system()
        let found = Audit.system(s, state.bulletin)
        current["system"] = found
        let late = found.filter { $0.kind == .update }.map(\.program)
        summary.updates = !late.isEmpty ? "\(late.joined(separator: " and ")) behind"
            : state.bulletin.at == 0 ? (online ? "Checking…" : "Not checked") : "Up to date"
    }

    private func publish() {
        let found = current.values.flatMap { $0 }.filter { !state.allowed.contains($0.key) }
        let keys = Set(found.map(\.key))
        for f in found where shown.insert(f.key).inserted {
            let news = state.told.insert(f.key).inserted
            DispatchQueue.main.async { self.onFinding?(f, news) }
        }
        for key in shown.subtracting(keys) {
            shown.remove(key)
            DispatchQueue.main.async { self.onGone?(key) }
        }
        // Forget what is over, so that it is news if it comes back.
        let told = state.told.intersection(keys)
        if told != state.told || !keys.isSubset(of: saved) { state.told = told; saved = keys; save() }
        var s = summary
        let odd = found.filter(\.kind.isAboutTheNetwork).count
        if odd > 0 { s.network = odd == 1 ? "1 warning" : "\(odd) warnings" }
        DispatchQueue.main.async { self.onSummary?(s) }
    }
    private var saved: Set<String> = []

    // MARK: The network

    static func network() -> NetworkFacts {
        if let test, test != "live" {
            return (try? JSONDecoder().decode(NetworkFacts.self, from: Data(contentsOf: URL(fileURLWithPath: test)))) ?? NetworkFacts()
        }
        var n = NetworkFacts()
        guard let store = SCDynamicStoreCreate(nil, "Lurch" as CFString, nil, nil) else { return n }
        func read(_ key: String) -> [String: Any] { SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:] }
        let ip = read("State:/Network/Global/IPv4")
        if let router = ip["Router"] as? String, let port = ip["PrimaryInterface"] as? String,
           let own = (read("State:/Network/Interface/\(port)/IPv4")["Addresses"] as? [String])?.first {
            let words = System.run("/usr/sbin/arp", ["-n", router]).split(separator: " ").map(String.init)
            if let i = words.firstIndex(of: "at"), i + 1 < words.count, words[i + 1].contains(":") {
                n.router = .init(address: router, hardware: words[i + 1], own: own)
            }
        }
        if let service = ip["PrimaryService"] as? String {
            n.manualDNS = read("Setup:/Network/Service/\(service)/DNS")["ServerAddresses"] as? [String] ?? []
        }
        let p = SCDynamicStoreCopyProxies(store) as? [String: Any] ?? [:]
        for (name, key) in [("web", "HTTP"), ("secure web", "HTTPS"), ("all traffic", "SOCKS")] where p["\(key)Enable"] as? Int == 1 {
            n.proxies.append("\(name): \(p["\(key)Proxy"] as? String ?? "?"):\(p["\(key)Port"] as? Int ?? 0)")
        }
        if p["ProxyAutoConfigEnable"] as? Int == 1 { n.proxies.append("set up by \(p["ProxyAutoConfigURLString"] as? String ?? "a script")") }
        for line in ((try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? "").split(separator: "\n") {
            let words = line.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace)
            // Names sent to this Mac or to nowhere are blocked, not redirected.
            guard words.count > 1, !["127.", "0.0.0.0", "::", "fe80:", "255."].contains(where: { words[0].hasPrefix($0) }) else { continue }
            n.hosts.append(words.joined(separator: " "))
        }
        n.certificates = authorities.get(Self.extraAuthorities)
        return n
    }

    /// Reading the keychain is the dearest look, so it is done once a minute.
    private static let authorities = Minute<[String]>()
    private final class Minute<T> {
        private var last: (at: Date, value: T)?
        func get(_ f: () -> T) -> T {
            if let l = last, Date().timeIntervalSince(l.at) < 60 { return l.value }
            let v = f()
            last = (Date(), v)
            return v
        }
    }

    private static func extraAuthorities() -> [String] {
        var names: Set<String> = []
        for domain in [SecTrustSettingsDomain.user, .admin] {
            var list: CFArray?
            guard SecTrustSettingsCopyCertificates(domain, &list) == errSecSuccess else { continue }
            for c in list as? [SecCertificate] ?? [] {
                var settings: CFArray?
                guard SecTrustSettingsCopyTrustSettings(c, domain, &settings) == errSecSuccess else { continue }
                let rules = settings as? [[String: Any]] ?? []
                // No rules at all means trusted for everything.
                let trusted = rules.isEmpty || rules.contains {
                    let r = ($0[kSecTrustSettingsResult as String] as? NSNumber)?.uint32Value ?? SecTrustSettingsResult.trustRoot.rawValue
                    return r == SecTrustSettingsResult.trustRoot.rawValue || r == SecTrustSettingsResult.trustAsRoot.rawValue
                }
                if trusted { names.insert(SecCertificateCopySubjectSummary(c) as String? ?? "unnamed") }
            }
        }
        return names.sorted()
    }

    // MARK: Going online

    private static let chromeList = Switch.text("auditProbe")
        ?? "https://versionhistory.googleapis.com/v1/chrome/platforms/mac/channels/stable/versions/all/releases?filter=endtime=none&order_by=version%20desc&page_size=10"
    private static let appleList = "https://gdmf.apple.com/v2/pmv"
    private static let lurchList = "https://api.github.com/repos/patrickcampb3ll/lurch/releases/latest"
    private static let attackList = "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"

    private func get(_ address: String, _ then: @escaping (Data?) -> Void) {
        guard let url = URL(string: address) else { return then(nil) }
        session.dataTask(with: url) { data, reply, error in
            guard let data, (reply as? HTTPURLResponse)?.statusCode == 200 else {
                NSLog("list not downloaded: \(url.host ?? "") \(error?.localizedDescription ?? "")")
                return self.queue.async { then(nil) }
            }
            self.queue.async { then(data) }
        }.resume()
    }

    /// Public lists, the same for everyone. Nothing about this Mac is sent.
    private func download(_ lists: [Bulletin.List], done: @escaping () -> Void = {}) {
        guard !lists.isEmpty else { return done() }
        var left = lists.count
        for l in lists {
            let now = Date()
            asked[l] = now.timeIntervalSince1970
            let address = switch l { case .chrome: Self.chromeList; case .lurch: Self.lurchList; case .macOS: Self.appleList; case .attacks: Self.attackList }
            get(address) { [self] d in
                if let d, state.bulletin.read(l, d, now: now) {
                    save()
                    lookAtSystem()
                    publish()
                }
                left -= 1
                if left == 0 { done() }
            }
        }
    }

    /// Asked for by the user, so also when it is turned off, and for a new Lurch that was ignored before.
    func check(done: @escaping (String) -> Void) {
        queue.async { [self] in
            state.allowed = state.allowed.filter { !$0.hasPrefix("lurch|") }
            let before = state.bulletin.arrived?[Bulletin.List.lurch.rawValue]
            download(Bulletin.List.allCases) { [self] in
                let mine = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", new = state.bulletin.lurch
                let text = state.bulletin.arrived?[Bulletin.List.lurch.rawValue] == before ? "I couldn't find out. Try again later."
                    : new.flatMap(Version.init).flatMap { n in Version(mine).map { $0 < n } } == true ? "Lurch \(new ?? "") is out." : "Lurch \(mine) is the newest."
                DispatchQueue.main.async { done(text) }
            }
        }
    }

    /// Only watches who signed the connection; macOS decides whether to trust it, as always.
    func urlSession(_ s: URLSession, didReceive c: URLAuthenticationChallenge,
                    completionHandler done: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if let trust = c.protectionSpace.serverTrust, let name = Self.foreignSigner(trust) {
            queue.async { self.interceptor = name; self.lookAtNetwork(); self.publish() }
        }
        done(.performDefaultHandling, nil)
    }

    /// The authority behind a connection that this Mac trusts, if it is not one that came with macOS.
    static func foreignSigner(_ trust: SecTrust) -> String? {
        if test != nil, let path = Switch.text("auditAnchor"),
           let d = FileManager.default.contents(atPath: path), let extra = SecCertificateCreateWithData(nil, d as CFData) {
            SecTrustSetAnchorCertificates(trust, [extra] as CFArray)        // stands in for one added to the keychain
        }
        guard SecTrustEvaluateWithError(trust, nil),
              let root = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.last else { return nil }
        var list: CFArray?
        guard SecTrustCopyAnchorCertificates(&list) == errSecSuccess, let own = list as? [SecCertificate], !own.isEmpty,
              !own.contains(where: { CFEqual($0, root) }) else { return nil }
        return SecCertificateCopySubjectSummary(root) as String? ?? "unnamed"
    }

    // MARK: Chrome and macOS

    private static let powers = ["cookies": "sign-in cookies", "debugger": "full control of tabs", "nativeMessaging": "programs on this Mac",
                                 "history": "your history", "clipboardRead": "the clipboard", "proxy": "your network route",
                                 "desktopCapture": "your screen", "management": "other extensions"]

    /// Those that are on, and the names of those that are off. nil without Chrome.
    static func extensions() -> (on: [ExtensionFacts], off: Set<String>)? {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(atPath: Chrome.dataFolder.path) else { return nil }
        var on: [String: ExtensionFacts] = [:], off: Set<String> = []
        for profile in folders where profile == "Default" || profile.hasPrefix("Profile ") {
            let base = Chrome.dataFolder.appendingPathComponent(profile)
            for file in ["Secure Preferences", "Preferences"] {
                guard let data = fm.contents(atPath: base.appendingPathComponent(file).path),
                      let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = (all["extensions"] as? [String: Any])?["settings"] as? [String: [String: Any]] else { continue }
                for (id, e) in list {
                    guard let place = e["location"] as? Int, place != 5, place != 10 else { continue }     // 5, 10: part of Chrome
                    let reasons = e["disable_reasons"]
                    if (reasons as? [Any])?.isEmpty == false || (reasons as? Int ?? 0) != 0 || e["state"] as? Int == 0 { off.insert(id); continue }
                    var manifest = e["manifest"] as? [String: Any]
                    if manifest == nil, let path = e["path"] as? String, let d = fm.contents(atPath: (path.hasPrefix("/") ? path : base.path + "/Extensions/" + path) + "/manifest.json") {
                        manifest = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
                    }
                    let rights = (e["active_permissions"] ?? e["granted_permissions"]) as? [String: Any] ?? [:]
                    let hosts = (rights["explicit_host"] as? [String] ?? []) + (rights["scriptable_host"] as? [String] ?? [])
                    let api = (rights["api"] as? [Any] ?? []).compactMap { $0 as? String }
                    let name = manifest?["name"] as? String ?? id
                    let changes = manifest?["chrome_settings_overrides"] as? [String: Any] ?? [:], pages = manifest?["chrome_url_overrides"] as? [String: Any] ?? [:]
                    var facts = ExtensionFacts(id: id, name: name.hasPrefix("__MSG_") ? id : name,
                        fromStore: e["from_webstore"] as? Bool ?? false,
                        readsEverything: hosts.contains { ["<all_urls>", "*://*/*", "http://*/*", "https://*/*"].contains($0) },
                        powers: api.compactMap { powers[$0] }.sorted())
                    facts.takes = [(changes["search_provider"] != nil, "your searches"), (changes["homepage"] != nil || changes["startup_pages"] != nil, "your home page"), (pages["newtab"] != nil, "new tabs")].filter(\.0).map(\.1)
                    on[id] = facts
                }
            }
        }
        return (on.values.sorted { $0.name < $1.name }, off)
    }

    static func system() -> SystemFacts {
        var s = SystemFacts()
        let v = ProcessInfo.processInfo.operatingSystemVersion
        s.macOS = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
        s.lurch = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        if let c = Chrome.running(System.processes()) {
            let info = Guarded.has(c.appPath, home: NSHomeDirectory()) ? nil : NSDictionary(contentsOfFile: c.appPath + "/Contents/Info.plist")
            s.chromeInstalled = info?["CFBundleShortVersionString"] as? String
            // The version that is running is in the path of Chrome's helpers.
            for p in Sentry.list() where p.ppid == c.main.id.pid {
                let parts = Sentry.path(p.id.pid).components(separatedBy: "/Versions/")
                if parts.count > 1, let v = parts[1].split(separator: "/").first, Version(String(v)) != nil { s.chromeRunning = String(v); break }
            }
        }
        s.gatekeeper = !System.run("/usr/sbin/spctl", ["--status"]).contains("disabled")
        s.systemIntegrity = !System.run("/usr/bin/csrutil", ["status"]).contains("disabled")
        let u = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.SoftwareUpdate.plist")
        s.autoSecurityUpdates = !["CriticalUpdateInstall", "ConfigDataInstall"].contains { (u?[$0] as? NSNumber)?.boolValue == false }
        return s
    }
}
