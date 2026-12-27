import LurchCore
import CoreGraphics
import Darwin
import Foundation
import IOKit

enum System {
    static let ram = Double(ProcessInfo.processInfo.physicalMemory)

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()   // before waiting, or it can hang
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    static func processes() -> [Proc] { PS.parse(run("/bin/ps", ["-Axo", PS.columns])) }

    static func process(_ pid: Int32) -> Proc? {
        PS.parse(run("/bin/ps", ["-o", PS.columns, "-p", "\(pid)"])).first
    }

    static func arguments(_ pid: Int32) -> String { run("/bin/ps", ["-ww", "-o", "args=", "-p", "\(pid)"]) }

    private static let csops = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "csops")
        .map { unsafeBitCast($0, to: (@convention(c) (Int32, UInt32, UnsafeMutableRawPointer?, Int) -> Int32).self) }

    /// Who signed a running program, as the kernel knows it. Its file isn't touched. nil when it has ended.
    static func signature(_ pid: Int32) -> (Maker, String?)? {
        var flags: UInt32 = 0, category: UInt32 = 0, team = [UInt8](repeating: 0, count: 128)
        guard let csops, csops(pid, 0, &flags, 4) == 0, csops(pid, 17, &category, 4) == 0 else { return nil }
        let hasTeam = csops(pid, 14, &team, team.count) == 0        // eight bytes come before the name
        return (Maker(flags: flags, category: category), hasTeam ? String(decoding: team.dropFirst(8).prefix { $0 != 0 }, as: UTF8.self) : nil)
    }

    /// The paths of the files a program has open. The files themselves aren't touched. nil when macOS doesn't say.
    static func openFiles(_ pid: Int32) -> [String]? {
        let one = MemoryLayout<proc_fdinfo>.stride, size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return nil }
        var all = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / one + 64)       // it may open more meanwhile
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &all, Int32(all.count * one))
        guard got > 0 else { return nil }
        let paths: [String] = all.prefix(Int(got) / one).filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) }.compactMap { f in
            var i = vnode_fdinfowithpath()
            guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDVNODEPATHINFO, &i, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 else { return nil }
            return withUnsafeBytes(of: &i.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }.filter { !$0.isEmpty }
        return paths.isEmpty ? nil : paths      // a running app always has some
    }

    /// Memory as Activity Monitor counts it, compressed and swapped parts included.
    static func footprint(_ pid: Int32) -> Double {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return ok == 0 ? Double(info.ri_phys_footprint) : 0
    }

    /// Since the Mac was started, sleep included. A test on a Mac that needs a restart says so itself.
    static var uptime: TimeInterval {
        if Switch.text("supportDir") != nil { return (Switch.text("uptimeDays").flatMap(Double.init) ?? 0) * 86400 }
        var t = timeval(), size = MemoryLayout<timeval>.size
        return sysctlbyname("kern.boottime", &t, &size, nil, 0) == 0 && t.tv_sec > 0 ? Date().timeIntervalSince1970 - Double(t.tv_sec) : 0
    }

    static var swapUsed: Double {
        var s = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &s, &size, nil, 0) == 0 ? Double(s.xsu_used) : 0
    }

    /// nil on power, or on a Mac without a battery.
    static var battery: BatteryWatch.Reading? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var raw: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &raw, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = raw?.takeRetainedValue() as? [String: Any], d["ExternalConnected"] as? Bool == false else { return nil }
        func n(_ key: String) -> Double? { (d[key] as? NSNumber).map { Double($0.int64Value) } }   // the current is negative
        guard let amps = n("Amperage"), let volts = n("Voltage"), let full = n("AppleRawMaxCapacity"),
              let left = n("AppleRawCurrentCapacity") else { return nil }
        return .init(watts: -amps * volts / 1e6, fullWattHours: full * volts / 1e6, leftWattHours: left * volts / 1e6)
    }

    static var secondsAway: TimeInterval {
        // Tests may pretend, but only with a throwaway Chrome.
        if Chrome.testFolder != nil, let t = Switch.text("pretendAway") { return Double(t) ?? 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Since the last key or click. Moving the mouse doesn't count.
    static var secondsSinceTouch: TimeInterval {
        if Chrome.testFolder != nil, let t = Switch.text("pretendAway") { return Double(t) ?? 0 }
        return [CGEventType.keyDown, .leftMouseDown, .rightMouseDown]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
}
