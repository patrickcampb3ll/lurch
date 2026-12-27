import Darwin
import Foundation
import LurchCore
import Security

/// Looks at every program as it starts, and at what is set to start by itself. It only reports.
final class Sentry {
    struct Summary: Equatable {
        var running = 0
        var unverified: [String] = []       // paths
        var agents: [Agent] = []
        var candidates: [Admin] = []        // signed agents that could be put in charge
        struct Agent: Equatable { var name: String; var isRunning: Bool; var started: Int; var most: [String] }
    }
    private struct State: Codable {
        var allowed: Set<String> = []
        var startup: [String: StartupItem]?     // nil until the first look
        var tools: [AgentTool]?                 // the same
    }
    private struct Seen {
        var program: Program
        var at: TimeInterval
        var agent: String?      // the one that started it
        var session: String?    // the running agent it belongs to
        var folder: String?
        var named: [String] = []        // sites in its command: better than the addresses behind them
        var reached: Set<String> = []
        var isAgent: String?    // the one it is itself: worked out once, it is asked for often
    }

    var onFinding: ((Finding, ProcID?, String) -> Void)?    // the last is the file to show
    var onGone: ((String) -> Void)?
    var onDeeds: (([Deed], [(site: String, by: Deed)]) -> Void)?
    var onMeddling: (() -> Void)?       // something else wrote in his files
    var onSummary: ((Summary) -> Void)?
    var onBait: ((Bait.Piece, _ agent: String, Program) -> Void)?
    var onPlace: ((_ agent: String, _ folder: String, _ session: String) -> Void)?      // where agents work

    private let queue = DispatchQueue(label: "sentry", qos: .utility)
    private let file: KeptFile
    private let home = FileManager.default.homeDirectoryForCurrentUser.path
    private var state: State
    private var seen: [Int32: Seen] = [:]
    private var makers: [String: (stamp: String, maker: Maker, team: String?)] = [:]
    private var reported: Set<String> = []
    private var workChanged = false
    private var approvals: [(agent: String, look: Look, at: Date)] = []
    private var startupIssues: [String: (item: StartupItem, key: String)] = [:]     // by plist
    private var helpers: Set<String> = []
    private var work: [String: [String: Int]] = [:]      // by agent, then program
    private var toolIssues: [String: AgentTool] = [:]    // by key
    private var toolFiles: [String: (at: Date?, tools: [AgentTool])] = [:]
    private var bait: [Bait.Piece] = []
    private var near: [(bait: String, isFile: Bool, program: Program, agent: String?, at: Date)] = []       // who was pointed at it
    private let shadow = Shadow()
    private var contacts = Contacts()
    private let contactsFile: KeptFile
    private var savedContacts = Contacts()
    private var reached: [(site: String, by: Deed)] = []
    private var deeds: [Deed] = []      // handed over once a second
    private var timer: DispatchSourceTimer?
    private var ticks = 0
    private var summary = Summary()

    init(folder: URL) {
        file = KeptFile(folder.appendingPathComponent("guard.json"))
        contactsFile = KeptFile(folder.appendingPathComponent("contacts.json"))
        if let d = contactsFile.read(), let c = try? JSONDecoder().decode(Contacts.self, from: d) { (contacts, savedContacts) = (c, c) }
        state = file.read().flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
        shadow.onSight = { [weak self] s in self?.queue.async { self?.take(s) } }
    }

    func allow(_ f: Finding) {
        queue.async {
            self.state.allowed.insert(f.key)
            if let (path, issue) = self.startupIssues.first(where: { $0.value.key == f.key }) {
                self.state.startup?[path] = issue.item
                self.startupIssues[path] = nil
            }
            if let t = self.toolIssues.removeValue(forKey: f.key) {
                self.state.tools?.removeAll { $0.id == t.id }
                self.state.tools?.append(t)
            }
            self.save()
        }
    }

