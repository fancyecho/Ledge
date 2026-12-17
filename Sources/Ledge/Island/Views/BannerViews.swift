import SwiftUI

/// A short-lived status banner. System levels/devices/mic/tray stretch sideways at notch height;
/// track changes drop gracefully below the notch while sharing the single Hero Artwork layer.
struct BannerView: View {
    let banner: IslandBanner
    let reservesHeroArtwork: Bool
    @Environment(IslandModel.self) private var model

    var body: some View {
        Group {
            if banner.dropsDown {
                VStack(spacing: 0) {
                    Color.clear.frame(height: model.geometry.notchSize.height)
                    dropContent
                        .frame(height: IslandModel.bannerDrop - 4)
                        .padding(.horizontal, 16)
                    Spacer(minLength: 0)
                }
            } else {
                wingContent
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var wingContent: some View {
        switch banner {
        case .level(let hud): LevelWings(hud: hud)
        case .device(let device, let connected): DeviceWings(device: device, connected: connected)
        case .power(let event): PowerWings(event: event)
        case .route(let route): RouteWings(route: route)
        case .airDrop(let status): AirDropWings(status: status)
        case .tray(let count): TrayWings(count: count)
        case .mic(let muted): MicWings(muted: muted)
        case .update(let version): UpdateWings(version: version)
        case .accessibilityLost: AccessibilityLostWings()
        case .track: EmptyView()
        }
    }

    @ViewBuilder
    private var dropContent: some View {
        switch banner {
        case .track: TrackBanner(reservesHeroArtwork: reservesHeroArtwork)
        case .level, .device, .power, .route, .airDrop, .tray, .mic, .update, .accessibilityLost: EmptyView()
        }
    }
}

// MARK: - Status in the wings

struct LevelWings: View {
    let hud: LevelHUD
    @Environment(IslandModel.self) private var model
    @AppStorage(Pref.hudShowsValue) private var showsValue = false

    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                LevelIcon(hud: hud)
                Text(label)
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
        } trailing: {
            HStack(spacing: 6) {
                LevelBar(
                    hud: hud,
                    onChange: { value in model.levelHandler?(hud.kind, value) },
                    onOverdrag: { excess in model.levelBoundHandler?(excess) }
                )
                .frame(width: showsValue ? 52 : 76)
                if showsValue {
                    Text(hud.isSilent ? "0" : "\(Int((hud.value * 100).rounded()))")
                        .font(.island(.footnote, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.ink(.secondary))
                        .contentTransition(.numericText(value: hud.value))
                        .animation(IslandMotion.swap, value: hud.value)
                        .frame(width: 22, alignment: .trailing)
                }
            }
        }
    }

    private var label: String {
        switch hud.kind {
        case .volume:
            if hud.isSilent { return tr("静音", "Muted") }
            if let route = hud.route, route.isPersonal, !route.name.isEmpty { return DeviceSymbol.shortName(route.name) }
            return tr("声音", "Sound")
        case .brightness:
            return tr("亮度", "Display")
        case .keyboard:
            return tr("键盘", "Keyboard")
        }
    }
}

private struct MicWings: View {
    let muted: Bool
    @Environment(MicrophoneMonitor.self) private var microphone

    var body: some View {
        let count = microphone.deviceNames.count
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
                    .font(.island(.headline, weight: .semibold))
                    .foregroundStyle(muted ? Color.red : Color.orange)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18)
                // Name a headset outright, so it's clear which microphone just went quiet.
                Text(microphone.externalDeviceName.map(DeviceSymbol.shortName) ?? tr("麦克风", "Microphone"))
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
            .help(microphone.deviceNames.joined(separator: "\n"))
        } trailing: {
            Text(muted
                ? (count > 1 ? tr("\(count) 个已静音", "\(count) muted") : tr("已静音", "Muted"))
                : tr("已开启", "Live"))
                .font(.island(.body, weight: .semibold))
                .foregroundStyle(muted ? Color.red.opacity(0.9) : Color.orange)
        }
    }
}

/// Announces a new version once; "View" opens it in Settings, with its notes.
private struct UpdateWings: View {
    let version: String
    @Environment(IslandModel.self) private var model

    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.island(.headline, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)
                Text("v\(version)")
                    .font(.island(.body, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.ink(.primary))
                    .fixedSize()
            }
            .help(tr("Ledge \(version) 已发布", "Ledge \(version) is available"))
        } trailing: {
            Button {
                Haptics.soft()
                model.settingsHandler?(.general)
            } label: {
                Text(tr("查看", "View"))
                    .font(.island(.footnote, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                    .contentShape(.capsule)
            }
            .buttonStyle(PressScaleStyle())
        }
    }
}

/// After an update macOS may forget Ledge's Accessibility access; the volume keys then stop
/// reaching the island without any sign why.
private struct AccessibilityLostWings: View {
    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .frame(width: 18)
                Text(tr("需重新授权", "Re-allow access"))
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
            .help(tr("更新后 macOS 收回了辅助功能权限，音量和亮度键暂时不经过灵动岛",
                     "macOS dropped Accessibility access after the update, so the volume and brightness keys skip the island"))
        } trailing: {
            Button {
                Haptics.soft()
                Permission.accessibility.openSettings()
            } label: {
                Text(tr("去授权", "Allow"))
                    .font(.island(.footnote, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                    .contentShape(.capsule)
            }
            .buttonStyle(PressScaleStyle())
        }
    }
}

