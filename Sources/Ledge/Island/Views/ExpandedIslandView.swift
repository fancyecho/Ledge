import SwiftUI

/// The open island. Beside the notch: where the sound comes from on the left, where it goes on the
/// right. Below: the player, the Tray, or what to do while it's quiet. The date and the battery are
/// left to the menu bar, which already shows them an inch away.
struct ExpandedIslandView: View {
    let reservesHeroArtwork: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media
    @Environment(TrayStore.self) private var tray

    var body: some View {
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
                .animation(IslandMotion.ambient, value: accent)
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                Group {
                    if let hud = model.inlineLevel {
                        LevelWings(hud: hud, isInline: true)
                    } else {
                        TopWings(hasMedia: hasMedia)
                    }
                }
                .frame(height: model.geometry.notchSize.height)

                Group {
                    if showingPlayer {
                        Player(reservesHeroArtwork: reservesHeroArtwork)
                            .padding(.top, IslandMetrics.Player.top)
                    } else if model.isLocked {
                        QuietCard()
                            .padding(.top, 12)
                    } else if tray.showsShelf {
                        TrayShelfView()
                            .padding(.top, 8)
                    } else {
                        QuickShelf()
                            .padding(.top, 10)
                    }
                }
                .padding(.horizontal, IslandMetrics.expandedInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .foregroundStyle(.white)
    }
}

/// Beside the notch: the app that's playing and the microphone on the left; the Tray and the output
/// device on the right. A name that doesn't fit gives way to its icon rather than being cut off.
private struct TopWings: View {
    let hasMedia: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media
    @Environment(MicrophoneMonitor.self) private var microphone
    @Environment(TrayStore.self) private var tray

    var body: some View {
        WingsLayout(inset: IslandMetrics.expandedInset) {
            HStack(spacing: 0) {
                if hasMedia, media.sourceIcon != nil {
                    ViewThatFits(in: .horizontal) {
                        source(named: true)
                        source(named: false)
                    }
                }
                Spacer(minLength: 6)
                // Next to the camera, where it also sits on the closed island: hovering to mute
                // opens the island, and the button must still be under the pointer then.
                if microphone.isActive && !model.isLocked {
                    MicStatusButton(isMuted: microphone.isMuted, compact: true) {
                        model.micToggleHandler?()
                    }
                }
            }
        } trailing: {
            HStack(spacing: 8) {
                if hasMedia && tray.showsShelf && !model.isLocked {
                    TrayToggle()
                }
                OutputPicker()
            }
        }
        .font(.island(.small, weight: .medium))
        .foregroundStyle(.ink(.tertiary))
    }

    private func source(named: Bool) -> some View {
        Button {
            Haptics.soft()
            media.openSourceApp()
        } label: {
            HStack(spacing: 5) {
                if let icon = media.sourceIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                }
                if named {
                    Text(media.sourceName ?? "").lineLimit(1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressScaleStyle())
        .help(tr("打开\(media.sourceName ?? "")", "Open \(media.sourceName ?? "")"))
    }
}

/// Switches between the player and the Tray, with how much is in it.
private struct TrayToggle: View {
    @Environment(IslandModel.self) private var model
    @Environment(TrayStore.self) private var tray
    @State private var hovering = false

    var body: some View {
        let showsTray = model.expandedPage == .tray
        Button {
            Haptics.soft()
            withAnimation(IslandMotion.open) { model.expandedPage = showsTray ? .main : .tray }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: showsTray ? "music.note" : "tray.full.fill")
                    .font(.system(size: 10, weight: .semibold))
                if !showsTray, !tray.isEmpty {
                    Text("\(tray.items.count)")
                        .font(.island(.small, weight: .semibold, design: .rounded).monospacedDigit())
                }
            }
            .foregroundStyle(.ink(.secondary))
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.18 : 0.10)))
            .contentShape(.capsule)
            .fixedSize()
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(showsTray ? tr("返回播放器", "Back to player") : tr("查看暂存区（\(tray.items.count) 项）", "Show Tray (\(tray.items.count))"))
    }
}

