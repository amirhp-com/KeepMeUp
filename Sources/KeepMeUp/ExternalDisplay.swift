import CoreGraphics
import Foundation
import IOKit.pwr_mgt

enum ExternalDisplay {
    static let idleLimit: TimeInterval = 300

    static func isInUse() -> Bool {
        isInUse(awakeDisplays: awakeCount(), idle: idleTime(), playing: isKeptOnByAnotherApp())
    }

    static func isInUse(awakeDisplays: Int, idle: TimeInterval, playing: @autoclosure () -> Bool) -> Bool {
        guard awakeDisplays > 0 else { return false }
        return idle < idleLimit || playing()
    }

    static func awakeCount() -> Int {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return 1 }
        return displays.prefix(Int(count)).filter { CGDisplayIsBuiltin($0) == 0 && CGDisplayIsAsleep($0) == 0 }.count
    }

    static func idleTime() -> TimeInterval {
        let types: [CGEventType] = [.keyDown, .flagsChanged, .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .scrollWheel]
        return types.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 0
    }

    static func isKeptOnByAnotherApp() -> Bool {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let processes = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let types = [kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep]
        return processes.contains { pid, assertions in
            pid.int32Value != getpid() && assertions.contains { assertion in
                let name = assertion["Process Name"] as? String
                let type = assertion[kIOPMAssertionTypeKey] as? String ?? ""
                let level = (assertion[kIOPMAssertionLevelKey] as? NSNumber)?.intValue ?? 0
                return name != "caffeinate" && types.contains(type) && level != 0
            }
        }
    }
}
