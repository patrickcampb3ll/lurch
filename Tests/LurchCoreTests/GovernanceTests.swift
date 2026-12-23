import XCTest
@testable import LurchCore

final class GovernanceTests: XCTestCase {
    let admin = Admin(agent: "Claude Code", team: "AAA")
    func finding(_ kind: Finding.Kind, by agent: String? = nil) -> Finding {
        var f = Finding(kind: kind, program: "/x", title: "t", body: "", advice: "", key: "\(kind.rawValue)|x")
        f.agent = agent
        return f
    }

    func testOnlyTheAppointedSignedAgent() {
        XCTAssertTrue(Governance.isAdmin(Caller(agent: "Claude Code", team: "AAA", maker: .developer), admin))
        XCTAssertFalse(Governance.isAdmin(Caller(agent: "Claude Code", team: "BBB", maker: .developer), admin))
        XCTAssertFalse(Governance.isAdmin(Caller(agent: "Claude Code", team: nil, maker: .unverified), admin))
        XCTAssertFalse(Governance.isAdmin(Caller(agent: "Claude Code", team: "AAA", maker: .tampered), admin))
        XCTAssertFalse(Governance.isAdmin(Caller(agent: "Codex", team: "AAA", maker: .developer), admin))
        XCTAssertFalse(Governance.isAdmin(Caller(agent: nil, team: nil, maker: .apple), admin))
        XCTAssertFalse(Governance.isAdmin(Caller(agent: "Claude Code", team: "AAA", maker: .developer), nil))
    }

    func testCandidates() {
        func p(_ path: String, _ args: [String], _ m: Maker, _ team: String?) -> Program {
            Program(id: ProcID(pid: 1, start: ""), ppid: 1, group: 1, path: path, arguments: args, maker: m, team: team)
        }
        XCTAssertEqual(Governance.candidate(p("/u/claude/versions/2", ["claude"], .developer, "AAA")), admin)
        XCTAssertNil(Governance.candidate(p("/tmp/claude", ["claude"], .unverified, nil)))
        XCTAssertNil(Governance.candidate(p("/opt/bin/node", ["node", "/opt/bin/gemini"], .developer, "NODE")))
    }

    func testJudgement() {
        func judge(_ a: Action, _ f: Finding, alone: Bool = true, done: Int = 0) -> String {
            switch Governance.judge(a, f, by: admin, alone: alone, doneToday: done) { case .yes: return "yes"; case .ask: return "ask"; case .no: return "no" }
        }
        XCTAssertEqual(judge(.allow, finding(.oddPlace)), "yes")
        XCTAssertEqual(judge(.stopIt, finding(.impostor)), "yes")
        XCTAssertEqual(judge(.allow, finding(.impostor)), "ask")
        for k: Finding.Kind in [.startup, .certificate, .dns, .hosts, .router, .intercepted, .protection, .extensions, .passwordTheft, .tampered] {
            XCTAssertEqual(judge(.allow, finding(k)), "ask")
        }
        XCTAssertEqual(judge(.allow, finding(.oddPlace), alone: false), "ask")
        XCTAssertEqual(judge(.allow, finding(.oddPlace), done: 10), "ask")
        XCTAssertEqual(judge(.allow, finding(.oddPlace, by: "Claude Code")), "no")       // its own doing
        XCTAssertEqual(judge(.allow, finding(.oddPlace, by: "Codex")), "yes")
        XCTAssertEqual(judge(.allow, finding(.agentTool)), "no")
        XCTAssertEqual(judge(.allow, finding(.memory)), "no")
        XCTAssertEqual(judge(.restartChrome, finding(.update)), "no")
    }

    func testLog() {
        func entry(_ s: String, _ before: String) -> LogEntry { LogEntry(date: Date(), who: "A", action: s, about: "b", why: "/c", outcome: "d", before: before) }
        let a = entry("1", "").line, b = entry("2", LogEntry.mark(a)).line, end = LogEntry.mark(b)
        XCTAssertEqual(LogEntry.read(a)?.line, a)
        XCTAssertTrue(LogEntry.isIntact(a + "\n" + b + "\n", last: end))
        XCTAssertFalse(LogEntry.isIntact(a.replacingOccurrences(of: "\"1\"", with: "\"3\"") + "\n" + b, last: end))
        XCTAssertFalse(LogEntry.isIntact(b, last: end))
        XCTAssertFalse(LogEntry.isIntact(a, last: end))      // the end was cut off
        XCTAssertTrue(LogEntry.isIntact("", last: ""))
    }

    func testKeptFile() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let f = KeptFile(u)
        XCTAssertFalse(f.putBack())
        f.write(Data("a".utf8)); XCTAssertFalse(f.putBack())
        try Data("b".utf8).write(to: u)
        XCTAssertTrue(f.putBack())
        XCTAssertEqual(try Data(contentsOf: u), Data("a".utf8))
    }
}
