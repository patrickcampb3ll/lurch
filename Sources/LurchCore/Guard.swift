import Foundation

/// Who stands behind a program, according to its signature.
public enum Maker: String, Codable, Equatable {
    case apple          // part of macOS
    case appStore
    case developer      // signed by a developer Apple has identified
    case unverified     // no signature, or one that names nobody
    case tampered       // the signature no longer matches the program
    case unknown        // could not be checked, for example because it has ended

    public var isKnown: Bool { self == .apple || self == .appStore || self == .developer }

    /// From what the kernel noted when the program started: its flags, and the kind of signature (cs_blobs.h).
    public init(flags: UInt32, category: UInt32) {
        guard flags & 0x2000_0001 == 0x2000_0001 else { self = .unverified; return }      // signed, and still valid
        switch category {
        case 1: self = .apple
        case 2, 4: self = .appStore             // TestFlight, App Store
        case 3, 5, 6: self = .developer         // development, enterprise, Developer ID
        default: self = .unverified             // signed on this Mac, or by nobody
        }
    }
}

/// Folders where opening any file, even a program's own, makes macOS ask the user.
public enum Guarded {
    static let folders = ["Desktop", "Documents", "Downloads", "Library/CloudStorage", "Library/Containers", "Library/Group Containers", "Library/Mobile Documents"]
    public static func has(_ path: String, home: String) -> Bool {
        let path = path.lowercased(), home = home.lowercased()       // as the disk sees it
        return path.hasPrefix("/volumes/") || folders.contains { path.hasPrefix(home + "/" + $0.lowercased() + "/") }
    }
    /// The way there looks harmless, but a link on it leads into one of them. `real` and `realHome` are without links.
    public static func isBehindALink(_ path: String, real: String, home: String, realHome: String) -> Bool {
        !has(path + "/", home: home) && has(real + "/", home: realHome)
    }
}

/// One running program as the guard sees it.
public struct Program: Equatable {
    public var id: ProcID
    public var ppid: Int32
    public var group: Int32             // programs joined by a pipe share this
    public var path: String
    public var arguments: [String]      // empty when macOS does not say
    public var maker: Maker
    public var team: String?
    public var isPiped = false          // takes its input from another program
    public init(id: ProcID, ppid: Int32, group: Int32, path: String, arguments: [String] = [], maker: Maker, team: String? = nil) {
        self.id = id; self.ppid = ppid; self.group = group; self.path = path
        self.arguments = arguments; self.maker = maker; self.team = team
    }
    public var name: String { (path as NSString).lastPathComponent }
}

public struct Finding: Equatable {
    public enum Kind: String, Codable {
        case tampered, impostor, oddPlace, browserLaunch, passwordTrap, passwordTheft, downloadAndRun, startup
        case agentSecrets, agentTool, agentTheft, memory, bait
        case held, gateGone
        case fakePage, fakeWarning, badPaste, takeover, remote
        case intercepted, certificate, proxy, router, dns, hosts, extensions, update, protection

        /// About one program, and not about how the Mac is set up.
        public var isAboutAProgram: Bool {
            [.tampered, .impostor, .oddPlace, .browserLaunch, .passwordTrap, .passwordTheft, .downloadAndRun, .startup,
             .agentSecrets, .agentTool, .agentTheft, .remote].contains(self)
        }
        public var isAScam: Bool { [.fakePage, .fakeWarning, .badPaste, .takeover].contains(self) }
        public var isAboutTheNetwork: Bool { [.intercepted, .certificate, .proxy, .router, .dns, .hosts].contains(self) }
    }
    public let kind: Kind
    public let program: String          // path
    public let title: String
    public let body: String
    public let advice: String
    /// Allowing one finding allows the same thing again, and nothing else.
    public var key: String
    public var agent: String?           // the AI agent that started the program
    public var needles: [String] = []   // names to look for in its session
    public var isMild = false           // normal most of the time
    public var isClear = false          // no honest reason for it
    public var help: String?            // where to put it right
    public var site: String?            // the site it is about, for showing only
    var line: String?
    var source: String?                 // what probably gave the agent the idea
    public init(kind: Kind, program: String, title: String, body: String, advice: String, key: String) {
        self.kind = kind; self.program = program; self.title = title; self.body = body; self.advice = advice; self.key = key
    }

    /// Something an agent started, so its session may say why.
    public var isAnAgentsDoing: Bool { agent != nil && [.agentSecrets, .agentTheft, .downloadAndRun, .bait].contains(kind) }

    public func adding(_ more: String) -> Finding {
        var f = Finding(kind: kind, program: program, title: title, body: body + " " + more, advice: advice, key: key)
        (f.agent, f.needles, f.isMild, f.isClear, f.help, f.site, f.line, f.source) = (agent, needles, isMild, isClear, help, site, line, Trail.place(more) ?? source)
        return f
    }

