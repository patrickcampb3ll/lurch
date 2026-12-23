import Darwin
import Foundation
import LurchCore

/// Stops every AI agent where it is, without ending it, and lets them go on later.
final class Freezer: ObservableObject {
    @Published private(set) var frozen: [Held] = []
    struct Held: Codable, Equatable { var pid: Int32; var start: String; var agent: String?; var id: ProcID { ProcID(pid: pid, start: start) } }

    private let sentry: Sentry
    private let file: URL
    private let queue = DispatchQueue(label: "freezer", qos: .userInitiated)
    private var held: [Held] = []       // on `queue`, in the order they were stopped

    init(folder: URL, sentry: Sentry) {
        self.sentry = sentry
        file = folder.appendingPathComponent("frozen.json")
        // Lurch ended while they were frozen: they still are, and only he knows.
        if let d = try? Data(contentsOf: file), let all = try? JSONDecoder().decode([Held].self, from: d) {
            let alive = Set(Sentry.list().map(\.id))
            held = all.filter { alive.contains($0.id) }
            frozen = held
        }
    }

    var agents: [String] { Set(frozen.compactMap(\.agent)).sorted() }

    /// Calls back on the main thread with how many were stopped now.
    func freeze(done: @escaping (Int) -> Void = { _ in }) {
        queue.async {
            let n = self.stopAll()
            DispatchQueue.main.async { done(n) }
        }
    }
    func thaw() { queue.async { self.letGo() } }
    /// Before Lurch ends: nobody else would let them go on.
    func thawNow() { queue.sync { letGo() } }

    /// Runs `work` while nothing an agent started can write. Leaves them frozen if they were.
    func whileFrozen(_ work: @escaping () -> Void) {
        queue.async {
            let was = !self.held.isEmpty
            _ = self.stopAll()
            work()
            if !was { self.letGo() }
        }
    }

    private func stopAll() -> Int {
        let before = held.count
        // Until a look finds nobody new: one of them may have started something just now.
        for _ in 0..<8 {
            let known = Set(held.map(\.id)), new = sentry.workers().filter { !known.contains($0.id) }
            guard !new.isEmpty else { break }
            held += new
            keep()      // first written down, then stopped: they can't be forgotten
            for h in new where isAlive(h.id) { kill(h.pid, SIGSTOP) }
            usleep(60_000)
        }
        show()
        return held.count - before
    }

    private func letGo() {
        guard !held.isEmpty else { return }
        // The last ones first. A shell comes after what runs in it, or it would take the window back from it.
        for h in held.reversed() where isAlive(h.id) { kill(h.pid, SIGCONT); usleep(2000) }
        held = []
        keep()
        show()
    }

    private func isAlive(_ id: ProcID) -> Bool {
        var i = proc_bsdinfo()
        return proc_pidinfo(id.pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 && "\(i.pbi_start_tvsec).\(i.pbi_start_tvusec)" == id.start
    }
    private func keep() { try? JSONEncoder().encode(held).write(to: file, options: .atomic) }
    private func show() { let h = held; DispatchQueue.main.async { self.frozen = h } }
}
