import Foundation

/// Whether Chrome may be restarted while nobody is looking.
public struct RestartPolicy {
    public var openFor: TimeInterval = 20 * 3600
    public var awayFor: TimeInterval = 30 * 60
    public init() {}

    public struct Facts {
        public var openFor: TimeInterval
        public var awayFor: TimeInterval
        public var busy: Bool               // playing, in a call, or keeping the Mac awake
        public var downloading: Bool?       // nil: could not tell
        public var openProfiles: Int
        public init(openFor: TimeInterval, awayFor: TimeInterval, busy: Bool, downloading: Bool?,
                    openProfiles: Int) {
            self.openFor = openFor; self.awayFor = awayFor; self.busy = busy
            self.downloading = downloading; self.openProfiles = openProfiles
        }
    }

    /// Why not to restart now, or nil when it is fine.
    public func reasonNot(_ f: Facts) -> String? {
        if f.openFor < openFor { return "Chrome was restarted recently" }
        if f.awayFor < awayFor { return "someone is using the Mac" }
        if f.busy { return "Chrome is playing something or busy" }
        guard let downloading = f.downloading else { return "the Downloads folder can't be checked" }
        if downloading { return "a download is running" }
        if f.openProfiles > 1 { return "more than one Chrome profile is open" }
        return nil
    }
}
