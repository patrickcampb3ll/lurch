import Foundation

public enum Action: String {
    case ignore = "Ignore"
    case stopTab = "Stop This Tab"
    case fullSpeed = "Full Speed"
    case restartChrome = "Restart Chrome"
    case quitApp = "Quit App"
    case activityMonitor = "Open Activity Monitor"
    case allow = "Allow"
    case stopIt = "Stop It"
    case showInFinder = "Show in Finder"
}

public enum Culprit: Equatable {
    case chromeTab, chromeOther(String), app, system

    public var isChrome: Bool {
        switch self { case .chromeTab, .chromeOther: return true; default: return false }
    }
}

public struct Alert {
    public let title: String
    public let body: String         // what is happening: also the notification's text
    public let advice: String
    public let actions: [Action]

    static func actions(_ c: Culprit, canRestartChrome: Bool) -> [Action] {
        switch c {
        case .chromeTab: return [.ignore] + (canRestartChrome ? [.restartChrome] : []) + [.stopTab]
        case .chromeOther: return [.ignore] + (canRestartChrome ? [.restartChrome] : [.activityMonitor])
        case .app: return [.ignore, .activityMonitor, .quitApp]
        case .system: return [.ignore, .activityMonitor]
        }
    }

    static func advice(_ c: Culprit) -> String {
        switch c {
        case .chromeTab:
            return "Stop This Tab ends that tab, and possibly others from the same site. They show a "
                + "crash page until you reload them. Restart Chrome reopens everything with your tabs. "
                + "Either way, unsaved typing is lost."
        case .chromeOther:
            return "Restart Chrome closes it and reopens it with your tabs. Unsaved typing is lost."
        case .app:
            return "If you're not doing something heavy on purpose, quitting and reopening it usually helps."
        case .system:
            return "This isn't a regular app, so there is no safe one-click fix. Activity Monitor shows more about it."
        }
    }

    public static func cpu(name: String, pid: Int32, percent: Double, minutes: Int, culprit: Culprit,
                           canRestartChrome: Bool) -> Alert {
        let label: String
        switch culprit {
        case .chromeTab: label = "A Chrome tab"
        case .chromeOther(let what): label = what
        default: label = name
        }
        let time = minutes <= 1 ? "the last minute" : "\(minutes) minutes"
        return Alert(title: "\(label) is running hard",
                     body: "It has used \(Int(percent.rounded()))% of a processor core for \(time) "
                         + "(process \(pid)).", advice: advice(culprit),
                     actions: actions(culprit, canRestartChrome: canRestartChrome))
    }

    public static func security(_ f: Finding) -> Alert {
        Alert(title: f.title, body: f.body, advice: f.advice,
              actions: f.kind == .startup ? [.allow, .showInFinder] : [.allow, .showInFinder, .stopIt])
    }

    /// Lurch has already slowed this tab down.
    public static func slowed(pid: Int32, percent: Double) -> Alert {
        Alert(title: "I slowed down a busy Chrome tab",
              body: "It was using \(Int(percent.rounded()))% of a processor core (process \(pid)). It still works, only slower.",
              advice: "Full Speed undoes this and leaves the tab alone. Stop This Tab ends it, and possibly others "
                  + "from the same site; unsaved typing in them is lost.",
              actions: [.fullSpeed, .stopTab])
    }

    public static func battery(name: String, percent: Double, hoursLeft: Double, culprit: Culprit,
                               canRestartChrome: Bool) -> Alert {
        let left = hoursLeft < 1 ? "\(max(1, Int((hoursLeft * 60).rounded()))) minutes" : String(format: "%.1f hours", hoursLeft)
        return Alert(title: "The battery is draining fast",
                     body: "At this rate it lasts about \(left) more. \(name) is using the most: "
                         + "\(Int(percent.rounded()))% of a processor core.",
                     advice: advice(culprit), actions: actions(culprit, canRestartChrome: canRestartChrome))
    }

    /// `restartHelps` is false when Chrome is about as big as it was just after opening.
    public static func memory(name: String, bytes: Double, ram: Double, swapIsFull: Bool,
                              culprit: Culprit, canRestartChrome: Bool, restartHelps: Bool = true) -> Alert {
        let size = "\(name) is using \(gb(bytes)) of memory. This Mac has \(gb(ram))."
        let swap = swapIsFull ? " The Mac is running short and is moving memory to the disk, which slows it down." : ""
        return Alert(title: swapIsFull ? "This Mac is short of memory" : "\(name) has grown very big",
                     body: size + swap,
                     advice: restartHelps ? advice(culprit)
                         : "Restarting won't help: this is about its size with your tabs just opened. Close tabs you "
                             + "don't need, or turn on Memory Saver in Chrome's Settings > Performance.",
                     actions: restartHelps ? actions(culprit, canRestartChrome: canRestartChrome) : [.ignore])
    }

    public static func gb(_ bytes: Double) -> String {
        let n = bytes / 1_073_741_824
        return n < 10 ? String(format: "%.1f GB", n) : String(format: "%.0f GB", n)
    }
}
