import AppKit
import IOKit
import IOKit.ps

final class LidManager: ObservableObject {
    static let shared = LidManager()

    @Published private(set) var helperInstalled = false
    @Published private(set) var sleepDisabled = false
    @Published private(set) var plugged = true
    @Published private(set) var batteryLow = false
    @Published private(set) var lastError: String?

    static let batteryFloor = 20

    private let sudoersPath = "/etc/sudoers.d/keepmeup"
    private let pmset = "/usr/bin/pmset"
    private var runLoopSource: CFRunLoopSource?
    private var notifyPort: IONotificationPortRef?
    private var lidNotifier: io_object_t = 0
    private var screenObserver: NSObjectProtocol?
    private var pauseWork: DispatchWorkItem?
    private var lidTimer: Timer?

    private init() {
        helperInstalled = FileManager.default.fileExists(atPath: sudoersPath)
    }

    func start() {
        AppPauser.shared.recover()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<LidManager>.fromOpaque(context).takeUnretainedValue().apply()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
        observeLid()
        apply()
    }

    private func observeLid() {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        if rootDomain != 0, let port = IONotificationPortCreate(kIOMainPortDefault) {
            notifyPort = port
            IONotificationPortSetDispatchQueue(port, .main)
            IOServiceAddInterestNotification(port, rootDomain, kIOGeneralInterest, { context, _, _, _ in
                guard let context else { return }
                Unmanaged<LidManager>.fromOpaque(context).takeUnretainedValue().updatePausing()
            }, Unmanaged.passUnretained(self).toOpaque(), &lidNotifier)
            IOObjectRelease(rootDomain)
        }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updatePausing()
        }
    }

    private static func lidClosed() -> Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != 0 else { return false }
        defer { IOObjectRelease(rootDomain) }
        return IORegistryEntryCreateCFProperty(rootDomain, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
    }

    private static func hasExternalDisplay() -> Bool {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return true }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    private var isClosedAndUnattended: Bool { Self.lidClosed() && !Self.hasExternalDisplay() }

    private func shouldPause() -> Bool {
        let prefs = Preferences.shared
        return sleepDisabled && !plugged && prefs.lidOnBattery && prefs.lidPauseApps && isClosedAndUnattended
    }

    func updatePausing() {
        guard shouldPause() else {
            pauseWork?.cancel()
            pauseWork = nil
            lidTimer?.invalidate()
            lidTimer = nil
            AppPauser.shared.resume()
            return
        }
        guard pauseWork == nil, !AppPauser.shared.isPausing else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pauseWork = nil
            guard self.shouldPause() else { return }
            AppPauser.shared.pause(keeping: Set(Preferences.shared.lidKeepApps))
            self.lidTimer?.invalidate()
            self.lidTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.updatePausing() }
        }
        pauseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    func setOnBattery(_ enabled: Bool) {
        Preferences.shared.lidOnBattery = enabled
        apply()
    }

    func setEnabled(_ enabled: Bool) {
        if enabled && !helperInstalled {
            installHelper { [weak self] ok in
                guard let self else { return }
                Preferences.shared.lidAwakeOnPower = ok
                self.apply()
            }
            return
        }
        Preferences.shared.lidAwakeOnPower = enabled
        apply()
    }

    func apply() {
        let snapshot = SystemInfo.batterySnapshot()
        let prefs = Preferences.shared
        plugged = snapshot.plugged ?? false
        batteryLow = !plugged && (snapshot.percent ?? 0) <= Self.batteryFloor
        let wasHolding = sleepDisabled
        setSleepDisabled(prefs.lidAwakeOnPower && (plugged || (prefs.lidOnBattery && !batteryLow)))
        updatePausing()
        if wasHolding && !sleepDisabled && !plugged && isClosedAndUnattended {
            _ = PowerActions.run(pmset, ["sleepnow"])
        }
    }

    func restoreOnQuit() {
        AppPauser.shared.resume()
        if sleepDisabled { setSleepDisabled(false) }
    }

    private func setSleepDisabled(_ value: Bool) {
        let current = Self.readSleepDisabled()
        guard current != value else {
            sleepDisabled = current
            return
        }
        guard helperInstalled else {
            sleepDisabled = current
            return
        }
        let status = PowerActions.run("/usr/bin/sudo", ["-n", pmset, "-a", "disablesleep", value ? "1" : "0"])
        sleepDisabled = Self.readSleepDisabled()
        lastError = status == 0 ? nil : "Couldn't change the sleep setting. Turn the option off and on to set it up again."
        if status != 0 {
            helperInstalled = FileManager.default.fileExists(atPath: sudoersPath)
        }
    }

    private func installHelper(completion: @escaping (Bool) -> Void) {
        let user = NSUserName()
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else {
            lastError = "Your user name can't be used for this setup."
            completion(false)
            return
        }
        let rule = "\(user) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 0, \(pmset) -a disablesleep 1"
        let temp = "/tmp/keepmeup-sudoers-\(UUID().uuidString)"
        let script = "/bin/echo '\(rule)' > \(temp) && /usr/sbin/visudo -cf \(temp) && /usr/sbin/chown root:wheel \(temp) && /bin/chmod 0440 \(temp) && /bin/mv \(temp) \(sudoersPath)"
        let source = "do shell script \"\(script)\" with prompt \"KeepMeUp needs your password once to let your Mac stay awake with the lid closed.\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            let ok = error == nil && FileManager.default.fileExists(atPath: self.sudoersPath)
            DispatchQueue.main.async {
                self.helperInstalled = ok
                if !ok {
                    let cancelled = (error?[NSAppleScript.errorNumber] as? Int) == -128
                    self.lastError = cancelled ? nil : "Setup failed. Try again."
                }
                completion(ok)
            }
        }
    }

    func removeHelper() {
        Preferences.shared.lidAwakeOnPower = false
        apply()
        let source = "do shell script \"/bin/rm -f \(sudoersPath)\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            DispatchQueue.main.async {
                self.helperInstalled = FileManager.default.fileExists(atPath: self.sudoersPath)
            }
        }
    }

    private static func readSleepDisabled() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
            for line in text.split(separator: "\n") {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.first == "SleepDisabled" { return parts.last == "1" }
            }
        } catch {}
        return false
    }
}
