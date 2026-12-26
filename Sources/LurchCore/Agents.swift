import CryptoKit
import Foundation

/// AI agents: programs that decide for themselves what to run.
public enum Agents {
    static let commands = ["claude": "Claude Code", "codex": "Codex", "gemini": "Gemini", "copilot": "Copilot", "cursor-agent": "Cursor",
                           "aider": "Aider", "goose": "Goose", "opencode": "OpenCode", "amp": "Amp"]
    static let apps = ["/Claude.app/": "Claude", "/Cursor.app/": "Cursor", "/Windsurf.app/": "Windsurf", "/Codex.app/": "Codex",
                       "/Antigravity.app/": "Antigravity"]

    /// The agent this program is, if it is one.
    public static func name(of p: Program) -> String? {
        if let a = apps.first(where: { p.path.contains($0.key) }) { return a.value }
        if p.path.contains("/claude/versions/") { return "Claude Code" }
        if let n = commands[p.name] { return n }
        func last(_ s: String) -> String { (s as NSString).lastPathComponent }
        if let first = p.arguments.first, p.maker != .apple, let n = commands[last(first)] { return n }
        // Many are scripts: node /opt/homebrew/bin/gemini
        guard ["node", "bun", "python3", "python", "Python"].contains(p.name), p.arguments.count > 1 else { return nil }
        return commands[last(p.arguments[1])]
    }

    /// Which kind of secret a path leads to.
    static func secret(_ argument: String, home: String) -> String? {
        // The Mac's disk doesn't care about capitals: ~/.SSH is ~/.ssh.
        let home = home.lowercased(), argument = argument.lowercased()
        guard argument.count < 1000, !argument.contains(where: \.isWhitespace) || argument.hasPrefix(home),
              let from = argument.firstIndex(where: { $0 == "/" || $0 == "~" }) else { return nil }
        var path = String(argument[from...])
        if path.hasPrefix("~/") { path = home + path.dropFirst() }
        guard path.hasPrefix(home + "/") else { return nil }
        let rel = String(path.dropFirst(home.count + 1)), name = (rel as NSString).lastPathComponent
        if rel.hasPrefix(".ssh/") {
            return name.hasSuffix(".pub") || name.hasPrefix("known_hosts") || ["config", "authorized_keys"].contains(name) ? nil : "your SSH keys"
        }
        if rel.hasPrefix("library/application support/google/chrome/") {
            return name.hasPrefix("login data") ? "the passwords saved in Chrome" : name.hasPrefix("cookies") ? "your Chrome sign-ins" : nil
        }
        return [("library/keychains/", "your keychain"), (".aws/credentials", "your Amazon cloud keys"), (".config/gcloud/", "your Google cloud keys"),
                (".gnupg/", "your encryption keys"), (".netrc", "your saved sign-ins"), (".config/gh/hosts.yml", "your GitHub sign-in")]
            .first { rel.hasPrefix($0.0) }?.1
    }

    /// The kind of secret this program was pointed at. `agent` started it, directly or through others.
    static func touched(_ p: Program, agent: String, home: String) -> String? {
        // A shell's own arguments are whole scripts; what it starts is looked at by itself.
        // An agent inside an agent answers for itself: what it starts is looked at.
        guard name(of: p) == nil, !Rules.shells.contains(p.name), !["ssh", "ssh-add", "ssh-keygen", "ssh-agent", "gpg", "aws", "gcloud", "gh"].contains(p.name) else { return nil }
        var args = Array(p.arguments.dropFirst())
        if ["scp", "sftp"].contains(p.name), let i = args.firstIndex(of: "-i"), i + 1 < args.count { args.removeSubrange(i...i + 1) }
        var what = args.lazy.compactMap { secret($0, home: home) }.first
        if p.name == "security", let verb = args.first, verb.hasPrefix("find-"), verb.hasSuffix("-password"), args.contains("-w") || args.contains("-g") {
            // Agents keep their own sign-in in the keychain.
            let own = agent.split(separator: " ").first?.lowercased() ?? "nobody"
            if !args.contains(where: { $0.lowercased().contains(own) }) { what = "a password in your keychain" }
        }
        return what
    }

    // MARK: .env files. Agents read them all day for good reasons, so they are no `secret`: reading one is only noted.

    public static let envFile = "an .env file"

    /// `.env`, `.env.local`, but no template.
    static func isEnv(_ name: String) -> Bool {
        let n = name.lowercased()
        guard n == ".env" || n.hasPrefix(".env.") else { return false }
        return !n.split(separator: ".").contains { ["example", "sample", "template"].contains($0) }
    }
    /// Whether this word of a command is a file of that kind here, and not an address.
    private static func isEnvPath(_ s: Substring) -> Bool {
        s.count < 1000 && !s.contains("://") && !s.contains(":") && isEnv(String(s.split(separator: "/").last ?? ""))
    }

