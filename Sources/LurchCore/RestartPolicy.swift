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
            return "I can't check for downloads, so I won't restart Chrome on my own. Allow the Downloads folder in "
                + "System Settings > Privacy & Security > Files and Folders."
        }
        return nil
    }

    public func mayRestart(_ f: Facts) -> Bool {
        isDue(openFor: f.openFor, tooBig: f.tooBig, bytes: f.bytes, settledBytes: f.settledBytes)
            && f.awayFor >= awayFor && !f.busy && f.downloading == false && f.openProfiles == 1
    }
}

/// What Lurch may do on his own about a busy Chrome tab.
public struct TabPolicy {
    public var stopAfter: TimeInterval = 600
    public var awayFor: TimeInterval = 600
    public var stopsPerDay = 3
    public init() {}

    public enum Step: Equatable { case nothing, slow, stop }

    public struct Facts {
        public var busyFor: TimeInterval
        public var awayFor: TimeInterval
        public var chromeBusy: Bool         // playing or in a call
        public var chromeInFront: Bool      // the tab may be the one being used
        public var slowed: Bool
        public var spared: Bool             // the user said to leave it alone
        public var stopsToday: Int
        public init(busyFor: TimeInterval, awayFor: TimeInterval, chromeBusy: Bool, chromeInFront: Bool,
                    slowed: Bool, spared: Bool, stopsToday: Int) {
            self.busyFor = busyFor; self.awayFor = awayFor; self.chromeBusy = chromeBusy
            self.chromeInFront = chromeInFront; self.slowed = slowed; self.spared = spared
            self.stopsToday = stopsToday
        }
    }

    /// Slowing can be undone, so it may happen while someone is here. Stopping can't, so it waits.
    public func step(_ f: Facts) -> Step {
        if f.spared || f.chromeBusy { return .nothing }
        let away = f.awayFor >= awayFor
        if away, f.busyFor >= stopAfter, f.stopsToday < stopsPerDay { return .stop }
        return !f.slowed && (away || !f.chromeInFront) ? .slow : .nothing
    }
}
