import Darwin
import Foundation
import LurchCore

/// Follows AI agents and everything they start. macOS says when one of them starts something, so even
/// programs that are over in a few milliseconds are usually seen.
final class Shadow {
    struct Sight {
        var id: ProcID
        var ppid: Int32
        var group: Int32
        var path: String
        var arguments: [String]
        var isPiped: Bool
        var folder: String
    }
    var onSight: ((Sight) -> Void)?

    private let queue = DispatchQueue(label: "shadow", qos: .userInteractive)
    private var sources: [Int32: DispatchSourceProcess] = [:]
    private var last: [Int32: (path: String, arguments: [String])] = [:]
    private let most = 1000

    func follow(_ pids: [Int32]) { queue.async { pids.forEach { self.follow($0, news: false) } } }

    private func follow(_ pid: Int32, news: Bool) {
        guard pid > 1, sources[pid] == nil, sources.count < most else { return }
        let s = DispatchSource.makeProcessSource(identifier: pid, eventMask: [.fork, .exec, .exit], queue: queue)
        sources[pid] = s
        s.setEventHandler { [weak self, weak s] in
            guard let self, let s else { return }
            if s.data.contains(.exec) { look(pid) }
            if s.data.contains(.fork) { children(of: pid) }
            if s.data.contains(.exit) {
                s.cancel()
                last[pid] = nil
                sources[pid] = nil
            }
        }
        s.resume()
        if news { look(pid) } else { last[pid] = (Sentry.path(pid), Sentry.arguments(pid)) }
        children(of: pid)       // those it started before we followed it
    }

    private func children(of pid: Int32) {
        var pids = [Int32](repeating: 0, count: 256)
        let got = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<Int32>.size))
        guard got > 0 else { return }
        for c in pids where c > 0 && sources[c] == nil {
            last[c] = last[pid]     // until it becomes something else it is a copy of its parent
            follow(c, news: true)
        }
    }

    private func look(_ pid: Int32) {
        let arguments = Sentry.arguments(pid), path = Sentry.path(pid)
        guard !path.isEmpty, !arguments.isEmpty else { return }
        if let l = last[pid], l.path == path, l.arguments == arguments { return }
        var i = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return }
        last[pid] = (path, arguments)
        onSight?(Sight(id: ProcID(pid: pid, start: "\(i.pbi_start_tvsec).\(i.pbi_start_tvusec)"), ppid: Int32(i.pbi_ppid),
                       group: Int32(i.pbi_pgid), path: path, arguments: arguments, isPiped: Sentry.readsFromPipe(pid), folder: Sentry.folder(pid)))
    }
}
