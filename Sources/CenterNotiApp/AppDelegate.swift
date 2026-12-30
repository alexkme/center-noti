import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var viewModel: AppViewModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let vm = AppViewModel()
        self.viewModel = vm

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "bell.badge", accessibilityDescription: "CenterNoti")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        self.statusItem = item

        vm.onUnreadCountChanged = { [weak self] count in
            self?.updateStatusBadge(unreadCount: count)
        }
        updateStatusBadge(unreadCount: vm.unreadCount)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 420, height: 540)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                viewModel: vm,
                onQuit: { NSApp.terminate(nil) }
            )
        )
        self.popover = popover

        // Show popover briefly on launch if Full Disk Access is not yet granted so the user sees setup right away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, let vm = self.viewModel else { return }
            if !vm.watcherStatus.isReady {
                self.showPopover()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        viewModel?.stopWatcher()
    }

    private func updateStatusBadge(unreadCount: Int) {
        guard let button = statusItem?.button else { return }
        if unreadCount > 0 {
            button.title = " \(min(unreadCount, 99))"
        } else {
            button.title = ""
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let popover, let button = statusItem?.button else { return }
        viewModel?.recheckPermissions()
        viewModel?.reloadArchive()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
