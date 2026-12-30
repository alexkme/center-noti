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
    public var attentionEffect: AttentionEffectMode
    public var soundOption: NotificationSoundOption
    public var displayDuration: Double
    public var maxVisibleBanners: Int
    public var snoozeMinutes: Int
    public var includeSuppressedNotifications: Bool
    public var excludedBundleIDs: [String]
    public var retentionDays: Int

    public init(
        placementMode: PlacementMode = .cursorScreenTopCenter,
        attentionEffect: AttentionEffectMode = .allScreensEdgeGlow,
        soundOption: NotificationSoundOption = .glass,
        displayDuration: Double = 4.5,
        maxVisibleBanners: Int = 3,
        snoozeMinutes: Int = 10,
        includeSuppressedNotifications: Bool = true,
        excludedBundleIDs: [String] = [],
        retentionDays: Int = 30
    ) {
        self.placementMode = placementMode
        self.attentionEffect = attentionEffect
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
        self.attentionEffect = try c.decodeIfPresent(AttentionEffectMode.self, forKey: .attentionEffect) ?? .allScreensEdgeGlow
        self.soundOption = try c.decodeIfPresent(NotificationSoundOption.self, forKey: .soundOption) ?? .glass
        self.displayDuration = try c.decodeIfPresent(Double.self, forKey: .displayDuration) ?? 4.5
        self.maxVisibleBanners = try c.decodeIfPresent(Int.self, forKey: .maxVisibleBanners) ?? 3
        self.snoozeMinutes = try c.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? 10
        self.includeSuppressedNotifications = try c.decodeIfPresent(Bool.self, forKey: .includeSuppressedNotifications) ?? true
        self.excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
        self.retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 30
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
