import Foundation

/// Switches for tests. They count only when given as Lurch is started: saved settings could be written by any program.
enum Switch {
    private static let given = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    static func text(_ k: String) -> String? { given[k].map { "\($0)" } }
    static func isOn(_ k: String) -> Bool { ["YES", "true", "1"].contains(text(k) ?? "") }
}
