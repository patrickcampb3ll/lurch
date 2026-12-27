import AppKit
import LurchCore
import Combine

struct Issue: Identifiable {
    let id: String
    let alert: Alert
    let proc: ProcID?
    let appPath: String?
    let name: String
    var finding: Finding?
    var show: String?
}

/// Watches the Mac and carries out what the user picks. Published values change on the main thread.
final class Engine: ObservableObject {
    @Published private(set) var issues: [Issue] = []
    @Published private(set) var busiest: (name: String, percent: Double)?
    @Published private(set) var biggest: (name: String, bytes: Double)?
    @Published private(set) var swap = 0.0
    @Published private(set) var uptime = 0.0
    @Published private(set) var worst: [(name: String, count: Int)] = []
    @Published private(set) var message: String?
    @Published private(set) var working = false
    @Published private(set) var chromeIsOpen = false
    @Published private(set) var deeds: [History.Entry] = []     // what he did on his own lately
    @Published private(set) var settled: [String: Finding] = [:]    // stopped by himself, and can be allowed from now on
    @Published private(set) var obstacle: String?
    @Published private(set) var power: BatteryWatch.Reading?
    @Published private(set) var programs = Sentry.Summary()
    @Published private(set) var audit = Auditor.Summary()

    var onIssue: ((Issue) -> Void)?
    var onOver: ((String) -> Void)?
    var onDeed: ((String) -> Void)?

    let folder: URL
    private let sentry: Sentry
    private let auditor: Auditor
    private let door = Door()
    let office: Office
    let chronicle: Chronicle
    let gate: Gatekeeper
    let freezer: Freezer
    let keeper: Keeper
    let baiter: Baiter
    let inspector: Inspector
    let guide = GuideWindow()
    private let updater: Updater
    private let scout: Scout
    var onWish: ((String, String, Issue) -> Void)?
    private let queue = DispatchQueue(label: "watch")
    private let cpu: CPUWatch
    private let memory: MemoryWatch
    private let history: History
    private var timer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var previous: [ProcID: Double] = [:]
    private var previousAt = 0.0
    private var restartTriedAt = 0.0
    private let settle: Double
    private let battery: BatteryWatch
    private var memo: Memo
    private let memoFile: URL
    private var tabPolicy = TabPolicy()
    private var restartPolicy = RestartPolicy()
    private var advisesRestart = false      // on `queue`
    private var tabs: Set<ProcID> = []      // busy processes known to be Chrome tabs

