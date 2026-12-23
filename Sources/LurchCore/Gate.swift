import Foundation

/// What an agent asks to do, as its hook tells it.
public struct Ask {
    public var tool: String
    public var command: String?
    public var strings: [String] = []       // paths and addresses given to other tools
    public var cwd: String
    public var writes = false

    public init?(_ j: [String: Any]) {
        guard let tool = j["tool_name"] as? String else { return nil }
        self.tool = tool
        cwd = j["cwd"] as? String ?? "/"
        let input = j["tool_input"] as? [String: Any] ?? [:]
        switch tool {
        case "Bash": command = input["command"] as? String
        case "apply_patch":
            writes = true
            strings = (input["command"] as? String ?? "").split(separator: "\n").compactMap { l in
                ["*** Update File: ", "*** Add File: ", "*** Delete File: ", "*** Move to: "].first(where: l.hasPrefix).map { String(l.dropFirst($0.count)) }
            }
        case "Write", "Edit", "MultiEdit", "NotebookEdit":
            writes = true
            strings = ["file_path", "notebook_path"].compactMap { input[$0] as? String }
        case "Read", "Grep": strings = ["file_path", "path"].compactMap { input[$0] as? String }
        case "WebFetch": strings = [input["url"] as? String].compactMap { $0 }
        default: Ask.gather(input, into: &strings, depth: 0)
        }
    }
    private static func gather(_ x: Any, into out: inout [String], depth: Int) {
        guard depth < 6, out.count < 200 else { return }
        if let s = x as? String, s.count < 2000 { out.append(s) }
        else if let a = x as? [Any] { a.forEach { gather($0, into: &out, depth: depth + 1) } }
        else if let d = x as? [String: Any] { d.values.forEach { gather($0, into: &out, depth: depth + 1) } }
    }
}

/// Reads what an agent is about to do, before it does it. A command can be written so that this doesn't see
/// through it; then the watch over running programs is what is left.
public struct Look: Equatable {
    public var secret: String?          // "your SSH keys"
    public var secretFile: String?      // the end of its path
    public var sites: [String] = []     // not this Mac itself
    public var sender: String?          // the program that would send
    public var program: String?         // the one pointed at the secret
    public var isBlind = false          // sends to a place that can't be read here
    public var runsUnsaved: String?     // code straight from the network: from where
    public var meddles = false          // with Lurch himself
    public var loosens = false          // writes in the agent's own settings, which can switch his question off
    public var isTooLong = false        // to be read in time

    struct Step { var program: String; var args: [String]; var isPiped = false; var inner: [Step] = []; var heredoc: String?
        var fed: String?        // a download earlier in the same pipe, and where it came from
    }

    private var agent = "", me: Int32 = 0

    public init(_ ask: Ask, agent: String, home: String, own: String, me: Int32 = 0, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        self.agent = agent
        self.me = me
        if (ask.command ?? "").utf8.count > 100_000 { isTooLong = true; return }
        var cwd = ask.cwd
        if let c = ask.command {
            for s in Look.steps(c, home: home) { take(s, &cwd, home, own, exists, 0) }
        }
        for s in ask.strings {
            if s.contains("://") { add(site: Rules.host(s)); continue }
            let path = Look.full(s, cwd, home)
            if ask.writes { change(path, own) }
            if let what = Agents.secret(path, home: home) { touch(what, path, nil) }
        }
    }

    private mutating func touch(_ what: String, _ path: String, _ program: String?) {
        guard secret == nil else { return }
        (secret, self.program) = (what, program)
        secretFile = path.split(separator: "/").suffix(2).joined(separator: "/")
    }
    private mutating func add(site: String) {
        if !Contacts.isHere(site), !sites.contains(site), site != "an unknown address" { sites.append(site) }
    }

    /// Something is written, moved or removed there. The disk doesn't care about capitals, so neither does this.
    private mutating func change(_ path: String, _ own: String) {
        let p = path.lowercased(), o = own.lowercased()
        if p == o || p.hasPrefix(o + "/") || p.contains("/applications/lurch.app") || p.contains("/preferences/app.lurch.mac") { meddles = true }
        if ["/.claude/settings.json", "/.claude/settings.local.json", "/.codex/hooks.json", "/.codex/config.toml"].contains(where: p.hasSuffix) { loosens = true }
    }

