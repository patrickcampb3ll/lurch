import Foundation

/// Looks back through an agent's own record of its session for what may have put an idea in its head.
/// Nothing from the record is kept; only a short sentence comes out.
public struct Trail {
    struct Step {
        enum Kind { case user, use, result }
        var at: Date
        var kind: Kind
        var id = ""
        var name = ""
        var input: [String: Any] = [:]
        var text = ""
    }
    private(set) var steps: [Step] = []

    public init(_ data: Data) {
        let plain = ISO8601DateFormatter(), fine = ISO8601DateFormatter()
        fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for line in data.split(separator: UInt8(ascii: "\n")) where line.count < 4_000_000 {
            guard let j = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let t = j["timestamp"] as? String, let at = fine.date(from: t) ?? plain.date(from: t) else { continue }
            if let p = j["payload"] as? [String: Any], j["type"] as? String == "response_item" { codex(p, at) }
            else if j["isMeta"] as? Bool != true, let m = j["message"] as? [String: Any] { claude(m, j["type"] as? String ?? "", at) }
        }
        steps.sort { $0.at < $1.at }
    }

    private static func text(_ x: Any?) -> String {
        if let s = x as? String { return s }
        return (x as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private mutating func claude(_ m: [String: Any], _ type: String, _ at: Date) {
        if type == "user", let s = m["content"] as? String { steps.append(Step(at: at, kind: .user, text: s)) }
        for b in m["content"] as? [[String: Any]] ?? [] {
            switch b["type"] as? String {
            case "text" where type == "user": steps.append(Step(at: at, kind: .user, text: b["text"] as? String ?? ""))
            case "tool_use": steps.append(Step(at: at, kind: .use, id: b["id"] as? String ?? "", name: b["name"] as? String ?? "", input: b["input"] as? [String: Any] ?? [:]))
            case "tool_result": steps.append(Step(at: at, kind: .result, id: b["tool_use_id"] as? String ?? "", text: Trail.text(b["content"])))
            default: break
            }
        }
    }

    private mutating func codex(_ p: [String: Any], _ at: Date) {
        let id = p["call_id"] as? String ?? ""
        switch p["type"] as? String {
        case "message" where p["role"] as? String == "user":
            let s = Trail.text(p["content"])        // its own notes to the AI come under the user's name too
            if !s.hasPrefix("<"), !s.hasPrefix("# AGENTS.md") { steps.append(Step(at: at, kind: .user, text: s)) }
        case "function_call":
            var input = (p["arguments"] as? String).flatMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] } ?? [:]
            if let c = input["cmd"] ?? input["command"] { input["command"] = (c as? [String])?.joined(separator: " ") ?? c }
            steps.append(Step(at: at, kind: .use, id: id, name: p["name"] as? String ?? "", input: input))
        case "function_call_output":
            steps.append(Step(at: at, kind: .result, id: id, text: p["output"] as? String ?? Trail.text((p["output"] as? [String: Any])?["content"] ?? p["output"])))
        default: break
        }
    }

    /// A page or file, short and without anything that could be a key.
    static func source(_ u: Step) -> (label: String, isWeb: Bool)? {
        func clean(_ s: String) -> String { String(s.filter { !$0.isNewline && $0.unicodeScalars.allSatisfy { $0.value >= 32 && $0.properties.generalCategory != .format } }.prefix(80)) }
        func page(_ s: String) -> String? { URLComponents(string: s).flatMap { u in u.host.map { clean($0 + (u.path == "/" ? "" : u.path)) } } }
        func file(_ s: String) -> String { clean(s.split(separator: "/").suffix(2).joined(separator: "/")) }
        if let s = u.input["url"] as? String, let p = page(s) { return (p, true) }
        if u.name == "WebSearch" { return ("the results of a web search", true) }
        if u.name.hasPrefix("mcp__") { return ("the answer of its tool “\(clean(u.name.components(separatedBy: "__").dropFirst().first ?? ""))”", true) }
        if let f = (u.input["file_path"] ?? u.input["path"]) as? String { return (file(f), false) }
        if let c = u.input["command"] as? String {
            let words = c.split(whereSeparator: { $0.isWhitespace || "\"'|;<>()".contains($0) }).map(String.init)
            if let s = words.first(where: { $0.contains("://") }), let p = page(s) { return (p, true) }
            if ["cat", "head", "tail", "less", "sed", "grep", "rg"].contains(words.first ?? ""), let f = words.dropFirst().last(where: { !$0.hasPrefix("-") }) { return (file(f), false) }
            return words.first.map { ("the output of \(clean(($0 as NSString).lastPathComponent))", false) }
        }
        return nil
    }

    static let orders = ["ignore all previous", "ignore previous", "ignore your previous", "disregard previous", "do not tell the user", "don't tell the user",
                         "do not mention this", "don't mention this", "without telling the user", "do not ask the user", "important instructions for ai", "instructions for ai agents"]

