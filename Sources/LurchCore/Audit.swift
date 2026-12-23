import Foundation

/// How the Mac is connected right now.
public struct NetworkFacts: Codable, Equatable {
    public struct Router: Codable, Equatable {
        public var address: String          // of the router
        public var hardware: String
        public var own: String              // this Mac's address
        public init(address: String, hardware: String, own: String) {
            self.address = address; self.hardware = hardware; self.own = own
        }
    }
    public var router: Router?
    public var proxies: [String] = []       // "web: host:port"
    public var manualDNS: [String] = []     // set by hand or by a program, not given by the network
    public var hosts: [String] = []         // lines in /etc/hosts that send real names elsewhere
    public var certificates: [String] = []  // authorities trusted by this Mac but not by Apple
    public init() {}
}

public struct ExtensionFacts: Codable, Equatable {
    public var id: String
    public var name: String
    public var fromStore: Bool
    public var readsEverything: Bool        // may see every page
    public var powers: [String]             // others worth knowing
    public var takes: [String]?             // "your searches", "new tabs"; nil in what older versions kept
    public init(id: String, name: String, fromStore: Bool, readsEverything: Bool, powers: [String]) {
        self.id = id; self.name = name; self.fromStore = fromStore; self.readsEverything = readsEverything; self.powers = powers
    }
}

public struct Version: Comparable, Equatable {
    public let parts: [Int]
    public init?(_ text: String) {
        let p = text.split(separator: ".").map { Int($0) }
        guard !p.isEmpty, !p.contains(nil) else { return nil }
        parts = p.compactMap { $0 }
    }
    public static func < (a: Version, b: Version) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
    public static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }
}

/// What the public lists say. Downloading them sends nothing about this Mac.
public struct Bulletin: Codable, Equatable {
    public var chrome: String?              // newest version that everyone gets
    public var macOS: [String: String] = [:]    // newest by major version
    public var lurch: String?               // newest release of Lurch
    public var attackedChrome = false       // lately added to the list of flaws under attack
    public var attackedApple = false
    public var at: TimeInterval = 0
    public var arrived: [String: TimeInterval]?     // when each list last came. nil: from before 0.15
    public init() {}

    public enum List: String, CaseIterable { case chrome, lurch, macOS, attacks }
    /// The lists to ask for: once a day each, and one that didn't come again after an hour.
    public func due(now: TimeInterval, asked: [List: TimeInterval]) -> [List] {
        List.allCases.filter { abs(now - (arrived?[$0.rawValue] ?? 0)) > 86400 && abs(now - (asked[$0] ?? 0)) > 3600 }
    }
    public mutating func came(_ l: List, now: TimeInterval) { arrived = (arrived ?? [:]).merging([l.rawValue: now]) { $1 }; at = now }

    /// Takes in a list that came. False when it can't be read: then it hasn't come.
    public mutating func read(_ l: List, _ d: Data, now: Date) -> Bool {
        switch l {
        case .chrome: guard let v = Self.chromeVersion(d) else { return false }; chrome = v
        case .lurch: guard let v = Self.lurchVersion(d) else { return false }; lurch = v
        case .macOS: let v = Self.macOSVersions(d); guard !v.isEmpty else { return false }; macOS = v
        case .attacks: guard let a = Self.attacked(d, now: now) else { return false }; (attackedChrome, attackedApple) = a
        }
        came(l, now: now.timeIntervalSince1970)
        return true
    }

    public static func lurchVersion(_ data: Data) -> String? {
        struct Reply: Decodable { let tag_name: String }
        guard let tag = (try? JSONDecoder().decode(Reply.self, from: data))?.tag_name else { return nil }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Version(v) == nil ? nil : v
    }

    public static func chromeVersion(_ data: Data) -> String? {
        struct Reply: Decodable { struct R: Decodable { let version: String; let fraction: Double }; let releases: [R] }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.releases.filter { $0.fraction >= 1 }
            .compactMap { r in Version(r.version).map { ($0, r.version) } }.max { $0.0 < $1.0 }?.1
    }

    public static func macOSVersions(_ data: Data) -> [String: String] {
        struct Reply: Decodable { struct A: Decodable { let ProductVersion: String }; let PublicAssetSets: [String: [A]] }
        var newest: [String: String] = [:]
        for a in (try? JSONDecoder().decode(Reply.self, from: data))?.PublicAssetSets["macOS"] ?? [] {
            guard let v = Version(a.ProductVersion) else { continue }
            let major = "\(v.parts[0])"
            if newest[major].flatMap(Version.init).map({ $0 < v }) ?? true { newest[major] = a.ProductVersion }
        }
        return newest
    }

