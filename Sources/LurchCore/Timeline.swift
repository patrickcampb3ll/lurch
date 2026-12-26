import Foundation

/// One thing an AI agent did. It holds no command lines: they can carry passwords and keys.
public struct Deed: Codable, Equatable {
    public var at: Date
    public var last: Date
    public var count = 1
    public var agent: String
    public var folder: String       // only its name
    public var program: String
    public var verb: String?        // "commit" for git commit, or the name of a script
    public var sites: [String] = [] // names of computers in the command, without the rest of the address
    public var secret: String?      // "your SSH keys"
    public var alert: String?
    public var reached: [String]?   // addresses it was really connected to

    static let itself = "by itself"
    /// An agent's own connections are normal: it lives elsewhere.
    public var matters: Bool { secret != nil || alert != nil || !sites.isEmpty || (reached != nil && program != Deed.itself) }
    public var title: String { [program, verb].compactMap { $0 }.joined(separator: " ") }

    /// For what an agent does without starting a program.
    public init(itself agent: String, folder: String, now: Date) {
        (at, last, self.agent, self.folder, program) = (now, now, agent, folder, Deed.itself)
    }

    static let tools: Set<String> = ["git", "npm", "npx", "pnpm", "yarn", "bun", "brew", "docker", "gh", "gcloud", "aws", "swift", "xcrun", "cargo",
                                     "go", "pip", "pip3", "uv", "kubectl", "security", "launchctl", "defaults", "make", "firebase", "terraform"]
    static let scripts = [".py", ".js", ".mjs", ".ts", ".sh", ".rb", ".pl", ".php"]

    /// nil for shells and for agents themselves: what they start is written down instead. A shell with an alert is kept.
    public init?(_ p: Program, agent: String, folder: String, alert: String? = nil, home: String, now: Date) {
        guard alert != nil || !Rules.shells.contains(p.name), Agents.name(of: p) == nil else { return nil }
        (at, last, self.agent, self.folder, program, self.alert) = (now, now, agent, folder, p.name, alert)
        let args = Array(p.arguments.dropFirst())
        if let first = args.first {
            let isWord = first.count <= 24 && first.first?.isLetter == true && first.allSatisfy { ($0.isASCII && $0.isLowercase) || $0 == "-" }
            if Deed.tools.contains(p.name), isWord { verb = first }
            else if Rules.interpreters.contains(p.name), !first.contains(where: \.isWhitespace), Deed.scripts.contains(where: first.hasSuffix) {
                verb = String((first as NSString).lastPathComponent.prefix(60))
            }
        }
        sites = Deed.sites(p.name, args)
        secret = Agents.touched(p, agent: agent, home: home) ?? (Agents.readsEnv(p) || Agents.sendsEnv(p) ? Agents.envFile : nil)
    }

    static func sites(_ program: String, _ args: [String]) -> [String] {
        var found: [String] = []
        func add(_ host: String?) {
            guard var h = host, !h.isEmpty else { return }
            if let at = h.lastIndex(of: "@") { h = String(h[h.index(after: at)...]) }
            guard h.count <= 100, h.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".:-_[]".contains($0)) }), !found.contains(h) else { return }
            found.append(h)
        }
        switch program {
        case "curl", "wget", "nscurl", "git", "git-remote-https", "git-remote-http":
            for a in args where a.count < 2000 && ["http://", "https://", "ftp://", "ssh://", "wss://"].contains(where: a.hasPrefix) { add(URLComponents(string: a)?.host) }
        case "ssh":
            var i = 0
            while i < args.count {
                if args[i].hasPrefix("-") { i += args[i].count == 2 && "bcDEeFIiJLlmOopQRSWw".contains(args[i].last!) ? 2 : 1; continue }
                add(args[i].hasPrefix("ssh://") ? URLComponents(string: args[i])?.host : args[i])
                break
            }
        case "scp", "sftp", "rsync":
            for a in args where !a.hasPrefix("-") && !a.hasPrefix("/") && !a.contains(where: \.isWhitespace) {
                if let c = a.firstIndex(of: ":"), !a[..<c].contains("/") { add(String(a[..<c])) }
            }
        default: break
        }
        return found
    }
}

public struct Timeline: Codable, Equatable {
    public private(set) var deeds: [Deed] = []      // oldest first
    public static let days = 7.0
    public static let most = 5000
    public init() {}

    /// The same thing again within a minute becomes one line with a count.
    public mutating func add(_ d: Deed) {
        for i in deeds.indices.suffix(20).reversed() {
            var same = deeds[i]
            (same.at, same.last, same.count, same.reached) = (d.at, d.last, d.count, d.reached)
            if same == d, d.at.timeIntervalSince(deeds[i].last) < 60 {
                deeds[i].count += d.count
                deeds[i].last = d.last
                return
            }
        }
        deeds.append(d)
    }

    /// `d` was seen connected to `site`: noted on its line.
    public mutating func reach(_ site: String, by d: Deed) {
        let i = deeds.indices.suffix(300).last {
            let o = deeds[$0]
            return o.agent == d.agent && o.folder == d.folder && o.program == d.program && o.verb == d.verb && d.last.timeIntervalSince(o.last) < 600
        }
        guard let i else {
            var new = d
            new.reached = [site]
            deeds.append(new)
            return
        }
        var r = deeds[i].reached ?? []
        if !r.contains(site), r.count < 20 { r.append(site) }
        deeds[i].reached = r
    }

    public mutating func tidy(now: Date) {
        deeds.removeAll { now.timeIntervalSince($0.last) > Timeline.days * 86400 }
        // What matters stays longest.
        var extra = deeds.count - Timeline.most
        if extra > 0 { deeds.removeAll { if extra > 0, !$0.matters { extra -= 1; return true } else { return false } } }
        if deeds.count > Timeline.most { deeds.removeFirst(deeds.count - Timeline.most) }
    }
    public mutating func clear() { deeds = [] }
}
