import Foundation

public final class UserNotedWatcher: @unchecked Sendable {
    public typealias NotificationHandler = @Sendable ([NotificationItem]) -> Void
    public typealias StatusHandler = @Sendable (WatcherAccessStatus) -> Void
    public typealias AppNameResolver = @Sendable (String) -> String

    private let reader: UserNotedSQLiteReader
    private let queue = DispatchQueue(label: "com.centernoti.usernoted.watcher", qos: .utility)
    private let onNotifications: NotificationHandler
    private let onStatusChange: StatusHandler
    private let resolveAppName: AppNameResolver

    private var fileSource: DispatchSourceFileSystemObject?
    private var walSource: DispatchSourceFileSystemObject?
    private var pollTimer: DispatchSourceTimer?
    private var lastRecID: Int64 = 0
    private var isInitialized = false
    private var isRunning = false
    private var lastStatus: WatcherAccessStatus?

    public init(
        databasePath: String = UserNotedSQLiteReader.defaultDatabasePath(),
        resolveAppName: @escaping AppNameResolver = { bundleID in
            bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        },
        onStatusChange: @escaping StatusHandler,
        onNotifications: @escaping NotificationHandler
    ) {
        self.reader = UserNotedSQLiteReader(databasePath: databasePath)
        self.resolveAppName = resolveAppName
        self.onStatusChange = onStatusChange
        self.onNotifications = onNotifications
    }

    deinit {
        stop()
    }

    public func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.isRunning = true
            self.checkAndInitialize()
            self.startPolling()
        }
    }

    public func stop() {
        queue.sync {
            isRunning = false
            cancelFileSources()
            pollTimer?.cancel()
            pollTimer = nil
        }
    }

    public func recheckPermissions() {
        queue.async { [weak self] in
            self?.checkAndInitialize()
        }
    }

    private func checkAndInitialize() {
        let status = reader.checkAccess()
        reportStatusIfChanged(status)

        guard status.isReady else {
            cancelFileSources()
            return
        }

        if !isInitialized {
            do {
                lastRecID = try reader.latestRecID()
                isInitialized = true
            } catch {
                reportStatusIfChanged(.error("DB 초기화 오류: \(error)"))
                return
            }
        }

        if fileSource == nil {
            attachFileWatchers()
        }
    }

    private func attachFileWatchers() {
        cancelFileSources()
        let dbPath = reader.databasePath
        let walPath = dbPath + "-wal"

        fileSource = makeFileSource(path: dbPath)
        walSource = makeFileSource(path: walPath)
    }

    private func makeFileSource(path: String) -> DispatchSourceFileSystemObject? {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let flags = source.data
            if flags.contains(.rename) || flags.contains(.delete) {
                self.attachFileWatchers()
            }
            self.pollOnce()
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        return source
    }

    private func cancelFileSources() {
        fileSource?.cancel()
        fileSource = nil
        walSource?.cancel()
        walSource = nil
    }

    private func startPolling() {
        pollTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(800), repeating: .milliseconds(900), leeway: .milliseconds(150))
        timer.setEventHandler { [weak self] in
            self?.pollOnce()
        }
        timer.resume()
        pollTimer = timer
    }

    private func pollOnce() {
        guard isRunning else { return }

        if !isInitialized {
            checkAndInitialize()
            return
        }

        do {
            let records = try reader.fetchRecords(afterRecID: lastRecID, limit: 50)
            guard !records.isEmpty else { return }

            var items: [NotificationItem] = []
            for rec in records {
                if rec.recID > lastRecID {
                    lastRecID = rec.recID
                }
                guard let parsed = BinaryPlistParser.parse(data: rec.data, fallbackBundleID: rec.bundleID) else {
                    continue
                }
                let finalBundleID = parsed.bundleID.isEmpty ? rec.bundleID : parsed.bundleID
                let appName = resolveAppName(finalBundleID)
                items.append(NotificationItem(
                    sourceRecID: rec.recID,
                    bundleID: finalBundleID,
                    appName: appName,
                    title: parsed.title,
                    subtitle: parsed.subtitle,
                    body: parsed.body,
                    deliveredAt: rec.deliveredDate,
                    wasPresentedBySystem: rec.presented,
                    isRead: false
                ))
            }

            if !items.isEmpty {
                onNotifications(items)
            }
        } catch UserNotedDBError.permissionDenied {
            isInitialized = false
            reportStatusIfChanged(.permissionDenied(dbPath: reader.databasePath))
            cancelFileSources()
        } catch UserNotedDBError.notFound {
            isInitialized = false
            reportStatusIfChanged(.databaseNotFound(dbPath: reader.databasePath))
            cancelFileSources()
        } catch {
            // Transient SQLite busy/lock errors are ignored on this tick; next tick retries.
        }
    }

    private func reportStatusIfChanged(_ status: WatcherAccessStatus) {
        if lastStatus != status {
            lastStatus = status
            onStatusChange(status)
        }
    }
}
