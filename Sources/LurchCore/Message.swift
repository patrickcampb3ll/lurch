import Foundation

/// Reads a message someone isn't sure about, and names the tricks in it. Nothing is opened, looked up or kept.
extension Scams {
    public struct Sign: Equatable {
        public let title: String
        public let line: String
        public let isClear: Bool        // enough by itself
    }
    public struct Verdict: Equatable {
        public let title: String
        public let signs: [Sign]
        public let advice: String
        public var isBad: Bool { signs.contains(where: \.isClear) || signs.count > 1 }
    }

    static let shorteners: Set<String> = ["bit.ly", "tinyurl.com", "t.co", "is.gd", "cutt.ly", "rb.gy", "ow.ly", "goo.gl", "shorturl.at", "tiny.cc", "s.id", "t.ly", "v.gd", "rebrand.ly", "buff.ly"]

    struct Link { var host: String; var before: String?; var isWhole: Bool }      // before: what stands in front of an @
    static func links(_ text: String) -> [Link] {
        let r = try! NSRegularExpression(pattern: #"(https?://)?(?:([^\s/@<>"'()]{1,100})@)?((?:[\p{L}\p{N}](?:[\p{L}\p{N}-]{0,61})\.)+(?:[\p{L}][\p{L}\p{N}-]{1,23})|\d{1,3}(?:\.\d{1,3}){3})(?![\p{L}\p{N}@])"#, options: .caseInsensitive)
        let s = text as NSString
        return r.matches(in: text, range: NSRange(location: 0, length: s.length)).prefix(200).map { m in
            func part(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : s.substring(with: m.range(at: i)) }
            return Link(host: (part(3) ?? "").lowercased(), before: part(2), isWhole: part(1) != nil)
        }
    }

    /// Nil when there is nothing to judge.
    public static func message(_ text: String, home: String) -> Verdict? {
        let text = String(text.prefix(20_000))
        guard text.contains(where: \.isLetter) || !links(text).isEmpty else { return nil }
        var t = text.lowercased()
        for (a, b) in [("’", "'"), ("‘", "'"), ("“", "\""), ("”", "\"")] { t = t.replacingOccurrences(of: a, with: b) }
        t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var signs: [Sign] = []
        func add(_ title: String, _ line: String, clear: Bool = false) { if !signs.contains(where: { $0.title == title }) { signs.append(Sign(title: title, line: line, isClear: clear)) } }
        /// Said, and not warned against: "never send us your code" isn't asking for it.
        func says(_ pattern: String) -> Bool {
            var from = t.startIndex
            while let r = t.range(of: pattern, options: .regularExpression, range: from..<t.endIndex) {
                // Only in the same sentence, and not "don't worry, just ...".
                let before = t[..<r.lowerBound].suffix(28).split(omittingEmptySubsequences: false, whereSeparator: { ".!?;".contains($0) }).last ?? ""
                if before.range(of: #"\b(don't|do not|never|won't|will not|not to|nobody|no one)\b(?! (worry|panic|tell|ignore|wait|hang up|hesitate|delay|forget))"#, options: .regularExpression) == nil { return true }
                from = r.upperBound > r.lowerBound ? r.upperBound : t.index(after: r.lowerBound)
                if from >= t.endIndex { break }
            }
            return false
        }

        // Links
        let all = links(text), threatens = says(#"(suspend|locked|limited|restricted|deactivat|on hold|unusual|unauthori[sz]ed|verify your|confirm your|update your (payment|billing)|payment (was )?(declined|failed)|expire)"#)
        for l in all {
            if l.isWhole, let b = l.before { add("The link hides where it goes", "It starts with “\(b.prefix(40))”, but it leads to \(l.host).", clear: true) }
            else if let b = poses(l.host) { add("It isn't \(b.name)'s address", "\(l.host) only looks like it.", clear: true) }
            else if !l.isWhole { if shorteners.contains(l.host) { add("The link is shortened", "I can't see where \(l.host) leads.") } }
            else if shorteners.contains(l.host) { add("The link is shortened", "I can't see where \(l.host) leads.") }
            else if l.host.allSatisfy({ $0.isNumber || $0 == "." }) { add("The link has no name", "It leads to a bare number, \(l.host). Companies don't do that.") }
            else if l.host.contains("xn--") || l.host.contains(where: { !$0.isASCII }) { add("The link has unusual letters", "Some letters look like others, so read \(l.host) closely.") }
            else if threatens, let b = brands.first(where: { t.range(of: "\\b\($0.name.lowercased())\\b", options: .regularExpression) != nil }), !brands.contains(where: { isHome(l.host, $0.homes) }) {
                add("It says \(b.name), the link says something else", "It leads to \(l.host).")
            }
        }

        // What it wants
        if says(#"(pay|settle|paid)\b.{0,40}\b(with|in|by|using|via)\b.{0,25}(gift|itunes|google play|steam|apple) ?cards?"#) || (says(#"\b(buy|purchase|get|grab|pick up)\b.{0,50}(gift|itunes|google play|steam|apple) cards?"#) && says(#"\b(send|text|email|read|give|scratch|reimburse|pay you back)\b"#)) {
            add("It wants gift cards", "No company, office or boss is paid that way.", clear: true)
        }
        if says(#"(bitcoin|btc|crypto)\s*(atm|machine|kiosk)"#) || says(#"\b(move|transfer|send|withdraw)\b.{0,40}(money|funds|savings|balance)\b.{0,60}\bto (a|an|the|your|our|this)( new)? (safe|secure|secured|protected|federal)( \w+)? (account|wallet|locker|vault)\b"#) {
            add("It wants you to move your money to safety", "Banks and the police never ask for that.", clear: true)
        }
        if says(#"\b(send|give|tell|read|text|forward|share|reply)\b.{0,25}\b(me|us|with|back)\b.{0,50}\b((verification|security|login|one.time|6.digit|six.digit|sms) (code|pin|password)|codes? (that )?(you|we|i) (just |have just )?(got|get|received|sent|texted)\b)"#) {
            add("It asks for a code", "Whoever has that code can get into your account.", clear: true)
        }
        if says(#"\b(reply|send|confirm|verify|provide|give|enter)\b.{0,40}\b(password|social security( number)?|ssn|card number|cvv|bank details|account number|seed phrase|recovery phrase)\b"#) {
            add("It asks for something secret", "Real companies don't ask for that in a message.")
        }
        if says(#"\b(install|download|open|run|get|use)\b.{0,40}(anydesk|teamviewer|ultraviewer|screenconnect|rustdesk|supremo|quick ?support)"#) {
            add("It wants to get into your Mac", "Fine only if you called them yourself, on a number you looked up.", clear: true)
        } else if says(#"\b(give|allow|grant|accept)\b.{0,30}remote (access|control|desktop|support)"#) {
            add("It wants to get into your Mac", "Fine only if you called them yourself, on a number you looked up.")
        }
        if says(#"(recorded|recording|footage|webcam|video of you|your camera)"#), says(#"\b(bitcoin|btc|crypto|wallet|pay)\b"#), says(#"(contacts|friends|family|everyone|publish|release|leak)"#) {
            add("It threatens you with a recording", "This is sent to millions of people. There is almost never a recording.", clear: true)
        }
        if t.count < 20_000, let f = paste(text, home: home) ?? text.split(separator: "\n").lazy.compactMap({ paste(String($0), home: home) }).first {
            add("It holds a command for your Mac", f.body, clear: true)
        }
        if says(#"(new (number|phone)|(lost|broke|dropped|smashed|damaged) my phone|my phone (is )?(broke|broken|died))"#), says(#"\b(mom|mum|mama|dad|papa|grandma|grandpa|nana|son|daughter)\b"#) {
            add("“This is my new number”", "Call the old number before you believe it.")
        }
        if says(#"(unpaid|outstanding|overdue|redeliver\w*|customs|held|toll)\b.{0,80}\b(fee|toll|balance|payment|package|parcel|charge)"#), all.contains(where: { !$0.host.hasSuffix(".gov") && $0.before == nil }) {
            add("A small fee, with a link", "Look it up on the company's own site instead.")
        }
        if says(#"(\+?1[\s\-.]?)?\(?\b[2-9]\d\d\)?[\s\-.]?\d{3}[\s\-.]?\d{4}\b"#), says(#"\bcall\b"#), says(#"(charged|renew|invoice|unauthori[sz]ed|refund|virus|suspicious|subscription|cancel|warrant|did ?n[o']t (make|authori[sz]e))"#) {
            add("It wants you to call its number", "Call the one on your card or bill instead.")
        }
        if says(#"(you('ve| have)? (won|been (selected|chosen))|claim your (prize|reward|gift|winnings)|lottery|inheritance|unclaimed (funds|money))"#) { add("It promises you something", "You can't win what you didn't enter.") }
        if says(#"(guaranteed (returns?|profits?)|double your (money|bitcoin|investment)|risk.free (profits?|investment))"#) { add("It promises sure profit", "There is no such thing.", clear: true) }
        if says(#"\$ ?\d[\d,]*.{0,25}(per|a|each|/) ?(day|hour|week)"#), says(#"(whatsapp|telegram|no experience|part.time|from home|remote)"#) { add("An easy job, out of nowhere", "These end with you paying them.") }
        if says(#"(warrant|arrest(ed)?|lawsuit|legal action|deport)"#) { add("It threatens you", "The police and the tax office don't do that in a message.") }
        if says(#"(immediately|act now|right away|urgent|final (notice|warning)|last (warning|chance)|(within|in the next) (\d+|twenty.four|a few) ?(hours?|minutes?|hrs?)|(will|has|have) be(en)? (suspended|closed|locked|disabled|terminated|deactivated|limited|restricted))"#) {
            add("It rushes you", "Hurry keeps people from thinking. You have time.")
        }
        if t.range(of: #"((don'?t|do not) (tell|inform|mention)( this)?( to)? (anyone|anybody|your|mom|mum|dad|the bank|them|the teller)|keep (this|it) (between us|secret|confidential|quiet))"#, options: .regularExpression) != nil {
            add("It asks you to keep it secret", "So that nobody can warn you.")
        }

        signs = signs.filter(\.isClear) + signs.filter { !$0.isClear }
        let bad = signs.contains(where: \.isClear) || signs.count > 1
        return Verdict(title: bad ? "This looks like a scam" : signs.isEmpty ? "I don't see a trick I know" : "Be careful with this", signs: signs,
            advice: signs.isEmpty ? "That doesn't make it safe. If it wants money, a code or a quick answer, first check with the person or company in a way you already know."
                : bad ? "Don't click, call or answer. If it could be real, reach the person or company in a way you already know, such as the number on your card."
                : "One sign can be harmless. Check with the person or company in a way you already know, not with what's in the message.")
    }
}
