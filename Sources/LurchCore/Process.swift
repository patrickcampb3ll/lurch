import Foundation

/// A pid alone can be reused, so a process is known by its pid and start time.
public struct ProcID: Hashable {
    public let pid: Int32
    public let start: String
    public init(pid: Int32, start: String) { self.pid = pid; self.start = start }

    public var startDate: Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return f.date(from: start)
    }
}

public struct Proc: Equatable {
    public let id: ProcID
    public let ppid: Int32
    public let cpu: Double      // processor seconds used so far
    public let path: String
    public init(id: ProcID, ppid: Int32, cpu: Double, path: String) {
        self.id = id; self.ppid = ppid; self.cpu = cpu; self.path = path
    }

    /// The outermost app the process belongs to: helpers count towards their app.
    public var appPath: String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    public var name: String { Self.name(of: appPath ?? path) }

    public static func name(of path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }
}

public enum PS {
    public static let columns = "pid=,ppid=,lstart=,time=,comm="

    /// Processor time as ps prints it: 1570:14.85, 1:02:03 or 2-01:02:03.
    public static func seconds(_ text: String) -> Double? {
        let halves = text.split(separator: "-")
        guard let clock = halves.last, halves.count <= 2 else { return nil }
        var total = 0.0
        for part in clock.split(separator: ":") {
            guard let n = Double(part) else { return nil }
            total = total * 60 + n
        }
        if halves.count == 2 {
            guard let days = Double(halves[0]) else { return nil }
            total += days * 86400
        }
        return total
    }

    public static func parse(_ text: String) -> [Proc] {
        text.split(separator: "\n").compactMap { line in
            // pid ppid Tue Dec 1 10:00:00 2026 time path (which may hold spaces)
            let f = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
            guard f.count == 9, let pid = Int32(f[0]), let ppid = Int32(f[1]),
                  let cpu = seconds(String(f[7])) else { return nil }
            return Proc(id: ProcID(pid: pid, start: f[2...6].joined(separator: " ")), ppid: ppid,
                        cpu: cpu, path: f[8].trimmingCharacters(in: .whitespaces))
        }
    }
}