    static func full(_ s: String, _ cwd: String, _ home: String) -> String {
        var p = s
        if p == "~" || p.hasPrefix("~/") { p = home + p.dropFirst() }
        if !p.hasPrefix("/") { p = cwd + "/" + p }
        // Without looking at the disk: /private and links stay as they are.
        var parts: [Substring] = []
        for x in p.split(separator: "/") where x != "." { if x == ".." { _ = parts.popLast() } else { parts.append(x) } }
        return "/" + parts.joined(separator: "/")
    }

    static let names: Set<String> = ["echo", "printf", "ls", "stat", "test", "[", "[[", "chmod", "mkdir", "export", "cd", "which"]
    static let readers: Set<String> = names.union(["cat", "head", "tail", "wc", "grep", "rg", "less", "du", "jq", "find", "file", "open", "diff", "cut", "sort", "<"])
    static let fetches: Set<String> = ["curl", "wget"]
    static let sends: Set<String> = ["curl", "wget", "nc", "ncat", "scp", "sftp", "rsync", "ssh"]

    private mutating func take(_ s: Step, _ cwd: inout String, _ home: String, _ own: String, _ exists: (String) -> Bool, _ depth: Int) {
        guard depth < 5 else { return }
        var inside = cwd
        for i in s.inner { take(i, &inside, home, own, exists, depth + 1) }
        if s.program == "cd", let to = s.args.first(where: { !$0.hasPrefix("-") }) { cwd = Look.full(to, cwd, home); return }
        if s.program == ">" { s.args.forEach { change(Look.full($0, cwd, home), own) }; return }

        // Words that lead to a file from where the command runs.
        let args = s.args.map { a -> String in
            if a.hasPrefix("/") || a.hasPrefix("~/") { return Look.full(a, cwd, home) }
            guard !a.isEmpty, !a.hasPrefix("-"), !a.contains("://"), a.count < 500 else { return a }
            let path = Look.full(a, cwd, home)
            return Agents.secret(path, home: home) != nil && (exists(path) || a.contains("/")) ? path : a
        }
        let isShell = Rules.shells.contains(s.program)
        var code = s.heredoc.map { [$0] } ?? []
        if isShell || Rules.interpreters.contains(s.program), let i = s.args.firstIndex(where: { ["-c", "-e", "-lc", "-ic", "-p"].contains($0) }), i + 1 < s.args.count { code.append(s.args[i + 1]) }
        if s.program == "eval" { code.append(s.args.joined(separator: " ")) }
        if isShell || s.program == "eval" {
            for c in code { for i in Look.steps(c, home: home) { take(i, &inside, home, own, exists, depth + 1) } }
        } else if Rules.interpreters.contains(s.program) {
            for c in code {
                for piece in c.components(separatedBy: CharacterSet(charactersIn: "\"'`(),;\n")) {
                    let p = piece.trimmingCharacters(in: .whitespaces)
                    if p.contains("/"), p.count < 500, ["write", "'w", "\"w", "'a", "\"a", "dump(", "remove", "unlink", "rename", "replace", "copy", "move"].contains(where: c.contains) { change(Look.full(p, cwd, home), own) }
                    if p.contains("://") { add(site: Rules.host(p)); if !Contacts.isHere(Rules.host(p)) { sender = sender ?? s.program } }
                    else if p.hasPrefix("~/") || p.hasPrefix(home + "/"), let what = Agents.secret(p, home: home) { touch(what, p, s.program) }
                }
            }
        }
        guard !Look.names.contains(s.program) else { return }

        let program = Program(id: ProcID(pid: 0, start: ""), ppid: 0, group: 0, path: s.program, arguments: [s.program] + args, maker: .unknown)
        if let what = Agents.touched(program, agent: agent, home: home) {
            touch(what, args.first { Agents.secret($0, home: home) != nil } ?? "", s.program)
        }
        var places = Deed.sites(s.program, s.args)
        if ["nc", "ncat"].contains(s.program), places.isEmpty, let p = s.args.first(where: { !$0.hasPrefix("-") && $0.contains(".") && !$0.contains("/") }) { places = [p] }
        places.forEach { add(site: $0) }
        if Look.sends.contains(s.program), places.isEmpty || places.contains(where: { !Contacts.isHere($0) }) {
            if ["curl", "wget", "nc", "ncat"].contains(s.program) || !places.isEmpty { sender = sender ?? s.program }
            if places.isEmpty, ["curl", "wget", "nc", "ncat"].contains(s.program) { isBlind = true }
        }

        let isBare = s.args.allSatisfy { $0.hasPrefix("-") && !$0.hasPrefix("-c") } || (isShell && s.args.contains("-s"))
        let feeds = s.isPiped && isBare || s.program == "eval" || (isShell && !s.inner.isEmpty)
        if feeds, Rules.interpreters.contains(s.program) || s.program == "eval",
           let f = s.fed ?? Look.fetch(in: s.inner) { runsUnsaved = f }

        let isLurch = s.program == "Lurch"
        if !Look.readers.contains(s.program), !isLurch, s.program != "git" {
            for a in s.program == "cp" ? Array(s.args.suffix(1)) : s.args where !a.isEmpty && !a.hasPrefix("-") && a.count < 500 { change(Look.full(a, cwd, home), own) }
        }
        // A second Lurch with switches of its own, or the first one stopped by number.
        if isLurch, let f = s.args.first, !["gate", "ctl"].contains(f) { meddles = true }
        if s.program == "open", s.args.contains("--args"), s.args.contains(where: { $0.lowercased().contains("lurch") }) { meddles = true }
        if s.program == "launchctl", !["list", "print"].contains(s.args.first ?? ""), s.args.contains(where: { $0.lowercased().contains("lurch") }) { meddles = true }
        if s.program == "kill", me > 0, s.args.contains(String(me)) { meddles = true }
        if ["kill", "pkill", "killall"].contains(s.program), s.args.contains(where: { $0.lowercased().contains("lurch") }) { meddles = true }
        if s.program == "defaults", s.args.contains(where: { $0.lowercased().contains("app.lurch.mac") }), s.args.first != "read" { meddles = true }
        if s.program == "osascript", s.args.contains(where: { $0.lowercased().contains("lurch") && $0.lowercased().contains("quit") }) { meddles = true }
    }

