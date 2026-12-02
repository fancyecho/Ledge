import SwiftUI

/// The expanded island: balanced top wings (source or battery + optional mic/tray pills + compact date),
/// a refined two-tier media player with ambient color bleed & optional live lyrics, or the Micro-Tray / utility shelf.
struct ExpandedIslandView: View {
    let reservesHeroArtwork: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media
    @Environment(TrayStore.self) private var tray

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let hasMedia = media.track != nil
            let showingPlayer = hasMedia && model.expandedPage == .main
            ZStack(alignment: .topLeading) {
                // Subtle ambient artwork color bleed: breathes gently behind the pure-black glass.
                if showingPlayer, let accent = media.accent {
                    RadialGradient(
                        colors: [accent.opacity(0.15), accent.opacity(0.04), .clear],
                        center: UnitPoint(x: 0.18, y: 0.42),
                        startRadius: 4,
                        endRadius: 195
                    )
                    .animation(.smooth(duration: 0.65), value: accent)
                    .allowsHitTesting(false)
                }

                VStack(spacing: 0) {
                    Group {
                        if let hud = model.inlineLevel {
                            LevelWings(hud: hud)
                        } else {
                            TopWings(now: now, hasMedia: hasMedia)
                        }
                    }
                    .frame(height: model.geometry.notchSize.height)

                    Group {
                        if showingPlayer {
                            WidePlayer(reservesHeroArtwork: reservesHeroArtwork)
                                .padding(.top, 10)
                        } else if model.isLocked {
                            NothingPlaying()
                                .padding(.top, 16)
                        } else if !tray.isEmpty {
                            TrayShelfView()
                                .padding(.top, 8)
                        } else {
                            QuickShelf()
                                .padding(.top, 10)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 13)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .foregroundStyle(.white)
    }
}

/// The open island on the lock screen with nothing playing.
private struct NothingPlaying: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.38))
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("没有正在播放的内容", "Nothing playing"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.78))
                Text(tr("在任意 App 中播放即可在此控制", "Play media in any app to control it here"))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Beside the notch: source app (or Mac battery) + live mic toggle on the left; optional tray toggle + compact date on the right.
private struct TopWings: View {
    let now: Date
    let hasMedia: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media
    @Environment(PowerMonitor.self) private var power
    @Environment(MicrophoneMonitor.self) private var microphone
    @Environment(TrayStore.self) private var tray
    @Environment(AppSettings.self) private var settings

    var body: some View {
        WingsLayout(inset: 16) {
            leading
        } trailing: {
            trailing
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(.white.opacity(0.62))
    }

    @ViewBuilder
    private var leading: some View {
        HStack(spacing: 6) {
            if hasMedia, let icon = media.sourceIcon {
                HStack(spacing: 5) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 14, height: 14)
                    Text(media.sourceName ?? "")
                        .lineLimit(1)
                }
            } else if let battery = power.battery {
                HStack(spacing: 5) {
                    BatteryGlyph(level: battery.level, isCharging: battery.isPluggedIn && battery.isCharging, tint: battery.tint)
                        .frame(width: 21, height: 10)
                    Text("\(battery.level)%")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            if microphone.isActive && !model.isLocked {
                MicStatusButton(isMuted: microphone.isMuted, compact: true) {
                    model.micToggleHandler?()
                }
            }
        }
    }

    private var trailing: some View {
        HStack(alignment: .center, spacing: 8) {
            if hasMedia && !tray.isEmpty && !model.isLocked {
                Button {
                    Haptics.soft()
                    withAnimation(IslandController.open) {
                        model.expandedPage = model.expandedPage == .main ? .tray : .main
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: model.expandedPage == .tray ? "music.note" : "tray.full.fill")
                            .font(.system(size: 10, weight: .semibold))
                        if model.expandedPage == .main {
                            Text("\(tray.items.count)")
                                .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                        }
                    }
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(model.expandedPage == .tray ? 0.18 : 0.10)))
                    .contentShape(.capsule)
                }
                .buttonStyle(PressScaleStyle())
                .help(model.expandedPage == .tray ? tr("返回播放器", "Back to player") : tr("查看暂存区（\(tray.items.count) 项）", "Show Tray (\(tray.items.count))"))
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(settings.weekdayLabel(for: now))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(red: 1, green: 0.42, blue: 0.38))
                Text("\(settings.dayNumber(for: now))")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.90))
            }
            .fixedSize()
        }
    }
}

// MARK: - Now Playing

