import Foundation
import CoreGraphics

public enum PlacementMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case cursorScreenTopCenter = "cursor_screen_top_center"
    case cursorScreenCenter = "cursor_screen_center"
    case cursorWindowTopCenter = "cursor_window_top_center"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cursorScreenTopCenter:
            return "커서 있는 모니터 상단 중앙 (추천)"
        case .cursorScreenCenter:
            return "커서 있는 모니터 정중앙"
        case .cursorWindowTopCenter:
            return "커서 위 윈도우 상단 중앙"
        }
    }
}

public enum AttentionEffectMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case allScreensEdgeGlow = "all_screens_edge_glow"
    case allScreensFlash = "all_screens_flash"
    case cursorScreenEdgeGlow = "cursor_screen_edge_glow"
    case none = "none"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .allScreensEdgeGlow:
            return "모든 모니터 테두리 글로우 (추천)"
        case .allScreensFlash:
            return "모든 모니터 전체 번쩍임"
        case .cursorScreenEdgeGlow:
            return "현재 모니터 테두리 글로우"
        case .none:
            return "시각 효과 끄기"
        }
    }
}

public struct GlowColorPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public static let all: [GlowColorPreset] = [
        GlowColorPreset(id: "sky", name: "스카이 블루", hex: "#40A6FF"),
        GlowColorPreset(id: "kakao", name: "카카오 옐로우", hex: "#FEE500"),
        GlowColorPreset(id: "slack", name: "슬랙 퍼플", hex: "#9B59B6"),
        GlowColorPreset(id: "mint", name: "민트", hex: "#34D399"),
        GlowColorPreset(id: "coral", name: "코랄 레드", hex: "#FF5A5F"),
        GlowColorPreset(id: "amber", name: "오렌지", hex: "#FF9F1C"),
        GlowColorPreset(id: "white", name: "화이트", hex: "#FFFFFF")
    ]
}

public struct GlowSettings: Codable, Equatable, Sendable {
    public var colorHex: String
    public var borderWidth: Double
    public var intensity: Double
    public var duration: Double
    public var pulseCount: Int

    public init(
        colorHex: String = "#40A6FF",
        borderWidth: Double = 10,
        intensity: Double = 0.85,
        duration: Double = 0.8,
        pulseCount: Int = 1
    ) {
        self.colorHex = colorHex
        self.borderWidth = borderWidth
        self.intensity = intensity
        self.duration = duration
        self.pulseCount = pulseCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#40A6FF"
        self.borderWidth = try c.decodeIfPresent(Double.self, forKey: .borderWidth) ?? 10
        self.intensity = try c.decodeIfPresent(Double.self, forKey: .intensity) ?? 0.85
        self.duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0.8
        self.pulseCount = try c.decodeIfPresent(Int.self, forKey: .pulseCount) ?? 1
    }

    public var rgbComponents: (r: Double, g: Double, b: Double) {
        Self.rgb(fromHex: colorHex)
    }

    public static func rgb(fromHex hex: String) -> (r: Double, g: Double, b: Double) {
        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return (0.25, 0.65, 1.0)
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    public static func hexString(r: Double, g: Double, b: Double) -> String {
        let ri = Int(round(min(max(r, 0), 1) * 255))
        let gi = Int(round(min(max(g, 0), 1) * 255))
        let bi = Int(round(min(max(b, 0), 1) * 255))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    public func withColorHex(_ hex: String) -> GlowSettings {
        var copy = self
        copy.colorHex = hex
        return copy
    }
}

public enum NotificationSoundOption: String, CaseIterable, Codable, Sendable, Identifiable {
    case glass = "Glass"
    case ping = "Ping"
    case pop = "Pop"
    case tink = "Tink"
    case none = "None"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .glass: return "Glass (맑은 소리)"
        case .ping: return "Ping (짧은 울림)"
        case .pop: return "Pop (가벼운 팝)"
        case .tink: return "Tink (부드러운 팅)"
        case .none: return "무음"
        }
    }
}

public enum BannerSwipeAction: Equatable, Sendable {
    case none
    case dismissLeft
    case snoozeRight
}

public enum BannerSwipeEvaluator {
    public static let defaultThreshold: CGFloat = 90

    public static func evaluate(translationX: CGFloat, threshold: CGFloat = defaultThreshold) -> BannerSwipeAction {
        if translationX <= -threshold {
            return .dismissLeft
        }
        if translationX >= threshold {
            return .snoozeRight
        }
        return .none
    }
}

