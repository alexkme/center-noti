import AppKit
import SwiftUI
import QuartzCore
import CenterNotiCore

@MainActor
final class NotiBarController {
    private final class ActiveBanner {
        let id: String
        let item: NotificationItem
        let panel: NSPanel
        let anchorCursor: CGPoint
        var anchorScreens: [ScreenRectInfo]
        let anchorWindowFrame: CGRect?
        let placementMode: PlacementMode
        let followScreenZoom: Bool
        var baseFrame: CGRect
        var dismissWorkItem: DispatchWorkItem?
        var isHovered: Bool = false
        var isDragging: Bool = false
        var dragStartMouseX: CGFloat?

        init(
            id: String,
            item: NotificationItem,
            panel: NSPanel,
            anchorCursor: CGPoint,
            anchorScreens: [ScreenRectInfo],
            anchorWindowFrame: CGRect?,
            placementMode: PlacementMode,
            followScreenZoom: Bool,
            baseFrame: CGRect
        ) {
            self.id = id
            self.item = item
            self.panel = panel
            self.anchorCursor = anchorCursor
            self.anchorScreens = anchorScreens
            self.anchorWindowFrame = anchorWindowFrame
            self.placementMode = placementMode
            self.followScreenZoom = followScreenZoom
            self.baseFrame = baseFrame
        }
    }

    private let cardSize = CGSize(width: 400, height: 88)
    // Extra 38pt on the right for the floating outside X button so it never overlaps timestamps.
    private let panelSize = CGSize(width: 438, height: 96)
    private var activeBanners: [ActiveBanner] = []
    private var zoomTrackingTask: Task<Void, Never>?
    private var lastTrackedZoom: RawZoomParameters?
    private let onActivateItem: (NotificationItem) -> Void
    private let onSnoozeItem: (NotificationItem) -> Void

    init(
        onActivateItem: @escaping (NotificationItem) -> Void,
        onSnoozeItem: @escaping (NotificationItem) -> Void
    ) {
        self.onActivateItem = onActivateItem
        self.onSnoozeItem = onSnoozeItem
    }

