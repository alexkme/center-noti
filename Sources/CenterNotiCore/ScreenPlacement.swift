import Foundation
import CoreGraphics

public struct ScreenRectInfo: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public enum ScreenPlacementCalculator {
    /// Calculates the target frame for a notification banner in Cocoa global coordinates (origin bottom-left).
    /// - Parameters:
    ///   - cursorLocation: Current mouse position in Cocoa global coordinates.
    ///   - screens: Available displays in Cocoa global coordinates.
    ///   - windowUnderCursor: Optional frontmost normal window frame under the cursor (in Cocoa global coordinates).
    ///   - bannerSize: Width and height of the iPhone-style notification banner.
    ///   - stackIndex: 0 for topmost banner, 1 for second, etc.
    ///   - mode: Placement mode selected by the user.
    public static func bannerFrame(
        cursorLocation: CGPoint,
        screens: [ScreenRectInfo],
        windowUnderCursor: CGRect?,
        bannerSize: CGSize,
        stackIndex: Int,
        mode: PlacementMode,
        stackSpacing: CGFloat = 10,
        topMargin: CGFloat = 22
    ) -> CGRect {
        let activeScreen = screens.first(where: { $0.frame.contains(cursorLocation) })
            ?? screens.first
            ?? ScreenRectInfo(
                frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
            )

        let stackOffset = CGFloat(max(0, stackIndex)) * (bannerSize.height + stackSpacing)
        let targetArea: CGRect

        switch mode {
        case .cursorWindowTopCenter:
            if let win = windowUnderCursor,
               win.width >= bannerSize.width * 0.85,
               win.height >= bannerSize.height * 1.6 {
                // Clamp window rect within the active screen's visible frame so the banner is always visible.
                let clipped = win.intersection(activeScreen.visibleFrame)
                targetArea = clipped.isNull || clipped.width < bannerSize.width * 0.85
                    ? activeScreen.visibleFrame
                    : clipped
            } else {
                targetArea = activeScreen.visibleFrame
            }
            let x = targetArea.midX - (bannerSize.width / 2)
            let y = targetArea.maxY - topMargin - bannerSize.height - stackOffset
            return clamp(
                CGRect(origin: CGPoint(x: x, y: y), size: bannerSize),
                inside: activeScreen.visibleFrame,
                padding: 12
            )

        case .cursorScreenTopCenter:
            let area = activeScreen.visibleFrame
            let x = area.midX - (bannerSize.width / 2)
            let y = area.maxY - topMargin - bannerSize.height - stackOffset
            return clamp(
                CGRect(origin: CGPoint(x: x, y: y), size: bannerSize),
                inside: area,
                padding: 12
            )

        case .cursorScreenCenter:
            let area = activeScreen.visibleFrame
            let x = area.midX - (bannerSize.width / 2)
            let baseY = area.midY - (bannerSize.height / 2) + 40
            let y = baseY - stackOffset
            return clamp(
                CGRect(origin: CGPoint(x: x, y: y), size: bannerSize),
                inside: area,
                padding: 12
            )
        }
    }

    private static func clamp(_ rect: CGRect, inside bounds: CGRect, padding: CGFloat) -> CGRect {
        let minX = bounds.minX + padding
        let maxX = max(minX, bounds.maxX - rect.width - padding)
        let minY = bounds.minY + padding
        let maxY = max(minY, bounds.maxY - rect.height - padding)

        let clampedX = min(max(rect.origin.x, minX), maxX)
        let clampedY = min(max(rect.origin.y, minY), maxY)
        return CGRect(origin: CGPoint(x: clampedX, y: clampedY), size: rect.size)
    }
}
