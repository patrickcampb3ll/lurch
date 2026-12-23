import Foundation

/// Recommends a restart when the Mac has been on for more than a week. Sleep counts too.
public enum Uptime {
    public static let limit = 7 * 86400.0, pause = 3 * 86400.0
    public enum Step: Equatable { case nothing, over, tell(news: Bool) }

    /// `isShown`: the advice is in the panel now.
    public static func step(_ up: TimeInterval, now: TimeInterval, isShown: Bool, _ memo: inout Memo) -> Step {
        guard up > limit else {
            (memo.restartTold, memo.restartQuietUntil) = (nil, nil)
            return isShown ? .over : .nothing
        }
        if isShown || memo.restartQuietUntil.map({ now < $0 }) == true { return .nothing }
        let news = memo.restartTold != true || memo.restartQuietUntil != nil
        (memo.restartTold, memo.restartQuietUntil) = (true, nil)
        return .tell(news: news)
    }

    public static func text(_ up: TimeInterval) -> String {
        let days = Int(up / 86400), hours = max(1, Int(up / 3600))
        return days > 0 ? (days == 1 ? "1 day" : "\(days) days") : hours == 1 ? "1 hour" : "\(hours) hours"
    }
}

extension Alert {
    public static func uptime(_ up: TimeInterval) -> Alert {
        Alert(title: "Your Mac could use a restart", body: "It has been on for \(Uptime.text(up)), counting sleep.",
              advice: "A restart clears memory and swap, and finishes updates that are waiting for one. Save your work, then choose Restart in the Apple menu. Ignore reminds you again in three days.",
              actions: [.ignore], brief: "On for \(Uptime.text(up)). Save your work first.")
    }
}
