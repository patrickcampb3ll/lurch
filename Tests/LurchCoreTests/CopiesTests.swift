import XCTest
@testable import LurchCore

final class CopiesTests: XCTestCase {
    private var T = ""
    override func setUp() { T = NSTemporaryDirectory() + "lurch-copies-" + UUID().uuidString; try! FileManager.default.createDirectory(atPath: T + "/p/src/deep", withIntermediateDirectories: true); try! FileManager.default.createDirectory(atPath: T + "/aside", withIntermediateDirectories: true) }
    private func write(_ p: String, _ s: String) { try! s.write(toFile: T + "/p/" + p, atomically: false, encoding: .utf8) }
    private func read(_ p: String) -> String? { try? String(contentsOfFile: T + "/" + p, encoding: .utf8) }

    func testWhichFoldersAreProjects() {
        let git: Set<String> = ["/U/me/Documents/shop", "/U/me/Documents/shop/vendor/x", "/U/me/code/app", "/U/me/Downloads/shop", "/U/me", "/U/me/Documents"]
        func p(_ s: String) -> String? { Copies.project(of: s, home: "/U/me", isProject: git.contains) }
        XCTAssertEqual(p("/U/me/Documents/shop/src"), "/U/me/Documents/shop")
        XCTAssertEqual(p("/U/me/Documents/shop/vendor/x"), "/U/me/Documents/shop")
        XCTAssertNil(p("/U/me/Downloads/shop/src"))
        XCTAssertEqual(p("/U/me/code/app"), "/U/me/code/app")
        for no in ["/U/me", "/U/me/", "/U/me/Documents", "/U/me/Desktop/x", "/U/me/.ssh", "/U/me/Library/x", "/U/men/a", "/", "/tmp/x", "/U/me/code/../../other"] { XCTAssertNil(p(no), no) }
    }

    func testPutsEverythingBackAndLosesNothing() throws {
        write("a.txt", "one"); write("src/b.txt", "two"); write("src/deep/c.txt", "three"); write("run.sh", "#!"); chmod(T + "/p/run.sh", 0o755); write("locked", "keep"); chmod(T + "/p/locked", 0o444)
        symlink("a.txt", T + "/p/link"); write("was file", "f")
        try Copies.clone(T + "/p", to: T + "/copy")
        let before = try Copies.list(T + "/copy")!
        XCTAssertTrue(Copies.changes(from: before, to: try Copies.list(T + "/p")!).isEmpty)
        // An agent makes a mess of it.
        write("a.txt", "ONE!"); rename(T + "/p/src/deep", T + "/moved-away"); write("new.txt", "mine")
        mkdir(T + "/p/newdir", 0o755); write("newdir/x", "x"); chmod(T + "/p/run.sh", 0o644); unlink(T + "/p/link"); symlink("/etc/hosts", T + "/p/link")
        rename(T + "/p/was file", T + "/f"); mkdir(T + "/p/was file", 0o755); write("was file/in", "i"); rename(T + "/p/locked", T + "/l")
        let c = Copies.changes(from: before, to: try Copies.list(T + "/p")!)
        XCTAssertEqual(c.gone, ["locked", "src/deep/c.txt"]); XCTAssertEqual(c.added, ["new.txt", "newdir/x", "was file/in"]); XCTAssertEqual(c.changed, ["a.txt", "link", "run.sh", "was file"])
        XCTAssertTrue(try Copies.putBack(T + "/copy", to: T + "/p", aside: T + "/aside").isEmpty)
        XCTAssertEqual(try Copies.list(T + "/p"), try Copies.list(T + "/copy").map { l in l.mapValues { $0 } }.map { l in var l = l; for (k, v) in try! Copies.list(T + "/p")! where v.kind == .folder { l[k] = v }; return l })
        XCTAssertEqual([read("p/a.txt"), read("p/src/deep/c.txt"), read("p/locked"), read("p/was file")], ["one", "three", "keep", "f"])
        XCTAssertEqual([read("aside/new.txt"), read("aside/newdir/x"), read("aside/was file/in")], ["mine", "x", "i"])
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: T + "/p/link"), "a.txt")
        XCTAssertNotEqual(try String(contentsOfFile: "/etc/hosts", encoding: .utf8), "one")
    }

    func testAFolderThatIsGoneOrReplaced() throws {
        write("a", "1"); try Copies.clone(T + "/p", to: T + "/copy"); rename(T + "/p", T + "/away")
        XCTAssertTrue(try Copies.putBack(T + "/copy", to: T + "/p", aside: T + "/aside").isEmpty); XCTAssertEqual(read("p/a"), "1")
        rename(T + "/p", T + "/away2"); symlink(T + "/away", T + "/p")
        XCTAssertThrowsError(try Copies.putBack(T + "/copy", to: T + "/p", aside: T + "/aside"))
        XCTAssertNil(try Copies.list(T + "/away", limit: 1))
    }

    func testWhenToCopyAndHowManyToKeep() {
        let now = Date(); func c(_ f: String, _ hours: Double, _ a: String? = "Codex") -> Copies.Copy { .init(folder: f, agent: a, at: now.addingTimeInterval(-hours * 3600)) }
        XCTAssertTrue(Copies.isDue("/a", [c("/b", 0)], isNewSession: false, now: now))
        XCTAssertFalse(Copies.isDue("/a", [c("/a", 1)], isNewSession: false, now: now)); XCTAssertTrue(Copies.isDue("/a", [c("/a", 1)], isNewSession: true, now: now))
        XCTAssertFalse(Copies.isDue("/a", [c("/a", 0.2)], isNewSession: true, now: now)); XCTAssertTrue(Copies.isDue("/a", [c("/a", 0.2, nil)], isNewSession: true, now: now))
        XCTAssertEqual(Copies.tooMany((0..<7).map { c("/a", Double($0)) } + [c("/b", 200)], now: now).count, 3)
    }
}