/// Roomy two-tier player: top-aligned 56×56 artwork slot (pixel-locked to `HeroArtworkLayer`),
/// full-width title/artist over transport controls + equalizer + output switcher, plus progress bar.
private struct WidePlayer: View {
    let reservesHeroArtwork: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        VStack(spacing: model.showsLiveLyrics ? 8 : 11) {
            HStack(alignment: .top, spacing: 14) {
                // Exact 56×56 top-aligned slot matching HeroArtworkLayer at (shoulder + 18, notchH + 10).
                if reservesHeroArtwork {
                    Color.clear.frame(width: 56, height: 56)
                } else {
                    Button {
                        Haptics.soft()
                        media.openSourceApp()
                    } label: {
                        ArtworkView(size: 56, cornerRadius: 12)
                    }
                    .buttonStyle(PressScaleStyle())
                }

                VStack(alignment: .leading, spacing: 5) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        MarqueeText(text: media.track?.title ?? "", font: .system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                        Text(media.track?.artist ?? "")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    .offset(x: model.mediaNudge * 10)

                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            IslandButton(symbol: "backward.fill", size: 12, label: tr("上一首", "Previous")) { media.send(.previous) }
                            IslandButton(
                                symbol: media.isPlaying ? "pause.fill" : "play.fill",
                                size: 16,
                                label: media.isPlaying ? tr("暂停", "Pause") : tr("播放", "Play")
                            ) { media.send(.toggle) }
                            IslandButton(symbol: "forward.fill", size: 12, label: tr("下一首", "Next")) { media.send(.next) }
                        }
                        Spacer(minLength: 8)
                        EqualizerBars(isPlaying: media.isPlaying, tint: media.accent ?? .white, maxHeight: 14)
                            .padding(.trailing, 8)
                        OutputPicker()
                    }
                }
            }

            if model.showsLiveLyrics {
                CompactLyricLine()
                    .frame(height: 15)
            }

            TimedProgress()
        }
    }
}

/// Compact output device picker button; clicking opens a native menu of all CoreAudio outputs.
struct OutputPicker: View {
    @Environment(SystemVolume.self) private var volume
    @Environment(BluetoothMonitor.self) private var bluetooth
    @State private var hovering = false

    var body: some View {
        Menu {
            Section(tr("输出到", "Play On")) {
                ForEach(volume.outputs) { output in
                    Toggle(isOn: Binding(get: { output.id == volume.outputID }, set: { _ in
                        Haptics.soft()
                        volume.selectOutput(output.id)
                    })) {
                        Label(output.route.name, systemImage: bluetooth.refine(output.route).symbol)
                    }
                }
            }
        } label: {
            Image(systemName: bluetooth.refine(volume.route).symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(hovering ? 0.95 : 0.58))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24, height: 22)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.13 : 0)))
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .help(volume.route.name.isEmpty ? tr("选择输出设备", "Choose where it plays") : tr("正在通过「\(volume.route.name)」播放", "Playing on \(volume.route.name)"))
        .accessibilityLabel(tr("输出设备", "Output device"))
    }
}

private struct TimedProgress: View {
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = media.duration
            let position = media.position(at: context.date)
            HStack(spacing: 8) {
                Text(Self.format(position))
                    .frame(width: 34, alignment: .leading)
                MiniProgress()
                Text("-" + Self.format(max(duration - position, 0)))
                    .frame(width: 38, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.45))
            .opacity(duration > 0 ? 1 : 0)
        }
    }

    private static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = total / 60 % 60
        let rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}

/// Hairline playback scrubber; thickens smoothly on hover and drags cleanly to seek.
private struct MiniProgress: View {
    @Environment(NowPlayingService.self) private var media
    @State private var scrub: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !media.isPlaying || scrub != nil)) { context in
            let duration = media.duration
            let fraction = scrub ?? (duration > 0 ? media.position(at: context.date) / duration : 0)
            let active = hovering || scrub != nil
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.92 : 0.72))
                        .frame(width: max(width * min(max(fraction, 0), 1), active ? 5 : 3))
                }
                .frame(height: active ? 5 : 3)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged {
                            if scrub == nil { Haptics.soft() }
                            scrub = min(max($0.location.x / max(width, 1), 0), 1)
                        }
                        .onEnded { _ in
                            if let scrub {
                                Haptics.soft()
                                media.seek(to: scrub * media.duration)
                            }
                            scrub = nil
                        }
                )
            }
            .opacity(duration > 0 ? 1 : 0)
            .animation(.interpolatingSpring(mass: 0.65, stiffness: 440, damping: 28), value: active)
        }
        .frame(height: 10)
        .onHover { hovering = $0 }
    }
}
