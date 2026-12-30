import AppKit
import CoreGraphics
import QuartzCore
import CenterNotiCore

@MainActor
enum WindowUnderCursorFinder {
    /// Finds the frontmost normal application window under `cursorCocoaPoint` and returns its frame in Cocoa coordinates.
    static func windowFrame(at cursorCocoaPoint: CGPoint, excludingPID: pid_t = ProcessInfo.processInfo.processIdentifier) -> CGRect? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        // Convert Cocoa bottom-left point to CG top-left point.
        let cgPoint = CGPoint(x: cursorCocoaPoint.x, y: primaryHeight - cursorCocoaPoint.y)

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            if let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == excludingPID {
                continue
            }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            guard cgRect.width >= 240, cgRect.height >= 160 else { continue }

            if cgRect.contains(cgPoint) {
                // Convert CG rect back to Cocoa bottom-left coordinates.
                let cocoaY = primaryHeight - cgRect.origin.y - cgRect.height
                return CGRect(x: cgRect.origin.x, y: cocoaY, width: cgRect.width, height: cgRect.height)
            }
        }
        return nil
    }
}

@MainActor
final class AttentionOverlayController {
    private var activeWindows: [NSWindow] = []

    func trigger(mode: AttentionEffectMode, cursorLocation: CGPoint) {
        guard mode != .none else { return }
        dismissAll()

        let targetScreens: [NSScreen]
        switch mode {
        case .allScreensEdgeGlow, .allScreensFlash:
            targetScreens = NSScreen.screens
        case .cursorScreenEdgeGlow:
            if let current = NSScreen.screens.first(where: { $0.frame.contains(cursorLocation) }) {
                targetScreens = [current]
            } else {
                targetScreens = NSScreen.screens.prefix(1).map { $0 }
            }
        case .none:
            return
        }

        for screen in targetScreens {
            let window = makeOverlayWindow(for: screen, mode: mode)
            activeWindows.append(window)
            window.orderFrontRegardless()
            animate(window: window, mode: mode)
        }
    }

    private func makeOverlayWindow(for screen: NSScreen, mode: AttentionEffectMode) -> NSWindow {
        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.alphaValue = 0

        let contentView = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        contentView.wantsLayer = true

        switch mode {
        case .allScreensFlash:
            contentView.layer?.backgroundColor = NSColor(
                calibratedRed: 0.90,
                green: 0.96,
                blue: 1.0,
                alpha: 0.30
            ).cgColor

        case .allScreensEdgeGlow, .cursorScreenEdgeGlow:
            let borderLayer = CALayer()
            borderLayer.frame = contentView.bounds
            borderLayer.borderWidth = 10
            borderLayer.borderColor = NSColor(
                calibratedRed: 0.25,
                green: 0.65,
                blue: 1.0,
                alpha: 0.95
            ).cgColor
            borderLayer.shadowColor = NSColor(
                calibratedRed: 0.25,
                green: 0.72,
                blue: 1.0,
                alpha: 1.0
            ).cgColor
            borderLayer.shadowOpacity = 1.0
            borderLayer.shadowRadius = 26
            borderLayer.shadowOffset = .zero
            borderLayer.cornerRadius = 14
            contentView.layer?.addSublayer(borderLayer)

            // Soft inner vignette tint so peripheral vision catches the alert immediately
            let innerGlow = CALayer()
            innerGlow.frame = contentView.bounds.insetBy(dx: 8, dy: 8)
            innerGlow.borderWidth = 18
            innerGlow.borderColor = NSColor(
                calibratedRed: 0.35,
                green: 0.75,
                blue: 1.0,
                alpha: 0.24
            ).cgColor
            innerGlow.cornerRadius = 12
            contentView.layer?.addSublayer(innerGlow)

        case .none:
            break
        }

        panel.contentView = contentView
        return panel
    }

    private func animate(window: NSWindow, mode: AttentionEffectMode) {
        let fadeInDuration: TimeInterval = (mode == .allScreensFlash) ? 0.09 : 0.14
        let holdDuration: TimeInterval = (mode == .allScreensFlash) ? 0.07 : 0.20
        let fadeOutDuration: TimeInterval = (mode == .allScreensFlash) ? 0.32 : 0.52

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = fadeInDuration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1.0
        }

        Task { @MainActor [weak self, weak window] in
            try? await Task.sleep(for: .seconds(fadeInDuration + holdDuration))
            guard let window else { return }
            self?.fadeOutWindow(window, duration: fadeOutDuration)
            try? await Task.sleep(for: .seconds(fadeOutDuration + 0.05))
            window.orderOut(nil)
            self?.activeWindows.removeAll(where: { $0 === window })
        }
    }

    private func fadeOutWindow(_ window: NSWindow, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 0.0
        }
    }

    private func dismissAll() {
        for w in activeWindows {
            w.orderOut(nil)
        }
        activeWindows.removeAll()
    }
}