    func show(item: NotificationItem, settings: AppSettings, isSnoozedReminder: Bool = false) {
        while activeBanners.count >= max(1, settings.maxVisibleBanners) {
            if let oldest = activeBanners.last {
                dismiss(id: oldest.id, direction: .up, animated: true)
            } else {
                break
            }
        }

        let cursor = NSEvent.mouseLocation
        let screenInfos = ScreenZoomTracker.effectiveScreenInfos(followZoom: settings.followScreenZoom)
        let windowUnderCursor = (settings.placementMode == .cursorWindowTopCenter)
            ? WindowUnderCursorFinder.windowFrame(at: cursor)
            : nil

        let cardFrame = ScreenPlacementCalculator.bannerFrame(
            cursorLocation: cursor,
            screens: screenInfos,
            windowUnderCursor: windowUnderCursor,
            bannerSize: cardSize,
            stackIndex: 0,
            mode: settings.placementMode
        )
        let targetFrame = CGRect(
            x: cardFrame.origin.x,
            y: cardFrame.origin.y - 4,
            width: panelSize.width,
            height: panelSize.height
        )

        let panel = NSPanel(
            contentRect: targetFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = false

        let icon = AppIconResolver.shared.appIcon(for: item.bundleID)
        let bannerID = item.id
        let snoozeMinutes = settings.snoozeMinutes
        let customColorHex = settings.customColorHex(for: item.bundleID)

        let rootView = iPhoneNotiBannerView(
            item: item,
            appIcon: icon,
            snoozeMinutes: snoozeMinutes,
            isSnoozedReminder: isSnoozedReminder,
            customColorHex: customColorHex,
            onTap: { [weak self] in
                self?.onActivateItem(item)
                self?.dismiss(id: bannerID, direction: .up, animated: true)
            },
            onClose: { [weak self] in
                self?.dismiss(id: bannerID, direction: .left, animated: true)
            },
            onHoverChanged: { [weak self] hovering in
                self?.setHovered(id: bannerID, hovering: hovering, duration: settings.displayDuration)
            },
            onDragChanged: { [weak self] in
                return self?.handleDragChanged(id: bannerID) ?? 0
            },
            onDragEnded: { [weak self] in
                self?.handleDragEnded(id: bannerID, duration: settings.displayDuration)
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = hosting

        let banner = ActiveBanner(
            id: bannerID,
            item: item,
            panel: panel,
            anchorCursor: cursor,
            anchorScreens: screenInfos,
            anchorWindowFrame: windowUnderCursor,
            placementMode: settings.placementMode,
            followScreenZoom: settings.followScreenZoom,
            baseFrame: targetFrame
        )
        activeBanners.insert(banner, at: 0)
        relayoutBanners(skippingIndexZero: true)
        updateZoomTrackingState()

        var startFrame = targetFrame
        startFrame.origin.y += 26
        panel.setFrame(startFrame, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().setFrame(targetFrame, display: true)
            panel.animator().alphaValue = 1.0
        }

        scheduleDismiss(banner: banner, after: settings.displayDuration)
    }

    func dismissAll() {
        let ids = activeBanners.map(\.id)
        for id in ids {
            dismiss(id: id, direction: .up, animated: false)
        }
    }

    private func handleDragChanged(id: String) -> CGFloat {
        guard let banner = activeBanners.first(where: { $0.id == id }) else { return 0 }
        let currentX = NSEvent.mouseLocation.x
        if banner.dragStartMouseX == nil {
            banner.dragStartMouseX = currentX
            banner.isDragging = true
            banner.dismissWorkItem?.cancel()
            banner.dismissWorkItem = nil
        }
        let dx = currentX - (banner.dragStartMouseX ?? currentX)
        let clampedDX = max(-190, min(190, dx))
        var frame = banner.baseFrame
        frame.origin.x += clampedDX
        banner.panel.setFrame(frame, display: true)
        return clampedDX
    }

    private func handleDragEnded(id: String, duration: Double) {
        guard let banner = activeBanners.first(where: { $0.id == id }) else { return }
        let currentX = NSEvent.mouseLocation.x
        let dx = currentX - (banner.dragStartMouseX ?? currentX)
        banner.dragStartMouseX = nil
        banner.isDragging = false

        let action = BannerSwipeEvaluator.evaluate(translationX: dx)
        switch action {
        case .dismissLeft:
            dismiss(id: id, direction: .left, animated: true)
        case .snoozeRight:
            let item = banner.item
            dismiss(id: id, direction: .right, animated: true)
            onSnoozeItem(item)
        case .none:
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                banner.panel.animator().setFrame(banner.baseFrame, display: true)
            }
            if !banner.isHovered {
                scheduleDismiss(banner: banner, after: max(2.0, duration * 0.6))
            }
        }
    }

    private func updateZoomTrackingState() {
        let shouldTrack = activeBanners.contains(where: { $0.followScreenZoom })
        if !shouldTrack {
            zoomTrackingTask?.cancel()
            zoomTrackingTask = nil
            lastTrackedZoom = nil
            return
        }
        guard zoomTrackingTask == nil else { return }
        lastTrackedZoom = ScreenZoomTracker.currentRawParameters()
        zoomTrackingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, !Task.isCancelled else { break }
                guard self.activeBanners.contains(where: { $0.followScreenZoom }) else { break }
                let current = ScreenZoomTracker.currentRawParameters()
                if self.zoomParametersChanged(from: self.lastTrackedZoom, to: current) {
                    self.lastTrackedZoom = current
                    self.applyLiveZoomRelayout()
                }
            }
            self?.zoomTrackingTask = nil
        }
    }