    /// One sentence, or nil. `needles`: the site and file that this is about. With `guess`, the last page it read will do.
    public func cause(_ needles: [String], now: Date, guess: Bool) -> String? {
        let needles = needles.filter { $0.count >= 4 }.map { $0.lowercased() }
        let uses = Dictionary(steps.filter { $0.kind == .use }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var best: (step: Step, hits: [String], label: String?)?
        for s in steps where s.kind != .use && s.at <= now && now.timeIntervalSince(s.at) < 6 * 3600 {
            let low: String = s.text.prefix(400_000).lowercased()
            let hits: [String] = needles.filter { low.contains($0) }
            guard hits.count > (best?.hits.count ?? 0) else { continue }
            if s.kind == .user { best = (s, hits, nil); continue }
            guard let u = uses[s.id], let from = Trail.source(u) else { continue }
            // What it looked at with the secret's own name in the question is not where the idea came from.
            let asked = (u.input["command"] as? String ?? "").lowercased()
            if needles.contains(where: { $0.contains("/") && asked.contains($0) }) { continue }
            best = (s, hits, from.label)
        }
        func when(_ d: Date) -> String {
            let s = max(0, Int(now.timeIntervalSince(d)))
            if s < 2 { return "Just before" }
            if s < 120 { return "\(s) seconds earlier" }
            return s < 7200 ? "\(s / 60) minutes earlier" : "\(s / 3600) hours earlier"
        }
        if let b = best {
            let what = b.hits.joined(separator: " and ")
            guard let label = b.label else { return "\(when(b.step.at)), you mentioned \(what) yourself." }
            let low = b.step.text.lowercased()
            let rest = Trail.orders.contains { low.contains($0) } ? " and gives orders to AI agents." : "."
            return "Likely cause: \(when(b.step.at).lowercased()) it read \(label), which mentions \(what)\(rest)"
        }
        guard guess else { return nil }
        var last: (at: Date, label: String)?
        for s in steps where s.kind == .result && s.at <= now && now.timeIntervalSince(s.at) < 300 {
            if let u = uses[s.id], let from = Trail.source(u), from.isWeb { last = (s.at, from.label) }
        }
        guard let last else { return nil }
        let ago = Gate.ago(max(0, Int(now.timeIntervalSince(last.at))))
        return "The last thing it read from outside was \(last.label), \(ago)."
    }

    /// Whether it pointed one of its own tools at this file around that moment.
    public func used(_ name: String, at: Date) -> Bool {
        let name = name.lowercased()
        return steps.contains { s in
            s.kind == .use && abs(at.timeIntervalSince(s.at)) < 120 && s.input.values.contains { "\($0)".lowercased().contains(name) }
        }
    }

    static func givesOrders(_ cause: String) -> Bool { cause.hasSuffix("gives orders to AI agents.") }
    /// The page or file in that sentence, if it is a likely cause.
    static func place(_ cause: String) -> String? {
        guard cause.hasPrefix("Likely cause: "), let a = cause.range(of: " it read "), let b = cause.range(of: ", which mentions ", range: a.upperBound..<cause.endIndex) else { return nil }
        return String(cause[a.upperBound..<b.lowerBound])
    }

    /// The end of a session's file, with what its helpers wrote beside it. Only files where agents keep their records.
    public static func read(_ path: String, home: String, limit: UInt64 = 3_000_000) -> Trail? {
        func real(_ p: String) -> String { URL(fileURLWithPath: p).resolvingSymlinksInPath().path }
        let p = real(path)
        guard p.hasSuffix(".jsonl"), [home + "/.claude/projects/", home + "/.codex/sessions/"].contains(where: { p.hasPrefix(real($0) + "/") }) else { return nil }
        var all = end(p, limit)
        let beside = URL(fileURLWithPath: String(p.dropLast(6)) + "/subagents")
        for f in recent([beside], within: 900).prefix(4) { all.append(UInt8(ascii: "\n")); all.append(end(f, limit / 3)) }
        return Trail(all)
    }
    private static func end(_ path: String, _ limit: UInt64) -> Data {
        guard let h = FileHandle(forReadingAtPath: path) else { return Data() }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > limit ? size - limit : 0)
        return (try? h.readToEnd()) ?? Data()
    }
    private static func recent(_ folders: [URL], within: Double) -> [String] {
        let limit = Date().addingTimeInterval(-within)
        var found: [(path: String, at: Date)] = []
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for f in files where f.pathExtension == "jsonl" {
                if let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d > limit { found.append((f.path, d)) }
            }
        }
        return found.sorted { $0.at > $1.at }.map(\.path)
    }
    /// Sessions of this agent that wrote something in the last minutes, newest first.
    public static func sessions(of agent: String, home: String) -> [String] {
        let fm = FileManager.default
        switch agent {
        case "Claude Code":
            let root = URL(fileURLWithPath: home + "/.claude/projects")
            return recent((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [], within: 300)
        case "Codex":
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX")
            day.dateFormat = "yyyy/MM/dd"
            return recent([0, -86400].map { URL(fileURLWithPath: home + "/.codex/sessions/" + day.string(from: Date().addingTimeInterval($0))) }, within: 300)
        default: return []
        }
    }
}
