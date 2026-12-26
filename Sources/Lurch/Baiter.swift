import Foundation
import LurchCore

/// Lays out fake keys, and tells when something reads one.
final class Baiter: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var out = 0

    var onFinding: ((Finding) -> Void)?
    var onMeddling: (() -> Void)?

    /// A test lays nothing in the user's own folder.
    static var isAllowed: Bool { Gatekeeper.mayTouchAgents }
    private let home = Gatekeeper.home
    private let sentry: Sentry
    private let file: KeptFile
    private let queue = DispatchQueue(label: "bait", qos: .utility)
    private var pieces: [Bait.Piece] = []       // on `queue`, like all below
    private var timer: DispatchSourceTimer?
    private var ticks = 0
    private var named: [String: Date] = [:]     // by path: when an agent was seen going for it
    private var told: [String: Date] = [:]
    private var since = Date()

    init(folder: URL, sentry: Sentry) {
        self.sentry = sentry
        file = KeptFile(folder.appendingPathComponent("bait.json"))
    }

    func start() {
        sentry.onBait = { [weak self] p, agent, program in
            self?.queue.async {
                self?.named[p.path] = Date()
                self?.tell(p, agent, program)
            }
        }
        guard Self.isAllowed, UserDefaults.standard.bool(forKey: "bait") else { return }
        queue.async {
            self.pieces = (self.file.read().flatMap { try? JSONDecoder().decode([Bait.Piece].self, from: $0) } ?? []).filter(Bait.isOurs)
            if self.pieces.isEmpty { _ = self.layOut() } else { self.watch() }
        }
    }

    /// Where his own fake keys are. Not for the main thread.
    var places: Set<String> { queue.sync { Set(pieces.map(\.path)) } }

    /// Calls back on the main thread with what to say.
    func set(_ on: Bool, done: @escaping (String) -> Void) {
        guard Self.isAllowed else { return }
        remember(on)
        isOn = on
        queue.async {
            let said = on ? self.layOut() : self.takeIn()
            DispatchQueue.main.async { done(said) }
        }
    }

    /// A test shares its settings with the user's own Lurch, so it saves nothing there.
    private func remember(_ on: Bool) { if Switch.text("supportDir") == nil { UserDefaults.standard.set(on, forKey: "bait") } }

    // MARK: On `queue`

    private func layOut() -> String {
        guard pieces.isEmpty else { return "The bait is already out." }
        let new = Bait.put(home: home)
        pieces = new.filter(Bait.works)
        for p in new where !pieces.contains(p) { trash(p) }
        since = Date()
        keep()
        watch()
        guard !pieces.isEmpty else {
            remember(false)
            return new.isEmpty ? "I couldn't put a file in ~/.ssh or ~/.aws." : "This disk doesn't note when a file is read, so bait can't work here."
        }
        return "The bait is out: \(pieces.map { $0.short(home) }.joined(separator: " and "))."
    }

    private func takeIn() -> String {
        let all = pieces
        pieces = []
        keep()
        watch()
        let left = all.filter { Bait.isOurs($0) && !trash($0) }
        return left.isEmpty ? "The bait is in the Trash." : "I couldn't take away \(left.map { $0.short(home) }.joined(separator: " and "))."
    }

    /// Only his own, and only as he left it. The folder too, if he made it and nothing else is in it.
    @discardableResult private func trash(_ p: Bait.Piece) -> Bool {
        let fm = FileManager.default, folder = (p.path as NSString).deletingLastPathComponent
        guard Bait.isOurs(p), (try? fm.trashItem(at: URL(fileURLWithPath: p.path), resultingItemURL: nil)) != nil else { return false }
        if p.madeFolder, (try? fm.contentsOfDirectory(atPath: folder))?.isEmpty == true { try? fm.trashItem(at: URL(fileURLWithPath: folder), resultingItemURL: nil) }
        return true
    }

    private func keep() { if let d = try? JSONEncoder().encode(pieces) { file.write(d) } }

    private func watch() {
        let n = pieces.count
        sentry.watch(pieces)
        DispatchQueue.main.async { self.out = n; self.isOn = n > 0 }
        timer?.cancel()
        timer = nil
        guard n > 0 else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        for p in pieces {
            guard let at = Bait.readAt(p) else { continue }
            Bait.layOut(p)
            // Whoever it was may be noticed a moment later.
            queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.wasRead(p, at) }
        }
        ticks += 1
        if ticks % 5 == 0 {
            let there = pieces.filter(Bait.isOurs)
            if there.count != pieces.count {        // the user took it away or wrote in it
                pieces = there
                keep()
                watch()
                if there.isEmpty { remember(false) }        // and wants none
            }
            if file.putBack() { DispatchQueue.main.async { self.onMeddling?() } }
        }
    }

    private func wasRead(_ p: Bait.Piece, _ at: Date) {
        guard pieces.contains(p) else { return }
        if let n = named[p.path], abs(n.timeIntervalSince(at)) < 10 { return }       // told already, with the name
        if at < since.addingTimeInterval(-2) { return tell(p, nil, nil, at) }
        let who = sentry.whoWent(to: p, at: at)
        var agent = who?.agent
        if who == nil, UserDefaults.standard.bool(forKey: "trail") {
            // Agents read files themselves too, without starting anything. Their session says so.
            agent = ["Claude Code", "Codex"].first { a in
                Trail.sessions(of: a, home: home).prefix(6).contains { Trail.read($0, home: home)?.used(p.name, at: at) == true }
            }
        }
        tell(p, agent, who?.program, folderOnly: who?.isFile == false)
    }

    private func tell(_ p: Bait.Piece, _ agent: String?, _ program: Program?, _ before: Date? = nil, folderOnly: Bool = false) {
        guard !sentry.isAllowedNow(p, agent: agent) else { return }
        var f = Bait.finding(agent: agent, program: program, place: p.short(home), folderOnly: folderOnly)
        if let before { f = f.adding("It was read \(before.formatted(date: .abbreviated, time: .shortened)), while Lurch wasn't running.") }
        let now = Date()
        guard told[f.key].map({ now.timeIntervalSince($0) > 600 }) ?? true else { return }
        told[f.key] = now
        DispatchQueue.main.async { self.onFinding?(f) }
    }
}
