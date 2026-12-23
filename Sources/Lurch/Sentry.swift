import Darwin
import Foundation
import LurchCore
import Security

/// Looks at every program as it starts, and at what is set to start by itself. It only reports.
final class Sentry {
    struct Summary: Equatable {
        var running = 0
        var unverified: [String] = []       // paths
    }
    private struct State: Codable {
        var allowed: Set<String> = []
        var startup: [String: StartupItem]?     // nil until the first look
    }
    private struct Seen {
        var program: Program
        var at: TimeInterval
    }

    var onFinding: ((Finding, ProcID?, String) -> Void)?    // the last is the file to show
    var onGone: ((String) -> Void)?
    var onSummary: ((Summary) -> Void)?

    private let queue = DispatchQueue(label: "sentry", qos: .utility)
    private let file: URL
    private let home = FileManager.default.homeDirectoryForCurrentUser.path
    private var state: State
    private var seen: [Int32: Seen] = [:]
    private var makers: [String: (stamp: String, maker: Maker, team: String?)] = [:]
    private var reported: Set<String> = []
    private var startupIssues: [String: (item: StartupItem, key: String)] = [:]     // by plist
    private var helpers: Set<String> = []
    private var timer: DispatchSourceTimer?
    private var ticks = 0
    private var summary = Summary()

