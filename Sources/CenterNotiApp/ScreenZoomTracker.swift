import AppKit
import CoreGraphics
import Foundation
import CenterNotiCore

struct RawZoomParameters: Sendable {
    let centerCG: CGPoint
    let scale: CGFloat
}

@MainActor
enum ScreenZoomTracker {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias GetZoomParamsFn = @convention(c) (
        Int32,
        UnsafeMutablePointer<CGPoint>,
        UnsafeMutablePointer<CGFloat>,
        UnsafeMutablePointer<Bool>
    ) -> Int32

    private static let skyLightHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY
    )

    static func currentRawParameters() -> RawZoomParameters? {
        guard let handle = skyLightHandle,
              let mainSym = dlsym(handle, "SLSMainConnectionID"),
              let zoomSym = dlsym(handle, "SLSGetZoomParameters") else {
            return nil
        }

        let mainConn = unsafeBitCast(mainSym, to: MainConnectionFn.self)()
        let getZoom = unsafeBitCast(zoomSym, to: GetZoomParamsFn.self)

        var origin = CGPoint.zero
        var scale: CGFloat = 1.0
        var smooth = false
        let err = getZoom(mainConn, &origin, &scale, &smooth)
        guard err == 0, scale > 1.01 else {
            return nil
        }
        return RawZoomParameters(centerCG: origin, scale: scale)
    }

    static func zoomedViewport(for screen: NSScreen) -> ZoomViewportResult? {
        guard let params = currentRawParameters(),
              let primaryHeight = NSScreen.screens.first?.frame.height else {
            return nil
        }
        return ZoomViewportCalculator.viewport(
            zoomCenterCG: params.centerCG,
            zoomScale: params.scale,
            screenCocoaFrame: screen.frame,
            primaryScreenHeight: primaryHeight
        )
    }

    /// Returns `ScreenRectInfo` array for all displays; when `followZoom` is true and a screen is zoomed,
    /// its `visibleFrame` is narrowed to the zoomed viewport (intersected with the screen's visible frame).
    static func effectiveScreenInfos(followZoom: Bool) -> [ScreenRectInfo] {
        let params = followZoom ? currentRawParameters() : nil
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0

        return NSScreen.screens.map { screen in
            if let params,
               primaryHeight > 0,
               let zoomed = ZoomViewportCalculator.viewport(
                zoomCenterCG: params.centerCG,
                zoomScale: params.scale,
                screenCocoaFrame: screen.frame,
                primaryScreenHeight: primaryHeight
               ) {
                let intersected = zoomed.viewportCocoa.intersection(screen.visibleFrame)
                let effectiveVisible = (intersected.isNull || intersected.width < 320 || intersected.height < 120)
                    ? zoomed.viewportCocoa
                    : intersected
                return ScreenRectInfo(frame: screen.frame, visibleFrame: effectiveVisible)
            }
            return ScreenRectInfo(frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
    }
}
