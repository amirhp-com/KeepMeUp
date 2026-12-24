import AppKit
import Darwin

final class AppUsage: ObservableObject {
    static let heavyPercent = 5.0

    @Published private(set) var percent: [String: Double] = [:]

    private var samples: [(time: UInt64, cpu: [pid_t: UInt64])] = []
    private let maxSamples = 10

    func reset() {
        samples = []
        percent = [:]
    }

    func sample() {
        let apps = AppPauser.pausableApps()
        let groups = AppPauser.processesByApp(apps)
        var cpu: [pid_t: UInt64] = [:]
        for pid in groups.values.joined() { cpu[pid] = Self.cpuTime(of: pid) }
        samples.append((mach_absolute_time(), cpu))
        if samples.count > maxSamples { samples.removeFirst() }
        guard let first = samples.first, let last = samples.last, last.time > first.time else { return }

        let elapsed = Double(last.time - first.time)
        var result: [String: Double] = [:]
        for app in apps {
            guard let id = app.bundleIdentifier else { continue }
            var used: UInt64 = 0
            for pid in groups[app.processIdentifier] ?? [] {
                guard let now = last.cpu[pid], let before = samples.lazy.compactMap({ $0.cpu[pid] }).first, now >= before else { continue }
                used += now - before
            }
            result[id, default: 0] += Double(used) / elapsed * 100
        }
        percent = result
    }

    func isHeavy(_ id: String) -> Bool { (percent[id] ?? 0) >= Self.heavyPercent }

    private static func cpuTime(of pid: pid_t) -> UInt64? {
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return status == 0 ? info.ri_user_time + info.ri_system_time : nil
    }
}