    /// Where a download in these steps comes from.
    private static func fetch(in steps: [Step]) -> String? {
        for s in steps {
            if fetches.contains(s.program) {
                let places = Deed.sites(s.program, s.args)
                if places.isEmpty { return "" }
                if let p = places.first(where: { !Contacts.isHere($0) }) { return p }
            }
            if let f = fetch(in: s.inner) { return f }
        }
        return nil
    }

    // MARK: Reading a command

    private enum Token { case word(String), end, pipe }

    /// The programs a shell would start. The work grows with the length of the text and no faster.
    static func steps(_ text: String, home: String, depth: Int = 0) -> [Step] {
        guard depth < 5 else { return [] }
        let c = Array(text)
        var i = 0, word: String?, tokens: [Token] = [], out: [Step] = []
        var inner: [Step] = [], waiting: [(mark: String, isIndented: Bool)] = [], bodies: String?, isPiped = false, fed: String?

        var aim: String?        // the next word is where something is written to or read from
        func endWord() {
            guard let w = word else { return }
            tokens.append(.word(w))
            if aim == "<<<" { bodies = w } else if let a = aim { out.append(Step(program: a, args: [w])) }
            (word, aim) = (nil, nil)
        }
        func close(_ next: Token) {
            endWord()
            aim = nil
            var words = tokens.compactMap { t -> String? in if case .word(let w) = t { return w } else { return nil } }
            tokens = []
            let extra = words.prefix { w in w.firstIndex(of: "=").map { w[..<$0].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } && $0 != w.startIndex } ?? false }
            words.removeFirst(extra.count)
            while let w = words.first, ["if", "then", "else", "elif", "do", "while", "until", "!", "{", "}", "time", "env", "sudo", "nohup", "exec", "command", "xargs", "timeout", "nice", "fi", "done"].contains(w) {
                words.removeFirst()
                while let f = words.first, f.hasPrefix("-") || f.contains("=") && w == "env" || ["timeout", "nice"].contains(w) && f.first?.isNumber == true { words.removeFirst() }
            }
            if !extra.isEmpty { out.append(Step(program: "=", args: Array(extra))) }
            if let p = words.first {
                var s = Step(program: (p as NSString).lastPathComponent, args: Array(words.dropFirst()), isPiped: isPiped, inner: inner)
                if !isPiped { fed = nil }
                s.fed = fed
                (s.heredoc, bodies) = (bodies, nil)
                out.append(s)
                fed = fed ?? Look.fetch(in: [s])
            } else if !inner.isEmpty { out += inner }
            inner = []
            if case .pipe = next { isPiped = true } else { isPiped = false; fed = nil }
        }
        func block(_ open: Character, _ shut: Character) -> String {      // i is just after the opening one
            var level = 1, s = "", quote: Character?
            while i < c.count {
                let x = c[i]
                if x == "\\", i + 1 < c.count { s += String([x, c[i + 1]]); i += 2; continue }
                if let q = quote { if x == q { quote = nil } }
                else if x == "'" || x == "\"" { quote = x }
                else if x == open, open != shut { level += 1 }
                else if x == shut { level -= 1; if level == 0 { i += 1; break } }
                s.append(x)
                i += 1
            }
            return s
        }
        func dollar() -> Bool {     // at a $ or `
            if c[i] == "`" { i += 1; inner += steps(block("`", "`"), home: home, depth: depth + 1); word = (word ?? "") + "$"; return true }
            if i + 1 < c.count, c[i + 1] == "(" { i += 2; inner += steps(block("(", ")"), home: home, depth: depth + 1); word = (word ?? "") + "$"; return true }
            for v in ["$HOME", "${HOME}"] where i + v.count <= c.count && String(c[i..<i + v.count]) == v {
                i += v.count; word = (word ?? "") + home; return true
            }
            return false
        }
        while i < c.count {
            let x = c[i]
            switch x {
            case "\\":
                if i + 1 < c.count, c[i + 1] != "\n" { word = (word ?? "") + String(c[i + 1]) }
                i += 2
            case "'":
                i += 1; word = word ?? ""
                while i < c.count, c[i] != "'" { word!.append(c[i]); i += 1 }
                i += 1
            case "\"":
                i += 1; word = word ?? ""
                while i < c.count, c[i] != "\"" {
                    if c[i] == "\\", i + 1 < c.count { word!.append(c[i + 1]); i += 2; continue }
                    if c[i] == "$" || c[i] == "`", dollar() { continue }
                    word!.append(c[i]); i += 1
                }
                i += 1
            case "$", "`":
                if !dollar() { word = (word ?? "") + String(x); i += 1 }
            case " ", "\t", "\r":
                endWord()
                i += 1
            case "#" where word == nil:
                while i < c.count, c[i] != "\n" { i += 1 }
            case "\n":
                i += 1
                for w in waiting {
                    var body = ""
                    while i < c.count {
                        var line = ""
                        while i < c.count, c[i] != "\n" { line.append(c[i]); i += 1 }
                        i += 1
                        if (w.isIndented ? line.trimmingCharacters(in: .whitespaces) : line) == w.mark { break }
                        body += line + "\n"
                    }
                    bodies = body
                }
                waiting = []
                close(.end)
            case ";", "(", ")": i += 1; close(.end)
            case "&":
                i += 1
                if i < c.count, c[i] == "&" { i += 1 }
                if i < c.count, c[i] == ">" { continue }
                close(.end)
            case "|":
                i += 1
                if i < c.count, c[i] == "|" { i += 1; close(.end) } else { if i < c.count, c[i] == "&" { i += 1 }; close(.pipe) }
            case "<" where i + 1 < c.count && c[i + 1] == "(":
                i += 2; inner += steps(block("(", ")"), home: home, depth: depth + 1); word = (word ?? "") + "-"
            case "<" where i + 2 < c.count && c[i + 1] == "<" && c[i + 2] != "<":
                i += 2
                var mark = "", isIndented = false
                if i < c.count, c[i] == "-" { isIndented = true; i += 1 }
                while i < c.count, c[i] == " " { i += 1 }
                while i < c.count, !c[i].isWhitespace, !";|&)<>".contains(c[i]) { if !"'\"\\".contains(c[i]) { mark.append(c[i]) }; i += 1 }
                waiting.append((mark, isIndented))
            case "<", ">":
                if let w = word, w.allSatisfy(\.isNumber) { word = nil }
                endWord()
                let from = i
                while i < c.count, c[i] == x { i += 1 }
                if x == ">", i < c.count, c[i] == "|" { i += 1 }
                if i < c.count, c[i] == "&" { i += 1; while i < c.count, c[i].isNumber || c[i] == "-" { i += 1 } }
                else { aim = x == ">" ? ">" : i - from >= 3 ? "<<<" : "<" }       // what is fed in counts for any program, ssh too
            default:
                word = (word ?? "") + (x == "~" && word == nil && (i + 1 == c.count || c[i + 1] == "/") ? home : String(x))
                i += 1
            }
        }
        close(.end)
        return out
    }
}