public struct NotificationItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let sourceRecID: Int64
    public let bundleID: String
    public let appName: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let deliveredAt: Date
    public let wasPresentedBySystem: Bool
    public var isRead: Bool

    public init(
        id: String = UUID().uuidString,
        sourceRecID: Int64,
        bundleID: String,
        appName: String,
        title: String,
        subtitle: String,
        body: String,
        deliveredAt: Date,
        wasPresentedBySystem: Bool,
        isRead: Bool = false
    ) {
        self.id = id
        self.sourceRecID = sourceRecID
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.deliveredAt = deliveredAt
        self.wasPresentedBySystem = wasPresentedBySystem
        self.isRead = isRead
    }

    public var primaryHeadline: String {
        if !title.isEmpty { return title }
        if !subtitle.isEmpty { return subtitle }
        return appName.isEmpty ? bundleID : appName
    }

    public var displayBody: String {
        let parts = [
            title.isEmpty ? nil : (subtitle.isEmpty ? nil : subtitle),
            body.isEmpty ? nil : body
        ].compactMap { $0 }
        return parts.joined(separator: " · ")
    }
}

public struct SnoozedNotification: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let item: NotificationItem
    public let fireAt: Date
    public let snoozeMinutes: Int

    public init(id: String = UUID().uuidString, item: NotificationItem, fireAt: Date, snoozeMinutes: Int) {
        self.id = id
        self.item = item
        self.fireAt = fireAt
        self.snoozeMinutes = snoozeMinutes
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var placementMode: PlacementMode
    public var followScreenZoom: Bool
    public var attentionEffect: AttentionEffectMode
    public var glowSettings: GlowSettings
    public var appCustomColors: [String: String]
    public var soundOption: NotificationSoundOption
    public var displayDuration: Double
    public var maxVisibleBanners: Int
    public var snoozeMinutes: Int
    public var includeSuppressedNotifications: Bool
    public var excludedBundleIDs: [String]
    public var retentionDays: Int

    public init(
        placementMode: PlacementMode = .cursorScreenTopCenter,
        followScreenZoom: Bool = true,
        attentionEffect: AttentionEffectMode = .allScreensEdgeGlow,
        glowSettings: GlowSettings = GlowSettings(),
        appCustomColors: [String: String] = [:],
        soundOption: NotificationSoundOption = .glass,
        displayDuration: Double = 4.5,
        maxVisibleBanners: Int = 3,
        snoozeMinutes: Int = 10,
        includeSuppressedNotifications: Bool = true,
        excludedBundleIDs: [String] = [],
        retentionDays: Int = 30
    ) {
        self.placementMode = placementMode
        self.followScreenZoom = followScreenZoom
        self.attentionEffect = attentionEffect
        self.glowSettings = glowSettings
        self.appCustomColors = appCustomColors
        self.soundOption = soundOption
        self.displayDuration = displayDuration
        self.maxVisibleBanners = maxVisibleBanners
        self.snoozeMinutes = snoozeMinutes
        self.includeSuppressedNotifications = includeSuppressedNotifications
        self.excludedBundleIDs = excludedBundleIDs
        self.retentionDays = retentionDays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.placementMode = try c.decodeIfPresent(PlacementMode.self, forKey: .placementMode) ?? .cursorScreenTopCenter
        self.followScreenZoom = try c.decodeIfPresent(Bool.self, forKey: .followScreenZoom) ?? true
        self.attentionEffect = try c.decodeIfPresent(AttentionEffectMode.self, forKey: .attentionEffect) ?? .allScreensEdgeGlow
        self.glowSettings = try c.decodeIfPresent(GlowSettings.self, forKey: .glowSettings) ?? GlowSettings()
        self.appCustomColors = try c.decodeIfPresent([String: String].self, forKey: .appCustomColors) ?? [:]
        self.soundOption = try c.decodeIfPresent(NotificationSoundOption.self, forKey: .soundOption) ?? .glass
        self.displayDuration = try c.decodeIfPresent(Double.self, forKey: .displayDuration) ?? 4.5
        self.maxVisibleBanners = try c.decodeIfPresent(Int.self, forKey: .maxVisibleBanners) ?? 3
        self.snoozeMinutes = try c.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 10
        self.includeSuppressedNotifications = try c.decodeIfPresent(Bool.self, forKey: .includeSuppressedNotifications) ?? true
        self.excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
        self.retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 30
    }

    public func customColorHex(for bundleID: String) -> String? {
        guard !bundleID.isEmpty else { return nil }
        return appCustomColors[bundleID]
    }

    public func effectiveGlowSettings(for bundleID: String) -> GlowSettings {
        if let customHex = customColorHex(for: bundleID) {
            return glowSettings.withColorHex(customHex)
        }
        return glowSettings
    }
}

public enum WatcherAccessStatus: Equatable, Sendable {
    case ready(dbPath: String)
    case permissionDenied(dbPath: String)
    case databaseNotFound(dbPath: String)
    case error(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}
