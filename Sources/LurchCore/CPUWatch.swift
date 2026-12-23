import Foundation

/// Finds processes that stay busy for minutes. Every busy spell is one episode.
public final class CPUWatch {
    public struct Episode {
        public let proc: Proc
        public let since: TimeInterval
        public var percent: Double
        public var peak: Double
        public var told: TimeInterval
        public var ignored = false
    }
    public enum Event {
        case started(Episode), reminder(Episode), ended(Episode)
    }

    public struct Rules {
        public var every: TimeInterval = 30
        public var window: TimeInterval = 180
        public var limit = 50.0             // percent of one core
        public var remind: TimeInterval = 1800
        public init() {}
    }

    /// Drawing the screen is steady work, so it gets more room.
    static let higher = ["WindowServer": 90.0]

    public let rules: Rules
    public private(set) var episodes: [ProcID: Episode] = [:]
    private var history: [ProcID: [(at: TimeInterval, cpu: Double)]] = [:]
    private var last: TimeInterval?

    public init(rules: Rules = Rules()) { self.rules = rules }

    public func ignore(_ id: ProcID) { episodes[id]?.ignored = true }

    /// `excuse` is asked only about a process that is over the limit.
    public func step(now: TimeInterval, procs: [Proc], excuse: (Proc) -> Bool = { _ in false }) -> [Event] {
        if let last, !(now > last && now - last < rules.every * 3) {
            history = [:]       // the Mac slept: do not average across it
        }
        last = now
        var events: [Event] = []
        let alive = Set(procs.map(\.id))
        for (id, e) in episodes where !alive.contains(id) {
            episodes[id] = nil
            events.append(.ended(e))
        }
        history = history.filter { alive.contains($0.key) }
        for p in procs {
            var h = history[p.id] ?? []
            h.append((now, p.cpu))
            while h.count > 2, h[1].at <= now - rules.window { h.removeFirst() }
            history[p.id] = h
            let span = now - h[0].at
            guard span >= rules.window * 0.95 else { continue }
            let percent = 100 * (p.cpu - h[0].cpu) / span
            if var e = episodes[p.id] {
                e.percent = percent
                e.peak = max(e.peak, percent)
                if percent < rules.limit * 0.7 {
                    episodes[p.id] = nil
                    events.append(.ended(e))
                    continue
                }
                if !e.ignored, now - e.told >= rules.remind {
                    e.told = now
                    events.append(.reminder(e))
                }
                episodes[p.id] = e
            } else if percent >= Self.higher[p.name] ?? rules.limit, !excuse(p) {
                let e = Episode(proc: p, since: now - span, percent: percent, peak: percent, told: now)
                episodes[p.id] = e
                events.append(.started(e))
            }
        }
        return events
    }
}