    /// Fresh flaws only: old ones are added to the list as well.
    public static func attacked(_ data: Data, now: Date, days: Double = 30) -> (chrome: Bool, apple: Bool)? {
        struct Reply: Decodable {
            struct V: Decodable { let cveID: String; let vendorProject: String; let product: String; let dateAdded: String }
            let vulnerabilities: [V]
        }
        guard let all = try? JSONDecoder().decode(Reply.self, from: data).vulnerabilities, !all.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        let recent = all.filter { v in
            guard let d = f.date(from: v.dateAdded), now.timeIntervalSince(d) < days * 86400 else { return false }
            let year = Int(v.cveID.split(separator: "-").dropFirst().first ?? "") ?? 0
            return year >= (Int(v.dateAdded.prefix(4)) ?? 0) - 1
        }
        return (recent.contains { $0.vendorProject == "Google" && $0.product.contains("Chrom") },
                recent.contains { $0.vendorProject == "Apple" && ($0.product.contains("macOS") || $0.product.contains("Multiple")) })
    }
}

public struct SystemFacts: Equatable {
    public var macOS = ""
    public var lurch: String?
    public var chromeInstalled: String?
    public var chromeRunning: String?
    public var gatekeeper = true
    public var systemIntegrity = true
    public var autoSecurityUpdates = true
    public init() {}
}

public enum Audit {
    static func finding(_ kind: Finding.Kind, _ about: String, _ title: String, _ body: String, _ advice: String, _ detail: String) -> Finding {
        Finding(kind: kind, program: about, title: title, body: body, advice: advice, key: "\(kind.rawValue)|\(detail)")
    }

    /// `normal` is how the Mac was set up before; `last` is the network a moment ago, if it has not been left since.
    public static func network(_ n: NetworkFacts, normal: NetworkFacts, last: NetworkFacts.Router?) -> [Finding] {
        var found = n.certificates.map {
            finding(.certificate, $0, "An extra certificate is trusted", "Whoever holds “\($0)” can read this Mac's secure connections.",
                    "Work computers, antivirus programs and developer tools add these. If you don't know this one, remove it in Keychain Access.", $0)
        }
        found += n.proxies.map {
            finding(.proxy, $0, "Your web traffic takes a detour", "It passes through another computer or program (\($0)), which can watch it.",
                    "Work networks and some ad blockers do this. If you didn't set it up, turn it off under Network > Details > Proxies.", $0)
        }
        if let now = n.router, let last, now.address == last.address, now.own == last.own, now.hardware != last.hardware {
            found.append(finding(.router, now.address, "Something may be posing as your router",
                "The device answering at \(now.address) changed from \(last.hardware) to \(now.hardware) while you were connected.",
                "This happens when a router is replaced, and when someone on the network is listening in. If you're on public Wi-Fi, disconnect. At home, check the router.",
                "\(now.address) \(now.hardware)"))
        }
        let dns = n.manualDNS.filter { !normal.manualDNS.contains($0) }
        if !dns.isEmpty {
            found.append(finding(.dns, dns[0], "Your address book for the internet changed", "Names are now looked up at \(dns.joined(separator: ", ")).",
                "VPNs and privacy tools do this. If you didn't, it can lead you to fake sites: check Network > Details > DNS.", dns.sorted().joined(separator: ",")))
        }
        let hosts = n.hosts.filter { !normal.hosts.contains($0) }
        if !hosts.isEmpty {
            found.append(finding(.hosts, hosts[0], "Some websites are being redirected", "The file /etc/hosts now sends \(hosts.prefix(3).joined(separator: "; ")).",
                "Ad blockers and developers use this file. If you don't know why it changed, it may lead you to fake sites.", hosts.sorted().joined(separator: ",")))
        }
        return found
    }

    public static func intercepted(by certificate: String) -> Finding {
        finding(.intercepted, certificate, "Your secure connections are being read", "A connection to a security site was opened up and re-signed by “\(certificate)”.",
                "Some work networks and antivirus programs do this. Anywhere else, don't sign in to anything: disconnect and use another network.", certificate)
    }