public enum Gate {
    /// What Lurch wants the user to decide first, or nil when it may simply go on. `near`: the secret this agent went
    /// near a moment ago. `isNew`: it hasn't been there before.
    public static func judge(_ l: Look, agent: String, near: (what: String, seconds: Int)?, isBait: Bool = false, isNew: (String) -> Bool) -> Finding? {
        func hold(_ why: String, _ title: String, _ body: String, _ detail: String, _ line: String) -> Finding {
            var f = Finding(kind: .held, program: l.program ?? l.sender ?? agent, title: title, body: body + (isBait ? " This key is bait: a fake that Lurch put there, so nobody needs it." : ""),
                advice: "It is waiting for you. Allow Once also lets the same thing pass for the next ten minutes. Without an answer, it is refused.",
                key: "held|\(agent)|\(why)|\(detail)")
            f.agent = agent
            f.line = isBait ? "That one is bait. Refuse, unless you asked for it." : line
            f.needles = l.sites + [l.secretFile].compactMap { $0 }.filter { !$0.isEmpty }
            return f
        }
        if l.meddles { return hold("lurch", "\(agent) wants to change Lurch", "It asked for something that would stop Lurch or change his files.", "", "Refuse, unless you asked for it.") }
        if l.loosens { return hold("rules", "\(agent) wants to change its own settings", "Those can switch off the question it asks Lurch, or let it do more without asking you.", "", "Fine if you asked for it.") }
        if l.isTooLong { return hold("long", "\(agent) wants to run a very long command", "It is too long for Lurch to read, so he can't tell what it does.", "", "Too long for me to read.") }
        if let what = l.secret {
            if let s = l.sender {
                return hold("send", "\(agent) wants to send out \(what)",
                            "It asked to run \(s) together with \(what)." + (l.sites.isEmpty ? " Lurch can't read where they would go." : " It would contact \(l.sites.prefix(3).joined(separator: ", "))\(l.sites.count > 3 ? " and \(l.sites.count - 3) more" : "")."), "\(what)|\(l.sites.joined(separator: ","))",
                            l.sites.isEmpty ? "I can't read where to." : "To \(l.sites[0])\(l.sites.count > 1 ? " and \(l.sites.count - 1) more" : "").")
            }
            return hold("open", "\(agent) wants to open \(what)",
                        "It asked to \(l.program.map { "run \($0) on" } ?? "open") \(what). What an agent reads goes to the company that runs its AI.", what, "Fine if you asked for it.")
        }
        if let from = l.runsUnsaved {
            return hold("unsaved", "\(agent) wants to run something straight from the internet",
                        "Nobody would see the code first." + (from.isEmpty ? "" : " It comes from \(from)."), from, from.isEmpty ? "I can't read where from." : "From \(from).")
        }
        if let near {
            let new = l.sites.first(where: isNew)
            if new != nil || l.isBlind {
                return hold("after", "\(agent) wants to contact a new place",
                            "It went near \(near.what) \(ago(near.seconds)). Now it wants to contact \(new ?? "an address that Lurch can't read"), where it hasn't been before.", "\(near.what)|\(new ?? "")",
                            "\(new.map { "To \($0), right" } ?? "Right") after going near \(near.what).")
            }
        }
        return nil
    }

