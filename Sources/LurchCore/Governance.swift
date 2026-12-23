import CryptoKit
import Foundation

/// The one agent the user has put in charge. The team is the developer that signed it.
public struct Admin: Codable, Equatable {
    public var agent: String
    public var team: String
    public init(agent: String, team: String) { self.agent = agent; self.team = team }
}

/// Who is asking, as macOS says and not as they say.
public struct Caller: Equatable {
    public var agent: String?
    public var team: String?
    public var maker: Maker
    public init(agent: String?, team: String?, maker: Maker) { self.agent = agent; self.team = team; self.maker = maker }
}

public enum Governance {
    public enum Verdict: Equatable { case yes, ask(String), no(String) }

    /// Small enough to be let through without the user.
    static let mayAllow: Set<Finding.Kind> = [.oddPlace, .downloadAndRun, .update]
    /// Stopping is the careful choice, so more of it is free.
    static let mayStop: Set<Finding.Kind> = [.oddPlace, .downloadAndRun, .browserLaunch, .passwordTrap, .impostor]
    public static let perDay = 10

    public static func isAdmin(_ c: Caller, _ admin: Admin?) -> Bool {
        guard let admin, c.maker.isKnown, let team = c.team else { return false }
        return c.agent == admin.agent && team == admin.team
    }

    /// An agent can be put in charge only when its own program is signed. For a script, the signature is the interpreter's.
    public static func candidate(_ p: Program) -> Admin? {
        guard p.maker.isKnown, let team = p.team, !Rules.interpreters.contains(p.name), p.name != "bun", let a = Agents.name(of: p) else { return nil }
        return Admin(agent: a, team: team)
    }

    public static func judge(_ action: Action, _ f: Finding, by admin: Admin, alone: Bool, doneToday: Int) -> Verdict {
        guard action == .allow || action == .stopIt else { return .no("Only allow and stop can be asked for.") }
        // Nobody judges their own work.
        if f.agent == admin.agent || f.key.hasPrefix("agentSecrets|\(admin.agent)|") || [.agentTool, .memory, .held, .gateGone, .bait].contains(f.kind) {
            return .no("This is about you or about Lurch himself. Only the user decides it.")
        }
        if !alone { return .ask("The user decides everything for now.") }
        guard (action == .allow ? mayAllow : mayStop).contains(f.kind) else { return .ask("This one is the user's to decide.") }
        guard doneToday < perDay else { return .ask("That was the last of today's \(perDay) decisions.") }
        return .yes
    }
}

/// One line of the admin log. Each holds the fingerprint of the line before it, so a changed or missing line shows.
public struct LogEntry: Codable, Equatable {
    public var date: Date
    public var who: String
    public var action: String
    public var about: String
    public var why: String
    public var outcome: String
    public var before: String
    public init(date: Date, who: String, action: String, about: String, why: String, outcome: String, before: String) {
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))      // as it is written
        self.who = who; self.action = action; self.about = about; self.why = why; self.outcome = outcome; self.before = before
    }

    public static let coder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    public var line: String { (try? LogEntry.coder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    public static func mark(_ line: String) -> String {
        SHA256.hash(data: Data(line.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    public static func read(_ line: String) -> LogEntry? {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(LogEntry.self, from: Data(line.utf8))
    }

    /// `last` is the fingerprint the log should end with, kept apart from it.
    public static func isIntact(_ text: String, last: String) -> Bool {
        var before = ""
        for line in text.split(separator: "\n").map(String.init) {
            guard let e = read(line), e.before == before else { return false }
            before = mark(line)
        }
        return before == last
    }
}

/// A file that only Lurch writes. He notices when something else does, and puts his own version back.
public final class KeptFile {
    public let url: URL
    private var mine: Data?
    public init(_ url: URL) { self.url = url }
    public func read() -> Data? { mine = try? Data(contentsOf: url); return mine }
    public func write(_ d: Data) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? d.write(to: url, options: .atomic)) != nil { mine = d }
    }
    public func putBack() -> Bool {
        guard let mine, (try? Data(contentsOf: url)) != mine else { return false }
        write(mine)
        return true
    }
}
