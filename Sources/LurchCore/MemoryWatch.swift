import Foundation

/// Finds apps that have grown too big, counting all their processes together.
public final class MemoryWatch {
    public struct Episode {
        public let app: String
        public let since: TimeInterval
        public var bytes: Double
        public var peak: Double
        public var told: Double         // size when last mentioned
        public let swapIsFull: Bool
    }
    public enum Event {
        case started(Episode), grew(Episode), ended(Episode)
    }

    public struct Rules {
        public var ram: Double
        public var appShare = 0.5       // one app may use this much of the memory
        public var swapShare = 0.5      // swap this big means the Mac is struggling
        public var suspectShare = 0.2   // then the biggest app counts from this size
        public var growth = 1.25        // mention it again once it has grown this much
        public init(ram: Double) { self.ram = ram }
    }

    public let rules: Rules
    public private(set) var episodes: [String: Episode] = [:]
    private var suspects: Set<String> = []

    public init(rules: Rules) { self.rules = rules }

    public func step(now: TimeInterval, apps: [String: Double], swapUsed: Double) -> [Event] {
        let swapIsFull = swapUsed > rules.ram * rules.swapShare
        let biggest = apps.max { $0.value < $1.value }?.key
        var events: [Event] = []
        var over: Set<String> = []
        for (app, bytes) in apps {
            let tooBig = bytes > rules.ram * rules.appShare
            let blamed = swapIsFull && app == biggest && bytes > rules.ram * rules.suspectShare
            if tooBig || blamed { over.insert(app) }
            if var e = episodes[app] {
                e.bytes = bytes
                e.peak = max(e.peak, bytes)
                let floor = rules.ram * (e.swapIsFull ? rules.suspectShare : rules.appShare) * 0.8
                if bytes < floor || (e.swapIsFull && !swapIsFull && !tooBig) {
                    episodes[app] = nil
                    events.append(.ended(e))
                    continue
                }
                if bytes > e.told * rules.growth {
                    e.told = bytes
                    events.append(.grew(e))
                }
                episodes[app] = e
            } else if over.contains(app), suspects.contains(app) {   // twice running, not a blip
                let e = Episode(app: app, since: now, bytes: bytes, peak: bytes, told: bytes,
                                swapIsFull: !tooBig)
                episodes[app] = e
                events.append(.started(e))
            }
        }
        for (app, e) in episodes where apps[app] == nil {
            episodes[app] = nil
            events.append(.ended(e))
        }
        suspects = over
        return events
    }
}
