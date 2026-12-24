import AppKit
import Darwin

final class AppPauser {
    static let shared = AppPauser()

    static let defaultKeepApps = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "com.github.wez.wezterm", "org.alacritty"
    ]

    private static let neverPause: Set<String> = ["com.apple.finder", "com.apple.systempreferences"]
    private let defaultsKey = "pausedProcesses"
    private var paused: [pid_t] = []
    private var watchdog: Process?

    private(set) var pausedAppCount = 0
    var isPausing: Bool { !paused.isEmpty }

    private init() {}

    static func pausableApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
                && $0 != .current
                && !$0.isTerminated
                && $0.bundleIdentifier.map { !neverPause.contains($0) } == true
        }
    }

    func recover() {
        let left = (UserDefaults.standard.array(forKey: defaultsKey) as? [NSNumber])?.map(\.int32Value) ?? []
        left.forEach { _ = kill($0, SIGCONT) }
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    func pause(keeping keep: Set<String>) {
        guard !isPausing else { return }
        pause(Self.pausableApps().filter { !keep.contains($0.bundleIdentifier ?? "") })
    }

    func pause(_ apps: [NSRunningApplication]) {
        guard !isPausing, !apps.isEmpty else { return }
        let targets = Self.processes(of: apps)
        guard !targets.isEmpty else { return }
        UserDefaults.standard.set(targets.map { NSNumber(value: $0) }, forKey: defaultsKey)
        guard startWatchdog(targets) else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            return
        }
        paused = targets
        pausedAppCount = apps.count
        targets.forEach { _ = kill($0, SIGSTOP) }
    }

    func resume() {
        guard isPausing else { return }
        paused.reversed().forEach { _ = kill($0, SIGCONT) }
        paused = []
        pausedAppCount = 0
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        watchdog?.terminate()
        watchdog = nil
    }

    private func startWatchdog(_ pids: [pid_t]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        let script = "parent=$1; shift; while kill -0 \"$parent\" 2>/dev/null; do sleep 3; done; for pid in \"$@\"; do kill -CONT \"$pid\" 2>/dev/null; done"
        process.arguments = ["-c", script, "keepmeup-watchdog", String(getpid())] + pids.map { String($0) }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        watchdog = process
        return true
    }

    private static func processes(of apps: [NSRunningApplication]) -> [pid_t] {
        let groups = processesByApp(apps)
        return groups.keys.filter { groups[$0]?.contains($0) == true }.sorted()
            + groups.flatMap { root, pids in pids.filter { $0 != root } }.sorted()
    }

    static func processesByApp(_ apps: [NSRunningApplication]) -> [pid_t: [pid_t]] {
        let table = processTable()
        let roots = Set(apps.map(\.processIdentifier))
        let bundles = apps.compactMap { $0.bundleURL?.path }.map { $0 + "/" }
        var separate: Set<pid_t> = [getpid()]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            let path = app.bundleURL?.path ?? ""
            if !roots.contains(app.processIdentifier) && !bundles.contains(where: path.hasPrefix) {
                separate.insert(app.processIdentifier)
            }
        }

        func owner(of pid: pid_t) -> pid_t? {
            var current = pid
            for _ in 0..<64 {
                if roots.contains(current) || separate.contains(current) { return current }
                guard let parent = table[current]?.parent, parent > 1 else { return nil }
                current = parent
            }
            return nil
        }

        var result: [pid_t: [pid_t]] = [:]
        for (pid, info) in table where !info.stopped {
            let found = owner(of: pid) ?? responsible(for: pid).flatMap { owner(of: $0) }
            if let found, roots.contains(found) { result[found, default: []].append(pid) }
        }
        return result
    }

    private static func processTable() -> [pid_t: (parent: pid_t, stopped: Bool)] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [:] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = list.count * stride
        guard sysctl(&mib, 4, &list, &size, nil, 0) == 0 else { return [:] }
        var table: [pid_t: (parent: pid_t, stopped: Bool)] = [:]
        for entry in list.prefix(size / stride) where entry.kp_proc.p_pid > 1 {
            table[entry.kp_proc.p_pid] = (entry.kp_eproc.e_ppid, Int32(entry.kp_proc.p_stat) == SSTOP)
        }
        return table
    }

    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t
    private static let responsibleFunction: ResponsibleFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    private static func responsible(for pid: pid_t) -> pid_t? {
        guard let value = responsibleFunction?(pid), value > 1, value != pid else { return nil }
        return value
    }
}
