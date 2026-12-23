import Foundation

/// What Lurch has to remember when he is closed and opened again.
public struct Memo: Codable, Equatable {
    public struct Told: Codable, Equatable {
        public var bytes: Double
        public var at: TimeInterval
        public init(bytes: Double, at: TimeInterval) { self.bytes = bytes; self.at = at }
    }
    public var told: [String: Told] = [:]           // memory alerts by app
    public var ignoredApps: Set<String> = []
    public var toldProcs: Set<String> = []          // busy processes, by ProcID.key
    public var sparedProcs: Set<String> = []        // ... that the user said to leave alone
    public var stops: [TimeInterval] = []           // tabs stopped on his own
    public var chrome: String?                      // the Chrome that settledBytes belongs to
    public var settledBytes: Double?
    public var restartTold: Bool?                   // since the Mac was started
    public var restartQuietUntil: TimeInterval?     // after Ignore
    public init() {}

    public static func load(_ file: URL) -> Memo {
        (try? JSONDecoder().decode(Memo.self, from: Data(contentsOf: file))) ?? Memo()
    }

    public func save(_ file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: file, options: .atomic)
    }

    /// Forget processes that no longer exist, and yesterday's stops.
    public mutating func tidy(alive: Set<String>, now: TimeInterval) {
        toldProcs.formIntersection(alive)
        sparedProcs.formIntersection(alive)
        stops.removeAll { now - $0 > 86400 }
    }

    /// Chrome's size once it has loaded its tabs: later growth is measured against it.
    public mutating func settle(chrome key: String, openFor: TimeInterval, bytes: Double, settle: TimeInterval) {
        guard chrome != key || settledBytes == nil else { return }
        chrome = key
        settledBytes = openFor >= settle && openFor < settle + 7200 ? bytes : nil
    }
}

extension ProcID {
    public var key: String { "\(pid)|\(start)" }
    public init?(key: String) {
        let f = key.split(separator: "|", maxSplits: 1)
        guard f.count == 2, let pid = Int32(f[0]) else { return nil }
        self.init(pid: pid, start: String(f[1]))
    }
}