    /// It was pointed at an .env file, for whatever reason.
    static func readsEnv(_ p: Program) -> Bool {
        guard name(of: p) == nil, !Rules.shells.contains(p.name), !Bait.harmless.contains(p.name) else { return false }
        var args = Array(p.arguments.dropFirst())
        // What to look for, not where.
        if ["grep", "egrep", "fgrep", "rg", "ag"].contains(p.name), let i = args.firstIndex(where: { !$0.hasPrefix("-") }) { args.remove(at: i) }
        var isLeftOut = false       // the word after --exclude
        for a in args {
            if isLeftOut { isLeftOut = false; continue }
            if a.hasPrefix("--exclude") || a.hasPrefix("--ignore") { isLeftOut = !a.contains("="); continue }
            if a.hasPrefix("http://") || a.hasPrefix("https://") { continue }
            if isEnvPath(a[...]) || a.split(whereSeparator: { $0 == "@" || $0 == "=" }).last.map(isEnvPath) == true { return true }
        }
        return false
    }

    /// It is about to send one to another computer. Fetching one, or leaving it out of a copy, is something else.
    static func sendsEnv(_ p: Program) -> Bool {
        let args = Array(p.arguments.dropFirst()), sites = Deed.sites(p.name, args)
        // Also when it's written without http://
        guard sites.isEmpty ? !args.contains(where: { Contacts.isHere(String($0.prefix { $0 != "/" })) }) : sites.contains(where: { !Contacts.isHere($0) }) else { return false }
        switch p.name {
        case "curl":
            return args.indices.contains { i in
                let a = args[i]
                if i > 0, ["-T", "--upload-file"].contains(args[i - 1]) { return isEnvPath(a[...]) }
                if a.hasPrefix("-T"), isEnvPath(a.dropFirst(2)) { return true }
                // -d @.env, -F file=@.env;type=text/plain, -F file=<.env
                return a.firstIndex(where: { $0 == "@" || $0 == "<" }).map { isEnvPath(a[a.index(after: $0)...].prefix { $0 != ";" }) } ?? false
            }
        case "wget":
            return args.indices.contains { i in
                ["--post-file", "--body-file"].contains { args[i].hasPrefix($0 + "=") && isEnvPath(args[i].dropFirst($0.count + 1)) || i > 0 && args[i - 1] == $0 && isEnvPath(args[i][...]) }
            }
        case "nc", "ncat": return args.contains { isEnvPath($0[...]) }
        case "scp", "rsync":
            // The last word is where to, the others are what.
            let long: Set<String> = ["--exclude", "--include", "--filter", "--exclude-from", "--include-from", "--files-from", "--rsh"]
            let short: Set<Character> = p.name == "scp" ? ["c", "D", "F", "i", "J", "l", "o", "P", "S", "X"] : ["e", "f"]
            var words: [String] = [], i = 0
            while i < args.count {
                let a = args[i]
                if a.hasPrefix("--") { i += long.contains(a) ? 2 : 1; continue }
                if a.hasPrefix("-") { i += a.last.map(short.contains) == true ? 2 : 1; continue }
                words.append(a)
                i += 1
            }
            guard let to = words.popLast(), to.hasPrefix("rsync://") || to.hasPrefix("scp://") || to.firstIndex(of: ":").map({ !to[..<$0].contains("/") }) == true else { return false }
            return words.contains { isEnvPath($0[...]) }
        default: return false
        }
    }

    public static func check(_ p: Program, agent: String, home: String) -> Finding? {
        guard let what = touched(p, agent: agent, home: home) else {
            guard name(of: p) == nil, sendsEnv(p) else { return nil }
            var f = Finding(kind: .agentSecrets, program: p.path, title: "\(agent) may be sending out \(envFile)",
                body: "It started \(p.name), which was pointed at \(envFile). Those often hold keys and passwords.",
                advice: "If you asked for this, choose Allow. If not, a web page or file may have tricked it: choose Stop It, end the agent's session, and replace the keys in that file.",
                key: "agentSecrets|\(agent)|\(p.name)|\(envFile)")
            // Not the file: every other page mentions one.
            f.needles = Deed.sites(p.name, Array(p.arguments.dropFirst()))
            return f
        }
        let sends = ["curl", "wget", "nc", "ncat", "scp", "sftp", "rsync"].contains(p.name)
        var f = Finding(kind: .agentSecrets, program: p.path,
            title: sends ? "\(agent) may be sending out \(what)" : "\(agent) is reaching for \(what)",
            body: "It started \(p.name), which was pointed at \(what).",
            advice: "If you asked for this, choose Allow. If not, a web page or file may have tricked it: choose Stop It, end the agent's session, and replace those keys or passwords.",
            key: "agentSecrets|\(agent)|\(p.name)|\(what)")
        f.needles = Deed.sites(p.name, Array(p.arguments.dropFirst())) + p.arguments.compactMap { a in secret(a, home: home).map { _ in a.split(separator: "/").suffix(2).joined(separator: "/") } }
        return f
    }
}

