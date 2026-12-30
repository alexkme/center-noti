import Foundation
import SQLite3

public struct RawUserNotedRecord: Equatable, Sendable {
    public let recID: Int64
    public let bundleID: String
    public let data: Data
    public let deliveredDate: Date
    public let presented: Bool

    public init(recID: Int64, bundleID: String, data: Data, deliveredDate: Date, presented: Bool) {
        self.recID = recID
        self.bundleID = bundleID
        self.data = data
        self.deliveredDate = deliveredDate
        self.presented = presented
    }
}

public enum UserNotedDBError: Error, Equatable, Sendable {
    case permissionDenied
    case notFound
    case openFailed(String)
    case queryFailed(String)
}

public struct UserNotedSQLiteReader: Sendable {
    public let databasePath: String

    public init(databasePath: String = UserNotedSQLiteReader.defaultDatabasePath()) {
        self.databasePath = databasePath
    }

    public static func defaultDatabasePath() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let sequoiaPath = "\(home)/Library/Group Containers/group.com.apple.usernoted/db2/db"
        return sequoiaPath
    }

    public func checkAccess() -> WatcherAccessStatus {
        let fm = FileManager.default
        let dirPath = (databasePath as NSString).deletingLastPathComponent

        // Attempt direct open to distinguish permission denied vs missing file under TCC.
        let fd = open(databasePath, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return .ready(dbPath: databasePath)
        }
        let err = errno
        if err == EPERM || err == EACCES {
            return .permissionDenied(dbPath: databasePath)
        }
        if !fm.fileExists(atPath: dirPath) && err == ENOENT {
            // On macOS 15+, TCC can return EPERM on directory stat or ENOENT in some sandbox contexts.
            let dirFD = open(dirPath, O_RDONLY)
            if dirFD < 0 && (errno == EPERM || errno == EACCES) {
                return .permissionDenied(dbPath: databasePath)
            }
            if dirFD >= 0 { close(dirFD) }
            return .databaseNotFound(dbPath: databasePath)
        }
        return .databaseNotFound(dbPath: databasePath)
    }

    public func latestRecID() throws -> Int64 {
        let db = try openReadOnly()
        defer { sqlite3_close(db) }

        let sql = "SELECT COALESCE(MAX(rec_id), 0) FROM record;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw UserNotedDBError.queryFailed(sqliteErrorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }

        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_int64(stmt, 0)
        }
        return 0
    }

    public func fetchRecords(afterRecID: Int64, limit: Int = 50) throws -> [RawUserNotedRecord] {
        let db = try openReadOnly()
        defer { sqlite3_close(db) }

        let sql = """
        SELECT r.rec_id,
               COALESCE(a.identifier, '') AS bundle_id,
               r.data,
               COALESCE(r.delivered_date, r.request_date, 0) AS ts,
               COALESCE(r.presented, 0) AS presented
        FROM record r
        LEFT JOIN app a ON r.app_id = a.app_id
        WHERE r.rec_id > ?
        ORDER BY r.rec_id ASC
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw UserNotedDBError.queryFailed(sqliteErrorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int64(stmt, 1, afterRecID)
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var results: [RawUserNotedRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let recID = sqlite3_column_int64(stmt, 0)
            let bundleID: String
            if let cStr = sqlite3_column_text(stmt, 1) {
                bundleID = String(cString: cStr)
            } else {
                bundleID = ""
            }

            let blobBytes = sqlite3_column_blob(stmt, 2)
            let blobLen = Int(sqlite3_column_bytes(stmt, 2))
            let data: Data
            if let blobBytes, blobLen > 0 {
                data = Data(bytes: blobBytes, count: blobLen)
            } else {
                data = Data()
            }

            let rawTimestamp = sqlite3_column_double(stmt, 3)
            let deliveredDate: Date
            if rawTimestamp > 0 {
                // macOS usernoted stores Core Data / Cocoa reference timestamps (seconds since 2001-01-01)
                deliveredDate = Date(timeIntervalSinceReferenceDate: rawTimestamp)
            } else {
                deliveredDate = Date()
            }

            let presented = sqlite3_column_int(stmt, 4) != 0

            results.append(RawUserNotedRecord(
                recID: recID,
                bundleID: bundleID,
                data: data,
                deliveredDate: deliveredDate,
                presented: presented
            ))
        }

        return results
    }

    private func openReadOnly() throws -> OpaquePointer {
        let access = checkAccess()
        switch access {
        case .permissionDenied:
            throw UserNotedDBError.permissionDenied
        case .databaseNotFound:
            throw UserNotedDBError.notFound
        case .error(let msg):
            throw UserNotedDBError.openFailed(msg)
        case .ready:
            break
        }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let rc = sqlite3_open_v2(databasePath, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let msg = db.map { sqliteErrorMessage($0) } ?? "SQLite open failed (\(rc))"
            if let db { sqlite3_close(db) }
            throw UserNotedDBError.openFailed(msg)
        }
        sqlite3_busy_timeout(opened, 500)
        return opened
    }

    private func sqliteErrorMessage(_ db: OpaquePointer) -> String {
        if let cStr = sqlite3_errmsg(db) {
            return String(cString: cStr)
        }
        return "Unknown SQLite error"
    }
}
