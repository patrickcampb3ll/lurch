import AppKit
import LurchCore

/// The everyday Chrome. Copies that tools start with their own data folder are left alone.
struct Chrome {
    /// Only tests set this: a throwaway data folder, and the Chrome that uses it.
    static let testFolder = Switch.text("chromeDataDir")

    let main: Proc
    let appPath: String

    static var dataFolder: URL {
        testFolder.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Google/Chrome")
    }

    static func isChrome(_ p: Proc) -> Bool { p.appPath?.hasSuffix("/Google Chrome.app") ?? false }

    static func running(_ procs: [Proc]) -> Chrome? {
        for p in procs where p.path.hasSuffix("/Google Chrome.app/Contents/MacOS/Google Chrome") {
            let args = System.arguments(p.id.pid)
            let ours = testFolder.map { args.contains("--user-data-dir=\($0)") } ?? !args.contains("--user-data-dir")
            if ours, let app = p.appPath { return Chrome(main: p, appPath: app) }
        }
        return nil
    }

    static func culprit(_ p: Proc) -> Culprit {
        let args = System.arguments(p.id.pid)
        if args.contains("--extension-process") { return .chromeOther("A Chrome extension") }
        if args.contains("--type=renderer") { return .chromeTab }
        if args.contains("--type=gpu-process") { return .chromeOther("Chrome's graphics") }
        return .chromeOther("Chrome")
    }

    static func stopTab(_ id: ProcID) -> String {
        guard System.process(id.pid)?.id == id, System.arguments(id.pid).contains("--type=renderer") else {
            return "That tab had already closed."
        }
        return kill(id.pid, SIGTERM) == 0 ? "Stopped the tab." : "The tab could not be stopped."
    }

    private static var profileState: [String: Any] {
        guard let data = try? Data(contentsOf: dataFolder.appendingPathComponent("Local State")),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return all["profile"] as? [String: Any] ?? [:]
    }

    static var openProfiles: Int { max(1, (profileState["last_active_profiles"] as? [String])?.count ?? 1) }

    static func profileName(_ folder: String) -> String? {
        ((profileState["info_cache"] as? [String: Any])?[folder] as? [String: Any])?["name"] as? String
    }

    /// Brings Chrome forward, in this profile, with a new tab. Tried with 159: when the profile was already open,
    /// Chrome showed an empty tab instead of its settings; when it wasn't, the settings opened.
    static func open(_ address: String, profile: String?) {
        let running = Self.running(System.processes())
        guard let app = running?.appPath ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")?.path else { return }
        var args = ["-n", "-a", app, "--args"]
        if let profile { args.append("--profile-directory=\(profile)") }
        if let t = testFolder { args += ["--user-data-dir=\(t)", "--no-first-run", "--use-mock-keychain"] }
        System.run("/usr/bin/open", args + [address])
        guard let pid = running?.main.id.pid else { return }
        DispatchQueue.main.async { _ = NSRunningApplication(processIdentifier: pid)?.activate(options: []) }
    }

    var facts: RestartPolicy.Facts {
        .init(openFor: main.id.startDate.map { Date().timeIntervalSince($0) } ?? 0,
              awayFor: System.secondsAway,
              busy: Self.isBusy,
              downloading: Self.downloading, openProfiles: Self.openProfiles)
    }

    /// Playing, in a call, or otherwise keeping the Mac awake.
    static var isBusy: Bool { System.run("/usr/bin/pmset", ["-g", "assertions"]).contains("(Google Chrome") }

    /// nil when macOS does not let us look.
    static var downloading: Bool? {
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        return files.contains {
            guard $0.pathExtension == "crdownload",
                  let d = try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return false }
            return Date().timeIntervalSince(d) < 600
        }
    }

    /// Close Chrome and open it again with its tabs. Blocks for some seconds. On his own Lurch never
    /// forces it: a stuck Chrome is left as it is. Then nobody should notice either: Chrome comes back
    /// in front only if it was there, and not over someone who has started on something else.
    func restart(onHisOwn: Bool, spareCopy: URL) -> String {
        let profile = Self.profileState["last_used"] as? String ?? "Default"
        let pid = main.id.pid
        guard System.process(pid)?.id == main.id else { return "Chrome had already closed." }
        let wasInFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        let asked = Date()
        kill(pid, SIGTERM)          // a normal quit. SIGKILL would lose the tabs.
        var forced = false
        let deadline = Date().addingTimeInterval(onHisOwn ? 60 : 20)
        while System.process(pid)?.id == main.id {
            if Date() > deadline {
                if onHisOwn { return "Chrome did not close when asked, so I left it alone." }
                kill(pid, SIGKILL)
                forced = true
                sleep(1)
                break
            }
            usleep(200_000)
        }
        sleep(1)
        let fm = FileManager.default
        try? fm.trashItem(at: spareCopy, resultingItemURL: nil)
        try? fm.createDirectory(at: spareCopy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: Self.dataFolder.appendingPathComponent("\(profile)/Sessions"), to: spareCopy)
        // Naming the profile skips Chrome's "who's using Chrome" screen.
        let toFront = !onHisOwn || RestartPolicy.comesBackInFront(
            wasInFront: wasInFront, sinceTouch: System.secondsSinceTouch, sinceAsked: Date().timeIntervalSince(asked))
        var args = (toFront ? [] : ["-g"]) + (Self.testFolder == nil ? [] : ["-n"])
        args += ["-a", appPath, "--args", "--profile-directory=\(profile)", "--restore-last-session"]
        if let t = Self.testFolder { args += ["--user-data-dir=\(t)", "--no-first-run", "--use-mock-keychain"] }
        System.run("/usr/bin/open", args)
        sleep(4)
        guard Self.running(System.processes()) != nil else { return "Chrome closed but did not reopen." }
        return forced ? "Chrome was stuck and had to be forced. It may ask to restore your tabs."
            : "Restarted Chrome with your tabs."
    }
}
