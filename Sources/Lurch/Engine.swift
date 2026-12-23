import AppKit
import LurchCore
import Combine

struct Issue: Identifiable {
    let id: String
    let alert: Alert
    let proc: ProcID?
    let appPath: String?
    let name: String
}

/// Watches the Mac and carries out what the user picks. Published values change on the main thread.
final class Engine: ObservableObject {
    @Published private(set) var issues: [Issue] = []
    @Published private(set) var busiest: (name: String, percent: Double)?
    @Published private(set) var biggest: (name: String, bytes: Double)?
    @Published private(set) var swap = 0.0
    @Published private(set) var worst: [(name: String, count: Int)] = []
    @Published private(set) var message: String?
    @Published private(set) var working = false
    @Published private(set) var chromeIsOpen = false

    var onIssue: ((Issue) -> Void)?
    var onOver: ((String) -> Void)?

    let folder: URL
    private let queue = DispatchQueue(label: "watch")
    private let cpu: CPUWatch
    private let memory: MemoryWatch
    private let history: History
    private var timer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var previous: [ProcID: Double] = [:]
    private var previousAt = 0.0
    private var restartCheckedAt = 0.0
    private let settle: Double

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["every": 30.0, "window": 180.0, "cpuLimit": 50.0, "appShare": 0.5,
                              "settle": 600.0, "dailyRestart": false, "notify": true])
        var rules = CPUWatch.Rules()
        rules.every = max(1, d.double(forKey: "every"))
        rules.window = d.double(forKey: "window")
        rules.limit = d.double(forKey: "cpuLimit")
        cpu = CPUWatch(rules: rules)
        var mem = MemoryWatch.Rules(ram: System.ram)
        mem.appShare = d.double(forKey: "appShare")
        memory = MemoryWatch(rules: mem)
        settle = d.double(forKey: "settle")
        folder = d.string(forKey: "supportDir").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lurch")
        history = History(file: folder.appendingPathComponent("history.jsonl"))
        worst = history.worst()
    }

    func start() {
        // Without this macOS slows our timer down, and gaps look like sleep.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Watching for busy apps")
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: cpu.rules.every, leeway: .seconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    // MARK: Watching (on `queue`)

    private func tick() {
        let now = Date().timeIntervalSince1970
        let procs = System.processes()
        guard !procs.isEmpty else { return }
        let chrome = Chrome.running(procs)
        let byPid = Dictionary(procs.map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a })

        for e in cpu.step(now: now, procs: procs, excuse: { self.isSettling($0, byPid, now) || self.isOffLimits($0, chrome) }) {
            switch e {
            case .started(let x), .reminder(let x): raise(x, now: now, chrome: chrome)
            case .ended(let x):
                over("cpu-\(x.proc.id.pid)-\(x.proc.id.start)")
            }
        }

        var apps: [String: Double] = [:]
        for p in procs { apps[p.appPath ?? p.path, default: 0] += System.footprint(p.id.pid) }
        let swapUsed = System.swapUsed
        for e in memory.step(now: now, apps: apps, swapUsed: swapUsed) {
            switch e {
            case .started(let x), .grew(let x): raise(x, chrome: chrome)
            case .ended(let x): over("memory-\(x.app)")
            }
        }
        show(procs, apps, swapUsed, chrome != nil, now)
        if let chrome, UserDefaults.standard.bool(forKey: "dailyRestart"), now - restartCheckedAt > 600 {
            restartCheckedAt = now
            if RestartPolicy().reasonNot(chrome.facts) == nil { restart(chrome, inBackground: true) }
        }
    }

    /// In a test, only the throwaway Chrome may be touched.
    private func isOffLimits(_ p: Proc, _ chrome: Chrome?) -> Bool {
        guard Chrome.testFolder != nil, Chrome.isChrome(p) else { return false }
        return chrome?.main.id.pid != p.ppid && chrome?.main.id.pid != p.id.pid
    }

    /// Chrome loading all its tabs again is work, not a fault.
    private func isSettling(_ p: Proc, _ byPid: [Int32: Proc], _ now: Double) -> Bool {
        guard Chrome.isChrome(p) else { return false }
        let main = byPid[p.ppid].flatMap { Chrome.isChrome($0) ? $0 : nil } ?? p
        return main.id.startDate.map { now - $0.timeIntervalSince1970 < settle } ?? false
    }

    private func culprit(appPath: String?) -> Culprit {
        guard let appPath, !appPath.hasPrefix("/System/") else { return .system }
        return .app
    }

    private func raise(_ e: CPUWatch.Episode, now: Double, chrome: Chrome?) {
        let p = e.proc
        let isChrome = Chrome.isChrome(p)
        let who = isChrome ? Chrome.culprit(p) : culprit(appPath: p.appPath)
        let mine = chrome.map { $0.main.id.pid == p.id.pid || $0.main.id.pid == p.ppid } ?? false
        let a = Alert.cpu(name: p.name, pid: p.id.pid, percent: e.percent,
                          minutes: Int(((now - e.since) / 60).rounded()), culprit: who, canRestartChrome: mine)
        post(Issue(id: "cpu-\(p.id.pid)-\(p.id.start)", alert: a, proc: p.id, appPath: p.appPath, name: p.name),
             kind: "cpu", detail: "\(Int(e.percent))% of a core")
    }

    private func raise(_ e: MemoryWatch.Episode, chrome: Chrome?) {
        let isChrome = e.app.hasSuffix("/Google Chrome.app")
        let name = Proc.name(of: e.app)
        let isApp = e.app.hasSuffix(".app")
        let a = Alert.memory(name: name, bytes: e.bytes, ram: System.ram, swapIsFull: e.swapIsFull,
                             culprit: isChrome ? .chromeOther("Chrome") : culprit(appPath: isApp ? e.app : nil),
                             canRestartChrome: chrome != nil)
        post(Issue(id: "memory-\(e.app)", alert: a, proc: nil, appPath: isApp ? e.app : nil, name: name),
             kind: "memory", detail: Alert.gb(e.bytes))
    }

    private func post(_ issue: Issue, kind: String, detail: String) {
        history.add(.init(date: Date(), kind: kind, name: issue.name, detail: detail))
        let worst = history.worst()
        DispatchQueue.main.async {
            self.issues.removeAll { $0.id == issue.id }
            self.issues.insert(issue, at: 0)
            self.worst = worst
            self.onIssue?(issue)
        }
    }

    private func over(_ id: String) {
        DispatchQueue.main.async {
            self.issues.removeAll { $0.id == id }
            self.onOver?(id)
        }
    }

    private func show(_ procs: [Proc], _ apps: [String: Double], _ swapUsed: Double, _ chromeOpen: Bool, _ now: Double) {
        var byApp: [String: Double] = [:]
        let span = now - previousAt
        for p in procs {
            if let before = previous[p.id] { byApp[p.name, default: 0] += max(0, p.cpu - before) / span * 100 }
        }
        previous = Dictionary(procs.map { ($0.id, $0.cpu) }, uniquingKeysWith: { a, _ in a })
        previousAt = now
        let top = byApp.max { $0.value < $1.value }
        let big = apps.max { $0.value < $1.value }
        DispatchQueue.main.async {
            if let top { self.busiest = (top.key, top.value) }
            self.biggest = big.map { (Proc.name(of: $0.key), $0.value) }
            self.swap = swapUsed
            self.chromeIsOpen = chromeOpen
        }
    }

    // MARK: Acting

    func perform(_ action: Action, issueID: String) {
        guard let issue = issues.first(where: { $0.id == issueID }) else {
            if action != .ignore { message = "That had already calmed down." }
            return
        }
        switch action {
        case .ignore:
            queue.async { if let p = issue.proc { self.cpu.ignore(p) } }
            finish(issue, action, nil)
        case .activityMonitor:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .stopTab:
            guard let p = issue.proc else { return }
            queue.async {
                let said = Chrome.stopTab(p)
                DispatchQueue.main.async { self.finish(issue, action, said) }
            }
        case .quitApp:
            let running = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == issue.appPath }
            let asked = running.filter { $0.terminate() }       // a normal quit: it can ask to save
            finish(issue, action, asked.isEmpty ? "\(issue.name) could not be asked to quit."
                : "Asked \(issue.name) to quit.")
        case .restartChrome:
            restartChrome()
        }
    }

    func restartChrome() {
        queue.async {
            if let c = Chrome.running(System.processes()) { self.restart(c, inBackground: false) }
        }
    }

    private func restart(_ chrome: Chrome, inBackground: Bool) {
        DispatchQueue.main.sync { working = true; message = "Restarting Chrome…" }
        let awake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Restarting Chrome")
        let said = chrome.restart(inBackground: inBackground, spareCopy: folder.appendingPathComponent("last-chrome-session"))
        ProcessInfo.processInfo.endActivity(awake)
        history.add(.init(date: Date(), kind: "restart", name: "Google Chrome", detail: said))
        DispatchQueue.main.async { self.working = false; self.message = said }
    }

    private func finish(_ issue: Issue, _ action: Action, _ said: String?) {
        issues.removeAll { $0.id == issue.id }
        onOver?(issue.id)
        if let said { message = said }
        queue.async {
            self.history.add(.init(date: Date(), kind: "action", name: issue.name, detail: said ?? action.rawValue))
        }
    }

    func clearMessage() { if !working { message = nil } }
}