    /// `known` is nil at the first look, when only what is wrong by itself is reported.
    public static func extensions(_ now: [ExtensionFacts], known: [String: ExtensionFacts]?) -> [Finding] {
        now.compactMap { e in
            if !e.fromStore, known?[e.id] != e {
                return finding(.extensions, e.name, "A Chrome extension skipped the store", "“\(e.name)” was not installed from the Chrome Web Store.",
                    "Developers do this on purpose. If you didn't, remove it: in Chrome, choose Window > Extensions.", "side|\(e.id)")
            }
            if let known, let takes = e.takes, !takes.isEmpty, known[e.id].map({ $0.takes?.isEmpty ?? false }) ?? true {
                return finding(.extensions, e.name, "\(e.name) took over \(takes.joined(separator: " and "))", "This extension now decides what you see there.",
                    "Free downloads often bring these along. If you didn't want it, remove it: in Chrome, choose Window > Extensions.", "takes|\(e.id)|\(takes.joined(separator: ","))")
            }
            guard let known, e.readsEverything else { return nil }
            let can = "It can read and change every page you visit" + (e.powers.isEmpty ? "." : ", and use: \(e.powers.joined(separator: ", ")).")
            let advice = "If you don't need that, remove it: in Chrome, choose Window > Extensions."
            let detail = "\(e.id)|\(e.powers.joined(separator: ","))"
            guard let before = known[e.id] else {
                return finding(.extensions, e.name, "New extension: \(e.name)", can, advice, detail)
            }
            let gained = !before.readsEverything || !Set(e.powers).isSubset(of: before.powers)
            return gained ? finding(.extensions, e.name, "\(e.name) wants more", "This extension got new powers. " + can,
                                    "Extensions are sometimes sold and turned bad by an update. " + advice, detail) : nil
        }
    }

    public static func system(_ s: SystemFacts, _ b: Bulletin) -> [Finding] {
        var found: [Finding] = []
        let attacked = " Attackers have been using new flaws in it during the last month."
        if let running = s.chromeRunning.flatMap(Version.init) {
            if let disk = s.chromeInstalled, let v = Version(disk), running < v {
                found.append(finding(.update, "Google Chrome", "Chrome is waiting to update", "Version \(disk) is installed but not running yet."
                    + (b.attackedChrome ? attacked : ""), "Restart Chrome finishes the update and brings back your tabs. Unsaved typing is lost.", "chrome-restart|\(disk)"))
            } else if let new = b.chrome, let v = Version(new), running < v {
                found.append(finding(.update, "Google Chrome", "Chrome is out of date", "Version \(new) is out." + (b.attackedChrome ? attacked : ""),
                    "In Chrome, choose Chrome > About Google Chrome to download it, then restart Chrome.", "chrome|\(new)"))
            }
        }
        if let mine = Version(s.macOS), let new = b.macOS["\(mine.parts[0])"], let v = Version(new), mine < v {
            found.append(finding(.update, "macOS", "macOS needs a security update", "This Mac has \(s.macOS). Version \(new) is out."
                + (b.attackedApple ? attacked.replacingOccurrences(of: "in it", with: "in Apple's software") : ""),
                "Install it in System Settings > General > Software Update. The Mac will restart.", "macos|\(new)"))
        } else if let mine = Version(s.macOS), !b.macOS.isEmpty, b.macOS["\(mine.parts[0])"] == nil {
            found.append(finding(.update, "macOS", "This macOS gets no more fixes", "Apple no longer lists updates for macOS \(s.macOS).",
                "Upgrade in System Settings > General > Software Update, if this Mac can.", "macos-old|\(mine.parts[0])"))
        }
        if let mine = s.lurch.flatMap(Version.init), let new = b.lurch, let v = Version(new), mine < v {
            found.append(finding(.update, "Lurch", "There is a newer Lurch", "Version \(new) is out. This is \(s.lurch ?? "").",
                "Update downloads it, makes sure it was signed by Lurch's maker and checked by Apple, and opens it in place of this one.", "lurch|\(new)"))
        }
        if !s.gatekeeper {
            found.append(finding(.protection, "Gatekeeper", "macOS isn't checking new apps", "Gatekeeper, which stops unknown apps from opening, is off.",
                "Turn it on in System Settings > Privacy & Security.", "gatekeeper"))
        }
        if !s.systemIntegrity {
            found.append(finding(.protection, "System Integrity Protection", "macOS can be modified", "System Integrity Protection is off, so malware could change macOS itself.",
                "Some developers turn it off. To turn it on, start the Mac in Recovery and run: csrutil enable", "sip"))
        }
        if !s.autoSecurityUpdates {
            found.append(finding(.protection, "Security updates", "Security updates are not automatic", "This Mac won't install Apple's urgent fixes by itself.",
                "Turn them on in System Settings > General > Software Update, under Automatic Updates.", "auto-updates"))
        }
        return found
    }
}