    init(folder: URL) {
        file = folder.appendingPathComponent("guard.json")
        state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: file))) ?? State()
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    func allow(_ f: Finding) {
        queue.async {
            self.state.allowed.insert(f.key)
            if let (path, issue) = self.startupIssues.first(where: { $0.value.key == f.key }) {
                self.state.startup?[path] = issue.item
                self.startupIssues[path] = nil
            }
            self.save()
        }
    }

    /// Ends the program and everything it started. Calls back on the main thread.
    func stop(_ id: ProcID, name: String, done: @escaping (String) -> Void) {
        queue.async {
            let now = Self.list()
            var said = "\(name) had already ended."
            if now.contains(where: { $0.id == id }) {
                var family = [id]
                var i = 0
                while i < family.count {
                    family += now.filter { $0.ppid == family[i].pid && !family.contains($0.id) }.map(\.id)
                    i += 1
                }
                let refused = kill(id.pid, SIGTERM) != 0
                family.dropFirst().forEach { kill($0.pid, SIGTERM) }
                usleep(1_500_000)
                let left = Self.list().filter { family.contains($0.id) }
                left.forEach { kill($0.id.pid, SIGKILL) }
                said = refused ? "\(name) belongs to the system, so I can't stop it. Use Activity Monitor." : "Stopped \(name)."
            }
            DispatchQueue.main.async { done(said) }
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(state).write(to: file, options: .atomic)
    }

    // MARK: Looking (on `queue`)

    private func tick() {
        let now = Date().timeIntervalSince1970
        if ticks % 60 == 0 { helpers = Self.chromeHelpers() }
        let list = Self.list()
        let alive = Dictionary(list.map { ($0.id.pid, $0.id) }, uniquingKeysWith: { a, _ in a })
        seen = seen.filter { alive[$0.key] == $0.value.program.id }
        var fresh: [Program] = []
        for p in list where p.id.pid > 1 && p.id.pid != getpid() {
            // A new process is first a copy of its parent and becomes something else a moment later.
            if let s = seen[p.id.pid] {
                guard now - s.at < 5 else { continue }
                let path = Self.path(p.id.pid)
                if path.isEmpty || (path == s.program.path && Self.arguments(p.id.pid) == s.program.arguments) { continue }
            }
            let path = Self.path(p.id.pid)
            guard !path.isEmpty else { continue }
            let (maker, team) = self.maker(p.id.pid, path)
            var program = Program(id: p.id, ppid: p.ppid, group: p.group, path: path,
                                  arguments: Self.arguments(p.id.pid), maker: maker, team: team)
            if p.ppid > 1 { program.isPiped = Self.readsFromPipe(p.id.pid) }
            seen[p.id.pid] = Seen(program: program, at: seen[p.id.pid]?.at ?? now)
            fresh.append(program)
        }
        for p in fresh {
            let group = seen.values.filter { $0.program.group == p.group && now - $0.at < 10 }.map(\.program)
            for f in Rules.check(p, parent: seen[p.ppid]?.program, group: group, helpers: helpers, home: home) {
                report(f, p.id, p.path)
            }
        }
        if ticks % 10 == 0 { lookAtStartup() }
        ticks += 1
        let odd = Set(seen.values.filter { $0.program.maker == .unverified || $0.program.maker == .tampered }.map(\.program.path)).sorted()
        let s = Summary(running: seen.count, unverified: odd)
        if s.unverified != summary.unverified || abs(s.running - summary.running) > 4 || ticks == 1 {
            summary = s
            DispatchQueue.main.async { self.onSummary?(s) }
        }
    }

    private func report(_ f: Finding, _ id: ProcID?, _ show: String) {
        guard !state.allowed.contains(f.key), reported.insert(f.key).inserted else { return }
        DispatchQueue.main.async { self.onFinding?(f, id, show) }
    }

    private func lookAtStartup() {
        let items = Self.startupItems()
        guard let known = state.startup else {      // the first time: this is how the Mac is
            state.startup = items
            return save()
        }
        for (path, issue) in startupIssues where items[path] != issue.item {
            startupIssues[path] = nil
            reported.remove(issue.key)
            DispatchQueue.main.async { self.onGone?(issue.key) }
        }
        for item in StartupItem.changes(from: known, to: items) where startupIssues[item.file] == nil {
            let f = item.finding(maker: Self.maker(ofFile: item.program), changed: known[item.file] != nil, home: home)
            startupIssues[item.file] = (item, f.key)
            report(f, nil, item.file)
        }
        let kept = known.filter { items[$0.key] != nil }
        if kept.count != known.count { state.startup = kept; save() }     // removed: if it comes back, that is news
    }

    static func startupItems() -> [String: StartupItem] {
        let folders = UserDefaults.standard.string(forKey: "startupDir").map { [$0] }
            ?? [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
        var items: [String: StartupItem] = [:]
        for folder in folders {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(".plist") {
                let path = folder + "/" + name
                guard let data = FileManager.default.contents(atPath: path),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let item = StartupItem(file: path, plist: plist) else { continue }
                items[path] = item
            }
        }
        return items
    }

    /// Programs that Chrome extensions are registered to talk to.
    static func chromeHelpers() -> Set<String> {
        var found: Set<String> = []
        for folder in [NSHomeDirectory() + "/Library/Application Support/Google/Chrome/NativeMessagingHosts",
                       "/Library/Google/Chrome/NativeMessagingHosts"] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                guard let data = FileManager.default.contents(atPath: folder + "/" + name),
                      let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let path = d["path"] as? String else { continue }
                found.insert(path)
                found.insert(URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
            }
        }
        return found
    }

    // MARK: Asking the system

    static func list() -> [(id: ProcID, ppid: Int32, group: Int32)] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        let stride = MemoryLayout<kinfo_proc>.stride
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [] }
        size += 64 * stride
        var all = [kinfo_proc](repeating: kinfo_proc(), count: size / stride)
        guard sysctl(&mib, 3, &all, &size, nil, 0) == 0 else { return [] }
        return all.prefix(size / stride).map {
            let t = $0.kp_proc.p_un.__p_starttime
            return (ProcID(pid: $0.kp_proc.p_pid, start: "\(t.tv_sec).\(t.tv_usec)"), $0.kp_eproc.e_ppid, $0.kp_eproc.e_pgid)
        }
    }

    static func path(_ pid: Int32) -> String {
        var b = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &b, 4096) > 0 ? String(cString: b) : ""
    }

    static func readsFromPipe(_ pid: Int32) -> Bool {
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: 16)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * MemoryLayout<proc_fdinfo>.stride))
        return files.prefix(max(0, Int(got)) / MemoryLayout<proc_fdinfo>.stride)
            .contains { $0.proc_fd == 0 && $0.proc_fdtype == UInt32(PROX_FDTYPE_PIPE) }
    }

    /// Empty for programs of other users, which macOS keeps to itself.
    static func arguments(_ pid: Int32) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var b = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &b, &size, nil, 0) == 0, size > 4 else { return [] }
        let count = Int(b[0]) | Int(b[1]) << 8 | Int(b[2]) << 16
        var i = 4
        while i < size, b[i] != 0 { i += 1 }        // the program's path
        while i < size, b[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < count, i < size {
            let from = i
            while i < size, b[i] != 0 { i += 1 }
            out.append(String(decoding: b[from..<i], as: UTF8.self))
            i += 1
        }
        return out
    }

    private static func requirement(_ s: String) -> SecRequirement? {
        var r: SecRequirement?
        SecRequirementCreateWithString(s as CFString, [], &r)
        return r
    }
    private static let signers: [(Maker, SecRequirement?)] = [
        (.apple, requirement("anchor apple")),
        (.appStore, requirement("anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9] exists")),
        (.developer, requirement("anchor apple generic")),
    ]
    private static func judge(_ status: OSStatus, _ meets: (SecRequirement) -> Bool) -> Maker {
        switch status {
        case errSecSuccess: return signers.first { $0.1.map(meets) ?? false }?.0 ?? .unverified
        case errSecCSUnsigned: return .unverified
        case errSecCSSignatureFailed: return .tampered
        default: return .unknown        // often an app that was updated while it ran
        }
    }

    private func maker(_ pid: Int32, _ path: String) -> (Maker, String?) {
        var s = stat()
        let stamp = stat(path, &s) == 0 ? "\(s.st_ino)/\(s.st_mtimespec.tv_sec)/\(s.st_size)" : ""
        if !stamp.isEmpty, let m = makers[path], m.stamp == stamp { return (m.maker, m.team) }
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess,
              let code else { return (.unknown, nil) }
        let maker = Self.judge(SecCodeCheckValidity(code, [], nil)) { SecCodeCheckValidity(code, [], $0) == errSecSuccess }
        var still: SecStaticCode?, info: CFDictionary?
        if SecCodeCopyStaticCode(code, [], &still) == errSecSuccess, let still {
            SecCodeCopySigningInformation(still, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        }
        let team = (info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String
        if !stamp.isEmpty, maker != .unknown { makers[path] = (stamp, maker, team) }
        return (maker, team)
    }

    static func maker(ofFile path: String) -> Maker {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else { return .unknown }
        let quick = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        return judge(SecStaticCodeCheckValidity(code, quick, nil)) { SecStaticCodeCheckValidity(code, quick, $0) == errSecSuccess }
    }
}