/// A program or service that an agent was given, or a command it runs by itself.
public struct AgentTool: Codable, Equatable {
    public var agent: String
    public var file: String
    public var name: String
    public var runs: String         // the program's name or the service's host, never the arguments: they can hold keys
    public var mark: String         // changes when anything about it changes
    public var id: String { "\(file)|\(name)" }

    /// Where agents keep them, in the home folder.
    public static let places: [(file: String, agent: String)] = [("/.claude.json", "Claude Code"), ("/.claude/settings.json", "Claude Code"), ("/.cursor/mcp.json", "Cursor"),
                                ("/.gemini/settings.json", "Gemini"), ("/Library/Application Support/Claude/claude_desktop_config.json", "Claude"),
                                ("/.codex/config.toml", "Codex")]

    /// The mark a hook with this command has.
    public static func mark(ofHook command: String) -> String { mark(command) }
    static func mark(_ x: Any) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: x, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
        return SHA256.hash(data: d).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
    static func brief(_ command: String) -> String {
        (command.split(whereSeparator: \.isWhitespace).first.map(String.init) as NSString?)?.lastPathComponent ?? "something"
    }

    /// Reads the settings files of Claude, Claude Code, Cursor and Gemini.
    public static func read(json: [String: Any], agent: String, file: String) -> [AgentTool] {
        var out: [String: AgentTool] = [:]
        func add(_ servers: Any?) {
            for (name, s) in servers as? [String: [String: Any]] ?? [:] {
                let runs = (s["command"] as? String).map(brief) ?? (s["url"] as? String ?? s["httpUrl"] as? String).map(Rules.host) ?? "something"
                // Only what it runs: some agents write notes of their own beside it.
                let mark = mark(["command", "args", "url", "httpUrl"].map { s[$0] ?? "" })
                let t = AgentTool(agent: agent, file: file, name: name, runs: runs, mark: mark)
                out[t.id + mark] = t
            }
        }
        add(json["mcpServers"])
        for p in (json["projects"] as? [String: [String: Any]] ?? [:]).values { add(p["mcpServers"]) }
        for (event, groups) in json["hooks"] as? [String: [[String: Any]]] ?? [:] {
            for h in groups.flatMap({ $0["hooks"] as? [[String: Any]] ?? [] }) {
                guard let c = h["command"] as? String else { continue }
                let t = AgentTool(agent: agent, file: file, name: "\(event) hook", runs: brief(c), mark: mark(c))
                out[t.id + t.mark] = t
            }
        }
        return out.values.sorted { ($0.id, $0.mark) < ($1.id, $1.mark) }
    }

    /// Codex keeps its tools in a TOML file; this reads just the parts about them.
    public static func read(toml: String, agent: String, file: String) -> [AgentTool] {
        var parts: [String: [String]] = [:], current: String?
        for raw in toml.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                let name = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                current = name.hasPrefix("mcp_servers.") ? String(name.dropFirst(12)).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) : nil
                if current?.contains(".") == true { current = nil }      // settings of a tool, such as its environment
                if let c = current { parts[c] = [] }
            } else if let c = current, ["command", "args", "url"].contains(where: { line.hasPrefix($0) }) { parts[c]?.append(line) }
        }
        return parts.sorted { $0.key < $1.key }.map { name, lines in
            func value(_ key: String) -> String? {
                lines.first { $0.hasPrefix(key) }?.split(separator: "=", maxSplits: 1).last?.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            }
            return AgentTool(agent: agent, file: file, name: name, runs: value("command").map(brief) ?? value("url").map(Rules.host) ?? "something", mark: mark(lines))
        }
    }

    public func finding(changed: Bool) -> Finding {
        Finding(kind: .agentTool, program: file, title: changed ? "One of \(agent)'s tools was changed" : "\(agent) was given a new tool",
                body: "“\(name)” now runs \(runs) when \(agent) works, with what \(agent) may do.",
                advice: "This is normal if you just added it. If you didn't, something is trying to use your agent against you: choose Show in Finder and take it out of that file.",
                key: "agentTool|\(id)|\(mark)")
    }
}