    /// A run with its own folder is a test: without a throwaway Chrome it may only look.
    private static let mayAct = Chrome.testFolder != nil
        || (Switch.text("supportDir") == nil && Switch.text("renderPanel") == nil)
    private var onHisOwn: Bool { Self.mayAct && UserDefaults.standard.bool(forKey: "onHisOwn") }

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["every": 30.0, "window": 180.0, "cpuLimit": 50.0, "appShare": 0.5,
                              "settle": 600.0, "onHisOwn": d.bool(forKey: "dailyRestart"), "notify": true, "online": true, "trail": true, "scams": true])     // dailyRestart: 0.1
        var rules = CPUWatch.Rules()
        rules.every = max(1, d.double(forKey: "every"))
        rules.window = d.double(forKey: "window")
        rules.limit = d.double(forKey: "cpuLimit")
        cpu = CPUWatch(rules: rules)
        var mem = MemoryWatch.Rules(ram: System.ram)
        mem.appShare = d.double(forKey: "appShare")
        battery = BatteryWatch(maxGap: rules.every * 3)
        if Chrome.testFolder != nil, Switch.isOn("testFast") {       // so a check takes seconds, not hours
            tabPolicy.stopAfter = 14
            tabPolicy.awayFor = 5
            restartPolicy.openFor = 30
            restartPolicy.awayFor = 5
        }
        settle = d.double(forKey: "settle")
        folder = Switch.text("supportDir").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lurch")
        sentry = Sentry(folder: folder)
        auditor = Auditor(folder: folder)
        scout = Scout(folder: folder)
        gate = Gatekeeper(folder: folder, sentry: sentry)
        office = Office(folder: folder)
        freezer = Freezer(folder: folder, sentry: sentry)
        keeper = Keeper(folder: folder, home: Gatekeeper.home, freezer: freezer)
        baiter = Baiter(folder: folder, sentry: sentry)
        inspector = Inspector(baiter: baiter)
        updater = Updater(folder: folder)
        chronicle = Chronicle(folder: folder)
        history = History(file: folder.appendingPathComponent("history.jsonl"))
        memoFile = folder.appendingPathComponent("memo.json")
        memo = Memo.load(memoFile)
        memory = MemoryWatch(rules: mem, told: memo.told)
        worst = history.worst()
        deeds = lately()
    }

    func start() {
        // Without this macOS slows our timer down, and gaps look like sleep.
        if let v = UserDefaults.standard.string(forKey: "updatedTo"), Switch.text("supportDir") == nil {
            UserDefaults.standard.removeObject(forKey: "updatedTo")
            if v == Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String { queue.async { self.deed("I'm version \(v) now.", name: "Lurch") } }
        }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Watching for busy apps")
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: cpu.rules.every, leeway: .seconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
        sentry.onSummary = { [weak self] in self?.programs = $0 }
        // Through `queue`, like the findings, so that one can't overtake the other.
        let gone: (String) -> Void = { [weak self] key in self?.queue.async { self?.over(key) } }
        sentry.onGone = gone
        auditor.onGone = gone
        auditor.onSummary = { [weak self] in self?.audit = $0 }
        auditor.onFinding = { [weak self] f, news in
            // The history keeps no addresses.
            let issue = Issue(id: f.key, alert: .security(f), proc: nil, appPath: nil,
                              name: f.kind.isAboutTheNetwork ? "Network" : f.program, finding: f)
            self?.queue.async { self?.post(issue, kind: "security", detail: f.title, news: news) }
        }
        auditor.start()
        scout.onGone = gone
        scout.onMeddling = { [weak self] in self?.meddled() }
        scout.onFinding = { [weak self] f, news in
            guard let self else { return }
            if UserDefaults.standard.bool(forKey: "onHisOwn"), Autonomy.answer(to: f) == .stop, scout.clear(f) {
                let text = Autonomy.said(f)
                settled[text] = f
                return queue.async { self.deed(text, name: "Clipboard", tell: true) }
            }
            // No address goes into the history: only the title.
            let issue = Issue(id: f.key, alert: .security(f), proc: nil, appPath: f.kind == .fakeWarning ? "/Applications/Google Chrome.app" : nil, name: f.program, finding: f)
            queue.async { self.post(issue, kind: "security", detail: f.title, news: news) }
        }
        scout.start()
        sentry.onDeeds = { [weak self] in self?.chronicle.add($0, $1) }
        sentry.onPlace = { [weak self] in self?.keeper.isAtWork($0, in: $1, session: $2) }
        sentry.onMeddling = { [weak self] in self?.meddled() }
        auditor.onMeddling = { [weak self] in self?.meddled() }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let was = office.logIsIntact
            office.check()
            let changed = chronicle.putBack()
            keeper.check { [weak self] in self?.meddled() }
            chronicle.save()
            gate.check()
            if office.putBack() || gate.putBack() || changed || (was && !office.logIsIntact) { meddled() }
        }
        door.open { [weak self] words, pid in
            guard let self else { return ["error": "Lurch is closing."] }
            let who = sentry.caller(pid)        // before the main thread: this can take a moment
            return DispatchQueue.main.sync { self.answer(words, from: who) }
        } gate: { [weak self] ask, pid in self?.gate.answer(ask, pid: pid) ?? [:] }
        let raise: (Finding) -> Void = { [weak self] f in
            let issue = Issue(id: f.key, alert: .security(f), proc: nil, appPath: nil, name: f.agent ?? "AI agent", finding: f)
            self?.queue.async { self?.post(issue, kind: "security", detail: f.title, news: true) }
        }
        gate.onHold = raise
        gate.onRefused = { [weak self] f in self?.queue.async { self?.deed(Autonomy.said(f), name: f.agent ?? "AI agent", tell: true) } }
        gate.onMissing = raise
        gate.onOver = gone
        let found: (Finding, ProcID?, String) -> Void = { [weak self] f, id, show in
            guard let self else { return }
            guard let agent = f.agent, f.isAnAgentsDoing, UserDefaults.standard.bool(forKey: "trail"), Gatekeeper.mayTouchAgents else { return report(f, id, show) }
            DispatchQueue.global(qos: .utility).async {
                // Which session it was isn't certain here, so a guess is only made when there is just one.
                let all = Trail.sessions(of: agent, home: Gatekeeper.home).prefix(4).compactMap { Trail.read($0, home: Gatekeeper.home) }
                let cause = all.lazy.compactMap { $0.cause(f.needles, now: Date(), guess: all.count == 1) }.first
                self.report(cause.map(f.adding) ?? f, id, show)
            }
        }
        sentry.onFinding = found
        baiter.onFinding = { found($0, nil, $0.program) }
        baiter.onMeddling = { [weak self] in self?.meddled() }
        sentry.start()
        baiter.start()
    }

    private func report(_ f: Finding, _ id: ProcID?, _ show: String) {
        let issue = Issue(id: f.key, alert: .security(f), proc: id, appPath: nil,
                          name: f.kind == .agentTool ? "AI agent" : (f.program as NSString).lastPathComponent, finding: f, show: show)
        let ring = { self.queue.async { self.post(issue, kind: "security", detail: f.title, news: true) } }
        // A test may only stop what it started itself.
        let isOurs = Switch.text("supportDir").map { show.contains(($0 as NSString).deletingLastPathComponent) } ?? true
        guard UserDefaults.standard.bool(forKey: "onHisOwn"), isOurs else { return ring() }
        switch Autonomy.answer(to: f) {
        case .ring: ring()
        case .note:
            queue.async {
                if f.kind == .startup { self.sentry.allow(f); self.deed(Autonomy.said(f), name: issue.name) }
                else { self.history.add(.init(date: Date(), kind: "noted", name: issue.name, detail: f.title)) }
            }
        case .stop:
            guard let id else { return ring() }
            sentry.stop(id, name: issue.name) { said in
                guard said.hasPrefix("Stopped") else { return ring() }     // it couldn't be stopped, or was gone already
                let text = Autonomy.said(f), isNews = self.settled[text] == nil
                self.settled[text] = f
                self.queue.async { self.deed(text, name: issue.name, tell: isNews) }
            }
        }
    }

    /// He stopped something that was fine.
    func allowNextTime(_ f: Finding, _ text: String) {
        allow(f)
        settled[text] = nil
        message = "I won't stop that again. Start it once more."
    }

    private func answer(_ words: [String], from who: Caller) -> [String: Any] {
        office.deeds = words.first == "timeline" ? chronicle.timeline.deeds : []
        return office.answer(words, from: who, open: issues.compactMap(\.finding), act: { f, a in
            self.perform(f.kind == .update ? .ignore : a, issueID: f.key)
        }, asked: { f, w in
            guard let i = self.issues.first(where: { $0.id == f.key }) else { return }
            self.onWish?("\(w.who) wants to \(w.action == .allow ? "allow" : "stop") something", "\(f.title). “\(w.why)”", i)
        })
    }

    private func meddled() {
        let f = Finding(kind: .memory, program: "Lurch", title: "Something wrote in Lurch's own files",
                        body: "It could have made him keep quiet about something, or hidden what an agent decided. What he remembers is back as it was.",
                        advice: "No other program should do this. If an AI agent is at work, look at what it has been doing.", key: "memory|\(Int(Date().timeIntervalSince1970))")
        issues.removeAll { $0.finding?.kind == .memory }
        queue.async { self.post(Issue(id: f.key, alert: .security(f), proc: nil, appPath: nil, name: "Lurch", finding: f), kind: "security", detail: f.title, news: true) }
    }

    func stop() {
        chronicle.save()
        freezer.thawNow()
        queue.sync {
            timer?.cancel()
            memo.save(memoFile)
        }
    }

    private func lately() -> [History.Entry] {
        history.entries.filter { $0.kind == "auto" && Date().timeIntervalSince($0.date) < 86400 }.suffix(3).reversed()
    }

    // MARK: Watching (on `queue`)

    private func tick() {
        let now = Date().timeIntervalSince1970
        let procs = System.processes()
        guard !procs.isEmpty else { return }
        let chrome = Chrome.running(procs)
        let byPid = Dictionary(procs.map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a })

        let before = memo
        defer { if memo != before { memo.save(memoFile) } }
        memo.tidy(alive: Set(procs.map(\.id.key)), now: now)

        for e in cpu.step(now: now, procs: procs, excuse: { self.isSettling($0, byPid, now) || self.isOffLimits($0, chrome) }) {
            switch e {
            case .started(let x):
                let known = memo.toldProcs.contains(x.proc.id.key)
                memo.toldProcs.insert(x.proc.id.key)
                if memo.sparedProcs.contains(x.proc.id.key) { cpu.ignore(x.proc.id); continue }
                if belongs(x.proc, to: chrome), Chrome.culprit(x.proc) == .chromeTab { tabs.insert(x.proc.id) }
                raise(x, now: now, chrome: chrome, news: !known)
            case .reminder(let x):
                raise(x, now: now, chrome: chrome, news: true)
            case .ended(let x):
                tabs.remove(x.proc.id)
                over(issueID(x.proc.id))
            }
        }
        for x in cpu.episodes.values where tabs.contains(x.proc.id) { lookAfter(x, now: now, chrome: chrome) }

        var apps: [String: Double] = [:]
        for p in procs { apps[p.appPath ?? p.path, default: 0] += System.footprint(p.id.pid) }
        let chromeBytes = chrome.flatMap { apps[$0.appPath] } ?? 0
        if let chrome { memo.settle(chrome: chrome.main.id.key, openFor: age(chrome, now), bytes: chromeBytes, settle: settle) }
        let swapUsed = System.swapUsed
        for e in memory.step(now: now, apps: apps, swapUsed: swapUsed) {
            switch e {
            case .started(let x), .grew(let x):
                memo.ignoredApps.remove(x.app)
                raise(x, chrome: chrome, news: true)
            case .known(let x): if !memo.ignoredApps.contains(x.app) { raise(x, chrome: chrome, news: false) }
            case .ended(let x): over("memory-\(x.app)")
            }
        }
        memo.told = memory.told

        let up = System.uptime
        DispatchQueue.main.async { self.uptime = up }
        switch Uptime.step(up, now: now, isShown: advisesRestart, &memo) {
        case .nothing: break
        case .over: advisesRestart = false; over("uptime")
        case .tell(let news):
            advisesRestart = true
            post(Issue(id: "uptime", alert: .uptime(up), proc: nil, appPath: nil, name: "This Mac"), kind: "uptime", detail: "On for \(Uptime.text(up))", news: news)
        }

        let byApp = show(procs, apps, swapUsed, chrome != nil, now)
        let reading = System.battery
        DispatchQueue.main.async { self.power = reading }
        if let f = battery.step(now: now, reading: reading, apps: byApp) { raise(f, procs, chrome) }
        else if reading == nil { over("battery") }
        if let chrome { considerRestart(chrome, bytes: chromeBytes, now: now) }
    }

    private func age(_ chrome: Chrome, _ now: Double) -> Double {
        chrome.main.id.startDate.map { now - $0.timeIntervalSince1970 } ?? 0
    }
    private func issueID(_ id: ProcID) -> String { "cpu-\(id.key)" }
    private func belongs(_ p: Proc, to chrome: Chrome?) -> Bool {
        chrome.map { $0.main.id.pid == p.id.pid || $0.main.id.pid == p.ppid } ?? false
    }

    // MARK: On his own (on `queue`)

    private func lookAfter(_ e: CPUWatch.Episode, now: Double, chrome: Chrome?) {
        let id = e.proc.id
        guard onHisOwn, let chrome, tabs.contains(id) else { return }
        func may() -> Bool {
            tabPolicy.mayStop(busyFor: now - e.since, awayFor: System.secondsAway, chromeBusy: chrome.isBusy,
                              spared: e.ignored || memo.sparedProcs.contains(id.key), stopsToday: memo.stops.count)
        }
        guard System.secondsAway >= tabPolicy.awayFor, may(), may() else { return }     // still away, a moment later?
        let said = Chrome.stopTab(id)
        memo.stops.append(now)
        deed((said.hasSuffix(".") ? String(said.dropLast()) : said) + " while you were away.", tell: true)
        over(issueID(id))
    }

    private func considerRestart(_ chrome: Chrome, bytes: Double, now: Double) {
        guard onHisOwn else { return DispatchQueue.main.async { self.obstacle = nil } }
        let open = age(chrome, now), tooBig = memory.episodes[chrome.appPath] != nil
        guard restartPolicy.isDue(openFor: open, tooBig: tooBig, bytes: bytes, settledBytes: memo.settledBytes),
              now - restartTriedAt > 3600 else { return DispatchQueue.main.async { self.obstacle = nil } }
        var facts = chrome.facts
        (facts.tooBig, facts.bytes, facts.settledBytes) = (tooBig, bytes, memo.settledBytes)
        let obstacle = restartPolicy.obstacle(facts)
        DispatchQueue.main.async { self.obstacle = obstacle }
        guard restartPolicy.mayRestart(facts) else { return }
        restartTriedAt = now
        restart(chrome, onHisOwn: true)
    }

    private func deed(_ text: String, name: String = "Google Chrome", tell: Bool = false) {
        history.add(.init(date: Date(), kind: "auto", name: name, detail: text))
        let deeds = lately()
        DispatchQueue.main.async {
            self.deeds = deeds
            if tell { self.onDeed?(text) }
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

    private func raise(_ e: CPUWatch.Episode, now: Double, chrome: Chrome?, news: Bool) {
        let p = e.proc
        let isChrome = Chrome.isChrome(p)
        let who = isChrome ? Chrome.culprit(p) : culprit(appPath: p.appPath)
        let mine = belongs(p, to: chrome)
        let a = Alert.cpu(name: p.name, pid: p.id.pid, percent: e.percent,
                          minutes: Int(((now - e.since) / 60).rounded()), culprit: who, canRestartChrome: mine)
        post(Issue(id: issueID(p.id), alert: a, proc: p.id, appPath: p.appPath, name: p.name),
             kind: "cpu", detail: "\(Int(e.percent))% of a core", news: news)
    }

    private func raise(_ f: BatteryWatch.Finding, _ procs: [Proc], _ chrome: Chrome?) {
        let appPath = procs.first { $0.name == f.app }?.appPath
        let isChrome = appPath?.hasSuffix("/Google Chrome.app") ?? false
        let a = Alert.battery(name: f.app, percent: f.percent, hoursLeft: f.hoursLeft,
                              culprit: isChrome ? .chromeOther("Chrome") : culprit(appPath: appPath),
                              canRestartChrome: chrome != nil)
        post(Issue(id: "battery", alert: a, proc: nil, appPath: appPath, name: f.app), kind: "battery",
             detail: String(format: "%.1f hours left", f.hoursLeft), news: true)
    }

    private func raise(_ e: MemoryWatch.Episode, chrome: Chrome?, news: Bool) {
        let isChrome = e.app.hasSuffix("/Google Chrome.app")
        let name = Proc.name(of: e.app)
        let isApp = e.app.hasSuffix(".app")
        let a = Alert.memory(name: name, bytes: e.bytes, ram: System.ram, swapIsFull: e.swapIsFull,
                             culprit: isChrome ? .chromeOther("Chrome") : culprit(appPath: isApp ? e.app : nil),
                             canRestartChrome: chrome != nil,
                             restartHelps: !isChrome || (memo.settledBytes.map { e.bytes >= $0 * 1.25 } ?? true))
        post(Issue(id: "memory-\(e.app)", alert: a, proc: nil, appPath: isApp ? e.app : nil, name: name),
             kind: "memory", detail: Alert.gb(e.bytes), news: news)
    }

    private func post(_ issue: Issue, kind: String, detail: String, news: Bool) {
        if news { history.add(.init(date: Date(), kind: kind, name: issue.name, detail: detail)) }
        let worst = history.worst()
        DispatchQueue.main.async {
            self.issues.removeAll { $0.id == issue.id }
            // Someone who waits for an answer comes first.
            let first = issue.finding?.kind == .held ? 0 : self.issues.prefix { $0.finding?.kind == .held }.count
            self.issues.insert(issue, at: first)
            self.worst = worst
            if news { self.onIssue?(issue) }
        }
    }

    private func over(_ id: String) {
        DispatchQueue.main.async {
            self.issues.removeAll { $0.id == id }
            self.office.over(id)
            self.guide.close(for: id)
            self.onOver?(id)
        }
    }

    private func show(_ procs: [Proc], _ apps: [String: Double], _ swapUsed: Double, _ chromeOpen: Bool, _ now: Double) -> [String: Double] {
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
        return byApp
    }

    // MARK: Acting

    func perform(_ action: Action, issueID: String) {
        guard let issue = issues.first(where: { $0.id == issueID }) else {
            if action != .ignore { message = "That had already calmed down." }
            return
        }
        if let f = issue.finding, [.ignore, .allow, .stopIt].contains(action) { office.settled(f, action) }
        switch action {
        case .ignore:
            if let f = issue.finding { allow(f) }
            queue.async {
                if let p = issue.proc { self.spare(p) }
                if issue.id == "uptime" { self.advisesRestart = false; self.memo.restartQuietUntil = Date().timeIntervalSince1970 + Uptime.pause }
                if issue.id.hasPrefix("memory-") { self.memo.ignoredApps.insert(String(issue.id.dropFirst(7))) }
                self.memo.save(self.memoFile)
            }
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
        case .allow:
            if let f = issue.finding { allow(f) }
            finish(issue, action, "I won't mention that again.")
        case .allowOnce, .refuse:
            gate.decide(issueID, action == .allowOnce)
            finish(issue, action, action == .allowOnce ? "I let it pass." : "I refused it.")
        case .freeze:
            freezer.freeze { [weak self] n in self?.finish(issue, action, n > 0 ? nil : self?.freezer.frozen.isEmpty == false ? "They were frozen already." : "No agents are running.") }
        case .updateLurch:
            guard let v = issue.finding?.key.split(separator: "|").last else { return }
            update(to: String(v))
        case .putBack:
            guard let a = issue.finding?.agent else { return }
            finish(issue, action, gate.set(a, true))
        case .showMe:
            if let f = issue.finding, f.kind == .takeover { Scout.lead(f, in: guide) } else { issue.finding.map(Self.showSettings) }
        case .secure:
            if let h = issue.finding?.help { Scout.open(h) }
            finish(issue, action, "Change your password there.")
        case .clearIt:
            guard let f = issue.finding else { return }
            finish(issue, action, scout.clear(f) ? "It's off the clipboard." : "Something else was copied since, so I left it.")
        case .showInFinder:
            if let s = issue.show { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: s)]) }
        case .stopIt:
            guard let id = issue.proc, let show = issue.show else { return }
            // A test may only stop what it started itself.
            if let own = Switch.text("supportDir"),
               !show.contains((own as NSString).deletingLastPathComponent) { return }
            sentry.stop(id, name: issue.name) { self.finish(issue, action, $0) }
        }
    }

    private func allow(_ f: Finding) {
        if f.kind == .memory || f.kind == .bait { return }      // the next time is news again
        if f.kind == .gateGone { if let a = f.agent { gate.accept(a, false) }; return }
        if f.kind.isAScam { return scout.allow(f) }
        f.kind.isAboutAProgram ? sentry.allow(f) : auditor.allow(f)
    }

    private static func showSettings(_ f: Finding) {
        if f.kind == .certificate, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.keychainaccess") {
            NSWorkspace.shared.open(app)
            return
        }
        let page = f.kind.isAboutTheNetwork ? "com.apple.Network-Settings.extension"
            : f.kind == .update || f.key.hasSuffix("auto-updates") ? "com.apple.Software-Update-Settings.extension"
            : "com.apple.settings.PrivacySecurity.extension"
        if let u = URL(string: "x-apple.systempreferences:" + page) { NSWorkspace.shared.open(u) }
    }

    func checkForUpdates() {
        say("Checking…")
        auditor.check { [weak self] in self?.say($0) }
    }

    func freeze() {
        freezer.freeze { [weak self] n in self?.say(n == 0 ? "No agents are running." : nil) }
    }

    /// Changes places with a newer version of himself, and opens that.
    func update(to version: String) {
        guard !working else { return }
        // They would go on when he ends.
        guard freezer.frozen.isEmpty else { return say("Your agents are frozen. Let them go on first, then update.") }
        working = true; message = "Updating to \(version)…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.updater.update(to: version)
                DispatchQueue.main.async {
                    if Switch.text("supportDir") == nil { UserDefaults.standard.set(version, forKey: "updatedTo") }
                    Updater.openAgain()
                    NSApp.terminate(nil)
                }
            } catch {
                let why = (error as? Updater.Trouble)?.why ?? error.localizedDescription
                DispatchQueue.main.async { self.working = false; self.message = "Still the old version. \(why)"
                    if (error as? Updater.Trouble)?.byHand == true, Switch.text("supportDir") == nil { NSWorkspace.shared.open(Updater.page) }
                }
            }
        }
    }

    func restartChrome() {
        queue.async {
            if let c = Chrome.running(System.processes()) { self.restart(c, onHisOwn: false) }
        }
    }

    private func spare(_ p: ProcID) {
        cpu.ignore(p)
        memo.sparedProcs.insert(p.key)
    }

    private func restart(_ chrome: Chrome, onHisOwn: Bool) {
        DispatchQueue.main.sync { working = true; message = "Restarting Chrome…" }
        let awake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Restarting Chrome")
        let said = chrome.restart(onHisOwn: onHisOwn, spareCopy: folder.appendingPathComponent("last-chrome-session"))
        ProcessInfo.processInfo.endActivity(awake)
        if onHisOwn { deed(said, tell: true) }
        else { history.add(.init(date: Date(), kind: "restart", name: "Google Chrome", detail: said)) }
        DispatchQueue.main.async { self.working = false; self.message = said }
    }

    private func finish(_ issue: Issue, _ action: Action, _ said: String?) {
        issues.removeAll { $0.id == issue.id }
        guide.close(for: issue.id)
        onOver?(issue.id)
        if let said { message = said }
        queue.async {
            self.history.add(.init(date: Date(), kind: "action", name: issue.name, detail: said ?? action.rawValue))
        }
    }

    func say(_ s: String?) { message = s }
    func clearMessage() { if !working { message = nil } }
}
