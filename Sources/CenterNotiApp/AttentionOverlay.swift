import AppKit
import CoreGraphics
import QuartzCore
import CenterNotiCore

@MainActor
enum WindowUnderCursorFinder {
    /// Finds the frontmost normal application window under `cursorCocoaPoint` and returns its frame in Cocoa coordinates.
    static func windowFrame(at cursorCocoaPoint: CGPoint, excludingPID: pid_t = ProcessInfo.processInfo.processIdentifier) -> CGRect? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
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
    private var animationTasks: [Task<Void, Never>] = []

    func trigger(
        mode: AttentionEffectMode,
        glow: GlowSettings,
        cursorLocation: CGPoint,
        followScreenZoom: Bool = true
    ) {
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
            let zoomed = followScreenZoom ? ScreenZoomTracker.zoomedViewport(for: screen) : nil
            let targetRect = zoomed?.viewportCocoa ?? screen.frame
            let zoomScale = zoomed?.scale ?? 1.0

            let window = makeOverlayWindow(for: targetRect, zoomScale: zoomScale, mode: mode, glow: glow)
            activeWindows.append(window)
            window.orderFrontRegardless()
            animate(window: window, mode: mode, glow: glow)
        }
    }

    private func makeOverlayWindow(
        for rect: CGRect,
        zoomScale: CGFloat,
        mode: AttentionEffectMode,
        glow: GlowSettings
    ) -> NSWindow {
        let panel = NSPanel(
            contentRect: rect,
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

        let contentView = NSView(frame: NSRect(origin: .zero, size: rect.size))
        contentView.wantsLayer = true

        let rgb = glow.rgbComponents
        let intensity = min(max(glow.intensity, 0.2), 1.0)
        // Compensate border thickness when zoomed in so the glow doesn't look overly chunky.
        let safeZoom = max(1.0, zoomScale)
        let borderWidth = max(3.0, CGFloat(min(max(glow.borderWidth, 4.0), 28.0)) / safeZoom)

        switch mode {
        case .allScreensFlash:
            let flashAlpha = 0.08 + (intensity * 0.34)
            contentView.layer?.backgroundColor = NSColor(
                calibratedRed: rgb.r,
                green: rgb.g,
                blue: rgb.b,
                alpha: flashAlpha
            ).cgColor

        case .allScreensEdgeGlow, .cursorScreenEdgeGlow:
            let borderLayer = CALayer()
            borderLayer.frame = contentView.bounds
            borderLayer.borderWidth = borderWidth
            borderLayer.borderColor = NSColor(
                calibratedRed: rgb.r,
                green: rgb.g,
                blue: rgb.b,
                alpha: intensity
            ).cgColor
            borderLayer.shadowColor = NSColor(
                calibratedRed: rgb.r,
                green: rgb.g,
                blue: rgb.b,
                alpha: 1.0
            ).cgColor
            borderLayer.shadowOpacity = Float(intensity)
            borderLayer.shadowRadius = max(10, borderWidth * 2.4)
            borderLayer.shadowOffset = .zero
            borderLayer.cornerRadius = max(6, 14 / safeZoom)
            contentView.layer?.addSublayer(borderLayer)

            let innerGlow = CALayer()
            let inset = max(3, borderWidth * 0.8)
            innerGlow.frame = contentView.bounds.insetBy(dx: inset, dy: inset)
            innerGlow.borderWidth = max(6, borderWidth * 1.8)
            innerGlow.borderColor = NSColor(
                calibratedRed: rgb.r,
                green: rgb.g,
                blue: rgb.b,
                alpha: intensity * 0.28
            ).cgColor
            innerGlow.cornerRadius = max(5, 12 / safeZoom)
            contentView.layer?.addSublayer(innerGlow)

        case .none:
            break
        }

        panel.contentView = contentView
        return panel
    }

    private func animate(window: NSWindow, mode: AttentionEffectMode, glow: GlowSettings) {
        let pulses = max(1, min(glow.pulseCount, 3))
        let totalDuration = max(0.3, min(glow.duration, 2.0))
        let perPulse = totalDuration / Double(pulses)

        let fadeInDuration = perPulse * 0.22
        let holdDuration = perPulse * 0.24
        let fadeOutDuration = perPulse * 0.54

        let task = Task { @MainActor [weak self, weak window] in
            for pulseIdx in 0..<pulses {
                if Task.isCancelled { return }
                guard let window else { return }

                self?.animateAlpha(window, to: 1.0, duration: fadeInDuration, timing: .easeOut)
                try? await Task.sleep(for: .seconds(fadeInDuration + holdDuration))
                if Task.isCancelled { return }

                self?.animateAlpha(window, to: 0.0, duration: fadeOutDuration, timing: .easeInEaseOut)
                try? await Task.sleep(for: .seconds(fadeOutDuration))

                if pulseIdx < pulses - 1 {
                    try? await Task.sleep(for: .seconds(0.05))
                }
            }

            guard let window else { return }
            window.orderOut(nil)
            self?.activeWindows.removeAll(where: { $0 === window })
        }
        animationTasks.append(task)
    }

    private func animateAlpha(_ window: NSWindow, to value: CGFloat, duration: TimeInterval, timing: CAMediaTimingFunctionName) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: timing)
            window.animator().alphaValue = value
        }
    }

    private func dismissAll() {
        for task in animationTasks {
            task.cancel()
        }
        animationTasks.removeAll()
        for w in activeWindows {
            w.orderOut(nil)
        }
        activeWindows.removeAll()
    }
}