    private func zoomParametersChanged(from lhs: RawZoomParameters?, to rhs: RawZoomParameters?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return false
        case (nil, .some), (.some, nil):
            return true
        case let (.some(a), .some(b)):
            return abs(a.centerCG.x - b.centerCG.x) > 0.5
                || abs(a.centerCG.y - b.centerCG.y) > 0.5
                || abs(a.scale - b.scale) > 0.002
        }
    }

    private func applyLiveZoomRelayout() {
        let updatedScreens = ScreenZoomTracker.effectiveScreenInfos(followZoom: true)
        for (index, banner) in activeBanners.enumerated() where banner.followScreenZoom {
            banner.anchorScreens = updatedScreens
            let cardFrame = ScreenPlacementCalculator.bannerFrame(
                cursorLocation: banner.anchorCursor,
                screens: updatedScreens,
                windowUnderCursor: banner.anchorWindowFrame,
                bannerSize: cardSize,
                stackIndex: index,
                mode: banner.placementMode
            )
            let newFrame = CGRect(
                x: cardFrame.origin.x,
                y: cardFrame.origin.y - 4,
                width: panelSize.width,
                height: panelSize.height
            )
            banner.baseFrame = newFrame
            guard !banner.isDragging else { continue }
            banner.panel.setFrame(newFrame, display: true)
        }
    }

    private func relayoutBanners(skippingIndexZero: Bool) {
        for (index, banner) in activeBanners.enumerated() {
            if skippingIndexZero && index == 0 { continue }

            let cardFrame = ScreenPlacementCalculator.bannerFrame(
                cursorLocation: banner.anchorCursor,
                screens: banner.anchorScreens,
                windowUnderCursor: banner.anchorWindowFrame,
                bannerSize: cardSize,
                stackIndex: index,
                mode: banner.placementMode
            )
            let newFrame = CGRect(
                x: cardFrame.origin.x,
                y: cardFrame.origin.y - 4,
                width: panelSize.width,
                height: panelSize.height
            )
            banner.baseFrame = newFrame
            guard !banner.isDragging else { continue }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                banner.panel.animator().setFrame(newFrame, display: true)
            }
        }
    }

    private func setHovered(id: String, hovering: Bool, duration: Double) {
        guard let banner = activeBanners.first(where: { $0.id == id }) else { return }
        banner.isHovered = hovering
        if hovering {
            banner.dismissWorkItem?.cancel()
            banner.dismissWorkItem = nil
        } else if !banner.isDragging {
            scheduleDismiss(banner: banner, after: max(1.8, duration * 0.5))
        }
    }

    private func scheduleDismiss(banner: ActiveBanner, after seconds: Double) {
        banner.dismissWorkItem?.cancel()
        let bannerID = banner.id
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.dismiss(id: bannerID, direction: .up, animated: true)
            }
        }
        banner.dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1.5, seconds), execute: work)
    }

    private enum DismissDirection {
        case up, left, right
    }

    private func dismiss(id: String, direction: DismissDirection, animated: Bool) {
        guard let idx = activeBanners.firstIndex(where: { $0.id == id }) else { return }
        let banner = activeBanners.remove(at: idx)
        banner.dismissWorkItem?.cancel()
        banner.dismissWorkItem = nil

        if !activeBanners.isEmpty {
            relayoutBanners(skippingIndexZero: false)
        }
        updateZoomTrackingState()

        let panel = banner.panel
        if !animated {
            panel.orderOut(nil)
            return
        }

        var endFrame = panel.frame
        switch direction {
        case .up:
            endFrame.origin.y += 18
        case .left:
            endFrame.origin.x -= 150
        case .right:
            endFrame.origin.x += 150
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(endFrame, display: true)
            panel.animator().alphaValue = 0.0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.22))
            panel.orderOut(nil)
        }
    }
}

private struct iPhoneNotiBannerView: View {
    let item: NotificationItem
    let appIcon: NSImage
    let snoozeMinutes: Int
    let isSnoozedReminder: Bool
    let customColorHex: String?
    let onTap: () -> Void
    let onClose: () -> Void
    let onHoverChanged: (Bool) -> Void
    let onDragChanged: () -> CGFloat
    let onDragEnded: () -> Void

