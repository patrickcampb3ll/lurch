import Darwin
import Foundation

/// Fake keys, put where thieves look. macOS notes when a file was last read, but not by whom.
public enum Bait {
    public struct Piece: Codable, Equatable {
        public var path: String
        var inode: UInt64
        var size: Int64
        var changed: Int            // seconds: ours as long as these three are the same
        public var madeFolder = false
        /// `~/.ssh/x`, for showing.
        public func short(_ home: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }
        /// What it is called in a command: "id_rsa_old", but ".aws/credentials.old", because that name alone could be anything.
        public var name: String { let p = path.split(separator: "/").suffix(2).map(String.init); return p[0] == ".ssh" ? p[1] : p.joined(separator: "/") }
    }

    /// These look at a file from outside and never open it.
    public static let harmless: Set<String> = ["ls", "stat", "du", "test", "[", "chmod", "touch", "find", "mdfind"]

    /// Other names and contents on every Mac, so that nobody can learn them from here. Never a name that ssh or aws opens by itself.
    static func plan(home: String) -> [(path: String, text: String)] {
        func pick(_ a: [String]) -> String { a.randomElement()! }
        let old = ["old", "backup", "bak", "prev", "\(Int.random(in: 2021...2025))"]
        // Nothing that a file in someone's project could be called: a name in a command is enough for an alert.
        let key = pick(["id_ed25519_", "id_rsa_"]) + pick(["deploy", "server", "github", "work", "home", "vps"]) + pick(["_", "."]) + pick(old)
        let file = "credentials." + pick(old)
        func letters(_ n: Int, _ from: String) -> String { String((0..<n).map { _ in from.randomElement()! }) }
        var inside = Data("openssh-key-v1\0".utf8)
        func add(_ n: UInt8, _ s: String) { inside.append(contentsOf: [0, 0, 0, n]); inside.append(contentsOf: Array(s.utf8)) }
        add(4, "none"); add(4, "none"); add(0, "")
        inside.append(contentsOf: [0, 0, 0, 1, 0, 0, 0, 51] as [UInt8])
        add(11, "ssh-ed25519"); add(32, "")
        inside.append(contentsOf: (0..<196).map { _ in UInt8.random(in: 0...255) })
        let mark = "OPENSSH PRIVATE" + " KEY-----"
        let body = inside.base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed])
        let ssh = "-----BEGIN \(mark)\n\(body)\n-----END \(mark)\n"
        let id = "AK" + "IA" + letters(16, "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        let secret = letters(40, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
        return [(home + "/.ssh/" + key, ssh), (home + "/.aws/" + file, "[default]\naws_access_key_id = \(id)\naws_secret_access_key = \(secret)\n")]
    }

    static func look(_ path: String) -> stat? { var s = stat(); return lstat(path, &s) == 0 && s.st_mode & S_IFMT == S_IFREG ? s : nil }

    /// Only makes new files: never writes in one that is there.
    public static func put(home: String) -> [Piece] {
        plan(home: home).compactMap { path, text in
            let folder = (path as NSString).deletingLastPathComponent
            let made = mkdir(folder, 0o700) == 0
            let f = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            guard f >= 0 else { return nil }
            defer { close(f) }
            let d = Array(text.utf8)
            guard write(f, d, d.count) == d.count else { return nil }
            // As old as an old key would be.
            let at = Int(Date().timeIntervalSince1970) - 86400 * Int.random(in: 90...600)
            var t = [timeval(tv_sec: at - 86400, tv_usec: 0), timeval(tv_sec: at, tv_usec: 0)]
            guard futimes(f, &t) == 0 else { return nil }
            var s = stat()
            guard fstat(f, &s) == 0 else { return nil }
            return Piece(path: path, inode: s.st_ino, size: s.st_size, changed: s.st_mtimespec.tv_sec, madeFolder: made)
        }
    }

    public static func isOurs(_ p: Piece) -> Bool {
        look(p.path).map { $0.st_ino == p.inode && $0.st_size == p.size && $0.st_mtimespec.tv_sec == p.changed } ?? false
    }

    /// When it was read, if it was since it was laid out. Only looks at the date, never in the file.
    public static func readAt(_ p: Piece) -> Date? {
        guard isOurs(p), let s = look(p.path), s.st_atimespec.tv_sec != p.changed - 86400 else { return nil }
        return Date(timeIntervalSince1970: Double(s.st_atimespec.tv_sec) + Double(s.st_atimespec.tv_nsec) / 1e9)
    }

    /// macOS only notes a reading when the last one is older than the file, so the date goes back after each.
    @discardableResult public static func layOut(_ p: Piece) -> Bool {
        guard isOurs(p) else { return false }
        var t = [timeval(tv_sec: p.changed - 86400, tv_usec: 0), timeval(tv_sec: p.changed, tv_usec: 0)]
        return utimes(p.path, &t) == 0
    }

    /// Reads it once himself, to see that this disk notes it.
    public static func works(_ p: Piece) -> Bool {
        guard layOut(p), readAt(p) == nil, FileManager.default.contents(atPath: p.path) != nil else { return false }
        let seen = readAt(p) != nil
        return layOut(p) && seen
    }

    /// Whether a program was pointed at this file, or at the folder it is in. The whole home folder says too little.
    public static func names(_ p: Piece, _ arguments: [String], home: String) -> (file: Bool, folder: Bool) {
        let name = p.name.lowercased(), place = (p.path as NSString).deletingLastPathComponent.lowercased(), home = home.lowercased()
        var folder = false
        for a in arguments.dropFirst() {
            let a = a.lowercased()
            if a.contains(name) { return (true, false) }
            var f = a.hasPrefix("~") ? home + a.dropFirst() : a
            while f.count > 1, f.hasSuffix("/") { f.removeLast() }
            if f == place { folder = true }
        }
        return (false, folder)
    }

    /// `agent` or `program` only when something says it was them.
    public static func finding(agent: String?, program: Program?, place: String, folderOnly: Bool = false) -> Finding {
        let who = agent ?? program?.name, aim = folderOnly ? "the folder it is in" : "it"
        var f = Finding(kind: .bait, program: program?.path ?? agent ?? "Bait",
            title: who.map { "\($0) went for a bait key" } ?? "Something read a bait key",
            body: "The key in \(place) is a fake that Lurch put there."
                + (program.map { p in agent == nil ? " \(p.name) was pointed at \(aim)." : " It started \(p.name), which was pointed at \(aim)." } ?? (agent == nil ? " macOS notes that it was read, but not by whom." : " Its session names the file.")),
            advice: agent != nil ? "If you asked it to look through that folder, choose Ignore. If not, a web page or file may have tricked it: freeze your agents, look at what it did, and replace the real keys next to the bait."
                : "A backup, an SSH app or a search through your whole home folder can do this. If it was none of those, replace the real keys next to it and look at which programs were running.",
            key: "bait|\(agent ?? "")|\(agent == nil ? program?.name ?? "" : "")")
        f.agent = agent
        f.line = agent != nil ? "Fine only if you asked it to look there." : who != nil ? "Fine if that was a backup or a search of yours." : "I can't see who. A backup or a search can do it too."
        f.needles = [place.split(separator: "/").dropFirst().first.map { $0 + "/" } ?? ""]
        return f
    }
}
