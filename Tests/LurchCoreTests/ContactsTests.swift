import XCTest
@testable import LurchCore

final class ContactsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func testPlaces() {
        XCTAssertEqual(Contacts.place("203.0.113.5:8443"), Contacts.place("203.0.113.9"))
        XCTAssertNotEqual(Contacts.place("203.0.113.5"), Contacts.place("203.0.114.5"))
        XCTAssertEqual(Contacts.place("2001:db8:1::5"), Contacts.place("2001:db8:1:7::9"))
        XCTAssertEqual(Contacts.place("API.example.com"), "api.example.com")
        for s in ["127.0.0.1:80", "::1", "localhost", "[::1]:80"] { XCTAssertTrue(Contacts.isHere(s)) }
    }

    func testTheftNeedsASecretAndANewPlace() {
        var c = Contacts()
        func reach(_ s: String, _ at: Double, session: String = "1", itself: Bool = false) -> String? {
            c.reached(s, agent: "Codex", session: session, byItself: itself, now: t0.addingTimeInterval(at))?.what
        }
        XCTAssertNil(reach("github.com", 0))                // new, but no secret
        c.touched("your SSH keys", session: "1", now: t0.addingTimeInterval(10))
        XCTAssertNil(reach("github.com", 12))               // it goes there anyway
        XCTAssertNil(reach("127.0.0.1", 12))
        XCTAssertNil(reach("198.51.100.1", 12, itself: true))
        XCTAssertNil(reach("a.example", 12, session: "2"))  // another session
        XCTAssertEqual(reach("b.example", 12), "your SSH keys")
        XCTAssertNil(reach("b.example", 13))                // told once
        XCTAssertNil(reach("c.example", 700))               // too long ago
    }

    func testOnlyPlacesAreSaved() throws {
        var c = Contacts()
        c.touched("your SSH keys", session: "1", now: t0)
        _ = c.reached("b.example", agent: "A", session: "1", byItself: false, now: t0)
        let s = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        XCTAssertTrue(s.contains("b.example")); XCTAssertFalse(s.contains("SSH"))
        c.tidy(now: t0.addingTimeInterval(31 * 86400)); XCTAssertEqual(c.known["A"], [:])
    }

    func testTimelineKeepsWhereItWent() {
        var t = Timeline()
        let p = Program(id: ProcID(pid: 9, start: "s"), ppid: 1, group: 9, path: "/usr/bin/python3", arguments: ["python3", "a.py"], maker: .apple)
        let d = Deed(p, agent: "A", folder: "f", home: "/Users/x", now: t0)!
        t.add(d)
        t.reach("203.0.113.5", by: d); t.reach("203.0.113.5", by: d); t.reach("203.0.113.6", by: d)
        XCTAssertEqual(t.deeds.count, 1); XCTAssertEqual(t.deeds[0].reached, ["203.0.113.5", "203.0.113.6"])
        t.add(d); XCTAssertEqual(t.deeds.map(\.count), [2])
        t.reach("203.0.113.7", by: Deed(itself: "A", folder: "f", now: t0))
        XCTAssertEqual(t.deeds.count, 2); XCTAssertTrue(t.deeds[0].matters); XCTAssertFalse(t.deeds[1].matters)
    }
}
