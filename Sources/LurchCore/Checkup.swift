import Foundation

/// What an AI agent on this Mac could reach, judged by file names, places and agent settings.
/// It lists folders and reads the agents' settings. There is no way in here to open anything else.
public enum Checkup {
    public struct Entry: Equatable {
        public var name: String, isFolder: Bool
        public init(_ name: String, isFolder: Bool = false) { (self.name, self.isFolder) = (name, isFolder) }
    }
    public enum Listing: Equatable { case entries([Entry]), missing, refused }
    public enum Reading: Equatable { case data(Data), missing, refused }

    /// How it sees the disk. Passed in, so a test can see what was asked for.
    public struct Eyes {
        public var list: (String) -> Listing        // files and folders, without links to folders
        public var settings: (String) -> Reading    // only ever asked for the agents' settings files
        public var clock: () -> Double
        public init(list: @escaping (String) -> Listing, settings: @escaping (String) -> Reading, clock: @escaping () -> Double) {
            (self.list, self.settings, self.clock) = (list, settings, clock)
        }
    }

    public struct Line: Equatable, Identifiable {
        public var id: String { title }
        public var title: String
        public var note: String?
        public var names: [String] = []     // for the window only
        public var advice: String
        var plain: String                   // for the summary: no names of anything
    }

    public struct Report: Equatable {
        public var secrets: [Line] = [], tools: [Line] = [], questions: [Line] = []
        public var agents: [String] = []    // whose permission settings were read
        public var projects = 0
        public var leftOut: [String] = []      // folders macOS asks about, not searched yet
        public var gaps: [String] = []      // what couldn't be looked at
        var plainGaps: [String] = []

        public var noSecrets: String { "I found none where I look: SSH, Amazon, Google and GitHub keys, .netrc, .gnupg, Chrome, and .env files in Git projects." }
        public var noTools: String { "I found none in the settings of Claude, Claude Code, Codex, Cursor and Gemini." }
        public var noQuestions: String {
            agents.isEmpty ? "I found no settings of Claude Code, Codex or Gemini that I could read." : "Nothing in the settings of \(agents.joined(separator: ", ")) switches them off."
        }
        public static let unseen = "A mode chosen on the command line can't be seen, nor can settings inside a project. Newer versions of Claude Code may let another AI answer when nothing is set. I read this for Claude Code, Codex and Gemini only."
        public static let limit = "Judged by file names, places and settings. No secret was opened and nothing was sent. There may be more that I don't know of."
        public var searched: String { "Looked for .env files in \(count(projects, "Git project")) in your home folder, but not in Downloads." }

        /// Counts only: no file, project, tool, agent or user names.
        public var summary: String {
            func part(_ title: String, _ lines: [Line]) -> String { title + "\n" + (lines.isEmpty ? "- none found" : lines.map { "- " + $0.plain }.joined(separator: "\n")) }
            var all = ["Checkup by Lurch: what an AI agent on this Mac could reach", part("Secrets within reach", secrets), part("Tools and hooks", tools), part("Permission questions switched off", questions),
                       searched]
            if !plainGaps.isEmpty { all.append(plainGaps.joined(separator: "\n")) }
            return (all + [Report.limit]).joined(separator: "\n\n") + "\n"
        }
    }

