import XCTest
@testable import LurchCore

final class AuditTests: XCTestCase {
    func testVersions() {
        XCTAssertTrue(Version("15.6.1")! < Version("15.8")!)
        XCTAssertTrue(Version("158.0.8127.107")! < Version("159.0.1.2")!)
        XCTAssertTrue(Version("9.0")! < Version("10")!)
        XCTAssertEqual(Version("15.0"), Version("15"))
        XCTAssertNil(Version("15.x")); XCTAssertNil(Version(""))
    }

    func testNetwork() {
        var normal = NetworkFacts()
        normal.manualDNS = ["1.1.1.1"]
        let router = NetworkFacts.Router(address: "10.0.0.1", hardware: "aa", own: "10.0.0.5")
        var n = normal
        n.router = router
        func kinds(_ last: NetworkFacts.Router? = router) -> [Finding.Kind] { Audit.network(n, normal: normal, last: last).map(\.kind) }
        XCTAssertEqual(kinds(), [])
        n.router?.hardware = "bb"
        XCTAssertEqual(kinds(), [.router])
        XCTAssertEqual(kinds(nil), [])                      // just joined: nothing to compare with
        n.router?.own = "10.0.0.9"; XCTAssertEqual(kinds(), [])     // another network with the same numbers
        n.router = router
        n.manualDNS = ["6.6.6.6"]; XCTAssertEqual(kinds(), [.dns])
        n.manualDNS = []; XCTAssertEqual(kinds(), [])
        n.hosts = ["6.6.6.6 bank.example"]; XCTAssertEqual(kinds(), [.hosts])
        n.hosts = []; n.proxies = ["web: 127.0.0.1:8080"]; n.certificates = ["Evil Root"]
        XCTAssertEqual(kinds(), [.certificate, .proxy])     // told even if they were there before
    }

    func testExtensions() {
        let ads = ExtensionFacts(id: "a", name: "Ads", fromStore: true, readsEverything: true, powers: ["cookies"])
        let note = ExtensionFacts(id: "n", name: "Note", fromStore: true, readsEverything: false, powers: [])
        let side = ExtensionFacts(id: "s", name: "Side", fromStore: false, readsEverything: false, powers: [])
        func titles(_ now: [ExtensionFacts], _ known: [ExtensionFacts]?) -> [String] {
            Audit.extensions(now, known: known.map { Dictionary(uniqueKeysWithValues: $0.map { ($0.id, $0) }) }).map(\.title)
        }
        XCTAssertEqual(titles([ads, note], nil), [])
        XCTAssertEqual(titles([ads, note], [ads, note]), [])
        XCTAssertEqual(titles([ads, note], []), ["New extension: Ads"])
        XCTAssertEqual(titles([side], nil), ["A Chrome extension skipped the store"])
        XCTAssertEqual(titles([side], [side]), [])
        var more = ads; more.powers = ["cookies", "debugger"]
        XCTAssertEqual(titles([more], [ads]), ["Ads wants more"])
        XCTAssertEqual(titles([ads], [more]), [])           // fewer powers is fine
    }

    func testBulletin() {
        let chrome = #"{"releases":[{"version":"160.0.1.1","fraction":0.05},{"version":"159.0.9.1","fraction":1},{"version":"159.0.10.1","fraction":1}]}"#
        XCTAssertEqual(Bulletin.chromeVersion(Data(chrome.utf8)), "159.0.10.1")
        XCTAssertNil(Bulletin.chromeVersion(Data("<html>".utf8)))
        XCTAssertEqual(Bulletin.lurchVersion(Data(#"{"tag_name":"v0.7"}"#.utf8)), "0.7")
        XCTAssertNil(Bulletin.lurchVersion(Data(#"{"tag_name":"v0.7; rm"}"#.utf8)))
        // One that doesn't come is asked for again after an hour, while the others wait a day.
        var kept = Bulletin(); let start = 1_800_000_000.0
        XCTAssertEqual(kept.due(now: start, asked: [:]).count, 4)
        for l in [Bulletin.List.chrome, .macOS, .attacks] { kept.came(l, now: start) }
        XCTAssertFalse(kept.read(.lurch, Data("busy".utf8), now: Date(timeIntervalSince1970: start)))
        let asked = Dictionary(uniqueKeysWithValues: Bulletin.List.allCases.map { ($0, start) })
        XCTAssertEqual(kept.due(now: start + 1800, asked: asked), []); XCTAssertEqual(kept.due(now: start + 3700, asked: asked), [.lurch])
        XCTAssertTrue(kept.read(.lurch, Data(#"{"tag_name":"v0.7"}"#.utf8), now: Date(timeIntervalSince1970: start + 3700)))
        XCTAssertEqual(kept.due(now: start + 80000, asked: [:]), []); XCTAssertEqual(kept.due(now: start + 87000, asked: [:]), [.chrome, .macOS, .attacks])
        let apple = #"{"PublicAssetSets":{"iOS":[],"macOS":[{"ProductVersion":"15.8.5"},{"ProductVersion":"15.7"},{"ProductVersion":"27.3.1"}]}}"#
        XCTAssertEqual(Bulletin.macOSVersions(Data(apple.utf8)), ["15": "15.8.5", "27": "27.3.1"])
        let kev = #"{"vulnerabilities":[{"cveID":"CVE-2024-1","vendorProject":"Google","product":"Chromium","dateAdded":"2026-12-16"},{"cveID":"CVE-2026-2","vendorProject":"Apple","product":"Multiple Products","dateAdded":"2026-12-16"}]}"#
        let now = ISO8601DateFormatter().date(from: "2026-12-22T00:00:00Z")!
        let a = Bulletin.attacked(Data(kev.utf8), now: now)!
        XCTAssertFalse(a.chrome)        // an old flaw, only added lately
        XCTAssertTrue(a.apple)
        XCTAssertFalse(Bulletin.attacked(Data(kev.utf8), now: now.addingTimeInterval(60 * 86400))!.apple)
        XCTAssertNil(Bulletin.attacked(Data("{}".utf8), now: now))
    }

    func testSystem() {
        var b = Bulletin(); b.chrome = "159.0.2"; b.macOS = ["15": "15.8.5", "27": "27.3.1"]
        var s = SystemFacts(); s.macOS = "15.8.5"; s.chromeRunning = "159.0.2"; s.chromeInstalled = "159.0.2"
        func titles() -> [String] { Audit.system(s, b).map(\.title) }
        XCTAssertEqual(titles(), [])
        b.lurch = "0.8"; s.lurch = "0.8"; XCTAssertEqual(titles(), [])
        s.lurch = "0.7"; XCTAssertEqual(titles(), ["There is a newer Lurch"]); s.lurch = nil
        s.macOS = "15.6.1"; XCTAssertEqual(titles(), ["macOS needs a security update"])
        s.macOS = "11.0"; XCTAssertEqual(titles(), ["This macOS gets no more fixes"])
        s.macOS = "15.9"; XCTAssertEqual(titles(), [])      // newer than the list
        s.chromeRunning = "158.0"; XCTAssertEqual(titles(), ["Chrome is waiting to update"])
        s.chromeInstalled = "158.0"; XCTAssertEqual(titles(), ["Chrome is out of date"])
        s.chromeRunning = nil; s.gatekeeper = false; s.systemIntegrity = false; s.autoSecurityUpdates = false
        XCTAssertEqual(titles().count, 3)
        s.macOS = "11.0"; XCTAssertEqual(Audit.system(s, Bulletin()).count, 3)      // offline: say nothing about versions
    }
}
