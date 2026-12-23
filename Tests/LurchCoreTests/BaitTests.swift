import XCTest
@testable import LurchCore

final class BaitTests: XCTestCase {
    private func home() throws -> String {
        let h = NSTemporaryDirectory() + "lurch-bait-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: h + "/.ssh", withIntermediateDirectories: true)
        return h
    }

    func testReadingIsSeenAgainAndAgain() throws {
        let h = try home(), all = Bait.put(home: h)
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.map(\.madeFolder), [false, true])
        for p in all {
            XCTAssertTrue(Bait.works(p))
            XCTAssertNil(Bait.readAt(p))
            for _ in 0..<2 {
                _ = try Data(contentsOf: URL(fileURLWithPath: p.path))
                let at = try XCTUnwrap(Bait.readAt(p))
                XCTAssertLessThan(abs(at.timeIntervalSinceNow), 5)
                XCTAssertTrue(Bait.layOut(p)); XCTAssertNil(Bait.readAt(p))
            }
            XCTAssertNotNil(Agents.secret(p.path, home: h), "the other watchers must know it as a key")
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: p.path)[.posixPermissions] as? Int, 0o600)
        }
        // Changed by someone: no longer ours.
        try "mine".write(toFile: all[0].path, atomically: false, encoding: .utf8)
        XCTAssertFalse(Bait.isOurs(all[0])); XCTAssertFalse(Bait.layOut(all[0])); XCTAssertNil(Bait.readAt(all[0]))
    }

    func testNamesNeverMeetARealOne() {
        var names: Set<String> = []
        for _ in 0..<300 { names.formUnion(Bait.plan(home: "/h").map(\.path)) }
        XCTAssertGreaterThan(names.count, 20)
        for n in ["id_rsa", "id_ed25519", "id_ecdsa", "id_dsa", "config"] { XCTAssertFalse(names.contains("/h/.ssh/" + n)) }
        XCTAssertFalse(names.contains("/h/.aws/credentials")); XCTAssertFalse(names.contains { $0.hasSuffix(".pub") })
    }

    func testOrdinaryNamesAreNoBait() {
        let p = Bait.plan(home: "/h").map(\.path)
        for _ in 0..<300 { for n in Bait.plan(home: "/h").map(\.path) where n.contains(".ssh") { XCTAssertTrue(n.hasPrefix("/h/.ssh/id_ed25519_") || n.hasPrefix("/h/.ssh/id_rsa_"), n) } }
        XCTAssertEqual(p.count, 2)
    }

    func testWhoWasPointedAtIt() throws {
        let h = try home(), p = Bait.put(home: h)[0], name = (p.path as NSString).lastPathComponent
        XCTAssertTrue(Bait.names(p, ["cat", p.path], home: h).file)
        XCTAssertTrue(Bait.names(p, ["sh", "-c", "cd ~/.ssh; cat \(name)"], home: h).file)
        XCTAssertTrue(Bait.names(p, ["tar", "cz", "~/.ssh/"], home: h).folder); XCTAssertFalse(Bait.names(p, ["grep", "-r", "x", h], home: h).folder)
        for q in Bait.plan(home: h) { XCTAssertFalse(Bait.names(Bait.Piece(path: q.path, inode: 0, size: 0, changed: 0), ["cp", "server.js", "server.bak"], home: h).file) }
        let no = Bait.names(p, ["cat", h + "/.ssh/id_rsa", "/", h + "/.sshx"], home: h)
        XCTAssertFalse(no.file || no.folder)

        let line = #"{"type":"assistant","timestamp":"2026-12-23T12:00:00Z","message":{"content":[{"type":"tool_use","id":"1","name":"Read","input":{"file_path":"\#(p.path)"}}]}}"#
        let t = Trail(Data(line.utf8)), at = ISO8601DateFormatter().date(from: "2026-12-23T12:00:05Z")!
        XCTAssertTrue(t.used(name, at: at)); XCTAssertFalse(t.used("other_key", at: at)); XCTAssertFalse(t.used(name, at: at.addingTimeInterval(600)))
    }

    func testAlert() {
        let a = Alert.security(Bait.finding(agent: "Claude Code", program: nil, place: "~/.ssh/x_old")), b = Alert.security(Bait.finding(agent: nil, program: nil, place: "~/.ssh/x_old"))
        XCTAssertEqual(a.actions, [.ignore, .freeze]); XCTAssertEqual(b.actions, [.ignore])
        XCTAssertEqual(a.title, "Claude Code went for a bait key"); XCTAssertEqual(b.title, "Something read a bait key")
        for f in [Bait.finding(agent: "Claude Code", program: nil, place: "~/.ssh/x"), Bait.finding(agent: nil, program: nil, place: "~/.ssh/x")] {
            XCTAssertEqual(Autonomy.answer(to: f), .ring)
            if case .no = Governance.judge(.allow, f, by: Admin(agent: "Codex", team: "T"), alone: true, doneToday: 0) {} else { XCTFail("only the user decides about bait") }
        }
    }
}
