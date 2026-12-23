import Foundation

/// Where agents connect to, and whether one went somewhere new just after it had been near a secret.
public struct Contacts: Codable, Equatable {
    var known: [String: [String: Date]] = [:]       // by agent: places, and when it was last there
    private var near: [String: Near] = [:]          // by session
    private var fresh: [String: Date] = [:]         // by agent and place: when it was first there
    struct Near: Codable, Equatable { var what: String; var at: Date }
    public static let window = 600.0
    enum CodingKeys: CodingKey { case known }
    public init() {}

    /// Big services answer from many neighbouring addresses, so those count as one place.
    static func place(_ site: String) -> String {
        let s = site.lowercased()
        let four = s.split(separator: ":", omittingEmptySubsequences: false)[0].split(separator: ".")
        if four.count == 4, four.allSatisfy({ Int($0) != nil }) { return four.prefix(3).joined(separator: ".") + ".*" }
        if s.filter({ $0 == ":" }).count > 1 { return s.split(separator: ":").prefix(3).joined(separator: ":") + ":*" }
        return s
    }
    public static func isHere(_ site: String) -> Bool {
        site == "localhost" || site.hasPrefix("localhost:") || site.hasPrefix("127.") || site == "::1" || site.hasPrefix("[::1]") || site.hasPrefix("fe80:") || site.hasPrefix("[fe80:") || site == "0.0.0.0"
    }

    /// `session` is one running agent.
    public mutating func touched(_ what: String, session: String, now: Date) { near[session] = Near(what: what, at: now) }

    /// Returns the secret, and how many seconds before, when this looks like a theft. `byItself`: the agent's own
    /// connection, which it always needs, and not one of a program it started.
    public mutating func reached(_ site: String, agent: String, session: String, byItself: Bool, now: Date) -> (what: String, seconds: Int)? {
        guard !Contacts.isHere(site) else { return nil }
        let place = Contacts.place(site)
        let isNew = known[agent]?[place] == nil
        if isNew { fresh[agent + "|" + place] = now }
        known[agent, default: [:]][place] = now
        guard isNew, !byItself, let n = near[session], now.timeIntervalSince(n.at) <= Contacts.window else { return nil }
        return (n.what, max(0, Int(now.timeIntervalSince(n.at))))
    }

    public func near(_ session: String, now: Date) -> (what: String, seconds: Int)? {
        guard let n = near[session], now.timeIntervalSince(n.at) <= Contacts.window else { return nil }
        return (n.what, max(0, Int(now.timeIntervalSince(n.at))))
    }
    /// Never there before, or for the first time within the last hour: a trick may start with a page from the same place.
    public func isNew(_ site: String, agent: String, now: Date) -> Bool {
        let place = Contacts.place(site)
        if let f = fresh[agent + "|" + place], now.timeIntervalSince(f) < 3600 { return true }
        return known[agent]?[place] == nil
    }

    public mutating func tidy(now: Date) {
        fresh = fresh.filter { now.timeIntervalSince($0.value) < 3600 }
        near = near.filter { now.timeIntervalSince($0.value.at) <= Contacts.window }
        for (a, places) in known { known[a] = places.filter { now.timeIntervalSince($0.value) < 30 * 86400 } }
    }

    public static func theft(_ p: Program, agent: String, what: String, seconds: Int, site: String) -> Finding {
        let time = seconds < 2 ? "Right after that" : seconds < 120 ? "\(seconds) seconds later" : "\(seconds / 60) minutes later"
        var f = Finding(kind: .agentTheft, program: p.path, title: "\(agent) may have sent out \(what)",
            body: "It went near \(what). \(time) it had \(p.name) contact \(site), where it hasn't been before.",
            advice: "If you know this place, choose Allow. If not, choose Stop It, end the agent's session, and replace those keys or passwords. The timeline shows what happened before.",
            key: "agentTheft|\(agent)|\(what)|\(place(site))")
        (f.agent, f.needles) = (agent, [site])
        return f
    }
}