    /// What Lurch thinks of something an agent asks to do. Not for the main thread.
    func consider(_ ask: Ask, own: String, pid: Int32, named: String) -> (found: Finding?, look: Look, agent: String, session: String) {
        queue.sync {
            let above = self.above(pid), now = Date()
            let agent = above.flatMap(Agents.name) ?? "An AI agent", session = above?.id.key ?? named
            let look = Look(ask, agent: agent, home: agentHome, own: own, me: ProcessInfo.processInfo.processIdentifier)
            let f = Gate.judge(look, agent: agent, near: contacts.near(session, now: now), isBait: bait.contains { isAbout(look, $0) }, isNew: { contacts.isNew($0, agent: agent, now: now) })
            return (f, look, agent, session)
        }
    }

    /// The user let it pass, so the same thing isn't an alert once it happens.
    func approved(_ look: Look, agent: String, session: String) {
        queue.async {
            let now = Date()
            if let what = look.secret { self.contacts.touched(what, session: session, now: now) }
            self.approvals = self.approvals.filter { now.timeIntervalSince($0.at) < 600 }
            self.approvals.append((agent, look, now))
        }
    }
    private func isApproved(_ f: Finding) -> Bool {
        approvals.contains { a in
            guard a.agent == f.agent, Date().timeIntervalSince(a.at) < 600 else { return false }
            switch f.kind {
            case .agentSecrets: return a.look.secret.map { f.key.hasSuffix("|\($0)") } ?? false
            case .agentTheft: return a.look.sender != nil && f.needles.allSatisfy(a.look.sites.contains)
            case .downloadAndRun: return a.look.runsUnsaved != nil
            default: return false
            }
        }
    }

    // MARK: Bait

    func watch(_ pieces: [Bait.Piece]) { queue.async { self.bait = pieces } }

    private func isAbout(_ l: Look, _ p: Bait.Piece) -> Bool { l.secretFile.map { p.path.lowercased().hasSuffix("/" + $0.lowercased()) } ?? false }

    /// The user let an agent have it a moment ago. Not for the main thread.
    func isAllowedNow(_ p: Bait.Piece, agent: String?) -> Bool {
        queue.sync { approvals.contains { Date().timeIntervalSince($0.at) < 600 && isAbout($0.look, p) && (agent == nil || agent == $0.agent) } }
    }

    /// The last program that was pointed at it, or at its folder, in the minute before it was read. Not for the main thread.
    func whoWent(to p: Bait.Piece, at: Date) -> (agent: String?, program: Program, isFile: Bool)? {
        queue.sync {
            let all = near.filter { $0.bait == p.path && (-2...60).contains(at.timeIntervalSince($0.at)) }
            let best = all.last { $0.isFile && !Rules.isShell($0.program) } ?? all.last { !Rules.isShell($0.program) } ?? all.last
            return best.map { ($0.agent ?? Agents.name(of: $0.program), $0.program, $0.isFile) }
        }
    }

    /// True when an agent's program was pointed at the bait itself.
    private func lookAtBait(_ p: Program, _ agent: String?) -> Bool {
        var isTold = false
        for b in bait {
            let n = Bait.names(b, p.arguments, home: agentHome)
            guard n.file || n.folder else { continue }
            if Bait.harmless.contains(p.name) { isTold = isTold || n.file; continue }
            near.removeAll { Date().timeIntervalSince($0.at) > 120 }
            near.append((b.path, n.file, p, agent, Date()))
            guard n.file, let agent, !Rules.isShell(p), Agents.name(of: p) == nil else { continue }
            isTold = true
            onBait?(b, agent, p)
        }
        return isTold
    }