// MARK: - Now Playing

/// Artwork, and beside it exactly as tall: the song, then the controls. Progress runs below when the
/// track has a length. The artwork's slot is where `HeroArtworkLayer` lands.
private struct Player: View {
    let reservesHeroArtwork: Bool
    @Environment(IslandModel.self) private var model
    @Environment(NowPlayingService.self) private var media

    private typealias Metrics = IslandMetrics.Player

    var body: some View {
        VStack(spacing: Metrics.rowSpacing) {
            HStack(alignment: .top, spacing: 14) {
                if reservesHeroArtwork {
                    Color.clear.frame(width: Metrics.artwork, height: Metrics.artwork)
                } else {
                    Button {
                        Haptics.soft()
                        media.openSourceApp()
                    } label: {
                        ArtworkView(size: Metrics.artwork, cornerRadius: Metrics.artworkRadius)
                    }
                    .buttonStyle(PressScaleStyle())
                }

                VStack(alignment: .leading, spacing: 0) {
                    MarqueeText(text: media.track?.title ?? "", font: .island(.title, weight: .semibold))
                        .foregroundStyle(.ink(.primary))
                        .offset(x: model.mediaNudge * 10)
                    // Streams and web pages often name no artist; the album or nothing, never a gap
                    // that looks like something failed to load.
                    if let subtitle {
                        Text(subtitle)
                            .font(.island(.small))
                            .foregroundStyle(.ink(.tertiary))
                            .lineLimit(1)
                            .padding(.top, 1)
                            .offset(x: model.mediaNudge * 10)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        TransportControls()
                        Spacer(minLength: 8)
                        PlayerVolume()
                    }
                }
                .frame(height: Metrics.artwork)
            }

            if model.showsLiveLyrics {
                CompactLyricLine()
                    .frame(height: Metrics.lyric)
            }

            if model.hasTimeline {
                TimedProgress()
                    .frame(height: Metrics.progress)
                    .transition(.opacity)
            }
        }
    }

    private var subtitle: String? {
        [media.track?.artist, media.track?.album].compactMap { $0 }.first { !$0.isEmpty }
    }
}

private struct TransportControls: View {
    @Environment(NowPlayingService.self) private var media

    var body: some View {
        HStack(spacing: 4) {
            IslandButton(symbol: "backward.fill", size: 13, label: tr("上一首", "Previous")) { media.send(.previous) }
            IslandButton(
                symbol: media.isPlaying ? "pause.fill" : "play.fill",
                size: 19,
                label: media.isPlaying ? tr("暂停", "Pause") : tr("播放", "Play")
            ) { media.send(.toggle) }
            IslandButton(symbol: "forward.fill", size: 13, label: tr("下一首", "Next")) { media.send(.next) }
        }
        // The glyph, not its round hover plate, lines up with the title above.
        .padding(.leading, -3.5)
    }
}

/// Volume in the player: a speaker at rest, so progress is the only bar in sight. The bar comes out
/// beside it on hover; clicking the speaker mutes.
private struct PlayerVolume: View {
    @Environment(SystemVolume.self) private var volume
    @Environment(IslandModel.self) private var model
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        let hud = LevelHUD(kind: .volume, value: volume.level, isMuted: volume.isMuted)
        let isOpen = hovering || dragging
        HStack(spacing: 6) {
            LevelBar(
                hud: hud,
                restingThickness: 4,
                onChange: { volume.setLevel($0) },
                onEditingChanged: { editing in
                    dragging = editing
                    if editing { model.playerVolumeQuietUntil = .distantFuture } else { quiet(for: 0.5) }
                }
            )
            .frame(width: 84)
            .opacity(isOpen ? 1 : 0)
            .allowsHitTesting(isOpen)
            .accessibilityLabel(tr("音量", "Volume"))

            Button {
                Haptics.soft()
                quiet(for: 0.5)
                volume.toggleMute()
            } label: {
                Image(systemName: hud.isSilent ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: hud.value)
                    .font(.islandGlyph())
                    .foregroundStyle(.ink(isOpen ? .primary : hud.isSilent ? .quaternary : .secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 22, height: 28, alignment: .trailing)
                    .contentShape(.rect)
            }
            .buttonStyle(PressScaleStyle())
            .help(hud.isSilent ? tr("取消静音", "Unmute") : tr("静音", "Mute"))
        }
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: isOpen)
        .disabled(!volume.canSetVolume)
        .opacity(volume.canSetVolume ? 1 : 0.4)
    }

    /// CoreAudio reports the change a beat later; keep the top-wing HUD from echoing it.
    private func quiet(for seconds: TimeInterval) {
        model.playerVolumeQuietUntil = .now.addingTimeInterval(seconds)
    }
}

