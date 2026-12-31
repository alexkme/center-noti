import Foundation
import Testing
import SQLite3
@testable import CenterNotiCore

@Suite("CenterNotiCore 단위 테스트")
struct CenterNotiCoreTests {
    @Test("BinaryPlistParser는 제목, 부제목, 본문, 앱 번들 ID를 정확히 추출한다")
    func binaryPlistParserExtractsFields() throws {
        let dict: [String: Any] = [
            "app": "com.tinyspeck.slackmacgap",
            "req": [
                "titl": "Alex",
                "subt": "#dev-channel",
                "body": "배포 완료되었습니다!"
            ]
        ]
        let blob = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        let parsed = BinaryPlistParser.parse(data: blob)

        #expect(parsed != nil)
        #expect(parsed?.bundleID == "com.tinyspeck.slackmacgap")
        #expect(parsed?.title == "Alex")
        #expect(parsed?.subtitle == "#dev-channel")
        #expect(parsed?.body == "배포 완료되었습니다!")
    }

    @Test("BinaryPlistParser는 앱 필드가 없을 때 fallbackBundleID를 사용한다")
    func binaryPlistParserUsesFallbackBundleID() throws {
        let dict: [String: Any] = [
            "req": [
                "titl": "Mail",
                "body": "새 메일이 도착했습니다."
            ]
        ]
        let blob = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        let parsed = BinaryPlistParser.parse(data: blob, fallbackBundleID: "com.apple.mail")

        #expect(parsed?.bundleID == "com.apple.mail")
        #expect(parsed?.title == "Mail")
        #expect(parsed?.body == "새 메일이 도착했습니다.")
    }

