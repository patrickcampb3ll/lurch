import Foundation

/// What he settles himself, when he may act on his own.
public enum Autonomy {
    public enum Answer: Equatable { case ring, stop, note }

    public static func answer(to f: Finding) -> Answer {
        switch f.kind {
        // No honest program does these, and stopping it loses nothing that can't be started again.
        case .impostor, .passwordTrap, .passwordTheft: return .stop
        // An agent building and trying its own programs, or an app from a known maker that adds itself at login.
        case .badPaste where f.isClear: return .stop
        case .oddPlace where f.agent != nil: return .note
        case .startup where f.isMild: return .note
        default: return .ring
        }
    }

    /// The agent is about to send out a secret, and what it just read tells AI agents what to do.
    public static func refuses(_ f: Finding, cause: String) -> Bool {
        f.kind == .held && f.key.contains("|send|") && Trail.givesOrders(cause)
    }

    /// One line for the panel. No addresses: it is kept in the history.
    public static func said(_ f: Finding) -> String {
        let name = (f.program as NSString).lastPathComponent
        switch f.kind {
        case .impostor: return "Stopped a fake \(name)."
        case .passwordTrap: return "Stopped a fake password window."
        case .passwordTheft: return "Stopped \(name): it was after your passwords."
        case .held: return "Refused \(f.agent ?? "an agent"): a page told it to send out your secrets."
        case .badPaste: return "Took a dangerous command off the clipboard."
        case .startup: return "Noted: \(name) now starts by itself."
        default: return "Stopped \(name)."
        }
    }
}
