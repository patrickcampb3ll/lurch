import Darwin
import Foundation

/// Copies of project folders, to go back to after an agent did something you didn't want.
/// The copies share their space with the originals: only what changes later takes room.
public enum Copies {
    public struct Copy: Codable, Equatable, Identifiable {
        public var id: String
        public var folder: String       // where it came from
        public var agent: String?       // nil: how it was right before going back
        public var at: Date
        public init(id: String = UUID().uuidString, folder: String, agent: String?, at: Date) { (self.id, self.folder, self.agent, self.at) = (id, folder, agent, at) }
        public var name: String { (folder as NSString).lastPathComponent }
    }

    /// The project a working folder belongs to, or nil when it's no place to copy: home itself, Documents, Library, hidden settings.
    public static func project(of cwd: String, home: String, isProject: (String) -> Bool) -> String? {
        let cwd = (cwd as NSString).standardizingPath, home = (home as NSString).standardizingPath
        guard cwd.hasPrefix(home + "/") else { return nil }
        let parts = cwd.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        // Nor Downloads: macOS would ask about that folder too, and projects are rarely kept there.
        guard let first = parts.first, !first.hasPrefix("."), !["Library", "Applications", "Downloads"].contains(first) else { return nil }
        let shared: Set<String> = ["Documents", "Desktop", "Movies", "Music", "Pictures", "Public"]
        func may(_ n: Int) -> Bool { !(n == 1 && shared.contains(first)) }
        func path(_ n: Int) -> String { home + "/" + parts.prefix(n).joined(separator: "/") }
        // The outermost project: one inside another is part of it.
        for n in 1...parts.count where may(n) && isProject(path(n)) { return path(n) }
        return nil
    }

    /// Folders macOS asks about, where projects often are.
    public static let guarded = ["Documents", "Desktop"]

    public struct Item: Equatable {
        public enum Kind { case folder, file, link }
        public var kind: Kind, size: Int64, changed: Int, nano: Int, mode: UInt16
        /// A folder's own time changes with what is in it, so it doesn't count.
        func isSame(_ o: Item) -> Bool {
            kind == o.kind && (kind == .folder ? mode == o.mode : size == o.size && changed == o.changed && nano == o.nano && mode == o.mode)
        }
    }

    public struct Trouble: Error, Equatable { public var why: String; public init(_ why: String) { self.why = why } }

    /// Everything in a folder, by its path in there. nil for one with more than `limit` things. Links aren't followed.
    public static func list(_ folder: String, limit: Int = .max) throws -> [String: Item]? {
        guard let root = strdup(folder) else { throw Trouble("out of memory") }
        defer { free(root) }
        var paths: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let f = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { throw Trouble("The folder can't be read.") }
        defer { fts_close(f) }
        var all: [String: Item] = [:]
        while true {
            errno = 0
            guard let e = fts_read(f) else {
                guard errno == 0 else { throw Trouble("The folder can't be read.") }
                return all
            }
            let info = Int32(e.pointee.fts_info)
            if info == FTS_DNR || info == FTS_ERR || info == FTS_NS { throw Trouble("Something in the folder can't be read.") }
            guard e.pointee.fts_level > 0, info != FTS_DP, let s = e.pointee.fts_statp?.pointee else { continue }
            let kind: Item.Kind
            switch s.st_mode & S_IFMT { case S_IFDIR: kind = .folder; case S_IFREG: kind = .file; case S_IFLNK: kind = .link; default: continue }
            all[String(String(cString: e.pointee.fts_path).dropFirst(folder.count + 1))] =
                Item(kind: kind, size: s.st_size, changed: s.st_mtimespec.tv_sec, nano: s.st_mtimespec.tv_nsec, mode: s.st_mode & 0o7777)
            if all.count > limit { return nil }
        }
    }

    public static func clone(_ from: String, to: String) throws {
        guard clonefile(from, to, UInt32(CLONE_NOFOLLOW)) == 0 else {
            throw Trouble(errno == EXDEV || errno == ENOTSUP ? "That disk can't make copies." : "It couldn't be copied: \(String(cString: strerror(errno))).")
        }
    }

