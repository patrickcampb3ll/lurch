import XCTest
@testable import LurchCore

final class TimelineTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)
    func deed(_ path: String, _ args: [String], at: TimeInterval = 0) -> Deed? {
        let p = Program(id: ProcID(pid: 9, start: "s"), ppid: 1, group: 9, path: path, arguments: [path] + args, maker: .apple)
        return Deed(p, agent: "Codex", folder: "app", home: "/Users/x", now: now.addingTimeInterval(at))
    }

    func testNothingSecretIsKept() throws {
        let all = [
            deed("/usr/bin/curl", ["-H", "Authorization: Bearer SECRET", "https://me:SECRET@api.example.com/SECRET?key=SECRET"]),
            deed("/usr/bin/git", ["commit", "-m", "SECRET https://no.example"]),
            deed("/usr/bin/git", ["-c", "http.extraheader=SECRET", "push"]),
            deed("/usr/bin/git", ["clone", "https://SECRET@github.com/a/b"]),
            deed("/usr/bin/python3", ["-c", "print('SECRET')"]),
            deed("/usr/bin/python3", ["/Users/x/SECRET/run.py", "--password=SECRET"]),
            deed("/usr/bin/security", ["find-generic-password", "-s", "SECRET", "-w"]),
            deed("/bin/cat", ["/Users/x/.ssh/SECRET"]),
            deed("/usr/bin/ssh", ["-i", "SECRET", "-p", "22", "me@host.example", "echo SECRET"]),
            deed("/usr/bin/scp", ["SECRET.txt", "me@box:/SECRET"]),
            deed("/usr/local/bin/tool", ["SECRET"]),
            deed("/usr/local/bin/aws", ["SECRET"]),
        ].compactMap { $0 }
        XCTAssertEqual(all.count, 12)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(all), as: UTF8.self).contains("SECRET"))
        XCTAssertEqual(all.map(\.title), ["curl", "git commit", "git", "git clone", "python3", "python3 run.py", "security find-generic-password", "cat", "ssh", "scp", "tool", "aws"])
        XCTAssertEqual(all.map(\.sites), [["api.example.com"], [], [], ["github.com"], [], [], [], [], ["host.example"], ["box"], [], []])
        XCTAssertEqual(all[7].secret, "your SSH keys")
        XCTAssertEqual(all[6].secret, "a password in your keychain")
    }

    func testShellsAndAgentsAreLeftOut() {
        XCTAssertNil(deed("/bin/zsh", ["-c", "x"]))
        let bash = Program(id: ProcID(pid: 9, start: "s"), ppid: 1, group: 9, path: "/bin/bash", arguments: ["bash"], maker: .apple)
        XCTAssertEqual(Deed(bash, agent: "A", folder: "", alert: "Odd", home: "/Users/x", now: now)?.alert, "Odd")
        XCTAssertNil(deed("/u/claude/versions/2", []))
    }

    func testRepeatsBecomeOneLine() {
        var t = Timeline()
        t.add(deed("/bin/ls", [])!); t.add(deed("/bin/cat", [])!); t.add(deed("/bin/ls", ["other"], at: 30)!)
        XCTAssertEqual(t.deeds.map(\.count), [2, 1])
        t.add(deed("/bin/ls", [], at: 200)!)
        XCTAssertEqual(t.deeds.count, 3)
        t.tidy(now: now.addingTimeInterval(8 * 86400)); XCTAssertEqual(t.deeds.count, 0)
    }

    func testWhatMattersStays() {
        var t = Timeline()
        t.add(deed("/bin/cat", ["/Users/x/.ssh/id"])!)
        for i in 0..<(Timeline.most + 50) { t.add(deed("/bin/p\(i)", [], at: Double(i))!) }
        t.tidy(now: now)
        XCTAssertEqual(t.deeds.count, Timeline.most)
        XCTAssertEqual(t.deeds[0].secret, "your SSH keys")
    }
}
