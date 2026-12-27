import CryptoKit
import Foundation

/// The tricks that are played on people, not on programs: fake pages, pasted commands, and takeovers of Chrome.
public enum Scams {
    // MARK: Pages

    struct Brand { let name: String; let word: String; let homes: [String]; let help: String }
    static let brands = [
        Brand(name: "Facebook", word: "facebook", homes: ["facebook.com", "fb.com", "messenger.com", "meta.com", "facebookmail.com", "fb.me"], help: "https://www.facebook.com/hacked"),
        Brand(name: "Instagram", word: "instagram", homes: ["instagram.com"], help: "https://www.instagram.com/hacked/"),
        Brand(name: "WhatsApp", word: "whatsapp", homes: ["whatsapp.com", "whatsapp.net", "wa.me"], help: "https://www.whatsapp.com"),
        Brand(name: "Google", word: "google", homes: ["google.com", "withgoogle.com", "googleblog.com", "google.dev"], help: "https://myaccount.google.com/security"),
        Brand(name: "Gmail", word: "gmail", homes: ["gmail.com"], help: "https://myaccount.google.com/security"),
        Brand(name: "Apple", word: "apple", homes: ["apple.com"], help: "https://account.apple.com"),
        Brand(name: "iCloud", word: "icloud", homes: ["icloud.com"], help: "https://account.apple.com"),
        Brand(name: "Microsoft", word: "microsoft", homes: ["microsoft.com", "microsoftonline.com", "live.com", "microsoft365.com"], help: "https://account.microsoft.com/security"),
        Brand(name: "PayPal", word: "paypal", homes: ["paypal.com", "paypal.me", "paypalobjects.com"], help: "https://www.paypal.com"),
        Brand(name: "Venmo", word: "venmo", homes: ["venmo.com"], help: "https://venmo.com"),
        Brand(name: "Amazon", word: "amazon", homes: ["amazon.com", "amazon.dev", "amazon.jobs", "amazonaws.com"], help: "https://www.amazon.com"),
        Brand(name: "Netflix", word: "netflix", homes: ["netflix.com"], help: "https://www.netflix.com"),
        Brand(name: "Coinbase", word: "coinbase", homes: ["coinbase.com"], help: "https://www.coinbase.com"),
        Brand(name: "Wells Fargo", word: "wellsfargo", homes: ["wellsfargo.com"], help: "https://www.wellsfargo.com"),
        Brand(name: "Bank of America", word: "bankofamerica", homes: ["bankofamerica.com"], help: "https://www.bankofamerica.com"),
        Brand(name: "Capital One", word: "capitalone", homes: ["capitalone.com"], help: "https://www.capitalone.com"),
        Brand(name: "USPS", word: "usps", homes: ["usps.com", "usps.gov"], help: "https://www.usps.com"),
        Brand(name: "Medicare", word: "medicare", homes: ["medicare.gov"], help: "https://www.medicare.gov"),
        Brand(name: "Social Security", word: "socialsecurity", homes: ["ssa.gov", "socialsecurity.gov"], help: "https://www.ssa.gov"),
    ]
    static let lures: Set<String> = ["login", "log", "signin", "sign", "verify", "verification", "secure", "security", "support", "account", "accounts", "help", "helpdesk", "appeal",
        "recover", "recovery", "confirm", "billing", "unlock", "suspended", "restricted", "violation", "copyright", "update", "alert", "refund", "prize", "redelivery", "case", "center", "page", "business"]
    static let anyone = ["web.app", "firebaseapp.com", "vercel.app", "netlify.app", "pages.dev", "workers.dev", "github.io", "weebly.com", "wixsite.com", "blogspot.com", "webflow.io", "godaddysites.com", "square.site", "replit.app", "glitch.me", "r2.dev", "trycloudflare.com"]
    private static let inner: Set<String> = ["co", "com", "org", "net", "gov", "ac", "gob", "or", "ne"]

    static func isHome(_ host: String, _ homes: [String]) -> Bool { homes.contains { host == $0 || host.hasSuffix("." + $0) } }

    /// The name someone registered, without its ending: "bbc" in news.bbc.co.uk.
    static func label(_ host: String) -> (name: String, rest: [String]) {
        var parts = host.split(separator: ".").map(String.init)
        if let a = anyone.first(where: { host.hasSuffix("." + $0) }) { parts.removeLast(a.split(separator: ".").count); return (parts.last ?? "", Array(parts.dropLast())) }
        guard parts.count > 1 else { return (host, []) }
        let last = parts.removeLast()
        if parts.count > 1, last.count == 2, inner.contains(parts.last!) { parts.removeLast() }
        return (parts.last ?? "", Array(parts.dropLast()))
    }