    /// While he looks again, the window still shows what he found before: that would be copied as if it were new.
    public static func canCopy(_ r: Report?, isLooking: Bool) -> Bool { r != nil && !isLooking }

    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }

    /// `alsoGuarded`: Documents and Desktop too. macOS asks about those, so only when the user says so.
    /// `bait`: paths of Lurch's own fake keys. `managed`: Claude Code's settings from whoever manages this Mac.
    public static func look(home: String, eyes: Eyes, bait: Set<String> = [], ownHook: String? = nil, managed: String? = nil, alsoGuarded: Bool = false, limits: Limits = Limits()) -> Report {
        var r = Report()
        secrets(home, eyes, bait, &r)
        let found = search(home: home, eyes: eyes, alsoGuarded: alsoGuarded, limits: limits)
        r.leftOut = found.leftOut
        r.projects = found.looked
        if !found.with.isEmpty {
            let n = found.with.map(\.count).reduce(0, +), title = "\(count(n, ".env file")) in \(count(found.with.count, "project"))"
            r.secrets.append(Line(title: title, note: "They often hold keys and passwords.", names: found.with.map { $0.count == 1 ? $0.name : "\($0.name) (\($0.count))" },
                                  advice: "Keep only test keys in them, and the real ones in a password manager.", plain: title))
        }
        settings(home, eyes, ownHook, managed, &r)
        func gap(_ s: String, plain: String? = nil) { r.gaps.append(s); r.plainGaps.append(plain ?? s) }
        if !found.leftOut.isEmpty { gap("I haven't searched \(found.leftOut.joined(separator: " and ")) for .env files.") }
        if !found.refused.isEmpty || found.refusedDeeper > 0 {
            let n = found.refused.count + found.refusedDeeper
            gap(found.refused.isEmpty ? "macOS didn't let me look in \(count(n, "folder"))."
                : "macOS didn't let me look in \(found.refused.joined(separator: ", "))\(found.refusedDeeper > 0 ? " and \(count(found.refusedDeeper, "other folder"))" : ""). You can allow it in System Settings > Privacy & Security > Files and Folders.",
                plain: "\(count(n, "folder")) couldn't be looked at.")
        }
        if found.isCut { gap("The search for .env files stopped early, because there is too much to look through. There may be more.") }
        if found.isDeep { gap("Folders far down were left out of the search for .env files.") }
        return r
    }

    // MARK: Secrets, by name and place

    static func looksLikeKey(_ name: String, among all: Set<String>) -> Bool {
        let n = name.lowercased()
        if n.hasPrefix(".") || n.hasSuffix(".pub") { return false }
        return n.hasPrefix("id_") || n == "identity" || all.contains(name + ".pub") || [".pem", ".key", ".ppk"].contains(where: n.hasSuffix)
    }

    private static func secrets(_ home: String, _ eyes: Eyes, _ bait: Set<String>, _ r: inout Report) {
        let bait = Set(bait.map { $0.lowercased() })
        var refused: [String] = []
        func files(_ folder: String) -> [String] {
            switch eyes.list(folder.isEmpty ? home : home + "/" + folder) {
            case .entries(let e): return e.filter { !$0.isFolder && !bait.contains("\(home)/\(folder)/\($0.name)".lowercased()) }.map(\.name)
            case .missing: return []
            case .refused: refused.append(folder.isEmpty ? "your home folder" : "~/" + folder); return []
            }
        }
        /// Files that the live watch calls a secret as well.
        func known(_ folder: String) -> [String] { files(folder).filter { Agents.secret("\(home)/\(folder)/\($0)", home: home) != nil } }
        func add(_ title: String, _ note: String? = nil, _ advice: String, plain: String? = nil) { r.secrets.append(Line(title: title, note: note, advice: advice, plain: plain ?? title)) }

        let ssh = Set(files(".ssh")), keys = ssh.filter { looksLikeKey($0, among: ssh) && Agents.secret("\(home)/.ssh/\($0)", home: home) != nil }
        if !keys.isEmpty { add(count(keys.count, "private SSH key"), "Going by the name\(keys.count == 1 ? ". Whether it has" : "s. Whether they have") a passphrase isn't known.", "Give each key a passphrase, and take the ones you no longer use off the servers they open.") }
        if !known(".aws").isEmpty { add("Amazon cloud keys", nil, "Use a sign-in that runs out, such as “aws sso login”, instead of keys that stay here.") }
        // The folder is there as soon as the tool has run once; these come with a sign-in.
        if known(".config/gcloud").contains(where: { ["credentials.db", "access_tokens.db", "application_default_credentials.json"].contains($0.lowercased()) }) {
            add("A Google cloud sign-in", nil, "Sign out with “gcloud auth revoke” when you don't need it.")
        }
        if !known(".config/gh").isEmpty { add("GitHub's sign-in file", "Whether the key is in it or in your keychain isn't known.", "Run “gh auth status” to see where the key is and what it may do.") }
        if !files("").filter({ $0.lowercased() == ".netrc" }).isEmpty { add("Sign-ins in .netrc", nil, "Take out the ones you no longer use.") }
        let gpg = files(".gnupg/private-keys-v1.d").filter { $0.lowercased().hasSuffix(".key") }.count
        if gpg > 0 { add(count(gpg, "private encryption key"), "In .gnupg. Whether \(gpg == 1 ? "it has" : "they have") a passphrase isn't known.", "Give each key a passphrase.") }

        let chrome = "Library/Application Support/Google/Chrome"
        var passwords = 0, cookies = 0
        switch eyes.list(home + "/" + chrome) {
        case .missing: break
        case .refused: refused.append("Chrome's folder")
        case .entries(let e):
            for p in e where p.isFolder && (p.name == "Default" || p.name.hasPrefix("Profile ")) {
                let here = known(chrome + "/" + p.name)
                if here.contains("Login Data") || here.contains("Login Data For Account") { passwords += 1 }
                if here.contains("Cookies") || known(chrome + "/" + p.name + "/Network").contains("Cookies") { cookies += 1 }
            }
        }
        func profiles(_ n: Int) -> String { n == 1 ? "" : ", in \(n) profiles" }
        if passwords > 0 { add("Chrome's password file" + profiles(passwords), "Chrome locks it with a key in your keychain. Whether any passwords are in it isn't known.", "If macOS asks about “Chrome Safe Storage” and you didn't start it, choose Deny.") }
        if cookies > 0 { add("Chrome's sign-ins" + profiles(cookies), "The file that keeps you signed in to websites, locked with the same key.", "Sign out of sites that matter when you are done.") }
        if !refused.isEmpty {
            r.gaps.append("I couldn't look in \(refused.joined(separator: ", ")).")
            r.plainGaps.append("\(count(refused.count, "place")) for secrets couldn't be looked at.")
        }
    }

    // MARK: .env files

    public struct Limits {
        public var things = 300_000, seconds = 20.0
        public var toProject = 5, inProject = 6     // folders deep
        public init() {}
    }
    struct Search: Equatable {
        struct Found: Equatable { var name: String; var count: Int }
        var with: [Found] = [], looked = 0, refused: [String] = [], refusedDeeper = 0, leftOut: [String] = [], isCut = false, isDeep = false
    }

    static let skipped: Set<String> = ["library", "applications", "node_modules", "bower_components", "build", "dist", "out", "target", "deriveddata", "pods", "carthage",
                                       "vendor", "venv", "__pycache__", "coverage"]
    static let media: Set<String> = ["movies", "music", "pictures", "public", "downloads"]      // hardly any projects, and macOS asks about some
    static let packages: Set<String> = ["app", "photoslibrary", "musiclibrary", "tvlibrary", "bundle", "framework", "xcframework", "xcodeproj", "xcworkspace", "sparsebundle", "noindex"]

    static func search(home: String, eyes: Eyes, alsoGuarded: Bool = false, limits: Limits) -> Search {
        var s = Search(), all: [Search.Found] = [], things = 0, spent = 0.0
        var line: [(path: String, project: Int?, depth: Int)] = [(home, nil, 0)], i = 0
        while i < line.count {      // the nearest folders first
            guard things < limits.things, spent < limits.seconds else { s.isCut = true; break }
            let (path, project, depth) = line[i], isHome = i == 0
            i += 1
            let from = eyes.clock(), listing = eyes.list(path)
            spent += min(1, max(0, eyes.clock() - from))        // longer than that, macOS is waiting for an answer
            guard case .entries(let entries) = listing else {
                if listing == .refused { if (path as NSString).deletingLastPathComponent == home { s.refused.append((path as NSString).lastPathComponent) } else { s.refusedDeeper += 1 } }
                continue
            }
            things += entries.count
            var mine = project, deep = depth
            // The outermost project: one inside another is part of it. Home and Documents are none.
            let isShared = depth == 1 && ["documents", "desktop"].contains((path as NSString).lastPathComponent.lowercased())
            if mine == nil, !isHome, !isShared, entries.contains(where: { $0.name == ".git" }) {
                (mine, deep) = (all.count, 0)
                all.append(.init(name: (path as NSString).lastPathComponent, count: 0))
            }
            if let m = mine { all[m].count += entries.filter { !$0.isFolder && Agents.isEnv($0.name) }.count }
            for e in entries where e.isFolder && !e.name.hasPrefix(".") {
                let n = e.name.lowercased()
                if skipped.contains(n) || packages.contains((n as NSString).pathExtension) || isHome && media.contains(n) { continue }
                if isHome, !alsoGuarded, Copies.guarded.contains(where: { $0.lowercased() == n }) { s.leftOut.append(e.name); continue }
                if deep >= (mine == nil ? limits.toProject : limits.inProject) { s.isDeep = true; continue }
                line.append((path + "/" + e.name, mine, deep + 1))
            }
        }
        s.looked = all.count
        s.leftOut.sort()        // the disk gives them in any order
        s.with = all.filter { $0.count > 0 }.sorted { ($0.name.lowercased(), $0.count) < ($1.name.lowercased(), $1.count) }
        return s
    }

    // MARK: Agents' settings

    private static func settings(_ home: String, _ eyes: Eyes, _ ownHook: String?, _ managed: String?, _ r: inout Report) {
        var tools: [String: [AgentTool]] = [:], hooks: [String: [AgentTool]] = [:]
        func json(_ path: String, _ name: String) -> [String: Any]? {
            switch eyes.settings(path) {
            case .missing: return nil
            // Some agents allow comments in there.
            case .data(let d): if let j = try? JSONSerialization.jsonObject(with: d, options: .json5Allowed) as? [String: Any] { return j }
            case .refused: break
            }
            unreadable(name)
            return nil
        }
        func unreadable(_ name: String) {
            r.gaps.append("I couldn't read \(name)."); r.plainGaps.append("A settings file couldn't be read.")
        }
        let company = managed.flatMap { json($0, "Claude Code's managed settings") }
        for p in AgentTool.places {
            let path = home + p.file, name = "~" + p.file
            if path.hasSuffix(".toml") {
                switch eyes.settings(path) {
                case .missing: break
                case .refused: unreadable(name)
                case .data(let d):
                    let text = String(decoding: d, as: UTF8.self)
                    tools[p.agent, default: []] += AgentTool.read(toml: text, agent: p.agent, file: path)
                    r.agents.append(p.agent)
                    r.questions += codex(text)
                }
                continue
            }
            guard let j = json(path, name) else { continue }
            hooks[p.agent, default: []] += AgentTool.read(json: j.filter { $0.key == "hooks" }, agent: p.agent, file: path).filter { $0.mark != ownHook }
            tools[p.agent, default: []] += AgentTool.read(json: j.filter { $0.key != "hooks" }, agent: p.agent, file: path)
            if p.file == "/.claude/settings.json" { r.agents.append(p.agent); r.questions += claude(j, managed: company) }
            if p.agent == "Gemini" { r.agents.append(p.agent); r.questions += gemini(j) }
        }
        // Not in `places`: the live watch would take every hook that is there for a new one.
        if let j = json(home + codexHooks, "~" + codexHooks) { hooks["Codex", default: []] += AgentTool.read(json: j, agent: "Codex", file: codexHooks).filter { $0.mark != ownHook } }
        if company != nil, !r.agents.contains("Claude Code") { r.agents.insert("Claude Code", at: 0); r.questions += claude([:], managed: company) }
        for a in Set(tools.keys).union(hooks.keys).sorted() {
            let t = tools[a] ?? [], h = hooks[a] ?? []
            guard !t.isEmpty || !h.isEmpty else { continue }
            let n = [t.isEmpty ? nil : count(t.count, "tool"), h.isEmpty ? nil : count(h.count, "hook")].compactMap { $0 }.joined(separator: ", ")
            r.tools.append(Line(title: "\(a): \(n)", names: (t + h).map { "\($0.name) runs \($0.runs)" },
                                advice: "They work with what \(a) may do, so take out any you don't know or use.", plain: "one agent: \(n)"))
        }
    }

    static let codexHooks = "/.codex/hooks.json"

    private static func off(_ agent: String, _ note: String, _ advice: String) -> Line {
        Line(title: "\(agent)'s settings switch its permission questions off", note: note, advice: advice, plain: "one agent's settings switch its permission questions off")
    }
    private static func checker(_ agent: String, _ note: String, _ advice: String) -> Line {
        Line(title: "\(agent)'s settings let another AI answer most questions", note: note, advice: advice, plain: "one agent's settings let another AI answer most questions")
    }
    private static func anyCommand(_ agent: String, _ note: String, _ advice: String) -> Line {
        Line(title: "\(agent)'s settings let it run any command without asking", note: note, advice: advice, plain: "one agent's settings let it run any command without asking")
    }

    /// Names as in code.claude.com/docs/en/permission-modes. The same mode in a project's settings has no effect.
    static func claude(_ j: [String: Any], managed: [String: Any]? = nil) -> [Line] {
        let own = j["permissions"] as? [String: Any] ?? [:], above = managed?["permissions"] as? [String: Any] ?? [:]
        let isManaged = above["defaultMode"] is String, mode = (above["defaultMode"] ?? own["defaultMode"]) as? String
        let isBarred = [own, above].contains { $0["disableBypassPermissionsMode"] as? String == "disable" }
        func advice(_ s: String) -> String { isManaged ? "Ask whoever manages this Mac about it." : s }
        var out: [Line] = []
        if mode == "bypassPermissions", !isBarred {
            out.append(off("Claude Code", "permissions.defaultMode is “bypassPermissions”.", advice("Set permissions.defaultMode to “default” in ~/.claude/settings.json.")))
        } else if mode == "auto" {
            out.append(checker("Claude Code", "permissions.defaultMode is “auto”.", advice("If you want to be asked yourself, set it to “default” in ~/.claude/settings.json.")))
        }
        func rules(_ k: String) -> [String] { [own, above].flatMap { $0[k] as? [String] ?? [] } }
        func isAll(_ s: String) -> Bool { ["Bash", "Bash(*)"].contains(s) }
        if rules("allow").contains(where: isAll), !(rules("ask") + rules("deny")).contains(where: isAll), out.first?.title.contains("off") != true {
            out.append(anyCommand("Claude Code", "“Bash” is in permissions.allow. Commands it is told to ask about or refuse still count.", "Allow only the commands you need, such as “Bash(git status)”."))
        }
        return out
    }

    /// Names as in OpenAI's configuration reference for Codex.
    static func codex(_ toml: String) -> [Line] {
        let top = topLevel(toml), place = "in ~/.codex/config.toml"
        var out: [Line] = []
        if top["approval_policy"] == "never" { out.append(off("Codex", "approval_policy is “never”.", "Set approval_policy to “on-request” \(place).")) }
        else if top["approvals_reviewer"] == "auto_review" { out.append(checker("Codex", "approvals_reviewer is “auto_review”.", "If you want to be asked yourself, set it to “user” \(place).")) }
        for (key, value, better) in [("sandbox_mode", "danger-full-access", "workspace-write"), ("default_permissions", ":danger-full-access", ":workspace")] where top[key] == value {
            out.append(Line(title: "Codex's settings take away its limits on files and the internet", note: "\(key) is “\(value)”.", advice: "Set \(key) to “\(better)” \(place).",
                            plain: "one agent's settings take away its limits on files and the internet"))
        }
        return out
    }

    /// Its mode without questions can only be chosen on the command line.
    static func gemini(_ j: [String: Any]) -> [Line] {
        var out: [Line] = []
        let t = j["tools"] as? [String: Any] ?? [:]
        func has(_ k: String) -> Bool { (t[k] as? [String] ?? []).contains("run_shell_command") }
        if has("allowed"), !has("confirmationRequired") {
            out.append(anyCommand("Gemini", "“run_shell_command” is in tools.allowed.", "Allow only the commands you need, such as “run_shell_command(git status)”."))
        }
        let trusted = (j["mcpServers"] as? [String: [String: Any]] ?? [:]).filter { $0.value["trust"] as? Bool == true }.count
        if trusted > 0 {
            out.append(Line(title: "Gemini's settings let \(count(trusted, "tool")) act without asking", note: "“trust” is on for \(trusted == 1 ? "it" : "them").",
                            advice: "Take “trust” out for tools that can change or send things.", plain: "one agent's settings let \(count(trusted, "tool")) act without asking"))
        }
        return out
    }

    /// The plain values before the first table. Text over several lines is stepped over: it can say anything.
    static func topLevel(_ toml: String) -> [String: String] {
        var out: [String: String] = [:], until: String?, level = 0
        func brackets(_ s: Substring) -> Int {
            var n = 0, quote: Character?
            for c in s {
                if let q = quote { if c == q { quote = nil }; continue }
                if c == "\"" || c == "'" { quote = c } else if c == "#" { break } else if c == "[" { n += 1 } else if c == "]" { n -= 1 }
            }
            return n
        }
        for raw in toml.split(whereSeparator: \.isNewline) {
            if let u = until { if raw.contains(u) { until = nil }; continue }
            if level > 0 { level += brackets(raw); continue }
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { break }
            guard !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if let q = ["\"\"\"", "'''"].first(where: value.hasPrefix) {
                if !value.dropFirst(3).contains(q) { until = q }
            } else if let q = value.first, q == "\"" || q == "'" {
                out[key] = String(value.dropFirst().prefix { $0 != q })
            } else if value.hasPrefix("[") { level = max(0, brackets(value[...])) }
            else { out[key] = value.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces) }
        }
        return out
    }
}
