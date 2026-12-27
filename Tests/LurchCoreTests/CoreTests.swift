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
            case .known(let e): return "known \(e.app)"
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

    func testMemoryIsNotRepeatedAfterReopening() {
        let first = MemoryWatch(rules: .init(ram: 18 * gb))
        _ = mem(first, 0, ["Chrome": 10])
        XCTAssertEqual(mem(first, 60, ["Chrome": 10]), ["started Chrome"])
        func again(_ size: Double, at t: Double) -> [String] {
            let w = MemoryWatch(rules: .init(ram: 18 * gb), told: first.told)
            _ = mem(w, t, ["Chrome": size])
            return mem(w, t + 60, ["Chrome": size])
        }
        XCTAssertEqual(again(10.4, at: 600), ["known Chrome"])
        XCTAssertEqual(again(14, at: 600), ["started Chrome"])      // much bigger is news
        XCTAssertEqual(again(10.4, at: 90000), ["started Chrome"])  // and so is another day
    }

    func testRestartPolicy() {
        let p = RestartPolicy()
        let ok = RestartPolicy.Facts(openFor: 90000, awayFor: 3600, busy: false, downloading: false, openProfiles: 1)
        XCTAssertTrue(p.mayRestart(ok))
        XCTAssertNil(p.obstacle(ok))
        var f = ok; f.openFor = 10; XCTAssertFalse(p.mayRestart(f))
        f = ok; f.awayFor = 60; XCTAssertFalse(p.mayRestart(f))
        f = ok; f.busy = true; XCTAssertFalse(p.mayRestart(f))
        f = ok; f.downloading = true; XCTAssertFalse(p.mayRestart(f)); XCTAssertNil(p.obstacle(f))
        f = ok; f.downloading = nil; XCTAssertFalse(p.mayRestart(f)); XCTAssertNotNil(p.obstacle(f))   // unknown is not "no"
        XCTAssertTrue(RestartPolicy.isDownloading(openFiles: ["/x/History", "/Volumes/Big/Unconfirmed 404714.crdownload"]))
        XCTAssertFalse(RestartPolicy.isDownloading(openFiles: ["/x/History", "/x/crdownload/a.zip"]))
        f = ok; f.openProfiles = 2; XCTAssertFalse(p.mayRestart(f)); XCTAssertNotNil(p.obstacle(f))
    }

    func testOnlyACallInThatChromeCounts() {
        let list = "   pid 23394(Claude): [0x1] 68:32:30 NoIdleSleepAssertion named: \"Electron\"\n"
            + "   pid 57920(Google Chrome): [0x2] 00:26:53 NoIdleSleepAssertion named: \"WebRTC has active PeerConnections\"  "
        let helper = list.replacingOccurrences(of: "(Google Chrome)", with: "(Google Chrome Helper (Renderer))")
        XCTAssertTrue(RestartPolicy.isBusy(57920, assertions: list) { _ in 1 })
        XCTAssertFalse(RestartPolicy.isBusy(100, assertions: list) { _ in 77 }, "another Chrome, whoever started it")
        XCTAssertTrue(RestartPolicy.isBusy(100, assertions: helper) { [57920: 100][$0] }, "its own helper")
        XCTAssertFalse(RestartPolicy.isBusy(100, assertions: helper) { [57920: 200][$0] }, "another's helper")
        XCTAssertTrue(RestartPolicy.isBusy(100, assertions: helper) { _ in nil }, "can't be placed")
        XCTAssertFalse(RestartPolicy.isBusy(100, assertions: "   pid 1(Claude): x") { _ in 1 })
    }

    func testRestartsForSizeDoNotGoRoundInCircles() {
        let p = RestartPolicy()
        var f = RestartPolicy.Facts(openFor: 7200, awayFor: 3600, busy: false, downloading: false, openProfiles: 1)
        f.tooBig = true; f.bytes = 10 * gb
        XCTAssertFalse(p.mayRestart(f))                                     // settled size unknown
        f.settledBytes = 10 * gb; XCTAssertFalse(p.mayRestart(f))           // simply many tabs
        f.settledBytes = 5 * gb; XCTAssertTrue(p.mayRestart(f))             // really swollen
        f.openFor = 600; XCTAssertFalse(p.mayRestart(f))
        f.openFor = 7200; f.tooBig = false; XCTAssertFalse(p.mayRestart(f))
    }

    func testTabPolicy() {
        func may(busy: Double = 700, away: Double = 700, playing: Bool = false, spared: Bool = false, stops: Int = 0) -> Bool {
            TabPolicy().mayStop(busyFor: busy, awayFor: away, chromeBusy: playing, spared: spared, stopsToday: stops)
        }
        XCTAssertTrue(may())
        XCTAssertFalse(may(busy: 99999, away: 0))       // never while someone is here
        XCTAssertFalse(may(busy: 300))
        XCTAssertFalse(may(playing: true))
        XCTAssertFalse(may(spared: true))
        XCTAssertFalse(may(stops: 3))
    }

    func testUptime() {
        var m = Memo(); let day = 86400.0, t = 1_800_000_000.0
        func step(_ up: Double, _ shown: Bool = false) -> Uptime.Step { Uptime.step(up * day, now: t + up * day, isShown: shown, &m) }
        XCTAssertEqual(step(6.9), .nothing); XCTAssertEqual(step(7), .nothing); XCTAssertEqual(step(7.1), .tell(news: true))
        XCTAssertEqual(step(7.2, true), .nothing)
        XCTAssertEqual(step(7.3), .tell(news: false))       // Lurch was closed and opened: shown, not announced again
        m.restartQuietUntil = t + 8 * day + Uptime.pause    // Ignore
        XCTAssertEqual(step(10), .nothing); XCTAssertEqual(step(11.1), .tell(news: true)); XCTAssertEqual(step(11.2), .tell(news: false))
        XCTAssertEqual(step(0.1, true), .over); XCTAssertEqual(m, Memo()); XCTAssertEqual(step(7.1), .tell(news: true))
        XCTAssertEqual([3600, 7200, day, 20.7 * day].map(Uptime.text), ["1 hour", "2 hours", "1 day", "20 days"])
        XCTAssertNotNil(try? JSONDecoder().decode(Memo.self, from: Data(#"{"told":{},"ignoredApps":["a"],"toldProcs":[],"sparedProcs":[],"stops":[]}"#.utf8)), "what 0.16 remembered must still be read")
    }

    func testMemo() {
        var m = Memo()
        m.settle(chrome: "a", openFor: 60, bytes: 1, settle: 600); XCTAssertNil(m.settledBytes)
        m.settle(chrome: "a", openFor: 700, bytes: 5, settle: 600); XCTAssertEqual(m.settledBytes, 5)
        m.settle(chrome: "a", openFor: 900, bytes: 9, settle: 600); XCTAssertEqual(m.settledBytes, 5)
        m.settle(chrome: "b", openFor: 90000, bytes: 9, settle: 600); XCTAssertNil(m.settledBytes)  // too late to know
        m.toldProcs = ["1|x", "2|y"]; m.stops = [0, 99_000]
        m.tidy(alive: ["2|y"], now: 100_000)
        XCTAssertEqual(m.toldProcs, ["2|y"]); XCTAssertEqual(m.stops, [99_000])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        m.save(file)
        XCTAssertEqual(Memo.load(file), m)
        let id = ProcID(pid: 7, start: "Tue Dec 22 10:00:00 2026")
        XCTAssertEqual(ProcID(key: id.key), id)
    }

    func testBattery() {
        func run(_ watts: Double, _ apps: [String: Double], to end: Double = 1500, plugAt: Double = -1) -> [BatteryWatch.Finding] {
            let w = BatteryWatch()
            return stride(from: 0, through: end, by: 30).compactMap {
                w.step(now: $0, reading: $0 == plugAt ? nil : .init(watts: watts, fullWattHours: 62, leftWattHours: 31), apps: apps)
            }
        }
        let r = run(22, ["Chrome": 220, "Mail": 5, "WindowServer": 300])
        XCTAssertEqual(r.count, 1)                                          // told once per discharge
        XCTAssertEqual(r.first?.app, "Chrome")
        XCTAssertEqual(r.first!.hoursLeft, 31.0 / 22, accuracy: 0.01)
        XCTAssertTrue(run(15, ["Chrome": 220]).isEmpty)                     // ordinary use
        XCTAssertTrue(run(22, ["Chrome": 60, "Mail": 55]).isEmpty)          // nobody stands out
        XCTAssertTrue(run(22, ["Chrome": 220], to: 500).isEmpty)
        XCTAssertEqual(run(22, ["Chrome": 220], plugAt: 720).count, 2)      // plugged in: start over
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
        again.add(.init(date: now.addingTimeInterval(60), kind: "cpu", name: "Chrome", detail: "same again"))
        XCTAssertEqual(again.worst(now: now).first?.count, 2)
        XCTAssertEqual(History(file: file, now: now).entries, again.entries)
    }
}
