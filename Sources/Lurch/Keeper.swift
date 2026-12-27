import AppKit
import LurchCore

/// Copies the project folders agents work in, and puts one back when asked.
final class Keeper: ObservableObject {
    @Published private(set) var copies: [Copies.Copy] = []
    @Published private(set) var working: String?        // the id of the copy being put back
    @Published private(set) var said: String?
    @Published private(set) var trouble: [String: String] = [:]     // folders that couldn't be copied, and why

    private let root: URL, index: KeptFile, home: String
    private let queue = DispatchQueue(label: "copies", qos: .utility)
    private let freezer: Freezer
    private var all: [Copies.Copy] = []                 // on `queue`
    private var tidiedAt = Date.distantPast
    private var sessions: Set<String> = [], failed: [String: Date] = [:]
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "copies") }

    init(folder: URL, home: String, freezer: Freezer) {
        root = folder.appendingPathComponent("copies.noindex")      // Spotlight leaves these alone
        index = KeptFile(folder.appendingPathComponent("copies.json"))
        (self.home, self.freezer) = (home, freezer)
        if let d = index.read(), let c = try? JSONDecoder().decode([Copies.Copy].self, from: d) { all = c.filter { FileManager.default.fileExists(atPath: place($0)) } }
        copies = all
    }

    func place(_ c: Copies.Copy) -> String { root.appendingPathComponent(c.id).path + "/" + c.name }
    /// Never waited for: this queue can be busy with a big project, or with macOS asking for a folder.
    func check(meddled: @escaping () -> Void) {
        queue.async { [self] in
            if index.putBack() { DispatchQueue.main.async(execute: meddled) }
            if Date().timeIntervalSince(tidiedAt) > 3600 { tidy() }     // also when it's turned off: a week is a week
        }
    }

    /// macOS asks about these folders the first time they are looked in: now, while someone is here to answer,
    /// and not when an agent happens to start.
    func askForFolders() {
        queue.async { [self] in for f in Copies.guarded { _ = try? FileManager.default.contentsOfDirectory(atPath: home + "/" + f) } }
    }

    /// An agent, or something it started, is at work in a folder.
    func isAtWork(_ agent: String, in cwd: String, session: String) {
        guard Self.isOn else { return }
        queue.async { [self] in
            guard let project = Copies.project(of: cwd, home: home, isProject: { FileManager.default.fileExists(atPath: $0 + "/.git") }) else { return }
            let now = Date(), isNew = !sessions.contains(session + "|" + project)
            if let f = failed[project], now.timeIntervalSince(f) < 1800 { return }
            guard Copies.isDue(project, all, isNewSession: isNew, now: now) else { sessions.insert(session + "|" + project); return }
            do {
                try copy(project, agent)
                sessions.insert(session + "|" + project)
                failed[project] = nil
                DispatchQueue.main.async { self.trouble[project] = nil }
            } catch {
                failed[project] = now
                let why = (error as? Copies.Trouble)?.why ?? error.localizedDescription
                DispatchQueue.main.async { self.trouble[project] = why }
            }
            tidy()
        }
    }

    @discardableResult private func copy(_ project: String, _ agent: String?) throws -> Copies.Copy {
        let fm = FileManager.default
        var disk = statfs()
        guard statfs(home, &disk) == 0, Double(disk.f_bavail) * Double(disk.f_bsize) > 10e9 else { throw Copies.Trouble("Less than 10 GB is free.") }
        guard try Copies.list(project, limit: 200_000) != nil else { throw Copies.Trouble("It has more than 200,000 files.") }
        let c = Copies.Copy(folder: project, agent: agent, at: Date()), own = root.appendingPathComponent(c.id)
        try fm.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var r = root; try? r.setResourceValues(values)
        do { try Copies.clone(project, to: place(c)) } catch { discard(own); throw error }
        all.append(c)
        keep()
        return c
    }

    private func tidy() {
        tidiedAt = Date()
        let old = Copies.tooMany(all, now: Date())
        guard !old.isEmpty else { return }
        old.forEach { discard(root.appendingPathComponent($0.id)) }
        all.removeAll { c in old.contains { $0.id == c.id } && !FileManager.default.fileExists(atPath: place(c)) }
        keep()
    }
    /// To the Trash. In a test, to the test's own folder.
    private func discard(_ u: URL) {
        let fm = FileManager.default
        guard Switch.text("supportDir") != nil else { try? fm.trashItem(at: u, resultingItemURL: nil); return }
        let bin = root.deletingLastPathComponent().appendingPathComponent("trash")
        try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
        try? fm.moveItem(at: u, to: bin.appendingPathComponent(UUID().uuidString))
    }
    private func keep() {
        if let d = try? JSONEncoder().encode(all) { index.write(d) }
        let c = all
        DispatchQueue.main.async { self.copies = c }
    }

    /// What is different now from the copy. Calls back on the main thread.
    func changes(since c: Copies.Copy, done: @escaping (String) -> Void) {
        queue.async { [self] in
            var text = "It isn't there now, and would come back whole."
            do {
                let old = try Copies.list(place(c)) ?? [:]
                if FileManager.default.fileExists(atPath: c.folder) {
                    let d = Copies.changes(from: old, to: try Copies.list(c.folder) ?? [:])
                    text = d.isEmpty ? "Nothing changed since." : "Since then: \(d.said)."
                }
            } catch { text = (error as? Copies.Trouble)?.why ?? error.localizedDescription }
            DispatchQueue.main.async { done(text) }
        }
    }

    /// Makes the project as it was in the copy. The agents stand still meanwhile.
    func goBack(to c: Copies.Copy) {
        guard working == nil else { return }
        working = c.id; said = nil
        queue.async { [self] in
            let done = DispatchSemaphore(value: 0)
            var text = ""
            freezer.whileFrozen { [self] in
                text = goBackNow(c)
                done.signal()
            }
            done.wait()
            tidy()
            DispatchQueue.main.async { self.working = nil; self.said = text }
        }
    }

    private func goBackNow(_ c: Copies.Copy) -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: place(c)) else { return "That copy is gone. Nothing was changed." }
        do {
            // How it is now is kept first: this can be undone too. Without it, nothing is touched.
            if fm.fileExists(atPath: c.folder) { try copy(c.folder, nil) }
            else { try fm.createDirectory(atPath: (c.folder as NSString).deletingLastPathComponent, withIntermediateDirectories: true) }
        } catch { return "Nothing was changed: how it is now couldn't be copied. \((error as? Copies.Trouble)?.why ?? error.localizedDescription)" }
        let aside = root.appendingPathComponent("aside")
        do {
            try fm.createDirectory(at: aside, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { if (try? fm.contentsOfDirectory(atPath: aside.path))?.isEmpty == false { discard(aside) } }
            let left = try Copies.putBack(place(c), to: c.folder, aside: aside.path)
            let time = c.at.formatted(date: .abbreviated, time: .shortened)
            if left.isEmpty { return "\(c.name) is as it was on \(time)." }
            let n = left.changed + left.added + left.gone
            return "\(c.name) is only partly back: \(n.count) \(n.count == 1 ? "file is" : "files are") still different, such as \(n[0]). How it was before is the newest copy."
        } catch { return "It didn't finish: \((error as? Copies.Trouble)?.why ?? error.localizedDescription) How it was before is the newest copy." }
    }
}
