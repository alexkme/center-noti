import AppKit
import Combine
import Foundation
import CenterNotiCore

@MainActor
final class AppViewModel: ObservableObject {
    @Published var notifications: [NotificationItem] = []
    @Published var snoozedItems: [SnoozedNotification] = []
    @Published var searchQuery: String = ""
    @Published var selectedBundleID: String? = nil
    @Published var settings: AppSettings {
        didSet { saveSettings() }
    }
    @Published var watcherStatus: WatcherAccessStatus = .permissionDenied(dbPath: UserNotedSQLiteReader.defaultDatabasePath())
    @Published var distinctApps: [(bundleID: String, appName: String)] = []
    @Published var showingSettings: Bool = false
    @Published var launchAtLoginStatus: LaunchAtLoginStatus = .disabled
    @Published var launchAtLoginError: String? = nil
    @Published var updateState: UpdateCheckState = .idle

    private let settingsKey = "com.centernoti.settings.v1"
    private let archiveStore: ArchiveStore?
    private var watcher: UserNotedWatcher?
    private lazy var snoozeScheduler = SnoozeScheduler { [weak self] entry in
        Task { @MainActor [weak self] in
            self?.handleSnoozedReminderFired(entry)
        }
    }
    private lazy var notiBarController = NotiBarController(
        onActivateItem: { [weak self] item in
            self?.activateNotification(item)
        },
        onSnoozeItem: { [weak self] item in
            self?.snoozeNotification(item)
        }
    )
    private let attentionOverlay = AttentionOverlayController()
    private var testCounter: Int64 = -1

    var onUnreadCountChanged: ((Int) -> Void)?

    var unreadCount: Int {
        notifications.filter { !$0.isRead }.count
    }

