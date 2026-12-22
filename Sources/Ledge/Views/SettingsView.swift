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

    static let pageWidth: CGFloat = 520

    /// Each page as tall as its content needs, so Help isn't mostly empty and Island scrolls less.
    var pageHeight: CGFloat {
        switch self {
        case .general: 700
        case .island: 660
        case .help: 640
        }
    }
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
        .frame(width: SettingsTab.pageWidth, height: tab.pageHeight)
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
    @AppStorage(Pref.showsMenuBarIcon) private var showsMenuBarIcon = true

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker(tr("语言", "Language"), selection: $settings.language) {
                    Text(tr("跟随系统", "System")).tag(AppLanguage.system)
                    Text("中文").tag(AppLanguage.chinese)
                    Text("English").tag(AppLanguage.english)
                }
                Toggle(tr("登录时启动", "Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in updateLoginItem(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle(isOn: $showsMenuBarIcon) {
                    SettingLabel(tr("在菜单栏显示图标", "Show the menu bar icon"),
                                 tr("隐藏后，右键点刘海，或再次打开 Ledge，就能回到设置",
                                    "When hidden, right-click the notch or open Ledge again to get back to Settings"))
                }
            }

            Section(tr("快捷键", "Shortcut")) {
                LabeledContent(tr("展开 / 收起灵动岛", "Open / close the island")) {
                    HotKeyRecorder()
                }
            }

            Section(tr("权限", "Permissions")) {
                ForEach(Permission.allCases) { PermissionRow(permission: $0) }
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
    @AppStorage(Pref.islandDisplay) private var display = IslandDisplay.automatic
    @AppStorage(Pref.islandHoverToExpand) private var hoverToExpand = true
    @AppStorage(Pref.islandAvoidFullScreen) private var avoidFullScreen = true
    @AppStorage(Pref.islandNowPlaying) private var nowPlaying = true
    @AppStorage(Pref.islandHideNowPlayingInFullScreen) private var hideNowPlayingInFullScreen = false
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
                    Picker(selection: $display) {
                        Text(tr("自动", "Automatic")).tag(IslandDisplay.automatic)
                        Text(tr("主显示器", "Main Display")).tag(IslandDisplay.main)
                        Text(tr("跟随指针", "Follow Pointer")).tag(IslandDisplay.pointer)
                    } label: {
                        SettingLabel(tr("显示在", "Show on"),
                                     tr("没有刘海的屏幕上，把指针移到菜单栏正中即可唤出",
                                        "On a screen without a notch, move the pointer to the middle of the menu bar to call it up"))
                    }
                    Toggle(isOn: $hoverToExpand) {
                        SettingLabel(tr("悬停时展开", "Expand on hover"),
                                     tr("快速划过菜单栏时不会展开", "Passing quickly over the menu bar won't open it"))
                    }
                    Toggle(isOn: $avoidFullScreen) {
                        SettingLabel(tr("全屏时隐藏", "Hide in full screen"),
                                     tr("看视频或全屏工作时让开，音量、亮度提示和快捷键照常",
                                        "Steps aside for videos and full-screen apps. Volume, brightness and the shortcut still work"))
                    }
                    Toggle(isOn: $haptics) {
                        SettingLabel(tr("触控板震动", "Trackpad haptics"),
                                     tr("展开、切歌、音量调到尽头时轻轻一震", "A light tap when it opens, a track changes, or the volume hits its limit"))
                    }
                }
            }

            if enabled {
                Section(tr("音乐", "Music")) {
                    Toggle(tr("正在播放", "Now Playing"), isOn: $nowPlaying)
                    if nowPlaying {
                        NowPlayingHealthRow()
                        Toggle(isOn: Binding(
                            get: { avoidFullScreen || hideNowPlayingInFullScreen },
                            set: { hideNowPlayingInFullScreen = $0 }
                        )) {
                            SettingLabel(tr("全屏时只隐藏音乐", "Hide only the music in full screen"),
                                         avoidFullScreen
                                            ? tr("「全屏时隐藏」已开启，整个岛都会让开", "\"Hide in full screen\" is on, so the whole island steps aside")
                                            : tr("封面、波形、歌词和切歌提示不出现，其他提示照常", "No artwork, waveform, lyrics or track banners; everything else still shows"))
                        }
                        .disabled(avoidFullScreen)
                        Toggle(isOn: $realTimeSpectrum) {
                            SettingLabel(tr("波形跟随音乐", "Waveform follows the music"),
                                         tr("需要「系统录音」权限。关闭时播放预设动画，更省电",
                                            "Needs System Audio Recording access. When off, a preset animation plays, which uses less power"))
                        }
                        if realTimeSpectrum {
                            SpectrumStatusRow()
                        }
                        Toggle(isOn: $lyrics) {
                            SettingLabel(tr("歌词", "Lyrics"),
                                         tr("在刘海下方显示当前这一句。会把歌曲信息发给 LRCLIB 查询歌词",
                                            "Shows the current line below the notch. Looks lyrics up on LRCLIB by song details"))
                        }
                    }
                }

                Section(tr("提示", "Alerts")) {
                    Toggle(isOn: $micMonitor) {
                        SettingLabel(tr("麦克风", "Microphone"),
                                     tr("通话或录音时显示，点一下就静音所有正在使用的麦克风",
                                        "Shows during calls and recordings. Click it to mute every microphone in use"))
                    }
                    Toggle(tr("蓝牙设备与声音输出", "Bluetooth devices & sound output"), isOn: $devices)
                    Toggle(tr("充电与电量", "Charging & battery"), isOn: $battery)
                }

                Section(tr("拖放", "Drag & drop")) {
                    Toggle(isOn: $airDrop) {
                        SettingLabel(tr("暂存区与隔空投送", "Tray & AirDrop"),
                                     tr("把文件、图片或链接拖向刘海：左边暂存，右边隔空投送",
                                        "Drag files, images or links to the notch: left keeps them, right AirDrops them"))
                    }
                }

                Section(tr("音量与亮度", "Volume & brightness")) {
                    Toggle(tr("显示音量与亮度提示", "Show volume & brightness"), isOn: $levels)
                    if levels {
                        LabeledContent(tr("预览", "Preview")) {
                            HUDPreview()
                        }
                        AccessibilityRow()
                        Toggle(tr("音量越高颜色越暖", "Warmer color at higher volume"), isOn: $hudColorful)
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
            Section(tr("手势", "Gestures")) {
                ReferenceRow(example: tr("在刘海上双指上下拉", "Two-finger drag down / up on the notch"),
                             meaning: tr("展开 / 收起", "Open / close"))
                ReferenceRow(example: tr("在刘海上双指左右拖", "Two-finger swipe left / right on the notch"),
                             meaning: tr("上一首 / 下一首", "Previous / next track"))
                ReferenceRow(example: tr("指针轻停在刘海上 · 或点击刘海", "Rest pointer on the notch · or click"),
                             meaning: tr("展开灵动岛", "Open the island"))
                ReferenceRow(example: settings.islandHotKey?.displayString ?? tr("在通用中设置", "Set in General"),
                             meaning: tr("快捷键展开 / 收起", "Shortcut to toggle"))
                ReferenceRow(example: tr("Esc · 空格 · ← →", "Esc · Space · ← →"),
                             meaning: tr("快捷键打开后：收起 · 播放暂停 · 切歌", "After the shortcut: close · play/pause · tracks"))
                ReferenceRow(example: tr("拖动提示里的长条", "Drag the bar in the alert"),
                             meaning: tr("调节音量、亮度", "Adjust volume or brightness"))
            }

            Section(tr("暂存、投送与麦克风", "Tray, AirDrop & microphone")) {
                ReferenceRow(example: tr("拖到刘海左侧松手", "Drop on the left half of the notch"),
                             meaning: tr("暂存，之后拖出或点按复制", "Keep it, then drag out or click to copy"))
                ReferenceRow(example: tr("拖到刘海右侧松手", "Drop on the right half of the notch"),
                             meaning: tr("隔空投送", "AirDrop it"))
                ReferenceRow(example: tr("通话时点击刘海上的麦克风", "Click the microphone during a call"),
                             meaning: tr("静音 / 取消静音所有正在使用的麦克风", "Mute / unmute every microphone in use"))
            }

            Section {
                LabeledContent(tr("第一次使用的引导", "The first-run guide")) {
                    Button(tr("再看一遍…", "Show Again…")) { AppDelegate.shared?.showOnboarding() }
                }
            }

            Section(tr("其他", "Other")) {
                ReferenceRow(example: tr("右键点击刘海", "Right-click the notch"),
                             meaning: tr("播放控制、麦克风静音与设置", "Playback, mic mute & settings"))
                ReferenceRow(example: tr("锁屏状态", "Lock screen"),
                             meaning: tr("只留播放控制，不显示暂存内容", "Playback only; the Tray stays hidden"))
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

/// The volume HUD as the island draws it, following the style options below it. Drag to try it.
private struct HUDPreview: View {
    @AppStorage(Pref.hudShowsValue) private var showsValue = false
    @State private var value = 0.62

    var body: some View {
        let hud = LevelHUD(kind: .volume, value: value)
        HStack(spacing: 6) {
            LevelIcon(hud: hud)
            Text(tr("声音", "Sound"))
                .font(.island(.body, weight: .semibold))
                .foregroundStyle(.ink(.primary))
            Spacer(minLength: 14)
            LevelBar(hud: hud, onChange: { value = $0 })
                .frame(width: showsValue ? 52 : 76)
            if showsValue {
                Text("\(Int((value * 100).rounded()))")
                    .font(.island(.small, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.ink(.secondary))
                    .frame(width: 22, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 236, height: 34)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black))
        .environment(\.colorScheme, .dark)
        .animation(IslandMotion.hover, value: showsValue)
    }
}

/// Says so when Now Playing can't be read at all, so a silent island isn't mistaken for a setting.
private struct NowPlayingHealthRow: View {
    @Environment(NowPlayingService.self) private var media: NowPlayingService?

    var body: some View {
        if media?.isHelperUnavailable == true {
            Label(tr("暂时读不到正在播放的内容：系统组件没能加载。Ledge 会自动重试，重启 Ledge 或更新 macOS 后通常会恢复",
                     "Can't read what's playing right now: a system component didn't load. Ledge keeps retrying; restarting Ledge or updating macOS usually fixes it"),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

/// Whether the real-time spectrum is actually hearing anything, rather than a hint to go check.
private struct SpectrumStatusRow: View {
    @Environment(AudioSpectrumTap.self) private var spectrum: AudioSpectrumTap?

    var body: some View {
        LabeledContent {
            if spectrum?.isReceivingRealAudio != true {
                Button(tr("打开系统录音设置…", "Audio Recording Settings…"), action: Permission.systemAudio.openSettings)
            }
        } label: {
            Group {
                if spectrum?.isReceivingRealAudio == true {
                    Label(tr("正在接收系统音频", "Receiving system audio"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else if spectrum?.isRunning == true {
                    Text(tr("还没收到音频。播放时波形若不随节奏跳动，请在「隐私与安全性 › 录屏与系统录音」中允许 Ledge",
                            "No audio yet. If the bars don't follow the beat while music plays, allow Ledge in Privacy & Security › Screen & System Audio Recording"))
                        .foregroundStyle(.secondary)
                } else {
                    Text(tr("播放音乐时开始工作", "Starts when music plays"))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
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
            if let release = updater.availableRelease, !release.notes.isEmpty {
                DisclosureGroup(tr("\(release.version) 更新内容", "What's new in \(release.version)")) {
                    ScrollView {
                        Text(ReleaseNotes.attributed(release.notes))
                            .font(.callout)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                }
            }
            LabeledContent {
                HStack(spacing: 8) {
                    if let release = updater.availableRelease {
                        Link(tr("在网页查看", "Open on GitHub"), destination: release.pageURL)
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
            VStack(alignment: .leading, spacing: 2) {
                Label(tr("已是最新版本", "You're up to date"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                if let checked = updater.lastChecked {
                    Text(tr("上次检查：", "Last checked: ") + checked.formatted(.relative(presentation: .named).locale(AppSettings.shared.locale)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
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

/// GitHub release notes are Markdown; headings and bullets read fine as plain lines once their
/// markers are tidied, and inline styling (bold, code, links) is kept.
enum ReleaseNotes {
    static func attributed(_ markdown: String) -> AttributedString {
        let lines = markdown.components(separatedBy: .newlines).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let heading = trimmed.firstMatch(of: /^#{1,6}\s+(.+)$/) { return "**\(heading.1)**" }
            if let bullet = trimmed.firstMatch(of: /^[-*]\s+(.+)$/) { return "•  \(bullet.1)" }
            return line
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: lines.joined(separator: "\n"), options: options)) ?? AttributedString(markdown)
    }
}
