import ServiceManagement
import SwiftUI

/// Settings, streamlined to three calm pages: General, Island, and Help.
enum SettingsTab: Int, CaseIterable {
    case general, island, help

    var title: String {
        switch self {
        case .general: tr("通用", "General")
        case .island: tr("灵动岛", "Island")
        case .help: tr("帮助", "Help")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .island: "rectangle.topthird.inset.filled"
        case .help: "questionmark.circle"
        }
    }

    static let pageSize = CGSize(width: 520, height: 580)
}

struct SettingsPane: View {
    let tab: SettingsTab

    var body: some View {
        Group {
            switch tab {
            case .general: GeneralPane()
            case .island: IslandPane()
            case .help: HelpPane()
            }
        }
        .formStyle(.grouped)
        .scrollIndicators(.automatic)
        .frame(width: SettingsTab.pageSize.width, height: SettingsTab.pageSize.height)
    }
}

struct SettingLabel: View {
    let title: String
    let subtitle: String

    init(_ title: String, _ subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - General

private struct GeneralPane: View {
    @Environment(AppSettings.self) private var settings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker(tr("语言", "Language"), selection: $settings.language) {
                    Text(tr("跟随系统", "System")).tag(AppLanguage.system)
                    Text("中文").tag(AppLanguage.chinese)
                    Text("English").tag(AppLanguage.english)
                }
            }

            Section(tr("启动", "Launch")) {
                Toggle(tr("登录时启动", "Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in updateLoginItem(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section(tr("快捷键", "Shortcut")) {
                LabeledContent(tr("展开 / 收起灵动岛", "Open / close the island")) {
                    HotKeyRecorder()
                }
            }

            UpdateSection()
        }
    }

    private func updateLoginItem(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = tr("无法更新登录项：", "Couldn't update the login item: ") + error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Notch island

private struct IslandPane: View {
    @AppStorage(Pref.islandEnabled) private var enabled = true
    @AppStorage(Pref.islandHoverToExpand) private var hoverToExpand = true
    @AppStorage(Pref.islandAvoidFullScreen) private var avoidFullScreen = true
    @AppStorage(Pref.islandNowPlaying) private var nowPlaying = true
    @AppStorage(Pref.islandRealTimeSpectrum) private var realTimeSpectrum = false
    @AppStorage(Pref.islandLyrics) private var lyrics = false
    @AppStorage(Pref.islandMicMonitor) private var micMonitor = true
    @AppStorage(Pref.islandLevels) private var levels = true
    @AppStorage(Pref.islandDevices) private var devices = true
    @AppStorage(Pref.islandBattery) private var battery = true
    @AppStorage(Pref.islandHaptics) private var haptics = true
    @AppStorage(Pref.islandAirDrop) private var airDrop = true
    @AppStorage(Pref.hudColorful) private var hudColorful = false
    @AppStorage(Pref.hudShowsValue) private var hudShowsValue = false
    @AppStorage(Pref.hudDuration) private var hudDuration = 1.6

    var body: some View {
        Form {
            Section {
                Toggle(tr("在刘海处显示灵动岛", "Show the island at the notch"), isOn: $enabled)
                if enabled {
                    Toggle(isOn: $hoverToExpand) {
                        SettingLabel(tr("悬停时展开", "Expand on hover"),
                                     tr("指针减速停在刘海上时展开，快速划过时不误触",
                                        "Opens when the pointer slows over the notch; fast passes are ignored"))
                    }
                    Toggle(isOn: $avoidFullScreen) {
                        SettingLabel(tr("全屏应用与视频自动避让", "Auto-hide in full-screen apps & videos"),
                                     tr("看电影或全屏工作时隐藏常驻态与悬停展开，仅保留音量/亮度提示与快捷键",
                                        "Hides live wings and hover expansion in full-screen spaces while keeping HUDs & shortcuts"))
                    }
                    Toggle(isOn: $haptics) {
                        SettingLabel(tr("轻微触控板反馈", "Subtle haptic feedback"),
                                     tr("在手势越过阈值、边界回弹、按钮点按时提供克制的触感",
                                        "Gentle tactile ticks on gesture thresholds, edge bounds, and controls"))
                    }
                }
            }

            if enabled {
                Section(tr("媒体与歌词", "Media & lyrics")) {
                    Toggle(tr("正在播放", "Now Playing"), isOn: $nowPlaying)
                    if nowPlaying {
                        Toggle(isOn: $realTimeSpectrum) {
                            SettingLabel(tr("真实音频实时律动（FFT）", "Real-time audio spectrum (FFT)"),
                                         tr("使用系统音频捕获让频谱随真实节拍跳动（需在隐私设置允许「系统音频录制」；关闭则零 CPU 省电运行）",
                                            "Drives equalizer bars from real system audio (requires System Audio Recording access; off uses 0%-CPU keyframes)"))
                        }
                        if realTimeSpectrum {
                            LabeledContent {
                                Button(tr("打开系统音频权限…", "Audio Recording Settings…")) {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            } label: {
                                Text(tr("若无声音变化，请在「隐私与安全性 › 录屏与系统录音」中允许 Ledge",
                                        "If bars don't react to audio, allow Ledge in Privacy › Screen & System Audio Recording"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $lyrics) {
                            SettingLabel(tr("单行实时歌词", "Single-line live lyrics"),
                                         tr("播放有同步歌词的歌曲时，在刘海下沿克制地展示当前一句歌词（通过 LRCLIB 获取）",
                                            "Shows a restrained synced lyric line tucked beneath the notch when available via LRCLIB"))
                        }
                    }
                }

                Section(tr("系统状态与隐私", "System status & privacy")) {
                    Toggle(isOn: $micMonitor) {
                        SettingLabel(tr("会议麦克风指示与一键静音", "Microphone indicator & one-click mute"),
                                     tr("通话或录音时在刘海显示橙色麦克风，点一下即可全局硬件静音",
                                        "Shows an orange mic indicator during calls; click to hardware-mute globally"))
                    }
                    Toggle(tr("蓝牙设备与音频输出", "Bluetooth devices & audio output"), isOn: $devices)
                    Toggle(tr("充电与电量", "Charging & battery"), isOn: $battery)
                }

                Section {
                    Toggle(isOn: $airDrop) {
                        SettingLabel(tr("刘海暂存区与隔空投送", "Notch Micro-Tray & AirDrop"),
                                     tr("拖文件、图片或链接向刘海靠近时展开双落点：左侧松手暂存（随时拖出到其他 App），右侧松手立刻隔空投送。",
                                        "Drag files, images or links toward the notch for dual targets: drop left to stash in Tray, or right to AirDrop."))
                    }
                } header: {
                    Text(tr("暂存与隔空投送", "Tray & AirDrop"))
                }

                Section(tr("音量与亮度", "Volume & brightness")) {
                    Toggle(tr("显示音量与亮度提示", "Show volume & brightness"), isOn: $levels)
                    if levels {
                        AccessibilityRow()
                        Picker(tr("进度条样式", "Bar style"), selection: $hudColorful) {
                            Text(tr("纯净单色（推荐）", "Clean monochrome (Recommended)")).tag(false)
                            Text(tr("随音量变色", "Color by level")).tag(true)
                        }
                        Toggle(tr("显示百分比", "Show percentage"), isOn: $hudShowsValue)
                        Picker(tr("停留时间", "Stays for"), selection: $hudDuration) {
                            Text(tr("短", "Short")).tag(1.0)
                            Text(tr("标准", "Standard")).tag(1.6)
                            Text(tr("长", "Long")).tag(2.6)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Help

private struct HelpPane: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Form {
            Section(tr("跟手交互与手势", "Direct gestures & controls")) {
                ReferenceRow(example: tr("在刘海上双指上下拉", "Two-finger drag down / up on the notch"),
                             meaning: tr("实时跟手展开 / 收起", "Interactive morph open / close"))
                ReferenceRow(example: tr("在刘海上双指左右拖", "Two-finger swipe left / right on the notch"),
                             meaning: tr("跟手切上一首 / 下一首", "Interactive previous / next track"))
                ReferenceRow(example: tr("指针轻停在刘海上 · 或点击刘海", "Rest pointer on the notch · or click"),
                             meaning: tr("展开灵动岛", "Open the island"))
                ReferenceRow(example: settings.islandHotKey?.displayString ?? tr("在通用中设置", "Set in General"),
                             meaning: tr("快捷键展开 / 收起", "Shortcut to toggle"))
                ReferenceRow(example: tr("拖动音量或亮度条", "Drag the volume or brightness bar"),
                             meaning: tr("直接精细调节（边界弹性回弹）", "Adjust directly with rubber-band bounds"))
            }

            Section(tr("暂存区、隔空投送与麦克风", "Tray, AirDrop & Microphone")) {
                ReferenceRow(example: tr("拖到刘海左侧松手", "Drop on the left half of the notch"),
                             meaning: tr("暂存文件/图片/链接（展开可拖出或点按复制）", "Stash in Micro-Tray (drag out or click to copy)"))
                ReferenceRow(example: tr("拖到刘海右侧松手", "Drop on the right half of the notch"),
                             meaning: tr("立刻隔空投送", "AirDrop immediately"))
                ReferenceRow(example: tr("通话时点击刘海橙色麦克风图标", "Click the orange mic icon during a call"),
                             meaning: tr("一键全局硬静音 / 取消静音", "Global hardware mute / unmute"))
            }

            Section(tr("其他", "Other")) {
                ReferenceRow(example: tr("右键点击刘海", "Right-click the notch"),
                             meaning: tr("播放控制、麦克风静音与设置", "Playback, mic mute & settings"))
                ReferenceRow(example: tr("锁屏状态", "Lock screen"),
                             meaning: tr("保留锁头与播放控制，隐藏隐私内容", "Padlock & playback only; private items hidden"))
            }
        }
    }
}

private struct ReferenceRow: View {
    let example: String
    let meaning: String

    var body: some View {
        LabeledContent {
            Text(example)
                .foregroundStyle(.secondary)
                .font(.callout)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(meaning)
        }
    }
}

private struct AccessibilityRow: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.5)) { _ in
            let trusted = Accessibility.isTrusted
            LabeledContent {
                if trusted {
                    Label(tr("已授权", "Allowed"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button(tr("授权辅助功能…", "Allow Accessibility…")) {
                        Accessibility.requestAccess()
                        Accessibility.openSettings()
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("替换系统的音量、亮度提示", "Replace the system volume & brightness HUD"))
                    Text(trusted
                        ? tr("音量、亮度键由 Ledge 处理，系统提示不再出现", "Ledge handles the volume and brightness keys; the system HUD stays hidden")
                        : tr("需要辅助功能权限；授权前系统提示会和灵动岛同时出现", "Needs Accessibility access; until then the system HUD appears as well"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Updates

private struct UpdateSection: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        @Bindable var updater = updater
        Section(tr("更新", "Updates")) {
            LabeledContent(tr("当前版本", "Version"), value: updater.currentVersion)
            Toggle(tr("自动检查更新", "Check for updates automatically"), isOn: $updater.checksAutomatically)
            LabeledContent {
                HStack(spacing: 8) {
                    if let release = updater.availableRelease {
                        Link(tr("更新说明", "Release notes"), destination: release.pageURL)
                        Button(tr("安装 \(release.version) 并重启", "Install \(release.version) and Relaunch")) {
                            Task { await updater.install(release) }
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button(tr("检查更新", "Check Now")) {
                            Task { await updater.check(userInitiated: true) }
                        }
                        .disabled(updater.state == .checking || updater.state == .installing)
                    }
                }
            } label: {
                statusText
            }
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch updater.state {
        case .idle:
            Text(tr("尚未检查", "Not checked yet")).foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(tr("正在检查…", "Checking…"))
            }
        case .upToDate:
            Label(tr("已是最新版本", "You're up to date"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .available(let release):
            Label(tr("发现新版本 \(release.version)", "Version \(release.version) is available"), systemImage: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(tr("正在下载并校验…", "Downloading and verifying…"))
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}
