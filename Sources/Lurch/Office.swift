import Foundation
import LurchCore

/// Keeps who is in charge and what they decided. Used on the main thread.
final class Office: ObservableObject {
    private struct State: Codable {
        var admin: Admin?
        var alone = false           // small decisions without the user
        var last = ""               // the fingerprint of the log's last line
    }
    struct Wish: Equatable { var who: String; var action: Action; var why: String }

    @Published private(set) var admin: Admin?
    @Published private(set) var alone = false
    @Published private(set) var logIsIntact = true
    @Published private(set) var wishes: [String: Wish] = [:]        // by finding

    var deeds: [Deed] = []      // for the question being answered
    let log: URL
    private let file: KeptFile
    private var state: State

    init(folder: URL) {
        log = folder.appendingPathComponent("admin-log.jsonl")
        file = KeptFile(folder.appendingPathComponent("admin.json"))
        state = file.read().flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        (admin, alone) = (state.admin, state.alone)
        check()
    }

    private var text: String { (try? String(contentsOf: log, encoding: .utf8)) ?? "" }
    func check() { logIsIntact = LogEntry.isIntact(text, last: state.last) }
    /// Something else wrote to the settings: they are back as they were.
    func putBack() -> Bool { file.putBack() }

    func appoint(_ a: Admin?) {
        write(who: "You", action: a == nil ? "dismissed" : "appointed", about: a?.agent ?? state.admin?.agent ?? "", why: "", outcome: "done")
        state.admin = a
        state.alone = false
        wishes = [:]
        save()
    }

    func trust(_ on: Bool) {
        state.alone = on
        write(who: "You", action: on ? "allowed small decisions" : "ended small decisions", about: state.admin?.agent ?? "", why: "", outcome: "done")
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(state) { file.write(d) }
        (admin, alone) = (state.admin, state.alone)
    }

    func write(who: String, action: String, about: String, why: String, outcome: String) {
        let line = LogEntry(date: Date(), who: who, action: action, about: about, why: why, outcome: outcome, before: state.last).line
        let d = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: log) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            guard (try? h.write(contentsOf: d)) != nil else { return }
        } else {
            guard (try? d.write(to: log)) != nil else { return }
        }
        state.last = LogEntry.mark(line)
        save()
    }

    private var entries: [LogEntry] { text.split(separator: "\n").suffix(500).compactMap { LogEntry.read(String($0)) } }
    private var doneToday: Int {
        guard let a = state.admin else { return 0 }
        return entries.filter { $0.who == a.agent && $0.outcome == "done" && Date().timeIntervalSince($0.date) < 86400 }.count
    }

    /// The user settled it, with or against the admin's wish.
    func settled(_ f: Finding, _ action: Action) {
        guard let w = wishes.removeValue(forKey: f.key) else { return }
        write(who: "You", action: action.rawValue, about: f.title, why: "", outcome: w.action == action ? "agreed with \(w.who)" : "disagreed with \(w.who)")
    }
    func over(_ key: String) { wishes[key] = nil }

    static func id(_ f: Finding) -> String { String(LogEntry.mark(f.key).prefix(8)) }

    func answer(_ words: [String], from c: Caller, open: [Finding], act: (Finding, Action) -> Void, asked: (Finding, Wish) -> Void) -> [String: Any] {
        let who = c.agent ?? "A program"
        guard let admin = state.admin, Governance.isAdmin(c, admin) else {
            if c.agent != nil, words.first != "status" { write(who: who, action: words.first ?? "", about: "", why: "", outcome: "refused: not the admin") }
            return ["admin": false, "you": who, "error": "You are not Lurch's admin agent. The user can appoint one in his panel."]
        }
        func verdict(_ a: Action, _ f: Finding) -> Governance.Verdict { Governance.judge(a, f, by: admin, alone: state.alone, doneToday: doneToday) }
        func may(_ a: Action, _ f: Finding) -> String {
            guard Alert.security(f).actions.contains(a) || (a == .allow && f.kind == .update) else { return "no" }
            switch verdict(a, f) { case .yes: return "yes"; case .ask: return "ask the user"; case .no: return "no" }
        }
        switch words.first {
        case "status":
            return ["admin": true, "you": who, "smallDecisions": state.alone, "decisionsLeftToday": state.alone ? max(0, Governance.perDay - doneToday) : 0,
                    "open": open.count, "logIsIntact": logIsIntact]
        case "alerts":
            return ["alerts": open.map { f in
                ["id": Self.id(f), "kind": f.kind.rawValue, "title": f.title, "body": f.body, "advice": f.advice, "startedBy": f.agent ?? "",
                 "youMayAllow": may(.allow, f), "youMayStop": may(.stopIt, f)]
            }]
        case "timeline":
            let time = ISO8601DateFormatter()
            return ["timeline": deeds.filter { words.count < 2 || $0.agent == words[1] }.suffix(100).map { d -> [String: Any] in
                ["at": time.string(from: d.last), "agent": d.agent, "folder": d.folder, "did": d.title, "times": d.count,
                 "sites": d.sites, "connectedTo": d.reached ?? [], "secret": d.secret ?? "", "alert": d.alert ?? ""]
            }]
        case "log":
            return ["log": entries.suffix(20).map { ["who": $0.who, "action": $0.action, "about": $0.about, "why": $0.why, "outcome": $0.outcome] }, "logIsIntact": logIsIntact]
        case "allow", "stop":
            let action: Action = words[0] == "allow" ? .allow : .stopIt
            guard words.count > 1, let f = open.first(where: { Self.id($0) == words[1] }) else { return ["error": "There is no open alert with that id."] }
            let why = String((words.count > 2 ? words[2] : "").filter { !$0.isNewline }.prefix(200))
            guard why.count >= 10 else { return ["error": "Give a reason the user can judge."] }
            guard may(action, f) != "no" else {
                write(who: who, action: words[0], about: f.title, why: why, outcome: "refused")
                if case .no(let r) = verdict(action, f) { return ["error": r] }
                return ["error": "That can't be done to this alert."]
            }
            if case .ask(let r) = verdict(action, f) {
                let w = Wish(who: who, action: action, why: why)
                if wishes[f.key] != w {
                    wishes[f.key] = w
                    write(who: who, action: words[0], about: f.title, why: why, outcome: "asked the user")
                    asked(f, w)
                }
                return ["result": "asked", "why": r]
            }
            write(who: who, action: words[0], about: f.title, why: why, outcome: "done")
            act(f, action)
            return ["result": "done"]
        default:
            return ["error": "Unknown. Try: Lurch ctl help"]
        }
    }
}
