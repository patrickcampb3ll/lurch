import XCTest
@testable import LurchCore

final class CoreTests: XCTestCase {
    let gb = 1_073_741_824.0

    func testSeconds() {
        XCTAssertEqual(PS.seconds("1570:14.85")!, 94214.85, accuracy: 0.001)
        XCTAssertEqual(PS.seconds("1:02:03"), 3723)
        XCTAssertEqual(PS.seconds("2-01:00:00"), 176400)
        XCTAssertNil(PS.seconds("abc"))
    }

    func testParseAndNames() {
        let text = """
          644     1 Wed Dec  2 20:44:46 2026   837:31.08 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
        74947   644 Sun Dec 20 20:21:39 2026   783:41.08 /Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)
          387     1 Wed Dec  2 20:44:43 2026  1569:23.73 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer
        rubbish
        """
        let p = PS.parse(text)
        XCTAssertEqual(p.count, 3)
        XCTAssertEqual(p.map(\.name), ["Google Chrome", "Google Chrome", "WindowServer"])
        XCTAssertEqual(p[1].ppid, 644)
        XCTAssertNotNil(p[0].id.startDate)
        XCTAssertNil(p[2].appPath)
    }

    /// Feeds (time, cpu seconds) for one process; returns (time, event name).
    func run(_ steps: [(Double, Double)], name: String = "/bin/x", excuse: Bool = false,
             ignoreAt: Double? = nil) -> [(Double, String)] {
        let w = CPUWatch()
        var out: [(Double, String)] = []
        let id = ProcID(pid: 1, start: "s")
        for (t, c) in steps {
            let p = Proc(id: id, ppid: 1, cpu: c, path: name)
            for e in w.step(now: t, procs: [p], excuse: { _ in excuse }) {
                switch e {
                case .started: out.append((t, "started"))
                case .reminder: out.append((t, "reminder"))
                case .ended: out.append((t, "ended"))
                }
            }
            if t == ignoreAt { w.ignore(id) }
        }
        return out
    }
    func every30(_ from: Double, _ to: Double, _ f: (Double) -> Double) -> [(Double, Double)] {
        stride(from: from, through: to, by: 30).map { ($0, f($0)) }
    }

    func testBusyOnceWithReminders() {
        let r = run(every30(0, 2100) { $0 * 0.6 })
        XCTAssertEqual(r.map(\.1), ["started", "reminder"])
        XCTAssertEqual(r.map(\.0), [180, 1980])
        XCTAssertEqual(run(every30(0, 4000) { $0 * 0.6 }, ignoreAt: 210).map(\.1), ["started"])
    }

    func testQuietAndExcused() {
        XCTAssertTrue(run(every30(0, 900) { $0 * 0.4 }).isEmpty)
        XCTAssertTrue(run(every30(0, 900) { $0 * 0.8 }, name: "/x/WindowServer").isEmpty)
        XCTAssertTrue(run(every30(0, 900) { $0 * 0.8 }, excuse: true).isEmpty)
    }

    func testCalmsDown() {
        XCTAssertEqual(run(every30(0, 900) { min($0, 300) * 0.9 }).map(\.1), ["started", "ended"])
    }

    func testSleepNeedsAFullNewWindow() {
        let r = run(every30(0, 120) { $0 * 0.6 } + every30(3700, 3940) { $0 * 0.6 })
        XCTAssertEqual(r.first?.0, 3880)
    }

    func testProcessGoneEndsEpisode() {
        let w = CPUWatch()
        let id = ProcID(pid: 1, start: "s")
        for (t, c) in every30(0, 180, { $0 }) {
            _ = w.step(now: t, procs: [Proc(id: id, ppid: 1, cpu: c, path: "/bin/x")])
        }
        XCTAssertEqual(w.episodes.count, 1)
        // The same pid with another start time is another process.
        let other = Proc(id: ProcID(pid: 1, start: "t"), ppid: 1, cpu: 0, path: "/bin/x")
        guard case .ended? = w.step(now: 210, procs: [other]).first else { return XCTFail() }
        XCTAssertTrue(w.episodes.isEmpty)
    }

