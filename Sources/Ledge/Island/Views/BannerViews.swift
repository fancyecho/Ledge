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
        case .track: EmptyView()
        }
    }

    @ViewBuilder
    private var dropContent: some View {
        switch banner {
        case .track: TrackBanner(reservesHeroArtwork: reservesHeroArtwork)
        case .level, .device, .power, .route, .airDrop, .tray, .mic: EmptyView()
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
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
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
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                        .contentTransition(.numericText(value: hud.value))
                        .animation(.snappy(duration: 0.2), value: hud.value)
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

    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(muted ? Color.red : Color.orange)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18)
                Text(tr("麦克风", "Microphone"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
        } trailing: {
            Text(muted ? tr("已静音", "Muted") : tr("已开启", "Live"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(muted ? Color.red.opacity(0.9) : Color.orange)
        }
    }
}

private struct TrayWings: View {
    let count: Int

    var body: some View {
        WingsLayout(inset: 14) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 18)
                Text(tr("暂存区", "Tray"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
        } trailing: {
            Text(count > 1 ? tr("已暂存 \(count) 项", "Stashed \(count)") : tr("已暂存", "Stashed"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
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
                    .font(.system(size: 13.5, weight: .medium))
                    .symbolEffect(.bounce.down, value: appeared && connected)
                    .frame(minWidth: 18)
                Text(DeviceSymbol.shortName(device.name))
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            .opacity(connected ? 0.92 : 0.50)
            .help(device.name)
        } trailing: {
            Group {
                if !connected {
                    Text(tr("已断开", "Disconnected"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.48))
                } else if battery.isEmpty {
                    Text(tr("已连接", "Connected"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.green)
                        .transition(.opacity)
                } else {
                    BatteryReadout(battery: battery, caseSymbol: AppleAudioModel.caseSymbol(for: device.symbol))
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
                }
            }
            .animation(.smooth(duration: 0.28), value: battery.isEmpty)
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
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("\(caseLevel)%")
                }
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
        .foregroundStyle(.white.opacity(0.90))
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
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
        } trailing: {
            if let battery {
                Text("\(battery.level)%")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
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
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(minWidth: 18)
                Text(DeviceSymbol.shortName(route.name))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
            .help(route.name)
        } trailing: {
            Text(tr("音频输出", "Output"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.48))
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
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                Text(media.track?.artist ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            EqualizerBars(isPlaying: media.isPlaying, tint: media.accent ?? .white, maxHeight: 17)
        }
    }
}