    @Test("UserNotedSQLiteReader는 방해금지(presented=0) 알림 포함 증분 레코드를 읽는다")
    func userNotedSQLiteReaderReadsIncrementalRecords() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("db").path
        var db: OpaquePointer?
        #expect(sqlite3_open(dbPath, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let schema = """
        CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT);
        CREATE TABLE record (
            rec_id INTEGER PRIMARY KEY,
            app_id INTEGER,
            data BLOB,
            request_date REAL,
            delivered_date REAL,
            presented INTEGER
        );
        INSERT INTO app (app_id, identifier) VALUES (1, 'com.kakao.KakaoTalkMac');
        """
        #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)

        let payload: [String: Any] = [
            "app": "com.kakao.KakaoTalkMac",
            "req": ["titl": "홍길동", "body": "점심 뭐 먹을까요?"]
        ]
        let blob = try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0)

        var stmt: OpaquePointer?
        let insertSQL = "INSERT INTO record (rec_id, app_id, data, request_date, delivered_date, presented) VALUES (?, ?, ?, ?, ?, ?);"
        #expect(sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK)
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int64(stmt, 1, 42)
        sqlite3_bind_int64(stmt, 2, 1)
        _ = blob.withUnsafeBytes { rawBuf in
            sqlite3_bind_blob(stmt, 3, rawBuf.baseAddress, Int32(blob.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        let refNow = Date().timeIntervalSinceReferenceDate
        sqlite3_bind_double(stmt, 4, refNow)
        sqlite3_bind_double(stmt, 5, refNow)
        sqlite3_bind_int(stmt, 6, 0)
        #expect(sqlite3_step(stmt) == SQLITE_DONE)

        let reader = UserNotedSQLiteReader(databasePath: dbPath)
        #expect(reader.checkAccess().isReady)
        #expect(try reader.latestRecID() == 42)

        let records = try reader.fetchRecords(afterRecID: 41)
        #expect(records.count == 1)
        #expect(records[0].recID == 42)
        #expect(records[0].bundleID == "com.kakao.KakaoTalkMac")
        #expect(records[0].presented == false)

        let parsed = BinaryPlistParser.parse(data: records[0].data, fallbackBundleID: records[0].bundleID)
        #expect(parsed?.title == "홍길동")
        #expect(parsed?.body == "점심 뭐 먹을까요?")
    }

    @Test("ArchiveStore 저장, 검색, 필터, 읽음 처리, 삭제가 정상 동작한다")
    func archiveStoreCRUD() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = try ArchiveStore(databasePath: tempDir.appendingPathComponent("archive.sqlite").path)
        let now = Date()
        let item1 = NotificationItem(
            sourceRecID: 1,
            bundleID: "com.tinyspeck.slackmacgap",
            appName: "Slack",
            title: "긴급 배포",
            subtitle: "#ops",
            body: "서버 점검 5분 전",
            deliveredAt: now.addingTimeInterval(-60),
            wasPresentedBySystem: false
        )
        let item2 = NotificationItem(
            sourceRecID: 2,
            bundleID: "com.apple.mail",
            appName: "Mail",
            title: "주간 리포트",
            subtitle: "",
            body: "첨부 파일 확인 부탁드립니다.",
            deliveredAt: now,
            wasPresentedBySystem: true
        )

        store.save(item1)
        store.save(item2)

        let all = store.fetch()
        #expect(all.count == 2)
        #expect(all[0].id == item2.id)

        let searchResult = store.fetch(query: "배포")
        #expect(searchResult.count == 1)
        #expect(searchResult[0].id == item1.id)

        let filtered = store.fetch(bundleID: "com.apple.mail")
        #expect(filtered.count == 1)
        #expect(filtered[0].appName == "Mail")

        store.markRead(id: item2.id)
        #expect(store.fetch(bundleID: "com.apple.mail")[0].isRead == true)

        store.delete(id: item1.id)
        #expect(store.fetch().count == 1)
    }

    @Test("ScreenPlacementCalculator는 멀티모니터 커서 윈도우/스크린 중앙 좌표를 정확히 계산한다")
    func screenPlacementMultiMonitor() {
        let screens = [
            ScreenRectInfo(
                frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055)
            ),
            ScreenRectInfo(
                frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415)
            )
        ]

        let bannerSize = CGSize(width: 400, height: 88)
        let cursor = CGPoint(x: -900, y: 500)
        let windowUnderCursor = CGRect(x: -1600, y: 200, width: 1200, height: 800)

        let winRect = ScreenPlacementCalculator.bannerFrame(
            cursorLocation: cursor,
            screens: screens,
            windowUnderCursor: windowUnderCursor,
            bannerSize: bannerSize,
            stackIndex: 0,
            mode: .cursorWindowTopCenter
        )
        #expect(abs(winRect.midX - windowUnderCursor.midX) < 0.5)
        #expect(winRect.maxY < windowUnderCursor.maxY)

        let screenCenterRect = ScreenPlacementCalculator.bannerFrame(
            cursorLocation: cursor,
            screens: screens,
            windowUnderCursor: nil,
            bannerSize: bannerSize,
            stackIndex: 0,
            mode: .cursorScreenCenter
        )
        #expect(abs(screenCenterRect.midX - screens[0].visibleFrame.midX) < 0.5)
    }

    @Test("BannerSwipeEvaluator는 좌우 드래그 임계치에 따라 닫기/스누즈/취소를 정확히 판정한다")
    func bannerSwipeEvaluatorThresholds() {
        #expect(BannerSwipeEvaluator.evaluate(translationX: -90) == .dismissLeft)
        #expect(BannerSwipeEvaluator.evaluate(translationX: -140) == .dismissLeft)
        #expect(BannerSwipeEvaluator.evaluate(translationX: -45) == .none)
        #expect(BannerSwipeEvaluator.evaluate(translationX: 45) == .none)
        #expect(BannerSwipeEvaluator.evaluate(translationX: 90) == .snoozeRight)
        #expect(BannerSwipeEvaluator.evaluate(translationX: 160) == .snoozeRight)
    }

    @Test("SnoozeScheduler는 지정 시간 후 알림을 발동하고 취소를 지원한다")
    func snoozeSchedulerFiresAndCancels() async throws {
        final class Box: @unchecked Sendable {
            var firedIDs: [String] = []
        }
        let box = Box()
        let scheduler = SnoozeScheduler { entry in
            box.firedIDs.append(entry.item.id)
        }

        let item1 = NotificationItem(
            id: "snooze-1",
            sourceRecID: 100,
            bundleID: "com.apple.mail",
            appName: "Mail",
            title: "다시 볼 메일",
            subtitle: "",
            body: "10분 뒤 확인",
            deliveredAt: Date(),
            wasPresentedBySystem: true
        )
        let item2 = NotificationItem(
            id: "snooze-2",
            sourceRecID: 101,
            bundleID: "com.apple.mail",
            appName: "Mail",
            title: "취소할 알림",
            subtitle: "",
            body: "",
            deliveredAt: Date(),
            wasPresentedBySystem: true
        )

        _ = scheduler.schedule(item: item1, delaySeconds: 0.12, displayMinutes: 10)
        let entry2 = scheduler.schedule(item: item2, delaySeconds: 0.25, displayMinutes: 10)
        #expect(scheduler.pending().count == 2)

        scheduler.cancel(id: entry2.id)
        #expect(scheduler.pending().count == 1)

        try await Task.sleep(for: .milliseconds(250))
        #expect(box.firedIDs == ["snooze-1"])
        #expect(scheduler.pending().isEmpty)
    }

    @Test("GlowSettings와 앱별 커스텀 색상이 정상 적용되고 이전 설정과 하위 호환된다")
    func glowSettingsAndPerAppCustomColors() throws {
        let glow = GlowSettings(colorHex: "#FF5A5F", borderWidth: 16, intensity: 0.9, duration: 1.2, pulseCount: 2)
        let rgb = glow.rgbComponents
        #expect(abs(rgb.r - 1.0) < 0.01)
        #expect(abs(rgb.g - (90.0 / 255.0)) < 0.01)
        #expect(abs(rgb.b - (95.0 / 255.0)) < 0.01)
        #expect(GlowSettings.hexString(r: rgb.r, g: rgb.g, b: rgb.b) == "#FF5A5F")

        let settings = AppSettings(
            glowSettings: glow,
            appCustomColors: ["com.kakao.KakaoTalkMac": "#FEE500"]
        )
        #expect(settings.effectiveGlowSettings(for: "com.kakao.KakaoTalkMac").colorHex == "#FEE500")
        #expect(settings.effectiveGlowSettings(for: "com.apple.mail").colorHex == "#FF5A5F")

        // Legacy JSON without glowSettings or appCustomColors
        let legacyJSON = #"{"placementMode":"cursor_screen_center","attentionEffect":"all_screens_flash"}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decoded.placementMode == .cursorScreenCenter)
        #expect(decoded.attentionEffect == .allScreensFlash)
        #expect(decoded.glowSettings == GlowSettings())
        #expect(decoded.appCustomColors.isEmpty)
    }

    @Test("SemanticVersion 비교와 GitHub 릴리즈 JSON 파싱이 정확히 동작한다")
    func updateCheckerParsingAndSemVer() throws {
        let v1 = SemanticVersion(string: "v1.2.1")!
        let v2 = SemanticVersion(string: "1.3.0")!
        let v3 = SemanticVersion(string: "v1.3.0-beta.1")!
        #expect(v1 < v2)
        #expect(v2 == v3)

        let json = """
        {
          "tag_name": "v1.3.0",
          "html_url": "https://github.com/alexkme/center-noti/releases/tag/v1.3.0",
          "body": "앱별 알림 색상 커스텀 및 업데이트 확인 추가",
          "assets": [
            {
              "name": "CenterNoti-v1.3.0-macOS-arm64.zip",
              "browser_download_url": "https://github.com/alexkme/center-noti/releases/download/v1.3.0/CenterNoti-v1.3.0-macOS-arm64.zip"
            },
            {
              "name": "CenterNoti-v1.3.0-macOS-arm64.dmg",
              "browser_download_url": "https://github.com/alexkme/center-noti/releases/download/v1.3.0/CenterNoti-v1.3.0-macOS-arm64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!

        let info = try GitHubUpdateChecker.parseReleaseJSON(json)
        #expect(info.tagName == "v1.3.0")
        #expect(info.version == v2)
        #expect(info.downloadURL?.lastPathComponent == "CenterNoti-v1.3.0-macOS-arm64.dmg")
    }

    @Test("ZoomViewportCalculator는 화면 확대 중심과 배율로 현재 보고 있는 뷰포트 좌표를 정확히 계산한다")
    func zoomViewportCalculatorMultiMonitor() {
        let primaryFrame = CGRect(x: 0, y: 0, width: 5120, height: 2160)
        let leftFrame = CGRect(x: -2056, y: 0, width: 2056, height: 1329)

        // Primary 5120x2160 zoomed 1.36x near top-center (CG origin 2429, 795)
        let primaryVP = ZoomViewportCalculator.viewport(
            zoomCenterCG: CGPoint(x: 2429, y: 795),
            zoomScale: 1.357753,
            screenCocoaFrame: primaryFrame,
            primaryScreenHeight: 2160
        )
        #expect(primaryVP != nil)
        #expect(abs((primaryVP?.viewportCocoa.midX ?? 0) - 2429) < 2.0)
        #expect(abs((primaryVP?.viewportCocoa.maxY ?? 0) - 2160) < 2.0)

        // Left screen should return nil when zoom center is on primary screen
        let leftVP = ZoomViewportCalculator.viewport(
            zoomCenterCG: CGPoint(x: 2429, y: 795),
            zoomScale: 1.357753,
            screenCocoaFrame: leftFrame,
            primaryScreenHeight: 2160
        )
        #expect(leftVP == nil)

        // Scale <= 1.0 returns nil
        let notZoomed = ZoomViewportCalculator.viewport(
            zoomCenterCG: CGPoint(x: 2429, y: 795),
            zoomScale: 1.0,
            screenCocoaFrame: primaryFrame,
            primaryScreenHeight: 2160
        )
        #expect(notZoomed == nil)
    }
}
