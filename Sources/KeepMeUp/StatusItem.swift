import AppKit
import Combine
import SwiftUI

final class StatusItem: NSObject, NSPopoverDelegate {
    static let shared = StatusItem()

    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var monitor: Any?
    private var closedAt = Date.distantPast
    private var cancellable: AnyCancellable?

    var button: NSStatusBarButton? { item?.button }
    var isShown: Bool { popover.isShown }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        self.item = item

        let hosting = NSHostingController(rootView: MenuView())
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        cancellable = AwakeManager.shared.$isActive
            .receive(on: RunLoop.main)
            .sink { [weak self] active in self?.updateIcon(active) }
    }

    private func updateIcon(_ active: Bool) {
        let image = NSImage(systemSymbolName: active ? "cup.and.saucer.fill" : "cup.and.saucer", accessibilityDescription: "KeepMeUp")
        image?.isTemplate = true
        item?.button?.image = image
    }

    @objc private func toggle() {
        if isShown {
            close()
        } else if Date().timeIntervalSince(closedAt) > 0.3 {
            show()
        }
    }

    func show() {
        guard !isShown, let button = item?.button else { return }
        LaunchTip.close()
        AppUsage.shared.start()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
    }

    func close() {
        guard isShown else { return }
        popover.performClose(nil)
    }

    func popoverWillClose(_ notification: Notification) {
        closedAt = Date()
    }

    func popoverDidClose(_ notification: Notification) {
        AppUsage.shared.stop()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
