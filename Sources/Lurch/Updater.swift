import AppKit
import LurchCore
import Security

/// Fetches a newer Lurch, makes sure it's really him, and changes places with it.
final class Updater {
    struct Trouble: Error { var why: String; var byHand = false }      // byHand: the download page is opened instead
    static let page = URL(string: "https://github.com/patrickcampb3ll/lurch/releases/latest")!
    /// Signed by the maker of Lurch with a Developer ID, and checked by Apple.
    private static let own = "identifier \"app.lurch.mac\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
        + "and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"3TCB4PAQ8P\" and notarized"

    private let folder: URL
    init(folder: URL) { self.folder = folder }

    /// Not for the main thread. When this returns, the new one is in place.
    func update(to version: String, app: URL = Bundle.main.bundleURL) throws {
        let fm = FileManager.default, parent = app.deletingLastPathComponent()
        guard let new = Version(version), let mine = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(Version.init), mine < new else { throw Trouble(why: "That isn't a newer version.") }
        guard !app.path.contains("/AppTranslocation/") else { throw Trouble(why: "I can't change the place I run from. Drag the new one to Applications.", byHand: true) }
        guard fm.isWritableFile(atPath: parent.path), fm.isWritableFile(atPath: app.path) else { throw Trouble(why: "I may not change the folder I'm in. Drag the new one over this one.", byHand: true) }

        let work = folder.appendingPathComponent("update-\(UUID().uuidString)"), disk = work.appendingPathComponent("disk")
        try fm.createDirectory(at: disk, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { discard(work) }
        let image = work.appendingPathComponent("Lurch.dmg")
        try fetch(version, to: image)
        guard run("/usr/bin/hdiutil", ["attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-quiet", "-mountpoint", disk.path]) else { throw Trouble(why: "The download is damaged.") }
        // Beside the old one, so that changing places is one step.
        let staged = parent.appendingPathComponent(".Lurch-\(UUID().uuidString).app")
        let copied = run("/usr/bin/ditto", [disk.appendingPathComponent("Lurch.app").path, staged.path])
        if !run("/usr/bin/hdiutil", ["detach", disk.path, "-quiet"]) { _ = run("/usr/bin/hdiutil", ["detach", disk.path, "-force", "-quiet"]) }
        defer { if fm.fileExists(atPath: staged.path) { discard(staged) } }
        guard copied else { throw Trouble(why: "It couldn't be copied.") }
        try Self.check(staged, is: new)
        guard renamex_np(staged.path, app.path, UInt32(RENAME_SWAP)) == 0 else { throw Trouble(why: "macOS didn't let me: \(String(cString: strerror(errno))). Drag the new one over this one.", byHand: true) }
    }

    /// The copy itself is checked, not the disk it came from.
    static func check(_ app: URL, is version: Version) throws {
        var s = stat(), code: SecStaticCode?, need: SecRequirement?
        guard lstat(app.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(own as CFString, [], &need) == errSecSuccess, let need else { throw Trouble(why: "The download isn't an app.") }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, need) == errSecSuccess else { throw Trouble(why: "It isn't signed by Lurch's maker and checked by Apple. I threw it away.") }
        // From the signed code, not from what the download is called: an old one with a known hole isn't an update.
        var info: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let plist = (info as? [CFString: Any])?[kSecCodeInfoPList] as? [String: Any]
        guard (plist?["CFBundleShortVersionString"] as? String).flatMap(Version.init) == version else { throw Trouble(why: "It's another version than it says.") }
    }

    private func fetch(_ version: String, to file: URL) throws {
        if Switch.text("supportDir") != nil, let from = Switch.text("updateFrom") { return try FileManager.default.copyItem(atPath: from, toPath: file.path) }
        let u = URL(string: "https://github.com/patrickcampb3ll/lurch/releases/download/v\(version)/Lurch.dmg")!
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForResource = 600
        let done = DispatchSemaphore(value: 0)
        var failure: Error? = Trouble(why: "It couldn't be downloaded.")
        URLSession(configuration: c).downloadTask(with: u) { got, answer, _ in
            if let got, (answer as? HTTPURLResponse)?.statusCode == 200 { do { try FileManager.default.moveItem(at: got, to: file); failure = nil } catch { failure = error } }
            done.signal()
        }.resume()
        done.wait()
        if let failure { throw failure }
    }

    /// To the Trash. In a test, to the test's own folder.
    private func discard(_ u: URL) {
        let fm = FileManager.default
        guard Switch.text("supportDir") != nil else { try? fm.trashItem(at: u, resultingItemURL: nil); return }
        let bin = folder.appendingPathComponent("trash")
        try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
        try? fm.moveItem(at: u, to: bin.appendingPathComponent(UUID().uuidString))
    }

    /// Opens Lurch again once this one has ended.
    static func openAgain() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // macOS can refuse for a moment after the old one ended. A test's switches are handed on, so that it stays a test.
        let own = Switch.text("supportDir") == nil ? [] : ["--args"] + CommandLine.arguments.dropFirst()
        p.arguments = ["-c", "old=$1; app=$2; shift 2; while kill -0 $old 2>/dev/null; do sleep 0.2; done; for i in 1 2 3 4 5; do /usr/bin/open -n \"$app\" \"$@\" && exit; sleep 1; done",
                       "lurch", "\(getpid())", Bundle.main.bundlePath] + own
        try? p.run()
    }

    private func run(_ tool: String, _ arguments: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