    func mem(_ w: MemoryWatch, _ t: Double, _ apps: [String: Double], swap: Double = 0) -> [String] {
        w.step(now: t, apps: apps.mapValues { $0 * gb }, swapUsed: swap * gb).map {
            switch $0 {
            case .started(let e): return "started \(e.app)\(e.swapIsFull ? " swap" : "")"
            case .grew(let e): return "grew \(e.app)"
            case .ended(let e): return "ended \(e.app)"
            }
        }
    }

    func testMemory() {
        let w = MemoryWatch(rules: .init(ram: 18 * gb))
        XCTAssertEqual(mem(w, 0, ["Chrome": 12, "Mail": 1]), [])            // a blip is not enough
        XCTAssertEqual(mem(w, 60, ["Chrome": 12, "Mail": 1]), ["started Chrome"])
        XCTAssertEqual(mem(w, 120, ["Chrome": 14, "Mail": 1]), [])          // said once
        XCTAssertEqual(mem(w, 180, ["Chrome": 16, "Mail": 1]), ["grew Chrome"])
        XCTAssertEqual(mem(w, 240, ["Chrome": 8, "Mail": 1]), [])           // near the limit: still open
        XCTAssertEqual(mem(w, 300, ["Chrome": 3, "Mail": 1]), ["ended Chrome"])
    }

    func testFullSwapBlamesTheBiggestApp() {
        let w = MemoryWatch(rules: .init(ram: 18 * gb))
        let apps = ["Chrome": 6.0, "Mail": 4.0]
        XCTAssertEqual(mem(w, 0, apps, swap: 14), [])
        XCTAssertEqual(mem(w, 60, apps, swap: 14), ["started Chrome swap"])
        XCTAssertEqual(mem(w, 120, apps, swap: 1), ["ended Chrome"])
        XCTAssertEqual(mem(w, 180, apps, swap: 1), [])
    }

    func testRestartPolicy() {
        let p = RestartPolicy()
        let ok = RestartPolicy.Facts(openFor: 90000, awayFor: 3600, busy: false, downloading: false, openProfiles: 1)
        XCTAssertNil(p.reasonNot(ok))
        var f = ok; f.openFor = 10; XCTAssertNotNil(p.reasonNot(f))
        f = ok; f.awayFor = 60; XCTAssertNotNil(p.reasonNot(f))
        f = ok; f.busy = true; XCTAssertNotNil(p.reasonNot(f))
        f = ok; f.downloading = true; XCTAssertNotNil(p.reasonNot(f))
        f = ok; f.downloading = nil; XCTAssertNotNil(p.reasonNot(f))   // unknown is not "no"
        f = ok; f.openProfiles = 2; XCTAssertNotNil(p.reasonNot(f))
    }

    func testAlertButtons() {
        func a(_ c: Culprit, _ restart: Bool) -> [Action] {
            Alert.cpu(name: "X", pid: 1, percent: 90, minutes: 3, culprit: c, canRestartChrome: restart).actions
        }
        XCTAssertEqual(a(.chromeTab, true), [.ignore, .restartChrome, .stopTab])
        XCTAssertEqual(a(.chromeTab, false), [.ignore, .stopTab])
        XCTAssertEqual(a(.system, false), [.ignore, .activityMonitor])
        XCTAssertEqual(a(.app, false).last, .quitApp)
    }

    func testHistory() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jsonl")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let h = History(file: file, now: now)
        h.add(.init(date: now.addingTimeInterval(-100 * 86400), kind: "cpu", name: "Old", detail: ""))
        h.add(.init(date: now, kind: "cpu", name: "Chrome", detail: "a"))
        h.add(.init(date: now, kind: "memory", name: "Chrome", detail: "b"))
        h.add(.init(date: now, kind: "restart", name: "Chrome", detail: "c"))
        let again = History(file: file, now: now)
        XCTAssertEqual(again.entries.map(\.name), ["Chrome", "Chrome", "Chrome"])
        XCTAssertEqual(again.worst(now: now).first?.count, 2)
        XCTAssertEqual(History(file: file, now: now).entries, again.entries)
    }
}