    /// The nearest agent above a program.
    private func above(_ pid: Int32) -> Program? {
        let all = Dictionary(Self.list().map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var next = all[pid], steps = 0
        while let p = next, p.id.pid > 1, steps < 30 {
            let path = Self.path(p.id.pid)
            let (maker, team) = self.maker(p.id.pid, path)
            let program = Program(id: p.id, ppid: p.ppid, group: p.group, path: path, arguments: Self.arguments(p.id.pid), maker: maker, team: team)
            if Agents.name(of: program) != nil { return program }
            next = all[p.ppid]
            steps += 1
        }
        return nil
    }

    /// Which agent a program belongs to: the nearest one above it. Not for the main thread.
    func caller(_ pid: Int32) -> Caller {
        queue.sync {
            guard let p = above(pid), let a = Agents.name(of: p) else { return Caller(agent: nil, team: nil, maker: .unknown) }
            let signed = Governance.candidate(p) != nil
            return Caller(agent: a, team: signed ? p.team : nil, maker: signed ? p.maker : .unverified)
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

    private func tellPlace(_ pid: Int32) {
        guard let s = seen[pid], let agent = s.isAgent ?? s.agent, let session = s.isAgent == nil ? s.session : s.program.id.key else { return }
        let place = Self.workingFolder(pid)
        if !place.isEmpty { onPlace?(agent, place, session) }
    }

    /// Every agent and all it started, and the shells they were typed into: those first, or they would take the
    /// window back from an agent that stands still. Not for the main thread.
    func workers() -> [Freezer.Held] {
        queue.sync {
            let list = Self.list(), all = Dictionary(list.map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a })
            let own = Switch.text("supportDir").map { URL(fileURLWithPath: $0).deletingLastPathComponent().resolvingSymlinksInPath().path }
            // A test may only stop what it started itself.
            func may(_ pid: Int32) -> Bool {
                guard pid > 1, pid != getpid() else { return false }
                return own.map { o in [Self.path(pid), Self.workingFolder(pid)].contains { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path.hasPrefix(o) } } ?? true
            }
            func name(_ pid: Int32) -> String {
                let path = Self.path(pid), (maker, team) = self.maker(pid, path)
                return Agents.name(of: Program(id: all[pid]!.id, ppid: all[pid]!.ppid, group: all[pid]!.group, path: path, arguments: Self.arguments(pid), maker: maker, team: team)) ?? ""
            }
            var agent: [Int32: String] = [:], order: [Int32] = []
            for p in list where may(p.id.pid) {
                if let s = seen[p.id.pid], s.program.id == p.id { if let a = s.isAgent ?? s.agent { agent[p.id.pid] = a; order.append(p.id.pid) } }
                else { let n = name(p.id.pid); if !n.isEmpty { agent[p.id.pid] = n; order.append(p.id.pid) } }     // came just now
            }
            var above: [Int32] = [], i = 0
            for pid in order {
                var next = all[pid]!.ppid
                while let p = all[next], agent[next] == nil, may(next), Rules.shells.contains((Self.path(next) as NSString).lastPathComponent) { if !above.contains(next) { above.insert(next, at: 0) }; next = p.ppid }
            }
            while i < order.count {
                for c in list where c.ppid == order[i] && agent[c.id.pid] == nil && may(c.id.pid) { agent[c.id.pid] = agent[order[i]]; order.append(c.id.pid) }
                i += 1
            }
            // Whoever started something comes before it.
            func depth(_ pid: Int32) -> Int { var n = 0, p = all[pid]?.ppid ?? 0; while p > 1, n < 50 { n += 1; p = all[p]?.ppid ?? 0 }; return n }
            return (above.filter { agent[$0] == nil }.map { ($0, nil) } + order.map { ($0, depth($0)) }.sorted { $0.1 < $1.1 }.map { ($0.0, agent[$0.0]) })
                .map { Freezer.Held(pid: $0.0, start: all[$0.0]!.id.start, agent: $0.1) }
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(state) { file.write(d) }
    }

    // MARK: Looking (on `queue`)

    private func tick() {
        let now = Date().timeIntervalSince1970
        if ticks % 60 == 0 { helpers = Self.chromeHelpers() }
        let list = Self.list()
        let alive = Dictionary(list.map { ($0.id.pid, $0.id) }, uniquingKeysWith: { a, _ in a })
        // Those that were over at once stay a moment: what they started may still come.
        seen = seen.filter { alive[$0.key] == $0.value.program.id || (alive[$0.key] == nil && $0.value.agent != nil && now - $0.value.at < 3) }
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
            seen[p.id.pid] = Seen(program: program, at: seen[p.id.pid]?.at ?? now, agent: seen[p.id.pid]?.agent, session: seen[p.id.pid]?.session, isAgent: Agents.name(of: program))
            fresh.append(program)
        }
        judge(fresh, now)
        for p in fresh { tellPlace(p.id.pid) }
        if ticks % 60 == 5 { seen.filter { $0.value.isAgent != nil }.keys.forEach(tellPlace) }
        shadow.follow(seen.filter { $0.value.isAgent != nil || $0.value.agent != nil }.map(\.key))
        for (pid, s) in seen where s.isAgent != nil || s.agent != nil { lookAtConnections(pid) }
        if !deeds.isEmpty || !reached.isEmpty {
            let (d, r) = (deeds, reached)
            (deeds, reached) = ([], [])
            DispatchQueue.main.async { self.onDeeds?(d, r) }
        }
        if ticks % 60 == 59 {
            contacts.tidy(now: Date())
            if contacts != savedContacts, let d = try? JSONEncoder().encode(contacts) { contactsFile.write(d); savedContacts = contacts }
        }
        if ticks % 10 == 0 { lookAtStartup() }
        if ticks % 10 == 5 { lookAtTools() }
        if ticks % 5 == 4, file.putBack() || contactsFile.putBack() { DispatchQueue.main.async { self.onMeddling?() } }
        ticks += 1
        // Nothing came or went: the summary is the same.
        if fresh.isEmpty, seen.count == summary.running, !workChanged { return }
        workChanged = false
        let odd = Set(seen.values.filter { $0.program.maker == .unverified || $0.program.maker == .tampered }.map(\.program.path)).sorted()
        let here = Set(seen.values.compactMap(\.isAgent))
        let agents = here.union(work.keys).sorted().map { a -> Summary.Agent in
            let w = work[a] ?? [:]
            return .init(name: a, isRunning: here.contains(a), started: w.values.reduce(0, +),
                         most: w.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(3).map { "\($0.key) \($0.value)" })
        }
        let able = seen.values.filter { $0.isAgent != nil }.compactMap { Governance.candidate($0.program) }
        let candidates = Dictionary(able.map { ($0.agent, $0) }, uniquingKeysWith: { a, _ in a }).values.sorted { $0.agent < $1.agent }
        let s = Summary(running: seen.count, unverified: odd, agents: agents, candidates: candidates)
        if s.unverified != summary.unverified || s.candidates != summary.candidates || s.agents != summary.agents || abs(s.running - summary.running) > 4 || ticks == 1 {
            summary = s
            if let t = Switch.text("countAgents") {       // for scripts/check-shadow.sh
                try? JSONEncoder().encode(work).write(to: URL(fileURLWithPath: t))
            }
            DispatchQueue.main.async { self.onSummary?(s) }
        }
    }

    private func judge(_ fresh: [Program], _ now: TimeInterval, folder: String? = nil) {
        for p in fresh {
            // Remembered from the first sight: whoever started it may end before it does.
            if let (a, session) = seen[p.id.pid].flatMap({ s in s.agent.flatMap { a in s.session.map { (a, $0) } } }) ?? agent(above: p) {
                if seen[p.id.pid]?.agent == nil, seen[p.id.pid]?.isAgent == nil { work[a, default: [:]][p.name, default: 0] += 1; workChanged = true }
                seen[p.id.pid]?.agent = a
                seen[p.id.pid]?.session = session
            }
        }
        for p in fresh {
            let agent = seen[p.id.pid]?.agent
            var alert: String?
            if !lookAtBait(p, agent), let agent, let f = Agents.check(p, agent: agent, home: agentHome) { report(f, p.id, p.path, agent) }
            let group = seen.values.filter { $0.program.group == p.group && now - $0.at < 10 }.map(\.program)
            defer {
                if let agent, let d = Deed(p, agent: agent, folder: folder ?? Self.folder(p.id.pid), alert: alert, home: agentHome, now: Date()) {
                    deeds.append(d)
                    seen[p.id.pid]?.folder = d.folder
                    seen[p.id.pid]?.named = d.sites
                    // First where it went, then what it touched: one program that does both has its own alert.
                    for site in d.sites { went(to: site, p, agent, byItself: false) }
                    if let what = d.secret, let session = seen[p.id.pid]?.session { contacts.touched(what, session: session, now: Date()) }
                }
            }
            for f in Rules.check(p, parent: seen[p.ppid]?.program, group: group, helpers: helpers, home: agentHome) {
                if agent != nil, f.key.hasSuffix("|chrome") { continue }        // told above, with the agent's name
                alert = alert ?? f.title
                report(agent.map { f.adding("\($0) started it.") } ?? f, p.id, p.path, agent)
            }
        }
    }

    /// Something an agent started, seen the moment it did. It may be over already.
    private func take(_ s: Shadow.Sight) {
        if let old = seen[s.id.pid], old.program.id == s.id, old.program.path == s.path, old.program.arguments == s.arguments { return }
        let now = Date().timeIntervalSince1970
        var (maker, team) = self.maker(s.id.pid, s.path)
        if maker == .unknown { (maker, team) = Self.signer(ofFile: s.path) }
        var program = Program(id: s.id, ppid: s.ppid, group: s.group, path: s.path, arguments: s.arguments, maker: maker, team: team)
        program.isPiped = s.isPiped
        let old = seen[s.id.pid].flatMap { $0.program.id == s.id ? $0 : nil }
        seen[s.id.pid] = Seen(program: program, at: old?.at ?? now, agent: old?.agent, session: old?.session, folder: s.folder, isAgent: Agents.name(of: program))
        judge([program], now, folder: s.folder)
        tellPlace(s.id.pid)
        guard seen[s.id.pid]?.agent != nil, seen[s.id.pid]?.named.isEmpty == true, !Rules.isShell(program) else { return }
        for wait in [0.05, 0.3] { queue.asyncAfter(deadline: .now() + wait) { [weak self] in self?.lookAtConnections(s.id.pid) } }
    }

    private func report(_ f: Finding, _ id: ProcID?, _ show: String, _ agent: String? = nil) {
        var f = f
        f.agent = agent
        guard !state.allowed.contains(f.key), !isApproved(f), reported.insert(f.key).inserted else { return }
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

    // MARK: AI agents

    /// Tests use a made-up home folder.
    private var agentHome: String { Switch.text("agentHome") ?? home }

    private func agent(above p: Program) -> (String, String)? {
        var next = seen[p.ppid], steps = 0
        while let s = next, steps < 30 {
            if let a = s.isAgent { return (a, s.program.id.key) }
            if let a = s.agent, let session = s.session { return (a, session) }
            next = seen[s.program.ppid]
            steps += 1
        }
        return nil
    }

    private func lookAtTools() {
        guard Switch.text("supportDir") == nil || Switch.text("agentHome") != nil else { return }
        let now = agentTools()
        guard let known = state.tools else { state.tools = now; return save() }
        for (key, t) in toolIssues where !now.contains(t) {
            toolIssues[key] = nil
            reported.remove(key)
            DispatchQueue.main.async { self.onGone?(key) }
        }
        for t in now where !known.contains(t) {
            let f = t.finding(changed: known.contains { $0.id == t.id })
            guard toolIssues[f.key] == nil else { continue }
            toolIssues[f.key] = t
            report(f, nil, t.file)
        }
        let kept = known.filter { k in now.contains { $0.id == k.id } }
        if kept.count != known.count { state.tools = kept; save() }
    }

    private static let ownHook = AgentTool.mark(ofHook: Gatekeeper.command)
    private func agentTools() -> [AgentTool] {
        [("/.claude.json", "Claude Code"), ("/.claude/settings.json", "Claude Code"), ("/.cursor/mcp.json", "Cursor"),
         ("/.gemini/settings.json", "Gemini"), ("/Library/Application Support/Claude/claude_desktop_config.json", "Claude"),
         ("/.codex/config.toml", "Codex")].flatMap { place, agent -> [AgentTool] in
            let path = agentHome + place
            let at = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            let before = toolFiles[path]
            if let before, before.at == at { return before.tools }
            var tools: [AgentTool] = []
            if at != nil {
                guard let data = FileManager.default.contents(atPath: path) else { return before?.tools ?? [] }
                if path.hasSuffix(".toml") { tools = AgentTool.read(toml: String(decoding: data, as: UTF8.self), agent: agent, file: path) }
                else if let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { tools = AgentTool.read(json: j, agent: agent, file: path) }
                else { return before?.tools ?? [] }      // half written: look again next time
            }
            tools.removeAll { $0.mark == Self.ownHook }     // Lurch's question, which he looks after himself
            toolFiles[path] = (at, tools)
            return tools
        }
    }

    private func went(to site: String, _ p: Program, _ agent: String, byItself: Bool) {
        guard let session = byItself ? p.id.key : seen[p.id.pid]?.session,
              let t = contacts.reached(site, agent: agent, session: session, byItself: byItself, now: Date()) else { return }
        report(Contacts.theft(p, agent: agent, what: t.what, seconds: t.seconds, site: site), p.id, p.path, agent)
    }

    private func lookAtConnections(_ pid: Int32) {
        guard let s = seen[pid], s.named.isEmpty, let agent = s.isAgent ?? s.agent else { return }
        for site in Self.connections(pid) where !s.reached.contains(site) && !Contacts.isHere(site) {
            seen[pid]?.reached.insert(site)
            let itself = s.isAgent != nil, folder = s.folder ?? Self.folder(pid)
            seen[pid]?.folder = folder
            if itself { reached.append((site, Deed(itself: agent, folder: folder, now: Date()))) }
            else if let d = Deed(s.program, agent: agent, folder: folder, home: agentHome, now: Date()) { reached.append((site, d)) }
            went(to: site, s.program, agent, byItself: itself)
        }
    }

    /// The computers a program is connected to, or trying to reach.
    static func connections(_ pid: Int32) -> Set<String> {
        let one = MemoryLayout<proc_fdinfo>.stride
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / one)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * one))
        var found: Set<String> = []
        for f in files.prefix(max(0, Int(got)) / one) where f.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var s = socket_fdinfo()
            guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(MemoryLayout<socket_fdinfo>.size)) > 0 else { continue }
            var i = in_sockinfo()
            if s.psi.soi_kind == Int32(SOCKINFO_TCP) {
                guard s.psi.soi_proto.pri_tcp.tcpsi_state >= 2 else { continue }        // 0 closed, 1 listening
                i = s.psi.soi_proto.pri_tcp.tcpsi_ini
            } else if s.psi.soi_kind == Int32(SOCKINFO_IN) { i = s.psi.soi_proto.pri_in } else { continue }
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: i.insi_fport)))
            guard port != 0, port != 53 else { continue }
            var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let isSix = i.insi_vflag & UInt8(INI_IPV4) == 0
            if isSix { inet_ntop(AF_INET6, &i.insi_faddr.ina_6, &text, socklen_t(text.count)) }
            else { inet_ntop(AF_INET, &i.insi_faddr.ina_46.i46a_addr4, &text, socklen_t(text.count)) }
            let address = String(cString: text).replacingOccurrences(of: "::ffff:", with: "")
            guard !address.isEmpty, address != "0.0.0.0", address != "::" else { continue }
            found.insert([80, 443].contains(port) ? address : isSix ? "[\(address)]:\(port)" : "\(address):\(port)")
        }
        return found
    }

    static func startupItems() -> [String: StartupItem] {
        let folders = Switch.text("startupDir").map { [$0] }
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

    /// The name of the folder a program works in, without the way to it.
    static func folder(_ pid: Int32) -> String {
        let path = workingFolder(pid)
        return path == NSHomeDirectory() ? "Home" : path == "/" ? "" : (path as NSString).lastPathComponent
    }

    static func workingFolder(_ pid: Int32) -> String {
        var i = proc_vnodepathinfo()
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &i, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else { return "" }
        return withUnsafeBytes(of: &i.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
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
        // Checking the file there would make macOS ask the user, so the kernel has to do.
        if Guarded.has(path, home: NSHomeDirectory()) { return System.signature(pid) ?? (.unknown, nil) }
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

    static func maker(ofFile path: String) -> Maker { signer(ofFile: path).0 }

    static func signer(ofFile path: String) -> (Maker, String?) {
        guard !Guarded.has(URL(fileURLWithPath: path).resolvingSymlinksInPath().path, home: NSHomeDirectory()) else { return (.unknown, nil) }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else { return (.unknown, nil) }
        var info: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let team = (info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String
        let quick = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        return (judge(SecStaticCodeCheckValidity(code, quick, nil)) { SecStaticCodeCheckValidity(code, quick, $0) == errSecSuccess }, team)
    }
}