    /// All that is shown at first: a few words after the title.
    public var brief: String {
        let name = (program as NSString).lastPathComponent, start = agent.map { " \($0) started it." } ?? ""
        let s: String
        switch kind {
        case .tampered: s = "Its signature no longer matches."
        case .impostor: s = "Apple didn't make it."
        case .oddPlace: s = "Nobody has signed \(name)." + start
        case .browserLaunch: s = "It has no reason to."
        case .passwordTrap: s = "Don't type it."
        case .passwordTheft: s = "Stop it, unless this was you."
        case .downloadAndRun: s = "Fine for an installer you started." + start
        case .agentSecrets: s = "Fine if you asked for it."
        case .agentTheft: s = "Stop it, unless you know the place."
        case .agentTool: s = "Fine if you added it."
        case .startup: s = "Fine if you just installed something."
        case .gateGone: s = "Put it back, unless this was you."
        case .memory: s = "I put them back."
        case .remote: s = "Someone on the phone asked for it? Hang up."
        default: s = line ?? body.components(separatedBy: ". ")[0].trimmingCharacters(in: CharacterSet(charactersIn: ".")) + "."
        }
        guard let source else { return s }
        return (s.hasPrefix("Fine") ? "" : s + " ") + "\(source) probably told it to."
    }
}

public enum Rules {
    public static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "tcsh", "csh", "fish"]
    static let interpreters: Set<String> = shells.union(["osascript", "python", "python3", "perl", "ruby", "node", "php"])
    static let fetchers: Set<String> = ["curl", "wget", "nscurl", "base64"]
    static let documentApps: Set<String> = ["Mail", "Messages", "Preview", "Microsoft Word", "Microsoft Excel",
                                            "Microsoft PowerPoint", "Microsoft Outlook", "Adobe Acrobat", "AdobeReader"]
    /// macOS programs that malware likes to be mistaken for.
    static let systemNames: Set<String> = ["WindowServer", "launchd", "loginwindow", "softwareupdated", "SystemUIServer",
        "coreaudiod", "mds", "mdworker", "securityd", "trustd", "syspolicyd", "cfprefsd", "Finder", "Dock", "ControlCenter",
        "SecurityAgent", "XProtect", "XprotectService", "sysmond", "distnoted", "kernel_task", "configd", "locationd"]

    public static func isShell(_ p: Program) -> Bool { shells.contains(p.name) }
    static func isBrowser(_ p: Program) -> Bool { p.path.contains("/Google Chrome.app/") }

    /// Folders where downloads and throwaway files live, and installed programs do not.
    static func isOddPlace(_ path: String, home: String) -> Bool {
        ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/", "/var/folders/", "/private/var/folders/",
         "/Users/Shared/", home + "/Downloads/", home + "/.Trash/"].contains { path.hasPrefix($0) }
    }

    /// `parent` is the program that started it; `group` is everything new it is piped together with.
    /// `helpers` are the programs Chrome extensions have registered.
    public static func check(_ p: Program, parent: Program?, group: [Program], helpers: Set<String>, home: String) -> [Finding] {
        var found: [Finding] = []
        func add(_ kind: Finding.Kind, _ title: String, _ body: String, _ advice: String, _ detail: String = "") {
            found.append(Finding(kind: kind, program: p.path, title: title, body: body, advice: advice,
                                 key: [kind.rawValue, p.path, p.team ?? "", detail].joined(separator: "|")))
        }
        let place = "It runs from \(p.path)."
        let leave = "If you didn't expect this, choose Stop It. If you know it, choose Allow."

        if p.maker == .tampered {
            add(.tampered, "\(p.name) has been changed", "Its signature no longer matches the program. \(place)",
                "This can be damage or a half-finished update, but also tampering. Reinstall it from its maker.")
        }
        let system = p.path.hasPrefix("/System/") || p.path.hasPrefix("/usr/") || p.path.hasPrefix("/sbin/") || p.path.hasPrefix("/bin/")
        if systemNames.contains(p.name), p.maker != .apple, p.maker != .unknown, !system {
            add(.impostor, "\(p.name) is not the real one", "It has the name of a part of macOS, but Apple didn't make it. \(place)",
                "Malware hides this way. Choose Stop It unless you know exactly what this is.")
        } else if p.maker == .unverified, isOddPlace(p.path, home: home) {
            add(.oddPlace, "An unknown program is running", "Nobody has signed \(p.name), and it runs from a folder for temporary or downloaded files: \(p.path).", leave)
        }

        let args = p.arguments.dropFirst()
        if let parent, interpreters.contains(p.name) || (p.maker == .unverified && !isBrowser(p)) {
            let registered = helpers.contains(p.path) || args.contains { helpers.contains($0) }
            if isBrowser(parent), !registered {
                add(.browserLaunch, "Chrome started \(p.name)", "Web pages have no reason to start programs like this. \(place)",
                    "This can be a web page breaking out of Chrome. Choose Stop It, then update Chrome.", args.first ?? "")
            } else if documentApps.contains(Proc.name(of: Proc(id: parent.id, ppid: 0, cpu: 0, path: parent.path).appPath ?? parent.path)) {
                add(.browserLaunch, "\(parent.name) started \(p.name)", "Opening a message or document should not start a program like this. \(place)",
                    "The document may be booby-trapped. Choose Stop It and don't open it again.", args.first ?? "")
            }
        }

        let line = args.joined(separator: " ").lowercased()
        if p.name == "osascript", line.contains("hidden answer") {
            add(.passwordTrap, "Something is asking for a password", "A script is showing its own password window. macOS never asks this way.",
                "Don't type your password. Password-stealing malware does exactly this. Choose Stop It.")
        }
        if (p.name == "security" && line.contains("dump-keychain")) || (p.name == "dscl" && line.contains("-authonly")) {
            add(.passwordTheft, "Something is after your passwords",
                p.name == "security" ? "A program is copying out your keychain, where passwords are kept." : "A program is testing whether it has your Mac's password.",
                "Unless you did this yourself, choose Stop It and change your important passwords from another device.")
        }
        // Whoever has these files is signed in as you, without any password.
        if ["cp", "ditto", "zip", "tar", "cat", "sqlite3", "rsync", "mv", "dd", "curl", "scp"].contains(p.name),
           let what = args.lazy.compactMap({ Agents.secret($0, home: home) }).first(where: { $0.contains("Chrome") }) {
            add(.passwordTheft, "Something is after \(what)", "\(p.name) was pointed at the file that holds them. With it, someone can be signed in as you.",
                "Unless this is a backup you started, choose Stop It, then sign out everywhere in your Facebook and Google account settings.", "chrome")
        }
        if let who = Scams.remote(p.path) {
            found.append(Finding(kind: .remote, program: p.path, title: "\(who) can control this Mac", body: "With it, someone else can see this screen and use this Mac.",
                advice: "Fine if you use it with someone you know. Apple, Microsoft, your bank and Facebook never ask for this. If a caller or a web page told you to install it, choose Stop It, hang up, and call your bank from the number on your card.", key: "remote|\(who)"))
        }
        let isBare = args.allSatisfy { $0.hasPrefix("-") && !$0.hasPrefix("-c") }
        if interpreters.contains(p.name), isBare, let f = group.first(where: { fetchers.contains($0.name) && $0.id != p.id }) {
            add(.downloadAndRun, "Something was run without being saved",
                "\(f.name) passed code straight to \(p.name)." + (f.arguments.first { $0.contains("://") }.map { " It came from \(host($0))." } ?? ""),
                "Installers do this, but so do web pages that tell you to paste a command into Terminal. If that is what happened, choose Stop It.",
                f.arguments.first { $0.contains("://") }.map(host) ?? "")
        }
        else if isBare, p.isPiped, shells.contains(p.name) || p.name == "osascript", let parent, shells.contains(parent.name) {
            // The download itself can be over before anyone looks.
            add(.downloadAndRun, "Something was run without being saved", "\(p.name) is running code that another program passed to it.",
                "Installers do this, but so do web pages that tell you to paste a command into Terminal. If that is what happened, choose Stop It.")
        }
        return found
    }

    static func host(_ url: String) -> String { URLComponents(string: url)?.host ?? "an unknown address" }
}

