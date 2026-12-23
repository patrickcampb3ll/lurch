import Foundation

/// What misbehaved and what was done about it. App names and numbers only.
public final class History {
    public struct Entry: Codable, Equatable {
        public var date: Date
        public var kind: String         // cpu, memory, battery, security, action, restart or auto
        public var name: String
        public var detail: String
        public init(date: Date, kind: String, name: String, detail: String) {
            self.date = date; self.kind = kind; self.name = name; self.detail = detail
        }
    }

    public let file: URL
    public private(set) var entries: [Entry] = []

    public init(file: URL, now: Date = Date(), keepDays: Double = 90) {
        self.file = file
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n")
        let all = lines.compactMap { try? d.decode(Entry.self, from: Data($0.utf8)) }
        entries = all.filter { now.timeIntervalSince($0.date) < keepDays * 86400 }
        if entries.count < all.count { write(entries, append: false) }
    }

    public func add(_ e: Entry) { entries.append(e); write([e], append: true) }

    private func write(_ list: [Entry], append: Bool) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = .sortedKeys
        let data = Data(list.compactMap { try? enc.encode($0) }.flatMap { Array($0) + [10] })
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if append, let h = try? FileHandle(forWritingTo: file) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: file, options: .atomic)
        }
    }

    /// Names with the most alerts in the last seven days.
    public func worst(now: Date = Date(), limit: Int = 3) -> [(name: String, count: Int)] {
        var last: [String: Date] = [:]
        let week = entries.filter { e in
            guard ["cpu", "memory", "battery", "security"].contains(e.kind), now.timeIntervalSince(e.date) < 7 * 86400 else { return false }
            // The same trouble within the hour is one alert, not several.
            if let l = last[e.kind + e.name], e.date.timeIntervalSince(l) < 3600 { return false }
            last[e.kind + e.name] = e.date
            return true
        }
        return Dictionary(grouping: week, by: \.name).map { ($0.key, $0.value.count) }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }.prefix(limit).map { (name: $0.0, count: $0.1) }
    }
}
