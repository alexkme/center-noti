import Foundation
import SQLite3

public final class ArchiveStore: @unchecked Sendable {
    private let databasePath: String
    private let queue = DispatchQueue(label: "com.centernoti.archive.store", qos: .userInitiated)
    private var db: OpaquePointer?

    public init(databasePath: String = ArchiveStore.defaultDatabasePath()) throws {
        self.databasePath = databasePath
        let dir = (databasePath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try openAndMigrate()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public static func defaultDatabasePath() -> String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("CenterNoti/archive.sqlite").path
    }

    private func openAndMigrate() throws {
        var opened: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databasePath, &opened, flags, nil) == SQLITE_OK, let db = opened else {
            throw NSError(domain: "ArchiveStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to open archive DB"])
        }
        self.db = db
        sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)

        let createSQL = """
        CREATE TABLE IF NOT EXISTS notifications (
            id TEXT PRIMARY KEY,
            source_rec_id INTEGER NOT NULL,
            bundle_id TEXT NOT NULL,
            app_name TEXT NOT NULL,
            title TEXT NOT NULL,
            subtitle TEXT NOT NULL,
            body TEXT NOT NULL,
            delivered_at REAL NOT NULL,
            was_presented INTEGER NOT NULL,
            is_read INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS idx_notifications_delivered_at ON notifications(delivered_at DESC);
        CREATE INDEX IF NOT EXISTS idx_notifications_bundle_id ON notifications(bundle_id);
        """
        guard sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "ArchiveStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to migrate archive DB"])
        }
    }

    public func save(_ item: NotificationItem) {
        queue.sync {
            guard let db else { return }
            let sql = """
            INSERT OR REPLACE INTO notifications
            (id, source_rec_id, bundle_id, app_name, title, subtitle, body, delivered_at, was_presented, is_read)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(stmt, 1, item.id, -1, transient)
            sqlite3_bind_int64(stmt, 2, item.sourceRecID)
            sqlite3_bind_text(stmt, 3, item.bundleID, -1, transient)
            sqlite3_bind_text(stmt, 4, item.appName, -1, transient)
            sqlite3_bind_text(stmt, 5, item.title, -1, transient)
            sqlite3_bind_text(stmt, 6, item.subtitle, -1, transient)
            sqlite3_bind_text(stmt, 7, item.body, -1, transient)
            sqlite3_bind_double(stmt, 8, item.deliveredAt.timeIntervalSince1970)
            sqlite3_bind_int(stmt, 9, item.wasPresentedBySystem ? 1 : 0)
            sqlite3_bind_int(stmt, 10, item.isRead ? 1 : 0)
            sqlite3_step(stmt)
        }
    }

    public func fetch(query: String = "", bundleID: String? = nil, limit: Int = 200) -> [NotificationItem] {
        queue.sync {
            guard let db else { return [] }
            var clauses: [String] = []
            if let bundleID, !bundleID.isEmpty {
                clauses.append("bundle_id = ?")
            }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                clauses.append("(title LIKE ? OR subtitle LIKE ? OR body LIKE ? OR app_name LIKE ?)")
            }

            let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let sql = """
            SELECT id, source_rec_id, bundle_id, app_name, title, subtitle, body, delivered_at, was_presented, is_read
            FROM notifications
            \(whereClause)
            ORDER BY delivered_at DESC
            LIMIT ?;
            """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            var idx: Int32 = 1
            if let bundleID, !bundleID.isEmpty {
                sqlite3_bind_text(stmt, idx, bundleID, -1, transient)
                idx += 1
            }
            if !trimmed.isEmpty {
                let pattern = "%\(trimmed)%"
                for _ in 0..<4 {
                    sqlite3_bind_text(stmt, idx, pattern, -1, transient)
                    idx += 1
                }
            }
            sqlite3_bind_int(stmt, idx, Int32(limit))

            var results: [NotificationItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(NotificationItem(
                    id: columnString(stmt, 0),
                    sourceRecID: sqlite3_column_int64(stmt, 1),
                    bundleID: columnString(stmt, 2),
                    appName: columnString(stmt, 3),
                    title: columnString(stmt, 4),
                    subtitle: columnString(stmt, 5),
                    body: columnString(stmt, 6),
                    deliveredAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                    wasPresentedBySystem: sqlite3_column_int(stmt, 8) != 0,
                    isRead: sqlite3_column_int(stmt, 9) != 0
                ))
            }
            return results
        }
    }

    public func markRead(id: String) {
        queue.sync {
            guard let db else { return }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "UPDATE notifications SET is_read = 1 WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(stmt, 1, id, -1, transient)
            sqlite3_step(stmt)
        }
    }

    public func markAllRead() {
        queue.sync {
            guard let db else { return }
            sqlite3_exec(db, "UPDATE notifications SET is_read = 1;", nil, nil, nil)
        }
    }

    public func delete(id: String) {
        queue.sync {
            guard let db else { return }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM notifications WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(stmt, 1, id, -1, transient)
            sqlite3_step(stmt)
        }
    }

    public func clearAll() {
        queue.sync {
            guard let db else { return }
            sqlite3_exec(db, "DELETE FROM notifications;", nil, nil, nil)
        }
    }

    public func pruneOlderThan(days: Int, now: Date = Date()) {
        guard days > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970
        queue.sync {
            guard let db else { return }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM notifications WHERE delivered_at < ?;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, cutoff)
            sqlite3_step(stmt)
        }
    }

    public func distinctApps() -> [(bundleID: String, appName: String)] {
        queue.sync {
            guard let db else { return [] }
            let sql = "SELECT bundle_id, MAX(app_name) FROM notifications GROUP BY bundle_id ORDER BY MAX(app_name) ASC;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            var apps: [(String, String)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                apps.append((columnString(stmt, 0), columnString(stmt, 1)))
            }
            return apps
        }
    }

    private func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }
}