/// Something that starts by itself.
public struct StartupItem: Codable, Equatable {
    public var file: String
    public var program: String
    public var arguments: [String]
    public init(file: String, program: String, arguments: [String]) {
        self.file = file; self.program = program; self.arguments = arguments
    }

    public init?(file: String, plist: [String: Any]) {
        let args = plist["ProgramArguments"] as? [String] ?? []
        guard let program = plist["Program"] as? String ?? args.first else { return nil }
        self.init(file: file, program: program, arguments: args)
    }

    public var label: String { ((file as NSString).lastPathComponent as NSString).deletingPathExtension }

    /// Items that are new or point somewhere else than before.
    public static func changes(from old: [String: StartupItem], to new: [String: StartupItem]) -> [StartupItem] {
        new.values.filter { old[$0.file] != $0 }.sorted { $0.file < $1.file }
    }

    public func finding(maker: Maker, changed: Bool, home: String) -> Finding {
        let odd = Rules.isOddPlace(program, home: home) || !maker.isKnown
            || (Rules.interpreters.contains((program as NSString).lastPathComponent) && arguments.count > 1)
        let by = maker.isKnown ? "" : " Its maker is unknown."
        var f = Finding(kind: .startup, program: program,
                       title: changed ? "A startup item was changed" : "Something new starts by itself",
                       body: "\(label) will run \(program) without being asked.\(by)",
                       advice: odd ? "Malware uses this to survive a restart. If you didn't just install something, choose Show in Finder and move it to the Trash."
                           : "This is normal right after installing or updating an app. If you know it, choose Allow.",
                       key: "startup|\(file)|" + ([program] + arguments).joined(separator: " "))
        f.isMild = !odd && !changed
        return f
    }
}