    var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.4.1"
    }

    var customColorEntries: [(bundleID: String, appName: String, hex: String)] {
        settings.appCustomColors
            .map { (bundleID: $0.key, appName: AppIconResolver.shared.appName(for: $0.key), hex: $0.value) }
            .sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    var uncoloredDistinctApps: [(bundleID: String, appName: String)] {
        distinctApps.filter { settings.appCustomColors[$0.bundleID] == nil }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }

        self.archiveStore = try? ArchiveStore()
        self.archiveStore?.pruneOlderThan(days: settings.retentionDays)
        self.launchAtLoginStatus = LaunchAtLoginManager.currentStatus()
        reloadArchive()
        startWatcher()

        // Silent background update check shortly after launch.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            await self?.checkForUpdates(silentIfFailed: true)
        }
    }

    func startWatcher() {
        let watcher = UserNotedWatcher(
            resolveAppName: { bundleID in
                bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            },
            onStatusChange: { [weak self] status in
                Task { @MainActor [weak self] in
                    self?.watcherStatus = status
                }
            },
            onNotifications: { [weak self] items in
                Task { @MainActor [weak self] in
                    self?.handleIncomingNotifications(items)
                }
            }
        )
        self.watcher = watcher
        watcher.start()
    }

    func stopWatcher() {
        watcher?.stop()
        watcher = nil
        snoozeScheduler.cancelAll()
    }

    func recheckPermissions() {
        watcher?.recheckPermissions()
        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginStatus = LaunchAtLoginManager.currentStatus()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            launchAtLoginStatus = try LaunchAtLoginManager.setEnabled(enabled)
        } catch {
            launchAtLoginStatus = LaunchAtLoginManager.currentStatus()
            launchAtLoginError = "등록 변경 실패: 시스템 설정의 로그인 항목에서 직접 확인해 주세요."
        }
    }

    func openLoginItemsSettings() {
        LaunchAtLoginManager.openSystemSettings()
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func openFocusSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func checkForUpdates(silentIfFailed: Bool = false) async {
        updateState = .checking
        let result = await GitHubUpdateChecker.checkForUpdates(currentVersionString: currentVersionString)
        if silentIfFailed, case .failed = result {
            updateState = .idle
            return
        }
        updateState = result
    }

    func openReleasePage(_ info: GitHubReleaseInfo) {
        NSWorkspace.shared.open(info.releaseURL)
    }

    func downloadReleaseZip(_ info: GitHubReleaseInfo) {
        NSWorkspace.shared.open(info.downloadURL ?? info.releaseURL)
    }

    func openGitHubRepository() {
        if let url = URL(string: "https://github.com/\(GitHubUpdateChecker.defaultRepoOwner)/\(GitHubUpdateChecker.defaultRepoName)/releases") {
            NSWorkspace.shared.open(url)
        }
    }

    func reloadArchive() {
        guard let archiveStore else { return }
        notifications = archiveStore.fetch(query: searchQuery, bundleID: selectedBundleID, limit: 250)
        distinctApps = archiveStore.distinctApps()
        snoozedItems = snoozeScheduler.pending()
        onUnreadCountChanged?(unreadCount)
    }

    func handleIncomingNotifications(_ rawItems: [NotificationItem]) {
        var lastShownBundleID: String?
        let cursor = NSEvent.mouseLocation

        for raw in rawItems {
            if settings.excludedBundleIDs.contains(raw.bundleID) {
                continue
            }
            if !settings.includeSuppressedNotifications && !raw.wasPresentedBySystem {
                continue
            }

            let resolvedName = AppIconResolver.shared.appName(for: raw.bundleID)
            let enriched = NotificationItem(
                id: raw.id,
                sourceRecID: raw.sourceRecID,
                bundleID: raw.bundleID,
                appName: resolvedName,
                title: raw.title,
                subtitle: raw.subtitle,
                body: raw.body,
                deliveredAt: raw.deliveredAt,
                wasPresentedBySystem: raw.wasPresentedBySystem,
                isRead: false
            )

            archiveStore?.save(enriched)
            notiBarController.show(item: enriched, settings: settings, isSnoozedReminder: false)
            lastShownBundleID = enriched.bundleID
        }

        if let bundleID = lastShownBundleID {
            let effectiveGlow = settings.effectiveGlowSettings(for: bundleID)
            attentionOverlay.trigger(
                mode: settings.attentionEffect,
                glow: effectiveGlow,
                cursorLocation: cursor,
                followScreenZoom: settings.followScreenZoom
            )
            playNotificationSound()
            reloadArchive()
        }
    }

    func snoozeNotification(_ item: NotificationItem) {
        _ = snoozeScheduler.schedule(item: item, minutes: settings.snoozeMinutes)
        snoozedItems = snoozeScheduler.pending()
    }

    func cancelSnooze(id: String) {
        snoozeScheduler.cancel(id: id)
        snoozedItems = snoozeScheduler.pending()
    }

    func setCustomColor(_ hex: String?, for bundleID: String) {
        guard !bundleID.isEmpty else { return }
        if let hex, !hex.isEmpty {
            settings.appCustomColors[bundleID] = hex.uppercased()
        } else {
            settings.appCustomColors.removeValue(forKey: bundleID)
        }
    }

    func previewGlowEffect(for bundleID: String? = nil) {
        let cursor = NSEvent.mouseLocation
        let effectiveGlow = bundleID.map { settings.effectiveGlowSettings(for: $0) } ?? settings.glowSettings
        attentionOverlay.trigger(
            mode: settings.attentionEffect,
            glow: effectiveGlow,
            cursorLocation: cursor
        )
    }

    private func handleSnoozedReminderFired(_ entry: SnoozedNotification) {
        snoozedItems = snoozeScheduler.pending()
        let cursor = NSEvent.mouseLocation
        let refreshedItem = NotificationItem(
            id: UUID().uuidString,
            sourceRecID: entry.item.sourceRecID,
            bundleID: entry.item.bundleID,
            appName: entry.item.appName,
            title: entry.item.title,
            subtitle: entry.item.subtitle,
            body: entry.item.body,
            deliveredAt: Date(),
            wasPresentedBySystem: false,
            isRead: false
        )
        let effectiveGlow = settings.effectiveGlowSettings(for: refreshedItem.bundleID)
        attentionOverlay.trigger(
            mode: settings.attentionEffect,
            glow: effectiveGlow,
            cursorLocation: cursor
        )
        notiBarController.show(item: refreshedItem, settings: settings, isSnoozedReminder: true)
        playNotificationSound()
    }

    func sendTestNotification() {
        testCounter -= 1
        let sample = NotificationItem(
            sourceRecID: testCounter,
            bundleID: "com.apple.finder",
            appName: "CenterNoti 테스트",
            title: "현재 커서 중앙에 도착한 알림",
            subtitle: "좌우 드래그 · 앱별 색상 · 바깥 X 버튼",
            body: "왼쪽 드래그로 밀어내기, 오른쪽 드래그로 \(settings.snoozeMinutes)분 뒤 다시 알림!",
            deliveredAt: Date(),
            wasPresentedBySystem: false,
            isRead: false
        )
        archiveStore?.save(sample)
        let cursor = NSEvent.mouseLocation
        let effectiveGlow = settings.effectiveGlowSettings(for: sample.bundleID)
        attentionOverlay.trigger(
            mode: settings.attentionEffect,
            glow: effectiveGlow,
            cursorLocation: cursor
        )
        notiBarController.show(item: sample, settings: settings, isSnoozedReminder: false)
        playNotificationSound()
        reloadArchive()
    }

    func activateNotification(_ item: NotificationItem) {
        archiveStore?.markRead(id: item.id)
        reloadArchive()
        AppIconResolver.shared.openApp(bundleID: item.bundleID)
    }

    func copyNotification(_ item: NotificationItem) {
        let text = [item.appName, item.title, item.subtitle, item.body]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func deleteNotification(_ item: NotificationItem) {
        archiveStore?.delete(id: item.id)
        reloadArchive()
    }

    func markAllRead() {
        archiveStore?.markAllRead()
        reloadArchive()
    }

    func clearAll() {
        archiveStore?.clearAll()
        reloadArchive()
    }

    func toggleExcluded(bundleID: String) {
        if let idx = settings.excludedBundleIDs.firstIndex(of: bundleID) {
            settings.excludedBundleIDs.remove(at: idx)
        } else {
            settings.excludedBundleIDs.append(bundleID)
        }
    }

    private func playNotificationSound() {
        guard settings.soundOption != .none else { return }
        if let sound = NSSound(named: NSSound.Name(settings.soundOption.rawValue)) {
            sound.play()
        }
    }

    private func saveSettings() {
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: settingsKey)
        }
    }
}