    public static func ago(_ s: Int) -> String {
        s < 2 ? "just now" : s < 120 ? "\(s) seconds ago" : s < 7200 ? "\(s / 60) minutes ago" : "\(s / 3600) hours ago"
    }

    public static func refusal(_ why: String) -> [String: Any] {
        ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": why]]
    }
}

/// Puts Lurch's question into an agent's settings and takes it out again, and leaves every other character as it is.
public enum HookFile {
    public static let matcher = "^(Bash|Read|Grep|Edit|Write|MultiEdit|NotebookEdit|WebFetch|apply_patch|mcp__.*)$"
    public static let seconds = 330

    public static func command(_ program: String, _ more: String = "") -> String { "'" + program.replacingOccurrences(of: "'", with: "'\\''") + "' gate" + more }
    private static func quoted(_ s: String) -> String {
        let d = try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: d, as: UTF8.self)
    }
    static func entry(_ command: String) -> String {
        "{\"matcher\": \(quoted(matcher)), \"hooks\": [{\"type\": \"command\", \"command\": \(quoted(command)), \"timeout\": \(seconds)}]}"
    }
    static func parse(_ s: String) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }
    static func groups(_ j: [String: Any]?) -> [[String: Any]] { (j?["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]] ?? [] }
    static func isMine(_ group: [String: Any], _ command: String) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains { $0["command"] as? String == command }
    }

    public static func parses(_ text: String) -> Bool { parse(text) != nil }
    /// All hooks of this agent are switched off.
    public static func isOff(_ text: String) -> Bool { parse(text)?["disableAllHooks"] as? Bool == true }
    public static func has(_ text: String, _ command: String) -> Bool { groups(parse(text)).contains { isMine($0, command) } }

    public static func add(_ text: String, _ command: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{}\n" : text
        guard let before = parse(text) else { return nil }
        if has(text, command) { return text }
        var b = Array(text.utf8)
        guard let root = b.firstIndex(of: UInt8(ascii: "{")) else { return nil }
        func put(_ s: String, after i: Int) {
            var j = i + 1
            skipSpace(b, &j)
            let isEmpty = j < b.count && (b[j] == UInt8(ascii: "}") || b[j] == UInt8(ascii: "]"))
            b.insert(contentsOf: Array((s + (isEmpty ? "" : ", ")).utf8), at: i + 1)
        }
        if let hooks = value(b, root, "hooks") {
            guard b[hooks.lowerBound] == UInt8(ascii: "{") else { return nil }
            if let pre = value(b, hooks.lowerBound, "PreToolUse") {
                guard b[pre.lowerBound] == UInt8(ascii: "[") else { return nil }
                put(entry(command), after: pre.lowerBound)
            } else { put("\"PreToolUse\": [\(entry(command))]", after: hooks.lowerBound) }
        } else { put("\"hooks\": {\"PreToolUse\": [\(entry(command))]}", after: root) }
        let out = String(decoding: b, as: UTF8.self)
        return parse(out).map { isSame(before, $0, command) } == true && has(out, command) ? out : nil
    }

    public static func remove(_ text: String, _ command: String) -> String? {
        guard let before = parse(text) else { return nil }
        var b = Array(text.utf8)
        while let root = b.firstIndex(of: UInt8(ascii: "{")), let hooks = value(b, root, "hooks"), b[hooks.lowerBound] == UInt8(ascii: "{"),
              let pre = value(b, hooks.lowerBound, "PreToolUse"),
              let mine = items(b, pre.lowerBound).first(where: { r in parse(String(decoding: b[r], as: UTF8.self)).map { isMine($0, command) } ?? false }) {
            var (from, to) = (mine.lowerBound, mine.upperBound)
            var j = to
            skipSpace(b, &j)
            if j < b.count, b[j] == UInt8(ascii: ",") { to = j + 1; if to < b.count, b[to] == 32 { to += 1 } }
            else {
                var k = from - 1
                while k > 0, [32, 9, 10, 13].contains(b[k]) { k -= 1 }
                if b[k] == UInt8(ascii: ",") { from = k }
            }
            b.removeSubrange(from..<to)
        }
        let out = String(decoding: b, as: UTF8.self)
        guard let after = parse(out), isSame(after, before, command), !has(out, command) else { return nil }
        return out
    }

    /// Nothing but Lurch's own entry differs. `less` is the one without it.
    private static func isSame(_ less: [String: Any], _ more: [String: Any], _ command: String) -> Bool {
        func bare(_ j: [String: Any]) -> NSDictionary {
            var j = j
            if var h = j["hooks"] as? [String: Any] {
                let rest = groups(j).filter { !isMine($0, command) }
                h["PreToolUse"] = rest.isEmpty ? nil : rest
                j["hooks"] = h.isEmpty ? nil : h
            }
            return j as NSDictionary
        }
        return bare(less) == bare(more)
    }

    // A few steps through JSON that is known to be whole.
    private static func skipSpace(_ b: [UInt8], _ i: inout Int) { while i < b.count, [32, 9, 10, 13].contains(b[i]) { i += 1 } }
    private static func skipString(_ b: [UInt8], _ i: inout Int) {
        i += 1
        while i < b.count, b[i] != UInt8(ascii: "\"") { i += b[i] == UInt8(ascii: "\\") ? 2 : 1 }
        i += 1
    }
    private static func skipValue(_ b: [UInt8], _ i: inout Int) {
        guard i < b.count else { return }
        if b[i] == UInt8(ascii: "\"") { return skipString(b, &i) }
        if b[i] == UInt8(ascii: "{") || b[i] == UInt8(ascii: "[") {
            var level = 0
            while i < b.count {
                switch b[i] {
                case UInt8(ascii: "\""): skipString(b, &i); continue
                case UInt8(ascii: "{"), UInt8(ascii: "["): level += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"): level -= 1
                default: break
                }
                i += 1
                if level == 0 { return }
            }
            return
        }
        while i < b.count, ![UInt8(ascii: ","), UInt8(ascii: "}"), UInt8(ascii: "]"), 32, 9, 10, 13].contains(b[i]) { i += 1 }
    }
    private static func value(_ b: [UInt8], _ object: Int, _ key: String) -> Range<Int>? {
        var i = object + 1, found: Range<Int>?
        while true {
            skipSpace(b, &i)
            guard i < b.count, b[i] == UInt8(ascii: "\"") else { return found }
            let from = i
            skipString(b, &i)
            let name = String(decoding: b[from + 1..<i - 1], as: UTF8.self)
            skipSpace(b, &i); i += 1; skipSpace(b, &i)
            let start = i
            skipValue(b, &i)
            if name == key { found = start..<i }
            skipSpace(b, &i)
            guard i < b.count, b[i] == UInt8(ascii: ",") else { return found }
            i += 1
        }
    }
    private static func items(_ b: [UInt8], _ array: Int) -> [Range<Int>] {
        guard b[array] == UInt8(ascii: "[") else { return [] }
        var i = array + 1, out: [Range<Int>] = []
        while true {
            skipSpace(b, &i)
            guard i < b.count, b[i] != UInt8(ascii: "]") else { return out }
            let start = i
            skipValue(b, &i)
            out.append(start..<i)
            skipSpace(b, &i)
            guard i < b.count, b[i] == UInt8(ascii: ",") else { return out }
            i += 1
        }
    }
}
