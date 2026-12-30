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
            get: {
                let rgb = viewModel.settings.glowSettings.rgbComponents
                return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
            },
            set: { newColor in
                let nsColor = NSColor(newColor).usingColorSpace(.sRGB) ?? NSColor(newColor)
                viewModel.settings.glowSettings.colorHex = GlowSettings.hexString(
                    r: Double(nsColor.redComponent),
                    g: Double(nsColor.greenComponent),
                    b: Double(nsColor.blueComponent)
                )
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
        HStack(spacing: 10) {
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
                                onOpen: { viewModel.activateNotification(item) },
                                onCopy: { viewModel.copyNotification(item) },
                                onDelete: { viewModel.deleteNotification(item) }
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
        return Button {
            viewModel.selectedBundleID = bundleID
            viewModel.reloadArchive()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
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

                GroupBox("노티바 표시 및 알림음") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("노티바 위치", selection: $viewModel.settings.placementMode) {
                            ForEach(PlacementMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }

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

                GroupBox("시선 유도(글로우·플래시) 세부 설정") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("효과 방식", selection: $viewModel.settings.attentionEffect) {
                            ForEach(AttentionEffectMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }

                        if viewModel.settings.attentionEffect != .none {
                            HStack(spacing: 8) {
                                Text("색상")
                                Spacer()
                                ForEach(GlowColorPreset.all) { preset in
                                    let tmp = GlowSettings(colorHex: preset.hex).rgbComponents
                                    let selected = viewModel.settings.glowSettings.colorHex.uppercased() == preset.hex.uppercased()
                                    Button {
                                        viewModel.settings.glowSettings.colorHex = preset.hex
                                    } label: {
                                        Circle()
                                            .fill(Color(red: tmp.r, green: tmp.g, blue: tmp.b))
                                            .frame(width: 18, height: 18)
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
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    private static let timeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.unitsStyle = .abbreviated
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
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
                        .foregroundStyle(.secondary)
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

            if isHovering {
                VStack(spacing: 4) {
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
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isHovering ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            onOpen()
        }
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
