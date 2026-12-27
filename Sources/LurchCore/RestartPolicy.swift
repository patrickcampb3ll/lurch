import Foundation

/// When Lurch may restart Chrome on his own.
public struct RestartPolicy {
    public var openFor: TimeInterval = 20 * 3600    // the daily restart
    public var bloatedFor: TimeInterval = 3600      // sooner, when Chrome has really swollen
    public var swollen = 1.5                        // times its size after settling in
    public var awayFor: TimeInterval = 15 * 60      // well before the display and the Mac go to sleep
    public init() {}

    public struct Facts {
        public var openFor: TimeInterval
        public var awayFor: TimeInterval
        public var busy: Bool               // playing, in a call, or keeping the Mac awake
        public var downloading: Bool?       // nil: could not tell
        public var openProfiles: Int
        public var tooBig = false           // over the memory limit now
        public var bytes = 0.0
        public var settledBytes: Double?    // nil: not known, so growth can't be judged
        public init(openFor: TimeInterval, awayFor: TimeInterval, busy: Bool, downloading: Bool?,
                    openProfiles: Int) {
            self.openFor = openFor; self.awayFor = awayFor; self.busy = busy
            self.downloading = downloading; self.openProfiles = openProfiles
        }
    }

    /// Worth restarting at all? Being big is not enough: many tabs are simply big, and
    /// restarting those would go round in circles.
    public func isDue(openFor open: TimeInterval, tooBig: Bool, bytes: Double, settledBytes: Double?) -> Bool {
        if open >= openFor { return true }
        guard tooBig, open >= bloatedFor, let settledBytes else { return false }
        return bytes >= settledBytes * swollen
    }

    /// Something only the user can put right, or nil.
    public func obstacle(_ f: Facts) -> String? {
        if f.openProfiles > 1 { return "More than one Chrome profile is open, so I won't restart Chrome on my own." }
        if f.downloading == nil {
            return "I can't tell whether Chrome is downloading something, so I won't restart it on my own."
        }
        return nil
    }

    /// Chrome's name for a download that isn't finished.
    public static func isDownloading(openFiles: [String]) -> Bool { openFiles.contains { $0.lowercased().hasSuffix(".crdownload") } }

    /// Whether this Chrome, or a helper of it, keeps the Mac awake, from the list of `pmset -g assertions`.
    /// Another Chrome, such as one that a tool started, doesn't count. One that can't be placed does.
    public static func isBusy(_ chrome: Int32, assertions: String, parent: (Int32) -> Int32?) -> Bool {
        assertions.split(separator: "\n").contains { line in
            guard let name = line.range(of: "(Google Chrome") else { return false }
            guard let pid = line[..<name.lowerBound].split(separator: " ").last.flatMap({ Int32($0) }) else { return true }
            let owner = line[name.lowerBound...].hasPrefix("(Google Chrome)") ? pid : parent(pid)     // a helper's is above it
            return owner == nil || owner == chrome
        }
    }

    public func mayRestart(_ f: Facts) -> Bool {
        isDue(openFor: f.openFor, tooBig: f.tooBig, bytes: f.bytes, settledBytes: f.settledBytes)
            && f.awayFor >= awayFor && !f.busy && f.downloading == false && f.openProfiles == 1
    }

    /// When Chrome closes, macOS puts some other app in front. Chrome goes back there if that is where
    /// it was, unless someone has typed or clicked since: then what they chose stays.
    public static func comesBackInFront(wasInFront: Bool, sinceTouch: TimeInterval, sinceAsked: TimeInterval) -> Bool {
        wasInFront && sinceTouch > sinceAsked
    }
}

/// When Lurch may stop a busy Chrome tab on his own: only while nobody is here.
public struct TabPolicy {
    public var stopAfter: TimeInterval = 600
    public var awayFor: TimeInterval = 600
    public var stopsPerDay = 3
    public init() {}

    /// `chromeBusy`: playing or in a call. `spared`: the user said to leave it alone.
    public func mayStop(busyFor: TimeInterval, awayFor away: TimeInterval, chromeBusy: Bool, spared: Bool, stopsToday: Int) -> Bool {
        !spared && !chromeBusy && away >= awayFor && busyFor >= stopAfter && stopsToday < stopsPerDay
    }
}
