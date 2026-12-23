import Foundation

/// Notices when the battery drains unusually fast and one app is clearly behind it.
public final class BatteryWatch {
    public struct Reading {
        public var watts: Double            // being drawn from the battery
        public var fullWattHours: Double
        public var leftWattHours: Double
        public init(watts: Double, fullWattHours: Double, leftWattHours: Double) {
            self.watts = watts; self.fullWattHours = fullWattHours; self.leftWattHours = leftWattHours
        }
    }
    public struct Finding: Equatable {
        public let app: String
        public let percent: Double          // of a core, on average
        public let hoursLeft: Double
    }

    public var window: TimeInterval = 600
    public var fullLastsLessThan = 3.5      // hours
    public var leaderPercent = 50.0
    public var leaderMargin = 1.5           // times the next app
    public let maxGap: TimeInterval

    private var samples: [(at: TimeInterval, watts: Double, apps: [String: Double])] = []
    private var told = false

    public init(maxGap: TimeInterval = 90) { self.maxGap = maxGap }

    /// `reading` is nil on power or without a battery. `apps` is percent of a core by app.
    public func step(now: TimeInterval, reading: Reading?, apps: [String: Double]) -> Finding? {
        guard let reading else {
            samples = []
            told = false
            return nil
        }
        if let last = samples.last, now - last.at > maxGap || now <= last.at { samples = [] }
        samples.append((now, reading.watts, apps))
        while samples.count > 2, samples[1].at <= now - window { samples.removeFirst() }
        guard !told, now - samples[0].at >= window * 0.95 else { return nil }
        let n = Double(samples.count)
        let watts = samples.reduce(0) { $0 + $1.watts } / n
        guard watts > 0, reading.fullWattHours / watts < fullLastsLessThan else { return nil }
        var total: [String: Double] = [:]
        for s in samples { for (a, p) in s.apps where a != "WindowServer" { total[a, default: 0] += p / n } }
        let ranked = total.sorted { $0.value > $1.value }
        guard let first = ranked.first, first.value >= leaderPercent,
              first.value >= leaderMargin * (ranked.dropFirst().first?.value ?? 0) else { return nil }
        told = true
        return Finding(app: first.key, percent: first.value, hoursLeft: reading.leftWattHours / watts)
    }
}
