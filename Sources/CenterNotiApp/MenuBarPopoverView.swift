import SwiftUI
import AppKit
import CenterNotiCore

struct MenuBarPopoverView: View {
    @ObservedObject var viewModel: AppViewModel
    let onQuit: () -> Void

    private static let fireTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "HH:mm"
        return f
    }()

    private var customGlowColorBinding: Binding<Color> {
        Binding<Color>(
            get: { colorFromHex(viewModel.settings.glowSettings.colorHex) },
            set: { newColor in
                viewModel.settings.glowSettings.colorHex = hexFromColor(newColor)
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding<Bool>(
            get: { viewModel.launchAtLoginStatus == .enabled || viewModel.launchAtLoginStatus == .requiresApproval },
            set: { viewModel.setLaunchAtLogin($0) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if !viewModel.watcherStatus.isReady {
                permissionBanner
                Divider()
            }

            if viewModel.showingSettings {
                settingsView
            } else {
                archiveView
            }
        }
        .frame(width: 420, height: 560)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(viewModel.watcherStatus.isReady ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text("CenterNoti")
                    .font(.system(size: 14, weight: .bold))
                Text(viewModel.watcherStatus.isReady ? "감시 중" : "권한 필요")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if case .updateAvailable(let info) = viewModel.updateState {
                Button {
                    viewModel.showingSettings = true
                } label: {
                    Text("v\(info.version.displayString)")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.22))
                        .foregroundStyle(.green)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("새 버전 v\(info.version.displayString) 업데이트 가능")
            }

            Spacer()

            Button {
                viewModel.sendTestNotification()
            } label: {
                Label("테스트", systemImage: "bell.badge.waveform")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("현재 마우스 위치에 테스트 노티바와 화면 시선 효과를 띄웁니다")

            Button {
                viewModel.showingSettings.toggle()
                if viewModel.showingSettings {
                    viewModel.refreshLaunchAtLoginStatus()
                }
            } label: {
                Image(systemName: viewModel.showingSettings ? "tray.full" : "gearshape")
                    .font(.system(size: 13))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(viewModel.showingSettings ? "보관함 보기" : "설정 열기")

            Button(action: onQuit) {
                Image(systemName: "power")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("CenterNoti 종료")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 16))
                VStack(alignment: .leading, spacing: 3) {
                    Text("전체 디스크 접근 권한이 필요합니다")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("macOS 알림 DB(usernoted)를 읽으려면 설정에서 CenterNoti를 허용해 주세요.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button("권한 설정 열기") {
                    viewModel.openFullDiskAccessSettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("다시 확인") {
                    viewModel.recheckPermissions()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08))
    }

    private var snoozedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.orange)
                    .font(.system(size: 11.5))
                Text("다시 알림 예약됨 (\(viewModel.snoozedItems.count))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange)
            }

            ForEach(viewModel.snoozedItems) { entry in
                HStack(spacing: 8) {
                    Text(Self.fireTimeFormatter.string(from: entry.fireAt))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.orange)
                    Text("\(entry.item.appName) · \(entry.item.primaryHeadline)")
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        viewModel.cancelSnooze(id: entry.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .help("다시 알림 취소")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.04))
    }

    private var archiveView: some View {
        VStack(spacing: 0) {
            if !viewModel.snoozedItems.isEmpty {
                snoozedSection
                Divider()
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                    TextField("알림 검색 (앱, 제목, 내용)", text: $viewModel.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .onChange(of: viewModel.searchQuery) { _, _ in
                            viewModel.reloadArchive()
                        }
                    if !viewModel.searchQuery.isEmpty {
                        Button {
                            viewModel.searchQuery = ""
                            viewModel.reloadArchive()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                Button("모두 읽음") {
                    viewModel.markAllRead()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))

                Button("비우기") {
                    viewModel.clearAll()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))
                .foregroundStyle(.red)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if !viewModel.distinctApps.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(title: "전체", bundleID: nil)
                        ForEach(viewModel.distinctApps, id: \.bundleID) { app in
                            filterChip(title: app.appName, bundleID: app.bundleID)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            }

            Divider()

            if viewModel.notifications.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "bell.slash")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)
                    Text("보관된 알림이 없습니다")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("상단의 '테스트' 버튼으로 노티바와 시선 효과를 바로 확인해 보세요.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.notifications) { item in
                            NotificationArchiveRow(
                                item: item,
                                customColorHex: viewModel.settings.customColorHex(for: item.bundleID),
                                onOpen: { viewModel.activateNotification(item) },
                                onCopy: { viewModel.copyNotification(item) },
                                onDelete: { viewModel.deleteNotification(item) },
                                onSetColor: { hex in
                                    viewModel.setCustomColor(hex, for: item.bundleID)
                                },
                                onPreviewColor: {
                                    viewModel.previewGlowEffect(for: item.bundleID)
                                }
                            )
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    private func filterChip(title: String, bundleID: String?) -> some View {
        let isSelected = viewModel.selectedBundleID == bundleID
        let dotHex = bundleID.flatMap { viewModel.settings.customColorHex(for: $0) }
        return Button {
            viewModel.selectedBundleID = bundleID
            viewModel.reloadArchive()
        } label: {
            HStack(spacing: 4) {
                if let dotHex {
                    Circle()
                        .fill(colorFromHex(dotHex))
                        .frame(width: 7, height: 7)
                }
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06))
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("일반 및 시작 실행") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Mac 로그인 시 자동 실행", isOn: launchAtLoginBinding)

                        HStack(spacing: 8) {
                            switch viewModel.launchAtLoginStatus {
                            case .enabled:
                                Label("자동 실행 활성화됨", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.green)
                            case .requiresApproval:
                                Label("시스템 설정에서 승인 필요", systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                            case .disabled:
                                Text("Mac 시작 시 자동으로 실행하지 않습니다.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("로그인 항목 설정") {
                                viewModel.openLoginItemsSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if let err = viewModel.launchAtLoginError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(6)
                }

                GroupBox("버전 및 업데이트 (GitHub)") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("현재 버전: v\(viewModel.currentVersionString)")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Button {
                                Task { await viewModel.checkForUpdates(silentIfFailed: false) }
                            } label: {
                                if case .checking = viewModel.updateState {
                                    Text("확인 중...")
                                } else {
                                    Text("지금 확인")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(viewModel.updateState == .checking)
                        }

                        switch viewModel.updateState {
                        case .idle:
                            Text("GitHub Releases에서 최신 버전을 확인합니다.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        case .checking:
                            Text("최신 릴리즈를 조회하고 있습니다...")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        case .upToDate(let latest):
                            Label("최신 버전입니다 (v\(latest))", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.green)
                        case .updateAvailable(let info):
                            VStack(alignment: .leading, spacing: 6) {
                                Label("새 버전 \(info.tagName)이 있습니다!", systemImage: "arrow.down.circle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.green)
                                HStack(spacing: 8) {
                                    Button("최신 DMG 다운로드") {
                                        viewModel.downloadReleaseZip(info)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)

                                    Button("릴리즈 노트 열기") {
                                        viewModel.openReleasePage(info)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        case .failed(let msg):
                            HStack {
                                Text(msg)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                                Spacer()
                                Button("GitHub 열기") {
                                    viewModel.openGitHubRepository()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("노티바 표시 및 알림음") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("노티바 위치", selection: $viewModel.settings.placementMode) {
                            ForEach(PlacementMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }

                        Toggle("화면 확대(Zoom) 영역에 자동 연동", isOn: $viewModel.settings.followScreenZoom)
                        Text("macOS 화면 확대 중일 때 보고 있는 확대 영역 중앙과 테두리에 맞춰 노티바·글로우를 표시합니다.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        Picker("알림음", selection: $viewModel.settings.soundOption) {
                            ForEach(NotificationSoundOption.allCases) { sound in
                                Text(sound.displayName).tag(sound)
                            }
                        }

                        HStack {
                            Text("표시 유지 시간")
                            Spacer()
                            Text(String(format: "%.1f초", viewModel.settings.displayDuration))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.settings.displayDuration, in: 2.0...10.0, step: 0.5)

                        Stepper(
                            "최대 동시 노티바: \(viewModel.settings.maxVisibleBanners)개",
                            value: $viewModel.settings.maxVisibleBanners,
                            in: 1...4
                        )
                    }
                    .padding(6)
                }

                GroupBox("시선 유도(글로우·플래시) 기본 설정") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("효과 방식", selection: $viewModel.settings.attentionEffect) {
                            ForEach(AttentionEffectMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }

                        if viewModel.settings.attentionEffect != .none {
                            HStack(spacing: 6) {
                                Text("기본 색상")
                                Spacer()
                                ForEach(GlowColorPreset.all) { preset in
                                    let selected = viewModel.settings.glowSettings.colorHex.uppercased() == preset.hex.uppercased()
                                    Button {
                                        viewModel.settings.glowSettings.colorHex = preset.hex
                                    } label: {
                                        Circle()
                                            .fill(colorFromHex(preset.hex))
                                            .frame(width: 17, height: 17)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(selected ? Color.primary : Color.primary.opacity(0.25), lineWidth: selected ? 2.2 : 0.8)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help(preset.name)
                                }
                                ColorPicker("", selection: customGlowColorBinding, supportsOpacity: false)
                                    .labelsHidden()
                                    .frame(width: 24, height: 20)
                            }

                            if viewModel.settings.attentionEffect != .allScreensFlash {
                                HStack {
                                    Text("테두리 두께")
                                    Spacer()
                                    Text("\(Int(viewModel.settings.glowSettings.borderWidth))pt")
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $viewModel.settings.glowSettings.borderWidth, in: 4...28, step: 1)
                            }

                            HStack {
                                Text("밝기 / 강도")
                                Spacer()
                                Text("\(Int(viewModel.settings.glowSettings.intensity * 100))%")
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $viewModel.settings.glowSettings.intensity, in: 0.2...1.0, step: 0.05)

                            HStack {
                                Text("지속 시간")
                                Spacer()
                                Text(String(format: "%.1f초", viewModel.settings.glowSettings.duration))
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $viewModel.settings.glowSettings.duration, in: 0.3...2.0, step: 0.1)

                            HStack {
                                Text("반복(펄스) 횟수")
                                Spacer()
                                Picker("", selection: $viewModel.settings.glowSettings.pulseCount) {
                                    Text("1회").tag(1)
                                    Text("2회").tag(2)
                                    Text("3회").tag(3)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 150)
                            }

                            HStack {
                                Spacer()
                                Button {
                                    viewModel.previewGlowEffect()
                                } label: {
                                    Label("글로우 미리보기", systemImage: "sparkles")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("앱별 커스텀 색상 관리 (\(viewModel.customColorEntries.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        if viewModel.customColorEntries.isEmpty {
                            Text("아직 커스텀 색상이 지정된 앱이 없습니다. 보관함의 알림 행에 마우스를 올려 팔레트 버튼으로 설정하거나 아래에서 앱을 추가하세요.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            ForEach(viewModel.customColorEntries, id: \.bundleID) { entry in
                                HStack(spacing: 8) {
                                    Image(nsImage: AppIconResolver.shared.appIcon(for: entry.bundleID))
                                        .resizable()
                                        .frame(width: 22, height: 22)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                                    Text(entry.appName)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)

                                    Spacer()

                                    ColorPicker(
                                        "",
                                        selection: Binding<Color>(
                                            get: { colorFromHex(entry.hex) },
                                            set: { newColor in
                                                viewModel.setCustomColor(hexFromColor(newColor), for: entry.bundleID)
                                            }
                                        ),
                                        supportsOpacity: false
                                    )
                                    .labelsHidden()
                                    .frame(width: 26, height: 20)

                                    Button {
                                        viewModel.previewGlowEffect(for: entry.bundleID)
                                    } label: {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 11))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help("이 앱 색상으로 글로우 미리보기")

                                    Button {
                                        viewModel.setCustomColor(nil, for: entry.bundleID)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("커스텀 색상 해제")
                                }
                            }
                        }

                        if !viewModel.uncoloredDistinctApps.isEmpty {
                            HStack {
                                Spacer()
                                Menu {
                                    ForEach(viewModel.uncoloredDistinctApps, id: \.bundleID) { app in
                                        Button(app.appName) {
                                            viewModel.setCustomColor("#FEE500", for: app.bundleID)
                                        }
                                    }
                                } label: {
                                    Label("앱 추가", systemImage: "plus.circle")
                                        .font(.system(size: 11.5))
                                }
                                .menuStyle(.borderedButton)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("드래그 제스처 및 다시 알림") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("왼쪽 드래그: 밀어내기 · 오른쪽 드래그: \(viewModel.settings.snoozeMinutes)분 뒤 다시 알림")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)

                        Stepper(
                            "다시 알림 시간: \(viewModel.settings.snoozeMinutes)분 뒤",
                            value: $viewModel.settings.snoozeMinutes,
                            in: 1...60
                        )

                        HStack(spacing: 6) {
                            ForEach([1, 3, 5, 10, 15, 30], id: \.self) { mins in
                                let selected = viewModel.settings.snoozeMinutes == mins
                                Button("\(mins)분") {
                                    viewModel.settings.snoozeMinutes = mins
                                }
                                .buttonStyle(.bordered)
                                .tint(selected ? .orange : .secondary)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("기존 맥 알림 대체 및 수집") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("방해금지(숨김) 상태 알림도 수집·표시", isOn: $viewModel.settings.includeSuppressedNotifications)
                        Text("맥의 집중 모드에서 '모든 기기에서 공유'를 끄고 방해금지를 켜두면 기존 우측 배너 없이 CenterNoti로만 알림을 받을 수 있습니다.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button("집중 모드 설정 열기") {
                                viewModel.openFocusSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("전체 디스크 접근 권한") {
                                viewModel.openFullDiskAccessSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                }

                if !viewModel.distinctApps.isEmpty {
                    GroupBox("수집 제외 앱") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(viewModel.distinctApps, id: \.bundleID) { app in
                                let excluded = viewModel.settings.excludedBundleIDs.contains(app.bundleID)
                                Toggle(app.appName, isOn: Binding(
                                    get: { excluded },
                                    set: { _ in viewModel.toggleExcluded(bundleID: app.bundleID) }
                                ))
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .padding(12)
        }
    }
}

private struct NotificationArchiveRow: View {
    let item: NotificationItem
    let customColorHex: String?
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void
    let onSetColor: (String?) -> Void
    let onPreviewColor: () -> Void

    @State private var isHovering = false
    @State private var showingColorPopover = false

    private static let timeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.unitsStyle = .abbreviated
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if let hex = customColorHex {
                Capsule()
                    .fill(colorFromHex(hex))
                    .frame(width: 3.5)
                    .padding(.vertical, 2)
            }

            Image(nsImage: AppIconResolver.shared.appIcon(for: item.bundleID))
                .resizable()
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if !item.isRead {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                    }
                    Text(item.appName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(customColorHex.map { colorFromHex($0) } ?? .secondary)
                    Spacer()
                    Text(Self.timeFormatter.localizedString(for: item.deliveredAt, relativeTo: Date()))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }

                Text(item.primaryHeadline)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)

                if !item.displayBody.isEmpty {
                    Text(item.displayBody)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isHovering ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .trailing) {
            HStack(spacing: 6) {
                Button {
                    showingColorPopover.toggle()
                } label: {
                    if let hex = customColorHex {
                        Circle()
                            .fill(colorFromHex(hex))
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.4), lineWidth: 0.8))
                    } else {
                        Image(systemName: "paintpalette")
                            .font(.system(size: 11))
                    }
                }
                .buttonStyle(.borderless)
                .help("\(item.appName) 알림 색상 커스텀")
                .popover(isPresented: $showingColorPopover, arrowEdge: .trailing) {
                    AppColorPickerPopover(
                        appName: item.appName,
                        currentHex: customColorHex,
                        onSelectHex: { hex in
                            onSetColor(hex)
                        },
                        onPreview: onPreviewColor
                    )
                }

                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("내용 복사")

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .help("삭제")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.92))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            .padding(.trailing, 8)
            .opacity(isHovering || showingColorPopover ? 1.0 : 0.0)
            .allowsHitTesting(isHovering || showingColorPopover)
            .animation(.easeOut(duration: 0.12), value: isHovering)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            onOpen()
        }
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

private struct AppColorPickerPopover: View {
    let appName: String
    let currentHex: String?
    let onSelectHex: (String?) -> Void
    let onPreview: () -> Void

    private var pickerBinding: Binding<Color> {
        Binding<Color>(
            get: { colorFromHex(currentHex ?? "#40A6FF") },
            set: { newColor in
                onSelectHex(hexFromColor(newColor))
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(appName) 알림 색상")
                .font(.system(size: 12.5, weight: .bold))

            HStack(spacing: 7) {
                ForEach(GlowColorPreset.all) { preset in
                    let selected = currentHex?.uppercased() == preset.hex.uppercased()
                    Button {
                        onSelectHex(preset.hex)
                    } label: {
                        Circle()
                            .fill(colorFromHex(preset.hex))
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle()
                                    .strokeBorder(selected ? Color.primary : Color.primary.opacity(0.25), lineWidth: selected ? 2.2 : 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                }
            }

            HStack(spacing: 8) {
                ColorPicker("직접 선택", selection: pickerBinding, supportsOpacity: false)
                    .font(.system(size: 11.5))
                Spacer()
                Button {
                    onPreview()
                } label: {
                    Label("미리보기", systemImage: "sparkles")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if currentHex != nil {
                Button("기본 색상으로 복원") {
                    onSelectHex(nil)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundStyle(.red)
            }
        }
        .padding(12)
        .frame(width: 245)
    }
}

private func colorFromHex(_ hex: String) -> Color {
    let rgb = GlowSettings.rgb(fromHex: hex)
    return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
}

private func hexFromColor(_ color: Color) -> String {
    let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
    return GlowSettings.hexString(
        r: Double(nsColor.redComponent),
        g: Double(nsColor.greenComponent),
        b: Double(nsColor.blueComponent)
    )
}