    @State private var isHovering = false
    @State private var pulseHighlight = true
    @State private var dragOffsetX: CGFloat = 0

    private var swipeAction: BannerSwipeAction {
        BannerSwipeEvaluator.evaluate(translationX: dragOffsetX)
    }

    private var appAccentColor: Color? {
        guard let hex = customColorHex else { return nil }
        let rgb = GlowSettings.rgb(fromHex: hex)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ZStack {
                HStack(spacing: 12) {
                    if let accent = appAccentColor {
                        Capsule()
                            .fill(accent)
                            .frame(width: 4, height: 48)
                    }

                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(item.appName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(appAccentColor ?? .secondary)
                                .lineLimit(1)

                            if isSnoozedReminder {
                                Text("다시 알림")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.22))
                                    .foregroundStyle(.orange)
                                    .clipShape(Capsule())
                            }

                            Spacer(minLength: 4)

                            Text("방금")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }

                        Text(item.primaryHeadline)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if !item.displayBody.isEmpty {
                            Text(item.displayBody)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.primary.opacity(0.84))
                                .lineLimit(2)
                        }
                    }
                }
                .padding(.leading, appAccentColor == nil ? 14 : 10)
                .padding(.trailing, 14)
                .padding(.vertical, 12)
                .frame(width: 400, height: 88, alignment: .leading)
                .background(
                    VisualEffectBlurView(material: .hudWindow, blendingMode: .behindWindow)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                        .animation(.easeOut(duration: 0.4), value: pulseHighlight)
                )
                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)

                if dragOffsetX < -16 {
                    HStack {
                        Spacer()
                        Label("밀어내기", systemImage: "arrow.left.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(swipeAction == .dismissLeft ? Color.red : Color.red.opacity(0.65))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .padding(.trailing, 14)
                    }
                } else if dragOffsetX > 16 {
                    HStack {
                        Label("\(snoozeMinutes)분 뒤 다시 알림", systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(swipeAction == .snoozeRight ? Color.orange : Color.orange.opacity(0.70))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .padding(.leading, 14)
                        Spacer()
                    }
                }
            }
            .frame(width: 400, height: 88)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onTapGesture {
                if abs(dragOffsetX) < 6 {
                    onTap()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { _ in
                        dragOffsetX = onDragChanged()
                    }
                    .onEnded { _ in
                        onDragEnded()
                        dragOffsetX = 0
                    }
            )

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.primary.opacity(0.85))
                    .frame(width: 26, height: 26)
                    .background(
                        VisualEffectBlurView(material: .hudWindow, blendingMode: .behindWindow)
                            .clipShape(Circle())
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .opacity(isHovering && abs(dragOffsetX) < 8 ? 1.0 : 0.0)
            .allowsHitTesting(isHovering && abs(dragOffsetX) < 8)
            .animation(.easeOut(duration: 0.15), value: isHovering)
            .help("알림 닫기")
        }
        .frame(width: 438, height: 96, alignment: .leading)
        .onHover { hovering in
            isHovering = hovering
            onHoverChanged(hovering)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                pulseHighlight = false
            }
        }
    }

    private var borderColor: Color {
        switch swipeAction {
        case .dismissLeft:
            return Color.red.opacity(0.9)
        case .snoozeRight:
            return Color.orange.opacity(0.95)
        case .none:
            if let accent = appAccentColor {
                return pulseHighlight ? accent.opacity(0.95) : accent.opacity(0.45)
            }
            return pulseHighlight ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.14)
        }
    }

    private var borderWidth: CGFloat {
        if swipeAction != .none { return 2.2 }
        if appAccentColor != nil { return pulseHighlight ? 2.2 : 1.2 }
        return pulseHighlight ? 2.0 : 0.8
    }
}

private struct VisualEffectBlurView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