    public struct Changes: Equatable {
        public var changed: [String] = [], added: [String] = [], gone: [String] = []
        public var isEmpty: Bool { changed.isEmpty && added.isEmpty && gone.isEmpty }
        public var said: String {
            if isEmpty { return "nothing changed since" }
            return [(changed.count, "changed"), (added.count, "new"), (gone.count, "gone")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        }
    }
    /// What happened between two looks. Folders count only when they came or went by themselves.
    public static func changes(from old: [String: Item], to new: [String: Item]) -> Changes {
        var c = Changes()
        for (p, i) in new { if let o = old[p] { if !o.isSame(i) { c.changed.append(p) } } else if i.kind != .folder { c.added.append(p) } }
        c.gone = old.filter { new[$0.key] == nil && $0.value.kind != .folder }.map(\.key)
        c.changed.sort(); c.added.sort(); c.gone.sort()
        return c
    }

    /// Makes `folder` as it was in `copy`. What is in the way is moved to `aside`, which must be on the same disk. Nothing is deleted.
    /// Returns what is still different: nothing, if all went well.
    public static func putBack(_ copy: String, to folder: String, aside: String) throws -> Changes {
        let fm = FileManager.default
        var s = stat()
        guard lstat(folder, &s) == 0 else {      // the whole folder is gone
            try clone(copy, to: folder)
            return Changes()
        }
        guard s.st_mode & S_IFMT == S_IFDIR else { throw Trouble("Something else is in its place now.") }
        guard let old = try list(copy), let now = try list(folder) else { throw Trouble("The folder can't be read.") }
        func up(_ p: String) -> String { (p as NSString).deletingLastPathComponent }
        // New things, and things that became another kind. A new folder goes as one.
        let wrong = now.filter { p, i in old[p].map { $0.kind != i.kind } ?? true }
        for p in wrong.keys.sorted() where wrong[up(p)] == nil {
            let to = aside + "/" + p
            try? fm.createDirectory(atPath: up(to), withIntermediateDirectories: true)
            rename(folder + "/" + p, to)
        }
        for p in old.keys.sorted() {        // a folder comes before what is in it
            guard let was = old[p] else { continue }
            let to = folder + "/" + p, i = wrong[p] == nil ? now[p] : nil
            if was.kind == .folder {
                if i == nil { mkdir(to, was.mode | 0o700) }
            } else if i.map({ !$0.isSame(was) }) ?? true {
                // Beside it first, then in its place in one step: it's never half there.
                let new = up(to) + "/.lurch-\(UUID().uuidString)"
                if clonefile(copy + "/" + p, new, UInt32(CLONE_NOFOLLOW)) == 0, rename(new, to) != 0 { rename(new, aside + "/" + (new as NSString).lastPathComponent) }
            }
        }
        for (p, i) in old where i.kind == .folder { chmod(folder + "/" + p, i.mode) }
        return changes(from: old, to: try list(folder) ?? [:])
    }

    /// The copies that are no longer worth their room: more than five of a project, or older than a week.
    public static func tooMany(_ all: [Copy], now: Date) -> [Copy] {
        Dictionary(grouping: all, by: \.folder).values.flatMap { of in
            of.sorted { $0.at > $1.at }.enumerated().filter { $0.offset >= 5 || now.timeIntervalSince($0.element.at) > 7 * 86400 }.map(\.element)
        }
    }
    /// A new session gets a copy of its own, unless there is one of the last half hour. A long one gets another every four hours.
    public static func isDue(_ folder: String, _ all: [Copy], isNewSession: Bool, now: Date) -> Bool {
        guard let last = all.filter({ $0.folder == folder && $0.agent != nil }).map(\.at).max() else { return true }
        return now.timeIntervalSince(last) > (isNewSession ? 1800 : 4 * 3600)
    }
}