    /// Letters that look alike become one.
    static func plain(_ s: String) -> String {
        var t = (s.applyingTransform(.toLatin, reverse: false) ?? s).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        for (a, b) in [("0", "o"), ("1", "l"), ("3", "e"), ("5", "s"), ("rn", "m"), ("vv", "w"), ("|", "l")] { t = t.replacingOccurrences(of: a, with: b) }
        return t
    }
    static func isOneOff(_ a: String, _ b: String) -> Bool {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= 1, a != b else { return false }
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        if a.count == b.count {
            let rest = i + 1
            return a[rest...] == b[rest...] || (rest < a.count && a[i] == b[rest] && a[rest] == b[i] && a[(rest + 1)...] == b[(rest + 1)...])
        }
        return a.count > b.count ? Array(a[(i + 1)...]) == Array(b[i...]) : Array(a[i...]) == Array(b[(i + 1)...])
    }

    /// The company this address pretends to be.
    static func poses(_ host: String) -> Brand? {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host.contains("."), !brands.contains(where: { isHome(host, $0.homes) }) else { return nil }
        let (name, rest) = label(host), low = plain(name)
        let words = name.split(separator: "-").map(String.init)
        let onAnyones = anyone.contains { host.hasSuffix("." + $0) }
        for b in brands {
            if name == b.word { if onAnyones { return b } else { continue } }      // facebook.de, amazon.co.uk: a country's own
            if low == plain(b.word) { return b }                                  // faceb00k
            if b.word.count >= 7, isOneOff(low, plain(b.word)) { return b }         // facebok, facebokk
            if (rest + [name]).joined(separator: ".").contains(b.word + ".com") { return b }        // facebook.com.verify-page.top
            let has = words.map(plain).contains(plain(b.word)), others = words.filter { plain($0) != plain(b.word) }
            if has, others.contains(where: lures.contains) { return b }             // facebook-login
            if let r = [name].first(where: { $0.hasPrefix(b.word) || $0.hasSuffix(b.word) }), b.word.count > 5 {
                let extra = r.replacingOccurrences(of: b.word, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "-0123456789"))
                if extra.count > 2, lures.contains(extra) { return b }              // paypalsupport
            }
        }
        return nil
    }

    static let alarms = ["virus", "infected", "trojan", "spyware", "security alert", "security warning", "helpline", "has been locked", "has been blocked", "is locked", "is blocked", "suspicious activity", "call support", "call apple", "call microsoft"]
    /// A page that shouts that the Mac is sick and gives a number to call.
    static func shouts(_ title: String) -> Bool {
        let t = title.lowercased()
        guard alarms.contains(where: t.contains), !["how to", "scam", "remove", "what is", "reddit", "avoid"].contains(where: t.contains) else { return false }
        return t.range(of: #"\+?1?[\s\-.(]*8\d\d[\s\-.)]*\d{3}[\s\-.]*\d{4}"#, options: .regularExpression) != nil
            || ["your mac is infected", "your computer is infected", "virus detected", "viruses detected", "viruses found"].contains(where: t.contains)
    }

    /// The start of every web address in some bytes, without what comes after the site's name.
    public static func addresses(_ d: Data) -> [String] {
        var out: Set<String> = []
        let b = [UInt8](d), http = Array("http".utf8)
        var i = 0
        while i + 8 < b.count {
            guard b[i] == http[0], b[i + 1] == http[1], b[i + 2] == http[2], b[i + 3] == http[3] else { i += 1; continue }
            var j = i + 4
            if b[j] == UInt8(ascii: "s") { j += 1 }
            guard j + 2 < b.count, b[j] == UInt8(ascii: ":"), b[j + 1] == UInt8(ascii: "/"), b[j + 2] == UInt8(ascii: "/") else { i = j; continue }
            j += 3
            let start = j
            while j < b.count, j - start < 254, b[j] == 45 || b[j] == 46 || (48...57).contains(b[j]) || (65...90).contains(b[j]) || (97...122).contains(b[j]) { j += 1 }
            if j > start { out.insert("https://" + String(decoding: b[start..<j], as: UTF8.self) + "/") }
            i = j
        }
        return out.sorted()
    }

    public static func mark(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    public static func page(_ address: String, title: String) -> Finding? {
        guard let u = URLComponents(string: address), ["http", "https"].contains(u.scheme ?? ""), let host = u.host, host != "localhost" else { return nil }
        if let b = poses(host) {
            var f = Finding(kind: .fakePage, program: "Google Chrome", title: "This looks like a fake \(b.name) page",
                body: "The address is \(host), which isn't \(b.name)'s.",
                advice: "Close the page. If you typed your password there, choose Secure My Account and change it now, and anywhere else you use it. If you know this site, choose Allow.",
                key: "fakePage|" + mark(host))
            f.line = "Don't type your password there."
            f.help = b.help
            return f
        }
        guard !brands.contains(where: { isHome(host, $0.homes) }), shouts(title) else { return nil }
        var f = Finding(kind: .fakeWarning, program: "Google Chrome", title: "That virus warning is fake", body: "It is only a web page, from \(host). A web page can't see whether a Mac has a virus.",
            advice: "Don't call the number, and don't let anyone into your Mac. If the page won't close, hold Command and press Q.", key: "fakeWarning|" + mark(host))
        f.line = "Don't call. Just close the page."
        return f
    }

    // MARK: The clipboard

    static let installers = ["raw.githubusercontent.com/homebrew/", "raw.githubusercontent.com/nvm-sh/", "get.docker.com", "sh.rustup.rs", "claude.ai/", "platform.claude.com/", "bun.sh/", "deno.land/", "astral.sh/", "ollama.com/", "get.pnpm.io/", "starship.rs/", "fnm.vercel.app/", "get.sdkman.io", "raw.githubusercontent.com/ohmyzsh/", "chatgpt.com/", "cursor.com/"]

    /// Copied from a web page. `isClear`: it hides what it does, which no honest page needs.
    public static func paste(_ text: String, home: String) -> Finding? {
        guard text.count > 12, text.count < 20_000 else { return nil }
        let low = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        func found(_ what: String, _ line: String, clear: Bool) -> Finding {
            var f = Finding(kind: .badPaste, program: "Clipboard", title: "Don't paste what you just copied", body: what,
                advice: "Pages that say “prove you're human”, “fix this” or “see who viewed you” use this trick. If you know what it does, choose Allow.", key: "badPaste|" + mark(low))
            f.line = line
            f.isClear = clear
            return f
        }
        let sends = ["fetch(", "xmlhttprequest", "sendbeacon", "new image", ".src=", ".src =", "eval(", "atob("].contains(where: low.contains)
        if low.hasPrefix("javascript:"), sends || low.contains("cookie") || low.contains("appendchild") {
            return found("It is code that would run inside the page you're on, signed in as you.", "It can take over your account.", clear: false)
        }
        if low.contains("document.cookie") || low.contains("localstorage"), sends, low.count < 4000, !low.contains("import "), !low.contains("export ") {
            return found("It is code that could send your sign-in to someone else.", "It can take over your account.", clear: false)
        }
        guard ["|", "$(", "`", "<("].contains(where: low.contains), let ask = Ask(["tool_name": "Bash", "tool_input": ["command": text], "cwd": home]) else { return nil }
        let hides = low.range(of: #"base64\s+(-d|--decode)\b.*\|\s*(/bin/)?(ba|z|da)?sh\b"#, options: [.regularExpression]) != nil
            || low.range(of: #"\$\(.*base64\s+(-d|--decode)"#, options: .regularExpression) != nil && ["curl", "bash", "zsh", "sh ", "eval", "osascript"].contains(where: low.contains)
        if hides { return found("It is a command that hides what it does and then runs it.", "It hides what it would do to your Mac.", clear: true) }
        let look = Look(ask, agent: "", home: home, own: "/nowhere", exists: { _ in false })
        guard look.runsUnsaved != nil, !installers.contains(where: low.contains) else { return nil }
        return found("It is a command that runs code straight from the internet\(look.sites.first.map { ", from \($0)" } ?? "").", "It runs code from the internet.", clear: false)
    }

    // MARK: Chrome's settings

    public struct ChromeFacts: Codable, Equatable {
        public var search: String?              // name and site of the search engine
        public var start: [String] = []          // home page and pages that open first
        public var notifiers: [String] = []      // sites that may send notifications, as marks
        public var forced = false                // someone else decides about search or extensions
        public var isUnguarded = false          // its own warnings about bad sites are off
        public init() {}
    }
    static let engines = ["google.com", "bing.com", "duckduckgo.com", "yahoo.com", "ecosia.org", "brave.com", "startpage.com", "kagi.com", "qwant.com", "perplexity.ai", "wikipedia.org", "yandex.com", "baidu.com", "chatgpt.com"]

    public static func isKnownEngine(_ host: String) -> Bool { engines.contains { isHome(host, [$0]) } }

    /// `known` is nil at the first look: then only what is wrong by itself is told.
    /// `names`: the sites behind the marks, for showing only.
    public static func chrome(_ now: ChromeFacts, known: ChromeFacts?, names: [String: String]) -> [Finding] {
        var all: [Finding] = []
        func add(_ way: String, _ title: String, _ body: String, _ advice: String, _ line: String, _ detail: String, site: String? = nil) {
            var f = Finding(kind: .takeover, program: "Google Chrome", title: title, body: body, advice: advice, key: "takeover|" + detail)
            f.line = line
            f.help = way
            f.site = site
            all.append(f)
        }
        if let s = now.search, known.map({ $0.search != nil && $0.search != s }) == true || !isKnownEngine(s) {
            add("Settings > Search engine", "Chrome searches somewhere else", "Your searches now go to \(s).", "Free downloads and extensions often do this. Choose Show Me, pick the search engine you want, and remove extensions you don't know.", "To \(s). Fine if you chose it.", "search|" + mark(s), site: s)
        }
        if let known {
            let new = now.start.filter { !known.start.contains($0) }
            if let s = new.first { add("Settings > On startup", "Chrome opens with another page", "It now starts with \(s).", "If you didn't choose that, choose Show Me and take it out.", "\(s). Fine if you chose it.", "start|" + mark(new.joined(separator: " ")), site: s) }
            for m in now.notifiers where !known.notifiers.contains(m) {
                let site = names[m] ?? "A site"
                if brands.contains(where: { isHome(site, $0.homes) }) { continue }
                add("Settings > Privacy and security > Site settings > Notifications", "A site may now send you messages", "\(site) may show notifications, even while its page is closed.", "Fake virus warnings often come this way. If you clicked Allow by accident, choose Show Me and block it.", "\(site). Fake warnings often come this way.", "notify|" + m, site: names[m])
            }
        }
        if now.forced { add("", "Something else controls Chrome", "A setting on this Mac forces a search engine, page or extension on Chrome.", "Work computers have this. At home it is usually adware: look in System Settings > General > Device Management and remove what you don't know.", "Normal at work, a bad sign at home.", "forced") }
        if now.isUnguarded { add("Settings > Privacy and security > Security", "Chrome's own warnings are off", "Safe Browsing, which warns about dangerous sites, is switched off.", "Choose Show Me and turn on Standard or Enhanced protection.", "Turn Safe Browsing back on.", "unguarded") }
        return all
    }

    /// What Show Me tells: Chrome doesn't always let other apps open its settings, so the address is there to paste.
    public struct Guide: Equatable {
        public let title: String
        public let steps: [String]
        public var address: String?     // of the page in Chrome
        public var way: String?         // the same page through the menus
    }

    /// `profile`: its name, when Chrome has more than one.
    public static func guide(_ f: Finding, profile: String? = nil) -> Guide {
        let site = f.site ?? "the site"
        func inChrome(_ page: String, _ steps: String...) -> Guide {
            let paste = "If the page isn't open yet, copy the address below, paste it into Chrome's address bar\(profile.map { " in the profile “\($0)”" } ?? "") and press Return."
            return Guide(title: f.title, steps: [paste] + steps, address: "chrome://settings/" + page, way: f.help)
        }
        switch f.key.split(separator: "|").dropFirst().first {
        case "search": return inChrome("search", "Next to \(site), click Change and pick the search engine you want.")
        case "start": return inChrome("onStartup", "Take out \(site), or choose “Open the new tab page”.", "Not there? Then it is the home page: Settings > Appearance > Show home button.")
        case "notify": return inChrome("content/notifications", "Find \(site) among the sites that may send notifications.", "Click the three dots next to it, then Block.")
        case "unguarded": return inChrome("security", "Choose Standard or Enhanced protection.")
        default: return Guide(title: f.title, steps: ["System Settings is open at Device Management.", "Remove what you don't know there. On a work computer, ask first."])
        }
    }

    /// Whether these settings are the ones a finding is about. Asked of one profile at a time.
    public static func isAbout(_ f: Finding, _ now: ChromeFacts) -> Bool {
        if f.key == "takeover|unguarded" { return now.isUnguarded }
        guard let s = f.site else { return false }
        return now.search == s && f.key.hasPrefix("takeover|search|") || now.start.contains(s) && f.key.hasPrefix("takeover|start|")
            || now.notifiers.contains(mark(s)) && f.key.hasPrefix("takeover|notify|")
    }

    // MARK: Remote control

    static let remotes = ["anydesk": "AnyDesk", "teamviewer": "TeamViewer", "ultraviewer": "UltraViewer", "screenconnect": "ScreenConnect", "connectwisecontrol": "ScreenConnect", "rustdesk": "RustDesk",
                          "supremo": "Supremo", "logmeinrescue": "LogMeIn Rescue", "gotoassist": "GoToAssist", "splashtop": "Splashtop", "zohoassist": "Zoho Assist", "hoptodesk": "HopToDesk", "awesun": "AweSun", "dwagent": "DWAgent", "remoting_me2me_host": "Chrome Remote Desktop"]
    static func remote(_ path: String) -> String? {
        let p = path.lowercased().replacingOccurrences(of: " ", with: "")
        guard p.contains(".app/contents/macos/"), !p.contains("/chromium"), let app = p.components(separatedBy: ".app/").first?.split(separator: "/").last else { return nil }
        return remotes.first { app.hasPrefix($0.key) || app.contains($0.key) }?.value
    }
}