private struct TrayWings: View {
    let count: Int

    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.island(.headline, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .frame(width: 18)
                Text(tr("暂存区", "Tray"))
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
        } trailing: {
            Text(count > 1 ? tr("已暂存 \(count) 项", "Stashed \(count)") : tr("已暂存", "Stashed"))
                .font(.island(.body, weight: .semibold))
                .foregroundStyle(.ink(.secondary))
        }
    }
}

private struct DeviceWings: View {
    let device: BluetoothDevice
    let connected: Bool
    @Environment(BluetoothMonitor.self) private var bluetooth
    @State private var appeared = false

    var body: some View {
        let battery = bluetooth.devices.first { $0.id == device.id }?.battery ?? device.battery
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: device.symbol)
                    .font(.island(.headline, weight: .medium))
                    .symbolEffect(.bounce.down, value: appeared && connected)
                    .frame(minWidth: 18)
                Text(DeviceSymbol.shortName(device.name))
                    .font(.island(.body, weight: .semibold))
                    .lineLimit(1)
            }
            .opacity(connected ? 0.92 : 0.50)
            .help(device.name)
        } trailing: {
            Group {
                if !connected {
                    Text(tr("已断开", "Disconnected"))
                        .font(.island(.body, weight: .medium))
                        .foregroundStyle(.ink(.quaternary))
                } else if battery.isEmpty {
                    Text(tr("已连接", "Connected"))
                        .font(.island(.body, weight: .medium))
                        .foregroundStyle(.green)
                        .transition(.opacity)
                } else {
                    BatteryReadout(battery: battery, caseSymbol: AppleAudioModel.caseSymbol(for: device.symbol))
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
                }
            }
            .animation(IslandMotion.swap, value: battery.isEmpty)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(130))
            appeared = true
        }
    }
}

struct BatteryReadout: View {
    let battery: BluetoothBattery
    var caseSymbol = "airpods.chargingcase"

    var body: some View {
        HStack(spacing: 8) {
            if let main = battery.main {
                HStack(spacing: 4) {
                    BatteryRing(level: main, size: 13, lineWidth: 2.3)
                    Text("\(main)%")
                }
            }
            if let caseLevel = battery.caseLevel {
                HStack(spacing: 3) {
                    Image(systemName: caseSymbol)
                        .font(.island(.footnote))
                        .foregroundStyle(.ink(.tertiary))
                    Text("\(caseLevel)%")
                }
            }
        }
        .font(.island(.body, weight: .semibold, design: .rounded).monospacedDigit())
        .foregroundStyle(.ink(.primary))
        .fixedSize()
    }
}

private struct PowerWings: View {
    let event: PowerEvent
    @Environment(PowerMonitor.self) private var power

    var body: some View {
        let battery = power.battery
        WingsLayout(inset: 14) {
            HStack(spacing: 7) {
                if let battery {
                    BatteryGlyph(level: battery.level, isCharging: battery.isPluggedIn && battery.isCharging, tint: tint(battery))
                        .frame(width: 23, height: 11)
                } else {
                    Image(systemName: "leaf.fill").foregroundStyle(.yellow)
                }
                Text(title(battery))
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
        } trailing: {
            if let battery {
                Text("\(battery.level)%")
                    .font(.island(.body, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tint(battery))
            }
        }
    }

    private func tint(_ battery: BatteryState) -> Color {
        if case .lowPowerMode(true) = event { return .yellow }
        return battery.tint
    }

    private func title(_ battery: BatteryState?) -> String {
        switch event {
        case .pluggedIn: battery?.isCharging == true ? tr("充电中", "Charging") : tr("已接电源", "Plugged in")
        case .unplugged: tr("使用电池", "On battery")
        case .low: tr("电量不足", "Low battery")
        case .charged: tr("已充满", "Charged")
        case .lowPowerMode(let on): on ? tr("低电量模式", "Low Power") : tr("低电量模式关闭", "Low Power off")
        }
    }
}

private struct RouteWings: View {
    let route: AudioRoute
    @State private var appeared = false

    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                icon
                    .font(.island(.headline, weight: .medium))
                    .frame(minWidth: 18)
                Text(DeviceSymbol.shortName(route.name))
                    .font(.island(.body, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                    .lineLimit(1)
            }
            .help(route.name)
        } trailing: {
            Text(tr("音频输出", "Output"))
                .font(.island(.body, weight: .medium))
                .foregroundStyle(.ink(.quaternary))
        }
        .task {
            try? await Task.sleep(for: .milliseconds(130))
            appeared = true
        }
    }

    @ViewBuilder
    private var icon: some View {
        if route.symbol.hasPrefix("speaker.wave") {
            Image(systemName: route.symbol)
                .symbolEffect(.variableColor.iterative.dimInactiveLayers.nonReversing, options: .repeat(1), value: appeared)
        } else {
            Image(systemName: route.symbol)
                .symbolEffect(.bounce.down, value: appeared)
        }
    }
}

// MARK: - Dropping below the notch

private struct TrackBanner: View {
    let reservesHeroArtwork: Bool
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        HStack(spacing: 10) {
            if reservesHeroArtwork {
                Color.clear.frame(width: 32, height: 32)
            } else {
                ArtworkView(size: 32, cornerRadius: 8)
            }
            VStack(alignment: .leading, spacing: 1.5) {
                Text(media.track?.title ?? "")
                    .font(.island(.headline, weight: .semibold))
                    .foregroundStyle(.ink(.primary))
                Text(media.track?.artist ?? "")
                    .font(.island(.footnote))
                    .foregroundStyle(.ink(.tertiary))
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            EqualizerBars(isPlaying: media.isPlaying, tint: media.accent ?? .white, maxHeight: 17)
        }
    }
}