/// Where the sound goes, mirroring the app it comes from across the notch. Click to change it.
struct OutputPicker: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            OutputMenu(named: true)
            OutputMenu(named: false)
        }
    }
}

private struct OutputMenu: View {
    let named: Bool
    @Environment(SystemVolume.self) private var volume
    @Environment(BluetoothMonitor.self) private var bluetooth
    @State private var hovering = false

    var body: some View {
        let route = bluetooth.refine(volume.route)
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
            HStack(spacing: 5) {
                if named, !route.name.isEmpty {
                    Text(DeviceSymbol.shortName(route.name)).lineLimit(1)
                }
                // Plain speakers get a cabinet: the volume control below already is a speaker icon.
                Image(systemName: route.symbol.hasPrefix("speaker.") ? "hifispeaker.fill" : route.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    // One flat tone: at this size a laptop's shaded screen only looks smudged.
                    .symbolRenderingMode(.monochrome)
                    .contentTransition(.symbolEffect(.replace))
            }
            .font(.island(.small, weight: .medium))
            .foregroundStyle(.ink(hovering ? .primary : .tertiary))
            .frame(height: 24)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .animation(IslandMotion.highlight, value: hovering)
        .help(volume.route.name.isEmpty ? tr("选择输出设备", "Choose where it plays") : tr("正在通过「\(volume.route.name)」播放", "Playing on \(volume.route.name)"))
        .accessibilityLabel(tr("输出设备", "Output device"))
    }
}

private struct TimedProgress: View {
    @Environment(NowPlayingService.self) private var media
    /// Where a drag on the bar would seek to (0...1), so the times show the target while dragging.
    @State private var scrub: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = media.duration
            let position = scrub.map { $0 * duration } ?? media.position(at: context.date)
            HStack(spacing: 8) {
                Text(Self.format(position))
                    .foregroundStyle(.ink(scrub == nil ? .quaternary : .primary))
                    .frame(minWidth: 30, alignment: .leading)
                MiniProgress(scrub: $scrub)
                // A minus sign, as wide as the digits, not a hyphen.
                Text("\u{2212}" + Self.format(max(duration - position, 0)))
                    .frame(minWidth: 30, alignment: .trailing)
            }
            .font(.island(.small, weight: .medium).monospacedDigit())
            .foregroundStyle(.ink(.quaternary))
            .fixedSize(horizontal: false, vertical: true)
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
    @Environment(IslandModel.self) private var model
    @Binding var scrub: Double?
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
                            model.isAdjusting = true
                            scrub = min(max($0.location.x / max(width, 1), 0), 1)
                        }
                        .onEnded { _ in
                            if let scrub {
                                Haptics.soft()
                                media.seek(to: scrub * media.duration)
                            }
                            scrub = nil
                            model.isAdjusting = false
                        }
                )
            }
            .opacity(duration > 0 ? 1 : 0)
            .animation(IslandMotion.hover, value: active)
        }
        .frame(height: 10)
        .onHover { hovering = $0 }
    }
}
