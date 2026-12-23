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

    /// Chrome puts hidden tabs at this priority by itself; there is nothing left to slow down then.
    static func isSlow(_ pid: Int32) -> Bool {
        (Int(run("/bin/ps", ["-o", "pri=", "-p", "\(pid)"]).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) <= 4
    }

    /// Background priority: the process keeps working, on the efficient cores and behind everything else.
    static func setSlow(_ pid: Int32, _ slow: Bool) -> Bool {
        setpriority(PRIO_DARWIN_PROCESS, id_t(pid), slow ? PRIO_DARWIN_BG : 0) == 0
    }

    static var secondsAway: TimeInterval {
        // Tests may pretend, but only with a throwaway Chrome.
        if Chrome.testFolder != nil, let t = UserDefaults.standard.string(forKey: "pretendAway") { return Double(t) ?? 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}
