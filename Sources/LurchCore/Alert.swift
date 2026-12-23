import Foundation

public enum Action: String {
    case ignore = "Ignore"
    case stopTab = "Stop This Tab"
    case restartChrome = "Restart Chrome"
    case quitApp = "Quit App"
    case activityMonitor = "Open Activity Monitor"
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

    public static func memory(name: String, bytes: Double, ram: Double, swapIsFull: Bool,
                              culprit: Culprit, canRestartChrome: Bool) -> Alert {
        let size = "\(name) is using \(gb(bytes)) of memory. This Mac has \(gb(ram))."
        let swap = swapIsFull ? " The Mac is running short and is moving memory to the disk, which slows it down." : ""
        return Alert(title: swapIsFull ? "This Mac is short of memory" : "\(name) has grown very big",
                     body: size + swap, advice: advice(culprit),
                     actions: actions(culprit, canRestartChrome: canRestartChrome))
    }

    public static func gb(_ bytes: Double) -> String {
        let n = bytes / 1_073_741_824
        return n < 10 ? String(format: "%.1f GB", n) : String(format: "%.0f GB", n)
    }
}
